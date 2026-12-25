extends Node3D

# Gold scrap thrown out by every machine the player destroys. It hangs for a
# moment, then flies to the player and mends them.
const Kit = preload("res://art/kit.gd")
const POOL := 64
const HANG := 0.32
const GRAVITY := 16.0
const PULL := 95.0
const MOST_SPEED := 75.0
const REACH := 1.1
const LONGEST := 2.4
# Pieces picked up close together play a rising run of notes.
const RUN_TIME := 0.5
const RUN_STEPS := 14

class Bit:
	var position := Vector3.ZERO
	var rotation := Vector3.ZERO
	var velocity := Vector3.ZERO
	var age := -1.0
	var spin := Vector3.ZERO

signal collected(worth: int)

var streak := 0
var _bits: Array[Bit] = []
var _since := 0.0
var _rng := RandomNumberGenerator.new()
var _multi_mesh: MultiMesh
var _dirty := false

func _ready() -> void:
	var mesh := PrismMesh.new()
	mesh.size = Vector3(0.34, 0.34, 0.12)
	var paint := Kit.material(Kit.GOLD, 2.6)
	_multi_mesh = MultiMesh.new()
	_multi_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_multi_mesh.mesh = mesh
	_multi_mesh.instance_count = POOL
	_multi_mesh.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = _multi_mesh
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	for i in POOL:
		_bits.append(Bit.new())

func throw(at: Vector3, amount: int) -> void:
	for i in amount:
		var bit := _bits[0]
		for each in _bits:
			if each.age < 0.0:
				bit = each
				break
			if each.age > bit.age:
				bit = each
		if bit.age >= 0.0:
			collected.emit(1)
		bit.age = 0.0
		bit.velocity = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(4, 9), _rng.randf_range(-6, 6))
		bit.spin = Vector3(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9), 0)
		bit.position = at
		bit.rotation = Vector3.ZERO
	_dirty = true

func tick(dt: float, to: Vector3) -> void:
	_since += dt
	if _since > RUN_TIME:
		streak = 0
	for bit in _bits:
		if bit.age < 0.0:
			continue
		bit.age += dt
		bit.rotation += bit.spin * dt
		if bit.age < HANG:
			bit.velocity.y -= GRAVITY * dt
			bit.position += bit.velocity * dt
			continue
		var offset := to - bit.position
		var pace := minf(MOST_SPEED, (bit.age - HANG) * PULL + 6.0)
		bit.velocity = bit.velocity.lerp(offset.normalized() * pace, 1.0 - exp(-14.0 * dt))
		bit.position += bit.velocity * dt
		if offset.length() < REACH + pace * dt or bit.age > LONGEST:
			bit.age = -1.0
			_since = 0.0
			streak = mini(streak + 1, RUN_STEPS)
			collected.emit(1)
	_dirty = true

# Whatever is still in the air counts.
func gather() -> void:
	for bit in _bits:
		if bit.age >= 0.0:
			bit.age = -1.0
			collected.emit(1)
	_dirty = true

func clear() -> void:
	streak = 0
	for bit in _bits:
		bit.age = -1.0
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
	for bit in _bits:
		if bit.age >= 0.0:
			_multi_mesh.set_instance_transform(count, Transform3D(Basis.from_euler(bit.rotation).scaled(Vector3.ONE * 1.25), bit.position))
			count += 1
	_multi_mesh.visible_instance_count = count
