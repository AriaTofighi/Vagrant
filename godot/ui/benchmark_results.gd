extends VBoxContainer

const Benchmark = preload("res://tools/benchmark.gd")
const DISPLAY = preload("res://art/fonts/BarlowSemiCondensed-Bold.ttf")
const MUTED := Color("b5c5d9")
const Kit = preload("res://art/kit.gd")
signal back
signal again

func _init(run: Benchmark) -> void:
	custom_minimum_size.x = 794
	add_theme_constant_override("separation", 12)
	var title := HBoxContainer.new()
	add_child(title)
	text(title, "BENCHMARK RESULTS", 32)
	var device := text(title, RenderingServer.get_video_adapter_name(), 18, MUTED)
	device.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	device.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	device.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var size_px := run.game.get_window().size
	var settings := run.game.menu
	text(self, "%d × %d    /    %s    /    %d%% scale    /    %.1f s    /    %d frames    /    Uncapped" % [
		size_px.x, size_px.y, settings.QUALITY_NAMES[settings.quality], roundi(settings.render_scale * 100),
		run.seconds(), run.frame_times.size()], 18, MUTED)

	var rates := HBoxContainer.new()
	add_child(rates)
	rate(rates, "AVERAGE FPS", run.average_fps(), Kit.GOLD)
	rate(rates, "1% LOW", run.wall.low_fps(.01), Color.WHITE)
	rate(rates, "0.1% LOW", run.wall.low_fps(.001), Color.WHITE)
	add_child(HSeparator.new())

	var table := GridContainer.new()
	table.columns = 5
	table.add_theme_constant_override("v_separation", 6)
	add_child(table)
	for heading: String in ["FRAME TIMES (ms)", "Mean", "Median", "P95", "P99"]:
		cell(table, heading, MUTED)
	timing(table, "Total frame", run.wall, Kit.GOLD)
	timing(table, "CPU · viewport", run.cpu)
	timing(table, "GPU · viewport", run.gpu)
	timing(table, "Simulation", run.simulation)
	text(self, "Longest frame   %.2f ms      ·      CPU and GPU work can overlap." % run.wall.worst, 17, MUTED)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	add_child(footer)
	var close := Button.new()
	close.text = "Back to Display    Esc"
	close.custom_minimum_size = Vector2(245, 42)
	close.pressed.connect(func() -> void: back.emit())
	footer.add_child(close)
	var repeat := Button.new()
	repeat.text = "Run again"
	repeat.custom_minimum_size.x = 175
	repeat.pressed.connect(func() -> void: again.emit())
	footer.add_child(repeat)

func text(parent: Control, value: String, points: int, ink := Color.WHITE) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_font_size_override("font_size", points)
	if points >= 28:
		item.add_theme_font_override("font", DISPLAY)
	item.add_theme_color_override("font_color", ink)
	parent.add_child(item)
	return item

func rate(parent: Control, title: String, fps: float, ink: Color) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	text(column, title, 17, MUTED)
	text(column, "%.1f" % fps, 42, ink)

func cell(table: GridContainer, value: String, ink: Color) -> void:
	var first := table.get_child_count() % table.columns == 0
	var label := text(table, value, 19, ink)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = 1.75 if first else 1.0
	if not first:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func timing(table: GridContainer, title: String, values: Benchmark.Stats, ink := Color.WHITE) -> void:
	cell(table, title, ink)
	for ms: float in [values.mean, values.median, values.p95, values.p99]:
		cell(table, "%.2f" % ms if values.worst > 0 else "—", ink)
