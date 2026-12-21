extends ColorRect

const Controls = preload("res://player/controls.gd")
const Kit = preload("res://art/kit.gd")
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const TEXT = preload("res://art/fonts/ChakraPetch-SemiBold.ttf")
const PATH := "user://practice.cfg"
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(1920, 1200), Vector2i(2560, 1440)]
const LIMITS := [0, 30, 60, 120, 144, 240]
const QUALITY_NAMES := ["Low", "Balanced", "High"]
enum DisplayMode { BORDERLESS, WINDOWED }
enum PracticeMode { FREE, TRAVERSAL, ARENA }
const MODE_NAMES := ["Free Practice", "Traversal Trial", "Wave Arena"]
# Keep the original config IDs. The retired ID 0 falls back to Free Practice.
const SAVED_MODE_IDS := [1, 2, 3]
enum Encounter { FULL_TRIAD, STRIDER, KESTREL, WARDEN, CROSSFIRE }
const ENCOUNTER_NAMES := ["Full Triad", "Strider (Solo)", "Kestrel (Solo)", "Warden (Solo)", "Crossfire Squad"]
var show_ghost := true
var show_speed := false
var enemy_attacks := true
var taunts := true
const OPTIONS := ["show_ghost", "show_speed", "enemy_attacks", "taunts", "immortal", "unlimited", "unlimited_hover", "instant_respawn", "practice_encounter",
	"practice_tier", "quality", "display_mode", "resolution", "frame_limit", "vsync", "render_scale"]
const AUDIO := ["Master", "Hitmarkers", "Weapons", "Impacts", "Movement", "Enemies", "Ambience", "Music"]
const SETTINGS := ["distance", "shoulder",
	"sensitivity", "invert", "fov", "speed_fov", "bank"]
signal resume
signal main_menu_requested
signal benchmark_requested

var tune: Setup
var controls: Controls
var motion: Motion
var immortal := false
var practice_mode := PracticeMode.FREE
var unlimited := false
var unlimited_hover := false
var instant_respawn := true
var practice_encounter := Encounter.FULL_TRIAD
var practice_tier := 0
# Only the benchmark runway's legacy Pursuer and drone read these.
var practice_hp := 1200
var drone_hp := 60
var reset_targets := false
var quality := 1
var display_mode := DisplayMode.BORDERLESS
var resolution := 1
var frame_limit := 0
var vsync := true
var render_scale := 1.0
var master := 85.0
var hitmarkers := 100.0
var weapons := 90.0
var impacts := 65.0
var movement := 85.0
var enemies := 95.0
var ambience := 80.0
var music := 78.0
var binding := ""
var key_buttons := {}
var config := ConfigFile.new()
var center := CenterContainer.new()
var column := VBoxContainer.new()
var results: Control
var last_results := Button.new()
var run_button := Button.new()
var heading: Label
var main_button := Button.new()
var close_button := Button.new()
var mode_choice: OptionButton
var circuit := VBoxContainer.new()
var options := VBoxContainer.new()
var enemy_attacks_row: Control
var instant_respawn_row: Control
var squad_row: Control
var taunts_row: Control
var restart := Button.new()
var mode_hint: Label

func build(settings: Setup, movement_settings: Motion, keys: Controls, load_saved := true) -> void:
	tune = settings
	motion = movement_settings
	controls = keys
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.94)
	theme = Theme.new()
	theme.default_font = TEXT
	theme.default_font_size = 19
	theme.set_font("font", "Button", DISPLAY)
	theme.set_font("font", "TabBar", DISPLAY)
	theme.set_color("font_selected_color", "TabBar", Kit.GOLD)
	theme.set_icon("unchecked", "CheckButton", switch_icon("93a6ba", 11))
	theme.set_icon("checked", "CheckButton", switch_icon(Kit.GOLD.to_html(false), 31))
	inset_dropdowns()
	hide()
	if load_saved:
		config.load(PATH)
	controls.restore_bindings(config)
	# Older builds stored the default air steering setting in motion0.
	motion.steering = config.get_value("motion", "steering", config.get_value("motion0", "steering", motion.steering))
	for key: String in SETTINGS:
		restore(tune, "setup", key)
	for key: String in OPTIONS:
		restore(self, "options", key)
	practice_encounter = clampi(int(practice_encounter), 0, Encounter.size() - 1) as Encounter
	practice_tier = clampi(int(practice_tier), 0, DifficultyProfile.MAX_TIER)
	var saved_mode := SAVED_MODE_IDS.find(config.get_value("options", "practice_mode", 0))
	practice_mode = maxi(0, saved_mode) as PracticeMode
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.custom_minimum_size.x = 794
	column.add_theme_constant_override("separation", 18)
	center.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	heading = label(header, "PRACTICE PAUSED")
	heading.add_theme_font_override("font", DISPLAY)
	heading.add_theme_font_size_override("font_size", 37)
	header.add_theme_constant_override("separation", 14)
	main_button.text = "Main Menu"
	main_button.pressed.connect(func() -> void: main_menu_requested.emit())
	header.add_child(main_button)
	close_button.pressed.connect(func() -> void: resume.emit())
	header.add_child(close_button)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size.y = 455
	column.add_child(tabs)
	var practice := page(tabs, "Practice")
	practice.add_theme_constant_override("separation", 8)
	mode_choice = choice(practice, "Mode", MODE_NAMES, practice_mode)
	slider(practice, "Air steering (m/s²)", motion, "steering", 10, 65, 1)
	check(practice, "Show horizontal speed and peak", self, "show_speed")
	practice.add_child(circuit)
	label(circuit, "Move to start. Cross the gold gates in order. Reset to retry.")
	check(circuit, "Race personal best ghost", self, "show_ghost")
	options.add_theme_constant_override("separation", 8)
	practice.add_child(options)
	var combat := HBoxContainer.new()
	combat.add_theme_constant_override("separation", 28)
	options.add_child(combat)
	enemy_attacks_row = check(combat, "Enemy attacks", self, "enemy_attacks")
	check(combat, "Invulnerable", self, "immortal")
	check(combat, "Unlimited hover", self, "unlimited_hover")
	var equipment := HBoxContainer.new()
	equipment.add_theme_constant_override("separation", 28)
	options.add_child(equipment)
	check(equipment, "Unlimited ammunition", self, "unlimited")
	instant_respawn_row = check(equipment, "Respawn enemies immediately", self, "instant_respawn")
	taunts_row = check(equipment, "Landlord taunts", self, "taunts")
	var tiers: Array[String] = []
	for level in DifficultyProfile.MAX_TIER + 1:
		tiers.append(DifficultyProfile.label(level))
	# A new squad or tier rebuilds the combat deck when play resumes.
	var squad := choice(options, "Encounter", ENCOUNTER_NAMES, practice_encounter)
	squad_row = squad.get_parent() as Control
	squad.item_selected.connect(func(index: int) -> void:
		practice_encounter = index as Encounter
		reset_targets = true
	)
	var clearance := choice(options, "Clearance Tier", tiers, practice_tier)
	clearance.item_selected.connect(func(index: int) -> void:
		practice_tier = index
		reset_targets = true
	)
	# Line both lists up at the width of the longest tier name.
	squad.custom_minimum_size.x = clearance.get_combined_minimum_size().x
	restart.text = "Reset targets and resume"
	options.add_child(restart)
	restart.pressed.connect(func() -> void:
		reset_targets = true
		resume.emit()
	)
	mode_hint = label(practice, "")
	mode_choice.item_selected.connect(select_mode)
	select_mode(practice_mode)
	var camera := page(tabs, "Camera & weapons")
	slider(camera, "Sensitivity (°/px)", tune, "sensitivity", 0.015, 0.35, 0.005)
	check(camera, "Invert Y", tune, "invert")
	slider(camera, "Field of view (° at 16:9)", tune, "fov", 65, 110, 1)
	slider(camera, "Extra field of view at speed (°)", tune, "speed_fov", 0, 12, 1)
	slider(camera, "Swing / skim bank (°)", tune, "bank", 0, 4, 0.5)
	slider(camera, "Camera distance (m)", tune, "distance", 2.5, 7, 0.1)
	slider(camera, "Shoulder offset (m)", tune, "shoulder", -1.5, 1.5, 0.05)
	var keys_page := page(tabs, "Controls")
	var options_row := HBoxContainer.new()
	keys_page.add_child(options_row)
	check(options_row, "Toggle grapple", controls, "toggle_hook")
	check(options_row, "Toggle hover", controls, "toggle_hover")
	check(options_row, "Toggle zoom", controls, "toggle_zoom")
	check(options_row, "Auto-hop", controls, "auto_hop")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	keys_page.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for action: String in controls.bindings:
		var action_label: String = {
			"Jump": "Jump / mantle", "Walk": "Precision walk", "Dodge": "Dash",
			"Slide": "Slide / dive", "Hook": "Grapple", "Previous": "Swap weapons",
			"Reset": "Restart course"
		}.get(action, action)
		label(grid, action_label)
		var button := Button.new()
		button.custom_minimum_size.x = 144
		button.text = controls.label(action)
		button.pressed.connect(begin_binding.bind(action))
		key_buttons[action] = button
		grid.add_child(button)
	var display := page(tabs, "Display")
	var mode_picker := choice(display, "Display mode", ["Borderless windowed", "Windowed"], display_mode)
	var resolutions: Array[String] = []
	for value: Vector2i in RESOLUTIONS:
		resolutions.append("%d × %d" % [value.x, value.y])
	var size_picker := choice(display, "Window size", resolutions, resolution)
	size_picker.disabled = display_mode == DisplayMode.BORDERLESS
	size_picker.item_selected.connect(change_option.bind("resolution"))
	mode_picker.item_selected.connect(func(index: int) -> void:
		display_mode = index as DisplayMode
		size_picker.disabled = display_mode == DisplayMode.BORDERLESS
	)
	choice(display, "Frame limit", ["Off", "30", "60", "120", "144", "240"], frame_limit).item_selected.connect(change_option.bind("frame_limit"))
	choice(display, "Quality", QUALITY_NAMES, quality).item_selected.connect(change_option.bind("quality"))
	slider(display, "3D render scale", self, "render_scale", 0.5, 1.0, 0.05)
	check(display, "Vertical sync", self, "vsync")
	var actions := HBoxContainer.new()
	display.add_child(actions)
	actions.add_theme_constant_override("separation", 12)
	run_button.text = "Run benchmark"
	run_button.custom_minimum_size = Vector2(220, 40)
	run_button.tooltip_text = "6 s warm-up, then 20 s at your selected quality. VSync and the frame limit are temporarily disabled."
	run_button.pressed.connect(func() -> void: benchmark_requested.emit())
	actions.add_child(run_button)
	last_results.text = "Last results"
	last_results.hide()
	last_results.pressed.connect(show_results)
	actions.add_child(last_results)
	var audio := page(tabs, "Audio")
	for bus: String in AUDIO:
		var key := bus.to_lower()
		restore(self, "audio", key)
		slider(audio, bus + " (%)", self, key, 0, 100, 1)

func select_mode(index: int) -> void:
	practice_mode = index as PracticeMode
	mode_choice.select(index)
	var is_free := practice_mode == PracticeMode.FREE
	var is_arena := practice_mode == PracticeMode.ARENA
	options.visible = is_free or is_arena
	circuit.visible = practice_mode == PracticeMode.TRAVERSAL
	if enemy_attacks_row:
		enemy_attacks_row.visible = is_free
	if instant_respawn_row:
		instant_respawn_row.visible = is_free
	if squad_row:
		squad_row.visible = is_free
	if taunts_row:
		taunts_row.visible = is_arena
	restart.text = "Restart Wave Arena" if is_arena else "Reset targets and resume"

func open(from_home: bool) -> void:
	heading.text = "SETTINGS" if from_home else "PRACTICE PAUSED"
	close_button.text = "Back    Esc" if from_home else "Resume    Esc"
	main_button.visible = not from_home
	restart.visible = not from_home
	mode_hint.text = "Choose which mode is selected when you open Practice." if from_home else "Changing modes restarts the course."
	show()
	close_button.grab_focus()

func apply_audio() -> void:
	for bus: String in AUDIO:
		var index := AudioServer.get_bus_index(bus)
		var level := clampf(float(get(bus.to_lower())) / 100, 0, 1)
		AudioServer.set_bus_mute(index, level == 0)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(level, .001)))

func present_results(report: Control) -> void:
	if results:
		center.remove_child(results)
		results.queue_free()
	results = report
	center.add_child(results)
	last_results.show()
	show_results()

func show_results() -> void:
	column.hide()
	results.show()

func results_open() -> bool:
	return visible and results != null and results.visible

func back_to_display() -> void:
	if results:
		results.hide()
	column.show()
	run_button.grab_focus()

func restore(object: Object, section: String, key: String) -> void:
	object.set(key, config.get_value(section, key, object.get(key)))

func save() -> void:
	controls.save_bindings(config)
	config.set_value("motion", "steering", motion.steering)
	config.set_value("options", "practice_mode", SAVED_MODE_IDS[practice_mode])
	for key: String in SETTINGS:
		config.set_value("setup", key, tune.get(key))
	for key: String in OPTIONS:
		config.set_value("options", key, get(key))
	for bus: String in AUDIO:
		config.set_value("audio", bus.to_lower(), get(bus.to_lower()))
	var error := config.save(PATH)
	if error != OK:
		push_warning("Could not save practice settings. " + error_string(error))

func change_option(index: int, key: String) -> void:
	set(key, index)

func begin_binding(action: String) -> void:
	binding = action
	key_buttons[action].text = "Press a key…"

func rebind(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var code := controls.event_code(event)
	if code == 0 or -code in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		return
	if code != KEY_ESCAPE and not controls.bind(binding, code):
		key_buttons[binding].text = "Use a key…"
		return
	binding = ""
	for action: String in key_buttons:
		key_buttons[action].text = controls.label(action)

func page(parent: TabContainer, title: String) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.name = title.to_upper()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	parent.add_child(margin)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	margin.add_child(rows)
	return rows

func label(parent: Control, title: String) -> Label:
	var text := Label.new()
	text.text = title
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(text)
	return text

func row(parent: Control, title: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = 33
	parent.add_child(line)
	label(line, title)
	return line

func slider(parent: Control, title: String, object: Object, key: String, low: float, high: float, increment: float) -> void:
	var line := row(parent, title)
	var track := HSlider.new()
	track.custom_minimum_size.x = 276
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	track.min_value = low
	track.max_value = high
	track.step = increment
	track.value = object.get(key)
	line.add_child(track)
	var readout := label(line, str(track.value))
	readout.size_flags_horizontal = Control.SIZE_SHRINK_END
	readout.custom_minimum_size.x = 64
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	track.value_changed.connect(func(value: float) -> void:
		object.set(key, value)
		readout.text = str(snappedf(value, increment))
	)

func choice(parent: Control, title: String, items: Array, index: int) -> OptionButton:
	var list := OptionButton.new()
	list.custom_minimum_size.x = 220
	for item: String in items:
		list.add_item(item)
	list.select(index)
	row(parent, title).add_child(list)
	return list

# Inset the dropdown chevron as far from the right edge as the text sits
# from the left, and keep the text clear of it.
func inset_dropdowns() -> void:
	const PADDING := 12
	var defaults := ThemeDB.get_default_theme()
	theme.set_constant("arrow_margin", "OptionButton", PADDING)
	for state: StringName in defaults.get_stylebox_list("OptionButton"):
		var box := defaults.get_stylebox(state, "OptionButton").duplicate() as StyleBox
		var mirrored := String(state).ends_with("_mirrored")
		box.content_margin_left = PADDING + 8 if mirrored else PADDING
		box.content_margin_right = PADDING if mirrored else PADDING + 8
		theme.set_stylebox(state, "OptionButton", box)
	theme.set_constant("item_start_padding", "PopupMenu", PADDING)
	theme.set_constant("item_end_padding", "PopupMenu", PADDING)

func switch_icon(track_color: String, knob_x: int) -> Texture2D:
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="42" height="22">
		<rect width="42" height="22" rx="11" fill="#%s"/>
		<circle cx="%d" cy="11" r="8" fill="#101b29"/>
	</svg>""" % [track_color, knob_x]
	var icon := Image.new()
	icon.load_svg_from_string(svg)
	return ImageTexture.create_from_image(icon)

func check(parent: Control, title: String, object: Object, key: String) -> HBoxContainer:
	var toggle := CheckButton.new()
	toggle.button_pressed = object.get(key)
	toggle.toggled.connect(func(value: bool) -> void: object.set(key, value))
	var line := row(parent, title)
	line.add_child(toggle)
	return line
