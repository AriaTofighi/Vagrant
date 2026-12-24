extends RefCounted

# Frozen by the local driver before step(). The view is a local query
# input. A host must reconstruct it from validated aim and player state.
var sequence := 0
var tick := 0
var yaw := 0.0
var view := Transform3D.IDENTITY

var move := Vector2.ZERO
var jump := false # Press edge, including a tap between ticks.
var jump_held := false
var sprint := false
var dash_pressed := false
var auto_hop := false
var slide_pressed := false
var slide_held := false
var weapon_slot := 0 # 0 keeps the current weapon, 1 to 4 select a slot.
var weapon_steps := 0 # Signed wheel steps since the last direct selection.
var hook := false
var hook_pressed := false
var hover := false
var hover_pressed := false
var jump_hover := false # Holding a jump pressed in midair hovers.
var fire := false
var fire_pressed := false
var reload_pressed := false
var choice := 0 # 1 to 3 takes that upgrade while a run offers one.

func wish() -> Vector3:
	return Vector3(move.x, 0, move.y).rotated(Vector3.UP, yaw)
