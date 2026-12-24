extends Control

# The front end. It draws over the live title shot and uses the same typeface,
# colors and leaning shapes as the HUD.
const Kit = preload("res://art/kit.gd")
const Pause = preload("res://ui/pause.gd")
const Weapon = preload("res://combat/weapon.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
const HumanRun = preload("res://tools/human_run.gd")
const CoopPage = preload("res://ui/coop_page.gd")
const Wordmark = preload("res://ui/wordmark.gd")
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const SHADE := Color("08101d")
const ROW := 62.0
const TEXT_SIZE := 38.0
const LEAN := .24
const LOGO_SCALE := .92
const MODE := Pause.PracticeMode
# Only modes whose names do not explain themselves get a line of text.
const MODE_DETAILS := {
	MODE.FREE: "Explore the course and set up your own drills. No timer.",
	MODE.TRAVERSAL: "Race through ten gates and beat your best time.",
}

signal practice_selected(mode: int)
signal settings_requested
signal pilot_requested
signal quit_requested
signal update_requested
signal moved
signal chosen

var choosing_mode: bool:
	get: return _modes[0].visible or _solo.visible or coop_page.visible
var preferred_mode := 0
var _solo := VBoxContainer.new()
var coop_page := CoopPage.new()
var difficulty := OptionButton.new()
var starting_weapon := OptionButton.new()
var seed_code := LineEdit.new()
var record_for_ai := false
var unlocks: Unlocks
# The highest earned tier, even if the Dev setting opens the rest.
var tier_limit := Pause.DifficultyProfile.MAX_TIER
var _solo_limit := Pause.DifficultyProfile.MAX_TIER
var _start := Button.new()
var _aids := Label.new()
var _aided := false
# Best solo result from the highest cleared tier.
var record := ""
var _main: Array[Button] = []
var _modes: Array[Button] = []
var _details := {}
var _selected: Button
var _logo: ImageTexture
var _logo_scale := 0.0
var _unit := 1.0
var _left := 0.0
var _age := 0.0
var _mark := Rect2()
var _shade := GradientTexture2D.new()
var _floor := GradientTexture2D.new()
var _pilot: Button
var _update := Button.new()
var _version := Label.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font = HEADING
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		theme.set_stylebox(state, "Button", StyleBoxEmpty.new())
	_build_shade()
	_option(_main, Pause.MODE_NAMES[MODE.ARENA], "", _show_solo)
	_option(_main, "Co-op", "", _show_coop)
	_option(_main, "Practice", "", _show_practice)
	_option(_main, "Settings", "", func() -> void: settings_requested.emit())
	_option(_main, "Quit", "", func() -> void: quit_requested.emit())
	if developer_tools():
		_pilot = Button.new()
		_pilot.text = "F9    AI PILOT"
		_pilot.focus_mode = Control.FOCUS_NONE
		_pilot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_pilot.add_theme_color_override("font_hover_color", Kit.GOLD)
		_pilot.pressed.connect(func() -> void: pilot_requested.emit())
		add_child(_pilot)
	_version.text = "v" + str(ProjectSettings.get_setting("application/config/version"))
	_version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_version.add_theme_font_override("font", BODY)
	_version.add_theme_color_override("font_color", Color(Kit.WHITE, .7))
	add_child(_version)
	_update.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_update.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_hover_pressed_color", "font_pressed_color"]:
		_update.add_theme_color_override(state, Kit.WHITE if state == "font_color" else Kit.GOLD)
	# Clear the highlight on the list while this has the focus.
	_update.focus_entered.connect(func() -> void: _selected = null)
	_update.pressed.connect(func() -> void:
		chosen.emit()
		update_requested.emit())
	_update.hide()
	add_child(_update)
	for mode: int in [MODE.FREE, MODE.TRAVERSAL]:
		_option(_modes, Pause.MODE_NAMES[mode], MODE_DETAILS[mode], func() -> void: practice_selected.emit(mode))
	_option(_modes, "Back", "", show_main)
	_build_solo()
	add_child(coop_page)
	coop_page.hide()
	coop_page.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	coop_page.back.connect(show_main)
	for button in _modes:
		button.hide()
	resized.connect(_layout)
	_layout()

static func developer_tools() -> bool:
	return Pause.developer_tools()

# A newer release is ready. It takes a restart, or a visit to the download page.
func offer_update(version: String, restart: bool) -> void:
	_update.text = ("RESTART TO UPDATE    " if restart else "DOWNLOAD UPDATE    ") + version
	_update.visible = not choosing_mode
	_layout()

# Shade the menu side and let the shot open up toward the Wanderer.
func _build_shade() -> void:
	var across := Gradient.new()
	across.offsets = PackedFloat32Array([0.0, .30, .52, .72])
	across.colors = PackedColorArray([Color(SHADE, .90), Color(SHADE, .72), Color(SHADE, .26), Color(SHADE, 0.0)])
	_shade.gradient = across
	_shade.width = 512
	_shade.height = 1
	var up := Gradient.new()
	up.offsets = PackedFloat32Array([0.0, 1.0])
	up.colors = PackedColorArray([Color(SHADE, 0.0), Color(SHADE, .55)])
	_floor.gradient = up
	_floor.width = 1
	_floor.height = 128
	_floor.fill_to = Vector2(0, 1)

func _option(group: Array[Button], caption: String, detail: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption.to_upper()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# A page change can put a different choice under a stationary cursor.
	# Only actual pointer motion should override keyboard or saved focus.
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion and event.relative != Vector2.ZERO:
			button.grab_focus()
	)
	button.focus_entered.connect(_select.bind(button))
	button.pressed.connect(func() -> void:
		chosen.emit()
		action.call())
	add_child(button)
	group.append(button)
	_details[button] = detail

func _select(button: Button) -> void:
	if _selected == button:
		return
	# The first selection on a page is placed, not chosen by the player.
	if _age > .1:
		moved.emit()
	_selected = button

func show_main(focus_settings := false) -> void:
	var from_modes := _modes[0].visible
	var from_solo := _solo.visible
	var from_coop := coop_page.visible
	_open(_main)
	var index := 0 if preferred_mode == MODE.ARENA else 2
	if focus_settings:
		index = 3
	elif from_modes:
		index = 2
	elif from_coop:
		index = 1
	elif from_solo:
		index = 0
	_main[index].grab_focus()

# Esc, or B on a controller.
func go_back() -> void:
	if coop_page.visible:
		coop_page.go_back()
	else:
		show_main()

func setup_coop(game) -> void:
	coop_page.setup(game)
	_layout()

func _show_coop() -> void:
	_open()
	_solo.hide()
	coop_page.open()

# Back on the page after a session ended by itself, so its reason shows.
func show_coop(reason: String) -> void:
	_show_coop()
	coop_page.say(reason)

func _build_solo() -> void:
	add_child(_solo)
	_solo.hide()
	_solo.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	for tier in Pause.DifficultyProfile.MAX_TIER + 1:
		difficulty.add_item(Pause.DifficultyProfile.label(tier))
	for title in Weapon.NAMES:
		starting_weapon.add_item(title)
	_solo_field("Enemy difficulty", difficulty)
	difficulty.item_selected.connect(func(_tier: int) -> void: _note())
	_solo_field("Starting weapon", starting_weapon)
	# A long name in the list must not widen the button.
	for picker: OptionButton in [difficulty, starting_weapon]:
		picker.fit_to_longest_item = false
	seed_code.placeholder_text = "Random"
	seed_code.max_length = 9
	seed_code.text_changed.connect(func(_text: String) -> void: _note())
	_solo_field("Seed", seed_code)
	if developer_tools():
		_recording_options()
	var actions := HBoxContainer.new()
	_solo.add_child(actions)
	_start.text = "START RUN"
	_start.theme_type_variation = "Primary"
	_start.size_flags_horizontal = SIZE_EXPAND_FILL
	_start.pressed.connect(func() -> void:
		chosen.emit()
		practice_selected.emit(MODE.ARENA))
	actions.add_child(_start)
	var back := Button.new()
	back.text = "BACK    ESC"
	back.pressed.connect(show_main)
	actions.add_child(back)
	_aids.add_theme_color_override("font_color", Kit.GOLD)
	_aids.hide()
	_solo.add_child(_aids)

func _recording_options() -> void:
	var row := HBoxContainer.new()
	_solo.add_child(row)
	var toggle := Button.new()
	toggle.toggle_mode = true
	toggle.size_flags_horizontal = SIZE_EXPAND_FILL
	toggle.text = "Record for AI    OFF"
	toggle.add_theme_color_override("font_pressed_color", Kit.GOLD)
	toggle.add_theme_color_override("font_hover_pressed_color", Kit.GOLD)
	toggle.toggled.connect(func(enabled: bool) -> void:
		record_for_ai = enabled
		toggle.text = "Record for AI    ON" if enabled else "Record for AI    OFF")
	row.add_child(toggle)
	var folder := Button.new()
	folder.text = "Open folder"
	folder.pressed.connect(func() -> void:
		if not HumanRun.open_folder():
			folder.text = "Folder unavailable")
	row.add_child(folder)

func _solo_field(caption: String, picker: Control) -> void:
	var row := HBoxContainer.new()
	_solo.add_child(row)
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(picker)
	if picker is OptionButton:
		picker.item_selected.connect(func(_index: int) -> void: moved.emit())

func configure_solo(settings: Pause) -> void:
	# Share the native-size dropdown, popup and focus styles with Settings.
	_solo.theme = settings.theme
	_solo_limit = settings.solo_limit(tier_limit)
	_aided = settings.immortal or settings.unlimited or settings.unlimited_hover
	_lock_choices()
	difficulty.select(mini(settings.practice_tier, _solo_limit))
	_note()

# Locked choices stay in the lists, with what opens them.
func _lock_choices() -> void:
	for tier in difficulty.item_count:
		var locked := tier > _solo_limit
		difficulty.set_item_disabled(tier, locked)
		difficulty.set_item_text(tier, Pause.DifficultyProfile.label(tier) + ("  (clear Tier %d)" % (tier - 1) if locked else ""))
	for i in starting_weapon.item_count:
		var title: String = Weapon.NAMES[i]
		var open := unlocks == null or unlocks.has_gun(title)
		starting_weapon.set_item_disabled(i, not open)
		starting_weapon.set_item_text(i, title if open else "%s  (%s)" % [title, Unlocks.LOCKED[Unlocks.GUNS[title]][1].trim_suffix(".").to_lower()])
		if not open and starting_weapon.selected == i:
			starting_weapon.select(0)

func _note() -> void:
	var typed := seed_code.text.strip_edges() != ""
	var dev_tier := difficulty.selected > tier_limit
	if typed and RunSeed.read(seed_code.text).is_empty():
		_aids.text = "Random seed. Dev difficulty disables records and unlocks." if dev_tier else "That is not a full seed, so the run will use a random one."
	elif dev_tier:
		_aids.text = "Dev difficulty. No records or unlocks for this run."
	elif typed:
		_aids.text = "Chosen seed. No personal record for this run."
	else:
		_aids.text = "Practice aids on. No personal record for this run."
	_aids.visible = typed or _aided or dev_tier

func _show_solo() -> void:
	_open()
	_start.grab_focus()

func _show_practice() -> void:
	_open(_modes)
	_modes[preferred_mode if preferred_mode != MODE.ARENA else 0].grab_focus()

func _open(group: Array[Button] = []) -> void:
	_age = 0.0
	_mark = Rect2()
	_selected = null
	for button in _main + _modes:
		button.visible = group.has(button)
	_solo.visible = group.is_empty()
	coop_page.hide()
	if _pilot:
		_pilot.visible = not choosing_mode
	_update.visible = _update.text != "" and not choosing_mode
	show()
	_layout()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _layout() -> void:
	_unit = maxf(.6, minf(size.x / 1440.0, size.y / 810.0))
	_left = roundf(size.x * .075)
	_solo.offset_left = _left
	_solo.offset_top = -_px(46)
	_solo.add_theme_constant_override("separation", _px(16))
	for row in _solo.get_children():
		if row is HBoxContainer:
			row.add_theme_constant_override("separation", _px(16))
	coop_page.offset_left = _left
	coop_page.offset_top = -_px(46)
	coop_page.layout(_px)
	for picker: Control in [difficulty, starting_weapon, seed_code]:
		picker.custom_minimum_size = Vector2(_px(310), _px(50))
	_start.custom_minimum_size.y = _px(54)
	_solo.size = Vector2(_px(530), 0)
	theme.default_font_size = _px(TEXT_SIZE)
	if _pilot:
		_pilot.add_theme_font_size_override("font_size", maxi(16, _px(23)))
		_pilot.size = Vector2(180, 48) * _unit
		_pilot.position = size - _pilot.size - Vector2(30, 52) * _unit
	_version.add_theme_font_size_override("font_size", maxi(14, _px(19)))
	_version.size = _version.get_minimum_size()
	_version.position = (size - _version.size - Vector2(30, 22) * _unit).round()
	# Just above the version. Development builds have the pilot in between.
	_update.add_theme_font_size_override("font_size", maxi(16, _px(23)))
	_update.size = Vector2(_update.get_minimum_size().x, _px(48))
	_update.position = (size - _update.size - Vector2(30, 106 if _pilot else 52) * _unit).round()
	for button in _main:
		button.focus_neighbor_right = button.get_path_to(_update) if _update.text != "" else NodePath()
	if _logo_scale != _unit * LOGO_SCALE:
		_logo_scale = _unit * LOGO_SCALE
		_logo = Wordmark.texture(_logo_scale)
	for group: Array[Button] in [_main, _modes]:
		for i in group.size():
			group[i].size = Vector2(420, ROW) * _unit
			group[i].position = _rest(i)
	queue_redraw()

func _rest(index: int) -> Vector2:
	return Vector2(_left, size.y * .5 + (-46 + index * ROW) * _unit).round()

func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_age += dt
	if _solo.visible or coop_page.visible:
		if _age - dt < .4:
			queue_redraw()
		return
	var group := _modes if choosing_mode else _main
	for i in group.size():
		# Rows arrive one after another from the left.
		var enter := 1.0 - pow(1.0 - clampf((_age - .05 * i) / .32, 0.0, 1.0), 3.0)
		group[i].modulate.a = enter
		group[i].position = _rest(i) - Vector2(26 * _unit * (1.0 - enter), 0)
		var on := group[i] == _selected
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			group[i].add_theme_color_override(state, Kit.INK if on else Color(Kit.WHITE, .86))
	if _selected:
		var width := HEADING.get_string_size(_selected.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(TEXT_SIZE)).x
		var goal := Rect2(_selected.position + Vector2(-20 * _unit, 5 * _unit), Vector2(width + 42 * _unit, (ROW - 10) * _unit))
		# Slide between rows. A new page starts in place.
		var follow := 1.0 if _mark.size.x == 0.0 else 1.0 - exp(-dt * 26.0)
		_mark = Rect2(_mark.position.lerp(goal.position, follow), _mark.size.lerp(goal.size, follow))
	queue_redraw()

func _draw() -> void:
	draw_texture_rect(_shade, Rect2(Vector2.ZERO, size), false)
	draw_texture_rect(_floor, Rect2(0, size.y * .72, size.x, size.y * .28), false)
	var arrive := smoothstep(0.0, .4, _age)
	var middle := size.y * .5
	var baseline := middle - 90 * _unit
	if choosing_mode:
		_words(Vector2(_left, baseline), "Solo" if _solo.visible else ("Co-op" if coop_page.visible else "Practice"), 96, Color(Kit.WHITE, arrive))
	else:
		draw_texture(_logo, Vector2(_left, baseline - Wordmark.BASELINE * _logo_scale).round(), Color(1, 1, 1, arrive))
	if _selected and _mark.size.x > 0.0:
		var lean := _mark.size.y * LEAN
		var a := _mark.position
		var b := _mark.end
		draw_colored_polygon(PackedVector2Array([a + Vector2(lean, 0), Vector2(b.x + lean, a.y), b, Vector2(a.x, b.y)]),
			Color(Kit.GOLD, _selected.modulate.a))
		_draw_detail(arrive)

func _draw_detail(alpha: float) -> void:
	var at := Vector2(_left, size.y * .5 + (242 + ROW) * _unit)
	if _details[_selected] != "":
		_words(at, _details[_selected], 22, Color(Kit.WHITE, alpha), BODY, false)
	elif _selected == _main[0] and record != "":
		_words(at, record, 20, Color(Kit.GOLD, alpha))

func _words(at: Vector2, text: String, points: float, color: Color, font: Font = HEADING, caps := true) -> void:
	var shown := text.to_upper() if caps else text
	draw_string(font, at.round(), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(points), color)
