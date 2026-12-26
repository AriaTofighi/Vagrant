extends "res://spaces/realm.gd"

# Practice: a drained swimming pool under a flat evening sky, built from the same
# low-poly pieces as the Spaces. Nothing hurts outside the pool.
#   South   the deck, with the spawn, the weapon pads, three blocks to jump up
#           and the firing range on the east side
#   Middle  the pool. A slope leads down to its floor, where the squad stands
#   Round   a walkway with one move after another, clockwise from the south-west:
#           a jump, a dash, a low wall to slide under, a ledge to mantle, a wall to
#           climb, a long gap, two walls to kick between, a drop to dive
#           off, and one more dash back to the deck
# The gaps are shafts. Falling into one puts the player back in front of it. The
# map is in maps/practice.json, in groups with these names.

# --- Measurements --------------------------------------------------------

# Where the map in maps/practice.json has things. Nothing here moves a piece. The
# checks run the course by these, so change them together with the map.

# How high the deck and the walkway stand over the floor of the pool.
const DECK := 4.0
const LEDGE := 7.0
const TOWER := 13.5

# The walkway runs between the pool and the outer wall.
const POOL_SIDE := 38.0
const DECK_EDGE := -6.0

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
# rest take a jump and a dash.
const JUMP_GAP := Vector2(DECK_EDGE, -13.0)
const DASH_GAP := Vector2(-29.0, -44.0)
const LONG_GAP := Vector2(2.0, 26.0)
const LAST_GAP := Vector2(-20.0, DECK_EDGE)

const DUCT := Vector2(-58.0, -62.0)
const DIVE_TOP := Vector2(-46.0, -38.0)

const HAZE := Color("d6c5a0")

# Set for the benchmark, which keeps the squad fighting for the whole lap.
var benchmark_runway := false
# A fall ends this far under the lowest place to start again.
const FALL := 6.0
# How low the player can be before that.
var retry_height := -FALL
var _retro := true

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

func lane_center(index: int) -> Vector3:
	return Vector3(FIRING_LINE, DECK, RANGE_ENTRY + BAY_WIDTH * (index + 0.5))

# --- Falling -------------------------------------------------------------

# A fall goes back to the last retry spot the player stood on. Flying over one
# does not count. The transform is where to start again, and which way to look.
func retry_at(feet: Vector3, previous: Transform3D) -> Transform3D:
	for each in retries:
		if each[0].has_point(feet):
			return each[1]
	return previous

# --- Around it -----------------------------------------------------------

# The map has its own.
func _build_wall() -> void:
	pass

# Nothing drops in here by itself.
func _build_spawn_points() -> void:
	var lowest := INF
	for each in retries:
		lowest = minf(lowest, each[0].get_center().y)
	retry_height = (lowest if lowest < INF else start.origin.y) - FALL

func _drifting_dust() -> void:
	super()
	motes.position.z = -39.0
	motes.amount = 900

func combat_arena_bounds() -> AABB:
	return fight
