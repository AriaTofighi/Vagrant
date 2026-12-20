extends "res://art/architecture.gd"

const VERMILION := Color("ed542d")
const STEEL := Color("69748e")

func panel(at: Vector3, size: Vector3, paint: Color, cut: float, roll := 0., taper := 0.) -> void:
	var start := _points.size()
	_block(at, size, paint, cut, taper)
	if roll != 0.:
		var frame := Basis(Vector3.BACK, roll)
		for i in range(start, _points.size()):
			_points[i] = at + frame * (_points[i] - at)
			_normals[i] = frame * _normals[i]

func assemble(parent: Node3D) -> MeshInstance3D:
	_bake("armor")
	var plating := MeshInstance3D.new()
	plating.mesh = _meshes["armor"]
	parent.add_child(plating)
	return plating

func plate(parent: Node3D) -> MeshInstance3D:
	panel(Vector3(0,.09,0), Vector3(.68,.18,.59),SHALE,.063)
	panel(Vector3(0,.58,0), Vector3(.174,1.16,.174),SHALE,.042)
	panel(Vector3(0,1.62,0), Vector3(1.64,1.8,.26),STEEL,.105)
	panel(Vector3(0,1.62,.076),Vector3(1.451,1.61,.152),INK,.062)
	panel(Vector3(0,1.62,.16),Vector3(.961,.961,.064),VERMILION,.026,PI/4)
	panel(Vector3(0,1.62,.19),Vector3(.712,.712,.04),INK,.016,PI/4)
	for side in [-1,1]:
		panel(Vector3(.741*side,1.62,.134),Vector3(.04,.47,.04),AMBER,.012)
		panel(Vector3(0,1.62+.749*side,.156),Vector3(.47,.04,.04),AMBER,.012)
	return assemble(parent)
