extends RefCounted

# The three patches the hunt adds to Loitering. Each belongs to one Agent, asks
# for a different way of moving and has a reward at the top of its climb.
#   North  The Beat      open ground and breakable blocks, for speed
#   West   The Overlook  towers and high catches, for the grapple
#   East   The Cells     walls and low roofs, for close quarters
# South stays quiet, with a medical crate for anyone who needs it.
const Kit = preload("res://art/kit.gd")
const Barrier = preload("res://combat/barrier.gd")
const Cache = preload("res://combat/cache.gd")
# Flying Agents wait this far above their post.
const AIR := 15.0

# Where the three Agents wait, on the ground.
var slots: Array[Vector3] = []
var barriers: Array[Barrier] = []
var caches: Array[Cache] = []
var _arena

func build(arena) -> void:
	_arena = arena
	_beat(Basis.IDENTITY)
	_overlook(Basis(Vector3.UP, PI * 0.5))
	_cells(Basis(Vector3.UP, PI * 1.5))
	_crates()

func _crates() -> void:
	var arena = _arena
	for i in arena.climb_lanes.size():
		var lane: Transform3D = arena.climb_lanes[i]
		var cache := Cache.new()
		arena.add_child(cache)
		var roof: float = arena.CLIMB_RISES[i] + 2.0
		cache.build(lane * Vector3((arena.CLIMB_GAP + 4.4) * 0.5, roof, 0), Cache.Kind.HEALTH if i == 2 else Cache.Kind.UPGRADE)
		cache.basis = lane.basis
		caches.append(cache)
	# Nothing drops in on top of the new walls.
	arena.ground_spawn_points.assign(arena.ground_spawn_points.filter(_clear))

func post(slot: int, flying: bool) -> Vector3:
	return slots[slot] + Vector3.UP * (AIR if flying else 0.0)

# One upgrade crate for each visit, on a different climb each time.
func reset(variation := 0) -> void:
	for block in barriers:
		block.reset()
	var prizes := caches.filter(func(cache: Cache) -> bool: return cache.kind == Cache.Kind.UPGRADE)
	var chosen: Cache = prizes[posmod(hash([variation, 53]), prizes.size())]
	for cache in caches:
		cache.reset(cache == chosen or cache.kind == Cache.Kind.HEALTH)

func _clear(at: Vector3) -> bool:
	for block: AABB in _arena.chase_obstacles:
		if block.grow(1.0).has_point(at.slide(Vector3.UP)):
			return false
	return true

func _ground(frame: Basis, x: float, z: float, y := 0.0) -> Vector3:
	return frame * Vector3(x, _arena.TERRACE_Y + y, z)

func _beat(frame: Basis) -> void:
	slots.append(_ground(frame, 4, -86, 0.02))
	for spot: Vector3 in [Vector3(-10, -72, 0), Vector3(12, -72, 0), Vector3(24, -78, 90), Vector3(-15, -86, 90),
			Vector3(25, -93, 90), Vector3(-7, -99, 0), Vector3(11, -100, 0)]:
		var block := Barrier.new()
		_arena.add_child(block)
		var turned := spot.z != 0.0
		var size := Barrier.SIZE
		var at := _ground(frame, spot.x, spot.y)
		block.footprint = _arena.obstacle_box(at, Vector3(size.z, size.y, size.x) if turned else size)
		block.build(at, deg_to_rad(spot.z), _arena.chase_obstacles)
		barriers.append(block)
	# A checkpoint gate, tall enough to run and swing under.
	for x: float in [-17.0, 25.0]:
		_block(frame, Vector3(x, 9, -107), Vector3(3, 18, 3))
	_block(frame, Vector3(4, 17, -107), Vector3(39, 2.4, 2.4), false)
	_sign(frame, "THE BEAT", Vector3(4, 13.6, -106.6), 0.040)
	for x: float in [-6.0, 14.0]:
		Kit.box(_arena, _ground(frame, x, -106.4, 18.8), Vector3(2.6, 1.0, 1.4), Kit.CORAL, 2.4)

func _overlook(frame: Basis) -> void:
	slots.append(_ground(frame, 7, -84, 0.02))
	# Each roof is one good jump or a short swing above the last.
	for tower: Vector3 in [Vector3(-9, 7, -80), Vector3(8, 12, -101), Vector3(24, 17, -82)]:
		_block(frame, Vector3(tower.x, tower.y * 0.5, tower.z), Vector3(3.4, tower.y, 3.4))
		_block(frame, Vector3(tower.x, tower.y + 0.4, tower.z), Vector3(9, 0.8, 9), false)
	for catch: Vector3 in [Vector3(-2, 26, -92), Vector3(16, 32, -92)]:
		_arena._anchor(_ground(frame, catch.x, catch.z, catch.y))
	_block(frame, Vector3(8, 15, -109), Vector3(7, 30, 2.4))
	_sign(frame, "THE OVERLOOK", Vector3(8, 25, -107.6), 0.034)
	Kit.box(_arena, _ground(frame, 8, -108, 30.7), Vector3.ONE * 2.2, Kit.CORAL, 2.6)

func _cells(frame: Basis) -> void:
	slots.append(_ground(frame, 6, -87, 0.02))
	# Four roofed cells that open onto a yard, and a wall down either side.
	for cell: Vector3 in [Vector3(-5, 1, -71), Vector3(17, 1, -71), Vector3(-5, -1, -104), Vector3(17, -1, -104)]:
		var back := cell.y * 2.4
		_block(frame, Vector3(cell.x, 2.2, cell.z + back), Vector3(12, 4.4, 1.0), false)
		for side: float in [-1.0, 1.0]:
			_block(frame, Vector3(cell.x + side * 5.5, 2.2, cell.z), Vector3(1.0, 4.4, 5.6), false)
		_block(frame, Vector3(cell.x, 4.7, cell.z), Vector3(12.4, 0.6, 6.2), false)
		var at := _ground(frame, cell.x, cell.z, 2.2)
		_arena.register_obstacle(at, (frame * Vector3(12, 4.4, 5.6)).abs())
	for x: float in [-16.0, 29.0]:
		_block(frame, Vector3(x, 2.6, -87), Vector3(1.8, 5.2, 14))
	_block(frame, Vector3(6, 13, -109.4), Vector3(11, 26, 2.4))
	_sign(frame, "THE CELLS", Vector3(6, 20, -108.0), 0.034)
	for i in 5:
		Kit.box(_arena, _ground(frame, 2.0 + i * 2.0, -108.0, 13), (frame * Vector3(0.5, 7, 0.3)).abs(), Kit.CORAL, 1.8)

# Scenery the player can stand on. Raised pieces leave the ground route open.
func _block(frame: Basis, at: Vector3, size: Vector3, grounded := true) -> void:
	var center: Vector3 = frame * (at + Vector3.UP * _arena.TERRACE_Y)
	var extent := (frame * size).abs()
	_arena.architecture.cover(_arena.solid(center, extent), extent)
	if grounded:
		_arena.register_obstacle(center, extent)
		_arena.bake_footprint(center, Vector2(extent.x, extent.z))

func _sign(frame: Basis, words: String, at: Vector3, pixel: float) -> void:
	var label := Label3D.new()
	label.font = _arena.Stencil
	label.text = words
	label.font_size = 128
	label.pixel_size = pixel
	label.modulate = Kit.WHITE
	label.outline_size = 0
	label.position = frame * (at + Vector3.UP * _arena.TERRACE_Y)
	label.basis = frame
	_arena.add_child(label)
