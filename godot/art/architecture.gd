extends RefCounted

# Bevelled metal blocks joined into one mesh. target_armor.gd builds the range
# plates from them.

const Finish = preload("res://art/architecture.gdshader")
const IVORY := Color("f4e7cf")
const SHALE := Color("49526a")
const INK := Color("24283b")
const BRASS := Color("dc9252")
const AMBER := Color("ffad54")
const LENS := Color("52e8ed")

# Build each repeated assembly once. All its finishes share one draw.
var _material := ShaderMaterial.new()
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

# Each corner has three vertices. Face normals carry most of the weight,
# with a small contribution from both adjacent bevels to catch grazing light.
func _block(at: Vector3, size: Vector3, paint: Color, bevel: float, taper := 0.0) -> void:
	var properties := Vector2(.52, .08)
	var glow := 0.0
	var name := paint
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
