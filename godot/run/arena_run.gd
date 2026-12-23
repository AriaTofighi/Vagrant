extends RefCounted

# One run, from the first upgrade to the results. Everything
# that affects play advances on the fixed step, and choices arrive through
# Command, so a recorded run replays exactly.
const Build = preload("res://run/build.gd")
const Contract = preload("res://run/contract.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
const Landlord = preload("res://run/landlord.gd")
const Momentum = preload("res://run/momentum.gd")
const Shock = preload("res://run/shock.gd")
const Scrap = preload("res://run/scrap.gd")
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
# The hunt keeps its own records. The save before this one is from when a run
# had two Spaces, so only its open tiers carry over.
const HUNT_SAVE := "user://hunt-v3.dat"
const HUNT_EARLIER := "user://hunt-v2.dat"
const HUNT_PAR := 1500.0
const HUNT_DAMAGE := 700.0
const HUNT_CHAINS := 25.0
# Pieces of scrap from a machine. Each mends one health, and Momentum adds more.
const SMALL_SCRAP := 2
const LARGE_SCRAP := 6
const AGENT_SCRAP := 18
const SPACES := 5
const AGENT_HEAL := 40
# A breather after each wave.
const STAGE_HEAL := 15
const STAGE_DELAY := 0.8
# What clearing each wave of a Space pays.
const STAGE_POOLS: Array[Build.Pool] = [Build.Pool.ANY, Build.Pool.GUN_ONLY, Build.Pool.BODY]
# Blasts, shocks and fires grow by this share with each piece in the build, so
# they keep up with machines that get tougher.
const EFFECT_GROWTH := 0.05
const CACHE_HEAL := 60
const DAMAGE_LIMIT := 300.0
const CHAIN_GOAL := 30.0
const SHIELD: Array[int] = [30, 50]
# What the feats in unlocks.gd ask for.
const FEAT_FULL := 8.0
const FEAT_SPEED := 55.0
const FEAT_KICKS := 4
const FEAT_KILLS := 5
const FEAT_KILL_TIME := 2.0
const FEAT_CHAIN := 5
# Third levels of the shared upgrades.
const RAM_SPEED := 30.0
const RAM_REACH := 2.6
const RAM_DAMAGE := 160.0
const RAM_REST := 0.5
const REGEN := 3.0
const DASH_TIME := 0.18
const KICK_BLAST := 60.0
const KICK_HOLD := 1.5
const AIR_HEAL := 4
const AIR_SECONDS := 3.0
const DEATH_PULL := 40.0
const SHIELD_TIME := 3.0
const SHIELD_COOLDOWN := 4.0
const SHIELD_SPEED := 16.0
const SLIPSTREAM_TIME := 3.0
const BOOM_SPEED := 32.0
const WIRE_REACH := 5.0
const WIRE_GAP := 0.3
const CHARGE_TIME := 5.0
const CHARGE_SHARE := 0.6
const MAX_KICKS := 5
# Effects set each other off, up to this many steps from the player's own
# action, and within a budget of strikes per tick.
const MAX_DEPTH := 4
const STRIKES_PER_TICK := 40
# Gun upgrades.
const HEAT_TIME := 2.0
const HEAT_MOST := 0.7
# One shot in this many of a magazine gets Whiplash.
const WHIP_SHARE := 8.0
const BARREL_KICK := 13.0
const CLOSE_KILL := 8.0
const BURN_TIME := 3.0
const BURN_GAP := 0.5
const FIRE := Color("ff8b3d")
const LINK_TIME := 4.0
const LINK_REACH := 30.0
const LINK_SHARE := 0.3
const MAX_LINKED := 4
const FEE_TIME := 3.0
const MAX_FEES := 10
const POOL_TIME := 2.5
const POOL_GAP := 0.25
const POOL_RADIUS := 4.5
const LAUNCH_REACH := 7.0

# A patch of plasma left by a burst.
class Pool:
	var at := Vector3.ZERO
	var left := 0.0
	var next := 0.0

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
var scrap := Scrap.new()
var _arrival := Arrival.new()
var progression := Progression.new()
var offer: Array[String] = []
# On offer for the next Space, and the one that was signed.
var contracts: Array = []
var contract: Contract
# Unlocked by this run, for the results.
var earned: Array[String] = []
var _full_time := 0.0
var _feat_kicks := 0
var _kill_times: Array[float] = []
var _feat_clock := 0.0
var _unhurt := true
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
# A timed release has doubled the next few shots.
var whip := false
var whip_shots := 0
var kicks := 0
var _kick_left := 0.0
var air_time := 0.0
var hot_rounds := 0
var _hot_kind := 0
var _boom_left := 0.0
var _was_fast := false
var _wire_left := 0.0
# Where the grapple line was hooked, until it lets go.
var _wire_on := false
var _wire_point := Vector3.ZERO
var _dash_left := 0.0
var _shielded := false
var _regen := 0.0
var _rammed: Dictionary[Enemy, float] = {}
var _budget := STRIKES_PER_TICK
var _charged: Dictionary[Enemy, float] = {}
var _blasts: Array[Blast] = []
# How far Runaway Fire has climbed, from 0 to 1.
var heat := 0.0
# Counts down from each shot, so the gap between two does not read as a pause.
var _shooting := 0.0
var _core_run := 0
var _marks: Dictionary[Enemy, int] = {}
var _burning: Dictionary[Enemy, float] = {}
var _links: Dictionary[Enemy, float] = {}
# Darts in each enemy, and the time until they drop out.
var _fees: Dictionary[Enemy, Vector2] = {}
var _pools: Array[Pool] = []
var _burn_clock := 0.0
var _offer_left := -1.0
# Choices still owed, by the pool each draws from.
var _owed: Array[Build.Pool] = []
var space := 1
# Agents met so far, so no run brings one back.
var met: Array[String] = []
# The Space is clear. Its choices come next, then the one after it.
var _between := false
# Developer tools changed this run, so it is never saved.
var _tampered := false
var _outro := -1.0
var _boss_down := false
var _low_said := false
var _rng := RandomNumberGenerator.new()

func _init(world) -> void:
	game = world
	game.add_child(shock)
	game.add_child(scrap)
	scrap.collected.connect(_mend)
	game.add_child(_arrival)
	progression = records(game.hunting, not game.automated)

# What has been cleared in each kind of run.
static func records(hunt: bool, from_disk := true) -> Progression:
	var saved := Progression.new()
	saved.par_time = HUNT_PAR if hunt else PAR_TIME
	saved.damage_limit = HUNT_DAMAGE if hunt else DAMAGE_LIMIT
	saved.chain_goal = HUNT_CHAINS if hunt else CHAIN_GOAL
	if hunt:
		saved.path = HUNT_SAVE
		saved.earlier = HUNT_EARLIER
	if from_disk:
		saved.load_data()
	return saved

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
		waves.stage_cleared.connect(_stage_cleared)
		waves.cache_opened.connect(_cache_opened)
		waves.caught.connect(landlord.say.bind("caught"))
		waves.spotted.connect(landlord.say.bind("seen"))

func release() -> void:
	_arrival.clear()
	_arrival.queue_free()
	Build.restore(game.motion, game.tune, game.weapon, game.player)
	game.screen.close()
	game.fx.audio.danger = 0.0
	shock.queue_free()
	scrap.queue_free()

func begin() -> void:
	last_killer = killer
	build = Build.new()
	build.gun = game.weapon.kind
	build.locked = Unlocks.missing(game.run_pool)
	contracts.clear()
	contract = null
	met.clear()
	earned.clear()
	_full_time = 0.0
	_kill_times.clear()
	_feat_clock = 0.0
	_unhurt = true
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
	whip_shots = 0
	kicks = 0
	_kick_left = 0.0
	air_time = 0.0
	hot_rounds = 0
	_boom_left = 0.0
	_was_fast = false
	_wire_left = 0.0
	_budget = STRIKES_PER_TICK
	_clear_effects()
	heat = 0.0
	_shooting = 0.0
	_core_run = 0
	_offer_left = -1.0
	_owed.clear()
	space = 1
	_between = false
	_outro = -1.0
	_boss_down = false
	_low_said = false
	momentum.reset()
	shock.clear()
	scrap.clear()
	# In a group, everyone draws their own offers.
	_rng.seed = hash([game.run_seed, 4099]) if not game.coop.active else hash([game.run_seed, 4099, game.coop.my_number()])
	game.weapon.haste = 1.0
	game.weapon.damage_scale = 1.0
	_apply()
	# Refill after applying the build without changing the player's selection.
	game.weapon.reset(game.weapon.kind)
	game.wave_spawner.run_seed = game.run_seed
	if game.hunting:
		game.wave_spawner.space = 1
		_brief()
	game.wave_spawner.start(1, Arrival.COUNTDOWN_AT)
	_arrival.prepare(game.model, game.player.global_position, game.cam, game.arena)
	landlord.enabled = game.menu.taunts
	landlord.begin(last_killer)
	_open_offer()

func _clear_effects() -> void:
	_rammed.clear()
	_wire_on = false
	_dash_left = 0.0
	_shielded = false
	_regen = 0.0
	_charged.clear()
	_blasts.clear()
	_marks.clear()
	_burning.clear()
	_links.clear()
	_fees.clear()
	_pools.clear()

# Called before an enemy is freed, so nothing here can outlive it.
func forget(enemy: Enemy) -> void:
	for tracked: Dictionary in [_rammed, _charged, _marks, _burning, _links, _fees]:
		tracked.erase(enemy)
	if boss == enemy:
		boss = null

func _apply() -> void:
	build.apply(game.motion, game.tune, game.weapon, game.player)
	momentum.fade = build.pick("adrenaline", [0.6, 0.4]) if build.has("adrenaline") else 1.0
	momentum.extra_damage = 0.15 * build.level("adrenaline")

# The world stands still during a choice and on the results screen.
func halted() -> bool:
	return state != State.FIGHTING

func finished() -> bool:
	return state == State.WON or state == State.LOST

# The Landlord holds their tongue too, so an opening line lands in the fight.
func advance_halted(cmd: Command, dt := 0.0) -> void:
	if state == State.FIGHTING:
		# Someone else is choosing. Bring up what this player is owed meanwhile.
		_advance_endings(dt)
		return
	if state == State.CHOOSING and not contracts.is_empty():
		if cmd.choice > 0 and cmd.choice <= contracts.size():
			if game.coop.active:
				contracts.clear()
				game.screen.wait("Vote cast")
				game.coop.vote(cmd.choice - 1)
				return
			contract = contracts[cmd.choice - 1]
			contracts.clear()
			_resume()
		return
	if state == State.CHOOSING and cmd.choice > 0 and cmd.choice <= offer.size():
		take(offer[cmd.choice - 1])
		offer.clear()
		if game.wave_spawner.preparation_left > 0.0:
			notice_left = 0.0
			game.fx.audio.play_arrival("descent")
		_resume()

func _owe_offer(delay: float, pool := Build.Pool.ANY) -> void:
	_owed.append(pool)
	if _offer_left <= 0.0:
		_offer_left = delay

func _open_offer() -> void:
	var pool: Build.Pool = Build.Pool.ANY if _owed.is_empty() else _owed.pop_front()
	_offer_left = 0.6 if not _owed.is_empty() and not _between else -1.0
	offer = build.offer(_rng, pool)
	if offer.is_empty():
		offer = build.offer(_rng)
	if offer.is_empty():
		_resume()
		return
	state = State.CHOOSING
	game.fx.audio.rest()
	game.screen.choose(offer, build)
	game.update_mouse()

func draw_contracts() -> Array:
	# Drawn apart from everything else, so earlier choices do not change them.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([game.run_seed, 6151, space + 1])
	return Contract.draw(rng, build.salvage_pool(), space + 1, met)

func show_contracts(offered: Array) -> void:
	contracts = offered
	state = State.CHOOSING
	game.screen.choose_contract(contracts)
	game.update_mouse()

# Tell the hunt who to bring.
func _brief() -> void:
	var hunt = game.wave_spawner
	var hard := contract != null and contract.hard
	hunt.extra_health = Contract.HARD_HEALTH if hard else 1.0
	hunt.hard = hard
	hunt.extra_crowd = Contract.HARD_CROWD if hard else 0
	if contract:
		hunt.agent_id = contract.agent
	elif space == 1:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([game.run_seed, 6151, space])
		hunt.agent_id = Contract.opening(rng, Unlocks.in_pool(game.run_pool, "transfers"))
	if space < SPACES:
		met.append(hunt.agent_id)

# After a choice, show the next one owed, then the contracts, or fight on.
func _resume() -> void:
	if _between and not _owed.is_empty():
		_open_offer()
		return
	if _between and game.coop.active:
		# The group moves on together.
		state = State.CHOOSING
		game.screen.wait("Space cleared")
		game.update_mouse()
		game.coop.arrive(space)
		return
	# Nobody signs for the last one. The Landlord is expecting you.
	if _between and contract == null and space + 1 < SPACES:
		show_contracts(draw_contracts())
		return
	state = State.FIGHTING
	if _between:
		_next_space()
	game.screen.close()
	game.update_mouse()

# Everyone has chosen, so the group enters the next Space.
func go_on(chosen: Contract) -> void:
	contract = chosen
	contracts.clear()
	offer.clear()
	_owed.clear()
	_offer_left = -1.0
	state = State.FIGHTING
	_next_space()
	game.screen.close()
	game.update_mouse()

func _next_space() -> void:
	_between = false
	space += 1
	boss = null
	_unhurt = true
	_clear_effects()
	shock.clear()
	scrap.clear()
	game.enter_space(space - 1)
	game.player.health = game.player.max_health
	game.wave_spawner.space = space
	game.wave_spawner.run_seed = hash([game.run_seed, space])
	_brief()
	game.wave_spawner.start(1)
	landlord.enter(space)

func take(id: String) -> void:
	build.add(id)
	var health: int = game.player.max_health
	_apply()
	if game.player.health > 0:
		game.player.health = mini(game.player.max_health, game.player.health + maxi(0, game.player.max_health - health))
	# The card just said what an upgrade does. Salvage comes without one.
	if Build.SALVAGE.has(id):
		notice = Build.title(id)
		notice_detail = Build.detail(id)
		notice_left = 3.6
	if game.wave_spawner.preparation_left <= 0.0:
		game.fx.audio.play("equip", -10, &"Weapons", 1.18)

# --- Developer tools -----------------------------------------------------

func dev_level(id: String, change: int) -> void:
	_tampered = true
	build.set_level(id, build.level(id) + change)
	_apply()

func dev_clear() -> void:
	_tampered = true
	for id: String in build.upgrades.duplicate():
		build.set_level(id, 0)
	_apply()

func dev(action: String) -> void:
	if state != State.FIGHTING:
		return
	_tampered = true
	var p = game.player
	match action:
		"offer":
			if _offer_left < 0.0:
				_owe_offer(0.01)
		"refill":
			p.health = p.max_health
			p.hover_charge = 1.0
			p.restore_dash()
			game.weapon.load_rounds(1.0)
		"kill", "clear":
			_arrival.clear()
			game.wave_spawner.skip_overview()
			game.wave_spawner.preparation_left = 0.0
			if game.hunting:
				if action == "kill":
					game.wave_spawner.skip_beat(game.fx)
				elif not _between and _outro < 0.0:
					_owed.clear()
					_offer_left = -1.0
					_agent_down(boss)
				return
			for enemy: Enemy in game.enemies.duplicate():
				if enemy.hp > 0:
					enemy.present_hit(false, enemy.slay(), game.fx)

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
	return Build.draw(build.salvage_pool(), amount, _rng)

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
		if game.hunting and space == SPACES:
			# Beating the Landlord is the reward.
			boss = enemy
		elif game.coop.guest():
			pass # The host said what it carries.
		elif game.hunting:
			if contract == null:
				enemy.cargo = _salvage(1)[0]
			elif not contract.salvage.is_empty():
				enemy.cargo = contract.salvage[0]
		else:
			boss = enemy
		if enemy.has_signal("turned"):
			enemy.connect("turned", func(phase: int) -> void: landlord.say("quarter%d" % phase, true))
		else:
			enemy.enraged_changed.connect(func() -> void: landlord.say("enraged"))
	if enemy.cargo != "":
		# A gold marker under the chevron, so the carrier stands out in a crowd.
		var tag := Kit.box(enemy, Vector3.UP * (enemy.marker_height + 0.35), Vector3.ONE * 0.42, Kit.GOLD, 3.0)
		tag.rotation = Vector3(PI / 4, 0, PI / 4)

func _enemy_defeated(enemy: Enemy) -> void:
	# A kill pays whoever made it. What it carried goes to everyone.
	var p = game.player
	if enemy.struck_by == 0:
		kills += 1
		_count_kill(enemy)
		var earned := momentum.kill(center(enemy).distance_to(p.chest()), not enemy.is_fodder)
		if game.hunting:
			# Paid in scrap, which has to reach the player first.
			var bits := AGENT_SCRAP if enemy.agent else (SMALL_SCRAP if enemy.is_fodder else LARGE_SCRAP)
			scrap.throw(center(enemy), bits, bits + earned)
		elif p.health > 0:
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

func _mend(worth: int) -> void:
	var p = game.player
	if p.health <= 0:
		return
	var before: int = p.health
	p.health = mini(p.max_health, p.health + worth)
	momentum.show_heal(p.health - before)
	momentum.add(worth * Scrap.MOMENTUM)
	game.fx.audio.play("anchor", -24, &"Movement", 1.3 * pow(2.0, scrap.streak / 12.0))

# --- Hunt ----------------------------------------------------------------

func _agent_woke(agent: Enemy) -> void:
	boss = agent

# Each wave pays an upgrade and a little health.
func _stage_cleared(number: int) -> void:
	var p = game.player
	if p.health > 0:
		p.health = mini(p.max_health, p.health + STAGE_HEAL)
		p.hover_charge = 1.0
	_owe_offer(STAGE_DELAY, STAGE_POOLS[clampi(number - 1, 0, STAGE_POOLS.size() - 1)])
	if number >= game.wave_spawner.WAVE_COUNT:
		landlord.say("last_agent", true)
	elif not landlord.remark(build.upgrades):
		landlord.say("wave")

# The Agent ends its Space. The first of a run evolves the gun, so the rest of
# it plays differently. Later ones pay a rarer upgrade.
func _agent_down(_agent: Enemy) -> void:
	var p = game.player
	p.health = mini(p.max_health, p.health + AGENT_HEAL)
	p.hover_charge = 1.0
	_boss_down = true
	if _unhurt:
		earn("thick_coat")
	earn("blaster")
	if space >= SPACES:
		_outro = OUTRO
		landlord.say("win", true)
		return
	_between = true
	_owe_offer(OUTRO, Build.Pool.GUN if build.evolution() == "" else Build.Pool.RARE)
	if contract and contract.hard:
		_owe_offer(OUTRO, Build.Pool.RARE)
	elif contract:
		# The marker showed the first piece. The rest comes with it.
		for id in contract.salvage.slice(1):
			take(id)
	contract = null
	landlord.say("agent", true)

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
	# Later crates finish what the first ones started.
	_owe_offer(0.35, Build.Pool.OWNED if space > 1 else Build.Pool.ANY)
	# One of the machines that answer the noise carries a piece.
	game.wave_spawner.cargo.append_array(_salvage(1))

# --- Fixed step ----------------------------------------------------------

func before_move() -> void:
	var haste: float = 1.0 + build.pick("slipstream", [0.4, 0.6]) if _slipstream > 0.0 else 1.0
	game.weapon.haste = haste * (1.0 + heat)
	game.weapon.free = _slipstream > 0.0 and build.level("slipstream") > 2

# Run after the normal camera follows the player so the last frame matches.
func present_arrival(cmd: Command, dt: float) -> void:
	if not _arrival.visible:
		return
	# In a group the host skips the overview for everyone.
	var skip: bool = cmd.fire or cmd.fire_pressed or cmd.hook or cmd.hook_pressed
	if game.coop.guest():
		skip = game.wave_spawner.preparation_left <= game.wave_spawner.COUNTDOWN_SECONDS and _arrival._age < Arrival.COUNTDOWN_AT - 0.25
	if skip:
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
	# Damage broke it. Running out of time does not count.
	if _shielded and p.shield == 0 and p.shield_left > 0.0 and build.level("kinetic_plating") > 2:
		_fuse(p.chest(), 9.0, 180.0, 0, 0.0)
	p.shield_left = maxf(0.0, p.shield_left - dt)
	if p.shield_left == 0.0:
		p.shield = 0
	_check_trick()
	_check_moves()
	_check_feats(dt)
	momentum.tick(dt, p.velocity.length(), _nearest_distance())
	var slung: bool = p.hook.timed_release or p.hook.struck
	air_time = 0.0 if p.is_on_floor() else air_time + dt
	if build.has("slipstream") and slung:
		_slipstream = SLIPSTREAM_TIME
	_budget = STRIKES_PER_TICK
	_run_blasts(dt)
	_fade_charges(dt)
	_run_gun_effects(dt)
	if build.level("second_wind") > 2 and p.dash_started and not p.dash_grounded:
		game.weapon.load_rounds(0.2)
	if build.has("backdraft") and p.dash_started and not p.dash_grounded:
		blast(p.chest() - p.dash_direction * 1.5, build.pick("backdraft", [7.0, 8.5]), build.pick("backdraft", [150, 225]))
		if build.level("backdraft") > 2:
			_dash_left = DASH_TIME
	elif _dash_left > 0.0:
		_dash_left -= dt
		if _dash_left <= 0.0:
			blast(p.chest(), 8.5, 230.0)
	if build.has("hard_landing") and diving and p.dive_landed and p.landing_speed > 9.0:
		blast(p.position + Vector3.UP * 0.4, build.pick("hard_landing", [9.0, 10.5]), build.pick("hard_landing", [190, 285]))
		if build.level("hard_landing") > 2:
			_fuse(p.position + Vector3.UP * 0.4, 14.5, 150.0, 1, 0.16)
			_fuse(p.position + Vector3.UP * 0.4, 19.0, 100.0, 1, 0.32)
	_check_boom(dt)
	_check_kicks(dt)
	_check_wire(dt)
	_check_ram(dt)
	_heal_over_time(dt)
	if build.has("whiplash") and slung:
		whip_shots = maxi(1, ceili(game.weapon.capacity / WHIP_SHARE))
	whip = build.has("whiplash") and whip_shots > 0
	if build.has("kinetic_plating") and p.slide_started and _shield_cooldown == 0.0 \
			and p.velocity.slide(Vector3.UP).length() >= SHIELD_SPEED:
		p.shield = int(build.pick("kinetic_plating", SHIELD))
		p.shield_left = SHIELD_TIME
		_shield_cooldown = SHIELD_COOLDOWN
		game.fx.audio.play("anchor", -14, &"Movement", 0.8)
	_shielded = p.shield > 0
	shock.tick(dt)
	scrap.tick(dt, p.chest())
	game.fx.audio.danger = danger()

# How tense the music should be: an Agent in the fight, a crowd close by, fewer
# Agents left to share the blame, and low health.
func danger() -> float:
	var p = game.player
	if p.health <= 0 or game.wave_spawner.preparation_left > 0.0:
		return 0.0
	var close := 0
	for enemy: Enemy in game.enemies:
		if enemy.hp > 0 and not enemy.dormant and enemy.position.distance_to(p.position) < 30.0:
			close += 1
	var level := minf(0.35, close * 0.045)
	if boss and boss.hp > 0:
		level += 0.35
	if game.hunting:
		level += 0.06 * (game.wave_spawner.stage - 1)
	if p.health * 3 < p.max_health:
		level += 0.25
	return minf(1.0, level)

# --- Feats ---------------------------------------------------------------

# Practice aids, developer tools and typed seeds earn nothing.
func earn(id: String) -> void:
	if assisted() or not game.unlocks.earn(id):
		return
	earned.append(id)
	notice = "Unlocked: " + Unlocks.LOCKED[id][0]
	notice_detail = "Ready for your next run."
	notice_left = 5.0
	game.fx.audio.play("equip", -8, &"Weapons", 1.4)

func _count_kill(enemy: Enemy) -> void:
	if enemy.agent:
		earn("locator")
	_kill_times.append(_feat_clock)
	if _kill_times.size() > FEAT_KILLS:
		_kill_times.pop_front()
	if _kill_times.size() == FEAT_KILLS and _feat_clock - _kill_times[0] <= FEAT_KILL_TIME:
		earn("aftershock")

func _check_feats(dt: float) -> void:
	var p = game.player
	_feat_clock += dt
	_full_time = _full_time + dt if momentum.value >= 0.995 else 0.0
	if _full_time >= FEAT_FULL:
		earn("adrenaline")
	if p.velocity.length() >= FEAT_SPEED:
		earn("sonic_boom")
	if p.is_on_floor():
		_feat_kicks = 0
	elif p.jump_number == Walker.Jump.WALL:
		_feat_kicks += 1
		if _feat_kicks >= FEAT_KICKS:
			earn("wall_tax")
	if chain >= FEAT_CHAIN:
		earn("static_charge")
	if p.health * 2 < p.max_health:
		_unhurt = false

# Only these keep Momentum up. Running, jumping and hovering do not.
func _check_moves() -> void:
	var p = game.player
	if p.dash_started:
		momentum.move(Momentum.GROUND_DASH_TIME if p.dash_grounded else Momentum.MOVE_TIME)
	if p.hook.taut or p.hook.reeling or p.hook.struck or p.hook.timed_release or p.jump_number == Walker.Jump.WALL \
			or p.skim_gain > 0.0 or p.slide_gain > 0.0 or (p.diving and p.dive_earned()) \
			or (p.sliding and p.velocity.length() > game.motion.sprint_speed + 0.5):
		momentum.move()

# Slingshots, wall skims and dive slides load the gun in your hands.
func _check_trick() -> void:
	var p = game.player
	if not p.tech_triggered():
		return
	var trick := "skim" if p.skim_gain > 0.0 else ("strike" if p.hook.struck else ("sling" if p.hook.timed_release else "dive"))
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

# The player grappled into an enemy. It counts as a trick as well.
func hook_struck(enemy: Enemy, push: Vector3) -> void:
	_budget = STRIKES_PER_TICK
	var amount: float = game.tune.reel_damage * (1.0 + momentum.damage_bonus()) * effect_power()
	if build.has("right_of_entry"):
		amount *= build.pick("right_of_entry", [2, 3])
	var at := center(enemy)
	_deal(enemy, amount, push, 0, true)
	if build.has("right_of_entry"):
		_fuse(at, 8.0, build.pick("right_of_entry", [110, 170]), 1, 0.05)
		if enemy.hp <= 0 and build.level("right_of_entry") > 2:
			game.weapon.load_rounds(1.0)

func before_shot() -> void:
	var p = game.player
	var amount := 1.0 + momentum.damage_bonus()
	if build.has("no_fixed_address"):
		amount += build.pick("no_fixed_address", [0.6, 0.9]) * smoothstep(12.0, 38.0, p.velocity.length())
	amount += build.pick("wall_tax", [0.25, 0.4]) * kicks
	if build.has("air_miles"):
		amount += build.pick("air_miles", [0.2, 0.35]) * minf(air_time, AIR_SECONDS)
	if build.has("dead_air") and p.hovering:
		amount *= build.pick("dead_air", [1.5, 2.0])
	if build.has("last_call") and game.weapon.ammo * 4 <= game.weapon.capacity:
		amount *= build.pick("last_call", [1.8, 2.4])
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		amount *= build.pick("trick_shot", [1.35, 1.55])
	if whip:
		amount *= build.pick("whiplash", [2, 3])
	var gun: Weapon = game.weapon
	gun.damage_scale = amount * gun.power
	var stretch: float = build.pick("air_rights", [0.5, 0.75, 1.0]) if build.has("air_rights") and not p.is_on_floor() else 0.0
	gun.reach = 1.0 + stretch
	gun.choke = 1.0 / gun.reach

# Every shot, including a miss, uses up what was loaded into it.
func shot_fired(shot: Weapon.Shot = null) -> void:
	if shot:
		shot.hot = hot_rounds > 0 and _hot_kind == game.weapon.kind
		shot.explosive = (whip and build.level("whiplash") > 2) \
			or (build.level("last_call") > 2 and game.weapon.ammo == 0)
	whip_shots = maxi(0, whip_shots - 1)
	whip = whip_shots > 0
	if _hot_kind == game.weapon.kind:
		hot_rounds = maxi(0, hot_rounds - 1)
	if not shot:
		return
	_shooting = 0.25
	var p = game.player
	if shot.form == Weapon.Form.DOUBLE and not p.is_on_floor():
		p.velocity -= shot.heading * BARREL_KICK
	if build.has("return_address") and shot.kind == Weapon.Kind.CARBINE and shot.hits.is_empty() and shot.impacts[0].hit:
		var wall := shot.impacts[0]
		var from := wall.point + wall.normal * 0.2
		for enemy in nearest(from, 18.0, 1, []):
			strike(enemy, game.tune.damage * shot.scale * build.pick("return_address", [0.5, 0.75, 1.0]), from)

# What the next shot carries, for the HUD.
func loaded() -> String:
	var parts: Array[String] = []
	if whip:
		parts.append("Whiplash")
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		parts.append("Trick shot ×%d" % hot_rounds)
	if heat > 0.05:
		parts.append("Fire rate ×%.1f" % (1.0 + heat))
	if kicks > 0:
		parts.append("Wall tax ×%d" % kicks)
	if build.has("air_miles") and air_time > 0.5:
		parts.append("Air Miles +%d%%" % roundi(100.0 * build.pick("air_miles", [0.2, 0.35]) * minf(air_time, AIR_SECONDS)))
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
		momentum.core_hit([Momentum.CORE_CARBINE, Momentum.CORE_SHOTGUN, Momentum.CORE_LOCATOR, Momentum.CORE_SHOTGUN][shot.kind] * game.weapon.cadence)
		_pay_back(shot)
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
		_gun_hit(enemy, dealt, shot, struck)
		if dealt.lethal:
			_destroyed(enemy, 0)
		if build.has("bank_shot"):
			var seen := struck.duplicate()
			var at := from
			for bounce in mini(2, build.level("bank_shot")):
				var next := nearest(at, 14.0, 1, seen)
				if next.is_empty():
					break
				strike(next[0], dealt.raw * 0.6, at)
				seen.append(next[0])
				at = center(next[0])
			if build.level("bank_shot") > 2:
				strike(enemy, dealt.raw * 0.6, at if at != from else game.player.chest())
		if build.has("split_round"):
			var forward: Vector3 = -game.cam.aim.z
			var hit := nearest(from, 18.0, 1 + mini(2, build.level("split_round")), struck, forward)
			var skip := struck + hit
			for other in hit:
				strike(other, dealt.raw * 0.35, from)
				if other.hp <= 0 and build.level("split_round") > 2:
					for next in nearest(center(other), 18.0, 3, skip):
						strike(next, dealt.raw * 0.35, center(other))
						skip.append(next)
		if dealt.lethal and shot.hot and build.level("trick_shot") > 2:
			hot_rounds += game.weapon.load_rounds(0.12)
			_hot_kind = game.weapon.kind
	if shot.explosive:
		_fuse(center(struck[0]), 6.5, 130.0, 0, 0.0)

# --- Gun upgrades --------------------------------------------------------

func _pay_back(shot: Weapon.Shot) -> void:
	if not build.has("paid_in_full") or shot.kind != Weapon.Kind.CARBINE:
		return
	var gun: Weapon = game.weapon
	_core_run += 1
	if build.level("paid_in_full") > 1 or _core_run % 2 == 0:
		gun.refund(1)
	if build.level("paid_in_full") > 2:
		for victim: Target in shot.hits:
			if victim is Enemy and shot.hits[victim].weak and shot.hits[victim].lethal:
				gun.refund(ceili(gun.capacity / 3.0))

func _gun_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	match shot.kind:
		Weapon.Kind.CARBINE:
			if build.has("marked"):
				# A slow, heavy shot counts for as many as it replaces.
				_marks[enemy] = _marks.get(enemy, 0) + maxi(1, roundi(game.weapon.cadence))
				if _marks[enemy] >= int(build.pick("marked", [8, 6, 4])):
					_marks[enemy] = 0
					_fuse(from, 5.5, 110.0, 1, 0.05)
		Weapon.Kind.SHOTGUN:
			if build.has("heating_bill") and not dealt.lethal:
				_burning[enemy] = BURN_TIME
			if build.has("personal_space") and dealt.lethal and from.distance_to(game.player.chest()) <= CLOSE_KILL + enemy.marker_height * 0.3:
				game.weapon.refund(1 + build.level("personal_space"))
		Weapon.Kind.LOCATOR:
			_dart_hit(enemy, dealt, shot, struck)

func _dart_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	if build.has("late_fees") and not dealt.lethal:
		var owed: Vector2 = _fees.get(enemy, Vector2.ZERO)
		_fees[enemy] = Vector2(minf(owed.x + 1.0, MAX_FEES), FEE_TIME)
		if owed.x > 0.0 and _budget > 0:
			_deal(enemy, dealt.raw * owed.x * build.pick("late_fees", [0.04, 0.06, 0.08]), shot.heading, 1, false)
	if shot.form == Weapon.Form.PARTY_LINE:
		var others := _links.keys().filter(func(other: Enemy) -> bool:
			return other != enemy and other.hp > 0 and center(other).distance_to(from) <= LINK_REACH)
		for other: Enemy in others.slice(0, MAX_LINKED):
			strike(other, dealt.raw * LINK_SHARE, from)
		if not dealt.lethal and enemy.hp > 0:
			_links[enemy] = LINK_TIME
	if build.has("forwarding") and dealt.lethal:
		var next := nearest(from, 40.0, build.level("forwarding"), struck)
		for i in next.size():
			game.rounds.fork(shot, from, from.direction_to(center(next[i])), i + 1)

# A Blaster orb went off, on something or in the open.
func orb_burst(shot: Weapon.Shot, at: Vector3) -> void:
	var p = game.player
	if shot.form == Weapon.Form.BREAK_CLAUSE:
		for i in 4:
			var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 0.5) / 4.0)
			_fuse(at + out * 4.0 + Vector3.UP * 0.5, 4.5, 36.0, 1, 0.16 + 0.05 * i)
	if build.has("afterglow"):
		var pool := Pool.new()
		pool.at = at
		pool.left = POOL_TIME
		_pools.append(pool)
	if build.has("raise_the_roof"):
		var away: Vector3 = p.chest() - at
		if away.length() < LAUNCH_REACH and Kit.ray(game.get_world_3d().direct_space_state, at, p.chest(), Weapon.COVER).is_empty():
			var push := (away.normalized() + Vector3.UP * 0.7).normalized()
			p.velocity.y = maxf(p.velocity.y, 0.0)
			p.restore_dash()
			p.velocity += push * build.pick("raise_the_roof", [26, 31, 36]) * (1.0 - 0.4 * away.length() / LAUNCH_REACH)

func _knock() -> void:
	if not build.has("knock_knock") or game.weapon.kind != Weapon.Kind.LOCATOR:
		return
	var source := Weapon.Shot.new()
	source.shooter_id = game.player.entity_id
	source.number = game.weapon.shots
	source.scale = game.weapon.damage_scale
	source.weak_multiplier = game.tune.weak_multiplier
	source.front_multiplier = game.tune.front_multiplier
	var from: Vector3 = game.player.chest()
	var amount := 3 + 3 * build.level("knock_knock")
	var near := nearest(from, 40.0, amount, [])
	for i in amount if not near.is_empty() else 0:
		game.rounds.fork(source, from, from.direction_to(center(near[i % near.size()])), i)

func _run_gun_effects(dt: float) -> void:
	_shooting = maxf(0.0, _shooting - dt)
	if game.weapon.form == Weapon.Form.RUNAWAY and not game.weapon.reloading:
		var moving: bool = game.player.velocity.length() > Momentum.SLOW
		heat = move_toward(heat, HEAT_MOST if _shooting > 0.0 and moving else 0.0, dt / HEAT_TIME)
	for enemy: Enemy in _marks.keys():
		if enemy.hp <= 0:
			_marks.erase(enemy)
	for enemy: Enemy in _links.keys():
		_links[enemy] -= dt
		if _links[enemy] <= 0.0 or enemy.hp <= 0:
			_links.erase(enemy)
	for enemy: Enemy in _fees.keys():
		_fees[enemy] -= Vector2(0, dt)
		if _fees[enemy].y <= 0.0 or enemy.hp <= 0:
			_fees.erase(enemy)
	_run_fires(dt)
	for pool in _pools.duplicate():
		pool.left -= dt
		pool.next -= dt
		if pool.next <= 0.0:
			pool.next += POOL_GAP
			shock.ring(pool.at, POOL_RADIUS)
			for enemy: Enemy in game.enemies.duplicate():
				if enemy.hp > 0 and _budget > 0 and center(enemy).distance_to(pool.at) <= POOL_RADIUS + enemy.marker_height * 0.3:
					_deal(enemy, effect_power() * build.pick("afterglow", [10, 15, 20]), Vector3.ZERO, 1, false)
		if pool.left <= 0.0:
			_pools.erase(pool)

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
			_deal(enemy, effect_power() * build.pick("heating_bill", [18, 27, 36]), Vector3.ZERO, 1, false)

# --- Upgrade triggers ----------------------------------------------------

func _check_boom(dt: float) -> void:
	_boom_left = maxf(0.0, _boom_left - dt)
	var p = game.player
	var fast: bool = p.velocity.length() >= BOOM_SPEED
	# Crossing the line sets it off, so cruising above it does not repeat it.
	# At the top level it does, which is the reward for holding the speed.
	if build.has("sonic_boom") and fast and _boom_left == 0.0 and (not _was_fast or build.level("sonic_boom") > 2):
		_boom_left = build.pick("sonic_boom", [2.0, 2.0, 1.0])
		blast(p.chest(), build.pick("sonic_boom", [9.0, 11.0]), build.pick("sonic_boom", [130, 210]))
	_was_fast = fast

func _check_kicks(dt: float) -> void:
	var p = game.player
	if not p.is_on_floor():
		_kick_left = KICK_HOLD
	elif kicks > 0:
		_kick_left -= dt
		if build.level("wall_tax") > 2 and p.landing_speed > 0.0:
			blast(p.position + Vector3.UP * 0.4, 7.0 + kicks, KICK_BLAST * kicks)
			_kick_left = 0.0
		if _kick_left <= 0.0:
			kicks = 0
	if p.jump_number != Walker.Jump.WALL:
		return
	_knock()
	if build.has("wall_tax"):
		kicks = mini(MAX_KICKS, kicks + 1)
	if build.has("rebound"):
		var from: Vector3 = p.chest()
		var shocked := nearest(from, 18.0, 3, [])
		var skip := shocked.duplicate()
		for enemy in shocked:
			shock_with(enemy, build.pick("rebound", [130, 210]), from)
			if build.level("rebound") > 2:
				for next in nearest(center(enemy), 18.0, 1, skip):
					shock_with(next, 210, center(enemy))
					skip.append(next)

func _check_wire(dt: float) -> void:
	var hook = game.player.hook
	_wire_left = maxf(0.0, _wire_left - dt)
	if _wire_on and not hook.active and build.level("live_wire") > 2:
		blast(_wire_point, 9.0, 170.0)
	_wire_on = hook.active
	if hook.active:
		_wire_point = hook.point
	if not build.has("live_wire") or not hook.active or _wire_left > 0.0:
		return
	var from: Vector3 = game.player.chest()
	for enemy: Enemy in game.enemies.duplicate():
		if enemy.hp <= 0:
			continue
		var near := Geometry3D.get_closest_point_to_segment(center(enemy), from, hook.point)
		if near.distance_to(center(enemy)) <= WIRE_REACH + enemy.marker_height * 0.3:
			_wire_left = WIRE_GAP
			shock_with(enemy, build.pick("live_wire", [45, 75]), near)

# At full tilt, anything small in the way comes apart.
func _check_ram(dt: float) -> void:
	for enemy: Enemy in _rammed.keys():
		_rammed[enemy] -= dt
		if _rammed[enemy] <= 0.0 or enemy.hp <= 0:
			_rammed.erase(enemy)
	var p = game.player
	if build.level("no_fixed_address") < 3 or p.velocity.length() < RAM_SPEED:
		return
	for enemy: Enemy in game.enemies.duplicate():
		if enemy.hp <= 0 or not enemy.is_fodder or _rammed.has(enemy) or _budget <= 0:
			continue
		if center(enemy).distance_to(p.chest()) <= RAM_REACH + enemy.marker_height * 0.3:
			_rammed[enemy] = RAM_REST
			game.fx.audio.spatial("blast", center(enemy), -16, &"Weapons", 1.5)
			_deal(enemy, RAM_DAMAGE, p.velocity.normalized(), 0, true)

func _heal_over_time(dt: float) -> void:
	var p = game.player
	if build.level("adrenaline") < 2 or momentum.value < 0.95 or p.health <= 0 or p.health >= p.max_health \
			or _nearest_distance() > Momentum.ENGAGED:
		return
	_regen += REGEN * dt
	if _regen >= 1.0:
		_regen -= 1.0
		p.health += 1

func _fade_charges(dt: float) -> void:
	for enemy: Enemy in _charged.keys():
		_charged[enemy] -= dt
		if _charged[enemy] <= 0.0 or enemy.hp <= 0:
			_charged.erase(enemy)

# Something died to the player. depth counts the steps since their own action.
func _destroyed(enemy: Enemy, depth: int) -> void:
	_charged.erase(enemy)
	if _burning.has(enemy):
		_burning.erase(enemy)
		if build.level("heating_bill") > 2:
			for other in nearest(center(enemy), 9.0, 3, [enemy]):
				_burning[other] = BURN_TIME
	if build.has("clean_getaway"):
		game.player.restore_dash()
		game.player.add_hover_charge(0.08)
	if build.level("air_miles") > 2 and air_time > 0.3 and game.player.health > 0:
		game.player.health = mini(game.player.max_health, game.player.health + AIR_HEAL)
	if build.level("dead_air") > 2 and game.player.hovering:
		game.player.add_hover_charge(0.35)
	if build.has("chain_reaction") and depth < MAX_DEPTH:
		var pull := build.level("chain_reaction") > 2
		if pull:
			for other in nearest(center(enemy), 11.0, 6, [enemy]):
				other.drag(center(enemy) - center(other), DEATH_PULL)
		# A short fuse lets a chain travel instead of landing all at once.
		_fuse(center(enemy), build.pick("chain_reaction", [6.5, 7.5]), build.pick("chain_reaction", [70, 105]), depth + 1, 0.22 if pull else 0.09)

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
		var said := landlord.spoken
		landlord.tick(dt, game.director.telegraphing() > 0)
		if landlord.spoken != said:
			game.fx.audio.speak(landlord.line, landlord.mood)
	if _boss_down:
		_boss_down = false
		game.wave_spawner.dismiss(game.fx)
		# Everything these were tracking has just been removed.
		_clear_effects()
		game.projectiles.clear()
		game.hazards.clear()
	if state != State.FIGHTING:
		return
	if game.player.health <= 30 and not _low_said:
		_low_said = true
		landlord.say("low")
	elif game.player.health > 60:
		_low_said = false
	_advance_endings(dt)

# Every upgrade owed is offered before the results, even after a quick clear.
func _advance_endings(dt: float) -> void:
	if _offer_left > 0.0:
		_offer_left -= dt
		if _offer_left <= 0.0:
			_open_offer()
	elif _outro > 0.0:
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

# How much stronger the build has made everything that is not a shot.
func effect_power() -> float:
	return 1.0 + EFFECT_GROWTH * maxi(0, build.pieces() - 1) if game.hunting else 1.0

func shock_with(enemy: Enemy, amount: float, from: Vector3) -> void:
	strike(enemy, amount * effect_power(), from)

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
		_fuse(at, radius, amount * 0.5 * effect_power(), depth, 0.4, true)
	amount *= 1.0 + momentum.damage_bonus()
	if not echo:
		amount *= effect_power()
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
		if game.coop.active:
			# Down, not out. The run ends when everyone is.
			whip = false
			return
		landlord.say("death", true)
		_finish(State.LOST)

# Nobody in the group is left standing.
func evict() -> void:
	if not finished():
		landlord.say("death", true)
		_finish(State.LOST)

# The code that brings this run back.
func code() -> String:
	return RunSeed.code(game.run_seed, game.run_pool)

# --- Results -------------------------------------------------------------

func core_ratio() -> float:
	return float(core_hits) / shots_hit if shots_hit else 0.0

# Practice aids make a run easier and a typed seed can be learned, so neither
# counts towards a record.
func assisted() -> bool:
	if game.coop.active:
		return _tampered
	return _tampered or game.chosen_code != "" or game.menu.immortal or game.menu.unlimited or game.menu.unlimited_hover

func _finish(result: State) -> void:
	state = result
	if result == State.WON:
		if game.hunting:
			earn("transfers")
		var tier: int = game.active_difficulty.tier
		if game.automated or assisted() or game.coop.active:
			record = {"rank": Progression.rank_for(elapsed, damage_taken, core_ratio(), chains,
				progression.par_time, progression.damage_limit, progression.chain_goal)}
		else:
			record = progression.record_run_clear(tier, elapsed, damage_taken, core_ratio(), chains)
	game.fx.audio.rest()
	game.screen.results(self)
	var last_word := landlord.last_word()
	if last_word != "":
		game.fx.audio.speak(last_word, landlord.mood)
	game.update_mouse()
