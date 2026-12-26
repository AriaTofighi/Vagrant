extends RefCounted

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
# Local animation time. One key every 0.045 s.
const INTERVAL := 0.045
const LOAD_END := 1.4
const UPRIGHT := 9.0
const RELEASE := 0.11
const FASTEST := 3.0
# Belt height, degrees around the somersault and chest curl in degrees. The
# chest throws first, the tuck speeds the turn up and opening slows it again.
const BODY: Array[Vector3] = [
	Vector3(.93, 0, 0), Vector3(.97, 11, -14), Vector3(.98, 42, -29),
	Vector3(.96, 94, -37), Vector3(.94, 153, -39), Vector3(.93, 212, -38),
	Vector3(.93, 265, -32), Vector3(.94, 308, -20), Vector3(.95, 337, -7),
	Vector3(.95, 354, 3), Vector3(.94, 361, 6), Vector3(.93, 361, 3),
	Vector3(.925, 360, 0)
]
# Ankle distance ahead of the hip, vertical offset and boot pitch in degrees.
# Both boots push off. The left knee snaps to the chest and the right follows
# lower, under the gun. They kick open one after the other to meet the ground.
const LEAD: Array[Vector3] = [
	Vector3(.02, -.66, -20), Vector3(-.05, -.71, -40), Vector3(.10, -.49, -44),
	Vector3(.21, -.27, -50), Vector3(.24, -.20, -54), Vector3(.25, -.19, -54),
	Vector3(.27, -.23, -47), Vector3(.31, -.38, -31), Vector3(.25, -.58, -17),
	Vector3(.15, -.69, -12), Vector3(.09, -.71, -14), Vector3(.07, -.70, -18),
	Vector3(.06, -.69, -21)
]
const TRAIL: Array[Vector3] = [
	Vector3(-.20, -.56, -24), Vector3(-.23, -.63, -42), Vector3(-.15, -.61, -50),
	Vector3(0, -.46, -56), Vector3(.11, -.34, -60), Vector3(.14, -.30, -60),
	Vector3(.15, -.32, -56), Vector3(.15, -.42, -46), Vector3(.10, -.57, -33),
	Vector3(.01, -.66, -26), Vector3(-.10, -.65, -24), Vector3(-.19, -.60, -23),
	Vector3(-.25, -.55, -22)
]

var time := 0.0
var weight := 0.0
# The somersault so far, in radians. The body is upright at each whole turn.
var turn := 0.0
var height := 0.0
var curl := 0.0
var bank := 0.0
var active := false
# Which way the flip travels, seen from the body.
var travel := Vector3.FORWARD
var _direction := Vector3.FORWARD
var _aim_axis := Vector3.FORWARD
var _aimed := 0.0
var _rolling := false
var _side := 1.0
var _throw := 0.0
var _chest := 0.0
var _yaw := 0.0
var _ahead := Vector3.FORWARD
var _rate := 1.0
var _pace := 1.0
var _from := 0.0
var _to := TAU
var _start := 0.0
var _held := 0.0
# What an interrupted flip still has to blend out when the next one starts.
var _slack: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _released := -1.0
var _speed := 0.0
var _exit := Vector2.ZERO

func sample(keys: Array[Vector3]) -> Vector3:
	var last := keys.size() - 1
	var i := mini(floori(time), last - 1)
	return keys[i].cubic_interpolate(keys[i+1], keys[maxi(i-1, 0)], keys[mini(i+2, last)], time - i)

func _pose(which: int) -> Vector3:
	var keys: Array[Vector3] = [BODY, LEAD, TRAIL][which]
	return sample(keys) + _slack[which] * (1.0 - smoothstep(0.0, 2.2, time - _start))

func _stop() -> void:
	active = false
	time = 0.0
	weight = 0.0
	turn = 0.0
	_speed = 0.0
	_released = -1.0

func _begin(body: Walker, facing: Basis, aiming: bool) -> void:
	var spin := wrapf(turn, 0.0, TAU) if active else 0.0
	# Another jump partway round adds a whole turn and stays in the tuck.
	var inverted := spin > 0.9 and spin < TAU - 0.9
	var before: Array[Vector3] = [_pose(0), _pose(1), _pose(2)]
	var again := active
	_held = weight
	time = 2.0 if inverted else 0.0
	_start = time
	_from = spin if spin < PI or inverted else spin - TAU
	_to = TAU * (2.0 if inverted else 1.0)
	var fresh: Array[Vector3] = [sample(BODY), sample(LEAD), sample(TRAIL)]
	for i in 3:
		_slack[i] = before[i] - fresh[i] if again else Vector3.ZERO
	if not again or absf(_from) < 0.05:
		# Go where the player is steering, even against the current motion.
		_direction = body.wished
		if _direction.is_zero_approx():
			_direction = body.velocity.slide(Vector3.UP)
			if _direction.length() < 1.5:
				_direction = -(facing * Basis(Vector3.UP, _yaw)).z
		_direction = _direction.normalized()
		var across := _direction.dot(facing.x)
		_side = -1.0 if across < -0.1 else 1.0
		_rolling = aiming
		_aimed = float(aiming)
	active = true
	_released = -1.0
	# Two turns share the time left, so slow the pose down a little.
	_pace = 0.8 if inverted else 1.0
	_rate = _pace

# Come upright the short way. A landing, dash or wall needs the body at once.
func _release() -> void:
	var spin := wrapf(turn, 0.0, TAU)
	var target := turn - spin + (TAU if spin > PI * 0.9 else 0.0)
	_exit = Vector2(turn, target)
	_released = 0.0
	_speed = clampf(_speed * RELEASE, 0.0, 3.0 * maxf(0.0, target - turn))

func advance(body: Walker, facing: Basis, aim: Basis, aiming: bool, dt: float) -> void:
	if dt <= 0.0:
		_stop()
		return
	var blocked := (body.is_on_floor() or body.mantling or body.low or body.diving or body.dash_started
		or body.climbing or body.wall_distance > 0.0)
	if body.jump_number == Walker.Jump.AIR and not blocked:
		_begin(body, facing, aiming)
	if not active:
		return
	var landing := _landing_rate(body)
	# With no time left to go over, untuck and come back down feet first.
	if _released < 0.0 and (blocked or (landing > FASTEST and wrapf(turn, 0.0, TAU) < PI * 0.9)):
		_release()
	var before := turn
	var last := BODY.size() - 1
	if _released >= 0.0:
		_released += dt
		var s := minf(1.0, _released / RELEASE)
		turn = lerpf(_exit.x, _exit.y, s * s * (3.0 - 2.0 * s)) + _speed * s * (1.0 - s) * (1.0 - s)
		if s >= 1.0:
			_stop()
			return
	else:
		# Hurry when the ground is close.
		var hurry := maxf(_pace, minf(landing, FASTEST))
		_rate = lerpf(_rate, hurry, 1.0 - exp(-dt * 30.0))
		time += dt * _rate / INTERVAL
		if time >= last:
			_stop()
			return
	var pose := _pose(0)
	var first: float = BODY[int(_start)].y
	if _released < 0.0:
		turn = lerpf(_from, _to, (sample(BODY).y - first) / (360.0 - first))
		_speed = (turn - before) / dt
	weight = lerpf(_held, 1.0, smoothstep(0.0, LOAD_END, time)) * (1.0 - smoothstep(8.0, last, time))
	if _released >= 0.0:
		weight *= 1.0 - smoothstep(0.0, RELEASE, _released)
	height = pose.x
	travel = facing.inverse() * _direction
	_throw = smoothstep(0.0, 1.2, time) - smoothstep(1.6, 3.6, time)
	_chest = deg_to_rad(pose.z)
	# Once the gun comes up, roll around its barrel for the rest of the flip. The
	# body can go right over without the sights leaving the target.
	# Too late in the turn, only the gun comes round.
	_rolling = _rolling or (aiming and time < 6.0)
	_aimed = move_toward(_aimed, float(_rolling), dt * 9.0)
	_aim_axis = -(facing.inverse() * aim.z).normalized() * _side

# The body can fly with its chest turned away from the camera's heading.
func face(yaw: float) -> void:
	_yaw = yaw
	_ahead = travel.rotated(Vector3.UP, -yaw)
	# Arch into a backflip before tucking, and lead a side flip with the shoulder.
	curl = _chest + 0.52 * _throw * maxf(0.0, _ahead.z)
	bank = -0.30 * _ahead.x * _throw

# How much faster to turn so that the boots point down before touchdown.
func _landing_rate(body: Walker) -> float:
	if time >= UPRIGHT or body.velocity.y >= 0.0:
		return 0.0
	const AHEAD := 0.3
	var start := body.global_position + Vector3.UP * 0.05
	var path := body.velocity * AHEAD
	var hit := Kit.ray(body.get_world_3d().direct_space_state, start, start + path, 1)
	if hit.is_empty() or hit.normal.y <= 0.7:
		return 0.0
	var left := AHEAD * start.distance_to(hit.position) / path.length()
	return (UPRIGHT - time) * INTERVAL / maxf(left, 0.01)

func _axis() -> Vector3:
	var over := Vector3.UP.cross(travel).normalized()
	return over.slerp(_aim_axis, smoothstep(0.0, 1.0, _aimed)).normalized()

# Face along a diagonal so the flip goes straight over the shoulders.
func _facing() -> Basis:
	var yaw := PI * 0.5 * _ahead.x * _ahead.z
	return Basis(Vector3.UP, yaw * weight * (1.0 - smoothstep(0.0, 1.0, _aimed)))

# Turns the finished pose around its centre of mass, just above the belt.
func frame(belt: Vector3) -> Transform3D:
	var center := belt + Vector3(0, .13, -.10 * weight).rotated(Vector3.UP, _yaw)
	var spin := Basis(_axis(), turn) * _facing()
	# Keep that centre over the capsule while the pose holds it out in front.
	var held := center.lerp(Vector3(0, center.y, 0), weight)
	return Transform3D(spin, held - spin * center)

# How a gun that is on target turns. It only ever rolls around its own barrel.
func sights() -> Basis:
	return Basis(_aim_axis, turn) if _rolling else Basis.IDENTITY

# Look where the jump is going for as long as the neck allows, tuck the chin
# while upside down, then find the ground before the body comes round.
func look(head: Basis) -> Basis:
	var left := wrapf(turn, -PI, PI)
	var over := smoothstep(0.6, 2.6, absf(left))
	var counter := clampf(left, -0.65, 0.35) * (1.0 - over) * weight
	var axis := _facing().inverse() * _axis()
	return Basis(axis, -counter) * Basis(Vector3.RIGHT.rotated(Vector3.UP, _yaw), -0.52 * over * weight) * head

func step(side: float) -> Vector3:
	var key := _pose(1 if side < 0.0 else 2)
	key.z = deg_to_rad(key.z)
	return key

# Hold the gun up across the chest, seen from the torso. The knees pass below it.
# A bow lies flat instead, so its limbs stay out of the way.
func carry(kind: Weapon.Kind, grip: Vector3) -> Transform3D:
	if kind == Weapon.Kind.BOW:
		return Transform3D(Basis.from_euler(Vector3(.22, -.20, -.95)), Vector3(.30, .17, -.07))
	var hold := Basis.looking_at(Vector3(-.55, .72, -.42), Vector3(.72, .66, .20))
	return Transform3D(hold, Vector3(.18, .08, -.26) - hold * grip)
