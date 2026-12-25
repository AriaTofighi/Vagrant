extends ColorRect

# Everything about the build now: who you are, what the numbers add up to, the
# evolutions and every upgrade by family. It shows while the Build key is held, and the
# fight waits when playing alone.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const MUTED := Color("bdc3cc")
const TEXT := Color("d5dbe5")
const FAMILY_NAMES := {"Weapon": "Weapon", "Exploit": "Exploit", "Movement": "Movement", "Stat": "Stats"}
# Height of a family's name, in points.
const HEAD := 28.0
# Always listed. The rest appear once the build changes them.
const ALWAYS: Array[String] = ["weapon_damage", "fire_rate", "exploit_damage", "health", "speed"]

var _unit := 1.0
var _run

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.93)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(func() -> void:
		if visible:
			_fill())
	hide()

func present(run) -> void:
	_run = run
	show()
	_fill()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _fill() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if not _run:
		return
	_unit = maxf(0.7, minf(size.x / 1440.0, size.y / 810.0))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var page := HBoxContainer.new()
	page.add_theme_constant_override("separation", _px(44))
	center.add_child(page)
	_fill_person(_stack(page, 270))
	_fill_pieces(_stack(page, 0))

func _stack(parent: Control, wide: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = _px(wide)
	column.add_theme_constant_override("separation", _px(6))
	parent.add_child(column)
	return column

# Class, gun and level, then the computed values.
func _fill_person(column: VBoxContainer) -> void:
	var build: Build = _run.build
	_text(column, Build.Classes.CLASSES[build.class_id].name.to_upper(), HEADING, 40, Kit.WHITE)
	_text(column, "%s  ·  Level %d" % [Weapon.NAMES[build.gun], _run.experience.level], BODY, 20, MUTED)
	_space(column, 10)
	for slot: String in ["Exploit", "Movement", "Passive"]:
		var part := build.part(slot)
		_text(column, Build.Classes.title(part).to_upper(), HEADING, 17, Symbol.tint(slot))
		var words := _text(column, Build.Classes.detail(part), BODY, 14.5, TEXT)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_space(column, 10)
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("h_separation", _px(20))
	table.add_theme_constant_override("v_separation", _px(1))
	column.add_child(table)
	for stat: String in Build.Stats.TABLE:
		var entry: Array = Build.Stats.TABLE[stat]
		var now: float = _run.value(stat)
		var changed := not is_equal_approx(now, entry[1])
		if not changed and not ALWAYS.has(stat):
			continue
		_text(table, entry[0], BODY, 15, MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(table, Build.Stats.show(stat, now), BODY, 15, Kit.GOLD if changed else Kit.WHITE).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _fill_pieces(column: VBoxContainer) -> void:
	var build: Build = _run.build
	var evolved: Array = Build.Evolutions.SLOTS.filter(func(slot: String) -> bool: return build.tier(slot) > 0)
	var pieces: Array = build.upgrades
	var columns := 2 if pieces.size() <= 12 else 3
	var wide := 440.0 if columns == 2 else 326.0
	var stacks := _split(pieces, columns)
	# A long build gets tighter rows, so all of it stays on the screen.
	var room := 690.0 - 96.0 * ceili(evolved.size() / 2.0)
	var tall := 84.0
	for stack: Array in stacks:
		var heads := stack.filter(func(entry: String) -> bool: return Build.FAMILIES.has(entry)).size()
		tall = minf(tall, (room - heads * HEAD) / maxi(1, stack.size() - heads))
	if not evolved.is_empty():
		_text(column, "EVOLUTIONS", HEADING, 17, MUTED)
		var top := _grid(column, 2)
		for slot: String in evolved:
			var path := build.path(slot)
			var words := _line(top, path, 0, columns * wide / 2.0, 88)
			for tier in range(1, build.tier(slot) + 1):
				var entry := _text(words, "%s: %s" % [Build.Evolutions.title(path, tier), Build.Evolutions.detail(path, tier)], BODY, 13.5, TEXT)
				entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if pieces.is_empty():
		_text(column, "UPGRADES", HEADING, 17, MUTED)
		_text(column, "Nothing yet.", BODY, 20, MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(26))
	column.add_child(row)
	for stack: Array in stacks:
		var list := _stack(row, wide)
		list.add_theme_constant_override("separation", 0)
		for id: String in stack:
			if Build.FAMILIES.has(id):
				var head := _text(list, FAMILY_NAMES[id].to_upper(), HEADING, 17, Symbol.tint(id))
				head.custom_minimum_size.y = _px(HEAD)
				head.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
				continue
			_piece(list, id, wide, tall, columns)

# Upgrades by family, under the family's name, in columns of about the same
# length. A family that runs on into the next column is named again there.
func _split(pieces: Array, columns: int) -> Array:
	var stacks := []
	var per := ceili(pieces.size() / float(columns))
	var count := per
	var last := ""
	for family in Build.FAMILIES:
		for id: String in pieces:
			if Build.family(id) != family:
				continue
			if count == per:
				stacks.append([])
				count = 0
				last = ""
			if last != family:
				stacks.back().append(family)
				last = family
			stacks.back().append(id)
			count += 1
	return stacks

func _piece(list: Control, id: String, wide: float, tall: float, columns: int) -> void:
	var build: Build = _run.build
	var level := build.level(id)
	var most := Build.top_level(id)
	var words := _line(list, id, level, wide, tall)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", _px(10))
	words.add_child(top)
	_text(top, Build.title(id).to_upper(), HEADING, 18, Kit.WHITE)
	if most > 1:
		_text(top, "%d / %d" % [level, most], BODY, 15, Kit.GOLD if level == most else MUTED)
	var detail := _text(words, Build.detail(id, level), BODY, 15 if columns == 2 else 13.5, TEXT)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A full build in the smallest window has room for one line each.
	if _px(tall) < 32:
		detail.max_lines_visible = 1
		detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _grid(parent: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", _px(26))
	grid.add_theme_constant_override("v_separation", 0)
	parent.add_child(grid)
	return grid

# A picture with words beside it. Returns where the words go.
func _line(grid: Control, id: String, level: int, wide: float, tall: float) -> VBoxContainer:
	var line := HBoxContainer.new()
	line.custom_minimum_size = Vector2(_px(wide), _px(tall))
	line.add_theme_constant_override("separation", _px(12))
	grid.add_child(line)
	var symbol := Symbol.new(id, false, level)
	symbol.custom_minimum_size = Vector2.ONE * _px(clampf(tall - 8.0, 20.0, 50.0))
	symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(symbol)
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	line.add_child(words)
	return words

func _space(parent: Control, points: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = _px(points)
	parent.add_child(gap)

func _text(parent: Control, words: String, font: Font, points: float, tint: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", maxi(12, _px(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label
