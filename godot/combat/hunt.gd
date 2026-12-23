extends "res://combat/wave_spawner.gd"

# Three Agents, killed in any order. One is always after the player. Each death
# teaches the survivors one new attack and brings a bigger crowd. Regular
# machines only add pressure, so they never have to be cleared. In Loitering,
# standing still is an offence. In Trespass, it is being seen.
const Districts = preload("res://combat/districts.gd")
const Cache = preload("res://combat/cache.gd")
const Constable = preload("res://combat/enemies/constable.gd")
const Watchtower = preload("res://combat/watchtower.gd")
const AGENTS: Array[String] = ["CONSTABLE", "WITNESS", "TURNKEY"]
const TRESPASS_AGENTS: Array[String] = ["RUNNER", "INFORMANT", "MAGISTRATE"]
# The Agents each Space is known for.
const LOCALS := {"Loitering": AGENTS, "Trespass": TRESPASS_AGENTS}
# Regular machines at once, by how many Agents have fallen.
const CROWD: Array[int] = [6, 9, 12, 12]
# Larger machines at once, and the odds that the next arrival is one.
const LARGE: Array[int] = [0, 1, 2, 2]
const LARGE_ODDS: Array[float] = [0.06, 0.10, 0.15, 0.15]
const HEAVIES: Array[String] = ["STRIDER", "KESTREL", "WARDEN"]
# Each Space after the first adds this many to the crowd, and one larger machine.
const SPACE_CROWD := 4
# Share of an Agent's full health in each Space. The first is over quickly, before
# there is much of a build to fight with.
const AGENT_HEALTH: Array[float] = [0.55, 0.8]
const NOTICE_RANGE := 36.0
# With no Agent in the fight, the closest one attacks after this head start. It
# is long enough to run towards a different one first.
const PATIENCE := 6.0
const LOITER_SPEED := 3.5
const LOITER_TIME := 4.0
const LOITER_REPEAT := 7.0
# Bolts fly this much faster at a spotted player.
const SPOTTED_HASTE := 1.25
# A roof overhead shakes off attention this many times faster.
const SHELTER_FADE := 4.0

signal agent_woke(agent: Enemy)
signal cache_opened(cache: Cache)
signal caught
signal spotted

var districts: Districts
# Only Trespass has one.
var watch: Watchtower
# Set by the run before start(). Empty brings the Space's own Agents.
var roster: Array[String] = []
var extra_health := 1.0
var extra_gains := 0
var extra_crowd := 0
var agents: Array[Enemy] = []
var fallen := 0
# Set by the run before start(). Later Spaces begin with more attacks.
var space := 1
# Seconds the player has stood around. Caught at LOITER_TIME.
var idle := 0.0
var exposed := false
# How fast new bolts fly, for the game to pass on.
var bolts_haste := 1.0
var _calm := 0.0
var _alarm := 0
var _alarm_left := 0.0
var _awake: Dictionary[Enemy, bool] = {}
var _lamp := SpotLight3D.new()
var _shaft: MeshInstance3D

func _ready() -> void:
	super()
	# Connected first, so everyone else hears about a kill with the count updated.
	enemy_defeated.connect(_count_agent)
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
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.albedo_color = Color(1.0, 0.95, 0.85, 0.10)
	_shaft.material_override = paint
	_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shaft.hide()
	add_child(_shaft)

func start(_initial_wave := 1, overview_seconds := 0.0) -> void:
	super(1, overview_seconds)
	districts.reset(run_seed)
	if watch:
		watch.reset()
	var ids: Array[String] = roster
	if ids.is_empty():
		ids = LOCALS[theme]
	for i in ids.size():
		var agent: Enemy = spawn_callback.call(ids[i], districts.post(i, Catalog.is_flying(ids[i])))
		agent.dormant = true
		agent.gains = space - 1 + extra_gains
		agent.maximum = roundi(agent.maximum * AGENT_HEALTH[mini(space, AGENT_HEALTH.size()) - 1] * extra_health)
		agent.hp = agent.maximum
		agent.facing = (-agent.position).slide(Vector3.UP).normalized()
		agent.rotation.y = atan2(-agent.facing.x, -agent.facing.z)
		if agent is Constable:
			(agent as Constable).breakables = districts.barriers
		if agent.has_signal("called"):
			agent.connect("called", func(kind: String, amount: int) -> void: _send([kind], amount))
		agents.append(agent)
		live_enemies.append(agent)
		enemy_spawned.emit(agent)

func stop() -> void:
	super()
	agents.clear()
	_awake.clear()
	fallen = 0
	idle = 0.0
	bolts_haste = 1.0
	_calm = 0.0
	_alarm = 0
	_alarm_left = 0.0
	_expose(false)

# Called by the base class. The hunt feeds its queue one machine at a time.
func _build_roster(_number: int) -> Array[String]:
	max_alive = 0
	return []

func dismiss(fx: Effects) -> void:
	super(fx)
	active = false
	_expose(false)

func engaged() -> Array[Enemy]:
	return agents.filter(func(agent: Enemy) -> bool: return not agent.dormant)

func tick(dt: float, players: Array[Walker], fx: Effects, yaw := 0.0) -> void:
	if not active:
		return
	# An empty queue would end the wave, so keep one machine waiting.
	if _queue.is_empty():
		_queue.append(_next_machine())
	max_alive = agents.size() + CROWD[fallen] + SPACE_CROWD * (space - 1) + extra_crowd + _alarm
	super(dt, players, fx, yaw)
	if not active or preparation_left > 0.0:
		return
	if _alarm > 0:
		_alarm_left -= dt
		if _alarm_left <= 0.0:
			_alarm -= 1
			_alarm_left = 6.0
	var walker := _primary_player(players)
	if not walker:
		return
	_watch_agents(dt, walker)
	_watch_player(dt, walker, fx)
	for cache in districts.caches:
		if cache.reached(walker):
			cache.open()
			if cache.kind == Cache.Kind.UPGRADE:
				# Two larger machines answer the noise.
				_send(HEAVIES, 2)
			cache_opened.emit(cache)

func _next_machine() -> String:
	var roll := _rng.randf()
	if roll < LARGE_ODDS[fallen] and _large_count() < LARGE[fallen] + space - 1:
		return HEAVIES[_rng.randi_range(0, HEAVIES.size() - 1)]
	return "WEAVER" if roll > 0.72 else "SKITTERER"

func _large_count() -> int:
	var count := 0
	for enemy in live_enemies:
		if is_instance_valid(enemy) and enemy.hp > 0 and HEAVIES.has(enemy.archetype):
			count += 1
	for slot in _pending:
		count += int(slot.active and HEAVIES.has(slot.archetype))
	return count

func _send(kinds: Array, amount: int) -> void:
	for i in amount:
		_queue.push_front(kinds[_rng.randi_range(0, kinds.size() - 1)])
	_alarm += amount
	_alarm_left = 12.0

func _watch_agents(dt: float, walker: Walker) -> void:
	var near: Enemy
	for agent in agents:
		if not near or agent.position.distance_squared_to(walker.position) < near.position.distance_squared_to(walker.position):
			near = agent
	if engaged().is_empty() and near:
		_calm += dt
		if _calm >= PATIENCE or near.position.distance_to(walker.position) < NOTICE_RANGE:
			near.dormant = false
	else:
		_calm = 0.0
	# Damage wakes an Agent as well, so report from the state.
	for agent in agents:
		if not agent.dormant and not _awake.has(agent):
			_awake[agent] = true
			agent_woke.emit(agent)

func _watch_player(dt: float, walker: Walker, fx: Effects) -> void:
	if walker.spotted > 0.0:
		var roofed := Watchtower.roofed(walker.get_world_3d().direct_space_state, walker.chest())
		walker.spotted = maxf(0.0, walker.spotted - dt * (SHELTER_FADE if roofed else 1.0))
	if not watch:
		_watch_loitering(dt, walker, fx)
	elif watch.tick(dt, walker):
		if fx:
			fx.audio.play("lock", -10, &"Enemies", 0.6)
		spotted.emit()
	bolts_haste = SPOTTED_HASTE if walker.spotted > 0.0 else 1.0

func _watch_loitering(dt: float, walker: Walker, fx: Effects) -> void:
	if walker.velocity.length() > LOITER_SPEED:
		idle = 0.0
		_expose(false)
		return
	idle += dt
	if idle >= LOITER_TIME:
		if not exposed:
			_expose(true)
			if fx:
				fx.audio.play("lock", -12, &"Enemies", 0.6)
		_send(["SKITTERER"], 3)
		caught.emit()
		# Anyone still here in a while gets another visit.
		idle = LOITER_TIME - LOITER_REPEAT
	if exposed:
		_lamp.position = walker.position + Vector3.UP * 26.0
		_shaft.position = walker.position + Vector3.UP * 13.0

func _expose(on: bool) -> void:
	exposed = on
	_lamp.visible = on
	_shaft.visible = on

func _count_agent(enemy: Enemy) -> void:
	if not agents.has(enemy):
		return
	agents.erase(enemy)
	_awake.erase(enemy)
	fallen += 1
	_calm = 0.0
	for other in agents:
		other.gains += 1
