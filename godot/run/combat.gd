extends RefCounted

# What a build does in a fight. One of these belongs to one player, and
# everything it changes is that player's own or damage they dealt.
#
# Damage works out like this:
#   Shots    base * falloff * core or armor * (weapon_damage + Kinetic
#            Conversion) * all_damage * the gun's own power, then the bonuses
#            against that one enemy added together, then a critical hit.
#   Exploit  base * (exploit_damage + Heavy Computing) * all_damage * the level.
#   The rest base * all_damage * the level: blasts, shocks, burns and fields.
#            Residual Energy leaves its field at Exploit damage.
#            Bounces, fragments and links take a share of the hit instead, which
#            already has every bonus in it.
# What each source can set off is in combat/source.gd.
const Build = preload("res://run/build.gd")
const Classes = preload("res://run/classes.gd")
const Levels = preload("res://run/levels.gd")
const Experience = preload("res://run/experience.gd")
const Part = preload("res://run/part.gd")
const Exploit = preload("res://run/exploit.gd")
const Shock = preload("res://run/shock.gd")
const Scrap = preload("res://run/scrap.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Target = preload("res://combat/target.gd")
const Source = preload("res://combat/source.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Rounds = preload("res://combat/rounds.gd")
const Kit = preload("res://art/kit.gd")

const CHAIN_WINDOW := 2.5
# Share of the magazine a trick loads, by chain length.
const TRICK_ROUNDS: Array[float] = [0.30, 0.45, 0.60]
# Dodging happens often, so it loads less than a trick that takes planning.
const DODGE_ROUNDS := 0.4
const CLOSE_RANGE := 12.0
const DEATH_PULL := 40.0
const MIN_AIR_TIME := 0.2
# Effects set each other off, up to this many steps from the player's own
# action, and within a budget of strikes per tick.
const MAX_DEPTH := 4
const STRIKES_PER_TICK := 60
# Damage alone can replace this share of the charge spent during a hover.
const HOVER_REFUND_SHARE := 0.60
const BARREL_KICK := 13.0
const CLOSE_KILL := 8.0
const BURN_GAP := 0.5
const FIRE := Color("ff8b3d")
const LINK_TIME := 4.0
const LINK_REACH := 30.0
const LINK_SPREAD := 10.0
# Extra arrows leave this far apart, and look this far for something to hit.
const VOLLEY_FAN := deg_to_rad(9.0)
const VOLLEY_REACH := 45.0
const VOLLEY_CONE := deg_to_rad(40.0)
const MOST_CALLED := 8
const FEE_TIME := 3.0
const POOL_TIME := 2.5
const POOL_GAP := 0.25
const POOL_RADIUS := 4.5
const LAUNCH_REACH := 7.0
# Seconds of moving to fill Momentum, and of standing still to lose it.
const MOMENTUM_RISE := 3.0
const MOMENTUM_FALL := 1.0
const MOMENTUM_SPEED := 9.0
# Below this share of health, Last Stand gives everything.
const CRITICAL_HEALTH := 0.35
const FOCUS_TIME := 2.5

# A patch of something that hurts whatever stands in it.
class Pool:
	var at := Vector3.ZERO
	var left := 0.0
	var next := 0.0
	var amount := 0.0
	var radius := POOL_RADIUS
	var tint := Kit.GOLD
	var orb := false

class Blast:
	var at := Vector3.ZERO
	var radius := 1.0
	var amount := 0.0
	var depth := 0
	var left := 0.0
	var echo := false
	var orb := false
	# A charge that travels with whatever it was planted on.
	var on: Enemy

var game
var build := Build.new()
var experience := Experience.new()
var shock := Shock.new()
var scrap := Scrap.new()
# The three parts of the class.
var exploit: Exploit
var dash: Part
var passive: Part
var healed := 0
var healed_left := 0.0
var shots_hit := 0
var core_hits := 0
var chains := 0
var best_chain := 0
var rounds_loaded := 0
var rounds_left := 0.0
var chain := 0
var air_time := 0.0
var surge_shots := 0
# Damage by source for the results and the Dev page.
var ledger: Dictionary[int, float] = {}
var _trick := ""
var _chain_left := 0.0
var _slipstream := 0.0
var _hot_left := 0.0
var _wall_left := 0.0
var _air_left := 0.0
var _dash_kill_left := 0.0
var _dash_grounded := false
var _momentum := 0.0
# Metres moved towards a full Kinetic Battery.
var _battery := 0.0
var _unhurt_for := 0.0
# Fractions of health still to arrive, and what each limited source has left.
var _mending := 0.0
var _allowance: Dictionary[String, float] = {}
var _cooldowns: Dictionary[String, float] = {}
var _hover_refund := 0.0
var _budget := STRIKES_PER_TICK
var _was_reloading := false
var _smart_hits := 0
var _smart_rounds := 0
var _arrow_hits := 0
var _blasts_fired := 0
# Which slugs are in flight, and everything each has already hit.
var _slug_struck: Dictionary[int, Dictionary] = {}
var _slug_order: Array[int] = []
var _core_run := 0
var _focus: Enemy
var _focus_hits := 0
var _focus_left := 0.0
var _blasts: Array[Blast] = []
var _pools: Array[Pool] = []
var _charged: Dictionary[Enemy, float] = {}
var _burning: Dictionary[Enemy, float] = {}
var _links: Dictionary[Enemy, float] = {}
var _fees: Dictionary[Enemy, Vector2] = {}
# When each enemy was last hit by a shot and by the Exploit, for Crossfire.
var _crossed: Dictionary[Enemy, Vector2] = {}
var _burn_clock := 0.0
var _hands := false
var _pace := 1.0
# Offers use their own generator, so a different fight cannot change the cards.
var _luck := RandomNumberGenerator.new()

func _init(world) -> void:
	game = world
	game.add_child(shock)
	game.add_child(scrap)
	scrap.collected.connect(_mend)

# The class is chosen once, at the start of a run.
func _equip_class() -> void:
	for part: Part in [exploit, dash, passive]:
		if part:
			part.release()
	exploit = Classes.make(build.part("Exploit"), self) as Exploit
	dash = Classes.make(build.part("Movement"), self)
	passive = Classes.make(build.part("Passive"), self)

func _parts() -> Array[Part]:
	return [exploit, dash, passive] if exploit else []

func _clear_effects() -> void:
	_hover_refund = 0.0
	_cooldowns.clear()
	_allowance.clear()
	_slipstream = 0.0
	_hot_left = 0.0
	_wall_left = 0.0
	_air_left = 0.0
	_dash_kill_left = 0.0
	_momentum = 0.0
	_battery = 0.0
	_unhurt_for = 0.0
	_mending = 0.0
	air_time = 0.0
	surge_shots = 0
	_smart_hits = 0
	_smart_rounds = 0
	_arrow_hits = 0
	_blasts_fired = 0
	_slug_struck.clear()
	_slug_order.clear()
	_core_run = 0
	_focus = null
	_focus_hits = 0
	_was_reloading = false
	_charged.clear()
	_blasts.clear()
	_burning.clear()
	_links.clear()
	_fees.clear()
	_crossed.clear()
	_pools.clear()
	for part in _parts():
		part.clear()

# Called before an enemy is freed, so nothing here can outlive it.
func forget(enemy: Enemy) -> void:
	for num in _slug_struck:
		_slug_struck[num].erase(enemy)
	for tracked: Dictionary in [_charged, _burning, _links, _fees, _crossed]:
		tracked.erase(enemy)
	for next in _blasts:
		if next.on == enemy:
			next.on = null
	if _focus == enemy:
		_focus = null
	for part in _parts():
		part.forget(enemy)

func _apply() -> void:
	build.apply(game.motion, game.weapon, game.player)
	_pace = build.stats.value("speed")
	# Developer tools can remove an upgrade during combat.
	for id: String in _cooldowns.keys():
		if Build.Catalogue.DATA.has(id) and not build.has(id):
			_cooldowns.erase(id)
	if not build.has("kinetic_plating"):
		game.player.plating = 0
		game.player.plating_left = 0.0
	if not build.has("thick_coat"):
		game.player.overflow = 0
	surge_shots = surge_shots if build.has("power_surge") else 0

# --- Stats ---------------------------------------------------------------

# How strongly a condition in the catalogue holds right now, from 0 to 1.
func strength(when: String) -> float:
	var p: Walker = game.player
	match when:
		"brawling": return float(build.top("wall_tax") and in_close_combat())
		"hot_swap": return float(_hot_left > 0.0)
		"surge": return float(surge_shots > 0)
		"airborne": return float(_air_left > 0.0)
		"momentum": return _momentum
		"slipstream": return float(_slipstream > 0.0)
		"wall": return float(_wall_left > 0.0)
		"wounded": return 1.0 - float(p.health) / p.max_health
		"critical": return float(build.top("last_stand") and p.health < p.max_health * CRITICAL_HEALTH)
	push_error("No condition called " + when)
	return 0.0

func value(stat: String) -> float:
	return build.stats.value(stat, strength)

func shot_power() -> float:
	var power := value("weapon_damage")
	if build.has("kinetic_conversion"):
		power += maxf(0.0, value("speed") - 1.0) * build.stat("kinetic_conversion", "share")
	return power * value("all_damage")

# How much stronger this level makes everything that is not a shot.
func effect_power() -> float:
	return Levels.effect_power(experience.level) * value("all_damage")

func exploit_power() -> float:
	var power := value("exploit_damage")
	if build.has("heavy_computing"):
		power += maxf(0.0, value("health") - 1.0) * 10.0 * build.percent("heavy_computing", "share")
	return power * effect_power()

# --- Limits --------------------------------------------------------------

func _ready_for(id: String) -> bool:
	return build.has(id) and not _cooldowns.has(id)

func _recharge(id: String) -> void:
	_cooldowns[id] = build.stat(id, "cooldown")

# Fraction still to recharge, for the icon in the HUD.
func upgrade_recharge(id: String) -> float:
	if _cooldowns.has(id) and Build.Catalogue.DATA[id].stats.has("cooldown"):
		return minf(1.0, _cooldowns[id] / build.stat(id, "cooldown"))
	return 0.0

# Take from something that may only give so much each second.
func _ration(id: String, amount: float, limit: float) -> float:
	var left: float = _allowance.get(id, limit)
	var given := minf(amount, left)
	_allowance[id] = left - given
	return given

func _refill_rations(dt: float) -> void:
	for id: String in _allowance.keys():
		var limit := build.stat(id, "limit") if build.has(id) else 0.0
		_allowance[id] = minf(limit, _allowance[id] + limit * dt)
		if _allowance[id] >= limit:
			_allowance.erase(id)

# Every source of health goes through here. What does not fit can become a
# shield.
func heal(amount: float) -> void:
	var p: Walker = game.player
	if p.health <= 0:
		return
	_mending += amount
	var whole := floori(_mending)
	if whole <= 0:
		return
	_mending -= whole
	var before := p.health
	p.health = mini(p.max_health, p.health + whole)
	if p.health > before:
		healed = (healed if healed_left > 0.0 else 0) + p.health - before
		healed_left = 1.2
	var spare := whole - (p.health - before)
	if spare > 0 and build.has("thick_coat"):
		p.overflow = maxi(p.overflow, mini(int(build.stat("thick_coat", "shield")), p.overflow + spare))

func _mend(worth: int) -> void:
	heal(worth)
	game.fx.audio.play("anchor", -24, &"Movement", 1.3 * pow(2.0, scrap.streak / 12.0))

# --- Movement ------------------------------------------------------------

func _plate() -> void:
	var p: Walker = game.player
	if not _ready_for("kinetic_plating") or p.health <= 0:
		return
	p.plating = int(build.stat("kinetic_plating", "shield"))
	p.plating_left = build.stat("kinetic_plating", "duration")
	_recharge("kinetic_plating")
	game.fx.audio.play("anchor", -14, &"Movement", 0.8)

func _boost() -> void:
	if not build.has("slipstream"):
		return
	if build.top("slipstream") and is_zero_approx(_slipstream):
		game.player.hurry_dash(1.0 - build.percent("slipstream", "refund_pct"))
	_slipstream = build.stat("slipstream", "duration")

# A bolt passed close by.
func near_miss() -> void:
	_plate()
	_boost()
	_trick_done("dodge", DODGE_ROUNDS)

# The player dashed through a machine.
func dashed_through(_enemy: Enemy) -> void:
	_boost()
	_trick_done("phase", DODGE_ROUNDS)

func before_move() -> void:
	var pace := value("speed")
	if not is_equal_approx(pace, _pace):
		_pace = pace
		Build.set_pace(game.motion, pace)
	game.weapon.haste = value("fire_rate")

# All hits share one allowance, including split volleys and simultaneous rounds.
func claim_hover(amount: float) -> float:
	var paid := minf(amount, _hover_refund)
	_hover_refund -= paid
	return paid

# The player pressed the Exploit button.
func use_exploit() -> void:
	if game.player.health <= 0 or not exploit.use():
		return
	for part in _parts():
		part.repeat_exploit()
	_battery = 0.0
	if build.has("power_surge"):
		surge_shots = int(build.stat("power_surge", "shots"))
	if build.has("cold_boot"):
		game.weapon.load_rounds(build.percent("cold_boot", "reload_pct"))

# What Kinetic Battery adds to the next Exploit, from 0 to 1.
func battery() -> float:
	return minf(1.0, _battery / build.stat("kinetic_battery", "range_m")) if build.has("kinetic_battery") else 0.0

func _advance_effects(dt: float) -> void:
	var p: Walker = game.player
	if p.hovering:
		_hover_refund = minf(game.motion.hover_damage_cap, _hover_refund + game.motion.hover_drain_rate * dt * HOVER_REFUND_SHARE)
	else:
		_hover_refund = 0.0
	healed_left = maxf(0.0, healed_left - dt)
	for id: String in _cooldowns.keys():
		_cooldowns[id] -= dt
		if _cooldowns[id] < 0.000001:
			_cooldowns.erase(id)
	_refill_rations(dt)
	_slipstream = maxf(0.0, _slipstream - dt)
	_hot_left = maxf(0.0, _hot_left - dt)
	_wall_left = maxf(0.0, _wall_left - dt)
	_dash_kill_left = maxf(0.0, _dash_kill_left - dt)
	_focus_left = maxf(0.0, _focus_left - dt)
	rounds_left = maxf(0.0, rounds_left - dt)
	_chain_left = maxf(0.0, _chain_left - dt)
	if _chain_left == 0.0:
		chain = 0
		_trick = ""
	var moving := p.velocity.slide(Vector3.UP).length() >= MOMENTUM_SPEED
	_momentum = move_toward(_momentum, float(moving), dt / (MOMENTUM_RISE if moving else MOMENTUM_FALL))
	if build.has("kinetic_battery"):
		# A respawn or a new Space is not a walk.
		_battery += minf(p.get_position_delta().length(), 1.0)
	_unhurt_for += dt
	if build.has("regeneration") and _unhurt_for >= build.stat("regeneration", "delay") and p.health < p.max_health:
		heal(build.stat("regeneration", "health") * dt)
	var reloading: bool = game.weapon.reloading
	if _was_reloading and not reloading and game.weapon.ammo > 0 and build.has("hot_swap"):
		_hot_left = build.stat("hot_swap", "duration")
	_was_reloading = reloading
	# Only damage to Kinetic Plating can trigger its blast.
	if p.plating_left > 0.0:
		if p.plating == 0:
			p.plating_left = 0.0
			if build.top("kinetic_plating"):
				_fuse(p.chest(), 9.0, 180.0, 0, 0.0)
		else:
			p.plating_left = maxf(0.0, p.plating_left - dt)
			if p.plating_left == 0.0:
				p.plating = 0
	if p.tech_triggered():
		_trick_done("skim" if p.skim_gain > 0.0 else "dive")
	if p.jump_number == Walker.Jump.WALL and build.has("wall_runner"):
		_wall_left = build.stat("wall_runner", "duration")
	var landed: bool = p.landing_speed > 0.0 and air_time >= MIN_AIR_TIME
	air_time = 0.0 if p.is_on_floor() else air_time + dt
	_air_left = 0.4 if air_time > 0.0 else maxf(0.0, _air_left - dt)
	_budget = STRIKES_PER_TICK
	_run_blasts(dt)
	_run_marks(dt)
	_run_fires(dt)
	_run_pools(dt)
	if p.dash_started:
		_dash_grounded = p.dash_grounded
		if build.has("clean_getaway"):
			_dash_kill_left = build.stat("clean_getaway", "duration")
		if build.has("tactical_reload"):
			game.weapon.load_rounds(build.percent("tactical_reload", "reload_pct"))
	if p.slide_started:
		_plate()
	if landed and _ready_for("hard_landing"):
		var radius := build.stat("hard_landing", "radius")
		# Save the pulse when crossing empty ground.
		if game.projectiles.clear_near(p.chest(), radius) or _nearest_distance() <= radius:
			_recharge("hard_landing")
			blast(p.chest(), radius, build.stat("hard_landing", "damage"))
	if _ready_for("sonic_boom") and p.health > 0 and game.wave_spawner.preparation_left <= 0.0:
		_check_boom()
	for part in _parts():
		part.tick(dt)
	shock.tick(dt)
	if p.health > 0:
		scrap.tick(dt, p.chest())

# Tricks load the gun in your hands. Repeating one still pays, but only a
# different one extends the chain.
func _trick_done(trick: String, share := 1.0) -> void:
	if trick != _trick:
		chain += 1
		if chain == 2:
			chains += 1
		best_chain = maxi(best_chain, chain)
	_trick = trick
	_chain_left = CHAIN_WINDOW
	var gained: int = game.weapon.load_rounds(TRICK_ROUNDS[clampi(chain - 1, 0, TRICK_ROUNDS.size() - 1)] * share)
	if gained > 0:
		rounds_loaded = gained
		rounds_left = 1.4
		game.fx.audio.play("magin", -13, &"Weapons", 1.25)

func in_close_combat() -> bool:
	return build.has("wall_tax") and _nearest_distance() <= CLOSE_RANGE

# --- Shots ---------------------------------------------------------------

func before_shot() -> void:
	game.weapon.damage_scale = shot_power() * game.weapon.power

# The upgrades every shot from this gun carries, whoever holds it.
func arm(shot: Weapon.Shot) -> void:
	shot.weak_multiplier *= value("core_damage")
	shot.pierce = int(value("pierce")) if build.gun != Weapon.Kind.BLASTER else 0
	shot.pierce_bonus = build.percent("penetration", "damage_pct") if build.top("penetration") else 0.0

# A shot just left the gun. Returns what flies with it.
func shot_fired(shot: Weapon.Shot) -> Array[Weapon.Shot]:
	arm(shot)
	surge_shots = maxi(0, surge_shots - 1)
	var p: Walker = game.player
	var more := _extra_shots(shot)
	if shot.kind == Weapon.Kind.SHOTGUN and build.tier("Weapon") > 2:
		_blasts_fired += 1
		if _blasts_fired % int(build.evolved("Weapon", "blasts", 3)) == 0:
			more.append(_slug(shot))
	if shot.nocked > 0:
		_volley(shot)
	if shot.form == Weapon.Form.DOUBLE and not p.is_on_floor():
		p.velocity -= shot.heading * BARREL_KICK
	return more

# The arrows held back at a full draw fan out, and each turns towards its own
# enemy. With fewer enemies than arrows, they double up.
func _volley(shot: Weapon.Shot) -> void:
	var ahead: Array[Enemy] = []
	var aimed := shot.impacts[0].aimed_at as Enemy
	for enemy in nearest(shot.eye, VOLLEY_REACH, 12, []):
		if not enemy.dormant and shot.heading.angle_to(center(enemy) - shot.eye) < VOLLEY_CONE:
			ahead.append(enemy)
	# The first arrow already has the one in the sights, so it comes last. This is
	# also the only way to reach a sleeping Agent.
	if aimed and aimed.hp > 0:
		ahead.erase(aimed)
		ahead.append(aimed)
	var from := shot.impacts[0].origin
	for i in shot.nocked:
		var next := Rounds.dart(shot, i + 1, build.evolved("Weapon", "damage_pct", 3) / 100.0)
		@warning_ignore("integer_division")
		var turn := VOLLEY_FAN * (i / 2 + 1) * (1.0 if i % 2 else -1.0)
		var way := shot.heading.rotated(Vector3.UP, turn)
		if ahead.is_empty():
			next.heading = way
			var start := Weapon.Impact.new()
			start.origin = from
			start.point = from + way * VOLLEY_REACH
			next.impacts.append(start)
			game.rounds.launch(next, way)
		else:
			game.rounds.fork(next, from, ahead[i % ahead.size()], way)

func _extra_shots(shot: Weapon.Shot) -> Array[Weapon.Shot]:
	var more: Array[Weapon.Shot] = []
	var chance := value("multishot") / 100.0
	if chance <= 0.0:
		return more
	var count := floori(chance) + int(_luck.randf() < fmod(chance, 1.0))
	for i in count:
		more.append(shot.beside(i + 1, build.percent("multithreading", "damage_pct")))
	return more

# One heavy round down the middle of the blast.
func _slug(shot: Weapon.Shot) -> Weapon.Shot:
	var slug := shot.landing()
	slug.source = Source.Kind.EXTRA
	slug.form = Weapon.Form.SLUG
	slug.scale /= game.weapon.power
	slug.impacts.append(shot.impacts[0])
	return slug

# The shot arrived, and nothing has been hurt yet. Add what depends on who it hit.
func before_damage(shot: Weapon.Shot) -> void:
	if not shot.can(Source.SHOT):
		return
	if shot.form == Weapon.Form.SLUG:
		_widen(shot)
	var bonus_allowed := shot.source != Source.Kind.CLONE or build.tier("Movement") > 1
	for victim: Target in shot.hits:
		var enemy := victim as Enemy
		if not enemy or enemy.hp <= 0:
			continue
		var hit := shot.hits[victim]
		var amount := passive.bonus(enemy) - 1.0
		if bonus_allowed:
			amount += _personal_bonus(enemy, shot)
			var chance := value("crit_chance") / 100.0 * (2.0 if hit.weak else 1.0)
			hit.critical = shot.can(Source.CRIT) and chance > 0.0 and _luck.randf() < chance
		hit.raw *= 1.0 + amount
		if hit.critical:
			hit.raw *= 1.0 + value("crit_damage") / 100.0

# A slug is wide. The first thing it reaches settles everything beside its line
# too, and nothing is hit twice.
func _widen(shot: Weapon.Shot) -> void:
	var seen: Dictionary
	var first_settle := not _slug_struck.has(shot.number)
	if first_settle:
		seen = {}
		_slug_struck[shot.number] = seen
		_slug_order.append(shot.number)
		while _slug_order.size() > 8:
			_slug_struck.erase(_slug_order.pop_front())
		var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
		var far: Vector3 = shot.eye + shot.heading * build.evolved("Weapon", "range_m", 3)
		var width := build.evolved("Weapon", "width", 3)
		for enemy: Enemy in game.enemies:
			if enemy.hp <= 0 or enemy.dormant or shot.hits.has(enemy):
				continue
			var at := center(enemy)
			var near := Geometry3D.get_closest_point_to_segment(at, shot.eye, far)
			if near.distance_to(at) > width + enemy.marker_height * 0.3 or not Kit.ray(space, shot.eye, at, Weapon.COVER).is_empty():
				continue
			var beside := Weapon.Impact.new()
			beside.origin = shot.eye
			beside.point = at
			beside.normal = -shot.heading
			beside.victim = enemy
			shot.strike(beside)
			seen[enemy] = true
	else:
		seen = _slug_struck[shot.number]
	for victim: Target in shot.hits.keys():
		if victim is Enemy:
			if not first_settle and seen.has(victim):
				shot.hits.erase(victim)
			elif not seen.has(victim):
				seen[victim as Enemy] = true

func _personal_bonus(enemy: Enemy, shot: Weapon.Shot) -> float:
	var amount := 0.0
	var at := center(enemy)
	if build.has("accelerator"):
		amount += build.percent("accelerator", "damage_pct") * clampf(shot.eye.distance_to(at) / build.stat("accelerator", "range_m"), 0.0, 1.0)
	if build.has("wall_tax"):
		var reach := build.stat("wall_tax", "range_m")
		amount += build.percent("wall_tax", "damage_pct") * (1.0 - smoothstep(reach * 0.4, reach, game.player.chest().distance_to(at)))
	if build.has("feedback_loop") and enemy == _focus and _focus_left > 0.0:
		amount += build.percent("feedback_loop", "damage_pct") * _focus_hits
	if shot.kind == Weapon.Kind.BOW and shot.can(Source.ON_HIT) and build.has("late_fees"):
		var owed: Vector2 = _fees.get(enemy, Vector2.ZERO)
		if owed.x > 0.0:
			amount += owed.x * build.percent("late_fees", "damage_pct")
	if _charged.has(enemy):
		_charged.erase(enemy)
		game.fx.burst(at, Vector3.UP, Kit.GOLD, 8, true)
		amount += build.percent("static_charge", "damage_pct")
	return amount

# Everything a shot sets off, once its damage is done.
func after_shot(shot: Weapon.Shot) -> void:
	var struck: Array[Enemy] = []
	var core := false
	for victim: Target in shot.hits:
		if victim is Enemy:
			struck.append(victim)
			_note(shot.source, shot.hits[victim].raw)
		core = core or shot.hits[victim].weak
	# Walls that break are not targets.
	if struck.is_empty():
		return
	var counts := shot.can(Source.COUNT)
	# One pull of the trigger counts once, however many times it lands.
	if counts and not shot.follow_up:
		shots_hit += 1
		if core:
			core_hits += 1
			_core_landed()
			_pay_back(shot)
	var on_hit := shot.can(Source.ON_HIT) or (shot.source == Source.Kind.CLONE and build.tier("Movement") > 1)
	for enemy in struck:
		var victim: Target = enemy
		var dealt := shot.hits[victim]
		if enemy.hp <= 0 and not dealt.lethal:
			continue
		if shot.can(Source.SHOT):
			_shot_hit(enemy, dealt, shot)
		if on_hit:
			_bounce(enemy, dealt, struck)
			_gun_hit(enemy, dealt, shot, struck)
		if dealt.lethal:
			_destroyed(enemy, 0)
	if counts and not shot.follow_up and shot.kind == Weapon.Kind.CARBINE and build.tier("Weapon") > 0:
		_count_smart(shot, struck[0], core)

# The run watches these for unlocks.
func _core_landed() -> void:
	pass

func _shot_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot) -> void:
	if build.has("vampirism"):
		heal(_ration("vampirism", dealt.raw * build.percent("vampirism", "share_pct"), build.stat("vampirism", "limit")))
	if shot.can(Source.COUNT):
		if enemy != _focus or _focus_left <= 0.0:
			_focus = enemy
			_focus_hits = 0
		_focus_hits = mini(_focus_hits + 1, int(build.stat("feedback_loop", "stacks")) if build.has("feedback_loop") else 0)
		_focus_left = FOCUS_TIME
	if dealt.critical:
		game.fx.burst(center(enemy), Vector3.UP, Kit.WHITE, 6, true)
		if build.has("critical_failure") and _luck.randf() < build.percent("critical_failure", "chance_pct"):
			enemy.seize(build.stat("critical_failure", "duration") * value("status"))
		if _ready_for("interrupt"):
			_cooldowns["interrupt"] = 0.25
			exploit.refund(build.stat("interrupt", "refund_seconds"))
	_cross(enemy, true)
	passive.shot_hit(enemy, dealt.raw, shot)

func _bounce(enemy: Enemy, dealt: Weapon.Damage, struck: Array[Enemy]) -> void:
	if _ready_for("live_wire") and (dealt.weak or _luck.randf() < build.percent("live_wire", "chance_pct")):
		_wire(enemy, struck)
	if not build.has("bank_shot"):
		return
	var seen := struck.duplicate()
	var at := center(enemy)
	var amount := dealt.raw * build.percent("bank_shot", "damage_pct")
	for bounce in int(build.stat("bank_shot", "bounces")):
		var next := nearest(at, build.stat("bank_shot", "radius"), 1, seen)
		if next.is_empty():
			break
		strike(next[0], amount, at)
		seen.append(next[0])
		at = center(next[0])
	if build.top("bank_shot") and seen.size() > struck.size():
		strike(enemy, amount, at)

func _pay_back(shot: Weapon.Shot) -> void:
	if not build.has("paid_in_full"):
		return
	var gun: Weapon = game.weapon
	_core_run += 1
	if _core_run % int(build.stat("paid_in_full", "hits")) == 0:
		gun.refund(1)
	if build.top("paid_in_full"):
		for victim: Target in shot.hits:
			if victim is Enemy and shot.hits[victim].weak and shot.hits[victim].lethal:
				gun.refund(ceili(gun.capacity / 3.0))

# Upgrades and evolutions that belong to one gun.
func _gun_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	var tier := build.tier("Weapon")
	match shot.kind:
		Weapon.Kind.SHOTGUN:
			if build.has("heating_bill") and not dealt.lethal:
				_burning[enemy] = build.stat("heating_bill", "duration") * value("status")
			if build.has("personal_space") and dealt.lethal and from.distance_to(game.player.chest()) <= CLOSE_KILL + enemy.marker_height * 0.3:
				game.weapon.refund(int(build.stat("personal_space", "shells")))
			var pellets := 0
			for landed in dealt.counts:
				pellets += landed
			if tier > 1 and shot.form != Weapon.Form.SLUG and pellets >= int(build.evolved("Weapon", "pellets", 2)):
				game.fx.burst(from, shot.heading, FIRE, 12, true)
				for other in nearest(from, build.evolved("Weapon", "radius", 2), int(build.evolved("Weapon", "fragments", 2)), [enemy]):
					strike(other, dealt.raw * build.evolved("Weapon", "damage_pct", 2) / 100.0, from)
		Weapon.Kind.BOW:
			_arrow_hit(enemy, dealt, shot, struck)
		Weapon.Kind.BLASTER:
			if tier > 2 and enemy.hp > 0 and not _blasts.any(func(next: Blast) -> bool: return next.on == enemy):
				_fuse(from, build.evolved("Weapon", "radius", 3), build.evolved("Weapon", "damage", 3), 1, build.evolved("Weapon", "delay", 3), false, true)
				_blasts.back().on = enemy

func _arrow_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	var tier := build.tier("Weapon")
	if build.has("late_fees") and not dealt.lethal:
		var owed: Vector2 = _fees.get(enemy, Vector2.ZERO)
		_fees[enemy] = Vector2(minf(owed.x + 1.0, build.stat("late_fees", "stacks")), FEE_TIME)
	# An arrow that goes through a line of enemies uses the line once.
	var first := enemy == struck[0] and not shot.follow_up
	if tier > 0:
		var limit := int(build.evolved("Weapon", "linked", 1))
		if shot.draw >= 1.0:
			for other in nearest(from, LINK_SPREAD, limit, struck):
				if not other.dormant:
					_links[other] = LINK_TIME
		if first:
			var others := linked(from, enemy).filter(func(other: Enemy) -> bool: return not struck.has(other))
			for other: Enemy in others.slice(0, limit):
				strike(other, dealt.raw * build.evolved("Weapon", "damage_pct", 1) / 100.0, from)
		if enemy.hp > 0:
			_links[enemy] = LINK_TIME
	if tier > 1 and first and shot.can(Source.COUNT):
		_arrow_hits += 1
		if _arrow_hits >= int(build.evolved("Weapon", "hits", 2)):
			_arrow_hits = 0
			var called := linked(from, null).slice(0, MOST_CALLED)
			for i in called.size():
				game.rounds.fork(Rounds.dart(shot, i + 1, build.evolved("Weapon", "damage_pct", 2) / 100.0), game.player.chest() + Vector3.UP * 0.6, called[i])
	if build.has("forwarding") and dealt.lethal:
		var next := nearest(from, 40.0, int(build.stat("forwarding", "arrows")), struck)
		for i in next.size():
			game.rounds.fork(Rounds.dart(shot, i + 1, build.percent("forwarding", "damage_pct")), from, next[i])

func linked(from: Vector3, besides: Enemy) -> Array[Enemy]:
	var found: Array[Enemy] = []
	for other in _links:
		if other != besides and other.hp > 0 and center(other).distance_to(from) <= LINK_REACH:
			found.append(other)
	return found

# Careful shots call in rounds that aim themselves.
func _count_smart(shot: Weapon.Shot, enemy: Enemy, core: bool) -> void:
	_smart_hits += 2 if core else 1
	var every := int(build.evolved("Weapon", "hits", 1))
	if _smart_hits < every:
		return
	var tier := build.tier("Weapon")
	var others := nearest(center(enemy), 26.0, 1, [enemy])
	var prey := enemy if others.is_empty() else others[0]
	if tier > 2 and (_smart_rounds + 1) % int(build.evolved("Weapon", "rounds", 3)) == 0 and enemy.hp > 0:
		prey = enemy
	if prey.hp <= 0:
		return
	_smart_hits -= every
	_smart_rounds += 1
	var launched := Rounds.dart(shot, 1, build.evolved("Weapon", "damage_pct", 1) / 100.0)
	var from: Vector3 = game.player.chest() + Vector3.UP * 0.7
	if tier > 1:
		launched.payload = Vector2(build.evolved("Weapon", "radius", 2), build.evolved("Weapon", "damage", 2))
	if tier > 2 and _smart_rounds % int(build.evolved("Weapon", "rounds", 3)) == 0:
		launched.missile = true
		launched.payload = Vector2(build.evolved("Weapon", "radius", 3), build.evolved("Weapon", "damage", 3))
	game.rounds.fork(launched, from, prey)
	game.fx.audio.play("release", -15, &"Weapons", 0.8 if launched.missile else 1.5)

# Something that explodes has arrived, on an enemy or in the open.
func burst(shot: Weapon.Shot, at: Vector3) -> void:
	if shot.payload != Vector2.ZERO:
		blast(at, shot.payload.x, shot.payload.y, 1)
	if shot.kind != Weapon.Kind.BLASTER or not shot.can(Source.ON_HIT):
		return
	var p: Walker = game.player
	if build.tier("Weapon") > 0:
		for i in 4:
			var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 0.5) / 4.0)
			_fuse(at + out * 4.0 + Vector3.UP * 0.5, 4.5, build.evolved("Weapon", "damage", 1), 1, 0.16 + 0.05 * i, false, true)
	if build.has("afterglow"):
		add_pool(at, POOL_RADIUS, build.stat("afterglow", "damage") * effect_power(), POOL_TIME, Rounds.ORB_TINT, true)
	if build.has("raise_the_roof"):
		var away: Vector3 = p.chest() - at
		if away.length() < LAUNCH_REACH and Kit.ray(game.get_world_3d().direct_space_state, at, p.chest(), Weapon.COVER).is_empty():
			var push := (away.normalized() + Vector3.UP * 0.7).normalized()
			p.velocity.y = maxf(p.velocity.y, 0.0)
			p.restore_dash()
			p.velocity += push * build.stat("raise_the_roof", "impulse") * (1.0 - 0.4 * away.length() / LAUNCH_REACH)

# --- The Exploit ---------------------------------------------------------

# Every hit by an Exploit, whatever class it belongs to. A copy of it does
# damage and spreads its statuses, but pays nothing back.
func exploit_hit(enemy: Enemy, base: float, push: Vector3, copied := false) -> void:
	var amount := base * exploit_power()
	if build.has("circuit_breaker") and not enemy.is_fodder:
		amount *= 1.0 + build.percent("circuit_breaker", "damage_pct")
	_deal(enemy, amount, push, Source.Kind.CLONE_EXPLOIT if copied else Source.Kind.EXPLOIT)
	if enemy.hp <= 0:
		return
	if build.has("deep_freeze") and _luck.randf() < build.percent("deep_freeze", "chance_pct"):
		enemy.seize(build.stat("deep_freeze", "duration") * value("status"))
	_cross(enemy, false)
	for part in _parts():
		part.exploit_hit(enemy)

# Crossfire needs a shot and the Exploit on the same enemy, in either order.
func _cross(enemy: Enemy, by_shot: bool) -> void:
	if not build.has("crossfire") or enemy.hp <= 0:
		return
	var seen: Vector2 = _crossed.get(enemy, Vector2.ZERO)
	var duration := build.stat("crossfire", "duration")
	if by_shot:
		seen.x = duration
	else:
		seen.y = duration
	if seen.x > 0.0 and seen.y > 0.0:
		seen = Vector2.ZERO
		_fuse(center(enemy), 5.0, build.stat("crossfire", "damage"), 1, 0.0)
	_crossed[enemy] = seen

# --- Triggers ------------------------------------------------------------

# A close group triggers the pulse. One isolated pursuer cannot waste it.
func _check_boom() -> void:
	var from: Vector3 = game.player.chest()
	var count := 0
	var radius := build.stat("sonic_boom", "radius")
	for enemy: Enemy in game.enemies:
		if enemy.hp <= 0 or enemy.dormant or center(enemy).distance_squared_to(from) > radius * radius:
			continue
		count += 1
		if count == 2:
			_recharge("sonic_boom")
			blast(from, radius, build.stat("sonic_boom", "damage"))
			return

func _wire(enemy: Enemy, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	var others := nearest(from, 14.0, 2, struck)
	if others.is_empty() and not build.top("live_wire"):
		return
	_recharge("live_wire")
	for other in others:
		strike(other, build.stat("live_wire", "damage") * effect_power(), from)
	if build.top("live_wire"):
		_fuse(from, 6.0, 65.0, 0, 0.0)

# Something died to the player. depth counts the steps since their own action.
func _destroyed(enemy: Enemy, depth: int) -> void:
	var p: Walker = game.player
	_charged.erase(enemy)
	if _burning.has(enemy):
		_burning.erase(enemy)
		if build.top("heating_bill"):
			for other in nearest(center(enemy), 9.0, 3, [enemy]):
				_burning[other] = build.stat("heating_bill", "duration") * value("status")
	if _dash_kill_left > 0.0:
		_dash_kill_left = 0.0
		if _dash_grounded:
			p.ground_dash_cooldown = 0.0
		else:
			p.restore_dash()
	if build.has("kill_switch"):
		exploit.refund(_ration("kill_switch", build.stat("kill_switch", "refund_seconds"), build.stat("kill_switch", "limit")))
	if build.top("air_miles") and air_time > 0.0 and not _cooldowns.has("air_miles"):
		_cooldowns["air_miles"] = 1.0
		heal(build.stat("air_miles", "health"))
	for part in _parts():
		part.destroyed(enemy)
	if build.has("chain_reaction") and depth < MAX_DEPTH:
		var pull := build.top("chain_reaction")
		if pull:
			for other in nearest(center(enemy), 11.0, 6, [enemy]):
				other.drag(center(enemy) - center(other), DEATH_PULL)
		# A short fuse lets a chain travel instead of landing all at once.
		_fuse(center(enemy), build.stat("chain_reaction", "radius"), build.stat("chain_reaction", "damage"), depth + 1, 0.22 if pull else 0.09)

func _run_marks(dt: float) -> void:
	for tracked: Dictionary in [_charged, _links]:
		for enemy: Enemy in tracked.keys():
			tracked[enemy] -= dt
			if tracked[enemy] <= 0.0 or enemy.hp <= 0:
				tracked.erase(enemy)
	for enemy: Enemy in _fees.keys():
		_fees[enemy] -= Vector2(0, dt)
		if _fees[enemy].y <= 0.0 or enemy.hp <= 0:
			_fees.erase(enemy)
	for enemy: Enemy in _crossed.keys():
		_crossed[enemy] = (_crossed[enemy] - Vector2.ONE * dt).max(Vector2.ZERO)
		if _crossed[enemy] == Vector2.ZERO or enemy.hp <= 0:
			_crossed.erase(enemy)

func _run_fires(dt: float) -> void:
	_burn_clock += dt
	var due := _burn_clock >= BURN_GAP
	if due:
		_burn_clock = 0.0
	for enemy: Enemy in _burning.keys():
		if not _burning.has(enemy):
			continue
		_burning[enemy] -= dt
		if _burning[enemy] <= 0.0 or enemy.hp <= 0:
			_burning.erase(enemy)
		elif due and _budget > 0:
			game.fx.burst(center(enemy), Vector3.UP, FIRE, 5, true)
			_deal(enemy, effect_power() * build.stat("heating_bill", "damage"), Vector3.ZERO, Source.Kind.STATUS)

# amount is damage per second, with every bonus already in it.
func add_pool(at: Vector3, radius: float, amount: float, seconds: float, tint := Kit.GOLD, orb := false) -> void:
	var pool := Pool.new()
	pool.at = at
	pool.radius = radius
	pool.amount = amount
	pool.left = seconds
	pool.tint = tint
	pool.orb = orb
	_pools.append(pool)

func _run_pools(dt: float) -> void:
	for pool in _pools.duplicate():
		pool.left -= dt
		pool.next -= dt
		if pool.next <= 0.0:
			pool.next += POOL_GAP
			shock.ring(pool.at, pool.radius, pool.tint, false, pool.orb)
			for enemy in within(pool.at, pool.radius):
				if _budget > 0:
					_deal(enemy, pool.amount * POOL_GAP, Vector3.ZERO, Source.Kind.STATUS)
		if pool.left <= 0.0:
			_pools.erase(pool)

func _fuse(at: Vector3, radius: float, amount: float, depth: int, delay: float, echo := false, orb := false) -> void:
	var next := Blast.new()
	next.at = at
	next.radius = radius
	next.amount = amount
	next.depth = depth
	next.left = delay
	next.echo = echo
	next.orb = orb
	_blasts.append(next)

func _run_blasts(dt: float) -> void:
	for next in _blasts.duplicate():
		next.left -= dt
		if next.on:
			next.at = center(next.on)
			if next.on.hp <= 0:
				# Its carrier died, so it goes off there and then.
				next.left = minf(next.left, 0.1)
				next.on = null
		if next.left <= 0.0:
			_blasts.erase(next)
			blast(next.at, next.radius, next.amount, next.depth, next.echo, next.orb)

# --- Damage --------------------------------------------------------------

static func center(enemy: Enemy) -> Vector3:
	return enemy.position + (Vector3.ZERO if enemy.flying else Vector3.UP * enemy.marker_height * 0.42)

func _nearest_distance() -> float:
	var best := INF
	var from: Vector3 = game.player.chest()
	for enemy: Enemy in game.enemies:
		if enemy.hp > 0 and not enemy.dormant and enemy.arriving <= 0.0:
			best = minf(best, center(enemy).distance_squared_to(from))
	return sqrt(best)

# Everything alive within a radius, counting the size of the machine.
func within(at: Vector3, radius: float) -> Array[Enemy]:
	var found: Array[Enemy] = []
	var far := (radius + 14.0) * (radius + 14.0)
	for enemy: Enemy in game.enemies:
		if enemy.position.distance_squared_to(at) > far:
			continue
		var edge := radius + enemy.marker_height * 0.3
		if enemy.hp > 0 and center(enemy).distance_squared_to(at) <= edge * edge:
			found.append(enemy)
	return found

# Closest living enemies in view of a point. Sight is checked from the nearest
# out, so a crowd costs a few rays instead of one each.
func nearest(from: Vector3, reach: float, amount: int, skip: Array[Enemy]) -> Array[Enemy]:
	var close: Array[Array] = []
	for enemy: Enemy in game.enemies:
		if enemy.hp <= 0 or skip.has(enemy):
			continue
		var distance := center(enemy).distance_squared_to(from)
		if distance <= reach * reach:
			close.append([distance, enemy.entity_id, enemy])
	close.sort()
	var found: Array[Enemy] = []
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	for entry in close:
		if found.size() >= amount:
			break
		if Kit.ray(space, from, center(entry[2]), 1).is_empty():
			found.append(entry[2])
	return found

func strike(enemy: Enemy, amount: float, from: Vector3, kind := Source.Kind.SHOCK, depth := 1) -> void:
	if enemy.hp <= 0 or _budget <= 0:
		return
	shock.arc(from, center(enemy))
	_deal(enemy, amount, from.direction_to(center(enemy)), kind, depth)

func _note(kind: Source.Kind, amount: float) -> void:
	ledger[kind] = ledger.get(kind, 0.0) + amount

func _deal(enemy: Enemy, amount: float, push: Vector3, kind: Source.Kind, depth := 1) -> void:
	_budget -= 1
	_note(kind, amount)
	enemy.shove(push, amount)
	var lethal := enemy.damage(maxi(1, roundi(amount)))
	enemy.present_hit(false, lethal, game.fx)
	if lethal:
		_destroyed(enemy, depth)
	elif build.has("static_charge") and Source.can(kind, Source.CHARGE):
		_charged[enemy] = build.stat("static_charge", "duration")

# A round blast from the player. Damage falls to half at the edge.
func blast(at: Vector3, radius: float, amount: float, depth := 0, echo := false, orb := false) -> void:
	if build.has("aftershock") and not echo:
		_fuse(at, radius, amount * build.percent("aftershock", "damage_pct"), depth, 0.4, true, orb)
	amount *= effect_power()
	shock.ring(at, radius, Kit.GOLD, false, orb)
	game.fx.burst(at, Vector3.UP, Kit.GOLD, 16, true)
	game.fx.audio.spatial("blast", at, -13, &"Weapons", 1.25)
	for enemy in within(at, radius):
		if _budget <= 0:
			break
		if enemy.hp <= 0:
			continue
		var share := lerpf(1.0, 0.5, center(enemy).distance_to(at) / (radius + enemy.marker_height * 0.3))
		_deal(enemy, amount * share, (at.direction_to(center(enemy)) + Vector3.UP * 0.3).normalized(), Source.Kind.BLAST, depth)
