extends SceneTree

# Headless checks for each gun's own upgrades: what a run offers, what every
# evolution does to the gun, and what every mod adds. Name tests after -- to
# run only those. soak:Carbine soaks one gun.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Build = preload("res://run/build.gd")
const DT := 1.0 / 120.0
const STAND := Vector3(0, .02, 20)
const TESTS := ["offers", "rail", "runaway", "carbine_mods", "slug", "double", "shotgun_mods",
	"swarm", "party_line", "locator_mods", "sinkhole", "break_clause", "blaster_mods", "cleanup", "soak"]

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

func arm(kind: Weapon.Kind, upgrades: Array = []) -> void:
	clear()
	stand = STAND
	hold = true
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.starting_weapon = kind
	game.reset()
	await physics_frame
	game.run.state = game.run.State.FIGHTING
	game.wave_spawner.stop()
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
	game.run.momentum.value = 0.0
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
	game.weapon.apply_damage(shot)
	game.reward_hits(shot)

func test_offers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for kind: Weapon.Kind in Weapon.Kind.values():
		var build := Build.new()
		build.gun = kind
		var pair := build.offer(rng, Build.Pool.GUN)
		expect(pair.size() == 2 and pair.all(func(id: String) -> bool: return Build.FORMS.has(id) and Build.family(id) == Weapon.NAMES[kind]),
			"%s chooses between its two evolutions %s" % [Weapon.NAMES[kind], pair])
		build.add(pair[0])
		var seen := {}
		for i in 400:
			for pool: Build.Pool in Build.Pool.values():
				for id in build.offer(rng, pool):
					seen[id] = true
					expect(build.fits(id) and not Build.FORMS.has(id), "%s is never offered %s" % [Weapon.NAMES[kind], id])
		var own := seen.keys().filter(func(id: String) -> bool: return Build.is_for_gun(id))
		expect(own.size() == 3, "%s sees its three mods %s" % [Weapon.NAMES[kind], own])

func test_rail() -> void:
	await arm(Weapon.Kind.CARBINE, ["rail_order"])
	var line: Array[Enemy] = []
	for i in 3:
		line.append(pin("STRIDER", STAND + Vector3(0, 0, -22 - i * 4)))
	await step(Command.new(), middle(line[0]))
	await shoot(middle(line[0]), DT)
	print("  rail damage down a line: ", line.map(lost))
	expect(line.all(func(enemy: Enemy) -> bool: return lost(enemy) > 0), "a rail shot pierces all three")
	expect(game.weapon.ammo == 27, "and costs three rounds (%d left)" % game.weapon.ammo)
	var shots := game.weapon.shots
	await shoot(middle(line[0]), 2.0)
	expect(game.weapon.shots - shots in [4, 5], "at a slow rate (%d in 2 s)" % (game.weapon.shots - shots))
	# Cover still stops it.
	await arm(Weapon.Kind.CARBINE, ["rail_order"])
	var near := pin("STRIDER", STAND + Vector3(0, 0, -12))
	var wall := StaticBody3D.new()
	Practice.Kit.hull(wall, Vector3.ZERO, Vector3(12, 12, 1))
	wall.collision_layer = 1
	game.add_child(wall)
	wall.position = STAND + Vector3(0, 3, -18)
	var behind := pin("STRIDER", STAND + Vector3(0, 0, -25))
	await step(Command.new(), middle(near))
	await shoot(middle(near), DT)
	expect(lost(near) > 0 and lost(behind) == 0, "a wall stops it")
	wall.queue_free()

func test_runaway() -> void:
	await arm(Weapon.Kind.CARBINE, ["runaway_fire"])
	game.menu.unlimited = true
	game.weapon.unlimited = true
	await shoot(STAND + Vector3(0, 6, -40), 1.0)
	expect(game.run.heat == 0.0, "standing still builds nothing")
	hold = false
	game.player.position = Vector3(0, 40, 60)
	for i in 260:
		game.player.velocity = Vector3(0, 0, -25)
		game.player.position = Vector3(0, 40, 60 - fmod(i * .2, 60.0))
		var cmd := Command.new()
		cmd.fire = true
		await step(cmd)
	expect(is_equal_approx(game.run.heat, game.run.HEAT_MOST) and game.weapon.haste > 1.6, "firing on the move speeds it up (%.2f)" % game.run.heat)
	hold = true
	await wait(2.2)
	expect(game.run.heat == 0.0, "it cools down")
	game.menu.unlimited = false
	game.weapon.unlimited = false

func test_carbine_mods() -> void:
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

	await arm(Weapon.Kind.CARBINE, ["marked"])
	target = pin("STRIDER", STAND + Vector3(0, 0, -12))
	for i in 7:
		hit(target, 10)
	await wait(.2)
	expect(lost(target) == 70, "seven hits only mark it (%d)" % lost(target))
	hit(target, 10)
	await wait(.2)
	expect(lost(target) > 130, "the eighth sets it off (%d)" % lost(target))

	await arm(Weapon.Kind.CARBINE, ["return_address"])
	target = pin("WEAVER", STAND + Vector3(5, 4, -8))
	await step(Command.new(), STAND + Vector3(0, -.1, -10))
	await shoot(STAND + Vector3(0, -.1, -10), DT)
	expect(lost(target) == 14, "a miss bounces for half damage (%d)" % lost(target))

func test_slug() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["final_demand"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -40))
	await step(Command.new(), middle(target))
	await shoot(middle(target), DT)
	expect(lost(target) >= Weapon.SLUG_DAMAGE * .5 and game.weapon.sight_spread == 0.0, "a slug hits hard at 40 m (%d)" % lost(target))
	expect(game.weapon.ammo == 7, "for one shell")

func test_double() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["both_barrels"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -8))
	await step(Command.new(), middle(target))
	await shoot(middle(target), DT)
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

func test_shotgun_mods() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["personal_space"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -5), 10)
	game.weapon._magazines[1] = 3
	hit(target, 50)
	expect(game.weapon.ammo == 5, "a close kill loads two shells (%d)" % game.weapon.ammo)
	target = pin("STRIDER", STAND + Vector3(0, 0, -25), 10)
	hit(target, 50)
	expect(game.weapon.ammo == 5, "a far one does not")

	await arm(Weapon.Kind.SHOTGUN, ["heating_bill"])
	target = pin("STRIDER", STAND + Vector3(0, 0, -8))
	hit(target, 10)
	await wait(4.0)
	var burned := lost(target) - 10
	expect(burned >= 18 * 5 and burned <= 18 * 6, "fire burns for three seconds (%d)" % burned)
	game.run.take("heating_bill")
	game.run.take("heating_bill")
	var other := pin("STRIDER", STAND + Vector3(4, 0, -8))
	await physics_frame
	hit(target, 10)
	target.hp = 1
	await wait(.6)
	expect(target.hp <= 0 and game.run._burning.has(other), "and spreads from a death at the top level")

	await arm(Weapon.Kind.SHOTGUN, ["air_rights"])
	hold = false
	await wait(.2)
	expect(game.weapon.reach == 1.0, "Air Rights waits for a jump")
	hold = true
	stand = Vector3(0, 20, 20)
	await wait(.1)
	expect(game.weapon.reach == 1.5 and game.weapon.choke < .7, "then tightens the pattern")

func test_swarm() -> void:
	await arm(Weapon.Kind.LOCATOR, ["swarm"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -20))
	await step(Command.new(), middle(target))
	await shoot(middle(target), .6)
	var waiting := game.rounds.rounds.size()
	expect(waiting in [7, 8] and lost(target) == 0, "darts gather while the trigger is held (%d)" % waiting)
	for item in game.rounds.rounds:
		expect(item.position.distance_to(game.player.chest()) < 1.6, "around the shooter")
	await wait(.8)
	expect(game.rounds.rounds.is_empty() and lost(target) >= waiting * 13, "letting go sends them all (%d damage)" % lost(target))
	await shoot(middle(target), 2.0)
	expect(game.rounds.rounds.size() <= 24 and lost(target) > waiting * 27 + 100, "a full swarm leaves on its own")
	await wait(1.0)
	expect(game.rounds.rounds.is_empty(), "none are left behind")

func test_party_line() -> void:
	await arm(Weapon.Kind.LOCATOR, ["party_line"])
	var a := pin("STRIDER", STAND + Vector3(-5, 0, -15))
	var b := pin("STRIDER", STAND + Vector3(5, 0, -15))
	hit(a, 100)
	expect(lost(b) == 0, "nothing is linked yet")
	hit(b, 100)
	expect(lost(a) == 130 and lost(b) == 100, "hurting one shocks the other (%d, %d)" % [lost(a), lost(b)])
	await wait(4.2)
	hit(b, 100)
	expect(lost(a) == 130, "links run out")

func test_locator_mods() -> void:
	await arm(Weapon.Kind.LOCATOR, ["forwarding"])
	var first := pin("STRIDER", STAND + Vector3(0, 0, -15), 5)
	var second := pin("STRIDER", STAND + Vector3(9, 0, -18))
	await physics_frame
	hit(first, 20)
	expect(game.rounds.rounds.size() == 1, "a kill sends one dart on")
	await wait(1.0)
	expect(lost(second) > 0, "and it lands")

	await arm(Weapon.Kind.LOCATOR, ["knock_knock"])
	first = pin("STRIDER", STAND + Vector3(0, 0, -15))
	await step()
	game.player.hook.struck = first
	game.run._check_strikes(DT)
	game.player.hook.struck = null
	expect(game.rounds.rounds.size() == 6, "a grapple strike fires six darts (%d)" % game.rounds.rounds.size())
	await wait(1.0)
	expect(lost(first) >= 6 * 8, "at whatever is near (%d)" % lost(first))

	await arm(Weapon.Kind.LOCATOR, ["late_fees"])
	first = pin("STRIDER", STAND + Vector3(0, 0, -15))
	for i in 12:
		hit(first, 100)
	var before := lost(first)
	hit(first, 100)
	expect(lost(first) - before == 140, "fees stop at 40%% (%d)" % (lost(first) - before))

func test_sinkhole() -> void:
	await arm(Weapon.Kind.BLASTER, ["sinkhole"])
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

func test_break_clause() -> void:
	await arm(Weapon.Kind.BLASTER, ["break_clause"])
	var goal := STAND + Vector3(0, 0, -20)
	await step(Command.new(), goal)
	await shoot(goal, DT)
	var most := 0
	for i in 120:
		await step()
		most = maxi(most, game.run._blasts.size())
	expect(most == 4 and game.run._blasts.is_empty(), "four more blasts follow (%d)" % most)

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
	expect(early > 0 and lost(target) > early + 30, "plasma keeps burning (%d to %d)" % [early, lost(target)])
	await wait(2.0)
	expect(game.run._pools.is_empty(), "then fades")

	var dealt: Array[int] = []
	for upgrades: Array in [[], ["growing_concern"]]:
		await arm(Weapon.Kind.BLASTER, upgrades)
		target = pin("STRIDER", STAND + Vector3(0, 0, -36))
		await step(Command.new(), middle(target))
		await shoot(middle(target), DT)
		await wait(1.0)
		dealt.append(lost(target))
	expect(dealt[0] > 0 and dealt[1] > dealt[0] * 1.35, "orbs grow in flight %s" % [dealt])

# Every evolution with every other upgrade at the top, in a live hunt. Agents
# die mid-fight, so anything still tracking a removed machine shows up here.
func test_soak(part := "") -> void:
	game.hud.set_process(true)
	for id: String in Build.FORMS:
		if not part.is_empty() and Build.family(id) != part:
			continue
		clear()
		hold = false
		game.menu.select_mode(Pause.PracticeMode.ARENA)
		game.starting_weapon = Weapon.NAMES.find(Build.family(id)) as Weapon.Kind
		game.reset()
		await physics_frame
		var run := game.run
		var hunt := game.wave_spawner
		run.state = run.State.FIGHTING
		run.take(id)
		for other: String in Build.UPGRADES:
			if run.build.fits(other) and not Build.FORMS.has(other):
				for i in Build.top_level(other):
					run.take(other)
		hunt.preparation_left = 0.0
		for i in 120 * 9:
			var goal := Vector3.INF
			for enemy in game.enemies:
				if enemy.hp > 0 and (goal == Vector3.INF or enemy.position.distance_to(game.player.position) < goal.distance_to(game.player.position)):
					goal = middle(enemy)
			var cmd := Command.new()
			cmd.fire = i % 90 < 70
			cmd.fire_pressed = i % 90 == 0
			cmd.move = Vector2(sin(i * .01), -1).limit_length()
			cmd.jump = i % 70 == 0
			cmd.dash_pressed = i % 110 == 40
			await step(cmd, goal)
			if i % 60 == 30:
				game.player.hook.struck = game.enemies[0] if not game.enemies.is_empty() else null
				run._check_strikes(DT)
				game.player.hook.struck = null
			if i in [500, 700, 900] and not hunt.agents.is_empty():
				var agent: Enemy = hunt.agents[0]
				agent.present_hit(false, agent.damage(agent.hp), game.fx)
			while run.state == run.State.CHOOSING:
				var pick := Command.new()
				pick.choice = 1
				game.step_local(pick, DT)
		print("  ", id, ": ", run.kills, " kills, Space ", run.space)
		expect(run.kills >= 3 and run.shots_hit > 0, id + " holds up in a real fight")

func test_cleanup() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["both_barrels", "air_rights", "growing_concern"])
	game.reset()
	await physics_frame
	expect(game.weapon.form == Weapon.Form.NONE and game.weapon.power == 1.0 and game.weapon.cost == 1, "a new run starts with a plain gun")
	await arm(Weapon.Kind.SHOTGUN, ["both_barrels"])
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	expect(game.weapon.form == Weapon.Form.NONE and game.weapon.cadence == 1.0 and game.weapon.choke == 1.0, "Free Practice too")
