extends "res://player/walker.gd"

# Another player in a co-op run. Their own game moves them. This one walks a
# body through the positions it sends, so machines can see it, aim at it and
# stand on the right side of it.
const Walker = preload("res://player/walker.gd")

signal pushed(peer: int, kind: String, value: Variant)

const CATCH_UP := 0.05
const LOST := 5.0

var peer := 0
var slot := 0
var yaw := 0.0
var aim := Basis.IDENTITY
var kind := 0
var firing := 0.0
# They are pulling the string of a Bow.
var drawing := false
# How far a friend has got with picking them up.
var rescue := 0.0
var _goal := Vector3.ZERO
var _speed := Vector3.ZERO
var _heard := false
var _dashed := false
var _jumped := Jump.NONE
var _landed := 0.0

var _stale := 0.0

# Every class so far phases through machines when it dashes.
func passing() -> bool:
	return dash_time > 0.0 or phasing > 0.0

func down() -> bool:
	return health <= 0

# Everything the others need, once every few steps.
static func describe(body: Walker, view: Basis, facing: float, gun: int, shooting: bool, marks: Array, saved: float) -> Array:
	var bits := int(body.low) | int(body.sprinting) << 1 | int(body.dash_grounded) << 2 | int(shooting) << 3 | int(marks[0]) << 4 | int(body.phasing > 0.0) << 5
	return [body.position, body.velocity, facing, view.get_rotation_quaternion(), body.mode, bits, body.health, body.max_health,
		body.dash_time, body.dash_direction, marks[1], marks[2], body.hover_charge,
		gun, body.spotted, saved]

const SHAPE := [TYPE_VECTOR3, TYPE_VECTOR3, TYPE_FLOAT, TYPE_QUATERNION, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT,
	TYPE_FLOAT, TYPE_VECTOR3, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT]

func receive(data: Array) -> void:
	if data.size() != SHAPE.size():
		return
	for i in SHAPE.size():
		if typeof(data[i]) != SHAPE[i]:
			return
	if not data[0].is_finite() or not data[1].is_finite() or not is_finite(data[2]) \
			or not data[3].is_finite() or not data[3].is_normalized() \
			or not is_finite(data[8]) or not data[9].is_finite() \
			or not is_finite(data[11]) or not is_finite(data[12]) \
			or not is_finite(data[14]) or not is_finite(data[15]):
		return
	_goal = data[0]
	_speed = data[1]
	_stale = 0.0
	yaw = data[2]
	aim = Basis(data[3])
	mode = clampi(data[4], 0, Mode.HOVER) as Mode
	var bits: int = data[5]
	set_low(bits & 1 != 0)
	sprinting = bits & 2 != 0
	dash_grounded = bits & 4 != 0
	drawing = bits & 8 != 0
	if drawing:
		firing = 0.25
	_dashed = _dashed or bits & 16 != 0
	if bits & 32 != 0:
		phasing = maxf(phasing, 0.25)
	if mode == Mode.MANTLE:
		mantle_target = _goal + Vector3.UP * 1.1
	else:
		mantle_target = Vector3.ZERO
	health = data[6]
	max_health = maxi(1, data[7])
	dash_time = data[8]
	dash_direction = data[9]
	if data[10] != Jump.NONE:
		_jumped = clampi(data[10], 0, Jump.WALL) as Jump
	_landed = maxf(_landed, data[11])
	hover_charge = data[12]
	kind = clampi(data[13], 0, 3)
	spotted = data[14]
	rescue = data[15]
	if not _heard or position.distance_to(_goal) > LOST:
		_heard = true
		position = _goal
		velocity = _speed
		reset_physics_interpolation()

func advance(dt: float) -> void:
	firing = maxf(0.0, firing - dt)
	dash_time = maxf(0.0, dash_time - dt)
	phasing = maxf(0.0, phasing - dt)
	dash_started = _dashed
	jump_number = _jumped
	landing_speed = _landed
	_dashed = false
	_jumped = Jump.NONE
	_landed = 0.0
	# Run on between messages, and ease out whatever that got wrong.
	_stale += dt
	if _stale < 0.25:
		_goal += _speed * dt
	var step := _speed * dt + (_goal - position) * minf(1.0, dt / CATCH_UP)
	velocity = step / dt
	if velocity.y <= 0.5 and velocity.y > -1.0 and mode != Mode.AIR and mode != Mode.HOVER:
		# Enough to find the floor that they are standing on.
		velocity.y -= 0.5
	move_and_slide()
	velocity = _speed

# What a machine does to someone else's character happens in their game.
func yank(pull: Vector3) -> void:
	pushed.emit(peer, "yank", pull)

func spot(seconds: float) -> void:
	pushed.emit(peer, "spot", seconds)

func take_damage(_amount: int, _protection_duration := 0.45) -> bool:
	return false

func reset() -> void:
	super()
	_heard = false
