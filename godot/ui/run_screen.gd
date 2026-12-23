extends ColorRect

# Upgrade choice and end-of-run results for Wave Arena. The fight stands still
# underneath. Pick with the mouse, the number keys, or arrows and Enter.
const Kit = preload("res://art/kit.gd")
# The HUD's typeface, so the screens read as part of the same display.
const HEADING = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const BODY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const Build = preload("res://run/build.gd")
const MUTED := Color("bdc3cc")
# Ignore input briefly so a held trigger cannot choose for the player.
const GUARD := 0.45

signal picked(index: int)
signal retry
signal leave

var choosing := false
var _guard := 0.0
var _selected := 0
var _cards: Array[Button] = []
var _rebuild: Callable
var _unit := 1.0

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
	_rebuild = _build_choice.bind(offer.duplicate(), build)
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

func _pick(index: int) -> void:
	if choosing and _guard <= 0.0 and index < _cards.size():
		picked.emit(index)

func _select(index: int) -> void:
	_selected = index
	for i in _cards.size():
		var on := i == index
		for state in ["normal", "hover", "pressed"]:
			_cards[i].add_theme_stylebox_override(state, _panel(on))

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _panel(active: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("1d2a40") if active else Color("121c2df2")
	box.border_color = Kit.GOLD if active else Color("33435c")
	box.border_width_top = _px(5)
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

func _build_choice(offer: Array[String], build: Build) -> void:
	var column := _column(1080)
	_text(column, "CHOOSE AN UPGRADE", 40, Kit.WHITE, true)
	_text(column, "You keep it for the rest of the run.", 20, MUTED)
	_gap(column, 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(20))
	column.add_child(row)
	for i in offer.size():
		var card := Button.new()
		card.focus_mode = Control.FOCUS_NONE
		card.custom_minimum_size = Vector2(346, 268) * _unit
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(card)
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, _px(24))
		card.add_child(margin)
		var body := VBoxContainer.new()
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_theme_constant_override("separation", _px(10))
		margin.add_child(body)
		var rarity := Build.rarity(offer[i])
		var heading := HBoxContainer.new()
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(heading)
		var number := _text(heading, str(i + 1), 22, Kit.GOLD, true)
		number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(heading, "%s  ·  %s" % [rarity, Build.family(offer[i])], 17,
			Kit.GOLD if rarity == "Legendary" else (Kit.WHITE if rarity == "Rare" else MUTED))
		_text(body, Build.title(offer[i]), 27, Kit.WHITE, true)
		var owned := build.level(offer[i])
		if owned > 0:
			_text(body, "Level %d to %d" % [owned, owned + 1], 18, Kit.GOLD)
		var detail := _text(body, Build.detail(offer[i], owned + 1), 19, Color("d5dbe5"))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.custom_minimum_size.x = 290 * _unit
		card.pressed.connect(_pick.bind(i))
		card.mouse_entered.connect(_select.bind(i))
		_cards.append(card)
	_select(mini(_selected, _cards.size() - 1))
	if build.pieces() > 0:
		_gap(column, 8)
		_build_list(column, build)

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
		summary = "All three Agents are down." if won else "You brought down %d of 3 Agents." % fallen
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
		_text(column, "Practice aids were on, so this run was not saved.", 18, MUTED)
	elif won and run.record.has("stats"):
		var best: Dictionary = run.record.stats
		var note := "New best time." if run.record.new_best_time else "Best time %s." % _clock(best.best_time)
		_text(column, "%s Best rank %s. Clears %d.%s" % [note, best.best_rank, best.clears,
			" The result could not be saved." if run.progression.save_failed else ""], 18, MUTED)
	_gap(column, 8)
	_build_list(column, run.build)
	_gap(column, 14)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", _px(16))
	column.add_child(actions)
	_action(actions, "Run again    " + run.game.controls.label("Reset"), true, retry)
	_action(actions, "Main Menu", false, leave)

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
