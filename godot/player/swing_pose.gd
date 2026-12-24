extends RefCounted

# How the body hangs while it swings. The cable hand carries the weight, so the
# trunk hangs below it like a weight on a line. The legs hang from the hips as a
# second, looser link. Both feel the real pull of the swing: gravity, the turn
# around the anchor, the snap of a catch and the air rushing past.
const Walker = preload("res://player/walker.gd")

const GRAVITY := 45.0
# Muscle holds the body upright against small forces.
const POSTURE := 14.0
const FORCE_LIMIT := 180.0
const DRAG := 0.17
const LEG_DRAG := 0.46
# Furthest lean from upright, loose and while aiming, and the bend at the hips.
const LOOSE_LIMIT := deg_to_rad(68.0)
const AIM_LIMIT := deg_to_rad(30.0)
const HIP_LIMIT := deg_to_rad(52.0)

class Link:
	var down := Vector3.DOWN
	var spin := Vector3.ZERO
	var _response: float
	var _damping: float

	func _init(response: float, damping: float) -> void:
		_response = response
		_damping = damping

	# A harder pull swings the link into line faster, as it does a pendulum.
	# Keep the spin between steps, so the body overshoots and carries through.
	func follow(force: Vector3, dt: float) -> void:
		var stiffness := _response * force.length()
		spin += down.cross(force) * _response * dt
		spin *= exp(-2.0 * _damping * sqrt(stiffness) * dt)
		# Spin about the link's own axis has no effect on where it points.
		spin = spin.slide(down)
		var turn := spin.length() * dt
		if turn > 0.0:
			down = down.rotated(spin.normalized(), turn).normalized()

# Rotations in the character's own frame.
var trunk := Basis.IDENTITY
var legs := Basis.IDENTITY
# How much the swing drives the pose, and how hard the body is being pulled.
var weight := 0.0
var strain := 0.0
# Turn of the chest and hips towards the direction of travel.
var chest_turn := 0.0
var hip_turn := 0.0
var _upper := Link.new(2.4, 0.55)
var _lower := Link.new(1.15, 0.38)
var _force := Vector3.DOWN * GRAVITY

func reset() -> void:
	trunk = Basis.IDENTITY
	legs = Basis.IDENTITY
	weight = 0.0
	strain = 0.0
	chest_turn = 0.0
	hip_turn = 0.0
	_force = Vector3.DOWN * GRAVITY
	for link: Link in [_upper, _lower]:
		link.down = Vector3.DOWN
		link.spin = Vector3.ZERO

func advance(body: Walker, facing: Basis, before: Vector3, aiming: float, dt: float) -> void:
	if dt <= 0.0:
		reset()
		return
	var hanging := body.hook.active and not body.is_on_floor()
	# Hold on to the momentum for a moment after letting go.
	weight = move_toward(weight, float(hanging), dt * (9.0 if hanging else (6.0 if body.is_on_floor() else 1.3)))
	if weight == 0.0:
		reset()
		return
	# What the body feels is gravity less its own acceleration.
	var felt := Vector3.DOWN * GRAVITY - (body.velocity - before) / dt
	# A long frame must not overshoot the springs.
	dt = minf(dt, 0.033)
	_force = _force.lerp(felt.limit_length(FORCE_LIMIT), 1.0 - exp(-dt * 22.0))
	var pull := weight if hanging else 0.0
	strain = lerpf(strain, smoothstep(30.0, 120.0, _force.length()) * pull, 1.0 - exp(-dt * 9.0))
	var wind := -body.velocity * weight * (1.6 if body.hook.reeling else 1.0)
	var upright := Vector3.DOWN * POSTURE
	_upper.follow(_force * pull + wind * DRAG + upright, dt)
	_lower.follow(_force * pull + wind * LEG_DRAG + upright * 0.7, dt)
	trunk = _frame(facing.inverse() * _upper.down, lerpf(LOOSE_LIMIT, AIM_LIMIT, aiming))
	# Limit the bend at the hips, measured from wherever the trunk ended up.
	var hang := trunk.inverse() * (facing.inverse() * _lower.down)
	legs = trunk * _frame(hang, HIP_LIMIT)
	_face(facing.inverse() * body.velocity, aiming, dt)

# Turn into the direction of travel. Swinging backwards, keep facing the view.
func _face(travel: Vector3, aiming: float, dt: float) -> void:
	var flat := Vector2(travel.x, travel.z)
	var angle := atan2(-flat.x, -flat.y)
	var amount := smoothstep(5.0, 18.0, flat.length()) * weight * (1.0 - smoothstep(1.75, 2.7, absf(angle)))
	var follow := 1.0 - exp(-dt * 7.0)
	chest_turn = lerpf(chest_turn, clampf(angle * 0.5, -0.72, 0.72) * amount * (1.0 - aiming), follow)
	hip_turn = lerpf(hip_turn, clampf(angle * 0.85, -1.15, 1.15) * amount * (1.0 - 0.6 * aiming), follow)

static func _frame(down: Vector3, limit: float) -> Basis:
	var axis := Vector3.DOWN.cross(down)
	if axis.length_squared() < 0.000001:
		return Basis.IDENTITY
	return Basis(axis.normalized(), minf(Vector3.DOWN.angle_to(down), limit))
