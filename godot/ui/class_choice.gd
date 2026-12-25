extends VBoxContainer

# The class for the next run and the three parts that make it. The Solo and
# Co-op pages both use this. With one class it only shows it. With more, the
# name becomes a dropdown like the ones around it.
const Classes = preload("res://run/classes.gd")
const Evolutions = preload("res://run/evolutions.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const TEXT = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const SLOTS: Array[String] = ["Exploit", "Movement", "Passive"]

const PAPER := Color("eef5f7")

signal picked(id: String)

var class_id := Classes.FIRST
# The dropdown, or null while there is nothing to choose.
var picker: OptionButton
var _records: Dictionary
var _name: Label
var _row := HBoxContainer.new()
var _parts := HBoxContainer.new()
var _px := func(points: float) -> int: return roundi(points)

func _init(records := Classes.CLASSES) -> void:
	_records = records
	add_child(_row)
	var caption := Label.new()
	caption.text = "Class"
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	_row.add_child(caption)
	if _records.size() > 1:
		picker = OptionButton.new()
		picker.fit_to_longest_item = false
		for id: String in _records:
			picker.add_item(_records[id].name)
		picker.select(_records.keys().find(class_id))
		picker.item_selected.connect(func(index: int) -> void:
			choose(_records.keys()[index])
			picked.emit(class_id))
		_row.add_child(picker)
	else:
		_name = Label.new()
		_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_row.add_child(_name)
	add_child(_parts)
	choose(class_id)

func choose(id: String) -> void:
	class_id = id
	if picker:
		picker.select(_records.keys().find(id))
	else:
		_name.text = _records[id].name
	_fill()

func layout(px: Callable) -> void:
	_px = px
	add_theme_constant_override("separation", _px.call(10))
	_row.add_theme_constant_override("separation", _px.call(16))
	var value: Control = picker if picker else _name
	value.custom_minimum_size = Vector2(_px.call(310), _px.call(50))
	if _name:
		# Line the name up with the text in the dropdowns.
		var inset := StyleBoxEmpty.new()
		inset.content_margin_left = _px.call(14)
		_name.add_theme_stylebox_override("normal", inset)
	_fill()

func _fill() -> void:
	for child in _parts.get_children():
		_parts.remove_child(child)
		child.queue_free()
	_parts.add_theme_constant_override("separation", _px.call(12))
	for slot in SLOTS:
		var title := Classes.title(_records[class_id][slot.to_lower()])
		var cell := HBoxContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", _px.call(10))
		_parts.add_child(cell)
		var symbol := Symbol.new(Evolutions.path_of(title))
		symbol.custom_minimum_size = Vector2.ONE * _px.call(46)
		symbol.size_flags_vertical = SIZE_SHRINK_CENTER
		cell.add_child(symbol)
		var words := VBoxContainer.new()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_theme_constant_override("separation", 0)
		cell.add_child(words)
		_word(words, slot, 14, Symbol.tint(slot))
		_word(words, title, 19, PAPER)

func _word(parent: Control, text: String, points: float, tint: Color) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", TEXT)
	label.add_theme_font_size_override("font_size", maxi(12, _px.call(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
