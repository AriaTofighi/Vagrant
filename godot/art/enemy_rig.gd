extends RefCounted

const Finishes = preload("res://art/finishes.gd")
const STRIDER = preload("res://art/strider.glb")
const KESTREL = preload("res://art/kestrel.glb")
const WARDEN = preload("res://art/warden.glb")

var root: Node3D
var skeleton: Skeleton3D
var armor: MeshInstance3D
var core: MeshInstance3D
var edges: Array[MeshInstance3D] = []

func _init(scene: PackedScene, parent: Node3D) -> void:
	root = scene.instantiate() as Node3D
	parent.add_child(root)
	var rigs := root.find_children("*", "Skeleton3D", true, false)
	if not rigs.is_empty():
		skeleton = rigs[0] as Skeleton3D
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		Finishes.apply(part.mesh)
		if part.skin != null:
			armor = part
		elif part.name.begins_with("Edges"):
			edges.append(part)
		elif part.name == "Core" or core == null:
			core = part

func bone(bone_name: String) -> int:
	return skeleton.find_bone(bone_name) if skeleton else -1

func rotate_bone(index: int, rot: Quaternion) -> void:
	if skeleton and index >= 0:
		skeleton.set_bone_pose_rotation(index, rot)

func reset_pose() -> void:
	if skeleton:
		skeleton.reset_bone_poses()
