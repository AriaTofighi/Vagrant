extends Node3D

# The live shot behind the main menu. The Wanderer stands on the right with their
# back to the camera, looking down a dark hall at a white doorway. The hall is
# in ui/title_hall.gd. tools/title_check.gd holds the framing.
# Framing is set in screen fractions, so it holds at any window shape.
const Command = preload("res://player/command.gd")
const Hall = preload("res://ui/title_hall.gd")
const RetroScreen = preload("res://art/retro_screen.gdshader")
const DT := 1.0 / 120.0
# Far behind the practice course, which is out of sight while the title is up.
const HALL_AT := Vector3(0, 0, -1200)
# A long lens from a low angle. It brings the doorway closer.
const FOV := 36.0
const CAMERA_PITCH := .06
const CAMERA_HEIGHT := .85
const DISTANCE := 4.4
# Where the Wanderer stands across the right half of the screen, and where the
# doorway starts.
const ACROSS := .52
const DOOR_ACROSS := .08
# Windows narrower than this pull the camera back instead of crowding the menu.
const NARROW := 1.5
# Turned a little from the doorway, so the shot has some of the face and rifle.
const FACING := .42
const LOW_READY := -.42
# Only the Wanderer sits on this layer, so the lights never touch the hall.
const HERO_LAYER := 1 << 9

var game
var close_up := false
var hall := Hall.new()
# The dithered picture under the interface, as in a run.
var picture := CanvasLayer.new()
var _time := 0.0
var _arrival := 0.0
var _closeness := 0.0
var _sway := Vector2.ZERO
var _fill := OmniLight3D.new()
var _rim := OmniLight3D.new()

func _init(world) -> void:
	game = world

func _ready() -> void:
	add_child(hall)
	hall.position = HALL_AT
	hall.hide()
	for light: OmniLight3D in [_fill, _rim]:
		light.omni_range = 8.0
		light.light_cull_mask = HERO_LAYER
		light.shadow_enabled = false
		light.hide()
		add_child(light)
	# A cool fill from the camera side keeps the dark clothes readable. The rim
	# comes from the doorway.
	_fill.light_color = Color("b9cdff")
	_fill.light_energy = 2.6
	_rim.light_color = Color("eaf4ff")
	_rim.light_energy = 5.0
	_rim.light_specular = 1.4
	_build_picture()

func _build_picture() -> void:
	# Under the interface, which has the layer above.
	picture.layer = 0
	picture.hide()
	var glass := ColorRect.new()
	glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lens := ShaderMaterial.new()
	lens.shader = RetroScreen
	glass.material = lens
	picture.add_child(glass)
	add_child(picture)

func enter() -> void:
	_time = 0.0
	_arrival = 0.0
	_closeness = 0.0
	_sway = Vector2.ZERO
	close_up = false
	var player = game.player
	player.reset()
	player.position = HALL_AT + Vector3.UP * .01
	player.reset_physics_interpolation()
	game.model.equip(0)
	game.model.fade_near_camera(5.0)
	for part: GeometryInstance3D in game.model.find_children("*", "GeometryInstance3D", true, false):
		part.layers |= HERO_LAYER
	hall.art.material.set_shader_parameter("player_feet", player.position)
	_show(true)
	_pose(0.0)
	_frame()

func leave() -> void:
	_show(false)

# The hall and the practice course take turns, so only one is ever drawn.
func _show(on: bool) -> void:
	hall.visible = on
	_fill.visible = on
	_rim.visible = on
	game.course.visible = not on
	game.range_root.visible = not on
	game.cam.environment = hall.atmosphere if on else null
	if on:
		_apply_settings()
	else:
		picture.hide()

# The display settings can change while the title is up.
func _apply_settings() -> void:
	var detailed: bool = game.menu.quality >= 1
	picture.visible = game.menu.retro_picture
	hall.beam.shadow_enabled = detailed
	hall.atmosphere.glow_enabled = detailed

# Let the boots find the board. The pose reads floor contact from the body.
func settle() -> void:
	if not game.player.is_on_floor():
		game.player.step(Command.new(), game.motion, DT)

func advance(dt: float) -> void:
	dt = minf(dt, .05)
	_time += dt
	_arrival = minf(1.0, _arrival + dt / 2.6)
	_closeness = lerpf(_closeness, float(close_up), 1.0 - exp(-dt * 3.2))
	var view := get_viewport().get_visible_rect()
	var pointer := (get_viewport().get_mouse_position() / view.size * 2.0 - Vector2.ONE).clampf(-1.0, 1.0)
	_sway = _sway.lerp(pointer, 1.0 - exp(-dt * 2.4))
	_apply_settings()
	_pose(dt if game.player.is_on_floor() else 0.0)
	_frame()

func _pose(dt: float) -> void:
	var model = game.model
	# Shift the rifle a little, as if settling its weight.
	var drift := .022 * sin(_time * .47) + .012 * sin(_time * 1.13)
	var aim := Basis(Vector3.UP, FACING + drift) * Basis(Vector3.RIGHT, LOW_READY + .5 * drift)
	model.pose(game.player, FACING, aim, dt, false)
	# Look at the doorway, away into the racks, then slowly back.
	var glance := smoothstep(-.35, .35, sin(_time * .31))
	model.helmet.rotation.x -= LOW_READY * .55 - .04
	model.helmet.rotation.y += -.34 + .26 * glance
	model.apply_pose()

func _frame() -> void:
	var view := get_viewport().get_visible_rect().size
	if view.y <= 0.0:
		return
	var aspect := view.aspect()
	var eased := 1.0 - pow(1.0 - _arrival, 3.0)
	var distance := (DISTANCE + .9 * (1.0 - eased) - .45 * _closeness) * maxf(1.0, NARROW / aspect)
	var slope := tan(deg_to_rad(FOV) * .5) * aspect
	var aside := ACROSS * slope * distance
	# Turn until the doorway, straight ahead of the Wanderer, is where it belongs.
	var away := -Hall.WALL
	var door := DOOR_ACROSS * slope * (distance + away) + Hall.DOOR.x * .5
	var yaw := asin(clampf((door - aside) / away, -1.0, 1.0))
	yaw += .006 * sin(_time * .21) - .006 * _sway.x
	var pitch := CAMERA_PITCH + .006 * sin(_time * .33 + .7) - .007 * _sway.y
	var turn := Basis(Vector3.UP, yaw)
	var at: Vector3 = game.player.position + Vector3.UP * (CAMERA_HEIGHT + .012 * sin(_time * .5))
	at += turn * Vector3(-aside + .05 * _sway.x, 0, distance)
	game.cam.fov = FOV
	game.cam.global_transform = Transform3D(turn * Basis(Vector3.RIGHT, pitch), at)
	var chest: Vector3 = game.player.position + Vector3.UP * 1.2
	_fill.global_position = chest + turn * Vector3(-1.7, 1.2, 2.5)
	_rim.global_position = chest + turn * Vector3(-.9, 1.5, -2.3)
