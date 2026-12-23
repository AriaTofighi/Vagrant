extends Node3D

# The light on top of the watchtower. Two beams sweep the yards at a steady
# pace. Anyone they catch with nothing overhead is spotted, and everything aims
# better at them until they shake it off.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
# Seconds for a full turn. With two beams, one passes any spot in half of it.
const TURN := 18.0
const HALF_ANGLE := deg_to_rad(7.0)
const SPOTTED := 5.0
const REACH := 150.0
const SHELTER := 24.0
# While someone has turned it, it hunts machines instead, and faster.
const TURNED := 7.0
const TURNED_PACE := 3.2
const BURN := 120
const BURN_STUN := 0.8
const BURN_REST := 1.0

var angle := 0.0
var eye := Vector3.ZERO
# Seconds left on the player's side.
var turned := 0.0
# Whoever turned it, by peer.
var by := 0
var _burnt: Dictionary[int, float] = {}
var _paint := StandardMaterial3D.new()
var _lamps: Array[SpotLight3D] = []
var _beams: Array[Node3D] = []

func build(at: Vector3) -> void:
	eye = at
	position = at
	var cone := CylinderMesh.new()
	cone.top_radius = 0.8
	cone.bottom_radius = tan(HALF_ANGLE) * REACH
	cone.height = REACH
	cone.cap_top = false
	cone.cap_bottom = false
	cone.radial_segments = 24
	var paint := _paint
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 2:
		var arm := Node3D.new()
		add_child(arm)
		_beams.append(arm)
		# Tilted so the beam meets the yards well inside the walls.
		var tilt := -atan2(eye.y - 4.5, 74.0)
		var shaft := MeshInstance3D.new()
		shaft.mesh = cone
		shaft.material_override = paint
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shaft.basis = Basis(Vector3.RIGHT, tilt) * Basis(Vector3.RIGHT, PI * 0.5)
		shaft.position = Basis(Vector3.RIGHT, tilt) * Vector3(0, 0, -REACH * 0.5)
		arm.add_child(shaft)
		var lamp := SpotLight3D.new()
		lamp.spot_range = REACH
		lamp.spot_angle = rad_to_deg(HALF_ANGLE) * 2.2
		lamp.light_energy = 26.0
		lamp.light_color = Color("fff1d8")
		lamp.spot_attenuation = 0.4
		lamp.rotation.x = tilt
		arm.add_child(lamp)
		_lamps.append(lamp)
	reset()

func reset() -> void:
	angle = PI * 0.5
	turned = 0.0
	_burnt.clear()
	_tint()
	_turn()

func turn_on_them(who := 0) -> void:
	turned = TURNED
	by = who
	_tint()

func _tint() -> void:
	_paint.albedo_color = Color(1.0, 0.70, 0.18, 0.13) if turned > 0.0 else Color(1.0, 0.93, 0.80, 0.045)
	for lamp in _lamps:
		lamp.light_color = Color("ffb52e") if turned > 0.0 else Color("fff1d8")

# The machines a beam has just reached.
func caught(machines: Array, dt: float) -> Array:
	for id: int in _burnt.keys():
		_burnt[id] -= dt
		if _burnt[id] <= 0.0:
			_burnt.erase(id)
	if turned <= 0.0:
		return []
	var found := machines.filter(func(each) -> bool:
		return is_instance_valid(each) and each.hp > 0 and not _burnt.has(each.get_instance_id()) and sweeps(each.position))
	for each in found:
		_burnt[each.get_instance_id()] = BURN_REST
	return found

func _turn() -> void:
	for i in 2:
		_beams[i].rotation.y = angle + PI * i

# Whether a beam is on this bearing. Height does not matter, so the wedge on
# the ground is the whole rule.
func sweeps(at: Vector3) -> bool:
	var flat := (at - eye).slide(Vector3.UP)
	if flat.length() < 8.0:
		return false
	var bearing := atan2(-flat.x, -flat.z)
	return absf(angle_difference(bearing, angle)) < HALF_ANGLE or absf(angle_difference(bearing, angle + PI)) < HALF_ANGLE

# A roof overhead always hides the player, even where the light slants in
# underneath. It is the part of the rule that can be read at speed.
static func roofed(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	return not Kit.ray(space, at, at + Vector3.UP * SHELTER, 1).is_empty()

func sees(at: Vector3) -> bool:
	return not roofed(get_world_3d().direct_space_state, at) and Kit.ray(get_world_3d().direct_space_state, eye, at, 1).is_empty()

func sweep(dt: float) -> void:
	if turned > 0.0:
		turned -= dt
		if turned <= 0.0:
			_tint()
	angle = wrapf(angle + TAU / TURN * dt * (TURNED_PACE if turned > 0.0 else 1.0), -PI, PI)
	_turn()

# Returns true on the step a beam first catches the player.
func tick(dt: float, walker: Walker) -> bool:
	sweep(dt)
	if turned > 0.0 or not sweeps(walker.position) or not sees(walker.chest()):
		return false
	var fresh := walker.spotted <= 0.0
	walker.spot(SPOTTED)
	return fresh
