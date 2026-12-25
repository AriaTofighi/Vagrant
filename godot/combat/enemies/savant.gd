extends "res://combat/enemies/boss.gd"

# The Savant. A mind with no body to speak of: a bright core between two halves of
# a casing, with its memory turning round it as loose cards. It floats over the
# open middle of the board and hardly moves. What it knows is where you have been.
#   REPLAY     strikes land along the path you walked. Keep moving, and not back.
#   ADDRESS    a grid of cells that go off in two halves. Step into the spent half.
#   BROADCAST  a line of bolts along the floor, then one overhead. Jump, then stay low.
#   LINK       a fence joins two marked points through where you stand. Step off it.
#   OVERLOAD   the ground beneath it goes, then a ring runs out. Back off, then jump.
# Below half health each of these has one more step.
const HOLD := 44.0
const CARDS := 8
const PLATES := 6

# How often it notes where everyone is, and how far back it can go.
const NOTE_GAP := 0.1
const MEMORY := 2.4
const REPLAY_GAP := 0.24
const REPLAY_STRIKES := 10
const REPLAY_WARNING := 1.0
const REPLAY_RADIUS := 3.2
const REPLAY_DAMAGE := 18
# Cells further apart than two radii, so the edges can be read.
const CELL := 7.5
const CELL_RADIUS := 3.7
const CELL_WARNING := 1.3
const CELL_GAP := 1.0
const CELL_DAMAGE := 20
const LINE_BOLTS := 9
const LINE_STEP := 1.6
const LINE_SPEED := 22.0
const LINE_GAP := 0.75
const LINE_LOW := 0.7
const LINE_HIGH := 2.75
const LINE_DAMAGE := 14
const LINK_HALF := 11.0
const LINK_GAP := 0.6
const LINK_WARNING := 1.1
const LINK_LIVE := 1.8
const LINK_DAMAGE := 15
const BLAST_RADIUS := 13.0
const BLAST_WARNING := 1.3
const BLAST_DAMAGE := 26
const RING_REACH := 34.0
const RING_SPEED := 19.0
const RING_GAP := 0.7
const RING_DAMAGE := 16

# Where each player has been, newest last, by entity.
var _paths: Dictionary[int, PackedVector3Array] = {}
var _note := 0.0
# How many parts of the attack in progress have gone out.
var _sent := 0
var _middle_cell := Vector3.ZERO
var _blast_at := Vector3.ZERO
var _head := Node3D.new()
var _foot := Node3D.new()
var _heart := Node3D.new()
var _cards: Array[Node3D] = []
var _plates: Array[Node3D] = []
var _spread := 0.0
var _spin := 0.0

func _build() -> void:
	base_hp = 5200
	marker_height = 9.0
	float_height = 4.0
	speed = 7.0
	keep = 26.0
	Kit.hull(self, Vector3(0, 7.5, 0), Vector3(4.6, 2.2, 4.6))
	Kit.hull(self, Vector3(0, 1.2, 0), Vector3(3.0, 3.4, 3.0))
	Kit.hull(core, Vector3(0, 4.7, 0), Vector3(3.2, 3.0, 3.2))
	var dark := Color("232c2a")
	var tin := Color("8c9f96")
	var green := Color("1f6b43")
	var light := Color("8dffbf")
	# A flat square cap on a narrow neck.
	shell.add_child(_head)
	_head.position.y = 7.4
	art.prism(Transform3D(Basis.IDENTITY, Vector3(0, -1.0, 0)), 0.7, 1.9, 1.2, 6, dark)
	art.box(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 0.55, 0)), Vector3(5.0, 0.7, 5.0), dark, Lowpoly.PANEL)
	art.box(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 0.98, 0)), Vector3(3.0, 0.2, 3.0), tin)
	art.box(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 0.55, 0)), Vector3(5.08, 0.12, 5.08), light, Lowpoly.GLOW, 1.1)
	_flash_parts.append(art.body(_head))
	# A long spike below.
	shell.add_child(_foot)
	_foot.position.y = 3.0
	art.prism(Transform3D(Basis.IDENTITY, Vector3(0, -4.4, 0)), 0.0, 1.7, 3.8, 6, dark)
	art.prism(Transform3D(Basis.IDENTITY, Vector3(0, -0.6, 0)), 1.7, 0.8, 0.6, 6, tin)
	for y: float in [-1.4, -2.2, -3.0]:
		var wide := 1.78 * (y + 4.4) / 3.8
		art.prism(Transform3D(Basis.IDENTITY, Vector3(0, y, 0)), wide, wide, 0.12, 6, light, Lowpoly.GLOW, 0.9)
	_flash_parts.append(art.body(_foot))
	# The core, two cubes turned through each other.
	shell.add_child(_heart)
	_heart.position.y = 4.7
	art.box(Transform3D(Basis(Vector3(1, 0, 1).normalized(), 0.95), Vector3.ZERO), Vector3.ONE * 1.7, Color("e6fff0"), Lowpoly.GLOW, 1.7)
	art.box(Transform3D(Basis(Vector3(1, 0, -1).normalized(), 0.95), Vector3.ZERO), Vector3.ONE * 1.7, light, Lowpoly.GLOW, 1.2)
	_core_parts.append(art.body(_heart))
	for i in CARDS:
		var card := Node3D.new()
		shell.add_child(card)
		art.box(Transform3D.IDENTITY, Vector3(1.7, 3.6, 0.22), green)
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, -1.72, 0)), Vector3(1.5, 0.3, 0.26), tin)
		for y: float in [-0.8, 0.3, 1.3]:
			art.box(Transform3D(Basis.IDENTITY, Vector3(0, y, 0)), Vector3(1.2, 0.7, 0.4), dark)
		_flash_parts.append(art.body(card))
		_cards.append(card)
	for i in PLATES:
		var plate := Node3D.new()
		shell.add_child(plate)
		art.box(Transform3D.IDENTITY, Vector3(1.3, 0.2, 1.3), tin)
		art.box(Transform3D(Basis.IDENTITY, Vector3(0, 0.12, 0)), Vector3(0.7, 0.1, 0.7), light, Lowpoly.GLOW, 0.8)
		_flash_parts.append(art.body(plate))
		_plates.append(plate)

func _reset_state() -> void:
	super()
	_paths.clear()
	_note = 0.0

func tick(dt: float, players: Array[Walker], fx: Effects, peaceful: bool) -> void:
	if not puppet:
		_remember(dt, players)
	super(dt, players, fx, peaceful)

func _remember(dt: float, players: Array[Walker]) -> void:
	_note -= dt
	if _note > 0.0:
		return
	_note += NOTE_GAP
	for walker in players:
		if not is_instance_valid(walker):
			continue
		var path: PackedVector3Array = _paths.get(walker.entity_id, PackedVector3Array())
		path.append(walker.position)
		if path.size() > int(MEMORY / NOTE_GAP) + 1:
			path.remove_at(0)
		_paths[walker.entity_id] = path

# Where someone was, some seconds ago.
func _was(walker: Walker, seconds: float) -> Vector3:
	var path: PackedVector3Array = _paths.get(walker.entity_id, PackedVector3Array())
	if path.is_empty() or seconds <= 0.0:
		return walker.position
	return path[clampi(path.size() - 1 - roundi(seconds / NOTE_GAP), 0, path.size() - 1)]

# It keeps to the open middle, clear of everything that stands on the board.
func _move(dt: float, victim: Walker) -> void:
	roam = maxf(HOLD, position.slide(Vector3.UP).length() - 8.0 * dt)
	super(dt, victim)

func _steps() -> int:
	return 1 if enraged else 0

# --- Choosing ------------------------------------------------------------

func _picks(_victim: Walker, distance: float) -> Array[String]:
	var picks: Array[String] = ["replay", "address", "broadcast", "link"]
	if distance < 24.0:
		picks.append_array(["overload", "overload"])
	return picks

func _windup(id: String) -> float:
	return {"replay": 0.7, "address": 0.6, "broadcast": 1.0, "link": 0.6, "overload": 0.6}[id]

func _begin(_id: String, _victim: Walker, _fx: Effects) -> void:
	_sent = 0

func _perform(id: String, _dt: float, victim: Walker, fx: Effects) -> bool:
	if not hazards or not volley_pool:
		return true
	match id:
		"replay": return _replay()
		"address": return _address(victim)
		"broadcast": return _broadcast(fx)
		"link": return _link()
		"overload": return _overload()
	return true

# Whether the next part is due. It says so once for each.
func _due(gap: float) -> bool:
	if act_age + 0.0001 < _sent * gap:
		return false
	_sent += 1
	return true

# --- Attacks -------------------------------------------------------------

# It starts from where they were a while ago and catches up with where they are.
func _replay() -> bool:
	var count := REPLAY_STRIKES + 4 * _steps()
	if _due(REPLAY_GAP):
		var back := MEMORY * maxf(0.0, 1.0 - float(_sent - 1) / (REPLAY_STRIKES - 1))
		for walker in targets():
			hazards.spawn_strike(floor_under(_was(walker, back)), REPLAY_RADIUS, REPLAY_WARNING, 4.0, scaled_damage(REPLAY_DAMAGE))
	return _sent >= count

# A chessboard without its corners. The half under the target goes first.
func _address(victim: Walker) -> bool:
	if _due(CELL_GAP):
		if _sent == 1:
			_middle_cell = floor_under(victim.position)
			_cells(0, CELL_WARNING)
			_cells(1, CELL_WARNING + CELL_GAP)
		elif _sent == 3 and enraged:
			# Its first cells are spent by now, so there is room for them again.
			_cells(0, CELL_WARNING)
	return _sent >= 2 + _steps()

func _cells(half: int, warning: float) -> void:
	for x in range(-2, 3):
		for z in range(-2, 3):
			if absi(x) + absi(z) == 4 or posmod(x + z, 2) != half:
				continue
			var at := _middle_cell + Vector3(x, 0, z) * CELL
			if inside_arena(at, 0.5).distance_to(at) < 0.1:
				hazards.spawn_strike(floor_under(at + Vector3.UP * 0.5), CELL_RADIUS, warning, 4.0, scaled_damage(CELL_DAMAGE))

# Low, high, and low again once it is angry.
func _broadcast(fx: Effects) -> bool:
	if _due(LINE_GAP):
		var lift := LINE_LOW if _sent % 2 == 1 else LINE_HIGH
		for walker in targets():
			var level := floor_under(walker.position).y + lift
			var offset := (walker.position - position).slide(Vector3.UP)
			var way := offset.normalized() if offset.length() > 0.5 else facing
			var from := Vector3(position.x, level, position.z) + way * minf(3.0, offset.length() * 0.3)
			# Side by side where they reach the target, so there is no gap to stand in.
			var away := maxf(8.0, offset.length() - 3.0)
			var side := way.cross(Vector3.UP)
			for i in LINE_BOLTS:
				var across := (i - (LINE_BOLTS - 1) * 0.5) * LINE_STEP
				volley_pool.fire_bolt(from, (way * away + side * across).normalized() * LINE_SPEED, scaled_damage(LINE_DAMAGE), 0.44, 5.0)
		if fx:
			fx.audio.spatial("volley", middle(), -5, &"Enemies", 0.7 if lift == LINE_LOW else 1.0)
	return _sent >= 2 + _steps()

# Each fence stands across the last one.
func _link() -> bool:
	if _due(LINK_GAP):
		for walker in targets():
			var at := floor_under(walker.position)
			var flat := (at - position).slide(Vector3.UP)
			var away := flat.normalized() if flat.length_squared() >= 0.0001 else facing
			var way := away if _sent % 2 == 0 else away.cross(Vector3.UP)
			hazards.spawn_fence(at - way * LINK_HALF, at + way * LINK_HALF, LINK_WARNING, LINK_LIVE, scaled_damage(LINK_DAMAGE))
	return _sent >= 2 + _steps()

func _overload() -> bool:
	if _sent == 0:
		_sent = 1
		_blast_at = floor_under(position + Vector3.DOWN * (float_height - 1.0))
		hazards.spawn_strike(_blast_at, BLAST_RADIUS, BLAST_WARNING, 9.0, scaled_damage(BLAST_DAMAGE))
	elif act_age >= BLAST_WARNING + (_sent - 1) * RING_GAP:
		_sent += 1
		hazards.spawn_shockwave(_blast_at, RING_REACH, RING_SPEED, 1.2, 1.15, scaled_damage(RING_DAMAGE))
	return _sent >= 2 + _steps()

# --- Looks ---------------------------------------------------------------

# The cards fan out before anything goes off, and close up again after. A copy
# knows the attack only by its label.
func _animate(dt: float) -> void:
	# A copy is posed by the host.
	if puppet:
		return
	_spread = lerpf(_spread, 1.0 if threat_urgent else 0.0, 1.0 - exp(-6.0 * dt))
	_spin = wrapf(_spin + dt * (0.5 + 1.6 * _spread + (0.5 if enraged else 0.0)), 0.0, TAU)
	var flat := 1.0 if threat_label == "ADDRESS" or threat_label == "OVERLOAD" else 0.35
	for i in CARDS:
		var turn := Basis(Vector3.UP, _spin + TAU * i / CARDS)
		var out := 3.3 + 2.0 * _spread
		var bob := 0.35 * sin(elapsed * 1.4 + i * 1.9)
		_cards[i].transform = Transform3D(turn * Basis(Vector3.RIGHT, _spread * flat * 1.4), turn * Vector3(0, 4.2 + bob, -out))
	for i in PLATES:
		var turn := Basis(Vector3.UP, -_spin * 1.7 + TAU * i / PLATES)
		_plates[i].transform = Transform3D(turn * Basis(Vector3.RIGHT, 0.5), turn * Vector3(0, 6.6 - 1.2 * _spread + 0.2 * sin(elapsed * 2.2 + i), -2.6 - 0.8 * _spread))
	_heart.basis = Basis(Vector3.UP, elapsed * 1.3) * Basis(Vector3.RIGHT, elapsed * 0.7)
	_heart.scale = Vector3.ONE * (1.0 + 0.25 * _spread + 0.06 * sin(elapsed * 5.0))
	_head.position.y = 7.4 + 0.5 * _spread + 0.15 * sin(elapsed * 1.1)
	_head.rotation.y = sin(elapsed * 0.4) * 0.5
	_foot.position.y = 3.0 - 0.4 * _spread
	_foot.rotation.y = -elapsed * 0.6
