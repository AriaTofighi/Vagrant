extends RefCounted

# Offline player. All writes go to a fresh input sample and mouse motion.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Warden = preload("res://combat/enemies/warden.gd")
const UP := Vector3.UP
const HZ := 120.0
var game: Practice
var p: Walker
var rng := RandomNumberGenerator.new()
var focus: Enemy
var seen := {} # Enemy ID to first tick we can react, dropped on loss of contact.
var tick := 0
var mouse := Vector2.ZERO
var turn := Vector2.ZERO
var heading := Vector3.FORWARD
var orbit := 1.0
var next_hook := 300
var anchor := Vector3.ZERO
var hook_start := 0
var launch := 0
var last_jump := -100
var last_swap := -100
var last_slide := -400
var grounded := 0
var dodge := false
var danger := false
var wide := false
var last_seen := 0
var last_contact := Vector3.ZERO
var glide := false
var trigger := false
var held_slide := false
var pressure := 0.0
var visible := 0
var look_until := 0
var lock_until := 0
var aim_bias := Vector2.ZERO
var blocked := false
var reading := 0

func _init(world: Practice, variation: int) -> void:
	game = world
	p = game.player
	rng.seed = variation
	orbit = 1.0 if variation % 2 else -1.0

func spot(e: Enemy) -> Vector3:
	match e.archetype:
		"SKITTERER": return e.position + UP * 0.94
		"STRIDER", "CONSTABLE": return e.position + UP * e.core.position.y
		"WARDEN": return e.position + UP * (e as Warden).crown_height
	return e.position

func clear(a: Vector3, b: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(a, b, 1)
	return game.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

# Arrows give us a bearing to look towards, never permission to shoot.
func scan() -> void:
	var best: Enemy
	var high := -INF
	var cam := game.cam
	var forward := -cam.aim.z
	var crowd := 0.0
	visible = 0
	var active := {}
	for e in game.enemies:
		if e.hp <= 0:
			continue
		var at := spot(e)
		var d := p.position.distance_to(at)
		var alignment := forward.dot(cam.global_position.direction_to(at))
		var marked := not e.is_fodder or e.threat_urgent
		var in_view := alignment > 0.0 and cam.is_position_in_frustum(at) and clear(cam.global_position, at)
		if in_view:
			visible += 1
		elif not marked:
			continue
		active[e.entity_id] = seen.get(e.entity_id, tick + rng.randi_range(19, 29))
		if tick < active[e.entity_id]:
			continue
		if d < 14 or e.threat_urgent:
			crowd += 1.0
		var line := in_view and clear(cam.eye, at)
		var score := alignment * 12 - d * 0.24 + (14.0 if line else 0.0)
		score += 4.0 if e.threat_urgent else 0.0
		match e.archetype:
			"WEAVER": score += 13
			"KESTREL": score += 14
			"SKITTERER": score += 6 if d < 13 else 2
			"WARDEN": score -= 2
		if e == focus:
			score += (32.0 if tick < lock_until else 11.0) if line else 2.0
		if score > high:
			high = score
			best = e
			blocked = not line
	seen = active
	pressure = crowd
	if best:
		last_seen = tick
		last_contact = best.position
	if focus != best:
		look_until = tick + rng.randi_range(9, 17)
		lock_until = tick + 100
	focus = best

# Compare paths, including where we will be after clearing an obstacle.
func steer() -> void:
	var pos := p.position
	var v := p.velocity.slide(UP)
	var radial := pos.slide(UP).normalized()
	var radius := pos.slide(UP).length()
	# Preserve the central cover for close fights. During a pincer, take
	# the faster line between the lip and the windbreaks on the terraces.
	wide = (pressure >= 3 or p.health < 60
			or game.wave_spawner.remaining_in_wave >= 28 or game.enemies.size() >= 8)
	var ideal := 50.0 if wide else 38.0 + sin(tick * 0.003) * 9.0
	var tangent := radial.cross(UP) * orbit
	var wanted := (tangent + radial * clampf((ideal - radius) * 0.14, -2.5, 1.0)).normalized()
	danger = false
	if focus and not wide:
		var to := (focus.position - pos).slide(UP)
		if to.length() > 34 or blocked:
			wanted = (wanted * 0.55 + to.normalized()).normalized()
	if not focus and tick - last_seen > 144 and game.wave_spawner.remaining_in_wave > 0:
		wanted = (tangent * 0.45 - radial).normalized() if radius > 22 else tangent
	var bolts: Array = []
	for bolt in game.projectiles.bolts:
		if bolt.ttl > 0 and pos.distance_squared_to(bolt.position) < 1156:
			bolts.append(bolt)
	var evasive := false
	for shell in game.hazards.mortars:
		if not shell.active:
			continue
		var remaining: float = shell.flight_time - shell.time
		var to: Vector3 = shell.target - pos - v * remaining
		if remaining < 0.83 and to.length() < 9:
			evasive = true
			wanted = (wanted - radial * 1.6 * signf(to.dot(radial))).normalized()
	heading = choose_route(pos, v, wanted, bolts)
	check_danger(pos, v, radius, radial, evasive)

# Score 12 directions at our current speed. Evaluate projectile clearance
# at closest approach, including shots which cross before the endpoint.
func choose_route(pos: Vector3, v: Vector3, wanted: Vector3, bolts: Array) -> Vector3:
	var best := -INF
	var choice := wanted
	dodge = false
	var head := p.chest()
	var speed := clampf(v.length(), 18, 37)
	for i in 12:
		var direction := wanted.rotated(UP, i * TAU / 12)
		var step := direction * speed
		var future := pos + step * 1.1
		var value := 5 * direction.dot(wanted) + 2 * direction.dot(heading) + 2 * direction.dot(v.normalized())
		value -= maxf(0, maxf(absf(future.x), absf(future.z)) - 64) * 2
		value -= maxf(0, absf(future.x) + absf(future.z) - 112)
		if wide:
			value -= maxf(0, 42 - future.slide(UP).length()) * 0.7
		if not clear(head, head + step * 0.55):
			value -= 14
		for bolt in bolts:
			var rel: Vector3 = bolt.position - head
			var drift: Vector3 = bolt.velocity - step
			var t := clampf(-rel.dot(drift) / maxf(0.01, drift.length_squared()), 0, 0.85)
			value -= maxf(0, 2.7 - (rel + drift * t).length()) * 6
		for shell in game.hazards.mortars:
			if shell.active and (pos + step * (shell.flight_time - shell.time)).distance_to(shell.target) < 7:
				value -= 20
		if focus:
			var offset := (focus.position - pos).slide(UP)
			var closest := Geometry3D.get_closest_point_to_segment(offset, Vector3.ZERO, step * 0.8)
			value -= maxf(0, 10 - closest.distance_to(offset))
		if value > best:
			choice = direction
			best = value
	return choice

func check_danger(pos: Vector3, v: Vector3, radius: float, radial: Vector3, evasive: bool) -> void:
	var head := p.chest()
	for wave in game.hazards.shockwaves:
		if wave.active and absf((pos + v * 0.28 - wave.origin).slide(UP).length() - wave.radius - wave.speed * 0.28) < 8:
			danger = true
	var wall := not clear(head, head + v * 0.22)
	dodge = wall or evasive or (radius > 59 and v.dot(radial) > 7)
	for e in game.enemies:
		if not e.threat_urgent:
			continue
		var gap := e.position - pos
		if e.archetype == "KESTREL" and e.lock_left < 0.26 and v.cross(gap.normalized()).length() < 13:
			danger = true
			heading = gap.cross(UP).normalized() * orbit
			dodge = true
		if gap.length() < 11 and gap.y > -3.0 and e.archetype in ["STRIDER", "SKITTERER", "CONSTABLE"]:
			dodge = true

func pick_anchor() -> void:
	var best := 0.1
	for at: Vector3 in game.arena.swing_points:
		var delta := at - p.position
		var dist := delta.length()
		if dist < 15 or dist > 46 or delta.y < 5:
			continue
		var score := delta.normalized().dot(heading) + delta.y * 0.015 - absf(dist - 26) * 0.016
		if score > best and clear(game.cam.eye, at):
			best = score
			anchor = at
	if anchor != Vector3.ZERO:
		hook_start = tick
	next_hook = tick + rng.randi_range(510, 870)

func keys(direction: Vector3) -> Vector2:
	var local := direction.rotated(UP, -game.cam.yaw)
	return Vector2(local.x, local.z).snappedf(0.001).normalized().round().limit_length()

func traverse(cmd: Command) -> void:
	var floor_now := p.is_on_floor()
	grounded = grounded + 1 if floor_now else 0
	var v := p.velocity.slide(UP)
	var above := p.position.y - game.arena.ground_y_at(p.position)
	var hook := p.hook
	var want_hook := (not wide or p.position.slide(UP).length() < 40
			or v.length() < 14 or p.hover_charge < 0.32)
	if want_hook and tick >= next_hook and not hook.deployed and not p.mantling and not p.low and above < 10:
		pick_anchor()
	var swing := hook.deployed
	if swing:
		anchor = Vector3.ZERO
		var quality := hook.release_quality if hook.taut else 0.0
		cmd.hook = tick - launch < 173 and (quality < 0.92 or p.velocity.y < 4) and not (dodge and hook.taut)
		cmd.slide_held = hook.taut and p.velocity.y < -3
	elif anchor != Vector3.ZERO:
		if tick - hook_start > 62:
			anchor = Vector3.ZERO
		elif hook.has_candidate and hook.candidate.distance_to(anchor) < 6 and not floor_now:
			cmd.hook = true
			cmd.hook_pressed = true
			launch = tick
	var jump := floor_now and (grounded >= 11 or danger or dodge or anchor != Vector3.ZERO)
	if floor_now and grounded <= 4 and p.ground_dash_cooldown <= 0 and not p.low:
		cmd.dash_pressed = true
		jump = false
	if not wide and floor_now and tick - last_slide > 370 and not danger and not dodge and anchor == Vector3.ZERO:
		if p.dash_grounded and p.dash_time > 0 and grounded >= 5:
			last_slide = tick
	if floor_now and tick - last_slide < 24 and not danger and not dodge:
		cmd.slide_held = true
		jump = false
	if not floor_now and not swing and not p.mantling:
		if (p.wall_distance > 0 or p.is_on_wall()) and tick - last_jump > 20:
			jump = true
		elif p.dash_ready and not cmd.hook and (dodge or (v.length() < 18 and tick - last_jump > 20)):
			cmd.dash_pressed = true
		elif not cmd.hook and anchor == Vector3.ZERO:
			var dive := (not wide and tick - last_slide > 580 and above > 4
					and p.velocity.y < -1 and pressure <= 2 and p.health > 50)
			if (dive and not danger) or p.diving:
				cmd.slide_held = true
				last_slide = tick
			else:
				if p.position.y > (22 if wide else 17) and p.velocity.y > 0:
					glide = true
				if p.position.y < 14:
					glide = false
				var lift := 14.9 if wide or pressure >= 2 or danger else 11.5
				cmd.hover = not glide and (p.hovering or p.velocity.y < lift)
				cmd.hover_pressed = cmd.hover and not p.hovering
	cmd.slide_pressed = cmd.slide_held and not held_slide
	held_slide = cmd.slide_held
	cmd.jump = jump and not cmd.hook and not cmd.dash_pressed and not p.low
	if cmd.jump:
		last_jump = tick
	cmd.jump_held = tick - last_jump < 22
	# The aim controller can turn back toward the fight while the movement
	# keys preserve the intended world-space heading.
	var steer_dir := heading
	if not floor_now and not cmd.dash_pressed and not swing and v.length() > 12:
		steer_dir = (heading * (28 if wide else 25) - v).normalized()
	cmd.move = keys(steer_dir)
	cmd.sprint = cmd.move.y < 0.0

# A velocity-limited mouse sweep with a slower correction phase. Follow
# apparent angular velocity, including the player's motion under the camera.
func look(at: Vector3, relative: Vector3, tracking: bool) -> float:
	var cam := game.cam
	var delta := at - cam.global_position
	var flat := maxf(0.01, delta.slide(UP).length())
	var error := Vector2(wrapf(atan2(-delta.x, -delta.z) - cam.yaw, -PI, PI),
			atan2(delta.y, flat) - cam.pitch - cam.recoil)
	if tick % 17 == 0:
		aim_bias = Vector2(rng.randfn(), rng.randfn()) * 0.0078
	var lead := Vector2(-relative.dot(cam.aim.x) / flat, relative.dot(cam.aim.y) / maxf(delta.length(), 1))
	var distance := error.length()
	var desired := (error + aim_bias) * 25.0
	if tracking:
		desired += lead * (1.0 - smoothstep(0.02, 0.32, distance)) * 0.92
	desired = desired.limit_length(6.0)
	turn = turn.move_toward(desired, 0.48).lerp(desired, 0.045)
	mouse = -turn / (HZ * deg_to_rad(game.tune.sensitivity))
	cam.look(mouse, game.tune)
	return distance * delta.length()

# Plan at 12 Hz, reacquire at ~17 Hz, steer the camera and time input
# edges at physics frequency. A confirmed kill frees attention immediately.
func act() -> Command:
	if game.run.halted():
		return choose()
	tick += 1
	if tick % 7 == 1 or (focus and focus.hp <= 0):
		scan()
	if tick % 10 == 1:
		steer()
	var cmd := Command.new()
	traverse(cmd)
	var w := game.weapon
	var shotgun := w.kind == Weapon.Kind.SHOTGUN
	if anchor != Vector3.ZERO:
		look(anchor, -p.velocity, true)
	elif focus:
		var at := spot(focus)
		var d := p.position.distance_to(at)
		var miss := look(at, focus.velocity - p.velocity, not blocked)
		if tick - last_swap > 96 and not w.switching:
			if not shotgun and d < 13 and not w.reloading and w.shells > 0:
				cmd.weapon_slot = 2
			elif shotgun and d > 18 and not w.reloading:
				cmd.weapon_slot = 1
			if cmd.weapon_slot:
				last_swap = tick
		cmd.fire = not blocked and tick >= look_until and miss < (1.15 if shotgun else 0.88) and not w.switching
		if not cmd.fire and not w.reloading and w.ammo < w.capacity / 3.0 and blocked:
			cmd.reload_pressed = true
	else:
		var search := game.cam.eye + heading * 40
		if game.wave_spawner.remaining_in_wave > 0 and last_seen > 0:
			var age := tick - last_seen
			search = Vector3(0, 1, 0) if age > 63 else last_contact
			if age > 260:
				search = p.position + Vector3(26, 1.0 - p.position.y, 0).rotated(UP, age * 0.014 * orbit)
		look(search, Vector3.ZERO, false)
		cmd.reload_pressed = w.ammo < w.capacity
	if shotgun and w.ammo == 0 and pressure >= 3 and not w.switching:
		cmd.weapon_slot = 1
		last_swap = tick
	if not focus and not shotgun and w.shells <= 2 and w.ammo >= 12 and not w.switching:
		cmd.weapon_slot = 2
	if shotgun and w.ammo == 0:
		cmd.fire = false
	cmd.fire_pressed = cmd.fire and not trigger
	trigger = cmd.fire
	return cmd

# Read the cards for a moment, then take one at random.
func choose() -> Command:
	var cmd := Command.new()
	mouse = Vector2.ZERO
	reading += 1
	if reading > 150 and not game.run.offer.is_empty():
		cmd.choice = rng.randi_range(1, game.run.offer.size())
		reading = 0
	return cmd
