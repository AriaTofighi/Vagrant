extends "res://combat/enemies/strider.gd"

# The Agent of the Beat. A towering Strider that charges through anything on
# its patch. Up close it stomps, and it fires a fan at anyone it cannot reach.
# Below half health it follows every charge with a second one, aimed from where
# it stops. Each Agent that falls before it adds one more attack.
const Barrier = preload("res://combat/barrier.gd")
const SIZE := 1.65
const SECOND_WINDUP := 0.55
const ENRAGED_SPEED := 1.2
const STOMP_RANGE := 9.0
const STOMP_WINDUP := 0.62
const STOMP_REST := 4.0
const VOLLEY_NEAR := 20.0
const VOLLEY_WINDUP := 0.75
const VOLLEY_REST := 5.0
const VOLLEY_SPEED := 23.0
enum Move { NONE, STOMP, VOLLEY }

var breakables: Array = []
var move := Move.NONE
var _move_left := 0.0
var _move_total := 1.0
var _stomp_rest := 0.0
var _volley_rest := 0.0
var _followed := false
var _beacons: Array[MeshInstance3D] = []
var _tell: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 7500
	marker_height = 3.4 * SIZE
	chase_clearance = 1.6
	hunts_air = true
	lunge_speed = 44.0
	lunge_damage = 30
	lunge_range = 30.0
	lunge_reach = 36.0
	lunge_windup = 0.95
	lunge_recovery = 1.5
	lunge_cooldown = 1.1
	air_rise = 16.0
	for body: Node in [self, core]:
		for part in body.get_children():
			if part is CollisionShape3D:
				part.position *= SIZE
				(part.shape as BoxShape3D).size *= SIZE
	# Two alternating lamps on the shoulders read as a patrol beacon.
	for side: float in [-1.0, 1.0]:
		var lamp := Kit.box(shell, Vector3(side * 0.46, 2.72, 0.0), Vector3(0.30, 0.16, 0.30), Kit.CORAL)
		lamp.material_override = Kit.material(Kit.CORAL, 3.0).duplicate()
		_beacons.append(lamp)
	_tell = ground_ring()

func _reset_state() -> void:
	_followed = false
	_end_move()
	_stomp_rest = 1.0
	_volley_rest = 2.5
	super()

func _stand_down() -> void:
	_end_move()
	super()

func _on_defeated() -> void:
	_end_move()
	super()

func stance(height: float) -> void:
	shell.scale = Vector3(SIZE, SIZE * height, SIZE)
	core.position.y = CORE_HEIGHT * SIZE * height
	_torso.position.y = BODY_CENTER * SIZE * height
	(_torso.shape as BoxShape3D).size.y = BODY_SIZE.y * SIZE * height

func chase_speed() -> float:
	return super() * (ENRAGED_SPEED if enraged else 1.0)

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_stomp_rest = maxf(0.0, _stomp_rest - dt)
	_volley_rest = maxf(0.0, _volley_rest - dt)
	var before := state
	if move != Move.NONE:
		_advance_move(dt, victim, fx)
	elif state != State.CHASE or not is_on_floor() or not _start_move(victim, fx):
		super(dt, victim, fx)
		if state == State.LUNGE:
			_break_through(fx)
	if state == State.CHASE:
		_followed = false
	if before == State.LUNGE and state != State.LUNGE:
		_after_charge(victim, fx)
	var rate := 9.0 if enraged else 4.5
	for i in _beacons.size():
		var lit := (int(elapsed * rate) + i) % 2 == 0
		(_beacons[i].material_override as StandardMaterial3D).emission_energy_multiplier = 5.0 if lit else 0.3

# --- Stomp and volley ----------------------------------------------------

func _start_move(victim: Walker, fx: Effects) -> bool:
	var offset := victim.position - position
	var distance := offset.slide(Vector3.UP).length()
	var next := Move.NONE
	if _stomp_rest <= 0.0 and distance < STOMP_RANGE and offset.y < 4.0:
		next = Move.STOMP
	elif _volley_rest <= 0.0 and (distance > VOLLEY_NEAR or offset.y > air_rise) and distance < 70.0 \
			and cover_line_clear(_mouth(), victim.chest()):
		next = Move.VOLLEY
	if next == Move.NONE or (director and not director.request_token(self, "CONSTABLE_MOVE")):
		return false
	move = next
	_move_total = maxf(0.45, (STOMP_WINDUP if move == Move.STOMP else VOLLEY_WINDUP) * difficulty.windup_scale)
	_move_left = _move_total
	threat_label = "STOMP" if move == Move.STOMP else "VOLLEY"
	threat_urgent = true
	stance(CROUCH)
	_set_edges(3.4)
	_audio(fx, "lock", -6, 0.8 if move == Move.STOMP else 1.3)
	return true

func _advance_move(dt: float, victim: Walker, fx: Effects) -> void:
	velocity = Vector3(0, velocity.y - GRAVITY * dt, 0)
	move_and_slide()
	_keep_inside()
	facing = _flat(victim.position - position)
	_face(dt, fx)
	_move_left -= dt
	if move == Move.STOMP:
		var t := 1.0 - _move_left / _move_total
		place_ring(_tell, position, lerpf(7.0, 2.2, t))
	if _move_left > 0.0:
		return
	if move == Move.STOMP:
		_stomp_rest = STOMP_REST * difficulty.cooldown_scale
		_shockwave(fx, 22.0)
	else:
		_volley_rest = VOLLEY_REST * difficulty.cooldown_scale
		_volley(victim, 9 if enraged else 7)
		_audio(fx, "volley", -6, 0.8)
	_end_move()

func _end_move() -> void:
	if move != Move.NONE:
		if director:
			director.release_token(self)
		threat_label = ""
		threat_urgent = false
		stance(1.0)
		_set_edges(1.7)
	move = Move.NONE
	_move_left = 0.0
	if _tell:
		_tell.hide()

func _mouth() -> Vector3:
	return position + Vector3.UP * CORE_HEIGHT * SIZE

func _volley(victim: Walker, count: int) -> void:
	if volley_pool:
		var from := _mouth()
		var flight := from.distance_to(victim.chest()) / VOLLEY_SPEED
		var aim := victim.chest() + victim.velocity * minf(flight, 0.6) * 0.5
		volley_pool.launch_fan(from, from.direction_to(aim), count, deg_to_rad(64.0), VOLLEY_SPEED, scaled_damage(12))

func _shockwave(fx: Effects, reach: float) -> void:
	if hazards:
		hazards.spawn_shockwave(position, reach, 20.0, 1.4, 1.15, scaled_damage(20))
	_audio(fx, "stomp", -3, 0.8)
	_audio(fx, "blast", -8, 0.9)

# --- Charge --------------------------------------------------------------

# The first attack gained turns the end of a charge into a shockwave. The
# second adds a burst in every direction.
func _after_charge(victim: Walker, fx: Effects) -> void:
	if gains >= 1:
		_shockwave(fx, 17.0)
	if gains >= 2 and volley_pool:
		for i in 14:
			var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 14.0)
			volley_pool.fire_bolt(position + Vector3.UP * 1.3, out * 17.0, scaled_damage(12))
	if victim and fx:
		fx.dust.scuff(position, Vector3.UP, facing * 12.0, 8)

func _break_through(fx: Effects) -> void:
	for block: Barrier in breakables:
		if block.standing() and (block.position - position).slide(Vector3.UP).length() < 5.0:
			block.smash(fx)

# Breakable blocks neither hide the player from a charge nor stop one.
func cover_line_clear(from: Vector3, to: Vector3) -> bool:
	var hit := Kit.ray(get_world_3d().direct_space_state, from, to, 1)
	return hit.is_empty() or hit.collider is Barrier

func _lunge_run(direction: Vector3, limit: float) -> float:
	var all := obstacles
	obstacles = all.duplicate()
	for block: Barrier in breakables:
		obstacles.erase(block.footprint)
	var run := super(direction, limit)
	obstacles = all
	return run

func _chain_lunge(victim: Walker, fx: Effects) -> bool:
	if not enraged or _followed or not victim or victim.health <= 0:
		return false
	_followed = true
	airborne_lunge = victim.position.y - position.y >= LUNGE_RISE
	velocity = Vector3.ZERO
	var toward := _flat(victim.position - position)
	lunge_dir = toward
	lunge_dist = _lunge_run(toward, lunge_reach)
	_begin_windup(victim, fx, SECOND_WINDUP * difficulty.windup_scale)
	return true

func _check_hit() -> void:
	if _tagged:
		return
	for candidate in _players:
		if candidate.health <= 0:
			continue
		var reach := (candidate.position - position).slide(Vector3.UP).length()
		if reach < HIT_RADIUS * SIZE * 0.9 and absf(candidate.chest().y - (position.y + BODY_CENTER * SIZE)) < HIT_HEIGHT * SIZE:
			_tagged = true
			incoming.emit(candidate, scaled_damage(lunge_damage))
			return
