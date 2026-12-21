extends "res://combat/enemy.gd"

# Fast, low-HP "popcorn" swarmer. Runs freely in packs without taking
# director elite tokens, spreads out on approach with a deterministic flank
# offset, telegraphs a brief mandible flare, and hops into a quick pounce.
enum State { SWARM, WINDUP, POUNCE, RECOVER }

const RUN_SPEED := 16.0
const RUN_BOOST_CAP := 1.15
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
var _flank_angle := 0.0
var _scuttle := 0.0
var _rng := RandomNumberGenerator.new()
var _legs: Array[MeshInstance3D] = []
var _mandibles: Array[MeshInstance3D] = []
var _mandible_mat: StandardMaterial3D

func _build() -> void:
	archetype = "SKITTERER"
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

	# Procedural carapace silhouette (-Z is forward).
	var body := Kit.box(shell, Vector3(0, 0.56, 0.05), Vector3(1.02, 0.44, 1.18), Kit.INK)
	var back_plate := Kit.box(shell, Vector3(0, 0.78, 0.28), Vector3(0.88, 0.22, 0.72), Kit.STEEL)
	var spine := Kit.box(shell, Vector3(0, 0.90, 0.06), Vector3(0.56, 0.24, 0.78), Kit.GOLD, 1.7)
	var head := Kit.box(shell, Vector3(0, 0.56, -0.58), Vector3(0.74, 0.34, 0.38), Kit.STEEL)
	var eye := Kit.box(shell, Vector3(0, 0.62, -0.78), Vector3(0.46, 0.14, 0.08), Kit.CORAL, 2.2)
	_flash_parts.append_array([body, back_plate, head])
	_core_parts.append(spine)

	# Four splayed animated legs.
	for side: float in [-1.0, 1.0]:
		for row: float in [-1.0, 1.0]:
			var leg := Kit.box(shell, Vector3(side * 0.64, 0.34, row * 0.34), Vector3(0.52, 0.14, 0.16), Kit.STEEL)
			leg.rotation.z = side * -0.45
			_legs.append(leg)
			_flash_parts.append(leg)

	# Two Coral front mandibles that flare during pounce windup.
	_mandible_mat = Kit.material(Kit.CORAL, 1.4).duplicate() as StandardMaterial3D
	for side: float in [-1.0, 1.0]:
		var mandible := Kit.box(shell, Vector3(side * 0.30, 0.44, -0.82), Vector3(0.14, 0.12, 0.44), Kit.CORAL, 1.4)
		mandible.material_override = _mandible_mat
		mandible.rotation.y = side * 0.26
		_mandibles.append(mandible)
	_flash_parts.append(eye)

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
	_set_mandible_glow(1.4, 0.26)
	shell.scale = Vector3.ONE
	leaping = false

func _stand_down() -> void:
	state = State.SWARM
	cooldown = 0.5
	_tagged = false
	_set_mandible_glow(1.4, 0.26)
	shell.scale = Vector3.ONE

func _on_defeated() -> void:
	state = State.SWARM

func _run_speed() -> float:
	var scale := minf(1.0 / difficulty.windup_scale, RUN_BOOST_CAP) if difficulty else 1.0
	return RUN_SPEED * scale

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

func think(dt: float, victim: Walker, fx: Effects) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	var flat := (victim.position - position).slide(Vector3.UP)
	var distance := flat.length()
	var rise := victim.position.y - position.y
	var speed := 0.0

	match state:
		State.SWARM:
			var leap := _can_leap(victim, rise)
			if cooldown <= 0.0 and is_on_floor() and (leap or (distance < POUNCE_RANGE and absf(rise) < POUNCE_RISE)) \
					and cover_line_clear(position + Vector3.UP * 0.7, victim.chest()):
				state = State.WINDUP
				leaping = leap
				timer = maxf((LEAP_WINDUP if leaping else WINDUP_TIME) * difficulty.windup_scale, WINDUP_MIN)
				pounce_dir = flat.normalized() if distance > 0.05 else facing
				facing = pounce_dir
				_tagged = false
				threat_label = ""
				threat_urgent = true
				_set_mandible_glow(3.2, 0.62)
				shell.scale = Vector3(1.12, 0.76, 0.90)
				if fx:
					fx.audio.spatial("lock", position, -18, &"Enemies", 1.55, true)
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
			if flat.length_squared() > 0.01:
				pounce_dir = flat.normalized()
				facing = pounce_dir
			if timer <= 0.0:
				state = State.POUNCE
				timer = POUNCE_TIME
				velocity.x = pounce_dir.x * POUNCE_SPEED
				velocity.z = pounce_dir.z * POUNCE_SPEED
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
		velocity.x = 0.0
		velocity.z = 0.0
	velocity.y -= GRAVITY * dt
	move_and_slide()

	# Keep inside the arena bounds horizontally without clamping vertical slopes.
	var kept := inside_arena(position, 0.85)
	if not is_equal_approx(kept.x, position.x):
		position.x = kept.x
		velocity.x = 0.0
	if not is_equal_approx(kept.z, position.z):
		position.z = kept.z
		velocity.z = 0.0

	if not facing.is_zero_approx():
		var target_yaw := atan2(-facing.x, -facing.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-TURN_RATE * dt))
	_animate(dt, speed if state == State.SWARM else 0.0)

func _check_hit(victim: Walker) -> void:
	if _tagged or not victim or victim.health <= 0:
		return
	var offset := victim.chest() - (position + Vector3.UP * 0.65)
	var flat := Vector2(offset.x, offset.z).length()
	var reach := LEAP_HIT if leaping else HIT_RADIUS
	if flat <= reach and absf(offset.y) <= maxf(HIT_HEIGHT, reach):
		_tagged = true
		incoming.emit(victim, scaled_damage(POUNCE_DAMAGE))

func _set_mandible_glow(energy: float, angle: float) -> void:
	if _mandible_mat:
		_mandible_mat.emission_energy_multiplier = energy
	for i in _mandibles.size():
		var side := -1.0 if i == 0 else 1.0
		_mandibles[i].rotation.y = side * angle

func _animate(dt: float, speed: float) -> void:
	if speed > 0.5:
		_scuttle += dt * speed * 1.45
	for i in _legs.size():
		var phase := _scuttle + (PI if (i == 1 or i == 2) else 0.0)
		var side := -1.0 if i < 2 else 1.0
		_legs[i].rotation.y = sin(phase) * (0.42 if speed > 0.5 else 0.08)
		_legs[i].rotation.z = side * (-0.45 + cos(phase) * 0.12)
