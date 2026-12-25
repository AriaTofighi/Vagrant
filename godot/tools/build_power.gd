extends SceneTree

# Damage per second of whole builds, to compare evolution choices. Headless:
#   godot --headless --fixed-fps 120 --path godot --script res://tools/build_power.gd -- Carbine 24 1/1/1/1,3/1/0/0 seeds=2
# Give weapons, a level, tiers as Weapon/Exploit/Movement/Passive, and how many
# random sets of upgrades to average. Aim is perfect, so compare the rows with
# each other and not with a player.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Levels = preload("res://run/levels.gd")
const Source = preload("res://combat/source.gd")
const DT := 1.0 / 120.0
const SECONDS := 10.0
# One Agent that cannot die, and a crowd that keeps coming.
const AGENT_HP := 10000000
const CROWD := "SSSSWSSSSTSSS"
const KINDS := {"S": "SKITTERER", "W": "WEAVER", "T": "STRIDER"}

var game: Practice
var guns: Array[String] = []
var mixes: Array[String] = ["0/0/0/0", "1/1/1/1", "3/1/0/0", "1/3/0/0", "1/0/3/0", "0/1/0/3", "2/2/0/0", "2/1/1/0"]
var level := 24
var seeds := 2
var tough := 1.0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg in Weapon.NAMES:
			guns.append(arg)
		elif arg.begins_with("seeds="):
			seeds = arg.trim_prefix("seeds=").to_int()
		elif arg.begins_with("tough="):
			tough = arg.trim_prefix("tough=").to_float()
		elif arg.contains("/"):
			mixes.assign(arg.split(","))
		else:
			level = arg.to_int()
	if guns.is_empty():
		guns.assign(Weapon.NAMES)
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	game.hud.set_process(false)
	await physics_frame
	for gun in guns:
		for mix in mixes:
			var single := 0.0
			var crowd := 0.0
			var kills := 0
			var share: Dictionary[int, float] = {}
			for i in seeds:
				var alone := await fight(gun, mix, i + 1, false)
				var many := await fight(gun, mix, i + 1, true)
				single += alone.dealt / SECONDS / seeds
				crowd += many.dealt / SECONDS / seeds
				kills += many.kills
				for kind: int in many.ledger:
					share[kind] = share.get(kind, 0.0) + many.ledger[kind]
			var total := 0.0
			for kind in share:
				total += share[kind]
			var kinds := share.keys()
			kinds.sort_custom(func(a: int, b: int) -> bool: return share[a] > share[b])
			var words := PackedStringArray()
			for kind: int in kinds.slice(0, 4):
				words.append("%s %d%%" % [Source.NAMES[kind], roundi(100.0 * share[kind] / maxf(1.0, total))])
			print("POWER %-8s L%-2d %s  agent %6d/s  crowd %6d/s  kills %4.1f  %s" % [gun, level, mix, roundi(single), roundi(crowd), float(kills) / seeds, ", ".join(words)])
	game.fx.audio.clear()
	quit()

func fight(gun: String, mix: String, value: int, many: bool) -> Dictionary:
	for enemy in game.enemies.duplicate():
		game.remove_enemy(enemy)
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.starting_weapon = Weapon.NAMES.find(gun) as Weapon.Kind
	game.reset()
	await physics_frame
	var run := game.run
	game.wave_spawner.stop()
	game.wave_spawner.preparation_left = 0.0
	run._arrival.clear()
	game.wave_spawner.earned = Levels.needed(level)
	run.experience.set_total(Levels.needed(level))
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	run._luck.seed = value
	for i in level - 1:
		var cards: Array[String] = run.build.offer(rng)
		if not cards.is_empty():
			run.build.add(cards[rng.randi_range(0, cards.size() - 1)])
	var tiers: Array = Array(mix.split("/")).map(func(tier: String) -> int: return tier.to_int())
	run.dev_tiers(tiers)
	run._changed()
	game.player.position = Vector3(0, 0.02, 20)
	var live: Array[Enemy] = []
	var health: Dictionary[Enemy, int] = {}
	if many:
		for i in CROWD.length():
			live.append(bring(KINDS[CROWD[i]], i, health))
	else:
		var agent := game._spawn_wave_enemy("ADMINISTRATOR", Vector3(0, 0.02, 4))
		agent.dormant = true
		agent.maximum = AGENT_HP
		agent.hp = AGENT_HP
		health[agent] = AGENT_HP
		live.append(agent)
	var dealt := 0.0
	var kills := 0
	for i in int(SECONDS / DT):
		var goal: Enemy
		for enemy in live:
			if enemy.hp > 0 and (goal == null or enemy.position.distance_squared_to(game.player.position) < goal.position.distance_squared_to(game.player.position)):
				goal = enemy
		var cmd := Command.new()
		if goal:
			var way: Vector3 = (run.center(goal) - game.cam.global_position).normalized()
			game.cam.yaw = atan2(-way.x, -way.z)
			game.cam.pitch = asin(way.y)
			var gap := goal.position.distance_to(game.player.position)
			cmd.move = Vector2(1.0 if i % 480 < 240 else -1.0, 0.7 if gap > 13.0 else (-0.7 if gap < 8.0 else 0.0))
		cmd.yaw = game.cam.yaw
		# The Bow holds until the string is all the way back.
		cmd.fire = not game.weapon.fully_drawn() if game.weapon.kind == Weapon.Kind.BOW else i % 90 < 84
		cmd.fire_pressed = i % 90 == 0
		cmd.jump = i % 200 == 60
		cmd.dash_pressed = i % 240 == 100
		cmd.exploit = i % 30 == 0
		game.player.health = game.player.max_health
		game.player.protection = 1.0
		game.step_local(cmd, DT)
		await physics_frame
		for at in live.size():
			var enemy := live[at]
			var now := maxi(0, enemy.hp)
			dealt += health[enemy] - now
			health[enemy] = now
			if now == 0:
				kills += 1
				health.erase(enemy)
				game.remove_enemy(enemy)
				live[at] = bring(KINDS[CROWD[at]], at + i, health)
	return {"dealt": dealt, "kills": kills, "ledger": run.ledger.duplicate()}

func bring(kind: String, number: int, health: Dictionary[Enemy, int]) -> Enemy:
	var way := Vector3.FORWARD.rotated(Vector3.UP, number * 2.4) * (13.0 + number % 5)
	var at := (game.player.position + way).limit_length(38.0)
	at.y = 8.0 if kind == "WEAVER" else 0.05
	var enemy := game._spawn_wave_enemy(kind, at)
	enemy.maximum = roundi(enemy.maximum * tough)
	enemy.hp = enemy.maximum
	health[enemy] = enemy.hp
	return enemy
