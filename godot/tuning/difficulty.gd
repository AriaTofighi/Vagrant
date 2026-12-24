extends Resource

# Movement, durability and attack timing scale independently. A faster
# approach must not also shorten a committed attack's dodge window.
const TITLES: Array[String] = ["Standard", "Overclock", "Scorched Deck", "Relentless", "Crossfire", "Vagrant Protocol"]
const MAX_TIER := 5

@export var tier := 0
@export var title := "Standard"
@export var hp_scale := 1.0
@export var move_scale := 1.0
@export var damage_scale := 1.0
@export var windup_scale := 1.0
@export var recovery_scale := 1.0
@export var cooldown_scale := 1.0
@export var armor_multiplier := 0.55
@export var weak_multiplier := 2.0
@export var player_protection := 0.45
@export var kestrel_turn_deg := 42.0
@export var kestrel_double_shot := false
@export var warden_lingering_ring := false
@export var strider_cover_leap := false
@export var director_stagger := 0.60

const TABLE := {
	"hp_scale": [1.00, 1.03, 1.06, 1.09, 1.12, 1.15],
	"move_scale": [1.00, 1.05, 1.09, 1.12, 1.15, 1.18],
	"damage_scale": [1.00, 1.00, 1.00, 1.05, 1.20, 1.25],
	"windup_scale": [1.00, 0.88, 0.85, 0.82, 0.78, 0.75],
	"recovery_scale": [1.00, 0.88, 0.85, 0.82, 0.78, 0.75],
	"cooldown_scale": [1.00, 0.90, 0.86, 0.82, 0.78, 0.75],
	"armor_multiplier": [0.55, 0.55, 0.55, 0.40, 0.40, 0.40],
	"weak_multiplier": [2.00, 2.00, 2.00, 2.25, 2.25, 2.25],
	"player_protection": [0.45, 0.45, 0.45, 0.45, 0.32, 0.30],
	"kestrel_turn_deg": [42.0, 48.0, 55.0, 58.0, 62.0, 65.0],
	"director_stagger": [0.60, 0.50, 0.45, 0.40, 0.35, 0.30],
}

static func label(level: int) -> String:
	level = clampi(level, 0, MAX_TIER)
	return "Tier %d · %s" % [level, TITLES[level]]

static func for_tier(level: int) -> Resource:
	level = clampi(level, 0, MAX_TIER)
	var profile: Resource = (load("res://tuning/difficulty.gd") as GDScript).new()
	profile.tier = level
	profile.title = TITLES[level]
	for field: String in TABLE:
		profile.set(field, TABLE[field][level])
	profile.kestrel_double_shot = level >= 4
	profile.warden_lingering_ring = level >= 2
	profile.strider_cover_leap = level >= 3
	return profile
