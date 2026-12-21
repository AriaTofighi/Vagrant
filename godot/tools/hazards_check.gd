extends SceneTree

# Headless checks for the shared hazard pool: shockwave hit-once and jump
# clearance, floor burn band, mortar landing time and blast, and clear().
const Hazards = preload("res://combat/hazards.gd")
const Walker = preload("res://player/walker.gd")
const DT := 1.0 / 120.0
var hazards: Hazards
var grounded: Walker
var airborne: Walker
var hits: Dictionary[int, int] = {}
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var deck := StaticBody3D.new()
	deck.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	shape.position.y = -0.5
	deck.add_child(shape)
	stage.add_child(deck)
	hazards = Hazards.new()
	stage.add_child(hazards)
	grounded = Walker.new()
	airborne = Walker.new()
	stage.add_child(grounded)
	stage.add_child(airborne)
	grounded.set_physics_process(false)
	airborne.set_physics_process(false)
	hazards.incoming.connect(_on_incoming)
	await physics_frame
	await physics_frame

	# Shockwave: the grounded player at 10 m is hit once; one 2 m up is not.
	_place(grounded, Vector3(10, 0, 0))
	_place(airborne, Vector3(0, 2.0, 10))
	hits.clear()
	hazards.spawn_shockwave(Vector3.ZERO, 18.0, 16.0, 0.9, 1.15, 22)
	await _run(int(18.0 / 16.0 * 120.0) + 6)
	check("shockwave hits grounded player exactly once", _hits(grounded) == 1)
	check("shockwave misses player 2 m above deck", _hits(airborne) == 0)
	check("shockwave expires after max radius", hazards.active_count() == 0)

	# Floor burn: inside the band takes damage, outside does not.
	_place(grounded, Vector3(5, 0, 0))
	_place(airborne, Vector3(0, 0, 9))
	hits.clear()
	hazards.spawn_burn(Vector3.ZERO, 4.0, 6.0, 1.0, 14)
	await _run(60)
	check("burn damages player inside the band", _hits(grounded) >= 1)
	check("burn spares player outside the band", _hits(airborne) == 0)
	await _run(70)
	check("burn expires after ttl", hazards.active_count() == 0)

	# Mortar: lands at the target on time and damages a player standing there.
	var target := Vector3(6, 0, -8)
	_place(grounded, target)
	_place(airborne, Vector3(-15, 0, 15))
	hits.clear()
	var flight := 1.3
	hazards.spawn_mortar(Vector3(0, 5, 0), target, flight, 4.2, 18)
	var shell: Hazards.Mortar = null
	for m in hazards.mortars:
		if m.active:
			shell = m
	var ticks := 0
	while hazards.active_count() > 0 and ticks < 400:
		await _run(1)
		ticks += 1
	var expected := roundi(flight * 120.0)
	print("  mortar landed after ", ticks, " ticks (expected ", expected, ") at ", shell.position)
	check("mortar lands within flight_time +/- 2 ticks", absi(ticks - expected) <= 2)
	check("mortar lands near target", shell.position.distance_to(target) < 0.5)
	check("mortar damages player at target", _hits(grounded) == 1)
	check("mortar spares distant player", _hits(airborne) == 0)

	# clear() deactivates everything.
	hazards.spawn_shockwave(Vector3.ZERO, 30.0, 10.0, 0.9, 1.15, 22)
	hazards.spawn_burn(Vector3.ZERO, 2.0, 3.0, 3.0, 14)
	hazards.spawn_beam(Vector3(0, 2, 0), Vector3(10, 2, 0))
	hazards.spawn_mortar(Vector3(0, 5, 0), target, 1.5, 4.2, 18)
	await _run(2)
	check("spawned hazards are active", hazards.active_count() == 4)
	hazards.clear()
	check("clear() deactivates everything", hazards.active_count() == 0)

	# Pool exhaustion reuses the oldest slot instead of failing.
	for i in range(10):
		hazards.spawn_beam(Vector3.ZERO, Vector3(0, 0, i + 1))
	check("beam pool reuses oldest when exhausted", hazards.active_count() == 8)
	hazards.clear()

	print("FAIL" if failed else "PASS", " hazards_check")
	quit(1 if failed else 0)

func _run(count: int) -> void:
	var players: Array[Walker] = [grounded, airborne]
	for i in range(count):
		await physics_frame
		hazards.tick(DT, players)

func _place(player: Walker, at: Vector3) -> void:
	player.position = at
	player.velocity = Vector3.ZERO
	player.protection = 0.0
	player.health = 100

func _on_incoming(victim: Walker, amount: int) -> void:
	var id := victim.get_instance_id()
	hits[id] = hits.get(id, 0) + 1
	victim.take_damage(amount)

func _hits(player: Walker) -> int:
	return hits.get(player.get_instance_id(), 0)

func check(label: String, ok: bool) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failed = true
