extends SceneTree

# How long one simulation tick takes with a full build and a large crowd. It
# leaves out drawing, so it says nothing about frame rates. Headless:
#   godot --headless --fixed-fps 120 --path godot --script res://tools/stress.gd -- 100 Bow
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Build = preload("res://run/build.gd")
const Levels = preload("res://run/levels.gd")
const DT := 1.0 / 120.0
const TICKS := 720

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	var amounts: Array[int] = []
	var gun := "Bow"
	for arg in OS.get_cmdline_user_args():
		if arg in Weapon.NAMES:
			gun = arg
		else:
			amounts.append(arg.to_int())
	if amounts.is_empty():
		amounts = [40, 100, 200]
	var game := Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	for amount in amounts:
		for full: bool in [false, true]:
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
			game.wave_spawner.earned = Levels.needed(30)
			run.experience.set_total(Levels.needed(30))
			if full:
				for id: String in Build.UPGRADES:
					if run.build.fits(id):
						run.build.set_level(id, Build.top_level(id))
				run.dev_tiers([3, 3, 3, 3])
			run._changed()
			for i in amount:
				var way := Vector3.FORWARD.rotated(Vector3.UP, i * 2.4) * (8.0 + fmod(i * 1.7, 28.0))
				var flying := i % 5 == 4
				var enemy := game._spawn_wave_enemy("WEAVER" if flying else "SKITTERER", way + Vector3.UP * (8.0 if flying else 0.05))
				# They have to stay alive to be a load.
				enemy.maximum = 10000000
				enemy.hp = enemy.maximum
			var times := PackedInt32Array()
			for i in TICKS:
				var cmd := Command.new()
				var prey: Array[Enemy] = run.nearest(game.player.chest(), 60.0, 1, [] as Array[Enemy])
				if not prey.is_empty():
					var way: Vector3 = (run.center(prey[0]) - game.cam.global_position).normalized()
					game.cam.yaw = atan2(-way.x, -way.z)
					game.cam.pitch = asin(way.y)
				cmd.yaw = game.cam.yaw
				cmd.fire = i % 90 < 80 and not (game.weapon.kind == Weapon.Kind.BOW and game.weapon.fully_drawn())
				cmd.fire_pressed = i % 90 == 0
				cmd.move = Vector2(sin(i * 0.02), cos(i * 0.013))
				cmd.dash_pressed = i % 60 == 30
				cmd.exploit = i % 20 == 0
				game.player.health = game.player.max_health
				game.player.protection = 1.0
				var from := Time.get_ticks_usec()
				game.step_local(cmd, DT)
				times.append(Time.get_ticks_usec() - from)
				await physics_frame
			times.sort()
			print("STRESS %s %3d machines, %s build: tick median %.2f ms, 95%% %.2f ms, 99%% %.2f ms, worst %.2f ms" % [gun, amount, "full " if full else "empty", times[TICKS / 2] / 1000.0, times[int(TICKS * 0.95)] / 1000.0, times[int(TICKS * 0.99)] / 1000.0, times[-1] / 1000.0])
	game.fx.audio.clear()
	quit()
