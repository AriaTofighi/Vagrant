extends "res://spaces/rules.gd"

# Server Central's rule: lasers cross the floor and have to be jumped. Time is cut
# into beats of the same length. In each beat every spot on the floor is crossed
# once, or twice with a full jump between, and everything is gone before the next
# beat starts. So no two bars ever come too close together for one jump.
# A beat is one of these, and four of them make a pattern that repeats:
#   a pass    two bars half a floor apart, moving the same way
#   a double  the same again a moment later
#   a turn    six arms that swing a sixth of a circle round the middle
const Lowpoly = preload("res://art/lowpoly.gd")
# The rail the emitters run along: how far out it is, and what x and z may add up
# to where it cuts the corners.
const TRACK := 92.0
const TRACK_CUT := 150.0
const BEAT := 9.0
# Warning before anything can hurt.
const CHARGE := 1.4
const SPEED := 16.0
const RUN := TRACK / SPEED
const DOUBLE_GAP := 1.5
const ARMS := 6
const ARM_RUN := 7.0
# Closer in, the arms move too slowly for a jump on the spot to clear them. The
# middle is safe instead, and the grate on the floor there shows how far.
const ARM_START := 18.0
const HEIGHT := 0.6
const THICK := 0.36
const DAMAGE := 12
# One mistake is one hit.
const REST := 1.2
# The first part of a beat can still change its mind. In a co-op run, word of a
# new wave may arrive just after the beat has begun.
const SETTLE := 0.4
const RISE := 0.5
const OFF := -1
const DOUBLE := 4
const TURN := 8

class Bar:
	var from: Vector3
	var to: Vector3
	# Where it will be a little later, to show which way it goes.
	var next_from: Vector3
	var next_to: Vector3
	# 0 to 1 while it charges, and 1 once it can hurt.
	var charge := 0.0
	var live := false

var _beat_now := -1
var _stage_now := 1
var _rest: Dictionary[int, float] = {}
var _beams: Array[MeshInstance3D] = []
var _leads: Array[MeshInstance3D] = []
var _posts: Array[Node3D] = []
var _lamps: Array[MeshInstance3D] = []

func build(arena) -> void:
	super(arena)
	crates(arena.prizes())
	var art := Lowpoly.new(3)
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, 0.25, 0)), Vector3(2.2, 0.5, 2.2), Color("3b4657"), Lowpoly.PLAIN)
	art.prism(Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), 0.8, 0.45, 1.6, 4, Color("a7b4c4"), Lowpoly.PLAIN)
	var shape: Mesh
	for i in ARMS:
		_beams.append(Kit.rod(arena, Kit.CORAL, 3.0))
		_leads.append(Kit.rod(arena, Kit.CORAL, 1.6))
		for end in 2:
			var stand := Node3D.new()
			arena.add_child(stand)
			if shape:
				var copy := MeshInstance3D.new()
				copy.mesh = shape
				stand.add_child(copy)
			else:
				shape = art.body(stand).mesh
			var lamp := Kit.box(stand, Vector3.UP * HEIGHT, Vector3.ONE, Kit.CORAL, 3.0)
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stand.hide()
			_posts.append(stand)
			_lamps.append(lamp)

# The Administrator holds the open floor in the middle, wherever the player is.
func post(walker: Walker, _flying: bool) -> Vector3:
	var best := Vector3.ZERO
	var score := INF
	for i in 9:
		var at := Vector3.ZERO if i == 8 else Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0) * 22.0
		var off := absf((at - walker.position).slide(Vector3.UP).length() - LANDING)
		if off < score:
			score = off
			best = at
	return best + Vector3.UP * 0.02

func _arrange() -> void:
	_beat_now = -1
	_rest.clear()
	_put_away()

func tick(dt: float, players: Array[Walker], machines: Array, fx: Effects) -> bool:
	if quiet:
		_put_away()
	return super(dt, players, machines, fx)

func _act(dt: float, players: Array[Walker], machines: Array, fx: Effects) -> void:
	var beat := floori(_clock / BEAT)
	var age := _clock - beat * BEAT
	if beat != _beat_now or age < SETTLE:
		if beat != _beat_now and fx and move_at(beat, stage) != OFF:
			fx.audio.play("boost", -21, &"Enemies", 0.5)
		_beat_now = beat
		_stage_now = stage
	var bars := _bars_into(move_at(beat, _stage_now), age, _bars_buf)
	_show(bars, age)
	if not _rest.is_empty():
		for id: int in _rest.keys():
			var left := _rest[id] - dt
			if left <= 0.0:
				_rest.erase(id)
			else:
				_rest[id] = left
	for player in players:
		if not is_instance_valid(player) or player.health <= 0 or _rest.get(player.entity_id, 0.0) > 0.0:
			continue
		for bar in bars:
			if bar.live and touches(bar, player, dt):
				_rest[player.entity_id] = REST
				harmed.emit(player, roundi(DAMAGE * damage_scale))
				break
	if agent_here:
		# The fight ends with the Agent, and nothing moves the bars after that.
		for machine in machines:
			if machine.agent and not machine.tree_exiting.is_connected(_put_away):
				machine.tree_exiting.connect(_put_away)

func low_threat(player: Walker, soon: float) -> bool:
	var beat := floori(_clock / BEAT)
	for ahead: float in [0.0, soon * 0.5, soon]:
		var at := player.position + player.velocity * ahead
		for bar in _bars_into(move_at(beat, _stage_now), _clock - beat * BEAT + ahead, _bars_buf):
			var flat := Vector2(at.x, at.z)
			var near := Geometry2D.get_closest_point_to_segment(flat, Vector2(bar.from.x, bar.from.z), Vector2(bar.to.x, bar.to.z))
			if bar.live and near.distance_to(flat) < 1.2:
				return true
	return false

# --- The pattern ---------------------------------------------------------

# What happens in this beat. Compass moves are 0 to 3, one quarter turn each.
func move_at(beat: int, wave: int) -> int:
	# The first one is a breather, to look at the rails.
	if beat < 1:
		return OFF
	var first := posmod(variation, 4)
	@warning_ignore("integer_division")
	var side := 1 if posmod(variation / 4, 2) == 0 else 3
	var second := (first + side) % 4
	var pattern: Array[int] = []
	match wave:
		1: pattern = [first, first, first, first]
		2: pattern = [first, first, second, second]
		3: pattern = [first + DOUBLE, TURN + side, second + DOUBLE, second]
		# Every other beat is the Agent's.
		_: pattern = [first, OFF, second, OFF]
	return pattern[(beat - 1) % pattern.size()]

var _bar_pool: Array[Bar] = []
var _bars_buf: Array[Bar] = []

func _bars_into(move: int, age: float, out: Array[Bar]) -> Array[Bar]:
	out.clear()
	if move == OFF:
		return out
	if _bar_pool.is_empty():
		for i in ARMS:
			_bar_pool.append(Bar.new())
	if move >= TURN:
		var way := 1.0 if move == TURN + 1 else -1.0
		if age >= CHARGE + ARM_RUN:
			return out
		for i in ARMS:
			var angle := TAU * i / ARMS + posmod(variation, 4) * PI * 0.5
			var rate := way * TAU / ARMS / ARM_RUN
			var now := angle + rate * maxf(0.0, age - CHARGE)
			_add_pooled(out, age, _arm(now), _arm(now + rate * 0.6))
		return out
	var travel := Basis(Vector3.UP, (move % 4) * PI * 0.5)
	for late: float in ([0.0, DOUBLE_GAP] if move >= DOUBLE else [0.0]):
		var since := age - late
		if since < 0.0 or since >= CHARGE + RUN:
			continue
		for start: float in [-TRACK, 0.0]:
			var along := start + SPEED * maxf(0.0, since - CHARGE)
			_add_pooled(out, since, _line(travel, along), _line(travel, along + SPEED * 0.6))
	return out

func _add_pooled(bars: Array[Bar], since: float, now: PackedVector3Array, later: PackedVector3Array) -> void:
	var bar := _bar_pool[bars.size()] if bars.size() < _bar_pool.size() else Bar.new()
	bar.from = now[0]
	bar.to = now[1]
	bar.next_from = later[0]
	bar.next_to = later[1]
	bar.charge = clampf(since / CHARGE, 0.0, 1.0)
	bar.live = since >= CHARGE
	bars.append(bar)

func bars_at(move: int, age: float) -> Array[Bar]:
	var bars: Array[Bar] = []
	if move == OFF:
		return bars
	if move >= TURN:
		var way := 1.0 if move == TURN + 1 else -1.0
		if age >= CHARGE + ARM_RUN:
			return bars
		for i in ARMS:
			var angle := TAU * i / ARMS + posmod(variation, 4) * PI * 0.5
			var rate := way * TAU / ARMS / ARM_RUN
			var now := angle + rate * maxf(0.0, age - CHARGE)
			_add(bars, age, _arm(now), _arm(now + rate * 0.6))
		return bars
	var travel := Basis(Vector3.UP, (move % 4) * PI * 0.5)
	for late: float in ([0.0, DOUBLE_GAP] if move >= DOUBLE else [0.0]):
		var since := age - late
		if since < 0.0 or since >= CHARGE + RUN:
			continue
		for start: float in [-TRACK, 0.0]:
			var along := start + SPEED * maxf(0.0, since - CHARGE)
			_add(bars, since, _line(travel, along), _line(travel, along + SPEED * 0.6))
	return bars

func _add(bars: Array[Bar], since: float, now: PackedVector3Array, later: PackedVector3Array) -> void:
	var bar := Bar.new()
	bar.from = now[0]
	bar.to = now[1]
	bar.next_from = later[0]
	bar.next_to = later[1]
	bar.charge = clampf(since / CHARGE, 0.0, 1.0)
	bar.live = since >= CHARGE
	bars.append(bar)

# From rail to rail, this far along the way it is going.
static func _line(travel: Basis, along: float) -> PackedVector3Array:
	var half := minf(TRACK, TRACK_CUT - absf(along))
	return PackedVector3Array([travel * Vector3(-half, HEIGHT, -along), travel * Vector3(half, HEIGHT, -along)])

# From the middle out to the rail.
static func _arm(angle: float) -> PackedVector3Array:
	var out := Vector3.FORWARD.rotated(Vector3.UP, angle)
	var reach := minf(TRACK / maxf(absf(out.x), absf(out.z)), TRACK_CUT / (absf(out.x) + absf(out.z)))
	return PackedVector3Array([out * ARM_START + Vector3.UP * HEIGHT, out * reach + Vector3.UP * HEIGHT])

static func touches(bar: Bar, player: Walker, dt: float) -> bool:
	var at := player.position
	var tall := Walker.LOW_HEIGHT if player.low else Walker.HEIGHT
	if at.y >= HEIGHT + THICK * 0.5 or at.y + tall <= HEIGHT - THICK * 0.5:
		return false
	var flat := Vector2(at.x, at.z)
	var near := Geometry2D.get_closest_point_to_segment(flat, Vector2(bar.from.x, bar.from.z), Vector2(bar.to.x, bar.to.z))
	# Allow for half a step of travel, so a bar cannot skip anyone.
	return near.distance_to(flat) <= THICK * 0.5 + 0.4 + SPEED * dt * 0.5

# --- What shows ----------------------------------------------------------

func _show(bars: Array[Bar], age: float) -> void:
	for i in _beams.size():
		if i >= bars.size():
			_beams[i].hide()
			_leads[i].hide()
			_posts[i * 2].hide()
			_posts[i * 2 + 1].hide()
			continue
		var bar := bars[i]
		# A thin flicker while it charges, then the bar itself.
		Kit.span(_beams[i], bar.from, bar.to, THICK if bar.live else 0.05 + 0.07 * bar.charge)
		_beams[i].visible = bar.live or fmod(age, 0.16) < 0.11
		if bar.live:
			_leads[i].hide()
		else:
			# A line that keeps running ahead says which way it will go.
			var ahead := fmod(bar.charge * 3.0, 1.0)
			Kit.span(_leads[i], bar.from.lerp(bar.next_from, ahead), bar.to.lerp(bar.next_to, ahead), 0.06)
		for end in 2:
			var at := bar.from if end == 0 else bar.to
			var up := minf(1.0, bar.charge * CHARGE / RISE)
			var stand := _posts[i * 2 + end]
			stand.position = Vector3(at.x, -2.2 * (1.0 - up), at.z)
			stand.show()
			_lamps[i * 2 + end].scale = Vector3.ONE * lerpf(0.2, 1.3, bar.charge)

func _put_away() -> void:
	for part: Node3D in _beams + _leads:
		if is_instance_valid(part):
			part.hide()
	for part in _posts:
		if is_instance_valid(part):
			part.hide()
