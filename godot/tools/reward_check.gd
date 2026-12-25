extends SceneTree

# Headless check that sliding out of a run is faster than running on, without
# stacking.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const DT := 1.0 / 120.0

var game: Practice
var failures := 0
var finished := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func step(cmd := Command.new()) -> void:
	game.step_local(cmd, DT)
	await physics_frame

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var pick := Command.new()
	pick.choice = 1
	await step(pick)
	game.wave_spawner.stop()
	await check_slides()
	expect(finished, "ran to completion")
	game.fx.audio.clear()
	print("REWARD_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

# Enter a slide at this speed and return the speed one step later.
func slide_at(speed: float, rest := 0.0) -> float:
	var p := game.player
	p.position = Vector3(0, 0.02, 0)
	p.velocity = Vector3.ZERO
	for i in 4:
		await step()
	p.slide_boost_rest = rest
	p.velocity = Vector3(0, 0, -speed)
	var cmd := Command.new()
	cmd.move = Vector2(0, -1)
	cmd.sprint = true
	cmd.slide_pressed = true
	cmd.slide_held = true
	await step(cmd)
	expect(p.sliding, "enters a slide at %.1f" % speed)
	return p.velocity.slide(Vector3.UP).length()

func check_slides() -> void:
	var p := game.player
	var sprint := game.motion.sprint_speed
	var fast := await slide_at(sprint)
	expect(absf(fast - 26.0) < 0.1, "a sprint slides at 26 (%.2f)" % fast)
	expect(not p.tech_triggered(), "and is not a trick")
	var cmd := Command.new()
	cmd.slide_held = true
	var ahead := 0
	while p.velocity.slide(Vector3.UP).length() > sprint and ahead < 400:
		ahead += 1
		await step(cmd)
	print("sprint slide %.2f m/s, above sprint for %.2f s" % [fast, ahead * DT])
	expect(ahead * DT > 1.0, "the burst lasts over a second")
	expect(p.slide_boost_rest > 0.0, "the burst runs out before the next is ready")
	var run_slide := await slide_at(game.motion.run_speed)
	expect(absf(run_slide - game.motion.run_speed - 6.5) < 0.1, "a run gains 6.5 (%.2f)" % run_slide)
	expect(await slide_at(sprint, 1.0) <= sprint, "no burst during the cooldown")
	expect(await slide_at(3.0) < 6.1, "none from a walk")
	var carried := await slide_at(30.0)
	expect(carried > 29.5 and carried <= 30.0 and p.slide_boost_rest <= 0.0, "a faster entry keeps its speed and the burst (%.2f)" % carried)
	finished = true
