# Progression

How levels, upgrades, evolutions and classes work in a run, and how to add to them. Balance numbers are still being tuned, so this page points to the data files instead of copying them.

A run has two separate progressions:

- **Levels 1 to 30.** Each new level gives one of three random upgrades.
- **Four evolution points,** at levels 6, 12, 18 and 24. The player spends them on Weapon, Exploit, Movement and Passive paths.

The team shares its experience. Each player makes their own choices.

**Working names.** These were made up while building and have not been approved: Interrupt, Cold Boot, Shrapnel, Conference Call, Demolition Order, Last Stand and Overflow.

## Where things are

Definitions never change during a run. State belongs to one player, except the experience total.

| Definitions | What it holds |
| --- | --- |
| [levels.gd](../godot/run/levels.gd) | Experience per level, points, rarity and family odds, and the plan of Spaces |
| [catalogue.gd](../godot/run/catalogue.gd) | 66 upgrades |
| [evolutions.gd](../godot/run/evolutions.gd) | Seven paths of three tiers |
| [classes.gd](../godot/run/classes.gd) | Classes, their parts and the script for each part |
| [stats.gd](../godot/run/stats.gd) | `TABLE`: the base and limits of every stat |
| [source.gd](../godot/combat/source.gd) | `RIGHTS`: what each kind of damage may set off |

| State | What it holds |
| --- | --- |
| [hunt.gd](../godot/combat/hunt.gd) | `earned`, the team's experience |
| [experience.gd](../godot/run/experience.gd) | Level, picks made, and `favours` that improve later offers |
| [build.gd](../godot/run/build.gd) | Class, weapon, upgrade levels and evolution tiers. Also the offer rules |
| [combat.gd](../godot/run/combat.gd) | What upgrades and evolutions do, with their timers and counters |
| [arena_run.gd](../godot/run/arena_run.gd) | The run: when choices open, rewards, contracts and Spaces. It extends `combat.gd` |
| [part.gd](../godot/run/part.gd) | The base for an Exploit, a dash or a passive. Glitch's are in `godot/run/glitch/` |

`Build.apply` works out every value from its default each time. Nothing is adjusted in place, so the order of picks cannot change the result. `Build.restore` puts the defaults back when the player leaves the run.

## Experience

Each level costs a fixed amount more than the last. `Levels.needed(level)` gives the total for a level.

**Each Space pays a fixed budget,** enough to reach its target level in the plan. Killing more machines does not pay more.

1. The Agent's share is set aside. It pays when the Agent falls.
2. The rest is split between the three waves, by the weight of the machines each wave lists. `WORTH` in `hunt.gd` holds the weights.
3. Each wave's part is split between the machines it calls. Extra machines from co-op or a hard contract make the shares smaller.
4. The end of a wave tops up whatever rounding left out. The Agent's fall does the same for the Space.

Guards, support, the machines from a crate and the ones that punish standing still pay nothing.

The Spaces end at levels 10, 20 and 30. The last Agent pays nothing, because its fall ends the run, so level 30 and the last evolution come before it. A full run has 29 picks.

Levels never interrupt a fight. Picks wait until the wave ends, or until just after the Agent falls. Then the game opens each waiting pick in turn, the evolution screen if there are points, and the contracts if the Space is over. The player can keep a point for later. The screen opens again after the next wave.

Levels also strengthen Exploits, blasts, burns and most shocks, through `Levels.effect_power`. They do not strengthen shots.

## Offers

An offer has three different cards. Each card rolls a rarity, then a family, then an upgrade. Adding upgrades to a family therefore does not make that family more common.

An upgrade can come up when all of these are true:

- its weight is above zero and it has a level left
- it works with the player's weapon
- it is unlocked
- the build has nothing it excludes
- the build has one of the tags or upgrades in `needs`, or already owns it

Among upgrades of the same rarity and family, one comes up more often if the player owns it or if it shares tags with the build. `owned_pull` and `tag_pull` in `levels.gd` set how much.

Until the build has four levels of upgrades, the first card is a Weapon or Exploit upgrade, unless a favour decides the offer.

**Favours** improve the next offers, one each:

| Source | Favours |
| --- | --- |
| Any Agent but the last | One offer of Rare or better |
| Contract for the last Space | The same as below, but at the start of the Space |
| Hard contract, once its Agent falls | One more offer, Epic or better |
| Other contract, once its Agent falls | Two offers from the family it shows. The third card is open to any family |
| Upgrade crate | One offer of Rare or better |

If nothing fits a favour, the offer uses every upgrade it can. If the build has everything it can hold, the pick is passed over.

Offers draw from the run's seed, and from the player's number in co-op. Combat luck uses a separate generator, so a critical hit does not change the next offer.

## Stats

```text
(base + every flat) × (1 + the sum of every add) × each times × each cut
```

| Kind | Effect |
| --- | --- |
| `flat` | Adds the value |
| `add` | Adds a share of the base. Shares add together first |
| `times` | Multiplies by 1 + the value |
| `cut` | Multiplies by 1 − the value |

The result is held to the lowest and highest values in `Stats.TABLE`. Change a limit there, not in the code that reads the stat.

A modifier can name a condition, such as `airborne` or `wounded`. `Combat.strength` answers with a number from 0 to 1, and the modifier scales with it.

Three powers combine the stats:

- **Shots:** (`weapon_damage` + Kinetic Conversion) × `all_damage`
- **Effects:** the level's effect power × `all_damage`
- **Exploit:** (`exploit_damage` + Heavy Computing) × the effects power

## Evolutions

A path has three tiers, taken in order. Each tier keeps the ones before it. A run has four points for four paths, so there are 31 ways to spend them all. No build can finish two paths.

| Path | Belongs to | Tiers |
| --- | --- | --- |
| Weapon | Carbine | Smart Rounds, Volatile Rounds, Missile Barrage |
| Weapon | Shotgun | Both Barrels, Shrapnel, Final Demand |
| Weapon | Bow | Party Line, Conference Call, Swarm |
| Weapon | Blaster | Break Clause, Sinkhole, Demolition Order |
| Exploit | EMP | Echo Pulse, Magnetic Field, System Collapse |
| Movement | Phase Dash | Afterimage, Parallel Processing, Distributed Execution |
| Passive | Desync | Vulnerability, Contagion, Corrupted Network |

The weapon sets the first path and the class sets the other three. Any class can carry any weapon. Glitch is the only class so far, so the Solo and Co-op pages show it without a choice.

## Damage sources

Every hit has a source. What a hit sets off has a source with fewer rights, so an effect cannot feed itself. `Source.RIGHTS` is the rule. The table adds what the code in `combat.gd` does with it.

**Target bonuses** below means Accelerator, Point Blank, Feedback Loop and Static Charge. They add together with Desync's shot damage bonus before a critical hit multiplies the result. Desync grants 10% against marked enemies. Vulnerability raises that bonus to 25%.

| Source | Comes from | Modifiers it inherits | What it can set off |
| --- | --- | --- | --- |
| `PRIMARY` | A round from the player's gun | Shot power, evolution power, core damage, pierce, target bonuses, Desync, critical hits | Everything: hit counters, on-hit effects, Vampirism, Crossfire, Critical Failure, Interrupt and Corrupted Network |
| `EXTRA` | Multithreading, Final Demand's slug | The same as `PRIMARY`. A Multithreading projectile deals a share of the damage. The slug has its own base damage and leaves out the power from Both Barrels | The same, but it advances no counters |
| `SMART` | Smart Rounds, Forwarding, Conference Call, Swarm | The damage and core multiplier of the shot that launched it, target bonuses, Desync, critical hits. No pierce | Vampirism, Crossfire, Critical Failure, Interrupt, Corrupted Network. No on-hit effects or counters. A Volatile Round or missile bursts as a `BLAST` |
| `CLONE` at tier 1 | Afterimage | A share of the weapon's own damage, evolution power, the current fire rate, Desync | Vampirism, Crossfire, Corrupted Network |
| `CLONE` at tiers 2 and 3 | Parallel Processing | Adds shot power, core damage, pierce, target bonuses and critical hits | Adds on-hit effects, Critical Failure and Interrupt. No counters, Multithreading, slugs, Break Clause, Afterglow or Raise the Roof |
| `BLAST` | Chain Reaction, Sonic Boom, Crash Landing, Crossfire, Kinetic Plating, Static Discharge's top level, Break Clause, Demolition Order, rounds that explode | Effects power. Half damage at the edge. No weapon damage, Exploit damage or critical hits | Static Charge and one Aftershock echo. An echo never echoes |
| `SHOCK` | Ricochet, Shrapnel, Party Line | A share of the hit, which already includes its bonuses | Static Charge |
| `SHOCK` | Static Discharge's arcs | Effects power | Static Charge |
| `STATUS` | Heating Bill, Afterglow | Effects power | Nothing |
| `STATUS` | Residual Energy | Exploit power, and Kinetic Battery from the Exploit that left it | Nothing |
| `STATUS` | Late Fees | A share of the arrow's hit | Nothing |
| `EXPLOIT` | EMP, Echo Pulse, System Collapse | Exploit power, Kinetic Battery, Circuit Breaker | Marks, Deep Freeze, Crossfire, Static Charge. Energy Harvest from pulses only |
| `CLONE_EXPLOIT` | Distributed Execution | Exploit power at a share, Circuit Breaker, a shorter reach. No Kinetic Battery | Marks, Deep Freeze, Crossfire, Static Charge, Residual Energy, and the Exploit's own echo, field and collapse. No Energy Harvest, Power Surge or Cold Boot. Copies never repeat it |
| `NETWORK` | Corrupted Network | A share of the shot's damage | Nothing |

These rules apply to every row:

- **Kills always count.** They can start Chain Reaction, Contagion, Kill Switch and other kill rewards, whatever made them. Refunds and healing have their own limits.
- **Chains stop.** Chain Reaction stops after `MAX_DEPTH` steps.
- **One tick has a budget.** `STRIKES_PER_TICK` limits the effect hits in a tick. The player's own shots do not use it.
- **Persistence** (the `status` stat) lengthens slows, freezes, marks and burns.
- **Agents resist control.** They are slowed less, and a freeze only slows them.

`Combat.ledger` adds up damage by source. The Dev page shows it.

## Co-op

The host runs the machines. Each player's game runs its own build.

- **Experience:** every update from the host carries the team's total. A guest keeps the highest total it has seen, so a lost or repeated message does no harm. Each game works out levels, picks and points from it.
- **Choices:** offers and builds stay on each player's own computer. The fight waits while anyone is choosing.
- **Damage and control:** hits, pulls, slows and freezes go to the host as claims. The host limits their strength and length.
- **Pictures:** `show_pulse` and `show_copy` in [coop.gd](../godot/network/coop.gd) only draw a teammate's Exploit and copies. They do no damage.
- **Contracts:** the group votes.

Raise `VERSION` in `coop.gd` whenever a message changes.

## Developer tools

The **Dev** page can give levels, open waiting choices, add a point, make a random build, send machines and set any upgrade's level. **Computed values** shows every stat and the damage from each source. Using any of these stops the run from being saved.

The evolution presets are in Weapon/Exploit/Movement/Passive order:

| Preset | Tiers |
| --- | --- |
| Generalist | 1/1/1/1 |
| Weapon specialist | 3/1/0/0 |
| Exploit specialist | 1/3/0/0 |
| Movement specialist | 1/0/3/0 |
| Passive specialist | 0/1/0/3 |
| Hybrid | 2/2/0/0 |
| None | 0/0/0/0 |

| Script | Use |
| --- | --- |
| [build_check.gd](../godot/tools/build_check.gd) | Checks levels, offers, stats, evolutions and Glitch. Name tests after `--` to run only those |
| [class_menu_check.gd](../godot/tools/class_menu_check.gd) | Checks the class on the Solo and Co-op pages |
| [build_power.gd](../godot/tools/build_power.gd) | Compares the damage of whole builds with perfect aim |
| [stress.gd](../godot/tools/stress.gd) | Times a simulation tick with a full build and a large crowd. It does not measure frame rate |

```text
godot --headless --fixed-fps 120 --path godot --script res://tools/build_check.gd
```

The header of each measuring tool shows how to run it. `progression_check.gd` is older and covers ranks and Clearance Tier saves.

## Add an upgrade

1. Add a record to `catalogue.gd`. The comment at the top explains each field. Keep the block valid JSON.
2. Add a small icon under the same ID to `LIST` in [glyphs.gd](../godot/ui/glyphs.gd), and a low-poly model for the card to `_model` in [upgrade_art.gd](../godot/art/upgrade_art.gd). Use only the paints listed there. `card_gallery.gd` in `godot/tools` saves a picture of each card.
3. If it only changes numbers, use `mods` and skip to step 7.
4. If it needs a new condition, add it to `Combat.strength`.
5. For anything else, add the behaviour to `combat.gd`. Read values with `build.stat`. Deal damage through `strike`, `blast` or `add_pool`, with the right source. Give refunds and healing a limit with `_ration`.
6. Clear any new timer or counter in `_clear_effects`. If it remembers enemies, drop them in `forget`.
7. Run `build_check.gd`. Add a test there for new behaviour.

Never change an ID once it has shipped. Unlocks and recorded picks use it. Change the name instead.

## Add an evolution path

1. Add a record with three tiers to `evolutions.gd`. Set `owner` to the name of the weapon or part.
2. Add a picture for the path's ID to `glyphs.gd`.
3. Ask `build.tier(slot)` where the behaviour belongs, and read values with `build.evolved(slot, key, tier)`.
4. If a weapon fires differently, add a `Form` in [weapon.gd](../godot/combat/weapon.gd) and return it from `Build.form`.

The points and the evolution screen need no change.

## Add a weapon

1. In `weapon.gd`, add it to `Kind`, `NAMES` and `CAPACITY`. Give it damage in `load_shot` and a rate in `interval`.
2. Add an evolution path with the weapon's name as `owner`.
3. Put its own effects in `_gun_hit` or `burst` in `combat.gd`.
4. Handle its rounds in [rounds.gd](../godot/combat/rounds.gd) and in `present_launch` in [practice.gd](../godot/practice.gd).
5. Add its sound to `gunfire` in `coop.gd`, and raise the limit on `kind` there.
6. Add its model to [wanderer.gd](../godot/player/wanderer.gd).
7. If it starts locked, add it to `LOCKED` and `GUNS` in [unlocks.gd](../godot/run/unlocks.gd).
8. Check every upgrade that lists `guns`.

## Add an Exploit

1. Write a script that extends [exploit.gd](../godot/run/exploit.gd) and override `fire(at, share, copied)`. Copies call it too, so never assume it starts at the player.
2. Deal damage through `run.exploit_hit`, and pass `copied` on. That applies the Exploit upgrades and the class's passive.
3. Remove everything it leaves behind in `clear`, and drop dead enemies in `forget`.
4. Add a record to `PARTS` and its path to `SCRIPTS` in `classes.gd`.
5. Add an evolution path with the part's name as `owner`.
6. If teammates should see it, call `show_pulse` or add a message to `coop.gd`.

Charges, cooldown and the HUD icon come from the shared code.

## Add a class

1. Add its Exploit as above. Do the same for its dash and its passive, which extend `part.gd`.
2. Add a record to `CLASSES` that names the three parts.
3. Give each part an evolution path.
4. If its dash does not pass through machines, change `passing` in [stand_in.gd](../godot/player/stand_in.gd). It assumes every class phases.

With a second record, [class_choice.gd](../godot/ui/class_choice.gd) turns the class name into a dropdown.

## Add a Space

A plan in `levels.gd` lists the Spaces and the level each one ends at. `PLAN` picks the one in use. For experience, a longer or shorter run needs only a new plan.

[directory.gd](../godot/spaces/directory.gd) ties each name to its map, its Agent and the line on its contract.

1. Add the name and target level to a plan. The last target has to be the last level.
2. Extend [realm.gd](../godot/spaces/realm.gd) for the map and [rules.gd](../godot/spaces/rules.gd) for what the Space does. The comment at the top of each says what to override. Name its map in `PLACES` in [map_file.gd](../godot/spaces/map_file.gd), add an empty map file, `{"groups": []}`, and build it in the [map editor](map-editor.md).
3. Extend [boss.gd](../godot/combat/enemies/boss.gd) for its Agent, and add it to [enemy_catalog.gd](../godot/combat/enemy_catalog.gd).
4. Add the Space to `directory.gd`.
5. If the run gets longer, add a row to each table in `hunt.gd` that goes by Space: `SPACE_WAVES`, `GUARDS`, `SUPPORT`, `CROWD_LIMIT`, `AGENT_HEALTH`, `LARGE_HEALTH`, `WEAVER_HEALTH`, `SMALL_HEALTH` and `AGENT_REST`. They go by position in the run, so changing the order of Spaces needs nothing here.
6. Run the `curve` and `budget` tests in `build_check.gd`, and `space_check.gd`.
