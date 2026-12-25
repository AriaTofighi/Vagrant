extends "res://spaces/rules.gd"

# The White Room aims where each player will be. A line of black dots shows where
# it thinks they are going. Then the spot locks and goes off a moment later, so
# carrying on is a hit and a late change of direction is a miss. It learns: it
# follows a steady turn, and a rhythm that repeats. Whatever stands on the spot
# when it goes off is hurt too, for whoever lured the strike there.
#
# The timing follows the clock. Only the host's strikes hurt. A guest works out
# the line for its own player, and the locked spot comes from the host.

# Seconds between strikes, from the mark to the strike, and whether a second
# one follows, for each wave.
const PERIOD: Array[float] = [5.2, 4.0, 5.0]
const LEAD: Array[float] = [1.35, 1.2, 1.1]
const CHAINED: Array[bool] = [false, false, true]
const AGENT_PERIOD := 9.0
const AGENT_LEAD := 1.35
# How long the line follows someone before the spot locks.
const TRACK := 1.0
const CHAIN_WAIT := 0.1
const CHAIN_TRACK := 0.55
const CHAIN_LEAD := 1.0
# Beats start up to this much late, so they are not a metronome.
const DRIFT := 0.4
const DAMAGE := 17
const HEIGHT := 7.0
# From unsure to certain.
const RADIUS_LOW := 2.7
const RADIUS_HIGH := 4.3
const START_CONFIDENCE := 0.3
const LEARNED := 0.22
const FOOLED := 0.34
# The share of its full health a strike takes from a machine. Small ones fall.
const MACHINE_SHARE := 0.45
const AGENT_SHARE := 0.015
const MACHINE_STUN := 1.0
# A strike's tag says whose it is and who it was meant for.
const TAG_KINDS := 16
const TAG_ROOM := 7
const TAG_ORACLE := 9
const STEPS := 8
const SAMPLE := 0.1

# How one player has been moving, and what the room thinks of them.
class Watch:
	const KEPT := 44
	const FASTEST := 24.0
	var flats: Array[Vector3] = []
	var confidence := START_CONFIDENCE
	var path := PackedVector3Array()
	# The strike being lined up, by number, or -1.
	var aiming := -1
	# The clock when the locked spot goes off, or -1.
	var lands := -1.0
	var spot := Vector3.ZERO
	var reach := 0.0
	# The last strike locked, and the last one they avoided.
	var fired := -1
	var dodged := -1
	var _sampled := -1

	# Remember where they were heading, ten times a second.
	func note(clock: float, velocity: Vector3) -> void:
		var now := floori(clock / SAMPLE)
		if now == _sampled:
			return
		_sampled = now
		flats.append(velocity.slide(Vector3.UP).limit_length(FASTEST))
		if flats.size() > KEPT:
			flats.pop_front()

	# Samples in a movement that repeats, or 0. A straight run does not count.
	func rhythm() -> int:
		var size := flats.size()
		var best := 0
		var best_error := 0.3
		for lag in range(6, 21):
			if size < lag * 2:
				break
			var error := 0.0
			var pace := 0.0
			var drift := Vector3.ZERO
			for i in range(size - lag, size):
				error += flats[i].distance_to(flats[i - lag])
				pace += flats[i].length()
				drift += flats[i]
			if pace < 4.0 * lag or drift.length() > pace * 0.75:
				continue
			if error / pace < best_error:
				best_error = error / pace
				best = lag
		return best

	# How fast they are turning, if they have kept it up.
	func turning() -> float:
		if flats.size() < 6:
			return 0.0
		var total := 0.0
		var least := INF
		var most := -INF
		for i in range(flats.size() - 5, flats.size()):
			if flats[i].length() < 5.0 or flats[i - 1].length() < 5.0:
				return 0.0
			var turn := flats[i - 1].signed_angle_to(flats[i], Vector3.UP)
			total += turn
			least = minf(least, turn)
			most = maxf(most, turn)
		if least * most <= 0.0 or most - least > 0.16:
			return 0.0
		return clampf(total / 5.0 / SAMPLE, -2.6, 2.6)

	# How far they will have gone from here, in equal steps.
	func route(velocity: Vector3, seconds: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		var gone := Vector3.ZERO
		var step := seconds / STEPS
		var flat := velocity.slide(Vector3.UP).limit_length(FASTEST)
		var lag := rhythm()
		var turn := turning() if lag == 0 else 0.0
		for i in STEPS:
			var at := (i + 0.5) * step
			if lag > 0:
				gone += flats[flats.size() - lag + floori(at / SAMPLE) % lag] * step
			else:
				gone += flat.rotated(Vector3.UP, turn * at) * step
			out.append(gone)
		return out

# The dots, and a ring where they end. They go away on their own when nobody
# keeps them up, so nothing is left behind when a fight stops.
class Trail extends Node3D:
	const DOTS := 16
	var dots := MultiMeshInstance3D.new()
	var ring := MeshInstance3D.new()
	var _still := 1.0

	func _init() -> void:
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var ink := StandardMaterial3D.new()
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ink.albedo_color = Color("08090b")
		var disc := CylinderMesh.new()
		disc.top_radius = 0.17
		disc.bottom_radius = 0.17
		disc.height = 0.03
		disc.radial_segments = 8
		disc.rings = 0
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = disc
		many.instance_count = DOTS
		many.visible_instance_count = 0
		dots.multimesh = many
		dots.custom_aabb = AABB(Vector3.ONE * -200.0, Vector3.ONE * 400.0)
		var hoop := TorusMesh.new()
		hoop.inner_radius = 0.965
		hoop.outer_radius = 1.0
		hoop.rings = 28
		hoop.ring_segments = 4
		ring.mesh = hoop
		for part: GeometryInstance3D in [dots, ring]:
			part.material_override = ink
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(part)
		hide()

	func draw(path: PackedVector3Array, reach: float, confidence: float) -> void:
		_still = 0.0
		show()
		var size := lerpf(0.75, 1.9, confidence)
		var last := path.size() - 1
		dots.multimesh.visible_instance_count = DOTS
		for i in DOTS:
			var along := float(i + 1) / DOTS * last
			var from := mini(floori(along), last - 1)
			var at := path[from].lerp(path[from + 1], along - from)
			# An unsure line has gaps in it.
			var drawn := size if confidence > 0.2 or i % 2 == 0 else 0.001
			dots.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(drawn, 1.0, drawn)), at + Vector3.UP * 0.07))
		ring.transform = Transform3D(Basis.from_scale(Vector3(reach, 1.0, reach)), path[last] + Vector3.UP * 0.08)

	func _process(dt: float) -> void:
		if not visible:
			return
		_still += dt
		if _still > 0.1:
			dots.multimesh.visible_instance_count = maxi(0, roundi(DOTS * (1.0 - (_still - 0.1) / 0.25)))
			visible = _still < 0.35

var trail := Trail.new()
var _watches: Dictionary[int, Watch] = {}
var _since := 0.0
var _machines: Array = []
var _fx: Effects
var _listening := false

func build(arena) -> void:
	super(arena)
	slots.append(Vector3(0, 0.02, -16))
	arena.add_child(trail)
	crates([Vector3(0, 2.1, 76), Vector3(72, 16, -23), Vector3(-46, 10.5, -74), Vector3(-74, 10.5, -25)])
	# Its light is white, which nobody would find here.
	caches[0]._beam.material_override = Kit.material(Kit.INK)

func _arrange() -> void:
	_watches.clear()
	_machines = []
	_since = 0.0
	trail.hide()

func release() -> void:
	if hazards and _listening and hazards.struck.is_connected(_went_off):
		hazards.struck.disconnect(_went_off)
	_listening = false
	_machines = []
	_fx = null

func enter_stage(number: int, agent: bool) -> void:
	super(number, agent)
	_since = _clock
	for watch: Watch in _watches.values():
		watch.aiming = -1

# --- Timing --------------------------------------------------------------

func _index() -> int:
	return clampi(stage, 1, PERIOD.size()) - 1

func period() -> float:
	return AGENT_PERIOD if agent_here else PERIOD[_index()]

func lead() -> float:
	return AGENT_LEAD if agent_here else LEAD[_index()]

func chained() -> bool:
	return not agent_here and CHAINED[_index()]

# When a beat starts on the clock.
func beat_start(beat: int) -> float:
	return beat * period() + DRIFT * float(posmod(hash([variation, beat]), 100)) / 100.0

# What the clock says about a strike: its number, when its line opened, when it
# locks and when it goes off. Empty between strikes.
func _now() -> Array[float]:
	var beat := floori(_clock / period())
	var start := beat_start(beat)
	if start < _since or _clock < start:
		return []
	var lock := start + TRACK
	var lands := lock + lead()
	if chained() and _clock >= lands + CHAIN_WAIT:
		var open := lands + CHAIN_WAIT
		return [beat * 2.0 + 1.0, open, open + CHAIN_TRACK, open + CHAIN_TRACK + CHAIN_LEAD]
	return [beat * 2.0, start, lock, lands]

# --- Each step -----------------------------------------------------------

func _act(_dt: float, players: Array[Walker], machines: Array, fx: Effects) -> void:
	_machines = machines
	_fx = fx
	if hazards and not _listening:
		_listening = true
		hazards.struck.connect(_went_off)
	var now := _now()
	# A guest only ever sees its own line, and a downed player has none.
	var watched: Array[Walker] = players if guest or everyone.is_empty() else everyone
	for walker in watched:
		if not is_instance_valid(walker):
			continue
		var id := walker.get_instance_id()
		if not _watches.has(id):
			_watches[id] = Watch.new()
		var watch := _watches[id]
		if walker.health <= 0:
			watch.aiming = -1
			watch.lands = -1.0
			continue
		watch.note(_clock, walker.velocity)
		_judge(watch, walker)
		if now.is_empty():
			watch.aiming = -1
			continue
		_aim(watch, walker, now, players.has(walker))

func _aim(watch: Watch, walker: Walker, now: Array[float], mine: bool) -> void:
	var number := int(now[0])
	var wait := now[3] - now[2]
	if _clock < now[2]:
		# The second of a pair only follows someone who got away from the first.
		if number % 2 == 1 and watch.dodged != number - 1:
			watch.aiming = -1
			return
		var fresh := watch.aiming != number
		watch.aiming = number
		if fresh or Engine.get_physics_frames() % 3 == 0:
			watch.path = foresee(walker, watch, wait)
		watch.reach = lerpf(RADIUS_LOW, RADIUS_HIGH, watch.confidence)
		if mine and watch.path.size() > 1:
			watch.path[0] = walker.position
			trail.draw(watch.path, watch.reach, watch.confidence)
		return
	if watch.aiming != number:
		return
	watch.aiming = -1
	# The clock was moved past the lock, or the Oracle has marks down already.
	if _clock > now[2] + 0.2 or (agent_here and _crowded(walker)):
		return
	watch.path = foresee(walker, watch, wait)
	watch.spot = watch.path[watch.path.size() - 1]
	watch.lands = _clock + wait
	if not guest and hazards:
		hazards.spawn_strike(watch.spot, watch.reach, wait, HEIGHT, roundi(DAMAGE * damage_scale), tag_for(walker, TAG_ROOM))
		if _fx:
			_fx.audio.spatial("lock", watch.spot, -14, &"Enemies", 1.5)
	watch.fired = number

# Whether its guess was right, once the strike goes off.
func _judge(watch: Watch, walker: Walker) -> void:
	if watch.lands < 0.0 or _clock < watch.lands:
		return
	var off := walker.position - watch.spot
	if off.slide(Vector3.UP).length() <= watch.reach + 0.2 and off.y < HEIGHT:
		watch.confidence = minf(1.0, watch.confidence + LEARNED)
	else:
		watch.confidence = maxf(0.0, watch.confidence - FOOLED)
		watch.dodged = watch.fired
	watch.lands = -1.0

func _crowded(walker: Walker) -> bool:
	return hazards != null and hazards.strikes.any(func(strike: Hazards.Strike) -> bool:
		return strike.active and strike.age < strike.warning and strike.at.distance_to(walker.position) < 34.0)

# --- Looking ahead -------------------------------------------------------

# The way a player will go on foot if nothing changes, from where they are now.
# It stops at a wall and follows the floor. The Oracle uses it too.
static func foresee(walker: Walker, watch: Watch, seconds: float) -> PackedVector3Array:
	var space := walker.get_world_3d().direct_space_state
	var at := walker.position
	var path := PackedVector3Array([at])
	var last := Vector3.ZERO
	var stopped := false
	for gone in watch.route(walker.velocity, seconds):
		var next := at + gone - last
		last = gone
		if stopped:
			next = at
		elif next.distance_squared_to(at) > 0.0001:
			var chest := Vector3.UP * 1.2
			var wall := Kit.ray(space, at + chest, next + chest, 1)
			if not wall.is_empty() and wall.normal.y < 0.5:
				stopped = true
				next = at if wall.normal == Vector3.ZERO else wall.position - chest - at.direction_to(next) * 0.5
		var under := Kit.ray(space, next + Vector3.UP * 2.2, next + Vector3.DOWN * 80.0, 1)
		if not under.is_empty() and under.normal != Vector3.ZERO:
			# Someone in the air comes down over a few steps.
			next.y = maxf(under.position.y, at.y - 14.0 * seconds / STEPS)
		path.append(next)
		at = next
	var ground := Kit.ray(space, at + Vector3.UP * 0.5, at + Vector3.DOWN * 80.0, 1)
	if not ground.is_empty() and ground.normal != Vector3.ZERO:
		path[path.size() - 1] = ground.position
	return path

# --- What a strike does to machines --------------------------------------

static func tag_for(walker: Walker, kind: int) -> int:
	# Only someone else's character has a peer. Zero is the player at this screen.
	var peer: Variant = walker.get("peer")
	return (int(peer) if peer != null else 0) * TAG_KINDS + kind

func _went_off(at: Vector3, radius: float, height: float, tag: int) -> void:
	var kind := tag % TAG_KINDS
	if guest or (kind != TAG_ROOM and kind != TAG_ORACLE):
		return
	@warning_ignore("integer_division")
	var by := tag / TAG_KINDS
	for machine in _machines:
		if not is_instance_valid(machine) or machine.hp <= 0:
			continue
		# The Oracle's own marks do nothing to it.
		if machine.agent and kind == TAG_ORACLE:
			continue
		var off: Vector3 = machine.position - at
		if off.slide(Vector3.UP).length() > radius + 0.9 or off.y < -2.0 or off.y > height + 1.0:
			continue
		var share := 1.0 if machine.is_fodder else (AGENT_SHARE if machine.agent else MACHINE_SHARE)
		var way := (off.slide(Vector3.UP).normalized() + Vector3.UP * 0.6).normalized()
		batter(machine, ceili(machine.maximum * share), way, by, _fx, 0.0 if machine.agent else MACHINE_STUN)
