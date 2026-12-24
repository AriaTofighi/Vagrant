extends SceneTree

# Real sessions with join codes, over WebRTC and a signaling server on this
# computer. Needs Node, and "npm ci" once in the server folder.
#   godot --headless --path godot --script res://tools/online_check.gd
# Add "session", "lobby" or "away" after -- to run only that part.
# To force everything through a relay, start coturn and add its address and
# secret: -- relay 127.0.0.1:3478 secret
const Practice = preload("res://practice.gd")
const Coop = preload("res://network/coop.gd")
const WebRTCTransport = preload("res://network/webrtc_transport.gd")
const ENetTransport = preload("res://network/enet_transport.gd")

# Shares only addresses on the relay, so no other way is left.
class RelayOnly extends WebRTCTransport:
	func _found_address(mid: String, index: int, sdp: String, id: int) -> void:
		if sdp.contains("typ relay"):
			super(mid, index, sdp, id)

var failures := 0
var worlds: Array[Practice] = []
var reasons: Dictionary[Practice, String] = {}
var node := 0
var port := 30000 + (OS.get_process_id() * 7 + 4242) % 20000
var relay := ""
var secret := ""

func _initialize() -> void:
	_run()

func expect(condition: bool, what: String) -> void:
	if not condition:
		failures += 1
		print("FAIL ", what)

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() == 3 and args[0] == "relay":
		relay = args[1]
		secret = args[2]
	ProjectSettings.set_setting(WebRTCTransport.SETTING, "ws://127.0.0.1:%d" % port)
	expect(WebRTCTransport.available(), "the WebRTC extension is loaded")
	codes()
	var all := args.is_empty()
	if not args.has("away") and await start_server():
		if all or args.has("session") or relay != "":
			await session()
		if all or args.has("lobby"):
			await lobby()
	stop_server()
	if all or args.has("away"):
		await no_server()
	print("PASS" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)

func start_server() -> bool:
	OS.set_environment("PORT", str(port))
	OS.set_environment("TURN_URL", "turn:" + relay if relay != "" else "")
	OS.set_environment("TURN_SECRET", secret)
	node = OS.create_process("node", [ProjectSettings.globalize_path("res://").path_join("../server/signaling.mjs")])
	var up := false
	for i in 50:
		var probe := StreamPeerTCP.new()
		probe.connect_to_host("127.0.0.1", port)
		OS.delay_msec(100)
		probe.poll()
		up = probe.get_status() == StreamPeerTCP.STATUS_CONNECTED
		if up:
			break
	expect(up, "the signaling server starts. Install Node and run npm ci in the server folder")
	return up

func stop_server() -> void:
	if node > 0:
		OS.kill(node)
	node = 0

func add() -> Practice:
	var home := Node.new()
	root.add_child(home)
	set_multiplayer(SceneMultiplayer.new(), home.get_path())
	var view := SubViewport.new()
	view.name = "View"
	view.own_world_3d = true
	home.add_child(view)
	var world := Practice.new()
	world.name = "World"
	world.automated = true
	world.load_saved_settings = false
	view.add_child(world)
	worlds.append(world)
	world.coop.closed.connect(func(reason: String) -> void: reasons[world] = reason)
	return world

func close() -> void:
	for i in range(worlds.size() - 1, -1, -1):
		worlds[i].coop.leave()
	await process_frame
	for world in worlds:
		world.get_parent().get_parent().queue_free()
	worlds.clear()
	reasons.clear()
	await process_frame

# In real seconds, since the network does not follow the game's clock.
func until(done: Callable, seconds := 10.0) -> bool:
	# After a failure the rest usually fails too, so do not wait long for it.
	var end := Time.get_ticks_msec() + roundi((seconds if failures == 0 else minf(seconds, 1.0)) * 1000.0)
	while Time.get_ticks_msec() < end:
		if done.call():
			return true
		await process_frame
		OS.delay_msec(2)
	return done.call()

func host() -> Practice:
	var world := add()
	var transport: WebRTCTransport = RelayOnly.new(WebRTCTransport.address()) if relay != "" else null
	expect(world.coop.host(transport) == OK, "hosting starts")
	expect(await until(func() -> bool: return world.coop.code() != ""), "the host gets a code")
	return world

func join(code: String) -> Practice:
	var world := add()
	var transport: WebRTCTransport = RelayOnly.new(WebRTCTransport.address(), code) if relay != "" else null
	expect(world.coop.join(WebRTCTransport.show_code(code).to_lower(), transport) == OK, "joining starts")
	return world

func turned_away(world: Practice, words: String) -> void:
	await until(func() -> bool: return reasons.has(world), 5.0)
	expect(reasons.get(world, "nothing").contains(words), "told '%s', not '%s'" % [words, reasons.get(world, "nothing")])
	expect(not world.coop.online, "and back outside")

func codes() -> void:
	expect(WebRTCTransport.read_code(" bcd-fgh ") == "BCDFGH", "a code can be typed loosely")
	for address in ["192.168.1.20", "localhost", "BCDFG", "BCDFGA", "::1", "my-pc.lan", ""]:
		expect(WebRTCTransport.read_code(address) == "", "%s is not a code" % address)

func session() -> void:
	print("-- session")
	var first := await host()
	var code := first.coop.code()
	for i in 2:
		join(code)
		expect(await until(func() -> bool: return worlds.all(func(each: Practice) -> bool: return each.coop.slots.size() == i + 2)), "guest %d is in" % (i + 1))
	first.coop.launch(77)
	expect(await until(func() -> bool:
		for world in worlds:
			if world.run and world.run.state == world.run.State.CHOOSING:
				world._choice = 1
		return worlds.all(func(world: Practice) -> bool: return world.run and not world.run.halted() and not world.coop.held)), "everyone is in the fight")
	# Guests hear about each other through the host.
	for world in worlds:
		world.player.max_health = 100000
		world.player.health = 100000
	worlds[1].player.position = Vector3(12, 0.1, 18)
	expect(await until(func() -> bool:
		var body: Node3D = worlds[2].coop.friends.get(worlds[1].multiplayer.get_unique_id())
		return body and body.position.distance_to(worlds[1].player.position) < 1.0), "one guest sees another move")
	await turned_away(join(code), "already started")
	worlds[2].coop.leave()
	expect(await until(func() -> bool: return first.coop.slots.size() == 2), "a guest can leave")
	expect(first.coop.active and worlds[1].coop.active, "and the others play on")
	first.coop.leave()
	await turned_away(worlds[1], "host left")
	await close()

func lobby() -> void:
	print("-- lobby")
	await turned_away(join("BBBBBB"), "No session")
	var first := await host()
	var code := first.coop.code()
	# Leaving halfway through does not take a place.
	var hasty := join(code)
	await until(func() -> bool: return not hasty.coop.connection._transport._links.is_empty())
	hasty.coop.leave()
	for i in 3:
		var guest := join(code)
		expect(await until(func() -> bool: return guest.coop.slots.size() == i + 2), "seat %d fills" % (i + 2))
	await turned_away(join(code), "full")
	expect(first.coop.slots.size() == 4, "four players stay")
	# Everyone keeps playing when the server goes away, and a new code follows.
	stop_server()
	expect(await until(func() -> bool: return first.coop.code() == ""), "the old code disappears")
	await until(func() -> bool: return false, 0.5)
	expect(first.coop.slots.size() == 4 and first.multiplayer.get_peers().size() == 3, "nobody is dropped")
	await start_server()
	expect(await until(func() -> bool: return first.coop.code() != "", 15.0), "a new code arrives")
	expect(not first.coop.by_address, "without changing the session")
	await close()

func no_server() -> void:
	print("-- no server")
	var guest := join("BBBBBB")
	await until(func() -> bool: return reasons.has(guest), 15.0)
	expect(reasons.get(guest, "").contains("join server"), "a guest hears that the server is away")
	var first := add()
	first.coop.host()
	# Another copy of the game may hold the port. Then hosting ends and says so.
	expect(await until(func() -> bool: return first.coop.by_address or reasons.has(first), 15.0), "hosting falls back to an address")
	if first.coop.online:
		var near := add()
		near.coop.join("127.0.0.1")
		expect(await until(func() -> bool: return near.coop.slots.size() == 2), "and a friend nearby can join")
	await close()
