extends RefCounted

const INK := Color("192236")
const STEEL := Color("43546a")
const PEARL := Color("ede7d9")
const COPPER := Color("ce6138")
const CYAN := Color("27f5fa")
const GOLD := Color("ffbd31")
const CORAL := Color("ff4339")
const WHITE := Color("fff4d6")

static var surfaces := {}
static var blocks := {}

static func material(tint: Color, glow: float = 0.0) -> StandardMaterial3D:
	var key := Vector2i(tint.to_rgba32(), roundi(glow * 100.0))
	if not surfaces.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.roughness = 0.68
		if glow > 0:
			mat.emission_enabled = true
			mat.emission = tint
			mat.emission_energy_multiplier = glow
		surfaces[key] = mat
	return surfaces[key]

static func box(parent: Node3D, at: Vector3, size: Vector3, tint: Color, glow: float = 0.0) -> MeshInstance3D:
	if not blocks.has(size):
		var block := BoxMesh.new()
		block.size = size
		blocks[size] = block
	var part := MeshInstance3D.new()
	part.mesh = blocks[size]
	part.material_override = material(tint, glow)
	parent.add_child(part)
	part.position = at
	return part

static func hull(parent: CollisionObject3D, at: Vector3, size: Vector3) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	parent.add_child(collider)
	collider.position = at
	return collider

static func rod(parent: Node3D, tint: Color, glow: float = 1.0) -> MeshInstance3D:
	var part := box(parent, Vector3.ZERO, Vector3.ONE, tint, glow)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.hide()
	return part

static func span(part: MeshInstance3D, a: Vector3, b: Vector3, width: float) -> void:
	var length := a.distance_to(b)
	part.visible = length > 0.001
	if not part.visible:
		return
	var axis := (b - a) / length
	var up := Vector3.RIGHT if absf(axis.y) > 0.99 else Vector3.UP
	var frame := Basis.looking_at(axis, up).scaled_local(Vector3(width, width, length))
	part.global_transform = Transform3D(frame, (a + b) * 0.5)

static var _ray_query := PhysicsRayQueryParameters3D.new()

static func ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, mask: int, hit_from_inside := true) -> Dictionary:
	_ray_query.from = a
	_ray_query.to = b
	_ray_query.collision_mask = mask
	_ray_query.collide_with_areas = bool(mask & 4)
	_ray_query.hit_from_inside = hit_from_inside
	return space.intersect_ray(_ray_query)
