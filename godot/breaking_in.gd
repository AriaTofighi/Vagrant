extends "res://grounded_arena.gd"

# Breaking In. Three levels around a deep shaft, each closed by a shutter in
# the floor. The first shutter covers nearly everything, so the hunt starts on
# open ground. Each Agent that falls opens the way down to the next.
const Vaults = preload("res://combat/vaults.gd")
const Shutter = preload("res://combat/shutter.gd")
const LEVEL := 8.0
const MIDDLE_Y := TERRACE_Y - LEVEL
const BOTTOM_Y := MIDDLE_Y - LEVEL
# Where each bank starts and ends.
const OUTER_LIP := 82.0
const OUTER_FOOT := 66.0
const INNER_LIP := 46.0
const INNER_FOOT := 30.0
const MIDDLE_RADIUS := 56.0

var shutters: Array[Shutter] = []
# Obstacles that only matter once their level is open.
var buried: Array[Array] = [[], [], []]

func _init() -> void:
	title = "Breaking In"

func _make_districts() -> Districts:
	return Vaults.new()

# The ground itself, ignoring shutters.
func terrain_y(pos: Vector3) -> float:
	var out := pos.slide(Vector3.UP).length()
	return BOTTOM_Y + LEVEL * (smoothstep(INNER_FOOT, INNER_LIP, out) + smoothstep(OUTER_FOOT, OUTER_LIP, out))

func ground_y_at(pos: Vector3) -> float:
	var out := pos.slide(Vector3.UP).length()
	for shutter in shutters:
		if shutter.closed and out < shutter.radius:
			return shutter.position.y
	return terrain_y(pos)

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, TERRACE_Y + 0.02, 60.0))

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, BOTTOM_Y, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, 72.0 - BOTTOM_Y, ARENA_HALF * 2.0))

func _setup_atmosphere() -> void:
	super()
	# A cold early hour, with warm light coming up from below.
	outside = Color("34465a")
	wall_tint = Color("4f667b")
	coping = Color("b98a50")
	_dress(2, Color("8b9095"), Color("6c747c"), "safe", {Architecture.IVORY: Color("8fa5b5"), Architecture.INK: Color("26364a"), Architecture.SHALE: Color("4d647a"), Architecture.LENS: Color("a9dcf0"), Architecture.BRASS: Color("b98a50")},
		{"halo": 0.0, "disc_size": 0.0, "near_sun": Vector3(0.07, 0.11, 0.17), "band": Vector3(0.07, 0.11, 0.17), "mid_air": Vector3(0.03, 0.05, 0.09), "top_air": Vector3(0.02, 0.03, 0.06)})
	atmosphere.ambient_light_color = Color("c3c6cc")
	atmosphere.ambient_light_energy = 0.95
	atmosphere.fog_light_color = Color("59616e")
	sun.rotation_degrees = Vector3(-46.0, 32.0, 0.0)
	sun.light_color = Color("ffe9cc")
	sun.light_energy = 1.6
	for i in 4:
		var glow := OmniLight3D.new()
		glow.position = Vector3(0, BOTTOM_Y + 6.0, -20).rotated(Vector3.UP, TAU * i / 4.0)
		glow.light_color = Color("ffb35c")
		glow.light_energy = 5.0
		glow.omni_range = 34.0
		add_child(glow)

func _build_bowl() -> void:
	var radii: Array[float] = []
	for i in 9:
		radii.append(lerpf(INNER_FOOT, INNER_LIP, i / 8.0))
	for i in 9:
		radii.append(lerpf(OUTER_FOOT, OUTER_LIP, i / 8.0))
	_lathe(radii, terrain_y)

# The valley floor has to leave room for the shaft.
func _build_valley_floor() -> void:
	_valley_around(ARENA_HALF + 2.0)

func _build_tactical_cover() -> void:
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_sector_cover(frame, Vector3(46, 3.2, -92), 14, 4)
		_sector_cover(frame, Vector3(66, 2.2, -76), 6, 5)
	# The levels below. Nothing here reaches the shutter above it.
	for i in 8:
		var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.5) / 8.0)
		_bury(1, out * MIDDLE_RADIUS, Vector3(4.0, 5.0 if i % 2 else 3.0, 4.0))
	for i in 4:
		var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.5) / 4.0)
		_bury(2, out * 21.0, Vector3(5.0, 4.4, 5.0))
	for level: Vector2 in [Vector2(OUTER_LIP, TERRACE_Y), Vector2(INNER_LIP, MIDDLE_Y)]:
		var shutter := Shutter.new()
		add_child(shutter)
		shutter.build(Vector3.UP * level.y, level.x)
		shutters.append(shutter)

func _bury(level: int, at: Vector3, size: Vector3) -> void:
	var center := Vector3(at.x, terrain_y(at) + size.y * 0.5, at.z)
	buried[level].append(obstacle_box(center, size))
	bake_footprint(center, Vector2(size.x, size.z))
	architecture.cover(solid(center, size), size)

func _build_grapple_canopy() -> void:
	super()
	# A lower set, for the way back up.
	for i in 6:
		_anchor(Vector3(0, 15, -MIDDLE_RADIUS).rotated(Vector3.UP, TAU * i / 6.0))

func _build_spawn_points() -> void:
	super()
	place_spawns()

# Drop pads follow the floor down as the shutters open.
func place_spawns() -> void:
	ground_spawn_points.clear()
	var radii: Array[float] = [36.0, 60.0, 90.0]
	if not shutters[1].closed:
		radii = [16.0, 38.0, 56.0, 90.0]
	elif not shutters[0].closed:
		radii = [38.0, 56.0, 74.0, 92.0]
	for ring in radii.size():
		for i in 16:
			var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.5 * (ring % 2)) / 16.0) * radii[ring]
			at.y = ground_y_at(at) + 0.02
			if spawn_clear(at):
				ground_spawn_points.append(at)
