extends SceneTree

# Headless check that a styled pilot uses the moves it has and none it was denied.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Run = preload("res://tools/pilot_run.gd")
const Style = preload("res://tools/pilot_style.gd")
const PilotBuild = preload("res://tools/pilot_build.gd")
const TICKS := 25 * Run.HZ
# Eager to do everything, so a ban has something to stop.
const EAGER := {"distance": 6.0, "approach": 3.0, "caution": 0.0, "dash_rest": 0.2, "dash_below": 45.0}
var failures := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = Run.HZ
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func fight(banned: Array[String]) -> Dictionary:
	var game := BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	var attempt := Run.new()
	attempt.style = Style.new(EAGER, banned)
	expect(attempt.record("", "Experienced", 7, Practice.Hunt.rounds(), 0, false), "the run starts")
	attempt.begin(game)
	var used := {"air_dash": 0, "exploit": 0}
	var p := game.player
	for i in TICKS:
		if attempt.result != "":
			break
		attempt.step(1.0 / Run.HZ)
		used.air_dash += int(p.dash_started and not p.dash_grounded)
		used.exploit = attempt.exploits
		await physics_frame
	attempt.finish()
	attempt.dispose()
	await process_frame
	return used

func begin() -> void:
	var used: Dictionary = await fight([] as Array[String])
	print("  free ", used)
	for move: String in used:
		expect(used[move] > 0, "a free pilot uses " + move)
	used = await fight(["air_dash"] as Array[String])
	print("  no air dash ", used)
	expect(used.air_dash == 0 and used.exploit > 0, "a dash ban stops only dashes")
	used = await fight(["exploit"] as Array[String])
	print("  no exploit ", used)
	expect(used.exploit == 0 and used.air_dash > 0, "an Exploit ban leaves the dash")
	plans()
	print("PILOT_CHECK ", "FAIL" if failures else "PASS")
	quit(1 if failures else 0)

# Between them the pilots try every way to spend four points, and none of them
# spends one the build has no room for.
func plans() -> void:
	var tried := {}
	for variation in 200:
		var build := PilotBuild.Build.new()
		var order := PilotBuild.plan(variation)
		expect(order.size() == 4, "a plan spends four points")
		for point in 4:
			var slot := PilotBuild.next(build, order)
			expect(build.evolve(slot), "each point has somewhere to go")
		var shape := build.tiers.values()
		shape.sort()
		tried[str(shape)] = true
	expect(tried.size() == PilotBuild.SPLITS.size(), "every split gets played")
