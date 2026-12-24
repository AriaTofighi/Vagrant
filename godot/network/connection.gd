extends Node

const Transport = preload("res://network/transport.gd")
const MAX_PLAYERS := 4

# Use the scene's MultiplayerAPI for connection signals and get_peers().
# Starting a join only initiates the handshake.
var _peer: MultiplayerPeer
var _transport: Transport

func host(transport: Transport) -> Error:
	return _start(transport, true)

func join(transport: Transport) -> Error:
	return _start(transport, false)

func _start(transport: Transport, hosting: bool) -> Error:
	if not is_inside_tree():
		return ERR_UNCONFIGURED
	if _peer or (multiplayer.has_multiplayer_peer() and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		return ERR_ALREADY_IN_USE
	var error := transport.host(MAX_PLAYERS - 1) if hosting else transport.join()
	if error != OK:
		return error
	_peer = transport.peer
	_transport = transport
	multiplayer.multiplayer_peer = _peer
	multiplayer.connection_failed.connect(stop)
	multiplayer.server_disconnected.connect(stop)
	return OK

func _process(_dt: float) -> void:
	if _transport:
		_transport.poll()

# What friends type to join, if there is one.
func code() -> String:
	return _transport.code if _transport else ""

# Why the session ended, if the transport knows.
func failure() -> String:
	return _transport.failure if _transport else ""

func lock() -> void:
	if _transport:
		_transport.lock()

func remove_peer(id: int) -> Error:
	if not _peer or not multiplayer.is_server():
		return ERR_UNAUTHORIZED
	if not multiplayer.get_peers().has(id):
		return ERR_DOES_NOT_EXIST
	_peer.disconnect_peer(id)
	return OK

func stop() -> void:
	if not _peer:
		return
	multiplayer.connection_failed.disconnect(stop)
	multiplayer.server_disconnected.disconnect(stop)
	if multiplayer.multiplayer_peer == _peer:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_transport.close()
	_transport = null
	_peer.close()
	_peer = null

func _exit_tree() -> void:
	stop()
