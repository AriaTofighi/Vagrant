extends CharacterBody3D

const Motion = preload("res://tuning/motion.gd")
const Command = preload("res://player/command.gd")
const Setup = preload("res://tuning/setup.gd")
const Grapple = preload("res://player/grapple.gd")
const Kit = preload("res://art/kit.gd")
const START := Vector3(0, 4.02, 8)
const HEIGHT := 1.85
const LOW_HEIGHT := 1.10
const ROLL_DURATION := 0.60
const ROLL_RECOVERY := 0.18
const ROLL_COMMIT := 0.10
const WALK_SPEED := 6.0
const MANTLE_REACH := 1.65
const MIN_MANTLE_SPEED := 10.0
const MAX_MANTLE_LIFT := 18.0
const VAULT_GRACE := 0.15
const DASH_PITCH_START := deg_to_rad(6.0)
const DASH_PITCH_FULL := deg_to_rad(45.0)
enum Jump { NONE, GROUND, AIR, WALL }
enum Mode { GROUND, AIR, ROLL, SLIDE, DASH, DIVE, MANTLE, HOVER }
enum Vault { NONE, HOP, SLIDE }

var mode := Mode.AIR
var entity_id := 0
var health := 100
var protection := 0.0
var hook := Grapple.new()
var sprinting := false
var dash_started := false
var dash_ready := true
var dash_time := 0.0
var dash_direction := Vector3.ZERO
var dash_climb := 0.0
var mantling: bool:
	get: return mode == Mode.MANTLE
var mantle_target: Vector3:
	get:
		return _mantle_target
var roll_started := false
var roll_cancelled := false
var rolling: bool:
	get: return mode == Mode.ROLL
var roll_time := 0.0
var _roll_cooldown := 0.0
var _queue_slide := false
var roll_direction := Vector3.ZERO
var slide_started := false
var sliding: bool:
	get: return mode == Mode.SLIDE
var diving: bool:
	get: return mode == Mode.DIVE
var hovering: bool:
	get: return mode == Mode.HOVER
var hover_charge := 1.0
var hover_unlimited := false
var hover_started := false
var hover_ended := false
var hover_gain := 0.0
var hover_recharge_rate := 0.0
var _hover_delay := 0.0
# A low ceiling can keep the capsule short after a slide ends.
var low := false
var eye_height: float:
	get: return 0.89 if low else 1.65
var _dash_excess := 0.0
var jump_number := Jump.NONE
var landing_speed := 0.0
var _grace := 0.0
var _wall_grace := 0.0
var _wall_normal := Vector3.ZERO
var _last_wall := Plane()
# The kick window includes grace and near misses. Only a planted boot brakes.
var kick_normal := Vector3.ZERO
var wall_distance := 0.0
var push_normal := Vector3.ZERO
var _jump_buffer := 0.0
var hop_count := 0
var slide_gain := 0.0
var pump_strength := 0.0
var skim_gain := 0.0
var vault := Vault.NONE
var _ground_time := 0.0
var _mantle_ready := false
var _mantle_target := Vector3.ZERO
var _mantle_velocity := Vector3.ZERO
var _mantle_direction := Vector3.ZERO
var _mantle_hold := false
var _queued_vault := Vault.NONE
var pending_vault: Vault:
	get: return _queued_vault if mantling or _vault_grace > 0.0 else Vault.NONE
var _vault_grace := 0.0
var _shape := CollisionShape3D.new()
var _capsule := CapsuleShape3D.new()
var _wall_probe := SphereShape3D.new()
var _wall_query := PhysicsShapeQueryParameters3D.new()

func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_snap_length = 0.32
	floor_constant_speed = true
	_capsule.radius = 0.4
	_wall_probe.radius = _capsule.radius + 0.28
	_wall_query.shape = _wall_probe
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
	kick_normal = Vector3.ZERO
	wall_distance = 0.0
	push_normal = Vector3.ZERO
	_last_wall = Plane()
	_jump_buffer = 0.0
	hop_count = 0
	_ground_time = 0.0
	slide_gain = 0.0
	pump_strength = 0.0
	skim_gain = 0.0
	vault = Vault.NONE
	_clear_vault()
	mode = Mode.AIR
	_mantle_ready = false
	_mantle_hold = false
	slide_started = false
	set_low(false)
	dash_ready = true
	dash_started = false
	sprinting = false
	dash_time = 0.0
	dash_climb = 0.0
	roll_started = false
	roll_cancelled = false
	roll_time = 0.0
	_roll_cooldown = 0.0
	_queue_slide = false
	roll_direction = Vector3.ZERO
	jump_number = Jump.NONE
	landing_speed = 0.0
	hover_charge = 1.0
	hover_started = false
	hover_ended = false
	hover_gain = 0.0
	hover_recharge_rate = 0.0
	_hover_delay = 0.0
	hook.reset()
	reset_physics_interpolation()

func movement_label() -> String:
	if pump_strength > 0.0:
		return "Swing pump"
	if wall_distance > 0.0:
		return "Wall slide" if velocity.y < 0.0 else "Wall brace"
	match mode:
		Mode.MANTLE: return "Mantle"
		Mode.DASH: return "Air dash"
		Mode.ROLL: return "Ground roll"
		Mode.SLIDE: return "Slide"
		Mode.DIVE: return "Air dash + dive" if dash_time > 0.0 else "Dive"
		Mode.HOVER: return "Hover"
	if low:
		return "Low"
	if mode == Mode.GROUND:
		return "Sprint" if sprinting else "Ground"
	return "Air"

func tech_triggered() -> bool:
	return skim_gain > 0.0 or roll_cancelled or vault != Vault.NONE or hook.timed_release or slide_gain > 0.0

func add_hover_charge(amount: float) -> void:
	if amount <= 0.0 or hover_charge >= 1.0:
		return
	var before := hover_charge
	hover_charge = minf(1.0, hover_charge + amount)
	hover_gain += hover_charge - before

func chest() -> Vector3:
	return global_position + Vector3.UP * (0.72 if low else 1.32)

func cable_mount() -> Vector3:
	return global_position + Vector3.UP * (0.55 if low else 0.91)

func set_low(value: bool) -> void:
	if low == value:
		return
	var old_mount := cable_mount()
	low = value
	_capsule.height = LOW_HEIGHT if low else HEIGHT
	_shape.position.y = _capsule.height * 0.5
	hook.move_mount(old_mount, cable_mount())

func can_stand() -> bool:
	# Sweep the low capsule through the volume added by standing.
	return not low or not test_move(global_transform, Vector3.UP * (HEIGHT - LOW_HEIGHT))

func clear_requests() -> void:
	_jump_buffer = 0.0
	_queue_slide = false
	_mantle_hold = false
	_clear_vault()
	# A pause or lost focus clears the held input without a manual release.
	if hook.deployed:
		hook.detach(self)

func _clear_vault() -> void:
	_queued_vault = Vault.NONE
	_vault_grace = 0.0

# The press that starts a mantle has already been consumed. Keep the latest
# fresh input through the climb, including taps released before touchdown.
func _prepare_vault(cmd: Command, dt: float) -> Vault:
	var request := Vault.HOP if cmd.jump else (Vault.SLIDE if cmd.slide_pressed else Vault.NONE)
	if mantling:
		if request != Vault.NONE:
			_queued_vault = request
		return Vault.NONE
	if _vault_grace <= 0.000001:
		return Vault.NONE
	if not is_on_floor() or cmd.hook or cmd.dash_pressed or is_on_wall():
		_clear_vault()
		return Vault.NONE
	if request == Vault.NONE:
		request = _queued_vault
	if request == Vault.NONE and cmd.slide_held:
		request = Vault.SLIDE
	if request != Vault.NONE:
		_clear_vault()
	else:
		_vault_grace = maxf(0.0, _vault_grace - dt)
	return request

func _start_slide() -> void:
	mode = Mode.SLIDE
	slide_started = true
	set_low(true)

func _start_roll(wish: Vector3, yaw: float) -> void:
	mode = Mode.ROLL
	roll_started = true
	roll_time = ROLL_DURATION
	_roll_cooldown = ROLL_DURATION
	roll_direction = wish.normalized()
	if roll_direction.is_zero_approx():
		roll_direction = Vector3.FORWARD.rotated(Vector3.UP, yaw)

# Resolve posture before the driver captures the camera for the grapple query.
func prepare_posture(cmd: Command, dt: float) -> void:
	var grounded := is_on_floor()
	roll_started = false
	roll_cancelled = false
	slide_started = false
	vault = _prepare_vault(cmd, dt)
	var recovery := 0.0 if grounded else minf(_roll_cooldown, ROLL_RECOVERY)
	_roll_cooldown = maxf(recovery, _roll_cooldown - dt)
	if not rolling:
		_queue_slide = false
	elif cmd.slide_pressed:
		_queue_slide = true
	if mantling:
		return
	var auto_hop := cmd.auto_hop and cmd.jump_held and not _mantle_hold and not hook.active
	if not grounded:
		# Diving changes gravity while the dash still sheds its added speed.
		if cmd.slide_pressed or (diving and cmd.slide_held):
			mode = Mode.DIVE
		elif dash_time > 0.0:
			mode = Mode.DASH
		elif mode != Mode.HOVER:
			mode = Mode.AIR
	elif vault == Vault.SLIDE:
		_start_slide()
	elif (vault == Vault.HOP or cmd.jump or _jump_buffer > 0.0 or auto_hop) and can_stand():
		mode = Mode.GROUND
	elif rolling and _queue_slide and ROLL_DURATION - roll_time + dt >= ROLL_COMMIT - 0.000001:
		# Keep the original roll cooldown and the speed left on this tick.
		roll_cancelled = true
		_start_slide()
	elif cmd.dash_pressed and _roll_cooldown <= 0.000001 and can_stand():
		_start_roll(cmd.wish(), cmd.yaw)
		_queue_slide = cmd.slide_pressed
	elif mode == Mode.ROLL and roll_time - dt >= 0.000001:
		roll_time -= dt
	elif cmd.slide_pressed or (sliding and cmd.slide_held):
		if not sliding:
			_start_slide()
	else:
		mode = Mode.GROUND
	if mode != Mode.ROLL:
		roll_time = 0.0
	if not sliding and can_stand():
		set_low(false)

func slide_velocity(flat: Vector3, wish: Vector3, motion: Motion, dt: float) -> Vector3:
	var downhill := Vector3.DOWN.slide(get_floor_normal()) * motion.gravity
	# Reward travel down the grade without increasing the cost of climbing.
	if flat.dot(downhill) > 0.0:
		downhill *= motion.downhill_gain
	flat += Vector3(downhill.x, 0, downhill.z) * dt
	var speed := maxf(0.0, flat.length() - motion.slide_drag * dt)
	flat = flat.limit_length(speed)
	if wish.is_zero_approx():
		return flat
	# Keep enough control to crawl clear if the slide stops under a beam.
	if speed <= WALK_SPEED:
		return flat.move_toward(wish * WALK_SPEED, motion.slide_steering * dt)
	# Bank across the current path without adding speed. Pull back to brake.
	var heading := flat / speed
	var turn := wish.slide(heading) * motion.slide_steering * dt
	var brake := maxf(0.0, -wish.dot(heading)) * motion.slide_steering * dt
	return (flat + turn).limit_length(maxf(0.0, speed - brake))

func _turn_heading(heading: Vector3, wish: Vector3, max_angle: float) -> Vector3:
	var angle := heading.signed_angle_to(wish, Vector3.UP)
	return heading.rotated(Vector3.UP, clampf(angle, -max_angle, max_angle))

func ground_velocity(flat: Vector3, wish: Vector3, speed: float, motion: Motion, dt: float) -> Vector3:
	if wish.is_zero_approx():
		return flat.move_toward(Vector3.ZERO, motion.brake * dt)
	var carried := flat.length()
	if carried > motion.sprint_speed + 0.01 and flat.dot(wish) >= -0.0001:
		# Use the acceleration budget to turn. Only landing drag slows the run.
		var turn := motion.acceleration * dt / carried
		var heading := _turn_heading(flat / carried, wish, turn)
		return heading * maxf(speed, carried - motion.landing_drag * dt)
	# Normal running and deliberate reversals still use ground acceleration.
	var target := maxf(speed, flat.dot(wish) - motion.brake * dt)
	return flat.move_toward(wish * target, motion.acceleration * dt)

func _apply_dive(mount: Vector3, motion: Motion, dt: float) -> void:
	var down := Vector3.DOWN
	if hook.taut:
		# On an overhead swing only the part along the arc does work. It
		# speeds up the descent and brakes the climb if Dive stays held.
		var inward := mount.direction_to(hook.point)
		if inward.y > 0.0:
			down = down.slide(inward)
	velocity += down * motion.dive_acceleration * dt

func _land_slide(approach: Vector3, wish: Vector3, motion: Motion) -> void:
	_start_slide()
	# Only convert descent into the surface. Skimming down a slope is not a drop.
	var impact := minf(-approach.y, -approach.dot(get_floor_normal()))
	if impact <= 6.0 or is_on_wall():
		return
	var travel := velocity.slide(Vector3.UP)
	var carried := travel.length()
	var direction := travel / carried if carried > 0.1 else wish.normalized()
	if direction.is_zero_approx():
		return
	# Steer even above the transfer ceiling. Fade the turn behind the player
	# so a slight change in aim near a reversal cannot flip the slide sideways.
	if not wish.is_zero_approx():
		var steering := smoothstep(-1.0, 0.0, direction.dot(wish))
		direction = _turn_heading(direction, wish, deg_to_rad(motion.dive_turn_degrees) * steering)
	# Limit the added speed, never the momentum carried in from a swing.
	var room := maxf(0.0, motion.dash_speed - carried)
	slide_gain = minf(room, minf(motion.dive_bonus_limit, (impact - 6.0) * motion.dive_transfer))
	velocity = direction * (carried + slide_gain) + Vector3.UP * velocity.y

func _dash_carry(flat: Vector3, direction: Vector3, motion: Motion) -> float:
	# Keep the full speed forward, a fraction sideways and none on reversal.
	var alignment := clampf(flat.normalized().dot(direction), -1.0, 1.0)
	var fraction := lerpf(motion.dash_side_carry, 1.0, maxf(0.0, alignment))
	return flat.length() * fraction * smoothstep(-1.0, 0.0, alignment)

func _dash_climb_factor(direction: Vector3, cmd: Command) -> float:
	if diving:
		return 0.0
	var aim_forward := -cmd.view.basis.z
	var pitch := asin(clampf(aim_forward.y, -1.0, 1.0))
	var elevation := clampf((pitch - DASH_PITCH_START) / (DASH_PITCH_FULL - DASH_PITCH_START), 0.0, 1.0)
	if elevation <= 0.0:
		return 0.0
	# Only forward and forward-diagonal dashes pitch upward. Sideways and
	# backward dashes stay flat so evasive dodges never launch upward.
	var forward := Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw)
	return elevation * smoothstep(0.0, 0.7, direction.dot(forward))

func _track_hops(grounded: bool, dt: float) -> void:
	# A few late ticks at touchdown must not bypass the repeat-jump friction.
	if dash_started or jump_number == Jump.WALL or hook.taut:
		hop_count = 0
	elif jump_number == Jump.GROUND:
		hop_count = mini(4, hop_count + 1)
	elif grounded:
		_ground_time += dt
		if _ground_time >= 0.15:
			hop_count = 0
		return
	_ground_time = 0.0

func usable_wall(normal: Vector3) -> bool:
	if normal.is_zero_approx() or absf(normal.y) > 0.2:
		return false
	# A second kick requires another wall or a landing. Ignore seams in one face.
	return _last_wall.normal.dot(normal) < 0.95 or absf(_last_wall.distance_to(global_position)) > 1.0

func jump_wall_normal(ahead := 0.0) -> Vector3:
	var normal := _wall_normal if _wall_grace > ahead else Vector3.ZERO
	if normal.is_zero_approx():
		# Each contact pair gives a point on the probe and one on the wall.
		# Their separation points out of the wall, including on diagonal faces.
		var space := get_world_3d().direct_space_state
		_wall_query.collision_mask = collision_mask
		_wall_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * _wall_probe.radius)
		var contacts := space.collide_shape(_wall_query)
		var deepest := 0.0
		for i in range(0, contacts.size(), 2):
			var separation: Vector3 = contacts[i + 1] - contacts[i]
			var depth := separation.length_squared()
			if depth > deepest and usable_wall(separation.normalized()):
				normal = separation.normalized()
				deepest = depth
	return normal.slide(Vector3.UP).normalized()

func wall_jump(normal: Vector3, wish: Vector3, motion: Motion) -> void:
	push_normal = normal
	_last_wall = Plane(normal, global_position)
	_wall_grace = 0.0
	var outward := velocity.dot(normal)
	var push := maxf(outward, motion.wall_push)
	var along := velocity.slide(Vector3.UP).slide(normal)
	var speed := along.length()
	# A straight sprint jump is eligible. A faster pass redirects more of
	# the push. Leave a margin for oblique approaches and small speed losses.
	var start_speed := motion.sprint_speed * 0.8
	if speed > start_speed and outward < motion.wall_push:
		# A fast grazing approach and input along the face trade clearance
		# for distance. Keep the horizontal speed of an ordinary wall kick.
		var heading := along / speed
		var full_speed := maxf(motion.sprint_speed + 0.01, motion.dash_carry_speed)
		var skim := smoothstep(start_speed, full_speed, speed)
		skim *= smoothstep(0.70, 1.0, wish.dot(heading))
		skim *= 1.0 - smoothstep(0.25, 0.70, absf(outward) / speed)
		var reduced := maxf(outward, push * lerpf(1.0, 0.55, skim))
		var gain := sqrt(speed * speed + (push - reduced) * (push + reduced)) - speed
		if gain >= 0.05:
			skim_gain = gain
			velocity += heading * gain
			push = reduced
	velocity += normal * (push - outward)
	velocity.y = maxf(velocity.y, motion.jump)

func update_wall_contact(motion: Motion, dt: float) -> void:
	if is_on_floor() or low or mantling or hook.active or motion.wall_push <= 0.0:
		return
	# Match the next input tick, including the last frame of ground grace.
	if _grace > dt or jump_number == Jump.WALL:
		return
	kick_normal = jump_wall_normal(dt)
	if hovering:
		return
	if kick_normal.is_zero_approx() or diving or dash_time > 0.0 or hook.deployed:
		return
	if velocity.dot(kick_normal) > .5:
		return
	# A short probe below the hip rejects air gaps and the underside of ledges.
	var ankle := global_position + Vector3.UP * .49
	var hit := Kit.ray(get_world_3d().direct_space_state, ankle,
		ankle - kick_normal * (_capsule.radius + .045), collision_mask)
	if hit.is_empty() or kick_normal.dot(hit.normal) < .97:
		return
	wall_distance = ankle.distance_to(hit.position)
	# Preserve ascent and travel along the wall. Ease into a controlled descent.
	if velocity.y < -motion.wall_slide_speed:
		velocity.y = move_toward(velocity.y, -motion.wall_slide_speed, motion.wall_brake * dt)

func try_mantle(normal: Vector3, approach: Vector3, wish := Vector3.ZERO) -> void:
	if normal.y < -0.2:
		return
	var inward := -normal.slide(Vector3.UP).normalized()
	var horizontal := approach.slide(Vector3.UP)
	# Contact can already have removed the inward velocity. Use input to
	# choose the lip, but carry only the actual horizontal speed.
	var direction := horizontal.normalized() if wish.is_zero_approx() else wish.normalized()
	var alignment := inward.dot(direction)
	if alignment < 0.35 or horizontal.dot(inward) < -0.01:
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
	_mantle_velocity = horizontal
	_mantle_direction = direction
	_clear_vault()
	mode = Mode.MANTLE
	_mantle_ready = false
	_mantle_hold = true
	hop_count = 0
	_ground_time = 0.0
	_grace = 0.0
	_wall_grace = 0.0
	_jump_buffer = 0.0
	dash_time = 0.0
	dash_climb = 0.0
	# A valid climb takes over without a timed release bonus.
	if hook.deployed:
		velocity = approach
		hook.detach(self)

func advance_mantle(dt: float, slide_held: bool) -> void:
	var remaining := _mantle_target - global_position
	var across := remaining.slide(Vector3.UP)
	# Start moving over the lip as the rounded base of the capsule clears it.
	var speed := maxf(MIN_MANTLE_SPEED, _mantle_velocity.length())
	var forward := speed * (1.0 - smoothstep(0.0, 0.22, remaining.y))
	velocity = (across / dt).limit_length(forward)
	velocity.y = clampf(remaining.y / dt, 0.0, minf(speed, MAX_MANTLE_LIFT))
	var expected := global_position + velocity * dt
	move_and_slide()
	if global_position.distance_to(expected) > 0.01:
		# A new obstruction must not hold the player against the wall.
		mode = Mode.AIR
		velocity = Vector3.ZERO
	elif global_position.distance_to(_mantle_target) < 0.01:
		mode = Mode.AIR
		apply_floor_snap()
		# Preserve the approach over a thin lip, but only a real landing can
		# grant the vault or restore the dash and first pull.
		velocity = _mantle_velocity
		if is_on_floor():
			_vault_grace = VAULT_GRACE
			if slide_held and _queued_vault == Vault.NONE:
				_queued_vault = Vault.SLIDE

func _vault_exit(motion: Motion) -> void:
	# Split the climb speed between forward travel and a low hop. The slide
	# uses all of it along the deck. Never replace existing lateral momentum.
	var climb := clampf(_mantle_velocity.length(), MIN_MANTLE_SPEED, MAX_MANTLE_LIFT)
	var lift := minf(motion.jump * 0.65, climb * 0.75) if vault == Vault.HOP else 0.0
	var flat := velocity.slide(Vector3.UP)
	var forward := flat.dot(_mantle_direction)
	if forward >= 0.0:
		var room := maxf(0.0, motion.dash_speed * motion.dash_speed - flat.length_squared())
		var exit_speed := sqrt(forward * forward + minf(room, climb * climb - lift * lift))
		flat += _mantle_direction * (exit_speed - forward)
	velocity = flat + Vector3.UP * lift

func step(cmd: Command, motion: Motion, tune: Setup, dt: float) -> void:
	var braced := wall_distance > 0.0
	var was_hovering := hovering
	hover_started = false
	hover_ended = false
	hover_gain = 0.0
	hover_recharge_rate = 0.0
	kick_normal = Vector3.ZERO
	wall_distance = 0.0
	push_normal = Vector3.ZERO
	var grounded := is_on_floor()
	slide_gain = 0.0
	pump_strength = 0.0
	skim_gain = 0.0
	dash_started = false
	jump_number = Jump.NONE
	landing_speed = 0.0
	_grace = motion.grace if grounded else maxf(0, _grace - dt)
	_wall_grace = maxf(0.0, _wall_grace - dt)
	_jump_buffer = motion.buffer if cmd.jump or vault == Vault.HOP else maxf(0, _jump_buffer - dt)
	var mount := cable_mount()
	if grounded:
		if mantling:
			mode = Mode.GROUND
		_mantle_ready = false
	var was_attached := hook.active
	var request_dash := cmd.dash_pressed and not grounded and not mantling and dash_ready
	if request_dash and hook.deployed:
		_jump_buffer = 0.0
	hook.update(self, mount, cmd, tune, dt, not mantling and not request_dash)
	# Keep the approach eligible if the player lets go just before contact.
	if hook.active:
		_mantle_ready = true
	if not cmd.jump_held or cmd.jump:
		_mantle_hold = false
	var wish := cmd.wish()
	var wall := Vector3.ZERO
	if not grounded and not mantling and not low and not hook.active and _grace <= 0.0 and _jump_buffer > 0.0:
		wall = jump_wall_normal()
		if _mantle_ready and not wall.is_zero_approx():
			try_mantle(wall, velocity, wish)
	if mantling:
		_jump_buffer = 0.0
		_mantle_hold = cmd.jump_held
		advance_mantle(dt, cmd.slide_held)
		if is_on_floor():
			land()
		_finish_hover(was_hovering, motion, dt)
		return
	var takeoff := false
	# Do not turn the hold that pulled us up into a hop off the ledge.
	var can_hop := grounded and not hook.active
	var auto_hop := cmd.auto_hop and can_hop and cmd.jump_held and not _mantle_hold
	if low:
		_jump_buffer = 0.0
	elif auto_hop or _jump_buffer > 0:
		if auto_hop or _grace > 0:
			jump_number = Jump.GROUND
			if vault != Vault.HOP:
				velocity.y = maxf(velocity.y, motion.jump)
			takeoff = true
		elif not wall.is_zero_approx() and motion.wall_push > 0.0:
			wall_jump(wall, wish, motion)
			jump_number = Jump.WALL
			dash_ready = true
			takeoff = true
		elif motion.air_jump > 0.0 and dash_ready and cmd.jump:
			# Preserve the original vertical jump on the scripted benchmark route.
			dash_ready = false
			jump_number = Jump.AIR
			velocity.y = maxf(velocity.y, motion.air_jump)
			takeoff = true
	if request_dash and not takeoff:
		hook.disarm()
		dash_ready = false
		dash_started = true
		if not diving:
			mode = Mode.DASH
	elif takeoff:
		mode = Mode.DASH if dash_time > 0.0 else Mode.AIR
	if takeoff or dash_started:
		_mantle_ready = true
		_grace = 0.0
		_jump_buffer = 0.0
	if vault != Vault.NONE:
		_vault_exit(motion)
	var airborne_now := not grounded or takeoff
	var can_hover := airborne_now and not mantling and not diving and not dash_started and dash_time <= 0.0 and not hook.active
	var wants_hover := cmd.hover and ((was_hovering and (hover_unlimited or hover_charge > 0.0)) or hover_unlimited or hover_charge >= motion.hover_min_start)
	if can_hover and wants_hover:
		mode = Mode.HOVER
	elif mode == Mode.HOVER:
		mode = Mode.DASH if dash_time > 0.0 else (Mode.DIVE if diving else Mode.AIR)
	sprinting = grounded and cmd.sprint and not low and not cmd.walk and not cmd.zoom and not wish.is_zero_approx()
	var speed := motion.sprint_speed if sprinting else motion.run_speed
	if cmd.walk or low:
		speed = WALK_SPEED
	var dash_exit := maxf(motion.sprint_speed, motion.dash_carry_speed)
	var flat := Vector3(velocity.x, 0, velocity.z)
	_track_hops(grounded, dt)
	if grounded and not takeoff:
		if roll_started:
			flat = roll_direction * maxf(motion.dash_speed, flat.dot(roll_direction))
		elif mode == Mode.ROLL and roll_time > ROLL_RECOVERY:
			# Match the air dash burst, then brake harder as the player stands up.
			var elapsed := ROLL_DURATION - roll_time
			var dash_brake := maxf(0.0, motion.dash_speed - dash_exit) / motion.dash_duration
			var blend := smoothstep(motion.dash_duration, ROLL_DURATION - ROLL_RECOVERY, elapsed)
			var deceleration := lerpf(dash_brake, motion.brake, blend)
			# A collision can leave us below running speed. Never restore that lost speed.
			flat = flat.limit_length(maxf(speed, flat.length() - deceleration * dt))
		elif sliding or low:
			flat = slide_velocity(flat, wish, motion, dt)
		else:
			flat = ground_velocity(flat, wish, speed, motion, dt)
	elif not dash_started and jump_number != Jump.WALL and not hook.taut:
		var incoming_speed := flat.length()
		flat = steer(flat, wish, motion.steering * (motion.hover_steering_scale if hovering else 1.0), speed, dt)
		if hop_count > 1 and not hook.active:
			# The first jump carries the landing. Later jumps bleed excess speed
			# over the whole flight, with the same curve for taps and auto-hop.
			var limit := motion.sprint_speed + motion.hop_bonus_limit
			var excess_speed := maxf(0.0, incoming_speed - limit)
			var rate := motion.hop_friction * (hop_count - 1)
			flat = flat.limit_length(limit + excess_speed * exp(-rate * dt))
	if dash_started:
		dash_direction = wish.normalized()
		if dash_direction.is_zero_approx():
			dash_direction = Vector3.FORWARD.rotated(Vector3.UP, cmd.yaw)
			if was_attached and flat.length() > 0.1:
				dash_direction = flat.normalized()
		dash_climb = _dash_climb_factor(dash_direction, cmd)
		var lift := lerpf(motion.dash_lift, maxf(motion.dash_lift, motion.dash_climb), dash_climb)
		# Arrest a fall or climb along an upward aim. Never stack onto an ascending jump.
		velocity.y = maxf(velocity.y, lift)
		dash_time = motion.dash_duration
		# Trade part of the dash's own burst for upward climb without cutting faster carried momentum.
		var burst := motion.dash_speed * lerpf(1.0, motion.dash_climb_horizontal, dash_climb)
		var carried := _dash_carry(flat, dash_direction, motion)
		var entry := maxf(burst, carried)
		_dash_excess = maxf(0.0, entry - maxf(dash_exit, carried))
		flat = dash_direction * entry
	elif dash_time > 0:
		# Bleed off only the speed added by the dash, even after a wall glance.
		var loss := _dash_excess * minf(dt, dash_time) / motion.dash_duration
		flat -= dash_direction * minf(loss, maxf(0.0, flat.dot(dash_direction) - dash_exit))
		dash_time = maxf(0.0, dash_time - dt)
		if dash_time == 0.0:
			dash_climb = 0.0
			if mode == Mode.DASH:
				mode = Mode.AIR
	velocity.x = flat.x
	velocity.z = flat.z
	if not grounded or takeoff:
		var gravity := motion.fall_gravity if velocity.y < 0.0 else motion.gravity
		if hovering:
			if velocity.y < -motion.hover_max_fall:
				velocity.y = move_toward(velocity.y, -motion.hover_max_fall, motion.hover_fall_brake * dt)
			else:
				velocity.y -= gravity * motion.hover_gravity_scale * dt
		else:
			if braced and not diving and not hook.deployed and velocity.y < 0.0:
				velocity.y = maxf(velocity.y - gravity * dt, minf(velocity.y, -motion.wall_slide_speed))
			else:
				velocity.y -= gravity * dt
			if diving:
				_apply_dive(mount, motion, dt)
	elif velocity.y < 0:
		velocity.y = 0.0
	var excess := velocity.length() - tune.swing_drag_threshold
	if excess > 0:
		velocity -= velocity.normalized() * excess * 2.5 * dt
	var exit_velocity := hook.constrain(self, mount, cmd, tune, dt)
	var approach := velocity
	var downward := -approach.y
	move_and_slide()
	# Never restore catch momentum lost to a wall or landing.
	if approach != exit_velocity and get_slide_collision_count() == 0 and not is_on_floor():
		velocity = exit_velocity
	if grounded and not is_on_floor():
		if not hovering:
			mode = Mode.AIR
		roll_time = 0.0
		_mantle_ready = true
		if can_stand():
			set_low(false)
	elif grounded and takeoff:
		# A ceiling can block the jump on its first step.
		mode = Mode.GROUND
		if vault == Vault.HOP:
			vault = Vault.NONE
	if _mantle_ready and not low and (cmd.jump_held or _jump_buffer > 0.0) and is_on_wall_only():
		try_mantle(get_wall_normal(), approach)
	hook.correct(self, cable_mount())
	if diving and hook.taut and not is_on_floor():
		# Use the actual descent along the cable arc, excluding radial motion.
		var axis := cable_mount().direction_to(hook.point)
		if not axis.is_zero_approx():
			pump_strength = smoothstep(0.0, 18.0, -velocity.slide(axis).y)
	if not is_on_floor() and hook.take_dash_charge():
		dash_ready = true
	if hook.active or mantling:
		_wall_grace = 0.0
	elif not is_on_floor() and is_on_wall() and usable_wall(get_wall_normal()):
		_wall_normal = get_wall_normal()
		_wall_grace = motion.grace
	update_wall_contact(motion, dt)
	if not grounded and is_on_floor():
		var slide_on_landing := diving and cmd.slide_held
		land()
		landing_speed = maxf(0, downward)
		if slide_on_landing:
			_land_slide(approach, wish, motion)
	_finish_hover(was_hovering, motion, dt)

func _finish_hover(was_hovering: bool, motion: Motion, dt: float) -> void:
	if hovering:
		if not hover_unlimited:
			hover_charge = maxf(0.0, hover_charge - motion.hover_drain_rate * dt)
		_hover_delay = motion.hover_recharge_delay
		if not hover_unlimited and hover_charge <= 0.000001:
			hover_charge = 0.0
			mode = Mode.AIR
	else:
		var prev := hover_charge
		_hover_delay = maxf(0.0, _hover_delay - dt)
		if _hover_delay <= 0.0:
			hover_charge = minf(1.0, hover_charge + motion.hover_passive_rate * dt)
		var moved := get_position_delta().length()
		hover_charge = minf(1.0, hover_charge + moved * motion.hover_move_rate)
		if dt > 0.0:
			hover_recharge_rate = (hover_charge - prev) / dt
	if tech_triggered():
		add_hover_charge(motion.hover_tech_bonus)
	hover_started = hovering and not was_hovering
	hover_ended = was_hovering and not hovering

func land() -> void:
	mode = Mode.GROUND
	_last_wall = Plane()
	_wall_grace = 0.0
	_mantle_ready = false
	hook.land()
	dash_ready = true
	dash_time = 0.0
	dash_climb = 0.0

func steer(flat: Vector3, wish: Vector3, strength: float, speed: float, dt: float) -> Vector3:
	if wish.is_zero_approx():
		return flat
	# Limit speed after steering so a forward diagonal can still turn a fast
	# jump. At high speed only braking can reduce the carried momentum.
	return (flat + wish * (strength * dt)).limit_length(maxf(speed, flat.length()))
