extends Node3D

const Kit = preload("res://art/kit.gd")
const Course = preload("res://course.gd")
const Walker = preload("res://player/walker.gd")
const Chase = preload("res://player/chase_camera.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Controls = preload("res://player/controls.gd")
const Command = preload("res://player/command.gd")
const Setup = preload("res://tuning/setup.gd")
const Motion = preload("res://tuning/motion.gd")
const Defaults = preload("res://tuning/practice.tres")
const Target = preload("res://combat/target.gd")
const Weapon = preload("res://combat/weapon.gd")
const WeaponPad = preload("res://art/weapon_pad.gd")
const Effects = preload("res://combat/effects.gd")
const Volley = preload("res://combat/volley.gd")
const Hud = preload("res://ui/hud.gd")
const MainMenu = preload("res://ui/main_menu.gd")
const Pause = preload("res://ui/pause.gd")
const Trial = preload("res://traversal_trial.gd")
const Enemy = preload("res://combat/enemy.gd")
const Strider = preload("res://combat/enemies/strider.gd")
const Kestrel = preload("res://combat/enemies/kestrel.gd")
const Warden = preload("res://combat/enemies/warden.gd")
const Hazards = preload("res://combat/hazards.gd")
const EncounterDirector = preload("res://combat/director.gd")
const DifficultyProfile = preload("res://tuning/difficulty.gd")
const Skitterer = preload("res://combat/enemies/skitterer.gd")
const Weaver = preload("res://combat/enemies/weaver.gd")
const GroundedArena = preload("res://grounded_arena.gd")
const WaveSpawner = preload("res://combat/wave_spawner.gd")
const Constable = preload("res://combat/enemies/constable.gd")
const ArenaRun = preload("res://run/arena_run.gd")
const TitleStage = preload("res://ui/title_stage.gd")
const Progression = preload("res://tuning/progression.gd")
const RunScreen = preload("res://ui/run_screen.gd")
# Spawn points relative to course.combat_offset.
const STRIDER_SPAWN := Vector3(-10, 0.01, -86)
const WARDEN_SPAWN := Vector3(8, 0.01, -98)
# Two metres behind the plan's point keeps the first Kestrel clear of the crown arch.
const KESTREL_SPAWNS: Array[Vector3] = [Vector3(0, 16.0, -110), Vector3(-18, 18.0, -80)]
const CLEAR_BEAT := 1.2
# Wave Arena moves quickly, so its Wardens fall faster than in Free Practice.
const ARENA_WARDEN_HP := 800
var trial: Trial
var arena: GroundedArena = null
var wave_spawner: WaveSpawner = null
var run: ArenaRun = null
var screen := RunScreen.new()
# Live runs draw a new seed. Tools set their own so a run can be repeated.
var run_seed := 0
var _choice := 0
var range_root := Node3D.new()
var _pad_homes: Array[Vector3] = []

signal shot_fired(shot: Weapon.Shot)

var tune: Setup = Defaults.duplicate()
var motion := Motion.new()
var controls := Controls.new()
var course := Course.new()
var player := Walker.new()
var players: Array[Walker] = []
var model := Wanderer.new()
var cam := Chase.new()
var weapon := Weapon.new()
var pads: Array[WeaponPad] = []
var fx := Effects.new()
var projectiles := Volley.new()
var hud := Hud.new()
var home: MainMenu
var stage: TitleStage
var curtain := ColorRect.new()
var at_home := false
var menu := Pause.new()
var targets: Array[Target] = []
# Only the benchmark runway (or a tool that sets legacy_targets before
# entering the tree) builds the original Pursuer and drone.
var pursuer: Target
var drone: Target
var legacy_targets := false
var enemies: Array[Enemy] = []
var hazards := Hazards.new()
var director := EncounterDirector.new()
var active_difficulty: DifficultyProfile = DifficultyProfile.for_tier(0)
var encounter := -1
var encounter_tier := -1
var _clear_left := -1.0
# IDs belong to this world and survive a course reset or benchmark detour.
var _next_entity_id := 1
var simulation_tick := 0
var local_sequence := 0
var reset_requested := false
var last_size := -1
var automated := false
var load_saved_settings := true
var _snap_delay := 0.0
var _preview_delay := 0.0
var _retry := Transform3D.IDENTITY
var _combat_active := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(course)
	course.process_mode = Node.PROCESS_MODE_PAUSABLE
	register_player(player)
	add_child(model)
	range_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(range_root)
	pads = [WeaponPad.new(Weapon.Kind.CARBINE, model.carbine), WeaponPad.new(Weapon.Kind.SHOTGUN, model.shotgun)]
	for pad in pads:
		add_child(pad)
		_pad_homes.append(pad.position)
	add_child(cam)
	cam.make_current()
	add_child(fx)
	fx.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(projectiles)
	add_child(hazards)
	hazards.process_mode = Node.PROCESS_MODE_PAUSABLE
	hazards.fx = fx
	hazards.incoming.connect(hurt.bind("WARDEN"))
	director.difficulty = active_difficulty
	if course.benchmark_runway:
		add_target(Target.Kind.PLATE, Vector3(-5, 4, -9), range_root)
		add_target(Target.Kind.PLATE, Vector3(6, 4, -10), range_root)
		add_target(Target.Kind.PLATE, Vector3(-8, 0, -37), range_root)
	else:
		range_plate(course.lane_center(Course.DISTANCES.size()) + Vector3.RIGHT * 12)
	if uses_legacy():
		drone = add_target(Target.Kind.DRONE, course.combat_offset + Vector3(0, 5.2, -58))
		pursuer = add_target(Target.Kind.PURSUER, course.combat_offset + Vector3(0, 0.01, -84))
		pursuer.arena_front = arena_front()
		pursuer.obstacles = course.chase_obstacles
	for i in Course.DISTANCES.size():
		var distance := Course.DISTANCES[i]
		var at := course.lane_center(i) + Vector3.RIGHT * distance
		if distance == 8:
			range_plate(at + Vector3.FORWARD * 1.45)
			range_plate(at + Vector3.BACK * 1.45)
		elif distance == 40:
			range_plate(at)
		else:
			range_plate(at, 1.7 if distance == 16 else 2.4)
	for at in course.lane_plates:
		add_target(Target.Kind.PLATE, at, range_root)
	projectiles.incoming.connect(hurt.bind("WEAVER"))
	var overlay := CanvasLayer.new()
	add_child(overlay)
	hud.player = player
	hud.pursuer = pursuer
	hud.camera = cam
	hud.weapon = weapon
	hud.controls = controls
	hud.motion = motion
	overlay.add_child(hud)
	overlay.add_child(screen)
	screen.picked.connect(func(index: int) -> void: _choice = index + 1)
	screen.retry.connect(func() -> void: reset_requested = true)
	screen.leave.connect(show_home)
	overlay.add_child(menu)
	menu.build(tune, motion, controls, load_saved_settings)
	menu.resume.connect(close_settings)
	menu.main_menu_requested.connect(close_settings.bind(true))
	Input.use_accumulated_input = false
	get_window().min_size = Vector2i(900, 580)
	if automated:
		reset()
		return
	home = MainMenu.new()
	overlay.add_child(home)
	home.practice_selected.connect(start_practice)
	home.settings_requested.connect(open_settings)
	home.quit_requested.connect(func() -> void:
		menu.save()
		get_tree().quit())
	home.moved.connect(func() -> void: fx.audio.play("anchor", -27, &"Movement", 1.5))
	home.chosen.connect(func() -> void: fx.audio.play("equip", -17, &"Weapons", 1.1))
	stage = TitleStage.new(self)
	add_child(stage)
	curtain.color = Color("05080f")
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	apply_settings()
	fx.audio.start_background()
	show_home()

func show_home() -> void:
	at_home = true
	hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	home.preferred_mode = menu.practice_mode
	home.show_main()
	# Stage the launch deck without starting a trial or its clock.
	close_trial()
	_attach_world(false)
	fx.clear()
	reset_targets()
	home.record = best_run()
	stage.enter()
	fade_in(1.1)

# Best saved Wave Arena result, from the highest tier cleared.
func best_run() -> String:
	var saved := Progression.new()
	saved.load_data()
	for tier in range(Progression.MAX_TIER, -1, -1):
		var stats: Dictionary = saved.tier_stats[tier]
		if stats.clears > 0:
			var whole := floori(stats.best_time)
			return "Best   %s   %d:%02d   Tier %d" % [stats.best_rank, floori(whole / 60.0), whole % 60, tier]
	return ""

# Hide each cut between the menu and the game behind a short fade.
func fade_in(seconds: float) -> void:
	curtain.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_property(curtain, "modulate:a", 0.0, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _process(dt: float) -> void:
	if at_home and stage and not menu.visible:
		stage.close_up = home.choosing_mode
		stage.advance(dt)

func start_practice(index: int) -> void:
	menu.select_mode(index)
	menu.save()
	at_home = false
	home.hide()
	stage.leave()
	reset()
	fade_in(.45)
	cam.update_fov(tune)
	hud.show()
	update_mouse()

func register_player(body: Walker) -> void:
	# A benchmark temporarily detaches and then restores this whole subtree.
	body.entity_id = _next_entity_id
	_next_entity_id += 1
	body.hook.swing_points = course.swing_points
	body.tree_entered.connect(_player_entered.bind(body))
	body.tree_exiting.connect(_player_exiting.bind(body))
	add_child(body)

func _player_entered(body: Walker) -> void:
	players.append(body)

func _player_exiting(body: Walker) -> void:
	players.erase(body)

func uses_legacy() -> bool:
	return course.benchmark_runway or legacy_targets

func arena_front() -> float:
	return Course.ARENA_FRONT + course.combat_offset.z

# The deck shader glows under the nearest visible ground machine.
func hunter_feet() -> Vector3:
	if pursuer:
		return pursuer.position if pursuer.visible else Vector3.DOWN * 100
	var best := Vector3.DOWN * 100
	var distance := INF
	for enemy in enemies:
		if enemy.hp <= 0 or enemy.archetype == "KESTREL" or enemy.archetype == "WEAVER":
			continue
		var d := enemy.position.distance_squared_to(player.position)
		if d < distance:
			distance = d
			best = enemy.position
	return best

func _attach_world(use_arena: bool) -> void:
	if use_arena:
		if course.is_inside_tree():
			remove_child(course)
		if range_root.is_inside_tree():
			remove_child(range_root)
		for enemy in enemies:
			targets.erase(enemy)
			if enemy == weapon.focus:
				weapon.focus = null
			if enemy.is_inside_tree():
				remove_child(enemy)
			enemy.queue_free()
		enemies.clear()
		if arena == null:
			arena = GroundedArena.new()
			arena.process_mode = Node.PROCESS_MODE_PAUSABLE
			add_child(arena)
		if wave_spawner == null:
			wave_spawner = WaveSpawner.new()
			wave_spawner.process_mode = Node.PROCESS_MODE_PAUSABLE
			wave_spawner.spawn_callback = _spawn_wave_enemy
			wave_spawner.prune_callback = _prune_wave_enemy
			add_child(wave_spawner)
		if run == null:
			run = ArenaRun.new(self)
			run.attach()
			hud.run = run
		wave_spawner.ground_points = arena.ground_spawn_points
		wave_spawner.air_points = arena.air_spawn_points
		for i in pads.size():
			var side := -1.0 if i == 0 else 1.0
			pads[i].position = Vector3(side * 7.0, 0.02, 26.0)
		player.hook.swing_points = arena.swing_points
		hud.wave_spawner = wave_spawner
		hud.enemies.assign(enemies)
		encounter = -1
		encounter_tier = -1
	else:
		if run != null:
			run.release()
			run = null
			hud.run = null
		if wave_spawner != null:
			wave_spawner.stop()
			remove_child(wave_spawner)
			wave_spawner.queue_free()
			wave_spawner = null
		if arena != null:
			remove_child(arena)
			arena.queue_free()
			arena = null
		if not course.is_inside_tree():
			add_child(course)
			move_child(course, 0)
		if not range_root.is_inside_tree():
			add_child(range_root)
		for i in mini(pads.size(), _pad_homes.size()):
			pads[i].position = _pad_homes[i]
		player.hook.swing_points = course.swing_points
		hud.wave_spawner = null

func _spawn_wave_enemy(archetype: String, at: Vector3) -> Enemy:
	if arena == null:
		return null
	var enemy: Enemy
	match archetype:
		"SKITTERER": enemy = Skitterer.new()
		"WEAVER": enemy = Weaver.new()
		"STRIDER": enemy = Strider.new()
		"KESTREL": enemy = Kestrel.new()
		"WARDEN": enemy = Warden.new()
		"CONSTABLE": enemy = Constable.new()
		_: return null
	enemy.entity_id = _next_entity_id
	_next_entity_id += 1
	enemy.volley_pool = projectiles
	add_child(enemy)
	enemy.hunts_air = true
	enemy.spawn(at, active_difficulty, director, hazards, arena.combat_arena_bounds(), arena.chase_obstacles)
	if archetype == "WARDEN":
		enemy.base_hp = ARENA_WARDEN_HP
		enemy.apply_difficulty(active_difficulty)
	enemy.incoming.connect(hurt.bind(archetype))
	enemy.reset_physics_interpolation()
	targets.append(enemy)
	enemies.append(enemy)
	director.enemies = enemies
	hud.enemies.assign(enemies)
	return enemy

func _prune_wave_enemy(enemy: Enemy) -> void:
	targets.erase(enemy)
	enemies.erase(enemy)
	if enemy == weapon.focus:
		weapon.focus = null
	if enemy.is_inside_tree():
		remove_child(enemy)
	enemy.queue_free()
	director.enemies = enemies
	hud.enemies.assign(enemies)

func roster(preset: int) -> Array:
	match preset:
		Pause.Encounter.STRIDER: return [[Strider, STRIDER_SPAWN]]
		Pause.Encounter.KESTREL: return [[Kestrel, KESTREL_SPAWNS[0]]]
		Pause.Encounter.WARDEN: return [[Warden, WARDEN_SPAWN]]
		Pause.Encounter.CROSSFIRE:
			return [[Strider, STRIDER_SPAWN], [Kestrel, KESTREL_SPAWNS[0]], [Kestrel, KESTREL_SPAWNS[1]], [Warden, WARDEN_SPAWN]]
	return [[Strider, STRIDER_SPAWN], [Kestrel, KESTREL_SPAWNS[0]], [Warden, WARDEN_SPAWN]]

# Replace the combat deck squad with the selected preset and Clearance Tier.
func rebuild_encounter() -> void:
	for enemy in enemies:
		targets.erase(enemy)
		if enemy == weapon.focus:
			weapon.focus = null
		remove_child(enemy)
		enemy.queue_free()
	enemies.clear()
	hazards.clear()
	director.reset()
	encounter = menu.practice_encounter
	encounter_tier = menu.practice_tier
	active_difficulty = DifficultyProfile.for_tier(encounter_tier)
	director.difficulty = active_difficulty
	tune.front_multiplier = active_difficulty.armor_multiplier
	tune.weak_multiplier = active_difficulty.weak_multiplier
	var bounds := course.combat_arena_bounds()
	for entry: Array in roster(encounter):
		var enemy: Enemy = entry[0].new()
		enemy.entity_id = _next_entity_id
		_next_entity_id += 1
		add_child(enemy)
		enemy.spawn(course.combat_offset + entry[1], active_difficulty, director, hazards, bounds, course.chase_obstacles)
		enemy.incoming.connect(hurt)
		enemy.reset_physics_interpolation()
		targets.append(enemy)
		enemies.append(enemy)
	director.enemies = enemies
	hud.enemies.assign(enemies)
	_clear_left = -1.0

func range_plate(at: Vector3, rate := 0.0) -> void:
	var plate := add_target(Target.Kind.PLATE, at, range_root)
	plate.plate_yaw = -PI / 2
	plate.traverse_rate = rate

func add_target(role: Target.Kind, at: Vector3, parent: Node = self) -> Target:
	var enemy := Target.new()
	enemy.entity_id = _next_entity_id
	_next_entity_id += 1
	parent.add_child(enemy)
	enemy.build(role, at, tune)
	enemy.incoming.connect(hurt)
	enemy.volley.connect(projectiles.launch)
	targets.append(enemy)
	return enemy

func apply_window_mode() -> void:
	if automated or Engine.is_embedded_in_editor():
		return
	var window := get_window()
	if menu.display_mode == Pause.DisplayMode.BORDERLESS:
		if window.mode != Window.MODE_FULLSCREEN:
			window.mode = Window.MODE_FULLSCREEN
		last_size = -1
		return
	if last_size == menu.resolution:
		return
	window.mode = Window.MODE_WINDOWED
	var target: Vector2i = menu.RESOLUTIONS[menu.resolution]
	# Keep the title bar accessible even if the saved size fills the monitor.
	var desktop := DisplayServer.screen_get_usable_rect(window.current_screen)
	var borders := window.get_size_with_decorations() - window.size
	target = target.min(desktop.size - borders)
	window.size = target
	window.move_to_center()
	last_size = menu.resolution

func apply_settings() -> void:
	hud.show_speed = menu.show_speed
	if course.is_inside_tree():
		course.slide_sign.text = controls.label("Slide") + "    /    SLIDE"
		if course.hover_sign:
			course.hover_sign.text = controls.label("Hover") + "    /    HOVER"
	if not automated:
		menu.apply_audio()
	Engine.max_fps = menu.LIMITS[menu.frame_limit]
	apply_window_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if menu.vsync else DisplayServer.VSYNC_DISABLED)
	get_viewport().scaling_3d_scale = menu.render_scale
	var sun_node: DirectionalLight3D = arena.sun if arena else course.sun
	var env_node: Environment = arena.atmosphere if arena else course.atmosphere
	var dust_node: GPUParticles3D = arena.motes if arena else course.motes
	sun_node.shadow_enabled = menu.quality >= 1
	env_node.glow_enabled = menu.quality >= 1
	env_node.fog_enabled = menu.quality >= 1
	env_node.ssao_enabled = menu.quality >= 1
	dust_node.emitting = menu.quality >= 1
	env_node.volumetric_fog_enabled = false
	get_viewport().msaa_3d = Viewport.MSAA_4X if menu.quality == 2 else (Viewport.MSAA_2X if menu.quality == 1 else Viewport.MSAA_DISABLED)

func _notification(what: int) -> void:
	if not is_node_ready() or automated:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not at_home and not menu.visible:
		open_settings()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and menu.visible:
		menu.save()

func open_settings() -> void:
	controls.clear()
	player.clear_requests()
	weapon.clear_requests()
	if player.health > 0:
		reset_requested = false
	get_tree().paused = true
	screen.hide()
	if at_home:
		home.hide()
	hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.open(at_home)

func close_settings(to_main := false) -> void:
	menu.save()
	apply_settings()
	menu.hide()
	get_tree().paused = false
	if to_main:
		show_home()
		return
	if at_home:
		home.preferred_mode = menu.practice_mode
		home.show_main(true)
		return
	hud.show()
	screen.visible = screen.is_open()
	update_mouse()
	var want_trial := menu.practice_mode == Pause.PracticeMode.TRAVERSAL
	var want_arena := menu.practice_mode == Pause.PracticeMode.ARENA
	if (trial != null) != want_trial or (arena != null) != want_arena:
		reset()
	elif trial:
		trial.show_ghost = menu.show_ghost
	else:
		configure_practice()

# Free the cursor for a choice or the results. Capture it for play.
func update_mouse() -> void:
	if automated or at_home or menu.visible:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if screen.is_open() else Input.MOUSE_MODE_CAPTURED
	controls.clear()

func configure_practice(restart := false) -> void:
	hud.invulnerable = not trial and menu.immortal and not automated
	weapon.unlimited = not trial and menu.unlimited
	player.hover_unlimited = not trial and menu.unlimited_hover
	if arena != null:
		encounter_tier = menu.practice_tier
		active_difficulty = DifficultyProfile.for_tier(encounter_tier)
		director.difficulty = active_difficulty
		tune.front_multiplier = active_difficulty.armor_multiplier
		tune.weak_multiplier = active_difficulty.weak_multiplier
		if menu.reset_targets:
			menu.reset_targets = false
			if not restart:
				reset()
				return
		if restart and run != null:
			reset_targets()
			if not automated:
				run_seed = randi()
			run.begin()
		run.landlord.enabled = menu.taunts
		update_combat()
		return
	if uses_legacy():
		var hp := tune.pursuer_health if trial else menu.practice_hp
		var drone_hp := tune.drone_health if trial else menu.drone_hp
		restart = restart or hp != pursuer.maximum or drone_hp != drone.maximum
		pursuer.maximum = hp
		drone.maximum = drone_hp
	elif (encounter >= 0 or not automated) and (menu.practice_encounter != encounter or menu.practice_tier != encounter_tier):
		# Headless tools start with an empty deck until they call rebuild_encounter().
		rebuild_encounter()
		restart = true
	restart = restart or menu.reset_targets
	menu.reset_targets = false
	if restart:
		reset_targets()
	update_combat()

func update_combat() -> void:
	if arena != null:
		_combat_active = true
		hud.combat_active = true
		return
	# Enter the fight at the cyan edge, including a pass above the deck.
	var depth := arena_front() - player.position.z
	var inside := depth >= 0.0 and depth <= Course.ARENA_DEPTH and absf(player.position.x) <= Course.ARENA_WIDTH * .5
	var enabled := not trial and menu.enemy_attacks
	var active := enabled and (course.benchmark_runway or inside)
	if _combat_active and not active:
		projectiles.clear()
		fx.audio.stop_warnings()
		if drone:
			drone.cancel_warning()
		if pursuer:
			pursuer.stand_down()
		hazards.clear()
		director.reset()
		for enemy in enemies:
			enemy.stand_down()
	_combat_active = active
	hud.combat_active = active

func reset_targets() -> void:
	projectiles.clear()
	hazards.clear()
	director.reset()
	_clear_left = -1.0
	fx.audio.stop_warnings()
	if arena != null:
		if wave_spawner != null:
			wave_spawner.stop()
		return
	for enemy in targets:
		enemy.reset()
		enemy.reset_physics_interpolation()

func _input(event: InputEvent) -> void:
	if menu.visible and menu.binding != "":
		menu.rebind(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		if menu.results_open():
			menu.back_to_display()
		elif menu.visible:
			close_settings()
		elif at_home:
			if home.choosing_mode:
				home.show_main()
		else:
			open_settings()
		get_viewport().set_input_as_handled()
		return
	if at_home or menu.visible:
		return
	if screen.is_open():
		if event is InputEventKey:
			screen.key(event)
			if controls.event_code(event) == controls.bindings["Reset"] and event.pressed and not event.echo:
				reset_requested = true
		return
	if event is InputEventMouseMotion:
		cam.look(event.screen_relative, tune)
		return
	match controls.sample(event):
		"Reset": reset_requested = true
		"Diagnostics": hud.diagnostics = not hud.diagnostics

func close_trial() -> void:
	if not trial:
		return
	trial.close()
	trial = null
	hud.trial = null
	player.hook.swing_points = course.swing_points

func reset() -> void:
	reset_requested = false
	_choice = 0
	_retry = Transform3D.IDENTITY
	hud.peak_speed = 0.0
	_snap_delay = 0.0
	_preview_delay = 0.0
	controls.clear()
	player.reset()
	var use_arena := menu.practice_mode == Pause.PracticeMode.ARENA
	if use_arena:
		close_trial()
	_attach_world(use_arena)
	if menu.practice_mode == Pause.PracticeMode.TRAVERSAL:
		if not trial:
			trial = Trial.new()
			trial.route.paving = course.paving
			trial.build(self)
		trial.show_ghost = menu.show_ghost
		trial.reset()
		player.hook.swing_points = trial.route.sockets
		player.position = Trial.Route.START + Vector3.UP * .02
		player.reset_physics_interpolation()
	elif use_arena:
		var spawn_tf := arena.spawn_transform()
		player.position = spawn_tf.origin
		player.reset_physics_interpolation()
	else:
		close_trial()
	hud.trial = trial
	hud.clear_tech()
	if arena == null:
		course.update_sky(player.position.y)
	else:
		apply_settings()
	reset_view()
	weapon.reset()
	model.equip(false)
	for pad in pads:
		pad.set_occupied(false)
	model.stride = 0.0
	pose_local(0.0, false)
	model.reset_physics_interpolation()
	cam.reset_physics_interpolation()
	fx.clear()
	configure_practice(true)
	player.health = player.max_health
	player.protection = 0.5
	hud.hurt = 0.0
	update_mouse()

func reset_view() -> void:
	cam.reset(player.position)
	if arena != null:
		cam.yaw = 0.0
		cam.pitch = deg_to_rad(-4.0)
		cam.place()
	elif not trial and not course.benchmark_runway:
		cam.pitch = deg_to_rad(-1.0)
		cam.place()

func hurt(victim: Walker, amount: int, source := "") -> void:
	if victim == player and not trial and menu.immortal:
		return
	var protection := 0.45 if uses_legacy() else active_difficulty.player_protection
	var before := victim.health
	if not victim.take_damage(amount, protection) or victim != player:
		return
	hud.hurt = 0.24
	model.flinch()
	fx.audio.play("hurt", -10, &"Enemies")
	if run:
		run.on_hurt(before - victim.health, source)
	elif victim.health == 0:
		reset_requested = true

func _physics_process(dt: float) -> void:
	if at_home and stage and not menu.visible:
		stage.settle()
	if at_home or menu.visible:
		return
	if reset_requested:
		reset()
	if trial and trial.finished:
		return
	var cmd := controls.snapshot()
	cmd.choice = _choice
	_choice = 0
	step_local(cmd, dt)

# Live input and the scripted practice routes use the same fixed-step driver.
# Prepare the capsule and camera together before capturing the pre-move aim.
func step_local(cmd: Command, dt: float) -> void:
	simulation_tick += 1
	local_sequence += 1
	cmd.tick = simulation_tick
	cmd.sequence = local_sequence
	if run and run.halted():
		run.advance_halted(cmd)
		return
	cmd.yaw = cam.yaw
	var was_low := player.low
	player.prepare_posture(cmd, dt)
	if player.low != was_low:
		cam.fit_posture(player, tune, 0.0)
	cmd.view = Transform3D(cam.aim, cam.global_position)
	if arena == null and not trial and menu.instant_respawn:
		for enemy: Target in [drone, pursuer]:
			if enemy and enemy.hp == 0:
				enemy.reset()
				enemy.reset_physics_interpolation()
	if arena == null and not trial and not enemies.is_empty() and enemies.all(func(enemy: Enemy) -> bool: return enemy.hp == 0):
		# A short beat after the last kill, then the squad returns.
		if _clear_left < 0.0:
			_clear_left = 0.0 if menu.instant_respawn else CLEAR_BEAT
		_clear_left -= dt
		if _clear_left <= 0.0:
			reset_targets()
	if trial:
		trial.begin_step(cmd, model)
	hud.hurt = maxf(0.0, hud.hurt - dt)
	for body in players:
		body.protection = maxf(0, body.protection - dt)
	fx.tick(dt)
	var before := player.velocity.slide(Vector3.UP).length()
	var diving := player.diving
	if run:
		run.before_move()
	player.step(cmd, motion, tune, dt)
	if trial and player.position.y < Trial.Route.START.y - 28.0 and not player.hook.active:
		reset()
		return
	hud.track_tech(before, dt)
	if run:
		run.after_move(diving, dt)
	_preview_delay = maxf(0.0, _preview_delay - dt)
	if player.hook.preview_acquired and _preview_delay <= 0.0:
		fx.audio.play("anchor", -32, &"Movement", 1.35)
		_preview_delay = 0.45
	if player.hook.launched:
		fx.audio.play("hook")
	if (player.dash_started and not player.dash_grounded) or (player.mantling and cmd.hook) or player.hook.missed:
		controls.cancel_hook()
	if player.hover_ended or player.is_on_floor() or player.diving or player.mantling:
		controls.cancel_hover()
	if arena == null:
		if not trial and player.is_on_floor():
			_retry = course.retry_at(player.position, _retry)
		# Keep deep grapples available on the outer island routes.
		var quick := course.near_course(player.position) and _retry != Transform3D.IDENTITY
		var fall_limit := Course.RETRY_HEIGHT if quick else Course.RESET_HEIGHT
		if player.position.y < fall_limit and not player.hook.deployed:
			player.reset()
			if quick:
				player.position = _retry.origin
				player.reset_physics_interpolation()
			else:
				_retry = Transform3D.IDENTITY
			hud.clear_tech()
			controls.clear()
			weapon.clear_requests()
			# Discard inputs from the fall and snap the view to the exercise.
			var neutral := Command.new()
			neutral.tick = cmd.tick
			neutral.sequence = cmd.sequence
			cmd = neutral
			reset_view()
			if quick:
				cam.yaw = _retry.basis.get_euler().y
				cam.place()
			pose_local(0.0, false)
			model.reset_physics_interpolation()
			cam.reset_physics_interpolation()
			player.protection = 1.0
		course.update_sky(player.position.y, quick and not player.hook.deployed)
	update_equipment(cmd, dt)
	present_movement(cmd, dt)
	if trial and trial.advance(model, dt):
		if trial.finished:
			fx.audio.clear()
		fx.audio.play("slingshot" if trial.finished else "anchor", -17, &"Movement", 1.12)
	fx.advance_tracers(dt, cam.global_position)
	fire_weapon(cmd, dt)
	hud.track_hover(dt)
	if arena != null:
		arena.contacts(player.position, hunter_feet(), model.sole_center(0), model.sole_center(1))
	else:
		course.contacts(player.position, hunter_feet(), model.sole_center(0), model.sole_center(1))
	if trial:
		return
	update_combat()
	if _combat_active:
		director.tick(dt)
		if wave_spawner != null:
			wave_spawner.tick(dt, players, fx)
	for enemy in targets:
		if not enemy.is_inside_tree():
			continue
		enemy.tick(dt, players, tune, fx, not _combat_active)
		if enemy.kind == Target.Kind.PLATE:
			enemy.fade_plate(cam, player.chest())
	if _combat_active:
		hazards.tick(dt, players)
	projectiles.tick(dt, players)
	if run:
		run.after_combat(dt)
	for bolt in projectiles.bolts:
		if bolt.ttl <= 0:
			continue
		var offset := player.chest() - bolt.position
		var along := offset.dot(bolt.velocity)
		if along <= 0 and along > -dt * bolt.velocity.length_squared() and offset.length_squared() < 12:
			fx.audio.crossfire(bolt.position)

func present_movement(cmd: Command, dt: float) -> void:
	if player.hook.released:
		var gain := player.hook.speed_after - player.hook.speed_before
		var maximum := player.hook.speed_before * tune.release_bonus
		var fraction := clampf(gain / maxf(maximum, 0.001), 0.0, 1.0)
		fx.audio.play("release", -15, &"Movement", 1.0 + .22 * fraction)
		if player.hook.timed_release:
			fx.audio.play("slingshot", -17)
			fx.burst(player.cable_mount(), -player.velocity.normalized() * 1.6,
				Kit.GOLD, 6 + roundi(6 * fraction), true)
		if hud.diagnostics:
			print("Release speed %.3f -> %.3f m/s" % [player.hook.speed_before, player.hook.speed_after])
	if player.hook.attached:
		fx.audio.spatial("anchor", player.hook.point, -12, &"Movement")
	_snap_delay = maxf(0.0, _snap_delay - dt)
	if player.hook.snapped_taut:
		model.snap_cable()
		if _snap_delay <= 0.0:
			_snap_delay = 0.16
			fx.audio.play("tight")
	var grounded := player.is_on_floor()
	var hover_thrust := lerpf(0.30, 0.78, player.hover_charge) if player.hovering else 0.0
	fx.audio.motion(player.velocity.length(), player.hook.taut, player.hook.boost_power,
		player.pump_strength, player.diving, player.sliding and grounded, dt, hover_thrust)
	if player.slide_gain > 0.0:
		var transfer := clampf(player.slide_gain / maxf(motion.dive_bonus_limit, .001), 0.0, 1.0)
		fx.audio.play("dive_slide", -21 + 11 * transfer, &"Movement", 1.12 - .28 * transfer)
		fx.dust.dive_slide(player, transfer)
	elif player.landing_speed > 1.5:
		var force := smoothstep(2, 32, player.landing_speed)
		fx.audio.play("land", -22 + force * 12, &"Movement", 1.12 - force * .32)
	if player.dash_started:
		fx.audio.play("boost", -15.0, &"Movement", 1.0 + 0.16 * player.dash_climb)
		var exhaust := (-player.dash_direction + Vector3.DOWN * (0.65 * player.dash_climb)).normalized()
		fx.burst(player.chest(), exhaust, Color("70edf6"), 12)
	elif player.jump_number == Walker.Jump.WALL:
		var pitch := 1.0
		if player.skim_gain > 0.0:
			pitch = 1.14 + .09 * smoothstep(0.0, 2.0, player.skim_gain)
		fx.audio.play("walljump", -15, &"Movement", pitch)
		if player.skim_gain > 0.0:
			var start := player.global_position - player.get_position_delta() + Vector3.UP * .45
			var hit := Kit.ray(player.get_world_3d().direct_space_state, start, start - player.push_normal * .75, 1)
			if not hit.is_empty() and player.push_normal.dot(hit.normal) > .95:
				fx.dust.scuff(hit.position, hit.normal, player.velocity, 6)
	elif player.jump_number != Walker.Jump.NONE:
		fx.audio.play("jump", -15)
	if player.hover_started:
		fx.audio.play("release", -20, &"Movement", 1.28)
	elif player.hover_ended and player.hover_charge <= 0.0:
		fx.audio.play("release", -18, &"Movement", 0.72)
	cam.follow(player, cmd.zoom, tune, dt)
	var stride := model.stride
	pose_local(dt, weapon.wants_fire(cmd), cmd.zoom)
	var foot := floori(model.stride / PI)
	var step := (grounded and not player.low and player.landing_speed <= 1.5
		and floori(stride / PI) != foot and player.velocity.length() > 1)
	if step:
		fx.audio.play("step", -18 if player.sprinting else -23)
	var contact := model.sole_center(foot) if step else player.global_position
	fx.dust.contact(player, contact, player.sliding, step and not cmd.walk, dt)
	var descent := -player.get_position_delta().y if player.wall_distance > 0.0 else 0.0
	if descent > 0.0:
		fx.dust.scrape(model.wall_sole(), player.kick_normal, descent)

func pose_local(dt: float, firing: bool, zooming := false) -> void:
	model.fade_near_camera(cam.position.distance_to(player.chest()))
	model.pose(player, cam.yaw, cam.global_basis, dt, firing, zooming)

func update_equipment(cmd: Command, dt: float) -> void:
	var entered_pad := -1
	for pad in pads:
		var over := player.is_on_floor() and pad.contains(player.position)
		if over and not pad.occupied:
			entered_pad = pad.kind
		pad.set_occupied(over)
	weapon.advance_action(cmd, entered_pad, dt)
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	for cue in weapon.cues:
		match cue:
			Weapon.Cue.EQUIP:
				model.equip(shotgun)
				fx.audio.play("equip", -15, &"Weapons")
			Weapon.Cue.MAG_OUT: fx.audio.play("magout", -15, &"Weapons")
			Weapon.Cue.MAG_IN: fx.audio.play("magin", -14, &"Weapons")
			Weapon.Cue.BOLT: fx.audio.play("action", -16, &"Weapons")
			Weapon.Cue.SHELL: fx.audio.play("shell", -14, &"Weapons")
			Weapon.Cue.LEVER_OPEN: fx.audio.play("lever", -13, &"Weapons")
			Weapon.Cue.LEVER_CLOSE: fx.audio.play("chamber", -12, &"Weapons")
	model.loading.sample(weapon.reload_time, weapon.loading_duration, shotgun)
	if shotgun:
		model.cycle_lever(weapon.lever_progress)

func fire_weapon(cmd: Command, dt: float) -> void:
	var view := Transform3D(cam.aim, cam.global_position)
	if run:
		run.before_shot()
	var shot := weapon.tick(dt, cmd, player.entity_id, cam.eye, view, model.muzzle(),
		get_world_3d().direct_space_state, tune)
	if not shot:
		return
	weapon.apply_damage(shot)
	if not shot.hits.is_empty():
		var dealt := 0
		var kills := 0
		for victim: Target in shot.hits:
			var total := shot.hits[victim]
			dealt += total.amount
			if total.lethal:
				kills += 1
		var refund := minf(motion.hover_damage_cap, dealt * motion.hover_damage_rate) + kills * motion.hover_kill_bonus
		player.add_hover_charge(refund)
		if run:
			run.after_shot(shot)
	shot_fired.emit(shot)
	present_shot(shot)

func present_shot(shot: Weapon.Shot) -> void:
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	fx.audio.fire(shotgun, not shot.hits.is_empty(), weapon.weak, weapon.lethal, weapon.ammo == 0)
	model.fire(shot.barrel_clear)
	cam.apply_recoil(shotgun)
	for victim: Target in shot.hits:
		var total := shot.hits[victim]
		victim.present_hit(total.weak, total.lethal, fx)
	# Bring the visual round onto its sight ray before it clears a ledge.
	var tracer_depth := (cam.global_position - cam.eye).dot(cam.aim.z) + 2.0
	var heard_surface := false
	for i in shot.impacts.size():
		var impact := shot.impacts[i]
		var depth := (cam.global_position - impact.point).dot(cam.aim.z)
		var fraction := tracer_depth / depth if depth > tracer_depth else 1.0
		fx.trace(impact.origin, impact.point, cam.global_position, fraction, i, shotgun)
		if impact.victim:
			var color := Kit.CYAN if impact.zone == Weapon.Zone.ARMOR else Kit.CORAL
			fx.burst(impact.point, impact.normal, Kit.GOLD if impact.weak else color, 3 if shotgun else 10, true)
		elif impact.hit:
			if not heard_surface:
				heard_surface = true
				var direction := impact.origin.direction_to(impact.point)
				fx.audio.surface(impact.point, absf(direction.dot(impact.normal)) < .42)
			fx.burst(impact.point, impact.normal, Kit.WHITE, 1 if shotgun else 4, true)
