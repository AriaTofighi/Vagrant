extends CanvasLayer

# Like the benchmark, use a fresh automated Practice. The player's entire
# title session stays detached for the duration, including its input handlers.
const Practice = preload("res://practice.gd")
const Run = preload("res://tools/pilot_run.gd")
const Menu = preload("res://ui/pilot_menu.gd")
const Kit = preload("res://art/kit.gd")
var play: Practice
var attempt: Run
var menu: Menu
var _status := Label.new()
var _paused := false
var _ending := false
var _show_status := true

func _init(world: Practice) -> void:
	play = world

func _ready() -> void:
	layer = 10
	set_physics_process(false)
	add_child(_status)
	_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_status.offset_right = -24
	_status.offset_top = 18
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.add_theme_font_override("font", Practice.Pause.TEXT)
	_status.add_theme_color_override("font_color", Kit.WHITE)
	_status.add_theme_color_override("font_outline_color", Color("091120"))
	_status.add_theme_constant_override("outline_size", 5)
	_status.hide()

func open() -> void:
	if attempt or not play.at_home or not play.home.visible or play.menu.visible:
		return
	if not menu:
		menu = Menu.new()
		add_child(menu)
		menu.back.connect(_back)
		menu.watch.connect(_watch)
	play.set_process_input(false)
	play.home.hide()
	menu.open()

func _back() -> void:
	menu.hide()
	play.set_process_input(true)
	play.home.show_main()

func _watch(stream: Run) -> void:
	if attempt:
		return
	attempt = stream
	menu.hide()
	get_parent().remove_child(play)
	var game := Practice.new()
	game.automated = true
	game.load_saved_settings = false
	add_child(game)
	# Display and audio preferences are independent of the recorded inputs.
	for key in ["quality", "render_scale", "frame_limit", "vsync", "show_speed", "taunts"]:
		game.menu.set(key, play.menu.get(key))
	game.fx.audio.rng.seed = 721
	game.fx.audio.start_background()
	attempt.begin(game)
	game.cam.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_paused = false
	_ending = false
	_show_status = true
	_refresh()
	set_physics_process(true)

func _refresh() -> void:
	_status.visible = _show_status or _paused
	if not _status.visible:
		return
	var mode := "Replay" if attempt.replay else ("Recording" if attempt.tape.file else "Live")
	if _paused:
		mode = "Paused"
	var clock := Menu.duration(attempt.ticks)
	if attempt.replay:
		clock += " / " + Menu.duration(attempt.tape.ticks)
	var info := "%s   ·   %s    %s" % [mode, Menu.profile_label(attempt.profile), clock]
	if attempt.pilot and attempt.pilot.aim:
		var state: int = attempt.pilot.aim.attention
		info += "\n" + str(Run.Aim.Attention.keys()[state]).capitalize()
	_status.text = info + "\nSpace   %s      H   Hide      Esc   Stop" % ("Resume" if _paused else "Pause")
	_status.add_theme_font_size_override("font_size", maxi(14, roundi(get_viewport().get_visible_rect().size.y / 52.0)))

func _pause(value: bool) -> void:
	_paused = value
	get_tree().paused = value
	_refresh()

func _input(event: InputEvent) -> void:
	if attempt:
		# Never let a click, movement input or upgrade key change a recording.
		get_viewport().set_input_as_handled()
		if not _ending and event is InputEventKey and event.pressed and not event.echo:
			match event.keycode:
				KEY_ESCAPE: _stop()
				KEY_SPACE: _pause(not _paused)
				KEY_H:
					_show_status = not _show_status
					_refresh()
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if menu and menu.visible and event.keycode in [KEY_ESCAPE, KEY_F9]:
		_back()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F9 and play.is_inside_tree() and play.home.visible and not play.home.choosing_mode:
		open()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and attempt and not _ending:
		_pause(true)

func _physics_process(dt: float) -> void:
	if _paused or _ending:
		return
	attempt.step(dt)
	if attempt.result != "":
		_stop()
	elif attempt.ticks % 12 == 0:
		_refresh()

func _stop() -> void:
	_ending = true
	set_physics_process(false)
	_finish.call_deferred()

func _finish() -> void:
	get_tree().paused = false
	var saved := attempt.finish()
	var summary := "%s    ·    %d rounds    ·    %d kills    ·    %d / %d shots hit" % [
			attempt.result, attempt.game.wave_spawner.cleared(), attempt.total, attempt.hits, attempt.shots]
	if attempt.result == Run.DIVERGED:
		summary = "Replay mismatch at tick %d. Use the same game revision as the recording." % attempt.ticks
	elif not saved:
		summary = "Could not finalize the recording. Check the recordings folder."
	elif not attempt.replay and attempt.tape.file:
		summary += "    ·    Saved"
	attempt.dispose()
	remove_child(attempt.game)
	attempt = null
	_status.hide()
	get_parent().add_child(play)
	play.cam.make_current()
	play.apply_settings()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.return_to_list(summary)

func _exit_tree() -> void:
	if attempt:
		attempt.finish()
		attempt.game.course.free()
		attempt.game.range_root.free()
		play.free()
