extends "res://combat/target.gd"

# Shared base for the Strider, Kestrel and Warden. Subclasses override the
# virtual hooks at the bottom (_build, _reset_state, think, _stand_down,
# _on_defeated) and keep every timer inside think(), which runs at 120 Hz.
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const EncounterDirector = preload("res://combat/director.gd")
const Hazards = preload("res://combat/hazards.gd")
const GRAVITY := 28.0

var archetype := ""
var base_hp := 1000
var difficulty: DifficultyProfile
var director: EncounterDirector
var hazards: Hazards
var arena_bounds := AABB(Vector3(-20, 0, -60), Vector3(40, 32, 60))
var marker_height := 3.2
var is_fodder := false
# Salvage this enemy drops during a run, by ID.
var cargo := ""
# Wave Arena enemies also chase players who stay in the air.
var hunts_air := false
var threat_label := ""
var threat_urgent := false
var volley_pool: Node3D = null
var current_target: Walker
var _flash_parts: Array[MeshInstance3D] = []
var _core_parts: Array[MeshInstance3D] = []
var _damage_log: Array[Vector2] = []

# Build the body once, then reset into the arena. Call after add_child().
func spawn(at: Vector3, profile: DifficultyProfile, encounter: EncounterDirector, pool: Hazards,
		bounds: AABB, cover: Array[AABB] = []) -> void:
	kind = Kind.ENEMY
	home = at
	director = encounter
	hazards = pool
	arena_bounds = bounds
	obstacles = cover
	_flash_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_paint.albedo_color = Color(1., .53, .26, .49)
	_flash_paint.emission_enabled = true
	_flash_paint.emission = Color("ff7c35")
	collision_mask = 1
	add_child(shell)
	add_child(core)
	core.collision_mask = 0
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
	hp = maxi(0, hp - amount)
	_damage_log.append(Vector2(elapsed, amount))
	if hp > 0:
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

func damage_in_last(seconds: float) -> int:
	var total := 0
	for entry in _damage_log:
		if elapsed - entry.x <= seconds:
			total += int(entry.y)
	return total

func hit_zone(hit: Dictionary, _from: Vector3) -> int:
	if hit.get("collider") is Area3D:
		return Zone.CORE
	return Zone.BODY

func present_hit(weak: bool, lethal: bool, fx: Effects) -> void:
	fx.audio.spatial("armor", position, -17, &"Impacts")
	_flash = 0.065
	var parts := _core_parts if weak else _flash_parts
	for part in parts:
		part.material_overlay = Kit.material(Kit.WHITE, 2.0) if weak else _flash_paint
	if lethal:
		fx.audio.spatial("breakup", position, -11)
		fx.burst(position + Vector3.UP * marker_height * 0.5, Vector3.ZERO, Kit.GOLD, 35)

func update_flash(dt: float) -> void:
	if _flash <= 0:
		return
	_flash -= dt
	if _flash <= 0:
		for part in _flash_parts + _core_parts:
			part.material_overlay = null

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
	return point

# Distance along a flat direction before leaving the arena or meeting cover.
func clear_run(direction: Vector3, limit: float, inset := 1.5) -> float:
	var low := arena_bounds.position
	var high := arena_bounds.end
	if absf(direction.x) > 0.001:
		limit = minf(limit, ((high.x - inset if direction.x > 0 else low.x + inset) - position.x) / direction.x)
	if absf(direction.z) > 0.001:
		limit = minf(limit, ((high.z - inset if direction.z > 0 else low.z + inset) - position.z) / direction.z)
	var start := position.slide(Vector3.UP)
	for obstacle in obstacles:
		var hit: Variant = obstacle.intersects_segment(start, start + direction * limit)
		if hit != null:
			limit = minf(limit, start.distance_to(hit) - 0.6)
	return maxf(0.0, limit)

func tick(dt: float, players: Array[Walker], _tune: Setup, fx: Effects, peaceful: bool) -> void:
	if hp == 0:
		return
	elapsed += dt
	update_flash(dt)
	if peaceful:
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

func cancel_warning() -> void:
	pass

# --- Virtual hooks -------------------------------------------------------

# Create collision hulls on self, the weak-spot hull on core, and meshes
# under shell. Append flashable meshes to _flash_parts / _core_parts and
# set archetype, base_hp and marker_height.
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
