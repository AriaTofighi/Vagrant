extends Node3D

const Kit = preload("res://art/kit.gd")
const RopeShader = preload("res://art/grapple_rope.gdshader")
const SOCKET := 0.34

var rope := MeshInstance3D.new()
var weave := ShaderMaterial.new()
var head := Node3D.new()
var hinges: Array[Node3D] = []

func _ready() -> void:
	hide()
	add_child(rope)
	add_child(head)
	var cord := CylinderMesh.new()
	cord.radial_segments = 10
	cord.rings = 31
	cord.height = 1.0
	cord.top_radius = .019
	cord.bottom_radius = .019
	cord.cap_top = false
	cord.cap_bottom = false
	weave.shader = RopeShader
	cord.material = weave
	rope.mesh = cord
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# The central spike and the three teeth bite past the anchor's 6 cm clearance.
	sleeve(-.09, .09, 0.0, .049, Kit.PEARL)
	sleeve(.09, .22, .049, .071, Kit.INK)
	sleeve(.13, .18, .065, .065, Kit.COPPER)
	sleeve(.20, .25, .083, .083, Kit.STEEL)
	sleeve(.25, .275, .078, .078, Kit.CYAN, 1.5)
	sleeve(.275, .31, .078, .039, Kit.INK)
	sleeve(.31, SOCKET, .039, .032, Kit.COPPER)
	make_talons()

func sleeve(front: float, rear: float, nose: float, tail: float, tint: Color, glow := 0.0) -> void:
	var shell := CylinderMesh.new()
	shell.radial_segments = 12
	shell.rings = 0
	shell.height = rear - front
	shell.top_radius = nose
	shell.bottom_radius = tail
	shell.material = Kit.material(tint, glow)
	var part := MeshInstance3D.new()
	part.mesh = shell
	head.add_child(part)
	part.rotation.x = -PI / 2
	part.position.z = (front + rear) * .5

func make_talons() -> void:
	# Diamond sections sweep out from the hub and curl back into a chisel tip.
	# Each row gives the inner and outer ridges (radius, depth), then half-width.
	var profile := [
		[.042, .17, .046, .246, .035],
		[.118, .135, .151, .201, .032],
		[.151, .078, .205, .098, .026],
		[.146, .021, .194, .005, .021],
		[.103, -.066, .108, -.071, .004],
	]
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.metallic = .62
	steel.roughness = .32
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(steel)
	var previous := PackedVector3Array()
	for j in profile.size():
		var row: Array = profile[j]
		var inner := Vector3(row[0], 0, row[1])
		var outer := Vector3(row[2], 0, row[3])
		var center := inner.lerp(outer, .5)
		var edge := Vector3.UP * float(row[4])
		var ring := PackedVector3Array([inner, center + edge, outer, center - edge])
		if j > 0:
			for k in 4:
				var next := (k + 1) % 4
				var color := Kit.PEARL if j == 4 or k in [1, 2] else Kit.STEEL
				tool.set_color(color.srgb_to_linear())
				tool.add_vertex(previous[k])
				tool.add_vertex(ring[k])
				tool.add_vertex(previous[next])
				tool.add_vertex(previous[next])
				tool.add_vertex(ring[k])
				tool.add_vertex(ring[next])
		previous = ring
	# Close the cutting edge. The opposite end sits inside the hub.
	for index in [0, 2, 1, 0, 3, 2]:
		tool.add_vertex(previous[index])
	tool.generate_normals()
	var talon := tool.commit()
	var pivot := Vector3(.044, 0, .208)
	for i in 3:
		var mount := Node3D.new()
		head.add_child(mount)
		mount.rotation.z = TAU * i / 3
		var hinge := Node3D.new()
		mount.add_child(hinge)
		hinge.position = pivot
		hinges.append(hinge)
		var claw := MeshInstance3D.new()
		hinge.add_child(claw)
		claw.mesh = talon
		claw.position = -pivot

func place(wrist: Vector3, tip: Vector3, normal: Vector3, flight: Vector3,
		sag: float, vibration: float, pump: float) -> void:
	show()
	# A wall fixes the head. A free socket swivels with the load.
	var axis := -normal if not normal.is_zero_approx() else flight.normalized()
	# Fold around the hub for flight. Deploy over the final metres so the
	# teeth are fully open on the same tick as the physical impact.
	var fold := 0.19 * smoothstep(0.0, 13.0, flight.length())
	for hinge in hinges:
		hinge.rotation.y = fold
	if axis.is_zero_approx():
		axis = wrist.direction_to(tip)
	if axis.is_zero_approx():
		axis = Vector3.FORWARD
	# Carry the head's roll through overhead swings, where world up is singular.
	var up := head.global_basis.y
	if absf(axis.dot(up)) > .99:
		up = head.global_basis.x
	head.global_transform = Transform3D(Basis.looking_at(axis, up), tip)
	var end := head.to_global(Vector3.BACK * SOCKET)
	var span := wrist.distance_to(end)
	rope.visible = span > .001
	if not rope.visible:
		return
	var along := (end - wrist) / span
	var side := along.cross(Vector3.UP if absf(along.y) < .99 else Vector3.RIGHT).normalized()
	var frame := Basis(side, along, side.cross(along))
	rope.global_transform = Transform3D(frame, wrist)
	var bow := frame.inverse() * Vector3.DOWN.slide(along) * sag
	var ripple := .11 * vibration * sin(vibration * TAU * 3.0)
	weave.set_shader_parameter(&"span", span)
	weave.set_shader_parameter(&"bow", bow)
	weave.set_shader_parameter(&"ripple", ripple)
	weave.set_shader_parameter(&"tension_wave", vibration)
	weave.set_shader_parameter(&"pump", pump)
	rope.custom_aabb = AABB(Vector3.ZERO, Vector3.UP * span).grow(.02 + sag + absf(ripple))
