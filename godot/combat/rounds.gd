extends Node3D

# Every round in the air. bullets.gd flies the Carbine's, the Shotgun's and the
# Bow's. Launched darts and arrows steer towards enemies. The Blaster's orbs burst, and act like flak against anything in the air. Both
# keep the damage they left the barrel with, so changing guns or slowing down in
# the meantime makes no difference.
const Kit = preload("res://art/kit.gd")
const Weapon = preload("res://combat/weapon.gd")
const Source = preload("res://combat/source.gd")
const Target = preload("res://combat/target.gd")
const Enemy = preload("res://combat/enemy.gd")
const Plate = preload("res://combat/plate.gd")
const Bullets = preload("res://combat/bullets.gd")
const Plasma = preload("res://art/plasma.gdshader")

const DART_SPEED := 95.0
const DART_FULL_RANGE := 40.0
const DART_FAR_RANGE := 70.0
const DART_FAR_SCALE := .40
const DART_LIFE := 1.0
# Turning is limited, so a dart cannot reach a target far off the sight line
# at close range. Aim still matters.
const DART_TURN := deg_to_rad(120.0)
const SEEK_RANGE := 48.0
const SEEK_CONE := deg_to_rad(7.0)
# Each dart already chasing a target makes it look this much further off line,
# which shares a volley across a crowd.
const CROWDING := deg_to_rad(5.0)
const SEEK_EVERY := 4
# Looser than the real limits, because an enemy's position is at its feet.
const SEEK_FAR := SEEK_RANGE + 8.0
const SEEK_NEAR := 8.0
const DART_SPREAD := deg_to_rad(1.1)
const ORB_SPEED := Weapon.BLASTER_SPEED
const ORB_LIFE := 1.6
# An orb bursts this close to a machine, so a near miss still counts.
const ORB_FUSE := 1.1
# Flying machines have no floor beneath them to catch the blast. Orbs bend
# towards them a little and burst from further out.
const FLAK_FUSE := 3.0
const FLAK_CONE := deg_to_rad(8.0)
const FLAK_TURN := deg_to_rad(35.0)
const BLAST_LIFE := .36
# A Sinkhole orb drags machines in for this long before it bursts.
const WELL_TIME := .9
const WELL_REACH := 11.0
const WELL_PULL := 18.0
const TRAIL := 12
const MISSILE_SPEED := 62.0
const MISSILE_SIZE := 2.6
const MISSILE_TINT := Color("ffb84f")
const DART_TINT := Color("35eaff")
const ORB_TINT := Color("9465ff")

# One finished hit. origin is where a blast went off.
signal landed(shot: Weapon.Shot, origin: Vector3)

class Round:
	var shot: Weapon.Shot
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var travelled := 0.0
	var ttl := 0.0
	var age := 0
	var aim: Target
	var sighted := 0 # Instance ID of the target under the crosshair.
	# An orb fired at a machine on the ground ignores anything flying past.
	var flak := false
	var well := -1.0
	# The enemy an orb hangs on, and where on it.
	var host: Target
	var grip := Vector3.ZERO
	var hit: Dictionary = {}
	var trail: Array[Vector3] = []
	var part: Node3D
	# Enemies it has gone through, and the collision shapes to ignore.
	var pierced := 0
	var passed: Array[RID] = []
	var orb: bool:
		get: return shot.kind == Weapon.Kind.BLASTER

class Blast:
	var part: MeshInstance3D
	var core: MeshInstance3D
	var ring: MeshInstance3D
	var paint: StandardMaterial3D
	var light: OmniLight3D
	var life := 0.0
	var radius := Weapon.BLAST_RADIUS

var rounds: Array[Round] = []
var bullets := Bullets.new()
var _darts: Array[Node3D] = []
var _orbs: Array[Node3D] = []
var _arrows: Array[Node3D] = []
var _blasts: Array[Blast] = []
var _ribbon := ImmediateMesh.new()
var _ribbon_paint := StandardMaterial3D.new()
var _drawn := false
var _camera_position := Vector3.ZERO
# Darts on their way to each target, counted once per step.
var _chasing: Dictionary[Target, int] = {}
var _dart_core_mesh: CylinderMesh
var _dart_sheath_mesh: CylinderMesh
var _orb_core_mesh: SphereMesh
var _orb_halo_mesh: SphereMesh
var _blast_outer_mesh: SphereMesh
var _blast_core_mesh: SphereMesh
var _blast_ring_mesh: TorusMesh
var _plasma_mat: ShaderMaterial

func _ready() -> void:
	add_child(bullets)
	bullets.landed.connect(landed.emit)
	_ribbon_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ribbon_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ribbon_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ribbon_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ribbon_paint.vertex_color_use_as_albedo = true
	var trails := _visual(_ribbon, _ribbon_paint)
	# The mesh is rebuilt in world space every frame.
	trails.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(trails)
	_dart_core_mesh = _spindle(false)
	_dart_sheath_mesh = _spindle(true)
	_orb_core_mesh = _ball(.15, 16)
	_orb_halo_mesh = _ball(.34)
	_blast_outer_mesh = _ball(1.0, 40)
	_blast_core_mesh = _ball(1.0, 24)
	_blast_ring_mesh = TorusMesh.new()
	_blast_ring_mesh.inner_radius = .95
	_blast_ring_mesh.outer_radius = 1.0
	_blast_ring_mesh.rings = 48
	_blast_ring_mesh.ring_segments = 6
	_plasma_mat = _plasma()
	for i in 4:
		_blasts.append(_make_blast())

func _process(_dt: float) -> void:
	_draw_trails(_camera_position)

func _visual(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = paint
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return part

func _ball(radius: float, segments := 24) -> SphereMesh:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = segments
	@warning_ignore("integer_division")
	ball.rings = segments / 2
	return ball

func _plasma() -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = Plasma
	return paint

func _spindle(sheath: bool) -> CylinderMesh:
	var spindle := CylinderMesh.new()
	spindle.top_radius = .002
	spindle.bottom_radius = .048 if sheath else .026
	spindle.height = .46 if sheath else .62
	spindle.radial_segments = 6
	return spindle

func _make_dart() -> Node3D:
	# A white-hot needle inside a cyan sheath, nose along local -Z.
	var dart := Node3D.new()
	for sheath: bool in [false, true]:
		var part := _visual(_dart_sheath_mesh if sheath else _dart_core_mesh, Kit.material(DART_TINT if sheath else Color("e8fdff"), 2.4 if sheath else 3.4))
		part.rotation.x = -PI * .5
		part.position.z = .05 if sheath else 0.0
		dart.add_child(part)
	add_child(dart)
	return dart

func _make_orb() -> Node3D:
	var orb := Node3D.new()
	orb.add_child(_visual(_orb_core_mesh, Kit.material(Color("f0e8ff"), 3.6)))
	orb.add_child(_visual(_orb_halo_mesh, _plasma_mat))
	add_child(orb)
	return orb

func _make_blast() -> Blast:
	var blast := Blast.new()
	blast.part = _visual(_blast_outer_mesh, _plasma_mat)
	blast.core = _visual(_blast_core_mesh, _plasma_mat)
	blast.paint = Kit.material(Color("c9b0ff"), 2.8).duplicate() as StandardMaterial3D
	blast.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blast.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blast.ring = _visual(_blast_ring_mesh, blast.paint)
	blast.light = OmniLight3D.new()
	blast.light.light_color = Color("b18cff")
	blast.light.omni_range = 13.0
	blast.light.shadow_enabled = false
	for part: Node3D in [blast.part, blast.core, blast.ring, blast.light]:
		part.hide()
		add_child(part)
	return blast

# A launched arrow looks like the one that called it.
func _make_arrow() -> Node3D:
	var arrow := Node3D.new()
	var part := MeshInstance3D.new()
	part.mesh = Bullets.Bow.arrow_mesh()
	part.scale = Vector3.ONE * Bullets.ARROW_SIZE
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arrow.add_child(part)
	add_child(arrow)
	return arrow

func _pool(item: Round) -> Array[Node3D]:
	if item.orb:
		return _orbs
	return _arrows if item.shot.draw > 0.0 else _darts

func _take(item: Round) -> Node3D:
	var pool := _pool(item)
	if not pool.is_empty():
		return pool.pop_back()
	if item.orb:
		return _make_orb()
	return _make_arrow() if item.shot.draw > 0.0 else _make_dart()

# --- Firing --------------------------------------------------------------

func fire(shot: Weapon.Shot, dt: float) -> void:
	if shot.kind == Weapon.Kind.BLASTER:
		launch(shot, shot.heading)
	else:
		bullets.launch(shot, dt)

func launch(shot: Weapon.Shot, forward: Vector3) -> Round:
	var item := Round.new()
	item.shot = shot
	var start := shot.impacts[0]
	item.position = start.origin
	# Converge on the sight. Up close the aim point can sit beside the barrel.
	var heading := start.origin.direction_to(start.point)
	if heading.dot(forward) < .7:
		heading = forward
	if item.orb:
		item.velocity = heading * ORB_SPEED
		item.ttl = ORB_LIFE
	else:
		# A fixed spiral, so a recording replays the same burst.
		var turn := shot.number * 2.39996
		var lean := DART_SPREAD * sqrt(fposmod(shot.number * .618034, 1.0))
		var side := heading.cross(Vector3.RIGHT if absf(heading.y) > .99 else Vector3.UP).normalized()
		heading = heading.rotated(side.rotated(heading, turn), lean)
		item.velocity = heading * (MISSILE_SPEED if shot.missile else DART_SPEED)
		item.ttl = DART_LIFE * (2.0 if shot.missile else 1.0)
	# A dart that pierces starts again from a shot whose target may be long gone.
	var aimed: Enemy
	if is_instance_valid(start.aimed_at):
		item.sighted = start.aimed_at.get_instance_id()
		aimed = start.aimed_at as Enemy
	item.flak = item.orb and (aimed == null or aimed.flying)
	item.trail.append(item.position)
	item.part = _take(item)
	_place(item)
	item.part.reset_physics_interpolation()
	item.part.scale = Vector3.ONE * (MISSILE_SIZE if shot.missile else 1.0)
	item.part.show()
	rounds.append(item)
	return item

# A new dart with the bonuses of the shot behind it.
static func dart(source: Weapon.Shot, number: int, share := 1.0) -> Weapon.Shot:
	var shot := Weapon.Shot.new()
	shot.kind = Weapon.Kind.BOW
	shot.draw = source.draw
	shot.source = Source.Kind.SMART
	shot.shooter_id = source.shooter_id
	shot.sequence = source.sequence
	shot.number = source.number + number
	shot.eye = source.eye
	shot.base = source.base
	shot.scale = source.scale * share
	shot.weak_multiplier = source.weak_multiplier
	shot.front_multiplier = source.front_multiplier
	return shot

# Send a dart from anywhere to one target. It can set out another way and turn.
func fork(shot: Weapon.Shot, at: Vector3, prey: Target, way := Vector3.ZERO) -> void:
	var heading := way if way != Vector3.ZERO else at.direction_to(center(prey))
	if heading == Vector3.ZERO:
		return
	shot.heading = heading
	var start := Weapon.Impact.new()
	start.origin = at
	start.point = at + heading * SEEK_RANGE
	shot.impacts.append(start)
	launch(shot, heading).aim = prey

func _place(item: Round) -> void:
	var up := Vector3.RIGHT if absf(item.velocity.normalized().y) > .99 else Vector3.UP
	var turned := Basis.looking_at(item.velocity, up)
	if item.shot.missile:
		turned = turned.scaled(Vector3.ONE * MISSILE_SIZE)
	item.part.global_transform = Transform3D(turned, item.position)

# --- Seeking -------------------------------------------------------------

static func center(target: Target) -> Vector3:
	var enemy := target as Enemy
	if enemy:
		return enemy.position + (Vector3.ZERO if enemy.flying else Vector3.UP * enemy.marker_height * .42)
	return target.global_position + Vector3.UP * (Plate.HEIGHT if target is Plate else 1.2)

# Walls are never sought, and a sleeping Agent has to be aimed at.
static func _alive(target) -> bool:
	return is_instance_valid(target) and target is Target and target.is_inside_tree() and target.hp > 0 and target.collision_layer != 0

static func _seekable(target: Target) -> bool:
	return _alive(target) and (target is Enemy or target is Plate)

static func _airborne(target: Target) -> bool:
	return target is Enemy and (target as Enemy).flying

func seek(item: Round, targets: Array[Target], space: PhysicsDirectSpaceState3D) -> Target:
	var heading := item.velocity.normalized()
	var best: Target
	var score := INF
	for target in targets:
		# Most of a crowd is behind the dart or out of reach. Rule it out first.
		var away := target.position - item.position if target is Enemy else Vector3.ZERO
		if away.length_squared() > SEEK_FAR * SEEK_FAR or (away.dot(heading) < -SEEK_NEAR):
			continue
		if not _seekable(target):
			continue
		var sighted := target.get_instance_id() == item.sighted
		if not sighted and target is Enemy and (target as Enemy).dormant:
			continue
		if item.orb and not _airborne(target):
			continue
		var offset := center(target) - item.position
		var angle := heading.angle_to(offset)
		if angle > (FLAK_CONE if item.orb else SEEK_CONE) or offset.length() > SEEK_RANGE:
			continue
		var count: int = _chasing.get(target, 0)
		var rank := (0.0 if sighted else angle) + CROWDING * mini(count, 6)
		if rank < score and Kit.ray(space, item.position, center(target), Weapon.COVER).is_empty():
			score = rank
			best = target
	return best

func _steer(item: Round, dt: float) -> void:
	var heading := item.velocity.normalized()
	var wanted := item.position.direction_to(center(item.aim))
	var angle := heading.angle_to(wanted)
	# Let go of anything it has already flown past.
	if angle > PI * .5:
		item.aim = null
		return
	if angle > .0005:
		var axis := heading.cross(wanted).normalized()
		item.velocity = heading.rotated(axis, minf(angle, (FLAK_TURN if item.orb else DART_TURN * (3.0 if item.shot.source == Source.Kind.SMART else 1.0)) * dt)) * item.velocity.length()

# --- Fixed step ----------------------------------------------------------

var _ray_query := PhysicsRayQueryParameters3D.new()

func tick(dt: float, targets: Array[Target], camera_position: Vector3) -> void:
	_camera_position = camera_position
	bullets.tick(dt, targets)
	var space := get_world_3d().direct_space_state
	var finished: Array[Round] = []
	var hits: Array[Dictionary] = []
	_chasing.clear()
	for item in rounds:
		if item.aim and _alive(item.aim):
			_chasing[item.aim] = _chasing.get(item.aim, 0) + 1
	for item in rounds:
		if item.well >= 0.0:
			item.well -= dt
			item.age += 1
			if item.trail.size() > 1:
				item.trail.pop_back()
			if item.host and _alive(item.host):
				item.position = center(item.host) + item.grip
			else:
				item.host = null
			_pull(item, targets)
			if item.well < 0.0:
				finished.append(item)
				var burst_hit := item.hit
				if not burst_hit.is_empty() and not is_instance_valid(burst_hit.get("collider")):
					burst_hit = {"position": burst_hit.get("position", item.position), "normal": burst_hit.get("normal", Vector3.UP)}
				if burst_hit.is_empty() and item.host and _alive(item.host):
					burst_hit = {"collider": item.host, "position": item.position, "normal": Vector3.UP}
				hits.append(burst_hit)
			continue
		if item.aim and not _alive(item.aim):
			item.aim = null
		var motion := item.velocity
		if not item.orb or item.flak:
			if not item.aim and item.age % SEEK_EVERY == 0:
				item.aim = seek(item, targets, space)
				if item.aim:
					_chasing[item.aim] = _chasing.get(item.aim, 0) + 1
			if item.aim:
				_steer(item, dt)
			motion = item.velocity
		item.age += 1
		item.ttl -= dt
		var from := item.position
		var to := from + motion * dt
		var hit := Kit.ray(space, from, to, Weapon.MASK) if item.passed.is_empty() else _ray_past(item, from, to, space)
		var fused := Vector3.INF
		if item.orb and Weapon.target_of(hit) == null:
			fused = _fuse(item, from, hit.get("position", to), targets, space)
		if fused != Vector3.INF:
			to = fused
			hit = {}
		elif not hit.is_empty():
			to = hit.position
		item.travelled += from.distance_to(to)
		item.position = to
		_place(item)
		item.trail.push_front(to)
		if item.trail.size() > TRAIL:
			item.trail.pop_back()
		if not hit.is_empty() or item.ttl <= 0.0 or fused != Vector3.INF:
			if item.shot.form == Weapon.Form.SINKHOLE:
				item.hit = hit
				item.position += hit.get("normal", Vector3.ZERO) * .4
				item.well = WELL_TIME
				_cling(item, Weapon.target_of(hit), targets)
				continue
			finished.append(item)
			hits.append(hit)
	# Settle damage after the loop. A kill can clear or replace targets.
	for item in finished:
		rounds.erase(item)
		_retire(item)
	for i in finished.size():
		if finished[i].orb:
			_burst(finished[i], hits[i], targets, space)
		elif not hits[i].is_empty():
			_strike(finished[i], hits[i])
		elif finished[i].shot.payload != Vector2.ZERO:
			landed.emit(_settled(finished[i], _impact(finished[i], {})), finished[i].position)
	_advance_blasts(dt)

func _ray_past(item: Round, from: Vector3, to: Vector3, space: PhysicsDirectSpaceState3D) -> Dictionary:
	_ray_query.from = from
	_ray_query.to = to
	_ray_query.collision_mask = Weapon.MASK
	_ray_query.collide_with_areas = true
	_ray_query.exclude = item.passed
	return space.intersect_ray(_ray_query)

# A dart that pierces flies on from what it hit, and looks for the next one.
func _carry_on(item: Round, victim: Target) -> void:
	var next := launch(item.shot, item.velocity.normalized())
	next.position = item.position
	next.velocity = item.velocity
	next.travelled = item.travelled
	next.ttl = item.ttl
	next.pierced = item.pierced + 1
	next.passed = item.passed.duplicate()
	next.passed.append(victim.get_rid())
	if victim.core:
		next.passed.append(victim.core.get_rid())
	next.trail.assign([item.position])
	_place(next)
	next.part.reset_physics_interpolation()

# An orb that reaches an enemy hangs on to it, so walking away does not help.
func _cling(item: Round, struck: Target, targets: Array[Target]) -> void:
	if not struck is Enemy:
		struck = null
		var nearest := FLAK_FUSE if item.flak else ORB_FUSE
		for target in targets:
			if not _alive(target) or not target is Enemy:
				continue
			var gap := center(target).distance_to(item.position) - (target as Enemy).marker_height * .3
			if gap <= nearest:
				nearest = gap
				struck = target
	if struck:
		item.host = struck
		item.grip = item.position - center(struck)

func _pull(item: Round, targets: Array[Target]) -> void:
	if item.age % 2 == 0:
		var reach_sq := WELL_REACH * WELL_REACH
		for target in targets:
			if not _alive(target) or not target is Enemy or (target as Enemy).dormant:
				continue
			var offset := item.position - center(target)
			var dist_sq := offset.length_squared()
			if dist_sq < reach_sq and dist_sq > 1.44:
				(target as Enemy).drag(offset, WELL_PULL)
	_place(item)
	# Swell and shiver, so the burst does not come out of nowhere.
	var t := 1.0 - maxf(0.0, item.well) / WELL_TIME
	item.part.scale = Vector3.ONE * (1.0 + 2.2 * t + .18 * sin(item.age + t * 60.0))

# The point on this step's path where an orb passes close enough to go off.
func _fuse(item: Round, from: Vector3, to: Vector3, targets: Array[Target], space: PhysicsDirectSpaceState3D) -> Vector3:
	var muzzle := item.shot.impacts[0].origin
	for target in targets:
		if not _alive(target) or not target is Enemy:
			continue
		var middle := center(target)
		# Never go off on something that was already behind the barrel.
		if (middle - muzzle).dot(to - from) <= 0.0:
			continue
		var near := Geometry3D.get_closest_point_to_segment(middle, from, to)
		# A sleeping Agent gets only the short fuse, so a wide shot does not wake it.
		var flak := item.flak and _airborne(target) and not (target as Enemy).dormant
		var reach := (FLAK_FUSE if flak else ORB_FUSE) + (target as Enemy).marker_height * .3
		# Wait for the closest point unless the orb is about to leave.
		if near.distance_squared_to(middle) <= reach * reach and near.distance_squared_to(to) > .0001 \
				and Kit.ray(space, near, middle, Weapon.COVER).is_empty():
			return near
	return Vector3.INF

func _strike(item: Round, hit: Dictionary) -> void:
	var impact := _impact(item, hit)
	impact.victim = _struck(hit)
	var shot := _settled(item, impact)
	if impact.victim:
		impact.zone = impact.victim.hit_zone(hit, item.position - item.velocity) as Weapon.Zone
		var amount := item.shot.base * item.shot.scale * (1.0 + item.shot.pierce_bonus * item.pierced)
		impact.passed = item.pierced
		amount *= lerpf(1.0, DART_FAR_SCALE, smoothstep(DART_FULL_RANGE, DART_FAR_RANGE, item.travelled))
		if impact.zone == Weapon.Zone.CORE:
			amount *= item.shot.weak_multiplier
		elif impact.zone == Weapon.Zone.ARMOR:
			amount *= item.shot.front_multiplier
		shot.add(impact, amount)
		if item.pierced < item.shot.pierce and not impact.victim.collision_layer & Weapon.COVER:
			_carry_on(item, impact.victim)
			shot.follow_up = item.pierced > 0
		elif item.shot.draw > 0.0:
			bullets.stuck.stick(item.position, item.velocity.normalized(), impact.victim)
	elif item.shot.draw > 0.0:
		bullets.stuck.stick(item.position, item.velocity.normalized(), null)
	landed.emit(shot, impact.point)

# A blast reaches around armor. Only a direct hit can use a core.
func _burst(item: Round, hit: Dictionary, targets: Array[Target], space: PhysicsDirectSpaceState3D) -> void:
	var impact := _impact(item, hit)
	impact.victim = _struck(hit)
	var shot := _settled(item, impact)
	var at := impact.point + impact.normal * .12
	var strength := item.shot.base * item.shot.scale
	var radius := Weapon.BLAST_RADIUS
	if impact.victim:
		var amount := strength
		if impact.victim.hit_zone(hit, item.position - item.velocity) == Weapon.Zone.CORE:
			impact.zone = Weapon.Zone.CORE
			amount *= item.shot.weak_multiplier
		shot.add(impact, amount)
	for target in targets:
		if not _alive(target) or shot.hits.has(target):
			continue
		var middle := center(target)
		var enemy := target as Enemy
		var edge := radius + (enemy.marker_height * .3 if enemy else .4)
		var distance := middle.distance_to(at)
		if distance > edge:
			continue
		var cover := Kit.ray(space, at, middle, Weapon.COVER)
		if not cover.is_empty() and Weapon.target_of(cover) != target:
			continue
		var splash := Weapon.Impact.new()
		splash.origin = at
		splash.point = middle
		splash.normal = middle.direction_to(at)
		splash.hit = true
		splash.victim = target
		shot.add(splash, strength * lerpf(1.0, Weapon.BLAST_EDGE, distance / edge))
		shot.impacts.append(splash)
	show_blast(at, radius)
	landed.emit(shot, at)

# Another round in the same step may have finished it already.
func _struck(hit: Dictionary) -> Target:
	var victim := Weapon.target_of(hit)
	return victim if victim and _alive(victim) else null

func _impact(item: Round, hit: Dictionary) -> Weapon.Impact:
	var impact := Weapon.Impact.new()
	impact.origin = item.position - item.velocity.normalized()
	impact.point = item.position
	impact.normal = hit.get("normal", Vector3.ZERO)
	impact.hit = not hit.is_empty()
	return impact

func _settled(item: Round, impact: Weapon.Impact) -> Weapon.Shot:
	var shot := item.shot.landing()
	shot.heading = item.velocity.normalized()
	shot.impacts.append(impact)
	return shot

# --- Display -------------------------------------------------------------

func _retire(item: Round) -> void:
	item.part.hide()
	_pool(item).append(item.part)

func show_blast(at: Vector3, radius := Weapon.BLAST_RADIUS) -> void:
	var blast := _blasts[0]
	for candidate in _blasts:
		if candidate.life < blast.life:
			blast = candidate
	blast.life = BLAST_LIFE
	blast.radius = radius
	for part: Node3D in [blast.part, blast.core, blast.ring, blast.light]:
		part.position = at
		part.scale = Vector3.ONE * .1
		part.reset_physics_interpolation()
		part.show()
	blast.part.set_instance_shader_parameter("seed", fposmod(at.x * 3.7 + at.z, 40.0))
	blast.core.set_instance_shader_parameter("seed", fposmod(at.z * 5.1 + at.y, 40.0))
	# The first frame already shows a flash.
	_pose_blast(blast)

func _pose_blast(blast: Blast) -> void:
	var t := 1.0 - blast.life / BLAST_LIFE
	var size := blast.radius * (.22 + .78 * (1.0 - pow(1.0 - t, 3.0)))
	blast.part.scale = Vector3.ONE * size
	blast.part.set_instance_shader_parameter("fade", smoothstep(.12, 1.0, t))
	blast.core.scale = Vector3.ONE * size * lerpf(.62, .34, t)
	blast.core.set_instance_shader_parameter("fade", smoothstep(0.0, .55, t))
	blast.ring.scale = Vector3(size, 1.0, size) * 1.04
	blast.paint.albedo_color.a = 1.0 - smoothstep(.2, .9, t)
	blast.light.light_energy = 9.0 * (1.0 - t) * (1.0 - t)

func _advance_blasts(dt: float) -> void:
	for blast in _blasts:
		if blast.life <= 0.0:
			continue
		blast.life -= dt
		if blast.life > 0.0:
			_pose_blast(blast)
			continue
		for part: Node3D in [blast.part, blast.core, blast.ring, blast.light]:
			part.hide()

# One ribbon per round, turned to face the camera and joined into one mesh.
func _draw_trails(camera_position: Vector3) -> void:
	if rounds.is_empty() and not _drawn:
		return
	_ribbon.clear_surfaces()
	_drawn = false
	for item in rounds:
		if item.trail.size() > (1 if item.orb or item.shot.missile else 2):
			_drawn = true
			break
	if not _drawn:
		return
	_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for item in rounds:
		var last := item.trail.size() - 1
		var tint := ORB_TINT if item.orb else (MISSILE_TINT if item.shot.missile or item.shot.payload != Vector2.ZERO else DART_TINT)
		var width := .20 if item.orb else (.16 if item.shot.missile else .045)
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var before_tint := tint
		# A dart is thin and nearly straight, so half the points look the same.
		var gap := 1 if item.orb or item.shot.missile else 2
		for i in range(0, last + 1, gap):
			var point := item.trail[i]
			var along := item.trail[maxi(0, i - 1)] - item.trail[mini(last, i + 1)]
			var side := along.cross(camera_position - point).normalized()
			var age := float(i) / TRAIL
			side *= width * (1.0 - age)
			var shade := Color(tint, .8 * (1.0 - age) * (1.0 - age))
			var cur_l := point - side
			var cur_r := point + side
			if i > 0:
				_quad(prev_l, prev_r, cur_l, cur_r, before_tint, shade)
			prev_l = cur_l
			prev_r = cur_r
			before_tint = shade
	_ribbon.surface_end()

func _quad(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, near: Color, far: Color) -> void:
	_ribbon.surface_set_color(near)
	_ribbon.surface_add_vertex(a0)
	_ribbon.surface_set_color(near)
	_ribbon.surface_add_vertex(a1)
	_ribbon.surface_set_color(far)
	_ribbon.surface_add_vertex(b0)
	_ribbon.surface_set_color(near)
	_ribbon.surface_add_vertex(a1)
	_ribbon.surface_set_color(far)
	_ribbon.surface_add_vertex(b1)
	_ribbon.surface_set_color(far)
	_ribbon.surface_add_vertex(b0)

func forget(target: Target) -> void:
	bullets.forget(target)
	for item in rounds:
		if item.aim == target:
			item.aim = null
		if item.host == target:
			item.host = null
		if not item.hit.is_empty():
			var hit_col = item.hit.get("collider")
			if hit_col == target or (target.core != null and hit_col == target.core):
				item.hit = {"position": item.hit.get("position", item.position), "normal": item.hit.get("normal", Vector3.UP)}

func clear() -> void:
	bullets.clear()
	for item in rounds:
		_retire(item)
	rounds.clear()
	_ribbon.clear_surfaces()
	_drawn = false
	for blast in _blasts:
		blast.life = 0.0
		for part: Node3D in [blast.part, blast.core, blast.ring, blast.light]:
			part.hide()
