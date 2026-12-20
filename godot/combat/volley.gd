extends Node3D

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
signal incoming(victim: Walker, amount: int)

class Bolt:
	var part: MeshInstance3D
	var position: Vector3
	var velocity: Vector3
	var ttl := 0.0

var bolts: Array[Bolt] = []

func _ready() -> void:
	for i in range(9):
		var bolt := Bolt.new()
		bolt.part = Kit.box(self, Vector3.ZERO, Vector3(0.25, 0.25, 0.95), Kit.CORAL, 2.0)
		bolt.part.hide()
		bolts.append(bolt)

func launch(origin: Vector3, direction: Vector3) -> void:
	var count := 0
	for bolt in bolts:
		if bolt.ttl > 0:
			continue
		bolt.position = origin
		bolt.part.position = origin
		bolt.part.show()
		bolt.velocity = direction.rotated(Vector3.UP, (count - 1) * 0.15) * 15.0
		bolt.part.look_at(origin + bolt.velocity, Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP)
		bolt.ttl = 4.0
		count += 1
		if count == 3:
			break

func tick(dt: float) -> void:
	for bolt in bolts:
		if bolt.ttl <= 0:
			continue
		var from := bolt.position
		var to := from + bolt.velocity * dt
		var hit := Kit.ray(get_world_3d().direct_space_state, from, to, 1 | 8)
		bolt.ttl -= dt
		if not hit.is_empty():
			if hit.collider is Walker:
				incoming.emit(hit.collider, 10)
			bolt.ttl = 0
		bolt.position = to
		bolt.part.position = bolt.position
		bolt.part.visible = bolt.ttl > 0

func clear() -> void:
	for bolt in bolts:
		bolt.ttl = 0
		bolt.part.hide()
