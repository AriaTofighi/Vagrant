extends SceneTree

# Headless check that sliding out of a run is faster than running on, without
# stacking, and that dives gain speed but never load the gun.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0

var game: Practice
var failures := 0
var finished := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func step(cmd := Command.new()) -> void:
	game.step_local(cmd, DT)
	await physics_frame

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	await physics_frame
	var pick := Command.new()
	pick.choice = 1
	await step(pick)
	game.wave_spawner.stop()
	await check_slides()
	await check_dives()
	await check_jumps()
	finished = true
	expect(finished, "ran to completion")
	game.fx.audio.clear()
	print("REWARD_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

# Enter a slide at this speed and return the speed one step later.
func slide_at(speed: float, rest := 0.0) -> float:
	var p := game.player
	p.position = Vector3(0, 0.02, 0)
	p.velocity = Vector3.ZERO
	for i in 4:
		await step()
	p.slide_boost_rest = rest
	p.velocity = Vector3(0, 0, -speed)
	var cmd := Command.new()
	cmd.move = Vector2(0, -1)
	cmd.sprint = true
	cmd.slide_pressed = true
	cmd.slide_held = true
	await step(cmd)
	expect(p.sliding, "enters a slide at %.1f" % speed)
	return p.velocity.slide(Vector3.UP).length()

func check_slides() -> void:
	var p := game.player
	var sprint := game.motion.sprint_speed
	var fast := await slide_at(sprint)
	expect(absf(fast - 26.0) < 0.1, "a sprint slides at 26 (%.2f)" % fast)
	var cmd := Command.new()
	cmd.slide_held = true
	var ahead := 0
	while p.velocity.slide(Vector3.UP).length() > sprint and ahead < 400:
		ahead += 1
		await step(cmd)
	print("sprint slide %.2f m/s, above sprint for %.2f s" % [fast, ahead * DT])
	expect(ahead * DT > 1.0, "the burst lasts over a second")
	expect(p.slide_boost_rest > 0.0, "the burst runs out before the next is ready")
	var run_slide := await slide_at(game.motion.run_speed)
	expect(absf(run_slide - game.motion.run_speed - 6.5) < 0.1, "a run gains 6.5 (%.2f)" % run_slide)
	expect(await slide_at(sprint, 1.0) <= sprint, "no burst during the cooldown")
	expect(await slide_at(3.0) < 6.1, "none from a walk")
	var carried := await slide_at(30.0)
	expect(carried > 29.5 and carried <= 30.0 and p.slide_boost_rest <= 0.0, "a faster entry keeps its speed and the burst (%.2f)" % carried)

# Leave a ledge this high and dive, with an air dash or a double jump on the way.
# Returns the speed gained and the rounds loaded.
func dive_from(height: float, dash := false, double := false) -> Array:
	var p := game.player
	var ledge := StaticBody3D.new()
	root.add_child(ledge)
	if height > 0.0:
		Kit.hull(ledge, Vector3(0, height - 0.5, 2), Vector3(4, 1, 6))
	p.reset()
	p.position = Vector3(0, height + 0.02, 0)
	for i in 6:
		await step()
	expect(p.is_on_floor() and absf(p.position.y - height) < 0.1, "starts at %.1f m" % height)
	var air := 0
	var dive_at := 72 if double else 14
	for i in 360:
		air = 0 if p.is_on_floor() else air + 1
		if air == dive_at:
			# Only the dive may fill it from here.
			game.weapon._end_reload()
			game.weapon._magazines[game.weapon.kind] = 0
		var cmd := Command.new()
		cmd.move = Vector2(0, -1)
		cmd.sprint = true
		cmd.jump = double and (i == 0 or air == 38)
		cmd.dash_pressed = dash and air == 2
		cmd.slide_pressed = air == dive_at
		cmd.slide_held = air >= dive_at
		await step(cmd)
		if air > 4 and p.is_on_floor():
			break
	var found := [p.slide_gain, game.weapon.ammo]
	ledge.queue_free()
	await physics_frame
	return found

func check_dives() -> void:
	for each: Array in [["off a ledge", 5.0, false, false], ["out of an air dash", 5.0, true, false], ["after a double jump", 0.0, false, true]]:
		var found := await dive_from(each[1], each[2], each[3])
		expect(found[0] > 0.0 and found[1] == 0, "a dive %s gains speed and loads nothing %s" % [each[0], found])

func check_jumps() -> void:
	var p := game.player
	p.reset()
	p.position = Vector3(0, 0.02, 0)
	for i in 4:
		await step()
	for i in 21:
		var cmd := Command.new()
		cmd.jump = i == 0 or i == 20
		await step(cmd)
	expect(p.jump_number == p.Jump.AIR and p.dash_ready, "a double jump keeps the air dash")
	# Fall and press just above the floor.
	for i in 240:
		if p.is_on_floor():
			break
		await step()
	p.position.y += 6.0
	var pressed := false
	var jumped := false
	for i in 240:
		var cmd := Command.new()
		if not pressed and i > 2 and p.velocity.y < -8.0 and p.position.y < -p.velocity.y * 0.06:
			cmd.jump = true
			pressed = true
		await step(cmd)
		jumped = jumped or p.jump_number == p.Jump.GROUND
		if jumped or (pressed and p.jump_number != p.Jump.NONE):
			break
	expect(pressed and jumped, "a press just before landing jumps from the ground")
