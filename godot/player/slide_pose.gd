extends RefCounted

const Walker = preload("res://player/walker.gd")
const INTERVAL := .045
# Height of the belt, chest pitch and bank in degrees. Drop over the left
# boot, absorb contact on the hip, rebound and settle onto the heel.
const BODY: Array[Vector3] = [
	Vector3(.55, -25, 4), Vector3(.45, -15, 12), Vector3(.29, 7, 23),
	Vector3(.19, 28, 29), Vector3(.235, 37, 24), Vector3(.28, 32, 18),
	Vector3(.265, 26, 16), Vector3(.25, 24, 15), Vector3(.255, 25, 15)
]
# Forward reach, sole clearance and boot pitch. The right boot swings
# through above the floor before the heel bites. The left folds underneath.
const RIGHT: Array[Vector3] = [
	Vector3(.16, .05, 0), Vector3(.37, .12, 14), Vector3(.62, .085, 25),
	Vector3(.75, .015, 34), Vector3(.78, 0, 44), Vector3(.75, 0, 38),
	Vector3(.73, 0, 34), Vector3(.74, 0, 35), Vector3(.74, 0, 36)
]
const LEFT: Array[Vector3] = [
	Vector3(-.13, .02, -12), Vector3(-.14, 0, -16), Vector3(-.045, 0, -9),
	Vector3(.09, 0, 1), Vector3(.18, 0, 7), Vector3(.23, 0, 10),
	Vector3(.25, 0, 7), Vector3(.24, 0, 5), Vector3(.24, 0, 5)
]

var weight := 0.0
var height := 0.0
var lean := 0.0
var bank := 0.0
var turn := 0.0
var hip_shift := Vector3.ZERO
var brace := 0.0
var _load := 0.0
var _time := 0.0
var _impact := 0.0
var _pace := 0.0
var _stride := 0.0
var _from_dive := false
var _from_roll := false
var _from_vault := false
var _slope := Vector3.ZERO
var _shuffle := 0.0

func _sample(keys: Array[Vector3]) -> Vector3:
	var last := keys.size() - 1
	# Both low entries join the slide after the standing drop.
	var offset := .14 if _from_roll or _from_vault else 0.0
	var frame := minf((_time + offset) / INTERVAL, last)
	var i := mini(floori(frame), last - 1)
	return keys[i].cubic_interpolate(keys[i+1], keys[maxi(i-1, 0)], keys[mini(i+2, last)], frame - i)

func advance(body: Walker, facing: Basis, travel: Vector3, dt: float, landed: bool, busy: float) -> void:
	if dt <= 0.0 or body.roll_started or body.dash_started or body.mantling:
		_load = 0.0
		weight = 0.0
		brace = 0.0
		return
	if body.low and (_load == 0.0 or body.roll_cancelled or body.vault == Walker.Vault.SLIDE):
		_from_dive = landed
		_from_roll = body.roll_cancelled
		_from_vault = body.vault == Walker.Vault.SLIDE
		_time = .045 if landed else 0.0
		_load = .63 if landed else 0.0
		if _from_roll or _from_vault:
			_load = .86 if _from_roll else .38
		_impact = smoothstep(6, 36, body.landing_speed)
		_stride = 0.0
		turn = 0.0
		_slope = Vector3.ZERO
		_pace = smoothstep(1.0, 11.0, travel.length())
	# Keep the crouch while blocked. A jump unfolds faster than a running exit.
	var release := 5.6 if body.is_on_floor() else 10.5
	_load = move_toward(_load, float(body.low), dt * (10.0 if body.low else release))
	if body.low and _load < 1.0 and not body.can_stand():
		_load = 1.0
		_time = maxf(_time, .12)
	weight = smoothstep(0.0, 1.0, _load)
	if weight == 0.0:
		brace = 0.0
		return
	var speed := travel.length()
	_time += dt
	_stride += speed * dt * 5.4
	_shuffle = smoothstep(.05, 1.4, speed)
	_pace = move_toward(_pace, smoothstep(1.0, 11.0, speed), dt * 6.0)
	# Soften the change of plane at a ramp seam. The boots align separately.
	var normal := body.get_floor_normal() if body.is_on_floor() else Vector3.UP
	var local_normal := facing.inverse() * normal
	_slope = _slope.lerp(local_normal, 1.0 - exp(-dt * 18.0))
	# Let the feet follow a strafe without twisting the knees through a half
	# turn when the player aims backwards. The chest stays on the sight line.
	var target := -travel.x / maxf(speed, 3.0)
	turn = lerpf(turn, target * 1.05, 1.0 - exp(-dt * 19.0))
	var key := _sample(BODY)
	if _from_roll:
		# Catch the spinning weight on the left hip, then rock back.
		var hip := Vector3(.34, -24, 39).lerp(Vector3(.19, 12, 36), smoothstep(.025, .125, _time))
		key = hip.lerp(key, smoothstep(.125, .30, _time))
	elif _from_vault:
		# Stay folded over the knees until the leading heel clears the lip.
		var drop := Vector3(.61, -34, 9).lerp(Vector3(.22, 32, 22), smoothstep(0, .16, _time))
		key = drop.lerp(key, smoothstep(.16, .28, _time))
	var hit := _impact * (1.0 - smoothstep(.12, .28, _time))
	var push := 0.0 if body.low else sin(PI * weight)
	var settle := smoothstep(.20, .38, _time)
	var crawl := (1.0 - _pace) * settle
	var glide := _pace * settle
	height = key.x - .035 * hit + .045 * crawl + .009 * sin(_stride * 2.0) * crawl * _shuffle
	height += .005 * sin(_stride * .47) * glide
	lean = deg_to_rad(key.y) - .31 * crawl - .46 * push - .10 * hit + .55 * _slope.z
	bank = deg_to_rad(key.z) + .10 * hit + .12 * turn - .13 * crawl - .50 * _slope.x
	bank += .018 * sin(_stride * .29) * glide
	hip_shift = Vector3(-.085 * bank, 0, -.08 * push + .046 * sin(_time * 19.0) * (1.0 - settle))
	# Catch the ground on the open palm, then return to the foregrip.
	brace = weight * (1.0 - busy) * (1.0 - smoothstep(.22, .41, _time))
	if _from_roll:
		brace *= smoothstep(.03, .11, _time)
	elif not _from_dive and not _from_vault:
		brace *= smoothstep(.02, .12, _time)

func palm(shoulder: Vector3) -> Vector3:
	var planted := Vector3(shoulder.x - .16, .105, shoulder.z + .21)
	if _from_roll:
		# Sweep the glove from the shoulder roll to the outside of the hip.
		return Vector3(-.48, .22, -.22).lerp(planted, smoothstep(.05, .21, _time))
	if _from_vault:
		return Vector3(-.33, .16, .37).lerp(planted, smoothstep(.02, .17, _time))
	return planted

func step(side: float) -> Vector3:
	var key := _sample(LEFT if side < 0 else RIGHT)
	if _from_roll:
		# Fold the left shin underneath while the right boot kicks out.
		var folded := Vector3(-.17, .015, -19) if side < 0 else Vector3(.26, .12, 6)
		key = folded.lerp(key, smoothstep(.035, .21 if side < 0 else .15, _time))
	elif _from_vault:
		# Scissor over the edge, right heel high and left boot following.
		var over := Vector3(-.12, .17, -31) if side < 0 else Vector3(.49, .29, 25)
		key = over.lerp(key, smoothstep(.015, .22 if side < 0 else .145, _time))
	if _from_dive and side > 0:
		key = key.lerp(Vector3(.57, 0, 19), 1.0 - smoothstep(.045, .14, _time))
	# Short, alternating steps let the player shuffle out from under cover.
	var crawl := (1.0 - _pace) * smoothstep(.18, .36, _time)
	key.x = lerpf(key.x, .12 + side * (.065 + .13 * sin(_stride) * _shuffle), crawl)
	key.y = maxf(0.0, key.y) + .055 * maxf(0.0, side * cos(_stride)) * crawl * _shuffle
	key.z = deg_to_rad(key.z) * (1.0 - crawl)
	return key
