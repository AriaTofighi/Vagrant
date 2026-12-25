extends RefCounted

# What a pilot does with a build: which paths to evolve, and when the Exploit is
# worth a charge. Shared by the live pilots and by fights that start partway.
const Build = preload("res://run/build.gd")
const Enemy = preload("res://combat/enemy.gd")
# How four points can fall across the slots. Every pilot follows one of these,
# with the slots in an order of its own, so between them they try everything.
const SPLITS: Array[Array] = [[3, 1], [2, 2], [2, 1, 1], [1, 1, 1, 1]]
# Pulse a little inside the real reach, because machines keep moving.
const SURE_REACH := 0.9
const LARGE := 1.5
# Hurt, it is worth using on fewer.
const HURT := 0.4

# The slots to spend points on, in order. The same variation always plans the
# same way.
static func plan(variation: int) -> Array[String]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variation, 4637])
	var slots := Build.Evolutions.SLOTS.duplicate()
	for i in range(slots.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept: String = slots[i]
		slots[i] = slots[j]
		slots[j] = kept
	var split: Array = SPLITS[rng.randi_range(0, SPLITS.size() - 1)]
	var order: Array[String] = []
	for i in split.size():
		for point: int in split[i]:
			order.append(slots[i])
	return order

# Where the next point goes. Points beyond the plan go anywhere there is room.
static func next(build: Build, order: Array[String]) -> String:
	var wanted := {}
	for slot in order:
		wanted[slot] = wanted.get(slot, 0) + 1
		if build.tier(slot) < wanted[slot] and build.can_evolve(slot):
			return slot
	for slot in Build.Evolutions.SLOTS:
		if build.can_evolve(slot):
			return slot
	return ""

# Take everything the run owes at its level, with random upgrades.
static func catch_up(run, variation: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variation, 5417])
	while run.experience.pending() > 0:
		var cards: Array[String] = run.build.offer(rng)
		if not cards.is_empty():
			run.take(cards[rng.randi_range(0, cards.size() - 1)])
		run.experience.picks += 1
	var order := plan(variation)
	while run.points() > 0 and run.evolve(next(run.build, order)):
		pass

static func exploit_ready(game) -> bool:
	return game.run.exploit.charges > 0 and game.wave_spawner.preparation_left <= 0.0 and game.player.health > 0

static func reach(run) -> float:
	return run.exploit.call("reach") if run.exploit.has_method("reach") else 10.0

# An Agent is always worth it. Otherwise wait for a crowd.
static func exploit_pays(game, crowd: float) -> bool:
	var p = game.player
	var found := 0.0
	for enemy: Enemy in game.run.within(p.chest(), reach(game.run) * SURE_REACH):
		if enemy.dormant or enemy.arriving > 0.0 or enemy.warded:
			continue
		if enemy.agent:
			return true
		found += 1.0 if enemy.is_fodder else LARGE
	if p.health < p.max_health * HURT:
		crowd = minf(crowd, 2.0)
	return found >= crowd
