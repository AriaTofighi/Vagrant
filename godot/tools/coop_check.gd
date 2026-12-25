extends SceneTree

# Real sessions over loopback, with every player's whole game in this process.
#   godot --headless --path godot --script res://tools/coop_check.gd
const Practice = preload("res://practice.gd")
const ENetTransport = preload("res://network/enet_transport.gd")
const Coop = preload("res://network/coop.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Enemy = preload("res://combat/enemy.gd")
const Feed = preload("res://network/feed.gd")
const Command = preload("res://player/command.gd")
const ORDERS: Array[String] = ["session", "fight", "copies0", "copies1", "copies2", "rescue", "world", "spaces", "finale", "leaving"]
const HEALTHY := 100000
const Source = preload("res://combat/source.gd")
const Levels = preload("res://run/levels.gd")
const PilotBuild = preload("res://tools/pilot_build.gd")

var failures := 0
var worlds: Array[Practice] = []
# Left partway through, and still to be freed.
var gone: Array[Practice] = []
# Take something whenever a choice is offered.
var choosing := true

func _initialize() -> void:
	_run()

func expect(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		print("FAIL ", what)

func _run() -> void:
	await process_frame
	var wanted := OS.get_cmdline_user_args()
	for order in ORDERS:
		if not wanted.is_empty() and not wanted.has(order):
			continue
		print("-- ", order)
		await call("_" + order)
		await close()
	print("PASS" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)

var _opened := 0

func _port() -> int:
	return 30000 + (OS.get_process_id() * 7 + _opened) % 20000

func open(amount: int, launch := true) -> void:
	# Checks run side by side, so each process takes its own port.
	_opened += 1
	var port := _port()
	for i in amount:
		var home := Node.new()
		home.name = "Player%d" % (i + 1)
		root.add_child(home)
		set_multiplayer(SceneMultiplayer.new(), home.get_path())
		var view := SubViewport.new()
		view.name = "View"
		view.own_world_3d = true
		home.add_child(view)
		var world := Practice.new()
		world.name = "World"
		world.automated = true
		world.load_saved_settings = false
		view.add_child(world)
		world.hud.set_process(false)
		worlds.append(world)
		if i == 0:
			expect(world.coop.host(ENetTransport.new("127.0.0.1", port)) == OK, "the host opens a session")
		else:
			expect(world.coop.join("", ENetTransport.new("127.0.0.1", port)) == OK, "a guest starts to join")
			var count := i + 1
			await until(func() -> bool: return worlds.all(func(each: Practice) -> bool: return each.coop.slots.size() == count), 5.0)
	for i in worlds.size():
		expect(worlds[i].coop.my_number() == i + 1, "player %d has their number" % (i + 1))
	if launch:
		worlds[0].coop.launch(77)
		await until(playing, 4.0)
		expect(playing(), "everyone is in the fight")

func close() -> void:
	for i in range(worlds.size() - 1, -1, -1):
		worlds[i].coop.leave()
	await wait(0.1)
	for world in worlds + gone:
		world.get_parent().get_parent().queue_free()
	worlds.clear()
	gone.clear()
	choosing = true
	await wait(0.1)

func step() -> void:
	if choosing:
		for world in worlds:
			if world.run and world.run.state == world.run.State.CHOOSING:
				world._choice = pick(world)
	await physics_frame

# The first card or contract, or the first evolution there is room for.
func pick(world: Practice) -> int:
	if world.run.evolving and world.run.contracts.is_empty():
		return PilotBuild.Build.Evolutions.SLOTS.find(PilotBuild.next(world.run.build, [])) + 1
	return 1

func deciding(world: Practice) -> bool:
	return world.run.state == world.run.State.CHOOSING

# Take everything one player is owed, while the others think. Contracts are left
# for the vote.
func decide(world: Practice) -> void:
	for i in 60:
		if not deciding(world) or world.screen._waiting or not world.run.contracts.is_empty():
			return
		world._choice = pick(world)
		await wait(0.05)

# Clear a wave, so that everyone has levels to spend.
func clear_wave() -> void:
	var host := worlds[0].wave_spawner
	await until(func() -> bool: return host.beat == host.Beat.WAVE, 8.0)
	host.skip_beat(worlds[0].fx)
	await until(func() -> bool: return worlds.all(deciding), 4.0)

func wait(seconds: float) -> void:
	for i in ceili(seconds * 120):
		await step()

func until(done: Callable, seconds: float) -> bool:
	for i in ceili(seconds * 120):
		if done.call():
			return true
		await step()
	return done.call()

func playing() -> bool:
	return worlds.all(func(world: Practice) -> bool: return world.run and not world.run.halted() and not world.coop.held)

# Past the overview, with nobody in danger of falling over by accident.
func into_the_fight() -> void:
	worlds[0].wave_spawner.preparation_left = 0.05
	for world in worlds:
		world.player.max_health = HEALTHY
		world.player.health = HEALTHY
	await wait(0.3)

# Skip to the Agent, and wait for it to land in every game.
func bring_agent() -> void:
	var host := worlds[0].wave_spawner
	for i in 12:
		await until(playing, 4.0)
		if not host.agents.is_empty():
			break
		if host.beat == host.Beat.WAVE:
			host.skip_beat(worlds[0].fx)
		await wait(0.8)
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return not world.wave_spawner.agents.is_empty() and world.wave_spawner.agents[0].arriving <= 0.0), 6.0)
	expect(worlds.all(func(world: Practice) -> bool: return world.wave_spawner.agents.size() == 1), "everyone meets the same Agent")

func copy_of(world: Practice, id: int) -> Enemy:
	return world.coop._machine(id)

# --- Orders --------------------------------------------------------------

func _session() -> void:
	await open(3)
	# The last to load may not have taken its first step yet.
	await wait(0.05)
	for world in worlds:
		expect(world.coop.active and world.run.offer.is_empty(), "nobody has a choice to start with")
		expect(world.players.size() == 3, "everyone sees everyone")
		expect(world.run_seed == 77, "it is the same hunt")
	var spots := {}
	for world in worlds:
		spots[world.player.position.snapped(Vector3.ONE * 0.5)] = true
		expect(world.player.is_on_floor(), "everyone starts on the ground")
	expect(spots.size() == 3, "side by side")
	await _choices()
	# A paused menu is only that player's business.
	worlds[1].open_settings()
	await wait(0.2)
	expect(not paused and playing(), "a menu does not stop the run")
	worlds[1].close_settings()
	# A fourth player is too late.
	var late := Practice.new()
	late.name = "World"
	late.automated = true
	late.load_saved_settings = false
	var home := Node.new()
	home.name = "Late"
	root.add_child(home)
	set_multiplayer(SceneMultiplayer.new(), home.get_path())
	var view := SubViewport.new()
	view.name = "View"
	view.own_world_3d = true
	home.add_child(view)
	view.add_child(late)
	var reasons: Array[String] = []
	late.coop.closed.connect(func(reason: String) -> void: reasons.append(reason))
	late.coop.join("", ENetTransport.new("127.0.0.1", _port()))
	await until(func() -> bool: return not reasons.is_empty(), 3.0)
	expect(reasons.size() == 1 and reasons[0].contains("already started"), "nobody joins halfway")
	expect(worlds[0].coop.slots.size() == 3, "and the group stays as it was")
	home.queue_free()
	await wait(0.1)

# Levels are shared. What each player does with them is their own business.
func _choices() -> void:
	await into_the_fight()
	choosing = false
	await clear_wave()
	var offers := []
	for world in worlds:
		expect(deciding(world), "a cleared wave gives everyone a choice")
		expect(world.run.experience.total == worlds[0].wave_spawner.earned, "everyone has the same experience")
		expect(world.run.experience.level == worlds[0].run.experience.level and world.run.experience.level > 1, "and the same level")
		offers.append(world.run.offer.duplicate())
	expect(offers[0] != offers[1] or offers[1] != offers[2], "offers differ between players")
	var builds := worlds.map(func(world: Practice) -> int: return world.run.build.pieces())
	await decide(worlds[1])
	await wait(0.2)
	expect(not worlds[1].run.halted() and worlds[1].coop.held, "whoever chose first waits")
	expect(worlds[1].run.build.pieces() > builds[1] and worlds[0].run.build.pieces() == builds[0]
			and worlds[2].run.build.pieces() == builds[2], "and their upgrades are theirs alone")
	var before: Vector3 = worlds[1].player.position
	var clock: float = worlds[1].run.elapsed
	await wait(0.2)
	expect(worlds[1].run.elapsed == clock and worlds[1].player.position == before, "and the world waits with them")
	await decide(worlds[0])
	await decide(worlds[2])
	await until(playing, 2.0)
	expect(playing(), "the last choice goes on with the fight")
	# One point each, at the level that gives the first.
	var first := 1
	while Levels.points(first) == 0:
		first += 1
	worlds[0].wave_spawner.earned = maxi(worlds[0].wave_spawner.earned, Levels.needed(first))
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return world.run.experience.level >= first), 2.0)
	for i in worlds.size():
		var run := worlds[i].run
		var due := Levels.points(run.experience.level) - run.build.spent()
		expect(run.experience.level == worlds[0].run.experience.level and due > 0, "everyone gets the point")
		var slot := PilotBuild.Build.Evolutions.SLOTS[i]
		for point in due:
			expect(run.evolve(slot), "and can spend it")
		expect(run.points() == 0 and not run.evolve(slot) and run.build.tier(slot) == due, "but only once")
	expect(worlds[0].run.build.tiers != worlds[1].run.build.tiers and worlds[1].run.build.tiers != worlds[2].run.build.tiers, "each on a path of their own")
	# Everyone can look over everyone's build.
	await wait(0.2)
	for here in worlds:
		for there in worlds:
			var id := there.multiplayer.get_unique_id()
			if here != there:
				expect(here.coop.build_of(id).pack() == there.run.build.pack(), "each player sees what the others carry")
		here.sheet.present(here.run)
		var rows := {}
		for spot in here.sheet._spots:
			rows[spot.key.get_slice(":", 0)] = true
		expect(rows.size() == 3, "the build screen has a row for each player")
		here.sheet.hide()
	var real: Array = worlds[1].run.build.pack()
	for wrong: Array in [[], ["nobody", 0, [], [0, 0, 0, 0]], ["glitch", 9, [], [0, 0, 0, 0]], ["glitch", 0, [["nothing", 1]], [0, 0, 0, 0]], ["glitch", 0, [], [0, "", 0, 0]]]:
		worlds[1].coop.loadout.rpc(worlds[1].coop._number, wrong)
	await wait(0.2)
	expect(worlds[0].coop.build_of(worlds[1].multiplayer.get_unique_id()).pack() == real, "and a broken message changes nothing")
	choosing = true

func _fight() -> void:
	await open(2)
	await into_the_fight()
	var host := worlds[0]
	var guest := worlds[1]
	var friend: Node3D = host.coop.friends.values()[0]
	guest.player.position = Vector3(12, 0.1, 18)
	await wait(1.0)
	expect(friend.position.distance_to(guest.player.position) < 0.5, "a teammate stands where they are")
	expect(friend.is_on_floor(), "on the ground")
	var size := 0
	var frames := 0
	for i in 8 * 120:
		await step()
		if i % 6 == 0:
			var out := StreamPeerBuffer.new()
			for id: int in host.coop._feeds:
				if is_instance_valid(host.coop._feeds[id].enemy):
					size += host.coop._feeds[id].count()
			frames += 1
	expect(guest.enemies.size() > 4, "the guest sees the machines")
	expect(host.wave_spawner.stage == guest.wave_spawner.stage and guest.wave_spawner.wave_size > 0, "and the same wave")
	expect(absi(host.enemies.size() - guest.enemies.size()) <= 2, "as many as the host has")
	var checked := 0
	for id: int in host.coop._feeds:
		var here := host.coop._machine(id)
		var there := copy_of(guest, id)
		if not here or not there or here.hp <= 0 or there.hp <= 0:
			continue
		checked += 1
		expect(here.archetype == there.archetype and here.maximum == there.maximum, "%s is the same machine" % here.archetype)
		if here.archetype == "SKITTERER":
			expect(here.maximum == 57, "two players add 25% health to a first-Space Tier 0 Skitterer")
		expect(here.position.distance_to(there.position) < 3.0, "%s stands in the same place (%.1f m off)" % [here.archetype, here.position.distance_to(there.position)])
	expect(checked > 4, "enough machines to compare")
	print("   moving parts on the host: %d" % (size / maxi(1, frames)))
	print("   sent to each guest: %.1f KB/s" % (host.coop.sent / 1024.0 / maxf(0.1, host.coop.sending)))
	# The guest shoots one down.
	var mine: Enemy
	var key := 0
	for id: int in host.coop._feeds:
		var there := copy_of(guest, id)
		# Machines sent after an idle player are worth nothing.
		if there and there.hp > 0 and not there.agent and host.coop._machine(id).worth > 0:
			mine = there
			key = id
	expect(mine != null, "there is something to shoot")
	var kills := [host.run.kills, guest.run.kills]
	var real := host.coop._machine(key)
	var worth := real.worth
	var total: int = host.wave_spawner.earned
	expect(worth > 0, "a machine from a wave is worth something")
	guest.run._deal(mine, mine.maximum * 0.4, Vector3.FORWARD, Source.Kind.SHOCK)
	await wait(0.2)
	expect(real.hp < real.maximum and real.hp > 0, "a hit reaches the host")
	expect(absi(mine.hp - real.hp) <= 1, "and both agree on what is left")
	expect(host.wave_spawner.earned == total, "a hit alone pays nothing")
	guest.run._deal(mine, mine.maximum, Vector3.FORWARD, Source.Kind.SHOCK)
	expect(not mine.visible, "a kill shows at once")
	await wait(0.3)
	expect(host.run.kills == kills[0] and guest.run.kills == kills[1] + 1, "and pays only whoever made it")
	expect(copy_of(guest, key) == null and not guest.coop._doubts.has(key), "then it is gone")
	await _shared_kills(total + worth)
	await _shared_effects()
	# An Agent takes the hit on the host.
	await bring_agent()
	var agent: Enemy = guest.wave_spawner.agents[0]
	var full: int = agent.hp
	guest.run._deal(agent, 100, Vector3.FORWARD, Source.Kind.SHOCK)
	await wait(0.3)
	expect(agent.hp <= full - 100, "an Agent takes damage")
	# Attacks cross over, and only hurt the player they meet at home.
	for world in worlds:
		world.player.health = 100
		world.player.protection = 0.0
	host.projectiles.fire_bolt(Vector3(0, 40, 0), Vector3.UP * 0.01, 5, 0.3, 2.0)
	host.hazards.spawn_burn(Vector3(60, 40, 60), 1.0, 2.0, 2.0, 5)
	await wait(0.2)
	expect(guest.projectiles.bolts.any(func(bolt) -> bool: return bolt.ttl > 0 and bolt.position.distance_to(Vector3(0, 40, 0)) < 1.0), "a bolt flies in both games")
	expect(guest.hazards.burns.any(func(burn) -> bool: return burn.active and burn.origin.distance_to(Vector3(60, 40, 60)) < 1.0), "a hazard burns in both games")
	guest.player.protection = 0.0
	guest.player.health = 100
	friend.protection = 0.0
	host._touched(friend, 12, "STRIDER")
	host._touched(friend, 12, "STRIDER")
	await wait(0.15)
	expect(guest.player.health < 100, "a machine can hit a guest")
	expect(host.players.has(friend), "the friend is still there")

# The team is paid for a machine once, whoever shot it and however often.
func _shared_kills(total: int) -> void:
	var host := worlds[0]
	var guest := worlds[1]
	var same := func() -> bool:
		return guest.wave_spawner.earned == host.wave_spawner.earned and guest.run.experience.total == host.run.experience.total
	expect(host.wave_spawner.earned == total, "a guest's kill pays the team once")
	await until(same, 1.0)
	expect(same.call() and host.run.experience.total == total, "and both have it")
	# Both finish the same machine before either hears about the other.
	for id: int in host.coop._feeds:
		var here := host.coop._machine(id)
		var there := copy_of(guest, id)
		if not here or not there or here.hp <= 0 or there.hp <= 0 or here.agent or here.arriving > 0.0 or here.worth == 0:
			continue
		var worth := here.worth
		guest.run._deal(there, there.maximum * 2, Vector3.FORWARD, Source.Kind.SHOCK)
		host.run._deal(here, here.maximum * 2, Vector3.FORWARD, Source.Kind.SHOCK)
		await wait(0.4)
		expect(worth > 0 and host.wave_spawner.earned == total + worth, "two killers are paid once between them")
		await until(same, 1.0)
		expect(same.call() and guest.run.experience.level == host.run.experience.level, "and stay on the same level")
		return
	expect(false, "there is a second machine to share")

# Pulses and copies are shown to the others. Whoever made them deals the damage.
func _shared_effects() -> void:
	var host := worlds[0]
	var guest := worlds[1]
	var near: Enemy
	for id: int in host.coop._feeds:
		var here := host.coop._machine(id)
		if here and here.hp > 0 and here.arriving <= 0.0:
			near = here
	expect(near != null, "there is a machine to stand in the pulse")
	if not near:
		return
	var health := near.hp
	host.run.shock.clear()
	guest.coop.show_pulse(host.run.center(near), 11.0)
	guest.coop.show_copy(1.0)
	var images: Dictionary = host.coop._images
	await until(func() -> bool: return host.run.shock._waves.any(func(wave) -> bool: return wave.life > 0.0) and not images.is_empty(), 0.5)
	expect(host.run.shock._waves.any(func(wave) -> bool: return wave.life > 0.0), "a guest's pulse shows on the host")
	expect(images.size() == 1 and images.values()[0].visible, "and so does a copy")
	expect(host.run.exploit.waves.is_empty() and host.run.dash.copies.is_empty(), "as a picture, with nothing behind it")
	await wait(0.4)
	expect(near.hp == health and near.slow_left <= 0.0, "so it does nothing to a machine")
	await until(func() -> bool: return not images.values()[0].visible, 2.0)
	expect(not images.values()[0].visible, "and the copy fades")

# Every machine moves the same way in both games, part for part.
func _copies0() -> void:
	await _compare(0)

func _copies1() -> void:
	await _compare(1)

func _copies2() -> void:
	await _compare(2)

func _compare(share: int) -> void:
	await open(2)
	await into_the_fight()
	var host := worlds[0]
	var guest := worlds[1]
	for i in range(share, Catalog.ENEMIES.size(), 3):
		var archetype: String = Catalog.ENEMIES.keys()[i]
		var flying := Catalog.is_flying(archetype)
		var real: Enemy = host._spawn_wave_enemy(archetype, Vector3(20, 12.0 if flying else 0.1, -30))
		host.wave_spawner.live_enemies.append(real)
		host.wave_spawner.enemy_spawned.emit(real)
		var id := real.entity_id
		await wait(2.0)
		var copy := copy_of(guest, id)
		expect(copy != null, "%s has a copy" % archetype)
		if not copy:
			continue
		var here: Feed = host.coop._feeds[id]
		var there: Feed = guest.coop._feeds[id]
		expect(here.count() == there.count(), "%s has the same parts (%d and %d)" % [archetype, here.count(), there.count()])
		# Hold it still, and the copy has to end up in the same pose.
		real.dormant = true
		await wait(0.3)
		var worst := 0.0
		for part in mini(here.count(), there.count()):
			if here._visible(part):
				expect(there._visible(part), "%s shows part %d" % [archetype, part])
				worst = maxf(worst, here._pose(part).origin.distance_to(there._pose(part).origin))
		expect(worst < 0.05, "%s has the same pose (%.2f m off)" % [archetype, worst])
		host.wave_spawner.live_enemies.erase(real)
		host.remove_enemy(real)
		await wait(0.2)
		expect(copy_of(guest, id) == null, "%s leaves both games" % archetype)

func _rescue() -> void:
	await open(2)
	await into_the_fight()
	var host := worlds[0]
	var guest := worlds[1]
	for world in worlds:
		world.player.max_health = 100
	host.player.health = HEALTHY
	host.player.position = Vector3(30, 0.1, 30)
	guest.player.position = Vector3(-30, 0.1, 30)
	guest.player.protection = 0.0
	guest.player.health = 1
	guest.hurt(guest.player, 50, "WARDEN")
	await wait(0.3)
	expect(guest.coop.down() and guest.run.state == guest.run.State.FIGHTING, "no health is down, not out")
	expect(host.coop.friends.values()[0].down(), "and the others can see it")
	expect(not host.enemies.any(func(enemy: Enemy) -> bool: return enemy.hp > 0 and not enemy.dormant and enemy.current_target == host.coop.friends.values()[0]), "machines leave them alone")
	await wait(1.0)
	expect(guest.coop.rescue == 0.0, "nobody is close enough")
	host.player.position = Vector3(-29, 0.1, 30)
	var began := 0.0
	while guest.coop.down() and began < 6.0:
		host.player.health = HEALTHY
		host.player.position = Vector3(-29, 0.1, 30)
		await step()
		began += 1.0 / 120.0
	expect(began > 2.5 and began < 4.0, "a teammate picks them up in three seconds (%.1f)" % began)
	expect(guest.player.health == 40, "with some health")
	# An Agent's fall helps everyone up.
	guest.player.protection = 0.0
	guest.player.health = 0
	host.player.position = Vector3(30, 0.1, 30)
	await wait(0.2)
	if host.wave_spawner.agents.is_empty():
		guest.player.health = 40
		await bring_agent()
		guest.player.protection = 0.0
		guest.player.health = 0
		await wait(0.2)
	host.wave_spawner.agents[0].slay()
	await until(func() -> bool: return not guest.coop.down(), 1.0)
	expect(not guest.coop.down(), "a fallen Agent helps everyone up")
	await until(playing, 5.0)
	# Nobody left.
	for world in worlds:
		world.player.health = 0
	await wait(1.5)
	for world in worlds:
		expect(world.run.state == world.run.State.LOST, "the run ends when everyone is down")
	guest.new_run()
	await wait(0.3)
	expect(guest.run.state == guest.run.State.LOST, "a guest cannot start the next one")
	host.new_run()
	await wait(0.5)
	for world in worlds:
		expect(world.run.space == 1 and not world.run.finished() and world.player.health > 0, "the host can")

# What a guest does to the Space happens for everyone.
func _world() -> void:
	await open(2)
	await into_the_fight()
	var host := worlds[0]
	var guest := worlds[1]
	var large: Enemy = host._spawn_wave_enemy("WARDEN", Vector3(20, 0.1, -20))
	host.wave_spawner.live_enemies.append(large)
	await wait(0.3)
	var twin := copy_of(guest, large.entity_id)
	expect(twin != null, "both see the Warden")
	if twin:
		twin.slow(0.3, 2.0)
		await wait(0.2)
		expect(large.slow_left > 0.0, "a machine a guest slows is slow for the host")
	# A crate opened by one player pays both.
	choosing = false
	var crates: Array = host.wave_spawner.districts.caches
	for i in crates.size():
		if crates[i].opened or crates[i].kind == crates[i].Kind.HEALTH:
			continue
		var reach := 0
		while not crates[i].opened and reach < 240:
			guest.player.position = crates[i].position + Vector3.UP * 0.1
			guest.player.velocity = Vector3.ZERO
			reach += 1
			await step()
		expect(crates[i].opened, "a guest can open a crate")
		break
	await wait(0.8)
	for world in worlds:
		expect(world.run.experience.favours.has("Rare"), "and everyone's next upgrade is better")
		expect(not world.run.halted(), "without stopping the fight")
	choosing = true
	await until(playing, 3.0)
	for i in crates.size():
		expect(crates[i].opened == guest.wave_spawner.districts.caches[i].opened, "both see the same crates")
	# Standing still brings company for whoever did it.
	guest.player.position = Vector3(0, 0.1, 30)
	guest.player.velocity = Vector3.ZERO
	var before: int = host.wave_spawner.wave_size
	var seen := false
	for i in 6 * 120:
		host.player.velocity.x = 6.0
		host.wave_spawner.idle = 0.0
		await step()
		seen = seen or host.wave_spawner.wave_size >= before + 3
	expect(guest.wave_spawner.exposed and seen, "a guest who stays still is caught by everyone's machines")
	expect(not host.wave_spawner.exposed, "and the host is not")

func _spaces() -> void:
	await open(2)
	await bring_agent()
	var solo := roundi(Catalog.hunt_hp(worlds[0].wave_spawner.agents[0].archetype))
	expect(worlds[0].wave_spawner.agents[0].maximum == roundi(solo * worlds[0].wave_spawner.AGENT_HEALTH[0] * 1.6), "Agents are tougher for two")
	await _climb(1, 2)

# The end of a run, from the end of the Space before the last.
func _finale() -> void:
	await open(2)
	await into_the_fight()
	var last: int = worlds[0].run.last_space
	for world in worlds:
		world.run.space = last - 1
	await bring_agent()
	worlds[0].wave_spawner.agents[0].slay()
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return world.run.space == last), 12.0)
	await _climb(last, last)

func _climb(from: int, to: int) -> void:
	for space in range(from, to + 1):
		await until(playing, 3.0)
		await into_the_fight()
		await bring_agent()
		for world in worlds:
			expect(world.run.space == space, "both are in Space %d" % space)
			expect(world.player.position.y > -40.0, "on solid ground")
		expect(worlds[0].arena.get_script() == worlds[1].arena.get_script(), "in the same place")
		expect(worlds[0].wave_spawner.agents.map(func(agent: Enemy) -> String: return agent.archetype)
			== worlds[1].wave_spawner.agents.map(func(agent: Enemy) -> String: return agent.archetype), "with the same Agents")
		expect(absf(worlds[0].wave_spawner.districts.clock() - worlds[1].wave_spawner.districts.clock()) < 0.3, "and the rule of the Space agrees")
		if space == worlds[0].run.last_space:
			await _phases()
		print("   Space %d   %.1f KB/s to each guest" % [space, worlds[0].coop.sent / 1024.0 / maxf(0.1, worlds[0].coop.sending)])
		worlds[0].coop.sent = 0
		worlds[0].coop.sending = 0.0
		var guard := 0
		while not worlds[0].run.finished() and worlds[0].run.space == space and guard < 40:
			guard += 1
			if playing() and not worlds[0].wave_spawner.agents.is_empty():
				var target: Enemy = worlds[0].wave_spawner.agents[0]
				if target.hp > 0:
					target.slay()
			await wait(0.6)
		if space < worlds[0].run.last_space:
			expect(worlds[0].run.space == space + 1, "Space %d leads to the next" % space)
		for world in worlds:
			expect(world.run.build.pieces() > space - from, "everyone has upgrades")
	if to < worlds[0].run.last_space:
		return
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return world.run.finished()), 6.0)
	for world in worlds:
		expect(world.run.state == world.run.State.WON, "both see the end")
		expect(not world.run.record.has("stats"), "and it is not saved as a record")

# The last player leaves.
func depart() -> void:
	var world: Practice = worlds.pop_back()
	world.coop.leave()
	gone.append(world)

func _phases() -> void:
	var boss: Enemy = worlds[0].wave_spawner.agents[0]
	var copy: Enemy = worlds[1].wave_spawner.agents[0]
	for quarter in [2, 3, 4]:
		worlds[1].run._deal(copy, boss.maximum, Vector3.FORWARD, Source.Kind.SHOCK)
		await wait(0.4)
		expect(boss.phase == quarter and copy.phase == quarter, "a guest can take the last Agent to phase %d" % quarter)
		expect(copy.hp == boss.hp, "with the same health left")
		await until(func() -> bool: return not boss.warded, 25.0)
		await wait(0.3)
		expect(not copy.warded, "and both see it open")

func _leaving() -> void:
	await open(4)
	await into_the_fight()
	choosing = false
	# During the upgrades.
	await clear_wave()
	for i in 3:
		await decide(worlds[i])
	await wait(0.2)
	expect(worlds[0].coop.held, "three of four have chosen")
	depart()
	await until(playing, 3.0)
	expect(playing() and worlds.all(func(world: Practice) -> bool: return world.players.size() == 3), "a guest who leaves holds nobody up")
	# During the contracts.
	choosing = true
	await bring_agent()
	choosing = false
	worlds[0].wave_spawner.agents[0].slay()
	await until(func() -> bool: return worlds.all(deciding), 6.0)
	for world in worlds:
		await decide(world)
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return not world.run.contracts.is_empty()), 3.0)
	expect(worlds.all(func(world: Practice) -> bool: return not world.run.contracts.is_empty()), "the group votes on a contract")
	worlds[0]._choice = 1
	worlds[1]._choice = 1
	await wait(0.3)
	expect(worlds[0].run.space == 1, "two of three have voted")
	depart()
	await until(func() -> bool: return worlds.all(func(world: Practice) -> bool: return world.run.space == 2), 3.0)
	await until(playing, 3.0)
	expect(playing() and worlds.all(func(world: Practice) -> bool: return world.run.space == 2 and world.players.size() == 2), "and the vote goes on without whoever left")
	var reasons: Array[String] = []
	worlds[1].coop.closed.connect(func(reason: String) -> void: reasons.append(reason))
	worlds[0].coop.leave()
	await until(func() -> bool: return not reasons.is_empty(), 3.0)
	expect(reasons == ["The host left."], "the host leaving ends it for everyone")
	expect(not worlds[1].coop.online and worlds[1].players.size() == 1, "and the others are on their own")
	# The same games can start over.
	expect(worlds[0].coop.host(ENetTransport.new("127.0.0.1", 30000 + (OS.get_process_id() * 7 + 9001) % 20000)) == OK, "a new session can open")
