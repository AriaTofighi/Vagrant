extends Node3D

const Kit = preload("res://art/kit.gd")
const Architecture = preload("res://art/architecture.gd")
const Horizon = preload("res://art/horizon.gd")
var architecture := Architecture.new()
const Dawn = preload("res://art/dawn.gdshader")
const DeckSurface = preload("res://art/deck.gdshader")
const RESET_HEIGHT := -90.0
const RETRY_HEIGHT := -25.0
const DAWN_FOG := Color("ecc0ce")
const ARENA_WIDTH := 76.0
const ARENA_DEPTH := 86.0
const ARENA_FRONT := -52.0
const SPAWN_COVER := Vector3(0, 2.2, -68)
const SPAWN_COVER_SIZE := Vector3(6, 4.4, 2)
const RUNWAY_WIDTH := 28.0
const FIRST_SOCKET := Vector3(0, 15, -28)
# Keep the second crown beyond the 75 m grapple reach at the first
# takeoff. Each subsequent crown is in reach on the preceding upswing.
const ROUTE_SOCKETS: Array[Vector3] = [FIRST_SOCKET, Vector3(-5, 17, -82), Vector3(6, 21, -136)]
const ARENA_SHIFT := Vector3(0, 0, -96)
var benchmark_runway := false
var combat_offset: Vector3:
	get: return Vector3.ZERO if benchmark_runway else ARENA_SHIFT
const FIRING_LINE := 16.0
const RANGE_END := 62.0
const RANGE_BACK := -12.0
const DISTANCES: Array[int] = [40, 26, 16, 8]
const RANGE_ENTRY := 1.0
const BAY_WIDTH := 6.0
const COMBAT_START := Vector3(5, 0, ARENA_FRONT + ARENA_SHIFT.z - 4)
const HOVER_START := Vector3(19, 4, -12)
const HOVER_END := Vector3(14, 0, -40)
const RIGHT_PAD := Vector3(37, -4, -96)
const RIGHT_EXIT := Vector3(30, -4, -126)
const LEFT_PAD := Vector3(-36, 4, -82.5)
const LEFT_EXIT := Vector3(-30, 4, -119)
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const MAP_START := Vector2(-88,-236)
const MAP_SIZE := Vector2(152,272)
const TEXELS := 8
var occlusion := Image.create(int(MAP_SIZE.x * TEXELS),int(MAP_SIZE.y * TEXELS),false,Image.FORMAT_R8)
var paving := ShaderMaterial.new()
var sky_material := ShaderMaterial.new()
var danger := 0.0
var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
# All sockets of one arch share a stable course ID, including direct ray hits.
var swing_points: Dictionary[Vector3, int] = {}
var _arch_id := 0
var motes := GPUParticles3D.new()

var slide_sign: Label3D
var hover_sign: Label3D
var lane_plates: Array[Vector3] = []
var _stations: Dictionary[AABB, Transform3D] = {}
# Horizontal clearance for the Pursuer's shoulder plates, including turns.
var chase_obstacles: Array[AABB] = []

func register_obstacle(at: Vector3, size: Vector3) -> void:
	var extent := Vector3(size.x * .5 + 1.55, 1, size.z * .5 + 1.55)
	chase_obstacles.append(AABB(at.slide(Vector3.UP) - extent, extent * 2.0))

func _ready() -> void:
	var sky := Sky.new()
	sky_material.shader = Dawn
	sky.sky_material = sky_material
	atmosphere.background_mode = Environment.BG_SKY
	atmosphere.sky = sky
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	atmosphere.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	atmosphere.ambient_light_color = Color("bec8ff")
	atmosphere.ambient_light_sky_contribution = 0.58
	atmosphere.ambient_light_energy = 1.04
	atmosphere.tonemap_mode = Environment.TONE_MAPPER_ACES
	atmosphere.tonemap_exposure = .97
	atmosphere.tonemap_white = 5.0
	atmosphere.adjustment_enabled = true
	atmosphere.adjustment_contrast = 1.035
	atmosphere.adjustment_saturation = 1.08
	atmosphere.glow_enabled = true
	atmosphere.glow_intensity = .34
	atmosphere.glow_strength = .88
	atmosphere.glow_hdr_threshold = 1.32
	atmosphere.ssao_enabled = true
	atmosphere.ssao_radius = .77
	atmosphere.ssao_intensity = 1.17
	atmosphere.ssao_power = 1.28
	atmosphere.ssao_detail = .51
	atmosphere.ssao_light_affect = .18
	atmosphere.fog_enabled = true
	atmosphere.fog_light_color = DAWN_FOG
	atmosphere.fog_light_energy = .62
	atmosphere.fog_density = .00285
	atmosphere.fog_height = -9.0
	atmosphere.fog_height_density = .035
	atmosphere.fog_aerial_perspective = .44
	atmosphere.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = atmosphere
	add_child(world)
	add_child(sun)
	sun.rotation_degrees = Vector3(-13, -154.5, 0)
	sun.light_color = Color("ffc582")
	sun.light_energy = 2.66
	sun.light_angular_distance = .56
	sun.shadow_enabled = true
	sun.shadow_bias = .104
	sun.shadow_normal_bias = 1.25
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = .09
	sun.directional_shadow_split_2 = .23
	sun.directional_shadow_split_3 = .51
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 96.0
	# All deck origins are on the walking surface.
	paving.shader = DeckSurface
	occlusion.fill(Color.WHITE)
	paving.set_shader_parameter("map_start",MAP_START)
	paving.set_shader_parameter("map_size",MAP_SIZE)
	if benchmark_runway:
		# The fixed benchmark drives the original ramp on a timed input trace.
		deck(Vector3(0, 4, 2), RUNWAY_WIDTH, 28)
		deck(Vector3(0, 2, -20), RUNWAY_WIDTH, sqrt(272.0), -atan(0.25))
		deck(Vector3(0, 0, -36), 32, 16)
		slide_sign = slide_gate(Vector3(6, 4, -3.5), "SLIDE")
		slide_gate(Vector3(-7.4, 0, -34), "SLIDE   /   JUMP")
		cover(Vector3(-5, 4.7, -4), Vector3(6, 1.4, .75))
	else:
		launch_deck()
	deck(combat_offset + Vector3(0, 0, ARENA_FRONT - ARENA_DEPTH / 2), ARENA_WIDTH, ARENA_DEPTH)
	firing_range()
	# Behind the drone, screen the Pursuer from the raised starting deck.
	cover(combat_offset + SPAWN_COVER, SPAWN_COVER_SIZE)
	kick_wall()
	cover(combat_offset + Vector3(-17, 1.3, -92), Vector3(5, 2.6, 3))
	if benchmark_runway:
		arch(Vector3(0, 4, -47), 12.0, 2.4)
		arch(Vector3(13, 2, -43), 6.0, 1.35)
	else:
		swing_route()
	# The return kick carries the player left toward this crown.
	arch(combat_offset + Vector3(-7, 5, -106), 14.0, 2.15)
	arch(combat_offset + Vector3(15, 3, -126), 10.0, 1.8)
	traversal_course()
	if not benchmark_runway:
		wall_lane()
		slide_lane()
		hover_lane()
		return_routes()
		arena_routes()
		retry_stations()
	for x: int in [-1, 1]:
		cover(combat_offset + Vector3(x * 24, 1, -71), Vector3(4, 2, 5))
		cover(combat_offset + Vector3(x * 17, 1.6, -119), Vector3(7, 3.2, 3))
		for z: int in [-40, -62, -89, -116, -134]:
			var edge := 14.5 if z == -40 else (27.0 if z == -89 else ARENA_WIDTH * .5 - 2)
			var base := Vector3(x * edge, 0, z)
			if z != -40:
				base += combat_offset
			elif not benchmark_runway:
				base.x = x * 18
				if x > 0:
					base.z = -51 # Clear the hover approach.
			solid(base + Vector3.UP * 5, Vector3(1.6, 10, 1.6))
			solid(base + Vector3.UP * 10, Vector3(2.2, 2.4, 2.2))
			architecture.pylon(self, base, x)
			bake_footprint(base,Vector2(1.62,1.62))
	architecture.finish(self)
	occlusion.generate_mipmaps()
	paving.set_shader_parameter("occlusion_map", ImageTexture.create_from_image(occlusion))
	occlusion = null
	var horizon := Horizon.new()
	horizon.arena_offset = combat_offset
	add_child(horizon)
	for i in horizon.crossings.size():
		var crossing := horizon.crossings[i]
		# Offset both lines away from the towers for an unobstructed swing.
		var outside := (crossing - Horizon.ORIGIN).slide(Vector3.UP).normalized()
		var high := crossing + outside * 13.0
		high.y += 27.0
		floating_anchor(high, Kit.CYAN)
		var low := crossing + outside * 19.0
		# Alternate deep catches with a step back up to the high line.
		low.y = -37.0 if i % 2 == 0 else -16.0
		floating_anchor(low, Kit.GOLD)
	drifting_dust()

func launch_deck() -> void:
	# Spawn at z = 8. The shoulders feed the two side routes.
	deck(Vector3(0, 4, 7), RUNWAY_WIDTH, 18)
	for side in [-1, 1]:
		deck(Vector3(side * 11, 4, -7), 6, 10)
		Kit.box(self, Vector3(side * 2.25, 4.02, 1), Vector3(.11, .025, 4.6), Kit.CYAN, 1.2)
	Kit.box(self, Vector3(0, 4.02, -1.82), Vector3(16, .035, .34), Kit.GOLD, 1.5)
	floor_label(Vector3(0, 4, .65), "26 M", .007)
	chevrons(Vector3(-10, 4, -5), Vector3.LEFT, 2)
	chevrons(Vector3(10, 4, -5), Vector3.RIGHT, 2)
	floor_label(Vector3(11, 4, 8), "RANGE", .009, -PI / 2)

func swing_route() -> void:
	# Each incoming edge is 12 m past its crown. The next launch edge
	# leaves 28 m to the following crown. Keep the center free of props.
	for i in ROUTE_SOCKETS.size():
		var radius := 12.0 + i * 2.0
		var thickness := 2.4
		var rise := radius - thickness * .5 - .16
		arch(ROUTE_SOCKETS[i] - Vector3.UP * rise, radius, thickness)
	swing_landing(Vector3(0, 0, -47), 40, ROUTE_SOCKETS[1])
	swing_landing(Vector3(-2, -2, -101), 34, ROUTE_SOCKETS[2])
	landing_mark(Vector3(6, 0, ARENA_FRONT + combat_offset.z), 29)

func swing_landing(at: Vector3, width: float, next: Vector3) -> void:
	deck(at, width, 14)
	landing_mark(at + Vector3.BACK * 7, width - 2)
	launch_mark(at + Vector3.FORWARD * 7, width - 2, "28 M")
	chevrons(at + Vector3.BACK * 2.8, next - at, 3)

func floor_label(at: Vector3, text: String, size := .008, yaw := 0.0) -> Label3D:
	var stencil := sign_text(at + Vector3.UP * .04, text, size, yaw)
	stencil.rotation.x = -PI / 2
	stencil.modulate = Kit.GOLD
	return stencil

# Reuse the same markings at every decision. Cyan catches the eye at the
# far lip. Gold points along the actual transfer, including lateral offsets.
func landing_mark(at: Vector3, width: float) -> void:
	Kit.box(self, at + Vector3(0, .02, -.22), Vector3(width - 1, .03, .32), Kit.CYAN, 1.2)
	for side: int in [-1, 1]:
		Kit.box(self, at + Vector3(side * (width * .5 - .66), .02, -1.24), Vector3(.32, .03, 1.72), Kit.CYAN, 1.2)

func chevrons(at: Vector3, direction: Vector3, count := 2) -> void:
	var heading := Basis.looking_at(direction.slide(Vector3.UP))
	for row in count:
		for side: int in [-1, 1]:
			var offset := Vector3(side * .68, .025, -row * 2.0)
			var stripe := Kit.box(self, at + heading * offset, Vector3(1.76, .03, .28), Kit.GOLD, .85)
			stripe.basis = heading * Basis(Vector3.UP, -.68 * side)

func dash_pad(at: Vector3, width: float, depth: float, next: Vector3) -> void:
	deck(at, width, depth)
	landing_mark(at + Vector3.BACK * depth * .5, width)
	var lip := at + Vector3.FORWARD * depth * .5
	chevrons(lip + Vector3.BACK * 8, next - lip)
	launch_mark(lip, width, "17 M")

func launch_mark(at: Vector3, width: float, text: String) -> void:
	Kit.box(self, at + Vector3(0, .02, .2), Vector3(width - 1, .03, .32), Kit.GOLD, 1.3)
	if not text.is_empty():
		floor_label(at + Vector3.BACK * 2.7, text)

func wall_lane() -> void:
	# Six metres between faces. A kick carries the player across before
	# the next descent. The open end leads straight to the hanging socket.
	deck(Vector3(-36, 4, -27.5), 16, 31)
	floor_label(Vector3(-36, 4, -8), "WALL KICKS")
	for side: int in [-1, 1]:
		var wall := solid(Vector3(-36 + side * 3.5, 10, -28), Vector3(1, 12, 22))
		architecture.kick_panels(wall)
		if side == -1:
			for h: int in [3, 6, 9, 12]:
				sign_text(wall.position + Vector3(.53, h - 6.65, 4), "%d M" % h, .007, PI / 2)
	launch_mark(Vector3(-36, 4, -43), 12, "GRAPPLE")
	floating_anchor(Vector3(-36, 23, -59), Kit.CYAN)
	dash_pad(LEFT_PAD, 14, 15, LEFT_EXIT)
	dash_pad(LEFT_EXIT, 14, 24, Vector3(-30, 0, ARENA_FRONT + ARENA_SHIFT.z))
	# Carry the elevated mantle route over its last gap to the west flank.
	launch_mark(Vector3(-57, 4, -121), 20, "SWING   27 M")
	floating_anchor(Vector3(-44, 23, -135), Kit.GOLD)

func slide_lane() -> void:
	# Both lanes feed the same dash exercise.
	var slope := -atan(8.0 / 32.0)
	var length := Vector2(32, 8).length()
	deck(Vector3(32, 0, -28), 14, length, slope)
	for side: int in [-1, 1]:
		var rail := Kit.box(self, Vector3(32 + side * 2.1, .025, -28), Vector3(.13, .025, length), Kit.CYAN, 1.2)
		rail.rotation.x = slope
	floor_label(Vector3(32, 4, -8), "SLIDE   32 M")
	deck(Vector3(32, -4, -58), 14, 28)
	slide_sign = slide_gate(Vector3(32, -4, -51), "SLIDE")
	deck(Vector3(45, 4, -23), 12, 22)
	floor_label(Vector3(45, 4, -8), "DIVE")
	launch_mark(Vector3(45, 4, -34), 12, "8 M")
	deck(Vector3(45, -4, -54), 12, 36)
	landing_mark(Vector3(45, -4, -36), 12)
	lane_plates = [Vector3(28, -4, -63), Vector3(32, -4, -68), Vector3(37, -4, -63),
		Vector3(46, -4, -62), Vector3(35, -4, -100), Vector3(28, -4, -128)]
	for x: int in [32, 45]:
		var turn := Vector3(x, -4, -65)
		chevrons(turn, RIGHT_PAD - turn)
	launch_mark(Vector3(38, -4, -72), 25, "DASH   17 M")
	dash_pad(RIGHT_PAD, 12, 14, RIGHT_EXIT)
	deck(RIGHT_EXIT, 12, 12)
	landing_mark(RIGHT_EXIT + Vector3.BACK * 6, 12)
	deck(Vector3(30, -2, -140), 12, sqrt(272.0), atan(.25))

func hover_lane() -> void:
	# The shared first landing is 28 m away and 4 m lower. Keep the
	# firing line clear down the middle so either plate can be tracked.
	hover_sign = floor_label(HOVER_START + Vector3.BACK * 4, "HOVER", .007)
	launch_mark(HOVER_START, 9, "")
	chevrons(HOVER_START + Vector3.BACK * 2.1, HOVER_END - HOVER_START, 1)
	for at: Vector3 in [Vector3(14, 6, -25), Vector3(21, 7, -35)]:
		lane_plates.append(at)
		architecture.hover_mount(at)

func return_routes() -> void:
	# Gold sockets run outside the three central crowns. Follow either
	# line in reverse from the arena, then turn in toward the launch deck.
	for side: int in [-1, 1]:
		floor_label(Vector3(side * 29, 0, -154), "RETURN", .009, PI)
		floating_anchor(Vector3(side * 46, 24, -105), Kit.GOLD)
		floating_anchor(Vector3(side * 26, 22, -17), Kit.GOLD)
	floating_anchor(Vector3(-48, 26, -61), Kit.GOLD)
	floating_anchor(Vector3(48, 23, -60), Kit.GOLD)
	floating_anchor(Vector3(44, 22, -140), Kit.GOLD)

func arena_routes() -> void:
	# Side sockets give a lateral line past the machine's shoulder.
	for side: int in [-1, 1]:
		floating_anchor(combat_offset + Vector3(side * 19, 16, -83), Kit.CYAN)
		cover(combat_offset + Vector3(side * 16, 1.55, -103), Vector3(5, 3.1, 2.5))
	floor_label(Vector3(0, 0, -153), "COMBAT", .011)

# A retry belongs to a standing surface. Flying over a later station
# cannot advance the retry point. The transform supplies the restart view.
func station(center: Vector3, width: float, depth: float, start: Vector3, yaw := 0.0) -> void:
	var size := Vector3(width, .5, depth)
	_stations[AABB(center - size * .5, size)] = Transform3D(Basis(Vector3.UP, yaw), start + Vector3.UP * .02)

func retry_stations() -> void:
	station(Vector3(0, 4, 7), 28, 18, Vector3(0, 4, 8))
	station(Vector3(0, 0, -47), 40, 14, Vector3(0, 0, -42), .14)
	station(Vector3(-2, -2, -101), 34, 14, Vector3(-2, -2, -96), -.2)
	station(Vector3(-17, 4, 9), 6, 14, Vector3(-15, 4, 9), PI / 2)
	station(Vector3(-36, 4, -5), 16, 14, Vector3(-36, 4, -2))
	station(Vector3(-30, 7, 9), 20, 14, Vector3(-24, 7, 9), PI / 2)
	station(Vector3(-50, 10.3, 9), 20, 14, Vector3(-44, 10.3, 9), PI / 2)
	station(Vector3(-72, 13.9, 9), 24, 14, Vector3(-73, 13.9, 12))
	station(Vector3(-62, 8, -32), 18, 12, Vector3(-62, 8, -28), -.19)
	station(Vector3(-69, 6, -64), 16, 14, Vector3(-69, 6, -59), .14)
	station(Vector3(-57, 4, -105), 22, 32, Vector3(-57, 4, -94))
	station(Vector3(-36, 4, -27.5), 16, 31, Vector3(-36, 4, -14))
	station(LEFT_PAD, 14, 15, Vector3(-36, 4, -77), -.2)
	station(LEFT_EXIT, 14, 24, Vector3(-30, 4, -111))
	station(Vector3(19.5, 4, -5.5), 11, 13, Vector3(19, 4, -1), .14)
	station(Vector3(32, 4, -5.5), 14, 13, Vector3(32, 4, -1))
	station(Vector3(45, 4, -16.5), 12, 35, Vector3(45, 4, -6))
	station(Vector3(38, -4, -64), 26, 16, Vector3(37, -4, -57))
	station(RIGHT_PAD, 12, 14, Vector3(37, -4, -91), .23)
	station(RIGHT_EXIT, 12, 12, Vector3(30, -4, -122))
	station(combat_offset + Vector3(0, 0, -95), ARENA_WIDTH, ARENA_DEPTH, COMBAT_START)
	for i in range(DISTANCES.size() + 1):
		var line := lane_center(i)
		station(Vector3(38, 4, line.z), 48, BAY_WIDTH, line, -PI / 2)

func retry_at(feet: Vector3, previous: Transform3D) -> Transform3D:
	for bounds in _stations:
		if bounds.has_point(feet):
			return _stations[bounds]
	# Do not carry an arena checkpoint onto the outer island route.
	if not near_course(feet):
		return Transform3D.IDENTITY
	return previous

func near_course(at: Vector3) -> bool:
	if at.x >= RUNWAY_WIDTH * .5 and at.z >= RANGE_ENTRY:
		return at.x <= RANGE_END and at.z <= RANGE_ENTRY + BAY_WIDTH * (DISTANCES.size() + 1)
	return at.x >= -84 and at.x <= 52 and at.z <= 16

func update_sky(height: float, quick := false) -> void:
	var warning := smoothstep(52.0, -RESET_HEIGHT - 6.0, -height)
	if quick:
		warning = smoothstep(13.0, -RETRY_HEIGHT, -height)
	if warning == danger:
		return
	danger = warning
	sky_material.set_shader_parameter("danger", danger)
	atmosphere.fog_light_color = DAWN_FOG.lerp(Color("d63b49"), danger)

func floating_anchor(at: Vector3, color: Color) -> void:
	_arch_id += 1
	var body := solid(at, Vector3(3, 2.4, 3))
	body.rotation.y = PI / 4.0
	Kit.box(body, Vector3.ZERO, Vector3(3, 2.4, 3), Kit.INK)
	Kit.box(body, Vector3.ZERO, Vector3(3.04, .72, 3.04), color, 2.2)
	Kit.box(body, Vector3.DOWN * 1.16, Vector3(2.35, .12, 2.35), color, 2.2)
	var socket := at + Vector3.DOWN * 1.36
	body.add_to_group("swing_arch")
	body.set_meta("socket", socket)
	body.set_meta("arch_id", _arch_id)
	swing_points[socket] = _arch_id

# Project each footprint once during assembly instead of evaluating every
# pylon and cover block at each pixel. The falloff models lost sky light.
func bake_footprint(at: Vector3, size: Vector2) -> void:
	var half_extents := size * .5
	var center := Vector2(at.x,at.z) - MAP_START
	var area := half_extents + Vector2.ONE * 1.3
	var start := Vector2i(((center-area)*TEXELS).floor()).max(Vector2i.ZERO)
	var end := Vector2i(((center+area)*TEXELS).ceil()).min(occlusion.get_size())
	for z in range(start.y,end.y):
		for x in range(start.x,end.x):
			var offset := Vector2(x+.5,z+.5) / TEXELS - center
			var d := (offset.abs()-half_extents).max(Vector2.ZERO).length()
			var ao := 1.0 - .61 * exp(-d * 3.7)
			occlusion.set_pixel(x,z,Color(ao,ao,ao))

func contacts(feet: Vector3, hunter: Vector3, left_sole: Vector3, right_sole: Vector3) -> void:
	paving.set_shader_parameter("player_feet",feet)
	paving.set_shader_parameter("hunter_feet",hunter)
	paving.set_shader_parameter("left_sole", left_sole)
	paving.set_shader_parameter("right_sole", right_sole)

func slide_gate(base: Vector3, title: String) -> Label3D:
	var clearance := 1.32
	var size := Vector3(5.6, 0.76, 2.6)
	register_obstacle(base, size)
	var beam := solid(base + Vector3.UP * (clearance + size.y * 0.5), size)
	architecture.slide_frame(base)
	for side: int in [-1, 1]:
		var at := base + Vector3(side * 2.55, clearance * 0.5, 0)
		var post_size := Vector3(0.5, clearance, size.z)
		solid(at, post_size)
		bake_footprint(at, Vector2(post_size.x, post_size.z))
		Kit.box(self, base + Vector3(side * 1.8, 0.012, 3.2), Vector3(0.08, 0.02, 3.5), Kit.GOLD, 0.8)
	return sign_text(beam.position + Vector3(0, 0.04, 1.32), title, 0.0045, 0)

func kick_wall() -> void:
	# One continuous face for wall jumps alongside and past the Pursuer.
	cover(combat_offset + Vector3(11.25, 3, -86), Vector3(2.5, 6, 12))
	for height: float in [1.0, 4.0]:
		Kit.box(self, combat_offset + Vector3(9.98, height, -86), Vector3(.05, .11, 11.5), Kit.CYAN, 1.1)
	sign_text(combat_offset + Vector3(9.96, 2.5, -86), "WALL KICK", .011, -PI / 2)
	# The west flank mirrors it further back so both sides keep a kick lane
	# when the Warden denies the floor. The fixed benchmark keeps its layout.
	if benchmark_runway:
		return
	cover(combat_offset + Vector3(-11.25, 3, -102), Vector3(2.5, 6, 12))
	for height: float in [1.0, 4.0]:
		Kit.box(self, combat_offset + Vector3(-9.98, height, -102), Vector3(.05, .11, 11.5), Kit.CYAN, 1.1)
	sign_text(combat_offset + Vector3(-9.96, 2.5, -102), "WALL KICK", .011, PI / 2)

# The full combat deck footprint, from its cyan front edge to the back rim.
func combat_arena_bounds() -> AABB:
	var center := combat_offset + Vector3(0, 0, ARENA_FRONT - ARENA_DEPTH * 0.5)
	var size := Vector3(ARENA_WIDTH, 32.0, ARENA_DEPTH)
	return AABB(center - Vector3(size.x * 0.5, 0, size.z * 0.5), size)

func cover(at: Vector3, size: Vector3) -> void:
	register_obstacle(at, size)
	bake_footprint(at,Vector2(size.x,size.z))
	architecture.cover(solid(at, size), size)

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	Kit.hull(body, Vector3.ZERO, size)
	return body

func lane_center(index: int) -> Vector3:
	var z := -8.5 + 7.0 * index if benchmark_runway else RANGE_ENTRY + BAY_WIDTH * (index + .5)
	return Vector3(FIRING_LINE, 4, z)

func sign_text(at: Vector3, title: String, scale_px: float, yaw: float) -> Label3D:
	var label := Label3D.new()
	label.text = title
	label.font = DISPLAY
	label.font_size = 96
	label.pixel_size = scale_px
	label.outline_size = 6
	label.outline_modulate = Kit.INK
	label.modulate = Kit.WHITE
	label.position = at
	label.rotation.y = yaw
	add_child(label)
	return label

func benchmark_sign(at: Vector3, title: String, detail: String) -> void:
	var board := solid(at, Vector3(5.4, 2.4, .5))
	Kit.box(board, Vector3.ZERO, Vector3(5.4, 2.4, .5), Kit.INK)
	Kit.box(board, Vector3(0, .99, .26), Vector3(5, .065, .04), Kit.GOLD, 1.2)
	sign_text(at + Vector3(0, .24, .27), title, .009, 0)
	sign_text(at + Vector3(0, -.54, .27), detail, .0038, 0).modulate = Kit.CYAN
	bake_footprint(at, Vector2(5.4, .5))

func firing_range() -> void:
	# The approach and the range share a seam, never a firing lane.
	var width := RANGE_END - RUNWAY_WIDTH * .5
	var rows := DISTANCES.size() + (0 if benchmark_runway else 1)
	var pitch := 7.0 if benchmark_runway else BAY_WIDTH
	var depth := pitch * rows
	var surface := deck(Vector3(RANGE_END - width * .5, 4, lane_center(0).z + (depth - pitch) * .5), width, depth)
	surface.set_instance_shader_parameter("range_floor", true)
	surface.set_instance_shader_parameter("bay_width", pitch)
	if benchmark_runway:
		benchmark_sign(Vector3(10.8, 5.2, -10.5), "RANGE  >>", "08    /    16    /    26    /    40 M")
	else:
		deck(Vector3(32.5, 4, -5.5), 37, 13)
		var bay := lane_center(DISTANCES.size())
		cover(bay + Vector3(5, .7, 0), Vector3(.75, 1.4, 5))
	for i in rows:
		var line := lane_center(i)
		var wall := solid(line + Vector3(44, 3, 0), Vector3(1.4, 6, pitch))
		architecture.backstop(wall, pitch)
		bake_footprint(wall.position, Vector2(1.4, pitch))
		var title := "%02d M" % DISTANCES[i] if i < DISTANCES.size() else "COVER"
		sign_text(wall.position + Vector3(-.76, 1.45, 0), title, .018, -PI / 2)
		var stencil := sign_text(line + Vector3(1.15,.025,0), title, .011, -PI / 2)
		stencil.rotation.x = -PI / 2
		if i == DISTANCES.size():
			continue
		var track := line + Vector3.RIGHT * DISTANCES[i]
		Kit.box(self, track, Vector3(.52,.045,5.7), Kit.INK)
		for side: int in [-1, 1]:
			Kit.box(self, track + Vector3(0,.026,side * 2.7), Vector3(.52,.018,.13), Kit.GOLD, 1.0)

func traversal_course() -> void:
	# Turn left at spawn. The lower lane also gives a way back past the steps.
	deck(Vector3(-49, 4, -5), 70, 14)
	deck(Vector3(-17, 4, 9), 6, 14)
	if benchmark_runway:
		benchmark_sign(Vector3(-10.8, 5.2, -10.5), "<<  MANTLE", "WALL    /    DASH    /    SWING")
	else:
		floor_label(Vector3(-15, 4, 9), "MANTLE", .009, PI / 2)
	cover(Vector3(-29, 5.4, -4), Vector3(6, 2.8, 7))
	cover(Vector3(-51, 5.65, -4), Vector3(6, 3.3, 7))

	# Each landing gives enough distance to approach the next face at dash speed.
	mantle_step(-20, 4.0, 3.0, 20)
	mantle_step(-40, 7.0, 3.3, 20)
	mantle_step(-60, 10.3, 3.6, 24)
	var turn := sign_text(Vector3(-72, 13.93, 7), "SWING  >>", .012, PI / 2)
	turn.rotation.x = -PI / 2

	# Stagger the sockets so the next arch is visible past the current one.
	arch(Vector3(-73, 17, -16), 11, 1.8)
	deck(Vector3(-62, 8, -32), 18, 12)
	arch(Vector3(-58, 14, -46), 13, 2.2)
	deck(Vector3(-69, 6, -64), 16, 14)
	arch(Vector3(-72, 8, -78), 11, 1.8)
	deck(Vector3(-57, 4, -105), 22, 32)
	arch(Vector3(-57, 6, -111), 11, 1.8)

func mantle_step(face_x: float, base_y: float, rise: float, length: float) -> void:
	var lip := Vector3(face_x, base_y + rise, 9)
	deck(lip + Vector3.LEFT * length * .5, 14, length, 0.0, PI / 2)
	# Close the recess below the two-metre deck so an early jump meets one flat wall.
	var size := Vector3(.5, rise - 2.0, 14)
	var skirt := solid(lip + Vector3(-.25, -2.0 - size.y * .5, 0), size)
	Kit.box(skirt, Vector3.ZERO, size, Kit.INK)
	# The end panels straddle the collision face. Mount the markings on the outside.
	var panel_face := lip + Vector3.RIGHT * (Architecture.DECK_END_PANEL_DEPTH * .5)
	Kit.box(self, panel_face + Vector3(0, -.18, 0), Vector3(.02, .1, 12.5), Kit.CYAN, 1.1)
	sign_text(panel_face + Vector3(.02, -.96, 0), "%.1f M" % rise, .011, PI / 2)
	var mark := Vector3(face_x + 9, base_y + .012, 9)
	Kit.box(self, mark, Vector3(.17, .018, 5.4), Kit.GOLD, .6)
	for side: int in [-1, 1]:
		var arrow := Kit.box(self, mark + Vector3(-.75, 0, side * .4), Vector3(.14, .018, 1), Kit.GOLD, .6)
		arrow.rotation.y = side * .62

func deck(at: Vector3, width: float, depth: float, pitch := 0.0, yaw := 0.0) -> MeshInstance3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = at
	body.rotation = Vector3(pitch, yaw, 0)
	var surface := architecture.deck(body, width, depth, paving)
	var base := Vector3(width - 1.2, 1.44, depth - 1.4)
	Kit.hull(body, Vector3.DOWN * 2.72, base)
	for side: int in [-1, 1]:
		for i in range(int(width / 2)):
			var fin := Vector3(-width * 0.5 + 1.3 + i * 2, -3.2, side * (depth * 0.5 - 1.2))
			var bounds := Vector3(1.1, 2.8 + sin(i * 3.5), 1.3)
			Kit.hull(body, fin, bounds)
	return surface

func arch(center: Vector3, radius: float, thickness: float) -> void:
	_arch_id += 1
	var step := PI / 13.0
	for i in range(13):
		var angle := (i - 6) * step
		var at := center + Vector3.UP.rotated(Vector3.BACK, angle) * radius
		var length := 2.0 * (radius + thickness * 0.5) * tan(step * 0.5)
		var body := solid(at, Vector3(length, thickness, 3))
		body.rotation.z = angle
		body.add_to_group("swing_arch")
		var socket := Vector3(0, -thickness * 0.5 - 0.16, 0)
		body.set_meta("socket", body.to_global(socket))
		body.set_meta("arch_id", _arch_id)
		if abs(i - 6) <= 3:
			swing_points[body.to_global(socket)] = _arch_id
		architecture.arch_segment(body, Vector3(length, thickness, 3), i, socket)

func drifting_dust() -> void:
	var field := ParticleProcessMaterial.new()
	field.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	field.emission_box_extents = Vector3(39, 14, 82)
	field.direction = Vector3(-1, -.45, .14)
	field.spread = 19.0
	field.initial_velocity_min = 1.5
	field.initial_velocity_max = 3.3
	field.gravity = Vector3(0,-.18,0)
	field.scale_min = .45
	field.scale_max = 1.4
	var dust := QuadMesh.new()
	dust.size = Vector2(.017,.035)
	var surface := StandardMaterial3D.new()
	surface.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	surface.albedo_color = Color(1.0, .91, .73, .62)
	surface.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust.material = surface
	motes.position = Vector3(8, 10, -53)
	motes.process_material = field
	motes.draw_pass_1 = dust
	motes.amount = 1450
	motes.lifetime = 7.0
	motes.preprocess = 4.0
	motes.visibility_aabb = AABB(Vector3(-69,-45,-100), Vector3(125,70,200))
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
