extends RefCounted

# Arranging pieces by numbers, for the map editor. Everything here takes pieces
# as they stand in the world and returns new ones. It never changes the ones it
# is given and never looks at the scene, so the checks can run it on its own.
#
# To add a way of arranging: give it an entry in WAYS, with the usual value of
# each option, and a line in arrange().
const Pieces = preload("res://spaces/pieces.gd")

const MIDDLE: Array[String] = ["Middle of the selection", "Middle of the map"]
const AXES: Array[String] = ["X", "Y", "Z"]

# An option's type follows from its usual value. A list is a choice, by index.
const WAYS := {
	"Line": {"hint": "Copies in a row. Each one steps, turns and grows past the one before.",
		"options": {"Copies": 4, "Step": Vector3(8, 0, 0), "Turn": 0.0, "Grow %": 0.0}},
	"Ring": {"hint": "Copies round a point. An arc of 360 closes the ring.",
		"options": {"Copies": 7, "Arc": 360.0, "Rise": 0.0, "Around": ["Middle of the map", "Point"], "Point": Vector3.ZERO, "Turn to face": true}},
	"Grid": {"hint": "Copies in rows, columns and layers.",
		"options": {"Across": 3, "Up": 1, "Deep": 3, "Step": Vector3(8, 5, 8), "Brick offset": 0.0}},
	"Between": {"hint": "Fills the way from the first piece picked to the last, blending place, size and turn.",
		"options": {"Pieces": 3, "Arch": 0.0}},
	"Scatter": {"hint": "Copies thrown at random round the selection, with room between them.",
		"options": {"Copies": 12, "Radius": 30.0, "Gap": 2.0, "Turn up to": 180.0, "Turn steps": 0.0, "Size \u00b1 %": 20.0, "Drop to ground": true}},
	"Vary": {"hint": "Moves, turns and sizes each piece a little, at random.",
		"options": {"Move up to": Vector3(1, 0, 1), "Turn up to": 10.0, "Size \u00b1 %": 0.0, "Height \u00b1 %": 0.0, "Shade \u00b1 %": 0.0}},
	"Shuffle": {"hint": "Deals what the pieces have out again at random. Nothing new is made up.",
		"options": {"Places": true, "Heights off the ground": false, "Turns": false, "Sizes": false, "Colours": false, "Kinds": false}},
	"Align": {"hint": "Lines pieces up with the edges or the middle of the last one picked.",
		"options": {"Along": ["X", "Y", "Z"], "By": ["Low side", "Middle", "High side"]}},
	"Space evenly": {"hint": "Keeps the first and last where they are and shares out the room between.",
		"options": {"Along": ["X", "Y", "Z"], "Equal": ["Gaps", "Middles"], "Set gap": false, "Gap": 4.0}},
	"Mirror": {"hint": "Reflects the selection. For a reflection that stays live, repeat the group instead.",
		"options": {"Across": ["X", "Z"], "About": MIDDLE, "Keep the original": true}},
	"Scale": {"hint": "Spreads the pieces out or draws them in, with or without their sizes.",
		"options": {"Places %": Vector3(150, 100, 150), "Sizes %": 100.0, "About": MIDDLE}},
	"Snap": {"hint": "Puts places, turns and sizes on round numbers.",
		"options": {"Places to": 1.0, "Turns to": 0.0, "Sizes to": 0.0}},
	"Formula": {"hint": "One sum for each number. v is its value now, i counts pieces from 0 to n, t runs from 0 to 1 and r is random. x y z w h d turn work too. Empty leaves it alone.",
		"options": {"X": "", "Y": "", "Z": "", "Turn": "", "Width": "", "Height": "", "Depth": ""}},
}
# Ways that use chance, and so can be thrown again.
const RANDOM: Array[String] = ["Scatter", "Vary", "Shuffle", "Formula"]

# --- One piece -----------------------------------------------------------

static func moved(piece: Dictionary, by: Vector3) -> Dictionary:
	var after := piece.duplicate()
	after.at = piece.at + by
	if piece.has("to"):
		after.to = piece.to + by
	return after

# Turned round a point, both in place and in the way it faces.
static func turned(piece: Dictionary, about: Vector3, degrees: float, face := true) -> Dictionary:
	var after := piece.duplicate()
	var angle := deg_to_rad(degrees)
	after.at = about + (piece.at - about).rotated(Vector3.UP, angle)
	if piece.has("to"):
		var way: Vector3 = piece.to - piece.at
		after.to = after.at + (way.rotated(Vector3.UP, angle) if face else way)
	# A slope faces the way its ends say, so its own turn stays out of the file.
	if face and (not piece.has("to") or piece.kind == "retry"):
		after.yaw = wrapf(piece.yaw + degrees, -180.0, 180.0)
	return after

static func mirrored(piece: Dictionary, axis: int, about: Vector3) -> Dictionary:
	var after := piece.duplicate()
	for key: String in ["at", "to"]:
		if piece.has(key):
			var spot: Vector3 = piece[key]
			spot[axis] = 2.0 * about[axis] - spot[axis]
			after[key] = spot
	if not piece.has("to") or piece.kind == "retry":
		after.yaw = wrapf(-piece.yaw if axis == 0 else 180.0 - piece.yaw, -180.0, 180.0)
	return after

# How wide, tall or deep a piece is, in its own frame. 0 where it has no such size.
static func extent(piece: Dictionary, axis: int) -> float:
	if not Pieces.known(piece):
		return 0.0
	if Pieces.spans(piece):
		return Pieces.field(piece, "width") if axis == 0 and Pieces.has_field(piece, "width") else 0.0
	return Pieces.box_of(piece).size[axis] if Pieces.can_stretch(piece, axis) else 0.0

# The same piece with one size changed and its place kept.
static func with_extent(piece: Dictionary, axis: int, value: float) -> Dictionary:
	var now := extent(piece, axis)
	if now <= 0.0 or is_equal_approx(now, value):
		return piece.duplicate()
	if Pieces.spans(piece):
		var wide := piece.duplicate()
		wide.width = maxf(0.02, value)
		return wide
	var by := value - now
	if Pieces.has_field(piece, "radius") and axis != 1:
		by *= 0.5
	var after := Pieces.stretched(piece, axis, 1, by)
	after.at = piece.at
	return after

# One number of a piece, by its field and which part of it. NAN if it has none.
static func value_of(piece: Dictionary, key: String, part := -1) -> float:
	var now: Variant = piece.get(key)
	if now == null and Pieces.known(piece) and Pieces.has_field(piece, key):
		now = Pieces.field(piece, key)
	if now is Vector3 or now is Vector2:
		return now[part]
	return float(now) if now is float or now is int else NAN

static func with_value(piece: Dictionary, key: String, part: int, value: float) -> Dictionary:
	if key == "yaw":
		return turned(piece, piece.at, value - piece.yaw)
	var after := piece.duplicate()
	var now: Variant = piece[key] if key in ["at", "to"] else Pieces.field(piece, key)
	if Pieces.FIELDS.has(key):
		value = clampf(value, Pieces.FIELDS[key].get("low", -INF), Pieces.FIELDS[key].get("high", INF))
	if now is Vector3 or now is Vector2:
		now[part] = value
	elif now is int:
		now = roundi(value)
	else:
		now = value
	after[key] = now
	return after

static func grown(piece: Dictionary, by: float) -> Dictionary:
	return grown_each(piece, Vector3.ONE * by)

static func grown_each(piece: Dictionary, by: Vector3) -> Dictionary:
	var after := piece.duplicate()
	if Pieces.known(piece) and Pieces.has_field(piece, "scale"):
		after.scale = maxf(0.001, Pieces.field(piece, "scale") * by.x)
		return after
	# A round piece has one number for both ways across. Grow it once.
	var once: bool = Pieces.known(piece) and Pieces.has_field(piece, "radius")
	for axis in 3:
		if once and axis == 2:
			continue
		var now := extent(after, axis)
		if now > 0.0 and not is_equal_approx(by[axis], 1.0):
			after = with_extent(after, axis, now * by[axis])
	return after

# Turn a piece into another kind, with the same place, footprint and colour where
# the new kind has them.
static func swapped(piece: Dictionary, kind: String) -> Dictionary:
	if not Pieces.known(piece):
		return piece
	var after := Pieces.fresh(kind, piece.at)
	after.yaw = piece.yaw
	for key in ["id", "group"]:
		if piece.has(key):
			after[key] = piece[key]
	var from: Dictionary = Pieces.KINDS[piece.kind]
	var to: Dictionary = Pieces.KINDS[kind]
	for key: String in to.fields:
		# Only what was set on purpose. A colour nobody chose should not follow.
		if piece.has(key) and from.fields.has(key) and typeof(to.fields[key]) == typeof(from.fields[key]):
			after[key] = piece[key]
	if from.has("to") and to.has("to"):
		after.to = piece.to
	elif from.has("to"):
		# From a slope to a box: fill the space it ran through.
		var box := Pieces.reach_of(piece)
		after.at = Vector3(box.get_center().x, box.position.y, box.get_center().z)
		after = _filled(after, Vector3(maxf(box.size.x, 0.5), maxf(box.size.y, 0.5), maxf(box.size.z, 0.5)))
	elif to.has("to"):
		# From a box to a slope: run it from the front of the foot to the back of the top.
		var size := Pieces.box_of(piece).size
		var frame := Pieces.frame_of(piece)
		after.at = frame * Vector3(0, 0, size.z * 0.5)
		after.to = frame * Vector3(0, size.y, -size.z * 0.5)
		if to.fields.has("width"):
			after.width = size.x
		after.yaw = 0.0
	else:
		after = _filled(after, Pieces.box_of(piece).size)
		if (piece.kind in Pieces.HUNG) != (kind in Pieces.HUNG):
			after.at.y += Pieces.box_of(piece).size.y * (-1.0 if piece.kind in Pieces.HUNG else 1.0)
	return after

static func _filled(piece: Dictionary, size: Vector3) -> Dictionary:
	var after := piece
	for axis in 3:
		if extent(after, axis) > 0.0:
			after = with_extent(after, axis, size[axis])
	return after

# --- Several pieces ------------------------------------------------------

static func reach(pieces: Array) -> AABB:
	var all := AABB()
	for i in pieces.size():
		var one := bounds(pieces[i])
		all = one if i == 0 else all.merge(one)
	return all

static func bounds(piece: Dictionary) -> AABB:
	return Pieces.reach_of(piece) if Pieces.known(piece) else AABB(piece.at, Vector3.ZERO)

# The middle of the foot of everything.
static func middle(pieces: Array) -> Vector3:
	var box := reach(pieces)
	return Vector3(box.get_center().x, box.position.y, box.get_center().z)

static func rounded(value: float, step: float) -> float:
	return snappedf(value, step) if step > 0.0 else value

# --- Sums ----------------------------------------------------------------

const NAMES: PackedStringArray = ["v", "i", "n", "t", "r", "x", "y", "z", "w", "h", "d", "turn"]
static var _whole: RegEx

# Read a sum such as 12/5 or sin(t*TAU)*4. Starting with += -= *= or /= works on
# the value there is now. Returns the sum, or nothing if it makes no sense.
static func sum(words: String) -> Expression:
	words = words.strip_edges()
	if words == "":
		return null
	if words.length() > 2 and words.substr(0, 2) in ["+=", "-=", "*=", "/="]:
		words = "v %s (%s)" % [words[0], words.substr(2)]
	if not _whole:
		_whole = RegEx.create_from_string("(?<![\\w.])(\\d+)(?![\\w.])")
	# Whole numbers would divide as whole numbers, and 5/2 should be 2.5.
	words = _whole.sub(words, "$1.0", true)
	var out := Expression.new()
	return out if out.parse(words, NAMES) == OK else null

# The value of a sum for one piece, or not a number if it cannot be worked out.
static func worked(total: Expression, value: float, piece: Dictionary, i: int, n: int, chance: float) -> float:
	var at: Vector3 = piece.at
	var out: Variant = total.execute([value, float(i), float(n), float(i) / maxi(1, n - 1), chance, at.x, at.y, at.z,
		extent(piece, 0), extent(piece, 1), extent(piece, 2), float(piece.yaw)], null, false)
	if total.has_execute_failed() or not (out is float or out is int) or not is_finite(out):
		return NAN
	return float(out)

# --- Arranging -----------------------------------------------------------

# The usual options of a way of arranging, ready to change.
static func options(way: String) -> Dictionary:
	var out := {}
	for key: String in WAYS[way].options:
		var usual: Variant = WAYS[way].options[key]
		out[key] = 0 if usual is Array else usual
	return out

# Returns "now", the same pieces in the same order after the change, and "more",
# a list of [which piece it is a copy of, the copy]. ground takes a point and
# returns the height of what is under it.
static func arrange(way: String, pieces: Array[Dictionary], with: Dictionary, dice: int, ground := Callable()) -> Dictionary:
	var now: Array[Dictionary] = pieces.duplicate()
	var more: Array[Array] = []
	if pieces.is_empty():
		return {"now": now, "more": more}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([dice, way])
	var about := middle(pieces)
	match way:
		"Line":
			for copy in range(1, clampi(with["Copies"], 0, 500) + 1):
				for i in pieces.size():
					var made := turned(pieces[i], about, with["Turn"] * copy)
					var grow := pow(1.0 + with["Grow %"] / 100.0, copy)
					if not is_equal_approx(grow, 1.0):
						made = _drawn_out(made, about, Vector3.ONE * grow, grow)
					more.append([i, moved(made, with["Step"] * copy)])
		"Ring":
			var centre: Vector3 = with["Point"] if with["Around"] == 1 else Vector3.ZERO
			var copies := clampi(with["Copies"], 0, 500)
			var closed := is_equal_approx(fmod(absf(with["Arc"]), 360.0), 0.0)
			for copy in range(1, copies + 1):
				var angle: float = with["Arc"] * copy / (copies + 1 if closed else copies)
				for i in pieces.size():
					more.append([i, moved(turned(pieces[i], centre, angle, with["Turn to face"]), Vector3.UP * with["Rise"] * copy)])
		"Grid":
			var step: Vector3 = with["Step"]
			for up in clampi(with["Up"], 1, 60):
				for deep in clampi(with["Deep"], 1, 60):
					for across in clampi(with["Across"], 1, 60):
						if up + deep + across == 0:
							continue
						var by := step * Vector3(across, up, deep)
						by.x += step.x * with["Brick offset"] * ((deep + up) % 2)
						for i in pieces.size():
							more.append([i, moved(pieces[i], by)])
		"Between":
			if pieces.size() >= 2:
				var from := pieces[0]
				var to := pieces[-1]
				var count := clampi(with["Pieces"], 0, 200)
				for k in count:
					var t := float(k + 1) / (count + 1)
					more.append([0, moved(blended(from, to, t), Vector3.UP * with["Arch"] * 4.0 * t * (1.0 - t))])
		"Scatter": _scatter(pieces, with, rng, ground, more)
		"Vary":
			for i in pieces.size():
				var by: Vector3 = with["Move up to"]
				var piece := moved(pieces[i], Vector3(rng.randf_range(-by.x, by.x), rng.randf_range(-by.y, by.y), rng.randf_range(-by.z, by.z)))
				piece = turned(piece, piece.at, rng.randf_range(-1.0, 1.0) * with["Turn up to"])
				var grow := maxf(0.05, 1.0 + rng.randf_range(-1.0, 1.0) * with["Size \u00b1 %"] / 100.0)
				var tall := maxf(0.05, 1.0 + rng.randf_range(-1.0, 1.0) * with["Height \u00b1 %"] / 100.0)
				piece = grown_each(piece, Vector3(grow, grow * tall, grow))
				var shade: float = rng.randf_range(-1.0, 1.0) * with["Shade \u00b1 %"] / 100.0
				if absf(shade) > 0.0001 and Pieces.known(piece) and Pieces.has_field(piece, "tint"):
					var tint: Color = Pieces.field(piece, "tint")
					piece.tint = tint.lightened(shade) if shade > 0.0 else tint.darkened(-shade)
				now[i] = piece
		"Shuffle": _shuffle(now, with, rng)
		"Align":
			var axis: int = with["Along"]
			var part: float = [0.0, 0.5, 1.0][with["By"]]
			var last := bounds(pieces[-1])
			var line: float = last.position[axis] + last.size[axis] * part
			for i in pieces.size():
				var box := bounds(pieces[i])
				var by := Vector3.ZERO
				by[axis] = line - box.position[axis] - box.size[axis] * part
				now[i] = moved(pieces[i], by)
		"Space evenly": _spread(now, with)
		"Mirror":
			var axis: int = [0, 2][with["Across"]]
			var line := Vector3.ZERO if with["About"] == 1 else about
			for i in pieces.size():
				var made := mirrored(pieces[i], axis, line)
				if with["Keep the original"]:
					more.append([i, made])
				else:
					now[i] = made
		"Scale":
			var by: Vector3 = with["Places %"] / 100.0
			for i in pieces.size():
				now[i] = _drawn_out(pieces[i], Vector3.ZERO if with["About"] == 1 else about, by, with["Sizes %"] / 100.0)
		"Snap":
			for i in pieces.size():
				var piece := pieces[i].duplicate()
				for key: String in ["at", "to"]:
					if piece.has(key) and with["Places to"] > 0.0:
						piece[key] = piece[key].snapped(Vector3.ONE * with["Places to"])
				piece.yaw = rounded(piece.yaw, with["Turns to"])
				if with["Sizes to"] > 0.0:
					for axis in 3:
						var size := extent(piece, axis)
						if size > 0.0:
							piece = with_extent(piece, axis, maxf(with["Sizes to"], snappedf(size, with["Sizes to"])))
				now[i] = piece
		"Formula": _formula(now, with, rng)
	return {"now": now, "more": more}

# Part of the way from one piece to another. Numbers blend and the rest stays.
static func blended(from: Dictionary, to: Dictionary, t: float) -> Dictionary:
	var out := from.duplicate()
	out.at = from.at.lerp(to.at, t)
	if from.has("to") and to.has("to"):
		out.to = from.to.lerp(to.to, t)
	elif from.has("to"):
		out.to = from.to + out.at - from.at
	out.yaw = rad_to_deg(lerp_angle(deg_to_rad(from.yaw), deg_to_rad(to.yaw), t))
	if from.kind == to.kind and Pieces.known(from):
		for key: String in Pieces.KINDS[from.kind].fields:
			var a: Variant = Pieces.field(from, key)
			if a is float or a is Vector3 or a is Vector2 or a is Color:
				out[key] = lerp(a, Pieces.field(to, key), t)
	return out

# Its place scaled about a point, and its size by its own amount.
static func _drawn_out(piece: Dictionary, about: Vector3, places: Vector3, size: float) -> Dictionary:
	var after := piece.duplicate()
	for key: String in ["at", "to"]:
		if piece.has(key):
			after[key] = about + (piece[key] - about) * places
	return after if is_equal_approx(size, 1.0) else grown(after, size)

static func _scatter(pieces: Array[Dictionary], with: Dictionary, rng: RandomNumberGenerator, ground: Callable, more: Array[Array]) -> void:
	var about := middle(pieces)
	# How much floor each thing takes up, so nothing lands inside another.
	var taken: Array[Vector3] = []
	for piece in pieces:
		taken.append(_circle(piece))
	for copy in clampi(with["Copies"], 0, 500):
		var i := rng.randi_range(0, pieces.size() - 1)
		var turn := rng.randf_range(-1.0, 1.0) * float(with["Turn up to"])
		turn = rounded(turn, with["Turn steps"])
		var grow := maxf(0.05, 1.0 + rng.randf_range(-1.0, 1.0) * with["Size \u00b1 %"] / 100.0)
		var piece := grown(turned(pieces[i], pieces[i].at, turn), grow)
		# Try a few places. A crowded circle ends up with fewer pieces.
		for attempt in 40:
			var off: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * sqrt(rng.randf()) * with["Radius"]
			var made := moved(piece, about + off - piece.at + Vector3.UP * (piece.at.y - about.y))
			var mine := _circle(made)
			if taken.any(func(other: Vector3) -> bool: return Vector2(mine.x - other.x, mine.y - other.y).length() < mine.z + other.z + with["Gap"]):
				continue
			if with["Drop to ground"] and ground.is_valid():
				var floor_at: float = ground.call(made.at)
				if is_nan(floor_at):
					continue
				made = moved(made, Vector3.UP * (floor_at - made.at.y))
			taken.append(mine)
			more.append([i, made])
			break

# x and z of its middle, and how far it reaches.
static func _circle(piece: Dictionary) -> Vector3:
	var box := bounds(piece)
	return Vector3(box.get_center().x, box.get_center().z, maxf(box.size.x, box.size.z) * 0.5)

static func _deal(count: int, rng: RandomNumberGenerator) -> Array[int]:
	var order: Array[int] = []
	order.assign(range(count))
	for i in range(count - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept := order[i]
		order[i] = order[j]
		order[j] = kept
	return order

static func _shuffle(now: Array[Dictionary], with: Dictionary, rng: RandomNumberGenerator) -> void:
	var before := now.duplicate()
	var count := now.size()
	# Each is dealt even when it is off, so turning one on leaves the others alone.
	var kinds := _deal(count, rng)
	var sizes := _deal(count, rng)
	var tints := _deal(count, rng)
	var turns := _deal(count, rng)
	var heights := _deal(count, rng)
	var places := _deal(count, rng)
	for i in count:
		var piece: Dictionary = before[i]
		if with["Kinds"] and Pieces.known(before[kinds[i]]):
			piece = swapped(piece, before[kinds[i]].kind)
		if with["Sizes"]:
			for axis in 3:
				var size := extent(before[sizes[i]], axis)
				if size > 0.0 and extent(piece, axis) > 0.0:
					piece = with_extent(piece, axis, size)
		if with["Colours"] and Pieces.known(piece) and Pieces.has_field(piece, "tint"):
			var other: Dictionary = before[tints[i]]
			if Pieces.known(other) and Pieces.has_field(other, "tint"):
				piece = piece.duplicate()
				piece.tint = Pieces.field(other, "tint")
		if with["Turns"]:
			piece = turned(piece, piece.at, before[turns[i]].yaw - piece.yaw)
		var to: Vector3 = piece.at
		if with["Places"]:
			to = Vector3(before[places[i]].at.x, to.y, before[places[i]].at.z)
			if not with["Heights off the ground"]:
				# A place includes how high it is, unless heights are dealt apart.
				to.y = before[places[i]].at.y
		if with["Heights off the ground"]:
			to.y = before[heights[i]].at.y
		now[i] = moved(piece, to - piece.at)

static func _spread(now: Array[Dictionary], with: Dictionary) -> void:
	var axis: int = with["Along"]
	if now.size() < 2:
		return
	var order: Array[int] = []
	order.assign(range(now.size()))
	var boxes: Array[AABB] = []
	for piece in now:
		boxes.append(bounds(piece))
	order.sort_custom(func(a: int, b: int) -> bool: return boxes[a].get_center()[axis] < boxes[b].get_center()[axis])
	var first := boxes[order[0]]
	var last := boxes[order[-1]]
	var gap: float = with["Gap"]
	if with["Equal"] == 1:
		if not with["Set gap"]:
			gap = (last.get_center()[axis] - first.get_center()[axis]) / (now.size() - 1)
		for k in now.size():
			var by := Vector3.ZERO
			by[axis] = first.get_center()[axis] + gap * k - boxes[order[k]].get_center()[axis]
			now[order[k]] = moved(now[order[k]], by)
		return
	if not with["Set gap"]:
		var filled := 0.0
		for box in boxes:
			filled += box.size[axis]
		gap = (last.end[axis] - first.position[axis] - filled) / (now.size() - 1)
	var line := first.position[axis]
	for k in now.size():
		var by := Vector3.ZERO
		by[axis] = line - boxes[order[k]].position[axis]
		now[order[k]] = moved(now[order[k]], by)
		line += boxes[order[k]].size[axis] + gap

static func _formula(now: Array[Dictionary], with: Dictionary, rng: RandomNumberGenerator) -> void:
	var sums := {}
	for key: String in WAYS["Formula"].options:
		sums[key] = sum(with[key])
	var count := now.size()
	for i in count:
		var before := now[i]
		var chance := rng.randf()
		var piece := before
		var to: Vector3 = before.at
		for axis in 3:
			if sums[AXES[axis]]:
				var value := worked(sums[AXES[axis]], to[axis], before, i, count, chance)
				if not is_nan(value):
					to[axis] = value
			var side: String = ["Width", "Height", "Depth"][axis]
			if sums[side] and extent(before, axis) > 0.0:
				var value := worked(sums[side], extent(before, axis), before, i, count, chance)
				if not is_nan(value):
					piece = with_extent(piece, axis, maxf(0.02, value))
		if sums["Turn"]:
			var value := worked(sums["Turn"], before.yaw, before, i, count, chance)
			if not is_nan(value):
				piece = turned(piece, piece.at, value - before.yaw)
		now[i] = moved(piece, to - before.at)
