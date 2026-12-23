extends RefCounted

# Momentum rewards fast, close fighting. Grapples, wall jumps, slides and dives near
# enemies build it, and so do close kills. A dash only holds it up. Running and sprinting never
# do, however fast. Without a move for a moment it drains, as it does far from
# enemies or after a hit.
# It raises damage, and kills near the player restore health in proportion.
const MAX_DAMAGE := 0.50
# Enemies within this distance keep speed worth something.
const ENGAGED := 40.0
const SLOW := 12.0
const FAST := 20.0
const FULL_SPEED := 40.0
const GAIN_FAST := 0.05
const GAIN_FULL := 0.13
const DRAIN_SLOW := 0.18
# On foot, or coasting on an old move.
const DRAIN_IDLE := 0.12
# How long one move counts for.
const MOVE_TIME := 1.2
const GROUND_DASH_TIME := 0.5
const DRAIN_AWAY := 0.08
# Landing or turning around costs nothing unless the player stays slow.
const GRACE := 0.7
# Core hits build it from any range. Landing shots while hovering holds it up.
const CORE_CARBINE := 0.012
const CORE_SHOTGUN := 0.05
const CORE_LOCATOR := 0.007
const HOVER_HOLD := 0.6
const TRICK := 0.12
const TRICK_REPEAT := 0.04
const KILL := 0.05
const KILL_LARGE := 0.14
const CLOSE := 12.0
const FAR := 30.0
const HURT := 0.15
# Health for a point-blank kill at full Momentum.
const HEAL := 3.0
const HEAL_LARGE := 9.0

var value := 0.0
# Set by the build. A lower fade keeps the meter up for longer.
var fade := 1.0
var extra_damage := 0.0
# The last healing, for the HUD.
var healed := 0
var healed_left := 0.0
var _slow_time := 0.0
var _move_left := 0.0
var _build_left := 0.0
var _hold := 0.0
var _owed := 0.0

func reset() -> void:
	value = 0.0
	healed = 0
	healed_left = 0.0
	_slow_time = 0.0
	_move_left = 0.0
	_build_left = 0.0
	_hold = 0.0
	_owed = 0.0

func damage_bonus() -> float:
	return (MAX_DAMAGE + extra_damage) * value

func add(amount: float) -> void:
	value = clampf(value + amount, 0.0, 1.0)

# The player used a movement mechanic. A dash only holds the meter up.
func move(seconds := MOVE_TIME, builds := true) -> void:
	_move_left = maxf(_move_left, seconds)
	if builds:
		_build_left = maxf(_build_left, seconds)

# nearest is the distance to the closest living enemy, or INF between waves.
func tick(dt: float, speed: float, nearest: float) -> void:
	healed_left = maxf(0.0, healed_left - dt)
	_hold = maxf(0.0, _hold - dt)
	_move_left = maxf(0.0, _move_left - dt)
	_build_left = maxf(0.0, _build_left - dt)
	_slow_time = _slow_time + dt if speed < SLOW else 0.0
	# Nothing to fight, so hold the meter until the next machine lands.
	if nearest == INF:
		return
	var idle := _move_left <= 0.0
	if _hold > 0.0 and (_slow_time > GRACE or nearest > ENGAGED or idle):
		return
	if _slow_time > GRACE:
		add(-DRAIN_SLOW * fade * dt)
	elif nearest > ENGAGED:
		add(-DRAIN_AWAY * fade * dt)
	elif idle:
		add(-DRAIN_IDLE * fade * dt)
	elif speed >= FAST and _build_left > 0.0:
		add(lerpf(GAIN_FAST, GAIN_FULL, smoothstep(FAST, FULL_SPEED, speed)) * dt)

# Slow guns earn more for each hit than fast ones.
func core_hit(amount: float) -> void:
	add(amount)

func hover_hit() -> void:
	_hold = HOVER_HOLD

func trick(fresh: bool) -> void:
	add(TRICK if fresh else TRICK_REPEAT)

func hurt() -> void:
	add(-HURT)

# Returns the whole points of health earned. Fractions carry to the next kill.
func kill(distance: float, large: bool) -> int:
	var close := 1.0 - smoothstep(CLOSE, FAR, distance)
	_owed += (HEAL_LARGE if large else HEAL) * close * value
	add((KILL_LARGE if large else KILL) * close)
	var whole := floori(_owed)
	_owed -= whole
	return whole

func show_heal(amount: int) -> void:
	if amount <= 0:
		return
	healed = healed + amount if healed_left > 0.0 else amount
	healed_left = 1.2
