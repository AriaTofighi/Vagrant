extends SceneTree

# Check the ground dash through the default Shift and Ctrl bindings.
# It must match the air burst, stay flat on the deck, respect its cooldown
# and go on shedding its burst in a slide. The pose must never invert.
const Practice = preload("res://practice.gd")
const Kit = preload("res://art/kit.gd")
const SECOND_DASH := 130
const SLIDE_PRESS := 135
const END := 160
var game: Practice
var tick := -12
var start := Vector3.ZERO
var valid := true
var dash_ticks := 0
var dash_distance := -1.0
var max_rise := 0.0
var inverted := false
var slide_before := 0.0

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
	# A long isolated lane keeps both dashes and the slide on flat ground.
	var lane := StaticBody3D.new()
	root.add_child(lane)
	Kit.hull(lane, Vector3(200, 9, -140), Vector3(40, 2, 450))
	game.reset()
	game.player.position = Vector3(200, 10.02, 5)
	game.player.reset_physics_interpolation()
	game.cam.reset(game.player.position)

func check(condition: bool, detail: String) -> void:
	if not condition:
		valid = false
		printerr("FAIL ", detail)

func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	game.controls.sample(event)

func _physics_process(dt: float) -> bool:
	if not game:
		return false
	var body := game.player
	var motion := game.motion
	if tick == 0:
		start = body.position
	# Press, release, a press during the cooldown, then a fresh dash into a slide.
	if tick in [0, 1, 40, 41, SECOND_DASH, SECOND_DASH + 1]:
		key(KEY_SHIFT, tick in [0, 40, SECOND_DASH])
	if tick == SLIDE_PRESS:
		key(KEY_CTRL, true)
		slide_before = body.velocity.slide(Vector3.UP).length()
	game.step_local(game.controls.snapshot(), dt)
	if tick >= 0:
		if not game.model.helmet.global_position.y > game.model.belt.global_position.y:
			inverted = true
		if tick < SECOND_DASH:
			max_rise = maxf(max_rise, absf(body.position.y - start.y))
	if tick == 0:
		check(body.dash_started and body.dash_grounded, "Shift on the deck starts a ground dash")
		check(is_equal_approx(body.dash_time, motion.dash_duration), "dash_time starts at dash_duration (%.4f)" % body.dash_time)
		check(is_equal_approx(body.dash_rest, motion.dash_cooldown), "a dash starts its cooldown")
		check(not body.dash_ready, "a ground dash spends the dash")
		var speed := body.velocity.slide(Vector3.UP).length()
		check(absf(speed - motion.dash_speed) < .01, "ground dash bursts to dash_speed (%.3f)" % speed)
	if tick >= 0 and tick < SECOND_DASH:
		if body.mode == body.Mode.DASH:
			dash_ticks += 1
		elif dash_distance < 0.0:
			dash_distance = start.distance_to(body.position)
	if tick == 40:
		check(not body.dash_started and body.dash_rest > 0.0, "cooldown blocks a second ground dash")
	if tick == SECOND_DASH:
		check(body.dash_started and body.dash_grounded, "ground dash is ready again after the cooldown")
	if tick == SLIDE_PRESS:
		var speed := body.velocity.slide(Vector3.UP).length()
		check(body.sliding and body.low and body.dash_time == 0.0, "Ctrl during a ground dash enters a slide")
		check(speed >= slide_before - .5, "dash speed carries into the slide (%.2f -> %.2f)" % [slide_before, speed])
	tick += 1
	if tick <= END:
		return false
	# 0.17 s at 120 Hz spans 20 full ticks and a partial 21st.
	var expected_ticks := ceili(motion.dash_duration * 120.0 - .0001)
	check(absf(dash_ticks - expected_ticks) <= 1, "dash lasts %d ticks (expected %d)" % [dash_ticks, expected_ticks])
	var low_bound := motion.dash_duration * motion.dash_carry_speed
	var high_bound := (motion.dash_duration + 2.0 / 120.0) * motion.dash_speed
	check(dash_distance > low_bound and dash_distance < high_bound,
		"dash distance %.3f within %.3f..%.3f" % [dash_distance, low_bound, high_bound])
	check(max_rise < .01, "ground dash stays flat (rise %.4f)" % max_rise)
	check(not inverted, "the pose never inverts")
	check(body.is_on_floor(), "the slide stays on the deck")
	var left := body.velocity.slide(Vector3.UP).length()
	check(body.sliding and left <= motion.dash_carry_speed and left > motion.dash_carry_speed - 1.5,
		"the slide sheds the burst like any dash (%.2f)" % left)
	print("Ground dash ticks=", dash_ticks, " distance=", dash_distance, " rise=", max_rise,
		" slide=", slide_before, " inverted=", inverted)
	print("PASS" if valid else "FAIL")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(0 if valid else 1)
	return false
