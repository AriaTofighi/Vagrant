extends SceneTree

# Headless check of the scripted Traversal & Combat route. The driver must
# swing through three arches without touching down, shoot back at the Warden,
# kick off the pylon and land.
const Practice = preload("res://practice.gd")
const Route = preload("res://tools/freestyle_route.gd")
const Walker = preload("res://player/walker.gd")
const DT := 1.0 / 120.0
const TICKS := 12 * 120
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func begin() -> void:
	var game := Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	game.menu.practice_encounter = Practice.Squads.Squad.WARDEN
	game.menu.practice_tier = 0
	game.rebuild_encounter()
	# Match the three-arch recording tool.
	game.tune.hook_cooldown = 0.0
	var warden := game.enemies[0]
	var route := Route.new()
	var body := game.player
	var last := body.position
	var passed := 0
	var touched := false
	var kicked := false
	var landed := false
	await physics_frame
	for tick in TICKS:
		game.step_local(route.next_command(game, tick), DT)
		if passed < Route.ARCHES.size():
			var crown := Route.ARCHES[passed]
			touched = touched or (tick > Route.LIP_TICK and body.is_on_floor())
			if last.z > crown.z and body.position.z <= crown.z and body.hook.active:
				passed += 1
		kicked = kicked or (route.release_tick >= 0 and body.jump_number == Walker.Jump.WALL)
		landed = kicked and body.is_on_floor()
		last = body.position
		if landed or game.reset_requested:
			break
		await physics_frame
	check(passed == 3 and not touched, "swings through all three arches in one flight (%d)" % passed)
	check(warden.hp < warden.maximum, "return fire hits the Warden (%d of %d HP)" % [warden.hp, warden.maximum])
	check(kicked, "kicks off the pylon")
	check(landed and body.health > 0, "lands alive")
	print("FAIL" if failed else "PASS", " freestyle_check")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)
