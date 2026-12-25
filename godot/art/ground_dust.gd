extends MultiMeshInstance3D

const Kit = preload("res://art/kit.gd")
const CAPACITY := 128
const SPACING := .32

class Puff:
	var at: Vector3
	var frame: Basis
	var drift: Vector3
	var tint: Color
	var size: Vector2
	var duration: float
	var age := 0.0

var _pool: Array[Puff] = []
var _count := 0
var _distance := 0.0
var _wall_travel := 0.0
var _side := 1.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, .42, 1.0])
	falloff.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, .65), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = falloff
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(.5, .5)
	texture.fill_to = Vector2(1, .5)
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = texture
	paint.vertex_color_use_as_albedo = true
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = CAPACITY
	custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for i in CAPACITY:
		_pool.append(Puff.new())
	clear()

var _dirty := false

func clear() -> void:
	_wall_travel = 0.0
	_count = 0
	_distance = 0.0
	_side = 1.0
	_dirty = false
	multimesh.visible_instance_count = 0

func contact(body: CharacterBody3D, sole: Vector3, sliding: bool, step: bool, dt: float) -> void:
	if body.is_on_floor():
		_wall_travel = 0.0
	if not sliding:
		_distance = 0.0
	if not body.is_on_floor() or not (sliding or step):
		return
	var travel := body.get_position_delta().slide(body.get_floor_normal())
	var speed := travel.length() / maxf(dt, .001)
	var strength := smoothstep(3.0, 18.0, speed) if sliding else smoothstep(6.0, 15.0, speed)
	if strength <= 0.0:
		return
	if sliding:
		_distance += travel.length()
		if _distance < SPACING:
			return
		_distance = fmod(_distance, SPACING)
		_side = -_side
	# Sample the deck under the contact, including the lip of a ramp.
	var hit := Kit.ray(get_world_3d().direct_space_state, sole + Vector3.UP * .18,
		sole - Vector3.UP * .32, 1)
	if hit.is_empty() or hit.normal.y < .7:
		return
	var normal: Vector3 = hit.normal
	var forward := travel.slide(normal).normalized()
	var across := forward.cross(normal)
	var frame := Basis(across, forward, normal)
	var point: Vector3 = hit.position + normal * .014
	var side := _side if sliding else signf((sole - body.global_position).dot(across))
	if sliding:
		point += across * side * _rng.randf_range(.16, .26)
	# A dark contact mark keeps the pale plume legible on sunlit paving.
	var mark := Vector2(.18, .92) if sliding else Vector2(.23, .42)
	_emit(point, frame, Vector3.ZERO, mark, Color(.10, .15, .24, .42 * strength), .24 if sliding else .17)
	var drift := across * side * (1.65 if sliding else .95) - forward * 1.1 + normal * 1.05
	var size := Vector2(.56, .33) if sliding else Vector2(.43, .28)
	var lift := point + normal * .075
	_emit(lift, frame, drift, size, Color(.46, .51, .62, .46 * strength), .27 if sliding else .21)
	_emit(lift, frame, drift * 1.6, size * .72, Color(1, .88, .68, .64 * strength), .22 if sliding else .17)

func scuff(at: Vector3, normal: Vector3, travel: Vector3, count: int) -> void:
	# A short streak along the contact plane, with small flecks lifting off it.
	var forward := travel.slide(normal).normalized()
	if forward.is_zero_approx():
		return
	var frame := Basis(forward.cross(normal), forward, normal)
	var point := at + normal * .025
	_emit(point, frame, Vector3.ZERO, Vector2(.14, .68), Color(.14, .18, .24, .42), .18)
	for i in count:
		var drift := normal * _rng.randf_range(.6, 1.5) - forward * _rng.randf_range(.9, 3.4)
		drift += frame.x * _rng.randf_range(-1.6, 1.6)
		_emit(point, frame, drift, Vector2(.26, .16), Color(1, .88, .68, .68), .21)

func dive_slide(body: CharacterBody3D, strength: float) -> void:
	# Fan dust behind the new slide direction, including a turn on landing.
	var normal := body.get_floor_normal()
	var forward := body.velocity.slide(normal).normalized()
	if forward.is_zero_approx():
		return
	var across := forward.cross(normal)
	var frame := Basis(across, forward, normal)
	var point := body.global_position + normal * .08
	var size := Vector2(.47, .31) * (.65 + strength)
	for side: int in [-1, 1]:
		for i in range(2 + roundi(3 * strength)):
			var spread := across * side * _rng.randf_range(1.5, 3.8)
			var drift := spread - forward * _rng.randf_range(1.0, 4.0) + normal * _rng.randf_range(.7, 2.0)
			var tint := Color(.58, .61, .68, .52) if i % 2 else Color(1, .88, .68, .66)
			_emit(point + across * side * .18, frame, drift * (.65 + strength), size, tint, .2 + .14 * strength)

func scrape(sole: Vector3, normal: Vector3, descent: float) -> void:
	_wall_travel += descent
	if _wall_travel < .21:
		return
	_wall_travel = fmod(_wall_travel, .21)
	var frame := Basis(Vector3.UP.cross(normal), Vector3.UP, normal)
	var at := sole + normal * .018
	_emit(at, frame, Vector3.ZERO, Vector2(.13, .44), Color(.10, .15, .24, .48), .19)
	var drift := normal * .82 + Vector3.DOWN * .6 + frame.x * _rng.randf_range(-.6, .6)
	_emit(at, frame, drift, Vector2(.32, .22), Color(1, .88, .68, .64), .24)

func _emit(at: Vector3, frame: Basis, drift: Vector3, size: Vector2, tint: Color, duration: float) -> void:
	if _count == CAPACITY:
		return
	var puff := _pool[_count]
	_count += 1
	puff.at = at
	puff.frame = frame
	puff.drift = drift * _rng.randf_range(.75, 1.25)
	puff.size = size * _rng.randf_range(.85, 1.15)
	puff.tint = tint
	puff.duration = duration
	puff.age = 0.0
	_dirty = true

func tick(dt: float) -> void:
	if _count == 0:
		return
	for i in range(_count - 1, -1, -1):
		var puff := _pool[i]
		puff.age += dt
		if puff.age >= puff.duration:
			_count -= 1
			_pool[i] = _pool[_count]
			_pool[_count] = puff
	_dirty = true

func _process(_dt: float) -> void:
	if not _dirty:
		return
	_dirty = false
	if _count == 0:
		multimesh.visible_instance_count = 0
		return
	# Only the scuffs lie flat. Face the airborne dust toward the lens so
	# it retains its silhouette when the camera is low behind the boots.
	var camera := get_viewport().get_camera_3d()
	var facing := camera.global_basis if camera else Basis.IDENTITY
	for i in _count:
		var puff := _pool[i]
		var t := puff.age / puff.duration
		var grounded := puff.drift.is_zero_approx()
		var size := puff.size * (1.0 if grounded else .75 + t)
		var frame := (puff.frame if grounded else facing) * Basis.from_scale(Vector3(size.x, size.y, 1))
		var color := puff.tint
		color.a *= 1.0 - smoothstep(.15, 1.0, t)
		multimesh.set_instance_transform(i, Transform3D(frame, puff.at + puff.drift * puff.age))
		multimesh.set_instance_color(i, color)
	multimesh.visible_instance_count = _count
