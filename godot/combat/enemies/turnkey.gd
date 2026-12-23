extends "res://combat/enemies/warden.gd"

# The Agent of the Cells. A huge Warden that holds the block and makes you come
# around the shield. It slams, counts heads with a ring of bolts, and lobs
# mortars at anyone who stays away. Below half health each slam echoes. The
# first attack it gains leaves the floor burning, the second a mortar barrage.
const SIZE := 1.5
const COUNT_WINDUP := 0.85
const COUNT_REST := 5.0
const COUNT_NEAR := 9.0
const COUNT_FAR := 46.0
const COUNT_BOLTS := 20
const ECHO := 0.6

var counting := 0.0
var _count_total := 1.0
var _count_rest := 0.0
var _echo_left := -1.0
var _echo_at := Vector3.ZERO
var _tell: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 4800
	marker_height = 4.2 * SIZE
	chase_clearance = 2.4
	for part: CollisionShape3D in [_torso, _back_core, _crown_core]:
		part.position *= SIZE
		(part.shape as BoxShape3D).size *= SIZE
	_tell = ground_ring()

func _reset_state() -> void:
	_end_count()
	_count_rest = 2.0
	_echo_left = -1.0
	super()

func _stand_down() -> void:
	_end_count()
	_echo_left = -1.0
	super()

func _on_defeated() -> void:
	_end_count()
	super()

func _pose(height: float, raise: float, aim: float) -> void:
	super(height, raise, aim)
	shell.scale = Vector3(SIZE, SIZE * height, SIZE)
	for part: CollisionShape3D in [_torso, _back_core, _crown_core]:
		part.position.y *= SIZE
		(part.shape as BoxShape3D).size.y *= SIZE

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_count_rest = maxf(0.0, _count_rest - dt)
	if _echo_left >= 0.0:
		_echo_left -= dt
		if _echo_left < 0.0 and hazards:
			hazards.spawn_shockwave(_echo_at, 26.0, 19.0 / difficulty.windup_scale, 1.4, 1.15, scaled_damage(22))
			_audio(fx, "stomp", -5, 0.75)
	if counting > 0.0:
		_count(dt, fx)
		return
	if state == State.ADVANCE and _count_rest <= 0.0 and is_on_floor():
		var distance := (victim.position - position).slide(Vector3.UP).length()
		if distance > COUNT_NEAR and distance < COUNT_FAR \
				and (director == null or director.request_token(self, "TURNKEY_COUNT")):
			_count_total = maxf(0.6, COUNT_WINDUP * difficulty.windup_scale)
			counting = _count_total
			threat_label = "HEAD COUNT"
			threat_urgent = true
			_audio(fx, "lock", -5, 0.9)
			return
	super(dt, victim, fx)

# A ring of bolts at chest height. Jump it, slide under it or find a gap.
func _count(dt: float, fx: Effects) -> void:
	_walk(dt, 0.0, fx)
	counting = maxf(0.0, counting - dt)
	var t := 1.0 - counting / _count_total
	_pose(1.0, t * 0.5, 0.0)
	place_ring(_tell, position + Vector3.UP * 1.3, lerpf(1.6, 3.6, t))
	if counting > 0.0:
		return
	if volley_pool:
		for i in COUNT_BOLTS:
			var out := facing.rotated(Vector3.UP, TAU * i / COUNT_BOLTS)
			volley_pool.fire_bolt(position + Vector3.UP * 1.3 + out * 2.2, out * 15.0, scaled_damage(13))
	_audio(fx, "volley", -6, 0.7)
	if director:
		director.release_token(self)
	_count_rest = COUNT_REST * difficulty.cooldown_scale
	_end_count()

func _end_count() -> void:
	counting = 0.0
	threat_label = ""
	threat_urgent = false
	if _tell:
		_tell.hide()

func _slam(fx: Effects) -> void:
	super(fx)
	if enraged:
		_echo_left = ECHO
		_echo_at = position
	if gains >= 1 and hazards:
		hazards.spawn_burn(position, 4.5, 15.0, 3.6, scaled_damage(14))

func _fire_mortar(victim: Walker, fx: Effects) -> void:
	super(victim, fx)
	if gains < 2 or not hazards:
		return
	var across := (victim.position - position).slide(Vector3.UP).normalized().cross(Vector3.UP)
	for side: float in [-1.0, 1.0]:
		var landing := inside_arena(victim.position + across * side * 8.5, 1.0)
		var under := Kit.ray(get_world_3d().direct_space_state, landing + Vector3.UP * 8.0, landing + Vector3.DOWN * 30.0, 1)
		if not under.is_empty():
			landing.y = under.position.y
		hazards.spawn_mortar(position + Vector3.UP * 3.4 * SIZE, landing, MORTAR_FLIGHT + 0.22, MORTAR_RADIUS, scaled_damage(18))
