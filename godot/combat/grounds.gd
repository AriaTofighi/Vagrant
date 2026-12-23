extends "res://combat/districts.gd"

# The yards of Trespass, one for each Agent. The map itself is in trespass.gd.
#   North  The Long Yard   islands, for The Runner
#   West   The Gatehouse   open sky, for The Informant
#   East   The Bench       a raised court, for The Magistrate
const SIGNS := ["THE LONG YARD", "THE GATEHOUSE", "THE BENCH"]
const TURNS: Array[float] = [0.0, 0.5, 1.5]

func build(arena) -> void:
	_arena = arena
	for i in 3:
		var frame := Basis(Vector3.UP, PI * TURNS[i])
		slots.append(_ground(frame, -12, -88, 0.02))
		_block(frame, Vector3(-11, 9, -108.5), Vector3(20, 18, 2.4))
		_sign(frame, SIGNS[i], Vector3(-11, 13.5, -107.0), 0.034)
	_crates()
	# Round the foot of the tower, where the light cannot reach.
	for turn: float in [0.0, 0.25, 0.5, 0.75]:
		_hang(Pull.Kind.LAMP, 21.0, turn, 17.0)
