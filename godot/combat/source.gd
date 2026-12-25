extends RefCounted

# Where damage came from, and what each kind may set off. Every hit on a
# machine carries one of these, so an effect can never feed itself: anything a
# hit produces has a source further down this list with fewer rights.
#
# COUNT  Advances "every few hits" counters. Only a pulled trigger does.
# ON_HIT Bounces, shocks and leaves burns, charges and links.
# CRIT   Can be a critical hit.
# SHOT   Gains bonuses against one target: marks, range, Feedback Loop. Also
#        feeds Corrupted Network and Vampirism.
# CHARGE Leaves a Static Charge behind.
#
# Kills always count, whatever made them. Anything a kill pays back has its own
# cooldown or limit, and blasts stop after a few steps (see Combat.MAX_DEPTH).
enum { COUNT = 1, ON_HIT = 2, CRIT = 4, SHOT = 8, CHARGE = 16 }
enum Kind { PRIMARY, EXTRA, SMART, CLONE, BLAST, SHOCK, STATUS, EXPLOIT, CLONE_EXPLOIT, NETWORK }

const RIGHTS := {
	# A round from the gun in the player's hands.
	Kind.PRIMARY: COUNT | ON_HIT | CRIT | SHOT,
	# A second projectile from the same shot, and the Shotgun's slug.
	Kind.EXTRA: ON_HIT | CRIT | SHOT,
	# Launched by another hit: Smart Rounds, Forwarding, Conference Call, Swarm.
	Kind.SMART: CRIT | SHOT,
	# Fired by an Afterimage. From the second tier they also get ON_HIT, and the
	# bonuses against one target, which Combat adds.
	Kind.CLONE: CRIT | SHOT,
	Kind.BLAST: CHARGE,
	# Shocks, bounces and fragments.
	Kind.SHOCK: CHARGE,
	# Burns, plasma and fields.
	Kind.STATUS: 0,
	Kind.EXPLOIT: CHARGE,
	Kind.CLONE_EXPLOIT: CHARGE,
	# Corrupted Network. Nothing follows from it.
	Kind.NETWORK: 0,
}
const NAMES := {
	Kind.PRIMARY: "Shots", Kind.EXTRA: "Extra projectiles", Kind.SMART: "Launched rounds", Kind.CLONE: "Copies",
	Kind.BLAST: "Blasts", Kind.SHOCK: "Shocks", Kind.STATUS: "Fields and burns", Kind.EXPLOIT: "Exploit",
	Kind.CLONE_EXPLOIT: "Copied Exploit", Kind.NETWORK: "Corrupted Network",
}

static func can(kind: Kind, right: int) -> bool:
	return RIGHTS[kind] & right != 0
