extends SceneTree

# Headless encounter check: every Free Practice preset at Tier 0 and Tier 5
# spawns the right squad inside the combat deck, wired to the director and
# hazards. Live stepping keeps telegraph starts at least director_stagger
# apart, leaving the deck clears hazards and stands the squad down, and a
# full squad kill resets the encounter.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Course = preload("res://course.gd")
const DT := 1.0 / 120.0
const TICKS := 360
const EXPECTED := {
	Practice.Squads.Squad.FULL_TRIAD: ["KESTREL", "STRIDER", "WARDEN"],
	Practice.Squads.Squad.STRIDER: ["STRIDER"],
	Practice.Squads.Squad.KESTREL: ["KESTREL"],
	Practice.Squads.Squad.WARDEN: ["WARDEN"],
	Practice.Squads.Squad.CROSSFIRE: ["KESTREL", "KESTREL", "STRIDER", "WARDEN"],
}

var game: Practice
var failures: Array[String] = []
var finished := false
var telegraphs := 0
var closest_gap := INF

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
	await run()
	expect(finished, "check ran to completion")
	print("telegraph starts=%d closest gap=%.3f s" % [telegraphs, closest_gap])
	game.fx.audio.clear()
	print("PASS" if failures.is_empty() else "FAIL")
	for failure in failures:
		print("  - ", failure)
	quit(0 if failures.is_empty() else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL ", label)
		failures.append(label)

# Open deck between the Strider and Warden spawns, within slam range.
func deck_spot() -> Vector3:
	return game.course.combat_offset + Vector3(0, .02, -90)

func place(at: Vector3) -> void:
	game.player.position = at
	game.player.velocity = Vector3.ZERO
	game.player.reset_physics_interpolation()

func step(cmd := Command.new()) -> void:
	game.player.health = 100
	game.step_local(cmd, DT)
	await physics_frame

func select(preset: int, tier: int) -> void:
	game.menu.practice_encounter = preset
	game.menu.practice_tier = tier
	game.configure_practice()
	await physics_frame

func run() -> void:
	expect(game.enemies.is_empty(), "automated Practice starts with an empty deck")
	game.rebuild_encounter()
	expect(game.enemies.size() == 3, "default preset is the Full Triad")
	expect(game.hazards.fx == game.fx, "hazards use the practice effects")
	expect(game.hazards.incoming.is_connected(game.hurt), "hazard hits reach hurt()")
	var bounds: AABB = game.course.combat_arena_bounds()
	expect(bounds.size == Vector3(Course.ARENA_WIDTH, 32, Course.ARENA_DEPTH), "combat_arena_bounds size")
	for preset: int in EXPECTED:
		for tier: int in [0, 5]:
			await check_preset(preset, tier, bounds)
	await check_reset()
	finished = true

func check_preset(preset: int, tier: int, bounds: AABB) -> void:
	var tag := "%s tier %d" % [Practice.Squads.SQUADS[preset].name, tier]
	game.menu.immortal = false
	game.menu.instant_respawn = true
	await select(preset, tier)
	var kinds := []
	for enemy in game.enemies:
		kinds.append(enemy.archetype)
		expect(bounds.has_point(enemy.position), "%s: %s spawns inside the arena %s" % [tag, enemy.archetype, enemy.position])
		expect(enemy.director == game.director and enemy.hazards == game.hazards, "%s: %s wired to director and hazards" % [tag, enemy.archetype])
		expect(enemy.difficulty.tier == tier, "%s: %s uses the tier profile" % [tag, enemy.archetype])
		expect(enemy.incoming.is_connected(game._touched), "%s: %s hits reach hurt()" % [tag, enemy.archetype])
		expect(enemy in game.targets, "%s: %s registered for weapon traces" % [tag, enemy.archetype])
		expect(enemy.hp == enemy.maximum and enemy.maximum > 0, "%s: %s at full health" % [tag, enemy.archetype])
	kinds.sort()
	expect(kinds == EXPECTED[preset], "%s: squad %s" % [tag, kinds])
	expect(game.director.difficulty.tier == tier, "%s: director difficulty" % tag)
	expect(game.director.enemies.size() == game.enemies.size(), "%s: director enemy list in sync" % tag)
	expect(game.hud.enemies.size() == game.enemies.size(), "%s: HUD enemy list in sync" % tag)
	var profile := game.active_difficulty
	expect(is_equal_approx(game.tune.front_multiplier, profile.armor_multiplier)
		and is_equal_approx(game.tune.weak_multiplier, profile.weak_multiplier), "%s: weapon multipliers follow the tier" % tag)

	# Fight on the deck. Strafe in alternating directions and pull the player
	# back to the middle of the deck every second.
	place(deck_spot())
	var previous := -INF
	var labelled := false
	var stagger: float = game.director.stagger()
	for i in TICKS:
		if i % 120 == 0:
			place(deck_spot())
		var cmd := Command.new()
		cmd.move = Vector2.RIGHT if (i / 90) % 2 == 0 else Vector2.LEFT
		await step(cmd)
		if i == 2:
			expect(game._combat_active, "%s: combat activates on the deck" % tag)
		var started: float = game.director.last_attack_time()
		if started == -INF:
			previous = -INF
		elif started != previous:
			telegraphs += 1
			if previous != -INF:
				var gap := started - previous
				closest_gap = minf(closest_gap, gap)
				expect(gap >= stagger - 1e-6, "%s: telegraphs %.3f s apart (stagger %.2f)" % [tag, gap, stagger])
			previous = started
		expect(game.director.telegraphing() <= 2, "%s: at most two telegraphs at once" % tag)
		for enemy in game.enemies:
			labelled = labelled or enemy.threat_label != ""
	expect(labelled, "%s: the squad shows a threat cue while fighting" % tag)

	# Leave the deck with a live hazard in the pool.
	game.hazards.spawn_shockwave(game.enemies[0].position, 24.0, 19.0, 1.4, 1.15, 10)
	place(Vector3(0, 4.02, 7))
	await step()
	expect(not game._combat_active, "%s: leaving the deck ends combat" % tag)
	expect(game.hazards.active_count() == 0, "%s: leaving the deck clears hazards" % tag)
	expect(game.director.telegraphing() == 0, "%s: leaving the deck releases tokens" % tag)
	for enemy in game.enemies:
		expect(enemy.threat_label == "" and not enemy.threat_urgent, "%s: %s stands down" % [tag, enemy.archetype])

func check_reset() -> void:
	await select(Practice.Squads.Squad.FULL_TRIAD, 0)
	for instant: bool in [true, false]:
		game.menu.instant_respawn = instant
		place(deck_spot())
		await step()
		for enemy in game.enemies:
			enemy.damage(enemy.maximum)
		expect(game.enemies.all(func(enemy) -> bool: return enemy.hp == 0), "squad killed")
		var revived := -1
		for i in 240:
			place(deck_spot())
			await step()
			if game.enemies.all(func(enemy) -> bool: return enemy.hp == enemy.maximum and enemy.visible):
				revived = i
				break
		if instant:
			expect(revived == 0, "instant respawn resets the squad on the next tick (tick %d)" % revived)
		else:
			var beat := revived * DT
			expect(revived > 0 and absf(beat - Practice.CLEAR_BEAT) <= 2 * DT, "squad resets after the %.1f s beat (%.3f s)" % [Practice.CLEAR_BEAT, beat])
