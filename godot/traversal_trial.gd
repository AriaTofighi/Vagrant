extends RefCounted

const Route = preload("res://trial_route.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Command = preload("res://player/command.gd")
const Kit = preload("res://art/kit.gd")
const SAVE := "user://traversal-v1.dat"
const HZ := 30
const MAX_FRAMES := 5 * 60 * HZ
var route := Route.new()
var started := false
var finished := false
var record := false
var save_failed := false
var time := 0.0
var splits := PackedFloat64Array()
var differences := PackedFloat64Array()
var best := PackedFloat64Array()
var delta := 0.0
var has_delta := false
var show_ghost := true
var _ghost := Node3D.new()
var _bones: Skeleton3D
var _stride := 0
var _samples := PackedFloat32Array()
var _replay := PackedFloat32Array()
var _before := Vector3.ZERO

func build(parent: Node3D) -> void:
	parent.add_child(route)
	parent.add_child(_ghost)
	var suit := Wanderer.Suit.instantiate()
	_ghost.add_child(suit)
	_bones = suit.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	suit.get_node("Carbine").hide()
	suit.get_node("Shotgun").hide()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(Kit.CYAN, .34)
	for part: MeshInstance3D in suit.find_children("*", "MeshInstance3D", true, false):
		part.material_override = mat
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stride = 4 + _bones.get_bone_count() * 7
	_load_best()

func close() -> void:
	route.queue_free()
	_ghost.queue_free()

func reset() -> void:
	started = false
	finished = false
	record = false
	time = 0.0
	splits = PackedFloat64Array()
	differences = PackedFloat64Array()
	_samples = PackedFloat32Array()
	has_delta = false
	_ghost.hide()
	route.highlight(0)

func begin_step(cmd: Command, model: Wanderer) -> void:
	_before = model.global_position
	if not started and (not cmd.move.is_zero_approx() or cmd.jump or cmd.dash_pressed or cmd.slide_pressed or cmd.hook or cmd.hover_pressed):
		started = true
		_sample(model)

func advance(model: Wanderer, dt: float) -> bool:
	if not started or finished:
		return false
	var index := splits.size()
	var fraction := route.crossing(index, _before, model.global_position)
	time += dt
	if _samples.size() < MAX_FRAMES * _stride and time * HZ + .00001 >= float(_samples.size()) / _stride:
		_sample(model)
	_play()
	if fraction < 0.0:
		return false
	var split := time - (1.0 - fraction) * dt
	splits.append(split)
	has_delta = not best.is_empty()
	if has_delta:
		delta = split - best[index]
		differences.append(delta)
	route.highlight(index + 1)
	if splits.size() == Route.GATES.size():
		finished = true
		time = split
		_ghost.hide()
		record = best.is_empty() or time < best[-1]
		if record:
			best = splits.duplicate()
			# Long runs still earn a PB without retaining an incomplete ghost.
			_replay = _samples if time * HZ < MAX_FRAMES else PackedFloat32Array()
			_save_best()
	return true

# World position and yaw followed by parent-local bone translation and rotation.
# Playback has no collision objects, input stream or movement simulation.
func _sample(model: Wanderer) -> void:
	var offset := _samples.size()
	_samples.resize(offset + _stride)
	var pos := model.global_position
	_samples[offset] = pos.x
	_samples[offset + 1] = pos.y
	_samples[offset + 2] = pos.z
	_samples[offset + 3] = model.rotation.y
	offset += 4
	for i in _bones.get_bone_count():
		var p := model.skeleton.get_bone_pose_position(i)
		var q := model.skeleton.get_bone_pose_rotation(i)
		_samples[offset] = p.x
		_samples[offset + 1] = p.y
		_samples[offset + 2] = p.z
		_samples[offset + 3] = q.x
		_samples[offset + 4] = q.y
		_samples[offset + 5] = q.z
		_samples[offset + 6] = q.w
		offset += 7

func _point(i: int) -> Vector3:
	return Vector3(_replay[i], _replay[i + 1], _replay[i + 2])

func _rotation(i: int) -> Quaternion:
	return Quaternion(_replay[i + 3], _replay[i + 4], _replay[i + 5], _replay[i + 6]).normalized()

func _play() -> void:
	if not show_ghost or _replay.is_empty() or time >= best[-1]:
		_ghost.hide()
		return
	var frame := time * HZ
	var t := frame - floorf(frame)
	var a := mini(floori(frame) * _stride, _replay.size() - _stride)
	var b := mini(a + _stride, _replay.size() - _stride)
	_ghost.global_position = _point(a).lerp(_point(b), t)
	_ghost.rotation.y = lerp_angle(_replay[a + 3], _replay[b + 3], t)
	# Avoid layering two identical suits at the start and on shared lines.
	var separated := _ghost.global_position.distance_squared_to(_before) > .64
	if separated and not _ghost.visible:
		_ghost.reset_physics_interpolation()
	_ghost.visible = separated
	a += 4
	b += 4
	for i in _bones.get_bone_count():
		_bones.set_bone_pose_position(i, _point(a).lerp(_point(b), t))
		_bones.set_bone_pose_rotation(i, _rotation(a).slerp(_rotation(b), t))
		a += 7
		b += 7

func _save_best() -> void:
	var file := FileAccess.open_compressed(SAVE + ".tmp", FileAccess.WRITE)
	save_failed = true
	if file == null:
		return
	file.store_var([best, _stride, _replay])
	var ok := file.get_error() == OK
	file.close()
	if ok:
		save_failed = DirAccess.rename_absolute(SAVE + ".tmp", SAVE) != OK

func _load_best() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var file := FileAccess.open_compressed(SAVE, FileAccess.READ)
	if file == null:
		return
	var data = file.get_var(false)
	if not data is Array or data.size() != 3 or not data[0] is PackedFloat64Array:
		return
	if data[0].size() != Route.GATES.size():
		return
	var previous := 0.0
	for split: float in data[0]:
		if not is_finite(split) or split <= previous:
			return
		previous = split
	best = data[0]
	if data[1] == _stride and data[2] is PackedFloat32Array and data[2].size() % _stride == 0:
		_replay = data[2]
