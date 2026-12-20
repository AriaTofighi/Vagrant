extends MeshInstance3D

# One mesh per player. The moving weapon supplies the muzzle transform.
var light := OmniLight3D.new()
var _duration := 0.0
var _age := 0.0
var _size := Vector3.ONE
var _power := 1.0
var _rng := RandomNumberGenerator.new()

# Feather the edges of each gas jet. The broad root burns hotter than the tip.
func jet(flame: ImmediateMesh, start: Vector3, end: Vector3, width: Vector3, heat: Color) -> void:
	var waist := start.lerp(end, .28)
	for side: int in [-1, 1]:
		var edge := waist + width * side
		for tip: Vector3 in [start, end]:
			flame.surface_set_color(heat)
			flame.surface_add_vertex(waist)
			flame.surface_set_color(Color(1.0, .25, .025, 0.0))
			flame.surface_add_vertex(edge)
			flame.surface_add_vertex(tip)

func _ready() -> void:
	var flame := ImmediateMesh.new()
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	paint.emission_enabled = true
	paint.emission = Color(1.0, .25, .035)
	paint.emission_energy_multiplier = .65
	flame.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	var base := Vector3.FORWARD * .028
	for i in 12:
		var angle := TAU * i / 12
		var radial := Vector3.UP.rotated(Vector3.FORWARD, angle)
		var tangent := radial.cross(Vector3.FORWARD)
		var reach := .21 if i % 3 == 0 else .09
		var tip := radial * reach * (1.0 + .2 * sin(i * 7.1))
		tip += Vector3.FORWARD * (.14 + .075 * cos(i * 3.6))
		jet(flame, base, tip, tangent * .045, Color("ffac41"))
		# Fine incandescent fragments at the edge of the blast.
		var spark := tip * (1.1 + .25 * sin(i * 5.7))
		jet(flame, spark, spark * 1.29, tangent * .006, Color("ffe396"))
	for i in 4:
		var width := Vector3.RIGHT.rotated(Vector3.FORWARD, PI * i / 4) * .072
		jet(flame, Vector3.ZERO, Vector3.FORWARD * .44, width, Color("fff6c4"))
	# Soft central bloom, also visible when looking directly along the bore.
	for i in 24:
		flame.surface_set_color(Color("fffad8"))
		flame.surface_add_vertex(base)
		flame.surface_set_color(Color(1.0, .36, .045, 0.0))
		for j in [i, i + 1]:
			flame.surface_add_vertex(base + Vector3.UP.rotated(Vector3.FORWARD, j * TAU / 24) * .083)
	flame.surface_end()
	mesh = flame
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.light_color = Color("ffbd78")
	light.position = Vector3.FORWARD * .09
	light.light_specular = .35
	light.shadow_enabled = false
	add_child(light)
	hide()

func ignite(shotgun: bool, first_person: bool) -> void:
	_age = 0.0
	_duration = .055 if shotgun else .036
	_size = Vector3(1.38, 1.38, 1.1) if shotgun else Vector3(.82, .82, .96)
	_size *= _rng.randf_range(.88, 1.12) * (.57 if first_person else 1.0)
	rotation.z = _rng.randf_range(0.0, TAU)
	_power = (4.8 if shotgun else 2.8) * (.32 if first_person else 1.0)
	light.omni_range = 2.45 if shotgun else 1.8
	show()
	advance(0.0)

func advance(dt: float) -> void:
	if not visible:
		return
	_age += dt
	if _age >= _duration:
		hide()
		return
	var t := _age / _duration
	var fade := 1.0 - smoothstep(.08, .9, t)
	var spread := .82 + .31 * smoothstep(0.0, .23, t)
	scale = _size * Vector3(spread, spread, 1.0 - .64 * t) * (.38 + .62 * fade)
	transparency = 1.0 - fade
	light.light_energy = _power * (1.0 - t) * (1.0 - t)
