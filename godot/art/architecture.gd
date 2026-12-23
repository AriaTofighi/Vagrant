extends RefCounted

const Finish = preload("res://art/architecture.gdshader")
const Kit = preload("res://art/kit.gd")
const IVORY := Color("f4e7cf")
const SHALE := Color("49526a")
const INK := Color("24283b")
const BRASS := Color("dc9252")
const AMBER := Color("ffad54")
const LENS := Color("52e8ed")
const DECK_END_PANEL_DEPTH := .18

# Build each repeated assembly once. All its finishes share one draw.
var _material := ShaderMaterial.new()
var muted := false
# Paint swapped for a Space's own, and what its cover is made of.
var palette := {}
var cover_kind := ""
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
	var name := paint
	match paint:
		INK: properties = Vector2(.43, .54)
		SHALE: properties = Vector2(.36, .62)
		BRASS: properties = Vector2(.31, .67)
		AMBER: glow = 1.55
		LENS: glow = 2.35
	if muted:
		match paint:
			BRASS: paint = Color("917a72")
			AMBER: paint = Color("b78c80")
			LENS: paint = Color("d4ccbf")
		glow = 0.0
	if palette.has(name):
		paint = palette[name]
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

func backstop(body: StaticBody3D, width: float) -> void:
	var frame := body.transform
	frame.basis.z *= width / 7.0
	if not _place("backstop", frame):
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

func hover_mount(at: Vector3) -> void:
	if not _place("hover_mount", Transform3D(Basis.IDENTITY, at)):
		return
	# Keep the support inside the plate silhouette, below the scoring area.
	_block(Vector3(0, -.11, 0), Vector3(1.43, .25, .78), IVORY, .08)
	_block(Vector3(0, -.29, 0), Vector3(1.12, .16, .63), INK, .05)
	_block(Vector3(0, -.39, 0), Vector3(.72, .09, .46), LENS, .035)
	for side: int in [-1, 1]:
		_block(Vector3(side * .47, -.10, 0), Vector3(.10, .27, .81), BRASS, .02)
	_bake("hover_mount")

func wall_panels(body: StaticBody3D) -> void:
	if not _place("wall_panels", body.transform):
		return
	# Recess the dark core behind both end caps. The side panels must also
	# stop short of the caps because both share the same outer side plane.
	const LENGTH := 22.0
	const CAP_DEPTH := .18
	const PANEL_RUN := LENGTH - 2.0 * CAP_DEPTH
	const PITCH := PANEL_RUN / 5.0
	_block(Vector3.ZERO, Vector3(.94, 12, LENGTH - .12), INK, .085)
	for tier in 4:
		var y := tier * 3.0 - 4.5
		for bay in 5:
			_block(Vector3(0, y - .04, (bay - 2) * PITCH), Vector3(1, 2.78, PITCH - .08), SHALE, .055)
		for side: int in [-1, 1]:
			_block(Vector3(side * .48, y + 1.38, 0), Vector3(.055, .11, PANEL_RUN - .09), LENS, .02)
			_block(Vector3(0, y, side * (LENGTH - CAP_DEPTH) * .5), Vector3(1, 2.92, CAP_DEPTH), IVORY, .045)
			_block(Vector3(0, y + 1.16, side * (LENGTH * .5 - .01)), Vector3(.68, .16, .04), BRASS, .012)
	_bake("wall_panels")

func slide_frame(at: Vector3) -> void:
	if not _place("slide_frame", Transform3D(Basis.IDENTITY, at)):
		return
	_block(Vector3(0, 1.70, 0), Vector3(5.6, .76, 2.6), INK, .07)
	for side: int in [-1, 1]:
		var x := side * 2.55
		_block(Vector3(x, .66, 0), Vector3(.50, 1.32, 2.60), IVORY, .065)
		_block(Vector3(x, .15, 0), Vector3(.51, .30, 2.61), SHALE, .04)
		_block(Vector3(x, 1.19, 0), Vector3(.51, .10, 2.61), BRASS, .025)
		_block(Vector3(0, 1.39, side * 1.3), Vector3(4.6, .085, .045), LENS, .017)
		_block(Vector3(x, 1.70, 0), Vector3(.37, .77, 2.61), SHALE, .065)
	_bake("slide_frame")

func suspended_socket(frame: Transform3D) -> void:
	if not _place("suspended_socket", frame):
		return
	# A broad shoulder and recessed underside keep the catch readable from below.
	_block(Vector3.UP * .19, Vector3(2.84, 1.42, 2.84), INK, .28)
	_block(Vector3.UP * .84, Vector3(2.28, .48, 2.28), SHALE, .16)
	_block(Vector3.DOWN * .61, Vector3(2.26, .89, 2.26), INK, .12)
	for i in 4:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, i * PI * .5)
		var size := Vector3(2.34, 1.18, .42) if i % 2 == 0 else Vector3(.42, 1.18, 2.34)
		_block(axis * 1.29 + Vector3.UP * .18, size, IVORY, .13)
		_block(axis * 1.32 + Vector3.DOWN * .54, size * Vector3(1, .095, 1), BRASS, .035)
	_bake("suspended_socket")

func climb_wall(body: StaticBody3D, size: Vector3) -> void:
	# A band every 2.5 m shows how far up a climb has got.
	var key := "climb_%s" % size
	if not _place(key, body.transform):
		return
	var half := size * .5
	_block(Vector3.DOWN * .12, size - Vector3.UP * .24, INK, .12)
	_block(Vector3.UP * (half.y - .16), Vector3(size.x, .32, size.z), IVORY, .06)
	_block(Vector3.UP * (half.y - .48), Vector3(size.x + .036, .13, size.z + .036), AMBER, .03)
	var bays := roundi(size.z / 4.0)
	var pitch := (size.z - .8) / bays
	for side: int in [-1, 1]:
		for i in bays:
			var z := (i + .5 - bays * .5) * pitch
			_block(Vector3(side * (half.x - .06), -.06, z), Vector3(.16, size.y - 1.48, pitch - .09), SHALE, .045)
		for step in range(1, floori((size.y - .9) / 2.5) + 1):
			var y := step * 2.5 - half.y
			_block(Vector3(side * (half.x + .022), y, 0), Vector3(.032, .10, size.z - 2), LENS, .012)
		# Bright bookends identify the entrances across the terrace.
		var end := side * (half.z - .3)
		_block(Vector3(0, -.07, end), Vector3(size.x + .08, size.y - 1.4, .66), IVORY, .08)
		_block(Vector3(0, -.07, end + side * .32), Vector3(.74, size.y - 1.42, .12), INK, .042)
		_block(Vector3(0, -.07, end + side * .38), Vector3(.16, size.y - 2.2, .046), LENS, .014)
		_block(Vector3(side * (half.x - .32), half.y, 0), Vector3(.15, .024, size.z - .72), BRASS, .008)
	_bake(key)

func cover(body: StaticBody3D, size: Vector3) -> void:
	cover_at(body.transform, size)

func cover_at(frame: Transform3D, size: Vector3) -> void:
	# Run the straps across the broad face, including east-facing bays.
	if size.x < size.z:
		size = Vector3(size.z, size.y, size.x)
		frame.basis = frame.basis * Basis(Vector3.UP, PI / 2)
	if cover_kind != "" and size.y >= 2.0 and size.y < 20.0 and size.x >= 2.0:
		call(cover_kind, frame, size)
		return
	var key := "cover_%s" % size
	if not _place(key, frame):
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

func _pick(i: int) -> float:
	return fposmod(sin(i * 12.9898) * 43758.5453, 1.0)

# A shop stall, striped along the top.
func kiosk(frame: Transform3D, size: Vector3) -> void:
	var key := "kiosk_%s" % size
	if not _place(key, frame):
		return
	var h := size.y
	_block(Vector3.DOWN * h * .06, size - Vector3(.3, h * .12, .3), Color("2f8f8a"), .08)
	_block(Vector3.DOWN * (h * .5 - .25), Vector3(size.x, .5, size.z), Color("7d5a4c"), .06)
	var bays := maxi(2, roundi(size.x / 2.4))
	var pitch := (size.x - .3) / bays
	for side: int in [-1, 1]:
		for i in bays:
			var x := (i + .5 - bays * .5) * pitch
			_block(Vector3(x, -h * .02, side * (size.z * .5 - .11)), Vector3(pitch - .3, h * .5, .1), Color("efe0c2"), .04)
			_block(Vector3(x, h * .02, side * (size.z * .5 - .05)), Vector3(pitch - .7, h * .3, .08), Color("d98f6c") if i % 2 else Color("e9c27e"), .03)
	var stripes := maxi(4, roundi(size.x / .9))
	for i in stripes:
		_block(Vector3((i + .5 - stripes * .5) * size.x / stripes, h * .5 - .34, 0), Vector3(size.x / stripes, .68, size.z), Color("f6ecd8") if i % 2 else Color("b8443f"), .05)
	_bake(key)

func hedge(frame: Transform3D, size: Vector3) -> void:
	var key := "hedge_%s" % size
	if not _place(key, frame):
		return
	var h := size.y
	_block(Vector3.UP * .2, size - Vector3(.24, .4, .24), Color("3f6b4c"), .22)
	_block(Vector3.DOWN * (h * .5 - .3), Vector3(size.x, .6, size.z), Color("cfc8b6"), .07)
	# Clipped, but not perfectly.
	var leaves := clampi(roundi(size.x * h * .9), 12, 70)
	for i in leaves:
		var side := -1.0 if i % 2 else 1.0
		var at := Vector3((_pick(i) - .5) * (size.x - 1.1), (_pick(i + 200) - .5) * (h - 1.7) + .35, side * (size.z * .5 - .14))
		_block(at, Vector3(.5 + _pick(i + 40) * .5, .4 + _pick(i + 90) * .4, .26), [Color("4f7f55"), Color("345c44"), Color("5e8f5a")][i % 3], .1)
	_bake(key)

func safe(frame: Transform3D, size: Vector3) -> void:
	var key := "safe_%s" % size
	if not _place(key, frame):
		return
	var h := size.y
	_block(Vector3.ZERO, size - Vector3(.02, 0, .24), Color("3b4d61"), .16)
	var bays := maxi(1, roundi(size.x / maxf(h * 1.1, 3.0)))
	var pitch := size.x / bays
	for side: int in [-1, 1]:
		var z := side * (size.z * .5 - .1)
		for i in bays:
			var x := (i + .5 - bays * .5) * pitch
			_block(Vector3(x, 0, z), Vector3(pitch - .5, h - .6, .18), Color("71889b"), .07)
			_block(Vector3(x, 0, z + side * .03), Vector3(pitch - .95, h - 1.05, .16), Color("5d7386"), .05)
			_block(Vector3(x, 0, z + side * .06), Vector3(.9, .9, .1), Color("b98a50"), .16)
			for spoke in 2:
				_block(Vector3(x, 0, z + side * .08), Vector3(1.5, .16, .08) if spoke else Vector3(.16, 1.5, .08), Color("d2a566"), .03)
			for y: float in [-.3, .3]:
				_block(Vector3(x - pitch * .5 + .34, y * h, z + side * .05), Vector3(.3, h * .16, .14), Color("b98a50"), .05)
	_bake(key)

func barricade(frame: Transform3D, size: Vector3) -> void:
	var key := "barricade_%s" % size
	if not _place(key, frame):
		return
	var h := size.y
	_block(Vector3.ZERO, size - Vector3(.16, 0, .3), Color("7d696a"), .16)
	_block(Vector3.DOWN * (h * .5 - .35), Vector3(size.x, .7, size.z), Color("5b4a50"), .1)
	_block(Vector3.UP * (h * .5 - .2), Vector3(size.x, .4, size.z - .1), Color("8f7a78"), .1)
	var bars := maxi(3, roundi(size.x / 1.3))
	for side: int in [-1, 1]:
		for i in bars:
			# Doors, tables and road signs nailed over the concrete.
			var x := (i + .5 - bars * .5) * size.x / bars
			var tall := h * (.35 + .4 * _pick(i + side * 7))
			_block(Vector3(x, (_pick(i + 31) - .5) * (h - tall) * .7, side * (size.z * .5 - .09)), Vector3(size.x / bars - .1, tall, .16),
				[Color("a8533f"), Color("8a6a4f"), Color("c9b8a4"), Color("5f6f7c")][int(_pick(i * 3 + side) * 4)], .04)
		_block(Vector3(0, h * .16, side * (size.z * .5 - .02)), Vector3(size.x - .5, .22, .08), Color("4a3a3e"), .03)
	_bake(key)

# Somebody's whole home, out on the pavement.
func belongings(frame: Transform3D, size: Vector3) -> void:
	var key := "belongings_%s" % size
	if not _place(key, frame):
		return
	var rows := maxi(1, roundi(size.y / 1.7))
	var tall := size.y / rows
	var tint: Array[Color] = [Color("a9825e"), Color("927054"), Color("b9966c"), Color("6a4f63"), Color("5a6d8c")]
	_block(Vector3.ZERO, size - Vector3(.3, .12, .3), Color("3c3350"), .05)
	for row in rows:
		var across := maxi(2, roundi(size.x / 2.1) + (row % 2))
		var wide := size.x / across
		for i in across:
			var n := row * 17 + i
			var at := Vector3((i + .5 - across * .5) * wide, (row + .5) * tall - size.y * .5, 0)
			var deep := size.z - _pick(n) * .3
			_block(at, Vector3(wide - .06, tall - .05, deep), tint[int(_pick(n + 5) * 5)], .07)
			for side: int in [-1, 1]:
				if _pick(n + 9) < .6:
					_block(at + Vector3(0, 0, side * deep * .5), Vector3(.24, tall - .12, .04), Color("d8c7a4"), .01)
				else:
					# Drawers
					for y: float in [-.24, .24]:
						_block(at + Vector3(0, y * tall, side * deep * .5), Vector3(wide * .7, tall * .34, .07), Color("7a5a48"), .03)
						_block(at + Vector3(0, y * tall, side * (deep * .5 + .04)), Vector3(.3, .1, .06), Color("c79a5c"), .02)
	_bake(key)

func deck(body: StaticBody3D, width: float, depth: float, paving: ShaderMaterial, shallow := false) -> MeshInstance3D:
	var size := Vector3(width, 2, depth)
	Kit.hull(body, Vector3.DOWN, size)
	var surface := Kit.box(body, Vector3.DOWN, size, Kit.PEARL)
	surface.material_override = paving
	surface.set_instance_shader_parameter("deck_half", Vector2(width, depth) * .5)
	_deck_shell(body, width, depth, shallow)
	return surface

func _deck_shell(body: StaticBody3D, width: float, depth: float, shallow: bool) -> void:
	var key := "deck_%s_%s_%s" % [width, depth, shallow]
	if not _place(key, body.transform):
		return
	if shallow:
		_block(Vector3.DOWN * 2.4, Vector3(width - .4, .95, depth - .4), INK, .12)
	else:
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
			if not shallow:
				_block(Vector3(side * (edge - .62), -2.53, z), Vector3(.32, 1.4, .86), SHALE, .078)
		# The same segmented fascia wraps both ends at every elevation.
		# Keep it below the playing surface so flush deck joins stay clear.
		var lip := side * depth * .5
		var bays := maxi(1, roundi(width / 4.0))
		var span := (width - .16) / bays
		for j in bays:
			var x := (j + .5 - bays * .5) * span
			_block(Vector3(x, -.56, lip), Vector3(span - .09, 1.03, DECK_END_PANEL_DEPTH), IVORY, .071)
			_block(Vector3(x, -1.52, lip), Vector3(span - .18, .62, .13), SHALE, .05)
			if j == 0 or j == bays - 1:
				_block(Vector3(x, -.55, lip + side * DECK_END_PANEL_DEPTH * .5), Vector3(1.58, .49, .09), INK, .038)
				for s: int in [-1, 1]:
					_block(Vector3(x + s * .33, -.55, lip + side * .14), Vector3(.53, .19, .055), AMBER, .02)
		if shallow:
			continue
		for j in int(width / 2):
			var x := -width * .5 + 1.3 + j * 2
			var fin := Vector3(x, -3.2, side * (depth * .5 - 1.2))
			var height := 2.8 + sin(j * 3.5)
			_block(fin, Vector3(1.1, height, 1.3), SHALE, .098)
			_block(fin + Vector3.DOWN * (height * .5 - .29), Vector3(1.13, .13, 1.33), BRASS, .039)
	_bake(key)
