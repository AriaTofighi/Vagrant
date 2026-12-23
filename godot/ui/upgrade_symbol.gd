extends Control

# The picture for one upgrade or piece of salvage, drawn at its final pixel
# size. Colour shows the type. On a card it sits on a plate, and the plate gets
# richer with the rarity.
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
# A card shows the plate. Elsewhere the picture stands alone.
var plated := false
# Shown as marks underneath, when there is more than one to have.
var level := 0

func _init(what: String, on_plate := false, owned := 0) -> void:
	id = what
	plated = on_plate
	level = owned
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func tint(kind: String) -> Color:
	return TINTS[kind]

static func ink(what: String) -> Color:
	return tint(Build.family(what)) if Build.UPGRADES.has(what) else Kit.GOLD

func _draw() -> void:
	if not plated:
		draw_owned(self, id, level, size * 0.5, minf(size.x, size.y) * 0.5)
		return
	var middle := size * 0.5
	var radius := minf(size.x, size.y) * 0.5
	var rarity := Build.rarity(id)
	var colour := ink(id)
	var rim: Color = RIMS[rarity]
	# Light spilling out from behind the plate.
	for i in 14:
		draw_circle(middle, radius * (1.35 - i * 0.05), Color(colour, 0.014), true, -1.0, true)
	if rarity == "Legendary" or rarity == "Evolution":
		for i in 24:
			var out := Vector2.from_angle(TAU * i / 24.0)
			draw_line(middle + out * radius * 0.88, middle + out * radius * (1.04 if i % 2 == 0 else 0.95), rim, maxf(1.0, radius * 0.03), true)
	var plate := hexagon(middle, radius * 0.86)
	var shades := PackedColorArray()
	for point in plate:
		shades.append(PLATE.lerp(colour, lerpf(0.34, 0.06, (point.y - middle.y) / radius * 0.5 + 0.5)))
	draw_polygon(plate, shades)
	outline(self, plate, rim, maxf(1.5, radius * 0.045))
	outline(self, hexagon(middle, radius * 0.76), Color(rim, 0.28), maxf(1.0, radius * 0.018))
	# A soft shadow lifts the picture off the plate.
	Glyphs.draw(self, id, middle + Vector2(0, radius * 0.035), radius * 0.52, Color(0, 0, 0, 0.45))
	Glyphs.draw(self, id, middle, radius * 0.52, colour)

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
