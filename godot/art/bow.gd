extends RefCounted

# The Bow, built from plain shapes. The limbs bend with the string, so the draw
# can be read from the pose alone. The tips brighten as it fills.
# The gun's frame applies: the arrow flies along -Z and Y is up.
const Kit = preload("res://art/kit.gd")
const GRIP := Vector3(0, -.01, -.50)
const REST := -.30 # Where the string sits when nobody pulls it.
const PULL := .33
const ARROW := .74
const JOINTS := 5
const PIECE := .115
# Each joint's lean towards the archer, at rest, then what a full draw adds.
const LEAN: Array[float] = [-.10, .10, .32, .46, .12]
const BEND: Array[float] = [.10, .16, .20, .20, .14]
const MOST_EXTRA := 4
const FAN := .075

static var _arrow: ArrayMesh
static var _box: BoxMesh

var root := Node3D.new()
var bundle := Node3D.new()
var _limbs: Array[MeshInstance3D] = []
var _string: Array[MeshInstance3D] = []
var _arrows: Array[MeshInstance3D] = []
var _lit := StandardMaterial3D.new()
var _nock := REST

func _init() -> void:
	root.name = "Bow"
	bundle.name = "Bundle"
	if not _box:
		_box = BoxMesh.new()
	_lit.albedo_color = Kit.CYAN
	_lit.emission_enabled = true
	_lit.emission = Kit.CYAN
	Kit.box(root, GRIP, Vector3(.034, .15, .040), Kit.INK)
	for side: int in [-1, 1]:
		Kit.box(root, GRIP + Vector3(0, .095 * side, -.004), Vector3(.046, .05, .058), Kit.PEARL)
		for i in JOINTS:
			_limbs.append(_part(_lit if i == JOINTS - 1 else Kit.material(Kit.STEEL if i % 2 else Kit.INK)))
		_string.append(_part(_lit))
	for i in MOST_EXTRA + 1:
		var arrow := MeshInstance3D.new()
		arrow.mesh = arrow_mesh()
		root.add_child(arrow)
		_arrows.append(arrow)
	# A handful of arrows, brought up from the hip on a reload.
	root.add_child(bundle)
	for i in 3:
		var arrow := MeshInstance3D.new()
		arrow.mesh = arrow_mesh()
		arrow.position = Vector3(-.05 + .018 * (i - 1), -.16 + .012 * (i % 2), -.86)
		bundle.add_child(arrow)
	pose(0.0, 1.0, 0, false)

func _part(paint: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = _box
	part.material_override = paint
	root.add_child(part)
	return part

# Where the string hand holds on, in the gun's frame.
func nock() -> Vector3:
	return Vector3(0, GRIP.y + .03, _nock)

# since is the time from the last shot, for the string's twang.
func pose(draw: float, since: float, extra: int, loaded: bool) -> void:
	# The pull slows towards the end, like a heavy bow stacking up.
	var pull := 1.0 - (1.0 - draw) * (1.0 - draw)
	var twang := exp(-since * 15.0) * cos(since * 95.0) if since < .5 and draw == 0.0 else 0.0
	_nock = REST + PULL * pull - .055 * twang
	var flex := pull - .22 * twang
	for half in 2:
		var side := -1.0 if half == 0 else 1.0
		var at := GRIP + Vector3(0, .115 * side, -.006)
		for i in JOINTS:
			var lean := LEAN[i] + BEND[i] * flex
			var next := at + Vector3(0, cos(lean) * side, sin(lean)) * PIECE
			var taper := 1.0 - .13 * i
			_span(_limbs[half * JOINTS + i], at, next, Vector2(.040, .024) * taper, .012)
			at = next
		_span(_string[half], at, nock(), Vector2.ONE * .006, 0.0)
	_lit.emission_energy_multiplier = .7 + 1.4 * draw + (1.6 if draw >= 1.0 else 0.0)
	for i in _arrows.size():
		var arrow := _arrows[i]
		arrow.visible = loaded and i <= extra
		# Odd arrows fan to the left, even ones to the right.
		@warning_ignore("integer_division")
		var turn := FAN * ((i + 1) / 2) * (1.0 if i % 2 else -1.0)
		var way := Vector3.FORWARD.rotated(Vector3.UP, turn)
		arrow.transform = Transform3D(Basis(Vector3.UP, turn), nock() + way * ARROW)

static func _span(part: MeshInstance3D, a: Vector3, b: Vector3, size: Vector2, overlap: float) -> void:
	var way := a.direction_to(b)
	var frame := Basis.looking_at(way, Vector3.FORWARD)
	part.transform = Transform3D(frame * Basis.from_scale(Vector3(size.x, size.y, a.distance_to(b) + overlap)), (a + b) * .5)

# One arrow. Its tip is at the origin and it points along -Z.
static func arrow_mesh() -> ArrayMesh:
	if _arrow:
		return _arrow
	_arrow = ArrayMesh.new()
	var shaft := SurfaceTool.new()
	shaft.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cone(shaft, .009, .009, .08, ARROW)
	_add(shaft, Kit.material(Kit.PEARL))
	var head := SurfaceTool.new()
	head.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cone(head, 0.0, .026, 0.0, .10)
	_cone(head, .026, .009, .10, .12)
	_add(head, Kit.material(Kit.CYAN, 1.8))
	var vanes := SurfaceTool.new()
	vanes.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var out := Vector3.UP.rotated(Vector3.BACK, TAU * i / 3)
		var corners: Array[Vector3] = [Vector3(0, 0, ARROW - .17), out * .045 + Vector3(0, 0, ARROW - .10),
			out * .045 + Vector3(0, 0, ARROW - .01), Vector3(0, 0, ARROW - .03)]
		# Both faces, so no special material is needed.
		for order: Array in [[0, 1, 2], [0, 2, 3], [2, 1, 0], [3, 2, 0]]:
			for corner: int in order:
				vanes.add_vertex(corners[corner])
	_add(vanes, Kit.material(Kit.COPPER))
	return _arrow

static func _cone(tool: SurfaceTool, front: float, back: float, from: float, to: float) -> void:
	for i in 6:
		var a := Vector3.UP.rotated(Vector3.BACK, TAU * i / 6)
		var b := Vector3.UP.rotated(Vector3.BACK, TAU * (i + 1) / 6)
		var near := Vector3(0, 0, from)
		var far := Vector3(0, 0, to)
		for corner: Vector3 in [a * front + near, b * back + far, a * back + far, a * front + near, b * front + near, b * back + far]:
			tool.add_vertex(corner)

static func _add(tool: SurfaceTool, paint: Material) -> void:
	tool.generate_normals()
	tool.set_material(paint)
	tool.commit(_arrow)
