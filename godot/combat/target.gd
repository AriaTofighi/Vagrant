extends CharacterBody3D

# Anything the player's weapons can damage: the range plates and every enemy.
const Walker = preload("res://player/walker.gd")
const Kit = preload("res://art/kit.gd")
const Effects = preload("res://combat/effects.gd")
# Matches Weapon.Zone. Weapon preloads this script, so it cannot be preloaded here.
enum Zone { BODY, ARMOR, CORE }

signal defeated

var entity_id := 0
var hp := 0
var maximum := 0
var home := Vector3.ZERO
var elapsed := 0.0
var shell := Node3D.new()
var core := Area3D.new()
var _flash := 0.0
var _flash_paint := StandardMaterial3D.new()

# Add the mesh root and the weak-spot area. Call once, after add_child().
func _assemble(at: Vector3) -> void:
	home = at
	_flash_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_paint.albedo_color = Color(1.0, .53, .26, .49)
	_flash_paint.emission_enabled = true
	_flash_paint.emission = Color("ff7c35")
	collision_mask = 1
	add_child(shell)
	add_child(core)
	core.collision_mask = 0

# --- Virtual hooks -------------------------------------------------------

func reset() -> void:
	pass

# Return true when this hit defeats the target.
func damage(_amount: int) -> bool:
	return false

func hit_zone(hit: Dictionary, _from: Vector3) -> int:
	return Zone.CORE if hit.get("collider") is Area3D else Zone.BODY

func present_hit(_weak: bool, _lethal: bool, _fx: Effects) -> void:
	pass

func tick(_dt: float, _players: Array[Walker], _fx: Effects, _peaceful: bool) -> void:
	pass
