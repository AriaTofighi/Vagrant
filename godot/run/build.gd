extends RefCounted

# Everything collected during one run. Upgrades change how you play. They are
# grouped into families and rise up to three levels. The second level of a
# shared upgrade makes it stronger, and the third adds something new.
# Salvage supports them. This file holds the catalogue and
# the passive tuning. arena_run.gd triggers the effects that need the world.
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const Defaults = preload("res://tuning/practice.tres")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")

const LEVELS := 3
# Chance of each rarity, relative to the others.
# Evolutions are never drawn. A run offers its gun's two together, once.
const RARITY := {"Common": 10.0, "Rare": 5.0, "Legendary": 2.0, "Evolution": 0.0}
# Owning part of a family makes the rest of it more likely.
const FAMILY_PULL := 0.6
# An upgrade you own comes up this many times as often until it is full.
const OWNED_PULL := 3.0
# The second wave of a Space offers an upgrade for the gun, and the third one for
# everything else.
const GUN_FAMILY := "Shots"
# OWNED only raises what you already have.
# RARE leaves out the common ones, for a hard contract.
# GUN offers the evolution first. GUN_ONLY never does.
enum Pool { ANY, GUN, BODY, OWNED, RARE, GUN_ONLY }
# Title, family, rarity, levels, what it does, and what the top level adds. In
# braces is whatever a level changes, one part for each. The text always says
# everything, so a card for the second level still explains the upgrade.
const UPGRADES := {
	"no_fixed_address": ["No Fixed Address", "Speed", "Common", 3,
		"The faster you move, the harder you hit, up to {60%|90%} more damage.", "Above 30 m/s, you smash straight through smaller enemies."],
	"slipstream": ["Slipstream", "Speed", "Common", 3,
		"Grapple strikes and fast swings give {40%|60%} fire rate for 3 seconds.", "Shots use no ammo while it lasts."],
	"kinetic_plating": ["Kinetic Plating", "Speed", "Common", 3,
		"Start a slide at speed for a {30|50}-point shield.", "The shield explodes when it breaks."],
	"adrenaline": ["Adrenaline", "Speed", "Rare", 2,
		"Momentum fades {40%|60%} slower and adds up to {15%|30%} more damage.", "At full Momentum, you heal while you fight."],
	"sonic_boom": ["Sonic Boom", "Speed", "Rare", 3,
		"Break 32 m/s to send out a shockwave{|, 60% stronger}. Recharges in 2 seconds.", "Stay that fast and it repeats every second."],
	"second_wind": ["Second Wind", "Tricks", "Rare", 3,
		"Carry {a second|a third} air dash.", "Air dashes load a fifth of the magazine."],
	"right_of_entry": ["Right of Entry", "Tricks", "Common", 3,
		"Grapple strikes blast everything around the target{|, 50% harder}, and hit it {twice|three times} as hard.", "Killing with one reloads your gun."],
	"air_miles": ["Air Miles", "Tricks", "Common", 3,
		"Every second in the air adds {20%|35%} damage, up to {60%|105%}.", "Kills in the air heal you."],
	"clean_getaway": ["Clean Getaway", "Tricks", "Rare", 1,
		"Any kill gives back an air dash and some hover.", ""],
	"whiplash": ["Whiplash", "Shots", "Common", 3,
		"Your next few shots after a grapple strike or a fast swing do {double|triple} damage.", "They explode when they hit."],
	"trick_shot": ["Trick Shot", "Shots", "Common", 3,
		"Rounds loaded by a trick hit {35%|55%} harder.", "Kills with them load more of them."],
	"rebound": ["Rebound", "Tricks", "Common", 3,
		"Kick off a wall or a machine to shock the three nearest enemies{|, 60% harder}. Grapple strikes count.", "Each shock jumps on to another enemy."],
	"wall_tax": ["Foot Traffic", "Tricks", "Rare", 3,
		"Each kick off a wall or a machine adds {25%|40%} damage until just after you land, up to five times. Grapple strikes count.", "Landing turns your kicks into a shockwave."],
	"backdraft": ["Backdraft", "Blasts", "Common", 3,
		"Every air dash leaves an explosion behind you{|, 50% stronger}.", "Another goes off where the dash ends."],
	"hard_landing": ["Hard Landing", "Blasts", "Common", 3,
		"Dive into the ground from a height, or after an air dash, to send out a shockwave{|, 50% stronger}.", "Two wider shockwaves follow it."],
	"chain_reaction": ["Chain Reaction", "Blasts", "Rare", 3,
		"Enemies explode when they die{|, 50% harder}. The explosions can set each other off.", "The dying drag others in before they explode."],
	"aftershock": ["Aftershock", "Blasts", "Legendary", 1,
		"Every blast you cause goes off a second time at half strength.", ""],
	"split_round": ["Split Round", "Shots", "Common", 3,
		"Hits throw {two|three} fragments into the enemies behind.", "Fragments that kill split again."],
	"bank_shot": ["Bank Shot", "Shots", "Rare", 3,
		"Shots bounce to {one more enemy|two more enemies} for 60% damage.", "Then they come back to the first enemy."],
	"dead_air": ["Dead Air", "Shots", "Common", 3,
		"Hit {50%|100%} harder while you hover.", "Kills while you hover refill it."],
	"last_call": ["Last Call", "Shots", "Common", 3,
		"The last quarter of a magazine hits {80%|140%} harder.", "The very last round explodes."],
	"live_wire": ["Live Wire", "Shock", "Rare", 3,
		"Your grapple line shocks enemies close to it{|, 65% harder}.", "Letting go sets off a blast where it was hooked."],
	"static_charge": ["Static Charge", "Shock", "Legendary", 1,
		"Anything but a direct shot leaves enemies charged. Your next shot sets it off for 60% more damage.", ""],

	# Each gun has a family of its own, named after it.
	"rail_order": ["Rail Order", "Carbine", "Evolution", 1,
		"Slow, heavy shots that pierce everything in line. Each uses three rounds.", ""],
	"runaway_fire": ["Runaway Fire", "Carbine", "Evolution", 1,
		"Your fire rate climbs while you shoot on the move, up to 70% faster.", ""],
	"paid_in_full": ["Paid in Full", "Carbine", "Common", 3,
		"{Every second|Every} core hit puts a round back.", "Core kills also reload a third of the magazine."],
	"return_address": ["Return Address", "Carbine", "Common", 3,
		"Shots that miss bounce off walls into an enemy for {50%|75%|100%} damage.", ""],
	"marked": ["Marked", "Carbine", "Rare", 3,
		"Every {eighth|sixth|fourth} hit on the same enemy sets off a blast.", ""],
	"final_demand": ["Final Demand", "Shotgun", "Evolution", 1,
		"One heavy slug instead of pellets. Full damage out to 45 m.", ""],
	"both_barrels": ["Both Barrels", "Shotgun", "Evolution", 1,
		"Fire two shells at once. In the air, the kick throws you backwards.", ""],
	"personal_space": ["Personal Space", "Shotgun", "Common", 3,
		"Kills within 8 m load {two|three|four} shells.", ""],
	"heating_bill": ["Heating Bill", "Shotgun", "Rare", 3,
		"Hits set enemies alight for 3 seconds{|, burning 50% hotter|, burning twice as hot}.", "The fire spreads when they die."],
	"air_rights": ["Air Rights", "Shotgun", "Common", 3,
		"In the air, your pattern tightens and reaches {50%|75%|100%} further.", ""],
	"swarm": ["Swarm", "Locator", "Evolution", 1,
		"Darts circle you while you hold fire, then all strike together. They hit 50% harder.", ""],
	"party_line": ["Party Line", "Locator", "Evolution", 1,
		"Darts link the enemies they hit. Hurting one shocks the rest.", ""],
	"forwarding": ["Forwarding", "Locator", "Common", 3,
		"A dart that kills sends {one|two|three} more into other enemies.", ""],
	"knock_knock": ["Knock Knock", "Locator", "Rare", 3,
		"Kick off a wall or a machine to fire {six|nine|twelve} darts at nearby enemies. Grapple strikes count.", ""],
	"late_fees": ["Late Fees", "Locator", "Common", 3,
		"Each dart in an enemy makes the next hit harder, up to {40%|60%|80%}.", ""],
	"sinkhole": ["Sinkhole", "Blaster", "Evolution", 1,
		"Orbs hang where they land and drag enemies in before they burst.", ""],
	"break_clause": ["Break Clause", "Blaster", "Evolution", 1,
		"Every burst scatters four more around it.", ""],
	"raise_the_roof": ["Raise the Roof", "Blaster", "Common", 3,
		"Your own bursts launch you {up|higher|higher still} and give back an air dash. They never hurt.", ""],
	"afterglow": ["Afterglow", "Blaster", "Rare", 3,
		"Bursts leave plasma that burns enemies for 2.5 seconds{|, 50% hotter|, twice as hot}.", ""],
	"growing_concern": ["Growing Concern", "Blaster", "Common", 3,
		"Orbs grow as they fly, up to {40%|60%|80%} bigger and stronger at 30 m.", ""],
}
const FORMS := {
	"rail_order": Weapon.Form.RAIL, "runaway_fire": Weapon.Form.RUNAWAY,
	"final_demand": Weapon.Form.SLUG, "both_barrels": Weapon.Form.DOUBLE,
	"swarm": Weapon.Form.SWARM, "party_line": Weapon.Form.PARTY_LINE,
	"sinkhole": Weapon.Form.SINKHOLE, "break_clause": Weapon.Form.BREAK_CLAUSE,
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
# A run pays less hover for kills than Free Practice, so floating has to end.
const ARENA_KILL_HOVER := 0.04
const ARENA_DAMAGE_HOVER := 0.0003
const ARENA_MOVE_HOVER := 0.0015
const ARENA_PASSIVE_HOVER := 0.045
# A dash is for getting out of trouble. Grapples and kicks keep it coming.
const ARENA_DASH_REST := 1.8

# The run's gun. Upgrades for the other three are never offered.
var gun := Weapon.Kind.CARBINE
# Upgrades and salvage this run cannot offer, because they are not unlocked.
var locked: Array[String] = []
var upgrades: Array[String] = []
var levels: Dictionary[String, int] = {}
var salvage: Dictionary[String, int] = {}

static func title(id: String) -> String:
	return UPGRADES[id][0] if UPGRADES.has(id) else SALVAGE[id][0]

# Everything it does at a level.
static func detail(id: String, at_level := 1) -> String:
	if not UPGRADES.has(id):
		return SALVAGE[id][1]
	at_level = clampi(at_level, 1, top_level(id))
	var words := _fill(UPGRADES[id][4], func(parts: PackedStringArray) -> String: return parts[mini(at_level, parts.size()) - 1])
	var extra: String = UPGRADES[id][5]
	return words + " " + extra if extra != "" and at_level == top_level(id) else words

# The same as rich text for a card, which marks what the next level changes.
static func preview(id: String, owned: int, bright: String, faint: String) -> String:
	var next := mini(owned + 1, top_level(id))
	var words := _fill(UPGRADES[id][4], func(parts: PackedStringArray) -> String:
		var now := parts[mini(next, parts.size()) - 1]
		if owned == 0:
			return "[color=%s]%s[/color]" % [bright, now] if parts.size() > 1 else now
		var before := parts[mini(owned, parts.size()) - 1]
		if before == now:
			return now
		if before == "" or now.begins_with(","):
			return "[color=%s]%s[/color]" % [bright, now]
		return "[color=%s][s]%s[/s][/color] [color=%s]%s[/color]" % [faint, before, bright, now])
	return words

# What the next level adds, when it is the last one.
static func bonus(id: String, owned: int) -> String:
	return UPGRADES[id][5] if owned + 1 == top_level(id) and owned > 0 else ""

static func _fill(words: String, choose: Callable) -> String:
	var out := ""
	for piece in words.split("{"):
		var at := piece.find("}")
		out += piece if at < 0 else choose.call(piece.left(at).split("|")) + piece.substr(at + 1)
	return out

static func family(id: String) -> String:
	return UPGRADES[id][1]

static func rarity(id: String) -> String:
	return UPGRADES[id][2]

static func top_level(id: String) -> int:
	return UPGRADES[id][3]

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

# Set a level directly, for the developer tools. A gun keeps one evolution.
func set_level(id: String, to: int) -> void:
	to = clampi(to, 0, top_level(id))
	if to > 0 and FORMS.has(id) and evolution() != id and evolution() != "":
		set_level(evolution(), 0)
	if to == 0:
		upgrades.erase(id)
		levels.erase(id)
		return
	if not upgrades.has(id):
		upgrades.append(id)
	levels[id] = to

func pieces() -> int:
	var total := 0
	for id in levels:
		total += levels[id]
	for id in salvage:
		total += salvage[id]
	return total

# Whether an upgrade belongs to one gun, and whether it is the one in hand.
static func is_for_gun(id: String) -> bool:
	return Weapon.NAMES.has(family(id))

func fits(id: String) -> bool:
	return not is_for_gun(id) or family(id) == Weapon.NAMES[gun]

func evolution() -> String:
	for id in upgrades:
		if FORMS.has(id):
			return id
	return ""

# Three different upgrades that can still go up, weighted by rarity and family.
func offer(rng: RandomNumberGenerator, pool := Pool.ANY) -> Array[String]:
	if pool == Pool.GUN and evolution() == "":
		var pair: Array[String] = []
		for id: String in FORMS:
			if fits(id):
				pair.append(id)
		return pair
	if pool == Pool.GUN_ONLY:
		pool = Pool.GUN
	if pool == Pool.OWNED and not upgrades.any(func(id: String) -> bool: return level(id) < top_level(id)):
		pool = Pool.ANY
	var families := {}
	for id in upgrades:
		families[family(id)] = families.get(family(id), 0) + 1
	var weights: Dictionary[String, float] = {}
	for id: String in UPGRADES:
		if FORMS.has(id) or not fits(id) or locked.has(id):
			continue
		if pool == Pool.RARE and rarity(id) == "Common":
			continue
		if pool == Pool.OWNED and not has(id):
			continue
		if pool in [Pool.GUN, Pool.BODY] and (family(id) == GUN_FAMILY or is_for_gun(id)) != (pool == Pool.GUN):
			continue
		if level(id) < top_level(id):
			weights[id] = RARITY[rarity(id)] * (1.0 + FAMILY_PULL * mini(3, families.get(family(id), 0))) * (OWNED_PULL if has(id) else 1.0)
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

# Every kind of salvage this run can hand out.
func salvage_pool() -> Array[String]:
	var found: Array[String] = []
	for id: String in SALVAGE:
		if not locked.has(id):
			found.append(id)
	return found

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
	motion.air_dash_rest = ARENA_DASH_REST
	motion.hover_drain_rate = base.hover_drain_rate / (1.0 + 0.3 * count("spare_tank"))
	motion.slide_drag = base.slide_drag * pow(0.65, count("greased_soles"))
	motion.ground_dash_cooldown = base.ground_dash_cooldown * pow(0.72, count("fresh_legs"))
	tune.swing_reach = Defaults.swing_reach + 14.0 * count("long_line")
	var sizes: Array[int] = []
	for size in Weapon.CAPACITY:
		sizes.append(roundi(size * (1.0 + 0.3 * count("deep_pockets"))))
	weapon.enlarge(sizes)
	weapon.handling = 1.0 + 0.25 * count("quick_hands")
	weapon.carbine_falloff = true
	weapon.set_form(FORMS.get(evolution(), Weapon.Form.NONE))
	weapon.growth = pick("growing_concern", [0.4, 0.6, 0.8]) if has("growing_concern") else 0.0
	player.max_health = HEALTH + COAT * count("thick_coat")
	player.extra_dashes = mini(2, level("second_wind"))
	player.spare_dashes = mini(player.spare_dashes, player.extra_dashes)

# Put back everything apply() changes when the player leaves a run.
static func restore(motion: Motion, tune: Setup, weapon: Weapon, player: Walker) -> void:
	var base := Motion.new()
	for field in ["hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown", "air_dash_rest"]:
		motion.set(field, base.get(field))
	tune.swing_reach = Defaults.swing_reach
	weapon.enlarge(Weapon.CAPACITY)
	weapon.handling = 1.0
	weapon.carbine_falloff = false
	weapon.set_form()
	weapon.growth = 0.0
	weapon.choke = 1.0
	weapon.reach = 1.0
	weapon.haste = 1.0
	weapon.damage_scale = 1.0
	weapon.free = false
	player.max_health = HEALTH
	player.health = mini(player.health, HEALTH)
	player.extra_dashes = 0
	player.spare_dashes = 0
	player.shield = 0
	player.shield_left = 0.0
