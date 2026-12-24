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
const FLIGHT := .2 # Long enough for a bullet to arrive.
const STAND := Vector3(0, .02, 20)
const TESTS := ["offers", "flight", "follow", "rail", "runaway", "carbine_mods", "slug", "double", "shotgun_mods",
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
		var mixed := build.offer(rng)
		expect(mixed.size() == 3 and mixed.filter(Build.weapon_pick).size() == 2, "two gun options in a mixed offer")
		expect(mixed.all(func(id: String) -> bool: return not Build.SPECIAL_MOVES.has(id)), "the first offer skips specialist moves")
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
		expect(own.size() == 4, "%s sees its four mods %s" % [Weapon.NAMES[kind], own])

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
	for kind: Weapon.Kind in [Weapon.Kind.CARBINE, Weapon.Kind.SHOTGUN]:
		await arm(kind)
		var target := pin("STRIDER", STAND + Vector3(-8, 0, -25))
		await step(Command.new(), middle(target))
		var landed := [0]
		var count := func(shot: Weapon.Shot, _at: Vector3) -> void: landed[0] += int(not shot.hits.is_empty())
		game.rounds.landed.connect(count)
		var before := game.weapon.shots
		for i in 120:
			pinned[target] += Vector3(16.0 * DT, 0, 0)
			var cmd := Command.new()
			cmd.fire = i < 90
			await step(cmd, middle(target))
		game.rounds.landed.disconnect(count)
		var fired := game.weapon.shots - before
		expect(fired > 0 and landed[0] == fired, "%s hits a crossing target (%d of %d)" % [Weapon.NAMES[kind], landed[0], fired])

func test_rail() -> void:
	await arm(Weapon.Kind.CARBINE, ["rail_order"])
	var line: Array[Enemy] = []
	for i in 3:
		line.append(pin("STRIDER", STAND + Vector3(0, 0, -22 - i * 4)))
	await step(Command.new(), middle(line[0]))
	await shoot(middle(line[0]), DT)
	await wait(FLIGHT)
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
	await wait(FLIGHT)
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
	expect(is_equal_approx(game.run.heat, game.run.build.percent("runaway_fire", "rate_pct")) and game.weapon.haste > 1.6, "firing on the move speeds it up (%.2f)" % game.run.heat)
	game.player.velocity = Vector3.ZERO
	game.run._shooting = 0.25
	game.run._run_gun_effects(0.2)
	expect(is_equal_approx(game.run.heat, game.run.build.percent("runaway_fire", "rate_pct")), "Runaway Fire holds its rate through a reversal")
	hold = true
	await wait(2.2)
	expect(game.run.heat == 0.0, "it cools down")
	game.menu.unlimited = false
	game.weapon.unlimited = false

func test_carbine_mods() -> void:
	await arm(Weapon.Kind.CARBINE)
	for core_bonus: float in [1.25, 1.5, 1.75]:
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

	await arm(Weapon.Kind.CARBINE, ["paid_in_full", "paid_in_full", "last_call"])
	target = pin("STRIDER", STAND + Vector3(0, 0, -12))
	game.weapon._magazines[0] = 7
	game.run.before_shot()
	var shot := game.weapon.load_shot(game.tune)
	game.run.shot_fired(shot)
	game.weapon.load_rounds(.3)
	game.run.before_shot()
	var before := game.weapon.ammo
	game.run._pay_back(shot.landing())
	expect(is_equal_approx(shot.scale, 1.45) and game.weapon.ammo == before, "a Last Call hit cannot repay itself after a trick")
	hit(target, 10, true)
	expect(game.weapon.ammo == before + 1, "normal rounds still earn refunds")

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
	await wait(FLIGHT)
	expect(lost(target) == 11, "a miss bounces for 40%% damage (%d)" % lost(target))

func test_slug() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["final_demand"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -40))
	await step(Command.new(), middle(target))
	await shoot(middle(target), DT)
	var ring := game.weapon.sight_spread
	await wait(FLIGHT)
	expect(lost(target) >= Weapon.SLUG_DAMAGE * .5 and ring == 0.0, "a slug hits hard at 40 m (%d)" % lost(target))
	expect(game.weapon.ammo == 7, "for one shell")

func test_double() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["both_barrels"])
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

func test_shotgun_mods() -> void:
	await arm(Weapon.Kind.SHOTGUN, ["full_choke"])
	game.run.before_shot()
	expect(is_equal_approx(game.weapon.reach, 1.20) and game.weapon.choke < 1.0, "Full Choke extends range and tightens spread")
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

	await arm(Weapon.Kind.SHOTGUN, ["air_rights"])
	hold = false
	await wait(.2)
	expect(game.weapon.reach == 1.0, "Air Rights waits for a jump")
	hold = true
	stand = Vector3(0, 20, 20)
	await wait(.1)
	expect(is_equal_approx(game.weapon.reach, 1.3) and game.weapon.choke < .8, "then tightens the pattern")

func test_swarm() -> void:
	await arm(Weapon.Kind.LOCATOR, ["swarm"])
	var target := pin("STRIDER", STAND + Vector3(0, 0, -20))
	await step(Command.new(), middle(target))
	await shoot(middle(target), .6)
	var waiting := game.rounds.rounds.size()
	expect(waiting in [7, 8] and lost(target) == 0, "darts gather while the trigger is held (%d)" % waiting)
	for item in game.rounds.rounds:
		expect(item.position.distance_to(game.player.chest()) < 1.6, "around the shooter")
	# Leave out the newest, which is still on its way to the ring.
	var angles: Array[float] = []
	for item in game.rounds.rounds.slice(0, waiting - 1):
		var out: Vector3 = game.cam.aim.inverse() * (item.position - game.player.chest())
		angles.append(fposmod(atan2(out.y, out.x), TAU))
	angles.sort()
	var gap := TAU
	for i in angles.size():
		gap = minf(gap, fposmod(angles[(i + 1) % angles.size()] - angles[i], TAU))
	expect(gap > TAU / waiting * .6, "evenly spread (%.0f degrees at the closest)" % rad_to_deg(gap))
	# They speed up out of the ring instead of jumping to full speed.
	var dart: Object = game.rounds.rounds[0]
	var moved: Array[float] = []
	for i in 16:
		var from: Vector3 = dart.position
		await step()
		moved.append(from.distance_to(dart.position) / DT)
	print("  swarm: closest gap %.0f degrees, speeds leaving %s" % [rad_to_deg(gap), moved.map(func(v: float) -> int: return roundi(v))])
	expect(moved[1] < 25.0 and moved[15] > 65.0, "leaving smoothly")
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
	await arm(Weapon.Kind.LOCATOR, ["guidance"])
	var guided := game.weapon.load_shot(game.tune)
	game.run.shot_fired(guided)
	expect(is_equal_approx(guided.turn_scale, 1.25), "Guidance increases dart turn rate")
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
	var dart := Weapon.Shot.new()
	dart.kind = Weapon.Kind.LOCATOR
	for i in 19:
		game.run.shot_fired(dart)
	expect(game.rounds.rounds.is_empty(), "Knock Knock waits for 20 darts")
	game.run.shot_fired(dart)
	expect(game.rounds.rounds.size() == 3, "the twentieth dart fires three extras")
	await wait(1.0)
	expect(lost(first) > 0, "the extra darts hit a nearby enemy")

	await arm(Weapon.Kind.LOCATOR, ["late_fees"])
	first = pin("STRIDER", STAND + Vector3(0, 0, -15))
	for i in 12:
		hit(first, 100)
	var before := lost(first)
	hit(first, 100)
	expect(lost(first) - before == 125, "fees stop at 25%% (%d)" % (lost(first) - before))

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
	await arm(Weapon.Kind.BLASTER, ["wide_load"])
	var wide := game.weapon.load_shot(game.tune)
	game.run.shot_fired(wide)
	expect(is_equal_approx(wide.blast_scale, 1.15), "Wide Load increases blast radius")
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

	var dealt: Array[int] = []
	for level in 4:
		var upgrades := []
		for i in level:
			upgrades.append("growing_concern")
		await arm(Weapon.Kind.BLASTER, upgrades)
		target = pin("STRIDER", STAND + Vector3(0, 0, -36))
		target.core.collision_layer = 0
		await step(Command.new(), middle(target))
		await shoot(middle(target), DT)
		await wait(1.0)
		dealt.append(lost(target))
	expect(dealt == [110, 120, 127, 133], "orb damage at full travel for each level %s" % [dealt])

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
