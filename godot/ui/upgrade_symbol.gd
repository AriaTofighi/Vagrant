extends Control

# One symbol and colour for each upgrade family, drawn at its final pixel size.
# On a card it sits on a plate, whose rim shows the rarity.
const Kit = preload("res://art/kit.gd")
const Weapon = preload("res://combat/weapon.gd")
const Outlines = preload("res://ui/gun_outlines.gd")
# Upgrades for the gun in hand share a colour and show its outline.
const GUN := Color("7de38d")
const TINTS := {
	"Speed": Color("27f5fa"), "Tricks": Color("c08cff"), "Blasts": Color("ff8b3d"),
	"Shots": Color("fff4d6"), "Shock": Color("6f9dff"),
	"Carbine": GUN, "Shotgun": GUN, "Locator": GUN, "Blaster": GUN,
}
const PLATE := Color("0b1322")

var family := ""
# Empty draws the symbol alone.
var rarity := ""

func _init(kind: String, grade := "") -> void:
	family = kind
	rarity = grade
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func tint(kind: String) -> Color:
	return TINTS[kind]

func _draw() -> void:
	var middle := size * 0.5
	var radius := minf(size.x, size.y) * 0.5
	if rarity == "":
		_glyph(middle, radius * 0.9)
		return
	var ink := tint(family)
	var line := maxf(1.0, radius * 0.045)
	var special := rarity == "Legendary" or rarity == "Evolution"
	if special:
		# Rays behind the plate. Nothing else on the screen has them.
		for i in 12:
			var out := Vector2.from_angle(TAU * i / 12.0)
			draw_line(middle + out * radius * 0.84, middle + out * radius * (1.0 if i % 2 == 0 else 0.93), ink if rarity == "Evolution" else Kit.GOLD, line * 1.4, true)
	var plate := _hexagon(middle, radius * 0.78)
	draw_colored_polygon(plate, PLATE.lerp(ink, 0.13))
	var rim: Color = {"Common": Color("52647f"), "Rare": Kit.WHITE, "Legendary": Kit.GOLD, "Evolution": ink}[rarity]
	_outline(plate, rim, line * (1.0 if rarity == "Common" else 1.7))
	if rarity != "Common":
		_outline(_hexagon(middle, radius * 0.69), Color(rim, 0.45), line * 0.8)
	_glyph(middle, radius * 0.44)

func _hexagon(middle: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 6:
		points.append(middle + Vector2.from_angle(TAU * i / 6.0 - PI * 0.5) * radius)
	return points

func _outline(points: PackedVector2Array, ink: Color, width: float) -> void:
	var loop := points.duplicate()
	loop.append(points[0])
	loop.append(points[1])
	draw_polyline(loop, ink, width, true)

# Fill a shape given in units of the radius, with a thin line to smooth its edge.
func _shape(middle: Vector2, radius: float, points: Array[Vector2], ink: Color) -> void:
	var placed := PackedVector2Array()
	for point in points:
		placed.append(middle + point * radius)
	draw_colored_polygon(placed, ink)
	_outline(placed, ink, 1.0)

func _glyph(middle: Vector2, radius: float) -> void:
	var ink := tint(family)
	var gun := Weapon.NAMES.find(family)
	if gun >= 0:
		var fit := radius * 2.4 / Outlines.SIZE.x
		var place := Transform2D(0.0, Vector2.ONE * fit, 0.0, middle - Outlines.SIZE * fit * 0.5)
		if gun == Weapon.Kind.SHOTGUN:
			draw_polyline(place * Outlines.lever, ink, maxf(1.0, fit * 3.0), true)
		draw_colored_polygon(place * Outlines.of(gun), ink)
		_outline(place * Outlines.of(gun), ink, 1.0)
		return
	match family:
		"Speed":
			# Two chevrons, the front one brighter.
			for i in 2:
				var x := -0.85 + i * 0.75
				_shape(middle, radius, [Vector2(x, -0.8), Vector2(x + 0.42, -0.8), Vector2(x + 0.98, 0),
					Vector2(x + 0.42, 0.8), Vector2(x, 0.8), Vector2(x + 0.56, 0)], ink if i else Color(ink, 0.55))
		"Tricks":
			# A loop that comes back round to an arrow.
			var end := deg_to_rad(250.0)
			draw_arc(middle, radius * 0.68, deg_to_rad(-40.0), end, 48, ink, radius * 0.26, true)
			var tip := Vector2.from_angle(end) * 0.68
			var ahead := Vector2.from_angle(end + PI * 0.5)
			var side := Vector2.from_angle(end)
			_shape(middle, radius, [tip + ahead * 0.62, tip + side * 0.42, tip - side * 0.42], ink)
		"Blasts":
			# A burst with a hollow heart.
			var burst: Array[Vector2] = []
			for i in 16:
				burst.append(Vector2.from_angle(TAU * i / 16.0 - PI * 0.5) * (0.48 if i % 2 else (1.0 if i % 4 == 0 else 0.8)))
			_shape(middle, radius, burst, ink)
			draw_circle(middle, radius * 0.24, PLATE, true, -1.0, true)
		"Shots":
			# A round, nose up.
			var round_shape: Array[Vector2] = [Vector2(-0.34, 0.36), Vector2(-0.34, -0.22), Vector2(-0.25, -0.58),
				Vector2(-0.12, -0.84), Vector2(0, -0.98), Vector2(0.12, -0.84), Vector2(0.25, -0.58),
				Vector2(0.34, -0.22), Vector2(0.34, 0.36)]
			_shape(middle, radius, round_shape, ink)
			_shape(middle, radius, [Vector2(-0.34, 0.50), Vector2(0.34, 0.50), Vector2(0.34, 0.68), Vector2(-0.34, 0.68)], ink)
			_shape(middle, radius, [Vector2(-0.44, 0.78), Vector2(0.44, 0.78), Vector2(0.44, 0.96), Vector2(-0.44, 0.96)], ink)
		"Shock":
			_shape(middle, radius, [Vector2(0.18, -1.0), Vector2(-0.58, 0.14), Vector2(-0.08, 0.14),
				Vector2(-0.24, 1.0), Vector2(0.58, -0.22), Vector2(0.06, -0.22)], ink)
