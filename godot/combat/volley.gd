extends Node3D

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
signal dodged(walker: Walker)
signal incoming(victim: Walker, amount: int)
signal fired(origin: Vector3, velocity: Vector3, damage: int, radius: float, ttl: float)

# Leave room for overlapping fans and streams in the larger final waves.
const POOL_SIZE := 320
const DODGE_MARGIN := 0.75
const PLAYER_RADIUS := 0.40
const PLAYER_LOW_FOOT := 0.45
const PLAYER_HIGH_HEAD := 1.55

class Bolt:
	var visual_scale := 1.0
	var wall_checked := false
	var position: Vector3
	var velocity: Vector3
	var damage := 10
	var radius := 0.42
	var ttl := 0.0
	var max_ttl := 4.5

# Raised while the player is spotted.
var haste := 1.0
var bolts: Array[Bolt] = []
var _cursor := 0
var _orb_mesh: SphereMesh
var _orb_paint: StandardMaterial3D
var _mesh_node: MultiMeshInstance3D
var _multi_mesh: MultiMesh
var _ray_query := PhysicsRayQueryParameters3D.new()
var _dirty := false

func _ready() -> void:
	_orb_mesh = SphereMesh.new()
	_orb_mesh.radius = 0.26
	_orb_mesh.height = 0.52
	_orb_mesh.radial_segments = 10
	_orb_mesh.rings = 6
	_orb_paint = Kit.material(Kit.CORAL, 2.6).duplicate() as StandardMaterial3D
	_orb_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Show only the back of a slightly larger shell around the coral bolt.
	var rim := StandardMaterial3D.new()
	rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim.albedo_color = Color(Kit.INK, 0.65)
	rim.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rim.cull_mode = BaseMaterial3D.CULL_FRONT
	rim.grow = true
	rim.grow_amount = 0.025
	_orb_paint.next_pass = rim
	_ray_query.hit_from_inside = true
	_multi_mesh = MultiMesh.new()
	_multi_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_multi_mesh.mesh = _orb_mesh
	_multi_mesh.instance_count = POOL_SIZE
	_multi_mesh.visible_instance_count = 0
	_mesh_node = MultiMeshInstance3D.new()
	_mesh_node.multimesh = _multi_mesh
	_mesh_node.material_override = _orb_paint
	_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node.custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	_mesh_node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_mesh_node)
	for i in range(POOL_SIZE):
		bolts.append(Bolt.new())

var _active_count := 0

func has_active() -> bool:
	return _active_count > 0

func _claim() -> Bolt:
	for i in range(bolts.size()):
		var index := (_cursor + i) % bolts.size()
		if bolts[index].ttl <= 0.0:
			_cursor = (index + 1) % bolts.size()
			return bolts[index]
	var reused := bolts[_cursor]
	_cursor = (_cursor + 1) % bolts.size()
	return reused

func fire_bolt(origin: Vector3, velocity: Vector3, damage := 10, radius := 0.42, ttl := 4.5) -> void:
	var bolt := _claim()
	if bolt.ttl <= 0.0:
		_active_count += 1
	bolt.position = origin
	bolt.velocity = velocity * haste
	bolt.damage = damage
	bolt.radius = radius
	bolt.max_ttl = maxf(ttl, 0.05)
	bolt.ttl = bolt.max_ttl
	bolt.visual_scale = clampf(radius / 0.42, 0.6, 1.8)
	if is_inside_tree():
		if bolt.velocity.length_squared() > 0.0001:
			_ray_query.from = origin
			_ray_query.to = origin + bolt.velocity * bolt.max_ttl
			_ray_query.collision_mask = 1
			_ray_query.collide_with_areas = false
			_ray_query.hit_from_inside = true
			var hit := get_world_3d().direct_space_state.intersect_ray(_ray_query)
			if not hit.is_empty():
				bolt.ttl = minf(bolt.ttl, origin.distance_to(hit.position) / bolt.velocity.length())
		bolt.wall_checked = true
	else:
		bolt.wall_checked = false
	_dirty = true
	fired.emit(origin, bolt.velocity, damage, radius, ttl)

func launch_fan(origin: Vector3, forward: Vector3, count: int, spread_rad: float, speed: float, damage := 12) -> void:
	if count <= 0:
		return
	var dir := forward.normalized()
	if count == 1:
		fire_bolt(origin, dir * speed, damage, 0.44, 4.5)
		return
	for i in range(count):
		var t := float(i) / float(count - 1) - 0.5
		fire_bolt(origin, dir.rotated(Vector3.UP, t * spread_rad) * speed, damage, 0.44, 4.5)

func launch_ring(origin: Vector3, forward: Vector3, count: int, cone_rad: float, speed: float, damage := 12) -> void:
	if count <= 0:
		return
	var dir := forward.normalized()
	var up := Vector3.RIGHT if absf(dir.y) > 0.99 else Vector3.UP
	var right := dir.cross(up).normalized()
	var ortho := right.cross(dir).normalized()
	var radial := tan(cone_rad)
	for i in range(count):
		var angle := TAU * float(i) / float(count)
		var aim := (dir + (right * cos(angle) + ortho * sin(angle)) * radial).normalized()
		fire_bolt(origin, aim * speed, damage, 0.44, 4.8)

func active_count() -> int:
	return _active_count

func tick(dt: float, players: Array[Walker] = []) -> void:
	if _active_count == 0:
		return
	var space := get_world_3d().direct_space_state
	var alive := 0
	for bolt in bolts:
		if bolt.ttl <= 0.0:
			continue
		var from := bolt.position
		var to := from + bolt.velocity * dt
		bolt.ttl -= dt
		var hit_world := false
		if players.is_empty() or not bolt.wall_checked:
			_ray_query.from = from
			_ray_query.to = to
			_ray_query.collision_mask = 1 if not players.is_empty() else (1 | 8)
			_ray_query.collide_with_areas = false
			_ray_query.hit_from_inside = true
			var hit := space.intersect_ray(_ray_query)
			if not hit.is_empty():
				hit_world = true
				if players.is_empty() and hit.collider is Walker:
					incoming.emit(hit.collider, bolt.damage)
				bolt.ttl = 0.0
		if not hit_world and not players.is_empty() and bolt.ttl > 0.0:
			for walker in players:
				if not is_instance_valid(walker) or walker.health <= 0:
					continue
				var foot := walker.global_position + Vector3.UP * PLAYER_LOW_FOOT
				var head := walker.global_position + Vector3.UP * (1.05 if walker.low else PLAYER_HIGH_HEAD)
				var pair := Geometry3D.get_closest_points_between_segments(from, to, foot, head)
				var gap := pair[0].distance_to(pair[1]) - bolt.radius - PLAYER_RADIUS
				if gap <= 0.0 and walker.phasing > 0.0:
					# It goes straight through, which is as close as a dodge gets.
					if (((foot + head) * 0.5) - to).dot(bolt.velocity) <= 0.0 and (((foot + head) * 0.5) - from).dot(bolt.velocity) > 0.0:
						dodged.emit(walker)
					continue
				if gap <= 0.0:
					incoming.emit(walker, bolt.damage)
					bolt.ttl = 0.0
					break
				# Count the pass only as the bolt crosses the player and starts moving away.
				var center := (foot + head) * 0.5
				if gap <= DODGE_MARGIN and (center - from).dot(bolt.velocity) > 0.0 \
						and (center - to).dot(bolt.velocity) <= 0.0 \
						and walker.velocity.slide(bolt.velocity.normalized()).length_squared() >= 4.0:
					dodged.emit(walker)
		bolt.position = to
		if bolt.ttl > 0.0:
			alive += 1
	_active_count = alive
	_dirty = true

# A landing pulse clears this player's copy of nearby enemy bolts.
func clear_near(at: Vector3, radius: float) -> bool:
	if _active_count == 0:
		return false
	var cleared := false
	for bolt in bolts:
		if bolt.ttl > 0.0 and bolt.position.distance_squared_to(at) <= radius * radius:
			bolt.ttl = 0.0
			_active_count -= 1
			cleared = true
	if cleared:
		_dirty = true
	return cleared

func clear() -> void:
	for bolt in bolts:
		bolt.ttl = 0.0
	_active_count = 0
	_dirty = false
	_sync_visuals()

func _process(_dt: float) -> void:
	if _dirty:
		_dirty = false
		_sync_visuals()

func _sync_visuals() -> void:
	if _multi_mesh == null:
		return
	var count := 0
	for bolt in bolts:
		if bolt.ttl > 0.0:
			_multi_mesh.set_instance_transform(count, Transform3D(Basis.from_scale(Vector3.ONE * bolt.visual_scale), bolt.position))
			count += 1
	_multi_mesh.visible_instance_count = count
