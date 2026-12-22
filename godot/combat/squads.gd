extends RefCounted

# The Free Practice squads, in menu order. Each member is an ID from the enemy
# catalog and a spawn point relative to course.combat_offset. The settings
# file saves the index, so add new squads at the end.
enum Squad { FULL_TRIAD, STRIDER, KESTREL, WARDEN, CROSSFIRE }

const STRIDER := ["STRIDER", Vector3(-10, 0.01, -86)]
const WARDEN := ["WARDEN", Vector3(8, 0.01, -98)]
# Far enough back to keep clear of the crown arch.
const KESTREL := ["KESTREL", Vector3(0, 16.0, -110)]
const SECOND_KESTREL := ["KESTREL", Vector3(-18, 18.0, -80)]
const SQUADS := [
	{"name": "Full Triad", "members": [STRIDER, KESTREL, WARDEN]},
	{"name": "Strider (Solo)", "members": [STRIDER]},
	{"name": "Kestrel (Solo)", "members": [KESTREL]},
	{"name": "Warden (Solo)", "members": [WARDEN]},
	{"name": "Crossfire Squad", "members": [STRIDER, KESTREL, SECOND_KESTREL, WARDEN]},
]

static func names() -> Array[String]:
	var list: Array[String] = []
	for squad: Dictionary in SQUADS:
		list.append(squad.name)
	return list
