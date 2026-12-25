extends SceneTree

const Progression = preload("res://tuning/progression.gd")
const PATH := "user://progression-check.dat"
var failures := 0

func expect(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func fresh() -> RefCounted:
	var p := Progression.new()
	p.path = PATH
	return p

func _initialize() -> void:
	DirAccess.remove_absolute(PATH)
	var p := fresh()
	p.load_data()
	expect(p.highest_unlocked_tier == 0 and p.selected_tier == 0, "missing save starts at tier 0")
	var sample := Progression.score_run(1296, 126)
	expect(sample.damage_rank == "A" and sample.time_rank == "B" and sample.rank == "A", "A and B round up to A")
	for row in [[100, 900, "S", "A"], [200, 1200, "A", "B"], [350, 1500, "B", "C"], [500, 2100, "C", "D"]]:
		var exact := Progression.score_run(row[1], row[0])
		expect(exact.damage_rank == row[2] and exact.time_rank == row[2] and exact.rank == row[2], "inclusive limits for " + row[2])
		var over := Progression.score_run(row[1] + 0.01, row[0] + 1)
		expect(over.damage_rank == row[3] and over.time_rank == row[3] and over.rank == row[3], "just outside " + row[2])
		expect(Progression.score_run(3000, row[0]).damage_rank == row[2], "damage ignores time")
		expect(Progression.score_run(row[1], 800).time_rank == row[2], "time ignores damage")
	expect(Progression.score_run(900, 501).rank == "B" and Progression.score_run(2101, 100).rank == "B", "S and D average to B in either order")

	var r: Dictionary = p.record_run_clear(0, 80.0, 30)
	expect(r.unlocked_next and p.highest_unlocked_tier == 1, "clearing tier 0 unlocks tier 1")
	expect(not p.save_failed, "save succeeds")
	r = p.record_run_clear(0, 70.0, 45)
	expect(not r.unlocked_next and p.highest_unlocked_tier == 1, "re-clearing a lower tier unlocks nothing")
	var s: Dictionary = p.tier_stats[0]
	expect(s.clears == 2, "clears count")
	expect(is_equal_approx(s.best_time, 70.0) and r.new_best_time, "faster time replaces best")
	expect(s.lowest_damage_taken == 30, "lowest damage keeps the lower value")
	r = p.record_run_clear(0, 2700.0, 10)
	expect(is_equal_approx(p.tier_stats[0].best_time, 70.0), "slower time keeps best")
	expect(p.tier_stats[0].lowest_damage_taken == 10, "less damage replaces lowest")
	expect(r.rank == "B" and p.tier_stats[0].best_rank == "S", "worse rank keeps best rank")
	r = p.record_run_clear(3, 60.0, 0)
	expect(not r.unlocked_next and p.highest_unlocked_tier == 1, "clearing a locked-ahead tier unlocks nothing")
	for tier in range(1, 6):
		r = p.record_run_clear(tier, 60.0, 0)
	expect(p.highest_unlocked_tier == 5 and not r.unlocked_next, "unlock caps at tier 5")
	p.select_tier(9)
	expect(p.selected_tier == 5, "selected tier clamps to unlocked")
	p.save_data()

	var q := fresh()
	q.load_data()
	expect(q.highest_unlocked_tier == 5 and q.selected_tier == 5, "round trip keeps tiers")
	var same := true
	for tier in 6:
		same = same and q.tier_stats[tier] == p.tier_stats[tier]
	expect(same, "round trip keeps tier stats")
	expect(q.tier_stats[0].clears == 3 and is_equal_approx(q.tier_stats[0].best_time, 70.0),
		"round trip tier 0 values")

	expect(not q.record_coop_clear(5), "co-op respects the tier cap")
	var team := fresh()
	expect(team.record_coop_clear(0), "co-op unlocks the next tier")
	expect(not team.record_coop_clear(0), "replaying lower tiers gives no progress")
	expect(team.record_coop_clear(4), "a guest earns one step on a higher tier")
	var guest := fresh()
	guest.load_data()
	expect(guest.highest_unlocked_tier == 2, "co-op progress persists without skipping tiers")
	expect(guest.tier_stats[0] == Progression.blank() and guest.tier_stats[4] == Progression.blank(),
		"co-op leaves solo records alone")

	# Saves from when every tier was open.
	DirAccess.remove_absolute(PATH)
	var old := fresh()
	old.record_run_clear(3, 60.0, 0)
	var kept := fresh()
	kept.load_data()
	expect(kept.highest_unlocked_tier == 4, "an old clear of a higher tier still counts")

	var bad := FileAccess.open_compressed(PATH, FileAccess.WRITE)
	bad.store_var(["junk"])
	bad.close()
	var c := fresh()
	c.load_data()
	expect(c.highest_unlocked_tier == 0 and c.tier_stats[0].clears == 0, "corrupt save falls back to defaults")

	DirAccess.remove_absolute(PATH)
	print("PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)
