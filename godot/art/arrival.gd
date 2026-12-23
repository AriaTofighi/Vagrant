extends Node3D

signal scan_started
signal materialized

# The chase camera keeps updating aim and collision while this lens is active.
const Scan = preload("res://art/arrival.gdshader")
const ProjectionShader = preload("res://art/arena_projection.gdshader")
const Arena = preload("res://grounded_arena.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Chase = preload("res://player/chase_camera.gd")
const FLIGHT := 3.45
const COUNTDOWN_AT := 1.9
# The inward sweep ends where the suit starts to form. The last part of
# the descent fades the scan into the normal materials.
const DURATION := FLIGHT - COUNTDOWN_AT
const REVEAL := DURATION * .72
var _lens := Camera3D.new()
var _chase: Chase
var _heading := 0.0
var _scan := ShaderMaterial.new()
var _projection := ShaderMaterial.new()
var _arena: Arena
var _pulse := MeshInstance3D.new()
var _parts: Array[MeshInstance3D] = []
var _original: Array[Material] = []
var _overlays: Array[Material] = []
var _age := 0.0

func _ready() -> void:
	add_child(_lens)
	_scan.shader = Scan
	_projection.shader = ProjectionShader
	var ring := TorusMesh.new()
	ring.outer_radius = 1.0
	ring.inner_radius = .97
	ring.rings = 80
	ring.ring_segments = 6
	_pulse.mesh = ring
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	light.albedo_color = Color("e7dcff")
	_pulse.material_override = light
	_pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pulse)
	hide()

func prepare(model: Wanderer, feet: Vector3, chase: Chase, arena: Arena) -> void:
	clear()
	global_position = feet
	_age = 0.0
	_arena = arena
	_projection.set_shader_parameter("drop_site", feet)
	_project_map()
	_arena.set_projection(_projection)
	_heading = deg_to_rad(-36.0)
	_chase = chase
	_lens.near = chase.near
	_lens.far = chase.far
	_lens.keep_aspect = chase.keep_aspect
	_pulse.hide()
	show()
	_frame(0.0, feet)
	_lens.reset_physics_interpolation()
	_lens.make_current()
	_scan.set_shader_parameter("sweep", 0.0)
	_scan.set_shader_parameter("opacity", 1.0)
	_scan.set_shader_parameter("feet", feet)
	# Use instance overrides. The title screen and weapon pads share meshes.
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		# Keep the scarf in the scan but leave muzzle and jet effects alone.
		if part.mesh is ImmediateMesh and part != model.tails:
			continue
		_parts.append(part)
		_original.append(part.material_override)
		_overlays.append(part.material_overlay)
		part.material_overlay = null
		part.material_override = _scan

func _project_map() -> void:
	var t := clampf(_age / COUNTDOWN_AT, 0.0, 1.0)
	# Lead the lens toward the drop point, with a soft finish at the center.
	var radius := lerpf(Arena.ARENA_HALF * 1.6, -10.0, 1.0 - pow(1.0 - t, 1.20))
	_projection.set_shader_parameter("radius", radius)

func _finish_projection() -> void:
	if _arena:
		_arena.set_projection(null)
		_arena = null

func _frame(dt: float, feet: Vector3) -> void:
	var t := clampf(_age / FLIGHT, 0.0, 1.0)
	var travel := smoothstep(.11, 1.0, t)
	# Hold the whole bowl briefly, then turn between the high sockets.
	# Interpolate distance logarithmically to slow the approach near the suit.
	var distance := 5.0 * pow(38.0, 1.0 - travel)
	var pitch := lerpf(deg_to_rad(-65.0), deg_to_rad(-9.0), travel)
	var turn := smoothstep(0.0, .72, t) * 3.0 / maxf(FLIGHT - _age, .001)
	_heading = lerp_angle(_heading, _chase.yaw, minf(1.0, dt * turn))
	var frame := Basis.from_euler(Vector3(pitch, _heading, 0))
	var focus := global_position.lerp(feet + Vector3.UP * 1.35, smoothstep(.34, .72, t))
	var view := Transform3D(frame, focus + frame.z * distance)
	# Match the actual shoulder offset, camera roll and collision-shortened arm.
	_lens.global_transform = view.interpolate_with(_chase.global_transform, smoothstep(.68, 1.0, t))
	_lens.fov = lerpf(76.0, _chase.fov, smoothstep(.28, 1.0, t))

func advance(dt: float, feet: Vector3) -> void:
	if not _chase:
		return
	# A benchmark or pilot viewer can reattach the game with its chase
	# camera current. Resume the same shot on the next simulation step.
	if not _lens.current:
		_lens.make_current()
	_age += dt
	if _age >= FLIGHT:
		clear()
		return
	_frame(dt, feet)
	var scan_age := _age - COUNTDOWN_AT
	if scan_age < 0.0:
		_project_map()
		return
	if _arena:
		_finish_projection()
		scan_started.emit()
		# Movement is live throughout the descent. Place the floor pulse
		# below the player when the reveal begins, then leave it there.
		var ray := PhysicsRayQueryParameters3D.create(feet + Vector3.UP, feet + Vector3.DOWN * 80, 1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not floor_hit.is_empty():
			_pulse.global_position = floor_hit.position + floor_hit.normal * .045
			_pulse.global_basis = Basis(Quaternion(Vector3.UP, floor_hit.normal))
			_pulse.show()
	_scan.set_shader_parameter("sweep", scan_age / REVEAL)
	_scan.set_shader_parameter("opacity", 1.0 - smoothstep(REVEAL, DURATION, scan_age))
	_scan.set_shader_parameter("feet", feet)
	if scan_age - dt < REVEAL and scan_age >= REVEAL:
		# Fade the hologram over the restored cloth and metal.
		materialized.emit()
		for i in _parts.size():
			_parts[i].material_override = _original[i]
			_parts[i].material_overlay = _scan
	var t := scan_age / DURATION
	var radius := .18 + 2.55 * (1.0 - pow(1.0 - t, 3.0))
	_pulse.scale = Vector3(radius, 1.0, radius)
	_pulse.transparency = smoothstep(.12, .84, t)

func clear() -> void:
	_finish_projection()
	if _chase:
		_chase.make_current()
		_chase = null
	hide()
	for i in _parts.size():
		_parts[i].material_override = _original[i]
		_parts[i].material_overlay = _overlays[i]
	_parts.clear()
	_original.clear()
	_overlays.clear()
