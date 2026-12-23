extends RefCounted

# One way into the next Space. Both contracts lead to the same map with a
# different Agent at the end of it. The first pays two pieces of salvage. The
# harder one brings a bigger crowd and pays with a rarer upgrade.
const Build = preload("res://run/build.gd")
const EARLY: Array[String] = ["CONSTABLE", "RUNNER", "WITNESS", "INFORMANT", "TURNKEY", "MAGISTRATE"]
const LATE: Array[String] = ["BAILIFF", "SURVEYOR", "LOCKSMITH"]
# Who a first run can meet in Loitering.
const FIRST: Array[String] = ["CONSTABLE", "WITNESS", "TURNKEY"]
const HARD_HEALTH := 1.25
const HARD_CROWD := 2

var agent := ""
# What the Agent drops.
var salvage: Array[String] = []
var hard := false

# Two contracts with different Agents, neither of them met before in this run.
# The harder one is second.
static func draw(rng: RandomNumberGenerator, pool: Array[String], space := 2, met: Array[String] = []) -> Array:
	var open := (EARLY + LATE if space > 2 else EARLY).filter(func(id: String) -> bool: return not met.has(id))
	var first := new()
	var second := new()
	first.agent = open.pop_at(rng.randi_range(0, open.size() - 1))
	second.agent = open.pop_at(rng.randi_range(0, open.size() - 1))
	second.hard = true
	first.salvage = Build.draw(pool, 2, rng)
	return [first, second]

# The Agent of Loitering, where nobody signs for anything.
static func opening(rng: RandomNumberGenerator, anyone: bool) -> String:
	var open := EARLY + LATE if anyone else FIRST
	return open[rng.randi_range(0, open.size() - 1)]
