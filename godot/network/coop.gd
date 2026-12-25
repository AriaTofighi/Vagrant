extends Node

# A co-op run. One player hosts and up to three join. Everyone runs their own
# character, gun and upgrades, so nothing they do waits for the network. The
# host runs the machines, the Space and its rules, and sends out what happens.
#
# Attacks travel as what they are: a bolt, a ring, a mortar. Each game flies
# its own copy and only ever hurts its own player, so a dodge that worked on
# your screen worked. Contact hits come from the host, and hits on machines go
# back to it as claims.
#
# The world stands still for everybody while anyone has a choice to make.
const Connection = preload("res://network/connection.gd")
const ENetTransport = preload("res://network/enet_transport.gd")
const WebRTCTransport = preload("res://network/webrtc_transport.gd")
const Transport = preload("res://network/transport.gd")
const Feed = preload("res://network/feed.gd")
const StandIn = preload("res://player/stand_in.gd")
const Wanderer = preload("res://player/wanderer.gd")
const Walker = preload("res://player/walker.gd")
const Enemy = preload("res://combat/enemy.gd")
const Contract = preload("res://run/contract.gd")
const Hazards = preload("res://combat/hazards.gd")
const Weapon = preload("res://combat/weapon.gd")
const Build = preload("res://run/build.gd")
const Afterimage = preload("res://art/afterimage.gd")

# Raise this whenever a message changes. Both sides have to match.
const VERSION := 11
const PORT := 27641
const FRAME_STEPS := 6
const STATE_STEPS := 4
# Each extra player adds this share of health to Agents, this much to other
# machines, and this many machines to the crowd.
const AGENT_HEALTH := 0.6
const MACHINE_HEALTH := 0.25
const CROWD := 3
# Each player's colour on the HUD and in the lobby, host first.
const TINTS: Array[Color] = [Color("f2c14e"), Color("5fd4e6"), Color("8fe08a"), Color("d59bff")]
const RESCUE_REACH := 3.4
const RESCUE_TIME := 3.0
const RESCUE_HEALTH := 0.4
const RESCUE_COVER := 2.0
const LAST_BREATH := 0.5
# A kill that the host has not confirmed after this long did not happen.
const DOUBT := 1.5
# No status a guest asks for lasts longer than this.
const MOST_STATUS := 8.0

signal lobby_changed
signal closed(reason: String)

var game
var connection := Connection.new()
var online := false
var hosting := false
# This session is found by address, because there is no code for it.
var by_address := false
# A run is on.
var active := false
# Someone is still choosing.
var held := false
# Everyone in the session, host first. The place in this list is their number.
var slots: Array[int] = []
var friends: Dictionary[int, StandIn] = {}
var models: Dictionary[int, Wanderer] = {}
# Every friend's build and the number of the run it belongs to.
var _builds: Dictionary[int, Array] = {}
var _shown := 0
var run_seed := 0
var run_pool := 0
var tier := 0
# What the host picked in the lobby.
var wanted_tier := 0
# How far along a friend is with picking this player up.
var rescue := 0.0
var _number := 0
# Bytes of movement sent to each guest, and over how many seconds.
var sent := 0
var sending := 0.0
var _steps := 0
var _told := true
var _busy: Dictionary[int, bool] = {}
var _arrived: Dictionary[int, int] = {}
# The last step heard from each player. Movement can arrive out of order.
var _heard: Dictionary[int, int] = {}
var _votes: Dictionary[int, int] = {}
var _offered: Array = []
var _all_down := 0.0
var _images: Dictionary[int, Afterimage] = {}
# Host: every machine that the others know about. Guests: their copies.
var _feeds: Dictionary[int, Feed] = {}
var _marks: Dictionary[int, Array] = {}
var _dead: Dictionary[int, bool] = {}
var _events: Array = []
var _claims: Array = []
var _doubts: Dictionary[int, float] = {}
# What happened since the last message about this player.
var _dashed := false
var _jumped := 0
var _landed := 0.0

const PhaseDash = preload("res://run/glitch/phase_dash.gd")

var _unverified: Dictionary[int, float] = {}
var _image_pool: Dictionary[int, Array] = {}
var _last_agent_shot_kind := -1
var _last_agent_shot_weak := false

func _init(world) -> void:
	game = world
	name = "Coop"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	connection.name = "Connection"
	add_child(connection)
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(func() -> void: hello.rpc_id(1, VERSION))
	multiplayer.connection_failed.connect(func() -> void:
		var reason := connection.failure()
		_ended(reason if reason != "" else "Could not reach that address."))
	multiplayer.server_disconnected.connect(_ended.bind("The host left."))
	game.projectiles.fired.connect(func(from: Vector3, velocity: Vector3, damage: int, radius: float, ttl: float) -> void:
		_note(["bolt", from, velocity, damage, radius, ttl]))
	game.hazards.spawned.connect(func(kind: String, values: Array) -> void: _note(["hazard", kind, values]))
	game.fx.audio.cue.connect(func(id: String, at: Vector3, db: float, pitch: float) -> void: _note(["cue", id, at, db, pitch]))
	game.shot_fired.connect(_shot)

func _peer_connected(id: int) -> void:
	if connection._peer is ENetMultiplayerPeer:
		var enet := (connection._peer as ENetMultiplayerPeer).get_peer(id)
		if enet:
			enet.throttle_configure(5000, 2, 0)
	if online and hosting and id != 1:
		_unverified[id] = 5.0

# --- Joining -------------------------------------------------------------

# Without a transport, friends join with a code from the signaling server.
func host(transport: Transport = null) -> Error:
	if not transport and WebRTCTransport.available():
		transport = WebRTCTransport.new(WebRTCTransport.address())
	by_address = not transport is WebRTCTransport
	var error := connection.host(transport if transport else ENetTransport.new("*", PORT))
	if error == OK and not by_address:
		transport.changed.connect(_code_changed, CONNECT_DEFERRED)
	if error == OK:
		online = true
		hosting = true
		slots = [1]
		lobby_changed.emit()
	return error

# The server never answered, so fall back to a session that friends on the same
# network can still find.
func _code_changed() -> void:
	var transport := connection._transport as WebRTCTransport
	if not transport or not hosting:
		return
	if transport.failure != "":
		_ended(transport.failure)
		return
	if transport.unreachable and not active:
		connection.stop()
		by_address = true
		if connection.host(ENetTransport.new("*", PORT)) != OK:
			_ended("Could not host. Another program may be using port %d." % PORT)
			return
	lobby_changed.emit()

func code() -> String:
	return connection.code()

# Takes a code or an address.
func join(address: String, transport: Transport = null) -> Error:
	var typed := WebRTCTransport.read_code(address)
	if not transport and typed != "" and WebRTCTransport.available():
		transport = WebRTCTransport.new(WebRTCTransport.address(), typed)
	var error := connection.join(transport if transport else ENetTransport.new(address, PORT))
	if error == OK:
		online = true
		hosting = false
		slots = []
	return error

func leave() -> void:
	if online:
		_ended("")

func _ended(reason: String) -> void:
	if not online:
		return
	var playing := active
	online = false
	_unverified.clear()
	_close_run()
	slots.clear()
	_heard.clear()
	_builds.clear()
	hosting = false
	connection.stop()
	if playing and reason != "" and game.home:
		game.show_home()
		game.home.show_coop(reason)
	closed.emit(reason)

func number_of(peer: int) -> int:
	return slots.find(peer) + 1

func my_number() -> int:
	return number_of(multiplayer.get_unique_id())

# Where this player stands at the start of a Space, next to the others.
func place() -> Vector3:
	return Vector3([0.0, 1.8, -1.8, 3.6, -3.6][my_number()], 0, 0) if active and slots.size() > 1 else Vector3.ZERO

func party() -> int:
	return maxi(1, slots.size()) if active else 1

func guest() -> bool:
	return active and not hosting

@rpc("any_peer", "call_remote", "reliable")
func hello(version: int) -> void:
	if not hosting:
		return
	var id := multiplayer.get_remote_sender_id()
	_unverified.erase(id)
	var reason := ""
	if version != VERSION:
		reason = "The host has a different version of the game."
	elif active:
		reason = "That run has already started."
	elif slots.size() >= Connection.MAX_PLAYERS:
		reason = "That session is full."
	if reason != "":
		refuse.rpc_id(id, reason)
		get_tree().create_timer(1.0).timeout.connect(func() -> void: connection.remove_peer(id))
		return
	if not slots.has(id):
		slots.append(id)
	lobby.rpc(slots)
	lobby_changed.emit()

@rpc("authority", "call_remote", "reliable")
func refuse(reason: String) -> void:
	# Not from inside the message that the connection is still reading.
	_ended.call_deferred(reason)

@rpc("authority", "call_remote", "reliable")
func lobby(everyone: Array) -> void:
	slots.assign(everyone)
	for fid: int in friends.keys():
		if not slots.has(fid):
			_drop_friend(fid)
		else:
			friends[fid].slot = number_of(fid)
	lobby_changed.emit()

func _peer_left(id: int) -> void:
	_unverified.erase(id)
	slots.erase(id)
	_heard.erase(id)
	_builds.erase(id)
	_drop_friend(id)
	if hosting:
		for record: Dictionary in [_busy, _arrived, _votes]:
			record.erase(id)
		lobby.rpc(slots)
		if active:
			game.wave_spawner.party = party()
			game.director.extra = party() - 1
			for fid: int in friends:
				friends[fid].slot = number_of(fid)
			_update_hold()
			_check_arrivals()
			_check_votes()
	elif active:
		for fid: int in friends:
			friends[fid].slot = number_of(fid)
	lobby_changed.emit()

# --- Starting and ending a run -------------------------------------------

# Host only. Also starts the next run from the results screen.
func launch(value := randi()) -> void:
	if hosting:
		connection.lock()
		open_run.rpc(_number + 1, value, game.unlocks.pool(), mini(wanted_tier, game.tier_limit()), slots)

@rpc("authority", "call_local", "reliable")
func open_run(number: int, value: int, pool: int, level: int, everyone: Array) -> void:
	if not everyone.has(multiplayer.get_unique_id()):
		return
	_close_run()
	_number = number
	run_seed = value
	run_pool = pool
	tier = level
	slots.assign(everyone)
	active = true
	held = true
	_told = true
	_shown = 0
	for id in slots:
		_busy[id] = true
		if id != multiplayer.get_unique_id():
			_add_friend(id)
	game.open_coop()
	var hunt = game.wave_spawner
	if not hunt.enemy_defeated.is_connected(_enemy_down):
		hunt.enemy_defeated.connect(_enemy_down)
		hunt.beacon.connect(func(id: String, at: Vector3, seconds: float) -> void: _note(["beacon", id, at, seconds]))
		hunt.cache_opened.connect(func(cache) -> void: _note(["cache", hunt.districts.caches.find(cache)]))
		hunt.caught.connect(func() -> void:
			if guest():
				_claims.append(["caught"]))

func _close_run() -> void:
	active = false
	held = false
	rescue = 0.0
	_all_down = 0.0
	for id: int in friends.keys():
		_drop_friend(id)
	_busy.clear()
	game.director.extra = 0
	if is_instance_valid(game.model):
		game.model.rotation.x = 0.0
	_forget_space()

var _pose_out := StreamPeerBuffer.new()
var _pose_in := StreamPeerBuffer.new()
var _pose_seq := 0
var _last_pose_seq := -1
var _last_status: Array = []
var _frame_heartbeat := 0

func _forget_space() -> void:
	_arrived.clear()
	_votes.clear()
	_offered.clear()
	_feeds.clear()
	_marks.clear()
	_dead.clear()
	_events.clear()
	_claims.clear()
	_doubts.clear()
	_pose_seq = 0
	_last_pose_seq = -1
	_last_status = []
	_frame_heartbeat = 0
	_last_agent_shot_kind = -1
	_last_agent_shot_weak = false

func _add_friend(id: int) -> void:
	var body := StandIn.new()
	body.peer = id
	body.slot = number_of(id)
	body.pushed.connect(func(peer: int, kind: String, value: Variant) -> void:
		if hosting:
			push.rpc_id(peer, kind, value))
	game.register_player(body)
	friends[id] = body
	var model := Wanderer.new()
	model.remote = true
	game.add_child(model)
	models[id] = model
	var pool: Array[Afterimage] = []
	for i in PhaseDash.MOST:
		var ghost := Afterimage.new()
		game.add_child(ghost)
		pool.append(ghost)
	_image_pool[id] = pool

func _drop_friend(id: int) -> void:
	if not friends.has(id):
		return
	var model := models[id]
	model.queue_free()
	models.erase(id)
	if _image_pool.has(id):
		for ghost: Afterimage in _image_pool[id]:
			if is_instance_valid(ghost):
				ghost.queue_free()
		_image_pool.erase(id)
	_images.erase(id)
	var body := friends[id]
	friends.erase(id)
	# Machines may still be looking at them.
	for enemy: Enemy in game.enemies:
		if enemy.current_target == body:
			enemy.current_target = null
	game.remove_child(body)
	body.queue_free()

# --- Every step ----------------------------------------------------------

func _process(dt: float) -> void:
	if not active or held:
		return
	for id in friends:
		var body := friends[id]
		var model := models[id]
		if model.held != body.kind:
			model.equip(body.kind as Weapon.Kind)
		model.rotation.x = 0.0
		model.draw = move_toward(model.draw, 1.0, dt / Weapon.BOW_DRAW) if body.drawing else 0.0
		model.loaded = body.drawing or body.firing <= 0.0
		model.pose(body, body.yaw, body.aim, dt, body.firing > 0.0)
		_lay_down(model, body.down())
		if _image_pool.has(id):
			for ghost: Afterimage in _image_pool[id]:
				ghost.run_down(dt)

func _physics_process(dt: float) -> void:
	if online and hosting:
		var reason := connection.failure()
		if reason != "":
			_ended(reason)
			return
		for id: int in _unverified.keys():
			_unverified[id] -= dt
			if _unverified[id] <= 0.0:
				_unverified.erase(id)
				connection.remove_peer(id)
	if not active or not game.run:
		return
	_steps += 1
	var halted: bool = game.run.halted()
	if halted != _told:
		_told = halted
		if hosting:
			_set_busy(1, halted)
		else:
			report.rpc_id(1, _number, halted)
	if hosting:
		_judge()
		if _steps % FRAME_STEPS == 0:
			_send_frame()
			if not held:
				_send_poses()
	elif not _claims.is_empty() and _steps % STATE_STEPS == 0:
		claim.rpc_id(1, _epoch(), _claims)
		_claims = []
	if _steps % STATE_STEPS == 0:
		if not held:
			_send_state()
		_send_build()

# Called by the game on each step that the world moves.
func tick(dt: float) -> void:
	if not active:
		return
	var p: Walker = game.player
	_dashed = _dashed or p.dash_started
	if p.jump_number != Walker.Jump.NONE:
		_jumped = p.jump_number
	_landed = maxf(_landed, p.landing_speed)
	for id in friends:
		friends[id].advance(dt)
	_rescue(dt)
	for id: int in _doubts.keys():
		_doubts[id] -= dt
		if _doubts[id] <= 0.0:
			_doubts.erase(id)
			var enemy := _machine(id)
			if enemy and enemy.hp <= 0:
				enemy.rise(maxi(1, _marks.get(id, [1])[0]))

func _lay_down(model: Wanderer, down: bool) -> void:
	model.rotation.x = -PI * 0.46 if down else 0.0
	if down:
		model.position.y += 0.25

func present_player() -> void:
	if active:
		_lay_down(game.model, down())

func down() -> bool:
	return active and game.player.health <= 0

func others_up() -> bool:
	return friends.values().any(func(body: StandIn) -> bool: return not body.down())

# Standing close to a friend who is down picks them up. It happens in the game
# of whoever is on the floor, which knows where everybody is.
func _rescue(dt: float) -> void:
	var p: Walker = game.player
	if not down():
		rescue = 0.0
		return
	var close := friends.values().any(func(body: StandIn) -> bool:
		return not body.down() and body.position.distance_to(p.position) < RESCUE_REACH)
	rescue = maxf(0.0, rescue + dt / RESCUE_TIME * (1.0 if close else -0.5))
	if rescue >= 1.0:
		rescue = 0.0
		p.health = roundi(p.max_health * RESCUE_HEALTH)
		p.hover_charge = 1.0
		p.protection = RESCUE_COVER
		game.fx.audio.play("equip", -8, &"Movement", 1.3)

# The run ends when nobody is left standing.
func _judge() -> void:
	if held or game.run.state != game.run.State.FIGHTING or not down() or others_up():
		_all_down = 0.0
		return
	_all_down += 1.0 / Engine.physics_ticks_per_second
	if _all_down >= LAST_BREATH:
		_all_down = 0.0
		lose.rpc()

@rpc("authority", "call_local", "reliable")
func lose() -> void:
	if active and game.run:
		game.run.end_run_loss()

# --- Waiting for each other ----------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func report(number: int, busy: bool) -> void:
	if hosting and number == _number:
		_set_busy(multiplayer.get_remote_sender_id(), busy)

func _set_busy(id: int, busy: bool) -> void:
	if slots.has(id):
		_busy[id] = busy
	_update_hold()

func _update_hold() -> void:
	var anyone := _busy.values().has(true)
	if anyone != held:
		hold.rpc(anyone)

@rpc("authority", "call_local", "reliable")
func hold(on: bool) -> void:
	held = on

func waiting() -> int:
	return _busy.values().count(true)

# This player has taken everything the last Space owed them.
func arrive(space: int) -> void:
	if hosting:
		_note_arrival(1, space)
	else:
		arrival.rpc_id(1, space)

@rpc("any_peer", "call_remote", "reliable")
func arrival(space: int) -> void:
	if hosting:
		_note_arrival(multiplayer.get_remote_sender_id(), space)

func _note_arrival(id: int, space: int) -> void:
	_arrived[id] = space
	_check_arrivals()

func _check_arrivals() -> void:
	var run = game.run
	if not run or not run._between or not _offered.is_empty():
		return
	for id in slots:
		if _arrived.get(id, 0) != run.space:
			return
	_offered = run.draw_contracts().map(func(each: Contract) -> Array: return [each.place, each.agent, each.focus, each.hard])
	open_contracts.rpc(_offered)

@rpc("authority", "call_local", "reliable")
func open_contracts(offered: Array) -> void:
	if active and game.run:
		game.run.show_contracts(offered.map(_contract))

static func _contract(data: Array) -> Contract:
	var each := Contract.new()
	each.place = data[0]
	each.agent = data[1]
	each.focus = data[2]
	each.hard = data[3]
	return each

func vote(index: int) -> void:
	if hosting:
		_count_vote(1, index)
	else:
		ballot.rpc_id(1, index)

@rpc("any_peer", "call_remote", "reliable")
func ballot(index: int) -> void:
	if hosting:
		_count_vote(multiplayer.get_remote_sender_id(), index)

func _count_vote(id: int, index: int) -> void:
	if index >= 0 and index < _offered.size() and slots.has(id):
		_votes[id] = index
		_check_votes()

# Most votes wins. The host settles a tie.
func _check_votes() -> void:
	if _offered.is_empty() or not slots.all(func(id: int) -> bool: return _votes.has(id)):
		return
	var best: int = _votes[1]
	for index in _offered.size():
		if _votes.values().count(index) > _votes.values().count(best):
			best = index
	go_on.rpc(game.run.space + 1, _offered[best])

@rpc("authority", "call_local", "reliable")
func go_on(space: int, contract: Array) -> void:
	if not active or not game.run or game.run.space + 1 != space:
		return
	_forget_space()
	game.run.go_on(null if contract.is_empty() else _contract(contract))

# --- Players -------------------------------------------------------------

func _send_state() -> void:
	var p: Walker = game.player
	state.rpc(_steps, StandIn.describe(p, game.cam.aim, game.cam.yaw, game.weapon.kind, game.weapon.drawing,
		[_dashed, _jumped, _landed], rescue))
	_dashed = false
	_jumped = 0
	_landed = 0.0

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func state(step: int, data: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	var body: StandIn = friends.get(id)
	if body and step > _heard.get(id, -1):
		_heard[id] = step
		body.receive(data)

# Only when it changes, for the build screen.
func _send_build() -> void:
	var mine: Array = game.run.build.pack()
	if mine.hash() != _shown:
		_shown = mine.hash()
		loadout.rpc(_number, mine)

# It can arrive before the host's word that the run has started, so it is kept
# with the number of its run.
@rpc("any_peer", "call_remote", "reliable")
func loadout(number: int, data: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	var build: Build = Build.unpack(data)
	if build and slots.has(id):
		_builds[id] = [number, build]

# What a friend is carrying. Until they say, only the gun in their hands.
func build_of(id: int) -> Build:
	if _builds.has(id) and _builds[id][0] == _number:
		return _builds[id][1]
	var build := Build.new()
	build.gun = friends[id].kind as Weapon.Kind
	return build

func _shot(shot: Weapon.Shot) -> void:
	if not active:
		return
	var ends := PackedVector3Array()
	for impact in shot.impacts:
		if ends.size() < 16:
			ends.append(impact.point)
	if ends.is_empty():
		ends.append(game.model.muzzle() + shot.heading * 60.0)
	gunfire.rpc(shot.kind, ends)

@rpc("any_peer", "call_remote", "unreliable", 1)
func gunfire(kind: int, ends: PackedVector3Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not models.has(id) or not active or ends.size() > 16:
		return
	var model := models[id]
	friends[id].firing = 0.25
	model.fire(true)
	var from := model.muzzle()
	var gun := clampi(kind, 0, 3) as Weapon.Kind
	for end in ends:
		game.rounds.bullets.copy(from, end, gun)
	game.fx.audio.spatial(["carbine", "shotgun", "bow", "blaster"][gun], from, -13, &"Weapons")

# What a friend's Exploit and copies look like. Their game does the damage, and
# it arrives as claims like any other hit.
func show_pulse(at: Vector3, reach: float) -> void:
	if active:
		pulse.rpc(at, reach)

@rpc("any_peer", "call_remote", "unreliable", 1)
func pulse(at: Vector3, reach: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if active and game.run and friends.has(id) and at.is_finite():
		game.run.shock.wave(at, clampf(reach, 0.0, 40.0), 0.35, TINTS[clampi(friends[id].slot - 1, 0, TINTS.size() - 1)], 0.45)

func show_copy(seconds: float) -> void:
	if active:
		copied.rpc(seconds)

@rpc("any_peer", "call_remote", "unreliable", 1)
func copied(seconds: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not active or not models.has(id) or not _image_pool.has(id):
		return
	var pool: Array = _image_pool[id]
	var pick: Afterimage = pool[0]
	for ghost: Afterimage in pool:
		if not ghost.visible:
			pick = ghost
			break
		if ghost._life < pick._life:
			pick = ghost
	pick.appear(models[id], clampf(seconds, 0.0, 5.0))
	_images[id] = pick

func note_agent_hit(kind: int, weak: bool) -> void:
	_last_agent_shot_kind = kind
	_last_agent_shot_weak = weak

# A machine touched someone else's character, so tell their game.
func pass_on(body: StandIn, amount: int, source: String) -> void:
	if not hosting or not active or body.protection > 0.0 or body.down():
		return
	body.protection = game.active_difficulty.player_protection
	struck.rpc_id(body.peer, amount, source)

@rpc("authority", "call_remote", "reliable")
func struck(amount: int, source: String) -> void:
	if active:
		game.hurt(game.player, amount, source)

@rpc("authority", "call_remote", "reliable")
func push(kind: String, value: Variant) -> void:
	if not active or game.player.health <= 0:
		return
	if kind == "yank" and value is Vector3:
		game.player.yank(value)
	elif kind == "spot" and value is float:
		game.player.spot(value)

# --- Machines, from the host ---------------------------------------------

func _epoch() -> int:
	return _number * 16 + game.run.space

func _note(event: Array) -> void:
	if active and hosting and friends.size() > 0:
		_events.append(event)

func _enemy_down(enemy: Enemy) -> void:
	if not active or not hosting:
		return
	_note_spawns()
	_dead[enemy.entity_id] = true
	_note(["down", enemy.entity_id, 1 if enemy.struck_by == 0 else enemy.struck_by, enemy._last_push])

func _note_spawns() -> void:
	for enemy: Enemy in game.enemies:
		var id := enemy.entity_id
		if not _feeds.has(id):
			_feeds[id] = Feed.new(enemy)
			_marks[id] = _mark(enemy)
			_note(["spawn", id, enemy.archetype, enemy.position, enemy.maximum, _marks[id]])

func _mark(enemy: Enemy) -> Array:
	var bits := int(enemy.threat_urgent) | int(enemy.dormant) << 1 | int(enemy.warded) << 2 | int(enemy.enraged) << 3 | int(enemy.guarding) << 4 | int(enemy.slow_left > 0.0) << 6 | int(enemy.seized > 0.0) << 7
	return [enemy.hp, bits, enemy.threat_label, enemy.phase if "phase" in enemy else 0]

func _send_frame() -> void:
	if friends.is_empty():
		_events.clear()
		return
	_note_spawns()
	var here := {}
	for enemy: Enemy in game.enemies:
		here[enemy.entity_id] = true
	for id: int in _feeds.keys():
		if not here.has(id):
			if not _dead.has(id):
				_note(["gone", id])
			_feeds.erase(id)
			_marks.erase(id)
			continue
		var enemy := _feeds[id].enemy
		var mark := _mark(enemy)
		if mark != _marks[id]:
			_marks[id] = mark
			_note(["mark", id, mark])
	var hunt = game.wave_spawner
	var status: Array = hunt.status()
	_frame_heartbeat += 1
	if _events.is_empty() and status == _last_status and _frame_heartbeat < 4:
		return
	_frame_heartbeat = 0
	_last_status = status
	frame.rpc(_epoch(), hunt.preparation_left, hunt.districts.clock(), status, _events)
	_events = []

func _send_poses() -> void:
	if friends.is_empty():
		return
	_pose_out.clear()
	_pose_seq += 1
	for id: int in _feeds:
		var feed: Feed = _feeds[id]
		if is_instance_valid(feed.enemy) and feed.enemy.hp > 0:
			feed.write(_pose_out, id, (_pose_seq + id) % 10 == 0)
	sending += float(FRAME_STEPS) / Engine.physics_ticks_per_second
	if _pose_out.data_array.is_empty():
		return
	sent += _pose_out.data_array.size()
	poses.rpc(_epoch(), _pose_seq, _pose_out.data_array)

@rpc("authority", "call_remote", "reliable")
func frame(epoch: int, preparation: float, clock: float, status: Array, events: Array) -> void:
	if not active or hosting or not game.run or epoch != _epoch():
		return
	var hunt = game.wave_spawner
	hunt.preparation_left = preparation
	hunt.districts.set_clock(clock)
	for event: Array in events:
		_replay(event)
	hunt.apply_status(status)

@rpc("authority", "call_remote", "unreliable_ordered", 1)
func poses(epoch: int, seq: int, data: PackedByteArray) -> void:
	if not active or hosting or not game.run or epoch != _epoch() or seq <= _last_pose_seq:
		return
	_last_pose_seq = seq
	_pose_in.data_array = data
	_pose_in.seek(0)
	while _pose_in.get_available_bytes() >= 5:
		var eid := _pose_in.get_u32()
		if not Feed.read(_pose_in, _feed(eid)):
			break

func _feed(id: int) -> Feed:
	var feed: Feed = _feeds.get(id)
	if feed and not is_instance_valid(feed.enemy):
		_feeds.erase(id)
		return null
	return feed

func _machine(id: int) -> Enemy:
	var feed := _feed(id)
	return feed.enemy if feed else null

func _replay(event: Array) -> void:
	var hunt = game.wave_spawner
	match event[0]:
		"spawn":
			var enemy: Enemy = game.spawn_copy(event[2], event[3])
			enemy.maximum = event[4]
			enemy.hp = event[4]
			enemy.claimed.connect(_claim_hit.bind(event[1]))
			hunt.adopt(enemy)
			if enemy.agent:
				enemy.arrive()
			var feed := Feed.new(enemy)
			_feeds[event[1]] = feed
			enemy.feed = feed
			_apply_mark(event[1], event[5])
		"mark": _apply_mark(event[1], event[2])
		"down":
			var enemy := _machine(event[1])
			_feeds.erase(event[1])
			_marks.erase(event[1])
			_doubts.erase(event[1])
			if enemy:
				var killer: int = 0 if event[2] == multiplayer.get_unique_id() else event[2]
				enemy.struck_by = killer
				if enemy.hp > 0:
					enemy.puppet = false
					enemy._last_push = event[3]
					enemy.claimant = killer
					var lethal := enemy.slay()
					enemy.claimant = 0
					enemy.struck_by = killer
					enemy.present_hit(false, lethal, game.fx)
					if enemy.struck_by == 0:
						game.run._destroyed(enemy, 0)
						if enemy.agent and _last_agent_shot_kind >= 0:
							game.player.add_hover_charge(game.motion.hover_kill_bonus)
							var gun = game.weapon
							var build = game.run.build
							if build.top("paid_in_full") and _last_agent_shot_weak:
								gun.refund(ceili(gun.capacity / 3.0))
							if _last_agent_shot_kind == Weapon.Kind.SHOTGUN and build.has("personal_space") \
									and game.run.center(enemy).distance_to(game.player.chest()) <= game.run.CLOSE_KILL + enemy.marker_height * 0.3:
								gun.refund(int(build.stat("personal_space", "shells")))
							if _last_agent_shot_kind == Weapon.Kind.BOW and build.has("forwarding"):
								var from: Vector3 = game.run.center(enemy)
								var next: Array[Enemy] = game.run.nearest(from, 40.0, int(build.stat("forwarding", "arrows")), [enemy])
								if not next.is_empty():
									var fake := Weapon.Shot.new()
									fake.kind = Weapon.Kind.BOW
									fake.draw = 1.0
									fake.eye = game.cam.eye
									fake.base = Weapon.BOW_DAMAGE
									fake.scale = game.run.shot_power()
									fake.weak_multiplier = game.tune.weak_multiplier
									fake.front_multiplier = game.tune.front_multiplier
									game.run.arm(fake)
									for i in next.size():
										game.rounds.fork(game.rounds.dart(fake, i + 1, build.percent("forwarding", "damage_pct")), from, next[i])
							_last_agent_shot_kind = -1
							_last_agent_shot_weak = false
				hunt.lose(enemy)
		"gone":
			var enemy := _machine(event[1])
			_feeds.erase(event[1])
			_marks.erase(event[1])
			if enemy:
				hunt.drop(enemy)
		"bolt":
			# It already has the host's speed.
			game.projectiles.fire_bolt(event[1], event[2] / game.projectiles.haste, event[3], event[4], event[5])
		"hazard":
			if Hazards.KINDS.has(event[1]):
				game.hazards.callv("spawn_" + event[1], event[2])
		"cue": game.fx.audio.spatial(event[1], event[2], event[3], &"Enemies", event[4])
		"beacon":
			hunt.show_beacon(event[1], event[2], event[3])
			game.fx.audio.spatial("anchor", event[2], -16, &"Enemies")
		"cache":
			var cache = hunt.districts.caches[event[1]]
			cache.open()
			hunt.cache_opened.emit(cache)

func _apply_mark(id: int, mark: Array) -> void:
	var enemy := _machine(id)
	if not enemy:
		return
	_marks[id] = mark
	if enemy.hp > 0:
		enemy.hp = maxi(1, mark[0])
	var bits: int = mark[1]
	var urgent := bits & 1 != 0
	if urgent != enemy.threat_urgent:
		enemy.threat_urgent = urgent
		if enemy.has_method("_set_edges"):
			enemy.call("_set_edges", 3.4 if urgent else 1.7)
	enemy.dormant = bits & 2 != 0
	enemy.warded = bits & 4 != 0
	enemy.guarding = bits & 16 != 0
	# Shown for as long as the host says. Its own count is what matters.
	for status: Array in [[64, "slow_left"], [128, "seized"]]:
		if bits & status[0]:
			enemy.set(status[1], maxf(enemy.get(status[1]), 9.0))
			enemy._wear()
		elif enemy.get(status[1]) > 0.0 and enemy.get(status[1]) > 3.0:
			enemy.set(status[1], 0.0)
			enemy._wear()
	if bits & 8 and not enemy.enraged:
		enemy.enraged = true
		enemy.enraged_changed.emit()
	enemy.threat_label = mark[2]
	if "phase" in enemy and enemy.phase != mark[3]:
		enemy.phase = mark[3]
		enemy.turned.emit(enemy.phase)

# --- Hits on machines, from the guests -----------------------------------

func _claim_hit(kind: String, amount: float, way: Vector3, id: int) -> void:
	var enemy := _machine(id)
	var killed := kind == "hit" and enemy != null and enemy.hp <= 0
	_claims.append([kind, id, amount, way, killed] if kind == "hit" else [kind, id, amount, way])
	if killed and not _doubts.has(id):
		_doubts[id] = DOUBT

@rpc("authority", "call_remote", "reliable")
func claim_ack(id: int, left: int) -> void:
	if not active or hosting:
		return
	_doubts.erase(id)
	var enemy := _machine(id)
	if enemy and enemy.hp <= 0:
		enemy.rise(maxi(1, left))

@rpc("any_peer", "call_remote", "reliable")
func claim(epoch: int, list: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not hosting or not active or not game.run or epoch != _epoch() or not friends.has(id):
		return
	var hunt = game.wave_spawner
	for each: Array in list:
		match each[0]:
			"hit", "drag":
				var enemy := _machine(each[1])
				if not enemy or enemy.hp <= 0 or not each[3] is Vector3:
					continue
				if each[0] == "drag":
					enemy.drag(each[3], each[2])
					continue
				if each[3] != Vector3.ZERO:
					enemy.shove(each[3], each[2])
				enemy.claimant = id
				var lethal := enemy.damage(int(each[2]))
				enemy.claimant = 0
				enemy.present_hit(false, lethal, game.fx)
				if each.size() > 4 and each[4] and is_instance_valid(enemy) and enemy.hp > 0:
					claim_ack.rpc_id(id, each[1], enemy.hp)
			"slow", "seize":
				var enemy := _machine(each[1])
				if not enemy or enemy.hp <= 0 or not each[3] is Vector3:
					continue
				if each[0] == "slow":
					enemy.slow(clampf(float(each[2]), 0.0, Enemy.MOST_SLOW), clampf(each[3].x, 0.0, MOST_STATUS))
				else:
					enemy.seize(clampf(float(each[2]), 0.0, MOST_STATUS))
			"caught": hunt._send(["SKITTERER"], 3)
