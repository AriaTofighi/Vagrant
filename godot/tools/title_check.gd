extends SceneTree

# Headless checks for the main menu: text layout, navigation, and the framing
# of the title shot at several window shapes.
const Practice = preload("res://practice.gd")
const MainMenu = preload("res://ui/main_menu.gd")
const TitleStage = preload("res://ui/title_stage.gd")
const Kit = preload("res://art/kit.gd")
const ENetTransport = preload("res://network/enet_transport.gd")
const SIZES: Array[Vector2i] = [Vector2i(900, 580), Vector2i(1024, 768), Vector2i(900, 900), Vector2i(1280, 720),
	Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3440, 1440)]
var game: Practice
var home: MainMenu
var stage: TitleStage
var failures := 0
var opened: Array[int] = []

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
	# Automated games skip the front end. Build one that never saves settings.
	stage = TitleStage.new(game)
	game.add_child(stage)
	home = MainMenu.new()
	game.hud.get_parent().add_child(home)
	home.setup_coop(game)
	home.configure_solo(game.menu)
	home.practice_selected.connect(func(mode: int) -> void: opened.append(mode))
	home.record = "Best   S   10:59   Tier 5"
	await physics_frame
	await navigation()
	await shot()
	game.fx.audio.clear()
	print("TITLE_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func navigation() -> void:
	home.preferred_mode = MainMenu.MODE.ARENA
	home.show_main()
	expect(home._selected == home._main[0], "opens on Solo after a run")
	home._main[0].pressed.emit()
	expect(home._solo.visible and opened.is_empty(), "Solo waits for run options")
	home.show_main()
	expect(home._selected == home._main[0], "Back returns to Solo")
	home._main[0].pressed.emit()
	home._start.pressed.emit()
	home.show_main()
	home._main[2].pressed.emit()
	expect(opened == [MainMenu.MODE.ARENA, MainMenu.MODE.FREE], "each row starts its mode %s" % str(opened))
	lobby()
	game.home = home
	# Locked choices are listed but cannot be picked.
	home.unlocks = MainMenu.Unlocks.new()
	home.tier_limit = 1
	game.menu.practice_tier = 4
	home.starting_weapon.select(3)
	home.configure_solo(game.menu)
	home._lock_choices()
	expect(home.difficulty.selected == 1 and home.difficulty.is_item_disabled(2) and not home.difficulty.is_item_disabled(1), "locked tiers cannot be picked")
	expect(home.starting_weapon.selected == 0 and home.starting_weapon.is_item_disabled(3), "nor can locked guns")
	if MainMenu.developer_tools():
		game.menu.all_solo_tiers = true
		home.configure_solo(game.menu)
		expect(home.difficulty.selected == 4 and not home.difficulty.is_item_disabled(5), "Dev opens every Solo difficulty")
		expect(home._aids.visible and home.starting_weapon.is_item_disabled(3), "a borrowed tier shows a warning and leaves guns locked")
		home.difficulty.select(1)
		home.difficulty.item_selected.emit(1)
		expect(not home._aids.visible, "an earned tier still counts")
		game.menu.all_solo_tiers = false
		home.configure_solo(game.menu)
		expect(home.difficulty.selected == 1 and home.difficulty.is_item_disabled(2), "switching off restores earned tiers")
	home.seed_code.text = "ABCD-EFGH"
	home._note()
	game.apply_solo_choices()
	expect(home._aids.visible and game.chosen_code == "ABCD-EFGH", "a typed seed is used and labelled")
	home.seed_code.text = ""
	home._note()
	home.unlocks = null
	home.tier_limit = 5
	game.menu.practice_tier = 0
	home.configure_solo(game.menu)
	game.apply_solo_choices()
	expect(game.chosen_code == "", "an empty one is not")
	expect(not home._update.visible, "no update notice without an update")
	home.show_main()
	home.offer_update("1.20.3", true)
	home._update.grab_focus()
	expect(home._update.visible and home._selected == null, "an update can be chosen from the main page")
	home._show_solo()
	expect(not home._update.visible, "the notice stays off other pages")
	home.show_main(true)
	expect(home._selected == home._main[3], "closing settings returns to Settings")
	await process_frame

# The page for playing together, up to an open session on this computer.
func lobby() -> void:
	# Developer tools live on the Dev page and nowhere else.
	for item: Node in home.find_children("*", "Button", true, false) + home.find_children("*", "Label", true, false):
		var words: String = item.text.to_lower()
		for tool: String in ["record", "folder", "pilot", "dev "]:
			expect(not words.contains(tool) or item == home._aids, "no developer tools on the title: " + item.text)
	home._main[1].pressed.emit()
	var page := home.coop_page
	expect(home.choosing_run and page.visible and not home._solo.visible, "Co-op opens its page")
	page.join_button.pressed.emit()
	expect(page._note.text != "" and not game.coop.online, "joining needs a code or an address")
	page.weapon.select(1)
	page.tier.select(2)
	page._choose()
	expect(game.starting_weapon == 1 and game.coop.wanted_tier == 2, "the page sets the gun and the tier")
	expect(game.coop.host(ENetTransport.new("127.0.0.1", 30000 + OS.get_process_id() % 20000)) == OK, "hosting opens a session")
	expect(page.start_button.visible and page._party.visible and not page.host_button.is_visible_in_tree(), "the host can start")
	expect(page._seats[0].text == "You" and page._seats[1].text == "Open", "and sees who is in")
	home.go_back()
	expect(not game.coop.online and page.visible and page.host_button.is_visible_in_tree(), "Back closes the session")
	home.go_back()
	expect(home._selected == home._main[1] and not page.visible, "and then the page")
	game.starting_weapon = 0 as Practice.Weapon.Kind

func shot() -> void:
	var started := Time.get_ticks_usec()
	var spare := TitleStage.Hall.new()
	game.add_child(spare)
	print("  hall built in %.1f ms, %d meshes" % [(Time.get_ticks_usec() - started) / 1000.0, spare.find_children("*", "MeshInstance3D", true, false).size()])
	spare.free()
	game.menu.retro_picture = false
	stage.enter()
	expect(stage.hall.visible and not game.course.visible and not game.range_root.visible, "only the hall is drawn")
	expect(game.cam.environment == stage.hall.atmosphere, "the hall has its own air")
	expect(not stage.picture.visible, "the retro picture can be off")
	game.menu.retro_picture = true
	stage.advance(.01)
	expect(stage.picture.visible and stage.picture.layer < (home.get_parent() as CanvasLayer).layer, "or on, and under the text")
	for i in 20:
		stage.settle()
		await physics_frame
	expect(game.player.is_on_floor(), "the Wanderer stands on the board")
	var before: Transform3D = game.cam.global_transform
	for window in SIZES:
		root.size = window
		await process_frame
		home._show_solo()
		await process_frame
		expect(Rect2(Vector2.ZERO, Vector2(window)).encloses(home._solo.get_global_rect()), "Solo fits %s" % window)
		expect(home._solo.scale == Vector2.ONE and home.difficulty.scale == Vector2.ONE, "native Solo controls")
		home._show_coop()
		for inside: bool in [false, true]:
			if inside:
				for row: Control in [home.coop_page._entry, home.coop_page._address_row]:
					row.hide()
				home.coop_page._party.show()
				home.coop_page._joining.show()
				home.coop_page.copy_button.show()
				home.coop_page.say("No code, because the join server did not answer. On the same network, friends can join at 192.168.100.100  or  192.168.200.200  or  192.168.300.300")
			for i in 3:
				await process_frame
			expect(Rect2(Vector2.ZERO, Vector2(window)).encloses(home.coop_page.get_global_rect()), "Co-op fits %s %s" % [window, home.coop_page.get_global_rect()])
		expect(home.coop_page.scale == Vector2.ONE and home.coop_page.weapon.scale == Vector2.ONE, "native Co-op controls")
		for page: bool in [false, true]:
			if page:
				home._show_solo()
			else:
				home.show_main()
			stage.close_up = page
			for i in 240:
				stage.advance(1.0 / 60.0)
			for i in 3:
				await process_frame
			home._process(1.0)
			if not page:
				layout("%s main" % window, home._main)
			frame("%s %s" % [window, "Solo" if page else "main"], Vector2(window))
	expect(before != game.cam.global_transform, "the camera moves")
	stage.leave()
	expect(game.cam.environment == null and not stage.hall.visible and not stage._fill.visible and not stage.picture.visible, "leaves nothing of the hall behind")
	expect(game.course.visible and game.range_root.visible, "and gives the course back")
	# The way into each mode, and back.
	for mode: int in [MainMenu.MODE.FREE, MainMenu.MODE.ARENA]:
		stage.enter()
		game.menu.select_mode(mode)
		stage.leave()
		game.reset()
		expect(game.player.position.distance_to(TitleStage.HALL_AT) > 500.0 and game.cam.environment == null, "mode %d starts in its own place" % mode)
		expect((game.arena != null) == (mode == MainMenu.MODE.ARENA), "mode %d starts what it says" % mode)

# Every row is native size, unclipped, clear of the next, and on its block.
func layout(tag: String, group: Array[Button]) -> void:
	for node: Control in [home._version, home._update]:
		var above := node
		while above:
			expect(above.scale == Vector2.ONE, tag + " text at native size")
			above = above.get_parent() as Control
	var font_size := home._px(MainMenu.TEXT_SIZE)
	for i in group.size():
		var row := group[i]
		expect(row.scale == Vector2.ONE and row.get_theme_font_size("font_size") == font_size, tag + " row at native size")
		var text := home._label.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		expect(text.x <= row.size.x and row.get_minimum_size().y <= row.size.y, tag + " row not clipped: " + row.text)
		expect(i == 0 or group[i - 1].get_global_rect().end.y <= row.get_global_rect().position.y + 1.0, tag + " rows do not overlap")
		if row == home._selected:
			var before := row.position.x - home._mark.position.x
			var after := home._mark.end.x - row.position.x - text.x + home._label.spacing_glyph
			expect(absf(before - after) <= 1.0 and before >= 8.0, tag + " same space on both sides of the word")
			expect(home._mark.size.y >= row.get_theme_font("font").get_ascent(font_size), tag + " the block holds the word")

func frame(tag: String, window: Vector2) -> void:
	var cam := game.cam
	var model := game.model
	var head: Vector2 = cam.unproject_position(model.helmet.global_position + Vector3.UP * .16) / window
	var foot: Vector2 = cam.unproject_position(game.player.position) / window
	print("  %s  head %.2v  feet %.2v" % [tag, head, foot])
	expect(head.x > .64 and head.x < .88 and head.y > .10 and head.y < .42, tag + " head sits in the upper right")
	expect(foot.y > .74 and foot.y < 1.02, tag + " boots stay near the bottom edge")
	# The doorway stands whole between the words and the Wanderer.
	var door := Rect2(cam.unproject_position(stage.hall.doorway()[0]) / window, Vector2.ZERO)
	for corner in stage.hall.doorway():
		door = door.expand(cam.unproject_position(corner) / window)
	print("  door %.3v to %.3v" % [door.position, door.end])
	expect(door.position.x > .51 and door.end.x < head.x - .02, tag + " doorway beside the head")
	expect(door.position.y > .05 and door.end.y < .7 and door.size.y > .2, tag + " doorway whole and large enough")
	expect(door.position.x > MainMenu.SHADE_END - .02, tag + " the shade stops at the doorway")
	var space := game.get_world_3d().direct_space_state
	expect(Kit.ray(space, cam.global_position, game.player.chest(), 1).is_empty(), tag + " nothing hides the Wanderer")
	# The camera stands farther back in a narrow window.
	var body_left: float = foot.x - .55 * window.y / window.x * .5 / maxf(1.0, TitleStage.NARROW / window.aspect())
	for button in home._main:
		if button.visible:
			expect(Rect2(Vector2.ZERO, window).encloses(button.get_global_rect()), tag + " row on screen")
	var version := home._version.get_global_rect()
	expect(home._version.text == "v" + ProjectSettings.get_setting("application/config/version") and home._version.is_visible_in_tree(), tag + " shows the version")
	expect(Rect2(Vector2.ZERO, window).encloses(version) and version.end.x > window.x * .9 and version.end.y > window.y * .9, tag + " version in the corner")
	if home._update.visible:
		expect(not version.intersects(home._update.get_global_rect()), tag + " version clear of the update notice")
		var notice := home._update.get_global_rect()
		expect(Rect2(Vector2.ZERO, window).encloses(notice), tag + " update notice on screen")
		for other: Button in home._main:
			expect(not notice.intersects(other.get_global_rect()), tag + " update notice stands clear")
	var unit := home._unit
	for text: String in [home.record]:
		var wide := MainMenu.BODY.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, home._px(22)).x
		expect((home._left + wide) / window.x < body_left, tag + " text clears the Wanderer: " + text)
		for letter in text:
			expect(MainMenu.BODY.has_char(letter.unicode_at(0)), "font has " + letter)
	var logo := home._logo.get_size()
	expect(absf(logo.x - MainMenu.Wordmark.SIZE.x * home._logo_scale) < 2.0, tag + " logo drawn at its final size")
	expect((home._left + logo.x) / window.x < body_left, tag + " logo clears the Wanderer")
	expect(window.y * .5 - 90 * unit - logo.y > 0, tag + " logo fits above the list")
	var shown := home._logo.get_image()
	expect(shown.get_pixel(int(logo.x * .03), int(logo.y * .4)).a > .5 and shown.get_pixel(0, 0).a == 0.0, tag + " logo has ink on a clear background")
	var lit := shown.get_pixel(int(logo.x * .604), int(logo.y * .77))
	expect(lit.r > .9 and lit.b < .4, tag + " and a gold door in the second A")
	expect(window.y * .5 + 260 * unit < window.y, tag + " details stay on screen")
	# The options cover the list, and its highlight, on the Solo page.
	expect(home._mark.size.x > 0.0 or home.choosing_run, tag + " highlight placed")
