extends SubViewportContainer

# The low-poly picture at the top of an upgrade card. It draws the model from
# art/upgrade_art.gd at the card's own pixel size, over one flat field in the
# color of the upgrade's family. The selected card's model turns.
const Art = preload("res://art/upgrade_art.gd")
const Build = preload("res://run/build.gd")
# Each family's color. The passive shares the Stats one.
const FIELDS := {
	"Weapon": Color("d8432f"), "Exploit": Color("2f6fd0"), "Movement": Color("f0b429"),
	"Stat": Color("2e9e7a"), "Passive": Color("2e9e7a"),
}
# Overhead light and fill add up to 1 on the floor, so it melts into the field
# and only the shadow shows.
const FILL := 0.5
const SUN := Vector3(-52, -38, 0)
const REST := -0.3
const SWAY := 0.42
const TALL := 2.6

var _view := SubViewport.new()
var _model := MeshInstance3D.new()
var _age := 0.0
var _angle := REST
# Whether the model turns.
var lively := false

static func field(id: String) -> Color:
	return FIELDS[Build.family(id)]

func _init(id: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	var tint := field(id)
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.positional_shadow_atlas_size = 0
	_view.gui_disable_input = true
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_view)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = tint
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = FILL
	_view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = SUN
	sun.light_energy = (1.0 - FILL) / sin(deg_to_rad(-SUN.x))
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 14.0
	_view.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	ground.position.y = Art.FLOOR
	var paint := StandardMaterial3D.new()
	paint.albedo_color = tint
	paint.roughness = 1.0
	paint.metallic_specular = 0.0
	ground.material_override = paint
	_view.add_child(ground)
	_model.mesh = Art.mesh(id, tint)
	_model.rotation.y = REST
	_view.add_child(_model)
	var camera := Camera3D.new()
	camera.fov = 20.0
	var out := Vector3(0, 0.24, 1).normalized()
	camera.position = Vector3.DOWN * 0.04 + out * (TALL * 0.5 / tan(deg_to_rad(camera.fov * 0.5)))
	camera.basis = Basis.looking_at(-out)
	_view.add_child(camera)
	resized.connect(_redraw)

func _redraw() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _process(dt: float) -> void:
	if lively:
		_age += dt
	else:
		_age = 0.0
	var aim := REST + sin(_age * 1.3) * SWAY
	var next := lerpf(_angle, aim, 1.0 - exp(-dt * 10.0))
	if absf(next - _angle) > 0.0002:
		_angle = next
		_model.rotation.y = _angle
		_redraw()
