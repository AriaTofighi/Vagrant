extends SceneTree

# Headless check of the map editor: the map files, the sums, undo and files, and
# the editor itself, worked with real clicks and keys. It never writes to maps/.
# Pass any of files, maths, work, hands, title, panel, play to run only those.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const MapView = preload("res://editor/map_view.gd")
const MapEditor = preload("res://editor/map_editor.gd")
const MapIssues = preload("res://editor/map_issues.gd")
const SIZES: Array[Vector2i] = [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1440, 810), Vector2i(1920, 1200), Vector2i(3440, 1440)]

var seat := Node.new()
var game: Practice
var editor: MapEditor
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	print("  ok   " if ok else "  FAIL ", label)
	if not ok:
		failures.append(label)

func begin() -> void:
	var before := {}
	for place: String in MapFile.PLACES:
		before[place] = FileAccess.get_file_as_string(MapFile.path_of(place))
	var wanted := OS.get_cmdline_user_args()
	for part: Array in [["files", check_files], ["maths", check_maths], ["work", check_work], ["hands", check_hands], ["title", check_title], ["panel", check_panel], ["play", check_play]]:
		if wanted.is_empty() or wanted.has(part[0]):
			print(part[0])
			await part[1].call()
	for place: String in before:
		if before[place] != FileAccess.get_file_as_string(MapFile.path_of(place)):
			expect(false, "the check left %s alone" % place)
	if game:
		game.fx.audio.clear()
	print("MAP_EDITOR_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

func piece(kind: String, at: Vector3, fields := {}) -> Dictionary:
	var out := Pieces.fresh(kind, at)
	out.merge(fields, true)
	return out

func frames(count := 2) -> void:
	for i in count:
		await process_frame

# --- Files ---------------------------------------------------------------

func check_files() -> void:
	for place: String in MapFile.PLACES:
		var words := FileAccess.get_file_as_string(MapFile.path_of(place)).replace("\r\n", "\n")
		var file: MapFile = MapFile.read(words)
		expect(file.trouble == "" and file.text() == words, "%s reads and writes back the same" % place)
		expect(file.pieces.all(func(each: Dictionary) -> bool: return Pieces.known(each)), "and every piece is known")
	# A repeat puts its copies where the numbers say, and finds its way back.
	var group := {"name": "A", "count": 4, "turn": 90.0, "step": Vector3(0, 2, 0), "about": Vector3(5, 0, 0), "mirror": "x"}
	var one := piece("rack", Vector3(10, 0, 3), {"yaw": 20.0})
	var back := true
	for copy in MapFile.copies(group):
		var there := MapFile.copied(one, group, copy)
		var home := MapFile.uncopied(there, group, copy)
		back = back and home.at.is_equal_approx(one.at) and absf(wrapf(home.yaw - one.yaw, -180, 180)) < 0.01
	expect(MapFile.copies(group) == 8 and back, "a repeat makes 8 copies, and each leads back to the first")
	expect(MapFile.copied(one, group, 1).at.is_equal_approx(Vector3(8, 2, -5)), "a quarter turn lands where it should")
	var odd: MapFile = MapFile.read("{\"groups\": [{\"name\": \"A\", \"pieces\": [{\"kind\": \"later\", \"at\": [1, 2, 3], \"new\": 4}]}]}")
	expect(odd.text().contains("\"new\""), "a piece from a later version survives saving")
	expect(MapFile.read("{\"groups\": [}").trouble != "", "a broken file says so")

# --- Sums ----------------------------------------------------------------

func check_maths() -> void:
	var value := func(words: String, now: float) -> float: return MapMath.worked(MapMath.sum(words), now, piece("block", Vector3(3, 0, 0)), 1, 5, 0.5)
	expect(is_equal_approx(value.call("5/2", 0), 2.5) and is_equal_approx(value.call("+=3", 4), 7.0) and is_equal_approx(value.call("*=1.5", 4), 6.0)
		and is_equal_approx(value.call("-=1/2", 4), 3.5) and is_equal_approx(value.call("x + w*i + t", 0), 9.25), "sums work out")
	expect(MapMath.sum("2 +* 3") == null and MapMath.sum("nonsense(") == null and MapMath.sum("") == null, "and nonsense does nothing")
	var row: Array[Dictionary] = [piece("block", Vector3(0, 0, 0), {"size": Vector3(2, 2, 2)}), piece("block", Vector3(5, 0, 1), {"size": Vector3(4, 3, 2), "tint": Color.RED}),
		piece("block", Vector3(20, 0, 0), {"size": Vector3(2, 4, 2)})]
	var kept := row.duplicate(true)
	var run := func(way: String, change: Dictionary, from: Array[Dictionary] = row, dice := 1) -> Dictionary:
		var with := MapMath.options(way)
		with.merge(change, true)
		return MapMath.arrange(way, from, with, dice, func(_at: Vector3) -> float: return 3.0)
	for way: String in MapMath.WAYS:
		var out: Dictionary = run.call(way, {})
		expect(out.now.size() == 3 and row == kept, "%s changes no piece it was given" % way)
	var one: Array[Dictionary] = [row[0]]
	var line: Dictionary = run.call("Line", {"Copies": 3, "Step": Vector3(4, 1, 0)}, one)
	expect(line.more.size() == 3 and line.more[2][1].at.is_equal_approx(Vector3(12, 3, 0)), "a line steps evenly")
	var side: Array[Dictionary] = [piece("rack", Vector3(10, 0, 0))]
	var ring: Dictionary = run.call("Ring", {"Copies": 3}, side)
	expect(ring.more.size() == 3 and ring.more[0][1].at.is_equal_approx(Vector3(0, 0, -10)) and is_equal_approx(ring.more[0][1].yaw, 90.0), "a ring closes in quarters")
	expect(run.call("Grid", {"Across": 3, "Up": 2, "Deep": 2}, one).more.size() == 11, "a grid of 12 makes 11 copies")
	var spread: Dictionary = run.call("Space evenly", {})
	expect(is_equal_approx(spread.now[1].at.x, 10.0), "even gaps count the size of each piece")
	var lined: Dictionary = run.call("Align", {"Along": 2, "By": 1})
	expect(lined.now.all(func(each: Dictionary) -> bool: return is_zero_approx(each.at.z)), "align follows the last one picked")
	var dealt: Dictionary = run.call("Shuffle", {"Places": true, "Colours": true}, row, 5)
	var places: Array = dealt.now.map(func(each: Dictionary) -> float: return each.at.x)
	places.sort()
	expect(places == [0.0, 5.0, 20.0] and dealt.now.filter(func(each: Dictionary) -> bool: return each.get("tint") == Color.RED).size() == 1, "a shuffle deals out what was there")
	expect(run.call("Shuffle", {}, row, 5).now == run.call("Shuffle", {}, row, 5).now, "and the same dice deal the same")
	var thrown: Dictionary = run.call("Scatter", {"Copies": 30, "Radius": 40.0, "Gap": 1.0}, one)
	var apart := true
	for i in thrown.more.size():
		for j in i:
			apart = apart and thrown.more[i][1].at.distance_to(thrown.more[j][1].at) > 1.0
	expect(thrown.more.size() == 30 and apart and thrown.more.all(func(each: Array) -> bool: return is_equal_approx(each[1].at.y, 3.0)), "a scatter keeps its gaps and lands on the ground")
	var filled: Dictionary = run.call("Between", {"Pieces": 3})
	expect(filled.more.size() == 3 and filled.more[1][1].at.is_equal_approx(Vector3(10, 0, 0)) and is_equal_approx(filled.more[1][1].size.y, 3.0), "between blends place and size")
	var wave: Dictionary = run.call("Formula", {"Y": "i*2", "Height": "h+1", "Turn": "i*15"})
	expect(is_equal_approx(wave.now[2].at.y, 4.0) and is_equal_approx(wave.now[0].size.y, 3.0) and is_equal_approx(wave.now[1].yaw, 15.0), "a formula sets several numbers at once")
	var twice: Dictionary = run.call("Mirror", {"About": 1})
	expect(twice.more.size() == 3 and is_equal_approx(twice.more[2][1].at.x, -20.0), "a mirror keeps the original")
	# Any kind can become any other without losing its place.
	var sound := true
	for from: String in Pieces.KINDS:
		for to: String in Pieces.KINDS:
			var after := MapMath.swapped(piece(from, Vector3(4, 1, 2)), to)
			sound = sound and after.kind == to and after.at.is_finite() and after.at.distance_to(Vector3(4, 1, 2)) < 45.0 and after.has("to") == Pieces.KINDS[to].has("to")
	expect(sound, "every kind swaps for every other")
	var tall := MapMath.swapped(piece("rack", Vector3.ZERO, {"size": Vector3(6, 9, 3)}), "block")
	expect(tall.size.is_equal_approx(Vector3(6, 9, 3)), "and keeps its size")
	var pulled := Pieces.stretched(row[0], 0, 1, 2.0)
	expect(is_equal_approx(pulled.size.x, 4.0) and is_equal_approx(pulled.at.x, 1.0), "pulling a face leaves the other side where it was")
	expect(MapIssues.reach(Vector3.ZERO, Vector3(7, 0, 0)) == "A jump at a run" and MapIssues.reach(Vector3.ZERO, Vector3(60, 0, 0)) == "Too far to jump", "the tape knows what a jump clears")

# --- The document --------------------------------------------------------

func check_work() -> void:
	var work := MapWork.new("Server Central")
	var words := work.file.text()
	expect(not work.dirty and work.saved_text == words, "a map opens clean")
	var rack: Dictionary = work.file.pieces.filter(func(each: Dictionary) -> bool: return each.kind == "rack" and each.group == "Sides")[0]
	# Move the third copy. The first follows, turned the other way.
	work.choose([rack.id], 2)
	var there := work.active()
	work.change("Move", func() -> void: work.put(MapMath.moved(there, Vector3(3, 0, 0))))
	expect(work.stored(rack.id).at.is_equal_approx(rack.at + Vector3(-3, 0, 0)) and work.active().at.is_equal_approx(there.at + Vector3(3, 0, 0)), "moving one copy moves them all")
	expect(work.dirty and work.can_undo(), "and the map has changed")
	work.undo()
	expect(work.file.text() == words and not work.dirty, "undo puts it back exactly")
	work.redo()
	expect(work.dirty, "redo does it again")
	work.undo()
	for i in 5:
		work.change("Nudge", func() -> void: work.put(MapMath.moved(work.active(), Vector3.UP)), true)
	work.undo()
	expect(work.file.text() == words, "quick nudges undo as one")
	work.change("Nothing", func() -> void: pass)
	expect(not work.can_undo(), "a step that changes nothing is not kept")
	work.change("Unroll", func() -> void: work.unroll("Sides"))
	var plain: Array = MapFile.saved("Server Central").all().map(func(each: Dictionary) -> String: return "%s %s" % [each.kind, each.at.snapped(Vector3.ONE * 0.01) + Vector3.ZERO])
	var real: Array = work.file.all().map(func(each: Dictionary) -> String: return "%s %s" % [each.kind, each.at.snapped(Vector3.ONE * 0.01) + Vector3.ZERO])
	plain.sort()
	real.sort()
	expect(plain == real and work.file.group_of(rack).count == 1, "making copies real leaves everything where it was")
	work.undo()
	work.change("Rename", func() -> void: work.set_group("Sides", "name", "Corners"))
	expect(work.file.group_at("Corners 2") >= 0 and work.file.members("Corners 2").size() > 10 and work.file.members("Sides").is_empty(), "a name that is taken gets a number")
	work.undo()
	work.choose([rack.id])
	var line := work.copy_text()
	var pasted := MapWork.read_text(line)
	expect(pasted.size() == 1 and pasted[0].at.is_equal_approx(rack.at) and MapWork.read_text("hello").is_empty(), "pieces copy as text and back")
	work.change("Delete", func() -> void: work.remove([rack.id]))
	expect(work.stored(rack.id).is_empty() and work.chosen.is_empty(), "delete lets go of the piece")
	var out := "user://map_editor_check.json"
	expect(work.save(out) == "" and MapFile.read(FileAccess.get_file_as_string(out)).pieces.size() == work.file.pieces.size(), "it saves")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(out))
	work.undo()
	# A version from outside keeps what did not change selected.
	work.choose([rack.id])
	var other: MapFile = MapFile.saved("Server Central")
	other.pieces.pop_back()
	work.take_in(other, "Reload")
	expect(work.chosen.has(rack.id) and work.file.pieces.size() == other.pieces.size(), "a new version of the file keeps the selection")

# --- With the mouse and keys ---------------------------------------------

func start(place := "Server Central") -> void:
	if editor:
		editor.leave("back")
		await frames()
		for each: String in editor.works.keys():
			editor.works[each].forget_recovery()
		editor.works.clear()
		editor._built.clear()
		MapFile.trials.clear()
	else:
		root.size = Vector2i(1440, 810)
		root.add_child(seat)
		game = BareGame.new()
		game.automated = true
		game.load_saved_settings = false
		seat.add_child(game)
		game.set_physics_process(false)
		editor = MapEditor.new(game)
		seat.add_child(editor)
		await physics_frame
		game.reset()
	editor.open(place)
	await frames(3)

func press(code: Key, ctrl := false, shift := false, alt := false) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		event.ctrl_pressed = ctrl
		event.shift_pressed = shift
		event.alt_pressed = alt
		root.push_input(event)
	await frames()

func mouse(at: Vector2, button := MOUSE_BUTTON_NONE, down := true, mods := {}, twice := false) -> void:
	var event: InputEventMouse
	if button == MOUSE_BUTTON_NONE:
		event = InputEventMouseMotion.new()
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if mods.get("held", false) else 0
	else:
		event = InputEventMouseButton.new()
		event.button_index = button
		event.pressed = down
		event.double_click = twice
	event.position = at
	event.global_position = at
	event.ctrl_pressed = mods.get("ctrl", false)
	event.shift_pressed = mods.get("shift", false)
	event.alt_pressed = mods.get("alt", false)
	root.push_input(event)

func click(at: Vector2, mods := {}, twice := false) -> void:
	mouse(at)
	mouse(at, MOUSE_BUTTON_LEFT, true, mods, twice)
	mouse(at, MOUSE_BUTTON_LEFT, false, mods)
	await frames()

func drag(from: Vector2, to: Vector2, mods := {}) -> void:
	mouse(from)
	mouse(from, MOUSE_BUTTON_LEFT, true, mods)
	var held := mods.duplicate()
	held.held = true
	for i in range(1, 9):
		mouse(from.lerp(to, i / 8.0), MOUSE_BUTTON_NONE, true, held)
	mouse(to, MOUSE_BUTTON_LEFT, false, mods)
	await frames()

func spot(at: Vector3) -> Vector2:
	return editor.camera.unproject_position(at)

func look(from: Vector3, at: Vector3) -> void:
	editor._set_eye(Transform3D(Basis.looking_at(at - from, Vector3.UP), from))
	await frames()

func check_hands() -> void:
	await start("The White Room")
	expect(editor.is_open and not game.is_inside_tree() and editor.camera.current, "the editor takes the place of the game")
	var work := editor.work
	# Put a block on open floor, sized by dragging, and work on it.
	await look(Vector3(0, 34, 60), Vector3(0, 0, 34))
	editor.gizmo.grid = 1.0
	editor.hold_kind("block")
	await drag(spot(Vector3(4, 0, 34)), spot(Vector3(10, 0, 38)))
	expect(work.chosen.size() == 1 and work.active().kind == "block", "a drag puts down a block")
	var block := work.active()
	expect(block.size.is_equal_approx(Vector3(6, 3, 4)) and block.at.is_equal_approx(Vector3(7, 0, 36)), "as big as the drag %s %s" % [block.size, block.at])
	expect(block.group == "Added" and editor.ghosts.is_empty(), "in a group of its own")
	var id: int = block.id
	await click(spot(Vector3(-20, 0, 44)))
	expect(not work.chosen.has(id), "a click elsewhere lets go")
	await click(spot(Vector3(7, 3, 36)))
	expect(work.chosen.keys() == [id], "a click picks it up again")
	await drag(spot(Vector3(7, 3, 36)), spot(Vector3(12, 3, 36)))
	expect(work.active().at.is_equal_approx(Vector3(12, 0, 36)), "dragging it slides it along the grid %s" % work.active().at)
	await drag(spot(Vector3(12, 3, 36)), spot(Vector3(12, 5, 36)), {"ctrl": true})
	expect(is_equal_approx(work.active().at.y, 2.0), "Ctrl lifts it %s" % work.active().at)
	await press(KEY_END)
	expect(is_zero_approx(work.active().at.y), "End drops it to the floor")
	await drag(spot(Vector3(12, 1.5, 38)), spot(Vector3(12, 1.5, 40)), {"shift": true})
	expect(is_equal_approx(work.active().size.z, 6.0) and is_equal_approx(work.active().at.z, 37.0), "Shift pulls the face it touched %s" % work.active().size)
	await press(KEY_Z, true)
	var before := work.file.pieces.size()
	await drag(spot(Vector3(12, 3, 36)), spot(Vector3(12, 3, 42)), {"alt": true})
	expect(work.file.pieces.size() == before + 1 and work.chosen.size() == 1 and not work.chosen.has(id), "Alt drags a copy away")
	await press(KEY_D, true)
	expect(work.file.pieces.size() == before + 2 and work.active().at.is_equal_approx(work.stored(id).at + Vector3(0, 0, 12)), "Ctrl D goes one step on %s" % work.active().at)
	await press(KEY_Z, true)
	await press(KEY_Z, true)
	expect(work.file.pieces.size() == before, "undo takes both back")
	work.choose([id])
	await press(KEY_R)
	var face: Dictionary = editor.gizmo.handles().filter(func(each: Dictionary) -> bool: return each.name == "face" and each.axis == 1 and each.side == 1)[0]
	var tall: float = work.active().size.y
	await drag(spot(face.at), spot(face.at + Vector3.UP * 3.0))
	expect(is_equal_approx(work.active().size.y, tall + 3.0) and is_zero_approx(work.active().at.y), "a handle makes it taller from the top")
	await press(KEY_W)
	var arrow: Dictionary = editor.gizmo.handles().filter(func(each: Dictionary) -> bool: return each.name == "axis" and each.axis == 0)[0]
	var x: float = work.active().at.x
	await drag(spot(arrow.at), spot(arrow.at + Vector3.LEFT * 4.0))
	expect(is_equal_approx(work.active().at.x, x - 4.0) and is_equal_approx(work.active().at.z, 36.0), "an arrow moves it one way only %s" % work.active().at)
	await press(KEY_COMMA)
	expect(is_equal_approx(work.active().yaw, 15.0), "a comma turns it")
	await press(KEY_RIGHT)
	expect(is_equal_approx(work.active().at.x, x - 3.0), "an arrow key nudges it")
	# A drag that is called off leaves nothing behind.
	var held := work.active().duplicate()
	mouse(spot(Vector3(held.at) + Vector3.UP * held.size.y))
	mouse(spot(Vector3(held.at) + Vector3.UP * held.size.y), MOUSE_BUTTON_LEFT, true)
	mouse(spot(Vector3(held.at) + Vector3(5, held.size.y, 3)), MOUSE_BUTTON_NONE, true, {"held": true})
	mouse(spot(Vector3(held.at) + Vector3(6, held.size.y, 3)), MOUSE_BUTTON_NONE, true, {"held": true})
	expect(editor.gizmo.dragging(), "a drag is going on")
	await press(KEY_ESCAPE)
	mouse(Vector2(700, 400), MOUSE_BUTTON_LEFT, false)
	expect(work.active().at.is_equal_approx(held.at) and not editor.gizmo.dragging(), "Esc calls it off")
	# A ramp is drawn from its foot to whatever is under the pointer.
	editor.hold_kind("ramp")
	await drag(spot(Vector3(-14, 0, 40)), spot(Vector3(-4, 0, 40)))
	expect(work.active().kind == "ramp" and work.active().to.is_equal_approx(Vector3(-4, 0, 40)), "a slope runs from the press to the release")
	await press(KEY_Q)
	var end: Dictionary = editor.gizmo.handles().filter(func(each: Dictionary) -> bool: return each.name == "to")[0]
	await drag(spot(end.at), spot(end.at + Vector3.UP * 4.0), {"ctrl": true})
	expect(is_equal_approx(work.active().to.y, 4.0) and is_zero_approx(work.active().at.y), "and its end lifts on its own")
	# Boxes, groups and what is alike.
	work.choose([])
	await drag(Vector2(420, 90), Vector2(1080, 720))
	expect(work.chosen.has(id) and work.chosen.size() >= 2, "a box picks up what is inside it (%d)" % work.chosen.size())
	await press(KEY_G, true)
	expect(work.selection().all(func(each: Dictionary) -> bool: return each.group == work.into), "Ctrl G groups it")
	var many := work.chosen.size()
	await press(KEY_C, true)
	await press(KEY_V, true)
	expect(editor.ghosts.size() == many, "a paste waits in hand")
	await press(KEY_ESCAPE)
	expect(editor.ghosts.is_empty(), "and Esc drops it")
	await press(KEY_V, true, true)
	expect(work.chosen.size() == many, "Ctrl Shift V pastes in place")
	await press(KEY_DELETE)
	await press(KEY_H, false, false, true)
	# Copies of a repeat move together.
	await editor.load_map("Server Central")
	await frames(3)
	var rack: Dictionary = editor.work.file.pieces.filter(func(each: Dictionary) -> bool: return each.kind == "rack" and each.group == "Sides")[0]
	editor.work.choose([rack.id], 1)
	await press(KEY_PAGEUP)
	var heights := range(4).map(func(copy: int) -> float: return editor.view.at(rack.id, copy).piece.at.y)
	expect(heights == [1.0, 1.0, 1.0, 1.0], "a nudge reaches all four copies %s" % [heights])
	expect(editor.view.at(rack.id, 3).node.is_inside_tree() and not editor.view.at(rack.id, 3).carried, "and they are built again")
	# Keys that menus like to take.
	await press(KEY_TAB)
	expect(not editor.panel._sides[0].visible, "Tab clears the sides away")
	await press(KEY_SPACE)
	expect(editor.panel._sides[0].visible and editor.panel._search.has_focus(), "Space goes to the search")
	editor.panel._search.text = "vent"
	editor.panel._filter()
	await press(KEY_ENTER)
	expect(editor.ghosts.size() == 1 and editor.ghosts[0].kind == "vent" and not editor.panel._search.has_focus(), "Enter takes the first one found")
	await press(KEY_ESCAPE)
	# The plan from above, and the tape.
	await press(KEY_T)
	expect(editor.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "T looks from above")
	await press(KEY_M)
	await click(Vector2(600, 400))
	await click(Vector2(700, 400))
	expect(editor.gizmo.tape.size() == 2 and editor.gizmo.tape_note.contains("across"), "the tape measures")
	await press(KEY_T)
	await press(KEY_Q)
	expect(editor.camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "and T again looks from the side")

# --- From the title and the Dev page ----------------------------------------

func check_title() -> void:
	# The real front end, with nothing saved.
	var place := Node.new()
	root.add_child(place)
	var world := Practice.new()
	world.load_saved_settings = false
	place.add_child(world)
	world.fx.audio.in_game = false
	var maps := MapEditor.new(world)
	place.add_child(maps)
	world.menu.map_requested.connect(maps.open)
	await frames(4)
	expect(world.at_home and maps.can_open(), "it opens from the title")
	await press(KEY_F5)
	await frames(2)
	expect(maps.is_open and not world.is_inside_tree() and maps.work.place != "", "F5 there opens the last map")
	maps.leave("back")
	await frames(2)
	expect(world.at_home and world.home.visible and not maps.is_open, "Leave goes back to the title")
	world.open_settings()
	await frames(2)
	var row: Array[Node] = world.menu.find_children("*", "Button", true, false).filter(func(each: Button) -> bool: return each.text.contains("F5"))
	expect(row.size() == 1, "Settings, Dev has a button for it")
	(row[0] as Button).pressed.emit()
	await frames(3)
	expect(maps.is_open and not world.menu.visible and not paused, "and it opens the editor")
	maps.load_map("Memory Lane")
	await frames(2)
	await press(KEY_F5, false, true)
	expect(not world.at_home and not world.home.visible and world.run != null and world.arena.title == "Memory Lane", "Shift F5 fights without going by the title")
	world.show_home()
	await frames(2)
	expect(world.at_home and world.home.visible and not world.walking, "and the title is there afterwards")
	place.queue_free()
	await frames(2)

# --- The menus -----------------------------------------------------------

func check_panel() -> void:
	await start("Memory Lane")
	var panel := editor.panel
	var work := editor.work
	for size: Vector2i in SIZES:
		root.size = size
		await frames(3)
		var area := Rect2(Vector2.ZERO, Vector2(size))
		for tab in 3:
			panel._right.current_tab = tab
			panel._left.current_tab = tab % 2
			await frames(3)
			var out: Array[String] = []
			for control: Control in panel.find_children("*", "Control", true, false):
				if control.scale != Vector2.ONE:
					out.append("%s is scaled" % control.name)
				if control.is_visible_in_tree() and (control is Button or control is LineEdit) and _seen(control):
					var box := control.get_global_rect()
					if not area.grow(1.0).encloses(box) and not _scrolls(control):
						out.append("%s %s at %s" % [control.get_class(), control.get("text"), box])
			expect(out.is_empty(), "%s page %d fits %s" % [size, tab, out.slice(0, 4)])
		expect(panel._sides[0].get_global_rect().end.x < panel._sides[1].get_global_rect().position.x - size.x * 0.25, "with room for the map between")
	root.size = Vector2i(1440, 810)
	panel._right.current_tab = 0
	await frames(3)
	# Type into the boxes. A sum works across the whole selection.
	var chips: Array = work.file.pieces.filter(func(each: Dictionary) -> bool: return each.kind == "chip")
	work.choose(chips.slice(0, 3).map(func(each: Dictionary) -> int: return each.id))
	await frames(3)
	var boxes: Array[MapEditor.MapPanel.NumberBox] = []
	boxes.assign(panel._piece_box.find_children("*", "LineEdit", true, false).filter(func(box: Node) -> bool: return box is MapEditor.MapPanel.NumberBox))
	var heights: Array = work.selection().map(func(each: Dictionary) -> float: return each.at.y)
	boxes[1].grab_focus()
	boxes[1].text = "+=i+1"
	boxes[1].text_submitted.emit(boxes[1].text)
	await frames(3)
	expect(work.selection().map(func(each: Dictionary) -> float: return each.at.y) == [heights[0] + 1.0, heights[1] + 2.0, heights[2] + 3.0], "a sum in a box changes each piece by its own number")
	expect(boxes[1].placeholder_text == "mixed" or boxes[1].text != "", "the box says when they differ")
	await press(KEY_Z, true)
	expect(work.selection().map(func(each: Dictionary) -> float: return each.at.y) == heights, "as one step")
	# An arrangement stays live until something else happens.
	work.choose([chips[0].id])
	var count := work.file.pieces.size()
	panel._show_way("Line")
	panel.apply_way()
	expect(work.file.pieces.size() == count + 4, "Apply makes the copies")
	panel._set_option("Copies", 9)
	expect(work.file.pieces.size() == count + 9, "and changing the number changes them")
	await press(KEY_Z, true)
	expect(work.file.pieces.size() == count and not work.in_step(), "one undo takes it all back")
	panel._set_option("Copies", 4)
	expect(work.file.pieces.size() == count, "and the numbers let go")
	# Swap through the list.
	work.choose([chips[0].id])
	panel._set_swapping(true)
	panel._tiles["tablet"].pressed.emit()
	await frames()
	expect(work.active().kind == "tablet" and work.active().at.is_equal_approx(chips[0].at), "a swap keeps the place")
	await press(KEY_Z, true)
	# The light.
	var energy: float = editor.view.stage.sun.light_energy
	work.change("Light", func() -> void: work.file.look.sun_energy = 3.0)
	await frames()
	expect(is_equal_approx(editor.view.stage.sun.light_energy, 3.0), "the light changes at once")
	await press(KEY_Z, true)
	expect(is_equal_approx(editor.view.stage.sun.light_energy, energy), "and undo puts it back")
	for place: String in MapFile.PLACES:
		editor.load_map(place)
		await frames(4)
		var cost := editor.view.budget()
		print("  %s: %d worth a look, %d triangles, %d solids" % [place, panel._issues.size(), cost.triangles, cost.bodies])
		for issue in panel._issues:
			print("    ", issue.text)
		expect(panel._issues.size() <= 4 and cost.triangles < MapIssues.TRIANGLES, "%s has little to complain about" % place)
	# Break it and see whether anyone notices.
	editor.load_map("The White Room")
	work = editor.work
	work.change("Break", func() -> void:
		var pad: Dictionary = work.file.pieces.filter(func(each: Dictionary) -> bool: return each.kind == "pad")[0]
		work.choose([pad.id])
		work.put(MapMath.moved(pad, Vector3.UP * 9.0))
		work.add(piece("ramp", Vector3(0, 0, 40), {"to": Vector3(0, 20, 34)}), work.open_group())
		work.add(piece("start", Vector3(3, 0, 3)), work.open_group()))
	await frames()
	panel.refresh_issues()
	await frames(3)
	var words := "\n".join(panel._issues.map(func(issue: Dictionary) -> String: return issue.text))
	expect(words.contains("in the air") and words.contains("Machines stop") and words.contains("More than one player start"), "it finds a floating pad, a steep ramp and a second start")

func _seen(control: Control) -> bool:
	return control.size.x > 1.0 and control.size.y > 1.0

func _scrolls(control: Node) -> bool:
	while control:
		if control is ScrollContainer:
			return true
		control = control.get_parent()
	return false

# --- Playing it ----------------------------------------------------------

func check_play() -> void:
	await start("Server Central")
	var work := editor.work
	work.change("Add", func() -> void: work.add(piece("block", Vector3(0, 0, 10), {"size": Vector3(8, 2, 8)}), work.open_group()))
	await look(Vector3(0, 6, 10), Vector3(0, 2, -20))
	await press(KEY_F5, true)
	expect(not editor.is_open and game.is_inside_tree() and game.walking and game.arena.title == "Server Central", "F5 with Ctrl walks round the map")
	expect(game.player.position.is_equal_approx(Vector3(0, 2.02, 10)), "from under the camera, on the new block %s" % game.player.position)
	for i in 60:
		game.step_local(Practice.Command.new(), 1.0 / 120.0)
		await physics_frame
	expect(game.player.is_on_floor() and absf(game.player.position.y - 2.0) < 0.1 and game.enemies.is_empty(), "the block holds, and nobody is there")
	game.reset()
	expect(game.walking and game.run == null and game.player.position.is_equal_approx(Vector3(0, 2.02, 10)), "a reset starts from the same spot")
	game.open_settings()
	game.close_settings()
	expect(game.walking and game.arena != null, "the settings leave it running")
	game.cam.yaw = 1.0
	await press(KEY_F5)
	await frames(2)
	expect(editor.is_open and absf(editor._yaw - 1.0) < 0.01 and editor.work == work and work.can_undo(), "F5 edits from there, with the undo steps kept")
	await look(Vector3(20, 9, 30), Vector3(0, 0, 0))
	await press(KEY_F5, false, true)
	expect(not game.walking and game.run != null and game.run.space == 1 and game.wave_spawner.active, "Shift F5 brings the machines")
	expect(game.run.developer_changed, "and the run does not count")
	expect(MapFile.trials.has("Server Central") and game.arena.file.members("Added").size() == 1, "on the map as edited")
	game.arena.set_meta("old", true)
	await press(KEY_F5)
	await frames(2)
	editor.work.change("Add", func() -> void: editor.work.add(piece("block", Vector3(30, 0, 30)), editor.work.open_group()))
	await press(KEY_F5)
	expect(game.run != null and game.run.space == 1 and not game.arena.has_meta("old") and game.arena.file.members("Added").size() == 2, "F5 from a run fights on, on the new map")
	await press(KEY_F5)
	await frames(2)
	editor.load_map("Memory Lane")
	await frames(2)
	await press(KEY_F5, false, true)
	expect(game.arena.title == "Memory Lane" and game.run.space == Practice.Levels.route().find("Memory Lane") + 1, "any Space can be fought in")
	await press(KEY_F5)
	await frames(2)
	# Practice builds itself again too.
	editor.load_map("Practice")
	await frames(2)
	var plates := editor.work.file.pieces.filter(func(each: Dictionary) -> bool: return each.kind == "plate").size()
	editor.work.change("Add", func() -> void: editor.work.add(piece("plate", Vector3(0, 4, -2)), editor.work.open_group()))
	await look(Vector3(0, 8, 8), Vector3(0, 4, -10))
	await press(KEY_F5)
	expect(game.arena == null and game.course.is_inside_tree() and game.range_root.get_child_count() == plates + 1, "Practice gets its new target")
	expect(absf(game.player.position.z - 8.0) < 0.1 and absf(game.player.position.y - 4.0) < 0.2, "and starts from the camera %s" % game.player.position)
	await press(KEY_F5)
	await frames(2)
	# With nothing unsaved, the game goes back to the files.
	for each: String in editor.works:
		while editor.works[each].can_undo():
			editor.works[each].undo()
	editor.leave("walk")
	expect(MapFile.trials.is_empty(), "undone edits leave no trace")
	editor.open()
	await frames(2)
