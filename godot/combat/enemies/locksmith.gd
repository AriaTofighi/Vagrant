extends "res://combat/enemies/warden.gd"

# A huge Warden that works like a combination lock. It marks a ring of blasts
# around you and one in the middle, and they go off in turn. Wait inside while
# the ring goes round, then leave before the last one. Below half health it
# turns the lock a second time, the other way.
const SIZE := 1.5
const DIAL_WINDUP := 0.7
const DIAL_REST := 6.0
const DIAL_RADIUS := 10.5
const DIAL_RANGE := 72.0
const TUMBLERS := 6
const TUMBLER_GAP := 0.13
const TUMBLER_SIZE := 5.2
const FIRST_FALL := 1.15
const TURNED := 1.9

var dials := 0
var dialling := 0.0
var _dial_total := 1.0
var _dial_rest := 0.0
var _second := -1.0

func _build() -> void:
	super()
	base_hp = 4700
	marker_height = 4.2 * SIZE
	chase_clearance = 2.4
	grow(SIZE, [_torso, _back_core, _crown_core])

func _reset_state() -> void:
	_end_dial()
	dials = 0
	_dial_rest = 1.6
	_second = -1.0
	super()

func _stand_down() -> void:
	_end_dial()
	_second = -1.0
	super()

func _on_defeated() -> void:
	_end_dial()
	super()

func _pose(height: float, raise: float, aim: float) -> void:
	super(height, raise, aim)
	_tall_goal = height
	for part: CollisionShape3D in [_torso, _back_core, _crown_core]:
		part.position.y *= SIZE
		(part.shape as BoxShape3D).size.y *= SIZE

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_dial_rest = maxf(0.0, _dial_rest - dt)
	if _second > 0.0:
		_second -= dt
		if _second <= 0.0:
			_turn_lock(victim, fx)
	if dialling > 0.0:
		_turn_toward((victim.position - position).slide(Vector3.UP).normalized(), dt)
		_walk(dt, 0.0, fx)
		dialling = maxf(0.0, dialling - dt)
		_pose(1.0, (1.0 - dialling / _dial_total) * 0.6, 0.0)
		if dialling <= 0.0:
			if director:
				director.release_token(self)
			_end_dial()
			_dial_rest = DIAL_REST * difficulty.cooldown_scale * (0.75 if enraged else 1.0)
			_turn_lock(victim, fx)
			if enraged:
				_second = TURNED
		return
	if state == State.ADVANCE and _dial_rest <= 0.0 and is_on_floor() and position.distance_to(victim.position) < DIAL_RANGE \
			and (director == null or director.request_token(self, "LOCKSMITH_DIAL")):
		_dial_total = maxf(0.5, DIAL_WINDUP * difficulty.windup_scale)
		dialling = _dial_total
		threat_label = "COMBINATION"
		threat_urgent = true
		_audio(fx, "lock", -5, 0.7)
		return
	super(dt, victim, fx)

func _turn_lock(victim: Walker, fx: Effects) -> void:
	if not hazards:
		return
	dials += 1
	var middle := inside_arena(victim.position + victim.velocity.slide(Vector3.UP).limit_length(18.0) * 0.4, 3.0)
	var turn := atan2(victim.position.x - position.x, victim.position.z - position.z)
	var direction := 1.0 if dials % 2 else -1.0
	for i in TUMBLERS:
		var spot := middle + Vector3.BACK.rotated(Vector3.UP, turn + direction * TAU * i / TUMBLERS) * DIAL_RADIUS
		_drop(inside_arena(spot, 1.0), FIRST_FALL + i * TUMBLER_GAP, victim)
	# The middle goes last, on whoever stayed to watch.
	_drop(middle, FIRST_FALL + TUMBLERS * TUMBLER_GAP + 0.55, victim)
	_audio(fx, "volley", -8, 0.6)

func _drop(at: Vector3, seconds: float, victim: Walker) -> Vector3:
	var from := maxf(victim.position.y, position.y) + 2.0
	var under := Kit.ray(get_world_3d().direct_space_state, Vector3(at.x, from, at.z), Vector3(at.x, arena_bounds.position.y - 4.0, at.z), 1)
	at.y = under.position.y if not under.is_empty() else position.y
	hazards.spawn_mortar(position + Vector3.UP * 3.4 * SIZE, at, seconds, TUMBLER_SIZE, scaled_damage(18))
	return at

func _end_dial() -> void:
	dialling = 0.0
	threat_label = ""
	threat_urgent = false
