extends Resource

@export var run_speed := 13.3
@export var sprint_speed := 19.95
@export var hop_gain := 0.22
@export var hop_bonus_limit := 1.0
# Keep the original 0.15 s run and 0.225 s sprint acceleration times.
@export var acceleration := 13.3 / 0.15
@export var brake := 115.0
@export var dash_speed := 33.75
@export var dash_carry_speed := 28.5
@export var dash_duration := 0.17
@export var dash_lift := 2.4
@export var steering := 26.0
@export var landing_drag := 8.0
@export var gravity := 42.0
@export var fall_gravity := 48.0
# Preserve the ground jump height at 120 Hz. Gravity acts on the first step.
@export var jump := 14.73
# The scripted benchmark supplies its original second jump to keep the route stable.
var air_jump := 0.0
@export var wall_push := 13.3
@export var grace := 0.09
@export var buffer := 0.11
@export var drag_threshold := 45.0
