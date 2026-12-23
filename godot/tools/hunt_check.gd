extends SceneTree

# Headless checks for the Agent hunt: the districts, every kill order, the
# attacks survivors learn, crates, loitering and each Agent's own attacks.
# Name parts after -- to run them alone: map, crates, orders0 to orders2 (by
# first kill), or an Agent and its gained attacks, such as WITNESS1.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Hunt = preload("res://combat/hunt.gd")
const Cache = preload("res://combat/cache.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0

var game: Practice
var hunt: Hunt
var failures := 0
var finished := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func step(count := 1, heal := true) -> void:
	for i in count:
		if heal:
			game.player.health = game.player.max_health
		game.step_local(Command.new(), DT)
		await physics_frame

func fresh() -> void:
	game.reset()
	await physics_frame
	hunt = game.wave_spawner as Hunt
	choose()
	hunt.preparation_left = 0.0

func choose() -> void:
	while game.run.state == game.run.State.CHOOSING:
		var pick := Command.new()
		pick.choice = 1
		game.step_local(pick, DT)

func agent(id: String) -> Enemy:
	for each in hunt.agents:
		if each.archetype == id:
			return each
	return null

func kill(enemy: Enemy) -> void:
	enemy.present_hit(false, enemy.damage(enemy.hp), game.fx)

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	game.hunting = true
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty():
		parts = PackedStringArray(["map", "crates", "orders0", "orders1", "orders2", "CONSTABLE0", "CONSTABLE1", "CONSTABLE2",
			"WITNESS0", "WITNESS1", "WITNESS2", "TURNKEY0", "TURNKEY1", "TURNKEY2"])
	for part in parts:
		await fresh()
		var number := part.right(1).to_int()
		match part.rstrip("0123456789"):
			"map": await check_map()
			"crates": await check_crates()
			"orders": await check_orders(number)
			var id: await check_agent(id, number)
	# A script error abandons its part without failing it.
	expect(finished == parts.size(), "every part ran to the end")
	# Both formats and Free Practice share one game.
	game.hunting = false
	game.reset()
	await physics_frame
	expect(not game.wave_spawner is Hunt and game.arena.districts == null, "ten waves get the original arena back")
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	print("HUNT_CHECK ", "FAIL" if failures else "PASS", " ", " ".join(parts))
	game.fx.audio.clear()
	quit(1 if failures else 0)

func check_map() -> void:
	var space := game.get_world_3d().direct_space_state
	expect(hunt.agents.size() == 3 and hunt.agents.all(func(a: Enemy) -> bool: return a.dormant), "three Agents wait")
	for each in hunt.agents:
		expect(each.cargo != "", each.archetype + " carries salvage")
		var box := BoxShape3D.new()
		box.size = Vector3(4.5, 5.0, 4.5)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = box
		query.collision_mask = 1
		query.transform.origin = each.position + Vector3.UP * (0.0 if each.flying else 3.0)
		expect(space.intersect_shape(query).is_empty(), each.archetype + " has room at its post")
	for at: Vector3 in game.arena.ground_spawn_points:
		expect(Kit.ray(space, at + Vector3.UP * 9.0, at + Vector3.UP * 0.3, 1).is_empty(), "clear drop pad at %s" % at)
	expect(game.arena.ground_spawn_points.size() >= 36, "enough drop pads remain (%d)" % game.arena.ground_spawn_points.size())
	for cache in hunt.districts.caches:
		var under := Kit.ray(space, cache.position + Vector3.UP * 4.0, cache.position + Vector3.DOWN, 1)
		expect(not under.is_empty() and absf(under.position.y - cache.position.y) < 0.1, "a crate sits on its roof")

	# The HUD lists each Agent, with nothing hidden behind the intro.
	var drawn := [0]
	game.hud.draw.connect(func() -> void: drawn[0] += 1)
	await step(20)
	for i in 5:
		await process_frame
	expect(drawn[0] > 0 and game.hud.is_visible_in_tree() and game.hud.run.game.hunting, "the hunt HUD draws")

	# Barriers stop shots until they break, and stop routing machines too.
	var block := hunt.districts.barriers[0]
	var routes: int = game.arena.chase_obstacles.size()
	var from := block.position + Vector3(0, 1.4, 6)
	expect(Kit.ray(space, from, from + Vector3.FORWARD * 12.0, 1).get("collider") == block, "a barrier is cover")
	block.damage(block.hp)
	await physics_frame
	expect(Kit.ray(space, from, from + Vector3.FORWARD * 12.0, 1).is_empty(), "until it breaks")
	expect(game.arena.chase_obstacles.size() == routes - 1, "and machines path through the gap")
	hunt.districts.reset()
	expect(block.standing() and game.arena.chase_obstacles.size() == routes, "a new run repairs it")

	# Standing still brings company, moving on ends it.
	var caught := [0]
	hunt.caught.connect(func() -> void: caught[0] += 1)
	game.player.position = Vector3(0, 0.02, 24)
	await step(int((Hunt.LOITER_TIME + 0.5) * 120))
	expect(caught[0] == 1 and hunt.exposed, "loitering is noticed")
	await step(int(Hunt.LOITER_REPEAT * 120))
	expect(caught[0] == 2, "and noticed again")
	game.player.velocity = Vector3(0, 0, -14)
	await step(2)
	expect(not hunt.exposed, "moving on ends it")

	finished += 1

func check_crates() -> void:
	# Crates: health, then an upgrade that brings larger machines.
	for cache in hunt.districts.caches:
		var owned: int = game.run.build.pieces()
		game.player.position = cache.position + cache.basis.x * 1.2
		game.player.velocity = Vector3.ZERO
		game.player.health = 20
		await step(3, false)
		expect(cache.opened, "reaching a crate opens it")
		if cache.kind == Cache.Kind.HEALTH:
			expect(game.player.health >= 70, "the medical crate heals")
			continue
		await step(60)
		expect(game.run.state == game.run.State.CHOOSING, "an upgrade crate offers a choice")
		choose()
		expect(game.run.build.pieces() == owned + 1, "and it is kept")
	# Left alone, the nearest Agent comes looking.
	await fresh()
	hunt._calm = Hunt.PATIENCE - 0.02
	await step(5)
	expect(hunt.engaged().size() == 1 and game.run.boss == hunt.engaged()[0], "an idle hunt comes to you")
	finished += 1

func check_orders(first: int) -> void:
	for second in 2:
		await fresh()
		var order := Hunt.AGENTS.duplicate()
		var names: Array[String] = [order.pop_at(first), order.pop_at(second), order[0]]
		for i in 3:
			var target := agent(names[i])
			var label := " > ".join(names)
			expect(target != null and target.gains == i, "%s: number %d knows %d new attacks" % [label, i + 1, i])
			kill(target)
			await step(4)
			expect(hunt.fallen == i + 1, label + ": counted")
			if i < 2:
				await step(170)
				expect(game.run.state == game.run.State.CHOOSING, label + ": a kill offers an upgrade")
				choose()
		await step(280)
		expect(game.run.state == game.run.State.WON, " > ".join(names) + ": the third kill wins")
		expect(game.run.record.has("rank"), "with a rank")
	if first > 0:
		finished += 1
		return
	# Two Agents can fall in the same instant, and dying still ends it.
	await fresh()
	kill(hunt.agents[0])
	kill(hunt.agents[1])
	await step(170)
	var offers := 0
	for i in 2:
		if game.run.state == game.run.State.CHOOSING:
			offers += 1
			choose()
		await step(90)
	expect(offers == 2, "a double kill owes two upgrades (%d)" % offers)
	game.hurt(game.player, 9999, "TURNKEY")
	expect(game.run.state == game.run.State.LOST, "death ends the hunt")
	finished += 1

# Fight one Agent with a passive player and record what it does.
func check_agent(id: String, gains: int) -> void:
	for other in hunt.agents.duplicate():
		if other.archetype != id:
			hunt.live_enemies.erase(other)
			hunt.agents.erase(other)
			game.remove_enemy(other)
	var it := agent(id)
	it.gains = gains
	it.dormant = false
	if gains > 0:
		it.damage(it.maximum / 2 + 1)
		expect(it.enraged, id + " turns at half health")
	var seen := {}
	var hurt := 0
	var home := it.position
	var roam := 0.0
	for i in 120 * 16:
		# Circle the Agent, near for the first half and far for the second.
		var away := 7.0 if i < 960 else (44.0 if id == "TURNKEY" else 26.0)
		var angle := i / 120.0 * (1.1 if i < 960 else 0.35)
		var spot := it.position.slide(Vector3.UP) + Vector3(sin(angle), 0, cos(angle)) * away
		spot = it.inside_arena(spot, 6.0)
		spot.y = game.arena.ground_y_at(spot) + 0.02
		if i % 120 == 0 or game.player.position.distance_to(spot) > 12.0:
			game.player.position = spot
		game.player.velocity = (spot - game.player.position).limit_length(8.0)
		hunt._queue.assign(["SKITTERER"])
		hunt._spawn_cd = 1.0
		hunt.idle = 0.0
		game.player.health = game.player.max_health
		game.player.protection = 0.0
		game.step_local(Command.new(), DT)
		if game.player.health < game.player.max_health:
			hurt += 1
		await physics_frame
		if it.threat_label != "":
			seen[it.threat_label] = true
		for kind: String in ["shockwaves", "burns", "mortars"]:
			if kind in game.hazards and game.hazards.get(kind).any(func(h) -> bool: return h.active if "active" in h else false):
				seen[kind] = true
		if game.projectiles.bolts.any(func(b) -> bool: return b.ttl > 0):
			seen["bolts"] = true
		if "decoy_live" in it and it.decoy_live:
			seen["decoy"] = true
		roam = maxf(roam, it.position.distance_to(home))
	print("  ", id, " gains ", gains, ": ", ", ".join(seen.keys()), "; hits ", hurt, "; roamed %.0f m" % roam)
	expect(it.is_inside_tree() and it.position.y > -1.0 and absf(it.position.x) < 112 and absf(it.position.z) < 112, id + " stays in the arena")
	expect(roam > 5.0, id + " leaves its post")
	expect(hurt > 0, id + " can hurt a slow player")
	expect(seen.has("bolts"), id + " fires bolts")
	if id == "WITNESS":
		expect(seen.has("decoy") == (gains >= 1), "the decoy belongs to the first gain")
	if id == "TURNKEY":
		expect(seen.has("mortars"), "the Turnkey shells anyone who stays away")
	finished += 1
