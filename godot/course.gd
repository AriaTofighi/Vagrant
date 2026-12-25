extends "res://spaces/realm.gd"

# Practice: a drained swimming pool under a flat evening sky, built from the same
# low-poly pieces as the Spaces. Nothing hurts outside the pool.
#   South   the deck, with the spawn, the weapon pads, three blocks to jump up
#           and the firing range on the east side
#   Middle  the pool. A slope leads down to its floor, where the squad stands
#   Round   a walkway with one move after another, clockwise from the south-west:
#           a jump, a dash, a low wall to slide under, a ledge to mantle, a wall to
#           climb, a long gap to hover, two walls to kick between, a drop to dive
#           off, and one more dash back to the deck
# The gaps are shafts. Falling into one puts the player back in front of it.
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")

# --- Measurements --------------------------------------------------------

# How high the deck and the walkway stand over the floor of the pool.
const DECK := 4.0
const LEDGE := 7.0
const TOWER := 13.5
const PIT := -16.0
# A fall ends here. Nothing to stand on is this low.
const RETRY_HEIGHT := -6.0

# The walkway runs between the pool and the outer wall.
const POOL_SIDE := 38.0
const SIDE := 58.0
const SOUTH := 34.0
const NORTH := -112.0
const POOL_NORTH := -92.0
const DECK_EDGE := -6.0
const WALL_TOP := 14.0

# Where the squad fights, on the floor of the pool.
const ARENA_WIDTH := 72.0
const ARENA_DEPTH := 72.0
const ARENA_FRONT := -16.0
const FIGHT := Vector3(0, 0, ARENA_FRONT - ARENA_DEPTH * 0.5)

const DISTANCES: Array[int] = [40, 26, 16, 8]
const FIRING_LINE := 16.0
const RANGE_ENTRY := 2.0
const BAY_WIDTH := 6.0

# The shafts, from one lip to the other. A jump clears the first at a run. The
# rest take a jump and a dash, or a hover.
const JUMP_GAP := Vector2(DECK_EDGE, -13.0)
const DASH_GAP := Vector2(-29.0, -44.0)
const HOVER_GAP := Vector2(2.0, 26.0)
const LAST_GAP := Vector2(-20.0, DECK_EDGE)

const DUCT := Vector2(-58.0, -62.0)
const DUCT_CLEARANCE := 1.32
const DIVE_TOP := Vector2(-46.0, -38.0)

const CREAM := Color("cbbd9d")
const PALE := Color("ddd3bb")
const TEAL := Color("6d9b97")
const WATER := Color("86aeaa")
const DEEP := Color("2d555d")
const SHAFT := Color("1b3238")
const LAMP := Color("fff0c8")
const HAZE := Color("d6c5a0")

# Set for the benchmark, which keeps the squad fighting for the whole lap.
var benchmark_runway := false
var slide_sign: Label3D
var hover_sign: Label3D
# Plates to shoot along the walkway, facing whoever comes round it.
var lane_plates: Array[Transform3D] = []
var _retro := true
var _stations: Dictionary[AABB, Transform3D] = {}

func _init() -> void:
	title = "Practice"

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		show_picture(_retro)

# The title screen hides the course, and a canvas layer does not follow by itself.
func show_picture(on: bool) -> void:
	_retro = on
	picture.visible = on and is_visible_in_tree()

func _dress_space() -> void:
	haze(HAZE, 0.0058)
	atmosphere.ambient_light_color = Color("cfd6d2")
	atmosphere.ambient_light_energy = 0.6
	sun.rotation_degrees = Vector3(-44.0, -36.0, 0.0)
	sun.light_color = Color("ffe6bd")
	sun.light_energy = 1.05

func _build_space() -> void:
	_mass(Rect2(-SIDE - 2, NORTH - 2, SIDE * 2 + 4, SOUTH - NORTH + 4), PIT, SHAFT, PIT - 1.0)
	_build_deck()
	_build_range()
	_build_pool()
	_build_west()
	_build_north()
	_build_east()
	_build_stations()

# --- Pieces --------------------------------------------------------------

# Solid ground over an area of x and z, from the bottom of the shafts up to a top.
func _mass(area: Rect2, top: float, tint: Color, foot := PIT) -> void:
	var middle := area.get_center()
	block(Vector3(middle.x, foot, middle.y), Vector3(area.size.x, top - foot, area.size.y),
		tint, Lowpoly.PANEL, 0.0, 0.0, false)

func _span(x0: float, x1: float, z0: float, z1: float) -> Rect2:
	return Rect2(minf(x0, x1), minf(z0, z1), absf(x1 - x0), absf(z1 - z0))

# Paint on a floor, by the middle of its top surface.
func _paint(at: Vector3, size: Vector2, tint: Color, yaw := 0.0, kind := Lowpoly.PLAIN, glow := 0.0) -> void:
	art.box(Transform3D(Basis(Vector3.UP, yaw), at + Vector3.UP * 0.015), Vector3(size.x, 0.03, size.y), tint, kind, glow)

# A band of dark tile along a lip that has a shaft past it.
func _lip(from: Vector3, to: Vector3) -> void:
	var along := to - from
	_paint((from + to) * 0.5, Vector2(absf(along.x) + 0.7, absf(along.z) + 0.7), DEEP)

# Two painted bars that point the way round.
func _arrow(at: Vector3, yaw: float) -> void:
	var turn := Basis(Vector3.UP, yaw)
	for side: float in [-1.0, 1.0]:
		_paint(at + turn * Vector3(side * 0.62, 0, 0), Vector2(1.7, 0.34), DEEP, yaw - 0.72 * side)

func _word(at: Vector3, text: String, size := 0.009, yaw := 0.0) -> Label3D:
	var label := _sign(at + Vector3.UP * 0.05, text, size, yaw)
	label.rotation.x = -PI * 0.5
	return label

func _sign(at: Vector3, text: String, size: float, yaw: float, tint := DEEP) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = DISPLAY
	label.font_size = 96
	label.pixel_size = size
	label.outline_size = 0
	label.modulate = tint
	label.position = at
	label.rotation.y = yaw
	add_child(label)
	return label

# --- The deck ------------------------------------------------------------

func _build_deck() -> void:
	_mass(_span(-SIDE, SIDE, DECK_EDGE, SOUTH), DECK, CREAM)
	_paint(Vector3(0, DECK, DECK_EDGE + 0.35), Vector2(POOL_SIDE * 2.0, 0.7), DEEP)
	_arrow(Vector3(-15, DECK, 0), PI * 0.5)
	_arrow(Vector3(-17, DECK, 0), PI * 0.5)
	# One jump taller each time.
	for i in 3:
		block(Vector3(-22 - 8.0 * i, DECK, 20), Vector3(5, 2.1 * (i + 1), 5), WATER, Lowpoly.PANEL)
	# Benches, for nobody.
	for x: float in [-6.0, 6.0]:
		block(Vector3(x, DECK, 29), Vector3(7, 0.5, 1.4), DEEP)
	for x: float in [-52.0, -40.0, -14.0, 12.0]:
		_column(Vector3(x, DECK, 31.5))

func _column(foot: Vector3) -> void:
	pillar(foot, 0.9, WALL_TOP - foot.y, 6, PALE)
	art.prism(Transform3D(Basis.IDENTITY, foot), 1.2, 1.2, 0.5, 6, DEEP)

func lane_center(index: int) -> Vector3:
	return Vector3(FIRING_LINE, DECK, RANGE_ENTRY + BAY_WIDTH * (index + 0.5))

func _build_range() -> void:
	var rows := DISTANCES.size() + 1
	var back := SIDE - 1.0
	_word(Vector3(11, DECK, 14), "RANGE", 0.009, -PI * 0.5)
	# A low wall keeps the way back from the last gap out of the first lane.
	block(Vector3((20 + SIDE) * 0.5, DECK, RANGE_ENTRY - 0.3), Vector3(SIDE - 20, 1.1, 0.6), DEEP)
	for i in rows:
		var line := lane_center(i)
		_paint(line, Vector2(0.4, BAY_WIDTH - 0.6), DEEP)
		_paint(Vector3((FIRING_LINE + back) * 0.5, DECK, line.z + BAY_WIDTH * 0.5), Vector2(back - FIRING_LINE, 0.16), TEAL)
		block(Vector3(back + 0.5, DECK, line.z), Vector3(1.0, 6.0, BAY_WIDTH - 0.4), DEEP, Lowpoly.PANEL)
		art.strip(Vector3(back - 0.06, DECK + 5.6, line.z - 2.4), Vector3(back - 0.06, DECK + 5.6, line.z + 2.4), 0.14, LAMP, Lowpoly.GLOW, 1.0)
		var text := "%02d M" % DISTANCES[i] if i < DISTANCES.size() else "COVER"
		_sign(Vector3(back - 0.05, DECK + 4.4, line.z), text, 0.018, -PI * 0.5, PALE)
		_word(line + Vector3.LEFT * 1.3, text, 0.008, -PI * 0.5)
		if i < DISTANCES.size():
			_paint(line + Vector3.RIGHT * DISTANCES[i], Vector2(0.5, BAY_WIDTH - 0.6), DEEP)
		else:
			block(line + Vector3.RIGHT * 5.0, Vector3(0.75, 1.4, 5), TEAL)

# --- The pool ------------------------------------------------------------

func _build_pool() -> void:
	_mass(_span(-POOL_SIDE, POOL_SIDE, DECK_EDGE, POOL_NORTH), 0.0, WATER)
	ramp(Vector3(0, DECK, DECK_EDGE), Vector3(0, 0, ARENA_FRONT), POOL_SIDE * 2.0, WATER)
	# The fight starts at this line.
	_paint(Vector3(0, 0, ARENA_FRONT), Vector2(POOL_SIDE * 2.0, 0.5), PALE)
	for x: float in [-28.0, -14.0, 0.0, 14.0, 28.0]:
		_paint(Vector3(x, 0, -52), Vector2(0.6, 64), DEEP)
		_paint(Vector3(x, 0, -84), Vector2(3.0, 0.6), DEEP)
	# Something to hide behind, and two walls to climb when the floor is not safe.
	for side: float in [-1.0, 1.0]:
		block(FIGHT + Vector3(side * 24, 0, 24), Vector3(4, 2, 5), CREAM, Lowpoly.PANEL)
		block(FIGHT + Vector3(side * 17, 0, -24), Vector3(7, 3.2, 3), CREAM, Lowpoly.PANEL)
		block(FIGHT + Vector3(side * 16, 0, -8), Vector3(5, 3.1, 2.5), CREAM, Lowpoly.PANEL)
		block(FIGHT + Vector3(side * 11.25, 0, 1 + side * 8), Vector3(2.5, 6, 12), DEEP, Lowpoly.PANEL)
		for z: float in [-30.0, 6.0]:
			block(FIGHT + Vector3(side * 32, 0, z), Vector3(1.8, 9, 1.8), PALE)
		for z: float in [-28.0, -72.0]:
			_ladder(Vector3(side * (POOL_SIDE - 0.12), 0, z), side)
	block(FIGHT + Vector3(-17, 0, 3), Vector3(5, 2.6, 3), CREAM, Lowpoly.PANEL)

# A pool ladder. Only paint: the walls of the pool are low enough to climb.
func _ladder(foot: Vector3, side: float) -> void:
	for across: float in [-0.5, 0.5]:
		var rail := foot + Vector3.BACK * across
		art.strip(rail + Vector3.UP * 0.4, rail + Vector3.UP * (DECK + 0.9), 0.1, PALE, Lowpoly.PLAIN, 0.0)
		art.strip(rail + Vector3.UP * (DECK + 0.9), rail + Vector3(side * 1.1, DECK + 0.9, 0), 0.1, PALE, Lowpoly.PLAIN, 0.0)
	for i in 5:
		art.strip(foot + Vector3(0, 0.6 + 0.75 * i, -0.5), foot + Vector3(0, 0.6 + 0.75 * i, 0.5), 0.1, PALE, Lowpoly.PLAIN, 0.0)

# --- The walkway ---------------------------------------------------------

# A rail between a shaft and the pool, so neither can be entered by accident.
func _guard(area: Rect2) -> void:
	_mass(area, DECK + 1.2, DEEP)

func _build_west() -> void:
	var x := -(SIDE + POOL_SIDE) * 0.5
	_lip(Vector3(-SIDE, DECK, JUMP_GAP.x + 0.35), Vector3(-POOL_SIDE, DECK, JUMP_GAP.x + 0.35))
	_word(Vector3(x, DECK, JUMP_GAP.x + 3), "JUMP")
	_mass(_span(-SIDE, -POOL_SIDE, JUMP_GAP.y, DASH_GAP.x), DECK, CREAM)
	_lip(Vector3(-SIDE, DECK, DASH_GAP.x + 0.35), Vector3(-POOL_SIDE, DECK, DASH_GAP.x + 0.35))
	_word(Vector3(x, DECK, DASH_GAP.x + 3), "JUMP + DASH")
	for gap: Vector2 in [JUMP_GAP, DASH_GAP]:
		_guard(_span(-POOL_SIDE - 0.6, -POOL_SIDE, gap.x, gap.y))
	_mass(_span(-SIDE, -POOL_SIDE, DASH_GAP.y, NORTH), DECK, CREAM)
	# A wall with only room underneath to slide.
	block(Vector3(x, DECK + DUCT_CLEARANCE, (DUCT.x + DUCT.y) * 0.5), Vector3(SIDE - POOL_SIDE, 5.0, DUCT.x - DUCT.y),
		TEAL, Lowpoly.PANEL, 0.0, 0.0, false)
	art.box(Transform3D(Basis.IDENTITY, Vector3(x, DECK + DUCT_CLEARANCE + 0.15, DUCT.x + 0.02)), Vector3(SIDE - POOL_SIDE, 0.3, 0.1), LAMP, Lowpoly.GLOW, 0.8)
	_paint(Vector3(x, DECK, (DUCT.x + DUCT.y) * 0.5), Vector2(SIDE - POOL_SIDE, DUCT.x - DUCT.y), DEEP)
	slide_sign = _word(Vector3(x, DECK, DUCT.x + 3.5), "SLIDE")
	_plate(Vector3(-53, DECK, -80), 0.0)
	_plate(Vector3(-43, DECK, -86), 0.0)
	_arrow(Vector3(x, DECK, -100), -PI * 0.5)

func _build_north() -> void:
	var z := (NORTH + POOL_NORTH) * 0.5
	var east := -PI * 0.5
	# A ledge to pull up on, a wall to run up, and the drop on the far side.
	_mass(_span(-POOL_SIDE, -30, NORTH, POOL_NORTH), DECK, CREAM)
	_word(Vector3(-33, DECK, z), "MANTLE", 0.009, east)
	_mass(_span(-30, -14, NORTH, POOL_NORTH), LEDGE, TEAL)
	_word(Vector3(-17, LEDGE, z), "CLIMB", 0.009, east)
	_mass(_span(-14, HOVER_GAP.x, NORTH, POOL_NORTH), TOWER, PALE)
	for rise: float in [LEDGE - 0.12, TOWER - 0.12]:
		var face := -30.0 if rise < LEDGE else -14.0
		art.box(Transform3D(Basis.IDENTITY, Vector3(face, rise, z)), Vector3(0.1, 0.24, POOL_NORTH - NORTH), DEEP)
	# Diving boards, out over the pool.
	for board: Vector2 in [Vector2(-22, LEDGE), Vector2(-6, TOWER)]:
		slab(Vector3(board.x, board.y + 0.02, POOL_NORTH + 1.5), Vector2(2.0, 7.0), DEEP, Lowpoly.PLAIN, 0.3)
	_lip(Vector3(HOVER_GAP.x - 0.35, TOWER, NORTH), Vector3(HOVER_GAP.x - 0.35, TOWER, POOL_NORTH))
	hover_sign = _word(Vector3(HOVER_GAP.x - 3.5, TOWER, z), "HOVER", 0.008, east)
	_guard(_span(HOVER_GAP.x, HOVER_GAP.y, POOL_NORTH - 0.6, POOL_NORTH))
	for at: Vector3 in [Vector3(12, 10, -97), Vector3(20, 7, -108)]:
		_plate(at, east)
		art.box(Transform3D(Basis.IDENTITY, Vector3(at.x, (PIT + at.y) * 0.5, at.z)), Vector3(0.4, at.y - PIT, 0.4), DEEP)
	_mass(_span(HOVER_GAP.y, POOL_SIDE, NORTH, POOL_NORTH), DECK, CREAM)
	_lip(Vector3(HOVER_GAP.y + 0.35, DECK, NORTH), Vector3(HOVER_GAP.y + 0.35, DECK, POOL_NORTH))

func _build_east() -> void:
	var x := (SIDE + POOL_SIDE) * 0.5
	_mass(_span(POOL_SIDE, SIDE, NORTH, LAST_GAP.x), DECK, CREAM)
	_arrow(Vector3(x, DECK, -98), PI)
	_word(Vector3(x, DECK, -89), "WALL KICK", 0.008, PI)
	# Six metres apart, with a line for every three metres up.
	for side: float in [-1.0, 1.0]:
		block(Vector3(x + side * 3.5, DECK, -75), Vector3(1, 12, 22), TEAL, Lowpoly.PANEL)
		for rise: float in [3.0, 6.0, 9.0]:
			art.box(Transform3D(Basis.IDENTITY, Vector3(x + side * 2.98, DECK + rise, -75)), Vector3(0.08, 0.14, 22), LAMP, Lowpoly.GLOW, 0.7)
	# Up a slope, and off the end of it.
	ramp(Vector3(x, DECK, -56), Vector3(x, DECK * 2.0, DIVE_TOP.x), SIDE - POOL_SIDE, TEAL)
	_mass(_span(POOL_SIDE, SIDE, DIVE_TOP.x, DIVE_TOP.y), DECK * 2.0, TEAL, DECK)
	_lip(Vector3(POOL_SIDE, DECK * 2.0, DIVE_TOP.y - 0.35), Vector3(SIDE, DECK * 2.0, DIVE_TOP.y - 0.35))
	_word(Vector3(x, DECK * 2.0, DIVE_TOP.y - 3), "DIVE", 0.009, PI)
	_plate(Vector3(54, DECK, -23), PI)
	_lip(Vector3(POOL_SIDE, DECK, LAST_GAP.x - 0.35), Vector3(SIDE, DECK, LAST_GAP.x - 0.35))
	_guard(_span(POOL_SIDE, POOL_SIDE + 0.6, LAST_GAP.x, LAST_GAP.y))

func _plate(at: Vector3, yaw: float) -> void:
	lane_plates.append(Transform3D(Basis(Vector3.UP, yaw), at))

# --- Falling -------------------------------------------------------------

# A fall goes back to the last of these the player stood on. Flying over one does
# not count. The transform is where to start again, and which way to look.
func _station(area: Rect2, height: float, start: Vector2, yaw: float) -> void:
	_stations[AABB(Vector3(area.position.x, height - 0.25, area.position.y), Vector3(area.size.x, 0.5, area.size.y))] = \
		Transform3D(Basis(Vector3.UP, yaw), Vector3(start.x, height + 0.02, start.y))

func _build_stations() -> void:
	var x := (SIDE + POOL_SIDE) * 0.5
	var z := (NORTH + POOL_NORTH) * 0.5
	var east := -PI * 0.5
	_station(_span(-SIDE, -POOL_SIDE, DECK_EDGE, SOUTH), DECK, Vector2(-x, 4), 0.0)
	_station(_span(-POOL_SIDE, SIDE, DECK_EDGE, SOUTH), DECK, Vector2(0, 8), 0.0)
	_station(_span(-SIDE, -POOL_SIDE, JUMP_GAP.y, DASH_GAP.x), DECK, Vector2(-x, -15), 0.0)
	_station(_span(-SIDE, -POOL_SIDE, DASH_GAP.y, DUCT.y), DECK, Vector2(-x, -47), 0.0)
	_station(_span(-SIDE, -POOL_SIDE, DUCT.y, NORTH), DECK, Vector2(-x, -66), 0.0)
	_station(_span(-POOL_SIDE, -30, NORTH, POOL_NORTH), DECK, Vector2(-37, z), east)
	_station(_span(-30, -14, NORTH, POOL_NORTH), LEDGE, Vector2(-27, z), east)
	_station(_span(-14, HOVER_GAP.x, NORTH, POOL_NORTH), TOWER, Vector2(-11, z), east)
	_station(_span(HOVER_GAP.y, SIDE, NORTH, POOL_NORTH), DECK, Vector2(x, z), PI)
	_station(_span(POOL_SIDE, SIDE, POOL_NORTH, DIVE_TOP.x), DECK, Vector2(x, -90), PI)
	_station(_span(POOL_SIDE, SIDE, DIVE_TOP.x, DIVE_TOP.y), DECK * 2.0, Vector2(x, -45), PI)
	_station(_span(POOL_SIDE, SIDE, DIVE_TOP.y, LAST_GAP.x), DECK, Vector2(x, -36), PI)
	_station(_span(-POOL_SIDE, POOL_SIDE, ARENA_FRONT, POOL_NORTH), 0.0, Vector2(0, ARENA_FRONT - 3), 0.0)

func retry_at(feet: Vector3, previous: Transform3D) -> Transform3D:
	for bounds in _stations:
		if bounds.has_point(feet):
			return _stations[bounds]
	return previous

# --- Around it -----------------------------------------------------------

func _build_wall() -> void:
	var middle := (SOUTH + NORTH) * 0.5
	var length := SOUTH - NORTH
	for side: float in [-1.0, 1.0]:
		_outer(Vector3(side * (SIDE + 1.0), 0, middle), Vector3(2, 0, length + 4))
		_outer(Vector3(0, 0, middle + side * (length * 0.5 + 1.0)), Vector3(SIDE * 2.0, 0, 2))
		# Tall panes with nothing but light behind them.
		for z: float in [-104.0, -90.0, -76.0, -62.0, -48.0, -34.0, -20.0]:
			art.box(Transform3D(Basis.IDENTITY, Vector3(side * SIDE, DECK + 6.0, z)), Vector3(0.12, 5.0, 3.6), LAMP, Lowpoly.GLOW, 0.85)

# Tile to head height and paint over it. What nobody sees goes on up.
func _outer(at: Vector3, size: Vector3) -> void:
	for band: Array in [[PIT, DECK + 2.4, TEAL], [DECK + 2.4, DECK + 2.8, DEEP], [DECK + 2.8, WALL_TOP, CREAM]]:
		var low: float = band[0]
		var high: float = band[1]
		art.box(Transform3D(Basis.IDENTITY, at + Vector3.UP * (low + high) * 0.5), size + Vector3.UP * (high - low), band[2], Lowpoly.PANEL)
	solid(at + Vector3.UP * 30.0, size + Vector3.UP * 100.0).set_meta("perimeter", true)

# Nothing drops in here by itself.
func _build_spawn_points() -> void:
	pass

# Plain towers past the walls, half gone in the haze.
func _build_outside() -> void:
	for spot: Vector4 in [Vector4(-40, -190, 22, 60), Vector4(34, -230, 30, 96), Vector4(150, -120, 26, 48),
			Vector4(-160, -60, 34, 74), Vector4(170, 20, 24, 84), Vector4(-130, 90, 28, 40)]:
		art.box(Transform3D(Basis.IDENTITY, Vector3(spot.x, spot.w * 0.5, spot.y)), Vector3(spot.z, spot.w, spot.z * 0.6), DEEP)

func _drifting_dust() -> void:
	super()
	motes.position.z = (SOUTH + NORTH) * 0.5
	motes.amount = 900

func combat_arena_bounds() -> AABB:
	return AABB(FIGHT - Vector3(ARENA_WIDTH, 0, ARENA_DEPTH) * 0.5, Vector3(ARENA_WIDTH, 32.0, ARENA_DEPTH))
