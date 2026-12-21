extends CharacterBody3D

const Walker = preload("res://player/walker.gd")
const Machine = preload("res://art/machine.gd")
const Armor = preload("res://art/target_armor.gd")
const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Effects = preload("res://combat/effects.gd")
const Course = preload("res://course.gd")
enum Kind { PLATE, DRONE, PURSUER, ENEMY }
# Matches Weapon.Zone. Weapon preloads this script, so it cannot be preloaded here.
enum Zone { BODY, ARMOR, CORE }
enum Phase { CHASE, WINDUP, DASH, RECOVER }
const DRONE_WARNING := 0.5

signal defeated
signal incoming(victim: Walker, amount: int)
signal volley(origin: Vector3, direction: Vector3)

var entity_id := 0
var kind: Kind
var phase := Phase.CHASE
var hp := 0
var maximum := 0
var home := Vector3.ZERO
var arena_front := Course.ARENA_FRONT
var plate_yaw := 0.0
var traverse_rate := 0.0
var awake := false
var shell := Node3D.new()
var core := Area3D.new()
var machine: Machine
var plating: MeshInstance3D
var light: MeshInstance3D
var line: MeshInstance3D
var timer := 0.0
var elapsed := 0.0
var facing := Vector3.FORWARD
var _flash_paint := StandardMaterial3D.new()
var _flash := 0.0
var _tagged := false
var _step_distance := 0.0
var _turn_angle := 0.0
var _crossing := false
var _stuck := 0.0
var _last := Vector3.ZERO
var _safe := Vector3.ZERO
var _dash_length := 0.0
var obstacles: Array[AABB] = []
# Extra corner clearance when routing around cover.
var chase_clearance := .45
var _torso: CollisionShape3D

func build(role: Kind, at: Vector3, tune: Setup) -> void:
	_flash_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_paint.albedo_color = Color(1.,.53,.26,.49)
	_flash_paint.emission_enabled = true
	_flash_paint.emission = Color("ff7c35")
	kind = role
	home = at
	collision_mask = 1
	add_child(shell)
	add_child(core)
	core.collision_mask = 0
	if kind == Kind.PURSUER:
		maximum = tune.pursuer_health
		_torso = Kit.hull(self, Vector3(0, 1.42, 0), Vector3(2.15, 2.84, 1.28))
		Kit.hull(self, Vector3(0, 2.05, 0), Vector3(2.68, 0.56, 1.28))
		machine = Machine.new(shell, core, false)
		plating = machine.plating
		core.position = Vector3(0, 1.88, 0.81)
		Kit.hull(core, Vector3.ZERO, Vector3(1.04, 1.04, 0.4))
		light = machine.light
		line = Kit.rod(get_parent(), Kit.CORAL, 2.0)
	elif kind == Kind.DRONE:
		maximum = tune.drone_health
		Kit.hull(self, Vector3.ZERO, Vector3(1.96, 1.07, 1.08))
		machine = Machine.new(shell, core, true)
		plating = machine.plating
		light = machine.light
	else:
		maximum = 100
		Kit.hull(self, Vector3(0, 1.62, 0), Vector3(1.64, 1.8, 0.26))
		plating = Armor.new().plate(shell)
		core.position = Vector3(0, 1.62, 0.21)
		Kit.hull(core, Vector3.ZERO, Vector3(0.6, 0.6, 0.12))
		light = Kit.box(core, Vector3.ZERO, Vector3(0.53, 0.53, 0.12), Kit.GOLD, 1.0)
	reset()

func reset() -> void:
	position = home
	_safe = home
	_last = home
	velocity = Vector3.ZERO
	rotation.y = PI if kind == Kind.PURSUER else plate_yaw
	collision_layer = 2
	core.collision_layer = 4 if kind != Kind.DRONE else 0
	hp = maximum
	phase = Phase.CHASE
	timer = 1.2
	awake = false
	elapsed = 0.0
	_crossing = false
	_stuck = 0.0
	_flash = 0.0
	_step_distance = 0.0
	_turn_angle = 0.0
	plating.material_overlay = null
	light.material_overlay = null
	light.scale.y = 1.0
	if machine:
		machine.skeleton.reset_bone_poses()
	if line:
		stance(1.0)
		line.hide()
	show()

# Plates have no movement collision. Fade the mesh as it passes between
# the player and the chase camera, leaving the scoring shapes untouched.
func fade_plate(camera: Camera3D, chest: Vector3) -> void:
	var center := global_position + Vector3.UP * 1.62
	var to_camera := camera.global_position - chest
	var axis := to_camera.normalized()
	var offset := center - chest
	var depth := offset.dot(axis)
	var fade := 0.0
	if depth > -.35 and depth < to_camera.length() + 1.2:
		var across := offset.slide(axis).length()
		fade = smoothstep(-.35, .65, depth) * (1.0 - smoothstep(1.45, 2.25, across))
	plating.transparency = fade
	light.transparency = fade

func damage(amount: int) -> bool:
	if hp <= 0:
		return false
	awake = true
	hp = maxi(0, hp - amount)
	if hp > 0:
		return false
	if kind == Kind.PLATE:
		hp = maximum
		return false
	collision_layer = 0
	core.collision_layer = 0
	hide()
	if line:
		line.hide()
	defeated.emit()
	return true

func present_hit(weak: bool, lethal: bool, fx: Effects) -> void:
	fx.audio.spatial("plate" if kind == Kind.PLATE else "armor", position, -17, &"Impacts")
	_flash = 0.065
	var surface := light if weak else plating
	surface.material_overlay = Kit.material(Kit.WHITE, 2.0) if weak else _flash_paint
	if lethal:
		if kind == Kind.PURSUER:
			fx.audio.warning.stop()
		fx.audio.spatial("breakup", position, -11)
		fx.burst(position + Vector3.UP * (1.6 if line else 0.0), Vector3.ZERO, Kit.GOLD, 35)

# The local front is -Z. Side hits stay unarmored during a turn.
func hit_zone(hit: Dictionary, _from: Vector3) -> int:
	if hit.get("collider") is Area3D:
		return Zone.CORE
	if kind == Kind.PURSUER and hit.get("normal", Vector3.ZERO).dot(-global_basis.z) > .707107:
		return Zone.ARMOR
	return Zone.BODY

func closest(players: Array[Walker]) -> Walker:
	var best: Walker
	var distance := INF
	for candidate in players:
		if candidate.health <= 0:
			continue
		var d := position.distance_squared_to(candidate.chest())
		if d < distance:
			best = candidate
			distance = d
	return best

func tick(dt: float, players: Array[Walker], tune: Setup, fx: Effects, peaceful: bool) -> void:
	if hp == 0:
		return
	elapsed += dt
	if _flash > 0:
		_flash -= dt
		if _flash <= 0:
			plating.material_overlay = null
			light.material_overlay = null
	if kind == Kind.PLATE:
		if traverse_rate > 0.0:
			position.z = home.z + 2.1 * sin(elapsed * traverse_rate)
		return
	var victim := closest(players)
	if not victim:
		if kind == Kind.DRONE:
			cancel_warning()
		return
	var player := victim.chest()
	if kind == Kind.DRONE:
		machine.bank(elapsed)
		position = home + Vector3(8.0 * sin(elapsed * 0.95), sin(elapsed * 2.1), 0)
		if peaceful or position.distance_to(player) >= 37.0:
			cancel_warning()
			return
		timer -= dt
		if timer <= 0:
			volley.emit(position, position.direction_to(player))
			fx.audio.spatial("volley", position, -11)
			timer = 3.6
		light.scale.y = 2.5 if timer <= DRONE_WARNING else 1.0
		return
	if peaceful:
		return
	if position.distance_to(player) < 42:
		awake = true
	if not awake:
		return
	pursue(dt, victim, tune, fx)
	machine.stride(elapsed, Vector2(velocity.x, velocity.z).length(), phase == Phase.WINDUP)

func cancel_warning() -> void:
	# A returning player must see the full warning before the next volley.
	light.scale.y = 1.0
	timer = maxf(timer, DRONE_WARNING)

func stand_down() -> void:
	# Cancel even a committed charge. Keep damage and position for re-entry.
	phase = Phase.CHASE
	velocity = Vector3.ZERO
	timer = 1.2
	_crossing = false
	_stuck = 0.0
	line.hide()
	stance(1.0)
	machine.skeleton.reset_bone_poses()

func stance(height: float) -> void:
	shell.scale.y = height
	core.position.y = 1.88 * height
	_torso.position.y = 1.42 * height
	(_torso.shape as BoxShape3D).size.y = 2.84 * height

# Route around the first obstruction. The expanded corners let the machine
# turn without catching its outside shoulder on the wall.
func chase_point(start: Vector3, goal: Vector3) -> Vector3:
	var nearest := INF
	var block := AABB()
	for obstacle in obstacles:
		# A player can hug cover more closely than the machine. Approach
		# the player's side instead of walking straight into the opposite face.
		if obstacle.has_point(goal):
			var entry: Variant = obstacle.intersects_segment(start, goal)
			if entry != null and goal.distance_to(entry) < 1.5:
				continue
			var delta := goal - obstacle.get_center()
			var clearance := obstacle.size * .5 - delta.abs()
			var axis := Vector3.AXIS_X if clearance.x < clearance.z else Vector3.AXIS_Z
			goal[axis] += (clearance[axis] + .1) * (1.0 if delta[axis] >= 0 else -1.0)
		var hit: Variant = obstacle.intersects_segment(start, goal)
		if hit == null or obstacle.has_point(start):
			continue
		var distance := start.distance_squared_to(hit)
		if distance < nearest:
			nearest = distance
			block = obstacle
	if nearest == INF:
		return goal
	var center := block.get_center()
	var half := block.size * .5 + Vector3(chase_clearance, 0, chase_clearance)
	var best := INF
	var waypoint := goal
	for x: float in [-half.x, half.x]:
		for z: float in [-half.z, half.z]:
			var corner := center + Vector3(x, 0, z)
			if block.intersects_segment(start, corner) != null:
				continue
			var length := start.distance_to(corner)
			if block.intersects_segment(corner, goal) == null:
				length += corner.distance_to(goal)
			else:
				# A full crossing needs a second corner on the same side.
				var via_x := center + Vector3(-x, 0, z)
				var via_z := center + Vector3(x, 0, -z)
				var remaining := INF
				if block.intersects_segment(via_x, goal) == null:
					remaining = 2.0 * half.x + via_x.distance_to(goal)
				if block.intersects_segment(via_z, goal) == null:
					remaining = minf(remaining, 2.0 * half.z + via_z.distance_to(goal))
				# Prefer a visible exit corner as soon as the near corner clears.
				length += remaining + .25
			if length < best:
				best = length
				waypoint = corner
	return waypoint

func dash_length(limit: float) -> float:
	# End the charge on the current deck so the exposed back stays reachable.
	var arena := position.z <= arena_front
	var right := (Course.ARENA_WIDTH if arena else Course.RUNWAY_WIDTH) * 0.5 - 1.5
	var left := -right
	var back := arena_front - Course.ARENA_DEPTH + 1.5 if arena else -42.5
	var front := arena_front - 1.5 if arena else 14.5
	if position.z >= Course.RANGE_BACK + 1.5 and (position.x > right or facing.z >= 0):
		right = Course.RANGE_END - 1.5
		back = Course.RANGE_BACK + 1.5
	if absf(facing.x) > 0.001:
		limit = minf(limit, ((right if facing.x > 0 else left) - position.x) / facing.x)
	if absf(facing.z) > 0.001:
		limit = minf(limit, ((front if facing.z > 0 else back) - position.z) / facing.z)
	var start := position.slide(Vector3.UP)
	for obstacle in obstacles:
		var hit: Variant = obstacle.intersects_segment(start, start + facing * limit)
		if hit != null:
			limit = minf(limit, start.distance_to(hit))
	return maxf(0.0, limit)

func pursue(dt: float, victim: Walker, tune: Setup, fx: Effects) -> void:
	var player := victim.chest()
	timer -= dt
	var offset := player - position
	offset.y = 0
	# Only the benchmark has a short gap the Pursuer can jump. On the
	# swing route it waits inside the arena when the player doubles back.
	var short_gap := arena_front == Course.ARENA_FRONT
	var across := short_gap and ((position.z <= -52 and player.z >= -44) or (position.z >= -44 and player.z <= -52))
	# Round the inside corner between the ramp and the firing deck.
	var to_range := player.x > Course.RUNWAY_WIDTH * .5 and player.z >= Course.RANGE_BACK
	var detour := (to_range and not across and position.z < -8 and position.x < 7) or (
		position.x > 6 and position.z >= Course.RANGE_BACK and player.z < Course.RANGE_BACK)
	var speed := 0.0
	match phase:
		Phase.CHASE:
			if is_on_floor():
				_crossing = false
			if not _crossing:
				var start := position.slide(Vector3.UP)
				var goal := start + offset
				if not short_gap:
					goal.z = minf(goal.z, arena_front - 1.5)
				elif detour:
					goal = Vector3(5.5, 0, -6.5)
				elif across:
					var sign_z := signf(offset.z)
					var edge := -52.0 if sign_z > 0 else -44.0
					goal = Vector3(clampf(position.x, -2.5, 2.5), 0, edge - sign_z * 0.85)
					if start.distance_to(goal) < 0.55 and is_on_floor():
						_crossing = true
						velocity.y = 13.5
				var waypoint := chase_point(start, goal)
				detour = detour or waypoint != goal
				var direction := Vector3(0, 0, signf(offset.z)) if _crossing else start.direction_to(waypoint)
				if not direction.is_zero_approx():
					facing = direction
			speed = 12.0 if _crossing else 7.8
			_dash_length = 0.0
			if not across and not detour and not _crossing and offset.length() < 16.0 and timer <= 0 and is_on_floor():
				# Leave the core within shotgun range after a successful sidestep.
				_dash_length = dash_length(minf(tune.dash_range, offset.length() + 7.0))
				# The contact radius reaches players standing against a wall.
				if _dash_length < maxf(.5, offset.length() - 1.5):
					_dash_length = 0.0
			if _dash_length > 0.0:
				phase = Phase.WINDUP
				timer = tune.warning
				stance(0.77)
				speed = 0.0
				_tagged = false
				fx.audio.spatial("lock", position, -7)
		Phase.WINDUP:
			var a := position + Vector3.UP * 0.14
			Kit.span(line, a, a + facing * _dash_length, 0.15 + sin(timer * 32) * 0.045)
			if timer <= 0:
				phase = Phase.DASH
				stance(1.0)
				timer = _dash_length / tune.dash_speed
				line.hide()
				fx.audio.spatial("dash", position, -10)
		Phase.DASH:
			fx.audio.follow_dash(position)
			speed = tune.dash_speed
			if not _tagged and offset.length() < 1.85 and absf(player.y - position.y - 1.1) < 1.65:
				_tagged = true
				incoming.emit(victim, 25)
			if timer <= 0 or is_on_wall():
				speed = 0
				phase = Phase.RECOVER
				timer = tune.recovery
		Phase.RECOVER:
			if timer <= 0:
				phase = Phase.CHASE
				timer = 1.5
	var heading := atan2(-facing.x, -facing.z)
	if phase == Phase.CHASE and is_on_floor():
		_turn_angle += absf(angle_difference(rotation.y, heading))
		if _turn_angle > .85:
			_turn_angle = 0
			fx.audio.spatial("servo", position, -20)
		_step_distance += speed * dt
		if _step_distance > 2.7:
			_step_distance -= 2.7
			fx.audio.spatial("stomp", position, -14)
	rotation.y = heading
	velocity.x = facing.x * speed
	velocity.z = facing.z * speed
	velocity.y -= 28.0 * dt
	move_and_slide()
	if is_on_floor() and absf(position.z - (arena_front + 4)) > 6 and absf(position.x) < 11:
		_safe = position
	if phase != Phase.CHASE or position.distance_to(_last) > 0.8:
		_last = position
		_stuck = 0.0
	else:
		_stuck += dt
	if position.y < -9 or _stuck > 2.0:
		position = home if _stuck > 2.0 else _safe
		velocity = Vector3.ZERO
		phase = Phase.CHASE
		timer = 1.0
		line.hide()
		stance(1.0)
		_crossing = false
		_stuck = 0.0
