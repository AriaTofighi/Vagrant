extends Resource

@export_group("Freestyle")
@export var freestyle := true
@export var swing_reach := 75.0
@export var initial_pull := 48.5
@export var swing_minimum := 3.0
@export var swing_acceleration := 23.75
@export var swing_brake := 43.2
@export var swing_turn_rate := 2.5
@export var catch_fraction := 0.70
@export var release_bonus := 0.085
@export var swing_drag_threshold := 60.0
@export var aim_grace := 0.12

@export_group("Hook")
@export var boost_acceleration := 32.0
@export var reach := 55.0
@export var minimum_length := 4.0
@export var cone := 8.0

@export_group("View")
@export var distance := 5.0
@export var shoulder := 0.78
@export var sensitivity := 0.105
@export var invert := false
@export var fov := 85.0
@export var speed_fov := 10.0
@export var bank := 4.0
@export var recoil := 0.35

@export_group("Carbine")
@export var rate := 9.0
@export var damage := 20
@export var weak_multiplier := 2

@export_group("Opposition")
@export var pursuer_health := 360
@export var warning := 0.9
@export var recovery := 1.1
@export var dash_speed := 35.0
@export var dash_range := 19.0
@export var drone_health := 60
