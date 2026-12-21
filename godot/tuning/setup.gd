extends Resource

@export_group("Grapple")
@export var swing_reach := 75.0
@export var hook_speed := 340.0
@export var minimum_flight := 0.05
@export var initial_pull := 38.0
@export var pull_duration := 0.15
@export var chain_pull_fraction := 0.40
@export var swing_minimum := 3.0
@export var swing_acceleration := 32.0
@export var swing_brake := 43.2
@export var swing_turn_rate := 2.5
@export var catch_fraction := 0.70
@export var release_bonus := 0.14
@export var swing_drag_threshold := 65.0
@export var aim_grace := 0.14
@export var cone := 8.0

@export_group("View")
@export var distance := 5.0
@export var shoulder := 0.78
@export var sensitivity := 0.105
@export var invert := false
@export var fov := 85.0
@export var speed_fov := 10.0
@export var bank := 4.0

@export_group("Carbine")
@export var rate := 9.0
@export var damage := 20
@export var weak_multiplier := 2.0

@export_group("Opposition")
@export var pursuer_health := 1200
@export var front_multiplier := 0.55
@export var warning := 0.9
@export var recovery := 1.35
@export var dash_speed := 35.0
@export var dash_range := 19.0
@export var drone_health := 60
