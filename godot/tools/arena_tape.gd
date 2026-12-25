extends RefCounted

# Version 3, for runs through the Spaces. The weapon byte also holds a choice in its high bits.
# New actions go at the end, where older recordings have a clear bit. The two
# empty ones were the grapple.
# Little endian, 120 Hz. Header (24 bytes), then one record
# per tick (19 bytes) interleaved with a state fingerprint every second.
const Command = preload("res://player/command.gd")
const MAGIC := "VGR3"
const HEADER := 24
const ACTIONS := [
	"jump", "jump_held", "dash_pressed", "slide_pressed", "slide_held",
	"", "", "hover", "hover_pressed", "fire", "fire_pressed",
	"reload_pressed", "sprint", "exploit",
]
# The evolution screen has a slot on each key, and one more to keep the points.
const CHOICES := 5
var file: FileAccess
var tier: int
var goal: int
var variation: int
var ticks: int

func record(path: String, level: int, rounds: int, style: int) -> bool:
	tier = level
	goal = rounds
	variation = style
	file = FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_32(level)
	file.store_32(rounds)
	file.store_64(style)
	file.store_32(0)
	return file.get_position() == HEADER and file.get_error() == OK

func open_replay(path: String) -> bool:
	file = FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < HEADER or file.get_buffer(4).get_string_from_ascii() != MAGIC:
		return false
	tier = file.get_32()
	goal = file.get_32()
	variation = file.get_64()
	ticks = file.get_32()
	@warning_ignore("integer_division")
	var expected := HEADER + ticks * 19 + (ticks / 120) * 4
	return tier <= 5 and goal > 0 and goal <= 17 and ticks > 0 and file.get_length() == expected

func write(cmd: Command, mouse: Vector2) -> void:
	file.store_float(mouse.x)
	file.store_float(mouse.y)
	file.store_float(cmd.move.x)
	file.store_float(cmd.move.y)
	var mask := 0
	for i in ACTIONS.size():
		if ACTIONS[i] != "":
			mask |= int(cmd.get(ACTIONS[i])) << i
	file.store_16(mask)
	file.store_8(cmd.weapon_slot | cmd.choice << 4)

func read(game) -> Command:
	var cmd := Command.new()
	var mouse := Vector2(file.get_float(), file.get_float())
	cmd.move = Vector2(file.get_float(), file.get_float())
	var mask := file.get_16()
	for i in ACTIONS.size():
		if ACTIONS[i] != "":
			cmd.set(ACTIONS[i], bool(mask & (1 << i)))
	# The Exploit once shared the grapple's button.
	cmd.exploit = cmd.exploit or bool(mask & 1 << ACTIONS.find("") + 1)
	var picks := file.get_8()
	cmd.weapon_slot = picks & 15
	cmd.choice = picks >> 4
	if not mouse.is_finite() or not cmd.move.is_finite() or cmd.move.length_squared() > 1.001 \
			or cmd.weapon_slot > 4 or cmd.choice > CHOICES or mask >> ACTIONS.size() != 0:
		return null
	game.cam.look(mouse, game.tune)
	return cmd

func close(recorded: int) -> bool:
	var ok := file.get_error() == OK
	if recorded:
		@warning_ignore("integer_division")
		ok = ok and file.get_position() == HEADER + recorded * 19 + (recorded / 120) * 4
		file.seek(HEADER - 4)
		file.store_32(recorded)
		file.flush()
		ok = ok and file.get_error() == OK
	file.close()
	return ok
