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

func tick(dt: float) -> void:
	time += dt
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

func pick_target(enemy: Object, players: Array[Walker]) -> Walker:
	var best: Walker
	var score := INF
	for candidate in players:
		if candidate.health <= 0:
			continue
		var attackers := 0
		for other in enemies:
			if other != enemy and is_instance_valid(other) and other.hp > 0 and other.current_target == candidate:
				attackers += 1
		var value: float = enemy.position.distance_to(candidate.chest()) + ATTACKER_PENALTY * attackers
		if value < score:
			score = value
			best = candidate
	return best

func reset() -> void:
	time = 0.0
	_last_attack_time = -INF
	_active.clear()
