extends RefCounted

# The three patches the hunt adds to Loitering. Each asks
# for a different way of moving and has a reward at the top of its climb.
#   North  The Beat      open ground and breakable blocks, for speed
#   West   The Overlook  towers and high catches, for the grapple
#   East   The Cells     walls and low roofs, for close quarters
# South stays quiet, with a medical crate for anyone who needs it.
const Kit = preload("res://art/kit.gd")
const Barrier = preload("res://combat/barrier.gd")
const Cache = preload("res://combat/cache.gd")
const Walker = preload("res://player/walker.gd")
const Effects = preload("res://combat/effects.gd")
const Pull = preload("res://combat/pull.gd")
const BELL_STUN := 2.4
const BELL_DAMAGE := 30
# Agents shake a stun off sooner.
const BELL_AGENT := 0.9
const SAFE_DAMAGE := 420
const SAFE_STUN := 1.6

# Flying Agents hold this far above where they land.
var air := 15.0
# How far from the player an Agent lands.
const LANDING := 36.0
# Open ground in each district, on the ground.
var slots: Array[Vector3] = []
var barriers: Array[Barrier] = []
var caches: Array[Cache] = []
# What a gold ring brings down. Each Space hangs its own kind.
var pulls: Array[Pull] = []
var _arena

func build(arena) -> void:
	_arena = arena
	_beat(Basis.IDENTITY)
	_overlook(Basis(Vector3.UP, PI * 0.5))
	_cells(Basis(Vector3.UP, PI * 1.5))
	_crates()
	for turn: float in [0.12, 0.45, 0.79]:
		_hang(Pull.Kind.BELL, 32.0, turn, 21.0)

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

# Where the Agent lands: open ground a short way from the player, on their level.
func post(walker: Walker, flying: bool) -> Vector3:
	var from := walker.position
	var spots: Array = _arena.ground_spawn_points.duplicate()
	var score := func(at: Vector3) -> float:
		var away := (at - from).slide(Vector3.UP).length()
		return absf(away - LANDING) + absf(at.y - from.y) * 3.0 + (60.0 if away < LANDING * 0.6 else 0.0)
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return score.call(a) < score.call(b))
	var room := BoxShape3D.new()
	room.size = Vector3(5.5, 6.0, 5.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.collision_mask = 1
	for at: Vector3 in spots.slice(0, 24):
		query.transform.origin = at + Vector3.UP * 3.8
		if _arena.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return at + Vector3.UP * (air if flying else 0.02)
	return slots[0] + Vector3.UP * (air if flying else 0.0)

# --- Gold rings -----------------------------------------------------------

# Turn is a share of the full circle, and height counts from the ground.
func _hang(kind: Pull.Kind, out: float, turn: float, height: float) -> void:
	var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * turn) * out
	at.y = _arena.ground_y_at(at) + height
	var pull := Pull.new()
	_arena.add_child(pull)
	pull.position = at
	pull.rotation.y = TAU * turn
	_arena._arch_id += 1
	_arena.swing_points[at] = _arena._arch_id
	pull.build(kind, _arena._arch_id)
	pulls.append(pull)

# The ring with this socket, if it is ready.
func ring(arch: int) -> int:
	for i in pulls.size():
		if pulls[i].arch == arch and pulls[i].charged:
			return i
	return -1

# Machines is empty on a guest's screen, where only the show plays.
func tick_pulls(dt: float, machines: Array, fx: Effects, watch = null) -> void:
	for pull in pulls:
		if pull.tick(dt, fx):
			_act(pull, machines.duplicate(), fx, watch)

func _act(pull: Pull, machines: Array, fx: Effects, watch) -> void:
	match pull.kind:
		Pull.Kind.LAMP:
			if watch:
				watch.turn_on_them(pull.by)
		Pull.Kind.WALLS: _arena.walls.shift_now(pull.by)
		_:
			var bell := pull.kind == Pull.Kind.BELL
			var reach := Pull.BELL_REACH if bell else Pull.SAFE_REACH
			for machine in machines:
				if not is_instance_valid(machine) or machine.hp <= 0:
					continue
				var away: Vector3 = machine.position - pull.floor_at
				if away.slide(Vector3.UP).length() > reach + (0.0 if bell else machine.marker_height * 0.3) or (not bell and absf(away.y) > 11.0):
					continue
				batter(machine, BELL_DAMAGE if bell else SAFE_DAMAGE, away.slide(Vector3.UP).normalized(), pull.by, fx,
						BELL_AGENT if machine.agent else (BELL_STUN if bell else SAFE_STUN))

# The Space itself hurts a machine. Whoever set it off gets the credit.
static func batter(machine, amount: int, way: Vector3, by: int, fx: Effects, stun: float) -> void:
	if not machine.open_to_harm():
		return
	machine.shove(way, amount)
	machine.claimant = by
	var lethal: bool = machine.damage(amount)
	machine.claimant = 0
	if fx:
		machine.present_hit(false, lethal, fx)
	if machine.hp > 0:
		machine.daze(stun)

# --- What each Space changes about the hunt ------------------------------

# Called as each wave ends, with its number.
func wave_cleared(_number: int) -> void:
	pass

# One fixed step. Returns true when the floor has changed.
func tick(_dt: float, _players: Array[Walker], _machines: Array, _fx: Effects) -> bool:
	return false

# Where a repeating rule has got to, so everyone in a co-op run sees the same.
func clock() -> float:
	return 0.0

func set_clock(_at: float) -> void:
	pass

# Whether the searchlight is on, in a Space that has one.
func watching() -> bool:
	return true

# One upgrade crate for each visit, on a different climb each time.
func reset(variation := 0) -> void:
	for block in barriers:
		block.reset()
	for pull in pulls:
		pull.reset()
	var prizes := caches.filter(func(cache: Cache) -> bool: return cache.kind == Cache.Kind.UPGRADE)
	if prizes.is_empty():
		return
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
var _face := 0.0

func _block(frame: Basis, at: Vector3, size: Vector3, grounded := true) -> void:
	var center: Vector3 = frame * (at + Vector3.UP * _arena.TERRACE_Y)
	var extent := (frame * size).abs()
	_face = maxf(size.x, size.z)
	_arena.architecture.cover(_arena.solid(center, extent), extent)
	if grounded:
		_arena.register_obstacle(center, extent)
		_arena.bake_footprint(center, Vector2(extent.x, extent.z))

func _sign(frame: Basis, words: String, at: Vector3, pixel: float) -> void:
	var label := Label3D.new()
	label.font = _arena.Stencil
	label.text = words
	label.font_size = 128
	# Keep the words on the wall they are painted on.
	var wide: float = label.font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 128).x
	label.pixel_size = minf(pixel, _face * 0.86 / wide)
	label.modulate = Kit.INK
	label.outline_size = 0
	label.double_sided = false
	label.position = frame * (at + Vector3.UP * _arena.TERRACE_Y)
	label.basis = frame
	_arena.add_child(label)
