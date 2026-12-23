extends Node

const BANK := "res://audio/"
const VARIANTS := {"shot": 6, "blast": 6, "action": 3, "echo": 3, "step": 4, "land": 3,
	"hit": 6, "core": 4, "kill": 3, "dart": 4, "orb": 3, "burst": 3}
const BEDS := {"wind": -26.0, "air": -29.0, "strain": -23.0, "slide": -25.0}
const ARRIVAL_DB := {"descent": -21.5, "assemble": -19.5, "materialize": -12.5}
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
var music := AudioStreamPlayer.new()
var breeze := AudioStreamPlayer.new()
var machine := AudioStreamPlayer3D.new()
var _combat := 0.0
var _metal_delay := 7.0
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
	for i in 4:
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
	add_child(music)
	add_child(breeze)
	add_child(machine)

func loop_clip(id: String) -> AudioStreamWAV:
	var clip := clips[id]
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
	return clip

# Only the live practice session owns a score. Keep it running through quick resets.
func start_background() -> void:
	var track: AudioStreamOggVorbis = load(BANK + "slipstream.ogg")
	track.loop = true
	music.stream = track
	music.bus = &"Music"
	music.volume_db = -17
	music.play()
	breeze.stream = loop_clip("ambient")
	breeze.bus = &"Ambience"
	breeze.volume_db = music.volume_db - 12
	breeze.play()
	machine.stream = loop_clip("machine")
	machine.position = Vector3(-9, 1, -39)
	machine.unit_size = 10
	machine.volume_db = -22
	machine.bus = &"Ambience"
	machine.play()

func sample(id: String) -> AudioStreamWAV:
	if not VARIANTS.has(id):
		return clips[id]
	var count: int = VARIANTS[id]
	var index := rng.randi_range(1, count - 1) if previous.has(id) else rng.randi_range(1, count)
	if index == previous.get(id, 0):
		index = count
	previous[id] = index
	return clips[id + str(index)]

func play(id: String, db := -15.0, bus: StringName = &"Movement", pitch := 1.0) -> void:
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
	var attack := id == "lock" or id == "dash"
	var pool := warnings if attack else world
	if attack:
		_combat = 1.2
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

func launch(blaster: bool, empty: bool) -> void:
	_combat = maxf(_combat, .7)
	play("orb" if blaster else "dart", -7.0 if blaster else -10.5, &"Weapons")
	play("echo", -21 if blaster else -27, &"Weapons", .9 if blaster else 1.25)
	if empty:
		play("empty", -15, &"Weapons")

# Keep the muzzle report consistent on hits and misses.
func fire(shotgun: bool, empty: bool) -> void:
	_combat = maxf(_combat, .7)
	play("blast" if shotgun else "shot", -5.5 if shotgun else -6.5, &"Weapons")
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

func motion(speed: float, taut: bool, thrust: float, pump: float, diving: bool, sliding: bool, dt: float, hover_thrust := 0.0) -> void:
	blend("slide", smoothstep(1, 29, speed) if sliding else 0.0, dt)
	var wind := smoothstep(12, 47, speed)
	if diving:
		# Start the rush even on a short drop, then build as the suit accelerates.
		wind = 0.32 + 0.82 * smoothstep(0, 47, speed)
	blend("wind", wind, dt)
	# Keep the wind on a coast. Raise the air hiss with actual suit thrust.
	blend("air", 0.45 * smoothstep(27, 56, speed) + 0.85 * maxf(thrust, hover_thrust), dt)
	var strain := .22 + .78 * smoothstep(5, 41, speed) + .42 * pump
	blend("strain", strain if taut else 0.0, dt)
	_flyby_delay -= dt
	_combat -= dt
	if music.playing:
		var duck := 5.0 if _combat > 0 else 0.0
		var rate := 32.0 if _combat > 0 else 6.0
		music.volume_db = move_toward(music.volume_db, -17 - duck, dt * rate)
		breeze.volume_db = music.volume_db - 12
		_metal_delay -= dt
		if _metal_delay <= 0:
			spatial("metal", machine.global_position, -21, &"Ambience")
			_metal_delay = rng.randf_range(9, 21)

# Settle the movement loops while the world stands still. Music keeps playing.
func rest() -> void:
	stop_warnings()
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
	rest()
