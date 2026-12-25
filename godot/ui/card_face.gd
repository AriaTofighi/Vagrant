extends Control

# The body of an upgrade card: dark and plain in every Space, so the picture on
# top holds its only color.
const FACE := Color("1d2532")
const LIT := Color("2c3849")
const SEAM := Color("111723")
const EDGE := Color("eef4fb")
# Names, sentences, replaced values and levels still to come.
const WORDS := Color("f4f7fb")
const SOFT := Color("ced8e4")
const FAINT := Color("8d9bb0")
const EMPTY := Color("465468")
# In points. The picture sits inside a thin frame.
const PICTURE := 196.0
const FRAME := 4.0
const CUT := 16.0
const FOOT := 72.0

var unit := 1.0
var tint := Color.WHITE
var lit := 0.0:
	set(value):
		if lit != value:
			lit = value
			queue_redraw()

func _px(points: float) -> float:
	return maxf(1.0, roundf(points * unit))

func _draw() -> void:
	var cut := _px(CUT)
	draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, size.y - cut),
		Vector2(size.x - cut, size.y), Vector2(0, size.y)]), FACE.lerp(LIT, lit))
	draw_rect(Rect2(0, size.y - _px(FOOT), size.x, _px(2)), SEAM)
	if lit > 0.0:
		var inset := _px(3) * 0.5
		draw_polyline(PackedVector2Array([Vector2(inset, inset), Vector2(size.x - inset, inset), Vector2(size.x - inset, size.y - cut),
			Vector2(size.x - cut, size.y - inset), Vector2(inset, size.y - inset), Vector2(inset, inset)]), Color(EDGE, lit), _px(3), true)
