extends "res://combat/enemy.gd"

# The Landlord. A house in a long coat, with two hands that work on their own.
# The lit windows are the weak spot. Each quarter of their health brings back
# the rule of an earlier Space, which combat/premises.gd carries out, and one
# more thing for the hands to do:
#   1  a fist, and notices thrown in three volleys
#   2  a pointing finger that spots you
#   3  a second fist after the first, and rent, which falls from above
#   4  a head count at two heights, and less time between everything
enum Act { NONE, FIST, NOTICE, POINT, RENT, COUNT }

const PHASES := 4
const TURN_TIME := 1.8
# Each quarter opens with its new attack, played this many times over. They
# cannot be hurt until it is done, and then they are wide open.
const SHOWPIECE := {2: 3, 3: 3, 4: 3}
const OPEN_TIME := 2.6
const OPEN_DAMAGE := 1.5
const SPEED := 7.0
const KEEP := 25.0
const ROAM := 58.0
const TURN_RATE := 1.7
const REST := 1.35
const FIST_WINDUP := 1.05
const FIST_FOLLOW := 0.60
const FIST_LOCK := 0.32
const FIST_RADIUS := 6.5
const FIST_DAMAGE := 28
const NOTICE_WINDUP := 0.70
const NOTICES := 3
const NOTICE_GAP := 0.34
const POINT_WINDUP := 1.25
const POINT_TURN := 46.0
const POINT_FREEZE := 0.16
const POINT_DAMAGE := 24
const POINT_RANGE := 160.0
const MARK := 6.0
const RENT_WINDUP := 0.75
const COUNT_WINDUP := 0.95
const COUNT_BOLTS := 24
const HAND_HOME: Array[Vector3] = [Vector3(-6.4, 8.0, -1.5), Vector3(6.4, 8.0, -1.5)]
const HEAD := 14.4

signal turned(phase: int)

var phase := 1
var act := Act.NONE
var act_left := 0.0
var turning := 0.0
var fist_at := Vector3.ZERO
var point_dir := Vector3.FORWARD
# Which hand is busy.
var busy := 0
# Times the opening attack of this quarter still has to land.
var encore := 0
# Seconds left with the shutters open.
var open_left := 0.0
var acts := {}
var _act_total := 1.0
var _rest := 0.0
var _last := Act.NONE
var _volleys := 0
var _next_volley := 0.0
var _follow := false
var _slam := 0.0
var _players: Array[Walker] = []
var _rng := RandomNumberGenerator.new()
var _hands: Array[Node3D] = []
var _head_bone := -1
var _nod := 0.0
var _ring: MeshInstance3D
var _line: MeshInstance3D
var _glow: StandardMaterial3D

func _build() -> void:
	base_hp = 15000
	marker_height = 18.0
	Kit.hull(self, Vector3(0, 6.4, 0), Vector3(5.4, 10.8, 4.0))
	Kit.hull(self, Vector3(0, HEAD, 0), Vector3(4.2, 3.6, 3.6))
	for side: float in [-1.0, 1.0]:
		Kit.hull(core, Vector3(0, HEAD + 0.1, side * 1.9), Vector3(2.7, 2.0, 0.7))
	_rig = EnemyRig.new(EnemyRig.model("LANDLORD", null), shell)
	# They glide.
	_rig.walks = false
	_head_bone = _rig.bone("Head")
	_glow = Kit.material(Kit.GOLD, 2.4).duplicate()
	_rig.core.material_override = _glow
	_flash_parts.append(_rig.armor)
	_core_parts.append(_rig.core)
	for side: float in [-1.0, 1.0]:
		var hand := Node3D.new()
		hand.top_level = true
		add_child(hand)
		_hands.append(hand)
		var glove := EnemyRig.new(EnemyRig.HAND, hand)
		glove.root.scale = Vector3(-side, 1, 1)
	_ring = ground_ring()
	_line = Kit.rod(self, Kit.CORAL, 2.4)
	_line.top_level = true

func _reset_state() -> void:
	_rng.seed = hash([entity_id, home])
	phase = 1
	turning = 0.0
	encore = 0
	open_left = 0.0
	acts.clear()
	_rest = 1.4
	_last = Act.NONE
	_slam = 0.0
	_follow = false
	_end_act()
	facing = Vector3.BACK
	rotation.y = PI
	for i in 2:
		_hands[i].global_position = _hand_home(i)
	_glow.emission_energy_multiplier = 2.4

func _stand_down() -> void:
	_end_act()
	_rest = 1.4

func _on_defeated() -> void:
	_end_act()

func eye() -> Vector3:
	return global_position + Vector3.UP * HEAD

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	_players = players
	super(dt, players, fx, peaceful)

# One hit never skips a quarter, so every rule gets its turn.
func damage(amount: int) -> bool:
	if puppet:
		return super(amount)
	if turning > 0.0 or encore > 0:
		return false
	if open_left > 0.0:
		amount = roundi(amount * OPEN_DAMAGE)
	var floor_hp := maximum * (PHASES - phase) / PHASES
	if phase < PHASES and hp - amount <= floor_hp:
		var killed := super(maxi(0, hp - maxi(1, floor_hp)))
		phase += 1
		turning = TURN_TIME
		open_left = 0.0
		encore = SHOWPIECE.get(phase, 0)
		warded = true
		_end_act()
		_rest = 0.9
		turned.emit(phase)
		return killed
	return super(amount)

func slay() -> bool:
	phase = PHASES
	turning = 0.0
	encore = 0
	return super()

func grade() -> int:
	return Effects.Wreckage.Grade.AGENT

func pace() -> float:
	return (0.72 if phase == PHASES else 1.0) * difficulty.cooldown_scale

func think(dt: float, victim: Walker, fx: Effects) -> void:
	_move(dt, victim)
	_pose(dt)
	if turning > 0.0:
		turning = maxf(0.0, turning - dt)
		# The lights go out and come back on.
		_glow.emission_energy_multiplier = 0.2 if turning > 0.3 and fmod(turning, 0.3) < 0.18 else 2.4 + phase
		return
	if open_left > 0.0:
		# Out of breath. The windows blaze and nothing comes back.
		open_left = maxf(0.0, open_left - dt)
		_glow.emission_energy_multiplier = lerpf(2.4 + phase, 9.0, minf(1.0, open_left))
		return
	if act == Act.NONE:
		_rest -= dt
		if _rest <= 0.0:
			if encore > 0:
				_begin({2: Act.POINT, 3: Act.RENT, 4: Act.COUNT}[phase], victim, fx)
			else:
				_choose(victim, fx)
		return
	act_left = maxf(0.0, act_left - dt)
	match act:
		Act.FIST: _fist(victim, fx)
		Act.NOTICE: _notice(dt, victim, fx)
		Act.POINT: _point(dt, victim, fx)
		Act.RENT: _rent(victim, fx)
		Act.COUNT: _count(fx)

# --- Body ----------------------------------------------------------------

func _move(dt: float, victim: Walker) -> void:
	var offset := (victim.position - position).slide(Vector3.UP)
	var distance := offset.length()
	if distance > 0.5:
		var heading := atan2(-offset.x, -offset.z)
		var step := TURN_RATE * dt
		rotation.y = wrapf(rotation.y + clampf(angle_difference(rotation.y, heading), -step, step), -PI, PI)
		facing = Vector3(-sin(rotation.y), 0, -cos(rotation.y))
	var speed := SPEED * (1.35 if phase == PHASES else 1.0) * (0.35 if act != Act.NONE else 1.0)
	var goal := Vector3.ZERO
	if distance > KEEP + 4.0:
		goal = offset.normalized() * speed
	elif distance < KEEP - 6.0 and distance > 0.5:
		goal = -offset.normalized() * speed * 0.6
	velocity = velocity.slide(Vector3.UP).move_toward(goal, 14.0 * dt)
	var next := (position + velocity * dt).slide(Vector3.UP).limit_length(ROAM)
	# They glide over the floor and through their own walls.
	var from := Vector3(next.x, arena_bounds.position.y + 10.0, next.z)
	var under := Kit.ray(get_world_3d().direct_space_state, from, from + Vector3.DOWN * 14.0, 1)
	var ground: float = under.position.y if not under.is_empty() and under.normal.y > 0.6 else position.y
	next.y = move_toward(position.y, ground, 13.0 * dt)
	position = next

func _hand_home(i: int) -> Vector3:
	return global_position + Basis(Vector3.UP, rotation.y) * (HAND_HOME[i] + Vector3.UP * sin(elapsed * 1.6 + i * 2.1) * 0.5)

func _pose(dt: float) -> void:
	_slam = maxf(0.0, _slam - dt)
	shell.position.y = 0.35 + 0.25 * sin(elapsed * 1.3)
	# The house creaks from side to side, and leans in to attack.
	_nod = lerpf(_nod, (0.16 if act != Act.NONE else 0.0) + (0.3 if open_left > 0.0 else 0.0), 1.0 - exp(-5.0 * dt))
	_rig.rotate_bone(_head_bone, Quaternion.from_euler(Vector3(-_nod, 0.10 * sin(elapsed * 0.6), 0.06 * sin(elapsed * 0.9))))
	for i in 2:
		var hand := _hands[i]
		var goal := _hand_home(i)
		var basis := Basis(Vector3.UP, rotation.y)
		var rate := 5.0
		if i == busy and act == Act.FIST:
			var t := 1.0 - act_left / _act_total
			goal = fist_at + Vector3.UP * lerpf(9.0, 15.0, minf(1.0, t * 1.4))
			rate = 9.0
		elif i == busy and _slam > 0.0:
			goal = fist_at + Vector3.UP * 1.6
			rate = 40.0
		elif i == busy and act == Act.POINT:
			goal = _hand_home(i) + point_dir * 3.0 + Vector3.UP * 2.0
			# Fingers point along the beam.
			basis = Basis.looking_at(point_dir, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
			rate = 12.0
		elif act == Act.RENT or act == Act.COUNT:
			goal += Vector3.UP * 7.0
			basis = basis * Basis(Vector3.RIGHT, PI)
		hand.global_position = hand.global_position.lerp(goal, 1.0 - exp(-rate * dt))
		hand.global_basis = hand.global_basis.orthonormalized().slerp(basis.orthonormalized(), 1.0 - exp(-9.0 * dt))

# --- Choosing ------------------------------------------------------------

func _choose(victim: Walker, fx: Effects) -> void:
	var distance := (victim.position - position).slide(Vector3.UP).length()
	var picks: Array[Act] = [Act.NOTICE]
	if victim.position.y - _floor_under(victim.position).y < 7.0:
		picks.append_array([Act.FIST, Act.FIST])
	else:
		picks.append(Act.NOTICE)
	if phase >= 2 and cover_line_clear(eye(), victim.chest()):
		picks.append_array([Act.POINT, Act.POINT])
	if phase >= 3:
		picks.append(Act.RENT)
	if phase >= 4 and distance < 60.0:
		picks.append(Act.COUNT)
	# Never the same thing twice in a row, if there is another.
	var fresh := picks.filter(func(each: Act) -> bool: return each != _last)
	if not fresh.is_empty():
		picks.assign(fresh)
	if director and not director.request_token(self, "LANDLORD"):
		return
	# Anything new comes out first, so each quarter opens with its own idea.
	var unused := picks.filter(func(each: Act) -> bool: return not acts.has(each))
	if not unused.is_empty():
		picks.assign(unused)
	_begin(picks[_rng.randi_range(0, picks.size() - 1)], victim, fx)

func _begin(next: Act, victim: Walker, fx: Effects) -> void:
	act = next
	_last = next
	acts[next] = acts.get(next, 0) + 1
	var seconds: float = {Act.FIST: FIST_WINDUP, Act.NOTICE: NOTICE_WINDUP, Act.POINT: POINT_WINDUP,
		Act.RENT: RENT_WINDUP, Act.COUNT: COUNT_WINDUP}[next]
	_act_total = maxf(0.5, seconds * difficulty.windup_scale)
	act_left = _act_total
	threat_label = {Act.FIST: "FIST", Act.NOTICE: "NOTICE", Act.POINT: "INSPECTION", Act.RENT: "RENT", Act.COUNT: "HEAD COUNT"}[next]
	threat_urgent = true
	busy = 1 - busy
	_follow = false
	match next:
		Act.FIST: fist_at = _floor_under(victim.position)
		Act.NOTICE:
			_volleys = NOTICES
			_next_volley = 0.0
		Act.POINT: point_dir = _finger().direction_to(victim.chest())
	if fx:
		fx.audio.spatial("lock", eye(), -4, &"Enemies", {Act.FIST: 0.6, Act.NOTICE: 1.2, Act.POINT: 0.95, Act.RENT: 0.75, Act.COUNT: 0.85}[next])

func _end_act() -> void:
	if director:
		director.release_token(self)
	act = Act.NONE
	act_left = 0.0
	_rest = REST * pace() if difficulty else REST
	if encore > 0 and turning <= 0.0:
		encore -= 1
		_rest = 0.25
		if encore == 0:
			warded = false
			open_left = OPEN_TIME
	threat_label = ""
	threat_urgent = false
	if _ring:
		_ring.hide()
		_line.hide()

func _floor_under(at: Vector3) -> Vector3:
	var under := Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * 0.6, at + Vector3.DOWN * 60.0, 1)
	return under.position if not under.is_empty() else Vector3(at.x, position.y, at.z)

# --- Attacks -------------------------------------------------------------

func _fist(victim: Walker, fx: Effects) -> void:
	if act_left > _act_total * FIST_LOCK:
		var lead := victim.velocity.slide(Vector3.UP).limit_length(24.0) * 0.32
		fist_at = _floor_under(inside_arena(victim.position + lead, 2.0) + Vector3.UP * 0.5)
	place_ring(_ring, fist_at, FIST_RADIUS * lerpf(1.0, 1.35, act_left / _act_total))
	if act_left > 0.0:
		return
	_slam = 0.32
	for walker in _players:
		var offset := walker.position - fist_at
		if walker.health > 0 and offset.slide(Vector3.UP).length() < FIST_RADIUS and offset.y > -2.0 and offset.y < 5.0:
			incoming.emit(walker, scaled_damage(FIST_DAMAGE))
	if hazards:
		hazards.spawn_shockwave(fist_at, 22.0, 20.0, 1.4, 1.15, scaled_damage(18))
	if fx:
		fx.audio.spatial("stomp", fist_at, -1, &"Enemies", 0.6)
		fx.audio.spatial("blast", fist_at, -5, &"Enemies", 0.7)
		fx.burst(fist_at + Vector3.UP * 0.4, Vector3.UP, Kit.CORAL, 26)
	if phase >= 3 and not _follow:
		# The other hand is already on its way.
		_follow = true
		busy = 1 - busy
		_act_total = maxf(0.45, FIST_FOLLOW * difficulty.windup_scale)
		act_left = _act_total
		return
	_end_act()

func _notice(dt: float, victim: Walker, fx: Effects) -> void:
	if act_left > 0.0:
		return
	_next_volley -= dt
	if _next_volley > 0.0:
		return
	_next_volley += NOTICE_GAP
	_volleys -= 1
	if volley_pool:
		var from := eye() + facing * 3.0
		var aim := from.direction_to(victim.chest() + victim.velocity * 0.4)
		volley_pool.launch_fan(from, aim, (7 if phase < 3 else 9) + _volleys % 2, deg_to_rad(52.0), 25.0, scaled_damage(12))
	if fx:
		fx.audio.spatial("volley", eye(), -6, &"Enemies", 0.85)
	if _volleys <= 0:
		_end_act()

func _finger() -> Vector3:
	return _hands[busy].global_position

func _point(dt: float, victim: Walker, fx: Effects) -> void:
	var from := _finger()
	if act_left > POINT_FREEZE:
		var goal := from.direction_to(victim.chest())
		var angle := point_dir.angle_to(goal)
		if angle > 0.0001:
			point_dir = point_dir.slerp(goal, minf(1.0, deg_to_rad(POINT_TURN) * dt / angle)).normalized()
	var end := from + point_dir * POINT_RANGE
	var stop: Vector3 = Kit.ray(get_world_3d().direct_space_state, from, end, 1).get("position", end)
	Kit.span(_line, from, stop, 0.22 if act_left <= POINT_FREEZE else 0.09)
	if act_left > 0.0:
		return
	for walker in _players:
		if walker.health > 0 and Geometry3D.get_closest_point_to_segment(walker.chest(), from, stop).distance_to(walker.chest()) < 0.85:
			walker.spot(MARK)
			incoming.emit(walker, scaled_damage(POINT_DAMAGE))
	if hazards:
		hazards.spawn_beam(from, stop, 0.3, 0.5)
	if fx:
		fx.audio.spatial("shot", from, -3, &"Enemies", 0.8)
	_end_act()

func _rent(victim: Walker, fx: Effects) -> void:
	if act_left > 0.0:
		return
	if hazards:
		var middle := victim.position + victim.velocity.slide(Vector3.UP).limit_length(26.0) * 0.8
		var turn := _rng.randf() * TAU
		for i in 7:
			var out := Vector3.ZERO if i == 0 else Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * i / 6.0) * 9.5
			var at := _floor_under(inside_arena(middle + out, 1.0) + Vector3.UP)
			hazards.spawn_mortar(eye() + Vector3.UP * 4.0, at, 1.45 + 0.09 * i, 4.4, scaled_damage(18))
	if fx:
		fx.audio.spatial("blast", eye(), -10, &"Enemies", 0.8)
	_end_act()

# Two rings, one to jump and one to slide under.
func _count(fx: Effects) -> void:
	var t := 1.0 - act_left / _act_total
	place_ring(_ring, position + Vector3.UP * 1.0, lerpf(3.0, 7.0, t))
	if act_left > 0.0:
		return
	if volley_pool:
		for ring in 2:
			for i in COUNT_BOLTS:
				var out := facing.rotated(Vector3.UP, TAU * (i + 0.5 * ring) / COUNT_BOLTS)
				volley_pool.fire_bolt(position + Vector3.UP * (1.2 + 3.0 * ring) + out * 3.4, out * (17.0 - 3.0 * ring), scaled_damage(12))
	if fx:
		fx.audio.spatial("volley", position, -5, &"Enemies", 0.6)
	_end_act()
