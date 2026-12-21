extends SceneTree

const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Kit = preload("res://art/kit.gd")
const LAP := 960
enum Trial { MANUAL, AUTO, REPEAT_DASH }

var game: Practice
var tick := 0
var reference := PackedFloat32Array()
var jumps := 0
var dashes := 0
var peak := 0.0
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
	var before := body.velocity.slide(Vector3.UP).length()
	game.step_local(cmd, dt)
	var speed := body.velocity.slide(Vector3.UP).length()
	peak = maxf(peak, speed)
	if body.dash_started and body.dash_grounded:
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
	print(Trial.keys()[trial], " jumps=", jumps, " dashes=", dashes, " peak=", peak, " end=", speed)
	valid = valid and jumps >= 8 and peak <= game.motion.dash_speed + .01
	if trial != Trial.REPEAT_DASH:
		valid = valid and speed <= game.motion.sprint_speed + game.motion.hop_bonus_limit + .01
		return false
	valid = valid and dashes >= 8
	game.fx.audio.clear()
	OS.delay_msec(150)
	quit(0 if valid else 1)
	return false
