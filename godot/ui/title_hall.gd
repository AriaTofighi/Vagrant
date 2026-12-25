extends Node3D

# The place behind the main menu. A strip of motherboard hangs in the dark
# between server racks and ends at a doorway into plain white: the three Spaces
# of a run, seen from outside. Built from the same shapes and paint as they are.
# The Wanderer stands at the origin and the doorway is straight ahead, along -z.
const Kit = preload("res://art/kit.gd")
const Lowpoly = preload("res://art/lowpoly.gd")
const Server = preload("res://spaces/server_central.gd")
const Memory = preload("res://spaces/memory_lane.gd")
const White = preload("res://spaces/white_room.gd")
# Server Central's dark with a little of the green void in it.
const DARK := Color("0b171c")
const HAZE := .012
const WALL := -41.0
const DOOR := Vector2(4.4, 9.0)
const STEP := .5
const STEPS := 3
const SILL := STEP * STEPS
const BOARD_HALF := 4.5
const BOARD_NEAR := 12.0
const RACK_FACE := 9.0
const WALKWAY := 12.0
# Everything goes down this far, and up until the dark has it.
const DEEP := 40.0
const TALL := 80.0

var art := Lowpoly.new(1986)
var atmosphere := Environment.new()
# The light that falls out of the doorway.
var beam := SpotLight3D.new()
var _spill := OmniLight3D.new()

func _ready() -> void:
	_build_racks()
	_build_wall()
	_build_board()
	art.flush(self)
	_build_light()
	# The boots need something to stand on.
	var floor_body := StaticBody3D.new()
	Kit.hull(floor_body, Vector3.DOWN * .5, Vector3(BOARD_HALF * 2.0, 1.0, 8.0))
	add_child(floor_body)

func _place(at: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, at)

func _build_racks() -> void:
	var height := TALL + DEEP
	var middle := (TALL - DEEP) * .5
	for side: float in [-1.0, 1.0]:
		for i in 4:
			var z := 2.0 - 14.0 * i
			art.box(_place(Vector3(side * (RACK_FACE + 6.5), middle, z)), Vector3(13, height, 12),
				Server.RACK if i % 2 else Server.RACK_COLD, Lowpoly.RACK)
			# Another row shows through the gaps.
			art.box(_place(Vector3(side * (RACK_FACE + 23.0), middle, z - 7.0)), Vector3(13, height, 12), Server.RACK, Lowpoly.RACK)
		# The lit edges of the walkways run to the doorway, like the board's.
		var inner := side * (RACK_FACE - 3.0)
		var length := BOARD_NEAR - WALL
		var z_middle := (BOARD_NEAR + WALL) * .5
		art.box(_place(Vector3(side * (RACK_FACE - 1.5), WALKWAY - .3, z_middle)), Vector3(3, .6, length), Server.DECK, Lowpoly.GRATE)
		art.strip(Vector3(inner, WALKWAY - .3, BOARD_NEAR), Vector3(inner, WALKWAY - .3, WALL), .12, Server.LIGHT, Lowpoly.GLOW, .9)

# A blank wall with one opening. The white fills the opening from behind.
func _build_wall() -> void:
	var half := DOOR.x * .5
	var wide := RACK_FACE + 4.0 - half
	var top := SILL + DOOR.y
	for side: float in [-1.0, 1.0]:
		art.box(_place(Vector3(side * (half + wide * .5), (TALL - DEEP) * .5, WALL - 1.0)), Vector3(wide, TALL + DEEP, 2), Server.STEEL, Lowpoly.PANEL)
		art.box(_place(Vector3(side * (half + .3), SILL + DOOR.y * .5, WALL - .7)), Vector3(.6, DOOR.y, 2), White.BLACK)
	art.box(_place(Vector3(0, (top + TALL) * .5, WALL - 1.0)), Vector3(DOOR.x, TALL - top, 2), Server.STEEL, Lowpoly.PANEL)
	art.box(_place(Vector3(0, (SILL - DEEP) * .5, WALL - 1.0)), Vector3(DOOR.x, SILL + DEEP, 2), Server.STEEL, Lowpoly.PANEL)
	art.box(_place(Vector3(0, top + .3, WALL - .7)), Vector3(DOOR.x + 1.2, .6, 2), White.BLACK)
	# Bright enough to stay pure white through the haze.
	art.box(_place(Vector3(0, SILL + DOOR.y * .5, WALL - 2.6)), Vector3(DOOR.x + 1.0, DOOR.y + 1.0, 1), Color.WHITE, Lowpoly.GLOW, 2.4)
	# White steps with black edges, as in the White Room.
	for i in STEPS:
		var out := (STEPS - i) * 1.1
		var size := Vector3(DOOR.x + 1.2 + (STEPS - 1 - i) * 1.4, STEP, out)
		var middle := Vector3(0, STEP * (i + .5), WALL + out * .5)
		art.box(_place(middle), size, White.BLACK)
		art.box(_place(middle + Vector3.UP * .02), Vector3(size.x - .3, STEP, size.z - .15), White.WHITE)
		art.box(_place(middle + Vector3.BACK * .02), Vector3(size.x - .3, STEP - .16, size.z), White.WHITE)

func _build_board() -> void:
	var length := BOARD_NEAR - WALL
	var middle := (BOARD_NEAR + WALL) * .5
	art.box(_place(Vector3(0, -.5, middle)), Vector3(BOARD_HALF * 2.0, 1, length), Memory.BOARD, Lowpoly.CIRCUIT)
	for side: float in [-1.0, 1.0]:
		var edge := side * BOARD_HALF
		art.strip(Vector3(edge, -.1, BOARD_NEAR), Vector3(edge, -.1, WALL), .12, Memory.EDGE, Lowpoly.GLOW, .8)
		# Low rows of memory, on edge in their slots.
		for z: float in [-14.0, -23.0, -32.0]:
			var foot := Vector3(side * 3.6, 0, z)
			art.box(_place(foot + Vector3.UP * .7), Vector3(.3, 1.4, 7), Memory.CARD)
			art.box(_place(foot + Vector3.UP * .12), Vector3(.5, .24, 7.3), Memory.SHADOW)
			art.box(_place(foot + Vector3.UP * .32), Vector3(.34, .16, 6.6), Memory.CONTACT)
			for i in 4:
				art.box(_place(foot + Vector3(0, .88, (i - 1.5) * 1.7)), Vector3(.42, .7, 1.2), Memory.CHIP)

func _build_light() -> void:
	atmosphere.background_mode = Environment.BG_COLOR
	atmosphere.background_color = DARK
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.ambient_light_color = Color("9db4d6")
	atmosphere.ambient_light_energy = .5
	atmosphere.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	atmosphere.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# The dark hides where the racks and the wall end, so it stays on at every
	# quality. It costs next to nothing.
	atmosphere.fog_enabled = true
	atmosphere.fog_light_color = DARK
	atmosphere.fog_light_energy = 1.0
	atmosphere.fog_sun_scatter = 0.0
	atmosphere.fog_density = HAZE
	atmosphere.fog_height = 24.0
	atmosphere.fog_height_density = -.03
	atmosphere.glow_intensity = .5
	atmosphere.glow_hdr_threshold = 1.1
	# A long, low throw, so the Wanderer's shadow reaches back past the camera.
	beam.light_color = Color("eaf4ff")
	beam.light_energy = 8.0
	beam.spot_range = 70.0
	beam.spot_attenuation = .5
	beam.spot_angle = 40.0
	beam.spot_angle_attenuation = .6
	beam.shadow_blur = .5
	add_child(beam)
	beam.transform = Transform3D(Basis.looking_at(Vector3(0, -6.0, 34.0)), Vector3(0, 6.5, WALL + 1.0))
	# The steps are outside that cone.
	_spill.light_color = beam.light_color
	_spill.light_energy = 3.0
	_spill.omni_range = 16.0
	add_child(_spill)
	_spill.position = Vector3(0, 5.0, WALL + 2.5)

# The four corners of the opening, for framing it.
func doorway() -> Array[Vector3]:
	var half := DOOR.x * .5
	return [to_global(Vector3(-half, SILL, WALL)), to_global(Vector3(half, SILL, WALL)),
		to_global(Vector3(-half, SILL + DOOR.y, WALL)), to_global(Vector3(half, SILL + DOOR.y, WALL))]
