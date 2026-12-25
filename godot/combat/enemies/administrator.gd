extends "res://combat/enemies/boss.gd"

# The Administrator. A stack of rack units as tall as a house, with a tower on
# either side and a square frame turning over its head. The gold unit in the
# middle is the weak spot. It holds the open floor and gives orders from there.
# Each attack asks for a different answer, and once enraged each has one more step:
#   SWEEP     bars leave its front and back. Jump the low one, slide under the high.
#   GRID      every other square of the floor goes off, then the squares between
#   FAN       bolts in a flat fan. Step into a gap, or put a rack in the way.
#   SLAM      a ring along the floor, when anyone is close. Jump it.
#   LOCKDOWN  fences close round you and the middle goes off. Get out, or into a corner.
const SWEEP_WINDUP := 1.25
const SWEEP_SPEED := 17.0
const SWEEP_TIME := 3.2
const SWEEP_HALF := 27.0
const SWEEP_GAP := 1.6
const SWEEP_WARNING := 1.0
const LOW_BAR := 0.6
# Its underside is just over a slide, and its top just under the peak of a jump.
const HIGH_BAR := 1.6
const SWEEP_DAMAGE := 18
const GRID_WINDUP := 1.35
const GRID_CELL := 8.0
const GRID_RADIUS := 4.0
const GRID_GAP := 1.25
const GRID_DAMAGE := 18
const FAN_WINDUP := 1.0
const FAN_BOLTS := 7
const FAN_SPREAD := 70.0
const FAN_SPEED := 24.0
const FAN_GAP := 0.6
const FAN_DAMAGE := 10
const SLAM_WINDUP := 1.1
const SLAM_RANGE := 20.0
const SLAM_REACH := 28.0
const SLAM_SPEED := 17.0
const SLAM_GAP := 1.0
const SLAM_DAMAGE := 20
const LOCK_WINDUP := 1.4
const LOCK_HALF := 11.0
const LOCK_TIME := 3.2
const LOCK_BLAST := 7.5
const LOCK_WARNING := 1.2
const LOCK_DAMAGE := 12
# The pools of hazards are shared, so a crowd gets a smaller share each.
const LOCK_MOST := 3
const TOWER_X := 3.3
const CORE_Y := 6.0

var _towers: Array[Node3D] = []
var _frame := Node3D.new()
var _eyes: Array[MeshInstance3D] = []
var _ring: MeshInstance3D
var _raised := 0.0
var _heading := Vector3.FORWARD
var _origin := Vector3.ZERO
var _steps := 0
var _parity := 0
# Where the last lockdown closed.
var _cells: Array[Vector3] = []

func _build() -> void:
	base_hp = 5200
	marker_height = 10.6
	speed = 5.0
	keep = 24.0
	# It never leaves the open floor, so it has nothing to walk through.
	roam = 30.0
	Kit.hull(self, Vector3(0, 4.9, 0), Vector3(3.6, 9.4, 3.0))
	for side: float in [-1.0, 1.0]:
		Kit.hull(self, Vector3(side * TOWER_X, 4.6, 0), Vector3(1.6, 6.6, 2.6))
	Kit.hull(core, Vector3(0, CORE_Y, 0), Vector3(3.0, 1.5, 3.8))
	_build_body()
	_ring = ground_ring()

func _build_body() -> void:
	var dark := Color("333d4d")
	var cold := Color("56657a")
	var pale := Color("a9b7c8")
	art.prism(Transform3D(Basis(Vector3.UP, PI / 8.0), Vector3.ZERO), 3.1, 2.3, 1.3, 8, dark, Lowpoly.PANEL)
	# Units of the stack, with a gap under each.
	for unit: Vector2 in [Vector2(1.5, 1.7), Vector2(3.4, 1.7), Vector2(6.95, 1.7)]:
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, unit.x + unit.y * 0.5, 0)), Vector3(3.6, unit.y, 3.0), cold, Lowpoly.RACK)
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, 4.9, 0)), Vector3(2.6, 7.4, 2.2), dark, Lowpoly.PLAIN)
	art.prism(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 8.8, 0)), 2.4, 1.0, 1.0, 4, pale, Lowpoly.PLAIN)
	art.strip(Vector3(0, 9.6, 0), Vector3(0, 10.6, 0), 0.4, dark, Lowpoly.PLAIN, 0.0)
	for side: float in [-1.0, 1.0]:
		art.strip(Vector3(side * 1.6, 7.9, 0), Vector3(side * 3.0, 7.9, 0), 0.8, dark, Lowpoly.PLAIN, 0.0)
	_flash_parts.append(art.body(shell))
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, CORE_Y, 0)), Vector3(3.0, 1.3, 3.5), Kit.GOLD, Lowpoly.GLOW, 1.5)
	_core_parts.append(art.body(shell))
	for side: float in [-1.0, 1.0]:
		var tower := Node3D.new()
		shell.add_child(tower)
		tower.position = Vector3(side * TOWER_X, 0, 0)
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, 4.6, 0)), Vector3(1.5, 6.6, 2.4), cold, Lowpoly.RACK)
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, 8.1, 0)), Vector3(1.8, 0.5, 2.7), pale, Lowpoly.PLAIN)
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, 1.1, 0)), Vector3(1.8, 0.5, 2.7), pale, Lowpoly.PLAIN)
		_flash_parts.append(art.body(tower))
		_towers.append(tower)
		# Coral lights that come on with every windup.
		var eye := Kit.box(tower, Vector3(0, 8.1, -1.4), Vector3(1.2, 0.3, 0.2), Kit.CORAL, 3.0)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_eyes.append(eye)
	shell.add_child(_frame)
	_frame.position.y = 10.3
	for i in 4:
		var turn := Basis(Vector3.UP, i * PI * 0.5)
		art.box(Transform3D(turn, turn * Vector3(0, 0, -2.2)), Vector3(4.8, 0.4, 0.4), pale, Lowpoly.PLAIN)
	art.box(Transform3D(Basis.IDENTITY, Vector3.ZERO), Vector3(4.2, 0.15, 0.3), dark, Lowpoly.PLAIN)
	_flash_parts.append(art.body(_frame))

# --- Attacks -------------------------------------------------------------

func _picks(_victim: Walker, distance: float) -> Array[String]:
	if distance < SLAM_RANGE * 0.7:
		return ["SLAM", "SWEEP", "GRID", "LOCKDOWN"]
	var picks: Array[String] = ["SWEEP", "GRID", "FAN", "LOCKDOWN"]
	if distance < SLAM_RANGE:
		picks.append("SLAM")
	return picks

func _windup(id: String) -> float:
	match id:
		"SWEEP": return SWEEP_WINDUP
		"GRID": return GRID_WINDUP
		"FAN": return FAN_WINDUP
		"SLAM": return SLAM_WINDUP
	return LOCK_WINDUP

func _begin(id: String, victim: Walker, _fx: Effects) -> void:
	_steps = 1
	match id:
		"SWEEP":
			_heading = (victim.position - position).slide(Vector3.UP).normalized()
			if _heading.is_zero_approx():
				_heading = facing
			_origin = position
			_sweep(LOW_BAR, act_total)
		"GRID":
			# Whoever it is after starts on a square that goes off.
			_parity = posmod(_square(victim.position).x + _square(victim.position).y, 2)
			_grid(act_total)
		"LOCKDOWN":
			_lock()

# How many steps this attack has, and one more for a bad mood.
func _count(calm: int) -> int:
	return calm + int(enraged)

func _perform(id: String, _dt: float, _victim: Walker, fx: Effects) -> bool:
	match id:
		"SWEEP":
			# The next bar warns for a while, then leaves a whole jump after the last.
			if _steps < _count(2) and act_age >= SWEEP_GAP * _steps - SWEEP_WARNING:
				_sweep(HIGH_BAR if _steps % 2 == 1 else LOW_BAR, SWEEP_WARNING)
				_steps += 1
			return _steps >= _count(2) and act_age >= SWEEP_GAP * (_count(2) - 1)
		"GRID":
			if _steps < _count(2) and act_age >= GRID_GAP * (_steps - 1):
				_parity = 1 - _parity
				_grid(GRID_GAP)
				_steps += 1
			return _steps >= _count(2) and act_age >= GRID_GAP * (_count(2) - 1)
		"FAN":
			if act_age >= FAN_GAP * (_steps - 1):
				_fan(_steps % 2 == 0)
				_steps += 1
				if fx:
					fx.audio.spatial("shot", middle(), -6, &"Enemies", 0.6)
			return _steps > _count(3)
		"SLAM":
			if act_age >= SLAM_GAP * (_steps - 1):
				hazards.spawn_shockwave(floor_under(position), SLAM_REACH, SLAM_SPEED, 1.2, 1.15, scaled_damage(SLAM_DAMAGE))
				_steps += 1
				if fx:
					fx.audio.spatial("stomp", position, 0, &"Enemies", 0.6)
			return _steps > _count(1)
		"LOCKDOWN":
			# The blast in the middle was marked as the fences closed.
			if enraged and _steps == 1 and act_age >= LOCK_WARNING:
				_corners()
				_steps += 1
			return act_age >= LOCK_WARNING * _count(1)
	return true

# One bar in front and one behind, moving away.
func _sweep(height: float, warning: float) -> void:
	var across := _heading.cross(Vector3.UP) * SWEEP_HALF
	for side: float in [1.0, -1.0]:
		var middle_at := _origin + _heading * side * 3.4
		middle_at.y = floor_under(_origin).y + height
		hazards.spawn_sweep(middle_at - across, middle_at + across, _heading * side * SWEEP_SPEED, warning, SWEEP_TIME, scaled_damage(SWEEP_DAMAGE))

static func _square(at: Vector3) -> Vector2i:
	return Vector2i(roundi(at.x / GRID_CELL), roundi(at.z / GRID_CELL))

# Squares are the same for everybody, so two players side by side still have the
# same safe ones.
func _grid(warning: float) -> void:
	var crowd := targets()
	var reach := 2 if crowd.size() < 2 else 1
	var spots: Dictionary[Vector2i, Vector3] = {}
	for walker in crowd:
		var middle_square := _square(walker.position)
		for x in range(-reach, reach + 1):
			for z in range(-reach, reach + 1):
				var square := middle_square + Vector2i(x, z)
				if posmod(square.x + square.y, 2) != _parity or spots.has(square):
					continue
				var at := Vector3(square.x * GRID_CELL, walker.position.y, square.y * GRID_CELL)
				if inside_arena(at, 1.0).distance_to(at) < 0.01:
					spots[square] = floor_under(at)
	for square in spots:
		hazards.spawn_strike(spots[square], GRID_RADIUS, warning, 5.0, scaled_damage(GRID_DAMAGE))

func _fan(between: bool) -> void:
	var gap := deg_to_rad(FAN_SPREAD) / (FAN_BOLTS - 1)
	var from := position + Vector3.UP * 4.0
	for walker in targets():
		# Every other fan goes through the gaps of the last one.
		var toward := (walker.chest() - from).normalized().rotated(Vector3.UP, gap * 0.5 if between else 0.0)
		volley_pool.call("launch_fan", from, toward, FAN_BOLTS, deg_to_rad(FAN_SPREAD), FAN_SPEED, scaled_damage(FAN_DAMAGE))

func _lock() -> void:
	_cells.clear()
	for walker in targets():
		var at := floor_under(walker.position)
		if _cells.size() >= LOCK_MOST or _cells.any(func(each: Vector3) -> bool: return each.distance_to(at) < LOCK_HALF * 2.0):
			continue
		_cells.append(at)
		for i in 4:
			var a := Vector3(LOCK_HALF, 0, LOCK_HALF).rotated(Vector3.UP, i * PI * 0.5)
			hazards.spawn_fence(at + a, at + a.rotated(Vector3.UP, PI * 0.5), act_total, LOCK_TIME, scaled_damage(LOCK_DAMAGE))
		hazards.spawn_strike(at, LOCK_BLAST, act_total + LOCK_WARNING, 6.0, scaled_damage(GRID_DAMAGE))

# The corners go next, and the middle is safe.
func _corners() -> void:
	for at in _cells:
		for i in 4:
			var corner := Vector3(LOCK_HALF - 3.5, 0, LOCK_HALF - 3.5).rotated(Vector3.UP, i * PI * 0.5)
			hazards.spawn_strike(at + corner, 4.5, LOCK_WARNING, 6.0, scaled_damage(GRID_DAMAGE))

var _ring_floor := Vector3.ZERO
var _ring_floor_tick := -1

func _tidy() -> void:
	_ring_floor_tick = -1
	if _ring:
		_ring.hide()

# --- Looks ---------------------------------------------------------------

func _animate(dt: float) -> void:
	# The towers lift with every warning, highest before a slam, and drop with it.
	var slam := threat_label == "SLAM"
	var goal := 0.0
	if threat_urgent and (puppet or act_left > 0.0):
		goal = 2.4 if slam else 0.9
	_raised = move_toward(_raised, goal, dt * (3.4 if goal > _raised else 16.0))
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		_towers[i].position = Vector3(side * (TOWER_X + _raised * 0.25), _raised + 0.10 * sin(elapsed * 1.6 + i * PI), 0)
		_eyes[i].visible = threat_urgent
	_frame.rotation.y += dt * (4.2 if threat_urgent else 0.7)
	_frame.position.y = 10.3 + 0.12 * sin(elapsed * 1.1)
	if slam and threat_urgent and (puppet or act_left > 0.0):
		# The first metres the ring will cover, for copies as well.
		var frame := Engine.get_physics_frames()
		var moved_sq := Vector2(position.x - _ring_floor.x, position.z - _ring_floor.z).length_squared()
		if _ring_floor_tick < 0 or frame % 12 == 0 or moved_sq > 0.25:
			_ring_floor = floor_under(position)
			_ring_floor_tick = frame
		place_ring(_ring, _ring_floor, 2.0 + 10.0 * clampf(_raised / 2.4, 0.0, 1.0))
	else:
		_ring_floor_tick = -1
		_ring.hide()
