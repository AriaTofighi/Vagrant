extends SceneTree

# Headless checks for hits and kills: knockback, stagger, wreckage, the camera
# shake that must never move the aim, and the pose hold that must not change the fight.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const DT := 1.0 / 120.0

var game: Practice
var failures := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func step(count := 1) -> void:
	for i in count:
		game.player.health = 100
		game.step_local(Command.new(), DT)
		await physics_frame

func spawn(id: String, at: Vector3) -> Enemy:
	return game._spawn_wave_enemy(id, at)

func same_pose(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	for i in a.size():
		if not a[i].is_equal_approx(b[i]):
			return false
	return a.size() == b.size()

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	# The HUD redraws every frame. Other checks cover it, and this one runs long.
	game.hud.set_process(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	game.run.state = game.run.State.FIGHTING
	game.wave_spawner.stop()

	# A shotgun blast throws fodder further than a large machine.
	var moved := {}
	for id: String in ["WEAVER", "WARDEN"]:
		var enemy := spawn(id, Vector3(0, 12 if id == "WEAVER" else .02, -14))
		await step(2)
		var from := enemy.position
		enemy.shove(Vector3.FORWARD, 200)
		await step(24)
		moved[id] = from.z - enemy.position.z
		game.remove_enemy(enemy)
	expect(moved.WEAVER > .6, "fodder is knocked back (%.2f m)" % moved.WEAVER)
	expect(moved.WARDEN < moved.WEAVER, "a Warden moves less (%.2f m)" % moved.WARDEN)

	# A heavy hit stops a charging machine briefly, then not again at once.
	var strider := spawn("STRIDER", Vector3(0, .02, -30))
	await step(20)
	strider.shove(Vector3.FORWARD, 220)
	expect(strider._stagger > 0.0, "a point-blank blast staggers a Strider")
	await step(30)
	strider.shove(Vector3.FORWARD, 220)
	expect(strider._stagger <= 0.0, "it cannot be held in place")
	strider.shove(Vector3.FORWARD, 20)
	game.remove_enemy(strider)
	var boss := spawn("CONSTABLE", Vector3(0, .02, -30))
	boss.shove(Vector3.FORWARD, 4000)
	expect(boss._stagger == 0.0 and boss._shove == Vector3.ZERO, "nothing pushes an Agent around")
	game.remove_enemy(boss)

	# Every machine leaves wreckage, and all of it goes away.
	for id: String in Practice.Catalog.ENEMIES:
		game.fx.clear()
		var enemy := spawn(id, Vector3(0, 14 if Practice.Catalog.is_flying(id) else .02, -16))
		await step(2)
		enemy.shove(Vector3.FORWARD, enemy.maximum)
		var lethal := enemy.damage(enemy.maximum)
		enemy.present_hit(false, lethal, game.fx)
		expect(lethal and game.fx.wreckage.active_count() > 0, id + " leaves wreckage")
		game.remove_enemy(enemy)
		await step(12)
		expect(game.fx.wreckage.active_count() > 0, id + " wreckage outlives the enemy")
		await step(400)
		expect(game.fx.wreckage.active_count() == 0, id + " wreckage clears")

	# The picture shakes. The aim and the camera position do not.
	await step(60)
	var aim := game.cam.aim
	var at := game.cam.position
	game.cam.shake(1.0)
	var rolled := 0.0
	for i in 20:
		await step()
		rolled = maxf(rolled, game.cam.basis.y.angle_to(aim.y))
	expect(rolled > deg_to_rad(.3), "a big hit rolls the picture (%.2f deg)" % rad_to_deg(rolled))
	expect(game.cam.aim.is_equal_approx(aim) and game.cam.position.distance_to(at) < .02, "the aim holds still")
	expect(game.cam.basis.z.is_equal_approx(aim.z), "the centre of the screen stays on target")

	# A hit holds the rig for a few ticks and changes nothing else. Compare the
	# same fight with and without it.
	var traces: Array = []
	for held in 2:
		game.reset()
		await physics_frame
		game.run.state = game.run.State.FIGHTING
		game.wave_spawner.stop()
		game._next_entity_id = 500
		var runner := spawn("STRIDER", Vector3(0, .02, -34))
		await step(30)
		var trace: Array = []
		for i in 90:
			if held and i % 13 == 0:
				runner.freeze(4)
				var before := runner._pose_now()
				await step(3)
				expect(same_pose(runner._pose_now(), before), "the rig holds still")
			else:
				await step(3 if i % 13 == 0 else 1)
			trace.append([runner.position, runner.velocity, runner.state, runner.rotation])
		await step(8)
		expect(runner._frozen == 0, "and lets go")
		expect(not held or runner._skeletons.size() > 0, "the hold covers the skeleton")
		trace.append(runner.shell.transform)
		traces.append(str(trace))
		game.remove_enemy(runner)
	expect(traces[0] == traces[1], "a held pose never changes the fight")

	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	print("IMPACT_CHECK ", "FAIL" if failures else "PASS")
	game.fx.audio.clear()
	quit(1 if failures else 0)
