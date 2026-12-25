extends RefCounted

# How far this run has come. The team shares one total, which only ever goes
# up. Everything else follows from it, so hearing the same total twice changes
# nothing, and picks and points cannot be paid twice or lost.
const Levels = preload("res://run/levels.gd")

signal rose(level: int)

var total := 0
var level := 1
# Regular upgrades this player has chosen, or passed over with nothing to take.
var picks := 0
# Minimum rarity, or a family, for the offers to come. One each, in order.
var favours: Array[String] = []

func reset() -> void:
	total = 0
	level = 1
	picks = 0
	favours.clear()

func set_total(now: int) -> void:
	now = clampi(now, total, Levels.needed(int(Levels.DATA.max_level)))
	total = now
	var reached := Levels.level_at(total)
	while level < reached:
		level += 1
		rose.emit(level)

func pending() -> int:
	return maxi(0, level - 1 - picks)

func full() -> bool:
	return level >= int(Levels.DATA.max_level)

# From 0 to 1 through this level.
func progress() -> float:
	if full():
		return 1.0
	return float(total - Levels.needed(level)) / Levels.step(level)
