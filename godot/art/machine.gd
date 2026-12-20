extends RefCounted

const Finishes = preload("res://art/finishes.gd")
const PURSUER = preload("res://art/pursuer.glb")
const DRONE = preload("res://art/drone.glb")

var plating: MeshInstance3D
var light: MeshInstance3D
var skeleton: Skeleton3D
var left: int
var right: int
var leg_l: int
var leg_r: int

func _init(shell: Node3D, core: Node3D, is_drone: bool) -> void:
	var model: Node3D = (DRONE if is_drone else PURSUER).instantiate()
	shell.add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		Finishes.apply(part.mesh)
		if part.skin:
			plating = part
		else:
			light = part
	if is_drone:
		light.position = Vector3(0, 0, 0.56)
		left = skeleton.find_bone("PodL")
		right = skeleton.find_bone("PodR")
	else:
		light.reparent(core, false)
		left = skeleton.find_bone("GauntletL")
		right = skeleton.find_bone("GauntletR")
		leg_l = skeleton.find_bone("StrutL")
		leg_r = skeleton.find_bone("StrutR")

func bank(time: float) -> void:
	var tilt := sin(time * 1.9) * 0.12
	skeleton.set_bone_pose_rotation(left, Quaternion(Vector3.FORWARD, tilt))
	skeleton.set_bone_pose_rotation(right, Quaternion(Vector3.FORWARD, -tilt))

func stride(time: float, speed: float, braced: bool) -> void:
	var swing := sin(time * 11.0) * clampf(speed / 7.8, 0.0, 1.0)
	var guard := 0.52 if braced else 0.1
	skeleton.set_bone_pose_rotation(left, Quaternion(Vector3.RIGHT, guard + swing * 0.28))
	skeleton.set_bone_pose_rotation(right, Quaternion(Vector3.RIGHT, guard - swing * 0.28))
	var lift := cos(time * 11.0) * clampf(speed / 7.8, 0.0, 1.0)
	step_leg(leg_l, swing, lift)
	step_leg(leg_r, -swing, -lift)

func step_leg(bone: int, travel: float, lift: float) -> void:
	# Retract the leg into the hip on the return stroke. Keep the sole
	# parallel to the deck during ground contact.
	var rest := skeleton.get_bone_rest(bone).origin
	var rise := maxf(0.0, lift)
	skeleton.set_bone_pose_position(bone, rest + Vector3(0, rise * 0.145, travel * 0.29))
	skeleton.set_bone_pose_rotation(bone, Quaternion(Vector3.RIGHT, -rise * 0.12))
