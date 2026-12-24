extends Node3D

const Kit = preload("res://art/kit.gd")
const GrappleLine = preload("res://art/grapple_line.gd")
const Walker = preload("res://player/walker.gd")
const Finishes = preload("res://art/finishes.gd")
const Suit = preload("res://art/wanderer.glb")
const RunPose = preload("res://player/run_pose.gd")
const DashPose = preload("res://player/dash_pose.gd")
const SwingPose = preload("res://player/swing_pose.gd")
const DivePose = preload("res://player/dive_pose.gd")
const SlidePose = preload("res://player/slide_pose.gd")
const WallPose = preload("res://player/wall_pose.gd")
const MuzzleFlash = preload("res://art/muzzle_flash.gd")
const Boosters = preload("res://art/boosters.gd")
const ReloadPose = preload("res://player/reload_pose.gd")
const Weapon = preload("res://combat/weapon.gd")
const LocatorModel = preload("res://art/locator.glb")
const BlasterModel = preload("res://art/blaster.glb")

# How each gun moves in the hands, by Weapon.Kind.
class Handling:
	var settle: float # Seconds for one kick and its return.
	var kick: float
	var rise: float
	var hold: float # Seconds the pose stays on aim after a shot.
	var stock: float # Height of the butt plate against the shoulder.
	var muzzle: Vector3

	func _init(time: float, back: float, up: float, aim: float, pad: float, tip: Vector3) -> void:
		settle = time
		kick = back
		rise = up
		hold = aim
		stock = pad
		muzzle = tip

var _handling: Array[Handling] = [
	Handling.new(.105, .062, .108, .15, .055, Vector3(0, .014, -1.0)),
	Handling.new(.205, .095, .19, .54, .085, Vector3(0, .014, -1.0)),
	Handling.new(.078, .034, .046, .15, .055, Vector3(0, .014, -.94)),
	Handling.new(.31, .112, .15, .42, .055, Vector3(0, .018, -.89)),
]
# Wrist positions on the gun, left then right, and how each hand turns to hold it.
# Fingers point down a hand's own Y axis. The left palm faces +X and the right -X.
const GRIPS: Array[Vector3] = [Vector3(-0.042, -0.068, -0.467), Vector3(0.065, -0.085, -0.150)]
const HOLDS: Array[Basis] = [
	Basis(Vector3(-.25, .94, .18), Vector3(-.62, -.30, .72), Vector3(.73, .07, .66)),
	Basis(Vector3(.86, 0, -.507), Vector3(.504, .135, .853), Vector3(.068, -.991, .116)),
]
const PALM := Vector3(.018, -.070, 0)
# Joint spacing of the model, in metres.
const SOCKET := 0.106
const SHOULDER := 0.205
const HIP := 0.090
# Helpers turn half as far as the joint they sit on, so cloth bends in two steps.
const HELPERS := {"Shoulder": ["Clavicle", "Arm"], "Elbow": ["Arm", "Forearm"],
	"Hip": ["Belt", "Thigh"], "Knee": ["Thigh", "Shin"]}
# Forward reach, sole clearance in metres, boot pitch in radians. The foot rolls
# around its contact point. Ankle height depends on the sole and toe angles.
const HEEL := Vector3(0, -.103, .082)
const BALL := Vector3(0, -.103, -.113)
const TOE_TIP := Vector3(0, -.049, -.077)
const STRIDE_KEYS: Array[Vector3] = [
	Vector3(0, 0, 0), Vector3(-.31, 0, -.32), Vector3(-.498, .005, -.82),
	Vector3(-.568, .043, -1.12), Vector3(-.578, .096, -1.26),
	# Fold the heel, then let the knee lead the boot through.
	Vector3(-.502, .18, -1.31), Vector3(-.401, .244, -1.29),
	Vector3(-.287, .286, -1.20), Vector3(-.172, .292, -1.08),
	Vector3(-.062, .266, -.94), Vector3(.039, .218, -.78),
	Vector3(.133, .165, -.62), Vector3(.217, .122, -.46),
	Vector3(.289, .078, -.31), Vector3(.347, .061, -.17),
	# Unfold the shin and sweep back before touchdown.
	Vector3(.388, .066, -.045), Vector3(.405, .061, .09),
	Vector3(.409, .041, .18), Vector3(.377, .011, .21), Vector3(.31, 0, .12)
]
const LEG_REACH := RunPose.LEG_REACH
const CONTACT_GAP := 0.003

# Track the sole before heel/toe roll so the ankle can rotate over a fixed footprint.
class Footprint:
	var planted := false
	var center := Vector3.ZERO
	var heading := 0.0
	var offset := Vector3.ZERO
	var swivel := 0.0
	var recovery := 0.0

	func release() -> void:
		planted = false
		recovery = 1.0

	func follow(frame: Transform3D, foot: Vector3, yaw: float, lift: float, dt: float, supported: bool) -> float:
		# Keep the same patch of floor through braking, reversals and camera turns.
		if planted:
			var local := frame.affine_inverse() * center
			var shift := (local - foot).slide(Vector3.UP)
			var delta := angle_difference(frame.basis.get_euler().y + yaw, heading)
			# Lead a turn in place with the outside boot, then bring the other around.
			var limit := 0.39 if delta * foot.x > 0.0 else 0.72
			if lift > CONTACT_GAP:
				planted = false
			elif shift.length() > 0.32 or (supported and absf(delta) > limit) or local.x * signf(foot.x) < -0.04:
				release()
			else:
				offset = shift
				swivel = delta
				return 0.0
		offset *= exp(-dt * 38.0)
		swivel *= exp(-dt * 30.0)
		# If a pivot exceeds the leg's reach, take a short step to reset the stance.
		recovery = move_toward(recovery, 0.0, dt * 10.0)
		if recovery > 0.0:
			return maxf(lift, 0.038 * sin(PI * recovery))
		return 0.0 if lift <= CONTACT_GAP else lift

var _prints: Array[Footprint] = [Footprint.new(), Footprint.new()]
var rig: Node3D
var skeleton: Skeleton3D
var joints: Array[Node3D] = []
var gun := Node3D.new()
var loading: ReloadPose
var carbine: Node3D
var shotgun: Node3D
var guns: Array[Node3D] = []
var held := Weapon.Kind.CARBINE
var _gyro: Node3D
var _gyro_speed := 0.0
var _rotor: Node3D
var _rotor_goal := 0.0
var _sleeve: Node3D
var _sleeve_rest := 0.0
# Glowing parts of the energy guns flare with each shot.
var _glow: Dictionary[StandardMaterial3D, float] = {}
var _heat := 0.0
var lever: MeshInstance3D
var _spin_weight := 0.0
var _spin_angle := 0.0
var bolt: MeshInstance3D
var spine: Node3D
var torso: Node3D
var helmet: Node3D
var belt: Node3D
var thighs: Array[Node3D] = []
var shins: Array[Node3D] = []
var boots: Array[Node3D] = []
var toes: Array[Node3D] = []
var clavicles: Array[Node3D] = []
var arms: Array[Node3D] = []
var forearms: Array[Node3D] = []
var gloves: Array[Node3D] = []
var _helpers: Array[Array] = []
var _rests: Dictionary[Node3D, Basis] = {}
var cable := GrappleLine.new()
var stride := 0.0
var flash := MuzzleFlash.new()
var boosters := Boosters.new()
var _shot_age := 1.0
var _stock_kick := 0.0
var _muzzle_rise := 0.0
var _time := 0.0
var _hang := 0.0
var _hover := 0.0
var _dive := DivePose.new()
var _slide := SlidePose.new()
var _wall := WallPose.new()
var _skim_hand := 0.0
var _mantle := 0.0
var _climbing := false
var _climb_start := Vector3.ZERO
var _local_palm := Vector3.ZERO
var _press := 0.0
var _step_over := 0.0
var _brace := 0.0
var _lower_weapon := 0.0
var _run := 0.0
var _running := RunPose.new()
var _stride_direction := Vector3.ZERO
var _stride_length := 0.0
var _last_pace := 0.0
var _reach := 0.0
var _dash := DashPose.new()
var _takeoff_velocity := Vector3.ZERO
var _land := 0.0
var _landing_depth := 0.0
var _landing_time := 0.0
var _jump := 0.0
var _push_time := 0.0
var _push_side := 0.0
var _push_feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _flinch := 0.0
var _cable_axis := Vector3.UP
var _last_velocity := Vector3.ZERO
var _shooting := 0.0
var _aim_hold := 0.0
var _brake := 0.0
var _sprint_stop := 0.0
var _was_sprinting := false
var _sprint_push := 0.0
var _sprint := 0.0
var _turn_bank := 0.0
var _recent_travel := Vector3.ZERO
var _plant_weight := 0.0
var _swing := SwingPose.new()
var _swing_weight := 0.0
var _vibration := 0.0
var _fade_parts: Array[GeometryInstance3D] = []
var _camera_fade := 0.0
var _preparing := 0

func _ready() -> void:
	rig = Suit.instantiate()
	add_child(rig)
	for part: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		Finishes.apply(part.mesh)
	skeleton = rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for i in range(skeleton.get_bone_count()):
		var driver := Node3D.new()
		driver.name = skeleton.get_bone_name(i)
		add_child(driver)
		driver.transform = skeleton.get_bone_global_rest(i)
		joints.append(driver)
		_rests[driver] = driver.basis.orthonormalized()
	spine = joint("Spine")
	torso = joint("Torso")
	torso.add_child(boosters)
	helmet = joint("Helmet")
	belt = joint("Belt")
	rig.add_child(gun)
	carbine = rig.get_node("Carbine")
	carbine.reparent(gun, false)
	carbine.transform = Transform3D.IDENTITY
	shotgun = rig.get_node("Shotgun")
	shotgun.reparent(gun, false)
	lever = shotgun.get_node("Lever")
	bolt = shotgun.get_node("Bolt")
	guns = [carbine, shotgun, _add_gun(LocatorModel, "Locator"), _add_gun(BlasterModel, "Blaster")]
	_gyro = guns[Weapon.Kind.LOCATOR].get_node("Gyro")
	_rotor = guns[Weapon.Kind.BLASTER].get_node("Rotor")
	_sleeve = guns[Weapon.Kind.BLASTER].get_node("Sleeve")
	_sleeve_rest = _sleeve.position.z
	loading = ReloadPose.new(gun)
	shotgun.hide()
	for suffix: String in ["L", "R"]:
		thighs.append(joint("Thigh" + suffix))
		shins.append(joint("Shin" + suffix))
		boots.append(joint("Boot" + suffix))
		toes.append(joint("Toe" + suffix))
		clavicles.append(joint("Clavicle" + suffix))
		arms.append(joint("Arm" + suffix))
		forearms.append(joint("Forearm" + suffix))
		gloves.append(joint("Glove" + suffix))
		for key: String in HELPERS:
			var between: Array = HELPERS[key]
			var above: String = between[0] if between[0] == "Belt" else between[0] + suffix
			_helpers.append([joint(key + suffix), joint(above), joint(between[1] + suffix)])
	_helpers.append([joint("Neck"), torso, helmet])
	gun.add_child(flash)
	flash.position = _handling[held].muzzle
	get_parent().add_child(cable)
	for part: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		_fade_parts.append(part)

func _add_gun(source: PackedScene, title: String) -> Node3D:
	var scene := source.instantiate()
	var item := scene.get_node(title) as Node3D
	item.owner = null
	for child in item.find_children("*", "", true, false):
		child.owner = null
	scene.remove_child(item)
	scene.free()
	gun.add_child(item)
	item.transform = Transform3D.IDENTITY
	item.hide()
	var lit: Dictionary[Material, StandardMaterial3D] = {}
	for part: MeshInstance3D in [item] + item.find_children("*", "MeshInstance3D", true, false):
		Finishes.apply(part.mesh)
		for i in part.mesh.get_surface_count():
			var paint := part.mesh.surface_get_material(i) as StandardMaterial3D
			if not paint or not paint.emission_enabled:
				continue
			if not lit.has(paint):
				lit[paint] = paint.duplicate()
				_glow[lit[paint]] = paint.emission_energy_multiplier
			part.set_surface_override_material(i, lit[paint])
	return item

func fade_near_camera(distance: float) -> void:
	var fade := 1.0 - smoothstep(1.05, 1.95, distance)
	if fade == _camera_fade:
		return
	_camera_fade = fade
	visible = fade < 1.0
	for part in _fade_parts:
		part.transparency = fade

# Godot builds the see-through shaders the first time the suit is drawn faded,
# which can stop the game for seconds. Draw a few frames with a fade too faint to
# see, so that happens outside a fight.
func prepare_fade() -> void:
	_preparing = 4

func _process(_dt: float) -> void:
	if _preparing <= 0:
		return
	_preparing -= 1
	for part in _fade_parts:
		part.transparency = maxf(_camera_fade, 0.01) if _preparing > 0 else _camera_fade

func muzzle() -> Vector3:
	return flash.global_position

func equip(kind: Weapon.Kind) -> void:
	held = kind
	for i in guns.size():
		guns[i].visible = i == kind
	flash.position = _handling[kind].muzzle
	_gyro_speed = 0.0
	_rotor.rotation.z = _rotor_goal
	_heat = 0.0
	_shot_age = 1.0
	_stock_kick = 0.0
	_muzzle_rise = 0.0
	_aim_hold = 0.0
	flash.hide()
	loading.sample(0, 0, kind)
	cycle_lever(0.0)

func fire(barrel_clear: bool) -> void:
	_shot_age = 0.0
	_aim_hold = _handling[held].hold
	_heat = 1.0
	if held == Weapon.Kind.LOCATOR:
		_gyro_speed = minf(34.0, _gyro_speed + 9.0)
	elif held == Weapon.Kind.BLASTER:
		_rotor.rotation.z = _rotor_goal
		_rotor_goal = wrapf(_rotor_goal + TAU / 6.0, 0.0, TAU)
		if _rotor_goal < _rotor.rotation.z:
			_rotor.rotation.z -= TAU
	if barrel_clear:
		flash.ignite(held)

func cycle_lever(progress: float) -> void:
	# A quick flick followed by a longer catch and return to the shoulder.
	_spin_weight = smoothstep(.09, .28, progress) - smoothstep(.57, .86, progress)
	_spin_angle = TAU * smoothstep(.125, .64, progress)
	var amount := smoothstep(.16, Weapon.BOLT_OPEN, progress) - smoothstep(.44, Weapon.BOLT_CLOSED, progress)
	lever.rotation.x = amount * 1.18
	bolt.position.z = -.326 + amount * .093

func loop_center() -> Vector3:
	return lever.transform * (Vector3(0, -.096, -.205) - lever.position)

# Rotate the receiver around the hand, even as the loop opens and closes.
func twirl(rest: Transform3D, palm: Vector3) -> Transform3D:
	var pivot := loop_center()
	var at := (rest * pivot).lerp(palm, _spin_weight)
	var facing := rest.basis.orthonormalized().slerp(Basis.from_euler(Vector3(0, .38, -.12)), _spin_weight)
	var size := lerpf(rest.basis.x.length(), 1.0, _spin_weight)
	var frame := (facing * Basis(Vector3.RIGHT, _spin_angle)).scaled(Vector3.ONE * size)
	return Transform3D(frame, at - frame * pivot)

func joint(bone: String) -> Node3D:
	return joints[skeleton.find_bone(bone)]

func apply_pose() -> void:
	for part in _helpers:
		var above: Node3D = part[1]
		var below: Node3D = part[2]
		var half := above.basis.orthonormalized().slerp(below.basis.orthonormalized(), 0.5)
		(part[0] as Node3D).transform = Transform3D(half, below.position)
	# Solve in character space, then write parent-local transforms once.
	for i in range(joints.size()):
		var parent := skeleton.get_bone_parent(i)
		var local := joints[i].transform
		if parent >= 0:
			local = joints[parent].transform.affine_inverse() * local
		skeleton.set_bone_pose(i, local)

func flinch() -> void:
	_flinch = 1.0

func snap_cable() -> void:
	_vibration = 1.0

func advance_mantle(body: Walker, dt: float, raised: float) -> void:
	if dt == 0.0:
		_climbing = false
		_mantle = 0.0
		_brace = 0.0
		_lower_weapon = 0.0
		return
	if body.mantling:
		var target := body.mantle_target
		if not _climbing:
			_climb_start = body.global_position
			_step_over = 0.0
		var path := target - _climb_start
		var moved := body.global_position - _climb_start
		# Hold the wrist near the lip, then keep its last local pose for release.
		var palm := _climb_start.lerp(target, 0.62)
		palm.y = target.y + 0.025
		_local_palm = to_local(palm) + Vector3.LEFT * 0.23
		_press = smoothstep(0.0, maxf(path.y, .001), moved.y)
		var across := smoothstep(0.0, maxf(path.slide(Vector3.UP).length(), .001), moved.slide(Vector3.UP).length())
		_step_over = move_toward(_step_over, across, dt * 22.0)
	elif _mantle > 0.0:
		# A fast approach can cross the entire lip in one physics step.
		_step_over = move_toward(_step_over, 1.0, dt * 22.0)
	_climbing = body.mantling
	var release := 18.0 if body.hook.active or body.dash_started or body.low else 7.5
	_mantle = move_toward(_mantle, float(_climbing), dt * (32.0 if _climbing else release))
	_lower_weapon = _mantle * (1.0 - raised) * (1.0 - _spin_weight)
	_brace = _mantle * (1.0 - _reach) * (1.0 - loading.weight)

func advance_recoil(dt: float) -> void:
	# The stock hits the shoulder before the muzzle reaches its highest point.
	# Settle the carbine before the next round and the shotgun into the spin.
	_shot_age = minf(1.0, _shot_age + dt)
	var t := _shot_age / _handling[held].settle
	_stock_kick = smoothstep(0.0, .105, t) - smoothstep(.14, .79, t)
	_muzzle_rise = smoothstep(0.0, .22, t) - smoothstep(.24, .86, t)
	# A small dip as the support hand arrests the return.
	_muzzle_rise -= .08 * (smoothstep(.72, .86, t) - smoothstep(.86, 1.0, t))
	_muzzle_rise *= _handling[held].rise
	_run_mechanism(dt)

# The Locator's ring coasts down after a burst. The Blaster's outer barrel
# slams back at once, then the magnets turn as it returns.
func _run_mechanism(dt: float) -> void:
	_heat *= exp(-dt * 7.0)
	for paint in _glow:
		paint.emission_energy_multiplier = _glow[paint] * (.85 + 1.5 * _heat)
	if held == Weapon.Kind.LOCATOR:
		_gyro_speed = maxf(1.4, _gyro_speed * exp(-dt * 1.7))
		_gyro.rotation.z = wrapf(_gyro.rotation.z - _gyro_speed * dt, -PI, PI)
	elif held == Weapon.Kind.BLASTER:
		var back := smoothstep(0.0, .035, _shot_age) - smoothstep(.07, .40, _shot_age)
		_sleeve.position.z = _sleeve_rest + .046 * back
		_rotor.rotation.z = lerpf(_rotor.rotation.z, _rotor_goal, smoothstep(.10, .44, _shot_age))

func pose(body: Walker, yaw: float, aim: Basis, dt: float, firing: bool) -> void:
	advance_recoil(dt)
	flash.advance(dt)
	position = body.position
	rotation.y = yaw
	var local_velocity := basis.inverse() * body.velocity
	# Use the displacement after collisions and floor snapping for grounded steps.
	var travel := local_velocity.slide(Vector3.UP)
	if body.is_on_floor() and dt > 0.0:
		travel = (basis.inverse() * body.get_position_delta()).slide(Vector3.UP) / dt
	if dt == 0:
		_prints = [Footprint.new(), Footprint.new()]
		_hang = 0.0
		_hover = 0.0
		_run = 0.0
		_stride_direction = Vector3.ZERO
		_stride_length = 0.0
		_last_pace = 0.0
		_reach = 0.0
		_land = 0.0
		_landing_depth = 0.0
		_landing_time = 0.0
		_jump = 0.0
		_push_time = 0.0
		_flinch = 0.0
		_sprint = 0.0
		_turn_bank = 0.0
		_swing.reset()
		_vibration = 0.0
		_shooting = 0.0
		_aim_hold = 0.0
		_brake = 0.0
		_sprint_stop = 0.0
		_was_sprinting = false
		_sprint_push = 0.0
		_last_velocity = body.velocity
		_time = 0.0
	_time += dt
	_hover = move_toward(_hover, float(body.hovering), dt * (16.0 if body.hovering else 10.0))
	var hover_jet := _hover * lerpf(0.35, 0.72, body.hover_charge)
	boosters.update_jets(maxf(maxf(body.hook.boost_power, smoothstep(0.0, 0.17, body.dash_time)), hover_jet), _time)
	_dash.advance(body, basis, firing, dt)
	var dash := _dash.weight
	var air := dash
	var turn := _dash.air_pose.y * air
	# On a dash just after takeoff, the stride still has weight. Let the old
	# stride fade out before the legs adopt the new direction.
	if body.dash_started:
		_takeoff_velocity = _last_velocity.slide(Vector3.UP)
	if dash > 0.0 and _dash.time < _dash.LOAD_END:
		# Finish the change of direction even if a landing fades the pose early.
		var entry := smoothstep(0.0, _dash.LOAD_END, _dash.time)
		travel = (basis.inverse() * _takeoff_velocity).lerp(travel, entry)
	_sprint = lerpf(_sprint, float(body.sprinting), 1.0 - exp(-dt * 15.0))
	# Only a fresh sprint with forward acceleration starts the push.
	if (body.sprinting and not _was_sprinting and body.is_on_floor() and not body.hook.active
			and not body.mantling and travel.z < 0.0
			and travel.length_squared() > _last_pace * _last_pace):
		_sprint_push = 0.42
	_was_sprinting = body.sprinting
	_sprint_push = maxf(0.0, _sprint_push - dt)
	var stride_scale := 0.95 + 0.09 * _sprint
	advance_stride(travel, dt)
	update_plant(body, dt)
	_land = maxf(move_toward(_land, 0, dt * 6.8), clampf(body.landing_speed / 16.0, 0, 1))
	_jump = 1.0 if body.jump_number in [Walker.Jump.GROUND, Walker.Jump.WALL] else move_toward(_jump, 0, dt * 3.2)
	var knee_bend := advance_takeoff(body, dt)
	_flinch = move_toward(_flinch, 0.0, dt * 6)
	# Shots still resolve immediately. Keep the stock up between taps and
	# through the lever cycle, then ease it back into the moving carry.
	_aim_hold = maxf(0.0, _aim_hold - dt)
	# Aim the barrel before the shot query. Give the shoulders time to
	# finish the same motion even when the trigger is tapped for one tick.
	if firing or body.hovering:
		_aim_hold = maxf(_aim_hold, 0.10)
	var aiming := _aim_hold > 0.0 or loading.weight > 0.0
	_shooting = move_toward(_shooting, float(aiming), dt * (12.0 if aiming else 3.8))
	var shoulder_aim := smoothstep(0.0, 1.0, _shooting)
	var raised_weight := 1.0 if _aim_hold > 0.0 else shoulder_aim
	_vibration = move_toward(_vibration, 0.0, dt * 4.6) if body.hook.taut else 0.0
	_swing.advance(body, basis, _last_velocity, raised_weight, dt)
	var reaching := body.hook.deployed
	if reaching:
		_cable_axis = body.chest().direction_to(body.hook.point)
	_reach = move_toward(_reach, float(reaching), dt * 12)
	_hang = move_toward(_hang, float(not body.is_on_floor()), dt * 9.0)
	advance_mantle(body, dt, raised_weight)
	var busy := maxf(maxf(raised_weight, _spin_weight), maxf(loading.weight, _reach))
	if firing:
		busy = 1.0
	_dive.advance(body, local_velocity, dt, maxf(dash, _mantle), busy)
	_slide.advance(body, basis, travel, dt, _dive.landed, busy)
	var slide := _slide.weight
	var dive := _dive.weight
	_wall.advance(body, basis, dt, maxf(maxf(dash, _mantle), maxf(slide, dive)), busy)
	var skim := _wall.skim
	_skim_hand = skim * (1.0 - busy)
	var brace := _wall.weight
	_swing_weight = _hang * _swing.weight * (1.0 - maxf(maxf(dash, _mantle), maxf(slide, maxf(brace, 0.55 * dive))))
	var hover_pose := _hover * (1.0 - maxf(maxf(dash, dive), maxf(_mantle, maxf(slide, brace))))
	var wall_turn := _wall.frame.get_euler().y
	var wall_carry := brace * (1.0 - busy)
	var gait := _run * (1.0 - _hang) * (1.0 - dash) * (1.0 - slide)
	var free_run := gait * (1.0 - _reach)
	_running.advance(_stride_direction, gait, aiming or reaching, dt)
	var legs_yaw := _running.legs
	var chest_yaw := _running.chest
	legs_yaw = lerp_angle(legs_yaw, wall_turn + 1.44 * _wall.away, brace)
	chest_yaw = lerp_angle(chest_yaw, wall_turn + .55 * _wall.away, wall_carry)
	var step_direction := _stride_direction.rotated(Vector3.UP, -legs_yaw)
	var drive := free_run * maxf(0.0, -step_direction.z) * (1.0 - 0.62 * shoulder_aim)
	var shoulder_weight := free_run * (1.0 - shoulder_aim)
	var carry_weight := free_run * (1.0 - raised_weight)
	var breath := sin(_time * 2.9) * (1.0 - _run) * (1.0 - _hang)
	var weight := cos(stride) * gait
	var swing := -sin(stride + 0.32) * gait
	var shoulder_drive := -sin(stride + 0.08) * shoulder_weight
	var compression := (0.5 + 0.5 * cos(2.0 * stride - 0.23)) * gait
	# Rise 4 cm higher at full speed. Keep the drop as the foot takes weight.
	var height := 0.925 + 0.005 * breath - 0.021 * gait - (0.064 + 0.009 * _sprint) * compression
	height += 0.04 * smoothstep(0.42, 1.0, gait)
	height -= 0.035 * _brake
	# Bend the supporting knee and move the hips over the same boot as it lands.
	var load_side := cos(stride) * _plant_weight
	height -= 0.032 * load_side * cos(stride)
	height -= landing_bend(body, dt)
	height -= 0.065 * knee_bend
	height -= (0.06 + 0.12 * _press - 0.08 * _step_over) * _mantle
	# Let a staggered stance limit the return to idle. Breathing should never
	# straighten a knee so far that the foot has to take another step.
	if gait < 0.4 and body.is_on_floor() and _dash.weight == 0.0:
		for i in 2:
			if _prints[i].planted:
				var ankle := to_local(_prints[i].center).rotated(Vector3.UP, -legs_yaw)
				var hip_x := -HIP if i == 0 else HIP
				var span := Vector2(ankle.x - hip_x, ankle.z)
				var ceiling := ankle.y + 0.02 + sqrt(maxf(0.0, LEG_REACH * LEG_REACH - span.length_squared()))
				# Wait for the other boot to take the load before stepping back in.
				var minimum := 0.9 if _prints[1 - i].planted else 0.88
				height = minf(height, maxf(minimum, ceiling))
	height = lerpf(height, _dive.height, dive)
	height = lerpf(height, _slide.height, slide)
	var dash_height := _dash.air_pose.x
	# Shift weight across the turned pelvis as each boot takes the load.
	var hip_turn := legs_yaw
	var sway := 0.03 * weight
	sway += 0.038 * load_side
	var hip_roll := 0.054 * weight
	belt.position = Vector3(turn * 0.082, lerpf(height, dash_height, dash), 0)
	belt.position += Vector3.LEFT.rotated(Vector3.UP, hip_turn) * sway
	belt.position += _slide.hip_shift * slide * (1.0 - dash)
	belt.position += _wall.frame * Vector3((.25 - .035 * _wall.compression) * _wall.away,
		-.075 - .09 * _wall.compression + .025 * _wall.extension, .015) * brace
	belt.position += (_wall.skim_away * .12 + Vector3.DOWN * .065) * skim
	belt.position.y += (0.03 + 0.015 * sin(_time * 4.5)) * hover_pose
	var tilt := -0.92 * maxf(0.0, _dash.trail.z) * _dash.dive * air
	tilt -= _dive.pitch * dive
	hip_turn += _dive.twist * dive
	hip_roll += _dive.bank * dive
	hip_turn -= (.39 * _wall.skim_away.x + .58 * _wall.skim_forward.x) * skim
	hip_roll -= .26 * _wall.skim_away.x * skim
	var seated := slide * (1.0 - dash)
	tilt = lerpf(tilt, .18 + .35 * _slide.lean, seated)
	hip_turn = lerpf(hip_turn, .22 + _slide.turn, seated)
	hip_roll = lerpf(hip_roll, .46 * _slide.bank, seated)
	hip_turn += _swing.hip_turn * _swing_weight
	belt.rotation = Vector3(tilt, hip_turn - 0.16 * swing + turn, hip_roll - turn * 0.07)
	var lean := -0.16 * gait - 0.13 * _sprint * gait - 0.035 * compression
	lean -= (0.155 + 0.085 * _sprint + 0.032 * sin(2.0 * stride - 0.2)) * drive
	# Peak on the first step, then ease back to the sustained sprint pose.
	var push := (1.0 - smoothstep(0.27, 0.42, _sprint_push)) * smoothstep(0.0, 0.27, _sprint_push)
	lean -= deg_to_rad(5.0) * push * drive * _sprint
	lean -= 0.075 * knee_bend
	lean += 0.017 * breath - 0.22 * _land + 0.10 * _flinch + 0.46 * _muzzle_rise + 0.12 * _brake
	# Let the chest rock back over the planted feet as the last step settles.
	lean += deg_to_rad(8.0) * _sprint_stop * (1.0 - _run) * (1.0 - _hang)
	var dash_lean := _dash.air_pose.z
	lean = lerpf(lean, _slide.lean - .12 * raised_weight + .32 * _muzzle_rise, slide)
	# Lift the shoulders back into the firing stance without moving the muzzle.
	var dive_lean := _dive.pitch + .18 - .16 * _dive.brace
	lean -= lerpf(dive_lean, minf(.75, dive_lean), raised_weight) * dive
	lean = lerpf(lean, dash_lean, dash)
	lean = lerpf(lean, -.22 - .11 * _wall.compression, wall_carry)
	lean -= (0.25 + 0.38 * _press - 0.34 * _step_over) * _mantle
	lean = lerpf(lean, .38 * _wall.skim_forward.z, skim * (1.0 - .7 * busy))
	lean = lerpf(lean, 0.06 - 0.04 * raised_weight, hover_pose * 0.65)
	spine.position = belt.position
	# Let the hips load the planted leg before the chest rolls back across it.
	var rock := cos(stride - 0.44) * shoulder_weight
	var sprint_bank := turn_bank(body, dt) * _sprint * free_run
	var spine_yaw := lerp_angle(hip_turn, chest_yaw, 0.6)
	spine.rotation = Vector3(lean * 0.61 - 0.055 * drive, spine_yaw - 0.045 * swing + 0.085 * shoulder_drive + turn * 0.63,
		0.028 * weight + 0.04 * rock - turn * lean * 0.42 + 0.6 * sprint_bank)
	torso.position = spine.transform * Vector3(0, 0.21, 0)
	var across := travel.rotated(Vector3.UP, -chest_yaw).x
	var bank := -clampf(across * 0.009, -0.32, 0.32) * (1.0 - shoulder_aim * gait) * (1.0 - _swing_weight)
	bank += -0.035 * weight + 0.125 * rock + _flinch * 0.15
	bank += sprint_bank
	bank = lerpf(bank, (.33 - .32 * _wall.extension) * _wall.away, wall_carry)
	bank = lerpf(bank, -.48 * _wall.skim_away.x, skim * (1.0 - .66 * busy))
	# The rifle stays on the right shoulder when the feet kick left.
	var twist := minf(turn * 0.29, -0.36 * air)
	var chest_turn := chest_yaw + 0.075 * swing * (1.0 - shoulder_aim)
	chest_turn += (0.15 + 0.055 * _sprint) * shoulder_drive + 0.15 * shoulder_weight
	chest_turn -= .54 * _dive.twist * dive
	chest_turn += .29 * _wall.skim_away.x * _skim_hand
	chest_turn += (.18 * _slide.turn - .12) * slide
	chest_turn += _swing.chest_turn * _swing_weight
	# Lead with the support shoulder to leave room for the stock and forearm.
	var mount := shoulder_aim * (1.0 - maxf(dash, maxf(loading.weight, _spin_weight)))
	chest_turn -= .40 * mount
	bank = lerpf(bank, _slide.bank * (1.0 - .55 * raised_weight), slide)
	torso.rotation = Vector3(lean, chest_turn + 0.18 * _reach + twist,
		lerpf(bank, 0.0, dash) - turn * lean * 0.57)
	torso.rotation.z += 0.16 * _brace + _dive.bank * dive * (1.0 - raised_weight)
	helmet.position = torso.transform * Vector3(0, 0.39, 0)
	helmet.position += Vector3(.055, -.022, -.048) * mount
	var nod := clampf(aim.get_euler().x * 0.55 + lean * 0.22, -0.63, 0.65)
	nod -= .23 * dive * (1.0 - raised_weight) * (1.0 - _dive.brace)
	nod -= .16 * slide * (1.0 - raised_weight)
	var look := _running.look_yaw(chest_turn, dt)
	look = lerp_angle(look, wall_turn - .54 * _wall.away, wall_carry)
	helmet.rotation = Vector3(nod,
		look + 0.035 * breath + turn * 0.13, torso.rotation.z * (0.65 - 0.36 * free_run))
	var hang := hang_from_cable()
	var lowered := (1.0 - raised_weight) * 0.09
	lowered += (0.17 + 0.025 * _sprint + 0.085 * cos(stride - 0.25)) * carry_weight
	var weapon_frame := aim.rotated(aim.x, _muzzle_rise - lowered + lever.rotation.x * .09)
	# The shoulders lead the elbows, then the hands follow across the chest.
	# Turn the barrel with the swing so the forward hand travels farther.
	var arm_swing := sin(stride) * carry_weight
	var carry_angle := (0.88 + 0.12 * _sprint) * carry_weight
	if not aiming:
		carry_angle += chest_yaw
	weapon_frame = weapon_frame.rotated(basis.y, carry_angle - (0.30 + 0.045 * _sprint) * arm_swing)
	var bob := 0.013 * breath - 0.08 * _land - 0.032 * compression
	var setback := _stock_kick * _handling[held].kick
	# The collision capsule lowers in one tick. Follow the visible shoulder
	# during the drop, but clear cover immediately when the trigger is down.
	var chest := body.chest()
	if body.low and not firing:
		chest.y += .60 * (1.0 - slide)
	gun.global_transform = Transform3D(weapon_frame, chest + basis.x * (0.212 - 0.24 * bank) +
		aim.z * (0.05 + setback) + Vector3.UP * bob)
	# A gun that is not aimed hangs with the arm that carries it.
	gun.transform = Transform3D.IDENTITY.interpolate_with(hang, 1.0 - raised_weight) * gun.transform
	for i in range(2):
		pose_leg(i, step_direction, gait, stride_scale, body.is_on_floor(), dt)
		var side := -1.0 if i == 0 else 1.0
		var socket := Vector3(side * SOCKET, 0.24, 0)
		var shoulder := Vector3(0, 0.035 * swing + 0.065 * shoulder_drive, 0.022 * weight)
		if i == _wall.limb:
			var lift := _wall.hand * (1.0 - _wall.release)
			shoulder.z += side * .58 * lift
			socket.y += .035 * lift
		if i == 0:
			# The shoulder rides up when the cable pulls the arm overhead.
			var overhead := maxf(0.0, (torso.basis.inverse() * basis.inverse() * _cable_axis).y) * _reach * _hang
			shoulder.z += side * .42 * overhead
			socket.y += .03 * overhead
		clavicles[i].transform = torso.transform * Transform3D(Basis.from_euler(shoulder), socket)
	var stock_position := torso.transform * Vector3(0.182, 0.217, 0.016)
	gun.position = gun.position.lerp(stock_position + gun.basis.z * setback, gait)
	# Carry the stock with the shoulder through the drop and the push back up.
	# Only cant the idle weapon. A tap must use the firing line immediately.
	if slide > 0.0:
		gun.basis *= Basis(Vector3.BACK, -.29 * slide * (1.0 - busy))
		var hold := stock_position + gun.basis.z * setback + Vector3(0, .025, -.07)
		if firing and body.low:
			hold.y = minf(hold.y, body.chest().y - body.global_position.y)
		gun.position = gun.position.lerp(hold, slide)
	if dive > 0.0:
		# Bring the barrel up with the lead boot, before the heel touches down.
		var tuck := Transform3D(Basis.from_euler(Vector3(-.48, -.18, -.32)), Vector3(.32, .16, -.07))
		var ready := Transform3D(Basis.from_euler(Vector3(-.18, -.06, -.29)), stock_position + Vector3(.05, 0, -.07))
		var carry := (torso.transform * tuck).interpolate_with(ready, smoothstep(.24, .98, _dive.brace))
		gun.transform = gun.transform.interpolate_with(carry, dive * (1.0 - busy))
	gun.position += torso.basis * Vector3(0.065 * arm_swing, -0.055 * carry_weight, -0.115 * carry_weight)
	# Seat the butt plate just inside the right shoulder. The shotgun comb
	# sits lower relative to the barrel, so lift its bore a little farther.
	var pad := shoulder_position(1) + Vector3(-.032, _handling[held].stock, -.085)
	if body.low and firing:
		pad.y = minf(pad.y, body.chest().y - body.global_position.y)
	gun.position = gun.position.lerp(pad + gun.basis.z * setback * .55, mount)
	if wall_carry > 0.0:
		# Keep the barrel outside the planted arm and clear of the wall.
		var holding := 1 - _wall.limb
		var carry_frame := _wall.frame * Basis.from_euler(Vector3(-.46, -.21 * _wall.away, -.23 * _wall.away))
		var carry_grip := shoulder_position(holding) + _wall.frame * Vector3(.075 * _wall.away, -.25, -.27)
		var carry_pose := Transform3D(carry_frame, carry_grip - carry_frame * GRIPS[holding])
		gun.transform = gun.transform.interpolate_with(carry_pose, wall_carry)
	if loading.weight > 0.0:
		var grip := gun.transform * GRIPS[1]
		var cant := Vector3(.68, -.31, loading.cant * .78) * loading.weight
		gun.basis *= Basis.from_euler(cant)
		gun.position = grip - gun.basis * GRIPS[1] + Vector3(-.04, .07, .04) * loading.weight
	# Keep a little bend in the support arm even when looking up or down.
	# Move the rifle before solving either arm so both grips stay attached.
	var support := gun.transform * GRIPS[0] - shoulder_position(0)
	var free_hand := maxf(_reach, maxf(_slide.brace, _dive.sweep))
	free_hand = maxf(free_hand, _skim_hand)
	gun.position += (support.limit_length(0.565) - support) * (1.0 - _hang) * (1.0 - free_hand)
	if air > 0.0:
		# Keep the stock against the shoulder as the hips swing to the side.
		var stock := torso.transform * Vector3(0.16, 0.235, -0.015)
		gun.position = gun.position.lerp(stock, air)
	if _lower_weapon > 0.0:
		var tuck := Transform3D(Basis.from_euler(Vector3(-.32, -.22, -.35)), Vector3(.31, .11, -.06))
		gun.transform = gun.transform.interpolate_with(torso.transform * tuck, _lower_weapon)
	if _spin_weight > 0.0:
		var palm := shoulder_position(1) + Vector3(.19, -.18 + .05 * sin(_spin_angle), -.32)
		gun.transform = twirl(gun.transform, palm)
	var cable_direction := basis.inverse() * _cable_axis
	for i in range(2):
		pose_arm(i, cable_direction, free_run, carry_weight)
	apply_pose()
	_last_velocity = body.velocity
	draw_cable(body, gloves[0].to_global(PALM))

# Swing the hips, spine and head around the chest. Returns the same motion, so
# whatever the body carries can move with it.
func hang_from_cable() -> Transform3D:
	if _swing_weight <= 0.0:
		return Transform3D.IDENTITY
	var turn := Basis.IDENTITY.slerp(_swing.trunk, _swing_weight)
	var chest := torso.transform * Vector3(0, 0.2, 0)
	var frame := Transform3D(turn, chest - turn * chest)
	for part: Node3D in [belt, spine, torso]:
		part.transform = frame * part.transform
	# Curl the spine a little, so the hips follow the chest instead of a stiff board.
	var trail := Basis.IDENTITY.slerp(_swing.legs, _swing_weight)
	belt.basis = belt.basis.slerp(trail * turn.inverse() * belt.basis, 0.45)
	spine.basis = spine.basis.slerp(trail * turn.inverse() * spine.basis, 0.2)
	spine.position = torso.position - spine.basis * Vector3(0, 0.21, 0)
	belt.position = spine.position
	# Keep the eyes close to level, as anyone watching where they are going would.
	helmet.position = torso.transform * Vector3(0, 0.39, 0)
	helmet.basis = Basis.IDENTITY.slerp(turn, 0.45) * helmet.basis
	return frame

# Solve a two-link limb with fixed segment lengths and a preferred bend direction.
func limb(upper: Node3D, lower: Node3D, start: Vector3, end: Vector3,
		pole: Vector3, a: float, b: float) -> Vector3:
	var axis := start.direction_to(end)
	var distance := clampf(start.distance_to(end), absf(a - b) + 0.001, a + b - 0.0001)
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var bend := pole.slide(axis).normalized()
	if bend.is_zero_approx():
		bend = Vector3.RIGHT.slide(axis).normalized()
	var joint := start + axis * along + bend * sqrt(maxf(0, a * a - along * along))
	var tip := start + axis * distance
	upper.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, start.direction_to(joint))), start)
	lower.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, joint.direction_to(tip))), joint)
	return tip

func advance_takeoff(body: Walker, dt: float) -> float:
	# Keep the push under an early dash so its first pose blends from the visible stance.
	if dt <= 0.0 or body.is_on_floor() or body.mantling or body.jump_number == Walker.Jump.WALL:
		_push_time = 0.0
	elif body.jump_number == Walker.Jump.GROUND:
		_push_time = 0.18
		for i in 2:
			_push_feet[i] = boots[i].position
		# Both feet share a standing jump. The lower boot drives a running jump.
		_push_side = clampf((_push_feet[0].y - _push_feet[1].y) / 0.12, -1.0, 1.0) * _run
	_push_time = maxf(0.0, _push_time - dt)
	var elapsed := 0.18 - _push_time
	return smoothstep(0.0, 0.03, elapsed) * (1.0 - smoothstep(0.03, 0.095, elapsed))

func landing_bend(body: Walker, dt: float) -> float:
	# Lower the hips as the boots settle. Keep the upper-body impact cue separate.
	if body.landing_speed > 0.0 and dt > 0.0:
		var impact := body.landing_speed
		_landing_depth = 0.155 * minf(impact / 16.0, 1.0)
		_landing_depth += 0.065 * smoothstep(16.0, 34.0, impact)
		_landing_time = 0.0
	if _landing_depth <= 0.0:
		return 0.0
	# A hop must not start a new crouch in midair.
	if not body.is_on_floor():
		_landing_depth = move_toward(_landing_depth, 0.0, dt * 4.0)
	else:
		_landing_time += dt
	var rise_end := 0.16 + 0.6 * _landing_depth
	var bend := smoothstep(0.0, 0.09, _landing_time)
	var rise := smoothstep(0.09, rise_end, _landing_time)
	if _landing_time >= rise_end:
		_landing_depth = 0.0
	return _landing_depth * bend * (1.0 - rise)

func update_plant(body: Walker, dt: float) -> void:
	# Compare world headings across several steps so a reversal through zero
	# still loads the next foot. Looking around alone cannot trigger a plant.
	var current := body.velocity.slide(Vector3.UP)
	if (dt <= 0.0 or not body.is_on_floor() or body.mantling
			or body.hook.active or _dash.weight > 0.0 or _hang > 0.0):
		_recent_travel = current
		_plant_weight = 0.0 if dt <= 0.0 else move_toward(_plant_weight, 0.0, dt * 14.0)
		return
	var target := 0.0
	if current.length_squared() > 1.0 and _recent_travel.length_squared() > 4.0:
		var alignment := current.normalized().dot(_recent_travel.normalized())
		var change := (current - _recent_travel).length()
		target = (1.0 - smoothstep(0.80, 0.98, alignment)) * smoothstep(3.0, 7.0, change)
	_recent_travel = _recent_travel.lerp(current, 1.0 - exp(-dt * 9.0))
	var rate := 28.0 if target > _plant_weight else 10.0
	_plant_weight = lerpf(_plant_weight, target, 1.0 - exp(-dt * rate))

func turn_bank(body: Walker, dt: float) -> float:
	var target := 0.0
	var previous := _last_velocity.slide(Vector3.UP)
	if dt > 0.0 and body.sprinting and body.is_on_floor() and previous.length_squared() > 1.0:
		# Remove acceleration along the old path before measuring sideways force.
		var lateral := body.velocity.slide(Vector3.UP).slide(previous.normalized()) / dt
		target = -deg_to_rad(5.0) * clampf(lateral.dot(basis.x) / 65.0, -1.0, 1.0)
	_turn_bank = lerpf(_turn_bank, target, 1.0 - exp(-dt * 12.0))
	return _turn_bank

func advance_stride(travel: Vector3, dt: float) -> void:
	var pace := travel.length()
	var slowdown := (_last_pace - pace) / maxf(dt, 0.001)
	_last_pace = pace
	var braking := smoothstep(25.0, 95.0, slowdown) * _run * (1.0 - _hang) * (1.0 - _dash.weight)
	_brake = lerpf(_brake, braking, 1.0 - exp(-dt * 18.0))
	# Sprint input fades before the player stops. Carry the initial braking effort
	# into the final step, then release it faster if the player accelerates again.
	var effort := braking * _sprint * maxf(0.0, -_stride_direction.z)
	var recovery := 8.0 if slowdown < -5.0 else 2.2
	_sprint_stop = maxf(effort, move_toward(_sprint_stop, 0.0, recovery * dt))
	# About 2.22 cycles/s at a run and 2.72 at a sprint. Bound the reach
	# after a dash so the planted leg can still bend at the knee.
	var cadence := minf(2.8, 1.22 + pace * 0.075) * smoothstep(0.0, 4.0, pace)
	_stride_length = minf(7.4, pace / maxf(0.1, cadence))
	stride = wrapf(stride + dt * TAU * cadence, 0.0, TAU)
	# Keep the last heading at a stop. Let the step shorten through a reversal.
	if pace > 0.1:
		var direction := travel / pace
		var follow := 1.0 if _run < 0.02 else 1.0 - exp(-dt * 22.0)
		_stride_direction = _stride_direction.lerp(direction, follow)
	var running := smoothstep(0.0, 11.5, pace)
	_run = lerpf(_run, running, 1.0 - exp(-dt * (26.0 if running > _run else 21.0)))
	if running == 0.0 and _run < 0.002:
		_run = 0.0
		# Start the next push with a supporting foot, even after a midair stop.
		stride = wrapf(roundf(stride / PI) * PI, 0.0, TAU)

func pose_leg(i: int, travel: Vector3, gait: float, stride_scale: float, grounded: bool, dt: float) -> void:
	var side := -1.0 if i == 0 else 1.0
	var angle := stride + PI * i
	var phase := wrapf(angle / TAU, 0.0, 1.0)
	var n := STRIDE_KEYS.size()
	var key := phase * n
	var k := floori(key)
	var step: Vector3 = STRIDE_KEYS[k].cubic_interpolate(STRIDE_KEYS[(k+1) % n],
		STRIDE_KEYS[(k+n-1) % n], STRIDE_KEYS[(k+2) % n], key - k)
	var hip := belt.transform * Vector3(side * HIP, -0.02, 0)
	# Work in the direction of the pelvis. Only the remaining sideways
	# motion is a strafe. A diagonal run gets the complete forward stride.
	var heading := Basis(Vector3.UP, _running.legs)
	var foot := Vector3(side * lerpf(.133, .115, gait), .103, side * .058 * (1.0 - gait))
	# A backpedal needs less heel lift and a shorter reach behind the hips.
	var back := maxf(0.0, travel.z)
	# Sweep at ground speed through stance. Ease into the swing on either side.
	var stance := wrapf(phase, -0.5, 0.5)
	var lateral := absf(travel.x)
	var plant := 1.0 - smoothstep(0.05, 0.115, absf(stance))
	var reach := step.x * stride_scale * (1.0 - 0.22 * back)
	var offset := travel * lerpf(reach, -stance * _stride_length, plant)
	# Shorten the inside step on a strafe and stagger the boots front to back.
	var width := 0.13 + 0.49 * smoothstep(-0.12, 0.12, side * offset.x)
	var sweep := 1.0 - smoothstep(0.025, 0.09, absf(stance))
	offset.x *= lerpf(width, 1.0, sweep)
	offset.x = side * maxf(-0.10, side * offset.x + 0.05 * lateral * sweep)
	offset.z += side * travel.x * 0.095
	# Shorten the last step before the knees straighten into the idle stance.
	var extension := gait * smoothstep(0.0, 0.62, gait)
	foot += offset * extension
	# Widen the stance near contact without moving a locked footprint.
	var brace := _plant_weight * (1.0 - smoothstep(0.05, 0.18, absf(stance)))
	foot.x += side * 0.045 * brace
	# Roll onto the ball of the foot. The toes stay flat until the heel rises.
	var roll_through := smoothstep(0.0, 0.035, minf(phase, 1.0 - phase))
	var boot_weight := extension * roll_through * (1.0 - 0.5 * lateral) * (1.0 - 0.58 * back)
	var pitch := step.z * boot_weight
	pitch *= 1.0 - 0.55 * brace
	var yaw := -side * 0.08 - travel.x * gait * 0.5
	var lift := maxf(0.0, step.y) * gait * (0.94 + 0.12 * _sprint)
	lift *= 1.0 - 0.42 * back - 0.52 * lateral
	# A sidestep has less room to push before the legs would cross.
	var support := (0.059 if stance > 0 else 0.046) * (1.0 - 0.37 * lateral - 0.24 * back)
	support = minf(support, 0.32 / maxf(1.0, _stride_length))
	support += 0.022 * brace
	var release := smoothstep(support, support + 0.055, absf(stance))
	lift *= 1.0 - brace
	lift = maxf(lift, 0.022 * gait) * release
	# Set the nearer foot down as the last stride settles, even between key poses.
	var settle := lerpf(0.27, 0.07, smoothstep(0.22, 0.33, absf(stance)))
	lift *= smoothstep(settle, settle + 0.34, gait)
	var transition := maxf(_hang, _dash.weight)
	var contact := _prints[i]
	var can_plant := grounded and transition == 0.0 and dt > 0.0 and _slide.weight == 0.0
	if can_plant:
		var frame := global_transform * Transform3D(heading, Vector3.ZERO)
		lift = contact.follow(frame, foot, yaw, lift, dt, _prints[1 - i].recovery == 0.0)
		if _brake > 0.15 and gait < 0.33 and contact.recovery < 0.18 and absf(stance) < 0.22:
			contact.recovery = 0.0
			lift = 0.0
		foot += contact.offset
		yaw += contact.swivel
	else:
		contact.planted = false
		contact.offset = Vector3.ZERO
		contact.swivel = 0.0
		contact.recovery = 0.0
	foot = heading * foot
	yaw += _running.legs
	var flex := maxf(0.0, -pitch) * (1.0 - smoothstep(0.085, 0.18, phase))
	var toe_pose := Transform3D(Basis(Vector3.RIGHT, flex), Vector3(0, -0.054, -0.113))
	var boot := Basis.from_euler(Vector3(pitch, yaw, 0))
	var toe := boot * (toe_pose * TOE_TIP)
	var sole := minf((boot * HEEL).y, minf((boot * BALL).y, toe.y))
	# Rotate around the contact instead of sliding the sole under a stationary ankle.
	var flat := Basis(Vector3.UP, yaw)
	var roll := flat * HEEL - boot * HEEL if pitch >= 0.0 else flat * (toe_pose.origin + TOE_TIP) - toe
	roll *= 1.0 - smoothstep(CONTACT_GAP, 0.045, lift)
	foot += roll
	foot.y = lift - sole
	var slope := Basis.IDENTITY
	if grounded and _dash.weight < 1.0 and _slide.weight < 1.0:
		var planted := fit_step(hip, foot, lift, roll, contact, gait)
		foot = planted.origin
		slope = planted.basis
		if can_plant and not contact.planted and lift == 0.0 and contact.recovery == 0.0:
			contact.planted = true
			contact.center = to_global(foot - slope * roll)
			contact.heading = yaw + rotation.y
	var air := Vector3(side * 0.165, 0.29 + side * 0.08, 0.11 + side * 0.17)
	air.y += (0.14 - side * 0.07) * _jump
	air.z += 0.15 * _jump
	var pole := heading * Vector3(side * 0.12 + travel.x * gait * 0.52, 0, -1)
	var hang := Basis.IDENTITY
	if _swing_weight > 0.0:
		# Stretch out under load and tuck the knees again as the weight comes off.
		hang = Basis.IDENTITY.slerp(_swing.legs, _swing_weight) * Basis(Vector3.UP, _swing.hip_turn * _swing_weight)
		var drop := Vector3(side * 0.03, lerpf(-0.60, -0.755, _swing.strain) + side * 0.05, 0.05 + side * lerpf(0.17, 0.10, _swing.strain))
		air = air.lerp(hip + hang * drop, _swing_weight)
		pole = hang * pole
	foot = foot.lerp(air, _hang)
	pitch += -0.38 * _hang
	var hover_leg := _hover * (1.0 - maxf(maxf(_dash.weight, _dive.weight), maxf(_mantle, maxf(_slide.weight, _wall.weight))))
	if hover_leg > 0.0:
		var hover_foot := Vector3(side * 0.145, 0.24 - side * 0.055 + 0.015 * sin(_time * 4.5 + side), 0.08 + side * 0.11)
		foot = foot.lerp(hover_foot, hover_leg)
		pitch = lerpf(pitch, -0.52, hover_leg)
	if _push_time > 0.0:
		var elapsed := 0.18 - _push_time
		var lead := maxf(0.0, -side * _push_side)
		var support_weight := 1.0 - lead
		var extend := smoothstep(0.025, 0.085, elapsed)
		var release_time := lerpf(0.09, 0.18, support_weight)
		var hold := 1.0 - smoothstep(0.025 + 0.05 * support_weight, release_time, elapsed)
		# Extend the planted leg and point the boot as the other knee comes up.
		var toe_off := hip + heading * Vector3(side * 0.055, -0.79, 0.14)
		var launch_foot := _push_feet[i].lerp(toe_off, extend * support_weight)
		foot = foot.lerp(launch_foot, hold)
		# Drive the free knee forward, then let it settle into the airborne pose.
		var knee_drive := lead * extend * smoothstep(0.0, 0.10, _push_time)
		foot += heading * Vector3(0.0, 0.075, -0.18) * knee_drive
		pitch = lerpf(pitch, -0.78, extend * support_weight * hold)
	if _dive.weight > 0.0:
		var tuck := _dive.step(side)
		var ankle_offset := Vector3(side * .09, tuck.x, tuck.y).rotated(Vector3.UP, _dive.twist)
		foot = foot.lerp(hip + ankle_offset.limit_length(LEG_REACH), _dive.weight)
		var knee := Vector3(side * .23, -1, -.36).lerp(Vector3(side * .35, .3, -1), _dive.brace)
		pole = pole.lerp(knee, _dive.weight)
		pitch = lerpf(pitch, tuck.z, _dive.weight)
		yaw += _dive.twist * _dive.weight
	if _dash.weight > 0.0:
		var reach_pose := _dash.air_step(side)
		var offset_from_hip := _dash.trail * reach_pose.x + Vector3.UP * reach_pose.y
		foot = foot.lerp(hip + offset_from_hip.limit_length(LEG_REACH), _dash.weight)
		pole.y = (0.75 - 2.0 * _dash.trail.z) * _dash.weight
		if _dash.trail.z > 0.0:
			pole.x -= _dash.trail.x * _dash.diagonal * _dash.weight
			pole.y -= _dash.diagonal * _dash.weight
		pitch = lerpf(pitch, reach_pose.z, _dash.weight)
		yaw += _dash.air_pose.y * _dash.weight
	if _mantle > 0.0:
		# Drive the left knee up, then put the boot down as the hips cross the edge.
		var lead_boot := Vector3(-.17, .33, .04).lerp(Vector3(-.19, .57, -.32), _press)
		lead_boot = lead_boot.lerp(Vector3(-.14, .105, -.19), _step_over)
		var trail := Vector3(.16, .22, .38).lerp(Vector3(.16, .31, .13), _step_over)
		foot = foot.lerp(lead_boot if i == 0 else trail, _mantle)
		pitch = lerpf(pitch, -.32 * (1.0 - _press) if i == 0 else -.75, _mantle)
	var boot_frame := hang * slope.slerp(Basis.IDENTITY, transition) * Basis.from_euler(Vector3(pitch, yaw, 0))
	if _slide.weight > 0.0:
		var key_pose := _slide.step(side)
		var turn := Basis(Vector3.UP, _slide.turn)
		var frame := turn * Basis.from_euler(Vector3(key_pose.z, -.19 * side, 0))
		var ankle := turn * Vector3(.19 if i == 1 else -.28, 0, -key_pose.x)
		var tip := toe_pose.origin + TOE_TIP
		ankle.y = key_pose.y - minf((frame * HEEL).y, (frame * tip).y)
		if grounded:
			var fitted := fit_step(hip, ankle, key_pose.y, Vector3.ZERO, contact)
			ankle = fitted.origin
			frame = fitted.basis * frame
		var bend := Vector3(-.86, .42, -.82) if i == 0 else Vector3(.18, 1.0, -.4)
		pole = pole.lerp(turn * bend, _slide.weight)
		foot = foot.lerp(ankle, _slide.weight)
		boot_frame = boot_frame.slerp(frame, _slide.weight)
		toe_pose.basis = toe_pose.basis.slerp(Basis.IDENTITY, _slide.weight)
	var lead_leg := i == _wall.limb
	var plant_weight := _wall.weight * (1.0 if lead_leg else _wall.trail)
	if plant_weight > 0.0:
		foot = foot.lerp(_wall.ankle(lead_leg), plant_weight)
		var bend := Vector3(-.85 * _wall.away, .68, .22 if lead_leg else -.22)
		pole = pole.lerp(_wall.frame * bend, plant_weight)
		heading = heading.slerp(_wall.frame * Basis(Vector3.UP, PI * .5 * _wall.away), plant_weight)
		boot_frame = boot_frame.slerp(_wall.boot(), plant_weight)
		toe_pose.basis = toe_pose.basis.slerp(Basis.IDENTITY, plant_weight)
	if _wall.skim > 0.0:
		var near_wall := i == _wall.skim_limb
		var stride_axis := _wall.skim_forward
		var kick := _wall.skim_step(near_wall)
		foot = foot.lerp(hip + kick, _wall.skim)
		var drive := stride_axis + Vector3.UP * (.1 if near_wall else .85)
		pole = pole.lerp(drive + Vector3.RIGHT * side * .24, _wall.skim)
		var direction := Basis(Vector3.UP, atan2(-stride_axis.x, -stride_axis.z))
		heading = heading.slerp(direction, _wall.skim)
		var point := -.72 - .51 * _wall.sweep if near_wall else -.28
		boot_frame = boot_frame.slerp(direction * Basis(Vector3.RIGHT, point), _wall.skim)
		toe_pose.basis = toe_pose.basis.slerp(Basis.IDENTITY, _wall.skim)
	boots[i].position = solve_leg(i, hip, foot, pole, heading)
	boots[i].basis = boot_frame
	if plant_weight > 0.0:
		# Align the shin guard with the toe without changing either joint.
		var up := shins[i].basis.y.normalized()
		var forward := -boot_frame.z.slide(up)
		if forward.length_squared() > .01:
			var aligned := Basis.looking_at(forward.normalized(), up)
			shins[i].basis = shins[i].basis.orthonormalized().slerp(aligned, plant_weight)
	# Keep the sole above the floor as the stride resumes after a landing or dash.
	if _dash.weight < 1.0 and transition > 0.0 and _hang < 1.0 and _slide.weight == 0.0:
		var base := boots[i].transform
		var correction := -minf((base * HEEL).y, (base * toe_pose * TOE_TIP).y)
		if correction > 0.0:
			var ankle := boots[i].position + Vector3.UP * correction
			boots[i].position = solve_leg(i, hip, ankle, pole, heading)
	toes[i].transform = boots[i].transform * toe_pose

func solve_leg(i: int, hip: Vector3, foot: Vector3, pole: Vector3, heading: Basis) -> Vector3:
	var ankle := limb(thighs[i], shins[i], hip, foot, pole, 0.415, 0.402)
	# The two-link solve sets the bend plane but leaves axial twist free.
	# Turn the knee plates and shin guards with the boots.
	thighs[i].basis *= heading
	shins[i].basis *= heading
	return ankle

func fit_step(hip: Vector3, foot: Vector3, clearance: float, roll: Vector3, contact: Footprint, gait := 0.0) -> Transform3D:
	# A different plane can support each boot at the lip of a ramp.
	var at := global_transform * Vector3(foot.x, 0, foot.z)
	var hit := {}
	if clearance < 0.19 or _slide.weight > 0.0:
		hit = Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * .3, at - Vector3.UP * .35, 1)
	if hit.is_empty() or hit.normal.y <= 0.7:
		if gait > 0.0:
			foot = foot.lerp(hip + RunPose.soften(foot - hip, Vector3.UP, clearance), gait)
		return Transform3D(Basis.IDENTITY, foot)
	var normal: Vector3 = basis.inverse() * hit.normal
	var surface: Vector3 = hit.position
	var align := 1.0 - smoothstep(0.02, 0.19, clearance)
	var slope := Basis.IDENTITY.slerp(Basis(Quaternion(Vector3.UP, normal)), align)
	var shift := (slope * roll - roll).slide(Vector3.UP)
	foot += shift
	foot.y += (surface.y - at.y + (foot.y - shift.dot(normal)) / normal.y - foot.y) * align
	if gait > 0.0 and not contact.planted:
		foot = foot.lerp(hip + RunPose.soften(foot - hip, slope.y, clearance), gait)
	# Limit reach along the surface to keep the knee slightly bent on a descent.
	var reach := foot - hip
	var across := reach.slide(normal)
	var depth := reach.dot(normal)
	var span := sqrt(maxf(0.0, LEG_REACH * LEG_REACH - depth * depth))
	if contact.planted and across.length() > span + 0.002:
		contact.release()
		foot += normal * 0.006
	foot += across.limit_length(span) - across
	return Transform3D(slope, foot)

func sole_center(i: int) -> Vector3:
	return boots[i].to_global((HEEL + BALL) * 0.5)

func wall_sole() -> Vector3:
	return toes[_wall.limb].to_global(TOE_TIP)

func shoulder_position(i: int) -> Vector3:
	return clavicles[i].transform * Vector3((SHOULDER - SOCKET) * (-1.0 if i == 0 else 1.0), 0.015, 0)

func pose_arm(i: int, cable_direction: Vector3, free_run: float, carry_weight: float) -> void:
	var side := -1.0 if i == 0 else 1.0
	var shoulder := shoulder_position(i)
	var wrist := gun.transform * GRIPS[i]
	if i == 0:
		wrist = wrist.lerp(gun.transform * loading.grip, loading.hand)
		wrist = wrist.lerp(shoulder + Vector3(-.08, -.32, -.25), _spin_weight)
	var grip_frame := (gun.basis * HOLDS[i]).orthonormalized()
	if i == 1 and shotgun.visible:
		wrist = gun.transform * (lever.transform * (GRIPS[i] - lever.position))
	if _spin_weight > 0.0:
		# The hand stays level while the gun turns around it.
		grip_frame = (gun.basis * Basis(Vector3.RIGHT, -_spin_angle) * HOLDS[i]).orthonormalized()
		if i == 1:
			var palm := grip_frame * (PALM * Vector3(-1, 1, 1))
			wrist = wrist.lerp(gun.transform * loop_center() - palm, _spin_weight)
	if i == 0 and _dive.sweep > 0.0:
		wrist = wrist.lerp(shoulder + _dive.hand(), _dive.sweep)
	if i == 0 and _slide.brace > 0.0:
		wrist = wrist.lerp(_slide.palm(shoulder), _slide.brace)
	if i == 0 and _reach > 0:
		wrist = wrist.lerp(shoulder + cable_direction * 0.57, _reach)
	if i == 0 and _brace > 0.0:
		var release := shoulder + Vector3(-.12, -.47, .12)
		var contact := _local_palm.lerp(release, _step_over)
		wrist = wrist.lerp(contact, _brace)
	# Let the trigger elbow open as the stock comes across the ribs.
	var tucked := Vector3(-0.86, -1, -0.22) if i == 0 else Vector3(0.28, -1, 0.55)
	var relaxed := Vector3(-0.74, -1, 0.55) if i == 0 else Vector3(0.38, -1, 0.85)
	var pole := relaxed.lerp(tucked, free_run)
	var elbow_swing := sin(stride + 0.16)
	pole.x += carry_weight * (0.18 * elbow_swing if i == 0 else 0.83 - 0.40 * elbow_swing)
	if i == 0:
		# Reach around the chest to the receiver, with the elbow out in front.
		pole = pole.lerp(Vector3(-1, -.35, -.75), loading.hand)
	pole = clavicles[i].basis * pole
	if i == _wall.limb and _wall.hand > 0.0:
		# Open the arm in front of the chest. A straight blend to the
		# opposite grip would pull the wrist through the ribs on push-off.
		var reach := shoulder + _wall.frame * Vector3(.09 * side, -.09, -.43)
		var high := _wall.palm
		var span := (high - shoulder).slide(Vector3.UP).length_squared()
		var length := .586 - .012 * _wall.compression
		high.y = shoulder.y + sqrt(maxf(0.0, length * length - span)) + _wall.pull()
		var target := high.lerp(reach, _wall.release)
		var swing := 4.0 * _wall.hand * (1.0 - _wall.hand)
		wrist = wrist.lerp(target, _wall.hand) + _wall.frame * Vector3(side * (.035 + .125 * _wall.release), 0, -.20) * swing
		var bend := Vector3(.12 * _wall.away, .04, -.44).lerp(Vector3(.35 * side, -.65, -.16), _wall.release)
		pole = pole.lerp(_wall.frame * bend, _wall.hand)
		pole += _wall.frame.x * _wall.away * swing * (1.0 - _wall.release) * .85
	if i == 0 and _skim_hand > 0.0:
		wrist = wrist.lerp(shoulder + _wall.skim_hand(), _skim_hand)
		pole = pole.lerp(Vector3(-.68, -.4, .25), _skim_hand)
	gloves[i].position = limb(arms[i], forearms[i], shoulder, wrist, pole, 0.303, 0.286)
	# Swing each segment from the one above it, so sleeves never wring at a joint.
	var above := clavicles[i]
	for part: Node3D in [arms[i], forearms[i]]:
		var loose := above.basis.orthonormalized() * _rests[above].inverse() * _rests[part]
		part.basis = Basis(Quaternion(-loose.y, -part.basis.y.normalized())) * loose
		above = part
	var free := maxf(_reach, _brace) if i == 0 else 0.0
	if i == 0:
		free = maxf(free, maxf(_skim_hand, maxf(_dive.sweep, _slide.brace)))
	if i == 0:
		free = maxf(free, _spin_weight)
	# Blend rotations only. A rolled weapon and a nearly straight arm can
	# accumulate enough scale error to invalidate the quaternion conversion.
	gloves[i].basis = grip_frame.slerp(forearms[i].basis.orthonormalized(), free)
	if i == _wall.limb and _wall.weight > 0.0:
		# The glove mesh points down its local Y axis. Follow the forearm
		# through the release instead of folding the wrist back to face the wall.
		var plant := _wall.frame * Basis(Vector3.BACK, -PI * _wall.away)
		var aligned := Basis(Quaternion(plant.y, forearms[i].basis.y.normalized())) * plant
		aligned = aligned.slerp(plant, _wall.hand * (1.0 - _wall.release) * .82)
		gloves[i].basis = gloves[i].basis.slerp(aligned, _wall.weight * (1.0 - _shooting))

func draw_cable(body: Walker, wrist: Vector3) -> void:
	var hook := body.hook
	if not hook.deployed:
		cable.hide()
		return
	var flight := hook.point - hook.tip if hook.flying else Vector3.ZERO
	var sag := 0.0
	if hook.active and not hook.taut:
		# Measure physical slack independently of the animated wrist and camera.
		var distance := body.cable_mount().distance_to(hook.tip)
		var slack := maxf(0.0, hook.length - distance)
		sag = minf(.45 * sqrt(slack * (hook.length + distance)), .75 + slack * .5)
	cable.place(wrist, hook.tip, hook.normal, flight, sag, _vibration if hook.taut else 0.0, body.pump_strength)
