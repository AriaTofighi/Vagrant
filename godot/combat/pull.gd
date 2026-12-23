extends Node3D

# Something heavy, hung over the fight by a gold ring. Catch the ring with the
# grapple and it does its work on every machine below. It takes a while to come
# back. Each Space has its own kind, and they all work the same way.
const Kit = preload("res://art/kit.gd")
const Effects = preload("res://combat/effects.gd")
enum Kind { BELL, SAFE, LAMP, WALLS }

# Seconds before it can be pulled again.
const REST: Array[float] = [24.0, 16.0, 22.0, 15.0]
const FALL := 55.0
const WAVE_TIME := 0.7
# How far the bell carries, and how much floor a safe covers.
const BELL_REACH := 42.0
const SAFE_REACH := 9.5
const STEEL := Color("4d5a72")
const DARK := Color("232a40")
const PALE := Color("e6dcc4")

var kind := Kind.BELL
# The grapple socket that belongs to it.
var arch := 0
# Whoever pulled it, by peer, or 0 for the player at this screen.
var by := 0
var rest := 0.0
var charged: bool:
	get: return rest <= 0.0
# Where the load comes down, set when it is pulled.
var floor_at := Vector3.ZERO
var _ring := MeshInstance3D.new()
var _halo := MeshInstance3D.new()
var _load := Node3D.new()
var _wave := MeshInstance3D.new()
var _shadow := MeshInstance3D.new()
var _lit: StandardMaterial3D
var _spent: StandardMaterial3D
var _swing := 0.0
var _age := 0.0
var _fall := -1.0
var _wave_left := 0.0

func build(what: Kind, group: int) -> void:
	kind = what
	arch = group
	_lit = Kit.material(Kit.GOLD, 2.6).duplicate()
	_spent = Kit.material(Color("6b6250"), 0.0)
	var hoop := TorusMesh.new()
	hoop.inner_radius = 0.95
	hoop.outer_radius = 1.25
	hoop.rings = 20
	hoop.ring_segments = 8
	_ring.mesh = hoop
	_ring.rotation.x = PI * 0.5
	add_child(_ring)
	var glow := TorusMesh.new()
	glow.inner_radius = 1.75
	glow.outer_radius = 1.85
	glow.rings = 28
	glow.ring_segments = 6
	_halo.mesh = glow
	_halo.rotation.x = PI * 0.5
	_halo.material_override = _lit
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halo)
	add_child(_load)
	Kit.box(self, Vector3.UP * 1.8, Vector3(0.28, 1.4, 0.28), DARK)
	Kit.box(self, Vector3.UP * 2.8, Vector3(2.6, 0.7, 2.6), STEEL)
	Kit.box(self, Vector3.UP * 3.25, Vector3(1.7, 0.3, 1.7), PALE)
	match kind:
		Kind.BELL: _build_bell()
		Kind.SAFE: _build_safe()
		Kind.LAMP: _build_lamp()
		Kind.WALLS: _build_weight()
	for part: MeshInstance3D in [_wave, _shadow]:
		var flat := TorusMesh.new()
		flat.inner_radius = 0.94
		flat.outer_radius = 1.0
		flat.rings = 56
		flat.ring_segments = 6
		part.mesh = flat
		part.material_override = _lit
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.top_level = true
		part.hide()
		add_child(part)
	reset()

func _build_bell() -> void:
	_link(-1.2, 1.0)
	var brass := Color("c98a2e")
	for row: Vector4 in [Vector4(0.35, 0.75, 0.5, -2.35), Vector4(0.8, 1.0, 0.9, -3.05), Vector4(1.0, 1.55, 0.9, -3.95), Vector4(1.7, 1.7, 0.25, -4.5)]:
		_barrel(row.x, row.y, row.z, Vector3(0, row.w, 0), brass)
	_barrel(0.3, 0.42, 0.7, Vector3(0, -4.8, 0), DARK)

func _build_safe() -> void:
	_link(-1.2, 1.0)
	Kit.box(_load, Vector3(0, -3.7, 0), Vector3(3.2, 3.2, 3.0), STEEL)
	Kit.box(_load, Vector3(0, -3.7, -1.55), Vector3(2.5, 2.5, 0.2), PALE)
	for side: float in [-1.0, 1.0]:
		Kit.box(_load, Vector3(side * 1.45, -5.1, 0), Vector3(0.5, 0.5, 3.1), DARK)
		Kit.box(_load, Vector3(side * 1.45, -2.3, 0), Vector3(0.45, 0.45, 3.1), DARK)
	var dial := _barrel(0.62, 0.62, 0.2, Vector3(0, -3.7, -1.72), DARK)
	dial.rotation.x = PI * 0.5
	for i in 3:
		var spoke := Kit.box(_load, Vector3(0, -3.7, -1.86), Vector3(1.7, 0.14, 0.12), Kit.PEARL)
		spoke.rotation.z = TAU * i / 6.0

func _build_lamp() -> void:
	_link(-1.2, 0.8)
	Kit.box(_load, Vector3(0, -2.35, 0), Vector3(0.6, 0.5, 0.6), DARK)
	_barrel(0.5, 1.3, 1.1, Vector3(0, -3.0, 0), STEEL)
	_barrel(1.15, 1.15, 0.16, Vector3(0, -3.6, 0), PALE)

func _build_weight() -> void:
	_link(-1.2, 1.4)
	_barrel(0.9, 1.25, 0.5, Vector3(0, -2.8, 0), DARK)
	_barrel(1.25, 1.25, 1.5, Vector3(0, -3.8, 0), STEEL)
	_barrel(1.35, 1.35, 0.35, Vector3(0, -3.8, 0), Kit.CORAL.darkened(0.25))
	_barrel(1.25, 0.9, 0.5, Vector3(0, -4.8, 0), DARK)

func _link(from: float, length: float) -> void:
	Kit.box(_load, Vector3(0, from - length * 0.5, 0), Vector3(0.2, length, 0.2), DARK)

func _barrel(top: float, bottom: float, height: float, at: Vector3, tint: Color) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.top_radius = top
	shape.bottom_radius = bottom
	shape.height = height
	shape.radial_segments = 12
	shape.rings = 1
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = Kit.material(tint)
	part.position = at
	_load.add_child(part)
	return part

func reset() -> void:
	rest = 0.0
	_fall = -1.0
	_wave_left = 0.0
	_swing = 0.0
	_load.position = Vector3.ZERO
	_load.rotation = Vector3.ZERO
	_load.show()
	_wave.hide()
	_shadow.hide()
	_show_ready()

func _show_ready() -> void:
	_ring.material_override = _lit if charged else _spent
	_halo.visible = charged

func start(fx: Effects, who := 0) -> void:
	by = who
	rest = REST[kind]
	_swing = 1.0
	_show_ready()
	var hit := Kit.ray(get_world_3d().direct_space_state, global_position + Vector3.DOWN * 1.5, global_position + Vector3.DOWN * 80.0, 1)
	floor_at = hit.get("position", global_position + Vector3.DOWN * 12.0)
	if kind == Kind.SAFE:
		_fall = 0.0
		_shadow.global_transform = Transform3D(Basis.from_scale(Vector3(SAFE_REACH, 1, SAFE_REACH)), floor_at + Vector3.UP * 0.2)
		_shadow.show()
	else:
		_wave_left = WAVE_TIME
	if fx:
		match kind:
			Kind.BELL:
				fx.audio.spatial("anchor", position, 4, &"Impacts", 0.28)
				fx.audio.spatial("equip", position, 0, &"Impacts", 0.35)
			Kind.SAFE: fx.audio.spatial("release", position, -4, &"Impacts", 0.6)
			Kind.LAMP: fx.audio.spatial("lock", position, 0, &"Impacts", 1.5)
			Kind.WALLS: fx.audio.spatial("servo", position, 0, &"Impacts", 0.5)

# Returns true on the step it does its work.
func tick(dt: float, fx: Effects) -> bool:
	_age += dt
	_halo.scale = Vector3.ONE * (1.0 + 0.14 * sin(_age * 3.4))
	_swing = move_toward(_swing, 0.0, dt * 0.45)
	_load.rotation.z = sin(_age * 7.0) * 0.55 * _swing * _swing
	if rest > 0.0:
		rest -= dt
		if rest <= 0.0:
			_load.position = Vector3.ZERO
			_load.show()
			_show_ready()
			if fx:
				fx.audio.spatial("equip", position, -12, &"Impacts", 0.8)
		elif kind == Kind.SAFE and _fall < 0.0 and rest < 3.0:
			# The next one is winched down.
			_load.show()
			_load.position.y = rest * 6.0
	var landed := false
	if _fall >= 0.0:
		_fall += dt
		_load.rotation.z = 0.0
		_load.position.y = -0.5 * FALL * _fall * _fall
		if global_position.y + _load.position.y - 5.2 <= floor_at.y:
			landed = true
			_fall = -1.0
			_load.hide()
			_shadow.hide()
			_wave_left = WAVE_TIME
			if fx:
				fx.audio.spatial("stomp", floor_at, 3, &"Impacts", 0.55)
				fx.audio.spatial("breakup", floor_at, 0, &"Impacts", 0.7)
				fx.burst(floor_at + Vector3.UP * 0.6, Vector3.UP, Kit.GOLD, 34, true)
				for i in 8:
					fx.dust.scuff(floor_at, Vector3.UP, Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0) * 16.0, 8)
	elif kind != Kind.SAFE and _wave_left == WAVE_TIME:
		landed = true
	if _wave_left > 0.0:
		_wave_left = maxf(0.0, _wave_left - dt)
		var out := 1.0 - _wave_left / WAVE_TIME
		var far := BELL_REACH if kind == Kind.BELL else (SAFE_REACH * 1.25 if kind == Kind.SAFE else 9.0)
		var width := far * (1.0 - pow(1.0 - out, 2.0)) + 0.5
		_wave.global_transform = Transform3D(Basis.from_scale(Vector3(width, 2.5, width)), floor_at + Vector3.UP * 0.5)
		_wave.visible = _wave_left > 0.0
	return landed
