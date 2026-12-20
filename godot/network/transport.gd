@abstract
extends RefCounted

# One configured endpoint. On OK the session takes ownership of peer.
var peer: MultiplayerPeer

@abstract func host(max_clients: int) -> Error
@abstract func join() -> Error
