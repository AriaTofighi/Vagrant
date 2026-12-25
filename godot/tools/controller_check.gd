extends SceneTree

# Headless checks for the controller: moving, aiming, triggers, prompts, menus,
# upgrade cards and unplugging.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Controls = preload("res://player/controls.gd")
const MainMenu = preload("res://ui/main_menu.gd")
var game: Practice
var controls: Controls
var failures := 0

func _initialize() -> void:
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func push(event: InputEvent) -> void:
	root.push_input(event)

func button(index: JoyButton, down := true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = down
	push(event)

func tap(index: JoyButton) -> void:
	button(index)
	button(index, false)

func axis(index: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = index
	event.axis_value = value
	push(event)

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	controls = game.controls
	await physics_frame
	play()
	aim()
	await cards()
	await menus()
	game.fx.audio.clear()
	print("CONTROLLER_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(1 if failures else 0)

func play() -> void:
	var named: Array = Controls.PAD.values() + Controls.PAD_TRIGGERS.values()
	for action: String in named:
		expect(Controls.DEFAULTS.has(action) and Controls.PAD_NAMES.has(action), action + " is a real action with a name")
	for needed in ["Jump", "Dodge", "Slide", "Exploit", "Exploit 2", "Hover", "Fire", "Reload"]:
		expect(named.count(needed) == 1, needed + " has one button")
	axis(JOY_AXIS_LEFT_Y, -0.1)
	expect(controls.snapshot().move == Vector2.ZERO, "a resting stick stays still")
	axis(JOY_AXIS_LEFT_Y, -0.5)
	var cmd := controls.snapshot()
	expect(cmd.move.is_equal_approx(Vector2.UP) and cmd.sprint, "half a tilt runs flat out")
	controls.clear()
	expect(controls.snapshot().move != Vector2.ZERO, "a held stick outlasts a pause")
	axis(JOY_AXIS_LEFT_Y, 0.0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.3)
	expect(not controls.snapshot().fire, "a light touch does not fire")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.8)
	cmd = controls.snapshot()
	expect(cmd.fire and cmd.fire_pressed, "a pull fires")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.4)
	cmd = controls.snapshot()
	expect(cmd.fire and not cmd.fire_pressed, "and holds until it is let go")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.1)
	expect(not controls.snapshot().fire, "then stops")
	axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	button(JOY_BUTTON_LEFT_SHOULDER)
	button(JOY_BUTTON_A)
	cmd = controls.snapshot()
	expect(cmd.exploit and cmd.dash_pressed and cmd.jump and cmd.jump_held, "Exploit, dash and jump together")
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	button(JOY_BUTTON_LEFT_SHOULDER, false)
	button(JOY_BUTTON_A, false)
	button(JOY_BUTTON_LEFT_STICK)
	expect(controls.snapshot().exploit, "a stick click uses the Exploit")
	button(JOY_BUTTON_LEFT_STICK, false)
	expect(controls.label("Exploit") == "LT", "prompts name the quicker of its two buttons")
	# Keys saved while the grapple had a button.
	var saved := ConfigFile.new()
	saved.set_value("keys_v2", "Hook", KEY_G)
	var old := Controls.new()
	old.restore_bindings(saved)
	expect(old.bindings["Exploit 2"] == KEY_G and not old.bindings.has("Hook"), "the grapple's old key uses the Exploit")
	button(JOY_BUTTON_RIGHT_SHOULDER)
	expect(controls.snapshot().hover, "hover holds")
	button(JOY_BUTTON_RIGHT_SHOULDER, false)
	expect(not controls.snapshot().hover, "and ends")
	expect(controls.label("Reload") == "X" and controls.key_label("Reload") == "R", "prompts name the controller's buttons")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	push(key)
	expect(controls.label("Reload") == "R", "and the keyboard's after a key press")
	controls.clear()

func aim() -> void:
	game.enemies.clear()
	var yaw := game.cam.yaw
	axis(JOY_AXIS_RIGHT_X, 1.0)
	for i in 60:
		game._look_with_stick(1.0 / 60.0)
	var turned := absf(angle_difference(yaw, game.cam.yaw))
	expect(absf(turned - deg_to_rad(290.0 - 360.0)) < 0.05 or absf(turned - deg_to_rad(70.0)) < 0.05, "full tilt turns 290 degrees a second (%.0f)" % rad_to_deg(turned))
	axis(JOY_AXIS_RIGHT_X, 0.5)
	expect(controls.look(1.0).x < 290 * 0.3, "half a tilt is much finer")
	axis(JOY_AXIS_RIGHT_X, 0.0)
	expect(controls.look(1.0) == Vector2.ZERO, "and a resting stick holds still")
	var enemy: Node3D = game._spawn_wave_enemy("STRIDER", Vector3.ZERO) if game.wave_spawner else null
	if enemy:
		enemy.global_position = game.cam.global_position - game.cam.aim.z * 25.0 - Vector3.UP * 1.5
		expect(game.stick_friction() < 0.6, "the stick slows on an enemy")
		enemy.global_position = game.cam.global_position + game.cam.aim.x * 25.0
		expect(game.stick_friction() == 1.0, "and nowhere else")
		game.remove_enemy(enemy)

func cards() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var run := game.run
	expect(run.state == run.State.FIGHTING, "a run opens with the fight")
	run.dev("offer")
	run._resume()
	expect(run.state == run.State.CHOOSING and run.offer.size() == 3, "a level brings three cards")
	tap(JOY_BUTTON_A)
	expect(game._choice == 0, "a held button cannot choose at once")
	game.screen._guard = 0.0
	tap(JOY_BUTTON_DPAD_RIGHT)
	expect(game.screen._selected == 1, "the d-pad moves")
	for value in [0.4, 0.7, 0.9, 1.0, 0.0]:
		axis(JOY_AXIS_LEFT_X, value)
	expect(game.screen._selected == 2, "one push of the stick moves one card")
	tap(JOY_BUTTON_A)
	expect(game._choice == 3, "A takes it")
	var wanted: String = run.offer[2]
	game._physics_process(1.0 / 120.0)
	expect(run.build.has(wanted) and not run.halted(), "and the run goes on")
	# Evolving asks twice, because it cannot be undone.
	run.dev("point")
	run._resume()
	expect(run.evolving, "a point brings the evolutions")
	game.screen._guard = 0.0
	tap(JOY_BUTTON_DPAD_RIGHT)
	var at: int = game.screen._selected
	tap(JOY_BUTTON_A)
	expect(game._choice == 0, "one press only arms it")
	tap(JOY_BUTTON_A)
	expect(game._choice == at + 1, "and the second takes it")
	game._physics_process(1.0 / 120.0)
	expect(run.build.tier(run.Build.Evolutions.SLOTS[at]) == 1 and not run.halted(), "the evolution is taken")
	run.dev("point")
	run._resume()
	game.screen._guard = 0.0
	tap(JOY_BUTTON_Y)
	game._physics_process(1.0 / 120.0)
	expect(run.points() == 1 and not run.halted(), "Y keeps the point for later")
	aim()
	run._finish(run.State.LOST)
	game.screen._guard = 0.0
	controls.pad = true
	tap(JOY_BUTTON_Y)
	expect(game.reset_requested and game.chosen_code == run.code(), "Y repeats the seed from the results")
	tap(JOY_BUTTON_A)
	expect(game.chosen_code == "", "and A starts a new run")
	game.reset_requested = false

func menus() -> void:
	for action in ["ui_accept", "ui_up", "ui_down", "ui_left", "ui_right"]:
		expect(InputMap.action_get_events(action).any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton), action + " has a controller button")
	game.screen.close()
	game.home = MainMenu.new()
	game.hud.get_parent().add_child(game.home)
	game.home.unlocks = game.unlocks
	tap(JOY_BUTTON_START)
	expect(game.menu.visible and paused, "Start pauses")
	var page := game.menu.tabs.current_tab
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	expect(game.menu.tabs.current_tab == page + 1, "the bumpers turn pages")
	tap(JOY_BUTTON_LEFT_SHOULDER)
	expect(game.menu.tabs.current_tab == page, "both ways")
	game.menu.begin_binding("Jump")
	tap(JOY_BUTTON_A)
	expect(game.menu.binding == "Jump", "a button is not a key")
	tap(JOY_BUTTON_B)
	expect(game.menu.binding == "" and game.menu.visible, "B leaves the prompt first")
	tap(JOY_BUTTON_B)
	expect(not game.menu.visible and not paused, "then the menu")
	controls.pad = true
	axis(JOY_AXIS_LEFT_X, 1.0)
	game._pad_changed(0, false)
	expect(game.menu.visible and controls.snapshot().move == Vector2.ZERO, "unplugging pauses and lets go")
	game.close_settings()
	# The main menu works on focus alone.
	game.at_home = true
	game.home.setup_coop(game)
	game.home.configure_solo(game.menu)
	game.home.preferred_mode = Pause.PracticeMode.ARENA
	game.home.show_main()
	await process_frame
	tap(JOY_BUTTON_DPAD_DOWN)
	await process_frame
	expect(game.home._selected == game.home._main[1], "the d-pad walks the main menu")
	tap(JOY_BUTTON_A)
	await process_frame
	expect(game.home.choosing_run, "A opens a page")
	tap(JOY_BUTTON_B)
	await process_frame
	expect(not game.home.choosing_run, "and B leaves it")
