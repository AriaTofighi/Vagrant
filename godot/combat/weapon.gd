extends RefCounted

const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
const Target = preload("res://combat/target.gd")
const COVER := 1
const MASK := COVER | 2 | 4
const SHOT_RANGE := 320.0
enum Kind { CARBINE, SHOTGUN }
const CYCLE := 0.72
const SPREAD := 0.02968 # Tangent of the 1.7 degree half angle.
const PELLET_DAMAGE := 10
const CAPACITY: Array[int] = [30, 6]
const MAG_TIME := 1.6
const SHELL_TIME := .52
const TILT_TIME := .20
const FINISH_TIME := .68

class Impact:
	var origin: Vector3
	var point: Vector3
	var normal: Vector3
	var hit: bool
	var aimed_at: Target
	var victim: Target
	var weak: bool

class Damage:
	var amount := 0
	var weak := false
	var lethal := false

# One sequence, cooldown and damage application per victim, even for a spread.
class Shot:
	var shooter_id: int
	var sequence: int
	var barrel_clear: bool
	var impacts: Array[Impact] = []
	var hits: Dictionary[Target, Damage] = {}

var kind := Kind.CARBINE
var _magazines: Array[int] = CAPACITY.duplicate()
var ammo: int:
	get: return _magazines[kind]
var capacity: int:
	get: return CAPACITY[kind]
var _reload_queued := false
var _fire_after_reload := false
var _next_insert := 0.0
var _spin_start := INF
var reload_time := 0.0
var reload_duration := 0.0
var reloading: bool:
	get: return reload_duration > 0.0
var reload_progress: float:
	get: return reload_time / reload_duration if reloading else 0.0
var finishing: bool:
	get: return reload_time + .000001 >= _spin_start
var loading_duration: float:
	get: return minf(reload_duration, _spin_start + TILT_TIME)
var shots := 0
var mismatches := 0
var hit_time := 0.0
var weak := false
var lethal := false
var cooldown := 0.0
var focus: Target
var last_damage := 0
var damage_time := 0.0

func equip(next: Kind) -> void:
	kind = next
	_reload_queued = false
	_fire_after_reload = false
	_spin_start = INF
	reload_time = 0.0
	reload_duration = 0.0
	hit_time = 0.0
	damage_time = 0.0
	cooldown = 0.0

func reset() -> void:
	_magazines = CAPACITY.duplicate()
	equip(Kind.CARBINE)
	shots = 0
	mismatches = 0
	focus = null

# Queue a tap during recoil or the lever cycle. Loaded shells stay in the
# tube if the player interrupts with Fire or changes weapons.
func advance_reload(cmd: Command, dt: float) -> void:
	if not reloading:
		if ammo < capacity and (cmd.reload_pressed or ammo == 0):
			_reload_queued = true
		if not _reload_queued or cooldown > .000001:
			return
		_reload_queued = false
		if kind == Kind.SHOTGUN:
			_spin_start = TILT_TIME + (capacity - ammo) * SHELL_TIME
			reload_duration = _spin_start + FINISH_TIME
			_next_insert = TILT_TIME + .72 * SHELL_TIME
		else:
			reload_duration = MAG_TIME
			_next_insert = MAG_TIME * .72
	reload_time += dt
	if reload_time >= _next_insert and ammo < capacity and not _fire_after_reload:
		_magazines[kind] = capacity if kind == Kind.CARBINE else ammo + 1
		_next_insert += SHELL_TIME
	if kind == Kind.SHOTGUN and cmd.fire and ammo > 0 and not _fire_after_reload:
		# A tap during the spin fires on the catch. Earlier taps skip the spin.
		if not finishing:
			_spin_start = INF
			reload_duration = reload_time + TILT_TIME
		_fire_after_reload = true
	if reload_time + .000001 >= reload_duration:
		_spin_start = INF
		reload_time = 0.0
		reload_duration = 0.0

func target_of(hit: Dictionary) -> Target:
	if hit.is_empty():
		return null
	var object: Node = hit.collider
	if object is Area3D:
		object = object.get_parent()
	return object as Target

func trace(space: PhysicsDirectSpaceState3D, eye: Vector3, view: Transform3D, offset: Vector2) -> Impact:
	# Each pellet has a fixed position in the sight, independent of the center hit.
	# Skip the part of the camera ray behind the player's eyes.
	var direction := view.basis * Vector3(offset.x, offset.y, -1.0)
	var depth := maxf(0.0, (view.origin - eye).dot(view.basis.z))
	var start := view.origin + direction * depth
	var end := view.origin + direction.normalized() * SHOT_RANGE
	var hit := Kit.ray(space, start, end, MASK)
	var impact := Impact.new()
	impact.aimed_at = target_of(hit)
	impact.point = hit.get("position", end)
	# The eye check can veto damage through cover, never redirect a shot.
	# In particular, a view ray that clears a ledge must stay a miss.
	if impact.aimed_at and not eye.is_equal_approx(view.origin) and not eye.is_equal_approx(impact.point):
		if not Kit.ray(space, eye, impact.point, COVER).is_empty():
			return impact
	impact.hit = not hit.is_empty()
	impact.normal = hit.get("normal", Vector3.ZERO)
	impact.victim = impact.aimed_at
	impact.weak = hit.get("collider") is Area3D
	return impact

func record(shot: Shot, impact: Impact, damage: int, multiplier: int) -> void:
	shot.impacts.append(impact)
	if not impact.victim:
		return
	if not shot.hits.has(impact.victim):
		shot.hits[impact.victim] = Damage.new()
	var total := shot.hits[impact.victim]
	total.amount += damage * (multiplier if impact.weak else 1)
	total.weak = total.weak or impact.weak

func spread(shot: Shot, eye: Vector3, view: Transform3D, space: PhysicsDirectSpaceState3D, tune: Setup) -> void:
	for ring: int in [1, 2]:
		var count := ring * 4
		for i in count:
			var angle := TAU * i / count + (PI / 8.0 if ring == 2 else 0.0)
			var offset := Vector2.from_angle(angle) * SPREAD * ring * 0.5
			record(shot, trace(space, eye, view, offset), PELLET_DAMAGE, tune.weak_multiplier)

func apply_damage(shot: Shot) -> void:
	if shot.hits.is_empty():
		return
	weak = false
	lethal = false
	last_damage = 0
	for victim: Target in shot.hits:
		var total := shot.hits[victim]
		total.lethal = victim.damage(total.amount)
		lethal = lethal or total.lethal
		weak = weak or total.weak
		last_damage += total.amount
	hit_time = 0.105
	damage_time = 0.55

func tick(dt: float, cmd: Command, shooter_id: int, eye: Vector3, view: Transform3D, muzzle: Vector3,
		space: PhysicsDirectSpaceState3D, tune: Setup) -> Shot:
	hit_time = maxf(0, hit_time - dt)
	damage_time = maxf(0, damage_time - dt)
	# Fire on the leading edge of a tick. Preserve sub-tick overshoot on bursts.
	var ready_to_fire := cooldown <= 0.000001
	cooldown -= dt
	var center := trace(space, eye, view, Vector2.ZERO)
	focus = center.aimed_at
	if reloading or ammo == 0 or not (cmd.fire or _fire_after_reload):
		cooldown = maxf(cooldown, 0.0)
		return null
	if not ready_to_fire:
		return null
	_fire_after_reload = false
	cooldown += CYCLE if kind == Kind.SHOTGUN else 1.0 / tune.rate
	_magazines[kind] -= 1
	shots += 1
	var shot := Shot.new()
	shot.shooter_id = shooter_id
	shot.sequence = cmd.sequence
	var damage := PELLET_DAMAGE if kind == Kind.SHOTGUN else tune.damage
	record(shot, center, damage, tune.weak_multiplier)
	if focus != null and center.victim != focus:
		mismatches += 1
	if kind == Kind.SHOTGUN:
		spread(shot, eye, view, space, tune)
	# A close center hit must not move the other tracers away from the barrel.
	var clear_path := Kit.ray(space, eye, muzzle, MASK).is_empty()
	for impact in shot.impacts:
		var travel := impact.point - muzzle
		var forward := travel.dot(-view.basis.z) > 0.0 and travel.dot(impact.point - eye) > 0.0
		impact.origin = muzzle if clear_path and forward else eye
	shot.barrel_clear = center.origin == muzzle
	return shot
