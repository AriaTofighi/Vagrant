extends SceneTree

# Headless checks for a run: air attacks, tricks, every upgrade and
# piece of salvage, The Constable, losing and cleaning up afterwards.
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
const TESTS := ["offers", "seeds", "air_attacks", "tricks", "momentum", "falloff", "weapon_lock", "passives", "triggers", "shots", "levels", "top_levels", "dives", "grapple", "removed", "combos", "salvage",
	"constable", "loss", "cleanup", "kicks"]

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
	# Name tests after -- to run only those.
	var chosen := OS.get_cmdline_user_args()
	if chosen.is_empty():
		chosen = PackedStringArray(TESTS)
	for test in chosen:
		await call("test_" + test)
	game.fx.audio.clear()
	var ok := failures.is_empty() and finished == chosen.size()
	print("ARENA_RUN_CHECK ", "PASS" if ok else "FAIL", " (%d of %d tests finished)" % [finished, chosen.size()])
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
		while run.build.level(id) < Build.top_level(id):
			run.build.add(id)
		expect(not run.build.offer(rng).has(id), "never offers a finished upgrade")
	expect(run.build.offer(rng).is_empty(), "no cards left once everything is at the top")
	finished += 1

# Aim at an enemy, hold the grapple and report the step of the strike, or -1.
func grapple_into(enemy: Enemy, limit := 150) -> int:
	var p := game.player
	for i in limit:
		var look: Vector3 = (p.hook.middle(enemy) - game.cam.global_position).normalized()
		game.cam.yaw = atan2(-look.x, -look.z)
		game.cam.pitch = asin(look.y)
		game.cam.place()
		var cmd := Command.new()
		cmd.hook = i > 1
		cmd.hook_pressed = i == 2
		await step(cmd)
		if p.hook.struck:
			return i
	return -1

# Jumping straight into a dive earns nothing. A height or an air dash does.
func test_dives() -> void:
	var p := game.player
	for kind: String in ["jump", "dash", "drop"]:
		await quiet_run()
		clear_enemies()
		hold(Vector3(0, 0.02 if kind != "drop" else 6.0, 0))
		await step()
		await step()
		p.velocity = Vector3(0, 0, -19)
		var earned := false
		var landed := false
		for i in 200:
			var cmd := Command.new()
			cmd.move = Vector2(0, -1)
			cmd.sprint = true
			cmd.jump = i == 2 and kind != "drop"
			cmd.dash_pressed = i == 20 and kind == "dash"
			cmd.slide_pressed = i == 46
			cmd.slide_held = i >= 46
			await step(cmd)
			earned = earned or p.slide_gain > 0.0
			if i > 46 and p.is_on_floor():
				landed = true
				break
		expect(landed and earned == (kind != "jump"), "a dive after a %s %s a dive slide" % [kind, "earns" if kind != "jump" else "does not earn"])
	finished += 1

func test_grapple() -> void:
	var p := game.player
	for kind: String in ["WEAVER", "WARDEN"]:
		await quiet_run()
		clear_enemies()
		game.run.momentum.reset()
		var enemy := spawn(kind, Vector3(0, 14 if kind == "WEAVER" else 0.02, -4))
		enemy.dormant = true
		hold(Vector3(0, 12, 26))
		p.dash_ready = false
		game._combat_active = false
		var at := await grapple_into(enemy)
		expect(at > 0 and at * DT < 1.0, "a grapple reaches a %s quickly (%d steps)" % [kind, at])
		expect(enemy.hp < enemy.maximum and p.dash_ready and p.velocity.y > 5.0, "and strikes it, gives back a dash and throws you up")
		expect(p.hook._spent == enemy and not p.hook.deployed, "and lets go")
		expect(not p.hook.strike_ready, "and spends the strike")
		p.hook.ready_strike()
		expect(await grapple_into(enemy, 60) == -1, "the same one cannot be struck again at once")
	# A spent strike cannot catch another machine until something earns it back.
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 12, 26))
	var first := spawn("SKITTERER", Vector3(0, 0.02, 0))
	first.dormant = true
	expect(await grapple_into(first) > 0 and first.hp <= 0, "a strike kills")
	expect(not p.hook.strike_ready, "but its own kill does not bring it back")
	var second := spawn("WARDEN", Vector3(0, 0.02, -4))
	second.dormant = true
	hold(Vector3(0, 12, 26))
	expect(await grapple_into(second, 60) == -1 and second.hp == second.maximum, "nothing else can be struck meanwhile")
	var shot := Weapon.Shot.new()
	var victim: Target = second
	shot.hits[victim] = Weapon.Damage.new()
	game.reward_hits(shot)
	expect(not p.hook.strike_ready, "a hit is not enough")
	shot.hits[victim].lethal = true
	game.reward_hits(shot)
	expect(p.hook.strike_ready, "a gun kill earns it back")
	hold(Vector3(0, 12, 26))
	expect(await grapple_into(second) > 0, "and it works again")
	# The way in is open to harm.
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 12, 26))
	var far := spawn("WARDEN", Vector3(0, 0.02, -12))
	far.dormant = true
	p.protection = 0.0
	await grapple_into(far, 12)
	expect(p.hook.reeling and p.protection <= 0.0, "reeling in does not protect you")
	# Right of Entry, and the gun coming back from a kill.
	await quiet_run()
	clear_enemies()
	give_top("right_of_entry")
	give("whiplash")
	hold(Vector3(0, 12, 26))
	var small := spawn("WEAVER", Vector3(0, 14, -4))
	var beside := spawn("WEAVER", Vector3(4, 14, -4))
	game.weapon.ammo = 1
	expect(await grapple_into(small) > 0 and small.hp <= 0, "Right of Entry kills a Weaver")
	expect(game.weapon.ammo > 20 and game.run.whip, "reloads the gun and readies Whiplash")
	for i in 20:
		await step()
	expect(beside.hp < beside.maximum, "and blasts whatever is beside it")
	# The target dying on the way in, or being taken away, lets the player go.
	for gone in [false, true]:
		await quiet_run()
		clear_enemies()
		hold(Vector3(0, 12, 26))
		var target := spawn("KESTREL", Vector3(0, 14, -14))
		await grapple_into(target, 18)
		expect(p.hook.reeling, "reeling in")
		if gone:
			game.remove_enemy(target)
			await process_frame
			await process_frame
		else:
			target.damage(9999)
		var held := Command.new()
		held.hook = true
		await step(held)
		expect(not p.hook.deployed and p.velocity.length() > 25.0, "a lost target leaves the speed")
	# Air Miles.
	await quiet_run()
	clear_enemies()
	game.run.momentum.reset()
	give("air_miles")
	game.run.air_time = 2.0
	expect(is_equal_approx(scale_now(), 1.4), "Air Miles builds with time in the air")
	game.run.air_time = 9.0
	expect(is_equal_approx(scale_now(), 1.0 + 0.2 * game.run.AIR_SECONDS), "up to its limit")
	finished += 1

# An enemy can leave in the middle of an attack. Nothing may keep hold of it.
func test_removed() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	for i in 3:
		var enemy := spawn("STRIDER", Vector3(6 * i, 0.02, 0))
		game.director._active[enemy] = "TEST"
		for tracked: Dictionary in [run._rammed, run._charged, run._burning, run._links]:
			tracked[enemy] = 5.0
		run._marks[enemy] = 1
		run._fees[enemy] = Vector2.ONE
		run.boss = enemy
		game.player.hook.marked = enemy
		game.weapon.focus = enemy
		game.remove_enemy(enemy)
		await process_frame
		await process_frame
		expect(not is_instance_valid(enemy) and game.director.telegraphing() == 0 and run.boss == null, "a removed enemy is let go of")
		for step_number in 3:
			await step()
	# Even one that slips through must not stop the director.
	var stray := spawn("STRIDER", Vector3.ZERO)
	game.remove_enemy(stray)
	game.director._active[stray] = "TEST"
	await process_frame
	await process_frame
	game.director.tick(DT)
	expect(game.director.telegraphing() == 0, "the director drops a freed enemy")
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
	expect(m.value == 0.0, "running builds nothing at any speed")
	for i in 240:
		if i % 120 == 0:
			m.move()
		m.tick(DT, 30.0, 20.0)
	var fast := m.value
	expect(fast > 0.1, "movement near enemies builds Momentum (%.2f)" % fast)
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

	# A sprint, with jumps, drains a full meter. Dashes slow that and never build.
	for dashing in [false, true]:
		await quiet_run()
		clear_enemies()
		var nearby := spawn("WARDEN", Vector3(0, 0.02, -20))
		game.run.momentum.value = 0.6
		for i in 360:
			game.player.protection = 1.0
			game.player.position.x = clampf(game.player.position.x, -20, 20)
			game.player.position.z = clampf(game.player.position.z, -10, 10)
			nearby.dormant = true
			var go := Command.new()
			go.move = Vector2(0, -1)
			go.sprint = true
			go.jump = i % 90 == 0
			go.dash_pressed = dashing and i % 90 == 30
			await step(go)
		if dashing:
			expect(game.run.momentum.value > 0.36 and game.run.momentum.value <= 0.6, "dashes slow the drain without building Momentum (%.2f)" % game.run.momentum.value)
		else:
			expect(game.run.momentum.value < 0.35, "sprinting and jumping let it drain (%.2f)" % game.run.momentum.value)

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
	for from: int in [50, 98]:
		game.player.health = from
		spawn("STRIDER", Vector3(0, 0.02, -6)).dormant = true
		run._enemy_defeated(game.enemies.back())
		clear_enemies()
		for i in 240:
			await step()
		if from == 50:
			expect(game.player.health == 50 + run.LARGE_SCRAP + 9, "a close kill heals (%d)" % game.player.health)
	expect(game.player.health == 100, "healing stops at maximum health")
	game.player.protection = 0.0
	game.hurt(game.player, 10, "STRIDER")
	expect(is_equal_approx(run.momentum.value, 1.0 - Momentum.HURT), "a hit costs Momentum")
	clear_enemies()
	finished += 1

func test_weapon_lock() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	expect(game.pads.all(func(pad: Node3D) -> bool: return not pad.visible), "no floor guns in a run")
	var cmd := Command.new()
	cmd.weapon_slot = 2
	await step(cmd)
	cmd = Command.new()
	cmd.weapon_steps = 1
	await step(cmd)
	hold(game.pads[1].position)
	for i in 5:
		await step()
	expect(game.weapon.kind == Weapon.Kind.CARBINE and not game.weapon.switching, "a run keeps its weapon")

	# Precision and hover shots support Momentum.
	var far := spawn("WEAVER", Vector3(0, 10, -60))
	run.after_shot(shot_at(far, 24.0, false))
	expect(run.momentum.value == 0.0, "a body hit builds nothing")
	run.after_shot(shot_at(far, 48.0, true))
	expect(is_equal_approx(run.momentum.value, Momentum.CORE_CARBINE), "a core hit builds Momentum at range")
	var m := Momentum.new()
	m.value = 0.5
	m._slow_time = 2.0
	m.hover_hit()
	for i in 60:
		m.tick(DT, 3.0, 20.0)
	expect(m.value == 0.5, "landing hover shots holds the drain")
	for i in 60:
		m.tick(DT, 3.0, 20.0)
	expect(m.value < 0.5, "but only briefly")
	clear_enemies()
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	cmd = Command.new()
	cmd.weapon_slot = 2
	await step(cmd)
	expect(game.weapon.kind == Weapon.Kind.SHOTGUN and game.pads[0].visible, "Free Practice still swaps")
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
	expect(is_equal_approx(carbine_damage(30.0), 28.0), "full carbine damage inside 38 m")
	expect(is_equal_approx(carbine_damage(90.0), 11.2), "40% carbine damage beyond 72 m")
	game.weapon.carbine_falloff = false
	expect(is_equal_approx(carbine_damage(90.0), 28.0), "no falloff outside Loitering")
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
	expect(str(game.weapon.capacities) == "[39, 10, 52, 10]", "Deep Pockets enlarges every magazine")
	give("long_line")
	expect(game.tune.swing_reach == 89.0, "Long Line extends the grapple")
	give("spare_tank")
	expect(game.motion.hover_drain_rate < base.hover_drain_rate, "Spare Tank slows hover drain")
	give("dead_air")
	expect(game.motion.hover_drain_rate < base.hover_drain_rate, "Dead Air leaves it alone")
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
	expect(p.shield == 30, "Kinetic Plating shields a fast slide (%d)" % p.shield)
	p.protection = 0.0
	p.take_damage(35)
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
	var expected := {"bank_shot": [60, 1], "split_round": [35, 2]}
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

func test_levels() -> void:
	expect(Build.UPGRADES.size() >= 20, "at least twenty upgrades")
	var families := {}
	for id: String in Build.UPGRADES:
		expect(Build.RARITY.has(Build.rarity(id)) and Build.top_level(id) in [1, 2, 3], id + " is well formed")
		families[Build.family(id)] = families.get(Build.family(id), 0) + 1
	expect(families.values().all(func(count: int) -> bool: return count >= 2), "every family has company")
	# Rarer cards come up less, and a family you own comes up more.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var seen := {}
	var blasts := [0, 0]
	var build := Build.new()
	for owned in 2:
		if owned:
			build.add("backdraft")
			build.add("hard_landing")
		for i in 1500:
			for id in build.offer(rng):
				if owned == 0:
					seen[id] = seen.get(id, 0) + 1
				if Build.family(id) == "Blasts":
					blasts[owned] += 1
	# Every shared upgrade and the mods for this gun, but no evolution.
	var drawn := Build.UPGRADES.keys().filter(func(id: String) -> bool: return build.fits(id) and not Build.FORMS.has(id))
	expect(seen.size() == drawn.size() and seen.has_all(drawn), "every upgrade that fits can appear")
	expect(seen["backdraft"] > seen["chain_reaction"] and seen["chain_reaction"] > seen["aftershock"], "rarity orders the odds")
	expect(blasts[1] > blasts[0] * 1.3, "owned families come up more (%d, %d)" % blasts)
	await quiet_run()
	give("bank_shot")
	give("bank_shot")
	expect(game.run.build.level("bank_shot") == 2 and game.run.build.upgrades.size() == 1, "a second copy raises the level")
	expect(Build.preview("bank_shot", 1, "a", "b").contains("[s]"), "and says what changed")
	give("second_wind")
	give("second_wind")
	expect(game.player.extra_dashes == 2, "Second Wind reaches three dashes")
	give("adrenaline")
	game.run.momentum.value = 1.0
	expect(is_equal_approx(game.run.momentum.damage_bonus(), 0.65), "Adrenaline raises the Momentum bonus")
	finished += 1

func scale_now() -> float:
	game.run.before_shot()
	return game.weapon.damage_scale

func give_top(id: String) -> void:
	for i in Build.top_level(id):
		give(id)

func bare() -> void:
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 30, 40))
	game.player.velocity = Vector3.ZERO
	game.player.jump_number = game.player.Jump.NONE

func lost(enemy: Enemy) -> int:
	return enemy.maximum - enemy.hp

# The third level of a shared upgrade adds something the second did not do.
func test_top_levels() -> void:
	var p := game.player
	await bare()
	var run := game.run
	give_top("no_fixed_address")
	var small := spawn("SKITTERER", Vector3(0, 29.5, 38.5))
	var big := spawn("WARDEN", Vector3(0, 29, 38))
	await physics_frame
	p.velocity = Vector3(0, 0, -25)
	run._check_ram(DT)
	expect(lost(small) == 0, "ramming needs speed")
	p.velocity = Vector3(0, 0, -34)
	run._check_ram(DT)
	expect(lost(small) > 0 and lost(big) == 0, "No Fixed Address smashes small enemies only (%d, %d)" % [lost(small), lost(big)])

	await bare()
	give_top("slipstream")
	p.hook.timed_release = true
	run = game.run
	run.after_move(false, DT)
	p.hook.timed_release = false
	run.before_move()
	expect(game.weapon.free, "Slipstream shots are free")
	run._slipstream = 0.0
	run.before_move()
	expect(not game.weapon.free, "until it ends")

	await bare()
	run = game.run
	give_top("kinetic_plating")
	var target := spawn("WEAVER", Vector3(0, 30, 36))
	await physics_frame
	p.shield = 35
	p.shield_left = 2.0
	run.after_move(false, DT)
	p.protection = 0.0
	p.take_damage(40)
	run.after_move(false, DT)
	run.after_move(false, DT)
	expect(lost(target) > 0, "Kinetic Plating explodes when it breaks")
	var before := lost(target)
	p.shield = 35
	p.shield_left = DT * 1.5
	for i in 4:
		run.after_move(false, DT)
	expect(lost(target) == before, "but not when it runs out")

	await bare()
	run = game.run
	give_top("adrenaline")
	p.health = 50
	run.momentum.value = 1.0
	for i in 130:
		run._heal_over_time(DT)
	expect(p.health == 50, "Adrenaline does not heal without a fight")
	spawn("WEAVER", Vector3(0, 30, 30))
	for i in 130:
		run._heal_over_time(DT)
	expect(p.health == 53, "Adrenaline heals at full Momentum (%d)" % p.health)

	await bare()
	run = game.run
	give_top("sonic_boom")
	target = spawn("WARDEN", Vector3(0, 29, 36))
	await physics_frame
	p.velocity = Vector3(0, 0, -36)
	run._check_boom(DT)
	before = lost(target)
	run._budget = run.STRIKES_PER_TICK
	run._check_boom(1.5)
	expect(before > 0 and lost(target) > before, "Sonic Boom repeats while fast")

	# Shots that go off when they hit, from a timed release or the last round.
	for id in ["whiplash", "last_call"]:
		await bare()
		run = game.run
		give_top(id)
		target = spawn("WARDEN", Vector3(0, 29, 30))
		var near := spawn("WEAVER", Vector3(3, 30, 30))
		await physics_frame
		run.whip = id == "whiplash"
		if id == "last_call":
			game.weapon._magazines[0] = 0
		var shot := shot_at(target, 50.0, false)
		run.shot_fired(shot)
		expect(shot.explosive and not run.whip, id + " arms the shot")
		run.after_shot(shot)
		run._run_blasts(DT)
		expect(lost(near) > 0, id + " explodes on a hit")
		game.weapon._magazines[0] = 20
		shot = shot_at(target, 50.0, false)
		run.shot_fired(shot)
		expect(not shot.explosive, id + " arms only that shot")

	await bare()
	run = game.run
	give_top("trick_shot")
	target = spawn("SKITTERER", Vector3(0, 29, 30))
	game.weapon._magazines[0] = 10
	run.hot_rounds = 3
	run._hot_kind = 0
	var fatal := shot_at(target, 500.0, false)
	run.shot_fired(fatal)
	fatal.hits[target as Target].lethal = target.damage(500)
	run.after_shot(fatal)
	expect(fatal.hot and run.hot_rounds > 3 and game.weapon.ammo > 10, "Trick Shot kills load more trick rounds (%d)" % run.hot_rounds)

	await bare()
	run = game.run
	give_top("rebound")
	var line: Array[Enemy] = []
	hold(Vector3(12, 20, 40))
	for i in 4:
		line.append(spawn("WEAVER", Vector3(12 + i * 4.0, 20, 34)))
	await physics_frame
	p.jump_number = p.Jump.WALL
	run._check_kicks(DT)
	p.jump_number = p.Jump.NONE
	expect(line.all(func(each: Enemy) -> bool: return lost(each) > 0), "Rebound jumps past the first three %s, budget %d" % [line.map(lost), run._budget])

	await bare()
	run = game.run
	give_top("wall_tax")
	hold(Vector3(0, 0.02, 0))
	for i in 60:
		await step()
		if p.is_on_floor():
			break
	target = spawn("WARDEN", p.position + Vector3(4, 0, 0))
	await physics_frame
	run.kicks = 4
	run._check_kicks(DT)
	before = lost(target)
	run._check_kicks(DT)
	expect(before > 0 and run.kicks == 0 and lost(target) == before, "Wall Tax pays out once on landing (%d, floor %s, kicks %d, budget %d)" % [before, p.is_on_floor(), run.kicks, run._budget])

	await bare()
	run = game.run
	give_top("backdraft")
	for i in 3:
		await step()
	p.restore_dash()
	var dash := Command.new()
	dash.dash_pressed = true
	await step(dash)
	expect(p.dash_started and not p.dash_grounded, "an air dash starts")
	target = spawn("WARDEN", p.position + Vector3(0, -1, -3))
	for i in 40:
		target.position = p.position + Vector3(0, -1, -3)
		await step()
	expect(lost(target) > 0, "Backdraft goes off again where the dash ends")

	await bare()
	run = game.run
	give_top("hard_landing")
	hold(Vector3(0, 12, 0))
	target = spawn("WARDEN", Vector3(15, 0.02, 0))
	for i in 220:
		var dive := Command.new()
		dive.slide_pressed = i == 0
		dive.slide_held = i < 100
		target.position = Vector3(15, 0.02, 0)
		await step(dive)
	expect(lost(target) > 0, "Hard Landing reaches 15 m with its later shockwaves")

	await bare()
	run = game.run
	give_top("chain_reaction")
	target = spawn("SKITTERER", Vector3(0, 0.02, 0))
	small = spawn("SKITTERER", Vector3(9, 0.02, 0))
	await physics_frame
	target.damage(500)
	run._destroyed(target, 0)
	expect(small._shove.x < -10.0, "Chain Reaction drags others in (%.0f)" % small._shove.x)

	await bare()
	run = game.run
	give_top("split_round")
	game.cam.yaw = 0.0
	game.cam.pitch = 0.0
	game.cam.place()
	target = spawn("WARDEN", Vector3(0, 28, 30))
	small = spawn("WEAVER", Vector3(0, 30, 24))
	small.hp = 5
	var side := spawn("WEAVER", Vector3(14, 30, 23))
	await physics_frame
	run.after_shot(shot_at(target, 100.0, false))
	expect(small.hp <= 0 and lost(side) == 35, "Split Round splits again from a kill (%d)" % lost(side))

	await bare()
	run = game.run
	give_top("bank_shot")
	target = spawn("WARDEN", Vector3(0, 28, 30))
	await physics_frame
	run.after_shot(shot_at(target, 100.0, false))
	expect(lost(target) == 60, "Bank Shot comes back to a lone enemy (%d)" % lost(target))

	await bare()
	run = game.run
	give_top("dead_air")
	target = spawn("SKITTERER", Vector3(0, 0.02, 0))
	p.hover_charge = 0.2
	p.mode = p.Mode.HOVER
	run._destroyed(target, 0)
	p.mode = p.Mode.AIR
	expect(p.hover_charge > 0.5, "Dead Air refills on a kill (%.2f)" % p.hover_charge)

	await bare()
	run = game.run
	give_top("live_wire")
	target = spawn("WARDEN", Vector3(0, 28, 30))
	await physics_frame
	run._wire_on = true
	run._wire_point = Vector3(0, 30, 26)
	run._check_wire(DT)
	before = lost(target)
	run._check_wire(DT)
	expect(before > 0 and lost(target) == before, "Live Wire goes off once on release")
	clear_enemies()
	finished += 1

func test_combos() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	var p := game.player
	hold(Vector3(0, 30, 40))
	# Shot bonuses arm, multiply and are spent by one shot.
	give("whiplash")
	give("trick_shot")
	give("last_call")
	expect(scale_now() == 1.0, "nothing is loaded yet")
	p.hook.timed_release = true
	run.after_move(false, DT)
	p.hook.timed_release = false
	expect(run.whip and scale_now() >= 2.0, "Whiplash doubles the next shot")
	expect(run.whip_shots == ceili(game.weapon.capacity / run.WHIP_SHARE), "and a few after it")
	while run.whip_shots > 0:
		run.shot_fired()
	run.momentum.reset()
	run.hot_rounds = 0
	expect(scale_now() == 1.0, "and no more")
	game.weapon._magazines[0] = 0
	p.slide_gain = 2.0
	run._check_trick()
	p.slide_gain = 0.0
	run.momentum.reset()
	expect(run.hot_rounds == 14 and is_equal_approx(scale_now(), 1.35), "trick rounds hit harder")
	game.weapon._magazines[0] = 7
	expect(is_equal_approx(scale_now(), 1.35 * 1.8), "Last Call multiplies with them")
	expect(run.loaded().contains("14"), "the HUD counts them")

	# Wall kicks.
	await quiet_run()
	clear_enemies()
	give("wall_tax")
	give("rebound")
	hold(Vector3(12, 20, 40))
	var near := spawn("WEAVER", Vector3(12, 20, 34))
	await step()
	near.position = Vector3(12, 20, 34)
	p.jump_number = p.Jump.WALL
	for i in 7:
		run._check_kicks(DT)
	expect(run.kicks == run.MAX_KICKS and is_equal_approx(scale_now(), 2.25), "Wall Tax stacks to five")
	expect(near.hp < near.maximum, "Rebound shocks nearby enemies")
	p.jump_number = p.Jump.NONE
	clear_enemies()

	# A chain of deaths travels, repeats with Aftershock, and always ends.
	await quiet_run()
	clear_enemies()
	give("chain_reaction")
	give("aftershock")
	give("static_charge")
	give("clean_getaway")
	hold(Vector3(0, 40, 60))
	var crowd: Array[Enemy] = []
	for i in 12:
		var each := spawn("SKITTERER", Vector3(i * 4.0 - 22.0, 0.02, 0))
		each.hp = 30
		crowd.append(each)
	var large := spawn("WARDEN", Vector3(-22, 0.02, 4))
	await physics_frame
	p.dash_ready = false
	var shot := shot_at(crowd[0], 100.0, false)
	var victim: Target = crowd[0]
	shot.hits[victim].lethal = victim.damage(100)
	run.after_shot(shot)
	expect(p.dash_ready, "Clean Getaway returns the dash")
	for i in 200:
		run._budget = run.STRIKES_PER_TICK
		run._run_blasts(DT)
	var dead := crowd.filter(func(each: Enemy) -> bool: return each.hp <= 0).size()
	expect(dead >= 4 and dead < 12, "a chain spreads but is capped (%d of 12)" % dead)
	expect(run._blasts.is_empty(), "and burns out")
	expect(large.hp < large.maximum and run._charged.has(large), "blasts leave survivors charged")
	var before := large.hp
	run.after_shot(shot_at(large, 100.0, false))
	expect(before - large.hp == 60 and not run._charged.has(large), "a shot sets the charge off once (%d)" % (before - large.hp))
	# The budget holds even if everything goes off together.
	run._budget = 5
	before = large.hp
	for i in 20:
		run.strike(large, 1.0, Vector3.ZERO)
	expect(before - large.hp == 5, "strikes per tick are limited")
	clear_enemies()

	# Speed and the grapple line.
	await quiet_run()
	clear_enemies()
	give("sonic_boom")
	give("live_wire")
	hold(Vector3(0, 30, 40))
	near = spawn("WEAVER", Vector3(0, 30, 35))
	await physics_frame
	p.velocity = Vector3(0, 0, -36)
	run._check_boom(DT)
	var hurt := near.maximum - near.hp
	expect(hurt > 0, "Sonic Boom breaks at speed")
	run._check_boom(DT)
	expect(near.maximum - near.hp == hurt, "and not again while cruising")
	p.velocity = Vector3.ZERO
	for i in 90:
		var cmd := Command.new()
		cmd.hook = true
		cmd.hook_pressed = i == 0
		p.position = Vector3(0, 12, 0)
		p.velocity = Vector3.ZERO
		game.cam.yaw = 0.0
		game.cam.pitch = 0.9
		near.position = Vector3(0, 19, -1)
		near.hp = near.maximum
		await step(cmd)
		if near.hp < near.maximum:
			break
	expect(p.hook.active and near.hp < near.maximum, "Live Wire shocks along the line")
	clear_enemies()
	finished += 1

func test_salvage() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	await pick()
	game.wave_spawner.cargo = game.run._salvage(1)
	game.wave_spawner.preparation_left = 0.0
	await step()
	game.wave_spawner._send(["STRIDER"], 1)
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
	for field in ["hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown", "air_dash_rest"]:
		expect(game.motion.get(field) == base.get(field), "%s restored in Free Practice" % field)
	expect(game.weapon.capacities == Weapon.CAPACITY and game.weapon.ammo == 30, "magazines restored")
	expect(game.player.max_health == 100 and game.player.health == 100 and game.player.extra_dashes == 0, "player restored")
	expect(game.tune.swing_reach == Practice.Defaults.swing_reach, "grapple reach restored")
	expect(not game.weapon.carbine_falloff and game.weapon.damage_scale == 1.0, "carbine range and damage restored")
	expect(game.run == null and not game.screen.visible, "run released")
	finished += 1

# Air dashes rest after use. A kick off a machine gives one back at once, and a
# grapple strike finishes small machines and cracks the large ones.
func test_kicks() -> void:
	var p := game.player
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 6, 20))
	var dash := Command.new()
	dash.move = Vector2(0, -1)
	dash.dash_pressed = true
	await step(dash)
	expect(p.dash_started and not p.dash_ready, "an air dash is spent")
	p.position.y = 0.05
	p.velocity = Vector3.ZERO
	for i in 60:
		await step()
	expect(p.is_on_floor() and not p.dash_ready, "landing does not give it straight back")
	for i in 200:
		await step()
	expect(p.dash_ready, "but a rest on the ground does")
	for kind: String in ["SKITTERER", "WEAVER", "STRIDER", "KESTREL", "WARDEN"]:
		clear_enemies()
		# Let the last jump press run out.
		for i in 40:
			await step()
		game.run.momentum.reset()
		var flying := kind in ["WEAVER", "KESTREL"]
		var machine := spawn(kind, Vector3(0, 9 if flying else 0.02, 0))
		machine.dormant = true
		var tall := machine.marker_height
		var side := Vector3(tall * 0.5 + 0.8, 0, 0)
		hold(machine.position + side + Vector3.UP * (0.0 if flying else maxf(1.5, tall * 0.4)))
		p._kick_rest = 0.0
		await step()
		p._grace = 0.0
		p.dash_ready = false
		p.hook.strike_ready = false
		var jump := Command.new()
		jump.jump = true
		jump.jump_held = true
		jump.move = Vector2(1, 0)
		await step(jump)
		expect(p.kicked == machine and p.jump_number == p.Jump.WALL, "kicks off a " + kind)
		expect(p.dash_ready and p.velocity.y > 5.0 and p.velocity.length() > 18.0, "which launches and gives a dash back (%s)" % p.velocity)
		expect(machine.hp < machine.maximum and p.hook.strike_ready, "hurts it and earns a strike")
		await step()
		await step(jump)
		expect(p.kicked != machine, "but not twice in a row")
	for kind: String in ["SKITTERER", "STRIDER"]:
		clear_enemies()
		hold(Vector3(0, 10, 24))
		p.hook.ready_strike()
		var target := spawn(kind, Vector3(0, 0.02, 0))
		target.dormant = true
		expect(await grapple_into(target) > 0, "reaches a " + kind)
		if target.is_fodder:
			expect(target.hp <= 0, "a strike finishes anything small")
		else:
			expect(target.hp > 0 and target.cracked > 2.0, "and cracks what is not")
			var before := target.hp
			target.damage(100)
			expect(before - target.hp == 150, "so everything hurts it more")
			for i in 400:
				await step()
			expect(target.cracked == 0.0, "for a while")
	finished += 1
