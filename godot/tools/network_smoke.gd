extends Node

const Connection = preload("res://network/connection.gd")
const ENetTransport = preload("res://network/enet_transport.gd")
var connection := Connection.new()
var hosting := false
var visitor := 0
var acknowledged := false
var finished := false

func _ready() -> void:
	add_child(connection)
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["host", "join"]:
		finish(false, "Expected -- host or -- join")
		return
	hosting = args[0] == "host"
	var endpoint := ENetTransport.new("127.0.0.1", 27641)
	multiplayer.peer_connected.connect(on_peer)
	multiplayer.peer_disconnected.connect(on_departure)
	multiplayer.connection_failed.connect(finish.bind(false, "Connection failed"))
	multiplayer.server_disconnected.connect(on_disconnect)
	var error := connection.host(endpoint) if hosting else connection.join(endpoint)
	if error != OK:
		finish(false, error_string(error))
		return
	print("Listening on loopback" if hosting else "Connecting to loopback")
	get_tree().create_timer(15.0).timeout.connect(finish.bind(false, "Timeout"))

func on_peer(id: int) -> void:
	if hosting:
		visitor = id
		challenge.rpc_id(id, id)

@rpc("authority", "call_remote", "reliable")
func challenge(id: int) -> void:
	if hosting or id != multiplayer.get_unique_id():
		finish(false, "Incorrect peer ID")
		return
	acknowledged = true
	reply.rpc_id(1, id)

@rpc("any_peer", "call_remote", "reliable")
func reply(id: int) -> void:
	if not hosting or visitor != id or multiplayer.get_remote_sender_id() != id:
		finish(false, "Incorrect sender")
		return
	acknowledged = true
	if connection.remove_peer(id) != OK:
		finish(false, "Disconnect failed")

func on_departure(id: int) -> void:
	if hosting:
		finish(acknowledged and id == visitor, "Host exchange and peer departure")

func on_disconnect() -> void:
	if not hosting:
		finish(acknowledged, "Client exchange and server disconnect")

func finish(success: bool, detail: String) -> void:
	if finished:
		return
	finished = true
	print("PASS " if success else "FAIL ", detail)
	get_tree().quit(0 if success else 1)
