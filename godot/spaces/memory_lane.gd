extends "res://spaces/realm.gd"

# A motherboard hanging in a green void. Chips, heat sinks and capacitors stand
# around an open middle and make three levels, at 5, 10 and 16 m. Electrical
# buses join them. A bus is the quick way round and also the danger, so every
# platform has a ramp, some steps or a jump as well. The map is in
# maps/memory_lane.json, in groups with these names.
#   North       the processor, with its heat sink behind
#   North-east  a tower with capacitors for steps
#   East        a chip on a chip
#   South-east  two giant capacitors
#   South       a memory controller, between rows of memory
#   South-west  three storeys of ramps
#   West        a bank of memory with a deck across it
#   North-west  a card on legs
const Rules = preload("res://spaces/memory_rules.gd")

const BOARD := Color("17472d")
const VOID := Color("0f3a24")
# The title hall shares these.
const SHADOW := Pieces.SOCKET
const CHIP := Pieces.CHIP
const CARD := Pieces.CARD
const EDGE := Pieces.EDGE
const CONTACT := Pieces.CONTACT

func _init() -> void:
	title = "Memory Lane"

func _make_districts() -> Districts:
	return Rules.new()

func _dress_space() -> void:
	haze(VOID, 0.0042)
	atmosphere.ambient_light_color = Color("8fd6b0")
	atmosphere.ambient_light_energy = 0.62
	sun.rotation_degrees = Vector3(-52.0, -152.0, 0.0)
	sun.light_color = Color("d6ffe6")
	sun.light_energy = 1.05
