extends ColorRect

const Kit = preload("res://art/kit.gd")
const Pause = preload("res://ui/pause.gd")
const Run = preload("res://tools/pilot_run.gd")
const Difficulty = preload("res://tuning/difficulty.gd")
const FOLDER := "user://pilot_runs"
const DESIGN_SIZE := Vector2(1210, 700)

signal back
signal watch(attempt: Run)

var _unit := 1.0
var _sized: Array[Callable] = []
var _panel := VBoxContainer.new()
var _profile := OptionButton.new()
var _imitate := CheckBox.new()
var _weapon := OptionButton.new()
var _tier := OptionButton.new()
var _goal := SpinBox.new()
var _seed := SpinBox.new()
var _save := CheckBox.new()
var _list := ItemList.new()
var _details := Label.new()
var _feedback := Label.new()
var _confirm := ConfirmationDialog.new()
var _start: Button
var _replay: Button
var _copy: Button
var _delete: Button
var _selected := ""
var _pending_delete := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color("080f1df2")
	theme = Theme.new()
	theme.default_font = Pause.TEXT
	theme.set_color("font_color", "Label", Kit.WHITE)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(_panel)
	var header := _row(_panel)
	var title := _heading(header, "AI PILOT", 54)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(header, "Back    Esc", func() -> void: back.emit())
	var columns := _row(_panel)
	_sized.append(func() -> void: columns.add_theme_constant_override("separation", _px(46)))
	var setup := _column(columns, 466)
	_heading(setup, "RUN OPTIONS", 30)
	for profile: String in Run.Skill.PROFILES:
		if profile != Run.Skill.REFERENCE:
			_profile.add_item(profile)
	for tier in Difficulty.MAX_TIER + 1:
		_tier.add_item(Difficulty.label(tier))
	_field(setup, "Pilot skill", _profile)
	_profile.tooltip_text = "Average reacts more slowly. Expert reacts faster and aims more consistently."
	_imitate.text = "Imitate my play"
	_imitate.tooltip_text = "Use your recorded Solo runs. Experienced is the closest match to you."
	setup.add_child(_imitate)
	for weapon: String in Run.Weapon.NAMES:
		_weapon.add_item(weapon)
	_weapon.select(Run.Weapon.Kind.CARBINE)
	_weapon.tooltip_text = "Keep the same seed to compare weapons. Imitation borrows timing from a similar weapon until you record this one."
	_field(setup, "Weapon", _weapon)
	_field(setup, "Enemy difficulty", _tier)
	_tier.tooltip_text = "Sets the arena's Clearance Tier. Pilot skill stays the same."
	_select_setup(Run.Imitation.PROFILE if Run.Imitation.available() else Run.Skill.DEFAULT, 0)
	_goal.min_value = 1
	_goal.max_value = Run.Practice.Hunt.ROUNDS
	_goal.value = 4
	_field(setup, "Rounds to clear", _goal)
	_goal.tooltip_text = "Each Space has three waves and an Agent. The Landlord is round 17."
	var seeds := HBoxContainer.new()
	# Recorded Solo seeds use the full unsigned 32-bit range.
	_seed.max_value = 4294967295
	_seed.value = 5
	_seed.size_flags_horizontal = SIZE_EXPAND_FILL
	seeds.add_child(_seed)
	_button(seeds, "Roll", func() -> void: _seed.value = randi_range(1, 99999999))
	_field(setup, "Seed", seeds)
	_save.text = "Save recording"
	_save.button_pressed = true
	setup.add_child(_save)
	_start = _button(setup, "Watch run", _record, true)
	var library := _column(columns, 588)
	var heading := _row(library)
	var label := _heading(heading, "RECORDINGS", 30)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(heading, "Open folder", _open_folder)
	_list.add_theme_stylebox_override("panel", _box(Pause.PANEL))
	_list.add_theme_stylebox_override("selected", _box(Pause.RAISED))
	_list.add_theme_stylebox_override("selected_focus", _box(Pause.RAISED))
	_list.add_theme_color_override("font_selected_color", Kit.GOLD)
	_list.size_flags_vertical = SIZE_EXPAND_FILL
	_list.item_selected.connect(_select)
	_list.item_activated.connect(func(index: int) -> void:
		_select(index)
		_play())
	library.add_child(_list)
	_details.clip_text = true
	library.add_child(_details)
	var actions := _row(library)
	_replay = _button(actions, "Replay", _play)
	_copy = _button(actions, "Use settings", _use_settings)
	_delete = _button(actions, "Delete", _ask_delete)
	_delete.add_theme_color_override("font_color", Kit.CORAL.lightened(0.28))
	_feedback.add_theme_color_override("font_color", Kit.GOLD)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_feedback)
	add_child(_confirm)
	_confirm.title = "Delete recording?"
	_confirm.ok_button_text = "Delete"
	_confirm.confirmed.connect(_remove)
	resized.connect(_layout)
	_layout()

func _px(points: float) -> int:
	return maxi(1, roundi(points * _unit))

# Keep the controls at unit scale so Godot rasterizes glyphs at their final size.
func _layout() -> void:
	_unit = minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	theme.default_font_size = maxi(14, _px(21))
	theme.set_font_size("font_size", "PopupMenu", theme.default_font_size)
	theme.set_constant("v_separation", "PopupMenu", _px(8))
	theme.set_constant("separation", "HBoxContainer", _px(12))
	theme.set_constant("separation", "VBoxContainer", _px(16))
	_panel.custom_minimum_size.x = _px(1100)
	_panel.add_theme_constant_override("separation", _px(16))
	_list.custom_minimum_size.y = _px(187)
	_list.add_theme_constant_override("v_separation", _px(9))
	_details.custom_minimum_size.y = _px(63)
	_details.add_theme_font_size_override("font_size", maxi(13, _px(19)))
	for apply in _sized:
		apply.call()

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	return row

func _column(parent: Control, width: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	_sized.append(func() -> void: column.custom_minimum_size.x = _px(width))
	parent.add_child(column)
	return column

func _heading(parent: Control, words: String, points: int) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", Pause.DISPLAY)
	_sized.append(func() -> void: label.add_theme_font_size_override("font_size", _px(points)))
	parent.add_child(label)
	return label

func _box(tint: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = tint
	_sized.append(func() -> void:
		box.content_margin_left = _px(18)
		box.content_margin_right = _px(18)
		box.content_margin_top = _px(10)
		box.content_margin_bottom = _px(10))
	return box

func _button(parent: Control, words: String, action: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = words.to_upper()
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", Pause.DISPLAY)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var tint := Kit.GOLD if primary else Pause.RAISED
		if state == "disabled":
			tint = Pause.PANEL
		elif state != "normal":
			tint = tint.lightened(0.18)
		button.add_theme_stylebox_override(state, _box(tint))
		if primary:
			button.add_theme_color_override("font_" + ("" if state == "normal" else state + "_") + "color", Kit.INK)
	button.add_theme_color_override("font_focus_color", Kit.INK if primary else Kit.WHITE)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _field(parent: Control, words: String, editor: Control) -> void:
	var row := _row(parent)
	var label := Label.new()
	label.text = words
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	_sized.append(func() -> void: editor.custom_minimum_size = Vector2(_px(264), _px(44)))
	row.add_child(editor)

static func profile_label(profile: String) -> String:
	return "Imitation Experienced" if profile == Run.Imitation.PROFILE else profile

func _select_setup(profile: String, tier: int) -> void:
	_imitate.button_pressed = profile in Run.Imitation.PROFILES
	_profile.select(Run.Imitation.PROFILES.find(profile) if _imitate.button_pressed else Run.Skill.PROFILES.find(profile))
	_tier.select(tier)

func _profile_key() -> String:
	if _imitate.button_pressed:
		return Run.Imitation.PROFILES[_profile.selected]
	return _profile.get_item_text(_profile.selected)

func open(message := "", select_base := "") -> void:
	show()
	_feedback.text = message
	_refresh(select_base)
	_start.grab_focus()

func _prepare_folder() -> bool:
	if DirAccess.make_dir_recursive_absolute(FOLDER) != OK:
		_feedback.text = "Could not create the recordings folder."
		return false
	return true

func _open_folder() -> void:
	if _prepare_folder() and OS.shell_open(ProjectSettings.globalize_path(FOLDER)) != OK:
		_feedback.text = ProjectSettings.globalize_path(FOLDER)

func _record() -> void:
	_goal.apply()
	_seed.apply()
	if _save.button_pressed and not _prepare_folder():
		return
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var base := FOLDER.path_join("pilot-" + stamp + "-%06d" % (Time.get_ticks_usec() % 1000000))
	var attempt := Run.new()
	if not attempt.record(base, _profile_key(), int(_seed.value), int(_goal.value),
			_tier.selected, _save.button_pressed, _weapon.selected):
		_feedback.text = attempt.error if attempt.error != "" else "Could not create the recording. Check the folder or turn off Save recording."
		return
	_selected = base if _save.button_pressed else ""
	watch.emit(attempt)

static func duration(ticks: int) -> String:
	var seconds := floori(float(ticks) / Run.HZ)
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]

func _refresh(preferred: String) -> void:
	_list.clear()
	_selected = ""
	var index := 0
	if DirAccess.dir_exists_absolute(FOLDER):
		var names := DirAccess.get_files_at(FOLDER)
		names.sort()
		names.reverse()
		for file in names:
			if not file.match("pilot-????-??-??T??-??-??-??????.bin"):
				continue
			var base := FOLDER.path_join(file.get_basename())
			var info := Run.metadata(base)
			var title := "%s  %s     %s     %s" % [file.substr(6, 10), file.substr(17, 8).replace("-", ":"),
					profile_label(str(info.get("profile", "Unknown"))), info.get("outcome", "Incomplete")]
			var row := _list.add_item(title)
			_list.set_item_metadata(row, base)
			if base == preferred:
				index = row
	if _list.item_count:
		_list.select(index)
		_list.ensure_current_is_visible()
		_select(index)
	else:
		_details.text = "No recordings yet. Turn on Save recording to keep a run."
		_replay.disabled = true
		_copy.disabled = true
		_delete.disabled = true

func _select(index: int) -> void:
	_selected = str(_list.get_item_metadata(index))
	var info := Run.metadata(_selected)
	var tape := Run.Tape.new()
	var valid := tape.open_replay(_selected + ".bin")
	_replay.disabled = not valid
	_copy.disabled = not valid or info.get("profile") not in Run.PROFILES or info.profile == Run.Skill.REFERENCE
	_delete.disabled = false
	if not valid:
		_details.text = "Incomplete or incompatible recording."
		return
	tape.close(0)
	_details.text = "%s     Cleared %d / %d     Seed %d     %s" % [Difficulty.label(tape.tier), int(info.get("cleared", 0)),
			tape.goal, tape.variation, duration(tape.ticks)]
	_details.text += "\n%d kills     %d damage taken" % [int(info.get("kills", 0)), int(info.get("damage", 0))]
	var stats: Variant = info.get("stats")
	if stats is Dictionary:
		for weapon: String in Run.Weapon.NAMES:
			if stats.has(weapon):
				_details.text += "     " + _accuracy(info, weapon)

func _accuracy(info: Dictionary, weapon: String) -> String:
	var stats: Variant = info.get("stats")
	if stats is Dictionary and stats.get(weapon) is Dictionary:
		var data: Dictionary = stats[weapon]
		return "%s %d%%" % [weapon, roundi(100.0 * int(data.get("hits", 0)) / maxi(1, int(data.get("shots", 0))))]
	return weapon + " —"

func _use_settings() -> void:
	var attempt := Run.new()
	if not attempt.playback(_selected) or attempt.profile not in Run.PROFILES or attempt.profile == Run.Skill.REFERENCE:
		_feedback.text = "Settings unavailable for this recording."
		return
	attempt.tape.close(0)
	_select_setup(attempt.profile, attempt.tape.tier)
	_weapon.select(attempt.starting_weapon)
	_goal.value = attempt.tape.goal
	_seed.value = attempt.tape.variation
	_feedback.text = "Settings copied. Watch run starts a new attempt."
	_start.grab_focus()

func _play() -> void:
	var attempt := Run.new()
	if not attempt.playback(_selected):
		_feedback.text = "Cannot play this recording. The file is missing, incomplete or incompatible."
		return
	watch.emit(attempt)

func _ask_delete() -> void:
	_pending_delete = _selected
	_confirm.dialog_text = "Permanently delete this recording and its statistics?\n" + _list.get_item_text(_list.get_selected_items()[0])
	_confirm.popup_centered()
	_confirm.get_cancel_button().grab_focus()

func _remove() -> void:
	var base := _pending_delete
	_pending_delete = ""
	if base.get_base_dir() != FOLDER or not base.get_file().match("pilot-????-??-??T??-??-??-??????"):
		return
	_feedback.text = "Recording deleted."
	for suffix in [".bin", ".json"]:
		if FileAccess.file_exists(base + suffix) and DirAccess.remove_absolute(base + suffix) != OK:
			_feedback.text = "Could not delete " + base.get_file() + suffix
			break
	_refresh("")

func return_to_list(message: String) -> void:
	open(message, _selected)
