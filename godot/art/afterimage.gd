extends Node3D

# A still copy of the player in the pose they held, for the copies a dash
# leaves behind. It is one see-through colour, so it never reads as an enemy or
# hides one. The body is built once and only posed again.
const Suit = preload("res://art/afterimage.glb")
const Kit = preload("res://art/kit.gd")
const TINT := Color(0.32, 0.95, 1.0, 0.30)
const FADE := 0.35

var skeleton: Skeleton3D
var _paint := StandardMaterial3D.new()
var _life := 1.0

func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var rig := Suit.instantiate()
	for gun: String in ["Carbine", "Shotgun"]:
		var part := rig.get_node_or_null(gun)
		if part:
			rig.remove_child(part)
			part.free()
	add_child(rig)
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_paint.albedo_color = TINT
	for part: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		part.material_override = _paint
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skeleton = rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	hide()

func appear(model: Node3D, seconds: float) -> void:
	global_transform = model.global_transform
	var from: Skeleton3D = model.skeleton
	for bone in mini(skeleton.get_bone_count(), from.get_bone_count()):
		skeleton.set_bone_pose(bone, from.get_bone_pose(bone))
	show()
	fade(seconds)

func fade(left: float) -> void:
	_life = left
	_paint.albedo_color.a = TINT.a * smoothstep(0.0, FADE, left)

func look_at_prey(at: Vector3) -> void:
	var flat := (at - global_position).slide(Vector3.UP)
	if flat.length_squared() > 0.01:
		global_basis = Basis.looking_at(flat.normalized())

func vanish() -> void:
	_life = 0.0
	hide()

# For copies that a friend left. Theirs has nobody else to count it down.
func run_down(dt: float) -> void:
	if visible:
		fade(_life - dt)
		if _life <= 0.0:
			vanish()
