extends SceneTree

# Rendered showcase recorder for Grounded Wave Arena mode.
# Drives fixed 120 Hz step_local() strictly inside _physics_process() so
# CharacterBody3D.move_and_slide() uses the exact 1/120 s physics delta!
# Captures 220 frames (11.0 s @ 20 FPS, 6 ticks per frame) + 4 PNG keyframes.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const DT := 1.0 / 120.0
const TICKS_PER_FRAME := 6
const TOTAL_FRAMES := 220
const OUT_DIR := "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/eef42558-9b54-4fd4-99a5-ab74ee951d00/scratch/wave_demo_frames"
const ARTIFACT_DIR := "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/eef42558-9b54-4fd4-99a5-ab74ee951d00"

var game: Practice
var ready_to_run := false
var tick_index := 0
var frame := 0
var need_capture := false
var done := false
var start_ms := 0
var saved_overview := false
var saved_projectiles := false
var saved_grapple := false
var saved_wave2 := false
var _hook_target := Vector3(0, 16.6, 0)
var _wave2_started := false
var _did_shotgun_swap := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(ARTIFACT_DIR)
	call_deferred("begin")

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	game.menu.quality = 1
	game.menu.render_scale = 0.80
	game.menu.show_speed = true
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	root.msaa_3d = Viewport.MSAA_DISABLED
	game.arena.atmosphere.ssao_enabled = false
	# Start centered on the elevated south terrace looking north straight down the
	# wide slide ramp into the grounded bowl, canyon ridges, and grapple canopy.
	game.player.position = Vector3(0, 4.52, 50.0)
	game.player.reset_physics_interpolation()
	game.cam.yaw = 0.0
	game.cam.pitch = deg_to_rad(-11.0)
	game.cam.place()
	game.hud.show()
	start_ms = Time.get_ticks_msec()
	ready_to_run = true
	need_capture = true
	print("DEMO START ", RenderingServer.get_video_adapter_name(), " ", RenderingServer.get_current_rendering_method(), " ", root.size)
	RenderingServer.frame_post_draw.connect(on_frame_drawn)

func _physics_process(_dt: float) -> bool:
	if not ready_to_run or done or need_capture:
		return false
	# Step exactly 6 physics ticks at true 1/120 s inside the physics frame!
	for i in range(TICKS_PER_FRAME):
		if frame == 162 and i == 0:
			_trigger_wave2_climax()
		var cmd := _build_command(frame, i)
		game.step_local(cmd, DT)
		tick_index += 1
	need_capture = true
	return false

func _nearest_enemy(prefer_air := false, prefer_ground := false) -> Enemy:
	var best: Enemy = null
	var best_score := INF
	for enemy in game.enemies:
		if not is_instance_valid(enemy) or enemy.hp <= 0:
			continue
		var is_air := (enemy.archetype == "WEAVER" or enemy.archetype == "KESTREL")
		var d := game.player.chest().distance_to(enemy.position)
		if prefer_air and not is_air:
			d += 35.0
		if prefer_ground and is_air:
			d += 35.0
		if d < best_score:
			best_score = d
			best = enemy
	return best

func _aim_at(target: Vector3, dt: float, speed := 7.0) -> void:
	var eye := game.player.position + Vector3.UP * 1.55
	var to_t := target - eye
	if to_t.length_squared() < 0.01:
		return
	var target_yaw := atan2(-to_t.x, -to_t.z)
	var flat_len := Vector2(to_t.x, to_t.z).length()
	var target_pitch := clampf(atan2(to_t.y, maxf(flat_len, 0.01)), deg_to_rad(-48.0), deg_to_rad(52.0))
	var t := 1.0 - exp(-speed * dt)
	game.cam.yaw = lerp_angle(game.cam.yaw, target_yaw, t)
	game.cam.pitch = lerpf(game.cam.pitch, target_pitch, t)
	game.cam.place()

func _pick_canopy_anchor() -> Vector3:
	var origin := game.player.position + Vector3.UP * 1.5
	var best := Vector3(0, 16.6, 0)
	var best_score := -INF
	var fwd := -game.cam.global_basis.z.slide(Vector3.UP).normalized()
	for socket: Vector3 in game.arena.swing_points:
		var delta := socket - origin
		var flat := Vector2(delta.x, delta.z).length()
		if delta.y < 8.0 or flat < 10.0 or flat > 36.0:
			continue
		var dir := delta.slide(Vector3.UP).normalized()
		var score := fwd.dot(dir) * 2.0 + (delta.y * 0.12)
		if score > best_score:
			best_score = score
			best = socket
	return best

func _build_command(f: int, tick_i: int) -> Command:
	var cmd := Command.new()
	var first := (tick_i == 0)

	# Keep real HP readout visible while ensuring the demo never resets on death.
	if game.player.health < 55:
		game.player.health = 55

	# Phase 1 (frames 0-44): Elevated south terrace overlook -> Dash-Slide down the ramp!
	if f < 45:
		cmd.move = Vector2.UP
		if f == 12 and first:
			cmd.dash_pressed = true
		if f >= 14 and f <= 42:
			cmd.slide_held = true
			if f == 14 and first:
				cmd.slide_pressed = true
		if f < 28:
			_aim_at(Vector3(0, 3.2, -14.0), DT, 4.5)
		else:
			var target := _nearest_enemy(false, true)
			if target:
				_aim_at(target.position + Vector3.UP * 1.0, DT, 5.0)
			else:
				_aim_at(Vector3(0, 3.5, -16.0), DT, 4.0)

	# Phase 2 (frames 45-109): Fast basin combat vs Skitterers & Weaver 5-orb fans!
	elif f < 110:
		var strafe := 1.0 if ((f - 45) / 22) % 2 == 0 else -1.0
		cmd.move = Vector2(strafe, -0.30).normalized()
		if (f == 60 or f == 88) and first:
			cmd.dash_pressed = true
		if f >= 92 and f <= 104:
			cmd.slide_held = true
			if f == 92 and first:
				cmd.slide_pressed = true
		if f == 78 and first and not _did_shotgun_swap:
			_did_shotgun_swap = true
			cmd.weapon_slot = 2
		var want_air := (f >= 66 and f <= 92)
		var target := _nearest_enemy(want_air, not want_air)
		if target:
			var aim_h := 0.0 if (target.archetype == "WEAVER" or target.archetype == "KESTREL") else 0.75
			_aim_at(target.position + Vector3.UP * aim_h, DT, 10.0)
			var to_t := (target.position + Vector3.UP * aim_h) - game.cam.eye
			if (-game.cam.aim.z).dot(to_t.normalized()) > 0.88:
				cmd.fire = true
				cmd.fire_pressed = first

	# Phase 3 (frames 110-164): Grapple overhead arch -> Swing high -> Hover & fire -> Dive-Slide!
	elif f < 165:
		if f == 110 and first:
			_hook_target = _pick_canopy_anchor()
		if f < 115:
			_aim_at(_hook_target, DT, 24.0)
			cmd.move = Vector2.UP
			if f == 112 and first:
				cmd.jump = true
			if f >= 112:
				cmd.jump_held = true
		elif f < 138:
			_aim_at(_hook_target, DT, 12.0)
			cmd.hook = true
			cmd.hook_pressed = (f == 115 and first)
			cmd.move = Vector2.UP
		elif f < 155:
			cmd.hover = true
			cmd.hover_pressed = (f == 138 and first)
			cmd.move = Vector2(0.4, -0.85).normalized()
			var target := _nearest_enemy()
			if target:
				_aim_at(target.position + Vector3.UP * 0.7, DT, 12.0)
				cmd.fire = true
				cmd.fire_pressed = first
		else:
			cmd.slide_held = true
			if f == 155 and first:
				cmd.slide_pressed = true
			cmd.move = Vector2.UP
			var target := _nearest_enemy()
			if target:
				_aim_at(target.position + Vector3.UP * 1.0, DT, 8.0)

	# Phase 4 (frames 165-219): Wave 2 chaos (Strider + Kestrel + Warden + Weavers + Skitterers)!
	else:
		var strafe := -1.0 if ((f - 165) / 18) % 2 == 0 else 1.0
		cmd.move = Vector2(strafe, 0.20).normalized()
		if (f == 178 or f == 198) and first:
			cmd.dash_pressed = true
		if f == 188 and first:
			cmd.jump = true
		if f == 172 and first:
			cmd.weapon_slot = 1
		var target := _nearest_enemy(false, true)
		if target:
			var aim_h := 0.0 if (target.archetype == "WEAVER" or target.archetype == "KESTREL") else 1.3
			_aim_at(target.position + Vector3.UP * aim_h, DT, 9.0)
			var to_t := (target.position + Vector3.UP * aim_h) - game.cam.eye
			if (-game.cam.aim.z).dot(to_t.normalized()) > 0.85:
				cmd.fire = true
				cmd.fire_pressed = first
	return cmd

func _trigger_wave2_climax() -> void:
	if _wave2_started:
		return
	_wave2_started = true
	game.wave_spawner.start(2)
	var warden := game._spawn_wave_enemy("WARDEN", Vector3(8.0, 0.02, -16.0))
	var kestrel := game._spawn_wave_enemy("KESTREL", Vector3(-12.0, 14.5, -18.0))
	if warden:
		game.wave_spawner.live_enemies.append(warden)
	if kestrel:
		game.wave_spawner.live_enemies.append(kestrel)

func on_frame_drawn() -> void:
	if not ready_to_run or done or not need_capture:
		return
	var pic := root.get_texture().get_image()
	if not saved_overview and frame == 16:
		pic.save_png(ARTIFACT_DIR.path_join("arena_overview.png"))
		saved_overview = true
		print("KEYFRAME overview frame=", frame, " pos=", game.player.position.snapped(Vector3.ONE * 0.1))
	if not saved_projectiles and ((frame >= 55 and game.projectiles.active_count() >= 5) or frame == 85):
		pic.save_png(ARTIFACT_DIR.path_join("arena_projectiles.png"))
		saved_projectiles = true
		print("KEYFRAME projectiles frame=", frame, " bolts=", game.projectiles.active_count(), " kills=", game.wave_spawner.total_kills)
	if not saved_grapple and frame >= 126 and (game.player.hook.active or game.player.hovering or frame == 138):
		pic.save_png(ARTIFACT_DIR.path_join("arena_grapple_hover.png"))
		saved_grapple = true
		print("KEYFRAME grapple_hover frame=", frame, " hook=", game.player.hook.active, " hover=", game.player.hovering, " y=", game.player.position.y)
	if not saved_wave2 and frame == 205:
		pic.save_png(ARTIFACT_DIR.path_join("arena_wave2_chaos.png"))
		saved_wave2 = true
		print("KEYFRAME wave2_chaos frame=", frame, " live=", game.enemies.size(), " bolts=", game.projectiles.active_count())

	pic.save_jpg(OUT_DIR.path_join("frame-%04d.jpg" % frame), 0.92)
	if frame % 40 == 0:
		var elapsed_s := (Time.get_ticks_msec() - start_ms) / 1000.0
		print("PROGRESS frame=%d/%d elapsed=%.1fs wave=%d live=%d bolts=%d kills=%d pos=%s" % [
			frame, TOTAL_FRAMES, elapsed_s, game.wave_spawner.wave,
			game.enemies.size(), game.projectiles.active_count(),
			game.wave_spawner.total_kills, str(game.player.position.snapped(Vector3.ONE * 0.1))
		])

	frame += 1
	need_capture = false
	if frame >= TOTAL_FRAMES:
		done = true
		var total_s := (Time.get_ticks_msec() - start_ms) / 1000.0
		print("DEMO DONE frames=%d total=%.1fs avg=%.2fs/frame" % [frame, total_s, total_s / maxf(1.0, float(frame))])
		game.fx.audio.clear()
		quit(0)
