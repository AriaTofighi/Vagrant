extends RefCounted

# Everything collected during one run. Upgrades change how you play. They are
# grouped into families and rise up to three levels. Salvage supports them. This file holds the catalogue and
# the passive tuning. arena_run.gd triggers the effects that need the world.
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const Defaults = preload("res://tuning/practice.tres")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")

const LEVELS := 3
# Chance of each rarity, relative to the others.
const RARITY := {"Common": 10.0, "Rare": 5.0, "Legendary": 2.0}
# Owning part of a family makes the rest of it more likely.
const FAMILY_PULL := 0.6
# Title, family, rarity, then one description per level.
const UPGRADES := {
	"no_fixed_address": ["No Fixed Address", "Speed", "Common",
		"The faster you move, the harder you hit. Up to 60% more damage.", "Up to 90% more damage.", "Up to 120% more damage."],
	"slipstream": ["Slipstream", "Speed", "Common",
		"A well-timed grapple release gives 30% fire rate for 2 seconds.", "45% fire rate.", "60% fire rate."],
	"kinetic_plating": ["Kinetic Plating", "Speed", "Common",
		"Start a slide at high speed for a 20-point shield.", "A 35-point shield.", "A 50-point shield."],
	"adrenaline": ["Adrenaline", "Speed", "Rare",
		"Momentum fades 40% slower and adds up to 15% more damage.", "Fades 60% slower and adds up to 30% more damage."],
	"sonic_boom": ["Sonic Boom", "Speed", "Rare",
		"Break 34 m/s to send out a shockwave. Recharges in 3 seconds.", "A bigger, stronger shockwave.", "Recharges in 1.5 seconds."],
	"second_wind": ["Second Wind", "Tricks", "Rare",
		"Carry a second air dash.", "Carry a third air dash."],
	"clean_getaway": ["Clean Getaway", "Tricks", "Rare",
		"Any kill gives back an air dash and some hover."],
	"whiplash": ["Whiplash", "Tricks", "Common",
		"Your next shot after a well-timed grapple release does double damage.", "Triple damage.", "Four times the damage."],
	"trick_shot": ["Trick Shot", "Tricks", "Common",
		"Rounds loaded by a trick hit 35% harder.", "They hit 55% harder.", "They hit 75% harder."],
	"rebound": ["Rebound", "Tricks", "Common",
		"A wall kick shocks the three nearest enemies.", "Half as strong again.", "Twice the first shock."],
	"wall_tax": ["Wall Tax", "Tricks", "Rare",
		"Each wall kick adds 20% damage until you land. Up to five kicks.", "30% per kick.", "40% per kick."],
	"backdraft": ["Backdraft", "Blasts", "Common",
		"Every air dash leaves an explosion behind you.", "A bigger, stronger explosion.", "Bigger and stronger again."],
	"hard_landing": ["Hard Landing", "Blasts", "Common",
		"Dive into the ground to send out a shockwave.", "A bigger, stronger shockwave.", "Bigger and stronger again."],
	"chain_reaction": ["Chain Reaction", "Blasts", "Rare",
		"Enemies explode when they die. The explosions can set each other off.", "Bigger, stronger explosions.", "Bigger and stronger again."],
	"aftershock": ["Aftershock", "Blasts", "Legendary",
		"Every blast you cause goes off a second time at half strength."],
	"split_round": ["Split Round", "Shots", "Common",
		"Hits throw two fragments into the enemies behind.", "Three fragments.", "Four fragments."],
	"bank_shot": ["Bank Shot", "Shots", "Rare",
		"Shots bounce to a second enemy for 60% damage.", "They bounce twice.", "They bounce three times."],
	"dead_air": ["Dead Air", "Shots", "Common",
		"Hit 50% harder while you hover. Hover drains twice as fast.", "Hit 75% harder.", "Hit 100% harder."],
	"last_call": ["Last Call", "Shots", "Common",
		"The last quarter of a magazine hits 60% harder.", "90% harder.", "120% harder."],
	"live_wire": ["Live Wire", "Shock", "Rare",
		"Your grapple line shocks enemies close to it.", "Stronger shocks.", "Stronger again."],
	"static_charge": ["Static Charge", "Shock", "Legendary",
		"Anything but a direct shot leaves enemies charged. Your next shot sets it off for 60% more damage."],
}
const SALVAGE := {
	"long_line": ["Long Line", "Grapple reaches further"],
	"deep_pockets": ["Deep Pockets", "Bigger magazines"],
	"quick_hands": ["Quick Hands", "Faster reloads"],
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
var levels: Dictionary[String, int] = {}
var salvage: Dictionary[String, int] = {}

static func title(id: String) -> String:
	return UPGRADES[id][0] if UPGRADES.has(id) else SALVAGE[id][0]

# What taking one more of this does, given how many are owned already.
static func detail(id: String, at_level := 1) -> String:
	return UPGRADES[id][2 + clampi(at_level, 1, top_level(id))] if UPGRADES.has(id) else SALVAGE[id][1]

static func family(id: String) -> String:
	return UPGRADES[id][1]

static func rarity(id: String) -> String:
	return UPGRADES[id][2]

static func top_level(id: String) -> int:
	return UPGRADES[id].size() - 3

func level(id: String) -> int:
	return levels.get(id, 0)

# Pick the value for the owned level.
func pick(id: String, values: Array) -> float:
	return values[clampi(level(id), 1, values.size()) - 1]

func has(id: String) -> bool:
	return upgrades.has(id)

func count(id: String) -> int:
	return salvage.get(id, 0)

func add(id: String) -> void:
	if UPGRADES.has(id):
		if not upgrades.has(id):
			upgrades.append(id)
		levels[id] = mini(level(id) + 1, top_level(id))
	else:
		salvage[id] = count(id) + 1

func pieces() -> int:
	var total := 0
	for id in levels:
		total += levels[id]
	for id in salvage:
		total += salvage[id]
	return total

# Three different upgrades that can still go up, weighted by rarity and family.
func offer(rng: RandomNumberGenerator) -> Array[String]:
	var families := {}
	for id in upgrades:
		families[family(id)] = families.get(family(id), 0) + 1
	var weights: Dictionary[String, float] = {}
	for id: String in UPGRADES:
		if level(id) < top_level(id):
			weights[id] = RARITY[rarity(id)] * (1.0 + FAMILY_PULL * mini(3, families.get(family(id), 0)))
	var picks: Array[String] = []
	while picks.size() < 3 and not weights.is_empty():
		var total := 0.0
		for id in weights:
			total += weights[id]
		var roll := rng.randf() * total
		var chosen := ""
		for id in weights:
			chosen = id
			roll -= weights[id]
			if roll < 0.0:
				break
		picks.append(chosen)
		weights.erase(chosen)
	return picks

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
	player.extra_dashes = level("second_wind")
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
