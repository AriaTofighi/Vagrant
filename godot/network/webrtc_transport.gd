extends "res://network/transport.gd"

# A session that needs no open port. The signaling server in server/ gives the
# host a code and passes a few messages between host and guest. After that they
# talk to each other directly, or through the relay if their routers refuse.

# Raise this with PROTOCOL in server/signaling.mjs.
const PROTOCOL := 1
const SETTING := "network/co_op/signaling_url"
const LETTERS := "BCDFGHJKMNPQRSTVWXZ23456789"
const CODE_LENGTH := 6
# Every channel above 0 that coop.gd uses. A late message must not hold up the
# next one, so these arrive in any order and the game skips the old ones.
const CHANNELS := [MultiplayerPeer.TRANSFER_MODE_UNRELIABLE]
const HANDSHAKE := 8.0
# How long two players have to find a way to each other.
const PATIENCE := 25.0
const RETRY := 3.0
# How long a guest who hung up may still turn out to be connected.
const GOODBYE := 5.0
const REASONS := {
	"unknown": "No session has that code.",
	"started": "That run has already started.",
	"full": "That session is full.",
	"gone": "The host left.",
	"version": "Update the game to play online.",
	"busy": "The server is busy. Try again in a minute.",
}

# Host: the server never answered, so there is no code to share.
var unreachable := false
var _url := ""
var _wanted := ""
var _socket: WebSocketPeer
var _greeted := false
var _got_code := false
var _answer_by := 0
var _hosting := false
var _locked := false
var _most := 0
var _retry_at := 0
var _give_up_at := 0
# Everyone who is still connecting, and when to stop trying.
var _links: Dictionary[int, WebRTCPeerConnection] = {}
var _deadlines: Dictionary[int, int] = {}

func _init(url: String, wanted := "") -> void:
	_url = url
	_wanted = wanted

static func available() -> bool:
	return ClassDB.class_exists(&"WebRTCLibPeerConnection") and address() != ""

static func address() -> String:
	return ProjectSettings.get_setting(SETTING, "")

# The code in what someone typed, or nothing if it is not one.
static func read_code(text: String) -> String:
	var plain := text.to_upper().replace("-", "").replace(" ", "")
	if plain.length() != CODE_LENGTH:
		return ""
	for letter in plain:
		if not LETTERS.contains(letter):
			return ""
	return plain

static func show_code(plain: String) -> String:
	return plain.left(3) + "-" + plain.substr(3)

func host(max_clients: int) -> Error:
	var server := WebRTCMultiplayerPeer.new()
	var error := server.create_server(CHANNELS)
	if error != OK:
		return error
	_hosting = true
	_most = max_clients
	error = _call_server()
	if error == OK:
		peer = server
	return error

func join() -> Error:
	var client := WebRTCMultiplayerPeer.new()
	var error := client.create_client(client.generate_unique_id(), CHANNELS)
	if error != OK:
		return error
	error = _call_server()
	if error == OK:
		peer = client
		_give_up_at = _in(HANDSHAKE + PATIENCE)
	return error

func lock() -> void:
	_locked = true
	_send({"type": "lock"})

func close() -> void:
	if _socket:
		_socket.close()
		# The goodbye only leaves on a poll.
		_socket.poll()
	_socket = null
	_links.clear()
	_deadlines.clear()

func poll() -> void:
	if _socket:
		_listen()
	elif _hosting and not _locked and not unreachable and failure == "" and Time.get_ticks_msec() >= _retry_at:
		if _call_server() != OK:
			_retry_at = _in(RETRY)
	if _hosting:
		_tidy()
	elif peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		# The server has done its part.
		if _socket:
			close()
	elif peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING \
			and (Time.get_ticks_msec() >= _give_up_at or (_links.has(1) and not _webrtc().has_peer(1))):
		_fail("Could not connect to the host.")

static func _in(seconds: float) -> int:
	return Time.get_ticks_msec() + roundi(seconds * 1000.0)

func _webrtc() -> WebRTCMultiplayerPeer:
	return peer as WebRTCMultiplayerPeer

# --- The signaling server ------------------------------------------------

func _call_server() -> Error:
	_greeted = false
	_got_code = false
	_socket = WebSocketPeer.new()
	_answer_by = _in(HANDSHAKE)
	var error := _socket.connect_to_url(_url)
	if error != OK:
		_socket = null
	return error

func _send(message: Dictionary) -> void:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(message))

func _listen() -> void:
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not _greeted:
		_greeted = true
		if _hosting:
			_send({"type": "host", "protocol": PROTOCOL})
		else:
			_send({"type": "join", "protocol": PROTOCOL, "code": _wanted, "id": peer.get_unique_id()})
	# Each message can end the session, which drops the socket.
	while _socket and _socket.get_available_packet_count() > 0:
		var message: Variant = JSON.parse_string(_socket.get_packet().get_string_from_utf8())
		if message is Dictionary:
			_hear(message)
	var ignored := (not _greeted or (_hosting and not _got_code)) and Time.get_ticks_msec() >= _answer_by
	if _socket and (state == WebSocketPeer.STATE_CLOSED or ignored):
		_hung_up()

func _hung_up() -> void:
	# A goodbye can overtake the last message, so it carries the reason too.
	var reason := _socket.get_close_reason()
	_socket = null
	if (not _hosting and REASONS.has(reason)) or (_hosting and reason in ["version", "busy"]):
		_fail(REASONS[reason])
		return
	if not _hosting:
		# Once both sides have every address, they no longer need the server.
		if not _links.has(1):
			_fail("Could not reach the join server.")
		return
	if _locked:
		return
	if code == "":
		# A host who had a code before keeps trying for a new one.
		unreachable = _retry_at == 0
	code = ""
	_retry_at = _in(RETRY)
	changed.emit()

func _hear(message: Dictionary) -> void:
	var id := int(message.get("id", 0)) if message.get("id", 0) is float else 0
	match message.get("type"):
		"code":
			code = str(message.get("code", ""))
			_got_code = true
			_retry_at = 1
			changed.emit()
		"guest":
			if _hosting:
				_welcome(id, message.get("ice"))
		"joined":
			if not _hosting and not _links.has(1):
				if _link(1, message.get("ice")) != OK:
					_fail("Could not connect to the host.")
		"offer":
			if not _hosting:
				var link := _find(id)
				if link and message.get("sdp") is String:
					link.set_remote_description("offer", message.sdp)
		"answer":
			if _hosting:
				var link := _find(id)
				if link and message.get("sdp") is String:
					link.set_remote_description("answer", message.sdp)
		"ice":
			var link := _find(id)
			if link and message.get("sdp") is String and message.get("mid") is String and message.get("index") is float:
				link.add_ice_candidate(message.mid, int(message.index), message.sdp)
		"left":
			# They may just have finished, a moment before this side notices.
			if _deadlines.has(id):
				_deadlines[id] = mini(_deadlines[id], _in(GOODBYE))
		"error":
			var reason: String = str(message.get("reason", ""))
			if not _hosting or reason in ["version", "busy"]:
				_fail(REASONS.get(reason, "Could not connect to the host."))

func _find(id: int) -> WebRTCPeerConnection:
	return _links.get(id if _hosting else 1)

func _fail(reason: String) -> void:
	failure = reason
	close()
	# The session notices on its next poll and ends.
	peer.close()
	if _hosting:
		changed.emit()

# --- Players -------------------------------------------------------------

func _welcome(id: int, ice: Variant) -> void:
	if id < 2 or _webrtc().has_peer(id):
		return
	if _places_taken() >= _most:
		_send({"type": "refuse", "id": id, "reason": "full"})
		return
	if _link(id, ice) == OK:
		_deadlines[id] = _in(PATIENCE)
		_links[id].create_offer()

# Someone who hung up before connecting does not keep a place.
func _places_taken() -> int:
	var soon := _in(GOODBYE)
	return _webrtc().get_peers().keys().filter(func(id: int) -> bool:
		return _webrtc().get_peer(id).connected or _deadlines.get(id, 0) > soon).size()

func _link(id: int, ice: Variant) -> Error:
	var link := WebRTCPeerConnection.new()
	var error := link.initialize({"iceServers": ice if ice is Array else []})
	if error != OK:
		return error
	link.session_description_created.connect(_described.bind(id))
	link.ice_candidate_created.connect(_found_address.bind(id))
	error = _webrtc().add_peer(link, id)
	if error == OK:
		_links[id] = link
	return error

func _described(type: String, sdp: String, id: int) -> void:
	if _links.has(id):
		_links[id].set_local_description(type, sdp)
		_send({"type": type, "id": id, "sdp": sdp})

func _found_address(mid: String, index: int, sdp: String, id: int) -> void:
	if not _links.has(id):
		return
	_send({"type": "ice", "id": id, "mid": mid, "index": index, "sdp": sdp})

# Host: forget who has connected, and give up on who never will.
func _tidy() -> void:
	for id: int in _links.keys():
		var there := _webrtc().has_peer(id)
		if there and not _webrtc().get_peer(id).connected:
			if Time.get_ticks_msec() < _deadlines[id]:
				continue
			_webrtc().remove_peer(id)
			_links[id].close()
		_links.erase(id)
		_deadlines.erase(id)
