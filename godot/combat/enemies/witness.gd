extends "res://combat/enemies/kestrel.gd"

# The Agent of the Overlook. An oversized Kestrel. Its beam locks and fires, it
# scatters bolts while it moves, and it shells anyone who hides from it. Below
# half health the beam fires twice. The first attack it gains is a decoy with a
# beam of its own, and the second sets fire to whatever the beams hit.
const SIZE := 1.75
const SCATTER_WINDUP := 0.55
const SCATTER_REST := 3.4
const SCATTER_RANGE := 58.0
const DECOY_DELAY := 0.34
const DECOY_DAMAGE := 24

var decoy_at := Vector3.ZERO
var decoy_dir := Vector3.FORWARD
var decoy_live := false
var _decoy_left := -1.0
var _scatter_left := -1.0
var _scatter_rest := 0.0
var _decoy: Node3D
var _decoy_laser: MeshInstance3D

func _build() -> void:
	super()
	base_hp = 3600
	marker_height = 1.6 * SIZE
	chase_clearance = 2.0
	cruise = 16.0
	shell.scale = Vector3.ONE * SIZE
	for body: Node in [self, core]:
		for part in body.get_children():
			if part is CollisionShape3D:
				part.position *= SIZE
				(part.shape as BoxShape3D).size *= SIZE
	_decoy = shell.duplicate(0) as Node3D
	_decoy.top_level = true
	add_child(_decoy)
	var ghost := Kit.material(Kit.CORAL, 1.4).duplicate() as StandardMaterial3D
	ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost.albedo_color.a = 0.34
	for part: GeometryInstance3D in _decoy.find_children("*", "GeometryInstance3D", true, false):
		part.material_override = ghost
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decoy.hide()
	_decoy_laser = Kit.rod(self, Kit.CORAL, 2.4)
	_decoy_laser.top_level = true

func _reset_state() -> void:
	super()
	_scatter_left = -1.0
	_scatter_rest = 2.0
	_drop_decoy()

func _stand_down() -> void:
	super()
	_scatter_left = -1.0
	_drop_decoy()

func _on_defeated() -> void:
	super()
	_drop_decoy()

func muzzle() -> Vector3:
	return global_position + MUZZLE * SIZE

func _double_shot() -> bool:
	return enraged or super()

func think(dt: float, victim: Walker, fx: Effects) -> void:
	var before := state
	var fired := shots
	super(dt, victim, fx)
	if state == State.LOCK and before != State.LOCK:
		_scatter_left = -1.0
		if gains >= 1:
			_raise_decoy(victim)
	_scatter(dt, victim, fx)
	if decoy_live:
		_aim_decoy(dt, victim, shots > fired, fx)

# --- Scatter -------------------------------------------------------------

func _scatter(dt: float, victim: Walker, fx: Effects) -> void:
	_scatter_rest = maxf(0.0, _scatter_rest - dt)
	if state != State.COOLDOWN and state != State.REPOSITION:
		return
	if _scatter_left < 0.0:
		if _scatter_rest > 0.0 or muzzle().distance_to(victim.chest()) > SCATTER_RANGE \
				or not cover_line_clear(muzzle(), victim.chest()):
			return
		_scatter_left = maxf(0.4, SCATTER_WINDUP * difficulty.windup_scale)
		if fx:
			fx.audio.spatial("lock", global_position, -10, &"Enemies", 1.7)
	threat_label = "VOLLEY"
	threat_urgent = true
	_scatter_left -= dt
	if _scatter_left > 0.0:
		return
	_scatter_left = -1.0
	_scatter_rest = SCATTER_REST * difficulty.cooldown_scale
	threat_label = ""
	threat_urgent = false
	if volley_pool:
		var from := muzzle()
		var forward := from.direction_to(victim.chest() + victim.velocity * 0.35)
		volley_pool.launch_ring(from, forward, 7, deg_to_rad(11.0), 21.0, scaled_damage(11))
		volley_pool.fire_bolt(from, forward * 21.0, scaled_damage(11), 0.44, 4.8)
	if fx:
		fx.audio.spatial("volley", global_position, -8, &"Enemies", 1.15)

# Cover breaks the lock, so the next thing over the wall is a shell.
func _abort(victim: Walker) -> void:
	super(victim)
	if hazards and victim.is_on_floor():
		hazards.spawn_mortar(muzzle(), victim.position, 1.25, 4.6, scaled_damage(18))

# --- Decoy and fire ------------------------------------------------------

# Opposite the player, so stepping out of one beam can walk into the other.
func _raise_decoy(victim: Walker) -> void:
	var across := (victim.global_position - global_position).slide(Vector3.UP)
	decoy_at = _clamp_envelope(victim.global_position + across.normalized() * clampf(across.length(), 16.0, 30.0)
			+ Vector3.UP * (global_position.y - victim.global_position.y))
	decoy_dir = decoy_at.direction_to(victim.chest())
	decoy_live = true
	_decoy_left = -1.0
	_decoy.global_position = decoy_at
	_decoy.show()

func _aim_decoy(dt: float, victim: Walker, fired: bool, fx: Effects) -> void:
	if state == State.REPOSITION:
		_drop_decoy()
		return
	if fired and _decoy_left < 0.0:
		_decoy_left = DECOY_DELAY
	if _decoy_left < 0.0 or _decoy_left > FREEZE:
		decoy_dir = _turned(decoy_dir, decoy_at.direction_to(victim.chest()), difficulty.kestrel_turn_deg * dt)
	var level := decoy_dir.slide(Vector3.UP)
	_decoy.global_basis = Basis(Vector3.UP, atan2(-level.x, -level.z)).scaled(Vector3.ONE * SIZE)
	var hit := Kit.ray(get_world_3d().direct_space_state, decoy_at, decoy_at + decoy_dir * RANGE, 1)
	Kit.span(_decoy_laser, decoy_at, hit.get("position", decoy_at + decoy_dir * RANGE), 0.07)
	if _decoy_left < 0.0:
		return
	_decoy_left -= dt
	if _decoy_left <= 0.0:
		_shoot(decoy_at, decoy_dir, victim, DECOY_DAMAGE, fx)
		_drop_decoy()

func _drop_decoy() -> void:
	decoy_live = false
	_decoy_left = -1.0
	if _decoy:
		_decoy.hide()
		_decoy_laser.hide()

func _beam_landed(at: Vector3) -> void:
	if gains < 2 or not hazards:
		return
	var floor_hit := Kit.ray(get_world_3d().direct_space_state, at + Vector3.UP * 0.5, at + Vector3.DOWN * 5.0, 1)
	if not floor_hit.is_empty() and floor_hit.normal.y > 0.8:
		hazards.spawn_burn(floor_hit.position, 0.0, 4.2, 3.5, scaled_damage(12))
