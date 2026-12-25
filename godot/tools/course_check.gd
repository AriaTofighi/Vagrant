extends SceneTree

# Headless check of the Practice map. One player goes round the whole walkway
# with real commands, crossing every gap with a jump and a dash. Then it falls
# into each gap, walks to the squad and the range, and counts what the map costs.
# Pass any of lap, falls, fight, range, budget to run only those.
const Practice = preload("res://practice.gd")
const BareGame = preload("res://tools/bare_game.gd")
const Command = preload("res://player/command.gd")
const Course = Practice.Course
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0
const WEST := Vector3.LEFT
const NORTH := Vector3.FORWARD
const EAST := Vector3.RIGHT
const SOUTH := Vector3.BACK

var game: Practice
var failures: Array[String] = []

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	print("  ok   " if ok else "  FAIL ", label)
	if not ok:
		failures.append(label)

func begin() -> void:
	game = BareGame.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	await physics_frame
	var wanted := OS.get_cmdline_user_args()
	for part: Array in [["lap", check_lap], ["falls", check_falls], ["fight", check_fight], ["range", check_range], ["budget", check_budget]]:
		if wanted.is_empty() or wanted.has(part[0]):
			print(part[0])
			game.reset()
			await part[1].call()
	game.fx.audio.clear()
	print("COURSE_CHECK ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)

func feet() -> Vector3:
	return game.player.position

func step(cmd := Command.new()) -> void:
	game.player.health = game.player.max_health
	game.step_local(cmd, DT)
	await physics_frame

func place(at: Vector3) -> void:
	game.player.reset()
	game.player.position = at + Vector3.UP * 0.02
	game.player.reset_physics_interpolation()
	for i in 20:
		await step()

func heading(way: Vector3, sprint := true) -> Command:
	game.cam.yaw = atan2(-way.x, -way.z)
	game.cam.pitch = 0.0
	game.cam.place()
	var cmd := Command.new()
	cmd.move = Vector2.UP
	cmd.sprint = sprint
	return cmd

# How far along a direction the player is.
func along(way: Vector3) -> float:
	return feet().dot(way)

# Run to a line across a direction.
func run_to(way: Vector3, line: float, slide := false, limit := 900) -> bool:
	for i in limit:
		if along(way) >= line:
			return true
		var cmd := heading(way)
		cmd.slide_pressed = slide and i == 0
		cmd.slide_held = slide
		await step(cmd)
	return false

# Run at a lip and jump from it. Dash as the jump runs out, if at all.
func leap(way: Vector3, lip: float, dash: bool, sprint := true) -> void:
	for i in 900:
		if along(way) >= lip - 0.5:
			break
		await step(heading(way, sprint))
	for i in 240:
		var cmd := heading(way, sprint)
		cmd.jump = i == 0
		cmd.jump_held = i < 30
		cmd.dash_pressed = dash and i == 34
		await step(cmd)
		if i > 10 and game.player.is_on_floor():
			return

# Walk to a point on the same floor.
func go(to: Vector3) -> bool:
	for i in 1500:
		var way := (to - feet()).slide(Vector3.UP)
		if way.length() < 1.0:
			return true
		await step(heading(way.normalized()))
	return false

func landed(height: float, way: Vector3, past: float) -> bool:
	return game.player.is_on_floor() and absf(feet().y - height) < 0.15 and along(way) > past

# --- One time round ------------------------------------------------------

func check_lap() -> void:
	await place(Vector3(0, Course.DECK, 8))
	expect(await go(Vector3(-48, Course.DECK, 4)), "the deck leads to the first gap")
	await leap(NORTH, -Course.JUMP_GAP.x, false, false)
	expect(landed(Course.DECK, NORTH, -Course.JUMP_GAP.y), "a jump at a run clears the first gap %s" % feet())
	await leap(NORTH, -Course.DASH_GAP.x, true)
	expect(landed(Course.DECK, NORTH, -Course.DASH_GAP.y), "a jump and a dash clear the second %s" % feet())
	await run_to(NORTH, -Course.DUCT.x - 6.0)
	var through := await run_to(NORTH, -Course.DUCT.y + 1.0, true, 240)
	expect(through and feet().y < Course.DECK + 0.3, "a slide goes under the wall %s" % feet())
	expect(await go(Vector3(-46, Course.DECK, -102)), "round the corner %s" % feet())
	await go(Vector3(-40, Course.DECK, -102))
	await climb(EAST, -30, Course.LEDGE, "the ledge")
	await climb(EAST, -14, Course.TOWER, "the tower")
	await leap(EAST, Course.HOVER_GAP.x, true)
	expect(landed(Course.DECK, EAST, Course.HOVER_GAP.y), "a jump and a dash clear the long gap %s" % feet())
	expect(await go(Vector3(48, Course.DECK, -98)) and await go(Vector3(48, Course.DECK, -88)), "round the next corner")
	expect(await go(Vector3(48, Course.DECK, -60)), "between the two walls")
	expect(await run_to(SOUTH, Course.DIVE_TOP.x + 2) and feet().y > Course.DECK * 2.0 - 0.1, "up the slope %s" % feet())
	# Dive off the end and slide out of it.
	await run_to(SOUTH, Course.DIVE_TOP.y + 0.6)
	var dove := false
	var gained := false
	for i in 80:
		var cmd := heading(SOUTH)
		cmd.slide_pressed = i == 2
		cmd.slide_held = i >= 2
		await step(cmd)
		dove = dove or game.player.diving
		gained = gained or game.player.slide_gain > 0.0
		if gained:
			break
	expect(dove and gained and along(SOUTH) < Course.LAST_GAP.x, "a dive off the end turns into a slide %s" % feet())
	await leap(SOUTH, Course.LAST_GAP.x, true)
	expect(landed(Course.DECK, SOUTH, Course.LAST_GAP.y), "a jump and a dash clear the last gap %s" % feet())
	expect(await go(Vector3(14, Course.DECK, -2)) and await go(Vector3(0, Course.DECK, 8)), "and back to the start")
	# Hovering clears the long gap without the dash.
	await place(Vector3(-11, Course.TOWER, -102))
	await run_to(EAST, Course.HOVER_GAP.x - 0.5)
	for i in 480:
		var over := along(EAST) > Course.HOVER_GAP.y + 4.0
		var cmd := Command.new() if over else heading(EAST)
		cmd.jump = i == 0
		cmd.hover = i > 8 and not over
		cmd.hover_pressed = i == 9
		await step(cmd)
		if i > 10 and game.player.is_on_floor():
			break
	expect(landed(Course.DECK, EAST, Course.HOVER_GAP.y), "a hover clears the long gap too %s" % feet())
	# The kicks have somewhere to go.
	await place(Vector3(48, Course.DECK, -75))
	var kicks := 0
	var side := 1.0
	var top := 0.0
	for i in 300:
		var cmd := heading(Vector3(side, 0, 0))
		cmd.jump = i == 0 or (game.player.is_on_wall() and not game.player.is_on_floor())
		await step(cmd)
		top = maxf(top, feet().y)
		if game.player.jump_number == game.player.Jump.WALL:
			kicks += 1
			side = -side
		if kicks >= 3:
			break
	expect(kicks >= 3, "kicks carry from one wall to the other (%d, %.1f m up)" % [kicks, top - Course.DECK])

func climb(way: Vector3, face: float, top: float, label: String) -> void:
	await run_to(way, face - 3.0)
	for i in 300:
		var cmd := heading(way)
		cmd.jump = i == 0
		cmd.jump_held = i < 30
		await step(cmd)
		if i > 10 and game.player.is_on_floor() and feet().y > top - 0.1:
			break
	expect(landed(top, way, face - 0.5), "a jump gets onto %s %s" % [label, feet()])

# --- Falls ---------------------------------------------------------------

func check_falls() -> void:
	for gap: Array in [
			["first", NORTH, Vector3(-48, Course.DECK, 0), -Course.JUMP_GAP.x],
			["second", NORTH, Vector3(-48, Course.DECK, -20), -Course.DASH_GAP.x],
			["long", EAST, Vector3(-8, Course.TOWER, -102), Course.HOVER_GAP.x],
			["last", SOUTH, Vector3(48, Course.DECK, -30), Course.LAST_GAP.x]]:
		var way: Vector3 = gap[1]
		await place(gap[2])
		var ticks := 0
		var lowest := INF
		while along(way) < gap[3] + 1.0 and ticks < 400:
			await step(heading(way, false))
			ticks += 1
		ticks = 0
		while along(way) > gap[3] and ticks < 400:
			lowest = minf(lowest, feet().y)
			await step()
			ticks += 1
		for i in 30:
			await step()
		var facing := Vector3.FORWARD.rotated(Vector3.UP, game.cam.yaw)
		expect(ticks < 200 and lowest < 0.0, "a fall in the %s gap is over in %.1f s" % [gap[0], ticks * DT])
		expect(game.player.is_on_floor() and along(way) < gap[3] - 1.0 and gap[3] - along(way) < 17.0 and absf(feet().y - gap[2].y) < 0.1,
			"and starts again in front of it %s" % feet())
		expect(facing.dot(way) > 0.99, "looking across it")

# --- The squad -----------------------------------------------------------

func check_fight() -> void:
	game.rebuild_encounter()
	await place(Vector3(0, Course.DECK, 8))
	var space := game.get_world_3d().direct_space_state
	var room := BoxShape3D.new()
	room.size = Vector3(2.6, 2.4, 2.6)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.collision_mask = 1
	for squad: Dictionary in Practice.Squads.SQUADS:
		for entry: Array in squad.members:
			query.transform.origin = Course.FIGHT + entry[1] + Vector3.UP * 1.4
			expect(space.intersect_shape(query, 1).is_empty(), "%s: room for the %s" % [squad.name, entry[0]])
	expect(not game._combat_active, "nothing attacks on the deck")
	await run_to(NORTH, -Course.ARENA_FRONT + 3.0)
	expect(game._combat_active and feet().y < 0.1, "the slope leads into the fight %s" % feet())
	var threat := false
	for i in 600:
		await step()
		threat = threat or game.enemies.any(func(enemy: Practice.Enemy) -> bool: return enemy.threat_label != "")
	expect(threat, "and the squad attacks")
	game.menu.enemy_attacks = false
	await step()
	expect(not game._combat_active, "unless Enemy attacks is off")
	game.menu.enemy_attacks = true
	await step()
	# The slope is the way out, and so is any side of the pool.
	await place(Vector3(0, 0, -20))
	await run_to(SOUTH, 0)
	expect(not game._combat_active and absf(feet().y - Course.DECK) < 0.1, "walking back up ends it %s" % feet())
	await place(Vector3(-34, 0, -75))
	await climb(WEST, Course.POOL_SIDE, Course.DECK, "the side of the pool")
	expect(not game._combat_active, "which ends it as well")
	game.clear_enemies()

# --- The range -----------------------------------------------------------

func check_range() -> void:
	await place(Vector3(0, Course.DECK, 8))
	var space := game.get_world_3d().direct_space_state
	var plates := game.targets.filter(func(target: Practice.Target) -> bool: return target is Practice.Plate)
	for i in Course.DISTANCES.size() + 1:
		var line: Vector3 = game.course.lane_center(i)
		expect(await go(line + Vector3.LEFT * 1.5), "lane %d is a walk away" % (i + 1))
		var from := feet() + Vector3.UP * 1.7
		var open := 0
		var wanted := 0
		for plate: Practice.Plate in plates:
			if absf(plate.home.z - line.z) > Course.BAY_WIDTH * 0.5 or plate.home.x < line.x or absf(plate.home.y - line.y) > 0.1:
				continue
			wanted += 1
			var hit := Kit.ray(space, from, plate.position + Vector3.UP * Practice.Plate.HEIGHT, 3)
			open += int(not hit.is_empty() and hit.collider == plate)
			if i < Course.DISTANCES.size():
				expect(is_equal_approx(plate.home.x - line.x, Course.DISTANCES[i]), "at %d m" % Course.DISTANCES[i])
		expect(wanted == (2 if i == 3 else 1) and open == wanted, "with a clear shot at %d of %d plates" % [open, wanted])
	for i in game.pads.size():
		var pad := game.pads[i]
		await go(pad.position)
		expect(pad.contains(feet()) or feet().distance_to(pad.position) < 1.2, "weapon pad %d is on the deck" % (i + 1))
	for at: Transform3D in game.course.lane_plates:
		expect(plates.any(func(plate: Practice.Plate) -> bool: return plate.home.is_equal_approx(at.origin)), "a plate at %s" % at.origin)

# --- What it costs -------------------------------------------------------

func check_budget() -> void:
	var triangles := 0
	var draws := 0
	for part: MeshInstance3D in game.course.find_children("*", "MeshInstance3D", true, false):
		if part.mesh:
			triangles += part.mesh.get_faces().size() / 3
			draws += 1
	var bodies: int = game.course.find_children("*", "StaticBody3D", true, false).size()
	print("  %d triangles in %d parts, %d bodies" % [triangles, draws, bodies])
	expect(triangles < 12000 and draws < 40 and bodies < 120, "well within the budget of a Space")
	expect(game.course.picture.visible, "the retro picture is on")
	game.menu.retro_picture = false
	game.apply_settings()
	expect(not game.course.picture.visible, "and the setting turns it off")
	game.menu.retro_picture = true
	game.apply_settings()
	game.course.hide()
	expect(not game.course.picture.visible, "it goes away with the map")
	game.course.show()
	expect(game.course.picture.visible, "and comes back with it")
