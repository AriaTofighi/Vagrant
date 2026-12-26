extends RefCounted

# One map being edited: the pieces, what is selected, and every step back. It
# knows nothing of the screen. A step is a copy of the list of pieces, which is
# cheap because a piece is never changed, only replaced.
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")

# Two small steps of the same sort this close together undo as one.
const SAME_STEP := 700
const HISTORY := "../build/map-history"
const KEPT := 60
const RECOVERY := "user://map_recovery"

signal changed

var place := ""
var file: MapFile
# The selected pieces by number, and which copy of each was clicked. The last is
# the one that others line up with.
var chosen: Dictionary[int, int] = {}
# The group new pieces go into. Empty starts one of their own.
var into := ""
var hidden: Dictionary[String, bool] = {}
var locked: Dictionary[String, bool] = {}
# Single pieces out of sight, by number.
var veiled: Dictionary[int, bool] = {}
# The map differs from the one on disk.
var dirty := false
# Goes up with every change, so others can tell when to look again.
var version := 0
var saved_text := ""

var _done: Array[Dictionary] = []
var _undone: Array[Dictionary] = []
# The map as it was before the step in progress.
var _open := {}
var _last_sort := ""
var _last_time := -SAME_STEP
var _where: Dictionary[int, int] = {}

func _init(name_of: String, from: MapFile = null) -> void:
	place = name_of
	file = from if from else MapFile.saved(name_of)
	file.place = name_of
	saved_text = _tidy(FileAccess.get_file_as_string(MapFile.path_of(name_of)))
	_look_up()

# --- Looking -------------------------------------------------------------

func _look_up() -> void:
	_where.clear()
	for i in file.pieces.size():
		_where[file.pieces[i].id] = i

func stored(id: int) -> Dictionary:
	return file.pieces[_where[id]] if _where.has(id) else {}

# A piece as the clicked copy of it stands in the world.
func shown(id: int) -> Dictionary:
	var piece := stored(id)
	return MapFile.copied(piece, file.group_of(piece), chosen.get(id, 0)) if not piece.is_empty() else {}

func selection() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in chosen:
		out.append(shown(id))
	return out

func active() -> Dictionary:
	return shown(chosen.keys()[-1]) if not chosen.is_empty() else {}

# --- Selecting -----------------------------------------------------------

func choose(ids: Array, copy := 0) -> void:
	chosen.clear()
	for id: int in ids:
		if _where.has(id):
			chosen[id] = copy
	changed.emit()

func toggle(id: int, copy := 0) -> void:
	if chosen.has(id):
		chosen.erase(id)
	else:
		chosen[id] = copy
	changed.emit()

func choose_group(name_of: String, copy := 0) -> void:
	choose(file.members(name_of).map(func(piece: Dictionary) -> int: return piece.id), copy)

# Everything of the same kind, and of the same colour if it has one.
func choose_alike() -> void:
	var like := active()
	if like.is_empty():
		return
	var ids: Array[int] = []
	for piece in file.pieces:
		if piece.kind != like.kind or is_hidden(piece) or locked.has(piece.group):
			continue
		if Pieces.known(piece) and Pieces.has_field(piece, "tint") and Pieces.field(piece, "tint") != Pieces.field(like, "tint"):
			continue
		if piece.get("path", "") != like.get("path", ""):
			continue
		ids.append(piece.id)
	choose(ids)

func is_hidden(piece: Dictionary) -> bool:
	return hidden.has(piece.group) or veiled.has(piece.id)

func choose_all() -> void:
	choose(file.pieces.filter(func(piece: Dictionary) -> bool: return not is_hidden(piece) and not locked.has(piece.group))
		.map(func(piece: Dictionary) -> int: return piece.id))

# --- Steps ---------------------------------------------------------------

func _take(sort: String) -> Dictionary:
	return {
		"sort": sort, "pieces": file.pieces.duplicate(), "look": file.look.duplicate(), "chosen": chosen.duplicate(),
		"groups": file.groups.map(func(group: Dictionary) -> Dictionary: return group.duplicate()),
	}

func _put_back(kept: Dictionary) -> void:
	file.pieces.assign(kept.pieces)
	file.groups.assign(kept.groups.map(func(group: Dictionary) -> Dictionary: return group.duplicate()))
	file.look = kept.look.duplicate()
	chosen.clear()
	chosen.assign(kept.chosen)
	_look_up()

# Start a step that goes on for a while, such as a drag.
func begin(sort: String) -> void:
	if _open.is_empty():
		_open = _take(sort)

func in_step() -> bool:
	return not _open.is_empty()

# Go back to how the step in progress found things, and stay in it.
func again() -> void:
	if in_step():
		_put_back(_open)

func finish(merge := false) -> void:
	if not in_step():
		return
	var before := _open
	_open = {}
	if _same(before):
		return
	var now := Time.get_ticks_msec()
	if not (merge and _last_sort == before.sort and now - _last_time < SAME_STEP and not _done.is_empty()):
		_done.append(before)
	_last_sort = before.sort
	_last_time = now
	_undone.clear()
	_settled()

func drop() -> void:
	if not in_step():
		return
	_put_back(_open)
	_open = {}
	_settled()

# One change, whole. Merge joins it to the last one if that was the same sort.
func change(sort: String, action: Callable, merge := false) -> void:
	if in_step():
		finish()
	begin(sort)
	action.call()
	finish(merge)

func _same(kept: Dictionary) -> bool:
	if kept.pieces.size() != file.pieces.size() or kept.groups != file.groups or kept.look != file.look:
		return false
	for i in file.pieces.size():
		if not is_same(kept.pieces[i], file.pieces[i]) and kept.pieces[i] != file.pieces[i]:
			return false
	return true

func _settled() -> void:
	version += 1
	dirty = _tidy(file.text()) != saved_text
	changed.emit()

func can_undo() -> bool:
	return not _done.is_empty()

func can_redo() -> bool:
	return not _undone.is_empty()

# Returns what was undone.
func undo() -> String:
	return _step(_done, _undone)

func redo() -> String:
	return _step(_undone, _done)

func _step(from: Array[Dictionary], to: Array[Dictionary]) -> String:
	if in_step():
		drop()
		return ""
	if from.is_empty():
		return ""
	var kept: Dictionary = from.pop_back()
	to.append(_take(kept.sort))
	_put_back(kept)
	_last_sort = ""
	_settled()
	return kept.sort

# --- Changing pieces. Call these inside a step ---------------------------

# Store a piece from how it should look in the world.
func put(piece: Dictionary) -> void:
	if not _where.has(piece.id):
		return
	var after := MapFile.uncopied(piece, file.group_of(piece), chosen.get(piece.id, 0))
	if is_same(after, stored(piece.id)):
		return
	file.pieces[_where[piece.id]] = after

# Add a piece as it stands in the world. like is one whose group and copy it joins.
func add(piece: Dictionary, group: String, copy := 0) -> int:
	var fresh := piece.duplicate()
	fresh.group = group
	var id := file.add(MapFile.uncopied(fresh, file.group_of(fresh), copy))
	_where[id] = file.pieces.size() - 1
	return id

func remove(ids: Array) -> void:
	file.pieces.assign(file.pieces.filter(func(piece: Dictionary) -> bool: return piece.id not in ids))
	for id: int in ids:
		chosen.erase(id)
	_look_up()

# The group new pieces go into, made if it is not there yet.
func open_group() -> String:
	if into == "" or file.group_at(into) < 0:
		into = new_group("Added")
	return into

func new_group(wanted: String) -> String:
	var group := MapFile.GROUP.duplicate()
	group.name = file.free_name(wanted)
	file.groups.append(group)
	return group.name

func set_group(name_of: String, key: String, value: Variant) -> void:
	var index := file.group_at(name_of)
	if index < 0:
		return
	if key == "name":
		value = file.free_name(str(value))
		for i in file.pieces.size():
			if file.pieces[i].group == name_of:
				var moved := file.pieces[i].duplicate()
				moved.group = value
				file.pieces[i] = moved
		for list: Dictionary in [hidden, locked]:
			if list.has(name_of):
				list.erase(name_of)
				list[value] = true
		if into == name_of:
			into = value
	file.groups[index][key] = value

# Move the selection into a group, leaving it where it stands.
func regroup(name_of: String) -> void:
	for piece in selection():
		var there := piece.duplicate()
		there.group = name_of
		# The piece stays where the clicked copy of it was, as the first copy.
		file.pieces[_where[piece.id]] = there
		chosen[piece.id] = 0

# Turn the copies a group makes into pieces of their own.
func unroll(name_of: String) -> void:
	var index := file.group_at(name_of)
	if index < 0:
		return
	var group := file.groups[index].duplicate()
	for piece in file.members(name_of):
		for copy in range(1, MapFile.copies(group)):
			var made := MapFile.copied(piece, group, copy).duplicate()
			made.erase("id")
			file.add(made)
	for key: String in MapFile.GROUP:
		if key != "name":
			file.groups[index][key] = MapFile.GROUP[key]
	for id in chosen:
		chosen[id] = 0
	_look_up()

func delete_group(name_of: String) -> void:
	remove(file.members(name_of).map(func(piece: Dictionary) -> int: return piece.id))
	file.groups.remove_at(file.group_at(name_of))
	if into == name_of:
		into = ""

# Groups with nothing in them are only in the way.
func sweep() -> void:
	file.groups.assign(file.groups.filter(func(group: Dictionary) -> bool:
		return group.name == into or file.pieces.any(func(piece: Dictionary) -> bool: return piece.group == group.name)))

# --- Copy and paste ------------------------------------------------------

# Pieces as text, in the form they have in a map file.
func copy_text() -> String:
	var lines: Array[String] = []
	for piece in selection():
		lines.append(MapFile.line(piece))
	return ",\n".join(lines)

# Pieces from such text, or from a whole map. Empty if it is something else.
static func read_text(words: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	words = words.strip_edges().trim_suffix(",")
	if not (words.begins_with("{") or words.begins_with("[")):
		return out
	var json := JSON.new()
	if words.begins_with("{\"kind\"") or words.begins_with("{ \"kind\""):
		words = "[%s]" % words
	if json.parse(words) != OK:
		return out
	var list: Variant = json.data
	if list is Dictionary:
		list = list.get("pieces", [])
	if list is Array:
		for raw: Variant in list:
			if raw is Dictionary and raw.has("kind"):
				var piece := MapFile.decode(raw)
				if not piece.is_empty():
					out.append(piece)
	return out

# --- Files ---------------------------------------------------------------

static func _tidy(words: String) -> String:
	return words.replace("\r\n", "\n")

# Whether this build can write to the maps the game is made from.
static func from_source() -> bool:
	return OS.has_feature("editor")

func path() -> String:
	return MapFile.path_of(place) if from_source() else "user://maps".path_join(MapFile.path_of(place).get_file())

# Someone else has written the file since it was read: Git, a text editor or Claude.
func changed_on_disk() -> bool:
	return FileAccess.file_exists(path()) and _tidy(FileAccess.get_file_as_string(path())) != saved_text

# Returns what went wrong, or nothing.
func save(to := "") -> String:
	finish()
	sweep()
	_settled()
	var words := file.text()
	var out := to if to != "" else path()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out.get_base_dir()))
	if to == "":
		_keep_old(out)
	# Write beside it first, so a failure cannot leave half a map.
	var draft := FileAccess.open(out + ".new", FileAccess.WRITE)
	if not draft:
		return "Could not write %s: %s." % [out, error_string(FileAccess.get_open_error())]
	draft.store_string(words)
	draft.close()
	var moved := DirAccess.rename_absolute(ProjectSettings.globalize_path(out + ".new"), ProjectSettings.globalize_path(out))
	if moved != OK:
		return "Could not replace %s: %s." % [out, error_string(moved)]
	if to == "":
		saved_text = words
		dirty = false
		forget_recovery()
		changed.emit()
	return ""

# Keep the version being replaced, next to the project's other build files.
func _keep_old(out: String) -> void:
	if not from_source() or not FileAccess.file_exists(out):
		return
	var folder := ProjectSettings.globalize_path("res://").path_join(HISTORY).simplify_path()
	DirAccess.make_dir_recursive_absolute(folder)
	var stem := out.get_file().get_basename()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(out), folder.path_join("%s %s.json" % [stem, stamp]))
	var old := Array(DirAccess.get_files_at(folder)).filter(func(each: String) -> bool: return each.begins_with(stem + " "))
	old.sort()
	for each: String in old.slice(0, maxi(0, old.size() - KEPT)):
		DirAccess.remove_absolute(folder.path_join(each))

# Take the file as it is now. This can be undone.
func reload() -> String:
	var fresh := MapFile.saved(place)
	if fresh.trouble != "":
		return fresh.trouble
	take_in(fresh, "Reload")
	saved_text = _tidy(FileAccess.get_file_as_string(MapFile.path_of(place)))
	_settled()
	return ""

# Put another version of the map in place of this one, as a step.
func take_in(fresh: MapFile, sort: String) -> void:
	change(sort, func() -> void:
		# Pieces that did not change keep their numbers, so they stay selected.
		var known: Dictionary[String, Array] = {}
		for piece in file.pieces:
			known.get_or_add(piece.group + MapFile.line(piece), []).append(piece)
		file.groups.assign(fresh.groups)
		file.look = fresh.look
		file.pieces.clear()
		for piece in fresh.pieces:
			var same: Array = known.get(piece.group + MapFile.line(piece), [])
			if same.is_empty():
				piece.erase("id")
				file.add(piece)
			else:
				file.pieces.append(same.pop_front())
		_look_up()
		for id: int in chosen.keys():
			if not _where.has(id):
				chosen.erase(id))

func recovery_path() -> String:
	return RECOVERY.path_join(MapFile.path_of(place).get_file())

func keep_recovery() -> void:
	if not dirty:
		forget_recovery()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RECOVERY))
	var out := FileAccess.open(recovery_path(), FileAccess.WRITE)
	if out:
		out.store_string(file.text())

func forget_recovery() -> void:
	if FileAccess.file_exists(recovery_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(recovery_path()))

# Edits that a crash or a closed window left behind, or null.
func recovered() -> MapFile:
	if not FileAccess.file_exists(recovery_path()):
		return null
	var words := _tidy(FileAccess.get_file_as_string(recovery_path()))
	if words == saved_text:
		return null
	var kept: MapFile = MapFile.read(words)
	return kept if kept.trouble == "" else null
