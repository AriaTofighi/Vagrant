extends "res://combat/districts.gd"

# Eviction. The Landlord decides which rules apply, one more for each quarter
# of their health.
const Landlord = preload("res://combat/enemies/landlord.gd")

var _phase := 1

func build(arena) -> void:
	_arena = arena
	slots.append(Vector3(0, arena.TERRACE_Y + 0.02, -30))
	for turn: float in [0.0, 0.25, 0.5, 0.75]:
		_hang(Pull.Kind.SAFE, 44.0, turn, 24.0)

func post(_walker: Walker, _flying: bool) -> Vector3:
	return slots[0]

func reset(variation := 0) -> void:
	super(variation)
	_phase = 1
	_arena.shutters[0].reset()
	_arena.walls.reset(false)
	_arena.place_spawns()

func tick(dt: float, players: Array[Walker], machines: Array, fx: Effects) -> bool:
	for machine in machines:
		if machine is Landlord and machine.phase > _phase:
			_phase = machine.phase
			if _phase == 3:
				_arena.shutters[0].open()
			elif _phase == 4:
				_arena.walls.run()
	_arena.walls.tick(dt, players, machines, fx)
	if _arena.shutters[0].tick(dt, fx):
		_arena.place_spawns()
		return true
	return false

# Their light stays off until the second quarter.
func watching() -> bool:
	return _phase >= 2

func clock() -> float:
	return _arena.walls.clock()

func set_clock(at: float) -> void:
	_arena.walls.set_clock(at)
