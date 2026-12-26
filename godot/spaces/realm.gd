extends "res://grounded_arena.gd"

# What the three Spaces of a run share. A Space is built from low-poly shapes on
# a flat floor at y = 0, inside an invisible octagonal wall. The map itself is a
# file in maps/, made with the map editor. To add a Space:
#   1. Extend this script. Set title in _init(), override _dress_space() for sky,
#      fog and light, and name the map's file in spaces/map_file.gd.
#   2. Write its rule in a script that extends spaces/rules.gd, and return it
#      from _make_districts().
#   3. Add both the Space and its Agent to spaces/directory.gd, and its name to a
#      plan in run/levels.gd.
# A jump rises 2.5 m and an air jump 2 m more, a sprint is 20 m/s, and a ramp
# should be no steeper than 35 degrees.
const Lowpoly = preload("res://art/lowpoly.gd")
const RetroScreen = preload("res://art/retro_screen.gdshader")
const Pieces = preload("res://spaces/pieces.gd")
const MapFile = preload("res://spaces/map_file.gd")
const FLOOR_Y := 0.0
const CEILING := 72.0
const RINGS: Array[float] = [30.0, 56.0, 84.0]

var art := Lowpoly.new(4219)
# The dithered picture under the interface. The settings can turn it off.
var picture := CanvasLayer.new()
# The map. The editor sets its own before the Space is ready.
var file: MapFile
# What the pieces of the map leave for the game to find.
var start := Transform3D(Basis.IDENTITY, Vector3(0, FLOOR_Y + 0.02, 24.0))
# Where each crate is and whether it holds health.
var crates: Array[Dictionary] = []
var buses: Array[Pieces.MemoryRules.Bus] = []
# Words on the map, with the text as it was written.
var signs: Dictionary[Label3D, String] = {}
# For the practice map: target plates, weapon pads by kind, places to start again
# after a fall, and the box where the squad fights.
var plates: Array[Dictionary] = []
var guns: Dictionary[int, Vector3] = {}
var retries: Array[Array] = []
var fight := AABB()
# Pieces a machine would hit its head on, and floor with a ramp low overhead, as
# x, z and how far it reaches.
var overhead: Array[AABB] = []
var low: Array[Vector3] = []

func _ready() -> void:
	_rng.seed = hash(title)
	if not file:
		file = MapFile.open(title)
	_setup_atmosphere()
	_build_wall()
	_build_space()
	_build_map(false)
	_build_spawn_points()
	districts = _make_districts()
	districts.build(self)
	for part in art.flush(self):
		_projection_surfaces.append(part)
	_build_map(true)
	art.flush(self, false)
	_drifting_dust()
	_build_picture()

# --- What a Space overrides ----------------------------------------------

func _dress_space() -> void:
	pass

# Anything the Space's rule needs in one fixed place. The rest is in the map.
func _build_space() -> void:
	pass

# --- The map -------------------------------------------------------------

# Distant scenery comes last, on its own, because it casts no shadow.
func _build_map(far: bool) -> void:
	for piece in file.all():
		if Pieces.known(piece) and (Pieces.has_field(piece, "far") and Pieces.field(piece, "far")) == far:
			Pieces.build(self, piece)

# The map's own changes to the sky and light, over what the Space set.
func _apply_look() -> void:
	var look := file.look
	if look.has("haze") or look.has("density"):
		haze(look.get("haze", atmosphere.background_color), look.get("density", atmosphere.fog_density))
	atmosphere.ambient_light_color = look.get("ambient", atmosphere.ambient_light_color)
	atmosphere.ambient_light_energy = look.get("ambient_energy", atmosphere.ambient_light_energy)
	sun.rotation_degrees.x = look.get("sun_pitch", sun.rotation_degrees.x)
	sun.rotation_degrees.y = look.get("sun_yaw", sun.rotation_degrees.y)
	sun.light_color = look.get("sun_tint", sun.light_color)
	sun.light_energy = look.get("sun_energy", sun.light_energy)

# Fill in the keys that signs name in braces.
func name_keys(controls) -> void:
	for label in signs:
		var words := signs[label]
		for action: String in controls.DEFAULTS:
			words = words.replace("{%s}" % action, controls.label(action))
		label.text = words

# --- Pieces --------------------------------------------------------------

# A block to stand on or hide behind, by the middle of its foot. Blocks near the
# floor are routed around by machines. Set route to false for one they fit under.
func block(foot: Vector3, size: Vector3, tint: Color, kind := Lowpoly.PLAIN, glow := 0.0, yaw := 0.0, route := true) -> StaticBody3D:
	var middle := foot + Vector3.UP * size.y * 0.5
	var turn := Basis(Vector3.UP, yaw)
	art.box(Transform3D(turn, middle), size, tint, kind, glow)
	var body := solid(middle, size)
	body.rotation.y = yaw
	if route and foot.y < 1.5 and size.y > 0.6:
		register_obstacle(middle, (turn.x.abs() * size.x + turn.z.abs() * size.z))
	return body

# A thin floor, by the middle of its top surface.
func slab(top: Vector3, size: Vector2, tint: Color, kind := Lowpoly.PANEL, thick := 1.0, yaw := 0.0, glow := 0.0) -> StaticBody3D:
	return block(top + Vector3.DOWN * thick, Vector3(size.x, thick, size.y), tint, kind, glow, yaw, false)

# A slope between two points on its top surface. Machines can walk up it.
func ramp(from: Vector3, to: Vector3, width: float, tint: Color, kind := Lowpoly.PANEL, thick := 0.8, glow := 0.0) -> StaticBody3D:
	var along := to - from
	var turn := Basis.looking_at(along, Vector3.UP)
	var middle := (from + to) * 0.5 - turn.y * thick * 0.5
	var size := Vector3(width, thick, along.length())
	art.box(Transform3D(turn, middle), size, tint, kind, glow)
	var body := solid(middle, size)
	body.basis = turn
	return body

# A column with few sides, by the middle of its foot.
func pillar(foot: Vector3, radius: float, height: float, sides: int, tint: Color, kind := Lowpoly.PLAIN, glow := 0.0) -> StaticBody3D:
	art.prism(Transform3D(Basis.IDENTITY, foot), radius, radius, height, sides, tint, kind, glow)
	return column(foot, radius, height)

# Only the collision of a pillar.
func column(foot: Vector3, radius: float, height: float, route := true) -> StaticBody3D:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var body := shaped(Transform3D(Basis.IDENTITY, foot + Vector3.UP * height * 0.5), shape)
	if route and foot.y < 1.5 and height > 0.6:
		register_obstacle(body.position, Vector3(radius * 2.0, height, radius * 2.0))
	return body

func shaped(frame: Transform3D, shape: Shape3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	holder.add_child(body)
	body.transform = frame
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	return body

# A part drawn on its own, which should still take the arena's projection.
func add_drawn(part: GeometryInstance3D) -> void:
	_projection_surfaces.append(part)

# Somewhere a machine can drop in, if there is room for one.
func drop_pad(at: Vector3) -> void:
	if at.y > 1.0 or spawn_clear(at):
		ground_spawn_points.append(at + Vector3.UP * 0.02)

# --- The common ground ---------------------------------------------------

func _setup_atmosphere() -> void:
	super()
	atmosphere.background_mode = Environment.BG_COLOR
	atmosphere.sky = null
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	atmosphere.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	atmosphere.adjustment_enabled = false
	atmosphere.glow_intensity = 0.5
	atmosphere.fog_height_density = 0.0
	atmosphere.fog_aerial_perspective = 0.0
	sun.light_angular_distance = 0.0
	_dress_space()
	_apply_look()

# Plain fog that swallows the distance, in the colour of the sky behind it.
func haze(tint: Color, density: float) -> void:
	atmosphere.background_color = tint
	atmosphere.fog_light_color = tint
	atmosphere.fog_light_energy = 1.0
	atmosphere.fog_sun_scatter = 0.0
	atmosphere.fog_density = density

func _build_wall() -> void:
	var diagonal := (ARENA_HALF + RIM_STRAIGHT_HALF) / sqrt(2.0)
	var bevel := (ARENA_HALF - RIM_STRAIGHT_HALF) * sqrt(2.0)
	for i in 8:
		var yaw := i * PI * 0.25
		var distance := ARENA_HALF if i % 2 == 0 else diagonal
		var span := RIM_STRAIGHT_HALF * 2.0 if i % 2 == 0 else bevel
		var wall := solid(Basis(Vector3.UP, yaw) * Vector3(0, 80.0, -distance - 1.0), Vector3(span + 2.0, 170.0, 2.0))
		wall.rotation.y = yaw
		wall.set_meta("perimeter", true)

func _build_spawn_points() -> void:
	for ring in RINGS.size():
		for i in 16:
			drop_pad(Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 0.5 * (ring % 2)) / 16.0) * RINGS[ring])
	for i in 12:
		var axis := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12.0)
		air_spawn_points.append(axis * 43.0 + Vector3.UP * 13.0)
		air_spawn_points.append(axis.rotated(Vector3.UP, PI / 12) * 83.0 + Vector3.UP * 20.0)
	ground_spawn_points.assign(ground_spawn_points.filter(open_above))

# Whether a machine that drops in here has nothing over its head.
func open_above(at: Vector3) -> bool:
	if at.y <= 1.0:
		for spot in low:
			if Vector2(at.x - spot.x, at.z - spot.z).length() < spot.y:
				return false
	for piece in overhead:
		var near := piece.grow(0.6)
		if at.x > near.position.x and at.x < near.end.x and at.z > near.position.z and at.z < near.end.z \
				and piece.end.y > at.y + 0.2 and piece.position.y < at.y + 5.4:
			return false
	return true

func _build_picture() -> void:
	# Under the interface, which has the layer above.
	picture.layer = 0
	var glass := ColorRect.new()
	glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lens := ShaderMaterial.new()
	lens.shader = RetroScreen
	glass.material = lens
	picture.add_child(glass)
	add_child(picture)

func ground_y_at(_pos: Vector3) -> float:
	return FLOOR_Y

func combat_arena_bounds() -> AABB:
	return AABB(Vector3(-ARENA_HALF, FLOOR_Y, -ARENA_HALF), Vector3(ARENA_HALF * 2.0, CEILING, ARENA_HALF * 2.0))

func spawn_transform() -> Transform3D:
	return start

func contacts(feet: Vector3, hunter: Vector3, _left: Vector3, _right: Vector3) -> void:
	art.material.set_shader_parameter("player_feet", feet)
	art.material.set_shader_parameter("hunter_feet", hunter)

