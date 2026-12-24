extends RefCounted

const Catalogue = preload("res://run/catalogue.gd")
const Kit = preload("res://art/kit.gd")
const Setup = preload("res://tuning/setup.gd")
const Command = preload("res://player/command.gd")
const Target = preload("res://combat/target.gd")
const COVER := 1
const MASK := COVER | 2 | 4
const SHOT_RANGE := 320.0
enum Kind { CARBINE, SHOTGUN, LOCATOR, BLASTER }
const NAMES: Array[String] = ["Carbine", "Shotgun", "Locator", "Blaster"]
enum Zone { BODY, ARMOR, CORE }
const ZONE_NAMES := ["body", "armor", "core"]
enum Action { READY, SWITCHING, CYCLING, MAGAZINE, INSERTING, CHAMBERING }
enum Cue { EQUIP, MAG_OUT, MAG_IN, BOLT, SHELL, LEVER_OPEN, LEVER_CLOSE }
const BOLT_OPEN := .36
const BOLT_CLOSED := .67
const CYCLE := 0.72
const SPREAD := tan(deg_to_rad(4.0))
const PELLET_DAMAGE := 26
const FULL_RANGE := 15.0
const FAR_RANGE := 32.0
const FAR_SCALE := .20
# The carbine rewards careful aim: its core hits gain this on top of the core multiplier.
const CARBINE_PRECISION := 1.25
# Loitering weakens carbine fire from beyond the shotgun's reach. Free Practice keeps it flat.
const CARBINE_FULL_RANGE := 38.0
const CARBINE_FAR_RANGE := 72.0
const CARBINE_FAR_SCALE := .40
# The Locator trades damage for darts that steer themselves. See combat/rounds.gd.
const LOCATOR_DAMAGE := 20.0
const LOCATOR_SPEED := 95.0
const LOCATOR_RATE := 12.0
const LOCATOR_FULL_RANGE := 40.0
const LOCATOR_FAR_RANGE := 70.0
const FAR_LOCATOR := .40
# The Blaster hits everything near the burst, down to this share at the edge.
const BLASTER_DAMAGE := 110.0
const BLASTER_SPEED := 85.0
const BLASTER_CYCLE := .62
const BLAST_RADIUS := 5.0
const BLAST_EDGE := .30
# What an evolution turns a gun into. Each belongs to one gun.
enum Form { NONE, RAIL, RUNAWAY, SLUG, DOUBLE, SWARM, PARTY_LINE, SINKHOLE, BREAK_CLAUSE }
const SLUG_DAMAGE := Catalogue.DATA["final_demand"].stats.damage[0]
const SLUG_REACH := Catalogue.DATA["final_demand"].stats.range_m[0] / FULL_RANGE
const MAX_PIERCED := 8
const CAPACITY: Array[int] = [30, 8, 40, 8]
const MAG_TIME := 1.25
const SHELL_TIME := .36
const TILT_TIME := .20
const FINISH_TIME := .58
const FIRE_BUFFER := .125
const SWITCH_TIME := .20

class Impact:
	var origin: Vector3
	var point: Vector3
	var normal: Vector3
	var hit: bool
	var aimed_at: Target
	var victim: Target
	var zone := Zone.BODY
	var weak: bool:
		get: return zone == Zone.CORE
	var damage := 0.0

class Damage:
	var raw := 0.0
	var amount: int:
		get: return roundi(raw)
	var counts: Array[int] = [0, 0, 0]
	var weak: bool:
		get: return counts[Zone.CORE] > 0
	var lethal := false

# One sequence, cooldown and damage application per victim, even for a spread.
class Shot:
	var shooter_id: int
	var sequence: int
	var barrel_clear: bool
	var impacts: Array[Impact] = []
	var hits: Dictionary[Target, Damage] = {}
	var kind := Kind.CARBINE
	# Every shot takes time to arrive. It keeps the bonuses it left with.
	var number := 0
	var base := 0.0
	var scale := 1.0
	var reach := 1.0
	var fades := false # Loitering's carbine falloff.
	# Where the shooter's eyes were, and where the sight line starts beside them.
	var eye := Vector3.ZERO
	var sight := Vector3.ZERO
	# Part of this shot has already hit an enemy. Count it once.
	var follow_up := false
	var weak_multiplier := 1.0
	var front_multiplier := 1.0
	var heading := Vector3.ZERO
	var form := Form.NONE
	# How much bigger a blast gets at the end of a long flight.
	var growth := 0.0
	var turn_scale := 1.0
	var blast_scale := 1.0
	# A trick loaded this shot, or it goes off when it hits.
	var hot := false
	var explosive := false
	var last_call := false

	func add(impact: Impact, amount: float) -> void:
		if not hits.has(impact.victim):
			hits[impact.victim] = Damage.new()
		impact.damage = amount
		hits[impact.victim].counts[impact.zone] += 1
		hits[impact.victim].raw += amount

	# A fresh record for what arrives, with the bonuses of the shot that left.
	func landing() -> Shot:
		var shot := Shot.new()
		for property: String in ["shooter_id", "sequence", "kind", "number", "base", "scale", "reach", "fades",
				"weak_multiplier", "front_multiplier", "heading", "form", "growth", "turn_scale", "blast_scale", "hot", "explosive", "last_call", "eye", "sight"]:
			shot.set(property, get(property))
		return shot

	# Settle one bullet or pellet.
	func strike(impact: Impact) -> void:
		impacts.append(impact)
		if not impact.victim:
			return
		var amount := base
		var distance := eye.distance_to(impact.point)
		if kind == Kind.SHOTGUN:
			var far := reach * (SLUG_REACH if form == Form.SLUG else 1.0)
			amount = (SLUG_DAMAGE if form == Form.SLUG else PELLET_DAMAGE) \
				* lerpf(1.0, FAR_SCALE, smoothstep(FULL_RANGE * far, FAR_RANGE * far, distance))
		elif fades:
			amount *= lerpf(1.0, CARBINE_FAR_SCALE, smoothstep(CARBINE_FULL_RANGE, CARBINE_FAR_RANGE, distance))
		amount *= scale
		match impact.zone:
			Zone.CORE:
				amount *= weak_multiplier
				if kind == Kind.CARBINE:
					amount *= CARBINE_PRECISION
			Zone.ARMOR:
				amount *= front_multiplier
		add(impact, amount)

var kind := Kind.CARBINE
var action := Action.READY
var cues: Array[Cue] = []
# A run build can enlarge the magazines and speed up firing or handling.
var capacities: Array[int] = CAPACITY.duplicate()
var haste := 1.0
var handling := 1.0
var damage_scale := 1.0
var carbine_falloff := false
# Set by a run's gun upgrades. cadence stretches the gap between shots, power
# scales each one, and cost is the rounds a shot uses.
var form := Form.NONE
var cadence := 1.0
var power := 1.0
var cost := 1
# Shots use no ammunition for now.
var free := false
var growth := 0.0
var choke := 1.0
var reach := 1.0
# A run keeps the weapon it started with.
var locked := false
var _magazines: Array[int] = CAPACITY.duplicate()
var unlimited := false:
	set(enabled):
		unlimited = enabled
		if enabled:
			_magazines = capacities.duplicate()
			if reloading:
				_end_reload()
			_needs_chamber = false
			_chamber_elapsed = 0.0
var shells: int:
	get: return _magazines[Kind.SHOTGUN]
var ammo: int:
	get: return _magazines[kind]
var capacity: int:
	get: return capacities[kind]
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
var armored := false
var sight_spread := 0.0
var lethal := false
var _cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0]
var cooldown: float:
	get: return _cooldowns[kind]
var switch_left := 0.0
var switching: bool:
	get: return action == Action.SWITCHING
var obstructed := false
var focus: Target
var last_damage := 0
var damage_time := 0.0

# Guns with a long gap between shots remember a press made just too early.
var slow: bool:
	get: return kind == Kind.SHOTGUN or kind == Kind.BLASTER

func interval(tune: Setup) -> float:
	match kind:
		Kind.SHOTGUN: return CYCLE * cadence
		Kind.LOCATOR: return cadence / LOCATOR_RATE
		Kind.BLASTER: return BLASTER_CYCLE * cadence
	return cadence / tune.rate

func set_form(next := Form.NONE) -> void:
	form = next
	cadence = 1.0
	power = 1.0
	cost = 1
	match form:
		Form.RAIL:
			cadence = Catalogue.value("rail_order", "cadence")
			power = Catalogue.value("rail_order", "power")
			cost = 3
		Form.DOUBLE:
			cadence = Catalogue.value("both_barrels", "cadence")
			power = Catalogue.value("both_barrels", "power")
			cost = 2
		Form.SWARM: power = 1.0 + Catalogue.value("swarm", "damage_pct") / 100.0
		Form.SINKHOLE:
			cadence = Catalogue.value("sinkhole", "cadence")
			power = Catalogue.value("sinkhole", "power")

# Put rounds back without touching a reload in progress.
func refund(count: int) -> void:
	_magazines[kind] = mini(capacity, ammo + count)

func clear_requests() -> void:
	_reload_queued = false
	_pending_shot = false

func wants_fire(cmd: Command) -> bool:
	return cmd.fire or _pending_shot

# Put rounds straight into the current gun. A trick cancels any reload in
# progress and leaves the gun ready to fire. Returns the rounds added.
func load_rounds(fraction: float) -> int:
	var gained := mini(capacity - ammo, ceili(capacity * fraction))
	if gained <= 0:
		return 0
	_magazines[kind] += gained
	_reload_queued = false
	if reloading:
		_end_reload()
	if kind == Kind.SHOTGUN:
		_needs_chamber = false
		_chamber_elapsed = 0.0
	return gained

func enlarge(sizes: Array[int]) -> void:
	for slot in sizes.size():
		_magazines[slot] = clampi(_magazines[slot] + sizes[slot] - capacities[slot], 0, sizes[slot])
	capacities = sizes.duplicate()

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

func reset(initial: Kind = Kind.CARBINE) -> void:
	cues.clear()
	_magazines = capacities.duplicate()
	_equip(initial)
	switch_left = 0.0
	_cooldowns.fill(0.0)
	_needs_chamber = false
	_chamber_elapsed = 0.0
	shots = 0
	mismatches = 0

# Manual selection wins over a pad entered on the same tick.
func _select_weapon(cmd: Command, entered_pad: int, dt: float) -> void:
	if locked:
		return
	var next := kind
	if cmd.weapon_slot > 0:
		next = clampi(cmd.weapon_slot - 1, 0, Kind.size() - 1) as Kind
	elif cmd.weapon_steps == 0 and entered_pad >= 0:
		next = entered_pad as Kind
	next = posmod(next + cmd.weapon_steps, Kind.size()) as Kind
	if next != kind:
		_equip(next)
		action = Action.SWITCHING
		switch_left = SWITCH_TIME
		cues.append(Cue.EQUIP)
	elif switching:
		switch_left = maxf(0.0, switch_left - dt * handling)
		if switch_left <= .000001:
			switch_left = 0.0
			action = Action.CYCLING if kind == Kind.SHOTGUN and cooldown > .000001 else Action.READY

# Update before posing the muzzle. The shot and both fire clocks advance in tick().
func advance_action(cmd: Command, entered_pad: int, dt: float) -> void:
	cues.clear()
	_select_weapon(cmd, entered_pad, dt)
	if slow and cmd.fire_pressed and ammo > 0 and cooldown > 0.0 and maxf(cooldown, switch_left) <= FIRE_BUFFER:
		_pending_shot = true
	if not reloading and ammo < capacity and (cmd.reload_pressed or ammo == 0):
		_reload_queued = true
	var resume_chamber := kind == Kind.SHOTGUN and _needs_chamber and ammo > 0
	if action == Action.READY and cooldown <= .000001 and (_reload_queued or resume_chamber):
		_begin_reload(resume_chamber)
	if reloading:
		_advance_reload(cmd, dt * handling)
	# A lever cycle can still be in progress when switching back to the shotgun.
	if kind == Kind.SHOTGUN:
		if action == Action.CHAMBERING:
			_lever_cues(reload_time - (reload_duration - FINISH_TIME), FINISH_TIME, dt * handling)
		elif cooldown > 0.0:
			_lever_cues(CYCLE - cooldown, CYCLE, dt * haste)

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

static func target_of(hit: Dictionary) -> Target:
	if hit.is_empty():
		return null
	var object: Node = hit.collider
	if object is Area3D:
		object = object.get_parent()
	return object as Target

# Start the cone where the center ray crosses the plane through the eyes.
# Pulling the camera back must not widen a close shot or shorten its range.
static func sight_start(eye: Vector3, view: Transform3D) -> Vector3:
	return view.origin - view.basis.z * maxf(0.0, (view.origin - eye).dot(view.basis.z))

# What lies under one line of sight now. Bullets fly down the same line.
func trace(space: PhysicsDirectSpaceState3D, eye: Vector3, view: Transform3D, offset: Vector2) -> Impact:
	var direction := view.basis * Vector3(offset.x, offset.y, -1.0)
	var start := sight_start(eye, view)
	var end := start + direction.normalized() * SHOT_RANGE
	var hit := Kit.ray(space, start, end, MASK)
	var impact := Impact.new()
	impact.aimed_at = target_of(hit)
	impact.point = hit.get("position", end)
	# The eye check can veto damage through cover, never redirect a shot.
	# In particular, a view ray that clears a ledge must stay a miss.
	if impact.aimed_at and not eye.is_equal_approx(view.origin) and not eye.is_equal_approx(impact.point):
		var cover := Kit.ray(space, eye, impact.point, COVER)
		# A breakable block is its own cover. Hitting its face is not a miss.
		if not cover.is_empty() and target_of(cover) != impact.aimed_at:
			impact.point = cover.position
			impact.normal = cover.normal
			impact.hit = true
			return impact
	impact.hit = not hit.is_empty()
	impact.normal = hit.get("normal", Vector3.ZERO)
	impact.victim = impact.aimed_at
	if impact.victim:
		impact.zone = impact.victim.hit_zone(hit, eye) as Zone
	return impact

func spread(shot: Shot, eye: Vector3, view: Transform3D, space: PhysicsDirectSpaceState3D) -> void:
	for ring: int in [1, 2]:
		var count := ring * 4
		for i in count:
			var angle := TAU * i / count + (PI / 8.0 if ring == 2 else 0.0)
			var offset := Vector2.from_angle(angle) * SPREAD * choke * ring * 0.5
			shot.impacts.append(trace(space, eye, view, offset))

# A shot carrying this gun's current damage and bonuses.
func load_shot(tune: Setup) -> Shot:
	var shot := Shot.new()
	shot.kind = kind
	shot.form = form
	shot.number = shots
	shot.base = tune.damage
	shot.scale = damage_scale
	shot.reach = reach
	shot.fades = carbine_falloff and kind == Kind.CARBINE
	shot.growth = growth
	shot.weak_multiplier = tune.weak_multiplier
	shot.front_multiplier = tune.front_multiplier
	return shot

func apply_damage(shot: Shot) -> void:
	if shot.hits.is_empty():
		return
	weak = false
	armored = false
	lethal = false
	last_damage = 0
	for victim: Target in shot.hits:
		var total := shot.hits[victim]
		var amount := total.amount
		total.lethal = victim.damage(amount)
		armored = armored or total.counts[Zone.ARMOR] > 0
		lethal = lethal or total.lethal
		weak = weak or total.weak
		last_damage += amount
	hit_time = 0.105
	damage_time = 0.55

func tick(dt: float, cmd: Command, shooter_id: int, eye: Vector3, view: Transform3D, muzzle: Vector3,
		space: PhysicsDirectSpaceState3D, tune: Setup) -> Shot:
	hit_time = maxf(0, hit_time - dt)
	damage_time = maxf(0, damage_time - dt)
	# Fire on the leading edge of a tick. Preserve sub-tick overshoot on bursts.
	var ready_to_fire := action == Action.READY and cooldown <= 0.000001
	for slot in _cooldowns.size():
		_cooldowns[slot] -= dt * haste
		if slot != kind:
			_cooldowns[slot] = maxf(0.0, _cooldowns[slot])
	if action == Action.CYCLING and cooldown <= .000001:
		action = Action.READY
	var center := trace(space, eye, view, Vector2.ZERO)
	if kind == Kind.SHOTGUN:
		# Project the physical radius at the center hit onto the camera plane.
		var depth := (view.origin - center.point).dot(view.basis.z)
		var behind := maxf(0.0, (view.origin - eye).dot(view.basis.z))
		sight_spread = (0.0 if form == Form.SLUG else SPREAD * choke) * clampf((depth - behind) / maxf(depth, .001), 0.0, 1.0)
	focus = center.aimed_at
	obstructed = focus != null and center.victim == null
	if switching or reloading or ammo == 0 or not wants_fire(cmd):
		_cooldowns[kind] = maxf(cooldown, 0.0)
		return null
	if not ready_to_fire:
		return null
	_pending_shot = false
	_cooldowns[kind] += interval(tune)
	if not unlimited and not free:
		_magazines[kind] -= mini(cost, ammo)
	if kind == Kind.SHOTGUN:
		action = Action.CYCLING
		_needs_chamber = ammo == 0
	shots += 1
	var shot := load_shot(tune)
	shot.shooter_id = shooter_id
	shot.sequence = cmd.sequence
	shot.heading = -view.basis.z
	shot.eye = eye
	shot.sight = sight_start(eye, view)
	shot.impacts.append(center)
	if obstructed:
		mismatches += 1
	if kind == Kind.SHOTGUN and form != Form.SLUG:
		spread(shot, eye, view, space)
	# A close center hit must not move the other pellets away from the barrel.
	var clear_path := Kit.ray(space, eye, muzzle, MASK).is_empty()
	for impact in shot.impacts:
		var travel := impact.point - muzzle
		var forward := travel.dot(-view.basis.z) > 0.0 and travel.dot(impact.point - eye) > 0.0
		impact.origin = muzzle if clear_path and forward else eye
	shot.barrel_clear = center.origin == muzzle
	return shot
