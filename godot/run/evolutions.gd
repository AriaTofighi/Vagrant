extends RefCounted

# Evolution paths, three tiers each. A run has four points for all of them.
# Edit with Open Vagrant Studio.cmd. Keep the data block valid JSON.
#
# slot   What the path improves: Weapon, Exploit, Movement or Passive.
# owner  The weapon, Exploit, dash or passive it belongs to.
# tiers  Taken in order, and each keeps what came before. {key} reads stats.
#
# The code behind a path asks build.tier(slot), so a new path for a new class
# needs a record here and its behaviour, and no change to the points or screens.
const Stats = preload("res://run/stats.gd")
const SLOTS: Array[String] = ["Weapon", "Exploit", "Movement", "Passive"]
const TIERS := 3

const DATA := {
	"carbine": {"slot": "Weapon", "owner": "Carbine", "tiers": [{"name": "Smart Rounds", "text": "Every {hits} hits launch a round that finds another enemy for {damage_pct}% damage. Core hits count twice.", "stats": {"hits": 5, "damage_pct": 100}}, {"name": "Volatile Rounds", "text": "Smart Rounds explode for {damage} base damage within {radius} m.", "stats": {"damage": 45, "radius": 4.5}}, {"name": "Missile Barrage", "text": "Every {rounds}rd Smart Round is a missile instead. It strikes the enemy you hit for {damage} base damage within {radius} m.", "stats": {"rounds": 3, "damage": 220, "radius": 7}}]},
	"shotgun": {"slot": "Weapon", "owner": "Shotgun", "tiers": [{"name": "Both Barrels", "text": "Fire two shells at once for {power}x damage. In the air, the kick throws you backwards.", "stats": {"power": 2.3, "cadence": 1.25}}, {"name": "Shrapnel", "text": "Land {pellets} pellets in one blast to throw {fragments} fragments into nearby enemies. Each deals {damage_pct}% of the hit.", "stats": {"pellets": 7, "fragments": 4, "damage_pct": 25, "radius": 11}}, {"name": "Final Demand", "text": "Every {blasts}rd blast adds a heavy slug for {damage} base damage. It goes through everything within {width} m of its path, out to {range_m} m.", "stats": {"blasts": 3, "damage": 250, "range_m": 45, "width": 2.5}}]},
	"bow": {"slot": "Weapon", "owner": "Bow", "tiers": [{"name": "Party Line", "text": "Fully drawn arrows link up to {linked} enemies around the one they hit. Arrow hits deal {damage_pct}% damage to the others on the line.", "stats": {"damage_pct": 30, "linked": 4}}, {"name": "Conference Call", "text": "Every {hits}rd arrow that hits sends another into every linked enemy for {damage_pct}% damage.", "stats": {"hits": 3, "damage_pct": 35}}, {"name": "Swarm", "text": "Keep holding a full draw to nock up to {arrows} more arrows. Each one finds an enemy for {damage_pct}% damage.", "stats": {"arrows": 4, "damage_pct": 60}}]},
	"blaster": {"slot": "Weapon", "owner": "Blaster", "tiers": [{"name": "Break Clause", "text": "Each burst scatters four more for {damage} base damage each.", "stats": {"damage": 36}}, {"name": "Sinkhole", "text": "Orbs cling to what they hit and drag enemies in before they burst. They deal {power}x damage.", "stats": {"power": 1.6, "cadence": 1.25}}, {"name": "Demolition Order", "text": "Bursts plant a charge on every enemy they hit. It goes off {delay}s later for {damage} base damage within {radius} m.", "stats": {"delay": 1.1, "damage": 80, "radius": 5.5}}]},
	"emp": {"slot": "Exploit", "owner": "EMP", "tiers": [{"name": "Echo Pulse", "text": "A second pulse follows {delay}s later at {damage_pct}% damage. It slows and marks again.", "stats": {"delay": 2, "damage_pct": 50}}, {"name": "Magnetic Field", "text": "The EMP leaves a field that drags enemies in for {duration}s. Large machines resist it and Agents only slow down.", "stats": {"duration": 2.5, "pull": 13}}, {"name": "System Collapse", "text": "The field implodes for {damage} base damage, plus {each} for each enemy caught, up to {limit}.", "stats": {"damage": 260, "each": 30, "limit": 10}}]},
	"phase_dash": {"slot": "Movement", "owner": "Phase Dash", "tiers": [{"name": "Afterimage", "text": "Dashes leave a copy of you for {duration}s. It fires your weapon at {damage_pct}% damage.", "stats": {"duration": 2, "damage_pct": 40, "clones": 1}}, {"name": "Parallel Processing", "text": "Gain another dash and keep {clones} copies at once. Their shots gain your damage bonuses and on-hit effects.", "stats": {"clones": 3, "dashes": 1}}, {"name": "Distributed Execution", "text": "Copies repeat your Exploit at {damage_pct}% power.", "stats": {"damage_pct": 50}}]},
	"desync": {"slot": "Passive", "owner": "Desync", "tiers": [{"name": "Vulnerability", "text": "Marks last {duration}s. The shot damage bonus against marked enemies increases to {damage_pct}%.", "stats": {"duration": 5, "damage_pct": 25}}, {"name": "Contagion", "text": "Killing a marked enemy marks {spread} more within {radius} m and renews their marks.", "stats": {"spread": 3, "radius": 14}}, {"name": "Corrupted Network", "text": "{damage_pct}% of your shot damage to a marked enemy also hits {limit} other marked enemies.", "stats": {"damage_pct": 15, "limit": 8}}]}
}

static func value(path: String, tier: int, key: String) -> float:
	return DATA[path].tiers[tier - 1].stats[key]

static func title(path: String, tier: int) -> String:
	return DATA[path].tiers[tier - 1].name

static func detail(path: String, tier: int) -> String:
	var step: Dictionary = DATA[path].tiers[tier - 1]
	var words: String = step.text
	for key: String in step.stats:
		words = words.replace("{" + key + "}", Stats.number(step.stats[key]))
	return words

# The path an owner improves, for a weapon or one part of a class.
static func path_of(owner: String) -> String:
	for path: String in DATA:
		if DATA[path].owner == owner:
			return path
	return ""
