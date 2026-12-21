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
var trial: Trial

signal shot_fired(shot: Weapon.Shot)

enum RunState { RUNNING, VICTORY }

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
var at_home := false
var menu := Pause.new()
var targets: Array[Target] = []
var pursuer: Target
var drone: Target
var free_practice := false
var combat_elapsed := 0.0
var elapsed := 0.0
var run_state := RunState.RUNNING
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
	pads = [WeaponPad.new(Weapon.Kind.CARBINE, model.carbine), WeaponPad.new(Weapon.Kind.SHOTGUN, model.shotgun)]
	for pad in pads:
		add_child(pad)
	add_child(cam)
	cam.make_current()
	add_child(fx)
	fx.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(projectiles)
	add_target(Target.Kind.PLATE, Vector3(-5, 4, -9) if course.benchmark_runway else Vector3(-16, 0, -51))
	add_target(Target.Kind.PLATE, Vector3(6, 4, -10) if course.benchmark_runway else Vector3(11, 0, -51))
	add_target(Target.Kind.PLATE, Vector3(-8, 0, -37) if course.benchmark_runway else Vector3(-11, 0, -51))
	drone = add_target(Target.Kind.DRONE, course.combat_offset + Vector3(0, 5.2, -58))
	pursuer = add_target(Target.Kind.PURSUER, course.combat_offset + Vector3(0, 0.01, -84))
	pursuer.arena_front = Course.ARENA_FRONT + course.combat_offset.z
	pursuer.obstacles = course.chase_obstacles
	pursuer.defeated.connect(finish)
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
		add_target(Target.Kind.PLATE, at)
	projectiles.incoming.connect(hurt)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	hud.player = player
	hud.pursuer = pursuer
	hud.camera = cam
	hud.weapon = weapon
	hud.controls = controls
	hud.motion = motion
	overlay.add_child(hud)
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
	home.resized.connect(frame_title)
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
	fx.clear()
	reset_targets()
	player.reset()
	player.position = Vector3(6.5, 4.01, -.65)
	player.reset_physics_interpolation()
	model.equip(false)
	model.fade_near_camera(5.0)
	model.pose(player, .95, Basis(Vector3.UP, .95), 0.0, false)
	model.reset_physics_interpolation()
	course.update_sky(player.position.y)
	course.contacts(player.position, pursuer.position, model.sole_center(0), model.sole_center(1))
	frame_title()

func frame_title() -> void:
	if not at_home or home.size.y <= 0:
		return
	# Keep the Wanderer to the right of the menu as the window changes shape.
	var offset := .72 * home.size.aspect()
	cam.fov = 44.0
	cam.rotation = Vector3(.035, .41, 0)
	cam.position = player.position + Vector3.UP + Basis(Vector3.UP, .41) * Vector3(-offset, 0, 3.25)
	cam.reset_physics_interpolation()

func start_practice(index: int) -> void:
	menu.select_mode(index)
	menu.save()
	at_home = false
	home.hide()
	reset()
	cam.update_fov(tune)
	hud.show()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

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

func range_plate(at: Vector3, rate := 0.0) -> void:
	var plate := add_target(Target.Kind.PLATE, at)
	plate.plate_yaw = -PI / 2
	plate.traverse_rate = rate

func add_target(role: Target.Kind, at: Vector3) -> Target:
	var enemy := Target.new()
	enemy.entity_id = _next_entity_id
	_next_entity_id += 1
	add_child(enemy)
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
	course.slide_sign.text = controls.label("Slide") + "    /    SLIDE"
	if not automated:
		menu.apply_audio()
	Engine.max_fps = menu.LIMITS[menu.frame_limit]
	apply_window_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if menu.vsync else DisplayServer.VSYNC_DISABLED)
	get_viewport().scaling_3d_scale = menu.render_scale
	course.sun.shadow_enabled = menu.quality >= 1
	course.atmosphere.glow_enabled = menu.quality >= 1
	course.atmosphere.fog_enabled = menu.quality >= 1
	course.atmosphere.ssao_enabled = menu.quality >= 1
	course.motes.emitting = menu.quality >= 1
	course.atmosphere.volumetric_fog_enabled = false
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
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if (free_practice != (menu.practice_mode == Pause.PracticeMode.FREE)
			or (trial != null) != (menu.practice_mode == Pause.PracticeMode.TRAVERSAL)):
		reset()
	elif trial:
		trial.show_ghost = menu.show_ghost
	elif free_practice:
		configure_practice()

func configure_practice(restart := false) -> void:
	hud.free_practice = free_practice
	hud.invulnerable = free_practice and menu.immortal
	weapon.unlimited = free_practice and menu.unlimited
	player.hover_unlimited = free_practice and menu.unlimited_hover
	var hp := menu.practice_hp if free_practice else tune.pursuer_health
	var drone_hp := menu.drone_hp if free_practice else tune.drone_health
	restart = restart or menu.reset_targets or hp != pursuer.maximum or drone_hp != drone.maximum
	menu.reset_targets = false
	pursuer.maximum = hp
	drone.maximum = drone_hp
	if restart:
		reset_targets()
	update_combat()

func update_combat() -> void:
	# Enter the fight at the cyan edge, including a pass above the deck.
	var depth := pursuer.arena_front - player.position.z
	var inside := depth >= 0.0 and depth <= Course.ARENA_DEPTH and absf(player.position.x) <= Course.ARENA_WIDTH * .5
	var enabled := not trial and (not free_practice or menu.enemy_attacks)
	var active := enabled and (course.benchmark_runway or inside) and run_state == RunState.RUNNING
	if _combat_active and not active:
		projectiles.clear()
		fx.audio.warning.stop()
		drone.cancel_warning()
		pursuer.stand_down()
	_combat_active = active
	hud.attacks_enabled = enabled
	hud.combat_active = active

func reset_targets() -> void:
	projectiles.clear()
	fx.audio.warning.stop()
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
	_retry = Transform3D.IDENTITY
	hud.peak_speed = 0.0
	free_practice = menu.practice_mode == Pause.PracticeMode.FREE
	_snap_delay = 0.0
	_preview_delay = 0.0
	controls.clear()
	player.reset()
	if menu.practice_mode == Pause.PracticeMode.TRAVERSAL:
		if not trial:
			trial = Trial.new()
			trial.build(self)
		trial.show_ghost = menu.show_ghost
		trial.reset()
		player.hook.swing_points = trial.route.sockets
		player.position = Trial.Route.START + Vector3.UP * .02
		player.reset_physics_interpolation()
	else:
		close_trial()
	hud.trial = trial
	hud.clear_tech()
	course.update_sky(player.position.y)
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
	run_state = RunState.RUNNING
	configure_practice(true)
	elapsed = 0.0
	combat_elapsed = 0.0
	player.health = 100
	player.protection = 0.5
	hud.hurt = 0.0
	update_clock()

func reset_view() -> void:
	cam.reset(player.position)
	if not trial and not course.benchmark_runway:
		cam.pitch = deg_to_rad(-1.0)
		cam.place()

func hurt(victim: Walker, amount: int) -> void:
	if run_state == RunState.VICTORY or (victim == player and (free_practice or automated) and menu.immortal):
		return
	if not victim.take_damage(amount) or victim != player:
		return
	hud.hurt = 0.24
	model.flinch()
	fx.audio.play("hurt", -10, &"Enemies")
	if victim.health == 0:
		reset_requested = true

func update_clock() -> void:
	hud.time = elapsed
	hud.combat_time = combat_elapsed
	hud.victory = run_state == RunState.VICTORY

func finish() -> void:
	if free_practice or trial:
		return
	run_state = RunState.VICTORY
	update_combat()

func _physics_process(dt: float) -> void:
	if at_home or menu.visible:
		return
	if reset_requested:
		reset()
	if trial and trial.finished:
		return
	step_local(controls.snapshot(), dt)

# Live input and the scripted practice routes use the same fixed-step driver.
# Prepare the capsule and camera together before capturing the pre-move aim.
func step_local(cmd: Command, dt: float) -> void:
	simulation_tick += 1
	local_sequence += 1
	cmd.tick = simulation_tick
	cmd.sequence = local_sequence
	cmd.yaw = cam.yaw
	var was_low := player.low
	player.prepare_posture(cmd, dt)
	if player.low != was_low:
		cam.fit_posture(player, tune, 0.0)
	cmd.view = Transform3D(cam.aim, cam.global_position)
	if free_practice and menu.instant_respawn:
		for enemy: Target in [drone, pursuer]:
			if enemy.hp == 0:
				enemy.reset()
				enemy.reset_physics_interpolation()
	if trial:
		trial.begin_step(cmd, model)
	var timed := not trial and not free_practice and run_state == RunState.RUNNING
	if timed:
		elapsed += dt
	hud.hurt = maxf(0.0, hud.hurt - dt)
	for body in players:
		body.protection = maxf(0, body.protection - dt)
	fx.tick(dt)
	var before := player.velocity.slide(Vector3.UP).length()
	player.step(cmd, motion, tune, dt)
	if trial and player.position.y < Trial.Route.START.y - 28.0 and not player.hook.active:
		reset()
		return
	hud.track_tech(before, dt)
	_preview_delay = maxf(0.0, _preview_delay - dt)
	if player.hook.preview_acquired and _preview_delay <= 0.0:
		fx.audio.play("anchor", -32, &"Movement", 1.35)
		_preview_delay = 0.45
	if player.hook.launched:
		fx.audio.play("hook")
	if player.dash_started or (player.mantling and cmd.hook) or player.hook.missed:
		controls.cancel_hook()
	if player.hover_ended or player.is_on_floor() or player.diving or player.mantling:
		controls.cancel_hover()
	if not trial and player.is_on_floor():
		_retry = course.retry_at(player.position, _retry)
	# Keep deep grapples available on the outer island routes.
	var nearby := player.position.x > -84 and player.position.x < 52 and player.position.z < 16
	var quick := nearby and _retry != Transform3D.IDENTITY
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
	if trial:
		return
	update_combat()
	for enemy in targets:
		enemy.tick(dt, players, tune, fx, not _combat_active)
		if enemy.kind == Target.Kind.PLATE:
			enemy.fade_plate(cam, player.chest())
	projectiles.tick(dt)
	if timed and _combat_active and pursuer.awake:
		combat_elapsed += dt
	for bolt in projectiles.bolts:
		if bolt.ttl <= 0:
			continue
		var offset := player.chest() - bolt.position
		var along := offset.dot(bolt.velocity)
		if along <= 0 and along > -dt * bolt.velocity.length_squared() and offset.length_squared() < 12:
			fx.audio.crossfire(bolt.position)
	update_clock()
	course.contacts(player.position, pursuer.position if pursuer.visible else Vector3.DOWN * 100,
		model.sole_center(0), model.sole_center(1))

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
	if player.roll_started:
		fx.audio.play("roll")
	elif player.roll_cancelled:
		fx.audio.play("step", -13, &"Movement", .75)
	elif player.vault == Walker.Vault.SLIDE:
		fx.audio.play("land", -16, &"Movement", 1.28)
	if player.roll_cancelled or player.vault != Walker.Vault.NONE:
		var deck := player.get_floor_normal() if grounded else Vector3.UP
		var lip := player.global_position - player.get_position_delta()
		fx.dust.scuff(lip, deck, player.velocity, 7 if player.vault == Walker.Vault.SLIDE else 4)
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
		fx.audio.play("jump", -15, &"Movement", 1.18 if player.vault == Walker.Vault.HOP else 1.0)
	if player.hover_started:
		fx.audio.play("release", -20, &"Movement", 1.28)
	elif player.hover_ended and player.hover_charge <= 0.0:
		fx.audio.play("release", -18, &"Movement", 0.72)
	cam.follow(player, cmd.zoom, tune, dt)
	var stride := model.stride
	pose_local(dt, weapon.wants_fire(cmd), cmd.zoom)
	var foot := floori(model.stride / PI)
	var step := (grounded and not player.rolling and not player.low and player.landing_speed <= 1.5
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
