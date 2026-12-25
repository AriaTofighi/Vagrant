extends ColorRect

# The build at a glance: pictures and levels, and hardly a word until you point
# at something. It shows while the Build key is held, and the fight waits when
# playing alone. In co-op every player gets a row.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const Picture = preload("res://ui/upgrade_picture.gd")
const Tiles = preload("res://ui/upgrade_tiles.gd")
const Outlines = preload("res://ui/gun_outlines.gd")
const Face = preload("res://ui/card_face.gd")
const RunScreen = preload("res://ui/run_screen.gd")
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const MUTED := Color("bdc3cc")
const PANEL := Color("141b27")
const FAMILY_NAMES := {"Weapon": "Weapon", "Exploit": "Exploit", "Movement": "Movement", "Stat": "Stats"}
# Always listed. The rest appear once the build changes them.
const ALWAYS: Array[String] = ["weapon_damage", "fire_rate", "exploit_damage", "health", "speed"]
# In points, for a 1440 x 810 screen.
const PAGE := 1320.0
const PERSON := 300.0
const NAME := 150.0
const GAP := 8.0
const CARD := 330.0

# Something to point at. It draws itself, and the card beside it does the talking.
class Spot extends Control:
	var key := ""
	var build: Build
	var what := ""
	var unit := 1.0
	var atlas: Tiles
	var lit := false:
		set(value):
			lit = value
			queue_redraw()

	func px(points: float) -> float:
		return maxf(1.0, roundf(points * unit))

	func ring() -> void:
		if lit:
			var edge := px(3)
			draw_rect(Rect2(Vector2.ONE * edge * 0.5, size - Vector2.ONE * edge), Kit.WHITE, false, edge)

# An upgrade: its model on its family's color, and a mark for each level.
class Tile extends Spot:
	func _draw() -> void:
		draw_texture_rect_region(atlas.get_texture(), Rect2(Vector2.ZERO, size), atlas.area(what))
		var most := Build.top_level(what)
		if most > 1:
			var tall := px(maxf(5.0, size.y / unit * 0.1))
			var gap := px(2)
			var wide := floorf((size.x - gap * (most + 1)) / most)
			draw_rect(Rect2(0, size.y - tall - gap * 2, size.x, tall + gap * 2), Color("0a0e16"))
			var full := build.top(what)
			for i in most:
				draw_rect(Rect2(gap + i * (wide + gap), size.y - tall - gap, wide, tall),
					(Kit.GOLD if full else Kit.WHITE) if i < build.level(what) else Color("465468"))
		ring()

# A weapon, Exploit, dash or passive, with a diamond for each evolution.
class Core extends Spot:
	func _draw() -> void:
		var radius := floorf(minf(size.x, size.y - px(14)) * 0.5)
		var middle := Vector2(size.x * 0.5, radius).round()
		var tint := Symbol.tint(what)
		Symbol.draw_owned(self, build.path(what), 0, middle, radius)
		for i in Build.Evolutions.TIERS:
			var at := Vector2(middle.x + (i - 1) * px(12), size.y - px(6))
			var r := px(5)
			var gem := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
			draw_colored_polygon(gem, tint if i < build.tier(what) else Color("3d4d68"))
		if lit:
			Symbol.outline(self, Symbol.hexagon(middle, radius - px(1)), Kit.WHITE, px(3))

# The gun's silhouette. Pointing at it lists the numbers.
class Gun extends Spot:
	func _draw() -> void:
		var fit := minf(size.x / Outlines.SIZE.x, size.y / Outlines.SIZE.y)
		var place := Transform2D(0.0, Vector2.ONE * fit, 0.0, Vector2(0, roundf((size.y - Outlines.SIZE.y * fit) * 0.5)))
		var ink := Kit.WHITE if lit else Color("dfe5ee")
		if build.gun == Weapon.Kind.SHOTGUN:
			draw_polyline(place * Outlines.lever, ink, 3.0 * fit, true)
		draw_colored_polygon(place * Outlines.of(build.gun), ink)
		if lit:
			draw_rect(Rect2(0, size.y - px(3), size.x, px(3)), Kit.WHITE)

var _unit := 1.0
var _run
var _atlas := Tiles.new()
var _spots: Array[Spot] = []
var _card: PanelContainer
# What the card is about. It stays through a refill.
var _pointed := ""
var _seen := 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.95)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_atlas)
	resized.connect(func() -> void:
		if visible:
			_fill())
	hide()

func present(run) -> void:
	_run = run
	_pointed = ""
	show()
	_fill()

# Everyone's build, this player's first: [number, build]. A number of 0 means
# nobody else is playing.
func _everyone() -> Array:
	var coop = _run.game.coop if "game" in _run and _run.game else null
	if not coop or not coop.active or coop.slots.size() < 2:
		return [[0, _run.build]]
	var all := [[coop.my_number(), _run.build]]
	for id: int in coop.slots:
		if coop.friends.has(id):
			all.append([coop.number_of(id), coop.build_of(id)])
	return all

func _state(everyone: Array) -> int:
	return everyone.map(func(each: Array) -> Array: return [each[0], each[1].pack()]).hash()

func _process(_dt: float) -> void:
	if not visible or not _run:
		return
	# A friend can take an upgrade while this is open.
	if _state(_everyone()) != _seen:
		_fill()
	_settle()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _fill() -> void:
	# First, so that icons on their way out no longer count as pointed at.
	_spots.clear()
	for child in get_children():
		if child != _atlas:
			remove_child(child)
			child.queue_free()
	_card = null
	if not _run:
		return
	_unit = maxf(0.6, minf(size.x / 1440.0, size.y / 810.0))
	var everyone := _everyone()
	_seen = _state(everyone)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var page := VBoxContainer.new()
	page.custom_minimum_size.x = _px(PAGE)
	page.add_theme_constant_override("separation", _px(14))
	center.add_child(page)
	if everyone.size() == 1:
		_fill_alone(page, everyone[0][1])
	else:
		_fill_group(page, everyone)
	var pad: bool = _run.game.controls.pad if "game" in _run and _run.game else false
	var hint := _text(page, "D-pad: show details" if pad else "Point at anything for details", BODY, 16, MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _pointed != "":
		var again := _pointed
		_pointed = ""
		for spot in _spots:
			if spot.key == again:
				_point(spot)

# --- Alone ---------------------------------------------------------------

func _fill_alone(page: Control, build: Build) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(40))
	page.add_child(row)
	var person := _stack(row, PERSON, 14)
	_text(person, Build.Classes.CLASSES[build.class_id].name.to_upper(), HEADING, 44, Kit.WHITE)
	_gun(person, 0, build, Vector2(250, 77))
	_text(person, "%s  ·  Level %d" % [Weapon.NAMES[build.gun], _run.experience.level], BODY, 20, MUTED)
	for slot in Build.Evolutions.SLOTS:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", _px(16))
		person.add_child(line)
		_core(line, 0, build, slot, 62)
		var title := _text(line, _owner(build, slot).to_upper(), HEADING, 21, Kit.WHITE)
		title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.custom_minimum_size.y = _px(62)
	var families := _stack(row, PAGE - PERSON - 40, 12)
	families.alignment = BoxContainer.ALIGNMENT_CENTER
	var groups := _groups(build)
	if groups.is_empty():
		_text(families, "No upgrades yet", BODY, 24, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return
	var wide := PAGE - PERSON - 40 - NAME - 32
	var side := 92.0
	while side > 34.0 and _tall(groups, wide, side) > 640.0:
		side -= 2.0
	for family: String in groups:
		var band := _panel(families, Picture.FIELDS[family])
		var inside := HBoxContainer.new()
		band.add_child(inside)
		var title := _text(inside, FAMILY_NAMES[family].to_upper(), HEADING, 22, Symbol.tint(family))
		title.custom_minimum_size.x = _px(NAME)
		_tiles(inside, 0, build, groups[family], wide, side)

func _tall(groups: Dictionary, wide: float, side: float) -> float:
	var total := 0.0
	for family: String in groups:
		total += ceili(groups[family].size() / float(_across(wide, side))) * (side + GAP) + 32.0
	return total

static func _across(wide: float, side: float) -> int:
	return maxi(1, floori((wide + GAP) / (side + GAP)))

# Upgrades by family, in the order of the families.
static func _groups(build: Build) -> Dictionary:
	var groups := {}
	for family in Build.FAMILIES:
		var some := build.upgrades.filter(func(id: String) -> bool: return Build.family(id) == family)
		if not some.is_empty():
			groups[family] = some
	return groups

# --- Co-op ---------------------------------------------------------------

func _fill_group(page: Control, everyone: Array) -> void:
	# The families are named once, for everybody.
	var legend := HBoxContainer.new()
	legend.alignment = BoxContainer.ALIGNMENT_END
	legend.add_theme_constant_override("separation", _px(10))
	page.add_child(legend)
	var level := _text(legend, "LEVEL %d" % _run.experience.level, HEADING, 26, Kit.WHITE)
	level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for family in Build.FAMILIES:
		var swatch := ColorRect.new()
		swatch.color = Picture.FIELDS[family]
		swatch.custom_minimum_size = Vector2.ONE * _px(16)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		legend.add_child(swatch)
		_text(legend, FAMILY_NAMES[family] + "   ", BODY, 17, MUTED)
	var tall := minf(190.0, 640.0 / everyone.size() - 14.0)
	var wide := PAGE - 230 - 290 - 40 - 36
	# The same size for everyone, so a longer row means a bigger build.
	var most: int = everyone.map(func(each: Array) -> int: return each[1].upgrades.size()).max()
	var side := 72.0
	while side > 26.0 and ceili(most / float(_across(wide, side))) * (side + GAP) > tall - 24.0:
		side -= 1.0
	for each: Array in everyone:
		var number: int = each[0]
		var build: Build = each[1]
		var mine: bool = build == _run.build
		var tint: Color = _run.game.coop.TINTS[number - 1]
		var band := _panel(page, tint)
		band.custom_minimum_size.y = _px(tall)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", _px(20))
		band.add_child(row)
		var person := _stack(row, 230, 4)
		person.alignment = BoxContainer.ALIGNMENT_CENTER
		_text(person, "YOU" if mine else "PLAYER %d" % number, HEADING, 26, tint)
		_gun(person, number, build, Vector2(150, 46))
		_text(person, "%s  ·  %s" % [Build.Classes.CLASSES[build.class_id].name, Weapon.NAMES[build.gun]], BODY, 16, MUTED)
		var cores := HBoxContainer.new()
		cores.custom_minimum_size.x = _px(290)
		cores.add_theme_constant_override("separation", _px(12))
		row.add_child(cores)
		for slot in Build.Evolutions.SLOTS:
			_core(cores, number, build, slot, 60)
		var ids := []
		for some: Array in _groups(build).values():
			ids.append_array(some)
		if ids.is_empty():
			_text(row, "No upgrades yet", BODY, 18, MUTED).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		else:
			_tiles(row, number, build, ids, wide, side)

# --- Pieces --------------------------------------------------------------

func _stack(parent: Control, wide: float, gap: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = _px(wide)
	column.add_theme_constant_override("separation", _px(gap))
	parent.add_child(column)
	return column

func _panel(parent: Control, edge: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.border_color = edge
	style.border_width_left = _px(5)
	style.set_content_margin_all(_px(10))
	style.content_margin_left = _px(20)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel

func _tiles(parent: Control, number: int, build: Build, ids: Array, wide: float, side: float) -> void:
	_atlas.prepare(ids, _px(side))
	var grid := GridContainer.new()
	grid.columns = _across(wide, side)
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", _px(GAP))
	grid.add_theme_constant_override("v_separation", _px(GAP))
	parent.add_child(grid)
	for id: String in ids:
		_spot(grid, Tile.new(), number, build, id, Vector2.ONE * side)

func _core(parent: Control, number: int, build: Build, slot: String, side: float) -> void:
	_spot(parent, Core.new(), number, build, slot, Vector2(side, side + 16))

func _gun(parent: Control, number: int, build: Build, area: Vector2) -> void:
	_spot(parent, Gun.new(), number, build, "gun", area).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func _spot(parent: Control, spot: Spot, number: int, build: Build, what: String, area: Vector2) -> Spot:
	spot.key = "%d:%s" % [number, what]
	spot.build = build
	spot.what = what
	spot.unit = _unit
	spot.atlas = _atlas
	spot.custom_minimum_size = Vector2(_px(area.x), _px(area.y))
	spot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	spot.mouse_entered.connect(_point.bind(spot))
	spot.mouse_exited.connect(func() -> void:
		if _pointed == spot.key and _spots.has(spot):
			_point(null))
	parent.add_child(spot)
	_spots.append(spot)
	return spot

func _owner(build: Build, slot: String) -> String:
	return Build.Evolutions.DATA[build.path(slot)].owner

# --- Details -------------------------------------------------------------

# Move to the nearest thing that way, for a controller.
func move(way: Vector2) -> void:
	var from := _current()
	if not from:
		if not _spots.is_empty():
			_point(_spots[0])
		return
	var best: Spot
	var least := INF
	for spot in _spots:
		var offset := spot.get_global_rect().get_center() - from.get_global_rect().get_center()
		var ahead := offset.dot(way)
		var aside := absf(offset.dot(way.orthogonal()))
		if spot != from and ahead > 1.0 and ahead + aside * 2.5 < least:
			least = ahead + aside * 2.5
			best = spot
	if best:
		_point(best)

func _current() -> Spot:
	for spot in _spots:
		if spot.key == _pointed:
			return spot
	return null

func _point(spot: Spot) -> void:
	if _card:
		_card.hide()
		_card.queue_free()
		_card = null
	_pointed = spot.key if spot else ""
	for each in _spots:
		each.lit = each == spot
	if not spot:
		return
	_card = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Face.FACE
	style.border_color = Face.EDGE
	style.set_border_width_all(_px(2))
	style.set_content_margin_all(_px(2))
	_card.add_theme_stylebox_override("panel", style)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.custom_minimum_size.x = _px(CARD)
	# Its height is known once the text has wrapped.
	_card.modulate.a = 0.0
	add_child(_card)
	var column := _stack(_card, 0, 0)
	if spot is Tile:
		var picture := Picture.new(spot.what)
		picture.custom_minimum_size.y = _px(170)
		picture.lively = true
		column.add_child(picture)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, _px(16))
	column.add_child(margin)
	var words := _stack(margin, 0, 6)
	if spot is Tile:
		_tell_upgrade(words, spot)
	elif spot is Core:
		_tell_core(words, spot)
	else:
		_tell_numbers(words, spot)
	for label: Control in _card.find_children("*", "Control", true, false):
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _tell_upgrade(words: Control, spot: Spot) -> void:
	var id := spot.what
	var rarity := Build.rarity(id)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", _px(10))
	words.add_child(line)
	var gems := RunScreen.Gems.new()
	gems.count = ["Common", "Rare", "Epic", "Legendary"].find(rarity) + 1
	gems.tint = Face.WORDS
	gems.empty = Face.EMPTY
	gems.custom_minimum_size = Vector2(_px(10) * 4.6, _px(10))
	gems.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(gems)
	_text(line, rarity.to_upper(), HEADING, 16, Face.SOFT)
	_text(words, Build.title(id).to_upper(), HEADING, 26, Face.WORDS)
	_wrap(words, Build.detail(id, spot.build.level(id)), Face.SOFT)
	if Build.top_level(id) > 1:
		_text(words, "Level %d of %d" % [spot.build.level(id), Build.top_level(id)], BODY, 16, Kit.GOLD if spot.build.top(id) else Face.FAINT)

func _tell_core(words: Control, spot: Spot) -> void:
	var slot := spot.what
	var build := spot.build
	_text(words, slot.to_upper(), HEADING, 16, Symbol.tint(slot))
	_text(words, _owner(build, slot).to_upper(), HEADING, 26, Face.WORDS)
	if slot != "Weapon":
		_wrap(words, Build.Classes.detail(build.part(slot)), Face.SOFT)
	for tier in range(1, build.tier(slot) + 1):
		_text(words, Build.Evolutions.title(build.path(slot), tier).to_upper(), HEADING, 18, Symbol.tint(slot))
		_wrap(words, Build.Evolutions.detail(build.path(slot), tier), Face.SOFT)
	if build.tier(slot) == 0:
		_text(words, "No evolutions yet", BODY, 16, Face.FAINT)

# What the build adds up to. A friend's leaves out bonuses that come and go.
func _tell_numbers(words: Control, spot: Spot) -> void:
	_text(words, "TOTALS", HEADING, 26, Face.WORDS)
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("v_separation", _px(2))
	words.add_child(table)
	for stat: String in Build.Stats.TABLE:
		var entry: Array = Build.Stats.TABLE[stat]
		var now: float = _run.value(stat) if spot.build == _run.build else spot.build.stats.value(stat)
		var changed := not is_equal_approx(now, entry[1])
		if not changed and not ALWAYS.has(stat):
			continue
		_text(table, entry[0], BODY, 17, Face.SOFT).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(table, Build.Stats.show(stat, now), BODY, 17, Kit.GOLD if changed else Face.WORDS).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

# Beside what it is about, and never off the screen.
func _settle() -> void:
	var spot := _current()
	if not _card or not spot:
		return
	_card.reset_size()
	var from := spot.get_global_rect()
	var gap := _px(12)
	var at := Vector2(from.end.x + gap, from.get_center().y - _card.size.y * 0.5)
	if at.x + _card.size.x > size.x - gap:
		at.x = from.position.x - gap - _card.size.x
	at.y = clampf(at.y, gap, maxf(gap, size.y - _card.size.y - gap))
	_card.position = at.round()
	_card.modulate.a = 1.0

func _wrap(parent: Control, words: String, tint: Color) -> void:
	var label := _text(parent, words, BODY, 17, tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = _px(CARD - 36)

func _text(parent: Control, words: String, font: Font, points: float, tint: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", maxi(12, _px(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label
