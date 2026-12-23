extends RefCounted

# One way into the next Space. Every contract leads to the same map with
# different Agents. The harder one pays with a rarer upgrade at the first kill.
const Build = preload("res://run/build.gd")
# The two Agents built on each large machine. A contract takes one of each pair,
# so every hunt mixes a charger, a flier and a wall.
const PAIRS: Array[Array] = [["CONSTABLE", "RUNNER"], ["WITNESS", "INFORMANT"], ["TURNKEY", "MAGISTRATE"]]
const HARD_HEALTH := 1.25
const HARD_GAINS := 1
const HARD_CROWD := 3

var agents: Array[String] = []
# Salvage each Agent carries, in the same order.
var cargo: Array[String] = []
var hard := false

# Two contracts that share no Agent. The harder one is second.
static func draw(rng: RandomNumberGenerator, salvage: Array[String]) -> Array:
	var first := new()
	var second := new()
	second.hard = true
	first.agents = trio(rng)
	for id in first.agents:
		for pair in PAIRS:
			if pair.has(id):
				second.agents.append(pair[1 - pair.find(id)])
	for contract in [first, second]:
		contract.cargo = Build.draw(salvage, 3, rng)
	return [first, second]

# One Agent from each pair, in a random order so their posts change too.
static func trio(rng: RandomNumberGenerator) -> Array[String]:
	var pairs := PAIRS.duplicate()
	var picks: Array[String] = []
	while not pairs.is_empty():
		var pair: Array = pairs.pop_at(rng.randi_range(0, pairs.size() - 1))
		picks.append(pair[rng.randi_range(0, 1)])
	return picks
