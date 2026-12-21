extends RefCounted

const Walker = preload("res://player/walker.gd")
# Local animation time. One key every six physics ticks at 120 Hz.
const INTERVAL := 0.05
const AIR_RELEASE := 0.12
const ROLL_RELEASE := .11
# Pitch in degrees, belt height and forward displacement in metres.
# Load, dive, kick over the shoulder, roll low, drive back up.
const ARC: Array[Vector3] = [
	Vector3(0, .93, 0), Vector3(13, .77, .06), Vector3(52, .81, .13),
	Vector3(77, 1.01, .10), Vector3(93, 1.20, .02), Vector3(121, 1.27, -.06),
	Vector3(160, 1.17, -.10), Vector3(201, .60, -.04), Vector3(249, .20, .08),
	Vector3(302, .18, .16), Vector3(348, .48, .12), Vector3(362, .83, .05),
	Vector3(360, .93, 0)
]
# Hip flexion, knee bend, toe point. The left boot whips up first.
const KICK: Array[Vector3] = [
	Vector3(44, 85, 9), Vector3(41, 94, 10), Vector3(6, 29, 25),
	Vector3(-8, 16, 31), Vector3(-19, 42, 25), Vector3(-15, 40, 23),
	Vector3(4, 23, 19), Vector3(29, 44, 12), Vector3(71, 74, 10),
	Vector3(101, 121, 2), Vector3(89, 137, -16), Vector3(35, 124, -20),
	Vector3(26, 101, -10)
]
const TRAIL: Array[Vector3] = [
	Vector3(58, 96, 9), Vector3(66, 112, 14), Vector3(20, 45, 30),
	Vector3(15, 19, 31), Vector3(26, 13, 36), Vector3(49, 21, 32),
	Vector3(81, 48, 25), Vector3(100, 85, 17), Vector3(110, 114, 10),
	Vector3(107, 115, 4), Vector3(111, 106, 0), Vector3(79, 82, 6),
	Vector3(67, 84, 4)
]
# Load the hips, extend through the boost, then unfold into the airborne stance.
# Belt height, hip turn and torso lean. Angles are in degrees.
const AIR: Array[Vector3] = [
	Vector3(.93, 0, 0), Vector3(.86, 19, -5), Vector3(.90, 47, 6),
	Vector3(.99, 69, 21), Vector3(1.04, 80, 27), Vector3(1.05, 83, 24),
	Vector3(1.03, 80, 17), Vector3(.99, 72, 9), Vector3(.94, 58, 1),
	Vector3(.90, 39, -5), Vector3(.89, 20, -6), Vector3(.91, 6, -2),
	Vector3(.93, 0, 0)
]
# Ankle distance behind the hip, vertical offset and boot pitch in degrees.
# The high heel leads the kick. The other leg extends one key later.
const HIGH: Array[Vector3] = [
	Vector3(.11, -.53, -25), Vector3(.23, -.39, -22), Vector3(.43, -.16, -7),
	Vector3(.62, .10, 22), Vector3(.72, .27, 49), Vector3(.73, .31, 62),
	Vector3(.72, .26, 58), Vector3(.68, .16, 46), Vector3(.59, .01, 29),
	Vector3(.46, -.17, 10), Vector3(.32, -.35, -6), Vector3(.20, -.50, -16),
	Vector3(.14, -.58, -20)
]
const LOW: Array[Vector3] = [
	Vector3(.08, -.58, -28), Vector3(.16, -.53, -26), Vector3(.32, -.42, -16),
	Vector3(.52, -.27, 2), Vector3(.68, -.13, 23), Vector3(.75, -.04, 39),
	Vector3(.76, -.02, 44), Vector3(.73, -.06, 39), Vector3(.66, -.15, 28),
	Vector3(.54, -.27, 12), Vector3(.39, -.40, -4), Vector3(.25, -.51, -15),
	Vector3(.16, -.57, -20)
]
var ground := false
var load_end: float:
	get:
		return 1.6 if ground else 2.4
var time := 0.0
var weight := 0.0
var air_pose := Vector3.ZERO
var dive := 0.0
var trail := Vector3.ZERO
var diagonal := 0.0
var _side := 1.0
var _contact := INF
var curl := 0.0
var brace := 0.0
var recover := 0.0
var aimed := false
var roll := Transform3D.IDENTITY
var _direction := Vector3.FORWARD
var _yaw := 0.0
var _unfold := 0.0
var _climb := 0.0

func sample(keys: Array[Vector3]) -> Vector3:
	var last := keys.size() - 1
	var i := mini(floori(time), last - 1)
	return keys[i].cubic_interpolate(keys[i+1], keys[maxi(i-1, 0)], keys[mini(i+2, last)], time - i)

func advance(body: Walker, facing: Basis, firing: bool, dt: float) -> void:
	if dt <= 0.0 or body.roll_started or body.dash_started or body.mantling:
		_unfold = 0.0
	elif body.roll_cancelled and ground and weight > 0.0:
		_unfold = ROLL_RELEASE
	if _unfold > 0.0:
		# Freeze the roll keys at contact. Unwind around the belt, even
		# when the player cancels halfway through an inverted roll.
		var previous := smoothstep(0.0, ROLL_RELEASE, _unfold)
		_unfold = maxf(0.0, _unfold - dt)
		var keep := smoothstep(0.0, ROLL_RELEASE, _unfold) / maxf(previous, .000001)
		var belt := Vector3.UP * .93
		var center := belt.lerp(roll * belt, keep)
		var unwind := Basis.IDENTITY.slerp(roll.basis, keep)
		roll = Transform3D(unwind, center - unwind * belt)
		weight *= keep
		curl *= keep
		brace *= keep
		aimed = weight > 0.0 and (aimed or firing)
		return
	if dt == 0.0 or body.low or (weight == 0.0 and not body.roll_started and not body.dash_started):
		weight = 0.0
		roll = Transform3D.IDENTITY
		aimed = false
		curl = 0.0
		brace = 0.0
		_climb = 0.0
		return
	if body.roll_started or body.dash_started:
		ground = body.roll_started
		_contact = INF
		time = 0.0
		aimed = false
		_climb = 0.0 if ground else body.dash_climb
		_direction = body.roll_direction if ground else body.dash_direction.slide(Vector3.UP).normalized()
		if _direction.is_zero_approx():
			_direction = -facing.z
		_side = -1.0 if facing.x.dot(_direction) > 0.1 else 1.0
		_yaw = (-facing.z).signed_angle_to(_direction, Vector3.UP)
	if not ground:
		var air_end := AIR.size() - 1
		time = minf(air_end, time + dt / INTERVAL)
		# Stop loading on first contact, even for a one-tick hop. Ease out
		# with the landing or mantle while the legs continue along their arcs.
		if body.is_on_floor() or body.mantling or body.skim_gain > 0.0:
			_contact = minf(_contact, time)
		weight = smoothstep(0.0, load_end, minf(time, _contact)) * (1.0 - smoothstep(7.5, air_end, time))
		if _contact < INF:
			weight *= 1.0 - smoothstep(0.0, AIR_RELEASE, (time - _contact) * INTERVAL)
		# The boots trail the world-space dash even if the view turns.
		trail = facing.inverse() * -_direction
		# Zero on the axes, full at 45 degrees. Face into a forward dive,
		# but open the hips toward the boots when kicking out in retreat.
		diagonal = clampf(4.0 * trail.x * trail.x * trail.z * trail.z, 0.0, 1.0)
		air_pose = sample(AIR)
		air_pose.y = -trail.x * deg_to_rad(air_pose.y)
		var hip_turn := -0.72 if trail.z > 0.0 else 0.78
		air_pose.y *= lerpf(1.0, hip_turn, diagonal)
		dive = smoothstep(0.0, 3.6, time) * (1.0 - smoothstep(4.0, 11.0, time)) * lerpf(1.0, 0.5, _climb)
		air_pose.z = lerpf(deg_to_rad(air_pose.z), -0.68 * dive, maxf(trail.z, 0.0))
		if trail.z > 0.0:
			air_pose.z = lerpf(air_pose.z, -0.60 * dive, diagonal)
		roll = Transform3D.IDENTITY
		curl = 0.0
		brace = 0.0
		return
	var end := ARC.size() - 1
	time = minf(end, time + dt * end / Walker.ROLL_DURATION)
	weight = smoothstep(0.0, load_end, time) * (1.0 - smoothstep(10.0, end, time))
	curl = smoothstep(3.6, 7.1, time) * (1.0 - smoothstep(9.0, 11.7, time))
	brace = smoothstep(3.2, 5.8, time) * (1.0 - smoothstep(5.91, 7.8, time))
	recover = smoothstep(6.1, 8.5, time)
	if weight == 0.0:
		aimed = false
		roll = Transform3D.IDENTITY
		return
	# Do not sweep the barrel back across the head between shots.
	aimed = aimed or firing
	# Follow the original world direction through a camera turn, including ±PI.
	_yaw += angle_difference(_yaw, (-facing.z).signed_angle_to(_direction, Vector3.UP))
	var turn := smoothstep(0.0, 2.5, time) * (1.0 - smoothstep(8.8, end, time))
	var heading := Basis(Vector3.UP, _yaw * turn)
	var arc := sample(ARC)
	var rotation := heading * Basis(Vector3.LEFT, deg_to_rad(arc.x))
	var pivot := Vector3.UP * .93
	roll = Transform3D(rotation, heading * Vector3(0, arc.y, -arc.z) - rotation * pivot)

func air_step(side: float) -> Vector3:
	var step := sample(HIGH if side == _side else LOW)
	# Point each boot as its leg extends and relax it as the knee comes back.
	var point := lerpf(-0.38, -1.55, smoothstep(0.12, 0.75, step.x))
	var behind := maxf(trail.z, 0.0)
	# When retreating, keep both boots below the carbine.
	step.y -= behind * 0.15 + maxf(-trail.z, 0.0) * 0.24
	# Stagger the knees so the near boot clears the far shin in the chase view.
	if side != _side:
		step.x -= 0.11 * diagonal
		step.y -= 0.14 * diagonal
	if trail.z > 0.0:
		behind = lerpf(behind, 1.0, diagonal)
	step.z = lerpf(deg_to_rad(step.z), point, behind)
	return step

func roll_leg(i: int, thigh: Node3D, shin: Node3D, boot: Node3D) -> void:
	var side := -1.0 if i == 0 else 1.0
	var keys := KICK if i == 0 else TRAIL
	var outward := Basis(Vector3.BACK, side * (0.10 + 0.22 * curl))
	var angles := sample(keys) * (PI / 180.0)
	var upper := outward * Basis(Vector3.RIGHT, angles.x)
	var lower := upper * Basis(Vector3.LEFT, angles.y)
	thigh.basis = thigh.basis.slerp(upper, weight)
	shin.position = thigh.transform * (Vector3.DOWN * 0.415)
	shin.basis = shin.basis.slerp(lower, weight)
	boot.position = shin.transform * (Vector3.DOWN * 0.402)
	boot.basis = boot.basis.slerp(lower * Basis(Vector3.LEFT, angles.z), weight)
