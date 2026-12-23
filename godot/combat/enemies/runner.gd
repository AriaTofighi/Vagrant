extends "res://combat/enemies/strider.gd"

# The Agent of the Long Yard. A tall Strider that never runs behind you. It
# jumps to where you are going, throws a fan of bolts at the top of the arc and
# comes down on the marked ring. The first attack it gains sends a shockwave
# out from each landing, and the second jumps again straight away.
const SIZE := 1.45
const VAULT_WINDUP := 0.62
const SECOND_WINDUP := 0.34
const VAULT_REST := 2.6
const VAULT_NEAR := 11.0
const VAULT_REACH := 52.0
const VAULT_SPEED := 40.0
const VAULT_CLEAR := 3.5
const CEILING := 16.0
const LAND_RADIUS := 5.0
const LAND_DAMAGE := 26
const ESCAPE_TIME := 1.4

var vaults := 0
var winding := 0.0
var landing := Vector3.ZERO
var _wind_total := 1.0
var _vault_rest := 0.0
var _vaulting := false
var _thrown := false
var _again := false
var _escape_left := 0.0
var _escape_dir := Vector3.ZERO
var _ring: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 4600
	marker_height = 3.4 * SIZE
	chase_clearance = 1.4
	hunts_air = true
	lunge_speed = 42.0
	lunge_damage = 24
	lunge_range = 18.0
	lunge_reach = 24.0
	lunge_cooldown = 2.6
	air_rise = 13.0
	for body: Node in [self, core]:
		for part in body.get_children():
			if part is CollisionShape3D:
				part.position *= SIZE
				(part.shape as BoxShape3D).size *= SIZE
	# Streamers, so its path reads across the whole yard.
	for side: float in [-1.0, 1.0]:
		var tail := Kit.box(shell, Vector3(side * 0.34, 2.2, 0.95), Vector3(0.10, 0.16, 1.7), Kit.CORAL, 2.2)
		tail.rotation.x = 0.22
	_ring = ground_ring()

func _reset_state() -> void:
	_end_vault()
	vaults = 0
	_vault_rest = 1.0
	_again = false
	_escape_left = 0.0
	super()

func _stand_down() -> void:
	_end_vault()
	super()

func _on_defeated() -> void:
	_end_vault()
	super()

func stance(height: float) -> void:
	shell.scale = Vector3(SIZE, SIZE * height, SIZE)
	core.position.y = CORE_HEIGHT * SIZE * height
	_torso.position.y = BODY_CENTER * SIZE * height
	(_torso.shape as BoxShape3D).size.y = BODY_SIZE.y * SIZE * height

func chase_speed() -> float:
	return super() * 1.15

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_vault_rest = maxf(0.0, _vault_rest - dt)
	if winding > 0.0:
		_wind(dt, victim, fx)
		return
	if _escape_left > 0.0:
		_leave_cover(dt, fx)
		return
	if state == State.CHASE and is_on_floor() and (_again or _vault_rest <= 0.0) and _start_vault(victim, fx):
		return
	var airborne := _vaulting
	super(dt, victim, fx)
	if not airborne:
		return
	if not _thrown and velocity.y < 3.0:
		_thrown = true
		_throw(victim, fx)
	if state != State.LEAP:
		_land(fx)

# --- Vault ---------------------------------------------------------------

func _start_vault(victim: Walker, fx: Effects) -> bool:
	var offset := victim.position - position
	var distance := offset.slide(Vector3.UP).length()
	if not _again and distance < VAULT_NEAR and absf(offset.y) < 4.0:
		return false
	# Something overhead would stop the jump, so step out from under it first.
	if _covered(position):
		if offset.y > 4.0 or distance > VAULT_NEAR:
			_escape_dir = _way_out()
			_escape_left = ESCAPE_TIME if _escape_dir != Vector3.ZERO else 0.0
		return _escape_left > 0.0
	if director and not director.request_token(self, "RUNNER_VAULT"):
		return false
	_wind_total = maxf(0.3, (SECOND_WINDUP if _again else VAULT_WINDUP) * difficulty.windup_scale)
	_again = false
	winding = _wind_total
	threat_label = "VAULT"
	threat_urgent = true
	stance(CROUCH)
	_set_edges(3.4)
	_audio(fx, "lock", -6, 1.35)
	_pick_landing(victim)
	return true

# Come down ahead of the player, on whatever they are above.
func _pick_landing(victim: Walker) -> void:
	var lead := victim.velocity.slide(Vector3.UP).limit_length(38.0) * 0.95
	var goal := inside_arena(victim.position + lead, 4.0)
	var run := (goal - position).slide(Vector3.UP).limit_length(VAULT_REACH)
	goal = position + run
	goal.y = victim.position.y
	var under := Kit.ray(get_world_3d().direct_space_state, goal + Vector3.UP * 2.0, goal + Vector3.DOWN * 60.0, 1)
	if not under.is_empty() and under.normal.y > 0.6:
		landing = under.position
	else:
		landing = Vector3(goal.x, position.y, goal.z)

func _covered(at: Vector3) -> bool:
	return not Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * 3.0, at + Vector3.UP * CEILING, 1).is_empty()

func _way_out() -> Vector3:
	for reach: float in [10.0, 16.0, 22.0]:
		for i in 8:
			var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
			var spot := position + out * reach
			if inside_arena(spot, 2.0).is_equal_approx(spot) and not _covered(spot) \
					and cover_line_clear(position + Vector3.UP * 3.2, spot + Vector3.UP * 3.2):
				return out
	return Vector3.ZERO

func _leave_cover(dt: float, fx: Effects) -> void:
	_escape_left -= dt
	facing = _escape_dir
	velocity = Vector3(facing.x * chase_speed(), velocity.y - GRAVITY * dt, facing.z * chase_speed())
	move_and_slide()
	_keep_inside()
	_face(dt, fx)
	_animate(dt)
	if not _covered(position):
		_escape_left = 0.0

func _wind(dt: float, victim: Walker, fx: Effects) -> void:
	velocity = Vector3(0, velocity.y - GRAVITY * dt, 0)
	move_and_slide()
	winding = maxf(0.0, winding - dt)
	# The mark follows until the last stretch, then stays put.
	if winding > _wind_total * LOCK_SHARE:
		_pick_landing(victim)
	facing = _flat(landing - position)
	_face(dt, fx)
	place_ring(_ring, landing, LAND_RADIUS * lerpf(1.0, 1.5, winding / _wind_total))
	if winding > 0.0:
		return
	if director:
		director.release_token(self)
	stance(1.0)
	_set_edges(5.0)
	var rise := landing.y - position.y
	var run := (landing - position).slide(Vector3.UP)
	# Fast and flat over a short gap, higher over a long one.
	var apex := maxf(VAULT_CLEAR, rise + VAULT_CLEAR)
	apex = maxf(apex, GRAVITY * pow(run.length() / VAULT_SPEED, 2.0) / 8.0)
	var up := sqrt(2.0 * GRAVITY * apex)
	var flight := (up + sqrt(maxf(0.0, up * up - 2.0 * GRAVITY * rise))) / GRAVITY
	velocity = run / flight + Vector3.UP * up
	state = State.LEAP
	_air_time = 0.0
	_vaulting = true
	_thrown = false
	vaults += 1
	_audio(fx, "jump", -4, 0.8)
	_audio(fx, "dash", -9, 1.0)

func _throw(victim: Walker, fx: Effects) -> void:
	if not volley_pool:
		return
	var from := position + Vector3.UP * CORE_HEIGHT * SIZE
	volley_pool.launch_fan(from, from.direction_to(victim.chest() + victim.velocity * 0.3), 7 if enraged else 5,
		deg_to_rad(42.0), 23.0, scaled_damage(11))
	_audio(fx, "volley", -8, 1.2)

func _land(fx: Effects) -> void:
	_end_vault()
	_vault_rest = VAULT_REST * difficulty.cooldown_scale * (0.7 if enraged else 1.0)
	for candidate in _players:
		var offset := candidate.position - position
		if candidate.health > 0 and offset.slide(Vector3.UP).length() < LAND_RADIUS and absf(offset.y) < 2.6:
			incoming.emit(candidate, scaled_damage(LAND_DAMAGE))
	if gains >= 1 and hazards:
		hazards.spawn_shockwave(position, 18.0, 20.0, 1.4, 1.15, scaled_damage(18))
	# A second jump follows the first, never a third.
	if gains >= 2 and vaults % 2 == 1:
		_again = true
	else:
		vaults = 0
	if fx:
		_audio(fx, "stomp", -2, 0.9)
		fx.dust.scuff(position, Vector3.UP, facing * 12.0, 8)

func _end_vault() -> void:
	if winding > 0.0 and director:
		director.release_token(self)
	winding = 0.0
	_vaulting = false
	_thrown = false
	threat_label = ""
	threat_urgent = false
	if _ring:
		_ring.hide()
