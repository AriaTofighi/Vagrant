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
	var transform := Transform3D.IDENTITY
	var color := Kit.WHITE
	var velocity := Vector3.ZERO
	var life := 0.0
	var spark := false

const POOL_SIZE := 220

var pool: Array[Chip] = []
var cursor := 0
var _chip_mesh: MultiMesh
var _spark_mesh: MultiMesh
var _dirty := false
var _active_chips := 0

func _ready() -> void:
	add_child(audio)
	add_child(dust)
	add_child(wreckage)
	wreckage.sparked.connect(func(at: Vector3, count: int) -> void: burst(at, Vector3.UP, Kit.GOLD, count, true))
	wreckage.broke.connect(func(grade: Wreckage.Grade, at: Vector3) -> void:
		if grade != Wreckage.Grade.LIGHT:
			audio.spatial("breakup", at, -7, &"Impacts", .86 if grade == Wreckage.Grade.HEAVY else .62)
			audio.spatial("blast", at, -9 if grade == Wreckage.Grade.HEAVY else -1, &"Enemies", 1.1 if grade == Wreckage.Grade.HEAVY else .7))
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var chip_mat := StandardMaterial3D.new()
	chip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chip_mat.vertex_color_use_as_albedo = true
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.vertex_color_use_as_albedo = true
	_chip_mesh = _make_multimesh(box, chip_mat)
	_spark_mesh = _make_multimesh(box, spark_mat)
	for i in range(POOL_SIZE):
		pool.append(Chip.new())

func _make_multimesh(mesh: Mesh, material: Material) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = POOL_SIZE
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	return mm

func burst(at: Vector3, normal: Vector3, color: Color, count: int, sparks := false) -> void:
	for i in range(count):
		var chip := pool[cursor]
		cursor = (cursor + 1) % pool.size()
		if chip.life <= 0.0:
			_active_chips += 1
		var size := rng.randf_range(0.035, 0.095) * (2.4 if count > 15 else 1.0)
		var scatter := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		chip.velocity = (normal + scatter).normalized() * rng.randf_range(3, 11)
		var tinted := color.srgb_to_linear()
		chip.color = Color(tinted.r * 1.15, tinted.g * 1.15, tinted.b * 1.15, 1.0) if i % 3 else Kit.INK.srgb_to_linear()
		chip.transform = Transform3D(Basis.from_scale(Vector3(size, size, size * 2.4)), at)
		chip.life = rng.randf_range(0.13, 0.33) + (0.23 if count > 15 else 0.0)
		chip.spark = sparks and i % 2 == 0
		if chip.spark:
			chip.velocity *= 1.7
			var spark_color := (Kit.GOLD if i % 4 else Kit.WHITE).srgb_to_linear()
			chip.color = Color(spark_color.r * 3.0, spark_color.g * 3.0, spark_color.b * 3.0, 1.0)
			chip.life *= .42
			var span_to := at + chip.velocity * .014
			var length := at.distance_to(span_to)
			if length > 0.001:
				var axis := (span_to - at) / length
				var up := Vector3.RIGHT if absf(axis.y) > 0.99 else Vector3.UP
				var frame := Basis.looking_at(axis, up).scaled_local(Vector3(.013, .013, length))
				chip.transform = Transform3D(frame, (at + span_to) * 0.5)
	if count > 0:
		_dirty = true

func tick(dt: float) -> void:
	dust.tick(dt)
	wreckage.tick(dt)
	if _active_chips <= 0:
		return
	var alive := 0
	for chip in pool:
		if chip.life > 0:
			chip.life -= dt
			if chip.life > 0:
				chip.velocity.y -= 19.0 * dt
				chip.transform.origin += chip.velocity * dt
				if not chip.spark:
					chip.transform.basis = chip.transform.basis.rotated(Vector3.RIGHT, dt * 9)
				alive += 1
	_active_chips = alive
	_dirty = true

func clear() -> void:
	dust.clear()
	wreckage.clear()
	audio.clear()
	for chip in pool:
		chip.life = 0.0
	_active_chips = 0
	_dirty = false
	_sync_visuals()

func _process(_dt: float) -> void:
	if _dirty:
		_dirty = false
		_sync_visuals()

func _sync_visuals() -> void:
	if _chip_mesh == null or _spark_mesh == null:
		return
	var chip_count := 0
	var spark_count := 0
	for chip in pool:
		if chip.life <= 0.0:
			continue
		if chip.spark:
			_spark_mesh.set_instance_transform(spark_count, chip.transform)
			_spark_mesh.set_instance_color(spark_count, chip.color)
			spark_count += 1
		else:
			_chip_mesh.set_instance_transform(chip_count, chip.transform)
			_chip_mesh.set_instance_color(chip_count, chip.color)
			chip_count += 1
	_chip_mesh.visible_instance_count = chip_count
	_spark_mesh.visible_instance_count = spark_count
