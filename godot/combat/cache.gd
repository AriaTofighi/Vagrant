extends Node3D

# A locked crate on top of a climb. Reaching it opens it. The contents are
# worth the detour, and opening one tells the neighbours.
const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const REACH := 2.6
enum Kind { UPGRADE, HEALTH }

var kind := Kind.UPGRADE
var opened := false
var _beam: MeshInstance3D
var _lid: MeshInstance3D

func build(at: Vector3, contents: Kind) -> void:
	kind = contents
	position = at
	var tint := Kit.GOLD if kind == Kind.UPGRADE else Kit.WHITE
	Kit.box(self, Vector3.UP * 0.4, Vector3(1.5, 0.8, 1.0), Kit.INK)
	Kit.box(self, Vector3.UP * 0.42, Vector3(1.56, 0.14, 1.06), tint, 1.6)
	_lid = Kit.box(self, Vector3.UP * 0.88, Vector3(1.6, 0.16, 1.1), Kit.STEEL)
	# Visible across the bowl, so the route up starts with something to want.
	_beam = Kit.box(self, Vector3.UP * 11.0, Vector3(0.22, 20.0, 0.22), tint, 2.2)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func reset(present := true) -> void:
	opened = not present
	visible = present
	_beam.show()
	_lid.position = Vector3.UP * 0.88
	_lid.rotation = Vector3.ZERO

func reached(walker: Walker) -> bool:
	return not opened and walker.position.distance_to(position) < REACH

func open() -> void:
	opened = true
	_beam.hide()
	_lid.position = Vector3(0, 0.95, 0.5)
	_lid.rotation.x = -1.1
