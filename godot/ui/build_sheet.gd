extends ColorRect

# Everything the run has picked up and what each piece does now. It shows while
# the Build key is held, and the fight waits when playing alone.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const MUTED := Color("bdc3cc")

var _unit := 1.0
var _build: Build

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.93)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(func() -> void:
		if visible:
			_fill())
	hide()

func present(build: Build) -> void:
	_build = build
	show()
	_fill()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _fill() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if not _build:
		return
	var pieces: Array = _build.upgrades + _build.salvage.keys()
	var columns := 2 if pieces.size() <= 12 else 3
	_unit = maxf(0.7, minf(size.x / 1440.0, size.y / 810.0))
	# A long build gets tighter rows, so all of it stays on the screen.
	var rows := ceili(float(pieces.size()) / columns)
	var tall := minf(84.0, 640.0 / maxi(1, rows))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", _px(16))
	center.add_child(column)
	_text(column, "YOUR BUILD", HEADING, 40, Kit.WHITE)
	if pieces.is_empty():
		_text(column, "Nothing yet.", BODY, 22, MUTED)
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", _px(34))
	grid.add_theme_constant_override("v_separation", 0)
	column.add_child(grid)
	var wide := 560.0 if columns == 2 else 410.0
	for id: String in pieces:
		var line := HBoxContainer.new()
		line.custom_minimum_size = Vector2(_px(wide), _px(tall))
		line.add_theme_constant_override("separation", _px(14))
		grid.add_child(line)
		var symbol := Symbol.new(id, false, _build.level(id))
		symbol.custom_minimum_size = Vector2.ONE * _px(minf(54.0, tall - 8.0))
		symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(symbol)
		var words := VBoxContainer.new()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", 0)
		line.add_child(words)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", _px(10))
		words.add_child(top)
		_text(top, Build.title(id).to_upper(), HEADING, 20, Kit.WHITE)
		var amount := _build.level(id) if Build.UPGRADES.has(id) else _build.count(id)
		var most := Build.top_level(id) if Build.UPGRADES.has(id) else 0
		if most > 1:
			_text(top, "%d / %d" % [amount, most], BODY, 16, Kit.GOLD if amount == most else MUTED)
		elif amount > 1:
			_text(top, "×%d" % amount, BODY, 16, MUTED)
		var detail := _text(words, Build.detail(id, amount), BODY, 16 if columns == 2 else 14.5, Color("d5dbe5"))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _text(parent: Control, words: String, font: Font, points: float, tint: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", maxi(12, _px(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label
