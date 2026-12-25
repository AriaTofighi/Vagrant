extends SceneTree

# Headless checks for the class on the Solo and Co-op pages, and for the lesson
# that teaches its Exploit.
const Practice = preload("res://practice.gd")
const MainMenu = preload("res://ui/main_menu.gd")
const ClassChoice = preload("res://ui/class_choice.gd")
const Classes = preload("res://run/classes.gd")
const Pause = preload("res://ui/pause.gd")
const Lessons = preload("res://run/lessons.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const SIZES: Array[Vector2i] = [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(3840, 2160)]
const DT := 1.0 / 120.0
const LONG_NOTE := "No code, because the join server did not answer. On the same network, friends can join at 192.168.100.100  or  192.168.200.200  or  192.168.300.300"
var game: Practice
var home: MainMenu
var failures := 0

func _initialize() -> void:
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	home = MainMenu.new()
	game.hud.get_parent().add_child(home)
	home.unlocks = game.unlocks
	home.setup_coop(game)
	home.configure_solo(game.menu)
	await physics_frame
	selector()
	await pages()
	await lessons()
	game.fx.audio.clear()
	print("CLASS_MENU_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func texts(node: Node) -> Array[String]:
	var found: Array[String] = []
	for label: Label in node.find_children("*", "Label", true, false):
		found.append(label.text)
	return found

func shows(choice: ClassChoice, id: String, records: Dictionary) -> bool:
	var words := texts(choice)
	var name_shown: bool = words.has(records[id].name) or (choice.picker != null and choice.picker.text == records[id].name)
	var glyphs: Array[String] = []
	for symbol: Symbol in choice._parts.find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n is Symbol):
		glyphs.append(symbol.id)
	for slot in ClassChoice.SLOTS:
		var part: String = records[id][slot.to_lower()]
		if not words.has(Classes.title(part)):
			return false
	return name_shown and glyphs.size() == 3 and glyphs.all(func(glyph: String) -> bool: return Symbol.Glyphs.LIST.has(glyph))

# One class is only shown. A second makes the name a dropdown.
func selector() -> void:
	for choice: ClassChoice in [home.starting_class, home.coop_page.starting_class]:
		expect((choice.picker != null) == (Classes.CLASSES.size() > 1), "a dropdown only when there is a choice")
		expect(shows(choice, Classes.FIRST, Classes.CLASSES), "shows the class and its parts")
	var two := Classes.CLASSES.duplicate(true)
	two["other"] = two[Classes.FIRST].duplicate()
	two["other"].name = "Other"
	var choice := ClassChoice.new(two)
	var picks: Array[String] = []
	choice.picked.connect(func(id: String) -> void: picks.append(id))
	choice.picker.select(1)
	choice.picker.item_selected.emit(1)
	expect(choice.class_id == "other" and picks == ["other"] and shows(choice, "other", two), "a second class can be picked")
	choice.free()
	for i in home.starting_weapon.item_count:
		expect(not home.starting_weapon.is_item_disabled(i) and not home.coop_page.weapon.is_item_disabled(i), "every weapon goes with it")
	home._show_solo()
	expect(home._start.has_focus(), "Start run is still one press away")

func pages() -> void:
	# Both pages use the theme that Settings restyles on a resize.
	for window in SIZES:
		root.size = window
		for i in 2:
			await process_frame
		home._show_solo()
		home._aids.show()
		await fits(home._solo, "Solo", window)
		home._aids.hide()
		home._show_coop()
		await fits(home.coop_page, "Co-op", window)
		for row: Control in [home.coop_page._entry, home.coop_page._address_row]:
			row.hide()
		for row: Control in [home.coop_page._party, home.coop_page._joining, home.coop_page.copy_button]:
			row.show()
		home.coop_page.say(LONG_NOTE)
		await fits(home.coop_page, "Co-op session", window)

func fits(page: Control, title: String, window: Vector2i) -> void:
	for i in 3:
		await process_frame
	var tag := "%s %s" % [title, window]
	var area := page.get_global_rect()
	print("  %s  %s" % [tag, area])
	expect(page.is_visible_in_tree() and Rect2(Vector2.ZERO, Vector2(window)).encloses(area), tag + " fits the window")
	var choice: ClassChoice = page.find_children("*", "VBoxContainer", true, false).filter(func(n: Node) -> bool: return n is ClassChoice)[0]
	expect(choice.is_visible_in_tree(), tag + " shows the class")
	expect(choice.get_combined_minimum_size().x <= home._px(530), tag + " the class does not widen the page")
	for part: Control in page.find_children("*", "Control", true, false):
		if not part.is_visible_in_tree():
			continue
		expect(area.grow(1).encloses(part.get_global_rect()), "%s holds %s" % [tag, part])
		expect(part.scale == Vector2.ONE, "%s native %s" % [tag, part])
		if part is Label:
			expect(part.get_theme_font_size("font_size") >= 12, tag + " readable text")
		if part is Symbol:
			expect(part.size == part.size.round() and part.size.x == part.size.y, tag + " whole glyphs")
	var above: Node = page
	while above:
		if above is Control:
			expect(above.scale == Vector2.ONE, tag + " native parents")
		if above is CanvasLayer:
			expect(above.transform == Transform2D.IDENTITY, tag + " native layer")
		above = above.get_parent()
	# The title is drawn above the page.
	var baseline: float = window.y * .5 - (90 + home.LIFT) * home._unit
	expect(baseline - home._px(96) > 0 and baseline < area.position.y, tag + " title has room")

func pass_time(now: Lessons, exploit, steps := 700) -> void:
	for i in steps:
		now.tick(DT, game.player, false, 0, exploit)

func lessons() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var controls := game.controls
	var exploit = game.run.exploit
	var now := Lessons.new()
	now.known = ["dash"]
	pass_time(now, exploit)
	expect(not now.now.is_empty() and now.now[0] == "exploit" and now.shown == 1.0, "teaches the Exploit %s" % str(now.now))
	expect(now.done == 0.0 and not now.known.has("exploit"), "and waits for the player")
	game.run.use_exploit()
	now.tick(DT, game.player, false, 0, exploit)
	expect(now.done > 0.0 and now.known.has("exploit"), "using it completes the lesson")
	# It cannot be tried while it recharges.
	now = Lessons.new()
	now.known = ["dash"]
	pass_time(now, exploit)
	expect(now.now.is_empty() or now.now[0] != "exploit", "waits for a charge")
	# A charge coming back is not a use, and neither is a refill or a refund.
	exploit.refund(3.0)
	now.tick(DT, game.player, false, 0, exploit)
	exploit.refill()
	now.tick(DT, game.player, false, 0, exploit)
	expect(not now.known.has("exploit"), "recharging does not count")
	# Used in the same step that the charge came back.
	exploit.charges = 0
	exploit.rest = 0.001
	now.tick(DT, game.player, false, 0, exploit)
	exploit.tick(DT)
	game.run.use_exploit()
	now.tick(DT, game.player, false, 0, exploit)
	expect(now.known.has("exploit"), "a use the moment it is back counts")
	# Without an Exploit to watch, it is not taught.
	now = Lessons.new()
	now.known = ["dash"]
	pass_time(now, null)
	expect(now.now.is_empty() or now.now[0] != "exploit", "no Exploit, no lesson")
