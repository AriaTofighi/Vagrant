extends RefCounted

# Experience, evolution points and what an upgrade offer draws from.
# Edit with Open Vagrant Studio.cmd. Keep the data block valid JSON.
#
# first_step    Experience from level 1 to level 2.
# step_growth   How much more each later level asks for.
# points_at     Levels that also give an evolution point.
# agent_share   The share of a Space's experience that its Agent pays.
# effect_growth How much stronger Exploits, blasts and shocks get per level.
# rarity        How often each rarity comes up, out of their total.
# family        How often each kind of upgrade comes up, out of their total.
# owned_pull    An upgrade the build has comes up this many times as often.
# tag_pull      Added to an upgrade's weight for each tag it shares, up to 3.
# plans         Where a run goes. Each Space ends at its target level, however
#               many machines it has, so a longer or shorter run needs only a
#               new plan. Every Space in a plan needs an entry in spaces/directory.gd.
const DATA := {
	"max_level": 30,
	"first_step": 100,
	"step_growth": 12,
	"points_at": [6, 12, 18, 24],
	"agent_share": 0.2,
	"effect_growth": 0.04,
	"rarity": {"Common": 50, "Rare": 30, "Epic": 15, "Legendary": 5},
	"family": {"Weapon": 25, "Exploit": 20, "Movement": 15, "Stat": 20, "Synergy": 20},
	"owned_pull": 2.2,
	"tag_pull": 0.2,
	"plans": {
		"administration": {"spaces": ["Server Central", "Memory Lane", "The White Room"], "targets": [10, 20, 30]}
	}
}
const PLAN := "administration"

# The Spaces of a run by name, in order.
static func route(plan := PLAN) -> Array:
	return DATA.plans[plan].spaces

# Experience between this level and the next.
static func step(level: int) -> int:
	return int(DATA.first_step + DATA.step_growth * (level - 1))

# Everything earned by the time a level is reached.
static func needed(level: int) -> int:
	var before := clampi(level, 1, int(DATA.max_level)) - 1
	@warning_ignore("integer_division")
	return int(DATA.first_step) * before + int(DATA.step_growth) * (before * (before - 1) / 2)

static func level_at(total: int) -> int:
	var level := 1
	while level < int(DATA.max_level) and total >= needed(level + 1):
		level += 1
	return level

# Evolution points that a level has given out.
static func points(level: int) -> int:
	return DATA.points_at.filter(func(at: float) -> bool: return at <= level).size()

static func target(space: int, plan := PLAN) -> int:
	var targets: Array = DATA.plans[plan].targets
	return int(targets[clampi(space, 1, targets.size()) - 1])

# What one Space pays in all.
static func budget(space: int, plan := PLAN) -> int:
	return needed(target(space, plan)) - (needed(target(space - 1, plan)) if space > 1 else 0)

# The last Agent ends the run, so it pays nothing. Everything has to be earned
# before that fight.
static func agent_share(space: int, plan := PLAN) -> float:
	return 0.0 if space >= DATA.plans[plan].spaces.size() else float(DATA.agent_share)

static func effect_power(level: int) -> float:
	return 1.0 + DATA.effect_growth * (level - 1)
