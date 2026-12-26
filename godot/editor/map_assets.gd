extends Node

# What can be put on a map besides the kinds in spaces/pieces.gd: models in
# maps/assets, and parts, which are groups of pieces saved to use again, in
# maps/parts. Also takes the pictures for the editor's list.
const Pieces = preload("res://spaces/pieces.gd")
const MapFile = preload("res://spaces/map_file.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const MapView = preload("res://editor/map_view.gd")
const Realm = preload("res://spaces/realm.gd")

const MODELS := "res://maps/assets"
const PARTS := "res://maps/parts"
const PICTURE := Vector2i(192, 128)

signal pictured(key: String, picture: Texture2D)

var pictures: Dictionary[String, Texture2D] = {}
var _queue: Array[String] = []
var _busy := false
var _times: Dictionary[String, int] = {}
var _studio: SubViewport
var _lens: Camera3D
# Builds pieces the same way a map does, without being one.
var _bench: Realm

# --- Files ---------------------------------------------------------------

static func models() -> Array[String]:
	return _list(MODELS, "glb")

static func parts() -> Array[String]:
	return _list(PARTS, "json")

static func _list(folder: String, ending: String) -> Array[String]:
	var out: Array[String] = []
	if DirAccess.dir_exists_absolute(folder):
		for file in DirAccess.get_files_at(folder):
			# An exported game lists a model by its import note.
			var plain := file.trim_suffix(".import").trim_suffix(".remap")
			if plain.get_extension() == ending and folder.path_join(plain) not in out:
				out.append(folder.path_join(plain))
	out.sort()
	return out

# Copy a model into the project. Returns what is wrong with it, or nothing.
func take(path: String) -> String:
	if path.get_extension().to_lower() != "glb":
		return "Only .glb models can be dropped here. Blender writes them from Export, glTF 2.0"
	var reader := GLTFDocument.new()
	if reader.append_from_file(path, GLTFState.new()) != OK:
		return "Could not read %s" % path.get_file()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MODELS))
	var to := MODELS.path_join(path.get_file().get_basename() + ".glb")
	var error := DirAccess.copy_absolute(path, ProjectSettings.globalize_path(to))
	if error != OK:
		return "Could not copy %s: %s" % [path.get_file(), error_string(error)]
	Pieces.forget_model(to)
	pictures.erase(to)
	return ""

# Models whose files changed since this was last asked.
func changed_models() -> Array[String]:
	var out: Array[String] = []
	for path in models():
		var time := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
		if _times.has(path) and _times[path] != time:
			out.append(path)
			pictures.erase(path)
		_times[path] = time
	return out

# Returns what went wrong, or nothing.
static func save_part(name_of: String, pieces: Array[Dictionary]) -> String:
	var plain := name_of.strip_edges().validate_filename()
	if plain == "" or pieces.is_empty():
		return "A part needs a name and some pieces"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PARTS))
	var about := MapMath.middle(pieces)
	var lines: Array[String] = []
	for piece in pieces:
		lines.append("\t" + MapFile.line(MapMath.moved(piece, -about)))
	var out := FileAccess.open(PARTS.path_join(plain + ".json"), FileAccess.WRITE)
	if not out:
		return "Could not write %s" % plain
	out.store_string("{\"pieces\": [\n%s\n]}\n" % ",\n".join(lines))
	return ""

static func read_part(path: String) -> Array[Dictionary]:
	return MapWork.read_text(FileAccess.get_file_as_string(path))

# --- Pictures ------------------------------------------------------------

func start() -> void:
	changed_models()
	if DisplayServer.get_name() == "headless":
		return
	_studio = SubViewport.new()
	_studio.size = PICTURE
	_studio.own_world_3d = true
	_studio.transparent_bg = true
	_studio.msaa_3d = Viewport.MSAA_4X
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_studio)
	_lens = Camera3D.new()
	_lens.fov = 30.0
	_studio.add_child(_lens)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, 24, 0)
	light.light_energy = 1.3
	_studio.add_child(light)
	var around := WorldEnvironment.new()
	around.environment = Environment.new()
	around.environment.background_mode = Environment.BG_COLOR
	around.environment.background_color = Color(0, 0, 0, 0)
	around.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	around.environment.ambient_light_color = Color("c4d2e0")
	around.environment.ambient_light_energy = 0.8
	_studio.add_child(around)
	_bench = Realm.new()

# Ask for the picture of a kind, a model or a part. It comes by signal.
func want(key: String) -> void:
	if not _studio or pictures.has(key) or key in _queue:
		return
	_queue.append(key)
	if not _busy:
		_take_pictures()

func _take_pictures() -> void:
	_busy = true
	while not _queue.is_empty():
		var key: String = _queue.pop_front()
		var pieces: Array[Dictionary] = []
		if Pieces.KINDS.has(key):
			pieces.append(Pieces.fresh(key, Vector3.ZERO))
		elif key.get_extension() == "glb":
			var one := Pieces.fresh("model", Vector3.ZERO)
			one.path = key
			pieces.append(one)
		else:
			pieces = read_part(key)
		var table := Node3D.new()
		_studio.add_child(table)
		_bench.holder = table
		for piece in pieces:
			if not Pieces.known(piece):
				continue
			Pieces.build(_bench, piece)
			if piece.kind in Pieces.UNSEEN:
				_stand_in(table, piece)
		if not _bench.art.is_empty():
			_bench.art.body(table)
		_aim(table)
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		pictures[key] = ImageTexture.create_from_image(_studio.get_texture().get_image())
		_studio.remove_child(table)
		table.queue_free()
		pictured.emit(key, pictures[key])
	_busy = false

func _stand_in(table: Node3D, piece: Dictionary) -> void:
	var box := Pieces.box_of(piece)
	var part := MeshInstance3D.new()
	var solid := BoxMesh.new()
	solid.size = box.size.max(Vector3.ONE * 0.2)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = MapView.MARKS[piece.kind]
	solid.material = paint
	part.mesh = solid
	part.position = box.get_center()
	table.add_child(part)

# Frame whatever is on the table.
func _aim(table: Node3D) -> void:
	var box := AABB()
	var empty := true
	for part: VisualInstance3D in table.find_children("*", "VisualInstance3D", true, false):
		if part is GPUParticles3D:
			continue
		var mine := part.global_transform * part.get_aabb()
		box = mine if empty else box.merge(mine)
		empty = false
	if empty:
		box = AABB(Vector3.ONE * -1.0, Vector3.ONE * 2.0)
	# Hangers go up to the ceiling. Look at the part people stand on.
	if box.size.y > 40.0:
		box.position.y = -1.0
		box.size.y = 8.0
	var way := Vector3(0.75, 0.62, 1.0).normalized()
	var away := maxf(1.0, box.size.length()) * 0.5 / tan(deg_to_rad(_lens.fov * 0.5)) * 0.86
	_lens.position = box.get_center() + way * away
	_lens.look_at_from_position(_lens.position, box.get_center(), Vector3.UP)
	_lens.far = away * 4.0

func _exit_tree() -> void:
	if _bench:
		for each: Node in [_bench.sun, _bench.motes, _bench.picture, _bench]:
			each.free()
		_bench = null
