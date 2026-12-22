extends "res://combat/target.gd"

# A firing range plate. It refills instead of falling, and can slide sideways.
const Armor = preload("res://art/target_armor.gd")
const HEIGHT := 1.62

var yaw := 0.0
var traverse_rate := 0.0
var plating: MeshInstance3D
var light: MeshInstance3D

func build(at: Vector3) -> void:
	_assemble(at)
	maximum = 100
	Kit.hull(self, Vector3(0, HEIGHT, 0), Vector3(1.64, 1.8, 0.26))
	plating = Armor.new().plate(shell)
	core.position = Vector3(0, HEIGHT, 0.21)
	Kit.hull(core, Vector3.ZERO, Vector3(0.6, 0.6, 0.12))
	light = Kit.box(core, Vector3.ZERO, Vector3(0.53, 0.53, 0.12), Kit.GOLD, 1.0)
	reset()

func reset() -> void:
	position = home
	rotation.y = yaw
	collision_layer = 2
	core.collision_layer = 4
	hp = maximum
	elapsed = 0.0
	_flash = 0.0
	plating.material_overlay = null
	light.material_overlay = null

func damage(amount: int) -> bool:
	hp -= amount
	if hp <= 0:
		hp = maximum
	return false

func present_hit(weak: bool, _lethal: bool, fx: Effects) -> void:
	fx.audio.spatial("plate", position, -17, &"Impacts")
	_flash = 0.065
	if weak:
		light.material_overlay = Kit.material(Kit.WHITE, 2.0)
	else:
		plating.material_overlay = _flash_paint

func tick(dt: float, _players: Array[Walker], _fx: Effects, _peaceful: bool) -> void:
	elapsed += dt
	if _flash > 0:
		_flash -= dt
		if _flash <= 0:
			plating.material_overlay = null
			light.material_overlay = null
	if traverse_rate > 0.0:
		position.z = home.z + 2.1 * sin(elapsed * traverse_rate)

# Plates have no movement collision. Fade the mesh as it passes between
# the player and the chase camera, leaving the scoring shapes untouched.
func fade(camera: Camera3D, chest: Vector3) -> void:
	var center := global_position + Vector3.UP * HEIGHT
	var to_camera := camera.global_position - chest
	var axis := to_camera.normalized()
	var offset := center - chest
	var depth := offset.dot(axis)
	var amount := 0.0
	if depth > -.35 and depth < to_camera.length() + 1.2:
		var across := offset.slide(axis).length()
		amount = smoothstep(-.35, .65, depth) * (1.0 - smoothstep(1.45, 2.25, across))
	plating.transparency = amount
	light.transparency = amount
