extends Node3D

# Carbine rounds and Shotgun pellets. They are fast, but they do travel. Each one
# flies along the line of sight it was fired down, and only looks as if it left
# the barrel, so whatever the crosshair covers is what gets hit.
const Kit = preload("res://art/kit.gd")
const Weapon = preload("res://combat/weapon.gd")
const Target = preload("res://combat/target.gd")
const Enemy = preload("res://combat/enemy.gd")

# By Weapon.Kind. The last two only draw a friend's darts and orbs in co-op.
const SPEED: Array[float] = [360.0, 280.0, Weapon.LOCATOR_SPEED, Weapon.BLASTER_SPEED]
const WIDTH: Array[float] = [.11, .14, .09, .30]
const LENGTH: Array[float] = [2.75, 2.8, .8, .8]
# A round this close to the edge of a machine still hits its body, never its core.
const CATCH: Array[float] = [.16, .09]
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
var _streak := ImmediateMesh.new()
var _ball := SphereShape3D.new()

func _ready() -> void:
	# A narrow dark edge separates the bright streak from sunlit walls.
	# Both surfaces share one mesh across all the rounds in flight.
	_streak_layer(.64, Color(Kit.INK, .28), Color(Kit.INK, .25), Color(Kit.INK, .03), true)
	_streak_layer(.50, Color("fff8d0"), Color("ffb84f"), Color(1, .29, .04, .24), false)

func _streak_layer(radius: float, tip: Color, middle: Color, tail: Color, backing: bool) -> void:
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	if backing:
		paint.render_priority = -1
	else:
		paint.emission_enabled = true
		paint.emission = Color(1.0, .44, .09)
		paint.emission_energy_multiplier = 1.6
	# Kit.span maps the nose to local -Z.
	_streak.surface_begin(Mesh.PRIMITIVE_TRIANGLES, paint)
	for i in 6:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, i * TAU / 6) * radius
		var b := a.rotated(Vector3.BACK, TAU / 6)
		for nose: bool in [true, false]:
			_streak.surface_set_color(tip if nose else tail)
			_streak.surface_add_vertex(Vector3.FORWARD * (.5 if nose else -.5))
			_streak.surface_set_color(middle)
			_streak.surface_add_vertex(a + Vector3.FORWARD * .25)
			_streak.surface_add_vertex(b + Vector3.FORWARD * .25)
	_streak.surface_end()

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
		bullet.offset = impact.origin - shot.sight
		bullet.width = HEAVY_WIDTH if _heavy(shot) else 1.0
		bullet.aim = shot.impacts[0].aimed_at
		if bullet.aim:
			bullet.aim_at = bullet.aim.global_position
		bullet.part = _take()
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
	bullet.part = _take()
	bullets.append(bullet)

static func _heavy(shot: Weapon.Shot) -> bool:
	return shot.form == Weapon.Form.RAIL or shot.form == Weapon.Form.SLUG

func _take() -> MeshInstance3D:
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

# --- Fixed step ----------------------------------------------------------

func tick(dt: float) -> void:
	_advance(bullets.duplicate(), dt)
	# A hit can clear everything, so check that each volley is still wanted.
	for volley: Volley in _volleys.duplicate():
		if not _volleys.has(volley):
			continue
		if not volley.found.is_empty():
			volley.gather -= 1
		if volley.flying == 0 or volley.gather <= 0:
			_settle(volley)

func _advance(moving: Array[Bullet], dt: float) -> void:
	var space := get_world_3d().direct_space_state
	for bullet in moving:
		var going := true
		var left := minf(SPEED[bullet.kind] * dt, bullet.limit - bullet.travelled)
		if bullet.volley:
			_follow(bullet, space)
			going = _fly(bullet, left, space)
		else:
			bullet.position += bullet.heading * left
			bullet.travelled += left
		if going and bullet.travelled < bullet.limit - .001:
			_draw_streak(bullet)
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

# Returns whether the round is still going. A rail round carries on through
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
		bullet.volley.found.append(impact)
		bullet.pierced += 1
		if shot.form != Weapon.Form.RAIL or not impact.victim or impact.victim.collision_layer & Weapon.COVER \
				or bullet.pierced >= Weapon.MAX_PIERCED:
			return false
		bullet.passed.append(impact.victim.get_rid())
		for part: CollisionObject3D in impact.victim.find_children("*", "CollisionObject3D", true, false):
			bullet.passed.append(part.get_rid())
		bullet.aim = null
	return true

func _ray(bullet: Bullet, to: Vector3, space: PhysicsDirectSpaceState3D) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(bullet.position, to, Weapon.MASK, bullet.passed)
	query.collide_with_areas = true
	query.hit_from_inside = true
	return space.intersect_ray(query)

func _contact(bullet: Bullet, to: Vector3, space: PhysicsDirectSpaceState3D) -> Dictionary:
	var hit := _ray(bullet, to, space)
	if Weapon.target_of(hit):
		return hit
	_ball.radius = HEAVY_CATCH if _heavy(bullet.volley.shot) else CATCH[bullet.kind]
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _ball
	query.collision_mask = Weapon.MASK & ~(Weapon.COVER | 4)
	query.exclude = bullet.passed
	query.transform.origin = bullet.position
	query.motion = hit.get("position", to) - bullet.position
	var reached := space.cast_motion(query)[1]
	if reached >= 1.0:
		return hit
	var at := bullet.position + query.motion * reached
	query.transform.origin = at
	query.motion = Vector3.ZERO
	query.margin = .03
	var touch := space.get_rest_info(query)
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
	Kit.span(bullet.part, tail, head, WIDTH[bullet.kind] * bullet.width)

func _retire(bullet: Bullet) -> void:
	bullet.part.hide()
	_spare.append(bullet.part)

func forget(target: Target) -> void:
	for bullet in bullets:
		if bullet.aim == target:
			bullet.aim = null
	for volley in _volleys:
		for impact in volley.found:
			if impact.victim == target:
				impact.victim = null

func clear() -> void:
	for bullet in bullets:
		_retire(bullet)
	bullets.clear()
	_volleys.clear()
