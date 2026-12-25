extends "res://spaces/rules.gd"

# Surges run along the electrical buses of Memory Lane. The buses are in four
# groups that take turns on a fixed beat. A bus fills with light from one end to
# the other, hurts whoever touches it for a moment, and is safe again. The beat
# never changes. Later waves leave out the rests and send two groups at once.
const Lowpoly = preload("res://art/lowpoly.gd")
const BusPaint = preload("res://art/bus.gdshader")

const GROUPS := 4
# Seconds from one turn to the next, and what happens within a turn.
const TURN := 4.4
const WARNING := 1.5
const LIVE := 1.3
const DAMAGE := 16
const MACHINE_DAMAGE := 90
const MACHINE_STUN := 0.6
# Which groups go in each turn, over and over.
const CALM: Array[Array] = [[0], [], [1], [], [2], [], [3], []]
const BUSY: Array[Array] = [[0], [1], [], [2], [3], []]
const HEAVY: Array[Array] = [[0, 2], [1, 3], [], [0, 1], [2, 3], []]
# Someone this near a bus hears it.
const EARSHOT := 45.0
# An Agent lands and stays around the open middle of the board.
const MIDDLE := 40.0

# One bus, as straight pieces from end to end. The top of each piece is y = 0 in
# its own frame.
class Bus:
	const THICK := 0.8
	const WALKER := 1.85
	var group := 0
	var points: Array[Vector3] = []
	var half := 3.0
	var paint: ShaderMaterial
	var _frames: Array[Transform3D] = []
	var _reaches: Array[float] = []
	var _box := AABB()

	func measure() -> void:
		_box = AABB(points[0], Vector3.ZERO)
		for i in points.size() - 1:
			var along := points[i + 1] - points[i]
			_frames.append(Transform3D(Basis.looking_at(along, Vector3.UP), (points[i] + points[i + 1]) * 0.5).affine_inverse())
			_reaches.append(along.length() * 0.5)
			_box = _box.expand(points[i + 1])
		_box = _box.grow(half + 3.0)

	# Whether someone standing here is on the bus or against it.
	func touches(feet: Vector3, tall := WALKER, wide := 0.3) -> bool:
		if not _box.has_point(feet):
			return false
		for i in _frames.size():
			var at := _frames[i] * feet
			if absf(at.x) < half + wide and absf(at.z) < _reaches[i] + wide and at.y < 0.35 and at.y > -THICK - tall:
				return true
		return false

	func nearest(from: Vector3) -> Vector3:
		var best := points[0]
		for i in points.size() - 1:
			var at := Geometry3D.get_closest_point_to_segment(from, points[i], points[i + 1])
			if at.distance_squared_to(from) < best.distance_squared_to(from):
				best = at
		return best

var buses: Array[Bus] = []
var _turn := -1
var _groups: Array = []
var _shown := 1
# After a big correction from the host, sit out the turn already under way.
var _jumped := false
var _was_live := false
var _was_warned := false
# When each player and machine can be hurt again, by instance.
var _spared: Dictionary[int, float] = {}

func build(arena) -> void:
	super(arena)
	buses = arena.buses
	crates(arena.crate_spots)
	slots.append(Vector3(0, 0.02, -20))

func _arrange() -> void:
	_turn = -1
	_groups = []
	_jumped = false
	_was_live = false
	_was_warned = false
	_spared.clear()
	_paint(0.0, 0.0)

func set_clock(at: float) -> void:
	if absf(at - _clock) > 0.5:
		_jumped = true
		_turn = -1
		_spared.clear()
	super(at)

# The groups that go in a turn. The first turn of a visit is always a rest.
func groups_in(turn: int, number: int) -> Array:
	if turn <= 0:
		return []
	# The Agent's own attacks are enough to read, so it gets the calm beat.
	var beat := CALM if number <= 1 or number > 3 else (BUSY if number == 2 else HEAVY)
	return beat[(turn - 1) % beat.size()].map(func(each: int) -> int: return posmod(each + variation, GROUPS))

var _bus_on: Array[bool] = []
var _paint_clock := -1.0

func _act(_dt: float, players: Array[Walker], machines: Array, fx: Effects) -> void:
	var turn := floori(_clock / TURN)
	var turned := turn != _turn
	if turned:
		# A new wave changes the beat only here, so nothing comes on unannounced.
		_turn = turn
		_shown = stage
		_groups = [] if _jumped else groups_in(turn, _shown)
		_jumped = false
		if not _spared.is_empty():
			for id: int in _spared.keys():
				if _clock >= _spared[id]:
					_spared.erase(id)
	var age := _clock - turn * TURN
	var charge := clampf(age / WARNING, 0.0, 1.0) if age < WARNING + LIVE else 0.0
	var live := age >= WARNING and age < WARNING + LIVE
	var state_changed := turned or (live != _was_live) or ((charge > 0.0) != _was_warned)
	if state_changed or Engine.get_physics_frames() % 4 == 0:
		_paint(charge, float(live), state_changed)
	_sound(charge > 0.0, live, players, fx)
	if not live or _groups.is_empty():
		return
	for walker in players:
		if walker.health > 0 and _ready_for(walker) and _on_live(walker.position, 1.10 if walker.low else Bus.WALKER):
			_spare(walker)
			harmed.emit(walker, roundi(DAMAGE * damage_scale))
	if guest:
		return
	for machine in machines:
		if is_instance_valid(machine) and machine.hp > 0 and not machine.agent and _ready_for(machine) and _on_live(machine.position, 1.2):
			_spare(machine)
			batter(machine, MACHINE_DAMAGE, Vector3.UP, 0, fx, MACHINE_STUN)

func _on_live(feet: Vector3, tall: float) -> bool:
	for bus in buses:
		if _groups.has(bus.group) and bus.touches(feet, tall):
			return true
	return false

# One surge hurts once.
func _ready_for(body: Node) -> bool:
	return _clock >= _spared.get(body.get_instance_id(), 0.0)

func _spare(body: Node) -> void:
	_spared[body.get_instance_id()] = _clock + LIVE + 0.2

func _paint(charge: float, live: float, force := true) -> void:
	if _bus_on.size() != buses.size():
		_bus_on.resize(buses.size())
		_bus_on.fill(false)
		force = true
	for i in buses.size():
		var bus := buses[i]
		var on := _groups.has(bus.group)
		var was_on := _bus_on[i]
		if on or was_on or force:
			bus.paint.set_shader_parameter("surge", Vector3(charge if on else 0.0, live if on else 0.0, _clock))
			_bus_on[i] = on

func _sound(warned: bool, live: bool, players: Array[Walker], fx: Effects) -> void:
	var starting := warned and not _was_warned
	var striking := live and not _was_live
	_was_warned = warned
	_was_live = live
	if not fx or players.is_empty() or not (starting or striking):
		return
	var ear := players[0].position
	var closest := Vector3.INF
	for bus in buses:
		if _groups.has(bus.group):
			var at := bus.nearest(ear)
			if not closest.is_finite() or at.distance_to(ear) < closest.distance_to(ear):
				closest = at
	if closest.is_finite() and closest.distance_to(ear) < EARSHOT:
		fx.audio.spatial("anchor" if starting else "blast", closest, -14.0 if starting else -12.0, &"Enemies", 0.6 if starting else 1.5)

# Everyone can see the middle from anywhere, so the Agent lands there.
func post(walker: Walker, flying: bool) -> Vector3:
	var all: Array[Vector3] = _arena.ground_spawn_points
	var near: Array[Vector3] = all.filter(func(at: Vector3) -> bool: return at.y < 1.0 and at.length() < MIDDLE)
	_arena.ground_spawn_points = near
	var at := super(walker, flying)
	_arena.ground_spawn_points = all
	return at
