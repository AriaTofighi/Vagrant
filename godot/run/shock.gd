extends Node3D

# Gold rings and arcs for the player's own blasts. Damage is resolved by the
# run at the moment of the trigger, so these are only for show.
const Kit = preload("res://art/kit.gd")
const RING_LIFE := 0.34
const ARC_LIFE := 0.13

class Ring:
	var part: MeshInstance3D
	var paint: StandardMaterial3D
	var radius := 1.0
	var life := 0.0

class Arc:
	var part: MeshInstance3D
	var from: Vector3
	var to: Vector3
	var life := 0.0

var _rings: Array[Ring] = []
var _arcs: Array[Arc] = []

func _ready() -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.93
	mesh.outer_radius = 1.0
	mesh.rings = 32
	mesh.ring_segments = 6
	for i in 6:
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
	for i in 16:
		var arc := Arc.new()
		arc.part = Kit.rod(self, Kit.GOLD, 3.2)
		_arcs.append(arc)

func ring(at: Vector3, radius: float) -> void:
	var pick := _rings[0]
	for candidate in _rings:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = RING_LIFE
	pick.radius = radius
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
		var size := item.radius * (1.0 - pow(1.0 - t, 2.5))
		item.part.scale = Vector3(size, minf(size, 3.0), size).max(Vector3.ONE * 0.1)
		item.paint.albedo_color.a = 1.0 - t * t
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
	for item in _arcs:
		item.life = 0.0
		item.part.hide()
