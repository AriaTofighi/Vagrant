extends Node3D

# Drops machines into an arena: coral beacons that warn of each landing, a queue
# of what comes next, and cleanup of the defeated. hunt.gd decides who comes.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Enemy = preload("res://combat/enemy.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Effects = preload("res://combat/effects.gd")

signal enemy_spawned(enemy: Enemy)
signal enemy_defeated(enemy: Enemy)
signal beacon(archetype: String, at: Vector3, seconds: float)

const BEACON_POOL := 16
const COUNTDOWN_SECONDS := 3.0
const SECTOR_COUNT := 6
class PendingSpawn:
	var archetype := ""
	var position := Vector3.ZERO
	var is_air := false
	var remaining := 0.0
	var duration := 1.0
	var active := false
	var guarding := false
	# A machine that is already here and is being moved.
	var mover = null
	var pillar: MeshInstance3D
	var ring: MeshInstance3D
	var diamond: MeshInstance3D
	var paint: StandardMaterial3D

var theme := ""
# Varies spawn order and placement between runs. Zero is the fixed test run.
var run_seed := 0
var total_kills := 0
# Machines still to come, on their way or standing.
var remaining := 0
var preparation_left := 0.0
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
var _wave_drops := 0
# Give every member of the opening group the same long warning.
var _opening_drops := 4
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

func start(overview_seconds := 0.0) -> void:
	stop()
	_sector_cursor = 0
	total_kills = 0
	active = true
	_wave_drops = 0
	preparation_left = overview_seconds + COUNTDOWN_SECONDS
	_rng.seed = hash([1, 9187, run_seed])
	_spawn_cd = 0.0

# A player who takes over the camera early still gets all three beats.
func skip_overview() -> void:
	preparation_left = minf(preparation_left, COUNTDOWN_SECONDS)

func stop() -> void:
	active = false
	preparation_left = 0.0
	_queue.clear()
	_spawn_cd = 0.0
	remaining = 0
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

# An Agent's death ends the fight. The remaining machines shut down.
func dismiss(fx: Effects) -> void:
	_queue.clear()
	for slot in _pending:
		_hide_slot(slot)
	for enemy in live_enemies.duplicate():
		if not is_instance_valid(enemy):
			continue
		if enemy.hp > 0 and fx:
			fx.wreckage.scatter(enemy.position + Vector3.UP, enemy.marker_height)
		if prune_callback.is_valid():
			prune_callback.call(enemy)
	live_enemies.clear()
	_prune_queue.clear()

func tick(dt: float, players: Array[Walker], fx: Effects, yaw := 0.0) -> void:
	if not active:
		return
	if preparation_left > 0.0:
		preparation_left = maxf(0.0, preparation_left - dt)
		if preparation_left > 0.0:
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

	_advance_beacons(dt)
	for slot in _pending:
		if not slot.active:
			continue
		if slot.remaining <= 0.0:
			# A swing can carry the player across a beacon after it opens.
			# Give the machine another full warning elsewhere instead of
			# materializing it within striking distance.
			var too_close := false
			for walker in players:
				if walker.health > 0 and walker.global_position.distance_squared_to(slot.position) < 100.0:
					too_close = true
					break
			if too_close:
				if slot.mover == null:
					_requeue(slot)
				_hide_slot(slot)
				continue
			_materialize(slot, fx)

	# Queue new telegraphed drop-ins when below the active cap.
	_spawn_cd = maxf(0.0, _spawn_cd - dt)
	var live_count := live_enemies.size() - _prune_queue.size()
	var active_total := live_count + pending_count()
	if not _queue.is_empty() and active_total < max_alive and _spawn_cd <= 0.0:
		# Pending arrivals count toward the pace even before a machine lands.
		var focus := _primary_player(players)
		if _open_beacon(_queue[0], focus, fx, yaw):
			_queue.pop_front()
			_wave_drops += 1
		if _wave_drops <= _opening_drops:
			_spawn_cd = 1.35
		else:
			_spawn_cd = _rng.randf_range(0.4, 0.75)

	remaining = _queue.size() + pending_count() + maxi(0, live_enemies.size() - _prune_queue.size())

func _requeue(slot: PendingSpawn) -> void:
	_queue.push_front(slot.archetype)

func _advance_beacons(dt: float) -> void:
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

# Who the next machine lands near. In a group, everyone takes a turn.
func _primary_player(players: Array[Walker]) -> Walker:
	var count := 0
	for walker in players:
		if is_instance_valid(walker) and walker.health > 0:
			count += 1
	if count == 0:
		return null
	var pick := _wave_drops % count
	for walker in players:
		if is_instance_valid(walker) and walker.health > 0:
			if pick == 0:
				return walker
			pick -= 1
	return null

func _free_slot() -> PendingSpawn:
	for candidate in _pending:
		if not candidate.active:
			return candidate
	return null

func _open_beacon(archetype: String, player: Walker, fx: Effects, yaw: float) -> bool:
	var slot := _free_slot()
	if slot == null:
		return false
	var is_air := Catalog.is_flying(archetype)
	var opening := _wave_drops < _opening_drops
	var seconds := maxf(Catalog.drop_time(archetype), 2.4 if opening else 1.4)
	var pos := _pick_spawn_position(is_air, player, seconds, yaw, opening)
	_place_beacon(slot, archetype, pos, seconds)
	beacon.emit(archetype, pos, seconds)
	if fx:
		fx.audio.spatial("anchor", pos, -16, &"Enemies", 0.90 if Catalog.is_heavy(archetype) else 1.25)
	return true

func _place_beacon(slot: PendingSpawn, archetype: String, pos: Vector3, seconds: float) -> void:
	var is_air := Catalog.is_flying(archetype)
	slot.duration = seconds
	slot.archetype = archetype
	slot.position = pos
	slot.is_air = is_air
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

func _pick_spawn_position(is_air: bool, player: Walker, delay: float, yaw: float, opening: bool) -> Vector3:
	var pool := air_points if is_air else ground_points
	if pool.is_empty():
		return Vector3(0, 14.0 if is_air else 0.02, -20.0)
	var origin := player.global_position if player else Vector3.ZERO
	# Keep the fight near the landing route during a fast swing. Limit the
	# prediction because the player can turn before the beacon resolves.
	var lead := (player.velocity.slide(Vector3.UP) * delay).limit_length(20.0) if player else Vector3.ZERO
	var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
	var flank := forward.rotated(Vector3.UP, deg_to_rad(55.0 if _wave_drops % 2 == 0 else -55.0))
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
		var bearing := flat.normalized()
		var arrival := (flat - lead).length()
		var score := -absf(arrival - (48.0 if opening else 36.0)) * 0.45
		score -= maxf(0.0, dist - 60.0)
		if minf(dist, arrival) < (32.0 if opening else 19.0):
			score -= 60.0
		# Alternate visible flanks without dropping into the player's sightline.
		if opening:
			score += 24.0 * bearing.dot(flank)
		elif pt_sector == sector:
			score += 9.0
		elif absi(pt_sector - sector) in [1, SECTOR_COUNT - 1]:
			score += 3.0
		if bearing.dot(forward) > 0.92:
			score -= 15.0
		# Separate active beacons and avoid stacking a new drop on a live group.
		for enemy in live_enemies:
			if is_instance_valid(enemy) and enemy.hp > 0 and enemy.position.distance_squared_to(pt) < 100.0:
				score -= 12.0
		for other in _pending:
			if other.active and other.position.distance_squared_to(pt) < 196.0:
				score -= 30.0
		# Slight jitter so repeated groups feel organic.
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
		fx.burst(pos + Vector3.UP * (0.0 if slot.is_air else 1.2), Vector3.UP, Kit.CORAL, 14 if enemy.is_fodder else 22, true)
		fx.audio.spatial("servo", pos, -12, &"Enemies", 0.85 if Catalog.is_heavy(archetype) else 1.15)

func _hide_slot(slot: PendingSpawn) -> void:
	slot.active = false
	slot.guarding = false
	slot.mover = null
	slot.pillar.hide()
	slot.ring.hide()
	slot.diamond.hide()
