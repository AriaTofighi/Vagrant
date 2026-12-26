extends Resource

@export var run_speed := 13.3
@export var sprint_speed := 19.95
@export var hop_bonus_limit := 1.0
@export var hop_friction := 0.65
@export var slide_drag := 3.5
# Speed added by sliding out of a run, up to the limit, once per cooldown.
@export var slide_boost := 6.5
@export var slide_boost_limit := 26.0
@export var slide_boost_min_speed := 10.0
@export var slide_boost_cooldown := 3.0
@export var downhill_gain := 1.85
@export var slide_steering := 18.0
# Degrees a second a slide can turn, however fast it is.
@export var slide_turn_degrees := 130.0
# Pulling back against a slide.
@export var slide_brake := 13.0
@export var dive_acceleration := 48.0
@export var dive_transfer := 0.15
@export var dive_bonus_limit := 6.0
@export_range(0.0, 90.0, 1.0) var dive_turn_degrees := 45.0
# Keep the original 0.15 s run and 0.225 s sprint acceleration times.
@export var acceleration := 13.3 / 0.15
@export var brake := 100.0
@export var dash_speed := 33.75
@export var dash_carry_speed := 28.5
@export_range(0.0, 1.0, 0.01) var dash_side_carry := 0.88
@export var dash_duration := 0.17
@export var ground_dash_cooldown := 0.85
# Seconds before the ground can give an air dash back. Wall jumps give it back
# at once. Runs set this, so dashing alone does not carry a fight.
@export var air_dash_rest := 0.0
@export var dash_lift := 2.4
@export var dash_climb := 14.5
@export_range(0.0, 1.0, 0.01) var dash_climb_horizontal := 0.78
@export var steering := 34.0
@export var landing_drag := 8.0
# Speed past this fades away, in any direction.
@export var drag_threshold := 65.0
@export var gravity := 42.0
@export var fall_gravity := 48.0
# Preserve the ground jump height at 120 Hz. Gravity acts on the first step.
@export var jump := 14.73
# The scripted benchmark supplies its original second jump to keep the route stable.
var air_jump := 0.0
@export var wall_push := 13.3
@export var wall_slide_speed := 4.5
@export var wall_brake := 125.0
# Push into a wall in the air to run up it. Landing or a wall jump allows another.
@export var climb_speed := 11.5
@export var climb_time := 0.75
@export var grace := 0.09
@export var buffer := 0.11

@export_group("Hover")
@export_range(0.0, 1.0, 0.01) var hover_gravity_scale := 0.12
@export var hover_max_fall := 2.2
# Hover starts only once the climb has slowed to this.
@export var hover_start_rise := 0.5
@export var hover_fall_brake := 72.0
@export var hover_steering_scale := 1.25
@export var hover_drain_rate := 1.0 / 2.75
@export_range(0.0, 1.0, 0.01) var hover_min_start := 0.15
@export var hover_recharge_delay := 0.35
@export var hover_passive_rate := 0.08
@export var hover_move_rate := 0.0045
@export var hover_damage_rate := 0.0012
@export var hover_damage_cap := 0.30
@export var hover_kill_bonus := 0.25
@export var hover_tech_bonus := 0.12
