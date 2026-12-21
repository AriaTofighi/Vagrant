extends RefCounted

const Walker = preload("res://player/walker.gd")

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
func advance(body: Walker, facing: Basis, dt: float, blocked: float) -> void:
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
			or body.dash_started or body.jump_number != Walker.Jump.NONE):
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
