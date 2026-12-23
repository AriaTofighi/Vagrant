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
const Constable = preload("res://combat/enemies/constable.gd")
const Target = preload("res://combat/target.gd")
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
const DAMAGE_LIMIT := 300.0
const CHAIN_GOAL := 30.0
const SHIELD := 20
const SHIELD_TIME := 3.0
const SHIELD_COOLDOWN := 6.0
const SLIPSTREAM_TIME := 2.0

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
var boss: Constable
var _trick := ""
var _chain_left := 0.0
var _slipstream := 0.0
var _shield_cooldown := 0.0
var _offer_left := -1.0
var _outro := -1.0
var _boss_down := false
var _low_said := false
var _rng := RandomNumberGenerator.new()

func _init(world) -> void:
	game = world
	game.add_child(shock)
	game.add_child(_arrival)
	progression.par_time = PAR_TIME
	progression.damage_limit = DAMAGE_LIMIT
	progression.chain_goal = CHAIN_GOAL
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
	_offer_left = -1.0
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

func _open_offer() -> void:
	_offer_left = -1.0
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
	notice_detail = Build.detail(id)
	notice_left = 3.6
	if game.wave_spawner.preparation_left <= 0.0:
		game.fx.audio.play("equip", -10, &"Weapons", 1.18)

# --- Waves ---------------------------------------------------------------

func _wave_started(number: int) -> void:
	# Two pieces on every third wave gives twelve by the boss.
	if number < game.wave_spawner.FINAL_WAVE:
		var amount := 2 if number % 3 == 0 else 1
		var pool: Array[String] = []
		for id: String in Build.SALVAGE:
			pool.append(id)
		game.wave_spawner.cargo = Build.draw(pool, amount, _rng)
	else:
		landlord.say("boss", true)

func _wave_cleared(number: int) -> void:
	if number >= game.wave_spawner.FINAL_WAVE:
		_outro = OUTRO
		landlord.say("win", true)
		return
	if OFFER_AFTER.has(number):
		_offer_left = OFFER_DELAY
	if not landlord.remark(build.upgrades):
		landlord.say("wave")

func _enemy_spawned(enemy: Enemy) -> void:
	if enemy is Constable:
		boss = enemy
		boss.enraged_changed.connect(func() -> void: landlord.say("enraged"))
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
	if enemy is Constable:
		boss = null
		_boss_down = true

# --- Fixed step ----------------------------------------------------------

func before_move() -> void:
	game.weapon.haste = 1.3 if _slipstream > 0.0 else 1.0

# Run after the normal camera follows the player so the last frame matches.
func present_arrival(cmd: Command, dt: float) -> void:
	if not _arrival.visible:
		return
	if cmd.fire or cmd.fire_pressed or cmd.hook or cmd.hook_pressed or cmd.zoom:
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
	if build.has("backdraft") and p.dash_started and not p.dash_grounded:
		blast(p.chest() - p.dash_direction * 1.5, 7.0, 110.0)
	if build.has("hard_landing") and diving and p.landing_speed > 9.0:
		blast(p.position + Vector3.UP * 0.4, 9.0, 130.0)
	if build.has("kinetic_plating") and p.slide_started and _shield_cooldown == 0.0 \
			and p.velocity.slide(Vector3.UP).length() >= 20.0:
		p.shield = SHIELD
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
		rounds_loaded = gained
		rounds_left = 1.4
		game.fx.audio.play("magin", -13, &"Weapons", 1.25)

func before_shot() -> void:
	var p = game.player
	var amount := 1.0 + momentum.damage_bonus()
	if build.has("no_fixed_address"):
		amount += 0.6 * smoothstep(12.0, 38.0, p.velocity.length())
	if build.has("dead_air") and p.hovering:
		amount *= 1.5
	game.weapon.damage_scale = amount

func after_shot(shot: Weapon.Shot) -> void:
	if shot.hits.is_empty():
		return
	shots_hit += 1
	var struck: Array[Enemy] = []
	var core := false
	for victim: Target in shot.hits:
		if victim is Enemy:
			struck.append(victim)
		core = core or shot.hits[victim].weak
	if core:
		core_hits += 1
	# Extra hits come only from the direct shot. They never trigger each other.
	for enemy in struck:
		var victim: Target = enemy
		var dealt := shot.hits[victim]
		var from := center(enemy)
		if build.has("bank_shot"):
			for other in nearest(from, 14.0, 1, struck):
				strike(other, dealt.raw * 0.6, from)
		if build.has("chain_reaction") and dealt.weak:
			for other in nearest(from, 10.0, 3, struck):
				strike(other, dealt.raw * 0.35, from)
		if build.has("split_round"):
			var forward: Vector3 = -game.cam.aim.z
			for other in nearest(from, 18.0, 2, struck, forward):
				strike(other, dealt.raw * 0.35, from)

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
	if _offer_left > 0.0:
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

func strike(enemy: Enemy, amount: float, from: Vector3) -> void:
	if enemy.hp <= 0:
		return
	var lethal := enemy.damage(maxi(1, roundi(amount)))
	enemy.present_hit(false, lethal, game.fx)
	shock.arc(from, center(enemy))

# A round blast from the player. Damage falls to half at the edge.
func blast(at: Vector3, radius: float, amount: float) -> void:
	amount *= 1.0 + momentum.damage_bonus()
	shock.ring(at, radius)
	game.fx.burst(at, Vector3.UP, Kit.GOLD, 16, true)
	game.fx.audio.spatial("blast", at, -13, &"Weapons", 1.25)
	for enemy: Enemy in game.enemies.duplicate():
		if enemy.hp <= 0:
			continue
		var distance := center(enemy).distance_to(at)
		var edge := radius + enemy.marker_height * 0.3
		if distance <= edge:
			var lethal := enemy.damage(roundi(amount * lerpf(1.0, 0.5, distance / edge)))
			enemy.present_hit(false, lethal, game.fx)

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
				PAR_TIME, DAMAGE_LIMIT, CHAIN_GOAL)}
		else:
			record = progression.record_run_clear(tier, elapsed, damage_taken, core_ratio(), chains)
	game.fx.audio.rest()
	game.screen.results(self)
	game.update_mouse()
