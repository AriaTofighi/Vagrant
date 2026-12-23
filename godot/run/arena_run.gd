extends RefCounted

# One solo run, from the first upgrade to the results. Everything
# that affects play advances on the fixed step, and choices arrive through
# Command, so a recorded run replays exactly.
const Build = preload("res://run/build.gd")
const Landlord = preload("res://run/landlord.gd")
const Momentum = preload("res://run/momentum.gd")
const Shock = preload("res://run/shock.gd")
const Arrival = preload("res://art/arrival.gd")
const Command = preload("res://player/command.gd")
const Enemy = preload("res://combat/enemy.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Cache = preload("res://combat/cache.gd")
const Target = preload("res://combat/target.gd")
const Walker = preload("res://player/walker.gd")
const Weapon = preload("res://combat/weapon.gd")
const Progression = preload("res://tuning/progression.gd")
const Kit = preload("res://art/kit.gd")
enum State { CHOOSING, FIGHTING, WON, LOST }

# Offer an upgrade before Wave 1 and after these waves.
const OFFER_AFTER: Array[int] = [2, 4, 6, 8]
# Let the clear land before the choice covers the screen.
const OFFER_DELAY := 1.3
const OUTRO := 2.2
const CHAIN_WINDOW := 2.5
# Share of the magazine a trick loads, by chain length.
const TRICK_ROUNDS: Array[float] = [0.30, 0.45, 0.60]
const PAR_TIME := 720.0
# The hunt is shorter and keeps its own records.
const HUNT_SAVE := "user://hunt-v1.dat"
const HUNT_PAR := 360.0
const HUNT_CHAINS := 15.0
const AGENT_HEAL := 40
const CACHE_HEAL := 60
const DAMAGE_LIMIT := 300.0
const CHAIN_GOAL := 30.0
const SHIELD: Array[int] = [20, 35, 50]
const SHIELD_TIME := 3.0
const SHIELD_COOLDOWN := 6.0
const SLIPSTREAM_TIME := 2.0
const BOOM_SPEED := 34.0
const WIRE_REACH := 5.0
const WIRE_GAP := 0.4
const CHARGE_TIME := 5.0
const CHARGE_SHARE := 0.6
const MAX_KICKS := 5
# Effects set each other off, up to this many steps from the player's own
# action, and within a budget of strikes per tick.
const MAX_DEPTH := 4
const STRIKES_PER_TICK := 40

class Blast:
	var at := Vector3.ZERO
	var radius := 1.0
	var amount := 0.0
	var depth := 0
	var left := 0.0
	var echo := false

var game
var state := State.CHOOSING
var build := Build.new()
var landlord := Landlord.new()
var momentum := Momentum.new()
var shock := Shock.new()
var _arrival := Arrival.new()
var progression := Progression.new()
var offer: Array[String] = []
var elapsed := 0.0
var damage_taken := 0
var shots_hit := 0
var core_hits := 0
var chains := 0
var best_chain := 0
var kills := 0
var killer := ""
var last_killer := ""
var record := {}
# Short-lived messages for the HUD.
var notice := ""
var notice_detail := ""
var notice_left := 0.0
var rounds_loaded := 0
var rounds_left := 0.0
var chain := 0
var boss: Enemy
var _trick := ""
var _chain_left := 0.0
var _slipstream := 0.0
var _shield_cooldown := 0.0
# A timed release has doubled the next shot.
var whip := false
var kicks := 0
var hot_rounds := 0
var _hot_kind := 0
var _boom_left := 0.0
var _was_fast := false
var _wire_left := 0.0
var _budget := STRIKES_PER_TICK
var _charged: Dictionary[Enemy, float] = {}
var _blasts: Array[Blast] = []
var _offer_left := -1.0
# A kill and a crate can each owe a choice at the same moment.
var _offers_due := 0
var _outro := -1.0
var _boss_down := false
var _low_said := false
var _rng := RandomNumberGenerator.new()

func _init(world) -> void:
	game = world
	game.add_child(shock)
	game.add_child(_arrival)
	progression.par_time = HUNT_PAR if game.hunting else PAR_TIME
	progression.damage_limit = DAMAGE_LIMIT
	progression.chain_goal = HUNT_CHAINS if game.hunting else CHAIN_GOAL
	if game.hunting:
		progression.path = HUNT_SAVE
	if not game.automated:
		progression.load_data()

func attach() -> void:
	_arrival.scan_started.connect(game.fx.audio.play_arrival.bind("assemble"))
	_arrival.materialized.connect(game.fx.audio.play_arrival.bind("materialize"))
	var waves = game.wave_spawner
	waves.wave_started.connect(_wave_started)
	waves.wave_cleared.connect(_wave_cleared)
	waves.enemy_spawned.connect(_enemy_spawned)
	waves.enemy_defeated.connect(_enemy_defeated)
	if game.hunting:
		waves.agent_woke.connect(_agent_woke)
		waves.cache_opened.connect(_cache_opened)
		waves.caught.connect(landlord.say.bind("caught"))

func release() -> void:
	_arrival.clear()
	_arrival.queue_free()
	Build.restore(game.motion, game.tune, game.weapon, game.player)
	game.screen.close()
	shock.queue_free()

func begin() -> void:
	last_killer = killer
	build = Build.new()
	record = {}
	elapsed = 0.0
	damage_taken = 0
	shots_hit = 0
	core_hits = 0
	chains = 0
	best_chain = 0
	kills = 0
	killer = ""
	notice_left = 0.0
	rounds_left = 0.0
	chain = 0
	boss = null
	_trick = ""
	_chain_left = 0.0
	_slipstream = 0.0
	_shield_cooldown = 0.0
	whip = false
	kicks = 0
	hot_rounds = 0
	_boom_left = 0.0
	_was_fast = false
	_wire_left = 0.0
	_budget = STRIKES_PER_TICK
	_charged.clear()
	_blasts.clear()
	_offer_left = -1.0
	_offers_due = 0
	_outro = -1.0
	_boss_down = false
	_low_said = false
	momentum.reset()
	shock.clear()
	_rng.seed = hash([game.run_seed, 4099])
	game.weapon.haste = 1.0
	game.weapon.damage_scale = 1.0
	_apply()
	# Refill after applying the build without changing the player's selection.
	game.weapon.reset(game.weapon.kind)
	game.wave_spawner.run_seed = game.run_seed
	game.wave_spawner.start(1, Arrival.COUNTDOWN_AT)
	_arrival.prepare(game.model, game.player.global_position, game.cam, game.arena)
	landlord.enabled = game.menu.taunts
	landlord.begin(last_killer)
	_open_offer()

func _apply() -> void:
	build.apply(game.motion, game.tune, game.weapon, game.player)
	momentum.fade = build.pick("adrenaline", [0.6, 0.4]) if build.has("adrenaline") else 1.0
	momentum.extra_damage = 0.15 * build.level("adrenaline")

# The world stands still during a choice and on the results screen.
func halted() -> bool:
	return state != State.FIGHTING

# The Landlord holds their tongue too, so an opening line lands in the fight.
func advance_halted(cmd: Command) -> void:
	if state == State.CHOOSING and cmd.choice > 0 and cmd.choice <= offer.size():
		take(offer[cmd.choice - 1])
		offer.clear()
		state = State.FIGHTING
		if game.wave_spawner.preparation_left > 0.0:
			notice_left = 0.0
			game.fx.audio.play_arrival("descent")
		game.screen.close()
		game.update_mouse()

func _owe_offer(delay: float) -> void:
	_offers_due += 1
	if _offer_left <= 0.0:
		_offer_left = delay

func _open_offer() -> void:
	_offers_due = maxi(0, _offers_due - 1)
	_offer_left = 0.6 if _offers_due > 0 else -1.0
	offer = build.offer(_rng)
	if offer.is_empty():
		state = State.FIGHTING
		return
	state = State.CHOOSING
	game.fx.audio.rest()
	game.screen.choose(offer, build)
	game.update_mouse()

func take(id: String) -> void:
	build.add(id)
	var health: int = game.player.max_health
	_apply()
	game.player.health = mini(game.player.max_health, game.player.health + maxi(0, game.player.max_health - health))
	notice = Build.title(id)
	notice_detail = Build.detail(id, build.level(id))
	notice_left = 3.6
	if game.wave_spawner.preparation_left <= 0.0:
		game.fx.audio.play("equip", -10, &"Weapons", 1.18)

# --- Waves ---------------------------------------------------------------

func _wave_started(number: int) -> void:
	if game.hunting:
		return
	# Two pieces on every third wave gives twelve by the boss.
	if number < game.wave_spawner.FINAL_WAVE:
		game.wave_spawner.cargo = _salvage(2 if number % 3 == 0 else 1)
	else:
		landlord.say("boss", true)

func _salvage(amount: int) -> Array[String]:
	var pool: Array[String] = []
	for id: String in Build.SALVAGE:
		pool.append(id)
	return Build.draw(pool, amount, _rng)

func _wave_cleared(number: int) -> void:
	if number >= game.wave_spawner.FINAL_WAVE:
		_outro = OUTRO
		landlord.say("win", true)
		return
	if OFFER_AFTER.has(number):
		_owe_offer(OFFER_DELAY)
	if not landlord.remark(build.upgrades):
		landlord.say("wave")

func _enemy_spawned(enemy: Enemy) -> void:
	if enemy.agent:
		if game.hunting:
			enemy.cargo = _salvage(1)[0]
		else:
			boss = enemy
		enemy.enraged_changed.connect(func() -> void: landlord.say("enraged"))
	if enemy.cargo != "":
		# A gold marker under the chevron, so the carrier stands out in a crowd.
		var tag := Kit.box(enemy, Vector3.UP * (enemy.marker_height + 0.35), Vector3.ONE * 0.42, Kit.GOLD, 3.0)
		tag.rotation = Vector3(PI / 4, 0, PI / 4)

func _enemy_defeated(enemy: Enemy) -> void:
	kills += 1
	var p = game.player
	var earned := momentum.kill(center(enemy).distance_to(p.chest()), not enemy.is_fodder)
	if p.health > 0:
		var before: int = p.health
		p.health = mini(p.max_health, p.health + earned)
		momentum.show_heal(p.health - before)
	if enemy.cargo != "":
		take(enemy.cargo)
		landlord.say("salvage")
	if not enemy.agent:
		return
	if enemy == boss:
		boss = null
	if not game.hunting:
		_boss_down = true
	else:
		_agent_down(enemy)

# --- Hunt ----------------------------------------------------------------

func _agent_woke(agent: Enemy) -> void:
	boss = agent

func _agent_down(_agent: Enemy) -> void:
	var p = game.player
	p.health = mini(p.max_health, p.health + AGENT_HEAL)
	p.hover_charge = 1.0
	var left: Array[Enemy] = game.wave_spawner.agents
	if left.is_empty():
		_boss_down = true
		_outro = OUTRO
		landlord.say("win", true)
		return
	for other: Enemy in game.wave_spawner.engaged():
		boss = other
	_owe_offer(OFFER_DELAY)
	landlord.say("last_agent" if left.size() == 1 else "agent", true)

func _cache_opened(cache: Cache) -> void:
	var p = game.player
	game.fx.audio.play("magin", -9, &"Weapons", 0.8)
	if cache.kind == Cache.Kind.HEALTH:
		p.health = mini(p.max_health, p.health + CACHE_HEAL)
		p.hover_charge = 1.0
		notice = "Medical crate"
		notice_detail = "Health and hover restored."
		notice_left = 3.0
		return
	_owe_offer(0.35)
	# One of the machines that answer the noise carries a piece.
	game.wave_spawner.cargo.append_array(_salvage(1))

# --- Fixed step ----------------------------------------------------------

func before_move() -> void:
	game.weapon.haste = 1.0 + build.pick("slipstream", [0.3, 0.45, 0.6]) if _slipstream > 0.0 else 1.0

# Run after the normal camera follows the player so the last frame matches.
func present_arrival(cmd: Command, dt: float) -> void:
	if not _arrival.visible:
		return
	if cmd.fire or cmd.fire_pressed or cmd.hook or cmd.hook_pressed:
		_arrival.clear()
		game.fx.audio.skip_arrival()
		game.wave_spawner.skip_overview()
	else:
		_arrival.advance(dt, game.player.global_position)

func after_move(diving: bool, dt: float) -> void:
	var p = game.player
	if game.wave_spawner.preparation_left <= 0.0:
		elapsed += dt
	_slipstream = maxf(0.0, _slipstream - dt)
	_shield_cooldown = maxf(0.0, _shield_cooldown - dt)
	notice_left = maxf(0.0, notice_left - dt)
	rounds_left = maxf(0.0, rounds_left - dt)
	_chain_left = maxf(0.0, _chain_left - dt)
	if _chain_left == 0.0:
		chain = 0
		_trick = ""
	p.shield_left = maxf(0.0, p.shield_left - dt)
	if p.shield_left == 0.0:
		p.shield = 0
	_check_trick()
	momentum.tick(dt, p.velocity.length(), _nearest_distance())
	if build.has("slipstream") and p.hook.timed_release:
		_slipstream = SLIPSTREAM_TIME
	_budget = STRIKES_PER_TICK
	_run_blasts(dt)
	_fade_charges(dt)
	if build.has("backdraft") and p.dash_started and not p.dash_grounded:
		blast(p.chest() - p.dash_direction * 1.5, build.pick("backdraft", [7.0, 8.5, 10.0]), build.pick("backdraft", [110, 165, 220]))
	if build.has("hard_landing") and diving and p.landing_speed > 9.0:
		blast(p.position + Vector3.UP * 0.4, build.pick("hard_landing", [9.0, 10.5, 12.0]), build.pick("hard_landing", [130, 195, 260]))
	_check_boom(dt)
	_check_kicks()
	_check_wire(dt)
	whip = build.has("whiplash") and (whip or p.hook.timed_release)
	if build.has("kinetic_plating") and p.slide_started and _shield_cooldown == 0.0 \
			and p.velocity.slide(Vector3.UP).length() >= 20.0:
		p.shield = SHIELD[build.level("kinetic_plating") - 1]
		p.shield_left = SHIELD_TIME
		_shield_cooldown = SHIELD_COOLDOWN
		game.fx.audio.play("anchor", -14, &"Movement", 0.8)
	shock.tick(dt)

# Slingshots, wall skims and dive slides load the gun in your hands.
func _check_trick() -> void:
	var p = game.player
	if not p.tech_triggered():
		return
	var trick := "skim" if p.skim_gain > 0.0 else ("sling" if p.hook.timed_release else "dive")
	momentum.trick(trick != _trick)
	# Repeating one trick still pays, but only a different one extends the chain.
	if trick != _trick:
		chain += 1
		if chain == 2:
			chains += 1
		best_chain = maxi(best_chain, chain)
	_trick = trick
	_chain_left = CHAIN_WINDOW
	var share := TRICK_ROUNDS[clampi(chain - 1, 0, TRICK_ROUNDS.size() - 1)] + 0.12 * build.count("loose_rounds")
	var gained: int = game.weapon.load_rounds(minf(1.0, share))
	if gained > 0:
		if build.has("trick_shot"):
			hot_rounds = gained + (hot_rounds if _hot_kind == game.weapon.kind else 0)
			_hot_kind = game.weapon.kind
		rounds_loaded = gained
		rounds_left = 1.4
		game.fx.audio.play("magin", -13, &"Weapons", 1.25)

func before_shot() -> void:
	var p = game.player
	var amount := 1.0 + momentum.damage_bonus()
	if build.has("no_fixed_address"):
		amount += build.pick("no_fixed_address", [0.6, 0.9, 1.2]) * smoothstep(12.0, 38.0, p.velocity.length())
	amount += build.pick("wall_tax", [0.2, 0.3, 0.4]) * kicks
	if build.has("dead_air") and p.hovering:
		amount *= build.pick("dead_air", [1.5, 1.75, 2.0])
	if build.has("last_call") and game.weapon.ammo * 4 <= game.weapon.capacity:
		amount *= build.pick("last_call", [1.6, 1.9, 2.2])
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		amount *= build.pick("trick_shot", [1.35, 1.55, 1.75])
	if whip:
		amount *= build.pick("whiplash", [2, 3, 4])
	game.weapon.damage_scale = amount

# Every shot, including a miss, uses up what was loaded into it.
func shot_fired() -> void:
	whip = false
	if _hot_kind == game.weapon.kind:
		hot_rounds = maxi(0, hot_rounds - 1)

# What the next shot carries, for the HUD.
func loaded() -> String:
	var parts: Array[String] = []
	if whip:
		parts.append("Whiplash")
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		parts.append("Trick shot ×%d" % hot_rounds)
	if kicks > 0:
		parts.append("Wall tax ×%d" % kicks)
	return "   ".join(parts)

func after_shot(shot: Weapon.Shot) -> void:
	if shot.hits.is_empty():
		return
	var struck: Array[Enemy] = []
	var core := false
	for victim: Target in shot.hits:
		if victim is Enemy:
			struck.append(victim)
		core = core or shot.hits[victim].weak
	# Walls that break are not targets.
	if struck.is_empty():
		return
	shots_hit += 1
	if core:
		core_hits += 1
		momentum.core_hit([Momentum.CORE_CARBINE, Momentum.CORE_SHOTGUN, Momentum.CORE_LOCATOR, Momentum.CORE_SHOTGUN][shot.kind])
	if game.player.hovering:
		momentum.hover_hit()
	for enemy in struck:
		var victim: Target = enemy
		var dealt := shot.hits[victim]
		var from := center(enemy)
		if _charged.has(enemy):
			_charged.erase(enemy)
			game.fx.burst(from, Vector3.UP, Kit.GOLD, 8, true)
			strike(enemy, dealt.raw * CHARGE_SHARE, game.player.chest(), 1, false)
		if dealt.lethal:
			_destroyed(enemy, 0)
		if build.has("bank_shot"):
			var seen := struck.duplicate()
			var at := from
			for bounce in build.level("bank_shot"):
				var next := nearest(at, 14.0, 1, seen)
				if next.is_empty():
					break
				strike(next[0], dealt.raw * 0.6, at)
				seen.append(next[0])
				at = center(next[0])
		if build.has("split_round"):
			var forward: Vector3 = -game.cam.aim.z
			for other in nearest(from, 18.0, 1 + build.level("split_round"), struck, forward):
				strike(other, dealt.raw * 0.35, from)

# --- Upgrade triggers ----------------------------------------------------

func _check_boom(dt: float) -> void:
	_boom_left = maxf(0.0, _boom_left - dt)
	var p = game.player
	var fast: bool = p.velocity.length() >= BOOM_SPEED
	# Crossing the line sets it off, so cruising above it does not repeat it.
	if build.has("sonic_boom") and fast and not _was_fast and _boom_left == 0.0:
		_boom_left = build.pick("sonic_boom", [3.0, 3.0, 1.5])
		blast(p.chest(), build.pick("sonic_boom", [9.0, 11.0, 11.0]), build.pick("sonic_boom", [90, 150, 150]))
	_was_fast = fast

func _check_kicks() -> void:
	var p = game.player
	if p.is_on_floor():
		kicks = 0
	if p.jump_number != Walker.Jump.WALL:
		return
	if build.has("wall_tax"):
		kicks = mini(MAX_KICKS, kicks + 1)
	if build.has("rebound"):
		var from: Vector3 = p.chest()
		for enemy in nearest(from, 18.0, 3, []):
			strike(enemy, build.pick("rebound", [60, 90, 120]), from)

func _check_wire(dt: float) -> void:
	var hook = game.player.hook
	_wire_left = maxf(0.0, _wire_left - dt)
	if not build.has("live_wire") or not hook.active or _wire_left > 0.0:
		return
	var from: Vector3 = game.player.chest()
	for enemy: Enemy in game.enemies.duplicate():
		if enemy.hp <= 0:
			continue
		var near := Geometry3D.get_closest_point_to_segment(center(enemy), from, hook.point)
		if near.distance_to(center(enemy)) <= WIRE_REACH + enemy.marker_height * 0.3:
			_wire_left = WIRE_GAP
			strike(enemy, build.pick("live_wire", [30, 50, 70]), near)

func _fade_charges(dt: float) -> void:
	for enemy: Enemy in _charged.keys():
		_charged[enemy] -= dt
		if _charged[enemy] <= 0.0 or enemy.hp <= 0:
			_charged.erase(enemy)

# Something died to the player. depth counts the steps since their own action.
func _destroyed(enemy: Enemy, depth: int) -> void:
	_charged.erase(enemy)
	if build.has("clean_getaway"):
		game.player.restore_dash()
		game.player.add_hover_charge(0.08)
	if build.has("chain_reaction") and depth < MAX_DEPTH:
		# A short fuse lets a chain travel instead of landing all at once.
		_fuse(center(enemy), build.pick("chain_reaction", [6.5, 7.5, 8.5]), build.pick("chain_reaction", [70, 105, 140]), depth + 1, 0.09)

func _fuse(at: Vector3, radius: float, amount: float, depth: int, delay: float, echo := false) -> void:
	var next := Blast.new()
	next.at = at
	next.radius = radius
	next.amount = amount
	next.depth = depth
	next.left = delay
	next.echo = echo
	_blasts.append(next)

func _run_blasts(dt: float) -> void:
	for next in _blasts.duplicate():
		next.left -= dt
		if next.left <= 0.0:
			_blasts.erase(next)
			blast(next.at, next.radius, next.amount, next.depth, next.echo)

func after_combat(dt: float) -> void:
	if game.wave_spawner.preparation_left <= 0.0:
		landlord.tick(dt, game.director.telegraphing() > 0)
	if _boss_down:
		_boss_down = false
		game.wave_spawner.dismiss(game.fx)
		game.projectiles.clear()
		game.hazards.clear()
	if state != State.FIGHTING:
		return
	if game.player.health <= 30 and not _low_said:
		_low_said = true
		landlord.say("low")
	elif game.player.health > 60:
		_low_said = false
	if _offer_left > 0.0 and _outro < 0.0:
		_offer_left -= dt
		if _offer_left <= 0.0:
			_open_offer()
	if _outro > 0.0:
		_outro -= dt
		if _outro <= 0.0:
			_finish(State.WON)

# --- Damage --------------------------------------------------------------

static func center(enemy: Enemy) -> Vector3:
	return enemy.position + (Vector3.ZERO if enemy.flying else Vector3.UP * enemy.marker_height * 0.42)

func _nearest_distance() -> float:
	var best := INF
	for enemy: Enemy in game.enemies:
		if enemy.hp > 0:
			best = minf(best, center(enemy).distance_to(game.player.chest()))
	return best

# Closest living enemies in view of a point, optionally only those ahead of it.
func nearest(from: Vector3, reach: float, amount: int, skip: Array[Enemy], ahead := Vector3.ZERO) -> Array[Enemy]:
	var found: Array[Enemy] = []
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	for enemy: Enemy in game.enemies:
		if enemy.hp <= 0 or skip.has(enemy):
			continue
		var offset := center(enemy) - from
		if offset.length() > reach:
			continue
		if ahead != Vector3.ZERO and offset.normalized().dot(ahead) < 0.8:
			continue
		if Kit.ray(space, from, center(enemy), 1).is_empty():
			found.append(enemy)
	found.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		return center(a).distance_squared_to(from) < center(b).distance_squared_to(from))
	return found.slice(0, amount)

func strike(enemy: Enemy, amount: float, from: Vector3, depth := 1, charge := true) -> void:
	if enemy.hp <= 0 or _budget <= 0:
		return
	shock.arc(from, center(enemy))
	_deal(enemy, amount, from.direction_to(center(enemy)), depth, charge)

func _deal(enemy: Enemy, amount: float, push: Vector3, depth: int, charge: bool) -> void:
	_budget -= 1
	enemy.shove(push, amount)
	var lethal := enemy.damage(maxi(1, roundi(amount)))
	enemy.present_hit(false, lethal, game.fx)
	if lethal:
		_destroyed(enemy, depth)
	elif charge and build.has("static_charge"):
		_charged[enemy] = CHARGE_TIME

# A round blast from the player. Damage falls to half at the edge.
func blast(at: Vector3, radius: float, amount: float, depth := 0, echo := false) -> void:
	if build.has("aftershock") and not echo:
		_fuse(at, radius, amount * 0.5, depth, 0.4, true)
	amount *= 1.0 + momentum.damage_bonus()
	shock.ring(at, radius)
	game.fx.burst(at, Vector3.UP, Kit.GOLD, 16, true)
	game.fx.audio.spatial("blast", at, -13, &"Weapons", 1.25)
	for enemy: Enemy in game.enemies.duplicate():
		if enemy.hp <= 0 or _budget <= 0:
			continue
		var distance := center(enemy).distance_to(at)
		var edge := radius + enemy.marker_height * 0.3
		if distance <= edge:
			var dealt := amount * lerpf(1.0, 0.5, distance / edge)
			_deal(enemy, dealt, (at.direction_to(center(enemy)) + Vector3.UP * 0.3).normalized(), depth, true)

func on_hurt(amount: int, source: String) -> void:
	damage_taken += amount
	momentum.hurt()
	if game.player.health <= 0 and state == State.FIGHTING:
		killer = source
		landlord.say("death", true)
		_finish(State.LOST)

# --- Results -------------------------------------------------------------

func core_ratio() -> float:
	return float(core_hits) / shots_hit if shots_hit else 0.0

# Practice aids make a run easier, so they never count towards a record.
func assisted() -> bool:
	return game.menu.immortal or game.menu.unlimited or game.menu.unlimited_hover

func _finish(result: State) -> void:
	state = result
	if result == State.WON:
		var tier: int = game.active_difficulty.tier
		if game.automated or assisted():
			record = {"rank": Progression.rank_for(elapsed, damage_taken, core_ratio(), chains,
				progression.par_time, progression.damage_limit, progression.chain_goal)}
		else:
			record = progression.record_run_clear(tier, elapsed, damage_taken, core_ratio(), chains)
	game.fx.audio.rest()
	game.screen.results(self)
	game.update_mouse()
