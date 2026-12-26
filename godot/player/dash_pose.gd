extends RefCounted

const Walker = preload("res://player/walker.gd")
# Local animation time. One key every six physics ticks at 120 Hz.
const INTERVAL := 0.05
const AIR_RELEASE := 0.12
const LOAD_END := 2.4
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
var time := 0.0
var weight := 0.0
var air_pose := Vector3.ZERO
var dive := 0.0
var trail := Vector3.ZERO
var diagonal := 0.0
var _side := 1.0
var _contact := INF
var _grounded := false
var _direction := Vector3.FORWARD
var _climb := 0.0

func sample(keys: Array[Vector3]) -> Vector3:
	var last := keys.size() - 1
	var i := mini(floori(time), last - 1)
	return keys[i].cubic_interpolate(keys[i+1], keys[maxi(i-1, 0)], keys[mini(i+2, last)], time - i)

func advance(body: Walker, facing: Basis, _firing: bool, dt: float) -> void:
	if dt == 0.0 or body.low or (weight == 0.0 and not body.dash_started):
		weight = 0.0
		_climb = 0.0
		return
	if body.dash_started:
		_grounded = body.dash_grounded
		_contact = INF
		time = 0.0
		_climb = body.dash_climb
		_direction = body.dash_direction.slide(Vector3.UP).normalized()
		if _direction.is_zero_approx():
			_direction = -facing.z
		_side = -1.0 if facing.x.dot(_direction) > 0.1 else 1.0
	var air_end := AIR.size() - 1
	time = minf(air_end, time + dt / INTERVAL)
	# An air dash stops loading on first contact, even for a one-tick hop. A
	# ground dash leans through the boost and releases as the burst ends. Ease
	# out while the legs continue along their arcs.
	var contact := body.dash_time <= 0.0 if _grounded else body.is_on_floor()
	if contact or body.mantling or body.wall_distance > 0.0 or body.climbing:
		_contact = minf(_contact, time)
	weight = smoothstep(0.0, LOAD_END, minf(time, _contact)) * (1.0 - smoothstep(7.5, air_end, time))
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
