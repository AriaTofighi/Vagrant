extends Control

const Kit = preload("res://art/kit.gd")
const Pause = preload("res://ui/pause.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const TEXT = preload("res://art/fonts/ChakraPetch-SemiBold.ttf")
const DESCRIPTIONS := [
	"Explore the arena and set up your own drills.",
	"Race through ten gates to beat your best time.",
	"Survive ten waves, build up your kit and face The Constable.",
]

signal practice_selected(mode: int)
signal settings_requested

var choosing_mode := false
var preferred_mode := 0
var _choices: Array[Button] = []
var _modes: Array[Button] = []
var _practice: Button
var _settings: Button
var _detail := Label.new()
var _highlight := StyleBoxFlat.new()
var _unit := 1.0
var _left := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font = DISPLAY
	theme.set_type_variation("SelectedChoice", "Button")
	_highlight.bg_color = Kit.GOLD
	_highlight.skew = Vector2(-.14, 0)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		theme.set_stylebox(state, "Button", StyleBoxEmpty.new())
		theme.set_stylebox(state, "SelectedChoice", _highlight)
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("disabled", "Button", StyleBoxEmpty.new())
	theme.set_color("font_disabled_color", "Button", Color("96a6b9"))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		theme.set_color(state, "Button", Kit.WHITE)
		theme.set_color(state, "SelectedChoice", Kit.INK)
	for caption in ["Solo", "Multiplayer"]:
		var unavailable := _button(caption)
		unavailable.disabled = true
		unavailable.focus_mode = Control.FOCUS_NONE
		unavailable.tooltip_text = caption + " is not available yet."
		_choices.append(unavailable)
	_practice = _button("Practice")
	_practice.pressed.connect(_show_practice)
	_settings = _button("Settings")
	_settings.pressed.connect(func() -> void: settings_requested.emit())
	_choices.append_array([_practice, _settings])
	for index in Pause.MODE_NAMES.size():
		var mode := _button(Pause.MODE_NAMES[index])
		mode.pressed.connect(func() -> void: practice_selected.emit(index))
		mode.focus_entered.connect(_describe.bind(index))
		_modes.append(mode)
	var back := _button("Back")
	back.pressed.connect(show_main)
	back.focus_entered.connect(_detail.hide)
	_modes.append(back)
	_detail.add_theme_font_override("font", TEXT)
	_detail.add_theme_color_override("font_color", Kit.WHITE)
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_detail)
	resized.connect(_layout)
	_layout()

func _button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# A page change can put a different choice under a stationary cursor.
	# Only actual pointer motion should override keyboard or saved focus.
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion and event.relative != Vector2.ZERO and not button.disabled:
			button.grab_focus()
	)
	button.focus_entered.connect(func() -> void: button.theme_type_variation = "SelectedChoice")
	button.focus_exited.connect(func() -> void: button.theme_type_variation = "")
	add_child(button)
	return button

func show_main(focus_settings := false) -> void:
	choosing_mode = false
	_detail.hide()
	for button in _modes:
		button.hide()
	for button in _choices:
		button.show()
	show()
	if focus_settings:
		_settings.grab_focus()
	else:
		_practice.grab_focus()
	queue_redraw()

func _show_practice() -> void:
	choosing_mode = true
	for button in _choices:
		button.hide()
	for button in _modes:
		button.show()
	_modes[preferred_mode].grab_focus()
	queue_redraw()

func _describe(index: int) -> void:
	_detail.text = DESCRIPTIONS[index]
	_detail.show()

func _layout() -> void:
	_unit = minf(size.x / 1440.0, size.y / 810.0)
	_left = roundf(size.x * .085)
	var top := size.y * .5 - 72 * _unit
	_highlight.expand_margin_left = 22 * _unit
	theme.default_font_size = maxi(1, roundi(34 * _unit))
	for group in [_choices, _modes]:
		for i in group.size():
			var button: Button = group[i]
			button.position = Vector2(_left, top + i * 75 * _unit).round()
			button.size = Vector2(404, 62) * _unit
	_detail.position = Vector2(_left, top + (75 * _modes.size() + 20) * _unit).round()
	_detail.add_theme_font_size_override("font_size", maxi(15, roundi(21 * _unit)))
	queue_redraw()

func _draw() -> void:
	# Leave the far side of the launch deck in full color.
	var ink := Color("0c1626f5")
	var edge := Color(ink, 0.0)
	var start := size.x * .36
	var end := size.x * .67
	draw_rect(Rect2(0, 0, start, size.y), ink)
	draw_polygon(PackedVector2Array([Vector2(start, 0), Vector2(end, 0),
		Vector2(end, size.y), Vector2(start, size.y)]), PackedColorArray([ink, edge, edge, ink]))
	var origin := Vector2(_left, size.y * .5 - 143 * _unit)
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT, Vector2(-.14, 1), origin))
	draw_string(DISPLAY, Vector2.ZERO, "PRACTICE" if choosing_mode else "VAGRANT",
		HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(112 * _unit), Kit.WHITE)
