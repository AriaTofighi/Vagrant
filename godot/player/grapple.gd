extends RefCounted

const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
var swing_points: Array[Vector3] = []
var active := false
var taut := false
var boost_power := 0.0 # Output of the last constraint step for the suit.
# Preview scans must never move the live constraint.
var candidate := Vector3.ZERO
var has_candidate := false
var _anchor := Vector3.ZERO
var point: Vector3:
	get:
		return _anchor if active else candidate
var found: bool:
	get:
		return active or has_candidate
var length := 0.0
var speed_before := 0.0
var speed_after := 0.0
var _armed := true
var _scan_timer := 0.0
var _socket := false
var _candidate_socket := false
var _grace := 0.0
var _ignore_time := 0.0
var _previous := Vector3.ZERO
var _previous_radius := 0.0
var _drive := Vector3.ZERO
var _load := 0.0
var _catch_slack := 0.0
var launch_gain := 0.0
var launch_ready := true

# Local checkpoint for the constraint and its acquisition hysteresis.
# Course sockets are immutable geometry. Cable meshes belong to Wanderer.
class State:
	var velocity: Vector3
	var active: bool
	var taut: bool
	var anchor: Vector3
	var candidate: Vector3
	var candidate_socket: bool
	var length: float
	var found: bool
	var armed: bool
	var socket: bool
	var scan_timer: float
	var grace: float
	var ignore_time: float
	var previous: Vector3
	var previous_radius: float
	var drive: Vector3
	var load_time: float
	var catch_slack: float
	var launch_gain: float
	var launch_ready: bool

func capture(body: CharacterBody3D) -> State:
	var state := State.new()
	state.velocity = body.velocity
	state.active = active
	state.taut = taut
	state.anchor = _anchor
	state.candidate = candidate
	state.candidate_socket = _candidate_socket
	state.length = length
	state.found = has_candidate
	state.armed = _armed
	state.socket = _socket
	state.scan_timer = _scan_timer
	state.grace = _grace
	state.ignore_time = _ignore_time
	state.previous = _previous
	state.previous_radius = _previous_radius
	state.drive = _drive
	state.load_time = _load
	state.catch_slack = _catch_slack
	state.launch_gain = launch_gain
	state.launch_ready = launch_ready
	return state

func restore(body: CharacterBody3D, state: State) -> void:
	boost_power = 0.0
	body.velocity = state.velocity
	active = state.active
	taut = state.taut
	_anchor = state.anchor
	candidate = state.candidate
	_candidate_socket = state.candidate_socket
	length = state.length
	has_candidate = state.found
	_armed = state.armed
	_socket = state.socket
	_scan_timer = state.scan_timer
	_grace = state.grace
	_ignore_time = state.ignore_time
	_previous = state.previous
	_previous_radius = state.previous_radius
	_drive = state.drive
	_load = state.load_time
	_catch_slack = state.catch_slack
	launch_gain = state.launch_gain
	launch_ready = state.launch_ready

func reset() -> void:
	boost_power = 0.0
	launch_ready = true
	active = false
	taut = false
	has_candidate = false
	_candidate_socket = false
	_grace = 0.0
	_ignore_time = 0.0
	_drive = Vector3.ZERO
	_load = 0.0
	_catch_slack = 0.0
	launch_gain = 0.0
	_armed = true
	_scan_timer = 0.0
	length = 0.0
	speed_before = 0.0
	speed_after = 0.0
	_socket = false

func visible_from(space: PhysicsDirectSpaceState3D, origin: Vector3, end: Vector3) -> bool:
	# Ignore contact at the hook tip, never the whole supporting structure.
	var delta := end - origin
	if delta.length() < 0.3:
		return true
	return Kit.ray(space, origin, end - delta.normalized() * 0.24, 1).is_empty()

func excluded(anchor: Vector3) -> bool:
	# Keep the nearby segments of the same arch out of the chain preview.
	if active and anchor.distance_to(_anchor) < (8.0 if _socket else 3.0):
		return true
	return _ignore_time > 0.0 and anchor.distance_to(_previous) < _previous_radius

func arch_candidate(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		reach: float, lead: Vector3) -> bool:
	var best := INF
	var world_to_view := view.inverse()
	var chosen := Vector3.ZERO
	for socket in swing_points:
		var delta := socket - origin
		if delta.y < 1.0 or delta.length() > reach or excluded(socket):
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
		if _candidate_socket and candidate == socket:
			score -= 0.045
		if score < best and visible_from(space, origin, socket) and visible_from(space, view.origin, socket):
			best = score
			chosen = socket
	if best == INF:
		return false
	candidate = chosen
	_candidate_socket = true
	return true

func acquire(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		velocity: Vector3, tune: Setup) -> void:
	var reach := tune.swing_reach if tune.freestyle else tune.reach
	var lead := velocity.normalized() * smoothstep(12.0, 42.0, velocity.length()) if tune.freestyle else Vector3.ZERO
	if arch_candidate(space, view, origin, reach, lead):
		has_candidate = true
		_grace = tune.aim_grace if tune.freestyle else 0.0
		return
	var forward := -view.basis.z
	var cone := deg_to_rad(tune.cone + 5.0 * lead.length())
	var best := cone + 0.001
	var distance := origin.distance_to(candidate)
	if has_candidate and distance >= 2.0 and distance <= reach and not excluded(candidate):
		var error := forward.angle_to(view.origin.direction_to(candidate))
		var close := error < cone * 1.25
		# Grace can forgive aim drift, never lost sight or insufficient reach.
		var within_grace := _grace > 0.0 and error < cone * 2.5
		if _candidate_socket and _grace > 0.0:
			var local := view.inverse() * candidate
			within_grace = within_grace or (local.y > 0.0 and absf(atan2(local.x, -local.z)) < deg_to_rad(25.0))
		has_candidate = (close or within_grace) and visible_from(space, origin, candidate) and visible_from(space, view.origin, candidate)
		if has_candidate and close:
			best = error - cone * 0.26
			_grace = tune.aim_grace if tune.freestyle else 0.0
	else:
		has_candidate = false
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
			var arch: bool = hit.collider.is_in_group("swing_arch")
			if arch and origin.y < anchor.y:
				anchor = hit.collider.get_meta("socket")
				if not visible_from(space, view.origin, anchor):
					continue
			else:
				anchor += hit.normal * 0.06
				arch = false
			var delta := anchor - origin
			if delta.length() > reach or delta.length() < 2.0 or excluded(anchor):
				continue
			var score := angle - cone * 0.4 * lead.dot(delta.normalized())
			if score >= best or not visible_from(space, origin, anchor):
				continue
			candidate = anchor
			_candidate_socket = arch
			has_candidate = true
			_grace = tune.aim_grace if tune.freestyle else 0.0
			if ring == 0 or lead.is_zero_approx():
				return
			best = score

func update(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float,
		can_catch: bool) -> void:
	_grace = maxf(0.0, _grace - dt)
	_ignore_time = maxf(0.0, _ignore_time - dt)
	_scan_timer -= dt
	# A release and a new press can both occur between physics ticks.
	if not cmd.hook or cmd.hook_pressed:
		_armed = true
		if active:
			detach(body, tune, true)
	# Only a new anchor needs clear sight. The attached cable can cross geometry.
	if active and not tune.freestyle:
		return
	# Keep preview and rearming live while a mantle finishes carrying the player over.
	var latch := can_catch and not active and cmd.hook and _armed
	if _scan_timer <= 0 or latch:
		acquire(body.get_world_3d().direct_space_state, cmd.view, origin, body.velocity, tune)
		_scan_timer = 1.0 / 40.0
	if latch and has_candidate:
		_armed = false
		active = true
		_anchor = candidate
		_socket = _candidate_socket
		length = origin.distance_to(point)
		_drive = Vector3.ZERO
		if tune.freestyle:
			has_candidate = false
			_candidate_socket = false
			_scan_timer = 0.0
			pull_on_catch(body, origin, tune, dt)

func pull_on_catch(body: CharacterBody3D, origin: Vector3, tune: Setup, dt: float) -> void:
	if not launch_ready:
		if not body.is_on_floor():
			# Allow the first step without adding metres of slack at high speed.
			var outward_speed := body.velocity.dot(point.direction_to(origin))
			_catch_slack = minf(tune.swing_reach - length, 0.15 + maxf(0.0, outward_speed) * dt)
			length += _catch_slack
		return
	if tune.initial_pull <= 0.0:
		return
	launch_ready = false
	var toward := origin.direction_to(point)
	# Redirect existing speed once. Chaining catches cannot stack full impulses.
	var reach_factor := smoothstep(tune.swing_minimum, 12.0, length)
	var speed := maxf(body.velocity.length(), tune.initial_pull * lerpf(0.35, 1.0, reach_factor))
	# Keep some lateral drift for a swing past the anchor. A falling player
	# must still launch upward when the hook catches above them.
	var drift := body.velocity.slide(toward) * 0.4
	if drift.y * toward.y < 0.0:
		drift.y = 0.0
	var launch := toward * speed + drift
	if body.is_on_floor() and point.y > origin.y + 1.0:
		launch.y = maxf(launch.y, minf(9.0, speed * 0.3))
	body.velocity = launch.normalized() * speed

func detach(body: CharacterBody3D, tune: Setup, manual := false) -> void:
	boost_power = 0.0
	speed_before = body.velocity.length()
	if tune.freestyle:
		_ignore_time = 0.18
		_previous = _anchor
		_previous_radius = 8.0 if _socket else 3.0
		if manual and taut and not body.is_on_floor():
			body.velocity *= 1.0 + launch_gain
	_scan_timer = 0.0
	_load = 0.0
	_catch_slack = 0.0
	launch_gain = 0.0
	active = false
	taut = false
	length = 0.0
	speed_after = body.velocity.length()

# Turn in the plane perpendicular to the cable. Travel follows the actual
# tangent so gravity can turn the swing back at the top of the arc.
func swing(tangent: Vector3, outward: Vector3, radial: float, cmd: Command,
		tune: Setup, dt: float) -> Vector3:
	var speed := tangent.length()
	var heading := tangent.normalized()
	if speed < 0.25 and cmd.move.y < 0.0:
		heading = _drive.slide(outward).normalized()
	if heading.is_zero_approx():
		heading = Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw).slide(outward).normalized()
		if heading.is_zero_approx():
			heading = cmd.view.basis.x.slide(outward).normalized()
	# Redirect only the outward component lost on the first tight frame.
	# Combine perpendicular speeds by energy, never by adding their magnitudes.
	if not taut and radial > 0.0:
		var catch_speed := radial * tune.catch_fraction
		speed = sqrt(speed * speed + catch_speed * catch_speed)
	var power := 1.0 - smoothstep(32.0, tune.swing_drag_threshold, speed)
	if cmd.move.y > 0.0:
		# Ease off near rest so the brake cannot reverse the swing or hold it aloft.
		var brake := minf(tune.swing_brake, speed * 6.0)
		speed = move_toward(speed, 0.0, cmd.move.y * brake * dt)
	elif cmd.move.y < 0.0:
		var bottom := smoothstep(0.0, 0.96, -outward.y)
		speed += -cmd.move.y * tune.swing_acceleration * power * lerpf(0.35, 1.0, bottom) * dt
	var turn := cmd.move.x * tune.swing_turn_rate * dt
	_drive = heading.rotated(outward, turn)
	return _drive * speed

func constrain(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float) -> void:
	boost_power = 0.0
	if not active:
		return
	var offset := origin - point
	var dist := offset.length()
	if dist < 0.001:
		return
	var outward := offset / dist
	var radial_speed := body.velocity.dot(outward)
	var tangent := body.velocity - outward * radial_speed
	var minimum := tune.swing_minimum if tune.freestyle else tune.minimum_length
	# Take up slack on approach without pulling the player toward the anchor.
	if _socket or (tune.freestyle and (not body.is_on_floor() or outward.y <= 0.0)):
		length = minf(length, maxf(minimum, dist + _catch_slack))
	var airborne := tune.freestyle and not body.is_on_floor()
	var catching := (offset + body.velocity * dt).length() >= length
	if airborne and catching:
		var lost_speed := minf(radial_speed, (dist + radial_speed * dt - length) / dt)
		tangent = swing(tangent, outward, lost_speed, cmd, tune, dt)
	# Boost along the swing without shortening the rope or spending the dash.
	# While slack, accelerate along travel so a catch does not steer the player.
	if cmd.sprint and cmd.move.y <= 0.0 and not body.is_on_floor() and tune.boost_acceleration > 0.0:
		var travel := tangent if catching else body.velocity
		var power := 1.0 - smoothstep(42.0, tune.swing_drag_threshold, travel.length())
		var forward := Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw)
		var direction := travel.normalized() if travel.length() > 0.25 else forward.slide(outward).normalized()
		var boost := direction * tune.boost_acceleration * power * dt
		boost_power = power if not boost.is_zero_approx() else 0.0
		tangent += boost.slide(outward)
		if not catching:
			radial_speed += boost.dot(outward)
	# If contact prevented shortening, never build up stored correction.
	var radius := maxf(length, dist)
	var allowed := sqrt(maxf(0.0, radius * radius - tangent.length_squared() * dt * dt))
	var limit := (allowed - dist) / dt
	taut = radial_speed >= limit - 0.001
	if taut:
		_catch_slack = 0.0
	body.velocity = tangent + outward * minf(radial_speed, limit)
	# Build release speed while the rope is under load.
	launch_gain = 0.0
	if airborne and taut:
		_load = minf(0.22, _load + dt)
		var timing := smoothstep(0.25, 0.90, -outward.y)
		var momentum := smoothstep(5.0, 22.0, tangent.length())
		var ceiling := 1.0 - smoothstep(42.0, tune.swing_drag_threshold, body.velocity.length())
		launch_gain = tune.release_bonus * smoothstep(0.06, 0.22, _load) * momentum * ceiling
		launch_gain *= lerpf(0.25, 1.0, timing)
	else:
		_load = 0.0

func correct(body: CharacterBody3D, origin: Vector3) -> void:
	if not active:
		return
	var offset := point - origin
	var excess := offset.length() - length
	if excess > 0.002:
		body.move_and_collide(offset.normalized() * minf(excess, 0.12))
