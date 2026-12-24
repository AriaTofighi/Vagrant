extends RefCounted

# One run, from the first upgrade to the results. Everything
# that affects play advances on the fixed step, and choices arrive through
# Command, so a recorded run replays exactly.
const Build = preload("res://run/build.gd")
const Contract = preload("res://run/contract.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
const Landlord = preload("res://run/landlord.gd")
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

# Let the clear land before the choice covers the screen.
const OFFER_DELAY := 1.3
const OUTRO := 2.2
const CHAIN_WINDOW := 2.5
# Share of the magazine a trick loads, by chain length.
const TRICK_ROUNDS: Array[float] = [0.30, 0.45, 0.60]
# The save before this one is from when a run had two Spaces, so only its open
# tiers carry over.
const SAVE := "user://hunt-v3.dat"
const EARLIER := "user://hunt-v2.dat"
# What the best rank asks for.
const PAR_TIME := 1500.0
const DAMAGE_LIMIT := 700.0
const CHAIN_GOAL := 25.0
# Pieces of scrap from a machine. Each mends one health.
const SMALL_SCRAP := 1
const WEAVER_SCRAP := 3
# Keep an escape route for a hurt player who clears the enemies closest to them.
const RECOVERY_RANGE := 10.0
const RECOVERY_SCRAP := 2
const LARGE_SCRAP := 6
const AGENT_SCRAP := 18
const SPACES := 5
const AGENT_HEAL := 40
# A breather after each wave.
const STAGE_HEAL := 15
const STAGE_DELAY := 0.8
# What clearing each wave of a Space pays.
const STAGE_POOLS: Array[Build.Pool] = [Build.Pool.ANY, Build.Pool.GUN_ONLY, Build.Pool.ANY]
# Blasts, shocks and fires grow by this share with each piece in the build, so
# they keep up with machines that get tougher.
const EFFECT_GROWTH := 0.03
const CACHE_HEAL := 60
const CLOSE_RANGE := 12.0
const FEAT_DODGES := 8
const FEAT_CLOSE := 5
const FEAT_CORES := 12
const FEAT_KILLS := 5
const FEAT_KILL_TIME := 2.0
const DASH_TIME := 0.18
const DEATH_PULL := 40.0
const MIN_AIR_TIME := 0.2
# Effects set each other off, up to this many steps from the player's own
# action, and within a budget of strikes per tick.
const MAX_DEPTH := 4
const STRIKES_PER_TICK := 40
# Gun upgrades.
const HEAT_TIME := 2.0
const HEAT_GRACE := 0.30
# One shot in this many of a magazine gets Whiplash.
const WHIP_SHARE := 8.0
# Damage alone can replace this share of the charge spent during a hover.
const HOVER_REFUND_SHARE := 0.60
const BARREL_KICK := 13.0
const CLOSE_KILL := 8.0
const BURN_TIME := 3.0
const BURN_GAP := 0.5
const FIRE := Color("ff8b3d")
const LINK_TIME := 4.0
const LINK_REACH := 30.0
const MAX_LINKED := 4
const FEE_TIME := 3.0
const MAX_FEES := 10
const POOL_TIME := 2.5
const POOL_GAP := 0.25
const POOL_RADIUS := 4.5
const LAUNCH_REACH := 7.0
# Scrap from a machine destroyed by hand.
const HAND_SCRAP := 2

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
var healed := 0
var healed_left := 0.0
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
var _dodge_count := 0
var _close_kills := 0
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
var _free_left := 0.0
var _strafe_left := 0.0
var _air_left := 0.0
var _heal_left := 0.0
var _whip_first := false
var _dart_count := 0
var _cooldowns: Dictionary[String, float] = {}
var _getaway_ready := false
# Shots boosted by a dash or grapple.
var whip := false
var whip_shots := 0
var _last_call := false
var _hover_refund := 0.0
var air_time := 0.0
var hot_rounds := 0
var _hot_kind := 0
var _dash_left := 0.0
var _budget := STRIKES_PER_TICK
var _charged: Dictionary[Enemy, float] = {}
var _blasts: Array[Blast] = []
# How far Runaway Fire has climbed, from 0 to 1.
var heat := 0.0
# Counts down from each shot, so the gap between two does not read as a pause.
var _shooting := 0.0
var _heat_grace := 0.0
var _core_run := 0
var _marks: Dictionary[Enemy, int] = {}
var _burning: Dictionary[Enemy, float] = {}
var _links: Dictionary[Enemy, float] = {}
# Darts in each enemy, and the time until they drop out.
# The machine a grapple strike is landing on right now.
var _by_hand: Enemy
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
# Both flags block records. Only a difficulty override is allowed for imitation.
var difficulty_override := false
var developer_changed := false
var _outro := -1.0
# The Agent has fallen, so the field clears on the next step.
var _boss_down := false
var _low_said := false
var _rng := RandomNumberGenerator.new()

func _init(world) -> void:
	game = world
	game.add_child(shock)
	game.add_child(scrap)
	scrap.collected.connect(_mend)
	game.add_child(_arrival)
	progression = records(not game.automated)

# What has been cleared.
static func records(from_disk := true) -> Progression:
	var saved := Progression.new()
	saved.par_time = PAR_TIME
	saved.damage_limit = DAMAGE_LIMIT
	saved.chain_goal = CHAIN_GOAL
	saved.path = SAVE
	saved.earlier = EARLIER
	if from_disk:
		saved.load_data()
	return saved

func attach() -> void:
	_arrival.scan_started.connect(game.fx.audio.play_arrival.bind("assemble"))
	_arrival.materialized.connect(game.fx.audio.play_arrival.bind("materialize"))
	var waves = game.wave_spawner
	waves.enemy_spawned.connect(_enemy_spawned)
	waves.enemy_defeated.connect(_enemy_defeated)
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
	# Remember the override even if the switch changes partway through the run.
	difficulty_override = not game.automated and not game.coop.active and game.encounter_tier > progression.highest_unlocked_tier
	developer_changed = false
	build = Build.new()
	build.gun = game.weapon.kind
	build.locked = Unlocks.missing(game.run_pool)
	contracts.clear()
	contract = null
	met.clear()
	earned.clear()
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
	_dodge_count = 0
	_close_kills = 0
	_budget = STRIKES_PER_TICK
	_clear_effects()
	heat = 0.0
	_shooting = 0.0
	_heat_grace = 0.0
	_core_run = 0
	_offer_left = -1.0
	_owed.clear()
	space = 1
	_between = false
	_outro = -1.0
	_boss_down = false
	_low_said = false
	healed = 0
	healed_left = 0.0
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
	game.wave_spawner.space = 1
	_brief()
	game.wave_spawner.start(Arrival.COUNTDOWN_AT)
	_arrival.prepare(game.model, game.player.global_position, game.cam, game.arena)
	landlord.enabled = game.menu.taunts
	landlord.begin(last_killer)
	_open_offer()

func _clear_effects() -> void:
	_hover_refund = 0.0
	_cooldowns.clear()
	_slipstream = 0.0
	_free_left = 0.0
	_strafe_left = 0.0
	_air_left = 0.0
	_heal_left = 0.0
	air_time = 0.0
	_dart_count = 0
	whip = false
	whip_shots = 0
	hot_rounds = 0
	_whip_first = false
	_dash_left = 0.0
	_getaway_ready = false
	_charged.clear()
	_blasts.clear()
	_marks.clear()
	_burning.clear()
	_links.clear()
	_fees.clear()
	_pools.clear()

# Called before an enemy is freed, so nothing here can outlive it.
func forget(enemy: Enemy) -> void:
	for tracked: Dictionary in [_charged, _marks, _burning, _links, _fees]:
		tracked.erase(enemy)
	if boss == enemy:
		boss = null

func _apply() -> void:
	build.apply(game.motion, game.tune, game.weapon, game.player)
	# Developer tools can remove an upgrade during combat.
	for id: String in _cooldowns.keys():
		if not build.has(id):
			_cooldowns.erase(id)
	if not build.has("whiplash"):
		whip = false
		whip_shots = 0
	if not build.has("trick_shot"):
		hot_rounds = 0
	if not build.has("exit_plan"):
		game.player.exit_shield = 0
	if not build.has("kinetic_plating"):
		game.player.plating = 0
		game.player.plating_left = 0.0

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
	game.wave_spawner.start()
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
	developer_changed = true
	build.set_level(id, build.level(id) + change)
	_apply()

func dev_clear() -> void:
	developer_changed = true
	for id: String in build.upgrades.duplicate():
		build.set_level(id, 0)
	_apply()

func dev(action: String) -> void:
	if state != State.FIGHTING:
		return
	developer_changed = true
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

func _salvage(amount: int) -> Array[String]:
	return Build.draw(build.salvage_pool(), amount, _rng)

func _enemy_spawned(enemy: Enemy) -> void:
	if enemy.agent:
		if space == SPACES:
			# Beating the Landlord is the reward.
			boss = enemy
		elif game.coop.guest():
			pass # The host said what it carries.
		elif contract == null:
			enemy.cargo = _salvage(1)[0]
		elif not contract.salvage.is_empty():
			enemy.cargo = contract.salvage[0]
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
	if enemy.struck_by == 0:
		kills += 1
		_count_kill(enemy)
		game.player.hook.refund(game.tune.hook_kill_refund)
		# Paid in scrap, which has to reach the player first.
		var bits := LARGE_SCRAP
		if enemy.agent:
			bits = AGENT_SCRAP
		elif enemy.is_fodder:
			bits = SMALL_SCRAP
		elif enemy.archetype == "WEAVER":
			bits = WEAVER_SCRAP
		var at := center(enemy)
		var p: Walker = game.player
		if p.health > 0 and p.health < p.max_health * 0.4 and p.chest().distance_to(at) <= RECOVERY_RANGE:
			bits += RECOVERY_SCRAP
		if enemy == _by_hand:
			bits += HAND_SCRAP
		scrap.throw(at, bits)
	if enemy.cargo != "":
		take(enemy.cargo)
		landlord.say("salvage")
	if not enemy.agent:
		return
	if enemy == boss:
		boss = null
	_agent_down(enemy)

func _mend(worth: int) -> void:
	var p = game.player
	if p.health <= 0:
		return
	var before: int = p.health
	p.health = mini(p.max_health, p.health + worth)
	if p.health > before:
		healed = (healed if healed_left > 0.0 else 0) + p.health - before
		healed_left = 1.2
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

func _ready_for(id: String) -> bool:
	return build.has(id) and not _cooldowns.has(id)

func _recharge(id: String) -> void:
	_cooldowns[id] = build.stat(id, "cooldown")

# Fraction still to recharge, for the icon in the HUD.
func upgrade_recharge(id: String) -> float:
	if _cooldowns.has(id):
		return minf(1.0, _cooldowns[id] / build.stat(id, "cooldown"))
	return 0.0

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
	if is_zero_approx(_slipstream) and build.level("slipstream") == 3:
		_free_left = 0.5
	_slipstream = build.stat("slipstream", "duration")

func near_miss() -> void:
	_dodge_count += 1
	if _dodge_count == FEAT_DODGES:
		earn("sonic_boom")
	_plate()
	_boost()
	if _ready_for("trick_shot"):
		var gained: int = game.weapon.load_rounds(build.percent("trick_shot", "reload_pct"))
		if gained > 0:
			hot_rounds += gained
			_hot_kind = game.weapon.kind
			_recharge("trick_shot")

func _slipstream_bonus() -> float:
	return build.percent("slipstream", "rate_pct") if not is_zero_approx(_slipstream) and build.has("slipstream") else 0.0

func before_move() -> void:
	var rapid := build.percent("rapid_fire", "rate_pct") if build.has("rapid_fire") else 0.0
	game.weapon.haste = 1.0 + rapid + _slipstream_bonus() + heat
	game.weapon.free = _free_left > 0.0 and build.level("slipstream") == 3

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

# All hits share one allowance, including split volleys and simultaneous darts.
func claim_hover(amount: float) -> float:
	var paid := minf(amount, _hover_refund)
	_hover_refund -= paid
	return paid

func after_move(dt: float) -> void:
	var p = game.player
	if p.hovering:
		_hover_refund = minf(game.motion.hover_damage_cap, _hover_refund + game.motion.hover_drain_rate * dt * HOVER_REFUND_SHARE)
	else:
		_hover_refund = 0.0
	if game.wave_spawner.preparation_left <= 0.0:
		elapsed += dt
	healed_left = maxf(0.0, healed_left - dt)
	for id: String in _cooldowns.keys():
		_cooldowns[id] -= dt
		if _cooldowns[id] < 0.000001:
			_cooldowns.erase(id)
	_free_left = maxf(0.0, _free_left - dt)
	_heal_left = maxf(0.0, _heal_left - dt)
	# Count lateral movement relative to the sight, including diagonal strafing.
	_strafe_left = 0.25 if absf(p.velocity.dot(game.cam.aim.x)) >= 2.0 else maxf(0.0, _strafe_left - dt)
	_slipstream = maxf(0.0, _slipstream - dt)
	notice_left = maxf(0.0, notice_left - dt)
	rounds_left = maxf(0.0, rounds_left - dt)
	_chain_left = maxf(0.0, _chain_left - dt)
	if _chain_left == 0.0:
		chain = 0
		_trick = ""
	# Only damage to Kinetic Plating can trigger its blast.
	if p.plating_left > 0.0:
		if p.plating == 0:
			p.plating_left = 0.0
			if build.level("kinetic_plating") > 2:
				_fuse(p.chest(), 9.0, 180.0, 0, 0.0)
		else:
			p.plating_left = maxf(0.0, p.plating_left - dt)
			if p.plating_left == 0.0:
				p.plating = 0
	_check_trick()
	_check_feats(dt)
	var grapple: bool = p.hook.struck != null or p.hook.timed_release or p.hook.released
	if grapple:
		_boost()
	var landed: bool = p.landing_speed > 0.0 and air_time >= MIN_AIR_TIME
	air_time = 0.0 if p.is_on_floor() else air_time + dt
	_air_left = 0.4 if air_time > 0.0 else maxf(0.0, _air_left - dt)
	_budget = STRIKES_PER_TICK
	_run_blasts(dt)
	_fade_charges(dt)
	_run_gun_effects(dt)
	if build.level("second_wind") > 2 and p.dash_started and not p.dash_grounded:
		game.weapon.load_rounds(build.percent("second_wind", "reload_pct"))
	if p.dash_started and p.dash_grounded:
		_getaway_ready = build.has("clean_getaway")
	if p.dash_started and _ready_for("backdraft"):
		_recharge("backdraft")
		blast(p.chest() - p.dash_direction * 1.5, build.stat("backdraft", "radius"), build.stat("backdraft", "damage"))
		if build.level("backdraft") > 2:
			_dash_left = DASH_TIME
	elif _dash_left > 0.0:
		_dash_left -= dt
		if _dash_left <= 0.0:
			blast(p.chest(), 8.5, 120.0)
	if landed and _ready_for("hard_landing"):
		var radius := build.stat("hard_landing", "radius")
		# Save the pulse when crossing empty ground.
		if game.projectiles.clear_near(p.chest(), radius) or _nearest_distance() <= radius:
			_recharge("hard_landing")
			blast(p.chest(), radius, build.stat("hard_landing", "damage"))
	if _ready_for("sonic_boom") and p.health > 0 and game.wave_spawner.preparation_left <= 0.0:
		_check_boom()
	if p.jump_number == Walker.Jump.WALL or p.hook.struck:
		_rebound()
	if (p.dash_started or grapple) and _ready_for("whiplash"):
		whip_shots = maxi(1, ceili(game.weapon.capacity / (WHIP_SHARE * game.weapon.cost)))
		_whip_first = true
		_recharge("whiplash")
	whip = build.has("whiplash") and whip_shots > 0
	if p.slide_started:
		_plate()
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
	if center(enemy).distance_to(game.player.chest()) <= CLOSE_RANGE:
		_close_kills += 1
		if _close_kills == FEAT_CLOSE:
			earn("wall_tax")
	_kill_times.append(_feat_clock)
	if _kill_times.size() > FEAT_KILLS:
		_kill_times.pop_front()
	if _kill_times.size() == FEAT_KILLS and _feat_clock - _kill_times[0] <= FEAT_KILL_TIME:
		earn("aftershock")

func _check_feats(dt: float) -> void:
	var p = game.player
	_feat_clock += dt
	if p.health * 2 < p.max_health:
		_unhurt = false

# Slingshots, wall skims and dive slides load the gun in your hands.
func _check_trick() -> void:
	var p = game.player
	if not p.tech_triggered():
		return
	var trick := "skim" if p.skim_gain > 0.0 else ("strike" if p.hook.struck else ("sling" if p.hook.timed_release else "dive"))
	# Repeating one trick still pays, but only a different one extends the chain.
	if trick != _trick:
		chain += 1
		if chain == 2:
			chains += 1
		best_chain = maxi(best_chain, chain)
	_trick = trick
	_chain_left = CHAIN_WINDOW
	var share := TRICK_ROUNDS[clampi(chain - 1, 0, TRICK_ROUNDS.size() - 1)] + build.percent("loose_rounds", "reload_pct") * build.count("loose_rounds")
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
	var amount: float = game.tune.reel_damage * effect_power()
	if enemy.is_fodder:
		# Nothing small survives it.
		amount = maxf(amount, enemy.maximum * 2.0)
	else:
		enemy.crack()
	_by_hand = enemy
	_deal(enemy, amount, push, 0, true)
	_by_hand = null

func in_close_combat() -> bool:
	return build.has("wall_tax") and _nearest_distance() <= CLOSE_RANGE

# Shot bonuses add to base damage. Gun forms and core hits still scale the total.
func before_shot() -> void:
	var p = game.player
	var amount := 1.0 + (build.percent("high_caliber", "damage_pct") if build.has("high_caliber") else 0.0)
	if build.has("opening_salvo") and game.weapon.ammo * 4 > game.weapon.capacity * 3:
		amount += build.percent("opening_salvo", "damage_pct")
	if build.has("no_fixed_address") and _strafe_left > 0.0:
		amount += build.percent("no_fixed_address", "damage_pct")
	if in_close_combat():
		amount += build.percent("wall_tax", "damage_pct")
	if build.has("air_miles") and _air_left > 0.0:
		amount += build.percent("air_miles", "damage_pct")
	if build.has("dead_air") and p.hovering:
		amount += build.percent("dead_air", "damage_pct")
	_last_call = build.has("last_call") and game.weapon.ammo * 4 <= game.weapon.capacity
	if _last_call:
		amount += build.percent("last_call", "damage_pct")
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		amount += build.percent("trick_shot", "damage_pct")
	if whip:
		amount += build.percent("whiplash", "damage_pct")
	var gun: Weapon = game.weapon
	gun.damage_scale = amount * gun.power
	var stretch: float = build.percent("air_rights", "range_pct") if build.has("air_rights") and not p.is_on_floor() else 0.0
	if build.has("full_choke"):
		stretch += build.percent("full_choke", "range_pct")
	gun.reach = 1.0 + stretch
	gun.choke = 1.0 / gun.reach

# Every shot, including a miss, uses up what was loaded into it.
func shot_fired(shot: Weapon.Shot = null) -> void:
	if shot:
		shot.weak_multiplier *= 1.0 + (build.percent("dead_center", "damage_pct") if build.has("dead_center") else 0.0)
		shot.turn_scale = 1.0 + (build.percent("guidance", "turn_pct") if build.has("guidance") else 0.0)
		shot.blast_scale = 1.0 + (build.percent("wide_load", "radius_pct") if build.has("wide_load") else 0.0)
		shot.last_call = _last_call
		shot.hot = hot_rounds > 0 and _hot_kind == game.weapon.kind
		shot.explosive = (whip and _whip_first and build.level("whiplash") > 2) \
			or (build.level("last_call") > 2 and game.weapon.ammo == 0)
	_whip_first = false
	whip_shots = maxi(0, whip_shots - 1)
	whip = whip_shots > 0
	if _hot_kind == game.weapon.kind:
		hot_rounds = maxi(0, hot_rounds - 1)
	if not shot:
		return
	_shooting = 0.25
	if shot.kind == Weapon.Kind.LOCATOR and build.has("knock_knock"):
		_dart_count += 1
		if _dart_count >= int(build.stat("knock_knock", "interval")):
			_dart_count = 0
			_knock(shot)
	var p = game.player
	if shot.form == Weapon.Form.DOUBLE and not p.is_on_floor():
		p.velocity -= shot.heading * BARREL_KICK

# A Carbine round reached a surface.
func bullet_missed(shot: Weapon.Shot) -> void:
	if not build.has("return_address") or shot.kind != Weapon.Kind.CARBINE or not shot.hits.is_empty() or shot.follow_up:
		return
	var wall := shot.impacts[0]
	var from := wall.point + wall.normal * 0.2
	for enemy in nearest(from, 18.0, 1, []):
		strike(enemy, game.tune.damage * shot.scale * build.percent("return_address", "damage_pct"), from)

# What the next shot carries, for the HUD.
func loaded() -> String:
	var parts: Array[String] = []
	if whip:
		parts.append(Build.title("whiplash"))
	if hot_rounds > 0 and _hot_kind == game.weapon.kind:
		parts.append(Build.title("trick_shot") + " ×%d" % hot_rounds)
	if heat > 0.05 or _slipstream_bonus() > 0.0:
		parts.append("Fire rate ×%.1f" % game.weapon.haste)
	if in_close_combat():
		parts.append(Build.title("wall_tax"))
	if build.has("air_miles") and _air_left > 0.0:
		parts.append(Build.title("air_miles"))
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
	# One pull of the trigger counts once, however many times it lands.
	if not shot.follow_up:
		shots_hit += 1
	if core and not shot.follow_up:
		core_hits += 1
		if core_hits == FEAT_CORES:
			earn("static_charge")
		_pay_back(shot)
	for enemy in struck:
		var victim: Target = enemy
		var dealt := shot.hits[victim]
		var from := center(enemy)
		if _charged.has(enemy):
			_charged.erase(enemy)
			game.fx.burst(from, Vector3.UP, Kit.GOLD, 8, true)
			strike(enemy, dealt.raw * build.percent("static_charge", "damage_pct"), game.player.chest(), 1, false)
		if dealt.weak and _ready_for("live_wire"):
			_wire(enemy, struck)
		_gun_hit(enemy, dealt, shot, struck)
		if dealt.lethal:
			_destroyed(enemy, 0)
		if build.has("bank_shot"):
			var seen := struck.duplicate()
			var at := from
			for bounce in int(build.stat("bank_shot", "bounces")):
				var next := nearest(at, build.stat("bank_shot", "radius"), 1, seen)
				if next.is_empty():
					break
				strike(next[0], dealt.raw * build.percent("bank_shot", "damage_pct"), at)
				seen.append(next[0])
				at = center(next[0])
			if build.level("bank_shot") > 2 and seen.size() > struck.size():
				strike(enemy, dealt.raw * build.percent("bank_shot", "damage_pct"), at)
		if build.has("split_round"):
			var forward: Vector3 = -game.cam.aim.z
			var hit := nearest(from, 18.0, int(build.stat("split_round", "fragments")), struck, forward)
			var skip := struck + hit
			for other in hit:
				strike(other, dealt.raw * build.percent("split_round", "damage_pct"), from)
				if other.hp <= 0 and build.level("split_round") > 2:
					for next in nearest(center(other), 18.0, int(build.stat("split_round", "fragments")), skip):
						strike(next, dealt.raw * build.percent("split_round", "damage_pct"), center(other))
						skip.append(next)
		if dealt.lethal and shot.hot and build.level("trick_shot") > 2:
			hot_rounds += game.weapon.load_rounds(build.percent("trick_shot", "reload_pct"))
			_hot_kind = game.weapon.kind
	if shot.explosive and not shot.follow_up:
		_fuse(center(struck[0]), 6.5, 85.0, 0, 0.0)

# --- Gun upgrades --------------------------------------------------------

func _pay_back(shot: Weapon.Shot) -> void:
	if not build.has("paid_in_full") or shot.kind != Weapon.Kind.CARBINE:
		return
	var gun: Weapon = game.weapon
	# Use the ammo state at launch. A trick may have reloaded the gun in flight.
	if not shot.last_call:
		_core_run += 1
		if _core_run % int(build.stat("paid_in_full", "hits")) == 0:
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
				# Keep excess hits so Rail Order benefits from every level.
				var every := int(build.stat("marked", "hits"))
				_marks[enemy] = _marks.get(enemy, 0) + (3 if shot.form == Weapon.Form.RAIL else 1)
				if _marks[enemy] >= every:
					_marks[enemy] -= every
					_fuse(from, 5.5, build.stat("marked", "damage"), 1, 0.05)
		Weapon.Kind.SHOTGUN:
			if build.has("heating_bill") and not dealt.lethal:
				_burning[enemy] = BURN_TIME
			if build.has("personal_space") and dealt.lethal and from.distance_to(game.player.chest()) <= CLOSE_KILL + enemy.marker_height * 0.3:
				game.weapon.refund(int(build.stat("personal_space", "shells")))
		Weapon.Kind.LOCATOR:
			_dart_hit(enemy, dealt, shot, struck)

func _dart_hit(enemy: Enemy, dealt: Weapon.Damage, shot: Weapon.Shot, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	if build.has("late_fees") and not dealt.lethal:
		var owed: Vector2 = _fees.get(enemy, Vector2.ZERO)
		_fees[enemy] = Vector2(minf(owed.x + 1.0, MAX_FEES), FEE_TIME)
		if owed.x > 0.0 and _budget > 0:
			_deal(enemy, dealt.raw * owed.x * build.percent("late_fees", "damage_pct"), shot.heading, 1, false)
	if shot.form == Weapon.Form.PARTY_LINE:
		var others := _links.keys().filter(func(other: Enemy) -> bool:
			return other != enemy and other.hp > 0 and center(other).distance_to(from) <= LINK_REACH)
		for other: Enemy in others.slice(0, MAX_LINKED):
			strike(other, dealt.raw * build.percent("party_line", "damage_pct"), from)
		if not dealt.lethal and enemy.hp > 0:
			_links[enemy] = LINK_TIME
	if build.has("forwarding") and dealt.lethal:
		var next := nearest(from, 40.0, int(build.stat("forwarding", "darts")), struck)
		for i in next.size():
			game.rounds.fork(shot, from, from.direction_to(center(next[i])), i + 1)

# A Blaster orb went off, on something or in the open.
func orb_burst(shot: Weapon.Shot, at: Vector3) -> void:
	var p = game.player
	if shot.form == Weapon.Form.BREAK_CLAUSE:
		for i in 4:
			var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 0.5) / 4.0)
			_fuse(at + out * 4.0 + Vector3.UP * 0.5, 4.5, build.stat("break_clause", "damage"), 1, 0.16 + 0.05 * i)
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
			p.velocity += push * build.stat("raise_the_roof", "impulse") * (1.0 - 0.4 * away.length() / LAUNCH_REACH)

func _knock(source: Weapon.Shot) -> void:
	var from: Vector3 = game.player.chest()
	var amount := int(build.stat("knock_knock", "darts"))
	var near := nearest(from, 40.0, amount, [])
	for i in amount if not near.is_empty() else 0:
		game.rounds.fork(source, from, from.direction_to(center(near[i % near.size()])), i)

func _run_gun_effects(dt: float) -> void:
	_shooting = maxf(0.0, _shooting - dt)
	if game.weapon.form == Weapon.Form.RUNAWAY and not game.weapon.reloading:
		# Keep the current rate while reversing, but only build it while moving horizontally.
		if _shooting > 0.0 and game.player.velocity.slide(Vector3.UP).length_squared() >= 4.0:
			_heat_grace = HEAT_GRACE
			heat = move_toward(heat, build.percent("runaway_fire", "rate_pct"), dt / HEAT_TIME)
		elif _shooting > 0.0 and _heat_grace > 0.0:
			_heat_grace = maxf(0.0, _heat_grace - dt)
		else:
			_heat_grace = 0.0
			heat = move_toward(heat, 0.0, dt / HEAT_TIME)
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
					_deal(enemy, effect_power() * build.stat("afterglow", "damage") * POOL_GAP, Vector3.ZERO, 1, false)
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
			_deal(enemy, effect_power() * build.stat("heating_bill", "damage"), Vector3.ZERO, 1, false)

# --- Upgrade triggers ----------------------------------------------------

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

func _rebound() -> void:
	if not _ready_for("rebound") or game.player.health <= 0:
		return
	var from: Vector3 = game.player.chest()
	var shocked := nearest(from, 18.0, 3, [])
	if shocked.is_empty():
		return
	_recharge("rebound")
	var skip := shocked.duplicate()
	var damage := build.stat("rebound", "damage")
	for enemy in shocked:
		shock_with(enemy, damage, from)
		if build.level("rebound") > 2:
			for next in nearest(center(enemy), 18.0, 1, skip):
				shock_with(next, damage, center(enemy))
				skip.append(next)

func _wire(enemy: Enemy, struck: Array[Enemy]) -> void:
	var from := center(enemy)
	var others := nearest(from, 14.0, 2, struck)
	if others.is_empty() and build.level("live_wire") < 3:
		return
	_recharge("live_wire")
	for other in others:
		shock_with(other, build.stat("live_wire", "damage"), from)
	if build.level("live_wire") == 3:
		_fuse(from, 6.0, 65.0, 0, 0.0)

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
		game.player.add_hover_charge(build.percent("clean_getaway", "hover_pct"))
		if _getaway_ready:
			game.player.ground_dash_cooldown = maxf(0.0, game.player.ground_dash_cooldown - build.stat("clean_getaway", "refund_seconds"))
			_getaway_ready = false
	if build.level("air_miles") > 2 and air_time > 0.0 and game.player.health > 0 and is_zero_approx(_heal_left):
		_heal_left = 1.0
		game.player.health = mini(game.player.max_health, game.player.health + int(build.stat("air_miles", "health")))
	if build.level("dead_air") > 2 and game.player.hovering:
		game.player.add_hover_charge(build.percent("dead_air", "hover_pct"))
	if build.has("chain_reaction") and depth < MAX_DEPTH:
		var pull := build.level("chain_reaction") > 2
		if pull:
			for other in nearest(center(enemy), 11.0, 6, [enemy]):
				other.drag(center(enemy) - center(other), DEATH_PULL)
		# A short fuse lets a chain travel instead of landing all at once.
		_fuse(center(enemy), build.stat("chain_reaction", "radius"), build.stat("chain_reaction", "damage"), depth + 1, 0.22 if pull else 0.09)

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
	return 1.0 + EFFECT_GROWTH * maxi(0, build.pieces() - 1)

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
		_charged[enemy] = build.stat("static_charge", "duration")

# A round blast from the player. Damage falls to half at the edge.
func blast(at: Vector3, radius: float, amount: float, depth := 0, echo := false) -> void:
	if build.has("aftershock") and not echo:
		_fuse(at, radius, amount * build.percent("aftershock", "damage_pct") * effect_power(), depth, 0.4, true)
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
	var p: Walker = game.player
	# Amount is the health lost after shields and damage reduction. Only a
	# surviving hit that crosses the threshold can arm the emergency shield.
	var threshold := p.max_health * build.percent("exit_plan", "threshold_pct")
	if state == State.FIGHTING and _ready_for("exit_plan") \
			and p.health > 0 and p.health < threshold and p.health + amount >= threshold:
		p.exit_shield = int(build.stat("exit_plan", "shield"))
		_recharge("exit_plan")
		if build.level("exit_plan") == 3:
			p.ground_dash_cooldown = 0.0
			p.restore_dash()
		game.fx.audio.play("anchor", -14, &"Movement", 0.8)
	if state == State.FIGHTING and p.health > 0:
		_rebound()
	if p.health <= 0 and state == State.FIGHTING:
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
		return developer_changed
	return developer_changed or difficulty_override or game.chosen_code != "" or practice_aids()

func practice_aids() -> bool:
	return game.menu.immortal or game.menu.unlimited or game.menu.unlimited_hover

func _finish(result: State) -> void:
	state = result
	if result == State.WON:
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
