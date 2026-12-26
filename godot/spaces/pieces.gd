extends RefCounted

# Everything a map can be made of. A map is a list of pieces in a file under
# maps/, and build() turns each one into shapes, collision and places to land.
# The game and the map editor both build from here, so they always agree.
#
# A piece is a Dictionary:
#   kind   one of KINDS
#   at     where it stands. The middle of its foot, or of its top for HUNG kinds
#   yaw    degrees round the vertical, turning left
#   to     the far end, for the kinds that run between two points
# and the fields its kind lists below. A field left out has the value given here.
#
# To add a piece: give it an entry in KINDS, a function below and a line in
# build(). The editor's list, fields, handles and pictures follow from those. If
# it is not a plain box from its foot up, add it to box_of() as well.
const Lowpoly = preload("res://art/lowpoly.gd")
const MemoryRules = preload("res://spaces/memory_rules.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")

# --- Colours -------------------------------------------------------------

const CHIP := Color("2b3532")
const CHIP_TOP := Color("3b4844")
const CARD := Color("1f6b43")
const TIN := Color("8c9f96")
const SLEEVE := Color("1f5560")
const STRIPE := Color("b9d8c4")
const EDGE := Color("7df0ac")
const CONTACT := Color("a8924c")
const SOCKET := Color("04110a")
const RACK := Color("2c3443")
const RACK_COLD := Color("3b4657")
const STEEL := Color("46515f")
const PALE := Color("a7b4c4")
const DECK := Color("6d7b8c")
const LIGHT := Color("bfe8ff")
const WHITE := Color(0.93, 0.93, 0.93)
const BLACK := Color("1b1c20")
const TILE := Color("2d555d")
const CREAM := Color("ddd3bb")

# How wide the black outline of a white piece is.
const RIM := 0.28
# How far a bus runs level onto the platform at its high end.
const TAIL := 5.0
# Steeper than this and a machine cannot walk up.
const STEEPEST := 35.0

# --- What there is -------------------------------------------------------

const SURFACES: Array[String] = ["Plain", "Panel", "Rack", "Circuit", "Grate", "Glow", "Grid"]
const CONTACTS: Array[String] = ["None", "Box", "Exact"]
const GUNS: Array[String] = ["Carbine", "Shotgun", "Bow", "Blaster"]
const FAMILIES: Array[String] = ["Basic", "Memory Lane", "Server Central", "The White Room", "Practice", "Gameplay"]

# How the editor shows a field: its name, and either the choices or a lower limit.
const FIELDS := {
	"size": {"name": "Size", "low": 0.02},
	"width": {"name": "Width", "low": 0.02},
	"thick": {"name": "Thickness", "low": 0.02},
	"height": {"name": "Height", "low": 0.02},
	"length": {"name": "Length", "low": 0.5},
	"radius": {"name": "Radius", "low": 0.02},
	"top": {"name": "Top radius", "low": -1.0, "hint": "-1 is the same as the foot. 0 makes a point."},
	"sides": {"name": "Sides", "low": 3},
	"steps": {"name": "Steps", "low": 1},
	"landing": {"name": "Landing", "low": 0.0, "hint": "How far it runs level at the high end."},
	"sag": {"name": "Sag", "low": 0.0},
	"spread": {"name": "Spread", "low": 0.0},
	"inset": {"name": "Hanger inset", "low": 0.0, "hint": "How far the outer hangers stand in from the ends."},
	"opening": {"name": "Opening", "low": 0.1, "hint": "Width and height of the way through."},
	"scale": {"name": "Scale", "low": 0.01},
	"glow": {"name": "Glow", "low": 0.0},
	"tint": {"name": "Colour"},
	"edge": {"name": "Edge light"},
	"surface": {"name": "Surface", "choices": SURFACES},
	"contact": {"name": "Collision", "choices": CONTACTS},
	"gun": {"name": "Weapon", "choices": GUNS},
	"group_on": {"name": "Surge group", "low": 0, "high": 3, "hint": "Buses with the same number surge together. 0 to 3."},
	"solid": {"name": "Solid"},
	"route": {"name": "Machines go round", "hint": "Off for something they fit under or can walk up."},
	"far": {"name": "Distant scenery", "hint": "Casts no shadow. For shapes outside the map."},
	"rail": {"name": "Railing"},
	"hang": {"name": "Hangers"},
	"health": {"name": "Holds health", "hint": "Otherwise it is one of the places the upgrade can be."},
	"flat": {"name": "On the floor"},
	"text": {"name": "Text", "hint": "A control in braces, such as {Slide}, shows its key."},
	"path": {"name": "File"},
	"rate": {"name": "Slide speed", "low": 0.0, "hint": "How fast the plate slides from side to side."},
}

const KINDS := {
	"block": {"name": "Block", "family": "Basic", "hint": "A box of any size, colour and surface.",
		"fields": {"size": Vector3(6, 3, 6), "tint": STEEL, "surface": 0, "glow": 0.0, "solid": true, "route": true, "far": false}},
	"ramp": {"name": "Ramp", "family": "Basic", "hint": "A slope between two points on its top.", "to": Vector3(0, 5, -10),
		"fields": {"width": 6.0, "thick": 0.8, "tint": STEEL, "surface": 1, "glow": 0.0}},
	"pillar": {"name": "Pillar", "family": "Basic", "hint": "A column with as many sides as you like. A top radius makes a cone.",
		"fields": {"radius": 2.0, "height": 6.0, "top": -1.0, "sides": 8, "tint": STEEL, "surface": 0, "glow": 0.0, "solid": true, "route": true, "far": false}},
	"bar": {"name": "Bar", "family": "Basic", "hint": "A straight bar between two points. Nothing stops at it.", "to": Vector3(6, 0, 0),
		"fields": {"width": 0.2, "tint": LIGHT, "surface": 5, "glow": 1.0, "far": false}},
	"wall": {"name": "Invisible wall", "family": "Basic", "hint": "Solid, and only the editor shows it.",
		"fields": {"size": Vector3(8, 8, 1)}},
	"model": {"name": "Model", "family": "Basic", "hint": "A .glb or .gltf file. Drop one on the window to add it.",
		"fields": {"path": "", "scale": 1.0, "contact": 1}},

	"chip": {"name": "Chip", "family": "Memory Lane", "hint": "A platform with pins down two sides.",
		"fields": {"size": Vector3(24, 5, 20), "tint": CHIP, "edge": EDGE}},
	"platform": {"name": "Lit platform", "family": "Memory Lane", "hint": "A block with a lit edge.",
		"fields": {"size": Vector3(14, 5, 12), "tint": CHIP, "edge": EDGE}},
	"capacitor": {"name": "Capacitor", "family": "Memory Lane", "hint": "Its stripe turns to the middle of the map.",
		"fields": {"radius": 2.4, "height": 4.0, "tint": SLEEVE, "edge": EDGE}},
	"memory": {"name": "Module", "family": "Memory Lane", "hint": "On edge in its slot.",
		"fields": {"length": 16.0, "height": 8.0, "tint": CARD, "edge": EDGE}},
	"rise": {"name": "Grate ramp", "family": "Memory Lane", "hint": "A ramp that machines go round where they cannot fit under.", "to": Vector3(0, 5, -10),
		"fields": {"width": 7.0, "tint": Color(0.35686, 0.40529, 0.38235), "route": true}},
	"way_up": {"name": "Filled ramp", "family": "Memory Lane", "hint": "A ramp along the face of a chip, filled in below, up to a landing.", "to": Vector3(0, 5, -14),
		"fields": {"width": 7.0, "landing": 4.0, "tint": CHIP}},
	"bus": {"name": "Bus", "family": "Memory Lane", "hint": "The fast way across. It only surges on Memory Lane.", "to": Vector3(0, 5, -24),
		"fields": {"width": 6.0, "group_on": 0}},

	"rack": {"name": "Rack", "family": "Server Central", "hint": "A rack of computers on a low plinth.",
		"fields": {"size": Vector3(12, 22, 5), "tint": RACK_COLD}},
	"deck": {"name": "Walkway", "family": "Server Central", "hint": "Hung from above, with its light along one side.",
		"fields": {"size": Vector3(24, 0.6, 8), "tint": DECK, "edge": LIGHT, "rail": false, "hang": true, "inset": 1.0}},
	"railing": {"name": "Railing", "family": "Server Central", "hint": "Thin enough to go straight through.", "to": Vector3(12, 0, 0),
		"fields": {"tint": PALE}},
	"cable": {"name": "Cable", "family": "Server Central", "hint": "Sags between two points.", "to": Vector3(0, 12, -30),
		"fields": {"width": 0.45, "sag": 9.0, "tint": RACK}},
	"vent": {"name": "Steam vent", "family": "Server Central", "hint": "A grate in the floor with steam over it.", "fields": {}},
	"steam": {"name": "Steam", "family": "Server Central", "hint": "Large, faint puffs.",
		"fields": {"spread": 0.7, "width": 2.6}},

	"tablet": {"name": "White block", "family": "The White Room", "hint": "White with a black outline.",
		"fields": {"size": Vector3(16, 2.1, 14), "route": true}},
	"float": {"name": "Floating slab", "family": "The White Room", "hint": "Nothing holds it up.",
		"fields": {"size": Vector3(8, 0.9, 8)}},
	"door": {"name": "Doorway", "family": "The White Room", "hint": "Two posts and a lintel.",
		"fields": {"opening": Vector2(8, 10), "thick": 1.4, "tint": BLACK}},
	"stairs": {"name": "Stairs", "family": "The White Room", "hint": "White steps on a black ramp.", "to": Vector3(0, 6, -12),
		"fields": {"width": 8.0, "steps": 15}},

	"ladder": {"name": "Pool ladder", "family": "Practice", "hint": "Only paint. It leans over the wall on its right.",
		"fields": {"height": 4.0, "tint": CREAM}},
	"arrow": {"name": "Floor arrow", "family": "Practice", "hint": "Two painted bars that point the way.", "fields": {"tint": TILE}},
	"sign": {"name": "Sign", "family": "Practice", "hint": "Words on a wall or the floor.",
		"fields": {"text": "TEXT", "scale": 0.009, "flat": true, "tint": TILE}},
	"plate": {"name": "Target plate", "family": "Practice", "hint": "Something to shoot. Practice only.", "fields": {"rate": 0.0}},
	"gun": {"name": "Weapon pad", "family": "Practice", "hint": "Step on it to change weapon. Practice only, one of each.", "fields": {"gun": 0}},
	"retry": {"name": "Retry spot", "family": "Practice", "hint": "Whoever last stood on this area starts again at the far point, looking the way it faces.",
		"to": Vector3.ZERO, "fields": {"size": Vector3(10, 0.5, 10)}},
	"fight": {"name": "Squad area", "family": "Practice", "hint": "Where the practice squad fights. Practice only, one of them.",
		"fields": {"size": Vector3(72, 32, 72)}},

	"start": {"name": "Player start", "family": "Gameplay", "hint": "Where the player comes in, and which way they look. One for each map.", "fields": {}},
	"pad": {"name": "Landing spot", "family": "Gameplay", "hint": "A machine can drop in here. Put some on every platform a player can stay on.", "fields": {}},
	"crate": {"name": "Crate", "family": "Gameplay", "hint": "Worth a detour. The upgrade is in a different one each run.", "fields": {"health": false}},
	"detour": {"name": "Go round", "family": "Gameplay", "hint": "Machines on the floor route round this area.",
		"fields": {"size": Vector3(12, 1, 12)}},
}
# Kinds whose at is the middle of their top.
const HUNG: Array[String] = ["deck", "float"]
# Kinds that cannot be seen in the game. The editor draws a marker for them.
const UNSEEN: Array[String] = ["wall", "plate", "gun", "retry", "fight", "start", "pad", "crate", "detour"]

static func known(piece: Dictionary) -> bool:
	return KINDS.has(piece.kind)

static func field(piece: Dictionary, key: String) -> Variant:
	return piece[key] if piece.has(key) else KINDS[piece.kind].fields[key]

static func has_field(piece: Dictionary, key: String) -> bool:
	return KINDS[piece.kind].fields.has(key)

# Runs between two points.
static func spans(piece: Dictionary) -> bool:
	return KINDS[piece.kind].has("to")

static func title(piece: Dictionary) -> String:
	return KINDS[piece.kind].name if known(piece) else str(piece.kind)

static func fresh(kind: String, at: Vector3) -> Dictionary:
	var piece := {"kind": kind, "at": at, "yaw": 0.0}
	if KINDS[kind].has("to"):
		piece.to = at + KINDS[kind].to
	return piece

static func frame_of(piece: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(piece.get("yaw", 0.0))), piece.at)

# --- Measuring, for the editor -------------------------------------------

# The box a piece fills, in its own frame. Kinds that run between two points
# have none, because their ends say everything.
static func box_of(piece: Dictionary) -> AABB:
	var size := Vector3.ONE
	match piece.kind:
		"pillar", "capacitor":
			var radius: float = field(piece, "radius")
			size = Vector3(radius * 2.0, field(piece, "height"), radius * 2.0)
		"memory":
			size = Vector3(2.7, field(piece, "height"), field(piece, "length"))
		"door":
			var opening: Vector2 = field(piece, "opening")
			var thick: float = field(piece, "thick")
			size = Vector3(opening.x + thick * 2.0, opening.y + thick, thick)
		"ladder": size = Vector3(2.2, field(piece, "height") + 1.0, 1.1)
		"arrow": size = Vector3(2.8, 0.1, 1.5)
		"vent": size = Vector3(3.4, 0.2, 2.2)
		"steam": size = Vector3.ONE * maxf(1.0, field(piece, "spread") * 2.0)
		"model": size = Vector3.ONE * 2.0
		"sign":
			var across: float = 62.0 * field(piece, "scale") * maxi(1, str(field(piece, "text")).length())
			var tall: float = 96.0 * field(piece, "scale")
			size = Vector3(across, 0.1, tall) if field(piece, "flat") else Vector3(across, tall, 0.1)
			if not field(piece, "flat"):
				return AABB(-size * 0.5, size)
		"plate": size = Vector3(1.7, 2.6, 0.3)
		"start": size = Vector3(0.9, 1.9, 0.9)
		"gun": size = Vector3(2.8, 0.3, 2.8)
		"pad": size = Vector3(1.6, 0.2, 1.6)
		"crate": size = Vector3(1.6, 1.0, 1.1)
		_:
			if has_field(piece, "size"):
				size = field(piece, "size")
	return AABB(Vector3(-size.x * 0.5, -size.y if piece.kind in HUNG else 0.0, -size.z * 0.5), size)

# The world box round a piece, ends and all.
static func reach_of(piece: Dictionary) -> AABB:
	if spans(piece):
		var wide: float = field(piece, "width") * 0.5 if has_field(piece, "width") else 0.1
		var box := AABB(piece.at, Vector3.ZERO).expand(piece.to)
		if piece.kind == "retry":
			return box.merge(AABB(piece.at - field(piece, "size") * Vector3(0.5, 0, 0.5), field(piece, "size")))
		var way: Vector3 = (piece.to - piece.at).slide(Vector3.UP).normalized()
		var across := Vector3(absf(way.z), 0, absf(way.x)) * wide
		return AABB(box.position - across, box.size + across * 2.0)
	return frame_of(piece) * box_of(piece)

# The same piece with one face pulled out or pushed in, and the opposite face
# where it was. axis is 0 to 2 in the piece's own frame and side is -1 or 1.
static func stretched(piece: Dictionary, axis: int, side: int, by: float) -> Dictionary:
	var after := piece.duplicate()
	var key := ""
	var part := -1
	# How much of the pull each side of the piece takes.
	var both := false
	match piece.kind:
		"pillar", "capacitor":
			key = "height" if axis == 1 else "radius"
			both = axis != 1
		"memory":
			key = ["", "height", "length"][axis]
		"ladder":
			key = ["", "height", ""][axis]
		"door":
			key = ["opening", "opening", "thick"][axis]
			part = axis if axis < 2 else -1
		_:
			if has_field(piece, "size"):
				key = "size"
				part = axis
	if key == "":
		return after
	var low: float = FIELDS[key].low
	var value: Variant = field(piece, key)
	var old: float = value if part < 0 else value[part]
	var now := maxf(low, old + by)
	if part < 0:
		after[key] = now
	else:
		value[part] = now
		after[key] = value
	if both:
		return after
	var grown := now - old
	var way := Vector3.ZERO
	way[axis] = side
	if axis != 1:
		after.at = piece.at + frame_of(piece).basis * way * grown * 0.5
	elif (side < 0) != (piece.kind in HUNG):
		after.at = piece.at + Vector3.UP * side * grown
	return after

static func can_stretch(piece: Dictionary, axis: int) -> bool:
	match piece.kind:
		"pillar", "capacitor", "door": return true
		"memory": return axis > 0
		"ladder": return axis == 1
	return has_field(piece, "size") and not spans(piece)

# --- Building ------------------------------------------------------------

# on is the map, which extends spaces/realm.gd.
static func build(on, piece: Dictionary) -> void:
	if not known(piece):
		push_warning("%s has a piece of an unknown kind, %s." % [on.title, piece.kind])
		return
	var f := func(key: String) -> Variant: return field(piece, key)
	var at: Vector3 = piece.at
	var to: Vector3 = piece.get("to", at)
	var frame := frame_of(piece)
	match piece.kind:
		"block": _block(on, frame, f.call("size"), f.call("tint"), f.call("surface"), f.call("glow"), f.call("solid"), f.call("route"))
		"ramp":
			if _apart(at, to):
				on.ramp(at, to, f.call("width"), f.call("tint"), f.call("surface"), f.call("thick"), f.call("glow"))
		"pillar": _pillar(on, frame, piece)
		"bar": on.art.strip(at, to, f.call("width"), f.call("tint"), f.call("surface"), f.call("glow"))
		"wall":
			var size: Vector3 = f.call("size")
			var body: StaticBody3D = on.solid(at + Vector3.UP * size.y * 0.5, size)
			body.basis = frame.basis
		"model": _model(on, frame, f.call("path"), f.call("scale"), f.call("contact"))
		"chip": _chip(on, frame, f.call("size"), f.call("tint"), f.call("edge"))
		"platform": _platform(on, frame, f.call("size"), f.call("tint"), f.call("edge"))
		"capacitor": _capacitor(on, at, f.call("radius"), f.call("height"), f.call("tint"), f.call("edge"))
		"memory": _memory(on, frame, f.call("length"), f.call("height"), f.call("tint"), f.call("edge"))
		"rise":
			if _apart(at, to):
				_rise(on, at, to, f.call("width"), f.call("tint"), f.call("route"))
		"way_up":
			if _apart(at, to):
				_way_up(on, at, to, f.call("width"), f.call("landing"), f.call("tint"))
		"bus":
			if _apart(at, to):
				_bus(on, f.call("group_on"), at, to, f.call("width"))
		"rack": _rack(on, frame, f.call("size"), f.call("tint"))
		"deck": _deck(on, frame, piece)
		"railing": _railing(on, at, to, f.call("tint"))
		"cable": _cable(on, at, to, f.call("width"), f.call("sag"), f.call("tint"))
		"vent":
			on.art.box(frame.translated_local(Vector3.UP * 0.03), Vector3(3.4, 0.06, 2.2), RACK, Lowpoly.GRATE)
			_steam(on, at, 0.7, 2.6)
		"steam": _steam(on, at, f.call("spread"), f.call("width"))
		"tablet": _tablet(on, frame, f.call("size"), f.call("route"))
		"float":
			var size: Vector3 = f.call("size")
			_tablet(on, frame.translated(Vector3.DOWN * size.y), size, false)
		"door": _door(on, frame, f.call("opening"), f.call("thick"), f.call("tint"))
		"stairs":
			if _apart(at, to):
				_stairs(on, at, to, f.call("width"), f.call("steps"))
		"ladder": _ladder(on, frame, f.call("height"), f.call("tint"))
		"arrow":
			for side: float in [-1.0, 1.0]:
				on.art.box(Transform3D(frame.basis.rotated(Vector3.UP, -0.72 * side), frame * Vector3(side * 0.62, 0.015, 0)), Vector3(1.7, 0.03, 0.34), f.call("tint"))
		"sign": _sign(on, frame, f.call("text"), f.call("scale"), f.call("flat"), f.call("tint"))
		"plate": on.plates.append({"at": at, "yaw": frame.basis.get_euler().y, "rate": f.call("rate")})
		"gun": on.guns[f.call("gun")] = at
		"retry":
			var size: Vector3 = f.call("size")
			on.retries.append([AABB(at - Vector3(size.x, size.y, size.z) * 0.5, size), Transform3D(frame.basis, to + Vector3.UP * 0.02)])
		"fight":
			var size: Vector3 = f.call("size")
			on.fight = AABB(at - Vector3(size.x, 0, size.z) * 0.5, size)
		"start": on.start = Transform3D(frame.basis, at + Vector3.UP * 0.02)
		"pad": on.drop_pad(at)
		"crate": on.crates.append({"at": at, "health": f.call("health")})
		"detour": on.register_obstacle(at, _spread(frame.basis, f.call("size")))

# A ramp straight up or of no length has no direction to face.
static func _apart(from: Vector3, to: Vector3) -> bool:
	return (to - from).slide(Vector3.UP).length() > 0.05

# The straight-on box round something that has been turned.
static func _spread(turn: Basis, size: Vector3) -> Vector3:
	return turn.x.abs() * size.x + turn.y.abs() * size.y + turn.z.abs() * size.z

static func _block(on, frame: Transform3D, size: Vector3, tint: Color, surface: int, glow: float, solid: bool, route: bool) -> void:
	if solid:
		on.block(frame.origin, size, tint, surface, glow, frame.basis.get_euler().y, route)
	else:
		on.art.box(frame.translated(Vector3.UP * size.y * 0.5), size, tint, surface, glow)

static func _pillar(on, frame: Transform3D, piece: Dictionary) -> void:
	var foot: float = field(piece, "radius")
	var top: float = field(piece, "top")
	var height: float = field(piece, "height")
	if top < 0.0:
		top = foot
	on.art.prism(frame, foot, top, height, field(piece, "sides"), field(piece, "tint"), field(piece, "surface"), field(piece, "glow"))
	if field(piece, "solid"):
		on.column(frame.origin, maxf(foot, top), height, field(piece, "route"))

# --- Memory Lane ---------------------------------------------------------

# A block to stand on, with a lit edge so it reads against the dark.
static func _platform(on, frame: Transform3D, size: Vector3, tint: Color, edge: Color) -> void:
	on.block(frame.origin, size, tint, Lowpoly.PLAIN, 0.0, frame.basis.get_euler().y, frame.origin.y < 1.0)
	var top := frame.translated(Vector3.UP * size.y)
	on.art.box(top.translated(Vector3.UP * 0.01), Vector3(size.x - 0.8, 0.02, size.z - 0.8), CHIP_TOP if tint.is_equal_approx(CHIP) else tint, Lowpoly.PANEL)
	for side: float in [-1.0, 1.0]:
		on.art.box(top.translated_local(Vector3(side * size.x * 0.5, -0.2, 0)), Vector3(0.12, 0.16, size.z), edge, Lowpoly.GLOW, 0.8)
		on.art.box(top.translated_local(Vector3(0, -0.2, side * size.z * 0.5)), Vector3(size.x, 0.16, 0.12), edge, Lowpoly.GLOW, 0.8)

# With pins down two sides.
static func _chip(on, frame: Transform3D, size: Vector3, tint: Color, edge: Color) -> void:
	_platform(on, frame, size, tint, edge)
	for side: float in [-1.0, 1.0]:
		var count := int(size.z / 3.0)
		for i in count:
			var z := (i + 0.5) * size.z / count - size.z * 0.5
			on.art.box(frame.translated_local(Vector3(side * (size.x * 0.5 + 0.35), size.y * 0.25, z)), Vector3(0.7, size.y * 0.5, 1.0), TIN)

static func _capacitor(on, foot: Vector3, radius: float, height: float, tint: Color, edge: Color) -> void:
	var sides := 12 if radius < 4.0 else 20
	on.pillar(foot, radius, height, sides, tint)
	var top := foot + Vector3.UP * height
	on.art.prism(Transform3D(Basis.IDENTITY, top), radius * 0.9, radius * 0.9, 0.03, sides, TIN)
	on.art.prism(Transform3D(Basis.IDENTITY, top + Vector3.DOWN * 0.45), radius * 1.01, radius * 1.01, 0.2, sides, edge, Lowpoly.GLOW, 0.7)
	# The stripe that marks one leg, turned to the middle of the board.
	var inward := -foot.slide(Vector3.UP).normalized()
	if inward == Vector3.ZERO:
		inward = Vector3.BACK
	on.art.box(Transform3D(Basis.looking_at(inward, Vector3.UP), foot + inward * radius * 0.98 + Vector3.UP * height * 0.45), Vector3(radius * 0.5, height * 0.8, 0.12), STRIPE)

# A memory module on edge in its slot, running along its own z.
static func _memory(on, frame: Transform3D, length: float, height: float, tint: Color, edge: Color) -> void:
	on.block(frame.origin, Vector3(2.2, height, length), tint, Lowpoly.PLAIN, 0.0, frame.basis.get_euler().y)
	on.art.box(frame.translated(Vector3.UP * 0.4), Vector3(2.7, 0.8, length + 1.0), SOCKET)
	on.art.box(frame.translated(Vector3.UP * 1.1), Vector3(2.3, 0.6, length - 1.0), CONTACT)
	on.art.box(frame.translated(Vector3.UP * height), Vector3(2.3, 0.12, length), edge, Lowpoly.GLOW, 0.6)
	var count := int(length / 4.0)
	for i in count:
		on.art.box(frame.translated_local(Vector3(0, height * 0.55, (i + 0.5) * length / count - length * 0.5)), Vector3(2.4, height * 0.5, 2.6), CHIP)

# A plain ramp. Machines go round the part they cannot fit under.
static func _rise(on, from: Vector3, to: Vector3, width: float, tint: Color, route := true) -> void:
	# A little over the edge, so there is no seam to catch a foot on.
	on.ramp(from, to + (to - from).normalized() * 0.15, width, tint, Lowpoly.GRATE)
	_shade(on, from, to, width)
	if from.y > 1.0 or not route or to.y - from.y < 0.1:
		return
	var along := to - from
	var start := from + along * (0.9 / along.y)
	var end := from + along * minf(1.0, 5.4 / along.y)
	var across := along.slide(Vector3.UP).normalized().cross(Vector3.UP).abs() * width
	on.register_obstacle((start + end) * 0.5, (end - start).abs() + across)

# A ramp along the whole face of a chip, up to a landing at its corner. One that
# ran straight at the chip would leave corners for machines to get caught in.
static func _way_up(on, from: Vector3, to: Vector3, width: float, landing: float, tint: Color) -> void:
	_rise(on, from, to, width, Color(0.35686, 0.40529, 0.38235), false)
	var along := (to - from).slide(Vector3.UP).normalized()
	var yaw := Vector3.BACK.signed_angle_to(along, Vector3.UP)
	var ground := minf(from.y, to.y)
	var rise := to.y - ground
	if landing > 0.0 and rise > 0.0:
		var middle := to + along * landing * 0.5
		on.block(Vector3(middle.x, ground, middle.z), Vector3(width, rise, landing), tint, Lowpoly.PLAIN, 0.0, yaw, false)
	# Filled in below, in steps, so nothing walks in under it and gets stuck.
	var steps := ceili(rise / 0.8)
	if steps < 1:
		return
	var tread := from.distance_to(Vector3(to.x, from.y, to.z)) / steps
	for i in range(1, steps):
		var tall := rise * i / steps - 0.84
		if tall > 0.1:
			on.block(from + along * tread * (i + 0.5), Vector3(width, tall, tread), tint, Lowpoly.PLAIN, 0.0, yaw, false)

# Nothing should drop in under something low.
static func _shade(on, from: Vector3, to: Vector3, width: float) -> void:
	var steps := ceili(from.distance_to(to) / 2.0)
	for i in steps + 1:
		var at := from.lerp(to, float(i) / steps)
		if at.y > 0.1 and at.y < 7.0:
			on.low.append(Vector3(at.x, width * 0.5 + 1.5, at.z))

static func _bus(on, group: int, from: Vector3, to: Vector3, width: float) -> void:
	var bus := MemoryRules.Bus.new()
	bus.group = group
	bus.half = width * 0.5
	bus.points.append(from)
	if not is_equal_approx(from.y, to.y):
		# Level off before the platform, so there is no lip at the join.
		var back := (from - to).slide(Vector3.UP)
		bus.points.append(to + back.normalized() * minf(TAIL, back.length() * 0.5))
	bus.points.append(to)
	bus.measure()
	var shapes := Lowpoly.new(group)
	shapes.material.shader = MemoryRules.BusPaint
	var raised := from.y > 0.5
	for i in bus.points.size() - 1:
		var a := bus.points[i]
		var b := bus.points[i + 1]
		var turn := Basis.looking_at(b - a, Vector3.UP)
		var thick := MemoryRules.Bus.THICK if raised else 0.06
		var size := Vector3(width, thick, a.distance_to(b))
		var middle := (a + b) * 0.5
		# Drawn a little proud of the platforms it runs onto.
		shapes.box(Transform3D(turn, middle + turn.y * (0.04 - thick * 0.5)), size, TIN)
		if raised:
			var body: StaticBody3D = on.solid(middle - turn.y * thick * 0.5, size)
			body.basis = turn
			_shade(on, a, b, width)
	bus.paint = shapes.material
	bus.paint.set_shader_parameter("from_at", from)
	var flat := (to - from).slide(Vector3.UP)
	bus.paint.set_shader_parameter("way", flat.normalized())
	bus.paint.set_shader_parameter("reach", flat.length())
	on.add_drawn(shapes.body(on.holder))
	on.buses.append(bus)

# --- Server Central ------------------------------------------------------

static func _rack(on, frame: Transform3D, size: Vector3, tint: Color) -> void:
	on.block(frame.origin, size, tint, Lowpoly.RACK, 0.0, frame.basis.get_euler().y)
	# A plinth, wide enough to read as a foot and too low to trip on.
	on.art.box(frame.translated(Vector3.UP * 0.1), Vector3(size.x + 0.8, 0.2, size.z + 0.8), RACK)

# A hanging walkway, by the middle of its top. Its light is on the near edge.
static func _deck(on, frame: Transform3D, piece: Dictionary) -> void:
	var size: Vector3 = field(piece, "size")
	var half := size * 0.5
	on.block(frame.origin + Vector3.DOWN * size.y, size, field(piece, "tint"), Lowpoly.GRATE, 0.0, frame.basis.get_euler().y, false)
	on.art.strip(frame * Vector3(-half.x, -0.3, half.z), frame * Vector3(half.x, -0.3, half.z), 0.16, field(piece, "edge"), Lowpoly.GLOW, 1.0)
	if field(piece, "rail"):
		_railing(on, frame * Vector3(-half.x, 0, -half.z), frame * Vector3(half.x, 0, -half.z), PALE)
	if field(piece, "hang"):
		var out: float = half.x - field(piece, "inset")
		for x: float in [-out, 0.0, out]:
			var from := frame * Vector3(x, -0.5, -half.z)
			on.art.strip(from, Vector3(from.x, on.CEILING, from.z), 0.14, STEEL, Lowpoly.PLAIN, 0.0)

# Thin enough to go straight through, and it does.
static func _railing(on, from: Vector3, to: Vector3, tint: Color) -> void:
	for y: float in [0.55, 1.1]:
		on.art.strip(from + Vector3.UP * y, to + Vector3.UP * y, 0.07, tint, Lowpoly.PLAIN, 0.0)

# A cable that sags between two points.
static func _cable(on, from: Vector3, to: Vector3, thick: float, sag: float, tint: Color) -> void:
	var last := from
	for k in range(1, 5):
		var t := k / 4.0
		var next := from.lerp(to, t) + Vector3.DOWN * sag * t * (1.0 - t)
		on.art.strip(last, next, thick, tint, Lowpoly.PLAIN, 0.0)
		last = next

# A few large, faint puffs. They never get thick enough to hide a machine.
static func _steam(on, at: Vector3, spread: float, width: float) -> void:
	var push := ParticleProcessMaterial.new()
	push.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	push.emission_sphere_radius = spread
	push.direction = Vector3.UP
	push.spread = 9.0
	push.initial_velocity_min = 1.8
	push.initial_velocity_max = 3.2
	push.gravity = Vector3(0.25, 0.2, 0.0)
	push.angle_max = 360.0
	push.scale_min = 0.6
	push.scale_max = 1.2
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = fade
	push.color_ramp = ramp_texture
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * width
	puff.material = _steam_paint()
	var steam := GPUParticles3D.new()
	steam.process_material = push
	steam.draw_pass_1 = puff
	steam.amount = 9
	steam.lifetime = 3.4
	steam.preprocess = 3.4
	steam.visibility_aabb = AABB(Vector3(-width - spread, -width, -width - spread) * 1.5, Vector3(width + spread, width + 8.0, width + spread) * 3.0)
	steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steam.position = at
	on.holder.add_child(steam)

static var _steam_look: StandardMaterial3D

static func _steam_paint() -> StandardMaterial3D:
	if _steam_look:
		return _steam_look
	var soft := Gradient.new()
	soft.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var blob := GradientTexture2D.new()
	blob.gradient = soft
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(0.5, 0.0)
	# Small, so it looks as coarse as everything else.
	blob.width = 16
	blob.height = 16
	_steam_look = StandardMaterial3D.new()
	_steam_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_steam_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_steam_look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_steam_look.vertex_color_use_as_albedo = true
	_steam_look.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_steam_look.albedo_texture = blob
	_steam_look.albedo_color = Color(0.72, 0.82, 0.94, 0.13)
	return _steam_look

# --- The White Room ------------------------------------------------------

# A white top with a black outline, so its edge shows against white floor.
static func _tablet(on, frame: Transform3D, size: Vector3, route: bool) -> void:
	on.art.box(frame.translated(Vector3.UP * (size.y - 0.03) * 0.5), size - Vector3.UP * 0.03, BLACK)
	on.art.box(frame.translated(Vector3.UP * (size.y - 0.1)), Vector3(size.x - RIM * 2.0, 0.2, size.z - RIM * 2.0), WHITE, Lowpoly.GRID)
	var middle := frame.translated(Vector3.UP * size.y * 0.5)
	if route:
		# White sides, inside the black corners.
		var tall := size.y - RIM * 2.0
		on.art.box(middle, Vector3(size.x + 0.04, tall, size.z - RIM * 2.0), WHITE)
		on.art.box(middle, Vector3(size.x - RIM * 2.0, tall, size.z + 0.04), WHITE)
	var body: StaticBody3D = on.solid(middle.origin, size)
	body.basis = frame.basis
	if route:
		on.register_obstacle(middle.origin, _spread(frame.basis, size))
	else:
		_over(on, frame.origin, _spread(frame.basis, size))

static func _over(on, foot: Vector3, size: Vector3) -> void:
	on.overhead.append(AABB(foot - Vector3(size.x, 0, size.z) * 0.5, size))

# Two posts and a lintel, along its own x, by the middle of the opening.
static func _door(on, frame: Transform3D, opening: Vector2, thick: float, tint: Color) -> void:
	var yaw := frame.basis.get_euler().y
	for side: float in [-1.0, 1.0]:
		on.block(frame * Vector3(side * (opening.x + thick) * 0.5, 0, 0), Vector3(thick, opening.y, thick), tint, Lowpoly.PLAIN, 0.0, yaw)
	var lintel := Vector3(opening.x + thick * 2.0, thick, thick)
	on.block(frame.origin + Vector3.UP * opening.y, lintel, tint, Lowpoly.PLAIN, 0.0, yaw, false)
	_over(on, frame.origin + Vector3.UP * opening.y, _spread(frame.basis, lintel))

# White steps on a black ramp. The ramp is what feet meet, halfway up each step.
static func _stairs(on, from: Vector3, to: Vector3, width: float, steps: int) -> void:
	on.ramp(from, to, width, BLACK)
	var along := to - from
	var run := along.slide(Vector3.UP).length() / steps
	var turn := Basis(Vector3.UP, Vector3.BACK.signed_angle_to(along.slide(Vector3.UP), Vector3.UP))
	for i in steps:
		var top := from + along * ((i + 0.5) / steps)
		on.art.box(Transform3D(turn, top + Vector3.DOWN * 0.12), Vector3(width - RIM * 2.0, 0.36, run), WHITE)
	for i in 6:
		var foot := from + along * ((i + 0.5) / 6.0)
		_over(on, foot + Vector3.DOWN * 1.5, _spread(turn, Vector3(width, 2.0, run * steps / 6.0)))

# --- Practice ------------------------------------------------------------

# A pool ladder. Only paint: the walls of the pool are low enough to climb.
static func _ladder(on, frame: Transform3D, height: float, tint: Color) -> void:
	for across: float in [-0.5, 0.5]:
		on.art.strip(frame * Vector3(0, 0.4, across), frame * Vector3(0, height + 0.9, across), 0.1, tint, Lowpoly.PLAIN, 0.0)
		on.art.strip(frame * Vector3(0, height + 0.9, across), frame * Vector3(1.1, height + 0.9, across), 0.1, tint, Lowpoly.PLAIN, 0.0)
	for i in floori((height - 0.6) / 0.75) + 1:
		on.art.strip(frame * Vector3(0, 0.6 + 0.75 * i, -0.5), frame * Vector3(0, 0.6 + 0.75 * i, 0.5), 0.1, tint, Lowpoly.PLAIN, 0.0)

static func _sign(on, frame: Transform3D, text: String, scale: float, flat: bool, tint: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = DISPLAY
	label.font_size = 96
	label.pixel_size = scale
	label.outline_size = 0
	label.modulate = tint
	label.position = frame.origin + (Vector3.UP * 0.05 if flat else Vector3.ZERO)
	label.rotation = Vector3(-PI * 0.5 if flat else 0.0, frame.basis.get_euler().y, 0.0)
	on.holder.add_child(label)
	on.signs[label] = text

# --- Models --------------------------------------------------------------

static var _models: Dictionary[String, PackedScene] = {}

# A build from source reads a model straight from its file, so a new version shows
# without importing it first. An exported game has only the imported one.
static func model(path: String) -> Node3D:
	if path == "":
		return null
	if not _models.has(path):
		var scene: PackedScene
		if ResourceLoader.exists(path) and not (OS.has_feature("editor") and FileAccess.file_exists(path)):
			scene = load(path) as PackedScene
		elif FileAccess.file_exists(path):
			var reader := GLTFDocument.new()
			var state := GLTFState.new()
			if reader.append_from_file(path, state) == OK:
				var made := reader.generate_scene(state)
				if made:
					for child in made.find_children("*", "", true, false):
						child.owner = made
					scene = PackedScene.new()
					scene.pack(made)
					made.free()
		if not scene:
			push_warning("Could not read the model %s." % path)
		_models[path] = scene
	return _models[path].instantiate() as Node3D if _models[path] else null

# Read a model again, after its file has changed.
static func forget_model(path: String) -> void:
	_models.erase(path)

static func _model(on, frame: Transform3D, path: String, scale: float, contact: int) -> void:
	var made := model(path)
	if not made:
		return
	made.transform = frame.scaled_local(Vector3.ONE * scale)
	on.holder.add_child(made)
	if contact == 0:
		return
	var parts := made.find_children("*", "MeshInstance3D", true, false)
	if made is MeshInstance3D:
		parts.append(made)
	var faces := PackedVector3Array()
	var box := AABB()
	for part: MeshInstance3D in parts:
		if not part.mesh:
			continue
		# Its place inside the model, whether or not the map is in the tree yet.
		var place := Transform3D.IDENTITY
		var up: Node = part
		while up != made:
			if up is Node3D:
				place = up.transform * place
			up = up.get_parent()
		place = Transform3D(Basis.from_scale(Vector3.ONE * scale), Vector3.ZERO) * place
		if contact == 2:
			for corner in part.mesh.get_faces():
				faces.append(place * corner)
		var part_box: AABB = place * part.mesh.get_aabb()
		box = part_box if box.size == Vector3.ZERO else box.merge(part_box)
	if box.size == Vector3.ZERO:
		return
	var middle := frame * box.get_center()
	if contact == 1:
		var body: StaticBody3D = on.solid(middle, box.size)
		body.basis = frame.basis
	else:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		on.shaped(frame, shape)
	if frame.origin.y + box.position.y < 1.5 and box.size.y > 0.6:
		on.register_obstacle(middle, _spread(frame.basis, box.size))
