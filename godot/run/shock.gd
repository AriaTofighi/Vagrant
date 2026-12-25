extends Node3D

# Rings, arcs and pulses for the player's own effects. Damage is resolved by the
# run at the moment of the trigger, so these are only for show. Each kind has a
# fixed pool, and the oldest gives way, so a crowded fight cannot fill the
# screen or slow it down. Nothing here is coral, which belongs to the enemy.
const Kit = preload("res://art/kit.gd")
const RING_LIFE := 0.34
const ARC_LIFE := 0.13

class Ring:
	var part: MeshInstance3D
	var paint: StandardMaterial3D
	var radius := 1.0
	var life := 0.0
	var inward := false

class Wave:
	var part: MeshInstance3D
	var paint: StandardMaterial3D
	var reach := 1.0
	var life := 0.0
	var full := 1.0
	var glow := 0.3

class Arc:
	var part: MeshInstance3D
	var from: Vector3
	var to: Vector3
	var life := 0.0

var _rings: Array[Ring] = []
var _arcs: Array[Arc] = []
var _waves: Array[Wave] = []

func _ready() -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.93
	mesh.outer_radius = 1.0
	mesh.rings = 32
	mesh.ring_segments = 6
	for i in 12:
		var ring := Ring.new()
		ring.paint = Kit.material(Kit.GOLD, 2.6).duplicate() as StandardMaterial3D
		ring.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.part = MeshInstance3D.new()
		ring.part.mesh = mesh
		ring.part.material_override = ring.paint
		ring.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.part.hide()
		add_child(ring.part)
		_rings.append(ring)
	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 2.0
	shell.radial_segments = 32
	shell.rings = 16
	for i in 6:
		var wave := Wave.new()
		wave.paint = StandardMaterial3D.new()
		wave.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wave.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wave.paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		wave.paint.cull_mode = BaseMaterial3D.CULL_FRONT
		wave.part = MeshInstance3D.new()
		wave.part.mesh = shell
		wave.part.material_override = wave.paint
		wave.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wave.part.hide()
		add_child(wave.part)
		_waves.append(wave)
	for i in 24:
		var arc := Arc.new()
		arc.part = Kit.rod(self, Kit.GOLD, 3.2)
		_arcs.append(arc)

# An inward ring closes on its center, for anything that pulls.
func ring(at: Vector3, radius: float, tint := Kit.GOLD, inward := false) -> void:
	var pick := _rings[0]
	for candidate in _rings:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = RING_LIFE
	pick.radius = radius
	pick.inward = inward
	pick.paint.albedo_color = tint
	pick.paint.emission = tint
	pick.part.position = at
	pick.part.scale = Vector3.ONE * 0.1
	pick.part.show()

# A shell that spreads to its reach and is gone.
func wave(at: Vector3, reach: float, seconds: float, tint: Color, strength := 1.0) -> void:
	ring(at, reach, tint)
	var pick := _waves[0]
	for candidate in _waves:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = seconds
	pick.full = seconds
	pick.reach = reach
	pick.glow = 0.28 * strength
	pick.paint.albedo_color = Color(tint, pick.glow)
	pick.part.position = at
	pick.part.scale = Vector3.ONE * 0.1
	pick.part.show()

func arc(from: Vector3, to: Vector3) -> void:
	var pick := _arcs[0]
	for candidate in _arcs:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = ARC_LIFE
	pick.from = from
	pick.to = to
	Kit.span(pick.part, from, to, 0.09)

func tick(dt: float) -> void:
	for item in _rings:
		if item.life <= 0.0:
			continue
		item.life -= dt
		var t := 1.0 - maxf(0.0, item.life) / RING_LIFE
		var size := item.radius * (1.0 - t if item.inward else 1.0 - pow(1.0 - t, 2.5))
		item.part.scale = Vector3(size, minf(size, 3.0), size).max(Vector3.ONE * 0.1)
		item.paint.albedo_color.a = 1.0 - t * t
		item.part.visible = item.life > 0.0
	for item in _waves:
		if item.life <= 0.0:
			continue
		item.life -= dt
		var t := 1.0 - maxf(0.0, item.life) / item.full
		item.part.scale = Vector3.ONE * maxf(0.1, item.reach * t)
		item.paint.albedo_color.a = item.glow * (1.0 - t * t)
		item.part.visible = item.life > 0.0
	for item in _arcs:
		if item.life <= 0.0:
			continue
		item.life -= dt
		if item.life > 0.0:
			Kit.span(item.part, item.from, item.to, 0.09 * item.life / ARC_LIFE)
		else:
			item.part.hide()

func clear() -> void:
	for item in _rings:
		item.life = 0.0
		item.part.hide()
	for item in _waves:
		item.life = 0.0
		item.part.hide()
	for item in _arcs:
		item.life = 0.0
		item.part.hide()
