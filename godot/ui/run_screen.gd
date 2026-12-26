extends ColorRect

# Upgrade choice and end-of-run results for a run. The fight stands still
# underneath. Pick with the mouse, the number keys, or arrows and Enter.
const Progression = preload("res://tuning/progression.gd")
const Kit = preload("res://art/kit.gd")
# The HUD's typeface, so the screens read as part of the same display.
const HEADING = preload("res://art/fonts/heading.tres")
const BODY = preload("res://art/fonts/Tomorrow-Medium.ttf")
const Build = preload("res://run/build.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const Picture = preload("res://ui/upgrade_picture.gd")
const Tiles = preload("res://ui/upgrade_tiles.gd")
const CardFace = preload("res://ui/card_face.gd")
const AgentSymbol = preload("res://ui/agent_symbol.gd")
const Contract = preload("res://run/contract.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const DANGER := Color("ff6f5e")
const CALM := Color("8fb4e8")
const MUTED := Color("bdc3cc")
const QUIET := Color("8794a8")
const PORTRAITS := "res://art/portraits/%s.png"
const CARD := Vector2(346, 518)
const CONTRACT := Vector2(400, 520)
const BRANCH := Vector2(326, 562)
# What a contract calls the upgrades it pays with.
const STAT_WORDS := {"Weapon": "Weapon Mod", "Exploit": "Exploit Mod", "Movement": "Movement Mod", "Stat": "Stat Upgrade"}
# Cards rise into place one after another, and the selected one stands proud.
const DEAL_GAP := 0.07
const DEAL_TIME := 0.24
const DEAL_RISE := 28.0
const LIFT := 7.0
# Ignore input briefly so a held trigger cannot choose for the player.
const GUARD := 0.45

# One mark per level: owned, about to be gained, or still to come.
class Pips extends Control:
	var owned := 0
	var top := 1
	var tint := Color.WHITE
	var empty := Color("2b3a53")

	func _draw() -> void:
		var wide := size.y * 4.4
		var gap := size.y * 1.1
		var lean := size.y * 0.5
		var left := roundf((size.x - top * wide - (top - 1) * gap) * 0.5)
		for i in top:
			var x := left + i * (wide + gap)
			var ink := empty
			if i < owned:
				ink = tint
			elif i == owned:
				ink = Kit.GOLD
			draw_colored_polygon(PackedVector2Array([Vector2(x + lean, 0), Vector2(x + wide + lean, 0), Vector2(x + wide, size.y), Vector2(x, size.y)]), ink)

# Rarity as one to four diamonds, so it needs no color of its own.
class Gems extends Control:
	var count := 1
	var tint := Color.WHITE
	var empty := Color.GRAY

	func _draw() -> void:
		var radius := size.y * 0.5
		for i in 4:
			var at := Vector2(radius + i * size.y * 1.15, radius)
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, 0), at + Vector2(0, radius), at + Vector2(-radius, 0)]), tint if i < count else empty)

# The face of evolutions and contracts. Upgrades use card_face.gd. Only the current choice gets an outline.
class Face extends Control:
	var tint := Color.WHITE
	var unit := 1.0
	var lit := 0.0:
		set(value):
			if lit != value:
				lit = value
				queue_redraw()

	func _draw() -> void:
		var cut := roundf(16 * unit)
		var shape := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0),
			Vector2(size.x, size.y - cut), Vector2(size.x - cut, size.y), Vector2(0, size.y)])
		draw_colored_polygon(shape, Color("151e2d").lerp(Color("202e42"), lit))
		if lit > 0.0:
			shape.append(shape[0])
			draw_polyline(shape, Color(tint, lit), maxf(1.0, roundf(2 * unit)), true)

# The spine of one evolution path: a node per tier, joined as far as it goes.
class Spine extends Control:
	var owned := 0
	var rows: Array[Control] = []
	var tint := Color.WHITE
	var unit := 1.0

	func _draw() -> void:
		var x := roundf(size.x * 0.5)
		var last := Vector2.ZERO
		for i in rows.size():
			var at := Vector2(x, roundf(rows[i].global_position.y - global_position.y + 13 * unit))
			var ink := tint if i < owned else (Kit.GOLD if i == owned else Color("3d4d68"))
			if i > 0:
				draw_line(last + Vector2(0, 11 * unit), at - Vector2(0, 11 * unit), ink, maxf(2.0, roundf(3 * unit)))
			var node := PackedVector2Array([at + Vector2(0, -9) * unit, at + Vector2(9, 0) * unit, at + Vector2(0, 9) * unit, at + Vector2(-9, 0) * unit])
			if i <= owned:
				draw_colored_polygon(node, ink)
			else:
				node.append(node[0])
				draw_polyline(node, ink, maxf(1.0, roundf(2 * unit)), true)
			last = at

signal picked(index: int)
signal retry
signal _kept
signal _next_result
const ROWS_PER_PAGE := 8
const FAMILY_NAMES: Array[String] = ["Weapon", "Exploit", "Movement", "Stats"]
var _result_page := 0
var _build_pages := 0
signal replay
signal leave

var choosing := false
# An evolution cannot be undone, so the first press only selects it.
var evolving := false
var _armed := -1
# In a group, until everyone else has chosen.
var _waiting := false
var _guard := 0.0
var _heading_font := _tight(HEADING)
var _numbers := _tight(preload("res://art/fonts/Tomorrow-BoldItalic.ttf"))
var _selected := 0
var _cards: Array[Button] = []
var _families: Array[String] = []
var _lifts: Array[float] = []
var _faces: Array[Control] = []
var _pictures: Array[Picture] = []
var _owned: Dictionary[String, Control] = {}
var _tiles := Tiles.new()
var _confirms: Array[Label] = []
var _age := 0.0
var _rebuild: Callable
var _unit := 1.0
# Which way the left stick leans, so one push moves one card.
var _tilt := 0
var _score_hints: Array[Label] = []

static func _tight(face: Font) -> FontVariation:
	var font: FontVariation = face.duplicate() if face is FontVariation else FontVariation.new()
	if font.base_font == null:
		font.base_font = face
	font.spacing_glyph = -1
	return font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.036, 0.065, 0.80)
	theme = Theme.new()
	theme.default_font = BODY
	add_child(_tiles)
	resized.connect(func() -> void:
		if visible and _rebuild.is_valid():
			_rebuild.call())
	_kept.connect(_later)
	_next_result.connect(func() -> void:
		_result_page = (_result_page + 1) % (_build_pages + 1)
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
	evolving = false
	_waiting = false
	_rebuild = Callable()
	hide()

func is_open() -> bool:
	return _rebuild.is_valid()

func choose(offer: Array[String], build: Build, pending := 1) -> void:
	choosing = true
	evolving = false
	_waiting = false
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_choice.bind(offer.duplicate(), build, pending)
	show()
	_rebuild.call()

func evolve(build: Build, points: int) -> void:
	choosing = true
	evolving = true
	_armed = -1
	_waiting = false
	_guard = GUARD
	_selected = -1
	_age = 0.0
	_rebuild = _build_evolutions.bind(build, points)
	show()
	_rebuild.call()

func wait(title: String) -> void:
	choosing = false
	evolving = false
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
	evolving = false
	_waiting = false
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_contracts.bind(contracts.duplicate())
	show()
	_rebuild.call()

func results(run) -> void:
	_result_page = 0
	_build_pages = 0
	if not run.build.upgrades.is_empty():
		for pieces: Array in _result_columns(run.build):
			_build_pages = maxi(_build_pages, ceili(pieces.size() / float(ROWS_PER_PAGE)))
	for slot in Build.Evolutions.SLOTS:
		if run.build.tier(slot) > 0:
			_build_pages = maxi(1, _build_pages)
			break
	choosing = false
	evolving = false
	_waiting = false
	_guard = GUARD
	_rebuild = _build_results.bind(run)
	show()
	_rebuild.call()

func key(event: InputEventKey) -> void:
	if not _score_hints.is_empty() and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_LEFT, KEY_A: _show_target(0)
			KEY_RIGHT, KEY_D: _show_target(1)
			KEY_DOWN, KEY_S: _show_target(-1)
	if not choosing or _guard > 0.0 or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_1, KEY_KP_1: _pick(0)
		KEY_2, KEY_KP_2: _pick(1)
		KEY_3, KEY_KP_3: _pick(2)
		KEY_4, KEY_KP_4: _pick(3)
		KEY_5, KEY_KP_5: _later()
		KEY_LEFT, KEY_A: _select(_cards.size() - 1 if _selected < 0 else wrapi(_selected - 1, 0, _cards.size()))
		KEY_RIGHT, KEY_D: _select(wrapi(maxi(_selected, -1) + 1, 0, _cards.size()))
		KEY_ENTER, KEY_KP_ENTER: _pick(_selected)

# Cards take the d-pad or left stick and A. Results have a button for each action.
func pad(event: InputEvent) -> void:
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_X:
		var side := int(signf(event.axis_value)) if absf(event.axis_value) > 0.6 else 0
		if side != _tilt and not (side == 0 and absf(event.axis_value) > 0.35):
			_tilt = side
			if side and not _score_hints.is_empty():
				_show_target(0 if side < 0 else 1)
			if side and choosing and _guard <= 0.0:
				if _selected < 0:
					_select(_cards.size() - 1 if side < 0 else 0)
				else:
					_select(wrapi(_selected + side, 0, _cards.size()))
		return
	if not event is InputEventJoypadButton or not event.pressed or _guard > 0.0 or _waiting:
		return
	match event.button_index:
		JOY_BUTTON_DPAD_LEFT when choosing: _select(_cards.size() - 1 if _selected < 0 else wrapi(_selected - 1, 0, _cards.size()))
		JOY_BUTTON_DPAD_RIGHT when choosing: _select(wrapi(maxi(_selected, -1) + 1, 0, _cards.size()))
		JOY_BUTTON_DPAD_LEFT when not _score_hints.is_empty(): _show_target(0)
		JOY_BUTTON_DPAD_RIGHT when not _score_hints.is_empty(): _show_target(1)
		JOY_BUTTON_DPAD_DOWN when not _score_hints.is_empty(): _show_target(-1)
		JOY_BUTTON_A when choosing: _pick(_selected)
		JOY_BUTTON_Y when evolving: _later()
		JOY_BUTTON_X when not choosing and _build_pages > 0: _next_result.emit()
		JOY_BUTTON_A: retry.emit()
		JOY_BUTTON_Y when not choosing: replay.emit()
		JOY_BUTTON_B when not choosing: leave.emit()

func _pick(index: int) -> void:
	if not choosing or _guard > 0.0 or index < 0 or index >= _cards.size() or _cards[index].disabled:
		return
	if evolving and _armed != index:
		_armed = index
		_select(index)
		return
	picked.emit(index)

# Keep the points for the next break.
func _later() -> void:
	if evolving and _guard <= 0.0:
		picked.emit(_cards.size())

func _select(index: int) -> void:
	_selected = index
	for i in _confirms.size():
		_confirms[i].text = "" if _cards[i].disabled else ("PRESS AGAIN TO EVOLVE" if i == _armed else ("SELECT" if i == index else ""))
	if _families.is_empty():
		return
	# Light up what the build already has of this type.
	for i in _pictures.size():
		_pictures[i].lively = i == index
	for id in _owned:
		_owned[id].modulate.a = 1.0 if Build.family(id) == _families[index] else 0.45

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _text(parent: Control, words: String, points: float, tint := Kit.WHITE, bold := false) -> Label:
	var label := Label.new()
	label.text = words.to_upper() if bold else words
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", _heading_font if bold else BODY)
	label.add_theme_font_size_override("font_size", maxi(13, _px(points)))
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

func _column(width: float) -> VBoxContainer:
	for child in get_children():
		if child == _tiles:
			continue
		remove_child(child)
		child.queue_free()
	_score_hints.clear()
	_cards.clear()
	_families.clear()
	_lifts.clear()
	_faces.clear()
	_pictures.clear()
	_owned.clear()
	_confirms.clear()
	_unit = maxf(0.7, minf(size.x / 1440.0, size.y / 810.0))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = roundf(width * _unit)
	column.add_theme_constant_override("separation", _px(10))
	center.add_child(column)
	return column

func _gap(parent: Control, points: float) -> void:
	var space := Control.new()
	space.custom_minimum_size.y = _px(points)
	parent.add_child(space)

func _build_choice(offer: Array[String], build: Build, pending := 1) -> void:
	var column := _column(0)
	# The line keeps its height, so the cards do not move between two choices.
	_centered(_text(column, "%d more after this" % (pending - 1) if pending > 1 else " ", 20, MUTED))
	var row := _card_row(column)
	for i in offer.size():
		_families.append(Build.family(offer[i]))
		var face := CardFace.new()
		var card := _add_card(row, i, CARD, Picture.field(offer[i]), face)
		_add_picture(face, offer[i])
		var body := _card_body(card)
		body.get_parent().add_theme_constant_override("margin_top", _px(CardFace.FRAME) + _px(CardFace.PICTURE) + _px(16))
		_fill_card(body, i, offer[i], build.level(offer[i]))
	_gap(column, 14)
	_build_owned(column, build)
	_select(mini(_selected, _cards.size() - 1))
	_place_cards(0.0)

# All four paths and all three tiers of each, so a point can be weighed against
# everything it could still become.
func _build_evolutions(build: Build, points: int) -> void:
	var column := _column(0)
	_centered(_text(column, "Evolve", 46, Kit.WHITE, true))
	var limit: int = Build.Levels.DATA.points_at.size()
	_centered(_text(column, "%s to spend. A run gives only %d, and they cannot be moved." % ["1 point" if points == 1 else "%d points" % points, limit], 20, MUTED))
	_gap(column, 4)
	var row := _card_row(column)
	row.add_theme_constant_override("separation", _px(16))
	# Four cards side by side are wider than the smallest windows.
	var footprint := Vector2(minf(BRANCH.x, (get_viewport_rect().size.x / _unit - 48.0) / 4.0 - 3.0), BRANCH.y)
	if footprint.x < BRANCH.x:
		footprint.y += 54.0
	for i in Build.Evolutions.SLOTS.size():
		var slot: String = Build.Evolutions.SLOTS[i]
		var tint := Symbol.tint(slot)
		var card := _add_card(row, i, footprint, tint)
		card.disabled = not build.can_evolve(slot)
		card.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
		_fill_branch(_card_body(card), i, slot, build, tint)
	var later := HBoxContainer.new()
	later.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(later)
	_gap(column, 2)
	_action(later, "Keep it for later    5", false, _kept)
	_select(_selected)
	_place_cards(0.0)

func _fill_branch(body: VBoxContainer, index: int, slot: String, build: Build, tint: Color) -> void:
	var path := build.path(slot)
	var owned := build.tier(slot)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", _px(12))
	body.add_child(top)
	var symbol := Symbol.new(path)
	symbol.custom_minimum_size = Vector2.ONE * _px(48)
	top.add_child(symbol)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_theme_constant_override("separation", 0)
	top.add_child(names)
	_text(names, slot, 16, tint, true)
	_text(names, Build.Evolutions.DATA[path].owner, 25, Kit.WHITE, true)
	var tree := HBoxContainer.new()
	tree.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tree.add_theme_constant_override("separation", _px(10))
	body.add_child(tree)
	var spine := Spine.new()
	spine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spine.custom_minimum_size.x = _px(22)
	spine.owned = owned
	spine.tint = tint
	spine.unit = _unit
	tree.add_child(spine)
	var tiers := VBoxContainer.new()
	tiers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tiers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiers.add_theme_constant_override("separation", _px(10))
	tree.add_child(tiers)
	for tier in range(1, Build.Evolutions.TIERS + 1):
		var step := VBoxContainer.new()
		step.mouse_filter = Control.MOUSE_FILTER_IGNORE
		step.add_theme_constant_override("separation", _px(2))
		tiers.add_child(step)
		var next := tier == owned + 1
		var title := _text(step, Build.Evolutions.title(path, tier), 18, Kit.GOLD if next else (Kit.WHITE if tier <= owned else MUTED), true)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var words := _text(step, Build.Evolutions.detail(path, tier), 16, Color("d5dbe5") if tier <= owned + 1 else QUIET)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		spine.rows.append(step)
	tiers.sort_children.connect(spine.queue_redraw)
	_spring(body)
	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(footer)
	var confirm := _text(footer, "", 16, Kit.GOLD, true)
	confirm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_confirms.append(confirm)
	_spring_x(footer)
	_key_cap(footer, index)

func _card_row(column: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", _px(26))
	column.add_child(row)
	return row

func _add_card(row: HBoxContainer, index: int, footprint: Vector2, tint: Color, face: Control = Face.new()) -> Button:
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

# Two ways into the next Space: where it leads, what it does to you, who is there,
# and in gold what it pays.
func _build_contracts(contracts: Array) -> void:
	var column := _column(0)
	var row := _card_row(column)
	for i in contracts.size():
		var contract: Contract = contracts[i]
		var tint := DANGER if contract.hard else CALM
		var card := _add_card(row, i, CONTRACT, tint)
		var body := _card_body(card)
		_heading(body, "Hard contract" if contract.hard else "Contract", tint)
		var path := PORTRAITS % contract.agent.to_lower()
		if ResourceLoader.exists(path):
			var portrait := TextureRect.new()
			portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
			portrait.custom_minimum_size.y = _px(170)
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			portrait.texture = load(path)
			body.add_child(portrait)
		else:
			# No picture yet, so the emblem of an Agent stands in.
			_spring(body)
			var emblem := AgentSymbol.new(tint)
			emblem.custom_minimum_size.y = _px(110)
			body.add_child(emblem)
		_centered(_text(body, contract.place, 34, Kit.WHITE, true))
		_centered(_text(body, Contract.Directory.SPACES[contract.place].rule, 20, Color("d5dbe5")))
		_centered(_text(body, Catalog.title(contract.agent), 20, QUIET, true))
		_spring(body)
		# The last one pays at the door, as nothing follows its Agent.
		var now: bool = contract.place == Contract.Levels.route().back()
		if contract.hard:
			_centered(_text(body, "Tougher, with a bigger crowd", 18, Color("d5dbe5")))
			_centered(_text(body, "Epic or better at the door" if now else "Rare, then Epic or better", 22, Kit.GOLD, true))
		else:
			_centered(_text(body, "Two choices with more" if now else "Rare, then two choices with more", 18, Color("d5dbe5")))
			_centered(_text(body, STAT_WORDS[contract.focus] + "s", 22, Symbol.tint(contract.focus), true))
		_key_cap(body, i)
	_select(mini(_selected, _cards.size() - 1))
	_place_cards(0.0)

func _spring(body: Control) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(space)

func _heading(body: Control, left: String, tint: Color) -> void:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(line)
	_text(line, left, 17, tint, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL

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

func _add_picture(face: Control, id: String) -> void:
	var frame := _px(CardFace.FRAME)
	var picture := Picture.new(id)
	picture.position = Vector2(frame, frame)
	picture.size = Vector2(face.size.x - frame * 2, _px(CardFace.PICTURE))
	face.add_child(picture)
	_pictures.append(picture)

# Rarity under the picture, then everything the upgrade does. A card for
# a higher level keeps the whole sentence and marks what changes in gold.
func _fill_card(body: VBoxContainer, index: int, id: String, owned: int) -> void:
	var gain := "#" + Kit.GOLD.to_html(false)
	body.add_theme_constant_override("separation", _px(7))
	var kind := HBoxContainer.new()
	kind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kind.add_theme_constant_override("separation", _px(9))
	body.add_child(kind)
	var gems := Gems.new()
	gems.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gems.count = Build.RARITIES.find(Build.rarity(id)) + 1
	gems.tint = CardFace.WORDS
	gems.empty = CardFace.EMPTY
	gems.custom_minimum_size = Vector2(_px(10) * 4.45, _px(10))
	gems.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kind.add_child(gems)
	_text(kind, Build.rarity(id), 17, CardFace.SOFT, true)
	var top := Build.top_level(id)
	var title := _text(body, Build.title(id) + (" " + Build.numeral(owned + 1) if top > 1 else ""), 25, CardFace.WORDS, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rich(body, Build.preview(id, owned, gain, "#" + CardFace.FAINT.to_html(false)), 20, CardFace.SOFT)
	var extra := Build.bonus(id, owned)
	if extra != "":
		_rich(body, "[color=%s]%s[/color]" % [gain, extra], 18, CardFace.SOFT)
	_spring(body)
	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(footer)
	var state := VBoxContainer.new()
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state.add_theme_constant_override("separation", _px(5))
	footer.add_child(state)
	_text(state, "Level %d → %d" % [owned, owned + 1] if owned > 0 else "New", 17, Kit.GOLD if owned == 0 else CardFace.SOFT)
	if top > 1:
		var marks := Pips.new()
		marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marks.owned = owned
		marks.top = top
		marks.tint = CardFace.WORDS
		marks.empty = CardFace.EMPTY
		marks.custom_minimum_size = Vector2(top * 5.5 * _px(5), _px(5))
		state.add_child(marks)
	_spring_x(footer)
	_key_cap(footer, index, CardFace.SOFT, CardFace.FAINT)

func _spring_x(parent: Control) -> void:
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(space)

func _rich(parent: Control, words: String, points: float, tint: Color) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("normal_font", BODY)
	label.add_theme_font_size_override("normal_font_size", maxi(13, _px(points)))
	label.add_theme_color_override("default_color", tint)
	label.text = words
	parent.add_child(label)
	return label

func _key_cap(body: Control, index: int, tint := MUTED, border := Color("52647f")) -> void:
	var key := _text(body, str(index + 1), 19, tint, true)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	key.custom_minimum_size.x = _px(32)
	var cap := StyleBoxFlat.new()
	cap.bg_color = Color(0, 0, 0, 0)
	cap.border_color = border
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
	var owned: Array = build.upgrades
	var families := build.by_family()
	# A long run's worth still fits on one line, with a gap between families.
	var pitch := minf(_px(45), size.x * 0.94 / maxf(1.0, owned.size() + families.size() * 0.5))
	row.add_theme_constant_override("separation", floori(pitch * 0.2))
	_tiles.prepare(owned, floori(pitch * 0.8))
	for family: String in families:
		if row.get_child_count() > 0:
			var space := Control.new()
			space.custom_minimum_size.x = floori(pitch * 0.3)
			row.add_child(space)
		for id: String in families[family]:
			var group := VBoxContainer.new()
			group.add_theme_constant_override("separation", _px(4))
			row.add_child(group)
			group.add_child(_tiles.picture(id))
			var marks := Pips.new()
			marks.owned = build.level(id)
			marks.top = marks.owned
			marks.tint = Symbol.ink(id)
			marks.custom_minimum_size.y = _px(3)
			group.add_child(marks)
			_owned[id] = group

func _result_piece(grid: Control, id: String, title: String, level: int) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.x = _px(220)
	row.add_theme_constant_override("separation", _px(10))
	grid.add_child(row)
	if Build.UPGRADES.has(id):
		row.add_child(_tiles.picture(id))
	else:
		var icon := Symbol.new(id)
		icon.custom_minimum_size = Vector2.ONE * _px(36)
		row.add_child(icon)
	var label := _text(row, title, 17)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var count := _text(row, str(level), 17, Symbol.ink(id))
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

func _result_build(column: Control, build: Build) -> void:
	var page := "   %d / %d" % [_result_page, _build_pages] if _build_pages > 1 else ""
	_text(column, "Build" + page, 22, MUTED, true)
	_tiles.prepare(build.upgrades, _px(36))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", _px(20))
	column.add_child(columns)
	var sorted := _result_columns(build)
	for i in Build.FAMILIES.size():
		var family := VBoxContainer.new()
		family.add_theme_constant_override("separation", _px(9))
		family.custom_minimum_size.x = _px(220)
		columns.add_child(family)
		_text(family, FAMILY_NAMES[i], 17, Symbol.tint(Build.FAMILIES[i]), true)
		var start := (_result_page - 1) * ROWS_PER_PAGE
		for id: String in sorted[i].slice(start, start + ROWS_PER_PAGE):
			if Build.UPGRADES.has(id):
				_result_piece(family, id, Build.title(id), build.level(id))
			else:
				var tier := build.tier(Build.Evolutions.SLOTS[i])
				_result_piece(family, id, Build.Evolutions.title(id, tier), tier)

# One column for each family, with the evolution that shares its color on top.
static func _result_columns(build: Build) -> Array[Array]:
	var families := build.by_family()
	var columns: Array[Array] = []
	for i in Build.FAMILIES.size():
		var pieces: Array = families.get(Build.FAMILIES[i], []).duplicate()
		var slot: String = Build.Evolutions.SLOTS[i]
		if build.tier(slot) > 0:
			pieces.push_front(build.path(slot))
		columns.append(pieces)
	return columns

func _input(event: InputEvent) -> void:
	if visible and event is InputEventScreenTouch and event.pressed:
		# Clear on any tap before the tapped cell reveals its own target.
		_show_target(-1)

func _show_target(index: int) -> void:
	for i in _score_hints.size():
		_score_hints[i].visible = i == index

func _score_hint(rank: String, timed: bool) -> String:
	var index := Progression.RANKS.find(rank)
	if index == Progression.RANKS.size() - 1:
		return "Top grade"
	var next: String = Progression.RANKS[index + 1]
	if timed:
		return "%s requires %s or faster" % [next, _clock(Progression.TIME_TARGETS[index])]
	return "%s requires %d or less" % [next, Progression.DAMAGE_TARGETS[index]]

func _score_part(row: Control, title: String, value: String, rank: String, timed: bool) -> void:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", _px(7))
	row.add_child(cell)
	var line := HBoxContainer.new()
	cell.add_child(line)
	_text(line, title, 21, MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(line, rank, 26, Kit.GOLD, true)
	var detail := HBoxContainer.new()
	cell.add_child(detail)
	_text(detail, value, 40).add_theme_font_override("font", _numbers)
	var target := _text(detail, _score_hint(rank, timed), 18, Kit.GOLD)
	target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	target.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	target.hide()
	var index := _score_hints.size()
	_score_hints.append(target)
	cell.mouse_filter = Control.MOUSE_FILTER_STOP
	cell.mouse_default_cursor_shape = Control.CURSOR_HELP
	cell.mouse_entered.connect(_show_target.bind(index))
	cell.mouse_exited.connect(_show_target.bind(-1))
	cell.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch and event.pressed:
			_show_target(index))
	var bar := ColorRect.new()
	bar.color = Color("39485e")
	bar.custom_minimum_size.y = _px(7)
	cell.add_child(bar)
	var fill := ColorRect.new()
	fill.color = Kit.GOLD
	fill.anchor_right = float(Progression.RANKS.find(rank) + 1) / Progression.RANKS.size()
	fill.anchor_bottom = 1.0
	bar.add_child(fill)
	for child in [line, detail, bar, fill]:
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _performance(column: Control, run) -> void:
	var score: Dictionary = run.record
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(42))
	column.add_child(row)
	_score_part(row, "Damage taken", str(run.damage_taken), score.damage_rank, false)
	_score_part(row, "Completion time", _clock(ceilf(run.elapsed)), score.time_rank, true)

func _rank(top: Control, score: Dictionary) -> void:
	top.add_theme_constant_override("separation", _px(24))
	_text(top, "Overall", 22, MUTED).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_text(top, score.rank, 84, Kit.GOLD, true).size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _run_details(column: Control, run) -> void:
	var detail := "%d %s    /    Level %d" % [run.kills, "kill" if run.kills == 1 else "kills", run.experience.level]
	if run.record.has("stats") and not run.progression.save_failed:
		var best: Dictionary = run.record.stats
		detail += "    /    Best time %s    /    Best rank %s    /    Clears %d" % [_clock(ceilf(best.best_time)), best.best_rank, best.clears]
	_text(column, detail, 18, MUTED)

func _failure_stats(column: Control, run) -> void:
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", _px(16))
	column.add_child(strip)
	var stats := [["Time", _clock(run.elapsed)], ["Kills", str(run.kills)],
		["Damage taken", str(run.damage_taken)],
		["Level", str(run.experience.level)]]
	for stat: Array in stats:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", _px(3))
		strip.add_child(cell)
		var rule := ColorRect.new()
		rule.color = Color("52647c")
		rule.custom_minimum_size.y = _px(2)
		cell.add_child(rule)
		_text(cell, stat[1], 40).add_theme_font_override("font", _numbers)
		_text(cell, stat[0], 19, MUTED)

func _result_summary(column: Control, run, won: bool) -> void:
	if won:
		_performance(column, run)
	else:
		_failure_stats(column, run)
	_gap(column, 10)
	var rewards := PackedStringArray()
	if won and run.record.get("unlocked_next", false) and not run.progression.save_failed:
		rewards.append("Clearance Tier %d" % run.progression.highest_unlocked_tier)
	for id: String in run.earned:
		rewards.append(run.Unlocks.LOCKED[id][0])
	if not rewards.is_empty():
		var unlocked := _text(column, "Unlocked    " + "  /  ".join(rewards), 23, Kit.GOLD)
		unlocked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if won and (run.record.has("stats") or run.record.get("unlocked_next", false)) and run.progression.save_failed:
		_text(column, "Could not save progress.", 20, DANGER)
	elif won and run.record.get("new_best_time", false):
		_text(column, "New best time", 19, MUTED)
	elif won and run.assisted():
		_text(column, "Assisted run or custom seed. No personal record.", 18, MUTED)
	var quote: String = run.narrator.last_word()
	if quote != "":
		_gap(column, 6)
		var line := _text(column, quote, 18, QUIET)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _clock(seconds: float) -> String:
	var whole := floori(seconds)
	return "%d:%02d" % [floori(whole / 60.0), whole % 60]

func _build_results(run) -> void:
	var won: bool = run.state == run.State.WON
	var column := _column(940)
	var top := HBoxContainer.new()
	column.add_child(top)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(words)
	_text(words, "RUN COMPLETE" if won else "RUN FAILED", 52, Kit.WHITE, true)
	var mode := "Co-op" if run.game.coop.active else "Solo"
	var summary: String = "Seed " + run.code() if won else "%s, Space %d of %d" % [run.game.wave_spawner.theme, run.space, run.last_space]
	_text(words, "%s    /    Tier %d    /    %s" % [mode, run.game.active_difficulty.tier, summary], 20, MUTED)
	if won:
		_rank(top, run.record)
	_gap(column, 12)
	if _result_page == 0:
		_result_summary(column, run, won)
	else:
		_result_build(column, run.build)
	if won and (_result_page > 0 or _build_pages == 0):
		_run_details(column, run)
	_gap(column, 14)
	if not won:
		_text(column, "Seed    " + run.code(), 17, QUIET)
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
	if _build_pages > 0:
		var caption := "Build" if _result_page == 0 else ("Next" if _result_page < _build_pages else "Stats")
		_action(actions, caption + ("    X" if on_pad else ""), false, _next_result)
	_action(actions, ("Leave" if run.game.coop.active else "Main Menu") + ("    B" if on_pad else ""), false, leave)

func _action(parent: Control, caption: String, primary: bool, event: Signal) -> void:
	var button := Button.new()
	button.text = caption.to_upper()
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", preload("res://art/fonts/Tomorrow-SemiBold.ttf"))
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
