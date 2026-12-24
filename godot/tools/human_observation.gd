extends RefCounted

# Physics snapshots for the tactical pilot. Never use a future command, the
# simulation's target velocities or an enemy's private attack timer here.
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Rounds = preload("res://combat/rounds.gd")
const Hud = preload("res://ui/hud.gd")
const Hazards = preload("res://combat/hazards.gd")
const Chase = preload("res://player/chase_camera.gd")

static func xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func capture(game) -> Dictionary:
	var p: Walker = game.player
	var w: Weapon = game.weapon
	var cam: Chase = game.cam
	var hook := p.hook
	var waves = game.wave_spawner
	var size := cam.get_viewport().get_visible_rect().size
	var state := {
		"space": game.run.space, "stage": waves.stage, "beat": waves.Beat.keys()[waves.beat],
		"countdown": maxf(0.0, waves.preparation_left), "overview": not cam.current,
		"levels": game.run.build.levels.duplicate(), "salvage": game.run.build.salvage.duplicate(),
		"hp": p.health, "max_hp": p.max_health, "shield": p.shield, "spotted": p.spotted,
		"position": xyz(p.global_position), "velocity": xyz(p.velocity),
		"movement": p.movement_label(), "grounded": p.is_on_floor(), "wall": p.wall_distance,
		"dash_ready": p.dash_ready, "spare_dashes": p.spare_dashes,
		"ground_dash_cooldown": p.ground_dash_cooldown, "hover_charge": p.hover_charge,
		"hook": hook.Phase.keys()[hook.phase], "hook_cooldown": hook.cooldown_left,
		"strike_ready": hook.strike_ready, "hook_point": xyz(hook.point) if hook.found else null,
		"hook_target": hook.marked.get("entity_id") if is_instance_valid(hook.marked) else null,
		"weapon": Weapon.NAMES[w.kind], "form": Weapon.Form.keys()[w.form],
		"ammo": w.ammo, "capacity": w.capacity, "cooldown": maxf(0.0, w.cooldown),
		"action": Weapon.Action.keys()[w.action], "obstructed": w.obstructed,
		"crosshair": w.focus.entity_id if is_instance_valid(w.focus) else null,
		"camera": xyz(cam.global_position), "forward": xyz(-cam.aim.z),
		"yaw": cam.yaw, "pitch": cam.pitch, "recoil": cam.recoil,
		"fov": cam.fov, "viewport": [size.x, size.y],
		"enemies": [], "radar": [], "bolts": [], "hazards": [], "depth": []
	}
	if not cam.current:
		return state
	var world := cam.get_world_3d().direct_space_state
	# Sparse depths of the architecture, in screen order. Includes moving cover.
	for y in [.25, .5, .75]:
		for x in [.2, .5, .8]:
			var ray := cam.project_ray_normal(Vector2(x, y) * size)
			var origin := cam.global_position
			var hit := world.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + ray * 80.0, 1))
			state.depth.append(80.0 if hit.is_empty() else origin.distance_to(hit.position))
	for e in game.enemies:
		if e.hp <= 0 or not e.is_visible_in_tree():
			continue
		var at := Rounds.center(e)
		if _visible(cam, world, at):
			state.enemies.append([e.entity_id, e.archetype, xyz(at), e.threat_urgent,
				e.guarding, e.warded, e.cargo != "", null if e.is_fodder else float(e.hp) / e.maximum])
		# Radar gives horizontal position and a coarse height even behind cover.
		var offset: Vector3 = e.global_position - p.global_position
		if waves.preparation_left <= 0 and Vector2(offset.x, offset.z).length() <= Hud.RADAR_RANGE:
			var height := signf(offset.y) if absf(offset.y) >= Hud.RADAR_HEIGHT else 0.0
			state.radar.append([e.entity_id, offset.x, offset.z, height, e.agent, e.guarding, e.cargo != ""])
	for i in game.projectiles.bolts.size():
		var bolt = game.projectiles.bolts[i]
		if bolt.ttl > 0.0 and _visible(cam, world, bolt.position):
			state.bolts.append([i, xyz(bolt.position), bolt.radius])
	state.hazards = _hazards(game.hazards, cam, world, p.global_position)
	return state

static func _visible(cam: Camera3D, world: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	if not cam.is_position_in_frustum(at):
		return false
	var query := PhysicsRayQueryParameters3D.create(cam.global_position, at, 1)
	return world.intersect_ray(query).is_empty()

static func _hazards(pool: Hazards, cam: Camera3D, world: PhysicsDirectSpaceState3D, feet: Vector3) -> Array:
	var found := []
	var lift := Vector3.UP * .1
	for shell in pool.mortars:
		if shell.active and _visible(cam, world, shell.target + lift):
			found.append(["mortar", xyz(shell.target), shell.radius])
	for burn in pool.burns:
		if burn.active and _visible(cam, world, burn.origin + lift):
			found.append(["burn", xyz(burn.origin), burn.inner_radius, burn.outer_radius])
	for wave in pool.shockwaves:
		if wave.active:
			var nearest := wave.origin + (feet - wave.origin).slide(Vector3.UP).normalized() * wave.radius
			if _visible(cam, world, nearest + lift):
				found.append(["ring", xyz(nearest), wave.radius])
	for fence in pool.fences:
		if fence.active:
			var nearest := Geometry3D.get_closest_point_to_segment(feet, fence.from, fence.to)
			if _visible(cam, world, nearest + lift):
				found.append(["fence", xyz(nearest), fence.age >= fence.warning])
	return found
