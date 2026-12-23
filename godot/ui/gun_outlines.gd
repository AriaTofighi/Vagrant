extends RefCounted

# Gun silhouettes for the HUD and the upgrade cards.
const SIZE := Vector2(104, 32)
# Profiles face inward. Coordinates are local to a 104 × 32 drawing.
static var carbine := PackedVector2Array([
	Vector2(0, 9), Vector2(18, 9), Vector2(18, 6), Vector2(46, 6),
	Vector2(49, 1), Vector2(59, 1), Vector2(59, 6), Vector2(70, 6),
	Vector2(74, 10), Vector2(90, 10), Vector2(95, 7), Vector2(104, 7),
	Vector2(104, 23), Vector2(99, 23), Vector2(88, 16), Vector2(73, 16),
	Vector2(78, 29), Vector2(70, 29), Vector2(64, 19), Vector2(53, 19),
	Vector2(49, 31), Vector2(39, 29), Vector2(43, 17), Vector2(20, 17),
	Vector2(18, 14), Vector2(0, 14)
])
static var shotgun := PackedVector2Array([
	Vector2(0, 5), Vector2(56, 5), Vector2(59, 3), Vector2(68, 3),
	Vector2(72, 8), Vector2(85, 10), Vector2(100, 7), Vector2(104, 9),
	Vector2(104, 26), Vector2(98, 26), Vector2(75, 16), Vector2(66, 18),
	Vector2(48, 18), Vector2(46, 15), Vector2(5, 15), Vector2(5, 11),
	Vector2(0, 11)
])
static var locator := PackedVector2Array([
	Vector2(0, 9), Vector2(10, 6), Vector2(16, 6), Vector2(17, 8), Vector2(29, 8), Vector2(29, 2),
	Vector2(35, 2), Vector2(35, 8), Vector2(41, 7), Vector2(56, 6), Vector2(62, 5), Vector2(63, 0),
	Vector2(77, 0), Vector2(79, 5), Vector2(83, 5), Vector2(87, 1), Vector2(90, 1), Vector2(88, 7),
	Vector2(101, 6), Vector2(104, 8), Vector2(104, 20), Vector2(101, 20), Vector2(100, 12), Vector2(86, 13),
	Vector2(90, 27), Vector2(82, 28), Vector2(78, 16), Vector2(70, 16), Vector2(65, 30), Vector2(56, 28),
	Vector2(61, 16), Vector2(44, 15), Vector2(35, 12), Vector2(35, 18), Vector2(29, 18), Vector2(29, 12),
	Vector2(17, 12), Vector2(16, 14), Vector2(10, 14), Vector2(0, 11)
])
static var blaster := PackedVector2Array([
	Vector2(0, 4), Vector2(12, 3), Vector2(30, 3), Vector2(31, 6), Vector2(36, 6), Vector2(37, 3),
	Vector2(44, 3), Vector2(46, 0), Vector2(64, 0), Vector2(80, 1), Vector2(83, 5), Vector2(88, 7),
	Vector2(104, 6), Vector2(104, 25), Vector2(99, 25), Vector2(87, 14), Vector2(89, 27), Vector2(81, 28),
	Vector2(77, 18), Vector2(74, 18), Vector2(73, 31), Vector2(63, 31), Vector2(63, 19), Vector2(60, 22),
	Vector2(46, 22), Vector2(43, 17), Vector2(37, 17), Vector2(36, 14), Vector2(31, 14), Vector2(30, 17),
	Vector2(12, 17), Vector2(0, 16), Vector2(0, 13), Vector2(9, 13), Vector2(9, 7), Vector2(0, 7)
])
static var lever := PackedVector2Array([
	Vector2(52, 16), Vector2(56, 23), Vector2(74, 28), Vector2(80, 26), Vector2(76, 15)
])

# In the order of Weapon.Kind.
static func of(kind: int) -> PackedVector2Array:
	return [carbine, shotgun, locator, blaster][kind]
