extends Control

# The picture for a weapon or class part: a light shape on a tile of its color, drawn at its final pixel size. Upgrades show their models, through ui/upgrade_picture.gd and ui/upgrade_tiles.gd.
const Kit = preload("res://art/kit.gd")
const Build = preload("res://run/build.gd")
const Glyphs = preload("res://ui/glyphs.gd")
const Picture = preload("res://ui/upgrade_picture.gd")
# How far words and small icons lighten their family's color, to read on dark.
const LIFT := 0.35
const PAPER := Color("f6f1e4")
const RIMS := {"Common": Color("7288a8"), "Rare": Color("fff4d6"), "Epic": Color("d07bff"), "Legendary": Color("ffbd31")}

var id := ""

func _init(what: String) -> void:
	id = what
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func tint(kind: String) -> Color:
	return Picture.FIELDS[kind].lerp(Color.WHITE, LIFT)

static func ink(what: String) -> Color:
	return tint(Build.family(what)) if Build.UPGRADES.has(what) else tint(Build.Evolutions.DATA[what].slot)

func _draw() -> void:
	var middle := (size * 0.5).round()
	var radius := floorf(minf(size.x, size.y) * 0.5)
	draw_core(self, id, middle, radius)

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
