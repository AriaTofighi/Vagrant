extends Node3D

# Gold scrap thrown out by every machine the player destroys. It hangs for a
# moment, then flies to the player and mends them. At full health it feeds
# Momentum instead, so a small machine is always worth a shot.
const Kit = preload("res://art/kit.gd")
const POOL := 64
const HANG := 0.32
const GRAVITY := 16.0
const PULL := 95.0
const MOST_SPEED := 75.0
const REACH := 1.1
const LONGEST := 2.4
const MOMENTUM := 0.006
# Pieces picked up close together play a rising run of notes.
const RUN_TIME := 0.5
const RUN_STEPS := 14

class Bit:
	var part: MeshInstance3D
	var velocity := Vector3.ZERO
	var age := -1.0
	var worth := 0
	var spin := Vector3.ZERO

signal collected(worth: int)

var streak := 0
var _bits: Array[Bit] = []
var _since := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	var mesh := PrismMesh.new()
	mesh.size = Vector3(0.34, 0.34, 0.12)
	var paint := Kit.material(Kit.GOLD, 2.6)
	for i in POOL:
		var bit := Bit.new()
		bit.part = MeshInstance3D.new()
		bit.part.mesh = mesh
		bit.part.material_override = paint
		bit.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bit.part.hide()
		add_child(bit.part)
		_bits.append(bit)

func throw(at: Vector3, amount: int, total: int) -> void:
	for i in amount:
		var bit := _bits[0]
		for each in _bits:
			if each.age < 0.0:
				bit = each
				break
			if each.age > bit.age:
				bit = each
		if bit.age >= 0.0:
			collected.emit(bit.worth)
		bit.worth = total / amount + int(i < total % amount)
		bit.age = 0.0
		bit.velocity = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(4, 9), _rng.randf_range(-6, 6))
		bit.spin = Vector3(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9), 0)
		bit.part.position = at
		bit.part.scale = Vector3.ONE * (1.0 + 0.25 * bit.worth)
		bit.part.show()

func tick(dt: float, to: Vector3) -> void:
	_since += dt
	if _since > RUN_TIME:
		streak = 0
	for bit in _bits:
		if bit.age < 0.0:
			continue
		bit.age += dt
		bit.part.rotation += bit.spin * dt
		if bit.age < HANG:
			bit.velocity.y -= GRAVITY * dt
			bit.part.position += bit.velocity * dt
			continue
		var offset := to - bit.part.position
		var pace := minf(MOST_SPEED, (bit.age - HANG) * PULL + 6.0)
		bit.velocity = bit.velocity.lerp(offset.normalized() * pace, 1.0 - exp(-14.0 * dt))
		bit.part.position += bit.velocity * dt
		if offset.length() < REACH + pace * dt or bit.age > LONGEST:
			bit.age = -1.0
			bit.part.hide()
			_since = 0.0
			streak = mini(streak + 1, RUN_STEPS)
			collected.emit(bit.worth)

# Whatever is still in the air counts.
func gather() -> void:
	for bit in _bits:
		if bit.age >= 0.0:
			bit.age = -1.0
			bit.part.hide()
			collected.emit(bit.worth)

func clear() -> void:
	streak = 0
	for bit in _bits:
		bit.age = -1.0
		bit.part.hide()
