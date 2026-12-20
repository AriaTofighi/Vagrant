extends CharacterBody3D

const Motion = preload("res://tuning/motion.gd")
const Command = preload("res://player/command.gd")
const Setup = preload("res://tuning/setup.gd")
const Grapple = preload("res://player/grapple.gd")
const Kit = preload("res://art/kit.gd")
const START := Vector3(0, 4.02, 8)
const HEIGHT := 1.85
const CABLE_MOUNT := Vector3(0, 0.91, 0)
const ROLL_DURATION := 0.60
const ROLL_RECOVERY := 0.18
const MANTLE_REACH := 1.65
const MIN_MANTLE_SPEED := 10.0
enum Jump { NONE, GROUND, AIR, WALL }
var entity_id := 0
var health := 100
var protection := 0.0
var hook := Grapple.new()
var sprinting := false
var dash_started := false
var dash_ready := true
var dash_time := 0.0
var dash_direction := Vector3.ZERO
var mantling := false
var mantle_target: Vector3:
	get:
		return _mantle_target
var roll_started := false
var roll_time := 0.0
var roll_direction := Vector3.ZERO
var _dash_excess := 0.0
var jump_number := Jump.NONE
var landing_speed := 0.0
var _grace := 0.0
var _wall_grace := 0.0
var _wall_normal := Vector3.ZERO
var _last_wall := Plane()
var _jump_buffer := 0.0
var _hop_ready := false
var _mantle_ready := false
var _mantle_target := Vector3.ZERO
var _mantle_velocity := Vector3.ZERO
var _mantle_hold := false
var _dive_hold := 0.0
var _shape := CollisionShape3D.new()
var _capsule := CapsuleShape3D.new()

func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.32
	floor_constant_speed = true
	_capsule.radius = 0.4
	_capsule.height = HEIGHT
	_shape.position.y = HEIGHT * 0.5
	_shape.shape = _capsule
	add_child(_shape)
	reset()

func take_damage(amount: int) -> bool:
	if protection > 0 or health <= 0:
		return false
	health = maxi(0, health - amount)
	protection = 0.45
	return true

# A fall resets movement only. A new run also restores health.
func reset() -> void:
	position = START
	velocity = Vector3.ZERO
	_grace = 0.0
	_wall_grace = 0.0
	_wall_normal = Vector3.ZERO
	_last_wall = Plane()
	_jump_buffer = 0.0
	_hop_ready = false
	mantling = false
	_mantle_ready = false
	_mantle_hold = false
	_dive_hold = 0.0
	dash_ready = true
	dash_started = false
	sprinting = false
	dash_time = 0.0
	roll_started = false
	roll_time = 0.0
	roll_direction = Vector3.ZERO
	jump_number = Jump.NONE
	landing_speed = 0.0
	hook.reset()
	reset_physics_interpolation()

func chest() -> Vector3:
	return global_position + Vector3.UP * 1.32

func usable_wall(normal: Vector3) -> bool:
	if normal.is_zero_approx() or absf(normal.y) > 0.2:
		return false
	# A second kick requires another wall or a landing. Ignore seams in one face.
	return _last_wall.normal.dot(normal) < 0.95 or absf(_last_wall.distance_to(global_position)) > 1.0

func try_wall_jump(motion: Motion) -> bool:
	if hook.active or motion.wall_push <= 0.0:
		return false
	var normal := _wall_normal if _wall_grace > 0.0 else Vector3.ZERO
	if normal.is_zero_approx():
		# Check a little beyond the capsule only when a jump is pending.
		var space := get_world_3d().direct_space_state
		var origin := global_position + Vector3.UP * 0.65
		var nearest := _capsule.radius + 0.28
		for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
			var hit := Kit.ray(space, origin, origin + direction * nearest, collision_mask)
			if not hit.is_empty() and usable_wall(hit.normal):
				normal = hit.normal
				nearest = origin.distance_to(hit.position)
	if normal.is_zero_approx():
		return false
	normal = normal.slide(Vector3.UP).normalized()
	_last_wall = Plane(normal, global_position)
	_wall_grace = 0.0
	# Only replace inward speed. Keep travel along the wall and faster exits.
	velocity += normal * maxf(0.0, motion.wall_push - velocity.dot(normal))
	velocity.y = maxf(velocity.y, motion.jump)
	return true

func try_mantle(approach: Vector3) -> void:
	# Use the face we actually hit, even for a sideways or backward dash.
	var normal := get_wall_normal()
	if normal.y < -0.2:
		return
	var inward := -normal.slide(Vector3.UP).normalized()
	var direction := approach.normalized()
	var alignment := inward.dot(direction)
	if alignment < 0.35:
		return
	# Cross the same distance into the deck even on a diagonal approach.
	var across := direction * ((_capsule.radius + 0.32) / alignment)
	var end := global_position + across
	var space := get_world_3d().direct_space_state
	var top := Kit.ray(space, end + Vector3.UP * MANTLE_REACH, end, collision_mask)
	if top.is_empty() or top.normal.y < cos(floor_max_angle):
		return
	# Sweep the standing capsule along both legs before committing to the climb.
	var surface: Vector3 = top.position
	var lift := Vector3.UP * (surface.y - global_position.y + 0.05)
	if test_move(global_transform, lift) or test_move(global_transform.translated(lift), across):
		return
	_mantle_target = end + lift
	_mantle_velocity = approach
	mantling = true
	_mantle_ready = false
	_mantle_hold = true
	_hop_ready = false
	_grace = 0.0
	_jump_buffer = 0.0
	dash_time = 0.0

func advance_mantle(dt: float) -> void:
	var remaining := _mantle_target - global_position
	var across := remaining.slide(Vector3.UP)
	# Start moving over the lip as the rounded base of the capsule clears it.
	var speed := maxf(MIN_MANTLE_SPEED, _mantle_velocity.length())
	var forward := speed * (1.0 - smoothstep(0.0, 0.22, remaining.y))
	velocity = (across / dt).limit_length(forward)
	velocity.y = clampf(remaining.y / dt, 0.0, minf(speed, 18.0))
	var expected := global_position + velocity * dt
	move_and_slide()
	if global_position.distance_to(expected) > 0.01:
		# A new obstruction must not hold the player against the wall.
		mantling = false
		velocity = Vector3.ZERO
	elif global_position.distance_to(_mantle_target) < 0.01:
		mantling = false
		apply_floor_snap()
		velocity = _mantle_velocity if is_on_floor() else Vector3.ZERO

func step(cmd: Command, motion: Motion, tune: Setup, dt: float) -> void:
	var grounded := is_on_floor()
	dash_started = false
	roll_started = false
	roll_time = maxf(0.0, roll_time - dt)
	jump_number = Jump.NONE
	landing_speed = 0.0
	_grace = motion.grace if grounded else maxf(0, _grace - dt)
	_wall_grace = maxf(0.0, _wall_grace - dt)
	_jump_buffer = motion.buffer if cmd.jump else maxf(0, _jump_buffer - dt)
	var mount := global_position + CABLE_MOUNT
	if grounded:
		mantling = false
		_mantle_ready = false
	var was_attached := hook.active
	hook.update(self, mount, cmd, tune, dt, not mantling)
	# Keep the approach eligible if the player lets go just before contact.
	if hook.active:
		_mantle_ready = true
	if not cmd.jump_held or cmd.jump or (not grounded and not mantling):
		_mantle_hold = false
	if mantling:
		advance_mantle(dt)
		if is_on_floor():
			land()
		return
	var takeoff := false
	# Do not turn the hold that pulled us up into a hop off the ledge.
	var can_hop := grounded and not hook.active
	var auto_hop := can_hop and cmd.jump_held and not _mantle_hold
	if auto_hop or _jump_buffer > 0:
		if auto_hop or _grace > 0:
			jump_number = Jump.GROUND
			velocity.y = maxf(velocity.y, motion.jump)
			takeoff = true
		elif try_wall_jump(motion):
			jump_number = Jump.WALL
			takeoff = true
		elif motion.air_jump > 0.0 and dash_ready and cmd.jump:
			# Preserve the original vertical jump on the scripted benchmark route.
			dash_ready = false
			jump_number = Jump.AIR
			velocity.y = maxf(velocity.y, motion.air_jump)
			takeoff = true
	# A held sprint through takeoff must not spend the air charge.
	if cmd.dash_pressed and not hook.active and not grounded and not takeoff and dash_ready:
		dash_ready = false
		dash_started = true
	if takeoff or dash_started:
		_mantle_ready = true
		_grace = 0.0
		_jump_buffer = 0.0
	var swinging := tune.freestyle and hook.active
	var braking := swinging and cmd.move.y > 0.0
	# Back must not push away from the anchor before the cable takes the load.
	var wish := Vector3(cmd.move.x, 0, 0.0 if braking else cmd.move.y).rotated(Vector3.UP, cmd.yaw)
	# The roll spends no air charge. Jump has priority.
	if not grounded or takeoff:
		roll_time = 0.0
	elif cmd.roll_pressed and roll_time <= 0.0:
		roll_started = true
		roll_direction = wish.normalized() if not wish.is_zero_approx() else Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw)
		roll_time = ROLL_DURATION
	sprinting = cmd.sprint and not wish.is_zero_approx()
	var speed := motion.sprint_speed if sprinting else motion.run_speed
	var dash_exit := maxf(motion.sprint_speed, motion.dash_carry_speed)
	var flat := Vector3(velocity.x, 0, velocity.z)
	# Keep the first landing fast after a grapple or dash. Only repeated hops shed speed.
	if grounded or takeoff or hook.active or dash_started:
		var hop := can_hop and jump_number == Jump.GROUND
		if hop and _hop_ready:
			var limit := 0.0 if wish.is_zero_approx() else speed + motion.hop_bonus_limit
			var excess_speed := flat.length() - limit
			if excess_speed > 0.0:
				# Shed a third per hop, then clear the last few m/s without drifting.
				var loss := minf(excess_speed, maxf(1.0, excess_speed / 3.0))
				flat = flat.move_toward(Vector3.ZERO, loss)
			elif flat.dot(wish) > 0.0:
				flat += flat.normalized() * minf(motion.hop_gain, -excess_speed)
		_hop_ready = hop
	if grounded and not takeoff:
		if roll_started:
			flat = roll_direction * maxf(motion.dash_speed, flat.dot(roll_direction))
		elif roll_time > ROLL_RECOVERY:
			# Match the air dash burst, then brake harder as the player stands up.
			var elapsed := ROLL_DURATION - roll_time
			var dash_brake := maxf(0.0, motion.dash_speed - dash_exit) / motion.dash_duration
			var blend := smoothstep(motion.dash_duration, ROLL_DURATION - ROLL_RECOVERY, elapsed)
			var deceleration := lerpf(dash_brake, motion.brake, blend)
			# A collision can leave us below running speed. Never restore that lost speed.
			flat = flat.limit_length(maxf(speed, flat.length() - deceleration * dt))
		elif wish.is_zero_approx():
			flat = flat.move_toward(Vector3.ZERO, motion.brake * dt)
		else:
			var target := maxf(speed, flat.dot(wish) - motion.landing_drag * dt)
			flat = flat.move_toward(wish * target, motion.acceleration * dt)
	elif jump_number != Jump.WALL and (not swinging or not hook.taut):
		if braking:
			flat = flat.move_toward(Vector3.ZERO, cmd.move.y * motion.steering * dt)
		flat = steer(flat, wish, motion.steering, speed, dt)
	if dash_started:
		# A small lift arrests a fall. Never stack it on top of an ascending jump.
		velocity.y = maxf(velocity.y, motion.dash_lift)
		dash_direction = wish.normalized()
		if dash_direction.is_zero_approx():
			dash_direction = Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw)
			if tune.freestyle and was_attached and flat.length() > 0.1:
				dash_direction = flat.normalized()
		dash_time = motion.dash_duration
		# Carry actual speed through landing. Never restore speed lost to a collision.
		var incoming := flat.dot(dash_direction)
		var entry := maxf(motion.dash_speed, incoming)
		_dash_excess = maxf(0.0, entry - maxf(dash_exit, incoming))
		flat = dash_direction * entry
	elif dash_time > 0:
		# Bleed off only the speed added by the dash, even after a wall glance.
		var loss := _dash_excess * minf(dt, dash_time) / motion.dash_duration
		flat -= dash_direction * minf(loss, maxf(0.0, flat.dot(dash_direction) - dash_exit))
		dash_time = maxf(0.0, dash_time - dt)
	velocity.x = flat.x
	velocity.z = flat.z
	_dive_hold = _dive_hold + dt if tune.freestyle and cmd.dive and not grounded and not takeoff else 0.0
	if not grounded or takeoff:
		var gravity := motion.fall_gravity if velocity.y < 0.0 else motion.gravity
		velocity.y -= gravity * dt
		if _dive_hold > 0.16:
			velocity.y -= 48.0 * smoothstep(0.16, 0.32, _dive_hold) * dt
	elif velocity.y < 0:
		velocity.y = 0.0
	var excess := velocity.length() - (tune.swing_drag_threshold if tune.freestyle else motion.drag_threshold)
	if excess > 0:
		velocity -= velocity.normalized() * excess * 2.5 * dt
	hook.constrain(self, mount, cmd, tune, dt)
	var downward := -velocity.y
	# Keep the velocity after the rope constraint, before the wall removes it.
	var approach := velocity
	move_and_slide()
	if _mantle_ready and cmd.jump_held and is_on_wall_only():
		try_mantle(approach.slide(Vector3.UP))
		if mantling and hook.active:
			# A valid climb takes over before rope correction. No timed release bonus.
			velocity = approach
			hook.detach(self, tune)
	hook.correct(self, global_position + CABLE_MOUNT)
	if hook.active or mantling:
		_wall_grace = 0.0
	elif not is_on_floor() and is_on_wall() and usable_wall(get_wall_normal()):
		_wall_normal = get_wall_normal()
		_wall_grace = motion.grace
	if not grounded and is_on_floor():
		land()
		landing_speed = maxf(0, downward)

func land() -> void:
	_last_wall = Plane()
	_wall_grace = 0.0
	_mantle_ready = false
	hook.launch_ready = true
	dash_ready = true
	dash_time = 0.0

func steer(flat: Vector3, wish: Vector3, strength: float, speed: float, dt: float) -> Vector3:
	var available := maxf(0.0, speed - flat.dot(wish))
	return flat + wish * minf(strength * dt, available)
