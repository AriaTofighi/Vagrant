extends Node3D

# The ground every Space stands on: its size, its light, its collision and the
# places machines come in. spaces/realm.gd builds on it.
const Kit = preload("res://art/kit.gd")
const Districts = preload("res://combat/districts.gd")

const ARENA_HALF := 112.0
const RIM_STRAIGHT_HALF := 76.0

var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
var motes := GPUParticles3D.new()
var chase_obstacles: Array[AABB] = []
var ground_spawn_points: Array[Vector3] = []
var air_spawn_points: Array[Vector3] = []
# The Space's name.
var title := ""
# Nearly white all over, so the HUD needs dark edges to stand out.
var bright := false
var districts: Districts
# What new parts of the map are added to. The map editor gives each piece its own.
var holder: Node3D = self
var _rng := RandomNumberGenerator.new()
var _projection_surfaces: Array[GeometryInstance3D] = []

func _make_districts() -> Districts:
	return Districts.new()

# The Space's own shape: where its floor is, how far it reaches, and where the
# player comes in.
func ground_y_at(_pos: Vector3) -> float:
	return 0.0

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, 0.0, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, 72.0, ARENA_HALF * 2.0))

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 24.0))

func contacts(_feet: Vector3, _hunter: Vector3, _left_sole: Vector3, _right_sole: Vector3) -> void:
	pass

func set_projection(material: ShaderMaterial) -> void:
	for part in _projection_surfaces:
		part.material_overlay = material

func _setup_atmosphere() -> void:
	atmosphere.ambient_light_color = Color("c5cbe8")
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
	sun.directional_shadow_blend_splits = false
	sun.directional_shadow_max_distance = 176.0

# Whether a machine can land here without hitting something.
func spawn_clear(at: Vector3) -> bool:
	return not chase_obstacles.any(func(block: AABB) -> bool: return block.grow(1.0).has_point(at.slide(Vector3.UP)))

func register_obstacle(at: Vector3, size: Vector3) -> void:
	chase_obstacles.append(obstacle_box(at, size))

func obstacle_box(at: Vector3, size: Vector3) -> AABB:
	var extent := Vector3(size.x * 0.5 + 1.55, 1.0, size.z * 0.5 + 1.55)
	return AABB(at.slide(Vector3.UP) - extent, extent * 2.0)

func solid(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	holder.add_child(body)
	body.position = at
	Kit.hull(body, Vector3.ZERO, size)
	return body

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
	motes.amount = 600
	motes.lifetime = 7.0
	motes.preprocess = 3.0
	motes.visibility_aabb = AABB(Vector3(-126, -26, -126), Vector3(252, 54, 252))
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
