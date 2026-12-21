extends SceneTree

# Headless verification for Grounded Wave Arena mode:
# - Loads GroundedArena with >= 12 grapple anchors and zero void holes on a grid
# - Spawns telegraphed Wave 1 enemies (SKITTERER + WEAVER)
# - Verifies Weaver launches readable projectiles into the shared Volley pool
# - Verifies player can attach grapple to an overhead arena canopy anchor
# - Verifies Wave 1 -> Wave 2 progression (with its theme + heal)
# - Verifies clean switch back to Free Practice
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
	print("WAVE_ARENA_CHECK ", "PASS" if failures.is_empty() else "FAIL")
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
	# 1. Switch into Wave Arena mode.
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	await physics_frame

	expect(game.arena != null, "arena created in ARENA mode")
	expect(not game.course.is_inside_tree(), "floating course detached in ARENA mode")
	expect(game.run.state == game.run.State.CHOOSING and game.run.offer.size() == 3, "offers three upgrades before Wave 1")
	await step()
	expect(game.run.elapsed == 0.0, "the world waits during a choice")
	await choose()
	expect(game.run.build.upgrades.size() == 1 and not game.run.halted(), "taking an upgrade starts the fight")
	expect(game.wave_spawner != null and game.wave_spawner.active, "wave spawner active on start")
	expect(game.wave_spawner.wave == 1, "starts on Wave 1")
	expect(game.arena.swing_points.size() >= 12, "at least 12 grapple canopy anchors (%d)" % game.arena.swing_points.size())
	expect(game.hud.wave_spawner == game.wave_spawner, "HUD connected to wave spawner")

	# 2. Ground coverage check across X, Z in [-72, 72] (step 9 m) — zero void holes!
	var space := game.get_world_3d().direct_space_state
	var holes := 0
	for gx in range(-72, 73, 9):
		for gz in range(-72, 73, 9):
			var query := PhysicsRayQueryParameters3D.create(
				Vector3(gx, 12.0, gz), Vector3(gx, -5.0, gz), 1
			)
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				holes += 1
	expect(holes == 0, "continuous grounded floor across 148m arena (holes=%d)" % holes)

	# The bedrock is continuous even if an outer deck is missing. Check
	# terrace height, the new boundary and all reinforcement pads separately.
	var half := game.arena.combat_arena_bounds().end.x
	expect(half == 74, "74 m from center to rim")
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var rim := PhysicsRayQueryParameters3D.create(axis * 55 + Vector3.UP * 7,
				axis * 80 + Vector3.UP * 7, 1)
		var contact := space.intersect_ray(rim)
		expect(not contact.is_empty() and absf(contact.position.dot(axis) - half) < 0.05,
				"outer wall at %s" % str(axis))
		for d in [60, 64, 72]:
			var at: Vector3 = axis * d
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 10, at, 1)
			var deck := space.intersect_ray(ray)
			expect(not deck.is_empty() and absf(deck.position.y - game.arena.TERRACE_Y) < 0.05,
					"terrace at %s" % str(at))
	expect(game.arena.ground_spawn_points.size() == 32, "expanded spawn pool")
	for pad in game.arena.ground_spawn_points:
		if maxf(absf(pad.x), absf(pad.z)) < 60:
			continue
		var ray := PhysicsRayQueryParameters3D.create(pad + Vector3.UP * 4, pad - Vector3.UP, 1)
		var deck := space.intersect_ray(ray)
		expect(not deck.is_empty() and absf(deck.position.y - pad.y) < 0.05,
				"clear outer spawn at %s" % str(pad))

	# 2b. Verify all four cardinal ramps are completely unobstructed and match ground_y_at().
	for ramp_pt: Vector3 in [Vector3(0, 10, -40), Vector3(0, 10, 40), Vector3(40, 10, 0), Vector3(-40, 10, 0)]:
		var rq := PhysicsRayQueryParameters3D.create(ramp_pt, Vector3(ramp_pt.x, -5.0, ramp_pt.z), 1)
		var rhit := space.intersect_ray(rq)
		expect(not rhit.is_empty(), "ramp hit at %s" % str(ramp_pt))
		if not rhit.is_empty():
			var expected_y := game.arena.ground_y_at(rhit.position)
			expect(absf(rhit.position.y - expected_y) < 0.25, "ramp y=%.2f matches expected %.2f at %s" % [rhit.position.y, expected_y, str(ramp_pt)])

	# 3. Run 5 seconds of Wave 1 combat (player immortal) to verify telegraphs,
	#    Skitterer + Weaver spawns, and Weaver 5-orb projectile fans.
	game.player.health = 100
	var seen_types := {}
	var max_bolts := 0
	for i in range(600):
		game.player.health = 100
		var cmd := Command.new()
		cmd.move = Vector2.RIGHT if (i / 120) % 2 == 0 else Vector2.LEFT
		await step(cmd)
		for enemy in game.enemies:
			seen_types[enemy.archetype] = true
		max_bolts = maxi(max_bolts, game.projectiles.active_count())
	expect(seen_types.has("SKITTERER"), "Wave 1 spawns SKITTERER (%s)" % str(seen_types.keys()))
	expect(seen_types.has("WEAVER"), "Wave 1 spawns WEAVER (%s)" % str(seen_types.keys()))
	expect(max_bolts >= 5, "Weaver launches readable projectile volleys (max_bolts=%d)" % max_bolts)
	print("Wave 1 seen=%s max_bolts=%d live=%d" % [str(seen_types.keys()), max_bolts, game.enemies.size()])

	# 4. Verify grapple attaches to an overhead canopy anchor from the basin.
	game.player.reset()
	game.player.position = Vector3(0, 0.02, 24)
	game.player.reset_physics_interpolation()
	# Aim up toward central high arch (0, 20, 0) / inner beacon (0, 16, 28) -> look at (0, 20, 0).
	var target_anchor := Vector3(0, 20.0, 0)
	var to_anchor := target_anchor - (game.player.position + Vector3.UP * 1.5)
	game.cam.yaw = atan2(-to_anchor.x, -to_anchor.z)
	game.cam.pitch = atan2(to_anchor.y, Vector2(to_anchor.x, to_anchor.z).length())
	game.cam.place()
	var hooked := false
	for i in range(60):
		var cmd := Command.new()
		cmd.hook = true
		cmd.hook_pressed = (i == 0)
		await step(cmd)
		if game.player.hook.active or game.player.hook.flying:
			hooked = true
			break
	expect(hooked, "grapple hooks overhead canopy anchor in grounded arena")

	# 5. Clear all Wave 1 enemies rapidly and verify Wave 2 starts + player heals!
	game.player.health = 50
	var safety := 0
	while game.wave_spawner.wave == 1 and game.wave_spawner.breather_left <= 0.0 and safety < 800:
		for enemy in game.enemies.duplicate():
			if is_instance_valid(enemy) and enemy.hp > 0:
				enemy.damage(enemy.maximum)
		await step()
		safety += 1
	expect(game.wave_spawner.breather_left > 0.0 or game.wave_spawner.wave == 2, "Wave 1 clears cleanly")
	expect(game.player.health > 50, "clearing wave heals player (hp=%d)" % game.player.health)

	# Advance past the 2.5 s breather to enter Wave 2.
	for i in range(360):
		await step()
		if game.wave_spawner.wave == 2:
			break
	expect(game.wave_spawner.wave == 2, "advances to Wave 2 after breather (wave=%d)" % game.wave_spawner.wave)

	# Let Wave 2 materialize opening + some reinforcements and check types.
	var w2_types := {}
	for i in range(420):
		game.player.health = 100
		await step()
		for enemy in game.enemies:
			w2_types[enemy.archetype] = true
	print("Wave 2 seen=%s live=%d" % [str(w2_types.keys()), game.enemies.size()])
	expect(w2_types.has("SKITTERER") and w2_types.has("WEAVER"), "Wave 2 spawns its swarm (%s)" % str(w2_types.keys()))

	# 6. Switch cleanly back to Free Practice mode.
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	expect(game.run == null and game.motion.hover_kill_bonus == 0.25, "run tuning removed when returning to FREE")
	expect(game.arena == null, "arena released when returning to FREE")
	expect(game.wave_spawner == null, "wave spawner released when returning to FREE")
	expect(game.course.is_inside_tree(), "floating course re-attached when returning to FREE")
	expect(game.hud.wave_spawner == null, "HUD wave readout cleared when returning to FREE")
