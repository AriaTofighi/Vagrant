extends "res://network/transport.gd"

var _address: String
var _port: int

func _init(address: String, port: int) -> void:
	_address = address
	_port = port

func host(max_clients: int) -> Error:
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip(_address)
	var error := server.create_server(_port, max_clients)
	if error == OK:
		peer = server
	return error

func join() -> Error:
	var client := ENetMultiplayerPeer.new()
	var error := client.create_client(_address, _port)
	if error == OK:
		peer = client
	return error
