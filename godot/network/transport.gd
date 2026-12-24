@abstract
extends RefCounted

# Something about how others can join has changed.
signal changed

# One configured endpoint. On OK the session takes ownership of peer.
var peer: MultiplayerPeer
# What friends type to join, if this kind of session has one.
var code := ""
# Why it stopped, in words for the player.
var failure := ""

@abstract func host(max_clients: int) -> Error
@abstract func join() -> Error

# Called on every frame while the session is open.
func poll() -> void:
	pass

# Nobody else may join.
func lock() -> void:
	pass

func close() -> void:
	pass
