extends SceneTree

# Headless Warden check: hit zones (direct and by real rays), the grounded
# versus airborne shockwave, the Tier 2 floor burn, the anti-camp mortar and
# the capped turn rate.
const Practice = preload("res://practice.gd")
const Course = preload("res://course.gd")
const Warden = preload("res://combat/enemies/warden.gd")
const EncounterDirector = preload("res://combat/director.gd")
const Hazards = preload("res://combat/hazards.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0
const SPAWN := Vector3(8, 0.01, -98)

var game: Practice
var hazards: Hazards
var warden: Warden
var damage := 0
var hits := 0
var failures: Array[String] = []
var max_turn := 0.0
var lock_broken := false
var finished := false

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
	hazards.incoming.connect(func(_victim, amount: int) -> void:
		damage += amount
		hits += 1)
	await physics_frame
	await run()
	expect(finished, "check ran to completion")
	game.fx.audio.clear()
	print("PASS" if failures.is_empty() else "FAIL")
	for failure in failures:
		print("  - ", failure)
	quit(0 if failures.is_empty() else 1)

func expect(ok: bool, label: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + label)
	if not ok:
		failures.append(label)

func arena() -> AABB:
	var offset := game.course.combat_offset
	return AABB(offset + Vector3(-Course.ARENA_WIDTH / 2, 0, Course.ARENA_FRONT - Course.ARENA_DEPTH),
			Vector3(Course.ARENA_WIDTH, 32, Course.ARENA_DEPTH))

func fresh(tier: int) -> void:
	if warden:
		warden.queue_free()
		await physics_frame
	hazards.clear()
	damage = 0
	hits = 0
	warden = Warden.new()
	game.add_child(warden)
	warden.spawn(game.course.combat_offset + SPAWN, DifficultyProfile.for_tier(tier), null, hazards,
			arena(), game.course.chase_obstacles)
	await physics_frame
	await physics_frame

func deck_y(at: Vector3) -> float:
	var hit := Kit.ray(warden.get_world_3d().direct_space_state, at + Vector3.UP * 4, at + Vector3.DOWN * 10, 1)
	return hit.position.y if not hit.is_empty() else at.y

func hold(at: Vector3) -> void:
	game.player.position = at
	game.player.velocity = Vector3.ZERO

# One fixed tick of the warden and hazards, tracking the turn rate.
func step() -> void:
	var before := warden.rotation.y
	var was := warden.state
	warden.tick(DT, game.players, game.fx, false)
	hazards.tick(DT, game.players)
	var turned := absf(angle_difference(before, warden.rotation.y))
	if was == Warden.State.ADVANCE:
		max_turn = maxf(max_turn, turned / DT)
	if was == Warden.State.SLAM_WINDUP and turned > 1e-6:
		lock_broken = true
	await physics_frame

func run() -> void:
	# --- Hit zones -------------------------------------------------------
	await fresh(0)
	var front := -warden.global_basis.z
	expect(warden.hit_zone({"collider": warden, "normal": front}, Vector3.ZERO) == Warden.Zone.ARMOR, "front normal -> ARMOR")
	expect(warden.hit_zone({"collider": warden, "normal": warden.global_basis.x}, Vector3.ZERO) == Warden.Zone.BODY, "side normal -> BODY")
	expect(warden.hit_zone({"collider": warden, "normal": warden.global_basis.z}, Vector3.ZERO) == Warden.Zone.BODY, "rear hull normal -> BODY")
	expect(warden.hit_zone({"collider": warden.core, "normal": front}, Vector3.ZERO) == Warden.Zone.CORE, "core Area3D -> CORE")
	var space := warden.get_world_3d().direct_space_state
	var xf := warden.global_transform
	var rays := {
		"ray from behind hits CORE": [xf * Vector3(0, 2.05, 7), xf * Vector3(0, 2.05, 0), Warden.Zone.CORE],
		"ray from above hits CORE": [xf * Vector3(0, 8, 0.2), xf * Vector3(0, 1.5, 0.2), Warden.Zone.CORE],
		"ray from the front hits ARMOR": [xf * Vector3(0, 1.65, -7), xf * Vector3(0, 1.65, 0), Warden.Zone.ARMOR],
		"ray from the side hits BODY": [xf * Vector3(7, 1.0, 0), xf * Vector3(0, 1.0, 0), Warden.Zone.BODY],
	}
	for label: String in rays:
		var hit := Kit.ray(space, rays[label][0], rays[label][1], 6)
		var zone: int = warden.hit_zone(hit, rays[label][0]) if not hit.is_empty() else -1
		expect(zone == rays[label][2], "%s (got %d)" % [label, zone])

	# --- Grounded player 10 m away takes the wave ------------------------
	await fresh(0)
	var ground := deck_y(warden.position)
	var spot := warden.position + warden.facing * 10.0
	spot.y = ground
	warden.slam_cooldown = 0.0
	var slammed := false
	for i in range(240):
		hold(spot)
		await step()
		slammed = slammed or warden.state == Warden.State.SLAM_RECOVER
	expect(slammed, "Tier 0 slam triggers within range")
	expect(damage == 22 and hits == 1, "grounded player takes 22 (got %d over %d hits)" % [damage, hits])

	# --- Airborne player 2.5 m above the deck clears it ------------------
	await fresh(0)
	spot = warden.position + warden.facing * 10.0
	spot.y = ground + 2.5
	warden.slam_cooldown = 0.0
	slammed = false
	for i in range(240):
		hold(spot)
		await step()
		slammed = slammed or warden.state == Warden.State.SLAM_RECOVER
	expect(slammed, "slam triggers against an airborne player")
	expect(damage == 0, "player 2.5 m above deck takes no wave damage (got %d)" % damage)

	# --- Tier 2 lingering burn ring --------------------------------------
	for tier in [0, 2]:
		await fresh(tier)
		spot = warden.position + warden.facing * 10.0
		spot.y = ground + 2.5
		warden.slam_cooldown = 0.0
		var burns := 0
		var active := 0
		for i in range(150):
			hold(spot)
			await step()
			if warden.state == Warden.State.SLAM_RECOVER and active == 0:
				active = hazards.active_count()
				for burn in hazards.burns:
					burns += int(burn.active)
		if tier == 2:
			expect(burns == 1 and active >= 2, "Tier 2 slam spawns a burn (burns=%d active_count=%d)" % [burns, active])
		else:
			expect(burns == 0 and active == 1, "Tier 0 slam spawns no burn (burns=%d active_count=%d)" % [burns, active])

	# --- Camping far away triggers the mortar ----------------------------
	for tier in [0, 4]:
		await fresh(tier)
		var far := game.course.combat_offset + Vector3(-34, 0, Course.ARENA_FRONT - 3)
		far.y = deck_y(far)
		var fired_at := -1.0
		var shells := 0
		var far_time := 0.0
		for i in range(900):
			hold(far)
			await step()
			var flat := (far - warden.position).slide(Vector3.UP).length()
			far_time = far_time + DT if flat > 26.0 else 0.0
			var live := 0
			for shell in hazards.mortars:
				live += int(shell.active)
			shells = maxi(shells, live)
			if live > 0 and fired_at < 0:
				fired_at = i * DT
				expect(far_time > 3.2, "mortar fires only after >3.2 s beyond 26 m (far for %.2f s)" % far_time)
			if fired_at >= 0 and i * DT > fired_at + 0.5:
				break
		expect(fired_at > 0, "Tier %d far camping triggers a mortar (at %.2f s)" % [tier, fired_at])
		var wanted := 2 if tier >= 4 else 1
		expect(shells == wanted, "Tier %d fires %d shell(s) (got %d)" % [tier, wanted, shells])

	# --- The mortar waits for the director like every other attack --------
	await fresh(0)
	var director := EncounterDirector.new()
	var other := [Node3D.new(), Node3D.new()]
	warden.director = director
	var camp := game.course.combat_offset + Vector3(-34, 0, Course.ARENA_FRONT - 3)
	camp.y = deck_y(camp)
	director.time = 10.0
	expect(director.request_token(other[0], "TEST"), "another enemy starts its attack")
	director.time += 1.0
	expect(director.request_token(other[1], "TEST"), "a second enemy starts its attack")
	warden.far_timer = 99.0
	director.time += 1.0
	for i in range(60):
		hold(camp)
		await step()
	expect(warden.state == Warden.State.ADVANCE, "mortar waits while two attacks are telegraphed")
	director.release_token(other[0])
	hold(camp)
	await step()
	expect(warden.state == Warden.State.MORTAR_WINDUP and director.telegraphing() == 2, "mortar starts once a slot opens")
	for i in range(120):
		hold(camp)
		await step()
	expect(hazards.active_count() > 0 and director.telegraphing() == 1, "firing the mortar frees its slot")
	for node: Node in other:
		node.free()

	# --- Turn rate cap while advancing -----------------------------------
	await fresh(0)
	warden.slam_cooldown = 99.0
	var behind := warden.position - warden.facing * 15.0
	behind.y = ground
	var start_yaw := warden.rotation.y
	for i in range(240):
		hold(behind)
		await step()
	var swung := absf(angle_difference(start_yaw, warden.rotation.y))
	expect(swung > 2.5, "warden turns round toward a player behind it (%.2f rad)" % swung)
	expect(max_turn <= 2.1 + 1e-3, "turn rate never exceeds 2.1 rad/s while advancing (max %.3f)" % max_turn)
	expect(not lock_broken, "facing stays locked during SLAM_WINDUP")
	finished = true
