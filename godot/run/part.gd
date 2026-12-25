extends RefCounted

# One part of a class: its Exploit, its dash or its passive. The run calls
# these hooks, and a part overrides the ones it needs. A part owns whatever it
# leaves in the world and removes it in clear().
const Enemy = preload("res://combat/enemy.gd")
const Weapon = preload("res://combat/weapon.gd")
const Source = preload("res://combat/source.gd")

var run
var game:
	get: return run.game

func _init(owner) -> void:
	run = owner

# A new Space, a new run or a change of build. Leave nothing behind.
func clear() -> void:
	pass

# The run is over, and so is this part.
func release() -> void:
	clear()

# After the player moved, once per step of the fight.
func tick(_dt: float) -> void:
	pass

# The player pressed the Exploit button. Returns whether anything happened.
func use() -> bool:
	return false

# The Exploit hit an enemy that survived it.
func exploit_hit(_enemy: Enemy) -> void:
	pass

# A shot is about to hit, or just did. The first one scales it.
func bonus(_enemy: Enemy) -> float:
	return 1.0

func shot_hit(_enemy: Enemy, _amount: float, _shot: Weapon.Shot) -> void:
	pass

# The player's own Exploit just went off.
func repeat_exploit() -> void:
	pass

# Enemies the HUD should mark, even through walls.
func shown() -> Array:
	return []

# Something died to the player.
func destroyed(_enemy: Enemy) -> void:
	pass

# Called before an enemy is freed.
func forget(_enemy: Enemy) -> void:
	pass
