extends SceneTree
# Run with the desktop renderer. The capture pass and timing pass are separate.
const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Benchmark = preload("res://tools/benchmark.gd")
const VIEWS := [
	["runway", Vector3(0,4.01,8), 0.0, -1.0],
	["approach", Vector3(-3,.01,-43), -8.0, 5.0],
	["second-landing", Vector3(-2,-1.99,-97), -10.0, 5.0],
	["overlook", Practice.Course.ARENA_SHIFT + Vector3(27,11.22,-89), 149.0, -15.0],
	["arena", Practice.Course.ARENA_SHIFT + Vector3(9,.01,-70), 24.0, -4.0],
	["edge", Practice.Course.ARENA_SHIFT + Vector3(-25,.01,-78), 76.0, -8.0],
]
var run: Benchmark
var game: Practice
var folder: String
var mode: String
var quality: int
var requested_laps := 0
var frame := 0
var drain_start := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3 or not args[0] in ["views", "motion", "rope", "reel", "profile"]:
		printerr("Use -- views|motion|rope|profile folder quality [laps]")
		quit(1)
		return
	# Keep old capture commands working.
	mode = "rope" if args[0] == "reel" else args[0]
	folder = args[1]
	quality = int(args[2])
	if args.size() > 3:
		requested_laps = int(args[3])
	DirAccess.make_dir_recursive_absolute(folder)
	call_deferred("begin")

func begin() -> void:
	game = Practice.new()
	game.automated = true
	game.course.benchmark_runway = mode != "views"
	root.add_child(game)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(2560,1440)
	game.menu.quality = quality
	game.menu.render_scale = 1.0
	run = Benchmark.new(game)
	run.measure(mode == "profile")
	print("REVIEW ", RenderingServer.get_video_adapter_name(), " ", RenderingServer.get_current_rendering_method(), " ", root.size, " quality ", quality)
	if mode == "views":
		place_view(0)
	if mode != "profile":
		RenderingServer.frame_post_draw.connect(capture)

func place_view(index: int) -> void:
	var view: Array = VIEWS[index]
	game.reset()
	game.player.position = view[1]
	game.cam.reset(view[1])
	game.cam.yaw = deg_to_rad(view[2])
	game.cam.pitch = deg_to_rad(view[3])
	game.cam.place()

func _physics_process(delta: float) -> bool:
	if not run:
		return false
	if mode == "views":
		game.step_local(Command.new(),delta)
	elif mode == "profile":
		run.step(delta)
	elif frame >= 30 and (mode != "rope" or run.tick < 320):
		var at := run.tick
		run.step(delta)
		if mode == "rope" and at in [211,246,272,287,301,305]:
			var hook := game.player.hook
			print("ROPE tick=", at, " active=", hook.active, " length=", hook.length, " taut=", hook.taut)
	return false

func capture() -> void:
	frame += 1
	if mode == "views":
		if frame % 30 != 0:
			return
		var i := int(frame / 30) - 1
		if i >= VIEWS.size():
			return
		save_view(VIEWS[i][0])
		if i+1 == VIEWS.size():
			quit()
		else:
			place_view(i+1)
	elif frame > 30:
		var i := frame - 31
		if mode == "rope":
			if i in [68,73,76]:
				save_view("rope-%03d" % i)
			# The audio mixer runs in real time, even with fixed video ticks.
			if i == 80:
				drain_start = Time.get_ticks_usec()
			if i > 80 and Time.get_ticks_usec() - drain_start > 800000:
				quit()
			return
		if i in [50,66,73,82,103,140,165]:
			save_view("move-%03d" % i)
		if i <= 179:
			var picture := root.get_texture().get_image()
			picture.resize(1280,720,Image.INTERPOLATE_BILINEAR)
			picture.save_jpg(folder.path_join("frame-%03d.jpg" % i),.93)
		if i >= 179:
			quit()

func save_view(id: String) -> void:
	var picture := root.get_texture().get_image()
	print("CAPTURE ",id," ",picture.get_size()," player=",game.player.position, " velocity=",game.player.velocity.length(), " hook=",game.player.hook.active)
	picture.save_png(folder.path_join(id+".png"))
	picture.resize(1000,563,Image.INTERPOLATE_LANCZOS)
	picture.save_jpg(folder.path_join(id+".jpg"),.94)

func _process(_dt: float) -> bool:
	if not run or mode != "profile" or not run.sample(requested_laps):
		return false
	run.measure(false)
	run.summarize()
	run.write_csv(folder.path_join("frames.csv"))
	print("RESULT frames=",run.frame_times.size()," seconds=",run.seconds()," resolution=",root.size,
		" draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," triangles=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	print("FPS average=", run.average_fps(), " 1% low=", run.wall.low_fps(.01), " 0.1% low=", run.wall.low_fps(.001))
	run.wall.log_stats("wall")
	run.cpu.log_stats("viewport_cpu")
	run.gpu.log_stats("viewport_gpu")
	run.simulation.log_stats("simulation")
	quit()
	return false
