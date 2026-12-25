extends RefCounted

# A demonstration, independent of pilot replays. Each frame starts with what was
# observable BEFORE the following commands, including their camera movements.
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Build = preload("res://run/build.gd")
const Weapon = preload("res://combat/weapon.gd")
const Walker = preload("res://player/walker.gd")
const Observation = preload("res://tools/human_observation.gd")
const Video = preload("res://tools/human_video.gd")
const DIRECTORY := "user://human_runs"
const STRIDE := 8
# The grapple's two keep their places, always up, to match older recordings.
const BUTTONS := ["jump", "jump_held", "sprint", "dash_pressed", "auto_hop",
	"hook", "hook_pressed", "fire", "fire_pressed", "reload_pressed", "slide_pressed",
	"slide_held", "hover", "hover_pressed", "jump_hover", "exploit"]

signal status(message: String, failed: bool)

var _file: FileAccess
var _video: Video
var _path := ""
var _id := ""
var _started_ms := 0
var _shown := -1
var _tick := 0
var _frames := 0
var _choices := 0
var _damage := 0
var _assisted := false
var _aided_frame := false
var _stepping := false
var _look := Vector2.ZERO
var _state := {}
var _actions: Array = []
var _events: Array = []

static func open_folder() -> bool:
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK:
		return false
	return OS.shell_open(ProjectSettings.globalize_path(DIRECTORY)) == OK

static func _settings(resource: Resource) -> Dictionary:
	var values := {}
	for property in resource.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values[property.name] = resource.get(property.name)
	return values

func active() -> bool:
	return _file != null

func _ms() -> int:
	return Time.get_ticks_msec() - _started_ms

func capture(view: Viewport) -> void:
	if _video:
		_video.capture(view, _ms())

# Real time, including menus, so the overlay stays in sync with a screen capture.
func show_time() -> void:
	var tenths := floori(_ms() / 100.0)
	if tenths != _shown:
		_shown = tenths
		var filming := _video != null and _video.running()
		var mode := "AI REC + VIDEO" if filming else "AI REC   NO VIDEO"
		status.emit("%s   %s    %02d:%02d.%d" % [mode, _id, floori(tenths / 600.0),
			floori(tenths / 10.0) % 60, tenths % 10], not filming)

func start(game) -> void:
	_tick = 0
	_frames = 0
	_choices = 0
	_damage = 0
	_assisted = game.run.assisted()
	_aided_frame = false
	_stepping = false
	_state.clear()
	_actions.clear()
	_events.clear()
	_look = _angles(game)
	_started_ms = Time.get_ticks_msec()
	_shown = -1
	var stamp := Time.get_datetime_string_from_system(true) + "Z"
	var key := "%s-%d-%d" % [stamp.replace(":", "-"), OS.get_process_id(), Time.get_ticks_usec()]
	_id = "%06X" % (hash(key) & 0xffffff)
	_path = DIRECTORY.path_join(key + "-" + _id)
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK or FileAccess.file_exists(_path + ".partial") \
			or FileAccess.file_exists(_path + ".jsonl"):
		_failed()
		return
	_file = FileAccess.open(_path + ".partial", FileAccess.WRITE)
	if not _file:
		_failed()
		return
	for enemy in game.enemies:
		track(enemy)
	_write({"type": "start", "format": 1, "source": "human_solo", "id": _id,
		"version": ProjectSettings.get_setting("application/config/version"),
		"engine": Engine.get_version_info().string, "utc": stamp,
		"seed": game.run_seed, "code": game.run.code(), "pool": game.run_pool,
		"tier": game.encounter_tier, "weapon": Weapon.NAMES[game.weapon.kind],
		"difficulty_override": game.run.difficulty_override,
		"setup": _settings(game.tune), "motion": _settings(game.motion),
		"chosen_seed": game.chosen_code != "", "invulnerable": game.menu.immortal,
		"unlimited_ammo": game.menu.unlimited, "unlimited_hover": game.menu.unlimited_hover,
		"pad_assist": game.controls.pad_assist, "pad_speed": game.controls.pad_speed,
		"grapple": false, "class": game.run.build.class_id,
		"toggle_hover": game.controls.toggle_hover,
		"assisted": _assisted, "hz": Engine.physics_ticks_per_second, "stride": STRIDE,
		"buttons": BUTTONS, "columns": ["move_x", "move_y", "buttons", "yaw", "pitch",
			"recoil", "weapon_slot", "weapon_steps", "turn", "tilt", "pad", "ms"]}, true)
	if active():
		_video = Video.new()
		if not _video.begin(_path, _started_ms):
			_video = null
			push_warning("AI video unavailable. Check that FFmpeg is on PATH or set FFMPEG.")
		show_time()

func _angles(game) -> Vector2:
	return Vector2(game.cam.yaw, game.cam.pitch + game.cam.recoil)

func before_step(game, cmd: Command) -> void:
	_assisted = _assisted or game.run.assisted()
	_stepping = not game.run.halted()
	if not _stepping:
		if cmd.choice > 0:
			_choice(game, cmd.choice)
		return
	_aided_frame = _aided_frame or game.run.practice_aids()
	if _state.is_empty():
		# On resume the camera may already have moved. Keep this one command
		# separate so a learner can discard it without losing the next seven.
		_state = Observation.capture(game)
		_state["resumed"] = true
	var mask := 0
	for i in BUTTONS.size():
		if cmd.get(BUTTONS[i]):
			mask |= 1 << i
	var change := _angles(game) - _look
	_actions.append([cmd.move.x, cmd.move.y, mask, game.cam.yaw, game.cam.pitch,
		game.cam.recoil, cmd.weapon_slot, cmd.weapon_steps, wrapf(change.x, -PI, PI),
		change.y, int(game.controls.pad), _ms()])

func after_step(game) -> void:
	if _stepping:
		var p: Walker = game.player
		if p.jump_number != Walker.Jump.NONE:
			_events.append([_tick, "jump", Walker.Jump.keys()[p.jump_number]])
		if p.dash_started:
			_events.append([_tick, "ground_dash" if p.dash_grounded else "air_dash"])
		_tick += 1
		_stepping = false
		if _actions.size() >= STRIDE or game.run.halted() or _state.has("resumed"):
			_commit()
	if game.run.finished():
		finish(game, "won" if game.run.state == game.run.State.WON else "lost")
	elif active() and not game.run.halted():
		# Sample here, before mouse or stick input can change the next view.
		_look = _angles(game)
		if _state.is_empty():
			_state = Observation.capture(game)

func _choice(game, index: int) -> void:
	var run = game.run
	var cards: Array = run.offer
	var kind := "upgrade"
	# Studio compares these with the catalogue, so later card edits stay separate.
	var shown := {}
	if not run.contracts.is_empty():
		kind = "contract"
		cards = []
		for card in run.contracts:
			cards.append({"agent": card.agent, "hard": card.hard, "focus": card.focus})
	elif run.evolving:
		# Only what the build could still take. Keeping the points is always open.
		kind = "evolution"
		cards = []
		var picked: String = Build.Evolutions.SLOTS[index - 1] if index <= Build.Evolutions.SLOTS.size() else "keep"
		for slot in Build.Evolutions.SLOTS:
			if run.build.can_evolve(slot):
				cards.append("evolve/" + slot)
		cards.append("evolve/keep")
		index = cards.find("evolve/" + picked) + 1
		if index == 0:
			return
	if index > cards.size():
		return
	if kind == "upgrade":
		for id: String in cards:
			shown[id] = Build.Catalogue.DATA[id]
	_choices += 1
	_write({"type": "choice", "tick": _tick, "ms": _ms(), "space": run.space, "kind": kind,
		"aided": run.practice_aids(),
		"levels": run.build.levels, "tiers": run.build.tiers, "level": run.experience.level, "hp": game.player.health,
		"options": cards, "cards": shown, "selected": index - 1}, true)

func track(enemy: Enemy) -> void:
	enemy.health_lost.connect(_health_lost.bind(enemy))

func _health_lost(amount: int, enemy: Enemy) -> void:
	if _stepping:
		_damage += amount
		_events.append([_tick, "damage", enemy.entity_id, amount, enemy.hp])

func hurt(amount: int, source: String) -> void:
	if _stepping:
		_events.append([_tick, "hurt", amount, source])

func fired(shot: Weapon.Shot) -> void:
	if _stepping:
		var target := shot.impacts[0].aimed_at
		_events.append([_tick, "fire", shot.sequence, Weapon.NAMES[shot.kind],
			Observation.xyz(shot.heading), target.entity_id if is_instance_valid(target) else null])

func landed(shot: Weapon.Shot, _origin: Vector3) -> void:
	if _stepping:
		for target in shot.hits:
			_events.append([_tick, "hit", shot.sequence, target.entity_id, shot.hits[target].counts])

func _commit() -> void:
	if _actions.is_empty():
		return
	_frames += 1
	_write({"type": "frame", "tick": _tick - _actions.size(), "state": _state,
		"aided": _aided_frame,
		"actions": _actions, "events": _events}, _frames % 30 == 0)
	_aided_frame = false
	_state = {}
	_actions.clear()
	_events.clear()

func interrupt() -> void:
	if active() and not _state.is_empty():
		_commit()
		_state = {}
		_write({"type": "pause", "tick": _tick, "ms": _ms()}, true)

func finish(game, reason: String) -> void:
	if not active():
		return
	_commit()
	if not active():
		return
	var ms := _ms()
	var video := _video.finish(ms) if _video else {"saved": false}
	_video = null
	var run = game.run
	_write({"type": "end", "reason": reason, "ms": ms, "video": video, "ticks": _tick, "frames": _frames,
		"developer_changed": run.developer_changed,
		"choices": _choices, "assisted": _assisted or run.assisted(), "space": run.space,
		"elapsed": run.elapsed, "hp": game.player.health, "kills": run.kills,
		"damage_dealt": _damage, "damage_taken": run.damage_taken, "killer": run.killer,
		"shots": game.weapon.shots, "hits": run.shots_hit, "cores": run.core_hits,
		"levels": run.build.levels, "tiers": run.build.tiers, "level": run.experience.level}, true)
	if not active():
		return
	_file.close()
	_file = null
	if DirAccess.rename_absolute(_path + ".partial", _path + ".jsonl") != OK:
		_failed()
	elif video.saved:
		status.emit("AI DATA + VIDEO SAVED    " + _id, false)
	else:
		status.emit("AI DATA SAVED   NO VIDEO    " + _id, true)

func _write(row: Dictionary, flush := false) -> void:
	if not active():
		return
	if not _file.store_buffer((JSON.stringify(row, "", false) + "\n").to_utf8_buffer()):
		_failed()
		return
	if flush:
		_file.flush()
	if _file.get_error() != OK:
		_failed()

func _failed() -> void:
	if _video:
		_video.finish(_ms())
		_video = null
	if _file:
		_file.close()
		_file = null
	_stepping = false
	push_warning("Could not save AI training data at " + _path)
	status.emit("AI RECORDING FAILED", true)
