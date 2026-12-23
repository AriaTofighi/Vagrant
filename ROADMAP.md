# Vagrant roadmap

This is the plan for the full game. Anything marked **working name** or **proposal** is still open. Numbers are starting points for playtests.

## The pitch

You are a vagrant who escaped the Realm. Now you roam Simulation Space, on the run from super-intelligent Agents sent to bring you back. You can't outrun them forever, so you hunt them first.

Vagrant is a low-poly 3D roguelike and a movement shooter. You swing, dash and dive through each Space, take down its Agents, and grow a stranger build with every one you clear. Every Agent carries a piece of the Realm's compute in its gold core. Bring them all down and you reach the one who owns the place: **the Landlord**.

## A run

> **Hunt three Agents in any order, taking salvage from each → choose one of three upgrades → pick your next contract → enter the next Space**

A full run has five Spaces and should take 20–30 minutes. Each Space is named after a charge against you, and the charges get more serious.

| # | Space | What it asks of you (proposal) |
| --- | --- | --- |
| 1 | **Loitering** | Learn the hunt. A central bowl, terraced climbs, high grapple routes and Agents who open their attacks one at a time. |
| 2 | **Trespass** | Cross ground that someone is watching. Long sightlines, with a hidden route underneath. |
| 3 | **Breaking In** | Go down. Terraces around a deep shaft, with fights above and below you. |
| 4 | **Resisting** | Hold your nerve. Tight routes, moving cover and the hardest mix of Agents. |
| 5 | **Eviction** | Face the Landlord. |

### Agents

Agents are the mini-bosses. Each of the first four Spaces has three, all present from the start.

- **They are named elites.** Each Agent is a larger version of an enemy you already know, with its own silhouette and extra attacks. Loitering teaches you the basics.
- **Survivors get stronger.** Each kill gives the Agents still standing one new attack. The one you leave for last is the hardest, so the order is a real decision.
- **You see it coming.** The HUD shows the salvage each Agent carries and the attack it will gain if you leave it standing.
- **Only Agents count.** Regular enemies add pressure, but you never have to hunt down stragglers to finish a Space.

The first six Agents, two for each enemy type:

| Agent (working name) | Based on | Starts with | Can gain |
| --- | --- | --- | --- |
| **The Constable** | Strider | A long, marked charge, a stomp and a fan of bolts. A second charge below half health | A shockwave after each charge, then a burst in every direction |
| **The Runner** | Strider | Leaps between islands to cut you off | A shockwave on landing |
| **The Witness** | Kestrel | A sniper beam that locks, then fires, with bolts and mortars between | A second beam from a decoy, then beams that burn the ground |
| **The Informant** | Kestrel | Marks you so other enemies aim better | Calls in Weavers |
| **The Turnkey** | Warden | Ground waves, bolt rings and mortars from behind a shield | A ring of fire that closes off the floor, then a mortar barrage |
| **The Magistrate** | Warden | Mortars that predict where you will land | A barrage that follows your path |

### Upgrades

Your build grows in two ways. By the time you reach the Landlord, you have **17 pieces**: 5 upgrades and 12 pieces of salvage.

| | Upgrades | Salvage |
| --- | --- | --- |
| **When** | One at the start of a run, then one after each of the first four Spaces | Every time you kill an Agent in the first four Spaces |
| **How** | The game pauses and you choose one of three | You take it instantly, with no pause or menu |
| **What** | Changes how you move or aim | A small boost that supports your build. Copies stack. |

**Salvage makes the kill order a trade.** You can see what each Agent carries from the start of the Space. Take the piece your build wants first, and a more dangerous Agent may be left to grow stronger.

Neither kind gives a flat damage bonus such as "+10% damage".

The first ten upgrades. [build.gd](godot/run/build.gd) holds all 21 as built. Chain Reaction now makes enemies explode when they die:

| Upgrade (working name) | Effect |
| --- | --- |
| **Slipstream** | A well-timed grapple release gives 30% fire rate for 2 seconds. |
| **No Fixed Address** | Your damage rises with your speed. |
| **Second Wind** | Carry a second air dash. |
| **Hard Landing** | Landing a dive sends out a shockwave. |
| **Backdraft** | An air dash leaves an explosion behind you. |
| **Kinetic Plating** | Starting a slide above 20 m/s gives a short shield. |
| **Dead Air** | Shots hit harder while you hover, but hover drains twice as fast. |
| **Bank Shot** | Shots bounce to a second visible enemy for 60% damage. |
| **Chain Reaction** | Core hits arc to up to three nearby enemies. |
| **Split Round** | A direct hit throws two fragments forward. |

The first eight pieces of salvage (proposal):

| Salvage (working name) | Effect |
| --- | --- |
| **Long Line** | The grapple reaches further. |
| **Deep Pockets** | Both weapons hold more rounds. |
| **Quick Hands** | Reload faster. |
| **Spare Tank** | Hover lasts longer. |
| **Greased Soles** | Slides hold their speed for longer. |
| **Fresh Legs** | The ground dash recharges faster. |
| **Loose Rounds** | Movement tricks load more of the magazine. |
| **Thick Coat** | Raises your maximum health. |

### Contracts

After the upgrade, choose between two contracts for the next Space. Both lead to the same place with different Agents. One is harder and promises a better upgrade offer. You see the Agents, their salvage and the reward before you choose.

This gives each run a route without the cost of building extra levels.

### The Landlord

The Landlord watches the whole run and talks to you through it. They are smug, petty and very sure you owe them something. As you clear Spaces, the confidence starts to crack.

They react to what you do:

| Moment | Example line (draft) |
| --- | --- |
| Entering Loitering | "You can't sleep here. You can't stand here, either." |
| First Agent down | "That's coming out of your deposit." |
| Last Agent standing | "Go on, then. They've been practising." |
| Close to death | "Shall I call it a night for you?" |
| Death | "Vacant again. Lovely." |
| Entering Eviction | "Fine. I'll do it myself." |

- Keep lines short, and never talk over an attack warning.
- Do not repeat a line within a run. Comment on the player's build and last death when possible.
- Start with on-screen text. Add a voice once the lines are good. Players can turn taunts off.

### Between runs

Death ends the run. You keep new **options**, never permanent power:

- New upgrades, salvage, weapons and Agents join the pool.
- Clearing a run unlocks the next Clearance Tier. Tiers 0–5 already exist for Practice.
- Best times and ranks are saved.

## Milestones

Each milestone ends with something playable. Move on when its question has a good answer.

### 1 · Practice — in progress

**Does moving and shooting feel great?**

- [x] Hover on its own key, with no zoom
- [x] Grapple, dash, slide, dive, hover, wall skims and mantles
- [x] Carbine, shotgun, Locator and Blaster
- [x] Skitterer, Weaver, Strider, Kestrel and Warden
- [x] Loitering, Free Practice and Traversal Trial
- [ ] Finish the open checks listed in the [README](README.md#open-work-for-milestone-1)

### 2 · Loitering run — built, ready to playtest

**Do upgrades make you want one more run?** Loitering is the first playable Space. The ten-wave run uses its basin, terraces and wall-jump lanes.

- [x] Make the air dangerous. Reduce the hover refund on kills, and let Skitterers and Striders reach low flyers.
- [x] Prototype Momentum. Speed, tricks and close kills raise damage, and close kills heal.
- [x] Make tricks pay. Slingshots, wall skims and dive slides load part of the magazine, and chains pay more.
- [x] Shorten waves to 60–90 seconds, give each a theme, and reduce Warden health.
- [x] Offer one of three upgrades at the start and after Waves 2, 4, 6 and 8, using the ten above.
- [x] Test salvage. Marked enemies carry twelve visible pieces across the first nine waves.
- [x] Add a first set of Landlord taunts as text.
- [x] End on a boss wave with the first Agent, The Constable.
- [x] Add a results screen with time, rank and build. Connect the existing rank and save code.
- [ ] Playtest it. Tune the waves, upgrades and boss from what you find.

**Done when** players can say how an upgrade changed the way they moved, and start another run without being asked.

### 3 · Loitering agent hunt — built, ready to playtest

**Is hunting three Agents fun in one Space?**

- [x] Adapt the terraces and basin for three Agent encounters. Every Agent has at least two approaches, and no single perch covers all three.
- [x] Add The Witness and The Turnkey alongside The Constable.
- [x] Give survivors a new attack after each kill. Show it on the HUD beside the salvage each Agent carries.
- [x] Add safe recovery from falls. Loitering has a floor everywhere, so there is nothing to fall into.
- [x] Add clear, defeat and instant retry.
- [x] Grow the upgrades to 21, with families, rarities, levels and effects that set each other off.
- [x] Add weight to hits and kills: knockback, stagger, wreckage, camera shake and a brief hold on the pose of anything you hit.
- [x] Reward the climbs with crates, and send company to anyone who stands still.
- [ ] Playtest it with people who have not seen it. Tune Agent health, the crowd and the upgrade odds. Do not start Trespass until they replay it unprompted.

**Done when** all six kill orders work and players choose different first targets for a reason they can explain.

### 4 · Short run

**Does a run hold together?** Loitering, then Trespass.

- [ ] Build Trespass and the second set of three Agents.
- [ ] Add the upgrade choice and contracts between Spaces.
- [ ] Carry the build across Spaces, and clear it on restart.
- [ ] Unlock new options between runs.
- [ ] Use a run seed so the same run can be replayed.

**Done when** two runs in a row feel different.

### 5 · Full run

**Is the whole hunt worth finishing?**

- [ ] Build Breaking In, Resisting and Eviction.
- [ ] Build the Landlord.
- [ ] Extend Clearance Tiers to full runs.
- [ ] Finish the Landlord's taunts, from smug in Loitering to rattled in Eviction, and add a voice.
- [ ] Tune runs to 20–30 minutes without inflated health or forced waiting.

**Done when** a first win feels earned and leads to another run.

### 6 · Online co-op

**Is it better with friends?** One player hosts up to three others. Offline play never needs a connection.

- [ ] Synchronize players, Agents, upgrades and contracts.
- [ ] Decide how upgrades, revives and difficulty work for a group.

Keep earlier milestones ready for this. Gameplay runs on fixed 120 Hz steps from explicit player commands, separate from the camera, sound and HUD.

## Design rules

1. **Movement is the best defence and the best offence.** If standing still or floating safely wins, fix that first.
2. **Every attack can be read and dodged.** No attack requires one specific trick to survive.
3. **Harder means smarter enemies.** Change timing, attacks and combinations before adding health.
4. **Show the choice before asking for it.** Rewards, Agents and new attacks are visible up front.
5. **No filler.** No exit hunts, stragglers, currencies or stationary cores to break.

## Open questions

- **Is 17 the right number?** Five upgrades and 12 pieces of salvage is a first guess. Loitering will show whether builds come together too slowly or get lost in the noise.
- **What is the Landlord fight?** One boss with three phases, or a boss backed by two Agents?
- **Can you grapple enemies?** It could give the hook a role in combat, but it is a big change. Try it in Loitering before deciding.
- **Does the vagrant answer back?** The Landlord talks. The vagrant could stay silent or reply.
- **Names.** The Agents, upgrades and salvage have working names. Keep them for now and revisit them during playtests.
