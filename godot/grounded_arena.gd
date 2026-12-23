extends Node3D

# Loitering. A continuous bowl for fast crossings and wide turns.
# Climb walls and sheltered approaches occupy the outside of the circuit.
const Kit = preload("res://art/kit.gd")
const Architecture = preload("res://art/architecture.gd")
const Dawn = preload("res://art/dawn.gdshader")
const DeckSurface = preload("res://art/deck.gdshader")
const Stencil = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const Districts = preload("res://combat/districts.gd")
const Scenery = preload("res://art/scenery.gd")
const COMPASS := ["N", "W", "S", "E"]

const ARENA_HALF := 112.0
const RIM_STRAIGHT_HALF := 76.0
const CLIMB_GAP := 5.2
const CLIMB_RISES: Array[int] = [10, 18, 14, 22]
const BASIN_RADIUS := 40.0
const BANK_WIDTH := 20.0
const TERRACE_Y := 4.5
const RIM_HEIGHT := 3.4
const MAP_START := Vector2(-120, -120)
const MAP_SIZE := Vector2(240, 240)
const TEXELS := 4

# Colours of the ground outside, the wall round the edge and its coping.
var outside := Color("a08a78")
var wall_tint := Color("8f6a5a")
var coping := Color("efe0c2")
var architecture := Architecture.new()
var paving := ShaderMaterial.new()
var sky_material := ShaderMaterial.new()
var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
var motes := GPUParticles3D.new()
var occlusion := Image.create(int(MAP_SIZE.x * TEXELS), int(MAP_SIZE.y * TEXELS), false, Image.FORMAT_R8)

# Grapple socket -> arch/beacon group ID (mirrors Course.swing_points).
var swing_points: Dictionary[Vector3, int] = {}
var chase_obstacles: Array[AABB] = []
var ground_spawn_points: Array[Vector3] = []
var air_spawn_points: Array[Vector3] = []
# The Space's name.
var title := "Loitering"
# Set before entering the tree to add the Agents' districts.
var hunt := false
var districts: Districts
# Local X runs across the gap, local -Z follows the lane.
var climb_lanes: Array[Transform3D] = []
var _arch_id := 0
var _rng := RandomNumberGenerator.new()
var _projection_surfaces: Array[GeometryInstance3D] = []

func _ready() -> void:
	_rng.seed = 4219
	paving.shader = DeckSurface
	paving.set_shader_parameter("bowl", true)
	architecture.muted = true
	_setup_atmosphere()
	sky_material.set_shader_parameter("solar_axis", sun.basis.z)
	occlusion.fill(Color.WHITE)
	paving.set_shader_parameter("map_start", MAP_START)
	paving.set_shader_parameter("map_size", MAP_SIZE)

	_build_bowl()
	_build_perimeter_rim()
	_build_tactical_cover()
	_build_climbs()
	_build_grapple_canopy()
	_build_spawn_points()
	if hunt:
		districts = _make_districts()
		districts.build(self)

	architecture.finish(self)
	# Only the playable structures participate in the arrival. Keep the
	# landscape and sky stable to give the moving camera a fixed horizon.
	for part in find_children("*", "GeometryInstance3D", true, false):
		if part is MeshInstance3D or part is MultiMeshInstance3D:
			_projection_surfaces.append(part)
	_build_valley_floor()
	var scenery := Scenery.new()
	add_child(scenery)
	scenery.build(title)
	occlusion.generate_mipmaps()
	paving.set_shader_parameter("occlusion_map", ImageTexture.create_from_image(occlusion))
	occlusion = null
	_drifting_dust()

func _make_districts() -> Districts:
	return Districts.new()

func set_projection(material: ShaderMaterial) -> void:
	for part in _projection_surfaces:
		part.material_overlay = material

# The ground, the sky and the paint of this Space.
func _dress(ground: int, inner: Color, outer: Color, cover: String, paint: Dictionary, sky: Dictionary) -> void:
	paving.set_shader_parameter("ground", ground)
	for part: Array in [["ground_in", inner], ["ground_out", outer]]:
		var linear: Color = part[1].srgb_to_linear()
		paving.set_shader_parameter(part[0], Vector3(linear.r, linear.g, linear.b))
	architecture.cover_kind = cover
	architecture.palette = paint
	for key: String in sky:
		sky_material.set_shader_parameter(key, sky[key])

func _setup_atmosphere() -> void:
	var sky := Sky.new()
	sky_material.shader = Dawn
	sky.sky_material = sky_material
	atmosphere.background_mode = Environment.BG_SKY
	atmosphere.sky = sky
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	atmosphere.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	atmosphere.ambient_light_color = Color("c5cbe8")
	atmosphere.ambient_light_sky_contribution = 0.56
	atmosphere.ambient_light_energy = 1.02
	atmosphere.tonemap_mode = Environment.TONE_MAPPER_ACES
	atmosphere.tonemap_exposure = 0.98
	atmosphere.tonemap_white = 5.0
	atmosphere.adjustment_enabled = true
	atmosphere.adjustment_contrast = 1.04
	atmosphere.adjustment_saturation = 1.08
	atmosphere.glow_enabled = true
	atmosphere.glow_intensity = 0.34
	atmosphere.glow_strength = 0.88
	atmosphere.glow_hdr_threshold = 1.32
	atmosphere.ssao_enabled = true
	atmosphere.ssao_radius = 0.77
	atmosphere.ssao_intensity = 1.15
	atmosphere.ssao_power = 1.25
	atmosphere.fog_enabled = true
	atmosphere.fog_light_color = Color("e8b9b8")
	atmosphere.fog_light_energy = 0.58
	atmosphere.fog_density = 0.0022
	atmosphere.fog_height = 6.0
	atmosphere.fog_height_density = 0.012
	atmosphere.fog_aerial_perspective = 0.42
	atmosphere.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = atmosphere
	add_child(world)

	add_child(sun)
	sun.rotation_degrees = Vector3(-18.0, -148.0, 0.0)
	sun.light_color = Color("ffc88c")
	sun.light_energy = 2.65
	sun.light_angular_distance = 0.56
	sun.shadow_enabled = true
	sun.shadow_bias = 0.104
	sun.shadow_normal_bias = 1.25
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.10
	sun.directional_shadow_split_2 = 0.25
	sun.directional_shadow_split_3 = 0.55
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 176.0
	if title == "Loitering":
		# A clear morning with nowhere to be.
		_dress(0, Color("b99c7c"), Color("a67f66"), "kiosk", {Architecture.IVORY: Color("f1dfbf"), Architecture.INK: Color("7c5248"), Architecture.SHALE: Color("b5705a"), Architecture.LENS: Color("6fb0a6")},
			{"clouds": 0.5, "cloud_lit": Vector3(1.25, 1.0, 0.86), "cloud_dark": Vector3(0.86, 0.72, 0.78), "mid_air": Vector3(0.16, 0.42, 0.78), "top_air": Vector3(0.05, 0.22, 0.56), "band": Vector3(0.80, 0.74, 0.86)})
		atmosphere.fog_light_color = Color("f2cdb4")
		sun.rotation_degrees = Vector3(-34.0, -148.0, 0.0)

func _build_valley_floor() -> void:
	# Vast continuous valley bedrock outside and beneath the arena so there is
	# zero void anywhere in any direction.
	var floor_body := StaticBody3D.new()
	add_child(floor_body)
	Kit.hull(floor_body, Vector3(0, -1.15, 0), Vector3(900, 2, 900))
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = outside
	mat.roughness = 0.94
	mat.metallic = 0.04
	ground.material_override = mat
	ground.position.y = -0.15
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	# An apron outside the walls hides the deck underside from high swings.
	for i in range(4):
		var angle := i * PI * 0.5
		var frame := Basis(Vector3.UP, angle)
		var apron := Kit.box(self, frame * Vector3(0, 1.4, -130), Vector3(232, 3.2, 28), outside.darkened(0.22))
		apron.rotation.y = angle
		apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# The same ground with a square hole in the middle, for maps that go down.
func _valley_around(inner: float) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = outside
	mat.roughness = 0.94
	mat.metallic = 0.04
	var wide := 450.0 - inner
	for i in 4:
		var along := i % 2 == 0
		var side := 1.0 if i < 2 else -1.0
		var at := Vector3(0, -1.15, side * (inner + wide * 0.5)) if along else Vector3(side * (inner + wide * 0.5), -1.15, 0)
		var size := Vector3(900, 2, wide) if along else Vector3(wide, 2, inner * 2.0)
		Kit.hull(body, at, size)
		var ground := Kit.box(self, at, size, outside)
		ground.material_override = mat
		ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in range(4):
		var angle := i * PI * 0.5
		var apron := Kit.box(self, Basis(Vector3.UP, angle) * Vector3(0, 1.4, -130), Vector3(232, 3.2, 28), outside.darkened(0.22))
		apron.rotation.y = angle
		apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Whether a machine can land here without hitting something.
func spawn_clear(at: Vector3) -> bool:
	return not chase_obstacles.any(func(block: AABB) -> bool: return block.grow(1.0).has_point(at.slide(Vector3.UP)))

func _build_bowl() -> void:
	# A single indexed mesh keeps the floor and collision coincident. Ease
	# into and out of the bank so a downhill slide works at any bearing.
	const SIDES := 128
	const STEPS := 10
	var points := PackedVector3Array([Vector3.ZERO])
	var normals := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for row in STEPS + 2:
		var t := minf(1.0, float(row) / STEPS)
		var radius := BASIN_RADIUS + BANK_WIDTH * t
		var slope := TERRACE_Y * 6.0 * t * (1.0 - t) / BANK_WIDTH
		for i in SIDES:
			# Offset the seams so none lies on a compass axis, where a vertical
			# ray could slip between two triangles.
			var axis := Vector3.RIGHT.rotated(Vector3.UP, -TAU * (i + 0.5) / SIDES)
			# Finish beyond the collision rim and overlap the exterior apron.
			var r := (ARENA_HALF + 5.0) / maxf(absf(axis.x), absf(axis.z)) if row > STEPS else radius
			var at := axis * r
			at.y = ground_y_at(at)
			points.append(at)
			normals.append((Vector3.UP - axis * slope).normalized())
			var a := 1 + row * SIDES + i
			var b := 1 + row * SIDES + (i + 1) % SIDES
			if row == 0:
				indices.append_array(PackedInt32Array([0, a, b]))
			else:
				indices.append_array(PackedInt32Array([a - SIDES, a, b, a - SIDES, b, b - SIDES]))
	_floor(points, normals, indices)

# A floor of rings around the middle, out past the walls.
func _lathe(radii: Array[float], height: Callable) -> void:
	const SIDES := 128
	var points := PackedVector3Array([Vector3.UP * height.call(Vector3.ZERO)])
	var normals := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for row in radii.size() + 1:
		for i in SIDES:
			# Offset the seams so none lies on a compass axis, where a vertical
			# ray could slip between two triangles.
			var axis := Vector3.RIGHT.rotated(Vector3.UP, -TAU * (i + 0.5) / SIDES)
			var r := (ARENA_HALF + 5.0) / maxf(absf(axis.x), absf(axis.z)) if row == radii.size() else radii[row]
			var at := axis * r
			at.y = height.call(at)
			points.append(at)
			var slope: float = (height.call(axis * (r + 0.1)) - height.call(axis * (r - 0.1))) / 0.2
			normals.append((Vector3.UP - axis * slope).normalized())
			var a := 1 + row * SIDES + i
			var b := 1 + row * SIDES + (i + 1) % SIDES
			if row == 0:
				indices.append_array(PackedInt32Array([0, a, b]))
			else:
				indices.append_array(PackedInt32Array([a - SIDES, a, b, a - SIDES, b, b - SIDES]))
	_floor(points, normals, indices)

# Cover that stands on the floor wherever it is.
func _stand(at: Vector3, size: Vector3) -> void:
	_cover(Vector3(at.x, ground_y_at(at) + size.y * 0.5, at.z), size)

# Draw and collide with the same mesh.
func _floor(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = surface
	floor_mesh.material_override = paving
	add_child(floor_mesh)
	floor_mesh.create_trimesh_collision()

func _build_perimeter_rim() -> void:
	# The inner faces meet at (76, 112) and (112, 76). Extend the ends
	# into one another to seal the joints, including the upper barrier.
	var y := TERRACE_Y + RIM_HEIGHT * 0.5
	var diagonal := (ARENA_HALF + RIM_STRAIGHT_HALF) / sqrt(2.0)
	var bevel := (ARENA_HALF - RIM_STRAIGHT_HALF) * sqrt(2.0)
	for i in 8:
		var yaw := i * PI * 0.25
		var distance := ARENA_HALF if i % 2 == 0 else diagonal
		var span := RIM_STRAIGHT_HALF * 2.0 if i % 2 == 0 else bevel
		var at := Basis(Vector3.UP, yaw) * Vector3(0, y, -distance - 1.0)
		var size := Vector3(span + 2.0, RIM_HEIGHT, 2.0)
		var rim := solid(at, size)
		rim.rotation.y = yaw
		rim.set_meta("perimeter", true)
		Kit.box(rim, Vector3.ZERO, size, wall_tint)
		Kit.box(rim, Vector3.UP * (RIM_HEIGHT * 0.5 - 0.13), Vector3(size.x, 0.26, 2.08), coping)
		_containment_wall(at, size, yaw)

func _containment_wall(at: Vector3, size: Vector3, yaw := 0.0) -> void:
	# Invisible high boundary above the visible rim so swings stay in-bounds.
	const EXTRA_H := 160.0
	var body := solid(Vector3(at.x, TERRACE_Y + RIM_HEIGHT + EXTRA_H * 0.5, at.z), Vector3(size.x, EXTRA_H, size.z))
	body.rotation.y = yaw

func _build_tactical_cover() -> void:
	# Small groups of shelter outside the running line, with a way around
	# both ends. The north approach stays open from spawn to the horizon.
	for i in [1, 2, 3]:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_sector_cover(frame, Vector3(44, 3.6, -90), 14, 5)
		_sector_cover(frame, Vector3(55, 1.6, -82), 6, 5)
	_sector_cover(Basis.IDENTITY, Vector3(74, 4.0, -67), 6, 13)
	_sector_cover(Basis.IDENTITY, Vector3(65, 1.8, -75), 8, 5)

func _sector_cover(frame: Basis, placement: Vector3, width: float, depth: float) -> void:
	var height := placement.y
	placement.y = TERRACE_Y + height * 0.5
	_cover(frame * placement, (frame * Vector3(width, height, depth)).abs())

func _build_climbs() -> void:
	# One optional ascent per side. Exit the gap directly onto the bank.
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_climb(frame * Vector3(-31, TERRACE_Y, -90), frame, 20 + 2 * i, CLIMB_RISES[i])

func _climb(at: Vector3, frame: Basis, length: float, rise: float) -> void:
	# A 13.3 m/s push crosses the gap in about 0.34 s, near jump apex.
	# Stagger the roofs by one kick so the lower lip offers a bailout.
	climb_lanes.append(Transform3D(frame, at))
	const WIDTH := 4.4
	for side: float in [-1.0, 1.0]:
		var height := rise + (2.0 if side > 0.0 else 0.0)
		var center := at + frame * Vector3(side * (CLIMB_GAP + WIDTH) * 0.5, height * 0.5, 0)
		var size := Vector3(WIDTH, height, length)
		var footprint := (frame * size).abs()
		register_obstacle(center, footprint)
		bake_footprint(center, Vector2(footprint.x, footprint.z))
		var body := solid(center, size)
		body.basis = frame
		architecture.climb_wall(body, size)

func _build_grapple_canopy() -> void:
	# Suspended catches leave the entire flight path below them clear.
	_anchor(Vector3(0, 27, 0))

	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_build_bearings(i, frame)
		for socket: Vector3 in [Vector3(0, 31, -38), Vector3(0, 48, -64),
				Vector3(37, 35, -41), Vector3(-31, 39, -72), Vector3(60, 43, -72)]:
			_anchor(frame * socket)

# Repeat the same bearing on the deck and skyline. A player coming
# out of a long swing can find their original bearing at either height.
func _build_bearings(sector: int, frame: Basis) -> void:
	_bearing(sector, frame * Vector3(0, TERRACE_Y + 0.04, -70), true)
	for side: float in [-1.0, 1.0]:
		var foot := frame * Vector3(side * 61, TERRACE_Y, -115)
		var size := Vector3(3.6, 48, 3.6)
		var center := foot + Vector3.UP * size.y * 0.5
		# Scenery past the rim does not need collision or pathfinding.
		architecture.cover_at(Transform3D(Basis.IDENTITY, center), size)
		_bearing(sector, foot + frame * Vector3(0, 42, 1.86), false)

func _bearing(sector: int, at: Vector3, on_deck: bool) -> void:
	var letter := Label3D.new()
	letter.font = Stencil
	letter.text = COMPASS[sector]
	letter.font_size = 128
	letter.pixel_size = 0.055 if on_deck else 0.023
	letter.modulate = Kit.INK
	letter.outline_size = 0
	letter.double_sided = false
	letter.position = at
	letter.rotation = Vector3(-PI * 0.5 if on_deck else 0.0, sector * PI * 0.5, 0)
	add_child(letter)

func _anchor(at: Vector3) -> void:
	_arch_id += 1
	var body := solid(at, Vector3(3.0, 2.2, 3.0))
	body.rotation.y = PI * 0.25
	architecture.suspended_socket(body.transform)
	Kit.box(body, Vector3.DOWN * 1.06, Vector3(1.84, 0.12, 1.84), Color("fff4eb"), 1.15)
	var socket := at + Vector3.DOWN * 1.26
	body.add_to_group("swing_arch")
	body.set_meta("socket", socket)
	body.set_meta("arch_id", _arch_id)
	swing_points[socket] = _arch_id

func _build_spawn_points() -> void:
	# Keep each warning ring flat and visible above the curved bank.
	const RADII := [32.0, 63.0, 78.0]
	for i in 16:
		for ring in 3:
			var angle := TAU * (i + 0.5 * (ring % 2)) / 16.0
			var at: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, angle) * RADII[ring]
			at.y = ground_y_at(at) + 0.02
			ground_spawn_points.append(at)
	for i in 12:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12.0)
		air_spawn_points.append(axis * 43.0 + Vector3.UP * 15.0)
		air_spawn_points.append(axis.rotated(Vector3.UP, PI / 12) * 83.0 + Vector3.UP * 26.0)

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, 0.0, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, 72.0, ARENA_HALF * 2.0))

func ground_y_at(pos: Vector3) -> float:
	return TERRACE_Y * smoothstep(BASIN_RADIUS, BASIN_RADIUS + BANK_WIDTH, pos.slide(Vector3.UP).length())

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 24.0))

func contacts(feet: Vector3, hunter: Vector3, left_sole: Vector3, right_sole: Vector3) -> void:
	paving.set_shader_parameter("player_feet", feet)
	paving.set_shader_parameter("hunter_feet", hunter)
	paving.set_shader_parameter("left_sole", left_sole)
	paving.set_shader_parameter("right_sole", right_sole)

func update_sky(_height: float, _quick := false) -> void:
	# Grounded arena stays clear dawn without void danger tinting.
	pass

func register_obstacle(at: Vector3, size: Vector3) -> void:
	chase_obstacles.append(obstacle_box(at, size))

func obstacle_box(at: Vector3, size: Vector3) -> AABB:
	var extent := Vector3(size.x * 0.5 + 1.55, 1.0, size.z * 0.5 + 1.55)
	return AABB(at.slide(Vector3.UP) - extent, extent * 2.0)

func _cover(at: Vector3, size: Vector3) -> void:
	register_obstacle(at, size)
	bake_footprint(at, Vector2(size.x, size.z))
	architecture.cover(solid(at, size), size)

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	Kit.hull(body, Vector3.ZERO, size)
	return body

func bake_footprint(at: Vector3, size: Vector2) -> void:
	var half_extents := size * 0.5
	var center := Vector2(at.x, at.z) - MAP_START
	var area := half_extents + Vector2.ONE * 1.4
	var start := Vector2i(((center - area) * TEXELS).floor()).max(Vector2i.ZERO)
	var end := Vector2i(((center + area) * TEXELS).ceil()).min(occlusion.get_size())
	for z in range(start.y, end.y):
		for x in range(start.x, end.x):
			var offset := Vector2(x + 0.5, z + 0.5) / TEXELS - center
			var d := (offset.abs() - half_extents).max(Vector2.ZERO).length()
			var ao := 1.0 - 0.58 * exp(-d * 3.2)
			occlusion.set_pixel(x, z, Color(ao, ao, ao))

func _drifting_dust() -> void:
	var field := ParticleProcessMaterial.new()
	field.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	field.emission_box_extents = Vector3(102, 18, 102)
	field.direction = Vector3(-1, -0.25, 0.2)
	field.spread = 20.0
	field.initial_velocity_min = 1.4
	field.initial_velocity_max = 3.0
	field.gravity = Vector3(0, -0.14, 0)
	field.scale_min = 0.45
	field.scale_max = 1.35
	var dust := QuadMesh.new()
	dust.size = Vector2(0.02, 0.04)
	var surface := StandardMaterial3D.new()
	surface.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	surface.albedo_color = Color(1.0, 0.90, 0.72, 0.56)
	surface.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust.material = surface
	motes.position = Vector3(0, 16, 0)
	motes.process_material = field
	motes.draw_pass_1 = dust
	motes.amount = 2100
	motes.lifetime = 7.0
	motes.preprocess = 3.0
	motes.visibility_aabb = AABB(Vector3(-126, -26, -126), Vector3(252, 54, 252))
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
