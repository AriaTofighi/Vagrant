extends Node3D

# Carbine rounds, Shotgun pellets and arrows. They are fast, but they do travel. Each one
# flies along the line of sight it was fired down, and only looks as if it left
# the barrel, so whatever the crosshair covers is what gets hit.
const Kit = preload("res://art/kit.gd")
const Weapon = preload("res://combat/weapon.gd")
const Target = preload("res://combat/target.gd")
const Enemy = preload("res://combat/enemy.gd")
const Bow = preload("res://art/bow.gd")
const StuckArrows = preload("res://combat/stuck_arrows.gd")

# By Weapon.Kind. An arrow from the player's own bow flies as fast as it was drawn.
# The last one only draws a friend's orbs in co-op.
const SPEED: Array[float] = [360.0, 280.0, Weapon.BOW_SPEED, Weapon.BLASTER_SPEED]
const WIDTH: Array[float] = [.11, .14, .09, .30]
const LENGTH: Array[float] = [2.75, 2.8, .8, .8]
# A round this close to the edge of a machine still hits its body, never its core.
const CATCH: Array[float] = [.16, .09, .22]
const HEAVY_CATCH := .16
const HEAVY_WIDTH := 1.8
# The round has moved from the barrel onto the sight line by this distance.
const MERGE := 14.0
# A follow step longer than this is a jump, not movement.
const FOLLOW_STEP := 1.0
# Look this far past a grazing touch for a true hit on the same machine.
const LOOK_AHEAD := 2.5
# Pellets reach a machine a tick or two apart. Wait, then settle them as one hit.
const GATHER := 2
const COPY_LIFE := 1.0
# An arrow is drawn larger than life in the air, with a wake behind it.
const ARROW_SIZE := 1.5
const WAKE := 7.5
const WAKE_WIDTH := .085

# One settled hit, or a miss that reached a surface.
signal landed(shot: Weapon.Shot, at: Vector3)

# Everything one pull of the trigger sent out.
class Volley:
	var shot: Weapon.Shot
	var flying := 0
	var found: Array[Weapon.Impact] = []
	var gather := GATHER
	var scored := false

class Bullet:
	var volley: Volley # Null for a friend's round, which is only for show.
	var kind := Weapon.Kind.CARBINE
	var position := Vector3.ZERO
	var heading := Vector3.FORWARD
	var offset := Vector3.ZERO # From the sight line to the barrel.
	var travelled := 0.0
	var limit := Weapon.SHOT_RANGE
	var width := 1.0
	var speed := 0.0
	var drop := 0.0
	var draw := 0.0
	# The machine under the crosshair. The round keeps pace with it, so nobody
	# has to lead a target to make up for the flight time.
	var aim: Target
	var aim_at := Vector3.ZERO
	var passed: Array[RID] = []
	var pierced := 0
	var part: MeshInstance3D

var bullets: Array[Bullet] = []
var _volleys: Array[Volley] = []
var _spare: Array[MeshInstance3D] = []
var _spare_arrows: Array[MeshInstance3D] = []
var stuck := StuckArrows.new()
var _streak := ImmediateMesh.new()
var _wake := ImmediateMesh.new()
var _ball := SphereShape3D.new()
var _ray_query := PhysicsRayQueryParameters3D.new()
var _shape_query := PhysicsShapeQueryParameters3D.new()

func _ready() -> void:
	_ray_query.collision_mask = Weapon.MASK
	_ray_query.collide_with_areas = true
	_ray_query.hit_from_inside = true
	_shape_query.shape = _ball
	_shape_query.collision_mask = Weapon.MASK & ~(Weapon.COVER | 4)
	# A narrow dark edge separates the bright streak from sunlit walls.
	# Both surfaces share one mesh across all the rounds in flight.
	_streak_layer(.64, Color(Kit.INK, .28), Color(Kit.INK, .25), Color(Kit.INK, .03), true)
	_streak_layer(.50, Color("fff8d0"), Color("ffb84f"), Color(1, .29, .04, .24), false)
	_streak_layer(.5, Color(.9, 1, 1, .85), Color(.21, .92, 1, .55), Color(.1, .7, 1, 0), false, _wake)
	add_child(stuck)

func _streak_layer(radius: float, tip: Color, middle: Color, tail: Color, backing: bool, onto := _streak) -> void:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	if backing:
		paint.render_priority = -1
	else:
		paint.emission_enabled = true
		paint.emission = Color(.1, .75, 1.0) if onto == _wake else Color(1.0, .44, .09)
		paint.emission_energy_multiplier = 1.6
	# Kit.span maps the nose to local -Z.
	onto.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	for i in 6:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, i * TAU / 6) * radius
		var b := a.rotated(Vector3.BACK, TAU / 6)
		for nose: bool in [true, false]:
			onto.surface_set_color(tip if nose else tail)
			onto.surface_add_vertex(Vector3.FORWARD * (.5 if nose else -.5))
			onto.surface_set_color(middle)
			onto.surface_add_vertex(a + Vector3.FORWARD * .25)
			onto.surface_add_vertex(b + Vector3.FORWARD * .25)
	onto.surface_end()

# --- Firing --------------------------------------------------------------

func launch(shot: Weapon.Shot, dt: float) -> void:
	var volley := Volley.new()
	volley.shot = shot
	var fresh: Array[Bullet] = []
	for impact in shot.impacts:
		var bullet := Bullet.new()
		bullet.volley = volley
		bullet.kind = shot.kind
		bullet.position = shot.sight
		bullet.heading = shot.sight.direction_to(impact.point)
		# The sight can start inside a machine, right on the point it hits.
		if bullet.heading == Vector3.ZERO:
			bullet.heading = shot.heading
		bullet.offset = impact.origin - shot.sight
		bullet.width = HEAVY_WIDTH if _heavy(shot) else 1.0
		bullet.aim = shot.impacts[0].aimed_at
		if bullet.aim:
			bullet.aim_at = bullet.aim.global_position
		_ready_flight(bullet, shot.draw)
		bullet.part = _take(bullet.kind)
		fresh.append(bullet)
	volley.flying = fresh.size()
	_volleys.append(volley)
	bullets.append_array(fresh)
	# Move at once, so a point-blank shot lands on the tick it was fired.
	_advance(fresh, dt)
	if volley.flying == 0:
		_settle(volley)

# Draw a friend's shot. Their game decides what it hits.
func copy(from: Vector3, to: Vector3, kind: Weapon.Kind) -> void:
	if from.is_equal_approx(to):
		return
	var bullet := Bullet.new()
	bullet.kind = kind
	bullet.position = from
	bullet.heading = from.direction_to(to)
	bullet.limit = minf(from.distance_to(to), SPEED[kind] * COPY_LIFE)
	_ready_flight(bullet, 1.0)
	bullet.part = _take(kind)
	bullets.append(bullet)

func _ready_flight(bullet: Bullet, draw: float) -> void:
	bullet.speed = SPEED[bullet.kind]
	if bullet.kind == Weapon.Kind.BOW:
		bullet.draw = draw
		bullet.speed = lerpf(Weapon.BOW_SLOW, Weapon.BOW_SPEED, draw)
		bullet.drop = Weapon.BOW_DROP * (1.0 - draw)

static func _heavy(shot: Weapon.Shot) -> bool:
	return shot.form == Weapon.Form.SLUG

var _orb_mesh: SphereMesh
var _orb_paint: StandardMaterial3D
var _spare_orbs: Array[MeshInstance3D] = []

func _take(kind: Weapon.Kind) -> MeshInstance3D:
	if kind == Weapon.Kind.BOW:
		return _take_arrow()
	if kind == Weapon.Kind.BLASTER:
		return _take_orb()
	if not _spare.is_empty():
		return _spare.pop_back()
	var part := MeshInstance3D.new()
	part.mesh = _streak
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Streaks are posed in world space every step.
	part.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	part.hide()
	add_child(part)
	return part

func _take_orb() -> MeshInstance3D:
	if not _spare_orbs.is_empty():
		return _spare_orbs.pop_back()
	if not _orb_mesh:
		_orb_mesh = SphereMesh.new()
		_orb_mesh.radius = 0.28
		_orb_mesh.height = 0.56
		_orb_mesh.radial_segments = 8
		_orb_mesh.rings = 4
		_orb_paint = Kit.material(Color("9465ff"), 3.2)
	var part := MeshInstance3D.new()
	part.mesh = _orb_mesh
	part.material_override = _orb_paint
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	part.hide()
	add_child(part)
	return part

func _take_arrow() -> MeshInstance3D:
	if not _spare_arrows.is_empty():
		return _spare_arrows.pop_back()
	var part := MeshInstance3D.new()
	part.mesh = Bow.arrow_mesh()
	var wake := MeshInstance3D.new()
	wake.mesh = _wake
	part.add_child(wake)
	for piece: MeshInstance3D in [part, wake]:
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	part.hide()
	add_child(part)
	return part

# --- Fixed step ----------------------------------------------------------

var _targets_aabb := AABB()
var _has_targets := false

func tick(dt: float, targets: Array[Target] = []) -> void:
	stuck.tick(dt)
	_build_targets_aabb(targets)
	var space := get_world_3d().direct_space_state
	var write := 0
	var count := bullets.size()
	for i in count:
		var bullet := bullets[i]
		if _step_bullet(bullet, dt, space):
			if write != i:
				bullets[write] = bullet
			write += 1
		else:
			_retire(bullet)
			if bullet.volley:
				bullet.volley.flying -= 1
	if write < count:
		bullets.resize(write)
	# A hit can clear everything, so check that each volley is still wanted.
	for j in range(_volleys.size() - 1, -1, -1):
		if j >= _volleys.size():
			continue
		var volley := _volleys[j]
		if not volley.found.is_empty():
			volley.gather -= 1
		if volley.flying == 0 or volley.gather <= 0:
			_settle(volley)
	_has_targets = false

func _build_targets_aabb(targets: Array[Target]) -> void:
	_has_targets = false
	if targets.is_empty():
		return
	var first := true
	var pad := maxf(HEAVY_CATCH, CATCH[2]) + 6.0
	for target in targets:
		if not is_instance_valid(target) or not target.is_inside_tree() or target.hp <= 0:
			continue
		var p := target.global_position
		var h := (target as Enemy).marker_height if target is Enemy else 2.5
		var box := AABB(p - Vector3(pad, pad, pad), Vector3(pad * 2.0, h + pad * 2.0, pad * 2.0))
		if first:
			_targets_aabb = box
			first = false
		else:
			_targets_aabb = _targets_aabb.merge(box)
	_has_targets = not first

func _step_bullet(bullet: Bullet, dt: float, space: PhysicsDirectSpaceState3D) -> bool:
	var going := true
	var left := minf(bullet.speed * dt, bullet.limit - bullet.travelled)
	if bullet.drop > 0.0:
		bullet.heading = (bullet.heading * bullet.speed + Vector3.DOWN * bullet.drop * dt).normalized()
	if bullet.volley:
		_follow(bullet, space)
		going = _fly(bullet, left, space)
	else:
		bullet.position += bullet.heading * left
		bullet.travelled += left
	if going and bullet.travelled < bullet.limit - .001:
		_draw_streak(bullet)
		return true
	return false

func _advance(moving: Array[Bullet], dt: float) -> void:
	var space := get_world_3d().direct_space_state
	for bullet in moving:
		if _step_bullet(bullet, dt, space):
			continue
		bullets.erase(bullet)
		_retire(bullet)
		if bullet.volley:
			bullet.volley.flying -= 1

func _follow(bullet: Bullet, space: PhysicsDirectSpaceState3D) -> void:
	if not is_instance_valid(bullet.aim) or not bullet.aim.is_inside_tree() or bullet.aim.hp <= 0:
		bullet.aim = null
		return
	var now := bullet.aim.global_position
	var shift := now - bullet.aim_at
	bullet.aim_at = now
	if shift.is_zero_approx():
		return
	if shift.length() > FOLLOW_STEP or not Kit.ray(space, bullet.position, bullet.position + shift, Weapon.COVER).is_empty():
		bullet.aim = null
		return
	bullet.position += shift

# Returns whether the round is still going. One that pierces carries on through
# machines, but not through walls or anything that breaks like one.
func _fly(bullet: Bullet, distance: float, space: PhysicsDirectSpaceState3D) -> bool:
	while distance > 0.0:
		var hit := _contact(bullet, bullet.position + bullet.heading * distance, space)
		if hit.is_empty():
			bullet.position += bullet.heading * distance
			bullet.travelled += distance
			return true
		# A look ahead can land a little past this step.
		var covered := bullet.position.distance_to(hit.position)
		bullet.position = hit.position
		bullet.travelled += covered
		distance -= covered
		var shot := bullet.volley.shot
		var impact := Weapon.Impact.new()
		impact.hit = true
		impact.point = hit.position
		impact.normal = hit.normal
		impact.origin = bullet.position - bullet.heading
		impact.victim = Weapon.target_of(hit)
		if impact.victim:
			impact.zone = impact.victim.hit_zone(hit, shot.eye) as Weapon.Zone
		impact.passed = bullet.pierced
		bullet.volley.found.append(impact)
		bullet.pierced += 1
		if not impact.victim or impact.victim.collision_layer & Weapon.COVER or bullet.pierced > shot.pierces():
			if bullet.kind == Weapon.Kind.BOW:
				stuck.stick(bullet.position, bullet.heading, impact.victim)
			return false
		bullet.passed.append(impact.victim.get_rid())
		if impact.victim.core:
			bullet.passed.append(impact.victim.core.get_rid())
		bullet.aim = null
	return true

func _ray(bullet: Bullet, to: Vector3, space: PhysicsDirectSpaceState3D) -> Dictionary:
	_ray_query.from = bullet.position
	_ray_query.to = to
	_ray_query.exclude = bullet.passed
	return space.intersect_ray(_ray_query)

func _contact(bullet: Bullet, to: Vector3, space: PhysicsDirectSpaceState3D) -> Dictionary:
	var hit := _ray(bullet, to, space)
	if Weapon.target_of(hit):
		return hit
	var end_pt: Vector3 = hit.get("position", to)
	if _has_targets:
		var seg_min := bullet.position.min(end_pt)
		var seg_max := bullet.position.max(end_pt)
		var r := HEAVY_CATCH if _heavy(bullet.volley.shot) else CATCH[bullet.kind]
		var seg_box := AABB(seg_min - Vector3(r, r, r), (seg_max - seg_min) + Vector3(r * 2.0, r * 2.0, r * 2.0))
		if not _targets_aabb.intersects(seg_box):
			return hit
	_ball.radius = HEAVY_CATCH if _heavy(bullet.volley.shot) else CATCH[bullet.kind]
	_shape_query.exclude = bullet.passed
	_shape_query.transform.origin = bullet.position
	_shape_query.motion = end_pt - bullet.position
	_shape_query.margin = 0.0
	var reached := space.cast_motion(_shape_query)[1]
	if reached >= 1.0:
		return hit
	var at := bullet.position + _shape_query.motion * reached
	_shape_query.transform.origin = at
	_shape_query.motion = Vector3.ZERO
	_shape_query.margin = .03
	var touch := space.get_rest_info(_shape_query)
	if touch.is_empty():
		return hit
	var grazed := {"collider": instance_from_id(touch.collider_id), "position": touch.point, "normal": touch.normal}
	# The front of the round arrives first. Its center may be about to hit the
	# same machine properly, perhaps on a core.
	var ahead := _ray(bullet, to + bullet.heading * LOOK_AHEAD, space)
	if Weapon.target_of(ahead) and Weapon.target_of(ahead) == Weapon.target_of(grazed):
		return ahead
	return grazed if Kit.ray(space, at, touch.point, Weapon.COVER).is_empty() else hit

func _settle(volley: Volley) -> void:
	var found := volley.found
	volley.found = []
	volley.gather = GATHER
	if volley.flying == 0:
		_volleys.erase(volley)
	if found.is_empty():
		return
	var shot := volley.shot.landing()
	shot.follow_up = volley.scored
	for impact in found:
		# Something else may have finished it while this was on the way.
		if not is_instance_valid(impact.victim) or impact.victim.hp <= 0:
			impact.victim = null
		shot.strike(impact)
	for victim: Target in shot.hits:
		volley.scored = volley.scored or victim is Enemy
	landed.emit(shot, found[0].point)

# --- Display -------------------------------------------------------------

func _draw_streak(bullet: Bullet) -> void:
	var length := minf(LENGTH[bullet.kind], bullet.travelled)
	var head := bullet.position + bullet.offset * (1.0 - smoothstep(0.0, MERGE, bullet.travelled))
	var tail := bullet.position - bullet.heading * length \
		+ bullet.offset * (1.0 - smoothstep(0.0, MERGE, bullet.travelled - length))
	if bullet.kind == Weapon.Kind.BOW:
		_draw_arrow(bullet, head)
		return
	if bullet.kind == Weapon.Kind.BLASTER:
		bullet.part.global_transform = Transform3D(Basis.IDENTITY, bullet.position)
		bullet.part.show()
		return
	Kit.span(bullet.part, tail, head, WIDTH[bullet.kind] * bullet.width)

func _draw_arrow(bullet: Bullet, head: Vector3) -> void:
	var up := Vector3.RIGHT if absf(bullet.heading.y) > .99 else Vector3.UP
	bullet.part.global_transform = Transform3D(Basis.looking_at(bullet.heading, up).scaled(Vector3.ONE * ARROW_SIZE), head)
	bullet.part.show()
	# The child inherits the arrow's size.
	var wake := bullet.part.get_child(0) as MeshInstance3D
	var length := maxf(.01, minf(WAKE * (.25 + .75 * bullet.draw), bullet.travelled)) / ARROW_SIZE
	var width := WAKE_WIDTH * (.35 + .65 * bullet.draw) / ARROW_SIZE
	wake.transform = Transform3D(Basis.from_scale(Vector3(width, width, length)), Vector3(0, 0, length * .5))

func _retire(bullet: Bullet) -> void:
	bullet.part.hide()
	if bullet.kind == Weapon.Kind.BOW:
		_spare_arrows.append(bullet.part)
	elif bullet.kind == Weapon.Kind.BLASTER:
		_spare_orbs.append(bullet.part)
	else:
		_spare.append(bullet.part)

func forget(target: Target) -> void:
	stuck.forget(target)
	for bullet in bullets:
		if bullet.aim == target:
			bullet.aim = null
	for volley in _volleys:
		for impact in volley.found:
			if impact.victim == target:
				impact.victim = null

func clear() -> void:
	stuck.clear()
	for bullet in bullets:
		_retire(bullet)
	bullets.clear()
	_volleys.clear()
