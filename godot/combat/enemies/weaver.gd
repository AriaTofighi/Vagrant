extends "res://combat/enemy.gd"

# Hovering projectile-pattern caster. Orbits 16-32 m out at mid-altitude and
# fires fans with alternating gaps, aimed streams and rings. The shared
# Volley pool handles contact and near misses.
enum State { DRIFT, CHARGE, FIRE, COOLDOWN }

const LOW_ALTITUDE := 5.0
const HIGH_ALTITUDE := 10.5
const ORBIT_NEAR := 16.0
const ORBIT_FAR := 32.0
const CRUISE_SPEED := 10.5
const ACCELERATION := 18.0
const FEELER := 4.0
const INSET := 5.0
const CHARGE_TIME := 0.72
const CHARGE_MIN := 0.50
const COOLDOWN_TIME := 1.75
const STREAM_COUNT := 4
const STREAM_GAP := 0.18
const FAN_SPEED := 16.5
const STREAM_SPEED := 20.5
const FULL_LEAD_TIME := 1.6
const FULL_LEAD_SPEED := 30.0
const RING_SPEED := 15.0
const BOLT_DAMAGE := 12

var state := State.DRIFT
var goal := Vector3.ZERO
var cooldown := 0.0
var _pattern := 0
var _shots_left := 0
var _stream_cd := 0.0
var _spin := 0.0
var _orbit_dir := 1.0
var _drift_timer := 0.0
var _rng := RandomNumberGenerator.new()
var _ring_node := Node3D.new()
var _prongs: Array[MeshInstance3D] = []
var _prong_glow := -1.0
var _feelers: Array[Vector3] = []
var _feeler_push := Vector3.ZERO
var _feeler_cd := 0.0

func _set_prong_glow(energy: float) -> void:
	if is_equal_approx(energy, _prong_glow):
		return
	_prong_glow = energy
	var mat := Kit.material(Kit.CORAL, energy)
	for prong in _prongs:
		prong.material_override = mat

func _build() -> void:
	base_hp = 240
	marker_height = 2.15
	chase_clearance = 1.0

	# Hollow ring of 4 armor hulls around the exposed central Gold core.
	Kit.hull(self, Vector3(-0.88, 0, 0), Vector3(0.40, 1.35, 1.35))
	Kit.hull(self, Vector3(0.88, 0, 0), Vector3(0.40, 1.35, 1.35))
	Kit.hull(self, Vector3(0, 0.88, 0), Vector3(1.35, 0.40, 1.35))
	Kit.hull(self, Vector3(0, -0.88, 0), Vector3(1.35, 0.40, 1.35))
	Kit.hull(core, Vector3.ZERO, Vector3(0.95, 0.95, 0.95))

	# A square frame hung on one corner, so it reads as a diamond.
	shell.add_child(_ring_node)
	_ring_node.rotation.z = PI * 0.25
	var rig := EnemyRig.new(EnemyRig.WEAVER, _ring_node)
	_flash_parts.append(rig.armor)
	_core_parts.append(rig.core)

	# Three glowing Coral emitter prongs spinning on the front face.
	_prongs = rig.copy_edges(3, shell, Kit.material(Kit.CORAL, 1.6))
	for i in 3:
		var angle := TAU * float(i) / 3.0
		_prongs[i].position = Vector3(cos(angle) * 1.15, sin(angle) * 1.15, -0.35)

	for dir in [Vector3.FORWARD, Vector3.FORWARD.rotated(Vector3.UP, 0.8),
			Vector3.FORWARD.rotated(Vector3.UP, -0.8), Vector3.LEFT, Vector3.RIGHT,
			Vector3.UP, Vector3.DOWN]:
		_feelers.append(dir)

static var _spawn_probe: PhysicsShapeQueryParameters3D

func _clear_spawn(point: Vector3) -> Vector3:
	if not is_inside_tree():
		return point
	if not _spawn_probe:
		var envelope := BoxShape3D.new()
		envelope.size = Vector3(2.6, 2.6, 1.4)
		_spawn_probe = PhysicsShapeQueryParameters3D.new()
		_spawn_probe.shape = envelope
		_spawn_probe.collision_mask = 1
	var space := get_world_3d().direct_space_state
	for step in 9:
		for direction: Vector3 in [Vector3.ZERO, Vector3.BACK, Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
			var candidate := _clamp_envelope(point + direction * step * 0.5)
			_spawn_probe.transform = Transform3D(Basis.IDENTITY, candidate)
			if space.intersect_shape(_spawn_probe, 1).is_empty():
				return candidate
			if step == 0:
				break
	return point

var _los_clear := false
var _los_tick := -1

func _reset_state() -> void:
	_rng.seed = hash([home, entity_id, 277])
	state = State.DRIFT
	goal = _clamp_envelope(home)
	position = _clear_spawn(goal)
	cooldown = _rng.randf_range(0.45, 0.95)
	_pattern = 0
	_shots_left = 0
	_stream_cd = 0.0
	_spin = _rng.randf_range(0.0, TAU)
	_orbit_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_drift_timer = 0.0
	_feeler_push = Vector3.ZERO
	_feeler_cd = float(entity_id % 6) / 120.0
	_los_clear = false
	_los_tick = -1
	_set_prong_glow(1.6)
	rotation = Vector3.ZERO

func _stand_down() -> void:
	state = State.DRIFT
	cooldown = 1.0
	_shots_left = 0
	_los_tick = -1
	_set_prong_glow(1.6)

func _on_defeated() -> void:
	state = State.DRIFT

func _check_los(victim: Walker, force := false) -> bool:
	var frame := Engine.get_physics_frames()
	if force or _los_tick < 0 or (frame + entity_id) % 5 == 0:
		_los_clear = cover_line_clear(global_position, victim.chest())
		_los_tick = frame
	return _los_clear

func think(dt: float, victim: Walker, fx: Effects) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	_drift_timer -= dt

	var to_victim := victim.chest() - global_position
	var flat_to := to_victim.slide(Vector3.UP)
	if flat_to.length_squared() > 0.01:
		var target_yaw := atan2(-flat_to.x, -flat_to.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-5.0 * dt))
		facing = Basis(Vector3.UP, rotation.y) * Vector3.FORWARD

	match state:
		State.DRIFT, State.COOLDOWN:
			if _drift_timer <= 0.0 or global_position.distance_to(goal) < 3.0:
				_pick_goal(victim)
			_fly(dt, goal, CRUISE_SPEED * difficulty.move_scale)
			if state == State.COOLDOWN and cooldown <= 0.0:
				state = State.DRIFT
			if state == State.DRIFT and cooldown <= 0.0 and _check_los(victim) and _check_los(victim, true):
				state = State.CHARGE
				timer = maxf(CHARGE_TIME * difficulty.windup_scale, CHARGE_MIN)
				threat_label = "VOLLEY"
				threat_urgent = true
				_set_prong_glow(3.4)
				if fx:
					fx.audio.spatial("volley", global_position, -13, &"Enemies", 1.25)
		State.CHARGE:
			timer -= dt
			_fly(dt, global_position + Vector3.UP * sin(elapsed * 3.0) * 0.4, 2.2)
			if timer <= 0.0:
				state = State.FIRE
				_begin_fire(victim, fx)
		State.FIRE:
			_fly(dt, global_position, 1.8)
			_stream_cd -= dt
			if _shots_left > 0 and _stream_cd <= 0.0:
				_fire_stream_shot(victim, fx)
				_shots_left -= 1
				_stream_cd = STREAM_GAP
			if _shots_left <= 0:
				state = State.COOLDOWN
				cooldown = COOLDOWN_TIME * difficulty.cooldown_scale * _rng.randf_range(0.85, 1.15)
				threat_label = ""
				threat_urgent = false
				_set_prong_glow(1.6)
				_pick_goal(victim)

	var spin_rate := 10.5 if state == State.CHARGE or state == State.FIRE else 2.0
	_spin += dt * spin_rate
	_ring_node.rotation.z = PI * 0.25 + sin(elapsed * 1.4) * 0.16
	for i in _prongs.size():
		var angle := _spin + TAU * float(i) / 3.0
		var r := 0.88 if state == State.CHARGE else 1.15
		_prongs[i].position = Vector3(cos(angle) * r, sin(angle) * r, -0.35)

func _begin_fire(victim: Walker, fx: Effects) -> void:
	if volley_pool == null:
		return
	var origin := global_position + facing * 0.8
	var aim := origin.direction_to(victim.chest())
	var dmg := scaled_damage(BOLT_DAMAGE)
	match _pattern % 4:
		0, 2:
			# Leave one lane open beside the center shot. At the target,
			# the two bolts around the gap are at least 3.2 m apart.
			var side := aim.cross(Vector3.UP).normalized()
			if side.is_zero_approx():
				side = Vector3.RIGHT
			var gap := 1 if entity_id % 2 == 0 else -1
			if _pattern % 4 == 2:
				gap = -gap
			var spacing := clampf(origin.distance_to(victim.chest()) * 0.085, 1.6, 2.4)
			for lane in range(-3, 4):
				if lane != gap:
					var at := victim.chest() + side * lane * spacing
					volley_pool.fire_bolt(origin, origin.direction_to(at) * FAN_SPEED, dmg, 0.44)
			if fx:
				fx.audio.spatial("shot", origin, -11, &"Enemies", 1.15)
			_shots_left = 0
		1:
			_shots_left = STREAM_COUNT
			_stream_cd = 0.0
		3:
			volley_pool.launch_ring(origin, aim, 8, deg_to_rad(13.0), RING_SPEED, dmg)
			if fx:
				fx.audio.spatial("shot", origin, -11, &"Enemies", 0.92)
			_shots_left = 0
	_pattern += 1

func _fire_stream_shot(victim: Walker, fx: Effects) -> void:
	if volley_pool == null:
		return
	var origin := global_position + facing * 0.8
	var dist := origin.distance_to(victim.chest())
	# Alternate direct and leading shots. Continuing down one lane is risky,
	# but the lead is capped so a turn or a dash can still beat the stream.
	var target := victim.chest()
	if _shots_left % 2 == 1:
		if difficulty.punishes_retreat:
			target = _intercept(origin, target, victim.velocity.slide(Vector3.UP).limit_length(FULL_LEAD_SPEED))
		else:
			var lead_t := minf(dist / STREAM_SPEED, 0.60 * difficulty.move_scale)
			target += victim.velocity.slide(Vector3.UP).limit_length(16.0) * lead_t
	var aim := origin.direction_to(target)
	volley_pool.fire_bolt(origin, aim * STREAM_SPEED, scaled_damage(BOLT_DAMAGE), 0.44, 4.2)
	if fx:
		fx.audio.spatial("shot", origin, -13, &"Enemies", 1.32)

# Where a bolt meets a player who holds this course. A few passes settle the
# flight time, which grows as the player runs away.
func _intercept(origin: Vector3, from: Vector3, course: Vector3) -> Vector3:
	var speed: float = STREAM_SPEED * volley_pool.haste
	var at := from
	for i in 6:
		at = from + course * minf(origin.distance_to(at) / speed, FULL_LEAD_TIME)
	return at

func _pick_goal(victim: Walker) -> void:
	_drift_timer = _rng.randf_range(2.2, 3.6)
	var center := victim.global_position
	var from_victim := (global_position - center).slide(Vector3.UP)
	var base_angle := atan2(from_victim.x, from_victim.z) if from_victim.length_squared() > 0.1 else _rng.randf_range(0.0, TAU)
	var angle := base_angle + _orbit_dir * _rng.randf_range(0.55, 1.15)
	var dist := _rng.randf_range(ORBIT_NEAR, ORBIT_FAR)
	var alt := flight_base(center.y) + _rng.randf_range(LOW_ALTITUDE, HIGH_ALTITUDE)
	var candidate := Vector3(center.x + sin(angle) * dist, alt, center.z + cos(angle) * dist)
	goal = _clamp_envelope(candidate)
	if _rng.randf() < 0.25:
		_orbit_dir = -_orbit_dir

func _fly(dt: float, target: Vector3, speed: float) -> void:
	var offset := target - global_position
	var dist := offset.length()
	var desired := Vector3.ZERO
	if dist > 0.05:
		desired = offset / dist * minf(speed, dist * 1.8)
	_feeler_cd -= dt
	if _feeler_cd <= 0.0:
		_feeler_cd = 0.05
		var space := get_world_3d().direct_space_state
		var heading := Basis(Vector3.UP, rotation.y)
		var push := Vector3.ZERO
		for feeler in _feelers:
			var hit := Kit.ray(space, global_position, global_position + heading * feeler * FEELER, 1)
			if not hit.is_empty():
				var closeness := 1.0 - global_position.distance_to(hit.position) / FEELER
				push += (hit.normal as Vector3) * closeness * CRUISE_SPEED * 1.6
		_feeler_push = push
	velocity = velocity.move_toward(desired + _feeler_push, (ACCELERATION + _feeler_push.length() * 2.0) * dt)
	var col := move_and_collide(velocity * dt)
	if col:
		var n := col.get_normal()
		velocity = velocity.slide(n)
		move_and_collide(col.get_remainder().slide(n))
	global_position = _clamp_envelope(global_position)

func _clamp_envelope(point: Vector3) -> Vector3:
	point = inside_arena(point, INSET)
	var floor_y := arena_bounds.position.y
	point.y = clampf(point.y, floor_y + LOW_ALTITUDE, flight_ceiling(HIGH_ALTITUDE))
	return point

func animate_puppet(dt: float) -> void:
	var spin_rate := 10.5 if threat_urgent else 2.0
	_spin += dt * spin_rate
	_ring_node.rotation.z = PI * 0.25 + sin(elapsed * 1.4) * 0.16
	var r := 0.88 if threat_urgent else 1.15
	for i in _prongs.size():
		var angle := _spin + TAU * float(i) / 3.0
		_prongs[i].position = Vector3(cos(angle) * r, sin(angle) * r, -0.35)
	_set_prong_glow(3.4 if threat_urgent else 1.6)
