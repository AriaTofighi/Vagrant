# Vagrant roadmap

This is the only plan for the game. Anything marked **working name** or **proposal** is still open. Numbers are starting points for playtests.

## Where we are

**A two-Space run is playable from start to finish.** You pick a gun and an upgrade, evolve the gun at your first Agent kill, clear Loitering, choose two more upgrades, sign one of two contracts, then hunt three different Agents in Trespass. Runs earn new options, and each Clearance Tier opens the next.

| | Step | Why |
| --- | --- | --- |
| **Now** | Playtest Trespass, its Agents, contracts and the faster grapple | All of it is built, and none of its numbers have been tuned by play |
| **Next** | Breaking In, Resisting, Eviction and the Landlord | The full run |
| **Last** | Online co-op | It needs a finished game to share |

### Settled

- **Movement:** you always run. Hover has its own key, which you can hold or toggle. There is no walk and no zoom.
- **Weapons:** one gun for the whole run, chosen before it starts. The four are the Carbine, Shotgun, Locator and Blaster.
- **The loop:** three Agents, with a crowd that grows after each kill. One Space stays short, because a run has several.
- **Upgrades:** one at the very start of a run, your gun's evolution at the first Agent kill, then two between Spaces. Upgrades you own come up more often, so builds reach their top levels.
- **Difficulty:** the first Space is short, with weaker Agents and a smaller crowd. Later Spaces build from there.
- **Upgrade cards:** symbols first and few words.

### Dropped

- Surges, patrols and last stands. They made the loop harder to follow.
- Automatic hover, zoom and walking.
- Upgrade pods, elite ambush terminals and salvage swapping inside a Space. Apart from the evolution and crates, choices happen between Spaces.
- The Volt Bolter and Breach Driver. The Locator and Blaster fill those roles.

## The pitch

You are a vagrant who escaped the Realm. Now you roam Simulation Space, on the run from super-intelligent Agents sent to bring you back. You can't outrun them forever, so you hunt them first.

Vagrant is a low-poly 3D roguelike and a movement shooter. You swing, dash and dive through each Space, take down its Agents, and grow a stranger build with every one you clear. Every Agent carries a piece of the Realm's compute in its gold core. Bring them all down and you reach the one who owns the place: **the Landlord**.

## A run

> **Hunt three Agents in any order, taking salvage from each → choose an upgrade for your gun and one for everything else → pick your next contract → enter the next Space**

A full run has five Spaces and should take 20–30 minutes. Each Space is named after a charge against you, and the charges get more serious.

The name of each Space is also its rule (proposal).

| # | Space | What it asks of you (proposal) |
| --- | --- | --- |
| 1 | **Loitering** | Learn the hunt, and keep moving. A central bowl, terraced climbs, high grapple routes, and company for anyone who stands still. |
| 2 | **Trespass** | Cross ground that someone is watching. Being seen in the open helps Agents aim, and a fast route runs underneath. |
| 3 | **Breaking In** | Go down. Three rings around a deep shaft, and each Agent you kill opens the way further in. |
| 4 | **Resisting** | Hold your nerve. Walls and gates move during the fight, with tight routes and the hardest mix of Agents. |
| 5 | **Eviction** | Face the Landlord, who uses the rules of the first four Spaces against you. |

### Agents

Agents are the mini-bosses. Each of the first four Spaces has three, all present from the start.

- **They are named elites.** Each Agent is a larger version of an enemy you already know, with its own silhouette and extra attacks. Loitering teaches you the basics.
- **There is always one after you.** If no Agent is fighting you, the closest attacks within seconds. Run towards another to choose it instead.
- **Survivors get stronger.** Each kill gives the Agents still standing one new attack and brings a bigger crowd. The one you leave for last is the hardest, so the order is a real decision.
- **You see it coming.** The HUD shows the salvage each Agent carries and the attack it will gain if you leave it standing.
- **Only Agents count.** Regular enemies add pressure, but you never have to hunt down stragglers to finish a Space.

The first six Agents, two for each enemy type:

| Agent (working name) | Based on | Starts with | Can gain |
| --- | --- | --- | --- |
| **The Constable** | Strider | A long, marked charge, a stomp and a fan of bolts. A second charge below half health | A shockwave after each charge, then a burst in every direction |
| **The Runner** | Strider | Leaps to where you are heading and throws bolts from the top of the jump | A shockwave on landing, then a second leap straight after |
| **The Witness** | Kestrel | A sniper beam that locks, then fires, with bolts and mortars between | A second beam from a decoy, then beams that burn the ground |
| **The Informant** | Kestrel | A weak beam that marks you so other enemies aim better, then volleys | Calls in Weavers, then marks last twice as long |
| **The Turnkey** | Warden | Ground waves, bolt rings and mortars from behind a shield | A ring of fire that closes off the floor, then a mortar barrage |
| **The Magistrate** | Warden | Mortars that predict where you will land. A roof stops them | A barrage that follows your path, then fires where shells land |

### Upgrades

Your build grows in two ways. By the time you reach the Landlord, you have **22 pieces**: 10 upgrades and 12 pieces of salvage. An optional crate in each Space can add one more upgrade. From the second Space on, it raises one you own.

| | Upgrades | Salvage |
| --- | --- | --- |
| **When** | One at the start of a run, your gun's evolution at the first Agent kill, then one for your gun and one for everything else after each of the first four Spaces | Every time you kill an Agent in the first four Spaces |
| **How** | The game pauses and you choose one of three | You take it instantly, with no pause or menu |
| **What** | Changes how you move or aim | A small boost that supports your build. Copies stack. |

**Salvage makes the kill order a trade.** You can see what each Agent carries from the start of the Space. Take the piece your build wants first, and a more dangerous Agent may be left to grow stronger.

Neither kind gives a flat damage bonus such as "+10% damage".

[build.gd](godot/run/build.gd) holds every upgrade and piece of salvage. The [README](README.md) lists what each gun can get.

- **23 shared upgrades** in five families: Speed, Tricks, Blasts, Shots and Shock. Most have three levels, and many set each other off.
- **5 for each gun:** two evolutions, of which you keep one, and three upgrades that mix with the shared ones.
- **8 kinds of salvage,** which stack.

### Contracts

After the upgrade, choose between two contracts for the next Space. Both lead to the same place with different Agents. One is harder and promises a better upgrade offer. You see the Agents, their salvage and the reward before you choose.

The two never share an Agent. The harder one gives Agents 25% more health, one more attack and a bigger crowd. Its first kill pays a choice of Rare or better upgrades.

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

- New upgrades, salvage, weapons and Agents join the pool. Each comes from a feat, such as holding full Momentum. [unlocks.gd](godot/run/unlocks.gd) lists them.
- Clearing a run unlocks the next Clearance Tier.
- Every run has a seed. Enter it to play the same run again.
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

### 2 · Ten-wave run — built, replaced by the hunt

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

Its lessons now live in the hunt, so it gets no more tuning.

### 3 · Loitering agent hunt — playtest now

**Is hunting three Agents fun in one Space?**

- [x] Adapt the terraces and basin for three Agent encounters. Every Agent has at least two approaches, and no single perch covers all three.
- [x] Add The Witness and The Turnkey alongside The Constable.
- [x] Give survivors a new attack after each kill. Show it on the HUD beside the salvage each Agent carries.
- [x] Add safe recovery from falls. Loitering has a floor everywhere, so there is nothing to fall into.
- [x] Add clear, defeat and instant retry.
- [x] Grow the upgrades to 21, with families, rarities, levels and effects that set each other off.
- [x] Add weight to hits and kills: knockback, stagger, wreckage, camera shake and a brief hold on the pose of anything you hit.
- [x] Reward the climbs with crates, and send company to anyone who stands still.
- [x] Simplify the loop. Bigger crowds after each kill, one crate, and choices between Spaces. Loitering stands in for the second Space.
- [x] Give each gun its own upgrades: two evolutions, offered at the first Agent kill, and three more in the pool.
- [x] Rework the weaker shared upgrades, so their top level changes how you play.
- [x] Let the grapple pull you to enemies, and make every swing faster. Agents count too for now. Decide from playtests whether they should.
- [x] Raise the movement upgrades to match the weapon ones, and make Momentum and dive slides need real movement.
- [x] Give the Skitterer and Weaver sculpted models like the larger machines.
- [x] Add music that builds with speed and danger, without burying attack warnings.
- [ ] Playtest it with people who have not seen it. Tune Agent health, the crowd and the upgrade odds.

**Done when** all six kill orders work and players choose different first targets for a reason they can explain.

### 4 · Short run — playtest now

**Does a run hold together?** Loitering, then Trespass.

- [x] Add the upgrade choices between Spaces, and carry the build across them.
- [x] Build Trespass, with The Runner, The Informant and The Magistrate.
- [x] Add contracts between Spaces.
- [x] Unlock new options between runs, and lock each Clearance Tier until you clear the one below it.
- [x] Use a run seed so the same run can be replayed.
- [x] Support controllers.
- [ ] Playtest it. Tune the searchlight, the three new Agents, the harder contract and the stick.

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

- **Is 22 the right number?** Ten upgrades and 12 pieces of salvage is a first guess. Loitering will show whether builds come together too slowly or get lost in the noise.
- **What is the Landlord fight?** One boss with three phases, or a boss backed by two Agents?
- **Should the ten-wave run stay?** It still appears under Solo. Removing it would leave one clear way to play, and less to maintain.
- **Does the vagrant answer back?** The Landlord talks. The vagrant could stay silent or reply.
- **Names.** The Agents, upgrades and salvage have working names. Keep them for now and revisit them during playtests.
