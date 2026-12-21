extends "res://combat/enemies/strider.gd"

# The first Agent. A towering Strider with a longer, faster charge. Below half
# health it follows every charge with a second one, aimed from where it stops.
const SIZE := 1.65
const TITLE := "The Constable"
const ENRAGE := 0.5
const SECOND_WINDUP := 0.55

signal enraged_changed

var enraged := false
var _followed := false
var _beacons: Array[MeshInstance3D] = []

func _build() -> void:
	super()
	archetype = "CONSTABLE"
	base_hp = 7500
	marker_height = 3.4 * SIZE
	chase_clearance = 1.6
	hunts_air = true
	lunge_speed = 44.0
	lunge_damage = 30
	lunge_range = 30.0
	lunge_reach = 36.0
	lunge_windup = 0.95
	lunge_recovery = 1.5
	lunge_cooldown = 1.1
	air_rise = 16.0
	for body: Node in [self, core]:
		for part in body.get_children():
			if part is CollisionShape3D:
				part.position *= SIZE
				(part.shape as BoxShape3D).size *= SIZE
	# Two alternating lamps on the shoulders read as a patrol beacon.
	for side: float in [-1.0, 1.0]:
		var lamp := Kit.box(shell, Vector3(side * 0.46, 2.72, 0.0), Vector3(0.30, 0.16, 0.30), Kit.CORAL)
		lamp.material_override = Kit.material(Kit.CORAL, 3.0).duplicate()
		_beacons.append(lamp)

func _reset_state() -> void:
	enraged = false
	_followed = false
	super()

func stance(height: float) -> void:
	shell.scale = Vector3(SIZE, SIZE * height, SIZE)
	core.position.y = CORE_HEIGHT * SIZE * height
	_torso.position.y = BODY_CENTER * SIZE * height
	(_torso.shape as BoxShape3D).size.y = BODY_SIZE.y * SIZE * height

func damage(amount: int) -> bool:
	var lethal := super(amount)
	if not lethal and not enraged and hp > 0 and hp <= maximum * ENRAGE:
		enraged = true
		enraged_changed.emit()
	return lethal

func think(dt: float, victim: Walker, fx: Effects) -> void:
	super(dt, victim, fx)
	if state == State.CHASE:
		_followed = false
	var rate := 9.0 if enraged else 4.5
	for i in _beacons.size():
		var lit := (int(elapsed * rate) + i) % 2 == 0
		(_beacons[i].material_override as StandardMaterial3D).emission_energy_multiplier = 5.0 if lit else 0.3

func _chain_lunge(victim: Walker, fx: Effects) -> bool:
	if not enraged or _followed or not victim or victim.health <= 0:
		return false
	_followed = true
	airborne_lunge = victim.position.y - position.y >= LUNGE_RISE
	velocity = Vector3.ZERO
	var toward := _flat(victim.position - position)
	lunge_dir = toward
	lunge_dist = _lunge_run(toward, lunge_reach)
	_begin_windup(victim, fx, SECOND_WINDUP * difficulty.windup_scale)
	return true

func _check_hit() -> void:
	if _tagged:
		return
	for candidate in _players:
		if candidate.health <= 0:
			continue
		var reach := (candidate.position - position).slide(Vector3.UP).length()
		if reach < HIT_RADIUS * SIZE * 0.9 and absf(candidate.chest().y - (position.y + BODY_CENTER * SIZE)) < HIT_HEIGHT * SIZE:
			_tagged = true
			incoming.emit(candidate, scaled_damage(lunge_damage))
			return
