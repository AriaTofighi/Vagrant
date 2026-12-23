extends SceneTree

# Headless check that a styled pilot uses the moves it has and none it was denied.
const Practice = preload("res://practice.gd")
const Run = preload("res://tools/pilot_run.gd")
const Style = preload("res://tools/pilot_style.gd")
const TICKS := 25 * Run.HZ
# Eager to do everything, so a ban has something to stop.
const EAGER := {"distance": 6.0, "approach": 3.0, "caution": 0.0, "strike_rest": 0.2, "strike_reach": 47.0,
		"kick_rest": 0.2, "dash_rest": 0.2, "dash_below": 45.0}
var failures := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = Run.HZ
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func fight(banned: Array[String]) -> Dictionary:
	var game := Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	var attempt := Run.new()
	attempt.style = Style.new(EAGER, banned)
	expect(attempt.record("", "Experienced", 7, 17, 0, false), "the run starts")
	attempt.begin(game)
	var used := {"air_dash": 0, "strike": 0, "kick": 0}
	var p := game.player
	for i in TICKS:
		if attempt.result != "":
			break
		attempt.step(1.0 / Run.HZ)
		used.air_dash += int(p.dash_started and not p.dash_grounded)
		used.strike += int(p.hook.struck != null)
		used.kick += int(p.jump_number == p.Jump.WALL)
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
	expect(used.air_dash == 0 and used.strike > 0, "a dash ban stops only dashes")
	used = await fight(["strike", "kick"] as Array[String])
	print("  no strikes or kicks ", used)
	expect(used.strike == 0 and used.kick == 0 and used.air_dash > 0, "a strike and kick ban leaves the dash")
	print("PILOT_CHECK ", "FAIL" if failures else "PASS")
	quit(1 if failures else 0)
