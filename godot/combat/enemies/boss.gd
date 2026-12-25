extends "res://combat/enemy.gd"

# What the Agents of the three Spaces share: a body built from low-poly shapes, a
# list of attacks that take turns, and room to rest between them. A script for
# one Agent overrides the hooks at the end and says what each attack does.
#
# In a co-op run the host moves the Agent and everyone else sees a copy, which
# never thinks. A copy gets the position, the health, the phase, threat_label and
# threat_urgent, and everything sent through hazards or volley_pool. So whatever
# can hurt has to go through those two, with its warning.
const Lowpoly = preload("res://art/lowpoly.gd")

signal turned(phase: int)

# Seconds the change to a new phase takes, when nothing can hurt it.
const TURN_TIME := 1.6
const REST := 1.3

# One phase leaves the half-health guards to the hunt. With more, each share of
# its health is a phase of its own, and one hit never skips any.
var phases := 1
var phase := 1
# The attack in progress, by name, or nothing. act_left counts its windup down.
var act := ""
var act_left := 0.0
var act_total := 1.0
# Seconds since the windup ended.
var act_age := 0.0
var turning := 0.0
# Every attack used so far, for the tests, with how often.
var acts: Dictionary[String, int] = {}
var speed := 6.0
var keep := 24.0
var roam := 78.0
var turn_rate := 1.8
# How far above the floor it floats. Zero stands on it.
var float_height := 0.0
var art := Lowpoly.new(7)
var _rest := 1.5
var _last := ""
var _everyone: Array[Walker] = []
var _rng := RandomNumberGenerator.new()

var _floor_y := 0.0
var _floor_pos := Vector2.ZERO
var _floor_tick := -1

func _reset_state() -> void:
	_rng.seed = hash([entity_id, home])
	phase = 1
	turning = 0.0
	acts.clear()
	_last = ""
	_floor_tick = -1
	_end_act()
	_rest = 1.5
	facing = Vector3.BACK
	rotation.y = PI

func _stand_down() -> void:
	_end_act()

func _on_defeated() -> void:
	_end_act()

func grade() -> int:
	return Effects.Wreckage.Grade.AGENT

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	_everyone = players
	super(dt, players, fx, peaceful)
	if hp > 0 and not dormant:
		_animate(dt)

func damage(amount: int) -> bool:
	if puppet or phases == 1:
		return super(amount)
	if not open_to_harm() or turning > 0.0:
		return false
	@warning_ignore("integer_division")
	var least := maximum * (phases - phase) / phases
	if phase < phases and hp - amount <= least:
		var killed := super(maxi(0, hp - maxi(1, least)))
		phase += 1
		turning = TURN_TIME
		warded = true
		_end_act()
		_rest = 0.5
		turned.emit(phase)
		return killed
	return super(amount)

# It moves itself and never counts as standing on the floor, so the usual test
# for that would leave it on its feet.
func daze(seconds: float) -> void:
	stand_down()
	_stagger = seconds

func slay() -> bool:
	phase = phases
	turning = 0.0
	return super()

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_move(dt, victim)
	if turning > 0.0:
		turning = maxf(0.0, turning - dt)
		if turning == 0.0:
			warded = false
		return
	if act == "":
		_rest -= dt
		if _rest <= 0.0:
			_choose(victim, fx)
		return
	if act_left > 0.0:
		act_left = maxf(0.0, act_left - dt)
		_wind_up(act, 1.0 - act_left / act_total, victim, fx)
		if act_left > 0.0:
			return
		act_age = 0.0
	else:
		act_age += dt
	if _perform(act, dt, victim, fx):
		_end_act()

func _choose(victim: Walker, fx: Effects) -> void:
	var picks := _picks(victim, (victim.position - position).slide(Vector3.UP).length())
	var fresh := picks.filter(func(each: String) -> bool: return each != _last)
	if not fresh.is_empty():
		picks.assign(fresh)
	if picks.is_empty() or (director and not director.request_token(self, archetype)):
		return
	# Whatever has not been seen yet comes first.
	var unused := picks.filter(func(each: String) -> bool: return not acts.has(each))
	if not unused.is_empty():
		picks.assign(unused)
	begin(picks[_rng.randi_range(0, picks.size() - 1)], victim, fx)

# Start an attack now. Tests use it too.
func begin(id: String, victim: Walker, fx: Effects) -> void:
	act = id
	_last = id
	acts[id] = acts.get(id, 0) + 1
	act_total = maxf(0.4, _windup(id) * difficulty.windup_scale)
	act_left = act_total
	act_age = 0.0
	threat_label = _label(id)
	threat_urgent = true
	if fx:
		fx.audio.spatial("lock", middle(), -4, &"Enemies", 0.75)
	_begin(id, victim, fx)

func _end_act() -> void:
	if director:
		director.release_token(self)
	act = ""
	act_left = 0.0
	act_age = 0.0
	_rest = REST * (difficulty.cooldown_scale if difficulty else 1.0) * _rest_share()
	threat_label = ""
	threat_urgent = false
	_tidy()

# --- For the attacks -----------------------------------------------------

func floor_under(at: Vector3) -> Vector3:
	var under := Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * 0.6, at + Vector3.DOWN * 60.0, 1, false)
	return under.position if not under.is_empty() else Vector3(at.x, arena_bounds.position.y, at.z)

# Where someone will be, if they carry on as they are.
func ahead(victim: Walker, seconds: float, most := 26.0) -> Vector3:
	return inside_arena(victim.position + victim.velocity.slide(Vector3.UP).limit_length(most) * seconds, 2.0)

# Everyone still up. Aim at more than the one it is watching.
func targets() -> Array[Walker]:
	return _everyone.filter(func(each: Walker) -> bool: return is_instance_valid(each) and each.health > 0)

# Keep a comfortable distance, over any floor, and face whoever it is after.
func _move(dt: float, victim: Walker) -> void:
	var offset := (victim.position - position).slide(Vector3.UP)
	var distance := offset.length()
	if distance > 0.5:
		var step := turn_rate * dt
		rotation.y = wrapf(rotation.y + clampf(angle_difference(rotation.y, atan2(-offset.x, -offset.z)), -step, step), -PI, PI)
		facing = Vector3(-sin(rotation.y), 0, -cos(rotation.y))
	var goal := Vector3.ZERO
	var pace := speed * (0.35 if act != "" else 1.0)
	if turning > 0.0:
		pace = 0.0
	if distance > keep + 4.0:
		goal = offset.normalized() * pace
	elif distance < keep - 6.0 and distance > 0.5:
		goal = -offset.normalized() * pace * 0.6
	velocity = velocity.slide(Vector3.UP).move_toward(goal, 14.0 * dt)
	var next := inside_arena((position + velocity * dt).slide(Vector3.UP).limit_length(roam), 6.0)
	var flat_next := Vector2(next.x, next.z)
	var frame := Engine.get_physics_frames()
	if _floor_tick < 0 or frame % 4 == 0 or flat_next.distance_squared_to(_floor_pos) > 0.25:
		_floor_y = floor_under(Vector3(next.x, position.y - float_height + 2.0, next.z)).y
		_floor_pos = flat_next
		_floor_tick = frame
	next.y = move_toward(position.y, _floor_y + float_height, 13.0 * dt)
	if next.y - float_height < 2.0:
		var flat := next.slide(Vector3.UP)
		for obstacle in obstacles:
			if obstacle.has_point(flat):
				var delta := flat - obstacle.get_center()
				var clearance := obstacle.size * 0.5 - delta.abs()
				var axis := Vector3.AXIS_X if clearance.x < clearance.z else Vector3.AXIS_Z
				flat[axis] += (clearance[axis] + 0.1) * (1.0 if delta[axis] >= 0.0 else -1.0)
		next.x = flat.x
		next.z = flat.z
	position = next

# --- What an Agent overrides ---------------------------------------------
# _build() makes the body. Set base_hp, marker_height, speed, keep and phases,
# add hulls with Kit.hull(self, ...) and Kit.hull(core, ...) for the weak spot,
# then queue shapes on art and add art.body(shell) to _flash_parts.

# Attacks that make sense from here.
func _picks(_victim: Walker, _distance: float) -> Array[String]:
	return []

func _windup(_id: String) -> float:
	return 1.0

# What the HUD calls it. One or two words.
func _label(id: String) -> String:
	return id.to_upper()

func _rest_share() -> float:
	return 1.0

func _begin(_id: String, _victim: Walker, _fx: Effects) -> void:
	pass

# Every step of the windup. t goes from 0 to 1.
func _wind_up(_id: String, _t: float, _victim: Walker, _fx: Effects) -> void:
	pass

# Every step from the end of the windup. Return true when it is over.
func _perform(_id: String, _dt: float, _victim: Walker, _fx: Effects) -> bool:
	return true

# Put away anything an attack left showing.
func _tidy() -> void:
	pass

# Looks only. Runs for copies too, so use threat_urgent, phase and elapsed.
func _animate(_dt: float) -> void:
	pass
