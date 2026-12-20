extends RefCounted

const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
const Target = preload("res://combat/target.gd")
const COVER := 1
const MASK := COVER | 2 | 4
const SHOT_RANGE := 320.0
enum Kind { CARBINE, SHOTGUN }
enum Action { READY, SWITCHING, CYCLING, MAGAZINE, INSERTING, CHAMBERING }
enum Cue { EQUIP, MAG_OUT, MAG_IN, BOLT, SHELL, LEVER_OPEN, LEVER_CLOSE }
const BOLT_OPEN := .36
const BOLT_CLOSED := .67
const CYCLE := 0.72
const SPREAD := 0.02968 # Tangent of the 1.7 degree half angle.
const PELLET_DAMAGE := 10
const CAPACITY: Array[int] = [30, 6]
const MAG_TIME := 1.6
const SHELL_TIME := .52
const TILT_TIME := .20
const FINISH_TIME := .68
const FIRE_BUFFER := .125
const SWITCH_TIME := .20

class Impact:
	var origin: Vector3
	var point: Vector3
	var normal: Vector3
	var hit: bool
	var aimed_at: Target
	var victim: Target
	var weak: bool
	var damage := 0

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
var action := Action.READY
var cues: Array[Cue] = []
var _magazines: Array[int] = CAPACITY.duplicate()
var ammo: int:
	get: return _magazines[kind]
var capacity: int:
	get: return CAPACITY[kind]
var _reload_queued := false
var _pending_shot := false
var _needs_chamber := false
var _chamber_elapsed := 0.0
var _next_insert := 0.0
var reload_time := 0.0
var reload_duration := 0.0
var reloading: bool:
	get: return action == Action.MAGAZINE or action == Action.INSERTING or action == Action.CHAMBERING
var reload_progress: float:
	get: return reload_time / reload_duration if reloading else 0.0
var loading_duration: float:
	get:
		if kind == Kind.SHOTGUN and _needs_chamber and reloading:
			return reload_duration - FINISH_TIME + TILT_TIME
		return reload_duration
var lever_progress: float:
	get:
		if action == Action.CHAMBERING:
			return 1.0 - (reload_duration - reload_time) / FINISH_TIME
		return 1.0 - clampf(cooldown / CYCLE, 0.0, 1.0)
var shots := 0
var mismatches := 0
var hit_time := 0.0
var weak := false
var lethal := false
var _cooldowns: Array[float] = [0.0, 0.0]
var cooldown: float:
	get: return _cooldowns[kind]
var switch_left := 0.0
var switching: bool:
	get: return action == Action.SWITCHING
var obstructed := false
var focus: Target
var last_damage := 0
var damage_time := 0.0

func clear_requests() -> void:
	_reload_queued = false
	_pending_shot = false

func wants_fire(cmd: Command) -> bool:
	return cmd.fire or _pending_shot

func _end_reload() -> void:
	action = Action.READY
	reload_time = 0.0
	reload_duration = 0.0
	_next_insert = 0.0

func _equip(next: Kind) -> void:
	if action == Action.CHAMBERING:
		_chamber_elapsed = clampf(reload_time - (reload_duration - FINISH_TIME), 0.0, FINISH_TIME)
	_end_reload()
	kind = next
	clear_requests()
	hit_time = 0.0
	damage_time = 0.0
	obstructed = false
	focus = null

func reset() -> void:
	cues.clear()
	_magazines = CAPACITY.duplicate()
	_equip(Kind.CARBINE)
	switch_left = 0.0
	_cooldowns.fill(0.0)
	_needs_chamber = false
	_chamber_elapsed = 0.0
	shots = 0
	mismatches = 0

# Manual selection wins over a pad entered on the same tick.
func _select_weapon(cmd: Command, entered_pad: int, dt: float) -> void:
	var next := kind
	if cmd.weapon_slot > 0:
		next = Kind.CARBINE if cmd.weapon_slot == 1 else Kind.SHOTGUN
	elif cmd.weapon_steps == 0 and entered_pad >= 0:
		next = Kind.CARBINE if entered_pad == Kind.CARBINE else Kind.SHOTGUN
	if absi(cmd.weapon_steps) % 2 == 1:
		next = Kind.SHOTGUN if next == Kind.CARBINE else Kind.CARBINE
	if next != kind:
		_equip(next)
		action = Action.SWITCHING
		switch_left = SWITCH_TIME
		cues.append(Cue.EQUIP)
	elif switching:
		switch_left = maxf(0.0, switch_left - dt)
		if switch_left <= .000001:
			switch_left = 0.0
			action = Action.CYCLING if kind == Kind.SHOTGUN and cooldown > .000001 else Action.READY

# Update before posing the muzzle. The shot and both fire clocks advance in tick().
func advance_action(cmd: Command, entered_pad: int, dt: float) -> void:
	cues.clear()
	_select_weapon(cmd, entered_pad, dt)
	if kind == Kind.SHOTGUN and cmd.fire_pressed and ammo > 0 and cooldown > 0.0 and maxf(cooldown, switch_left) <= FIRE_BUFFER:
		_pending_shot = true
	if not reloading and ammo < capacity and (cmd.reload_pressed or ammo == 0):
		_reload_queued = true
	var resume_chamber := kind == Kind.SHOTGUN and _needs_chamber and ammo > 0
	if action == Action.READY and cooldown <= .000001 and (_reload_queued or resume_chamber):
		_begin_reload(resume_chamber)
	if reloading:
		_advance_reload(cmd, dt)
	# A lever cycle can still be in progress when switching back to the shotgun.
	if kind == Kind.SHOTGUN:
		if action == Action.CHAMBERING:
			_lever_cues(reload_time - (reload_duration - FINISH_TIME), FINISH_TIME, dt)
		elif cooldown > 0.0:
			_lever_cues(CYCLE - cooldown, CYCLE, dt)

func _begin_reload(resume_chamber: bool) -> void:
	_reload_queued = false
	if resume_chamber:
		# Switching preserves each inserted shell and any completed lever travel.
		action = Action.CHAMBERING
		reload_duration = FINISH_TIME
		reload_time = _chamber_elapsed
	elif kind == Kind.SHOTGUN:
		action = Action.INSERTING
		var loaded_at := TILT_TIME + (capacity - ammo) * SHELL_TIME
		reload_duration = loaded_at + (FINISH_TIME if _needs_chamber else TILT_TIME)
		_next_insert = TILT_TIME + .72 * SHELL_TIME
	else:
		action = Action.MAGAZINE
		reload_duration = MAG_TIME

func _advance_reload(cmd: Command, dt: float) -> void:
	var before := reload_progress
	reload_time += dt
	match action:
		Action.MAGAZINE:
			if before < .24 and reload_progress >= .24:
				cues.append(Cue.MAG_OUT)
			if before < .72 and reload_progress >= .72:
				_magazines[kind] = capacity
				cues.append(Cue.MAG_IN)
			if before < .86 and reload_progress >= .86:
				cues.append(Cue.BOLT)
		Action.INSERTING:
			if reload_time >= _next_insert and ammo < capacity:
				_magazines[kind] += 1
				_next_insert += SHELL_TIME
				cues.append(Cue.SHELL)
			# A press on the insertion tick can use the newly credited shell.
			if ammo > 0 and cmd.fire:
				_pending_shot = true
			if _pending_shot and not _needs_chamber:
				_end_reload()
				return
			if _needs_chamber and (_pending_shot or reload_time + .000001 >= reload_duration - FINISH_TIME):
				action = Action.CHAMBERING
				reload_duration = minf(reload_duration, reload_time + FINISH_TIME)
		Action.CHAMBERING:
			_pending_shot = _pending_shot or cmd.fire
	if reload_time + .000001 >= reload_duration:
		if action == Action.CHAMBERING:
			_needs_chamber = false
			_chamber_elapsed = 0.0
		_end_reload()

func _lever_cues(elapsed: float, duration: float, dt: float) -> void:
	# Start each sound just before the bolt reaches the stop.
	var opening := duration * BOLT_OPEN - .11
	var closing := duration * BOLT_CLOSED - .09
	if elapsed >= opening and elapsed - dt < opening:
		cues.append(Cue.LEVER_OPEN)
	if elapsed >= closing and elapsed - dt < closing:
		cues.append(Cue.LEVER_CLOSE)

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
		var cover := Kit.ray(space, eye, impact.point, COVER)
		if not cover.is_empty():
			impact.point = cover.position
			impact.normal = cover.normal
			impact.hit = true
			impact.weak = false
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
	impact.damage = damage * (multiplier if impact.weak else 1)
	total.amount += impact.damage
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
	var ready_to_fire := action == Action.READY and cooldown <= 0.000001
	for slot in _cooldowns.size():
		_cooldowns[slot] -= dt
		if slot != kind:
			_cooldowns[slot] = maxf(0.0, _cooldowns[slot])
	if action == Action.CYCLING and cooldown <= .000001:
		action = Action.READY
	var center := trace(space, eye, view, Vector2.ZERO)
	focus = center.aimed_at
	obstructed = focus != null and center.victim == null
	if switching or reloading or ammo == 0 or not wants_fire(cmd):
		_cooldowns[kind] = maxf(cooldown, 0.0)
		return null
	if not ready_to_fire:
		return null
	_pending_shot = false
	_cooldowns[kind] += CYCLE if kind == Kind.SHOTGUN else 1.0 / tune.rate
	_magazines[kind] -= 1
	if kind == Kind.SHOTGUN:
		action = Action.CYCLING
		_needs_chamber = ammo == 0
	shots += 1
	var shot := Shot.new()
	shot.shooter_id = shooter_id
	shot.sequence = cmd.sequence
	var damage := PELLET_DAMAGE if kind == Kind.SHOTGUN else tune.damage
	record(shot, center, damage, tune.weak_multiplier)
	if obstructed:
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
