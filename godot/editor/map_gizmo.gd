extends Control

# The handles and lines drawn over the map, and what dragging them does. All of
# it is drawn flat on the screen, so it stays sharp and never hides in a wall.
const Pieces = preload("res://spaces/pieces.gd")
const MapMath = preload("res://editor/map_math.gd")
const MapWork = preload("res://editor/map_work.gd")
const MapView = preload("res://editor/map_view.gd")
const Pause = preload("res://ui/pause.gd")

enum Tool { SELECT, MOVE, TURN, SIZE, MEASURE }
const AXIS_TINTS: Array[Color] = [Color("ff6b5e"), Color("8ee06b"), Color("5aa9ff")]
const REACH := 96.0
const NEAR := 11.0
const DOT := 5.5

var camera: Camera3D
var work: MapWork
var view: MapView
var tool := Tool.SELECT
# Move and size along the piece's own sides instead of the map's.
var own_axes := false
# 0 lets things go anywhere.
var grid := 1.0
var angle := 15.0
var unit := 1.0
# A box being drawn on the screen to select with.
var frame := Rect2()
# Words next to the pointer while something is dragged.
var note := ""
# Points of the measuring tape.
var tape: Array[Vector3] = []
var tape_note := ""
# A piece waiting to be put down.
var ghost := {}
var quiet := false
var _drag := {}

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

# --- Where things are ----------------------------------------------------

func ray(mouse: Vector2) -> Array[Vector3]:
	return [camera.project_ray_origin(mouse), camera.project_ray_normal(mouse)]

func pivot() -> Vector3:
	var picked := work.selection()
	if picked.is_empty():
		return Vector3.ZERO
	return picked[0].at if picked.size() == 1 else MapMath.middle(picked)

func axes() -> Basis:
	var last := work.active()
	return Pieces.frame_of(last).basis if own_axes and not last.is_empty() else Basis.IDENTITY

# How long a handle has to be in metres to look the same at any distance.
func _length(at: Vector3) -> float:
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return REACH * unit * camera.size / size.y
	var away := maxf(0.5, (at - camera.global_position).dot(-camera.global_basis.z))
	return REACH * unit * away * tan(deg_to_rad(camera.fov * 0.5)) * 2.0 / size.y

# Every handle on show, as {name, at, axis, side}.
func handles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if work == null or work.chosen.is_empty() or not ghost.is_empty() or tool == Tool.MEASURE or quiet:
		return out
	var last := work.active()
	if work.chosen.size() == 1 and last.has("to"):
		out.append({"name": "at", "at": last.at})
		out.append({"name": "to", "at": last.to})
	var middle := pivot()
	var long := _length(middle)
	match tool:
		Tool.MOVE:
			var turn := axes()
			for axis in 3:
				out.append({"name": "axis", "axis": axis, "at": middle + turn[axis] * long})
			out.append({"name": "level", "at": middle + (turn.x + turn.z) * long * 0.3})
		Tool.TURN:
			out.append({"name": "turn", "at": middle})
		Tool.SIZE:
			if not last.is_empty() and Pieces.known(last) and not Pieces.spans(last):
				var box := Pieces.box_of(last)
				var place := Pieces.frame_of(last)
				for axis in 3:
					if Pieces.can_stretch(last, axis):
						for side: int in [-1, 1]:
							var face := box.get_center()
							face[axis] += side * box.size[axis] * 0.5
							out.append({"name": "face", "axis": axis, "side": side, "at": place * face})
	return out

# The handle under the pointer, or nothing.
func under(mouse: Vector2) -> Dictionary:
	var best := {}
	var nearest := NEAR * unit
	for handle in handles():
		if handle.name == "turn":
			var long := _length(handle.at)
			for i in 48:
				var a := _ring(handle.at, long, i)
				var b := _ring(handle.at, long, i + 1)
				if camera.is_position_behind(a) or camera.is_position_behind(b):
					continue
				var on := Geometry2D.get_closest_point_to_segment(mouse, camera.unproject_position(a), camera.unproject_position(b))
				if on.distance_to(mouse) < nearest:
					nearest = on.distance_to(mouse)
					best = handle
			continue
		if camera.is_position_behind(handle.at):
			continue
		var spot := camera.unproject_position(handle.at)
		var away := spot.distance_to(mouse)
		if handle.name == "axis" and not camera.is_position_behind(pivot()):
			# Anywhere along the arrow will do, but not where all three meet.
			var foot := camera.unproject_position(pivot())
			away = Geometry2D.get_closest_point_to_segment(mouse, foot.lerp(spot, 0.2), spot).distance_to(mouse)
		if away < nearest:
			nearest = away
			best = handle
	return best

static func _ring(at: Vector3, long: float, i: int) -> Vector3:
	return at + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 48.0) * long

# --- Dragging ------------------------------------------------------------

func dragging() -> bool:
	return not _drag.is_empty()

# Take hold of a handle from under().
func grab(handle: Dictionary, mouse: Vector2) -> void:
	_start(handle.name, handle.at, mouse)
	_drag.merge(handle, true)
	_drag.turn = axes()
	if handle.name == "face":
		_drag.turn = Pieces.frame_of(work.active()).basis
	if handle.name in ["axis", "level", "turn"]:
		_drag.hold = pivot()
	_drag.origin = _along(mouse) if handle.name in ["axis", "face"] else 0.0
	_drag.spot = _level(mouse, _drag.hold.y)

# Take hold of the selection itself, where the pointer touched it.
func grab_body(at: Vector3, mouse: Vector2, sort := "Move") -> void:
	_start("body", at, mouse, sort)
	_drag.spot = _level(mouse, at.y)

# Take hold of the face that was touched.
func grab_face(hit: Dictionary, mouse: Vector2) -> bool:
	var piece := work.shown(hit.each.id)
	var inward: Vector3 = Pieces.frame_of(piece).basis.inverse() * hit.normal
	var axis: int = inward.abs().max_axis_index()
	if not Pieces.can_stretch(piece, axis):
		return false
	_start("face", hit.at, mouse)
	_drag.axis = axis
	_drag.side = 1 if inward[axis] > 0.0 else -1
	_drag.turn = Pieces.frame_of(piece).basis
	_drag.like = piece
	_drag.origin = _along(mouse)
	return true

func _start(what: String, at: Vector3, mouse: Vector2, sort := "") -> void:
	work.begin(sort if sort != "" else {"axis": "Move", "level": "Move", "turn": "Turn", "face": "Size", "at": "Move an end", "to": "Move an end"}.get(what, "Move"))
	_drag = {"name": what, "hold": at, "mouse": mouse, "from": work.selection(), "like": work.active(), "turn": Basis.IDENTITY}

func drag(mouse: Vector2, up_down := false, stick := false) -> void:
	match _drag.name:
		"axis":
			var axis: int = _drag.axis
			var by := _along(mouse) - float(_drag.origin)
			if own_axes:
				_carry(_drag.turn[axis] * MapMath.rounded(by, grid))
			else:
				var way := Vector3.ZERO
				way[axis] = MapMath.rounded(_drag.like.at[axis] + by, grid) - _drag.like.at[axis]
				_carry(way)
		"level", "body":
			var way := Vector3.ZERO
			if up_down:
				way.y = MapMath.rounded(_drag.like.at.y + _height(mouse), grid) - _drag.like.at.y
			else:
				var spot: Variant = _level(mouse, _drag.hold.y)
				if spot == null or _drag.spot == null:
					return
				way = spot - _drag.spot
				for axis: int in [0, 2]:
					way[axis] = MapMath.rounded(_drag.like.at[axis] + way[axis], grid) - _drag.like.at[axis]
			_carry(way)
		"turn":
			var spot: Variant = _level(mouse, _drag.hold.y)
			if spot == null or _drag.spot == null:
				return
			var by := rad_to_deg(wrapf(_heading(spot - _drag.hold) - _heading(_drag.spot - _drag.hold), -PI, PI))
			by = MapMath.rounded(by, angle)
			for piece: Dictionary in _drag.from:
				work.put(MapMath.turned(piece, _drag.hold, by))
			note = "%s\u00b0" % _short(by)
		"face":
			var axis: int = _drag.axis
			var now := MapMath.extent(_drag.like, axis)
			var by := (_along(mouse) - float(_drag.origin))
			if Pieces.has_field(_drag.like, "radius") and axis != 1:
				by *= 2.0
			by = maxf(MapMath.rounded(now + by, grid), maxf(grid, 0.05)) - now
			for piece: Dictionary in _drag.from:
				if Pieces.known(piece) and Pieces.can_stretch(piece, axis):
					var half := 0.5 if Pieces.has_field(piece, "radius") and axis != 1 else 1.0
					work.put(Pieces.stretched(piece, axis, _drag.side, by * half))
			note = "%s   %s" % [["Width", "Height", "Depth"][axis], _short(now + by)]
		"at", "to":
			var end: String = _drag.name
			var piece: Dictionary = _drag.from[0].duplicate()
			var spot: Vector3 = piece[end]
			if stick:
				var line := ray(mouse)
				var hit := view.surface(line[0], line[1], {piece.id: true})
				if not hit.is_empty():
					spot = Vector3(MapMath.rounded(hit.at.x, grid), hit.at.y, MapMath.rounded(hit.at.z, grid))
			elif up_down:
				spot.y = MapMath.rounded(spot.y + _height(mouse), grid)
			else:
				var level: Variant = _level(mouse, spot.y)
				if level == null:
					return
				spot = Vector3(MapMath.rounded(level.x, grid), spot.y, MapMath.rounded(level.z, grid))
			piece[end] = spot
			work.put(piece)
			var way: Vector3 = piece.to - piece.at
			var flat := way.slide(Vector3.UP).length()
			note = "%s long   %s up   %s\u00b0" % [_short(way.length()), _short(way.y), _short(rad_to_deg(atan2(absf(way.y), flat)))]
	view.sync(true)
	work.changed.emit()

func release() -> void:
	_drag = {}
	note = ""
	work.finish()
	view.sync()

func cancel() -> void:
	_drag = {}
	note = ""
	work.drop()
	view.sync()

func _carry(by: Vector3) -> void:
	for piece: Dictionary in _drag.from:
		work.put(MapMath.moved(piece, by))
	var parts: Array[String] = []
	for axis in 3:
		if absf(by[axis]) > 0.0005:
			parts.append("%s %s%s" % [MapMath.AXES[axis], "+" if by[axis] > 0 else "", _short(by[axis])])
	note = "   ".join(parts)

static func _short(value: float) -> String:
	return String.num(snappedf(value, 0.01), 2).trim_suffix(".0")

static func _heading(way: Vector3) -> float:
	return atan2(-way.z, way.x)

# Where the pointer meets a level floor at this height. Null if it never does.
func _level(mouse: Vector2, height: float) -> Variant:
	var line := ray(mouse)
	var spot: Variant = Plane(Vector3.UP, height).intersects_ray(line[0], line[1])
	# Near the horizon a small move of the pointer would throw things far away.
	return spot if spot != null and spot.distance_to(line[0]) < 700.0 else null

# How far along the axis being dragged the pointer is, in metres.
func _along(mouse: Vector2) -> float:
	var way: Vector3 = _drag.turn[_drag.axis]
	if _drag.name == "face":
		way *= _drag.side
	return _on_line(_drag.hold, way, mouse)

# How far up the pointer has gone since the drag began.
func _height(mouse: Vector2) -> float:
	return _on_line(_drag.hold, Vector3.UP, mouse) - _on_line(_drag.hold, Vector3.UP, _drag.mouse)

# The nearest point of a line to what the pointer points at, by metres along it.
func _on_line(at: Vector3, way: Vector3, mouse: Vector2) -> float:
	var line := ray(mouse)
	var across := way.dot(line[1])
	var apart := 1.0 - across * across
	if apart < 0.0005:
		return 0.0
	var off := at - line[0]
	return clampf((across * line[1].dot(off) - way.dot(off)) / apart, -600.0, 600.0)

# --- Drawing -------------------------------------------------------------

# A line between two points of the map. Cut off where it goes behind the camera.
func line3(a: Vector3, b: Vector3, tint: Color, wide := 1.5) -> void:
	var out := camera.global_transform.affine_inverse()
	var near := -camera.near - 0.05
	var da := (out * a).z
	var db := (out * b).z
	if da > near and db > near:
		return
	if da > near:
		a = a.lerp(b, (da - near) / (da - db))
	elif db > near:
		b = b.lerp(a, (db - near) / (db - da))
	draw_line(camera.unproject_position(a), camera.unproject_position(b), tint, maxf(1.0, wide * unit), true)

func box3(place: Transform3D, box: AABB, tint: Color, wide := 1.5) -> void:
	for i in 8:
		for bit: int in [1, 2, 4]:
			if i & bit == 0:
				line3(place * box.get_endpoint(i), place * box.get_endpoint(i | bit), tint, wide)

func dot3(at: Vector3, tint: Color, bright := false) -> void:
	if camera.is_position_behind(at):
		return
	var spot := camera.unproject_position(at)
	draw_circle(spot, (DOT + (2.5 if bright else 0.0)) * unit, Color(0, 0, 0, 0.7), true, -1.0, true)
	draw_circle(spot, (DOT - 1.5 + (2.5 if bright else 0.0)) * unit, tint, true, -1.0, true)

func outline(piece: Dictionary, tint: Color, wide := 1.5) -> void:
	if not Pieces.known(piece):
		return
	if Pieces.spans(piece) and piece.kind != "retry":
		line3(piece.at, piece.to, tint, wide)
		var half: float = Pieces.field(piece, "width") * 0.5 if Pieces.has_field(piece, "width") else 0.0
		if half > 0.4:
			var across: Vector3 = (piece.to - piece.at).slide(Vector3.UP).normalized().cross(Vector3.UP) * half
			line3(piece.at - across, piece.at + across, tint, wide)
			line3(piece.to - across, piece.to + across, tint, wide)
			line3(piece.at - across, piece.to - across, tint, wide)
			line3(piece.at + across, piece.to + across, tint, wide)
		return
	if piece.kind == "retry":
		var area: Vector3 = Pieces.field(piece, "size")
		box3(Transform3D(Basis.IDENTITY, piece.at), AABB(-area * 0.5, area), tint, wide)
		line3(piece.at, piece.to, tint, wide)
	else:
		box3(Pieces.frame_of(piece), Pieces.box_of(piece), tint, wide)
	# Which way it looks.
	if piece.kind in ["start", "retry", "plate"] or (piece.kind == "sign" and not Pieces.field(piece, "flat")):
		var foot: Vector3 = piece.to if piece.kind == "retry" else piece.at
		var way := Pieces.frame_of(piece).basis.z * (-3.0 if piece.kind in ["start", "retry"] else 3.0)
		var tip := foot + Vector3.UP + way
		line3(foot + Vector3.UP, tip, tint, wide)
		for side: float in [-0.4, 0.4]:
			line3(tip, tip - way.rotated(Vector3.UP, side) * 0.3, tint, wide)

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	if camera == null or work == null or not camera.is_inside_tree():
		return
	if not quiet:
		# Past this many outlines the glow on the pieces says enough.
		if work.chosen.size() <= 60:
			for id in work.chosen:
				outline(work.shown(id), MapView.PICKED)
		if not ghost.is_empty():
			outline(ghost, Pause.PAPER, 2.0)
	var hot: Dictionary = _drag if dragging() else under(get_local_mouse_position())
	for handle in handles():
		var bright: bool = not hot.is_empty() and hot.name == handle.name and hot.get("axis") == handle.get("axis") and hot.get("side") == handle.get("side")
		_draw_handle(handle, bright)
	for i in tape.size():
		dot3(tape[i], MapView.COPY)
		if i > 0:
			line3(tape[i - 1], tape[i], MapView.COPY, 2.0)
			var corner := Vector3(tape[i].x, tape[i - 1].y, tape[i].z)
			line3(tape[i - 1], corner, Color(MapView.COPY, 0.45), 1.0)
			line3(corner, tape[i], Color(MapView.COPY, 0.45), 1.0)
	if tape.size() == 2 and not camera.is_position_behind(tape[1]):
		_words(camera.unproject_position(tape[1]) + Vector2(16, 10) * unit, tape_note)
	if frame.size.length() > 2.0:
		draw_rect(frame, Color(MapView.PICKED, 0.10))
		draw_rect(frame, MapView.PICKED, false, maxf(1.0, unit))
	if note != "":
		_words(get_local_mouse_position() + Vector2(20, 24) * unit, note)

func _draw_handle(handle: Dictionary, bright: bool) -> void:
	match handle.name:
		"axis":
			var tint := Pause.PAPER if bright else AXIS_TINTS[handle.axis]
			line3(pivot(), handle.at, tint, 3.0)
			dot3(handle.at, tint, bright)
		"level", "at", "to":
			dot3(handle.at, Pause.PAPER if bright else MapView.PICKED, bright)
		"turn":
			var long := _length(handle.at)
			for i in 48:
				line3(_ring(handle.at, long, i), _ring(handle.at, long, i + 1), Pause.PAPER if bright else AXIS_TINTS[1], 3.0)
		"face":
			dot3(handle.at, Pause.PAPER if bright else AXIS_TINTS[handle.axis], bright)

func _words(at: Vector2, words: String) -> void:
	var points := maxi(13, roundi(17 * unit))
	var lines := words.split("\n")
	var wide := 0.0
	for each in lines:
		wide = maxf(wide, Pause.TEXT.get_string_size(each, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x)
	var tall := Pause.TEXT.get_height(points)
	var pad := Vector2(10, 6) * unit
	var box := Rect2(at.round(), (Vector2(wide, tall * lines.size()) + pad * 2.0).round())
	box.position = box.position.min(size - box.size)
	draw_rect(box, Color(Pause.PANEL, 0.94))
	for i in lines.size():
		draw_string(Pause.TEXT, (box.position + pad + Vector2(0, tall * i + Pause.TEXT.get_ascent(points))).round(), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, points, Pause.PAPER)
