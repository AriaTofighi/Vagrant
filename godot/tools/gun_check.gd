extends SceneTree

# Headless checks for each gun as it flies: how evolutions change what comes out
# of the barrel, and what every upgrade for one gun adds. build_check.gd
# has the rules behind the evolutions. Name tests after -- to
# run only those. soak:Carbine soaks one gun.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Build = preload("res://run/build.gd")
const DT := 1.0 / 120.0
const FLIGHT := .2 # Long enough for a bullet to arrive.
const STAND := Vector3(0, .02, 20)
const TESTS := ["flight", "follow", "pierce", "carbine_mods", "double", "shotgun_mods",
	"volley", "bow", "bow_mods", "sinkhole", "blaster_mods", "cleanup", "soak"]

var game: Practice
var failures := 0
var finished := 0
var pinned: Dictionary[Enemy, Vector3] = {}
var stand := STAND
var hold := true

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
	# The HUD redraws every frame. Other checks cover it, and this one runs long.
	game.hud.set_process(false)
	await physics_frame
	var chosen := OS.get_cmdline_user_args()
	if chosen.is_empty():
		chosen = PackedStringArray(TESTS)
	for test in chosen:
		var pieces := test.split(":")
		if pieces.size() > 1:
			await call("test_" + pieces[0], pieces[1])
		else:
			await call("test_" + test)
		finished += 1
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	game.fx.audio.clear()
	var ok := failures == 0 and finished == chosen.size()
	print("GUN_CHECK ", "PASS" if ok else "FAIL", " (%d of %d tests finished)" % [finished, chosen.size()])
	quit(0 if ok else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func arm(kind: Weapon.Kind, upgrades: Array = [], tier := 0) -> void:
	clear()
	stand = STAND
	hold = true
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.starting_weapon = kind
	game.reset()
	await physics_frame
	game.wave_spawner.stop()
	game.wave_spawner.preparation_left = 0.0
	game.run._arrival.clear()
	game.run.dev_tiers([tier, 0, 0, 0])
	for id: String in upgrades:
		game.run.take(id)
	await step()

func clear() -> void:
	for enemy in game.enemies.duplicate():
		game.remove_enemy(enemy)
	pinned.clear()

func pin(id: String, at: Vector3, health := 100000) -> Enemy:
	var enemy := game._spawn_wave_enemy(id, at)
	enemy.maximum = health
	enemy.hp = health
	pinned[enemy] = at
	return enemy

func lost(enemy: Enemy) -> int:
	return enemy.maximum - enemy.hp

func step(cmd := Command.new(), look := Vector3.INF) -> void:
	if hold:
		game.player.position = stand
		game.player.velocity = Vector3.ZERO
	game.player.health = 100
	for enemy in pinned:
		if is_instance_valid(enemy) and enemy.hp > 0:
			enemy.position = pinned[enemy]
			enemy.velocity = Vector3.ZERO
			enemy._shove = Vector3.ZERO
	game.cam.recoil = 0.0
	if look != Vector3.INF:
		for i in 5:
			var way := game.cam.global_position.direction_to(look)
			game.cam.yaw = atan2(-way.x, -way.z)
			game.cam.pitch = asin(way.y)
			game.cam.place()
	game.step_local(cmd, DT)
	await physics_frame

func shoot(look: Vector3, seconds: float) -> void:
	for i in maxi(1, roundi(seconds / DT)):
		var cmd := Command.new()
		cmd.fire = true
		cmd.fire_pressed = i == 0
		await step(cmd, look)

func wait(seconds: float) -> void:
	for i in roundi(seconds / DT):
		await step()

func middle(enemy: Enemy) -> Vector3:
	return game.rounds.center(enemy)

# Settle a made-up direct hit, for effects that only care about the hit itself.
func hit(enemy: Enemy, raw: float, core := false) -> void:
	var shot := Weapon.Shot.new()
	shot.kind = game.weapon.kind
	shot.form = game.weapon.form
	shot.base = raw
	shot.scale = 1.0
	shot.heading = Vector3.FORWARD
	var impact := Weapon.Impact.new()
	impact.victim = enemy
	impact.hit = true
	impact.point = middle(enemy)
	impact.zone = Weapon.Zone.CORE if core else Weapon.Zone.BODY
	shot.impacts.append(impact)
	shot.add(impact, raw)
	game.run._budget = game.run.STRIKES_PER_TICK
	game.run.before_damage(shot)
	game.weapon.apply_damage(shot)
	game.reward_hits(shot)

# Bullets take time to arrive, stop at walls, and forgive a near miss.
func test_flight() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.CARBINE, Weapon.Kind.SHOTGUN]:
		var gun := Weapon.NAMES[kind]
		await arm(kind)
		var target := pin("STRIDER", STAND + Vector3(0, 0, -30))
		await step(Command.new(), middle(target))
		await shoot(middle(target), DT)
		expect(lost(target) == 0 and not game.rounds.bullets.bullets.is_empty(), gun + " rounds are still in the air")
		await wait(FLIGHT)
		expect(lost(target) > 0, "%s rounds arrive (%d)" % [gun, lost(target)])
		await wait(1.2)
		expect(game.rounds.bullets.bullets.is_empty(), gun + " rounds do not linger")
		var before := lost(target)
		await shoot(middle(target), DT)
		game.rounds.clear()
		await wait(FLIGHT)
		expect(lost(target) == before, gun + " rounds stop when the world is cleared")
	await arm(Weapon.Kind.CARBINE)
	var close := pin("STRIDER", STAND + Vector3(0, 0, -20))
	await step(Command.new(), middle(close))
	# Find the edge of the body, then aim just past it.
	var space := game.get_world_3d().direct_space_state
	var edge := 0.0
	while edge < 4.0:
		var from := game.cam.eye
		var goal := middle(close) + Vector3.RIGHT * edge
		if Practice.Kit.ray(space, from, from + from.direction_to(goal) * 30.0, 2 | 4).is_empty():
			break
		edge += .01
	await shoot(middle(close) + Vector3.RIGHT * (edge + .08), DT)
	await wait(FLIGHT)
	expect(lost(close) == 28, "a near miss counts as a body hit (%d)" % lost(close))
	close.hp = close.maximum
	await shoot(middle(close) + Vector3.RIGHT * (edge + .6), DT)
	await wait(FLIGHT)
	expect(lost(close) == 0, "a clear miss does not (%d)" % lost(close))

# Keeping the crosshair on something that crosses your view is enough to hit it.
func test_follow() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.CARBINE, Weapon.Kind.SHOTGUN, Weapon.Kind.BOW]:
		await arm(kind)
		var target := pin("STRIDER", STAND + Vector3(-8, 0, -25))
		await step(Command.new(), middle(target))
		var landed := [0]
		var count := func(shot: Weapon.Shot, _at: Vector3) -> void: landed[0] += int(not shot.hits.is_empty())
		game.rounds.landed.connect(count)
		var before := game.weapon.shots
		for i in 180:
			pinned[target] += Vector3(16.0 * DT, 0, 0)
			var cmd := Command.new()
			cmd.fire = i < 90 and not (kind == Weapon.Kind.BOW and game.weapon.fully_drawn())
			await step(cmd, middle(target))
		game.rounds.landed.disconnect(count)
		var fired := game.weapon.shots - before
		expect(fired > 0 and landed[0] == fired, "%s hits a crossing target (%d of %d)" % [Weapon.NAMES[kind], landed[0], fired])

# Penetration carries shots down a line, and cover still stops them.
func test_pierce() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.CARBINE, Weapon.Kind.SHOTGUN, Weapon.Kind.BOW]:
		await arm(kind, ["penetration"])
		var line: Array[Enemy] = []
		for i in 3:
			line.append(pin("STRIDER", STAND + Vector3(0, 0, -9 - i * 5)))
		await step(Command.new(), middle(line[0]))
		await shoot(middle(line[0]), DT)
		await wait(.6)
		print("  %s down a line: %s" % [Weapon.NAMES[kind], line.map(lost)])
		expect(lost(line[0]) > 0 and lost(line[1]) > 0 and (kind == Weapon.Kind.SHOTGUN or lost(line[2]) == 0), "%s goes through one enemy" % Weapon.NAMES[kind])
	await arm(Weapon.Kind.CARBINE, ["penetration", "penetration", "penetration"])
	var near := pin("STRIDER", STAND + Vector3(0, 0, -12))
	var wall := StaticBody3D.new()
	Practice.Kit.hull(wall, Vector3.ZERO, Vector3(12, 12, 1))
	wall.collision_layer = 1
	game.add_child(wall)
	wall.position = STAND + Vector3(0, 3, -18)
	var behind := pin("STRIDER", STAND + Vector3(0, 0, -25))
	await step(Command.new(), middle(near))
	await shoot(middle(near), DT)
	await wait(FLIGHT)
	expect(lost(near) > 0 and lost(behind) == 0, "a wall stops it")
	wall.queue_free()

func test_carbine_mods() -> void:
	await arm(Weapon.Kind.CARBINE)
	for core_bonus: float in [1.25, 1.45, 1.65]:
		game.run.take("dead_center")
		var aimed := game.weapon.load_shot(game.tune)
		game.run.shot_fired(aimed)
		expect(is_equal_approx(aimed.weak_multiplier, game.tune.weak_multiplier * core_bonus), "Dead Center increases core damage")
	await arm(Weapon.Kind.CARBINE, ["paid_in_full"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -12))
	game.weapon._magazines[0] = 10
	for i in 4:
		hit(target, 10, true)
	expect(game.weapon.ammo == 12, "every second core hit pays back (%d)" % game.weapon.ammo)
	hit(target, 10)
	expect(game.weapon.ammo == 12, "a body hit does not")
	game.run.take("paid_in_full")
	game.run.take("paid_in_full")
	target.hp = 5
	hit(target, 10, true)
	expect(game.weapon.ammo == 23, "a core kill reloads a third (%d)" % game.weapon.ammo)

func test_double() -> void:
	await arm(Weapon.Kind.SHOTGUN, [], 1)
	var target := pin("STRIDER", STAND + Vector3(0, 0, -8))
	await step(Command.new(), middle(target))
	await shoot(middle(target), DT)
	await wait(FLIGHT)
	expect(game.weapon.ammo == 6 and lost(target) > 250, "two shells at once (%d damage, %d left)" % [lost(target), game.weapon.ammo])
	clear()
	await wait(1.0)
	hold = false
	game.player.position = Vector3(0, 30, 20)
	game.player.velocity = Vector3.ZERO
	await step()
	var before := game.player.velocity
	await shoot(Vector3(0, 30, -20), DT)
	expect(game.player.velocity.z - before.z > 8.0, "the kick throws you back in the air (%.1f)" % (game.player.velocity.z - before.z))
	# The last shell alone still fires.
	hold = true
	await wait(1.0)
	game.weapon._magazines[1] = 1
	await shoot(Vector3(0, 5, -20), DT)
	expect(game.weapon.ammo == 0, "one shell left still fires")
	# Every third blast carries a slug.
	await arm(Weapon.Kind.SHOTGUN, [], 3)
	target = pin("STRIDER", STAND + Vector3(0, 0, -40))
	await step(Command.new(), middle(target))
	var dealt: Array[int] = []
	for i in 3:
		var had := lost(target)
		await shoot(middle(target), DT)
		await wait(1.2)
		dealt.append(lost(target) - had)
	print("  blasts at 40 m: ", dealt)
	expect(dealt[2] > dealt[1] + 120, "the third blast reaches far")
	# It is wide enough to catch what stands beside its path, and only once.
	await arm(Weapon.Kind.SHOTGUN, [], 3)
	target = pin("STRIDER", STAND + Vector3(0, 0, -30))
	var beside := pin("STRIDER", STAND + Vector3(2.5, 0, -20))
	var apart := pin("STRIDER", STAND + Vector3(-9, 0, -20))
	await step(Command.new(), middle(target))
	game.run._blasts_fired = 2
	await shoot(middle(target), DT)
	await wait(1.0)
	print("  slug past 30 m: aimed %d, beside %d, apart %d" % [lost(target), lost(beside), lost(apart)])
	expect(lost(beside) >= 200 and lost(beside) < 480, "the slug catches a neighbour once")
	expect(lost(apart) < 60, "and leaves the rest alone")

func test_shotgun_mods() -> void:
	await arm(Weapon.Kind.SHOTGUN)
	var nearby := pin("WEAVER", game.player.chest() + Vector3.FORWARD * 7.0)
	game.wave_spawner.preparation_left = 0.0
	for distance: float in [7.0, 10.5, 14.0]:
		nearby.position = game.player.chest() + Vector3.FORWARD * distance
		game.player.protection = 0.0
		var health := game.player.health
		game.hurt(game.player, 20)
		var expected := 16 if distance == 7.0 else (18 if distance == 10.5 else 20)
		expect(health - game.player.health == expected, "shotgun protection at %.1f m" % distance)

	await arm(Weapon.Kind.SHOTGUN, ["personal_space"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -5), 10)
	game.weapon._magazines[1] = 3
	hit(target, 50)
	expect(game.weapon.ammo == 4, "a close kill loads one shell (%d)" % game.weapon.ammo)
	target = pin("STRIDER", STAND + Vector3(0, 0, -25), 10)
	hit(target, 50)
	expect(game.weapon.ammo == 4, "a far one does not")

	await arm(Weapon.Kind.SHOTGUN, ["heating_bill"])
	target = pin("STRIDER", STAND + Vector3(0, 0, -8))
	hit(target, 10)
	await wait(4.0)
	var burned := lost(target) - 10
	expect(burned >= 14 * 5 and burned <= 14 * 6, "fire burns for three seconds (%d)" % burned)
	game.run.take("heating_bill")
	game.run.take("heating_bill")
	var other := pin("STRIDER", STAND + Vector3(4, 0, -8))
	await physics_frame
	hit(target, 10)
	target.hp = 1
	await wait(.6)
	expect(target.hp <= 0 and game.run._burning.has(other), "and spreads from a death at the top level")

# Holding past a full draw adds arrows, and letting go shares them out.
func test_volley() -> void:
	await arm(Weapon.Kind.BOW, [], 3)
	var line: Array[Enemy] = []
	for i in 5:
		line.append(pin("STRIDER", STAND + Vector3((i - 2) * 4.0, 0, -20)))
	await step(Command.new(), middle(line[2]))
	await shoot(middle(line[2]), 1.5)
	expect(game.weapon.nocked == 4 and game.weapon.shots == 0, "four more on the string (%d)" % game.weapon.nocked)
	await step(Command.new(), middle(line[2]))
	expect(game.weapon.shots == 1 and game.rounds.rounds.size() == 4, "they leave together (%d)" % game.rounds.rounds.size())
	await wait(1.0)
	print("  a volley across five: ", line.map(lost))
	expect(line.all(func(enemy: Enemy) -> bool: return lost(enemy) > 40), "and each finds its own enemy")
	expect(game.rounds.rounds.is_empty(), "none are left behind")
	# With one enemy, they all go there. With none, they still fly.
	await arm(Weapon.Kind.BOW, [], 3)
	var alone := pin("STRIDER", STAND + Vector3(0, 0, -20))
	await step(Command.new(), middle(alone))
	await shoot(middle(alone), 1.5)
	await wait(1.0)
	expect(lost(alone) > 300, "one enemy takes the lot (%d)" % lost(alone))
	# A sleeping Agent is only fair game in the sights.
	await arm(Weapon.Kind.BOW, [], 3)
	var agent := pin("ADMINISTRATOR", STAND + Vector3(0, 0, -20))
	agent.dormant = true
	await step(Command.new(), middle(agent))
	await shoot(middle(agent), 1.5)
	await wait(1.0)
	expect(lost(agent) > 300, "a sleeping Agent takes it too (%d)" % lost(agent))
	# The sight can be inside a machine. The arrow still has to go somewhere.
	var shot := Weapon.Shot.new()
	shot.kind = Weapon.Kind.BOW
	shot.draw = 1.0
	shot.heading = Vector3.FORWARD
	shot.sight = STAND + Vector3.UP * 30.0
	var start := Weapon.Impact.new()
	start.origin = shot.sight
	start.point = shot.sight
	shot.impacts.append(start)
	game.rounds.bullets.launch(shot, DT)
	expect(game.rounds.bullets.bullets.back().heading == Vector3.FORWARD, "an arrow from inside a machine keeps its heading")
	clear()
	await shoot(STAND + Vector3(0, 3, -30), 1.5)
	await wait(1.5)
	expect(game.rounds.rounds.is_empty() and game.weapon.shots == 2, "an empty room is fine")

# One full draw into a loose crowd, by tier.
func test_bow() -> void:
	var totals: Array[int] = []
	for tier in 3:
		await arm(Weapon.Kind.BOW, [], tier)
		var crowd: Array[Enemy] = []
		for i in 5:
			crowd.append(pin("STRIDER", STAND + Vector3((i - 2) * 4.0, 0, -20)))
		await step(Command.new(), middle(crowd[2]))
		for i in 3:
			await shoot(middle(crowd[2]), .62)
			await wait(.4)
		await wait(.8)
		totals.append(crowd.map(lost).reduce(func(sum: int, more: int) -> int: return sum + more, 0))
	print("  three arrows into a crowd, by tier: ", totals)
	expect(totals[1] > totals[0] * 1.7 and totals[2] > totals[1], "each tier reaches further into a crowd")

func test_bow_mods() -> void:
	await arm(Weapon.Kind.BOW, ["forwarding"])
	var first := pin("STRIDER", STAND + Vector3(0, 0, -15), 5)
	var second := pin("STRIDER", STAND + Vector3(9, 0, -18))
	await physics_frame
	hit(first, 20)
	expect(game.rounds.rounds.size() == 1, "a kill sends one arrow on")
	await wait(1.0)
	expect(lost(second) > 0, "and it lands")

	await arm(Weapon.Kind.BOW, ["late_fees"])
	first = pin("STRIDER", STAND + Vector3(0, 0, -15))
	for i in 8:
		hit(first, 100)
	var before := lost(first)
	hit(first, 100)
	expect(lost(first) - before == 128, "fees stop at 28%% (%d)" % (lost(first) - before))

func test_sinkhole() -> void:
	await arm(Weapon.Kind.BLASTER, [], 2)
	var prey := pin("SKITTERER", STAND + Vector3(6, 0, -20), 1000)
	pinned.erase(prey)
	var goal := STAND + Vector3(0, 0, -20)
	await step(Command.new(), goal)
	await shoot(goal, DT)
	var well := Vector3.INF
	var nearest := INF
	for i in 200:
		game.player.protection = 1.0
		await step()
		for item in game.rounds.rounds:
			if item.well >= 0.0:
				well = item.position
				nearest = minf(nearest, prey.position.distance_to(well))
				if nearest > 3.5:
					expect(lost(prey) == 0, "no damage before the burst")
	print("  sinkhole at ", well, " pulled a Skitterer to %.1f m, %d damage" % [nearest, lost(prey)])
	expect(well != Vector3.INF and nearest < 3.5, "the orb hangs and pulls")
	expect(lost(prey) > 90 and game.rounds.rounds.is_empty(), "then bursts")
	# An orb stays on an enemy that walks away from it.
	await arm(Weapon.Kind.BLASTER, [], 2)
	var walker := pin("ADMINISTRATOR", STAND + Vector3(0, 0, -16))
	walker.dormant = false
	await step(Command.new(), middle(walker))
	await shoot(middle(walker), DT)
	for i in 200:
		game.player.protection = 1.0
		if walker in pinned:
			pinned[walker] += Vector3(9.0 * DT, 0, 0)
		await step()
	expect(lost(walker) > 90, "an orb follows what it hit (%d)" % lost(walker))

func test_blaster_mods() -> void:
	await arm(Weapon.Kind.BLASTER, ["raise_the_roof"])
	hold = false
	game.player.position = STAND
	await wait(.2)
	var foot := game.player.position + Vector3(0, 0, -1.5)
	await shoot(foot, DT)
	var top := 0.0
	for i in 90:
		await step()
		top = maxf(top, game.player.position.y)
	print("  a burst at the feet lifts the player %.1f m" % top)
	expect(top > 3.0 and game.player.health == 100, "a burst launches you unhurt")

	await arm(Weapon.Kind.BLASTER, ["afterglow"])
	var target := pin("WARDEN", STAND + Vector3(0, 0, -18))
	await step(Command.new(), middle(target))
	await shoot(middle(target), DT)
	await wait(.6)
	var early := lost(target)
	await wait(1.2)
	expect(early > 0 and lost(target) >= early + 20, "plasma keeps burning (%d to %d)" % [early, lost(target)])
	await wait(2.0)
	expect(game.run._pools.is_empty(), "then fades")

# Every weapon with every evolution and every upgrade at the top, in a live hunt. Agents
# die mid-fight, so anything still tracking a removed machine shows up here.
func test_soak(part := "") -> void:
	game.hud.set_process(true)
	for id: String in Weapon.NAMES:
		if not part.is_empty() and id != part:
			continue
		clear()
		hold = false
		game.menu.select_mode(Pause.PracticeMode.ARENA)
		game.starting_weapon = Weapon.NAMES.find(id) as Weapon.Kind
		game.reset()
		await physics_frame
		var run := game.run
		var hunt := game.wave_spawner
		run.dev_tiers([3, 3, 3, 3])
		for other: String in Build.UPGRADES:
			if run.build.fits(other):
				for i in Build.top_level(other):
					run.take(other)
		hunt.preparation_left = 0.0
		# Everything else dies before a round can reach it.
		var tough := game._spawn_wave_enemy("STRIDER", game.player.position + Vector3(0, 0, -14))
		tough.maximum = 1000000
		tough.hp = tough.maximum
		for i in 120 * 9:
			var goal := Vector3.INF
			for enemy in game.enemies:
				if enemy.hp > 0 and enemy != tough and (goal == Vector3.INF or enemy.position.distance_to(game.player.position) < goal.distance_to(game.player.position)):
					goal = middle(enemy)
			if goal == Vector3.INF and tough.hp > 0:
				goal = middle(tough)
			var cmd := Command.new()
			cmd.fire = i % 90 < 70 and not (game.weapon.kind == Weapon.Kind.BOW and game.weapon.fully_drawn())
			cmd.fire_pressed = i % 90 == 0
			cmd.move = Vector2(sin(i * .01), -1).limit_length()
			cmd.jump = i % 70 == 0
			cmd.dash_pressed = i % 110 == 40
			cmd.exploit = i % 240 == 30
			await step(cmd, goal)
			if i in [500, 700, 900] and not hunt.agents.is_empty():
				var agent: Enemy = hunt.agents[0]
				agent.present_hit(false, agent.damage(agent.hp), game.fx)
			for turn in 40:
				if run.state != run.State.CHOOSING:
					break
				var pick := Command.new()
				pick.choice = 5 if run.evolving else 1
				game.step_local(pick, DT)
		print("  %s: %d kills, %d hits, Space %d, damage by source %s" % [id, run.kills, run.shots_hit, run.space, run.ledger])
		expect(run.kills >= 3 and run.shots_hit > 0, id + " holds up in a real fight")

func test_cleanup() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["wall_tax", "high_caliber"], 3)
	game.reset()
	await physics_frame
	expect(game.weapon.form == Weapon.Form.NONE and game.weapon.power == 1.0 and game.weapon.cost == 1, "a new run starts with a plain gun")
	await arm(Weapon.Kind.SHOTGUN, [], 1)
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	expect(game.weapon.form == Weapon.Form.NONE and game.weapon.cadence == 1.0, "Free Practice too")
