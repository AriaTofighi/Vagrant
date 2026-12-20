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
var roll_pressed := false
var dive := false
var hook := false
var hook_pressed := false
var fire := false
var reload_pressed := false
