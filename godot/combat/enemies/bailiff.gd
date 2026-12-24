extends "res://combat/enemies/strider.gd"

# A tall Strider that repossesses people. It draws a line, then throws a chain
# down it. Whoever the chain catches is hauled in and stomped on, so break the
# line before it locks. Below half health, a miss is followed by a second chain.
const SIZE := 1.55
const CHAIN_WINDUP := 0.85
const SECOND_WINDUP := 0.45
const CHAIN_REST := 4.2
const CHAIN_NEAR := 12.0
const CHAIN_REACH := 58.0
const CHAIN_TURN := 75.0
const CHAIN_WIDTH := 0.75
# Shorter than a Strider's lock, or the chain misses anyone who keeps walking.
const CHAIN_LOCK := 0.35
const CHAIN_DAMAGE := 12
const HAUL := 40.0
const STOMP_RANGE := 9.0
const STOMP_WINDUP := 0.70
const STOMP_REST := 3.0

var chains := 0
var caught := 0
var aiming := 0.0
var stomping := 0.0
var chain_dir := Vector3.FORWARD
var _aim_total := 1.0
var _chain_rest := 0.0
var _stomp_rest := 0.0
var _again := false
var _line: MeshInstance3D
var _tell: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 4800
	marker_height = 3.4 * SIZE
	chase_clearance = 1.5
	hunts_air = true
	lunge_speed = 40.0
	lunge_damage = 24
	lunge_range = 15.0
	lunge_reach = 22.0
	lunge_cooldown = 3.4
	grow(SIZE, get_children() + core.get_children())
	_line = Kit.rod(self, Kit.CORAL, 2.6)
	_line.top_level = true
	_tell = ground_ring()

func _reset_state() -> void:
	_end_chain()
	_end_stomp()
	_chain_rest = 1.8
	_stomp_rest = 0.0
	_again = false
	super()

func _stand_down() -> void:
	_end_chain()
	_end_stomp()
	super()

func _on_defeated() -> void:
	_end_chain()
	_end_stomp()
	super()

func hand() -> Vector3:
	return position + Vector3.UP * 2.5 * SIZE

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_chain_rest = maxf(0.0, _chain_rest - dt)
	_stomp_rest = maxf(0.0, _stomp_rest - dt)
	if aiming > 0.0:
		_aim_chain(dt, victim, fx)
		return
	if stomping > 0.0:
		_stomp(dt, fx)
		return
	if state == State.CHASE and is_on_floor():
		var offset := victim.position - position
		var distance := offset.slide(Vector3.UP).length()
		if _stomp_rest <= 0.0 and distance < STOMP_RANGE and offset.y < 6.0 and _ask("BAILIFF_STOMP"):
			stomping = maxf(0.45, STOMP_WINDUP * difficulty.windup_scale)
			_begin("STOMP", fx, 0.8)
			return
		if _chain_rest <= 0.0 and distance > CHAIN_NEAR and hand().distance_to(victim.chest()) < CHAIN_REACH \
				and cover_line_clear(hand(), victim.chest()) and _ask("BAILIFF_CHAIN"):
			_start_chain(victim, CHAIN_WINDUP, fx)
			return
	super(dt, victim, fx)

func _ask(kind: String) -> bool:
	return director == null or director.request_token(self, kind)

func _begin(label: String, fx: Effects, pitch: float) -> void:
	threat_label = label
	threat_urgent = true
	stance(CROUCH)
	_set_edges(3.4)
	_audio(fx, "lock", -6, pitch)

func _rest_feet(dt: float) -> void:
	velocity = Vector3(0, velocity.y - GRAVITY * dt, 0)
	move_and_slide()
	_keep_inside()

# --- Chain ---------------------------------------------------------------

func _start_chain(victim: Walker, length: float, fx: Effects) -> void:
	_aim_total = maxf(0.4, length * difficulty.windup_scale)
	aiming = _aim_total
	chain_dir = hand().direction_to(victim.chest())
	_begin("CHAIN", fx, 1.05)

func _aim_chain(dt: float, victim: Walker, fx: Effects) -> void:
	_rest_feet(dt)
	aiming = maxf(0.0, aiming - dt)
	var locked := aiming < _aim_total * CHAIN_LOCK
	if not locked:
		# Lead a little, and never turn faster than a dash can beat.
		var goal := hand().direction_to(victim.chest() + victim.velocity * 0.12)
		var angle := chain_dir.angle_to(goal)
		if angle > 0.0001:
			chain_dir = chain_dir.slerp(goal, minf(1.0, deg_to_rad(CHAIN_TURN) * dt / angle)).normalized()
	facing = _flat(chain_dir)
	_face(dt, fx)
	var from := hand()
	var stop := _chain_end(from)
	Kit.span(_line, from, stop, 0.20 if locked else 0.09)
	if aiming > 0.0:
		return
	_end_chain()
	chains += 1
	_chain_rest = CHAIN_REST * difficulty.cooldown_scale * (0.7 if enraged else 1.0)
	_audio(fx, "dash", -6, 0.75)
	if hazards:
		hazards.spawn_beam(from, stop, 0.35, 0.42)
	if _throw(from, stop):
		caught += 1
		_stomp_rest = 0.0
		_again = false
	elif enraged and not _again and victim.health > 0:
		_again = true
		_start_chain(victim, SECOND_WINDUP, fx)
		return
	else:
		_again = false

func _chain_end(from: Vector3) -> Vector3:
	var end := from + chain_dir * CHAIN_REACH
	return Kit.ray(get_world_3d().direct_space_state, from, end, 1).get("position", end)

func _throw(from: Vector3, stop: Vector3) -> bool:
	for candidate in _players:
		if candidate.health <= 0:
			continue
		var near := Geometry3D.get_closest_point_to_segment(candidate.chest(), from, stop)
		if near.distance_to(candidate.chest()) > CHAIN_WIDTH + 0.4:
			continue
		# A shield or a fresh hit protects from the pull as well.
		if candidate.protection <= 0.0:
			candidate.yank((position + facing * 4.0 - candidate.position).normalized() * HAUL + Vector3.UP * 5.0)
		incoming.emit(candidate, scaled_damage(CHAIN_DAMAGE))
		return true
	return false

func _end_chain() -> void:
	if aiming > 0.0 or threat_label == "CHAIN":
		if director:
			director.release_token(self)
		threat_label = ""
		threat_urgent = false
		stance(1.0)
		_set_edges(1.7)
	aiming = 0.0
	if _line:
		_line.hide()

# --- Stomp ---------------------------------------------------------------

func _stomp(dt: float, fx: Effects) -> void:
	_rest_feet(dt)
	stomping = maxf(0.0, stomping - dt)
	place_ring(_tell, position, lerpf(2.4, 7.0, stomping / STOMP_WINDUP))
	if stomping > 0.0:
		return
	_end_stomp()
	_stomp_rest = STOMP_REST * difficulty.cooldown_scale
	if hazards:
		hazards.spawn_shockwave(position, 20.0, 20.0, 1.4, 1.15, scaled_damage(20))
	_audio(fx, "stomp", -3, 0.8)
	_audio(fx, "blast", -8, 0.9)

func _end_stomp() -> void:
	if stomping > 0.0 or threat_label == "STOMP":
		if director:
			director.release_token(self)
		threat_label = ""
		threat_urgent = false
		stance(1.0)
		_set_edges(1.7)
	stomping = 0.0
	if _tell:
		_tell.hide()
