extends RefCounted

# One input stream, shared by the command line, renderer and in-game viewer.
const Practice = preload("res://practice.gd")
const Pilot = preload("res://tools/arena_pilot.gd")
const Aim = preload("res://tools/pilot_aim.gd")
const Skill = preload("res://tools/pilot_skill.gd")
const Imitation = preload("res://tools/imitation.gd")
const PROFILES := Skill.PROFILES + Imitation.PROFILES
const Style = preload("res://tools/pilot_style.gd")
const Tape = preload("res://tools/arena_tape.gd")
const Weapon = preload("res://combat/weapon.gd")
const Command = preload("res://player/command.gd")
const HZ := 120
const CLEARED := "Cleared"
const LOST := "Defeated"
const STALLED := "Stalled"
const STOPPED := "Stopped"
const DIVERGED := "Replay mismatch"
const WRITE_ERROR := "Recording failed"

var game: Practice
var pilot: Pilot
var tape := Tape.new()
var profile := Skill.DEFAULT
var starting_weapon := int(Weapon.Kind.CARBINE)
var policy: Imitation
var error := ""
# How a trained pilot plays, and the moves it has to do without.
var style: Style
var replay := false
var ticks := 0
var shots := 0
var hits := 0
var damage := 0
var exploits := 0
var total := 0
var result := ""
var stats := {}
var _last_kill := 0
var _cleared_at := -1
var _path := ""
var _expected := {}
# What to credit when a shot in the air lands, by shot number.
var _flying := {}

func record(base: String, style: String, variation: int, goal: int, tier: int, save: bool,
		weapon_index := -1) -> bool:
	if style not in PROFILES or goal < 1 or goal > Practice.Hunt.rounds() or tier < 0 or tier > 5:
		return false
	if weapon_index < -1 or weapon_index >= Weapon.NAMES.size():
		error = "Choose a valid weapon."
		return false
	profile = style
	starting_weapon = maxi(0, weapon_index)
	if profile in Imitation.PROFILES:
		policy = Imitation.new()
		if not policy.load_policy(variation, profile, weapon_index):
			error = "No model ready. Finish a recorded Solo run and allow time for training."
			return false
		starting_weapon = policy.weapon
	if save:
		if FileAccess.file_exists(base + ".bin") or FileAccess.file_exists(base + ".json"):
			return false
		_path = base
		return tape.record(base + ".bin", tier, goal, variation)
	tape.variation = variation
	tape.goal = goal
	tape.tier = tier
	return true

static func metadata(base: String) -> Dictionary:
	if FileAccess.file_exists(base + ".json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if parsed is Dictionary:
			return parsed
	return {}

func playback(base: String) -> bool:
	replay = true
	if not tape.open_replay(base + ".bin"):
		return false
	_expected = metadata(base)
	# The game no longer has the grapple that older recordings relied on.
	if _expected.get("grapple", true):
		return false
	profile = str(_expected.get("profile", "Recorded"))
	# Standard recordings made before weapon selection always used the Carbine.
	starting_weapon = clampi(int(_expected.get("weapon", Weapon.Kind.CARBINE)), 0, Weapon.NAMES.size() - 1)
	return true

func begin(world: Practice) -> void:
	game = world
	game.set_physics_process(false)
	game.set_process_input(false)
	game.menu.select_mode(Practice.Pause.PracticeMode.ARENA)
	game.menu.practice_tier = tape.tier
	game.run_seed = tape.variation
	# Replays need the original loadout but never need the model itself.
	game.starting_weapon = starting_weapon as Weapon.Kind
	if policy:
		game.run_pool = policy.pool
	elif replay and profile in Imitation.PROFILES:
		game.run_pool = int(_expected.get("pool", game.run_pool))
	game.reset()
	game.cam.update_fov(game.tune)
	game.shot_fired.connect(_on_shot)
	game.rounds.landed.connect(_on_landed)
	if not replay:
		pilot = Pilot.new(game, tape.variation, Skill.DEFAULT if policy else profile, style)
		pilot.imitation = policy
		if policy:
			policy.configure(pilot.aim)

func _on_landed(shot: Weapon.Shot, _at: Vector3) -> void:
	if shot.hits.is_empty() or not _flying.has(shot.number):
		return
	hits += 1
	for key: String in _flying[shot.number]:
		stats[key].hits += 1
	_flying.erase(shot.number)

func _on_shot(shot: Weapon.Shot) -> void:
	shots += 1
	var p := game.player
	var weapon: String = Weapon.NAMES[shot.kind]
	var move := p.movement_label()
	var keys := [weapon, weapon + "/" + move]
	if pilot and pilot.aim:
		keys.append(weapon + "/" + str(Aim.Attention.keys()[pilot.aim.attention]))
	for key: String in keys:
		if not stats.has(key):
			stats[key] = {"shots": 0, "hits": 0}
		stats[key].shots += 1
	_flying[shot.number] = keys

func _checkpoint() -> int:
	var p := game.player
	return hash([p.position, p.velocity, p.health, total, game.wave_spawner.cleared(), shots, hits])

func step(dt: float) -> Command:
	var cmd := tape.read(game) if replay else pilot.act()
	if not cmd:
		result = DIVERGED
		return Command.new()
	if not replay and tape.file:
		tape.write(cmd, pilot.mouse)
	var charges := game.run.exploit.charges
	game.step_local(cmd, dt)
	exploits += int(cmd.exploit and game.run.exploit.charges < charges)
	ticks += 1
	var waves := game.wave_spawner
	damage = game.run.damage_taken
	if total != waves.total_kills or game.run.state == game.run.State.CHOOSING:
		_last_kill = ticks
	total = waves.total_kills
	if tape.file and ticks % HZ == 0:
		if replay:
			if tape.file.get_32() != _checkpoint():
				result = DIVERGED
		else:
			tape.file.store_32(_checkpoint())
	if tape.file and tape.file.get_error() != OK:
		result = DIVERGED if replay else WRITE_ERROR
	if result != "":
		return cmd
	# Old recordings can have a longer outro. Replay exactly the recorded
	# number of ticks, including deliberate stops and the last partial second.
	if waves.cleared() >= tape.goal or game.run.state == game.run.State.WON:
		if _cleared_at < 0:
			_cleared_at = ticks
	if replay and ticks < tape.ticks:
		return cmd
	if replay and _expected.has("checkpoint") and str(_expected.checkpoint) != str(_checkpoint()):
		result = DIVERGED
	elif game.run.state == game.run.State.LOST:
		result = LOST
	elif _cleared_at >= 0 and ticks - _cleared_at >= HZ:
		result = CLEARED
	elif ticks - _last_kill > HZ * 90:
		result = STALLED
	elif replay:
		result = STOPPED
	if replay and _expected.has("outcome") and result != _expected.outcome:
		result = DIVERGED
	return cmd

func summary() -> Dictionary:
	var info := {"profile": profile, "weapon": starting_weapon, "seed": str(tape.variation), "tier": tape.tier, "goal": tape.goal,
			"cleared": game.wave_spawner.cleared(), "ticks": ticks, "outcome": result, "kills": total,
			"damage": damage, "shots": shots, "hits": hits, "stats": stats, "exploits": exploits,
			"grapple": false, "level": game.run.experience.level,
			"upgrades": game.run.build.levels, "evolutions": game.run.build.tiers,
			"checkpoint": str(_checkpoint()), "version": ProjectSettings.get_setting("application/config/version")}
	if style:
		info["style"] = style.values()
		info["banned"] = style.banned
	if policy:
		info["model"] = policy.revision
		info["pool"] = policy.pool
	return info

func finish() -> bool:
	game.shot_fired.disconnect(_on_shot)
	game.rounds.landed.disconnect(_on_landed)
	if result.is_empty():
		result = STOPPED
	if not tape.file:
		return true
	if not tape.close(0 if replay else ticks):
		return false
	if replay:
		return true
	if ticks == 0 or result == WRITE_ERROR:
		return false
	var info := FileAccess.open(_path + ".json", FileAccess.WRITE)
	if not info:
		return false
	var ok := info.store_string(JSON.stringify(summary(), "\t"))
	info.flush()
	ok = ok and info.get_error() == OK
	info.close()
	return ok

func dispose() -> void:
	game.fx.audio.clear()
	# The arena detached these nodes when it replaced the course.
	game.course.free()
	game.range_root.free()
	game.queue_free()
