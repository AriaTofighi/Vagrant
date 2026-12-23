extends RefCounted

# Carries a machine's pose from the host to everyone else. Both sides list its
# moving parts in the same order, so an entry is an index and a transform.
# Telegraphs are parts too, so every warning a machine gives comes across
# without the machine having to know about the network.
const Enemy = preload("res://combat/enemy.gd")
const INTERVAL := 0.05
const SHIFT := 0.004
const TURN := 0.008
# Anything farther than this from its parent needs full precision.
const FAR := 12.0
# A longer step than this is a jump, not a movement.
const JUMP := 9.0
enum Flag { SHOWN = 1, SCALED = 2, FAR = 4 }

var enemy: Enemy
var parts: Array[Node3D] = []
var rigs: Array[Skeleton3D] = []
# Host: what was last sent. Guest: what was last received.
var _known: Array[Transform3D] = []
var _shown: Array[bool] = []
var _from: Array[Transform3D] = []
var _moving: Dictionary[int, bool] = {}
var _time := INTERVAL

func _init(machine: Enemy) -> void:
	enemy = machine
	parts.append(enemy)
	for part: Node3D in enemy.find_children("*", "Node3D", true, false):
		if part is Skeleton3D:
			rigs.append(part)
		elif not part is BoneAttachment3D:
			parts.append(part)
	for i in count():
		_known.append(_pose(i))
		_shown.append(_visible(i))
	_from = _known.duplicate()

func count() -> int:
	var total := parts.size()
	for rig in rigs:
		total += rig.get_bone_count()
	return total

func _pose(i: int) -> Transform3D:
	if i < parts.size():
		return parts[i].transform
	i -= parts.size()
	for rig in rigs:
		if i < rig.get_bone_count():
			return rig.get_bone_pose(i)
		i -= rig.get_bone_count()
	return Transform3D.IDENTITY

func _set_pose(i: int, to: Transform3D) -> void:
	if i < parts.size():
		parts[i].transform = to
		return
	i -= parts.size()
	for rig in rigs:
		if i < rig.get_bone_count():
			rig.set_bone_pose(i, to)
			return
		i -= rig.get_bone_count()

func _visible(i: int) -> bool:
	return i >= parts.size() or parts[i].visible

static func _differs(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_squared_to(b.origin) > SHIFT * SHIFT or a.basis.x.distance_squared_to(b.basis.x) > TURN * TURN \
		or a.basis.y.distance_squared_to(b.basis.y) > TURN * TURN or a.basis.z.distance_squared_to(b.basis.z) > TURN * TURN

# Write every part that moved since the last call. all repeats the rest too.
func write(out: StreamPeerBuffer, id: int, all := false) -> void:
	var changed: Array[int] = []
	for i in _known.size():
		var shown := _visible(i)
		# A hidden part does not matter until it shows again.
		if all or shown != _shown[i] or (shown and _differs(_pose(i), _known[i])):
			changed.append(i)
	if changed.is_empty():
		return
	out.put_u32(id)
	out.put_u16(changed.size())
	for i in changed:
		var pose := _pose(i)
		_known[i] = pose
		_shown[i] = _visible(i)
		var flat := absf(pose.basis.determinant()) < 1e-8
		var size := Vector3.ONE if flat else pose.basis.get_scale()
		var turn := Quaternion.IDENTITY if flat else pose.basis.get_rotation_quaternion()
		var flags := int(_shown[i] and not flat) * Flag.SHOWN
		if not size.is_equal_approx(Vector3.ONE):
			flags |= Flag.SCALED
		if pose.origin.length_squared() > FAR * FAR:
			flags |= Flag.FAR
		out.put_u16(i)
		out.put_u8(flags)
		for axis in 3:
			if flags & Flag.FAR:
				out.put_float(pose.origin[axis])
			else:
				out.put_16(roundi(pose.origin[axis] * 2500.0))
		for part: float in [turn.x, turn.y, turn.z, turn.w]:
			out.put_16(roundi(part * 32000.0))
		if flags & Flag.SCALED:
			for axis in 3:
				out.put_float(size[axis])

# Read one machine's entries. apply is false for a machine that is not here.
static func read(from: StreamPeerBuffer, feed) -> void:
	var amount := from.get_u16()
	if feed:
		feed._begin()
	for entry in amount:
		var i := from.get_u16()
		var flags := from.get_u8()
		var at := Vector3.ZERO
		for axis in 3:
			at[axis] = from.get_float() if flags & Flag.FAR else from.get_16() / 2500.0
		var turn := Quaternion(from.get_16() / 32000.0, from.get_16() / 32000.0, from.get_16() / 32000.0, from.get_16() / 32000.0)
		var size := Vector3.ONE
		if flags & Flag.SCALED:
			for axis in 3:
				size[axis] = from.get_float()
		if feed and i < feed._known.size() and turn.length_squared() > 0.5:
			feed._take(i, Transform3D(Basis(turn.normalized()).scaled_local(size), at), flags & Flag.SHOWN != 0)

func _begin() -> void:
	# Finish the last step first, so nothing is left halfway.
	_time = INTERVAL
	advance(0.0)
	_time = 0.0

func _take(i: int, to: Transform3D, shown: bool) -> void:
	var fresh := shown and not _visible(i)
	if i > 0 and i < parts.size():
		parts[i].visible = shown
	_known[i] = to
	_from[i] = _pose(i)
	if fresh or _from[i].origin.distance_to(to.origin) > JUMP:
		_from[i] = to
		_set_pose(i, to)
		if i == 0:
			enemy.reset_physics_interpolation()
	else:
		_moving[i] = true

func advance(dt: float) -> void:
	if _moving.is_empty():
		enemy.velocity = Vector3.ZERO
		return
	_time += dt
	var t := clampf(_time / INTERVAL, 0.0, 1.0)
	if _moving.has(0):
		enemy.velocity = (_known[0].origin - _from[0].origin) / INTERVAL
	for i in _moving:
		_set_pose(i, _known[i] if t >= 1.0 else _from[i].interpolate_with(_known[i], t))
	if t >= 1.0:
		_moving.clear()
