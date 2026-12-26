extends Node3D

# The map as the editor shows it: the Space itself with nothing in it, and one
# node for each piece, so a change only builds again what it touched. Also finds
# what is under the pointer.
const MapFile = preload("res://spaces/map_file.gd")
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const Directory = preload("res://spaces/directory.gd")
const Course = preload("res://course.gd")
const Realm = preload("res://spaces/realm.gd")

const PICKED := Color("ffb547")
const COPY := Color("7fd4ff")
# What the pieces nobody sees in the game look like here.
const MARKS := {
	"wall": Color("b58cff"), "plate": Color("ff7b6b"), "gun": Color("ffd166"), "retry": Color("ff9ed2"), "fight": Color("ff7b6b"),
	"start": Color("6dff9a"), "pad": Color("55e0ff"), "crate": Color("ffc24a"), "detour": Color("ff9a4a"),
}

# Marks that take up a lot of room. A click finds whatever is behind them first.
const AREAS: Array[String] = ["wall", "fight", "retry", "detour"]

# One copy of one piece.
class Shown:
	var id := 0
	var copy := 0
	# The piece in the file and the group it was built with.
	var source: Dictionary
	var group: Dictionary
	# This copy, as it stands in the world.
	var piece: Dictionary
	var node: Node3D
	# Where it was built. It can be carried from there without building it again.
	var built_at := Transform3D.IDENTITY
	var carried := false
	var parts: Array[MeshInstance3D] = []
	var faces: Dictionary[MeshInstance3D, TriangleMesh] = {}
	var mark: MeshInstance3D
	var box := AABB()
	var triangles := 0
	var bodies := 0
	# What it leaves for machines to go round or under.
	var obstacles: Array[AABB] = []
	var overhead: Array[AABB] = []
	var low: Array[Vector3] = []

var stage: Realm
var work: MapWork
var shown: Dictionary[Vector2i, Shown] = {}
var marks_on := true
# Drawn with the haze and the retro picture of the game.
var as_played := false
var _paint: Dictionary[Color, StandardMaterial3D] = {}
var _lit: Array[Shown] = []
# What is about to be put down.
var _ghosts: Array[Shown] = []
var _floor := MeshInstance3D.new()

func _ready() -> void:
	# The grid under whatever is being placed or moved.
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(120, 120)
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://editor/map_grid.gdshader")
	sheet.material = paint
	_floor.mesh = sheet
	_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor.hide()
	add_child(_floor)

static func script_of(place: String) -> GDScript:
	return Directory.SPACES[place].map if Directory.SPACES.has(place) else Course

func open(from: MapWork) -> void:
	close()
	work = from
	stage = script_of(work.place).new()
	# Everything but the pieces. Those are built one by one below.
	stage.file = MapFile.new()
	stage.file.look = work.file.look
	add_child(stage)
	set_as_played(as_played)
	sync()

func close() -> void:
	for each: Shown in shown.values():
		each.node.queue_free()
	shown.clear()
	_lit.clear()
	show_ghosts([])
	show_grid(false)
	if stage:
		if stage.districts:
			stage.districts.release()
		remove_child(stage)
		stage.queue_free()
		stage = null

func set_as_played(on: bool) -> void:
	as_played = on
	stage.atmosphere.fog_enabled = on
	stage.picture.visible = on
	stage.motes.emitting = on
	_show_marks()

func set_marks(on: bool) -> void:
	marks_on = on
	_show_marks()

func _show_marks() -> void:
	for each: Shown in shown.values():
		if each.mark:
			each.mark.visible = marks_on and not as_played

func refresh_look() -> void:
	stage.file.look = work.file.look
	stage._dress_space()
	stage._apply_look()
	stage.atmosphere.fog_enabled = as_played

# --- Keeping up ----------------------------------------------------------

# Bring the nodes in line with the map. While something is dragged, pieces that
# only moved are carried along, and settle() builds them properly afterwards.
func sync(quick := false) -> void:
	var groups := {}
	for group in work.file.groups:
		groups[group.name] = group
	var wanted: Dictionary[Vector2i, bool] = {}
	for source in work.file.pieces:
		var group: Dictionary = groups.get(source.group, MapFile.GROUP)
		for copy in MapFile.copies(group):
			var key := Vector2i(source.id, copy)
			wanted[key] = true
			var each: Shown = shown.get(key)
			if each and is_same(each.source, source) and (copy == 0 or _repeats_alike(each.group, group)) and (quick or not each.carried):
				continue
			var piece := MapFile.copied(source, group, copy)
			if each and quick and _carry(each, piece):
				each.source = source
				each.group = group.duplicate()
				continue
			if each:
				_free(each)
			shown[key] = _build(source, group.duplicate(), copy, piece)
	for key: Vector2i in shown.keys():
		if not wanted.has(key):
			_free(shown[key])
			shown.erase(key)
	for each: Shown in shown.values():
		each.node.visible = not work.is_hidden(each.source)
	light()

static func _repeats_alike(a: Dictionary, b: Dictionary) -> bool:
	for key: String in ["count", "turn", "step", "about", "mirror"]:
		if a.get(key) != b.get(key):
			return false
	return true

func _free(each: Shown) -> void:
	remove_child(each.node)
	each.node.queue_free()

# Move what is there, if a move is all that changed.
func _carry(each: Shown, piece: Dictionary) -> bool:
	if each.piece.kind != piece.kind or each.piece.size() != piece.size():
		return false
	for key: String in piece:
		if key not in ["at", "to", "yaw", "group"] and (not each.piece.has(key) or each.piece[key] != piece[key]):
			return false
	if piece.has("to") and not (each.piece.to - each.piece.at).is_equal_approx(piece.to - piece.at):
		return false
	var frame := Pieces.frame_of(piece)
	if piece.has("to"):
		frame.basis = each.built_at.basis
	each.node.transform = frame * each.built_at.affine_inverse()
	each.piece = piece
	each.box = _bounds(each)
	each.carried = true
	return true

func _build(source: Dictionary, group: Dictionary, copy: int, piece: Dictionary) -> Shown:
	var each := Shown.new()
	each.id = source.id
	each.copy = copy
	each.source = source
	each.group = group
	each.piece = piece
	each.built_at = Pieces.frame_of(piece)
	each.node = Node3D.new()
	add_child(each.node)
	if Pieces.known(piece):
		_fill(each)
		if piece.kind in Pieces.UNSEEN:
			each.mark = _mark(piece)
			each.mark.visible = marks_on and not as_played
			each.node.add_child(each.mark)
	for part: MeshInstance3D in each.node.find_children("*", "MeshInstance3D", true, false):
		if part.mesh:
			each.parts.append(part)
			if part != each.mark:
				for surface in part.mesh.get_surface_count():
					each.triangles += _triangles(part.mesh, surface)
	each.box = _bounds(each)
	return each

static func _triangles(mesh: Mesh, surface: int) -> int:
	if mesh is ArrayMesh:
		var indices: int = mesh.surface_get_array_index_len(surface)
		return (indices if indices > 0 else mesh.surface_get_array_len(surface)) / 3
	return mesh.get_faces().size() / 3

# Build it with the same code as the game, into its own node.
func _fill(each: Shown) -> void:
	stage.holder = each.node
	for list: Array in [stage.chase_obstacles, stage.overhead, stage.low, stage.ground_spawn_points, stage.crates, stage.buses, stage.plates, stage.retries]:
		list.clear()
	stage.signs.clear()
	Pieces.build(stage, each.piece)
	if not stage.art.is_empty():
		var body: MeshInstance3D = stage.art.body(each.node)
		if Pieces.has_field(each.piece, "far") and Pieces.field(each.piece, "far"):
			body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	each.obstacles.assign(stage.chase_obstacles)
	each.overhead.assign(stage.overhead)
	each.low.assign(stage.low)
	each.bodies = each.node.find_children("*", "StaticBody3D", true, false).size()
	stage.holder = stage

func _bounds(each: Shown) -> AABB:
	var out := AABB()
	var empty := true
	for part in each.parts:
		var box := each.node.transform * _inside(part, each.node) * part.mesh.get_aabb()
		out = box if empty else out.merge(box)
		empty = false
	if Pieces.known(each.piece) and (empty or each.piece.kind in ["sign", "steam", "vent"]):
		var box := Pieces.reach_of(each.piece)
		out = box if empty else out.merge(box)
	return out if out.size != Vector3.ZERO else AABB(each.piece.at - Vector3.ONE * 0.5, Vector3.ONE)

static func _inside(part: Node3D, top: Node3D) -> Transform3D:
	var place := Transform3D.IDENTITY
	var up: Node = part
	while up != top:
		if up is Node3D:
			place = up.transform * place
		up = up.get_parent()
	return place

func show_ghosts(pieces: Array[Dictionary]) -> void:
	for each in _ghosts:
		_free(each)
	_ghosts.clear()
	for piece in pieces:
		var source := piece.duplicate()
		source.id = 0
		_ghosts.append(_build(source, MapFile.GROUP, 0, source))

func show_grid(on: bool, middle := Vector3.ZERO, step := 1.0) -> void:
	_floor.visible = on and step > 0.0
	if _floor.visible:
		_floor.position = middle + Vector3.UP * 0.04
		var paint: ShaderMaterial = _floor.mesh.surface_get_material(0)
		paint.set_shader_parameter("middle", middle)
		paint.set_shader_parameter("step_size", step)

# --- Markers -------------------------------------------------------------

func _mark(piece: Dictionary) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var box := Pieces.box_of(piece)
	var frame := Pieces.frame_of(piece)
	match piece.kind:
		"start":
			var body := CapsuleMesh.new()
			body.radius = 0.45
			body.height = 1.9
			part.mesh = body
		"pad", "gun":
			var disc := CylinderMesh.new()
			disc.top_radius = box.size.x * 0.5
			disc.bottom_radius = disc.top_radius
			disc.height = 0.12
			disc.radial_segments = 16
			part.mesh = disc
		_:
			var solid := BoxMesh.new()
			solid.size = Vector3(box.size.x, maxf(box.size.y, 0.12), box.size.z)
			part.mesh = solid
	part.transform = frame * Transform3D(Basis.IDENTITY, box.get_center())
	if piece.kind == "retry":
		# Its box is centred on the point, unlike the others.
		part.position = piece.at
	part.material_override = _clear(Color(MARKS[piece.kind], 0.16 if piece.kind in AREAS else 0.62))
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return part

func _clear(tint: Color) -> StandardMaterial3D:
	if not _paint.has(tint):
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.albedo_color = tint
		paint.disable_fog = true
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED if tint.a < 0.3 else BaseMaterial3D.CULL_BACK
		_paint[tint] = paint
	return _paint[tint]

# --- Showing what is selected --------------------------------------------

func light() -> void:
	for each in _lit:
		if is_instance_valid(each.node):
			for part in each.parts:
				part.material_overlay = null
	_lit.clear()
	if as_played:
		return
	for id: int in work.chosen:
		var picked: int = work.chosen[id]
		var copy := 0
		while shown.has(Vector2i(id, copy)):
			var each := shown[Vector2i(id, copy)]
			var paint := _clear(Color(PICKED, 0.30) if copy == picked else Color(COPY, 0.16))
			for part in each.parts:
				part.material_overlay = paint
			_lit.append(each)
			copy += 1

func at(id: int, copy: int) -> Shown:
	return shown.get(Vector2i(id, copy))

# --- Under the pointer ---------------------------------------------------

# Everything along a ray, nearest first, as {each, at, normal, away}.
func pick_all(from: Vector3, way: Vector3, skip := {}, solid_only := false) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for each: Shown in shown.values():
		if not each.node.visible or skip.has(each.id):
			continue
		if solid_only and each.bodies == 0:
			continue
		if not solid_only and (work.locked.has(each.source.group) or (each.mark and not each.mark.visible)):
			continue
		if not each.box.grow(0.05).intersects_ray(from, way):
			continue
		var hit := _touch(each, from, way)
		# An invisible wall can hold things up, but it should not catch a click
		# meant for the map behind it.
		if hit.is_empty() or (solid_only and each.mark and hit.normal.y < 0.7):
			continue
		hits.append(hit)
	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var far_a: bool = not solid_only and a.each.piece.kind in AREAS
		var far_b: bool = not solid_only and b.each.piece.kind in AREAS
		return a.away < b.away if far_a == far_b else far_b)
	return hits

func pick(from: Vector3, way: Vector3, skip := {}) -> Dictionary:
	var hits := pick_all(from, way, skip)
	return hits[0] if not hits.is_empty() else {}

# What is there to stand on or build against, locked or not.
func surface(from: Vector3, way: Vector3, skip := {}) -> Dictionary:
	var hits := pick_all(from, way, skip, true)
	return hits[0] if not hits.is_empty() else {}

func _touch(each: Shown, from: Vector3, way: Vector3) -> Dictionary:
	var best := {}
	for part in each.parts:
		if not each.faces.has(part):
			each.faces[part] = part.mesh.generate_triangle_mesh()
		var faces := each.faces[part]
		if not faces:
			continue
		var frame := part.global_transform
		var back := frame.affine_inverse()
		var found := faces.intersect_ray(back * from, (back.basis * way).normalized())
		if found.is_empty():
			continue
		var spot: Vector3 = frame * found.position
		var away := from.distance_to(spot)
		if best.is_empty() or away < best.away:
			var normal: Vector3 = (frame.basis.inverse().transposed() * found.normal).normalized()
			best = {"each": each, "at": spot, "normal": normal if normal.dot(way) < 0.0 else -normal, "away": away}
	if best.is_empty() and (each.parts.is_empty() or each.piece.kind in ["sign", "steam", "vent"]):
		var spot: Variant = each.box.grow(0.02).intersects_ray(from, way)
		if spot != null:
			best = {"each": each, "at": spot, "normal": Vector3.UP, "away": from.distance_to(spot)}
	return best

# The height of the floor under a point, from a little above it. Not a number
# where there is none.
func ground(under: Vector3, skip := {}, above := 60.0) -> float:
	var hit := surface(under + Vector3.UP * above, Vector3.DOWN, skip)
	return hit.at.y if not hit.is_empty() else NAN

func budget() -> Dictionary:
	var out := {"triangles": 0, "bodies": 0, "pieces": shown.size()}
	for each: Shown in shown.values():
		out.triangles += each.triangles
		out.bodies += each.bodies
	return out

# Everything in a rectangle of the screen that is wholly inside it.
func inside(camera: Camera3D, rect: Rect2) -> Array[Shown]:
	var out: Array[Shown] = []
	var seen: Dictionary[int, bool] = {}
	for each: Shown in shown.values():
		if not each.node.visible or work.locked.has(each.source.group) or seen.has(each.id) or (each.mark and not each.mark.visible):
			continue
		var whole := true
		for i in 8:
			var corner := each.box.get_endpoint(i)
			if camera.is_position_behind(corner) or not rect.has_point(camera.unproject_position(corner)):
				whole = false
				break
		if whole:
			seen[each.id] = true
			out.append(each)
	return out

# Build a model again from its file, after it changed.
func renew(path: String) -> void:
	Pieces.forget_model(path)
	for each: Shown in shown.values():
		if each.piece.get("path", "") == path:
			each.carried = true
	sync()
