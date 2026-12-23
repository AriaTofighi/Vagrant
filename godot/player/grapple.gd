extends RefCounted

const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
const FLOOR_AIM := 0.342 # Sine of 20 degrees below horizontal.
const FAST_CATCH := 24.0
const SELECTION_HOLD := 0.10
const ARCH_AIM_PRIORITY := deg_to_rad(18.0)
const DIRECT_WALL_REACH := 30.0
const USED_ARCH_PENALTY := 0.20
const FULL_RELEASE_ANGLE := deg_to_rad(40.0)
# An enemy only counts as the target when the player is plainly aiming at it.
const PREY_REACH := 0.62 # Share of the grapple's reach.
const PREY_CONE := deg_to_rad(5.0)
const PREY_REST := 2.5
const REEL_PUSH := 520.0
enum Phase { ARMED, FLYING, SLACK, TAUT, DISARMED, REEL }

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
# Sockets that do something when caught. A close call goes to one of these.
var gold: Array[int] = []
const GOLD_PULL := 0.09
var phase := Phase.ARMED
var active: bool:
	get: return phase == Phase.SLACK or phase == Phase.TAUT or reeling
# Being hauled into an enemy, which ends in a strike.
var reeling: bool:
	get: return phase == Phase.REEL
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
var timed_release := false
var snapped_taut := false
var preview_acquired := false
# The enemy hit at the end of a reel, for one step.
var struck: Node3D
# Enemies the hook may catch. The game shares its own list here.
var prey: Array = []
var quarry: Node3D
var marked: Node3D
# One strike at a time. Catching a machine spends it, and a gun kill, a kick off
# a machine or a gold ring brings it back.
var strike_ready := true
# The machine the hook would catch if a strike were ready.
var barred: Node3D
var _reel_left := 0.0
var _spent: Node3D
var _rest := 0.0
# The socket it is holding, or 0 for anything else.
var arch: int:
	get: return _anchor.arch if active and _anchor else 0
var tip: Vector3:
	get: return _tip if flying else point
var normal: Vector3:
	get: return _anchor.normal if active and _anchor else Vector3.ZERO
var has_candidate: bool:
	get: return _next != null or is_instance_valid(marked)
var candidate: Vector3:
	get: return middle(marked) if is_instance_valid(marked) else (_next.at if _next else Vector3.ZERO)
var point: Vector3:
	get:
		if not deployed:
			return candidate
		return _anchor.at if _anchor else _tip
var found: bool:
	get: return deployed or has_candidate
var candidate_fresh: bool:
	get: return is_instance_valid(marked) or (_next != null and not used(_next))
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
var release_quality := 0.0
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
	var release_quality: float
	var release_strength: float
	var quarry: Node3D
	var marked: Node3D
	var reel_left: float
	var spent: Node3D
	var rest: float
	var strike_ready: bool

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
	state.release_quality = release_quality
	state.release_strength = release_strength
	state.quarry = quarry
	state.marked = marked
	state.reel_left = _reel_left
	state.spent = _spent
	state.rest = _rest
	state.strike_ready = strike_ready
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
	release_quality = state.release_quality
	release_strength = state.release_strength
	quarry = state.quarry if is_instance_valid(state.quarry) else null
	marked = state.marked if is_instance_valid(state.marked) else null
	_reel_left = state.reel_left
	_spent = state.spent if is_instance_valid(state.spent) else null
	_rest = state.rest
	strike_ready = state.strike_ready
	barred = null
	if not quarry and not _anchor and deployed:
		phase = Phase.DISARMED

func clear_events() -> void:
	launched = false
	missed = false
	attached = false
	released = false
	timed_release = false
	snapped_taut = false
	preview_acquired = false
	struck = null

func reset() -> void:
	clear_events()
	phase = Phase.ARMED
	_anchor = null
	_tip = Vector3.ZERO
	_flight_speed = 0.0
	_next = null
	quarry = null
	marked = null
	strike_ready = true
	barred = null
	_spent = null
	_rest = 0.0
	_reel_left = 0.0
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

func move_mount(before: Vector3, after: Vector3) -> void:
	# A change in posture must preserve slack on an attached cable.
	if active and not reeling:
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
	release_quality = 0.0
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
	if active and _anchor and _anchor.matches(at, arch, face):
		return true
	return _ignore_time > 0.0 and _previous != null and _previous.matches(at, arch, face)

func select_anchor(anchor: Anchor) -> void:
	if not _next or not _next.matches(anchor.at, anchor.arch, anchor.normal):
		_hold = SELECTION_HOLD
	_next = anchor

func aimed_at_gold() -> bool:
	return _next != null and gold.has(_next.arch)

static func middle(enemy: Node3D) -> Vector3:
	return enemy.position + (Vector3.ZERO if enemy.flying else Vector3.UP * enemy.marker_height * 0.42)

func catchable(enemy: Variant) -> bool:
	return is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.hp > 0 and enemy.arriving <= 0.0

# Bring the strike back. True if it was spent.
func ready_strike() -> bool:
	var spent := not strike_ready
	strike_ready = true
	return spent

# The enemy closest to the crosshair, if one is clearly being aimed at.
func prey_candidate(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3, tune: Setup) -> Node3D:
	if tune.reel_speed <= 0.0:
		return null
	var best := INF
	var chosen: Node3D
	for enemy: Node3D in prey:
		if not catchable(enemy) or (enemy == _spent and _rest > 0.0):
			continue
		var at := middle(enemy)
		var distance := origin.distance_to(at)
		if distance > tune.swing_reach * PREY_REACH or distance < 5.0:
			continue
		# A large or close machine fills more of the view, so allow for its size.
		var error := (-view.basis.z).angle_to(at - view.origin) - atan(enemy.marker_height * 0.4 / distance)
		if enemy == marked or enemy == barred:
			error -= deg_to_rad(1.5)
		if error < minf(best, PREY_CONE) and visible_from(space, origin, at) and visible_from(space, view.origin, at):
			best = error
			chosen = enemy
	return chosen

func arch_candidate(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		reach: float, lead: Vector3) -> Anchor:
	var best := INF
	var world_to_view := view.inverse()
	var chosen: Anchor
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
		var anchor := Anchor.new(socket, swing_points[socket])
		if gold.has(anchor.arch):
			score -= GOLD_PULL
		if used(anchor):
			score += USED_ARCH_PENALTY
		if _next and _next.arch == swing_points[socket]:
			# A deliberate turn can still select another arch immediately.
			score -= 0.09 * _hold / SELECTION_HOLD
			if _next.at == socket:
				score -= 0.045
		if score < best and visible_from(space, origin, socket) and visible_from(space, view.origin, socket):
			best = score
			chosen = anchor
	return chosen

func ray_anchor(space: PhysicsDirectSpaceState3D, eye: Vector3, origin: Vector3,
		direction: Vector3, reach: float, center: bool) -> Anchor:
	var hit := Kit.ray(space, eye, eye + direction * (reach + 10.0), 1)
	if hit.is_empty():
		return null
	var at: Vector3 = hit.position
	var face: Vector3 = hit.normal
	# A ray starting inside a collider has no surface to attach to.
	if face.is_zero_approx():
		return null
	if face.y >= 0.7071 and at.y <= origin.y and (not center or direction.y > -FLOOR_AIM):
		return null
	var group: int = hit.collider.get_meta("arch_id", 0)
	if group != 0 and origin.y < at.y:
		face = Vector3.ZERO
		at = hit.collider.get_meta("socket")
		if not visible_from(space, eye, at):
			return null
	else:
		at += face * 0.06
	var distance := origin.distance_to(at)
	if distance > reach or distance < 2.0 or excluded(at, group, face) or not visible_from(space, origin, at):
		return null
	return Anchor.new(at, group, face)

func acquire(space: PhysicsDirectSpaceState3D, view: Transform3D, origin: Vector3,
		velocity: Vector3, tune: Setup) -> void:
	var reach := tune.swing_reach
	var grace := tune.aim_grace
	var lead := velocity.normalized() * smoothstep(12.0, 42.0, velocity.length())
	var forward := -view.basis.z
	var chosen := arch_candidate(space, view, origin, reach, lead)
	if chosen:
		# Keep overhead assistance when looking through open space. A close
		# vertical face under the crosshair beats an off-axis socket.
		if forward.angle_to(view.origin.direction_to(chosen.at)) > ARCH_AIM_PRIORITY:
			var direct := ray_anchor(space, view.origin, origin, forward, minf(reach, DIRECT_WALL_REACH), true)
			if direct and direct.arch == 0 and absf(direct.normal.y) < 0.7071:
				chosen = direct
		select_anchor(chosen)
		_grace = grace
		return
	var cone := deg_to_rad(tune.cone + 5.0 * lead.length())
	var best := cone + 0.001
	var distance := origin.distance_to(_next.at) if _next else 0.0
	# Revalidate walkable surfaces with a fresh center ray, even during aim grace.
	if _next and _next.normal.y < 0.7071 and distance >= 2.0 and distance <= reach \
			and not excluded(_next.at, _next.arch, _next.normal):
		var error := forward.angle_to(view.origin.direction_to(_next.at))
		var close := error < cone * 1.25
		# Grace can forgive aim drift, never lost sight or insufficient reach.
		var within_grace := _grace > 0.0 and error < cone * 2.5
		if _next.arch != 0 and _grace > 0.0:
			var local := view.inverse() * _next.at
			within_grace = within_grace or (local.y > 0.0 and absf(atan2(local.x, -local.z)) < deg_to_rad(25.0))
		if not (close or within_grace) or not visible_from(space, origin, _next.at) \
				or not visible_from(space, view.origin, _next.at):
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
			var anchor := ray_anchor(space, view.origin, origin, direction, reach, ring == 0)
			if not anchor:
				continue
			var score := angle - cone * 0.4 * lead.dot(origin.direction_to(anchor.at))
			if score >= best:
				continue
			select_anchor(anchor)
			_grace = grace
			if ring == 0 or lead.is_zero_approx():
				return
			best = score

func update(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float,
		can_catch: bool) -> void:
	clear_events()
	# A mantle or a free air dash cancels the shot before a manual release.
	if not can_catch and deployed:
		detach(body)
	_grace = maxf(0.0, _grace - dt)
	_hold = maxf(0.0, _hold - dt)
	_ignore_time = maxf(0.0, _ignore_time - dt)
	_scan_timer -= dt
	_rest = maxf(0.0, _rest - dt)
	if not catchable(marked):
		marked = null
	if not catchable(barred):
		barred = null
	# A release and a new press can both occur between physics ticks.
	if phase != Phase.ARMED and (not cmd.hook or cmd.hook_pressed):
		detach(body, true)
	if flying:
		advance_flight(body, origin, tune, dt)
		return
	var latch := can_catch and phase == Phase.ARMED and cmd.hook
	if _scan_timer <= 0 or latch:
		var had_candidate := has_candidate
		var space := body.get_world_3d().direct_space_state
		acquire(space, cmd.view, origin, body.velocity, tune)
		var aimed_at := prey_candidate(space, cmd.view, origin, tune) if not prey.is_empty() else null
		marked = aimed_at if strike_ready else null
		barred = null if strike_ready else aimed_at
		_scan_timer = 1.0 / 40.0
		preview_acquired = not had_candidate and candidate_fresh
	if not latch or not has_candidate or tune.hook_speed <= 0.0:
		return
	var from := candidate
	quarry = marked
	_anchor = null if quarry else _next
	marked = null
	_next = null
	phase = Phase.FLYING
	launched = true
	preview_acquired = false
	_tip = origin
	_flight_speed = minf(tune.hook_speed, origin.distance_to(from) / maxf(tune.minimum_flight, 0.001))
	advance_flight(body, origin, tune, dt)

func advance_flight(body: CharacterBody3D, origin: Vector3, tune: Setup, dt: float) -> void:
	# The shot follows the world-space line chosen at launch. Turning the camera
	# cannot redirect it. Only a successful impact starts the pull and history.
	if not _anchor:
		if not catchable(quarry):
			_miss()
			return
		var at := middle(quarry)
		_tip = _tip.move_toward(at, _flight_speed * dt)
		if _tip.is_equal_approx(at):
			phase = Phase.REEL
			strike_ready = false
			attached = true
			_scan_timer = 0.0
			length = origin.distance_to(at)
			_reel_left = length / tune.reel_speed + 0.4
		return
	_tip = _tip.move_toward(point, _flight_speed * dt)
	if not _tip.is_equal_approx(point):
		return
	var distance := origin.distance_to(point)
	if distance < 2.0 or distance > tune.swing_reach or not visible_from(body.get_world_3d().direct_space_state, origin, point):
		_miss()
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

func _miss() -> void:
	_anchor = null
	quarry = null
	phase = Phase.DISARMED
	missed = true

# Haul the player straight into the enemy. Letting go early keeps the speed, and
# arriving strikes it and throws the player up and over.
func reel(body: CharacterBody3D, origin: Vector3, tune: Setup, dt: float) -> Vector3:
	_reel_left -= dt
	if not catchable(quarry) or _reel_left <= 0.0:
		# Someone else finished it first, so the strike was never used.
		if not catchable(quarry):
			strike_ready = true
		detach(body)
		return body.velocity
	_tip = middle(quarry)
	var offset := _tip - origin
	length = offset.length()
	var heading := offset / maxf(length, 0.001)
	if length <= quarry.marker_height * 0.3 + 2.4 + tune.reel_speed * dt:
		struck = quarry
		_spent = quarry
		_rest = PREY_REST
		var away := heading.slide(Vector3.UP)
		body.velocity = away * tune.reel_exit + Vector3.UP * tune.reel_lift
		detach(body)
		return body.velocity
	body.velocity = body.velocity.move_toward(heading * tune.reel_speed, REEL_PUSH * dt)
	return body.velocity

func pull_on_catch(body: CharacterBody3D, origin: Vector3, tune: Setup) -> void:
	var inward := origin.direction_to(point)
	var across := body.velocity.slide(inward).length()
	var reach := smoothstep(tune.swing_minimum, 12.0, length)
	var strength := 1.0 if launch_ready else tune.chain_pull_fraction
	launch_ready = false
	# At high speed the existing pass supplies the swing. Never rescale velocity
	# across the cable, even when it points downwards.
	pull_target = tune.initial_pull * strength * reach * (1.0 - smoothstep(tune.pull_fade_start, tune.pull_fade_end, across))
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
		_previous = _anchor if _anchor else _previous
		if manual and fresh_catch and taut and not body.is_on_floor():
			# Save the timing result before clear_pull resets the live gauges.
			timed_release = release_quality >= 0.90
			body.velocity *= 1.0 + launch_gain
		speed_after = body.velocity.length()
		_scan_timer = 0.0
		clear_pull()
		length = 0.0
	_anchor = null
	quarry = null
	phase = Phase.ARMED if manual else Phase.DISARMED

# A tight turn around a vertical face can load the cable as much as a pass
# under an arch. Count only motion around the anchor's vertical axis. The
# unnormalized cross product fades the assist as the cable goes vertical.
func wall_swing_factor(velocity: Vector3, outward: Vector3) -> float:
	if _anchor.arch != 0 or absf(_anchor.normal.y) >= 0.7071:
		return 0.0
	var around := velocity.dot(Vector3.UP.cross(outward))
	var acceleration := around * around / maxf(length, 4.0)
	return smoothstep(12.0, 48.0, acceleration)

func release_timing(velocity: Vector3, outward: Vector3) -> float:
	# Equal cable angles on the descent and ascent have opposite pitch.
	# Reach full timing at the bottom and keep it for the first 40° up.
	var pitch := velocity.slide(outward).normalized().y
	var rising := smoothstep(-0.5, 0.0, pitch)
	var arc := smoothstep(0.25, cos(FULL_RELEASE_ANGLE), -outward.y)
	return maxf(arc * rising, wall_swing_factor(velocity, outward))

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
	# At first contact the cable removes all outward motion at once.
	if radial > 0.0:
		var catch_speed := radial * tune.catch_fraction
		speed = sqrt(speed * speed + catch_speed * catch_speed)
	var effort := heading.dot(steering)
	if effort < 0.0:
		speed = move_toward(speed, 0.0, -effort * tune.swing_brake * dt)
	elif effort > 0.0 and tune.swing_acceleration > 0.0:
		var bottom := smoothstep(0.0, 0.96, -outward.y)
		var support := maxf(bottom, wall_swing_factor(heading * speed, outward))
		var power := 1.0 - smoothstep(32.0, tune.swing_drag_threshold, speed)
		var acceleration := tune.swing_acceleration * effort * power * lerpf(0.35, 1.0, support)
		speed += acceleration * dt
		boost_power = clampf(acceleration / tune.swing_acceleration, 0.0, 1.0)
	var turn := outward.dot(heading.cross(steering)) * tune.swing_turn_rate * dt
	_drive = heading.rotated(outward, turn)
	return _drive * speed

# Solve |offset + velocity * t| = radius for the outward crossing. A grazing
# pass can start with inward motion and cross on the other side of the arc.
func contact_time(dist: float, radius: float, radial: float, speed_squared: float, dt: float) -> float:
	var along := dist * radial
	var gap := radius * radius - dist * dist
	var root := sqrt(along * along + speed_squared * gap)
	if along > 0.0:
		return minf(dt, gap / (along + root))
	return minf(dt, (root - along) / speed_squared) if speed_squared > 0.0 else 0.0

# Set body.velocity for move_and_slide and return the velocity to keep if
# the sweep is clear. They differ only on the step that catches the cable.
func constrain(body: CharacterBody3D, origin: Vector3, cmd: Command, tune: Setup, dt: float) -> Vector3:
	boost_power = 0.0
	launch_gain = 0.0
	release_quality = 0.0
	release_strength = 0.0
	if not active:
		return body.velocity
	if reeling:
		return reel(body, origin, tune, dt)
	var offset := origin - point
	var dist := offset.length()
	if dist < 0.001:
		phase = Phase.SLACK
		_load = 0.0
		return body.velocity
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
	# If contact prevented shortening, never build up stored correction.
	var radius := maxf(length, dist)
	var end_squared := (offset + body.velocity * dt).length_squared()
	var catching := end_squared >= length * length
	var exit_velocity: Vector3
	var under_load: bool
	var loaded_time := dt
	if airborne and fresh_catch and not taut and end_squared >= radius * radius:
		var flight := contact_time(dist, radius, radial_speed, body.velocity.length_squared(), dt)
		loaded_time = dt - flight
		var free_move := body.velocity * flight
		outward = (offset + free_move).normalized()
		radial_speed = body.velocity.dot(outward)
		tangent = swing(body.velocity.slide(outward), outward, radial_speed, cmd, tune, loaded_time)
		# Sweep the chord, then leave the arc along its tangent. This keeps
		# the transfer independent of the fraction of the tick left to move.
		var angle := tangent.length() * loaded_time / radius
		var heading := tangent.normalized()
		var sine := sin(angle)
		var cosine := cos(angle)
		var arc_move := radius * (outward * (cosine - 1.0) + heading * sine)
		body.velocity = (free_move + arc_move) / dt
		exit_velocity = tangent * cosine - outward * (tangent.length() * sine)
		outward = outward * cosine + heading * sine
		under_load = true
	else:
		if airborne and catching:
			tangent = swing(tangent, outward, 0.0, cmd, tune, dt)
		var allowed := sqrt(maxf(0.0, radius * radius - tangent.length_squared() * dt * dt))
		var limit := (allowed - dist) / dt
		under_load = catching and radial_speed >= limit - 0.001
		body.velocity = tangent + outward * minf(radial_speed, limit)
		exit_velocity = body.velocity
	snapped_taut = under_load and not taut
	phase = Phase.TAUT if under_load else Phase.SLACK
	if not (airborne and taut and fresh_catch):
		_load = 0.0
		return exit_velocity
	_load = minf(0.22, _load + loaded_time)
	var timing := release_timing(exit_velocity, outward)
	var momentum := smoothstep(5.0, 22.0, tangent.length())
	var loaded := smoothstep(0.06, 0.22, _load) * momentum
	# The cue rewards timing. The gold bars show the speed still available.
	release_quality = loaded * timing
	var ceiling := 1.0 - smoothstep(42.0, tune.swing_drag_threshold, exit_velocity.length())
	release_strength = loaded * ceiling * lerpf(0.45, 1.0, timing)
	launch_gain = tune.release_bonus * release_strength
	return exit_velocity

func correct(body: CharacterBody3D, origin: Vector3) -> void:
	if not active or reeling:
		return
	var offset := point - origin
	var excess := offset.length() - length
	if excess > 0.002:
		body.move_and_collide(offset.normalized() * minf(excess, 0.12))
