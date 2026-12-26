extends Node

const Practice = preload("res://practice.gd")
const Benchmark = preload("res://tools/benchmark.gd")
const Results = preload("res://ui/benchmark_results.gd")
const Updater = preload("res://update/updater.gd")
const PilotViewer = preload("res://ui/pilot_viewer.gd")
const MapEditor = preload("res://editor/map_editor.gd")

var play := Practice.new()
var run: Benchmark
var status: Label
var progress: ColorRect
var previous_second := -1
var cancelled := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Every player's session needs the same path, so co-op messages find it.
	play.name = "World"
	add_child(play)
	if Practice.MainMenu.developer_tools():
		var viewer := PilotViewer.new(play)
		add_child(viewer)
		play.menu.pilot_requested.connect(func() -> void:
			play.close_settings()
			viewer.open())
		var editor := MapEditor.new(play)
		add_child(editor)
		play.menu.map_requested.connect(editor.open)
		_monitor_recordings()
	if OS.has_feature("template") and play.home:
		_look_for_updates()
	play.menu.benchmark_requested.connect(start_benchmark, CONNECT_DEFERRED)
	set_process(false)
	set_physics_process(false)
	set_process_input(false)

# Released builds only. A source checkout has nothing to replace.
func _look_for_updates() -> void:
	var updater := Updater.new()
	updater.idle = func() -> bool: return play.at_home and run == null
	updater.offered.connect(play.home.offer_update)
	play.home.update_requested.connect(func() -> void:
		play.menu.save()
		if updater.accept():
			get_tree().quit())
	add_child(updater)

func _monitor_recordings() -> void:
	# Only the source checkout has the trainer. A standalone export must
	# never look for Python scripts alongside an installed game.
	if not OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return
	var script := ProjectSettings.globalize_path("res://").path_join("../tools/monitor_imitation.py").simplify_path()
	if not FileAccess.file_exists(script):
		return
	var python := OS.get_environment("VAGRANT_PYTHON")
	if python.is_empty():
		python = "python.exe" if OS.get_name() == "Windows" else "python3"
	var folder := ProjectSettings.globalize_path(Practice.HumanRun.DIRECTORY)
	var args := PackedStringArray(["-u", script, str(OS.get_process_id()), folder])
	if OS.create_process(python, args, false) < 0:
		push_warning("Automatic training unavailable. Set VAGRANT_PYTHON to the Python executable.")

func start_benchmark() -> void:
	if run or not play.menu.visible:
		return
	play.menu.save()
	var was_coop := play.coop.active
	play.coop.leave()
	if was_coop:
		play.show_home()
		play.open_settings()
	play.apply_settings()
	# Keep the whole paused session alive, but detach its rendering, physics
	# and input while a fresh copy of the arena uses the same viewport.
	remove_child(play)
	var arena := Practice.new()
	arena.automated = true
	arena.course.benchmark_runway = true
	add_child(arena)
	arena.menu.quality = play.menu.quality
	arena.menu.render_scale = play.menu.render_scale
	run = Benchmark.new(arena)
	add_progress(arena.hud)
	cancelled = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	set_process_input(true)
	set_physics_process(true)
	set_process(true)
	run.measure(true)

func add_progress(hud: Control) -> void:
	var band := ColorRect.new()
	band.color = Color(.98, .955, .92, .9)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(band)
	band.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	band.offset_left = -185
	band.offset_right = 185
	band.offset_top = -76
	band.offset_bottom = -24
	status = Label.new()
	status.add_theme_font_override("font", play.menu.DISPLAY)
	status.add_theme_font_size_override("font_size", 18)
	status.add_theme_color_override("font_color", Color("1e223e"))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	band.add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	progress = ColorRect.new()
	progress.color = Color("047c87")
	band.add_child(progress)
	progress.position.y = 48
	previous_second = -1
	update_progress()

func update_progress() -> void:
	var warm := run.phase == Benchmark.Phase.WARMUP
	var fraction := run.progress()
	var duration := float(Benchmark.LAP) / Engine.physics_ticks_per_second if warm else float(Benchmark.PROFILE_SECONDS)
	var left := ceili((1.0 - fraction) * duration)
	if left != previous_second:
		previous_second = left
		status.text = "%s    %d s        Esc   Cancel" % ["WARM-UP" if warm else "BENCHMARK", left]
	progress.size = Vector2(roundf(370 * fraction), 4)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		cancelled = true
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and run:
		cancelled = true

func _physics_process(delta: float) -> void:
	if not cancelled:
		run.step(delta)

func _process(_delta: float) -> void:
	if not cancelled and not run.sample():
		update_progress()
		return
	set_process(false)
	set_physics_process(false)
	set_process_input(false)
	run.measure(false)
	get_tree().paused = true
	var report: Results
	if not cancelled:
		run.summarize()
		report = Results.new(run)
		report.back.connect(play.menu.back_to_display)
		report.again.connect(start_benchmark, CONNECT_DEFERRED)
	run.game.queue_free()
	remove_child(run.game)
	run = null
	status = null
	progress = null
	add_child(play)
	play.cam.make_current()
	play.apply_settings()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if report:
		play.menu.present_results(report)
	else:
		play.menu.back_to_display()

func _exit_tree() -> void:
	if is_instance_valid(play):
		play.training.finish(play, "quit")
	# A detached game is not freed with its parent if the user quits mid-run.
	if run:
		run.measure(false)
		play.free()
