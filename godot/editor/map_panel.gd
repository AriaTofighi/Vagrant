extends Control

# The menus round the edge of the map editor: tools along the top, what can be
# added and the groups on the left, and the selection, arranging and the map
# itself on the right. The middle is clear and belongs to the pointer.
#
# Rows fill themselves in from the map each time it changes. Sizes are for a
# 1440 by 810 window and go through _fit, as in ui/pause.gd.
const Pause = preload("res://ui/pause.gd")
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const MapGizmo = preload("res://editor/map_gizmo.gd")
const MapIssues = preload("res://editor/map_issues.gd")
const MapAssets = preload("res://editor/map_assets.gd")
const MapTheme = preload("res://editor/map_theme.gd")
const NumberBox = preload("res://editor/number_box.gd")

const TOOLS := [["Select", "Q"], ["Move", "W"], ["Turn", "E"], ["Size", "R"], ["Measure", "M"]]
const KEYS := [
	["Look around", "Hold right mouse"], ["Fly, while looking", "W A S D, E up, Q down, Shift faster, wheel sets speed"],
	["Slide the view", "Hold middle mouse"], ["Circle the selection", "Alt and middle mouse"], ["Closer or farther", "Wheel"],
	["Go to the selection", "F"], ["Plan from above", "T"], ["As the game shows it", "V"], ["Markers", "B"], ["Menus", "Tab"],
	["", ""],
	["Select", "Click. Shift or Ctrl adds"], ["Select in a box", "Drag from something not selected"], ["Select a group", "Double-click"],
	["Select what is behind", "Alt click"], ["Select everything alike", "G"], ["Select everything", "Ctrl A"],
	["Hide, hide the rest, show all", "H, Shift H, Alt H"],
	["", ""],
	["Move level", "Drag the selection"], ["Move up and down", "Ctrl drag"], ["Copy", "Alt drag"], ["Push or pull a face", "Shift drag it"],
	["Nudge", "Arrows, Page Up, Page Down"], ["Turn", ", and ."], ["Drop to the ground", "End"], ["Grid size", "[ and ]"], ["Own sides or the map's", "X"],
	["Stand an end on what is under it", "Shift drag the end"],
	["", ""],
	["Find a piece to add", "Space"], ["Take a copy in hand", "C"], ["Copy again, with the same step", "Ctrl D"], ["Group", "Ctrl G"],
	["Copy, cut, paste", "Ctrl C, X, V. Ctrl Shift V pastes in place"], ["Undo, redo", "Ctrl Z, Ctrl Y"], ["Save", "Ctrl S"],
	["Play from here", "F5"], ["With the machines", "Shift F5"], ["Without a run", "Ctrl F5"],
]
const LOOKS := [["haze", "Haze"], ["density", "Haze density"], ["ambient", "Shade colour"], ["ambient_energy", "Shade light"],
	["sun_tint", "Sun colour"], ["sun_energy", "Sun light"], ["sun_pitch", "Sun height"], ["sun_yaw", "Sun direction"]]

# The sizes have changed. Rows wait for this, so that they never go by the old
# size of the window.
signal fitted

# Saving over a file that changed on disk was agreed to.
var overwriting := false

# The editor. Left untyped, because its script loads this one.
var ed
var _unit := 1.0
var _sized: Array[Callable] = []
var _due := false
var _issues_due := false
var _field := Control.new()
var _sides: Array[Control] = []
var _maps := OptionButton.new()
var _tools: Array[Button] = []
var _grid := OptionButton.new()
var _angle := OptionButton.new()
var _own: Button
var _undo: Button
var _redo: Button
var _save: Button
var _fight: Button
var _view := MenuButton.new()
var _left := TabContainer.new()
var _right := TabContainer.new()
var _said := Label.new()
var _cost := Label.new()
var _bar := HBoxContainer.new()
var _bar_words := Label.new()
var _bar_buttons := HBoxContainer.new()
var _sheet := PanelContainer.new()

var _search := LineEdit.new()
var _into := OptionButton.new()
var _palette := VBoxContainer.new()
var _tiles: Dictionary[String, Button] = {}
var _swapping := false
var _swap_note := Label.new()

var _group_list := VBoxContainer.new()
var _group_box := VBoxContainer.new()
var _group_rows: Array[NumberBox] = []
var _group_name := LineEdit.new()
var _group_mirror := OptionButton.new()
var _group_mark := []

var _piece_box := VBoxContainer.new()
var _piece_mark := ""
var _piece_fresh: Array[Callable] = []

var _way := "Line"
var _way_buttons: Dictionary[String, Button] = {}
var _way_hint := Label.new()
var _way_box := VBoxContainer.new()
var _way_options: Dictionary[String, Dictionary] = {}
var _way_dice := 1
var _way_apply: Button
var _way_throw: Button
# The last arrangement is still open, so its numbers can be tried out.
var _way_live := false

var _look_fresh: Array[Callable] = []
var _issue_list := ItemList.new()
var _issue_head := Label.new()
var _issues: Array[Dictionary] = []

func _init(editor) -> void:
	ed = editor

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = Theme.new()
	add_child(_field)
	_field.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_field.gui_input.connect(func(event: InputEvent) -> void: ed.field_input(event))
	var all := VBoxContainer.new()
	all.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(all)
	all.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	all.add_theme_constant_override("separation", 0)
	_build_top(all)
	var middle := HBoxContainer.new()
	middle.mouse_filter = MOUSE_FILTER_IGNORE
	middle.size_flags_vertical = SIZE_EXPAND_FILL
	all.add_child(middle)
	_left.name = "Left"
	_side(middle, _left, 300)
	var gap := Control.new()
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.add_child(gap)
	_side(middle, _right, 312)
	_build_foot(all)
	_build_add(_page(_left, "Add"))
	_build_groups(_page(_left, "Groups"))
	_build_piece(_page(_right, "Piece"))
	_build_arrange(_page(_right, "Arrange"))
	_build_map(_page(_right, "Map"))
	_build_keys()
	resized.connect(_layout)
	_layout()

# --- Sizes ---------------------------------------------------------------

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

func _fit(apply: Callable) -> void:
	_sized.append(apply)

func _layout() -> void:
	_unit = clampf(minf(size.x / 1440.0, size.y / 810.0), 0.72, 3.0)
	ed.gizmo.unit = _unit
	theme.merge_with(MapTheme.make(_unit))
	# Rows that came and went leave nothing behind to size.
	_sized.assign(_sized.filter(func(apply: Callable) -> bool: return apply.is_valid()))
	for apply in _sized:
		apply.call()
	fitted.emit()

# --- Building blocks -----------------------------------------------------

func _side(parent: Control, tabs: TabContainer, wide: float) -> void:
	var back := PanelContainer.new()
	parent.add_child(back)
	back.add_child(tabs)
	_fit(func() -> void: back.custom_minimum_size.x = _px(wide))
	tabs.get_tab_bar().focus_mode = FOCUS_NONE
	tabs.tab_changed.connect(func(_index: int) -> void: refresh())
	_sides.append(back)

func _page(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var edge := MarginContainer.new()
	edge.size_flags_horizontal = SIZE_EXPAND_FILL
	edge.size_flags_vertical = SIZE_EXPAND_FILL
	# Clear of the scroll bar.
	_fit(func() -> void: edge.add_theme_constant_override("margin_right", _px(6)))
	scroll.add_child(edge)
	var column := VBoxContainer.new()
	edge.add_child(column)
	return column

func _button(parent: Control, words: String, hint: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = words
	button.tooltip_text = hint
	button.focus_mode = FOCUS_NONE
	if primary:
		button.theme_type_variation = "Primary"
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _words(parent: Control, words: String, quiet := false) -> Label:
	var label := Label.new()
	label.text = words
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if quiet:
		label.add_theme_color_override("font_color", Pause.MUTED)
	parent.add_child(label)
	return label

func _heading(parent: Control, words: String) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", Pause.DISPLAY)
	label.clip_text = true
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(label)
	var apply := func() -> void: label.add_theme_font_size_override("font_size", _px(20))
	_fit_with(label, apply)
	return label

# Size something that may go away again.
func _fit_with(thing: Control, apply: Callable) -> void:
	apply.call()
	fitted.connect(apply)
	thing.tree_exiting.connect(func() -> void:
		if fitted.is_connected(apply):
			fitted.disconnect(apply))

func _row(parent: Control, title: String, hint := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.name = "Title"
	label.text = title
	label.clip_text = true
	label.tooltip_text = hint
	label.mouse_filter = MOUSE_FILTER_STOP if hint != "" else MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", Pause.MUTED)
	row.add_child(label)
	_fit_with(row, func() -> void: label.custom_minimum_size.x = _px(112))
	return row

func _choice(parent: Control, items: Array, picked: Callable) -> OptionButton:
	var list := OptionButton.new()
	_fill_choice(list, items)
	list.item_selected.connect(picked)
	parent.add_child(list)
	return list

func _fill_choice(list: OptionButton, items: Array) -> void:
	list.clear()
	list.focus_mode = FOCUS_NONE
	list.clip_text = true
	list.fit_to_longest_item = false
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	for item: Variant in items:
		list.add_item(str(item))

func _switch(parent: Control, changed: Callable) -> CheckButton:
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(gap)
	var button := CheckButton.new()
	button.focus_mode = FOCUS_NONE
	button.toggled.connect(changed)
	parent.add_child(button)
	return button

func _number(parent: Control, read: Callable, write: Callable, step := 0.05, whole := false) -> NumberBox:
	var box := NumberBox.new()
	box.read = read
	box.write = write
	box.step = step
	box.whole = whole
	parent.add_child(box)
	return box

# A box for each of x, y and z, with a letter to drag.
func _three(parent: Control, make: Callable) -> Array[NumberBox]:
	var out: Array[NumberBox] = []
	var row := HBoxContainer.new()
	parent.add_child(row)
	for axis in 3:
		var letter := Label.new()
		letter.text = MapMath.AXES[axis]
		letter.add_theme_color_override("font_color", MapGizmo.AXIS_TINTS[axis])
		row.add_child(letter)
		var box: NumberBox = make.call(row, axis)
		box.pull_with(letter)
		out.append(box)
	return out

static func _clear(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

# --- Along the top -------------------------------------------------------

func _build_top(parent: Control) -> void:
	var back := PanelContainer.new()
	parent.add_child(back)
	var row := HFlowContainer.new()
	back.add_child(row)
	_fill_choice(_maps, MapFile.PLACES.keys())
	_maps.size_flags_horizontal = SIZE_FILL
	_maps.item_selected.connect(func(index: int) -> void: ed.load_map(_maps.get_item_text(index)))
	_fit(func() -> void: _maps.custom_minimum_size.x = _px(156))
	row.add_child(_maps)
	for i in TOOLS.size():
		var tool := _button(row, TOOLS[i][0], "%s    %s" % [TOOLS[i][0], TOOLS[i][1]], func() -> void: ed.set_tool(i))
		tool.toggle_mode = true
		_tools.append(tool)
	_fill_choice(_grid, ed.GRIDS.map(func(step: float) -> String: return "Grid  off" if step == 0.0 else "Grid  %s m" % _short(step)))
	_grid.size_flags_horizontal = SIZE_FILL
	_grid.tooltip_text = "Grid    [ and ]"
	_grid.item_selected.connect(func(index: int) -> void:
		ed.gizmo.grid = ed.GRIDS[index]
		refresh())
	_fit(func() -> void: _grid.custom_minimum_size.x = _px(124))
	row.add_child(_grid)
	_fill_choice(_angle, ed.ANGLES.map(func(step: float) -> String: return "Turn  free" if step == 0.0 else "Turn  %s\u00b0" % _short(step)))
	_angle.size_flags_horizontal = SIZE_FILL
	_angle.item_selected.connect(func(index: int) -> void: ed.gizmo.angle = ed.ANGLES[index])
	_fit(func() -> void: _angle.custom_minimum_size.x = _px(124))
	row.add_child(_angle)
	_own = _button(row, "Own sides", "Move along the piece's own sides    X", func() -> void:
		ed.gizmo.own_axes = not ed.gizmo.own_axes
		refresh())
	_own.toggle_mode = true
	_view.text = "View"
	_view.flat = false
	_view.focus_mode = FOCUS_NONE
	row.add_child(_view)
	var popup := _view.get_popup()
	for words: String in ["As the game shows it    V", "Markers    B", "Plan from above    T", "Show everything    Alt H"]:
		popup.add_check_item(words)
	popup.set_item_as_checkable(3, false)
	popup.index_pressed.connect(func(index: int) -> void: ed._key(_press([KEY_V, KEY_B, KEY_T, KEY_H][index], index == 3)))
	_undo = _button(row, "Undo", "Undo    Ctrl Z", func() -> void: ed.undo())
	_redo = _button(row, "Redo", "Redo    Ctrl Y", func() -> void: ed.redo())
	_save = _button(row, "Save", "Save    Ctrl S", func() -> void: ed.save())
	_button(row, "Play", "Play from here    F5", func() -> void: ed.leave("play"), true)
	_fight = _button(row, "Fight", "Play from here, with the machines    Shift F5", func() -> void: ed.leave("fight"))
	_button(row, "Keys", "Every key and click    F1", toggle_keys)
	_button(row, "Leave", "Go back to where you were. Unsaved changes stay open", func() -> void: ed.leave("back"))

static func _press(code: Key, alt := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.alt_pressed = alt
	event.pressed = true
	return event

static func _short(number: float) -> String:
	return ("%.2f" % number).rstrip("0").rstrip(".")

func _build_foot(parent: Control) -> void:
	# A question that can wait, such as edits left over from last time.
	var ask := PanelContainer.new()
	parent.add_child(ask)
	_bar.name = "Ask"
	ask.add_child(_bar)
	_bar_words.size_flags_horizontal = SIZE_EXPAND_FILL
	_bar_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bar.add_child(_bar_words)
	_bar.add_child(_bar_buttons)
	ask.hide()
	var back := PanelContainer.new()
	parent.add_child(back)
	var row := HBoxContainer.new()
	back.add_child(row)
	_said.size_flags_horizontal = SIZE_EXPAND_FILL
	_said.clip_text = true
	row.add_child(_said)
	_cost.add_theme_color_override("font_color", Pause.MUTED)
	row.add_child(_cost)

func say(words: String) -> void:
	_said.text = words

func _question(words: String, answers: Array) -> void:
	_bar_words.text = words
	_clear(_bar_buttons)
	for answer: Array in answers:
		_button(_bar_buttons, answer[0], "", func() -> void:
			_bar.get_parent().hide()
			answer[1].call())
	_bar.get_parent().show()

func offer_recovery() -> void:
	_question("There are unsaved edits to this map from last time.", [
		["Use them", func() -> void:
			var kept: MapFile = ed.work.recovered()
			if kept:
				ed.work.take_in(kept, "Recover")],
		["Throw them away", func() -> void: ed.work.forget_recovery()],
	])

func offer_reload() -> void:
	_question("The file of this map has changed on disk, and you have changes of your own.", [
		["Load the file", func() -> void: ed.reload()],
		["Save mine over it", func() -> void:
			overwriting = true
			ed.save()],
		["Not now", func() -> void: pass],
	])

func _build_keys() -> void:
	add_child(_sheet)
	_sheet.hide()
	_sheet.set_anchors_preset(PRESET_CENTER)
	_sheet.grow_horizontal = GROW_DIRECTION_BOTH
	_sheet.grow_vertical = GROW_DIRECTION_BOTH
	var columns := HBoxContainer.new()
	_fit(func() -> void: columns.add_theme_constant_override("separation", _px(34)))
	_sheet.add_child(columns)
	var grid: GridContainer
	for line: Array in KEYS:
		if grid == null or (line[0] == "" and grid.get_child_count() > 30):
			grid = GridContainer.new()
			grid.columns = 2
			_fit(func() -> void: grid.add_theme_constant_override("h_separation", _px(18)))
			columns.add_child(grid)
			if line[0] == "":
				continue
		for i in 2:
			var label := Label.new()
			label.text = line[i]
			if i == 0:
				label.add_theme_color_override("font_color", Pause.MUTED)
			grid.add_child(label)

func toggle_keys() -> void:
	_sheet.visible = not _sheet.visible

func toggle_sides() -> void:
	for side in _sides:
		side.visible = not side.visible

# Close what is in front. Returns whether there was anything.
func close_top() -> bool:
	if _sheet.visible:
		_sheet.hide()
		return true
	if _swapping:
		_set_swapping(false)
		return true
	return false

func drop_focus() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus:
		focus.release_focus()

# --- Add -----------------------------------------------------------------

func _build_add(page: VBoxContainer) -> void:
	_search.placeholder_text = "Find    Space"
	_search.text_changed.connect(func(_words_now: String) -> void: _filter())
	_search.text_submitted.connect(func(_words_now: String) -> void: _take_first())
	page.add_child(_search)
	var row := _row(page, "Goes into", "New pieces join this group. In a group that repeats, every copy gets one.")
	_fill_choice(_into, [])
	_into.item_selected.connect(func(index: int) -> void:
		ed.work.into = "" if index == 0 else _into.get_item_text(index)
		refresh())
	row.add_child(_into)
	_swap_note = _words(page, "Pick what to swap the selection for. Esc goes back.")
	_swap_note.add_theme_color_override("font_color", MapGizmo.MapView.PICKED)
	_swap_note.hide()
	page.add_child(_palette)
	ed.assets.pictured.connect(func(key: String, picture: Texture2D) -> void:
		if _tiles.has(key):
			_tiles[key].icon = picture)
	refresh_palette()

func refresh_palette() -> void:
	_clear(_palette)
	_tiles.clear()
	for family: String in Pieces.FAMILIES:
		var grid := _family(family)
		for kind: String in Pieces.KINDS:
			if Pieces.KINDS[kind].family == family and kind != "model":
				_tile(grid, kind, Pieces.KINDS[kind].name, Pieces.KINDS[kind].hint, func() -> void: _choose(kind, {}))
	var models := MapAssets.models()
	var shelf := _family("Models")
	for path in models:
		_tile(shelf, path, path.get_file().get_basename(), path, func() -> void: _choose("model", {"path": path}))
	if models.is_empty():
		_words(shelf.get_parent(), "Drop a .glb file on the window to add a model.", true)
	var parts := MapAssets.parts()
	var kept := _family("Saved parts")
	for path in parts:
		_tile(kept, path, path.get_file().get_basename(), "A saved part", func() -> void:
			_set_swapping(false)
			ed.hold(MapAssets.read_part(path), path.get_file().get_basename()))
	if parts.is_empty():
		_words(kept.get_parent(), "Select some pieces and use Save as part to keep them here.", true)
	_filter()

func _family(title: String) -> GridContainer:
	var section := VBoxContainer.new()
	_palette.add_child(section)
	_heading(section, title)
	var grid := GridContainer.new()
	grid.columns = 3
	section.add_child(grid)
	return grid

func _tile(grid: GridContainer, key: String, title: String, hint: String, action: Callable) -> void:
	var tile := _button(grid, title, "%s\n%s" % [title, hint], action)
	tile.theme_type_variation = "Tile"
	tile.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	tile.expand_icon = true
	tile.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tile.clip_text = true
	tile.size_flags_horizontal = SIZE_EXPAND_FILL
	_fit_with(tile, func() -> void:
		tile.custom_minimum_size = Vector2(_px(78), _px(76))
		tile.add_theme_font_size_override("font_size", maxi(9, _px(11.5)))
		tile.add_theme_constant_override("icon_max_width", _px(74)))
	_tiles[key] = tile
	if ed.assets.pictures.has(key):
		tile.icon = ed.assets.pictures[key]
	else:
		ed.assets.want(key)

func _choose(kind: String, fields: Dictionary) -> void:
	if _swapping:
		_set_swapping(false)
		ed.swap(kind, fields)
	else:
		ed.hold_kind(kind, fields)

func _filter() -> void:
	var words := _search.text.strip_edges().to_lower()
	for section in _palette.get_children():
		var grid := section.get_child(1)
		var any := false
		for tile: Button in grid.get_children():
			# The name, the family or the hint will do.
			tile.visible = words == "" or words in tile.tooltip_text.to_lower() or words in section.get_child(0).text.to_lower()
			any = any or tile.visible
		section.visible = any or words == ""

func _take_first() -> void:
	for section in _palette.get_children():
		for tile: Button in section.get_child(1).get_children():
			if tile.visible:
				_search.release_focus()
				tile.pressed.emit()
				return

func find_piece() -> void:
	for side in _sides:
		side.show()
	_left.current_tab = 0
	_search.grab_focus()
	_search.select_all()

func _set_swapping(on: bool) -> void:
	_swapping = on
	_swap_note.visible = on
	if on:
		find_piece()
		_search.release_focus()

# --- Groups --------------------------------------------------------------

func _build_groups(page: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	page.add_child(row)
	_button(row, "New", "An empty group", func() -> void:
		ed.work.change("New group", func() -> void: ed.work.into = ed.work.new_group("Group"))
		refresh())
	_button(row, "From selection", "Move the selection into a group of its own    Ctrl G", func() -> void: ed.group_selection())
	page.add_child(_group_list)
	page.add_child(_group_box)
	_heading(_group_box, "Group")
	var name_row := _row(_group_box, "Name")
	_group_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_group_name.text_submitted.connect(func(_text: String) -> void: _group_name.release_focus())
	_group_name.focus_exited.connect(func() -> void:
		var words := _group_name.text.strip_edges()
		if words != "" and words != ed.work.into and ed.work.into != "":
			ed.work.change("Rename", func() -> void: ed.work.set_group(ed.work.into, "name", words)))
	name_row.add_child(_group_name)
	_words(_group_box, "Copies follow whatever changes in the group.", true)
	_group_number(_row(_group_box, "Copies", "How many there are, with the first one."), "count", -1, 1.0, true)
	_group_number(_row(_group_box, "Turn each", "Degrees each copy turns past the one before, around the point below."), "turn", -1, 1.0)
	_words(_group_box, "Step each", true)
	_group_rows.append_array(_three(_group_box, func(parent: Control, axis: int) -> NumberBox: return _group_number(parent, "step", axis, 0.5)))
	_words(_group_box, "Around", true)
	_group_rows.append_array(_three(_group_box, func(parent: Control, axis: int) -> NumberBox: return _group_number(parent, "about", axis, 0.5)))
	var mirror := _row(_group_box, "Mirror", "A reflection of every copy, across the point above.")
	_group_mirror = _choice(mirror, ["None", "Left to right (X)", "Front to back (Z)"], func(index: int) -> void:
		ed.work.change("Mirror", func() -> void: ed.work.set_group(ed.work.into, "mirror", ["", "x", "z"][index])))
	var actions := HFlowContainer.new()
	_group_box.add_child(actions)
	_button(actions, "Move selection here", "The selected pieces join this group", func() -> void:
		ed.work.change("Move to group", func() -> void: ed.work.regroup(ed.work.into)))
	_button(actions, "Make copies real", "Each copy becomes pieces of its own, free to change", func() -> void:
		ed.work.change("Make copies real", func() -> void: ed.work.unroll(ed.work.into)))
	_button(actions, "Delete group", "And everything in it", func() -> void:
		ed.work.change("Delete group", func() -> void: ed.work.delete_group(ed.work.into)))

func _group_now() -> Dictionary:
	var index: int = ed.work.file.group_at(ed.work.into)
	return ed.work.file.groups[index] if index >= 0 else MapFile.GROUP

func _group_number(parent: Control, key: String, part: int, step := 0.05, whole := false) -> NumberBox:
	var read := func() -> float:
		var value: Variant = _group_now()[key]
		return value[part] if part >= 0 else float(value)
	var write := func(sum: Callable) -> void:
		_do("Change group", func() -> void:
			var value: Variant = _group_now()[key]
			var out: float = sum.call(read.call(), {"kind": "", "at": Vector3.ZERO, "yaw": 0.0}, 0, 1)
			if part >= 0:
				value[part] = out
			elif whole:
				value = clampi(roundi(out), 1, 200)
			else:
				value = out
			ed.work.set_group(ed.work.into, key, value))
	var box := _number(parent, read, write, step, whole)
	_holds(box, "Change group")
	if part < 0:
		box.pull_with(parent.get_node("Title"))
		_group_rows.append(box)
	return box

# Run a change as its own step, or as part of the one being dragged.
func _do(sort: String, action: Callable) -> void:
	if ed.work.in_step() and not _way_live:
		action.call()
		ed.work.changed.emit()
	else:
		settle_way()
		ed.work.change(sort, action, true)

# While its label is dragged, a box keeps one step open.
func _holds(box: NumberBox, sort: String) -> void:
	box.hold = func() -> void:
		settle_way()
		ed.work.begin(sort)
	box.again = func() -> void: ed.work.again()
	box.let_go = func() -> void: ed.work.finish()

func show_group(name_of: String) -> void:
	ed.work.into = name_of
	_left.current_tab = 1
	refresh()

func _refresh_groups() -> void:
	var work: MapWork = ed.work
	var mark := [work.into, work.hidden.duplicate(), work.locked.duplicate(), work.version, work.chosen.size()]
	if mark == _group_mark:
		return
	_group_mark = mark
	var counts: Dictionary[String, int] = {}
	for piece in work.file.pieces:
		counts[piece.group] = counts.get(piece.group, 0) + 1
	_clear(_group_list)
	for group in work.file.groups:
		var title: String = group.name
		var row := HBoxContainer.new()
		_group_list.add_child(row)
		var copies := MapFile.copies(group)
		var button := _button(row, "%s   %d%s" % [title, counts.get(title, 0), "  \u00d7%d" % copies if copies > 1 else ""], "Select everything in it, and add new pieces to it",
			func() -> void:
				work.into = title
				work.choose_group(title)
				refresh())
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.toggle_mode = true
		button.set_pressed_no_signal(title == work.into)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		for pair: Array in [["Hide", work.hidden, "Out of sight, here in the editor only"], ["Lock", work.locked, "Clicks go through it"]]:
			var toggle := _button(row, pair[0], pair[2], func() -> void:
				if not pair[1].erase(title):
					pair[1][title] = true
					for piece in work.file.pieces:
						if piece.group == title:
							work.chosen.erase(piece.id)
				work.changed.emit())
			toggle.toggle_mode = true
			toggle.set_pressed_no_signal(pair[1].has(title))
	_group_box.visible = work.file.group_at(work.into) >= 0
	if _group_box.visible:
		if not _group_name.has_focus():
			_group_name.text = work.into
		_group_mirror.select(["", "x", "z"].find(_group_now().mirror))

# --- Piece ---------------------------------------------------------------

func _build_piece(page: VBoxContainer) -> void:
	page.add_child(_piece_box)

func _refresh_piece() -> void:
	var picked: Array[Dictionary] = ed.work.selection()
	var kinds: Array[String] = []
	for piece in picked:
		if piece.kind not in kinds:
			kinds.append(piece.kind)
	var mark := "%s %d" % [kinds, mini(picked.size(), 2)]
	if mark != _piece_mark:
		_piece_mark = mark
		_piece_fresh.clear()
		_clear(_piece_box)
		if picked.is_empty():
			_heading(_piece_box, "Nothing selected")
			_words(_piece_box, "Click a piece to change it. Double-click one for its whole group.", true)
			return
		_build_rows(picked, kinds)
	for fresh in _piece_fresh:
		fresh.call()

func _build_rows(picked: Array[Dictionary], kinds: Array[String]) -> void:
	var title := _heading(_piece_box, "")
	_piece_fresh.append(func() -> void:
		var many: int = ed.work.chosen.size()
		title.text = Pieces.title(ed.work.active()) if many == 1 else ("%d of %s" % [many, Pieces.title(ed.work.active())] if kinds.size() == 1 else "%d pieces" % many))
	if kinds.size() == 1 and Pieces.known(picked[0]):
		_words(_piece_box, Pieces.KINDS[kinds[0]].hint, true)
	var actions := HFlowContainer.new()
	_piece_box.add_child(actions)
	_button(actions, "Swap", "Turn these into another kind, in the same place and size", func() -> void: _set_swapping(true))
	_button(actions, "Select alike", "Everything of this kind and colour    G", func() -> void: ed.work.choose_alike())
	_button(actions, "To ground", "Drop onto what is below    End", func() -> void: ed.drop_to_ground())
	_button(actions, "Save as part", "Keep these under Add, to use on any map", _name_part)
	if picked.any(func(piece: Dictionary) -> bool: return not Pieces.known(piece)):
		return
	var spans := picked.all(func(piece: Dictionary) -> bool: return piece.has("to"))
	_words(_piece_box, "From" if spans else "At", true)
	_vector("at", 3)
	if spans:
		_words(_piece_box, "To", true)
		_vector("to", 3)
	if not spans or kinds == ["retry"]:
		_single("yaw", "Turn", "Degrees, turning left.", 1.0)
	for key: String in Pieces.KINDS[kinds[0]].fields:
		if kinds.all(func(kind: String) -> bool: return Pieces.KINDS[kind].fields.has(key) and typeof(Pieces.KINDS[kind].fields[key]) == typeof(Pieces.KINDS[kinds[0]].fields[key])):
			_field_row(key, Pieces.KINDS[kinds[0]].fields[key])
	var group := _row(_piece_box, "Group")
	var list := _choice(group, [], func(index: int) -> void:
		var to: String = ed.work.file.groups[index].name
		ed.work.change("Move to group", func() -> void: ed.work.regroup(to)))
	_piece_fresh.append(func() -> void:
		var names: Array = ed.work.file.groups.map(func(each: Dictionary) -> String: return each.name)
		_fill_choice(list, names)
		var mine: String = ed.work.active().group
		list.select(names.find(mine) if ed.work.selection().all(func(piece: Dictionary) -> bool: return piece.group == mine) else -1))

func _name_part() -> void:
	var line := LineEdit.new()
	line.placeholder_text = "Name of the part, then Enter"
	_piece_box.add_child(line)
	_piece_box.move_child(line, _piece_box.get_child_count() - 1 if _piece_box.get_child_count() < 4 else 3)
	line.grab_focus()
	line.text_submitted.connect(func(words: String) -> void:
		var trouble := MapAssets.save_part(words, ed.work.selection())
		say(trouble if trouble != "" else "Saved %s. It is under Add, Saved parts" % words)
		ed.assets.pictures.erase(MapAssets.PARTS.path_join(words.strip_edges().validate_filename() + ".json"))
		refresh_palette()
		line.release_focus())
	line.focus_exited.connect(line.queue_free)

# One number of every selected piece.
func _piece_number(parent: Control, key: String, part: int, step := 0.05, whole := false) -> NumberBox:
	var sort := "Change %s" % str(Pieces.FIELDS.get(key, {}).get("name", {"at": "place", "to": "end", "yaw": "turn"}.get(key, key))).to_lower()
	var read := func() -> float:
		var out := NAN
		for piece: Dictionary in ed.work.selection():
			var value := MapMath.value_of(piece, key, part)
			if not is_nan(out) and absf(out - value) > 0.0005:
				return NAN
			out = value
		return out
	var write := func(sum: Callable) -> void:
		_do(sort, func() -> void:
			var picked: Array[Dictionary] = ed.work.selection()
			for i in picked.size():
				var value := MapMath.value_of(picked[i], key, part)
				if not is_nan(value):
					ed.work.put(MapMath.with_value(picked[i], key, part, sum.call(value, picked[i], i, picked.size()))))
	var box := _number(parent, read, write, step, whole)
	_holds(box, sort)
	_piece_fresh.append(box.refresh)
	return box

func _vector(key: String, parts: int) -> void:
	if parts == 3:
		_three(_piece_box, func(parent: Control, axis: int) -> NumberBox: return _piece_number(parent, key, axis))
		return
	var row := HBoxContainer.new()
	_piece_box.add_child(row)
	for part in parts:
		var letter := Label.new()
		letter.text = ["Wide", "Tall"][part]
		letter.add_theme_color_override("font_color", Pause.MUTED)
		row.add_child(letter)
		_piece_number(row, key, part).pull_with(letter)

func _single(key: String, title: String, hint: String, step := 0.05, whole := false) -> void:
	var row := _row(_piece_box, title, hint)
	_piece_number(row, key, -1, step, whole).pull_with(row.get_node("Title"))

# The value every selected piece has, or null if they differ.
func _shared(key: String) -> Variant:
	var out: Variant = null
	for piece: Dictionary in ed.work.selection():
		var value: Variant = Pieces.field(piece, key)
		if out != null and value != out:
			return null
		out = value
	return out

func _set_field(key: String, value: Variant, merge := false) -> void:
	settle_way()
	ed.edit_each("Change %s" % str(Pieces.FIELDS[key].name).to_lower(), func(piece: Dictionary) -> Dictionary:
		var after := piece.duplicate()
		after[key] = value
		return after, merge)

func _field_row(key: String, usual: Variant) -> void:
	var about: Dictionary = Pieces.FIELDS[key]
	var hint: String = about.get("hint", "")
	match typeof(usual):
		TYPE_VECTOR3:
			_words(_piece_box, about.name, true)
			_vector(key, 3)
		TYPE_VECTOR2:
			_words(_piece_box, about.name, true)
			_vector(key, 2)
		TYPE_FLOAT:
			_single(key, about.name, hint, 0.001 if key == "scale" and usual < 0.1 else 0.05)
		TYPE_INT:
			if about.has("choices"):
				var list := _choice(_row(_piece_box, about.name, hint), about.choices, func(index: int) -> void: _set_field(key, index))
				_piece_fresh.append(func() -> void:
					var now: Variant = _shared(key)
					list.select(now if now != null else -1))
			else:
				_single(key, about.name, hint, 1.0, true)
		TYPE_BOOL:
			var button := _switch(_row(_piece_box, about.name, hint), func(on: bool) -> void: _set_field(key, on))
			_piece_fresh.append(func() -> void: button.set_pressed_no_signal(_shared(key) == true))
		TYPE_COLOR: _colour_row(key, about.name, hint)
		TYPE_STRING:
			if key == "path":
				var list := _choice(_row(_piece_box, about.name, hint), MapAssets.models().map(func(path: String) -> String: return path.get_file()),
					func(index: int) -> void: _set_field(key, MapAssets.models()[index]))
				_piece_fresh.append(func() -> void: list.select(MapAssets.models().find(str(_shared(key)))))
				return
			var line := LineEdit.new()
			line.size_flags_horizontal = SIZE_EXPAND_FILL
			_row(_piece_box, about.name, hint).add_child(line)
			line.text_submitted.connect(func(_words_now: String) -> void: line.release_focus())
			line.focus_exited.connect(func() -> void:
				if line.text != str(_shared(key)):
					_set_field(key, line.text))
			_piece_fresh.append(func() -> void:
				if not line.has_focus():
					line.text = str(_shared(key)) if _shared(key) != null else "")

# A picker, and the colours the map already uses.
func _colour_row(key: String, title: String, hint: String) -> void:
	var button := _picker(_row(_piece_box, title, hint), func(tint: Color) -> void: _set_field(key, tint, true))
	_piece_fresh.append(func() -> void:
		var now: Variant = _shared(key)
		if now != null and not button.get_popup().visible:
			button.color = now)
	var used := HFlowContainer.new()
	_piece_box.add_child(used)
	for tint in _colours(key):
		var chip := ColorRect.new()
		chip.color = tint
		chip.tooltip_text = "#" + tint.to_html(false)
		chip.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		_fit_with(chip, func() -> void: chip.custom_minimum_size = Vector2(_px(20), _px(16)))
		chip.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_set_field(key, tint))
		used.add_child(chip)

func _picker(parent: Control, picked: Callable) -> ColorPickerButton:
	var button := ColorPickerButton.new()
	button.focus_mode = FOCUS_NONE
	button.edit_alpha = false
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.color_changed.connect(picked)
	parent.add_child(button)
	return button

# The colours of this field on the map, the most used first.
func _colours(key: String) -> Array[Color]:
	var counts: Dictionary[Color, int] = {}
	for piece: Dictionary in ed.work.file.pieces:
		if Pieces.known(piece) and Pieces.has_field(piece, key):
			var tint: Color = Pieces.field(piece, key)
			counts[tint] = counts.get(tint, 0) + 1
	var out: Array[Color] = []
	out.assign(counts.keys())
	out.sort_custom(func(a: Color, b: Color) -> bool: return counts[a] > counts[b])
	return out.slice(0, 11)

# --- Arrange -------------------------------------------------------------

func _build_arrange(page: VBoxContainer) -> void:
	var ways := HFlowContainer.new()
	page.add_child(ways)
	for way: String in MapMath.WAYS:
		_way_options[way] = MapMath.options(way)
		var button := _button(ways, way, MapMath.WAYS[way].hint, func() -> void: _show_way(way))
		button.toggle_mode = true
		_way_buttons[way] = button
	_way_hint = _words(page, "", true)
	page.add_child(_way_box)
	var row := HBoxContainer.new()
	page.add_child(row)
	_way_apply = _button(row, "Apply", "Arrange the selection. The numbers stay live until you do something else", apply_way, true)
	_way_throw = _button(row, "Throw again", "The same, with other dice", func() -> void:
		_way_dice = randi() % 100000
		if _way_live:
			_run_way()
		else:
			apply_way())
	_words(page, "After Apply, change the numbers above and watch. Undo takes it all back in one step.", true)
	_show_way(_way)

func _show_way(way: String) -> void:
	settle_way()
	_way = way
	for each: String in _way_buttons:
		_way_buttons[each].set_pressed_no_signal(each == way)
	_way_hint.text = MapMath.WAYS[way].hint
	_way_throw.visible = way in MapMath.RANDOM
	_clear(_way_box)
	var options := _way_options[way]
	for key: String in options:
		var usual: Variant = MapMath.WAYS[way].options[key]
		if usual is Array:
			var list := _choice(_row(_way_box, key), usual, func(index: int) -> void: _set_option(key, index))
			list.select(options[key])
		elif usual is bool:
			_switch(_row(_way_box, key), func(on: bool) -> void: _set_option(key, on)).set_pressed_no_signal(options[key])
		elif usual is String:
			var line := LineEdit.new()
			line.size_flags_horizontal = SIZE_EXPAND_FILL
			line.text = options[key]
			line.placeholder_text = {"X": "x + 2*sin(i)", "Y": "t*10", "Turn": "i*15"}.get(key, "")
			_row(_way_box, key).add_child(line)
			line.text_submitted.connect(func(_words_now: String) -> void: line.release_focus())
			line.focus_exited.connect(func() -> void:
				if line.text != options[key]:
					_set_option(key, line.text))
		elif usual is Vector3:
			_words(_way_box, key, true)
			_three(_way_box, func(parent: Control, axis: int) -> NumberBox: return _option_number(parent, key, axis))
		else:
			var row := _row(_way_box, key)
			_option_number(row, key, -1).pull_with(row.get_node("Title"))

func _option_number(parent: Control, key: String, part: int) -> NumberBox:
	var options := _way_options[_way]
	var whole: bool = options[key] is int
	var read := func() -> float: return options[key][part] if part >= 0 else float(options[key])
	var box := _number(parent, read, func(sum: Callable) -> void:
		var out: float = sum.call(read.call(), {"kind": "", "at": Vector3.ZERO, "yaw": 0.0}, 0, 1)
		if part >= 0:
			var value: Vector3 = options[key]
			value[part] = out
			_set_option(key, value)
		else:
			_set_option(key, roundi(out) if whole else out), 0.25, whole)
	box.refresh()
	box.set_meta("option", true)
	return box

func _set_option(key: String, value: Variant) -> void:
	_way_options[_way][key] = value
	for box in _way_box.find_children("*", "LineEdit", true, false):
		if box is NumberBox:
			box.refresh()
	if _way_live and ed.work.in_step():
		_run_way()

func apply_way() -> void:
	settle_way()
	if ed.work.chosen.is_empty():
		say("Select something to arrange first")
		return
	if _way == "Between" and ed.work.chosen.size() < 2:
		say("Select two pieces to fill the way between")
		return
	ed.work.begin(_way)
	_way_live = true
	_run_way()

func _run_way() -> void:
	ed.work.again()
	ed.arrange(_way, _way_options[_way], _way_dice)
	say("%s: %d selected" % [_way, ed.work.chosen.size()])
	refresh()

# Keep the last arrangement as it is.
func settle_way() -> void:
	if not _way_live:
		return
	_way_live = false
	ed.work.finish()

# --- Map -----------------------------------------------------------------

func _build_map(page: VBoxContainer) -> void:
	_issue_head = _heading(page, "Worth a look")
	_issue_list.focus_mode = FOCUS_NONE
	_issue_list.auto_height = true
	_issue_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_issue_list.item_selected.connect(func(index: int) -> void:
		var ids: Array = _issues[index].ids
		if not ids.is_empty():
			ed.work.choose(ids)
			ed.focus())
	page.add_child(_issue_list)
	_heading(page, "Sky and light")
	for pair: Array in LOOKS:
		var key: String = pair[0]
		var row := _row(page, pair[1])
		if key in ["haze", "ambient", "sun_tint"]:
			var button := _picker(row, func(tint: Color) -> void: _set_look(key, tint))
			_look_fresh.append(func() -> void:
				if not button.get_popup().visible:
					button.color = _look_now(key))
			continue
		var fine := 0.0002 if key == "density" else (1.0 if key.begins_with("sun_") and key != "sun_energy" else 0.05)
		var box := _number(row, func() -> float: return _look_now(key), func(sum: Callable) -> void:
			_do("Change light", func() -> void:
				ed.work.file.look[key] = sum.call(_look_now(key), {"kind": "", "at": Vector3.ZERO, "yaw": 0.0}, 0, 1)
				ed.view.refresh_look()), fine)
		_holds(box, "Change light")
		box.again = func() -> void:
			ed.work.again()
			ed.view.refresh_look()
		box.pull_with(row.get_node("Title"))
		_look_fresh.append(box.refresh)
	var actions := HFlowContainer.new()
	page.add_child(actions)
	_button(actions, "Usual light", "Forget the changes above and use what the Space sets", func() -> void:
		ed.work.change("Usual light", func() -> void: ed.work.file.look = {}))
	_button(actions, "Back to saved", "Load the saved map. This can be undone", func() -> void: ed.reload())
	_button(actions, "Open folder", "The map files, and older versions under build/map-history", func() -> void:
		OS.shell_open(ProjectSettings.globalize_path(ed.work.path()).get_base_dir()))

func _look_now(key: String) -> Variant:
	var stage = ed.view.stage
	match key:
		"haze": return stage.atmosphere.background_color
		"density": return stage.atmosphere.fog_density
		"ambient": return stage.atmosphere.ambient_light_color
		"ambient_energy": return stage.atmosphere.ambient_light_energy
		"sun_pitch": return stage.sun.rotation_degrees.x
		"sun_yaw": return stage.sun.rotation_degrees.y
		"sun_tint": return stage.sun.light_color
	return stage.sun.light_energy

func _set_look(key: String, value: Variant) -> void:
	settle_way()
	ed.work.change("Change light", func() -> void: ed.work.file.look[key] = value, true)

func refresh_issues() -> void:
	_issues_due = true
	refresh()

func _find_issues() -> void:
	_issues = MapIssues.find(ed.view)
	_issue_head.text = "Worth a look   %d" % _issues.size() if not _issues.is_empty() else "Nothing wrong found"
	_issue_list.clear()
	for issue in _issues:
		_issue_list.add_item(issue.text)
		_issue_list.set_item_tooltip(-1, issue.text)
	_issue_list.visible = not _issues.is_empty()

# --- Keeping up ----------------------------------------------------------

func open_map() -> void:
	_maps.select(MapFile.PLACES.keys().find(ed.work.place))
	_bar.get_parent().hide()
	_piece_mark = ""
	_group_mark = []
	_way_live = false
	_set_swapping(false)
	say("F1 shows every key. F5 plays from here")
	refresh_issues()

func refresh() -> void:
	_due = true

func _process(_dt: float) -> void:
	if not _due or not is_visible_in_tree() or not ed.is_open:
		return
	_due = false
	if _way_live and not ed.work.in_step():
		_way_live = false
	var work: MapWork = ed.work
	for i in _tools.size():
		_tools[i].set_pressed_no_signal(i == ed.gizmo.tool)
	_grid.select(ed.GRIDS.find(ed.gizmo.grid))
	_angle.select(ed.ANGLES.find(ed.gizmo.angle))
	_own.set_pressed_no_signal(ed.gizmo.own_axes)
	_undo.disabled = not work.can_undo() and not work.in_step()
	_redo.disabled = not work.can_redo()
	_save.text = "Save *" if work.dirty else "Save"
	_fight.visible = work.place != "Practice"
	var popup := _view.get_popup()
	popup.set_item_checked(0, ed.view.as_played)
	popup.set_item_checked(1, ed.view.marks_on)
	popup.set_item_checked(2, ed.from_above())
	var names := ["A new group"]
	for group in work.file.groups:
		names.append(group.name)
	if _into.item_count != names.size() or range(names.size()).any(func(i: int) -> bool: return _into.get_item_text(i) != names[i]):
		_fill_choice(_into, names)
	_into.select(maxi(0, names.find(work.into)))
	_refresh_groups()
	for box in _group_rows:
		box.refresh()
	_refresh_piece()
	for fresh in _look_fresh:
		fresh.call()
	if _issues_due:
		_issues_due = false
		_find_issues()
	var cost: Dictionary = ed.view.budget()
	_cost.text = "%s%d pieces    %d of %d triangles    %d of %d solids" % ["%d selected    " % work.chosen.size() if not work.chosen.is_empty() else "",
		cost.pieces, cost.triangles, MapIssues.TRIANGLES, cost.bodies, MapIssues.BODIES]
	_cost.add_theme_color_override("font_color", MapGizmo.MapView.PICKED if cost.triangles > MapIssues.TRIANGLES or cost.bodies > MapIssues.BODIES else Pause.MUTED)
