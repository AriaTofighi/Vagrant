extends Node3D

const Kit = preload("res://art/kit.gd")
const Course = preload("res://course.gd")
const Walker = preload("res://player/walker.gd")
const Chase = preload("res://player/chase_camera.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Controls = preload("res://player/controls.gd")
const Command = preload("res://player/command.gd")
const Setup = preload("res://tuning/setup.gd")
const Defaults = preload("res://tuning/practice.tres")
const Target = preload("res://combat/target.gd")
const Weapon = preload("res://combat/weapon.gd")
const WeaponPad = preload("res://art/weapon_pad.gd")
const Effects = preload("res://combat/effects.gd")
const Volley = preload("res://combat/volley.gd")
const Hud = preload("res://ui/hud.gd")
const Pause = preload("res://ui/pause.gd")

var tune: Setup = Defaults.duplicate()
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
var menu := Pause.new()
var targets: Array[Target] = []
var pursuer: Target
var elapsed := 0.0
var lap := -1.0
# IDs belong to this world and survive a course reset or benchmark detour.
var _next_entity_id := 1
var simulation_tick := 0
var local_sequence := 0
var reset_requested := false
var toggle_view_requested := false
var last_size := -1
var automated := false
var _snap_delay := 0.0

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
	add_target(Target.Kind.PLATE, Vector3(-5, 4, -9))
	add_target(Target.Kind.PLATE, Vector3(6, 4, -10))
	add_target(Target.Kind.PLATE, Vector3(-8, 0, -37))
	add_target(Target.Kind.DRONE, Vector3(0, 5.2, -58))
	pursuer = add_target(Target.Kind.PURSUER, Vector3(0, 0.01, -84))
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
	projectiles.incoming.connect(hurt)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	hud.player = player
	hud.pursuer = pursuer
	hud.camera = cam
	hud.weapon = weapon
	hud.controls = controls
	overlay.add_child(hud)
	overlay.add_child(menu)
	menu.build(tune, controls)
	menu.resume.connect(set_paused.bind(false))
	Input.use_accumulated_input = false
	get_window().min_size = Vector2i(900, 580)
	if not automated:
		apply_settings()
		fx.audio.start_background()
	reset()
	if not automated:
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
	if not automated:
		menu.apply_audio()
	hud.preset = "Flow" if menu.preset == 0 else "Grip"
	hud.freestyle = tune.freestyle
	hud.invulnerable = menu.immortal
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
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		set_paused(true)
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and menu.visible:
		menu.save()

func set_paused(paused: bool) -> void:
	controls.clear()
	get_tree().paused = paused
	menu.visible = paused
	hud.visible = not paused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
	if not paused:
		menu.save()
		apply_settings()

func _input(event: InputEvent) -> void:
	if menu.visible and menu.binding != "":
		menu.rebind(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		if menu.results_open():
			menu.back_to_display()
		else:
			set_paused(not menu.visible)
		get_viewport().set_input_as_handled()
		return
	if menu.visible:
		return
	if event is InputEventMouseMotion:
		cam.look(event.screen_relative, tune)
		if cam.first_person:
			model.place_view_weapon(cam.global_transform)
		return
	match controls.sample(event):
		"Reset": reset_requested = true
		"Diagnostics": hud.diagnostics = not hud.diagnostics
		"Toggle view": toggle_view_requested = not toggle_view_requested

func reset() -> void:
	reset_requested = false
	_snap_delay = 0.0
	controls.clear()
	player.reset()
	course.update_sky(player.position.y)
	cam.reset(player.position)
	weapon.reset()
	model.equip(false)
	for pad in pads:
		pad.set_occupied(false)
	model.stride = 0.0
	pose_local(0.0, false)
	fx.clear()
	projectiles.clear()
	for enemy in targets:
		enemy.reset()
	elapsed = 0.0
	lap = -1.0
	player.health = 100
	player.protection = 0.5
	hud.hurt = 0.0
	update_clock()

func hurt(victim: Walker, amount: int) -> void:
	if lap >= 0 or (victim == player and menu.immortal):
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
	hud.lap = lap

func finish() -> void:
	lap = elapsed
	projectiles.clear()

func _physics_process(dt: float) -> void:
	if menu.visible:
		return
	if reset_requested:
		reset()
	if toggle_view_requested:
		toggle_view_requested = false
		cam.first_person = not cam.first_person
		cam.place()
	step_local(controls.snapshot(), dt)

# Live input and the scripted practice routes use the same fixed-step driver.
# Capture pre-move aim once. Replaying movement only calls Walker.step().
func step_local(cmd: Command, dt: float) -> void:
	simulation_tick += 1
	local_sequence += 1
	cmd.tick = simulation_tick
	cmd.sequence = local_sequence
	cmd.yaw = cam.yaw
	cmd.view = Transform3D(cam.aim, cam.global_position)
	if lap < 0:
		elapsed += dt
	hud.hurt = maxf(0.0, hud.hurt - dt)
	for body in players:
		body.protection = maxf(0, body.protection - dt)
	fx.tick(dt)
	var tethered := player.hook.active
	var taut := player.hook.taut
	player.step(cmd, menu.motion, tune, dt)
	if player.position.y < Course.RESET_HEIGHT and not player.hook.active:
		player.reset()
		cam.reset(player.position)
		player.protection = 1.0
		tethered = false
	course.update_sky(player.position.y)
	update_equipment(cmd, dt)
	present_movement(cmd, dt, tethered, taut)
	fx.advance_tracers(dt, cam.global_position)
	fire_weapon(cmd, dt)
	for enemy in targets:
		enemy.tick(dt, players, tune, fx, lap >= 0)
	projectiles.tick(dt)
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

func present_movement(cmd: Command, dt: float, tethered: bool, taut: bool) -> void:
	var attached := player.hook.active and (not tethered or cmd.hook_pressed)
	if tethered and (not player.hook.active or attached):
		fx.audio.play("release")
		if hud.diagnostics:
			print("Release speed %.3f -> %.3f m/s" % [player.hook.speed_before, player.hook.speed_after])
	if attached:
		fx.audio.play("hook")
		fx.audio.spatial("anchor", player.hook.point, -12, &"Movement")
	_snap_delay = maxf(0.0, _snap_delay - dt)
	if player.hook.taut and (attached or not taut) and _snap_delay <= 0.0:
		_snap_delay = 0.16
		fx.audio.play("tight")
		model.snap_cable()
	var grounded := player.is_on_floor()
	fx.audio.motion(player.velocity.length(), player.hook.taut, dt)
	if player.landing_speed > 1.5:
		var force := smoothstep(2, 32, player.landing_speed)
		fx.audio.play("land", -22 + force * 12, &"Movement", 1.12 - force * .32)
	if player.roll_started:
		fx.audio.play("roll")
	if player.dash_started:
		fx.audio.play("boost")
		fx.burst(player.chest(), -player.dash_direction, Color("70edf6"), 12)
	elif player.jump_number != Walker.Jump.NONE:
		fx.audio.play("walljump" if player.jump_number == Walker.Jump.WALL else "jump")
	cam.follow(player.position, player.velocity, player.hook.taut,
		controls.held.has("Zoom"), tune, dt)
	var stride := model.stride
	pose_local(dt, cmd.fire)
	if grounded and player.roll_time <= 0 and player.landing_speed <= 1.5:
		if floori(stride / PI) != floori(model.stride / PI) and player.velocity.length() > 1:
			fx.audio.play("step", -18 if player.sprinting else -23)

func pose_local(dt: float, firing: bool) -> void:
	model.visible = cam.first_person or cam.position.distance_to(player.chest()) > 1.12
	model.pose(player, cam.yaw, cam.global_transform, dt, firing, cam.first_person, controls.held.has("Zoom"))

func update_equipment(cmd: Command, dt: float) -> void:
	for pad in pads:
		var over := pad.contains(player.position)
		pad.set_occupied(over)
		if over and player.is_on_floor() and weapon.kind != pad.kind:
			weapon.equip(pad.kind)
			model.equip(pad.kind == Weapon.Kind.SHOTGUN)
			fx.audio.play("equip", -15, &"Weapons")
	var before := weapon.ammo
	var progress := weapon.reload_progress
	weapon.advance_reload(cmd, dt)
	if weapon.ammo > before:
		fx.audio.play("shell" if weapon.kind == Weapon.Kind.SHOTGUN else "magin", -14, &"Weapons")
	elif weapon.kind == Weapon.Kind.CARBINE and progress < .24 and weapon.reload_progress >= .24:
		fx.audio.play("magout", -15, &"Weapons")
	elif weapon.kind == Weapon.Kind.CARBINE and progress < .86 and weapon.reload_progress >= .86:
		fx.audio.play("action", -16, &"Weapons")
	model.loading.sample(weapon.reload_time, weapon.loading_duration, weapon.kind == Weapon.Kind.SHOTGUN)
	if weapon.kind == Weapon.Kind.SHOTGUN:
		var elapsed_cycle := Weapon.CYCLE - weapon.cooldown
		var duration := Weapon.CYCLE
		if weapon.finishing:
			duration = Weapon.FINISH_TIME
			elapsed_cycle = duration - (weapon.reload_duration - weapon.reload_time)
		model.cycle_lever(elapsed_cycle / duration)
		# Start the travel sounds before the bolt reaches each stop.
		var opening := duration * Wanderer.BOLT_OPEN - .11
		var closing := duration * Wanderer.BOLT_CLOSED - .09
		if elapsed_cycle >= opening and elapsed_cycle - dt < opening:
			fx.audio.play("lever", -13, &"Weapons")
		if elapsed_cycle >= closing and elapsed_cycle - dt < closing:
			fx.audio.play("chamber", -12, &"Weapons")

func fire_weapon(cmd: Command, dt: float) -> void:
	var view := Transform3D(cam.aim, cam.global_position)
	var shot := weapon.tick(dt, cmd, player.entity_id, cam.eye, view, model.muzzle(),
		get_world_3d().direct_space_state, tune)
	if not shot:
		return
	weapon.apply_damage(shot)
	present_shot(shot)

func present_shot(shot: Weapon.Shot) -> void:
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	fx.audio.fire(shotgun, not shot.hits.is_empty(), weapon.weak, weapon.lethal, weapon.ammo == 0)
	model.fire(shot.barrel_clear, cam.first_person)
	var pitch := deg_to_rad(tune.recoil * (3.0 if shotgun else 1.0))
	cam.recoil = minf(pitch * 2.0, cam.recoil + pitch)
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
		fx.trace(impact.origin, impact.point, cam.global_position, fraction, i, shotgun, cam.first_person)
		if impact.victim:
			fx.burst(impact.point, impact.normal, Kit.GOLD if impact.weak else Kit.CORAL, 3 if shotgun else 10, true)
		elif impact.hit:
			if not heard_surface:
				heard_surface = true
				var direction := impact.origin.direction_to(impact.point)
				fx.audio.surface(impact.point, absf(direction.dot(impact.normal)) < .42)
			fx.burst(impact.point, impact.normal, Kit.WHITE, 1 if shotgun else 4, true)
