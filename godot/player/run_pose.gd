extends RefCounted

# Yaw relative to the camera. Keep the pelvis and chest in the same turn
# while carrying the gun. Aiming only redirects the upper body on a diagonal.
const STRAFE_LIMIT := deg_to_rad(55.0)
const NECK_LIMIT := deg_to_rad(72.0)
const SOFT_REACH := 0.79
const LEG_REACH := 0.811

var legs := 0.0
var chest := 0.0
var _facing := 0.0
var _twist := 0.0
var _head := 0.0

func advance(direction: Vector3, gait: float, aiming: bool, dt: float) -> void:
	if dt <= 0.0 or gait <= 0.0:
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
	var weight := smoothstep(0.0, 0.42, gait)
	chest = _facing * weight
	legs = chest + _twist * weight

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
