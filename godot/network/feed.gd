extends RefCounted

# Carries a machine's root transform and optional telegraph state from the host
# to guests. Guests run lightweight procedural animation locally from velocity,
# shell scale, threat flags, and any synced telegraph payload.
const Enemy = preload("res://combat/enemy.gd")
const INTERVAL := 0.05
const SHIFT := 0.005
const TURN := 0.008
# Coordinates beyond this use full floats instead of 1/200 m int16.
const FAR := 160.0
# A longer step than this is a jump, not a movement.
const JUMP := 9.0
enum Flag { MOVED = 1, TELEGRAPH = 2, FAR = 4, FULL_ROT = 8, SCALE_Y = 16 }

var enemy: Enemy
var _last_pos := Vector3.INF
var _last_rot := Vector3.ZERO
var _last_scale_y := 1.0
var _last_telegraph := PackedByteArray()
var _from_pos := Vector3.ZERO
var _to_pos := Vector3.ZERO
var _from_rot := Vector3.ZERO
var _to_rot := Vector3.ZERO
var _from_scale_y := 1.0
var _to_scale_y := 1.0
var _moving := false
var _time := INTERVAL
var _initialized := false

func _init(machine: Enemy) -> void:
	enemy = machine
	_last_pos = machine.position
	_last_rot = machine.rotation
	_last_scale_y = machine.shell.scale.y
	_from_pos = _last_pos
	_to_pos = _last_pos
	_from_rot = _last_rot
	_to_rot = _last_rot
	_from_scale_y = _last_scale_y
	_to_scale_y = _last_scale_y

func count() -> int:
	return 1 + int(not _last_telegraph.is_empty())

func write(out: StreamPeerBuffer, id: int, force := false) -> void:
	var pos := enemy.position
	var rot := enemy.rotation
	var sy := enemy.shell.scale.y
	var tele := enemy.net_telegraph()
	var moved := force or not _initialized \
		or pos.distance_squared_to(_last_pos) > SHIFT * SHIFT \
		or absf(angle_difference(_last_rot.y, rot.y)) > TURN \
		or absf(angle_difference(_last_rot.x, rot.x)) > TURN \
		or absf(angle_difference(_last_rot.z, rot.z)) > TURN \
		or absf(sy - _last_scale_y) > 0.005
	var tele_changed := tele != _last_telegraph or force
	if not moved and not tele_changed:
		return
	var flags := 0
	if moved:
		flags |= Flag.MOVED
		if absf(pos.x) > FAR or absf(pos.y) > FAR or absf(pos.z) > FAR:
			flags |= Flag.FAR
		if absf(rot.x) > 0.004 or absf(rot.z) > 0.004:
			flags |= Flag.FULL_ROT
		if absf(sy - 1.0) > 0.005:
			flags |= Flag.SCALE_Y
	if tele_changed:
		flags |= Flag.TELEGRAPH
	out.put_u32(id)
	out.put_u8(flags)
	if flags & Flag.MOVED:
		_last_pos = pos
		_last_rot = rot
		_last_scale_y = sy
		_initialized = true
		if flags & Flag.FAR:
			out.put_float(pos.x)
			out.put_float(pos.y)
			out.put_float(pos.z)
		else:
			out.put_16(roundi(pos.x * 200.0))
			out.put_16(roundi(pos.y * 200.0))
			out.put_16(roundi(pos.z * 200.0))
		if flags & Flag.FULL_ROT:
			out.put_16(roundi(wrapf(rot.x, -PI, PI) * 10000.0))
			out.put_16(roundi(wrapf(rot.y, -PI, PI) * 10000.0))
			out.put_16(roundi(wrapf(rot.z, -PI, PI) * 10000.0))
		else:
			out.put_16(roundi(wrapf(rot.y, -PI, PI) * 10000.0))
		if flags & Flag.SCALE_Y:
			out.put_16(roundi(clampf(sy, 0.1, 3.0) * 10000.0))
	if flags & Flag.TELEGRAPH:
		_last_telegraph = tele
		out.put_u8(mini(tele.size(), 255))
		if not tele.is_empty():
			out.put_data(tele.slice(0, 255) if tele.size() > 255 else tele)

static func read(from: StreamPeerBuffer, feed) -> bool:
	if from.get_available_bytes() < 1:
		return false
	var flags := from.get_u8()
	var has_moved := (flags & Flag.MOVED) != 0
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	var sy := 1.0
	if has_moved:
		var need_pos := 12 if (flags & Flag.FAR) else 6
		var need_rot := 6 if (flags & Flag.FULL_ROT) else 2
		var need_sy := 2 if (flags & Flag.SCALE_Y) else 0
		if from.get_available_bytes() < need_pos + need_rot + need_sy:
			return false
		if flags & Flag.FAR:
			pos = Vector3(from.get_float(), from.get_float(), from.get_float())
		else:
			pos = Vector3(from.get_16() / 200.0, from.get_16() / 200.0, from.get_16() / 200.0)
		if flags & Flag.FULL_ROT:
			rot = Vector3(from.get_16() / 10000.0, from.get_16() / 10000.0, from.get_16() / 10000.0)
		else:
			rot = Vector3(0.0, from.get_16() / 10000.0, 0.0)
		if flags & Flag.SCALE_Y:
			sy = from.get_16() / 10000.0
	var has_tele := (flags & Flag.TELEGRAPH) != 0
	var tele := PackedByteArray()
	if has_tele:
		if from.get_available_bytes() < 1:
			return false
		var tlen := from.get_u8()
		if tlen > 0:
			if from.get_available_bytes() < tlen:
				return false
			var res := from.get_data(tlen)
			if res[0] == OK:
				tele = res[1]
	if feed:
		if has_moved:
			feed._take_pose(pos, rot, sy)
		if has_tele:
			feed._last_telegraph = tele
			feed.enemy.apply_net_telegraph(tele)
	return true

func _take_pose(pos: Vector3, rot: Vector3, sy: float) -> void:
	if not pos.is_finite() or not rot.is_finite():
		return
	if _moving:
		_time = INTERVAL
		_apply_lerp(1.0)
	_last_pos = pos
	_last_rot = rot
	_last_scale_y = sy
	if not _initialized or enemy.position.distance_squared_to(pos) > JUMP * JUMP:
		_initialized = true
		_from_pos = pos
		_to_pos = pos
		_from_rot = rot
		_to_rot = rot
		_from_scale_y = sy
		_to_scale_y = sy
		_moving = false
		_time = INTERVAL
		enemy.position = pos
		enemy.rotation = rot
		if not enemy.agent:
			enemy.shell.scale.y = sy
		enemy.reset_physics_interpolation()
		return
	_from_pos = enemy.position
	_to_pos = pos
	_from_rot = enemy.rotation
	_to_rot = rot
	_from_scale_y = enemy.shell.scale.y
	_to_scale_y = sy
	_time = 0.0
	_moving = true

func _apply_lerp(t: float) -> void:
	if t >= 1.0:
		enemy.position = _to_pos
		enemy.rotation = _to_rot
		if not enemy.agent:
			enemy.shell.scale.y = _to_scale_y
	else:
		enemy.position = _from_pos.lerp(_to_pos, t)
		enemy.rotation = Vector3(
			lerp_angle(_from_rot.x, _to_rot.x, t),
			lerp_angle(_from_rot.y, _to_rot.y, t),
			lerp_angle(_from_rot.z, _to_rot.z, t)
		)
		if not enemy.agent:
			enemy.shell.scale.y = lerpf(_from_scale_y, _to_scale_y, t)

func advance(dt: float) -> void:
	if _moving:
		_time += dt
		var t := clampf(_time / INTERVAL, 0.0, 1.0)
		_apply_lerp(t)
		enemy.velocity = (_to_pos - _from_pos) / INTERVAL
		if t >= 1.0:
			_moving = false
	else:
		enemy.velocity = Vector3.ZERO
	enemy.animate_puppet(dt)
