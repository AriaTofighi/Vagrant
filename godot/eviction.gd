extends "res://grounded_arena.gd"

# Eviction. The Landlord's own yard, and there is only one of them. Each
# quarter of their health brings back the rule of an earlier Space: standing
# still, being seen, the floor giving way, and walls that move.
const Premises = preload("res://combat/premises.gd")
const Shutter = preload("res://combat/shutter.gd")
const MovingWalls = preload("res://combat/moving_walls.gd")
const RINGS: Array[float] = [40.0, 74.0, 92.0]
const LIP := 70.0
const FOOT := 52.0
const BASEMENT_Y := TERRACE_Y - 9.0
const WALLS: Array[Vector4] = [Vector4(-15, -26, 16, 3), Vector4(28, -30, 3, 16), Vector4(-34, -84, 3, 16)]
const OTHERS: Array[Vector4] = [Vector4(15, -26, 16, 3), Vector4(0, -42, 3, 14), Vector4(28, -88, 16, 3)]

# The Landlord's light, over the middle of the yard.
var eye := Vector3(0, TERRACE_Y + 44.0, 0)
var shutters: Array[Shutter] = []
var walls := MovingWalls.new()

func _init() -> void:
	title = "Eviction"

func _make_districts() -> Districts:
	return Premises.new()

func terrain_y(pos: Vector3) -> float:
	return BASEMENT_Y + (TERRACE_Y - BASEMENT_Y) * smoothstep(FOOT, LIP, pos.slide(Vector3.UP).length())

func ground_y_at(pos: Vector3) -> float:
	if shutters[0].closed and pos.slide(Vector3.UP).length() < LIP:
		return TERRACE_Y
	return terrain_y(pos)

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, TERRACE_Y + 0.02, 48.0))

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, BASEMENT_Y, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, 72.0 - BASEMENT_Y, ARENA_HALF * 2.0))

func _setup_atmosphere() -> void:
	super()
	# Night, with the lights on.
	outside = Color("2c2b4d")
	wall_tint = Color("4a3f66")
	coping = Color("8f7fae")
	_dress(4, Color("77768c"), Color("5f5e76"), "belongings", {Architecture.IVORY: Color("9a90c0"), Architecture.INK: Color("232140"), Architecture.SHALE: Color("4a4678"), Architecture.LENS: Color("c9b8ff"), Architecture.BRASS: Color("8a6f9e")},
		{"halo": 0.0, "stars": 1.4, "disc": Vector3(1.9, 1.8, 1.45), "disc_size": 0.17, "clouds": 0.25, "cloud_lit": Vector3(0.30, 0.26, 0.50), "cloud_dark": Vector3(0.12, 0.10, 0.24), "near_sun": Vector3(0.42, 0.36, 0.62), "band": Vector3(0.20, 0.15, 0.36), "mid_air": Vector3(0.06, 0.06, 0.18), "top_air": Vector3(0.02, 0.02, 0.08)})
	atmosphere.ambient_light_color = Color("a3a1c4")
	atmosphere.ambient_light_energy = 0.95
	atmosphere.ambient_light_sky_contribution = 0.15
	atmosphere.fog_light_color = Color("453a6b")
	atmosphere.fog_density = 0.0026
	sun.rotation_degrees = Vector3(-27.0, -157.0, 0.0)
	sun.light_color = Color("e4e2f2")
	sun.light_energy = 2.0

func _build_bowl() -> void:
	var radii: Array[float] = []
	for i in 10:
		radii.append(lerpf(FOOT, LIP, i / 9.0))
	_lathe(radii, terrain_y)

func _build_valley_floor() -> void:
	_valley_around(ARENA_HALF + 2.0)

# Nothing here hides an upgrade, so there is no reason to climb.
func _build_climbs() -> void:
	pass

func _build_tactical_cover() -> void:
	var shutter := Shutter.new()
	add_child(shutter)
	shutter.build(Vector3.UP * TERRACE_Y, LIP)
	shutters.append(shutter)
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_sector_cover(frame, Vector3(46, 4.0, -94), 14, 4)
		_sector_cover(frame, Vector3(-50, 4.0, -86), 5, 8)
	add_child(walls)
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		for side in 2:
			for spot: Vector4 in [WALLS, OTHERS][side]:
				var at := frame * Vector3(spot.x, 0, spot.y)
				at.y = terrain_y(at)
				var size := (frame * Vector3(spot.z, 0, spot.w)).abs()
				walls.add(at, Vector2(size.x, size.z), side, obstacle_box(at, size), chase_obstacles)
	walls.reset(false)

func _build_spawn_points() -> void:
	super()
	place_spawns()

func place_spawns() -> void:
	ground_spawn_points.clear()
	for ring in 3:
		for i in 16:
			var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.5 * (ring % 2)) / 16.0) * RINGS[ring]
			at.y = ground_y_at(at) + 0.02
			if spawn_clear(at) and not walls.walls.any(func(wall) -> bool: return wall.footprint.grow(1.0).has_point(at.slide(Vector3.UP))):
				ground_spawn_points.append(at)
