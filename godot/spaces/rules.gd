extends "res://combat/districts.gd"

# What a Space does to whoever is in it, on top of its machines. A rule keeps to
# one clock, so everyone in a co-op run sees the same thing at the same time:
# work out where everything is from the clock and the seed alone, and never from
# how many steps have gone by. Each game hurts only its own player, by sending
# harmed. Only the host may hurt machines or call on hazards, which copies what
# it does to everyone else.
signal harmed(victim: Walker, amount: int)

const Hazards = preload("res://combat/hazards.gd")

# Filled in by the game before the first tick.
var hazards: Hazards
# Space hazards get the early-tier discount but never the high-tier enemy bonus.
var damage_scale := 1.0
# Someone else runs the machines.
var guest := false
# Everybody in the run. tick() is given only the players to hurt.
var everyone: Array[Walker] = []
# The wave in progress, from 1, and one past the last during the Agent.
var stage := 1
var agent_here := false
# Tests and the Dev page can hold the rule still.
var quiet := false
var variation := 0
var _clock := 0.0

# The Space's own map. Call super() first.
func build(arena) -> void:
	_arena = arena

func reset(seed_value := 0) -> void:
	super(seed_value)
	variation = seed_value
	_clock = 0.0
	stage = 1
	agent_here = false
	_arrange()

# A wave is starting, or the Agent is on the way. Ramp the rule up from here.
func enter_stage(number: int, agent: bool) -> void:
	stage = number
	agent_here = agent

func tick(dt: float, players: Array[Walker], machines: Array, fx: Effects) -> bool:
	_clock += dt
	if not quiet:
		_act(dt, players, machines, fx)
	return false

func clock() -> float:
	return _clock

# Follow the host. Small differences are left alone.
func set_clock(at: float) -> void:
	if absf(at - _clock) > 0.05:
		_clock = at

# --- What a Space overrides ----------------------------------------------

# Start over with this variation.
func _arrange() -> void:
	pass

# One fixed step. Everything must follow from _clock.
func _act(_dt: float, _players: Array[Walker], _machines: Array, _fx: Effects) -> void:
	pass

# Whether the Space is about to hurt someone who carries on like this and stays
# low. The AI pilot jumps when it does.
func low_threat(_player: Walker, _soon: float) -> bool:
	return false

# Crates worth a detour, wherever the map has them. One of those without health
# holds an upgrade, a different one each run.
func crates() -> void:
	for spot: Dictionary in _arena.crates:
		var cache := Cache.new()
		_arena.add_child(cache)
		cache.build(spot.at, Cache.Kind.HEALTH if spot.health else Cache.Kind.UPGRADE)
		caches.append(cache)
