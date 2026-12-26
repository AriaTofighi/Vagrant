extends Node

# The map editor, inside the game. F5 goes from playing to editing at the same
# spot, and F5 again plays from wherever the camera is, saved or not. Developer
# builds only. docs/map-editor.md says what it can do.
#
# This script is the session: the camera, the pointer, the keys, and handing over
# to the game and back. The rest is apart, so it can be read and tested alone:
#   map_work.gd    the map, the selection, undo and files
#   map_math.gd    arranging pieces by numbers
#   map_view.gd    the map in 3D, and what is under the pointer
#   map_gizmo.gd   handles, dragging and lines over the map
#   map_panel.gd   the menus round the edge
#   map_issues.gd  what is likely to be wrong, and how far a player can jump
#   map_assets.gd  models and saved parts, and pictures of every piece
const Practice = preload("res://practice.gd")
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const MapView = preload("res://editor/map_view.gd")
const MapGizmo = preload("res://editor/map_gizmo.gd")
const MapPanel = preload("res://editor/map_panel.gd")
const MapIssues = preload("res://editor/map_issues.gd")
const MapAssets = preload("res://editor/map_assets.gd")

const GRIDS: Array[float] = [0.0, 0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
const ANGLES: Array[float] = [0.0, 1.0, 5.0, 15.0, 22.5, 45.0, 90.0]
const FOV := 70.0
# The pointer has to go this far before a press becomes a drag.
const DRAG := 5.0
const RECOVER_AFTER := 2.0

var play: Practice
var is_open := false
var work: MapWork
var works: Dictionary[String, MapWork] = {}
var view := MapView.new()
var gizmo := MapGizmo.new()
var camera := Camera3D.new()
var assets := MapAssets.new()
var panel: MapPanel
# Pieces waiting to be put down, round the origin.
var ghosts: Array[Dictionary] = []

var _layer := CanvasLayer.new()
var _tip := Label.new()
var _tip_left := 0.0
# What held the game before the editor took its place.
var _seat: Node
var _last_place := "Practice"
# Each map's version when the game last built it.
var _built: Dictionary[String, int] = {}
var _eyes: Dictionary[String, Transform3D] = {}
var _yaw := 0.0
var _pitch := 0.0
var _speed := 26.0
var _looking := false
var _panning := false
var _orbiting := false
var _orbit := Vector3.ZERO
var _look_at := Vector2.ZERO
var _from_above := false
var _before_above := Transform3D.IDENTITY
# What the button went down on.
var _press := {}
var _ghost_yaw := 0.0
var _ghost_lift := 0.0
var _ghost_anchor: Variant = null
var _ghost_name := ""
var _placed: Array[Dictionary] = []
# The last copies made and what they were made from, so the step can repeat.
var _copied: Array[int] = []
var _copied_from: Array[Dictionary] = []
var _quiet_for := 0.0
var _seen_version := -1
var _watch := 0.0
var _seen_time := 0
var _clip := ""

func _init(world: Practice) -> void:
	play = world

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.layer = 10
	add_child(_layer)
	_layer.add_child(_tip)
	_tip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_tip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.add_theme_font_override("font", Practice.Pause.TEXT)
	_tip.add_theme_color_override("font_color", Practice.Pause.PAPER)
	_tip.add_theme_color_override("font_outline_color", Color("091120"))
	_tip.hide()
	camera.near = 0.08
	camera.far = 900.0
	camera.fov = FOV
	set_process(true)

# --- Going in and out ----------------------------------------------------

func can_open() -> bool:
	if is_open or not Practice.Pause.developer_tools() or not play.is_inside_tree() or play.coop.active:
		return false
	# The pilot's own page takes the place of the title.
	return not (play.at_home and not play.home.visible and not play.menu.visible)

func open(place := "") -> void:
	if not can_open():
		return
	if play.menu.visible:
		play.close_settings()
	var here: String = play.arena.title if play.arena else "Practice"
	if place == "":
		place = _last_place if play.at_home else here
	# Look from where the player was looking, if this is the map they were on.
	if not play.at_home and place == here:
		_eyes[place] = Transform3D(Basis.from_euler(Vector3(play.cam.pitch, play.cam.yaw, 0)), play.cam.global_position)
	play.training.interrupt()
	play.controls.clear()
	is_open = true
	_tip.hide()
	_enter.call_deferred(place)

func _enter(place: String) -> void:
	_seat = play.get_parent()
	_seat.remove_child(play)
	get_tree().paused = false
	add_child(view)
	add_child(camera)
	camera.make_current()
	if not panel:
		_layer.add_child(gizmo)
		gizmo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		gizmo.camera = camera
		gizmo.view = view
		panel = MapPanel.new(self)
		_layer.add_child(panel)
		add_child(assets)
		assets.start()
		get_window().files_dropped.connect(_dropped)
	gizmo.show()
	panel.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	load_map(place)

func load_map(place: String) -> void:
	_let_go()
	if work:
		# Coming back to the same map, the eye is where the player was looking.
		if work.place != place:
			_eyes[work.place] = camera.transform if not _from_above else _before_above
		work.changed.disconnect(_changed)
	_from_above = false
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_last_place = place
	if not works.has(place):
		works[place] = MapWork.new(place)
		_built[place] = 0
		if works[place].file.trouble != "":
			panel.say(works[place].file.trouble)
	work = works[place]
	work.changed.connect(_changed)
	gizmo.work = work
	gizmo.tape.clear()
	view.open(work)
	_seen_version = work.version
	_seen_time = _file_time()
	if _eyes.has(place):
		_set_eye(_eyes[place])
	else:
		_overlook()
	panel.open_map()
	if work.recovered():
		panel.offer_recovery()

# A first look at the whole map, from behind the player start.
func _overlook() -> void:
	var from := Vector3(0, 46, 78)
	for piece in work.file.pieces:
		if piece.kind == "start":
			from = piece.at + Vector3(0, 34, 46).rotated(Vector3.UP, deg_to_rad(piece.yaw))
	_set_eye(Transform3D(Basis.from_euler(Vector3(-0.55, 0, 0)), from))

func _set_eye(to: Transform3D) -> void:
	var turn := to.basis.get_euler()
	_pitch = clampf(turn.x, -1.55, 1.55)
	_yaw = turn.y
	camera.transform = Transform3D(Basis.from_euler(Vector3(_pitch, _yaw, 0)), to.origin)

# Where someone who starts playing from the camera would stand.
func feet() -> Transform3D:
	var eye := camera.global_position
	var turn := Basis.from_euler(Vector3(_pitch, _yaw, 0))
	if _from_above:
		turn = Basis.from_euler(Vector3(0, _before_above.basis.get_euler().y, 0))
	var at := view.ground(eye, {}, 0.0)
	if is_nan(at) or Vector2(eye.x, eye.z).length() > 118.0:
		return view.stage.start if _start_piece().is_empty() else Transform3D(Basis(Vector3.UP, deg_to_rad(_start_piece().yaw)), _start_piece().at + Vector3.UP * 0.02)
	return Transform3D(turn, Vector3(eye.x, at + 0.02, eye.z))

func _start_piece() -> Dictionary:
	for piece in work.file.pieces:
		if piece.kind == "start":
			return piece
	return {}

# way is "back", "play", "walk" or "fight".
func leave(way := "back") -> void:
	if not is_open:
		return
	_let_go()
	work.finish()
	_eyes[work.place] = camera.transform if not _from_above else _before_above
	var from := feet()
	var place := work.place
	var changed := false
	for each: String in works:
		var one := works[each]
		one.keep_recovery()
		# The game plays the map as it is here. A saved one needs no stand-in.
		if one.dirty:
			var copy: MapFile = MapFile.read(one.file.text())
			copy.place = each
			MapFile.trials[each] = copy
		else:
			MapFile.trials.erase(each)
		changed = changed or _built[each] != one.version
		_built[each] = one.version
	view.close()
	remove_child(view)
	remove_child(camera)
	gizmo.hide()
	panel.hide()
	is_open = false
	_seat.add_child(play)
	# First again, so this script still hears a key before the game does.
	_seat.move_child(play, 0)
	play.cam.make_current()
	if changed:
		play.maps_changed()
	if way == "play":
		way = "fight" if play.run and place != "Practice" else "walk"
	match way:
		"walk": play.walk_map(place, from)
		"fight": play.fight_map(place, from)
		_: _go_back(changed)
	play.apply_settings()
	play.update_mouse()
	if way != "back":
		tip("F5   Edit")

# Carry on with what was going on before, on the new map if there is one.
func _go_back(changed: bool) -> void:
	if play.at_home:
		if changed:
			play.show_home()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif play.walking:
		play.show_home()
	elif not changed:
		pass
	elif play.run and not play.run.finished():
		play.run.fight_in(play.run.space)
	elif play.arena == null:
		play.reset()

func tip(words: String) -> void:
	_tip.text = words
	_tip.add_theme_font_size_override("font_size", maxi(14, roundi(get_viewport().get_visible_rect().size.y / 46.0)))
	_tip.add_theme_constant_override("outline_size", 5)
	_tip.offset_top = roundi(get_viewport().get_visible_rect().size.y * 0.13)
	_tip.show()
	_tip_left = 4.0

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		for each: MapWork in works.values():
			each.keep_recovery()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_open:
		_stop_looking()

func _exit_tree() -> void:
	MapFile.trials.clear()
	if is_open and is_instance_valid(play) and not play.is_inside_tree():
		play.free()
	for each: Node in [view, camera, gizmo]:
		if is_instance_valid(each) and not each.is_inside_tree():
			each.free()

# --- Keeping up ----------------------------------------------------------

func _changed() -> void:
	if not is_open:
		return
	if work.version != _seen_version:
		_seen_version = work.version
		_quiet_for = 0.0
		if view.stage.file.look != work.file.look:
			view.refresh_look()
		view.sync()
	elif not gizmo.dragging():
		view.sync(work.in_step())
	panel.refresh()

func _process(dt: float) -> void:
	if _tip_left > 0.0:
		_tip_left -= dt
		_tip.modulate.a = clampf(_tip_left, 0.0, 1.0)
		_tip.visible = _tip_left > 0.0
	if not is_open or not camera.is_inside_tree():
		return
	_fly(dt)
	_show_floor()
	_quiet_for += dt
	if _quiet_for >= RECOVER_AFTER and _quiet_for - dt < RECOVER_AFTER:
		work.keep_recovery()
		panel.refresh_issues()
	_watch += dt
	if _watch > 1.0:
		_watch = 0.0
		_look_at_disk()

func _file_time() -> int:
	return FileAccess.get_modified_time(work.path()) if FileAccess.file_exists(work.path()) else 0

# Pick up a map or model that something else has written since.
func _look_at_disk() -> void:
	for path in assets.changed_models():
		view.renew(path)
	var now := _file_time()
	if now == _seen_time or work.in_step():
		return
	_seen_time = now
	if not work.changed_on_disk():
		return
	if work.dirty:
		panel.offer_reload()
	else:
		reload()

func reload() -> void:
	var trouble := work.reload()
	panel.say(trouble if trouble != "" else "Loaded the new version of the file. Ctrl Z goes back")

func save() -> void:
	_let_go()
	if work.changed_on_disk() and not panel.overwriting:
		panel.offer_reload()
		return
	panel.overwriting = false
	var trouble := work.save()
	_seen_time = _file_time()
	if trouble != "":
		panel.say(trouble)
	elif MapWork.from_source():
		panel.say("Saved %s" % work.path())
	else:
		panel.say("Only a build from source can change the game's maps. Saved a copy to %s" % ProjectSettings.globalize_path(work.path()))

func undo() -> void:
	_let_go()
	var what := work.undo()
	panel.say("Undid %s" % what.to_lower() if what != "" else "Nothing left to undo")

func redo() -> void:
	_let_go()
	var what := work.redo()
	panel.say("Did %s again" % what.to_lower() if what != "" else "Nothing to do again")

# Drop whatever is in hand.
func _let_go() -> void:
	if gizmo.dragging():
		gizmo.release()
	gizmo.frame = Rect2()
	_press = {}
	drop_ghosts()
	_stop_looking()
	if panel:
		panel.settle_way()

# --- The camera ----------------------------------------------------------

func _fly(dt: float) -> void:
	if not _looking or _from_above:
		return
	var way := Vector3.ZERO
	for pair: Array in [[KEY_W, Vector3.FORWARD], [KEY_S, Vector3.BACK], [KEY_A, Vector3.LEFT], [KEY_D, Vector3.RIGHT]]:
		if Input.is_key_pressed(pair[0]):
			way += camera.basis * pair[1]
	if Input.is_key_pressed(KEY_E):
		way += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		way += Vector3.DOWN
	if way != Vector3.ZERO:
		camera.position += way.normalized() * _speed * (3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0) * dt

func _stop_looking() -> void:
	_panning = false
	_orbiting = false
	if _looking:
		_looking = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().warp_mouse(_look_at)

func _turn_view(by: Vector2) -> void:
	_yaw = wrapf(_yaw - by.x * 0.0032, -PI, PI)
	_pitch = clampf(_pitch - by.y * 0.0032, -1.55, 1.55)
	camera.basis = Basis.from_euler(Vector3(_pitch, _yaw, 0))

# How many metres a pixel is, at the distance of what is in the middle.
func _pixel() -> float:
	var tall := get_viewport().get_visible_rect().size.y
	if _from_above:
		return camera.size / tall
	return clampf(camera.position.distance_to(_middle_of_view()), 4.0, 200.0) * tan(deg_to_rad(camera.fov * 0.5)) * 2.0 / tall

func _middle_of_view() -> Vector3:
	if not work.chosen.is_empty():
		return gizmo.pivot()
	var hit := view.surface(camera.position, -camera.basis.z)
	return hit.at if not hit.is_empty() else camera.position - camera.basis.z * 30.0

func _wheel(up: bool, mouse: Vector2) -> void:
	if _looking:
		_speed = clampf(_speed * (1.2 if up else 1.0 / 1.2), 2.0, 160.0)
		panel.say("Flying at %d m a second" % roundi(_speed))
		return
	if _from_above:
		var before := camera.project_position(mouse, 1.0)
		camera.size = clampf(camera.size * (1.0 / 1.15 if up else 1.15), 4.0, 400.0)
		var after := camera.project_position(mouse, 1.0)
		camera.position += (before - after) * Vector3(1, 0, 1)
		return
	var line := gizmo.ray(mouse)
	var hit := view.pick(line[0], line[1])
	var away: float = hit.away if not hit.is_empty() else 40.0
	camera.position += line[1] * clampf(away * 0.18, 0.4, 24.0) * (1.0 if up else -1.0)

func look_from_above(on: bool) -> void:
	if on == _from_above:
		return
	if on:
		_before_above = camera.transform
		var middle := _middle_of_view()
		_from_above = true
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 90.0
		camera.transform = Transform3D(Basis.from_euler(Vector3(-PI * 0.5, 0, 0)), Vector3(middle.x, 300.0, middle.z))
	else:
		_from_above = false
		var middle := camera.position
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		# Back to the old angle, over what the plan was showing.
		_before_above.origin = Vector3(middle.x, _before_above.origin.y, middle.z) + _before_above.basis.z.slide(Vector3.UP).normalized() * 30.0
		_set_eye(_before_above)
	panel.refresh()

func from_above() -> bool:
	return _from_above

# Bring the selection, or the whole map, into view.
func focus() -> void:
	var picked := work.selection()
	var box := MapMath.reach(picked) if not picked.is_empty() else AABB(Vector3(-60, 0, -60), Vector3(120, 20, 120))
	var size := maxf(4.0, box.size.length())
	if _from_above:
		camera.position = Vector3(box.get_center().x, 300.0, box.get_center().z)
		camera.size = maxf(10.0, size * 1.4)
	else:
		camera.position = box.get_center() + camera.basis.z * size * 1.1

# --- The pointer ---------------------------------------------------------

# From the clear part of the screen, between the menus.
func field_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_button(event)
	elif event is InputEventMouseMotion:
		_motion(event)

# A drag goes on over the menus too, and a captured pointer has no place.
func _input(event: InputEvent) -> void:
	if not is_open:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5 and can_open() \
				and not play.controls.bindings.values().has(KEY_F5) and play.menu.binding == "":
			open()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and _looking:
		_turn_view(event.screen_relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and not event.pressed and _looking and event.button_index == MOUSE_BUTTON_RIGHT:
		_stop_looking()
		get_viewport().set_input_as_handled()

func _button(event: InputEventMouseButton) -> void:
	var mouse := event.global_position
	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			if event.pressed:
				if not ghosts.is_empty():
					drop_ghosts()
				elif _from_above:
					_panning = true
				else:
					_looking = true
					_look_at = mouse
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				_panning = false
		MOUSE_BUTTON_MIDDLE:
			_orbiting = event.pressed and event.alt_pressed and not _from_above
			_panning = event.pressed and not _orbiting
			_orbit = _middle_of_view()
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var up := event.button_index == MOUSE_BUTTON_WHEEL_UP
				if not ghosts.is_empty() and event.shift_pressed:
					_turn_ghosts(1.0 if up else -1.0)
				else:
					_wheel(up, mouse)
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_left(event, mouse)
			else:
				_release_left(event, mouse)

func _press_left(event: InputEventMouseButton, mouse: Vector2) -> void:
	panel.drop_focus()
	panel.settle_way()
	if not ghosts.is_empty():
		_ghost_anchor = _spot(mouse)
		_press = {"at": mouse, "ghost": true}
		return
	if gizmo.tool == MapGizmo.Tool.MEASURE:
		_measure(mouse)
		return
	var handle := gizmo.under(mouse)
	if not handle.is_empty():
		gizmo.grab(handle, mouse)
		_press = {"at": mouse, "handle": true}
		return
	var line := gizmo.ray(mouse)
	var hit := view.pick(line[0], line[1])
	if event.double_click and not hit.is_empty():
		work.choose_group(hit.each.source.group, hit.each.copy)
		panel.show_group(hit.each.source.group)
		_press = {}
		return
	_press = {"at": mouse, "hit": hit, "shift": event.shift_pressed, "ctrl": event.ctrl_pressed, "alt": event.alt_pressed,
		"held": not hit.is_empty() and work.chosen.get(hit.each.id, -1) == hit.each.copy}

func _release_left(event: InputEventMouseButton, mouse: Vector2) -> void:
	var press := _press
	_press = {}
	if press.has("ghost"):
		_put_down(event.shift_pressed)
		return
	if gizmo.dragging():
		gizmo.release()
		return
	if gizmo.frame.size.length() > 2.0:
		var ids := view.inside(camera, gizmo.frame).map(func(each: MapView.Shown) -> Vector2i: return Vector2i(each.id, each.copy))
		gizmo.frame = Rect2()
		if not event.shift_pressed and not event.ctrl_pressed:
			work.chosen.clear()
		for key: Vector2i in ids:
			if event.ctrl_pressed:
				work.chosen.erase(key.x)
			else:
				work.chosen[key.x] = key.y
		work.changed.emit()
		return
	gizmo.frame = Rect2()
	if not press.has("hit"):
		return
	var hit: Dictionary = press.hit
	if press.alt:
		hit = _behind(mouse)
	if hit.is_empty():
		if not press.shift and not press.ctrl:
			work.choose([])
	elif press.shift or press.ctrl:
		work.toggle(hit.each.id, hit.each.copy)
	else:
		work.choose([hit.each.id], hit.each.copy)

# The next thing behind the selected one, for what is out of reach.
func _behind(mouse: Vector2) -> Dictionary:
	var line := gizmo.ray(mouse)
	var hits := view.pick_all(line[0], line[1])
	for i in hits.size():
		if work.chosen.has(hits[i].each.id):
			return hits[(i + 1) % hits.size()]
	return hits[0] if not hits.is_empty() else {}

func _motion(event: InputEventMouseMotion) -> void:
	var mouse := event.global_position
	if _orbiting:
		var off := camera.basis.inverse() * (camera.position - _orbit)
		_turn_view(event.relative)
		camera.position = _orbit + camera.basis * off
		return
	if _panning:
		var by := event.relative * _pixel()
		camera.position += -camera.basis.x * by.x + camera.basis.y * by.y
		return
	if _press.is_empty():
		if not ghosts.is_empty():
			_place_ghosts(mouse)
		return
	if gizmo.dragging():
		gizmo.drag(mouse, event.ctrl_pressed, event.shift_pressed)
		return
	if _press.at.distance_to(mouse) < DRAG:
		return
	if _press.has("ghost"):
		_size_ghost(mouse)
	elif _press.has("hit"):
		var hit: Dictionary = _press.hit
		if _press.held and _press.shift and gizmo.grab_face(hit, _press.at):
			return
		if _press.held and not _press.shift:
			if _press.alt:
				work.begin("Copy")
				_copy_in_place()
			gizmo.grab_body(hit.at, _press.at, "Copy" if _press.alt else "Move")
			return
		if _press.alt and hit.is_empty():
			return
		gizmo.frame = Rect2(_press.at, mouse - _press.at).abs()

func _show_floor() -> void:
	if not _placed.is_empty():
		view.show_grid(true, _placed[0].at, grid_step())
	elif gizmo.dragging():
		view.show_grid(true, gizmo.pivot(), grid_step())
	else:
		view.show_grid(false)

func grid_step() -> float:
	return gizmo.grid

func _measure(mouse: Vector2) -> void:
	var line := gizmo.ray(mouse)
	var hit := view.surface(line[0], line[1])
	if hit.is_empty():
		return
	if gizmo.tape.size() >= 2:
		gizmo.tape.clear()
	gizmo.tape.append(hit.at)
	if gizmo.tape.size() == 2:
		var way := gizmo.tape[1] - gizmo.tape[0]
		var flat := way.slide(Vector3.UP).length()
		gizmo.tape_note = "%.1f m across   %+.1f m up\n%s" % [flat, way.y, MapIssues.reach(gizmo.tape[0], gizmo.tape[1], play.motion)]

# --- Putting things down -------------------------------------------------

func hold_kind(kind: String, fields := {}) -> void:
	var piece := Pieces.fresh(kind, Vector3.ZERO)
	piece.merge(fields, true)
	hold([piece], Pieces.KINDS[kind].name)

# Take pieces in hand. They are placed by the middle of their foot.
func hold(pieces: Array[Dictionary], words: String) -> void:
	if pieces.is_empty():
		return
	_let_go()
	var about: Vector3 = pieces[0].at if pieces.size() == 1 else MapMath.middle(pieces)
	for piece in pieces:
		var there := MapMath.moved(piece, -about)
		there.erase("id")
		ghosts.append(there)
	_ghost_yaw = 0.0
	_ghost_lift = 0.0
	_ghost_name = words
	panel.say("Click to place. Drag to size it. Shift keeps placing. , and . turn it, Page Up and Down raise it")
	_place_ghosts(get_viewport().get_mouse_position())
	panel.refresh()

func drop_ghosts() -> void:
	if ghosts.is_empty():
		return
	ghosts.clear()
	_placed.clear()
	_ghost_anchor = null
	gizmo.ghost = {}
	view.show_ghosts([])
	if panel:
		panel.refresh()

# Where the pointer says something should stand, or null.
func _spot(mouse: Vector2) -> Variant:
	var line := gizmo.ray(mouse)
	var hit := view.surface(line[0], line[1])
	var at: Vector3
	if hit.is_empty():
		var level: Variant = Plane(Vector3.UP, 0.0).intersects_ray(line[0], line[1])
		if level == null or level.distance_to(line[0]) > 400.0:
			return null
		at = level
	else:
		at = hit.at
		if absf(hit.normal.y) < 0.5:
			# Against a wall, stand in front of it.
			var box := MapMath.reach(ghosts)
			at += hit.normal * (box.size * 0.5).dot(hit.normal.abs())
	return Vector3(MapMath.rounded(at.x, gizmo.grid), at.y + _ghost_lift, MapMath.rounded(at.z, gizmo.grid))

func _place_ghosts(mouse: Vector2) -> void:
	var spot: Variant = _spot(mouse)
	if spot == null:
		return
	_placed.clear()
	for piece in ghosts:
		var there := MapMath.moved(MapMath.turned(piece, Vector3.ZERO, _ghost_yaw), spot)
		if ghosts.size() == 1 and piece.kind in Pieces.HUNG:
			there.at.y += Pieces.box_of(piece).size.y
		_placed.append(there)
	_show_ghosts()

func _show_ghosts() -> void:
	gizmo.ghost = _placed[0] if _placed.size() == 1 else {}
	view.show_ghosts(_placed)

# Draw the size of a new piece from where the button went down.
func _size_ghost(mouse: Vector2) -> void:
	if ghosts.size() != 1 or _ghost_anchor == null:
		_place_ghosts(mouse)
		return
	var piece := ghosts[0]
	var from: Vector3 = _ghost_anchor
	var made := MapMath.moved(MapMath.turned(piece, Vector3.ZERO, _ghost_yaw), from)
	if Pieces.spans(piece) and piece.kind != "retry":
		var to: Variant = _spot(mouse)
		if to == null or from.distance_to(to) < 0.5:
			return
		made.to = to
	else:
		var line := gizmo.ray(mouse)
		var to: Variant = Plane(Vector3.UP, from.y).intersects_ray(line[0], line[1])
		if to == null or from.distance_to(to) > 400.0:
			return
		var turn := Basis(Vector3.UP, deg_to_rad(made.yaw))
		var by: Vector3 = turn.inverse() * (to - from)
		for axis: int in [0, 2]:
			by[axis] = MapMath.rounded(by[axis], gizmo.grid)
		if Pieces.has_field(piece, "radius"):
			made = MapMath.with_extent(made, 0, maxf(0.2, by.slide(Vector3.UP).length() * 2.0))
		else:
			for axis: int in [0, 2]:
				if MapMath.extent(made, axis) > 0.0 and absf(by[axis]) > 0.05:
					made = MapMath.with_extent(made, axis, absf(by[axis]))
					made.at += turn[axis] * by[axis] * 0.5
	if piece.kind in Pieces.HUNG:
		made.at.y += Pieces.box_of(piece).size.y
	_placed.assign([made])
	_show_ghosts()

func _turn_ghosts(steps: float) -> void:
	_ghost_yaw = wrapf(_ghost_yaw + steps * (gizmo.angle if gizmo.angle > 0.0 else 1.0), -180.0, 180.0)
	_place_ghosts(get_viewport().get_mouse_position())

func _put_down(keep: bool) -> void:
	_ghost_anchor = null
	if _placed.is_empty():
		return
	var made := _placed.duplicate()
	var ids: Array[int] = []
	work.change("Add %s" % _ghost_name.to_lower(), func() -> void:
		var group := work.open_group()
		for piece: Dictionary in made:
			ids.append(work.add(piece, group)))
	if keep:
		panel.say("%d more. Let go of Shift for the last one" % ids.size() if ids.size() > 1 else "Placed. Let go of Shift for the last one")
		return
	drop_ghosts()
	work.choose(ids)

# --- Changing the selection ----------------------------------------------

# Change every selected piece on its own, as one step.
func edit_each(sort: String, action: Callable, merge := false) -> void:
	if work.chosen.is_empty():
		return
	work.change(sort, func() -> void:
		for piece in work.selection():
			work.put(action.call(piece)), merge)

func nudge(by: Vector3) -> void:
	edit_each("Nudge", func(piece: Dictionary) -> Dictionary: return MapMath.moved(piece, by), true)

# The way along the map that is nearest to a way on the screen.
func _map_way(way: Vector3) -> Vector3:
	var out := Vector3(0, 0, 0)
	var across := (Basis(Vector3.UP, 0.0 if _from_above else _yaw) * way)
	var axis := 0 if absf(across.x) >= absf(across.z) else 2
	out[axis] = signf(across[axis])
	return out

func turn(degrees: float) -> void:
	var about := gizmo.pivot()
	edit_each("Turn", func(piece: Dictionary) -> Dictionary: return MapMath.turned(piece, about, degrees), true)

func drop_to_ground() -> void:
	var skip := {}
	for id in work.chosen:
		skip[id] = true
	edit_each("Drop", func(piece: Dictionary) -> Dictionary:
		var low := MapMath.bounds(piece).position.y
		var foot: Vector3 = piece.at
		var at := view.ground(Vector3(foot.x, low, foot.z), skip, 0.5)
		return piece if is_nan(at) else MapMath.moved(piece, Vector3.UP * (at - low)))

func delete() -> void:
	if work.chosen.is_empty():
		return
	var count := work.chosen.size()
	work.change("Delete", func() -> void: work.remove(work.chosen.keys()))
	panel.say("Deleted %d" % count)

# Copy the selection where it is and select the copies. Call inside a step.
func _copy_in_place() -> void:
	var before := work.selection()
	var made: Dictionary[int, int] = {}
	for piece in before:
		var copy: int = work.chosen[piece.id]
		made[work.add(piece, piece.group, copy)] = copy
	work.chosen.clear()
	work.chosen.assign(made)
	_copied.assign(made.keys())
	_copied_from.assign(before)

# The second time, the copy goes as far from the last one as that is from the
# first. So a row or a spiral is: copy, move, then copy again and again.
func duplicate_selection() -> void:
	if work.chosen.is_empty():
		return
	var repeat := _copied == work.chosen.keys() and not _copied.is_empty()
	var step := Vector3.ZERO
	var by := 0.0
	var about := Vector3.ZERO
	if repeat:
		var last := work.active()
		var first: Dictionary = _copied_from[-1]
		by = wrapf(last.yaw - first.yaw, -180.0, 180.0)
		about = last.at
		step = last.at - first.at
		# After a turn, the next step turns with it.
		step = step.rotated(Vector3.UP, deg_to_rad(by))
	work.change("Copy", func() -> void:
		_copy_in_place()
		for piece in work.selection():
			work.put(MapMath.moved(MapMath.turned(piece, about, by), step) if repeat else piece))
	panel.say("Copied again, with the same step" if repeat and step != Vector3.ZERO else "Copied in place. Move it, then Ctrl D repeats the step")

func swap(kind: String, fields := {}) -> void:
	edit_each("Swap", func(piece: Dictionary) -> Dictionary:
		var after := MapMath.swapped(piece, kind)
		after.merge(fields, true)
		return after)

func copy_out() -> void:
	if work.chosen.is_empty():
		return
	_clip = work.copy_text()
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(_clip)
	panel.say("Copied %d as text. It pastes into any map, or into a map file" % work.chosen.size())

func paste(in_place: bool) -> void:
	var words := DisplayServer.clipboard_get() if DisplayServer.get_name() != "headless" else _clip
	var pieces := MapWork.read_text(words)
	if pieces.is_empty():
		panel.say("There are no pieces on the clipboard")
	elif in_place:
		var ids: Array[int] = []
		work.change("Paste", func() -> void:
			var group := work.open_group()
			for piece in pieces:
				ids.append(work.add(piece, group)))
		work.choose(ids)
	else:
		hold(pieces, "Pasted pieces")

func group_selection() -> void:
	if work.chosen.is_empty():
		return
	work.change("Group", func() -> void:
		var made := work.new_group("Group")
		work.regroup(made)
		work.into = made)
	panel.show_group(work.into)

func veil(others: bool) -> void:
	for piece in work.file.pieces:
		if work.chosen.has(piece.id) != others:
			work.veiled[piece.id] = true
	if not others:
		work.chosen.clear()
	work.changed.emit()

func show_all() -> void:
	work.veiled.clear()
	work.hidden.clear()
	work.changed.emit()

# Arrange the selection. Run inside a step, from how things were before it.
func arrange(way: String, options: Dictionary, dice: int) -> void:
	var before := work.selection()
	var skip := {}
	for piece in before:
		skip[piece.id] = true
	var out := MapMath.arrange(way, before, options, dice, func(at: Vector3) -> float: return view.ground(at, skip))
	for piece: Dictionary in out.now:
		work.put(piece)
	for more: Array in out.more:
		var like: Dictionary = before[more[0]]
		var copy: int = work.chosen.get(like.id, 0)
		work.chosen[work.add(more[1], like.group, copy)] = copy
	view.sync()

func set_tool(to: int) -> void:
	_let_go()
	gizmo.tool = to as MapGizmo.Tool
	gizmo.tape.clear()
	if to == MapGizmo.Tool.MEASURE:
		panel.say("Click two points to see how far apart they are and what it takes to jump it")
	panel.refresh()

func step_grid(by: int) -> void:
	gizmo.grid = GRIDS[clampi(GRIDS.find(gizmo.grid) + by, 0, GRIDS.size() - 1)]
	panel.refresh()
	panel.say("Grid %s" % (("%s m" % gizmo.grid) if gizmo.grid > 0.0 else "off"))

# --- Files from outside --------------------------------------------------

func _dropped(files: PackedStringArray) -> void:
	if not is_open:
		return
	var added: Array[String] = []
	for path in files:
		var trouble := assets.take(path)
		if trouble != "":
			panel.say(trouble)
			return
		added.append(MapAssets.MODELS.path_join(path.get_file()))
	for path in added:
		view.renew(path)
	panel.refresh_palette()
	hold_kind("model", {"path": added[-1]})

# --- Keys ----------------------------------------------------------------

# Anything typed into a box has been taken before it gets here.
func _unhandled_key_input(event: InputEvent) -> void:
	if not is_open or panel == null or not event.pressed or _looking:
		return
	if _key(event):
		get_viewport().set_input_as_handled()

func _key(event: InputEventKey) -> bool:
	var step := gizmo.grid if gizmo.grid > 0.0 else 0.1
	var degrees := gizmo.angle if gizmo.angle > 0.0 else 1.0
	if event.ctrl_pressed or event.meta_pressed:
		match event.keycode:
			KEY_S: save()
			KEY_Z: redo() if event.shift_pressed else undo()
			KEY_Y: redo()
			KEY_D: duplicate_selection()
			KEY_C: copy_out()
			KEY_X:
				copy_out()
				delete()
			KEY_V: paste(event.shift_pressed)
			KEY_A: work.choose_all()
			KEY_G: group_selection()
			KEY_F5: leave("walk")
			_: return false
		return true
	# Held keys repeat only where that makes sense.
	if event.echo and event.keycode not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN, KEY_COMMA, KEY_PERIOD]:
		return false
	match event.keycode:
		KEY_F5: leave("fight" if event.shift_pressed else "play")
		KEY_F1: panel.toggle_keys()
		KEY_ESCAPE: _back_out()
		KEY_TAB: panel.toggle_sides()
		KEY_SPACE: panel.find_piece()
		KEY_Q: set_tool(MapGizmo.Tool.SELECT)
		KEY_W: set_tool(MapGizmo.Tool.MOVE)
		KEY_E: set_tool(MapGizmo.Tool.TURN)
		KEY_R: set_tool(MapGizmo.Tool.SIZE)
		KEY_M: set_tool(MapGizmo.Tool.MEASURE)
		KEY_F: focus()
		KEY_T: look_from_above(not _from_above)
		KEY_V:
			view.set_as_played(not view.as_played)
			gizmo.quiet = view.as_played
			view.light()
			panel.refresh()
		KEY_B:
			view.set_marks(not view.marks_on)
			panel.refresh()
		KEY_X:
			gizmo.own_axes = not gizmo.own_axes
			panel.refresh()
		KEY_C: _pick_up()
		KEY_G: work.choose_alike()
		KEY_H:
			if event.alt_pressed:
				show_all()
			elif not work.chosen.is_empty():
				veil(event.shift_pressed)
		KEY_BRACKETLEFT: step_grid(-1)
		KEY_BRACKETRIGHT: step_grid(1)
		KEY_COMMA, KEY_PERIOD:
			var way := 1.0 if event.keycode == KEY_COMMA else -1.0
			if ghosts.is_empty():
				turn(way * degrees)
			else:
				_turn_ghosts(way)
		KEY_PAGEUP, KEY_PAGEDOWN:
			var up := step if event.keycode == KEY_PAGEUP else -step
			if ghosts.is_empty():
				nudge(Vector3.UP * up)
			else:
				_ghost_lift += up
				_place_ghosts(get_viewport().get_mouse_position())
		KEY_LEFT: nudge(_map_way(Vector3.LEFT) * step)
		KEY_RIGHT: nudge(_map_way(Vector3.RIGHT) * step)
		KEY_UP: nudge(_map_way(Vector3.FORWARD) * step)
		KEY_DOWN: nudge(_map_way(Vector3.BACK) * step)
		KEY_END: drop_to_ground()
		KEY_DELETE, KEY_BACKSPACE: delete()
		_: return false
	return true

# Take a copy of what is under the pointer in hand.
func _pick_up() -> void:
	var line := gizmo.ray(get_viewport().get_mouse_position())
	var hit := view.pick(line[0], line[1])
	if hit.is_empty():
		return
	var piece: Dictionary = hit.each.piece
	hold([piece], Pieces.title(piece))
	_ghost_yaw = 0.0

func _back_out() -> void:
	if gizmo.dragging():
		gizmo.cancel()
		_press = {}
	elif panel.close_top():
		pass
	elif not ghosts.is_empty():
		drop_ghosts()
	elif not gizmo.tape.is_empty():
		gizmo.tape.clear()
	elif not work.chosen.is_empty():
		work.choose([])
	else:
		panel.say("F5 plays from here. Leave is at the top right")
