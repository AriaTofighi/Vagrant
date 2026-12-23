extends SceneTree

# Headless check of the wall climb: hold jump into a wall to run up it for a
# moment, and over the top if that is close enough. Walls never throw you off.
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
func attempt(height: float, held: bool, forward: bool, repress := false) -> Dictionary:
	var wall := block(FLOOR + Vector3(0, height * 0.5, -6), Vector3(12, height, 6))
	var p := game.player
	p.reset()
	p.position = FLOOR + Vector3(0, 0.05, -2.2)
	game.cam.yaw = 0.0
	game.cam.pitch = 0.0
	await physics_frame
	var seen := {"top": 0.0, "climbed": 0.0, "out": 0.0, "mantled": false, "fell": 0}
	for i in 360:
		var cmd := Command.new()
		cmd.move = Vector2.UP if forward else Vector2.ZERO
		cmd.jump = i == 20 or (repress and i > 40 and i % 12 == 0)
		cmd.jump_held = i >= 20 and (held or i < 24)
		game.step_local(cmd, DT)
		await physics_frame
		seen.top = maxf(seen.top, p.position.y - FLOOR.y)
		seen.climbed += DT * int(p.climbing)
		seen.out = maxf(seen.out, p.velocity.z)
		seen.mantled = seen.mantled or p.mantling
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
	var seen := await attempt(3.6, true, true)
	check(seen.on_top, "a low ledge still mantles %s" % seen)
	seen = await attempt(7.5, true, true)
	check(seen.on_top and seen.mantled and seen.climbed > 0.1, "a climb reaches a 7.5 m ledge %s" % seen)
	seen = await attempt(20.0, true, true)
	check(not seen.mantled and seen.top > 6.0 and seen.top < 9.0, "a tall wall runs out %s" % seen)
	check(is_equal_approx(snappedf(seen.climbed, 0.01), game.motion.climb_time), "after one climb for each flight")
	seen = await attempt(20.0, false, true)
	check(seen.climbed == 0.0 and seen.top < 3.5, "a tap only jumps %s" % seen)
	seen = await attempt(20.0, true, false)
	check(seen.climbed == 0.0, "nor does it climb without pushing in")
	seen = await attempt(20.0, true, true, true)
	check(seen.out < 1.0 and seen.top < 9.0, "pressing jump again never kicks off the wall %s" % seen)
	print("FAIL" if failed else "PASS", " climb_check")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)
