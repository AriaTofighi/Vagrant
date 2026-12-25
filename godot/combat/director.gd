extends RefCounted

# Staggers telegraphed attacks so overlapping enemies stay readable, and
# spreads aggro across co-op players.
const Walker = preload("res://player/walker.gd")
const MAX_TELEGRAPHS := 2
const ATTACKER_PENALTY := 10.0

var difficulty: Resource
var time := 0.0
# One more attack at a time for each extra player.
var extra := 0
var enemies: Array = []
var _last_attack_time := -INF
# Enemy -> token kind for every enemy currently in a windup or lock.
var _active: Dictionary = {}
var _attacker_counts: Dictionary[int, int] = {}
var _counts_dirty := true

func tick(dt: float) -> void:
	time += dt
	_counts_dirty = true
	if _active.is_empty():
		return
	# Untyped, because assigning a freed enemy to a typed variable is an error.
	for enemy in _active.keys():
		if not is_instance_valid(enemy) or enemy.hp <= 0:
			_active.erase(enemy)

func stagger() -> float:
	return difficulty.director_stagger if difficulty else 0.6

func request_token(enemy: Object, kind: String) -> bool:
	if _active.has(enemy):
		return true
	if time - _last_attack_time < stagger():
		return false
	if _active.size() >= MAX_TELEGRAPHS + extra:
		return false
	_active[enemy] = kind
	_last_attack_time = time
	return true

# Call when the windup or lock ends (fired, aborted, stood down or killed).
func release_token(enemy: Object) -> void:
	_active.erase(enemy)

func telegraphing() -> int:
	return _active.size()

func last_attack_time() -> float:
	return _last_attack_time

func _refresh_counts() -> void:
	_attacker_counts.clear()
	for other in enemies:
		if is_instance_valid(other) and other.hp > 0 and is_instance_valid(other.current_target):
			var id: int = other.current_target.get_instance_id()
			_attacker_counts[id] = _attacker_counts.get(id, 0) + 1
	_counts_dirty = false

func pick_target(enemy: Object, players: Array[Walker]) -> Walker:
	if _counts_dirty:
		_refresh_counts()
	var best: Walker
	var score := INF
	for candidate in players:
		if candidate.health <= 0:
			continue
		var cid := candidate.get_instance_id()
		var attackers: int = maxi(0, _attacker_counts.get(cid, 0) - int(enemy.current_target == candidate))
		var value: float = enemy.position.distance_to(candidate.chest()) + ATTACKER_PENALTY * attackers - (3.0 if candidate == enemy.current_target else 0.0)
		if value < score:
			score = value
			best = candidate
	if best != enemy.current_target:
		if is_instance_valid(enemy.current_target):
			var old_id: int = enemy.current_target.get_instance_id()
			var old_count: int = _attacker_counts.get(old_id, 0)
			if old_count > 1:
				_attacker_counts[old_id] = old_count - 1
			else:
				_attacker_counts.erase(old_id)
		if is_instance_valid(best):
			var new_id := best.get_instance_id()
			_attacker_counts[new_id] = _attacker_counts.get(new_id, 0) + 1
	return best

func reset() -> void:
	time = 0.0
	_last_attack_time = -INF
	_active.clear()
	_attacker_counts.clear()
	_counts_dirty = true
