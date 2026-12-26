extends SceneTree

# Headless checks for how a run opens: the camera's descent, the countdown, the
# first beacons and machines, and the way back to Free Practice. The Spaces themselves are checked by space_check.gd.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const DT := 1.0 / 120.0

var game: Practice
var failures: Array[String] = []

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	await run_checks()
	game.fx.audio.clear()
	print("OPENING_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	for f in failures:
		print("  - ", f)
	quit(0 if failures.is_empty() else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: ", label)
		failures.append(label)

func step(cmd := Command.new()) -> void:
	game.step_local(cmd, DT)
	await physics_frame

# Take the first card whenever the run offers one.
func choose() -> void:
	if game.run and game.run.state == game.run.State.CHOOSING:
		var cmd := Command.new()
		cmd.choice = 1
		await step(cmd)

func run_checks() -> void:
	# 1. Start a run.
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	await physics_frame

	expect(game.arena != null, "arena created in ARENA mode")
	expect(not game.course.is_inside_tree(), "practice map detached in ARENA mode")
	expect(game.run.state == game.run.State.FIGHTING and game.run.offer.is_empty(), "a run opens without a choice")
	var lens := game.get_viewport().get_camera_3d()
	expect(lens != game.cam and lens.global_position.y > 100, "aerial view above the Space")
	var stage := game.arena._projection_surfaces
	expect(not stage.is_empty() and stage[0].material_overlay != null, "arena starts projected")
	for i in 120:
		await step()
	expect(lens.current and game.wave_spawner.preparation_left > game.wave_spawner.COUNTDOWN_SECONDS,
			"first second is an unobstructed overview")
	for i in 120:
		await step()
	expect(lens.current and lens.global_position.y < 40 and game.wave_spawner.preparation_left < 3.0,
			"countdown starts as the camera approaches the player")
	expect(not stage.is_empty() and stage[0].material_overlay == null, "projection clears before handoff")
	for i in 180:
		await step()
	expect(game.cam.current and game.wave_spawner.preparation_left > 0, "shoulder view before the first beacon")
	game.reset()
	game.run.dev("offer")
	for i in 3:
		await step()
	expect(game.run.state == game.run.State.CHOOSING and game.run.offer.size() == 3, "a level offers three upgrades")
	var left: float = game.wave_spawner.preparation_left
	await step()
	expect(game.wave_spawner.preparation_left == left, "the world waits during a choice")
	await choose()
	expect(game.run.build.upgrades.size() == 1 and not game.run.halted(), "taking an upgrade goes on with the run")
	expect(game.wave_spawner != null and game.wave_spawner.active, "wave spawner active on start")
	expect(game.wave_spawner.stage == 1, "starts on Wave 1")
	expect(game.hud.wave_spawner == game.wave_spawner, "HUD connected to wave spawner")

	# 2. Movement is available before the first warning and the run clock waits.
	var move := Command.new()
	move.move = Vector2.RIGHT
	var start := game.player.position
	for i in 120:
		await step(move)
	expect(game.player.position.distance_to(start) > 1.0 and game.run.elapsed == 0.0, "free exploration")
	expect(game.wave_spawner.pending_count() == 0 and game.enemies.is_empty(), "quiet opening")
	var shot := Command.new()
	shot.fire = true
	shot.fire_pressed = true
	await step(shot)
	expect(game.cam.current, "firing returns to the shoulder camera immediately")
	expect(not stage.is_empty() and stage[0].material_overlay == null, "early takeover clears the projection")
	expect(game.wave_spawner.pending_count() == 0 and game.wave_spawner.preparation_left > 2.9,
			"shooting skips only the overview")
	for i in 366:
		await step()
	expect(game.wave_spawner.pending_count() >= 1 and game.enemies.is_empty(), "a warning after the countdown (%d, %d)" % [game.wave_spawner.pending_count(), game.enemies.size()])
	for i in 240:
		await step()
	expect(game.enemies.is_empty(), "opening warning lasts at least two seconds")
	game.player.health = 100
	var seen_types := {}
	var max_bolts := 0
	for i in range(1440):
		game.player.health = 100
		var cmd := Command.new()
		cmd.move = Vector2.RIGHT if (i / 120) % 2 == 0 else Vector2.LEFT
		await step(cmd)
		for enemy in game.enemies:
			seen_types[enemy.archetype] = true
		max_bolts = maxi(max_bolts, game.projectiles.active_count())
	expect(seen_types.has("SKITTERER"), "Wave 1 spawns SKITTERER (%s)" % str(seen_types.keys()))
	expect(seen_types.has("WEAVER"), "Wave 1 spawns WEAVER (%s)" % str(seen_types.keys()))
	expect(max_bolts >= 6, "Weaver launches readable projectile volleys (max_bolts=%d)" % max_bolts)
	print("Wave 1 seen=%s max_bolts=%d live=%d" % [str(seen_types.keys()), max_bolts, game.enemies.size()])

	# 3. Switch cleanly back to Free Practice mode.
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	expect(game.run == null and game.motion.dash_cooldown == Practice.Motion.new().dash_cooldown, "run tuning removed when returning to FREE")
	expect(game.arena == null, "arena released when returning to FREE")
	expect(game.wave_spawner == null, "wave spawner released when returning to FREE")
	expect(game.course.is_inside_tree(), "practice map re-attached when returning to FREE")
	expect(game.hud.wave_spawner == null, "HUD wave readout cleared when returning to FREE")
