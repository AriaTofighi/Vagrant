extends Camera3D

const Setup = preload("res://tuning/setup.gd")
const Walker = preload("res://player/walker.gd")
const PIVOT_HEIGHT := 2.2
const PASSAGE_HEIGHT := 1.02
const BURST_GAP := 0.14 # Longer than one carbine shot interval.
const RETURN_TIME := 0.28
const CARBINE_KICK := deg_to_rad(0.14)
const CARBINE_CAP := deg_to_rad(0.84)
const CARBINE_RISE_SPEED := deg_to_rad(12.0)
const SHOTGUN_KICK := deg_to_rad(1.05)
const SHAKE_ROLL := 3.2
const SHAKE_FOV := 3.0
var _duck := 0.0
var yaw := 0.0
var pitch := 0.0
var recoil := 0.0
var _pending_rise := 0.0
var _burst_shots := 0
var _since_shot := 0.0
var eye := Vector3.ZERO
var _distance := 5.0
var _probe := SphereShape3D.new()
var _pivot := Vector3.ZERO
var _shoulder := 0.0
var _shoulder_room := 1.0
var _roll := 0.0
# Impacts roll and widen the image only. The centre of the screen never moves.
var _shake := 0.0
var _shake_time := 0.0
var _shake_roll := 0.0
var _skim_time := 0.0
var _skim_side := 0.0
var _speed_blend := 0.0
var _last_velocity := Vector3.ZERO
var aim := Basis.IDENTITY

func _ready() -> void:
	near = 0.06
	far = 560.0
	keep_aspect = Camera3D.KEEP_HEIGHT
	_probe.radius = 0.22

func reset(at: Vector3) -> void:
	yaw = 0.0
	pitch = deg_to_rad(-6.5)
	recoil = 0.0
	_pending_rise = 0.0
	_burst_shots = 0
	_since_shot = 0.0
	_roll = 0.0
	_shake = 0.0
	_shake_roll = 0.0
	_skim_time = 0.0
	_skim_side = 0.0
	_speed_blend = 0.0
	_last_velocity = Vector3.ZERO
	_distance = 5.0
	_shoulder_room = 1.0
	eye = at + Vector3.UP * 1.65
	_duck = 0.0
	_pivot = at + Vector3.UP * PIVOT_HEIGHT
	place()

func look(delta: Vector2, tune: Setup) -> void:
	yaw = wrapf(yaw - deg_to_rad(delta.x * tune.sensitivity), -PI, PI)
	var change := deg_to_rad(delta.y * tune.sensitivity) * (1.0 if tune.invert else -1.0)
	if change < 0:
		var paid := minf(recoil, -change)
		recoil -= paid
		change += paid
	pitch = clampf(pitch + change, -1.37, 1.37)
	place()

# strength runs from 0 to 1. Repeated hits build up to the strongest, not past it.
func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))

func _settle_shake(tune: Setup, dt: float) -> void:
	_shake_time += dt
	_shake = maxf(0.0, _shake - dt * lerpf(2.4, 4.2, _shake))
	var wave := sin(_shake_time * 71.0) * .65 + sin(_shake_time * 43.0 + 1.3) * .35
	_shake_roll = deg_to_rad(SHAKE_ROLL) * _shake * _shake * wave * tune.shake

# Apply the kick after the shot leaves. Downward input in look() pays off the same offset.
func apply_recoil(shotgun: bool, strength := 1.0) -> void:
	if shotgun:
		_pending_rise = 0.0
		_burst_shots = 0
		recoil = minf(SHOTGUN_KICK * 2.0, recoil + SHOTGUN_KICK * strength)
		return
	if _since_shot >= BURST_GAP:
		_burst_shots = 0
	_since_shot = 0.0
	var rise := CARBINE_KICK * strength * (1.0 + 0.1 * mini(_burst_shots, 5))
	_burst_shots += 1
	# Spread the pitch change over a few physics ticks, before the next shot.
	_pending_rise = minf(CARBINE_CAP * strength - recoil, _pending_rise + rise)

func _recover_recoil(dt: float) -> void:
	if _burst_shots == 0:
		recoil = move_toward(recoil, 0, dt * 0.10)
		return
	var previous := _since_shot
	var lift := minf(_pending_rise, CARBINE_RISE_SPEED * dt)
	recoil += lift
	_pending_rise -= lift
	_since_shot += dt
	if _since_shot >= BURST_GAP + RETURN_TIME:
		recoil = 0.0
		_burst_shots = 0
	elif _since_shot > BURST_GAP:
		# Scale only the remaining offset so manual compensation stays in effect.
		var before := smoothstep(0.0, RETURN_TIME, BURST_GAP + RETURN_TIME - previous)
		var after := smoothstep(0.0, RETURN_TIME, BURST_GAP + RETURN_TIME - _since_shot)
		recoil *= after / before

func place() -> void:
	# Roll only the image. Keep the shoulder, wall probe and aim ray stable.
	aim = Basis.from_euler(Vector3(minf(pitch + recoil, 1.42), yaw, 0))
	basis = aim * Basis(Vector3.BACK, _roll + _shake_roll)
	position = _pivot + camera_arm(_shoulder, _distance)

func camera_arm(shoulder: float, distance: float) -> Vector3:
	var arm := aim * Vector3(shoulder, 0, distance)
	# Pass the camera through the gap even when looking down. Moving the
	# arm vertically leaves the lens orientation and aim direction intact.
	arm.y = lerpf(arm.y, clampf(arm.y, -.60, 0.0), smoothstep(0.0, 1.0, _duck))
	return arm

func follow(body: Walker, tune: Setup, dt: float) -> void:
	var velocity := body.velocity
	var swinging := body.hook.taut
	_recover_recoil(dt)
	_settle_shake(tune, dt)
	var turn := 0.0
	if swinging and dt > 0.0 and velocity.length_squared() > 64.0:
		var sideways := (velocity - _last_velocity).slide(velocity.normalized()).dot(aim.x)
		turn = clampf(sideways / (dt * 70.0), -1.0, 1.0) * smoothstep(8.0, 26.0, velocity.length())
	if body.skim_gain > 0.0:
		_skim_side = body.push_normal.dot(aim.x)
		_skim_time = .24
	if swinging:
		_skim_time = 0.0
	var bank_rate := 8.0
	if _skim_time > 0.0:
		turn = _skim_side * smoothstep(0.0, .18, _skim_time)
		_skim_time = maxf(0.0, _skim_time - dt)
		bank_rate = 26.0
	_last_velocity = velocity
	_roll = lerpf(_roll, -turn * deg_to_rad(tune.bank), 1.0 - exp(-dt * bank_rate))
	_speed_blend = lerpf(_speed_blend, smoothstep(13.0, 40.0, velocity.length()), 1.0 - exp(-dt * 7.0))
	update_fov(tune)
	fit_posture(body, tune, dt)

func update_fov(tune: Setup) -> void:
	var horizontal := tune.fov + tune.speed_fov * _speed_blend + SHAKE_FOV * _shake * _shake * tune.shake
	fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(horizontal) * 0.5) * 9.0 / 16.0))

# Lower the camera only for a low passage. Look ahead on entry, then wait
# for the full boom to clear the beam before lifting the camera again.
func passage_height(body: Walker, arm: Vector3, dt: float) -> float:
	if not body.low and _duck == 0.0:
		return PIVOT_HEIGHT
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _probe
	query.collision_mask = 1
	var origin := body.global_position + Vector3.UP * 1.65
	query.transform = Transform3D(Basis.IDENTITY, origin)
	var blocked := body.low and not body.can_stand()
	var lower := blocked
	if not lower and body.low:
		query.motion = body.velocity.slide(Vector3.UP) * .21
		if query.motion.length_squared() > .001 and space.cast_motion(query)[0] < 1.0:
			query.transform.origin.y = body.global_position.y + PASSAGE_HEIGHT
			lower = space.cast_motion(query)[0] >= 1.0
	if not lower and _duck > 0.0:
		query.transform.origin = origin
		query.motion = arm.slide(Vector3.UP)
		lower = space.cast_motion(query)[0] < 1.0
	_duck = move_toward(_duck, float(lower), dt * (6.5 if lower else 4.0))
	if blocked:
		_duck = 1.0
	return lerpf(PIVOT_HEIGHT, PASSAGE_HEIGHT, smoothstep(0.0, 1.0, _duck))

func fit_posture(body: Walker, tune: Setup, dt: float) -> void:
	eye = body.global_position + Vector3.UP * body.eye_height
	place()
	var arm := aim * Vector3(tune.shoulder, 0, tune.distance)
	var height := minf(PIVOT_HEIGHT, passage_height(body, arm, dt))
	_pivot = body.global_position + Vector3.UP * height
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _probe
	query.collision_mask = 1
	# Keep the shoulder sweep's starting point out of low ceilings.
	query.transform = Transform3D(Basis.IDENTITY, eye)
	query.motion = _pivot - eye
	var space := get_world_3d().direct_space_state
	_pivot = eye.lerp(_pivot, space.cast_motion(query)[0])
	query.transform = Transform3D(Basis.IDENTITY, _pivot)
	# Slide the lens inward beside a wall before shortening the whole boom.
	# Sweep the final arm as well, so a corner behind the player still blocks it.
	query.motion = aim.x * tune.shoulder
	var room := space.cast_motion(query)[0] if absf(tune.shoulder) > .001 else 1.0
	_shoulder_room = minf(room, _shoulder_room + dt * 5.0)
	var offset := tune.shoulder * _shoulder_room
	query.motion = camera_arm(offset, tune.distance)
	var clearance := tune.distance * space.cast_motion(query)[0]
	if clearance <= _distance:
		_distance = clearance
	else:
		_distance = minf(_distance + dt * 9.0, lerpf(_distance, clearance, 1.0 - exp(-dt * 10.0)))
	_shoulder = offset * _distance / tune.distance
	place()
