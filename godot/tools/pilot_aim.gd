extends RefCounted

# The route planner still sees the arena. The shooter gets only dated sightings,
# its own movement and its own shot count. All times are 120 Hz physics ticks.
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Camera = preload("res://player/chase_camera.gd")
const Command = preload("res://player/command.gd")
const Skill = preload("res://tools/pilot_skill.gd")
const HZ := 120.0
enum Attention { COMPOSED, FOCUSED, PRESSURED, DISORIENTED }

class Sighting:
	var taken: int
	var ready: int
	var id: int
	var point: Vector3
	var velocity: Vector3
	var bearing: Vector3
	var recoil: float

var rng := RandomNumberGenerator.new()
var skill: Skill
var attention := Attention.COMPOSED
var next_sample := 0
var _queue: Array[Sighting] = []
var _contacts: Dictionary[int, Sighting] = {}
var _previous: Sighting
var _view: Sighting
var _next_attention := 0
var _recover_until := 0
var _strain := 0.0
var _velocity := Vector3.ZERO
var _consistency := 1.0
var _acquired := 0
var _react_at := 0
var _next_adjust := 0
var _offset := Vector2.ZERO
var _drift := Vector2.ZERO
var _flick := Vector2.ZERO
var _flick_end := 0
var _flick_speed := 0.0
var _correction := 0
var _burst_end := 0
var _rest_until := 0
var _swap_at := 0
var last_contact := Vector3.ZERO
var last_seen := 0
var _pull := 0.0
var _last_shots := 0
var _last_shot := -100
var _rise := 0.0
var _rushed := false

func _init(variation: int, settings: Skill) -> void:
	rng.seed = hash([variation, 7153])
	skill = settings

func movement(p: Walker) -> void:
	var change := (p.velocity - _velocity).length()
	_velocity = p.velocity
	var load_factor := 0.12 if p.is_on_floor() else 0.4
	if p.hovering:
		load_factor = 0.08
	if p.sliding:
		load_factor = 0.36
	if p.hook.taut:
		load_factor = 0.65
	if p.diving:
		load_factor = 0.85
	if p.dash_time > 0:
		load_factor = 1.15
	_strain = maxf(load_factor, maxf(_strain - 0.035, minf(change * 0.11, 1.4)))

func attend(now: int, p: Walker, pressure: float, evading: bool) -> void:
	movement(p)
	if p.hook.timed_release or p.jump_number == Walker.Jump.WALL or p.dash_started or _strain >= 1.39:
		_recover_until = now + roundi(rng.randi_range(13, 24) * skill.reaction)
	if now < _recover_until:
		attention = Attention.DISORIENTED
		_next_attention = _recover_until
	elif now >= _next_attention or (evading and attention != Attention.PRESSURED):
		_next_attention = now + rng.randi_range(135, 350)
		_consistency = rng.randf_range(0.8, 1.22)
		if evading or pressure >= 3 or p.health <= 30:
			attention = Attention.PRESSURED
		elif _view and _view.id and rng.randf() < 0.48:
			attention = Attention.FOCUSED
		else:
			attention = Attention.COMPOSED

# Sample visible points, never enemy velocities. A HUD arrow gives a
# coarse bearing. Cover interrupts velocity estimation.
func observe(now: int, id: int, points: Dictionary[int, Vector3], bearing: Vector3, cam: Camera) -> void:
	var contacts: Dictionary[int, Sighting] = {}
	for key: int in points:
		var contact := Sighting.new()
		contact.id = key
		contact.taken = now
		var at := points[key]
		var noise := cam.global_position.distance_to(at) * 0.003 * skill.aim_error
		contact.point = at + (cam.aim.x * rng.randfn() + cam.aim.y * rng.randfn()) * noise
		if _contacts.has(key):
			var old := _contacts[key]
			var measured := (contact.point - old.point) * (HZ / (now - old.taken))
			contact.velocity = old.velocity.lerp(measured.limit_length(40.0), 0.65)
		contacts[key] = contact
	_contacts = contacts
	var s := contacts[id] if contacts.has(id) else Sighting.new()
	s.taken = now
	s.bearing = bearing
	s.recoil = cam.recoil * rng.randf_range(0.77, 1.15)
	var extra := 5 if attention == Attention.PRESSURED else 0
	s.ready = now + roundi((rng.randi_range(12, 21) + extra) * skill.reaction)
	if _previous:
		s.ready = maxi(s.ready, _previous.ready + 1)
	_previous = s
	_queue.append(s)
	next_sample = now + rng.randi_range(10, 15) + extra

func _read(now: int) -> void:
	while not _queue.is_empty() and _queue.front().ready <= now:
		var s: Sighting = _queue.pop_front()
		if not _view or s.id != _view.id:
			_acquired = now
			_react_at = now + roundi(rng.randi_range(4, 11) * skill.reaction)
			_next_adjust = now
			_flick_end = 0
			_rushed = rng.randf() < (0.42 if attention == Attention.PRESSURED else 0.16)
			if _burst_end > now:
				_burst_end = mini(_burst_end, now + rng.randi_range(4, 13))
				_rest_until = _burst_end + 5
		_view = s
		if s.id:
			last_contact = s.point
			last_seen = now

# Let the pilot finish its current look before turning to another marker.
func preferred_id() -> int:
	return _previous.id if _previous and attention == Attention.FOCUSED else 0

func _recoil(now: int, w: Weapon, previous_turn: Vector2) -> void:
	# A downward mouse movement already paid off part of the kick. Without
	# this, a burst longer than the sighting delay keeps pulling below target.
	_rise = maxf(0.0, _rise + minf(0.0, previous_turn.y) / HZ)
	if w.shots != _last_shots:
		_last_shots = w.shots
		_last_shot = now
		# Learn the pull during the burst. Feedback arrives with the next sighting.
		_pull = lerpf(_pull, 0.87, 0.22)
		var kick := 1.05 if w.kind == Weapon.Kind.SHOTGUN else rng.randf_range(0.13, 0.22)
		_rise = minf(Camera.SHOTGUN_KICK * 2.0 if w.kind == Weapon.Kind.SHOTGUN else Camera.CARBINE_CAP, _rise + deg_to_rad(kick) * _pull)
	if _view and _view.taken >= _last_shot:
		_rise = lerpf(_rise, _view.recoil, 0.12)
	if now - _last_shot > 20:
		_rise *= 0.88

# Plan one sweep, then one or more slower corrections. The offset persists
# between decisions, so an error carries across shots instead of vibrating.
func _sweep(now: int, error: Vector2, rate: Vector2, shotgun: bool) -> Vector2:
	var distance := error.length()
	var difficulty := skill.aim_error * _consistency * (1.0 + _strain + minf(rate.length(), 3.0) * 0.28)
	if attention == Attention.FOCUSED:
		difficulty *= 0.76
	elif attention == Attention.PRESSURED:
		difficulty *= 1.32
	if _flick_end == 0:
		_flick_speed = rng.randf_range(3.6, 5.1) * (1.14 if shotgun else 1.0) * skill.turn_speed
		_flick_end = now + clampi(roundi(distance * HZ / _flick_speed) + 7, 8, 100)
		_flick = error.limit_length(1.3) * rng.randfn(-0.025, 0.09) * difficulty
		_correction = _flick_end + rng.randi_range(6, 14)
	if now >= _next_adjust:
		_drift = Vector2(rng.randfn(), rng.randfn()) * (0.009 * difficulty)
		_next_adjust = now + roundi(rng.randi_range(13, 26) * skill.reaction)
	if now >= _correction:
		_flick *= 0.18
		_correction = now + rng.randi_range(9, 19)
	_offset = _offset.lerp(_drift, 0.13)
	var sweep := now < _flick_end
	var gain := (17.0 if sweep else 12.0) * skill.turn_speed
	var speed := _flick_speed if sweep else maxf(1.8, minf(_flick_speed, distance * 9.0 + rate.length()))
	var follow := rate * (0.76 - 0.14 * _strain) * (1.0 - smoothstep(0.08, 0.5, distance))
	return ((error + _flick + _offset) * gain + follow).limit_length(speed)

# Choose a burst on perceived alignment and expected mouse travel. Once
# committed, keep firing through misses until the planned release.
func _trigger(now: int, w: Weapon, distance: float, error: Vector2, turn: Vector2) -> bool:
	var shotgun := w.kind == Weapon.Kind.SHOTGUN
	if w.switching or w.ammo == 0 or w.reloading:
		_burst_end = 0
		return false
	if now < _burst_end:
		return true
	if now < _rest_until or now < _react_at or w.cooldown > 0.05:
		return false
	if attention == Attention.DISORIENTED:
		return false
	var anticipation := 0.055 if _rushed else 0.023
	var expected := (error - turn * anticipation).length()
	var tolerance := (1.35 if shotgun else 0.86) / maxf(distance, 4.0) + 0.012
	if _rushed:
		tolerance *= 1.65
	elif shotgun and distance > 14 and now - _acquired < 32:
		return false
	if expected > tolerance and (now - _acquired < 60 or expected > tolerance * 2.0):
		return false
	_rushed = false
	_pull = rng.randf_range(0.38, 0.82)
	if shotgun:
		_burst_end = now + 9
		_rest_until = now + 48
	else:
		var rounds := rng.randi_range(9, 16) if distance < 18 else rng.randi_range(4, 7)
		if distance >= 36:
			rounds = rng.randi_range(2, 4)
		_burst_end = now + roundi((rounds - 0.35) * HZ / (9.0 * w.haste))
		_rest_until = _burst_end + rng.randi_range(14, 30)
	return true

func drive(now: int, cam: Camera, w: Weapon, cmd: Command, turn: Vector2, search: Vector3) -> Vector2:
	_read(now)
	_recoil(now, w, turn)
	if now < _react_at or not _view or not _view.id:
		if cmd:
			cmd.fire = now < _burst_end and not w.switching and w.ammo > 0
		if now < _react_at:
			return turn * 0.85
	var target := search
	var relative := Vector3.ZERO
	var tracking := _view != null and _view.id != 0
	if tracking:
		var age := minf(0.3, (now - _view.taken) / HZ)
		target = _view.point + _view.velocity * age * (0.85 - 0.12 * _strain)
		relative = _view.velocity - _velocity
	elif _view and _view.bearing != Vector3.ZERO:
		target = cam.global_position + _view.bearing * 30.0
	var delta := target - cam.global_position
	var flat := maxf(0.1, delta.slide(Vector3.UP).length())
	var error := Vector2(wrapf(atan2(-delta.x, -delta.z) - cam.yaw, -PI, PI),
			atan2(delta.y, flat) - cam.pitch - _rise)
	var desired := (error * 8.0).limit_length(3.0 if cmd else 5.2 * skill.turn_speed)
	if tracking:
		var d := maxf(delta.length(), 1.0)
		var rate := Vector2(-relative.dot(cam.aim.x) / flat, relative.dot(cam.aim.y) / d)
		desired = _sweep(now, error, rate.limit_length(5.0), w.kind == Weapon.Kind.SHOTGUN)
		var reach := cam.eye.distance_to(target)
		if cmd and not w.locked and now >= _swap_at and not w.switching:
			if w.kind == Weapon.Kind.CARBINE and reach < 13 and w.shells > 0 and not w.reloading:
				cmd.weapon_slot = 2
			elif w.kind == Weapon.Kind.SHOTGUN and reach > 18 and not w.reloading:
				cmd.weapon_slot = 1
			if cmd.weapon_slot:
				_swap_at = now + 96
				_burst_end = 0
		if cmd and not cmd.weapon_slot:
			cmd.fire = _trigger(now, w, reach, error, turn)
	elif cmd and w.ammo < w.capacity / 3.0 and not cmd.fire:
		cmd.reload_pressed = true
	if attention == Attention.DISORIENTED:
		desired *= 0.42
	return turn.move_toward(desired, 0.32 * skill.turn_speed).lerp(desired, 0.035)

func interrupt(now: int) -> void:
	_contacts.clear()
	_queue.clear()
	_previous = null
	_view = null
	_burst_end = 0
	next_sample = now + 1
