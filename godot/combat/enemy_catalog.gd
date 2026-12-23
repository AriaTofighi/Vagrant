extends RefCounted

# Every enemy type in the game, by ID. To add one, write its script in
# combat/enemies/ and give it an entry here. Waves and squads refer to these
# IDs. Health, attacks and hitboxes stay in the enemy's own script.
const Enemy = preload("res://combat/enemy.gd")

# script      The enemy's class.
# drop_time   Seconds its Wave Arena beacon warns before it arrives.
# flying      Spawns in the air, and its position is its center, not its feet.
# heavy       Lower-pitched arrival sounds.
# agent       A mini-boss. It leads its wave and never carries salvage.
# arena_hp    Health in Wave Arena, when it differs from the script's.
# hunt_hp     Health of an Agent in the first Space of a hunt.
# title       An Agent's name.
const ENEMIES := {
	"SKITTERER": {"script": preload("res://combat/enemies/skitterer.gd"), "drop_time": 0.90},
	"WEAVER": {"script": preload("res://combat/enemies/weaver.gd"), "drop_time": 1.25, "flying": true},
	"STRIDER": {"script": preload("res://combat/enemies/strider.gd"), "drop_time": 1.45},
	"KESTREL": {"script": preload("res://combat/enemies/kestrel.gd"), "drop_time": 1.45, "flying": true},
	# Wave Arena moves quickly, so its Wardens fall faster than in Free Practice.
	"WARDEN": {"script": preload("res://combat/enemies/warden.gd"), "drop_time": 1.45, "heavy": true, "arena_hp": 800},
	"CONSTABLE": {"script": preload("res://combat/enemies/constable.gd"), "drop_time": 2.6, "agent": true, "hunt_hp": 5200,
		"title": "The Constable"},
	"WITNESS": {"script": preload("res://combat/enemies/witness.gd"), "drop_time": 2.6, "flying": true, "agent": true,
		"hunt_hp": 3600, "title": "The Witness"},
	"TURNKEY": {"script": preload("res://combat/enemies/turnkey.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 4800, "title": "The Turnkey"},
	"RUNNER": {"script": preload("res://combat/enemies/runner.gd"), "drop_time": 2.6, "agent": true, "hunt_hp": 4600,
		"title": "The Runner"},
	"INFORMANT": {"script": preload("res://combat/enemies/informant.gd"), "drop_time": 2.6, "flying": true, "agent": true,
		"hunt_hp": 3200, "title": "The Informant"},
	"MAGISTRATE": {"script": preload("res://combat/enemies/magistrate.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 4600, "title": "The Magistrate"},
	"BAILIFF": {"script": preload("res://combat/enemies/bailiff.gd"), "drop_time": 2.6, "agent": true, "hunt_hp": 4800,
		"title": "The Bailiff"},
	"SURVEYOR": {"script": preload("res://combat/enemies/surveyor.gd"), "drop_time": 2.6, "flying": true, "agent": true,
		"hunt_hp": 3400, "title": "The Surveyor"},
	"LOCKSMITH": {"script": preload("res://combat/enemies/locksmith.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 4700, "title": "The Locksmith"},
	"LANDLORD": {"script": preload("res://combat/enemies/landlord.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 15000, "title": "The Landlord"},
}

static func create(id: String) -> Enemy:
	var enemy: Enemy = ENEMIES[id].script.new()
	enemy.archetype = id
	enemy.flying = is_flying(id)
	enemy.agent = is_agent(id)
	return enemy

static func drop_time(id: String) -> float:
	return ENEMIES[id].drop_time

static func is_flying(id: String) -> bool:
	return ENEMIES[id].get("flying", false)

static func is_heavy(id: String) -> bool:
	return ENEMIES[id].get("heavy", false)

static func is_agent(id: String) -> bool:
	return ENEMIES[id].get("agent", false)

static func title(id: String) -> String:
	return ENEMIES[id].get("title", id.capitalize())

static func hunt_hp(id: String) -> int:
	return ENEMIES[id].get("hunt_hp", 0)

# Zero keeps the health from the enemy's script.
static func arena_hp(id: String) -> int:
	return ENEMIES[id].get("arena_hp", 0)
