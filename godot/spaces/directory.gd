extends RefCounted

# Every Space a run can visit, by the name that the plans in run/levels.gd use.
#   map     The Space itself, which extends spaces/realm.gd.
#   agent   Who waits at the end of it, by ID in combat/enemy_catalog.gd.
#   rule    What the Space does to you, in one line, for the contract card.
const SPACES := {
	"Server Central": {"map": preload("res://spaces/server_central.gd"), "agent": "ADMINISTRATOR", "rule": "Lasers sweep the floor"},
	"Memory Lane": {"map": preload("res://spaces/memory_lane.gd"), "agent": "SAVANT", "rule": "Power surges through the buses"},
	"The White Room": {"map": preload("res://spaces/white_room.gd"), "agent": "ORACLE", "rule": "It aims where you will be"},
}
