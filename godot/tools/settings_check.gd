extends SceneTree

# Headless checks for the settings menu: layout at several window sizes,
# defaults, key binding and the values that rows write.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Controls = preload("res://player/controls.gd")
const SIZES: Array[Vector2i] = [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3440, 1440)]
var game: Practice
var menu: Pause
var failures := 0
var finished := false

func _initialize() -> void:
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func settle() -> void:
	for i in 4:
		await process_frame

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	menu = game.menu
	# Closing settings in a check must never write over the player's own file.
	var stamp := FileAccess.get_modified_time(Pause.PATH)
	var before := FileAccess.get_file_as_string(Pause.PATH)
	menu.tune.fov = 71.0
	menu.save()
	menu.tune.fov = 85.0
	expect(FileAccess.get_modified_time(Pause.PATH) == stamp and FileAccess.get_file_as_string(Pause.PATH) == before, "checks leave saved settings alone")
	await layout()
	await dev_page()
	shared_theme()
	values()
	keys()
	finished = true
	game.fx.audio.clear()
	print("SETTINGS_CHECK ", "PASS" if failures == 0 and finished else "FAIL")
	quit(0 if failures == 0 and finished else 1)

func layout() -> void:
	for window in SIZES:
		root.size = window
		for from_home: bool in [true, false]:
			menu.open(from_home)
			for mode in Pause.MODE_NAMES.size():
				menu.select_mode(mode)
				for tab in menu.tabs.get_tab_count():
					menu.tabs.current_tab = tab
					await settle()
					measure("%s mode %d tab %d" % [window, mode, tab], window)

# Going over the rows must not move the menu, however long a hint is.
func steady() -> void:
	var run := game.run
	for window in SIZES:
		root.size = window
		menu.show_dev(run)
		for tab in menu.tabs.get_tab_count():
			menu.tabs.current_tab = tab
			await settle()
			var longest: PanelContainer
			var most := 0
			for line in menu._rows:
				if line.is_visible_in_tree():
					menu._describe(line)
					if menu.hint.get_line_count() > most:
						most = menu.hint.get_line_count()
						longest = line
			menu._describe(null)
			await settle()
			var before := menu.column.get_global_rect()
			menu._describe(longest)
			await settle()
			expect(menu.column.get_global_rect() == before, "%s tab %d stays put over a hint of %d lines" % [window, tab, most])

# The Dev page only fills in during a run, so lay it out with one too.
func dev_page() -> void:
	menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await settle()
	var run := game.run
	# Every kind of damage makes the longest lines.
	for kind: int in run.Source.NAMES:
		run.ledger[kind] = 100000.0
	menu.open(false)
	expect(Pause.TEXT.has_char("−".unicode_at(0)), "the font has a minus sign")
	menu.tabs.current_tab = menu.tabs.get_tab_count() - 1
	for window in SIZES:
		root.size = window
		for gun in 4:
			run.build.gun = gun as Pause.Weapon.Kind
			menu.show_dev(run)
			await settle()
			measure("%s dev page, gun %d" % [window, gun], window)
	await steady()
	menu.show_dev(null)
	menu.open(false)
	expect(not menu._pilot_row.visible, "the pilot cannot start over a run")
	menu.open(true)
	expect(menu._pilot_row.visible, "only from the title")
	menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	menu.open(false)
	await settle()

# The main menu borrows this theme, so a resize has to reach it too.
func shared_theme() -> void:
	var borrowed := menu.theme
	var sizes: Array[int] = []
	for window: Vector2i in [Vector2i(1280, 720), Vector2i(2560, 1440)]:
		root.size = window
		menu.size = window
		menu._layout()
		sizes.append(borrowed.get_font_size("font_size", "TabBar"))
	expect(menu.theme == borrowed and sizes[1] > sizes[0], "a borrowed theme follows a resize %s" % [sizes])
	expect(borrowed.get_type_variation_base("Primary") == &"Button" and borrowed.default_font == Pause.TEXT, "and keeps its fonts and variations")

func measure(tag: String, window: Vector2i) -> void:
	var screen := Rect2(Vector2.ZERO, window)
	expect(menu.size == Vector2(window), tag + " fills the window")
	for part: Control in [menu.heading, menu.close_button, menu.tabs, menu.defaults_button]:
		expect(screen.encloses(part.get_global_rect()), "%s keeps %s on screen %s" % [tag, part.get_class(), part.get_global_rect()])
	var view := menu.tabs.get_current_tab_control()
	for line in menu._rows:
		if not line.is_visible_in_tree():
			continue
		var bounds := line.get_global_rect()
		expect(bounds.position.x >= view.global_position.x - 1 and bounds.end.x <= view.get_global_rect().end.x + 1,
			"%s row fits across: %s" % [tag, bounds])
		var edge := bounds.position.x
		for part: Control in line.get_child(0).get_children():
			if not part.visible:
				continue
			expect(part.global_position.x >= edge - 1 and part.get_global_rect().end.x <= bounds.end.x + 1, tag + " parts sit side by side")
			if part is Label:
				expect(part.size.x >= part.get_minimum_size().x, tag + " label is not cut: " + part.text)
			edge = part.get_global_rect().end.x
		menu._describe(line)
		expect(menu.hint.get_line_count() <= 2, tag + " hint fits: " + menu.hint.text)
		for text: String in [menu.hint.text]:
			for letter in text:
				expect(Pause.TEXT.has_char(letter.unicode_at(0)), "font has " + letter)

func values() -> void:
	menu.tune.fov = 85.0
	for tab in menu.tabs.get_tab_count():
		menu.restore_defaults(tab)
	var sliders := menu.find_children("*", "HSlider", true, false)
	var toggles := menu.find_children("*", "CheckButton", true, false)
	var switches := 17 if Pause.developer_tools() else 15
	expect(sliders.size() == 18 and toggles.size() == switches, "every setting has a row (%d sliders, %d switches)" % [sliders.size(), toggles.size()])
	var before := [menu.tune.fov, menu.tune.sensitivity, menu.master, menu.render_scale, menu.motion.steering, menu.vsync, menu.controls.auto_hop, menu.tune.invert]
	for track: HSlider in sliders:
		expect(not track.scrollable, "the wheel cannot change a slider")
		track.value = track.min_value
	for toggle: CheckButton in toggles:
		toggle.button_pressed = not toggle.button_pressed
	expect(menu.tune.fov == 65.0 and menu.master == 0.0 and menu.controls.auto_hop, "rows write their settings")
	expect(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "volume is heard while dragging")
	for tab in menu.tabs.get_tab_count():
		menu.restore_defaults(tab)
	var after := [menu.tune.fov, menu.tune.sensitivity, menu.master, menu.render_scale, menu.motion.steering, menu.vsync, menu.controls.auto_hop, menu.tune.invert]
	expect(str(before) == str(after), "defaults come back: %s %s" % [before, after])

func hover_key() -> void:
	var saved := ConfigFile.new()
	saved.set_value("keys_v2", "Zoom", KEY_V)
	saved.set_value("controls", "toggle_zoom", true)
	var c := Controls.new()
	c.restore_bindings(saved)
	expect(c.bindings["Hover"] == KEY_V and not c.toggle_hover, "a custom aim key becomes hover, held by default")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_V
	key.pressed = true
	c.sample(key)
	c.snapshot()
	expect(c.snapshot().hover, "holding the key hovers")
	c.cancel_hover()
	expect(c.snapshot().hover, "and lasts until release")
	key.pressed = false
	c.sample(key)
	expect(not c.snapshot().hover, "which ends it")
	expect(c.jump_hover and c.label("Hover") == "Space", "prompts name Jump, which hovers by default")
	c.jump_hover = false
	expect(c.label("Hover") == "V", "or the Hover key without it")
	c.toggle_hover = true
	for wanted: bool in [true, false, true]:
		key.pressed = true
		c.sample(key)
		key.pressed = false
		c.sample(key)
		expect(c.snapshot().hover == wanted, "a press toggles hover")
	c.cancel_hover()
	expect(not c.snapshot().hover, "landing clears the toggle")

func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	menu.rebind(event)

func keys() -> void:
	var listed: Array = []
	for group: String in Pause.KEY_GROUPS:
		listed.append_array(Pause.KEY_GROUPS[group])
	listed.sort()
	var actions: Array = Controls.DEFAULTS.keys()
	actions.sort()
	expect(str(listed) == str(actions), "every control is listed once")
	hover_key()
	menu.begin_binding("Jump")
	menu.begin_binding("Reload")
	expect(menu.key_buttons["Jump"].text == menu.controls.label("Jump"), "a second prompt closes the first")
	press(KEY_G)
	expect(menu.controls.bindings["Reload"] == KEY_G and menu.binding == "", "binds a key")
	menu.begin_binding("Reload")
	press(KEY_SPACE)
	expect(menu.controls.bindings["Jump"] == KEY_G, "a key in use swaps")
	menu.begin_binding("Fire")
	press(KEY_ESCAPE)
	expect(menu.binding == "" and menu.controls.bindings["Fire"] == Controls.DEFAULTS["Fire"], "Esc cancels")
	menu.restore_defaults(2)
	expect(menu.controls.bindings == Controls.DEFAULTS, "default keys come back")
