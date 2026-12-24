extends SceneTree

# Headless checks for the Kestrel sniper on the Practice combat deck: flight
# envelope, a clean hit on a stationary player, a late lateral dash evading
# the frozen aim, cover breaking the lock, and the Tier 4 double shot.
const Practice = preload("res://practice.gd")
const Course = preload("res://course.gd")
const Walker = preload("res://player/walker.gd")
const Kestrel = preload("res://combat/enemies/kestrel.gd")
const Hazards = preload("res://combat/hazards.gd")
const EncounterDirector = preload("res://combat/director.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const DT := 1.0 / 120.0
const SPAWN := Vector3(0, 16.0, -108)

var game: Practice
var hazards: Hazards
var director: EncounterDirector
var kestrel: Kestrel
var bounds: AABB
var hits: Array[int] = []
var failed := false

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
	var offset := game.course.combat_offset
	bounds = AABB(offset + Vector3(-Course.ARENA_WIDTH / 2, 0, Course.ARENA_FRONT - Course.ARENA_DEPTH),
		Vector3(Course.ARENA_WIDTH, 32, Course.ARENA_DEPTH))
	hazards = Hazards.new()
	game.add_child(hazards)
	await physics_frame
	await physics_frame

	await _flight()
	await _stationary()
	await _late_dash()
	await _cover()
	await _double_shot()
	await _sidestep_follow_up()

	print("FAIL" if failed else "PASS", " kestrel_check")
	hazards.clear()
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)

func _spawn(tier: int, at := SPAWN) -> void:
	if kestrel:
		kestrel.queue_free()
		await physics_frame
	hits.clear()
	hazards.clear()
	var profile := DifficultyProfile.for_tier(tier)
	director = EncounterDirector.new()
	director.difficulty = profile
	kestrel = Kestrel.new()
	kestrel.entity_id = 7
	game.add_child(kestrel)
	kestrel.spawn(game.course.combat_offset + at, profile, director, hazards, bounds, game.course.chase_obstacles)
	director.enemies = [kestrel]
	kestrel.incoming.connect(func(_victim: Walker, amount: int) -> void: hits.append(amount))

func _place(at: Vector3) -> void:
	game.player.global_position = at
	game.player.velocity = Vector3.ZERO
	game.player.low = false

func _step() -> void:
	await physics_frame
	director.tick(DT)
	kestrel.tick(DT, game.players, game.fx, false)
	hazards.tick(DT, game.players)

# Steps until the predicate holds or the limit runs out; returns true on success.
func _until(condition: Callable, limit: int) -> bool:
	for i in limit:
		await _step()
		if condition.call():
			return true
	return false

func _flight() -> void:
	await _spawn(0)
	var center := game.course.combat_offset + Vector3(0, 0, -95)
	var deck := bounds.position.y
	var low := INF
	var high := -INF
	var outside := 0
	var locks := 0
	var was_locking := false
	var clipped := 0
	var probe := PhysicsShapeQueryParameters3D.new()
	var hull := BoxShape3D.new()
	hull.size = Vector3(3.2, 0.95, 1.9)
	probe.shape = hull
	probe.collision_mask = 1
	var space := game.get_world_3d().direct_space_state
	for i in 20 * 120:
		var angle := i * DT * 0.35
		_place(center + Vector3(sin(angle), 0, cos(angle)) * 11.0)
		await _step()
		var at := kestrel.global_position
		low = minf(low, at.y - deck)
		high = maxf(high, at.y - deck)
		if at.x < bounds.position.x + 5.99 or at.x > bounds.end.x - 5.99 \
				or at.z < bounds.position.z + 5.99 or at.z > bounds.end.z - 5.99:
			outside += 1
		probe.transform = kestrel.global_transform
		if not space.intersect_shape(probe, 1).is_empty():
			clipped += 1
		var locking := kestrel.state == Kestrel.State.LOCK
		if locking and not was_locking:
			locks += 1
		was_locking = locking
	print("  flight altitude ", snappedf(low, 0.01), "..", snappedf(high, 0.01), " outside ticks ", outside,
		" clipped ticks ", clipped, " locks ", locks, " shots ", kestrel.shots, " aborts ", kestrel.aborts)
	check("stays inside the 12-22 m altitude band for 20 s", low >= 11.99 and high <= 22.01)
	check("stays inside the arena inset 6 m for 20 s", outside == 0)
	check("never clips into world geometry", clipped == 0)
	check("locks and fires while orbiting", locks > 0 and kestrel.shots > 0)

func _stationary() -> void:
	await _spawn(0)
	_place(game.course.combat_offset + Vector3(4, 0, -95))
	var fired := await _until(func() -> bool: return kestrel.shots > 0, 10 * 120)
	print("  stationary shots ", kestrel.shots, " hits ", hits)
	check("Tier 0 stationary player in the open is hit for 30", fired and hits == [30])

func _late_dash() -> void:
	await _spawn(0)
	var spot := game.course.combat_offset + Vector3(4, 0, -95)
	_place(spot)
	var frozen := await _until(func() -> bool:
		return kestrel.state == Kestrel.State.LOCK and kestrel.lock_left <= Kestrel.FREEZE, 10 * 120)
	var across := kestrel.beam_dir.cross(Vector3.UP).normalized()
	var ticks := int(Kestrel.FREEZE * 120.0)
	for i in ticks:
		_place(spot + across * 6.0 * float(i + 1) / ticks)
		await _step()
		if kestrel.shots > 0:
			break
	await _until(func() -> bool: return kestrel.shots > 0, 12)
	print("  late dash shots ", kestrel.shots, " hits ", hits, " moved ", snappedf(game.player.global_position.distance_to(spot), 0.01))
	check("lateral dash during the final 0.15 s freeze evades", frozen and kestrel.shots == 1 and hits.is_empty())

func _cover() -> void:
	await _spawn(0)
	var space := game.get_world_3d().direct_space_state
	var block := AABB()
	var best := 0.0
	for obstacle in game.course.chase_obstacles:
		var center := obstacle.get_center()
		if not bounds.grow(-2).has_point(Vector3(center.x, bounds.position.y + 5.0, center.z)):
			continue
		var top: Dictionary = _down_ray(space, Vector3(center.x, 40, center.z), Vector3(center.x, -1, center.z))
		var height: float = top.get("position", Vector3.ZERO).y - bounds.position.y
		if height > best and height < 8.0:
			best = height
			block = obstacle
	var real := AABB(block.position + Vector3(1.55, 0, 1.55), block.size - Vector3(3.1, 0, 3.1))
	var middle := real.get_center()
	middle.y = bounds.position.y
	print("  cover block at ", middle, " size ", real.size, " top ", snappedf(best, 0.01))
	# Start in the open beside the block so the lock can begin.
	var away := (middle - kestrel.global_position).slide(Vector3.UP).normalized()
	_place(middle + away.cross(Vector3.UP) * (real.size.x + real.size.z))
	var locked := await _until(func() -> bool: return kestrel.state == Kestrel.State.LOCK, 10 * 120)
	var hidden := true
	var aborted := false
	for i in 120:
		away = (middle - kestrel.global_position).slide(Vector3.UP).normalized()
		var half := real.size * 0.5
		var reach := minf(half.x / maxf(absf(away.x), 0.001), half.z / maxf(absf(away.z), 0.001))
		_place(middle + away * (reach + 0.55))
		if kestrel.cover_line_clear(kestrel.muzzle(), game.player.chest()):
			hidden = false
		await _step()
		if kestrel.aborts > 0:
			aborted = true
			break
	print("  cover locked ", locked, " hidden ", hidden, " aborted ", aborted, " shots ", kestrel.shots, " hits ", hits)
	check("cover blocks the line to the player", locked and hidden)
	check("player behind cover is not hit and the lock aborts", aborted and kestrel.shots == 0 and hits.is_empty())
	check("lock token is released on abort", director.telegraphing() == 0)

func _double_shot() -> void:
	await _spawn(4)
	_place(game.course.combat_offset + Vector3(4, 0, -95))
	var fired := await _until(func() -> bool: return kestrel.shots >= 2, 10 * 120)
	var profile := DifficultyProfile.for_tier(4)
	var expected: Array[int] = [roundi(30 * profile.damage_scale), roundi(22 * profile.damage_scale)]
	print("  tier 4 shots ", kestrel.shots, " hits ", hits, " expected ", expected)
	check("Tier 4 fires two beams (30 + 22 scaled)", fired and hits == expected)

# Use the dash on the first beam, then step off the second line from rest.
func _sidestep_follow_up() -> void:
	await _spawn(5)
	var spot := game.course.combat_offset + Vector3(4, 0, -95)
	_place(spot)
	var first := await _until(func() -> bool:
		return kestrel.state == Kestrel.State.LOCK and kestrel.lock_left <= Kestrel.FREEZE, 10 * 120)
	check("first beam commits", first)
	if not first:
		return
	var across := kestrel.beam_dir.cross(Vector3.UP).normalized()
	for i in int(Kestrel.FREEZE / DT):
		_place(game.player.global_position + across * game.motion.dash_speed * DT)
		await _step()
		if kestrel.shots > 0:
			break
	var second := await _until(func() -> bool:
		return kestrel.state == Kestrel.State.FOLLOWUP and kestrel.lock_left <= Kestrel.FOLLOWUP_FREEZE, 120)
	check("follow-up commits after the first dodge", second and hits.is_empty())
	if not second:
		return
	var locked := kestrel.beam_dir
	across = locked.cross(Vector3.UP).normalized()
	var speed := Vector3.ZERO
	for i in 60:
		# Allow 150 ms to react to the bright laser.
		if i >= 18:
			speed = game.player.ground_velocity(speed, across, game.motion.run_speed, game.motion, DT)
			_place(game.player.global_position + speed * DT)
		await _step()
		if kestrel.shots == 2:
			break
	check("a normal sidestep avoids the second beam", kestrel.shots == 2 and hits.is_empty() and kestrel.beam_dir.is_equal_approx(locked))

func _down_ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))

func check(label: String, ok: bool) -> void:
	print("  ", "ok   " if ok else "FAIL ", label)
	if not ok:
		failed = true
