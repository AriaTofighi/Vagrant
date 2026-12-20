extends RefCounted

const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
const FLOOR_AIM := 0.342 # Sine of 20 degrees below horizontal.
const FAST_CATCH := 24.0
const SELECTION_HOLD := 0.10
enum Phase { ARMED, FLYING, SLACK, TAUT, DISARMED }

# A socket and a direct hit on its arch have the same identity. Flat surfaces
# use a small patch on the hit plane so adjacent walls stay distinct.
class Anchor:
	var at: Vector3
	var arch: int
	var normal: Vector3

	func _init(position: Vector3, group: int, face := Vector3.ZERO) -> void:
		at = position
		arch = group
		normal = face

	func matches(position: Vector3, group: int, face: Vector3) -> bool:
		if arch != 0 or group != 0:
			return arch == group
		var delta := position - at
		return normal.dot(face) > 0.98 and absf(normal.dot(delta)) < 0.15 and delta.length_squared() < 9.0

var swing_points: Dictionary[Vector3, int] = {}
var phase := Phase.ARMED
var active: bool:
	get: return phase == Phase.SLACK or phase == Phase.TAUT
var flying: bool:
	get: return phase == Phase.FLYING
var deployed: bool:
	get: return flying or active
var taut: bool:
	get: return phase == Phase.TAUT
# A release and a new launch can occur during the same physics tick.
var launched := false
var missed := false
var attached := false
var released := false
var snapped_taut := false
var preview_acquired := false
var tip: Vector3:
	get: return _tip if flying else point
var normal: Vector3:
	get: return _anchor.normal if active else Vector3.ZERO
var has_candidate: bool:
	get: return _next != null
var candidate: Vector3:
	get: return _next.at if _next else Vector3.ZERO
var point: Vector3:
	get: return _anchor.at if deployed else candidate
var found: bool:
	get: return deployed or has_candidate
var candidate_fresh: bool:
	get: return has_candidate and not used(_next)
var _anchor: Anchor
var _tip := Vector3.ZERO
var _flight_speed := 0.0
var _next: Anchor
var _previous: Anchor
var _history: Array[Anchor] = []
var _scan_timer := 0.0
var _grace := 0.0
var _hold := 0.0
var _ignore_time := 0.0
var _drive := Vector3.ZERO
var _load := 0.0
var _pull_rate := 0.0
var _hold_length := false
var _dash_pending := false
var length := 0.0
var boost_power := 0.0
var speed_before := 0.0
var speed_after := 0.0
var pull_target := 0.0
var pull_left := 0.0
var launch_gain := 0.0
var launch_ready := true
var fresh_catch := false
var release_strength := 0.0

# Local checkpoints share immutable anchor records, never the mutable history.
class State:
	var velocity: Vector3
	var phase: Phase
	var anchor: Anchor
	var tip: Vector3
	var flight_speed: float
	var next: Anchor
	var previous: Anchor
	var history: Array[Anchor]
	var scan_timer: float
	var grace: float
	var hold: float
	var ignore_time: float
	var drive: Vector3
	var load: float
	var pull_rate: float
	var hold_length: bool
	var dash_pending: bool
	var length: float
	var boost_power: float
	var speed_before: float
	var speed_after: float
	var pull_target: float
	var pull_left: float
	var launch_gain: float
	var launch_ready: bool
	var fresh_catch: bool
	var release_strength: float

func capture(body: CharacterBody3D) -> State:
	var state := State.new()
	state.velocity = body.velocity
	state.phase = phase
	state.anchor = _anchor
	state.tip = _tip
	state.flight_speed = _flight_speed
	state.next = _next
	state.previous = _previous
	state.history = _history.duplicate()
	state.scan_timer = _scan_timer
	state.grace = _grace
	state.hold = _hold
	state.ignore_time = _ignore_time
	state.drive = _drive
	state.load = _load
	state.pull_rate = _pull_rate
	state.hold_length = _hold_length
	state.dash_pending = _dash_pending
	state.length = length
	state.boost_power = boost_power
	state.speed_before = speed_before
	state.speed_after = speed_after
	state.pull_target = pull_target
	state.pull_left = pull_left
	state.launch_gain = launch_gain
	state.launch_ready = launch_ready
	state.fresh_catch = fresh_catch
	state.release_strength = release_strength
	return state

func restore(body: CharacterBody3D, state: State) -> void:
	clear_events()
	body.velocity = state.velocity
	phase = state.phase
	_anchor = state.anchor
	_tip = state.tip
	_flight_speed = state.flight_speed
	_next = state.next
	_previous = state.previous
	_history = state.history.duplicate()
	_scan_timer = state.scan_timer
	_grace = state.grace
	_hold = state.hold
	_ignore_time = state.ignore_time
	_drive = state.drive
	_load = state.load
	_pull_rate = state.pull_rate
	_hold_length = state.hold_length
	_dash_pending = state.dash_pending
	length = state.length
	boost_power = state.boost_power
	speed_before = state.speed_before
	speed_after = state.speed_after
	pull_target = state.pull_target
	pull_left = state.pull_left
	launch_gain = state.launch_gain
	launch_ready = state.launch_ready
	fresh_catch = state.fresh_catch
	release_strength = state.release_strength

func clear_events() -> void:
	launched = false
	missed = false
	attached = false
	released = false
	snapped_taut = false
	preview_acquired = false

func reset() -> void:
	clear_events()
	phase = Phase.ARMED
	_anchor = null
	_tip = Vector3.ZERO
	_flight_speed = 0.0
	_next = null
	_previous = null
	_scan_timer = 0.0
	_grace = 0.0
	_hold = 0.0
	_ignore_time = 0.0
	_drive = Vector3.ZERO
	length = 0.0
	speed_before = 0.0
	speed_after = 0.0
	land()

func land() -> void:
	_history.clear()
	launch_ready = true
	clear_pull()

func wall_jump() -> void:
	# A kick permits a partial pull and keeps the airborne anchor history.
	launch_ready = false

func move_mount(before: Vector3, after: Vector3) -> void:
	# A change in posture must preserve slack on an attached cable.
	if active:
		length = maxf(0.0, length + (point.distance_to(after) - point.distance_to(before)))

func clear_pull() -> void:
	_load = 0.0
	_pull_rate = 0.0
	_hold_length = false
	_dash_pending = false
	fresh_catch = false
	pull_left = 0.0
	pull_target = 0.0
	launch_gain = 0.0
	release_strength = 0.0
	boost_power = 0.0

func used(anchor: Anchor) -> bool:
	for prior in _history:
		if prior.matches(anchor.at, anchor.arch, anchor.normal):
			return true
	return false

func visible_from(space: PhysicsDirectSpaceState3D, origin: Vector3, end: Vector3) -> bool:
	# Ignore contact at the hook tip, never the whole supporting structure.
	var delta := end - origin
	if delta.length() < 0.3:
		return true
	return Kit.ray(space, origin, end - delta.normalized() * 0.24, 1).is_empty()

func excluded(at: Vector3, arch: int, face := Vector3.ZERO) -> bool:
	if active and _anchor.matches(at, arch, face):
		return true
	return _ignore_time > 0.0 and _previous != null and _previous.matches(at, arch, face)

func select_anchor(at: Vector3, arch: int, face := Vector3.ZERO) -> void:
	if not _next or not _next.matches(at, arch, face):
		_hold = SELECTION_HOLD
	_next = Anchor.new(at, arch, face)

func arch_candidate(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		reach: float, lead: Vector3) -> bool:
	var best := INF
	var world_to_view := view.inverse()
	var chosen := Vector3.ZERO
	for socket in swing_points:
		var delta := socket - origin
		if delta.y < 1.0 or delta.length() > reach or excluded(socket, swing_points[socket]):
			continue
		var local := world_to_view * socket
		# Look through the arch while running. Directly below it, yaw is unstable.
		var lateral := Vector2(delta.x, delta.z).length()
		var overhead := lateral <= 4.5 and view.basis.z.y < 0.3
		var horizontal := absf(atan2(local.x, -local.z))
		var elevation := atan2(local.y, -local.z)
		var wide := horizontal > deg_to_rad(14 + 6 * lead.length())
		if not overhead and (local.z >= 0.0 or wide or elevation < deg_to_rad(-12) or elevation > deg_to_rad(79)):
			continue
		if view.basis.z.y > 0.30 and elevation > deg_to_rad(18):
			continue
		var score := lateral * 0.05 if overhead else horizontal + absf(elevation) * 0.22
		score -= 0.19 * lead.dot(delta.normalized())
		if _next and _next.arch == swing_points[socket]:
			# A deliberate turn can still select another arch immediately.
			score -= 0.09 * _hold / SELECTION_HOLD
			if candidate == socket:
				score -= 0.045
		if score < best and visible_from(space, origin, socket) and visible_from(space, view.origin, socket):
			best = score
			chosen = socket
	if best == INF:
		return false
	select_anchor(chosen, swing_points[chosen])
	return true

func acquire(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		velocity: Vector3, tune: Setup) -> void:
	var reach := tune.swing_reach
	var grace := tune.aim_grace
	var lead := velocity.normalized() * smoothstep(12.0, 42.0, velocity.length())
	if arch_candidate(space, view, origin, reach, lead):
		_grace = grace
		return
	var forward := -view.basis.z
	var cone := deg_to_rad(tune.cone + 5.0 * lead.length())
	var best := cone + 0.001
	var distance := origin.distance_to(candidate)
	# Revalidate walkable surfaces with a fresh center ray, even during aim grace.
	if has_candidate and _next.normal.y < 0.7071 and distance >= 2.0 and distance <= reach \
			and not excluded(candidate, _next.arch, _next.normal):
		var error := forward.angle_to(view.origin.direction_to(candidate))
		var close := error < cone * 1.25
		# Grace can forgive aim drift, never lost sight or insufficient reach.
		var within_grace := _grace > 0.0 and error < cone * 2.5
		if _next.arch != 0 and _grace > 0.0:
			var local := view.inverse() * candidate
			within_grace = within_grace or (local.y > 0.0 and absf(atan2(local.x, -local.z)) < deg_to_rad(25.0))
		if not (close or within_grace) or not visible_from(space, origin, candidate) \
				or not visible_from(space, view.origin, candidate):
			_next = null
		elif close:
			best = error - cone * 0.26
			_grace = grace
	else:
		_next = null
	for ring in range(3):
		var angle := cone * ring * 0.5
		if angle >= best:
			break
		var samples := maxi(1, ring * 8)
		for i in range(samples):
			var offset := Vector3.UP.rotated(Vector3.BACK, TAU * i / samples) * tan(angle)
			var direction := (forward + view.basis * offset).normalized()
			var hit := Kit.ray(space, view.origin, view.origin + direction * (reach + 10.0), 1)
			if hit.is_empty():
				continue
			var anchor: Vector3 = hit.position
			var floor_hit: bool = hit.normal.y >= 0.7071
			if floor_hit and anchor.y <= origin.y and (ring != 0 or forward.y > -FLOOR_AIM):
				continue
			var group: int = hit.collider.get_meta("arch_id", 0)
			var face: Vector3 = hit.normal
			if group != 0 and origin.y < anchor.y:
				face = Vector3.ZERO
				anchor = hit.collider.get_meta("socket")
				if not visible_from(space, view.origin, anchor):
					continue
			else:
				anchor += hit.normal * 0.06
			var delta := anchor - origin
			if delta.length() > reach or delta.length() < 2.0 or excluded(anchor, group, face):
				continue
			var score := angle - cone * 0.4 * lead.dot(delta.normalized())
			if score >= best or not visible_from(space, origin, anchor):
				continue
			select_anchor(anchor, group, face)
			_grace = grace
			if ring == 0 or lead.is_zero_approx():
				return
			best = score

func update(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float,
		can_catch: bool) -> void:
	clear_events()
	# A dash interrupts the cable before processing a possible manual release.
	if not can_catch and deployed:
		detach(body)
	_grace = maxf(0.0, _grace - dt)
	_hold = maxf(0.0, _hold - dt)
	_ignore_time = maxf(0.0, _ignore_time - dt)
	_scan_timer -= dt
	# A release and a new press can both occur between physics ticks.
	if phase != Phase.ARMED and (not cmd.hook or cmd.hook_pressed):
		detach(body, true)
	if flying:
		advance_flight(body, origin, tune, dt)
		return
	var latch := can_catch and phase == Phase.ARMED and cmd.hook
	if _scan_timer <= 0 or latch:
		var had_candidate := has_candidate
		acquire(body.get_world_3d().direct_space_state, cmd.view, origin, body.velocity, tune)
		_scan_timer = 1.0 / 40.0
		preview_acquired = not had_candidate and candidate_fresh
	if not latch or not has_candidate or tune.hook_speed <= 0.0:
		return
	_anchor = _next
	_next = null
	phase = Phase.FLYING
	launched = true
	preview_acquired = false
	_tip = origin
	_flight_speed = minf(tune.hook_speed, origin.distance_to(point) / maxf(tune.minimum_flight, 0.001))
	advance_flight(body, origin, tune, dt)

func advance_flight(body: CharacterBody3D, origin: Vector3, tune: Setup, dt: float) -> void:
	# The shot follows the world-space line chosen at launch. Turning the camera
	# cannot redirect it. Only a successful impact starts the pull and history.
	_tip = _tip.move_toward(point, _flight_speed * dt)
	if not _tip.is_equal_approx(point):
		return
	var distance := origin.distance_to(point)
	if distance < 2.0 or distance > tune.swing_reach or not visible_from(body.get_world_3d().direct_space_state, origin, point):
		_anchor = null
		phase = Phase.DISARMED
		missed = true
		return
	phase = Phase.SLACK
	attached = true
	length = distance
	_drive = Vector3.ZERO
	_scan_timer = 0.0
	if not used(_anchor):
		_history.append(_anchor)
		fresh_catch = true
		_dash_pending = true
		pull_on_catch(body, origin, tune)

func pull_on_catch(body: CharacterBody3D, origin: Vector3, tune: Setup) -> void:
	var inward := origin.direction_to(point)
	var across := body.velocity.slide(inward).length()
	var reach := smoothstep(tune.swing_minimum, 12.0, length)
	var strength := 1.0 if launch_ready else tune.chain_pull_fraction
	launch_ready = false
	# At high speed the existing pass supplies the swing. Never rescale velocity
	# across the cable, even when it points downwards.
	pull_target = tune.initial_pull * strength * reach * (1.0 - smoothstep(15.0, 42.0, across))
	pull_left = tune.pull_duration
	_hold_length = not body.is_on_floor() and body.velocity.length() >= FAST_CATCH
	var deficit := maxf(0.0, pull_target - body.velocity.dot(inward))
	_pull_rate = deficit / maxf(pull_left, 0.001) if pull_target > 0.0 else 0.0

func apply_pull(body: CharacterBody3D, outward: Vector3, dt: float) -> void:
	# Limit each step to its original budget. A collision cannot bank extra pull.
	var remaining := maxf(0.0, pull_target + body.velocity.dot(outward))
	body.velocity -= outward * minf(remaining, _pull_rate * minf(dt, pull_left))
	pull_left = maxf(0.0, pull_left - dt)
	if pull_left < 0.000001:
		pull_left = 0.0

func take_dash_charge() -> bool:
	if not _dash_pending or not taut:
		return false
	_dash_pending = false
	return true

func disarm() -> void:
	if phase == Phase.ARMED:
		phase = Phase.DISARMED

func detach(body: CharacterBody3D, manual := false) -> void:
	if active:
		released = released or not attached
		# A mantle can cancel a catch before the end of this tick.
		attached = false
		snapped_taut = false
		speed_before = body.velocity.length()
		_ignore_time = 0.18
		_previous = _anchor
		if manual and fresh_catch and taut and not body.is_on_floor():
			body.velocity *= 1.0 + launch_gain
		speed_after = body.velocity.length()
		_scan_timer = 0.0
		clear_pull()
		length = 0.0
	_anchor = null
	phase = Phase.ARMED if manual else Phase.DISARMED

# Project one camera-relative input onto the swing plane. Its length carries
# the input strength, so looking along the cable cannot create full thrust.
func swing(tangent: Vector3, outward: Vector3, radial: float, cmd: Command,
		tune: Setup, dt: float) -> Vector3:
	var speed := tangent.length()
	var steering := cmd.wish().slide(outward)
	if steering.length_squared() < 0.0001:
		steering = Vector3.ZERO
	var heading := tangent.normalized()
	if speed < 0.25 and not steering.is_zero_approx():
		heading = steering.normalized()
	if heading.is_zero_approx():
		heading = _drive.slide(outward).normalized()
	if heading.is_zero_approx():
		return Vector3.ZERO
	# Convert only the part of the outward motion removed by the constraint.
	if fresh_catch and not taut and radial > 0.0:
		var catch_speed := radial * tune.catch_fraction
		speed = sqrt(speed * speed + catch_speed * catch_speed)
	var effort := heading.dot(steering)
	if effort < 0.0:
		speed = move_toward(speed, 0.0, -effort * tune.swing_brake * dt)
	elif effort > 0.0 and tune.swing_acceleration > 0.0:
		var bottom := smoothstep(0.0, 0.96, -outward.y)
		var power := 1.0 - smoothstep(32.0, tune.swing_drag_threshold, speed)
		var acceleration := tune.swing_acceleration * effort * power * lerpf(0.35, 1.0, bottom)
		speed += acceleration * dt
		boost_power = clampf(acceleration / tune.swing_acceleration, 0.0, 1.0)
	var turn := outward.dot(heading.cross(steering)) * tune.swing_turn_rate * dt
	_drive = heading.rotated(outward, turn)
	return _drive * speed

func constrain(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float) -> void:
	boost_power = 0.0
	launch_gain = 0.0
	release_strength = 0.0
	if not active:
		return
	var offset := origin - point
	var dist := offset.length()
	if dist < 0.001:
		phase = Phase.SLACK
		_load = 0.0
		return
	var outward := offset / dist
	var airborne := not body.is_on_floor()
	var hold_length := _hold_length and pull_left > 0.0
	if pull_left > 0.0:
		apply_pull(body, outward, dt)
	var radial_speed := body.velocity.dot(outward)
	var tangent := body.velocity - outward * radial_speed
	# A fast catch holds its original radius during the pull. The hard limit
	# and the post-collision correction still run on every step.
	var socket := _anchor.arch != 0 and _anchor.normal == Vector3.ZERO
	if not hold_length and (socket or airborne or outward.y <= 0.0):
		length = minf(length, maxf(tune.swing_minimum, dist))
	var catching := (offset + body.velocity * dt).length_squared() >= length * length
	if airborne and catching:
		var lost_speed := minf(radial_speed, (dist + radial_speed * dt - length) / dt)
		tangent = swing(tangent, outward, lost_speed, cmd, tune, dt)
	# If contact prevented shortening, never build up stored correction.
	var radius := maxf(length, dist)
	var allowed := sqrt(maxf(0.0, radius * radius - tangent.length_squared() * dt * dt))
	var limit := (allowed - dist) / dt
	var under_load := catching and radial_speed >= limit - 0.001
	snapped_taut = under_load and not taut
	phase = Phase.TAUT if under_load else Phase.SLACK
	body.velocity = tangent + outward * minf(radial_speed, limit)
	if not (airborne and taut and fresh_catch):
		_load = 0.0
		return
	_load = minf(0.22, _load + dt)
	var timing := smoothstep(0.25, 0.90, -outward.y)
	var momentum := smoothstep(5.0, 22.0, tangent.length())
	var ceiling := 1.0 - smoothstep(42.0, tune.swing_drag_threshold, body.velocity.length())
	release_strength = smoothstep(0.06, 0.22, _load) * momentum * ceiling * lerpf(0.25, 1.0, timing)
	launch_gain = tune.release_bonus * release_strength

func correct(body: CharacterBody3D, origin: Vector3) -> void:
	if not active:
		return
	var offset := point - origin
	var excess := offset.length() - length
	if excess > 0.002:
		body.move_and_collide(offset.normalized() * minf(excess, 0.12))
