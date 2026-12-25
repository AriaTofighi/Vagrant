extends Node3D

const Kit = preload("res://art/kit.gd")
const Weapon = preload("res://combat/weapon.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const RADIUS := 1.42
const TITLES := ["CARBINE", "LEVER SHOTGUN", "BOW", "BLASTER"]
const TINTS := [Kit.CYAN, Kit.GOLD, Kit.WHITE, Color("9465ff")]
const ACROSS := [-3.25, 3.25, -7.1, 7.1]

var kind: Weapon.Kind
var display := Node3D.new()
var title := Label3D.new()
var clock := 0.0
var occupied := false

func _init(item: Weapon.Kind, source: Node3D) -> void:
	kind = item
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var accent: Color = TINTS[kind]
	position = Vector3(ACROSS[kind], 4, 3.5)
	# Low tile with a lane mark in the weapon's color.
	var base := CylinderMesh.new()
	base.radial_segments = 8
	base.top_radius = RADIUS - .035
	base.bottom_radius = RADIUS
	base.height = .04
	var tile := MeshInstance3D.new()
	tile.mesh = base
	tile.material_override = Kit.material(Color("2d555d"))
	tile.position.y = .01
	tile.rotation.y = PI / 8
	add_child(tile)
	Kit.box(self, Vector3(0, .032, 1.02), Vector3(.9, .008, .12), accent, .45)
	for side: float in [-1.0, 1.0]:
		Kit.box(self, Vector3(side * .59, .032, 1.02), Vector3(.12, .008, .12), Kit.PEARL)
	add_child(display)
	var preview := source.duplicate() as Node3D
	display.add_child(preview)
	preview.show()
	preview.position = Vector3(0, 0, .5)
	display.scale = Vector3.ONE * 1.9
	title.text = TITLES[kind]
	title.font = DISPLAY
	title.font_size = 64
	title.pixel_size = .0038
	title.modulate = accent
	title.outline_modulate = Kit.INK
	title.outline_size = 15
	title.position = Vector3.UP * .57
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(title)
	_process(0.0)

func contains(feet: Vector3) -> bool:
	var offset := feet - position
	return absf(offset.y) < .12 and Vector2(offset.x, offset.z).length_squared() <= RADIUS * RADIUS

func set_occupied(value: bool) -> void:
	occupied = value
	display.visible = not occupied
	title.visible = not occupied

func _process(dt: float) -> void:
	clock += dt
	display.position.y = 1.14 + .085 * sin(clock * 2.4)
	display.rotation = Vector3(.14, -PI * .5 + .42 * sin(clock * 1.15), .06)
