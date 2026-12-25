extends VBoxContainer

# The Co-op page of the main menu. First how to get into a session, then who is
# in it. The host starts the run.
const Pause = preload("res://ui/pause.gd")
const Weapon = preload("res://combat/weapon.gd")
const Unlocks = preload("res://run/unlocks.gd")
const Coop = preload("res://network/coop.gd")
const ClassChoice = preload("res://ui/class_choice.gd")
const WebRTCTransport = preload("res://network/webrtc_transport.gd")

signal back

var game
var coop: Coop
var starting_class := ClassChoice.new()
var weapon := OptionButton.new()
var tier := OptionButton.new()
var address := LineEdit.new()
var host_button := Button.new()
var join_button := Button.new()
var back_button := Button.new()
var start_button := Button.new()
var leave_button := Button.new()
var copy_button := Button.new()
var _joining := HBoxContainer.new()
var _entry := HBoxContainer.new()
var _tier_row: HBoxContainer
var _address_row: HBoxContainer
var _party := HBoxContainer.new()
var _seats: Array[Label] = []
var _note := Label.new()
var _waiting := false

func setup(world) -> void:
	game = world
	coop = game.coop
	for title in Weapon.NAMES:
		weapon.add_item(title)
	for level in Pause.DifficultyProfile.MAX_TIER + 1:
		tier.add_item(Pause.DifficultyProfile.label(level))
	for picker: OptionButton in [weapon, tier]:
		picker.fit_to_longest_item = false
	add_child(starting_class)
	_field("Starting weapon", weapon)
	_tier_row = _field("Enemy difficulty", tier)
	address.placeholder_text = "Code or address"
	address.max_length = 64
	_address_row = _field("Join", address)
	for i in Coop.Connection.MAX_PLAYERS:
		var seat := Label.new()
		seat.size_flags_horizontal = SIZE_EXPAND_FILL
		_party.add_child(seat)
		_seats.append(seat)
	add_child(_party)
	add_child(_entry)
	add_child(_joining)
	_action(_entry, host_button, "Host", _host, true)
	_action(_entry, join_button, "Join", _join)
	_action(_entry, back_button, "Back    Esc", go_back)
	_action(_joining, start_button, "Start run", func() -> void: coop.launch(), true)
	_action(_joining, copy_button, "Copy code", _copy)
	_action(_joining, leave_button, "Leave    Esc", go_back)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", Pause.PAPER)
	add_child(_note)
	weapon.item_selected.connect(func(index: int) -> void: game.starting_weapon = index as Weapon.Kind)
	tier.item_selected.connect(func(index: int) -> void: coop.wanted_tier = index)
	address.text_submitted.connect(func(_text: String) -> void: _join())
	coop.lobby_changed.connect(refresh)
	coop.closed.connect(func(reason: String) -> void:
		_waiting = false
		refresh()
		_note.text = reason)
	refresh()

func _field(caption: String, picker: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	add_child(row)
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(picker)
	return row

func _action(row: HBoxContainer, button: Button, caption: String, action: Callable, primary := false) -> void:
	button.text = caption.to_upper()
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	if primary:
		button.theme_type_variation = "Primary"
	button.pressed.connect(action)
	row.add_child(button)

# Share the dropdown and focus styles with Settings, and show what is unlocked.
func configure() -> void:
	theme = game.menu.theme
	var limit: int = game.tier_limit()
	for level in tier.item_count:
		tier.set_item_disabled(level, level > limit)
	if tier.selected > limit:
		tier.select(limit)
	for i in weapon.item_count:
		var open: bool = game.unlocks.has_gun(Weapon.NAMES[i])
		weapon.set_item_disabled(i, not open)
		if not open and weapon.selected == i:
			weapon.select(0)

func open() -> void:
	configure()
	_note.text = ""
	refresh()
	show()
	(host_button if not coop.online else (start_button if coop.hosting else leave_button)).grab_focus()

# Esc leaves the session first, and then the page.
func go_back() -> void:
	if coop.online:
		_waiting = false
		coop.leave()
		_note.text = ""
		refresh()
		host_button.grab_focus()
	else:
		back.emit()

func say(words: String) -> void:
	_note.text = words

func _host() -> void:
	_choose()
	var error := coop.host()
	if error != OK:
		_note.text = "Could not host. Another program may be using port %d." % Coop.PORT
		return
	refresh()
	start_button.grab_focus()

func _join() -> void:
	var to := address.text.strip_edges()
	if to == "":
		_note.text = "Type the code that the host sees on this page."
		address.grab_focus()
		return
	_choose()
	if coop.join(to) != OK:
		_note.text = "Could not reach that address."
		return
	_waiting = true
	refresh()
	leave_button.grab_focus()

func _copy() -> void:
	DisplayServer.clipboard_set(WebRTCTransport.show_code(coop.code()))
	copy_button.text = "COPIED"

func _choose() -> void:
	game.starting_weapon = maxi(0, weapon.selected) as Weapon.Kind
	game.starting_class = starting_class.class_id
	coop.wanted_tier = maxi(0, tier.selected)

func refresh() -> void:
	var inside := coop.online
	_entry.visible = not inside
	_joining.visible = inside
	_address_row.visible = not inside
	_tier_row.visible = not inside or coop.hosting
	start_button.visible = coop.hosting
	copy_button.visible = coop.hosting and coop.code() != ""
	copy_button.text = "COPY CODE"
	_party.visible = inside
	if inside and not coop.slots.is_empty():
		_waiting = false
	var mine := coop.my_number() if inside else 0
	for i in _seats.size():
		var taken := i < coop.slots.size()
		_seats[i].text = ("You" if i + 1 == mine else "Player %d" % (i + 1)) if taken else "Open"
		_seats[i].add_theme_color_override("font_color", Coop.TINTS[i] if taken else Pause.MUTED.darkened(.35))
	if not inside:
		return
	if _waiting:
		_note.text = "Connecting…"
	elif coop.hosting and coop.code() != "":
		_note.text = "Your code: %s\nFriends type it on this page to join." % WebRTCTransport.show_code(coop.code())
	elif coop.hosting and not coop.by_address:
		_note.text = "Getting a code…"
	elif coop.hosting:
		_note.text = "No code, because the join server did not answer. On the same network, friends can join at %s" % "  or  ".join(local_addresses())
	else:
		_note.text = "Waiting for the host to start."

# Addresses that other computers on the same network can use.
static func local_addresses() -> Array[String]:
	var found: Array[String] = []
	for each in IP.get_local_addresses():
		if each.count(".") == 3 and not each.begins_with("127.") and not each.begins_with("169.254."):
			found.append(each)
	return found.slice(0, 3)

# Sizes in whole pixels for the current window, set by the menu.
func layout(px: Callable) -> void:
	add_theme_constant_override("separation", px.call(16))
	for row in get_children():
		if row is HBoxContainer:
			row.add_theme_constant_override("separation", px.call(16))
	starting_class.layout(px)
	for picker: Control in [weapon, tier, address]:
		picker.custom_minimum_size = Vector2(px.call(310), px.call(50))
	for button: Button in [host_button, join_button, back_button, start_button, copy_button, leave_button]:
		button.custom_minimum_size.y = px.call(54)
	_note.custom_minimum_size.x = px.call(530)
	size = Vector2(px.call(530), 0)
