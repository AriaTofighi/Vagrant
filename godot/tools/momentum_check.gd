extends SceneTree

const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Kit = preload("res://art/kit.gd")
const LAP := 960
# No mix of dashes, slides and jumps holds more than this for long.
const CRUISE := 30.0
enum Trial { MANUAL, AUTO, REPEAT_DASH, DASH_SLIDE, MIXED }

var game: Practice
var tick := 0
var reference := PackedFloat32Array()
var jumps := 0
var dashes := 0
var peak := 0.0
var travelled := 0.0
var since_dash := 0
var valid := true

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	# Separate the landing response from acceleration on the Practice ramp.
	var lane := StaticBody3D.new()
	root.add_child(lane)
	Kit.hull(lane, Vector3(200, 9, -140), Vector3(40, 2, 450))

func _physics_process(dt: float) -> bool:
	if not game:
		return false
	var body := game.player
	var trial := floori(float(tick) / LAP)
	var at := tick % LAP
	if at == 0:
		game.reset()
		body.position = Vector3(200, 10.02, 5)
		game.cam.reset(body.position)
		jumps = 0
		dashes = 0
		peak = 0.0
		travelled = 0.0
		since_dash = 0
	var cmd := Command.new()
	if at >= 12:
		cmd.move = Vector2.UP
		cmd.sprint = true
	cmd.dash_pressed = at == 50
	# Jump once the ground dash has shed its burst so the first hop carries the run.
	cmd.jump = at == 72
	if at > 72:
		match trial:
			Trial.MANUAL:
				cmd.jump = body.is_on_floor()
			Trial.AUTO:
				cmd.auto_hop = true
				cmd.jump_held = true
			Trial.REPEAT_DASH:
				# Dash whenever the cooldown allows and jump out of each burst.
				cmd.dash_pressed = body.is_on_floor() and body.mode != body.Mode.DASH
				cmd.jump = body.is_on_floor() and body.mode == body.Mode.DASH
			Trial.DASH_SLIDE:
				# Hold Slide and dash whenever it is ready.
				cmd.dash_pressed = body.is_on_floor() and (body.dash_ready or body.dash_rest <= dt)
				cmd.slide_held = true
				cmd.jump = false
			Trial.MIXED:
				# Cut every ground dash short with a slide, hop out and dash again,
				# in the air if it comes back there.
				var ready := body.is_on_floor() and (body.dash_ready or body.dash_rest <= dt)
				cmd.dash_pressed = ready or (not body.is_on_floor() and body.dash_ready)
				cmd.slide_pressed = body.is_on_floor() and since_dash == 0
				cmd.slide_held = body.is_on_floor() and since_dash < 2
				cmd.jump = body.is_on_floor() and not ready and since_dash >= 3
	var before := body.velocity.slide(Vector3.UP).length()
	game.step_local(cmd, dt)
	var speed := body.velocity.slide(Vector3.UP).length()
	peak = maxf(peak, speed)
	since_dash = 0 if body.dash_started else since_dash + 1
	if at >= 240:
		travelled += speed * dt
	if body.dash_started:
		dashes += 1
	if body.jump_number == body.Jump.GROUND:
		if jumps == 0:
			valid = valid and before > game.motion.sprint_speed and absf(speed - before) < .01
		jumps += 1
	if trial == Trial.MANUAL:
		reference.append(speed)
	elif trial == Trial.AUTO:
		valid = valid and absf(speed - reference[at]) < .001
	tick += 1
	if tick % LAP != 0:
		return false
	var average := travelled / ((LAP - 240) * dt)
	print(Trial.keys()[trial], " jumps=", jumps, " dashes=", dashes, " peak=", peak, " average=", average, " end=", speed)
	valid = valid and (jumps >= 8 or trial == Trial.DASH_SLIDE) and peak <= game.motion.dash_speed + .01
	if trial < Trial.REPEAT_DASH:
		valid = valid and speed <= game.motion.sprint_speed + game.motion.hop_bonus_limit + .01
		return false
	valid = valid and dashes >= 7 and average < CRUISE
	if trial != Trial.MIXED:
		return false
	print("PASS" if valid else "FAIL")
	game.fx.audio.clear()
	OS.delay_msec(150)
	quit(0 if valid else 1)
	return false
