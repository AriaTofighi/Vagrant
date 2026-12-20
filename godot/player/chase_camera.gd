extends Camera3D

const Setup = preload("res://tuning/setup.gd")
const Walker = preload("res://player/walker.gd")
const ZOOM := 2.0
const ZOOM_SECONDS := 0.12
var yaw := 0.0
var pitch := 0.0
var recoil := 0.0
var eye := Vector3.ZERO
var _distance := 5.0
var _probe := SphereShape3D.new()
var _pivot := Vector3.ZERO
var _shoulder := 0.0
var _roll := 0.0
var _speed_blend := 0.0
var _magnification := 1.0
var _last_velocity := Vector3.ZERO
var aim := Basis.IDENTITY

func _ready() -> void:
	near = 0.06
	far = 560.0
	keep_aspect = Camera3D.KEEP_HEIGHT
	_probe.radius = 0.22

func reset(at: Vector3) -> void:
	yaw = 0.0
	pitch = deg_to_rad(-6.5)
	recoil = 0.0
	_roll = 0.0
	_speed_blend = 0.0
	_magnification = 1.0
	_last_velocity = Vector3.ZERO
	_distance = 5.0
	eye = at + Vector3.UP * 1.65
	_pivot = at + Vector3.UP * 2.2
	place()

func look(delta: Vector2, tune: Setup) -> void:
	var sensitivity := tune.sensitivity / _magnification
	yaw = wrapf(yaw - deg_to_rad(delta.x * sensitivity), -PI, PI)
	var change := deg_to_rad(delta.y * sensitivity) * (1.0 if tune.invert else -1.0)
	if change < 0:
		var paid := minf(recoil, -change)
		recoil -= paid
		change += paid
	pitch = clampf(pitch + change, -1.37, 1.37)
	place()

func place() -> void:
	# Roll only the image. Keep the shoulder, wall probe and aim ray stable.
	aim = Basis.from_euler(Vector3(minf(pitch + recoil, 1.42), yaw, 0))
	basis = aim * Basis(Vector3.BACK, _roll)
	position = _pivot + aim * Vector3(_shoulder, 0, _distance)

func follow(body: Walker, zooming: bool, tune: Setup, dt: float) -> void:
	var velocity := body.velocity
	var swinging := body.hook.taut
	recoil = move_toward(recoil, 0, dt * 0.10)
	var turn := 0.0
	if swinging and dt > 0.0 and velocity.length_squared() > 64.0:
		var sideways := (velocity - _last_velocity).slide(velocity.normalized()).dot(aim.x)
		turn = clampf(sideways / (dt * 70.0), -1.0, 1.0) * smoothstep(8.0, 26.0, velocity.length())
	_last_velocity = velocity
	_roll = lerpf(_roll, -turn * deg_to_rad(tune.bank), 1.0 - exp(-dt * 8.0))
	_speed_blend = lerpf(_speed_blend, smoothstep(13.0, 40.0, velocity.length()), 1.0 - exp(-dt * 7.0))
	_magnification = move_toward(_magnification, ZOOM if zooming else 1.0, dt * (ZOOM - 1.0) / ZOOM_SECONDS)
	var horizontal := tune.fov + tune.speed_fov * _speed_blend
	fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(horizontal) * 0.5) * 9.0 / 16.0 / _magnification))
	fit_posture(body, tune, dt)

func fit_posture(body: Walker, tune: Setup, dt: float) -> void:
	eye = body.global_position + Vector3.UP * body.eye_height
	_pivot = body.global_position + Vector3.UP * body.pivot_height
	place()
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _probe
	query.collision_mask = 1
	# Keep the shoulder sweep's starting point out of low ceilings.
	query.transform = Transform3D(Basis.IDENTITY, eye)
	query.motion = _pivot - eye
	var space := get_world_3d().direct_space_state
	_pivot = eye.lerp(_pivot, space.cast_motion(query)[0])
	query.transform = Transform3D(Basis.IDENTITY, _pivot)
	query.motion = aim * Vector3(tune.shoulder, 0, tune.distance)
	var clearance := tune.distance * space.cast_motion(query)[0]
	if clearance <= _distance:
		_distance = clearance
	else:
		_distance = minf(_distance + dt * 9.0, lerpf(_distance, clearance, 1.0 - exp(-dt * 10.0)))
	_shoulder = tune.shoulder * _distance / tune.distance
	place()
