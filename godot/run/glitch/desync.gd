extends "res://run/part.gd"

# The Exploit marks what it hits. The HUD draws the marks through walls. Its
# evolutions make marked enemies weaker, spread the marks, and link them.
const Classes = preload("res://run/classes.gd")

var marks: Dictionary[Enemy, float] = {}

func clear() -> void:
	marks.clear()

func forget(enemy: Enemy) -> void:
	marks.erase(enemy)

func shown() -> Array:
	return marks.keys()

func marked(enemy: Enemy) -> bool:
	return marks.has(enemy)

func _mark_stat(key: String) -> float:
	if run.build.tier("Passive") > 0:
		return run.build.evolved("Passive", key, 1)
	return Classes.value("desync", key)

func mark(enemy: Enemy) -> void:
	if enemy.hp > 0:
		var base := _mark_stat("duration")
		marks[enemy] = maxf(marks.get(enemy, 0.0), base * run.value("status"))

func exploit_hit(enemy: Enemy) -> void:
	mark(enemy)

func tick(dt: float) -> void:
	for enemy: Enemy in marks.keys():
		marks[enemy] -= dt
		if marks[enemy] <= 0.0 or enemy.hp <= 0:
			marks.erase(enemy)

func bonus(enemy: Enemy) -> float:
	return 1.0 + _mark_stat("damage_pct") / 100.0 if marks.has(enemy) else 1.0

func destroyed(enemy: Enemy) -> void:
	if not marks.has(enemy):
		return
	marks.erase(enemy)
	if run.build.tier("Passive") < 2:
		return
	var at: Vector3 = run.center(enemy)
	var spread := int(run.build.evolved("Passive", "spread", 2))
	var close: Array[Enemy] = run.within(at, run.build.evolved("Passive", "radius", 2))
	close.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		return run.center(a).distance_squared_to(at) < run.center(b).distance_squared_to(at))
	for other in close:
		if marks.has(other):
			mark(other)
		elif spread > 0:
			spread -= 1
			run.shock.arc(at, run.center(other))
			mark(other)

func shot_hit(enemy: Enemy, amount: float, _shot: Weapon.Shot) -> void:
	if run.build.tier("Passive") < 3 or not marks.has(enemy):
		return
	var left := int(run.build.evolved("Passive", "limit", 3))
	var share: float = amount * run.build.evolved("Passive", "damage_pct", 3) / 100.0
	for other: Enemy in marks.keys():
		if left <= 0:
			break
		if other != enemy and other.hp > 0 and marks.has(other):
			left -= 1
			run.strike(other, share, run.center(enemy), Source.Kind.NETWORK)
