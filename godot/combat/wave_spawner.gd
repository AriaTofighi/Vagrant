extends Node3D

# Escalating grounded wave spawner with telegraphed Coral drop beacons,
# sector-spread ring spawning, wave-clear breathers + healing, and automatic
# cleanup of defeated enemies across endless waves.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Enemy = preload("res://combat/enemy.gd")
const Effects = preload("res://combat/effects.gd")

signal wave_started(wave_number: int)
signal wave_cleared(wave_number: int)
signal enemy_spawned(enemy: Enemy)
signal enemy_defeated(enemy: Enemy)

const BEACON_POOL := 16
const BREATHER_SECONDS := 2.5
const WAVE_HEAL := 30
const SECTOR_COUNT := 6

class PendingSpawn:
	var archetype := ""
	var position := Vector3.ZERO
	var is_air := false
	var remaining := 0.0
	var duration := 1.0
	var active := false
	var pillar: MeshInstance3D
	var ring: MeshInstance3D
	var diamond: MeshInstance3D
	var paint: StandardMaterial3D

var wave := 0
var total_kills := 0
var remaining_in_wave := 0
var breather_left := 0.0
var active := false
var max_alive := 7
var spawn_callback: Callable
var prune_callback: Callable
var ground_points: Array[Vector3] = []
var air_points: Array[Vector3] = []
var live_enemies: Array[Enemy] = []

var _queue: Array[String] = []
var _pending: Array[PendingSpawn] = []
var _prune_queue: Array[Enemy] = []
var _spawn_cd := 0.0
var _sector_cursor := 0
var _rng := RandomNumberGenerator.new()
var _ring_mesh: TorusMesh
var _pillar_mesh: BoxMesh
var _diamond_mesh: BoxMesh

func _ready() -> void:
	_ring_mesh = TorusMesh.new()
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.inner_radius = 0.80
	_ring_mesh.rings = 20
	_ring_mesh.ring_segments = 8
	_pillar_mesh = BoxMesh.new()
	_pillar_mesh.size = Vector3(0.32, 14.0, 0.32)
	_diamond_mesh = BoxMesh.new()
	_diamond_mesh.size = Vector3(1.5, 1.5, 1.5)

	for i in range(BEACON_POOL):
		var slot := PendingSpawn.new()
		slot.paint = Kit.material(Kit.CORAL, 2.8).duplicate() as StandardMaterial3D
		slot.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		slot.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		slot.pillar = MeshInstance3D.new()
		slot.pillar.mesh = _pillar_mesh
		slot.pillar.material_override = slot.paint
		slot.pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slot.pillar.hide()
		add_child(slot.pillar)

		slot.ring = MeshInstance3D.new()
		slot.ring.mesh = _ring_mesh
		slot.ring.material_override = slot.paint
		slot.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slot.ring.hide()
		add_child(slot.ring)

		slot.diamond = MeshInstance3D.new()
		slot.diamond.mesh = _diamond_mesh
		slot.diamond.material_override = slot.paint
		slot.diamond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slot.diamond.hide()
		add_child(slot.diamond)

		_pending.append(slot)

func start(initial_wave := 1) -> void:
	stop()
	total_kills = 0
	wave = initial_wave - 1
	active = true
	_begin_next_wave()

func stop() -> void:
	active = false
	breather_left = 0.0
	_queue.clear()
	_spawn_cd = 0.0
	remaining_in_wave = 0
	for slot in _pending:
		_hide_slot(slot)
	for enemy in live_enemies:
		if is_instance_valid(enemy):
			if prune_callback.is_valid():
				prune_callback.call(enemy)
	live_enemies.clear()
	_prune_queue.clear()

func pending_count() -> int:
	var count := 0
	for slot in _pending:
		if slot.active:
			count += 1
	return count

func _begin_next_wave() -> void:
	wave += 1
	_rng.seed = hash([wave, 9187])
	_queue = _build_roster(wave)
	_spawn_cd = 0.0
	remaining_in_wave = _queue.size() + pending_count() + live_enemies.size()
	wave_started.emit(wave)

func _build_roster(number: int) -> Array[String]:
	var list: Array[String] = []
	match number:
		1:
			max_alive = 7
			# Opening drop: 4 Skitterers + 2 Weavers -> instant Crab Champions flow.
			list.assign([
				"SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER", "WEAVER", "WEAVER",
				"SKITTERER", "SKITTERER", "STRIDER", "SKITTERER", "SKITTERER",
				"WEAVER", "WEAVER", "STRIDER",
			])
		2:
			max_alive = 9
			list.assign([
				"SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER",
				"WEAVER", "WEAVER", "STRIDER",
				"KESTREL", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER",
				"WEAVER", "WEAVER", "WARDEN",
				"SKITTERER", "SKITTERER", "SKITTERER", "STRIDER",
			])
		3:
			max_alive = 11
			list.assign([
				"SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER",
				"WEAVER", "WEAVER", "WEAVER", "STRIDER", "KESTREL",
				"WARDEN", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER", "SKITTERER",
				"WEAVER", "WEAVER", "STRIDER", "KESTREL", "WARDEN",
				"SKITTERER", "SKITTERER", "SKITTERER", "WEAVER",
			])
		_:
			# Endless credit-budget escalation: ~50% fodder, ~22% projectile casters, ~28% elites.
			var total := 24 + number * 6
			max_alive = mini(14, 8 + number)
			var elites: Array[String] = ["STRIDER", "KESTREL", "WARDEN"]
			for i in range(total):
				var roll := _rng.randf()
				if roll < 0.50:
					list.append("SKITTERER")
				elif roll < 0.72:
					list.append("WEAVER")
				else:
					list.append(elites[_rng.randi_range(0, elites.size() - 1)])
	return list

func _telegraph_time(archetype: String) -> float:
	match archetype:
		"SKITTERER": return 0.90
		"WEAVER": return 1.25
		_: return 1.45

func _is_air(archetype: String) -> bool:
	return archetype == "WEAVER" or archetype == "KESTREL"

func tick(dt: float, players: Array[Walker], fx: Effects) -> void:
	if not active:
		return

	# Clean up dead enemies deferred from previous tick so hit/death FX stay crisp.
	if not _prune_queue.is_empty():
		for enemy in _prune_queue:
			live_enemies.erase(enemy)
			if is_instance_valid(enemy) and prune_callback.is_valid():
				prune_callback.call(enemy)
		_prune_queue.clear()

	# Scan for newly defeated enemies.
	for enemy in live_enemies:
		if not is_instance_valid(enemy) or enemy.hp <= 0:
			if not _prune_queue.has(enemy):
				_prune_queue.append(enemy)
				total_kills += 1
				enemy_defeated.emit(enemy)

	# Handle breather countdown between waves.
	if breather_left > 0.0:
		breather_left = maxf(0.0, breather_left - dt)
		remaining_in_wave = 0
		if breather_left <= 0.0:
			_begin_next_wave()
		return

	# Advance active spawn beacons.
	for slot in _pending:
		if not slot.active:
			continue
		slot.remaining -= dt
		var progress := clampf(1.0 - slot.remaining / slot.duration, 0.0, 1.0)
		if slot.is_air:
			slot.diamond.rotation = Vector3(progress * PI * 2.0, progress * PI * 3.0, PI * 0.25)
			var s := lerpf(0.35, 1.25, progress)
			slot.diamond.scale = Vector3.ONE * s
			slot.paint.albedo_color.a = lerpf(0.45, 0.95, progress)
		else:
			var ring_scale := lerpf(2.4, 0.6, progress)
			slot.ring.scale = Vector3(ring_scale, 1.0, ring_scale)
			slot.pillar.scale = Vector3(lerpf(0.45, 1.15, progress), 1.0, lerpf(0.45, 1.15, progress))
			slot.paint.albedo_color.a = lerpf(0.35, 0.92, progress)
		if slot.remaining <= 0.0:
			_materialize(slot, fx)

	# Queue new telegraphed drop-ins when below the active cap.
	_spawn_cd = maxf(0.0, _spawn_cd - dt)
	var live_count := live_enemies.size() - _prune_queue.size()
	var active_total := live_count + pending_count()
	if not _queue.is_empty() and active_total < max_alive and _spawn_cd <= 0.0:
		var burst := 2 if (live_count == 0 and _queue.size() >= 2 and active_total + 2 <= max_alive) else 1
		var focus := _primary_player(players)
		for _i in range(burst):
			if _queue.is_empty():
				break
			var next_kind: String = _queue.pop_front()
			if not _open_beacon(next_kind, focus, fx):
				_queue.push_front(next_kind)
				break
		_spawn_cd = 0.22 if live_count < 3 else _rng.randf_range(0.35, 0.75)

	remaining_in_wave = _queue.size() + pending_count() + maxi(0, live_enemies.size() - _prune_queue.size())

	# Wave cleared! Heal living players, refill hover charge, pause briefly.
	if remaining_in_wave == 0 and _queue.is_empty() and pending_count() == 0:
		breather_left = BREATHER_SECONDS
		for walker in players:
			if is_instance_valid(walker) and walker.health > 0:
				walker.health = mini(100, walker.health + WAVE_HEAL)
				walker.hover_charge = 1.0
		if fx:
			fx.audio.play("slingshot", -12, &"Movement", 1.05)
		wave_cleared.emit(wave)

func _primary_player(players: Array[Walker]) -> Walker:
	for walker in players:
		if is_instance_valid(walker) and walker.health > 0:
			return walker
	return null

func _open_beacon(archetype: String, player: Walker, fx: Effects) -> bool:
	var slot: PendingSpawn
	for candidate in _pending:
		if not candidate.active:
			slot = candidate
			break
	if slot == null:
		return false
	var is_air := _is_air(archetype)
	var pos := _pick_spawn_position(is_air, player)
	slot.archetype = archetype
	slot.position = pos
	slot.is_air = is_air
	slot.duration = _telegraph_time(archetype)
	slot.remaining = slot.duration
	slot.active = true
	if is_air:
		slot.diamond.position = pos
		slot.diamond.scale = Vector3.ONE * 0.35
		slot.diamond.show()
		slot.pillar.hide()
		slot.ring.hide()
	else:
		slot.pillar.position = pos + Vector3.UP * 7.0
		slot.pillar.scale = Vector3(0.45, 1.0, 0.45)
		slot.pillar.show()
		slot.ring.position = pos + Vector3.UP * 0.14
		slot.ring.scale = Vector3(2.4, 1.0, 2.4)
		slot.ring.show()
		slot.diamond.hide()
	slot.paint.albedo_color.a = 0.4
	if fx:
		fx.audio.spatial("anchor", pos, -16, &"Enemies", 0.90 if archetype == "WARDEN" else 1.25)
	return true

func _pick_spawn_position(is_air: bool, player: Walker) -> Vector3:
	var pool := air_points if is_air else ground_points
	if pool.is_empty():
		return Vector3(0, 14.0 if is_air else 0.02, -20.0)
	var origin := player.global_position if player else Vector3.ZERO
	var sector := _sector_cursor % SECTOR_COUNT
	_sector_cursor += 1
	var best := pool[0]
	var best_score := -INF
	for i in range(pool.size()):
		var pt := pool[i]
		var flat := (pt - origin).slide(Vector3.UP)
		var dist := flat.length()
		var angle := fposmod(atan2(flat.x, flat.z), TAU)
		var pt_sector := floori(angle / (TAU / float(SECTOR_COUNT))) % SECTOR_COUNT
		var score := 0.0
		# Prefer 18-52 m ring; fall back cleanly to >=12 m if crowded.
		if dist >= 18.0 and dist <= 52.0:
			score += 20.0
		elif dist >= 12.0:
			score += 8.0
		else:
			score -= 25.0
		# Rotate preferred sector around the player to create exciting pincers.
		if pt_sector == sector:
			score += 12.0
		elif absi(pt_sector - sector) == 1 or absi(pt_sector - sector) == SECTOR_COUNT - 1:
			score += 4.0
		# Keep beacons spaced at least 4 m apart.
		for other in _pending:
			if other.active and other.position.distance_squared_to(pt) < 16.0:
				score -= 30.0
		# Slight jitter so repeated waves feel organic.
		score += _rng.randf_range(0.0, 2.5)
		if score > best_score:
			best_score = score
			best = pt
	return best

func _materialize(slot: PendingSpawn, fx: Effects) -> void:
	var archetype := slot.archetype
	var pos := slot.position
	_hide_slot(slot)
	if not spawn_callback.is_valid():
		return
	var enemy: Enemy = spawn_callback.call(archetype, pos)
	if enemy == null:
		return
	live_enemies.append(enemy)
	enemy_spawned.emit(enemy)
	if fx:
		fx.burst(pos + Vector3.UP * (0.0 if slot.is_air else 1.2), Vector3.UP, Kit.CORAL, 14 if archetype == "SKITTERER" else 22, true)
		fx.audio.spatial("servo", pos, -12, &"Enemies", 0.85 if archetype == "WARDEN" else 1.15)

func _hide_slot(slot: PendingSpawn) -> void:
	slot.active = false
	slot.pillar.hide()
	slot.ring.hide()
	slot.diamond.hide()
