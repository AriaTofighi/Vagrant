extends RefCounted

# How a pilot likes to fight, as numbers a search can change. Skill decides how
# well it sees and aims. Style decides what it chooses to do. Without a style,
# the pilot plays exactly as it always has.
# Default, lowest and highest. Rests are in seconds.
const GENES := {
	"distance": [20.0, 4.0, 45.0], # Metres to keep from the target.
	"approach": [1.0, 0.0, 3.0], # How firmly to hold that, against circling.
	"caution": [40.0, 0.0, 100.0], # Below this health, run for the outer terraces.
	"swing_rest": [1.0, 0.3, 5.0], # Multiplies the time between swings.
	"strike_rest": [3.0, 0.2, 12.0], # Between grapples into machines.
	"strike_reach": [35.0, 5.0, 47.0], # Longest strike, in metres.
	"kick_rest": [1.0, 0.2, 8.0], # Between kicks off machines.
	"dash_rest": [1.0, 0.2, 12.0], # Between air dashes.
	"dash_below": [18.0, 0.0, 45.0], # Dash in the air to recover this speed.
	"ground_rest": [0.0, 0.0, 6.0], # Between dashes along the ground.
	"hover": [0.8, 0.0, 1.0], # Share of jumps that hover.
}
# Moves a run can go without. The driver enforces these, not the pilot.
const BANS := ["air_dash", "strike", "kick"]

var distance: float
var approach: float
var caution: float
var swing_rest: float
var strike_rest: float
var strike_reach: float
var kick_rest: float
var dash_rest: float
var dash_below: float
var ground_rest: float
var hover: float
var banned: Array[String] = []

func _init(values := {}, without: Array[String] = []) -> void:
	for gene: String in GENES:
		set(gene, clampf(float(values.get(gene, GENES[gene][0])), GENES[gene][1], GENES[gene][2]))
	banned = without

static func valid(values: Dictionary) -> bool:
	return values.keys().all(func(key: Variant) -> bool: return GENES.has(key) and (values[key] is float or values[key] is int))

func allows(move: String) -> bool:
	return not banned.has(move)

func values() -> Dictionary:
	var found := {}
	for gene: String in GENES:
		found[gene] = get(gene)
	return found
