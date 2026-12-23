extends Node3D

# Walls that take turns. While one set stands, the other lies flush with the
# floor. The outline of a wall lights up before it moves, and a rising wall
# throws whoever is on top of it into the air.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Enemy = preload("res://combat/enemy.gd")
const Effects = preload("res://combat/effects.gd")
const Districts = preload("res://combat/districts.gd")
const HEIGHT := 9.0
const PERIOD := 13.0
const WARNING := 2.0
const TRAVEL := 0.65
const THROW := 21.0
# What a rising wall does to a machine standing on it.
const HEAVE := 160
const HEAVE_STUN := 1.0

class Wall:
	var body: StaticBody3D
	var shape: CollisionShape3D
	var at := Vector3.ZERO
	var size := Vector3.ONE
	var side := 0
	var footprint := AABB()
	var lines: MeshInstance3D
	# Whoever it has already thrown this time.
	var thrown: Array[int] = []
	# 0 is flush with the floor and 1 is standing.
	var raised := 0.0

var walls: Array[Wall] = []
var standing := 0
var running := false
var shifts := 0
var _clock := 0.0
var _moving := false
# Whoever asked for the last change, by peer.
var _by := 0
var _routes: Array[AABB] = []
var _lit: StandardMaterial3D
var _dim: StandardMaterial3D

func _init() -> void:
	_lit = Kit.material(Kit.CORAL, 3.0).duplicate()
	_dim = Kit.material(Kit.CORAL, 0.5).duplicate()

# at is on the floor, under the middle of the wall. routes is the map's list of
# obstacles, which machines path around.
func add(at: Vector3, size: Vector2, side: int, footprint: AABB, routes: Array[AABB]) -> void:
	_routes = routes
	var wall := Wall.new()
	wall.at = at
	wall.size = Vector3(size.x, HEIGHT, size.y)
	wall.side = side
	wall.footprint = footprint
	wall.body = StaticBody3D.new()
	add_child(wall.body)
	wall.shape = Kit.hull(wall.body, Vector3.ZERO, wall.size)
	Kit.box(wall.body, Vector3.ZERO, wall.size, Color("6d6a78"))
	Kit.box(wall.body, Vector3.UP * (HEIGHT * 0.5 - 0.35), wall.size * Vector3(1, 0, 1) + Vector3(0.06, 0.5, 0.06), Kit.GOLD if side == 0 else Kit.CYAN, 0.8)
	wall.lines = MeshInstance3D.new()
	wall.lines.mesh = _outline(size)
	wall.lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wall.lines.position = at + Vector3.UP * 0.05
	add_child(wall.lines)
	walls.append(wall)

func _outline(size: Vector2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	for i in 4:
		var long := i < 2
		var sign_of := 1.0 if i % 2 else -1.0
		box.size = Vector3(size.x + 0.7, 0.08, 0.3) if long else Vector3(0.3, 0.08, size.y + 0.7)
		var at := Vector3(0, 0, sign_of * (size.y * 0.5 + 0.2)) if long else Vector3(sign_of * (size.x * 0.5 + 0.2), 0, 0)
		tool.append_from(box, 0, Transform3D(Basis.IDENTITY, at))
	return tool.commit()

# Start with one set up, or with every wall down until run() is called.
func reset(start := true) -> void:
	running = start
	standing = 0
	shifts = 0
	_clock = 0.0
	_moving = false
	for wall in walls:
		_routes.erase(wall.footprint)
		wall.raised = 1.0 if start and wall.side == standing else 0.0
		if wall.raised > 0.0:
			_routes.append(wall.footprint)
		_place(wall)
	_light()

func run() -> void:
	if not running:
		running = true
		# Go straight to the warning for the first set.
		standing = 1
		_clock = PERIOD - WARNING
		_light()

# Change places at once, without the warning.
func shift_now(by := 0) -> void:
	if running and not _moving:
		_clock = PERIOD
		_by = by

func warning() -> bool:
	return running and _clock >= PERIOD - WARNING

func _light() -> void:
	for wall in walls:
		wall.lines.material_override = _lit if warning() or _moving else _dim

func _place(wall: Wall) -> void:
	wall.body.position = wall.at + Vector3.UP * (HEIGHT * (wall.raised - 0.5) - 0.02)
	wall.shape.disabled = wall.raised <= 0.0

func tick(dt: float, players: Array[Walker], machines: Array, fx: Effects = null) -> void:
	if not running:
		return
	var warned := warning()
	_clock += dt
	if warning() and not warned:
		_light()
		if fx:
			fx.audio.play("servo", -9, &"Enemies", 0.6)
	if _clock >= PERIOD:
		_clock -= PERIOD
		standing = 1 - standing
		shifts += 1
		_moving = true
		_light()
		for wall in walls:
			# Machines plan around the new layout from the first step.
			_routes.erase(wall.footprint)
			wall.thrown.clear()
			if wall.side == standing:
				_routes.append(wall.footprint)
			else:
				_let_go(wall, players)
		if fx:
			fx.audio.play("stomp", -7, &"Impacts", 0.7)
	if not _moving:
		return
	_moving = false
	for wall in walls:
		var goal := 1.0 if wall.side == standing else 0.0
		if wall.raised == goal:
			continue
		wall.raised = move_toward(wall.raised, goal, dt / TRAVEL)
		_moving = _moving or wall.raised != goal
		_place(wall)
		if goal > 0.0:
			_lift(wall, players, machines.duplicate(), fx)
	if not _moving:
		_by = 0
		_light()

# Counts through every change of wall, so one number says it all.
func clock() -> float:
	return shifts * PERIOD + _clock

# Follow someone else's clock. Small differences are left alone, and a change
# of wall is always played out rather than jumped to.
func set_clock(at: float) -> void:
	if not running or absf(at - clock()) < 0.08:
		return
	if floori(at / PERIOD) == shifts:
		_clock = at - shifts * PERIOD
	elif at > clock():
		_clock = PERIOD

func top(wall: Wall) -> float:
	return wall.at.y + HEIGHT * wall.raised - 0.02

func _over(wall: Wall, at: Vector3, margin: float) -> bool:
	return absf(at.x - wall.at.x) < wall.size.x * 0.5 + margin and absf(at.z - wall.at.z) < wall.size.z * 0.5 + margin

# Carry everything on top instead of closing around it.
func _lift(wall: Wall, players: Array[Walker], machines: Array, fx: Effects) -> void:
	var height := top(wall)
	for walker in players:
		if _over(wall, walker.position, 0.38) and walker.position.y < height + 0.3 and walker.position.y > wall.at.y - 1.0:
			walker.position.y = height + 0.02
			walker.velocity.y = maxf(walker.velocity.y, THROW if wall.raised >= 1.0 else HEIGHT / TRAVEL)
	for machine in machines:
		if is_instance_valid(machine) and machine.hp > 0 and _over(wall, machine.position, 0.9) and machine.position.y < height + 0.3 and machine.position.y > wall.at.y - 1.0:
			machine.position.y = height + (1.4 if machine.flying else 0.02)
			machine.velocity.y = maxf(machine.velocity.y, 6.0)
			if not machine.puppet and not wall.thrown.has(machine.get_instance_id()):
				wall.thrown.append(machine.get_instance_id())
				machine.velocity.y = 15.0
				Districts.batter(machine, HEAVE, Vector3.ZERO, _by, fx, HEAVE_STUN)

# A hook cannot hold on to a wall that has gone into the floor.
func _let_go(wall: Wall, players: Array[Walker]) -> void:
	for walker in players:
		if walker.hook.active and _over(wall, walker.hook.point, 0.4) and walker.hook.point.y < top(wall) + 0.4:
			walker.hook.detach(walker)
