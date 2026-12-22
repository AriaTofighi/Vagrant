extends Control

# The front end. It draws over the live title shot and uses the same typeface,
# colors and leaning shapes as the HUD.
const Kit = preload("res://art/kit.gd")
const Pause = preload("res://ui/pause.gd")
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
signal quit_requested
signal moved
signal chosen

var choosing_mode := false
var preferred_mode := 0
# Best Wave Arena result, shown while that row is selected.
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

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font = HEADING
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		theme.set_stylebox(state, "Button", StyleBoxEmpty.new())
	_build_shade()
	_option(_main, "Wave Arena", "", func() -> void: practice_selected.emit(MODE.ARENA))
	_option(_main, "Practice", "", _show_practice)
	_option(_main, "Settings", "", func() -> void: settings_requested.emit())
	_option(_main, "Quit", "", func() -> void: quit_requested.emit())
	for mode: int in [MODE.FREE, MODE.TRAVERSAL]:
		_option(_modes, Pause.MODE_NAMES[mode], MODE_DETAILS[mode], func() -> void: practice_selected.emit(mode))
	_option(_modes, "Back", "", show_main)
	resized.connect(_layout)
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
	var from_modes := choosing_mode
	choosing_mode = false
	_open(_main)
	var index := 0 if preferred_mode == MODE.ARENA else 1
	if focus_settings:
		index = 2
	elif from_modes:
		index = 1
	_main[index].grab_focus()

func _show_practice() -> void:
	choosing_mode = true
	_open(_modes)
	_modes[preferred_mode if preferred_mode != MODE.ARENA else 0].grab_focus()

func _open(group: Array[Button]) -> void:
	_age = 0.0
	_mark = Rect2()
	_selected = null
	for button in _main + _modes:
		button.visible = group.has(button)
	show()
	_layout()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _layout() -> void:
	_unit = maxf(.6, minf(size.x / 1440.0, size.y / 810.0))
	_left = roundf(size.x * .075)
	theme.default_font_size = _px(TEXT_SIZE)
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
		_words(Vector2(_left, baseline), "Practice", 96, Color(Kit.WHITE, arrive))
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
	var at := Vector2(_left, size.y * .5 + 242 * _unit)
	if _details[_selected] != "":
		_words(at, _details[_selected], 22, Color(Kit.WHITE, alpha), BODY, false)
	elif _selected == _main[0] and record != "":
		_words(at, record, 20, Color(Kit.GOLD, alpha))

func _words(at: Vector2, text: String, points: float, color: Color, font: Font = HEADING, caps := true) -> void:
	var shown := text.to_upper() if caps else text
	draw_string(font, at.round(), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(points), color)
