extends RefCounted

# These tune the pilot's decisions and inputs. The Walker and the arena use
# the same physics, resources and damage rules at every skill level.
const PROFILES := ["Average", "Experienced", "Expert", "Reference"]
const DEFAULT := "Experienced"
const REFERENCE := "Reference"

# Keep reaction delays separate from mouse speed so a small improvement in
# perception does not also accelerate every phase of a correction.
var aim_error: float
var reaction: float
var turn_speed: float

# Original movement values for Reference. Durations are 120 Hz ticks except
# for the projectile prediction horizon, which is in seconds.
var plan_ticks := 10
var key_ticks := 1
var directions := 12
var predict_seconds := 0.85
var air_correction := 1.0
var dash_at := 1
var jump_at := 11
var hook_interval := 1.0
var release_delay := 0
var reference := false

func _init(profile: String) -> void:
	reference = profile == REFERENCE
	if reference:
		return
	var i := PROFILES.find(profile)
	aim_error = [1.08, 0.85, 0.77][i]
	reaction = [1.06, 0.91, 0.84][i]
	turn_speed = [0.94, 1.08, 1.15][i]
	plan_ticks = [23, 17, 13][i]
	key_ticks = [12, 8, 5][i]
	directions = [8, 10, 12][i]
	predict_seconds = [0.36, 0.52, 0.68][i]
	air_correction = [0.48, 0.70, 0.87][i]
	dash_at = [14, 8, 4][i]
	jump_at = [34, 22, 15][i]
	hook_interval = [1.60, 1.27, 1.08][i]
	release_delay = [16, 9, 5][i]
