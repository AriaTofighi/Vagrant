extends Node3D

# What is left of a destroyed machine. Small ones burst into pieces along the
# shot. Larger ones are thrown whole and break up in the air. An Agent stands
# and burns before it goes. Display only, so it never touches the simulation.
const Kit = preload("res://art/kit.gd")
enum Grade { LIGHT, HEAVY, AGENT }
const PIECES := 90
const GRAVITY := 26.0
# Seconds a thrown body, or a burning Agent, holds together.
const HOLD: Array[float] = [0.0, 0.42, 1.5]
# A killed machine hangs for a moment before it flies apart.
const HANG := 5.0 / 120.0
const COUNTS: Array[int] = [8, 15, 34]

signal broke(grade: Grade, at: Vector3)
signal sparked(at: Vector3, count: int)

class Piece:
	var position := Vector3.ZERO
	var rotation := Vector3.ZERO
	var color := Kit.STEEL
	var hot := false
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	var size := Vector3.ONE
	var ground := 0.0
	var life := 0.0
	var wait := 0.0

class Husk:
	var body: Node3D
	var velocity := Vector3.ZERO
	var axis := Vector3.RIGHT
	var center := Vector3.ZERO
	var home := Vector3.ZERO
	var push := Vector3.ZERO
	var height := 1.0
	var grade := Grade.HEAVY
	var life := 0.0
	var wait := 0.0
	var next_spark := 0.0

var hang := true
var _pieces: Array[Piece] = []
var _husks: Array[Husk] = []
var _cursor := 0
var _char := StandardMaterial3D.new()
var _rng := RandomNumberGenerator.new()
var _piece_mesh: MultiMesh
var _hot_mesh: MultiMesh
var _dirty := false
var _active_pieces := 0

func _ready() -> void:
	_char.albedo_color = Color(Kit.INK, .62)
	_char.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_char.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var piece_mat := StandardMaterial3D.new()
	piece_mat.vertex_color_use_as_albedo = true
	piece_mat.roughness = 0.68
	_piece_mesh = _make_multimesh(box, piece_mat, true)
	_hot_mesh = _make_multimesh(box, Kit.material(Kit.GOLD, 2.0), false)
	for i in PIECES:
		_pieces.append(Piece.new())

func _make_multimesh(mesh: Mesh, material: Material, use_colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_colors
	mm.mesh = mesh
	mm.instance_count = PIECES
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	return mm

# push is the direction and strength of the killing hit.
func wreck(shell: Node3D, height: float, push: Vector3, grade: Grade) -> void:
	var center := shell.global_position + Vector3.UP * height * 0.4
	if grade != Grade.AGENT:
		_scatter(center, height, push, grade)
		return
	var husk := Husk.new()
	husk.body = shell.duplicate(0) as Node3D
	add_child(husk.body)
	husk.body.global_transform = shell.global_transform
	husk.body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for part: GeometryInstance3D in husk.body.find_children("*", "GeometryInstance3D", true, false):
		part.material_overlay = _char
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	husk.center = center
	husk.home = husk.body.position
	husk.push = push
	husk.height = height
	husk.grade = grade
	husk.life = HOLD[grade]
	husk.wait = HANG if hang and grade == Grade.HEAVY else 0.0
	husk.axis = Vector3.UP.cross(push).normalized() if push.slide(Vector3.UP).length() > 0.1 else Vector3.RIGHT
	_husks.append(husk)

# Pieces with no body first, for machines that shut down with their Agent.
func scatter(at: Vector3, height: float, push := Vector3.ZERO) -> void:
	_scatter(at, height, push, Grade.LIGHT, false)

func _scatter(at: Vector3, height: float, push: Vector3, grade: Grade, report := true, known_ground := NAN) -> void:
	var ground := known_ground
	if is_nan(ground):
		ground = at.y - 30.0
		var hit := Kit.ray(get_world_3d().direct_space_state, at, at + Vector3.DOWN * 30.0, 1)
		if not hit.is_empty():
			ground = hit.position.y
	for i in COUNTS[grade]:
		var piece := _pieces[_cursor]
		_cursor = (_cursor + 1) % _pieces.size()
		if piece.life <= 0.0:
			_active_pieces += 1
		var spread := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-.2, 1), _rng.randf_range(-1, 1))
		piece.size = Vector3(_rng.randf_range(.10, .26), _rng.randf_range(.05, .13), _rng.randf_range(.14, .36)) * height * .55
		piece.velocity = push * _rng.randf_range(.5, 1.25) + spread * (4.0 + height * 1.6) + Vector3.UP * 3.0
		piece.spin = Vector3(_rng.randf_range(-13, 13), _rng.randf_range(-13, 13), _rng.randf_range(-13, 13))
		piece.ground = ground
		piece.life = _rng.randf_range(.8, 1.5)
		piece.wait = HANG if hang and grade == Grade.LIGHT and report else 0.0
		piece.hot = i % 4 == 0
		piece.color = Kit.GOLD.srgb_to_linear() if piece.hot else (Kit.INK.srgb_to_linear() if i % 2 else Kit.STEEL.srgb_to_linear())
		piece.position = at + spread * height * .22
		piece.rotation = Vector3.ZERO
	_dirty = true
	sparked.emit(at, 12 if grade == Grade.LIGHT else 34)
	if report:
		broke.emit(grade, at)

func tick(dt: float) -> void:
	if _active_pieces <= 0 and _husks.is_empty():
		return
	var alive := 0
	if _active_pieces > 0:
		for piece in _pieces:
			if piece.life <= 0.0:
				continue
			if piece.wait > 0.0:
				piece.wait -= dt
				alive += 1
				continue
			piece.life -= dt
			if piece.life <= 0.0:
				continue
			alive += 1
			piece.velocity.y -= GRAVITY * dt
			var at := piece.position + piece.velocity * dt
			if at.y < piece.ground + piece.size.y * .5 and piece.velocity.y < 0.0:
				at.y = piece.ground + piece.size.y * .5
				piece.velocity = Vector3(piece.velocity.x * .5, -piece.velocity.y * .32, piece.velocity.z * .5)
				piece.spin *= .45
			piece.rotation += piece.spin * dt
			piece.position = at
		_active_pieces = alive
		_dirty = true
	for i in range(_husks.size() - 1, -1, -1):
		var husk := _husks[i]
		if husk.wait > 0.0:
			husk.wait -= dt
			continue
		husk.life -= dt
		if husk.grade == Grade.AGENT:
			_burn(husk, dt)
		else:
			husk.velocity.y -= GRAVITY * dt
			husk.body.position += husk.velocity * dt
			husk.center += husk.velocity * dt
			# Turn about the middle of the body, not its feet.
			husk.body.global_transform = Transform3D(Basis.IDENTITY, husk.center) \
					* Transform3D(Basis(husk.axis, 7.0 * dt), Vector3.ZERO) \
					* Transform3D(Basis.IDENTITY, -husk.center) * husk.body.global_transform
		if husk.life <= 0.0:
			_scatter(husk.center, husk.height, husk.push * .6, husk.grade)
			husk.body.queue_free()
			_husks.remove_at(i)

# Shudder and sink while small charges go off, faster towards the end.
func _burn(husk: Husk, dt: float) -> void:
	var t := 1.0 - husk.life / HOLD[Grade.AGENT]
	var shiver := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * .10 * t
	husk.body.position = husk.home + shiver + Vector3.DOWN * husk.height * .16 * t * t
	husk.body.rotation += husk.axis * dt * .22 * t
	husk.next_spark -= dt
	if husk.next_spark <= 0.0:
		husk.next_spark = lerpf(.26, .08, t)
		var around := Vector3(_rng.randf_range(-.5, .5), _rng.randf_range(-.2, .6), _rng.randf_range(-.5, .5))
		sparked.emit(husk.center + around * husk.height, 6)

func active_count() -> int:
	return _husks.size() + _pieces.reduce(func(sum: int, p: Piece) -> int: return sum + int(p.life > 0.0), 0)

func clear() -> void:
	for piece in _pieces:
		piece.life = 0.0
	_active_pieces = 0
	for husk in _husks:
		husk.body.queue_free()
	_husks.clear()
	_dirty = false
	_sync_visuals()

func _process(_dt: float) -> void:
	if _dirty:
		_dirty = false
		_sync_visuals()

func _sync_visuals() -> void:
	if _piece_mesh == null or _hot_mesh == null:
		return
	var piece_count := 0
	var hot_count := 0
	for piece in _pieces:
		if piece.life <= 0.0 or piece.wait > 0.0:
			continue
		var xform := Transform3D(Basis.from_euler(piece.rotation).scaled_local(piece.size * smoothstep(0.0, .3, piece.life)), piece.position)
		if piece.hot:
			_hot_mesh.set_instance_transform(hot_count, xform)
			hot_count += 1
		else:
			_piece_mesh.set_instance_transform(piece_count, xform)
			_piece_mesh.set_instance_color(piece_count, piece.color)
			piece_count += 1
	_piece_mesh.visible_instance_count = piece_count
	_hot_mesh.visible_instance_count = hot_count
