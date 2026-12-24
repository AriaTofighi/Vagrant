extends SceneTree

# Headless checks for the main menu: text layout, navigation, and the framing
# of the title shot at several window shapes.
const Practice = preload("res://practice.gd")
const MainMenu = preload("res://ui/main_menu.gd")
const TitleStage = preload("res://ui/title_stage.gd")
const Kit = preload("res://art/kit.gd")
const ENetTransport = preload("res://network/enet_transport.gd")
const SIZES: Array[Vector2i] = [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3440, 1440)]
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
	home.preferred_mode = 2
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
	expect(home.choosing_mode, "Practice opens its modes")
	home._modes[0].pressed.emit()
	home._modes[1].pressed.emit()
	expect(str(opened) == "[2, 0, 1]", "each row starts its mode %s" % str(opened))
	home._modes[2].pressed.emit()
	expect(not home.choosing_mode and home._selected == home._main[2], "Back returns to Practice")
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
	home._show_practice()
	expect(not home._update.visible, "the notice stays off other pages")
	home.show_main(true)
	expect(home._selected == home._main[3], "closing settings returns to Settings")
	await process_frame

# The page for playing together, up to an open session on this computer.
func lobby() -> void:
	home._main[1].pressed.emit()
	var page := home.coop_page
	expect(home.choosing_mode and page.visible and not home._solo.visible, "Co-op opens its page")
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
	stage.enter()
	for i in 20:
		stage.settle()
		await physics_frame
	expect(game.player.is_on_floor(), "the Wanderer stands on the deck")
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
				home._show_practice()
			else:
				home.show_main()
			stage.close_up = page
			for i in 240:
				stage.advance(1.0 / 60.0)
			for i in 3:
				await process_frame
			home._process(1.0)
			frame("%s %s" % [window, "modes" if page else "main"], Vector2(window))
	expect(before != game.cam.global_transform, "the camera moves")
	stage.leave()
	expect(game.cam.attributes == null and not stage._fill.visible, "leaves no lens or lights behind")

func frame(tag: String, window: Vector2) -> void:
	var cam := game.cam
	var model := game.model
	var head: Vector2 = cam.unproject_position(model.helmet.global_position + Vector3.UP * .16) / window
	var foot: Vector2 = cam.unproject_position(game.player.position) / window
	print("  %s  head %.2v  feet %.2v" % [tag, head, foot])
	expect(head.x > .64 and head.x < .88 and head.y > .10 and head.y < .36, tag + " head sits in the upper right")
	expect(foot.y > .80 and foot.y < 1.02, tag + " boots stay near the bottom edge")
	var solar := Vector3(-.420, .225, -.879).normalized()
	var sun: Vector2 = cam.unproject_position(cam.global_position + solar * 100.0) / window
	print("  sun %.2v" % sun)
	expect(sun.x > .5 and sun.x < head.x and sun.y > .05 and sun.y < .5, tag + " sun sits beside the head")
	var space := game.get_world_3d().direct_space_state
	expect(Kit.ray(space, cam.global_position, cam.global_position + solar * 400.0, 1).is_empty(), tag + " nothing hides the sun")
	# The arch spans the sun: its crown is above and a leg stands on each side.
	var crown: Vector2 = cam.unproject_position(Vector3(0, 16.2, -28)) / window
	var legs := [cam.unproject_position(Vector3(-12, 5, -28)).x / window.x, cam.unproject_position(Vector3(12, 5, -28)).x / window.x]
	expect(crown.y < sun.y and minf(legs[0], legs[1]) < sun.x and maxf(legs[0], legs[1]) > sun.x, tag + " the arch frames the sun")
	expect(Kit.ray(space, cam.global_position, game.player.chest(), 1).is_empty(), tag + " nothing hides the Wanderer")
	var body_left: float = foot.x - .55 * window.y / window.x * .5
	for button in home._main + home._modes:
		if button.visible:
			expect(Rect2(Vector2.ZERO, window).encloses(button.get_global_rect()), tag + " row on screen")
	var version := home._version.get_global_rect()
	expect(home._version.text == "v" + ProjectSettings.get_setting("application/config/version") and home._version.is_visible_in_tree(), tag + " shows the version")
	expect(Rect2(Vector2.ZERO, window).encloses(version) and version.end.x > window.x * .9 and version.end.y > window.y * .9, tag + " version in the corner")
	expect(home._pilot == null or not version.intersects(home._pilot.get_global_rect()), tag + " version clear of the pilot")
	if home._update.visible:
		expect(not version.intersects(home._update.get_global_rect()), tag + " version clear of the update notice")
		var notice := home._update.get_global_rect()
		expect(Rect2(Vector2.ZERO, window).encloses(notice), tag + " update notice on screen")
		for other: Button in home._main + [home._pilot]:
			expect(other == null or not notice.intersects(other.get_global_rect()), tag + " update notice stands clear")
	var unit := home._unit
	for text: String in home._details.values() + [home.record]:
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
	expect(window.y * .5 + 260 * unit < window.y, tag + " details stay on screen")
	expect(home._mark.size.x > 0.0, tag + " highlight placed")
