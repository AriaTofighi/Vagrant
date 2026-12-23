extends "res://combat/enemies/warden.gd"

# The Agent of the Bench. A huge Warden that passes sentence from a distance.
# It works out where you will land and shells that spot, so change direction in
# the air. A roof stops its shells. The first attack it gains is a barrage that
# walks along your path, and the second leaves every landing on fire.
const SIZE := 1.45
const RULING_WINDUP := 0.7
const RULING_REST := 3.4
const RULING_NEAR := 9.0
const FALL := 45.0
const BARRAGE := 6
const BARRAGE_GAP := 0.24
const BARRAGE_REST := 9.0

# Shells already in the air that will burn where they land.
class Mark:
	var at := Vector3.ZERO
	var left := 0.0

var ruling := 0.0
var _ruling_total := 1.0
var _ruling_rest := 0.0
var _barrage_left := 0
var _barrage_next := 0.0
var _barrage_rest := 0.0
var _marks: Array[Mark] = []
var _gavel: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 4600
	marker_height = 4.2 * SIZE
	chase_clearance = 2.3
	for part: CollisionShape3D in [_torso, _back_core, _crown_core]:
		part.position *= SIZE
		(part.shape as BoxShape3D).size *= SIZE
	# Two extra tubes beside the mortar, and a bar of light across the crown.
	for side: float in [-1.0, 1.0]:
		var tube := Kit.box(shell, Vector3(side * 0.95, 3.35, 0.45), Vector3(0.42, 1.5, 0.42), Kit.STEEL)
		tube.rotation.x = -0.4
	_gavel = Kit.box(shell, Vector3(0, 3.72, -0.1), Vector3(2.2, 0.12, 0.2), Kit.CORAL, 2.4)

func _reset_state() -> void:
	_end_ruling()
	_ruling_rest = 1.6
	_barrage_left = 0
	_barrage_rest = 4.0
	_marks.clear()
	super()

func _stand_down() -> void:
	_end_ruling()
	_barrage_left = 0
	_marks.clear()
	super()

func _on_defeated() -> void:
	_end_ruling()
	_marks.clear()
	super()

func _pose(height: float, raise: float, aim: float) -> void:
	super(height, raise, aim)
	shell.scale = Vector3(SIZE, SIZE * height, SIZE)
	for part: CollisionShape3D in [_torso, _back_core, _crown_core]:
		part.position.y *= SIZE
		(part.shape as BoxShape3D).size.y *= SIZE

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_ruling_rest = maxf(0.0, _ruling_rest - dt)
	_barrage_rest = maxf(0.0, _barrage_rest - dt)
	_burn_marks(dt)
	_walk_barrage(dt, victim, fx)
	if ruling > 0.0:
		_rule(dt, victim, fx)
		return
	if state == State.ADVANCE and _ruling_rest <= 0.0 and is_on_floor():
		var distance := (victim.position - position).slide(Vector3.UP).length()
		if distance > RULING_NEAR and (director == null or director.request_token(self, "MAGISTRATE_RULING")):
			_ruling_total = maxf(0.5, RULING_WINDUP * difficulty.windup_scale)
			ruling = _ruling_total
			threat_label = "SENTENCE"
			threat_urgent = true
			_audio(fx, "lock", -5, 0.8)
			return
	super(dt, victim, fx)

func _rule(dt: float, victim: Walker, fx: Effects) -> void:
	_turn_toward((victim.position - position).slide(Vector3.UP).normalized(), dt)
	_walk(dt, 0.0, fx)
	ruling = maxf(0.0, ruling - dt)
	_pose(1.0, 0.0, 1.0 - ruling / _ruling_total)
	if ruling > 0.0:
		return
	if director:
		director.release_token(self)
	_end_ruling()
	_ruling_rest = RULING_REST * difficulty.cooldown_scale
	var spot := predict(victim, MORTAR_FLIGHT)
	_shell(spot, MORTAR_FLIGHT, fx)
	# The others cover a change of mind, so a small one is not enough.
	var along := victim.velocity.slide(Vector3.UP)
	along = along.normalized() if along.length() > 4.0 else (victim.position - position).slide(Vector3.UP).normalized()
	_shell(spot + along * 9.0, MORTAR_FLIGHT + 0.16, fx)
	_shell(spot - along * 9.0, MORTAR_FLIGHT + 0.16, fx)
	if enraged:
		var across := along.cross(Vector3.UP)
		_shell(spot + across * 9.0, MORTAR_FLIGHT + 0.32, fx)
		_shell(spot - across * 9.0, MORTAR_FLIGHT + 0.32, fx)
	if gains >= 1 and _barrage_rest <= 0.0:
		_barrage_rest = BARRAGE_REST * difficulty.cooldown_scale
		_barrage_left = BARRAGE
		_barrage_next = 0.5

# Where the player touches down, or gets to if they stay up that long.
func predict(victim: Walker, flight: float) -> Vector3:
	var time := flight
	if not victim.is_on_floor():
		var under := Kit.ray(get_world_3d().direct_space_state, victim.position + Vector3.UP * 0.2, victim.position + Vector3.DOWN * 80.0, 1)
		var height: float = victim.position.y - under.position.y if not under.is_empty() else victim.position.y
		var up := victim.velocity.y
		time = minf(flight, (up + sqrt(maxf(0.0, up * up + 2.0 * FALL * height))) / FALL)
	return victim.position + victim.velocity.slide(Vector3.UP) * time

func _shell(at: Vector3, flight: float, fx: Effects) -> void:
	if not hazards:
		return
	at = inside_arena(at, 1.0)
	# It comes from above, so whatever is on top takes it.
	var under := Kit.ray(get_world_3d().direct_space_state, Vector3(at.x, arena_bounds.end.y, at.z), Vector3(at.x, arena_bounds.position.y - 4.0, at.z), 1)
	at.y = under.position.y if not under.is_empty() else position.y
	hazards.spawn_mortar(position + Vector3.UP * 3.4 * SIZE, at, flight, MORTAR_RADIUS, scaled_damage(18))
	_audio(fx, "blast", -14)
	if gains >= 2:
		var mark := Mark.new()
		mark.at = at
		mark.left = flight
		_marks.append(mark)

func _walk_barrage(dt: float, victim: Walker, fx: Effects) -> void:
	if _barrage_left <= 0:
		return
	_barrage_next -= dt
	if _barrage_next <= 0.0:
		_barrage_left -= 1
		_barrage_next += BARRAGE_GAP
		_shell(victim.position + victim.velocity.slide(Vector3.UP) * 0.45, 1.0, fx)

func _burn_marks(dt: float) -> void:
	for mark in _marks.duplicate():
		mark.left -= dt
		if mark.left <= 0.0:
			_marks.erase(mark)
			hazards.spawn_burn(mark.at, 0.0, 4.0, 2.6, scaled_damage(10))

func _end_ruling() -> void:
	ruling = 0.0
	threat_label = ""
	threat_urgent = false

func _fire_mortar(victim: Walker, fx: Effects) -> void:
	_shell(predict(victim, MORTAR_FLIGHT), MORTAR_FLIGHT, fx)
