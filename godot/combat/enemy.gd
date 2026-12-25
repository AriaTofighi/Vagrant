extends "res://combat/target.gd"

# Shared base for every enemy in combat/enemy_catalog.gd. Subclasses override the
# virtual hooks at the bottom (_build, _reset_state, think, _stand_down,
# _on_defeated) and keep every timer inside think(), which runs at 120 Hz.
const EnemyRig = preload("res://art/enemy_rig.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const EncounterDirector = preload("res://combat/director.gd")
const Hazards = preload("res://combat/hazards.gd")
const GRAVITY := 28.0
const WARD = preload("res://art/ward.gdshader")

# A hit worth this share of full health stops the machine for a moment.
const STAGGER_SHARE := 0.20
const STAGGER_TIME := 0.17
const STAGGER_REST := 1.1
const PUSH_SPEED := 24.0

signal incoming(victim: Walker, amount: int)
signal health_lost(amount: int)
# A hit on a copy of someone else's machine, for its owner to settle.
signal claimed(kind: String, amount: float, way: Vector3)
# An Agent crossed half health.
signal enraged_changed

# Set by the enemy catalog.
var archetype := ""
var flying := false
var agent := false
# An Agent sent from the developer page. Beating it does not end the Space.
var sparring := false
# An Agent drops in from above. It cannot be hurt until it lands.
const ARRIVAL := 1.7
const FALL_TIME := 0.42
const FALL_HEIGHT := 60.0
var arriving := 0.0
# It calls guards at half health, and one hit cannot skip that.
var calls_guards := false
# Safe while its guards stand.
var warded := false
# One of those guards.
var guarding := false
var _ward: MeshInstance3D
var _landing: MeshInstance3D
# In a co-op run, guests see copies. The host's machine moves this one through
# its feed, and hits on it are only claims.
var puppet := false
var feed: RefCounted
# Who is hitting it now, and who hit it last. Zero is the player at this screen.
var claimant := 0
var struck_by := 0
var _way := Vector3.ZERO
var enraged := false
# Stands idle until something damages it or wakes it.
var dormant := false
var base_hp := 1000
var difficulty: DifficultyProfile
var director: EncounterDirector
var hazards: Hazards
var arena_bounds := AABB(Vector3(-20, 0, -60), Vector3(40, 32, 60))
var marker_height := 3.2
var is_fodder := false
# Experience for the team. Only machines a wave called for are worth any, so
# nobody can farm the ones that summon more.
var worth := 0
# These machines can chase players who stay airborne.
var hunts_air := false
var threat_label := ""
var threat_urgent := false
var volley_pool: Node3D = null
var current_target: Walker
var awake := false
var timer := 0.0
var facing := Vector3.FORWARD
var obstacles: Array[AABB] = []
var diagonal_limit := INF
# Extra corner clearance when routing around cover.
var chase_clearance := .45
# How much bigger an Agent is than the machine it moves like, and how upright it
# stands. The body follows the second one, and the collision shapes jump to it.
var size := 1.0
var _tall := 1.0
var _tall_goal := 1.0
var _rig: EnemyRig
var _torso: CollisionShape3D
var _tagged := false
var _shove := Vector3.ZERO
var _last_push := Vector3.ZERO
var _stagger := 0.0
var _stagger_rest := 0.0
# Slowed machines do everything at a share of their speed, attacks and their
# warnings alike, so a warning still means what it says.
const AGENT_RESIST := 0.5
const MOST_SLOW := 0.7
const SEIZE_REST := 1.5
# How often a guest repeats a pull or a slow to the host.
const CLAIM_GAP := 0.1
var slowed := 0.0
var slow_left := 0.0
var seized := 0.0
var _seize_rest := 0.0
var _claim_rest: Dictionary[String, float] = {}
static var _slow_paint: StandardMaterial3D
static var _seize_paint: StandardMaterial3D
# Display only. The simulation always sees the live pose.
var _frozen := 0
var _pose_parts: Array[Node3D] = []
var _skeletons: Array[Skeleton3D] = []
var _live: Array[Transform3D] = []
var _held: Array[Transform3D] = []
var _step_distance := 0.0
var _turn_angle := 0.0
var _flash_parts: Array[MeshInstance3D] = []
var _core_parts: Array[MeshInstance3D] = []
var _damage_log: Array[Vector2] = []

var _built := false
var _default_base_hp := 0
var _anim_tick := 0

# Build the body once, then reset into the arena. Call after add_child().
func spawn(at: Vector3, profile: DifficultyProfile, encounter: EncounterDirector, pool: Hazards,
		bounds: AABB, cover: Array[AABB] = []) -> void:
	director = encounter
	hazards = pool
	arena_bounds = bounds
	obstacles = cover
	if not _built:
		_assemble(at)
		_build()
		_default_base_hp = base_hp
		if not is_fodder and _rig:
			# Larger machines move with some weight. The small ones animate themselves.
			if flying:
				_rig.walks = false
			_rig.wake()
		if agent:
			# Always there, so every copy in a co-op game has the same parts.
			_landing = ground_ring()
		_built = true
	else:
		home = at
		base_hp = _default_base_hp
	apply_difficulty(profile if profile else DifficultyProfile.for_tier(0))
	reset()

func apply_difficulty(profile: DifficultyProfile) -> void:
	difficulty = profile
	maximum = roundi(base_hp * profile.hp_scale)
	hp = mini(hp, maximum) if hp > 0 else maximum

# Rest less between attacks. The warnings stay as long as ever.
func hurry(share: float) -> void:
	difficulty = difficulty.duplicate()
	difficulty.cooldown_scale *= share

var _arrival_floor := Vector3.ZERO
var _arrival_floor_set := false
var _chase_goal := Vector3.INF
var _chase_waypoint := Vector3.ZERO
var _chase_tick := -1

# Fall out of the sky onto the marked spot.
func arrive() -> void:
	arriving = ARRIVAL
	_arrival_floor_set = false
	shell.position.y = FALL_HEIGHT
	shell.hide()

func _advance_arrival(dt: float, fx: Effects) -> void:
	arriving = maxf(0.0, arriving - dt)
	var t := 1.0 - arriving / ARRIVAL
	if _landing:
		if not _arrival_floor_set:
			var under := Kit.ray(get_world_3d().direct_space_state, position + Vector3.UP, position + Vector3.DOWN * 40.0, 1)
			_arrival_floor = under.get("position", position)
			_arrival_floor_set = true
		place_ring(_landing, _arrival_floor, lerpf(11.0, 4.0, t))
	shell.visible = arriving <= FALL_TIME
	shell.position.y = FALL_HEIGHT * (arriving / FALL_TIME) if arriving < FALL_TIME else FALL_HEIGHT
	if arriving > 0.0:
		return
	shell.position.y = 0.0
	if _landing:
		_landing.hide()
	if fx:
		fx.audio.spatial("stomp", position, 2, &"Enemies", 0.6)
		fx.audio.spatial("blast", position, -3, &"Enemies", 0.7)
		fx.burst(position + Vector3.UP * 0.5, Vector3.UP, Kit.CORAL, 30, true)
		for i in 6:
			fx.dust.scuff(position, Vector3.UP, Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 6.0) * 14.0, 8)

# Stop everything for a moment, with nothing in the way of a shot.
func daze(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if flying or is_on_floor():
		stand_down()
		_stagger = maxf(_stagger, seconds)

# Slow it by a share of its speed. The strongest one counts, and Agents shake
# off half of it.
func slow(share: float, seconds: float) -> void:
	if not open_to_harm():
		return
	if puppet and not _claimed_lately("slow"):
		claimed.emit("slow", share, Vector3(seconds, 0, 0))
	share = minf(share, MOST_SLOW) * (AGENT_RESIST if agent else 1.0)
	var fresh := slow_left <= 0.0
	slowed = maxf(share, slowed if not fresh else 0.0)
	slow_left = maxf(slow_left, seconds)
	if fresh:
		_wear()

# Stop it completely for a moment. Agents only slow down, and nothing can be
# held for ever.
func seize(seconds: float) -> void:
	if not open_to_harm():
		return
	if agent:
		slow(MOST_SLOW, seconds)
		return
	if _seize_rest > 0.0:
		return
	if puppet:
		if not _claimed_lately("seize"):
			claimed.emit("seize", seconds, Vector3.ZERO)
	else:
		stand_down()
	seized = maxf(seized, seconds)
	_seize_rest = seconds + SEIZE_REST
	_wear()

func _claimed_lately(kind: String) -> bool:
	if elapsed < _claim_rest.get(kind, -1.0):
		return true
	_claim_rest[kind] = elapsed + CLAIM_GAP
	return false

func _fade_statuses(dt: float) -> void:
	_seize_rest = maxf(0.0, _seize_rest - dt)
	if slow_left <= 0.0 and seized <= 0.0:
		return
	slow_left = maxf(0.0, slow_left - dt)
	seized = maxf(0.0, seized - dt)
	if slow_left <= 0.0:
		slowed = 0.0
	if _flash <= 0.0:
		_wear()

static func _tint(color: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	paint.albedo_color = color
	return paint

# What a part wears when nothing has just hit it.
func _plain_overlay() -> Material:
	if seized > 0.0:
		if not _seize_paint:
			_seize_paint = _tint(Color(0.75, 0.93, 1.0, 0.55))
		return _seize_paint
	if slow_left > 0.0:
		if not _slow_paint:
			_slow_paint = _tint(Color(0.20, 0.70, 1.0, 0.24))
		return _slow_paint
	return null

func _wear() -> void:
	for part in _flash_parts:
		part.material_overlay = _plain_overlay()

func middle() -> Vector3:
	return global_position + (Vector3.ZERO if flying else Vector3.UP * marker_height * 0.5)

# A clear shell that says shooting this will not help yet.
func _show_ward() -> void:
	if not warded:
		if _ward:
			_ward.hide()
		return
	if not _ward:
		var ball := SphereMesh.new()
		ball.radius = 1.0
		ball.height = 2.0
		ball.radial_segments = 20
		ball.rings = 10
		_ward = MeshInstance3D.new()
		_ward.mesh = ball
		_ward.material_override = ShaderMaterial.new()
		(_ward.material_override as ShaderMaterial).shader = WARD
		_ward.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ward.top_level = true
		add_child(_ward)
	var reach := marker_height * (0.95 if flying else 0.72)
	_ward.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * reach), middle())
	_ward.show()

# Bring it down whatever it takes. For developer tools and tests.
func slay() -> bool:
	enraged = true
	warded = false
	arriving = 0.0
	return damage(hp)

# It was not dead after all.
func rise(left: int) -> void:
	hp = left
	collision_layer = 2
	core.collision_layer = 4
	show()

func scaled_damage(base: int) -> int:
	return roundi(base * (difficulty.damage_scale if difficulty else 1.0))

func reset() -> void:
	_thaw()
	_frozen = 0
	position = home
	velocity = Vector3.ZERO
	collision_layer = 2
	core.collision_layer = 4
	hp = maximum
	awake = false
	elapsed = 0.0
	timer = 0.0
	_flash = 0.0
	_tagged = false
	_damage_log.clear()
	_shove = Vector3.ZERO
	_last_push = Vector3.ZERO
	_stagger = 0.0
	_stagger_rest = 0.0
	slowed = 0.0
	slow_left = 0.0
	seized = 0.0
	_seize_rest = 0.0
	_claim_rest.clear()
	arriving = 0.0
	_arrival_floor_set = false
	_chase_tick = -1
	_chase_goal = Vector3.INF
	_anim_tick = 0
	shell.position.y = 0.0
	shell.show()
	if _landing:
		_landing.hide()
	warded = false
	guarding = false
	enraged = false
	threat_label = ""
	threat_urgent = false
	current_target = null
	for part in _flash_parts + _core_parts:
		part.material_overlay = null
	if director:
		director.release_token(self)
	_reset_state()
	show()

func open_to_harm() -> bool:
	return hp > 0 and not warded and arriving <= 0.0

func hit_zone(hit: Dictionary, from: Vector3) -> int:
	return Zone.ARMOR if not open_to_harm() else super(hit, from)

func damage(amount: int) -> bool:
	if not open_to_harm():
		return false
	struck_by = claimant
	var way := _way
	if puppet:
		_way = Vector3.ZERO
		if agent:
			# Too important to guess at. The host says how much it hurt.
			claimed.emit("hit", float(amount), way)
			return false
	awake = true
	dormant = false
	if calls_guards and not enraged:
		amount = mini(amount, maxi(1, hp - maximum / 2))
	var before := hp
	hp = maxi(0, hp - amount)
	if puppet:
		claimed.emit("hit", float(amount), way)
	if hp < before:
		health_lost.emit(before - hp)
	_damage_log.append(Vector2(elapsed, amount))
	while not _damage_log.is_empty() and elapsed - _damage_log[0].x > 5.0:
		_damage_log.pop_front()
	if hp > 0:
		if agent and not enraged and hp * 2 <= maximum:
			enraged = true
			enraged_changed.emit()
		return false
	collision_layer = 0
	core.collision_layer = 0
	threat_label = ""
	threat_urgent = false
	if director:
		director.release_token(self)
	_on_defeated()
	hide()
	defeated.emit()
	return true

# Knock the machine back along a hit. Heavy hits also stagger it. Agents are
# too large for either, but still remember which way to fall.
func shove(direction: Vector3, amount: float) -> void:
	_way = direction
	var share := clampf(amount / maximum, 0.0, 1.0)
	_last_push = direction * lerpf(4.0, PUSH_SPEED, sqrt(share))
	if hp <= 0 or agent:
		return
	var push := direction if flying else direction.slide(Vector3.UP)
	_shove = (_shove + push * PUSH_SPEED * sqrt(share) * (1.0 if is_fodder else 0.45)).limit_length(PUSH_SPEED)
	if share >= STAGGER_SHARE and _stagger_rest <= 0.0:
		_stagger = STAGGER_TIME
		_stagger_rest = STAGGER_REST

# Pulled along by something, for as long as this is called. Small machines lose
# their footing, and Agents hold firm.
func drag(toward: Vector3, speed: float) -> void:
	if puppet:
		if not _claimed_lately("drag"):
			claimed.emit("drag", speed, toward)
		return
	if hp > 0 and not agent:
		if is_fodder:
			_stagger = maxf(_stagger, 0.05)
		_shove = (toward if flying else toward.slide(Vector3.UP)).normalized() * speed

func grade() -> int:
	return Effects.Wreckage.Grade.AGENT if agent else (Effects.Wreckage.Grade.LIGHT if is_fodder else Effects.Wreckage.Grade.HEAVY)

func damage_in_last(seconds: float) -> int:
	var total := 0
	for entry in _damage_log:
		if elapsed - entry.x <= seconds:
			total += int(entry.y)
	return total

func present_hit(weak: bool, lethal: bool, fx: Effects) -> void:
	fx.audio.spatial("armor", position, -17, &"Impacts")
	_flash = 0.065
	var parts := _core_parts if weak else _flash_parts
	for part in parts:
		part.material_overlay = Kit.material(Kit.WHITE, 2.0) if weak else _flash_paint
	if lethal:
		fx.audio.spatial("breakup", position, -11)
		fx.wreckage.wreck(shell, marker_height, _last_push, grade())

func update_flash(dt: float) -> void:
	if _flash <= 0:
		return
	_flash -= dt
	if _flash <= 0:
		for part in _core_parts:
			part.material_overlay = null
		_wear()

# A flat warning ring that follows the ground under an attack.
func ground_ring() -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.94
	ring.outer_radius = 1.0
	ring.rings = 40
	ring.ring_segments = 6
	var part := MeshInstance3D.new()
	part.mesh = ring
	part.material_override = Kit.material(Kit.CORAL, 2.6)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.top_level = true
	part.hide()
	add_child(part)
	return part

func place_ring(part: MeshInstance3D, at: Vector3, radius: float) -> void:
	part.global_transform = Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), at + Vector3.UP * 0.12)
	part.show()

func pick_target(players: Array[Walker]) -> Walker:
	current_target = director.pick_target(self, players) if director else closest(players)
	return current_target

func cover_line_clear(from: Vector3, to: Vector3) -> bool:
	return Kit.ray(get_world_3d().direct_space_state, from, to, 1).is_empty()

# Keep a point inside the arena footprint, inset from the edges.
func inside_arena(point: Vector3, inset := 1.5) -> Vector3:
	var low := arena_bounds.position
	var high := arena_bounds.end
	point.x = clampf(point.x, low.x + inset, high.x - inset)
	point.z = clampf(point.z, low.z + inset, high.z - inset)
	var beyond := absf(point.x) + absf(point.z) - diagonal_limit + inset * sqrt(2.0)
	if beyond > 0.0:
		point.x -= signf(point.x) * beyond * 0.5
		point.z -= signf(point.z) * beyond * 0.5
	return point

# Keep low orbits over the basin. Follow a climb partway and let machines
# descend from high reinforcement pads under their own acceleration.
func flight_base(target_y: float) -> float:
	var floor_y := arena_bounds.position.y
	return floor_y + clampf((target_y - floor_y) * 0.65, 0.0, 20.0) if hunts_air else floor_y

func flight_ceiling(normal_height: float) -> float:
	return arena_bounds.position.y + normal_height + (20.0 if hunts_air else 0.0)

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

# Route around the first obstruction. The expanded corners let the machine
# turn without catching its outside shoulder on the wall.
func chase_point(start: Vector3, goal: Vector3) -> Vector3:
	if obstacles.is_empty():
		return goal
	var frame := Engine.get_physics_frames()
	if _chase_tick >= 0 and (frame + entity_id) % 6 != 0 \
			and goal.distance_squared_to(_chase_goal) <= 2.25 \
			and start.distance_squared_to(_chase_waypoint) >= 1.0:
		return _chase_waypoint
	_chase_tick = frame
	_chase_goal = goal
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
		_chase_waypoint = goal
		return goal
	var center := block.get_center()
	var half := block.size * .5 + Vector3(chase_clearance, 0, chase_clearance)
	var best := INF
	var waypoint := goal
	for x: float in [-half.x, half.x]:
		for z: float in [-half.z, half.z]:
			var corner := center + Vector3(x, 0, z)
			var kept := inside_arena(corner, chase_clearance)
			if absf(kept.x - corner.x) > 0.01 or absf(kept.z - corner.z) > 0.01:
				continue
			var blocked_other := false
			for other in obstacles:
				if other != block and other.has_point(corner):
					blocked_other = true
					break
			if blocked_other or block.intersects_segment(start, corner) != null:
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
	_chase_waypoint = waypoint
	return waypoint

# Scale the collision shapes of a bigger relative.
func grow(to: float, parts: Array) -> void:
	size = to
	for part: Node in parts:
		if part is CollisionShape3D:
			part.position *= to
			(part.shape as BoxShape3D).size *= to

# Hold the rig's pose for a few ticks so a hit lands. The machine keeps moving
# and thinking underneath, so this cannot stun it or change a recording.
func freeze(ticks: int) -> void:
	if hp <= 0:
		return
	if _pose_parts.is_empty():
		_pose_parts.append(shell)
		for part: Node3D in shell.find_children("*", "Node3D", true, false):
			# Bones carry their attachments, so hold the bones instead.
			# Skeleton3D also manages an internal PhysicalBoneSimulator3D child
			# that it frees and recreates when leaving and re-entering the tree.
			if part is Skeleton3D:
				_skeletons.append(part)
			if not part is BoneAttachment3D and not part is PhysicalBoneSimulator3D:
				_pose_parts.append(part)
	if _frozen == 0:
		_held = _pose_now()
		_live = _held.duplicate()
	_frozen = maxi(_frozen, ticks)

func _pose_now() -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	for part in _pose_parts:
		pose.append(part.transform)
	for rig in _skeletons:
		for bone in rig.get_bone_count():
			pose.append(rig.get_bone_pose(bone))
	return pose

func _set_pose(pose: Array[Transform3D]) -> void:
	for i in _pose_parts.size():
		_pose_parts[i].transform = pose[i]
	var next := _pose_parts.size()
	for rig in _skeletons:
		for bone in rig.get_bone_count():
			rig.set_bone_pose(bone, pose[next])
			next += 1

func _thaw() -> void:
	if _frozen > 0:
		_set_pose(_live)

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	_thaw()
	_show_ward()
	_fade_statuses(dt)
	_anim_tick += 1
	if arriving > 0.0:
		elapsed += dt
		_advance_arrival(dt, fx)
	elif puppet:
		elapsed += dt
		update_flash(dt)
		if feed and hp > 0:
			feed.advance(dt)
	else:
		if fx:
			fx.audio.shared = true
		_advance(dt, players, fx, peaceful)
		if fx:
			fx.audio.shared = false
	if not is_fodder and _rig and hp > 0:
		if agent and not puppet:
			_tall = lerpf(_tall, _tall_goal, 1.0 - exp(-15.0 * dt))
			shell.scale = Vector3(size, size * _tall, size)
		if _anim_tick % 2 == 0 or _frozen > 0 or _anim_tick == 1:
			_rig.live(dt if (_frozen > 0 or _anim_tick == 1) else dt * 2.0, self, threat_urgent, flying or is_on_floor())
	if _frozen > 0:
		_frozen -= 1
		if _frozen > 0 and hp > 0:
			_live = _pose_now()
			_set_pose(_held)

func _advance(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	if hp == 0:
		return
	elapsed += dt
	update_flash(dt)
	if peaceful or dormant:
		return
	_stagger_rest = maxf(0.0, _stagger_rest - dt)
	if _shove.length_squared() > 0.04:
		move_and_collide(_shove * dt)
		_shove *= exp(-9.0 * dt)
	if seized > 0.0:
		return
	if _stagger > 0.0:
		_stagger -= dt
		if not flying and not is_on_floor():
			velocity.y -= 24.0 * dt
			move_scaled()
		return
	var victim := current_target if threat_urgent and is_instance_valid(current_target) and current_target.health > 0 else pick_target(players)
	if not victim:
		return
	awake = true
	if slow_left <= 0.0:
		think(dt, victim, fx)
		return
	think(dt * (1.0 - slowed), victim, fx)

func move_scaled() -> bool:
	if slow_left <= 0.0:
		return move_and_slide()
	var factor := maxf(0.01, 1.0 - slowed)
	velocity *= factor
	var collided := move_and_slide()
	velocity /= factor
	return collided

func stand_down() -> void:
	velocity = Vector3.ZERO
	threat_label = ""
	threat_urgent = false
	_chase_tick = -1
	if director:
		director.release_token(self)
	_stand_down()

# --- Virtual hooks -------------------------------------------------------

# Create collision hulls on self, the weak-spot hull on core, and meshes
# under shell. Append flashable meshes to _flash_parts / _core_parts and
# set base_hp and marker_height.
func _build() -> void:
	pass

# Return every state, timer and telegraph to its spawn condition.
func _reset_state() -> void:
	pass

# One fixed 120 Hz step of AI against the chosen victim.
func think(_dt: float, _victim: Walker, _fx: Effects) -> void:
	pass

# Cancel telegraphs and committed attacks when the player leaves combat.
func _stand_down() -> void:
	pass

# Hide telegraph meshes that live outside the hidden body.
func _on_defeated() -> void:
	pass

# Optional compact telegraph bytes synced to guests when active.
func net_telegraph() -> PackedByteArray:
	return PackedByteArray()

func apply_net_telegraph(_data: PackedByteArray) -> void:
	pass

# Lightweight procedural animation run locally on guest puppets.
func animate_puppet(_dt: float) -> void:
	pass
