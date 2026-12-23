extends SceneTree

# Headless verification for Loitering:
# - Checks climb lanes, high grapple anchors and floor coverage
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
	# 1. Start Loitering.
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
	var lens := game.get_viewport().get_camera_3d()
	expect(lens != game.cam and lens.global_position.y > 100, "aerial view above the bowl")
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
	await choose()
	expect(game.run.build.upgrades.size() == 1 and not game.run.halted(), "taking an upgrade opens the level")
	expect(game.wave_spawner != null and game.wave_spawner.active, "wave spawner active on start")
	expect(game.wave_spawner.wave == 1, "starts on Wave 1")
	expect(game.arena.swing_points.size() == 21, "suspended grapple routes")
	expect(game.hud.wave_spawner == game.wave_spawner, "HUD connected to wave spawner")

	# 2. Begin above the towers so no probe starts inside a wall.
	var space := game.get_world_3d().direct_space_state
	var half := game.arena.combat_arena_bounds().end.x
	var extent := int(half) - 2
	var holes := 0
	for gx in range(-extent, extent + 1, 10):
		for gz in range(-extent, extent + 1, 10):
			var query := PhysicsRayQueryParameters3D.create(
				Vector3(gx, 60.0, gz), Vector3(gx, -5.0, gz), 1
			)
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				holes += 1
	expect(holes == 0, "continuous floor across Loitering (holes=%d)" % holes)
	expect(game.arena.climb_lanes.size() == 4, "one optional climb per side")
	for lane in game.arena.climb_lanes:
		var middle := lane.origin + Vector3.UP * 6.0
		for side: float in [-1.0, 1.0]:
			var across := lane.basis.x * side
			var face := space.intersect_ray(PhysicsRayQueryParameters3D.create(middle, middle + across * 4, 1))
			expect(not face.is_empty() and face.normal.dot(across) < -0.99
					and absf(middle.distance_to(face.position) - game.arena.CLIMB_GAP * 0.5) < 0.05,
					"opposing kick face at %s" % str(middle))

	# The bedrock is continuous even if an outer deck is missing. Check
	# terrace height, the new boundary and all reinforcement pads separately.
	expect(half == 112, "112 m from center to rim")
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var rim := PhysicsRayQueryParameters3D.create(axis * (half - 6) + Vector3.UP * 7,
				axis * (half + 6) + Vector3.UP * 7, 1)
		var contact := space.intersect_ray(rim)
		expect(not contact.is_empty() and absf(contact.position.dot(axis) - half) < 0.05,
				"outer wall at %s" % str(axis))
		for d in [60, 84, half - 3]:
			var at: Vector3 = axis * d
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 10, at, 1)
			var deck := space.intersect_ray(ray)
			expect(not deck.is_empty() and absf(deck.position.y - game.arena.TERRACE_Y) < 0.05,
					"terrace at %s" % str(at))
	expect(game.arena.ground_spawn_points.size() == 48, "ground reinforcements")
	expect(game.arena.air_spawn_points.size() == 24, "air reinforcements")
	for pad in game.arena.ground_spawn_points:
		var ray := PhysicsRayQueryParameters3D.create(pad + Vector3.UP * 4, pad - Vector3.UP, 1)
		var deck := space.intersect_ray(ray)
		expect(not deck.is_empty() and absf(deck.position.y - pad.y) < 0.05,
				"clear spawn at %s" % str(pad))

	# Sweep the center and bank. Ground cover belongs outside the speed circuit.
	for i in 32:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 32.0)
		for distance in range(0, 81, 4):
			var at := axis * distance
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 14, at - Vector3.UP, 1)
			var hit := space.intersect_ray(ray)
			expect(not hit.is_empty() and absf(hit.position.y - game.arena.ground_y_at(at)) < 0.05,
					"clear bank at %s" % str(at))

	# 3. Movement is available before the first warning and the run clock waits.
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
	for i in 360:
		await step()
	expect(game.wave_spawner.pending_count() == 1 and game.enemies.is_empty(), "one warning after the countdown")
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
	expect(max_bolts >= 5, "Weaver launches readable projectile volleys (max_bolts=%d)" % max_bolts)
	print("Wave 1 seen=%s max_bolts=%d live=%d" % [str(seen_types.keys()), max_bolts, game.enemies.size()])

	# 4. Catch the high socket above the north bank and boost across the cable.
	game.player.reset()
	# Stand past the lower socket, which would win from directly below it.
	game.player.position = Vector3(0, 10, -48)
	game.player.reset_physics_interpolation()
	game.cam.reset(game.player.position)
	var target_anchor := Vector3(0, 46.74, -64)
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
		if game.player.hook.active:
			hooked = true
			break
	expect(hooked and game.player.hook.point.distance_to(target_anchor) < 0.1, "caught high socket")
	if hooked:
		var boost := Command.new()
		boost.hook = true
		boost.move = Vector2.RIGHT
		boost.dash_pressed = true
		await step(boost)
		expect(game.player.dash_started and game.player.hook.active and game.player.velocity.x > 5,
				"sideways dash accelerates without dropping the cable")

	# 5. Clear all Wave 1 enemies rapidly and verify Wave 2 starts + player heals!
	game.player.health = 50
	var safety := 0
	while game.wave_spawner.wave == 1 and game.wave_spawner.breather_left <= 0.0 and safety < 3000:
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
	for i in range(1080):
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
