extends RefCounted

# Both the Display menu and the command-line review drive this same route.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const LAP := 720
const PROFILE_SECONDS := 20
enum Phase { WARMUP, MEASURING, COMPLETE }

class Stats:
	var mean := 0.0
	var median := 0.0
	var p95 := 0.0
	var p99 := 0.0
	var worst := 0.0
	var ordered: PackedFloat64Array

	func _init(samples: PackedFloat64Array) -> void:
		ordered = samples.duplicate()
		ordered.sort()
		var count := ordered.size()
		for value in ordered:
			mean += value
		mean /= count
		median = (ordered[(count - 1) >> 1] + ordered[count >> 1]) * .5
		p95 = ordered[ceili(count * .95) - 1]
		p99 = ordered[ceili(count * .99) - 1]
		worst = ordered[-1]

	# Convert the mean duration of the slowest fraction of frames to FPS.
	func low_fps(fraction: float) -> float:
		var count := maxi(1, ceili(ordered.size() * fraction))
		var total := 0.0
		for i in count:
			total += ordered[-1 - i]
		return 1000.0 * count / total if total > 0 else 0.0

	func log_stats(title: String) -> void:
		print(title, " ms mean=", mean, " p50=", median, " p95=", p95, " p99=", p99, " worst=", worst)

var game: Practice
var phase := Phase.WARMUP
var tick := 0
var _start_usec := 0
var _last_usec := 0
var simulation_usec := 0
var ticks := PackedInt32Array()
var frame_times := PackedFloat64Array()
var cpu_frames := PackedFloat64Array()
var gpu_frames := PackedFloat64Array()
var simulation_times := PackedFloat64Array()
var viewport: RID
var wall: Stats
var cpu: Stats
var gpu: Stats
var simulation: Stats

func _init(arena: Practice) -> void:
	game = arena
	game.set_physics_process(false)
	game.set_process_input(false)
	# Keep saved Free Practice options out of the reference route.
	game.menu.select_mode(Practice.Pause.PracticeMode.FREE)
	game.menu.enemy_attacks = true
	game.menu.instant_respawn = false
	game.menu.unlimited = false
	game.menu.unlimited_hover = false
	game.menu.practice_encounter = Practice.Squads.Squad.FULL_TRIAD
	game.menu.practice_tier = 0
	game.menu.immortal = true
	game.menu.vsync = false
	game.menu.frame_limit = 0
	# The reference route needs a single-tick catch with no extra impulse.
	game.tune.swing_reach = 64.0
	game.tune.swing_minimum = 4.0
	game.tune.minimum_flight = 0.0
	game.tune.hook_speed = game.tune.swing_reach * Engine.physics_ticks_per_second
	game.tune.initial_pull = 0.0
	game.tune.catch_fraction = 0.0
	game.tune.reel_speed = 0.0
	game.tune.release_bonus = 0.0
	game.tune.swing_acceleration = 0.0
	game.tune.swing_drag_threshold = 60.0
	game.apply_settings()
	game.tune.distance = 5
	game.tune.shoulder = .78
	game.tune.fov = 85
	game.tune.speed_fov = 0
	# The scripted route uses fixed speeds and jump timing.
	game.motion.run_speed = 15.0
	game.motion.sprint_speed = 22.5
	game.motion.acceleration = 100.0
	game.motion.dash_speed = 38.0
	game.motion.dash_carry_speed = 32.0
	game.motion.gravity = 28.0
	game.motion.fall_gravity = 28.0
	game.motion.jump = 12.0
	game.motion.air_jump = 11.0
	game.motion.wall_slide_speed = 0.0
	game.rebuild_encounter()
	game.reset()
	viewport = game.get_viewport().get_viewport_rid()

func measure(enabled: bool) -> void:
	RenderingServer.viewport_set_measure_render_time(viewport, enabled)

func step(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var at := tick % LAP
	if at == 0:
		game.reset()
	var cmd := Command.new()
	if at >= 30 and at < 480:
		cmd.move = Vector2.UP
		cmd.sprint = true
	cmd.jump = at in [246, 328]
	cmd.hook = at >= 211 and at < 305
	cmd.fire = (at >= 252 and at < 333) or (at >= 405 and at < 485)
	if at >= 480:
		game.cam.yaw = smoothstep(480.0, 615.0, at) * PI
		cmd.move = Vector2.UP if at > 615 else Vector2.ZERO
	game.cam.pitch = deg_to_rad(-6.5 + 14.0 * smoothstep(136.0,220.0,at) - 18.0 * smoothstep(220.0,326.0,at) + 9.0 * smoothstep(355.0, 435.0,at))
	game.cam.place()
	game.step_local(cmd,delta)
	simulation_usec += Time.get_ticks_usec() - now
	tick += 1

func seconds() -> float:
	return (_last_usec - _start_usec) / 1000000.0

func progress(requested_laps := 0) -> float:
	match phase:
		Phase.WARMUP:
			return minf(1.0, float(tick) / LAP)
		Phase.COMPLETE:
			return 1.0
	if requested_laps > 0:
		return minf(1.0, float(tick - LAP) / (requested_laps * LAP))
	return minf(1.0, seconds() / PROFILE_SECONDS)

func sample(requested_laps := 0) -> bool:
	if phase == Phase.COMPLETE:
		return true
	var now := Time.get_ticks_usec()
	if phase == Phase.WARMUP:
		if tick < LAP:
			return false
		phase = Phase.MEASURING
		_start_usec = now
		_last_usec = now
		simulation_usec = 0
		return false
	ticks.append(tick)
	frame_times.append((now - _last_usec) / 1000.0)
	cpu_frames.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
	gpu_frames.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
	simulation_times.append(simulation_usec / 1000.0)
	_last_usec = now
	simulation_usec = 0
	if progress(requested_laps) >= 1.0:
		phase = Phase.COMPLETE
	return phase == Phase.COMPLETE

func summarize() -> void:
	wall = Stats.new(frame_times)
	cpu = Stats.new(cpu_frames)
	gpu = Stats.new(gpu_frames)
	simulation = Stats.new(simulation_times)

func average_fps() -> float:
	return frame_times.size() / seconds()

func write_csv(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("Cannot write frame times to " + path)
		return
	file.store_line("tick,wall_ms,viewport_cpu_ms,viewport_gpu_ms,simulation_ms")
	for i in ticks.size():
		file.store_line("%d,%.4f,%.4f,%.4f,%.4f" % [ticks[i], frame_times[i], cpu_frames[i], gpu_frames[i], simulation_times[i]])
	file.close()
