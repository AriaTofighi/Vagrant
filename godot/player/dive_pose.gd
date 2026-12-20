extends RefCounted

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const INTERVAL := 0.055
# Belt height, forward pitch and hip twist in degrees. Compress first,
# throw the hips up past the shoulders, then settle into the descent.
const BODY: Array[Vector3] = [
	Vector3(.93, 0, 0), Vector3(.84, 14, -9), Vector3(.89, 37, -18),
	Vector3(1.01, 58, -22), Vector3(1.07, 76, -14), Vector3(1.03, 72, -6),
	Vector3(.99, 65, 2), Vector3(.98, 62, 6)
]
# Height and rearward reach relative to each hip, then ankle pitch.
# The right knee folds while the left boot kicks up through the slipstream.
const LEFT: Array[Vector3] = [
	Vector3(-.6, .08, -22), Vector3(-.47, .24, -35), Vector3(-.28, .54, -60),
	Vector3(-.05, .75, -83), Vector3(.14, .78, -99), Vector3(.10, .77, -96),
	Vector3(.02, .77, -89), Vector3(-.06, .78, -85)
]
const RIGHT: Array[Vector3] = [
	Vector3(-.55, .16, -21), Vector3(-.35, .04, -30), Vector3(-.29, .17, -46),
	Vector3(-.28, .37, -56), Vector3(-.21, .57, -74), Vector3(-.13, .70, -87),
	Vector3(-.15, .74, -84), Vector3(-.23, .70, -79)
]

var weight := 0.0
var landed := false
var brace := 0.0
var height := 0.0
var pitch := 0.0
var twist := 0.0
var bank := 0.0
var sweep := 0.0
var _time := 0.0
var _load := 0.0
var _drop := 0.0

func _sample(keys: Array[Vector3]) -> Vector3:
	var last := keys.size() - 1
	var frame := minf(_time / INTERVAL, last)
	var i := mini(floori(frame), last - 1)
	return keys[i].cubic_interpolate(keys[i+1], keys[maxi(i-1, 0)], keys[mini(i+2, last)], frame - i)

func advance(body: Walker, velocity: Vector3, dt: float, other_pose: float, raised: float) -> void:
	landed = dt > 0.0 and weight > 0.0 and body.is_on_floor()
	if dt <= 0.0 or body.is_on_floor() or body.low:
		_time = 0.0
		_load = 0.0
		brace = 0.0
		weight = 0.0
		sweep = 0.0
		return
	var active := body.diving and not body.hook.taut
	_load = move_toward(_load, float(active), dt * (11.0 if active else 8.0))
	weight = smoothstep(0.0, 1.0, _load) * (1.0 - other_pose)
	if _load == 0.0:
		_time = 0.0
		brace = 0.0
		sweep = 0.0
		return
	_time += dt
	# Probe along the descent so a ledge behind the boots cannot trigger
	# the landing pose. A short dive still has time to tuck the knees.
	var approach := 0.0
	if velocity.y < 0.0:
		var start := body.global_position
		var path := body.velocity * .22 + Vector3.DOWN * .8
		var hit := Kit.ray(body.get_world_3d().direct_space_state, start, start + path, 1)
		if not hit.is_empty() and hit.normal.y > 0.7:
			approach = 1.0 - smoothstep(.03, .95, start.distance_to(hit.position) / path.length())
	brace = move_toward(brace, approach, dt * 11.0)
	_drop = smoothstep(3, 34, -velocity.y) * (1.0 - brace)
	var key := _sample(BODY)
	height = lerpf(key.x, .64, brace)
	pitch = deg_to_rad(lerpf(key.y + 13.0 * _drop, 27.0, brace))
	twist = deg_to_rad(lerpf(key.z, 16.0, brace))
	var drift := sin(_time * 5.8) * .045 - clampf(velocity.x * .007, -.16, .16)
	bank = lerpf(-.55 * twist + drift, -.19, brace)
	# Free the support hand to trim the fall, then reach down to catch the slide.
	sweep = weight * (1.0 - raised) * smoothstep(.02, .16, _time)

func hand() -> Vector3:
	var reach := smoothstep(.08, .26, _time)
	return Vector3(-.37, -.24, -.22).lerp(Vector3(-.32, -.05, .43), reach).lerp(
		Vector3(-.23, -.49, .08), brace)

func step(side: float) -> Vector3:
	var key := _sample(LEFT if side < 0 else RIGHT)
	key.x += .15 * _drop + .038 * side * sin(_time * 7.4)
	key.z -= 10.0 * _drop
	# Pull the heel in before driving it forward. The left foot plants later.
	var fold := smoothstep(0, .62, brace)
	key = key.lerp(Vector3(-.32, .24, -57), fold)
	if side > 0:
		key = key.lerp(Vector3(-.49, -.54, 19), smoothstep(.25, .96, brace))
	else:
		key = key.lerp(Vector3(-.5, .06, -5), smoothstep(.45, 1.0, brace))
	key.z = deg_to_rad(key.z)
	return key
