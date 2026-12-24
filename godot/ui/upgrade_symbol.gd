extends Control

# The picture for one upgrade or piece of salvage, drawn at its final pixel
# size. Cards show the glyph alone. Small inventory icons keep the hexagon.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Glyphs = preload("res://ui/glyphs.gd")
# Upgrades for the gun in hand share a colour.
const GUN := Color("7de38d")
const TINTS := {
	"Speed": Color("27f5fa"), "Tricks": Color("c08cff"), "Blasts": Color("ff8b3d"),
	"Shots": Color("fff4d6"), "Shock": Color("6f9dff"),
	"Carbine": GUN, "Shotgun": GUN, "Locator": GUN, "Blaster": GUN,
}
const RIMS := {"Common": Color("7288a8"), "Rare": Color("fff4d6"), "Legendary": Color("ffbd31"), "Evolution": Color("7de38d")}
const PLATE := Color("0a111e")

var id := ""
var on_card := false
# Shown as marks underneath, when there is more than one to have.
var level := 0

func _init(what: String, for_card := false, owned := 0) -> void:
	id = what
	on_card = for_card
	level = owned
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func tint(kind: String) -> Color:
	return TINTS[kind]

static func ink(what: String) -> Color:
	return tint(Build.family(what)) if Build.UPGRADES.has(what) else Kit.GOLD

func _draw() -> void:
	var middle := (size * 0.5).round()
	var radius := floorf(minf(size.x, size.y) * 0.5)
	if on_card:
		Glyphs.draw(self, id, middle, radius * 0.85, ink(id))
	else:
		draw_owned(self, id, level, middle, radius)

# A small picture with a mark for each level, for the HUD and the build sheet.
static func draw_owned(on: CanvasItem, what: String, owned: int, middle: Vector2, radius: float) -> void:
	var colour := ink(what)
	var plate := hexagon(middle, radius)
	on.draw_colored_polygon(plate, Color(PLATE, 0.86))
	var full := Build.UPGRADES.has(what) and owned >= Build.top_level(what)
	outline(on, plate, Color(colour, 1.0 if full else 0.5), maxf(1.0, radius * (0.11 if full else 0.07)))
	Glyphs.draw(on, what, middle, radius * 0.56, colour)

static func hexagon(middle: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 6:
		points.append(middle + Vector2.from_angle(TAU * i / 6.0 - PI * 0.5) * radius)
	return points

static func outline(on: CanvasItem, points: PackedVector2Array, colour: Color, width: float) -> void:
	var loop := points.duplicate()
	loop.append(points[0])
	loop.append(points[1])
	on.draw_polyline(loop, colour, width, true)
