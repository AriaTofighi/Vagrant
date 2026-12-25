extends RefCounted

# One way into the next Space. Both contracts lead to the same map and the same
# Agent. The first says which kind of upgrade comes after it. The harder one brings
# a bigger crowd and a tougher Agent, and pays with a rarer upgrade.
const Build = preload("res://run/build.gd")
const Levels = preload("res://run/levels.gd")
const Directory = preload("res://spaces/directory.gd")
const HARD_HEALTH := 1.25
const HARD_CROWD := 2

# The name of the Space, and who waits at the end of it.
var place := ""
var agent := ""
# The kind of upgrade that the two choices after the Agent's own lean towards.
var focus := ""
var hard := false

# The two ways into a Space, by its number in the run. The harder one is second.
static func draw(rng: RandomNumberGenerator, space := 2) -> Array:
	var first := new()
	var second := new()
	for each in [first, second]:
		each.place = Levels.route()[space - 1]
		each.agent = agent_of(space)
	second.hard = true
	first.focus = Build.FAMILIES[rng.randi_range(0, Build.FAMILIES.size() - 1)]
	return [first, second]

static func agent_of(space: int) -> String:
	return Directory.SPACES[Levels.route()[space - 1]].agent
