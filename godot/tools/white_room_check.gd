extends SceneTree

# Headless check of The White Room and the Oracle. Real players, moved by real
# commands: one who carries on is hit, and one who reads the warnings is not.
# Pass any of map, routes, rule, machines, oracle to run only those.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Oracle = preload("res://combat/enemies/oracle.gd")
const WhiteRoom = preload("res://spaces/white_room.gd")
const Rules = preload("res://spaces/white_rules.gd")
const Hunt = Practice.Hunt
const DT := 1.0 / 120.0
const NEVER := 1.0e9

var game: Practice
var hunt: Hunt
var rules: Rules
var failures: Array[String] = []
var hits := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	print("  ok   " if ok else "  FAIL ", label)
	if not ok:
		failures.append(label)

func step(cmd: Command = null) -> void:
	game.player.health = game.player.max_health
	hunt.idle = 0.0
	game.step_local(cmd if cmd else Command.new(), DT)
	hits += int(game.player.health < game.player.max_health)
	await physics_frame

func wait(seconds: float) -> void:
	for i in roundi(seconds / DT):
		await step()

# Hold a direction, given in the world.
func toward(way: Vector3, sprint := true) -> Command:
	var cmd := Command.new()
	if way.slide(Vector3.UP).length() > 0.01:
		game.cam.yaw = atan2(-way.x, -way.z)
		cmd.move = Vector2.UP
		cmd.sprint = sprint
	return cmd

func place(at: Vector3) -> void:
	game.hazards.clear()
	game.projectiles.clear()
	game.player.reset()
	game.player.position = at + Vector3.UP * 0.02
	game.player.protection = 0.0
	hits = 0

func begin() -> void:
	game = BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	var wanted := OS.get_cmdline_user_args()
	for part: Array in [["map", check_map], ["routes", check_routes], ["rule", check_rule], ["machines", check_machines], ["oracle", check_oracle]]:
		if wanted.is_empty() or wanted.has(part[0]):
			print(part[0])
			await open()
			await part[1].call()
	game.fx.audio.clear()
	print("WHITE_ROOM_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

# The Space with nobody in it.
func open() -> void:
	game.reset()
	await physics_frame
	hunt = game.wave_spawner
	game.run.space = 3
	game.enter_space(2)
	hunt.space = 3
	hunt.agent_id = "ORACLE"
	hunt.start()
	hunt.preparation_left = 0.0
	hunt._groups.clear()
	hunt.beat = Hunt.Beat.REST
	hunt._rest = NEVER
	hunt.detect_inactivity = false
	game.run._arrival.clear()
	rules = hunt.districts
	rules.quiet = true
	await physics_frame
	await physics_frame

# --- Map -----------------------------------------------------------------

func check_map() -> void:
	var paper: float = game.arena.atmosphere.background_color.srgb_to_linear().r
	var sun: float = game.arena.sun.light_energy
	var up := sin(deg_to_rad(WhiteRoom.SUN_HEIGHT))
	var lit := pow(WhiteRoom.FLOOR_PAINT, 2.2) * (WhiteRoom.FILL + sun * up)
	expect(absf(lit - paper) < 0.002, "lit floor matches the haze (%.4f, %.4f)" % [lit, paper])
	expect(paper > 0.85 and paper < 0.95, "white is not at the limit")
	# The brightest an upright or tilted face can get, with the paint's own specks.
	var face := pow(WhiteRoom.PIECE_PAINT, 2.2) * (WhiteRoom.FILL + sun) * 1.065
	var side := pow(WhiteRoom.PIECE_PAINT, 2.2) * (WhiteRoom.FILL + sun * cos(deg_to_rad(WhiteRoom.SUN_HEIGHT))) * 1.065
	expect(side < 1.0 and lit * 1.065 < 1.0, "nothing white clips (upright %.3f)" % side)
	expect(maxf(face, lit * 1.065) < game.arena.atmosphere.glow_hdr_threshold, "or blooms (%.3f)" % face)
	expect(lit * WhiteRoom.FILL / (WhiteRoom.FILL + sun * up) < lit * 0.6, "shadows are much darker")
	var triangles := 0
	for part: MeshInstance3D in game.arena.find_children("*", "MeshInstance3D", true, false):
		if part.mesh:
			triangles += part.mesh.get_faces().size() / 3
	var bodies: int = game.arena.find_children("*", "StaticBody3D", true, false).size()
	print("  %d triangles, %d bodies, %d pads" % [triangles, bodies, game.arena.ground_spawn_points.size()])
	expect(triangles < 40000 and bodies < 450, "within budget")

# --- Routes --------------------------------------------------------------

# Run and jump along the middles of some tops, each given with its half width.
func travel(label: String, from: Vector3, stops: Array[Vector4]) -> void:
	place(from)
	for i in 20:
		await step()
	for stop in stops:
		var goal := Vector3(stop.x, stop.y, stop.z)
		var there := false
		for i in 120 * 6:
			var p := game.player
			var off := (goal - p.position).slide(Vector3.UP)
			if p.is_on_floor() and absf(p.position.y - goal.y) < 0.3 and off.length() < stop.w:
				there = true
				break
			var cmd := toward(off, false)
			var below := goal.y - p.position.y > 0.6
			# At the last of the floor, or beside something to get onto.
			var next := p.position + off.normalized() * 0.9
			var edge := Practice.Kit.ray(p.get_world_3d().direct_space_state, next + Vector3.UP * 0.5, next + Vector3.DOWN, 1).is_empty()
			cmd.jump = p.is_on_floor() and below and (edge or off.length() < stop.w + 4.2)
			cmd.jump_held = true
			await step(cmd)
		if not there:
			expect(false, "%s: could not reach %s, stopped at %s" % [label, goal, game.player.position])
			return
	expect(true, label)

func check_routes() -> void:
	await travel("the stair and the crate past it", Vector3(72, 0, 44), [Vector4(72, 12, 4, 3), Vector4(72, 14, -11, 3), Vector4(72, 16, -23, 3)])
	await travel("northwest to its crate", Vector3(-8, 0, -48), [Vector4(-20, 2.1, -56, 3), Vector4(-31, 4.2, -61, 3), Vector4(-42, 6.3, -58, 3), Vector4(-56, 8.4, -62, 6), Vector4(-46, 10.5, -74, 3)])
	await travel("up the black bars to a crate", Vector3(-74, 0, 40), [Vector4(-74, 2.1, 27, 3), Vector4(-74, 4.2, 14, 3), Vector4(-74, 6.3, 1, 3), Vector4(-74, 8.4, -12, 3), Vector4(-74, 10.5, -25, 3)])
	await travel("the plinth and the health crate", Vector3(0, 0, 58), [Vector4(0, 2.1, 76, 9), Vector4(0, 2.1, 76, 2)])
	await travel("southwest slabs", Vector3(-20, 0, 68), [Vector4(-32, 2.1, 66, 3), Vector4(-43, 4.2, 62, 3), Vector4(-57, 6.3, 60, 5)])
	await travel("the stepped stage", Vector3(50, 0, -42), [Vector4(50, 2.1, -54, 2.5), Vector4(50, 4.2, -62, 4)])
	for cache in rules.caches:
		expect(rules.caches.filter(func(each) -> bool: return each.position.distance_to(cache.position) < 1.0).size() == 1, "a crate at %s" % cache.position)

# --- The rule ------------------------------------------------------------

func strikes() -> Array:
	return game.hazards.strikes.filter(func(each) -> bool: return each.active and each.age < each.warning)

# Move in some way for a while. way is called with the seconds gone and must
# return a direction. Returns how many strikes were made.
func roam(seconds: float, at: Vector3, stage: int, way: Callable, agent := false) -> int:
	place(at)
	rules.quiet = false
	rules.reset(5)
	rules.enter_stage(stage, agent)
	var made := [0]
	var count := func(kind: String, _values: Array) -> void: made[0] += int(kind == "strike")
	game.hazards.spawned.connect(count)
	for i in roundi(seconds / DT):
		await step(toward(way.call(i * DT)))
	game.hazards.spawned.disconnect(count)
	rules.quiet = true
	return made[0]

func check_rule() -> void:
	# Timing, straight from the clock.
	for stage in range(1, 5):
		rules.reset(3)
		rules.enter_stage(stage, stage == 4)
		var least := INF
		var count := 0
		var last := -1
		for i in 120 * 40:
			rules._clock = i * DT
			var now := rules._now()
			if not now.is_empty() and int(now[0]) != last:
				last = int(now[0])
				count += 1
				least = minf(least, now[3] - now[2])
		print("  stage %d: %d strikes in 40 s, %.2f s from mark to strike" % [stage, count, least])
		expect(least >= 1.0, "at least a second to get out")
	# It follows the clock, wherever that is put.
	rules.reset(3)
	rules.enter_stage(1, false)
	rules.set_clock(rules.beat_start(20) + 0.5)
	var now := rules._now()
	expect(now.size() == 4 and int(now[0]) == 40 and absf(now[2] - rules.beat_start(20) - Rules.TRACK) < 0.001, "it follows the clock it is given")
	# Someone who never changes what they do.
	var made := await roam(14.0, Vector3(0, 0, 0), 1, func(_t: float) -> Vector3: return Vector3.ZERO)
	# The last one may not have gone off yet.
	expect(made >= 2 and hits >= made - strikes().size() and hits >= 2, "standing still is hit every time (%d of %d)" % [hits, made])
	made = await roam(7.0, Vector3(0, 0, 44), 1, func(t: float) -> Vector3: return Vector3.FORWARD if t < 4.0 else Vector3.ZERO)
	expect(hits >= 1, "a straight run is hit (%d of %d)" % [hits, made])
	made = await roam(18.0, Vector3(16, 0, 0), 2, func(t: float) -> Vector3: return Vector3.FORWARD.rotated(Vector3.UP, t * 1.2))
	expect(hits >= made - 2 and hits >= 2, "a steady circle is hit (%d of %d)" % [hits, made])
	made = await roam(24.0, Vector3(0, 0, 0), 2, func(t: float) -> Vector3: return Vector3.RIGHT if fmod(t, 1.4) < 0.7 else Vector3.LEFT)
	expect(hits >= 3, "a steady left and right is learned (%d of %d)" % [hits, made])
	# Someone who turns back as soon as the spot locks.
	for stage in range(1, 5):
		var heading := [Vector3.RIGHT, 0]
		made = await roam(30.0, Vector3(0, 0, 0), stage, func(_t: float) -> Vector3:
			var marks := strikes().size()
			if marks > heading[1]:
				heading[0] = -heading[0]
			heading[1] = marks
			# Turn round at the ends of the open ground, but not under a mark.
			if marks == 0 and absf(game.player.position.x) > 40.0:
				heading[0] = Vector3.LEFT if game.player.position.x > 0.0 else Vector3.RIGHT
			return heading[0], stage == 4)
		expect(hits == 0 and made >= 3, "turning back after the lock is never hit in stage %d (%d of %d)" % [stage, hits, made])
	# A guest draws its own line and leaves the strike to the host.
	rules.guest = true
	var shown := [false]
	made = await roam(8.0, Vector3.ZERO, 1, func(_t: float) -> Vector3:
		shown[0] = shown[0] or rules.trail.visible
		return Vector3.ZERO)
	rules.guest = false
	expect(made == 0 and shown[0], "a guest sees a line and makes no strike")
	# Allow half a second regardless of how often the runner draws.
	for i in 60:
		await physics_frame
	expect(not rules.trail.visible, "and the line goes away by itself")

func check_machines() -> void:
	place(Vector3(40, 0, 0))
	var warden: Enemy = hunt.spawn_callback.call("WARDEN", Vector3(0, 0.02, 0))
	var small: Enemy = hunt.spawn_callback.call("SKITTERER", Vector3(2, 0.02, 0))
	var far: Enemy = hunt.spawn_callback.call("SKITTERER", Vector3(-30, 0.02, 0))
	for each: Enemy in [warden, small, far]:
		each.dormant = true
		hunt.live_enemies.append(each)
	rules.quiet = false
	rules.reset(1)
	await step()
	var full := warden.hp
	game.hazards.spawn_strike(Vector3.ZERO, 4.0, 0.2, 7.0, 17, 77 * Rules.TAG_KINDS + Rules.TAG_ROOM)
	await wait(0.3)
	expect(warden.hp < full * 0.6 and warden.hp > 0, "a lured strike hurts a large machine (%d of %d)" % [warden.hp, full])
	expect(not is_instance_valid(small) or small.hp <= 0, "and finishes a small one")
	expect(warden.struck_by == 77, "for whoever it was meant for")
	expect(is_instance_valid(far) and far.hp == far.maximum, "and nobody else")
	full = warden.hp
	game.hazards.spawn_strike(Vector3.ZERO, 4.0, 0.2, 7.0, 17)
	await wait(0.3)
	expect(warden.hp == full, "strikes from elsewhere do not")
	rules.guest = true
	game.hazards.spawn_strike(Vector3.ZERO, 4.0, 0.2, 7.0, 17, Rules.TAG_ROOM)
	await wait(0.3)
	expect(warden.hp == full, "and a guest leaves machines to the host")
	rules.guest = false

# --- The Oracle ----------------------------------------------------------

var boss: Oracle
var _sliding := 0.0

# Someone who reads the warnings: leaves marked spots, jumps what comes low and
# slides under what comes at head height.
func reader() -> Command:
	var p := game.player
	var way := Vector3.ZERO
	var marks := strikes()
	var best := -INF
	for i in 25:
		var try := Vector3.ZERO if i == 24 else Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
		var score := -0.2 if i < 24 else 0.0
		for mark in marks:
			var left: float = mark.warning - mark.age
			var end: Vector3 = p.position + try * maxf(0.0, left - 0.15) * 19.0
			# Stopping inside the open spot is as good as running past it.
			var clear := INF
			for part in range(1, 5):
				var at := p.position.lerp(end, part / 4.0)
				if (at - mark.at).slide(Vector3.UP).length() < mark.radius + 1.0:
					clear = -1.0
				else:
					clear = 1.0
			score += minf(clear, 1.0) * 10.0
		if try != Vector3.ZERO and (p.position + try * 16.0).length() > 95.0:
			score -= 5.0
		if score > best:
			best = score
			way = try
	if marks.any(func(mark) -> bool: return mark.radius > 8.0):
		# Head for the open spot and wait there.
		way = (boss.opening - p.position).slide(Vector3.UP)
		way = Vector3.ZERO if way.length() < 1.0 else way
	var low := INF
	var high := INF
	for bolt in game.projectiles.bolts:
		if bolt.ttl > 0.0:
			var off: Vector3 = (p.position - bolt.position).slide(Vector3.UP)
			var flat: Vector3 = bolt.velocity.slide(Vector3.UP)
			var time := off.dot(flat) / flat.length_squared()
			if time > -0.12 and (off - flat * time).length() < 2.0:
				if bolt.position.y - p.position.y < 1.4 or bolt.position.y < 1.4:
					low = minf(low, time)
				else:
					high = minf(high, time)
	for bar in game.hazards.sweeps:
		if bar.active and bar.age >= bar.warning:
			var off: Vector3 = (p.position - bar.from - bar.travel * (bar.age - bar.warning)).slide(Vector3.UP)
			var time: float = off.dot(bar.travel) / bar.travel.length_squared()
			if time > -0.12:
				if bar.from.y < 1.0:
					low = minf(low, time)
				else:
					high = minf(high, time)
	var cmd := toward(way)
	if low < 0.2 and p.is_on_floor():
		cmd.jump = true
	cmd.jump_held = cmd.jump
	if high < 0.25:
		cmd.slide_held = true
		cmd.slide_pressed = _sliding <= 0.0
		_sliding = 1.0
	else:
		_sliding = 0.0
	return cmd

func attack(id: String, answer: Callable, before := Vector3.ZERO) -> void:
	place(boss.position.slide(Vector3.UP) + Vector3(0, 0, 25))
	boss._end_act()
	boss._rest = NEVER
	for i in 90:
		await step(toward(before))
	hits = 0
	boss.begin(id, game.player, game.fx)
	for i in 120 * 9:
		await step(answer.call())
		if boss.act == "":
			# One attack at a time.
			boss._rest = NEVER
		if boss.act == "" and strikes().is_empty() and game.projectiles.active_count() == 0 and game.hazards.active_count() == 0:
			break

func check_oracle() -> void:
	place(Vector3(0, 0, 25))
	hunt._send_agent(game.player, game.fx)
	hunt._support = NEVER
	boss = hunt.agents[0]
	await wait(2.0)
	expect(boss.arriving <= 0.0 and boss.phases == 4 and not boss.calls_guards, "the Oracle lands, with four phases and no guards")
	boss.roam = 0.5
	boss.home = Vector3.ZERO
	boss.position = Vector3.ZERO
	var still := func() -> Command: return Command.new()
	for id: String in ["forecast", "layers", "sweep", "outcomes", "gaze", "converge"]:
		boss.phase = 4
		await attack(id, still)
		expect(hits >= (2 if id in ["layers", "sweep"] else 1), "%s hits someone who stands still (%d)" % [id, hits])
		var worst := 0
		for go in 4:
			var heading := [Vector3.RIGHT if go % 2 == 0 else Vector3.LEFT, false]
			if id == "gaze":
				await attack(id, func() -> Command:
					if boss.act_left <= 0.0 and not heading[1]:
						heading[1] = true
						heading[0] = -heading[0]
					return toward(heading[0]), heading[0])
			else:
				await attack(id, reader, Vector3.ZERO if go < 2 else heading[0])
			worst = maxi(worst, hits)
		expect(worst == 0, "%s misses someone who answers it (%d)" % [id, worst])
	await attack("gaze", func() -> Command: return toward(Vector3.UP.cross(game.player.position).normalized()), Vector3.RIGHT)
	expect(hits > 0, "gaze hits someone who carries on")
	await attack("forecast", func() -> Command: return toward(Vector3.UP.cross(game.player.position).normalized()), Vector3.RIGHT)
	expect(hits > 0, "forecast hits someone who carries on")
	# A phase at a time, however hard the hit, with nothing left on show.
	boss.phase = 1
	boss.hp = boss.maximum
	for id: String in ["forecast", "gaze", "sweep"]:
		boss._rest = NEVER
		boss.begin(id, game.player, game.fx)
		await wait(0.3)
		var was := boss.phase
		boss.damage(boss.maximum)
		expect(boss.phase == was + 1 and boss.act == "" and not boss._line.visible and not boss._mark.visible and boss.threat_label == "", "a new phase stops %s" % id)
		expect(not boss.damage(100) and boss.warded, "and it is safe for a moment")
		await wait(Oracle.TURN_TIME + 0.1)
		expect(not boss.warded, "but only for a moment")
	boss._rest = NEVER
	boss.begin("gaze", game.player, game.fx)
	await wait(0.3)
	expect(boss._line.visible, "the line shows during the windup")
	boss.damage(boss.maximum)
	expect(boss.hp == 0 and boss.act == "" and not boss._line.visible and not boss._mark.visible, "beating it puts everything away")
