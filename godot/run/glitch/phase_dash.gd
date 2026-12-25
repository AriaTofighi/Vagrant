extends "res://run/part.gd"

# Dashes pass through machines and bolts. Its evolutions leave copies behind
# that fire the player's weapon, and later repeat the player's Exploit.
const Classes = preload("res://run/classes.gd")
const Afterimage = preload("res://art/afterimage.gd")
const Kit = preload("res://art/kit.gd")
const MOST := 3
const REACH := 45.0
const LOOK_EVERY := 0.15
const BRUSH := 2.0

class Copy:
	var at := Vector3.ZERO
	var left := 0.0
	var wait := 0.0
	var look := 0.0
	var prey: Enemy
	var ghost: Afterimage

var copies: Array[Copy] = []
var _ghosts: Array[Afterimage] = []
var _brushed: Dictionary[Enemy, bool] = {}

func _init(owner) -> void:
	super(owner)
	for i in MOST:
		var ghost := Afterimage.new()
		game.add_child(ghost)
		_ghosts.append(ghost)

func release() -> void:
	super()
	for ghost in _ghosts:
		ghost.queue_free()
	_ghosts.clear()

func clear() -> void:
	for copy in copies:
		copy.ghost.vanish()
	copies.clear()
	_brushed.clear()

func forget(enemy: Enemy) -> void:
	_brushed.erase(enemy)
	for copy in copies:
		if copy.prey == enemy:
			copy.prey = null

func tick(dt: float) -> void:
	var p = game.player
	if p.dash_started:
		p.phasing = game.motion.dash_duration + Classes.value("phase_dash", "linger")
		_brushed.clear()
		if run.build.tier("Movement") > 0:
			_leave_copy()
	if p.phasing > 0.0:
		for enemy: Enemy in run.within(p.chest(), BRUSH):
			if not _brushed.has(enemy):
				_brushed[enemy] = true
				run.dashed_through(enemy)
	for copy in copies.duplicate():
		copy.left -= dt
		copy.ghost.fade(copy.left)
		if copy.left <= 0.0:
			copy.ghost.vanish()
			copies.erase(copy)
			continue
		_act(copy, dt)

func _leave_copy() -> void:
	var build = run.build
	var most := int(build.evolved("Movement", "clones", 2 if build.tier("Movement") > 1 else 1))
	while copies.size() >= mini(most, MOST):
		copies.pop_front().ghost.vanish()
	var copy := Copy.new()
	copy.at = game.player.chest()
	copy.left = build.evolved("Movement", "duration", 1)
	for ghost in _ghosts:
		if not ghost.visible:
			copy.ghost = ghost
	copy.ghost.appear(game.model, copy.left)
	copies.append(copy)
	game.coop.show_copy(copy.left)

func _act(copy: Copy, dt: float) -> void:
	copy.wait -= dt
	copy.look -= dt
	if copy.look <= 0.0 or (copy.prey and copy.prey.hp <= 0):
		copy.look = LOOK_EVERY
		var seen: Array[Enemy] = run.nearest(copy.at, REACH, 1, [] as Array[Enemy])
		copy.prey = seen[0] if not seen.is_empty() else null
	if copy.wait > 0.0 or not copy.prey:
		return
	var gun: Weapon = game.weapon
	copy.wait = gun.interval(game.tune) / gun.haste
	var shot := gun.shot_from(copy.at, run.center(copy.prey), game.tune, game.get_world_3d().direct_space_state)
	# The first tier copies the gun. The second copies what was done to it.
	if run.build.tier("Movement") > 1:
		shot.scale = run.shot_power() * gun.power
		run.arm(shot)
	else:
		shot.scale = gun.power
	shot.scale *= run.build.evolved("Movement", "damage_pct", 1) / 100.0
	game.rounds.fire(shot, dt)
	copy.ghost.look_at_prey(run.center(copy.prey))
	game.fx.burst(copy.at, shot.heading, Kit.CYAN, 3)

# The player used their Exploit, so every copy does the same. Copies never set
# this off themselves.
func repeat_exploit() -> void:
	if run.build.tier("Movement") < 3:
		return
	for copy in copies:
		run.exploit.fire(copy.at, run.build.evolved("Movement", "damage_pct", 3) / 100.0, true)
