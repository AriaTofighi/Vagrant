extends MultiMeshInstance3D

# Faint, blurred streaks that trail behind the body on a dash. They stay inside
# its outline and fade out where they hang.
const CAPACITY := 32
const SPACING := 0.48
const LIFE := 0.22
const OPACITY := 0.3
# How far they sit from the middle of the body, across and up.
const SPREAD := Vector2(0.24, 0.5)
# Start them at the player's back.
const BEHIND := 0.35
const TINTS: Array[Color] = [Color("f4fbff"), Color("bfeaf5")]
# Further than a dash moves between two drawn frames. Anything more is a teleport.
const MOST_TRAVEL := 4.0

class Line:
	var tip: Vector3
	var way: Vector3
	var length: float
	var width: float
	var age := LIFE

var _lines: Array[Line] = []
var _next := 0
var _last := Vector3.ZERO
var _running := false
var _travel := 0.0
var _made := 0

func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	custom_aabb = AABB(Vector3.ONE * -300.0, Vector3.ONE * 600.0)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _streak()
	multimesh.instance_count = CAPACITY
	for i in CAPACITY:
		_lines.append(Line.new())
	clear()

# A flat strip that feathers away to nothing on every side.
func _streak() -> QuadMesh:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
	falloff.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.62), Color(1, 1, 1, 0.16), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = falloff
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = texture
	paint.vertex_color_use_as_albedo = true
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = paint
	return quad

func clear() -> void:
	_running = false
	_made = 0
	for line in _lines:
		line.age = LIFE
	multimesh.visible_instance_count = 0

func advance(center: Vector3, dashing: bool, dt: float) -> void:
	for line in _lines:
		line.age += dt
	var step := center - _last
	if dashing and _running and step.length_squared() > 0.0001 and step.length() < MOST_TRAVEL:
		var way := step.normalized()
		_travel += step.length()
		while _travel >= SPACING:
			_travel -= SPACING
			_leave(center - way * _travel, way)
	elif not _running:
		_travel = 0.0
	_running = dashing
	_last = center
	_draw_lines()

func _leave(at: Vector3, way: Vector3) -> void:
	var line := _lines[_next]
	_next = (_next + 1) % CAPACITY
	# The golden angle spreads them around the body without ever lining up.
	var angle := _made * 2.399963
	var spread := fmod(_made * 0.618034, 1.0)
	_made += 1
	var frame := Basis.looking_at(way, Vector3.RIGHT if absf(way.y) > 0.99 else Vector3.UP)
	var out := sqrt(spread)
	line.tip = at - way * BEHIND + (frame.x * cos(angle) * SPREAD.x + frame.y * sin(angle) * SPREAD.y) * out
	line.way = way
	line.length = lerpf(1.9, 1.1, spread)
	line.width = lerpf(0.15, 0.09, spread)
	line.age = 0.0

func _draw_lines() -> void:
	var camera := get_viewport().get_camera_3d()
	var shown := 0
	for i in CAPACITY:
		var line := _lines[i]
		if line.age >= LIFE:
			continue
		var t := line.age / LIFE
		var alpha := OPACITY * smoothstep(-0.1, 0.15, t) * (1.0 - smoothstep(0.2, 1.0, t))
		var center := line.tip - line.way * line.length * 0.5
		var facing := Vector3.UP
		if camera:
			# Fade out beside the lens, so a forward dash never blocks the view.
			var eye := camera.global_position
			var near := Geometry3D.get_closest_point_to_segment(eye, line.tip, line.tip - line.way * line.length)
			alpha *= smoothstep(1.0, 2.6, eye.distance_to(near))
			facing = eye - center
		if alpha < 0.005:
			continue
		# Lie along the path and turn the flat side to the camera.
		var across := line.way.cross(facing)
		if across.length_squared() < 0.0001:
			across = line.way.cross(Vector3.RIGHT if absf(line.way.y) > 0.99 else Vector3.UP)
		across = across.normalized()
		var frame := Basis(across * line.width, line.way * line.length, across.cross(line.way))
		multimesh.set_instance_transform(shown, Transform3D(frame, center))
		var tint := TINTS[i % TINTS.size()].srgb_to_linear()
		tint.a = alpha
		multimesh.set_instance_color(shown, tint)
		shown += 1
	multimesh.visible_instance_count = shown
