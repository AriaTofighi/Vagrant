extends Control

# The emblem that marks an Agent everywhere: over its head, on the health bar,
# at the end of the wave track and on a contract.
const SHADOW := Color(0, 0, 0, 0.85)

var tint := Color.WHITE

func _init(ink: Color) -> void:
	tint = ink
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	draw(self, size * 0.5, minf(size.x, size.y) * 0.5, tint)

# A badge with a crown of three points and a slit of an eye.
static func draw(on: CanvasItem, middle: Vector2, radius: float, colour: Color) -> void:
	var badge := PackedVector2Array()
	for point: Vector2 in [Vector2(-0.92, -0.72), Vector2(-0.42, -0.36), Vector2(0, -1.0), Vector2(0.42, -0.36), Vector2(0.92, -0.72),
			Vector2(0.74, 0.32), Vector2(0, 1.0), Vector2(-0.74, 0.32)]:
		badge.append(middle + point * radius)
	var loop := badge.duplicate()
	loop.append(badge[0])
	loop.append(badge[1])
	on.draw_polyline(loop, Color(SHADOW, SHADOW.a * colour.a), maxf(2.0, radius * 0.34), true)
	on.draw_colored_polygon(badge, colour)
	on.draw_polyline(loop, colour, 1.0, true)
	var eye := PackedVector2Array()
	for point: Vector2 in [Vector2(-0.46, 0.02), Vector2(0, 0.24), Vector2(0.46, 0.02), Vector2(0, 0.46)]:
		eye.append(middle + point * radius)
	on.draw_colored_polygon(eye, Color(SHADOW, colour.a))
