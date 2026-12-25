extends Control

# The front end. It draws over the live title shot. The words are plain and
# upright, like labels on a rack, and the chosen one is black on a white block
# that echoes the doorway in the shot. Gold is left for the logo and the record.
const Kit = preload("res://art/kit.gd")
const Pause = preload("res://ui/pause.gd")
const Weapon = preload("res://combat/weapon.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
const CoopPage = preload("res://ui/coop_page.gd")
const ClassChoice = preload("res://ui/class_choice.gd")
const Wordmark = preload("res://ui/wordmark.gd")
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const SHADE := Pause.SHADE
const PAPER := Pause.PAPER
const BLACK := Pause.BLACK
const ROW := 62.0
const TEXT_SIZE := 38.0
# Space left and right of the words in the white block.
const INSET := 18.0
# Between the letters of a row.
const TRACKING := 1.5
# How far across the shade reaches. The doorway starts here and stays plain white.
const SHADE_END := .53
# Solo and Co-op have more rows than the lists, so they start this much higher.
const LIFT := 90.0
const LOGO_SCALE := 1.0
const MODE := Pause.PracticeMode

signal practice_selected(mode: int)
signal settings_requested
signal quit_requested
signal update_requested
signal moved
signal chosen

# On the Solo or Co-op page.
var choosing_run: bool:
	get: return _solo.visible or coop_page.visible
var preferred_mode := 0
var turn_area := Control.new()
var _solo := VBoxContainer.new()
var coop_page := CoopPage.new()
var difficulty := OptionButton.new()
var starting_class := ClassChoice.new()
var starting_weapon := OptionButton.new()
var seed_code := LineEdit.new()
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
var _selected: Button
var _logo: ImageTexture
var _logo_scale := 0.0
var _label := FontVariation.new()
var _unit := 1.0
var _left := 0.0
var _age := 0.0
var _mark := Rect2()
var _shade := GradientTexture2D.new()
var _floor := GradientTexture2D.new()
var _update := Button.new()
var _version := Label.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	_label.base_font = BODY
	theme.default_font = _label
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		theme.set_stylebox(state, "Button", StyleBoxEmpty.new())
	_build_shade()
	# Behind the menu buttons so they keep their normal mouse input.
	add_child(turn_area)
	turn_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	turn_area.set_anchor(SIDE_LEFT, SHADE_END, true)
	turn_area.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_option(Pause.MODE_NAMES[MODE.ARENA], _show_solo)
	_option("Co-op", _show_coop)
	_option("Practice", func() -> void: practice_selected.emit(MODE.FREE))
	_option("Settings", func() -> void: settings_requested.emit())
	_option("Quit", func() -> void: quit_requested.emit())
	_version.text = "v" + str(ProjectSettings.get_setting("application/config/version"))
	_version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_version.add_theme_font_override("font", BODY)
	_version.add_theme_color_override("font_color", Color(PAPER, .7))
	add_child(_version)
	_update.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_update.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_hover_pressed_color", "font_pressed_color"]:
		_update.add_theme_color_override(state, PAPER if state == "font_color" else Kit.GOLD)
	# Clear the highlight on the list while this has the focus.
	_update.focus_entered.connect(func() -> void: _selected = null)
	_update.pressed.connect(func() -> void:
		chosen.emit()
		update_requested.emit())
	_update.hide()
	add_child(_update)
	_build_solo()
	add_child(coop_page)
	coop_page.hide()
	coop_page.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	coop_page.back.connect(show_main)
	resized.connect(_layout)
	_layout()

static func developer_tools() -> bool:
	return Pause.developer_tools()

# A newer release is ready. It takes a restart, or a visit to the download page.
func offer_update(version: String, restart: bool) -> void:
	_update.text = ("RESTART TO UPDATE    " if restart else "DOWNLOAD UPDATE    ") + version
	_update.visible = not choosing_run
	_layout()

# Shade the menu side and let the shot open up toward the doorway.
func _build_shade() -> void:
	var across := Gradient.new()
	across.offsets = PackedFloat32Array([0.0, .30, .46, SHADE_END])
	across.colors = PackedColorArray([Color(SHADE, .88), Color(SHADE, .70), Color(SHADE, .24), Color(SHADE, 0.0)])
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

func _option(caption: String, action: Callable) -> void:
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
	_main.append(button)

func _select(button: Button) -> void:
	if _selected == button:
		return
	# The first selection on a page is placed, not chosen by the player.
	if _age > .1:
		moved.emit()
	_selected = button

func show_main(focus_settings := false) -> void:
	var from_solo := _solo.visible
	var from_coop := coop_page.visible
	_open(true)
	var index := 0 if preferred_mode == MODE.ARENA else 2
	if focus_settings:
		index = 3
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
	_solo.add_child(starting_class)
	starting_class.picked.connect(func(_id: String) -> void: moved.emit())
	_solo_field("Starting weapon", starting_weapon)
	# A long name in the list must not widen the button.
	for picker: OptionButton in [difficulty, starting_weapon]:
		picker.fit_to_longest_item = false
	seed_code.placeholder_text = "Random"
	seed_code.max_length = 9
	seed_code.text_changed.connect(func(_text: String) -> void: _note())
	_solo_field("Seed", seed_code)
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
	_aids.add_theme_color_override("font_color", PAPER)
	_aids.hide()
	_solo.add_child(_aids)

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
		_aids.text = "Random seed. This tier is not cleared yet, so no records or unlocks." if dev_tier else "That is not a full seed, so the run will use a random one."
	elif dev_tier:
		_aids.text = "This tier is not cleared yet. No records or unlocks for this run."
	elif typed:
		_aids.text = "Chosen seed. No personal record for this run."
	else:
		_aids.text = "Practice aids on. No personal record for this run."
	_aids.visible = typed or _aided or dev_tier

func _show_solo() -> void:
	_open()
	_start.grab_focus()

func _open(main := false) -> void:
	_age = 0.0
	_mark = Rect2()
	_selected = null
	for button in _main:
		button.visible = main
	_solo.visible = not main
	coop_page.hide()
	_update.visible = _update.text != "" and not choosing_run
	show()
	_layout()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _layout() -> void:
	_unit = maxf(.6, minf(size.x / 1440.0, size.y / 810.0))
	_left = roundf(size.x * .075)
	_solo.offset_left = _left
	_solo.offset_top = -_px(46 + LIFT)
	_solo.add_theme_constant_override("separation", _px(16))
	for row in _solo.get_children():
		if row is HBoxContainer:
			row.add_theme_constant_override("separation", _px(16))
	coop_page.offset_left = _left
	coop_page.offset_top = -_px(46 + LIFT)
	coop_page.layout(_px)
	starting_class.layout(_px)
	for picker: Control in [difficulty, starting_weapon, seed_code]:
		picker.custom_minimum_size = Vector2(_px(310), _px(50))
	_start.custom_minimum_size.y = _px(54)
	_solo.size = Vector2(_px(530), 0)
	_label.spacing_glyph = _px(TRACKING)
	theme.default_font_size = _px(TEXT_SIZE)
	_version.add_theme_font_size_override("font_size", maxi(14, _px(19)))
	_version.size = _version.get_minimum_size()
	_version.position = (size - _version.size - Vector2(30, 22) * _unit).round()
	# Just above the version.
	_update.add_theme_font_size_override("font_size", maxi(16, _px(23)))
	_update.size = Vector2(_update.get_minimum_size().x, _px(48))
	_update.position = (size - _update.size - Vector2(30, 52) * _unit).round()
	for button in _main:
		button.focus_neighbor_right = button.get_path_to(_update) if _update.text != "" else NodePath()
	if _logo_scale != _unit * LOGO_SCALE:
		_logo_scale = _unit * LOGO_SCALE
		_logo = Wordmark.texture(_logo_scale)
	for i in _main.size():
		_main[i].size = Vector2(420, ROW) * _unit
		_main[i].position = _rest(i)
	queue_redraw()

func _rest(index: int) -> Vector2:
	return Vector2(_left, size.y * .5 + (-46 + index * ROW) * _unit).round()

func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_age += dt
	if choosing_run:
		if _age - dt < .4:
			queue_redraw()
		return
	for i in _main.size():
		# Rows arrive one after another from the left.
		var enter := 1.0 - pow(1.0 - clampf((_age - .05 * i) / .32, 0.0, 1.0), 3.0)
		_main[i].modulate.a = enter
		_main[i].position = _rest(i) - Vector2(26 * _unit * (1.0 - enter), 0)
		var on := _main[i] == _selected
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			_main[i].add_theme_color_override(state, BLACK if on else Color(PAPER, .82))
	if _selected:
		# The spacing after the last letter is not part of the word.
		var width := _label.get_string_size(_selected.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(TEXT_SIZE)).x - _label.spacing_glyph
		var inset := _px(INSET)
		var goal := Rect2(_selected.position + Vector2(-inset, _px(5)), Vector2(width + inset * 2, _px(ROW - 10)))
		# Slide between rows. A new page starts in place.
		var follow := 1.0 if _mark.size.x == 0.0 else 1.0 - exp(-dt * 26.0)
		_mark = Rect2(_mark.position.lerp(goal.position, follow), _mark.size.lerp(goal.size, follow))
	queue_redraw()

func _draw() -> void:
	draw_texture_rect(_shade, Rect2(Vector2.ZERO, size), false)
	draw_texture_rect(_floor, Rect2(0, size.y * .72, size.x, size.y * .28), false)
	var arrive := smoothstep(0.0, .4, _age)
	var middle := size.y * .5
	var baseline := middle - (90.0 + (LIFT if choosing_run else 0.0)) * _unit
	if choosing_run:
		_words(Vector2(_left, baseline), "Solo" if _solo.visible else "Co-op", 96, Color(PAPER, arrive))
	else:
		draw_texture(_logo, Vector2(_left, baseline - Wordmark.BASELINE * _logo_scale).round(), Color(1, 1, 1, arrive))
	if _selected and _mark.size.x > 0.0:
		draw_rect(Rect2(_mark.position.round(), _mark.size.round()), Color(PAPER, _selected.modulate.a))
		if _selected == _main[0] and record != "":
			_words(Vector2(_left, middle + (242 + ROW) * _unit), record, 20, Color(Kit.GOLD, arrive), BODY)

func _words(at: Vector2, text: String, points: float, color: Color, font: Font = HEADING) -> void:
	draw_string(font, at.round(), text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, _px(points), color)
