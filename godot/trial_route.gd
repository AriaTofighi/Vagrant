extends Node3D

const Kit = preload("res://art/kit.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
# Keep the circuit outside the range of the arena camera and grapple.
const START := Vector3(800, 4, 0)
const GATES: Array[Vector3] = [
	Vector3(0, 0, -26), Vector3(0, 0, -86), Vector3(0, 0, -126),
	Vector3(38, 3.4, -140), Vector3(98, 3.4, -140),
	Vector3(112, 3.4, -103), Vector3(112, 0, -39),
	Vector3(94, 0, 0), Vector3(52, 0, 0), Vector3(16, 0, 0)
]
const NAMES: Array[String] = ["Underpass", "First swing", "High turn", "Vault", "Wall line",
	"Drop", "Return swing", "Hairpin", "Low bridge", "Finish"]
const DIRECTIONS: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD,
	Vector3.RIGHT, Vector3.RIGHT, Vector3.BACK, Vector3.BACK,
	Vector3.LEFT, Vector3.LEFT, Vector3.LEFT]
const HALF_WIDTH := 9.0
const HEIGHT := 15.0
var sockets: Dictionary[Vector3, int] = {}
var _frames: Array[Node3D] = []
var _labels: Array[Label3D] = []

func _ready() -> void:
	position = START
	# First straight, 32 m swing gap, then a wide turning apron.
	_deck(0, -15, 22, 48)
	_beam(Vector3(0, 0, -16))
	_anchor(0, 20, -55)
	_deck(0, -99, 22, 56)
	_deck(7, -140, 40, 26)
	_anchor(10, 18, -130)
	# The inside lane climbs a mantle. The outside lane has a lower step.
	_deck(75, -140, 96, 26, 3.4)
	_deck(24, -149, 6, 8, 1.65)
	# Close the recess below the high deck so a low approach meets a wall.
	_block(Vector3(27.25, .7, -140), Vector3(.5, 1.4, 26), Kit.STEEL)
	_wall(Vector3(69, 3.4, -135), false)
	_anchor(66, 21, -145)
	_anchor(103, 22, -131)
	_deck(112, -109, 22, 36, 3.4)
	_anchor(112, 22, -72)
	_deck(112, -33, 22, 40)
	_deck(108, 0, 30, 26)
	_anchor(102, 17, -9)
	# Two lanes back to the start. Carry a wall kick across the short cut.
	_deck(75, 0, 36, 22)
	_wall(Vector3(74, 0, 6), true)
	_deck(33, 0, 36, 22)
	_anchor(54, 14, 0)
	_beam(Vector3(34, 0, 0), PI * .5)
	_deck(13, 0, 4, 18)
	for i in GATES.size():
		_gate(i)
	_mark_turn(Vector3(0, 0, -140), Vector3.RIGHT)
	_mark_turn(Vector3(112, 3.4, -140), Vector3.BACK)
	_mark_turn(Vector3(112, 0, 0), Vector3.LEFT)

func _block(at: Vector3, size: Vector3, tint: Color) -> StaticBody3D:
	var block := StaticBody3D.new()
	add_child(block)
	block.position = at
	Kit.hull(block, Vector3.ZERO, size)
	Kit.box(block, Vector3.ZERO, size, tint)
	return block

func _deck(x: float, z: float, width: float, depth: float, y := 0.0) -> void:
	var at := Vector3(x, y, z)
	var base := _block(at + Vector3.DOWN, Vector3(width, 2, depth), Kit.PEARL)
	Kit.box(base, Vector3.DOWN * 1.4, Vector3(width - .4, .95, depth - .4), Kit.INK)
	var long_x := width > depth
	var edge := Vector3(width - .6, .018, .14) if long_x else Vector3(.14, .018, depth - .6)
	for side in [-1, 1]:
		var offset := Vector3.BACK * (depth * .5 - .42) if long_x else Vector3.RIGHT * (width * .5 - .42)
		Kit.box(self, at + offset * side, edge, Kit.COPPER)
		Kit.box(self, at + offset * side + Vector3.DOWN * 2, edge + Vector3(.04, .22, .04), Kit.CYAN, 1.1)

func _wall(at: Vector3, reverse: bool) -> void:
	var wall := _block(at + Vector3.UP * 4, Vector3(30, 8, 1), Kit.STEEL)
	for y in [-2.8, 1.8]:
		Kit.box(wall, Vector3(0, y, 0), Vector3(30, .12, 1.03), Kit.CYAN, 1.5)
	for i in range(-2, 3):
		for side in [-1, 1]:
			var stripe := Kit.box(wall, Vector3(i * 5, side * .48, 0), Vector3(1.65, .25, 1.05), Kit.WHITE)
			stripe.rotation.z = side * (.68 if reverse else -.68)

func _beam(at: Vector3, yaw := 0.0) -> void:
	var beam := _block(at + Vector3.UP * 1.75, Vector3(11, .86, 2.4), Kit.INK)
	beam.rotation.y = yaw
	for side in [-1, 1]:
		var offset := Vector3(side * 5.2, .66, 0).rotated(Vector3.UP, yaw)
		_block(at + offset, Vector3(.6, 1.32, 2.4), Kit.COPPER).rotation.y = yaw
		Kit.box(beam, Vector3(0, -.29, side * 1.21), Vector3(11, .12, .04), Kit.CYAN, 2)

func _anchor(x: float, y: float, z: float) -> void:
	var at := Vector3(x, y, z)
	var node := _block(at, Vector3(3, 2.4, 3), Kit.INK)
	node.rotation.y = PI / 4
	Kit.box(node, Vector3.ZERO, Vector3(3.04, .72, 3.04), Kit.CYAN, 2.2)
	Kit.box(node, Vector3.DOWN * 1.16, Vector3(2.35, .12, 2.35), Kit.GOLD, 2)
	var socket := START + at + Vector3.DOWN * 1.36
	sockets[socket] = 1001 + sockets.size()
	node.set_meta("socket", socket)
	node.set_meta("arch_id", sockets[socket])
	node.add_to_group("swing_arch")

func _mark_turn(at: Vector3, forward: Vector3) -> void:
	var frame := Basis.looking_at(forward)
	for i in range(-1, 2):
		for side in [-1, 1]:
			var mark := Kit.box(self, at + frame * Vector3(side * .88, .025, i * 2.6),
				Vector3(2.6, .03, .44), Kit.INK)
			mark.basis = frame * Basis(Vector3.UP, -.8 * side)

func _gate(i: int) -> void:
	var frame := Node3D.new()
	add_child(frame)
	frame.transform = Transform3D(Basis.looking_at(DIRECTIONS[i]), GATES[i])
	_frames.append(frame)
	for side in [-1, 1]:
		Kit.box(frame, Vector3(side * HALF_WIDTH, HEIGHT * .5, 0), Vector3(.15, HEIGHT, .15), Kit.STEEL)
		Kit.box(frame, Vector3(side * (HALF_WIDTH - 1), .04, 0), Vector3(2, .06, .45), Kit.STEEL)
	Kit.box(frame, Vector3.UP * HEIGHT, Vector3(2 * HALF_WIDTH, .15, .15), Kit.STEEL)
	var label := Label3D.new()
	frame.add_child(label)
	label.position.y = 6.4
	label.font = DISPLAY
	label.font_size = 96
	label.pixel_size = .018
	label.outline_size = 13
	label.outline_modulate = Kit.INK
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.text = "%02d   %s" % [i + 1, NAMES[i].to_upper()]
	_labels.append(label)

func highlight(index: int) -> void:
	for i in _frames.size():
		var active := i == index
		_labels[i].visible = active
		var tint := Kit.GOLD if active else (Kit.CYAN if i == index + 1 else Kit.STEEL)
		for part in _frames[i].get_children():
			if part is MeshInstance3D:
				part.material_override = Kit.material(tint, 1.6 if active else .35)

# Sweep the feet across the gate plane so a fast dash cannot skip a split.
func crossing(i: int, before: Vector3, after: Vector3) -> float:
	var relative := before - START - GATES[i]
	var travel := after - before
	var depth := relative.dot(DIRECTIONS[i])
	var speed := travel.dot(DIRECTIONS[i])
	if depth > 0.0 or speed <= 0.0 or depth + speed < 0.0:
		return -1.0
	var fraction := -depth / speed
	var hit := relative + travel * fraction
	if absf(hit.dot(DIRECTIONS[i].cross(Vector3.UP))) > HALF_WIDTH or hit.y < -.25 or hit.y > HEIGHT:
		return -1.0
	return fraction
