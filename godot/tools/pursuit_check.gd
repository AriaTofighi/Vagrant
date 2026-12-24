extends SceneTree

# Headless check that running away in a straight line stops working from Tier 3,
# that turning still does, and that lower tiers keep their pace.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Difficulty = preload("res://tuning/difficulty.gd")
const Enemy = preload("res://combat/enemy.gd")
const Weaver = preload("res://combat/enemies/weaver.gd")
const DT := 1.0 / 120.0
const SIDE := 13.3

var game: Practice
var failures := 0
var finished := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var pick := Command.new()
	pick.choice = 1
	game.step_local(pick, DT)
	await physics_frame
	game.wave_spawner.stop()
	await run()
	expect(finished, "ran to completion")
	game.fx.audio.clear()
	print("PURSUIT_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func spawn(id: String, at: Vector3, tier: int) -> Enemy:
	for enemy in game.enemies.duplicate():
		game.remove_enemy(enemy)
	game.projectiles.clear()
	game.active_difficulty = Difficulty.for_tier(tier)
	return game._spawn_wave_enemy(id, at)

# Run from a Skitterer that is ready to pounce. Turning starts as it leaps.
func pounce_lands(tier: int, turn: bool) -> bool:
	var p := game.player
	var it := spawn("SKITTERER", Vector3(0, 0.02, 0), tier)
	it.set("cooldown", 0.0)
	var speed: float = game.motion.sprint_speed
	p.position = Vector3(0, 0.02, 4.0)
	p.velocity = Vector3(0, 0, speed)
	p.health = 100
	p.protection = 0.0
	var began := false
	for i in 180:
		var state: int = it.get("state")
		if state == 1 and it.timer <= 0.12 and turn or began and turn:
			began = true
			p.velocity = Vector3(SIDE, 0, 0)
		p.position += p.velocity * DT
		it.tick(DT, game.players, game.fx, false)
		await physics_frame
		if p.health < 100:
			return true
		if state == 3:
			return false
	expect(false, "Tier %d pounce happens" % tier)
	return false

func run() -> void:
	var sprint: float = game.motion.sprint_speed
	for tier in 6:
		var it := spawn("SKITTERER", Vector3(0, 0.02, 0), tier)
		var pace: float = it.call("_run_speed")
		expect((pace >= sprint) == (tier >= 3), "Tier %d Skitterer pace %.1f" % [tier, pace])
		expect(pace < game.motion.dash_carry_speed, "a dash outruns Tier %d" % tier)
		var straight := await pounce_lands(tier, false)
		var turned := await pounce_lands(tier, true)
		print("tier %d pace %.1f straight=%s turned=%s" % [tier, pace, straight, turned])
		expect(straight or tier < 3, "Tier %d pounce catches a straight retreat" % tier)
		expect(not turned, "turning beats a Tier %d pounce" % tier)

		var weaver := spawn("WEAVER", Vector3(0, 10, 0), tier) as Weaver
		game.step_local(Command.new(), DT)
		await physics_frame
		var scale: float = game.active_difficulty.bolt_scale
		expect(is_equal_approx(game.projectiles.haste, scale), "Tier %d bolt speed" % tier)
		if tier < 3:
			expect(scale == 1.0, "Tier %d bolts are unchanged" % tier)
			continue
		# A stream shot at someone circling at a sprint, and someone backing off.
		var origin := Vector3(0, 8, 0)
		for course: Vector3 in [Vector3(sprint, 0, 0), Vector3(0, 0, sprint * 0.5)]:
			var from := Vector3(0, 1, 20)
			var at := weaver._intercept(origin, from, course)
			var flight := origin.distance_to(at) / (Weaver.STREAM_SPEED * scale)
			var missed := at.distance_to(from + course * flight)
			print("  bolt misses %s by %.2f m" % [course, missed])
			if flight < Weaver.FULL_LEAD_TIME:
				expect(missed < 0.8, "Tier %d stream meets a steady course" % tier)
	finished = true
