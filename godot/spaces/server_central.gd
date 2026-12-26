extends "res://spaces/realm.gd"

# Server Central. A hall of racks taller than the light reaches, around an open
# floor. The map in maps/server_central.json repeats one quarter four times, so the
# four sides differ only in what stands at the end of them:
#   North  a pale tower with three bright seams
#   West   a trunk of cables that comes down out of the dark
#   South  racks and nothing else
#   East   three cooling stacks
# Walkways run round the outer half on two levels. The lower one is a square and
# the upper one two long arcs, with gaps to jump in both.
const Rules = preload("res://spaces/server_rules.gd")
const RACK := Pieces.RACK
const RACK_COLD := Pieces.RACK_COLD
const STEEL := Pieces.STEEL
const DECK := Pieces.DECK
const LIGHT := Pieces.LIGHT
const FOG := Color("0d1420")

func _init() -> void:
	title = "Server Central"

func _make_districts() -> Districts:
	return Rules.new()

func _dress_space() -> void:
	haze(FOG, 0.0055)
	# The racks fade out on the way up, so nobody finds the ceiling.
	atmosphere.fog_height = 24.0
	atmosphere.fog_height_density = -0.03
	atmosphere.ambient_light_color = Color("9db4d6")
	atmosphere.ambient_light_energy = 0.75
	sun.rotation_degrees = Vector3(-66.0, 24.0, 0.0)
	sun.light_color = Color("d6e6ff")
	sun.light_energy = 1.05

func _build_space() -> void:
	_build_rails()

# What the laser emitters run along.
func _build_rails() -> void:
	var track := Rules.TRACK
	var cut := Rules.TRACK_CUT - track
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		for off: float in [-0.7, 0.7]:
			var out := track + off
			art.strip(frame * Vector3(-cut, 0.1, -out), frame * Vector3(cut, 0.1, -out), 0.22, RACK, Lowpoly.PLAIN, 0.0)
			art.strip(frame * Vector3(cut, 0.1, -out), frame * Vector3(out, 0.1, -cut), 0.22, RACK, Lowpoly.PLAIN, 0.0)

func _drifting_dust() -> void:
	super()
	motes.amount = 700
	((motes.draw_pass_1 as QuadMesh).material as StandardMaterial3D).albedo_color = Color(0.70, 0.84, 1.0, 0.40)
