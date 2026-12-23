extends "res://grounded_arena.gd"

# Resisting. Tight streets between two sets of walls that take turns to stand.
# Everything moves every few seconds, so no route and no cover lasts.
const Blocks = preload("res://combat/blocks.gd")
const MovingWalls = preload("res://combat/moving_walls.gd")
# In each quarter: middle, then width and depth.
const FIRST: Array[Vector4] = [Vector4(-18, -34, 20, 3), Vector4(30, -62, 3, 22), Vector4(-46, -58, 18, 3)]
const SECOND: Array[Vector4] = [Vector4(18, -34, 20, 3), Vector4(2, -58, 3, 24), Vector4(46, -80, 18, 3)]

var walls := MovingWalls.new()

func _init() -> void:
	title = "Resisting"

func _make_districts() -> Districts:
	return Blocks.new()

func ground_y_at(_pos: Vector3) -> float:
	return TERRACE_Y

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, TERRACE_Y + 0.02, 20.0))

func _setup_atmosphere() -> void:
	super()
	# A storm coming in, lit from underneath.
	outside = Color("45424a")
	wall_tint = Color("5f4d51")
	coping = Color("9a5a4a")
	_dress(3, Color("6b6b72"), Color("595a63"), "barricade", {Architecture.IVORY: Color("a5a09c"), Architecture.INK: Color("2b2a33"), Architecture.SHALE: Color("62606a"), Architecture.LENS: Color("d9a08a"), Architecture.BRASS: Color("8f4f42")},
		{"halo": 0.9, "clouds": 1.0, "cloud_lit": Vector3(1.0, 0.34, 0.18), "cloud_dark": Vector3(0.20, 0.09, 0.11), "near_sun": Vector3(1.5, 0.42, 0.14), "band": Vector3(0.72, 0.24, 0.18), "mid_air": Vector3(0.42, 0.13, 0.13), "top_air": Vector3(0.14, 0.05, 0.08)})
	atmosphere.ambient_light_color = Color("a9b3cc")
	atmosphere.ambient_light_energy = 0.90
	atmosphere.fog_light_color = Color("8a5550")
	atmosphere.fog_density = 0.0018
	atmosphere.ambient_light_sky_contribution = 0.12
	sun.rotation_degrees = Vector3(-12.0, -60.0, 0.0)
	sun.light_color = Color("ffb488")
	sun.light_energy = 2.2

func _build_bowl() -> void:
	_lathe([24.0, 48.0, 72.0, 96.0] as Array[float], ground_y_at)

func _build_tactical_cover() -> void:
	add_child(walls)
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		for side in 2:
			for spot: Vector4 in [FIRST, SECOND][side]:
				_wall(frame, spot, side)
		# Corner blocks that never move, stepped so they can be climbed.
		_stand(frame * Vector3(56, 0, -52), Vector3(8, 16, 8))
		_stand(frame * Vector3(56, 0, -44.5), (frame * Vector3(8, 8, 7)).abs())
		# A gate across each approach. Its bar is out of reach on foot.
		for x: float in [-9.0, 13.0]:
			_stand(frame * Vector3(x, 0, -76), Vector3(2.4, 13, 2.4))
		var bar := (frame * Vector3(24.4, 1.6, 2.4)).abs()
		architecture.cover(solid(frame * Vector3(2, TERRACE_Y + 13.8, -76), bar), bar)
	walls.reset()

func _wall(frame: Basis, spot: Vector4, side: int) -> void:
	var at := frame * Vector3(spot.x, 0, spot.y)
	at.y = ground_y_at(at)
	var size := (frame * Vector3(spot.z, 0, spot.w)).abs()
	walls.add(at, Vector2(size.x, size.z), side, obstacle_box(at, size), chase_obstacles)
