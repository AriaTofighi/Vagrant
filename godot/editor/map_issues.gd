extends RefCounted

# What is likely to be wrong with a map, as a list to click through. Also how
# far a player can jump, for the measuring tape.
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapView = preload("res://editor/map_view.gd")
const MapMath = preload("res://editor/map_math.gd")
const Motion = preload("res://tuning/motion.gd")

# The checks hold every Space to these.
const TRIANGLES := 40000
const BODIES := 450
const LANDINGS := 30
const VENTS := 8
# A machine this tall has to fit under whatever hangs over a landing spot.
const HEADROOM := 5.4

# Returns [{text, ids}], worst first.
static func find(view: MapView) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var file: MapFile = view.work.file
	var practice: bool = view.work.place == "Practice"
	var by_kind: Dictionary[String, Array] = {}
	for each: MapView.Shown in view.shown.values():
		by_kind.get_or_add(each.piece.kind, []).append(each)
	var some := func(kind: String) -> Array: return by_kind.get(kind, [])
	var say := func(words: String, ones: Array) -> void:
		out.append({"text": words, "ids": ones.map(func(each: MapView.Shown) -> int: return each.id)})
	if some.call("start").is_empty():
		say.call("There is no player start", [])
	elif some.call("start").size() > 1:
		say.call("More than one player start. The last one counts", some.call("start"))
	for each: MapView.Shown in some.call("start"):
		if _off_ground(view, each) > 0.6:
			say.call("The player start is not on the ground", [each])
	if practice:
		_practice(some, say)
	else:
		_space(view, by_kind, some, say)
	for each: MapView.Shown in view.shown.values():
		var piece := each.piece
		if not Pieces.known(piece):
			say.call("Unknown kind %s" % piece.kind, [each])
			continue
		if piece.kind in ["ramp", "rise", "way_up", "stairs", "bus"]:
			var way: Vector3 = piece.to - piece.at
			var steep := rad_to_deg(atan2(absf(way.y), way.slide(Vector3.UP).length()))
			if steep > Pieces.STEEPEST + 0.05:
				say.call("%s at %d\u00b0. Machines stop at %d\u00b0" % [Pieces.title(piece), roundi(steep), roundi(Pieces.STEEPEST)], [each])
		if piece.kind == "model" and (piece.get("path", "") == "" or not FileAccess.file_exists(piece.path) and not ResourceLoader.exists(piece.path)):
			say.call("A model with no file", [each])
	_twins(file, view, say)
	var cost := view.budget()
	if cost.triangles > TRIANGLES:
		say.call("%d triangles. The most is %d" % [cost.triangles, TRIANGLES], [])
	if cost.bodies > BODIES:
		say.call("%d solid parts. The most is %d" % [cost.bodies, BODIES], [])
	return out

static func _practice(some: Callable, say: Callable) -> void:
	if some.call("fight").size() != 1:
		say.call("Practice needs one squad area", some.call("fight"))
	var guns: Dictionary[int, bool] = {}
	for each: MapView.Shown in some.call("gun"):
		if guns.has(Pieces.field(each.piece, "gun")):
			say.call("Two pads for the same weapon", [each])
		guns[Pieces.field(each.piece, "gun")] = true
	if guns.size() < Pieces.GUNS.size():
		say.call("A weapon has no pad", some.call("gun"))

static func _space(view: MapView, by_kind: Dictionary[String, Array], some: Callable, say: Callable) -> void:
	var pads: Array = some.call("pad")
	var obstacles: Array[AABB] = []
	var overhead: Array[AABB] = []
	for each: MapView.Shown in view.shown.values():
		obstacles.append_array(each.obstacles)
		overhead.append_array(each.overhead)
	for each: MapView.Shown in pads:
		var at: Vector3 = each.piece.at
		var off := _off_ground(view, each)
		if off > 0.4:
			say.call("A landing spot in the air", [each])
		elif off < -0.3:
			say.call("A landing spot inside something", [each])
		elif at.y <= 1.0 and obstacles.any(func(box: AABB) -> bool: return box.grow(1.0).has_point(at.slide(Vector3.UP))):
			say.call("A landing spot too close to a wall, so nothing lands there", [each])
		elif overhead.any(func(box: AABB) -> bool: return _over(box, at)):
			say.call("A landing spot with too little room above", [each])
	# The ring of spots every Space has counts too, but only where it is clear.
	if view.stage and pads.size() + 24 < LANDINGS:
		say.call("Only %d landing spots of its own" % pads.size(), pads)
	var crates: Array = some.call("crate")
	for each: MapView.Shown in crates:
		if absf(_off_ground(view, each)) > 0.4:
			say.call("A crate that is not on the ground", [each])
	if not crates.is_empty() and crates.all(func(each: MapView.Shown) -> bool: return Pieces.field(each.piece, "health")):
		say.call("No crate can hold the upgrade", crates)
	elif crates.is_empty():
		say.call("There are no crates", [])
	if some.call("vent").size() + some.call("steam").size() > VENTS:
		say.call("More than %d steam vents" % VENTS, some.call("vent"))
	for kind: String in ["plate", "gun", "retry", "fight"]:
		if by_kind.has(kind):
			say.call("%s only works in Practice" % Pieces.KINDS[kind].name, by_kind[kind])

static func _over(box: AABB, at: Vector3) -> bool:
	var near := box.grow(0.6)
	return at.x > near.position.x and at.x < near.end.x and at.z > near.position.z and at.z < near.end.z \
		and box.end.y > at.y + 0.2 and box.position.y < at.y + HEADROOM

# How far over the ground a piece is. Below 0, it is inside something.
static func _off_ground(view: MapView, each: MapView.Shown) -> float:
	var at: Vector3 = each.piece.at
	var hit := view.surface(at + Vector3.UP * 1.0, Vector3.DOWN, {each.id: true})
	return at.y - hit.at.y if not hit.is_empty() else 99.0

# The same piece twice in the same place flickers and costs twice as much.
static func _twins(file: MapFile, view: MapView, say: Callable) -> void:
	var seen: Dictionary[String, MapView.Shown] = {}
	for each: MapView.Shown in view.shown.values():
		var plain := each.piece.duplicate()
		plain.yaw = wrapf(plain.yaw, -180.0, 180.0)
		var line := MapFile.line(plain)
		if seen.has(line):
			say.call("Two of the same %s in one place" % Pieces.title(plain).to_lower(), [seen[line], each])
		seen[line] = each

# --- Jumping -------------------------------------------------------------

# How long a jump stays up before it comes down to this height. -1 if it never
# gets there.
static func airtime(motion: Motion, height: float, second := false) -> float:
	var top := motion.jump * motion.jump / (2.0 * motion.gravity)
	var time := motion.jump / motion.gravity
	if second:
		var again := motion.air_jump if motion.air_jump > 0.0 else sqrt(2.0 * motion.gravity * 2.0)
		top += again * again / (2.0 * motion.gravity)
		time += again / motion.gravity
	return time + sqrt(2.0 * (top - height) / motion.fall_gravity) if height <= top else -1.0

# The least it takes to get from one point to another.
static func reach(from: Vector3, to: Vector3, motion := Motion.new()) -> String:
	var way := to - from
	var flat := way.slide(Vector3.UP).length()
	if way.y <= 0.45 and flat < 0.8:
		return "A step"
	var dash := motion.dash_speed * motion.dash_duration
	for each: Array in [["A jump at a run", false, motion.run_speed, 0.0], ["A jump at a sprint", false, motion.sprint_speed, 0.0],
			["A double jump", true, motion.sprint_speed, 0.0], ["A jump and a dash", false, motion.sprint_speed, dash],
			["A double jump and a dash", true, motion.sprint_speed, dash]]:
		var time := airtime(motion, way.y, each[1])
		if time >= 0.0 and flat <= each[2] * maxf(0.0, time - (motion.dash_duration if each[3] > 0.0 else 0.0)) + each[3]:
			return each[0]
	return "Too far to jump"
