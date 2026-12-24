extends RefCounted

# Offline player. All writes go to a fresh input sample and mouse motion.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Warden = preload("res://combat/enemies/warden.gd")
const Aim = preload("res://tools/pilot_aim.gd")
const Skill = preload("res://tools/pilot_skill.gd")
const Style = preload("res://tools/pilot_style.gd")
const Imitation = preload("res://tools/imitation.gd")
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
var _swing_boosted := false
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
var aim: Aim
var skill: Skill
var _movement_rng := RandomNumberGenerator.new()
var _plan_at := 1
var _keys_at := 1
var _held_keys := Vector2.ZERO
var _release_at := -1
# Set for a trained pilot, which can also strike and rest moves.
var style: Style
var imitation: Imitation
var _marked: Node3D
var _strike_at := 0
var _strike_start := -1
var _next_strike := 0
var _next_dash := 0
var _next_ground := 0
var _float := true
var _picks := 0
var _variation := 0

func _init(world: Practice, variation: int, profile := Skill.DEFAULT, how: Style = null) -> void:
	style = how
	_variation = variation
	game = world
	p = game.player
	rng.seed = variation
	orbit = 1.0 if variation % 2 else -1.0
	skill = Skill.new(profile)
	if not skill.reference:
		aim = Aim.new(variation, skill)
		_movement_rng.seed = hash([variation, 2879])
		next_hook = roundi(next_hook * skill.hook_interval)
	if style:
		next_hook = roundi(next_hook * style.swing_rest)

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
			or game.wave_spawner.remaining >= 28 or game.enemies.size() >= 8)
	if style:
		wide = p.health < style.caution
	var ideal := game.arena.ARENA_HALF * (0.64 if wide else 0.41 + sin(tick * 0.003) * 0.13)
	var tangent := radial.cross(UP) * orbit
	var wanted := (tangent + radial * clampf((ideal - radius) * 0.14, -2.5, 1.0)).normalized()
	danger = false
	if style and focus and not wide:
		# Circle the target at the chosen distance. Too close, back away.
		var to := (focus.position - pos).slide(UP)
		var toward := to.normalized()
		var pull := clampf((to.length() - style.distance) * 0.12, -1.5, 1.5) * style.approach
		wanted = (toward.cross(UP) * orbit + toward * (maxf(pull, 1.5) if blocked else pull)).normalized()
	elif focus and not wide:
		var to := (focus.position - pos).slide(UP)
		if to.length() > 34 or blocked:
			wanted = (wanted * 0.55 + to.normalized()).normalized()
	if not focus and tick - last_seen > 144 and game.wave_spawner.remaining > 0:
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
		if remaining < minf(0.83, skill.predict_seconds) and to.length() < 9:
			evasive = true
			wanted = (wanted - radial * 1.6 * signf(to.dot(radial))).normalized()
	heading = choose_route(pos, v, wanted, bolts)
	check_danger(pos, v, radius, radial, evasive)

# Keep the same wall and arena edge checks at every skill. Less experienced
# pilots compare fewer routes and notice projectile crossings later.
func choose_route(pos: Vector3, v: Vector3, wanted: Vector3, bolts: Array) -> Vector3:
	var best := -INF
	var choice := wanted
	dodge = false
	var head := p.chest()
	var speed := clampf(v.length(), 18, 37)
	for i in skill.directions:
		var direction := wanted.rotated(UP, i * TAU / skill.directions)
		var step := direction * speed
		var future := pos + step * 1.1
		var value := 5 * direction.dot(wanted) + 2 * direction.dot(heading) + 2 * direction.dot(v.normalized())
		var edge := game.arena.ARENA_HALF - 10.0
		value -= maxf(0, maxf(absf(future.x), absf(future.z)) - edge) * 2
		value -= maxf(0, absf(future.x) + absf(future.z) - edge - game.arena.RIM_STRAIGHT_HALF)
		if wide:
			value -= maxf(0, 42 - future.slide(UP).length()) * 0.7
		if not clear(head, head + step * 0.55):
			value -= 14
		for bolt in bolts:
			var rel: Vector3 = bolt.position - head
			var drift: Vector3 = bolt.velocity - step
			var t := clampf(-rel.dot(drift) / maxf(0.01, drift.length_squared()), 0, skill.predict_seconds)
			value -= maxf(0, 2.7 - (rel + drift * t).length()) * 6
		for shell in game.hazards.mortars:
			if not shell.active:
				continue
			var remaining: float = shell.flight_time - shell.time
			if not skill.reference and remaining > skill.predict_seconds:
				continue
			if (pos + step * remaining).distance_to(shell.target) < 7:
				value -= 20
		if focus:
			var offset := (focus.position - pos).slide(UP)
			var closest := Geometry3D.get_closest_point_to_segment(offset, Vector3.ZERO, step * 0.8)
			var room := minf(10.0, style.distance) if style else 10.0
			value -= maxf(0, room - closest.distance_to(offset))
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
	dodge = wall or evasive or (radius > game.arena.ARENA_HALF - 15 and v.dot(radial) > 7)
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
		if dist < 15 or dist > game.tune.swing_reach - 6 or delta.y < 5:
			continue
		var score := delta.normalized().dot(heading) + delta.y * 0.015 - absf(dist - 38) * 0.012
		if score > best and clear(game.cam.eye, at):
			best = score
			anchor = at
	if anchor != Vector3.ZERO:
		hook_start = tick
	var timing := rng if skill.reference else _movement_rng
	next_hook = tick + roundi(timing.randi_range(510, 870) * skill.hook_interval * (style.swing_rest if style else 1.0))

func keys(direction: Vector3) -> Vector2:
	var local := direction.rotated(UP, -game.cam.yaw)
	return Vector2(local.x, local.z).snappedf(0.001).normalized().round().limit_length()

# Grapple into the machine under the bracket, a human moment after it lights up.
# True while the strike has the controls.
func strike(cmd: Command) -> bool:
	var hook := p.hook
	if _strike_start >= 0:
		if tick > _strike_start + 1 and not hook.deployed:
			_strike_start = -1
			return false
		cmd.hook = true
		cmd.move = _held_keys
		return true
	if hook.marked != _marked:
		_marked = hook.marked
		_strike_at = tick + roundi(_movement_rng.randi_range(14, 24) * skill.reaction)
	if (not style.allows("strike") or not is_instance_valid(_marked) or tick < maxi(_strike_at, _next_strike)
			or anchor != Vector3.ZERO or hook.deployed or p.mantling or p.low
			or p.position.distance_to(_marked.position) > style.strike_reach):
		return false
	_strike_start = tick
	_next_strike = tick + roundi(style.strike_rest * HZ)
	cmd.hook = true
	cmd.hook_pressed = true
	cmd.move = _held_keys
	held_slide = false
	return true

func can_dash() -> bool:
	return p.dash_ready and (not style or (style.allows("air_dash") and tick >= _next_dash))

func traverse(cmd: Command) -> void:
	var floor_now := p.is_on_floor()
	if style and grounded > 0 and not floor_now:
		_float = _movement_rng.randf() < style.hover
	grounded = grounded + 1 if floor_now else 0
	var v := p.velocity.slide(UP)
	var above := p.position.y - game.arena.ground_y_at(p.position)
	var hook := p.hook
	var want_hook := (not wide or p.position.slide(UP).length() < 40
			or v.length() < 14 or p.hover_charge < 0.32)
	if want_hook and tick >= next_hook and not hook.cooling and not hook.deployed and not p.mantling and not p.low and above < 19:
		pick_anchor()
	var swing := hook.deployed
	if swing:
		anchor = Vector3.ZERO
		var quality := hook.release_quality if hook.taut else 0.0
		# Commit to one release after noticing the cue. A late input can
		# miss the bonus. A dodge can still interrupt the swing.
		if _release_at < 0 and quality >= 0.92 and p.velocity.y >= 4:
			_release_at = tick + _movement_rng.randi_range(0, skill.release_delay)
		cmd.hook = tick - launch < 173 and (_release_at < 0 or tick < _release_at) and not (dodge and hook.taut)
		# Push through the low part of the arc, saving a second charge for recovery.
		if (cmd.hook and hook.taut and not floor_now and not _swing_boosted and can_dash()
				and tick - launch >= 12 + skill.dash_at and _release_at < 0
				and v.length() < 28 and v.dot(heading) > 2 and p.velocity.y < 4):
			cmd.dash_pressed = true
			_swing_boosted = true
		cmd.slide_held = hook.taut and p.velocity.y < -3
	elif anchor != Vector3.ZERO:
		if tick - hook_start > 62:
			anchor = Vector3.ZERO
		elif hook.has_candidate and hook.candidate.distance_to(anchor) < 6 and not floor_now:
			cmd.hook = true
			cmd.hook_pressed = true
			launch = tick
			_swing_boosted = false
			_release_at = -1
	var jump := floor_now and (grounded >= skill.jump_at or danger or dodge or anchor != Vector3.ZERO)
	var dash_window := grounded >= skill.dash_at and grounded < skill.dash_at + 4
	if floor_now and dash_window and p.ground_dash_cooldown <= 0 and not p.low and tick >= _next_ground:
		cmd.dash_pressed = true
		if style:
			_next_ground = tick + roundi(style.ground_rest * HZ)
		jump = false
	if not wide and floor_now and tick - last_slide > 370 and not danger and not dodge and anchor == Vector3.ZERO:
		if p.dash_grounded and p.dash_time > 0 and grounded >= skill.dash_at + 4:
			last_slide = tick
	if floor_now and tick - last_slide < 24 and not danger and not dodge:
		cmd.slide_held = true
		jump = false
	if not floor_now and not swing and not p.mantling:
		if p.climbing or (p.wall_distance > 0 and p.climb_left > 0 and heading.dot(p.kick_normal) < -0.5):
			pass
		elif (p.wall_distance > 0 or p.is_on_wall()) and tick - last_jump > 20:
			jump = true
		elif can_dash() and not cmd.hook and (skill.reference or p.dash_time <= 0) \
				and (dodge or (v.length() < (style.dash_below if style else 18.0) and tick - last_jump > 20)):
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
				cmd.hover = _float and not glide and (p.hovering or p.velocity.y < lift)
				cmd.hover_pressed = cmd.hover and not p.hovering
	cmd.slide_pressed = cmd.slide_held and not held_slide
	held_slide = cmd.slide_held
	cmd.jump = jump and not cmd.hook and not cmd.dash_pressed and not p.low
	if cmd.jump:
		last_jump = tick
	cmd.jump_held = tick - last_jump < 22
	# Hold the actual keys through part of a mouse sweep. A deliberate dash
	# gets a fresh direction, even if the pilot has just changed keys.
	if tick >= _keys_at or cmd.dash_pressed:
		var steer_dir := heading
		if not floor_now and not cmd.dash_pressed and not swing and v.length() > 12:
			steer_dir = (heading * (28 if wide else 25) - v * skill.air_correction).normalized()
		_held_keys = keys(steer_dir)
		_keys_at = tick + skill.key_ticks
	cmd.move = _held_keys
	cmd.sprint = cmd.move.y < 0.0

# Original aiming for the reference pilot and grapple alignment.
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

func _observe() -> void:
	var cam := game.cam
	var points: Dictionary[int, Vector3] = {}
	var preferred := aim.preferred_id()
	for enemy in game.enemies:
		if enemy.hp <= 0:
			continue
		if preferred and enemy.entity_id != preferred and enemy != focus:
			continue
		var point := spot(enemy)
		if cam.is_position_in_frustum(point) and clear(cam.global_position, point) and clear(cam.eye, point):
			points[enemy.entity_id] = point
	var id := focus.entity_id if focus else 0
	if points.has(preferred):
		id = preferred
	var bearing := Vector3.ZERO
	if focus and not points.has(id) and (not focus.is_fodder or focus.threat_urgent):
		var direction := p.position.direction_to(spot(focus))
		var yaw := snappedf(atan2(-direction.x, -direction.z), PI / 8.0)
		var pitch := snappedf(asin(clampf(direction.y, -1, 1)), PI / 8.0)
		bearing = Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(UP, yaw)
	aim.observe(tick, id, points, bearing, cam)

func _search() -> Vector3:
	var search := game.cam.eye + heading * 40
	var seen_at := aim.last_seen if aim else last_seen
	if game.wave_spawner.remaining > 0 and seen_at > 0:
		var age := tick - seen_at
		search = Vector3(0, 1, 0) if age > 63 else (aim.last_contact if aim else last_contact)
		if age > 260:
			search = p.position + Vector3(26, 1.0 - p.position.y, 0).rotated(UP, age * 0.014 * orbit)
	return search

func act() -> Command:
	if game.run.halted():
		if imitation:
			imitation.reset_context()
			aim.interrupt(tick)
			turn = Vector2.ZERO
			trigger = false
		return choose()
	tick += 1
	var cmd := Command.new()
	if imitation:
		# Imitation never scans the hidden world or invokes the route planner.
		turn = imitation.drive(game, tick, aim, cmd, turn)
		visible = imitation.visible
		mouse = -turn / (HZ * deg_to_rad(game.tune.sensitivity))
		game.cam.look(mouse, game.tune)
		cmd.fire_pressed = cmd.fire and not trigger
		trigger = cmd.fire
		return cmd
	if tick % 7 == 1 or (focus != null and (not is_instance_valid(focus) or focus.hp <= 0)):
		scan()
	if tick >= _plan_at:
		steer()
		_plan_at = tick + skill.plan_ticks
		if not skill.reference:
			_plan_at += _movement_rng.randi_range(-2, 2)
	if not style:
		traverse(cmd)
	elif not strike(cmd):
		traverse(cmd)
	if style:
		_enforce(cmd)
	var w := game.weapon
	var shotgun := w.kind == Weapon.Kind.SHOTGUN
	if aim:
		aim.attend(tick, p, pressure, danger or dodge)
	if anchor != Vector3.ZERO:
		if aim:
			aim.interrupt(tick)
		look(anchor, -p.velocity, true)
	elif aim:
		if tick >= aim.next_sample:
			_observe()
		turn = aim.drive(tick, game.cam, w, cmd, turn, _search())
		mouse = -turn / (HZ * deg_to_rad(game.tune.sensitivity))
		game.cam.look(mouse, game.tune)
		if not focus and not cmd.fire:
			cmd.reload_pressed = w.ammo < w.capacity
	elif focus:
		var at := spot(focus)
		var d := p.position.distance_to(at)
		var miss := look(at, focus.velocity - p.velocity, not blocked)
		if not w.locked and tick - last_swap > 96 and not w.switching:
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
		look(_search(), Vector3.ZERO, false)
		cmd.reload_pressed = w.ammo < w.capacity
	if not w.locked and shotgun and w.ammo == 0 and pressure >= 3 and not w.switching:
		cmd.weapon_slot = 1
		last_swap = tick
	if not w.locked and not focus and not shotgun and w.shells <= 2 and w.ammo >= 12 and not w.switching:
		cmd.weapon_slot = 2
	if shotgun and w.ammo == 0:
		cmd.fire = false
	cmd.fire_pressed = cmd.fire and not trigger
	trigger = cmd.fire
	return cmd

# A ban holds whatever the pilot wanted. A strike ban also switches the bracket
# off, because any hook near a machine can take it. See pilot_run.gd.
func _enforce(cmd: Command) -> void:
	if cmd.dash_pressed and not p.is_on_floor():
		if style.allows("air_dash"):
			_next_dash = tick + roundi(style.dash_rest * HZ)
		else:
			cmd.dash_pressed = false

# Pause before choosing. Imitation uses the player's recorded preferences.
func choose() -> Command:
	var cmd := Command.new()
	mouse = Vector2.ZERO
	reading += 1
	var cards: int = maxi(game.run.offer.size(), game.run.contracts.size())
	if style and reading > 30 and cards > 0:
		# The same run deals every style the same first picks.
		_picks += 1
		cmd.choice = 1 + absi(hash([_variation, 8111, _picks])) % cards
		reading = 0
	elif reading > 150 and cards > 0:
		cmd.choice = imitation.choice(game.run) if imitation else rng.randi_range(1, cards)
		reading = 0
	return cmd
