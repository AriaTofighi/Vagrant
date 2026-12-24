extends Node3D

const Kit = preload("res://art/kit.gd")
const Sound = preload("res://combat/sound.gd")
const GroundDust = preload("res://art/ground_dust.gd")
const Wreckage = preload("res://combat/wreckage.gd")
var audio := Sound.new()
var dust := GroundDust.new()
var wreckage := Wreckage.new()
var rng := RandomNumberGenerator.new()

class Chip:
	var part: MeshInstance3D
	var velocity := Vector3.ZERO
	var life := 0.0
	var spark := false

var pool: Array[Chip] = []
var cursor := 0

func _ready() -> void:
	add_child(audio)
	add_child(dust)
	add_child(wreckage)
	wreckage.sparked.connect(func(at: Vector3, count: int) -> void: burst(at, Vector3.UP, Kit.GOLD, count, true))
	wreckage.broke.connect(func(grade: Wreckage.Grade, at: Vector3) -> void:
		if grade != Wreckage.Grade.LIGHT:
			audio.spatial("breakup", at, -7, &"Impacts", .86 if grade == Wreckage.Grade.HEAVY else .62)
			audio.spatial("blast", at, -9 if grade == Wreckage.Grade.HEAVY else -1, &"Enemies", 1.1 if grade == Wreckage.Grade.HEAVY else .7))
	for i in range(220):
		var chip := Chip.new()
		chip.part = Kit.box(self, Vector3.ZERO, Vector3.ONE, Kit.WHITE)
		chip.part.hide()
		pool.append(chip)

func burst(at: Vector3, normal: Vector3, color: Color, count: int, sparks := false) -> void:
	for i in range(count):
		var chip := pool[cursor]
		cursor = (cursor + 1) % pool.size()
		var size := rng.randf_range(0.035, 0.095) * (2.4 if count > 15 else 1.0)
		var scatter := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		chip.velocity = (normal + scatter).normalized() * rng.randf_range(3, 11)
		chip.part.material_override = Kit.material(color if i % 3 else Kit.INK, 0.7 if i % 3 else 0.0)
		chip.part.position = at
		chip.part.scale = Vector3(size, size, size * 2.4)
		chip.part.show()
		chip.life = rng.randf_range(0.13, 0.33) + (0.23 if count > 15 else 0.0)
		chip.spark = sparks and i % 2 == 0
		if chip.spark:
			chip.velocity *= 1.7
			chip.part.material_override = Kit.material(Kit.GOLD if i % 4 else Kit.WHITE, 3.0)
			chip.life *= .42
			Kit.span(chip.part, at, at + chip.velocity * .014, .013)

func tick(dt: float) -> void:
	dust.tick(dt)
	wreckage.tick(dt)
	for chip in pool:
		if chip.life > 0:
			chip.life -= dt
			chip.velocity.y -= 19.0 * dt
			chip.part.position += chip.velocity * dt
			if not chip.spark:
				chip.part.rotate_x(dt * 9)
			chip.part.visible = chip.life > 0.0

func clear() -> void:
	dust.clear()
	wreckage.clear()
	audio.clear()
	for chip in pool:
		chip.life = 0.0
		chip.part.hide()
