extends "res://combat/enemies/boss.gd"

# The Oracle. A black faceted eye inside two turning rings, over a long needle.
# It has a white iris on each side, which is the weak spot, and it aims where
# players will be, with the same guess that the White Room uses. Each quarter
# of its health adds an attack:
#   1  FORECAST   a run of strikes, each where you will be. Keep changing direction.
#      LAYERS     bolts at two heights. Jump the low ones, slide under the high ones.
#      SWEEP      a low bar from it, then a high one from behind you. Jump, then slide.
#   2  OUTCOMES   a mark on every way you could go but one. Go to the empty spot.
#   3  GAZE       a line that leads you, then a wall of light that keeps going
#                 your way. Turn back.
#   4  CONVERGE   OUTCOMES, with LAYERS arriving just after it.
const Rules = preload("res://spaces/white_rules.gd")

const EYE := 6.4
const BLACK := Color("17181c")
const PALE := Color("e9e9ea")
# Warnings shrink with difficulty, but never below this.
const LEAST_WARNING := 0.9

const FORECAST_LEAD := 1.05
const FORECAST_GAP := 0.6
const FORECAST_RADIUS := 3.5
const STRIKE_DAMAGE := 20
const STRIKE_HEIGHT := 7.0

const LAYER_LOW := 0.75
const LAYER_HIGH := 2.0
const LAYER_GAP := 0.85
const LAYER_SPEED := 18.0
const LAYER_BOLTS := 32
# With more than two players each gets a narrower share, so the pool lasts.
const LAYER_BOLTS_EACH := 18
# Degrees between bolts, too close to stand between.
const LAYER_STEP := 2.5
const BOLT_DAMAGE := 12

const SWEEP_SPEED := 24.0
const SWEEP_WARNING := 1.0
const SWEEP_HALF := 34.0
# Seconds between the bars reaching someone who stands still.
const SWEEP_APART := 1.0
const SWEEP_DAMAGE := 18
const BAR_LOW := 0.5
const BAR_HIGH := 1.58

# Marks at the corners of a hexagon, close enough to leave no gap but the open one.
const OUTCOME_LEAD := 1.6
const OUTCOME_OUT := 15.0
const OUTCOME_RADIUS := 8.7
const OUTCOME_SHIFT := 0.35

const GAZE_LEAD := 0.9
const GAZE_WALLS := 9
const GAZE_TURN := 0.11
const GAZE_GAP := 0.09
const GAZE_LAST := 0.2
const GAZE_REACH := 80.0
const GAZE_DAMAGE := 18

# How the rings sit while each attack winds up: the outer one, then the inner.
const REST_TILT: Array[Vector3] = [Vector3(1.25, 0, 0.35), Vector3(0.5, 0, -1.1)]
const TILTS := {
	"layers": [Vector3.ZERO, Vector3.ZERO],
	"converge": [Vector3.ZERO, Vector3.ZERO],
	"sweep": [Vector3(0, 0, PI * 0.5), Vector3(0, 0, PI * 0.5)],
	"gaze": [Vector3(PI * 0.5, 0, 0), Vector3(PI * 0.5, 0, 0)],
	"outcomes": [Vector3(0.9, 0, 0), Vector3(-0.9, 0, 0)],
}

# Where the open spot was last left, for the tests.
var opening := Vector3.ZERO
var _watches: Dictionary[int, Rules.Watch] = {}
var _head := Node3D.new()
var _rings: Array[Node3D] = []
var _irises: Array[MeshInstance3D] = []
var _tilt: Array[Quaternion] = []
var _spin := 0.0
var _line: MeshInstance3D
var _mark: MeshInstance3D
var _shots := 0
var _high_first := false
var _level := 0.0

func _build() -> void:
	base_hp = 15000
	marker_height = 12.0
	phases = 4
	speed = 6.5
	keep = 25.0
	art.foot_shade = 1.0
	Kit.hull(self, Vector3(0, EYE, 0), Vector3(4.2, 4.4, 4.2))
	Kit.hull(self, Vector3(0, 2.4, 0), Vector3(0.9, 3.6, 0.9))
	for side: float in [-1.0, 1.0]:
		Kit.hull(core, Vector3(0, EYE, side * 2.1), Vector3(2.4, 2.4, 1.3))
	shell.add_child(_head)
	_head.position.y = EYE
	# A gem with flat sides: two cut cones, one upside down.
	var over := Basis(Vector3.RIGHT, PI)
	art.prism(Transform3D.IDENTITY, 2.3, 1.1, 1.9, 6, BLACK)
	art.prism(Transform3D(over, Vector3.ZERO), 2.3, 1.1, 1.9, 6, BLACK)
	art.prism(Transform3D(over, Vector3(0, -1.9, 0)), 0.42, 0.0, 3.9, 4, BLACK)
	_flash_parts.append(art.body(_head))
	for side: float in [-1.0, 1.0]:
		_irises.append(_iris(side))
	for i in 2:
		var ring := Node3D.new()
		_head.add_child(ring)
		_rings.append(ring)
		_tilt.append(Quaternion.from_euler(REST_TILT[i]))
		_hoop([4.9, 3.7][i], [16, 12][i], [0.75, 0.6][i])
		_flash_parts.append(art.body(ring))
	_line = Kit.rod(self, Color.BLACK, 0.0)
	_line.top_level = true
	# Black while it is only a guess. What can hurt is coral.
	_mark = ground_ring()
	_mark.material_override = Kit.material(Color.BLACK)

func _iris(side: float) -> MeshInstance3D:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.75
	disc.bottom_radius = 1.05
	disc.height = 0.5
	disc.radial_segments = 6
	disc.rings = 0
	var part := MeshInstance3D.new()
	part.mesh = disc
	part.material_override = Kit.material(Color.WHITE, 0.9)
	_head.add_child(part)
	part.position = Vector3(0, 0, side * 2.2)
	part.rotation.x = side * PI * 0.5
	_core_parts.append(part)
	Kit.box(part, Vector3.UP * 0.26, Vector3(0.36, 0.06, 1.1), BLACK)
	return part

# A flat ring of blocks, black and white in turn, with gaps to see through.
func _hoop(radius: float, count: int, thick: float) -> void:
	var long := TAU * radius / count * 0.86
	for i in count:
		var turn := Basis(Vector3.UP, TAU * i / count)
		art.box(Transform3D(turn, turn * Vector3(0, 0, radius)), Vector3(long, thick, thick * 0.6), BLACK if i % 2 == 0 else PALE)

func _reset_state() -> void:
	super()
	_watches.clear()

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	if not puppet:
		for walker in players:
			_watch(walker).note(elapsed, walker.velocity)
	super(dt, players, fx, peaceful)

func _watch(walker: Walker) -> Rules.Watch:
	var id := walker.get_instance_id()
	if not _watches.has(id):
		_watches[id] = Rules.Watch.new()
	return _watches[id]

func _guess(walker: Walker, seconds: float) -> Vector3:
	var path := Rules.foresee(walker, _watch(walker), seconds)
	return path[path.size() - 1]

func _warning(seconds: float) -> float:
	return maxf(LEAST_WARNING, seconds * difficulty.windup_scale)

# --- Choosing ------------------------------------------------------------

func _picks(_victim: Walker, distance: float) -> Array[String]:
	var picks: Array[String] = ["forecast", "layers", "sweep"]
	if phase >= 2:
		picks.append("outcomes")
	if phase >= 3 and distance > 8.0:
		picks.append("gaze")
	if phase >= 4:
		picks.append_array(["converge", "converge"])
	return picks

func _windup(id: String) -> float:
	match id:
		"forecast": return 0.8
		"gaze": return 1.2
		"outcomes", "converge": return 0.7
	return 0.95

func _label(id: String) -> String:
	return id.to_upper()

func _rest_share() -> float:
	return 1.0 - 0.1 * (phase - 1)

var _guess_at := Vector3.ZERO
var _guess_tick := -1

func _begin(_id: String, victim: Walker, _fx: Effects) -> void:
	_shots = 0
	_guess_tick = -1
	_high_first = phase > 1 and _rng.randf() < 0.5
	_level = floor_under(victim.position).y

func _wind_up(id: String, _t: float, victim: Walker, _fx: Effects) -> void:
	if id != "forecast" and id != "gaze":
		return
	# A thin line to where it thinks they are going.
	var frame := Engine.get_physics_frames()
	if _guess_tick < 0 or frame % 6 == 0:
		_guess_at = _guess(victim, FORECAST_LEAD if id == "forecast" else GAZE_LEAD)
		_guess_tick = frame
	place_ring(_mark, _guess_at, FORECAST_RADIUS if id == "forecast" else 1.2)
	Kit.span(_line, _head.global_position, _guess_at + Vector3.UP * 0.1, 0.09)

func _tidy() -> void:
	_guess_tick = -1
	if _line:
		_line.hide()
		_mark.hide()

# --- Attacks -------------------------------------------------------------

func _perform(id: String, _dt: float, victim: Walker, fx: Effects) -> bool:
	_tidy()
	match id:
		"forecast": return _forecast(fx)
		"layers": return _layers(act_age, victim, fx)
		"sweep":
			_sweep(victim)
			return true
		"outcomes":
			if _shots == 0:
				_outcomes(victim)
			return act_age > _warning(OUTCOME_LEAD) + 0.2
		"gaze":
			if _shots == 0:
				_gaze(victim)
			return act_age > _warning(GAZE_LEAD) + GAZE_WALLS * GAZE_GAP + GAZE_LAST
		"converge":
			if _shots == 0:
				_outcomes(victim)
			var after := act_age - _warning(OUTCOME_LEAD) + 0.3
			return after >= 0.0 and _layers(after, victim, fx)
	return true

func _strike(at: Vector3, radius: float, warning: float, walker: Walker) -> void:
	if hazards:
		hazards.spawn_strike(at, radius, warning, STRIKE_HEIGHT, scaled_damage(STRIKE_DAMAGE), Rules.tag_for(walker, Rules.TAG_ORACLE))

func _forecast(fx: Effects) -> bool:
	var count := mini(2 + phase, 5)
	if _shots < count and act_age >= _shots * FORECAST_GAP:
		_shots += 1
		var warning := _warning(FORECAST_LEAD)
		for walker in targets():
			_strike(_guess(walker, warning), FORECAST_RADIUS, warning, walker)
		if fx:
			fx.audio.spatial("lock", middle(), -10, &"Enemies", 1.0 + 0.12 * _shots)
	return _shots >= count and act_age >= (count - 1) * FORECAST_GAP + 0.6

# Two sheets of bolts, one after the other. Jumping clears the low one, and a
# slide goes under the high one.
func _layers(age: float, victim: Walker, fx: Effects) -> bool:
	# In CONVERGE the marks were the first shot.
	var fired := _shots - 1 if act == "converge" else _shots
	if fired < 2 and age >= fired * LAYER_GAP:
		_shots += 1
		var high := (fired == 1) != _high_first
		if volley_pool:
			var count := LAYER_BOLTS if targets().size() <= 2 else LAYER_BOLTS_EACH
			for walker in targets():
				_level = floor_under(walker.position).y
				var up := _level - position.y + (LAYER_HIGH if high else LAYER_LOW)
				var toward := (walker.position - position).slide(Vector3.UP).normalized()
				for i in count:
					_bolt(toward.rotated(Vector3.UP, deg_to_rad(LAYER_STEP) * (i - (count - 1) * 0.5)), up)
		if fx:
			fx.audio.spatial("volley", middle(), -5, &"Enemies", 1.1 if high else 0.7)
	return fired >= 2 and age >= LAYER_GAP + 0.4

func _bolt(out: Vector3, up: float) -> void:
	volley_pool.fire_bolt(position + Vector3.UP * up + out * 3.0, out * LAYER_SPEED, scaled_damage(BOLT_DAMAGE))

func _sweep(victim: Walker) -> void:
	if not hazards:
		return
	var offset := (victim.position - position).slide(Vector3.UP)
	var out := offset.normalized() if offset.length() > 0.5 else facing
	var side := out.cross(Vector3.UP) * SWEEP_HALF
	var first := _warning(SWEEP_WARNING)
	var from := Vector3(position.x, _level + BAR_LOW, position.z) + out * 3.0
	hazards.spawn_sweep(from - side, from + side, out * SWEEP_SPEED, first, 3.2, scaled_damage(SWEEP_DAMAGE))
	# The second starts beyond them, and arrives a set time after the first.
	var arrives := first + maxf(0.0, offset.length() - 3.0) / SWEEP_SPEED
	var behind := Vector3(victim.position.x, _level + BAR_HIGH, victim.position.z) + out * 30.0
	var second := maxf(first, arrives + SWEEP_APART - 30.0 / SWEEP_SPEED)
	hazards.spawn_sweep(behind - side, behind + side, -out * SWEEP_SPEED, second, 3.2, scaled_damage(SWEEP_DAMAGE))

# A mark where they stand and on every way out, except one.
func _outcomes(victim: Walker) -> void:
	_shots = 1
	var warning := _warning(OUTCOME_LEAD)
	var way := victim.velocity.slide(Vector3.UP).limit_length(22.0)
	var middle_at := inside_arena(victim.position + way * OUTCOME_SHIFT, 4.0)
	var ahead_way := way.normalized() if way.length() > 3.0 else facing
	var spots: Array[Vector3] = []
	for i in 6:
		spots.append(middle_at + ahead_way.rotated(Vector3.UP, TAU * i / 6.0) * OUTCOME_OUT)
	# Leave open one that asks for a turn, but not for turning right back, and
	# that nothing blocks.
	var open := -1
	var order: Array[int] = [1, 5, 2, 4]
	if _rng.randf() < 0.5:
		order = [5, 1, 4, 2]
	order.append_array([0, 3])
	for i in order:
		if inside_arena(spots[i], 5.0).distance_to(spots[i]) < 0.1 and _reachable(victim, spots[i]):
			open = i
			break
	if open < 0:
		open = 0
		spots[0] = middle_at + (-middle_at).slide(Vector3.UP).normalized() * OUTCOME_OUT
	opening = spots[open]
	_strike(floor_under(middle_at + Vector3.UP * 1.5), OUTCOME_RADIUS, warning, victim)
	for i in 6:
		if i != open and inside_arena(spots[i], 0.0).distance_to(spots[i]) < 4.0:
			_strike(floor_under(spots[i] + Vector3.UP * 1.5), OUTCOME_RADIUS, warning, victim)

func _reachable(victim: Walker, to: Vector3) -> bool:
	if not cover_line_clear(victim.chest(), Vector3(to.x, victim.chest().y, to.z)):
		return false
	# The room may have a strike of its own on the way.
	return hazards == null or not hazards.strikes.any(func(strike: Hazards.Strike) -> bool:
		return strike.active and strike.age < strike.warning and (strike.at - to).slide(Vector3.UP).length() < strike.radius + 4.0)

# Standing lines of light, one after another, from where they will be and on the
# way they were going. Behind the first one is safe.
func _gaze(victim: Walker) -> void:
	_shots = 1
	if not hazards:
		return
	var warning := _warning(GAZE_LEAD)
	var from := Vector3(position.x, _level, position.z)
	var now := (victim.position - from).slide(Vector3.UP)
	var then := (_guess(victim, warning) - from).slide(Vector3.UP)
	var base := then.normalized() if then.length_squared() >= 0.0001 else facing
	var turn := now.signed_angle_to(then, Vector3.UP) if now.length() > 1.0 and then.length() > 1.0 else 0.0
	var way := signf(turn) if absf(turn) > 0.02 else (1.0 if _rng.randf() < 0.5 else -1.0)
	for i in GAZE_WALLS:
		var out := base.rotated(Vector3.UP, way * GAZE_TURN * i)
		hazards.spawn_fence(from + out * 3.0, from + out * GAZE_REACH, warning + GAZE_GAP * i, GAZE_LAST, scaled_damage(GAZE_DAMAGE))

# --- Looks ---------------------------------------------------------------

func _animate(dt: float) -> void:
	var angry := threat_urgent and not warded
	for iris in _irises:
		iris.material_override = Kit.material(Kit.CORAL, 2.2) if angry else Kit.material(Color.WHITE, 0.9)
	var cur_act := threat_label.to_lower() if puppet else act
	_head.position.y = EYE + 0.3 * sin(elapsed * 1.1)
	_spin += dt * (0.5 + 0.25 * phase) * (2.4 if cur_act != "" else 1.0)
	var tilts: Array = TILTS.get(cur_act, REST_TILT)
	for i in 2:
		_tilt[i] = _tilt[i].slerp(Quaternion.from_euler(tilts[i]), 1.0 - exp(-7.0 * dt))
		_rings[i].basis = Basis(_tilt[i]) * Basis(Vector3.UP, _spin * (1.0 if i == 0 else -1.4))
		# Flat rings part, to show the two heights that are coming.
		var part := (2.6 if i == 0 else -2.6) if cur_act == "layers" or cur_act == "converge" else 0.0
		_rings[i].position.y = lerpf(_rings[i].position.y, part, 1.0 - exp(-7.0 * dt))

func net_telegraph() -> PackedByteArray:
	if not _mark or not _mark.visible:
		return PackedByteArray()
	var buf := StreamPeerBuffer.new()
	buf.put_float(_guess_at.x)
	buf.put_float(_guess_at.y)
	buf.put_float(_guess_at.z)
	buf.put_u16(clampi(roundi(_mark.scale.x * 100.0), 0, 65535))
	return buf.data_array

func apply_net_telegraph(data: PackedByteArray) -> void:
	if data.size() < 14:
		if _line:
			_line.hide()
		if _mark:
			_mark.hide()
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	_guess_at = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var radius := buf.get_u16() / 100.0
	place_ring(_mark, _guess_at, radius)
	Kit.span(_line, _head.global_position, _guess_at + Vector3.UP * 0.1, 0.09)
