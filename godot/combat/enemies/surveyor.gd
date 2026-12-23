extends "res://combat/enemies/kestrel.gd"

# A Kestrel that measures you for the wrong side of the fence. It marks out a
# plot around you and then switches the fence on, so leave before it closes or
# go over the top. Below half health the plot shrinks into a smaller one while
# you are inside.
const SIZE := 1.65
const PLOT_REST := 6.0
const PLOT_WARNING := 1.15
const PLOT_TIME := 3.4
const PLOT_RADIUS := 13.0
const PLOT_RANGE := 70.0
const FENCE_DAMAGE := 14
const POSTS := 4
const SHRINK := 0.55
const BEAM_DAMAGE := 24

var plots := 0
var _plot_rest := 0.0
var _inner_left := -1.0
var _inner_at := Vector3.ZERO
var _inner_turn := 0.0

func _build() -> void:
	super()
	base_hp = 3400
	marker_height = 1.6 * SIZE
	chase_clearance = 1.9
	cruise = 17.0
	grow(SIZE, get_children() + core.get_children())

func _reset_state() -> void:
	super()
	plots = 0
	_plot_rest = 2.0
	_inner_left = -1.0

func _stand_down() -> void:
	super()
	_inner_left = -1.0

func muzzle() -> Vector3:
	return global_position + MUZZLE * SIZE

func _double_shot() -> bool:
	return false

func _shoot(from: Vector3, direction: Vector3, victim: Walker, _amount: int, fx: Effects) -> void:
	super(from, direction, victim, BEAM_DAMAGE, fx)

func think(dt: float, victim: Walker, fx: Effects) -> void:
	super(dt, victim, fx)
	if _inner_left > 0.0:
		_inner_left -= dt
		if _inner_left <= 0.0:
			_fence(_inner_at, PLOT_RADIUS * SHRINK, _inner_turn, 0.8, PLOT_TIME * 0.6)
	_plot_rest = maxf(0.0, _plot_rest - dt)
	if _plot_rest > 0.0 or not hazards or state == State.LOCK or state == State.FOLLOWUP \
			or global_position.distance_to(victim.position) > PLOT_RANGE:
		return
	_plot_rest = PLOT_REST * difficulty.cooldown_scale
	plots += 1
	# Around where they will be, on whatever is under that.
	var at := inside_arena(victim.position + victim.velocity.slide(Vector3.UP).limit_length(20.0) * 0.6, 4.0)
	var under := Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * 1.5, at + Vector3.DOWN * 60.0, 1)
	if not under.is_empty():
		at.y = under.position.y
	var warning := maxf(0.8, PLOT_WARNING * difficulty.windup_scale)
	_inner_turn = _rng.randf() * TAU
	_fence(at, PLOT_RADIUS, _inner_turn, warning, PLOT_TIME)
	if enraged:
		_inner_at = at
		_inner_left = warning + 0.7
	if fx:
		fx.audio.spatial("lock", at, -8, &"Enemies", 0.85)

func _fence(at: Vector3, radius: float, turn: float, warning: float, seconds: float) -> void:
	var posts := POSTS
	for i in posts:
		var a := at + Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * i / posts) * radius
		var b := at + Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * (i + 1) / posts) * radius
		hazards.spawn_fence(a, b, warning, seconds, scaled_damage(FENCE_DAMAGE))
