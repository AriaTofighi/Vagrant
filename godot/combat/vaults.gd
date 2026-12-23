extends "res://combat/districts.gd"

# The three levels of Breaking In. The first two waves each end with the floor
# opening onto the next one, and the Agent lands on the lowest.
const NAMES := ["THE FRONT DOOR", "THE LANDING", "THE SAFE"]

func build(arena) -> void:
	_arena = arena
	air = 4.0
	var frame := Basis.IDENTITY
	slots.append(Vector3(8, arena.TERRACE_Y + 0.02, -93))
	slots.append(Vector3(0, arena.MIDDLE_Y + 0.02, arena.MIDDLE_RADIUS))
	slots.append(Vector3(0, arena.BOTTOM_Y + 0.02, 0))
	_block(frame, Vector3(8, 11, -109), Vector3(30, 22, 2.4))
	_sign(frame, NAMES[0], Vector3(8, 16, -107.6), 0.034)
	for i in 2:
		var label := Label3D.new()
		label.font = arena.Stencil
		label.text = NAMES[i + 1]
		label.font_size = 128
		label.pixel_size = 0.03
		label.modulate = Kit.WHITE
		label.outline_size = 0
		label.rotation.x = -PI * 0.5
		var at := Vector3(0, 0, 63.0) if i == 0 else Vector3(0, 0, 12.0)
		label.position = at + Vector3.UP * (arena.terrain_y(at) + 0.05)
		arena.add_child(label)
	_crates()
	# High enough to reach from every level, and they fall as far as they can.
	for spot: Vector2 in [Vector2(20, 0.25), Vector2(20, 0.75), Vector2(56, 0.083), Vector2(56, 0.417), Vector2(56, 0.75), Vector2(91, 0.32), Vector2(91, 0.90)]:
		_hang(Pull.Kind.SAFE, spot.x, spot.y, 14.0)

func reset(variation := 0) -> void:
	super(variation)
	for shutter in _arena.shutters:
		shutter.reset()
	for level in 2:
		for block: AABB in _arena.buried[level + 1]:
			_arena.chase_obstacles.erase(block)
	_arena.place_spawns()

func wave_cleared(number: int) -> void:
	if number <= _arena.shutters.size():
		_arena.shutters[number - 1].open()

func tick(dt: float, _players: Array[Walker], _machines: Array, fx: Effects) -> bool:
	var opened := false
	for i in _arena.shutters.size():
		if _arena.shutters[i].tick(dt, fx):
			opened = true
			_arena.chase_obstacles.append_array(_arena.buried[i + 1])
			_arena.place_spawns()
	return opened
