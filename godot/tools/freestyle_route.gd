extends RefCounted

const Practice = preload("res://practice.gd")
const Command = preload("res://player/command.gd")
const Walker = preload("res://player/walker.gd")

# Aim for the crowns of the runway and arena arches. Only the initial recording
# uses this driver. Replaying its commands never corrects for route drift.
const ARCHES := Practice.Course.ROUTE_SOCKETS
const COMBAT_SOCKET := Practice.Course.ARENA_SHIFT + Vector3(-7, 17.765, -106)
const LIP_TICK := 126 # 60 ticks at rest, then 0.55 s of sprint.
const WALL := Practice.Course.ARENA_SHIFT + Vector3(36, 5, -116)
# Climb rate that ends a swing. Letting go lower drops the next swing into the
# landing deck. The distance ends a swing that never climbs this fast.
const RELEASE_CLIMB := 21.0
const RELEASE_PAST := 16.0
var arch := 0
var catch_tick := -1
var release_tick := -1
var kicked := false

# Two approaches to the same crown using only normal player inputs.
func approach(game: Practice, tick: int, fast: bool) -> Command:
	var cmd := Command.new()
	if tick < 60 or release_tick >= 0:
		return cmd
	var body := game.player
	if tick < LIP_TICK:
		if fast or tick < LIP_TICK - 15:
			cmd.move = Vector2.UP
			cmd.sprint = true
		if fast:
			cmd.jump = tick == LIP_TICK - 15
			cmd.dash_pressed = tick == LIP_TICK - 8
		return cmd
	if not fast and tick < LIP_TICK + 47:
		return cmd
	var hook := body.hook
	if not hook.active:
		aim(game, ARCHES[0])
		cmd.hook = true
		cmd.hook_pressed = not hook.flying
		return cmd
	if catch_tick < 0:
		catch_tick = tick
	if body.position.z < ARCHES[0].z - 3.0 or tick - catch_tick >= 300:
		release_tick = tick
		return cmd
	cmd.hook = true
	cmd.move = Vector2.UP
	cmd.sprint = true
	return cmd

func aim(game: Practice, point: Vector3) -> void:
	var delta := point - game.cam.eye
	game.cam.yaw = atan2(-delta.x, -delta.z)
	game.cam.pitch = clampf(atan2(delta.y, Vector2(delta.x, delta.z).length()), -1.37, 1.37)
	game.cam.place()

func next_command(game: Practice, tick: int) -> Command:
	var cmd := Command.new()
	var body := game.player
	var hook := body.hook
	if tick < 60:
		return cmd
	# Jump as the hook leaves the launcher. Keep the climb through impact.
	if tick < LIP_TICK:
		cmd.move = Vector2.UP
		cmd.sprint = true
		return cmd
	if release_tick >= 0:
		if body.jump_number == Walker.Jump.WALL:
			kicked = true
		if kicked:
			return cmd
		aim(game, WALL)
		cmd.move = Vector2.UP
		cmd.dash_pressed = tick == release_tick + 1
		var distance := (WALL - body.position).slide(Vector3.UP).length()
		# If the release was low, approach the pylon on foot before the kick.
		if body.is_on_floor():
			cmd.sprint = true
			cmd.jump = distance < 6.0
		elif distance < 2.5:
			cmd.jump = tick % 6 == 0
		return cmd
	# The three measured swings end before the fight. Continue to the
	# combat crown so the return shot still has the Warden behind us.
	var combat := arch == ARCHES.size()
	var socket: Vector3 = COMBAT_SOCKET if combat else ARCHES[arch]
	if hook.active and absf(hook.point.z - socket.z) < 2.0:
		if catch_tick < 0:
			catch_tick = tick
		if combat:
			if body.position.z > game.enemies[0].position.z - 2.0:
				aim(game, socket)
				cmd.move = Vector2.UP
				cmd.hook = true
				return cmd
			aim(game, game.enemies[0].position + Vector3.UP * 1.5)
			cmd.move = Vector2.DOWN # Maintain thrust while looking back.
			cmd.fire = true
			cmd.fire_pressed = game.weapon.shots == 0
			cmd.hook = body.position.z > socket.z - 5.0 and tick - catch_tick < 240
			if not cmd.hook:
				release_tick = tick
			return cmd
		# Look through the arch instead of turning back to brake under it.
		aim(game, ARCHES[arch + 1] if arch + 1 < ARCHES.size() else COMBAT_SOCKET)
		var past := socket.z - body.position.z
		if past > 0.0 and ((hook.taut and body.velocity.y >= RELEASE_CLIMB) or past >= RELEASE_PAST):
			arch += 1
			catch_tick = -1
			return cmd
		cmd.hook = true
		cmd.move = Vector2.UP
		cmd.sprint = true
		return cmd
	elif hook.active:
		# Release an unintended socket before retrying the next arch.
		return cmd
	aim(game, socket)
	cmd.jump = tick == LIP_TICK
	cmd.move = Vector2.UP
	cmd.sprint = true
	cmd.hook = true
	cmd.hook_pressed = not hook.deployed
	return cmd
