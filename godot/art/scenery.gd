extends Node3D

# Everything past the walls. Each Space stands in a place of its own, with one
# landmark big enough to steer by. None of it can be touched.
const MATTE := 0
const LIT := 1
const NEAR := 152.0

var _rng := RandomNumberGenerator.new()
var _batches := {}
var _shapes := {}
var _turning: Array[Array] = []
var _parent: Node3D = self

func build(place: String) -> void:
	_rng.seed = hash(place)
	_make_shapes()
	match place:
		"Loitering": _square()
		"Trespass": _estate()
		"Breaking In": _vault()
		"Resisting": _riot()
		"Eviction": _street()
	_flush()

func _process(dt: float) -> void:
	for part in _turning:
		(part[0] as Node3D).rotate_object_local(part[1], part[2] * dt)

# --- Pieces ---------------------------------------------------------------

func _make_shapes() -> void:
	var box := BoxMesh.new()
	var gable := PrismMesh.new()
	var drum := CylinderMesh.new()
	drum.top_radius = 0.5
	drum.bottom_radius = 0.5
	drum.height = 1.0
	drum.radial_segments = 14
	drum.rings = 0
	var cone := drum.duplicate() as CylinderMesh
	cone.top_radius = 0.0
	cone.radial_segments = 8
	var hip := drum.duplicate() as CylinderMesh
	hip.radial_segments = 4
	hip.top_radius = 0.22
	hip.bottom_radius = sqrt(0.5)
	var ball := SphereMesh.new()
	ball.radial_segments = 9
	ball.rings = 5
	_shapes = {"box": box, "gable": gable, "drum": drum, "cone": cone, "hip": hip, "ball": ball}

func put(shape: String, at: Vector3, size: Vector3, tint: Color, frame := Basis.IDENTITY, glow := MATTE) -> void:
	var key := [_parent, shape, glow]
	if not _batches.has(key):
		_batches[key] = []
	if shape == "hip":
		frame = frame * Basis(Vector3.UP, PI / 4)
		size = Vector3(size.x, size.y, size.z)
	_batches[key].append([Transform3D(frame.scaled_local(size), at), tint])

func _flush() -> void:
	for key: Array in _batches:
		var finish := StandardMaterial3D.new()
		finish.vertex_color_use_as_albedo = true
		finish.vertex_color_is_srgb = true
		finish.roughness = 0.92
		if key[2] == LIT:
			finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			finish.disable_fog = false
		var data := MultiMesh.new()
		data.transform_format = MultiMesh.TRANSFORM_3D
		data.use_colors = true
		data.mesh = _shapes[key[1]]
		data.instance_count = _batches[key].size()
		for i in data.instance_count:
			data.set_instance_transform(i, _batches[key][i][0])
			data.set_instance_color(i, _batches[key][i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = data
		node.material_override = finish
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(key[0] as Node3D).add_child(node)
	_batches.clear()

# A place on the circle, facing the middle. Local +Z looks inward.
func _spot(angle: float, distance: float) -> Transform3D:
	var out := Vector3(sin(angle), 0, -cos(angle))
	return Transform3D(Basis(Vector3.UP, -angle), out * distance)

func _pivot(at: Transform3D, axis := Vector3.ZERO, speed := 0.0) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	node.transform = at
	if speed != 0.0:
		_turning.append([node, axis, speed])
	return node

func _shade(tint: Color, by := 0.12) -> Color:
	var much := _rng.randf_range(-by, by)
	return tint.lightened(much) if much > 0.0 else tint.darkened(-much)

func _windows(spot: Transform3D, width: float, from: float, to: float, front: float, size: Vector2, gap: Vector2, dark: Color, lit: Color, share: float) -> void:
	var across := maxi(1, floori((width - gap.x) / gap.x))
	var y := from
	while y < to:
		for i in across:
			var on := _rng.randf() < share
			var at := spot * Vector3((i - (across - 1) * 0.5) * gap.x, y, front)
			put("box", at, Vector3(size.x, size.y, 0.7), lit if on else dark, spot.basis, LIT if on else MATTE)
		y += gap.y

# --- Loitering: a square full of shops, and a clock to be late by ---------

func _square() -> void:
	var walls: Array[Color] = [Color("d98f6c"), Color("e8c48f"), Color("c9705a"), Color("efe0c2"), Color("8fb3a4"), Color("dba65f")]
	var awnings: Array[Color] = [Color("2f8f8a"), Color("b8443f"), Color("e9d9b6"), Color("3a5f8f")]
	var angle := 0.0
	while angle < TAU - 0.05:
		var wide := _rng.randf_range(24, 38)
		var turn := wide / NEAR
		if absf(angle_difference(angle + turn * 0.5, 0.0)) > 0.17:
			var spot := _spot(angle + turn * 0.5, NEAR + _rng.randf_range(0, 10))
			_shop(spot, wide - 1.0, _rng.randf_range(24, 46), walls[_rng.randi() % walls.size()], awnings[_rng.randi() % awnings.size()])
		angle += turn
	# Roofs behind roofs.
	for i in 40:
		var spot := _spot(TAU * (i + _rng.randf_range(-0.3, 0.3)) / 40, _rng.randf_range(205, 260))
		var high := _rng.randf_range(40, 76)
		var wide := _rng.randf_range(22, 34)
		put("box", spot * Vector3(0, high * 0.5, 0), Vector3(wide, high, 24), _shade(walls[i % 6].lerp(Color("c9a7a0"), 0.35)), spot.basis)
		put("gable", spot * Vector3(0, high + 5, 0), Vector3(wide + 3, 10, 27), Color("9d5548"), spot.basis)
	_clock(_spot(0.0, 196))
	# Plane trees along the pavement.
	for i in 44:
		var spot := _spot(TAU * (i + 0.5) / 44, 137 + 4 * (i % 2))
		var tall := _rng.randf_range(9, 14)
		put("drum", spot * Vector3(0, tall * 0.5, 0), Vector3(1.1, tall, 1.1), Color("6f5344"))
		for j in 3:
			put("ball", spot * Vector3(_rng.randf_range(-3, 3), tall + j * 2.0, _rng.randf_range(-2, 2)), Vector3.ONE * _rng.randf_range(6, 9), _shade(Color("7f9a55")), spot.basis)

func _shop(spot: Transform3D, wide: float, high: float, wall: Color, awning: Color) -> void:
	var deep := 22.0
	var face := deep * 0.5
	put("box", spot * Vector3(0, high * 0.5, 0), Vector3(wide, high, deep), wall, spot.basis)
	put("box", spot * Vector3(0, 9.6, 0.4), Vector3(wide + 0.6, 1.4, deep + 0.8), Color("f3e7cf"), spot.basis)
	put("box", spot * Vector3(0, high, 0.6), Vector3(wide + 1.8, 1.8, deep + 1.6), Color("f3e7cf"), spot.basis)
	put("gable", spot * Vector3(0, high + 4.8, 0), Vector3(wide + 1, 8, deep), Color("a4584a"), spot.basis)
	put("box", spot * Vector3(wide * 0.28, high + 8, -2), Vector3(3, 9, 3), wall.darkened(0.25), spot.basis)
	put("box", spot * Vector3(0, 4.4, face), Vector3(wide * 0.86, 6.6, 0.8), Color("3c4a5a"), spot.basis)
	# Striped awning.
	var stripes := 8
	for i in stripes:
		put("box", spot * Vector3((i - 3.5) * wide * 0.9 / stripes, 7.9, face + 2.4), Vector3(wide * 0.9 / stripes, 0.5, 5.6), awning if i % 2 else Color("f6ecd8"), spot.basis * Basis(Vector3.RIGHT, 0.42))
	_windows(spot, wide, 14.5, high - 3, face, Vector2(3, 4.8), Vector2(6, 8), Color("54687a"), Color("ffe9b8"), 0.12)

func _clock(spot: Transform3D) -> void:
	var stone := Color("ead7b8")
	var dark := Color("8d5a4c")
	put("box", spot * Vector3(0, 14, 0), Vector3(46, 28, 34), stone.darkened(0.08), spot.basis)
	put("box", spot * Vector3(0, 62, 0), Vector3(27, 100, 27), stone, spot.basis)
	for x: float in [-1, 1]:
		put("box", spot * Vector3(x * 13, 62, 13), Vector3(4, 104, 4), dark, spot.basis)
		put("box", spot * Vector3(x * 16.4, 128, 14), Vector3(4, 48, 4), dark, spot.basis)
	for i in 5:
		put("box", spot * Vector3(0, 36 + i * 13, 13.6), Vector3(4, 8, 1), Color("4a5866"), spot.basis)
	put("box", spot * Vector3(0, 128, 0), Vector3(36, 40, 32), stone, spot.basis)
	put("box", spot * Vector3(0, 107, 0), Vector3(41, 3, 37), Color("f7ead0"), spot.basis)
	put("box", spot * Vector3(0, 149, 0), Vector3(43, 4, 39), Color("f7ead0"), spot.basis)
	put("hip", spot * Vector3(0, 168, 0), Vector3(40, 34, 36), Color("3f7f7c"), spot.basis)
	put("cone", spot * Vector3(0, 192, 0), Vector3(5, 18, 5), dark, spot.basis)
	# The face, and two hands that keep moving.
	var flat := spot.basis * Basis(Vector3.RIGHT, PI / 2)
	put("drum", spot * Vector3(0, 128, 16.4), Vector3(33, 1.6, 33), dark, flat)
	put("drum", spot * Vector3(0, 128, 17.0), Vector3(29.5, 1.6, 29.5), Color("fff6e2"), flat, LIT)
	for i in 12:
		var way := Basis(Vector3.BACK, TAU * i / 12)
		put("box", spot * (Vector3(0, 128, 18.1) + way * Vector3(0, 12.2, 0)), Vector3(1.6 if i % 3 == 0 else 0.8, 3.4, 0.5), Color("3b3540"), spot.basis * way)
	for hand: Array in [[Vector2(1.7, 8.2), 1.1, 0.02], [Vector2(1.1, 12.4), -0.5, 0.24]]:
		var pivot := _pivot(spot * Transform3D(Basis(Vector3.BACK, hand[1]), Vector3(0, 128, 18.8)), Vector3.BACK, -hand[2])
		_parent = pivot
		var long: Vector2 = hand[0]
		put("box", Vector3(0, long.y * 0.4, 0), Vector3(long.x, long.y, 0.5), Color("2d2833"))
		_parent = self

# --- Trespass: somebody else's garden -------------------------------------

func _estate() -> void:
	var leaf := Color("3f6b4c")
	# Rolling lawns, then a wall of poplars.
	for i in 26:
		var spot := _spot(TAU * i / 26, _rng.randf_range(196, 250))
		put("ball", spot * Vector3(0, -12, 0), Vector3(90, _rng.randf_range(40, 68), 80), _shade(Color("5f8a57"), 0.08), spot.basis)
	for i in 70:
		var angle := TAU * (i + _rng.randf_range(-0.3, 0.3)) / 70
		if absf(angle_difference(angle, 0.0)) < 0.34:
			continue
		var spot := _spot(angle, _rng.randf_range(158, 184))
		var tall := _rng.randf_range(34, 62)
		put("drum", spot * Vector3(0, 5, 0), Vector3(2, 10, 2), Color("4d3f3c"))
		put("ball", spot * Vector3(0, 6 + tall * 0.5, 0), Vector3(tall * 0.24, tall, tall * 0.24), _shade(leaf), spot.basis)
	# Clipped into shapes nobody asked for.
	for i in 20:
		var angle := TAU * (i + 0.5) / 20
		var spot := _spot(angle, 140)
		put("box", spot * Vector3(0, 4.5, 0), Vector3(6, 4, 6), Color("cfc8b6"), spot.basis)
		if i % 2:
			for j in 3:
				put("ball", spot * Vector3(0, 9.5 + j * 5.6, 0), Vector3.ONE * (8 - j * 2), _shade(leaf, 0.06))
		else:
			put("cone", spot * Vector3(0, 16, 0), Vector3(9, 20, 9), _shade(leaf, 0.06))
	# Iron railings on top of the wall.
	for i in 8:
		var spot := _spot(TAU * i / 8, 114.0 if i % 2 == 0 else 134.0)
		var long := 152.0 if i % 2 == 0 else 51.0
		put("box", spot * Vector3(0, 12, 0), Vector3(long, 0.35, 0.35), Color("27303a"), spot.basis)
		for j in floori(long / 3.0):
			var x := (j + 0.5) * 3.0 - long * 0.5
			put("box", spot * Vector3(x, 10.2, 0), Vector3(0.28, 5.4, 0.28), Color("27303a"), spot.basis)
			put("cone", spot * Vector3(x, 13.4, 0), Vector3(0.9, 1.6, 0.9), Color("27303a"), spot.basis)
	_manor(_spot(0.0, 212))

func _manor(spot: Transform3D) -> void:
	var stone := Color("c8bfae")
	var slate := Color("4a5568")
	put("ball", spot * Vector3(0, -8, 0), Vector3(210, 52, 110), Color("5f8a57"), spot.basis)
	for part: Array in [[0.0, 44.0, 58.0, 40.0], [-47.0, 52.0, 40.0, 30.0], [47.0, 52.0, 40.0, 30.0]]:
		var x: float = part[0]
		var wide: float = part[1]
		var top: float = part[2] + 16.0
		var deep: float = part[3]
		put("box", spot * Vector3(x, top * 0.5, 0), Vector3(wide, top, deep), stone, spot.basis)
		put("box", spot * Vector3(x, top, 0), Vector3(wide + 3, 2.4, deep + 3), Color("ece4d2"), spot.basis)
		put("hip", spot * Vector3(x, top + 10, 0), Vector3(wide + 2, 19, deep + 2), slate, spot.basis)
		_windows(Transform3D(spot.basis, spot * Vector3(x, 0, 0)), wide, 26, top - 5, deep * 0.5, Vector2(3.4, 7), Vector2(8, 13), Color("38465a"), Color("ffdc96"), 0.45)
	for x: float in [-78, 78]:
		put("drum", spot * Vector3(x, 44, 4), Vector3(22, 88, 22), stone.darkened(0.06), spot.basis)
		put("cone", spot * Vector3(x, 101, 4), Vector3(28, 30, 28), slate, spot.basis)
		put("box", spot * Vector3(x, 68, 15), Vector3(4, 9, 1), Color("ffdc96"), spot.basis, LIT)
	# Portico
	for i in 6:
		put("drum", spot * Vector3((i - 2.5) * 7, 32, 25), Vector3(3, 32, 3), Color("f2ebdc"), spot.basis)
	put("gable", spot * Vector3(0, 55, 24), Vector3(46, 13, 10), Color("ece4d2"), spot.basis)
	put("box", spot * Vector3(0, 23, 21), Vector3(8, 14, 1), Color("7b2f35"), spot.basis)

# --- Breaking In: the inside of the biggest safe there is -----------------

func _vault() -> void:
	var steel := Color("51677c")
	var frame := Color("2c3a4c")
	var brass := Color("a87c4a")
	const SIDES := 16
	const RADIUS := 158.0
	var span := 2.0 * RADIUS * tan(PI / SIDES)
	for i in SIDES:
		var spot := _spot(TAU * i / SIDES, RADIUS)
		put("box", spot * Vector3(0, 70, -3), Vector3(span + 1, 144, 4), frame, spot.basis)
		put("box", _spot(TAU * (i + 0.5) / SIDES, RADIUS + 2) * Vector3(0, 70, 0), Vector3(7, 144, 9), Color("6f8496"), _spot(TAU * (i + 0.5) / SIDES, 1).basis)
		for level in 3:
			put("box", spot * Vector3(0, 8 + level * 44, 1), Vector3(span, 2.6, 7), brass, spot.basis)
			put("box", spot * Vector3(0, 6.2 + level * 44, 3.4), Vector3(span * 0.7, 0.8, 1.2), Color("cfeaff"), spot.basis, LIT)
		if i == 0:
			continue
		# Wall upon wall of private boxes.
		for row in 9:
			for col in 6:
				var y := 17.0 + row * 9.4 + (8.0 if row > 3 else 0.0) + (4.0 if row > 7 else 0.0)
				var x := (col - 2.5) * (span - 5) / 6
				var out := 2.6 if _rng.randf() < 0.06 else 0.0
				put("box", spot * Vector3(x, y, out), Vector3(8.7, 8.2, 1.6 + out * 2), _shade(steel, 0.10), spot.basis)
				put("box", spot * Vector3(x, y - 1.6, 1.2 + out * 2), Vector3(2.4, 0.7, 0.6), brass, spot.basis)
	# Girders overhead, with daylight nowhere.
	for i in SIDES:
		var spot := _spot(TAU * i / SIDES, 92)
		put("box", spot * Vector3(0, 142, 0), Vector3(5, 7, 138), frame, spot.basis)
	for i in 24:
		var spot := _spot(TAU * i / 24, 62)
		put("box", spot * Vector3(0, 138, 0), Vector3(16.6, 3, 5), Color("d8efff"), spot.basis, LIT)
	put("drum", Vector3(0, 148, 0), Vector3(330, 4, 330), Color("1a2433"))
	_door(_spot(0.0, 150))

func _door(spot: Transform3D) -> void:
	var flat := Basis(Vector3.RIGHT, PI / 2)
	var steel := Color("8fa3b3")
	var brass := Color("c08a4e")
	put("drum", spot * Vector3(0, 62, 0), Vector3(118, 10, 118), Color("36475a"), spot.basis * flat)
	var pivot := _pivot(spot * Transform3D(Basis.IDENTITY, Vector3(0, 62, 4)), Vector3.BACK, 0.03)
	_parent = pivot
	put("drum", Vector3(0, 0, 2), Vector3(104, 8, 104), steel, flat)
	put("drum", Vector3(0, 0, 6), Vector3(88, 3, 88), Color("5d7386"), flat)
	put("drum", Vector3(0, 0, 8), Vector3(50, 3, 50), steel, flat)
	for i in 24:
		var way := Basis(Vector3.BACK, TAU * i / 24)
		put("drum", way * Vector3(0, 47.5, 7), Vector3(4.4, 4, 4.4), brass, flat)
	for i in 12:
		var way := Basis(Vector3.BACK, TAU * i / 12)
		put("box", way * Vector3(0, 34, 9), Vector3(4, 22, 3.4), Color("aab9c4"), way)
	_parent = self
	# The wheel turns the other way.
	_parent = _pivot(spot * Transform3D(Basis.IDENTITY, Vector3(0, 62, 18)), Vector3.BACK, -0.16)
	for i in 5:
		var way := Basis(Vector3.BACK, TAU * i / 5)
		put("box", way * Vector3(0, 10, 0), Vector3(2.4, 21, 2.4), brass, way)
		put("ball", way * Vector3(0, 21, 0), Vector3.ONE * 5, brass)
	put("drum", Vector3.ZERO, Vector3(12, 5, 12), brass, flat)
	_parent = self

# --- Resisting: the city has had enough -----------------------------------

func _riot() -> void:
	var concrete := Color("6d5b5e")
	var dark := Color("33282f")
	# Tower blocks with half their windows burning.
	for i in 46:
		var angle := TAU * (i + _rng.randf_range(-0.25, 0.25)) / 46
		var close := i % 2 == 0
		var spot := _spot(angle, _rng.randf_range(170, 190) if close else _rng.randf_range(220, 270))
		if absf(angle_difference(angle, 0.0)) < 0.22:
			continue
		var wide := _rng.randf_range(18, 30)
		var high := _rng.randf_range(34, 72) if close else _rng.randf_range(70, 130)
		var lean := Basis(Vector3.BACK, _rng.randf_range(-0.05, 0.05))
		var face := Transform3D(spot.basis * lean, spot.origin)
		put("box", face * Vector3(0, high * 0.5 - 2, 0), Vector3(wide, high, 18), _shade(dark if i % 3 else concrete), face.basis)
		if close:
			_windows(face, wide, 10, high - 4, 9.0, Vector2(2.6, 2.4), Vector2(5, 6.5), Color("1f1a22"), Color("ff8a4a"), 0.22)
		# Bitten off at the top.
		for j in 3:
			put("box", face * Vector3((j - 1) * wide * 0.33, high + _rng.randf_range(-1, 5), 0), Vector3(wide * 0.3, 9, 16), _shade(dark), face.basis * Basis(Vector3.BACK, _rng.randf_range(-0.2, 0.2)))
	# Smoke, leaning with the wind.
	for i in 9:
		var spot := _spot(TAU * (i + 0.4) / 9, 215)
		for j in 11:
			var puff := 14.0 + j * 5.0
			put("ball", spot.origin + Vector3(j * j * 0.75, 40 + j * 15, 0), Vector3(puff, puff * 1.1, puff), Color("2b2127").lerp(Color("6a3f40"), j / 14.0))
	# A prison wall with its searchlights still working.
	for i in 12:
		var spot := _spot(TAU * i / 12, 146)
		put("box", spot * Vector3(0, 9, 0), Vector3(79, 20, 5), concrete, spot.basis)
		put("box", spot * Vector3(0, 19.5, 0), Vector3(79, 1.6, 7), concrete.darkened(0.25), spot.basis)
		var tower := _spot(TAU * (i + 0.5) / 12, 150)
		put("box", tower * Vector3(0, 17, 0), Vector3(9, 34, 9), concrete.darkened(0.12), tower.basis)
		put("box", tower * Vector3(0, 36, 0), Vector3(14, 7, 14), dark, tower.basis)
		put("hip", tower * Vector3(0, 42, 0), Vector3(17, 6, 17), Color("7a3a34"), tower.basis)
		put("box", tower * Vector3(0, 36.5, 6.9), Vector3(9, 2.6, 1), Color("ffcfa0"), tower.basis, LIT)
	_fist(_spot(0.0, 205))

func _fist(spot: Transform3D) -> void:
	var stone := Color("a8887e")
	var crack := Color("7d625d")
	put("box", spot * Vector3(0, 9, 0), Vector3(88, 26, 60), crack, spot.basis)
	put("box", spot * Vector3(0, 24, 0), Vector3(66, 8, 46), stone, spot.basis)
	put("drum", spot * Vector3(0, 60, 0), Vector3(36, 74, 34), stone, spot.basis)
	put("drum", spot * Vector3(0, 82, 0), Vector3(41, 7, 39), crack, spot.basis)
	put("box", spot * Vector3(0, 114, 0), Vector3(50, 40, 34), stone, spot.basis)
	for i in 4:
		var x := (i - 1.5) * 12.8
		put("box", spot * Vector3(x, 126 + (2.0 if i in [1, 2] else 0.0), 17), Vector3(11.8, 21, 19), stone.lightened(0.05 * (i % 2)), spot.basis * Basis(Vector3.RIGHT, 0.12))
		put("box", spot * Vector3(x, 109, 23), Vector3(11.4, 16, 12), stone.darkened(0.06), spot.basis * Basis(Vector3.RIGHT, -0.18))
	put("box", spot * Vector3(4, 101, 27), Vector3(40, 11, 13), stone.lightened(0.05), spot.basis * Basis(Vector3.BACK, 0.18))
	# A broken chain still hangs off the wrist.
	for i in 6:
		put("box", spot * Vector3(23 + i * 1.6, 78 - i * 8.4, 12), Vector3(7 if i % 2 else 2.4, 9.6, 2.4 if i % 2 else 7), Color("40363e"), spot.basis)

# --- Eviction: every house belongs to them --------------------------------

func _street() -> void:
	var walls: Array[Color] = [Color("4c4a78"), Color("5d4b78"), Color("3d4a72"), Color("6b4f70"), Color("46587c")]
	for ring in 3:
		var angle := 0.0
		var out: float = [150.0, 188.0, 236.0][ring]
		while angle < TAU - 0.04:
			var wide := _rng.randf_range(17, 27) * (1.0 + ring * 0.25)
			var turn := wide / out
			var middle := angle + turn * 0.5
			angle += turn
			if ring > 0 and absf(angle_difference(middle, 0.0)) < 0.24:
				continue
			_house(_spot(middle, out), wide, _rng.randf_range(26, 44) * (1.0 + ring * 0.62), walls[_rng.randi() % 5], ring)
	# Theirs is the one on the hill.
	var spot := _spot(0.0, 224)
	put("ball", spot * Vector3(0, 0, 0), Vector3(150, 90, 90), Color("2b2a4a"), spot.basis)
	for part: Array in [[0.0, 34.0, 118.0, 0.05], [-27.0, 26.0, 88.0, -0.08], [27.0, 24.0, 96.0, 0.10]]:
		_house(Transform3D(spot.basis, spot * Vector3(part[0], 30, 6)), part[1], part[2] - 20.0, Color("6a2f49"), 3, part[3])
	# Bunting made of notices.
	for i in 24:
		var at := _spot(TAU * i / 24, 142)
		put("box", at * Vector3(0, 9, 0), Vector3(0.6, 18, 0.6), Color("2a2743"))
		put("box", at * Vector3(0, 16.5, 1.4), Vector3(4.6, 6, 0.3), Color("d9d1c6"), at.basis * Basis(Vector3.BACK, _rng.randf_range(-0.16, 0.16)))
		put("box", at * Vector3(0, 17.2, 1.7), Vector3(3.2, 1.1, 0.2), Color("9c3044"), at.basis)

func _house(spot: Transform3D, wide: float, high: float, wall: Color, ring: int, tilt := INF) -> void:
	var lean := _rng.randf_range(-0.07, 0.07) if is_inf(tilt) else tilt
	var face := Transform3D(spot.basis * Basis(Vector3.BACK, lean) * Basis(Vector3.RIGHT, 0.05), spot.origin)
	var deep := 18.0
	var low := high * 0.62
	put("box", face * Vector3(0, low * 0.5 - 2, 0), Vector3(wide - 2, low + 4, deep), wall, face.basis)
	# Upper floors jut out over the street.
	put("box", face * Vector3(0, low + high * 0.19, 1.6), Vector3(wide + 1, high * 0.38, deep + 3), wall.lightened(0.07), face.basis)
	put("box", face * Vector3(0, low, 1.8), Vector3(wide + 2, 1.4, deep + 4.4), wall.darkened(0.4), face.basis)
	put("gable", face * Vector3(0, high + wide * 0.36, 1.6), Vector3(wide + 5, wide * 0.72, deep + 6), Color("23223c"), face.basis)
	put("box", face * Vector3(wide * 0.3, high + wide * 0.5, 0), Vector3(3, wide * 0.6, 3), wall.darkened(0.3), face.basis * Basis(Vector3.BACK, -lean * 2))
	if ring != 2:
		_windows(face, wide - 2, 8, low - 3, deep * 0.5, Vector2(2.8, 4.4), Vector2(6, 9), Color("1e1d36"), Color("ffc46b"), 0.42)
		_windows(face, wide, low + 6, high - 1, deep * 0.5 + 3.1, Vector2(3, 4.6), Vector2(7, 9), Color("1e1d36"), Color("ffc46b"), 0.55)
