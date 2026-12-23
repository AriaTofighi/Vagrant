extends RefCounted

# Everything collected during one run. Upgrades change how you play and are
# unique. Salvage supports them and stacks. This file holds the catalogue and
# the passive tuning. arena_run.gd triggers the effects that need the world.
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const Defaults = preload("res://tuning/practice.tres")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")

const UPGRADES := {
	"slipstream": ["Slipstream", "A well-timed grapple release gives 30% fire rate for 2 seconds."],
	"no_fixed_address": ["No Fixed Address", "The faster you move, the harder you hit. Up to 60% more damage."],
	"second_wind": ["Second Wind", "Carry a second air dash."],
	"hard_landing": ["Hard Landing", "Dive into the ground to send out a shockwave."],
	"backdraft": ["Backdraft", "Every air dash leaves an explosion behind you."],
	"kinetic_plating": ["Kinetic Plating", "Start a slide at high speed for a 20-point shield."],
	"dead_air": ["Dead Air", "Hit 50% harder while hovering. Hover drains twice as fast."],
	"bank_shot": ["Bank Shot", "Shots bounce to a second enemy for 60% damage."],
	"chain_reaction": ["Chain Reaction", "Core hits arc to three nearby enemies."],
	"split_round": ["Split Round", "Hits throw two fragments into the enemies behind."],
}
const SALVAGE := {
	"long_line": ["Long Line", "Grapple reaches further"],
	"deep_pockets": ["Deep Pockets", "Bigger magazines"],
	"quick_hands": ["Quick Hands", "Faster reloads and swaps"],
	"spare_tank": ["Spare Tank", "Hover lasts longer"],
	"greased_soles": ["Greased Soles", "Slides hold their speed"],
	"fresh_legs": ["Fresh Legs", "Ground dash recharges faster"],
	"loose_rounds": ["Loose Rounds", "Tricks load more ammo"],
	"thick_coat": ["Thick Coat", "+20 maximum health"],
}
const HEALTH := 100
const COAT := 20
# Wave Arena pays less hover for kills than Free Practice, so floating has to end.
const ARENA_KILL_HOVER := 0.04
const ARENA_DAMAGE_HOVER := 0.0003
const ARENA_MOVE_HOVER := 0.0015
const ARENA_PASSIVE_HOVER := 0.045

var upgrades: Array[String] = []
var salvage: Dictionary[String, int] = {}

static func title(id: String) -> String:
	return UPGRADES[id][0] if UPGRADES.has(id) else SALVAGE[id][0]

static func detail(id: String) -> String:
	return UPGRADES[id][1] if UPGRADES.has(id) else SALVAGE[id][1]

func has(id: String) -> bool:
	return upgrades.has(id)

func count(id: String) -> int:
	return salvage.get(id, 0)

func add(id: String) -> void:
	if UPGRADES.has(id):
		if not upgrades.has(id):
			upgrades.append(id)
	else:
		salvage[id] = count(id) + 1

func pieces() -> int:
	var total := upgrades.size()
	for id in salvage:
		total += salvage[id]
	return total

# Three upgrades the player does not own yet.
func offer(rng: RandomNumberGenerator) -> Array[String]:
	var pool: Array[String] = []
	for id: String in UPGRADES:
		if not upgrades.has(id):
			pool.append(id)
	return draw(pool, 3, rng)

static func draw(pool: Array[String], amount: int, rng: RandomNumberGenerator) -> Array[String]:
	var picks: Array[String] = []
	pool = pool.duplicate()
	while picks.size() < amount and not pool.is_empty():
		picks.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	return picks

# Recompute from the defaults every time so nothing can stack twice.
func apply(motion: Motion, tune: Setup, weapon: Weapon, player: Walker) -> void:
	var base := Motion.new()
	motion.hover_kill_bonus = ARENA_KILL_HOVER
	motion.hover_damage_rate = ARENA_DAMAGE_HOVER
	motion.hover_move_rate = ARENA_MOVE_HOVER
	motion.hover_passive_rate = ARENA_PASSIVE_HOVER
	motion.hover_drain_rate = base.hover_drain_rate * (2.0 if has("dead_air") else 1.0) / (1.0 + 0.3 * count("spare_tank"))
	motion.slide_drag = base.slide_drag * pow(0.65, count("greased_soles"))
	motion.ground_dash_cooldown = base.ground_dash_cooldown * pow(0.72, count("fresh_legs"))
	tune.swing_reach = Defaults.swing_reach + 14.0 * count("long_line")
	var sizes: Array[int] = []
	for size in Weapon.CAPACITY:
		sizes.append(roundi(size * (1.0 + 0.3 * count("deep_pockets"))))
	weapon.enlarge(sizes)
	weapon.handling = 1.0 + 0.25 * count("quick_hands")
	weapon.carbine_falloff = true
	player.max_health = HEALTH + COAT * count("thick_coat")
	player.extra_dashes = 1 if has("second_wind") else 0
	player.spare_dashes = mini(player.spare_dashes, player.extra_dashes)

# Put back everything apply() changes when the player leaves Wave Arena.
static func restore(motion: Motion, tune: Setup, weapon: Weapon, player: Walker) -> void:
	var base := Motion.new()
	for field in ["hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown"]:
		motion.set(field, base.get(field))
	tune.swing_reach = Defaults.swing_reach
	weapon.enlarge(Weapon.CAPACITY)
	weapon.handling = 1.0
	weapon.carbine_falloff = false
	weapon.haste = 1.0
	weapon.damage_scale = 1.0
	player.max_health = HEALTH
	player.health = mini(player.health, HEALTH)
	player.extra_dashes = 0
	player.spare_dashes = 0
	player.shield = 0
	player.shield_left = 0.0
