extends RefCounted

const Command = preload("res://player/command.gd")
# Negative codes denote mouse buttons. Each input has a single owner.
const DEFAULTS := {
	"Forward": KEY_W, "Back": KEY_S, "Left": KEY_A, "Right": KEY_D,
	"Jump": KEY_SPACE, "Walk": KEY_C, "Dodge": KEY_SHIFT, "Slide": KEY_CTRL, "Hover": KEY_ALT,
	"Hook": -MOUSE_BUTTON_RIGHT, "Zoom": KEY_F, "Fire": -MOUSE_BUTTON_LEFT, "Reload": KEY_R,
	"Previous": KEY_Q, "Carbine": KEY_1, "Shotgun": KEY_2, "Locator": KEY_3, "Blaster": KEY_4,
	"Cycle up": -MOUSE_BUTTON_WHEEL_UP, "Cycle down": -MOUSE_BUTTON_WHEEL_DOWN,
	"Reset": KEY_T, "Diagnostics": KEY_F3
}
const SLOTS := ["Carbine", "Shotgun", "Locator", "Blaster"]
const WHEEL_ACTIONS := ["Previous", "Carbine", "Shotgun", "Locator", "Blaster", "Cycle up", "Cycle down",
	"Dodge", "Reload", "Reset", "Diagnostics"]
const OPTIONS := ["toggle_hook", "toggle_zoom", "toggle_hover", "auto_hop"]
var bindings := DEFAULTS.duplicate()
var toggle_hook := false
var toggle_zoom := true
var toggle_hover := false
var auto_hop := false
var held := {}
var edges := {}
var _hook_on := false
var _zoom_on := false
var _hover_on := false
var _slot := 0
var _steps := 0

func restore_bindings(config: ConfigFile) -> void:
	for option: String in OPTIONS:
		set(option, config.get_value("controls", option, get(option)))
	var saved := {}
	if config.has_section("keys_v2"):
		for action: String in DEFAULTS:
			if config.has_section_key("keys_v2", action):
				saved[action] = config.get_value("keys_v2", action)
	elif config.has_section("keys"):
		# The previous version wrote every default to disk. Migrate only edits.
		var old := {"Sprint": KEY_SHIFT, "Ground roll": KEY_C, "Dive": KEY_CTRL,
			"Hook": KEY_F, "Zoom": -MOUSE_BUTTON_RIGHT}
		for key in config.get_section_keys("keys"):
			var code: int = config.get_value("keys", key)
			if code == old.get(key, DEFAULTS.get(key, 0)):
				continue
			if key == "Slide" and code == KEY_SHIFT:
				continue
			var action: String = {"Sprint": "Dodge", "Ground roll": "Dodge", "Dive": "Slide"}.get(key, key)
			if DEFAULTS.has(action) and (key != "Ground roll" or not saved.has(action)):
				saved[action] = code
	# Reserve custom codes before assigning the remaining defaults. A new action
	# may need to move when its default was already a player's custom binding.
	var used := {}
	var missing: Array[String] = []
	for action: String in DEFAULTS:
		var code: int = saved.get(action, 0)
		if code != 0 and not used.has(code) and allowed(action, code):
			bindings[action] = code
			used[code] = true
		else:
			missing.append(action)
	for action in missing:
		if not used.has(DEFAULTS[action]):
			bindings[action] = DEFAULTS[action]
			used[DEFAULTS[action]] = true
		else:
			bindings[action] = 0
	for action in missing:
		if bindings[action] != 0:
			continue
		for code in DEFAULTS.values():
			if not used.has(code) and allowed(action, code):
				bindings[action] = code
				used[code] = true
				break
	clear()

func save_bindings(config: ConfigFile) -> void:
	for action: String in bindings:
		config.set_value("keys_v2", action, bindings[action])
	for option: String in OPTIONS:
		config.set_value("controls", option, get(option))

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
		MOUSE_BUTTON_WHEEL_UP: return "Wheel up"
		MOUSE_BUTTON_WHEEL_DOWN: return "Wheel down"
		MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
		MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
	return "Mouse %d" % -key

func wheel(code: int) -> bool:
	return -code in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]

func allowed(action: String, code: int) -> bool:
	return not wheel(code) or action in WHEEL_ACTIONS

func bind(action: String, code: int) -> bool:
	var previous: Variant = bindings.find_key(code)
	if not allowed(action, code):
		return false
	if previous != null:
		if not allowed(previous, bindings[action]):
			return false
		bindings[previous] = bindings[action]
	bindings[action] = code
	clear()
	return true

func sample(event: InputEvent) -> String:
	var code := event_code(event)
	var action: Variant = bindings.find_key(code)
	if action == null or event.is_echo():
		return ""
	if not event.is_pressed():
		held.erase(action)
		return ""
	if not wheel(code):
		held[action] = true
	edges[action] = int(edges.get(action, 0)) + 1
	match action:
		"Carbine", "Shotgun", "Locator", "Blaster":
			_slot = SLOTS.find(action) + 1
			_steps = 0
		"Previous", "Cycle up": _steps -= 1
		"Cycle down": _steps += 1
	return action

func snapshot() -> Command:
	var cmd := Command.new()
	cmd.move = Vector2(int(held.has("Right")) - int(held.has("Left")),
		int(held.has("Back")) - int(held.has("Forward"))).limit_length()
	cmd.jump = edges.has("Jump")
	cmd.jump_held = held.has("Jump")
	cmd.auto_hop = auto_hop
	cmd.walk = held.has("Walk")
	cmd.dash_pressed = edges.has("Dodge")
	cmd.slide_pressed = edges.has("Slide")
	cmd.slide_held = held.has("Slide")
	if toggle_hook and int(edges.get("Hook", 0)) % 2 == 1:
		_hook_on = not _hook_on
	if toggle_zoom and int(edges.get("Zoom", 0)) % 2 == 1:
		_zoom_on = not _zoom_on
	if toggle_hover and int(edges.get("Hover", 0)) % 2 == 1:
		_hover_on = not _hover_on
	cmd.hook_pressed = edges.has("Hook") and (not toggle_hook or _hook_on)
	cmd.hook = _hook_on if toggle_hook else held.has("Hook") or cmd.hook_pressed
	cmd.hover_pressed = edges.has("Hover") and (not toggle_hover or _hover_on)
	cmd.hover = _hover_on if toggle_hover else held.has("Hover") or cmd.hover_pressed
	cmd.zoom = _zoom_on if toggle_zoom else held.has("Zoom")
	cmd.sprint = not cmd.walk and not cmd.zoom and cmd.move.y < 0 and -cmd.move.y >= absf(cmd.move.x)
	cmd.fire_pressed = edges.has("Fire")
	cmd.fire = held.has("Fire") or cmd.fire_pressed
	cmd.reload_pressed = edges.has("Reload")
	cmd.weapon_slot = _slot
	cmd.weapon_steps = _steps
	_slot = 0
	_steps = 0
	edges.clear()
	return cmd

func cancel_hook() -> void:
	_hook_on = false
	held.erase("Hook")
	edges.erase("Hook")

func cancel_hover() -> void:
	_hover_on = false

func clear() -> void:
	held.clear()
	edges.clear()
	_hook_on = false
	_zoom_on = false
	_hover_on = false
	_slot = 0
	_steps = 0
