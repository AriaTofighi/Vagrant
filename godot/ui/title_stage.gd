extends Node3D

# The live shot behind the main menu. The Wanderer waits by the drop on the
# right shoulder of the launch deck. From here the sun sits inside the first
# arch, beside their head. tools/title_check.gd holds that alignment.
# Framing is set in screen fractions, so it holds at any window shape.
const Kit = preload("res://art/kit.gd")
const Command = preload("res://player/command.gd")
const DT := 1.0 / 120.0
const MARK := Vector3(9.3, 4.01, -6.3)
# A long lens from a low angle. It brings the arch and the sun closer.
const FOV := 36.0
const CAMERA_YAW := .62
const CAMERA_PITCH := .06
const CAMERA_HEIGHT := .85
const DISTANCE := 4.4
# Where the Wanderer stands across the right half of the screen.
const ACROSS := .52
const FACING := 1.30
const LOW_READY := -.42
const BREEZE := 8.0
# Only the Wanderer sits on this layer, so the lights never touch the deck.
const HERO_LAYER := 1 << 9

var game
var close_up := false
var _time := 0.0
var _arrival := 0.0
var _closeness := 0.0
var _sway := Vector2.ZERO
var _fill := OmniLight3D.new()
var _rim := OmniLight3D.new()
var _lens := CameraAttributesPractical.new()

func _init(world) -> void:
	game = world

func _ready() -> void:
	for light: OmniLight3D in [_fill, _rim]:
		light.omni_range = 8.0
		light.light_cull_mask = HERO_LAYER
		light.shadow_enabled = false
		light.hide()
		add_child(light)
	# Cool sky from the camera side keeps the dark suit readable. The warm
	# light follows the sun around the far shoulder.
	_fill.light_color = Color("b9cdff")
	_fill.light_energy = 2.0
	_rim.light_color = Color("ffb066")
	_rim.light_energy = 6.0
	_rim.light_specular = 1.4
	_lens.dof_blur_far_enabled = true
	_lens.dof_blur_far_distance = 24.0
	_lens.dof_blur_far_transition = 60.0
	_lens.dof_blur_amount = .035

func enter() -> void:
	_time = 0.0
	_arrival = 0.0
	_closeness = 0.0
	_sway = Vector2.ZERO
	close_up = false
	var player = game.player
	player.reset()
	player.position = MARK
	player.reset_physics_interpolation()
	game.model.equip(false)
	game.model.fade_near_camera(5.0)
	for part: GeometryInstance3D in game.model.find_children("*", "GeometryInstance3D", true, false):
		part.layers |= HERO_LAYER
	_fill.show()
	_rim.show()
	game.cam.attributes = _lens if game.menu.quality >= 1 else null
	_pose(0.0)
	_frame()
	game.course.update_sky(player.position.y)

func leave() -> void:
	_fill.hide()
	_rim.hide()
	game.cam.attributes = null

# Let the boots find the deck. The pose reads floor contact from the body.
func settle() -> void:
	if not game.player.is_on_floor():
		game.player.step(Command.new(), game.motion, game.tune, DT)

func advance(dt: float) -> void:
	dt = minf(dt, .05)
	_time += dt
	_arrival = minf(1.0, _arrival + dt / 2.6)
	_closeness = lerpf(_closeness, float(close_up), 1.0 - exp(-dt * 3.2))
	var view := get_viewport().get_visible_rect()
	var pointer := (get_viewport().get_mouse_position() / view.size * 2.0 - Vector2.ONE).clampf(-1.0, 1.0)
	_sway = _sway.lerp(pointer, 1.0 - exp(-dt * 2.4))
	_pose(dt if game.player.is_on_floor() else 0.0)
	_frame()

func _pose(dt: float) -> void:
	var model = game.model
	# Shift the rifle a little, as if settling its weight.
	var drift := .022 * sin(_time * .47) + .012 * sin(_time * 1.13)
	var aim := Basis(Vector3.UP, FACING + drift) * Basis(Vector3.RIGHT, LOW_READY + .5 * drift)
	model.pose(game.player, FACING, aim, dt, false)
	# Look out over the route, then slowly back toward the sun.
	var glance := smoothstep(-.35, .35, sin(_time * .31)) * 2.0 - 1.0
	model.helmet.rotation.x -= LOW_READY * .55 - .04
	model.helmet.rotation.y += -.20 + .17 * glance
	model.apply_pose()
	# A steady breeze off the edge. Changing its speed would jump the ripple,
	# so gusts only bend the cloth.
	model.streamers(Vector3(1.6 * sin(_time * .9), 1.8 * sin(_time * .63 + 1.0), 0), BREEZE)
	game.course.contacts(game.player.position, Vector3.DOWN * 100, model.sole_center(0), model.sole_center(1))

func _frame() -> void:
	var view := get_viewport().get_visible_rect().size
	if view.y <= 0.0:
		return
	var eased := 1.0 - pow(1.0 - _arrival, 3.0)
	var distance := DISTANCE + .9 * (1.0 - eased) - .45 * _closeness
	var yaw := CAMERA_YAW + .014 * sin(_time * .21) - .011 * _sway.x + .02 * _closeness
	var pitch := CAMERA_PITCH + .006 * sin(_time * .33 + .7) - .007 * _sway.y
	var half := tan(deg_to_rad(FOV) * .5) * distance
	var turn := Basis(Vector3.UP, yaw)
	var at: Vector3 = game.player.position + Vector3.UP * (CAMERA_HEIGHT + .012 * sin(_time * .5))
	at += turn * Vector3(-ACROSS * half * view.aspect() + .05 * _sway.x, 0, distance)
	game.cam.fov = FOV
	game.cam.global_transform = Transform3D(turn * Basis(Vector3.RIGHT, pitch), at)
	var chest: Vector3 = game.player.position + Vector3.UP * 1.2
	_fill.global_position = chest + turn * Vector3(-1.7, 1.2, 2.5)
	_rim.global_position = chest + turn * Vector3(1.5, 1.3, -2.3)
