extends SceneTree

# Headless check of the Display menu benchmark. Runs its warm-up lap and one
# measured lap, and expects the scripted route to repeat exactly.
const Practice = preload("res://practice.gd")
const Benchmark = preload("res://tools/benchmark.gd")
const DT := 1.0 / 120.0
var game: Practice
var run: Benchmark
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	game.course.benchmark_runway = true
	root.add_child(game)
	run = Benchmark.new(game)
	await physics_frame
	await physics_frame
	var kinds := []
	for enemy in game.enemies:
		kinds.append(enemy.archetype)
	check(kinds == ["STRIDER", "KESTREL", "WARDEN"], "fields the Full Triad (%s)" % [kinds])
	var laps: Array[PackedVector3Array] = []
	var grappled := false
	var attacked := false
	var shots := 0
	for lap in 2:
		var path := PackedVector3Array()
		for i in Benchmark.LAP:
			run.step(DT)
			path.append(game.player.position)
			grappled = grappled or game.player.hook.active
			shots = maxi(shots, game.weapon.shots)
			for enemy in game.enemies:
				attacked = attacked or enemy.threat_urgent
			await physics_frame
		laps.append(path)
	check(grappled, "the route catches its grapple")
	check(shots > 0, "the route fires (%d shots)" % shots)
	check(attacked, "the squad attacks during the route")
	var gap := 0.0
	# Skip the drop onto the start pad. Input begins at tick 30.
	for i in range(30, Benchmark.LAP):
		gap = maxf(gap, laps[0][i].distance_to(laps[1][i]))
	check(gap < 0.01, "both laps follow the same path (%.4f m apart)" % gap)
	check(laps[1][614].z < -60.0, "the route reaches the combat deck (z=%.1f)" % laps[1][614].z)
	print("FAIL" if failed else "PASS", " benchmark_check")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)
