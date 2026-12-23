extends "res://combat/target.gd"

# A concrete block that stops bullets, bodies and beams until it breaks. The
# player can shoot it down, and The Constable charges straight through it.
const HEALTH := 260
const SIZE := Vector3(5.0, 2.8, 1.5)

# Hit for this much, whether or not it broke.
signal struck(amount: int)

# The routing obstacle to remove along with the block.
var footprint := AABB()
var routes: Array[AABB] = []

func build(at: Vector3, yaw: float, obstacles: Array[AABB]) -> void:
	_assemble(at)
	routes = obstacles
	position = at
	rotation.y = yaw
	Kit.hull(self, Vector3.UP * SIZE.y * 0.5, SIZE)
	Kit.box(shell, Vector3.UP * SIZE.y * 0.5, SIZE, Color("8b8580"))
	Kit.box(shell, Vector3.UP * (SIZE.y - 0.35), Vector3(SIZE.x + 0.05, 0.32, SIZE.z + 0.05), Kit.GOLD)
	for side: float in [-1.0, 1.0]:
		Kit.box(shell, Vector3(side * 1.7, SIZE.y * 0.42, 0), Vector3(0.5, SIZE.y * 0.84, SIZE.z + 0.08), Kit.INK)
	# Spikes along the top. Nobody is meant to sit here.
	for i in 7:
		var spike := Kit.box(shell, Vector3((i - 3) * 0.7, SIZE.y + 0.12, 0), Vector3(0.09, 0.3, 0.09), Kit.STEEL)
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	maximum = HEALTH
	reset()

func standing() -> bool:
	return hp > 0

func reset() -> void:
	if hp <= 0 or not routes.has(footprint):
		routes.append(footprint)
	hp = HEALTH
	collision_layer = 1
	show()

func damage(amount: int) -> bool:
	if hp <= 0:
		return false
	hp = maxi(0, hp - amount)
	struck.emit(amount)
	if hp > 0:
		return false
	collision_layer = 0
	routes.erase(footprint)
	hide()
	defeated.emit()
	return true

func present_hit(_weak: bool, lethal: bool, fx: Effects) -> void:
	if lethal:
		fx.audio.spatial("breakup", position, -9, &"Impacts", 0.8)
		fx.wreckage.scatter(position + Vector3.UP * SIZE.y * 0.5, 3.4)

func smash(fx: Effects) -> void:
	if damage(hp) and fx:
		present_hit(false, true, fx)
