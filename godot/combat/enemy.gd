extends "res://combat/target.gd"

# Shared base for every enemy in combat/enemy_catalog.gd. Subclasses override the
# virtual hooks at the bottom (_build, _reset_state, think, _stand_down,
# _on_defeated) and keep every timer inside think(), which runs at 120 Hz.
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const EncounterDirector = preload("res://combat/director.gd")
const Hazards = preload("res://combat/hazards.gd")
const GRAVITY := 28.0

# A hit worth this share of full health stops the machine for a moment.
const STAGGER_SHARE := 0.20
const STAGGER_TIME := 0.17
const STAGGER_REST := 1.1
const PUSH_SPEED := 24.0

signal incoming(victim: Walker, amount: int)
# An Agent crossed half health.
signal enraged_changed

# Set by the enemy catalog.
var archetype := ""
var flying := false
var agent := false
# Attacks an Agent has gained from the ones that fell before it.
var gains := 0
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
# Salvage this enemy drops during a run, by ID.
var cargo := ""
# Loitering enemies also chase players who stay in the air.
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
var _torso: CollisionShape3D
var _tagged := false
var _shove := Vector3.ZERO
var _last_push := Vector3.ZERO
var _stagger := 0.0
var _stagger_rest := 0.0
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

# Build the body once, then reset into the arena. Call after add_child().
func spawn(at: Vector3, profile: DifficultyProfile, encounter: EncounterDirector, pool: Hazards,
		bounds: AABB, cover: Array[AABB] = []) -> void:
	_assemble(at)
	director = encounter
	hazards = pool
	arena_bounds = bounds
	obstacles = cover
	_build()
	apply_difficulty(profile if profile else DifficultyProfile.for_tier(0))
	reset()

func apply_difficulty(profile: DifficultyProfile) -> void:
	difficulty = profile
	maximum = roundi(base_hp * profile.hp_scale)
	hp = mini(hp, maximum) if hp > 0 else maximum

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
	gains = 0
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

func damage(amount: int) -> bool:
	if hp <= 0:
		return false
	awake = true
	dormant = false
	hp = maxi(0, hp - amount)
	_damage_log.append(Vector2(elapsed, amount))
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
		for part in _flash_parts + _core_parts:
			part.material_overlay = null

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

# Hold the rig's pose for a few ticks so a hit lands. The machine keeps moving
# and thinking underneath, so this cannot stun it or change a recording.
func freeze(ticks: int) -> void:
	if hp <= 0:
		return
	if _pose_parts.is_empty():
		_pose_parts.append(shell)
		for part: Node3D in shell.find_children("*", "Node3D", true, false):
			# Bones carry their attachments, so hold the bones instead.
			if part is Skeleton3D:
				_skeletons.append(part)
			if not part is BoneAttachment3D:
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
	_advance(dt, players, fx, peaceful)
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
	if _stagger > 0.0:
		_stagger -= dt
		return
	var victim := pick_target(players)
	if not victim:
		return
	awake = true
	think(dt, victim, fx)

func stand_down() -> void:
	velocity = Vector3.ZERO
	threat_label = ""
	threat_urgent = false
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
