extends SceneTree

# Traversal and combat recording. Only run via --script. No user settings or pad overrides.
const Practice = preload("res://practice.gd")
const Enemy = preload("res://combat/enemy.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Command = preload("res://player/command.gd")
const Route = preload("res://tools/freestyle_route.gd")
const HZ := 120
const ACTIONS := ["jump", "jump_held", "sprint", "dash_pressed", "auto_hop",
	"hook", "hook_pressed", "fire", "fire_pressed", "reload_pressed", "slide_pressed", "slide_held",
	"hover", "hover_pressed", "jump_hover"]

var game: Practice
var warden: Enemy
var route := Route.new()
var mode: String
var folder: String
var cap: int
var header := {}
var commands: Array = []
var replay_actions: Array = ACTIONS.duplicate()
var samples: Array[Dictionary] = []
var frames := PackedInt64Array()
var last_frame := 0
var input_done := false
var shot := {}
var hits: Array[Dictionary] = []
var encounter_start := -1
var encounter_end := -1
var combat := {"dashes": 0, "grapples": 0, "lateral_ticks": 0, "weapons": {}}
var time_limit := 0
var arches: Array[int] = []
var catches: Array[Dictionary] = []
var launch_tick := -1
var airborne_arches: Array[int] = []
var loaded_in_air := false
var passed_in_air := false
var crossed_three := false
var taut_ticks := 0
var jet_ticks := 0
var shot_back := false
var released_after_shot := false
var grounded_before_kick := false
var wall_jump := false
var landed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 4 or args[0] not in ["record", "route", "replay", "standing", "fast"] or args[1] not in ["60", "120", "240"]:
		printerr("Expected record|route|replay|standing|fast 60|120|240 output_directory build_label [input.json]")
		quit(2)
		return
	mode = args[0]
	cap = int(args[1])
	folder = args[2]
	if mode == "replay":
		if args.size() != 5 or not load_commands(args[4]):
			printerr("Expected a command recording at 120 Hz.")
			quit(2)
			return
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		printerr("Cannot create the output directory.")
		quit(2)
		return
	for name in ["commands.json", "simulation.json", "frames.json"]:
		if FileAccess.file_exists(folder.path_join(name)):
			printerr("Use a new output directory for each run.")
			quit(2)
			return
	header = {"format": 6, "build": args[3], "course": "Practice", "route": "Traversal & Combat",
		"physics_hz": HZ, "render_cap": cap, "mode": mode, "platform": OS.get_name()}
	call_deferred("begin")

func load_commands(path: String) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.get("header") is Dictionary:
		return false
	var version := int(data.header.get("format", 0))
	if version != 6 or data.header.get("physics_hz") != HZ:
		return false
	var recorded_actions: Variant = data.header.get("actions")
	if not recorded_actions is Array or recorded_actions.size() > ACTIONS.size():
		return false
	for i in recorded_actions.size():
		if recorded_actions[i] != ACTIONS[i]:
			return false
	if not data.get("commands") is Array:
		return false
	replay_actions = recorded_actions
	commands = data.commands
	for row in commands:
		if not row is Array or row.size() != 8:
			return false
		for value in row:
			if typeof(value) not in [TYPE_FLOAT, TYPE_INT]:
				return false
	return not commands.is_empty()

func settings(resource: Resource) -> Dictionary:
	var result := {}
	for prop in resource.get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			result[prop.name] = resource.get(prop.name)
	return result

func begin() -> void:
	Engine.physics_ticks_per_second = HZ
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	game.menu.frame_limit = game.menu.LIMITS.find(cap)
	game.menu.vsync = false
	# Record a single encounter even if the route continues past the kill.
	game.menu.instant_respawn = false
	# Recordings measure a fight with one Warden.
	game.menu.practice_encounter = Practice.Squads.Squad.WARDEN
	game.menu.practice_tier = 0
	game.rebuild_encounter()
	warden = game.enemies[0]
	warden.defeated.connect(func() -> void: game.menu.enemy_attacks = false)
	game.apply_settings()
	# This isolated recording and replay route measures consecutive catches.
	game.tune.hook_cooldown = 0.0
	game.shot_fired.connect(on_shot)
	game.rounds.landed.connect(on_landed)
	header.encounter = warden.archetype
	header.setup = settings(game.tune)
	header.motion = settings(game.motion)
	header.movement_modes = Walker.Mode
	header.grapple_phases = Walker.Grapple.Phase
	header.bindings = game.controls.bindings.duplicate()
	header.engine = Engine.get_version_info().string
	header.resolution = [root.size.x, root.size.y]
	if mode == "record":
		root.window_input.connect(read_input)
		root.focus_exited.connect(game.controls.clear)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		print("Catch three arches, look back, shoot, release, wall jump and land. Esc saves.")
		time_limit = 120 * HZ
	elif mode == "route":
		time_limit = 12 * HZ
	elif mode in ["standing", "fast"]:
		time_limit = 5 * HZ
		header.route = "First arch " + mode
	else:
		time_limit = commands.size()

func read_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		input_done = true
	elif event is InputEventMouseMotion:
		game.cam.look(event.screen_relative, game.tune)
	else:
		game.controls.sample(event)

# One row per tick. Save camera input before step_local takes the pre-move view.
func command_at(tick: int) -> Command:
	var cam := game.cam
	if mode == "replay":
		var row: Array = commands[tick]
		var cmd := Command.new()
		cmd.move = Vector2(row[0], row[1])
		for i in replay_actions.size():
			cmd.set(replay_actions[i], bool(int(row[2]) & (1 << i)))
		cmd.weapon_slot = int(row[6])
		cmd.weapon_steps = int(row[7])
		cam.yaw = row[3]
		cam.pitch = row[4]
		cam.recoil = row[5]
		cam.place()
		return cmd
	var live: Command
	if mode == "record":
		live = game.controls.snapshot()
	elif mode in ["standing", "fast"]:
		live = route.approach(game, tick, mode == "fast")
	else:
		live = route.next_command(game, tick)
	var bits := 0
	for i in ACTIONS.size():
		if live.get(ACTIONS[i]):
			bits |= 1 << i
	commands.append([live.move.x, live.move.y, bits, cam.yaw, cam.pitch, cam.recoil,
		live.weapon_slot, live.weapon_steps])
	return live

func on_shot(event: Weapon.Shot) -> void:
	var blocked := 0
	for impact in event.impacts:
		if impact.aimed_at and not impact.victim:
			blocked += 1
	shot = {"weapon": event.kind, "sequence": event.sequence, "pellets": event.impacts.size(),
		"blocked_pellets": blocked, "center_blocked": event.impacts[0].aimed_at != null and event.impacts[0].victim == null}

# Shots land some ticks after they leave.
func on_landed(event: Weapon.Shot, _at: Vector3) -> void:
	var damage := {}
	var counts := {}
	var applied := {}
	for target in event.hits:
		applied[str(target.entity_id)] = event.hits[target].amount
	for impact in event.impacts:
		if impact.victim:
			var zone := "%d/%s" % [impact.victim.entity_id, Weapon.ZONE_NAMES[impact.zone]]
			counts[zone] = counts.get(zone, 0) + 1
			damage[zone] = damage.get(zone, 0) + impact.damage
	hits.append({"weapon": event.kind, "sequence": event.sequence, "damage": damage, "counts": counts, "applied": applied})

func weapon_stats(kind: int) -> Dictionary:
	var name: String = Weapon.Kind.keys()[kind]
	if not combat.weapons.has(name):
		combat.weapons[name] = {"shots": 0, "hits": 0, "pellets": 0, "pellet_hits": 0,
			"applied": 0, "damage": {}, "counts": {}}
	return combat.weapons[name]

func record_combat(tick: int) -> void:
	var enemy := warden
	if not enemy.awake or encounter_end >= 0:
		return
	if encounter_start < 0:
		encounter_start = tick
	if enemy.hp <= 0 or game.player.health <= 0:
		encounter_end = tick
	var body := game.player
	combat.dashes += int(body.dash_started)
	combat.grapples += int(body.hook.attached)
	# A measured proxy for changing the attack angle, independent of camera yaw.
	var toward := (enemy.position - body.position).slide(Vector3.UP).normalized()
	if absf(body.velocity.dot(toward.cross(Vector3.UP))) >= 3.0:
		combat.lateral_ticks += 1
	if not shot.is_empty():
		var fired := weapon_stats(shot.weapon)
		fired.shots += 1
		fired.pellets += shot.pellets
	var id := str(enemy.entity_id)
	for hit in hits:
		if not hit.applied.has(id):
			continue
		var stats := weapon_stats(hit.weapon)
		stats.hits += 1
		stats.applied += hit.applied[id]
		for zone: String in Weapon.ZONE_NAMES:
			var key := id + "/" + zone
			stats.pellet_hits += hit.counts.get(key, 0)
			stats.counts[zone] = stats.counts.get(zone, 0) + hit.counts.get(key, 0)
			stats.damage[zone] = stats.damage.get(zone, 0.0) + hit.damage.get(key, 0.0)

func _physics_process(dt: float) -> bool:
	if not game:
		return false
	var tick := samples.size()
	var body := game.player
	var hook := body.hook
	var entry_velocity := body.velocity
	var entry_mount := body.cable_mount()
	var cmd := command_at(tick)
	shot = {}
	hits.clear()
	var start := Time.get_ticks_usec()
	game.step_local(cmd, dt)
	var elapsed := Time.get_ticks_usec() - start
	var v := body.velocity
	var at := body.global_position
	var inward := body.cable_mount().direction_to(hook.point) if hook.active else Vector3.ZERO
	var sample := {"tick": tick, "step_us": elapsed, "position": [at.x, at.y, at.z],
		"velocity": [v.x, v.y, v.z], "dash_ready": body.dash_ready, "ground": body.is_on_floor(),
		"movement_mode": body.mode, "grapple_phase": hook.phase,
		"low": body.low, "slide": body.sliding, "dive": body.diving, "hover": body.hovering,
		"hover_charge": body.hover_charge, "dash_time": body.dash_time,
		"hop_count": body.hop_count, "landing_speed": body.landing_speed,
		"slide_started": body.slide_started, "slide_gain": body.slide_gain,
		"dash_grounded": body.dash_grounded, "skim_gain": body.skim_gain,
		"weapon": game.weapon.kind, "switch_left": game.weapon.switch_left,
		"jump": body.jump_number, "flying": hook.flying, "length": hook.length, "taut": hook.taut,
		"first_tension": hook.snapped_taut, "jets": hook.boost_power}
	if hook.launched:
		launch_tick = tick
	if hook.flying:
		sample.tip = [hook.tip.x, hook.tip.y, hook.tip.z]
	if body.is_on_floor():
		airborne_arches.clear()
	if body.is_on_floor() or not hook.active or hook.attached:
		loaded_in_air = false
		passed_in_air = false
	if hook.active:
		sample.inward = v.dot(inward)
		sample.tangential = v.slide(inward).length()
		sample.pull_left = hook.pull_left
		sample.pump_strength = body.pump_strength
		sample.release_quality = hook.release_quality
		sample.release_bonus = hook.launch_gain
		if hook.taut:
			taut_ticks += 1
		if hook.boost_power > 0.0:
			jet_ticks += 1
	if hook.released:
		sample.release = [hook.speed_before, hook.speed_after]
		sample.timed_release = hook.timed_release
		released_after_shot = released_after_shot or shot_back
		if not catches.is_empty():
			catches.back().exit_speed = hook.speed_after
	if hook.attached:
		sample.catch_point = [hook.point.x, hook.point.y, hook.point.z]
		var axis := entry_mount.direction_to(hook.point)
		sample.inward_before = entry_velocity.dot(axis)
		sample.tangential_before = entry_velocity.slide(axis).length()
		catches.append({"tick": tick, "flight_ticks": tick - launch_tick + 1,
			"point": sample.catch_point, "fresh": hook.fresh_catch, "pull_target": hook.pull_target,
			"across_before": sample.tangential_before, "across_after": sample.tangential,
			"minimum_length": hook.length})
		for crown: Vector3 in Route.ARCHES:
			if hook.normal == Vector3.ZERO and absf(crown.z - hook.point.z) < 0.1:
				catches.back().arch_z = int(crown.z)
				if not arches.has(int(crown.z)):
					arches.append(int(crown.z))
	if hook.active and not catches.is_empty():
		var current: Dictionary = catches.back()
		current.minimum_length = minf(current.minimum_length, hook.length)
		if hook.taut and not current.has("across_at_tension"):
			current.across_at_tension = sample.tangential
		# Tension and crossing can occur in either order, but must belong to
		# the same catch and uninterrupted flight. Keep lifetime metrics above.
		if not body.is_on_floor() and current.has("arch_z"):
			loaded_in_air = loaded_in_air or hook.taut
			passed_in_air = passed_in_air or (entry_mount.z > current.arch_z and at.z <= current.arch_z)
			if loaded_in_air and passed_in_air and not airborne_arches.has(current.arch_z):
				airborne_arches.append(current.arch_z)
				crossed_three = crossed_three or airborne_arches.size() == Route.ARCHES.size()
	if not hits.is_empty():
		sample.hits = hits.duplicate()
	if not shot.is_empty():
		sample.shot = shot
		if arches.size() == 3 and hook.active and v.dot(-cmd.view.basis.z) < 0:
			shot_back = true
	if released_after_shot and body.jump_number == Walker.Jump.WALL:
		wall_jump = true
	if released_after_shot and not wall_jump and body.is_on_floor():
		grounded_before_kick = true
	if wall_jump and body.is_on_floor():
		landed = true
	record_combat(tick)
	samples.append(sample)
	# A death normally resets Practice on the next tick. Stop before that tick
	# so the summary never combines two lives or silently loses shot counters.
	if input_done or game.reset_requested or samples.size() >= time_limit:
		finish()
		return true
	return false

func _process(_dt: float) -> bool:
	if game:
		var now := Time.get_ticks_usec()
		if last_frame > 0:
			frames.append(now - last_frame)
		last_frame = now
	return false

func save_json(name: String, value: Dictionary) -> bool:
	var file := FileAccess.open(folder.path_join(name), FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(value, "", false, true))
	file.flush()
	return file.get_error() == OK

func finish() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	header.ticks = samples.size()
	header.actions = ACTIONS
	commands.resize(samples.size())
	var course_ticks := encounter_end + 1 if encounter_end >= 0 else samples.size()
	var report := {"encounter_start": encounter_start, "encounter_end": encounter_end,
		"player_defeated": game.player.health <= 0,
		"taut_ticks": taut_ticks, "jet_ticks": jet_ticks,
		"catches": catches, "crossed_three_airborne": crossed_three,
		"arch_z": arches, "shot_back": shot_back, "released": released_after_shot,
		"grounded_before_kick": grounded_before_kick, "wall_jump": wall_jump, "landed": landed,
		"shots": game.weapon.shots, "blocked": game.weapon.mismatches, "course_seconds": course_ticks / float(HZ)}
	if encounter_end >= 0 and encounter_start >= 0:
		report.encounter_seconds = (encounter_end - encounter_start + 1) / float(HZ)
	combat.lateral_seconds = combat.lateral_ticks / float(HZ)
	for stats: Dictionary in combat.weapons.values():
		stats.accuracy = float(stats.hits) / stats.shots
		stats.pellet_accuracy = float(stats.pellet_hits) / stats.pellets
	report.combat = combat
	var sorted := frames.duplicate()
	sorted.sort()
	var timing := {"frame_us": Array(frames)}
	if not sorted.is_empty():
		for p in [50, 95, 99]:
			timing["p%d_us" % p] = sorted[ceili(sorted.size() * p / 100.0) - 1]
	if not save_json("commands.json", {"header": header, "commands": commands}) or not save_json(
			"simulation.json", {"summary": report, "ticks": samples}) or not save_json("frames.json", timing):
		printerr("Could not save the complete recording in ", folder)
		quit(1)
		return
	print("Traversal ", arches, " crossed_three_airborne=", crossed_three, " landed=", landed,
		" shots=", game.weapon.shots, " ticks=", samples.size(), " folder=", folder)
	var incomplete := false
	if mode in ["standing", "fast"]:
		print("Catch comparison ", catches)
	elif not (crossed_three and shot_back and wall_jump and landed and taut_ticks > 0 and jet_ticks > 0):
		incomplete = mode == "route"
		print("Route incomplete. Check the recorded checkpoints before comparing runs.")
	# The mixer runs in real time, even in fixed-FPS captures. Drain it after timing.
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if incomplete else 0)
