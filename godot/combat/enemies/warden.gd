extends "res://combat/enemy.gd"

# Slow armored anchor. It walks at the player behind a Cyan front shield,
# slams Coral shockwaves across the deck and lobs a mortar at players who
# camp far away. The Gold reactor sits on the back and crown, and the capped
# turn rate plus the slam rotation lock leave real flanking windows.
enum State { ADVANCE, SLAM_WINDUP, SLAM_RECOVER, MORTAR_WINDUP, MORTAR_RECOVER }

const WALK_SPEED := 5.6
const TURN_RATE := 2.1
const STOP_DISTANCE := 4.0
const SLAM_RANGE := 22.0
const FAR_RANGE := 26.0
const FAR_TRIGGER := 3.2
const SLAM_WINDUP_TIME := 0.90
const SLAM_WINDUP_MIN := 0.68
const SLAM_RECOVER_TIME := 1.20
# Facing stays locked for this share of the recovery.
const RECOVER_LOCK := 0.65
const SLAM_COOLDOWN := 3.0
const MORTAR_WINDUP_TIME := 0.75
const MORTAR_RECOVER_TIME := 0.70
const MORTAR_COOLDOWN := 4.5
const MORTAR_FLIGHT := 1.35
const MORTAR_RADIUS := 4.2
const MORTAR_STAGGER := 0.28
const RING_SEGMENTS := 16
const CROUCH := 0.82
const ARMOR_DOT := 0.65

var state := State.ADVANCE
var far_timer := 0.0
var slam_cooldown := 0.0
var mortar_cooldown := 0.0
var shells_pending := 0
var _state_length := 0.0
var _stride := 0.0
var _footfall := 0.0
var _ring: MeshInstance3D
var _pose_height := -1.0
var _arm_bones: Array[int] = []
var _leg_bones: Array[int] = []
var _mortar_bone := -1
var _back_core: CollisionShape3D
var _crown_core: CollisionShape3D
var crown_height: float:
	get: return _crown_core.position.y

func _build() -> void:
	base_hp = 1300
	marker_height = 4.2
	chase_clearance = 1.65
	# Broad torso. Local -Z is the shielded front.
	_torso = Kit.hull(self, Vector3(0, 1.65, 0), Vector3(2.50, 3.10, 1.65))
	# Reactor: back box and crown cap, both on the weak-spot layer.
	_back_core = Kit.hull(core, Vector3(0, 2.05, 0.95), Vector3(1.30, 1.25, 0.55))
	_crown_core = Kit.hull(core, Vector3(0, 3.30, 0.20), Vector3(1.35, 0.50, 1.20))

	_rig = EnemyRig.new(EnemyRig.WARDEN, shell)
	if _rig.armor:
		_flash_parts.append(_rig.armor)
	if _rig.core:
		_core_parts.append(_rig.core)
	_leg_bones = [_rig.bone("LegL"), _rig.bone("LegR"), _rig.bone("LegBL"), _rig.bone("LegBR")]
	_arm_bones = [_rig.bone("ArmL"), _rig.bone("ArmR")]
	_mortar_bone = _rig.bone("Mortar")
	# Shrinking charge ring at the feet during the slam windup.
	_ring = ground_ring()

func _reset_state() -> void:
	state = State.ADVANCE
	far_timer = 0.0
	slam_cooldown = 1.2
	mortar_cooldown = 0.0
	shells_pending = 0
	_state_length = 0.0
	_stride = 0.0
	_footfall = 0.0
	_pose_height = -1.0
	# Face the arena entrance (+Z).
	rotation.y = PI
	facing = _forward()
	_rig.reset_pose()
	_pose(1.0, 0.0, 0.0)
	_hide_ring()

func hit_zone(hit: Dictionary, _from: Vector3) -> int:
	if not open_to_harm():
		return Zone.ARMOR
	if hit.get("collider") is Area3D:
		return Zone.CORE
	if hit.get("normal", Vector3.ZERO).dot(-global_basis.z) > ARMOR_DOT:
		return Zone.ARMOR
	return Zone.BODY

func think(dt: float, victim: Walker, fx: Effects) -> void:
	slam_cooldown = maxf(0.0, slam_cooldown - dt)
	mortar_cooldown = maxf(0.0, mortar_cooldown - dt)
	var offset := victim.position - position
	offset.y = 0
	var distance := offset.length()
	if distance > FAR_RANGE:
		far_timer += dt
	else:
		far_timer = maxf(0.0, far_timer - 2.0 * dt)
	var speed := 0.0
	match state:
		State.ADVANCE:
			var start := position.slide(Vector3.UP)
			var goal := inside_arena(start + offset, 2.0)
			var waypoint := chase_point(start, goal)
			var heading := start.direction_to(waypoint) if waypoint.distance_to(start) > 0.05 else offset.normalized()
			var moving := waypoint != goal or distance > STOP_DISTANCE
			_turn_toward(heading if moving else offset.normalized(), dt)
			if moving:
				# Plod along the facing; slow down while still swinging round.
				speed = WALK_SPEED * difficulty.move_scale * clampf(facing.dot(heading), 0.25, 1.0)
			if far_timer >= FAR_TRIGGER and mortar_cooldown <= 0 and is_on_floor() and (
					director == null or director.request_token(self, "WARDEN_MORTAR")):
				_enter(State.MORTAR_WINDUP, MORTAR_WINDUP_TIME * difficulty.windup_scale)
				threat_label = "MORTAR"
				threat_urgent = true
				_audio(fx, "volley", -9, 0.75)
			elif slam_cooldown <= 0 and is_on_floor() and distance <= SLAM_RANGE and (
					director == null or director.request_token(self, "WARDEN_SLAM")):
				_enter(State.SLAM_WINDUP, maxf(SLAM_WINDUP_TIME * difficulty.windup_scale, SLAM_WINDUP_MIN))
				threat_label = "WAVE"
				threat_urgent = true
				_audio(fx, "lock", -5, 0.72)
		State.SLAM_WINDUP:
			var charge := 1.0 - timer / _state_length
			_pose(lerpf(1.0, CROUCH, minf(1.0, charge * 2.5)), charge, 0.0)
			_draw_ring(lerpf(4.0, 1.4, charge), elapsed)
			timer -= dt
			if timer <= 0:
				_slam(fx)
		State.SLAM_RECOVER:
			var settle := 1.0 - timer / _state_length
			_pose(lerpf(CROUCH, 1.0, minf(1.0, settle * 3.0)), maxf(0.0, 1.0 - settle * 3.0) * 0.55, 0.0)
			if timer < _state_length * (1.0 - RECOVER_LOCK):
				_turn_toward(offset.normalized(), dt)
			timer -= dt
			if timer <= 0:
				state = State.ADVANCE
				threat_label = ""
				slam_cooldown = SLAM_COOLDOWN * difficulty.cooldown_scale
		State.MORTAR_WINDUP:
			_turn_toward(offset.normalized(), dt)
			_pose(1.0, 0.0, 1.0 - timer / _state_length)
			timer -= dt
			if timer <= 0:
				if director:
					director.release_token(self)
				_fire_mortar(victim, fx)
				shells_pending = 1 if difficulty.tier >= 4 else 0
				far_timer = 0.0
				threat_label = ""
				threat_urgent = false
				_enter(State.MORTAR_RECOVER, MORTAR_RECOVER_TIME)
				mortar_cooldown = MORTAR_COOLDOWN * difficulty.cooldown_scale
		State.MORTAR_RECOVER:
			_turn_toward(offset.normalized(), dt)
			if shells_pending > 0 and _state_length - timer >= MORTAR_STAGGER:
				shells_pending -= 1
				_fire_mortar(victim, fx)
			_pose(1.0, 0.0, timer / _state_length)
			timer -= dt
			if timer <= 0:
				state = State.ADVANCE
	_walk(dt, speed, fx)

func _slam(fx: Effects) -> void:
	_hide_ring()
	if director:
		director.release_token(self)
	_audio(fx, "stomp", -4, 0.85)
	_audio(fx, "blast", -6, 0.82)
	if hazards:
		hazards.spawn_shockwave(position, 24.0, 19.0 / difficulty.windup_scale, 1.4, 1.15, scaled_damage(22))
		if difficulty.warden_lingering_ring:
			hazards.spawn_burn(position, 3.5, 11.5, 3.0, scaled_damage(14))
	if fx:
		fx.burst(position + Vector3.UP * 0.3, Vector3.ZERO, Kit.CORAL, 24)
	_enter(State.SLAM_RECOVER, SLAM_RECOVER_TIME * difficulty.recovery_scale)
	threat_label = "FLANK"
	threat_urgent = false

# Lead the victim's flat velocity over the flight and drop to the deck.
func _fire_mortar(victim: Walker, fx: Effects) -> void:
	var lead := victim.velocity.slide(Vector3.UP) * MORTAR_FLIGHT
	var landing := inside_arena(victim.position + lead, 1.0)
	landing.y = victim.position.y
	var floor_hit := Kit.ray(get_world_3d().direct_space_state, landing + Vector3.UP * 8.0, landing + Vector3.DOWN * 24.0, 1)
	if not floor_hit.is_empty():
		landing.y = floor_hit.position.y
	if hazards:
		hazards.spawn_mortar(position + Vector3.UP * 3.4, landing, MORTAR_FLIGHT, MORTAR_RADIUS, scaled_damage(18))
	_audio(fx, "blast", -14)

func _enter(next: State, length: float) -> void:
	state = next
	_state_length = maxf(length, 0.001)
	timer = _state_length

# Turn the facing toward a flat direction, never faster than TURN_RATE.
func _turn_toward(direction: Vector3, dt: float) -> void:
	if direction.is_zero_approx():
		return
	var heading := atan2(-direction.x, -direction.z)
	var step := TURN_RATE * dt
	rotation.y = wrapf(rotation.y + clampf(angle_difference(rotation.y, heading), -step, step), -PI, PI)
	facing = _forward()

func _forward() -> Vector3:
	return Vector3(-sin(rotation.y), 0, -cos(rotation.y))

func _walk(dt: float, speed: float, fx: Effects) -> void:
	velocity.x = facing.x * speed
	velocity.z = facing.z * speed
	velocity.y -= GRAVITY * dt
	move_scaled()
	var kept := inside_arena(position, 1.6)
	if kept.x != position.x or kept.z != position.z:
		position = kept
	if position.y < arena_bounds.position.y - 9.0:
		position = home
		stand_down()
	# Leg swing and footfalls follow distance travelled, not time.
	if speed > 0 and is_on_floor():
		_stride += speed * dt
		_footfall += speed * dt
		if _footfall > 2.4:
			_footfall -= 2.4
			_audio(fx, "stomp", -15)
	var swing := sin(_stride * 1.3) * 0.32 * minf(1.0, speed / WALK_SPEED)
	_rig.rotate_bone(_leg_bones[0], Quaternion(Vector3.RIGHT, swing))
	_rig.rotate_bone(_leg_bones[1], Quaternion(Vector3.RIGHT, -swing))
	# The back pair crosses the front one. The Agents have only two.
	_rig.rotate_bone(_leg_bones[2], Quaternion(Vector3.RIGHT, -swing))
	_rig.rotate_bone(_leg_bones[3], Quaternion(Vector3.RIGHT, swing))

# Torso height, arm raise and mortar tube elevation (all 0..1 blends).
func _pose(height: float, raise: float, aim: float) -> void:
	if absf(height - _pose_height) > 0.0005:
		_pose_height = height
		shell.scale.y = height
		_torso.position.y = 1.65 * height
		(_torso.shape as BoxShape3D).size.y = 3.10 * height
		_back_core.position.y = 2.05 * height
		(_back_core.shape as BoxShape3D).size.y = 1.25 * height
		_crown_core.position.y = 3.30 * height
		(_crown_core.shape as BoxShape3D).size.y = 0.50 * height
	var arm_rot := Quaternion(Vector3.RIGHT, 2.5 * raise)
	for index in _arm_bones:
		_rig.rotate_bone(index, arm_rot)
	_rig.rotate_bone(_mortar_bone, Quaternion(Vector3.RIGHT, 0.9 * aim))

func _draw_ring(radius: float, _time: float) -> void:
	if _ring:
		place_ring(_ring, position, radius)

func _hide_ring() -> void:
	if _ring:
		_ring.hide()

func _audio(fx: Effects, id: String, db: float, pitch := 1.0) -> void:
	if fx and fx.audio:
		fx.audio.spatial(id, position, db, &"Enemies", pitch)

func _stand_down() -> void:
	state = State.ADVANCE
	shells_pending = 0
	far_timer = 0.0
	slam_cooldown = maxf(slam_cooldown, 1.2)
	_rig.reset_pose()
	_pose(1.0, 0.0, 0.0)
	_hide_ring()

func _on_defeated() -> void:
	_hide_ring()

func net_telegraph() -> PackedByteArray:
	if not _ring or not _ring.visible:
		return PackedByteArray()
	var buf := StreamPeerBuffer.new()
	buf.put_u16(clampi(roundi(_ring.scale.x * 100.0), 0, 65535))
	return buf.data_array

func apply_net_telegraph(data: PackedByteArray) -> void:
	if data.size() < 2:
		_hide_ring()
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	place_ring(_ring, position, buf.get_u16() / 100.0)

func animate_puppet(dt: float) -> void:
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	if flat_speed > 0.1:
		_stride += flat_speed * dt
	var swing := sin(_stride * 1.3) * 0.32 * minf(1.0, flat_speed / WALK_SPEED)
	_rig.rotate_bone(_leg_bones[0], Quaternion(Vector3.RIGHT, swing))
	_rig.rotate_bone(_leg_bones[1], Quaternion(Vector3.RIGHT, -swing))
	_rig.rotate_bone(_leg_bones[2], Quaternion(Vector3.RIGHT, -swing))
	_rig.rotate_bone(_leg_bones[3], Quaternion(Vector3.RIGHT, swing))
	var raise := clampf((1.0 - shell.scale.y) / (1.0 - CROUCH), 0.0, 1.0)
	var aim := 1.0 if threat_label == "MORTAR" else 0.0
	var arm_rot := Quaternion(Vector3.RIGHT, 2.5 * raise)
	for index in _arm_bones:
		_rig.rotate_bone(index, arm_rot)
	_rig.rotate_bone(_mortar_bone, Quaternion(Vector3.RIGHT, 0.9 * aim))
