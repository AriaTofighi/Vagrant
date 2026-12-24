extends Resource

@export_group("Grapple")
# Seconds after the hook comes back, including a canceled shot.
@export var hook_cooldown := 6.0
# Seconds each kill takes off that. Killing with a grapple strike clears it.
@export var hook_kill_refund := 1.0
@export var swing_reach := 75.0
@export var hook_speed := 520.0
@export var minimum_flight := 0.03
@export var initial_pull := 52.0
@export var pull_duration := 0.12
# Later catches in one flight pull almost as hard as the first.
@export var chain_pull_fraction := 0.85
# The pull fades between these speeds across the cable.
@export var pull_fade_start := 30.0
@export var pull_fade_end := 60.0
@export var swing_minimum := 3.0
@export var swing_acceleration := 46.0
@export var swing_brake := 43.2
@export var swing_turn_rate := 2.5
@export var catch_fraction := 0.85
@export var release_bonus := 0.24
@export var swing_drag_threshold := 65.0
@export var aim_grace := 0.14
@export var cone := 8.0
# Grappling an enemy hauls the player into it at this speed. Zero turns it off.
@export var reel_speed := 62.0
@export var reel_exit := 27.0
@export var reel_lift := 13.0
@export var reel_damage := 120.0

@export_group("View")
@export var distance := 5.0
@export var shoulder := 0.78
@export var sensitivity := 0.105
@export var invert := false
@export var fov := 85.0
@export var speed_fov := 10.0
@export var bank := 4.0
@export_range(0.0, 1.0, 0.05) var shake := 0.8

@export_group("Carbine")
@export var rate := 9.0
@export var damage := 28
@export var weak_multiplier := 2.0

@export_group("Opposition")
@export var front_multiplier := 0.55
