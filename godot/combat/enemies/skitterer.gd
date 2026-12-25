extends "res://combat/enemy.gd"

# Fast, low-HP "popcorn" swarmer. Runs freely in packs without taking
# director elite tokens, spreads out on approach with a deterministic flank
# offset, telegraphs a brief mandible flare, and hops into a quick pounce.
enum State { SWARM, WINDUP, POUNCE, RECOVER }

const RUN_SPEED := 16.0
const POUNCE_LOCK := 0.12
const POUNCE_RANGE := 7.5
const POUNCE_RISE := 2.8
const POUNCE_SPEED := 24.0
const POUNCE_HOP := 5.5
const POUNCE_TIME := 0.26
const POUNCE_DAMAGE := 10
const HIT_RADIUS := 1.45
const HIT_HEIGHT := 1.4
const WINDUP_TIME := 0.38
const WINDUP_MIN := 0.28
const RECOVER_TIME := 0.55
const COOLDOWN_TIME := 1.10
# A leap at a low flyer. It leads the target but cannot turn in the air, so
# any change of direction after takeoff beats it.
const LEAP_RISE := 11.0
const LEAP_WINDUP := 0.50
const LEAP_SPEED := 33.0
const LEAP_HIT := 1.95
const FLANK_MAX_RAD := deg_to_rad(18.0)
const TURN_RATE := 14.0

var state := State.SWARM
var pounce_dir := Vector3.FORWARD
var cooldown := 0.0
var leaping := false
var _run_up := 0.0
var _flank_angle := 0.0
var _scuttle := 0.0
var _rng := RandomNumberGenerator.new()
var _legs: Array[int] = []
var _mandibles: Array[MeshInstance3D] = []
var _mandible_glow := -1.0

func _build() -> void:
	base_hp = 70
	marker_height = 1.65
	chase_clearance = 0.65
	is_fodder = true

	# Collision body (Layer 2) + foot pad so origin sits cleanly on ground.
	_torso = Kit.hull(self, Vector3(0, 0.55, 0), Vector3(1.15, 0.95, 1.30))
	Kit.hull(self, Vector3(0, 0.05, 0), Vector3(0.85, 0.10, 0.95))

	# Generous dorsal/head weak core (Layer 4).
	core.position = Vector3(0, 0.85, 0)
	Kit.hull(core, Vector3.ZERO, Vector3(0.76, 0.62, 0.88))

	_rig = EnemyRig.new(EnemyRig.SKITTERER, shell)
	_flash_parts.append(_rig.armor)
	_core_parts.append(_rig.core)
	for leg: String in ["LegFL", "LegBL", "LegFR", "LegBR"]:
		_legs.append(_rig.bone(leg))

	# Two Coral front mandibles that flare during pounce windup.
	_mandibles = _rig.copy_edges(2, shell, Kit.material(Kit.CORAL, 1.4))
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		_mandibles[i].position = Vector3(side * 0.30, 0.42, -0.88)
		_mandibles[i].rotation.y = side * 0.26

var _los_clear := false
var _los_tick := -1

func _reset_state() -> void:
	_rng.seed = hash([home, entity_id, 131])
	state = State.SWARM
	pounce_dir = Vector3.FORWARD
	cooldown = _rng.randf_range(0.15, 0.45)
	_flank_angle = _rng.randf_range(-FLANK_MAX_RAD, FLANK_MAX_RAD)
	_scuttle = _rng.randf_range(0.0, TAU)
	facing = Vector3.FORWARD
	rotation = Vector3.ZERO
	_tagged = false
	_los_clear = false
	_los_tick = -1
	_set_mandible_glow(1.4, 0.26)
	shell.scale = Vector3.ONE
	leaping = false

func _stand_down() -> void:
	state = State.SWARM
	cooldown = 0.5
	_tagged = false
	_los_tick = -1
	_set_mandible_glow(1.4, 0.26)
	shell.scale = Vector3.ONE

func _on_defeated() -> void:
	state = State.SWARM

func _run_speed() -> float:
	return RUN_SPEED * difficulty.move_scale

# Horizontal and vertical launch speed to meet the target near the top of the arc.
func _leap_velocity(victim: Walker) -> Vector3:
	var rise := maxf(POUNCE_RISE, victim.position.y - position.y + 0.4)
	var up := sqrt(2.0 * GRAVITY * rise)
	var flight := up / GRAVITY
	var ahead := (victim.position - position + victim.velocity * flight).slide(Vector3.UP)
	return ahead / flight + Vector3.UP * up

func _can_leap(victim: Walker, rise: float) -> bool:
	if not hunts_air or victim.is_on_floor() or rise < POUNCE_RISE or rise > LEAP_RISE:
		return false
	return _leap_velocity(victim).slide(Vector3.UP).length() < LEAP_SPEED

var _players: Array[Walker] = []

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	_players = players
	super(dt, players, fx, peaceful)

func _check_los(victim: Walker, force := false) -> bool:
	var frame := Engine.get_physics_frames()
	if force or _los_tick < 0 or (frame + entity_id) % 5 == 0:
		_los_clear = cover_line_clear(position + Vector3.UP * 0.7, victim.chest())
		_los_tick = frame
	return _los_clear

func think(dt: float, victim: Walker, fx: Effects) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	var flat := (victim.position - position).slide(Vector3.UP)
	var distance := flat.length()
	var rise := victim.position.y - position.y
	var speed := 0.0

	match state:
		State.SWARM:
			var leap := _can_leap(victim, rise)
			# Close a little farther before warning a retreating player.
			# Only motion directly away from the pack counts, never strafing.
			var retreat := clampf(victim.velocity.dot(flat.normalized()), 0.0, _run_speed())
			var reach := POUNCE_RANGE - minf(3.0, retreat * 0.20)
			if cooldown <= 0.0 and is_on_floor() and (leap or (distance < reach and absf(rise) < POUNCE_RISE)) \
					and _check_los(victim) and _check_los(victim, true):
				state = State.WINDUP
				leaping = leap
				_run_up = 0.0 if leap else retreat
				timer = maxf((LEAP_WINDUP if leaping else WINDUP_TIME) * difficulty.windup_scale, WINDUP_MIN)
				pounce_dir = flat.normalized() if distance > 0.05 else facing
				facing = pounce_dir
				_tagged = false
				threat_label = ""
				threat_urgent = true
				_set_mandible_glow(3.2, 0.62)
				shell.scale = Vector3(1.12, 0.76, 0.90)
				if fx:
					fx.audio.spatial("lock", position, -18, &"Enemies", 1.55)
			else:
				var start := position.slide(Vector3.UP)
				var goal := inside_arena(start + flat, 1.2)
				var waypoint := chase_point(start, goal)
				var dir := (waypoint - start).slide(Vector3.UP).normalized()
				if not dir.is_zero_approx():
					if waypoint == goal and distance > 10.0:
						dir = dir.rotated(Vector3.UP, _flank_angle)
					facing = dir
				speed = _run_speed() if distance > 1.2 else 0.0
		State.WINDUP:
			timer -= dt
			# Commit early enough that a change of direction can evade the jump.
			if (leaping or timer > POUNCE_LOCK) and flat.length_squared() > 0.01:
				pounce_dir = flat.normalized()
				facing = pounce_dir
			if timer <= 0.0:
				state = State.POUNCE
				timer = POUNCE_TIME
				# Carrying the whole run-up lands on a straight retreat. Turning still beats it.
				var launch := POUNCE_SPEED + (_run_up if difficulty.punishes_retreat else minf(7.5, _run_up * 0.55))
				velocity.x = pounce_dir.x * launch
				velocity.z = pounce_dir.z * launch
				velocity.y = POUNCE_HOP
				if leaping:
					velocity = _leap_velocity(victim)
					var reach := velocity.slide(Vector3.UP).limit_length(LEAP_SPEED)
					velocity = Vector3(reach.x, velocity.y, reach.z)
					timer = velocity.y / GRAVITY + 0.12
					if reach.length_squared() > 0.01:
						facing = reach.normalized()
				shell.scale = Vector3(0.92, 1.08, 1.18)
				if fx:
					fx.audio.spatial("jump", position, -16, &"Enemies", 1.35)
		State.POUNCE:
			timer -= dt
			_check_hit(victim)
			if timer <= 0.0 or (is_on_wall() and velocity.length() > 1.0 and not leaping):
				state = State.RECOVER
				timer = RECOVER_TIME * difficulty.recovery_scale
				threat_urgent = false
				_set_mandible_glow(1.4, 0.26)
				shell.scale = Vector3.ONE
		State.RECOVER:
			timer -= dt
			var damp := exp(-11.0 * dt)
			velocity.x *= damp
			velocity.z *= damp
			if timer <= 0.0:
				state = State.SWARM
				cooldown = COOLDOWN_TIME * difficulty.cooldown_scale * _rng.randf_range(0.88, 1.14)

	if state == State.SWARM:
		velocity.x = facing.x * speed
		velocity.z = facing.z * speed
	elif state == State.WINDUP:
		velocity.x = pounce_dir.x * _run_up
		velocity.z = pounce_dir.z * _run_up
	velocity.y -= GRAVITY * dt
	move_scaled()

	# Keep inside the arena bounds horizontally without clamping vertical slopes.
	var kept := inside_arena(position, 0.85)
	if not is_equal_approx(kept.x, position.x):
		position.x = kept.x
		velocity.x = 0.0
	if not is_equal_approx(kept.z, position.z):
		position.z = kept.z
		velocity.z = 0.0
	if position.y < arena_bounds.position.y - 9.0:
		position = home
		stand_down()

	if not facing.is_zero_approx():
		var target_yaw := atan2(-facing.x, -facing.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-TURN_RATE * dt))
	_animate(dt, speed if state == State.SWARM else 0.0)

func _check_hit(victim: Walker) -> void:
	if _tagged:
		return
	var reach := LEAP_HIT if leaping else HIT_RADIUS
	var hit_height := maxf(HIT_HEIGHT, reach)
	var center := position + Vector3.UP * 0.65
	if _players.is_empty():
		if not victim or victim.health <= 0:
			return
		var offset := victim.chest() - center
		if Vector2(offset.x, offset.z).length() <= reach and absf(offset.y) <= hit_height:
			_tagged = true
			incoming.emit(victim, scaled_damage(POUNCE_DAMAGE))
		return
	for candidate in _players:
		if not is_instance_valid(candidate) or candidate.health <= 0:
			continue
		var offset := candidate.chest() - center
		if Vector2(offset.x, offset.z).length() <= reach and absf(offset.y) <= hit_height:
			_tagged = true
			incoming.emit(candidate, scaled_damage(POUNCE_DAMAGE))
			return

func _set_mandible_glow(energy: float, angle: float) -> void:
	if not is_equal_approx(energy, _mandible_glow):
		_mandible_glow = energy
		var mat := Kit.material(Kit.CORAL, energy)
		for mandible in _mandibles:
			mandible.material_override = mat
	for i in _mandibles.size():
		var side := -1.0 if i == 0 else 1.0
		_mandibles[i].rotation.y = side * angle

func _animate(dt: float, speed: float) -> void:
	if speed > 0.5:
		_scuttle += dt * speed * 1.45
	for i in _legs.size():
		var phase := _scuttle + (PI if (i == 1 or i == 2) else 0.0)
		var side := -1.0 if i < 2 else 1.0
		_rig.rotate_bone(_legs[i], Quaternion.from_euler(Vector3(0,
			sin(phase) * (0.42 if speed > 0.5 else 0.08), side * maxf(0.0, cos(phase)) * (0.30 if speed > 0.5 else 0.0))))

func animate_puppet(dt: float) -> void:
	_animate(dt, Vector2(velocity.x, velocity.z).length())
	_set_mandible_glow(3.2 if threat_urgent else 1.4, 0.62 if threat_urgent else 0.26)
