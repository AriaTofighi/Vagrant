extends SceneTree

# Optional four-second replay. Use --script explicitly, never during a normal lap.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const HZ := 120
var course: Practice
var tick := 0
var apex := 0.0
var floor_height := 0.0
var cap := 60
var frames := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].to_int() in [30, 60, 120]:
		printerr("Specify a render cap after -- (30, 60 or 120).")
		quit(2)
		return
	cap = args[0].to_int()
	call_deferred("begin")

func begin() -> void:
	course = Practice.new()
	course.automated = true
	course.load_saved_settings = false
	root.add_child(course)
	course.apply_settings()
	course.set_physics_process(false)
	course.set_process_input(false)
	course.menu.immortal = true
	course.tune.recoil = 0.0
	Engine.physics_ticks_per_second = HZ
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = cap

func _process(_delta: float) -> bool:
	if course and tick >= HZ:
		frames += 1
	return false

func _physics_process(delta: float) -> bool:
	if not course:
		return false
	var cmd := Command.new()
	if tick == HZ:
		floor_height = course.player.position.y
	cmd.jump = tick == HZ
	cmd.fire = tick >= HZ and tick < 3 * HZ
	if tick >= HZ and tick < HZ + 72:
		cmd.move = Vector2.UP
	course.step_local(cmd, delta)
	if tick >= HZ:
		apex = maxf(apex, course.player.position.y - floor_height)
	tick += 1
	if tick < 4 * HZ:
		return false
	print("cap=%d physics=%d ticks=%d frames=%d shots=%d jump_m=%.4f" %
		[cap, HZ, tick, frames, course.weapon.shots, apex])
	var expected := course.motion.jump ** 2 / (2.0 * course.motion.gravity)
	var valid := course.weapon.shots == 18 and absf(apex - expected) <= expected * 0.05
	# Let the real-time mixer release its voices after the last measured tick.
	course.fx.audio.clear()
	OS.delay_msec(120)
	quit(0 if valid else 1)
	return false
