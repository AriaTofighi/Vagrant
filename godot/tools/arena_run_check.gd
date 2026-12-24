extends SceneTree

# Headless checks for a run: air attacks, tricks, every upgrade and
# piece of salvage, The Constable, losing and cleaning up afterwards.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const Constable = preload("res://combat/enemies/constable.gd")
const DT := 1.0 / 120.0
# Each test runs to completion, so a script error cannot look like a pass.
const TESTS := ["offers", "seeds", "air_attacks", "tricks", "loadout", "falloff", "weapon_lock", "passives", "survival", "triggers", "shots", "levels", "top_levels", "dives", "grapple", "removed", "combos", "salvage",
	"constable", "loss", "cleanup", "strikes"]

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
		var enemy := spawn(kind, Vector3(0, 14 if kind == "WEAVER" else 0.02, -4))
		enemy.dormant = true
		hold(Vector3(0, 12, 26))
		p.dash_ready = false
		game._combat_active = false
		var at := await grapple_into(enemy)
		expect(at > 0 and at * DT < 1.0, "a grapple reaches a %s quickly (%d steps)" % [kind, at])
		expect(enemy.hp < enemy.maximum and p.dash_ready and p.velocity.y > 5.0, "and strikes it, gives back a dash and throws you up")
		expect(p.hook.struck == enemy and not p.hook.deployed and p.hook.cooldown_left == 6.0, "a strike starts the full cooldown")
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
	expect(p.hook.cooldown_left == 0.0, "though it clears the cooldown")
	p.hook.cooldown_left = 6.0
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
	expect(p.hook.strike_ready and is_equal_approx(p.hook.cooldown_left, 5.5), "a gun kill restores the strike but leaves the cooldown")
	var retry := Command.new()
	retry.hook = true
	retry.hook_pressed = true
	for i in 659:
		await step(retry)
		retry.hook_pressed = false
	expect(is_equal_approx(p.hook.cooldown_left, DT) and not p.hook.deployed, "one step left after 719 steps")
	await step(retry)
	expect(p.hook.cooldown_left == 0.0 and not p.hook.deployed, "holding through the cooldown does not fire")
	hold(Vector3(0, 12, 26))
	expect(await grapple_into(second) > 0, "a new press works after six seconds")
	# The way in is open to harm.
	await quiet_run()
	clear_enemies()
	hold(Vector3(0, 12, 26))
	var far := spawn("WARDEN", Vector3(0, 0.02, -12))
	far.dormant = true
	p.protection = 0.0
	await grapple_into(far, 12)
	expect(p.hook.reeling and p.protection <= 0.0, "reeling in does not protect you")
	# Exit Plan no longer triggers on grapples.
	await quiet_run()
	clear_enemies()
	give_top("exit_plan")
	give("whiplash")
	hold(Vector3(0, 12, 26))
	var small := spawn("WEAVER", Vector3(0, 14, -4))
	expect(await grapple_into(small) > 0 and game.run.whip, "the strike readies Whiplash")
	expect(p.shield == 0 and p.hook.cooldown_left == 6.0, "a grapple alone does not trigger Exit Plan")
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
	give("air_miles")
	game.run._air_left = 0.4
	expect(is_equal_approx(scale_now(), 1.15), "Air Miles pays immediately on a short jump")
	give("air_miles")
	expect(is_equal_approx(scale_now(), 1.25), "Air Miles increases to 25 percent")
	game.run._air_left = 0.0
	expect(is_equal_approx(scale_now(), 1.0), "Air Miles ends after landing grace")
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
	expect(p.health == p.max_health, "scrap cannot overheal")
	give("high_caliber")
	give("opening_salvo")
	give("rapid_fire")
	run.before_move()
	expect(is_equal_approx(game.weapon.haste, 1.12) and is_equal_approx(scale_now(), 1.45), "a faster, stronger opening salvo")
	game.weapon._magazines[game.weapon.kind] = 10
	expect(is_equal_approx(scale_now(), 1.1), "High Caliber lasts the whole magazine")
	give("slipstream")
	give("kinetic_plating")
	var near := p.position + Vector3(1.2, 1.0, -0.1)
	p.velocity = Vector3.ZERO
	game.projectiles.fire_bolt(near, Vector3.BACK * 30.0)
	game.projectiles.tick(DT, game.players)
	run.before_move()
	expect(p.shield == 0 and is_equal_approx(game.weapon.haste, 1.12), "standing near a passing bolt gives no bonus")
	p.velocity = Vector3.LEFT * 4.0
	game.projectiles.fire_bolt(near, Vector3.BACK * 30.0)
	game.projectiles.tick(DT, game.players)
	game.projectiles.clear()
	run.before_move()
	expect(p.plating == 14, "a close dodge grants plating")
	expect(is_equal_approx(game.weapon.haste, 1.32), "a close dodge adds 20 percent fire rate")
	for i in 241:
		await step()
	expect(is_equal_approx(game.weapon.haste, 1.12), "the dodge bonus ends after two seconds")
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
	give("fresh_legs")
	expect(is_equal_approx(game.motion.ground_dash_cooldown, 0.65) and not game.run.build.salvage_pool().has("fresh_legs"), "Fresh Legs stops at 0.65 seconds")
	for pace: float in [1.09, 1.16, 1.23]:
		give("quick_step")
		expect(is_equal_approx(game.motion.run_speed, base.run_speed * pace) and is_equal_approx(game.motion.sprint_speed, base.sprint_speed * pace), "Quick Step speeds up strafing and sprinting")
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

func test_survival() -> void:
	var p := game.player
	for level in range(1, 4):
		await bare()
		game.wave_spawner.preparation_left = 0.0
		var run := game.run
		for i in level:
			give("exit_plan")
		if level == 2:
			give("thick_coat")
		var edge := roundi(p.max_health * 0.35)
		var reserve := 25 if level == 1 else 40
		p.health = edge + 1
		p.protection = 0.0
		game.hurt(p, 1, "WEAVER")
		expect(p.shield == 0 and p.health == edge, "exactly 35 percent is still safe")
		p.ground_dash_cooldown = 0.7
		p.dash_ready = false
		p.hook.cooldown_left = 4.0
		p.protection = 0.0
		game.hurt(p, 1, "WEAVER")
		expect(p.health == edge - 1 and p.shield == reserve, "Exit Plan protects after crossing 35 percent")
		expect((p.ground_dash_cooldown == 0.0) == (level == 3) and p.dash_ready == (level == 3), "only level three restores both dashes")
		expect(p.hook.cooldown_left == 4.0 and run.upgrade_recharge("exit_plan") == 1.0, "the grapple stays on cooldown")
		give("kinetic_plating")
		run.near_miss()
		p.protection = 0.0
		game.hurt(p, 10, "WEAVER")
		expect(p.plating == 4 and p.exit_shield == reserve, "temporary plating absorbs hits first")
		run.after_move(2.1)
		run.near_miss()
		expect(p.plating == 0 and p.shield == reserve, "plating expires and cannot refresh early")
		p.health = edge
		p.protection = 0.0
		game.hurt(p, reserve + 1, "WEAVER")
		expect(p.health == edge - 1 and p.shield == 0, "a second crossing during recharge gives no shield")
		run.after_move(17.9)
		p.protection = 0.0
		game.hurt(p, 1, "WEAVER")
		expect(p.shield == 0, "staying below the threshold cannot trigger Exit Plan again")
		p.health = edge
		p.protection = 0.0
		game.hurt(p, 1, "WEAVER")
		expect(p.shield == reserve, "after 20 seconds another crossing restores the shield")

	await bare()
	give("backdraft")
	give("clean_getaway")
	var target := spawn("WARDEN", p.position + Vector3(3, -1, 0))
	p.dash_started = true
	p.dash_grounded = true
	p.ground_dash_cooldown = 0.85
	game.run.after_move(DT)
	var damage := lost(target)
	expect(damage > 0, "Backdraft also works on the ground")
	game.run._destroyed(target, 0)
	game.run._destroyed(target, 0)
	expect(is_equal_approx(p.ground_dash_cooldown, 0.60), "only the first kill refunds ground dash time")
	p.dash_grounded = false
	game.run.after_move(DT)
	expect(lost(target) == damage, "switching to an air dash cannot bypass Backdraft recharge")
	p.dash_started = false
	await bare()
	give("hard_landing")
	game.run.air_time = 0.5
	p.landing_speed = 5.0
	game.run.after_move(DT)
	expect(game.run.upgrade_recharge("hard_landing") == 0.0, "landing on empty ground saves the pulse")
	game.projectiles.fire_bolt(p.chest() + Vector3.RIGHT * 5, Vector3.LEFT)
	game.projectiles.fire_bolt(p.chest() + Vector3.RIGHT * 7, Vector3.LEFT)
	game.run.air_time = 0.05
	p.landing_speed = 3.0
	game.run.after_move(DT)
	expect(game.projectiles.active_count() == 2, "a small step saves the landing pulse")
	game.run.air_time = 0.5
	p.landing_speed = 5.0
	game.run.after_move(DT)
	expect(game.projectiles.active_count() == 1, "a normal jump clears only nearby bolts")
	game.projectiles.fire_bolt(p.chest() + Vector3.RIGHT, Vector3.LEFT)
	game.run.after_move(1.0)
	expect(game.projectiles.active_count() == 2, "repeated jumps cannot clear every volley")
	game.run.after_move(3.0)
	expect(game.projectiles.active_count() == 1, "Hard Landing recharges in four seconds")
	clear_enemies()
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
	expect(p.shield == 14, "Kinetic Plating shields a fast slide (%d)" % p.shield)
	p.protection = 0.0
	p.take_damage(19)
	expect(p.health == 95 and p.shield == 0, "the shield absorbs damage first (%d)" % p.health)
	give("slipstream")
	p.hook.timed_release = true
	game.run.after_move(DT)
	game.run.before_move()
	expect(is_equal_approx(game.weapon.haste, 1.2), "Slipstream speeds up firing after a timed release")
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
	var expected := {"bank_shot": [35, 1], "split_round": [20, 2]}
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
	game.player.velocity = game.cam.aim.x * 4.0
	game.run.after_move(DT)
	expect(still == 1.0 and is_equal_approx(scale_now(), 1.12), "No Fixed Address rewards a small strafe")
	game.player.velocity = Vector3.DOWN * 38
	game.run.after_move(0.3)
	expect(is_equal_approx(scale_now(), 1.0), "falling does not count as strafing")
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
	expect(not build.supports("aftershock") and not build.supports("static_charge"), "no opening offers that require another upgrade")
	build.add("bank_shot")
	expect(build.supports("static_charge") and not build.supports("aftershock"), "a bounce can charge enemies but cannot echo")
	build.set_level("bank_shot", 0)
	build.add("marked")
	expect(build.supports("aftershock"), "Marked blasts can echo")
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
	p.velocity = game.cam.aim.x * 3.0
	run.after_move(DT)
	p.velocity = Vector3.ZERO
	run.after_move(0.2)
	expect(is_equal_approx(scale_now(), 1.32), "a reversal keeps the strafe bonus")
	await bare()
	give_top("slipstream")
	p.hook.timed_release = true
	run = game.run
	run.after_move(DT)
	p.hook.timed_release = false
	run.before_move()
	expect(game.weapon.free, "Slipstream shots are free")
	run.after_move(0.55)
	run.before_move()
	expect(not game.weapon.free, "until it ends")

	await bare()
	run = game.run
	give_top("kinetic_plating")
	var target := spawn("WEAVER", Vector3(0, 30, 36))
	await physics_frame
	p.plating = 22
	p.plating_left = 2.0
	run.after_move(DT)
	p.protection = 0.0
	p.take_damage(40)
	run.after_move(DT)
	run.after_move(DT)
	expect(lost(target) > 0, "Kinetic Plating explodes when it breaks")
	var before := lost(target)
	p.plating = 22
	p.plating_left = DT * 1.5
	for i in 4:
		run.after_move(DT)
	expect(lost(target) == before, "but not when it runs out")

	await bare()
	run = game.run
	give_top("sonic_boom")
	game.wave_spawner.preparation_left = 0.0
	target = spawn("WARDEN", Vector3(0, 29, 36))
	await physics_frame
	target.dormant = false
	run.after_move(DT)
	expect(lost(target) == 0, "one enemy cannot waste Sonic Boom")
	var partner := spawn("WARDEN", Vector3(2, 29, 36))
	partner.dormant = false
	run.after_move(DT)
	before = lost(target)
	run.after_move(1.5)
	expect(before > 0 and lost(target) == before, "Sonic Boom waits for recharge")
	run.after_move(1.0)
	expect(lost(target) > before, "Sonic Boom repeats against a crowd after 2.5 seconds")

	# Shots that go off when they hit, from a timed release or the last round.
	for id in ["whiplash", "last_call"]:
		await bare()
		run = game.run
		give_top(id)
		target = spawn("WARDEN", Vector3(0, 29, 30))
		var near := spawn("WEAVER", Vector3(3, 30, 30))
		await physics_frame
		run.whip = id == "whiplash"
		run._whip_first = run.whip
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
	run._rebound()
	p.jump_number = p.Jump.NONE
	expect(line.all(func(each: Enemy) -> bool: return lost(each) > 0), "Rebound jumps past the first three %s, budget %d" % [line.map(lost), run._budget])

	await bare()
	run = game.run
	give_top("wall_tax")
	expect(scale_now() == 1.0, "Foot Traffic needs a close enemy")
	target = spawn("WARDEN", p.position + Vector3(4, 0, 0))
	expect(is_equal_approx(scale_now(), 1.24), "Foot Traffic works without a wall")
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
	p.ground_dash_cooldown = 3.0
	target = spawn("WARDEN", Vector3(9, 0.02, 0))
	for i in 220:
		var dive := Command.new()
		dive.slide_pressed = i == 0
		dive.slide_held = i < 100
		target.position = Vector3(9, 0.02, 0)
		await step(dive)
		if p.dive_landed:
			break
	expect(lost(target) > 0 and p.ground_dash_cooldown > 0.0, "Hard Landing reaches 9 m without resetting dash")

	await bare()
	run = game.run
	give_top("chain_reaction")
	target = spawn("SKITTERER", Vector3(0, 0.02, 0))
	var small := spawn("SKITTERER", Vector3(9, 0.02, 0))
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
	expect(small.hp <= 0 and lost(side) == 20, "Split Round splits again from a kill (%d)" % lost(side))

	await bare()
	run = game.run
	give_top("bank_shot")
	target = spawn("WARDEN", Vector3(0, 28, 30))
	await physics_frame
	run.after_shot(shot_at(target, 100.0, false))
	expect(lost(target) == 0, "Bank Shot needs a second target to come back")
	var other := spawn("WEAVER", Vector3(5, 30, 30))
	await physics_frame
	run.after_shot(shot_at(target, 100.0, false))
	expect(lost(other) == 35 and lost(target) == 35, "Bank Shot returns at the same damage after a bounce")

	await bare()
	run = game.run
	give_top("dead_air")
	target = spawn("SKITTERER", Vector3(0, 0.02, 0))
	p.hover_charge = 0.2
	p.mode = p.Mode.HOVER
	run._destroyed(target, 0)
	p.mode = p.Mode.AIR
	expect(is_equal_approx(p.hover_charge, 0.4), "Dead Air restores 20 percent on a kill (%.2f)" % p.hover_charge)

	await bare()
	run = game.run
	give_top("live_wire")
	target = spawn("WARDEN", Vector3(0, 28, 30))
	await physics_frame
	run.after_shot(shot_at(target, 10.0, true))
	run._run_blasts(DT)
	before = lost(target)
	run.after_shot(shot_at(target, 10.0, true))
	run._run_blasts(DT)
	expect(before > 0 and lost(target) == before, "Live Wire blasts once during recharge")
	clear_enemies()
	finished += 1

func test_combos() -> void:
	await quiet_run()
	clear_enemies()
	var run := game.run
	var p := game.player
	hold(Vector3(0, 30, 40))
	# Temporary shot bonuses add together.
	give("whiplash")
	give("trick_shot")
	give("last_call")
	expect(scale_now() == 1.0, "nothing is loaded yet")
	p.hook.timed_release = true
	run.after_move(DT)
	p.hook.timed_release = false
	expect(run.whip and is_equal_approx(scale_now(), 1.35), "Whiplash boosts the next shot")
	expect(run.whip_shots == ceili(game.weapon.capacity / run.WHIP_SHARE), "and a few after it")
	while run.whip_shots > 0:
		run.shot_fired()
	run.hot_rounds = 0
	expect(scale_now() == 1.0, "and no more")
	game.weapon._magazines[0] = 0
	p.slide_gain = 2.0
	run._check_trick()
	p.slide_gain = 0.0
	expect(run.hot_rounds == 14 and is_equal_approx(scale_now(), 1.3), "trick rounds hit harder")
	game.weapon._magazines[0] = 7
	expect(is_equal_approx(scale_now(), 1.75), "Last Call adds to the trick bonus")
	expect(run.loaded().contains("14"), "the HUD counts them")

	# Both cards can pay off on flat ground.
	await quiet_run()
	clear_enemies()
	give("wall_tax")
	give("rebound")
	hold(Vector3(12, 20, 40))
	var near := spawn("WEAVER", Vector3(12, 20, 34))
	await physics_frame
	expect(is_equal_approx(scale_now(), 1.14), "Foot Traffic helps at close range")
	run.on_hurt(1, "WEAVER")
	expect(near.hp < near.maximum, "Rebound shocks nearby enemies on a hit")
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
	expect(before - large.hp == 40 and not run._charged.has(large), "a shot sets the charge off once (%d)" % (before - large.hp))
	# The budget holds even if everything goes off together.
	run._budget = 5
	before = large.hp
	for i in 20:
		run.strike(large, 1.0, Vector3.ZERO)
	expect(before - large.hp == 5, "strikes per tick are limited")
	clear_enemies()

	await bare()
	give("trick_shot")
	game.weapon._magazines[0] = 10
	run.near_miss()
	run.near_miss()
	expect(game.weapon.ammo == 14 and run.hot_rounds == 4, "a volley grants only one Trick Shot refund")
	give("live_wire")
	near = spawn("WARDEN", Vector3(0, 29, 35))
	var linked := spawn("WARDEN", Vector3(4, 29, 35))
	await physics_frame
	run.after_shot(shot_at(near, 10.0, false))
	expect(lost(linked) == 0, "Live Wire requires a core hit")
	run.after_shot(shot_at(near, 10.0, true))
	expect(lost(linked) > 0, "Live Wire jumps from a core hit")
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
	give_top("exit_plan")
	game.player.protection = 0.0
	game.hurt(game.player, 500, "STRIDER")
	expect(game.player.shield == 0, "Exit Plan cannot save a lethal hit")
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
	for field in ["run_speed", "sprint_speed", "acceleration", "brake", "hover_kill_bonus", "hover_damage_rate", "hover_move_rate", "hover_passive_rate", "hover_drain_rate", "slide_drag", "ground_dash_cooldown", "air_dash_rest"]:
		expect(game.motion.get(field) == base.get(field), "%s restored in Free Practice" % field)
	expect(game.weapon.capacities == Weapon.CAPACITY and game.weapon.ammo == 30, "magazines restored")
	expect(game.player.max_health == 100 and game.player.health == 100 and game.player.extra_dashes == 0, "player restored")
	expect(game.tune.swing_reach == Practice.Defaults.swing_reach, "grapple reach restored")
	expect(not game.weapon.carbine_falloff and game.weapon.damage_scale == 1.0, "carbine range and damage restored")
	expect(game.run == null and not game.screen.visible, "run released")
	finished += 1

# Air dashes rest after use. Jumping beside a machine does nothing, and a
# grapple strike finishes small machines and cracks the large ones.
func test_strikes() -> void:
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
	for kind: String in ["SKITTERER", "STRIDER"]:
		await quiet_run()
		clear_enemies()
		hold(Vector3(0, 10, 24))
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
