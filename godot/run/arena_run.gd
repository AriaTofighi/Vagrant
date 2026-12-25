extends "res://run/combat.gd"

# One run, from the first Space to the results: its levels, its choices, its
# contracts and its records. What the build does in a fight is in combat.gd.
# Everything that affects play advances on the fixed step, and choices arrive
# through Command, so a recorded run replays exactly.
#
# Levels never interrupt a fight. What they give waits until a wave or a Space
# is clear, and then comes one choice at a time.
const Contract = preload("res://run/contract.gd")
const Unlocks = preload("res://run/unlocks.gd")
const RunSeed = preload("res://run/run_seed.gd")
const Narrator = preload("res://run/narrator.gd")
const Arrival = preload("res://art/arrival.gd")
const Cache = preload("res://combat/cache.gd")
const Progression = preload("res://tuning/progression.gd")
enum State { CHOOSING, FIGHTING, WON, LOST }

# Let the clear land before the choice covers the screen.
const OUTRO := 2.2
const STAGE_DELAY := 0.8
# The save before this one is from when a run had two Spaces, so only its open
# tiers carry over.
const SAVE := "user://hunt-v3.dat"
const EARLIER := "user://hunt-v2.dat"
# What the best rank asks for.
const PAR_TIME := 1800.0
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
# Scrap from a machine destroyed by hand.
const HAND_SCRAP := 2
# How many Spaces a run has.
var last_space := Levels.route().size()
const AGENT_HEAL := 40
# A breather after each wave.
const STAGE_HEAL := 20
const CACHE_HEAL := 60
const FEAT_DODGES := 8
const FEAT_CLOSE := 5
const FEAT_CORES := 12
const FEAT_KILLS := 5
const FEAT_KILL_TIME := 2.0
const LEVEL_SHOWN := 1.8

var state := State.CHOOSING
var narrator := Narrator.new()
var _arrival := Arrival.new()
var progression := Progression.new()
var offer: Array[String] = []
# The evolution screen is open.
var evolving := false
# Points on top of the ones levels give, from the Dev page.
var spare_points := 0
# On offer for the next Space, and the one that was signed.
var contracts: Array = []
var contract: Contract
# Unlocked by this run, for the results.
var earned: Array[String] = []
var elapsed := 0.0
var damage_taken := 0
# The same, by who or what did it.
var hurt_by: Dictionary[String, int] = {}
var kills := 0
var killer := ""
var last_killer := ""
var record := {}
# Short-lived messages for the HUD.
var notice := ""
var notice_detail := ""
var notice_left := 0.0
var level_left := 0.0
var boss: Enemy
var space := 1
# Both flags block records. Only a difficulty override is allowed for imitation.
var difficulty_override := false
var developer_changed := false
var _dodge_count := 0
var _close_kills := 0
var _kill_times: Array[float] = []
var _feat_clock := 0.0
var _unhurt := true
var _offer_left := -1.0
# The player closed the evolution screen with points left. It opens again after
# the next wave.
var _kept_points := false
# The Space is clear. Its choices come next, then the one after it.
var _between := false
var _outro := -1.0
# The Agent has fallen, so the field clears on the next step.
var _boss_down := false
var _low_said := false
var _rng := RandomNumberGenerator.new()

func _init(world) -> void:
	super(world)
	game.add_child(_arrival)
	experience.rose.connect(_level_up)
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
	waves.caught.connect(narrator.say.bind("caught"))

func release() -> void:
	_arrival.clear()
	_arrival.queue_free()
	for part in _parts():
		part.release()
	Build.restore(game.motion, game.weapon, game.player)
	game.screen.close()
	game.sheet.hide()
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
	build.class_id = game.starting_class
	build.locked = Unlocks.missing(game.run_pool)
	_equip_class()
	experience.reset()
	ledger.clear()
	offer.clear()
	contracts.clear()
	contract = null
	earned.clear()
	_kill_times.clear()
	_feat_clock = 0.0
	_unhurt = true
	record = {}
	elapsed = 0.0
	damage_taken = 0
	hurt_by.clear()
	shots_hit = 0
	core_hits = 0
	chains = 0
	best_chain = 0
	kills = 0
	killer = ""
	notice_left = 0.0
	level_left = 0.0
	rounds_left = 0.0
	chain = 0
	boss = null
	_trick = ""
	_chain_left = 0.0
	_dodge_count = 0
	_close_kills = 0
	_budget = STRIKES_PER_TICK
	evolving = false
	spare_points = 0
	_kept_points = false
	_offer_left = -1.0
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
	var number: int = game.coop.my_number() if game.coop.active else 0
	_rng.seed = hash([game.run_seed, 4099]) if number == 0 else hash([game.run_seed, 4099, number])
	_luck.seed = hash([game.run_seed, 7717, number])
	game.weapon.haste = 1.0
	game.weapon.damage_scale = 1.0
	_apply()
	_clear_effects()
	# Refill after applying the build without changing the player's selection.
	game.weapon.reset(game.weapon.kind)
	game.wave_spawner.run_seed = game.run_seed
	game.wave_spawner.space = 1
	game.wave_spawner.earned = 0
	_brief()
	game.wave_spawner.start(Arrival.COUNTDOWN_AT)
	_arrival.prepare(game.model, game.player.global_position, game.cam, game.arena)
	narrator.enabled = game.menu.taunts
	narrator.begin()
	state = State.FIGHTING
	game.screen.close()
	game.update_mouse()

func forget(enemy: Enemy) -> void:
	super(enemy)
	if boss == enemy:
		boss = null

# The world stands still during a choice and on the results screen.
func halted() -> bool:
	return state != State.FIGHTING

func finished() -> bool:
	return state == State.WON or state == State.LOST

# --- Levels and choices --------------------------------------------------

func _level_up(_level: int) -> void:
	level_left = LEVEL_SHOWN
	game.fx.audio.play("equip", -9, &"Weapons", 1.5)

# Evolution points not spent yet.
func points() -> int:
	return Levels.points(experience.level) + spare_points - build.spent()

# The Oracle waits too, so an opening line lands in the fight.
func advance_halted(cmd: Command, dt := 0.0) -> void:
	if state == State.FIGHTING:
		# Someone else is choosing. Bring up what this player is owed meanwhile.
		_advance_endings(dt)
		return
	if state != State.CHOOSING or cmd.choice <= 0:
		return
	if not contracts.is_empty():
		if cmd.choice > contracts.size():
			return
		if game.coop.active:
			contracts.clear()
			game.screen.wait("Vote cast")
			game.coop.vote(cmd.choice - 1)
			return
		contract = contracts[cmd.choice - 1]
		contracts.clear()
		_resume()
	elif evolving:
		if cmd.choice > Build.Evolutions.SLOTS.size():
			_kept_points = true
		elif not evolve(Build.Evolutions.SLOTS[cmd.choice - 1]):
			return
		evolving = false
		_resume()
	elif cmd.choice <= offer.size():
		take(offer[cmd.choice - 1])
		offer.clear()
		experience.picks += 1
		_resume()

func _owe_offer(delay: float) -> void:
	_kept_points = false
	if _offer_left <= 0.0:
		_offer_left = delay

# Open the next choice this player is owed. Returns whether there was one.
func _open_offer() -> bool:
	_offer_left = -1.0
	experience.set_total(game.wave_spawner.earned)
	while experience.pending() > 0:
		var favour: String = experience.favours.pop_front() if not experience.favours.is_empty() else ""
		offer = build.offer(_rng, favour)
		if offer.is_empty():
			# The build has everything it can hold.
			experience.picks += 1
			continue
		game.screen.choose(offer, build, experience.pending())
		_choose()
		return true
	if points() > 0 and not _kept_points and build.can_evolve_any():
		evolving = true
		game.screen.evolve(build, points())
		_choose()
		return true
	return false

# Call this once the screen is open, or the mouse stays locked to the camera.
func _choose() -> void:
	state = State.CHOOSING
	game.fx.audio.rest()
	game.update_mouse()

func draw_contracts() -> Array:
	# Drawn apart from everything else, so earlier choices do not change them.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([game.run_seed, 6151, space + 1])
	return Contract.draw(rng, space + 1)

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
	else:
		hunt.agent_id = Contract.agent_of(space)
	# Nothing comes after the last Agent, so its contract pays at the door.
	if contract and space == last_space:
		_pay_contract()

# After a choice, show the next one owed, then the contracts, or fight on.
func _resume() -> void:
	if _open_offer():
		return
	if _between and game.coop.active:
		# The group moves on together.
		state = State.CHOOSING
		game.screen.wait("Space cleared")
		game.update_mouse()
		game.coop.arrive(space)
		return
	if _between and contract == null:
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
	evolving = false
	_offer_left = -1.0
	_boss_down = false
	state = State.FIGHTING
	_next_space()
	game.screen.close()
	game.update_mouse()

func _next_space() -> void:
	_between = false
	_boss_down = false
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
	narrator.enter(space)

func take(id: String) -> void:
	build.add(id)
	_changed()

func evolve(slot: String) -> bool:
	if points() <= 0 or not build.evolve(slot):
		return false
	_changed()
	game.fx.audio.play("release", -8, &"Weapons", 0.6)
	return true

# Apply the build. More health arrives filled.
func _changed() -> void:
	var health: int = game.player.max_health
	_apply()
	if game.player.health > 0:
		game.player.health = mini(game.player.max_health, game.player.health + maxi(0, game.player.max_health - health))
	if game.wave_spawner.preparation_left <= 0.0:
		game.fx.audio.play("equip", -10, &"Weapons", 1.18)

# --- Developer tools -----------------------------------------------------

func dev_level(id: String, change: int) -> void:
	developer_changed = true
	build.set_level(id, build.level(id) + change)
	_changed()

func dev_clear() -> void:
	developer_changed = true
	for id: String in build.upgrades.duplicate():
		build.set_level(id, 0)
	build.set_tiers([0, 0, 0, 0])
	spare_points = 0
	_clear_effects()
	_changed()

# Set the four evolution tiers, in the order of the slots.
func dev_tiers(to: Array) -> void:
	developer_changed = true
	build.set_tiers(to)
	spare_points = maxi(0, build.spent() - Levels.points(experience.level))
	_clear_effects()
	_changed()

# A build a real run could have at this level: random picks and points.
func dev_random() -> void:
	dev_clear()
	for i in experience.level - 1:
		var cards := build.offer(_luck)
		if not cards.is_empty():
			build.add(cards[_luck.randi_range(0, cards.size() - 1)])
	experience.picks = experience.level - 1
	for i in Levels.points(experience.level):
		var open: Array = Build.Evolutions.SLOTS.filter(func(slot: String) -> bool: return build.can_evolve(slot))
		build.evolve(open[_luck.randi_range(0, open.size() - 1)])
	_changed()

func dev(action: String) -> void:
	if state != State.FIGHTING:
		return
	developer_changed = true
	var p = game.player
	var hunt = game.wave_spawner
	match action:
		"offer":
			if experience.pending() == 0:
				experience.picks -= 1
			_owe_offer(0.01)
		"level":
			hunt.earned = maxi(hunt.earned, Levels.needed(mini(experience.level + 1, int(Levels.DATA.max_level))))
		"level10":
			hunt.earned = maxi(hunt.earned, Levels.needed(mini(experience.level + 10, int(Levels.DATA.max_level))))
		"choose":
			_owe_offer(0.01)
		"point":
			spare_points += 1
			_owe_offer(0.01)
		"random":
			dev_random()
		"refill":
			p.health = p.max_health
			p.hover_charge = 1.0
			p.restore_dash()
			exploit.refill()
			game.weapon.load_rounds(1.0)
		"group", "large", "agent":
			hunt.dev_send({"group": "SKITTERER", "large": "STRIDER", "agent": Contract.agent_of(space)}[action], {"group": 8, "large": 3, "agent": 1}[action])
		"kill", "clear":
			_arrival.clear()
			hunt.skip_overview()
			hunt.preparation_left = 0.0
			if action == "kill":
				hunt.skip_beat(game.fx)
			elif not _between and _outro < 0.0:
				_offer_left = -1.0
				hunt.settle()
				_agent_down(boss)
				return
			for enemy: Enemy in game.enemies.duplicate():
				if enemy.hp > 0:
					enemy.present_hit(false, enemy.slay(), game.fx)

# --- Waves ---------------------------------------------------------------

func _enemy_spawned(enemy: Enemy) -> void:
	if not enemy.agent:
		return
	if space == last_space:
		boss = enemy
	if enemy.has_signal("turned"):
		enemy.connect("turned", func(phase: int) -> void: narrator.say("phase%d" % phase, true))
	else:
		enemy.enraged_changed.connect(func() -> void: narrator.say("enraged"))

func _enemy_defeated(enemy: Enemy) -> void:
	# The kill's scrap goes to whoever made it. The experience is everyone's.
	if enemy.struck_by == 0:
		kills += 1
		_count_kill(enemy)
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
		if _hands:
			bits += HAND_SCRAP
		scrap.throw(at, bits)
	if not enemy.agent or enemy.sparring:
		return
	if enemy == boss:
		boss = null
	_agent_down(enemy)

func _agent_woke(agent: Enemy) -> void:
	boss = agent

# Each wave ends with a little health and whatever its levels gave.
func _stage_cleared(number: int) -> void:
	heal(STAGE_HEAL)
	if game.player.health > 0:
		game.player.hover_charge = 1.0
	_owe_offer(STAGE_DELAY)
	if number >= game.wave_spawner.WAVE_COUNT:
		narrator.say("last_agent", true)
	else:
		narrator.say("wave")

# The Agent ends its Space, and improves the next choices. The contract says how.
func _agent_down(_agent: Enemy) -> void:
	var p = game.player
	p.health = mini(p.max_health, p.health + AGENT_HEAL)
	p.hover_charge = 1.0
	_boss_down = true
	if _unhurt:
		earn("thick_coat")
	earn("blaster")
	if space >= last_space:
		_outro = OUTRO
		narrator.say("win", true)
		return
	_between = true
	experience.favours.append("Rare")
	_pay_contract()
	contract = null
	_owe_offer(OUTRO)
	narrator.say("agent", true)

func _pay_contract() -> void:
	if contract and contract.hard:
		experience.favours.append("Epic")
	elif contract:
		experience.favours.append_array([contract.focus, contract.focus])

func _cache_opened(cache: Cache) -> void:
	game.fx.audio.play("magin", -9, &"Weapons", 0.8)
	notice_left = 3.0
	if cache.kind == Cache.Kind.HEALTH:
		heal(CACHE_HEAL)
		game.player.hover_charge = 1.0
		notice = "Medical crate"
		notice_detail = "Health and hover restored."
		return
	experience.favours.append("Rare")
	notice = "Upgrade crate"
	notice_detail = "Your next upgrade is Rare or better."
	narrator.say("salvage")

# --- Fixed step ----------------------------------------------------------

func near_miss() -> void:
	_dodge_count += 1
	if _dodge_count == FEAT_DODGES:
		earn("sonic_boom")
	super()

# Run after the normal camera follows the player so the last frame matches.
func present_arrival(cmd: Command, dt: float) -> void:
	if not _arrival.visible:
		return
	# In a group the host skips the overview for everyone.
	var skip: bool = cmd.fire or cmd.fire_pressed
	if game.coop.guest():
		skip = game.wave_spawner.preparation_left <= game.wave_spawner.COUNTDOWN_SECONDS and _arrival._age < Arrival.COUNTDOWN_AT - 0.25
	if skip:
		_arrival.clear()
		game.fx.audio.skip_arrival()
		game.wave_spawner.skip_overview()
	else:
		_arrival.advance(dt, game.player.global_position)

func after_move(dt: float) -> void:
	if game.wave_spawner.preparation_left <= 0.0:
		elapsed += dt
	notice_left = maxf(0.0, notice_left - dt)
	level_left = maxf(0.0, level_left - dt)
	_check_feats(dt)
	_advance_effects(dt)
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

func _core_landed() -> void:
	if core_hits == FEAT_CORES:
		earn("static_charge")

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

func after_combat(dt: float) -> void:
	if game.wave_spawner.preparation_left <= 0.0:
		narrator.tick(dt, game.director.telegraphing() > 0)
	if _boss_down:
		_boss_down = false
		game.wave_spawner.dismiss(game.fx)
		# Everything these were tracking has just been removed.
		_clear_effects()
		game.projectiles.clear()
		game.hazards.clear()
	experience.set_total(game.wave_spawner.earned)
	if state != State.FIGHTING:
		return
	if game.player.health <= 30 and not _low_said:
		_low_said = true
		narrator.say("low")
	elif game.player.health > 60:
		_low_said = false
	_advance_endings(dt)

# Everything owed is offered before the results, even after a quick clear.
func _advance_endings(dt: float) -> void:
	if _offer_left > 0.0:
		_offer_left -= dt
		if _offer_left <= 0.0:
			_resume()
	elif _outro > 0.0:
		_outro -= dt
		if _outro <= 0.0:
			_finish(State.WON)

func on_hurt(amount: int, source: String) -> void:
	damage_taken += amount
	hurt_by[source] = hurt_by.get(source, 0) + amount
	_unhurt_for = 0.0
	if game.player.health <= 0 and state == State.FIGHTING:
		killer = source
		if game.coop.active:
			# Down, not out. The run ends when everyone is.
			return
		narrator.say("death", true)
		_finish(State.LOST)

# Nobody in the group is left standing.
func evict() -> void:
	if not finished():
		narrator.say("death", true)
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
		var tier: int = game.active_difficulty.tier
		var eligible: bool = not game.automated and not assisted()
		if eligible and not game.coop.active:
			record = progression.record_run_clear(tier, elapsed, damage_taken, core_ratio(), chains)
		else:
			record = {"rank": Progression.rank_for(elapsed, damage_taken, core_ratio(), chains,
				progression.par_time, progression.damage_limit, progression.chain_goal)}
			if eligible and game.coop.active:
				record.unlocked_next = progression.record_coop_clear(tier)
	game.fx.audio.rest()
	game.screen.results(self)
	game.update_mouse()
