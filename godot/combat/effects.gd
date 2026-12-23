extends Node3D

const Kit = preload("res://art/kit.gd")
const Sound = preload("res://combat/sound.gd")
const GroundDust = preload("res://art/ground_dust.gd")
const Wreckage = preload("res://combat/wreckage.gd")
var audio := Sound.new()
var dust := GroundDust.new()
var wreckage := Wreckage.new()
var streaks: Array[Tracer] = []
var _bullet := ImmediateMesh.new()
var rng := RandomNumberGenerator.new()

# Keep the contact in world space. Draw the near streak in front of cover.
class Tracer extends MeshInstance3D:
	var origin: Vector3
	var sight: Vector3
	var contact: Vector3
	var camera_at_fire: Vector3
	var depth_fraction: float
	var width: float
	var age: float
	var start: float
	var span: float

	func advance(dt: float, camera_position: Vector3) -> void:
		age += dt
		if age >= .065:
			hide()
			return
		# Preserve the firing offset when strafing. Only the projected
		# length changes with the view. The nose still points at the same hit.
		var from := origin + (camera_position - camera_at_fire)
		sight = camera_position.lerp(contact, depth_fraction)
		var head := lerpf(start, 1.0, smoothstep(0.0, .028, age))
		var tail := lerpf(start - span, 1.0, smoothstep(.006, .065, age))
		transparency = smoothstep(.033, .065, age)
		Kit.span(self, from.lerp(sight, tail), from.lerp(sight, head), width)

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
	# Kit.span maps the nose to local -Z. Fade the copper tail to zero.
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.emission_enabled = true
	paint.emission = Color(1.0, .44, .09)
	paint.emission_energy_multiplier = 1.6
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bullet.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	for i in 6:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, i * TAU / 6) * .5
		var b := a.rotated(Vector3.BACK, TAU / 6)
		for nose: bool in [true, false]:
			_bullet.surface_set_color(Color("fff8d0") if nose else Color(1, .29, .04, .18))
			_bullet.surface_add_vertex(Vector3.FORWARD * (.5 if nose else -.5))
			_bullet.surface_set_color(Color("ffb84f"))
			_bullet.surface_add_vertex(a + Vector3.FORWARD * .25)
			_bullet.surface_add_vertex(b + Vector3.FORWARD * .25)
	_bullet.surface_end()
	for i in range(220):
		var chip := Chip.new()
		chip.part = Kit.box(self, Vector3.ZERO, Vector3.ONE, Kit.WHITE)
		chip.part.hide()
		pool.append(chip)

func trace(origin: Vector3, contact: Vector3, camera_position: Vector3, fraction: float,
		index: int, shotgun: bool) -> void:
	while index >= streaks.size():
		var part := Tracer.new()
		part.mesh = _bullet
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
		streaks.append(part)
	var bullet := streaks[index]
	bullet.origin = origin
	bullet.camera_at_fire = camera_position
	bullet.depth_fraction = fraction
	bullet.contact = contact
	bullet.width = .016 if shotgun else .036
	bullet.start = rng.randf_range(.48, .94) if shotgun else .83
	bullet.span = rng.randf_range(.29, .46) if shotgun else .73
	bullet.age = 0.0
	bullet.advance(0.0, camera_position)

func advance_tracers(dt: float, camera_position: Vector3) -> void:
	for bullet in streaks:
		if bullet.visible:
			bullet.advance(dt, camera_position)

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
	for streak in streaks:
		streak.hide()
	audio.clear()
	for chip in pool:
		chip.life = 0.0
		chip.part.hide()
