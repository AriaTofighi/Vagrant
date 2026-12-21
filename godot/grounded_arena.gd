extends Node3D

# Grounded 148 x 148 m sculpted valley/bowl combat arena with no void pits.
# Keeps a wide paved central basin for fast kiting, four gentle downhill-slide
# ramps up to elevated perimeter terraces, angled octagonal wall-kick rims,
# tactical cover, and a dense overhead grapple canopy tethered to tall pylons.
const Kit = preload("res://art/kit.gd")
const Architecture = preload("res://art/architecture.gd")
const Dawn = preload("res://art/dawn.gdshader")
const DeckSurface = preload("res://art/deck.gdshader")

const ARENA_HALF := 74.0
const BASIN_HALF := 32.0
const RAMP_HALF_WIDTH := 14.0
const RAMP_RUN := 16.0
const TERRACE_Y := 4.5
const RIM_HEIGHT := 9.0
const MAP_START := Vector2(-80.0, -80.0)
const MAP_SIZE := Vector2(160.0, 160.0)
const TEXELS := 4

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
var _arch_id := 0
var _horizon_groups := {}
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 4219
	_setup_atmosphere()
	paving.shader = DeckSurface
	occlusion.fill(Color.WHITE)
	paving.set_shader_parameter("map_start", MAP_START)
	paving.set_shader_parameter("map_size", MAP_SIZE)

	_build_valley_floor()
	_build_horizon_ridges()
	_build_bowl_decks()
	_build_perimeter_rim()
	_build_tactical_cover()
	_build_grapple_canopy()
	_build_spawn_points()

	architecture.finish(self)
	_batch_horizon()
	occlusion.generate_mipmaps()
	paving.set_shader_parameter("occlusion_map", ImageTexture.create_from_image(occlusion))
	occlusion = null
	_drifting_dust()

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
	sun.directional_shadow_max_distance = 128.0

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
	mat.albedo_color = Color("4c4959")
	mat.roughness = 0.94
	mat.metallic = 0.04
	ground.material_override = mat
	ground.position.y = -0.15
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	# Stepped outer apron surrounding the 156 x 156 m citadel walls.
	for i in range(4):
		var angle := i * PI * 0.5
		var frame := Basis(Vector3.UP, angle)
		var apron := Kit.box(self, frame * Vector3(0, 1.4, -92), Vector3(180, 3.2, 28), Color("3c3f52"))
		apron.rotation.y = angle
		apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_horizon_ridges() -> void:
	var stone := Color("6d616b")
	var terracotta := Color("8d665c")
	var basalt := Color("33374c")
	var slate := Color("4c5368")
	var amber := Color("ffb251")

	# Continuous ring of grounded canyon mesas and stepped mountain silhouettes.
	for ring in range(2):
		var count := 32 if ring == 0 else 28
		var dist_min := 135.0 if ring == 0 else 245.0
		var dist_max := 215.0 if ring == 0 else 380.0
		for i in range(count):
			var angle := (float(i) + _rng.randf_range(-0.28, 0.28)) * TAU / float(count)
			var dir := Vector3(sin(angle), 0, -cos(angle))
			var dist := _rng.randf_range(dist_min, dist_max)
			var at := dir * dist
			var h := _rng.randf_range(18.0, 56.0) if ring == 0 else _rng.randf_range(48.0, 128.0)
			var w := _rng.randf_range(34.0, 68.0) if ring == 0 else _rng.randf_range(58.0, 118.0)
			var d := _rng.randf_range(28.0, 56.0) if ring == 0 else _rng.randf_range(44.0, 86.0)
			var yaw := -angle + _rng.randf_range(-0.35, 0.35)
			var frame := Basis(Vector3.UP, yaw)
			var tint := basalt if ring == 0 and i % 2 == 0 else (slate if ring == 0 else stone)
			_piece(at + Vector3.UP * (h * 0.5 - 1.0), Vector3(w, h, d), tint, frame)
			# Upper mesa plateau cap for sculpted canyon look.
			if i % 2 == 0:
				var cap_h := h * 0.28
				_piece(at + Vector3.UP * (h + cap_h * 0.5 - 1.5), Vector3(w * 0.68, cap_h, d * 0.68), terracotta, frame)
			# Distant relay monoliths anchored right into the valley floor.
			if ring == 0 and i % 4 == 0:
				var tower_h := h + _rng.randf_range(22.0, 46.0)
				_piece(at + Vector3.UP * (tower_h * 0.5 - 1.0), Vector3(6.5, tower_h, 6.5), basalt, frame)
				_piece(at + Vector3.UP * (tower_h - 6.0), Vector3(7.4, 1.4, 7.4), amber, frame)

func _build_bowl_decks() -> void:
	# Central flat basin (64 x 64 m at y = 0).
	_deck(Vector3(0, 0, 0), BASIN_HALF * 2.0, BASIN_HALF * 2.0)

	# Four wide cardinal sloped ramps (28 m wide, 16 m run, 4.5 m rise, ~15.7 deg).
	var slope := atan2(TERRACE_Y, RAMP_RUN)
	var ramp_len := Vector2(RAMP_RUN, TERRACE_Y).length()
	var ramp_mid := BASIN_HALF + RAMP_RUN * 0.5
	var ramp_y := TERRACE_Y * 0.5
	# North ramp (rises toward -Z), South ramp (rises toward +Z), East (+X), West (-X).
	_deck(Vector3(0, ramp_y, -ramp_mid), RAMP_HALF_WIDTH * 2.0, ramp_len, slope, 0.0)
	_deck(Vector3(0, ramp_y, ramp_mid), RAMP_HALF_WIDTH * 2.0, ramp_len, -slope, 0.0)
	_deck(Vector3(ramp_mid, ramp_y, 0), RAMP_HALF_WIDTH * 2.0, ramp_len, slope, -PI * 0.5)
	_deck(Vector3(-ramp_mid, ramp_y, 0), RAMP_HALF_WIDTH * 2.0, ramp_len, slope, PI * 0.5)

	# Gold downhill chevrons on top of each ramp inviting Dive-Slide & Dash-Slide!
	_chevrons(Vector3(0, TERRACE_Y, -49.5), Vector3.BACK, 2)
	_chevrons(Vector3(0, TERRACE_Y, 49.5), Vector3.FORWARD, 2)
	_chevrons(Vector3(49.5, TERRACE_Y, 0), Vector3.LEFT, 2)
	_chevrons(Vector3(-49.5, TERRACE_Y, 0), Vector3.RIGHT, 2)

	# Continuous elevated outer terrace ring (y = 4.5 m), neatly tiled with zero overlap.
	# Cardinal outer strips behind each ramp (28 x 14).
	_deck(Vector3(0, TERRACE_Y, -55.0), 28.0, 14.0)
	_deck(Vector3(0, TERRACE_Y, 55.0), 28.0, 14.0)
	_deck(Vector3(55.0, TERRACE_Y, 0), 14.0, 28.0)
	_deck(Vector3(-55.0, TERRACE_Y, 0), 14.0, 28.0)
	# Corner squares (30 x 30) and flank retaining terraces (18 x 30 / 30 x 18).
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_deck(Vector3(sx * 47.0, TERRACE_Y, sz * 47.0), 30.0, 30.0)
			_deck(Vector3(sx * 23.0, TERRACE_Y, sz * 47.0), 18.0, 30.0)
			_deck(Vector3(sx * 47.0, TERRACE_Y, sz * 23.0), 30.0, 18.0)
			# Solid grounded masonry backing below the inner terrace cliffs so
			# the 4.5 m retaining walls look heavy and kickable.
			_solid_box(Vector3(sx * 23.0, 1.25, sz * 32.0), Vector3(18.0, 2.5, 0.8), Kit.INK)
			_solid_box(Vector3(sx * 32.0, 1.25, sz * 23.0), Vector3(0.8, 2.5, 18.0), Kit.INK)
			# Cyan lip markers along the retaining wall edges (mantle/drop read).
			Kit.box(self, Vector3(sx * 23.0, TERRACE_Y - 0.14, sz * 31.95), Vector3(16.8, 0.14, 0.08), Kit.CYAN, 1.15)
			Kit.box(self, Vector3(sx * 31.95, TERRACE_Y - 0.14, sz * 23.0), Vector3(0.08, 0.14, 16.8), Kit.CYAN, 1.15)

	# Grounded fill blocks strictly beneath the elevated terraces so side views
	# stay solid down to bedrock while keeping all four 28 m ramps completely clear.
	_solid_box(Vector3(0.0, 1.2, -55.0), Vector3(28.0, 2.8, 14.0), Color("282c3f"))
	_solid_box(Vector3(0.0, 1.2, 55.0), Vector3(28.0, 2.8, 14.0), Color("282c3f"))
	_solid_box(Vector3(55.0, 1.2, 0.0), Vector3(14.0, 2.8, 28.0), Color("282c3f"))
	_solid_box(Vector3(-55.0, 1.2, 0.0), Vector3(14.0, 2.8, 28.0), Color("282c3f"))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_solid_box(Vector3(sx * 47.0, 1.2, sz * 47.0), Vector3(30.0, 2.8, 30.0), Color("282c3f"))
			_solid_box(Vector3(sx * 23.0, 1.2, sz * 47.0), Vector3(18.0, 2.8, 30.0), Color("282c3f"))
			_solid_box(Vector3(sx * 47.0, 1.2, sz * 23.0), Vector3(30.0, 2.8, 18.0), Color("282c3f"))

	# Extend the terraces out to 78 m. Keep the ramps and central encounter compact.
	for side: float in [-1.0, 1.0]:
		_deck(Vector3(0, TERRACE_Y, side * 70), 156, 16)
		_deck(Vector3(side * 70, TERRACE_Y, 0), 16, 124)

	# Subtle basin center target ring & cardinal guide lines.
	for side: float in [-1.0, 1.0]:
		Kit.box(self, Vector3(0, 0.02, side * 12.0), Vector3(24.0, 0.02, 0.22), Kit.GOLD, 0.85)
		Kit.box(self, Vector3(side * 12.0, 0.02, 0), Vector3(0.22, 0.02, 24.0), Kit.GOLD, 0.85)

func _build_perimeter_rim() -> void:
	# Octagonal angled wall-kick rim ringing the outer edge of the terraces.
	# Players can wall-skim smoothly around the entire perimeter at 30+ m/s.
	var rim_y := TERRACE_Y + RIM_HEIGHT * 0.5
	var cardinal_segments := [
		[Vector3(0, rim_y, -75.0), Vector3(104.0, RIM_HEIGHT, 2.0), 0.0],
		[Vector3(0, rim_y, 75.0), Vector3(104.0, RIM_HEIGHT, 2.0), 0.0],
		[Vector3(75.0, rim_y, 0), Vector3(2.0, RIM_HEIGHT, 104.0), 0.0],
		[Vector3(-75.0, rim_y, 0), Vector3(2.0, RIM_HEIGHT, 104.0), 0.0],
	]
	for seg: Array in cardinal_segments:
		var wall := _wall_with_kick_rails(seg[0], seg[1], seg[2])
		wall.set_meta("perimeter", true)
		_containment_wall(seg[0], seg[1], seg[2])

	# 4 diagonal corner bevel walls closing the octagon cleanly.
	var bevel_dist := 63.5
	var bevel_len := 34.0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var pos := Vector3(sx * bevel_dist, rim_y, sz * bevel_dist)
			var yaw := atan2(-sx, -sz)
			_wall_with_kick_rails(pos, Vector3(bevel_len, RIM_HEIGHT, 2.0), yaw)
			_containment_wall(pos, Vector3(bevel_len, RIM_HEIGHT, 2.0), yaw)

func _containment_wall(at: Vector3, size: Vector3, yaw := 0.0) -> void:
	# Invisible high boundary above the visible rim so swings stay in-bounds.
	const EXTRA_H := 48.0
	var body := solid(Vector3(at.x, TERRACE_Y + RIM_HEIGHT + EXTRA_H * 0.5, at.z), Vector3(size.x, EXTRA_H, size.z))
	body.rotation.y = yaw

func _wall_with_kick_rails(at: Vector3, size: Vector3, yaw := 0.0) -> StaticBody3D:
	var body := solid(at, size)
	body.rotation.y = yaw
	Kit.box(body, Vector3.ZERO, size, Kit.INK)
	# Ivory architectural coping strip along top edge.
	Kit.box(body, Vector3(0, size.y * 0.5 + 0.15, 0), Vector3(size.x, 0.30, size.z + 0.18), Kit.PEARL)
	# Cyan wall-kick guide rails on both inner and outer faces.
	var horizontal := size.x >= size.z
	var rail_len := (size.x if horizontal else size.z) - 1.2
	for h_off: float in [-2.6, 0.6, 3.2]:
		var rail_size := Vector3(rail_len, 0.14, size.z + 0.08) if horizontal else Vector3(size.x + 0.08, 0.14, rail_len)
		Kit.box(body, Vector3(0, h_off, 0), rail_size, Kit.CYAN if h_off < 2.0 else Kit.GOLD, 1.2 if h_off < 2.0 else 0.9)
	return body

func _build_tactical_cover() -> void:
	# Staggered windbreaks leave a continuous fast lane against the rim.
	for side: float in [-1.0, 1.0]:
		_cover(Vector3(58 * side, TERRACE_Y + 1.6, 24 * side), Vector3(3, 3.2, 9))
		_cover(Vector3(-24 * side, TERRACE_Y + 1.6, 58 * side), Vector3(9, 3.2, 3))

	# Two low central flank ribs (jump/mantle over shockwaves & projectile fans).
	for side: float in [-1.0, 1.0]:
		_cover(Vector3(side * 13.0, 0.85, 0.0), Vector3(2.2, 1.7, 7.5))

	# Four mid-bowl cover monoliths (break Kestrel locks without clogging lanes).
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_cover(Vector3(sx * 20.0, 1.6, sz * 20.0), Vector3(5.5, 3.2, 2.6))

	# Four asymmetric interior kick walls (always a nearby surface to bounce off).
	var interior_kicks := [
		[Vector3(26.0, 3.25, -13.0), Vector3(2.0, 6.5, 10.0)],
		[Vector3(-26.0, 3.25, 13.0), Vector3(2.0, 6.5, 10.0)],
		[Vector3(13.0, 3.25, 26.0), Vector3(10.0, 6.5, 2.0)],
		[Vector3(-13.0, 3.25, -26.0), Vector3(10.0, 6.5, 2.0)],
	]
	for entry: Array in interior_kicks:
		var at: Vector3 = entry[0]
		var size: Vector3 = entry[1]
		register_obstacle(at, size)
		bake_footprint(at, Vector2(size.x, size.z))
		var body := solid(at, size)
		architecture.cover(body, size)
		var horizontal := size.x >= size.z
		var strip_len := (size.x if horizontal else size.z) - 0.6
		for h: float in [1.4, 4.4]:
			var strip_size := Vector3(strip_len, 0.14, size.z + 0.09) if horizontal else Vector3(size.x + 0.09, 0.14, strip_len)
			Kit.box(body, Vector3(0, h - at.y, 0), strip_size, Kit.CYAN, 1.35)

func _build_grapple_canopy() -> void:
	# 8 tall grounded perimeter pylons supporting the overhead grapple rig.
	var pylon_tops: Array[Vector3] = []
	for i in range(8):
		var angle := i * TAU / 8.0 + PI / 8.0
		var radius := 75.0
		var base := Vector3(cos(angle) * radius, TERRACE_Y, sin(angle) * radius)
		var pylon_h := 19.0
		var body := solid(base + Vector3.UP * (pylon_h * 0.5), Vector3(2.4, pylon_h, 2.4))
		Kit.box(body, Vector3.ZERO, Vector3(2.4, pylon_h, 2.4), Kit.INK)
		Kit.box(body, Vector3(0, pylon_h * 0.5 - 1.4, 0), Vector3(3.0, 1.6, 3.0), Kit.PEARL)
		Kit.box(body, Vector3(0, pylon_h * 0.5 - 2.3, 0), Vector3(3.1, 0.45, 3.1), Kit.GOLD, 1.6)
		pylon_tops.append(base + Vector3.UP * (pylon_h - 1.2))

	# 1. Central high arch (feet planted solidly at y=0, soaring crown ~16.6 m).
	_arch(Vector3(0, 0.0, 0), 18.0, 2.4, 0.0)

	# 2. Four mid-bowl angled arches (feet planted solidly at y=0, crowns ~10.8 m).
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var yaw := atan2(-sx, -sz)
			_arch(Vector3(sx * 22.0, 0.0, sz * 22.0), 12.0, 2.1, yaw)

	# 3. Four inner cardinal tethered sky-beacons (Cyan).
	var inner_beacons := [
		Vector3(0, 16.0, -28.0),
		Vector3(0, 16.0, 28.0),
		Vector3(28.0, 16.0, 0),
		Vector3(-28.0, 16.0, 0),
	]
	for at: Vector3 in inner_beacons:
		_tethered_anchor(at, Kit.CYAN, pylon_tops)

	# 4. Eight outer ring tethered sky-beacons (Gold).
	var outer_beacons := [
		Vector3(49.0, 19.0, 49.0),
		Vector3(-49.0, 19.0, 49.0),
		Vector3(49.0, 19.0, -49.0),
		Vector3(-49.0, 19.0, -49.0),
		Vector3(57.0, 18.0, 0),
		Vector3(-57.0, 18.0, 0),
		Vector3(0, 18.0, 57.0),
		Vector3(0, 18.0, -57.0),
	]
	for at: Vector3 in outer_beacons:
		_tethered_anchor(at, Kit.GOLD, pylon_tops)

func _arch(center: Vector3, radius: float, thickness: float, yaw: float) -> void:
	_arch_id += 1
	var step := PI / 13.0
	var pivot := Node3D.new()
	add_child(pivot)
	pivot.position = center
	pivot.rotation.y = yaw
	for i in range(13):
		var angle := (i - 6) * step
		var local_at := Vector3.UP.rotated(Vector3.BACK, angle) * radius
		var length := 2.0 * (radius + thickness * 0.5) * tan(step * 0.5)
		var body := StaticBody3D.new()
		add_child(body)
		var local_basis := Basis(Vector3.BACK, angle)
		body.global_transform = Transform3D(pivot.basis * local_basis, pivot.to_global(local_at))
		Kit.hull(body, Vector3.ZERO, Vector3(length, thickness, 3.0))
		body.add_to_group("swing_arch")
		var socket := Vector3(0, -thickness * 0.5 - 0.16, 0)
		var world_socket := body.to_global(socket)
		body.set_meta("socket", world_socket)
		body.set_meta("arch_id", _arch_id)
		if abs(i - 6) <= 3:
			swing_points[world_socket] = _arch_id
		architecture.arch_segment(body, Vector3(length, thickness, 3.0), i, socket)
	pivot.queue_free()

func _tethered_anchor(at: Vector3, color: Color, pylon_tops: Array[Vector3]) -> void:
	_arch_id += 1
	var body := solid(at, Vector3(3.0, 2.2, 3.0))
	body.rotation.y = PI * 0.25
	Kit.box(body, Vector3.ZERO, Vector3(3.0, 2.2, 3.0), Kit.INK)
	Kit.box(body, Vector3.ZERO, Vector3(3.05, 0.68, 3.05), color, 2.2)
	Kit.box(body, Vector3.DOWN * 1.06, Vector3(2.3, 0.12, 2.3), color, 2.2)
	var socket := at + Vector3.DOWN * 1.26
	body.add_to_group("swing_arch")
	body.set_meta("socket", socket)
	body.set_meta("arch_id", _arch_id)
	swing_points[socket] = _arch_id

	# Thin dark structural tether cables connecting the beacon to the 2 nearest pylons.
	var sorted := pylon_tops.duplicate()
	sorted.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(at) < b.distance_squared_to(at)
	)
	for i in range(mini(2, sorted.size())):
		var cable := Kit.box(self, Vector3.ZERO, Vector3.ONE, Color("1d2436"))
		cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Kit.span(cable, at + Vector3.UP * 0.9, sorted[i], 0.11)

func _build_spawn_points() -> void:
	# 32 clean, obstacle-free ground spawn points (basin + elevated terraces).
	ground_spawn_points = [
		# Central basin ring (y = 0)
		Vector3(0, 0.02, -22), Vector3(0, 0.02, 22), Vector3(-22, 0.02, 0), Vector3(22, 0.02, 0),
		Vector3(-14, 0.02, -16), Vector3(14, 0.02, -16), Vector3(-14, 0.02, 16), Vector3(14, 0.02, 16),
		Vector3(-27, 0.02, -27), Vector3(27, 0.02, -27), Vector3(-27, 0.02, 27), Vector3(27, 0.02, 27),
		# Elevated outer terraces (y = 4.5)
		Vector3(0, TERRACE_Y + 0.02, -52), Vector3(0, TERRACE_Y + 0.02, 52),
		Vector3(-52, TERRACE_Y + 0.02, 0), Vector3(52, TERRACE_Y + 0.02, 0),
		Vector3(-38, TERRACE_Y + 0.02, -46), Vector3(38, TERRACE_Y + 0.02, -46),
		Vector3(-38, TERRACE_Y + 0.02, 46), Vector3(38, TERRACE_Y + 0.02, 46),
		Vector3(-46, TERRACE_Y + 0.02, -38), Vector3(46, TERRACE_Y + 0.02, -38),
		Vector3(-46, TERRACE_Y + 0.02, 38), Vector3(46, TERRACE_Y + 0.02, 38),
	]
	for side: float in [-1.0, 1.0]:
		for lane: float in [-12.0, 12.0]:
			ground_spawn_points.append(Vector3(side * 66, TERRACE_Y + 0.02, lane))
			ground_spawn_points.append(Vector3(lane, TERRACE_Y + 0.02, side * 66))
	# 12 aerial spawn points clear of arches and pylons.
	air_spawn_points = [
		Vector3(0, 14.0, -34), Vector3(0, 14.0, 34), Vector3(-34, 14.0, 0), Vector3(34, 14.0, 0),
		Vector3(-24, 16.5, -36), Vector3(24, 16.5, -36), Vector3(-24, 16.5, 36), Vector3(24, 16.5, 36),
		Vector3(-36, 17.5, -24), Vector3(36, 17.5, -24), Vector3(-36, 17.5, 24), Vector3(36, 17.5, 24),
	]

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, 0.0, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, 34.0, ARENA_HALF * 2.0))

func ground_y_at(pos: Vector3) -> float:
	var ax := absf(pos.x)
	var az := absf(pos.z)
	if ax <= BASIN_HALF and az <= BASIN_HALF:
		return 0.0
	if ax <= RAMP_HALF_WIDTH and az > BASIN_HALF and az < BASIN_HALF + RAMP_RUN:
		return ((az - BASIN_HALF) / RAMP_RUN) * TERRACE_Y
	if az <= RAMP_HALF_WIDTH and ax > BASIN_HALF and ax < BASIN_HALF + RAMP_RUN:
		return ((ax - BASIN_HALF) / RAMP_RUN) * TERRACE_Y
	return TERRACE_Y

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
	var extent := Vector3(size.x * 0.5 + 1.55, 1.0, size.z * 0.5 + 1.55)
	chase_obstacles.append(AABB(at.slide(Vector3.UP) - extent, extent * 2.0))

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

func _solid_box(at: Vector3, size: Vector3, tint: Color) -> void:
	var body := solid(at, size)
	Kit.box(body, Vector3.ZERO, size, tint)

func _deck(at: Vector3, width: float, depth: float, pitch := 0.0, yaw := 0.0) -> MeshInstance3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	body.rotation = Vector3(pitch, yaw, 0.0)
	return architecture.deck(body, width, depth, paving, true)

func _chevrons(at: Vector3, direction: Vector3, count := 2) -> void:
	var heading := Basis.looking_at(direction.slide(Vector3.UP))
	for row in count:
		for side: int in [-1, 1]:
			var offset := Vector3(side * 0.9, 0.028, -row * 2.4)
			var stripe := Kit.box(self, at + heading * offset, Vector3(2.2, 0.035, 0.34), Kit.GOLD, 0.95)
			stripe.basis = heading * Basis(Vector3.UP, -0.68 * side)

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

func _piece(at: Vector3, dims: Vector3, tint: Color, frame := Basis.IDENTITY) -> void:
	if not _horizon_groups.has(tint):
		_horizon_groups[tint] = []
	_horizon_groups[tint].append(Transform3D(frame.scaled_local(dims), at))

func _batch_horizon() -> void:
	var amber := Color("ffb251")
	for color: Color in _horizon_groups:
		var frames: Array = _horizon_groups[color]
		var unit := BoxMesh.new()
		unit.material = Kit.material(color, 2.2 if color == amber else 0.0)
		var data := MultiMesh.new()
		data.transform_format = MultiMesh.TRANSFORM_3D
		data.mesh = unit
		data.instance_count = frames.size()
		for i in frames.size():
			data.set_instance_transform(i, frames[i])
		var cluster := MultiMeshInstance3D.new()
		cluster.multimesh = data
		cluster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cluster)
	_horizon_groups.clear()

func _drifting_dust() -> void:
	var field := ParticleProcessMaterial.new()
	field.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	field.emission_box_extents = Vector3(54, 12, 54)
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
	motes.position = Vector3(0, 10, 0)
	motes.process_material = field
	motes.draw_pass_1 = dust
	motes.amount = 1100
	motes.lifetime = 7.0
	motes.preprocess = 3.0
	motes.visibility_aabb = AABB(Vector3(-70, -16, -70), Vector3(140, 44, 140))
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
