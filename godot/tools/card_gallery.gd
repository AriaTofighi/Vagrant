extends SceneTree

# Saves a picture of every upgrade card, as the game draws it in one Space.
# Needs a window, so do not pass --headless.
#   godot --path godot --script res://tools/card_gallery.gd -- folder [Space] [id ...]
const RunScreen = preload("res://ui/run_screen.gd")
const CardFace = preload("res://ui/card_face.gd")
const Build = preload("res://run/build.gd")
# Twice the size of a card in a 1440 by 810 window.
const WINDOW := Vector2i(2880, 1620)

func _initialize() -> void:
	call_deferred("save_all")

func save_all() -> void:
	var args := Array(OS.get_cmdline_user_args())
	if args.is_empty():
		printerr("Name a folder to save to.")
		quit(1)
		return
	var folder: String = args.pop_front()
	var place: String = args.pop_front() if not args.is_empty() else CardFace.FIRST
	var ids: Array = args if not args.is_empty() else Build.UPGRADES.keys()
	DirAccess.make_dir_recursive_absolute(folder)
	var view := SubViewport.new()
	view.size = WINDOW
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var screen := RunScreen.new()
	view.add_child(screen)
	screen.place = place
	for start in range(0, ids.size(), 3):
		var offer: Array[String] = []
		offer.assign(ids.slice(start, start + 3))
		screen.choose(offer, Build.new())
		# Dealt, with none selected.
		screen._selected = -1
		for picture in screen._pictures:
			picture.lively = false
		screen._age = 5.0
		for i in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		var shot := view.get_texture().get_image()
		for i in offer.size():
			shot.get_region(Rect2i(screen._cards[i].get_global_rect())).save_png(folder.path_join(offer[i] + ".png"))
	quit()
