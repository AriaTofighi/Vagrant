extends "res://grounded_arena.gd"

# Trespass. A watchtower stands over open yards, and its light sweeps all of
# them. A sunken lane circles the middle under a ring of decks, so there is a
# fast way round that the light cannot reach.
const Grounds = preload("res://combat/grounds.gd")
const LANE_RADIUS := 52.0
# Half the flat width of the lane, and the width of the bank on either side.
const LANE_HALF := 5.0
const LANE_BANK := 12.0
const DECK_TOP := 16.0
const DECK_THICK := 1.2
const TOWER_HEIGHT := 56.0

# Where the watchman looks from.
var eye := Vector3(0, TERRACE_Y + TOWER_HEIGHT + 3.0, 0)

func _init() -> void:
	title = "Trespass"

func _make_districts() -> Districts:
	return Grounds.new()

func ground_y_at(pos: Vector3) -> float:
	var off := absf(pos.slide(Vector3.UP).length() - LANE_RADIUS)
	return TERRACE_Y * smoothstep(LANE_HALF, LANE_HALF + LANE_BANK, off)

func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, ground_y_at(Vector3(0, 0, 72)) + 0.02, 72.0))

func _setup_atmosphere() -> void:
	super()
	# Late and overcast, so the searchlight stands out.
	sky_material.set_shader_parameter("wash", Vector3(0.52, 0.60, 0.88))
	atmosphere.ambient_light_color = Color("aebbe6")
	atmosphere.ambient_light_energy = 0.92
	atmosphere.fog_light_color = Color("8f9cc9")
	atmosphere.fog_density = 0.0026
	sun.rotation_degrees = Vector3(-32.0, 118.0, 0.0)
	sun.light_color = Color("ffd9bd")
	sun.light_energy = 1.75

func _build_bowl() -> void:
	const SIDES := 128
	var radii: Array[float] = []
	for i in 19:
		radii.append(LANE_RADIUS - LANE_HALF - LANE_BANK + i * 2.0)
	var points := PackedVector3Array([Vector3.UP * TERRACE_Y])
	var normals := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for row in radii.size() + 1:
		for i in SIDES:
			# Offset the seams so none lies on a compass axis, where a vertical
			# ray could slip between two triangles.
			var axis := Vector3.RIGHT.rotated(Vector3.UP, -TAU * (i + 0.5) / SIDES)
			var r := (ARENA_HALF + 5.0) / maxf(absf(axis.x), absf(axis.z)) if row == radii.size() else radii[row]
			var at := axis * r
			at.y = ground_y_at(at)
			points.append(at)
			var slope := (ground_y_at(axis * (r + 0.1)) - ground_y_at(axis * (r - 0.1))) / 0.2
			normals.append((Vector3.UP - axis * slope).normalized())
			var a := 1 + row * SIDES + i
			var b := 1 + row * SIDES + (i + 1) % SIDES
			if row == 0:
				indices.append_array(PackedInt32Array([0, a, b]))
			else:
				indices.append_array(PackedInt32Array([a - SIDES, a, b, a - SIDES, b, b - SIDES]))
	_floor(points, normals, indices)

func _build_tactical_cover() -> void:
	_build_tower()
	_build_ring()
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		# Hedges. High enough to break a line of sight on foot, and no higher.
		for hedge: Vector3 in [Vector3(48, 2.6, -88), Vector3(66, 2.6, -74)]:
			_sector_cover(frame, hedge, 12, 3)
		# Two islands over each yard, one good jump apart, and shade below.
		_island(frame, Vector3(3, 11, -79), Vector2(15, 11))
		_island(frame, Vector3(24, 16, -93), Vector2(13, 11))

func _build_tower() -> void:
	var foot := Vector3(0, TERRACE_Y, 0)
	_cover(foot + Vector3.UP * TOWER_HEIGHT * 0.5, Vector3(6, TOWER_HEIGHT, 6))
	# A lantern room with open sides, so the light and the watchman see out.
	architecture.cover(solid(eye + Vector3.UP * 5.0, Vector3(11, 1.6, 11)), Vector3(11, 1.6, 11))
	for x: float in [-3.6, 3.6]:
		for z: float in [-3.6, 3.6]:
			Kit.box(self, eye + Vector3(x, 0.6, z), Vector3(0.5, 7.4, 0.5), Color("504e59"))
	Kit.box(self, eye, Vector3(2.4, 2.4, 2.4), Kit.CORAL, 3.0)
	var label := Label3D.new()
	label.font = Stencil
	label.text = "KEEP OFF"
	label.font_size = 128
	label.pixel_size = 0.030
	label.modulate = Kit.WHITE
	label.outline_size = 0
	label.position = Vector3(0, 24, 3.1)
	add_child(label)

# Eight decks over the lane, with a gap to swing or jump across between each.
func _build_ring() -> void:
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_deck(frame * Vector3(0, 0, -LANE_RADIUS), (frame * Vector3(30, 0, 18)).abs())
		for x: float in [-12.0, 12.0]:
			for z: float in [-LANE_RADIUS - 8.0, -LANE_RADIUS + 8.0]:
				_pillar(frame * Vector3(x, 0, z), 1.8)
		var corner := frame * Vector3(1, 0, -1) * LANE_RADIUS / sqrt(2.0)
		_deck(corner, Vector3(20, 0, 20))
		# The other two corners would stand in the lane.
		for along: float in [-10.5, 10.5]:
			_pillar(corner + corner.normalized() * along, 1.8)

func _deck(at: Vector3, footprint: Vector3) -> void:
	var size := Vector3(footprint.x, DECK_THICK, footprint.z)
	var center := at.slide(Vector3.UP) + Vector3.UP * (DECK_TOP - DECK_THICK * 0.5)
	architecture.cover(solid(center, size), size)

func _pillar(at: Vector3, width: float, top := DECK_TOP - DECK_THICK) -> void:
	var size := Vector3(width, top, width)
	_cover(at.slide(Vector3.UP) + Vector3.UP * top * 0.5, size)

func _island(frame: Basis, at: Vector3, footprint: Vector2) -> void:
	var top := TERRACE_Y + at.y
	var size := (frame * Vector3(footprint.x, DECK_THICK, footprint.y)).abs()
	var center := frame * Vector3(at.x, 0, at.z)
	architecture.cover(solid(center + Vector3.UP * (top - DECK_THICK * 0.5), size), size)
	_pillar(center, 3.0, top - DECK_THICK)

func _build_grapple_canopy() -> void:
	for i in 4:
		var frame := Basis(Vector3.UP, i * PI * 0.5)
		_build_bearings(i, frame)
		# High catches over the yards, and one above every gap in the ring.
		for socket: Vector3 in [Vector3(-20, 34, -30), Vector3(2, 38, -92), Vector3(46, 36, -66)]:
			_anchor(frame * socket)
		for turn: float in [PI / 8, -PI / 8]:
			_anchor((frame * Vector3(0, 0, -LANE_RADIUS)).rotated(Vector3.UP, turn) + Vector3.UP * 27.0)
