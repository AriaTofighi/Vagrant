extends RefCounted

const Command = preload("res://player/command.gd")
# Negative codes denote mouse buttons. Each input has a single owner.
var bindings := {
	"Forward": KEY_W, "Back": KEY_S, "Left": KEY_A, "Right": KEY_D,
	"Jump": KEY_SPACE, "Sprint": KEY_SHIFT, "Dive": KEY_CTRL, "Ground roll": KEY_C, "Hook": KEY_F,
	"Fire": -MOUSE_BUTTON_LEFT, "Zoom": -MOUSE_BUTTON_RIGHT, "Reload": KEY_R,
	"Reset": KEY_T, "Diagnostics": KEY_F3, "Toggle view": KEY_V
}
var held := {}
var edges := {}

func restore_bindings(config: ConfigFile) -> void:
	# Migrate profiles from the course that used Shift for slide.
	var legacy := not config.has_section_key("keys", "Sprint")
	for action: String in bindings:
		var saved := action
		if action == "Dive" and not config.has_section_key("keys", action):
			saved = "Slide"
		if not config.has_section_key("keys", saved):
			continue
		var key: int = config.get_value("keys", saved)
		if legacy and action == "Dive" and key == KEY_SHIFT:
			continue
		# Old profiles saved Mouse 2 even when the player never rebound Hook.
		if action == "Hook" and key == -MOUSE_BUTTON_RIGHT and not config.has_section_key("keys", "Zoom"):
			continue
		bind(action, key)
	if legacy:
		bind("Sprint", KEY_SHIFT)

func event_code(event: InputEvent) -> int:
	if event is InputEventKey:
		return event.physical_keycode
	if event is InputEventMouseButton:
		return -event.button_index
	return 0

func label(action: String) -> String:
	var key: int = bindings[action]
	if key > 0:
		return OS.get_keycode_string(key)
	match -key:
		MOUSE_BUTTON_LEFT: return "Mouse 1"
		MOUSE_BUTTON_RIGHT: return "Mouse 2"
		MOUSE_BUTTON_MIDDLE: return "Mouse 3"
		MOUSE_BUTTON_XBUTTON1: return "Side 1"
		MOUSE_BUTTON_XBUTTON2: return "Side 2"
	return "Mouse %d" % -key

func bind(action: String, code: int) -> void:
	var previous: Variant = bindings.find_key(code)
	if previous != null:
		bindings[previous] = bindings[action]
	bindings[action] = code
	clear()

func sample(event: InputEvent) -> String:
	var action: Variant = bindings.find_key(event_code(event))
	if action == null or event.is_echo():
		return ""
	if event.is_pressed():
		edges[action] = true
		held[action] = true
		return action
	held.erase(action)
	return ""

func snapshot() -> Command:
	var cmd := Command.new()
	cmd.move = Vector2(int(held.has("Right")) - int(held.has("Left")),
		int(held.has("Back")) - int(held.has("Forward"))).limit_length()
	cmd.jump = edges.has("Jump")
	cmd.jump_held = held.has("Jump")
	cmd.sprint = held.has("Sprint")
	cmd.dash_pressed = edges.has("Sprint")
	cmd.roll_pressed = edges.has("Ground roll")
	cmd.dive = held.has("Dive")
	cmd.hook_pressed = edges.has("Hook")
	cmd.hook = held.has("Hook") or cmd.hook_pressed
	cmd.fire = held.has("Fire") or edges.has("Fire")
	cmd.reload_pressed = edges.has("Reload")
	edges.clear()
	return cmd

func clear() -> void:
	held.clear()
	edges.clear()
