extends "res://combat/enemies/kestrel.gd"

# The Agent of the Gatehouse. A Kestrel whose beam hardly hurts. It spots you
# for everyone else, so bolts fly faster and locks turn tighter, and then it
# opens up as well. The first attack it gains calls in Weavers, and the second
# keeps you spotted for twice as long.
signal called(archetype: String, amount: int)

const SIZE := 1.6
const MARK := 7.0
const LONG_MARK := 14.0
const MARK_DAMAGE := 12
const BURST_REST := 2.2
const BURST_WINDUP := 0.5
const BURST_RANGE := 70.0
const CALL_REST := 15.0
const CALLED := 2

var _burst_left := -1.0
var _burst_rest := 0.0
var _call_rest := 0.0
var _dish := Node3D.new()

func _build() -> void:
	super()
	base_hp = 3200
	marker_height = 1.6 * SIZE
	chase_clearance = 1.9
	cruise = 18.0
	shell.scale = Vector3.ONE * SIZE
	for body: Node in [self, core]:
		for part in body.get_children():
			if part is CollisionShape3D:
				part.position *= SIZE
				(part.shape as BoxShape3D).size *= SIZE
	# A turning dish on top, so it never reads as another sniper.
	_dish.position.y = 0.72
	shell.add_child(_dish)
	for i in 3:
		var blade := Kit.box(_dish, Vector3.ZERO, Vector3(1.9, 0.07, 0.24), Kit.CORAL, 2.0)
		blade.rotation.y = TAU * i / 6.0

func _reset_state() -> void:
	super()
	_burst_left = -1.0
	_burst_rest = 1.5
	_call_rest = 3.0

func _stand_down() -> void:
	super()
	_burst_left = -1.0

func muzzle() -> Vector3:
	return global_position + MUZZLE * SIZE

func _double_shot() -> bool:
	return enraged or super()

func _shoot(from: Vector3, direction: Vector3, victim: Walker, _amount: int, fx: Effects) -> void:
	# Whoever the beam reaches is spotted, even if the damage is blocked.
	var end := from + direction * RANGE
	var stop: Vector3 = Kit.ray(get_world_3d().direct_space_state, from, end, 1).get("position", end)
	if _grazed(victim, from, stop):
		victim.spot(LONG_MARK if gains >= 2 else MARK)
	super(from, direction, victim, MARK_DAMAGE, fx)

func think(dt: float, victim: Walker, fx: Effects) -> void:
	super(dt, victim, fx)
	_dish.rotation.y += dt * (9.0 if victim.spotted > 0.0 else 2.0)
	_call_rest = maxf(0.0, _call_rest - dt)
	if gains >= 1 and _call_rest <= 0.0:
		_call_rest = CALL_REST * difficulty.cooldown_scale
		called.emit("WEAVER", CALLED)
		if fx:
			fx.audio.spatial("lock", global_position, -4, &"Enemies", 0.7)
	_burst(dt, victim, fx)

# Quick aimed bolts between beams. Twice as many at someone it has spotted.
func _burst(dt: float, victim: Walker, fx: Effects) -> void:
	_burst_rest = maxf(0.0, _burst_rest - dt)
	if state != State.COOLDOWN and state != State.REPOSITION:
		return
	if _burst_left < 0.0:
		if _burst_rest > 0.0 or muzzle().distance_to(victim.chest()) > BURST_RANGE \
				or not cover_line_clear(muzzle(), victim.chest()):
			return
		_burst_left = maxf(0.36, BURST_WINDUP * difficulty.windup_scale)
	threat_label = "VOLLEY"
	threat_urgent = true
	_burst_left -= dt
	if _burst_left > 0.0:
		return
	_burst_left = -1.0
	_burst_rest = BURST_REST * difficulty.cooldown_scale
	threat_label = ""
	threat_urgent = false
	if volley_pool:
		var from := muzzle()
		var aim := from.direction_to(victim.chest() + victim.velocity * 0.4)
		volley_pool.launch_fan(from, aim, 7 if victim.spotted > 0.0 else 3, deg_to_rad(30.0 if victim.spotted > 0.0 else 12.0), 24.0, scaled_damage(10))
	if fx:
		fx.audio.spatial("volley", global_position, -8, &"Enemies", 1.3)
