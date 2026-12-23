extends Node3D

# A round shutter set into the floor. It carries weight until it opens, then
# its leaves drop away and everything on it falls to the level below.
const Kit = preload("res://art/kit.gd")
const Effects = preload("res://combat/effects.gd")
const LEAVES := 16
const THICK := 1.0
const WARNING := 1.7
const SWING := 0.9
const STEEL := Color("565a68")
const STEEL_DARK := Color("484c5b")

var radius := 40.0
var closed := true
var _warning := -1.0
var _swing := 0.0
var _body := StaticBody3D.new()
var _shape := CollisionShape3D.new()
var _leaves: Array[Node3D] = []
var _seams: StandardMaterial3D

# at is the middle of the top surface.
func build(at: Vector3, width: float) -> void:
	radius = width
	position = at
	var disc := CylinderShape3D.new()
	disc.radius = radius
	disc.height = THICK
	_shape.shape = disc
	_shape.position.y = -THICK * 0.5
	add_child(_body)
	_body.add_child(_shape)
	_seams = Kit.material(Kit.CORAL, 1.2).duplicate()
	for i in LEAVES:
		# Each leaf hangs from the rim, so it can swing down out of the way.
		var hinge := Node3D.new()
		hinge.rotation.y = TAU * i / LEAVES
		add_child(hinge)
		var leaf := Node3D.new()
		leaf.position.z = -radius
		hinge.add_child(leaf)
		_leaves.append(leaf)
		var half := PI / LEAVES
		var plate := MeshInstance3D.new()
		plate.mesh = _wedge(half)
		plate.material_override = Kit.material(STEEL if i % 2 else STEEL_DARK)
		plate.position.z = radius
		leaf.add_child(plate)
		var seam := MeshInstance3D.new()
		var strip := BoxMesh.new()
		strip.size = Vector3(0.22, 0.05, radius - 2.0)
		seam.mesh = strip
		seam.material_override = _seams
		seam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		seam.position = Vector3(0, 0.02, radius) + Vector3(0, 0, -(radius + 2.0) * 0.5).rotated(Vector3.UP, half)
		seam.rotation.y = half
		leaf.add_child(seam)
	reset()

func _wedge(half: float) -> ArrayMesh:
	var a := Vector3(0, 0, -radius).rotated(Vector3.UP, half)
	var b := Vector3(0, 0, -radius).rotated(Vector3.UP, -half)
	var middle := Vector3(0, 0, -radius)
	var down := Vector3.DOWN * THICK
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Top, underside, then the outer edge. Winding is clockwise from outside.
	for face: Array in [[Vector3.ZERO, a, middle], [Vector3.ZERO, middle, b], [down, middle + down, a + down], [down, b + down, middle + down],
			[a, a + down, middle + down], [a, middle + down, middle], [middle, middle + down, b + down], [middle, b + down, b]]:
		for point: Vector3 in face:
			tool.add_vertex(point)
	tool.generate_normals()
	return tool.commit()

func reset() -> void:
	closed = true
	_warning = -1.0
	_swing = 0.0
	_shape.disabled = false
	_seams.emission_energy_multiplier = 1.2
	for leaf in _leaves:
		leaf.rotation = Vector3.ZERO
	show()

func opening() -> bool:
	return _warning > 0.0

func open() -> void:
	if not closed or _warning > 0.0:
		return
	_warning = WARNING

# Returns true on the step the floor gives way.
func tick(dt: float, fx: Effects = null) -> bool:
	if _warning > 0.0:
		if _warning == WARNING and fx:
			fx.audio.play("lock", -8, &"Enemies", 0.45)
		_warning -= dt
		_seams.emission_energy_multiplier = 1.0 + 6.0 * absf(sin(_warning * 9.0))
		if _warning > 0.0:
			return false
		closed = false
		_shape.disabled = true
		if fx:
			fx.audio.play("breakup", -7, &"Impacts", 0.55)
			fx.audio.play("stomp", -8, &"Impacts", 0.6)
		return true
	if not closed and _swing < 1.0:
		_swing = minf(1.0, _swing + dt / SWING)
		for leaf in _leaves:
			leaf.rotation.x = -_swing * _swing * PI * 0.5
		if _swing == 1.0:
			hide()
	return false
