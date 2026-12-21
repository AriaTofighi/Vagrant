extends SceneTree

# Headless checks for the Strider: chase, telegraphed locked lunge, a
# late lateral dodge, hit zones and the Tier 3 cover leap.
const Practice = preload("res://practice.gd")
const Course = preload("res://course.gd")
const Strider = preload("res://combat/enemies/strider.gd")
const Hazards = preload("res://combat/hazards.gd")
const EncounterDirector = preload("res://combat/director.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const Target = preload("res://combat/target.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0

var game: Practice
var strider: Strider
var hazards: Hazards
var director: EncounterDirector
var hits: Array[int] = []
var failures := 0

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
	hazards = Hazards.new()
	game.add_child(hazards)
	hazards.fx = game.fx
	director = EncounterDirector.new()
	strider = Strider.new()
	game.add_child(strider)
	director.enemies = [strider]
	var offset := game.course.combat_offset
	var bounds := AABB(offset + Vector3(-Course.ARENA_WIDTH / 2, 0, Course.ARENA_FRONT - Course.ARENA_DEPTH),
		Vector3(Course.ARENA_WIDTH, 32, Course.ARENA_DEPTH))
	strider.spawn(offset + Vector3(-10, 0.01, -86), DifficultyProfile.for_tier(0), director, hazards,
		bounds, game.course.chase_obstacles)
	strider.incoming.connect(func(_victim: Object, amount: int) -> void: hits.append(amount))
	hazards.incoming.connect(func(_victim: Object, amount: int) -> void: hits.append(amount))
	await physics_frame
	await check_chase()
	await check_lunge(0, 25)
	await check_lunge(3, 26)
	await check_dodge()
	await check_zones()
	await check_leap(3, true)
	await check_leap(0, false)
	print("STRIDER ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(0 if failures == 0 else 1)

func expect(ok: bool, label: String) -> void:
	print("  ", "ok   " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func restart(tier: int, player_at: Vector3) -> void:
	strider.apply_difficulty(DifficultyProfile.for_tier(tier))
	director.difficulty = strider.difficulty
	director.reset()
	strider.reset()
	strider.cooldown = 0.0
	hits.clear()
	place(player_at)

func place(at: Vector3) -> void:
	game.player.position = at
	game.player.velocity = Vector3.ZERO

func step() -> void:
	await physics_frame
	director.tick(DT)
	strider.tick(DT, game.players, game.tune, game.fx, false)
	hazards.tick(DT, game.players)

func flat_distance() -> float:
	return (game.player.position - strider.position).slide(Vector3.UP).length()

func check_chase() -> void:
	print("chase")
	var offset := game.course.combat_offset
	restart(0, offset + Vector3(-10, 0, -60))
	var before := flat_distance()
	var chased := true
	for i in 72:
		await step()
		chased = chased and strider.state == Strider.State.CHASE
	var after := flat_distance()
	expect(chased, "stays in CHASE while the player is far")
	expect(before - after > 5.0, "closes %.1f m in 0.6 s (from %.1f m)" % [before - after, before])
	expect(strider.is_on_floor(), "runs on the deck")

func check_lunge(tier: int, expected: int) -> void:
	print("lunge (Tier %d, stationary)" % tier)
	restart(tier, strider.home + Vector3(0, -0.01, 10))
	var telegraphed := false
	var urgent := false
	var lunged := false
	var recovered := false
	for i in 360:
		await step()
		if strider.state == Strider.State.WINDUP and strider._rod.visible:
			telegraphed = true
			urgent = urgent or (strider.threat_label == "LUNGE" and strider.threat_urgent)
		lunged = lunged or strider.state == Strider.State.LUNGE
		if lunged and strider.state == Strider.State.RECOVER:
			recovered = true
			break
	expect(telegraphed, "draws the Coral ground rod during WINDUP")
	expect(urgent, "threat_label LUNGE and urgent during WINDUP")
	expect(lunged and recovered, "lunges then recovers")
	expect(hits.size() == 1 and hits[0] == expected, "stationary player takes %d (got %s)" % [expected, hits])
	expect(director.telegraphing() == 0, "lunge token released")
	expect(not strider._rod.visible and strider.threat_label == "", "telegraph cleared in RECOVER")

func check_dodge() -> void:
	print("late lateral dodge")
	restart(0, strider.home + Vector3(0, -0.01, 10))
	# Before the lock the aim follows a moved player.
	var early_dir := Vector3.ZERO
	var tracked := false
	var locked_dir := Vector3.ZERO
	var dodged := false
	var steady := true
	var lunge_seen := false
	for i in 360:
		await step()
		if strider.state == Strider.State.WINDUP and not strider.lunge_locked:
			if early_dir == Vector3.ZERO:
				early_dir = strider.lunge_dir
				place(game.player.position + Vector3(3, 0, 0))
			elif not tracked and strider.lunge_dir.angle_to(early_dir) > 0.15:
				tracked = true
		if strider.state == Strider.State.WINDUP and strider.lunge_locked:
			if not dodged:
				locked_dir = strider.lunge_dir
				var side := locked_dir.cross(Vector3.UP).normalized()
				place(game.player.position + side * 5.0)
				dodged = true
			steady = steady and strider.lunge_dir.is_equal_approx(locked_dir)
		if strider.state == Strider.State.LUNGE:
			lunge_seen = true
			steady = steady and strider.lunge_dir.is_equal_approx(locked_dir)
		if lunge_seen and strider.state == Strider.State.RECOVER:
			break
	expect(tracked, "aim tracks the player before the lock")
	expect(dodged and lunge_seen, "dodged during the locked 35% and the lunge fired")
	expect(steady, "lunge_dir stays locked through the lunge")
	expect(hits.is_empty(), "5 m lateral dodge is not hit (got %s)" % [hits])

func zone(from: Vector3, to: Vector3) -> int:
	var hit := Kit.ray(strider.get_world_3d().direct_space_state, from, to, 2 | 4)
	if hit.is_empty() or (hit.collider != strider and hit.collider != strider.core):
		return -1
	return strider.hit_zone(hit, from)

func check_zones() -> void:
	print("hit zones")
	restart(0, strider.home + Vector3(0, 0, 30))
	await physics_frame
	await physics_frame
	var at := strider.position
	var chest := at + Vector3.UP * 1.85
	expect(zone(chest + Vector3(0, 0, -6), chest) == Target.Zone.CORE, "front chest core is CORE")
	expect(zone(chest + Vector3(0, 0, 6), chest) == Target.Zone.CORE, "back core is CORE")
	expect(zone(chest + Vector3(6, 0, 0), chest) == Target.Zone.BODY, "side of chest is BODY")
	var waist := at + Vector3.UP * 0.8
	expect(zone(waist + Vector3(0, 0, -6), waist) == Target.Zone.BODY, "front waist is BODY")
	expect(zone(waist + Vector3(0, 0, 6), waist) == Target.Zone.BODY, "back waist is BODY")

func check_leap(tier: int, should_leap: bool) -> void:
	print("cover leap (Tier %d)" % tier)
	var offset := game.course.combat_offset
	var perch := Vector3.ZERO
	for obstacle in game.course.chase_obstacles:
		var center := obstacle.get_center()
		if Vector2(center.x - offset.x + 24, center.z - offset.z + 71).length() < 0.5:
			perch = center
	expect(perch != Vector3.ZERO, "found the west mid cover block")
	var top := Kit.ray(strider.get_world_3d().direct_space_state, perch + Vector3.UP * 10, perch + Vector3.DOWN * 2, 1)
	perch.y = top.position.y if not top.is_empty() else 2.0
	restart(tier, perch)
	var leapt := false
	var landed_high := false
	for i in 600:
		await step()
		leapt = leapt or strider.state == Strider.State.LEAP
		if leapt and strider.state != Strider.State.LEAP and strider.is_on_floor():
			landed_high = strider.position.y > perch.y - 0.3
			break
	if should_leap:
		expect(leapt, "leaps toward the elevated player")
		expect(landed_high, "lands on the cover top (y=%.2f, perch %.2f)" % [strider.position.y, perch.y])
	else:
		expect(not leapt, "no leap below Tier 3")
