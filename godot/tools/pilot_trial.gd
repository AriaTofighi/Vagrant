extends SceneTree

# Short fights for a trained pilot, one JSON line each. tools/pilot_train.py
# starts this. Every fight is scored the same way whatever the pilot may do.
# Usage: pilot_trial.gd -- fight '{"distance":12}' air_dash,strike 90 0 Expert 1:101 2:102
# The arguments are the style, banned moves or none, seconds, Clearance Tier, skill
# profile, and a Space and seed for each fight.
# Or keep going, one fight for each JSON line sent to it, until the input closes:
# -- serve, then {"style":{},"bans":"none","seconds":90,"tier":0,"skill":"Expert","space":1,"seed":101}
# Add "full":true to play the whole game, sights and sounds included.
# Or record a run from Space 1 to watch: -- save BASE STYLE BANS ROUNDS TIER SEED
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Run = preload("res://tools/pilot_run.gd")
const Style = preload("res://tools/pilot_style.gd")
const Build = preload("res://run/build.gd")
const Hunt = preload("res://combat/hunt.gd")
const DT := 1.0 / Run.HZ
# Upgrades found in each Space already behind the player.
const PIECES := 5

var game: Practice
var attempt: Run
var style := {}
var banned: Array[String] = []
var fights: Array[Vector2i] = []
var limit := 90.0
var tier := 0
var skill := "Experienced"
var saving := false
var serving := false
var full := false
var running := false
var seconds := 0.0
var ready_to_fight := false
var counts := {}
var climbed := false
var hovered := 0
var near := 0.0
var near_ticks := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = Run.HZ
	Engine.max_fps = 0
	# Nobody is watching, so one frame can hold a whole second.
	Engine.max_physics_steps_per_frame = Run.HZ
	call_deferred("begin")

func fail(why: String) -> void:
	printerr(why)
	quit(2)

func begin() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "serve":
		serving = true
		return listen()
	saving = args.size() == 7 and args[0] == "save"
	if not saving and (args.size() < 7 or args[0] != "fight"):
		return fail("Expected fight STYLE BANS SECONDS TIER SKILL SPACE:SEED... or save BASE STYLE BANS ROUNDS TIER SEED")
	var at := 2 if saving else 1
	if not choose(JSON.parse_string(args[at]), args[at + 1], int(args[at + 3])):
		return
	if saving:
		# Playback uses the normal bracket, so it cannot repeat this one.
		if banned.has("strike"):
			return fail("A run without strikes cannot be replayed")
		attempt = Run.new()
		attempt.style = Style.new(style, banned)
		if not attempt.record(args[1], "Experienced", int(args[6]), int(args[4]), tier, true):
			return fail("Check the rounds and output path. Use a fresh name.")
		fights = [Vector2i(1, int(args[6]))]
		limit = INF
	else:
		for pair in args.slice(6):
			var parts := pair.split(":")
			if parts.size() != 2 or not add_fight(int(parts[0]), int(parts[1]), float(args[3]), args[5]):
				return fail("Not a fight: " + pair)
	next()

func choose(how: Variant, bans: String, level: int) -> bool:
	if not how is Dictionary or not Style.valid(how):
		fail("Not a style: " + str(how))
		return false
	style = how
	banned.clear()
	if bans != "none":
		for move in bans.split(","):
			if move not in Style.BANS:
				fail("Cannot ban " + move)
				return false
			banned.append(move)
	tier = level
	if tier < 0 or tier > 5:
		fail("Tiers run from 0 to 5")
		return false
	return true

func add_fight(space: int, variation: int, longest: float, profile: String) -> bool:
	if space < 1 or space > 4 or longest <= 0.0 or profile not in Run.Skill.PROFILES:
		return false
	limit = longest
	skill = profile
	fights.append(Vector2i(space, variation))
	return true

# Wait for the next fight. Starting Godot once saves two seconds on each.
func listen() -> void:
	var line := OS.read_string_from_stdin(4096).strip_edges()
	if line == "":
		return quit(0)
	var job: Variant = JSON.parse_string(line)
	if not job is Dictionary:
		return fail("Not a fight: " + line)
	if not choose(job.style, job.bans, int(job.tier)):
		return
	full = job.get("full", false)
	if not add_fight(int(job.space), int(job.seed), float(job.seconds), job.skill):
		return fail("Not a fight: " + line)
	next()

# A new game for every fight, so nothing carries over.
func next() -> void:
	game = Practice.new() if saving or full else BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.menu.vsync = false
	game.menu.quality = 0
	if not saving:
		attempt = Run.new()
		attempt.style = Style.new(style, banned)
		attempt.record("", skill, fights[0].y, Hunt.ROUNDS, tier, false)
	attempt.begin(game)
	seconds = 0.0
	ready_to_fight = false
	counts = {"air_dashes": 0, "ground_dashes": 0, "strikes": 0, "climbs": 0, "wall_jumps": 0, "swings": 0}
	climbed = false
	hovered = 0
	near = 0.0
	near_ticks = 0
	running = true

# Start in a later Space with the upgrades a run would have by then.
func skip_ahead(space: int, variation: int) -> void:
	var run := game.run
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variation, 5417])
	for i in PIECES * (space - 1):
		var pool := Build.Pool.GUN if i % 2 else Build.Pool.BODY
		var cards := run.build.offer(rng, pool)
		if not cards.is_empty():
			run.build.add(cards[rng.randi_range(0, cards.size() - 1)])
	run._apply()
	run.space = space - 1
	run.contract = run.draw_contracts()[0]
	run._next_space()

func _physics_process(_dt: float) -> bool:
	if not running:
		return false
	if not ready_to_fight and not game.run.halted():
		ready_to_fight = true
		if fights[0].x > 1:
			skip_ahead(fights[0].x, fights[0].y)
	attempt.step(DT)
	var hunt := game.wave_spawner as Hunt
	if not game.run.halted() and hunt.preparation_left <= 0.0:
		seconds += DT
		watch()
	var cleared := not saving and hunt.beat == Hunt.Beat.DONE
	if attempt.result != "" or cleared or seconds >= limit:
		running = false
		report.call_deferred(hunt, cleared)
	return false

func watch() -> void:
	var p := game.player
	if p.dash_started:
		counts["ground_dashes" if p.dash_grounded else "air_dashes"] += 1
	counts.strikes += int(p.hook.struck != null)
	counts.climbs += int(p.climbing and not climbed)
	climbed = p.climbing
	counts.wall_jumps += int(p.jump_number == p.Jump.WALL)
	counts.swings += int(p.hook.attached and not p.hook.reeling)
	hovered += int(p.hovering)
	if game.run.state == game.run.State.FIGHTING:
		var closest := INF
		for enemy in game.enemies:
			if enemy.hp > 0:
				closest = minf(closest, p.position.distance_to(enemy.position))
		if closest < INF:
			near += closest
			near_ticks += 1

# Rounds cleared, with the part of the current one that is done.
func progress(hunt: Hunt, cleared: bool) -> float:
	if cleared:
		return Hunt.WAVE_COUNT + 1.0
	var done := hunt.stage - 1.0
	if hunt.beat == Hunt.Beat.WAVE:
		done += hunt.progress()
	elif not hunt.agents.is_empty() and is_instance_valid(hunt.agents[0]):
		done += 1.0 - float(maxi(0, hunt.agents[0].hp)) / hunt.agents[0].maximum
	return done

func report(hunt: Hunt, cleared: bool) -> void:
	var died := attempt.result == Run.LOST
	var row := {"space": fights[0].x, "seed": fights[0].y, "seconds": snappedf(seconds, 0.01), "died": died,
			"cleared": cleared, "rounds": snappedf(progress(hunt, cleared), 0.001), "damage": attempt.damage,
			"kills": attempt.total, "shots": attempt.shots, "hits": attempt.hits,
			"hover": snappedf(hovered / maxf(1.0, seconds * Run.HZ), 0.001),
			"nearest": snappedf(near / maxi(1, near_ticks), 0.1), "outcome": attempt.result}
	row.merge(counts)
	var ok := attempt.finish()
	print("TRIAL ", JSON.stringify(row))
	attempt.dispose()
	fights.pop_front()
	await process_frame
	if not ok:
		fail("Could not save the recording")
	elif fights.is_empty() and serving:
		listen()
	elif fights.is_empty():
		quit(0)
	else:
		next()
