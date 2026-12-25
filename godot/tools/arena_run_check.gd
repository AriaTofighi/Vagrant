extends SceneTree

# Headless checks for a run: air attacks, tricks, the upgrades every weapon can
# take, losing and cleaning up afterwards. Levels, evolutions and
# the class are in build_check.gd, and each gun's upgrades in gun_check.gd.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const DT := 1.0 / 120.0
# Each test runs to completion, so a script error cannot look like a pass.
const TESTS := ["seeds", "air_attacks", "tricks", "loadout", "falloff", "weapon_lock", "passives", "survival", "triggers", "shots", "criticals", "exploits", "dives", "removed", "chains",
	"loss", "cleanup", "dash_rest"]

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

# A fresh run with no wave to interfere.
func quiet_run() -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	game.wave_spawner.stop()
	game.wave_spawner.preparation_left = 0.0
	game.run._arrival.clear()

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

# An enemy can leave in the middle of an attack. Nothing may keep hold of it.
func test_removed() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	for i in 3:
		var enemy := spawn("STRIDER", Vector3(6 * i, 0.02, 0))
		game.director._active[enemy] = "TEST"
		for tracked: Dictionary in [run._charged, run._burning, run._links]:
			tracked[enemy] = 5.0
		run.passive.mark(enemy)
		run._fees[enemy] = Vector2.ONE
		run.boss = enemy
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
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	var seen: Array = []
	for value in [11, 11, 12, 13]:
		game.run_seed = value
		game.reset()
		await physics_frame
		game.wave_spawner.stop()
		game.wave_spawner.earned = 200
		await step()
		game.run._owe_offer(DT * 0.5)
		await step()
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
	run._trick_done("dive")
	expect(w.ammo == 9 and not w.reloading, "first trick loads 30%% and cancels the reload (%d)" % w.ammo)
	run._trick_done("dive")
	expect(run.chain == 1, "repeating a trick does not extend the chain")
	w._magazines[0] = 0
	run._trick_done("skim")
	expect(run.chain == 2 and w.ammo == 14, "a different trick chains for more (%d)" % w.ammo)
	w._magazines[0] = 29
	run._trick_done("skim")
	expect(w.ammo == 30, "never overfills")
	for i in 310:
		await step()
	expect(run.chain == 0, "the chain expires")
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

	var far := spawn("WEAVER", Vector3(0, 10, -60))
	# A burst of high damage can only refund part of the current hover.
	game.player.mode = game.player.Mode.HOVER
	game.player.hover_charge = .4
	run.after_move(.5)
	for i in 2:
		game.reward_hits(shot_at(far, 2000.0, false))
	var expected := .4 + game.motion.hover_drain_rate * .5 * .6
	expect(is_equal_approx(game.player.hover_charge, expected), "hover hits share 60% of the charge spent")
	run.after_move(.5)
	game.player.mode = game.player.Mode.AIR
	run.after_move(DT)
	expect(run.claim_hover(1.0) == 0.0, "unused refunds end with the hover")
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
	game.weapon.load_shot(game.tune).strike(impact)
	return impact.damage

func test_falloff() -> void:
	await quiet_run()
	clear_enemies()
	spawn("WEAVER", Vector3(0, 10, 0))
	expect(is_equal_approx(carbine_damage(30.0), 28.0), "full carbine damage inside 38 m")
	expect(is_equal_approx(carbine_damage(90.0), 11.2), "40% carbine damage beyond 72 m")
	game.weapon.carbine_falloff = false
	expect(is_equal_approx(carbine_damage(90.0), 28.0), "no falloff outside a run")
	clear_enemies()
	finished += 1

func test_loss() -> void:
	await quiet_run()
	give("reinforced_core")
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
	for id: String in Build.UPGRADES:
		give(id)
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	var base := Practice.Motion.new()
	for field in ["run_speed", "sprint_speed", "acceleration", "brake", "hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown", "air_dash_rest"]:
		expect(game.motion.get(field) == base.get(field), "%s restored in Free Practice" % field)
	expect(game.weapon.capacities == Weapon.CAPACITY and game.weapon.ammo == 30, "magazines restored")
	expect(game.player.max_health == 100 and game.player.health == 100 and game.player.extra_dashes == 0, "player restored")
	expect(not game.weapon.carbine_falloff and game.weapon.damage_scale == 1.0, "carbine range and damage restored")
	expect(game.run == null and not game.screen.visible, "run released")
	finished += 1

# Air dashes rest after use, and jumping beside a machine does nothing.
func test_dash_rest() -> void:
	var p := game.player
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 6, 20))
	await step()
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
	for kind: String in ["SKITTERER", "STRIDER", "WARDEN"]:
		clear_enemies()
		var machine := spawn(kind, Vector3(0, 0.02, 0))
		machine.dormant = true
		var tall := machine.marker_height
		for i in 40:
			await step()
		hold(machine.position + Vector3(tall * 0.5 + 0.8, maxf(1.5, tall * 0.4), 0))
		await step()
		p._grace = 0.0
		p.dash_ready = false
		var jump := Command.new()
		jump.jump = true
		jump.jump_held = true
		await step(jump)
		expect(p.jump_number == p.Jump.NONE and not p.dash_ready and machine.hp == machine.maximum, "no kicking off a " + kind)
	finished += 1

func shot_at(victim: Enemy, raw: float, core := false, critical := false) -> Weapon.Shot:
	var shot := Weapon.Shot.new()
	shot.eye = game.player.chest()
	shot.heading = Vector3.FORWARD
	var damage := Weapon.Damage.new()
	damage.raw = raw
	damage.critical = critical
	damage.counts[Weapon.Zone.CORE if core else Weapon.Zone.BODY] = 1
	shot.hits[victim as Target] = damage
	return shot

# A shot that lands, with every bonus against the enemy it hits.
func land(victim: Enemy, raw: float, core := false) -> int:
	var before := victim.hp
	var shot := shot_at(victim, raw, core)
	game.run.before_damage(shot)
	game.weapon.apply_damage(shot)
	var dealt := before - victim.hp
	game.run.after_shot(shot)
	return dealt

func scale_now() -> float:
	game.run.before_shot()
	return game.weapon.damage_scale

func haste_now() -> float:
	game.run.before_move()
	return game.weapon.haste

func give_top(id: String) -> void:
	for i in Build.top_level(id):
		give(id)

func bare() -> void:
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 30, 40))
	game.player.jump_number = game.player.Jump.NONE

func lost(enemy: Enemy) -> int:
	return enemy.maximum - enemy.hp

# Machines to hit, that stay where they are put.
func still(kind: String, at: Vector3) -> Enemy:
	var enemy := spawn(kind, at)
	enemy.dormant = true
	enemy.maximum = 100000
	enemy.hp = enemy.maximum
	return enemy

func test_loadout() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	var p := game.player
	hold(Vector3(0, 0.02, 0))
	p.health = 50
	spawn("STRIDER", Vector3(0, 0.02, -6)).dormant = true
	run._enemy_defeated(game.enemies.back())
	clear_enemies()
	for i in 240:
		await step()
	expect(p.health == 50 + run.LARGE_SCRAP, "each piece of scrap restores one point")
	run._mend(100)
	expect(p.health == p.max_health and p.overflow == 0, "scrap cannot overheal")
	give("thick_coat")
	run._mend(100)
	expect(p.overflow == 25, "Overflow turns it into a shield (%d)" % p.overflow)
	give("high_caliber")
	give("rapid_fire")
	expect(is_equal_approx(haste_now(), 1.15) and is_equal_approx(scale_now(), 1.2), "faster and stronger")
	give("slipstream")
	give("kinetic_plating")
	var near := p.position + Vector3(1.2, 1.0, -0.1)
	p.velocity = Vector3.ZERO
	game.projectiles.fire_bolt(near, Vector3.BACK * 30.0)
	game.projectiles.tick(DT, game.players)
	expect(p.plating == 0 and is_equal_approx(haste_now(), 1.15), "standing near a passing bolt gives no bonus")
	p.velocity = Vector3.LEFT * 4.0
	game.projectiles.fire_bolt(near, Vector3.BACK * 30.0)
	game.projectiles.tick(DT, game.players)
	game.projectiles.clear()
	expect(p.plating == 14, "a close dodge grants plating")
	expect(is_equal_approx(haste_now(), 1.35), "a close dodge adds 20 percent fire rate")
	for i in 241:
		await step()
	expect(is_equal_approx(haste_now(), 1.15), "the dodge bonus ends after two seconds")
	finished += 1

func test_passives() -> void:
	await quiet_run()
	var p := game.player
	var base := game.motion.air_dash_rest
	var run_speed := game.motion.run_speed
	give("reinforced_core")
	give("reinforced_core")
	expect(p.max_health == 140 and p.health == 140, "Reinforced Core stacks and heals its share")
	give("expanded_memory")
	expect(str(game.weapon.capacities) == "[39, 10, 16, 10]", "Expanded Memory enlarges every magazine %s" % [game.weapon.capacities])
	give("fast_recovery")
	expect(is_equal_approx(game.motion.air_dash_rest, base * 0.8), "Quickstep shortens dashes' rest")
	for pace: float in [1.12, 1.22, 1.31, 1.40]:
		give("quick_step")
		expect(is_equal_approx(game.motion.run_speed, run_speed * pace), "Lightweight at %.2f" % pace)
	give("fast_hands")
	expect(game.weapon.handling == 1.25, "Fast Hands speeds up reloads")
	give("padding")
	p.protection = 0.0
	game.hurt(p, 100, "STRIDER")
	expect(p.health == 48, "Armour Plating takes its share (%d)" % p.health)
	give_top("low_gravity")
	expect(p.extra_jumps == 1, "Low Gravity ends with a second jump")
	for i in 60:
		hold(Vector3(0, 30, 0))
		await step()
	var jumps := 0
	for i in 120:
		var cmd := Command.new()
		cmd.jump = i % 40 == 5
		cmd.jump_held = cmd.jump
		var had := p._jumps_left
		await step(cmd)
		jumps += int(p.jump_number == p.Jump.AIR and p._jumps_left < had)
	expect(jumps == 1, "and it is one jump in the air (%d)" % jumps)
	finished += 1

func test_survival() -> void:
	var p := game.player
	await bare()
	var run := game.run
	give("last_stand")
	expect(is_equal_approx(scale_now(), 1.0), "Last Stand gives nothing at full health")
	p.health = 50
	expect(is_equal_approx(scale_now(), 1.15), "half of it at half health")
	give("last_stand")
	give("last_stand")
	p.health = 30
	expect(is_equal_approx(haste_now(), 1.25), "and speed near death")
	give("regeneration")
	p.health = 50
	run._unhurt_for = 0.0
	for i in 470:
		run._advance_effects(DT)
	expect(p.health == 50, "Regeneration waits")
	for i in 280:
		run._advance_effects(DT)
	expect(p.health == 52, "then heals each second (%d)" % p.health)
	give("vampirism")
	var target := still("WARDEN", Vector3(0, 29, 30))
	for i in 20:
		land(target, 300.0)
	expect(p.health == 55, "Vampirism is limited (%d)" % p.health)
	# Plating.
	await bare()
	run = game.run
	give_top("kinetic_plating")
	target = still("WEAVER", Vector3(0, 30, 36))
	run.near_miss()
	expect(p.plating == 30, "plating")
	p.protection = 0.0
	p.take_damage(40)
	expect(p.health == 90, "takes the hit first")
	run.after_move(DT)
	run.after_move(DT)
	expect(lost(target) > 0, "and explodes when it breaks")
	run.near_miss()
	expect(p.plating == 0, "not twice in a row")
	var before := lost(target)
	run._cooldowns.clear()
	run.near_miss()
	p.plating_left = DT * 1.5
	for i in 4:
		run.after_move(DT)
	expect(lost(target) == before and p.plating == 0, "but not when it runs out")
	clear_enemies()
	finished += 1

func test_triggers() -> void:
	var p := game.player
	await bare()
	var run := game.run
	give("air_miles")
	run._air_left = 0.4
	expect(is_equal_approx(scale_now(), 1.15), "Air Supremacy pays in the air")
	run._air_left = 0.0
	expect(is_equal_approx(scale_now(), 1.0), "and stops on the ground")
	give("momentum")
	p.velocity = Vector3(0, 0, -20)
	for i in 400:
		p.velocity = Vector3(0, 0, -20)
		run.after_move(DT)
	expect(is_equal_approx(haste_now(), 1.10), "Momentum builds")
	var quick := game.motion.run_speed
	p.velocity = Vector3.ZERO
	for i in 130:
		run.after_move(DT)
	expect(is_equal_approx(haste_now(), 1.0) and game.motion.run_speed < quick, "and goes")
	# A dash pays for reloading, and a kill pays for the dash.
	await bare()
	run = game.run
	give("tactical_reload")
	give("clean_getaway")
	game.weapon._magazines[0] = 0
	p.dash_ready = true
	var cmd := Command.new()
	cmd.dash_pressed = true
	await step(cmd)
	expect(p.dash_started and game.weapon.ammo == 4, "Tactical Reload loads on a dash (%d)" % game.weapon.ammo)
	var target := still("WARDEN", p.position + Vector3(3, -1, 0))
	expect(not p.dash_ready, "spent")
	run._destroyed(target, 0)
	expect(p.dash_ready, "Perfect Execution brings the dash back")
	p.dash_ready = false
	run._destroyed(target, 0)
	expect(not p.dash_ready, "once for each dash")
	# Landings.
	await bare()
	run = game.run
	give("hard_landing")
	run.air_time = 0.5
	p.landing_speed = 5.0
	run.after_move(DT)
	expect(run.upgrade_recharge("hard_landing") == 0.0, "landing on empty ground saves the pulse")
	game.projectiles.fire_bolt(p.chest() + Vector3.RIGHT * 5, Vector3.LEFT)
	game.projectiles.fire_bolt(p.chest() + Vector3.RIGHT * 7, Vector3.LEFT)
	run.air_time = 0.05
	p.landing_speed = 3.0
	run.after_move(DT)
	expect(game.projectiles.active_count() == 2, "so does a small step")
	run.air_time = 0.5
	p.landing_speed = 5.0
	run.after_move(DT)
	expect(game.projectiles.active_count() == 1, "a jump clears only nearby bolts")
	game.projectiles.clear()
	# Crowds.
	await bare()
	run = game.run
	give_top("sonic_boom")
	target = still("WARDEN", Vector3(0, 29, 36))
	target.dormant = false
	run.after_move(DT)
	expect(lost(target) == 0, "one enemy cannot waste Sonic Boom")
	still("WARDEN", Vector3(2, 29, 36)).dormant = false
	run.after_move(DT)
	var before := lost(target)
	run.after_move(1.5)
	expect(before > 0 and lost(target) == before, "Sonic Boom waits for recharge")
	run.after_move(1.1)
	expect(lost(target) > before, "and repeats")
	# The wall.
	await bare()
	run = game.run
	give("wall_runner")
	p.jump_number = p.Jump.WALL
	run.after_move(DT)
	p.jump_number = p.Jump.NONE
	expect(is_equal_approx(scale_now(), 1.25), "Wall Runner pays after a wall jump")
	clear_enemies()
	finished += 1

func test_shots() -> void:
	await bare()
	var run := game.run
	var first := still("WARDEN", Vector3(0, 28, 30))
	var other := still("WEAVER", Vector3(5, 30, 30))
	await physics_frame
	give("bank_shot")
	land(first, 100.0)
	expect(lost(other) == 35 and lost(first) == 100, "Ricochet bounces once")
	give("bank_shot")
	give("bank_shot")
	land(first, 100.0)
	expect(lost(other) == 80 and lost(first) == 245, "and comes back at the end (%d, %d)" % [lost(other), lost(first)])
	await bare()
	run = game.run
	first = still("WARDEN", Vector3(0, 28, 30))
	other = still("WEAVER", Vector3(5, 30, 30))
	await physics_frame
	give("live_wire")
	run._luck.seed = 1
	land(first, 10.0, true)
	expect(lost(other) == 40, "a core hit shocks others (%d)" % lost(other))
	land(first, 10.0, true)
	expect(lost(other) == 40, "but not again at once")
	await bare()
	run = game.run
	first = still("WARDEN", Vector3(0, 28, 0))
	give("accelerator")
	expect(land(first, 100.0) in [124, 125], "Accelerator pays at 40 m")
	give("feedback_loop")
	await bare()
	run = game.run
	first = still("WARDEN", Vector3(0, 28, 36))
	give("wall_tax")
	var close := land(first, 100.0)
	expect(close > 110 and close <= 120, "Point Blank pays up close (%d)" % close)
	await bare()
	first = still("WARDEN", Vector3(0, 28, 0))
	give("feedback_loop")
	var dealt: Array[int] = []
	for i in 11:
		dealt.append(land(first, 100.0))
	expect(dealt[0] == 100 and dealt[1] == 104 and dealt[8] == 132 and dealt[10] == 132, "Feedback Loop grows to its limit %s" % [dealt])
	expect(land(still("WARDEN", Vector3(9, 28, 0)), 100.0) == 100, "and starts over on another enemy")
	# Extra projectiles.
	await bare()
	run = game.run
	give_top("multithreading")
	var shot := game.weapon.load_shot(game.tune)
	shot.impacts.append(Weapon.Impact.new())
	var more := run.shot_fired(shot)
	expect(more.size() == 1 and is_equal_approx(more[0].scale, shot.scale * 0.65), "every shot brings another")
	first = still("WARDEN", Vector3(0, 28, 0))
	var hits := run.shots_hit
	more[0].hits[first as Target] = shot_at(first, 50.0).hits[first as Target]
	run.after_shot(more[0])
	expect(run.shots_hit == hits, "that does not count as a hit of its own")
	give("compressed_magazine")
	expect(is_equal_approx(scale_now(), 1.4) and game.weapon.capacity in [22, 23], "Compressed Magazine")
	expect(not run.build.eligible("expanded_memory"), "rules out Expanded Memory")
	clear_enemies()
	finished += 1

func test_criticals() -> void:
	await bare()
	var run := game.run
	run._luck.seed = 9
	var target := still("WARDEN", Vector3(0, 28, 0))
	give_top("precision")
	var many := 0
	for i in 400:
		many += int(land(target, 100.0) > 100)
	expect(many > 120 and many < 200, "about two in five are critical (%d of 400)" % many)
	many = 0
	for i in 200:
		many += int(land(target, 100.0, true) > 100)
	expect(many > 140, "and four in five on a core (%d of 200)" % many)
	give("fatal_error")
	var best := 0
	for i in 30:
		best = maxi(best, land(target, 100.0))
	expect(best == 190, "a critical hit deals 50 percent more, and Fatal Error adds 40 (%d)" % best)
	give("interrupt")
	run.exploit.use()
	var left: float = run.exploit.rest
	run.after_shot(shot_at(target, 100.0, false, true))
	run.after_shot(shot_at(target, 100.0, false, true))
	expect(is_equal_approx(left - run.exploit.rest, 0.25), "Interrupt pays once in a quarter second")
	give_top("critical_failure")
	var small := still("SKITTERER", Vector3(3, 28, 0))
	for i in 40:
		run.after_shot(shot_at(small, 1.0, false, true))
	expect(small.seized > 0.0, "Critical Failure stuns")
	clear_enemies()
	finished += 1

# What the Exploit gives to everything else, and the other way round.
func test_exploits() -> void:
	await bare()
	var run := game.run
	var p := game.player
	var target := still("WARDEN", Vector3(0, 29, 36))
	run.exploit_hit(target, 100.0, Vector3.ZERO)
	expect(lost(target) == 100, "a plain hit")
	for id in ["amplification", "circuit_breaker"]:
		give(id)
	run.exploit_hit(target, 100.0, Vector3.ZERO)
	expect(absi(lost(target) - 100 - 162) <= 1, "Amplification and Circuit Breaker multiply (%d)" % (lost(target) - 100))
	give("raw_power")
	expect(is_equal_approx(run.exploit_power(), 1.25 * 1.12), "Raw Power counts for everything")
	give("power_surge")
	give("cold_boot")
	give("kinetic_battery")
	game.weapon._magazines[0] = 0
	run._battery = 60.0
	expect(is_equal_approx(run.battery(), 0.5), "Kinetic Battery is half full")
	run.exploit.refill()
	run.use_exploit()
	expect(run.battery() == 0.0 and game.weapon.ammo == 15, "Cold Boot loads half (%d)" % game.weapon.ammo)
	expect(is_equal_approx(scale_now(), 1.4 * 1.12), "Power Surge loads the next shots")
	for i in 5:
		var shot := game.weapon.load_shot(game.tune)
		shot.impacts.append(Weapon.Impact.new())
		run.shot_fired(shot)
	expect(is_equal_approx(scale_now(), 1.12), "five of them")
	# Kills bring it back, with a limit.
	give_top("kill_switch")
	var left: float = run.exploit.rest
	for i in 10:
		run._destroyed(target, 0)
	expect(is_equal_approx(left - run.exploit.rest, 1.2), "Kill Switch is limited (%.2f)" % (left - run.exploit.rest))
	# Harvest, both sides of Crossfire, freezing and fields.
	await bare()
	run = game.run
	give("energy_harvest")
	give("crossfire")
	give("residual_energy")
	p.health = 40
	for i in 12:
		still("SKITTERER", Vector3(-6 + i, 29, 36))
	target = still("WARDEN", Vector3(0, 29, 32))
	await physics_frame
	hold(Vector3(0, 30, 40))
	run.use_exploit()
	for i in 40:
		hold(Vector3(0, 30, 40))
		await step()
	expect(p.health == 52, "Energy Harvest stops at its limit (%d)" % p.health)
	expect(not run._pools.is_empty(), "Residual Energy stays")
	run._pools.clear()
	var before := lost(target)
	land(target, 10.0)
	run._run_blasts(DT)
	expect(lost(target) - before > 60, "Crossfire needs both (%d)" % (lost(target) - before))
	before = lost(target)
	land(target, 10.0)
	run._run_blasts(DT)
	expect(lost(target) - before == 11, "every time, with 10 percent more against a marked enemy")
	give("reinforced_core")
	give("heavy_computing")
	expect(is_equal_approx(run.exploit_power(), 1.10), "Heavy Computing turns health into power (%.2f)" % run.exploit_power())
	give("quick_step")
	give("kinetic_conversion")
	expect(is_equal_approx(scale_now(), 1.09), "Kinetic Conversion turns speed into damage (%.2f)" % scale_now())
	clear_enemies()
	finished += 1

# A chain of deaths travels, repeats with Aftershock, and always ends.
func test_chains() -> void:
	await bare()
	var run := game.run
	give_top("chain_reaction")
	var target := still("SKITTERER", Vector3(0, 0.02, 0))
	var small := still("SKITTERER", Vector3(9, 0.02, 0))
	await physics_frame
	target.damage(target.hp)
	run._destroyed(target, 0)
	expect(small._shove.x < -10.0, "Chain Reaction drags others in (%.0f)" % small._shove.x)
	await quiet_run()
	clear_enemies()
	run = game.run
	give("chain_reaction")
	give("aftershock")
	give("static_charge")
	hold(Vector3(0, 40, 60))
	var crowd: Array[Enemy] = []
	for i in 12:
		var each := spawn("SKITTERER", Vector3(i * 4.0 - 22.0, 0.02, 0))
		each.hp = 30
		crowd.append(each)
	var large := still("WARDEN", Vector3(-22, 0.02, 4))
	await physics_frame
	land(crowd[0], 100.0)
	for i in 200:
		run._budget = run.STRIKES_PER_TICK
		run._run_blasts(DT)
	var dead := crowd.filter(func(each: Enemy) -> bool: return each.hp <= 0).size()
	expect(dead >= 4 and dead < 12, "a chain spreads but is capped (%d of 12)" % dead)
	expect(run._blasts.is_empty(), "and burns out")
	expect(lost(large) > 0 and run._charged.has(large), "blasts leave survivors charged")
	expect(land(large, 100.0) == 140 and not run._charged.has(large), "a shot sets the charge off once")
	# The budget holds even if everything goes off together.
	run._budget = 5
	var before := large.hp
	for i in 20:
		run.strike(large, 1.0, Vector3.ZERO)
	expect(before - large.hp == 5, "strikes per tick are limited")
	clear_enemies()
	finished += 1
