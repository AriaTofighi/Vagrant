extends Node3D

# Pooled enemy hazards: expanding shockwave rings, lingering floor burns,
# rail beam flashes and mortar shells. Everything advances in tick() at the
# fixed 120 Hz step so hits stay deterministic.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Effects = preload("res://combat/effects.gd")
signal incoming(victim: Walker, amount: int)
# One of KINDS, with everything its spawn function was given.
signal spawned(kind: String, values: Array)
# A strike has just gone off. Whoever set it can hurt machines with it too.
signal struck(at: Vector3, radius: float, height: float, tag: int)

const KINDS: Array[String] = ["shockwave", "burn", "beam", "mortar", "fence", "strike", "sweep"]

const SEGMENTS := 24
const PLAYER_RADIUS := 0.4
const PLAYER_HEIGHT := 1.85
const MORTAR_GRAVITY := 24.0
const RING_LOW := 0.08
const RING_HIGH := 0.45
const BURN_FADE := 0.5

class Shockwave:
	var origin: Vector3
	var radius := 0.0
	var max_radius := 0.0
	var speed := 0.0
	var thickness := 0.0
	var height := 1.15
	var damage := 0
	var active := false
	var hit_ids: Dictionary[int, bool] = {}
	var serial := 0
	var part: MeshInstance3D
	var paint: StandardMaterial3D

class FloorBurn:
	var origin: Vector3
	var inner_radius := 0.0
	var outer_radius := 0.0
	var height := 0.65
	var ttl := 0.0
	var damage := 0
	var active := false
	var age := 0.0
	var serial := 0
	var part: MeshInstance3D
	var paint: StandardMaterial3D

class Beam:
	var from: Vector3
	var to: Vector3
	var duration := 0.22
	var width := 0.32
	var time := 0.0
	var active := false
	var serial := 0
	var outer: MeshInstance3D
	var inner: MeshInstance3D

class Mortar:
	var origin: Vector3
	var position: Vector3
	var velocity: Vector3
	var target: Vector3
	var target_y := 0.0
	var flight_time := 0.0
	var time := 0.0
	var radius := 4.2
	var damage := 18
	var active := false
	var serial := 0
	var shell: MeshInstance3D
	var marker: MeshInstance3D
	var paint: StandardMaterial3D

# A line between two posts. It shows where it will be, then switches on.
class Fence:
	var from: Vector3
	var to: Vector3
	var warning := 1.0
	var ttl := 0.0
	var age := 0.0
	var damage := 0
	var active := false
	var serial := 0
	var rails: Array[MeshInstance3D] = []
	var posts: Array[MeshInstance3D] = []

# A marked spot that fills up, then goes off as a column of light.
class Strike:
	var at: Vector3
	var radius := 4.0
	var warning := 1.0
	var height := 6.0
	var damage := 0
	var tag := 0
	var age := 0.0
	var active := false
	var serial := 0
	var edge: MeshInstance3D
	var fill: MeshInstance3D
	var column: MeshInstance3D

# A bar of light that crosses the floor. Its low edge and thickness say whether to
# jump it or go under.
class Sweep:
	var from: Vector3
	var to: Vector3
	var travel: Vector3
	var warning := 1.0
	var ttl := 1.0
	var age := 0.0
	var damage := 0
	var active := false
	var serial := 0
	var bar: MeshInstance3D
	var hit_ids: Dictionary[int, bool] = {}

const STRIKE_FLASH := 0.22
const SWEEP_THICK := 0.5
const FENCE_HEIGHT := 3.2
const FENCE_WIDTH := 0.35

var fx: Effects
var shockwaves: Array[Shockwave] = []
var burns: Array[FloorBurn] = []
var beams: Array[Beam] = []
var mortars: Array[Mortar] = []
var fences: Array[Fence] = []
var strikes: Array[Strike] = []
var sweeps: Array[Sweep] = []
var _serial := 0
var _wall_mesh: ArrayMesh
var _marker_mesh: ArrayMesh
var _burn_meshes: Dictionary[Vector2i, ArrayMesh] = {}

func _ready() -> void:
	_wall_mesh = _ring_wall(1.0, RING_LOW, RING_HIGH)
	_marker_mesh = _annulus(0.9, 1.0, 0.0, false)
	for i in range(6):
		var wave := Shockwave.new()
		wave.paint = _glow()
		wave.part = _instance(_wall_mesh, wave.paint)
		shockwaves.append(wave)
	for i in range(12):
		var burn := FloorBurn.new()
		burn.paint = _glow()
		burn.part = _instance(null, burn.paint)
		burns.append(burn)
	for i in range(8):
		var beam := Beam.new()
		beam.outer = Kit.rod(self, Kit.CORAL, 3.0)
		beam.inner = Kit.rod(self, Kit.WHITE, 4.0)
		beams.append(beam)
	for i in range(20):
		var fence := Fence.new()
		for rail in 3:
			fence.rails.append(Kit.rod(self, Kit.CORAL, 3.0))
		for post in 2:
			fence.posts.append(Kit.rod(self, Kit.GOLD, 1.4))
		fences.append(fence)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.04
	disc.radial_segments = SEGMENTS
	disc.rings = 0
	var tube := CylinderMesh.new()
	tube.top_radius = 1.0
	tube.bottom_radius = 1.0
	tube.height = 1.0
	tube.radial_segments = 12
	tube.rings = 0
	var faint := _glow()
	faint.albedo_color.a = 0.32
	for i in range(48):
		var strike := Strike.new()
		strike.edge = _instance(_marker_mesh, Kit.material(Kit.CORAL, 2.6))
		strike.fill = _instance(disc, faint)
		strike.column = _instance(tube, Kit.material(Kit.CORAL, 3.0))
		strikes.append(strike)
	for i in range(12):
		var sweep := Sweep.new()
		sweep.bar = Kit.rod(self, Kit.CORAL, 3.0)
		sweeps.append(sweep)
	for i in range(24):
		var shell := Mortar.new()
		shell.shell = Kit.box(self, Vector3.ZERO, Vector3(0.42, 0.42, 0.42), Kit.CORAL, 2.5)
		shell.shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.shell.hide()
		shell.paint = _glow()
		shell.marker = _instance(_marker_mesh, shell.paint)
		mortars.append(shell)

func spawn_shockwave(origin: Vector3, max_radius: float, speed: float, thickness: float, height: float, damage: int) -> void:
	var wave: Shockwave = _claim(shockwaves)
	wave.origin = origin
	wave.radius = 0.0
	wave.max_radius = max_radius
	wave.speed = speed
	wave.thickness = thickness
	wave.height = height
	wave.damage = damage
	wave.hit_ids.clear()
	wave.active = true
	wave.part.position = origin
	wave.part.scale = Vector3(0.01, 1.0, 0.01)
	wave.paint.albedo_color.a = 1.0
	wave.part.show()
	spawned.emit("shockwave", [origin, max_radius, speed, thickness, height, damage])

func spawn_burn(origin: Vector3, inner_radius: float, outer_radius: float, ttl: float, damage: int, height := 0.65) -> void:
	var burn: FloorBurn = _claim(burns)
	burn.origin = origin
	burn.inner_radius = inner_radius
	burn.outer_radius = outer_radius
	burn.ttl = ttl
	burn.age = 0.0
	burn.damage = damage
	burn.height = height
	burn.active = true
	var key := Vector2i(roundi(inner_radius * 100.0), roundi(outer_radius * 100.0))
	if not _burn_meshes.has(key):
		_burn_meshes[key] = _annulus(inner_radius, outer_radius, 0.06, true)
	burn.part.mesh = _burn_meshes[key]
	burn.part.position = origin
	burn.paint.albedo_color.a = 1.0
	burn.part.show()
	spawned.emit("burn", [origin, inner_radius, outer_radius, ttl, damage, height])

func spawn_beam(from: Vector3, to: Vector3, duration := 0.22, width := 0.32) -> void:
	var beam: Beam = _claim(beams)
	beam.from = from
	beam.to = to
	beam.duration = maxf(duration, 0.001)
	beam.width = width
	beam.time = 0.0
	beam.active = true
	_draw_beam(beam)
	spawned.emit("beam", [from, to, duration, width])

func spawn_mortar(origin: Vector3, target: Vector3, flight_time: float, radius: float, damage: int) -> void:
	var shell: Mortar = _claim(mortars)
	var t := maxf(flight_time, 1.0 / 120.0)
	shell.origin = origin
	shell.position = origin
	shell.target = target
	shell.target_y = target.y
	shell.flight_time = t
	shell.time = 0.0
	shell.radius = radius
	shell.damage = damage
	# Solve origin + v t - g t^2 / 2 = target at t = flight_time.
	shell.velocity = (target - origin) / t + Vector3.UP * (0.5 * MORTAR_GRAVITY * t)
	shell.active = true
	shell.shell.position = origin
	shell.shell.show()
	shell.marker.position = target + Vector3.UP * 0.05
	shell.marker.scale = Vector3(radius, 1.0, radius)
	shell.paint.albedo_color.a = 0.55
	shell.marker.show()
	spawned.emit("mortar", [origin, target, flight_time, radius, damage])

func spawn_fence(from: Vector3, to: Vector3, warning: float, ttl: float, damage: int) -> void:
	var fence: Fence = _claim(fences)
	fence.from = from
	fence.to = to
	fence.warning = warning
	fence.ttl = ttl
	fence.age = 0.0
	fence.damage = damage
	fence.active = true
	_draw_fence(fence)
	spawned.emit("fence", [from, to, warning, ttl, damage])

# tag comes back with struck, to tell one owner's strikes from another's.
func spawn_strike(at: Vector3, radius: float, warning: float, height: float, damage: int, tag := 0) -> void:
	var strike: Strike = _claim(strikes)
	strike.at = at
	strike.radius = radius
	strike.warning = maxf(warning, 1.0 / 120.0)
	strike.height = height
	strike.damage = damage
	strike.tag = tag
	strike.age = 0.0
	strike.active = true
	strike.column.hide()
	_draw_strike(strike)
	spawned.emit("strike", [at, radius, warning, height, damage, tag])

# from and to are the ends of the bar at its middle height. It waits out its
# warning in place, then moves at travel for ttl seconds.
func spawn_sweep(from: Vector3, to: Vector3, travel: Vector3, warning: float, ttl: float, damage: int) -> void:
	var sweep: Sweep = _claim(sweeps)
	sweep.from = from
	sweep.to = to
	sweep.travel = travel
	sweep.warning = warning
	sweep.ttl = ttl
	sweep.age = 0.0
	sweep.damage = damage
	sweep.hit_ids.clear()
	sweep.active = true
	_draw_sweep(sweep)
	spawned.emit("sweep", [from, to, travel, warning, ttl, damage])

func tick(dt: float, players: Array[Walker]) -> void:
	for strike in strikes:
		if strike.active:
			_tick_strike(strike, dt, players)
	for sweep in sweeps:
		if sweep.active:
			_tick_sweep(sweep, dt, players)
	for fence in fences:
		if fence.active:
			_tick_fence(fence, dt, players)
	for wave in shockwaves:
		if wave.active:
			_tick_shockwave(wave, dt, players)
	for burn in burns:
		if burn.active:
			_tick_burn(burn, dt, players)
	for beam in beams:
		if beam.active:
			beam.time += dt
			if beam.time >= beam.duration:
				_end_beam(beam)
			else:
				_draw_beam(beam)
	for shell in mortars:
		if shell.active:
			_tick_mortar(shell, dt, players)

func clear() -> void:
	for wave in shockwaves:
		wave.active = false
		wave.hit_ids.clear()
		wave.part.hide()
	for burn in burns:
		burn.active = false
		burn.part.hide()
	for beam in beams:
		_end_beam(beam)
	for fence in fences:
		_end_fence(fence)
	for strike in strikes:
		_end_strike(strike)
	for sweep in sweeps:
		sweep.active = false
		sweep.bar.hide()
	for shell in mortars:
		shell.active = false
		shell.shell.hide()
		shell.marker.hide()

func active_count() -> int:
	var count := 0
	for wave in shockwaves:
		count += int(wave.active)
	for burn in burns:
		count += int(burn.active)
	for beam in beams:
		count += int(beam.active)
	for fence in fences:
		count += int(fence.active)
	for shell in mortars:
		count += int(shell.active)
	for strike in strikes:
		count += int(strike.active)
	for sweep in sweeps:
		count += int(sweep.active)
	return count

func _tick_strike(strike: Strike, dt: float, players: Array[Walker]) -> void:
	var before := strike.age
	strike.age += dt
	if strike.age >= strike.warning + STRIKE_FLASH:
		_end_strike(strike)
		return
	_draw_strike(strike)
	if before >= strike.warning or strike.age < strike.warning:
		return
	for player in players:
		if player == null or player.health <= 0:
			continue
		var off := player.position - strike.at
		if off.slide(Vector3.UP).length() <= strike.radius + PLAYER_RADIUS * 0.5 and off.y > -PLAYER_HEIGHT and off.y < strike.height:
			incoming.emit(player, strike.damage)
	if fx:
		fx.audio.spatial("blast", strike.at, -9.0, &"Enemies", 1.25)
		fx.burst(strike.at + Vector3.UP * 0.2, Vector3.UP, Kit.CORAL, 12)
	struck.emit(strike.at, strike.radius, strike.height, strike.tag)

func _draw_strike(strike: Strike) -> void:
	var t := clampf(strike.age / strike.warning, 0.0, 1.0)
	var live := strike.age >= strike.warning
	var wide := Vector3(strike.radius, 1.0, strike.radius)
	strike.edge.transform = Transform3D(Basis.from_scale(wide), strike.at + Vector3.UP * 0.08)
	strike.edge.show()
	strike.fill.transform = Transform3D(Basis.from_scale(Vector3(wide.x * maxf(t, 0.02), 1.0, wide.z * maxf(t, 0.02))), strike.at + Vector3.UP * 0.06)
	strike.fill.visible = not live
	strike.column.visible = live
	if live:
		var left := 1.0 - (strike.age - strike.warning) / STRIKE_FLASH
		var slim := strike.radius * maxf(left, 0.02)
		strike.column.transform = Transform3D(Basis.from_scale(Vector3(slim, strike.height, slim)), strike.at + Vector3.UP * strike.height * 0.5)

func _end_strike(strike: Strike) -> void:
	strike.active = false
	strike.edge.hide()
	strike.fill.hide()
	strike.column.hide()

func _tick_sweep(sweep: Sweep, dt: float, players: Array[Walker]) -> void:
	sweep.age += dt
	if sweep.age >= sweep.warning + sweep.ttl:
		sweep.active = false
		sweep.bar.hide()
		return
	_draw_sweep(sweep)
	if sweep.age < sweep.warning:
		return
	var moved := sweep.travel * (sweep.age - sweep.warning)
	# Allow for a full step of travel, so a fast bar cannot skip anyone.
	var reach := SWEEP_THICK * 0.5 + PLAYER_RADIUS + sweep.travel.length() * dt * 0.5
	for player in players:
		if player == null or player.health <= 0 or sweep.hit_ids.has(player.get_instance_id()):
			continue
		var from := sweep.from + moved
		var to := sweep.to + moved
		var at := player.position
		var near := Geometry2D.get_closest_point_to_segment(Vector2(at.x, at.z), Vector2(from.x, from.z), Vector2(to.x, to.z))
		var low := from.y - SWEEP_THICK * 0.5
		var tall := 1.10 if player.low else PLAYER_HEIGHT
		if near.distance_to(Vector2(at.x, at.z)) <= reach and at.y < low + SWEEP_THICK and at.y + tall > low:
			sweep.hit_ids[player.get_instance_id()] = true
			incoming.emit(player, sweep.damage)

func _draw_sweep(sweep: Sweep) -> void:
	var live := sweep.age >= sweep.warning
	var moved := sweep.travel * maxf(0.0, sweep.age - sweep.warning)
	Kit.span(sweep.bar, sweep.from + moved, sweep.to + moved, SWEEP_THICK if live else 0.08)
	sweep.bar.visible = live or fmod(sweep.age, 0.2) < 0.13

func _tick_shockwave(wave: Shockwave, dt: float, players: Array[Walker]) -> void:
	wave.radius += wave.speed * dt
	if wave.radius > wave.max_radius:
		wave.active = false
		wave.part.hide()
		return
	for player in players:
		if player == null or player.health <= 0:
			continue
		var id := player.get_instance_id()
		if wave.hit_ids.has(id):
			continue
		var horiz := Vector2(player.position.x - wave.origin.x, player.position.z - wave.origin.z).length()
		var dy := player.position.y - wave.origin.y
		if absf(horiz - wave.radius) <= wave.thickness * 0.5 + PLAYER_RADIUS and dy >= -0.5 and dy <= wave.height:
			wave.hit_ids[id] = true
			incoming.emit(player, wave.damage)
	var r := maxf(wave.radius, 0.01)
	wave.part.scale = Vector3(r, 1.0, r)
	wave.paint.albedo_color.a = clampf((wave.max_radius - wave.radius) / maxf(wave.max_radius * 0.15, 0.01), 0.0, 1.0)

func _tick_fence(fence: Fence, dt: float, players: Array[Walker]) -> void:
	fence.age += dt
	if fence.age >= fence.warning + fence.ttl:
		_end_fence(fence)
		return
	_draw_fence(fence)
	if fence.age < fence.warning:
		return
	for player in players:
		if player == null or player.health <= 0:
			continue
		var at := player.position
		var near := Geometry3D.get_closest_point_to_segment(Vector3(at.x, fence.from.y, at.z), fence.from, fence.to)
		var dy := at.y - near.y
		if Vector2(at.x - near.x, at.z - near.z).length() <= FENCE_WIDTH + PLAYER_RADIUS and dy > -PLAYER_HEIGHT and dy < FENCE_HEIGHT:
			incoming.emit(player, fence.damage)

func _draw_fence(fence: Fence) -> void:
	var live := fence.age >= fence.warning
	for i in 2:
		var foot := fence.from if i == 0 else fence.to
		Kit.span(fence.posts[i], foot, foot + Vector3.UP * FENCE_HEIGHT * minf(1.0, fence.age / fence.warning + 0.05), 0.24)
	for i in 3:
		var lift := Vector3.UP * (0.1 if not live else FENCE_HEIGHT * (0.16 + 0.36 * i))
		Kit.span(fence.rails[i], fence.from + lift, fence.to + lift, 0.16 if live else 0.07)
		fence.rails[i].visible = live or (i == 0 and fmod(fence.age, 0.2) < 0.13)

func _end_fence(fence: Fence) -> void:
	fence.active = false
	for part in fence.rails + fence.posts:
		part.hide()

func _tick_burn(burn: FloorBurn, dt: float, players: Array[Walker]) -> void:
	burn.age += dt
	if burn.age >= burn.ttl:
		burn.active = false
		burn.part.hide()
		return
	for player in players:
		if player == null or player.health <= 0:
			continue
		var horiz := Vector2(player.position.x - burn.origin.x, player.position.z - burn.origin.z).length()
		var dy := player.position.y - burn.origin.y
		if horiz >= burn.inner_radius - 0.35 and horiz <= burn.outer_radius + 0.35 and dy >= -0.4 and dy <= burn.height:
			incoming.emit(player, burn.damage)
	var left := burn.ttl - burn.age
	var pulse := 0.78 + 0.22 * sin(burn.age * TAU * 2.5)
	burn.paint.albedo_color.a = pulse * clampf(left / BURN_FADE, 0.0, 1.0)

func _tick_mortar(shell: Mortar, dt: float, players: Array[Walker]) -> void:
	var from := shell.position
	shell.time = minf(shell.time + dt, shell.flight_time)
	var t := shell.time
	var to := shell.origin + (shell.velocity - Vector3.UP * (0.5 * MORTAR_GRAVITY * t)) * t
	var falling := shell.velocity.y - MORTAR_GRAVITY * t < 0.0
	var blast := to
	var landed := t >= shell.flight_time or (falling and to.y <= shell.target_y)
	if is_inside_tree() and from != to:
		var hit := Kit.ray(get_world_3d().direct_space_state, from, to, 1)
		if not hit.is_empty():
			blast = hit.position
			landed = true
	shell.position = to
	shell.shell.position = to
	if to != from and shell.shell.is_inside_tree():
		shell.shell.look_at(to + (to - from), Vector3.RIGHT if absf((to - from).normalized().y) > 0.99 else Vector3.UP)
	shell.paint.albedo_color.a = 0.35 + 0.45 * (t / shell.flight_time)
	if landed:
		_explode(shell, blast, players)

func _explode(shell: Mortar, blast: Vector3, players: Array[Walker]) -> void:
	shell.active = false
	shell.shell.hide()
	shell.marker.hide()
	for player in players:
		if player == null or player.health <= 0:
			continue
		# Distance from the blast to the nearest point on the player's capsule axis.
		var feet := player.position
		var axis := Vector3(feet.x, clampf(blast.y, feet.y, feet.y + PLAYER_HEIGHT), feet.z)
		if blast.distance_to(axis) <= shell.radius + PLAYER_RADIUS:
			incoming.emit(player, shell.damage)
	if fx:
		fx.audio.spatial("blast", blast, -6.0)
		fx.burst(blast + Vector3.UP * 0.2, Vector3.UP, Kit.CORAL, 24)

func _draw_beam(beam: Beam) -> void:
	var fade := 1.0 - clampf(beam.time / beam.duration, 0.0, 1.0)
	Kit.span(beam.outer, beam.from, beam.to, maxf(beam.width * fade, 0.001))
	Kit.span(beam.inner, beam.from, beam.to, maxf(beam.width * 0.38 * fade, 0.001))

func _end_beam(beam: Beam) -> void:
	beam.active = false
	beam.outer.hide()
	beam.inner.hide()

# Reuse the first idle slot, or the oldest live one when the pool is full.
func _claim(pool: Array) -> Variant:
	var pick: Variant = null
	for item in pool:
		if not item.active:
			pick = item
			break
		if pick == null or item.serial < pick.serial:
			pick = item
	_serial += 1
	pick.serial = _serial
	return pick

func _glow() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Kit.CORAL
	mat.emission_enabled = true
	mat.emission = Kit.CORAL
	mat.emission_energy_multiplier = 2.5
	return mat

func _instance(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = paint
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	part.hide()
	return part

# A vertical ribbon around a unit circle; scaled in x/z by the live radius.
func _ring_wall(radius: float, low: float, high: float) -> ArrayMesh:
	var points := PackedVector3Array()
	for i in range(SEGMENTS):
		var a := TAU * i / SEGMENTS
		var b := TAU * (i + 1) / SEGMENTS
		var pa := Vector3(cos(a), 0.0, sin(a)) * radius
		var pb := Vector3(cos(b), 0.0, sin(b)) * radius
		points.append_array([pa + Vector3.UP * low, pb + Vector3.UP * low, pb + Vector3.UP * high,
			pa + Vector3.UP * low, pb + Vector3.UP * high, pa + Vector3.UP * high])
	return _surface(points)

# A flat band on the deck, optionally split into separated segments.
func _annulus(inner: float, outer: float, lift: float, gaps: bool) -> ArrayMesh:
	var points := PackedVector3Array()
	var inset := 0.12 if gaps else 0.0
	for i in range(SEGMENTS):
		var a := TAU * (i + inset * 0.5) / SEGMENTS
		var b := TAU * (i + 1 - inset * 0.5) / SEGMENTS
		var da := Vector3(cos(a), 0.0, sin(a))
		var db := Vector3(cos(b), 0.0, sin(b))
		var up := Vector3.UP * lift
		points.append_array([da * inner + up, db * inner + up, db * outer + up,
			da * inner + up, db * outer + up, da * outer + up])
	return _surface(points)

func _surface(points: PackedVector3Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
