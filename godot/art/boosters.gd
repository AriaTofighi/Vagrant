extends Node3D

var jets: Array[MeshInstance3D] = []

func _ready() -> void:
	var exhaust := make_exhaust()
	for side: int in [-1, 1]:
		var pod := Node3D.new()
		add_child(pod)
		# The jets leave the back of the vest, down and away from the hips.
		pod.position = Vector3(side * .085, .06, .135)
		pod.rotation = Vector3(-.82, side * .28, 0)
		var jet := MeshInstance3D.new()
		jet.mesh = exhaust
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.hide()
		pod.add_child(jet)
		jets.append(jet)

func make_exhaust() -> ImmediateMesh:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	var plume := ImmediateMesh.new()
	# Close the bright throat so it stays visible along the nozzle axis.
	var radius := PackedFloat32Array([0, .044, .055, 0])
	var depth := PackedFloat32Array([0, 0, .12, .57])
	var heat := PackedColorArray([Color.WHITE, Color("e2ffff"), Color("19dfffaf"), Color("176bff00")])
	for band in 3:
		plume.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, paint)
		for i in 13:
			var radial := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12)
			for ring in range(band, band + 2):
				plume.surface_set_color(heat[ring])
				plume.surface_add_vertex(radial * radius[ring] + Vector3.DOWN * depth[ring])
		plume.surface_end()
	return plume

func update_jets(power: float, time: float) -> void:
	for i in jets.size():
		var jet := jets[i]
		jet.visible = power > 0.0
		if jet.visible:
			jet.scale.y = (.25 + .75 * power) * (1.0 + .075 * sin(time * 83.0 + i * 2.4))
