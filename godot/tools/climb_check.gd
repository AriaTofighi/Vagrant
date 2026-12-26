extends SceneTree

# Headless check of the wall climb: push into a wall in the air to run up it for
# a moment, and over the top if that is close enough. Jump leaves the wall.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const DT := 1.0 / 120.0
const FLOOR := Vector3(0, 300, 0)
var game: Practice
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func block(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	game.add_child(body)
	return body

# Jump from beside a wall of this height. Returns how it went.
func attempt(height: float, held: bool, forward: bool, repress := false, dash_at := -1) -> Dictionary:
	var wall := block(FLOOR + Vector3(0, height * 0.5, -6), Vector3(12, height, 6))
	var p := game.player
	p.reset()
	p.position = FLOOR + Vector3(0, 0.05, -2.2)
	game.cam.yaw = 0.0
	game.cam.pitch = 0.0
	await physics_frame
	var seen := {"top": 0.0, "climbed": 0.0, "out": 0.0, "mantled": false, "kicks": 0, "left": 0.0, "touched": -1, "grabbed": -1, "dashing": 0}
	for i in 360:
		var cmd := Command.new()
		cmd.move = Vector2.UP if forward else Vector2.ZERO
		cmd.jump = i == 20 or (repress and i > 40 and i % 12 == 0)
		cmd.jump_held = i >= 20 and (held or i < 24)
		cmd.dash_pressed = i == dash_at
		if i < dash_at:
			# Hang in the air away from the wall, then dash straight at it.
			cmd.move = Vector2.ZERO
			p.velocity = Vector3.ZERO
			p.position = FLOOR + Vector3(0, 4.0, 0.5)
		game.step_local(cmd, DT)
		await physics_frame
		seen.top = maxf(seen.top, p.position.y - FLOOR.y)
		seen.climbed += DT * int(p.climbing)
		if seen.touched < 0 and i > 20 and p.is_on_wall():
			seen.touched = i
			seen.dashing = i - dash_at
		if seen.grabbed < 0 and p.climbing:
			seen.grabbed = i
		seen.out = maxf(seen.out, p.velocity.z)
		seen.mantled = seen.mantled or p.mantling
		if p.jump_number == p.Jump.WALL:
			seen.kicks += 1
			seen.left = p.climb_left
		if i > 30 and p.is_on_floor():
			break
	seen.on_top = p.is_on_floor() and p.position.y - FLOOR.y > height - 0.2
	wall.queue_free()
	await physics_frame
	return seen

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	block(FLOOR + Vector3.DOWN, Vector3(40, 2, 40))
	var seen := await attempt(3.6, false, true)
	check(seen.on_top, "a low ledge mantles without holding jump %s" % seen)
	seen = await attempt(7.5, false, true)
	check(seen.on_top and seen.mantled and seen.climbed > 0.1, "a climb reaches a 7.5 m ledge %s" % seen)
	seen = await attempt(24.0, false, true)
	check(not seen.mantled and seen.top > 9.0 and seen.top < 13.0, "a tall wall runs out %s" % seen)
	check(absf(seen.climbed - game.motion.climb_time) < 1.5 * DT, "after one climb for each flight")
	check(seen.kicks == 0 and seen.out < 1.0, "and never throws you off by itself")
	seen = await attempt(24.0, true, false)
	check(seen.climbed == 0.0, "holding jump does not climb without pushing in")
	seen = await attempt(24.0, false, true, true)
	check(seen.climbed > 0.0 and seen.out > 10.0, "pressing jump on the wall jumps off it %s" % seen)
	check(seen.kicks == 1, "but only once from the same wall")
	check(seen.left == game.motion.climb_time, "and readies a climb for the next one")
	seen = await attempt(24.0, false, true, false, 40)
	check(seen.dashing > 0 and seen.dashing < 18, "a dash hits the wall in the middle of its burst (%d steps)" % seen.dashing)
	check(seen.grabbed >= 0 and seen.grabbed - seen.touched <= 1, "and climbs on the next step (%d)" % (seen.grabbed - seen.touched))
	seen = await attempt(24.0, false, false, false, 40)
	check(seen.climbed == 0.0, "a dash without pushing in does not climb")
	print("FAIL" if failed else "PASS", " climb_check")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)
