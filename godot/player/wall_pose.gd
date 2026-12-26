extends RefCounted

const Walker = preload("res://player/walker.gd")
const Kit = preload("res://art/kit.gd")

# Choose the near limbs once at contact. Turning the camera must not
# swap the supporting foot or spin the body around the planted glove.
var limb := 0
var away := 1.0
var frame := Basis.IDENTITY
var weight := 0.0
var hand := 0.0
var palm := Vector3.ZERO
var compression := 0.0
var extension := 0.0
var release := 0.0
var trail := 0.0
var _trail_depth := .4
var _normal := Vector3.ZERO
var _distance := .4
var _age := 0.0
var _kick := -1.0
var _grip := 0.0
# Alternating steps while running up the wall.
const STEPS := 3.6
var climb := 0.0
var _gait := 0.0
func advance(body: Walker, facing: Basis, dt: float, blocked: float, busy: float) -> void:
	var contact := body.wall_distance > 0.0
	if dt <= 0.0:
		_normal = Vector3.ZERO
		_kick = -1.0
		_age = 0.0
		_distance = .4
		_grip = 0.0
		weight = 0.0
		hand = 0.0
		extension = 0.0
		release = 0.0
		climb = 0.0
		trail = 0.0
		compression = 0.0
		return
	var interrupted := body.is_on_floor() or body.mantling or body.diving
	if interrupted:
		_kick = -1.0
		contact = false
	elif body.jump_number == Walker.Jump.WALL:
		if _grip == 0.0:
			choose_side(body.push_normal, facing)
			_distance = .4
			_age = 0.0
		_normal = body.push_normal
		_kick = 0.0
		# A buffered kick may have no previous frame of contact.
		_grip = maxf(_grip, .65)
	elif contact:
		if _normal.dot(body.kick_normal) < .95 or _grip == 0.0:
			choose_side(body.kick_normal, facing)
			_age = 0.0
		_normal = body.kick_normal
		_distance = body.wall_distance
		_kick = -1.0
		_age += dt
	if _normal.is_zero_approx():
		return
	if _kick >= 0.0:
		# The hand leaves first. Straighten both legs, then fold the knees.
		_kick += dt
		release = smoothstep(0.0, .095, _kick)
		extension = smoothstep(0.0, .042, _kick) * (1.0 - smoothstep(.07, .19, _kick))
		_grip = move_toward(_grip, 1.0 if _kick < .05 else 0.0, dt * 8.0)
	else:
		extension = 0.0
		release = 0.0
		var rate := 20.0 if interrupted else (16.0 if contact else 11.0)
		_grip = move_toward(_grip, float(contact), dt * rate)
	climb = move_toward(climb, float(body.climbing), dt * 12.0)
	_gait = _gait + dt * STEPS * TAU if climb > 0.0 else 0.0
	weight = smoothstep(0.0, 1.0, _grip) * (1.0 - blocked)
	hand = minf(hand, weight)
	if weight <= 0.0:
		trail = 0.0
		_normal = Vector3.ZERO
		return
	var right := facing.inverse() * _normal * away
	frame = Basis(right, Vector3.UP, right.cross(Vector3.UP)).orthonormalized()
	var impact := smoothstep(0.0, .065, _age) - smoothstep(.07, .19, _age)
	compression = (.42 + .58 * impact) * (1.0 - extension)
	# The feet straddle the pelvis. Check the second foothold at corners.
	if contact:
		var lower := body.global_position + Vector3.UP * .40 - facing * frame.z * .13
		var support := Kit.ray(body.get_world_3d().direct_space_state, lower, lower - _normal * .5, body.collision_mask)
		var solid := not support.is_empty() and _normal.dot(support.normal) > .97
		if solid:
			_trail_depth = lower.distance_to(support.position)
		trail = move_toward(trail, float(solid), dt * 14.0)
	elif _kick >= 0.0:
		trail = move_toward(trail, 1.0, dt * 16.0)
	var supported := false
	if contact and busy < 1.0:
		# Short walls can support a foot without supporting a hand. Sample
		# the actual palm plane so the glove clears sloped surfaces and lips.
		var at := body.global_position + Vector3.UP * (1.94 - .11 * compression)
		at += _normal.cross(Vector3.UP) * .06 * away
		var hit := Kit.ray(body.get_world_3d().direct_space_state, at, at - _normal * .62, body.collision_mask)
		if not hit.is_empty() and _normal.dot(hit.normal) > .97:
			var point: Vector3 = hit.position
			palm = facing.inverse() * (point - body.global_position + _normal * .055)
			supported = true
	var target := weight * (1.0 - busy) if supported or (_kick >= 0.0 and hand > 0.0) else 0.0
	hand = move_toward(hand, target, dt * (20.0 if supported else 12.0))

func choose_side(normal: Vector3, facing: Basis) -> void:
	limb = 1 if normal.dot(facing.x) < 0.0 else 0
	away = 1.0 if limb == 0 else -1.0

func ankle(lead: bool) -> Vector3:
	var depth := _distance if lead else _trail_depth
	var height := lerpf(.42, .37, extension) if lead else .37
	var along := .16 if lead else -.13
	# The boots take turns on the way up. The rising one swings clear of the wall.
	var phase := _gait + (0.0 if lead else PI)
	var lift := .17 * sin(phase) * climb
	var clear := .09 * maxf(0.0, cos(phase)) * climb
	# Load the forefoot with the heel lifted. Both legs extend together.
	var reach := .19 if lead else .17
	return frame * Vector3((.216 - depth - reach * extension + clear) * away,
		height - .02 * extension + lift, along)

# The planted hand reaches and pulls in time with the boots.
func pull() -> float:
	return (.11 * sin(_gait + PI) - .11) * climb

func boot() -> Basis:
	return frame * Basis(Vector3.UP, PI * .5 * away) * Basis(Vector3.RIGHT, .50 - .05 * extension)
