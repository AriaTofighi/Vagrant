extends Control

# The body of an upgrade card, made of the same stuff as the Space around it:
# a steel rack in Server Central, a circuit board in Memory Lane and outlined
# paper in the White Room. The picture on top holds the only family color.
#   face   the card, and lit when it is selected
#   line   seams, traces or grid
#   edge   the outline of the selected card
#   words  names and numbers, soft for sentences and faint for replaced values
#   gain   what this pick changes
const SKINS := {
	"Server Central": {"face": Color("1d2532"), "lit": Color("2c3849"), "line": Color("111723"), "edge": Color("eef4fb"),
		"words": Color("f4f7fb"), "soft": Color("ced8e4"), "faint": Color("8d9bb0"), "gain": Color("ffbd31"), "empty": Color("465468")},
	"Memory Lane": {"face": Color("0d3421"), "lit": Color("164a30"), "line": Color("1d5a3a"), "edge": Color("e6fff0"),
		"words": Color("f1fff6"), "soft": Color("c6e2d1"), "faint": Color("82aa92"), "gain": Color("ffc53d"), "empty": Color("33694c")},
	"The White Room": {"face": Color("e3e3e3"), "lit": Color("ffffff"), "line": Color("cfcfd1"), "edge": Color("101114"),
		"words": Color("101114"), "soft": Color("35373d"), "faint": Color("73757c"), "gain": Color("965400"), "empty": Color("b4b5b9")},
}
const FIRST := "Server Central"
# The picture sits inside a thin frame. All in points.
const PICTURE := 196.0
const FRAME := 4.0
const STRIP := 12.0
const CUT := 16.0
# Patterns stay in the foot, clear of the sentences.
const FOOT := 72.0

var place := FIRST
var unit := 1.0
var tint := Color.WHITE
# Where the board's traces run, so three cards do not repeat one pattern.
var variant := 0
var lit := 0.0:
	set(value):
		if lit != value:
			lit = value
			queue_redraw()

static func skin(of: String) -> Dictionary:
	return SKINS.get(of, SKINS[FIRST])

func _px(points: float) -> float:
	return maxf(1.0, roundf(points * unit))

func _draw() -> void:
	var look := skin(place)
	var cut := _px(CUT)
	var shape := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, size.y - cut), Vector2(size.x - cut, size.y), Vector2(0, size.y)])
	draw_colored_polygon(shape, look.face.lerp(look.lit, lit))
	var top := _px(FRAME) + _px(PICTURE)
	match place:
		"Memory Lane": _board(look, top)
		"The White Room": _paper(look, top)
		_: _rack(look, top)
	if lit > 0.0:
		var inset := _px(3) * 0.5
		var edge := PackedVector2Array([Vector2(inset, inset), Vector2(size.x - inset, inset), Vector2(size.x - inset, size.y - cut),
			Vector2(size.x - cut, size.y - inset), Vector2(inset, size.y - inset), Vector2(inset, inset)])
		draw_polyline(edge, Color(look.edge, lit), _px(3), true)

# Units in a rack, with a row of lights under the picture.
func _rack(look: Dictionary, top: float) -> void:
	draw_rect(Rect2(0, top, size.x, _px(STRIP)), look.line)
	var lamp := Vector2(_px(7), _px(4))
	var pitch := _px(13)
	for i in floori((size.x - _px(44)) / pitch):
		var on := (i * 7 + variant * 5) % 11 < 6
		draw_rect(Rect2(Vector2(_px(22) + i * pitch, top + roundf((_px(STRIP) - lamp.y) * 0.5)), lamp), tint.lightened(0.35) if on else look.empty.darkened(0.45))
	draw_rect(Rect2(0, size.y - _px(FOOT), size.x, _px(2)), look.line)

# Contacts under the picture, and traces that run off the board.
func _board(look: Dictionary, top: float) -> void:
	draw_rect(Rect2(0, top, size.x, _px(STRIP)), look.line.darkened(0.55))
	var pitch := _px(13)
	for i in floori((size.x - _px(44)) / pitch):
		draw_rect(Rect2(_px(22) + i * pitch, top, _px(8), _px(STRIP) - _px(3)), look.faint)
	var foot := size.y - _px(FOOT)
	for i in 5:
		var x := size.x - _px(66 + i * 13 + variant * 9)
		var turn := foot + _px(10 + i * 9)
		var route := PackedVector2Array([Vector2(x - _px(26), size.y), Vector2(x - _px(26), turn + _px(26)), Vector2(x, turn), Vector2(x, foot + _px(3))])
		draw_polyline(route, look.line, _px(2), true)
		draw_circle(route[3], _px(3), look.line, true, -1.0, true)

# The grid of the floor and a black outline, like every edge in the room.
func _paper(look: Dictionary, top: float) -> void:
	var foot := size.y - _px(FOOT)
	var pitch := _px(24)
	for i in 3:
		draw_line(Vector2(0, foot + i * pitch), Vector2(size.x, foot + i * pitch), look.line, _px(1))
	var x := pitch
	while x < size.x:
		# Stop at the cut corner.
		draw_line(Vector2(x, foot), Vector2(x, size.y - maxf(0.0, x - size.x + _px(CUT))), look.line, _px(1))
		x += pitch
	draw_rect(Rect2(0, top, size.x, _px(5)), look.edge)
	var cut := _px(CUT)
	var half := _px(FRAME) * 0.5
	draw_polyline(PackedVector2Array([Vector2(half, half), Vector2(size.x - half, half), Vector2(size.x - half, size.y - cut),
		Vector2(size.x - cut, size.y - half), Vector2(half, size.y - half), Vector2(half, half)]), look.edge, _px(FRAME), true)
