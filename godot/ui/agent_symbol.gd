extends Control

# The outline of the machine an Agent is built on, drawn at its final pixel size.
const Contract = preload("res://run/contract.gd")

var machine := 0
var tint := Color.WHITE

func _init(id: String, ink: Color) -> void:
	tint = ink
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in Contract.PAIRS.size():
		if Contract.PAIRS[i].has(id):
			machine = i

func _shape(points: Array[Vector2]) -> void:
	var placed := PackedVector2Array()
	for point in points:
		placed.append(size * 0.5 + point * minf(size.x, size.y) * 0.5)
	draw_colored_polygon(placed, tint)
	placed.append(placed[0])
	draw_polyline(placed, tint, 1.0, true)

func _draw() -> void:
	match machine:
		0:
			# A runner on two bent legs.
			_shape([Vector2(-0.62, -0.72), Vector2(0.72, -0.86), Vector2(0.86, -0.30), Vector2(-0.44, -0.10)])
			_shape([Vector2(-0.42, -0.02), Vector2(-0.10, -0.06), Vector2(-0.44, 0.42), Vector2(-0.16, 0.92), Vector2(-0.52, 0.92), Vector2(-0.82, 0.40)])
			_shape([Vector2(0.24, -0.12), Vector2(0.56, -0.16), Vector2(0.66, 0.38), Vector2(0.42, 0.92), Vector2(0.08, 0.92), Vector2(0.30, 0.38)])
		1:
			# Swept wings around a narrow body.
			_shape([Vector2(0, -0.80), Vector2(0.24, -0.16), Vector2(0.98, 0.34), Vector2(0.92, 0.58), Vector2(0.20, 0.36), Vector2(0, 0.78),
				Vector2(-0.20, 0.36), Vector2(-0.92, 0.58), Vector2(-0.98, 0.34), Vector2(-0.24, -0.16)])
		2:
			# A wide shield under a low head.
			_shape([Vector2(-0.30, -0.90), Vector2(0.30, -0.90), Vector2(0.30, -0.62), Vector2(-0.30, -0.62)])
			_shape([Vector2(-0.80, -0.48), Vector2(0.80, -0.48), Vector2(0.80, 0.26), Vector2(0.0, 0.92), Vector2(-0.80, 0.26)])
