extends "res://combat/wave_spawner.gd"

# A Space is three waves of machines and then an Agent. A wave lands in groups,
# each on several flanks. The next group starts arriving when half of the
# previous group remains or the timer expires. After the third, the Agent drops in.
# At half health it calls guards, and nothing hurts it until they fall, so the
# small machines matter to the end. The last Agent of a run has phases instead.
# Machines pay experience, which the whole group shares. Each Space has a fixed
# amount to give, split over the machines its waves call for by how hard they
# are, so a bigger crowd or a longer fight never levels anyone faster.
# Each Space also has a rule of its own, which its script in spaces/ carries out.
# Standing still triggers detection in every Space.
const Districts = preload("res://combat/districts.gd")
const Cache = preload("res://combat/cache.gd")
const Coop = preload("res://network/coop.gd")
const Levels = preload("res://run/levels.gd")
const Rules = preload("res://spaces/rules.gd")
enum Beat { WAVE, REST, AGENT, DONE }

const WAVE_COUNT := 3
# One letter per machine, and one string per group.
const LETTERS := {"S": "SKITTERER", "W": "WEAVER", "T": "STRIDER", "K": "KESTREL", "D": "WARDEN"}
const SPACE_WAVES: Array[Array] = [
	[["WSSSS", "WSSS", "WSSWSS", "SSWSS"],
		["WSSWSS", "WSSSTSS", "SSSWSSS", "WSKSWSS", "WSSTSWSS"],
		["WSSWSSSS", "TSSSWSSS", "WSKSWSSS", "SSSSWSSS", "WSSTSSWSS", "KSSWSSTSSS"]],
	[["WSSSWSSSS", "WSSTSSWSS", "KSSSWSSSS", "WSSTSSWSSS", "SSSSSSWSSSS"],
		["KSSSWSSSS", "WSSSWSSSTS", "WSTSSWSSSS", "WSSKSSWSSS", "DSSSWSSSS", "WSSTSSWSTSS"],
		["WSSTSSWSSS", "WSSKSSSWSSS", "DSWSSWSTSS", "SSSSSSWSSSSS", "WSKSSWSTSSS", "WSSTSSWSSSS", "DSSWSSKSSS"]],
	[["WSSTSSWSSS", "WSKSSWSSWSS", "WSSTSSWSTSS", "DSSWSSWSSS", "WSSKSSWSSTSS", "SSSSSSSWSSSSS"],
		["DSSWSSWSSS", "WSTSSWSTSS", "WSSKSSWSSSS", "TSKSSWSWSSS", "SSSSSSSWSSSSS", "WSDSSWSSTSS", "KSSTSSWSSSS"],
		["WSSSTSSSWSSS", "DSSWSSKSSWSSS", "WSSTSSWSSWSS", "SSSSSSSSWSSSSSS", "WSDSSWSKSSTSS", "WSSTSSWSTSSS", "KSSKSSWSSSS", "DSSDSSWSSSSS"]],
]
# Who answers when an Agent calls for help. The last Agent never does.
const GUARDS: Array[String] = ["WSSSWS", "WWSSSWSS", ""]
# Small machines that keep turning up during the last fight.
const SUPPORT: Array[int] = [4, 5, 6]
const SUPPORT_GAP := 6.0
# What each machine's share of the experience weighs.
const WORTH := {"SKITTERER": 1, "WEAVER": 3, "STRIDER": 6, "KESTREL": 6, "WARDEN": 9}
# Health by Space, for the Agent, larger machines and small ones.
const AGENT_HEALTH: Array[float] = [1.0, 2.6, 4.0]
# Keep small targets quick to clear as the groups grow. Bosses scale separately.
const LARGE_HEALTH: Array[float] = [0.90, 1.35, 1.85]
const WEAVER_HEALTH: Array[float] = [0.70, 0.90, 1.15]
const SMALL_HEALTH: Array[float] = [0.65, 0.80, 1.0]
# Later Agents rest less between attacks.
const AGENT_REST: Array[float] = [1.0, 0.9, 1.0]
const HARD_REST := 0.8
# The next group comes when this share of the last is left, or after a while.
const REINFORCE_AT := 0.50
const LANDING_ANGLES: Array[float] = [42.0, -52.0, 112.0]
const GROUP_PATIENCE := 7.0
# No group is called while more machines than this are standing, by Space, however
# long the last one has been ignored. Every other player adds some.
const CROWD_LIMIT: Array[int] = [16, 22, 28]
const CROWD_PER_PLAYER := 4
const DROP_GAP := 0.085
const BREATH := 2.0
# Guards who cannot be found do not keep an Agent safe for ever.
const GUARD_PATIENCE := 24.0
const OPENED := 1.7
const HEAVIES: Array[String] = ["STRIDER", "KESTREL", "WARDEN"]
const IDLE_SPEED := 3.5
const IDLE_TIME := 4.0
const IDLE_REPEAT := 7.0
# Bolts fly this much faster at a spotted player.
const SPOTTED_HASTE := 1.25
# A machine that cannot get up or down to anyone is dropped in again, closer. This
# is how far off their level it has to be, and for how long.
const STRANDED_RISE := 4.5
const STRANDED_TIME := 5.0
const STRANDED_CHECK := 0.5

# A wave is over, by its number.
signal stage_cleared(stage: int)
signal agent_woke(agent: Enemy)
signal cache_opened(cache: Cache)
signal caught

var districts: Districts
# The player at this screen. The light and inactivity detection are
# about them. In a co-op run everyone else's game looks after its own.
var me: Walker
# Someone else runs the machines, and this only shows them.
var guest := false
# Players in the run. More of them means more health and a bigger crowd.
var party := 1
# Whether inactivity alerts nearby machines.
var detect_inactivity := true
# Set by the run before start().
var agent_id := "ADMINISTRATOR"
var hard := false
var extra_health := 1.0
# Small machines added to every group.
var extra_crowd := 0
var space := 1
var beat := Beat.WAVE
# The wave in progress, from 1. One past the last while the Agent is here.
var stage := 1
# Machines in this wave, and how many have fallen.
var wave_size := 0
var wave_down := 0
var agents: Array[Enemy] = []
# Everything the team has earned this run. It only goes up.
var earned := 0
# What the team will have by the end of this wave, and what is still due for
# each machine in it. A machine that turned up on its own is due nothing.
var _goal := 0
var _unit := 0.0
var _due: Dictionary[String, int] = {}
# Seconds the player has stood around. Caught at IDLE_TIME.
var idle := 0.0
var exposed := false
# How fast new bolts fly, for the game to pass on.
var bolts_haste := 1.0
var _groups: Array[String] = []
var _group_size := 0
var _group_age := 0.0
var _rest := 0.0
var _support := 0.0
var _guards_due := 0
var _guard_age := 0.0
# Where this group lands, and how many already have.
var _landings: Array[Vector3] = []
var _landed := 0
var _flank := 1.0
# A sustained run reveals the route. A single sidestep should not redirect a group.
var _travel: Dictionary[int, Vector3] = {}
var _awake: Dictionary[Enemy, bool] = {}
# How long each machine has been on the wrong level, by its number.
var _stranded: Dictionary[int, float] = {}
var _stranded_check := 0.0
var _links: Array[MeshInstance3D] = []
var _lamp := SpotLight3D.new()
var _shaft: MeshInstance3D
var _machines_buf: Array[Enemy] = []
var _me_array: Array[Walker] = []

func _ready() -> void:
	super()
	# Connected first, so everyone else hears about a kill with the count updated.
	enemy_defeated.connect(_count)
	_lamp.spot_range = 40.0
	_lamp.spot_angle = 11.0
	_lamp.light_energy = 14.0
	_lamp.light_color = Color("fff1d8")
	_lamp.rotation.x = -PI * 0.5
	_lamp.hide()
	add_child(_lamp)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.3
	cone.bottom_radius = 3.6
	cone.height = 26.0
	cone.cap_top = false
	cone.cap_bottom = false
	_shaft = MeshInstance3D.new()
	_shaft.mesh = cone
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# The camera often sits inside the beam. It must not wash the screen out.
	paint.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	paint.distance_fade_min_distance = 5.0
	paint.distance_fade_max_distance = 14.0
	paint.albedo_color = Color(1.0, 0.95, 0.85, 0.10)
	_shaft.material_override = paint
	_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shaft.hide()
	add_child(_shaft)
	for i in 12:
		_links.append(Kit.rod(self, Kit.CYAN, 2.6))

func start(overview_seconds := 0.0) -> void:
	super(overview_seconds)
	districts.reset(run_seed)
	_begin_wave(1)

# This Space as an index, for the tables above.
func _index() -> int:
	return clampi(space, 1, SPACE_WAVES.size()) - 1

func stop() -> void:
	super()
	agents.clear()
	_awake.clear()
	_groups.clear()
	_landings.clear()
	_travel.clear()
	_stranded.clear()
	_flank = 1.0
	beat = Beat.WAVE
	stage = 1
	wave_size = 0
	wave_down = 0
	_due.clear()
	_rest = 0.0
	_guards_due = 0
	_guard_queue.clear()
	idle = 0.0
	bolts_haste = 1.0
	_hide_links()
	_expose(false)

func dismiss(fx: Effects) -> void:
	super(fx)
	agents.clear()
	_awake.clear()
	active = false
	beat = Beat.DONE
	_hide_links()
	_expose(false)

# Everything a run asks for: three waves and an Agent in each Space.
static func rounds() -> int:
	return Levels.route().size() * (WAVE_COUNT + 1)

# Waves and Agents behind the player so far.
func cleared() -> int:
	return (space - 1) * (WAVE_COUNT + 1) + stage - 1

# How far through the current wave the player is, from 0 to 1.
func progress() -> float:
	return clampf(float(wave_down) / maxi(1, wave_size), 0.0, 1.0)

# --- Waves ---------------------------------------------------------------

func _begin_wave(number: int) -> void:
	stage = number
	beat = Beat.WAVE
	wave_down = 0
	wave_size = 0
	_groups.clear()
	_tell_rules(number, false)
	if guest:
		return
	var extra := extra_crowd + 2 * (party - 1)
	_due.clear()
	for group: String in SPACE_WAVES[_index()][number - 1]:
		var letters := "S".repeat(extra) + group
		_groups.append(letters)
		wave_size += letters.length()
		for letter in letters:
			_due[LETTERS[letter]] = _due.get(LETTERS[letter], 0) + 1
	_set_goal(number)
	_group_size = 0
	_group_age = 0.0

# A wave's part of the Space's experience is its share of the weight, as written
# in the table. More players add machines and split it further.
func _set_goal(number: int) -> void:
	var weights: Array[float] = []
	for wave: Array in SPACE_WAVES[_index()]:
		var weight := 0.0
		for group: String in wave:
			for letter in group:
				weight += WORTH[LETTERS[letter]]
		weights.append(weight)
	var before: float = weights.slice(0, number).reduce(func(sum: float, each: float) -> float: return sum + each, 0.0)
	var all: float = weights.reduce(func(sum: float, each: float) -> float: return sum + each, 0.0)
	var budget := Levels.budget(space) * (1.0 - Levels.agent_share(space))
	_goal = _space_start() + roundi(budget * before / all)
	var shares := 0
	for archetype in _due:
		shares += _due[archetype] * WORTH[archetype]
	_unit = float(maxi(0, _goal - earned)) / maxi(1, shares)

func _space_start() -> int:
	return Levels.needed(Levels.target(space - 1)) if space > 1 else 0

# Pay whatever the Space still owes, once it is over.
func settle() -> void:
	earned = maxi(earned, _space_start() + Levels.budget(space))

func _pay(enemy: Enemy) -> void:
	earned += enemy.worth
	enemy.worth = 0

func _next_group(yaw: float, players: Array[Walker]) -> void:
	_call_group(_groups.pop_front(), yaw, players)

func _call_group(letters: String, yaw: float, players: Array[Walker]) -> void:
	for letter in letters:
		_queue.append(LETTERS[letter])
	_group_size = letters.length()
	if _wave_drops == 0:
		_opening_drops = _group_size
	_group_age = 0.0
	_landed = 0
	_spawn_cd = 0.0
	var count := 3 if letters.length() >= 8 else (2 if letters.length() >= 4 else 1)
	_pick_landings(count, yaw, _primary_player(players))

func alive() -> int:
	var count := 0
	for enemy in live_enemies:
		count += int(is_instance_valid(enemy) and enemy.hp > 0 and not enemy.agent)
	return count

func tick(dt: float, players: Array[Walker], fx: Effects, yaw := 0.0) -> void:
	if not active:
		return
	if guest:
		_follow(dt, players, fx)
		return
	max_alive = live_enemies.size() + BEACON_POOL
	_spawn_cd = minf(_spawn_cd, DROP_GAP)
	super(dt, players, fx, yaw)
	if not active or preparation_left > 0.0:
		return
	var walker := _primary_player(players)
	if not walker:
		return
	var blend := 1.0 - exp(-dt / 0.55)
	for player in players:
		if not is_instance_valid(player) or player.health <= 0:
			continue
		var route: Vector3 = _travel.get(player.entity_id, Vector3.ZERO)
		_travel[player.entity_id] = route.lerp(player.velocity.slide(Vector3.UP).limit_length(22.0), blend)
	match beat:
		Beat.WAVE: _run_wave(dt, players, fx, yaw)
		Beat.REST:
			_rest -= dt
			if _rest <= 0.0:
				if stage > WAVE_COUNT:
					_send_agent(walker, fx)
				else:
					_begin_wave(stage)
		Beat.AGENT: _run_agent(dt, players, fx, yaw)
	_rescue_stranded(dt, players, fx)
	if districts is Rules:
		districts.everyone = players
	_machines_buf.assign(live_enemies)
	districts.tick(dt, _mine(players), _machines_buf, fx)
	_hear_agents()
	_draw_links()
	if not me:
		_watch_player(dt, walker, fx)
	elif me.health > 0:
		_watch_player(dt, me, fx)
	else:
		_expose(false)
	# In a group, anyone in the light speeds them up.
	var any_spotted := false
	for each in players:
		if each.spotted > 0.0:
			any_spotted = true
			break
	bolts_haste = SPOTTED_HASTE if any_spotted else 1.0
	for cache in districts.caches:
		var opened_now := false
		for each in players:
			if each.health > 0 and cache.reached(each):
				opened_now = true
				break
		if opened_now:
			cache.open()
			if cache.kind == Cache.Kind.UPGRADE:
				# Two larger machines answer the noise.
				_send(HEAVIES, 2)
			cache_opened.emit(cache)

func _run_wave(dt: float, players: Array[Walker], fx: Effects, yaw: float) -> void:
	_group_age += dt
	if not _queue.is_empty() or pending_count() > 0:
		return
	var left := alive()
	if not _groups.is_empty():
		var room := left <= CROWD_LIMIT[_index()] + CROWD_PER_PLAYER * (party - 1)
		if room and (left <= floori(_group_size * REINFORCE_AT) or _group_age > GROUP_PATIENCE):
			_next_group(yaw, players)
	elif left == 0:
		beat = Beat.REST
		_rest = BREATH
		var done := stage
		# Rounding, or a machine that never counted, must not cost a level.
		earned = maxi(earned, _goal)
		stage += 1
		districts.wave_cleared(done)
		if fx:
			fx.audio.play("slingshot", -12, &"Movement", 1.05)
		stage_cleared.emit(done)

# --- The Agent -----------------------------------------------------------

func _send_agent(walker: Walker, fx: Effects) -> void:
	beat = Beat.AGENT
	stage = WAVE_COUNT + 1
	_support = SUPPORT_GAP * 0.6
	_tell_rules(stage, true)
	var id := agent_id
	var agent: Enemy = spawn_callback.call(id, districts.post(walker, Catalog.is_flying(id)))
	agent.maximum = roundi(agent.maximum * AGENT_HEALTH[_index()] * extra_health * (1.0 + Coop.AGENT_HEALTH * (party - 1)))
	agent.hp = agent.maximum
	agent.hurry(AGENT_REST[_index()] * (HARD_REST if hard else 1.0))
	agent.facing = (walker.position - agent.position).slide(Vector3.UP).normalized()
	agent.rotation.y = atan2(-agent.facing.x, -agent.facing.z)
	agent.calls_guards = GUARDS[_index()] != ""
	agent.enraged_changed.connect(_call_guards.bind(agent))
	agent.arrive()
	agents.append(agent)
	live_enemies.append(agent)
	enemy_spawned.emit(agent)
	if fx:
		fx.audio.spatial("lock", agent.position, 0, &"Enemies", 0.45)

var _guard_queue: Array[String] = []

func _run_agent(dt: float, players: Array[Walker], fx: Effects, yaw: float) -> void:
	if agents.is_empty():
		return
	var agent := agents[0]
	if _guards_due > 0 and _queue.is_empty() and _guard_queue.is_empty() and pending_count() == 0:
		var letters := GUARDS[_index()] + "S".repeat(party - 1)
		_guard_queue.clear()
		for letter in letters:
			_guard_queue.append(LETTERS[letter])
		_call_group(letters, yaw, players)
	# The last Agent looks after itself.
	if agent.warded and agent.calls_guards:
		_guard_age += dt
		var guards := false
		for each in live_enemies:
			if is_instance_valid(each) and each.guarding and each.hp > 0:
				guards = true
				break
		if (_guards_due <= 0 and not guards) or _guard_age > GUARD_PATIENCE:
			_open_agent(agent, fx)
		return
	_support -= dt
	if _support <= 0.0:
		_support = SUPPORT_GAP
		var room := SUPPORT[_index()] + party - 1 - alive()
		if room > 0 and _queue.is_empty():
			_call_group("WSW".left(mini(3, room)), yaw, players)

func _call_guards(agent: Enemy) -> void:
	if guest or not agent.calls_guards or agent.hp <= 0:
		return
	_guards_due = GUARDS[_index()].length() + party - 1
	_guard_age = 0.0
	_queue.clear()
	_guard_queue.clear()
	agent.warded = true

# The last guard fell. The Agent is open for a moment.
func _open_agent(agent: Enemy, fx: Effects) -> void:
	_guards_due = 0
	agent.warded = false
	for enemy in live_enemies:
		if is_instance_valid(enemy):
			enemy.guarding = false
	agent.daze(OPENED)
	_support = SUPPORT_GAP
	if fx:
		fx.audio.spatial("breakup", agent.position, -4, &"Enemies", 1.4)

# Let the Space's rule know how far along the fight is.
func _tell_rules(number: int, agent: bool) -> void:
	if districts is Rules:
		districts.enter_stage(number, agent)

# Ground machines cannot climb after anyone who has left their level. Send each one
# in again beside the nearest player, as hurt as it was.
func _rescue_stranded(dt: float, players: Array[Walker], fx: Effects) -> void:
	_stranded_check -= dt
	if _stranded_check > 0.0:
		return
	_stranded_check = STRANDED_CHECK
	for enemy in live_enemies:
		if not is_instance_valid(enemy) or enemy.hp <= 0 or enemy.flying or enemy.agent or enemy.dormant:
			continue
		var victim := enemy.closest(players)
		if not victim or absf(victim.position.y - enemy.position.y) < STRANDED_RISE:
			_stranded.erase(enemy.get_instance_id())
			continue
		_stranded[enemy.get_instance_id()] = _stranded.get(enemy.get_instance_id(), 0.0) + STRANDED_CHECK
		if _stranded[enemy.get_instance_id()] < STRANDED_TIME:
			continue
		var at := _near_level(victim.position)
		var slot := _free_slot() if at.is_finite() else null
		if not slot:
			continue
		_stranded.erase(enemy.get_instance_id())
		_place_beacon(slot, enemy.archetype, at, 1.4)
		slot.mover = enemy
		beacon.emit(enemy.archetype, at, 1.4)
		if fx:
			fx.audio.spatial("anchor", at, -16, &"Enemies", 1.25)
		# One at a time, so a crowd does not land all at once.
		return

# A place to land on the same level as someone, or INF if there is none.
func _near_level(from: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_score := INF
	for at in ground_points:
		var away := (at - from).slide(Vector3.UP).length()
		if absf(at.y - from.y) > 3.0 or away < 11.0 or away > 60.0:
			continue
		var score := absf(away - 20.0) + _rng.randf_range(0.0, 8.0)
		if score < best_score:
			best_score = score
			best = at
	return best

var _opening_guard := false

func _open_beacon(archetype: String, player: Walker, fx: Effects, yaw: float) -> bool:
	_opening_guard = not _guard_queue.is_empty() and _guard_queue[0] == archetype
	var opened := super(archetype, player, fx, yaw)
	if opened and _opening_guard:
		_guard_queue.pop_front()
	_opening_guard = false
	return opened

func _place_beacon(slot: PendingSpawn, archetype: String, pos: Vector3, seconds: float) -> void:
	super(slot, archetype, pos, seconds)
	slot.guarding = _opening_guard

func _requeue(slot: PendingSpawn) -> void:
	super(slot)
	if slot.guarding:
		_guard_queue.push_front(slot.archetype)

func _materialize(slot: PendingSpawn, fx: Effects) -> void:
	if slot.mover:
		# It is here already, only somewhere else.
		var mover: Enemy = slot.mover if is_instance_valid(slot.mover) else null
		_hide_slot(slot)
		if mover and mover.hp > 0:
			mover.position = slot.position
			mover.velocity = Vector3.ZERO
			mover.reset_physics_interpolation()
			if fx:
				fx.burst(slot.position + Vector3.UP, Vector3.UP, Kit.CORAL, 10)
		return
	var is_guard := slot.guarding
	var before := live_enemies.size()
	super(slot, fx)
	if live_enemies.size() == before:
		return
	var enemy: Enemy = live_enemies.back()
	if enemy.agent:
		# Its Space sends its own Agent another way.
		enemy.sparring = true
		return
	var tough := LARGE_HEALTH[_index()]
	if enemy.is_fodder:
		tough = SMALL_HEALTH[_index()]
	elif enemy.archetype == "WEAVER":
		tough = 0.50 if space == 1 and stage == 1 else WEAVER_HEALTH[_index()]
	enemy.maximum = roundi(enemy.maximum * tough * (1.0 + Coop.MACHINE_HEALTH * (party - 1)))
	enemy.hp = enemy.maximum
	if beat == Beat.WAVE and _due.get(enemy.archetype, 0) > 0:
		_due[enemy.archetype] -= 1
		enemy.worth = floori(_unit * WORTH[enemy.archetype])
	if is_guard and _guards_due > 0:
		_guards_due -= 1
		enemy.guarding = true

# Bright lines from an Agent to whoever is keeping it safe.
func _draw_links() -> void:
	var used := 0
	if not agents.is_empty() and is_instance_valid(agents[0]) and agents[0].warded:
		var from := agents[0].middle()
		for enemy in live_enemies:
			if used < _links.size() and is_instance_valid(enemy) and enemy.guarding and enemy.hp > 0:
				Kit.span(_links[used], from, enemy.middle(), 0.12 + 0.04 * sin(enemy.elapsed * 18.0))
				used += 1
	for i in range(used, _links.size()):
		_links[i].hide()

func _hide_links() -> void:
	for link in _links:
		link.hide()

# --- Where a group lands -------------------------------------------------

# Keep a visible approach. Send one flank toward the side of a sustained run,
# offset from the path so the beacon stays clear as the player moves past.
func _pick_landings(count: int, yaw: float, player: Walker) -> void:
	_landings.clear()
	if ground_points.is_empty() or not player:
		return
	var origin := player.global_position
	var facing_yaw: float = player.yaw if "yaw" in player else yaw
	var forward := Vector3.FORWARD.rotated(Vector3.UP, facing_yaw)
	_flank = -_flank
	var travel: Vector3 = _travel.get(player.entity_id, Vector3.ZERO)
	var cutting_off := count > 1 and travel.length() > 8.0
	for i in count:
		var toward := forward.rotated(Vector3.UP, deg_to_rad(LANDING_ANGLES[i]) * _flank)
		if cutting_off and i == count - 1:
			toward = travel.normalized().rotated(Vector3.UP, deg_to_rad(36.0) * _flank)
		var best := ground_points[0]
		var best_score := -INF
		for at in ground_points:
			var flat := (at - origin).slide(Vector3.UP)
			var distance := flat.length()
			var score := 22.0 * flat.normalized().dot(toward) - absf(distance - 34.0) * 0.6 - absf(at.y - origin.y) * 0.3
			if distance < 26.0:
				score -= 80.0
			for other in _landings:
				score -= maxf(0.0, 30.0 - other.distance_to(at)) * 2.0
			score += _rng.randf_range(0.0, 3.0)
			if score > best_score:
				best_score = score
				best = at
		_landings.append(best)

func _pick_spawn_position(is_air: bool, player: Walker, delay: float, yaw: float, opening: bool) -> Vector3:
	if _landings.is_empty():
		return super(is_air, player, delay, yaw, opening)
	var center := _landings[_landed % _landings.size()]
	var place := floori(float(_landed) / _landings.size())
	_landed += 1
	if is_air:
		var out := Vector3.FORWARD.rotated(Vector3.UP, place * 2.4) * (3.0 + place)
		return center + out + Vector3.UP * 9.0
	var space_state := get_world_3d().direct_space_state
	for step in 5:
		var turn := (place + step * 7) * 2.4
		var at := center + Vector3.FORWARD.rotated(Vector3.UP, turn) * (0.0 if place + step == 0 else 2.6 + 1.5 * sqrt(place + step))
		var under := Kit.ray(space_state, at + Vector3.UP * 7.0, at + Vector3.DOWN * 3.0, 1)
		if not under.is_empty() and under.normal.y > 0.8 and absf(under.position.y - center.y) < 1.6:
			return under.position + Vector3.UP * 0.02
	return center

# Walls move the player at this screen. Everyone else moves in their own game.
func _mine(players: Array[Walker]) -> Array[Walker]:
	if not me:
		return players
	_me_array.resize(1)
	_me_array[0] = me
	return _me_array

# --- A guest's copy ------------------------------------------------------

func _follow(dt: float, players: Array[Walker], fx: Effects) -> void:
	if preparation_left > 0.0:
		preparation_left = maxf(0.0, preparation_left - dt)
		return
	_advance_beacons(dt)
	for slot in _pending:
		if slot.active and slot.remaining <= 0.0:
			_hide_slot(slot)
	if districts is Rules:
		districts.everyone = players
	_machines_buf.assign(live_enemies)
	districts.tick(dt, _mine(players), _machines_buf, fx)
	_hear_agents()
	_draw_links()
	if me and me.health > 0:
		_watch_player(dt, me, fx)
	else:
		_expose(false)

# A machine arrived on the host.
func adopt(enemy: Enemy) -> void:
	live_enemies.append(enemy)
	if enemy.agent:
		agents.append(enemy)
	enemy_spawned.emit(enemy)

# And one fell there.
func lose(enemy: Enemy) -> void:
	total_kills += 1
	live_enemies.erase(enemy)
	enemy_defeated.emit(enemy)
	if is_instance_valid(enemy) and prune_callback.is_valid():
		prune_callback.call(enemy)

# It left without falling.
func drop(enemy: Enemy) -> void:
	live_enemies.erase(enemy)
	agents.erase(enemy)
	_awake.erase(enemy)
	if prune_callback.is_valid():
		prune_callback.call(enemy)

func show_beacon(archetype: String, at: Vector3, seconds: float) -> void:
	var slot := _free_slot()
	if slot:
		_place_beacon(slot, archetype, at, seconds)

func skip_overview() -> void:
	# In a group the countdown belongs to the host.
	if not guest:
		super()

# What the host says about the wave. The run hears about it as if it happened here.
func status() -> Array:
	return [stage, beat, wave_size, wave_down, earned]

func apply_status(now: Array) -> void:
	var before := stage
	var over: bool = before < now[0]
	if over or beat != now[1]:
		_tell_rules(now[0], now[1] == Beat.AGENT)
	stage = now[0]
	beat = now[1] as Beat
	wave_size = now[2]
	wave_down = now[3]
	earned = maxi(earned, now[4])
	if over:
		for done in range(before, stage):
			districts.wave_cleared(done)
			stage_cleared.emit(done)

# Extra machines join whatever is going on.
func _send(kinds: Array, amount: int) -> void:
	if guest or beat == Beat.REST or beat == Beat.DONE:
		return
	_landings.clear()
	for i in amount:
		_queue.append(kinds[_rng.randi_range(0, kinds.size() - 1)])
	if beat == Beat.WAVE:
		wave_size += amount

# Extra machines for the Dev page, worth nothing.
func dev_send(kind: String, amount: int) -> void:
	_send([kind], amount)

func _hear_agents() -> void:
	for agent in agents:
		if agent.arriving <= 0.0 and not _awake.has(agent):
			_awake[agent] = true
			agent_woke.emit(agent)

func _watch_player(dt: float, walker: Walker, fx: Effects) -> void:
	if walker.spotted > 0.0:
		walker.spotted = maxf(0.0, walker.spotted - dt)
	bolts_haste = SPOTTED_HASTE if walker.spotted > 0.0 else 1.0
	if detect_inactivity:
		_watch_inactivity(dt, walker, fx)

func _watch_inactivity(dt: float, walker: Walker, fx: Effects) -> void:
	if walker.velocity.length() > IDLE_SPEED:
		idle = 0.0
		_expose(false)
		return
	idle += dt
	if idle >= IDLE_TIME:
		if not exposed:
			_expose(true)
			if fx:
				fx.audio.play("lock", -12, &"Enemies", 0.6)
		_send(["SKITTERER"], 3)
		caught.emit()
		# Anyone still here in a while gets another visit.
		idle = IDLE_TIME - IDLE_REPEAT
	if exposed:
		_lamp.position = walker.position + Vector3.UP * 26.0
		_shaft.position = walker.position + Vector3.UP * 13.0

func _expose(on: bool) -> void:
	exposed = on
	_lamp.visible = on
	_shaft.visible = on

func _count(enemy: Enemy) -> void:
	if not guest:
		_pay(enemy)
		if enemy.agent and agents.has(enemy):
			# The Agent settles everything its Space still owed.
			settle()
	if agents.has(enemy):
		agents.erase(enemy)
		_awake.erase(enemy)
	elif beat == Beat.WAVE and not guest:
		wave_down += 1

# --- Developer tools -----------------------------------------------------

# Finish the wave or the Agent that is here now.
func skip_beat(fx: Effects) -> void:
	preparation_left = 0.0
	for slot in _pending:
		_hide_slot(slot)
	_queue.clear()
	_groups.clear()
	for enemy in live_enemies.duplicate():
		if is_instance_valid(enemy) and enemy.hp > 0:
			enemy.present_hit(false, enemy.slay(), fx)
