extends RefCounted

const Finish = preload("res://art/architecture.gdshader")
const IVORY := Color("f4e7cf")
const SHALE := Color("49526a")
const INK := Color("24283b")
const BRASS := Color("dc9252")
const AMBER := Color("ffad54")
const LENS := Color("52e8ed")

# Build each repeated assembly once. All its finishes share one draw.
var _material := ShaderMaterial.new()
var _placements := {}
var _meshes := {}
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _response := PackedVector2Array()
var _light := PackedVector2Array()
var _indices := PackedInt32Array()
var _distant := PackedInt32Array()
var _topology := PackedInt32Array()

func _init() -> void:
	_material.shader = Finish

func _place(key: String, frame: Transform3D) -> bool:
	if _placements.has(key):
		_placements[key].append(frame)
		return false
	_placements[key] = [frame]
	return true

func _bake(key: String) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _response
	arrays[Mesh.ARRAY_TEX_UV2] = _light
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	# Drop trim narrower than a pixel at distance. Keep the lamps and the
	# main silhouette, including the bevels along the skyline.
	var levels := {}
	if not _distant.is_empty() and _distant.size() < _indices.size():
		levels[.072] = _distant
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], levels)
	mesh.surface_set_material(0, _material)
	_meshes[key] = mesh
	_points.clear()
	_normals.clear()
	_colors.clear()
	_response.clear()
	_light.clear()
	_indices.clear()
	_distant.clear()

func finish(parent: Node3D) -> void:
	for key: String in _placements:
		var frames: Array = _placements[key]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = _meshes[key]
		batch.instance_count = frames.size()
		for i in frames.size():
			batch.set_instance_transform(i, frames[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		parent.add_child(node)

# Each corner has three vertices. Face normals carry most of the weight,
# with a small contribution from both adjacent bevels to catch grazing light.
func _block(at: Vector3, size: Vector3, paint: Color, bevel: float, taper := 0.0) -> void:
	var properties := Vector2(.52, .08)
	var glow := 0.0
	match paint:
		INK: properties = Vector2(.43, .54)
		SHALE: properties = Vector2(.36, .62)
		BRASS: properties = Vector2(.31, .67)
		AMBER: glow = 1.55
		LENS: glow = 2.35
	var linear := paint.srgb_to_linear()
	var half_size := size * .5
	var cut := minf(bevel, half_size[half_size.min_axis_index()] * .85)
	var start := _points.size()
	for corner in 8:
		var sign_axis := Vector3(1 if corner & 1 else -1, 1 if corner & 2 else -1, 1 if corner & 4 else -1)
		for axis in 3:
			var normal := sign_axis * .035
			normal[axis] = sign_axis[axis]
			var extent := half_size - Vector3.ONE * cut
			extent[axis] += cut
			var point := at + extent * sign_axis
			# Cut the arch stones along radial joints.
			point.x += sign_axis.x * (point.y - at.y) * taper
			normal.y -= absf(normal.x) * taper
			_points.append(point)
			_normals.append(normal.normalized())
			linear.a = .88 + sign_axis.y * .09 + normal.y * .03
			_colors.append(linear)
			_response.append(properties)
			_light.append(Vector2(glow, 0))
	if _topology.is_empty():
		_make_topology(at)
	var keep := glow > 0. or maxf(minf(size.x,size.y), minf(maxf(size.x,size.y),size.z)) > .116
	for index in _topology:
		_indices.append(start + index)
		if keep:
			_distant.append(start + index)

func _face(center: Vector3, a: int, b: int, c: int, d := -1) -> void:
	var cross_product := (_points[b] - _points[a]).cross(_points[c] - _points[a])
	if cross_product.dot(_points[a] - center) > 0:
		var swap := a
		a = c
		c = swap
	_topology.append_array(PackedInt32Array([a, b, c]))
	if d >= 0:
		_topology.append_array(PackedInt32Array([a, c, d]))

func _make_topology(center: Vector3) -> void:
	for corner in 8:
		var base := corner * 3
		_face(center, base, base + 1, base + 2)
		for axis in 3:
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			if not (corner & (1 << axis)):
				var other := base + 3 * (1 << axis)
				_face(center, base + u, base + v, other + v, other + u)
			if not (corner & ((1 << u) | (1 << v))):
				var origin := base + axis
				var du := 3 * (1 << u)
				var dv := 3 * (1 << v)
				_face(center, origin, origin + du, origin + du + dv, origin + dv)

func arch_segment(body: StaticBody3D, size: Vector3, i: int, socket: Vector3) -> void:
	var active := absi(i - 6) <= 3
	var key := "vault_%s_%s" % [size, active]
	if not _place(key, body.transform):
		return
	var h := size.y
	var slope := tan(PI / 26.0)
	var span := size.x - h * slope
	var throat := span - h * slope
	_block(Vector3.ZERO, Vector3(span, h - .012, 2.65), INK, .054, slope)
	_block(Vector3(0, .12 * h, 0), Vector3(span + .24 * h * slope - .09, h * .76, 3), IVORY, .11, slope)
	_block(Vector3(0, -.39 * h, 0), Vector3(span - .78 * h * slope - .05, h * .12, 2.81), SHALE, .035, slope)
	for side: int in [-1, 1]:
		# A bronze joint folds over the crown. A dark return frames the light.
		_block(Vector3(side * (span * .5 - .22), .505 * h, 0), Vector3(.11, .056, 2.62), BRASS, .018)
		_block(Vector3(0, -.29 * h, side * 1.36), Vector3(throat * .87, h * .09, .09), LENS if active else BRASS, .023)
		_block(Vector3(0, -.499 * h, side * .99), Vector3(throat * .89, .045, .09), BRASS, .014)
		_block(Vector3(0, .09 * h, side * 1.5), Vector3(.10, .34 * h, .045), BRASS, .016)
	if active:
		_block(socket + Vector3.UP * .103, Vector3(1.02, .19, 1.78), SHALE, .071)
		_block(socket + Vector3.UP * .058, Vector3(.81, .16, 1.54), INK, .064)
		_block(socket, Vector3(.55, .17, 1.32), LENS, .066)
	_bake(key)

func pylon(_parent: Node3D, base: Vector3, side: int) -> void:
	var frame := Basis(Vector3.UP, PI if side < 0 else 0.0)
	if not _place("pylon", Transform3D(frame, base)):
		return
	_block(Vector3.UP * 4.5, Vector3(1.56, 9, 1.56), INK, .14)
	_block(Vector3.UP * .52, Vector3(1.62, 1.04, 1.62), SHALE, .11)
	_block(Vector3.UP * 1.08, Vector3(1.59, .065, 1.59), BRASS, .022)
	# Split porcelain fins leave the instrument strip exposed on the inward face.
	for s: int in [-1, 1]:
		_block(Vector3(-.37, 5.38, s * .69), Vector3(.88, 6.61, .25), IVORY, .079)
		_block(Vector3(.5, 5.12, s * .76), Vector3(.25, 7.19, .12), SHALE, .041)
	_block(Vector3(-.78, 5.53, 0), Vector3(.08, 6.53, .39), SHALE, .03)
	_block(Vector3(-.83, 6.03, 0), Vector3(.04, 5.2, .069), AMBER, .013)
	_block(Vector3.UP * 9.95, Vector3(2.01, 2.23, 2.01), INK, .17)
	_block(Vector3.UP * 9.01, Vector3(2.17, .42, 2.17), BRASS, .086)
	_block(Vector3.UP * 9.36, Vector3(2.055, .115, 2.055), AMBER, .043)
	_block(Vector3.UP * 10.36, Vector3(2.2, 1.68, 2.2), IVORY, .19)
	_block(Vector3.UP * 11.16, Vector3(1.49, .085, 1.49), SHALE, .04)
	_bake("pylon")

func backstop(body: StaticBody3D) -> void:
	if not _place("backstop", body.transform):
		return
	_block(Vector3.ZERO, Vector3(1.25,6,6.98), INK,.1)
	_block(Vector3(-.6,1.44,0), Vector3(.17,2.04,6.44), SHALE,.07)
	for i in 7:
		_block(Vector3(-.6,-2.72+i*.45,0), Vector3(.15,.435,6.38), SHALE,.035)
	for side: int in [-1,1]:
		_block(Vector3(-.56,0,3.29*side), Vector3(.32,5.98,.35), IVORY,.055)
		_block(Vector3(-.7,0,3.29*side), Vector3(.08,3.4,.088), BRASS,.02)
		_block(Vector3(-.7,1.43,2.63*side), Vector3(.05,.95,.12), AMBER,.014)
	_block(Vector3(-.6,2.71,0), Vector3(.24,.16,6.3), LENS,.037)
	_bake("backstop")

func cover(body: StaticBody3D, size: Vector3) -> void:
	var key := "cover_%s" % size
	if not _place(key, body.transform):
		return
	var h := size.y
	_block(Vector3.ZERO, size - Vector3(.06, 0, .085), INK, .11)
	_block(Vector3.UP * h * .075, Vector3(size.x, h * .83, size.z), IVORY, .114)
	for s: int in [-1, 1]:
		var x := s * (size.x * .5 - .52)
		_block(Vector3(x, h * .045, 0), Vector3(.28, h * .91, size.z + .045), SHALE, .063)
		_block(Vector3(x, h * .046, 0), Vector3(.088, h * .911, size.z + .062), BRASS, .021)
		_block(Vector3(0, -h * .34, s * size.z * .5), Vector3(size.x - 1.64, .074, .062), INK, .018)
	_bake(key)

func deck(body: StaticBody3D, width: float, depth: float) -> void:
	var key := "deck_%s_%s" % [width, depth]
	if not _place(key, body.transform):
		return
	_block(Vector3.DOWN * 2.72, Vector3(width - 1.2, 1.44, depth - 1.4), INK, .16)
	var runs := ceili(depth / 4.0)
	var pitch := depth / runs
	for side: int in [-1, 1]:
		var edge := width * .5
		_block(Vector3(side * (edge - .44), -.012, 0), Vector3(.88, .04, depth), INK, .012)
		_block(Vector3(side * (edge - .75), .01, 0), Vector3(.062, .02, depth), BRASS, .008)
		for j in runs:
			var z := (j + .5) * pitch - depth * .5
			_block(Vector3(side * (edge - .255), -.57, z), Vector3(.56, 1.19, pitch - .056), IVORY, .068)
			_block(Vector3(side * edge, -1.59, z), Vector3(.09, .69, pitch - .12), SHALE, .042)
			_block(Vector3(side * (edge - .62), -2.53, z), Vector3(.32, 1.4, .86), SHALE, .078)
		if is_zero_approx(body.position.y):
			var lip := side * (depth * .5 + .01)
			_block(Vector3(0, -.52, lip), Vector3(width - 1.3, .46, .11), INK, .045)
			_block(Vector3(0, -.52, lip + side * .052), Vector3(width - 1.56, .096, .064), AMBER, .023)
		for j in int(width / 2):
			var x := -width * .5 + 1.3 + j * 2
			var fin := Vector3(x, -3.2, side * (depth * .5 - 1.2))
			var height := 2.8 + sin(j * 3.5)
			_block(fin, Vector3(1.1, height, 1.3), SHALE, .098)
			_block(fin + Vector3.DOWN * (height * .5 - .29), Vector3(1.13, .13, 1.33), BRASS, .039)
	_bake(key)
