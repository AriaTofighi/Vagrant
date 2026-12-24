extends RefCounted

# Everything collected during one run. Upgrades change how you play. They are
# grouped into families and rise up to three levels. Some add a new effect
# at the third level.
# catalogue.gd holds the card text and balance values. This file applies
# passive effects. arena_run.gd handles effects that need the world.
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
# Mixed draws reserve two places for weapon upgrades. The second wave offers three.
const GUN_FAMILY := "Shots"
# These need a specific move, even if the reward affects a gun.
const SPECIAL_MOVES := ["dead_air", "air_rights", "air_miles", "raise_the_roof"]
# These work during ordinary gunplay but still fill the flex slot.
const UTILITY_SHOTS := ["whiplash", "trick_shot"]
# OWNED only raises what you already have.
# RARE leaves out the common ones, for a hard contract.
# GUN offers the evolution first. GUN_ONLY never does.
enum Pool { ANY, GUN, BODY, OWNED, RARE, GUN_ONLY }
const Catalogue = preload("res://run/catalogue.gd")
static var UPGRADES := _group(false)
static var SALVAGE := _group(true)

static func _group(salvage_only: bool) -> Dictionary:
	var result := {}
	for id: String in Catalogue.DATA:
		if (Catalogue.DATA[id].family == "Salvage") == salvage_only:
			result[id] = Catalogue.DATA[id]
	return result

const FORMS := {
	"rail_order": Weapon.Form.RAIL, "runaway_fire": Weapon.Form.RUNAWAY,
	"final_demand": Weapon.Form.SLUG, "both_barrels": Weapon.Form.DOUBLE,
	"swarm": Weapon.Form.SWARM, "party_line": Weapon.Form.PARTY_LINE,
	"sinkhole": Weapon.Form.SINKHOLE, "break_clause": Weapon.Form.BREAK_CLAUSE,
}
const HEALTH := 100
# A run pays less hover for kills than Free Practice, so floating has to end.
const ARENA_KILL_HOVER := 0.04
const ARENA_DAMAGE_HOVER := 0.0003
const ARENA_MOVE_HOVER := 0.0015
const ARENA_PASSIVE_HOVER := 0.045
# A dash is for getting out of trouble. Grapples and wall jumps keep it coming.
const ARENA_DASH_REST := 1.8

# The run's gun. Upgrades for the other three are never offered.
var gun := Weapon.Kind.CARBINE
# Upgrades and salvage this run cannot offer, because they are not unlocked.
var locked: Array[String] = []
var upgrades: Array[String] = []
var levels: Dictionary[String, int] = {}
var salvage: Dictionary[String, int] = {}

static func title(id: String) -> String:
	return Catalogue.DATA[id].name

# One source for combat values, the card preview and the build sheet.
static func _format(id: String, field: String, rank: int, previous := -1, bright := "", faint := "") -> String:
	var words: String = Catalogue.DATA[id][field]
	for key: String in Catalogue.DATA[id].stats:
		var token := "{" + key + "}"
		if not words.contains(token):
			continue
		var suffix := "%" if words.contains(token + "%") else ""
		var value := String.num(Catalogue.value(id, key, rank), 2) + suffix
		var display := value
		if previous >= 0:
			var old := String.num(Catalogue.value(id, key, previous), 2) + suffix
			if previous == 0 or value != old:
				display = "[color=%s]%s[/color]" % [bright, value]
				if previous > 0:
					display = "[color=%s][s]%s[/s][/color] " % [faint, old] + display
		words = words.replace(token + suffix, display)
	return words

# Everything it does at a level.
static func detail(id: String, at_level := 1) -> String:
	at_level = clampi(at_level, 1, top_level(id))
	var words := _format(id, "text", at_level)
	var extra := _format(id, "bonus", at_level)
	return words + " " + extra if extra != "" and at_level == top_level(id) else words

static func preview(id: String, owned: int, bright: String, faint: String) -> String:
	return _format(id, "text", mini(owned + 1, top_level(id)), owned, bright, faint)

static func bonus(id: String, owned: int) -> String:
	return _format(id, "bonus", owned + 1) if owned + 1 == top_level(id) and owned > 0 else ""

static func family(id: String) -> String:
	return Catalogue.DATA[id].family

static func rarity(id: String) -> String:
	return Catalogue.DATA[id].rarity

static func top_level(id: String) -> int:
	return Catalogue.DATA[id].levels

func level(id: String) -> int:
	return levels.get(id, 0)

func stat(id: String, key: String) -> float:
	return Catalogue.value(id, key, level(id))

func percent(id: String, key: String) -> float:
	return stat(id, key) / 100.0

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

static func weapon_pick(id: String) -> bool:
	return (family(id) == GUN_FAMILY or is_for_gun(id)) and not SPECIAL_MOVES.has(id) and not UTILITY_SHOTS.has(id)

func fits(id: String) -> bool:
	return not is_for_gun(id) or family(id) == Weapon.NAMES[gun]

func evolution() -> String:
	for id in upgrades:
		if FORMS.has(id):
			return id
	return ""

# Offer blast and shock bonuses only when the build can trigger them.
# Some upgrades only produce blasts at their last level.
func supports(id: String) -> bool:
	if id not in ["aftershock", "static_charge"]:
		return true
	for owned in upgrades:
		match owned:
			"backdraft", "hard_landing", "chain_reaction", "sonic_boom", "marked", "break_clause":
				return true
			"kinetic_plating", "whiplash", "last_call", "live_wire":
				if level(owned) == 3:
					return true
		if id == "static_charge" and owned in ["bank_shot", "split_round", "return_address",
				"rebound", "live_wire", "party_line"]:
			return true
	return false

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
	var guns: Dictionary[String, float] = {}
	for id: String in UPGRADES:
		if FORMS.has(id) or UPGRADES[id].weight == 0 or not fits(id) or locked.has(id) or not supports(id):
			continue
		# Start with two weapon choices and a broadly useful alternative.
		if pool == Pool.ANY and upgrades.is_empty() and SPECIAL_MOVES.has(id):
			continue
		if pool == Pool.RARE and rarity(id) == "Common":
			continue
		if pool == Pool.OWNED and not has(id):
			continue
		if pool in [Pool.GUN, Pool.BODY] and weapon_pick(id) != (pool == Pool.GUN):
			continue
		if level(id) < top_level(id):
			var weight: float = RARITY[rarity(id)] * UPGRADES[id].weight / 100.0 * (1.0 + FAMILY_PULL * mini(3, families.get(family(id), 0))) * (OWNED_PULL if has(id) else 1.0)
			if SPECIAL_MOVES.has(id):
				weight *= 0.4
			if pool == Pool.ANY and weapon_pick(id):
				guns[id] = weight
			else:
				weights[id] = weight
	var picks: Array[String] = []
	while picks.size() < 3 and (not weights.is_empty() or not guns.is_empty()):
		var choices := guns if weights.is_empty() or (not guns.is_empty() and picks.size() < 2) else weights
		var total := 0.0
		for id in choices:
			total += choices[id]
		var roll := rng.randf() * total
		var chosen := ""
		for id in choices:
			chosen = id
			roll -= choices[id]
			if roll < 0.0:
				break
		picks.append(chosen)
		choices.erase(chosen)
	return picks

# Every kind of salvage this run can hand out.
func salvage_pool() -> Array[String]:
	var found: Array[String] = []
	for id: String in SALVAGE:
		if not locked.has(id) and not (id == "fresh_legs" and count(id) >= 2):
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
	motion.hover_drain_rate = base.hover_drain_rate / (1.0 + percent("spare_tank", "duration_pct") * count("spare_tank"))
	motion.slide_drag = base.slide_drag * pow(percent("greased_soles", "drag_pct"), count("greased_soles"))
	motion.ground_dash_cooldown = maxf(0.65, base.ground_dash_cooldown - stat("fresh_legs", "refund_seconds") * count("fresh_legs"))
	var pace := 1.0 + (percent("quick_step", "speed_pct") if has("quick_step") else 0.0)
	motion.run_speed = base.run_speed * pace
	motion.sprint_speed = base.sprint_speed * pace
	motion.acceleration = base.acceleration * pace * pace
	motion.brake = base.brake * pace * pace
	tune.swing_reach = Defaults.swing_reach + stat("long_line", "range_m") * count("long_line")
	var sizes: Array[int] = []
	for size in Weapon.CAPACITY:
		sizes.append(roundi(size * (1.0 + percent("deep_pockets", "ammo_pct") * count("deep_pockets"))))
	weapon.enlarge(sizes)
	weapon.handling = 1.0 + percent("quick_hands", "handling_pct") * count("quick_hands")
	weapon.carbine_falloff = true
	weapon.set_form(FORMS.get(evolution(), Weapon.Form.NONE))
	weapon.growth = percent("growing_concern", "radius_pct") if has("growing_concern") else 0.0
	player.max_health = HEALTH + int(stat("thick_coat", "health")) * count("thick_coat")
	player.extra_dashes = int(stat("second_wind", "extra_dashes")) if has("second_wind") else 0
	player.spare_dashes = mini(player.spare_dashes, player.extra_dashes)

# Put back everything apply() changes when the player leaves a run.
static func restore(motion: Motion, tune: Setup, weapon: Weapon, player: Walker) -> void:
	var base := Motion.new()
	for field in ["run_speed", "sprint_speed", "acceleration", "brake", "hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown", "air_dash_rest"]:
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
	player.plating = 0
	player.plating_left = 0.0
	player.exit_shield = 0
