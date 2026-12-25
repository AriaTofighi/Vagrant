extends "res://spaces/realm.gd"

# The White Room. Floor, haze and background are one white, so there is no
# horizon. What shows distance is the grid underfoot, the shadows, and a few
# black and white pieces that fade out with the haze:
#   North      a black doorway with nothing behind it, and a low stepped stage
#   East       a stair that stops in the air, and blocks that carry on from it
#   West       black bars, each a jump taller than the last
#   South      a black cube hanging over a plinth
#   Southeast  one door after another, each smaller
#   The rest   floating slabs, in jumps of about two metres
const Rules = preload("res://spaces/white_rules.gd")
const Edge = preload("res://art/white_edge.gdshader")

# How bright lit floor is, as the screen shows it. The retro picture has 36
# levels, and landing exactly on one keeps its dither off the plain white.
const PAPER := 34.0 / 36.0
# The floor's own paint. Whole 255ths, which is how the mesh stores it.
const FLOOR_PAINT := 241.0 / 255.0
# Pieces are a little darker, since an upright face can turn right to the sun.
const PIECE_PAINT := 0.93
# How much of the light comes from everywhere. The rest makes the shadows.
const FILL := 0.55
const SUN_HEIGHT := 42.0
# Where bloom starts. Lit white stays well below it.
const BLOOM := 1.25
const WHITE := Color(PIECE_PAINT, PIECE_PAINT, PIECE_PAINT)
const BLACK := Color("1b1c20")
const RIM := 0.28

# Pieces a machine would hit its head on.
var _overhead: Array[AABB] = []

func _init() -> void:
	title = "The White Room"
	bright = true

func _make_districts() -> Districts:
	return Rules.new()

# What the sun has to add for lit floor to match the haze.
static func sun_energy() -> float:
	var paper := Color(PAPER, PAPER, PAPER).srgb_to_linear().r
	return (paper / pow(FLOOR_PAINT, 2.2) - FILL) / sin(deg_to_rad(SUN_HEIGHT))

func _dress_space() -> void:
	haze(Color(PAPER, PAPER, PAPER), 0.0075)
	atmosphere.tonemap_exposure = 1.0
	atmosphere.glow_hdr_threshold = BLOOM
	atmosphere.glow_intensity = 0.35
	atmosphere.ambient_light_color = Color.WHITE
	atmosphere.ambient_light_energy = FILL
	# From ahead and to the right, so the player starts among long shadows and sees
	# the dark side of everything.
	sun.rotation_degrees = Vector3(-SUN_HEIGHT, 150.0, 0.0)
	sun.light_color = Color.WHITE
	sun.light_energy = sun_energy()
	sun.shadow_blur = 0.35
	sun.directional_shadow_max_distance = 130.0
	art.material.set_shader_parameter("line_tint", Color("101114"))

# --- Pieces --------------------------------------------------------------

func _white(of: float) -> Color:
	return Color(of, of, of)

# A white top with a black outline, so its edge shows against white floor.
func _tablet(foot: Vector3, size: Vector3, route := true) -> void:
	art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * (size.y - 0.03) * 0.5), size - Vector3.UP * 0.03, BLACK)
	art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * (size.y - 0.1)), Vector3(size.x - RIM * 2.0, 0.2, size.z - RIM * 2.0), WHITE, Lowpoly.GRID)
	if route:
		# White sides, inside the black corners.
		var tall := size.y - RIM * 2.0
		art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * size.y * 0.5), Vector3(size.x + 0.04, tall, size.z - RIM * 2.0), WHITE)
		art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * size.y * 0.5), Vector3(size.x - RIM * 2.0, tall, size.z + 0.04), WHITE)
	solid(foot + Vector3.UP * size.y * 0.5, size)
	if route:
		register_obstacle(foot + Vector3.UP * size.y * 0.5, size)
	else:
		_over(foot, size)

# A slab with nothing holding it up, by the middle of its top.
func _afloat(top: Vector3, size: Vector2) -> void:
	_tablet(top + Vector3.DOWN * 0.9, Vector3(size.x, 0.9, size.y), false)

func _over(foot: Vector3, size: Vector3) -> void:
	_overhead.append(AABB(foot - Vector3(size.x, 0, size.z) * 0.5, size))

func _pads(at: Vector3, apart: Vector2) -> void:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		drop_pad(at + Vector3(corner.x * apart.x, 0, corner.y * apart.y))

# Two posts and a lintel, along x, by the middle of the opening.
func _door(at: Vector3, opening: Vector2, thick: float, tint: Color) -> void:
	for side: float in [-1.0, 1.0]:
		block(at + Vector3.RIGHT * side * (opening.x + thick) * 0.5, Vector3(thick, opening.y, thick), tint)
	block(at + Vector3.UP * opening.y, Vector3(opening.x + thick * 2.0, thick, thick), tint, Lowpoly.PLAIN, 0.0, 0.0, false)
	_over(at + Vector3.UP * opening.y, Vector3(opening.x + thick * 2.0, thick, thick))

# White steps on a black ramp. The ramp is what feet meet, halfway up each step.
func _stairs(from: Vector3, to: Vector3, width: float, steps: int) -> void:
	ramp(from, to, width, BLACK)
	var along := to - from
	var run := along.slide(Vector3.UP).length() / steps
	for i in steps:
		var top := from + along * ((i + 0.5) / steps)
		art.box(Transform3D(Basis.IDENTITY, top + Vector3.DOWN * 0.12), Vector3(width - RIM * 2.0, 0.36, run), WHITE)
	for i in 6:
		var foot := from + along * ((i + 0.5) / 6.0)
		_over(foot + Vector3.DOWN * 1.5, Vector3(width, 2.0, absf(along.z) / 6.0))

# --- The map -------------------------------------------------------------

func _build_space() -> void:
	# One sheet that runs on past the wall until the haze has it.
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, -1, 0)), Vector3(1200, 2, 1200), _white(FLOOR_PAINT), Lowpoly.GRID)
	solid(Vector3(0, -1, 0), Vector3(260, 2, 260))
	_edge()
	_north()
	_east()
	_west()
	_south()
	_floating()
	# Slabs in the proportions one, four and nine, each a place to break a line.
	for at: Vector3 in [Vector3(-30, 0, -30), Vector3(34, 0, -26), Vector3(-38, 0, 18), Vector3(36, 0, 32), Vector3(-22, 0, 48)]:
		block(at, Vector3(6.4, 14.4, 1.6), BLACK)
	for at: Vector3 in [Vector3(48, 0, 4), Vector3(-46, 0, -10), Vector3(22, 0, 52)]:
		block(at, Vector3(1.6, 14.4, 6.4), BLACK)

func _edge() -> void:
	var paint := ShaderMaterial.new()
	paint.shader = Edge
	var diagonal := (ARENA_HALF + RIM_STRAIGHT_HALF) / sqrt(2.0)
	var bevel := (ARENA_HALF - RIM_STRAIGHT_HALF) * sqrt(2.0)
	for i in 8:
		var yaw := i * PI * 0.25
		var sheet := PlaneMesh.new()
		sheet.size = Vector2(RIM_STRAIGHT_HALF * 2.0 if i % 2 == 0 else bevel, 3.0)
		var part := MeshInstance3D.new()
		part.mesh = sheet
		part.material_override = paint
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
		part.rotation.y = yaw
		part.position = Basis(Vector3.UP, yaw) * Vector3(0, 0.03, 1.5 - (ARENA_HALF if i % 2 == 0 else diagonal))

func _north() -> void:
	_door(Vector3(0, 0, -76), Vector2(20, 32), 5.0, BLACK)
	_tablet(Vector3(50, 0, -62), Vector3(26, 2.1, 22))
	_tablet(Vector3(50, 2.1, -62), Vector3(14, 2.1, 12), false)
	_pads(Vector3(50, 2.1, -62), Vector2(10, 8.5))
	_pads(Vector3(50, 4.2, -62), Vector2(4, 3))

func _east() -> void:
	_stairs(Vector3(72, 0, 34), Vector3(72, 12, 11), 8.0, 30)
	_afloat(Vector3(72, 12, 4), Vector2(14, 14))
	_pads(Vector3(72, 12, 4), Vector2(4, 4))
	_afloat(Vector3(72, 14, -11), Vector2(8, 8))
	_afloat(Vector3(72, 16, -23), Vector2(9, 9))
	# The same stair again, upside down, where nobody can use it.
	var from := Vector3(20, 46, -52)
	for i in 24:
		art.box(Transform3D(Basis.IDENTITY, from + Vector3(0, -0.5 * i, 0.9 * i)), Vector3(8, 0.5, 0.9), BLACK)

func _west() -> void:
	var tall: Array[float] = [2.1, 4.2, 6.3, 8.4, 10.5]
	for i in tall.size():
		block(Vector3(-74, 0, 27 - 13 * i), Vector3(7.5, tall[i], 7.5), BLACK)
		drop_pad(Vector3(-74, tall[i], 27 - 13 * i))
	# And one that no jump will reach.
	block(Vector3(-74, 0, -38), Vector3(7.5, 40, 7.5), BLACK)

func _south() -> void:
	_tablet(Vector3(0, 0, 76), Vector3(20, 2.1, 20))
	_pads(Vector3(0, 2.1, 76), Vector2(7, 7))
	block(Vector3(0, 13, 76), Vector3(14, 14, 14), BLACK, Lowpoly.PLAIN, 0.0, 0.0, false)
	for i in 4:
		var share := 1.0 - 0.2 * i
		_door(Vector3(58, 0, 50 + 11 * i), Vector2(13, 15) * share, 1.4, BLACK if i % 2 == 0 else WHITE)

func _floating() -> void:
	# Northwest, up to a wide floor.
	_afloat(Vector3(-20, 2.1, -56), Vector2(8, 8))
	_afloat(Vector3(-31, 4.2, -61), Vector2(8, 8))
	_afloat(Vector3(-42, 6.3, -58), Vector2(8, 8))
	_afloat(Vector3(-56, 8.4, -62), Vector2(14, 14))
	_pads(Vector3(-56, 8.4, -62), Vector2(4, 4))
	_afloat(Vector3(-46, 10.5, -74), Vector2(8, 8))
	# Southwest, out to one side and lower.
	_afloat(Vector3(-32, 2.1, 66), Vector2(8, 8))
	_afloat(Vector3(-43, 4.2, 62), Vector2(8, 8))
	_afloat(Vector3(-57, 6.3, 60), Vector2(14, 14))
	_pads(Vector3(-57, 6.3, 60), Vector2(4, 4))

func _build_spawn_points() -> void:
	super()
	ground_spawn_points.assign(ground_spawn_points.filter(_open_above))

func _open_above(at: Vector3) -> bool:
	for piece in _overhead:
		var near := piece.grow(0.6)
		if at.x > near.position.x and at.x < near.end.x and at.z > near.position.z and at.z < near.end.z \
				and piece.end.y > at.y + 0.2 and piece.position.y < at.y + 5.4:
			return false
	return true

# A few shapes far outside, almost gone in the haze.
func _build_outside() -> void:
	for spot: Vector4 in [Vector4(-70, -230, 26, 120), Vector4(180, -170, 34, 60), Vector4(240, 60, 20, 150), Vector4(-220, 90, 44, 44), Vector4(60, 250, 24, 90)]:
		art.box(Transform3D(Basis.IDENTITY, Vector3(spot.x, spot.w * 0.5, spot.y)), Vector3(spot.z, spot.w, spot.z * 0.3), BLACK)

# Black specks instead of dust in the light.
func _drifting_dust() -> void:
	super()
	motes.amount = 700
	var speck := (motes.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	speck.albedo_color = Color(0, 0, 0, 0.45)
