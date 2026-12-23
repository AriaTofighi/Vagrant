extends SceneTree

# Headless checks for a Wave Arena run: air attacks, tricks, every upgrade and
# piece of salvage, The Constable, winning, losing and cleaning up afterwards.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Build = preload("res://run/build.gd")
const Momentum = preload("res://run/momentum.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const Constable = preload("res://combat/enemies/constable.gd")
const DT := 1.0 / 120.0
# Each test runs to completion, so a script error cannot look like a pass.
const TESTS := ["offers", "seeds", "air_attacks", "tricks", "momentum", "falloff", "passives", "triggers", "shots", "salvage",
	"constable", "win", "loss", "cleanup"]

var game: Practice
var failures: Array[String] = []
var finished := 0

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
	for test: String in TESTS:
		await call("test_" + test)
	game.fx.audio.clear()
	var ok := failures.is_empty() and finished == TESTS.size()
	print("ARENA_RUN_CHECK ", "PASS" if ok else "FAIL", " (%d of %d tests finished)" % [finished, TESTS.size()])
	quit(0 if ok else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: ", label)
		failures.append(label)

func step(cmd := Command.new()) -> void:
	game.step_local(cmd, DT)
	await physics_frame

func pick(index := 1) -> void:
	var cmd := Command.new()
	cmd.choice = index
	await step(cmd)

# A fresh run past the first choice, with no wave to interfere.
func quiet_run() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	await pick()
	game.run.build = Build.new()
	game.run._apply()
	game.wave_spawner.stop()

func give(id: String) -> void:
	game.run.take(id)

func hold(at: Vector3) -> void:
	game.player.position = at
	game.player.velocity = Vector3.ZERO
	game.player.reset_physics_interpolation()

func spawn(archetype: String, at: Vector3) -> Enemy:
	return game._spawn_wave_enemy(archetype, at)

func clear_enemies() -> void:
	for enemy in game.enemies.duplicate():
		game.remove_enemy(enemy)
	game.projectiles.clear()
	game.hazards.clear()

func test_offers() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var run := game.run
	expect(run.halted() and run.offer.size() == 3, "three cards before Wave 1")
	expect(game.screen.visible and game.screen.choosing, "choice screen open")
	var at := game.player.position
	for i in 30:
		await step()
	expect(game.player.position == at and run.elapsed == 0.0, "nothing moves during a choice")
	var chosen := run.offer[1]
	await pick(2)
	expect(str(run.build.upgrades) == str([chosen]), "the picked card is the one taken")
	expect(not run.halted() and not game.screen.visible, "fight starts after the choice")
	var rng := RandomNumberGenerator.new()
	for id: String in Build.UPGRADES:
		run.build.add(id)
		expect(not run.build.offer(rng).has(id), "never offers an owned upgrade")
	expect(run.build.offer(rng).is_empty(), "no cards left once everything is owned")
	finished += 1

func test_seeds() -> void:
	var seen: Array = []
	for value in [11, 11, 12, 13]:
		game.run_seed = value
		game.reset()
		await physics_frame
		seen.append(game.run.offer.duplicate())
	expect(seen[0] == seen[1], "the same seed repeats its offer")
	expect(seen[0] != seen[2] or seen[0] != seen[3], "other seeds change it")
	game.run_seed = 0
	finished += 1

func hit_by(archetype: String, from: Vector3, at: Vector3, seconds: float, evade: bool) -> bool:
	await quiet_run()
	clear_enemies()
	spawn(archetype, from)
	var hot := false
	for i in int(seconds / DT):
		# Pin the player in the air. An evading player sidesteps mid-attack.
		var enemy := game.enemies[0]
		if enemy.archetype == "SKITTERER":
			hot = hot or enemy.state == 2
		else:
			hot = hot or enemy.state == 3
		game.player.position = at + (Vector3(6, 0, 0) if evade and hot else Vector3.ZERO)
		game.player.velocity = Vector3.ZERO
		await step()
		if game.player.health < 100:
			return true
		if evade and hot and enemy.state != (2 if enemy.archetype == "SKITTERER" else 3):
			return false
	return false

func test_air_attacks() -> void:
	var floor_y := 0.02
	for height in [4.0, 6.0, 9.0]:
		expect(await hit_by("SKITTERER", Vector3(0, floor_y, -8), Vector3(0, height, 4), 5.0, false),
			"Skitterer reaches a player floating at %.0f m" % height)
		expect(await hit_by("STRIDER", Vector3(0, floor_y, -8), Vector3(0, height, 4), 6.0, false),
			"Strider reaches a player floating at %.0f m" % height)
	expect(not await hit_by("SKITTERER", Vector3(0, floor_y, -8), Vector3(0, 6, 4), 5.0, true), "sidestep beats a leap")
	expect(not await hit_by("STRIDER", Vector3(0, floor_y, -8), Vector3(0, 6, 4), 5.0, true), "sidestep beats an air lunge")
	expect(game.motion.hover_kill_bonus < 0.1, "kills refund little hover")
	finished += 1

func test_tricks() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	var w := game.weapon
	w._magazines[0] = 0
	w.action = Weapon.Action.MAGAZINE
	w.reload_duration = 1.5
	game.player.slide_gain = 2.0
	run._check_trick()
	expect(w.ammo == 9 and not w.reloading, "first trick loads 30%% and cancels the reload (%d)" % w.ammo)
	run._check_trick()
	expect(run.chain == 1, "repeating a trick does not extend the chain")
	w._magazines[0] = 0
	game.player.slide_gain = 0.0
	game.player.skim_gain = 1.0
	run._check_trick()
	expect(run.chain == 2 and w.ammo == 14, "a different trick chains for more (%d)" % w.ammo)
	w._magazines[0] = 29
	run._check_trick()
	expect(w.ammo == 30, "never overfills")
	game.player.skim_gain = 0.0
	for i in 310:
		await step()
	expect(run.chain == 0, "the chain expires")
	finished += 1

func test_momentum() -> void:
	var m := Momentum.new()
	for i in 240:
		m.tick(DT, 30.0, 20.0)
	var fast := m.value
	expect(fast > 0.1, "speed near enemies builds Momentum (%.2f)" % fast)
	for i in 240:
		m.tick(DT, 0.0, INF)
	expect(m.value == fast, "it holds while there is nothing to fight")
	for i in 60:
		m.tick(DT, 0.0, 20.0)
	expect(m.value < fast, "standing near enemies drains it")
	m.value = 0.5
	for i in 120:
		m.tick(DT, 30.0, 60.0)
	expect(m.value < 0.5, "speed far from the fight drains it")
	m.value = 1.0
	expect(m.kill(5.0, true) == 9 and m.kill(60.0, true) == 0, "only close kills heal")
	m.reset()
	expect(m.kill(5.0, true) == 0 and m.value > 0.0, "no healing without Momentum, but the kill builds it")

	await quiet_run()
	clear_enemies()
	var run := game.run
	expect(run.momentum.value == 0.0, "a new run starts without Momentum")
	game.player.slide_gain = 2.0
	run._check_trick()
	game.player.slide_gain = 0.0
	expect(is_equal_approx(run.momentum.value, Momentum.TRICK), "a trick builds Momentum")
	run.momentum.value = 1.0
	run.before_shot()
	expect(is_equal_approx(game.weapon.damage_scale, 1.5), "full Momentum adds 50% damage")
	hold(Vector3(0, 0.02, 0))
	game.player.health = 50
	run._enemy_defeated(spawn("STRIDER", Vector3(0, 0.02, -6)))
	expect(game.player.health == 59, "a close kill heals (%d)" % game.player.health)
	game.player.health = 98
	run._enemy_defeated(spawn("STRIDER", Vector3(0, 0.02, -6)))
	expect(game.player.health == 100, "healing stops at maximum health")
	game.player.protection = 0.0
	game.hurt(game.player, 10, "STRIDER")
	expect(is_equal_approx(run.momentum.value, 1.0 - Momentum.HURT), "a hit costs Momentum")
	clear_enemies()
	finished += 1

func carbine_damage(distance: float) -> float:
	var impact := Weapon.Impact.new()
	impact.victim = game.enemies[0]
	impact.point = Vector3.FORWARD * distance
	game.weapon.record(Weapon.Shot.new(), impact, Vector3.ZERO, game.tune)
	return impact.damage

func test_falloff() -> void:
	await quiet_run()
	clear_enemies()
	spawn("WEAVER", Vector3(0, 10, 0))
	expect(is_equal_approx(carbine_damage(30.0), 20.0), "full carbine damage at 30 m")
	expect(is_equal_approx(carbine_damage(90.0), 8.0), "40% carbine damage beyond 80 m")
	game.weapon.carbine_falloff = false
	expect(is_equal_approx(carbine_damage(90.0), 20.0), "no falloff outside Loitering")
	clear_enemies()
	finished += 1

func test_passives() -> void:
	await quiet_run()
	var p := game.player
	var base := Practice.Motion.new()
	give("thick_coat")
	give("thick_coat")
	expect(p.max_health == 140 and p.health == 140, "Thick Coat stacks and heals its share")
	give("deep_pockets")
	expect(str(game.weapon.capacities) == "[39, 8, 52, 10]", "Deep Pockets enlarges every magazine")
	give("long_line")
	expect(game.tune.swing_reach == 89.0, "Long Line extends the grapple")
	give("spare_tank")
	expect(game.motion.hover_drain_rate < base.hover_drain_rate, "Spare Tank slows hover drain")
	give("dead_air")
	expect(game.motion.hover_drain_rate > base.hover_drain_rate, "Dead Air doubles it")
	give("greased_soles")
	give("fresh_legs")
	expect(game.motion.slide_drag < base.slide_drag and game.motion.ground_dash_cooldown < base.ground_dash_cooldown,
		"slide and dash salvage")
	give("quick_hands")
	expect(game.weapon.handling == 1.25, "Quick Hands speeds up handling")
	give("second_wind")
	hold(Vector3(0, 30, 0))
	p.restore_dash()
	p.spare_dashes = p.extra_dashes
	var dashes := 0
	for i in 90:
		var cmd := Command.new()
		cmd.dash_pressed = i % 30 == 5
		await step(cmd)
		dashes += int(p.dash_started)
	expect(dashes == 2, "Second Wind gives exactly two air dashes (%d)" % dashes)
	finished += 1

func test_triggers() -> void:
	await quiet_run()
	clear_enemies()
	var p := game.player
	give("backdraft")
	hold(Vector3(0, 8, 0))
	var target := spawn("WEAVER", Vector3(0, 8, 3))
	var cmd := Command.new()
	cmd.dash_pressed = true
	await step(cmd)
	expect(p.dash_started and target.hp < target.maximum, "Backdraft hits behind an air dash")
	clear_enemies()
	give("hard_landing")
	hold(Vector3(0, 12, 0))
	target = spawn("WARDEN", Vector3(5, 0.02, 0))
	for i in 160:
		cmd = Command.new()
		cmd.slide_pressed = i == 0
		cmd.slide_held = true
		await step(cmd)
		if p.is_on_floor():
			break
	expect(target.hp < target.maximum, "Hard Landing hits around a dive")
	clear_enemies()
	give("kinetic_plating")
	hold(Vector3(0, 0.02, 0))
	await step()
	await step()
	p.velocity = Vector3(0, 0, -28)
	cmd = Command.new()
	cmd.slide_pressed = true
	cmd.slide_held = true
	await step(cmd)
	expect(p.shield == 20, "Kinetic Plating shields a fast slide (%d)" % p.shield)
	p.protection = 0.0
	p.take_damage(25)
	expect(p.health == 95 and p.shield == 0, "the shield absorbs damage first (%d)" % p.health)
	give("slipstream")
	p.hook.timed_release = true
	game.run.after_move(false, DT)
	game.run.before_move()
	expect(game.weapon.haste > 1.2, "Slipstream speeds up firing after a timed release")
	finished += 1

func shot_at(victim: Enemy, raw: float, core: bool) -> Weapon.Shot:
	var shot := Weapon.Shot.new()
	var damage := Weapon.Damage.new()
	damage.raw = raw
	damage.counts[Weapon.Zone.CORE if core else Weapon.Zone.BODY] = 1
	var key: Target = victim
	shot.hits[key] = damage
	return shot

func test_shots() -> void:
	var expected := {"bank_shot": [60, 1], "chain_reaction": [35, 3], "split_round": [35, 2]}
	for id: String in expected:
		await quiet_run()
		clear_enemies()
		give(id)
		game.cam.yaw = 0.0
		game.cam.pitch = 0.0
		hold(Vector3(0, 20, 20))
		game.cam.place()
		var first := spawn("WEAVER", Vector3(0, 10, 0))
		for i in 4:
			spawn("WEAVER", Vector3((i - 1.5) * 1.4, 10, -5))
		await physics_frame
		game.run.after_shot(shot_at(first, 100.0, true))
		var struck := 0
		for enemy in game.enemies:
			if enemy != first and enemy.hp < enemy.maximum:
				struck += 1
				expect(enemy.maximum - enemy.hp == expected[id][0], "%s damage (%d)" % [id, enemy.maximum - enemy.hp])
		expect(struck == expected[id][1], "%s strikes %d others (%d)" % [id, expected[id][1], struck])
		expect(first.hp == first.maximum, "%s never repeats on its own target" % id)
	await quiet_run()
	give("no_fixed_address")
	game.player.velocity = Vector3.ZERO
	game.run.before_shot()
	var still := game.weapon.damage_scale
	game.player.velocity = Vector3(0, 0, -38)
	game.run.before_shot()
	expect(still == 1.0 and is_equal_approx(game.weapon.damage_scale, 1.6), "No Fixed Address scales with speed")
	finished += 1

func test_salvage() -> void:
	game.reset()
	await physics_frame
	await pick()
	var total := 0
	for wave in range(1, 10):
		game.wave_spawner.start(wave)
		total += game.wave_spawner.cargo.size()
	expect(total == 12, "twelve pieces before the boss (%d)" % total)
	game.wave_spawner.start(1)
	game.wave_spawner.preparation_left = 0.0
	var carrier: Enemy
	for i in 1200:
		game.player.health = 100
		await step()
		for enemy in game.enemies:
			if enemy.cargo != "":
				carrier = enemy
		if carrier:
			break
	expect(carrier != null and not carrier.is_fodder, "a larger enemy carries the salvage")
	if carrier:
		var id := carrier.cargo
		carrier.damage(carrier.maximum)
		await step()
		await step()
		expect(game.run.build.count(id) == 1, "killing the carrier takes it at once")
		expect(not game.run.halted(), "and never stops the fight")
	finished += 1

func test_constable() -> void:
	await quiet_run()
	clear_enemies()
	var boss := spawn("CONSTABLE", Vector3(0, 0.02, -12)) as Constable
	expect(boss != null and boss.maximum >= 5000, "The Constable spawns")
	var charges := 0
	var before := boss.state
	var enraged_at := -1
	var chained := false
	for i in 120 * 16:
		hold(Vector3(0, 0.02, 10))
		game.player.health = 100
		await step()
		if boss.state == Constable.State.LUNGE and before != Constable.State.LUNGE:
			charges += 1
		if before == Constable.State.LUNGE and boss.state == Constable.State.WINDUP:
			chained = true
			expect(enraged_at >= 0, "the second charge waits for half health")
		before = boss.state
		if i == 120 * 7:
			boss.damage(boss.hp - boss.maximum / 2 + 1)
			enraged_at = i
	expect(charges >= 3, "keeps charging (%d)" % charges)
	expect(boss.enraged and chained, "charges twice below half health")
	var half := game.arena.ARENA_HALF
	expect(maxf(absf(boss.position.x), absf(boss.position.z)) < half
			and absf(boss.position.x) + absf(boss.position.z) < half + game.arena.RIM_STRAIGHT_HALF,
			"stays inside Loitering")
	finished += 1

func test_win() -> void:
	game.reset()
	await physics_frame
	await pick()
	game.wave_spawner.start(10)
	for i in 1200:
		game.player.health = 100
		await step()
		if game.run.boss:
			break
	expect(game.run.boss != null, "Wave 10 brings The Constable")
	if game.run.boss:
		game.run.boss.damage(99999)
	for i in 600:
		game.player.health = 100
		await step()
		if game.run.halted():
			break
	expect(game.run.state == game.run.State.WON, "killing the boss wins the run")
	expect(game.enemies.is_empty() and game.projectiles.active_count() == 0, "the rest shut down")
	expect(["S", "A", "B", "C"].has(game.run.record.get("rank", "")), "a win is ranked")
	expect(game.screen.visible and not game.screen.choosing, "results open")
	finished += 1

func test_loss() -> void:
	await quiet_run()
	give("thick_coat")
	game.player.protection = 0.0
	game.hurt(game.player, 500, "STRIDER")
	expect(game.run.state == game.run.State.LOST and not game.reset_requested, "death shows results instead of restarting")
	expect(game.run.damage_taken == 120, "counts only health actually lost (%d)" % game.run.damage_taken)
	game.reset()
	await physics_frame
	expect(game.run.last_killer == "STRIDER", "the next run remembers what killed you")
	expect(game.player.max_health == 100 and game.player.health == 100 and game.run.build.pieces() == 0,
		"a new run starts clean")
	finished += 1

func test_cleanup() -> void:
	await quiet_run()
	for id: String in Build.SALVAGE:
		give(id)
	for id: String in Build.UPGRADES:
		give(id)
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	var base := Practice.Motion.new()
	for field in ["hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown"]:
		expect(game.motion.get(field) == base.get(field), "%s restored in Free Practice" % field)
	expect(game.weapon.capacities == Weapon.CAPACITY and game.weapon.ammo == 30, "magazines restored")
	expect(game.player.max_health == 100 and game.player.health == 100 and game.player.extra_dashes == 0, "player restored")
	expect(game.tune.swing_reach == Practice.Defaults.swing_reach, "grapple reach restored")
	expect(not game.weapon.carbine_falloff and game.weapon.damage_scale == 1.0, "carbine range and damage restored")
	expect(game.run == null and not game.screen.visible, "run released")
	finished += 1
