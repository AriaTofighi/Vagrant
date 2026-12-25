extends RefCounted

# Clearance campaign progress. Free Practice reads tiers but never records here.
const SAVE := "user://progression-v1.dat"
const MAX_TIER := 5
const RANKS := ["C", "B", "A", "S"]
const RANK_MINIMUMS := [0, 50, 70, 85]
const MAX_POINTS := 50
const FULL_TIME := 15 * 60
const TIME_LIMIT := 45 * 60
const DAMAGE_LIMIT := 700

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

# Grade the same tenths of a point that the player sees. A clear is scored
# identically whether or not it qualifies for a personal record.
static func score_run(elapsed: float, damage_taken: int) -> Dictionary:
	var time_fraction := inverse_lerp(float(TIME_LIMIT), float(FULL_TIME), elapsed)
	var damage_fraction := 1.0 - float(damage_taken) / DAMAGE_LIMIT
	var time_points := roundi(MAX_POINTS * 10 * clampf(time_fraction, 0.0, 1.0))
	var damage_points := roundi(MAX_POINTS * 10 * clampf(damage_fraction, 0.0, 1.0))
	var total := time_points + damage_points
	var index := 0
	while index + 1 < RANKS.size() and total >= RANK_MINIMUMS[index + 1] * 10:
		index += 1
	var score := {"rank": RANKS[index], "total": total / 10.0,
		"time_points": time_points / 10.0, "damage_points": damage_points / 10.0}
	if index + 1 < RANKS.size():
		score.next_rank = RANKS[index + 1]
		score.needed = (RANK_MINIMUMS[index + 1] * 10 - total) / 10.0
	return score

# Largest whole damage or tenth of a second that earns the requested points.
# Use the scorer itself so rounding at rank boundaries stays identical.
static func score_target(points: float, timed: bool) -> int:
	var low := 0
	var high := TIME_LIMIT * 10 if timed else DAMAGE_LIMIT
	while low < high:
		var mid := ceili((low + high) * 0.5)
		var earned: float = score_run(mid / 10.0, 0).time_points if timed else score_run(0, mid).damage_points
		if earned >= points:
			low = mid
		else:
			high = mid - 1
	return low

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
