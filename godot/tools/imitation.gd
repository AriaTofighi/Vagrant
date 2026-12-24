extends RefCounted

# A frozen local policy for one attempt. The trainer replaces model.json
# atomically, so a new generation cannot change a fight already in progress.
const Observation = preload("res://tools/human_observation.gd")
const Command = preload("res://player/command.gd")
const Weapon = preload("res://combat/weapon.gd")
const Aim = preload("res://tools/pilot_aim.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const PROFILE := "Imitation"
const PROFILES := ["Imitation Average", PROFILE, "Imitation Expert"]
const BUTTONS := ["fire", "hover", "jump", "dash_pressed", "hook_pressed", "slide_held", "reload_pressed"]
const STRIDE := 8
const WIDTHS := [100, 64, 32, 16]
# At 120 Hz the longest recorded travel swing lasted about six seconds.
# Longer Blaster swings included repeated shots at visible targets.
const SWING_SHOT_GAP := 6 * 120
const SWING_SEARCH_SLOPE := 0.45

var revision := ""
var weapon := 0
var pool := 0
var _weights: Array[PackedFloat32Array] = []
var _bias: Array[PackedFloat32Array] = []
var _positives: Array
var _preferences: Dictionary
var _past: Array[PackedFloat32Array] = []
var _next := 0
var _rng := RandomNumberGenerator.new()
var _habits: Dictionary
var _level := 1
var _move := -1
var _change_at := 0
var _jump_until := 0
var _jump_at := 0
var _jump_pending := false
var _jump_gaps: Array = []
var _hook_until := 0
var _hook_started := 0
var _last_swing_shot := 0
var _shot_count := 0
var _search_ticks := 240
var _swinging := false
var _fire_until := 0
var _fire_at := 0
var _trigger_gaps: Array = []
var _slide_jumps: Array = []
var _jump_hover_ticks := 0
var _hover_until := 0
var _off_target := 0
var _sliding := false
var _hovering := false
var _target := 0
var _last_contact := 0
var _pressure := 0.0
var visible := 0
var _buttons := PackedFloat32Array()

static func _vector(row: Variant, length: int) -> bool:
	if not row is Array or row.size() != length:
		return false
	for value in row:
		if not (value is float or value is int) or not is_finite(value):
			return false
	return true

static func model_path() -> String:
	return ProjectSettings.globalize_path("res://").path_join("../build/imitation/model.json").simplify_path()

static func available() -> bool:
	return FileAccess.file_exists(model_path())

func _loadout(profiles: Array, variation: int, requested: int) -> Variant:
	# Command-line attempts without a selection keep their original rotation.
	if requested == -1:
		return profiles[posmod(variation - 1, profiles.size())]
	if requested < 0 or requested >= Weapon.NAMES.size():
		return null
	# Pair automatic weapons and slow-firing weapons until each has a recording.
	var related := [Weapon.Kind.LOCATOR, Weapon.Kind.BLASTER, Weapon.Kind.CARBINE, Weapon.Kind.SHOTGUN]
	for kind: int in [requested, related[requested]]:
		for entry in profiles:
			if entry is Dictionary and entry.get("weapon") == Weapon.NAMES[kind]:
				return entry
	return profiles[0]

func load_policy(variation: int, profile := PROFILE, requested := -1) -> bool:
	var path := model_path()
	if not FileAccess.file_exists(path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or parsed.get("schema") != "solo-tactics-v3" or parsed.get("stride") != STRIDE:
		return false
	if parsed.get("version") != ProjectSettings.get_setting("application/config/version") or parsed.get("buttons") != BUTTONS:
		return false
	if not parsed.get("layers") is Array or parsed.layers.size() != 3 or not _vector(parsed.get("positives"), BUTTONS.size()):
		return false
	if not parsed.get("preferences") is Dictionary or not parsed.get("revision") is String:
		return false
	if not parsed.get("profiles") is Array or parsed.profiles.is_empty():
		return false
	_level = PROFILES.find(profile)
	var habits: Variant = _loadout(parsed.profiles, variation, requested)
	if _level < 0 or not habits is Dictionary or not habits.get("weapon") is String:
		return false
	if not _vector([habits.get("sweep"), habits.get("pool"), habits.get("trigger_alignment"), habits.get("agent_focus")], 4):
		return false
	if not habits.get("transitions") is Array or habits.transitions.size() != 9:
		return false
	if not habits.get("range_bias") is Array or habits.range_bias.size() != 4:
		return false
	for row in habits.range_bias:
		if not _vector(row, 9) or row.min() <= 0:
			return false
	if not habits.get("holds") is Array or habits.holds.size() != 13:
		return false
	if not habits.get("jump_chains") is Array:
		return false
	for chain in habits.jump_chains:
		if not chain is Array or not _vector(chain, chain.size()):
			return false
		if not chain.is_empty() and (chain.min() < 1 or chain.max() > 150):
			return false
	for row in habits.transitions:
		if not _vector(row, 9) or row.min() < 0:
			return false
	for row in habits.holds:
		if not row is Array or not row.is_empty() and (not _vector(row, 64) or row.min() < 1):
			return false
	# Earlier v3 models have the same network but no transition timings.
	var pauses: Variant = habits.get("trigger_gaps", [])
	var jumps: Variant = habits.get("slide_jumps", [])
	if not pauses is Array or not jumps is Array:
		return false
	if not pauses.is_empty() and (not _vector(pauses, 64) or pauses.min() < 1 or pauses.max() > 120):
		return false
	if not jumps.is_empty() and (not _vector(jumps, 64) or jumps.min() < 0 or jumps.max() > 30):
		return false
	_trigger_gaps = pauses
	_slide_jumps = jumps
	_habits = habits
	# The 90th percentile of the recorded holds gives the pilot time to
	# search for a target, without repeating an entire fight out of context.
	var holds: Array = _habits.holds[10]
	if not holds.is_empty():
		_search_ticks = clampi(int(holds[floori(holds.size() * 0.9)]), 180, 450)
	for value in parsed.preferences.values():
		if not (value is float or value is int) or not is_finite(value) or value < 0 or value > 1:
			return false
	for i in 3:
		var layer: Variant = parsed.layers[i]
		if not layer is Dictionary or not _vector(layer.get("bias"), WIDTHS[i + 1]):
			return false
		if not layer.get("weight") is Array or layer.weight.size() != WIDTHS[i + 1]:
			return false
		var weights := PackedFloat32Array()
		for row in layer.weight:
			if not _vector(row, WIDTHS[i]):
				return false
			weights.append_array(PackedFloat32Array(row))
		_weights.append(weights)
		_bias.append(PackedFloat32Array(layer.bias))
	_positives = parsed.positives
	_preferences = parsed.preferences
	revision = parsed.revision
	weapon = Weapon.NAMES.find(_habits.weapon)
	if weapon >= 0 and requested >= 0:
		weapon = requested
	pool = int(_habits.pool)
	_rng.seed = hash([variation, 3863])
	return weapon >= 0 and pool >= 0 and pool <= 255

# Keep the same input order as tools/imitation_data.py. Convert world XZ to
# camera-relative XZ. Forward movement has negative Z in both implementations.
static func _features(s: Dictionary) -> PackedFloat32Array:
	var pos := Vector3(s.position[0], s.position[1], s.position[2])
	var cam := Vector3(s.camera[0], s.camera[1], s.camera[2])
	var ahead := Vector3(s.forward[0], s.forward[1], s.forward[2])
	var vel := Vector3(s.velocity[0], s.velocity[1], s.velocity[2]).rotated(Vector3.UP, -s.yaw)
	var nearest := Vector3.ZERO
	var best := INF
	var alignment := -1.0
	var urgent := false
	for e in s.enemies:
		var at := Vector3(e[2][0], e[2][1], e[2][2])
		var distance := pos.distance_to(at)
		if distance < best:
			best = distance
			nearest = (at - pos).rotated(Vector3.UP, -s.yaw)
		alignment = maxf(alignment, (at - cam).dot(ahead) / maxf(.001, cam.distance_to(at)))
		urgent = urgent or e[3]
	var sectors := [0.0, 0.0, 0.0, 0.0]
	for contact in s.radar:
		var delta := Vector3(contact[1], 0, contact[2]).rotated(Vector3.UP, -s.yaw)
		var sector := (0 if delta.x < 0 else 1) if absf(delta.x) > absf(delta.z) else (2 if delta.z < 0 else 3)
		sectors[sector] = maxf(sectors[sector], 1.0 - delta.length() / 60.0)
	var bolt := 40.0
	for shot in s.bolts:
		bolt = minf(bolt, pos.distance_to(Vector3(shot[1][0], shot[1][1], shot[1][2])))
	var values := [
		s.hp / maxf(1, s.max_hp), s.shield / 50.0, s.spotted > 0,
		s.grounded, s.wall > 0, s.dash_ready, s.ground_dash_cooldown,
		s.hover_charge, s.movement == "Hover", s.strike_ready,
		s.hook_point != null, s.hook_target != null, s.hook_cooldown / 6.0,
		s.hook in ["SLACK", "TAUT", "REEL", "FLYING"],
		vel.x / 35.0, vel.y / 25.0, vel.z / 35.0, pos.y / 30.0,
		s.pitch, s.ammo / maxf(1, s.capacity), s.action == "READY",
		s.crosshair != null, s.obstructed, s.enemies.size() / 8.0,
		urgent, alignment, nearest.x / 40.0, nearest.y / 20.0, nearest.z / 40.0,
		1.0 if is_inf(best) else best / 60.0]
	values.append_array(sectors)
	values.append_array([s.bolts.size() / 10.0, bolt / 40.0, s.hazards.size() / 3.0])
	for d in s.depth:
		values.append(d / 80.0)
	for name in Weapon.NAMES:
		values.append(s.weapon == name)
	var result := PackedFloat32Array()
	for value in values:
		result.append(int(value) if value is bool else clampf(float(value), -2.0, 2.0))
	return result

func _predict(x: PackedFloat32Array) -> PackedFloat32Array:
	for i in _weights.size():
		var y := _bias[i].duplicate()
		var w := _weights[i]
		for j in y.size():
			var total := y[j]
			var offset := j * x.size()
			for k in x.size():
				total += w[offset + k] * x[k]
			y[j] = maxf(0, total) if i < 2 else total
		x = y
	return x

func configure(aim: Aim) -> void:
	# Scale a private copy of the mouse settings. No skill sees extra threats.
	aim.skill.reaction = [1.22, 1.0, 0.84][_level]
	aim.skill.aim_error = [1.25, 1.0, 0.82][_level]
	aim.skill.turn_speed = clampf(_habits.sweep / 5.2, 0.65, 1.55) * [0.91, 1.0, 1.07][_level]

func reset_context() -> void:
	_past.clear()
	_buttons.clear()
	_next = 0
	_move = -1
	_change_at = 0
	_jump_until = 0
	_jump_at = 0
	_jump_pending = false
	_jump_gaps.clear()
	_hook_until = 0
	_hook_started = 0
	_last_swing_shot = 0
	_shot_count = 0
	_swinging = false
	_fire_until = 0
	_fire_at = 0
	_jump_hover_ticks = 0
	_hover_until = 0
	_off_target = 0
	_sliding = false
	_hovering = false
	_target = 0
	_last_contact = 0
	_pressure = 0.0
	visible = 0

func _draw_ticks(times: Array, fallback: int) -> int:
	return fallback if times.is_empty() else int(times[_rng.randi_range(0, times.size() - 1)])

func _duration(index: int, fallback: int) -> int:
	return _draw_ticks(_habits.holds[index], fallback)

# The network scores directions from the current view. At a key change, favour
# transitions the player actually made, then sample how long to hold those keys.
func _change_keys(scores: PackedFloat32Array, tick: int, view: PackedFloat32Array, opening: bool) -> void:
	var distance := view[29] * 60.0
	var band := 0 if view[23] == 0 else 1 if distance < 14 else 2 if distance < 30 else 3
	var weights := PackedFloat32Array()
	var peak := scores[0]
	for i in range(1, 9):
		peak = maxf(peak, scores[i])
	for i in 9:
		var prior := 1.0 if _move < 0 else float(_habits.transitions[_move][i]) + 0.25
		prior *= float(_habits.range_bias[band][i])
		var scale := 0.75 if _move < 0 else 0.12
		weights.append(0.0 if i == _move else prior * exp(clampf((scores[i] - peak) * scale, -8, 0)))
	_move = _rng.rand_weighted(weights)
	var hold := _duration(_move, 30)
	# The opening Space had longer key holds than the later fights.
	var tempo := 1.15 if opening else 1.0
	_change_at = tick + maxi(1, roundi(hold * tempo * [1.12, 1.0, 0.91][_level]))

# Choose among sightings in the recorded camera observation. A radar return
# can start a turn and indicate above or below, but gives no exact height.
func _look(s: Dictionary, tick: int, aim: Aim, cam) -> void:
	visible = s.enemies.size()
	_pressure = 0.0
	var points: Dictionary[int, Vector3] = {}
	var best := -INF
	var next := 0
	for enemy in s.enemies:
		var id := int(enemy[0])
		var point := Vector3(enemy[2][0], enemy[2][1], enemy[2][2])
		points[id] = point
		var ray: Vector3 = point - cam.global_position
		var score: float = -cam.aim.z.dot(ray.normalized()) * 10.0 - ray.length() * 0.055
		if s.beat == "AGENT" and Catalog.is_agent(enemy[1]):
			score += 14.0 * (float(_habits.agent_focus) - 0.5)
		if enemy[3] or ray.length() < 14:
			_pressure += 1.0
		if id == _target:
			score += 2.0
		if score > best:
			best = score
			next = id
	_target = next
	var bearing := Vector3.ZERO
	if _target:
		_last_contact = tick
	elif not s.radar.is_empty() and tick - _last_contact > 24:
		var closest := INF
		for contact in s.radar:
			var delta := Vector2(contact[1], contact[2])
			var distance := delta.length()
			if contact[4]:
				distance *= 1.0 - float(_habits.agent_focus)
			if distance < closest:
				closest = distance
				var yaw := snappedf(atan2(-delta.x, -delta.y), PI / 6)
				bearing = Vector3.FORWARD.rotated(Vector3.UP, yaw)
				if _swinging:
					bearing.y = float(contact[3]) * SWING_SEARCH_SLOPE
	aim.observe(tick, _target, points, bearing, cam)

func _edge(index: int, gain := 1.0) -> bool:
	return _positives[index] >= 5 and _rng.randf() < _buttons[index] * gain

func _grapple(tick: int, shots: int, cmd: Command) -> void:
	if tick >= _hook_until:
		if _edge(4):
			cmd.hook_pressed = true
			_hook_started = tick
			_hook_until = tick + _duration(10, 96)
			_last_swing_shot = tick
			_shot_count = shots
		return
	if not _swinging:
		return
	# Keep the sampled release as an upper bound. Only extend a long swing
	# past the usual travel time while still engaging targets.
	if shots != _shot_count:
		_last_swing_shot = tick
		_shot_count = shots
	var searching := tick - maxi(_hook_started, _last_contact)
	if searching >= _search_ticks or tick - _last_swing_shot >= SWING_SHOT_GAP:
		_hook_until = tick

func _sample(game, tick: int, aim: Aim, cmd: Command) -> void:
	var snapshot := Observation.capture(game)
	_swinging = snapshot.hook in ["SLACK", "TAUT"]
	if tick >= aim.next_sample:
		_look(snapshot, tick, aim, game.cam)
	# Use the matching trained input channel, even for a borrowed profile.
	# Ammo, recoil and firing still come from the selected gun.
	snapshot.weapon = _habits.weapon
	var now := _features(snapshot)
	var input := now.duplicate()
	input.append_array(now if _past.is_empty() else _past[0])
	_past.append(now)
	if _past.size() > 3:
		_past.pop_front()
	var scores := _predict(input)
	_buttons.clear()
	for i in BUTTONS.size():
		_buttons.append(1.0 / (1.0 + exp(-scores[i + 9])))
	_next = tick + STRIDE
	if _move < 0 or tick >= _change_at:
		_change_keys(scores, tick, now, snapshot.space == 1)
	# Issue presses, including poorly timed ones. The player controller owns
	# cooldowns, missed hooks and whether a jump or dash actually succeeds.
	# Recorded dashes can start with Slide, but almost never mid-hold.
	cmd.dash_pressed = _edge(3) and not _sliding
	cmd.reload_pressed = _edge(6)
	if not _jump_pending and _jump_gaps.is_empty() and tick >= _jump_at and _edge(2, 1.25):
		cmd.jump = true
		var chains: Array = _habits.jump_chains
		if not chains.is_empty():
			_jump_gaps = chains[_rng.randi_range(0, chains.size() - 1)].duplicate()
		if not snapshot.grounded and not _habits.holds[12].is_empty():
			_jump_hover_ticks = _duration(12, 0)
	_grapple(tick, game.weapon.shots, cmd)
	# Use the recorded trigger angle to start a burst. Continue through a
	# brief miss before letting go, even when the target leaves the screen.
	var alignment := now[25]
	_off_target = _off_target + STRIDE if alignment < 0.96 else 0
	# Count from the actual release tick. A pause spent searching for the
	# next target also counts toward the learned time between bursts.
	if _fire_until > 0 and (tick >= _fire_until or _off_target > 24):
		_fire_at = mini(tick, _fire_until) + _draw_ticks(_trigger_gaps, STRIDE)
		_fire_until = 0
	if _fire_until == 0 and tick >= _fire_at and _buttons[0] > 0.5 and alignment >= _habits.trigger_alignment:
		_fire_until = tick + _duration(11, 48)
	var slide: bool = not _jump_pending and _positives[5] >= 5 and _buttons[5] > (0.3 if _sliding else 0.56)
	cmd.slide_pressed = slide and not _sliding
	_sliding = slide
	if snapshot.grounded:
		_hover_until = 0
		_jump_hover_ticks = 0

func _jump(tick: int, cmd: Command) -> void:
	# Both new jumps and repeated taps can arrive during a slide. Preserve
	# the occasional overlap, otherwise lift Slide before sending the jump.
	if tick >= _jump_at and (_jump_pending or not _jump_gaps.is_empty()):
		cmd.jump = true
		_jump_pending = false
	if cmd.jump and _sliding:
		var gap := _draw_ticks(_slide_jumps, 1)
		if gap > 0:
			cmd.slide_pressed = false
			_sliding = false
		if gap > 1:
			_jump_at = tick + gap - 1
			_jump_pending = true
			cmd.jump = false
	if cmd.jump:
		_jump_until = tick + _duration(9, 17)
		_jump_at = tick + (150 if _jump_gaps.is_empty() else int(_jump_gaps.pop_front()))
		if _jump_hover_ticks > 0:
			_hover_until = tick + _jump_hover_ticks
			_jump_hover_ticks = 0
	cmd.jump_held = tick < _jump_until

func drive(game, tick: int, aim: Aim, cmd: Command, turn: Vector2) -> Vector2:
	var cam = game.cam
	if not cam.current or game.wave_spawner.preparation_left > 0.0:
		if _move >= 0:
			reset_context()
		return Vector2.ZERO
	if tick >= _next:
		_sample(game, tick, aim, cmd)
	_jump(tick, cmd)
	cmd.move = Vector2(_move % 3 - 1, floori(_move / 3.0) - 1).limit_length()
	cmd.sprint = cmd.move.y < 0.0
	cmd.hook = tick < _hook_until
	cmd.slide_held = _sliding
	cmd.hover = tick < _hover_until or (_positives[1] >= 5 and _buttons[1] > 0.6)
	cmd.hover_pressed = cmd.hover and not _hovering
	_hovering = cmd.hover
	cmd.fire = tick < _fire_until
	aim.attend(tick, game.player, _pressure, false)
	var search: Vector3 = cam.global_position + Vector3.FORWARD.rotated(Vector3.UP, cam.yaw + 0.18) * 30.0
	if _swinging:
		# Look down into the arena instead of sweeping the horizon in a loop.
		search.y -= 30.0 * SWING_SEARCH_SLOPE
	if aim.last_seen > 0 and tick - aim.last_seen < 40:
		search = aim.last_contact
	# The shared mouse controller receives no command to shoot or reload.
	return aim.drive(tick, cam, game.weapon, null, turn, search)

func choice(run) -> int:
	var cards: Array = run.offer
	if not run.contracts.is_empty():
		cards = []
		for card in run.contracts:
			cards.append("agent/" + card.agent)
	var best := -INF
	var pick := 0
	for i in cards.size():
		var value := float(_preferences.get(cards[i], 1.0 / 3.0)) + _rng.randf() * .025
		if value > best:
			best = value
			pick = i + 1
	return pick
