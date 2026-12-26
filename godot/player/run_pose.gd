extends RefCounted

# Yaw relative to the camera. Keep the pelvis and chest in the same turn
# while carrying the gun. Aiming only redirects the upper body on a diagonal.
const STRAFE_LIMIT := deg_to_rad(55.0)
# A jump keeps its heading when the player pulls back further than this.
const AIR_LIMIT := deg_to_rad(110.0)
const NECK_LIMIT := deg_to_rad(72.0)
const SOFT_REACH := 0.79
const LEG_REACH := 0.811

var legs := 0.0
var chest := 0.0
var _facing := 0.0
var _twist := 0.0
var _head := 0.0
var _flying := false
var _loose := false
var _aloft := 0.0
var _shown := 1.0

func advance(direction: Vector3, gait: float, aiming: bool, dt: float, clear := 1.0) -> void:
	if _flying:
		# Land with the heading on screen, even while another pose lets go.
		_flying = false
		_facing = chest
		_twist = legs - chest
		_shown = maxf(clear, 0.001)
	_aloft = move_toward(_aloft, 0.0, dt * 6.0)
	if dt <= 0.0 or (gait <= 0.0 and _aloft * clear <= 0.0):
		_aloft = 0.0
		legs = 0.0
		chest = 0.0
		_facing = 0.0
		_twist = 0.0
		_head = 0.0
		return
	var target := 0.0
	if direction.length_squared() > 0.01:
		var travel := direction.normalized()
		if aiming and travel.z > 0.0:
			travel = -travel
		target = Vector3.FORWARD.signed_angle_to(travel, Vector3.UP)
		if aiming:
			# Leave a dead zone around a pure sidestep. Both sides of
			# the backpedal switch have zero twist inside this zone.
			var diagonal := smoothstep(0.10, 0.70, absf(travel.z))
			target = clampf(target, -STRAFE_LIMIT, STRAFE_LIMIT) * diagonal
	# Finish a free turn in about 0.15 s, or return to aim in 0.1 s.
	# Steer both halves through the same side on a 180-degree reversal.
	var rate := 32.0 if aiming else 20.0
	var blend := 1.0 - exp(-dt * rate)
	var turn := -_facing if aiming else angle_difference(_facing, target)
	_facing = wrapf(_facing + turn * blend, -PI, PI)
	_twist = lerpf(_twist, target if aiming else 0.0, blend)
	# Release the turn as the stance gives way to a jump, dash or stop.
	# A landing eases out of the heading it came down with.
	var weight := maxf(smoothstep(0.0, 0.42, gait), smoothstep(0.0, 1.0, _aloft) * minf(1.0, clear / _shown))
	chest = _facing * weight
	legs = chest + _twist * weight

# Keep the stride's heading through a jump, and follow the path as it curves.
# turned is how far the view moved, so looking around does not turn the body.
# clear drops to zero for poses that set their own facing.
func glide(direction: Vector3, pace: float, aiming: bool, turned: float, held: bool, clear: float, dt: float) -> void:
	if not _flying:
		_flying = true
		_facing = chest
		_twist = legs - chest
		_loose = absf(chest) > 0.05
	_aloft = 1.0
	# A standing jump faces the view, like standing still, until it goes somewhere.
	_loose = _loose or pace > 3.0
	var turn := -_facing
	if _loose and not aiming:
		_facing = wrapf(_facing - turned, -PI, PI)
		turn = 0.0
		if not held and direction.length_squared() > 0.01:
			turn = angle_difference(_facing, Vector3.FORWARD.signed_angle_to(direction, Vector3.UP))
			# Drifting backwards is no reason to spin around in midair.
			turn *= float(absf(turn) < AIR_LIMIT) * smoothstep(2.0, 7.0, pace)
	_facing = wrapf(_facing + turn * (1.0 - exp(-dt * (32.0 if aiming else 9.0))), -PI, PI)
	_twist *= exp(-dt * 20.0)
	if clear <= 0.0:
		# A dash or mantle has already turned the body to the view.
		_facing = 0.0
		_twist = 0.0
	chest = _facing * clear
	legs = chest + _twist * clear

func look_yaw(torso_yaw: float, dt: float) -> float:
	# Keep looking over the same shoulder through the +/- PI seam.
	var look := lerp_angle(_head, 0.0, 1.0 - exp(-dt * 32.0))
	_head = torso_yaw + clampf(angle_difference(torso_yaw, look), -NECK_LIMIT, NECK_LIMIT)
	return _head

# Round off the last 21 mm of extension. Lift a swinging boot to preserve
# its arc, but shorten a step along the floor as it approaches contact.
static func soften(reach: Vector3, normal: Vector3, lift: float) -> Vector3:
	var excess := reach.length() - SOFT_REACH
	if excess <= 0.0:
		return reach
	var buffer := LEG_REACH - SOFT_REACH
	var limit := SOFT_REACH + buffer * excess / (buffer + excess)
	var across := reach.slide(normal)
	var depth := reach.dot(normal)
	var max_depth := sqrt(maxf(0.0, limit * limit - across.length_squared()))
	depth = lerpf(depth, maxf(depth, -max_depth), smoothstep(0.0, 0.025, lift))
	var span := sqrt(maxf(0.0, limit * limit - depth * depth))
	return normal * depth + across.limit_length(span)
