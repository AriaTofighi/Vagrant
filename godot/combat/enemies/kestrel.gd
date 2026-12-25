extends "res://combat/enemy.gd"

# High-altitude sniper. Flies to a vantage in a new quadrant around its
# victim, paints a Coral tracking laser whose turn rate is capped, freezes the
# aim before each shot and fires a hitscan rail beam. Defense is altitude
# and mobility: no armor, a Gold reactor exposed above and below.
enum State { REPOSITION, LOCK, FIRE, FOLLOWUP, COOLDOWN }

const INSET := 6.0
const LOW_ALTITUDE := 12.0
const HIGH_ALTITUDE := 22.0
const VANTAGE_LOW := 13.0
const VANTAGE_HIGH := 21.0
const VANTAGE_NEAR := 18.0
const VANTAGE_FAR := 34.0
const CRUISE := 14.0
const ACCELERATION := 22.0
const FEELER := 4.0
const ARRIVED := 4.0
const REPOSITION_LIMIT := 2.2
const LOCK_TIME := 1.15
const LOCK_MIN := 0.85
const FREEZE := 0.15
# How much faster the beam follows a spotted player.
const SPOTTED_TURN := 1.3
const DRIFT := 2.5
const COVER_ABORT := 0.45
const RANGE := 120.0
const FORGIVENESS := 0.28
const SHOT_DAMAGE := 30
# A dash may still be recharging. Give a runner time to step across the
# line after it turns bright, even if they have to start from rest.
const FOLLOWUP_TIME := 0.62
const FOLLOWUP_FREEZE := 0.30
const FOLLOWUP_DAMAGE := 22
const COOLDOWN_TIME := 1.85
const CROWDED := 9.0
const PUNISHED := 180
const OPENING := 0.8
const MUZZLE := Vector3(0, -0.72, 0)
const MAX_BANK := 0.55

var state := State.REPOSITION
var vantage := Vector3.ZERO
var beam_dir := Vector3.FORWARD
var cooldown := 0.0
var cruise := CRUISE
# Seconds left in the current lock or follow-up.
var lock_left := 0.0
var shots := 0
var aborts := 0
var _lock_total := 0.0
var _reposition_time := 0.0
var _blocked := 0.0
var _repick := 0.0
var _strafe := 1.0
var _frozen_cued := false
var _yaw := 0.0
var _rng := RandomNumberGenerator.new()
var _laser: MeshInstance3D
var _laser_paint: StandardMaterial3D
var _feelers: Array[Vector3] = []
var _feeler_push := Vector3.ZERO
var _feeler_cd := 0.0
var _wing_l := -1
var _wing_r := -1
var _gimbal_bone := -1
var _gimbal_rot := Quaternion.IDENTITY
var _los_clear := false
var _los_tick := -1
var _laser_hit := Vector3.ZERO
var _last_beam_dir := Vector3.ZERO
var _last_muzzle := Vector3.ZERO
var _paint_tick := -1
static var _spawn_probe: PhysicsShapeQueryParameters3D

func _build() -> void:
	base_hp = 550
	marker_height = 1.6
	chase_clearance = 1.2
	# The 3.2 x 0.95 x 1.9 envelope is split around a central gap so the
	# reactor hull is the first thing a shot meets from above or below.
	Kit.hull(self, Vector3(-1.075, 0, 0), Vector3(1.05, 0.95, 1.9))
	Kit.hull(self, Vector3(1.075, 0, 0), Vector3(1.05, 0.95, 1.9))
	Kit.hull(self, Vector3(0, 0, -0.75), Vector3(1.1, 0.95, 0.4))
	Kit.hull(self, Vector3(0, 0, 0.75), Vector3(1.1, 0.95, 0.4))
	Kit.hull(core, Vector3.ZERO, Vector3(1.1, 1.05, 1.1))
	_rig = EnemyRig.new(EnemyRig.KESTREL, shell)
	if _rig.armor:
		_flash_parts.append(_rig.armor)
	if _rig.core:
		_core_parts.append(_rig.core)
	_wing_l = _rig.bone("WingL")
	_wing_r = _rig.bone("WingR")
	_gimbal_bone = _rig.bone("Gimbal")
	_laser = Kit.rod(self, Kit.CORAL, 2.0)
	_laser.top_level = true
	_laser_paint = Kit.material(Kit.CORAL, 2.0).duplicate() as StandardMaterial3D
	_laser.material_override = _laser_paint
	# Forward, both shoulders, climb and dive; rotated by heading each tick.
	for direction in [Vector3.FORWARD, Vector3.FORWARD.rotated(Vector3.UP, 0.7),
			Vector3.FORWARD.rotated(Vector3.UP, -0.7), Vector3(0, 0.7, -0.7).normalized(),
			Vector3(0, -0.7, -0.7).normalized(), Vector3.LEFT, Vector3.RIGHT]:
		_feelers.append(direction)

func _reset_state() -> void:
	_rng.seed = hash([entity_id, home])
	state = State.REPOSITION
	vantage = _clamp_envelope(home)
	beam_dir = Vector3.FORWARD
	cooldown = OPENING
	lock_left = 0.0
	shots = 0
	aborts = 0
	_lock_total = 0.0
	_reposition_time = 0.0
	_blocked = 0.0
	_repick = 0.0
	_feeler_push = Vector3.ZERO
	_feeler_cd = float(entity_id % 6) / 120.0
	_frozen_cued = false
	_los_clear = false
	_los_tick = -1
	_paint_tick = -1
	_gimbal_rot = Quaternion.IDENTITY
	_strafe = 1.0 if _rng.randf() < 0.5 else -1.0
	_yaw = PI
	rotation = Vector3(0, _yaw, 0)
	position = _clear_spawn(_clamp_envelope(home))
	_rig.reset_pose()
	_laser.hide()

func _stand_down() -> void:
	_laser.hide()
	state = State.REPOSITION
	cooldown = OPENING
	lock_left = 0.0
	_blocked = 0.0
	_frozen_cued = false
	_los_tick = -1
	_paint_tick = -1
	_gimbal_rot = Quaternion.IDENTITY
	_rig.reset_pose()

func _on_defeated() -> void:
	_laser.hide()

func muzzle() -> Vector3:
	return global_position + MUZZLE

func _check_los(victim: Walker, force := false) -> bool:
	var frame := Engine.get_physics_frames()
	if force or _los_tick < 0 or (frame + entity_id) % 4 == 0:
		_los_clear = cover_line_clear(muzzle(), victim.chest())
		_los_tick = frame
	return _los_clear

func think(dt: float, victim: Walker, fx: Effects) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	_repick = maxf(0.0, _repick - dt)
	# Turn and bank first so the move below also resolves any overlap the
	# new orientation swings a wingtip into.
	_bank(dt, victim)
	match state:
		State.REPOSITION, State.COOLDOWN:
			_cruise(dt, victim, fx)
		State.LOCK, State.FOLLOWUP:
			_lock(dt, victim, fx)

func _cruise(dt: float, victim: Walker, fx: Effects) -> void:
	threat_label = ""
	threat_urgent = false
	_reposition_time += dt
	if state == State.COOLDOWN and cooldown <= 0.0:
		state = State.REPOSITION
	var crowded := muzzle().distance_to(victim.chest()) < CROWDED or damage_in_last(1.0) > PUNISHED
	if crowded and _repick <= 0.0:
		_pick_vantage(victim)
		_repick = 0.8
	_fly(dt, vantage, cruise * difficulty.move_scale)
	if state != State.REPOSITION or cooldown > 0.0:
		return
	var ready := global_position.distance_to(vantage) <= ARRIVED or _reposition_time >= REPOSITION_LIMIT
	if not ready or not _check_los(victim):
		return
	if director and not director.request_token(self, "KESTREL_LOCK"):
		return
	state = State.LOCK
	_lock_total = maxf(LOCK_TIME * difficulty.windup_scale, LOCK_MIN)
	lock_left = _lock_total
	_blocked = 0.0
	_frozen_cued = false
	_paint_tick = -1
	_check_los(victim, true)
	beam_dir = muzzle().direction_to(victim.chest())
	_strafe = 1.0 if _rng.randf() < 0.5 else -1.0
	threat_label = "LOCK"
	threat_urgent = true
	if fx:
		fx.audio.spatial("lock", global_position, -6, &"Enemies")

func _lock(dt: float, victim: Walker, fx: Effects) -> void:
	threat_label = "LOCK"
	threat_urgent = true
	lock_left -= dt
	var follow_up := state == State.FOLLOWUP
	var frozen := lock_left <= (FOLLOWUP_FREEZE if follow_up else FREEZE)
	if not frozen:
		_track(dt, victim, difficulty.kestrel_turn_deg)
	elif not _frozen_cued:
		_frozen_cued = true
		if fx:
			fx.audio.spatial("lock", global_position, -8, &"Enemies", 1.32)
	# Cover between the eye and the victim for too long means flank instead.
	if _check_los(victim):
		_blocked = 0.0
	else:
		_blocked += dt
		if _blocked > COVER_ABORT:
			_abort(victim)
			return
	var drift := Vector3.ZERO
	if not frozen and not follow_up:
		var across := beam_dir.cross(Vector3.UP).normalized()
		if not _room(across * _strafe):
			_strafe = -_strafe
		drift = across * _strafe * DRIFT
	if follow_up and frozen:
		# Hold the muzzle as well as the aim, even near a wall.
		velocity = Vector3.ZERO
	else:
		_steer(dt, drift, ACCELERATION)
	var progress := clampf(1.0 - lock_left / _lock_total, 0.0, 1.0)
	_paint(lerpf(0.14, 0.05, progress), lerpf(1.4, 4.0, progress), frozen)
	if lock_left > 0.0:
		return
	state = State.FIRE
	_fire(victim, FOLLOWUP_DAMAGE if follow_up else SHOT_DAMAGE, fx)
	if not follow_up and _double_shot():
		_frozen_cued = false
		state = State.FOLLOWUP
		lock_left = FOLLOWUP_TIME
		_lock_total = FOLLOWUP_TIME
		return
	_finish(victim)

func _double_shot() -> bool:
	return difficulty.kestrel_double_shot

# Turn the beam toward the victim's chest at no more than turn_deg per second.
func _track(dt: float, victim: Walker, turn_deg: float) -> void:
	if victim.spotted > 0.0:
		turn_deg *= SPOTTED_TURN
	beam_dir = _turned(beam_dir, muzzle().direction_to(victim.chest()), turn_deg * dt)

func _turned(from: Vector3, desired: Vector3, degrees: float) -> Vector3:
	var angle := from.angle_to(desired)
	if angle <= 0.0001:
		return from
	var axis := from.cross(desired)
	if axis.length_squared() < 0.000001:
		axis = from.cross(Vector3.UP if absf(from.y) < 0.99 else Vector3.RIGHT)
	return from.rotated(axis.normalized(), minf(angle, deg_to_rad(degrees))).normalized()

func _fire(victim: Walker, amount: int, fx: Effects) -> void:
	shots += 1
	_shoot(muzzle(), beam_dir, victim, amount, fx)

func _shoot(from: Vector3, direction: Vector3, victim: Walker, amount: int, fx: Effects) -> void:
	var space := get_world_3d().direct_space_state
	var end := from + direction * RANGE
	var cover := Kit.ray(space, from, end, 1)
	var stop: Vector3 = cover.get("position", end)
	var hit := Kit.ray(space, from, end, 1 | 8)
	var struck: Walker = hit.get("collider") as Walker
	var point: Vector3 = hit.get("position", stop)
	if not struck and _grazed(victim, from, stop):
		struck = victim
		point = Geometry3D.get_closest_point_to_segment(victim.chest(), from, stop)
	if struck:
		stop = point
		incoming.emit(struck, scaled_damage(amount))
	_beam_landed(stop)
	if hazards:
		hazards.spawn_beam(from, stop)
	if fx:
		fx.audio.spatial("shot", from, -4, &"Enemies", 1.12)
		fx.audio.spatial("blast", stop, -9, &"Enemies", 1.05)

func _beam_landed(_at: Vector3) -> void:
	pass

# Near-miss forgiveness: the victim's capsule within 0.28 m of the beam
# segment that ends at the first cover hit.
func _grazed(victim: Walker, from: Vector3, stop: Vector3) -> bool:
	var radius := 0.4
	var height := Walker.LOW_HEIGHT if victim.low else Walker.HEIGHT
	var foot := victim.global_position + Vector3.UP * radius
	var head := victim.global_position + Vector3.UP * (height - radius)
	var closest := Geometry3D.get_closest_points_between_segments(from, stop, foot, head)
	return closest[0].distance_to(closest[1]) <= radius + FORGIVENESS

func _finish(victim: Walker) -> void:
	if director:
		director.release_token(self)
	_laser.hide()
	_paint_tick = -1
	state = State.COOLDOWN
	cooldown = COOLDOWN_TIME * difficulty.cooldown_scale
	threat_label = ""
	threat_urgent = false
	_pick_vantage(victim)

func _abort(victim: Walker) -> void:
	if director:
		director.release_token(self)
	aborts += 1
	_laser.hide()
	_paint_tick = -1
	state = State.REPOSITION
	lock_left = 0.0
	_blocked = 0.0
	threat_label = ""
	threat_urgent = false
	_pick_vantage(victim)

var _last_width := 0.1
var _last_glow := 2.0
var _last_frozen := false

func _paint(width: float, glow: float, frozen: bool) -> void:
	_last_width = width
	_last_glow = glow
	_last_frozen = frozen
	var from := muzzle()
	var frame := Engine.get_physics_frames()
	if _paint_tick < 0 or (frame + entity_id) % 3 == 0 or beam_dir.dot(_last_beam_dir) < 0.99998 or from.distance_squared_to(_last_muzzle) > 0.0625:
		var end := from + beam_dir * RANGE
		var hit := Kit.ray(get_world_3d().direct_space_state, from, end, 1)
		_laser_hit = hit.get("position", end)
		_last_beam_dir = beam_dir
		_last_muzzle = from
		_paint_tick = frame
	_paint_line(_laser, _laser_paint, from, _laser_hit, width, glow, frozen)

func _paint_line(line: MeshInstance3D, paint: StandardMaterial3D, from: Vector3, to: Vector3,
		width: float, glow: float, frozen: bool) -> void:
	var tint := Kit.CORAL.lerp(Kit.WHITE, 0.55) if frozen else Kit.CORAL
	paint.albedo_color = tint
	paint.emission = tint
	paint.emission_energy_multiplier = glow * (1.6 if frozen else 1.0)
	Kit.span(line, from, to, width * (1.25 if frozen else 1.0))

# A vantage in a different quadrant around the victim, 18-34 m away and
# 13-21 m up, preferring one with a clear line to the victim's chest.
func _pick_vantage(victim: Walker) -> void:
	_reposition_time = 0.0
	var center := victim.global_position
	var offset := global_position - center
	var here := floori(fposmod(atan2(offset.x, offset.z), TAU) / (PI * 0.5)) % 4
	var fallback := Vector3.INF
	for attempt in 10:
		var quadrant := (here + 1 + _rng.randi_range(0, 2)) % 4
		var angle := (quadrant + _rng.randf_range(0.1, 0.9)) * PI * 0.5
		var altitude := flight_base(center.y) + _rng.randf_range(VANTAGE_LOW, VANTAGE_HIGH)
		var distance := _rng.randf_range(VANTAGE_NEAR, VANTAGE_FAR)
		var rise := altitude - victim.chest().y
		var reach := sqrt(maxf(distance * distance - rise * rise, 16.0))
		var point := center + Vector3(sin(angle), 0, cos(angle)) * reach
		point.y = altitude
		point = _clamp_envelope(point)
		if fallback == Vector3.INF:
			fallback = point
		if cover_line_clear(point + MUZZLE, victim.chest()):
			vantage = point
			return
	vantage = fallback

func _fly(dt: float, goal: Vector3, speed: float) -> void:
	var offset := goal - global_position
	var distance := offset.length()
	var desired := Vector3.ZERO
	if distance > 0.05:
		desired = offset / distance * minf(speed, distance * 1.6)
	_steer(dt, desired, ACCELERATION)

# Accelerate toward a velocity, bent away from nearby world geometry, then
# move with fixed-step collision and keep the body inside the flight envelope.
func _steer(dt: float, desired: Vector3, acceleration: float) -> void:
	_feeler_cd -= dt
	if _feeler_cd <= 0.0:
		_feeler_cd = 0.05
		var space := get_world_3d().direct_space_state
		var heading := Basis(Vector3.UP, _yaw)
		var push := Vector3.ZERO
		for feeler in _feelers:
			var from := global_position
			var hit := Kit.ray(space, from, from + heading * feeler * FEELER, 1)
			if not hit.is_empty():
				var closeness := 1.0 - from.distance_to(hit.position) / FEELER
				push += (hit.normal as Vector3) * closeness * CRUISE * 1.4
		_feeler_push = push
	velocity = velocity.move_toward(desired + _feeler_push, (acceleration + _feeler_push.length() * 2.0) * dt)
	var collision := move_and_collide(velocity * dt)
	if collision:
		var normal := collision.get_normal()
		velocity = velocity.slide(normal)
		move_and_collide(collision.get_remainder().slide(normal))
	var held := _clamp_envelope(global_position)
	if not held.is_equal_approx(global_position):
		var gap := held - global_position
		for axis in 3:
			if absf(gap[axis]) > 0.0001:
				velocity[axis] = 0.0
		global_position = held

# Nudge a spawn point out of arches or pylons it overlaps, nearest first.
func _clear_spawn(point: Vector3) -> Vector3:
	if not is_inside_tree():
		return point
	if not _spawn_probe:
		var envelope := BoxShape3D.new()
		envelope.size = Vector3(3.6, 1.3, 3.6)
		_spawn_probe = PhysicsShapeQueryParameters3D.new()
		_spawn_probe.shape = envelope
		_spawn_probe.collision_mask = 1
	var space := get_world_3d().direct_space_state
	for step in 9:
		for direction in [Vector3.ZERO, Vector3.BACK, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
			var candidate := _clamp_envelope(point + direction * step * 0.5)
			_spawn_probe.transform = Transform3D(Basis(), candidate)
			if space.intersect_shape(_spawn_probe, 1).is_empty():
				return candidate
			if step == 0:
				break
	return point

func _clamp_envelope(point: Vector3) -> Vector3:
	point = inside_arena(point, INSET)
	var deck := arena_bounds.position.y
	point.y = clampf(point.y, deck + LOW_ALTITUDE, flight_ceiling(HIGH_ALTITUDE))
	return point

# True while drifting this way stays inside the envelope for another 2 m.
func _room(direction: Vector3) -> bool:
	var ahead := global_position + direction * 2.0
	return _clamp_envelope(ahead).is_equal_approx(ahead)

func _bank(dt: float, victim: Walker) -> void:
	var flat := velocity.slide(Vector3.UP)
	var look := flat
	if state == State.LOCK or state == State.FOLLOWUP:
		look = beam_dir.slide(Vector3.UP)
	elif flat.length() < 1.5:
		look = (victim.global_position - global_position).slide(Vector3.UP)
	if look.length_squared() > 0.01:
		_yaw = lerp_angle(_yaw, atan2(-look.x, -look.z), 1.0 - exp(-5.0 * dt))
	var right := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	var lean := clampf(-flat.dot(right) / CRUISE * MAX_BANK, -MAX_BANK, MAX_BANK)
	rotation = Vector3(0, _yaw, lerpf(rotation.z, lean, 1.0 - exp(-6.0 * dt)))
	facing = Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var locking := state == State.LOCK or state == State.FOLLOWUP
	var dihedral := 0.30 if locking else 0.10 + sin(elapsed * 7.5) * 0.26 + clampf(-velocity.y * 0.015, -0.18, 0.18)
	_rig.rotate_bone(_wing_l, Quaternion(Vector3.BACK, -dihedral))
	_rig.rotate_bone(_wing_r, Quaternion(Vector3.BACK, dihedral))
	var target_gimbal := Quaternion.IDENTITY
	if locking:
		var local_dir := (global_basis.inverse() * beam_dir).normalized()
		var angle := Vector3.DOWN.angle_to(local_dir)
		var axis := Vector3.DOWN.cross(local_dir)
		if angle > 0.001 and axis.length_squared() > 0.000001:
			target_gimbal = Quaternion(axis.normalized(), minf(angle, 0.95))
	_gimbal_rot = _gimbal_rot.slerp(target_gimbal, 1.0 - exp(-18.0 * dt))
	_rig.rotate_bone(_gimbal_bone, _gimbal_rot)

func net_telegraph() -> PackedByteArray:
	if not _laser or not _laser.visible:
		return PackedByteArray()
	var buf := StreamPeerBuffer.new()
	buf.put_u8(int(_last_frozen))
	buf.put_u8(clampi(roundi(_last_width * 200.0), 0, 255))
	buf.put_u8(clampi(roundi(_last_glow * 40.0), 0, 255))
	buf.put_float(_laser_hit.x)
	buf.put_float(_laser_hit.y)
	buf.put_float(_laser_hit.z)
	return buf.data_array

func apply_net_telegraph(data: PackedByteArray) -> void:
	if data.size() < 15:
		_laser.hide()
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	var frozen := buf.get_u8() != 0
	var width := buf.get_u8() / 200.0
	var glow := buf.get_u8() / 40.0
	_laser_hit = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var from := muzzle()
	beam_dir = from.direction_to(_laser_hit)
	_paint_line(_laser, _laser_paint, from, _laser_hit, width, glow, frozen)

func animate_puppet(dt: float) -> void:
	var locking := _laser and _laser.visible
	var dihedral := 0.30 if locking else 0.10 + sin(elapsed * 7.5) * 0.26 + clampf(-velocity.y * 0.015, -0.18, 0.18)
	_rig.rotate_bone(_wing_l, Quaternion(Vector3.BACK, -dihedral))
	_rig.rotate_bone(_wing_r, Quaternion(Vector3.BACK, dihedral))
	var target_gimbal := Quaternion.IDENTITY
	if locking and beam_dir.length_squared() > 0.01:
		var local_dir := (global_basis.inverse() * beam_dir).normalized()
		var angle := Vector3.DOWN.angle_to(local_dir)
		var axis := Vector3.DOWN.cross(local_dir)
		if angle > 0.001 and axis.length_squared() > 0.000001:
			target_gimbal = Quaternion(axis.normalized(), minf(angle, 0.95))
	_gimbal_rot = _gimbal_rot.slerp(target_gimbal, 1.0 - exp(-18.0 * dt))
	_rig.rotate_bone(_gimbal_bone, _gimbal_rot)
