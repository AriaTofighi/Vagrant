extends SubViewport

# The low-poly models from the upgrade cards as small square pictures. One
# viewport draws every picture a screen needs, once, at the size it is
# shown, so a screen full of them costs no more than one card.
const Art = preload("res://art/upgrade_art.gd")
const Build = preload("res://run/build.gd")
const Picture = preload("res://ui/upgrade_picture.gd")
const ACROSS := 9
const REACH := 3.0
const FILL := 0.6

var _cells: Dictionary[String, int] = {}
var _side := 0

func _init() -> void:
	own_world_3d = true
	gui_disable_input = true
	msaa_3d = Viewport.MSAA_4X
	positional_shadow_atlas_size = 0
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color.BLACK
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = FILL
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.basis = _view().inverse() * Basis.from_euler(Vector3(deg_to_rad(Picture.SUN.x), deg_to_rad(Picture.SUN.y), 0))
	sun.light_energy = 0.75
	add_child(sun)
	var down := _down()
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = REACH * down
	camera.position = Vector3(REACH * ACROSS * 0.5, -REACH * down * 0.5, 20)
	camera.far = 60.0
	add_child(camera)

static func _down() -> int:
	return ceili(Build.UPGRADES.size() / float(ACROSS))

# The angle that the cards look from. Models turn to it, and the camera does not.
static func _view() -> Basis:
	return Basis.looking_at(-Vector3(0, 0.24, 1).normalized())

# Gets these ready at this many pixels a side.
func prepare(ids: Array, side: int) -> void:
	var stale := side != _side
	if stale:
		_side = side
		size = Vector2i(ACROSS, _down()) * side
	for id: String in ids:
		if not _cells.has(id):
			_cells[id] = _cells.size()
			_place(id)
			stale = true
	if stale:
		render_target_update_mode = SubViewport.UPDATE_ONCE

func has(id: String) -> bool:
	return _cells.has(id)

# One of the prepared pictures, for a screen built from containers.
func picture(id: String) -> TextureRect:
	var part := AtlasTexture.new()
	part.atlas = get_texture()
	part.region = area(id)
	var rect := TextureRect.new()
	rect.texture = part
	rect.custom_minimum_size = Vector2.ONE * _side
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect

func area(id: String) -> Rect2:
	var cell := _cells[id]
	return Rect2(Vector2(cell % ACROSS, cell / ACROSS) * _side, Vector2.ONE * _side)

func _place(id: String) -> void:
	var cell := _cells[id]
	var middle := Vector3(cell % ACROSS + 0.5, -(cell / ACROSS) - 0.5, 0) * REACH
	var tint := Picture.field(id)
	var field := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * REACH
	field.mesh = quad
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = tint
	field.material_override = paint
	field.position = middle + Vector3.BACK * -12.0
	add_child(field)
	var model := MeshInstance3D.new()
	model.mesh = Art.mesh(id, tint)
	# Wide models shrink to fit the square, clear of the level in the corner.
	var turn := _view().inverse() * Basis(Vector3.UP, Picture.REST)
	var bounds := Transform3D(turn, Vector3.ZERO) * model.mesh.get_aabb()
	var fit := minf(1.5, REACH * minf(0.92 / bounds.size.x, 0.84 / bounds.size.y))
	model.transform = Transform3D(turn.scaled(Vector3.ONE * fit), middle + Vector3.UP * REACH * 0.03 - bounds.get_center() * fit)
	add_child(model)
