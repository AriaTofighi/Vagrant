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
const CARD := Vector2(310, 430)
const CONTRACT := Vector2(400, 460)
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
		var wide := size.y * 2.4
		var gap := size.y * 0.7
		var left := roundf((size.x - top * wide - (top - 1) * gap) * 0.5)
		for i in top:
			var bar := Rect2(Vector2(left + i * (wide + gap), 0), Vector2(wide, size.y))
			if i < owned:
				draw_rect(bar, tint)
			elif i == owned:
				draw_rect(bar, Color(Kit.GOLD, 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.006)))
			else:
				draw_rect(bar, Color("33435c"))

signal picked(index: int)
signal retry
signal replay
signal leave

var choosing := false
var _guard := 0.0
var _selected := 0
var _cards: Array[Button] = []
var _families: Array[String] = []
var _tints: Array[Color] = []
var _lifts: Array[float] = []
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

func close() -> void:
	choosing = false
	_rebuild = Callable()
	hide()

func is_open() -> bool:
	return _rebuild.is_valid()

func choose(offer: Array[String], build: Build) -> void:
	choosing = true
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_choice.bind(offer.duplicate(), build)
	show()
	_rebuild.call()

func choose_contract(contracts: Array) -> void:
	choosing = true
	_guard = GUARD
	_selected = 0
	_age = 0.0
	_rebuild = _build_contracts.bind(contracts.duplicate())
	show()
	_rebuild.call()

func results(run) -> void:
	choosing = false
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
	if not event is InputEventJoypadButton or not event.pressed or _guard > 0.0:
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
	for i in _cards.size():
		var on := i == index
		for state in ["normal", "hover", "pressed"]:
			_cards[i].add_theme_stylebox_override(state, _panel(on, _tints[i]))
	if _families.is_empty():
		return
	# Light up what the build already has of this type.
	for family in _owned:
		_owned[family].modulate.a = 1.0 if family == _families[index] else 0.4

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _panel(active: bool, tint: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("1d2a40") if active else Color("121c2d")
	box.border_color = tint if active else Color("2a3950")
	box.set_border_width_all(_px(3 if active else 2))
	box.set_corner_radius_all(_px(10))
	if active:
		box.shadow_color = Color(tint, 0.22)
		box.shadow_size = _px(16)
	return box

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
	_build_families(column, build)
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
	slot.add_child(card)
	card.pressed.connect(_pick.bind(index))
	card.mouse_entered.connect(_select.bind(index))
	_cards.append(card)
	return card

# Two routes into the next Space: who is there, what each one carries and what
# the harder one pays.
func _build_contracts(contracts: Array) -> void:
	var column := _column(0)
	var row := _card_row(column)
	for i in contracts.size():
		var contract: Contract = contracts[i]
		var tint := DANGER if contract.hard else CALM
		var body := _card_body(_add_card(row, i, CONTRACT, tint))
		_centered(_text(body, "Hard contract" if contract.hard else "Contract", 28, tint, true))
		_gap(body, 2)
		for at in contract.agents.size():
			var line := HBoxContainer.new()
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line.add_theme_constant_override("separation", _px(16))
			body.add_child(line)
			var symbol := AgentSymbol.new(contract.agents[at], tint)
			symbol.custom_minimum_size = Vector2.ONE * _px(50)
			symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(symbol)
			var words := VBoxContainer.new()
			words.mouse_filter = Control.MOUSE_FILTER_IGNORE
			words.add_theme_constant_override("separation", 0)
			line.add_child(words)
			_text(words, Catalog.title(contract.agents[at]), 23, Kit.WHITE, true)
			_text(words, Build.title(contract.cargo[at]), 18, Kit.GOLD)
		var space := Control.new()
		space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		space.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(space)
		if contract.hard:
			_centered(_text(body, "Tougher Agents that know one more attack, and a bigger crowd.", 18, Color("d5dbe5")))
			_centered(_text(body, "First kill: choose a Rare upgrade", 20, Kit.GOLD))
		else:
			_centered(_text(body, "No extra danger and no extra reward.", 18, Color("d5dbe5")))
		_key_cap(body, i)
	_select(mini(_selected, _cards.size() - 1))
	_place_cards(0.0)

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

func _fill_card(body: VBoxContainer, index: int, id: String, owned: int) -> void:
	var symbol := Symbol.new(Build.family(id), Build.rarity(id))
	symbol.custom_minimum_size.y = _px(142)
	body.add_child(symbol)
	_centered(_text(body, Build.title(id), 28, Kit.WHITE, true))
	_centered(_text(body, Build.detail(id, owned + 1), 19, Color("d5dbe5")))
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(space)
	var pips := Pips.new()
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.owned = owned
	pips.top = Build.top_level(id)
	pips.tint = Symbol.tint(Build.family(id))
	pips.custom_minimum_size.y = _px(8)
	body.add_child(pips)
	_key_cap(body, index)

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

# The build so far, as one symbol and a level count for each type. The row keeps
# its height when empty, so the cards always sit in the same place.
func _build_families(parent: Control, build: Build) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.custom_minimum_size.y = _px(36)
	row.add_theme_constant_override("separation", _px(26))
	parent.add_child(row)
	var totals: Dictionary[String, int] = {}
	for id in build.upgrades:
		totals[Build.family(id)] = totals.get(Build.family(id), 0) + build.level(id)
	for family: String in Symbol.TINTS:
		if not totals.has(family):
			continue
		var group := HBoxContainer.new()
		group.add_theme_constant_override("separation", _px(8))
		row.add_child(group)
		var symbol := Symbol.new(family)
		symbol.custom_minimum_size = Vector2.ONE * _px(32)
		symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		group.add_child(symbol)
		_text(group, str(totals[family]), 22, Symbol.tint(family), true)
		_owned[family] = group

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
		var fallen: int = run.game.wave_spawner.fallen
		summary = "All six Agents are down." if won else "You brought down %d of %d Agents." % [(run.space - 1) * 3 + fallen, run.SPACES * 3]
	elif not won:
		summary = "You reached Wave %d of %d." % [run.game.wave_spawner.wave, run.game.wave_spawner.FINAL_WAVE]
	_text(words, summary, 20, MUTED)
	if won:
		var badge := _text(top, run.record.rank, 92, Kit.GOLD, true)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if run.landlord.line != "" or run.landlord._next != "":
		var quote: String = run.landlord._next if run.landlord._next != "" else run.landlord.line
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
	if won and run.assisted():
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
	_action(actions, "Run again    " + ("A" if on_pad else run.game.controls.label("Reset")), true, retry)
	_action(actions, "Same seed" + ("    Y" if on_pad else ""), false, replay)
	_action(actions, "Main Menu" + ("    B" if on_pad else ""), false, leave)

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
