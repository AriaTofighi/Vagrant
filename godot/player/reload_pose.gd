extends RefCounted

const Weapon = preload("res://combat/weapon.gd")
const Kit = preload("res://art/kit.gd")
const RECEIVER := Vector3(0, 0, -.34)

var magazine: Node3D
var arm: Node3D
var shell := Node3D.new()
var weight := 0.0
var hand := 0.0
var grip := Vector3.ZERO
var rotation := Vector3.ZERO

func _init(rig: Node3D, gun: Node3D) -> void:
	magazine = gun.get_node("Carbine/Magazine")
	arm = rig.get_node("ReloadArm")
	arm.hide()
	gun.add_child(shell)
	shell.hide()
	# The brass head stays outside the gate until the last push.
	for brass in [false, true]:
		var part := MeshInstance3D.new()
		var tube := CylinderMesh.new()
		tube.top_radius = .013 if brass else .0115
		tube.bottom_radius = tube.top_radius
		tube.height = .016 if brass else .057
		tube.radial_segments = 16
		part.mesh = tube
		part.rotation.x = PI * .5
		part.position.z = .028 if brass else -.008
		part.material_override = Kit.material(Kit.GOLD if brass else Color("b92d20"))
		shell.add_child(part)

func sample(elapsed: float, duration: float, shotgun: bool) -> void:
	arm.hide()
	shell.hide()
	magazine.transform = Transform3D.IDENTITY
	weight = 0.0
	hand = 0.0
	if duration == 0.0:
		return
	weight = smoothstep(0, Weapon.TILT_TIME, minf(elapsed, duration - elapsed))
	if shotgun:
		rotation = Vector3(.08, -.48, 1.24) * weight
		if elapsed < Weapon.TILT_TIME or elapsed >= duration - Weapon.TILT_TIME:
			return
		var t := fposmod(elapsed - Weapon.TILT_TIME, Weapon.SHELL_TIME) / Weapon.SHELL_TIME
		var feed := smoothstep(.04, .51, t)
		var press := smoothstep(.52, .74, t)
		shell.position = Vector3(.055 - .045 * press, -.002, -.337)
		shell.position += Vector3(-.31, .22, .09) * (1 - feed)
		shell.rotation.y = -.32 * (1 - press)
		shell.visible = t < .74
		grip = shell.position + Vector3(.002, .033, .034)
		hand = smoothstep(0, .17, t) - smoothstep(.75, 1.0, t)
		rotation.x += .045 * (press - smoothstep(.75, 1.0, t))
	else:
		var t := elapsed / duration
		rotation = Vector3(.16, .57, -.98) * weight
		var drop := smoothstep(.23, .43, t) - smoothstep(.49, .72, t)
		magazine.position = Vector3(-.06, -.34, .04) * drop
		magazine.rotation.x = -.18 * drop
		grip = magazine.transform * Vector3(-.05, -.14, -.37)
		hand = smoothstep(.05, .22, t) - smoothstep(.77, .95, t)

func place_view(view: Transform3D, gun: Node3D) -> void:
	if weight <= 0.0:
		return
	var basis := gun.global_basis * Basis.from_euler(rotation)
	var at := gun.to_global(RECEIVER).lerp(view * Vector3(.06, -.066, -.335), weight)
	gun.global_transform = Transform3D(basis, at - basis * RECEIVER)
	arm.visible = hand > 0.0
	if arm.visible:
		var wrist := gun.to_global(grip) + view.basis * Vector3(-.029, -.033, .024)
		wrist = (view * Vector3(-.26, -.32, -.22)).lerp(wrist, hand)
		var frame := Basis.from_euler(Vector3(-.7, 0, 2.54)).scaled(Vector3.ONE * .49)
		arm.global_transform = Transform3D(view.basis * frame, wrist)
