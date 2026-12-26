extends RefCounted

# The look of the map editor's menus: the pause menu's colours, packed closer.
const Pause = preload("res://ui/pause.gd")
const BOLD = preload("res://art/fonts/Tomorrow-SemiBold.ttf")
const TEXT_SIZE := 15.0

static func box(tint: Color, across: float, down: float, unit: float) -> StyleBoxFlat:
	var out := StyleBoxFlat.new()
	out.bg_color = tint
	out.content_margin_left = roundi(across * unit)
	out.content_margin_right = roundi(across * unit)
	out.content_margin_top = roundi(down * unit)
	out.content_margin_bottom = roundi(down * unit)
	return out

static func icon(svg: String, unit: float) -> Texture2D:
	var image := Image.new()
	image.load_svg_from_string(svg, unit)
	return ImageTexture.create_from_image(image)

static func make(unit: float) -> Theme:
	var out := Theme.new()
	var points := maxi(12, roundi(TEXT_SIZE * unit))
	out.default_font = Pause.TEXT
	out.default_font_size = points
	out.set_color("font_color", "Label", Pause.PAPER)
	var ring := box(Color.TRANSPARENT, 0, 0, unit)
	ring.draw_center = false
	ring.border_color = Pause.PAPER
	ring.set_border_width_all(maxi(1, roundi(1.5 * unit)))
	out.set_type_variation("Primary", "Button")
	out.set_type_variation("Tile", "Button")
	for type in ["Button", "Primary", "Tile"]:
		var base: Color = {"Button": Pause.RAISED, "Primary": Pause.PAPER, "Tile": Pause.HOVER}[type]
		var across := 4.0 if type == "Tile" else 10.0
		out.set_font("font", type, Pause.TEXT if type == "Tile" else BOLD)
		out.set_stylebox("normal", type, box(base, across, 5, unit))
		out.set_stylebox("hover", type, box(base.lightened(0.14), across, 5, unit))
		# A switched-on tool is white, like the open tab.
		out.set_stylebox("pressed", type, box(Pause.PAPER if type != "Primary" else base.darkened(0.16), across, 5, unit))
		out.set_stylebox("hover_pressed", type, box(Pause.PAPER if type != "Primary" else base.darkened(0.1), across, 5, unit))
		out.set_stylebox("disabled", type, box(Color(base, 0.4), across, 5, unit))
		out.set_stylebox("focus", type, StyleBoxEmpty.new())
		for state in ["font_color", "font_hover_color", "font_focus_color"]:
			out.set_color(state, type, Pause.BLACK if type == "Primary" else Pause.PAPER)
		for state in ["font_pressed_color", "font_hover_pressed_color"]:
			out.set_color(state, type, Pause.BLACK)
		out.set_color("font_disabled_color", type, Color(Pause.MUTED, 0.5))
	for type in ["TabContainer", "TabBar"]:
		out.set_stylebox("tab_unselected", type, box(Color.TRANSPARENT, 14, 6, unit))
		out.set_stylebox("tab_hovered", type, box(Pause.HOVER, 14, 6, unit))
		out.set_stylebox("tab_selected", type, box(Pause.PAPER, 14, 6, unit))
		out.set_stylebox("tab_focus", type, StyleBoxEmpty.new())
		out.set_color("font_selected_color", type, Pause.BLACK)
		out.set_color("font_unselected_color", type, Pause.MUTED)
		out.set_color("font_hovered_color", type, Pause.PAPER)
		out.set_font("font", type, BOLD)
		out.set_font_size("font_size", type, points)
	out.set_constant("side_margin", "TabContainer", 0)
	out.set_stylebox("tabbar_background", "TabContainer", StyleBoxEmpty.new())
	out.set_stylebox("panel", "TabContainer", box(Color.TRANSPARENT, 0, 8, unit))
	out.set_stylebox("panel", "PanelContainer", box(Color(Pause.PANEL, 0.96), 10, 8, unit))
	# The chevron sits as far from the right edge as the words from the left.
	out.set_constant("arrow_margin", "OptionButton", roundi(11 * unit))
	out.set_icon("arrow", "OptionButton", icon("""<svg xmlns="http://www.w3.org/2000/svg" width="10" height="7">
		<path d="M1 1.2 5 5l4-3.8" fill="none" stroke="#aebcc2" stroke-width="1.8"/></svg>""", unit))
	out.set_font("font", "OptionButton", Pause.TEXT)
	for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var tint: Color = {"hover": Pause.RAISED.lightened(0.14), "pressed": Pause.RAISED.darkened(0.16), "disabled": Color(Pause.RAISED, 0.4)}.get(state, Pause.RAISED)
		var body := box(tint, 11, 4, unit)
		body.content_margin_right = roundi(30 * unit)
		out.set_stylebox(state, "OptionButton", body)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		out.set_color(state, "OptionButton", Pause.PAPER)
	out.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	out.set_color("font_color", "LineEdit", Pause.PAPER)
	out.set_color("font_placeholder_color", "LineEdit", Pause.MUTED)
	out.set_color("caret_color", "LineEdit", Pause.PAPER)
	out.set_color("selection_color", "LineEdit", Color("50656f"))
	out.set_constant("minimum_character_width", "LineEdit", 2)
	out.set_stylebox("normal", "LineEdit", box(Pause.RAISED, 8, 4, unit))
	out.set_stylebox("focus", "LineEdit", ring)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		out.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	out.set_icon("unchecked", "CheckButton", _switch(Pause.TRACK, Pause.MUTED, 3, unit))
	out.set_icon("checked", "CheckButton", _switch(Pause.PAPER, Pause.BLACK, 17, unit))
	var popup := box(Pause.RAISED, 4, 4, unit)
	popup.border_color = Color("50656f")
	popup.set_border_width_all(1)
	out.set_stylebox("panel", "PopupMenu", popup)
	out.set_stylebox("panel", "PopupPanel", popup)
	out.set_stylebox("hover", "PopupMenu", box(Color("3b515b"), 0, 0, unit))
	out.set_constant("item_start_padding", "PopupMenu", roundi(8 * unit))
	out.set_constant("item_end_padding", "PopupMenu", roundi(12 * unit))
	out.set_constant("v_separation", "PopupMenu", roundi(6 * unit))
	out.set_font_size("font_size", "PopupMenu", points)
	var tip := box(Pause.BLACK, 10, 6, unit)
	tip.border_color = Color("50656f")
	tip.set_border_width_all(1)
	out.set_stylebox("panel", "TooltipPanel", tip)
	out.set_color("font_color", "TooltipLabel", Pause.PAPER)
	out.set_font_size("font_size", "TooltipLabel", points)
	for type in ["VScrollBar", "HScrollBar"]:
		out.set_stylebox("scroll", type, box(Color("16242b"), 3, 3, unit))
		out.set_stylebox("scroll_focus", type, box(Color("16242b"), 3, 3, unit))
		out.set_stylebox("grabber", type, box(Color("50656f"), 3, 3, unit))
		out.set_stylebox("grabber_highlight", type, box(Color("7a929d"), 3, 3, unit))
		out.set_stylebox("grabber_pressed", type, box(Pause.PAPER, 3, 3, unit))
	out.set_constant("separation", "HBoxContainer", roundi(6 * unit))
	out.set_constant("separation", "VBoxContainer", roundi(5 * unit))
	for type in ["HFlowContainer", "GridContainer"]:
		out.set_constant("h_separation", type, roundi(5 * unit))
		out.set_constant("v_separation", type, roundi(5 * unit))
	return out

static func _switch(track: Color, knob: Color, at: int, unit: float) -> Texture2D:
	return icon("""<svg xmlns="http://www.w3.org/2000/svg" width="32" height="18">
		<rect width="32" height="18" fill="#%s"/><rect x="%d" y="3" width="12" height="12" fill="#%s"/></svg>""" % [
		track.to_html(false), at, knob.to_html(false)], unit)
