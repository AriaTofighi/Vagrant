extends SceneTree

# Headless check of the double jump flip: one smooth turn towards the direction
# of travel, both hands on the gun, shots still on target, and boots down in time
# for a landing or dash.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const StandIn = preload("res://player/stand_in.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Weapon = preload("res://combat/weapon.gd")
const DT := 1.0 / 120.0
const SKY := Vector3(200, 300, 20)
# The most any part of the body may turn in one step, in degrees.
const SMOOTH := 25.0
var game: Practice
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 2, 80)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = SKY + Vector3.DOWN * 41.0
	game.add_child(floor_body)
	await physics_frame
	directions()
	shots()
	interruptions()
	others()
	steering()
	headings()
	pushes()
	lines()
	friends()
	print("FAIL" if failed else "PASS")
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(int(failed))

func place(kind := Weapon.Kind.CARBINE) -> void:
	var p := game.player
	p.reset()
	p.position = SKY
	game.cam.reset(SKY)
	game.weapon.reset(kind)
	game.weapon.unlimited = true
	game.model.equip(kind)
	game.pose_local(0.0, false)

func command(move: Vector2, jump := false, fire := false) -> Command:
	var cmd := Command.new()
	cmd.move = move
	cmd.jump = jump
	cmd.fire = fire
	return cmd

# Build up speed in midair, then jump. Returns with the flip on its first step.
func leap(move: Vector2, fire := false) -> void:
	for i in 40:
		game.step_local(command(move, false, fire), DT)
		game.player.velocity.y = 0.0
	game.step_local(command(move, true, fire), DT)

func parts() -> Array[Node3D]:
	var m := game.model
	return [m.belt, m.torso, m.helmet, m.thighs[0], m.thighs[1], m.shins[0], m.shins[1], m.boots[0], m.boots[1]]

func bases() -> Array[Quaternion]:
	var all: Array[Quaternion] = []
	for part in parts():
		all.append(part.basis.orthonormalized().get_rotation_quaternion())
	return all

func sharpest(before: Array[Quaternion], after: Array[Quaternion]) -> float:
	var most := 0.0
	for i in before.size():
		most = maxf(most, rad_to_deg(before[i].angle_to(after[i])))
	return most

func upright() -> float:
	return game.model.belt.global_basis.y.normalized().y

func aim_error() -> float:
	return rad_to_deg(game.model.gun.global_basis.z.angle_to(game.cam.aim.z))

func grip_gap(i: int) -> float:
	var m := game.model
	return m.gloves[i].position.distance_to(m.gun.transform * m.grip(i))

func directions() -> void:
	var ways := {"forward": Vector2.UP, "back": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT, "diagonal": Vector2(.707, -.707)}
	for kind: int in Weapon.Kind.values():
		for way: String in ways:
			place(kind as Weapon.Kind)
			var move: Vector2 = ways[way]
			leap(move)
			var turned := 0.0
			var jolt := 0.0
			var gap := 0.0
			var lead := -1.0
			var lowest := 1.0
			var last := bases()
			var ticks := 0
			while game.model._flip.active and ticks < 200:
				ticks += 1
				turned = maxf(turned, game.model._flip.turn)
				game.step_local(command(move), DT)
				var now := bases()
				jolt = maxf(jolt, sharpest(last, now))
				last = now
				lowest = minf(lowest, upright())
				for i in 2:
					gap = maxf(gap, grip_gap(i))
				# A quarter of the way round, the head points where the jump is going.
				if lead < 0.0 and game.model._flip.turn > PI * 0.4:
					var over := game.model.helmet.position - game.model.belt.position
					lead = Vector2(over.x, over.z).normalized().dot(move)
			var name := "%s %s" % [Weapon.NAMES[kind], way]
			check(turned > TAU * 0.98 and lowest < -0.95, name + ": goes right over")
			check(lead > 0.85, "%s: head first along the jump (%.2f)" % [name, lead])
			check(jolt < SMOOTH, "%s: no part snaps (%.1f degrees a step)" % [name, jolt])
			check(gap < 0.03, "%s: both hands stay on the gun (%.3f m)" % [name, gap])
			check(upright() > 0.99 and ticks > 50 and ticks < 80, "%s: upright again after %d steps" % [name, ticks])

func shots() -> void:
	for move: Vector2 in [Vector2.UP, Vector2.LEFT, Vector2.DOWN]:
		place()
		leap(move, true)
		var worst := 0.0
		var lowest := 1.0
		var jolt := 0.0
		var last := bases()
		while game.model._flip.active:
			game.step_local(command(move, false, true), DT)
			worst = maxf(worst, aim_error())
			lowest = minf(lowest, upright())
			var now := bases()
			jolt = maxf(jolt, sharpest(last, now))
			last = now
		# The recoil lifts the barrel by about six degrees.
		check(worst < 8.0 and lowest < -0.95, "a flip while firing keeps the barrel on target (%.1f degrees)" % worst)
		check(jolt < SMOOTH, "and stays smooth (%.1f degrees)" % jolt)
	for wait: int in [6, 14, 22, 30, 38]:
		place()
		leap(Vector2.UP)
		for i in wait:
			game.step_local(command(Vector2.UP), DT)
		var worst := 0.0
		while game.model._flip.active:
			game.step_local(command(Vector2.UP, false, true), DT)
			worst = maxf(worst, aim_error())
		check(worst < 8.0, "a shot %d steps in is on target at once (%.1f degrees)" % [wait, worst])

func interruptions() -> void:
	# A ledge comes up under the player at different points in the turn.
	for wait: int in [5, 12, 20, 28, 36]:
		place()
		var p := game.player
		leap(Vector2.UP)
		for i in wait:
			game.step_local(command(Vector2.UP), DT)
		p.position.y = SKY.y - 40.0 + 0.6
		p.velocity.y = -6.0
		var lowest := 1.0
		var settled := -1
		var jolt := 0.0
		var last := bases()
		var landed := 0
		for i in 60:
			game.step_local(command(Vector2.ZERO), DT)
			var now := bases()
			jolt = maxf(jolt, sharpest(last, now))
			last = now
			if not p.is_on_floor():
				continue
			landed += 1
			for foot in game.model.boots:
				lowest = minf(lowest, (foot.global_transform * game.model.HEEL).y - p.position.y)
			if settled < 0 and not game.model._flip.active:
				settled = landed
		check(settled >= 0 and settled <= 16, "a landing %d steps in stands up at once (%d)" % [wait, settled])
		check(lowest > -0.03, "with the boots above the floor (%.3f m)" % lowest)
		check(jolt < 35.0, "without a jump cut (%.1f degrees)" % jolt)
	for wait: int in [10, 20, 30]:
		place()
		leap(Vector2.UP)
		for i in wait:
			game.step_local(command(Vector2.UP), DT)
		var dash := command(Vector2.UP)
		dash.dash_pressed = true
		game.step_local(dash, DT)
		check(game.player.dash_started, "a dash starts out of a flip")
		for i in 16:
			game.step_local(command(Vector2.UP), DT)
		check(not game.model._flip.active and game.model._dash.weight > 0.9, "and the dash pose takes over")

func others() -> void:
	# Another jump halfway round adds a second turn without stopping the first.
	place()
	game.player.unlimited_jumps = true
	leap(Vector2.UP)
	for i in 22:
		game.step_local(command(Vector2.UP), DT)
	var jolt := 0.0
	var last := bases()
	var tops := 0
	var over := true
	for i in 90:
		game.step_local(command(Vector2.UP, i == 0), DT)
		var now := bases()
		jolt = maxf(jolt, sharpest(last, now))
		last = now
		if over and upright() > 0.95:
			tops += 1
		over = upright() < 0.0 or (over and upright() <= 0.95)
	game.player.unlimited_jumps = false
	check(tops == 2 and jolt < SMOOTH, "a third jump spins again (%d turns, %.1f degrees)" % [tops, jolt])
	place()
	game.player.position.y = SKY.y - 39.9
	for i in 30:
		game.step_local(command(Vector2.ZERO), DT)
	game.step_local(command(Vector2.ZERO, true), DT)
	game.step_local(command(Vector2.ZERO), DT)
	check(game.player.velocity.y > 0.0 and not game.model._flip.active, "a jump from the ground does not flip")

# The keys held at the jump choose the flip, not the motion it starts from.
func steering() -> void:
	var ways := {"back out of a forward run": [Vector2.UP, Vector2.DOWN], "forward out of a retreat": [Vector2.DOWN, Vector2.UP],
		"left out of a move right": [Vector2.RIGHT, Vector2.LEFT], "on with no keys held": [Vector2.UP, Vector2.ZERO]}
	for way: String in ways:
		place()
		var before: Vector2 = ways[way][0]
		var held: Vector2 = ways[way][1]
		for i in 40:
			game.step_local(command(before), DT)
			game.player.velocity.y = 0.0
		game.step_local(command(held, true), DT)
		while game.model._flip.active and game.model._flip.turn < PI * 0.4:
			game.step_local(command(held), DT)
		var over := game.model.helmet.position - game.model.belt.position
		var goal := held if held != Vector2.ZERO else before
		var lead := Vector2(over.x, over.z).normalized().dot(goal)
		check(lead > 0.8, "a flip goes %s (%.2f)" % [way, lead])

func chest_way() -> Vector2:
	var forward := -game.model.torso.global_basis.z
	return Vector2(forward.x, forward.z).normalized()

# The chest faces the way the body is moving, in the air as on the ground.
func headings() -> void:
	for move: Vector2 in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		place()
		var p := game.player
		p.position.y = SKY.y - 39.95
		for i in 90:
			game.step_local(command(move), DT)
		var running := chest_way().dot(move)
		var worst := 1.0
		var jolt := 0.0
		var last := bases()
		for i in 60:
			game.step_local(command(move, i == 0), DT)
			worst = minf(worst, chest_way().dot(move))
			var now := bases()
			jolt = maxf(jolt, sharpest(last, now))
			last = now
		check(running > 0.9 and worst > 0.85 and not p.is_on_floor(), "a jump keeps the heading of a run %s (%.2f, then %.2f)" % [move, running, worst])
		check(jolt < SMOOTH, "without a snap (%.1f degrees)" % jolt)
		# Looking around does not turn the body, and pulling back does not spin it.
		for i in 8:
			game.cam.yaw += 0.05
			game.step_local(command(Vector2.ZERO), DT)
		check(chest_way().dot(move) > 0.8, "and holds it while the view turns (%.2f)" % chest_way().dot(move))
	place()
	for i in 40:
		game.step_local(command(Vector2.UP), DT)
		game.player.velocity.y = 0.0
	for i in 90:
		game.step_local(command(Vector2.DOWN), DT)
	check(game.player.velocity.z > 5.0 and chest_way().dot(Vector2.UP) > 0.9, "pulling back in midair does not spin the body (%.2f)" % chest_way().dot(Vector2.UP))
	place()
	for i in 40:
		game.step_local(command(Vector2.LEFT), DT)
		game.player.velocity.y = 0.0
	for i in 30:
		game.step_local(command(Vector2.LEFT, false, true), DT)
	check(chest_way().dot(Vector2.UP) > 0.8 and aim_error() < 8.0, "firing turns the body to the crosshair (%.2f)" % chest_way().dot(Vector2.UP))

# The jump also carries the player towards the direction held.
func push(from: Vector3, held: Vector2) -> Vector3:
	place()
	game.step_local(command(Vector2.ZERO), DT)
	game.player.velocity = from
	game.step_local(command(held, true), DT)
	return game.player.velocity.slide(Vector3.UP)

func pushes() -> void:
	var run := game.motion.run_speed
	var after := push(Vector3.ZERO, Vector2.LEFT)
	check(after.x < -run * 0.7 and after.length() <= run + 0.5, "a standing jump sets off the way held %s" % after)
	after = push(Vector3.FORWARD * run, Vector2.DOWN)
	check(after.z > run * 0.4, "pulling back turns a run around %s" % after)
	after = push(Vector3.FORWARD * run, Vector2.RIGHT)
	check(after.x > run * 0.7 and after.length() <= run + 0.5, "a side jump goes to the side at the same speed %s" % after)
	after = push(Vector3.FORWARD * run, Vector2.ZERO)
	check(absf(after.length() - run) < 0.1, "with no keys held it keeps the motion %s" % after)
	for held: Vector2 in [Vector2.UP, Vector2(.707, -.707), Vector2.RIGHT, Vector2.DOWN]:
		after = push(Vector3.FORWARD * 28.0, held)
		check(after.length() <= 28.05, "a fast jump gains nothing %s (%.1f m/s)" % [held, after.length()])
	after = push(Vector3.FORWARD * 28.0, Vector2.UP)
	check(after.length() > 27.9, "and going straight on costs nothing (%.1f m/s)" % after.length())
	# A jump out of a dash cannot keep the part of the burst that fades.
	for held: Vector2 in [Vector2.UP, Vector2(.707, -.707), Vector2.RIGHT]:
		place()
		var dash := command(Vector2.UP)
		dash.dash_pressed = true
		game.step_local(dash, DT)
		game.step_local(command(held, true), DT)
		for i in 40:
			game.step_local(command(held), DT)
		var speed := game.player.velocity.slide(Vector3.UP).length()
		check(speed < game.motion.dash_carry_speed + 1.0, "a jump out of a dash keeps no extra speed %s (%.1f m/s)" % [held, speed])

# Only a dash leaves speed lines, along its path, and they soon clear.
func lines() -> void:
	place()
	var drawn := game.model.speed_lines.multimesh
	var most := 0
	for i in 60:
		game.step_local(command(Vector2.UP, i == 0), DT)
		most = maxi(most, drawn.visible_instance_count)
	check(most == 0, "a double jump leaves no speed lines (%d)" % most)
	for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN]:
		place()
		most = 0
		var bent := 0.0
		var wide := 0.0
		var ahead := -INF
		for i in 70:
			var cmd := command(way)
			cmd.dash_pressed = i == 0
			game.step_local(cmd, DT)
			most = maxi(most, drawn.visible_instance_count)
			for line in game.model.speed_lines._lines:
				if line.age < 0.1:
					bent = maxf(bent, line.way.angle_to(Vector3(way.x, 0, way.y)))
					var offset: Vector3 = line.tip - game.player.position
					wide = maxf(wide, absf(offset.dot(line.way.cross(Vector3.UP))))
					ahead = maxf(ahead, offset.dot(line.way))
		check(most >= 6 and bent < 0.4, "a dash %s leaves lines along its path (%d, %.2f)" % [way, most, bent])
		check(wide < 0.35 and ahead < 0.0, "behind the body and no wider than it (%.2f m across, %.2f m ahead)" % [wide, ahead])
		check(drawn.visible_instance_count == 0, "and they clear")

# A friend's model can draw once for several steps of their body.
func friends() -> void:
	var body := StandIn.new()
	game.add_child(body)
	body.set_physics_process(false)
	body.position = SKY
	var model := Wanderer.new()
	model.remote = true
	game.add_child(model)
	model.pose(body, 0.0, Basis.IDENTITY, DT, false)
	check(not model._flip.active, "a friend who has not jumped does not flip")
	body._goal = SKY
	body._speed = Vector3(0, 8, -10)
	body._jumped = body.Jump.AIR
	for i in 3:
		body.advance(DT)
	model.pose(body, 0.0, Basis.IDENTITY, DT * 3.0, false)
	check(model._flip.active, "a friend's double jump flips even when their model skips steps")
	body.posed()
	check(body.jump_number == body.Jump.NONE, "and only once")
	body._dashed = true
	body.dash_time = 0.17
	body.dash_direction = Vector3.FORWARD
	for i in 2:
		body.advance(DT)
	for i in 6:
		model.pose(body, 0.0, Basis.IDENTITY, DT * 2.0, false)
		body.posed()
		body.advance(DT)
		body.advance(DT)
	check(model._dash.weight > 0.5, "a friend's dash shows when their model skips steps (%.2f)" % model._dash.weight)
	check(model.speed_lines.multimesh.visible_instance_count > 0, "and leaves speed lines")
	# What a player holds reaches their friends.
	var sender := game.player
	for way: Vector3 in [Vector3.ZERO, Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3(1, 0, 1).normalized()]:
		sender.wished = way
		body.receive(StandIn.describe(sender, Basis.IDENTITY, 0.0, 0, false, [false, 0, 0.0], 0.0))
		check(body.wished.distance_to(way) < 0.01, "a friend sees the direction held %s" % way)
	model.queue_free()
	body.queue_free()
