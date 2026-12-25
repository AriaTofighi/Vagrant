extends SceneTree

# Headless checks of Memory Lane: the beat of the surges, who they hurt, every way
# up, and what each of the Savant's attacks does to someone who
# stands still and to someone who gives the right answer.
# Parts: rule surge routes buses crowd savant. With no arguments, all of them.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Rules = preload("res://spaces/memory_rules.gd")
const Savant = preload("res://combat/enemies/savant.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0
const ATTACKS: Array[String] = ["replay", "address", "broadcast", "link", "overload"]

var game: Practice
var rules: Rules
var failures: Array[String] = []
var hits := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		print("  FAIL: ", label)
		failures.append(label)

func begin() -> void:
	game = BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	game.run.space = 2
	game.enter_space(1)
	rules = game.arena.districts
	# No waves. Each part calls for what it needs.
	game.wave_spawner.stop()
	game.wave_spawner.active = false
	game.wave_spawner.preparation_left = 0.0
	game.run._arrival.clear()
	await physics_frame
	await physics_frame
	game.hazards.incoming.connect(_hit)
	game.projectiles.incoming.connect(_hit)
	rules.harmed.connect(_hit)
	count_parts()
	var wanted := OS.get_cmdline_user_args()
	for part: String in ["rule", "surge", "routes", "buses", "crowd", "savant"]:
		if wanted.is_empty() or wanted.has(part):
			print("  ", part)
			await call("check_" + part)
	game.fx.audio.clear()
	print("MEMORY_LANE_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

func _hit(_victim: Variant, _amount: int) -> void:
	hits += 1

func count_parts() -> void:
	var triangles := 0
	for part: MeshInstance3D in game.arena.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			@warning_ignore("integer_division")
			triangles += (part.mesh as ArrayMesh).surface_get_array_index_len(i) / 3 if part.mesh is ArrayMesh else 12
	var bodies := game.arena.find_children("*", "StaticBody3D", true, false).size()
	print("  %d triangles, %d bodies, %d places to land" % [triangles, bodies, game.arena.ground_spawn_points.size()])
	expect(triangles < 40000 and bodies < 450, "a light map")

# --- Driving the player --------------------------------------------------

func place(at: Vector3) -> void:
	game.player.reset()
	game.player.position = at + Vector3.UP * 0.03
	game.player.reset_physics_interpolation()

func step(way := Vector3.ZERO, jump := false, sprint := false) -> void:
	var cmd := Command.new()
	cmd.move = Vector2(way.x, way.z).limit_length(1.0)
	cmd.jump = jump
	cmd.jump_held = jump or not game.player.is_on_floor()
	cmd.sprint = sprint
	game.player.health = game.player.max_health
	game.cam.yaw = 0.0
	game.step_local(cmd, DT)
	await physics_frame

func toward(at: Vector3) -> Vector3:
	return (at - game.player.position).slide(Vector3.UP).normalized()

# Go through some points. w is 1 for one that takes a jump to reach.
func travel(route: Array, label: String) -> bool:
	var p := game.player
	place(Vector3(route[0].x, route[0].y, route[0].z))
	for i in 6:
		await step()
	for n in range(1, route.size()):
		var goal := Vector3(route[n].x, route[n].y, route[n].z)
		var there := false
		for i in 2400:
			var flat := (goal - p.position).slide(Vector3.UP)
			if flat.length() < 0.7 and absf(p.position.y - goal.y) < 0.5 and p.is_on_floor():
				there = true
				break
			# Jump at the edge, at a run.
			var ahead := p.position + flat.normalized() * 0.45
			var edge := Kit.ray(game.get_world_3d().direct_space_state, ahead + Vector3.UP * 0.4, ahead + Vector3.DOWN * 0.6, 1).is_empty()
			var wall := Kit.ray(game.get_world_3d().direct_space_state, p.position + Vector3.UP * 0.4, ahead + flat.normalized() * 1.2 + Vector3.UP * 0.4, 1)
			var jump: bool = route[n].w > 0.0 and p.is_on_floor() and (edge or not wall.is_empty())
			var pace := minf(1.0, flat.length() / 1.5)
			await step(toward(goal) * pace, jump)
		if not there:
			expect(false, "%s: stopped at %s on the way to %s" % [label, p.position.snapped(Vector3.ONE * 0.1), goal])
			return false
	return true

# --- The rule ------------------------------------------------------------

func surge(bus: Rules.Bus) -> Vector3:
	return bus.paint.get_shader_parameter("surge")

func check_rule() -> void:
	var idle: Array[float] = []
	for stage in range(1, 5):
		rules.reset(3)
		rules.enter_stage(stage, stage == 4)
		var warned: Dictionary[int, float] = {}
		var seen: Dictionary[int, bool] = {}
		var dark := 0
		var steps := int(Rules.TURN * 12.0 / DT)
		for i in steps:
			rules.tick(DT, [], [], null)
			var live := 0
			var lit := false
			for n in rules.buses.size():
				var now := surge(rules.buses[n])
				lit = lit or now.x > 0.0
				if now.y > 0.0:
					live += 1
					seen[rules.buses[n].group] = true
					if warned.get(n, 0.0) < 1.2:
						expect(false, "stage %d: bus %d came on after %.2f s" % [stage, n, warned.get(n, 0.0)])
						return
				elif now.x > 0.0:
					warned[n] = warned.get(n, 0.0) + DT
				else:
					warned[n] = 0.0
			dark += int(not lit)
			if live > rules.buses.size() * 0.65:
				expect(false, "stage %d: %d of %d buses at once" % [stage, live, rules.buses.size()])
				return
		expect(seen.size() == Rules.GROUPS, "stage %d: every group has a turn" % stage)
		idle.append(float(dark) / steps)
	expect(idle[0] > idle[1] and idle[1] >= idle[2] and idle[3] >= idle[0] - 0.01, "less rest each wave, and more for the Agent %s" % [idle])
	# A wave that starts in the middle of a turn changes nothing until the next.
	rules.reset(0)
	rules.enter_stage(1, false)
	while rules.clock() < Rules.TURN + 1.7:
		rules.tick(DT, [], [], null)
	var before := rules.buses.map(func(bus: Rules.Bus) -> bool: return surge(bus).y > 0.0)
	rules.enter_stage(3, false)
	rules.tick(DT, [], [], null)
	expect(before.has(true) and before == rules.buses.map(func(bus: Rules.Bus) -> bool: return surge(bus).y > 0.0), "a new wave waits for the next turn")
	# Someone who joins late sees the same from the next turn on.
	var lit_at := func(jumped: bool) -> Array:
		rules.reset(5)
		rules.enter_stage(2, false)
		if jumped:
			rules.set_clock(Rules.TURN * 7.0 + 1.55)
			rules.tick(DT, [], [], null)
			expect(rules.buses.all(func(bus: Rules.Bus) -> bool: return surge(bus).y == 0.0), "a jump of the clock never switches a bus on")
		while rules.clock() < Rules.TURN * 8.0 + 1.6:
			rules.tick(DT, [], [], null)
		return rules.buses.map(func(bus: Rules.Bus) -> bool: return surge(bus).y > 0.0)
	var one: Array = lit_at.call(false)
	expect(one == lit_at.call(true) and one.has(true), "the same clock gives the same surge")

# A clock time just as this bus starts to light up.
func eve_of(bus: Rules.Bus) -> float:
	for turn in range(1, 20):
		if rules.groups_in(turn, 1).has(bus.group):
			return turn * Rules.TURN
	return 0.0

func check_surge() -> void:
	for n in rules.buses.size():
		var bus: Rules.Bus = rules.buses[n]
		var middle: Vector3 = bus.points[0].lerp(bus.points[1], 0.5)
		for leaving in 2:
			rules.reset(0)
			rules.enter_stage(1, false)
			rules.set_clock(eve_of(bus) - 0.3)
			place(middle)
			hits = 0
			var side := (bus.points[1] - bus.points[0]).slide(Vector3.UP).normalized().cross(Vector3.UP)
			for i in int(3.6 / DT):
				rules.tick(DT, [game.player], [], null)
				# Look at it for half a second, then step off the side.
				var go: bool = leaving == 1 and surge(bus).x > 0.33 and bus.touches(game.player.position, 1.85, 1.5)
				await step(side if go else Vector3.ZERO)
			if leaving == 0:
				expect(hits == 1, "bus %d: standing on it hurts once, not %d times" % [n, hits])
			else:
				expect(hits == 0, "bus %d: stepping off after the light comes on is safe" % n)
	# Right beside one, and over one in the floor.
	rules.reset(0)
	rules.enter_stage(1, false)
	var strip: Rules.Bus = rules.buses.filter(func(bus: Rules.Bus) -> bool: return bus.points[0].y == 0.0)[0]
	expect(not strip.touches(strip.points[0].lerp(strip.points[1], 0.5) + Vector3.UP), "a jump clears a bus in the floor")
	rules.set_clock(eve_of(strip) - 0.3)
	hits = 0
	place(Vector3(0, 0, -52))
	var crossed := false
	for i in int(3.6 / DT):
		rules.tick(DT, [game.player], [], null)
		var z := game.player.position.z
		var go := surge(strip).y > 0.0 or crossed
		var near := go and z < -44.0 and z > -46.2 and game.player.is_on_floor()
		crossed = crossed or go
		await step(Vector3.BACK if go else Vector3.ZERO, near, true)
	expect(hits == 0 and game.player.position.z > -40.0, "and a real one does it while it is live (%d hits, at %.1f)" % [hits, game.player.position.z])
	# Machines are caught too, but only by the host.
	for guest: bool in [false, true]:
		rules.reset(0)
		rules.enter_stage(1, false)
		rules.guest = guest
		rules.set_clock(eve_of(strip) - 0.3)
		var machine: Variant = game.wave_spawner.spawn_callback.call("WEAVER", Vector3(0, 0.02, -42))
		machine.position = Vector3(0, 0.02, -42)
		var full: int = machine.hp
		for i in int(3.6 / DT):
			rules.tick(DT, [], [machine], game.fx)
			await physics_frame
		expect(machine.hp == (full if guest else full - Rules.MACHINE_DAMAGE), "a machine on it loses %d (guest %s)" % [full - machine.hp, guest])
		game.remove_enemy(machine)
	rules.guest = false

# --- Getting around ------------------------------------------------------

# Every platform by a way that is not a bus.
func check_routes() -> void:
	rules.quiet = true
	var ways: Dictionary[String, Array] = {
		"processor and heat sink": [Vector4(0, 0, -48, 0), Vector4(0, 0, -56, 0), Vector4(22, 5, -56, 0), Vector4(20, 5, -66, 0), Vector4(-20, 5, -66, 0), Vector4(-22.5, 5, -72, 0), Vector4(-22.5, 5, -80, 0), Vector4(-8, 10, -80, 0)],
		"north-east tower": [Vector4(44, 0, -41.5, 0), Vector4(71, 5, -41.5, 0), Vector4(71, 5, -48, 0), Vector4(69, 5, -52, 0), Vector4(68, 5, -57, 0), Vector4(55, 5, -57, 0), Vector4(49, 5, -53, 0),
			Vector4(50.5, 7.2, -47.5, 1), Vector4(56.5, 9.4, -47.5, 1), Vector4(63, 11.6, -48.5, 1), Vector4(64, 13.8, -55.5, 1), Vector4(65, 16, -63, 1)],
		"east stack": [Vector4(65.5, 0, 13, 0), Vector4(65.5, 5, -12, 0), Vector4(70, 5, -12.5, 0), Vector4(70.5, 5, -6, 0), Vector4(73.5, 5, -6, 0), Vector4(73.5, 6.8, -10.5, 1), Vector4(78.3, 8.5, -10.5, 1), Vector4(84.5, 10, -8, 1)],
		"both capacitors": [Vector4(35, 0, 34.5, 0), Vector4(56, 2.4, 34.5, 0), Vector4(59.4, 2.4, 42, 0), Vector4(59.4, 2.4, 53, 0), Vector4(63.3, 2.4, 57, 0),
			Vector4(64, 4.4, 64, 1), Vector4(57.5, 6.4, 64.5, 1), Vector4(51, 8.3, 62.5, 1), Vector4(50, 10, 54, 1), Vector4(54, 10, 54, 0),
			Vector4(59.5, 12, 59, 1), Vector4(67, 14, 59.5, 1), Vector4(68.5, 16, 50, 1)],
		"south chip": [Vector4(22, 0, 67, 0), Vector4(-9, 5, 67, 0), Vector4(-9, 5, 74, 0), Vector4(13, 5, 82, 0)],
		"south-west tower": [Vector4(-38, 0, 39.5, 0), Vector4(-69, 5, 39.5, 0), Vector4(-68, 5, 46, 0), Vector4(-44, 5, 45.2, 0),
			Vector4(-44, 10, 58, 0), Vector4(-42.5, 10, 61.5, 0), Vector4(-58.5, 16, 61.5, 0), Vector4(-66, 16, 64, 0)],
		"memory deck": [Vector4(-102, 0, 0, 0), Vector4(-77, 10, 0, 0), Vector4(-51, 10, 0, 0), Vector4(-52, 9, 9, 0)],
		"north-west card": [Vector4(-91, 0, -56, 0), Vector4(-66, 10, -56, 0), Vector4(-51, 10, -56, 0)],
		"south memory": [Vector4(-7, 5, 86, 0), Vector4(-10, 5, 86, 0), Vector4(-18, 6, 87, 1), Vector4(-26, 6, 89, 1), Vector4(-34, 6, 91, 1)],
	}
	for label in ways:
		await travel(ways[label], label)
	# Every crate is on one of those, close enough to walk to.
	for cache in rules.caches:
		var beside: Vector3 = cache.position + Vector3(-2.0, 0, 0)
		var under := Kit.ray(game.get_world_3d().direct_space_state, beside + Vector3.UP, beside + Vector3.DOWN, 1)
		expect(not under.is_empty() and absf(under.position.y - cache.position.y) < 0.05, "room to stand by the crate at %s" % cache.position)
	rules.quiet = false

# Along each raised bus and back, with nothing to trip on where it joins.
func check_buses() -> void:
	rules.quiet = true
	for n in rules.buses.size():
		var points: Array[Vector3] = rules.buses[n].points
		if points[0].y < 1.0:
			continue
		var there := points.map(func(at: Vector3) -> Vector4: return Vector4(at.x, at.y, at.z, 0))
		var back := there.duplicate()
		back.reverse()
		await travel(there, "bus %d" % n)
		await travel(back, "bus %d back" % n)
	rules.quiet = false

# Machines on foot find their way round everything, to three corners of the board.
func check_crowd() -> void:
	rules.quiet = true
	for spot: Vector3 in [Vector3(90, 0, 25), Vector3(-80, 0, 75), Vector3(-30, 0, -88)]:
		var waiting: Array[Practice.Enemy] = []
		for at: Vector3 in game.arena.ground_spawn_points:
			if at.y < 1.0:
				var kind := "SKITTERER" if waiting.size() % 2 == 0 else "STRIDER"
				waiting.append(game.wave_spawner.spawn_callback.call(kind, at))
		var total := waiting.size()
		for i in 120 * 18:
			place(spot)
			await step()
			# Machines that arrived still block the others. Only stop tracking them.
			for index in range(waiting.size() - 1, -1, -1):
				if waiting[index].position.distance_to(spot) <= 22.0:
					waiting.remove_at(index)
			if waiting.size() <= 1:
				break
		expect(waiting.size() <= 1, "%d of %d machines never reached %s" % [waiting.size(), total, spot])
		game.clear_enemies()
	rules.quiet = false

# --- The Savant ----------------------------------------------------------

func call_savant(at: Vector3) -> Savant:
	game.hazards.clear()
	game.projectiles.clear()
	var boss: Savant = game.wave_spawner.spawn_callback.call("SAVANT", at + Vector3.UP * 4.0)
	boss.position = at + Vector3.UP * 4.0
	return boss

# Play one attack against someone at this spot. Returns how often they were hit.
func attack(id: String, spot: Vector3, answer: bool, angry := false) -> int:
	var boss := call_savant(Vector3.ZERO)
	boss._rest = 1000.0
	place(spot)
	boss.enraged = angry
	# Long enough for it to learn where they stand.
	for i in 300:
		var warm := Vector3.ZERO
		if answer and id == "replay":
			warm = _circle(spot)
		await step(warm, false, true)
	hits = 0
	boss.begin(id, game.player, game.fx)
	var quiet := 0
	var time := 0.0
	for i in 120 * 9:
		var way := Vector3.ZERO
		var jump := false
		if answer:
			match id:
				"replay": way = _circle(spot)
				"address":
					# Next door until the first half has gone, then back.
					var since := time - boss.act_total
					var goal := spot + Vector3(7.5, 0, 0) if (since > 0.0 and since < 1.36) or since > 2.36 else spot
					var off := (goal - game.player.position).slide(Vector3.UP)
					way = off.normalized() * minf(1.0, off.length() / 1.5)
				"broadcast":
					for bolt in game.projectiles.bolts:
						if bolt.ttl > 0.0 and bolt.position.y < spot.y + 1.5 and game.player.is_on_floor():
							var gap: Vector3 = (game.player.position - bolt.position).slide(Vector3.UP)
							jump = jump or (gap.length() < LINE_NEAR and gap.dot(bolt.velocity) > 0.0)
				"link": way = Vector3(1, 0, 1).normalized() if time > boss.act_total + 0.2 else Vector3.ZERO
				"overload":
					# Back off, stop, and jump the ring as it arrives.
					var out := (game.player.position - (boss._blast_at if boss._sent > 0 else boss.position)).slide(Vector3.UP)
					way = out.normalized() if out.length() < 22.0 else Vector3.ZERO
					for wave in game.hazards.shockwaves:
						var gap: float = out.length() - wave.radius
						jump = jump or (wave.active and gap > 0.0 and gap < 4.0 and game.player.is_on_floor())
		await step(way, jump, true)
		time += DT
		boss._rest = 1000.0
		quiet = quiet + 1 if boss.act == "" and game.hazards.active_count() == 0 and game.projectiles.active_count() == 0 else 0
		if quiet > 5:
			break
	expect(boss.act == "", "%s comes to an end" % id)
	game.remove_enemy(boss)
	return hits

const LINE_NEAR := 5.0

# Run in a wide ring, which never crosses itself in the time it remembers.
func _circle(centre: Vector3) -> Vector3:
	var out := (game.player.position - centre).slide(Vector3.UP)
	if out.length() < 1.0:
		out = Vector3.RIGHT
	var tangent := Vector3.UP.cross(out.normalized())
	return (tangent + out.normalized() * clampf((14.0 - out.length()) * 0.3, -1.0, 1.0)).normalized()

func check_savant() -> void:
	rules.quiet = true
	for id in ATTACKS:
		var near := Vector3(0, 0, 10) if id == "overload" else Vector3(4, 0, 26)
		for angry: bool in [false, true]:
			var still := await attack(id, near, false, angry)
			expect(still > 0, "%s hurts someone who stands still (angry %s)" % [id, angry])
			var moved := await attack(id, near, true, angry)
			expect(moved == 0, "%s misses someone who answers it (angry %s, %d hits)" % [id, angry, moved])
	# Up on the platforms as well.
	for spot: Vector3 in [Vector3(0, 5, -64), Vector3(-53, 10, 0), Vector3(-63, 16, 62)]:
		for id: String in ["replay", "address", "broadcast", "link"]:
			expect(await attack(id, spot, false) > 0, "%s reaches %s" % [id, spot])
	# It can be shot from the floor and from every level.
	var boss := call_savant(Vector3.ZERO)
	boss._rest = 1000.0
	await step()
	for from: Vector3 in [Vector3(0, 1.4, 30), Vector3(0, 6.4, -61), Vector3(-50, 11.4, 0), Vector3(-58, 17.4, 65), Vector3(64, 17.4, 47)]:
		var hit := Kit.ray(game.get_world_3d().direct_space_state, from, boss.position + Vector3.UP * 4.7, 1 | 2 | 4)
		expect(hit.get("collider") == boss.core, "its core can be hit from %s (%s)" % [from, hit.get("collider")])
	# Brought down in the middle of each attack, it leaves nothing of its own.
	for id in ATTACKS:
		if not is_instance_valid(boss) or boss.hp <= 0:
			boss = call_savant(Vector3.ZERO)
		place(Vector3(0, 0, 12))
		await step()
		boss.begin(id, game.player, game.fx)
		for i in 130:
			await step()
		var asked: int = game.hazards.active_count() + game.projectiles.active_count()
		expect(boss.act == id or id == "link" or asked > 0, "%s is under way" % id)
		boss.present_hit(false, boss.slay(), game.fx)
		expect(boss.act == "" and boss.threat_label == "" and not boss.threat_urgent and not boss.visible, "nothing left of %s" % id)
		var more: int = game.hazards.active_count()
		await step()
		expect(game.hazards.active_count() <= more, "and nothing more of %s comes" % id)
		game.hazards.clear()
		game.projectiles.clear()
		boss = null
	# Three players each get their own marks.
	boss = call_savant(Vector3.ZERO)
	boss._rest = 1000.0
	place(Vector3(0, 0, 28))
	var others: Array[Practice.Walker] = [game.player]
	for i in 2:
		var friend := Practice.Walker.new()
		game.add_child(friend)
		friend.entity_id = 900 + i
		friend.position = Vector3(-24 + 48 * i, 0.02, -12)
		others.append(friend)
	boss.begin("link", game.player, game.fx)
	for i in 200:
		boss.tick(DT, others, game.fx, false)
		await physics_frame
	var fences := game.hazards.fences.filter(func(each: Variant) -> bool: return each.active)
	expect(fences.size() == 6, "a link for everyone (%d)" % fences.size())
	for i in 2:
		others[i + 1].queue_free()
	game.remove_enemy(boss)
	game.hazards.clear()
	rules.quiet = false
