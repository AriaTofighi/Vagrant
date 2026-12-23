extends SceneTree

# Headless checks for the hunt: the start, waves and how they land, guards,
# scrap, the choices between Spaces and how their cards fit, crates, loitering,
# a whole run, each Space, and each Agent's own attacks.
# Name parts after -- to run them alone. An Agent's name runs it calm with 0 and
# past half health with 1, such as WITNESS1.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Hunt = preload("res://combat/hunt.gd")
const Cache = preload("res://combat/cache.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Contract = preload("res://run/contract.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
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

# Skip the waves and bring this Agent down.
func bring(id: String) -> Enemy:
	hunt._groups.clear()
	hunt._queue.clear()
	for slot in hunt._pending:
		hunt._hide_slot(slot)
	for each in hunt.live_enemies.duplicate():
		hunt.live_enemies.erase(each)
		game.remove_enemy(each)
	hunt.agents.clear()
	hunt.agent_id = id
	hunt.stage = Hunt.WAVE_COUNT + 1
	hunt.beat = Hunt.Beat.REST
	hunt._rest = 0.0
	await step(2)
	expect(hunt.agents.size() == 1 and hunt.agents[0].archetype == id, id + " turns up")
	return hunt.agents[0]

func land(it: Enemy) -> void:
	var guard := 0
	while it.arriving > 0.0 and guard < 600:
		guard += 1
		await step()

func kill(enemy: Enemy) -> void:
	enemy.present_hit(false, enemy.slay(), game.fx)

# Clear what is here now, and whatever else the wave still holds.
func finish_wave() -> void:
	var before := hunt.stage
	var guard := 0
	while hunt.beat == Hunt.Beat.WAVE and hunt.stage == before and guard < 4000:
		guard += 1
		for enemy in hunt.live_enemies.duplicate():
			if is_instance_valid(enemy) and enemy.hp > 0:
				kill(enemy)
		await step()

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty():
		parts = PackedStringArray(["start", "lessons", "waves", "guards", "scrap", "cards", "map", "crates", "dev", "run", "contracts", "unlocks",
			"trespass", "rings", "paths", "breaking", "resisting", "routes2", "routes3", "eviction"])
		for id: String in Contract.EARLY + Contract.LATE:
			parts.append_array([id + "0", id + "1"])
	for part in parts:
		await fresh()
		var number := part.right(1).to_int()
		match part.rstrip("0123456789"):
			"start": await check_start()
			"cards": await check_cards()
			"map": await check_map()
			"crates": await check_crates()
			"dev": await check_dev()
			"lessons": await check_lessons()
			"waves": await check_waves()
			"guards": await check_guards()
			"scrap": await check_scrap()
			"run": await check_run()
			"trespass": await check_trespass()
			"rings": await check_rings()
			"paths": await check_paths()
			"breaking": await check_breaking_in()
			"resisting": await check_resisting()
			"eviction": await check_eviction()
			"routes": await check_paths(number)
			"contracts": await check_contracts()
			"unlocks": await check_unlocks()
			var id: await check_agent(id, number == 1)
	# A script error abandons its part without failing it.
	expect(finished == parts.size(), "every part ran to the end")
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	print("HUNT_CHECK ", "FAIL" if failures else "PASS", " ", " ".join(parts))
	game.fx.audio.clear()
	quit(1 if failures else 0)

# Put the run straight into another Space.
func trespass(index := 1) -> void:
	game.enter_space(index)
	hunt.space = index + 1
	hunt.start()
	hunt.preparation_left = 0.0
	await physics_frame
	await physics_frame

func check_trespass() -> void:
	# Aiming at a breakable wall on the way out used to stop the next Space.
	game.weapon.focus = hunt.districts.barriers[0]
	game.load_space(1)
	expect(game.weapon.focus == null, "the gun lets go of a wall that is left behind")
	var began := Time.get_ticks_msec()
	await trespass()
	print("  Trespass opens in %d ms" % (Time.get_ticks_msec() - began))
	expect(game.arena.title == "Trespass", "the map changes")
	check_ground()
	var p := game.player
	var arena := game.arena
	var ground := func(at: Vector3) -> Vector3: return at + Vector3.UP * (arena.ground_y_at(at) + 0.02)
	var space := game.get_world_3d().direct_space_state
	for i in 64:
		for radius: float in [20.0, 34.0, 44.0, 52.0, 60.0, 71.0, 100.0]:
			var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.37) / 64) * radius
			var under := Kit.ray(space, Vector3(at.x, 9, at.z), Vector3(at.x, -4, at.z), 1)
			# Hedges and pillars stand on the floor.
			if not under.is_empty() and under.normal.y > 0.7 and under.position.y < 6.0:
				expect(absf(under.position.y - arena.ground_y_at(at)) < 0.12, "the floor is solid at %s (%.2f)" % [at, under.position.y])
	# The searchlight, in the open and under a deck.
	for sheltered in [false, true]:
		var spot: Vector3 = ground.call(Vector3(0, 0, -52) if sheltered else Vector3(-20, 0, -72))
		hunt.watch.angle = atan2(-spot.x, -spot.z) - 0.2
		p.spotted = 0.0
		for i in 90:
			p.position = spot
			p.velocity = Vector3.ZERO
			hunt._watch_player(DT, p, game.fx)
		expect((p.spotted > 0.0) == not sheltered, "the light %s" % ["misses anyone under a deck" if sheltered else "spots you in the open"])
		if not sheltered:
			expect(hunt.bolts_haste > 1.0, "which speeds up bolts")
	# Most of the open yard is within its reach.
	var lit := 0
	var open := 0
	for i in 72:
		for radius: float in [80.0, 90.0, 100.0]:
			var at: Vector3 = ground.call(Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 72.0) * radius) + Vector3.UP
			if Kit.ray(space, at, at + Vector3.UP * 24.0, 1).is_empty():
				open += 1
				lit += int(hunt.watch.sees(at))
	expect(lit > open * 0.7, "the tower overlooks the yards (%d of %d)" % [lit, open])
	hunt.watch.angle = 1.5
	p.position = ground.call(Vector3(0, 0, -52))
	p.spotted = 5.0
	for i in 160:
		hunt._watch_player(DT, p, game.fx)
	expect(p.spotted == 0.0, "a roof shakes it off early")
	p.position = ground.call(Vector3(-20, 0, -72))
	p.velocity = Vector3.ZERO
	hunt._groups.clear()
	await step(int((Hunt.LOITER_TIME + 1.0) * 120))
	expect(not hunt.exposed, "standing still is no offence here")
	for i in 5:
		await process_frame
	# The way round, by the lane, never rises above the terrace.
	for i in 72:
		var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 72.0) * 52.0
		var clear := Kit.ray(space, at + Vector3.UP * 0.6, at.rotated(Vector3.UP, TAU / 72.0) + Vector3.UP * 0.6, 1)
		expect(clear.is_empty(), "the lane is open at %d degrees" % (i * 5))
	# And back again for the next run.
	await fresh()
	expect(game.arena.title == "Loitering" and hunt.watch == null, "a new run starts in Loitering")
	finished += 1

func check_paths(index := 1) -> void:
	await trespass(index)
	var goals: Array[Vector3] = [Vector3(0, 0, -52), Vector3(-14, 0, -76), Vector3(38, 0, 36), Vector3(12, 0, 8), Vector3(80, 0, -40)]
	if index == 2:
		# From the open top down to the bottom, and back up to the rim.
		for shutter in game.arena.shutters:
			shutter.open()
		for i in 240:
			hunt.districts.tick(DT, game.players, [], game.fx)
		await physics_frame
		goals = [Vector3(0, 0, -56), Vector3(-10, 0, 12), Vector3(38, 0, 36), Vector3(90, 0, -20)]
	hunt.live_enemies.clear()
	hunt.active = false
	var points := game.arena.ground_spawn_points
	var late := 0
	var total := 0
	for goal: Vector3 in goals:
		var runners: Array[Enemy] = []
		for i in range(0, points.size(), 4):
			runners.append(game._spawn_wave_enemy("SKITTERER" if i % 8 else "STRIDER", points[i]))
		var left := runners.duplicate()
		for tick in 120 * (15 if index == 2 else 12):
			game.player.position = goal + Vector3.UP * (game.arena.ground_y_at(goal) + 0.02)
			game.player.velocity = Vector3.ZERO
			game.player.protection = 1.0
			await step()
			left = left.filter(func(e: Enemy) -> bool: return e.position.distance_to(game.player.position) > 9.0)
			if left.is_empty():
				break
		total += runners.size()
		late += left.size()
		for e: Enemy in left:
			print("  stuck: ", e.archetype, " at ", e.position.round(), " state ", e.state if "state" in e else 0, " speed %.1f" % e.velocity.length(), " going to ", goal)
		for e in runners:
			game.remove_enemy(e)
	expect(late == 0, "every machine finds its way (%d of %d late)" % [late, total])
	finished += 1

func solid_floor(radii: Array[float]) -> void:
	var space := game.get_world_3d().direct_space_state
	for i in 48:
		for radius in radii:
			var at := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.37) / 48) * radius
			var ground := game.arena.ground_y_at(at)
			var under := Kit.ray(space, Vector3(at.x, ground + 1.0, at.z), Vector3(at.x, ground - 3.0, at.z), 1)
			expect(not under.is_empty() and under.position.y > ground - 0.12, "the floor is solid at %s" % at.round())

# Each wave opens the next level, and the Agent waits for the bottom one.
func check_breaking_in() -> void:
	await trespass(2)
	var arena = game.arena
	check_drops()
	solid_floor([4.0, 30.0, 60.0, 81.0, 83.0, 100.0])
	var p := game.player
	var heights: Array[float] = [arena.TERRACE_Y, arena.MIDDLE_Y, arena.BOTTOM_Y]
	for level in 3:
		hunt._groups.clear()
		hunt._queue.clear()
		p.position = Vector3(3, heights[level] + 0.05, 14)
		p.velocity = Vector3.ZERO
		if level < 2:
			# Keep the wave open while the floor is looked at.
			hunt._groups.append("S")
			hunt._group_size = 0
		await step(30)
		expect(p.is_on_floor() and absf(p.position.y - heights[level]) < 0.2, "level %d holds (%.1f)" % [level, p.position.y])
		if level == 2:
			break
		await finish_wave()
		expect(p.is_on_floor(), "with a warning before the floor goes")
		for i in 700:
			choose()
			await step()
			if p.is_on_floor() and p.position.y < heights[level] - 4.0:
				break
		expect(absf(p.position.y - heights[level + 1]) < 0.3, "the player lands a level down (%.1f)" % p.position.y)
		solid_floor([4.0, 26.0, 40.0, 60.0, 74.0, 100.0])
		check_drops()
	# Every level is a way back up on foot.
	for from: float in [30.0, 66.0]:
		expect(absf(arena.terrain_y(Vector3(0, 0, from + 9.0)) - arena.terrain_y(Vector3(0, 0, from + 7.0))) / 2.0 < 0.9, "the bank can be walked")
	var it := await bring("TURNKEY")
	expect(absf(it.position.y - arena.ground_y_at(it.position)) < 1.0 and it.position.y < arena.MIDDLE_Y + 1.0, "the Agent lands on the lowest level (%.1f)" % it.position.y)
	finished += 1

func check_drops() -> void:
	var space := game.get_world_3d().direct_space_state
	var points := game.arena.ground_spawn_points
	expect(points.size() >= 24, "enough drop pads (%d)" % points.size())
	for at in points:
		var under := Kit.ray(space, at + Vector3.UP * 8.0, at + Vector3.DOWN, 1)
		expect(not under.is_empty() and absf(under.position.y - at.y) < 0.3, "clear drop pad at %s" % at.round())

func check_resisting() -> void:
	await trespass(3)
	var walls = game.arena.walls
	check_ground()
	solid_floor([4.0, 24.5, 50.0, 100.0])
	var p := game.player
	var MovingWalls = walls.get_script()
	var before: int = game.arena.chase_obstacles.size()
	var up: Array = walls.walls.filter(func(w) -> bool: return w.raised == 1.0)
	expect(up.size() * 2 == walls.walls.size(), "half the walls stand")
	# Ride one up, hang on to another as it goes down.
	var riser = walls.walls.filter(func(w) -> bool: return w.raised == 0.0)[0]
	var warned := false
	var highest := 0.0
	for i in int((MovingWalls.PERIOD + 1.5) * 120):
		if walls.shifts == 0:
			p.position = riser.at + Vector3.UP * 0.02
			p.velocity = Vector3.ZERO
			warned = warned or walls.warning()
			expect(walls.warning() or walls._clock <= MovingWalls.PERIOD - MovingWalls.WARNING, "a warning comes first")
		await step()
		highest = maxf(highest, p.position.y - riser.at.y)
	expect(warned and walls.shifts == 1, "the walls change over once")
	expect(highest > MovingWalls.HEIGHT + 4.0, "a rising wall throws the player clear (%.1f m)" % highest)
	expect(up.all(func(w) -> bool: return w.raised == 0.0 and w.shape.disabled) and riser.raised == 1.0, "one set down, the other up")
	expect(game.arena.chase_obstacles.size() == before, "and machines know the new layout")
	# A hook on a wall lets go when it sinks.
	p.hook.active = true
	p.hook.attached = true
	p.hook.point = riser.at + Vector3.UP * 5.0
	walls._let_go(riser, game.players)
	expect(not p.hook.active, "a hook does not hold on to a wall in the floor")
	finished += 1

func check_eviction() -> void:
	game.run.space = 5
	await trespass(4)
	await step(2)
	var boss: Enemy = hunt.agents[0]
	expect(hunt.agents.size() == 1 and boss.archetype == "LANDLORD", "the Landlord waits alone")
	check_drops()
	solid_floor([4.0, 40.0, 69.0, 72.0, 100.0])
	expect(game.arena.walls.walls.all(func(w) -> bool: return w.raised == 0.0), "the walls are down")
	var seen := {}
	var hurt := 0
	var worst := 0.0
	await land(boss)
	for phase in range(1, 5):
		expect(boss.phase == phase, "quarter %d" % phase)
		var acts: Dictionary = {}
		if phase > 1:
			expect(boss.warded and not boss.damage(500) and boss.hp == boss.maximum * (5 - phase) / 4, "nothing hurts them while they show the new rule")
			var guard := 0
			while boss.warded and guard < 2400:
				guard += 1
				hunt._support = 9.0
				hunt.idle = 0.0
				await step()
				if boss.act != 0:
					acts[boss.act] = true
			expect(boss.open_left > 0.0, "and then they are wide open (%.1f s)" % (guard / 120.0))
		for i in 120 * 18:
			var angle := i / 120.0 * 0.5
			var spot := Vector3(sin(angle), 0, cos(angle)) * 34.0
			spot.y = game.arena.ground_y_at(spot) + 0.02
			if i % 60 == 0:
				game.player.position = spot
				game.player.velocity = Vector3.ZERO
			hunt._support = 9.0
			hunt.idle = 0.0
			game.player.protection = 0.0
			game.player.health = game.player.max_health
			game.step_local(Command.new(), DT)
			await physics_frame
			hurt += int(game.player.health < game.player.max_health)
			if boss.act != 0:
				acts[boss.act] = true
			if boss.turning <= 0.0:
				worst = maxf(worst, absf(boss.position.y - (game.arena.ground_y_at(boss.position))))
		seen.merge(acts)
		print("  quarter ", phase, ": acts ", acts.keys(), " hits ", hurt)
		expect(acts.size() >= mini(3, 1 + phase), "quarter %d uses %d attacks" % [phase, acts.size()])
		expect(hunt.watch.visible == (phase >= 2), "the light belongs to the second quarter")
		expect(game.arena.shutters[0].closed == (phase < 3), "the floor to the third")
		expect(game.arena.walls.running == (phase == 4), "and the walls to the last")
		if phase < 4:
			boss.damage(99999)
			expect(boss.hp == boss.maximum * (4 - phase) / 4 and boss.phase == phase + 1, "one hit never skips a quarter")
			expect(not boss.damage(50) and boss.hp == boss.maximum * (4 - phase) / 4, "and there is a breath between them")
	expect(seen.size() == 5, "every attack is used")
	expect(hurt > 3, "the Landlord can hurt a slow player")
	expect(worst < 9.6, "and stays on the ground")
	kill(boss)
	expect(boss.hp <= 0, "and can be beaten")
	await step(280)
	expect(game.run.state == game.run.State.WON, "which wins the run")
	finished += 1

# Clear the first Space and stop at the contracts.
func to_contracts() -> void:
	await fresh()
	await bring("CONSTABLE")
	kill(hunt.agents[0])
	await to_choice()
	while game.run.contracts.is_empty() and game.run.halted():
		choose_one(1)

func to_choice(ticks := 700) -> void:
	for i in ticks:
		if game.run.state == game.run.State.CHOOSING:
			return
		await step()

func choose_one(number: int) -> void:
	var pick := Command.new()
	pick.choice = number
	game.step_local(pick, DT)

func check_contracts() -> void:
	var run := game.run
	var seen := {}
	for value in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = value
		var met: Array[String] = []
		for space in range(2, 5):
			var pair := Contract.draw(rng, Build.new().salvage_pool(), space, met)
			expect(pair[0].agent != pair[1].agent and not met.has(pair[0].agent) and not met.has(pair[1].agent), "two contracts name two Agents nobody has met")
			expect(pair[1].hard and not pair[0].hard and pair[0].salvage.size() == 2 and pair[1].salvage.is_empty(), "one is hard, one pays salvage")
			expect(space > 2 or not Contract.LATE.has(pair[0].agent) and not Contract.LATE.has(pair[1].agent), "the later Agents wait for Space 3")
			seen[pair[0].agent] = true
			met.append(pair[value % 2].agent)
	expect(seen.size() == 9, "everyone gets a turn (%d)" % seen.size())
	for choice in [1, 2]:
		await to_contracts()
		expect(run.contracts.size() == 2 and game.screen._cards.size() == 2, "a clear Space ends in two contracts")
		var picked: Contract = run.contracts[choice - 1]
		choose_one(3)
		expect(run.contracts.size() == 2, "there is no third")
		choose_one(choice)
		expect(run.space == 2 and not run.halted() and game.arena.title == "Trespass", "signing one enters the Space")
		expect(hunt.agent_id == picked.agent and hunt.agents.is_empty(), "its Agent comes later")
		expect(hunt.hard == picked.hard and hunt.extra_crowd == (Contract.HARD_CROWD if picked.hard else 0), "a hard contract brings a bigger crowd")
		hunt.preparation_left = 0.0
		var pieces: int = run.build.pieces()
		var it := await bring(picked.agent)
		expect(it.cargo == ("" if picked.hard else picked.salvage[0]), "carrying what it promised")
		kill(it)
		var rare := 0
		await to_choice()
		for i in 4:
			if run.state != run.State.CHOOSING or not run.contracts.is_empty():
				break
			if run.offer.all(func(id: String) -> bool: return Build.rarity(id) != "Common"):
				rare += 1
			choose_one(1)
			await step(2)
		expect(rare >= choice, "%s contract pays %d rarer offers" % ["a hard" if choice == 2 else "an easy", rare])
		expect(run.build.pieces() == pieces + 1 + (1 if picked.hard else 2), "and what it said it would")
		expect(run.contracts.size() == 2, "then the next two")
	await fresh()
	expect(hunt.extra_crowd == 0 and not hunt.hard, "a new run forgets the contract")
	finished += 1

func check_unlocks() -> void:
	var run := game.run
	# Codes.
	for value: int in [0, 1, 0xFFFFFFFF, 0x9E3779B9]:
		for pool: int in [0, 0x55, 0xFF]:
			expect(RunSeed.read(RunSeed.code(value, pool)) == ([value, pool] as Array[int]), "a code reads back")
	expect(RunSeed.read("ABC").is_empty() and RunSeed.read("ABCD-EF!H").is_empty(), "nonsense is not a code")
	expect(RunSeed.read(" abcd efgo ") == RunSeed.read("ABCD-EFG0"), "small letters, spaces and look-alikes are fine")
	# A run drawn from a bare pool never offers what is locked.
	game.run_pool = 0
	for value in 12:
		game.run_seed = value
		await fresh()
		expect(Contract.FIRST.has(hunt.agent_id), "no transfers yet")
		for i in 20:
			for id in run.build.offer(run._rng) + run._salvage(3):
				expect(not Unlocks.SEEDED.has(id), id + " stays locked")
	# With transfers, Loitering draws from everyone, and a seed repeats itself.
	game.run_pool = 0x7F
	var rosters := {}
	for value in 24:
		var twice := []
		for i in 2:
			game.run_seed = value
			await fresh()
			twice.append([hunt.agent_id, run.build.upgrades.duplicate()])
		expect(str(twice[0]) == str(twice[1]), "a seed brings back the same run")
		rosters[twice[0][0]] = true
	expect(rosters.size() > 5, "different seeds bring different Agents (%d)" % rosters.size())
	game.run_pool = Unlocks.USUAL
	game.run_seed = 0
	# Feats, on a player who has nothing.
	const PATH := "user://unlocks-check.dat"
	DirAccess.remove_absolute(PATH)
	var unlocks := Unlocks.new()
	unlocks.path = PATH
	unlocks.load_data([] as Array[String])
	expect(unlocks.open.is_empty() and not unlocks.has_gun("Blaster") and unlocks.has_gun("Carbine"), "a new player starts with two guns")
	game.unlocks = unlocks
	game.chosen_code = "0000-0000"
	await fresh()
	kill(await bring("CONSTABLE"))
	await step(2)
	expect(unlocks.open.is_empty(), "a typed seed earns nothing")
	game.chosen_code = ""
	await fresh()
	kill(await bring("CONSTABLE"))
	await step(2)
	expect(unlocks.has("locator") and run.earned.has("locator"), "an Agent earns the Locator")
	expect(unlocks.has("blaster") and unlocks.has("thick_coat"), "a clear Space earns the Blaster, and a clean one the coat")
	expect(not unlocks.has("transfers") and not unlocks.has("aftershock"), "and nothing else %s" % [unlocks.open])
	await fresh()
	var p := game.player
	p.velocity = Vector3(60, 0, 0)
	run._check_feats(DT)
	expect(unlocks.has("sonic_boom"), "speed")
	run.chain = 5
	run.momentum.value = 1.0
	for i in 970:
		run._check_feats(DT)
	expect(unlocks.has("static_charge") and unlocks.has("adrenaline"), "tricks and Momentum")
	var it := await bring("CONSTABLE")
	for i in 5:
		run._count_kill(it)
	expect(unlocks.has("aftershock"), "quick kills")
	run._finish(run.State.WON)
	expect(unlocks.has("transfers") and run.earned.size() == 5, "winning earns transfers %s" % [run.earned])
	var again := Unlocks.new()
	again.path = PATH
	again.load_data([] as Array[String])
	expect(again.open == unlocks.open, "unlocks are saved")
	DirAccess.remove_absolute(PATH)
	again.load_data([PATH.replace("unlocks-check", "check-earlier")] as Array[String])
	expect(again.open.is_empty(), "no earlier save, no head start")
	DirAccess.remove_absolute(PATH)
	again.load_data(["res://project.godot"] as Array[String])
	expect(again.has_gun("Blaster") and again.has_gun("Locator") and not again.has("transfers"), "earlier players keep every gun")
	DirAccess.remove_absolute(PATH)
	finished += 1

func check_start() -> void:
	game.reset()
	await physics_frame
	hunt = game.wave_spawner as Hunt
	expect(game.run.state == game.run.State.CHOOSING and game.run.offer.size() == 3, "a run opens with an upgrade")
	choose()
	expect(not game.run.halted() and not game.screen.visible and game.run.build.pieces() == 1, "then the action starts at once")
	expect(hunt.preparation_left > 0.0, "with a countdown")
	game.player.health = 60
	game.player.protection = 0.0
	game.hurt(game.player, 20, "STRIDER")
	expect(game.player.health == 60, "in which nothing can hurt you")
	# A few machines to begin with, and never the whole wave at once.
	hunt.preparation_left = 0.0
	var most := 0
	var first := -1
	for i in 120 * 9:
		game.player.position = Vector3(0, 0.02, 24)
		hunt.idle = 0.0
		await step()
		if hunt.alive() > 0 and first < 0:
			first = i
		most = maxi(most, hunt.alive())
	expect(first >= 0 and first < 120 * 3, "the first machines are down within three seconds (%.1f)" % (first / 120.0))
	expect(most == Hunt.SPACE_WAVES[0][0][0].length(), "and only the first group (%d)" % most)
	expect(hunt.agents.is_empty() and game.run.boss == null, "no Agent yet")
	game.player.protection = 0.0
	game.hurt(game.player, 9999, "STRIDER")
	expect(game.run.state == game.run.State.LOST, "death ends the hunt")
	finished += 1

# A key comes up for each new move, and goes once the player has made it.
func check_lessons() -> void:
	var lessons := Practice.Lessons.new()
	var p := game.player
	await step(30)
	for i in 400:
		lessons.tick(DT, p, false, 0)
	expect(lessons.now[0] == "dash" and lessons.shown == 1.0, "dashing comes first")
	p.dash_started = true
	lessons.tick(DT, p, false, 0)
	p.dash_started = false
	expect(lessons.done > 0.0 and lessons.known == ["dash"], "and is learned by doing it")
	for i in 800:
		lessons.tick(DT, p, false, 0)
	expect(not lessons.now.is_empty() and lessons.now[0] != "dash", "then the next")
	finished += 1

# Groups come when the last is nearly gone, waves pay, and then the Agent lands.
func check_waves() -> void:
	for wave in range(1, 4):
		var groups: Array = Hunt.SPACE_WAVES[0][wave - 1]
		var total := 0
		for group: String in groups:
			total += group.length()
		expect(hunt.stage == wave and hunt.beat == Hunt.Beat.WAVE and hunt.wave_size == total, "wave %d has %d machines" % [wave, total])
		for i in groups.size():
			var guard := 0
			while hunt.alive() < groups[i].length() and guard < 900:
				guard += 1
				game.player.position = Vector3(0, 0.02, 24)
				hunt.idle = 0.0
				await step()
			expect(hunt.alive() == groups[i].length(), "wave %d group %d lands together (%d)" % [wave, i + 1, hunt.alive()])
			for enemy in hunt.live_enemies:
				# They may have run a little already.
				expect(enemy.position.distance_to(game.player.position) > 8.0, "nothing lands on top of the player")
			# One left over does not hold up the next group.
			var left := hunt.live_enemies.duplicate()
			for enemy: Enemy in left.slice(0 if i == groups.size() - 1 else 1):
				kill(enemy)
			await step(2)
			if i < groups.size() - 1:
				for enemy: Enemy in left.slice(0, 1):
					kill(enemy)
		expect(is_equal_approx(hunt.progress(), 1.0) and hunt.beat == Hunt.Beat.REST, "wave %d is over" % wave)
		await to_choice()
		expect(game.run.state == game.run.State.CHOOSING, "which pays an upgrade")
		choose()
		await step(int((Hunt.BREATH + 0.2) * 120))
	expect(hunt.agents.size() == 1 and hunt.beat == Hunt.Beat.AGENT, "then the Agent comes")
	var it := hunt.agents[0]
	expect(it.arriving > 0.0 and not it.damage(100) and it.hp == it.maximum, "out of the sky, where nothing can hit it")
	expect(game.run.boss == null, "unannounced")
	await land(it)
	await step(2)
	expect(game.run.boss == it and it.shell.visible, "until it lands")
	it.damage(100)
	expect(it.hp < it.maximum, "and can be fought")
	# An ignored group does not stop the next.
	await fresh()
	for i in int((Hunt.GROUP_PATIENCE + 4.0) * 120):
		hunt.idle = 0.0
		await step()
	expect(hunt.alive() > Hunt.SPACE_WAVES[0][0][0].length(), "hiding does not hold up a wave (%d)" % hunt.alive())
	finished += 1

# At half health an Agent calls for help, and only its guards matter until they fall.
func check_guards() -> void:
	var it := await bring("CONSTABLE")
	await land(it)
	it.damage(it.maximum / 2 + 1)
	await step(2)
	expect(it.warded and it.enraged, "half health brings a ward")
	var held := it.hp
	it.damage(500)
	expect(it.hp == held, "which nothing gets through")
	var amount: int = Hunt.GUARDS[0].length()
	var guard := 0
	while hunt.live_enemies.filter(func(each: Enemy) -> bool: return each.guarding).size() < amount and guard < 900:
		guard += 1
		await step()
	var guards := hunt.live_enemies.filter(func(each: Enemy) -> bool: return each.guarding)
	expect(guards.size() == amount, "and %d guards (%d)" % [amount, guards.size()])
	expect(hunt._links.filter(func(link: MeshInstance3D) -> bool: return link.visible).size() == amount, "tied to it by a line each")
	for i in guards.size():
		expect(it.warded, "it stays shut while one stands")
		kill(guards[i])
		await step(2)
	expect(not it.warded and it._stagger > 0.0, "then it is open, and stunned")
	it.damage(50)
	expect(it.hp < held, "and can be hurt again")
	# Guards nobody can find do not last for ever.
	it = await bring("WITNESS")
	await land(it)
	it.damage(it.maximum / 2 + 1)
	for i in int((Hunt.GUARD_PATIENCE + 1.0) * 120):
		hunt.idle = 0.0
		await step()
	expect(not it.warded, "a ward runs out in the end")
	finished += 1

# Small machines leave scrap that heals.
func check_scrap() -> void:
	var p := game.player
	hunt._groups.clear()
	var it := game._spawn_wave_enemy("SKITTERER", p.position + Vector3(0, 0, -8))
	hunt.live_enemies.append(it)
	await step(4)
	p.health = 40
	it.struck_by = 0
	kill(it)
	expect(p.health == 40, "a kill does not heal at once")
	await step(360, false)
	expect(p.health > 40 and p.health < 60, "its scrap flies in and does (%d)" % p.health)
	finished += 1

func check_cards() -> void:
	var screen := game.screen
	var home := root.size
	for window: Vector2i in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(3840, 2160)]:
		root.size = window
		var ids := Build.UPGRADES.keys()
		for start in range(0, ids.size(), 3):
			var offer: Array[String] = []
			offer.assign(ids.slice(start, start + 3))
			for level in Build.LEVELS:
				var build := Build.new()
				for id: String in ids:
					for i in mini(level, Build.top_level(id) - 1):
						build.add(id)
				screen.choose(offer, build)
				screen._age = 5.0
				for i in 3:
					await process_frame
				var view := Rect2(Vector2.ZERO, screen.size)
				for i in offer.size():
					var card := screen._cards[i]
					var tag := "%s %s level %d" % [window, offer[i], level + 1]
					expect(view.encloses(card.get_global_rect()), tag + " is on screen")
					var margin := card.get_child(0) as Control
					expect(margin.get_combined_minimum_size().y <= card.size.y + 1.0 and margin.size.x <= card.size.x + 1.0,
						tag + " fits its card (%s in %s)" % [margin.get_combined_minimum_size(), card.size])
				for group: Control in screen._owned.values():
					expect(view.encloses(group.get_global_rect()), "%s shows the build" % window)
	screen.choose(["backdraft", "sonic_boom", "rebound"] as Array[String], Build.new())
	screen._select(1)
	for i in 60:
		await process_frame
	expect(screen._cards[1].position.y < screen._cards[0].position.y, "the selected card stands out")
	var draw := RandomNumberGenerator.new()
	for window: Vector2i in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(3840, 2160)]:
		root.size = window
		for value in 12:
			draw.seed = value
			screen.choose_contract(Contract.draw(draw, Build.new().salvage_pool()))
			screen._age = 5.0
			for i in 3:
				await process_frame
			for card in screen._cards:
				expect(Rect2(Vector2.ZERO, screen.size).encloses(card.get_global_rect()), "%s contract is on screen" % window)
				var margin := card.get_child(0) as Control
				expect(margin.get_combined_minimum_size().y <= card.size.y + 1.0 and margin.size.x <= card.size.x + 1.0,
					"%s contract fits its card (%s in %s)" % [window, margin.get_combined_minimum_size(), card.size])
	screen.close()
	root.size = home
	finished += 1

func check_map() -> void:
	check_ground()
	var space := game.get_world_3d().direct_space_state
	await check_hud_and_barriers(space)

func check_ground() -> void:
	var space := game.get_world_3d().direct_space_state
	for i in 12:
		game.player.position = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12) * (24.0 + 12.0 * (i % 4))
		game.player.position.y = game.arena.ground_y_at(game.player.position) + 0.02
		var post := hunt.districts.post(game.player, false)
		var box := BoxShape3D.new()
		box.size = Vector3(4.5, 5.0, 4.5)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = box
		query.collision_mask = 1
		query.transform.origin = post + Vector3.UP * 3.8
		expect(post.distance_to(game.player.position) > 18.0, "and not on the player")
		expect(space.intersect_shape(query).is_empty(), "an Agent has room to land at %s" % post.round())
	for at: Vector3 in game.arena.ground_spawn_points:
		expect(Kit.ray(space, at + Vector3.UP * 9.0, at + Vector3.UP * 0.3, 1).is_empty(), "clear drop pad at %s" % at)
	expect(game.arena.ground_spawn_points.size() >= 36, "enough drop pads remain (%d)" % game.arena.ground_spawn_points.size())
	for cache in hunt.districts.caches:
		var under := Kit.ray(space, cache.position + Vector3.UP * 4.0, cache.position + Vector3.DOWN, 1)
		expect(not under.is_empty() and absf(under.position.y - cache.position.y) < 0.1, "a crate sits on its roof")

func check_hud_and_barriers(space: PhysicsDirectSpaceState3D) -> void:
	var drawn := [0]
	game.hud.draw.connect(func() -> void: drawn[0] += 1)
	await step(20)
	for i in 5:
		await process_frame
	expect(drawn[0] > 0 and game.hud.is_visible_in_tree(), "the hunt HUD draws")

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
	var shown := hunt.districts.caches.filter(func(cache: Cache) -> bool: return cache.visible)
	expect(shown.size() == 2, "one upgrade crate and one medical crate (%d)" % shown.size())
	var spots := {}
	for i in 24:
		hunt.districts.reset(i)
		for cache in hunt.districts.caches:
			if cache.visible and cache.kind == Cache.Kind.UPGRADE:
				spots[cache] = true
	expect(spots.size() == 3, "the upgrade crate moves between runs")
	hunt.districts.reset(hunt.run_seed)
	for cache in hunt.districts.caches:
		if not cache.visible:
			continue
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
	finished += 1

# A whole run, from the first wave to the Landlord.
func check_run() -> void:
	var run := game.run
	for space in range(1, 6):
		expect(run.space == space and hunt.space == space, "Space %d" % space)
		hunt.preparation_left = 0.0
		var pieces: int = run.build.pieces()
		if space < 5:
			for wave in 3:
				await finish_wave()
				await to_choice()
				expect(run.state == run.State.CHOOSING and run.offer.size() == 3, "wave %d of Space %d pays an upgrade" % [wave + 1, space])
				choose()
				await step(int((Hunt.BREATH + 0.3) * 120))
			expect(run.build.pieces() == pieces + 3, "all of them kept")
		var guard := 0
		while hunt.agents.is_empty() and guard < 600:
			guard += 1
			await step()
		expect(hunt.agents.size() == 1, "one Agent ends Space %d" % space)
		if hunt.agents.is_empty():
			break
		var it := hunt.agents[0]
		var solo := roundi(Catalog.hunt_hp(it.archetype) * Hunt.AGENT_HEALTH[space - 1])
		expect(it.maximum == solo, "%s has %d health" % [it.archetype, it.maximum])
		await land(it)
		kill(it)
		if space == 5:
			break
		await to_choice()
		if space == 1:
			expect(evolving(), "the first Agent evolves the gun %s" % [run.offer])
		else:
			expect(run.offer.all(func(id: String) -> bool: return Build.rarity(id) != "Common"), "later ones pay a rarer upgrade %s" % [run.offer])
		game.player.health = 10
		while run.space == space and run.state == run.State.CHOOSING:
			choose_one(1)
		await step(2)
		expect(game.player.health == game.player.max_health, "the next Space starts at full health")
		expect(hunt.agents.is_empty() and hunt.preparation_left > 0.0, "with a countdown and no Agent")
	await step(420)
	expect(run.state == run.State.WON and run.record.has("rank"), "the Landlord wins the run, with a rank")
	finished += 1

func evolving() -> bool:
	var run := game.run
	return run.state == run.State.CHOOSING and run.offer.size() == 2 \
		and run.offer.all(func(id: String) -> bool: return Build.FORMS.has(id) and run.build.fits(id))

func check_dev() -> void:
	var run := game.run
	expect(not run.assisted(), "a normal run counts")
	game.use_dev_tool("level", "whiplash", 1)
	game.use_dev_tool("level", "whiplash", 5)
	expect(run.build.level("whiplash") == 3 and run.assisted(), "an upgrade can be set to its top level")
	game.use_dev_tool("level", "rail_order", 1)
	game.use_dev_tool("level", "runaway_fire", 1)
	expect(run.build.evolution() == "runaway_fire" and not run.build.has("rail_order"), "evolutions replace each other")
	expect(game.weapon.form == game.weapon.Form.RUNAWAY, "and change the gun at once")
	game.use_dev_tool("empty")
	expect(run.build.upgrades.is_empty() and game.weapon.form == game.weapon.Form.NONE, "the build can be emptied")
	game.use_dev_tool("offer")
	await step(4)
	expect(run.state == run.State.CHOOSING, "an offer can be opened")
	choose()
	game.player.health = 5
	game.use_dev_tool("refill")
	expect(game.player.health == game.player.max_health, "health refills")
	game.open_settings()
	expect(game.menu._dev_list.visible, "the Dev page lists the build")
	await step(10)
	game.use_dev_tool("kill")
	expect(not game.menu.visible and not paused, "an action returns to the fight")
	await step(4)
	expect(hunt.stage == 2, "a wave falls")
	await to_choice()
	choose()
	game.use_dev_tool("clear")
	await to_choice()
	expect(run._between, "the Space clears")
	choose()
	await step(4)
	expect(run.space == 2 and hunt.stage == 1, "and the next one starts")
	# A crate here raises something already owned.
	for i in 20:
		for id in run.build.offer(run._rng, Build.Pool.OWNED):
			expect(run.build.has(id), "a later crate only offers owned upgrades")
	finished += 1

# Fight one Agent with a passive player and record what it does. Its attacks are
# its own, and past half health it uses the same ones harder.
func check_agent(id: String, angry: bool) -> void:
	# The HUD redraws every frame. The other parts cover it, and this one runs long.
	game.hud.set_process(false)
	var it := await bring(id)
	it.calls_guards = false
	await land(it)
	if angry:
		it.damage(it.maximum / 2 + 1)
		expect(it.enraged and not it.warded, id + " turns at half health")
	var seen := {}
	var marked := false
	var called := [0]
	if it.has_signal("called"):
		it.connect("called", func(_kind: String, amount: int) -> void: called[0] += amount)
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
		hunt._queue.clear()
		hunt._support = 9.0
		hunt.idle = 0.0
		game.player.health = game.player.max_health
		game.player.protection = 0.0
		game.step_local(Command.new(), DT)
		marked = marked or game.player.spotted > 6.0
		if game.player.health < game.player.max_health:
			hurt += 1
		await physics_frame
		if it.threat_label != "":
			seen[it.threat_label] = true
		for kind: String in ["shockwaves", "burns", "mortars", "fences"]:
			if kind in game.hazards and game.hazards.get(kind).any(func(h) -> bool: return h.active if "active" in h else false):
				seen[kind] = true
		if game.projectiles.bolts.any(func(b) -> bool: return b.ttl > 0):
			seen["bolts"] = true
		if "decoy_live" in it and it.decoy_live:
			seen["decoy"] = true
		roam = maxf(roam, it.position.distance_to(home))
	print("  ", id, " angry" if angry else " calm", ": ", ", ".join(seen.keys()), "; hits ", hurt, "; roamed %.0f m" % roam)
	expect(it.is_inside_tree() and it.position.y > -1.0 and absf(it.position.x) < 112 and absf(it.position.z) < 112, id + " stays in the arena")
	expect(roam > 5.0, id + " leaves its post")
	expect(hurt > 0, id + " can hurt a slow player")
	var own := {
		"CONSTABLE": ["STOMP", "VOLLEY", "shockwaves", "bolts"], "BAILIFF": ["shockwaves"], "RUNNER": ["VAULT", "bolts"],
		"WITNESS": ["bolts"], "INFORMANT": ["bolts"], "SURVEYOR": ["fences"],
		"TURNKEY": ["bolts", "mortars"], "MAGISTRATE": ["mortars"], "LOCKSMITH": ["mortars"],
	}
	for attack: String in own[id]:
		expect(seen.has(attack), "%s uses its %s" % [id, attack])
	if id == "BAILIFF":
		expect(it.chains > 0 and it.caught > 0, "the chain catches a slow player (%d of %d)" % [it.caught, it.chains])
	elif id == "SURVEYOR":
		expect(it.plots > 0, "plots go up")
	elif id == "LOCKSMITH":
		expect(it.dials > 0, "the lock turns")
	elif id == "INFORMANT":
		expect(marked, "the Informant spots you")
	finished += 1

# Nobody but the machines a check puts there.
func empty_space() -> void:
	hunt._groups.clear()
	hunt._queue.clear()
	hunt.beat = Hunt.Beat.DONE
	for slot in hunt._pending:
		hunt._hide_slot(slot)
	for each in hunt.live_enemies.duplicate():
		hunt.live_enemies.erase(each)
		game.remove_enemy(each)

func put(id: String, at: Vector3) -> Enemy:
	var it := game._spawn_wave_enemy(id, at)
	it.dormant = true
	hunt.live_enemies.append(it)
	return it

# A gold ring hangs in every Space, within reach, and does its work once.
func check_rings() -> void:
	var p := game.player
	for index in Practice.SPACES.size():
		if index > 0:
			await trespass(index)
		empty_space()
		var arena := game.arena
		var where: String = arena.title
		var pulls := hunt.districts.pulls
		expect(pulls.size() >= 3 and hunt.gold_rings().size() == pulls.size(), "%s hangs its rings" % where)
		var space := game.get_world_3d().direct_space_state
		for i in pulls.size():
			var at: Vector3 = pulls[i].global_position
			var seen := 0
			for turn in 12:
				var from := at.slide(Vector3.UP) + Vector3.FORWARD.rotated(Vector3.UP, TAU * turn / 12.0) * 18.0
				from.y = arena.ground_y_at(from) + 1.5
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, 1)).is_empty():
					seen += 1
			expect(seen >= 5 and arena.swing_points.has(at), "%s ring %d can be seen from the ground (%d of 12)" % [where, i, seen])
		var pull = pulls[0]
		var under: Vector3 = pull.global_position
		under.y = arena.ground_y_at(under) + 0.02
		p.position = under + Vector3(6, 0, 40)
		if index == 3:
			var wall = arena.walls.walls.filter(func(each) -> bool: return each.side != arena.walls.standing)[0]
			under = wall.at + Vector3.UP * 0.05
		var big := put("WARDEN", under)
		big.dormant = false
		await step(20)
		var hp := big.hp
		var shifts: int = arena.walls.shifts if "walls" in arena else 0
		hunt.catch_ring(pull.arch, game.fx)
		expect(not pull.charged and hunt.gold_rings().size() == pulls.size() - 1, "%s spends the ring" % where)
		var stunned := false
		var spotted := false
		for i in 420:
			if index != 3:
				big.position = Vector3(under.x, big.position.y, under.z)
			await step()
			stunned = stunned or big._stagger > 0.3
			if index == 1 and hunt.watch.turned > 0.0:
				spotted = spotted or p.spotted > 0.0
		expect(big.hp < hp and (stunned or big.hp <= 0), "%s hurts and stuns what is below (%d of %d)" % [where, big.hp, hp])
		if index == 1:
			expect(not spotted, "the light leaves the player alone meanwhile")
		if index == 3:
			expect(arena.walls.shifts > shifts, "the walls change at once")
		hunt.catch_ring(pull.arch, game.fx)
		expect(not pull.charged, "%s makes you wait for it" % where)
		await step(ceili(pull.rest / DT) + 2)
		expect(pull.charged, "%s hangs it again" % where)
		empty_space()
	# With the grapple itself.
	game.reset()
	await physics_frame
	hunt = game.wave_spawner
	choose()
	hunt.preparation_left = 0.0
	empty_space()
	var bell = hunt.districts.pulls[0]
	var out: Vector3 = bell.global_position.slide(Vector3.UP).normalized()
	p.position = bell.global_position.slide(Vector3.UP) - out * 22.0 + Vector3.UP * 0.02
	p.reset_physics_interpolation()
	p.hook.strike_ready = false
	for i in 60:
		var look: Vector3 = (bell.global_position - game.cam.global_position).normalized()
		game.cam.yaw = atan2(-look.x, -look.z)
		game.cam.pitch = asin(look.y)
		game.cam.place()
		var cmd := Command.new()
		cmd.hook = i > 3
		cmd.hook_pressed = i == 4
		game.step_local(cmd, DT)
		await physics_frame
	expect(not bell.charged and p.hook.active, "hooking a bell rings it, and it holds the swing")
	expect(p.hook.strike_ready, "and earns a grapple strike")
	finished += 1
