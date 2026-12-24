# Vagrant roadmap

This is the only plan for the game. Anything marked **working name** or **proposal** is still open. Numbers are starting points for playtests.

## Where we are

**The whole game is playable from start to finish, alone or with friends.** You pick a gun and an upgrade, and clear four Spaces of three waves and an Agent, with a contract between each. Then you face the Landlord in the fifth.

Frequent grapples made it too easy to leave the fight. The next playthrough should check whether short sidesteps, slides and changes of direction let players dodge attacks under pressure.

| | Step | Why |
| --- | --- | --- |
| **Now** | Play full runs with the six-second grapple cooldown | Can you dodge ordinary attacks on foot and save the hook for an escape? |
| **Next** | Play co-op over a real connection, using join codes | See [Co-op](#co-op) |
| **Then** | The polish list under [Milestone 7](#7--polish--next) | What the review asked for that is not built |

### Settled

- **Movement:** you always run. Hover has its own key, which you can hold or toggle. There is no walk and no zoom.
- **Save the grapple for an escape.** The hook needs six seconds to recharge after use. A strike finishes small machines and cracks large ones. Gun kills restore the strike without resetting the timer. Air dashes come back slowly by themselves, and at once from a strike or a wall jump.
- **Walls can be climbed and jumped off.** Push into a wall in the air to run up it for a moment and over a ledge, or press jump to leave it. This is an experiment to playtest. Machines cannot be kicked. The kick upgrades work from wall jumps and grapple strikes.
- **Weapon upgrades come first.** Standard offers reserve two choices for weapons. Quick Step and Padding help with movement and survival. Special grapple points and the Momentum meter are gone.
- **Weapons:** one gun for the whole run, chosen before it starts. The four are the Carbine, Shotgun, Locator and Blaster.
- **The loop:** three waves, then one Agent. Groups overlap and approach from several sides. Each wave pays an upgrade.
- **Small machines matter.** They leave scrap that heals, and an Agent's guards have to fall before it can.
- **Agents keep their own attacks.** Nobody inherits anything. Each has a few, all readable and dodgeable.
- **Show, do not tell.** No screen explains what an Agent does.
- **Upgrades:** one at the very start, one after each wave, and the gun's evolution at the first Agent. Upgrades you own come up more often, so builds reach their top levels.
- **Difficulty:** the first Space is short, with weaker Agents and a smaller crowd. Later Spaces build from there.
- **Upgrade cards:** symbols first and few words.

### Dropped

- The ten-wave run. There is one way to play, so there is no run to choose.
- Three Agents at once, picked in any order, with survivors learning new attacks. The best plan was to ignore everything else, and it took reading to follow.
- Surges, patrols and last stands. They made the loop harder to follow.
- Automatic hover, zoom and walking.
- Upgrade pods, elite ambush terminals and salvage swapping inside a Space. Choices happen after waves and between Spaces.
- The Volt Bolter and Breach Driver. The Locator and Blaster fill those roles.

## The pitch

You are a vagrant who escaped the Realm. Now you roam Simulation Space, on the run from super-intelligent Agents sent to bring you back. You can't outrun them forever, so you hunt them first.

Vagrant is a low-poly 3D roguelike and a movement shooter. You swing, dash and dive through each Space, take down its Agent, and grow a stranger build with every one you clear. Every Agent carries a piece of the Realm's compute in its gold core. Get past enough of them and you reach the one who owns the place: **the Landlord**.

## A run

> **Clear three waves, with an upgrade after each → bring down the Agent → take its reward → pick your next contract → enter the next Space**

A full run has five Spaces and should take 20–30 minutes. Each Space is named after a charge against you, and the charges get more serious.

The name of each Space is also its rule.

| # | Space | What it asks of you |
| --- | --- | --- |
| 1 | **Loitering** | Learn the hunt, and keep moving. A central bowl, terraced climbs, high grapple routes, and company for anyone who stands still. |
| 2 | **Trespass** | Cross ground that someone is watching. Being seen in the open helps Agents aim, and a fast route runs underneath. |
| 3 | **Breaking In** | Go down. Three levels around a deep shaft, and each wave you clear opens the way further in. |
| 4 | **Resisting** | Hold your nerve. Walls sink and rise during the fight, with tight streets and the biggest waves. |
| 5 | **Eviction** | Face the Landlord, who uses the rules of the first four Spaces against you. |

Each Space is a place of its own, with its own sky, ground, cover and a landmark to steer by: a clock over a shopping square, a manor in its grounds, the inside of a vault, a prison city on fire, and a street of crooked houses under the moon. [scenery.gd](godot/art/scenery.gd) builds them.

### Agents

Agents are the bosses. Each of the first four Spaces ends with one.

- **They make an entrance.** An Agent drops in after the third wave, and wears a crown wherever it appears.
- **Each has its own body.** The shape says what it does before it does it. [build_agents.py](art/build_agents.py) models them.
- **They call for help once.** At half health an Agent cannot be hurt until its guards fall. Then it is stunned and open.
- **They get harder, not longer.** Below half health they use the same attacks faster or twice.

| Agent (working name) | Fights with | Below half health |
| --- | --- | --- |
| **The Constable** | A long, marked charge, a stomp and a fan of bolts | A second charge and a shockwave |
| **The Runner** | Leaps to where you are heading, with bolts from the top of the jump | A shockwave on every other landing |
| **The Bailiff** | A chain that hauls you in for a stomp | A second chain straight after |
| **The Witness** | A sniper beam that locks, then fires, with bolts between | A decoy with its own beam |
| **The Informant** | A weak beam that marks you so other enemies aim better, then volleys | Beams come in pairs |
| **The Surveyor** | A fence that closes around you | A second plot inside the first |
| **The Turnkey** | Ground waves, bolt rings and mortars from behind a shield | Slams echo |
| **The Magistrate** | Mortars that predict where you will land. A roof stops them | A barrage along your path |
| **The Locksmith** | A ring of blasts that go off in turn, then the middle | A second turn |

### Upgrades

Your build grows in two ways. By the time you reach the Landlord, you have about 20 pieces, depending on your contracts.

| | Upgrades | Salvage |
| --- | --- | --- |
| **When** | One at the start, one after each wave, and one or two for each Agent | From an Agent, and from the machines that answer a crate |
| **How** | The game pauses and you choose one of three | You take it instantly, with no pause or menu |
| **What** | Improves your weapon, movement or defense | A small boost that supports your build. Copies stack. |

The first Agent evolves the gun, so most of a run is played with it. Every card shows its whole effect, and a card for something you own shows the old number beside the new one. Hold **Tab** for everything you have.

High Caliber adds 10% shot damage per level. Quick Step and Padding give simple alternatives for speed and protection.

[build.gd](godot/run/build.gd) holds every upgrade and piece of salvage. The [README](README.md) lists what each gun can get.

- **27 shared upgrades** in five families: Speed, Tricks, Blasts, Shots and Shock. Most have three levels, and many set each other off.
- **6 for each gun:** two evolutions, of which you keep one, and four upgrades that mix with the shared ones.
- **8 kinds of salvage,** which stack.

### Contracts

After the Agent's reward, choose between two contracts for the next Space. Both lead to the same place with a different Agent at the end, and you never meet one twice. The first pays two pieces of salvage. The hard one gives the Agent 25% more health, adds two machines to every group, and pays another Rare or better upgrade.

This gives each run a route without the cost of building extra levels.

### The Landlord

The Landlord watches the whole run and talks to you through it. The voice is a run of made-up syllables over an intercom, with the words on screen. They are smug, petty and very sure you owe them something. As you clear Spaces, the confidence starts to crack.

They react to what you do:

| Moment | Example line (draft) |
| --- | --- |
| Entering Loitering | "You can't sleep here. You can't stand here, either." |
| First Agent down | "That's coming out of your deposit." |
| The third wave falls | "Go on, then. They've been practising." |
| Close to death | "Shall I call it a night for you?" |
| Death | "Vacant again. Lovely." |
| Entering Eviction | "Fine. I'll do it myself." |

- Keep lines short, and never talk over an attack warning.
- Do not repeat a line within a run. Comment on the player's build and last death when possible.
- Start with on-screen text. Add a voice once the lines are good. Players can turn taunts off.

**The fight** has four quarters. Each one adds the rule of an earlier Space, in order, and one more attack. Nothing hurts the Landlord while they show off the new attack three times. Then they are out of breath and wide open, which is the moment to spend everything. There is only a small crowd, for scrap.

### Co-op

One player hosts up to three others. Offline play never needs a connection.

- **Joining:** with a code. A small server introduces the players and they connect directly, so nobody touches their router. It relays the connection when that fails. An address still works on the same network.
- **Upgrades:** each player builds their own. The fight waits for everyone's choice, salvage goes to all, and contracts go to a vote.
- **Revives:** no lives and no timer. Stand next to someone who is down for 3 seconds. A fallen Agent gets everyone up. The run ends when nobody is standing.
- **Difficulty:** more health on Agents, a bigger crowd and more attacks at once. The attacks themselves stay the same.
- **Dodging:** your own game decides whether you were hit by a bolt or hazard, so a dodge on your screen counts.
- **Records:** co-op earns unlocks. Records and Clearance Tiers stay solo.

### Between runs

Death ends the run. You keep new **options**, never permanent power:

- New upgrades, salvage, weapons and Agents join the pool. Each comes from a feat, such as reaching 55 m/s. [unlocks.gd](godot/run/unlocks.gd) lists them.
- Clearing a run unlocks the next Clearance Tier.
- Every run has a seed. Enter it to play the same run again.
- Best times and ranks are saved.

## Milestones

Each milestone ends with something playable. Move on when its question has a good answer.

### 1 · Practice — in progress

**Does moving and shooting feel great?**

- [x] Hover on its own key, with no zoom
- [x] Grapple, dash, slide, dive, hover, wall climbs, wall jumps, wall skims and mantles
- [x] Carbine, shotgun, Locator and Blaster
- [x] Skitterer, Weaver, Strider, Kestrel and Warden
- [x] Loitering, Free Practice and Traversal Trial
- [ ] Finish the open checks listed in the [README](README.md#open-work-for-milestone-1)

### 2 · First run in Loitering — built, then replaced and removed

**Do upgrades make you want one more run?** Yes. A run of ten waves proved out Momentum, tricks, upgrades, salvage and the results screen. The waves and Agents replaced it, and it is gone from the game.

### 3 · Loitering agent hunt — built, then redesigned

**Is hunting three Agents fun in one Space?** Not enough. The best plan was to ignore the small machines, and nobody could tell what an Agent had learned. The wave loop replaced it.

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
- [x] Replace the three Agents with waves that end in one. Add scrap and guards, so small machines matter.
- [x] Give each Agent its own body, movement and fixed attacks.
- [x] Make the grapple and each Space worth using, and rest the air dash.
- [x] Give the Strider, Kestrel and Warden bodies to match the small machines: a mantis, a bird of prey and a horned beetle.
- [ ] Playtest it with people who have not seen it. Tune the groups, scrap, guards and upgrade odds.

**Done when** players clear a wave without being told to, and can say what each Agent does after one fight.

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

### 5 · Full run — playtest now

**Is the whole hunt worth finishing?**

- [x] Build Breaking In, Resisting and Eviction.
- [x] Build the Landlord.
- [x] Extend Clearance Tiers to full runs. Records start over, and open tiers carry over.
- [x] Finish the Landlord's taunts, from smug in Loitering to rattled in Eviction, and add a voice.
- [x] Rebalance upgrades and evolutions, so a full build does not erase the Landlord.
- [x] Give each Space its own scenery, and the Landlord a proper body.
- [ ] Playtest it. Tune runs to 20–30 minutes without inflated health or forced waiting.

**Done when** a first win feels earned and leads to another run.

### 6 · Online co-op — playtest now

**Is it better with friends?** One player hosts up to three others. Offline play never needs a connection.

- [x] Synchronize players, Agents, upgrades and contracts.
- [x] Decide how upgrades, revives and difficulty work for a group.
- [x] Join with a code, with no port forwarding.
- [ ] Play it over a real connection. Tune the scaling, revives and how it feels with delay.

### 7 · Polish — next

**Does it feel finished?** What the review asked for that is not built yet.

- [ ] A theme for each Agent and the Landlord, and a signature sound for each attack
- [ ] A long, slow collapse for the Landlord, with the camera on it
- [ ] Bigger flashes and scorch marks for blasts
- [ ] Salvage that triggers something, beside the plain boosts
- [ ] More to unlock
- [ ] A harder second lap after the Landlord, for anyone who wants to renew the lease (proposal)

Gameplay runs on fixed 120 Hz steps from explicit player commands, separate from the camera, sound and HUD.

## Design rules

1. **Movement is the best defence and the best offence.** If standing still or floating safely wins, fix that first.
2. **Every attack can be read and dodged.** No attack requires one specific trick to survive.
3. **Harder means smarter enemies.** Change timing, attacks and combinations before adding health.
4. **Show, do not tell.** Rewards and Agents are visible up front. If a mechanic needs a sentence during a fight, change the mechanic.
5. **No filler.** No exit hunts, stragglers, currencies or stationary cores to break.

## Open questions

- **Is 20 pieces the right number?** Playtests will show whether builds come together too slowly or get lost in the noise.
- **Should co-op clears open Clearance Tiers?** They do not for now.
- **How long should an air dash rest?** 1.8 seconds for now. Too short and dashing wins again. Too long and it feels stuck.
- **Does the vagrant answer back?** The Landlord talks. The vagrant could stay silent or reply.
- **Names.** The Agents, upgrades and salvage have working names. Keep them for now and revisit them during playtests.
