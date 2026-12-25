extends RefCounted

# Clearance campaign progress. Free Practice reads tiers but never records here.
const SAVE := "user://progression-v1.dat"
const MAX_TIER := 5
const RANKS := ["C", "B", "A", "S"]
const PAR_TIME := 75.0
var path := SAVE
# An older save to take the open tiers from, the first time there is no save here.
var earlier := ""
# What a perfect score asks for. Longer modes set their own before recording.
var par_time := PAR_TIME
var damage_limit := 100.0
var chain_goal := 8.0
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

# Out of 100: damage avoided 40 (none taken = 40, a full 100 HP bar or more = 0),
# core accuracy 30 (share of hits on Gold cores), pace 20 (full at PAR_TIME,
# none at 2.5x par) and tech chains 10 (full at 8). S >= 85, A >= 70, B >= 50, else C.
static func rank_for(elapsed: float, damage_taken: int, core_ratio: float, tech_chains: int,
		par := PAR_TIME, damage_cap := 100.0, chains := 8.0) -> String:
	var score := 40.0 * clampf(1.0 - damage_taken / damage_cap, 0.0, 1.0)
	score += 30.0 * clampf(core_ratio, 0.0, 1.0)
	score += 20.0 * clampf((2.5 * par - elapsed) / (1.5 * par), 0.0, 1.0)
	score += 10.0 * clampf(tech_chains / chains, 0.0, 1.0)
	if score >= 85.0:
		return "S"
	if score >= 70.0:
		return "A"
	if score >= 50.0:
		return "B"
	return "C"

func select_tier(tier: int) -> void:
	selected_tier = clampi(tier, 0, highest_unlocked_tier)

# A guest can play above their own tier. Award one step without changing solo stats.
func record_coop_clear(tier: int) -> bool:
	if tier < highest_unlocked_tier or highest_unlocked_tier >= MAX_TIER:
		return false
	highest_unlocked_tier += 1
	save_data()
	return true

func record_run_clear(tier: int, elapsed: float, damage_taken: int, core_ratio: float,
		tech_chains: int) -> Dictionary:
	tier = clampi(tier, 0, MAX_TIER)
	var rank := rank_for(elapsed, damage_taken, core_ratio, tech_chains, par_time, damage_limit, chain_goal)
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
	return {"unlocked_next": unlocked, "rank": rank, "tier": tier,
		"highest_unlocked_tier": highest_unlocked_tier, "new_best_time": best_time,
		"new_best_rank": best_rank, "stats": stats.duplicate()}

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
