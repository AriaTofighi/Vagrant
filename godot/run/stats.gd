extends RefCounted

# The numbers a build changes. Values are worked out from the base every time,
# never adjusted in place, so the order upgrades were taken in cannot matter.
#
#   (base + every "flat") * (1 + the sum of every "add") * each "times" * each "cut"
#
# flat   Adds the value. Percentages stay as percentages.
# add    Adds a share of the base. Shares add up first.
# times  Multiplies by 1 + the value.
# cut    Multiplies by 1 - the value, so several cuts never reach zero.
#
# The result is held to the limits below. A modifier with a condition only
# counts while it holds. The run answers each condition with a strength from 0
# to 1, and the value scales with it.
const Catalogue = preload("res://run/catalogue.gd")

# Name, base, lowest, highest, and how to show it.
const TABLE := {
	"weapon_damage": ["Shot damage", 1.0, 0.1, 12.0, "x"],
	"core_damage": ["Core damage", 1.0, 0.1, 4.0, "x"],
	"fire_rate": ["Fire rate", 1.0, 0.2, 3.5, "x"],
	"reload": ["Reload speed", 1.0, 0.2, 3.0, "x"],
	"magazine": ["Magazine", 1.0, 0.25, 3.0, "x"],
	"crit_chance": ["Critical chance", 0.0, 0.0, 60.0, "%"],
	"crit_damage": ["Critical damage", 50.0, 0.0, 250.0, "+%"],
	"multishot": ["Extra projectile", 0.0, 0.0, 200.0, "%"],
	"pierce": ["Enemies pierced", 0.0, 0.0, 8.0, ""],
	"all_damage": ["All damage", 1.0, 0.1, 5.0, "x"],
	"exploit_damage": ["Exploit damage", 1.0, 0.1, 6.0, "x"],
	"exploit_radius": ["Exploit radius", 1.0, 0.4, 2.0, "x"],
	"exploit_rest": ["Exploit cooldown", 1.0, 0.4, 2.0, "x"],
	"exploit_charges": ["Exploit charges", 1.0, 1.0, 3.0, ""],
	"status": ["Status duration", 1.0, 0.2, 2.5, "x"],
	"health": ["Maximum health", 1.0, 0.3, 3.0, "x"],
	"taken": ["Damage taken", 1.0, 0.4, 2.0, "x"],
	"speed": ["Movement speed", 1.0, 0.5, 1.6, "x"],
	"jump": ["Jump height", 1.0, 0.5, 2.0, "x"],
	"climb": ["Wall climb", 1.0, 0.5, 3.0, "x"],
	"dash_rest": ["Dash cooldown", 1.0, 0.4, 2.0, "x"],
}

class Modifier:
	var stat := ""
	var kind := ""
	var amount := 0.0
	var when := ""
	var from := ""

var modifiers: Array[Modifier] = []
var _steady: Dictionary[String, float] = {}
var _loose: Dictionary[String, bool] = {}

func rebuild(levels: Dictionary[String, int]) -> void:
	modifiers.clear()
	_steady.clear()
	_loose.clear()
	# In a fixed order, so even the last decimal matches.
	var ids := levels.keys()
	ids.sort()
	for id: String in ids:
		for record: Array in Catalogue.DATA[id].mods:
			var next := Modifier.new()
			next.stat = record[0]
			next.kind = record[1]
			next.amount = Catalogue.value(id, record[2], levels[id])
			next.when = record[3] if record.size() > 3 else ""
			next.from = id
			modifiers.append(next)
			if next.when != "":
				_loose[next.stat] = true
	for stat: String in TABLE:
		_steady[stat] = _work_out(stat, Callable())

# Whatever holds right now needs the run. Without it, only what always holds.
func value(stat: String, strength := Callable()) -> float:
	if _steady.is_empty():
		return TABLE[stat][1]
	if not strength.is_valid() or not _loose.has(stat):
		return _steady[stat]
	return _work_out(stat, strength)

func _work_out(stat: String, strength: Callable) -> float:
	var row: Array = TABLE[stat]
	var flat: float = row[1]
	var share := 1.0
	var product := 1.0
	for each in modifiers:
		if each.stat != stat:
			continue
		var amount := each.amount
		if each.when != "":
			if not strength.is_valid():
				continue
			amount *= clampf(strength.call(each.when), 0.0, 1.0)
		match each.kind:
			"flat": flat += amount
			"add": share += amount / 100.0
			"times": product *= 1.0 + amount / 100.0
			"cut": product *= 1.0 - amount / 100.0
	return clampf(flat * share * product, row[2], row[3])

# A number for a sentence. Whole numbers lose the ".0" that Godot adds to them.
static func number(amount: float, places := 2) -> String:
	return String.num(amount, places).trim_suffix(".0")

static func show(stat: String, amount: float) -> String:
	match TABLE[stat][4]:
		"x": return "%d%%" % roundi(amount * 100.0)
		"%": return "%d%%" % roundi(amount)
		"+%": return "+%d%%" % roundi(amount)
	return number(amount, 1)
