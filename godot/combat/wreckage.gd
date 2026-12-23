extends Node3D

# What is left of a destroyed machine. Small ones burst into pieces along the
# shot. Larger ones are thrown whole and break up in the air. An Agent stands
# and burns before it goes. Display only, so it never touches the simulation.
const Kit = preload("res://art/kit.gd")
enum Grade { LIGHT, HEAVY, AGENT }
const PIECES := 90
const GRAVITY := 26.0
# Seconds a thrown body, or a burning Agent, holds together.
const HOLD: Array[float] = [0.0, 0.42, 1.5]
# A killed machine hangs for a moment before it flies apart.
const HANG := 5.0 / 120.0
const COUNTS: Array[int] = [8, 15, 34]

signal broke(grade: Grade, at: Vector3)
signal sparked(at: Vector3, count: int)

class Piece:
	var part: MeshInstance3D
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	var size := Vector3.ONE
	var ground := 0.0
	var life := 0.0
	var wait := 0.0

class Husk:
	var body: Node3D
	var velocity := Vector3.ZERO
	var axis := Vector3.RIGHT
	var center := Vector3.ZERO
	var home := Vector3.ZERO
	var push := Vector3.ZERO
	var height := 1.0
	var grade := Grade.HEAVY
	var life := 0.0
	var wait := 0.0
	var next_spark := 0.0

var hang := true
var _pieces: Array[Piece] = []
var _husks: Array[Husk] = []
var _cursor := 0
var _char := StandardMaterial3D.new()
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_char.albedo_color = Color(Kit.INK, .62)
	_char.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_char.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in PIECES:
		var piece := Piece.new()
		piece.part = Kit.box(self, Vector3.ZERO, Vector3.ONE, Kit.STEEL)
		piece.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.part.hide()
		_pieces.append(piece)

# push is the direction and strength of the killing hit.
func wreck(shell: Node3D, height: float, push: Vector3, grade: Grade) -> void:
	var center := shell.global_position + Vector3.UP * height * 0.4
	if grade == Grade.LIGHT:
		_scatter(center, height, push, grade)
		return
	var husk := Husk.new()
	husk.body = shell.duplicate(0) as Node3D
	add_child(husk.body)
	husk.body.global_transform = shell.global_transform
	for part: GeometryInstance3D in husk.body.find_children("*", "GeometryInstance3D", true, false):
		part.material_overlay = _char
	husk.center = center
	husk.home = husk.body.position
	husk.push = push
	husk.height = height
	husk.grade = grade
	husk.life = HOLD[grade]
	husk.wait = HANG if hang and grade == Grade.HEAVY else 0.0
	husk.axis = Vector3.UP.cross(push).normalized() if push.slide(Vector3.UP).length() > 0.1 else Vector3.RIGHT
	if grade == Grade.HEAVY:
		husk.velocity = push * 0.75 + Vector3.UP * 7.5
	_husks.append(husk)

# Pieces with no body first, for machines that shut down with their Agent.
func scatter(at: Vector3, height: float, push := Vector3.ZERO) -> void:
	_scatter(at, height, push, Grade.LIGHT, false)

func _scatter(at: Vector3, height: float, push: Vector3, grade: Grade, report := true) -> void:
	var ground := at.y - 30.0
	var hit := Kit.ray(get_world_3d().direct_space_state, at, at + Vector3.DOWN * 30.0, 1)
	if not hit.is_empty():
		ground = hit.position.y
	for i in COUNTS[grade]:
		var piece := _pieces[_cursor]
		_cursor = (_cursor + 1) % _pieces.size()
		var spread := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-.2, 1), _rng.randf_range(-1, 1))
		piece.size = Vector3(_rng.randf_range(.10, .26), _rng.randf_range(.05, .13), _rng.randf_range(.14, .36)) * height * .55
		piece.velocity = push * _rng.randf_range(.5, 1.25) + spread * (4.0 + height * 1.6) + Vector3.UP * 3.0
		piece.spin = Vector3(_rng.randf_range(-13, 13), _rng.randf_range(-13, 13), _rng.randf_range(-13, 13))
		piece.ground = ground
		piece.life = _rng.randf_range(.8, 1.5)
		piece.wait = HANG if hang and grade == Grade.LIGHT and report else 0.0
		var hot := i % 4 == 0
		piece.part.material_override = Kit.material(Kit.GOLD if hot else (Kit.INK if i % 2 else Kit.STEEL), 2.0 if hot else 0.0)
		piece.part.position = at + spread * height * .22
		piece.part.scale = piece.size
		piece.part.show()
	sparked.emit(at, 12 if grade == Grade.LIGHT else 34)
	if report:
		broke.emit(grade, at)

func tick(dt: float) -> void:
	for piece in _pieces:
		if piece.life <= 0.0:
			continue
		if piece.wait > 0.0:
			piece.wait -= dt
			continue
		piece.life -= dt
		piece.velocity.y -= GRAVITY * dt
		var at := piece.part.position + piece.velocity * dt
		if at.y < piece.ground + piece.size.y * .5 and piece.velocity.y < 0.0:
			at.y = piece.ground + piece.size.y * .5
			piece.velocity = Vector3(piece.velocity.x * .5, -piece.velocity.y * .32, piece.velocity.z * .5)
			piece.spin *= .45
		piece.part.rotation += piece.spin * dt
		piece.part.position = at
		piece.part.scale = piece.size * smoothstep(0.0, .3, piece.life)
		piece.part.visible = piece.life > 0.0
	for i in range(_husks.size() - 1, -1, -1):
		var husk := _husks[i]
		if husk.wait > 0.0:
			husk.wait -= dt
			continue
		husk.life -= dt
		if husk.grade == Grade.AGENT:
			_burn(husk, dt)
		else:
			husk.velocity.y -= GRAVITY * dt
			husk.body.position += husk.velocity * dt
			husk.center += husk.velocity * dt
			# Turn about the middle of the body, not its feet.
			husk.body.global_transform = Transform3D(Basis.IDENTITY, husk.center) \
					* Transform3D(Basis(husk.axis, 7.0 * dt), Vector3.ZERO) \
					* Transform3D(Basis.IDENTITY, -husk.center) * husk.body.global_transform
		if husk.life <= 0.0:
			_scatter(husk.center, husk.height, husk.push * .6, husk.grade)
			husk.body.queue_free()
			_husks.remove_at(i)

# Shudder and sink while small charges go off, faster towards the end.
func _burn(husk: Husk, dt: float) -> void:
	var t := 1.0 - husk.life / HOLD[Grade.AGENT]
	var shiver := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * .10 * t
	husk.body.position = husk.home + shiver + Vector3.DOWN * husk.height * .16 * t * t
	husk.body.rotation += husk.axis * dt * .22 * t
	husk.next_spark -= dt
	if husk.next_spark <= 0.0:
		husk.next_spark = lerpf(.26, .08, t)
		var around := Vector3(_rng.randf_range(-.5, .5), _rng.randf_range(-.2, .6), _rng.randf_range(-.5, .5))
		sparked.emit(husk.center + around * husk.height, 6)

func active_count() -> int:
	return _husks.size() + _pieces.reduce(func(sum: int, p: Piece) -> int: return sum + int(p.life > 0.0), 0)

func clear() -> void:
	for piece in _pieces:
		piece.life = 0.0
		piece.part.hide()
	for husk in _husks:
		husk.body.queue_free()
	_husks.clear()
