extends ColorRect

# Upgrade choice and end-of-run results for Wave Arena. The fight stands still
# underneath. Pick with the mouse, the number keys, or arrows and Enter.
const Kit = preload("res://art/kit.gd")
# The HUD's typeface, so the screens read as part of the same display.
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const Build = preload("res://run/build.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const AgentSymbol = preload("res://ui/agent_symbol.gd")
const Contract = preload("res://run/contract.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const DANGER := Color("ff6f5e")
const CALM := Color("8fb4e8")
const MUTED := Color("bdc3cc")
const QUIET := Color("8794a8")
const PORTRAITS := "res://art/portraits/%s.png"
const CARD := Vector2(326, 474)
const CONTRACT := Vector2(400, 520)
# Cards rise into place one after another, and the selected one stands proud.
const DEAL_GAP := 0.07
const DEAL_TIME := 0.24
const DEAL_RISE := 28.0
const LIFT := 12.0
# Ignore input briefly so a held trigger cannot choose for the player.
const GUARD := 0.45

# One mark per level: owned, about to be gained, or still to come.
class Pips extends Control:
	var owned := 0
	var top := 1
	var tint := Color.WHITE

	func _process(_dt: float) -> void:
		if is_visible_in_tree():
			queue_redraw()

	func _draw() -> void:
		var wide := size.y * 4.4
		var gap := size.y * 1.1
		var lean := size.y * 0.5
		var left := roundf((size.x - top * wide - (top - 1) * gap) * 0.5)
		for i in top:
			var x := left + i * (wide + gap)
			var ink := Color("2b3a53")
			if i < owned:
				ink = tint
			elif i == owned:
				ink = Color(Kit.GOLD, 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.006))
			draw_colored_polygon(PackedVector2Array([Vector2(x + lean, 0), Vector2(x + wide + lean, 0), Vector2(x + wide, size.y), Vector2(x, size.y)]), ink)

# The face of a card: two cut corners, a wash of the type's colour from the top
# and a rim that lights up when it is selected.
class Face extends Control:
	const CUT := 26.0
	var tint := Color.WHITE
	var rim := Color("2f405c")
	var unit := 1.0
	# From 0 to 1 as the card is picked out.
	var lit := 0.0
	var _sheen := 1.0

	func _process(dt: float) -> void:
		if not is_visible_in_tree():
			return
		_sheen = 0.0 if lit <= 0.02 else minf(1.0, _sheen + dt * 1.5)
		queue_redraw()

	func _shape(grow := 0.0) -> PackedVector2Array:
		var cut := CUT * unit
		var low := Vector2.ONE * -grow
		var high := size + Vector2.ONE * grow
		return PackedVector2Array([low + Vector2(cut, 0), Vector2(high.x, low.y), Vector2(high.x, high.y - cut),
			Vector2(high.x - cut, high.y), Vector2(low.x, high.y), low + Vector2(0, cut)])

	func _draw() -> void:
		for i in 16:
			draw_colored_polygon(_shape((16 - i) * 1.7 * unit), Color(tint, 0.017 * lit) if lit > 0.0 else Color(0, 0, 0, 0.02))
		var shape := _shape()
		var top := Color("16202f").lerp(tint, 0.17 + 0.10 * lit)
		var low := Color("0c1421").lerp(tint, 0.015 + 0.03 * lit)
		var shades := PackedColorArray()
		for point in shape:
			shades.append(top.lerp(low, clampf(point.y / size.y * 1.5, 0.0, 1.0)))
		draw_polygon(shape, shades)
		if _sheen > 0.0 and _sheen < 1.0:
			# A glint crosses the card once when it is picked out.
			var wide := 46.0 * unit
			var lean := size.y * 0.24
			var x := lerpf(-wide - lean, size.x + lean, _sheen)
			var band := PackedVector2Array([Vector2(x + lean, 0), Vector2(x + lean + wide, 0), Vector2(x + wide, size.y), Vector2(x, size.y)])
			for piece in Geometry2D.intersect_polygons(band, shape):
				draw_colored_polygon(piece, Color(1, 1, 1, 0.07 * sin(_sheen * PI)))
		var loop := shape.duplicate()
		loop.append(shape[0])
		loop.append(shape[1])
		draw_polyline(loop, rim.lerp(tint, lit), (1.5 + 1.7 * lit) * unit, true)
		# A short bar of colour along the top edge.
		var y := 1.0 * unit
		draw_line(Vector2(CUT * unit, y), Vector2(size.x * 0.52, y), tint, 4.0 * unit, false)

signal picked(index: int)
signal retry
signal replay
signal leave

var choosing := false
# In a group, until everyone else has chosen.
var _waiting := false
var _guard := 0.0
var _selected := 0
var _cards: Array[Button] = []
var _families: Array[String] = []
var _tints: Array[Color] = []
var _lifts: Array[float] = []
var _faces: Array[Face] = []
var _owned: Dictionary[String, Control] = {}
var _age := 0.0
var _rebuild: Callable
var _unit := 1.0
# Which way the left stick leans, so one push moves one card.
var _tilt := 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.80)
	theme = Theme.new()
	theme.default_font = BODY
	resized.connect(func() -> void:
		if visible and _rebuild.is_valid():
			_rebuild.call())
	hide()

func _process(dt: float) -> void:
	_guard = maxf(0.0, _guard - dt)
	if choosing and visible:
		_age += dt
		_place_cards(dt)

# Whole pixels only, so the text stays sharp while a card moves.
func _place_cards(dt: float) -> void:
	for i in _cards.size():
		var dealt := smoothstep(0.0, DEAL_TIME, _age - i * DEAL_GAP)
		_lifts[i] = move_toward(_lifts[i], 1.0 if i == _selected else 0.0, dt * 9.0)
		_cards[i].position.y = roundf(((1.0 - dealt) * DEAL_RISE - _lifts[i] * LIFT) * _unit)
		_cards[i].modulate.a = dealt
		_faces[i].lit = _lifts[i]

func close() -> void:
	choosing = false
	_waiting = false
	_rebuild = Callable()
	hide()

func is_open() -> bool:
	return _rebuild.is_valid()

func choose(offer: Array[String], build: Build) -> void:
	choosing = true
	_waiting = false
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_choice.bind(offer.duplicate(), build)
	show()
	_rebuild.call()

func wait(title: String) -> void:
	choosing = false
	_waiting = true
	_rebuild = _build_wait.bind(title)
	show()
	_rebuild.call()

func _build_wait(title: String) -> void:
	var column := _column(0)
	_centered(_text(column, title, 52, Kit.WHITE, true))
	_centered(_text(column, "Waiting for the others to choose.", 22, MUTED))

func choose_contract(contracts: Array) -> void:
	choosing = true
	_waiting = false
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_contracts.bind(contracts.duplicate())
	show()
	_rebuild.call()

func results(run) -> void:
	choosing = false
	_waiting = false
	_guard = GUARD
	_rebuild = _build_results.bind(run)
	show()
	_rebuild.call()

func key(event: InputEventKey) -> void:
	if not choosing or _guard > 0.0 or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_1, KEY_KP_1: _pick(0)
		KEY_2, KEY_KP_2: _pick(1)
		KEY_3, KEY_KP_3: _pick(2)
		KEY_LEFT, KEY_A: _select(wrapi(_selected - 1, 0, _cards.size()))
		KEY_RIGHT, KEY_D: _select(wrapi(_selected + 1, 0, _cards.size()))
		KEY_ENTER, KEY_KP_ENTER: _pick(_selected)

# Cards take the d-pad or left stick and A. Results have a button for each action.
func pad(event: InputEvent) -> void:
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_X:
		var side := int(signf(event.axis_value)) if absf(event.axis_value) > 0.6 else 0
		if side != _tilt and not (side == 0 and absf(event.axis_value) > 0.35):
			_tilt = side
			if side and choosing and _guard <= 0.0:
				_select(wrapi(_selected + side, 0, _cards.size()))
		return
	if not event is InputEventJoypadButton or not event.pressed or _guard > 0.0 or _waiting:
		return
	match event.button_index:
		JOY_BUTTON_DPAD_LEFT when choosing: _select(wrapi(_selected - 1, 0, _cards.size()))
		JOY_BUTTON_DPAD_RIGHT when choosing: _select(wrapi(_selected + 1, 0, _cards.size()))
		JOY_BUTTON_A when choosing: _pick(_selected)
		JOY_BUTTON_A: retry.emit()
		JOY_BUTTON_Y when not choosing: replay.emit()
		JOY_BUTTON_B when not choosing: leave.emit()

func _pick(index: int) -> void:
	if choosing and _guard <= 0.0 and index < _cards.size():
		picked.emit(index)

func _select(index: int) -> void:
	_selected = index
	if _families.is_empty():
		return
	# Light up what the build already has of this type.
	for id in _owned:
		_owned[id].modulate.a = 1.0 if not Build.UPGRADES.has(id) or Build.family(id) == _families[index] else 0.45

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _text(parent: Control, words: String, points: float, tint := Kit.WHITE, bold := false) -> Label:
	var label := Label.new()
	label.text = words.to_upper() if bold else words
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", HEADING if bold else BODY)
	label.add_theme_font_size_override("font_size", maxi(13, _px(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

func _column(width: float) -> VBoxContainer:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_cards.clear()
	_families.clear()
	_tints.clear()
	_lifts.clear()
	_faces.clear()
	_owned.clear()
	_unit = maxf(0.7, minf(size.x / 1440.0, size.y / 810.0))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = width * _unit
	column.add_theme_constant_override("separation", _px(10))
	center.add_child(column)
	return column

func _gap(parent: Control, points: float) -> void:
	var space := Control.new()
	space.custom_minimum_size.y = points * _unit
	parent.add_child(space)

# The cards explain themselves: symbol and colour for the type, rim for the
# rarity, marks for the level.
func _build_choice(offer: Array[String], build: Build) -> void:
	var column := _column(0)
	var row := _card_row(column)
	for i in offer.size():
		_families.append(Build.family(offer[i]))
		var card := _add_card(row, i, CARD, Symbol.tint(_families[i]))
		_fill_card(_card_body(card), i, offer[i], build.level(offer[i]))
	_gap(column, 14)
	_build_owned(column, build)
	_select(mini(_selected, _cards.size() - 1))
	_place_cards(0.0)

func _card_row(column: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", _px(26))
	column.add_child(row)
	return row

func _add_card(row: HBoxContainer, index: int, footprint: Vector2, tint: Color) -> Button:
	_tints.append(tint)
	_lifts.append(0.0)
	# The row lays out the slot. The card moves freely inside it.
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.custom_minimum_size = (footprint * _unit).round()
	row.add_child(slot)
	var card := Button.new()
	card.focus_mode = Control.FOCUS_NONE
	card.size = slot.custom_minimum_size
	for state in ["normal", "hover", "pressed"]:
		card.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	slot.add_child(card)
	var face := Face.new()
	face.tint = tint
	face.unit = _unit
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.add_child(face)
	_faces.append(face)
	card.pressed.connect(_pick.bind(index))
	card.mouse_entered.connect(_select.bind(index))
	_cards.append(card)
	return card

# Two routes into the next Space. The picture says who is there, and the gold
# line what they pay.
func _build_contracts(contracts: Array) -> void:
	var column := _column(0)
	var row := _card_row(column)
	for i in contracts.size():
		var contract: Contract = contracts[i]
		var tint := DANGER if contract.hard else CALM
		var card := _add_card(row, i, CONTRACT, tint)
		var body := _card_body(card)
		_heading(body, "Hard contract" if contract.hard else "Contract", "", tint)
		var portrait := TextureRect.new()
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.custom_minimum_size.y = _px(236)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var path := PORTRAITS % contract.agent.to_lower()
		if ResourceLoader.exists(path):
			portrait.texture = load(path)
		body.add_child(portrait)
		_centered(_text(body, Catalog.title(contract.agent), 34, Kit.WHITE, true))
		_spring(body)
		if contract.hard:
			_centered(_text(body, "Tougher, with a bigger crowd", 18, Color("d5dbe5")))
			_centered(_text(body, "+1 Rare upgrade", 22, Kit.GOLD, true))
		else:
			var pay := HBoxContainer.new()
			pay.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pay.alignment = BoxContainer.ALIGNMENT_CENTER
			pay.add_theme_constant_override("separation", _px(22))
			body.add_child(pay)
			for id in contract.salvage:
				var each := HBoxContainer.new()
				each.mouse_filter = Control.MOUSE_FILTER_IGNORE
				each.add_theme_constant_override("separation", _px(8))
				pay.add_child(each)
				var symbol := Symbol.new(id)
				symbol.custom_minimum_size = Vector2.ONE * _px(34)
				each.add_child(symbol)
				_text(each, Build.title(id), 18, Kit.GOLD)
		_key_cap(body, i)
	_select(mini(_selected, _cards.size() - 1))
	_place_cards(0.0)

func _spring(body: Control) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(space)

# The line along the top of a card.
func _heading(body: Control, left: String, right: String, tint: Color, quiet := QUIET) -> void:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(line)
	_gap_x(line, 14)
	_text(line, left, 16, tint, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if right != "":
		_text(line, right, 16, quiet, true)
		_gap_x(line, 14)

func _gap_x(parent: Control, points: float) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.custom_minimum_size.x = points * _unit
	parent.add_child(space)

func _card_body(card: Button) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, _px(22))
	card.add_child(margin)
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", _px(10))
	margin.add_child(body)
	return body

# Type and rarity, the picture, then everything the upgrade does. A card for a
# higher level keeps the whole sentence and marks what changes in gold.
func _fill_card(body: VBoxContainer, index: int, id: String, owned: int) -> void:
	var rarity := Build.rarity(id)
	var tint := Symbol.ink(id)
	_heading(body, Build.family(id), rarity if rarity != "Common" else "", tint, Symbol.RIMS[rarity])
	var symbol := Symbol.new(id, true)
	symbol.custom_minimum_size.y = _px(150)
	body.add_child(symbol)
	_centered(_text(body, Build.title(id), 30, Kit.WHITE, true))
	_rich(body, "[center]%s[/center]" % Build.preview(id, owned, "#" + Kit.GOLD.to_html(false), "#" + QUIET.to_html(false)), 19)
	var extra := Build.bonus(id, owned)
	if extra != "":
		_rich(body, "[center][color=#%s]+ %s[/color][/center]" % [Kit.GOLD.to_html(false), extra], 19)
	_spring(body)
	var top := Build.top_level(id)
	if top > 1:
		var pips := Pips.new()
		pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.owned = owned
		pips.top = top
		pips.tint = tint
		pips.custom_minimum_size.y = _px(8)
		body.add_child(pips)
	_key_cap(body, index)

func _rich(parent: Control, words: String, points: float) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("normal_font", BODY)
	label.add_theme_font_size_override("normal_font_size", maxi(13, _px(points)))
	label.add_theme_color_override("default_color", Color("d5dbe5"))
	label.text = words
	parent.add_child(label)
	return label

func _key_cap(body: Control, index: int) -> void:
	var key := _text(body, str(index + 1), 19, MUTED, true)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key.custom_minimum_size.x = _px(32)
	var cap := StyleBoxFlat.new()
	cap.bg_color = Color(0, 0, 0, 0)
	cap.border_color = Color("52647f")
	cap.set_border_width_all(_px(2))
	cap.set_corner_radius_all(_px(5))
	key.add_theme_stylebox_override("normal", cap)

func _centered(label: Label) -> void:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

# Everything in the build so far. The row keeps its height when empty, so the
# cards always sit in the same place.
func _build_owned(parent: Control, build: Build) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.custom_minimum_size.y = _px(50)
	parent.add_child(row)
	var owned: Array = build.upgrades + build.salvage.keys()
	# A long run's worth still fits on one line.
	var pitch := minf(_px(45), size.x * 0.94 / maxi(1, owned.size()))
	row.add_theme_constant_override("separation", floori(pitch * 0.2))
	for id: String in owned:
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", _px(4))
		row.add_child(group)
		var symbol := Symbol.new(id, false, build.level(id))
		symbol.custom_minimum_size = Vector2.ONE * floori(pitch * 0.8)
		group.add_child(symbol)
		var marks := Pips.new()
		marks.owned = build.level(id) if Build.UPGRADES.has(id) else build.count(id)
		marks.top = marks.owned
		marks.tint = Symbol.ink(id)
		marks.custom_minimum_size.y = _px(3)
		group.add_child(marks)
		_owned[id] = group

func _build_list(parent: Control, build: Build) -> void:
	var names: Array[String] = []
	for id in build.upgrades:
		names.append(Build.title(id) + (" %d" % build.level(id) if build.level(id) > 1 else ""))
	if not names.is_empty():
		_wrapped(parent, "Upgrades", "  ·  ".join(names), Kit.WHITE)
	names.clear()
	for id in build.salvage:
		var amount := build.count(id)
		names.append(Build.title(id) + (" ×%d" % amount if amount > 1 else ""))
	if not names.is_empty():
		_wrapped(parent, "Salvage", "  ·  ".join(names), Color("d5dbe5"))

func _wrapped(parent: Control, heading: String, words: String, tint: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(16))
	parent.add_child(row)
	var name_label := _text(row, heading, 18, MUTED)
	name_label.custom_minimum_size.x = 104 * _unit
	name_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var list := _text(row, words, 18, tint)
	list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _clock(seconds: float) -> String:
	var whole := floori(seconds)
	return "%d:%02d" % [floori(whole / 60.0), whole % 60]

func _build_results(run) -> void:
	var won: bool = run.state == run.State.WON
	var column := _column(820)
	var top := HBoxContainer.new()
	column.add_child(top)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(words)
	_text(words, "NOTICE REFUSED" if won else "EVICTED", 52, Kit.WHITE, true)
	var summary := "The Constable is down. You cleared all ten waves."
	if run.game.hunting:
		summary = "The Landlord has left the building." if won else ("You reached the Landlord." if run.space == run.SPACES else "You reached %s, Space %d of %d." % [run.game.wave_spawner.theme, run.space, run.SPACES])
	elif not won:
		summary = "You reached Wave %d of %d." % [run.game.wave_spawner.wave, run.game.wave_spawner.FINAL_WAVE]
	_text(words, summary, 20, MUTED)
	if won:
		var badge := _text(top, run.record.rank, 92, Kit.GOLD, true)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var quote: String = run.landlord.last_word()
	if quote != "":
		var line := _text(column, "“%s”" % quote, 21, Kit.GOLD)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gap(column, 8)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", _px(38))
	column.add_child(grid)
	var stats := [["Time", _clock(run.elapsed)], ["Kills", str(run.kills)],
		["Damage taken", str(run.damage_taken)], ["Core hits", "%d%%" % roundi(run.core_ratio() * 100)],
		["Best chain", "×%d" % run.best_chain]]
	for stat: Array in stats:
		_text(grid, stat[0], 17, MUTED)
	for stat: Array in stats:
		_text(grid, stat[1], 30, Kit.WHITE, true)
	if won and run.game.coop.active:
		_text(column, "Co-op runs keep what you unlock, but do not count for records or tiers.", 18, MUTED)
	elif won and run.assisted():
		_text(column, "Runs with a chosen seed, practice aids or dev tools are not saved.", 18, MUTED)
	elif won and run.record.has("stats"):
		var best: Dictionary = run.record.stats
		var note := "New best time." if run.record.new_best_time else "Best time %s." % _clock(best.best_time)
		_text(column, "%s Best rank %s. Clears %d.%s" % [note, best.best_rank, best.clears,
			" The result could not be saved." if run.progression.save_failed else ""], 18, MUTED)
	if not run.earned.is_empty():
		var names: Array[String] = []
		for id: String in run.earned:
			names.append(run.Unlocks.LOCKED[id][0])
		_text(column, "Unlocked   " + "  ·  ".join(names), 21, Kit.GOLD)
	_gap(column, 8)
	_build_list(column, run.build)
	_wrapped(column, "Seed", run.code(), Color("d5dbe5"))
	_gap(column, 14)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", _px(16))
	column.add_child(actions)
	var on_pad: bool = run.game.controls.pad
	if run.game.coop.guest():
		var waiting := _text(actions, "The host starts the next run.", 21, MUTED)
		waiting.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		_action(actions, "Run again    " + ("A" if on_pad else run.game.controls.label("Reset")), true, retry)
		_action(actions, "Same seed" + ("    Y" if on_pad else ""), false, replay)
	_action(actions, ("Leave" if run.game.coop.active else "Main Menu") + ("    B" if on_pad else ""), false, leave)

func _action(parent: Control, caption: String, primary: bool, event: Signal) -> void:
	var button := Button.new()
	button.text = caption.to_upper()
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", HEADING)
	button.add_theme_font_size_override("font_size", maxi(14, _px(22)))
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Kit.GOLD if primary else Color("26344b")
		if state != "normal":
			box.bg_color = box.bg_color.lightened(0.18)
		box.content_margin_left = _px(24)
		box.content_margin_right = _px(24)
		box.content_margin_top = _px(12)
		box.content_margin_bottom = _px(12)
		button.add_theme_stylebox_override(state, box)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, Kit.INK if primary else Kit.WHITE)
	button.pressed.connect(func() -> void:
		if _guard <= 0.0:
			event.emit())
	parent.add_child(button)
