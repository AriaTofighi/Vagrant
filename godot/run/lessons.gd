extends RefCounted

# The moves worth knowing, shown one at a time as a key and a word. Each goes
# for good once the player has done it.
const SAVE := "user://learned-v1.dat"
# Control, then the word beside it, in the order they come up.
const MOVES: Array[Array] = [
	["dash", "Dodge", "Dash"],
	["exploit", "Exploit", "Exploit"],
	["hover", "Hover", "Hover"],
	["kick", "Jump", "Kick off"],
	["slide", "Slide", "Slide"],
	["dive", "Slide", "Dive"],
	["build", "Build", "Your upgrades"],
]
# Seconds between one lesson and the next.
const GAP := 2.5
# Upgrades owned before the list is worth a look.
const BUILD_WORTH := 3

# Empty never saves.
var path := ""
var known: Array[String] = []
# The lesson on screen, as an entry of MOVES, or empty.
var now: Array = []
# How far it has faded in, and out again after it was done.
var shown := 0.0
var done := 0.0
var _rest := GAP
# The Exploit as it was last step, to notice when the player uses it.
var _charges := 0
var _wait := INF

func load_data(from := SAVE) -> void:
	path = from
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	var data = file.get_var(false) if file else null
	if data is Array:
		for id in data:
			if id is String and not known.has(id):
				known.append(id)

func _learn(id: String) -> void:
	if known.has(id):
		return
	known.append(id)
	if not now.is_empty() and now[0] == id:
		done = 1.0
	if path != "":
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_var(known, false)

# The run's Exploit is only taught when it is passed in.
func tick(dt: float, player, build_open: bool, pieces: int, exploit = null) -> void:
	if exploit and _used(exploit):
		_learn("exploit")
	if player.dash_started:
		_learn("dash")
	if player.hovering:
		_learn("hover")
	if player.jump_number == player.Jump.WALL:
		_learn("kick")
	if player.sliding:
		_learn("slide")
	if player.diving:
		_learn("dive")
	if build_open:
		_learn("build")
	if done > 0.0:
		done -= dt * 2.0
		if done <= 0.0:
			now = []
			_rest = GAP
		return
	if now.is_empty():
		shown = 0.0
		_rest -= dt
		if _rest > 0.0:
			return
		for move in MOVES:
			if not known.has(move[0]) and _fits(move[0], player, pieces, exploit):
				now = move
				break
		return
	shown = minf(1.0, shown + dt * 4.0)

# Using a charge takes one away or, if one came back in the same step, starts
# the wait over. Nothing else does either while a charge is missing.
func _used(exploit) -> bool:
	var spent: bool = exploit.charges < exploit.most() and (exploit.charges < _charges
		or (exploit.charges == _charges and exploit.rest > _wait))
	_charges = exploit.charges
	_wait = exploit.rest
	return spent

# Only bring something up when it can be done.
func _fits(id: String, player, pieces: int, exploit) -> bool:
	match id:
		"exploit": return exploit != null and exploit.charges > 0
		"kick": return not player.is_on_floor() and player.wall_distance > 0.0
		"hover", "dive": return not player.is_on_floor()
		"slide": return player.is_on_floor()
		"build": return pieces >= BUILD_WORTH
	return true
