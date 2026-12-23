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
var skim := 0.0
var skim_limb := 0
var skim_away := Vector3.ZERO
var skim_forward := Vector3.ZERO
var sweep := 0.0
var _skim_age := 1.0
var _outward := Vector3.ZERO
var _along := Vector3.ZERO

# A skim leaves the wall in one tick. Keep the kick plane and the
# selected boot fixed in the world as the camera turns through the arc.
func _advance_skim(body: Walker, facing: Basis, dt: float, blocked: float) -> void:
	if dt <= 0.0:
		_skim_age = 1.0
		skim = 0.0
		return
	if body.skim_gain > 0.0:
		_outward = body.push_normal
		_along = body.velocity.slide(Vector3.UP).slide(_outward).normalized()
		skim_limb = 0 if _outward.dot(facing.x) >= 0.0 else 1
		_skim_age = 0.0
	elif (body.is_on_floor() or body.hook.deployed or body.mantling or body.diving
			or body.dash_started or body.jump_number != Walker.Jump.NONE or body.wall_distance > 0.0):
		_skim_age = 1.0
	_skim_age = minf(1.0, _skim_age + dt)
	var target := (1.0 - smoothstep(.115, .32, _skim_age)) * (1.0 - blocked)
	skim = move_toward(skim, target, dt * (24.0 if target > skim else 17.0))
	if skim > 0.0:
		skim_away = facing.inverse() * _outward
		skim_forward = facing.inverse() * _along
		sweep = smoothstep(0.0, .14, _skim_age)

func skim_step(near_wall: bool) -> Vector3:
	if near_wall:
		return -skim_away * .19 - skim_forward * lerpf(.26, .61, sweep) - Vector3.UP * lerpf(.59, .39, sweep)
	return skim_away * .08 + skim_forward * lerpf(.29, .04, sweep) - Vector3.UP * lerpf(.35, .46, sweep)

func skim_hand() -> Vector3:
	# Brush back with the left glove. On a right wall open the free
	# arm for balance and leave the trigger hand on the grip.
	if skim_limb == 0:
		return -skim_away * lerpf(.36, .16, sweep) - skim_forward * (.08 + .38 * sweep) - Vector3.UP * .23
	return skim_away * .39 + skim_forward * (.31 - .39 * sweep) - Vector3.UP * .19

func advance(body: Walker, facing: Basis, dt: float, blocked: float, busy: float) -> void:
	_advance_skim(body, facing, dt, blocked)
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
	var interrupted := body.is_on_floor() or body.mantling or body.hook.deployed or body.diving
	if interrupted or body.skim_gain > 0.0:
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
	weight = smoothstep(0.0, 1.0, _grip) * (1.0 - blocked) * (1.0 - skim)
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
