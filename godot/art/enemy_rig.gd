extends RefCounted

const Finishes = preload("res://art/finishes.gd")
const STRIDER = preload("res://art/strider.glb")
const KESTREL = preload("res://art/kestrel.glb")
const WARDEN = preload("res://art/warden.glb")
const SKITTERER = preload("res://art/skitterer.glb")
const WEAVER = preload("res://art/weaver.glb")
# How an Agent's body follows what it does. It sinks while it winds up, then
# springs past its rest as the attack goes.
const COIL := 0.11
const COIL_PITCH := 0.10
const RELEASE := 2.3
const BODY_SPRING := 190.0
const BODY_DAMPING := 13.0
# Cloth, chains and keys.
const HANG_SPRING := 70.0
const HANG_DAMPING := 6.5
const HANG_LIMIT := 0.75

class Hanging:
	var bone := -1
	var phase := 0.0
	var angle := Vector2.ZERO
	var speed := Vector2.ZERO

class Turning:
	var bone := -1
	var axis := Vector3.RIGHT
	var angle := 0.0

var root: Node3D
var skeleton: Skeleton3D
var armor: MeshInstance3D
var core: MeshInstance3D
var edges: Array[MeshInstance3D] = []
# Bobs as it walks. Fliers drift instead.
var walks := true
var _light: StandardMaterial3D
var _hanging: Array[Hanging] = []
var _turning: Array[Turning] = []
var _coil := 0.0
var _coil_speed := 0.0
var _pitch := 0.0
var _pitch_speed := 0.0
var _was_urgent := false
var _step := 0.0
var _gait := 0.0
var _time := 0.0
var _last_at := Vector3.INF
var _last_yaw := 0.0
var _moving := Vector3.ZERO

static var _shared_lights: Dictionary[Vector2i, StandardMaterial3D] = {}

static func _edge_mat(base: Color, energy: float) -> StandardMaterial3D:
	var key := Vector2i(base.to_rgba32(), roundi(energy * 100.0))
	if not _shared_lights.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = base
		mat.roughness = 0.68
		mat.emission_enabled = true
		mat.emission = base
		mat.emission_energy_multiplier = energy
		_shared_lights[key] = mat
	return _shared_lights[key]

var _edge_base := Color("ff4339")
var _edge_energy := -1.0

func _init(scene: PackedScene, parent: Node3D) -> void:
	root = scene.instantiate() as Node3D
	parent.add_child(root)
	var rigs := root.find_children("*", "Skeleton3D", true, false)
	if not rigs.is_empty():
		skeleton = rigs[0] as Skeleton3D
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		Finishes.apply(part.mesh)
		if part.skin != null or part.name == "Armor":
			armor = part
		elif part.name.begins_with("Edges"):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			edges.append(part)
		elif part.name == "Core" or core == null:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			core = part
	if not edges.is_empty():
		var src := edges[0].mesh.surface_get_material(0) as StandardMaterial3D
		if src:
			_edge_base = src.emission if src.emission_enabled else src.albedo_color

# Find the loose parts of an Agent.
func wake() -> void:
	for i in skeleton.get_bone_count():
		var id := skeleton.get_bone_name(i)
		if id.begins_with("Swing"):
			var hanging := Hanging.new()
			hanging.bone = i
			hanging.phase = i * 1.7
			_hanging.append(hanging)
		elif id.begins_with("Spin"):
			var turning := Turning.new()
			turning.bone = i
			turning.axis = Vector3.BACK if id == "SpinDial" else Vector3.RIGHT
			_turning.append(turning)
	if not edges.is_empty():
		_light = _edge_mat(_edge_base, 1.9)
		_edge_energy = 1.9
		for edge in edges:
			edge.material_override = _light

# Everything that moves without being told to: weight, cloth, chains, breath.
func live(dt: float, body: Node3D, urgent: bool, grounded: bool) -> void:
	_time += dt
	var at := body.global_position
	var moved := (at - _last_at) / dt if _last_at.is_finite() and at.distance_squared_to(_last_at) < 9.0 else Vector3.ZERO
	var turned := angle_difference(_last_yaw, body.global_rotation.y) / dt
	_last_at = at
	_last_yaw = body.global_rotation.y
	_moving = _moving.lerp(moved, 1.0 - exp(-12.0 * dt))
	var along := body.global_basis.orthonormalized().inverse() * _moving
	if _was_urgent and not urgent:
		_coil_speed += RELEASE
		_pitch_speed -= RELEASE * 1.4
	_was_urgent = urgent
	_coil_speed += ((-COIL if urgent else 0.0) - _coil) * BODY_SPRING * dt - _coil_speed * BODY_DAMPING * dt
	_coil += _coil_speed * dt
	_pitch_speed += ((COIL_PITCH if urgent else 0.0) - _pitch) * BODY_SPRING * dt - _pitch_speed * BODY_DAMPING * dt
	_pitch += _pitch_speed * dt
	var flat := Vector2(along.x, along.z).length()
	var tall := 1.0 + _coil + 0.012 * sin(_time * 2.3)
	var wide := 1.0 - _coil * 0.45
	root.scale = Vector3(wide, tall, wide)
	if walks:
		_gait = lerpf(_gait, clampf(flat / 6.0, 0.0, 1.0) if grounded else 0.0, 1.0 - exp(-9.0 * dt))
		_step += flat * dt * 1.15
		root.position.y = absf(sin(_step)) * 0.11 * _gait
		root.rotation = Vector3(_pitch, sin(_step) * 0.05 * _gait, cos(_step) * 0.075 * _gait)
	else:
		root.position.y = sin(_time * 1.7) * 0.10
		root.rotation = Vector3(_pitch - clampf(along.z * -0.012, -0.22, 0.22), 0.0, sin(_time * 1.2) * 0.035)
	# Loose parts lag behind the way the body goes and flap harder at speed.
	var flap := 0.05 + minf(0.14, flat * 0.007)
	var rate := 2.6 + minf(9.0, flat * 0.45)
	var lag := Vector2(along.z * 0.022 + along.y * 0.016, -along.x * 0.022 + turned * 0.10)
	for each in _hanging:
		var goal := lag + Vector2(sin(_time * rate - each.phase), cos(_time * rate * 0.8 - each.phase) * 0.6) * flap
		each.speed += (goal - each.angle) * HANG_SPRING * dt - each.speed * HANG_DAMPING * dt
		each.angle = (each.angle + each.speed * dt).limit_length(HANG_LIMIT)
		skeleton.set_bone_pose_rotation(each.bone, Quaternion.from_euler(Vector3(each.angle.x, 0.0, each.angle.y)))
	for each in _turning:
		each.angle = wrapf(each.angle + dt * (13.0 if urgent else 0.8), 0.0, TAU)
		skeleton.set_bone_pose_rotation(each.bone, Quaternion(each.axis, each.angle))
	light_up(urgent)

func light_up(urgent: bool) -> void:
	set_edge_energy(5.0 if urgent else 1.9)

func set_edge_energy(energy: float) -> void:
	var snapped := roundf(energy * 2.0) * 0.5
	if is_equal_approx(snapped, _edge_energy) or edges.is_empty():
		return
	_edge_energy = snapped
	_light = _edge_mat(_edge_base, snapped)
	for edge in edges:
		edge.material_override = _light

# Swap the modelled edge for several copies that move on their own and share
# one glow.
func copy_edges(amount: int, parent: Node3D, glow: StandardMaterial3D) -> Array[MeshInstance3D]:
	var copies: Array[MeshInstance3D] = []
	for i in amount:
		var copy := MeshInstance3D.new()
		copy.mesh = edges[0].mesh
		copy.material_override = glow
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(copy)
		copies.append(copy)
	for edge in edges:
		edge.get_parent().remove_child(edge)
		edge.queue_free()
	edges.clear()
	return copies

func bone(bone_name: String) -> int:
	return skeleton.find_bone(bone_name) if skeleton else -1

func rotate_bone(index: int, rot: Quaternion) -> void:
	if skeleton and index >= 0:
		skeleton.set_bone_pose_rotation(index, rot)

func reset_pose() -> void:
	if skeleton:
		skeleton.reset_bone_poses()
