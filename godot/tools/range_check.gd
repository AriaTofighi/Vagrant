extends SceneTree

# Stationary Warden in an empty world. Rotate the target off the world axes
# so an armor test against a fixed direction cannot accidentally pass.
const Target = preload("res://combat/target.gd")
const Warden = preload("res://combat/enemies/warden.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const Weapon = preload("res://combat/weapon.gd")
const Bullets = preload("res://combat/bullets.gd")
const Command = preload("res://player/command.gd")
const ChaseCamera = preload("res://player/chase_camera.gd")
const Defaults = preload("res://tuning/practice.tres")
const Setup = preload("res://tuning/setup.gd")
const DT := 1.0 / 120.0
var tune: Setup = Defaults.duplicate()
var target := Warden.new()
var bullets := Bullets.new()
var valid := true

func _initialize() -> void:
	call_deferred("begin")

func begin() -> void:
	var arena := Node3D.new()
	root.add_child(arena)
	arena.add_child(target)
	arena.add_child(bullets)
	target.spawn(Vector3.ZERO, DifficultyProfile.for_tier(0), null, null, AABB())
	target.rotation.y = .63
	check_recoil()

func check(condition: bool, detail: String) -> void:
	if not condition:
		valid = false
		printerr("FAIL ", detail)

func check_recoil() -> void:
	var camera := ChaseCamera.new()
	root.add_child(camera)
	camera.reset(Vector3.ZERO)
	var initial := camera.pitch
	for degrees: float in [.14, .294, .462, .644, .84, .84]:
		camera.apply_recoil(false)
		camera._recover_recoil(DT)
		if degrees == .14:
			check(is_equal_approx(rad_to_deg(camera.recoil), .10), "gradual carbine lift")
		for tick in 12:
			camera._recover_recoil(DT)
		check(is_equal_approx(rad_to_deg(camera.recoil), degrees), "carbine rise %s" % degrees)
	camera.look(Vector2.DOWN * (.5 / tune.sensitivity), tune)
	check(is_equal_approx(rad_to_deg(camera.recoil), .34), "manual compensation")
	for tick in 38:
		camera._recover_recoil(DT)
	camera.place()
	check(is_zero_approx(camera.recoil) and is_equal_approx(camera.aim.get_euler().x, initial), "return to aim")
	camera.apply_recoil(true)
	check(is_equal_approx(rad_to_deg(camera.recoil), 1.05), "shotgun kick")
	camera.queue_free()

func fire(face: Vector3, distance: float, boom: float, shotgun: bool) -> int:
	var gun := Weapon.new()
	var cmd := Command.new()
	if shotgun:
		cmd.weapon_slot = 2
		gun.advance_action(cmd, -1, DT)
		cmd.weapon_slot = 0
		for i in 25:
			gun.advance_action(cmd, -1, DT)
	# Distances are measured to the actual collider face, including the core.
	var surface := Vector3(0, 1.65, -.825)
	if face == Vector3.BACK:
		var collider := target.core.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
		var box := collider.shape as BoxShape3D
		surface = target.to_local(collider.to_global(face * box.size * .5))
	elif face == Vector3.RIGHT:
		surface = Vector3(1.25, 1.65, 0)
	var center := target.to_global(surface)
	var outward := target.global_basis * face
	var frame := Basis.looking_at(-outward, Vector3.UP)
	var view := Transform3D(frame, center + outward * (distance + boom))
	var eye := center + outward * distance - frame.x * tune.shoulder
	cmd.fire = true
	cmd.fire_pressed = true
	var fired := gun.tick(DT, cmd, 1, eye, view, eye - outward * .4,
		target.get_world_3d().direct_space_state, tune)
	# Launch it for real, and step until it has all landed.
	var arrivals: Array[Weapon.Shot] = []
	var catch := func(landing: Weapon.Shot, _at: Vector3) -> void: arrivals.append(landing)
	bullets.landed.connect(catch)
	if fired:
		bullets.launch(fired, DT)
	for i in 60:
		bullets.tick(DT)
	bullets.landed.disconnect(catch)
	var label := "%s %s %.1f m boom %.1f" % [Weapon.Kind.keys()[gun.kind], face, distance, boom]
	if fired:
		check(arrivals.size() == 1, label + " lands as one hit (%d)" % arrivals.size())
	var shot: Weapon.Shot = arrivals[0] if not arrivals.is_empty() else null
	if not shot or not shot.hits.has(target):
		check(false, label + " missed")
		return 0
	var hit := shot.hits[target as Target]
	check(shot.impacts[0].point.distance_to(center) < .005, label + " center")
	check(fired.impacts.size() == (13 if shotgun else 1), label + " pattern")
	if shotgun:
		var diameter := 2.0 * gun.sight_spread * (distance + boom)
		check(absf(diameter - 2.0 * distance * tan(deg_to_rad(4))) < .005, label + " reticle")
		if face == Vector3.FORWARD and distance <= 14:
			check(hit.counts[Weapon.Zone.ARMOR] == 13, label + " armor")
			check(absf(shot.impacts.back().point.distance_to(center) * 2.0 - diameter) < .005, label + " width")
		if face == Vector3.BACK and distance == 14:
			check(hit.counts[Weapon.Zone.CORE] == 5 and hit.counts[Weapon.Zone.BODY] == 8, label + " mixed")
		if distance == 26:
			check(shot.impacts[0].damage < Weapon.PELLET_DAMAGE * tune.front_multiplier, label + " falloff")
	target.hp = target.maximum
	gun.apply_damage(shot)
	check(target.maximum - target.hp == hit.amount, label + " HP")
	print(label, " body/armor/core=", hit.counts, " damage=", hit.amount)
	return hit.amount

func _physics_process(_dt: float) -> bool:
	if not target.is_inside_tree():
		return false
	for boom: float in [2.5, 7.0]:
		for distance: float in [7.0, 14.0]:
			check(fire(Vector3.FORWARD, distance, boom, true) == 186, "round armor once")
			check(fire(Vector3.BACK, distance, boom, true) == (676 if distance == 7 else 468), "rear")
		check(fire(Vector3.RIGHT, 7, boom, true) == 338, "side")
		check(fire(Vector3.RIGHT, 7, boom, false) == 28, "carbine body")
		check(fire(Vector3.BACK, 7, boom, false) == 70, "carbine core")
		var carbine := fire(Vector3.FORWARD, 26, boom, false)
		var shotgun := fire(Vector3.FORWARD, 26, boom, true)
		check(carbine == 15 and carbine * tune.rate > shotgun / Weapon.CYCLE, "carbine at range")
	quit(0 if valid else 1)
	return false
