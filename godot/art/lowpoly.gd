extends RefCounted

# Builds flat-shaded, few-sided shapes and joins them into a handful of meshes,
# so a whole Space is a few dozen draws. art/retro.gdshader paints the surface.
# Colour comes from the vertices, as it did on a machine with no memory for
# textures. Queue shapes with box(), prism() and strip(), then call flush() once
# for scenery or body() for something that moves.
const Retro = preload("res://art/retro.gdshader")
# What a surface looks like. The shader has one branch for each, in this order.
#   PLAIN    speckled paint
#   PANEL    two-metre plates with dark seams
#   RACK     rows of computer units with blinking lights, on upright faces
#   CIRCUIT  printed traces with a slow pulse of light in some of them
#   GRATE    a walkway of open bars
#   GLOW     its own light and nothing else
#   GRID     thin dark lines every four metres
enum { PLAIN, PANEL, RACK, CIRCUIT, GRATE, GLOW, GRID }
const CHUNK := 56.0

class Pile:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var kinds := PackedVector2Array()
	var spots := PackedVector2Array()
	var indices := PackedInt32Array()

var material := ShaderMaterial.new()
# How dark the foot of an upright face is. 1 leaves it alone.
var foot_shade := 0.72
var _piles: Dictionary[Vector3i, Pile] = {}
var _rng := RandomNumberGenerator.new()

func _init(seed_value := 1) -> void:
	material.shader = Retro
	_rng.seed = seed_value

# frame sits at the middle of the box.
func box(frame: Transform3D, size: Vector3, tint: Color, kind := PLAIN, glow := 0.0) -> void:
	var half := size * 0.5
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			# u and v span the face so that u x v points out of it.
			var up := Vector3.UP if axis != 1 else Vector3.FORWARD
			var u := up.cross(n)
			var middle := n * half[axis]
			var wide := absf(u.dot(half))
			var tall := absf(up.dot(half))
			_quad(frame, [middle - u * wide - up * tall, middle + u * wide - up * tall,
				middle + u * wide + up * tall, middle - u * wide + up * tall],
				Vector2(wide, tall) * 2.0, tint, kind, glow, axis != 1)

# A column with few sides. frame sits at the middle of its foot. A different top
# radius makes a cone or a funnel.
func prism(frame: Transform3D, foot: float, top: float, height: float, sides: int, tint: Color, kind := PLAIN, glow := 0.0) -> void:
	var width := 2.0 * foot * sin(PI / sides)
	for i in sides:
		var a := Vector3.BACK.rotated(Vector3.UP, TAU * i / sides)
		var b := Vector3.BACK.rotated(Vector3.UP, TAU * (i + 1) / sides)
		var rise := Vector3.UP * height
		_quad(frame, [a * foot, b * foot, b * top + rise, a * top + rise], Vector2(width, height), tint, kind, glow, true)
		if top > 0.0:
			_tri(frame, [rise, a * top + rise, b * top + rise], tint, kind, glow)
		if foot > 0.0:
			_tri(frame, [Vector3.ZERO, b * foot, a * foot], tint, kind, glow)

# A straight bar between two points.
func strip(from: Vector3, to: Vector3, width: float, tint: Color, kind := GLOW, glow := 1.0) -> void:
	var along := to - from
	if along.length() < 0.001:
		return
	var up := Vector3.RIGHT if absf(along.normalized().y) > 0.99 else Vector3.UP
	box(Transform3D(Basis.looking_at(along, up), (from + to) * 0.5), Vector3(width, width, along.length()), tint, kind, glow)

func _pile(at: Vector3) -> Pile:
	var key := Vector3i((at / CHUNK).floor())
	if not _piles.has(key):
		_piles[key] = Pile.new()
	return _piles[key]

func _quad(frame: Transform3D, corners: Array, span: Vector2, tint: Color, kind: int, glow: float, upright: bool) -> void:
	var pile := _pile(frame.origin)
	var first := pile.points.size()
	var normal: Vector3 = (frame.basis * (corners[1] - corners[0]).cross(corners[3] - corners[0])).normalized()
	var seed_here := _rng.randf()
	for i in 4:
		pile.points.append(frame * corners[i])
		pile.normals.append(normal)
		var shade := foot_shade if upright and i < 2 and kind != GLOW else 1.0
		pile.colors.append(Color(pow(maxf(0.0, tint.r * shade), 2.2), pow(maxf(0.0, tint.g * shade), 2.2), pow(maxf(0.0, tint.b * shade), 2.2), seed_here))
		pile.kinds.append(Vector2(kind, glow))
		pile.spots.append(Vector2(span.x if i in [1, 2] else 0.0, span.y if i > 1 else 0.0))
	# Godot draws the side whose corners run clockwise.
	pile.indices.append_array(PackedInt32Array([first, first + 2, first + 1, first, first + 3, first + 2]))

func _tri(frame: Transform3D, corners: Array, tint: Color, kind: int, glow: float) -> void:
	var pile := _pile(frame.origin)
	var first := pile.points.size()
	var normal: Vector3 = (frame.basis * (corners[1] - corners[0]).cross(corners[2] - corners[0])).normalized()
	var seed_here := _rng.randf()
	var linear := Color(pow(maxf(0.0, tint.r), 2.2), pow(maxf(0.0, tint.g), 2.2), pow(maxf(0.0, tint.b), 2.2), seed_here)
	for i in 3:
		pile.points.append(frame * corners[i])
		pile.normals.append(normal)
		pile.colors.append(linear)
		pile.kinds.append(Vector2(kind, glow))
		pile.spots.append(Vector2(corners[i].x, corners[i].z))
	pile.indices.append_array(PackedInt32Array([first, first + 2, first + 1]))

func is_empty() -> bool:
	return _piles.is_empty()

# One mesh for each part of the map, so what is behind the camera is skipped.
func flush(parent: Node3D, shadows := true) -> Array[MeshInstance3D]:
	var made: Array[MeshInstance3D] = []
	for key in _piles:
		made.append(_part(parent, _piles[key], shadows))
	_piles.clear()
	return made

# Everything queued, as a single mesh.
func body(parent: Node3D) -> MeshInstance3D:
	var all := Pile.new()
	for key in _piles:
		var pile := _piles[key]
		var first := all.points.size()
		all.points.append_array(pile.points)
		all.normals.append_array(pile.normals)
		all.colors.append_array(pile.colors)
		all.kinds.append_array(pile.kinds)
		all.spots.append_array(pile.spots)
		for index in pile.indices:
			all.indices.append(first + index)
	_piles.clear()
	return _part(parent, all, true)

func _part(parent: Node3D, pile: Pile, shadows: bool) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pile.points
	arrays[Mesh.ARRAY_NORMAL] = pile.normals
	arrays[Mesh.ARRAY_COLOR] = pile.colors
	arrays[Mesh.ARRAY_TEX_UV] = pile.kinds
	arrays[Mesh.ARRAY_TEX_UV2] = pile.spots
	arrays[Mesh.ARRAY_INDEX] = pile.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# On the mesh, so an overlay or an override can still go over it.
	mesh.surface_set_material(0, material)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	if not shadows:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part
