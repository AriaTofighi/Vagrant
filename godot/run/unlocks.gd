extends RefCounted

# Options earned between runs. None of them is permanent power. Each one only
# adds something new that a run can offer.
const SAVE := "user://unlocks-v1.dat"
# Saves an earlier version wrote. Anyone with one has had every gun already.
const EARLIER: Array[String] = ["user://practice.cfg", "user://hunt-v2.dat", "user://hunt-v1.dat", "user://progression-v1.dat"]
# Name, then what earns it.
const Catalogue = preload("res://run/catalogue.gd")
const LOCKED := {
	"locator": ["Locator", "Bring down an Agent."],
	"blaster": ["Blaster", "Clear a Space."],
	"sonic_boom": [Catalogue.DATA["sonic_boom"].name, "Dodge 8 bolts at close range in one run."],
	"wall_tax": [Catalogue.DATA["wall_tax"].name, "Defeat 5 enemies within 12 m in one run."],
	"aftershock": [Catalogue.DATA["aftershock"].name, "Defeat five enemies within two seconds."],
	"static_charge": [Catalogue.DATA["static_charge"].name, "Land 12 core hits in one run."],
	"thick_coat": [Catalogue.DATA["thick_coat"].name, "Clear a Space without dropping below half health."],
	"transfers": ["Transfers", "Beat the Landlord. Any Agent can then turn up in Loitering."],
}
const GUNS := {"Locator": "locator", "Blaster": "blaster"}
# What a seed has to remember, one bit each. Bit zero is retired. Only add to the end.
const SEEDED: Array[String] = ["", "sonic_boom", "wall_tax", "aftershock", "static_charge", "thick_coat", "transfers"]
# Everything but transfers. Tools use it, so they always meet the same Agents.
const USUAL := 0x3F

# Empty never saves.
var path := SAVE
var open: Array[String] = []
var save_failed := false

func has(id: String) -> bool:
	return not LOCKED.has(id) or open.has(id)

func has_gun(title: String) -> bool:
	return not GUNS.has(title) or open.has(GUNS[title])

# Returns true when this is news.
func earn(id: String) -> bool:
	if has(id):
		return false
	open.append(id)
	save_data()
	return true

func earn_all() -> void:
	open.assign(LOCKED.keys())
	save_data()

# The options a new run draws from, as bits.
func pool() -> int:
	var bits := 0
	for i in SEEDED.size():
		if open.has(SEEDED[i]):
			bits |= 1 << i
	return bits

static func in_pool(bits: int, id: String) -> bool:
	var at := SEEDED.find(id)
	return at < 0 or bits & (1 << at) != 0

static func missing(bits: int) -> Array[String]:
	return SEEDED.filter(func(id: String) -> bool: return id != "" and not in_pool(bits, id))

func save_data() -> void:
	if path == "":
		return
	save_failed = true
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_var(open)
	var ok := file.get_error() == OK
	file.close()
	if ok:
		save_failed = DirAccess.rename_absolute(path + ".tmp", path) != OK

func load_data(earlier := EARLIER) -> void:
	open.clear()
	if not FileAccess.file_exists(path):
		if earlier.any(func(old: String) -> bool: return FileAccess.file_exists(old)):
			open.assign(GUNS.values())
		save_data()
		return
	var file := FileAccess.open(path, FileAccess.READ)
	var data = file.get_var(false) if file else null
	if data is Array:
		for id in data:
			if id is String and LOCKED.has(id) and not open.has(id):
				open.append(id)
