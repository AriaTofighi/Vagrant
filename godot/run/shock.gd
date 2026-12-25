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
	var glow := 1.0

class Arc:
	var part: MeshInstance3D
	var from: Vector3
	var to: Vector3
	var life := 0.0

var _rings: Array[Ring] = []
var _arcs: Array[Arc] = []
var _waves: Array[Wave] = []

var _orb_ring: TorusMesh
var _blast_ring: ArrayMesh

# Build once. Each broken strip has a lip so it reads both edge-on and
# from overhead. Short inset blocks trail the leading edge.
func _band(st: SurfaceTool, height: float, radius: float, count: int, fill: float, width: float, offset: float, opacity: float) -> void:
	for i in count:
		var start := TAU * (i + offset) / count
		var end_angle := start + TAU * fill / count
		var a := Vector3(cos(start), 0, sin(start))
		var b := Vector3(cos(end_angle), 0, sin(end_angle))
		var up := Vector3.UP * height
		var edge_a := up + a * radius
		var edge_b := up + b * radius
		var half_height := Vector3.UP * width * 0.5
		st.set_color(Color(1, 1, 1, opacity))
		_quad(st, edge_a - half_height, edge_b - half_height, edge_b + half_height, edge_a + half_height)
		_quad(st, edge_a + half_height, edge_b + half_height, edge_b + half_height - b * width, edge_a + half_height - a * width)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(point)

func _front(emp: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_band(st, 0.0, 1.0, 32, 0.88, 0.022 if emp else 0.036, 0.06, 1.0)
	_band(st, 0.0, 0.89, 16, 0.24, 0.018, 0.38, 0.65)
	for side in [-1.0, 1.0]:
		if emp:
			# Follow the same sphere as the hit check, leaving the view open.
			_band(st, side * 0.42, 0.9075, 24, 0.54, 0.018, 0.23, 0.75)
			_band(st, side * 0.76, 0.65, 16, 0.40, 0.022, 0.8, 0.65)
			_band(st, side * 0.96, 0.28, 8, 0.32, 0.024, 0.34, 0.55)
		else:
			_band(st, side * 0.24, 0.91, 12, 0.18, 0.046, 0.5 + side * 0.24, 0.75)
	return st.commit()

func _ready() -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.93
	mesh.outer_radius = 1.0
	mesh.rings = 32
	mesh.ring_segments = 6
	_orb_ring = mesh
	_blast_ring = _front(false)
	for i in 12:
		var ring := Ring.new()
		ring.paint = StandardMaterial3D.new()
		ring.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.part = MeshInstance3D.new()
		ring.part.mesh = mesh
		ring.part.material_override = ring.paint
		ring.part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.part.hide()
		add_child(ring.part)
		_rings.append(ring)
	var shell := _front(true)
	for i in 6:
		var wave := Wave.new()
		wave.paint = StandardMaterial3D.new()
		wave.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wave.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wave.paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		wave.paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		wave.paint.vertex_color_use_as_albedo = true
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
func ring(at: Vector3, radius: float, tint := Kit.GOLD, inward := false, orb := false) -> void:
	var pick := _rings[0]
	for candidate in _rings:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = RING_LIFE
	pick.radius = radius
	pick.inward = inward
	pick.part.mesh = _orb_ring if orb else _blast_ring
	pick.paint.vertex_color_use_as_albedo = not orb
	pick.paint.cull_mode = BaseMaterial3D.CULL_BACK if orb else BaseMaterial3D.CULL_DISABLED
	pick.paint.emission_enabled = orb
	pick.paint.emission_energy_multiplier = 2.6
	pick.paint.albedo_color = tint
	pick.paint.emission = tint
	pick.part.position = at
	pick.part.scale = Vector3.ONE * 0.1
	pick.part.show()

# A shell that spreads to its reach and is gone.
func wave(at: Vector3, reach: float, seconds: float, tint: Color, strength := 1.0) -> void:
	var pick := _waves[0]
	for candidate in _waves:
		if candidate.life < pick.life:
			pick = candidate
	pick.life = seconds
	pick.full = seconds
	pick.reach = reach
	pick.glow = strength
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
		var height := minf(size, 3.0) if item.part.mesh == _orb_ring else size
		item.part.scale = Vector3(size, height, size).max(Vector3.ONE * 0.1)
		item.paint.albedo_color.a = 1.0 - t * t
		item.part.visible = item.life > 0.0
	for item in _waves:
		if item.life <= 0.0:
			continue
		item.life -= dt
		var t := 1.0 - maxf(0.0, item.life) / item.full
		# The last 120 ms are the fade at full range.
		var travel := maxf(0.001, item.full - 0.12)
		var progress := minf(1.0, (item.full - item.life) / travel)
		item.part.scale = Vector3.ONE * maxf(0.1, item.reach * progress)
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
