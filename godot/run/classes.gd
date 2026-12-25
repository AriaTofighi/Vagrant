extends RefCounted

# Every class and the three things that make one: an Exploit, a dash and a
# passive. Any class can carry any weapon. Keep the data block valid JSON.
#
# To add a class, add a record to CLASSES, a record to PARTS for each new part
# with its script in SCRIPTS, and an evolution path in evolutions.gd.
const Part = preload("res://run/part.gd")
const Stats = preload("res://run/stats.gd")
const FIRST := "glitch"

const CLASSES := {
	"glitch": {"name": "Glitch", "line": "Slips through machines and breaks them from the inside.", "exploit": "emp", "movement": "phase_dash", "passive": "desync"}
}

const PARTS := {
	"emp": {"name": "EMP", "text": "A pulse around you for {damage} base damage within {radius} m. It slows enemies by {slow_pct}% for {slow_time}s.", "stats": {"cooldown": 9, "damage": 90, "radius": 11, "slow_pct": 40, "slow_time": 2.5}},
	"phase_dash": {"name": "Phase Dash", "text": "Pass through enemies while you dash. Only hazards on the ground can hurt you.", "stats": {"linger": 0.06}},
	"desync": {"name": "Desync", "text": "Your Exploit marks enemies for {duration}s. You can see them through walls. Your shots deal {damage_pct}% more damage to them.", "stats": {"duration": 2, "damage_pct": 10}}
}

const SCRIPTS := {
	"emp": "res://run/glitch/emp.gd",
	"phase_dash": "res://run/glitch/phase_dash.gd",
	"desync": "res://run/glitch/desync.gd",
}

static func value(part: String, key: String) -> float:
	return PARTS[part].stats[key]

static func title(part: String) -> String:
	return PARTS[part].name

static func detail(part: String) -> String:
	var words: String = PARTS[part].text
	for key: String in PARTS[part].stats:
		words = words.replace("{" + key + "}", Stats.number(PARTS[part].stats[key]))
	return words

# Loaded by path, because a part's script reads the run that owns it.
static func make(part: String, run) -> Part:
	return load(SCRIPTS[part]).new(run)
