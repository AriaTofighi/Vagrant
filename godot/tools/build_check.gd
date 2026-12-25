extends SceneTree

# Headless checks for levels, offers, stats, evolutions and the Glitch class.
# Name tests after -- to run only those. soak:Bow runs both Bow builds.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Build = preload("res://run/build.gd")
const Levels = preload("res://run/levels.gd")
const Experience = preload("res://run/experience.gd")
const Evolutions = preload("res://run/evolutions.gd")
const Stats = preload("res://run/stats.gd")
const Source = preload("res://combat/source.gd")
const Weapon = preload("res://combat/weapon.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const Glyphs = preload("res://ui/glyphs.gd")
const UpgradeArt = preload("res://art/upgrade_art.gd")
const UpgradePicture = preload("res://ui/upgrade_picture.gd")
const DT := 1.0 / 120.0
const TESTS := ["curve", "data", "offers", "stacking", "distributions", "order", "budget", "choices", "emp", "field", "statuses",
	"dash", "copies", "desync", "carbine", "shotgun", "bow", "blaster", "limits", "reset", "dev", "soak"]

var game: Practice
var failures := 0
var finished := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

# Every value is filled in, and whole numbers have no ".0" after them.
func reads_well(text: String) -> bool:
	return text != "" and not text.contains("{") and RegEx.create_from_string("\\.0(?!\\d)").search(text) == null

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	game.hud.set_process(false)
	await physics_frame
	var chosen := OS.get_cmdline_user_args()
	if chosen.is_empty():
		chosen = PackedStringArray(TESTS)
	for test in chosen:
		if test.begins_with("soak:"):
			var gun := Weapon.NAMES.find(test.get_slice(":", 1))
			expect(gun >= 0, "known weapon: " + test)
			if gun >= 0:
				await test_soak(gun)
		else:
			await call("test_" + test)
	game.fx.audio.clear()
	var ok := failures == 0 and finished == chosen.size()
	print("BUILD_CHECK ", "PASS" if ok else "FAIL", " (%d of %d tests finished)" % [finished, chosen.size()])
	quit(0 if ok else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: ", label)
		failures += 1

func step(cmd := Command.new()) -> void:
	game.step_local(cmd, DT)
	await physics_frame

func wait(seconds: float) -> void:
	for i in ceili(seconds / DT):
		await step()

func use() -> void:
	var cmd := Command.new()
	cmd.exploit = true
	await step(cmd)

# A run with nothing in the way: no waves, no countdown.
func quiet(gun := Weapon.Kind.CARBINE) -> void:
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.starting_weapon = gun
	game.reset()
	await physics_frame
	game.wave_spawner.stop()
	game.wave_spawner.preparation_left = 0.0
	game.run._arrival.clear()
	game.run.shock.clear()
	game.player.position = Vector3(0, 1, 0)
	game.player.velocity = Vector3.ZERO
	await step()

# A machine that stands still and cannot fight back.
func dummy(at: Vector3, health := 100000, kind := "STRIDER") -> Enemy:
	var enemy: Enemy = game._spawn_wave_enemy(kind, game.player.position + at)
	enemy.maximum = health
	enemy.hp = health
	enemy.dormant = true
	game.wave_spawner.live_enemies.append(enemy)
	return enemy

func tiers(weapon := 0, exploit := 0, movement := 0, passive := 0) -> void:
	game.run.dev_tiers([weapon, exploit, movement, passive])

# A shot that lands on one enemy, straight into the damage path.
func land(on: Enemy, raw := 100.0, core := false, source := Source.Kind.PRIMARY) -> Weapon.Shot:
	var shot := Weapon.Shot.new()
	shot.kind = game.weapon.kind
	shot.form = game.weapon.form
	shot.source = source
	shot.eye = game.player.chest()
	shot.heading = shot.eye.direction_to(game.run.center(on))
	var hit := Weapon.Damage.new()
	hit.raw = raw
	shot.base = raw
	hit.counts[Weapon.Zone.CORE if core else Weapon.Zone.BODY] = 1
	shot.hits[on as Target] = hit
	var impact := Weapon.Impact.new()
	impact.point = game.run.center(on)
	impact.victim = on
	impact.hit = true
	shot.impacts.append(impact)
	game._round_landed(shot, game.run.center(on))
	return shot

func lost(enemy: Enemy) -> int:
	return enemy.maximum - enemy.hp

# --- Rules ---------------------------------------------------------------

func test_curve() -> void:
	expect(Levels.level_at(0) == 1 and Levels.level_at(99) == 1 and Levels.level_at(100) == 2, "level 2 at the first step")
	for level in range(2, 31):
		expect(Levels.level_at(Levels.needed(level)) == level and Levels.level_at(Levels.needed(level) - 1) == level - 1, "threshold of level %d" % level)
		expect(level == 2 or Levels.step(level - 1) > Levels.step(level - 2), "level %d asks for more" % level)
	var now := Experience.new()
	var rises: Array[int] = []
	now.rose.connect(func(level: int) -> void: rises.append(level))
	now.set_total(Levels.needed(4) + 30)
	expect(now.level == 4 and now.pending() == 3 and rises == [2, 3, 4], "several levels at once")
	expect(is_equal_approx(now.progress(), 30.0 / Levels.step(4)), "what is left over carries on")
	now.set_total(Levels.needed(4) + 30)
	now.set_total(5)
	expect(now.level == 4 and rises.size() == 3, "hearing it again or late changes nothing")
	now.set_total(99999999)
	expect(now.level == 30 and now.pending() == 29 and now.full() and now.progress() == 1.0, "level 30 is the end, with 29 picks")
	expect(Levels.points(5) == 0 and Levels.points(6) == 1 and Levels.points(23) == 3 and Levels.points(24) == 4 and Levels.points(30) == 4, "evolution points")
	finished += 1

func test_data() -> void:
	var families := {}
	for id: String in Build.UPGRADES:
		var record: Dictionary = Build.UPGRADES[id]
		families[record.family] = families.get(record.family, 0) + 1
		expect(Glyphs.LIST.has(id), "a picture for " + id)
		var model := UpgradeArt.mesh(id, UpgradePicture.field(id))
		expect(model != null, "a model for " + id)
		if model:
			var room := model.get_aabb()
			expect(room.position.x > -2.0 and room.end.x < 2.0 and room.end.y < 1.35 and room.size.y > 0.5, "the model of %s fits its card (%s)" % [id, room])
		expect(Build.RARITIES.has(record.rarity) and Build.FAMILIES.has(record.family), "the kind of " + id)
		for mod: Array in record.mods:
			expect(Stats.TABLE.has(mod[0]) and ["flat", "add", "times", "cut"].has(mod[1]) and record.stats.has(mod[2]), "a modifier of " + id)
			if mod.size() > 3:
				game.run and game.run.strength(mod[3])
		for other: String in record.excludes:
			expect(Build.UPGRADES.has(other), id + " excludes an upgrade that exists")
		for tag: String in record.needs:
			expect(Build.UPGRADES.keys().any(func(other: String) -> bool: return other == tag or other != id and Build.UPGRADES[other].tags.has(tag) and Build.UPGRADES[other].needs.is_empty()), "%s can get the %s it needs" % [id, tag])
		for level in range(1, Build.top_level(id) + 1):
			expect(reads_well(Build.detail(id, level)), "the text of %s %d" % [id, level])
		for key: String in record.stats:
			expect(record.stats[key].size() >= 1 and record.stats[key].size() <= Build.top_level(id), "%s has values of %s for its levels" % [id, key])
		for owned in Build.top_level(id):
			expect(reads_well(Build.preview(id, owned, "#fff", "#000")), "the card of %s over %d" % [id, owned])
	for family in Build.FAMILIES:
		expect(families[family] >= 9, "enough of " + family)
	var paths := {"Weapon": 0, "Exploit": 0, "Movement": 0, "Passive": 0}
	for path: String in Evolutions.DATA:
		paths[Evolutions.DATA[path].slot] += 1
		expect(Glyphs.LIST.has(path), "a picture for " + path)
		expect(Evolutions.DATA[path].tiers.size() == 3, "three tiers of " + path)
		for tier in range(1, 4):
			expect(Evolutions.title(path, tier) != "" and reads_well(Evolutions.detail(path, tier)), "the text of %s %d" % [path, tier])
	for part: String in Build.Classes.PARTS:
		expect(reads_well(Build.Classes.detail(part)), "the text of " + part)
	expect(paths == {"Weapon": 4, "Exploit": 1, "Movement": 1, "Passive": 1}, "seven paths")
	finished += 1

func test_offers() -> void:
	for gun in 4:
		var rng := RandomNumberGenerator.new()
		var again := RandomNumberGenerator.new()
		var seen := {}
		var rarity := {}
		for run in 60:
			rng.seed = run
			again.seed = run
			var build := Build.new()
			var twin := Build.new()
			build.gun = gun as Weapon.Kind
			twin.gun = gun as Weapon.Kind
			for i in 29:
				var cards := build.offer(rng)
				expect(cards == twin.offer(again), "the same seed deals the same cards")
				expect(cards.size() == 3, "three cards at level %d" % (i + 2))
				for card in cards:
					expect(cards.count(card) == 1 and build.eligible(card) and build.level(card) < Build.top_level(card), "a fair card: " + card)
					seen[card] = true
					rarity[Build.rarity(card)] = rarity.get(Build.rarity(card), 0) + 1
				build.add(cards[i % 3])
				twin.add(cards[i % 3])
		var fitting: Array = Build.UPGRADES.keys().filter(func(id: String) -> bool:
			var build := Build.new()
			build.gun = gun as Weapon.Kind
			return build.fits(id))
		for id: String in fitting:
			expect(seen.has(id), "%s turns up with the %s" % [id, Weapon.NAMES[gun]])
		expect(rarity.Common > rarity.Rare and rarity.Rare > rarity.Epic and rarity.Epic > rarity.Legendary, "rarer kinds are rarer: %s" % rarity)
	# Everything taken, so there is nothing left to offer.
	var full := Build.new()
	var rng := RandomNumberGenerator.new()
	for i in 400:
		var cards := full.offer(rng)
		if cards.is_empty():
			break
		expect(cards.size() <= 3, "a short pool still deals")
		full.add(cards[0])
	expect(full.offer(rng).is_empty(), "the pool runs out cleanly")
	for favour in ["Rare", "Epic"]:
		for i in 40:
			for card in Build.new().offer(rng, favour):
				expect(Build.RARITIES.find(Build.rarity(card)) >= Build.RARITIES.find(favour), "%s or better" % favour)
	finished += 1

func test_stacking() -> void:
	var stats := Stats.new()
	stats.rebuild({} as Dictionary[String, int])
	for stat: String in Stats.TABLE:
		expect(is_equal_approx(stats.value(stat), Stats.TABLE[stat][1]), "the base of " + stat)
	var everything: Dictionary[String, int] = {}
	for id: String in Build.UPGRADES:
		everything[id] = Build.top_level(id)
	stats.rebuild(everything)
	var all := func(_when: String) -> float: return 1.0
	for stat: String in Stats.TABLE:
		var now := stats.value(stat, all)
		expect(now >= Stats.TABLE[stat][2] and now <= Stats.TABLE[stat][3], "%s stays in its limits" % stat)
	# The same upgrades in another order give exactly the same numbers.
	var ids := everything.keys()
	ids.reverse()
	var turned: Dictionary[String, int] = {}
	for id: String in ids:
		turned[id] = everything[id]
	var other := Stats.new()
	other.rebuild(turned)
	for stat: String in Stats.TABLE:
		expect(stats.value(stat, all) == other.value(stat, all), "the order does not matter to " + stat)
	# Applying a build twice changes nothing.
	await quiet()
	for id in ["quick_step", "reinforced_core", "expanded_memory", "low_gravity"]:
		game.run.take(id)
	var before := [game.motion.run_speed, game.player.max_health, game.weapon.capacity, game.motion.jump]
	game.run._apply()
	game.run._apply()
	expect(before == [game.motion.run_speed, game.player.max_health, game.weapon.capacity, game.motion.jump], "applying twice does not stack")
	finished += 1

func test_distributions() -> void:
	var valid := 0
	for weapon in 5:
		for exploit in 5:
			for movement in 5:
				for passive in 5:
					var want := [weapon, exploit, movement, passive]
					if weapon + exploit + movement + passive != 4:
						continue
					var build := Build.new()
					for slot in 4:
						for i in want[slot]:
							build.evolve(Evolutions.SLOTS[slot])
					if want.max() > 3:
						expect(build.spent() == 3, "no fourth tier")
						continue
					valid += 1
					expect(build.spent() == 4 and Evolutions.SLOTS.map(build.tier) == want, "distribution %s" % [want])
	expect(valid == 31, "31 ways to spend four points, not %d" % valid)
	# A run refuses what has not been earned.
	await quiet()
	expect(not game.run.evolve("Weapon") and game.run.build.spent() == 0, "no points, no evolution")
	game.run.experience.set_total(Levels.needed(12))
	expect(game.run.points() == 2 and game.run.evolve("Exploit") and game.run.evolve("Exploit") and not game.run.evolve("Exploit"), "two points at level 12")
	expect(game.run.build.tier("Exploit") == 2, "in order")
	finished += 1

func test_order() -> void:
	var ids := ["quick_step", "raw_power", "bank_shot", "glass_cannon", "momentum", "efficiency"]
	var results := []
	for turn in 2:
		await quiet()
		var steps := ids + Evolutions.SLOTS
		if turn == 1:
			steps.reverse()
		game.run.spare_points = 4
		for each: String in steps:
			if Evolutions.SLOTS.has(each):
				game.run.evolve(each)
			else:
				game.run.take(each)
		var now := []
		for stat: String in Stats.TABLE:
			now.append(game.run.value(stat))
		now.append_array([game.weapon.form, game.motion.run_speed, game.player.extra_dashes, game.player.max_health, game.weapon.capacity])
		results.append(now)
	expect(results[0] == results[1], "the order of choices does not change the build")
	finished += 1

# Every Space pays its plan, whatever the size of the group.
func test_budget() -> void:
	for party in [1, 4]:
		await quiet()
		var hunt = game.wave_spawner
		for space in range(1, Levels.route().size() + 1):
			hunt.space = space
			hunt.start()
			hunt.party = party
			for wave in range(1, hunt.WAVE_COUNT + 1):
				hunt._begin_wave(wave)
				var due := 0.0
				for archetype: String in hunt._due:
					due += floori(hunt._unit * hunt.WORTH[archetype]) * hunt._due[archetype]
				expect(hunt.earned + due <= hunt._goal and hunt.earned + due > hunt._goal - hunt.wave_size - 1, "wave %d-%d is paid by its machines" % [space, wave])
				hunt.earned = hunt._goal
			hunt.settle()
			expect(Levels.level_at(hunt.earned) == Levels.target(space), "Space %d ends at level %d with %d players" % [space, Levels.target(space), party])
		hunt.party = 1
		hunt.stop()
	expect(Levels.points(Levels.target(3)) == 4, "the last evolution comes before the last Agent")
	# Machines that turn up on their own are worth nothing.
	await quiet()
	var enemy := dummy(Vector3(0, 0, -8), 10, "SKITTERER")
	var before: int = game.wave_spawner.earned
	land(enemy, 500.0)
	await step()
	expect(enemy.hp <= 0 and game.wave_spawner.earned == before, "a summoned machine pays nothing")
	finished += 1

func test_choices() -> void:
	await quiet()
	var run = game.run
	expect(run.state == run.State.FIGHTING and run.build.pieces() == 0, "a run starts without a choice")
	game.wave_spawner.earned = Levels.needed(7)
	await step()
	expect(run.experience.level == 7 and run.experience.pending() == 6 and not run.halted(), "levels wait for a break")
	run._owe_offer(DT * 0.5)
	await step()
	for i in 6:
		expect(run.state == run.State.CHOOSING and run.offer.size() == 3 and not run.evolving, "choice %d" % i)
		var cmd := Command.new()
		cmd.choice = 1
		await step(cmd)
	expect(run.evolving and run.points() == 1 and run.build.pieces() == 6, "then the evolution")
	var cmd := Command.new()
	cmd.choice = 9
	await step(cmd)
	expect(not run.halted() and run.points() == 1, "it can wait")
	run._owe_offer(DT * 0.5)
	await step()
	expect(run.evolving, "and comes back after the next wave")
	cmd = Command.new()
	cmd.choice = 2
	await step(cmd)
	expect(run.build.tier("Exploit") == 1 and run.points() == 0 and not run.halted(), "spent")
	finished += 1

# --- Glitch --------------------------------------------------------------

func test_emp() -> void:
	await quiet()
	var run = game.run
	var near := dummy(Vector3(0, 0, -7))
	var far := dummy(Vector3(0, 0, -30))
	await use()
	expect(run.exploit.charges == 0, "a charge is spent")
	await wait(0.4)
	expect(lost(near) >= 80 and lost(near) <= 100 and lost(far) == 0, "the pulse hits what is close, for %d" % lost(near))
	expect(near.slow_left > 0.0 and near.slowed > 0.3 and run.passive.marked(near) and not run.passive.marked(far), "slowed and marked")
	var once := lost(near)
	await use()
	await wait(0.4)
	expect(lost(near) == once, "nothing without a charge")
	run.exploit.refund(100.0)
	await step()
	expect(run.exploit.charges == 1, "back after its cooldown")
	await wait(2.2)
	expect(not run.passive.marked(near), "marks fade")
	tiers(0, 1)
	await use()
	await wait(0.4)
	var first := lost(near) - once
	await wait(2.2)
	expect(absf(lost(near) - once - first * 1.5) <= 2.0, "the echo does half: %d then %d" % [first, lost(near) - once])
	finished += 1

func test_field() -> void:
	await quiet()
	var run = game.run
	tiers(0, 3)
	var pack: Array[Enemy] = []
	for i in 4:
		pack.append(dummy(Vector3(-6 + i * 4, 0, -5), 100000, "SKITTERER"))
	var agent := dummy(Vector3(5, 0, 5), 100000, "ADMINISTRATOR")
	for enemy in pack:
		enemy.dormant = false
	await use()
	expect(run.exploit.fields.size() == 1, "a field opens")
	await wait(1.0)
	var spread := 0.0
	for enemy in pack:
		spread = maxf(spread, enemy.position.distance_to(run.exploit.fields[0].at))
	expect(spread < 6.5, "it pulls them in: %.1f m" % spread)
	expect(agent.slow_left > 0.0, "Agents only slow down")
	await wait(0.8)
	var before := lost(pack[0])
	await wait(1.0)
	expect(run.exploit.fields.is_empty() and lost(pack[0]) - before > 150, "the collapse pays for a crowd: %d" % (lost(pack[0]) - before))
	finished += 1

func test_statuses() -> void:
	await quiet()
	var agent := dummy(Vector3(0, 0, -12), 100000, "ADMINISTRATOR")
	agent.slow(0.4, 2.0)
	expect(is_equal_approx(agent.slowed, 0.2), "an Agent shakes off half")
	agent.seize(1.0)
	expect(agent.seized == 0.0 and agent.slow_left > 0.0, "and is never held")
	var small := dummy(Vector3(6, 0, -8), 100000, "SKITTERER")
	small.dormant = false
	small.seize(0.5)
	var at := small.position
	await wait(0.3)
	expect(small.position.distance_to(at) < 0.3, "held still")
	await wait(0.4)
	small.seize(0.5)
	expect(small.seized == 0.0, "not twice in a row")
	finished += 1

func test_dash() -> void:
	await quiet()
	var run = game.run
	dummy(Vector3(0, 0, -3))
	var cmd := Command.new()
	cmd.dash_pressed = true
	cmd.move = Vector2(0, -1)
	await step(cmd)
	expect(game.player.dash_started and game.player.phasing > 0.0, "the dash phases")
	game.player.protection = 0.0
	var health := game.player.health
	game.hurt(game.player, 20, "WEAVER")
	game._touched(game.player, 20, "SKITTERER")
	expect(game.player.health == health, "through bolts and machines")
	game.hurt(game.player, 20, "WARDEN", true)
	expect(game.player.health < health, "but not through the floor")
	await wait(0.6)
	expect(game.player.phasing == 0.0, "and only for the dash")
	expect(run.dash.copies.is_empty(), "no copy without the evolution")
	finished += 1

func test_copies() -> void:
	await quiet()
	var run = game.run
	tiers(0, 0, 1)
	var enemy := dummy(Vector3(0, 0, -14))
	run.dash._leave_copy()
	expect(run.dash.copies.size() == 1, "a copy stays behind")
	run.dash._leave_copy()
	expect(run.dash.copies.size() == 1, "only one at the first tier")
	await wait(1.0)
	expect(lost(enemy) > 0 and run.ledger.get(Source.Kind.CLONE, 0.0) > 0.0 and run.shots_hit == 0, "it shoots, and does not count as the player")
	await wait(1.3)
	expect(run.dash.copies.is_empty(), "then it is gone")
	tiers(0, 1, 3)
	expect(game.player.extra_dashes == 1, "a second dash")
	for i in 5:
		run.dash._leave_copy()
	expect(run.dash.copies.size() == 3, "three copies at most")
	run.exploit.refill()
	await use()
	expect(run.exploit.waves.size() == 4, "each repeats the Exploit once: %d" % run.exploit.waves.size())
	await wait(0.5)
	expect(run.exploit.charges == 0 and run.exploit.waves.is_empty() and run.exploit.echoes.size() == 4, "and nothing repeats a repeat")
	await wait(2.5)
	expect(run.exploit.waves.is_empty() and run.exploit.echoes.is_empty() and run.dash.copies.is_empty(), "it all ends")
	finished += 1

func test_desync() -> void:
	await quiet()
	var run = game.run
	var first := dummy(Vector3(0, 0, -8))
	var second := dummy(Vector3(5, 0, -8))
	land(first)
	var plain := lost(first)
	run.passive.mark(first)
	land(first)
	expect(absf(lost(first) - plain - plain * 1.10) <= 1.5, "Desync adds 10% shot damage")
	var before_upgrade := lost(first)
	tiers(0, 0, 0, 1)
	run.passive.mark(first)
	land(first)
	expect(absf(lost(first) - before_upgrade - plain * 1.25) <= 1.5, "Vulnerability raises the shot bonus to 25%")
	expect(lost(second) == 0, "and nothing to the others")
	tiers(0, 0, 0, 3)
	run.passive.mark(first)
	run.passive.mark(second)
	var before := lost(first)
	land(first)
	var dealt := lost(first) - before
	expect(absf(lost(second) - dealt * 0.15) <= 1.5, "marked enemies share it: %d of %d" % [lost(second), dealt])
	expect(lost(first) - before == dealt, "and it does not come back")
	var weak := dummy(Vector3(-4, 0, -8), 10)
	var close := dummy(Vector3(-6, 0, -8))
	run.passive.clear()
	run.passive.mark(weak)
	land(weak)
	expect(weak.hp <= 0 and run.passive.marked(close), "a marked kill passes it on")
	finished += 1

# --- Weapons -------------------------------------------------------------

func test_carbine() -> void:
	await quiet()
	var run = game.run
	var enemy := dummy(Vector3(0, 0, -14))
	dummy(Vector3(5, 0, -14))
	for tier in [1, 2, 3]:
		tiers(tier)
		run._smart_hits = 0
		run._smart_rounds = 2
		run.ledger.clear()
		for i in 4:
			land(enemy)
		expect(game.rounds.rounds.is_empty(), "four hits are not enough")
		land(enemy)
		expect(game.rounds.rounds.size() == 1, "the fifth calls one round")
		expect(game.rounds.rounds[0].shot.missile == (tier == 3), "a missile only at tier 3")
		await wait(1.5)
		expect(game.rounds.rounds.is_empty() and run.ledger.get(Source.Kind.SMART, 0.0) > 0.0, "it lands")
		expect((run.ledger.get(Source.Kind.BLAST, 0.0) > 0.0) == (tier > 1), "and explodes from tier 2")
		expect(run._smart_hits == 0, "without counting towards the next")
	run._smart_hits = 0
	land(enemy, 100.0, true)
	expect(run._smart_hits == 2, "cores count twice: %d" % run._smart_hits)
	finished += 1

func test_shotgun() -> void:
	await quiet(Weapon.Kind.SHOTGUN)
	var run = game.run
	tiers(3)
	expect(game.weapon.form == Weapon.Form.DOUBLE, "both barrels")
	var slugs := 0
	for i in 6:
		var shot := Weapon.Shot.new()
		shot.kind = Weapon.Kind.SHOTGUN
		shot.form = game.weapon.form
		shot.impacts.append(Weapon.Impact.new())
		for more: Weapon.Shot in run.shot_fired(shot):
			slugs += int(more.form == Weapon.Form.SLUG)
	expect(slugs == 2, "a slug with every third blast")
	var enemy := dummy(Vector3(0, 0, -6))
	var other := dummy(Vector3(4, 0, -6))
	var shot := Weapon.Shot.new()
	shot.kind = Weapon.Kind.SHOTGUN
	shot.form = Weapon.Form.DOUBLE
	shot.eye = game.player.chest()
	shot.heading = Vector3.FORWARD
	var hit := Weapon.Damage.new()
	hit.raw = 100.0
	hit.counts[0] = 9
	shot.hits[enemy as Target] = hit
	shot.impacts.append(Weapon.Impact.new())
	game._round_landed(shot, run.center(enemy))
	expect(lost(other) == 25, "a full hit breaks into fragments: %d" % lost(other))
	finished += 1

func test_bow() -> void:
	await quiet(Weapon.Kind.BOW)
	var run = game.run
	var first := dummy(Vector3(0, 0, -10))
	var second := dummy(Vector3(5, 0, -10))
	tiers(1)
	land(first)
	land(second)
	expect(lost(first) >= 129 and lost(first) <= 131, "linked enemies share a hit: %d" % lost(first))
	tiers(2)
	land(second)
	run._arrow_hits = 2
	land(first)
	expect(game.rounds.rounds.size() == 2, "the third hit calls an arrow for each: %d" % game.rounds.rounds.size())
	await wait(1.5)
	expect(game.rounds.rounds.is_empty() and run._arrow_hits < 2, "and called arrows do not call more")
	tiers(3)
	expect(game.weapon.form == Weapon.Form.VOLLEY, "the volley")
	finished += 1

func test_blaster() -> void:
	await quiet(Weapon.Kind.BLASTER)
	var run = game.run
	var enemy := dummy(Vector3(0, 0, -12))
	tiers(1)
	land(enemy)
	expect(run._blasts.size() == 4, "four smaller bursts")
	await wait(1.0)
	expect(run._blasts.is_empty(), "that end")
	tiers(3)
	expect(game.weapon.form == Weapon.Form.SINKHOLE, "the sinkhole stays")
	land(enemy)
	land(enemy)
	expect(run._blasts.filter(func(next) -> bool: return next.on == enemy).size() == 1, "one charge on each enemy")
	var before := lost(enemy)
	await wait(1.4)
	expect(lost(enemy) > before and run._blasts.is_empty(), "it goes off")
	finished += 1

# Effects may set each other off, but never without end.
func test_limits() -> void:
	await quiet()
	var run = game.run
	for id: String in Build.UPGRADES:
		if run.build.fits(id):
			run.build.set_level(id, Build.top_level(id))
	run._changed()
	tiers(3, 3, 3, 3)
	expect(run.exploit.cooldown() >= 3.0, "the Exploit always has a cooldown: %.1f" % run.exploit.cooldown())
	expect(run.value("taken") >= 0.4 and run.value("crit_chance") <= 60.0, "limits hold with everything")
	for i in 30:
		var small := dummy(Vector3(-9 + (i % 10) * 2, 0, -8 - (i / 10) * 2), 300, "SKITTERER")
		small.dormant = true
	var big := dummy(Vector3(0, 0, -6))
	game.player.health = 1
	for i in 60:
		run.exploit.refund(0.0)
		if i % 10 == 0:
			run.dash._leave_copy()
			await use()
		if big.hp > 0:
			land(big, 40.0, i % 3 == 0)
		await step()
		expect(run._budget > -80, "the budget holds")
	var healed: int = game.player.health
	expect(healed < game.player.max_health, "healing is limited: %d" % healed)
	expect(game.rounds.rounds.size() < 60, "rounds do not multiply: %d" % game.rounds.rounds.size())
	await wait(6.0)
	expect(run._blasts.size() <= 1 and run._pools.is_empty() and run.exploit.fields.is_empty(), "everything settles")
	expect(game.weapon.interval(game.tune) / game.weapon.haste > 0.02, "a rate of fire that can exist")
	finished += 1

func test_reset() -> void:
	await quiet()
	var run = game.run
	run.dev("level10")
	await step()
	tiers(2, 1, 1, 0)
	run.take("quick_step")
	run.take("low_gravity")
	run.take("reinforced_core")
	run.dash._leave_copy()
	var fast: float = game.motion.run_speed
	game.reset()
	await physics_frame
	run = game.run
	expect(run.experience.level == 1 and run.experience.pending() == 0 and game.wave_spawner.earned == 0, "back to level 1")
	expect(run.build.spent() == 0 and run.build.pieces() == 0 and run.points() == 0 and run.spare_points == 0, "nothing carries over")
	expect(game.motion.run_speed < fast and game.player.max_health == 100 and game.player.extra_dashes == 0 and game.player.extra_jumps == 0, "the body is back to normal")
	expect(run.dash.copies.is_empty() and game.weapon.form == Weapon.Form.NONE and run.ledger.is_empty(), "so is the rest")
	finished += 1

func test_dev() -> void:
	await quiet()
	var run = game.run
	for action in ["level", "level10", "random", "refill", "group", "large", "agent"]:
		run.dev(action)
		await step()
	expect(run.developer_changed and run.experience.level == 12, "levels on demand")
	# An Agent from this page is only for practice.
	var guest := game._spawn_wave_enemy("ADMINISTRATOR", Vector3(0, 0.05, -12))
	guest.sparring = true
	guest.dormant = false
	guest.arriving = 0.0
	guest.present_hit(false, guest.slay(), game.fx)
	await step()
	expect(guest.hp <= 0 and not run._between, "beating a sent Agent does not end the Space")
	game.use_dev_tool("tiers", "2/2/0/0")
	expect(Evolutions.SLOTS.map(run.build.tier) == [2, 2, 0, 0], "a preset")
	run.dev_clear()
	expect(run.build.pieces() == 0 and run.build.spent() == 0, "an empty build")
	game.menu.show_dev(run)
	game.sheet.present(run)
	game.sheet.hide()
	finished += 1

# Random builds against a real crowd, for errors that only combinations cause.
func test_soak(gun := -1) -> void:
	for turn in 8:
		if gun >= 0 and turn % 4 != gun:
			continue
		await quiet((turn % 4) as Weapon.Kind)
		var run = game.run
		run._luck.seed = turn * 37 + 5
		game.wave_spawner.earned = Levels.needed(30 if turn > 3 else 14)
		await step()
		run.dev_random()
		game.menu.immortal = true
		for i in 16:
			var enemy: Enemy = game._spawn_wave_enemy(["SKITTERER", "WEAVER", "STRIDER", "SKITTERER"][i % 4], Vector3(-15 + i * 2, 1, -14))
			game.wave_spawner.live_enemies.append(enemy)
		for i in 900:
			var cmd := Command.new()
			cmd.fire = not game.weapon.fully_drawn()
			cmd.move = Vector2(sin(i * 0.02), -cos(i * 0.013))
			cmd.exploit = i % 60 == 0
			cmd.dash_pressed = i % 90 == 45
			cmd.jump = i % 75 == 10
			var prey: Array[Enemy] = run.nearest(game.player.chest(), 60.0, 1, [] as Array[Enemy])
			if not prey.is_empty():
				var way: Vector3 = (run.center(prey[0]) - game.cam.global_position).normalized()
				game.cam.yaw = atan2(-way.x, -way.z)
				game.cam.pitch = asin(way.y)
			else:
				# A strong build clears the crowd before a slow gun gets its first shot off.
				game.wave_spawner.live_enemies.append(game._spawn_wave_enemy("STRIDER", Vector3(0, 1, -14)))
			await step(cmd)
		expect(run.shots_hit > 0, "the build in turn %d can fight" % turn)
		expect(is_finite(game.player.position.length()), "and stays in the world")
	game.menu.immortal = false
	finished += 1
