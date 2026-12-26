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
# The map is in maps/the_white_room.json.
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
const BLACK := Pieces.BLACK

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

func _build_space() -> void:
	_edge()

# A dark line on the floor along the wall, wherever someone comes near it.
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

# Black specks instead of dust in the light.
func _drifting_dust() -> void:
	super()
	motes.amount = 700
	var speck := (motes.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	speck.albedo_color = Color(0, 0, 0, 0.45)
