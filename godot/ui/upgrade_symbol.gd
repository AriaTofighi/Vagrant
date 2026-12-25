extends Control

# The picture for one upgrade or evolution path, drawn at its final pixel size. Weapons and class parts are a light shape on a tile of their color. Upgrades in the HUD are a small glyph in a hexagon, and their cards show art/upgrade_art.gd.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Glyphs = preload("res://ui/glyphs.gd")
const Picture = preload("res://ui/upgrade_picture.gd")
# How far words and small icons lighten their family's color, to read on dark.
const LIFT := 0.35
const PAPER := Color("f6f1e4")
const RIMS := {"Common": Color("7288a8"), "Rare": Color("fff4d6"), "Epic": Color("d07bff"), "Legendary": Color("ffbd31")}
const PLATE := Color("0a111e")

var id := ""
# Shown as marks underneath, when there is more than one to have.
var level := 0

func _init(what: String, owned := 0) -> void:
	id = what
	level = owned
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func tint(kind: String) -> Color:
	return Picture.FIELDS[kind].lerp(Color.WHITE, LIFT)

static func ink(what: String) -> Color:
	return tint(Build.family(what)) if Build.UPGRADES.has(what) else tint(Build.Evolutions.DATA[what].slot)

func _draw() -> void:
	var middle := (size * 0.5).round()
	var radius := floorf(minf(size.x, size.y) * 0.5)
	draw_owned(self, id, level, middle, radius)

# A small picture with a mark for each level, for the HUD and the build sheet.
static func draw_owned(on: CanvasItem, what: String, owned: int, middle: Vector2, radius: float) -> void:
	if not Build.UPGRADES.has(what):
		draw_core(on, what, middle, radius)
		return
	var colour := ink(what)
	var plate := hexagon(middle, radius)
	on.draw_colored_polygon(plate, Color(PLATE, 0.86))
	var full := Build.UPGRADES.has(what) and owned >= Build.top_level(what)
	outline(on, plate, Color(colour, 1.0 if full else 0.5), maxf(1.0, radius * (0.11 if full else 0.07)))
	Glyphs.draw(on, what, middle, radius * 0.56, colour)

# A weapon, Exploit, dash or passive.
static func draw_core(on: CanvasItem, what: String, middle: Vector2, radius: float) -> void:
	var field: Color = Picture.FIELDS[Build.Evolutions.DATA[what].slot]
	on.draw_rect(Rect2(middle - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), field)
	Glyphs.draw(on, what, middle, radius * 0.66, PAPER)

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
