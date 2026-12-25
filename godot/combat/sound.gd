extends Node

const BANK := "res://audio/"
const VARIANTS := {"carbine": 3, "shotgun": 3, "bow": 3, "arrow": 3, "blaster": 3,
	"shot": 6, "blast": 6, "action": 3, "echo": 3, "step": 4, "land": 3,
	"hit": 6, "core": 4, "kill": 3, "burst": 3}
const BEDS := {"wind": -26.0, "air": -29.0, "slide": -25.0}
# Extra parts of the score, in step with the main loop. One builds with speed
# and one with danger. Both step back whenever an attack warning sounds.
const LAYERS: Array[String] = ["slipstream_speed", "slipstream_danger"]
const LAYER_DB: Array[float] = [1.0, 3.0]
const WARNING_DUCK := 12.0
const ARRIVAL_DB := {"descent": -21.5, "assemble": -19.5, "materialize": -12.5}
# A machine made a sound in the world, for the other players in a co-op run.
# Only what machines do themselves counts. The rest happens in every game.
var shared := false
signal cue(id: String, at: Vector3, db: float, pitch: float)

var _arrival: Dictionary[String, AudioStreamPlayer] = {}
var _arrival_fade: Tween
var clips: Dictionary[String, AudioStreamWAV] = {}
var previous: Dictionary[String, int] = {}
var rng := RandomNumberGenerator.new()
var local: Array[AudioStreamPlayer] = []
var world: Array[AudioStreamPlayer3D] = []
var beds: Dictionary[String, AudioStreamPlayer] = {}
var markers: Dictionary[String, AudioStreamPlayer] = {}
var warnings: Array[AudioStreamPlayer3D] = []
# The bow creaks for as long as it is being drawn.
var _creak := AudioStreamPlayer.new()
var music := AudioStreamPlayer.new()
# How much trouble the player is in, from 0 to 1. A run keeps this up to date.
var danger := 0.0
# Current level of each music layer, from 0 to 1.
var layers: Array[float] = [0.0, 0.0]
var _score := AudioStreamSynchronized.new()
var _speed := 0.0
var _warned := 0.0
var breeze := AudioStreamPlayer.new()
var in_game := false
var _game_air := AudioStreamPlayer.new()
var _game_mix := 0.0
var machine := AudioStreamPlayer3D.new()
var _combat := 0.0
var _flyby_delay := 0.0

func _ready() -> void:
	for file in ResourceLoader.list_directory(BANK):
		if file.ends_with(".wav"):
			clips[file.get_basename()] = load(BANK + file)
	# Fixed pitch and separate voices keep the layers in sync with the
	# camera and suit, even when the player starts moving immediately.
	for id: String in ARRIVAL_DB:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"Ambience" if id == "descent" else &"Movement"
		voice.stream = clips[id]
		add_child(voice)
		_arrival[id] = voice
	for i in 24:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		local.append(voice)
	for i in 18:
		var source := AudioStreamPlayer3D.new()
		add_child(source)
		world.append(source)
	for id: String in ["hit", "core", "kill"]:
		var marker := AudioStreamPlayer.new()
		add_child(marker)
		marker.bus = &"Hitmarkers"
		marker.volume_db = -5.0
		markers[id] = marker
	for i in 8:
		var alert := AudioStreamPlayer3D.new()
		add_child(alert)
		warnings.append(alert)
	for id: String in BEDS:
		var bed := AudioStreamPlayer.new()
		add_child(bed)
		bed.bus = &"Movement"
		bed.stream = loop_clip(id)
		bed.volume_db = -80
		beds[id] = bed
	_creak.bus = &"Weapons"
	add_child(_creak)
	add_child(music)
	add_child(breeze)
	add_child(_game_air)
	add_child(machine)

func loop_clip(id: String) -> AudioStreamWAV:
	var clip := clips[id]
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
	return clip

# Only the live practice session owns a score. Keep it running through quick resets.
func start_background() -> void:
	_score.stream_count = 1 + LAYERS.size()
	for i in 1 + LAYERS.size():
		var track: AudioStreamOggVorbis = load(BANK + ("slipstream" if i == 0 else LAYERS[i - 1]) + ".ogg")
		track.loop = true
		_score.set_sync_stream(i, track)
		_score.set_sync_stream_volume(i, 0.0 if i == 0 else -80.0)
	music.stream = _score
	music.bus = &"Music"
	music.volume_db = -17
	music.play()
	breeze.stream = loop_clip("ambient")
	breeze.bus = &"Ambience"
	breeze.volume_db = music.volume_db - 12
	breeze.play()
	_game_air.bus = &"Ambience"
	_game_air.stream = load(BANK + "practice.ogg")
	_game_air.volume_db = -80.0
	machine.stream = loop_clip("machine")
	machine.position = Vector3(-9, 1, -39)
	machine.unit_size = 10
	machine.volume_db = -22
	machine.bus = &"Ambience"
	machine.play()

# Runs while the world stands still too, so the layers settle during a choice.
func _process(dt: float) -> void:
	_warned = maxf(0.0, _warned - dt)
	if music.playing:
		blend_score(dt)
		_blend_ambience(dt)

# The breeze and machine belong to the menu. All courses share one continuous loop.
func _blend_ambience(dt: float) -> void:
	_game_mix = move_toward(_game_mix, 1.0 if in_game else 0.0, dt * 2.0)
	if _game_mix < 1.0:
		var menu_db := linear_to_db(1.0 - _game_mix)
		breeze.volume_db = music.volume_db - 12.0 + menu_db
		machine.volume_db = -22.0 + menu_db
		if not breeze.playing:
			breeze.play()
			machine.play()
	elif breeze.playing:
		breeze.stop()
		machine.stop()
	if _game_mix > 0.0:
		_game_air.volume_db = music.volume_db - 5.0 + linear_to_db(_game_mix)
		if not _game_air.playing:
			_game_air.play()
	elif _game_air.playing:
		_game_air.stop()

func blend_score(dt: float) -> void:
	var goals: Array[float] = [smoothstep(14.0, 34.0, _speed), clampf(danger, 0.0, 1.0)]
	for i in layers.size():
		# Quick to build, slow to let go, so a landing does not cut it off.
		var rate := 1.1 if goals[i] > layers[i] else 0.35
		layers[i] = lerpf(layers[i], goals[i], 1.0 - exp(-dt * rate))
		_score.set_sync_stream_volume(i + 1, layer_db(i))

func layer_db(index: int) -> float:
	if layers[index] < 0.01:
		return -80.0
	return LAYER_DB[index] + linear_to_db(layers[index]) - (WARNING_DUCK * minf(1.0, _warned * 3.0))

func sample(id: String) -> AudioStreamWAV:
	if not VARIANTS.has(id):
		return clips[id]
	var count: int = VARIANTS[id]
	var index := rng.randi_range(1, count - 1) if previous.has(id) else rng.randi_range(1, count)
	if index == previous.get(id, 0):
		index = count
	previous[id] = index
	return clips[id + str(index)]

var _last_played: Dictionary[String, int] = {}

func _throttled(id: String, bus: StringName) -> bool:
	if bus == &"Weapons" or id == "lock" or id == "dash":
		return false
	var now := Time.get_ticks_msec()
	var prev: int = _last_played.get(id, -1000)
	if now - prev < 30:
		return true
	_last_played[id] = now
	return false

func play(id: String, db := -15.0, bus: StringName = &"Movement", pitch := 1.0) -> void:
	if _throttled(id, bus):
		return
	var voice: AudioStreamPlayer = local.pop_front()
	local.append(voice)
	voice.bus = bus
	voice.stream = sample(id)
	voice.pitch_scale = pitch * rng.randf_range(.968, 1.032)
	voice.volume_db = db
	voice.play()

func play_arrival(id: String) -> void:
	var voice := _arrival[id]
	voice.volume_db = ARRIVAL_DB[id]
	voice.play()

func skip_arrival() -> void:
	# Lose the wind and rising tone quickly on takeover. If the suit has
	# already locked, leave its short impact tail intact.
	for id: String in ["descent", "assemble"]:
		var voice := _arrival[id]
		if voice.playing:
			if not _arrival_fade or not _arrival_fade.is_valid():
				_arrival_fade = create_tween().set_parallel()
			_arrival_fade.tween_property(voice, "volume_linear", 0.0, .075)

func spatial(id: String, point: Vector3, db: float, bus: StringName = &"Enemies", pitch := 1.0) -> void:
	# Attack cues have their own voices so other sounds never cut them off.
	if shared and bus == &"Enemies":
		cue.emit(id, point, db, pitch)
	if _throttled(id, bus):
		return
	var attack := id == "lock" or id == "dash"
	var pool := warnings if attack else world
	if attack:
		_combat = 1.2
		_warned = 0.9
	var source: AudioStreamPlayer3D = pool.pop_front()
	pool.append(source)
	source.bus = bus
	source.global_position = point
	source.unit_size = 22.0 if id == "lock" else 13.0
	source.stream = sample(id)
	source.pitch_scale = pitch if id == "lock" else pitch * rng.randf_range(.94, 1.06)
	source.volume_db = db
	source.play()

func stop_warnings() -> void:
	for alert in warnings:
		alert.stop()

func crossfire(point: Vector3) -> void:
	if _flyby_delay <= 0:
		spatial("flyby", point, -13)
		_flyby_delay = .16

# The confirmation for a hit. Slower rounds play it when they arrive.
func confirm(weak: bool, lethal: bool) -> void:
	# Each confirmation has its own player so a burst cannot cut off a kill tail.
	var id := "kill" if lethal else ("core" if weak else "hit")
	var marker := markers[id]
	marker.stream = sample(id)
	marker.play()

func launch(empty: bool) -> void:
	_combat = maxf(_combat, .7)
	play("blaster", -7.0, &"Weapons")
	play("echo", -21, &"Weapons", .9)
	if empty:
		play("empty", -15, &"Weapons")

func draw_bow(haste: float) -> void:
	_creak.stream = clips["bow_draw"]
	_creak.volume_db = -15.0
	_creak.pitch_scale = clampf(haste, .5, 2.5)
	_creak.play()

func ease_bow() -> void:
	_creak.stop()

# A full draw cracks. A weak one only slaps.
func loose(draw: float) -> void:
	ease_bow()
	_combat = maxf(_combat, .7)
	play("bow", lerpf(-15.0, -5.5, draw), &"Weapons", lerpf(1.28, 1.0, draw))
	if draw >= 1.0:
		play("echo", -21, &"Weapons", 1.1)

# Keep the muzzle report consistent on hits and misses.
func fire(shotgun: bool, empty: bool) -> void:
	_combat = maxf(_combat, .7)
	play("shotgun" if shotgun else "carbine", -5.5 if shotgun else -6.5, &"Weapons")
	if not shotgun:
		play("action", -16, &"Weapons")
	play("echo", -16 if shotgun else -21, &"Weapons", .78 if shotgun else 1.0)
	if empty:
		play("empty", -15, &"Weapons")

func surface(point: Vector3, grazing: bool) -> void:
	spatial("wall", point, -19, &"Impacts")
	if grazing and rng.randf() < .38:
		spatial("ricochet", point, -20, &"Impacts")

func blend(id: String, amount: float, dt: float) -> void:
	var bed := beds[id]
	var rate := 28.0 if id == "slide" else 12.0
	var level := lerpf(db_to_linear(bed.volume_db - BEDS[id]), amount, 1.0 - exp(-dt * rate))
	if level < .005:
		if bed.playing:
			bed.stop()
			bed.volume_db = -80
		return
	bed.pitch_scale = .75 + level * .55
	bed.volume_db = BEDS[id] + linear_to_db(level)
	if not bed.playing:
		bed.play()

func motion(speed: float, diving: bool, sliding: bool, dt: float, hover_thrust := 0.0) -> void:
	blend("slide", smoothstep(1, 29, speed) if sliding else 0.0, dt)
	var wind := smoothstep(12, 47, speed)
	if diving:
		# Start the rush even on a short drop, then build as the suit accelerates.
		wind = 0.32 + 0.82 * smoothstep(0, 47, speed)
	blend("wind", wind, dt)
	# Keep the wind on a coast. Raise the air hiss with actual suit thrust.
	blend("air", 0.45 * smoothstep(27, 56, speed) + 0.85 * hover_thrust, dt)
	_speed = speed
	_flyby_delay -= dt
	_combat -= dt
	if music.playing:
		var duck := 5.0 if _combat > 0 else 0.0
		var rate := 32.0 if _combat > 0 else 6.0
		music.volume_db = move_toward(music.volume_db, -17 - duck, dt * rate)

# Settle the movement loops while the world stands still. Music keeps playing.
func rest() -> void:
	stop_warnings()
	_speed = 0.0
	danger = 0.0
	if _arrival_fade:
		_arrival_fade.kill()
		_arrival_fade = null
	for voice: AudioStreamPlayer in _arrival.values():
		voice.stop()
	for bed: AudioStreamPlayer in beds.values():
		bed.stop()
		bed.volume_db = -80

func clear() -> void:
	_combat = 0
	_flyby_delay = 0
	for marker: AudioStreamPlayer in markers.values():
		marker.stop()
	for voice in local:
		voice.stop()
	for source in world:
		source.stop()
	_creak.stop()
	rest()
