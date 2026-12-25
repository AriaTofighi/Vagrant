extends RefCounted

# One player's build: a class, a weapon, regular upgrades and evolutions.
#   catalogue.gd   regular upgrades      stats.gd   how their numbers add up
#   evolutions.gd  the evolution paths   classes.gd what a class brings
#   levels.gd      offer weights, levels and points
# Those files never change during a run. This one holds what has been chosen,
# draws offers and applies the results to the player and the weapon. Effects
# that need the world are in combat.gd and the class parts.
const Motion = preload("res://tuning/motion.gd")
const Setup = preload("res://tuning/setup.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Catalogue = preload("res://run/catalogue.gd")
const Evolutions = preload("res://run/evolutions.gd")
const Classes = preload("res://run/classes.gd")
const Levels = preload("res://run/levels.gd")
const Stats = preload("res://run/stats.gd")

const UPGRADES := Catalogue.DATA
const RARITIES: Array[String] = ["Common", "Rare", "Epic", "Legendary"]
const FAMILIES: Array[String] = ["Weapon", "Exploit", "Movement", "Stat"]
const CHOICES := 3
# While a build is this small, one card is always a way to deal damage.
const OPENING := 4
const OFFENSIVE: Array[String] = ["Weapon", "Exploit"]
const MAX_SHARED_TAGS := 3
const HEALTH := 100
# A run pays less hover for kills than Free Practice, so floating has to end.
const ARENA_KILL_HOVER := 0.04
const ARENA_DAMAGE_HOVER := 0.0003
const ARENA_MOVE_HOVER := 0.0015
const ARENA_PASSIVE_HOVER := 0.045
# Seconds before the ground gives an air dash back, so dashing alone does not
# carry a fight.
const AIR_DASH_REST := 1.1
const TOUCHED: Array[String] = ["run_speed", "sprint_speed", "acceleration", "brake", "hover_kill_bonus", "hover_damage_rate",
	"hover_move_rate", "hover_passive_rate", "ground_dash_cooldown", "air_dash_rest", "climb_time", "climb_speed",
	"jump", "dash_duration"]

var class_id := Classes.FIRST
# The run's weapon. Upgrades for the others are never offered.
var gun := Weapon.Kind.CARBINE
# Upgrades this run cannot offer, because they are not unlocked.
var locked: Array[String] = []
# In the order they were taken, for display. Nothing else depends on it.
var upgrades: Array[String] = []
var levels: Dictionary[String, int] = {}
# Evolution tiers by slot.
var tiers: Dictionary[String, int] = {}
var stats := Stats.new()

# --- Regular upgrades ----------------------------------------------------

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
		var value := Stats.number(Catalogue.value(id, key, rank)) + suffix
		var display := value
		if previous >= 0:
			var old := Stats.number(Catalogue.value(id, key, previous)) + suffix
			if previous == 0 or value != old:
				display = "[color=%s]%s[/color]" % [bright, value]
				if previous > 0:
					display = "[color=%s]%s →[/color] " % [faint, old] + display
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

# What the top level adds, once this pick reaches it.
static func bonus(id: String, owned: int) -> String:
	return _format(id, "bonus", owned + 1) if owned + 1 == top_level(id) else ""

static func family(id: String) -> String:
	return Catalogue.DATA[id].family

static func rarity(id: String) -> String:
	return Catalogue.DATA[id].rarity

static func top_level(id: String) -> int:
	return int(Catalogue.DATA[id].levels)

# Upgrades by family, in the order of the families.
func by_family() -> Dictionary:
	var groups := {}
	for one in FAMILIES:
		var some := upgrades.filter(func(id: String) -> bool: return family(id) == one)
		if not some.is_empty():
			groups[one] = some
	return groups

static func numeral(rank: int) -> String:
	return ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"][clampi(rank, 0, 10)]

func level(id: String) -> int:
	return levels.get(id, 0)

func top(id: String) -> bool:
	return level(id) == top_level(id)

func stat(id: String, key: String) -> float:
	return Catalogue.value(id, key, level(id))

func percent(id: String, key: String) -> float:
	return stat(id, key) / 100.0

func has(id: String) -> bool:
	return levels.has(id)

func add(id: String) -> void:
	set_level(id, level(id) + 1)

func set_level(id: String, to: int) -> void:
	to = clampi(to, 0, top_level(id))
	if to == 0:
		upgrades.erase(id)
		levels.erase(id)
	else:
		if not upgrades.has(id):
			upgrades.append(id)
		levels[id] = to
	stats.rebuild(levels)

func pieces() -> int:
	var total := 0
	for id in levels:
		total += levels[id]
	return total

func fits(id: String) -> bool:
	var guns: Array = Catalogue.DATA[id].guns
	return guns.is_empty() or guns.has(Weapon.NAMES[gun])

func has_tag(tag: String) -> bool:
	return upgrades.any(func(id: String) -> bool: return Catalogue.DATA[id].tags.has(tag))

# Whether the next level of an upgrade can be offered to this build.
func eligible(id: String) -> bool:
	var data: Dictionary = Catalogue.DATA[id]
	if data.weight <= 0 or top(id) or not fits(id) or locked.has(id):
		return false
	if data.excludes.any(func(other: String) -> bool: return has(other)):
		return false
	return has(id) or data.needs.is_empty() \
		or data.needs.any(func(need: String) -> bool: return has(need) or has_tag(need))

# How likely an upgrade is next to others of its rarity and family.
func pull(id: String) -> float:
	var shared := 0
	for tag: String in Catalogue.DATA[id].tags:
		if has_tag(tag):
			shared += 1
	return Catalogue.DATA[id].weight / 100.0 * (1.0 + Levels.DATA.tag_pull * mini(MAX_SHARED_TAGS, shared)) \
		* (float(Levels.DATA.owned_pull) if has(id) else 1.0)

# Three different upgrades. Each card rolls its rarity, then its family, then
# the upgrade, so a rarity or family with more entries is not more likely. A
# favour is a lowest rarity or a family that these cards keep to while they can.
# tools/studio/rules.py repeats these rules for simulated picks. Change both.
func offer(rng: RandomNumberGenerator, favour := "") -> Array[String]:
	var open: Array[String] = []
	for id: String in Catalogue.DATA:
		if eligible(id):
			open.append(id)
	var picks: Array[String] = []
	while picks.size() < CHOICES and not open.is_empty():
		var from := open
		if RARITIES.has(favour):
			from = _or_all(open.filter(func(id: String) -> bool: return RARITIES.find(rarity(id)) >= RARITIES.find(favour)), open)
		elif FAMILIES.has(favour) and picks.size() < CHOICES - 1:
			# The last card is always free, so nobody is steered into a corner.
			from = _or_all(open.filter(func(id: String) -> bool: return family(id) == favour), open)
		if picks.is_empty() and favour == "" and pieces() < OPENING:
			from = _or_all(open.filter(func(id: String) -> bool: return OFFENSIVE.has(family(id))), open)
		var chosen := _roll(rng, from)
		picks.append(chosen)
		open.erase(chosen)
	return picks

static func _or_all(some: Array[String], all: Array[String]) -> Array[String]:
	return all if some.is_empty() else some

func _roll(rng: RandomNumberGenerator, from: Array[String]) -> String:
	var kinds := {}
	for id in from:
		kinds[rarity(id)] = float(Levels.DATA.rarity[rarity(id)])
	var kind: String = weighted(rng, kinds)
	var families := {}
	for id in from:
		if rarity(id) == kind:
			families[family(id)] = float(Levels.DATA.family[family(id)])
	var part: String = weighted(rng, families)
	var ids := {}
	for id in from:
		if rarity(id) == kind and family(id) == part:
			ids[id] = pull(id)
	return weighted(rng, ids)

static func weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for key: String in weights:
		total += weights[key]
	var roll := rng.randf() * total
	var chosen := ""
	for key: String in weights:
		chosen = key
		roll -= weights[key]
		if roll < 0.0:
			break
	return chosen

# --- Evolutions ----------------------------------------------------------

func part(slot: String) -> String:
	return Classes.CLASSES[class_id][slot.to_lower()]

# The evolution path in a slot. The weapon's comes with the weapon, and the
# other three with the class.
func path(slot: String) -> String:
	return Evolutions.path_of(Weapon.NAMES[gun] if slot == "Weapon" else Classes.title(part(slot)))

func tier(slot: String) -> int:
	return tiers.get(slot, 0)

func evolved(slot: String, key: String, at_tier: int) -> float:
	return Evolutions.value(path(slot), at_tier, key)

func spent() -> int:
	var total := 0
	for slot in tiers:
		total += tiers[slot]
	return total

func can_evolve_any() -> bool:
	return Evolutions.SLOTS.any(can_evolve)

func can_evolve(slot: String) -> bool:
	return Evolutions.SLOTS.has(slot) and tier(slot) < Evolutions.TIERS

func evolve(slot: String) -> bool:
	if not can_evolve(slot):
		return false
	tiers[slot] = tier(slot) + 1
	return true

# For developer tools and tests: every slot at once.
func set_tiers(to: Array) -> void:
	tiers.clear()
	for i in Evolutions.SLOTS.size():
		if to[i] > 0:
			tiers[Evolutions.SLOTS[i]] = clampi(to[i], 0, Evolutions.TIERS)

# --- Showing it to friends -----------------------------------------------

func pack() -> Array:
	return [class_id, gun, upgrades.map(func(id: String) -> Array: return [id, level(id)]), Evolutions.SLOTS.map(tier)]

# The build another player sent, or null when it is not one.
static func unpack(data: Array):
	if data.size() != 4 or not data[0] is String or not data[1] is int or not data[2] is Array or not data[3] is Array:
		return null
	if not Classes.CLASSES.has(data[0]) or data[1] < 0 or data[1] >= Weapon.NAMES.size() \
			or data[2].size() > UPGRADES.size() or data[3].size() != Evolutions.SLOTS.size():
		return null
	for each: Variant in data[2]:
		if not each is Array or each.size() != 2 or not each[0] is String or not each[1] is int or not UPGRADES.has(each[0]):
			return null
	if not data[3].all(func(each: Variant) -> bool: return each is int):
		return null
	var build := new()
	build.class_id = data[0]
	build.gun = data[1]
	for each: Array in data[2]:
		build.set_level(each[0], each[1])
	build.set_tiers(data[3])
	return build

# --- Applying ------------------------------------------------------------

# Everything is worked out from the defaults, so nothing can stack twice.
func apply(motion: Motion, weapon: Weapon, player: Walker) -> void:
	var base := Motion.new()
	stats.rebuild(levels)
	motion.hover_kill_bonus = ARENA_KILL_HOVER
	motion.hover_damage_rate = ARENA_DAMAGE_HOVER
	motion.hover_move_rate = ARENA_MOVE_HOVER
	motion.hover_passive_rate = ARENA_PASSIVE_HOVER
	var dash_rest := stats.value("dash_rest")
	motion.air_dash_rest = AIR_DASH_REST * dash_rest
	motion.ground_dash_cooldown = base.ground_dash_cooldown * dash_rest
	motion.climb_time = base.climb_time * stats.value("climb")
	motion.climb_speed = base.climb_speed
	motion.dash_duration = base.dash_duration * (1.0 + (percent("fast_recovery", "distance_pct") if top("fast_recovery") else 0.0))
	motion.jump = base.jump * sqrt(stats.value("jump"))
	set_pace(motion, stats.value("speed"))
	var sizes: Array[int] = []
	for size in Weapon.CAPACITY:
		sizes.append(maxi(2, roundi(size * stats.value("magazine"))))
	weapon.enlarge(sizes)
	weapon.handling = stats.value("reload")
	weapon.carbine_falloff = true
	weapon.set_form(form())
	player.max_health = maxi(1, roundi(HEALTH * stats.value("health")))
	player.extra_jumps = 1 if top("low_gravity") else 0
	player.extra_dashes = int(evolved("Movement", "dashes", 2)) if tier("Movement") > 1 else 0
	player.spare_dashes = mini(player.spare_dashes, player.extra_dashes)

static var _BASE_MOTION := Motion.new()

# Speed changes during a fight, so it is set apart from everything else.
static func set_pace(motion: Motion, pace: float) -> void:
	motion.run_speed = _BASE_MOTION.run_speed * pace
	motion.sprint_speed = _BASE_MOTION.sprint_speed * pace
	motion.acceleration = _BASE_MOTION.acceleration * pace * pace
	motion.brake = _BASE_MOTION.brake * pace * pace

# How the weapon itself behaves. Everything else a path does is in combat.gd.
func form() -> Weapon.Form:
	match gun:
		Weapon.Kind.SHOTGUN: return Weapon.Form.DOUBLE if tier("Weapon") > 0 else Weapon.Form.NONE
		Weapon.Kind.BOW: return Weapon.Form.VOLLEY if tier("Weapon") > 2 else Weapon.Form.NONE
		Weapon.Kind.BLASTER: return Weapon.Form.SINKHOLE if tier("Weapon") > 1 else Weapon.Form.NONE
	return Weapon.Form.NONE

# Put back everything apply() changes when the player leaves a run.
static func restore(motion: Motion, weapon: Weapon, player: Walker) -> void:
	for field in TOUCHED:
		motion.set(field, _BASE_MOTION.get(field))
	weapon.enlarge(Weapon.CAPACITY)
	weapon.handling = 1.0
	weapon.carbine_falloff = false
	weapon.set_form()
	weapon.haste = 1.0
	weapon.damage_scale = 1.0
	player.max_health = HEALTH
	player.health = mini(player.health, HEALTH)
	player.extra_jumps = 0
	player.extra_dashes = 0
	player.spare_dashes = 0
	player.plating = 0
	player.plating_left = 0.0
	player.overflow = 0
	player.phasing = 0.0
