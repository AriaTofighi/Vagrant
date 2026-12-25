extends RefCounted

# Clearance campaign progress. Free Practice reads tiers but never records here.
const SAVE := "user://progression-v1.dat"
const MAX_TIER := 5
const RANKS := ["D", "C", "B", "A", "S"]
# Each limit is the inclusive target to move up from the corresponding rank.
const DAMAGE_TARGETS := [500, 350, 200, 100]
const TIME_TARGETS := [35 * 60, 25 * 60, 20 * 60, 15 * 60]

var path := SAVE
# An older save to take the open tiers from, the first time there is no save here.
var earlier := ""
var highest_unlocked_tier := 0
var selected_tier := 0
var tier_stats := {}
var save_failed := false

func _init() -> void:
	_reset()

func _reset() -> void:
	highest_unlocked_tier = 0
	selected_tier = 0
	tier_stats = {}
	for tier in MAX_TIER + 1:
		tier_stats[tier] = blank()

static func blank() -> Dictionary:
	return {"clears": 0, "best_time": 0.0, "best_rank": "", "lowest_damage_taken": 0}

static func _grade(value: float, targets: Array) -> int:
	var index := 0
	while index < targets.size() and value <= targets[index]:
		index += 1
	return index

static func score_run(elapsed: float, damage_taken: int) -> Dictionary:
	var damage := _grade(damage_taken, DAMAGE_TARGETS)
	var time := _grade(elapsed, TIME_TARGETS)
	# Equal weight, with half grades rounded in the player's favor.
	var overall := roundi((damage + time) * 0.5)
	return {"rank": RANKS[overall], "damage_rank": RANKS[damage], "time_rank": RANKS[time]}

func select_tier(tier: int) -> void:
	selected_tier = clampi(tier, 0, highest_unlocked_tier)

# A guest can play above their own tier. Award one step without changing solo stats.
func record_coop_clear(tier: int) -> bool:
	if tier < highest_unlocked_tier or highest_unlocked_tier >= MAX_TIER:
		return false
	highest_unlocked_tier += 1
	save_data()
	return true

func record_run_clear(tier: int, elapsed: float, damage_taken: int) -> Dictionary:
	tier = clampi(tier, 0, MAX_TIER)
	var result := score_run(elapsed, damage_taken)
	var rank: String = result.rank
	var stats: Dictionary = tier_stats[tier]
	var first: bool = stats.clears == 0
	var best_time: bool = first or elapsed < stats.best_time
	var best_rank: bool = RANKS.find(rank) > RANKS.find(stats.best_rank)
	stats.clears += 1
	if best_time:
		stats.best_time = elapsed
	if best_rank:
		stats.best_rank = rank
	if first or damage_taken < stats.lowest_damage_taken:
		stats.lowest_damage_taken = damage_taken
	var unlocked := tier == highest_unlocked_tier and tier < MAX_TIER
	if unlocked:
		highest_unlocked_tier = tier + 1
	save_data()
	result.merge({"unlocked_next": unlocked, "tier": tier,
		"highest_unlocked_tier": highest_unlocked_tier, "new_best_time": best_time,
		"new_best_rank": best_rank, "stats": stats.duplicate()})
	return result

func save_data() -> void:
	var file := FileAccess.open_compressed(path + ".tmp", FileAccess.WRITE)
	save_failed = true
	if file == null:
		return
	var stats := []
	for tier in MAX_TIER + 1:
		var s: Dictionary = tier_stats[tier]
		stats.append([s.clears, s.best_time, s.best_rank, s.lowest_damage_taken])
	file.store_var([highest_unlocked_tier, selected_tier, stats])
	var ok := file.get_error() == OK
	file.close()
	if ok:
		save_failed = DirAccess.rename_absolute(path + ".tmp", path) != OK

func load_data() -> void:
	_reset()
	if not FileAccess.file_exists(path):
		if earlier != "" and FileAccess.file_exists(earlier):
			var old := new()
			old.path = earlier
			old.load_data()
			highest_unlocked_tier = old.highest_unlocked_tier
		return
	var file := FileAccess.open_compressed(path, FileAccess.READ)
	if file == null:
		return
	var data = file.get_var(false)
	if not data is Array or data.size() != 3 or not data[0] is int or not data[1] is int:
		return
	if not data[2] is Array or data[2].size() != MAX_TIER + 1:
		return
	var loaded := {}
	for tier in MAX_TIER + 1:
		var row = data[2][tier]
		if not row is Array or row.size() != 4 or not row[0] is int or not row[1] is float \
				or not row[2] is String or not row[3] is int:
			return
		if row[0] < 0 or not is_finite(row[1]) or row[1] < 0.0 or row[3] < 0:
			return
		if row[2] != "" and not RANKS.has(row[2]):
			return
		loaded[tier] = {"clears": row[0], "best_time": row[1], "best_rank": row[2],
			"lowest_damage_taken": row[3]}
	highest_unlocked_tier = clampi(data[0], 0, MAX_TIER)
	# Tiers used to be open from the start, so a clear counts wherever it was.
	for tier in MAX_TIER:
		if loaded[tier].clears > 0:
			highest_unlocked_tier = maxi(highest_unlocked_tier, tier + 1)
	selected_tier = clampi(data[1], 0, highest_unlocked_tier)
	tier_stats = loaded
