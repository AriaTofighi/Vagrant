extends SceneTree

# Opt-in offline driver. The only way to advance is a normal player step.
# Usage and the video pipeline are documented in docs/arena-pilot.md.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Pilot = preload("res://tools/arena_pilot.gd")
const Tape = preload("res://tools/arena_tape.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const HZ := 120
const OUTRO := 420
var game: Practice
var pilot: Pilot
var tape := Tape.new()
var events: FileAccess
var replay := false
var running := false
var ticks := 0
var goal := 10
var shots := 0
var hits := 0
var damage := 0
var moves := {}
var last_kill := 0
var total := 0
var start := Time.get_ticks_msec()
var finished := 0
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
	replay = args[0] != "run"
	if replay:
		if not tape.open_replay(path + ".bin"):
			printerr("Missing, truncated or incompatible recording ", path)
			return false
		goal = tape.goal
		if args[0] == "render":
			if args.size() < 4 or DisplayServer.get_name() == "headless":
				return false
			var edit: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[2]))
			if not edit is Array or edit.is_empty():
				return false
			var last := 0
			for pair in edit:
				if not pair is Array or pair.size() != 2 or pair[0] < last or pair[1] <= pair[0] or pair[1] > tape.ticks:
					return false
				last = int(pair[1])
			cuts = edit
			frames = FileAccess.open(args[3], FileAccess.WRITE)
			if not frames:
				return false
		return true
	for i in range(2, args.size()):
		if not args[i].is_valid_int():
			return false
	tape.variation = int(args[2]) if args.size() > 2 else 5
	goal = int(args[3]) if args.size() > 3 else 10
	tape.tier = int(args[4]) if args.size() > 4 else 0
	if goal < 1 or goal > 10 or tape.tier < 0 or tape.tier > 5:
		return false
	if FileAccess.file_exists(path + ".bin") or FileAccess.file_exists(path + ".csv"):
		printerr("Use a fresh output name. This recording already exists.")
		return false
	if not tape.record(path + ".bin", tape.tier, goal, tape.variation):
		return false
	events = FileAccess.open(path + ".csv", FileAccess.WRITE)
	if not events:
		return false
	events.store_line("tick,wave,kills,hp,speed,height,visible,live,bolts,shots,hits,event")
	return true

func begin() -> void:
	var args := OS.get_cmdline_user_args()
	if not configure(args):
		printerr("Expected run BASE [seed] [wave_goal] [tier], replay BASE or render BASE cuts.json output.mjpeg")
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
	game.set_physics_process(false)
	game.set_process_input(false)
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.menu.practice_tier = tape.tier
	game.run_seed = tape.variation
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
	game.reset()
	game.arena.atmosphere.fog_enabled = true
	game.arena.atmosphere.fog_density = 0.00125
	Engine.max_fps = 0
	game.shot_fired.connect(on_shot)
	if not replay:
		pilot = Pilot.new(game, tape.variation)
	running = true

func _process(_dt: float) -> bool:
	if frames and running:
		var show := false
		for span in cuts:
			if ticks > span[0] and ticks <= span[1]:
				show = true
				break
		view.render_target_update_mode = SubViewport.UPDATE_ONCE if show else SubViewport.UPDATE_DISABLED
		RenderingServer.set_render_loop_enabled(show)
		if ticks > cuts[-1][1]:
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
			print("frames ", count, " tick ", ticks)

func on_shot(shot: Weapon.Shot) -> void:
	shots += 1
	if not shot.hits.is_empty():
		hits += 1

func status() -> void:
	var p := game.player
	print("t=%d wave=%d kills=%d hp=%d speed=%d shots=%d/%d moves=%s wall=%.1f" % [
		ticks / HZ, game.wave_spawner.wave, total, p.health, p.velocity.length(), hits,
		shots, moves, (Time.get_ticks_msec() - start) / 1000.0])

func log_events(cmd: Command, hp: int) -> void:
	var p := game.player
	var s := game.wave_spawner
	var tags := PackedStringArray()
	if p.health < hp:
		damage += hp - p.health
		tags.append("hurt")
	if s.total_kills != total:
		total = s.total_kills
		last_kill = ticks
		tags.append("kill")
	if p.hook.attached: tags.append("hook")
	if p.hook.timed_release: tags.append("sling")
	if p.skim_gain > 0: tags.append("skim")
	if p.slide_gain > 0: tags.append("dive")
	if p.slide_started: tags.append("slide")
	if p.hover_started: tags.append("hover")
	if p.dash_started: tags.append("dash")
	if cmd.weapon_slot == 2: tags.append("shotgun")
	for tag in tags:
		moves[tag] = moves.get(tag, 0) + 1
	if events and (not tags.is_empty() or ticks % 12 == 0):
		events.store_line("%d,%d,%d,%d,%.1f,%.1f,%d,%d,%d,%d,%d,%s" % [
			ticks, s.wave, total, p.health, p.velocity.length(), p.position.y, pilot.visible,
			game.enemies.size(), game.projectiles.active_count(), shots, hits, " ".join(tags)])

func _physics_process(dt: float) -> bool:
	if not running:
		return false
	if pending_exit >= 0:
		finish(pending_exit)
		return false
	var p := game.player
	var s := game.wave_spawner
	var hp := p.health
	var cmd := tape.read(game) if replay else pilot.act()
	if not replay:
		tape.write(cmd, pilot.mouse)
	game.step_local(cmd, dt)
	ticks += 1
	log_events(cmd, hp)
	if ticks % HZ == 0:
		var mark := hash([p.position, p.velocity, p.health, total, s.wave, shots, hits])
		if replay:
			if tape.file.get_32() != mark:
				printerr("Replay diverged at tick ", ticks)
				finish(2)
				return false
		else:
			tape.file.store_32(mark)
	if ticks % 1200 == 0:
		status()
	if game.run.state == game.run.State.CHOOSING:
		last_kill = ticks
	if (s.wave >= goal and s.breather_left > 0) or game.run.state == game.run.State.WON:
		finished += 1
	if finished >= OUTRO or game.run.state == game.run.State.LOST or ticks - last_kill > HZ * 60 or (replay and ticks == tape.ticks):
		pending_exit = 0 if finished >= OUTRO else 1
		if not frames:
			finish(pending_exit)
	return false

func finish(code: int) -> void:
	running = false
	status()
	print("END ", code, " ticks=", ticks, " damage=", damage)
	tape.close(0 if replay else ticks)
	if frames:
		frames.close()
		print("frames saved ", count)
	if events:
		events.close()
	game.fx.audio.clear()
	# Practice detaches these nodes on entry to the grounded map.
	game.course.free()
	game.range_root.free()
	game.free()
	quit(code)
