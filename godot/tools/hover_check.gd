extends SceneTree

const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Kit = preload("res://art/kit.gd")
const DT := 1.0 / 120.0

var game: Practice
var valid := true
var phase := 0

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
	# The hover kill check shoots one light enemy, standing by outside combat.
	game.add_enemy(Practice.Catalog.create("SKITTERER"), Practice.Course.FIGHT + Vector3(0, .02, 30),
		game.course.combat_arena_bounds(), game.course.chase_obstacles)
	# Isolated test geometry: flat lane, blocking wall, and high drop platform.
	var arena := StaticBody3D.new()
	root.add_child(arena)
	Kit.hull(arena, Vector3(200, 9, -140), Vector3(40, 2, 450))
	Kit.hull(arena, Vector3(200, 12, -10), Vector3(12, 4, 2))
	Kit.hull(arena, Vector3(260, 49, 0), Vector3(12, 2, 12))

func check(condition: bool, detail: String) -> void:
	if not condition:
		valid = false
		printerr("FAIL ", detail)

func place_player(at: Vector3, yaw := 0.0, pitch := 0.0) -> void:
	game.reset()
	game.player.position = at
	game.player.velocity = Vector3.ZERO
	game.player.reset_physics_interpolation()
	game.cam.reset(at)
	game.cam.yaw = yaw
	game.cam.pitch = pitch
	game.cam.place()

func run_ticks(count: int, builder: Callable) -> void:
	for i in count:
		var cmd: Command = builder.call(i)
		game.step_local(cmd, DT)

var combat_tick := 0
var first_hit_gain := false
var kill_seen := false

func _physics_process(_dt: float) -> bool:
	if not game:
		return false
	# Wait one frame for the new StaticBody3D shapes to register in Jolt.
	if phase == 0:
		phase = 1
		return false
	if phase == 1:
		test_gravity_and_drain()
		test_recharge_sources()
		test_tech()
		test_interrupts()
		test_toggle()
		test_jump_hover()
		# Prepare real-tick combat check so Jolt broadphase updates between shots.
		place_player(Vector3(0, 17.0, 16.0))
		game.player.hover_charge = 0.40
		# Two shots to the core, so one hit comes before the kill.
		game.enemies[0].hp = 100
		combat_tick = 0
		first_hit_gain = false
		kill_seen = false
		phase = 2
		return false
	if phase == 2:
		var body := game.player
		var motion := game.motion
		var enemy := game.enemies[0]
		game.cam.recoil = 0.0
		game.cam._pending_rise = 0.0
		for _iter in 3:
			var to_target := (enemy.core.global_position - game.cam.global_position).normalized()
			game.cam.yaw = atan2(-to_target.x, -to_target.z)
			game.cam.pitch = asin(clampf(to_target.y, -0.99, 0.99))
			game.cam.place()
		var cmd := Command.new()
		cmd.hover = true
		cmd.hover_pressed = combat_tick == 0
		cmd.fire = combat_tick >= 1 and enemy.hp > 0
		cmd.fire_pressed = combat_tick == 1
		var hp_before := enemy.hp
		var before := body.hover_charge
		game.step_local(cmd, DT)
		if enemy.hp < hp_before and enemy.hp > 0:
			first_hit_gain = first_hit_gain or (body.hovering and body.hover_charge > before)
		if hp_before > 0 and enemy.hp == 0:
			kill_seen = true
			check(body.hover_charge > before + motion.hover_kill_bonus * 0.85,
				"kill bonus refunded hover charge while hovering (before=%.3f after=%.3f)" % [before, body.hover_charge])
		combat_tick += 1
		if not kill_seen and combat_tick < 65:
			return false
		check(first_hit_gain, "weapon hit refunded hover charge during active hover")
		check(kill_seen, "enemy eliminated during hover combat check (hp=%d)" % enemy.hp)
		print("hover_check ", "PASS" if valid else "FAIL")
		game.fx.audio.clear()
		OS.delay_msec(150)
		quit(0 if valid else 1)
		return true
	return false

# Height gained by a jump, with hover held or not. Ends just past the top.
func jump_height(hovering: bool) -> float:
	var from := game.player.position.y
	var top := from
	for i in 50:
		var cmd := Command.new()
		cmd.jump = i == 0
		cmd.hover = hovering
		game.step_local(cmd, DT)
		top = maxf(top, game.player.position.y)
	return top - from

func test_gravity_and_drain() -> void:
	var body := game.player
	var motion := game.motion
	# Holding hover through a jump keeps its normal height, then floats from the top.
	place_player(Vector3(260, 50.02, 0.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	var plain := jump_height(false)
	place_player(Vector3(260, 50.02, 0.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	var floated := jump_height(true)
	check(body.hovering, "hover floats the player at the top of a jump")
	check(floated - plain < 0.6, "hover does not stretch a jump (%.2f m against %.2f m)" % [floated, plain])
	# Step off the high platform and let downward speed exceed -15 m/s.
	place_player(Vector3(260, 50.02, -5.5))
	run_ticks(65, func(i: int) -> Command:
		var cmd := Command.new()
		if i < 20:
			cmd.move = Vector2.UP
			cmd.sprint = true
		return cmd
	)
	var fall_before := body.velocity.y
	check(fall_before < -12.0, "reached fast fall before hover (vy=%.2f)" % fall_before)
	# Engage hover and verify fall arrest + reduced gravity + drain.
	var started_seen := false
	var prev_charge := body.hover_charge
	var strictly_drained := true
	run_ticks(60, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.move = Vector2.UP
		cmd.hover = true
		cmd.hover_pressed = i == 0
		return cmd
	)
	check(body.hovering, "still hovering after 0.5 s")
	check(body.velocity.y > -motion.hover_max_fall - 0.5,
		"fall arrested near hover_max_fall (vy=%.2f)" % body.velocity.y)
	check(body.hover_charge < prev_charge - 0.10, "hover charge drained while moving in air")
	# Measure reduced gravity on a single tick once settled.
	var vy_a := body.velocity.y
	var cmd_hold := Command.new()
	cmd_hold.hover = true
	game.step_local(cmd_hold, DT)
	var dv := vy_a - body.velocity.y
	check(dv < motion.fall_gravity * DT * 0.25, "gravity greatly reduced while hovering (dv=%.4f)" % dv)
	# Keep hovering until fuel runs out (at most 400 ticks).
	var ended_tick := -1
	for i in 400:
		var cmd := Command.new()
		cmd.hover = true
		cmd.move = Vector2.UP
		var before := body.hover_charge
		game.step_local(cmd, DT)
		if body.hover_started:
			started_seen = true
		if body.hovering and body.hover_charge >= before:
			strictly_drained = false
		if body.hover_ended:
			ended_tick = i
			break
	check(not started_seen, "did not spuriously restart mid-hover")
	check(strictly_drained, "hover charge strictly decreased without self-recharging from movement")
	# Holding hover on an empty tank must not stutter back into a hover.
	body.hover_charge = 0.5
	for i in 20:
		var held := Command.new()
		held.hover = true
		game.step_local(held, DT)
		started_seen = started_seen or body.hovering
	check(not started_seen, "an empty tank waits for the key to be released")
	body.hover_charge = 0.0
	check(ended_tick >= 0 and not body.hovering and is_zero_approx(body.hover_charge),
		"hover ended cleanly at 0 charge (ended_tick=%d charge=%.4f)" % [ended_tick, body.hover_charge])
	# Hysteresis: cannot restart below hover_min_start even while airborne and holding hover.
	place_player(Vector3(260, 50.02, 0.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	body.hover_charge = motion.hover_min_start * 0.5
	run_ticks(10, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.jump = i == 0
		cmd.hover = i >= 1
		cmd.hover_pressed = i == 1
		return cmd
	)
	check(not body.hovering, "hover locked out below hover_min_start")

func test_recharge_sources() -> void:
	var body := game.player
	var motion := game.motion
	# 1. Standing still: passive recharge only.
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	body.hover_charge = 0.0
	run_ticks(120, func(_i: int) -> Command: return Command.new())
	var passive_gain := body.hover_charge
	check(absf(passive_gain - motion.hover_passive_rate) < 0.015,
		"passive recharge over 1 s matches rate (got %.4f expected %.4f)" % [passive_gain, motion.hover_passive_rate])
	# 2. Sprinting on open lane: passive + movement recharge.
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	body.hover_charge = 0.0
	run_ticks(120, func(_i: int) -> Command:
		var cmd := Command.new()
		cmd.move = Vector2.UP
		cmd.sprint = true
		return cmd
	)
	var sprint_gain := body.hover_charge
	check(sprint_gain > passive_gain + 0.05,
		"sprinting recharges much faster than standing still (sprint=%.4f passive=%.4f)" % [sprint_gain, passive_gain])
	# 3. Pushing against a solid wall: no movement bonus.
	place_player(Vector3(200, 10.02, -8.5))
	run_ticks(20, func(_i: int) -> Command:
		var cmd := Command.new()
		cmd.move = Vector2.UP
		cmd.sprint = true
		return cmd
	)
	body.hover_charge = 0.0
	run_ticks(120, func(_i: int) -> Command:
		var cmd := Command.new()
		cmd.move = Vector2.UP
		cmd.sprint = true
		return cmd
	)
	var wall_gain := body.hover_charge
	check(absf(wall_gain - passive_gain) < 0.015,
		"running into a wall does not grant movement recharge (wall=%.4f passive=%.4f)" % [wall_gain, passive_gain])

func test_tech() -> void:
	var body := game.player
	var motion := game.motion
	# Movement tech burst: Dive Slide from a drop onto the flat lane.
	place_player(Vector3(200, 18.0, 20.0))
	body.hover_charge = 0.40
	var tech_seen := false
	var charge_after_tech := 0.0
	for i in 120:
		var cmd := Command.new()
		cmd.move = Vector2.UP
		# Wait for the first airborne tick. The teleport keeps the old floor contact.
		cmd.slide_pressed = i == 2
		cmd.slide_held = i >= 2
		var before := body.hover_charge
		game.step_local(cmd, DT)
		if body.slide_gain > 0.0:
			tech_seen = true
			charge_after_tech = body.hover_charge - before
			break
	check(tech_seen, "dive slide tech triggered")
	check(charge_after_tech >= motion.hover_tech_bonus * 0.95,
		"tech execution granted hover burst (gain=%.4f expected>=%.4f)" % [charge_after_tech, motion.hover_tech_bonus])

func tap(action: String) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = game.controls.bindings[action]
	for down: bool in [true, false]:
		key.pressed = down
		game.controls.sample(key)

func fly(count: int) -> void:
	for i in count:
		game.step_local(game.controls.snapshot(), DT)

# A toggled hover lasts for one flight.
func test_toggle() -> void:
	var body := game.player
	game.controls.toggle_hover = true
	place_player(Vector3(200, 10.02, 20.0))
	fly(5)
	tap("Hover")
	fly(2)
	tap("Jump")
	fly(55)
	check(not body.hovering, "a press on the ground does not carry into the jump")
	fly(120)
	tap("Jump")
	fly(5)
	tap("Hover")
	fly(50)
	check(body.hovering, "an early press hovers from the top of the jump")
	tap("Slide")
	fly(1)
	check(body.diving and not game.controls._hover_on, "a dive ends the toggle")
	fly(120)
	tap("Jump")
	fly(5)
	tap("Hover")
	fly(50)
	tap("Hover")
	fly(1)
	check(not body.hovering, "a second press drops")
	game.controls.clear()
	game.controls.toggle_hover = false

# Jump, pressed in midair and held, hovers. A jump held from the ground does not.
func test_jump_hover() -> void:
	var body := game.player
	var jump := func(at: int) -> Callable:
		return func(i: int) -> Command:
			var cmd := Command.new()
			cmd.jump_hover = true
			cmd.jump = i == 0 or i == at
			cmd.jump_held = i < 4 or i >= at
			return cmd
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	run_ticks(70, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.jump_hover = true
		cmd.jump = i == 0
		cmd.jump_held = true
		return cmd
	)
	check(not body.is_on_floor() and not body.hovering, "a jump held from the ground does not hover")
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	var twice: Callable = jump.call(20)
	run_ticks(21, twice)
	check(body.jump_number == body.Jump.AIR and body.dash_ready, "double jump keeps the air dash")
	run_ticks(49, func(i: int) -> Command: return twice.call(i + 21))
	check(body.hovering, "holding the second jump hovers after the rise")
	run_ticks(2, func(_i: int) -> Command: return Command.new())
	check(not body.hovering, "until it is released")
	# Fall, press just above the deck, and it is an early jump.
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(5, func(_i: int) -> Command: return Command.new())
	body.position.y += 6.0
	var state := {"pressed": false, "hovered": false, "jumped": false}
	for i in 240:
		var cmd := Command.new()
		cmd.jump_hover = true
		if not state.pressed and i > 2 and body.velocity.y < -8.0 and body.position.y - 10.0 < -body.velocity.y * 0.06:
			cmd.jump = true
			state.pressed = true
		cmd.jump_held = state.pressed
		game.step_local(cmd, DT)
		state.hovered = state.hovered or body.hovering
		state.jumped = state.jumped or body.jump_number == body.Jump.GROUND
		if state.jumped:
			break
	check(state.pressed and state.jumped and not state.hovered, "a press just before landing jumps %s" % state)

func test_interrupts() -> void:
	var body := game.player
	# Dive interrupts hover.
	place_player(Vector3(260, 50.02, 0.0))
	run_ticks(55, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.jump = i == 0
		cmd.hover = i >= 2
		cmd.hover_pressed = i == 2
		return cmd
	)
	check(body.hovering, "hovering before dive interrupt")
	var cmd_dive := Command.new()
	cmd_dive.hover = true
	cmd_dive.slide_pressed = true
	cmd_dive.slide_held = true
	game.step_local(cmd_dive, DT)
	check(body.diving and not body.hovering, "dive cancels hover")
	# Landing interrupts hover even when hover input remains held.
	place_player(Vector3(200, 10.02, 20.0))
	run_ticks(55, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.jump = i == 0
		cmd.hover = i >= 2
		return cmd
	)
	check(body.hovering, "hovering before landing test")
	# Release hover to drop, then re-hold right before touchdown and confirm ground cancels it.
	run_ticks(160, func(i: int) -> Command:
		var cmd := Command.new()
		cmd.hover = i >= 120
		return cmd
	)
	check(body.is_on_floor() and not body.hovering, "landing cancels hover")
