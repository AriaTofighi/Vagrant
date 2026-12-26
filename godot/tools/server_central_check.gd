extends SceneTree

# Headless checks for Server Central: the pattern of its lasers, that a jump
# answers them, that every walkway and crate can be reached on foot, and that each
# of the Administrator's attacks hits someone who waits and misses someone who
# gives the right answer. tools/space_check.gd covers what all Spaces share.
# Pass "map", "rule" or "agent" to check one part.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Walker = preload("res://player/walker.gd")
const Space = preload("res://spaces/server_central.gd")
const Rules = preload("res://spaces/server_rules.gd")
const Administrator = preload("res://combat/enemies/administrator.gd")
const Hunt = Practice.Hunt
const DT := 1.0 / 120.0

var game: Practice
var rules: Rules
var player: Walker
var hits := 0
var failures := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print("  ", "PASS" if ok else "FAIL", ": ", label)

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
	game.enter_space(Practice.Levels.route().find("Server Central"))
	await physics_frame
	await physics_frame
	player = game.player
	rules = game.arena.districts
	rules.harmed.connect(func(_victim: Walker, _amount: int) -> void: hits += 1)
	var wanted := OS.get_cmdline_user_args()
	if wanted.is_empty() or wanted.has("map"):
		check_size()
		check_routes()
	if wanted.is_empty() or wanted.has("rule"):
		check_pattern()
		check_jumps()
	if wanted.is_empty() or wanted.has("agent"):
		await check_attacks()
		await check_defeat()
	game.fx.audio.clear()
	print("SERVER_CENTRAL_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

# --- Moving the player ---------------------------------------------------

func place(at: Vector3) -> void:
	player.reset()
	player.health = player.max_health
	player.protection = 0.0
	player.position = at + Vector3.UP * 0.02
	for i in 4:
		move(Command.new())

func move(cmd: Command) -> void:
	player.prepare_posture(cmd, DT)
	player.protection = maxf(0.0, player.protection - DT)
	player.step(cmd, game.motion, DT)

func toward(goal: Vector3) -> Command:
	var cmd := Command.new()
	var way := (goal - player.position).slide(Vector3.UP)
	if way.length() > 0.3:
		cmd.move = Vector2(way.x, way.z).normalized()
		cmd.sprint = true
	return cmd

# Run to a point on whatever is underfoot. A leap jumps on the way, once this
# close to where it starts.
func run_to(goal: Vector3, leap := Vector3.INF) -> bool:
	var left := false
	for i in 120 * 12:
		var cmd := toward(goal)
		if leap.is_finite() and not left:
			cmd = toward(leap)
			if player.position.distance_to(leap) < 1.0:
				left = true
				cmd = toward(goal)
				cmd.jump = true
		cmd.jump_held = left
		move(cmd)
		if (left or not leap.is_finite()) and player.is_on_floor() and (player.position - goal).slide(Vector3.UP).length() < 1.2:
			return absf(player.position.y - goal.y) < 0.4
	return false

# --- The map -------------------------------------------------------------

func check_size() -> void:
	var triangles := 0
	for part: MeshInstance3D in game.arena.find_children("*", "MeshInstance3D", true, false):
		if part.mesh is ArrayMesh:
			for surface in part.mesh.get_surface_count():
				@warning_ignore("integer_division")
				triangles += (part.mesh as ArrayMesh).surface_get_array_index_len(surface) / 3
	var bodies: int = game.arena.find_children("*", "StaticBody3D", true, false).size()
	var lights: int = game.arena.find_children("*", "Light3D", true, false).size()
	var steam: int = game.arena.find_children("*", "GPUParticles3D", true, false).size() - 1
	print("  %d triangles, %d bodies, %d lights, %d steam" % [triangles, bodies, lights, steam])
	expect(triangles < 40000 and bodies < 450 and lights <= 1 and steam <= 8, "the map is cheap enough")
	var clear := true
	for block: AABB in game.arena.chase_obstacles:
		clear = clear and Vector2(maxf(0.0, maxf(block.position.x, -block.end.x)), maxf(0.0, maxf(block.position.z, -block.end.z))).length() > 34.0
	expect(clear, "the middle is open for 35 m")

# A point on the line from one upper walkway to the next, by metres along it.
func arc(along: float) -> Vector3:
	return Vector3(28, 13, -82) + Vector3(1, 0, 1).normalized() * along

func check_routes() -> void:
	rules.quiet = true
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		var name_of: String = ["north", "west", "south", "east"][i]
		place(frame * Vector3(10, 0, -38))
		expect(run_to(frame * Vector3(10, 7, -64)), name_of + ": up the ramp to the lower walkway")
		expect(run_to(frame * Vector3(-12, 7, -65)) and run_to(frame * Vector3(-12, 13, -82)), name_of + ": up again to the upper one")
		place(frame * Vector3(20, 7, -62))
		expect(run_to(frame * Vector3(42, 7, -54), frame * Vector3(31.3, 7, -61)), name_of + ": over the gap to the corner")
		expect(run_to(frame * Vector3(54, 7, -54)) and run_to(frame * Vector3(54, 7, -42)), name_of + ": round the tower")
		# The next side clockwise is the one before in turns.
		expect(run_to(frame * Vector3(62, 7, -29), frame * Vector3(56, 7, -39.8)), name_of + ": on to the next side")
		# And off the edge, back into the fight.
		player.position = frame * Vector3(0, 7.02, -61)
		expect(run_to(frame * Vector3(0, 0, -36)), name_of + ": a drop back to the floor")
		if i % 2 == 1:
			place(frame * Vector3(48, 0, -24))
			expect(run_to(frame * Vector3(48, 2.3, -31.5), frame * Vector3(48, 0, -27.4)) \
				and run_to(frame * Vector3(48, 4.6, -36.5), frame * Vector3(48, 2.3, -32.5)) \
				and run_to(frame * Vector3(48, 7, -41.5), frame * Vector3(48, 4.6, -37.5)), name_of + ": up the steps at the corner")
		else:
			place(frame * Vector3(16, 13, -82))
			expect(run_to(frame * arc(13), frame * Vector3(27.2, 13, -79.5)), name_of + ": onto the arc")
			expect(run_to(frame * arc(46), frame * arc(33.2)), name_of + ": over its gap")
			expect(run_to(frame * Vector3(82, 13, -24), frame * arc(66.2)), name_of + ": and off the end of it")
	var crates := rules.caches.map(func(cache) -> Vector3: return cache.position)
	var south := Basis(Vector3.UP, PI)
	var west := Basis(Vector3.UP, PI * 0.5)
	place(south * Vector3(54, 7, -44))
	run_to(crates[0])
	expect(rules.caches[0].position.distance_to(player.position) < 2.6, "the health crate")
	place(Vector3(-12, 13, -82))
	run_to(crates[1])
	expect(rules.caches[1].position.distance_to(player.position) < 2.6, "the crate to the north")
	place(south * arc(46))
	run_to(crates[2])
	expect(rules.caches[2].position.distance_to(player.position) < 2.6, "the crate on the arc")
	place(west * Vector3(0, 13, -82))
	expect(run_to(west * Vector3(17, 15.2, -82), west * Vector3(12.6, 13, -82)) \
		and run_to(crates[3], west * Vector3(18, 15.2, -82)), "the crate up the steps")
	rules.quiet = false

# --- The rule ------------------------------------------------------------

func gap_to(bar: Rules.Bar, at: Vector2) -> float:
	return Geometry2D.get_closest_point_to_segment(at, Vector2(bar.from.x, bar.from.z), Vector2(bar.to.x, bar.to.z)).distance_to(at)

func check_pattern() -> void:
	var least := INF
	var missed := 0
	var unwarned := 0
	var most_bars := 0
	var spots: Array[Vector2] = [Vector2(0, 0), Vector2(0, 24), Vector2(20, -7), Vector2(-33, 8), Vector2(40, 55), Vector2(-70, -60), Vector2(85, 3), Vector2(3, -88)]
	for variation in 8:
		rules.reset(variation)
		for wave in range(1, 5):
			var last: Array[float] = []
			last.resize(spots.size())
			last.fill(-INF)
			for beat in range(1, 6):
				var move_now := rules.move_at(beat, wave)
				var crossed := 0
				var inside: Array[bool] = []
				inside.resize(spots.size())
				for i in roundi(Rules.BEAT / 0.02):
					var age := i * 0.02
					var bars := rules.bars_at(move_now, age)
					most_bars = maxi(most_bars, bars.size())
					for bar in bars:
						unwarned += int(bar.live and age < 1.3)
					for k in spots.size():
						var under := bars.any(func(bar: Rules.Bar) -> bool: return bar.live and gap_to(bar, spots[k]) < 0.58)
						if under and not inside[k]:
							least = minf(least, beat * Rules.BEAT + age - last[k])
							crossed |= 1 << k
						if under:
							last[k] = beat * Rules.BEAT + age
						inside[k] = under
				if move_now != Rules.OFF:
					# The arms leave the very middle alone.
					var all := (1 << spots.size()) - 1
					missed += int(crossed & ~1 != all & ~1)
	print("  closest two bars at one spot: %.2f s" % least)
	expect(least > 1.1, "a whole jump between any two bars")
	expect(missed == 0, "every beat crosses the whole floor (%d missed)" % missed)
	expect(unwarned == 0, "nothing is live without a charge first")
	expect(most_bars <= Rules.ARMS, "never more than %d bars" % Rules.ARMS)
	expect(rules.move_at(0, 3) == Rules.OFF, "the first beat is a breather")
	# Two games that hear of a new wave at slightly different times still agree.
	var other := Rules.new()
	other.variation = 5
	rules.reset(5)
	rules.set_clock(200.0)
	other.set_clock(200.0)
	var same := true
	for i in 12:
		var mine := rules.bars_at(rules.move_at(floori(rules.clock() / Rules.BEAT), 3), fmod(rules.clock(), Rules.BEAT))
		var theirs := other.bars_at(other.move_at(floori(other.clock() / Rules.BEAT), 3), fmod(other.clock(), Rules.BEAT))
		same = same and mine.size() == theirs.size()
		for k in mini(mine.size(), theirs.size()):
			same = same and mine[k].from.is_equal_approx(theirs[k].from) and mine[k].live == theirs[k].live
		rules.set_clock(rules.clock() + 0.7)
		other.set_clock(other.clock() + 0.7)
	expect(same, "it follows the clock alone")
	# A wave that starts in the middle of a beat leaves the bars alone.
	rules.reset(0)
	rules.set_clock(Rules.BEAT * 2.0 + 3.0)
	rules.enter_stage(1, false)
	place(Vector3(0, 7, -64))
	rules.tick(DT, [player], [], null)
	var before := rules._beams[0].global_position
	rules.enter_stage(3, false)
	rules.tick(DT, [player], [], null)
	expect(rules._beams[0].visible and rules._beams[0].global_position.distance_to(before) < 0.5, "a new wave waits for the next beat")

# Run the rule against someone for some beats, and count the hits.
func face_rule(wave: int, variation: int, start: Vector3, beats: int, jumps: bool, runs: bool) -> int:
	rules.reset(variation)
	rules.enter_stage(wave, wave == 4)
	rules.set_clock(Rules.BEAT)
	place(start)
	hits = 0
	var goal := start
	# Keep going over a bar that comes head on or crawls, and steer into a fast one
	# that comes from behind. Running along at its own speed is the way to land on top of it.
	var against := Vector2.ZERO
	for i in roundi(beats * Rules.BEAT / DT):
		if runs and player.position.distance_to(goal) < 2.0:
			goal = Vector3(-start.x, 0, start.z) if goal == start else start
		var cmd := toward(goal) if runs else Command.new()
		if runs and not player.is_on_floor() and against != Vector2.ZERO:
			cmd.move = against
		if jumps and player.is_on_floor():
			against = Vector2.ZERO
			# Twice, because a turn or a change of speed spoils the longer look.
			for lead: float in [0.1, 0.2]:
				var soon := rules.clock() + lead
				var ahead := player.position + player.velocity * lead
				for bar in rules.bars_at(rules.move_at(floori(soon / Rules.BEAT), wave), fmod(soon, Rules.BEAT)):
					if bar.live and gap_to(bar, Vector2(ahead.x, ahead.z)) < 0.7:
						cmd.jump = true
						cmd.jump_held = true
						var way := bar.from - bar.next_from
						if way.dot(player.velocity) < 0.0 and way.length() > 6.0:
							against = Vector2(way.x, way.z).normalized()
		move(cmd)
		player.health = player.max_health
		rules.tick(DT, [player], [], null)
	return hits

func check_jumps() -> void:
	var still := face_rule(1, 0, Vector3(5, 0, 24), 4, false, false)
	expect(still == 4, "standing still through four beats costs four hits (%d)" % still)
	still = face_rule(3, 0, Vector3(5, 0, 24), 4, false, false)
	expect(still >= 5, "and more in the third wave (%d)" % still)
	var caught := 0
	var caught_running := 0
	for wave in range(1, 5):
		for variation in 8:
			var once := face_rule(wave, variation, Vector3(9, 0, 24), 4, true, false)
			var twice := face_rule(wave, variation, Vector3(30, 0, 20), 4, true, true)
			if once + twice > 0:
				print("  wave %d, variation %d: %d and %d" % [wave, variation, once, twice])
			caught += once
			caught_running += twice
	expect(caught == 0, "a jump on time clears every bar (%d hits)" % caught)
	expect(caught_running == 0, "at a sprint as well (%d hits)" % caught_running)
	expect(face_rule(3, 1, Vector3(0, 7, -64), 4, false, false) == 0, "a walkway is out of reach")
	rules.reset(0)

# --- The Agent -----------------------------------------------------------

var boss: Administrator
var _aim := Vector3.ZERO
var _seen := 0

func fight(id: String, angry: bool, start: Vector3, answer: Callable) -> int:
	game.hazards.clear()
	game.projectiles.clear()
	boss.reset()
	boss.position = Vector3(0, 0.02, 0)
	boss.enraged = angry
	boss._rest = INF
	place(start)
	_aim = start
	_seen = 0
	var hurt_by := 0
	boss.begin(id, player, game.fx)
	for i in 120 * 9:
		move(answer.call(i * DT) if answer.is_valid() else Command.new())
		boss.tick(DT, [player], game.fx, false)
		boss._rest = INF
		var before := player.health
		game.hazards.tick(DT, [player])
		game.projectiles.tick(DT, [player])
		hurt_by += int(player.health < before)
		player.health = player.max_health
		if boss.act == "" and game.hazards.active_count() == 0 and game.projectiles.active_count() == 0:
			break
	expect(boss.act == "" and game.hazards.active_count() == 0, "%s ends%s" % [id, " (enraged)" if angry else ""])
	return hurt_by

func jump_now() -> Command:
	var cmd := Command.new()
	cmd.jump = player.is_on_floor()
	cmd.jump_held = true
	return cmd

# Jump the low bars and slide under the high ones.
func answer_sweep(_t: float) -> Command:
	for sweep in game.hazards.sweeps:
		if not sweep.active:
			continue
		var moved: Vector3 = sweep.from + sweep.travel * maxf(0.0, sweep.age - sweep.warning)
		var off := (player.position - moved).dot(sweep.travel.normalized()) / sweep.travel.length()
		if sweep.age < sweep.warning - 0.2 or off < -0.1:
			continue
		if sweep.from.y > 1.2 and off < 0.35:
			var cmd := Command.new()
			cmd.slide_held = true
			cmd.slide_pressed = not player.sliding
			return cmd
		if sweep.from.y < 1.2 and off < 0.24:
			return jump_now()
	return Command.new()

# Stand on the nearest square that is not about to go off.
func answer_grid(_t: float) -> Command:
	var soonest := INF
	for strike in game.hazards.strikes:
		if strike.active and strike.age < strike.warning:
			soonest = minf(soonest, strike.warning - strike.age)
	var best := player.position
	var score := INF
	var here := Administrator._square(player.position)
	for x in range(-1, 2):
		for z in range(-1, 2):
			var at := Vector3(here.x + x, 0, here.y + z) * Administrator.GRID_CELL
			var marked := game.hazards.strikes.any(func(strike) -> bool:
				return strike.active and strike.age < strike.warning and strike.warning - strike.age < soonest + 0.1 and strike.at.distance_to(at) < 2.0)
			if not marked and at.distance_to(player.position) < score:
				score = at.distance_to(player.position)
				best = at
	return toward(best) if soonest < INF else Command.new()

# Half a gap to one side as each fan comes at you. The ones between need nothing.
func answer_fan(_t: float) -> Command:
	if boss._steps - 1 > _seen and boss.act_left <= 0.0:
		_seen = boss._steps - 1
		if _seen % 2 == 1:
			_aim = player.position + player.position.cross(Vector3.UP).normalized() * 2.4
	return toward(_aim)

func answer_slam(_t: float) -> Command:
	for wave in game.hazards.shockwaves:
		var off: float = player.position.distance_to(wave.origin) - wave.radius
		if wave.active and off > 0.0 and off < 4.5:
			return jump_now()
	return Command.new()

func check_attacks() -> void:
	boss = game._spawn_wave_enemy("ADMINISTRATOR", Vector3(0, 0.02, 0))
	await physics_frame
	await physics_frame
	var far := Vector3(0, 0, 24)
	var answers := {
		"SWEEP": [far, answer_sweep],
		"GRID": [far, answer_grid],
		"FAN": [far, answer_fan],
		"SLAM": [Vector3(0, 0, 11), answer_slam],
		"LOCKDOWN": [far, func(_t: float) -> Command: return toward(Vector3(30, 0, 26))],
	}
	for id: String in answers:
		var start: Vector3 = answers[id][0]
		var waited := fight(id, false, start, Callable())
		expect(waited > 0, "%s hits someone who waits (%d)" % [id, waited])
		for angry: bool in [false, true]:
			var got := fight(id, angry, start, answers[id][1])
			expect(got == 0, "%s misses the right answer%s (%d)" % [id, " when enraged" if angry else "", got])
	var corner := far + Vector3(8, 0, 8)
	var wait_it_out := func(t: float) -> Command: return toward(corner if t < Administrator.LOCK_WINDUP + Administrator.LOCK_WARNING + 0.1 else far)
	expect(fight("LOCKDOWN", true, far, wait_it_out) == 0, "a lockdown can be waited out inside")
	expect(fight("FAN", false, Vector3(-20, 0, -54), Callable()) == 0, "a rack stops the fan")
	# Dazed or left alone in the middle of something.
	boss.reset()
	boss.begin("SLAM", player, game.fx)
	for i in 60:
		boss.tick(DT, [player], game.fx, false)
	expect(boss._ring.visible, "a slam is marked on the floor")
	boss.stand_down()
	expect(not boss._ring.visible and boss.act == "" and boss.threat_label == "", "standing down puts the mark away")
	# It keeps to the open floor, whatever the player does.
	boss.reset()
	var farthest := 0.0
	for i in 120 * 25:
		player.position = Vector3.FORWARD.rotated(Vector3.UP, i * 0.002) * 80.0
		game.director.tick(DT)
		boss.tick(DT, [player], game.fx, false)
		farthest = maxf(farthest, boss.position.slide(Vector3.UP).length())
	expect(farthest < 30.5, "it stays on the open floor (%.1f m)" % farthest)
	expect(boss.acts.size() >= 4, "and keeps its attacks coming (%s)" % [boss.acts])
	# Several players: each has something to dodge.
	var friend := Walker.new()
	game.add_child(friend)
	friend.position = Vector3(-22, 0.02, 0)
	place(Vector3(22, 0, 0))
	for id: String in ["GRID", "LOCKDOWN", "FAN"]:
		game.hazards.clear()
		game.projectiles.clear()
		boss.reset()
		boss.position = Vector3(0, 0.02, 0)
		boss.tick(DT, [player, friend], game.fx, false)
		boss.begin(id, player, game.fx)
		for i in 180:
			boss.tick(DT, [player, friend], game.fx, false)
			if game.projectiles.active_count() > 0:
				break
		var on_friend := game.hazards.strikes.any(func(strike) -> bool: return strike.active and strike.at.distance_to(friend.position) < 8.0)
		if id == "FAN":
			on_friend = game.projectiles.bolts.any(func(bolt) -> bool: return bolt.ttl > 0.0 and bolt.velocity.normalized().dot(Vector3.LEFT) > 0.95)
		expect(on_friend, "%s goes for everyone" % id)
	friend.queue_free()
	game.remove_enemy(boss)
	await physics_frame

# Beaten in the middle of an attack, with the lasers running.
func check_defeat() -> void:
	game.reset()
	await physics_frame
	var hunt: Hunt = game.wave_spawner
	game.enter_space(Practice.Levels.route().find("Server Central"))
	hunt.agent_id = "ADMINISTRATOR"
	hunt.start()
	hunt.preparation_left = 0.0
	game.run._arrival.clear()
	for i in 8000:
		if not hunt.agents.is_empty() and hunt.agents[0].arriving <= 0.0:
			break
		if hunt.beat == Hunt.Beat.WAVE:
			hunt.skip_beat(game.fx)
		await step()
	expect(hunt.agents.size() == 1, "the Administrator arrives")
	var agent := hunt.agents[0] as Administrator
	rules = game.arena.districts
	expect(agent.position.slide(Vector3.UP).length() < 31.0, "on the open floor")
	rules.set_clock(Rules.BEAT * 5.0 + 2.0)
	agent.begin("SWEEP", game.player, game.fx)
	for i in 60:
		await step()
	expect(game.hazards.active_count() > 0 and rules._beams[0].visible, "an attack and the lasers are under way")
	agent.present_hit(false, agent.slay(), game.fx)
	for i in 4:
		await step()
	expect(game.hazards.active_count() == 0 and not rules._beams.any(func(each: MeshInstance3D) -> bool: return each.visible), "nothing is left showing once it falls")

func step() -> void:
	var cmd := Command.new()
	if game.run.state == game.run.State.CHOOSING:
		cmd.choice = 1
	game.player.health = game.player.max_health
	game.step_local(cmd, DT)
	await physics_frame
