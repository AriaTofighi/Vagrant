extends RefCounted

const Command = preload("res://player/command.gd")
# Negative codes denote mouse buttons. Each input has a single owner.
const DEFAULTS := {
	"Forward": KEY_W, "Back": KEY_S, "Left": KEY_A, "Right": KEY_D,
	"Jump": KEY_SPACE, "Dodge": KEY_SHIFT, "Slide": KEY_CTRL,
	"Exploit 2": -MOUSE_BUTTON_RIGHT, "Hover": KEY_F, "Fire": -MOUSE_BUTTON_LEFT, "Reload": KEY_R, "Exploit": KEY_E,
	"Previous": KEY_Q, "Carbine": KEY_1, "Shotgun": KEY_2, "Bow": KEY_3, "Blaster": KEY_4,
	"Cycle up": -MOUSE_BUTTON_WHEEL_UP, "Cycle down": -MOUSE_BUTTON_WHEEL_DOWN,
	"Build": KEY_TAB, "Reset": KEY_T, "Diagnostics": KEY_F3
}
const SLOTS := ["Carbine", "Shotgun", "Bow", "Blaster"]
const WHEEL_ACTIONS := ["Previous", "Carbine", "Shotgun", "Bow", "Blaster", "Cycle up", "Cycle down",
	"Dodge", "Reload", "Reset", "Diagnostics"]
const OPTIONS := ["toggle_hover", "jump_hover", "auto_hop", "pad_speed", "pad_assist"]
# The controller layout. Everything a fight needs sits under the fingers that
# are not on the sticks.
const PAD := {
	JOY_BUTTON_A: "Jump", JOY_BUTTON_B: "Slide", JOY_BUTTON_X: "Reload", JOY_BUTTON_Y: "Cycle down",
	JOY_BUTTON_LEFT_SHOULDER: "Dodge", JOY_BUTTON_RIGHT_SHOULDER: "Hover", JOY_BUTTON_BACK: "Reset", JOY_BUTTON_RIGHT_STICK: "Build",
	JOY_BUTTON_LEFT_STICK: "Exploit",
	JOY_BUTTON_DPAD_UP: "Carbine", JOY_BUTTON_DPAD_RIGHT: "Shotgun",
	JOY_BUTTON_DPAD_DOWN: "Bow", JOY_BUTTON_DPAD_LEFT: "Blaster",
}
const PAD_TRIGGERS := {JOY_AXIS_TRIGGER_LEFT: "Exploit 2", JOY_AXIS_TRIGGER_RIGHT: "Fire"}
const PAD_NAMES := {
	"Jump": "A", "Slide": "B", "Reload": "X", "Cycle down": "Y", "Dodge": "LB", "Hover": "RB", "Exploit 2": "LT", "Fire": "RT", "Exploit": "Left stick",
	"Reset": "Back", "Build": "Right stick", "Carbine": "D-pad up", "Shotgun": "D-pad right", "Bow": "D-pad down", "Blaster": "D-pad left",
}
# A trigger counts as pressed past the first value and released below the second.
const TRIGGER_ON := 0.45
const TRIGGER_OFF := 0.30
const DEAD_MOVE := 0.28
const DEAD_LOOK := 0.12
# Degrees a second at full tilt. Up and down are slower, for steadier aim.
const LOOK_RATE := Vector2(290, 190)
const LOOK_CURVE := 1.9
var bindings := DEFAULTS.duplicate()
var toggle_hover := false
# Jump also hovers in midair. The Hover key works either way.
var jump_hover := true
var auto_hop := false
var pad_speed := 1.0
var pad_assist := true
# The last thing touched was a controller, so prompts name its buttons.
var pad := false
var stick := Vector2.ZERO
var look_stick := Vector2.ZERO
var _triggers := {}
var held := {}
var edges := {}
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
		# The Bow took the Locator's place.
		if not saved.has("Bow") and config.has_section_key("keys_v2", "Locator"):
			saved["Bow"] = config.get_value("keys_v2", "Locator")
		# The grapple's button became a second one for the Exploit.
		if not saved.has("Exploit 2") and config.has_section_key("keys_v2", "Hook"):
			saved["Exploit 2"] = config.get_value("keys_v2", "Hook")
		# Hover took over the key that used to aim.
		if not saved.has("Hover") and config.has_section_key("keys_v2", "Zoom"):
			saved["Hover"] = config.get_value("keys_v2", "Zoom")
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
			var action: String = {"Sprint": "Dodge", "Ground roll": "Dodge", "Dive": "Slide", "Zoom": "Hover", "Hook": "Exploit 2"}.get(key, key)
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
	if action == "Hover" and jump_hover:
		action = "Jump"
	# Show the quicker of its two buttons.
	if action == "Exploit":
		action = "Exploit 2"
	return PAD_NAMES[action] if pad and PAD_NAMES.has(action) else key_label(action)

func key_label(action: String) -> String:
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

# Remember which device is in use. Tiny stick or mouse drift does not count.
func notice(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		pad = true
	elif event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 2.0):
		pad = false

# Sticks and triggers report their position, so follow them even in menus.
func track_sticks(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_LEFT_X: stick.x = event.axis_value
			JOY_AXIS_LEFT_Y: stick.y = event.axis_value
			JOY_AXIS_RIGHT_X: look_stick.x = event.axis_value
			JOY_AXIS_RIGHT_Y: look_stick.y = event.axis_value

func release_sticks() -> void:
	stick = Vector2.ZERO
	look_stick = Vector2.ZERO
	_triggers.clear()

# Returns the action when a trigger is first pressed.
func _pull(event: InputEventJoypadMotion) -> String:
	if not PAD_TRIGGERS.has(event.axis):
		return ""
	var action: String = PAD_TRIGGERS[event.axis]
	if _triggers.has(event.axis):
		if event.axis_value < TRIGGER_OFF:
			_triggers.erase(event.axis)
			held.erase(action)
		return ""
	if event.axis_value < TRIGGER_ON:
		return ""
	_triggers[event.axis] = true
	return action

# Degrees to turn this frame. Small tilts are fine and full tilt is fast.
func look(dt: float) -> Vector2:
	var tilt := look_stick.length()
	if tilt <= DEAD_LOOK:
		return Vector2.ZERO
	var amount := pow(clampf((tilt - DEAD_LOOK) / (0.96 - DEAD_LOOK), 0.0, 1.0), LOOK_CURVE)
	return look_stick / tilt * amount * LOOK_RATE * pad_speed * dt

func sample(event: InputEvent) -> String:
	if event is InputEventJoypadMotion:
		var pulled := _pull(event)
		return _press(pulled, true) if pulled != "" else ""
	if event is InputEventJoypadButton:
		var button: String = PAD.get(event.button_index, "")
		if button == "":
			return ""
		if not event.pressed:
			held.erase(button)
			return ""
		return _press(button, button != "Cycle down")
	var code := event_code(event)
	var action: Variant = bindings.find_key(code)
	if action == null or event.is_echo():
		return ""
	if not event.is_pressed():
		held.erase(action)
		return ""
	return _press(action, not wheel(code))

func _press(action: String, hold: bool) -> String:
	if hold:
		held[action] = true
	edges[action] = int(edges.get(action, 0)) + 1
	match action:
		"Carbine", "Shotgun", "Bow", "Blaster":
			_slot = SLOTS.find(action) + 1
			_steps = 0
		"Previous", "Cycle up": _steps -= 1
		"Cycle down": _steps += 1
	return action

func snapshot() -> Command:
	var cmd := Command.new()
	cmd.move = Vector2(int(held.has("Right")) - int(held.has("Left")),
		int(held.has("Back")) - int(held.has("Forward"))).limit_length()
	# There is no walk, so any clear tilt is a full run.
	if cmd.move == Vector2.ZERO and stick.length() > DEAD_MOVE:
		cmd.move = stick.normalized()
	cmd.jump = edges.has("Jump")
	cmd.jump_held = held.has("Jump")
	cmd.auto_hop = auto_hop
	cmd.jump_hover = jump_hover
	cmd.dash_pressed = edges.has("Dodge")
	cmd.slide_pressed = edges.has("Slide")
	cmd.slide_held = held.has("Slide")
	cmd.exploit = edges.has("Exploit") or edges.has("Exploit 2")
	if toggle_hover and int(edges.get("Hover", 0)) % 2 == 1:
		_hover_on = not _hover_on
	cmd.hover = _hover_on if toggle_hover else held.has("Hover")
	cmd.hover_pressed = edges.has("Hover") and cmd.hover
	cmd.sprint = cmd.move.y < 0 and -cmd.move.y >= absf(cmd.move.x)
	cmd.fire_pressed = edges.has("Fire")
	cmd.fire = held.has("Fire") or cmd.fire_pressed
	cmd.reload_pressed = edges.has("Reload")
	cmd.weapon_slot = _slot
	cmd.weapon_steps = _steps
	_slot = 0
	_steps = 0
	edges.clear()
	return cmd

# Ends a toggled hover. A held key is left alone.
func cancel_hover() -> void:
	_hover_on = false

# Stop whatever the mouse buttons are doing, except holding the build open.
func let_go() -> void:
	for action: String in bindings:
		if bindings[action] < 0 and action != "Build":
			held.erase(action)
			edges.erase(action)

func clear() -> void:
	held.clear()
	edges.clear()
	_hover_on = false
	_slot = 0
	_steps = 0
