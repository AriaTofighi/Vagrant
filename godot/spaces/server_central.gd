extends "res://spaces/realm.gd"

# Server Central. A hall of racks taller than the light reaches, around an open
# floor. One quarter is built four times over, so the four sides differ only in
# what stands at the end of them:
#   North  a pale tower with three bright seams
#   West   a trunk of cables that comes down out of the dark
#   South  racks and nothing else
#   East   three cooling stacks
# Walkways run round the outer half on two levels. The lower one is a square and
# the upper one two long arcs, with gaps to jump in both.
const Rules = preload("res://spaces/server_rules.gd")
const RACK := Color("2c3443")
const RACK_COLD := Color("3b4657")
const STEEL := Color("46515f")
const FLOOR := Color("616d7e")
const PALE := Color("a7b4c4")
const DECK := Color("6d7b8c")
const LIGHT := Color("bfe8ff")
const FOG := Color("0d1420")
const LOW := 7.0
const HIGH := 13.0
# How far out the ring of racks starts, on the straight sides and the corners.
const RING := 97.0
const RING_CORNER := 111.0
const DARK := 72.0

func _init() -> void:
	title = "Server Central"

func _make_districts() -> Districts:
	return Rules.new()

func _dress_space() -> void:
	haze(FOG, 0.0055)
	# The racks fade out on the way up, so nobody finds the ceiling.
	atmosphere.fog_height = 24.0
	atmosphere.fog_height_density = -0.03
	atmosphere.ambient_light_color = Color("9db4d6")
	atmosphere.ambient_light_energy = 0.75
	sun.rotation_degrees = Vector3(-66.0, 24.0, 0.0)
	sun.light_color = Color("d6e6ff")
	sun.light_energy = 1.05

func _build_space() -> void:
	slab(Vector3.ZERO, Vector2(ARENA_HALF, ARENA_HALF) * 2.0, FLOOR, Lowpoly.PANEL)
	# A pale plate marks the open middle, and a lane leads out along each axis.
	var eighth := Basis(Vector3.UP, PI / 8.0)
	art.prism(Transform3D(eighth, Vector3.UP * 0.01), 37.0, 37.0, 0.03, 8, PALE, Lowpoly.PANEL)
	art.prism(Transform3D(eighth, Vector3.UP * 0.02), 18.0, 18.0, 0.04, 8, STEEL, Lowpoly.GRATE)
	_build_rails()
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_build_side(i, frame)
		_build_corner(i, frame)
		_build_ring(i, frame)

# What the laser emitters run along.
func _build_rails() -> void:
	var track := Rules.TRACK
	var cut := Rules.TRACK_CUT - track
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		for off: float in [-0.7, 0.7]:
			var out := track + off
			art.strip(frame * Vector3(-cut, 0.1, -out), frame * Vector3(cut, 0.1, -out), 0.22, RACK, Lowpoly.PLAIN, 0.0)
			art.strip(frame * Vector3(cut, 0.1, -out), frame * Vector3(out, 0.1, -cut), 0.22, RACK, Lowpoly.PLAIN, 0.0)

# --- One quarter ---------------------------------------------------------

func _build_side(i: int, frame: Basis) -> void:
	var yaw := i * PI * 0.5
	art.box(Transform3D(frame, frame * Vector3(0, 0.02, -64)), Vector3(10, 0.03, 54), PALE, Lowpoly.PANEL)
	# On the floor: a tall rack, a low one to vault, and one between the walkways.
	_rack(frame * Vector3(-20, 0, -47), Vector3(12, 22, 5), yaw)
	block(frame * Vector3(24, 0, -47), Vector3(8, 2.2, 4), STEEL, Lowpoly.RACK, 0.0, yaw)
	_rack(frame * Vector3(18, 0, -73), Vector3(12, 10.5, 4), yaw)
	for x: float in [-23.0, -20.0, -17.0]:
		_cable(frame * Vector3(x, 22, -47), frame * Vector3(x * 1.6, 44, -100), 0.45)
	_vent(frame * Vector3(-20, 0, -53), frame)

	# The lower walkway, with a ramp up to it from the middle.
	_deck(frame, Vector3(0, LOW, -64), Vector2(64, 8), yaw)
	ramp(frame * Vector3(10, 0, -47), frame * Vector3(10, LOW, -60), 7.0, DECK, Lowpoly.GRATE)
	# Machines go round the end that is too low to walk under.
	register_obstacle(frame * Vector3(10, 1, -51), (frame * Vector3(7, 2, 8)).abs())
	for x: float in [-27.0, 0.0, 26.0]:
		drop_pad(frame * Vector3(x, LOW, -64))

	# The upper one, reached from the lower.
	_deck(frame, Vector3(0, HIGH, -82), Vector2(56, 8), yaw)
	ramp(frame * Vector3(-12, LOW, -68), frame * Vector3(-12, HIGH, -78), 7.0, DECK, Lowpoly.GRATE)
	for x: float in [-22.0, -8.0, 6.0]:
		drop_pad(frame * Vector3(x, HIGH, -82))
	if i == 1:
		# Two units left on the walkway make steps to a crate.
		block(frame * Vector3(17, HIGH, -82), Vector3(5, 2.2, 5), STEEL, Lowpoly.RACK, 0.0, yaw)
		block(frame * Vector3(22, HIGH, -82), Vector3(5, 4.4, 5), RACK_COLD, Lowpoly.RACK, 0.0, yaw)

func _build_corner(i: int, frame: Basis) -> void:
	var yaw := i * PI * 0.5
	# A walkway round a tower that goes up out of sight.
	_rack(frame * Vector3(48, 0, -48), Vector3(7, 58, 7), yaw)
	art.strip(frame * Vector3(44.3, 1, -44.3), frame * Vector3(44.3, 50, -44.3), 0.18, LIGHT, Lowpoly.GLOW, 1.1)
	slab(frame * Vector3(48, LOW, -48), Vector2(18, 18), DECK, Lowpoly.GRATE, 0.6, yaw)
	_edge_light(frame * Vector3(39, LOW, -39), frame * Vector3(57, LOW, -39))
	_edge_light(frame * Vector3(39, LOW, -39), frame * Vector3(39, LOW, -57))
	for at: Vector2 in [Vector2(41.8, -54), Vector2(54.2, -42), Vector2(54.2, -54)]:
		drop_pad(frame * Vector3(at.x, LOW, at.y))
	if i % 2 == 1:
		# A second way up, one jump at a time.
		block(frame * Vector3(48, 0, -31.5), Vector3(5, 2.3, 5), STEEL, Lowpoly.RACK, 0.0, yaw)
		block(frame * Vector3(48, 0, -36.5), Vector3(5, 4.6, 5), RACK_COLD, Lowpoly.RACK, 0.0, yaw)
		return
	# The upper walkway cuts this corner, in two pieces.
	for along: float in [21.5, 54.5]:
		var middle := _arc(along)
		var turn := yaw - PI * 0.25
		slab(frame * middle, Vector2(25, 6), DECK, Lowpoly.GRATE, 0.6, turn)
		var reach := Basis(Vector3.UP, turn)
		_edge_light(frame * middle + reach * Vector3(-12.5, 0, 3), frame * middle + reach * Vector3(12.5, 0, 3))
		_railing(frame * middle + reach * Vector3(-12.5, 0, -3), frame * middle + reach * Vector3(12.5, 0, -3))
		for x: float in [-9.0, 0.0, 9.0]:
			_hang(frame * middle + reach * Vector3(x, 0, -3))
			drop_pad(frame * middle + reach * Vector3(x, 0, 0))

# A point on the line from one upper walkway to the next, by metres along it.
static func _arc(along: float) -> Vector3:
	return Vector3(28, HIGH, -82) + Vector3(1, 0, 1).normalized() * along

# Where the crates are: health first.
static func prizes() -> Array[Vector3]:
	var south := Basis(Vector3.UP, PI)
	return [south * Vector3(54, LOW, -54), Vector3(22, HIGH, -82), south * (_arc(54.5) + Vector3(3, 0, 3)),
		Basis(Vector3.UP, PI * 0.5) * Vector3(22, HIGH + 4.4, -82)]

# --- The edge of the hall ------------------------------------------------

func _build_ring(i: int, frame: Basis) -> void:
	var wall := solid(frame * Vector3(0, 30, -RING - 6.5), Vector3(122, 60, 13))
	wall.basis = frame
	var slant := Basis(Vector3.UP, (i + 0.5) * PI * 0.5)
	var corner := solid(slant * Vector3(0, 30, -RING_CORNER - 6.5), Vector3(56, 60, 13))
	corner.basis = slant
	# The dark between the racks.
	art.box(Transform3D(frame, frame * Vector3(0, 11, -RING - 8)), Vector3(120, 22, 9), FOG)
	art.box(Transform3D(slant, slant * Vector3(0, 11, -RING_CORNER - 8)), Vector3(54, 22, 9), FOG)
	for slot in range(-4, 5):
		if (i == 0 and absi(slot) < 2) or (i == 3 and absi(slot) < 3):
			continue
		var tall := 24.0 if i == 1 and absi(slot) < 2 else _rng.randf_range(42.0, 70.0)
		_ring_rack(frame, Vector3(slot * 13.2, 0, -RING - 6.5), tall)
	for slot in 4:
		_ring_rack(slant, Vector3((slot - 1.5) * 13.2, 0, -RING_CORNER - 6.5), _rng.randf_range(48.0, 72.0))
	for y: float in [3.4, 5.0]:
		art.strip(frame * Vector3(-60, y, -RING + 0.5), frame * Vector3(60, y, -RING + 0.5), 0.7, STEEL, Lowpoly.PLAIN, 0.0)
	match i:
		0: _build_tower()
		1: _build_trunk(frame)
		3: _build_stacks(frame)

func _ring_rack(frame: Basis, at: Vector3, tall: float) -> void:
	var tint := RACK if _rng.randf() < 0.65 else RACK_COLD
	art.box(Transform3D(frame, frame * (at + Vector3.UP * tall * 0.5)), Vector3(12, tall, 13), tint, Lowpoly.RACK)

func _build_tower() -> void:
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, 48, -RING - 6.5)), Vector3(38, 96, 13), PALE.darkened(0.25), Lowpoly.PANEL)
	for x: float in [-10.0, 0.0, 10.0]:
		art.box(Transform3D(Basis.IDENTITY, Vector3(x, 46, -RING + 0.1)), Vector3(0.7, 84, 0.3), LIGHT, Lowpoly.GLOW, 1.5)

func _build_trunk(frame: Basis) -> void:
	for k in 9:
		var x := (k - 4) * 2.6
		var thick := 1.9 if k % 2 == 0 else 1.3
		var tint := RACK if k % 3 else STEEL
		art.strip(frame * Vector3(x * 0.8, 0, -RING + 0.1), frame * Vector3(x, 26, -RING - 0.1), thick, tint, Lowpoly.PLAIN, 0.0)
		art.strip(frame * Vector3(x, 26, -RING - 0.1), frame * Vector3(x * 2.2, 90, -RING - 34), thick, tint, Lowpoly.PLAIN, 0.0)
	art.box(Transform3D(frame, frame * Vector3(0, 20, -RING - 0.1)), Vector3(25, 1.6, 2.8), PALE, Lowpoly.PLAIN)

func _build_stacks(frame: Basis) -> void:
	for k in 3:
		var foot := frame * Vector3((k - 1) * 21.0, 0, -RING - 9.0)
		var stand := Transform3D(frame, foot)
		art.prism(stand, 9.5, 6.0, 30.0, 8, PALE.darkened(0.2), Lowpoly.PANEL)
		art.prism(stand.translated(Vector3.UP * 30.0), 6.0, 8.5, 14.0, 8, PALE.darkened(0.35), Lowpoly.PANEL)
		art.prism(stand.translated(Vector3.UP * 29.4), 6.5, 6.5, 1.0, 8, RACK, Lowpoly.PLAIN)
		if k != 1:
			_steam(foot + Vector3.UP * 44.0, 3.0, 9.0)

# Row after row of racks, for as far as the fog lets anyone see.
func _build_outside() -> void:
	art.box(Transform3D(Basis.IDENTITY, Vector3(0, -1.6, 0)), Vector3(700, 1, 700), RACK)
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		for out: float in [130.0, 152.0, 178.0, 208.0, 242.0]:
			var count := floori(out / 19.0)
			for k in range(-count, count + 1):
				var tall := _rng.randf_range(66.0, 108.0)
				art.box(Transform3D(frame, frame * Vector3(k * 19.0, tall * 0.5, -out)), Vector3(13, tall, 12), RACK, Lowpoly.RACK)

# --- Pieces --------------------------------------------------------------

func _rack(foot: Vector3, size: Vector3, yaw: float) -> void:
	block(foot, size, RACK_COLD, Lowpoly.RACK, 0.0, yaw)
	# A plinth, wide enough to read as a foot and too low to trip on.
	art.box(Transform3D(Basis(Vector3.UP, yaw), foot + Vector3.UP * 0.1), Vector3(size.x + 0.8, 0.2, size.z + 0.8), RACK)

# A hanging walkway, by the middle of its top. Its light is on the inner edge.
func _deck(frame: Basis, at: Vector3, size: Vector2, yaw: float) -> void:
	slab(frame * at, size, DECK, Lowpoly.GRATE, 0.6, yaw)
	var half := size * 0.5
	_edge_light(frame * (at + Vector3(-half.x, 0, half.y)), frame * (at + Vector3(half.x, 0, half.y)))
	if at.y > LOW:
		_railing(frame * (at + Vector3(-half.x, 0, -half.y)), frame * (at + Vector3(half.x, 0, -half.y)))
	for x: float in [-half.x + 1.0, 0.0, half.x - 1.0]:
		_hang(frame * (at + Vector3(x, 0, -half.y)))

func _edge_light(from: Vector3, to: Vector3) -> void:
	art.strip(from + Vector3.DOWN * 0.3, to + Vector3.DOWN * 0.3, 0.16, LIGHT, Lowpoly.GLOW, 1.0)

# Thin enough to go straight through, and it does.
func _railing(from: Vector3, to: Vector3) -> void:
	for y: float in [0.55, 1.1]:
		art.strip(from + Vector3.UP * y, to + Vector3.UP * y, 0.07, PALE, Lowpoly.PLAIN, 0.0)

func _hang(at: Vector3) -> void:
	art.strip(at + Vector3.DOWN * 0.5, Vector3(at.x, DARK, at.z), 0.14, STEEL, Lowpoly.PLAIN, 0.0)

# A cable that sags between two points.
func _cable(from: Vector3, to: Vector3, thick: float) -> void:
	var last := from
	for k in range(1, 5):
		var t := k / 4.0
		var next := from.lerp(to, t) + Vector3.DOWN * 9.0 * t * (1.0 - t)
		art.strip(last, next, thick, RACK, Lowpoly.PLAIN, 0.0)
		last = next

func _vent(at: Vector3, frame: Basis) -> void:
	art.box(Transform3D(frame, at + Vector3.UP * 0.03), Vector3(3.4, 0.06, 2.2), RACK, Lowpoly.GRATE)
	_steam(at, 0.7, 2.6)

# A few large, faint puffs. They never get thick enough to hide a machine.
func _steam(at: Vector3, spread: float, width: float) -> void:
	var push := ParticleProcessMaterial.new()
	push.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	push.emission_sphere_radius = spread
	push.direction = Vector3.UP
	push.spread = 9.0
	push.initial_velocity_min = 1.8
	push.initial_velocity_max = 3.2
	push.gravity = Vector3(0.25, 0.2, 0.0)
	push.angle_max = 360.0
	push.scale_min = 0.6
	push.scale_max = 1.2
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = fade
	push.color_ramp = ramp_texture
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * width
	puff.material = _steam_paint()
	var steam := GPUParticles3D.new()
	steam.process_material = push
	steam.draw_pass_1 = puff
	steam.amount = 9
	steam.lifetime = 3.4
	steam.preprocess = 3.4
	steam.visibility_aabb = AABB(Vector3(-width - spread, -width, -width - spread) * 1.5, Vector3(width + spread, width + 8.0, width + spread) * 3.0)
	steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steam.position = at
	add_child(steam)

var _steam_look: StandardMaterial3D

func _steam_paint() -> StandardMaterial3D:
	if _steam_look:
		return _steam_look
	var soft := Gradient.new()
	soft.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var blob := GradientTexture2D.new()
	blob.gradient = soft
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(0.5, 0.0)
	# Small, so it looks as coarse as everything else.
	blob.width = 16
	blob.height = 16
	_steam_look = StandardMaterial3D.new()
	_steam_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_steam_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_steam_look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_steam_look.vertex_color_use_as_albedo = true
	_steam_look.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_steam_look.albedo_texture = blob
	_steam_look.albedo_color = Color(0.72, 0.82, 0.94, 0.13)
	return _steam_look

func _drifting_dust() -> void:
	super()
	motes.amount = 700
	((motes.draw_pass_1 as QuadMesh).material as StandardMaterial3D).albedo_color = Color(0.70, 0.84, 1.0, 0.40)
