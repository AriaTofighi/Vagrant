extends SceneTree

# Headless checks for the Bow and the Blaster: what a draw is worth, how a blast spreads, how orbs catch fliers, and how the guns compare.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const DT := 1.0 / 120.0
const STAND := Vector3(0, .02, 20)
# Each test runs to completion, so a script error cannot look like a pass.
const TESTS := ["selection", "model", "damage_rates", "draw", "crowd", "blast", "flak", "cover", "flight", "kills"]

var game: Practice
var failures: Array[String] = []
var finished := 0
var landed: Array[Weapon.Shot] = []
var pinned: Dictionary[Enemy, Vector3] = {}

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
	game.rounds.landed.connect(func(shot: Weapon.Shot, _at: Vector3) -> void: landed.append(shot))
	await physics_frame
	# Name tests after -- to run only those.
	var chosen := OS.get_cmdline_user_args()
	if chosen.is_empty():
		chosen = PackedStringArray(TESTS)
	for test in chosen:
		await call("test_" + test)
	# Put the course back in the tree so it is freed on exit.
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	game.fx.audio.clear()
	var ok := failures.is_empty() and finished == chosen.size()
	print("ARSENAL_CHECK ", "PASS" if ok else "FAIL", " (%d of %d tests finished)" % [finished, chosen.size()])
	quit(0 if ok else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: ", label)
		failures.append(label)

# A run with no waves, holding one gun on the open floor.
func arm(kind: Weapon.Kind) -> void:
	for enemy in game.enemies.duplicate():
		game.remove_enemy(enemy)
	pinned.clear()
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.starting_weapon = kind
	game.reset()
	await physics_frame
	game.run.state = game.run.State.FIGHTING
	game.wave_spawner.stop()
	await step()
	landed.clear()

func pin(id: String, at: Vector3) -> Enemy:
	var enemy := game._spawn_wave_enemy(id, at)
	pinned[enemy] = at
	return enemy

# Machines stay where they were put and the camera has no kick to correct.
func step(cmd := Command.new(), look := Vector3.INF) -> void:
	game.player.position = STAND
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

# Hold the trigger. A Bow lets go each time it is full, as a player would.
func shoot(look: Vector3, seconds: float) -> void:
	for i in roundi(seconds / DT):
		var cmd := Command.new()
		cmd.fire = not game.weapon.fully_drawn()
		cmd.fire_pressed = i == 0
		await step(cmd, look)

func wait(seconds: float) -> void:
	for i in roundi(seconds / DT):
		await step()

func test_selection() -> void:
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	var gun := game.weapon
	for slot in [3, 4, 1, 2]:
		var cmd := Command.new()
		cmd.weapon_slot = slot
		game.step_local(cmd, DT)
		await physics_frame
		expect(gun.kind == slot - 1 and game.model.held == slot - 1, "slot %d selects %s" % [slot, Weapon.NAMES[slot - 1]])
		expect(game.model.guns[slot - 1].visible and game.model.guns.filter(func(item: Node3D) -> bool: return item.visible).size() == 1, "one gun in hand")
		# The camera passes close by when a run starts, and the body fades out and back.
		for distance: float in [1.5, 1.0, 5.0]:
			game.model.fade_near_camera(distance)
			var shown := game.model.guns.filter(func(item: Node3D) -> bool: return item.visible)
			expect(shown.is_empty() if distance == 1.0 and slot != 3 else shown == [game.model.guns[slot - 1]], "still one gun after a camera pass at %.1f m" % distance)
	var seen: Array[int] = []
	for i in 4:
		var cmd := Command.new()
		cmd.weapon_steps = 1
		game.step_local(cmd, DT)
		await physics_frame
		seen.append(gun.kind)
	expect(str(seen) == "[2, 3, 0, 1]", "the wheel passes every gun %s" % str(seen))
	expect(game.pads.size() == 4, "a pad for every gun")
	for pad in game.pads:
		game.player.position = pad.position
		game.player.velocity = Vector3.ZERO
		for i in 3:
			game.step_local(Command.new(), DT)
			await physics_frame
		expect(gun.kind == pad.kind, "%s pad" % Weapon.NAMES[pad.kind])
	for profile: PackedVector2Array in [preload("res://ui/gun_outlines.gd").bow, preload("res://ui/gun_outlines.gd").blaster]:
		expect(not Geometry2D.triangulate_polygon(profile).is_empty(), "the HUD icon can be drawn")
	finished += 1

func test_model() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.BOW, Weapon.Kind.BLASTER]:
		await arm(kind)
		var gun := game.weapon
		var tip := game.model.muzzle()
		expect(tip.distance_to(game.model.gun.global_position) > (.6 if kind == Weapon.Kind.BOW else .8), "%s muzzle sits at the end of the barrel" % Weapon.NAMES[kind])
		var string := game.model.bow.nock().z
		var rotor := game.model._rotor_goal
		await shoot(STAND + Vector3(0, 6, -40), 1.2)
		expect(game.model.bow.nock().z > string + .1 if kind == Weapon.Kind.BOW else game.model._rotor_goal != rotor, "%s mechanism runs" % Weapon.NAMES[kind])
		expect(gun.ammo < gun.capacity, "%s uses ammunition" % Weapon.NAMES[kind])
		var rest: Vector3 = game.model.loading._rests[kind]
		var cmd := Command.new()
		cmd.reload_pressed = true
		await wait(1.0)
		await step(cmd)
		await wait(.55)
		expect(gun.reloading and game.model.loading.magazine.position.distance_to(rest) > .1, "%s magazine drops out" % Weapon.NAMES[kind])
		await wait(1.0)
		expect(gun.ammo == gun.capacity and game.model.loading.magazine.position.is_equal_approx(rest), "%s reloads" % Weapon.NAMES[kind])
	finished += 1

# Damage a second against the side of one large machine, magazines ignored.
func test_damage_rates() -> void:
	var rates := {}
	for kind: Weapon.Kind in Weapon.Kind.values():
		await arm(kind)
		var target := pin("STRIDER", STAND + Vector3(0, 0, -8 if kind == Weapon.Kind.SHOTGUN else -20))
		target.base_hp = 100000
		target.apply_difficulty(game.active_difficulty)
		target.hp = target.maximum
		target.core.collision_layer = 0
		game.weapon.unlimited = true
		game.menu.unlimited = true
		var before := target.hp
		await shoot(game.rounds.center(target), 3.0)
		await wait(.6)
		rates[kind] = (before - target.hp) / 3.0
		game.menu.unlimited = false
	print("  damage a second on one target: ", rates)
	expect(rates[Weapon.Kind.BOW] < rates[Weapon.Kind.CARBINE], "careless body shots favour the Carbine")
	expect(rates[Weapon.Kind.SHOTGUN] > rates[Weapon.Kind.CARBINE] * 1.4, "the shotgun wins up close")
	expect(rates[Weapon.Kind.BOW] > rates[Weapon.Kind.CARBINE] * .75, "but the Bow stays close")
	expect(rates[Weapon.Kind.BLASTER] < rates[Weapon.Kind.CARBINE] * .8, "the Blaster gives up single-target damage for splash")
	finished += 1

# Pull for a while, let go and wait for the arrow.
func loose(look: Vector3, seconds: float) -> void:
	for i in maxi(1, roundi(seconds / DT)):
		var cmd := Command.new()
		cmd.fire = true
		cmd.fire_pressed = i == 0
		await step(cmd, look)
	for i in 100:
		await step(Command.new(), look)

func test_draw() -> void:
	var dealt: Array[int] = []
	for seconds: float in [DT, .3, .7]:
		await arm(Weapon.Kind.BOW)
		var target := pin("STRIDER", STAND + Vector3(0, 0, -15))
		target.hp = 100000
		target.core.collision_layer = 0
		await step(Command.new(), game.rounds.center(target))
		await loose(game.rounds.center(target), seconds)
		expect(game.weapon.shots == 1, "one press, one arrow (%d)" % game.weapon.shots)
		expect(game.rounds.bullets.stuck.count() == 1, "it stays in what it hit")
		dealt.append(100000 - target.hp)
	print("  arrow damage at a tap, half and full draw: ", dealt)
	expect(dealt[0] > 0 and dealt[1] > dealt[0] * 1.5 and dealt[2] == 170, "a longer draw hits harder")
	# Tapping as fast as the string allows must lose to full draws.
	expect(dealt[0] / (Weapon.BOW_LEAST + Weapon.BOW_NOCK) < dealt[2] / (Weapon.BOW_DRAW + Weapon.BOW_NOCK) * .75, "tapping is no substitute")
	# Holding costs nothing, and a reload eases the string back.
	await arm(Weapon.Kind.BOW)
	for i in 180:
		var cmd := Command.new()
		cmd.fire = true
		await step(cmd)
	expect(game.weapon.shots == 0 and game.weapon.draw == 1.0, "a full draw can be held")
	game.weapon._magazines[Weapon.Kind.BOW] = 5
	var reload := Command.new()
	reload.fire = true
	reload.reload_pressed = true
	await step(reload)
	expect(game.weapon.reloading and game.weapon.draw == 0.0 and game.weapon.shots == 0, "a reload puts the arrow away")
	finished += 1

func tally() -> Dictionary[Target, int]:
	var struck: Dictionary[Target, int] = {}
	for shot in landed:
		for victim in shot.hits:
			struck[victim] = struck.get(victim, 0) + 1
	return struck

# A line of machines, without any upgrades.
func test_crowd() -> void:
	for seconds: float in [.3, .7]:
		await arm(Weapon.Kind.BOW)
		for i in 4:
			pin("STRIDER", STAND + Vector3(0, 0, -9 - i * 5)).hp = 100000
		# Aim along the line, not down at the first machine's feet.
		await step(Command.new(), game.rounds.center(game.enemies[3]))
		await loose(game.rounds.center(game.enemies[3]), seconds)
		var struck := tally().size()
		expect(struck == (3 if seconds > .5 else 1), "a %.1f second draw reaches %d in a line" % [seconds, struck])
	finished += 1

func test_blast() -> void:
	await arm(Weapon.Kind.BLASTER)
	var middle := STAND + Vector3(0, 0, -22)
	var close := pin("SKITTERER", middle)
	var side := pin("SKITTERER", middle + Vector3(4, 0, 0))
	var far := pin("SKITTERER", middle + Vector3(11, 0, 0))
	for enemy: Enemy in [close, side, far]:
		enemy.hp = 1000
	await shoot(game.rounds.center(close), DT)
	await wait(.8)
	expect(landed.size() == 1, "one orb, one blast")
	print("  blast damage: %d direct, %d at 4 m, %d at 11 m" % [1000 - close.hp, 1000 - side.hp, 1000 - far.hp])
	expect(close.hp == 890, "110 damage on a direct body hit")
	expect(side.hp < 1000 and side.hp > 930, "a Skitterer at 4 m survives the splash")
	expect(far.hp == 1000, "nothing outside it")
	# A near miss in the open air still goes off beside the machine.
	await arm(Weapon.Kind.BLASTER)
	var flier := pin("WEAVER", STAND + Vector3(0, 9, -25))
	flier.hp = 1000
	await shoot(flier.position + Vector3(1.5, 0, 0), DT)
	await wait(.8)
	expect(flier.hp < 1000, "an orb bursts as it passes a machine")
	finished += 1

# Aim straight at a crossing Weaver with no lead, the way a player tracks one.
func test_flak() -> void:
	for distance: float in [15.0, 25.0, 38.0]:
		await arm(Weapon.Kind.BLASTER)
		var flier := pin("WEAVER", STAND + Vector3(-5, 9, -distance))
		flier.hp = 100000
		for i in roundi(1.6 / DT):
			pinned[flier] += Vector3.RIGHT * 10.5 * DT * (1.0 if i % 144 < 72 else -1.0)
			var cmd := Command.new()
			cmd.fire = i < 150
			cmd.fire_pressed = i == 0
			await step(cmd, pinned[flier])
		var struck := landed.filter(func(shot: Weapon.Shot) -> bool: return shot.hits.has(flier)).size()
		print("  orbs that hurt a crossing Weaver at %d m: %d of %d, %d damage" % [distance, struck, game.weapon.shots, 100000 - flier.hp])
		# A sharp turn can still dodge one from far away.
		expect(game.weapon.shots == 3 and struck >= (3 if distance < 30.0 else 2), "orbs reach a moving flier at %d m" % distance)
	# Something flying past must not set off an orb meant for the ground.
	await arm(Weapon.Kind.BLASTER)
	var target := pin("STRIDER", STAND + Vector3(0, 0, -30))
	var bystander := pin("WEAVER", STAND + Vector3(3.2, 2, -15))
	target.hp = 100000
	bystander.hp = 100000
	await shoot(game.rounds.center(target), DT)
	await wait(.8)
	expect(target.hp < 100000 and bystander.hp == 100000, "an orb aimed at the ground ignores a flier nearby")
	finished += 1

func test_cover() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.BOW, Weapon.Kind.BLASTER]:
		await arm(kind)
		var wall := StaticBody3D.new()
		game.add_child(wall)
		game.Kit.hull(wall, STAND + Vector3(0, 6, -15), Vector3(16, 12, 1))
		var target := pin("SKITTERER", STAND + Vector3(0, 0, -18))
		target.hp = 1000
		await physics_frame
		await shoot(STAND + Vector3(0, 1, -15), .7)
		await wait(.8)
		expect(not landed.is_empty() and target.hp == 1000, "%s cannot reach through a wall" % Weapon.NAMES[kind])
		wall.queue_free()
	finished += 1

func test_flight() -> void:
	await arm(Weapon.Kind.BLASTER)
	var target := pin("STRIDER", STAND + Vector3(0, 0, -40))
	target.hp = 10000
	target.core.collision_layer = 0
	game.weapon.damage_scale = 2.0
	var shot := Weapon.Shot.new()
	shot.kind = Weapon.Kind.BLASTER
	shot.base = Weapon.BLASTER_DAMAGE
	shot.scale = 2.0
	var aim := Weapon.Impact.new()
	aim.origin = STAND + Vector3(0, 1.4, -2)
	aim.point = game.rounds.center(target)
	shot.impacts.append(aim)
	game.rounds.launch(shot, Vector3.FORWARD)
	game.weapon.reset(Weapon.Kind.CARBINE)
	await wait(1.2)
	expect(10000 - target.hp == 220, "an orb keeps the bonus it left with (%d)" % (10000 - target.hp))
	# A target removed in flight, then a restart, leave nothing behind.
	await arm(Weapon.Kind.BOW)
	var gone := pin("STRIDER", STAND + Vector3(0, 0, -40))
	await shoot(game.rounds.center(gone), .62)
	expect(not game.rounds.bullets.bullets.is_empty(), "an arrow is on its way")
	expect(game.rounds.rounds.is_empty(), "arrows from the string do not seek")
	pinned.erase(gone)
	game.remove_enemy(gone)
	await wait(.2)
	game.reset()
	expect(game.rounds.rounds.is_empty() and game.rounds.bullets.bullets.is_empty() and game.rounds.bullets.stuck.count() == 0, "a restart clears rounds in the air")
	finished += 1

func test_kills() -> void:
	for kind: Weapon.Kind in [Weapon.Kind.BOW, Weapon.Kind.BLASTER]:
		await arm(kind)
		for i in 3:
			pin("SKITTERER", STAND + Vector3((i - 1) * 1.4, 0, -18))
		var before := game.run.shots_hit
		for enemy in game.enemies.duplicate():
			if kind == Weapon.Kind.BOW:
				await shoot(game.rounds.center(enemy), .8)
		await shoot(STAND + Vector3(0, .6, -18), 2.6)
		await wait(.8)
		expect(game.enemies.all(func(enemy: Enemy) -> bool: return enemy.hp == 0), "%s clears a pack" % Weapon.NAMES[kind])
		expect(game.run.shots_hit > before, "%s hits count towards the run" % Weapon.NAMES[kind])
	# Upgrades that read a hit also work when it arrives late.
	await arm(Weapon.Kind.BOW)
	for id in ["bank_shot"]:
		game.run.build.add(id)
	var first := pin("STRIDER", STAND + Vector3(0, 0, -16))
	var second := pin("WEAVER", STAND + Vector3(2, 9, -26))
	first.hp = 5000
	second.hp = 5000
	await shoot(game.rounds.center(first), .8)
	await wait(.5)
	expect(first.hp < 5000 and second.hp < 5000, "arrows carry shot upgrades")
	finished += 1
