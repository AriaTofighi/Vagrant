extends SceneTree

# Headless checks for the hunt: the start, waves and how they land, guards,
# scrap, the choices between Spaces and how their cards fit, crates, standing
# still, and a whole run. Each Space and its Agent have checks of their own.
# Name parts after -- to run them alone.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Hunt = preload("res://combat/hunt.gd")
const Cache = preload("res://combat/cache.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Levels = preload("res://run/levels.gd")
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
	hunt.preparation_left = 0.0

func choose() -> void:
	while game.run.state == game.run.State.CHOOSING:
		var pick := Command.new()
		pick.choice = 1
		game.step_local(pick, DT)

# Take every upgrade and evolution that is owed, and stop at the contracts.
func settle_choices() -> void:
	var run := game.run
	for i in 60:
		if run.state != run.State.CHOOSING or not run.contracts.is_empty():
			break
		choose_one(1 + run.build.spent() if run.evolving else 1)
		await step(2)
	expect(run.points() == 0 and run.experience.pending() == 0 and run.build.pieces() == run.experience.level - 1, "one upgrade for every level, and no point left over")

# At least this rare, all of them.
func fine_offer(rarity: String) -> bool:
	return game.run.offer.size() == 3 and game.run.offer.all(func(id: String) -> bool: return Build.RARITIES.find(Build.rarity(id)) >= Build.RARITIES.find(rarity))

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
	var parts := OS.get_cmdline_user_args()
	# The map check watches the HUD draw. The other parts only need the run and its menus.
	game = Practice.new() if parts.is_empty() or parts.has("map") else BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	if parts.is_empty():
		parts = PackedStringArray(["start", "lessons", "waves", "stranded", "guards", "scrap", "cards", "map", "crates", "dev", "run", "contracts", "unlocks"])
	for part in parts:
		await fresh()
		match part:
			"start": await check_start()
			"cards": await check_cards()
			"map": await check_map()
			"crates": await check_crates()
			"dev": await check_dev()
			"lessons": await check_lessons()
			"waves": await check_waves()
			"stranded": await check_stranded()
			"guards": await check_guards()
			"scrap": await check_scrap()
			"run": await check_run()
			"contracts": await check_contracts()
			"unlocks": await check_unlocks()
			var unknown: expect(false, "no part is called " + unknown)
	# A script error abandons its part without failing it.
	expect(finished == parts.size(), "every part ran to the end")
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	print("HUNT_CHECK ", "FAIL" if failures else "PASS", " ", " ".join(parts))
	game.fx.audio.clear()
	quit(1 if failures else 0)

# Clear the first Space and stop at the contracts.
func to_contracts() -> void:
	await fresh()
	await bring("ADMINISTRATOR")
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
	var route := Levels.route()
	for value in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = value
		for space in range(2, route.size() + 1):
			var pair := Contract.draw(rng, space)
			for each in pair:
				expect(each.place == route[space - 1] and each.agent == Contract.agent_of(space), "both contracts lead to Space %d and its Agent" % space)
			expect(pair[1].hard and not pair[0].hard and pair[0].focus != "" and pair[1].focus == "", "one is hard, one leans towards a family")
	for choice in [1, 2]:
		await to_contracts()
		expect(run.contracts.size() == 2 and game.screen._cards.size() == 2, "a clear Space ends in two contracts")
		var picked: Contract = run.contracts[choice - 1]
		choose_one(3)
		expect(run.contracts.size() == 2, "there is no third")
		choose_one(choice)
		expect(run.space == 2 and not run.halted() and game.arena.title == route[1], "signing one enters the Space")
		expect(hunt.agent_id == picked.agent and hunt.agents.is_empty(), "its Agent comes later")
		expect(hunt.hard == picked.hard and hunt.extra_crowd == (Contract.HARD_CROWD if picked.hard else 0), "a hard contract brings a bigger crowd")
		hunt.preparation_left = 0.0
		await settle_choices()
		kill(await bring(picked.agent))
		await to_choice()
		expect(fine_offer("Rare"), "an Agent pays a rarer upgrade %s" % [run.offer])
		choose_one(1)
		await step(2)
		expect(not picked.hard or fine_offer("Epic"), "and a hard contract an Epic one %s" % [run.offer])
		await settle_choices()
		expect(run.contracts.size() == 2 and run.contracts[0].place == route[2], "then the way into the last Space")
		choose_one(choice)
		expect(run.space == 3 and hunt.hard == picked.hard, "which can be the hard one as well")
		expect(run.experience.favours.has("Epic") == picked.hard and not run.experience.favours.is_empty(), "and pays at the door, as nothing follows its Agent %s" % [run.experience.favours])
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
		for i in 20:
			for id in run.build.offer(run._rng):
				expect(not Unlocks.SEEDED.has(id), id + " stays locked")
	# A seed repeats itself.
	game.run_pool = Unlocks.USUAL
	var offers := {}
	for value in 12:
		var twice := []
		for i in 2:
			game.run_seed = value
			await fresh()
			twice.append(str(run.build.offer(run._rng)))
		expect(twice[0] == twice[1], "a seed brings back the same run")
		offers[twice[0]] = true
	expect(offers.size() > 8, "different seeds bring different offers (%d)" % offers.size())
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
	kill(await bring("ADMINISTRATOR"))
	await step(2)
	expect(unlocks.open.is_empty(), "a typed seed earns nothing")
	game.chosen_code = ""
	await fresh()
	kill(await bring("ADMINISTRATOR"))
	await step(2)
	expect(unlocks.has("locator") and run.earned.has("locator"), "an Agent earns the Bow")
	expect(unlocks.has("blaster") and unlocks.has("thick_coat"), "a clear Space earns the Blaster, and a clean one the coat")
	expect(not unlocks.has("aftershock"), "and nothing else %s" % [unlocks.open])
	await fresh()
	for i in 8:
		run.near_miss()
	expect(unlocks.has("sonic_boom"), "eight close dodges")
	var it := await bring("ADMINISTRATOR")
	it.position = game.player.position + Vector3.RIGHT * 6
	var hit := Practice.Weapon.Impact.new()
	hit.victim = it
	hit.zone = Practice.Weapon.Zone.CORE
	var shot := Practice.Weapon.Shot.new()
	shot.add(hit, 1.0)
	for i in 12:
		run.after_shot(shot)
	expect(unlocks.has("static_charge"), "twelve core hits")
	for i in 5:
		run._count_kill(it)
	expect(unlocks.has("wall_tax"), "five kills at close range")
	expect(unlocks.has("aftershock"), "quick kills")
	var again := Unlocks.new()
	again.path = PATH
	again.load_data([] as Array[String])
	expect(again.open == unlocks.open, "unlocks are saved")
	DirAccess.remove_absolute(PATH)
	again.load_data([PATH.replace("unlocks-check", "check-earlier")] as Array[String])
	expect(again.open.is_empty(), "no earlier save, no head start")
	DirAccess.remove_absolute(PATH)
	again.load_data(["res://project.godot"] as Array[String])
	expect(again.has_gun("Blaster") and again.has_gun("Bow"), "earlier players keep every gun")
	DirAccess.remove_absolute(PATH)
	finished += 1

func check_start() -> void:
	game.reset()
	await physics_frame
	hunt = game.wave_spawner as Hunt
	expect(not game.run.halted() and not game.screen.visible and game.run.build.pieces() == 0, "the action starts at once")
	expect(hunt.preparation_left > 0.0, "with a countdown")
	game.player.health = 60
	game.player.protection = 0.0
	game.hurt(game.player, 20, "STRIDER")
	expect(game.player.health == 60, "in which nothing can hurt you")
	# All five opening beacons give the same warning. A second group overlaps later.
	hunt.preparation_left = 0.0
	var most := 0
	var first := -1
	for i in 120 * 4:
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

# Groups overlap, waves pay, and then the Agent lands.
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
			var left := hunt.live_enemies.duplicate()
			if i < groups.size() - 1:
				var threshold := floori(groups[i].length() * Hunt.REINFORCE_AT)
				var waiting := hunt._groups.size()
				for enemy: Enemy in left.slice(threshold + 1):
					kill(enemy)
				await step(2)
				expect(hunt._groups.size() == waiting, "hold above the reinforcement threshold")
				kill(left[threshold])
				await step(2)
				expect(hunt._groups.size() == waiting - 1, "reinforce at the threshold")
				left = left.slice(0, threshold)
			for enemy: Enemy in left:
				kill(enemy)
			await step(2)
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

# A ground machine that cannot reach anyone's level is dropped in again on it.
func check_stranded() -> void:
	hunt._groups.clear()
	hunt._queue.clear()
	var high := hunt.ground_points.filter(func(at: Vector3) -> bool: return at.y > 5.0)
	expect(not high.is_empty(), "there are places to land above the floor")
	var gone := game._spawn_wave_enemy("SKITTERER", Vector3(0, 0.1, 0))
	var it := game._spawn_wave_enemy("WARDEN", Vector3(4, 0.1, 0))
	hunt.live_enemies.append_array([gone, it] as Array[Enemy])
	it.hp = 77
	var perch: Vector3 = high[0]
	for i in 120 * 14:
		game.player.position = perch + Vector3.UP * 0.02
		game.player.velocity = Vector3.ZERO
		if i == 240:
			kill(gone)
		hunt.idle = 0.0
		await step()
		if it.position.y > perch.y - 3.5:
			break
	expect(it.position.y > perch.y - 3.5 and it.hp == 77, "a stranded machine lands again, as hurt as it was (%.1f, %d)" % [it.position.y, it.hp])
	finished += 1

# At half health an Agent calls for help, and only its guards matter until they fall.
func check_guards() -> void:
	var it := await bring("ADMINISTRATOR")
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
	it = await bring("SAVANT")
	await land(it)
	it.damage(it.maximum / 2 + 1)
	for i in int((Hunt.GUARD_PATIENCE + 1.0) * 120):
		hunt.idle = 0.0
		await step()
	expect(not it.warded and it._stagger > 0.0, "a ward runs out in the end, and stuns it as well")
	finished += 1

# Small machines leave scrap that heals.
func check_scrap() -> void:
	var p := game.player
	hunt._groups.clear()
	# Keep the wave open so its end-of-wave heal cannot affect either result.
	var guard := game._spawn_wave_enemy("SKITTERER", p.position + Vector3(0, 0, -20))
	guard.dormant = true
	hunt.live_enemies.append(guard)
	var it := game._spawn_wave_enemy("SKITTERER", p.position + Vector3(0, 0, -8))
	hunt.live_enemies.append(it)
	await step(4)
	p.health = 40
	it.struck_by = 0
	kill(it)
	expect(p.health == 40, "a kill does not heal at once")
	await step(360, false)
	expect(p.health == 41, "ordinary Skitterer scrap restores one point (%d)" % p.health)
	hunt.idle = 0.0
	p.health = 30
	var close := game._spawn_wave_enemy("SKITTERER", p.position + Vector3(0, 0, -5))
	hunt.live_enemies.append(close)
	kill(close)
	await step(360, false)
	expect(p.health == 33, "a close kill at low health earns two extra scrap (%d)" % p.health)
	finished += 1

func check_cards() -> void:
	var screen := game.screen
	var home := root.size
	# The screen only reads these five builds. Reuse them for every offer and size.
	var ids := Build.UPGRADES.keys()
	var builds: Array[Build] = []
	for level in 5:
		var build := Build.new()
		for id: String in ids:
			build.set_level(id, mini(level, Build.top_level(id) - 1))
		builds.append(build)
	for window: Vector2i in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(3840, 2160)]:
		root.size = window
		for start in range(0, ids.size(), 3):
			var offer: Array[String] = []
			offer.assign(ids.slice(start, start + 3))
			for level in builds.size():
				screen.choose(offer, builds[level])
				screen._age = 5.0
				for i in 3:
					await process_frame
				var view := Rect2(Vector2.ZERO, screen.size)
				for i in offer.size():
					var card := screen._cards[i]
					var tag := "%s %s level %d" % [window, offer[i], level + 1]
					expect(view.encloses(card.get_global_rect()), tag + " is on screen")
					var margin := card.get_child(1) as MarginContainer
					expect(margin.get_combined_minimum_size().y <= card.size.y + 1.0 and margin.size.x <= card.size.x + 1.0,
						tag + " fits its card (%s in %s)" % [margin.get_combined_minimum_size(), card.size])
				for group: Control in screen._owned.values():
					expect(view.encloses(group.get_global_rect()), "%s shows the build" % window)
		for gun in Build.Weapon.Kind.size():
			var build := Build.new()
			build.gun = gun
			screen.evolve(build, 1)
			screen._age = 5.0
			for i in 3:
				await process_frame
			for card in screen._cards:
				var margin := card.get_child(1) as MarginContainer
				var need := margin.get_combined_minimum_size()
				expect(Rect2(Vector2.ZERO, screen.size).encloses(card.get_global_rect()), "%s evolution card is on screen" % window)
				expect(need.y <= card.size.y + 1.0 and need.x <= card.size.x + 1.0, "%s gun %d evolution fits its card (%s in %s)" % [window, gun, need, card.size])
	screen.choose(["hard_landing", "sonic_boom", "wall_runner"] as Array[String], Build.new())
	screen._select(1)
	# Allow half a second regardless of how often the runner draws.
	for i in 60:
		await physics_frame
	expect(screen._cards[1].position.y < screen._cards[0].position.y, "the selected card stands out")
	var clicked: Array[int] = []
	var note := func(index: int) -> void: clicked.append(index)
	var real := screen.picked.get_connections()
	for link in real:
		screen.picked.disconnect(link.callable)
	screen.picked.connect(note)
	for i in 3:
		var at := screen._cards[i].get_global_rect().get_center()
		var move := InputEventMouseMotion.new()
		move.position = at
		root.push_input(move)
		await process_frame
		expect(screen._selected == i, "the mouse selects card %d" % (i + 1))
		for down in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = at
			click.pressed = down
			root.push_input(click)
		await process_frame
	expect(clicked == ([0, 1, 2] as Array[int]), "a click takes the card under the mouse (%s)" % [clicked])
	screen.picked.disconnect(note)
	for link in real:
		screen.picked.connect(link.callable)
	# The Tab menu names each family and keeps a whole run's build on the screen.
	for window: Vector2i in [Vector2i(960, 600), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		root.size = window
		for count: int in [1, 5, 12, 13, 20, 29]:
			for tiers: Array in [[0, 0, 0, 0], [1, 1, 1, 1]]:
				game.run.build.levels.clear()
				game.run.build.upgrades.clear()
				for i in count:
					game.run.build.add(ids[i * 7 % ids.size()])
				game.run.build.set_tiers(tiers)
				game.sheet.present(game.run)
				for i in 3:
					await process_frame
				var page := game.sheet._spots[0].get_parent() as Control
				while not page.get_parent() is CenterContainer:
					page = page.get_parent()
				expect(Rect2(Vector2.ZERO, game.sheet.size).encloses(page.get_global_rect()), "%s shows %d upgrades and tiers %s (%s)" % [window, count, tiers, page.get_global_rect()])
				if count != 29 or tiers[0] == 0:
					continue
				game.run.build.set_tiers([3, 3, 3, 3])
				game.sheet.present(game.run)
				await process_frame
				for spot in game.sheet._spots:
					game.sheet._point(spot)
					for i in 2:
						await process_frame
					expect(Rect2(Vector2.ZERO, game.sheet.size).encloses(game.sheet._card.get_global_rect()), "%s shows the details of %s (%s)" % [window, spot.key, game.sheet._card.get_global_rect()])
					expect(not game.sheet._card.get_global_rect().intersects(spot.get_global_rect()), "%s keeps %s uncovered" % [window, spot.key])
	screen.hide()
	var over := InputEventMouseMotion.new()
	over.position = game.sheet._spots[8].get_global_rect().get_center()
	root.push_input(over)
	await process_frame
	expect(game.sheet._pointed == game.sheet._spots[8].key, "the mouse shows the details of what it is on")
	game.sheet.move(Vector2.RIGHT)
	expect(game.sheet._pointed == game.sheet._spots[9].key, "and the D-pad moves on to the next")
	screen.show()
	game.sheet.hide()
	game.run.build.levels.clear()
	game.run.build.upgrades.clear()
	game.run.build.set_tiers([0, 0, 0, 0])
	game.run.build.stats.rebuild({})
	var draw := RandomNumberGenerator.new()
	for window: Vector2i in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(3840, 2160)]:
		root.size = window
		for value in 12:
			draw.seed = value
			screen.choose_contract(Contract.draw(draw, 2 + value % 2))
			screen._age = 5.0
			for i in 3:
				await process_frame
			for card in screen._cards:
				expect(Rect2(Vector2.ZERO, screen.size).encloses(card.get_global_rect()), "%s contract is on screen" % window)
				var margin := card.get_child(1) as MarginContainer
				expect(margin.get_combined_minimum_size().y <= card.size.y + 1.0 and margin.size.x <= card.size.x + 1.0,
					"%s contract fits its card (%s in %s)" % [window, margin.get_combined_minimum_size(), card.size])
	screen.close()
	root.size = home
	finished += 1

func check_map() -> void:
	check_ground()
	await check_hud()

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

func check_hud() -> void:
	var drawn := [0]
	game.hud.draw.connect(func() -> void: drawn[0] += 1)
	await step(20)
	for i in 5:
		await process_frame
	expect(drawn[0] > 0 and game.hud.is_visible_in_tree(), "the hunt HUD draws")

	# Standing still brings company, moving on ends it.
	var caught := [0]
	hunt.caught.connect(func() -> void: caught[0] += 1)
	game.player.position = Vector3(0, 0.02, 24)
	await step(int((Hunt.IDLE_TIME + 0.5) * 120))
	expect(caught[0] == 1 and hunt.exposed, "inactivity is detected")
	await step(int(Hunt.IDLE_REPEAT * 120))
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
		expect(not game.run.halted() and game.run.build.pieces() == owned, "an upgrade crate does not stop the fight")
		expect(game.run.experience.favours == ["Rare"], "and improves the next choice")
	finished += 1

# A whole run, from the first wave to the last Agent.
func check_run() -> void:
	var run := game.run
	for space in range(1, run.last_space + 1):
		expect(run.space == space and hunt.space == space, "Space %d" % space)
		hunt.preparation_left = 0.0
		for wave in 3:
			var level: int = run.experience.level
			await finish_wave()
			await to_choice()
			expect(run.state == run.State.CHOOSING and run.offer.size() == 3 and run.experience.level > level, "wave %d of Space %d is worth a level" % [wave + 1, space])
			await settle_choices()
			await step(int((Hunt.BREATH + 0.3) * 120))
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
		if space == run.last_space:
			expect(run.build.spent() == 4, "every evolution comes before the last Agent")
			break
		await to_choice()
		expect(fine_offer("Rare"), "an Agent pays a rarer upgrade %s" % [run.offer])
		game.player.health = 10
		await settle_choices()
		expect(run.experience.level == Levels.target(space), "Space %d ends at level %d (%d)" % [space, Levels.target(space), run.experience.level])
		if run.state == run.State.CHOOSING:
			choose_one(1)
		await step(2)
		expect(game.player.health == game.player.max_health, "the next Space starts at full health")
		expect(hunt.agents.is_empty() and hunt.preparation_left > 0.0, "with a countdown and no Agent")
	await step(420)
	expect(run.build.spent() == 4, "four evolutions in a run")
	expect(run.state == run.State.WON and run.record.has("rank"), "beating the last Agent wins the run, with a rank")
	var expected := run.Progression.score_run(run.elapsed, run.damage_taken)
	expect(run.record == expected, "automated clears show the full two-part score without saving")
	# The build pages, with one family as full as it gets.
	for id: String in Build.UPGRADES:
		if run.build.family(id) == "Weapon":
			run.build.add(id)
	game.screen.results(run)
	for window in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(3840, 2160)]:
		root.size = window
		for page in range(1, game.screen._build_pages + 1):
			game.screen._result_page = page
			game.screen._rebuild.call()
			for i in 3:
				await process_frame
			for node in game.screen.find_children("*", "Control", true, false):
				if node is Label or node is Button:
					expect(game.screen.get_global_rect().encloses(node.get_global_rect()), "%s build page %d fits: %s" % [window, page, node.text])
	game.screen.results(run)
	for window in [Vector2i(900, 580), Vector2i(1280, 720), Vector2i(3840, 2160)]:
		root.size = window
		for i in 3:
			await process_frame
		var labels := PackedStringArray()
		for node in game.screen.find_children("*", "Control", true, false):
			if node is Label or node is Button:
				labels.append(node.text)
				expect(game.screen.get_global_rect().encloses(node.get_global_rect()), "%s result fits: %s" % [window, node.text])
		expect("RUN COMPLETE" in labels and "Damage taken" in labels and "Completion time" in labels,
			"%s shows both grading factors" % window)
		var hints := game.screen._score_hints
		expect(hints.size() == 2 and not hints[0].visible and not hints[1].visible, "%s keeps targets hidden by default" % window)
		for index in 2:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_LEFT if index == 0 else KEY_RIGHT
			key.pressed = true
			game.screen.key(key)
			await process_frame
			expect(hints[index].visible and not hints[1 - index].visible, "only selected target appears")
		game.screen._show_target(-1)
		expect("Overall" in labels and expected.rank in labels and expected.damage_rank in labels and expected.time_rank in labels,
			"%s shows overall and category grades" % window)
		expect(game.screen._score_hint("A", false) == "S requires 100 or less", "damage target is fixed")
		expect(game.screen._score_hint("B", true) == "A requires 20:00 or faster", "time target is fixed")
		expect(game.screen._score_hint("S", true) == "Top grade", "S has no higher target")
	finished += 1

func check_dev() -> void:
	var run := game.run
	expect(not run.assisted(), "a normal run counts")
	game.use_dev_tool("level", "slipstream", 1)
	game.use_dev_tool("level", "slipstream", 5)
	expect(run.build.level("slipstream") == 3 and run.assisted(), "an upgrade can be set to its top level")
	game.use_dev_tool("tiers", "3/1/0/0")
	expect(run.build.tier("Weapon") == 3 and run.build.tier("Exploit") == 1, "and evolutions to a preset")
	game.use_dev_tool("empty")
	expect(run.build.levels.is_empty() and run.build.spent() == 0, "the build can be emptied")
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
	finished += 1
