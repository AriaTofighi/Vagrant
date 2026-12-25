extends "res://run/exploit.gd"

# A pulse that spreads out from a point and hits everything once, cover or not.
# Its evolutions repeat it, leave a field that pulls, and collapse that field.
const WAVE_SPEED := 55.0
const TINT := Color("52f2ff")
const FIELD_TINT := Color("c05cff")
const COPY_REACH := 0.75
# How often a pulse and a field look for enemies. A pulse moves 1.4 m between looks.
const WAVE_GAP := 0.025
const AGENT_SLOW := 0.35

class Cast:
	var healed := 0.0

class Wave:
	var at := Vector3.ZERO
	var share := 1.0
	var reach := 1.0
	var radius := 0.0
	var next := 0.0
	var copied := false
	var cast: Cast
	var hit: Dictionary[Enemy, bool] = {}

class Field:
	var at := Vector3.ZERO
	var share := 1.0
	var reach := 1.0
	var left := 0.0
	var next := 0.0
	var copied := false
	var caught_ids: Dictionary[int, bool] = {}

class Echo:
	var at := Vector3.INF
	var share := 1.0
	var left := 0.0
	var copied := false
	var cast: Cast

var waves: Array[Wave] = []
var fields: Array[Field] = []
var echoes: Array[Echo] = []

func clear() -> void:
	super()
	waves.clear()
	fields.clear()
	echoes.clear()

func forget(enemy: Enemy) -> void:
	for wave in waves:
		wave.hit.erase(enemy)

func reach() -> float:
	return Classes.value("emp", "radius") * run.value("exploit_radius")

func fire(at: Vector3, share: float, copied: bool) -> void:
	var build = run.build
	var cast := Cast.new()
	if not copied:
		share *= 1.0 + run.battery() * (build.percent("kinetic_battery", "damage_pct") if build.has("kinetic_battery") else 0.0)
		game.cam.shake(0.3)
	_pulse(at, share, copied, cast)
	if build.has("residual_energy"):
		run.add_pool(at, reach() * 0.7 * (COPY_REACH if copied else 1.0),
			build.stat("residual_energy", "damage") * run.exploit_power() * share, build.stat("residual_energy", "duration"), TINT)
	if build.tier("Exploit") > 0:
		var echo := Echo.new()
		# The player's echo goes off wherever they have got to.
		echo.at = at if copied else Vector3.INF
		echo.share = share * build.evolved("Exploit", "damage_pct", 1) / 100.0
		echo.left = build.evolved("Exploit", "delay", 1)
		echo.copied = copied
		echo.cast = cast
		echoes.append(echo)
	if build.tier("Exploit") > 1:
		var field := Field.new()
		field.at = at
		field.share = share
		field.reach = reach() * (COPY_REACH if copied else 1.0)
		field.left = build.evolved("Exploit", "duration", 2)
		field.copied = copied
		fields.append(field)

func _pulse(at: Vector3, share: float, copied: bool, cast: Cast) -> void:
	var wave := Wave.new()
	wave.at = at
	wave.share = share
	wave.copied = copied
	wave.cast = cast
	wave.reach = reach() * (COPY_REACH if copied else 1.0)
	waves.append(wave)
	run.shock.wave(at, wave.reach, wave.reach / WAVE_SPEED + 0.12, TINT, 0.6 if copied else 1.0)
	game.fx.audio.spatial("blast", at, -8 if not copied else -16, &"Weapons", 0.7)
	game.coop.show_pulse(at, wave.reach)

func tick(dt: float) -> void:
	super(dt)
	for i in range(echoes.size() - 1, -1, -1):
		var echo := echoes[i]
		echo.left -= dt
		if echo.left <= 0.0:
			echoes.remove_at(i)
			_pulse(game.player.chest() if echo.at == Vector3.INF else echo.at, echo.share, echo.copied, echo.cast)
	for i in range(waves.size() - 1, -1, -1):
		var wave := waves[i]
		wave.radius = minf(wave.reach, wave.radius + WAVE_SPEED * dt)
		wave.next -= dt
		if wave.next > 0.0 and wave.radius < wave.reach:
			continue
		wave.next += WAVE_GAP
		for enemy: Enemy in run.within(wave.at, wave.radius):
			if not wave.hit.has(enemy):
				wave.hit[enemy] = true
				_strike(enemy, wave)
		if wave.radius >= wave.reach:
			waves.remove_at(i)
	for i in range(fields.size() - 1, -1, -1):
		_run_field(fields[i], dt, i)

func _strike(enemy: Enemy, wave: Wave) -> void:
	var build = run.build
	enemy.slow(Classes.value("emp", "slow_pct") / 100.0, Classes.value("emp", "slow_time") * run.value("status"))
	run.exploit_hit(enemy, Classes.value("emp", "damage") * wave.share, wave.at.direction_to(run.center(enemy)), wave.copied)
	if build.has("energy_harvest") and not wave.copied:
		var due := maxf(0.0, minf(build.stat("energy_harvest", "health"), build.stat("energy_harvest", "limit") - wave.cast.healed))
		if due > 0.0:
			wave.cast.healed += due
			run.heal(due)

func _run_field(field: Field, dt: float, idx := -1) -> void:
	var build = run.build
	field.left -= dt
	field.next -= dt
	if field.next <= 0.0:
		field.next += 0.3
		run.shock.ring(field.at, field.reach, FIELD_TINT, true)
	for enemy: Enemy in run.within(field.at, field.reach):
		field.caught_ids[enemy.entity_id] = true
		var offset: Vector3 = field.at - run.center(enemy)
		if enemy.agent:
			enemy.slow(AGENT_SLOW, 0.2)
		elif offset.length() > 1.5:
			enemy.drag(offset, build.evolved("Exploit", "pull", 2) * (1.0 if enemy.is_fodder else 0.45))
	if field.left > 0.0:
		return
	if idx >= 0 and idx < fields.size() and fields[idx] == field:
		fields.remove_at(idx)
	else:
		fields.erase(field)
	if build.tier("Exploit") < 3:
		return
	var caught := mini(field.caught_ids.size(), int(build.evolved("Exploit", "limit", 3)))
	var amount: float = (build.evolved("Exploit", "damage", 3) + build.evolved("Exploit", "each", 3) * caught) * field.share
	run.shock.wave(field.at, field.reach, 0.3, FIELD_TINT, 1.0)
	game.fx.audio.spatial("burst", field.at, -4, &"Weapons", 0.6)
	game.coop.show_pulse(field.at, field.reach)
	for enemy: Enemy in run.within(field.at, field.reach):
		run.exploit_hit(enemy, amount, run.center(enemy).direction_to(field.at), field.copied)
