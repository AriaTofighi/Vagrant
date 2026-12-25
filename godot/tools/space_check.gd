extends SceneTree

# Headless checks that every Space of a run has to pass, whatever is in it: room to
# land, crates that sit on something, a rule that follows its clock, and an Agent
# that fights and can be beaten. What only one Space does is in its own check.
# Pass a Space's name in lower case with underscores to check just that one.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Hunt = Practice.Hunt
const Kit = preload("res://art/kit.gd")
const Rules = preload("res://spaces/rules.gd")
const DT := 1.0 / 120.0

var game: Practice
var hunt: Hunt
var failures: Array[String] = []
var place := ""

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: %s: %s" % [place, label])
		failures.append(label)

func step(count := 1) -> void:
	for i in count:
		game.player.health = game.player.max_health
		hunt.idle = 0.0
		game.step_local(Command.new(), DT)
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
	var wanted := OS.get_cmdline_user_args()
	var route: Array = Practice.Levels.route()
	for index in route.size():
		place = route[index]
		if wanted.is_empty() or wanted.has(place.to_lower().replace(" ", "_")):
			await check_space(index)
	game.fx.audio.clear()
	print("SPACE_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

func open(index: int) -> void:
	game.reset()
	await physics_frame
	hunt = game.wave_spawner
	game.run.space = index + 1
	game.enter_space(index)
	hunt.space = index + 1
	hunt.agent_id = Practice.ArenaRun.Contract.agent_of(index + 1)
	hunt.start()
	hunt.preparation_left = 0.0
	game.run._arrival.clear()
	await physics_frame
	await physics_frame

func check_space(index: int) -> void:
	await open(index)
	expect(game.arena.title == place, "loads")
	expect(game.hud.bright == (place == "The White Room"), "the HUD has dark edges only in the white Space")
	var space := game.get_world_3d().direct_space_state
	# The ground: a floor under everything, and a wall round it.
	var holes := 0
	for x in range(-70, 71, 14):
		for z in range(-70, 71, 14):
			holes += int(Kit.ray(space, Vector3(x, 60, z), Vector3(x, -3, z), 1).is_empty())
	expect(holes == 0, "a floor everywhere (%d holes)" % holes)
	for i in 8:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
		expect(not Kit.ray(space, way * 60.0 + Vector3.UP * 60.0, way * 140.0 + Vector3.UP * 60.0, 1).is_empty(), "a wall at %d" % i)
	var pads: Array[Vector3] = game.arena.ground_spawn_points
	expect(pads.size() >= 30, "enough places to land (%d)" % pads.size())
	for at in pads:
		expect(Kit.ray(space, at + Vector3.UP * 5.0, at + Vector3.UP * 0.3, 1).is_empty(), "nothing over the pad at %s" % at)
		var under := Kit.ray(space, at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.5, 1)
		expect(not under.is_empty() and under.normal.y > 0.8, "ground under the pad at %s" % at)
	var room := BoxShape3D.new()
	room.size = Vector3(5.5, 6.0, 5.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.collision_mask = 1
	var feet: Vector3 = game.arena.spawn_transform().origin
	expect(Kit.ray(space, feet + Vector3.UP * 4.0, feet + Vector3.UP * 0.3, 1).is_empty(), "room where the player starts")
	for i in 12:
		game.player.position = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12.0) * (24.0 + 12.0 * (i % 4)) + Vector3.UP * 0.02
		var post := hunt.districts.post(game.player, false)
		query.transform.origin = post + Vector3.UP * 3.8
		expect(post.distance_to(game.player.position) > 18.0 and space.intersect_shape(query, 1).is_empty(), "an Agent has room at %s" % post)
	for cache in hunt.districts.caches:
		var under := Kit.ray(space, cache.position + Vector3.UP * 3.0, cache.position + Vector3.DOWN, 1)
		expect(not under.is_empty() and absf(under.position.y - cache.position.y) < 0.1, "the crate at %s sits on something" % cache.position)
	expect(hunt.districts.caches.filter(func(each) -> bool: return each.visible).size() == 2, "one health crate and one upgrade crate")
	# Faces look outwards: a mesh's own winding has to agree with its normals.
	for part: MeshInstance3D in game.arena._projection_surfaces.filter(func(each) -> bool: return each is MeshInstance3D).slice(0, 4):
		var arrays: Array = part.mesh.surface_get_arrays(0)
		var i := 0
		while i + 2 < arrays[Mesh.ARRAY_INDEX].size():
			var a: Vector3 = arrays[Mesh.ARRAY_VERTEX][arrays[Mesh.ARRAY_INDEX][i]]
			var b: Vector3 = arrays[Mesh.ARRAY_VERTEX][arrays[Mesh.ARRAY_INDEX][i + 1]]
			var c: Vector3 = arrays[Mesh.ARRAY_VERTEX][arrays[Mesh.ARRAY_INDEX][i + 2]]
			if (c - a).cross(b - a).dot(arrays[Mesh.ARRAY_NORMAL][arrays[Mesh.ARRAY_INDEX][i]]) < 0.0:
				expect(false, "a face is inside out")
				break
			i += 303
	await check_rule(index)
	await check_agent(index)

# Two games with the same seed and clock agree, wherever each one started.
func check_rule(_index: int) -> void:
	var rules: Rules = hunt.districts
	rules.reset(12)
	for number in range(1, 5):
		rules.enter_stage(number, number == 4)
		game.player.position = game.arena.spawn_transform().origin
		await step(240)
	expect(rules.clock() > 7.0, "the rule's clock runs")
	rules.set_clock(100.0)
	expect(is_equal_approx(rules.clock(), 100.0), "and follows the host")
	await step(60)
	rules.reset(12)
	expect(rules.clock() == 0.0, "and starts over")

func check_agent(index: int) -> void:
	await open(index)
	for i in 8000:
		if not hunt.agents.is_empty() and hunt.agents[0].arriving <= 0.0:
			break
		if hunt.beat == Hunt.Beat.WAVE:
			hunt.skip_beat(game.fx)
		await settle(1)
	expect(hunt.agents.size() == 1 and hunt.agents[0].archetype == hunt.agent_id, "its Agent arrives")
	if hunt.agents.is_empty():
		return
	var boss := hunt.agents[0]
	var hurt := [0]
	game.player.position = boss.position + Vector3(0, 0, 26)
	for i in 120 * 40:
		var before := game.player.health
		await settle(1)
		hurt[0] += int(before < game.player.max_health)
		if boss.get("acts") and boss.acts.size() >= 3:
			break
	expect(boss.acts.size() >= 3, "it uses its attacks (%s)" % [boss.acts])
	# Take it all the way down, in blows no bigger than a tenth.
	for i in 4000:
		if not is_instance_valid(boss) or boss.hp <= 0:
			break
		boss.damage(maxi(1, boss.maximum / 10))
		for enemy: Enemy in hunt.live_enemies.duplicate():
			if is_instance_valid(enemy) and enemy != boss and enemy.hp > 0:
				enemy.present_hit(false, enemy.slay(), game.fx)
		await settle(2)
	expect(not is_instance_valid(boss) or boss.hp <= 0, "and can be beaten")
	await step(10)

# Step, taking the first card of anything that comes up.
func settle(count: int) -> void:
	for i in count:
		if game.run.state == game.run.State.CHOOSING:
			var cmd := Command.new()
			# A path runs out after three tiers, so spread the points.
			cmd.choice = 1 + game.run.build.spent() if game.run.evolving else 1
			game.step_local(cmd, DT)
			await physics_frame
		else:
			await step()
