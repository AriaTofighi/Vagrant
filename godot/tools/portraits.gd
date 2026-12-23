extends SceneTree

# Draws the Agents for the contract cards, on a clear background.
#   godot --path godot --script res://tools/portraits.gd -- [folder] [NAME ...]
# With a folder, it saves front, side and back views there instead.
const Catalog = preload("res://combat/enemy_catalog.gd")
const Hazards = preload("res://combat/hazards.gd")
const Director = preload("res://combat/director.gd")
const Difficulty = preload("res://tuning/difficulty.gd")
const Kit = preload("res://art/kit.gd")
const SIZE := Vector2i(720, 560)

func _initialize() -> void:
	root.unfocusable = true
	call_deferred("draw_all")

func draw_all() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var folder: String = args.pop_front() if not args.is_empty() else ""
	var names: Array = args if not args.is_empty() else Catalog.ENEMIES.keys().filter(func(id: String) -> bool: return Catalog.is_agent(id))
	var view := SubViewport.new()
	view.size = SIZE
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_8X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.own_world_3d = true
	root.add_child(view)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0, 0, 0, 0)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("8f9fd0")
	world.environment.ambient_light_energy = 0.55
	world.environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	view.add_child(world)
	for light: Array in [[Vector3(-38, 150, 0), Color("ffe2bd"), 2.6], [Vector3(-15, -40, 0), Color("b9b4e0"), 0.9]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = light[0]
		sun.light_color = light[1]
		sun.light_energy = light[2]
		sun.shadow_enabled = light[2] > 2.0
		view.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 26
	view.add_child(camera)
	var hazards := Hazards.new()
	var director := Director.new()
	view.add_child(hazards)
	for id: String in names:
		var enemy := Catalog.create(id)
		view.add_child(enemy)
		enemy.agent = true
		enemy.spawn(Vector3.ZERO, Difficulty.for_tier(0), director, hazards, AABB(Vector3(-50, 0, -50), Vector3(100, 60, 100)))
		enemy.rotation = Vector3.ZERO
		enemy.position = Vector3.ZERO
		for i in 60:
			if enemy._rig:
				enemy._rig.live(1.0 / 60.0, enemy, false, true)
		var tall: float = enemy.marker_height * (1.0 if not enemy.flying else 2.0)
		var middle := Vector3.UP * (enemy.marker_height * 0.53 if not enemy.flying else -enemy.marker_height * 0.14)
		var angles: Array = [0.45] if folder == "" else [0.45, 1.57, 2.75]
		for i in angles.size():
			var out := Vector3(sin(angles[i]), 0.16, -cos(angles[i])).normalized()
			camera.position = middle + out * tall * (2.4 if enemy.flying else (2.75 if enemy.marker_height > 5.4 else 2.1))
			camera.look_at(middle)
			for frame in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			var path := "res://art/portraits/%s.png" % id.to_lower() if folder == "" else "%s/%s%d.png" % [folder, id.to_lower(), i]
			var picture := view.get_texture().get_image()
			if folder == "":
				# Trim it, so every card shows its Agent at the same size.
				var used := picture.get_used_rect().grow(4).intersection(Rect2i(Vector2i.ZERO, picture.get_size()))
				picture = picture.get_region(used)
				var fit := minf(520.0 / used.size.x, 480.0 / used.size.y)
				picture.resize(roundi(used.size.x * fit), roundi(used.size.y * fit), Image.INTERPOLATE_LANCZOS)
			picture.save_png(path)
		enemy.queue_free()
		await process_frame
		print("SNAP ", id)
	quit()
