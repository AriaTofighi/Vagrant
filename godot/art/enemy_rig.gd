extends RefCounted

const Finishes = preload("res://art/finishes.gd")
const STRIDER = preload("res://art/strider.glb")
const KESTREL = preload("res://art/kestrel.glb")
const WARDEN = preload("res://art/warden.glb")
const SKITTERER = preload("res://art/skitterer.glb")
const WEAVER = preload("res://art/weaver.glb")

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

# Swap the modelled edge for several copies that move on their own and share
# one glow.
func copy_edges(amount: int, parent: Node3D, glow: StandardMaterial3D) -> Array[MeshInstance3D]:
	var copies: Array[MeshInstance3D] = []
	for i in amount:
		var copy := MeshInstance3D.new()
		copy.mesh = edges[0].mesh
		copy.material_override = glow
		parent.add_child(copy)
		copies.append(copy)
	for edge in edges:
		edge.get_parent().remove_child(edge)
		edge.queue_free()
	edges.clear()
	return copies

func bone(bone_name: String) -> int:
	return skeleton.find_bone(bone_name) if skeleton else -1

func rotate_bone(index: int, rot: Quaternion) -> void:
	if skeleton and index >= 0:
		skeleton.set_bone_pose_rotation(index, rot)

func reset_pose() -> void:
	if skeleton:
		skeleton.reset_bone_poses()
