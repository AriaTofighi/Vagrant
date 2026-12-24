extends SceneTree

# Opt-in offline driver. The only way to advance is a normal player step.
# Usage and the video pipeline are documented in docs/arena-pilot.md.
const Practice = preload("res://practice.gd")
const Run = preload("res://tools/pilot_run.gd")
const Command = preload("res://player/command.gd")
const HZ := Run.HZ
var game: Practice
var attempt := Run.new()
var events: FileAccess
var running := false
var moves := {}
var start := Time.get_ticks_msec()
var cuts := []
var view: SubViewport
var frames: FileAccess
var count := 0
var pending_exit := -1

func _initialize() -> void:
	Engine.physics_ticks_per_second = HZ
	call_deferred("begin")

func configure(args: PackedStringArray) -> bool:
	if args.size() < 2 or args[0] not in ["run", "replay", "render"]:
		return false
	var path := args[1]
	if args[0] != "run":
		if not attempt.playback(path):
			printerr("Missing, truncated or incompatible recording ", path)
			return false
		if args[0] == "render":
			if args.size() < 4 or DisplayServer.get_name() == "headless":
				return false
			var edit: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[2]))
			if not edit is Array or edit.is_empty():
				return false
			var last := 0
			for pair in edit:
				if not pair is Array or pair.size() != 2 or pair[0] < last or pair[1] <= pair[0] or pair[1] > attempt.tape.ticks:
					return false
				last = int(pair[1])
			cuts = edit
			frames = FileAccess.open(args[3], FileAccess.WRITE)
			if not frames:
				return false
		return true
	if args.size() > 6:
		return false
	for i in range(2, mini(5, args.size())):
		if not args[i].is_valid_int():
			return false
	var variation := int(args[2]) if args.size() > 2 else 5
	var goal := int(args[3]) if args.size() > 3 else 4
	var tier := int(args[4]) if args.size() > 4 else 0
	var profile := args[5].capitalize() if args.size() > 5 else Run.Skill.DEFAULT
	if FileAccess.file_exists(path + ".csv") or not attempt.record(path, profile, variation, goal, tier, true):
		printerr(attempt.error if attempt.error != "" else "Check the profile, goal, tier and output path. Use a fresh name.")
		return false
	events = FileAccess.open(path + ".csv", FileAccess.WRITE)
	if not events:
		return false
	events.store_line("tick,round,kills,hp,speed,height,visible,live,bolts,shots,hits,event")
	return true

func begin() -> void:
	var args := OS.get_cmdline_user_args()
	if not configure(args):
		printerr("Expected run BASE [seed] [rounds] [tier] [profile], replay BASE or render BASE cuts.json output.mjpeg")
		quit(2)
		return
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	if frames:
		# Movie Maker mixes real game audio throughout. Draw the separate
		# camera viewport only on frames selected by the edit list.
		view = SubViewport.new()
		view.size = Vector2i(1920, 1080)
		view.audio_listener_enable_3d = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(view)
		view.add_child(game)
		RenderingServer.frame_post_draw.connect(save_frame)
		RenderingServer.set_render_loop_enabled(false)
	else:
		root.add_child(game)
	game.menu.vsync = false
	game.menu.quality = 0
	if DisplayServer.get_name() != "headless":
		game.fx.audio.rng.seed = 721
		game.fx.audio.start_background()
		if frames:
			game.menu.render_scale = float(args[4]) if args.size() > 4 else 1.0
			# Mix the score continuously across cuts at encode time.
			game.fx.audio.music.stop()
	game.menu.show_speed = true
	attempt.begin(game)
	game.arena.atmosphere.fog_enabled = true
	game.arena.atmosphere.fog_density = 0.00125
	Engine.max_fps = 0
	running = true

func _process(_dt: float) -> bool:
	if frames and running:
		var show := false
		for span in cuts:
			if attempt.ticks > span[0] and attempt.ticks <= span[1]:
				show = true
				break
		view.render_target_update_mode = SubViewport.UPDATE_ONCE if show else SubViewport.UPDATE_DISABLED
		RenderingServer.set_render_loop_enabled(show)
		if attempt.ticks > cuts[-1][1]:
			finish(0)
	return false

func save_frame() -> void:
	if running and frames:
		var jpg := view.get_texture().get_image().save_jpg_to_buffer(0.93)
		if not frames.store_buffer(jpg):
			pending_exit = 2
			return
		count += 1
		if count % HZ == 0:
			print("frames ", count, " tick ", attempt.ticks)

func status() -> void:
	var p := game.player
	print("t=%d cleared=%d kills=%d hp=%d speed=%d shots=%d/%d moves=%s wall=%.1f" % [
		attempt.ticks / HZ, game.wave_spawner.cleared(), attempt.total, p.health, p.velocity.length(), attempt.hits,
		attempt.shots, moves, (Time.get_ticks_msec() - start) / 1000.0])

func log_events(cmd: Command, hp: int, previous: int) -> void:
	var p := game.player
	var s := game.wave_spawner
	var tags := PackedStringArray()
	if p.health < hp:
		tags.append("hurt")
	if attempt.total != previous:
		tags.append("kill")
	if p.hook.attached: tags.append("hook")
	if p.hook.timed_release: tags.append("sling")
	if p.skim_gain > 0: tags.append("skim")
	if p.climbing: tags.append("climb")
	if p.slide_gain > 0: tags.append("dive")
	if p.slide_started: tags.append("slide")
	if p.hover_started: tags.append("hover")
	if p.dash_started: tags.append("dash")
	if cmd.weapon_slot == 2: tags.append("shotgun")
	for tag in tags:
		moves[tag] = moves.get(tag, 0) + 1
	if events and (not tags.is_empty() or attempt.ticks % 12 == 0):
		events.store_line("%d,%d,%d,%d,%.1f,%.1f,%d,%d,%d,%d,%d,%s" % [
			attempt.ticks, s.cleared() + 1, attempt.total, p.health, p.velocity.length(), p.position.y, attempt.pilot.visible,
			game.enemies.size(), game.projectiles.active_count(), attempt.shots, attempt.hits, " ".join(tags)])

func _physics_process(dt: float) -> bool:
	if not running:
		return false
	if pending_exit >= 0:
		finish(pending_exit)
		return false
	var hp := game.player.health
	var previous := attempt.total
	var cmd := attempt.step(dt)
	log_events(cmd, hp, previous)
	if attempt.ticks % 1200 == 0:
		status()
	if attempt.result != "":
		match attempt.result:
			Run.CLEARED: pending_exit = 0
			Run.LOST, Run.STALLED, Run.STOPPED: pending_exit = 1
			_:
				printerr(attempt.result, " at tick ", attempt.ticks)
				pending_exit = 2
		if not frames or pending_exit == 2:
			finish(pending_exit)
	return false

func finish(code: int) -> void:
	running = false
	status()
	if not attempt.finish():
		printerr("Could not finalize recording")
		code = 2
	print("END ", code, " ticks=", attempt.ticks, " damage=", attempt.damage, " outcome=", attempt.result)
	if frames:
		frames.close()
		print("frames saved ", count)
	if events:
		events.close()
	attempt.dispose()
	quit(code)
