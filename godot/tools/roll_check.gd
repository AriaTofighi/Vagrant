extends SceneTree

# Check the visible pose as well as the movement. A static crouch can travel
# the full distance while the animation is broken.
const Practice = preload("res://practice.gd")
const ROLL_TICKS := 72
var game: Practice
var tick := -12
var start := Vector3.ZERO
var inverted := false
var active_ticks := 0
var timer_matches_mode := true

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	# Keep the full 11.76 m roll on the flat deck behind the new launch edge.
	game.player.position.z += 4.0
	game.cam.reset(game.player.position)
	game.set_physics_process(false)
	game.set_process_input(false)

func _physics_process(dt: float) -> bool:
	if not game:
		return false
	if tick == 0:
		start = game.player.position
	if tick in [0, 1]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_SHIFT
		event.pressed = tick == 0
		game.controls.sample(event)
	game.step_local(game.controls.snapshot(), dt)
	if game.player.rolling != (game.player.roll_time > 0.0):
		timer_matches_mode = false
	if game.player.rolling:
		active_ticks += 1
	var head_above_belt := game.model.helmet.global_position.y > game.model.belt.global_position.y
	if tick >= 0 and not head_above_belt:
		inverted = true
	tick += 1
	if tick <= ROLL_TICKS:
		return false
	var distance := start.z - game.player.position.z
	var ready := game.player.roll_time == 0.0 and game.player.is_on_floor() and head_above_belt
	var valid := timer_matches_mode and inverted and ready and active_ticks == ROLL_TICKS and absf(distance - 11.76) < 0.02
	print("Roll ticks=", active_ticks, " distance=", distance, " inverted=", inverted, " recovered=", ready)
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(0 if valid else 1)
	return false
