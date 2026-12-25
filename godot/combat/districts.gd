extends RefCounted

# What stands in a Space besides its walls: the crates, where its Agent lands,
# and the hooks for whatever the Space does. spaces/rules.gd builds on it.
const Kit = preload("res://art/kit.gd")
const Cache = preload("res://combat/cache.gd")
const Walker = preload("res://player/walker.gd")
const Effects = preload("res://combat/effects.gd")
# Flying Agents hold this far above where they land.
var air := 15.0
# How far from the player an Agent lands.
const LANDING := 36.0
# Open ground for an Agent, when nowhere near the player will do.
var slots: Array[Vector3] = []
var caches: Array[Cache] = []
var _arena

func build(arena) -> void:
	_arena = arena

static var _post_query: PhysicsShapeQueryParameters3D

# Where the Agent lands: open ground a short way from the player, on their level.
func post(walker: Walker, flying: bool) -> Vector3:
	var from := walker.position
	var spots: Array = _arena.ground_spawn_points.duplicate()
	var score := func(at: Vector3) -> float:
		var away := (at - from).slide(Vector3.UP).length()
		return absf(away - LANDING) + absf(at.y - from.y) * 3.0 + (60.0 if away < LANDING * 0.6 else 0.0)
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return score.call(a) < score.call(b))
	if not _post_query:
		var room := BoxShape3D.new()
		room.size = Vector3(5.5, 6.0, 5.5)
		_post_query = PhysicsShapeQueryParameters3D.new()
		_post_query.shape = room
		_post_query.collision_mask = 1
	for at: Vector3 in spots.slice(0, 24):
		_post_query.transform.origin = at + Vector3.UP * 3.8
		if _arena.get_world_3d().direct_space_state.intersect_shape(_post_query, 1).is_empty():
			return at + Vector3.UP * (air if flying else 0.02)
	var fallback := slots[0] if not slots.is_empty() else Vector3(0, 0.02, 0)
	return fallback + Vector3.UP * (air if flying else 0.0)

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
	if machine.hp > 0 and stun > 0.0:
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

func release() -> void:
	pass

# One upgrade crate for each visit, on a different climb each time.
func reset(variation := 0) -> void:
	var prizes := caches.filter(func(cache: Cache) -> bool: return cache.kind == Cache.Kind.UPGRADE)
	if prizes.is_empty():
		return
	var chosen: Cache = prizes[posmod(hash([variation, 53]), prizes.size())]
	for cache in caches:
		cache.reset(cache == chosen or cache.kind == Cache.Kind.HEALTH)

