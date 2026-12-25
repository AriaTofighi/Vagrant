extends RefCounted

# A low-poly model for every upgrade, shown on its card by ui/upgrade_picture.gd.
# The small icons in ui/glyphs.gd use the same idea in fewer strokes.
#
# Models are flat-shaded and stand on the floor at y = FLOOR, facing +z, inside
# about 1.6 either side and 1 up. Each uses only these paints, so the family's
# color behind it is the only color on the card:
#   PAPER  the subject          INK   dark parts and machines
#   LIGHT  a pale family tint   DEEP  a dark family tint
#   GLOW   lit from inside      GHOST see-through, for glass, ice and trails
enum { PAPER, INK, LIGHT, DEEP, GLOW, GHOST }
const FLOOR := -0.9
const LIT := 0
const BRIGHT := 1
const CLEAR := 2

static var _made: Dictionary[String, ArrayMesh] = {}
static var _paints: Dictionary[int, StandardMaterial3D] = {}

var _tint: Color
var _points: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
var _normals: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array(), PackedVector3Array()]
var _colors: Array[PackedColorArray] = [PackedColorArray(), PackedColorArray(), PackedColorArray()]

# The model of one upgrade, or null if it has none.
static func mesh(id: String, tint: Color) -> ArrayMesh:
	if not _made.has(id):
		var art := new()
		art._tint = tint
		if not art._model(id):
			return null
		_made[id] = art._finish()
	return _made[id]

func _finish() -> ArrayMesh:
	var made := ArrayMesh.new()
	for layer in 3:
		if _points[layer].is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points[layer]
		arrays[Mesh.ARRAY_NORMAL] = _normals[layer]
		arrays[Mesh.ARRAY_COLOR] = _colors[layer]
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if _paints.has(layer):
			made.surface_set_material(made.get_surface_count() - 1, _paints[layer])
			continue
		var paint := StandardMaterial3D.new()
		_paints[layer] = paint
		paint.vertex_color_use_as_albedo = true
		paint.vertex_color_is_srgb = true
		paint.roughness = 1.0
		paint.metallic_specular = 0.0
		if layer == BRIGHT:
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if layer == CLEAR:
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		made.surface_set_material(made.get_surface_count() - 1, paint)
	return made

func _color(paint: int) -> Color:
	match paint:
		PAPER: return Color("f6f1e4")
		INK: return Color("232a3a")
		LIGHT: return _tint.lerp(Color.WHITE, 0.45)
		DEEP: return _tint.lerp(Color("10182a"), 0.62)
		GLOW: return Color("fffdf2")
	return Color(1, 1, 1, 0.3)

# --- Shapes ----------------------------------------------------------------

# One flat triangle. out is any direction that leaves the surface.
func _tri(paint: int, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.is_zero_approx():
		return
	# Godot draws the side whose corners run clockwise.
	if normal.dot(out) < 0.0:
		normal = -normal
	else:
		var swap := b
		b = c
		c = swap
	var layer := BRIGHT if paint == GLOW else (CLEAR if paint == GHOST else LIT)
	_points[layer].append_array([a, b, c])
	_normals[layer].append_array([normal, normal, normal])
	var color := _color(paint)
	_colors[layer].append_array([color, color, color])

func _quad(paint: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	_tri(paint, a, b, c, out)
	_tri(paint, a, c, d, out)

static func _turned(turn: Vector3) -> Basis:
	return Basis.from_euler(turn * (PI / 180.0))

func box(paint: int, at: Vector3, size: Vector3, turn := Vector3.ZERO) -> void:
	var frame := Transform3D(_turned(turn), at)
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = 1.0
			var half := size * 0.5
			_quad(paint, frame * ((n - u - v) * half), frame * ((n + u - v) * half), frame * ((n + u + v) * half), frame * ((n - u + v) * half), frame.basis * n)

# A column from a to b. A second radius of 0 makes a cone.
func rod(paint: int, a: Vector3, b: Vector3, foot: float, top := -1.0, sides := 8) -> void:
	if top < 0.0:
		top = foot
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.BACK if absf(axis.z) < 0.9 else Vector3.UP).normalized()
	var v := axis.cross(u)
	for i in sides:
		var p := u * cos(TAU * i / sides) + v * sin(TAU * i / sides)
		var q := u * cos(TAU * (i + 1) / sides) + v * sin(TAU * (i + 1) / sides)
		var out := p + q + axis * (foot - top)
		_quad(paint, a + p * foot, a + q * foot, b + q * top, b + p * top, out)
		_tri(paint, a, a + p * foot, a + q * foot, -axis)
		_tri(paint, b, b + p * top, b + q * top, axis)

# A ball of 80 faces, or 20 when it is rough.
func ball(paint: int, at: Vector3, radius: float, rough := false, squash := Vector3.ONE) -> void:
	var g := (1.0 + sqrt(5.0)) / 2.0
	var c: Array[Vector3] = [Vector3(-1, g, 0), Vector3(1, g, 0), Vector3(-1, -g, 0), Vector3(1, -g, 0), Vector3(0, -1, g), Vector3(0, 1, g),
		Vector3(0, -1, -g), Vector3(0, 1, -g), Vector3(g, 0, -1), Vector3(g, 0, 1), Vector3(-g, 0, -1), Vector3(-g, 0, 1)]
	const FACES := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	for i in range(0, FACES.size(), 3):
		var p := c[FACES[i]].normalized()
		var q := c[FACES[i + 1]].normalized()
		var r := c[FACES[i + 2]].normalized()
		var faces := [[p, q, r]]
		if not rough:
			var pq := (p + q).normalized()
			var qr := (q + r).normalized()
			var rp := (r + p).normalized()
			faces = [[p, pq, rp], [q, qr, pq], [r, rp, qr], [pq, qr, rp]]
		for face: Array in faces:
			_tri(paint, at + face[0] * squash * radius, at + face[1] * squash * radius, at + face[2] * squash * radius, face[0] + face[1] + face[2])

# A ring that faces the camera until it is turned. from and to are in degrees.
func ring(paint: int, at: Vector3, radius: float, thick: float, turn := Vector3.ZERO, from := 0.0, to := 360.0) -> void:
	var frame := Transform3D(_turned(turn), at)
	var steps := maxi(3, roundi((to - from) / 24.0))
	for i in steps:
		var a := deg_to_rad(lerpf(from, to, float(i) / steps))
		var b := deg_to_rad(lerpf(from, to, float(i + 1) / steps))
		var p := Vector3(cos(a), sin(a), 0)
		var q := Vector3(cos(b), sin(b), 0)
		for side in 4:
			var s := Vector2.from_angle(TAU * side / 4.0 + PI / 4.0) * thick
			var t := Vector2.from_angle(TAU * (side + 1) / 4.0 + PI / 4.0) * thick
			var middle := (s + t) * 0.5
			_quad(paint, frame * (p * (radius + s.x) + Vector3(0, 0, s.y)), frame * (q * (radius + s.x) + Vector3(0, 0, s.y)),
				frame * (q * (radius + t.x) + Vector3(0, 0, t.y)), frame * (p * (radius + t.x) + Vector3(0, 0, t.y)),
				frame.basis * ((p + q) * middle.x + Vector3(0, 0, middle.y * 2.0)))
		if to - from < 360.0:
			for end: Array in [[p, a, i == 0, -1.0], [q, b, i == steps - 1, 1.0]]:
				if end[2]:
					var corners: Array[Vector3] = []
					for side in 4:
						var s := Vector2.from_angle(TAU * side / 4.0 + PI / 4.0) * thick
						corners.append(frame * (end[0] * (radius + s.x) + Vector3(0, 0, s.y)))
					_quad(paint, corners[0], corners[1], corners[2], corners[3], frame.basis * Vector3(-sin(end[1]), cos(end[1]), 0) * end[3])

# A flat outline with depth, facing the camera until it is turned.
func cut(paint: int, at: Vector3, depth: float, outline: Array, scale := 1.0, turn := Vector3.ZERO) -> void:
	var frame := Transform3D(_turned(turn), at)
	var flat := PackedVector2Array()
	for i in range(0, outline.size(), 2):
		flat.append(Vector2(outline[i], outline[i + 1]) * scale)
	if Geometry2D.is_polygon_clockwise(flat):
		flat.reverse()
	var front := Vector3(0, 0, depth * 0.5)
	var parts := Geometry2D.triangulate_polygon(flat)
	for i in range(0, parts.size(), 3):
		var a := Vector3(flat[parts[i]].x, flat[parts[i]].y, 0)
		var b := Vector3(flat[parts[i + 1]].x, flat[parts[i + 1]].y, 0)
		var c := Vector3(flat[parts[i + 2]].x, flat[parts[i + 2]].y, 0)
		_tri(paint, frame * (a + front), frame * (b + front), frame * (c + front), frame.basis.z)
		_tri(paint, frame * (a - front), frame * (b - front), frame * (c - front), -frame.basis.z)
	for i in flat.size():
		var a := Vector3(flat[i].x, flat[i].y, 0)
		var next := flat[(i + 1) % flat.size()]
		var b := Vector3(next.x, next.y, 0)
		# Counter-clockwise, so the outside is on the right of each edge.
		_quad(paint, frame * (a - front), frame * (b - front), frame * (b + front), frame * (a + front), frame.basis * Vector3(b.y - a.y, a.x - b.x, 0))

# --- Pieces that several models share ----------------------------------------

const BOLT := [0.2, 1, -0.5, -0.12, -0.06, -0.12, -0.24, -1, 0.5, 0.22, 0.08, 0.22, 0.42, 1]
const SHIELD := [0, 1, 0.8, 0.72, 0.72, -0.2, 0, -1, -0.72, -0.2, -0.8, 0.72]
const HEART := [0, -0.95, -0.92, 0.0, -0.95, 0.45, -0.62, 0.8, -0.25, 0.78, 0, 0.48, 0.25, 0.78, 0.62, 0.8, 0.95, 0.45, 0.92, 0.0]
const CROSS := [-0.33, 1, 0.33, 1, 0.33, 0.33, 1, 0.33, 1, -0.33, 0.33, -0.33, 0.33, -1, -0.33, -1, -0.33, -0.33, -1, -0.33, -1, 0.33, -0.33, 0.33]
const CHEVRON := [-0.55, 0.8, 0.0, 0.8, 0.6, 0, 0.0, -0.8, -0.55, -0.8, 0.05, 0]
const FLAME := [0.05, 1, 0.42, 0.42, 0.62, -0.2, 0.42, -0.72, 0, -0.95, -0.42, -0.72, -0.62, -0.15, -0.42, 0.35, -0.2, 0.05]
const HEAD := [0, 0.5, 0.5, -0.4, -0.5, -0.4]

# A round: case, band and point. at is its middle and turn 0 points right.
func bullet(at: Vector3, scale: float, turn := 0.0, shell := PAPER, tip := INK) -> void:
	var way := Vector3(cos(deg_to_rad(turn)), sin(deg_to_rad(turn)), 0) * scale
	rod(shell, at - way * 0.6, at + way * 0.12, 0.25 * scale)
	rod(tip, at + way * 0.12, at + way * 0.36, 0.25 * scale, 0.19 * scale)
	rod(tip, at + way * 0.36, at + way * 0.68, 0.19 * scale, 0.0)
	rod(tip, at - way * 0.7, at - way * 0.6, 0.29 * scale)

func trail(at: Vector3, length: float, thick := 0.05, paint := GHOST) -> void:
	rod(paint, at, at + Vector3(-length, 0, 0), thick, 0.0, 6)

func arrow(paint: int, a: Vector3, b: Vector3, thick: float) -> void:
	var way := (b - a).normalized()
	rod(paint, a, b - way * thick * 3.4, thick, thick, 6)
	rod(paint, b - way * thick * 3.6, b, thick * 2.5, 0.0, 6)

# A small machine that stands on four legs, with one eye.
func bot(at: Vector3, scale: float, paint := INK, turn := 0.0) -> void:
	var facing := Basis(Vector3.UP, deg_to_rad(turn))
	rod(paint, at + Vector3(0, 0.34, 0) * scale, at + Vector3(0, 0.62, 0) * scale, 0.42 * scale, 0.5 * scale, 6)
	rod(paint, at + Vector3(0, 0.62, 0) * scale, at + Vector3(0, 0.9, 0) * scale, 0.5 * scale, 0.22 * scale, 6)
	for side: Vector3 in [Vector3(1, 0, 0.7), Vector3(-1, 0, 0.7), Vector3(1, 0, -0.7), Vector3(-1, 0, -0.7)]:
		var knee := facing * (side * 0.62) + Vector3(0, 0.5, 0)
		rod(paint, at + (facing * (side * 0.3) + Vector3(0, 0.45, 0)) * scale, at + knee * scale, 0.07 * scale, 0.07 * scale, 5)
		rod(paint, at + knee * scale, at + facing * (side * 0.78) * scale, 0.07 * scale, 0.02, 5)
	if paint != GHOST:
		ball(GLOW, at + (facing * Vector3(0, 0, 0.44) + Vector3(0, 0.6, 0)) * scale, 0.13 * scale, true)

func magazine(at: Vector3, scale: float, turn := 0.0, paint := PAPER, rounds := true) -> void:
	var tilt := _turned(Vector3(0, 0, turn))
	box(paint, at, Vector3(0.62, 1.2, 0.36) * scale, Vector3(0, 0, turn))
	box(DEEP, at + tilt * Vector3(0, -0.62, 0) * scale, Vector3(0.72, 0.12, 0.44) * scale, Vector3(0, 0, turn))
	for i in 3:
		box(DEEP, at + tilt * Vector3(0, 0.28 - i * 0.28, 0.185) * scale, Vector3(0.38, 0.09, 0.03) * scale, Vector3(0, 0, turn))
	if rounds:
		bullet(at + tilt * Vector3(0.02, 0.72, 0) * scale, 0.5 * scale, turn, LIGHT)

func boot(at: Vector3, scale: float, paint := PAPER, turn := 0.0) -> void:
	var tilt := Vector3(0, 0, turn)
	cut(paint, at, 0.5 * scale, [-0.5, 0.95, 0.16, 0.95, 0.2, 0.1, 0.72, -0.14, 0.86, -0.42, 0.86, -0.56, -0.56, -0.56, -0.56, 0.0], scale, tilt)
	cut(INK, at, 0.58 * scale, [-0.62, -0.54, 0.92, -0.54, 0.92, -0.74, 0.0, -0.74, -0.04, -0.68, -0.18, -0.68, -0.22, -0.78, -0.62, -0.78], scale, tilt)
	cut(DEEP, at, 0.58 * scale, [-0.56, 0.98, 0.22, 0.98, 0.22, 0.78, -0.56, 0.78], scale, tilt)
	for i in 3:
		cut(INK, at, 0.54 * scale, [-0.02, 0.6 - i * 0.2, 0.21, 0.6 - i * 0.2, 0.21, 0.53 - i * 0.2, -0.02, 0.53 - i * 0.2], scale, tilt)

# Spikes in every direction around a hot middle.
func burst(at: Vector3, scale: float, paint := PAPER, core := GLOW, spikes := 14) -> void:
	ball(core, at, 0.36 * scale, true)
	for i in spikes:
		var y := 1.0 - 2.0 * (i + 0.5) / spikes
		var way := Vector3(cos(i * 2.39996) * sqrt(1.0 - y * y), y, sin(i * 2.39996) * sqrt(1.0 - y * y))
		rod(paint, at + way * 0.2 * scale, at + way * scale * (1.0 if i % 2 else 0.72), 0.17 * scale, 0.0, 4)

func rocks(at: Vector3, spread: float, count: int, paint := DEEP) -> void:
	for i in count:
		var way := Vector3(cos(TAU * i / count + 0.3), 0, sin(TAU * i / count + 0.3))
		ball(paint, at + way * spread * (1.0 + 0.18 * (i % 3)) + Vector3.UP * 0.07, 0.1 + 0.045 * (i % 3), true)

func gear(paint: int, at: Vector3, radius: float, teeth: int, turn: float, depth := 0.26) -> void:
	var outline := []
	for i in teeth * 4:
		var p := Vector2.from_angle(TAU * (i + 0.5) / (teeth * 4) + deg_to_rad(turn)) * radius * (1.0 if i % 4 < 2 else 0.78)
		outline.append_array([p.x, p.y])
	cut(paint, at, depth, outline)
	rod(DEEP, at + Vector3(0, 0, depth * 0.5), at + Vector3(0, 0, depth * 0.5 + 0.03), radius * 0.46, radius * 0.46, 10)
	rod(PAPER, at + Vector3(0, 0, depth * 0.5), at + Vector3(0, 0, depth * 0.5 + 0.08), radius * 0.2, radius * 0.2, 8)

func dial(at: Vector3, radius: float, hand: float) -> void:
	rod(INK, at + Vector3(0, 0, -0.14), at + Vector3(0, 0, 0.1), radius, radius, 14)
	rod(PAPER, at + Vector3(0, 0, 0.1), at + Vector3(0, 0, 0.14), radius * 0.84, radius * 0.84, 14)
	for i in 4:
		var way := Vector3(cos(TAU * i / 4), sin(TAU * i / 4), 0)
		rod(DEEP, at + way * radius * 0.6 + Vector3(0, 0, 0.16), at + way * radius * 0.74 + Vector3(0, 0, 0.16), 0.03, 0.03, 4)
	var way := Vector3(cos(deg_to_rad(hand)), sin(deg_to_rad(hand)), 0)
	rod(INK, at + Vector3(0, 0, 0.18), at + way * radius * 0.62 + Vector3(0, 0, 0.18), 0.05, 0.02, 4)
	rod(INK, at + Vector3(0, 0, 0.12), at + Vector3(0, 0, 0.24), 0.09, 0.09, 8)

# --- One model for each upgrade ------------------------------------------------

func _model(id: String) -> bool:
	match id:
		# Weapon
		"rapid_fire":
			for i in 3:
				var at := Vector3(-0.35 + i * 0.42, 0.52 - i * 0.5, 0.3 * i)
				bullet(at, 0.72)
				trail(at + Vector3(-0.55, 0.1, 0), 0.85)
				trail(at + Vector3(-0.55, -0.1, 0), 0.6)
		"high_caliber":
			bullet(Vector3(-0.28, 0.02, 0), 1.32, 90)
			cut(GLOW, Vector3(0.55, 0.05, 0.25), 0.14, BOLT, 0.72, Vector3(0, 0, -8))
		"penetration":
			for i in 3:
				box([DEEP, LIGHT, DEEP][i], Vector3(-0.62 + i * 0.52, -0.06, 0), Vector3(0.12, 1.55, 1.1))
			rod(PAPER, Vector3(-1.5, 0, 0), Vector3(1.0, 0, 0), 0.13)
			rod(PAPER, Vector3(0.95, 0, 0), Vector3(1.5, 0, 0), 0.27, 0.0)
		"bank_shot":
			box(DEEP, Vector3(-1.1, -0.2, -0.2), Vector3(0.16, 1.4, 1.0))
			bot(Vector3(1.05, FLOOR, 0), 0.8)
			rod(PAPER, Vector3(0.75, 0.95, 0), Vector3(-1.0, 0.25, 0), 0.055, 0.055, 6)
			arrow(PAPER, Vector3(-1.0, 0.25, 0), Vector3(0.62, -0.32, 0.1), 0.055)
			burst(Vector3(-0.98, 0.25, 0), 0.32)
		"multithreading":
			bullet(Vector3(0.15, 0.0, 0.25), 0.92)
			bullet(Vector3(-0.1, 0.62, -0.2), 0.8, 0, GHOST, GHOST)
			bullet(Vector3(-0.1, -0.58, -0.1), 0.8, 0, GHOST, GHOST)
			for y: float in [0.62, 0.0, -0.58]:
				trail(Vector3(-0.75, y, 0), 0.7, 0.07)
		"accelerator":
			for i in 4:
				ring(LIGHT if i % 2 else PAPER, Vector3(-1.15 + i * 0.6, 0, 0), 0.36 + i * 0.13, 0.075, Vector3(0, 72, 0))
			bullet(Vector3(1.05, 0, 0.1), 0.85)
			trail(Vector3(0.45, 0, 0), 1.9, 0.09)
		"wall_tax":
			for z: float in [-0.17, 0.17]:
				rod(PAPER, Vector3(-1.6, 0.0, z), Vector3(-0.15, -0.05, z), 0.17)
				rod(INK, Vector3(-0.2, -0.05, z), Vector3(-0.13, -0.052, z), 0.12)
			box(DEEP, Vector3(-1.05, -0.27, 0), Vector3(0.7, 0.22, 0.32))
			burst(Vector3(0.12, -0.05, 0.05), 0.42)
			bot(Vector3(0.85, FLOOR, 0), 1.2, INK, -50)
		"feedback_loop":
			for i in 3:
				ring(PAPER, Vector3.ZERO, 0.72, 0.1, Vector3(0, 0, i * 120.0), 0, 82)
				var turn := i * 120.0 + 98.0
				cut(PAPER, Vector3(cos(deg_to_rad(turn)), sin(deg_to_rad(turn)), 0) * 0.72, 0.18, HEAD, 0.42, Vector3(0, 0, turn))
			ball(INK, Vector3.ZERO, 0.3)
		"critical_failure":
			bot(Vector3(0, FLOOR, 0), 1.45, INK, 18)
			ring(GHOST, Vector3(0, 0.62, 0), 0.62, 0.025, Vector3(72, 0, 0))
			for i in 4:
				var a := TAU * i / 4 + 0.5
				cut(PAPER, Vector3(cos(a) * 0.62, 0.62 + sin(a) * 0.16, sin(a) * -0.6), 0.09, [0, 1, 0.24, 0.24, 1, 0, 0.24, -0.24, 0, -1, -0.24, -0.24, -1, 0, -0.24, 0.24], 0.24)
		"compressed_magazine":
			box(INK, Vector3(0, 0.62, 0), Vector3(1.7, 0.2, 0.9))
			rod(LIGHT, Vector3(0, 0.7, 0), Vector3(0, 1.3, 0), 0.2)
			box(INK, Vector3(0, -0.8, 0), Vector3(1.7, 0.2, 0.9))
			box(PAPER, Vector3(0, -0.1, 0), Vector3(1.0, 1.24, 0.6))
			for i in 3:
				box(DEEP, Vector3(0, 0.22 - i * 0.3, 0.31), Vector3(0.68, 0.1, 0.04))
			for x: float in [-0.72, 0.72]:
				rod(DEEP, Vector3(x, -0.75, -0.2), Vector3(x, 1.05, -0.2), 0.06)
		"live_wire":
			rod(DEEP, Vector3(0, FLOOR, 0), Vector3(0, -0.72, 0), 0.4, 0.34)
			for i in 4:
				rod(PAPER if i % 2 == 0 else LIGHT, Vector3(0, -0.72 + i * 0.22, 0), Vector3(0, -0.5 + i * 0.22, 0), 0.2, 0.15)
			ball(PAPER, Vector3(0, 0.42, 0), 0.34)
			for side: float in [-1.0, 1.0]:
				bot(Vector3(side * 1.18, FLOOR, 0), 0.72)
				var last := Vector3(side * 0.3, 0.42, 0)
				for next: Vector3 in [Vector3(side * 0.62, 0.5, 0.1), Vector3(side * 0.7, 0.12, 0.1), Vector3(side * 1.02, 0.14, 0.1), Vector3(side * 1.16, -0.24, 0.05)]:
					rod(GLOW, last, next, 0.045, 0.035, 4)
					last = next
		"hot_swap":
			magazine(Vector3(-0.62, 0.12, 0), 0.9, 10)
			magazine(Vector3(0.68, -0.22, -0.1), 0.9, -14, INK, false)
			arrow(LIGHT, Vector3(-1.35, -0.6, 0), Vector3(-1.35, 0.65, 0), 0.07)
			arrow(LIGHT, Vector3(1.42, 0.65, 0), Vector3(1.42, -0.6, 0), 0.07)
		"dead_center":
			for i in 4:
				rod([INK, PAPER, INK, PAPER][i], Vector3(0.1, 0, -0.3 + i * 0.05), Vector3(0.1, 0, -0.2 + i * 0.05), 0.9 - i * 0.22, 0.9 - i * 0.22, 16)
			rod(LIGHT, Vector3(0.1, 0, 0), Vector3(-0.55, 0.42, 1.0), 0.045, 0.045, 6)
			for turn: float in [0.0, 90.0]:
				cut(DEEP, Vector3(-0.5, 0.385, 0.92), 0.03, [-0.14, -0.2, 0.14, -0.2, 0.2, 0.2, -0.2, 0.2], 0.9, Vector3(-60, -20, turn))
		"paid_in_full":
			for i in 5:
				rod(PAPER if i % 2 else LIGHT, Vector3(-0.6 + (i % 3) * 0.03, FLOOR + i * 0.17, 0), Vector3(-0.6 + (i % 3) * 0.03, FLOOR + 0.15 + i * 0.17, 0), 0.46, 0.46, 12)
			bullet(Vector3(-0.58, 0.42, 0), 0.7, 90)
			for i in 2:
				rod(LIGHT if i else PAPER, Vector3(0.62, FLOOR + i * 0.17, 0.1), Vector3(0.62, FLOOR + 0.15 + i * 0.17, 0.1), 0.46, 0.46, 12)
			cut(PAPER, Vector3(0.66, 0.05, 0.1), 0.14, [-0.6, 0.05, -0.4, 0.28, -0.12, 0, 0.45, 0.6, 0.65, 0.4, -0.12, -0.4], 0.75)
		"personal_space":
			ring(PAPER, Vector3(0, FLOOR + 0.06, 0), 1.25, 0.06, Vector3(90, 0, 0))
			for i in 3:
				var at := Vector3(-0.55 + i * 0.55, 0, 0.2 if i == 1 else -0.1)
				var tall := 0.5 if i == 1 else 0.28
				rod(INK, at + Vector3(0, FLOOR, 0), at + Vector3(0, FLOOR + 0.3, 0), 0.25)
				rod(PAPER, at + Vector3(0, FLOOR + 0.3, 0), at + Vector3(0, tall - 0.12, 0), 0.22)
				rod(LIGHT, at + Vector3(0, tall - 0.12, 0), at + Vector3(0, tall, 0), 0.22, 0.14)
		"heating_bill":
			bot(Vector3(0, FLOOR, 0.1), 1.15)
			cut(PAPER, Vector3(0, 0.18, -0.25), 0.2, FLAME, 1.0)
			cut(LIGHT, Vector3(-0.62, 0.0, -0.1), 0.16, FLAME, 0.62)
			cut(LIGHT, Vector3(0.62, 0.05, -0.1), 0.16, FLAME, 0.68, Vector3(0, 180, 0))
			cut(GLOW, Vector3(0.02, 0.2, -0.12), 0.1, FLAME, 0.5)
		"forwarding":
			box(PAPER, Vector3(-0.2, -0.12, 0), Vector3(1.7, 1.15, 0.16))
			cut(LIGHT, Vector3(-0.2, 0.16, 0.1), 0.08, [-0.85, 0.3, 0.85, 0.3, 0, -0.42])
			arrow(INK, Vector3(-0.35, -0.42, 0.24), Vector3(1.6, 0.35, 0.24), 0.07)
			for i in 2:
				rod(GHOST, Vector3(-1.2, -0.05 - i * 0.3, 0), Vector3(-1.75, -0.05 - i * 0.3, 0), 0.05, 0.0)
		"late_fees":
			dial(Vector3(0, -0.05, 0), 0.85, 50)
			for i in 3:
				var way := Vector3(cos(2.5 - i * 0.5), sin(2.5 - i * 0.5), 0.5).normalized()
				var hit := Vector3(-0.28 + i * 0.24, 0.12 + i * 0.1, 0.12)
				rod(LIGHT, hit, hit + way * 0.8, 0.035, 0.035, 5)
				rod(DEEP, hit + way * 0.6, hit + way * 0.88, 0.1, 0.06, 3)
		"raise_the_roof":
			box(PAPER, Vector3(0, -0.56, 0), Vector3(1.3, 0.7, 0.9))
			box(INK, Vector3(0, -0.65, 0.46), Vector3(0.3, 0.5, 0.04))
			cut(INK, Vector3(0, 0.55, 0), 1.15, [-0.95, -0.12, 0, 0.42, 0.95, -0.12, 0.95, -0.28, 0, 0.24, -0.95, -0.28], 1.0, Vector3(0, 0, 9))
			rod(GLOW, Vector3(0, -0.22, 0), Vector3(0, 0.42, 0), 0.2, 0.42)
			for x: float in [-0.6, 0.6]:
				arrow(LIGHT, Vector3(x * 1.9, -0.5, 0), Vector3(x * 1.9, 0.4, 0), 0.06)
		"afterglow":
			for i in 3:
				var outline := []
				for k in 11:
					var p := Vector2.from_angle(TAU * k / 11) * (1.4 - i * 0.36) * (1.0 + 0.14 * sin(k * 2.7 + i))
					outline.append_array([p.x, p.y * 0.72])
				cut([DEEP, LIGHT, GLOW][i], Vector3(0, FLOOR + 0.06 + i * 0.07, 0), 0.08, outline, 1.0, Vector3(-90, 0, 0))
			for drop: Array in [[-0.6, -0.35, 0.17], [0.12, 0.12, 0.24], [0.62, -0.3, 0.13], [-0.25, 0.55, 0.11], [0.5, 0.62, 0.08]]:
				ball(PAPER, Vector3(drop[0], drop[1], 0), drop[2])
		# Exploit
		"amplification":
			rod(PAPER, Vector3(-0.7, -0.12, 0), Vector3(0.45, 0.15, 0.25), 0.18, 0.78, 10)
			rod(INK, Vector3(0.455, 0.151, 0.252), Vector3(0.47, 0.155, 0.255), 0.66, 0.66, 10)
			rod(DEEP, Vector3(-1.05, -0.2, -0.08), Vector3(-0.68, -0.115, 0), 0.24, 0.2)
			box(INK, Vector3(-0.72, -0.5, 0), Vector3(0.16, 0.6, 0.16), Vector3(0, 0, -14))
			for i in 2:
				ring(PAPER, Vector3(0.3, 0.12, 0.1), 0.95 + i * 0.32, 0.05, Vector3(0, 0, 8), -34, 34)
		"bandwidth":
			for side: float in [-1.0, 1.0]:
				rod(PAPER, Vector3(side * 0.42, FLOOR, 0.2), Vector3(0, 0.32, 0), 0.055, 0.04, 5)
				for i in 2:
					ring(PAPER if i == 0 else LIGHT, Vector3(0, 0.4, 0), 0.55 + i * 0.4, 0.06, Vector3(0, 0, 0 if side > 0 else 180), -42, 42)
			rod(PAPER, Vector3(0, FLOOR, -0.45), Vector3(0, 0.32, 0), 0.055, 0.04, 5)
			for y: float in [-0.55, -0.15]:
				var wide := 0.42 * (0.32 - y) / 1.22
				rod(INK, Vector3(-wide, y, 0.1), Vector3(wide, y, 0.1), 0.045, 0.045, 5)
			ball(INK, Vector3(0, 0.42, 0), 0.19)
		"quick_compile":
			dial(Vector3(0, -0.12, 0), 0.76, 62)
			rod(INK, Vector3(0, 0.6, 0), Vector3(0, 0.82, 0), 0.11)
			rod(PAPER, Vector3(0, 0.8, 0), Vector3(0, 0.96, 0), 0.2)
			rod(INK, Vector3(0.52, 0.46, 0), Vector3(0.66, 0.62, 0), 0.09)
			for i in 3:
				trail(Vector3(-0.85, 0.3 - i * 0.36, 0), 0.7 - 0.12 * i, 0.06)
		"persistence":
			rod(INK, Vector3(0, FLOOR, 0), Vector3(0, FLOOR + 0.16, 0), 0.62)
			rod(INK, Vector3(0, 0.78, 0), Vector3(0, 0.94, 0), 0.62)
			rod(GHOST, Vector3(0, FLOOR + 0.16, 0), Vector3(0, 0.02, 0), 0.5, 0.07)
			rod(GHOST, Vector3(0, 0.02, 0), Vector3(0, 0.78, 0), 0.07, 0.5)
			rod(PAPER, Vector3(0, FLOOR + 0.16, 0), Vector3(0, -0.4, 0), 0.4, 0.0)
			rod(PAPER, Vector3(0, 0.08, 0), Vector3(0, 0.48, 0), 0.03, 0.29)
			rod(GLOW, Vector3(0, -0.42, 0), Vector3(0, 0.1, 0), 0.025, 0.025, 4)
			for i in 3:
				var a := TAU * i / 3 + 0.5
				rod(LIGHT, Vector3(cos(a) * 0.52, FLOOR, sin(a) * 0.52), Vector3(cos(a) * 0.52, 0.85, sin(a) * 0.52), 0.05)
		"deep_freeze":
			bot(Vector3(0, FLOOR + 0.12, 0), 1.2, INK, 15)
			cut(GHOST, Vector3(0, -0.12, 0), 1.35, [-0.95, -0.78, 0.98, -0.78, 1.05, 0.4, 0.62, 0.95, -0.5, 1.0, -1.05, 0.5])
			for shard: Array in [[-1.2, 0.5, 0.2], [1.22, 0.62, 0.1], [0.75, 0.36, 0.75], [-0.72, 0.32, 0.8]]:
				rod(PAPER, Vector3(shard[0], FLOOR, shard[2]), Vector3(shard[0] * 1.1, FLOOR + shard[1], shard[2]), 0.16, 0.0, 5)
		"residual_energy":
			ring(PAPER, Vector3(0, FLOOR + 0.06, 0), 1.2, 0.07, Vector3(90, 0, 0))
			ring(LIGHT, Vector3(0, FLOOR + 0.05, 0), 0.8, 0.05, Vector3(90, 0, 0))
			rod(GHOST, Vector3(0, FLOOR, 0), Vector3(0, -0.15, 0), 1.2, 1.2, 14)
			cut(GLOW, Vector3(0, 0.05, 0), 0.16, BOLT, 0.86)
		"energy_harvest":
			rod(INK, Vector3(0, FLOOR, 0), Vector3(0, -0.45, 0), 0.34, 0.46)
			rod(PAPER, Vector3(0, -0.45, 0), Vector3(0, 0.1, 0), 0.05)
			for side: float in [-1.0, 1.0]:
				cut(LIGHT, Vector3(side * 0.34, -0.12, 0.05), 0.07, [-0.36, -0.12, 0.05, 0.16, 0.42, 0.1, 0.12, -0.14] if side > 0 else [0.36, -0.12, -0.05, 0.16, -0.42, 0.1, -0.12, -0.14])
			cut(PAPER, Vector3(0, 0.45, 0), 0.3, HEART, 0.55)
			for side: float in [-1.0, 1.0]:
				cut(PAPER, Vector3(side * 0.95, -0.3 + 0.12 * side, -0.1), 0.16, HEART, 0.24)
		"circuit_breaker":
			box(PAPER, Vector3(0, -0.72, 0), Vector3(2.0, 0.28, 0.8))
			for x: float in [-0.62, 0.62]:
				box(INK, Vector3(x, -0.42, 0), Vector3(0.24, 0.36, 0.5))
			box(LIGHT, Vector3(-0.17, 0.12, 0), Vector3(1.28, 0.13, 0.22), Vector3(0, 0, 52))
			rod(INK, Vector3(0.2, 0.62, 0), Vector3(0.5, 1.0, 0), 0.13)
			burst(Vector3(0.62, -0.12, 0), 0.3)
		"unstable_energy":
			burst(Vector3(0, 0.0, 0), 0.92, PAPER, GLOW, 20)
			ring(INK, Vector3(0, 0, 0), 1.0, 0.07, Vector3(66, 14, 0), 20, 160)
			ring(INK, Vector3(0.12, -0.1, 0), 1.0, 0.07, Vector3(66, 14, 0), 200, 330)
		"cache":
			box(PAPER, Vector3(0, -0.55, 0), Vector3(1.7, 0.7, 0.95))
			box(DEEP, Vector3(0, -0.2, 0), Vector3(1.5, 0.04, 0.76))
			for x: float in [-0.7, 0.7]:
				box(INK, Vector3(x, -0.55, 0), Vector3(0.14, 0.74, 1.0))
			box(LIGHT, Vector3(0, 0.12, -0.54), Vector3(1.7, 0.72, 0.12), Vector3(-18, 0, 0))
			for x: float in [-0.36, 0.36]:
				ball(GLOW, Vector3(x, 0.12, 0), 0.27)
				ring(INK, Vector3(x, 0.12, 0), 0.31, 0.035, Vector3(80, 0, 0))
		"power_surge":
			cut(GLOW, Vector3(0, 0.38, -0.1), 0.2, BOLT, 0.72)
			for i in 5:
				bullet(Vector3(-1.0 + i * 0.5, -0.5, 0.2), 0.52, 90, PAPER if i != 2 else LIGHT)
		"kill_switch":
			box(PAPER, Vector3(0, -0.66, 0), Vector3(1.6, 0.48, 1.1))
			for i in 4:
				box(INK, Vector3(-0.6 + i * 0.4, -0.66, 0.555), Vector3(0.14, 0.44, 0.02), Vector3(0, 0, -24))
			rod(INK, Vector3(0, -0.42, 0), Vector3(0, -0.28, 0), 0.52, 0.52, 12)
			rod(LIGHT, Vector3(0, -0.28, 0), Vector3(0, 0.0, 0), 0.42, 0.42, 12)
			rod(LIGHT, Vector3(0, 0.0, 0), Vector3(0, 0.12, 0), 0.42, 0.24, 12)
			arrow(PAPER, Vector3(0, 1.0, 0), Vector3(0, 0.26, 0), 0.09)
		# Movement
		"quick_step":
			cut(PAPER, Vector3(0, 0.02, 0), 0.07, [-0.85, -0.7, -0.62, -0.2, -0.35, 0.25, 0.05, 0.62, 0.55, 0.88, 0.98, 0.92, 0.95, 0.5, 0.72, 0.1, 0.5, 0.08, 0.46, -0.16, 0.18, -0.16, 0.1, -0.4, -0.3, -0.5])
			var last := Vector3(-1.25, -0.88, 0.06)
			for next: Vector3 in [Vector3(-0.6, -0.45, 0.06), Vector3(0.1, 0.18, 0.06), Vector3(0.75, 0.74, 0.06)]:
				rod(INK, last, next, 0.045, 0.03, 5)
				last = next
			for i in 2:
				rod(GHOST, Vector3(0.9, -0.35 - i * 0.28, 0), Vector3(1.4 - i * 0.2, -0.1 - i * 0.28, 0), 0.04, 0.0)
		"low_gravity":
			ball(PAPER, Vector3(0, -1.25, 0), 1.05)
			for crater: Array in [[-0.35, -0.42, 0.55, 0.14], [0.35, -0.38, 0.45, 0.1], [0.05, -0.6, 0.88, 0.12]]:
				ball(DEEP, Vector3(crater[0], crater[1], crater[2]), crater[3], true, Vector3(1, 0.5, 1))
			boot(Vector3(0.1, 0.45, 0), 0.5, PAPER, 8)
			for i in 5:
				var t := i / 4.0
				ball(GHOST, Vector3(-1.3 + t * 1.0, -0.55 + sin(t * 1.5) * 0.8, 0), 0.05 + 0.02 * i, true)
		"fast_recovery":
			boot(Vector3(0.45, -0.18, 0), 0.88)
			cut(LIGHT, Vector3(-0.55, 0, -0.1), 0.16, CHEVRON, 0.55)
			cut(GHOST, Vector3(-1.1, 0, -0.1), 0.16, CHEVRON, 0.55)
		"air_miles":
			var nose := Vector3(1.25, 0.5, 0.2)
			var tail := Vector3(-0.95, -0.05, 0)
			_tri(PAPER, nose, tail + Vector3(-0.1, 0.15, -0.95), tail, Vector3.UP)
			_tri(PAPER, nose, tail + Vector3(0.1, -0.1, 0.95), tail + Vector3(0, 0, 0.12), Vector3.UP)
			_tri(PAPER, nose, tail + Vector3(-0.1, 0.15, -0.95), tail, Vector3.DOWN)
			_tri(PAPER, nose, tail + Vector3(0.1, -0.1, 0.95), tail + Vector3(0, 0, 0.12), Vector3.DOWN)
			_tri(INK, nose, tail, tail + Vector3(0.25, -0.5, 0.06), Vector3.BACK)
			_tri(INK, nose, tail + Vector3(0, 0, 0.12), tail + Vector3(0.25, -0.5, 0.06), Vector3.BACK)
			for i in 3:
				trail(Vector3(-1.0, -0.2 + i * 0.22, -0.5 + i * 0.4), 0.7, 0.045)
		"momentum":
			cut(DEEP, Vector3(0, -0.55, 0), 1.1, [-1.5, 0.75, 1.5, -0.35, -1.5, -0.35])
			ball(PAPER, Vector3(0.25, 0.13, 0), 0.55, true)
			for i in 3:
				rod(GHOST, Vector3(-0.3 - i * 0.05, 0.25 + i * 0.2, 0), Vector3(-1.2 + i * 0.15, 0.58 + i * 0.2, 0), 0.06, 0.0)
		"tactical_reload":
			magazine(Vector3(0.35, 0.0, 0), 1.05, -16)
			for i in 4:
				trail(Vector3(-0.2 - i * 0.06, 0.55 - i * 0.36, 0), 1.1 - 0.12 * (i % 2), 0.08)
		"slipstream":
			ball(PAPER, Vector3(0, 0, 0), 0.4, false, Vector3(1.0, 0.8, 0.8))
			rod(PAPER, Vector3(-0.12, 0, 0), Vector3(-1.15, 0, 0), 0.31, 0.0)
			for side: float in [-1.0, 1.0]:
				for i in 2:
					var gap := 0.5 + i * 0.3
					var last := Vector3(1.5, side * (0.1 + i * 0.42), 0.1)
					for next: Vector3 in [Vector3(0.6, side * (gap - 0.12), 0.1), Vector3(0, side * gap, 0.1), Vector3(-0.6, side * (gap - 0.1), 0.1), Vector3(-1.5, side * (0.16 + i * 0.4), 0.1)]:
						rod(INK if i == 0 else LIGHT, last, next, 0.045, 0.045, 5)
						last = next
		"hard_landing":
			boot(Vector3(0, 0.12, 0.1), 0.82, PAPER, -10)
			ring(PAPER, Vector3(0, FLOOR + 0.05, 0), 1.2, 0.05, Vector3(90, 0, 0))
			for i in 9:
				var a := TAU * i / 9
				var way := Vector3(cos(a), 0, sin(a))
				rod(INK if i % 2 else DEEP, Vector3(0, FLOOR, 0) + way * 0.62, Vector3(0, FLOOR + 0.38 + 0.14 * (i % 3), 0) + way * 1.0, 0.15, 0.0, 4)
		"wall_runner":
			box(DEEP, Vector3(0.95, 0.05, 0), Vector3(0.5, 1.95, 1.2))
			for i in 3:
				box(LIGHT, Vector3(0.67, -0.55 + i * 0.6, 0), Vector3(0.08, 0.12, 0.9))
			boot(Vector3(0.12, 0.08, 0.15), 0.62, PAPER, 78)
			arrow(PAPER, Vector3(-0.95, -0.7, 0), Vector3(-0.95, 0.75, 0), 0.075)
		# Stat
		"reinforced_core":
			cut(PAPER, Vector3.ZERO, 0.42, HEART, 0.86)
			box(INK, Vector3(0, 0.1, 0), Vector3(1.85, 0.2, 0.52))
			box(INK, Vector3(0, -0.05, 0), Vector3(0.2, 1.55, 0.52))
			rod(LIGHT, Vector3(0, 0.1, 0.2), Vector3(0, 0.1, 0.36), 0.24, 0.24, 6)
			for x: float in [-0.7, 0.7]:
				rod(LIGHT, Vector3(x, 0.1, 0.2), Vector3(x, 0.1, 0.31), 0.06, 0.06, 6)
		"padding":
			for i in 3:
				cut([INK, LIGHT, PAPER][i], Vector3(-0.42 + i * 0.4, 0.02, -0.4 + i * 0.38), 0.14, SHIELD, 0.88, Vector3(0, -18, 0))
			for x: float in [-0.4, 0.4]:
				ball(INK, Vector3(0.38 + x, 0.38, 0.46 + x * 0.3), 0.07, true)
		"precision":
			rod(PAPER, Vector3(-0.75, 0.05, -0.3), Vector3(0.45, 0.05, 0.3), 0.26, 0.26, 10)
			rod(PAPER, Vector3(0.4, 0.05, 0.275), Vector3(0.85, 0.05, 0.5), 0.3, 0.46, 10)
			rod(INK, Vector3(0.855, 0.05, 0.503), Vector3(0.87, 0.05, 0.51), 0.38, 0.38, 10)
			rod(INK, Vector3(-1.1, 0.05, -0.475), Vector3(-0.72, 0.05, -0.285), 0.36, 0.3, 10)
			rod(DEEP, Vector3(-0.1, 0.25, 0), Vector3(-0.1, 0.5, 0), 0.15)
			for x: float in [-0.42, 0.22]:
				box(INK, Vector3(x, -0.36, x * 0.5 + 0.06), Vector3(0.16, 0.42, 0.3), Vector3(0, -27, 0))
			box(DEEP, Vector3(-0.1, -0.62, 0.0), Vector3(1.4, 0.14, 0.36), Vector3(0, -27, 0))
		"fatal_error":
			box(PAPER, Vector3(0, 0.12, 0), Vector3(1.65, 1.3, 0.9))
			box(INK, Vector3(0, 0.18, 0.455), Vector3(1.35, 0.98, 0.03))
			box(PAPER, Vector3(0, -0.62, 0), Vector3(0.6, 0.2, 0.5))
			box(DEEP, Vector3(0, -0.8, 0.05), Vector3(1.1, 0.16, 0.8))
			for turn: float in [-45.0, 45.0]:
				box(GLOW, Vector3(0, 0.18, 0.49), Vector3(0.95, 0.17, 0.05), Vector3(0, 0, turn))
		"regeneration":
			cut(PAPER, Vector3.ZERO, 0.34, CROSS, 0.52)
			ring(LIGHT, Vector3.ZERO, 0.88, 0.075, Vector3.ZERO, 100, 380)
			cut(LIGHT, Vector3(cos(deg_to_rad(32)), sin(deg_to_rad(32)), 0) * 0.88, 0.16, HEAD, 0.4, Vector3(0, 0, 32))
		"raw_power":
			rod(INK, Vector3(-1.35, 0, 0), Vector3(1.35, 0, 0), 0.09)
			for side: float in [-1.0, 1.0]:
				rod(PAPER, Vector3(side * 0.55, 0, 0), Vector3(side * 0.78, 0, 0), 0.82, 0.82, 12)
				rod(LIGHT, Vector3(side * 0.8, 0, 0), Vector3(side * 0.98, 0, 0), 0.6, 0.6, 12)
				rod(PAPER, Vector3(side * 1.0, 0, 0), Vector3(side * 1.14, 0, 0), 0.38, 0.38, 12)
		"efficiency":
			gear(PAPER, Vector3(-0.42, -0.16, 0), 0.72, 9, 0)
			gear(LIGHT, Vector3(0.7, 0.36, 0), 0.52, 7, 12)
		"fast_hands":
			box(PAPER, Vector3(-0.05, -0.18, 0), Vector3(0.82, 0.76, 0.3))
			for i in 4:
				box(PAPER, Vector3(-0.36 + i * 0.21, 0.48 + [0.0, 0.1, 0.08, -0.04][i], 0), Vector3(0.17, 0.62, 0.24))
			box(PAPER, Vector3(0.52, -0.02, 0.05), Vector3(0.2, 0.58, 0.24), Vector3(0, 0, -42))
			box(INK, Vector3(-0.05, -0.7, 0), Vector3(0.92, 0.32, 0.4))
			for i in 3:
				trail(Vector3(-0.65, 0.4 - i * 0.36, 0), 0.8 - i * 0.12, 0.07)
			ring(LIGHT, Vector3(-0.05, 0.0, 0), 1.12, 0.05, Vector3.ZERO, -45, 45)
		"vampirism":
			cut(INK, Vector3(0, 0.12, 0), 0.16, [0, -0.42, 0.22, -0.12, 0.5, -0.32, 0.68, 0.0, 1.02, -0.18, 1.5, 0.12, 1.1, 0.62, 0.5, 0.42, 0.2, 0.36, 0.17, 0.66, 0.05, 0.46, -0.05, 0.46, -0.17, 0.66, -0.2, 0.36, -0.5, 0.42, -1.1, 0.62, -1.5, 0.12, -1.02, -0.18, -0.68, 0.0, -0.5, -0.32, -0.22, -0.12])
			for x: float in [-0.08, 0.08]:
				ball(GLOW, Vector3(x, 0.4, 0.1), 0.045, true)
			ball(PAPER, Vector3(0, -0.62, 0), 0.18)
			rod(PAPER, Vector3(0, -0.55, 0), Vector3(0, -0.28, 0), 0.155, 0.0)
		"expanded_memory":
			for i in 2:
				var at := Vector3(0.1 - i * 0.25, -0.18 + i * 0.35, 0.25 - i * 0.55)
				box(LIGHT if i else PAPER, at, Vector3(2.4, 0.78, 0.1))
				for k in 5:
					box(INK, at + Vector3(-0.92 + k * 0.46, 0.08, 0.07), Vector3(0.32, 0.42, 0.06))
				for k in 11:
					box(DEEP, at + Vector3(-1.05 + k * 0.21, -0.34, 0.06), Vector3(0.12, 0.13, 0.03))
		# Several of these join two kinds of upgrade.
		"kinetic_conversion":
			gear(PAPER, Vector3(-0.85, 0, 0), 0.66, 10, 0)
			arrow(LIGHT, Vector3(-0.08, 0, 0), Vector3(0.5, 0, 0), 0.08)
			bullet(Vector3(1.08, -0.08, 0), 1.0, 90)
		"interrupt":
			for x: float in [-0.36, 0.36]:
				box(PAPER, Vector3(x, 0, 0), Vector3(0.42, 1.5, 0.4))
			rod(INK, Vector3(-1.5, -0.42, 0.5), Vector3(1.05, 0.3, 0.35), 0.06, 0.06, 6)
			rod(INK, Vector3(1.02, 0.29, 0.352), Vector3(1.5, 0.43, 0.32), 0.17, 0.0, 6)
			burst(Vector3(0.36, 0.1, 0.36), 0.34)
		"cold_boot":
			boot(Vector3(-0.12, -0.12, 0), 0.92)
			for i in 5:
				var x := -0.75 + i * 0.38
				ball(GLOW, Vector3(x, -0.86, 0.35), 0.18 + 0.05 * (i % 2), true)
			for i in 3:
				box(PAPER, Vector3(1.05, 0.5, 0), Vector3(0.75, 0.08, 0.1), Vector3(0, 0, i * 60.0))
				box(PAPER, Vector3(-1.15, 0.2, -0.2), Vector3(0.42, 0.055, 0.07), Vector3(0, 0, i * 60.0))
		"last_stand":
			ball(DEEP, Vector3(0, -0.98, 0), 0.62, true, Vector3(1.7, 0.7, 1.0))
			rocks(Vector3(0, FLOOR, 0.2), 0.95, 6, INK)
			rod(INK, Vector3(-0.3, -0.75, 0), Vector3(-0.42, 0.98, 0), 0.05)
			cut(PAPER, Vector3(0.22, 0.52, 0), 0.07, [-0.62, 0.42, 0.1, 0.34, 0.75, 0.46, 0.55, 0.12, 0.78, -0.06, 0.4, -0.12, 0.45, -0.34, -0.02, -0.28, -0.57, -0.38])
			cut(INK, Vector3(-0.02, 0.56, 0.02), 0.08, SHIELD, 0.16)
		"thick_coat":
			rod(PAPER, Vector3(0, FLOOR, 0), Vector3(0, -0.76, 0), 0.42, 0.36)
			rod(PAPER, Vector3(0, -0.76, 0), Vector3(0, -0.42, 0), 0.1)
			rod(PAPER, Vector3(0, -0.42, 0), Vector3(0, 0.3, 0), 0.28, 0.66, 10)
			rod(GLOW, Vector3(0, 0.3, 0), Vector3(0, 0.38, 0), 0.62, 0.55, 10)
			for spill: Array in [[-0.66, 0.6], [0.7, 0.85], [0.28, 0.45]]:
				var z := 0.58 if absf(spill[0]) < 0.5 else 0.1
				rod(GLOW, Vector3(spill[0] * 0.94, 0.33, z), Vector3(spill[0], 0.33 - spill[1], z), 0.075, 0.1, 6)
			cut(INK, Vector3(-0.05, -0.02, 0.56), 0.08, CROSS, 0.2)
			ring(GHOST, Vector3(0, -0.1, 0), 1.05, 0.05)
		"heavy_computing":
			cut(INK, Vector3(0, -0.32, 0), 0.8, [-0.62, 0.55, 0.62, 0.55, 0.98, -0.58, -0.98, -0.58])
			ring(INK, Vector3(0, 0.42, 0), 0.32, 0.09, Vector3.ZERO, -20, 200)
			box(PAPER, Vector3(0, -0.32, 0.42), Vector3(0.7, 0.62, 0.08))
			box(DEEP, Vector3(0, -0.32, 0.48), Vector3(0.36, 0.32, 0.06))
			for i in 3:
				for side: float in [-1.0, 1.0]:
					box(PAPER, Vector3(side * 0.44, -0.52 + i * 0.2, 0.42), Vector3(0.2, 0.07, 0.06))
		"kinetic_battery":
			rod(INK, Vector3(-1.05, 0, 0), Vector3(-0.92, 0, 0), 0.5, 0.5, 10)
			rod(GHOST, Vector3(-0.92, 0, 0), Vector3(0.85, 0, 0), 0.48, 0.48, 10)
			for i in 3:
				rod(PAPER, Vector3(-0.84 + i * 0.44, 0, 0), Vector3(-0.5 + i * 0.44, 0, 0), 0.4, 0.4, 10)
			rod(INK, Vector3(0.85, 0, 0), Vector3(1.0, 0, 0), 0.5, 0.5, 10)
			rod(PAPER, Vector3(1.0, 0, 0), Vector3(1.18, 0, 0), 0.2, 0.2, 8)
			for i in 3:
				trail(Vector3(0.6 - i * 0.6, -0.72, 0.1), 0.5, 0.05)
		"clean_getaway":
			cut(PAPER, Vector3(0.18, 0.18, 0), 0.1, [-0.13, -0.5, 0.13, -0.5, 0.15, 0.62, 0.0, 0.98, -0.15, 0.62], 1.0, Vector3(0, 0, -42))
			box(INK, Vector3(-0.18, -0.21, 0), Vector3(0.62, 0.12, 0.2), Vector3(0, 0, -42))
			rod(INK, Vector3(-0.2, -0.24, 0), Vector3(-0.55, -0.62, 0), 0.07)
			ring(LIGHT, Vector3(-0.05, -0.12, -0.2), 1.0, 0.07, Vector3.ZERO, 95, 200)
			ring(GHOST, Vector3(-0.05, -0.12, -0.2), 1.0, 0.05, Vector3.ZERO, -85, 20)
			cut(LIGHT, Vector3(-0.02, 0.88, -0.2), 0.14, HEAD, 0.4, Vector3(0, 0, -88))
		"crossfire":
			bullet(Vector3(-0.95, -0.42, 0.1), 0.78, 24)
			bullet(Vector3(0.95, -0.42, 0.1), 0.78, 156, LIGHT)
			burst(Vector3(0, 0.12, 0), 0.62)
		"glass_cannon":
			rod(GHOST, Vector3(-0.75, -0.2, 0), Vector3(1.05, 0.5, 0), 0.42, 0.3, 10)
			rod(GHOST, Vector3(0.98, 0.47, 0), Vector3(1.15, 0.54, 0), 0.38, 0.38, 10)
			ball(GHOST, Vector3(-0.8, -0.22, 0), 0.36)
			ball(INK, Vector3(0.1, 0.13, 0), 0.24)
			for z: float in [-0.5, 0.5]:
				rod(PAPER, Vector3(-0.25, -0.42, z - 0.07), Vector3(-0.25, -0.42, z + 0.07), 0.48, 0.48, 12)
				rod(INK, Vector3(-0.25, -0.42, z - 0.1), Vector3(-0.25, -0.42, z + 0.1), 0.13, 0.13, 8)
			var last := Vector3(0.75, 0.68, 0.2)
			for next: Vector3 in [Vector3(0.62, 0.42, 0.34), Vector3(0.78, 0.32, 0.32), Vector3(0.66, 0.12, 0.28)]:
				rod(GLOW, last, next, 0.02, 0.02, 4)
				last = next
		"kinetic_plating":
			cut(INK, Vector3(0.2, 0, -0.08), 0.18, SHIELD, 0.95)
			cut(PAPER, Vector3(0.2, 0, 0.03), 0.16, SHIELD, 0.78)
			cut(INK, Vector3(0.2, 0.05, 0.16), 0.1, CHEVRON, 0.42)
			for i in 3:
				trail(Vector3(-0.62, 0.45 - i * 0.4, 0), 0.85 - i * 0.15, 0.07)
		"chain_reaction":
			for i in 3:
				var at := Vector3(-1.0 + i * 0.92, -0.5 + i * 0.04, 0.1)
				var size := 0.38 + i * 0.06
				if i < 2:
					ball(INK, at, size)
					rod(LIGHT, at + Vector3(0, size * 0.85, 0), at + Vector3(0, size * 1.2, 0), 0.12)
					ring(PAPER, at + Vector3(0.46, size * 1.15, 0), 0.44, 0.035, Vector3.ZERO, 12, 172)
				else:
					burst(at + Vector3(0.05, 0.3, 0), 0.8)
		"sonic_boom":
			rod(PAPER, Vector3(-0.35, 0, 0), Vector3(0.65, 0, 0), 0.2)
			rod(PAPER, Vector3(0.65, 0, 0), Vector3(1.35, 0, 0), 0.2, 0.0)
			cut(INK, Vector3(-0.1, 0, 0), 0.06, [-0.5, 0.62, -0.25, 0.62, 0.35, 0, -0.25, -0.62, -0.5, -0.62, -0.3, 0], 1.0, Vector3(90, 0, 0))
			cut(INK, Vector3(-0.1, 0.25, 0), 0.06, [-0.45, 0.36, -0.22, 0.36, 0.2, -0.1, -0.3, -0.1])
			rod(GHOST, Vector3(-0.75, 0, 0), Vector3(0.9, 0, 0), 0.95, 0.1, 14)
			ring(PAPER, Vector3(-0.75, 0, 0), 0.95, 0.05, Vector3(0, 90, 0))
		"aftershock":
			for side: float in [-1.0, 1.0]:
				cut(DEEP, Vector3(side * 0.82, FLOOR + 0.1, 0), 1.3, [-0.68, 0.14, 0.72, 0.14, 0.72, -0.1, -0.76, -0.1] if side > 0 else [0.68, 0.14, -0.72, 0.14, -0.72, -0.1, 0.76, -0.1], 1.0, Vector3(0, 0, side * -7))
			burst(Vector3(-0.42, 0.02, 0.1), 0.72)
			burst(Vector3(0.72, 0.12, -0.2), 0.72, GHOST, GHOST)
		"static_charge":
			rod(INK, Vector3(0, FLOOR, 0), Vector3(0, -0.6, 0), 0.52, 0.36)
			ball(GHOST, Vector3(0, 0.1, 0), 0.8)
			ball(PAPER, Vector3(0, 0.02, 0), 0.17)
			rod(INK, Vector3(0, -0.6, 0), Vector3(0, 0, 0), 0.06)
			for i in 6:
				var way := Vector3(cos(TAU * i / 6 + 0.3), sin(TAU * i / 6 + 0.3), 0.25)
				var bend := Vector3(-way.y, way.x, 0) * (0.12 if i % 2 else -0.12)
				var from := Vector3(0, 0.02, 0)
				rod(GLOW, from + way * 0.14, from + way * 0.36 + bend, 0.032, 0.028, 4)
				rod(GLOW, from + way * 0.36 + bend, from + way * 0.5 - bend * 0.5, 0.028, 0.024, 4)
				rod(GLOW, from + way * 0.5 - bend * 0.5, from + way * 0.74 + bend * 0.3, 0.024, 0.01, 4)
		_:
			return false
	return true
