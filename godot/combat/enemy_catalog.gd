extends RefCounted

# Every enemy type in the game, by ID. To add one, write its script in
# combat/enemies/ and give it an entry here. Waves and squads refer to these
# IDs. Health, attacks and hitboxes stay in the enemy's own script.
const Enemy = preload("res://combat/enemy.gd")

# script      The enemy's class.
# drop_time   Seconds its beacon warns before it arrives.
# flying      Spawns in the air, and its position is its center, not its feet.
# heavy       Lower-pitched arrival sounds.
# agent       A mini-boss. It ends its Space.
# arena_hp    Health in a run, when it differs from the script's.
# hunt_hp     Health of an Agent in the first Space of a hunt.
# title       An Agent's name.
const ENEMIES := {
	"SKITTERER": {"script": preload("res://combat/enemies/skitterer.gd"), "drop_time": 0.90},
	"WEAVER": {"script": preload("res://combat/enemies/weaver.gd"), "drop_time": 1.25, "flying": true},
	"STRIDER": {"script": preload("res://combat/enemies/strider.gd"), "drop_time": 1.45},
	"KESTREL": {"script": preload("res://combat/enemies/kestrel.gd"), "drop_time": 1.45, "flying": true},
	# A run moves quickly, so its Wardens fall faster than in Free Practice.
	"WARDEN": {"script": preload("res://combat/enemies/warden.gd"), "drop_time": 1.45, "heavy": true, "arena_hp": 800},
	# The Agents, one for each Space.
	"ADMINISTRATOR": {"script": preload("res://combat/enemies/administrator.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 5200, "title": "The Administrator"},
	"SAVANT": {"script": preload("res://combat/enemies/savant.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 5200, "title": "The Savant"},
	"ORACLE": {"script": preload("res://combat/enemies/oracle.gd"), "drop_time": 2.6, "heavy": true, "agent": true,
		"hunt_hp": 15000, "title": "The Oracle"},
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
