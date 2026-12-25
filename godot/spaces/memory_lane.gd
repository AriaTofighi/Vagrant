extends "res://spaces/realm.gd"

# A motherboard hanging in a green void. Chips, heat sinks and capacitors stand
# around an open middle and make three levels, at 5, 10 and 16 m. Electrical
# buses join them. A bus is the quick way round and also the danger, so every
# platform has a ramp, some steps or a jump as well.
#   North       the processor, with its heat sink behind
#   North-east  a tower with capacitors for steps
#   East        a chip on a chip
#   South-east  two giant capacitors
#   South       a memory controller, between rows of memory
#   South-west  three storeys of ramps
#   West        a bank of memory with a deck across it
#   North-west  a card on legs
const Rules = preload("res://spaces/memory_rules.gd")

const BOARD := Color("17472d")
const VOID := Color("0f3a24")
const SHADOW := Color("04110a")
const CHIP := Color("2b3532")
const CHIP_TOP := Color("3b4844")
const CARD := Color("1f6b43")
const TIN := Color("8c9f96")
const SLEEVE := Color("1f5560")
const PALE := Color("b9d8c4")
const EDGE := Color("7df0ac")
const CONTACT := Color("a8924c")
# How far a bus runs level onto the platform at its high end.
const TAIL := 5.0

var buses: Array[Rules.Bus] = []
var crate_spots: Array[Vector3] = [Vector3(13, 5, 85), Vector3(72, 16, 50), Vector3(-67, 16, 65), Vector3(70, 16, -68)]
# Floor with something low overhead, as x, z and how far it reaches.
var _low: Array[Vector3] = []

func _init() -> void:
	title = "Memory Lane"

func _make_districts() -> Districts:
	return Rules.new()

func _dress_space() -> void:
	haze(VOID, 0.0042)
	atmosphere.ambient_light_color = Color("8fd6b0")
	atmosphere.ambient_light_energy = 0.62
	sun.rotation_degrees = Vector3(-52.0, -152.0, 0.0)
	sun.light_color = Color("d6ffe6")
	sun.light_energy = 1.05

func _build_space() -> void:
	slab(Vector3.ZERO, Vector2(236, 236), BOARD, Lowpoly.CIRCUIT, 3.0)
	_build_north()
	_build_north_east()
	_build_east()
	_build_south_east()
	_build_south()
	_build_south_west()
	_build_west()
	_build_north_west()
	_build_floor_parts()
	_build_buses()

# --- Around the board ----------------------------------------------------

func _build_north() -> void:
	_chip(Vector3(0, 0, -74), Vector3(48, 5, 28))
	_way_up(Vector3(4, 0, -56), Vector3(20, 5, -56), 8.0)
	_way_up(Vector3(-4, 0, -56), Vector3(-20, 5, -56), 8.0)
	_go_round(Rect2(-24, -88, 48, 36))
	# The lower part of the heat sink is the middle level.
	_platform(Vector3(0, 5, -80), Vector3(22, 5, 12), TIN)
	for x in range(-10, 11, 2):
		art.box(Transform3D(Basis.IDENTITY, Vector3(x, 7.2, -73.8)), Vector3(0.5, 4.4, 0.5), CHIP)
	_rise(Vector3(-21, 5, -80), Vector3(-11, 10, -80), 6.0)
	_pads([Vector3(-12, 5, -67), Vector3(0, 5, -68), Vector3(12, 5, -67), Vector3(18, 5, -80),
		Vector3(-6, 10, -80), Vector3(0, 10, -80), Vector3(5, 10, -82)])
	# The rest of it stands over everything, and says which way is north.
	block(Vector3(0, 0, -98), Vector3(44, 26, 7), CHIP)
	for x in range(-22, 23, 4):
		art.box(Transform3D(Basis.IDENTITY, Vector3(x, 15, -98)), Vector3(0.9, 30, 10), TIN)

func _build_north_east() -> void:
	_chip(Vector3(60, 0, -58), Vector3(26, 5, 26))
	_way_up(Vector3(47, 0, -41.5), Vector3(69, 5, -41.5), 7.0)
	_go_round(Rect2(47, -71, 26, 33))
	_platform(Vector3(66, 5, -65), Vector3(14, 11, 12), CHIP)
	for y in 4:
		art.box(Transform3D(Basis.IDENTITY, Vector3(66, 7.0 + y * 2.4, -65)), Vector3(14.5, 1.1, 12.5), CONTACT)
	_capacitor(Vector3(50.5, 5, -47.5), 2.4, 2.2)
	_capacitor(Vector3(56.5, 5, -47.5), 2.4, 4.4)
	_capacitor(Vector3(63, 5, -48.5), 2.4, 6.6)
	_capacitor(Vector3(64, 5, -55.5), 2.4, 8.8)
	_pads([Vector3(50, 5, -58), Vector3(55, 5, -54), Vector3(54, 5, -60),
		Vector3(70, 16, -68), Vector3(65, 16, -69), Vector3(70, 16, -64)])

func _build_east() -> void:
	_chip(Vector3(82, 0, -2), Vector3(26, 5, 24))
	_way_up(Vector3(65.5, 0, 10), Vector3(65.5, 5, -10), 7.0)
	_go_round(Rect2(62, -14, 33, 24))
	_platform(Vector3(88, 5, -6), Vector3(12, 5, 14), CHIP)
	_capacitor(Vector3(73.5, 5, -10.5), 2.0, 1.8)
	_capacitor(Vector3(78.3, 5, -10.5), 2.0, 3.5)
	_pads([Vector3(73, 5, 0), Vector3(78, 5, -2), Vector3(84, 5, 6),
		Vector3(86, 10, -5), Vector3(91, 10, -7), Vector3(91, 10, -10)])

func _build_south_east() -> void:
	_chip(Vector3(58, 0, 54), Vector3(40, 2.4, 32))
	_way_up(Vector3(38, 0, 34.5), Vector3(52, 2.4, 34.5), 7.0, 26.0)
	_go_round(Rect2(38, 31, 40, 39))
	_capacitor(Vector3(49, 2.4, 50), 8.0, 7.6)
	_capacitor(Vector3(69, 2.4, 47), 7.0, 13.6)
	# Steps up to the first, and from there to the second.
	_capacitor(Vector3(64, 2.4, 64), 2.8, 2.0)
	_capacitor(Vector3(57.5, 2.4, 64.5), 2.8, 4.0)
	_capacitor(Vector3(51, 2.4, 62.5), 2.8, 5.9)
	_capacitor(Vector3(59.5, 2.4, 59), 2.2, 9.6)
	_capacitor(Vector3(67, 2.4, 59.5), 2.2, 11.6)
	_pads([Vector3(42, 2.4, 64), Vector3(72, 2.4, 63), Vector3(74, 2.4, 66),
		Vector3(49, 10, 54), Vector3(45, 10, 49), Vector3(48, 10, 50), Vector3(66, 16, 49), Vector3(69, 16, 49), Vector3(66, 16, 45)])

func _build_south() -> void:
	_chip(Vector3(4, 0, 80), Vector3(30, 5, 18))
	_way_up(Vector3(19, 0, 67), Vector3(-7, 5, 67), 8.0)
	_go_round(Rect2(-11, 63, 30, 26))
	_pads([Vector3(4, 5, 78), Vector3(0, 5, 84), Vector3(8, 5, 83), Vector3(-4, 5, 86)])
	for x: float in [-34.0, -26.0, -18.0]:
		_memory(Vector3(x, 0, 92), 16.0, 6.0)

func _build_south_west() -> void:
	_chip(Vector3(-56, 0, 56), Vector3(30, 5, 26))
	_way_up(Vector3(-41, 0, 39.5), Vector3(-67, 5, 39.5), 7.0)
	_go_round(Rect2(-71, 36, 30, 33))
	_platform(Vector3(-49, 5, 63), Vector3(16, 5, 12), CHIP)
	_rise(Vector3(-44, 5, 47), Vector3(-44, 10, 57), 6.0)
	_platform(Vector3(-64, 5, 62), Vector3(14, 11, 14), CHIP)
	_rise(Vector3(-45, 10, 61.5), Vector3(-57, 16, 61.5), 5.0)
	_pads([Vector3(-52, 5, 49), Vector3(-57, 5, 47), Vector3(-52, 5, 53),
		Vector3(-69, 16, 62), Vector3(-66, 16, 66), Vector3(-62, 16, 62.5)])

func _build_west() -> void:
	for x: float in [-52.0, -60.0, -68.0, -76.0]:
		_memory(Vector3(x, 0, 0), 24.0, 9.0)
	_platform(Vector3(-64, 9, 0), Vector3(30, 1, 10), TIN)
	_rise(Vector3(-99, 0, 0), Vector3(-79, 10, 0), 7.0)
	_pads([Vector3(-75, 10, 0), Vector3(-70, 10, -2), Vector3(-63, 10, 0), Vector3(-53, 10, 0)])

func _build_north_west() -> void:
	_platform(Vector3(-58, 8.8, -56), Vector3(20, 1.2, 16), CARD)
	for x: float in [-8.5, 8.5]:
		for z: float in [-6.5, 6.5]:
			block(Vector3(-58 + x, 0, -56 + z), Vector3(1.6, 8.8, 1.6), TIN)
	for spot: Vector3 in [Vector3(-3, 0, 3), Vector3(5, 0, -4)]:
		art.box(Transform3D(Basis.IDENTITY, Vector3(-58, 8.4, -56) + spot), Vector3(5, 0.8, 5), CHIP)
	_rise(Vector3(-88, 0, -56), Vector3(-68, 10, -56), 7.0)
	_pads([Vector3(-64, 10, -56), Vector3(-58, 10, -60), Vector3(-53, 10, -53), Vector3(-63, 10, -51)])

# Small cover, and what the open floor is marked with.
func _build_floor_parts() -> void:
	for at: Vector3 in [Vector3(-38, 0, -27), Vector3(40, 0, -26), Vector3(34, 0, 20), Vector3(-38, 0, 28)]:
		block(at, Vector3(7, 2.2, 4), CHIP)
		for side: float in [-1.0, 1.0]:
			art.box(Transform3D(Basis.IDENTITY, at + Vector3(side * 3.2, 1.12, 0)), Vector3(1.2, 2.3, 4.1), TIN)
	for at: Vector3 in [Vector3(-90, 0, -28), Vector3(-92, 0, 36), Vector3(98, 0, -40), Vector3(32, 0, 98), Vector3(-44, 0, -92), Vector3(94, 0, 34)]:
		_capacitor(at, 2.6, 5.5)
	for x: float in [33.0, 41.0]:
		_memory(Vector3(x, 0, -92), 16.0, 8.0)
	# White print round each part, as on a real board.
	for part: Rect2 in [Rect2(-26, -90, 52, 32), Rect2(45, -73, 30, 30), Rect2(67, -16, 30, 28), Rect2(36, 36, 44, 36),
			Rect2(-13, 69, 34, 22), Rect2(-73, 41, 34, 30), Rect2(-82, -15, 33, 30), Rect2(-70, -66, 24, 20)]:
		var middle := part.get_center()
		for side: float in [-1.0, 1.0]:
			_print(Vector3(middle.x, 0, middle.y + side * part.size.y * 0.5), Vector2(part.size.x, 0.3))
			_print(Vector3(middle.x + side * part.size.x * 0.5, 0, middle.y), Vector2(0.3, part.size.y))
	_print(Vector3(0, 0, 0), Vector2(6, 0.3))
	_print(Vector3(0, 0, 0), Vector2(0.3, 6))

func _build_buses() -> void:
	# Each group is spread round the board, so no turn closes off one side of it.
	_bus(0, Vector3(-22, 5, -68), Vector3(-50, 10, -58))
	_bus(0, Vector3(76, 5, 8), Vector3(54, 10, 46))
	_bus(0, Vector3(-66, 10, 3), Vector3(-66, 16, 57))
	_bus(1, Vector3(10, 10, -78), Vector3(61, 16, -66))
	_bus(1, Vector3(17, 5, 74), Vector3(45, 10, 54))
	_bus(1, Vector3(-58, 10, -3), Vector3(-58, 10, -50))
	_bus(2, Vector3(86, 10, -11), Vector3(69, 16, -61))
	_bus(2, Vector3(-9, 5, 80), Vector3(-59, 16, 67))
	_bus(2, Vector3(22, 5, -66), Vector3(49, 5, -66))
	# The long one crosses the whole board.
	_bus(3, Vector3(62, 16, -62), Vector3(-60, 16, 58), 5.0)
	_bus(3, Vector3(90, 10, -1), Vector3(71, 16, 42))
	# One set into each side of the open floor, where the machines have to cross.
	_bus(0, Vector3(28, 0, -42), Vector3(-28, 0, -42), 4.0)
	_bus(1, Vector3(-44, 0, -20), Vector3(-44, 0, 20), 4.0)
	_bus(2, Vector3(-26, 0, 42), Vector3(26, 0, 42), 4.0)
	_bus(3, Vector3(47, 0, 19), Vector3(47, 0, -19), 4.0)

# --- Parts ---------------------------------------------------------------

# A block to stand on, with a lit edge so it reads against the dark.
func _platform(foot: Vector3, size: Vector3, tint: Color) -> void:
	block(foot, size, tint, Lowpoly.PLAIN, 0.0, 0.0, foot.y < 1.0)
	var top := foot + Vector3.UP * size.y
	art.box(Transform3D(Basis.IDENTITY, top + Vector3.UP * 0.01), Vector3(size.x - 0.8, 0.02, size.z - 0.8), CHIP_TOP if tint == CHIP else tint, Lowpoly.PANEL)
	for side: float in [-1.0, 1.0]:
		var x := Vector3.RIGHT * side * size.x * 0.5
		var z := Vector3.BACK * side * size.z * 0.5
		art.box(Transform3D(Basis.IDENTITY, top + x + Vector3.DOWN * 0.2), Vector3(0.12, 0.16, size.z), EDGE, Lowpoly.GLOW, 0.8)
		art.box(Transform3D(Basis.IDENTITY, top + z + Vector3.DOWN * 0.2), Vector3(size.x, 0.16, 0.12), EDGE, Lowpoly.GLOW, 0.8)

# A chip on the board, with pins down two sides.
func _chip(foot: Vector3, size: Vector3) -> void:
	_platform(foot, size, CHIP)
	for side: float in [-1.0, 1.0]:
		var count := int(size.z / 3.0)
		for i in count:
			var z := (i + 0.5) * size.z / count - size.z * 0.5
			art.box(Transform3D(Basis.IDENTITY, foot + Vector3(side * (size.x * 0.5 + 0.35), size.y * 0.25, z)), Vector3(0.7, size.y * 0.5, 1.0), TIN)

func _capacitor(foot: Vector3, radius: float, height: float) -> void:
	var sides := 12 if radius < 4.0 else 20
	pillar(foot, radius, height, sides, SLEEVE)
	var top := foot + Vector3.UP * height
	art.prism(Transform3D(Basis.IDENTITY, top), radius * 0.9, radius * 0.9, 0.03, sides, TIN)
	art.prism(Transform3D(Basis.IDENTITY, top + Vector3.DOWN * 0.45), radius * 1.01, radius * 1.01, 0.2, sides, EDGE, Lowpoly.GLOW, 0.7)
	# The stripe that marks one leg, turned to the middle of the board.
	var inward := -foot.slide(Vector3.UP).normalized()
	art.box(Transform3D(Basis.looking_at(inward, Vector3.UP), foot + inward * radius * 0.98 + Vector3.UP * height * 0.45), Vector3(radius * 0.5, height * 0.8, 0.12), PALE)

# A memory module on edge in its slot, running north and south.
func _memory(foot: Vector3, length: float, height: float) -> void:
	block(foot, Vector3(2.2, height, length), CARD)
	art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * 0.4), Vector3(2.7, 0.8, length + 1.0), SHADOW)
	art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * 1.1), Vector3(2.3, 0.6, length - 1.0), CONTACT)
	art.box(Transform3D(Basis.IDENTITY, foot + Vector3.UP * height), Vector3(2.3, 0.12, length), EDGE, Lowpoly.GLOW, 0.6)
	var count := int(length / 4.0)
	for i in count:
		art.box(Transform3D(Basis.IDENTITY, foot + Vector3(0, height * 0.55, (i + 0.5) * length / count - length * 0.5)), Vector3(2.4, height * 0.5, 2.6), CHIP)

func _print(at: Vector3, size: Vector2) -> void:
	art.box(Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.01), Vector3(size.x, 0.02, size.y), PALE.darkened(0.35))

func _pads(spots: Array[Vector3]) -> void:
	for at in spots:
		drop_pad(at)

# A plain ramp along one axis. Machines go round the part they cannot fit under.
func _rise(from: Vector3, to: Vector3, width: float, route := true) -> void:
	# A little over the edge, so there is no seam to catch a foot on.
	ramp(from, to + (to - from).normalized() * 0.15, width, TIN.darkened(0.35), Lowpoly.GRATE)
	_shade(from, to, width)
	if from.y > 1.0 or not route:
		return
	var along := to - from
	var start := from + along * (0.9 / along.y)
	var end := from + along * minf(1.0, 5.4 / along.y)
	var size := (end - start).abs()
	register_obstacle((start + end) * 0.5, size + (Vector3(0, 0, width) if size.x > size.z else Vector3(width, 0, 0)))

# A ramp along the whole face of a chip, up to a landing at its corner. One that
# ran straight at the chip would leave corners for machines to get caught in.
func _way_up(from: Vector3, to: Vector3, width: float, landing := 4.0) -> void:
	_rise(from, to, width, false)
	var along := (to - from).slide(Vector3.UP).normalized()
	var across := Vector3(absf(along.z), 0, absf(along.x)) * width
	block((to + along * landing * 0.5).slide(Vector3.UP), along.abs() * landing + across + Vector3.UP * to.y, CHIP, Lowpoly.PLAIN, 0.0, 0.0, false)
	# Filled in below, in steps, so nothing walks in under it and gets stuck.
	var steps := ceili(to.y / 0.8)
	var tread := from.distance_to(Vector3(to.x, 0, to.z)) / steps
	for i in range(1, steps):
		var tall := to.y * i / steps - 0.84
		if tall > 0.1:
			block(from + along * tread * (i + 0.5), along.abs() * tread + across + Vector3.UP * tall, CHIP, Lowpoly.PLAIN, 0.0, 0.0, false)

# Machines go round a chip and its ramp as one thing. Any that end up on the ramp
# still know about the chip itself.
func _go_round(part: Rect2) -> void:
	var middle := part.get_center()
	register_obstacle(Vector3(middle.x, 0, middle.y), Vector3(part.size.x, 0, part.size.y))

# Nothing should drop in under something low.
func _shade(from: Vector3, to: Vector3, width: float) -> void:
	var steps := ceili(from.distance_to(to) / 2.0)
	for i in steps + 1:
		var at := from.lerp(to, float(i) / steps)
		if at.y > 0.1 and at.y < 7.0:
			_low.append(Vector3(at.x, width * 0.5 + 1.5, at.z))

func _bus(group: int, from: Vector3, to: Vector3, width := 6.0) -> void:
	var bus := Rules.Bus.new()
	bus.group = group
	bus.half = width * 0.5
	bus.points.append(from)
	if not is_equal_approx(from.y, to.y):
		# Level off before the platform, so there is no lip at the join.
		var back := (from - to).slide(Vector3.UP).normalized() * TAIL
		bus.points.append(to + back)
	bus.points.append(to)
	bus.measure()
	var shapes := Lowpoly.new(group)
	shapes.material.shader = Rules.BusPaint
	var raised := from.y > 0.5
	for i in bus.points.size() - 1:
		var a := bus.points[i]
		var b := bus.points[i + 1]
		var turn := Basis.looking_at(b - a, Vector3.UP)
		var thick := Rules.Bus.THICK if raised else 0.06
		var size := Vector3(width, thick, a.distance_to(b))
		var middle := (a + b) * 0.5
		# Drawn a little proud of the platforms it runs onto.
		shapes.box(Transform3D(turn, middle + turn.y * (0.04 - thick * 0.5)), size, TIN)
		if raised:
			var body := solid(middle - turn.y * thick * 0.5, size)
			body.basis = turn
			_shade(a, b, width)
	bus.paint = shapes.material
	bus.paint.set_shader_parameter("from_at", from)
	var flat := (to - from).slide(Vector3.UP)
	bus.paint.set_shader_parameter("way", flat.normalized())
	bus.paint.set_shader_parameter("reach", flat.length())
	_projection_surfaces.append(shapes.body(self))
	buses.append(bus)

func _build_spawn_points() -> void:
	super()
	ground_spawn_points.assign(ground_spawn_points.filter(func(at: Vector3) -> bool:
		return at.y > 1.0 or not _low.any(func(spot: Vector3) -> bool: return Vector2(at.x - spot.x, at.z - spot.z).length() < spot.y)))

# --- Out of reach --------------------------------------------------------

# The board ends a little past the wall. Beyond it there is only haze, and the
# shapes of other boards.
func _build_outside() -> void:
	for i in 40:
		art.box(Transform3D(Basis.IDENTITY, Vector3(-107.0 + i * 5.5, -0.6, 121.0)), Vector3(3.6, 1.4, 6.0), CONTACT)
	# It hangs by its corners.
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			art.prism(Transform3D(Basis.IDENTITY, Vector3(x * 110, 0, z * 110)), 4.0, 4.0, 3.0, 8, TIN)
			art.strip(Vector3(x * 110, 2, z * 110), Vector3(x * 150, 260, z * 150), 1.6, SHADOW, Lowpoly.PLAIN, 0.0)
	# Other boards, on edge and lying flat, with chips the size of buildings.
	for i in 9:
		var turn := Basis(Vector3.UP, TAU * i / 9.0 + 0.2)
		var far := 230.0 + 60.0 * (i % 3)
		var at := turn * Vector3(0, -30.0 + 55.0 * (i % 4), -far)
		var upright := i % 3 != 1
		var size := Vector3(130, 190, 6) if upright else Vector3(170, 6, 120)
		art.box(Transform3D(turn, at), size, SHADOW)
		for part in 4:
			var spot := Vector3(-42.0 + 28.0 * part, 0, 0)
			var bulk := Vector3(18, 22.0 + 9.0 * ((part + i) % 3), 18)
			spot += Vector3(0, -40.0 + 30.0 * ((part * 2 + i) % 4), 9) if upright else Vector3(0, 3.0 + bulk.y * 0.5, 0)
			art.box(Transform3D(turn, at + turn * spot), bulk, SHADOW)
		art.box(Transform3D(turn, at + turn * Vector3(0, 0, 3.4 if upright else 60.5)), Vector3(110, 0.7, 0.7), EDGE, Lowpoly.GLOW, 1.4)
