extends MeshInstance3D

# One mesh per player. The moving weapon supplies the muzzle transform.
const Weapon = preload("res://combat/weapon.gd")

# Colors from the hot core out to the faded edge.
class Gas:
	var core: Color
	var jet: Color
	var edge: Color
	var glow: Color
	var light: Color

	func _init(a: Color, b: Color, c: Color, d: Color, e: Color) -> void:
		core = a
		jet = b
		edge = c
		glow = d
		light = e

class Flare:
	var gas: int
	var duration: float
	var size: Vector3
	var power: float
	var reach: float

	func _init(kind: int, time: float, scale: Vector3, energy: float, distance: float) -> void:
		gas = kind
		duration = time
		size = scale
		power = energy
		reach = distance

# By Weapon.Kind.
var _flares: Array[Flare] = [
	Flare.new(0, .036, Vector3(.82, .82, .96), 2.8, 1.8),
	Flare.new(0, .055, Vector3(1.38, 1.38, 1.1), 4.8, 2.45),
	Flare.new(1, .034, Vector3(.56, .56, .84), 2.0, 1.7),
	Flare.new(2, .085, Vector3(1.62, 1.62, .92), 5.4, 3.1),
]
var _gases: Array[Gas] = [
	Gas.new(Color("fff6c4"), Color("ffac41"), Color(1.0, .25, .025, 0.0), Color(1.0, .25, .035), Color("ffbd78")),
	Gas.new(Color("f0ffff"), Color("35eaff"), Color(.02, .45, 1.0, 0.0), Color(.05, .75, 1.0), Color("8df3ff")),
	Gas.new(Color("f6efff"), Color("a071ff"), Color(.30, .08, 1.0, 0.0), Color(.45, .20, 1.0), Color("b18cff")),
]
var _flames: Array[ImmediateMesh] = []
var light := OmniLight3D.new()
var _duration := 0.0
var _age := 0.0
var _size := Vector3.ONE
var _power := 1.0
var _rng := RandomNumberGenerator.new()

# Feather the edges of each gas jet. The broad root burns hotter than the tip.
func jet(flame: ImmediateMesh, start: Vector3, end: Vector3, width: Vector3, heat: Color, cool: Color) -> void:
	var waist := start.lerp(end, .28)
	for side: int in [-1, 1]:
		var edge := waist + width * side
		for tip: Vector3 in [start, end]:
			flame.surface_set_color(heat)
			flame.surface_add_vertex(waist)
			flame.surface_set_color(cool)
			flame.surface_add_vertex(edge)
			flame.surface_add_vertex(tip)

func _ready() -> void:
	for gas in _gases:
		_flames.append(_flame(gas))
	mesh = _flames[0]
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.position = Vector3.FORWARD * .09
	light.light_specular = .35
	light.shadow_enabled = false
	add_child(light)
	hide()

func _flame(gas: Gas) -> ImmediateMesh:
	var flame := ImmediateMesh.new()
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	paint.emission_enabled = true
	paint.emission = gas.glow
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
		jet(flame, base, tip, tangent * .045, gas.jet, gas.edge)
		# Fine incandescent fragments at the edge of the blast.
		var spark := tip * (1.1 + .25 * sin(i * 5.7))
		jet(flame, spark, spark * 1.29, tangent * .006, gas.jet.lerp(gas.core, .6), gas.edge)
	for i in 4:
		var width := Vector3.RIGHT.rotated(Vector3.FORWARD, PI * i / 4) * .072
		jet(flame, Vector3.ZERO, Vector3.FORWARD * .44, width, gas.core, gas.edge)
	# Soft central bloom, also visible when looking directly along the bore.
	for i in 24:
		flame.surface_set_color(gas.core)
		flame.surface_add_vertex(base)
		flame.surface_set_color(gas.edge)
		for j in [i, i + 1]:
			flame.surface_add_vertex(base + Vector3.UP.rotated(Vector3.FORWARD, j * TAU / 24) * .083)
	flame.surface_end()
	return flame

func ignite(kind: Weapon.Kind) -> void:
	var flare := _flares[kind]
	mesh = _flames[flare.gas]
	light.light_color = _gases[flare.gas].light
	_age = 0.0
	_duration = flare.duration
	_size = flare.size
	_size *= _rng.randf_range(.88, 1.12)
	rotation.z = _rng.randf_range(0.0, TAU)
	_power = flare.power
	light.omni_range = flare.reach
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
