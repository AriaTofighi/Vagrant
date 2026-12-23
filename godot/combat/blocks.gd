extends "res://combat/districts.gd"

# The Agents of Resisting wait at the ends of three streets, between walls that
# never stop moving.
const SIGNS := ["NORTH BLOCK", "WEST BLOCK", "EAST BLOCK"]
const TURNS: Array[float] = [0.0, 0.5, 1.5]

func build(arena) -> void:
	_arena = arena
	for i in 3:
		var frame := Basis(Vector3.UP, PI * TURNS[i])
		slots.append(_ground(frame, 6, -94, 0.02))
		_block(frame, Vector3(6, 11, -109), Vector3(26, 22, 2.4))
		_sign(frame, SIGNS[i], Vector3(6, 16, -107.6), 0.034)
	_crates()
	for turn: float in [0.125, 0.375, 0.625, 0.875]:
		_hang(Pull.Kind.WALLS, 28.0, turn, 20.0)
	# Drop pads stay clear of both sets of walls, up or down.
	for wall in arena.walls.walls:
		arena.ground_spawn_points.assign(arena.ground_spawn_points.filter(func(at: Vector3) -> bool:
			return not wall.footprint.grow(1.0).has_point(at.slide(Vector3.UP))))

func reset(variation := 0) -> void:
	super(variation)
	_arena.walls.reset()

func tick(dt: float, players: Array[Walker], machines: Array, fx: Effects) -> bool:
	_arena.walls.tick(dt, players, machines, fx)
	return false

func clock() -> float:
	return _arena.walls.clock()

func set_clock(at: float) -> void:
	_arena.walls.set_clock(at)
