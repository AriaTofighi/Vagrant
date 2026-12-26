extends RefCounted

# One map as data: its groups of pieces, and any change to its sky and light.
# spaces/pieces.gd says what a piece is. Files are in maps/, with one piece on
# each line so a change reads well in Git. Edit them with F5 in a build from
# source, or by hand.
#
# A group can repeat what is in it. Change a piece in a repeated group and every
# copy follows:
#   count   how many there are, with the first one as drawn
#   turn    degrees each copy turns past the one before
#   step    metres each copy moves past the one before
#   about   what they turn and mirror around
#   mirror  "x" or "z" adds a reflection of each copy across that axis
const Pieces = preload("res://spaces/pieces.gd")
const FOLDER := "res://maps"
# The file for each map, by the name it has in the game.
const PLACES := {
	"Practice": "practice",
	"Server Central": "server_central",
	"Memory Lane": "memory_lane",
	"The White Room": "the_white_room",
}
const GROUP := {"name": "", "count": 1, "turn": 0.0, "step": Vector3.ZERO, "about": Vector3.ZERO, "mirror": ""}
# What the map may change about its sky and light.
const LOOK: Array[String] = ["haze", "density", "ambient", "ambient_energy", "sun_pitch", "sun_yaw", "sun_tint", "sun_energy"]

# Maps being edited, by name. They stand in for the saved ones until the editor
# lets go of them.
static var trials: Dictionary[String, RefCounted] = {}

var place := ""
var look := {}
# In order. Every piece names one of these.
var groups: Array[Dictionary] = []
# A piece is never changed once it is here. An edit puts a new one in its place,
# so an older list still holds the map as it was.
var pieces: Array[Dictionary] = []
# What is wrong with the file, if it could not be read.
var trouble := ""
var _next_id := 1

# --- Finding and reading -------------------------------------------------

static func path_of(name_of: String) -> String:
	return FOLDER.path_join(PLACES.get(name_of, name_of.to_lower().replace(" ", "_")) + ".json")

# The map to play: the one being edited, or the saved one.
static func open(name_of: String) -> RefCounted:
	return trials[name_of] if trials.has(name_of) else saved(name_of)

static func saved(name_of: String) -> RefCounted:
	var file: RefCounted = read(FileAccess.get_file_as_string(path_of(name_of)))
	file.place = name_of
	if file.trouble != "":
		push_error("%s: %s" % [path_of(name_of), file.trouble])
	return file

static func read(text: String) -> RefCounted:
	var file: RefCounted = new()
	var json := JSON.new()
	if text == "":
		file.trouble = "The map is missing or empty."
		return file
	if json.parse(text) != OK:
		file.trouble = "Line %d: %s" % [json.get_error_line() + 1, json.get_error_message()]
		return file
	if not json.data is Dictionary or not json.data.get("groups") is Array:
		file.trouble = "A map needs a list of groups."
		return file
	for key: String in json.data.get("look", {}):
		if key in LOOK:
			var value: Variant = json.data.look[key]
			file.look[key] = Color(value) if value is String else float(value)
	for each: Dictionary in json.data.groups:
		var group := GROUP.duplicate()
		for key: String in GROUP:
			if each.has(key):
				group[key] = _decode(each[key], GROUP[key])
		group.name = file.free_name(str(group.name))
		group.count = maxi(1, group.count)
		file.groups.append(group)
		for raw: Dictionary in each.get("pieces", []):
			var piece := decode(raw)
			if not piece.is_empty():
				piece.group = group.name
				file.add(piece)
	return file

# A piece from its line in a file, or nothing if it makes no sense.
static func decode(raw: Dictionary) -> Dictionary:
	if not raw.get("kind") is String or not raw.get("at") is Array:
		push_warning("Skipped a piece without a kind or a place: %s" % [raw])
		return {}
	var piece := {"kind": raw.kind, "at": _decode(raw.at, Vector3.ZERO), "yaw": float(raw.get("yaw", 0.0))}
	if not Pieces.KINDS.has(raw.kind):
		# Keep what this version does not know, so saving does not lose it.
		piece.raw = raw
		return piece
	var kind: Dictionary = Pieces.KINDS[raw.kind]
	if kind.has("to"):
		piece.to = _decode(raw.to, Vector3.ZERO) if raw.get("to") is Array else piece.at + kind.to
	for key: String in kind.fields:
		if raw.has(key):
			piece[key] = _decode(raw[key], kind.fields[key])
	return piece

static func _decode(value: Variant, like: Variant) -> Variant:
	match typeof(like):
		TYPE_VECTOR3:
			return Vector3(value[0], value[1], value[2]) if value is Array and value.size() == 3 else like
		TYPE_VECTOR2:
			return Vector2(value[0], value[1]) if value is Array and value.size() == 2 else like
		TYPE_COLOR:
			return Color.from_string(str(value), like)
		TYPE_FLOAT:
			return float(value) if value is float or value is int else like
		TYPE_INT:
			return roundi(value) if value is float or value is int else like
		TYPE_BOOL:
			return value if value is bool else like
	return str(value)

# --- Writing -------------------------------------------------------------

func text() -> String:
	var lines: Array[String] = ["{", "\"look\": %s," % _encode(look), "\"groups\": ["]
	for g in groups.size():
		var group := groups[g]
		var head := "{\"name\": %s" % JSON.stringify(group.name)
		for key: String in GROUP:
			if key != "name" and group[key] != GROUP[key]:
				head += ", \"%s\": %s" % [key, _encode(group[key])]
		lines.append(head + ", \"pieces\": [")
		var mine := members(group.name)
		for i in mine.size():
			lines.append("\t" + line(mine[i]) + ("," if i < mine.size() - 1 else ""))
		lines.append("]}" + ("," if g < groups.size() - 1 else ""))
	lines.append("]")
	lines.append("}")
	return "\n".join(lines) + "\n"

# One piece as a line of JSON. Fields with their usual value are left out.
static func line(piece: Dictionary) -> String:
	if piece.has("raw"):
		return JSON.stringify(piece.raw)
	var parts: Array[String] = ["\"kind\": \"%s\"" % piece.kind, "\"at\": %s" % _encode(piece.at)]
	if absf(piece.yaw) > 0.0005:
		parts.append("\"yaw\": %s" % _encode(piece.yaw))
	if piece.has("to"):
		parts.append("\"to\": %s" % _encode(piece.to))
	var fields: Dictionary = Pieces.KINDS[piece.kind].fields
	for key: String in fields:
		if piece.has(key) and _encode(piece[key]) != _encode(fields[key]):
			parts.append("\"%s\": %s" % [key, _encode(piece[key])])
	return "{%s}" % ", ".join(parts)

static func _encode(value: Variant) -> String:
	match typeof(value):
		TYPE_VECTOR3: return "[%s, %s, %s]" % [_number(value.x), _number(value.y), _number(value.z)]
		TYPE_VECTOR2: return "[%s, %s]" % [_number(value.x), _number(value.y)]
		TYPE_COLOR: return "\"%s\"" % value.to_html(false)
		TYPE_FLOAT: return _number(value)
		TYPE_DICTIONARY:
			var parts: Array[String] = []
			for key: String in value:
				parts.append("\"%s\": %s" % [key, _encode(value[key])])
			return "{%s}" % ", ".join(parts)
	return JSON.stringify(value)

# To the millimetre, or finer for something as small as the scale of a sign.
static func _number(value: float) -> String:
	var step := 0.001 if absf(value) >= 0.1 else 0.0001
	var short := String.num(snappedf(value, step), 4).trim_suffix(".0")
	return "0" if short == "-0" else short

# --- Changing ------------------------------------------------------------

# Take in a piece and give it a number. Returns the number.
func add(piece: Dictionary) -> int:
	piece.id = _next_id
	_next_id += 1
	pieces.append(piece)
	return piece.id

func members(group: String) -> Array[Dictionary]:
	return pieces.filter(func(piece: Dictionary) -> bool: return piece.group == group)

func group_at(name_of: String) -> int:
	return groups.find_custom(func(group: Dictionary) -> bool: return group.name == name_of)

func group_of(piece: Dictionary) -> Dictionary:
	var index := group_at(piece.group)
	return groups[index] if index >= 0 else GROUP

# A group name that is not taken yet.
func free_name(wanted: String) -> String:
	wanted = wanted.strip_edges()
	if wanted == "":
		wanted = "Group"
	if group_at(wanted) < 0:
		return wanted
	var number := 2
	while group_at("%s %d" % [wanted, number]) >= 0:
		number += 1
	return "%s %d" % [wanted, number]

# --- Repeats -------------------------------------------------------------

# How many of each piece a group makes.
static func copies(group: Dictionary) -> int:
	return group.count * (2 if group.mirror != "" else 1)

# A point as one of the copies has it. Copies past the count are the mirrored ones.
static func placed(at: Vector3, group: Dictionary, copy: int) -> Vector3:
	var number: int = copy % int(group.count)
	var off: Vector3 = at - group.about
	if copy >= group.count:
		off = _flip(off, group.mirror)
	return off.rotated(Vector3.UP, deg_to_rad(group.turn * number)) + group.about + group.step * number

# The point in the first copy that comes out here in another. Undoes placed().
static func unplaced(at: Vector3, group: Dictionary, copy: int) -> Vector3:
	var number: int = copy % int(group.count)
	var off: Vector3 = (at - group.step * number - group.about).rotated(Vector3.UP, -deg_to_rad(group.turn * number))
	if copy >= group.count:
		off = _flip(off, group.mirror)
	return off + group.about

static func _flip(off: Vector3, axis: String) -> Vector3:
	return Vector3(-off.x, off.y, off.z) if axis == "x" else Vector3(off.x, off.y, -off.z)

static func _flip_yaw(yaw: float, axis: String) -> float:
	return -yaw if axis == "x" else 180.0 - yaw

static func copied(piece: Dictionary, group: Dictionary, copy: int) -> Dictionary:
	if copy == 0:
		return piece
	var out := piece.duplicate()
	out.at = placed(piece.at, group, copy)
	if piece.has("to"):
		out.to = placed(piece.to, group, copy)
	out.yaw = (_flip_yaw(piece.yaw, group.mirror) if copy >= group.count else float(piece.yaw)) + group.turn * (copy % int(group.count))
	return out

# The piece to store so that this copy of it looks like the one given.
static func uncopied(piece: Dictionary, group: Dictionary, copy: int) -> Dictionary:
	if copy == 0:
		return piece
	var out := piece.duplicate()
	out.at = unplaced(piece.at, group, copy)
	if piece.has("to"):
		out.to = unplaced(piece.to, group, copy)
	var yaw: float = piece.yaw - group.turn * (copy % int(group.count))
	out.yaw = _flip_yaw(yaw, group.mirror) if copy >= group.count else yaw
	return out

# Every piece the game builds, copies included.
func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for piece in pieces:
		var group := group_of(piece)
		for copy in copies(group):
			out.append(copied(piece, group, copy))
	return out
