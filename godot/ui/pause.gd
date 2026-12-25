extends ColorRect

const Controls = preload("res://player/controls.gd")
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const Squads = preload("res://combat/squads.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Unlocks = preload("res://run/unlocks.gd")
const Narrator = preload("res://run/narrator.gd")
const HumanRun = preload("res://tools/human_run.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const DISPLAY = preload("res://art/fonts/Tomorrow-ExtraBoldItalic.ttf")
const TEXT = preload("res://art/fonts/Tomorrow-Medium.ttf")
# The title's colours. Page titles lean like the logo and everything else is
# upright. The chosen thing is black on a white block.
const SHADE := Color("070f13")
const PAPER := Color("eef5f7")
const BLACK := Color("121418")
const MUTED := Color("aebcc2")
const PANEL := Color("0f1b20")
const RAISED := Color("22323a")
const HOVER := Color("18272e")
const TRACK := Color("3a4b53")
# Shown at the bottom of the panel for the setting under the cursor or focus.
const HINTS := {
	"record_for_ai": "Saves every Solo run on this computer to train the AI pilot. Off again when you quit.",
	"practice_mode": "Changing modes restarts the course when you resume.",
	"steering": "How sharply you can turn in the air. Higher turns faster.",
	"show_speed": "Shows current and peak horizontal speed above your weapon.",
	"enemy_attacks": "Turn off to practice on passive targets.",
	"immortal": "Take no damage. Solo runs will not be saved.",
	"unlimited": "Never reload. Solo runs will not be saved.",
	"unlimited_hover": "Hover as long as you like. Solo runs will not be saved.",
	"unlimited_jumps": "Press Jump repeatedly in the air without landing.",
	"unlimited_dashes": "Dash again immediately on the ground or in the air.",
	"unlimited_climb": "Keep moving into a wall to climb as long as you like.",
	"half_gravity": "Jump higher and fall more slowly.",
	"instant_respawn": "Defeated targets return at once.",
	"taunts": "Hear the Oracle think aloud during a run and on the results screen.",
	"practice_encounter": "The squad on the combat deck. Changing it restores all targets.",
	"practice_tier": "Higher tiers attack faster and hit harder. Changing it restarts the fight.",
	"all_solo_tiers": "Choose any Solo difficulty. Runs above your earned tier give no unlocks or records.",
	"sensitivity": "Degrees turned for each pixel of mouse movement.",
	"invert": "Move the mouse up to look down.",
	"fov": "Measured across a 16:9 screen.",
	"speed_fov": "Widens the view as you go faster.",
	"shake": "How hard explosions, kills and damage shake the picture. Your aim never moves.",
	"hit_pause": "Holds an enemy’s pose for an instant when you hit it.",
	"bank": "How far the camera leans on wall skims.",
	"distance": "How far the camera sits behind you.",
	"shoulder": "Moves the camera left or right of center.",
	"toggle_hover": "Press the Hover key once to hover and again to drop. Landing also ends it.",
	"jump_hover": "Hold Jump after a double jump to hover. The Hover key works too.",
	"pad_speed": "How fast the right stick turns the camera.",
	"pad_assist": "Turning with a stick slows near an enemy. It never moves your aim for you.",
	"auto_hop": "Hold Jump to keep hopping as you land.",
	"display_mode": "Applies when you close settings.",
	"resolution": "Used in windowed mode. Applies when you close settings.",
	"frame_limit": "Lower limits reduce heat and fan noise.",
	"quality": "Low removes shadows, glow and fog.",
	"render_scale": "Lower values run faster. Text stays sharp.",
	"retro_picture": "Fewer lines and colours, like an old console. Text stays sharp.",
	"vsync": "Prevents tearing and can add a little input delay.",
	"hitmarkers": "The sound that confirms a hit.",
	"impacts": "Bullets striking armor and walls.",
}
const KEY_HINT := "Select a control, then press a key or mouse button. A key already in use swaps places."
const KEY_GROUPS := {
	"Movement": ["Forward", "Back", "Left", "Right", "Jump", "Dodge", "Slide", "Exploit", "Exploit 2", "Hover"],
	"Weapons": ["Fire", "Reload", "Carbine", "Shotgun", "Bow", "Blaster", "Previous", "Cycle up", "Cycle down"],
	"General": ["Build", "Reset", "Diagnostics"],
}
const KEY_NAMES := {
	"Jump": "Jump / wall jump", "Dodge": "Dash",
	"Slide": "Slide / dive", "Exploit 2": "Exploit (second button)", "Previous": "Cycle weapons",
	"Cycle up": "Previous weapon", "Cycle down": "Next weapon", "Build": "Look over your build", "Reset": "Restart"
}
const PATH := "user://practice.cfg"
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(1920, 1200), Vector2i(2560, 1440)]
const LIMITS := [0, 30, 60, 120, 144, 240]
const QUALITY_NAMES := ["Low", "Balanced", "High"]
enum DisplayMode { BORDERLESS, WINDOWED }
# Lines kept free for the text at the bottom.
const HINT_LINES := 2
enum PracticeMode { FREE, ARENA }
const MODE_NAMES := ["Free Practice", "Solo"]
# Keep the original config IDs. The retired IDs 0 and 2 fall back to Free Practice.
const SAVED_MODE_IDS := [1, 3]
var show_speed := false
var enemy_attacks := true
var taunts := true
var hit_pause := true
# Chosen on the Solo screen.
const OPTIONS := ["unlimited_jumps", "unlimited_dashes", "unlimited_climb", "half_gravity",
	"show_speed", "enemy_attacks", "taunts", "hit_pause", "immortal", "unlimited", "unlimited_hover", "instant_respawn", "practice_encounter",
	"practice_tier", "quality", "display_mode", "resolution", "frame_limit", "vsync", "render_scale", "retro_picture"]
const AUDIO := ["Master", "Hitmarkers", "Weapons", "Impacts", "Movement", "Enemies", "Ambience", "Music"]
const AUDIO_KEYS := ["master", "hitmarkers", "weapons", "impacts", "movement", "enemies", "ambience", "music"]
const SETTINGS := ["distance", "shoulder",
	"sensitivity", "invert", "fov", "speed_fov", "bank", "shake"]
signal resume
signal main_menu_requested
signal benchmark_requested
signal pilot_requested
# An action for the current Solo run, or a change to one upgrade's level.
signal dev_requested(action: String, id: String, change: int)

var tune: Setup
var controls: Controls
var motion: Motion
var immortal := false
var practice_mode := PracticeMode.FREE
var unlimited := false
var unlimited_hover := false
var unlimited_jumps := false
var unlimited_dashes := false
var unlimited_climb := false
var half_gravity := false
var free_aid_rows: Array[Control] = []
var instant_respawn := true
var practice_encounter: int = Squads.Squad.FULL_TRIAD
var practice_tier := 0
var reset_targets := false
var quality := 1
var display_mode := DisplayMode.BORDERLESS
var resolution := 1
var frame_limit := 0
var vsync := true
var render_scale := 1.0
var retro_picture := true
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
var tier_choice: OptionButton
var options := VBoxContainer.new()
var enemy_attacks_row: Control
var instant_respawn_row: Control
var squad_row: Control
var taunts_row: Control
var restart := Button.new()
var tabs := TabContainer.new()
var hint := Label.new()
var defaults_button := Button.new()
var _unit := 1.0
# Record Solo runs for the imitation pilot. Not saved.
var record_for_ai := false
var _pilot_row: Control
var _dev_note: Label
var _dev_list := VBoxContainer.new()
# Rows, section titles and level readouts on the developer page, by upgrade or family.
var _dev_rows := {}
var _dev_heads := {}
var _dev_stats: Label
# Evolution tiers for the weapon, the Exploit, movement and the passive.
const PRESETS := [["Generalist", "1/1/1/1"], ["Weapon specialist", "3/1/0/0"], ["Exploit specialist", "1/3/0/0"],
	["Movement specialist", "1/0/3/0"], ["Passive specialist", "0/1/0/3"], ["Hybrid", "2/2/0/0"], ["None", "0/0/0/0"]]
var _dev_levels := {}
# The highest earned tier. The developer switch only affects Solo.
var solo_tier_limit := DifficultyProfile.MAX_TIER:
	set(limit):
		solo_tier_limit = limit
		if tier_choice:
			_lock_tiers()
var all_solo_tiers := false:
	set(enabled):
		all_solo_tiers = enabled and developer_tools()
		if tier_choice:
			_lock_tiers()
# What each unlock row says, by ID.
var _unlock_states := {}
# Off when saved settings were not loaded, so a check can never replace them.
var _saves := true
var _look: Theme
# Everything measured in layout units, reapplied when the window changes size.
var _sized: Array[Callable] = []
var _rows: Array[PanelContainer] = []
var _active: PanelContainer
var _pointer := Vector2.INF
var _seen_focus: Control
# Values before saved settings load, by owner and key.
var _fallback := {}
# Widgets that "Reset to defaults" restores, by page.
var _restores := {}
var _page_index := 0

func build(settings: Setup, movement_settings: Motion, keys: Controls, load_saved := true) -> void:
	tune = settings
	motion = movement_settings
	controls = keys
	_saves = load_saved
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(SHADE, .94)
	theme = Theme.new()
	hide()
	for key: String in SETTINGS:
		remember(tune, key)
	for key: String in OPTIONS:
		remember(self, key)
	for bus: String in AUDIO:
		remember(self, bus.to_lower())
	for key: String in Controls.OPTIONS:
		remember(controls, key)
	remember(motion, "steering")
	if load_saved:
		config.load(PATH)
	controls.restore_bindings(config)
	# Older builds always wrote this down, so their default of 26 was not a choice.
	var steering: float = config.get_value("motion", "steering", config.get_value("motion0", "steering", motion.steering))
	motion.steering = config.get_value("motion", "air_steering", motion.steering if is_equal_approx(steering, 26.0) else steering)
	for key: String in SETTINGS:
		restore(tune, "setup", key)
	for key: String in OPTIONS:
		restore(self, "options", key)
	practice_encounter = clampi(int(practice_encounter), 0, Squads.SQUADS.size() - 1)
	practice_tier = clampi(int(practice_tier), 0, DifficultyProfile.MAX_TIER)
	var saved_mode := SAVED_MODE_IDS.find(config.get_value("options", "practice_mode", 0))
	practice_mode = maxi(0, saved_mode) as PracticeMode
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fit(func() -> void:
		column.custom_minimum_size.x = _px(880)
		column.add_theme_constant_override("separation", _px(14)))
	center.add_child(column)
	_build_header()
	column.add_child(tabs)
	_fit(func() -> void: tabs.custom_minimum_size.y = _px(500))
	_build_game(page("Game"))
	_build_camera(page("Camera"))
	_build_controls(page("Controls"))
	_build_display(page("Display"))
	_build_audio(page("Audio"))
	_build_unlocks(page("Unlocks"))
	if developer_tools():
		remember(self, "all_solo_tiers")
		restore(self, "dev", "all_solo_tiers")
		_build_dev(page("Dev"))
	_build_footer()
	tabs.tab_changed.connect(func(_index: int) -> void: _describe(null))
	resized.connect(_layout)
	select_mode(practice_mode)
	_layout()

func remember(object: Object, key: String) -> void:
	_fallback[[object, key]] = object.get(key)

func _build_header() -> void:
	var header := HBoxContainer.new()
	column.add_child(header)
	heading = label(header, "PAUSED")
	heading.add_theme_font_override("font", DISPLAY)
	heading.add_theme_color_override("font_color", PAPER)
	_fit(func() -> void:
		header.add_theme_constant_override("separation", _px(12))
		heading.add_theme_font_size_override("font_size", _px(44)))
	main_button.text = "MAIN MENU"
	main_button.pressed.connect(func() -> void: main_menu_requested.emit())
	main_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(main_button)
	close_button.theme_type_variation = "Primary"
	close_button.pressed.connect(func() -> void: resume.emit())
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(close_button)

func _build_footer() -> void:
	var footer := HBoxContainer.new()
	column.add_child(footer)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.max_lines_visible = HINT_LINES
	hint.add_theme_color_override("font_color", MUTED)
	footer.add_child(hint)
	defaults_button.text = "RESET TO DEFAULTS"
	defaults_button.pressed.connect(func() -> void: restore_defaults(tabs.current_tab))
	footer.add_child(defaults_button)
	_fit(func() -> void:
		# Room for two lines, so a longer hint never moves the menu.
		var hint_size := maxi(14, _px(18))
		hint.add_theme_font_size_override("font_size", hint_size)
		var line := ceili(TEXT.get_height(hint_size))
		footer.custom_minimum_size.y = maxi(_px(48), line * HINT_LINES + hint.get_theme_constant("line_spacing") * (HINT_LINES - 1))
		footer.add_theme_constant_override("separation", _px(24)))

func _build_game(game: VBoxContainer) -> void:
	section(game, "Mode")
	mode_choice = choice(game, "Game mode", MODE_NAMES, practice_mode, "practice_mode")
	mode_choice.item_selected.connect(select_mode)
	check(game, "Speed display", self, "show_speed")
	slider(game, "Air steering", motion, "steering", 10, 65, 1, "%d m/s²")
	game.add_child(options)
	section(options, "Fight")
	var tiers: Array[String] = []
	for level in DifficultyProfile.MAX_TIER + 1:
		tiers.append(DifficultyProfile.label(level))
	# A new squad or tier rebuilds the combat deck when play resumes.
	var squad := choice(options, "Encounter", Squads.names(), practice_encounter, "practice_encounter")
	squad_row = squad.get_meta("row")
	squad.item_selected.connect(func(index: int) -> void:
		practice_encounter = index
		reset_targets = true
	)
	tier_choice = choice(options, "Clearance Tier", tiers, practice_tier, "practice_tier")
	tier_choice.item_selected.connect(func(index: int) -> void:
		practice_tier = index
		reset_targets = true
	)
	enemy_attacks_row = check(options, "Enemy attacks", self, "enemy_attacks")
	instant_respawn_row = check(options, "Instant respawns", self, "instant_respawn")
	taunts_row = check(options, "Narration", self, "taunts")
	section(options, "Practice aids")
	check(options, "Invulnerable", self, "immortal")
	check(options, "Unlimited ammunition", self, "unlimited")
	check(options, "Unlimited hover", self, "unlimited_hover")
	free_aid_rows.append(check(options, "Unlimited jumps", self, "unlimited_jumps"))
	free_aid_rows.append(check(options, "Unlimited dashes", self, "unlimited_dashes"))
	free_aid_rows.append(check(options, "Unlimited wall climb", self, "unlimited_climb"))
	free_aid_rows.append(check(options, "Half gravity", self, "half_gravity"))
	_fit(func() -> void: options.add_theme_constant_override("separation", _px(4)))
	restart.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_fit(func() -> void: restart.custom_minimum_size.y = _px(40))
	options.add_child(restart)
	restart.pressed.connect(func() -> void:
		reset_targets = true
		resume.emit()
	)

func _build_camera(camera: VBoxContainer) -> void:
	section(camera, "Aim")
	slider(camera, "Mouse sensitivity", tune, "sensitivity", 0.015, 0.35, 0.005, "%.3f")
	check(camera, "Invert vertical look", tune, "invert")
	section(camera, "View")
	slider(camera, "Field of view", tune, "fov", 65, 110, 1, "%d°")
	slider(camera, "Speed effect", tune, "speed_fov", 0, 12, 1, "+%d°")
	slider(camera, "Camera lean", tune, "bank", 0, 4, 0.5, "%.1f°")
	slider(camera, "Camera shake", tune, "shake", 0, 1, 0.05, "%d%%", 100.0)
	check(camera, "Hit pause", self, "hit_pause")
	slider(camera, "Camera distance", tune, "distance", 2.5, 7, 0.1, "%.1f m")
	slider(camera, "Shoulder offset", tune, "shoulder", -1.5, 1.5, 0.05, "%.2f m")

func _build_controls(keys: VBoxContainer) -> void:
	section(keys, "Hold or toggle")
	check(keys, "Toggle hover", controls, "toggle_hover")
	check(keys, "Hover with Jump", controls, "jump_hover")
	check(keys, "Automatic hopping", controls, "auto_hop")
	section(keys, "Controller")
	slider(keys, "Stick turn speed", controls, "pad_speed", 0.4, 2.0, 0.05, "%d%%", 100.0)
	check(keys, "Slow down on targets", controls, "pad_assist")
	for action: String in Controls.PAD_NAMES:
		# Solo runs keep one gun, so the slots only matter in practice.
		if action in Controls.SLOTS:
			continue
		var shown := label(row(keys, KEY_NAMES.get(action, action), "Controller buttons are fixed. The sticks move and look, and Start pauses."), Controls.PAD_NAMES[action])
		shown.size_flags_horizontal = Control.SIZE_SHRINK_END
	for group: String in KEY_GROUPS:
		section(keys, group)
		for action: String in KEY_GROUPS[group]:
			var line := row(keys, KEY_NAMES.get(action, action), KEY_HINT)
			var button := Button.new()
			button.text = controls.key_label(action)
			button.pressed.connect(begin_binding.bind(action))
			_fit(func() -> void: button.custom_minimum_size = Vector2(_px(200), _px(34)))
			key_buttons[action] = button
			line.add_child(button)
	_restores[_page_index].append(func() -> void:
		binding = ""
		controls.bindings = Controls.DEFAULTS.duplicate()
		controls.clear()
		refresh_keys())

func _build_display(display: VBoxContainer) -> void:
	section(display, "Window")
	var mode_picker := choice(display, "Display mode", ["Borderless", "Windowed"], display_mode, "display_mode")
	var resolutions: Array[String] = []
	for value: Vector2i in RESOLUTIONS:
		resolutions.append("%d × %d" % [value.x, value.y])
	var size_picker := choice(display, "Window size", resolutions, resolution, "resolution")
	size_picker.disabled = display_mode == DisplayMode.BORDERLESS
	size_picker.item_selected.connect(change_option.bind("resolution"))
	mode_picker.item_selected.connect(func(index: int) -> void:
		display_mode = index as DisplayMode
		size_picker.disabled = display_mode == DisplayMode.BORDERLESS
	)
	section(display, "Performance")
	choice(display, "Quality", QUALITY_NAMES, quality, "quality").item_selected.connect(change_option.bind("quality"))
	slider(display, "3D resolution", self, "render_scale", 0.5, 1.0, 0.05, "%d%%", 100.0)
	check(display, "Retro picture", self, "retro_picture")
	choice(display, "Frame limit", ["Off", "30", "60", "120", "144", "240"], frame_limit, "frame_limit").item_selected.connect(change_option.bind("frame_limit"))
	check(display, "Vertical sync", self, "vsync")
	section(display, "Benchmark")
	var line := row(display, "Measure performance", "A 6-second warm-up and a 20-second test. VSync and the frame limit are off while it runs.")
	last_results.text = "LAST RESULTS"
	last_results.hide()
	last_results.pressed.connect(show_results)
	line.add_child(last_results)
	run_button.text = "RUN BENCHMARK"
	run_button.pressed.connect(func() -> void: benchmark_requested.emit())
	line.add_child(run_button)

# What can still be earned, and how.
func _build_unlocks(list: VBoxContainer) -> void:
	section(list, "Earned during Solo runs")
	for id: String in Unlocks.LOCKED:
		var line := row(list, Unlocks.LOCKED[id][0], Unlocks.LOCKED[id][1])
		var shown := label(line, "")
		shown.size_flags_horizontal = Control.SIZE_SHRINK_END
		_unlock_states[id] = shown

func show_unlocks(unlocks: Unlocks) -> void:
	for id: String in _unlock_states:
		var open := unlocks.has(id)
		_unlock_states[id].text = "Unlocked" if open else "Locked"
		_unlock_states[id].add_theme_color_override("font_color", PAPER if open else MUTED)

static func developer_tools() -> bool:
	return OS.is_debug_build() or "--dev-tools" in OS.get_cmdline_user_args()

func _build_dev(dev: VBoxContainer) -> void:
	section(dev, "Solo")
	check(dev, "Allow all Solo difficulties", self, "all_solo_tiers")
	_dev_button(row(dev, "Unlock everything", "Opens every unlock and Clearance Tier for good."), "UNLOCK", 200).pressed.connect(
		func() -> void: dev_requested.emit("unlock", "", 0))
	section(dev, "AI pilot")
	var pilot := _dev_button(row(dev, "Watch the pilot play", "Starts new runs and replays old ones. F9 opens it from the title too."), "OPEN", 200)
	pilot.pressed.connect(func() -> void: pilot_requested.emit())
	_pilot_row = pilot.get_parent().get_parent()
	remember(self, "record_for_ai")
	check(dev, "Record for AI", self, "record_for_ai")
	var folder := _dev_button(row(dev, "Recorded runs"), "OPEN FOLDER", 200)
	folder.pressed.connect(func() -> void:
		if not HumanRun.open_folder():
			folder.text = "UNAVAILABLE")
	section(dev, "Current run")
	_dev_note = label(dev, "Start a Solo run for more tools.")
	dev.add_child(_dev_list)
	_fit(func() -> void: _dev_list.add_theme_constant_override("separation", _px(4)))
	section(_dev_list, "This run")
	for item: Array in [
		["Offer an upgrade", "offer", "OFFER    F1", "Opens a choice of three. Using any of these tools stops the run from being saved."],
		["Gain a level", "level", "+1 LEVEL", "The upgrade waits until the wave ends, as usual."],
		["Gain ten levels", "level10", "+10 LEVELS", ""],
		["Choose what is owed", "choose", "CHOOSE", "Opens every waiting upgrade and evolution now."],
		["Evolution point", "point", "+1 POINT", "One more than the run would give."],
		["Random build", "random", "RANDOM", "The picks and points this level would have, at random."],
		["Send small machines", "group", "SEND 8", ""],
		["Send large machines", "large", "SEND 3", ""],
		["Send an Agent", "agent", "SEND 1", "It counts as a larger enemy, and beating it does not end the Space."],
		["Refill health, hover and ammunition", "refill", "REFILL    F2", "Also gives back your air dash."],
		["Defeat an Agent", "kill", "DEFEAT    F4", "The one you are fighting, or the closest."],
		["Clear this Space", "clear", "CLEAR    F10", "Defeats every Agent, then moves on through the usual choices."],
	]:
		var button := _dev_button(row(_dev_list, item[0], item[3]), item[2], 200)
		button.pressed.connect(func() -> void: dev_requested.emit(item[1], "", 0))
	section(_dev_list, "Evolutions")
	for preset: Array in PRESETS:
		var pick := _dev_button(row(_dev_list, preset[0], "Weapon, Exploit, movement and passive."), preset[1], 200)
		pick.pressed.connect(func() -> void: dev_requested.emit("tiers", preset[1], 0))
	section(_dev_list, "Computed values")
	_dev_stats = label(_dev_list, "")
	for family: String in Build.FAMILIES:
		section(_dev_list, family)
		_dev_heads[family] = _dev_list.get_child(-1)
		for id: String in Build.UPGRADES:
			if Build.family(id) != family:
				continue
			var line := row(_dev_list, Build.title(id))
			_dev_rows[id] = line.get_parent()
			var less := _dev_button(line, "−", 44)
			less.pressed.connect(func() -> void: dev_requested.emit("level", id, -1))
			var level := label(line, "")
			level.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_fit(func() -> void: level.custom_minimum_size.x = _px(64))
			_dev_levels[id] = level
			var more := _dev_button(line, "+", 44)
			more.pressed.connect(func() -> void: dev_requested.emit("level", id, 1))
	_restores[_page_index].append(func() -> void: dev_requested.emit("empty", "", 0))
	show_dev(null)

func _dev_button(line: HBoxContainer, text: String, width: int) -> Button:
	var button := Button.new()
	button.text = text
	_fit(func() -> void: button.custom_minimum_size = Vector2(_px(width), _px(34)))
	line.add_child(button)
	return button

# What the run's gun can use, at the levels it has, and what it adds up to.
func show_dev(run) -> void:
	var build: Build = run.build if run else null
	if not _dev_note:
		return
	_dev_note.visible = build == null
	_dev_list.visible = build != null
	if not build:
		return
	var lines: Array[String] = []
	for stat: String in Build.Stats.TABLE:
		lines.append("%s %s" % [Build.Stats.TABLE[stat][0], Build.Stats.show(stat, run.value(stat))])
	var total := 0.0
	for kind: int in run.ledger:
		total += run.ledger[kind]
	var parts: Array[String] = []
	for kind: int in run.ledger:
		parts.append("%s %d%%" % [run.Source.NAMES[kind], roundi(100.0 * run.ledger[kind] / maxf(1.0, total))])
	_dev_stats.text = "  ·  ".join(lines) + "\n\nDamage %d, %d per second. %s" % [roundi(total), roundi(total / maxf(1.0, run.elapsed)), "  ·  ".join(parts)]
	_dev_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for id: String in _dev_rows:
		_dev_rows[id].visible = build.fits(id)
		var level := build.level(id)
		_dev_levels[id].text = "%d / %d" % [level, Build.top_level(id)]
		_dev_levels[id].add_theme_color_override("font_color", PAPER if level else MUTED)
		_dev_rows[id].set_meta("hint", ("Next: " if level and level < Build.top_level(id) else "") + Build.detail(id, level + 1))
	if _active:
		hint.text = _active.get_meta("hint")

func _build_audio(audio: VBoxContainer) -> void:
	section(audio, "Volume")
	for bus: String in AUDIO:
		var key := bus.to_lower()
		restore(self, "audio", key)
		slider(audio, bus, self, key, 0, 100, 1, "%d%%")

func select_mode(index: int) -> void:
	practice_mode = index as PracticeMode
	mode_choice.select(index)
	var is_free := practice_mode == PracticeMode.FREE
	var is_arena := practice_mode == PracticeMode.ARENA
	for aid in free_aid_rows:
		aid.visible = is_free
	if enemy_attacks_row:
		enemy_attacks_row.visible = is_free
	if instant_respawn_row:
		instant_respawn_row.visible = is_free
	if squad_row:
		squad_row.visible = is_free
	if taunts_row:
		taunts_row.visible = is_arena and Narrator.written()
	_lock_tiers()
	restart.text = "RESTART RUN" if is_arena else "RESET TARGETS"

func solo_limit(earned: int) -> int:
	return DifficultyProfile.MAX_TIER if all_solo_tiers else earned

func _lock_tiers() -> void:
	var limit := solo_limit(solo_tier_limit)
	for tier in tier_choice.item_count:
		tier_choice.set_item_disabled(tier, practice_mode == PracticeMode.ARENA and tier > limit)

func open(from_home: bool) -> void:
	_lock_tiers()
	heading.text = "SETTINGS" if from_home else "PAUSED"
	close_button.text = "BACK    ESC" if from_home else "RESUME    ESC"
	main_button.visible = not from_home
	restart.visible = not from_home
	# The pilot takes the place of the title, so it cannot start over a run.
	if _pilot_row:
		_pilot_row.visible = from_home
	show()
	_describe(null)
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
	if not _saves:
		return
	controls.save_bindings(config)
	config.set_value("motion", "air_steering", motion.steering)
	config.set_value("options", "practice_mode", SAVED_MODE_IDS[practice_mode])
	if developer_tools():
		config.set_value("dev", "all_solo_tiers", all_solo_tiers)
	for key: String in SETTINGS:
		config.set_value("setup", key, tune.get(key))
	for key: String in OPTIONS:
		config.set_value("options", key, get(key))
	for bus: String in AUDIO:
		config.set_value("audio", bus.to_lower(), get(bus.to_lower()))
	var error := config.save(PATH)
	if error != OK:
		push_warning("Could not save practice settings. " + error_string(error))

func turn_page(step: int) -> void:
	tabs.current_tab = wrapi(tabs.current_tab + step, 0, tabs.get_tab_count())
	tabs.get_tab_bar().grab_focus()

func change_option(index: int, key: String) -> void:
	set(key, index)

func begin_binding(action: String) -> void:
	# Leave any earlier prompt before starting another.
	refresh_keys()
	binding = action
	key_buttons[action].text = "PRESS A KEY"
	key_buttons[action].theme_type_variation = "Primary"

func rebind(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var code := controls.event_code(event)
	if code == 0 or -code in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		return
	if code != KEY_ESCAPE and not controls.bind(binding, code):
		key_buttons[binding].text = "USE A KEY"
		return
	binding = ""
	refresh_keys()

func refresh_keys() -> void:
	for action: String in key_buttons:
		key_buttons[action].text = controls.key_label(action)
		key_buttons[action].theme_type_variation = ""

func restore_defaults(index: int) -> void:
	for action: Callable in _restores[index]:
		action.call()

# --- Layout ---------------------------------------------------------------

func _px(points: float) -> int:
	return roundi(points * _unit)

func _fit(apply: Callable) -> void:
	_sized.append(apply)

func _layout() -> void:
	_unit = clampf(minf(size.x / 1440.0, size.y / 810.0), .72, 3.0)
	_restyle()
	for apply in _sized:
		apply.call()

func _box(tint: Color, across := 0.0, down := 0.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = tint
	box.content_margin_left = _px(across)
	box.content_margin_right = _px(across)
	box.content_margin_top = _px(down)
	box.content_margin_bottom = _px(down)
	return box

# Every edit to a theme in use restyles the whole menu, so fill in a new one and
# merge it once. The main menu shares the same theme object.
func _restyle() -> void:
	_look = Theme.new()
	_look.default_font = TEXT
	for type in ["Button", "TabContainer", "TabBar"]:
		_look.set_font("font", type, preload("res://art/fonts/Tomorrow-SemiBold.ttf"))
	_look.default_font_size = maxi(14, _px(20))
	_look.set_color("font_color", "Label", PAPER)
	var focus := _box(Color.TRANSPARENT)
	focus.draw_center = false
	focus.border_color = PAPER
	focus.set_border_width_all(maxi(1, _px(2)))
	_look.set_type_variation("Primary", "Button")
	for type in ["Button", "Primary"]:
		var base := PAPER if type == "Primary" else RAISED
		_look.set_stylebox("normal", type, _box(base, 18, 7))
		_look.set_stylebox("hover", type, _box(base.lightened(.14), 18, 7))
		_look.set_stylebox("pressed", type, _box(base.darkened(.16), 18, 7))
		_look.set_stylebox("disabled", type, _box(Color(base, .4), 18, 7))
		_look.set_stylebox("focus", type, focus)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			_look.set_color(state, type, BLACK if type == "Primary" else PAPER)
		_look.set_color("font_disabled_color", type, Color(MUTED, .5))
	# On white, a white outline would vanish, so it stands clear of the block.
	var apart := focus.duplicate() as StyleBoxFlat
	apart.set_expand_margin_all(_px(4))
	_look.set_stylebox("focus", "Primary", apart)
	_restyle_tabs(focus)
	_restyle_inputs(focus)
	_restyle_scrollbar()
	theme.merge_with(_look)

func _restyle_tabs(focus: StyleBox) -> void:
	var idle := _box(Color.TRANSPARENT, 20, 9)
	var over := _box(HOVER, 20, 9)
	var chosen := _box(PAPER, 20, 9)
	# Shows on the white tab and against the dark around it.
	var ring := focus.duplicate() as StyleBoxFlat
	ring.border_color = Color("6f8c98")
	ring.set_border_width_all(maxi(2, _px(3)))
	for type in ["TabContainer", "TabBar"]:
		_look.set_stylebox("tab_unselected", type, idle)
		_look.set_stylebox("tab_hovered", type, over)
		_look.set_stylebox("tab_selected", type, chosen)
		_look.set_stylebox("tab_focus", type, ring)
		_look.set_color("font_selected_color", type, BLACK)
		_look.set_color("font_unselected_color", type, MUTED)
		_look.set_color("font_hovered_color", type, PAPER)
		_look.set_font_size("font_size", type, maxi(14, _px(22)))
	_look.set_constant("side_margin", "TabContainer", 0)
	_look.set_stylebox("tabbar_background", "TabContainer", StyleBoxEmpty.new())
	_look.set_stylebox("panel", "TabContainer", _box(PANEL))

func _restyle_inputs(focus: StyleBox) -> void:
	# Inset the dropdown chevron as far from the right edge as the text sits
	# from the left, and keep the text clear of it.
	_look.set_constant("arrow_margin", "OptionButton", _px(14))
	_look.set_icon("arrow", "OptionButton", _icon("""<svg xmlns="http://www.w3.org/2000/svg" width="12" height="8">
		<path d="M1.5 1.5 6 6l4.5-4.5" fill="none" stroke="#aebcc2" stroke-width="2"/></svg>"""))
	_look.set_font("font", "OptionButton", TEXT)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var box := _box({"normal": RAISED, "hover": RAISED.lightened(.14), "pressed": RAISED.darkened(.16), "disabled": Color(RAISED, .4)}[state], 14, 6)
		box.content_margin_right = _px(36)
		_look.set_stylebox(state, "OptionButton", box)
	_look.set_stylebox("focus", "OptionButton", focus)
	_look.set_font("font", "LineEdit", TEXT)
	_look.set_color("font_color", "LineEdit", PAPER)
	_look.set_color("font_placeholder_color", "LineEdit", MUTED)
	_look.set_color("caret_color", "LineEdit", PAPER)
	_look.set_stylebox("normal", "LineEdit", _box(RAISED, 14, 6))
	_look.set_stylebox("focus", "LineEdit", focus)
	var popup := _box(RAISED, 4, 4)
	popup.border_color = Color("50656f")
	popup.set_border_width_all(1)
	_look.set_stylebox("panel", "PopupMenu", popup)
	_look.set_stylebox("hover", "PopupMenu", _box(Color("3b515b")))
	_look.set_constant("item_start_padding", "PopupMenu", _px(10))
	_look.set_constant("item_end_padding", "PopupMenu", _px(14))
	_look.set_constant("v_separation", "PopupMenu", _px(8))
	_look.set_font_size("font_size", "PopupMenu", _look.default_font_size)
	_look.set_icon("unchecked", "CheckButton", switch_icon(TRACK, MUTED, 4))
	_look.set_icon("checked", "CheckButton", switch_icon(PAPER, BLACK, 24))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		_look.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	_look.set_stylebox("focus", "CheckButton", focus)
	var track := _box(TRACK, 0, 2)
	var filled := _box(PAPER, 0, 2)
	_look.set_stylebox("slider", "HSlider", track)
	_look.set_stylebox("grabber_area", "HSlider", filled)
	_look.set_stylebox("grabber_area_highlight", "HSlider", filled)
	var knob := """<svg xmlns="http://www.w3.org/2000/svg" width="18" height="20"><rect x="%s" width="%s" height="20" fill="#eef5f7"/></svg>"""
	_look.set_icon("grabber", "HSlider", _icon(knob % [5, 8]))
	_look.set_icon("grabber_highlight", "HSlider", _icon(knob % [3, 12]))

func _restyle_scrollbar() -> void:
	_look.set_stylebox("scroll", "VScrollBar", _box(Color("16242b"), 3, 0))
	_look.set_stylebox("scroll_focus", "VScrollBar", _box(Color("16242b"), 3, 0))
	_look.set_stylebox("grabber", "VScrollBar", _box(Color("50656f")))
	_look.set_stylebox("grabber_highlight", "VScrollBar", _box(Color("7a929d")))
	_look.set_stylebox("grabber_pressed", "VScrollBar", _box(PAPER))

func _icon(svg: String) -> Texture2D:
	var icon := Image.new()
	icon.load_svg_from_string(svg, _unit)
	return ImageTexture.create_from_image(icon)

func switch_icon(track: Color, knob: Color, knob_x: int) -> Texture2D:
	return _icon("""<svg xmlns="http://www.w3.org/2000/svg" width="44" height="24">
		<rect width="44" height="24" fill="#%s"/>
		<rect x="%d" y="4" width="16" height="16" fill="#%s"/>
	</svg>""" % [track.to_html(false), knob_x, knob.to_html(false)])

# Light the row under a moving pointer, otherwise the row holding focus.
func _process(_dt: float) -> void:
	if not visible or not column.visible:
		return
	var at := get_global_mouse_position()
	var focus := get_viewport().gui_get_focus_owner()
	if at != _pointer:
		_pointer = at
		var over: PanelContainer
		var view := tabs.get_current_tab_control()
		if view and view.get_global_rect().has_point(at):
			for line in _rows:
				if line.is_visible_in_tree() and line.get_global_rect().has_point(at):
					over = line
		_describe(over)
	elif focus != _seen_focus:
		for line in _rows:
			if focus and line.is_ancestor_of(focus):
				_describe(line)
	_seen_focus = focus

func _describe(line: PanelContainer) -> void:
	if line != _active:
		if _active:
			_active.add_theme_stylebox_override("panel", _box(Color.TRANSPARENT, 14, 3))
		_active = line
		if _active:
			_active.add_theme_stylebox_override("panel", _box(HOVER, 14, 3))
	hint.text = line.get_meta("hint") if line else ""

# --- Rows -----------------------------------------------------------------

func page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title.to_upper()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)
	var rows := VBoxContainer.new()
	margin.add_child(rows)
	_fit(func() -> void:
		for side: String in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, _px(18))
		rows.add_theme_constant_override("separation", _px(4)))
	_page_index = tabs.get_child_count() - 1
	_restores[_page_index] = []
	return rows

func section(parent: Control, title: String) -> void:
	var margin := MarginContainer.new()
	parent.add_child(margin)
	var text := label(margin, title.to_upper())
	text.add_theme_color_override("font_color", MUTED)
	var first := margin.get_index() == 0 and parent != options
	_fit(func() -> void:
		margin.add_theme_constant_override("margin_left", _px(14))
		margin.add_theme_constant_override("margin_top", 0 if first else _px(16))
		text.add_theme_font_size_override("font_size", maxi(14, _px(18))))

func label(parent: Control, title: String) -> Label:
	var text := Label.new()
	text.text = title
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(text)
	return text

func row(parent: Control, title: String, detail := "") -> HBoxContainer:
	var panel := PanelContainer.new()
	panel.set_meta("hint", detail)
	parent.add_child(panel)
	_rows.append(panel)
	var line := HBoxContainer.new()
	panel.add_child(line)
	label(line, title)
	_fit(func() -> void:
		panel.custom_minimum_size.y = _px(42)
		panel.add_theme_stylebox_override("panel", _box(HOVER if panel == _active else Color.TRANSPARENT, 14, 3))
		line.add_theme_constant_override("separation", _px(12)))
	return line

func slider(parent: Control, title: String, object: Object, key: String, low: float, high: float,
		increment: float, format: String, shown_scale := 1.0) -> void:
	var line := row(parent, title, HINTS.get(key, ""))
	var track := HSlider.new()
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The wheel scrolls the page. It must not nudge a value on the way past.
	track.scrollable = false
	track.min_value = low
	track.max_value = high
	track.step = increment
	track.value = object.get(key)
	line.add_child(track)
	var show_value := func(value: float) -> String:
		var amount := snappedf(value, increment) * shown_scale
		return format % (amount if format.contains("f") else roundi(amount))
	var readout := label(line, show_value.call(track.value))
	readout.size_flags_horizontal = Control.SIZE_SHRINK_END
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fit(func() -> void:
		track.custom_minimum_size.x = _px(280)
		readout.custom_minimum_size.x = _px(84))
	track.value_changed.connect(func(value: float) -> void:
		object.set(key, value)
		readout.text = show_value.call(value)
		if object == self and key in AUDIO_KEYS:
			apply_audio()
	)
	var original: Variant = _fallback[[object, key]]
	_restores[_page_index].append(func() -> void: track.value = original)

func choice(parent: Control, title: String, items: Array, index: int, key: String) -> OptionButton:
	var line := row(parent, title, HINTS.get(key, ""))
	var list := OptionButton.new()
	for item: String in items:
		list.add_item(item)
	list.select(index)
	line.add_child(list)
	list.set_meta("row", line.get_parent())
	_fit(func() -> void: list.custom_minimum_size = Vector2(_px(320), _px(34)))
	# Resetting the page keeps the current mode. It is a choice, not a setting.
	if _fallback.has([self, key]):
		var original: int = _fallback[[self, key]]
		_restores[_page_index].append(func() -> void:
			if list.selected != original:
				list.select(original)
				list.item_selected.emit(original))
	return list

func check(parent: Control, title: String, object: Object, key: String) -> Control:
	var line := row(parent, title, HINTS.get(key, ""))
	var toggle := CheckButton.new()
	toggle.button_pressed = object.get(key)
	toggle.toggled.connect(func(value: bool) -> void: object.set(key, value))
	line.add_child(toggle)
	var panel := line.get_parent() as PanelContainer
	# The whole row is the target, not just the switch.
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			toggle.button_pressed = not toggle.button_pressed
			toggle.grab_focus())
	var original: bool = _fallback[[object, key]]
	_restores[_page_index].append(func() -> void: toggle.button_pressed = original)
	return panel
