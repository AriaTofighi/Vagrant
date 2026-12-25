extends "res://combat/enemy.gd"

# Fast ground rusher. Sprints around cover, plants with a Coral ground
# vector, and lunges along a direction that locks for the last 45% of the
# windup so any sideways dash, slide turn, kick or swing breaks it.
enum State { CHASE, LEAP, WINDUP, LUNGE, RECOVER }

const CHASE_SPEED := 14.5
const LUNGE_SPEED := 36.0
const LUNGE_DAMAGE := 25
const LUNGE_RANGE := 16.0
const LUNGE_RISE := 3.5
const WINDUP := 0.65
const WINDUP_MIN := 0.48
const LOCK_SHARE := 0.45
const RECOVER_TIME := 0.95
const COOLDOWN := 1.45
const CROUCH := 0.80
const HIT_RADIUS := 1.75
const HIT_HEIGHT := 1.55
# Highest target an airborne lunge can reach. Only used when it hunts flyers.
const AIR_RISE := 11.0
const LEAP_UP := 14.5
const LEAP_FLAT := 15.0
const LEAP_RANGE := 18.0
const LEAP_LOW := 1.5
const LEAP_HIGH := 5.5
const LEAP_COOLDOWN := 4.0
const HOLD_DISTANCE := 2.6
const TURN_RATE := 12.0
const STRIDE_LENGTH := 3.1
const BODY_CENTER := 1.35
const BODY_SIZE := Vector3(1.15, 2.50, 0.95)
const CORE_HEIGHT := 1.85
const CORE_HALF := Vector3(0.72, 0.72, 0.40)
const CORE_OFFSET := 0.34

var state := State.CHASE
var lunge_dir := Vector3.FORWARD
var lunge_dist := 0.0
var lunge_locked := false
var airborne_lunge := false
# A larger relative can override these.
var lunge_speed := LUNGE_SPEED
var lunge_damage := LUNGE_DAMAGE
var lunge_range := LUNGE_RANGE
var lunge_reach := 19.0
var lunge_windup := WINDUP
var lunge_recovery := RECOVER_TIME
var lunge_cooldown := COOLDOWN
var air_rise := AIR_RISE
var cooldown := 0.0
var leap_cooldown := 0.0
var _windup_total := 0.0
var _air_time := 0.0
var _stride := 0.0
var _rng := RandomNumberGenerator.new()
var _players: Array[Walker] = []
var _rod: MeshInstance3D
var _upper_bone := -1
var _arm_bones: Array[int] = []
var _hip_bones: Array[int] = []
var _knee_bones: Array[int] = []
var _ankle_bones: Array[int] = []
var _lean_angle := 0.0
var _arm_angle := 0.0
var _edge_glow := -1.0

func _build() -> void:
	base_hp = 750
	marker_height = 3.4
	chase_clearance = 0.85
	_torso = Kit.hull(self, Vector3(0, BODY_CENTER, 0), BODY_SIZE)
	# The torso floats 0.1 m off the deck; a foot pad keeps the origin on it.
	Kit.hull(self, Vector3(0, 0.05, 0), Vector3(0.9, 0.1, 0.7))
	core.position = Vector3(0, CORE_HEIGHT, 0)
	# Chest and back cores both poke 6.5 cm out of the torso.
	for side: float in [-1.0, 1.0]:
		Kit.hull(core, Vector3(0, 0, side * CORE_OFFSET), CORE_HALF)
	_rig = EnemyRig.new(EnemyRig.STRIDER, shell)
	if _rig.armor:
		_flash_parts.append(_rig.armor)
	if _rig.core:
		_core_parts.append(_rig.core)
	_upper_bone = _rig.bone("Upper")
	_arm_bones = [_rig.bone("ArmL"), _rig.bone("ArmR")]
	_hip_bones = [_rig.bone("HipL"), _rig.bone("HipR")]
	_knee_bones = [_rig.bone("KneeL"), _rig.bone("KneeR")]
	_ankle_bones = [_rig.bone("AnkleL"), _rig.bone("AnkleR")]
	_rig.set_edge_energy(1.7)
	_rod = Kit.rod(self, Kit.CORAL, 2.2)
	_rod.top_level = true

var _los_clear := false
var _los_tick := -1

func _reset_state() -> void:
	_rng.seed = hash(home) ^ entity_id
	state = State.CHASE
	lunge_dir = Vector3.FORWARD
	lunge_dist = 0.0
	lunge_locked = false
	airborne_lunge = false
	cooldown = 0.8
	leap_cooldown = 0.0
	_air_time = 0.0
	_stride = 0.0
	_step_distance = 0.0
	_turn_angle = 0.0
	facing = Vector3.FORWARD
	rotation.y = 0.0
	_lean_angle = 0.0
	_arm_angle = 0.0
	_los_clear = false
	_los_tick = -1
	stance(1.0)
	_rod.hide()
	_set_edges(1.7)
	_rig.reset_pose()
	_pose(0.0, 0.0)

func _stand_down() -> void:
	state = State.CHASE
	lunge_locked = false
	cooldown = 0.8
	_lean_angle = 0.0
	_arm_angle = 0.0
	_los_tick = -1
	_rod.hide()
	stance(1.0)
	_set_edges(1.7)
	_rig.reset_pose()

func _on_defeated() -> void:
	state = State.CHASE
	_rod.hide()

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	_players = players
	super(dt, players, fx, peaceful)

func stance(height: float) -> void:
	_tall_goal = height
	if not agent:
		shell.scale.y = height
	core.position.y = CORE_HEIGHT * size * height
	_torso.position.y = BODY_CENTER * size * height
	(_torso.shape as BoxShape3D).size.y = BODY_SIZE.y * size * height

func chase_speed() -> float:
	return CHASE_SPEED * difficulty.move_scale

func think(dt: float, victim: Walker, fx: Effects) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	leap_cooldown = maxf(0.0, leap_cooldown - dt)
	var flat := (victim.position - position).slide(Vector3.UP)
	var distance := flat.length()
	var rise := victim.position.y - position.y
	var speed := 0.0
	match state:
		State.CHASE:
			speed = _chase(victim, flat, distance, rise, fx)
		State.LEAP:
			_air_time += dt
		State.WINDUP:
			timer -= dt
			if timer > _windup_total * LOCK_SHARE:
				_aim(victim)
			elif not lunge_locked:
				lunge_locked = true
				_rod_glow(3.2)
			facing = _flat(lunge_dir)
			var a := position + Vector3.UP * 0.14
			var pulse := 0.17 if lunge_locked else 0.13 + sin(timer * 32.0) * 0.045
			Kit.span(_rod, a, a + lunge_dir * lunge_dist, pulse)
			if timer <= 0:
				_release(fx)
		State.LUNGE:
			timer -= dt
			speed = lunge_speed
		State.RECOVER:
			timer -= dt
	if state != State.LEAP:
		if state == State.RECOVER:
			# Skid to a halt instead of stopping dead.
			var damp := exp(-12.0 * dt)
			velocity.x *= damp
			velocity.z *= damp
		else:
			velocity.x = facing.x * speed
			velocity.z = facing.z * speed
	velocity.y -= GRAVITY * dt
	if state == State.LUNGE and airborne_lunge:
		velocity = lunge_dir * lunge_speed
	move_scaled()
	_keep_inside()
	match state:
		State.LEAP:
			if (is_on_floor() and _air_time > 0.12) or _air_time > 2.5:
				state = State.CHASE
				_audio(fx, "stomp", -9)
		State.LUNGE:
			_check_hit()
			if timer <= 0 or is_on_wall():
				if _chain_lunge(victim, fx):
					return
				state = State.RECOVER
				timer = lunge_recovery * difficulty.recovery_scale
				threat_label = ""
				threat_urgent = false
		State.RECOVER:
			if timer <= 0:
				state = State.CHASE
				cooldown = lunge_cooldown * difficulty.cooldown_scale * _rng.randf_range(0.94, 1.06)
	_face(dt, fx)
	_animate(dt)

func _flat(direction: Vector3) -> Vector3:
	var level := direction.slide(Vector3.UP)
	return level.normalized() if level.length_squared() > 0.0001 else facing

# An elite can start another lunge here instead of recovering.
func _chain_lunge(_victim: Walker, _fx: Effects) -> bool:
	return false

func _chase(victim: Walker, flat: Vector3, distance: float, rise: float, fx: Effects) -> float:
	var cover_leap := difficulty.strider_cover_leap or (hunts_air and victim.is_on_floor())
	if is_on_floor() and cover_leap and leap_cooldown <= 0 \
			and rise >= LEAP_LOW and rise <= LEAP_HIGH and distance < LEAP_RANGE and _leap(victim, rise, fx):
		return 0.0
	if cooldown <= 0 and is_on_floor() and distance < lunge_range and _in_reach(victim, rise) \
			and _windup(victim, distance, fx):
		return 0.0
	var start := position.slide(Vector3.UP)
	var goal := inside_arena(start + flat)
	var waypoint := chase_point(start, goal)
	var direction := (waypoint - start).slide(Vector3.UP).normalized()
	if not direction.is_zero_approx():
		facing = direction
	# Hold just outside contact instead of standing inside the player.
	if waypoint == goal and distance < HOLD_DISTANCE:
		return 0.0
	return chase_speed()

# Ballistic hop onto the player's perch. Waits until the perch is reachable
# inside the flat speed cap so the jump never falls short into the wall.
func _leap(victim: Walker, rise: float, fx: Effects) -> bool:
	var up := maxf(LEAP_UP, sqrt(2.0 * GRAVITY * (rise + 0.9)))
	var flight := (up + sqrt(maxf(0.0, up * up - 2.0 * GRAVITY * rise))) / GRAVITY
	var landing := inside_arena(victim.position)
	var run := (landing - position).slide(Vector3.UP)
	var needed := run.length() / flight
	if needed > LEAP_FLAT:
		return false
	state = State.LEAP
	leap_cooldown = LEAP_COOLDOWN
	_air_time = 0.0
	if not run.is_zero_approx():
		facing = run.normalized()
	velocity = facing * needed + Vector3.UP * up
	_audio(fx, "jump", -8)
	_audio(fx, "servo", -12)
	return true

func _in_reach(victim: Walker, rise: float) -> bool:
	if absf(rise) < LUNGE_RISE:
		return true
	return hunts_air and not victim.is_on_floor() and rise > 0.0 and rise < air_rise

func _check_los(victim: Walker, force := false) -> bool:
	var frame := Engine.get_physics_frames()
	if force or _los_tick < 0 or (frame + entity_id) % 5 == 0:
		_los_clear = cover_line_clear(position + Vector3.UP * 1.6, victim.chest())
		_los_tick = frame
	return _los_clear

func _windup(victim: Walker, distance: float, fx: Effects) -> bool:
	airborne_lunge = victim.position.y - position.y >= LUNGE_RISE
	if not _check_los(victim) or not _check_los(victim, true):
		return false
	var direction := (victim.position - position).slide(Vector3.UP).normalized()
	var run := _lunge_run(direction, clampf(distance + 5.0, 8.0, lunge_reach))
	# A wall or the deck edge would stop the lunge before contact.
	if run < maxf(0.5, distance - 1.5) and not airborne_lunge:
		return false
	if director and not director.request_token(self, "STRIDER_LUNGE"):
		return false
	lunge_dir = direction
	lunge_dist = run
	_begin_windup(victim, fx, maxf(WINDUP_MIN, lunge_windup * difficulty.windup_scale))
	return true

func _begin_windup(victim: Walker, fx: Effects, length: float) -> void:
	state = State.WINDUP
	_windup_total = length
	timer = length
	lunge_locked = false
	_tagged = false
	_aim(victim)
	stance(CROUCH)
	_rod_glow(2.2)
	_set_edges(2.6)
	threat_label = "LUNGE"
	threat_urgent = true
	_audio(fx, "lock", -7, 1.18)

# Lead the player's flat velocity so straight-line strafing gets caught.
func _aim(victim: Walker) -> void:
	var offset := (victim.position - position).slide(Vector3.UP)
	if airborne_lunge:
		_aim_up(victim)
		return
	var lead := clampf(offset.length() / lunge_speed, 0.10, 0.42)
	var predicted := offset + victim.velocity.slide(Vector3.UP) * lead
	if predicted.length() < 0.05:
		return
	lunge_dir = predicted.normalized()
	lunge_dist = _lunge_run(lunge_dir, clampf(predicted.length() + 5.0, 8.0, lunge_reach))

# Lead a flyer in all three dimensions. The line drawn is the path it takes.
func _aim_up(victim: Walker) -> void:
	var offset := victim.position - position
	var lead := clampf(offset.length() / lunge_speed, 0.10, 0.50)
	var predicted := offset + victim.velocity * lead
	predicted.y = clampf(predicted.y, 1.0, air_rise + 2.0)
	lunge_dir = predicted.normalized()
	lunge_dist = clampf(predicted.length() + 3.0, 8.0, lunge_reach + 5.0)

func _release(fx: Effects) -> void:
	if director:
		director.release_token(self)
	state = State.LUNGE
	lunge_locked = false
	facing = _flat(lunge_dir)
	timer = lunge_dist / lunge_speed
	stance(1.0)
	_rod.hide()
	_set_edges(5.0)
	_audio(fx, "dash", -9, 1.15)

func _check_hit() -> void:
	if _tagged:
		return
	for candidate in _players:
		if candidate.health <= 0:
			continue
		var reach := (candidate.position - position).slide(Vector3.UP).length()
		if reach < HIT_RADIUS and absf(candidate.chest().y - (position.y + BODY_CENTER)) < HIT_HEIGHT:
			_tagged = true
			incoming.emit(candidate, scaled_damage(lunge_damage))
			return

# Distance before leaving the arena or meeting cover. Ignores cover the Strider is already standing on.
func _lunge_run(direction: Vector3, limit: float) -> float:
	var low := arena_bounds.position
	var high := arena_bounds.end
	var inset := 1.5
	if absf(direction.x) > 0.001:
		limit = minf(limit, ((high.x - inset if direction.x > 0 else low.x + inset) - position.x) / direction.x)
	if absf(direction.z) > 0.001:
		limit = minf(limit, ((high.z - inset if direction.z > 0 else low.z + inset) - position.z) / direction.z)
	var start := position.slide(Vector3.UP)
	for obstacle in obstacles:
		if obstacle.has_point(start):
			continue
		var hit: Variant = obstacle.intersects_segment(start, start + direction * limit)
		if hit != null:
			limit = minf(limit, start.distance_to(hit) - 0.6)
	return maxf(0.0, limit)

func _keep_inside() -> void:
	var clamped := inside_arena(position, 0.6)
	if clamped.x != position.x:
		velocity.x = 0.0
	if clamped.z != position.z:
		velocity.z = 0.0
	position.x = clamped.x
	position.z = clamped.z
	if position.y < arena_bounds.position.y - 9.0:
		# Fell off the deck: return home with every commitment cancelled.
		position = home
		stand_down()

func _face(dt: float, fx: Effects) -> void:
	var heading := atan2(-facing.x, -facing.z)
	if state == State.CHASE and is_on_floor():
		var before := rotation.y
		rotation.y = rotate_toward(rotation.y, heading, TURN_RATE * dt)
		_turn_angle += absf(angle_difference(before, rotation.y))
		if _turn_angle > 0.85:
			_turn_angle = 0.0
			_audio(fx, "servo", -21)
		_step_distance += Vector2(velocity.x, velocity.z).length() * dt
		if _step_distance > STRIDE_LENGTH:
			_step_distance -= STRIDE_LENGTH
			_audio(fx, "stomp", -16)
	else:
		rotation.y = heading

func _animate(dt: float) -> void:
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var gait := clampf(flat_speed / CHASE_SPEED, 0.0, 1.0) if is_on_floor() and state == State.CHASE else 0.0
	_stride = fmod(_stride + flat_speed * dt / STRIDE_LENGTH * TAU, TAU)
	var lean := -0.14 * gait
	var arm := sin(_stride) * 0.28 * gait
	match state:
		State.LEAP:
			lean = -0.2
			arm = -0.65
		State.WINDUP:
			lean = -0.32
			arm = -1.1
			if not lunge_locked:
				_set_edges(2.8 + 0.9 * sin(timer * 40.0))
		State.LUNGE:
			lean = -0.36
			arm = 0.95
		State.RECOVER:
			lean = -0.05
			arm = 0.2
	_lean_angle = move_toward(_lean_angle, lean, 6.0 * dt)
	_arm_angle = move_toward(_arm_angle, arm, (18.0 if state == State.LUNGE else 7.0) * dt)
	_rig.rotate_bone(_upper_bone, Quaternion(Vector3.RIGHT, _lean_angle))
	for side in 2:
		var offset := -_arm_angle if state == State.CHASE and side == 1 else _arm_angle
		_rig.rotate_bone(_arm_bones[side], Quaternion(Vector3.RIGHT, offset))
	_pose(_stride, gait)
	if state == State.RECOVER and timer < 0.3:
		_set_edges(1.7)

func _pose(stride: float, gait: float) -> void:
	var tuck := 1.0 if state == State.LEAP else 0.0
	for side in 2:
		var swing := stride + PI * side
		var hip_rot := sin(swing) * 0.52 * gait + tuck * 0.45
		var knee_rot := -maxf(0.0, cos(swing)) * 0.68 * gait - tuck * 0.85
		var ankle_rot := -(hip_rot + knee_rot)
		_rig.rotate_bone(_hip_bones[side], Quaternion(Vector3.RIGHT, hip_rot))
		_rig.rotate_bone(_knee_bones[side], Quaternion(Vector3.RIGHT, knee_rot))
		_rig.rotate_bone(_ankle_bones[side], Quaternion(Vector3.RIGHT, ankle_rot))

func _set_edges(glow: float) -> void:
	if not _rig or is_equal_approx(glow, _edge_glow):
		return
	_edge_glow = glow
	_rig.set_edge_energy(glow)

func _rod_glow(glow: float) -> void:
	_rod.material_override = Kit.material(Kit.CORAL, glow)

func _audio(fx: Effects, id: String, db: float, pitch := 1.0) -> void:
	if fx and fx.audio:
		fx.audio.spatial(id, position, db, &"Enemies", pitch)

func net_telegraph() -> PackedByteArray:
	if not _rod or not _rod.visible:
		return PackedByteArray()
	var buf := StreamPeerBuffer.new()
	buf.put_u8(int(lunge_locked))
	buf.put_16(roundi(clampf(lunge_dir.x, -1.0, 1.0) * 30000.0))
	buf.put_16(roundi(clampf(lunge_dir.y, -1.0, 1.0) * 30000.0))
	buf.put_16(roundi(clampf(lunge_dir.z, -1.0, 1.0) * 30000.0))
	buf.put_u16(clampi(roundi(lunge_dist * 100.0), 0, 65535))
	return buf.data_array

func apply_net_telegraph(data: PackedByteArray) -> void:
	if data.size() < 9:
		_rod.hide()
		lunge_locked = false
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	lunge_locked = buf.get_u8() != 0
	var dir := Vector3(buf.get_16() / 30000.0, buf.get_16() / 30000.0, buf.get_16() / 30000.0)
	if dir.length_squared() > 0.0001:
		lunge_dir = dir.normalized()
	lunge_dist = buf.get_u16() / 100.0
	_rod_glow(3.2 if lunge_locked else 2.2)
	var a := position + Vector3.UP * 0.14
	Kit.span(_rod, a, a + lunge_dir * lunge_dist, 0.17 if lunge_locked else 0.14)

func animate_puppet(dt: float) -> void:
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var winding := _rod and _rod.visible
	var gait := clampf(flat_speed / CHASE_SPEED, 0.0, 1.0) if not winding else 0.0
	_stride = fmod(_stride + flat_speed * dt / STRIDE_LENGTH * TAU, TAU)
	var lean := -0.32 if winding else (-0.36 if threat_urgent and flat_speed > CHASE_SPEED * 1.3 else -0.14 * gait)
	var arm := -1.1 if winding else (0.95 if threat_urgent and flat_speed > CHASE_SPEED * 1.3 else sin(_stride) * 0.28 * gait)
	_lean_angle = move_toward(_lean_angle, lean, 6.0 * dt)
	_arm_angle = move_toward(_arm_angle, arm, 10.0 * dt)
	_rig.rotate_bone(_upper_bone, Quaternion(Vector3.RIGHT, _lean_angle))
	for side in 2:
		var offset := -_arm_angle if not winding and not threat_urgent and side == 1 else _arm_angle
		_rig.rotate_bone(_arm_bones[side], Quaternion(Vector3.RIGHT, offset))
	_pose(_stride, gait)
	_set_edges(3.2 if winding and lunge_locked else (2.6 if threat_urgent else 1.7))
