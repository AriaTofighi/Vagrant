extends Node3D

# Arrows that stay where they hit. They shiver as they land and ride along on
# whatever they stuck in. Only for show: the damage is already done.
const Bow = preload("res://art/bow.gd")
const Target = preload("res://combat/target.gd")
const MOST := 32
const LIFE := 7.0
const FADE := .4
const SHIVER := .45
const DEPTH := .16

class Stuck:
	var part: MeshInstance3D
	var host: Target
	var frame := Transform3D.IDENTITY # Seen from the host, or from the world.
	var age := LIFE

var _arrows: Array[Stuck] = []
var _next := 0

func stick(at: Vector3, heading: Vector3, host: Target) -> void:
	if _arrows.size() < MOST:
		var fresh := Stuck.new()
		fresh.part = MeshInstance3D.new()
		fresh.part.mesh = Bow.arrow_mesh()
		fresh.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fresh.part.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(fresh.part)
		_arrows.append(fresh)
		_next = _arrows.size() - 1
	var arrow := _arrows[_next]
	_next = (_next + 1) % MOST
	var up := Vector3.RIGHT if absf(heading.y) > .99 else Vector3.UP
	arrow.frame = Transform3D(Basis.looking_at(heading, up), at + heading * DEPTH)
	arrow.host = host
	if host:
		arrow.frame = host.global_transform.affine_inverse() * arrow.frame
	arrow.age = 0.0
	arrow.part.show()
	_place(arrow)

func tick(dt: float) -> void:
	for arrow in _arrows:
		if arrow.age >= LIFE:
			continue
		arrow.age += dt
		if arrow.age >= LIFE or (arrow.host and arrow.host.hp <= 0):
			_drop(arrow)
		else:
			_place(arrow)

func _place(arrow: Stuck) -> void:
	var frame := arrow.frame
	if arrow.host:
		frame = arrow.host.global_transform * frame
	# The tail swings about the buried tip.
	var swing := .16 * exp(-arrow.age * 9.0) * sin(arrow.age * 105.0) if arrow.age < SHIVER else 0.0
	var size := smoothstep(0.0, FADE, LIFE - arrow.age)
	arrow.part.global_transform = frame * Transform3D(Basis(Vector3.RIGHT, swing).scaled(Vector3.ONE * maxf(size, .01)), Vector3.ZERO)

func _drop(arrow: Stuck) -> void:
	arrow.age = LIFE
	arrow.host = null
	arrow.part.hide()

# The machine is gone or wrecked, and its arrows go with it.
func forget(target: Target) -> void:
	for arrow in _arrows:
		if arrow.host == target:
			_drop(arrow)

func count() -> int:
	return _arrows.filter(func(arrow: Stuck) -> bool: return arrow.age < LIFE).size()

func clear() -> void:
	for arrow in _arrows:
		_drop(arrow)
