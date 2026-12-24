# Vagrant

Vagrant is a third-person movement shooter. Swing above the machines in Loitering, dive into a slide to reload, and build a loadout to bring down the Agents in your way. Then face the Landlord, alone or with up to three friends.

[![Vagrant trailer: swinging through the Spaces, fighting Agents and facing the Landlord](docs/trailer.webp)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/trailer.mp4)

[Download Vagrant for Windows or macOS](https://github.com/AriaTofighi/Vagrant/releases/latest) · [Watch the trailer with sound (MP4)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/trailer.mp4) · [Build from source](#build-from-source)

**[v0.4.0](https://github.com/AriaTofighi/Vagrant/releases/tag/v0.4.0)** includes the full Agent hunt, solo or in online co-op, along with Free Practice and Traversal Trial. Both builds are unsigned. On Windows x64, extract the ZIP and keep `Vagrant.exe` and `Vagrant.pck` together. On macOS, extract the ZIP and open `Vagrant.app`. The universal build supports Apple silicon and Intel Macs. From v0.4.0 on, Windows builds update themselves.

**The hunt** — Clear three waves in each Space, bring down the Agent that answers, and build a loadout on the way to the Landlord in the fifth. Play solo or with up to three friends online. The full run and co-op are built but not yet tuned by play. See the [roadmap](ROADMAP.md).

## Vagrant Studio

Run [Open Vagrant Studio.cmd](Open%20Vagrant%20Studio.cmd) on Windows. On other systems, run `python3 tools/studio/server.py` from the repository. Studio needs Python 3.10 or newer. It opens a local browser page. Close the terminal to stop the server.

- **Game Design** opens [DESIGN.md](DESIGN.md). Search the sections and answers in the contents list. **Split** shows the Markdown source and preview together.
- **Upgrades** includes all upgrades, weapon evolutions and salvage. Edit names, card text and combat values. Keep fields such as `{damage_pct}` in the text. The game inserts the number for the current level. Offer weight is a percentage of the usual draw weight. Zero disables the card. Salvage and evolutions use separate rules.
- **Compare** asks which of three upgrades you would take. Select a card to save your pick and draw the next three. **Skip trio** records nothing. **Undo last simulated pick** cancels the most recent choice made here. Automatic draws favour upgrades you have seen less often at level 1. They can include shared cards and cards for one weapon. You can also set each card and level yourself.
- **Compare → View results** shows picks divided by offers, with the lowest rates first. It counts the picks you make here and the ones from your [recorded Solo runs](docs/human-runs.md). Choose **My runs** or **Simulated** to see one kind. New recordings load when you open the results or come back to the window. Filter by level or select a card to review it. **Keep**, **Rework** and **Remove** record decisions and advance to the next unreviewed card. They do not change the catalogue.

Studio saves the three offers, their levels, your pick and your review decisions in `.studio/preferences.json` on this computer. Git ignores this file. Results count only offers for the current version of each card. Earlier picks stay in the file. Picks from recordings go in `.studio/recorded-picks.json`, so they remain if you delete a recording. Use the rates to find cards to investigate. A low rate can reflect personal taste or the other cards in the offer.

**Ctrl+S** saves the current file and keeps a backup in `build/studio-history/`. If another editor changed the file, copy your pending edits before reloading. Card edits update [the catalogue](godot/run/catalogue.gd). Restart the local game from source to use them. Exported builds need a new export. Triggers, level count, weapon family and artwork still require source edits.

## Practice

Select **Solo**, choose **Enemy difficulty** and **Starting weapon**, then select **Start run**. You keep that weapon for the whole run. Select **Practice** for **Free Practice** and **Traversal Trial**. Use the mouse, the arrow keys and Enter, or a controller. The menu remembers your last choice. Locked difficulties and weapons say what opens them. Leave **Seed** empty for a new run, or enter the code from a results screen to play that run again. Select **Co-op** to play with friends.

### Co-op

One player hosts and up to three join. Everyone needs the same version of the game.

1. The host opens **Co-op**, chooses a weapon and **Enemy difficulty**, and selects **Host**. The page shows a code to share.
2. Everyone else opens **Co-op**, chooses a weapon, types that code and selects **Join**.
3. The host selects **Start run**. Nobody can join once it has started.

Nobody needs to forward a port. The game asks a [small server](server/README.md) to introduce the players, then they connect directly. If their routers do not allow that, the server passes the game along. Directly connected players can see each other's IP address.

If the server does not answer, the host's page shows an address instead. Friends on the same network or VPN type that in place of a code.

- **Upgrades:** everyone gets their own choices and builds their own loadout. The fight waits until everybody has chosen. Salvage goes to the whole group.
- **Contracts:** everyone votes. The host settles a tie.
- **Kills:** Scrap heals the player who made the kill. When an Agent falls, everyone heals.
- **Down:** at zero health you go down. A teammate who stays within 3.4 m for 3 seconds picks you up with 40% health. A fallen Agent or an opened medical crate gets you up too. The run ends when everyone is down.
- **Difficulty:** each extra player adds 60% to Agent health and 25% to other machines, two machines to each group and one more attack at a time.
- **Records:** co-op runs count towards unlocks, but not records or Clearance Tiers.

Opening the menu does not pause a co-op run. If the host leaves, the run ends for everyone.

Open **Settings** to adjust controls, camera, display, audio, or practice options. During a run, press **Esc** to pause. Select **Resume** to continue or **Main Menu** to leave the run. You can also change modes under **Game → Practice mode** while paused. This restarts the course when you resume.

**Loitering** is the first level. After you choose an upgrade, the arena takes shape as the camera descends. The three-second countdown starts as the camera nears your character. You can move throughout the intro. Fire or grapple to take over the camera early. The first drop beacon appears at zero, when the run clock starts.

The arena spans 224 m. Sidestep incoming shots and slide under fire. Save the grapple for an escape to a white light or a wall when enemies close in. Follow the bank to carry speed around the bowl or slide downhill from any direction. Each side has a pair of walls near the rim for alternating wall jumps.

A Space is three waves and then one Agent. A run is five Spaces: Loitering, Trespass, Breaking In, Resisting and Eviction. The last holds only the Landlord.

1. **Groups overlap.** Look for drop warnings on up to three sides. The next group gets its warning when the number of enemies left falls to 65% of the last group size, or after 6 seconds. Change direction often. If you keep running in a straight line, a group can land beside your route. The three bars at the upper left fill as you go.
2. **Clearing a wave pays an upgrade** and restores 15 HP.
3. **After the third wave, the Agent drops in.** It wears a crown in the world, on the radar and on its health bar.
4. **At half health it calls guards.** Bright lines join it to them, and nothing hurts it until they fall. Then it is stunned and open.

- **Grapple into machines.** A strike destroys anything small and cracks the larger ones open: they are stunned, and take 50% more damage while they glow gold. You get your air dash back, but you can be hit on the way in.
- **Earn each strike.** You hold one at a time. A gun kill brings it back. The gold bracket beside your health shows it is ready.
- **Climb walls.** Push into a wall in the air to run up it for half a second, and over the top if you reach it. You get one climb until you land, jump to another wall or grapple somewhere new.
- **Jump off walls.** Press jump in the air beside a wall. It launches you and gives your air dash back. The same wall works once until you land, jump off another or grapple somewhere new. Machines cannot be kicked.
- **Air dashes take a moment to return.** Landing gives one back 1.8 seconds after you used it. A strike or a wall jump gives it back at once.
- **Machines leave gold scrap.** The glowing shards fly to you automatically. Each restores 1 HP. A Skitterer drops 1, a Weaver drops 3, larger machines drop 6 and Agents drop 18. Below 40% health, a kill within 10 m gives 2 extra shards. The white number beside your health shows how much you recovered.
- **The first Agent of a run evolves your gun.** Later ones pay a Rare or better upgrade.
- **Contracts:** after each Agent, sign one of two for the next Space. Each shows the Agent at the end of it. The first pays two pieces of salvage. The hard one brings a tougher Agent and bigger groups, and pays another Rare or better upgrade. You never meet the same Agent twice in a run.
- You enter the next Space at full health with your build.
- **Your build** is under the wave bars. Hold **Tab**, or press the right stick, for the full list and what each upgrade does.
- A card for an upgrade you own shows its whole effect, with the old number struck out beside the new one.
- A gold beam marks the upgrade crate on top of a climb. Its place changes between runs. Opening it brings two larger machines. From the second Space on, it only offers upgrades you already own. The white beam in the south marks a medical crate.
- In your first runs, a key appears for each move you have not made yet. It goes once you make it.

Each Agent has its own body and its own few attacks. Below half health it uses the same ones harder.

| Agent | Looks like | Fights with |
| --- | --- | --- |
| **The Constable** | A riot officer with a shield for a fist | A charge, a stomp and a fan of bolts |
| **The Runner** | A courier on sprung legs | Leaps to where you are heading, with bolts from the air. The ring shows where it lands. |
| **The Bailiff** | A winch in a long coat | A chain along a marked line that hauls you in for a stomp. Break the line before it locks. |
| **The Witness** | An eye with lashes | A tracking beam and bolts, then a decoy with its own beam |
| **The Informant** | An empty trench coat with dishes for ears | A weak beam that spots you, then volleys |
| **The Surveyor** | A walking theodolite | Stakes out a plot around you, then switches on the fence. Leave before it closes or go over the top. |
| **The Turnkey** | A cell with keys for arms | A slam, a ring of bolts, and mortars if you stay away |
| **The Magistrate** | A robe, a wig and a gavel | Shells where you are about to land. Change direction in the air or get under a roof. |
| **The Locksmith** | A padlock on legs | A ring of blasts that go off in turn, then one in the middle. Wait inside, then leave before the last. |

Loitering holds the Constable, the Witness or the Turnkey until you beat the Landlord. The Bailiff, the Surveyor and the Locksmith appear from the third Space on.

| Space | Where | Its rule |
| --- | --- | --- |
| **Loitering** | A shopping square under a giant clock | Stand around for 4 seconds and a spotlight finds you, followed by Skitterers. |
| **Trespass** | The grounds of a manor | A watchtower sweeps the yards. If a beam catches you in the open, bolts fly faster and beams follow you more tightly for 5 seconds. A roof shakes it off. A sunken lane runs round under the decks, out of the light. |
| **Breaking In** | Inside a bank vault | It goes down. Each wave you clear opens a shutter to the next of three levels. |
| **Resisting** | A burning prison city | Every 13 seconds one set of walls sinks and the other rises, after a 2-second warning. A rising wall throws you up, and hurts any machine it lifts. |
| **Eviction** | A street of crooked houses, by moonlight | The Landlord, and all four rules in turn. |

**The Landlord** has four quarters. Each brings in the rule of an earlier Space. Nothing hurts them while they show it off, and then they are out of breath and take 50% more damage. Shoot the lit windows. One hit never skips a quarter.

The Landlord talks to you through the run and grows less sure of themselves as you get closer. **Landlord taunts** turns off the lines and the voice.

### Unlocks

Runs earn new options, never permanent power. **Settings → Unlocks** lists each one and how to earn it. The Locator, the Blaster, four upgrades and one piece of salvage start locked. If you have played an earlier version, you keep every gun. Beating the Landlord lets any of the nine Agents turn up in Loitering. Clearing a Clearance Tier opens the next.

A run's code holds its seed and the options it drew from. Start with the same gun and difficulty to get the same Agents, salvage and choices. Runs with a chosen seed, practice aids or developer tools are not saved and earn nothing.

Standard offers include two weapon upgrades and one other choice while those options are available. The opening draw skips specialist airborne upgrades. The second wave of each Space offers weapon upgrades. The first Agent lets you choose between two permanent forms of your gun for this run. Each gun also has four upgrades of its own.

**High Caliber** adds 10% shot damage per level. **Rapid Fire** adds 12% fire rate per level. **Opening Salvo** rewards a full magazine, and **Last Call** rewards firing down to the last round. Shot bonuses add together before core and weapon evolution multipliers apply.

**Bank Shot** bounces to a nearby enemy within 14 m for 35% of the original hit. At level 3 the shot can return to the original target after a bounce. **Dead Center** adds 25%, 50% or 75% to Carbine core damage. **Quick Step** increases run and sprint speed by 9%, 16% or 23% and helps you change direction. **Padding** reduces damage by 8%, 15% or 22%. The card shows the level you will get and highlights the change in gold.

**Aftershock** and **Static Charge** appear once you have an upgrade that can trigger them. Aftershock repeats blasts from upgrades such as Marked or Chain Reaction. Static Charge also works with shocks from upgrades such as Bank Shot.

| Gun | Evolutions | Upgrades |
| --- | --- | --- |
| Carbine | **Rail Order** pierces everything in line with slow, heavy shots. **Runaway Fire** raises the fire rate by up to 70% as you shoot on the move. It holds that rate through a 0.3-second change of direction. | **Dead Center** increases core damage. **Paid in Full** returns rounds for core hits. **Return Address** bounces misses into an enemy. **Marked** sets off a blast after repeated hits. |
| Shotgun | **Final Demand** fires one long-range slug. **Both Barrels** fires two shells and throws you backwards in the air. | **Full Choke** tightens the spread and extends range. **Personal Space** loads shells for close kills. **Heating Bill** sets enemies alight. **Air Rights** tightens the pattern in the air. |
| Locator | **Swarm** gathers darts around you, then sends them together. **Party Line** links enemies so they share damage. | **Guidance** lets darts turn faster. **Forwarding** sends a new dart after a kill. **Knock Knock** launches extra darts every 20 shots. **Late Fees** adds damage for each dart in an enemy. |
| Blaster | **Sinkhole** drags enemies in before it bursts. **Break Clause** scatters four more blasts. | **Wide Load** increases blast radius. **Raise the Roof** launches you with your own bursts. **Afterglow** leaves burning plasma. **Growing Concern** strengthens orbs in flight. |

**No Fixed Address** adds damage when you strafe and keeps the bonus for a quarter second when you reverse direction. **Foot Traffic** adds damage when an enemy is within 12 m. **Whiplash** boosts a short burst after a dash or grapple. **Trick Shot** lets you reload enhanced rounds by narrowly dodging a bolt. **Rebound** shocks nearby enemies when you take a hit, kick off a wall or land a grapple strike. **Live Wire** sends shocks from a core hit to nearby enemies.

To unlock **Sonic Boom**, narrowly dodge eight bolts in one run. **Foot Traffic** requires five kills within 12 m in one run. **Static Charge** requires 12 core hits in one run.

**Exit Plan** activates when you survive a hit that takes you below 35% health. You get a 25-point shield at level 1 and 40 points at levels 2 and 3. It lasts until spent or until you enter the next Space. Level 3 also restores your ground dash and one air dash. It takes 20 seconds to recharge. To trigger it again, recover to at least 35% health and cross that threshold again.

**Kinetic Plating** gives you a shield for 2 seconds when you narrowly dodge a bolt or start a slide. It absorbs 14 damage at level 1 and 22 at higher levels. It takes damage before Exit Plan and recharges in 6 seconds. At level 3 it explodes if a hit breaks it.

**Hard Landing** clears enemy bolts and damages enemies when you land from a jump, dive or long fall. The radius increases from 6 to 8 to 10 m. It recharges in 4 seconds and stays ready if you land away from enemies and bolts. **Backdraft** leaves a blast behind a ground or air dash every 2 seconds. **Sonic Boom** triggers when two enemies are within 10 m. It recharges in 4 seconds, or 2.5 seconds at level 3. The icons for these upgrades and both shields show recharge progress.

**Clean Getaway** gives back one air dash and 8% hover charge on each kill. The first kill after a ground dash also cuts 0.25 seconds from its remaining cooldown. None of these upgrades shorten the 6-second grapple cooldown.

Solo wave sizes before contracts, crates or other reinforcements are shown below. Difficulty changes enemy health, movement and attack timing. The wave counts are the same on every tier.

| Space | Wave 1 | Wave 2 | Wave 3 |
| --- | ---: | ---: | ---: |
| Loitering | 9 | 15 | 22 |
| Trespass | 18 | 24 | 31 |
| Breaking In | 24 | 31 | 40 |
| Resisting | 31 | 40 | 50 |

The first solo wave has five enemies in the first group and four in the second. Each group has one Weaver. Skitterers follow you during the warning if you back away. Step sideways just before the jump. Weavers fire fans with a gap that alternates sides, aimed streams and rings. Step through the gap to keep firing. With **Slipstream**, a close dodge past a bolt gives 20% or 30% more fire rate for 2 seconds. A grapple release or strike gives the same bonus. At level 3, the first half second of a new boost costs no ammo.

**Fresh Legs** reduces the ground dash cooldown by 0.1 seconds per copy, down to 0.65 seconds. **Air Miles** adds 15% or 25% damage as soon as you leave the ground. It lasts for 0.4 seconds after landing. With the Shotgun, you take 20% less damage when the nearest enemy is within 7 m. This protection fades to zero at 14 m.

Skitterers leap at low flyers and Striders charge into the air, so keep changing direction. During a hover, weapon damage can restore up to 60% of the charge you spend. Kills and tricks give their bonuses separately. Grapple strikes, slingshots, wall skims and dive slides load 30% of your magazine and cancel a reload. Chain different tricks within 2.5 seconds to load up to 60%.

The game's AI pilot plays in the trailer. In a development build, press **F9** on the title screen or select **AI Pilot**. **Pilot skill** controls aiming and movement. Choose **Enemy difficulty** (Clearance Tier), **Rounds to clear** and **Seed**, then select **Watch run**. **Experienced** and **Save recording** are on by default. Press **Space** to pause, **H** to hide the pilot display or **Esc** to stop and return to the recordings. See the [Loitering pilot guide](docs/arena-pilot.md) for playback, statistics and video export. To see how much the game leans on one move, [train the pilot without it](docs/balance-trials.md).

**Free Practice** has no timer. Enemy attacks start over the far combat deck. Turn off **Enemy attacks** to practice across the entire arena with passive targets. You can also enable invulnerability, unlimited ammunition, unlimited hover and immediate enemy respawns. Choose the squad under **Encounter**: **Full Triad** (default), **Strider (Solo)**, **Kestrel (Solo)**, **Warden (Solo)** or **Crossfire Squad** (one Strider, two Kestrels and one Warden). **Clearance Tier** runs from **Tier 0 · Standard** to **Tier 5 · Vagrant Protocol**. Higher tiers increase health by 3% per tier, up to 15%. Movement speed increases by up to 18%. Enemies track faster and spend less time preparing attacks and recovering. Higher tiers also shorten your hit protection and unlock new enemy attacks. Changing either list rebuilds the squad when you resume. After the last enemy falls, the squad returns after 1.2 seconds, or on the next tick with immediate respawns. Select **Reset targets** to restore all targets without moving your character.

In Free Practice, turn right at spawn for four distance lanes and a fifth bay for shooting over low cover. Each weapon has a pad at spawn: cyan for the carbine, gold for the shotgun, white for the Locator and violet for the Blaster. For movement drills, take the right turn closer to the launch edge. This path stays clear of the firing lanes.

**Traversal Trial** is a separate circuit without enemy attacks. Move, jump, slide, dash or grapple to start the clock. Cross the ten gates in order. Gold marks the current gate and cyan marks the next one. Choose your own route between them. Press T to restart. A fall below the circuit also restarts the run. Pauses do not count.

Each split shows elapsed time and the difference from your best run at that gate. Negative values mean you are ahead. The finish panel lists all ten splits. The game saves your fastest time and splits locally in `user://traversal-v1.dat`. Runs under five minutes also save a ghost with 30 poses per second. Toggle **Race your best ghost** in Game settings. The ghost has no collision and does not affect grapple selection.

### Arena route

Hold W and jump at the gold line, 10 m from spawn. Hold the right mouse button to grapple the center arch. Its central socket is 26 m past the edge and 11 m above the launch deck.

Follow the three arches to the combat arena. The first is straight ahead, the second is 5 m left of center and the third is 6 m right of center. Cyan marks the start of each landing. On the two intermediate decks, gold arrows point toward the next arch and a gold stripe marks takeoff.

Release on the upswing and land on the next deck. Wait for the hook timer to clear before jumping again at the gold stripe. After the third swing, pass either side of the central barrier to reach the combat deck.

### Side routes

| Route from spawn | Exercise |
| --- | --- |
| Left, high lane | Climb the 3.0, 3.3 and 3.6 m steps. Turn toward the arches. Use the final hanging socket to swing onto the left side of the combat deck. |
| Left, low lane | Turn at **WALL KICKS**. Jump between the two walls, then grapple the cyan socket at the exit. Jump and air dash across the two 17 m gaps. |
| Right, hover lane | Jump toward the first landing. Near the top of the jump, press Space again and hold it to hover, then shoot the two raised plates. Hits restore hover charge. Release Space to land. |
| Right, slide lane | Follow the arrows to the 32 m ramp. Slide between the cyan lines and under the beam. Fire at the plates beyond it. |
| Right, dive lane | Jump from the 8 m drop beside the ramp. Press Ctrl in the air and hold it through landing. Aim for the staggered dash platforms and follow the ramp up to combat. |

Follow the gold arrows before each dash gap. They point toward the next landing. Cyan corners mark its near edge.

Press **T** to restart from spawn in either mode. You can change the restart key under **Controls**.

After a fall in the arena, you return to the last exercise deck you stood on. A flyover does not set a retry point. The outer islands retain the deeper fall limit. To travel back without a reset, turn around at either **RETURN** marking and follow the gold sockets.

Speed is hidden by default. Enable **Settings → Game → Speed display** to see current and peak speed above the weapon display. The peak survives a fall and clears when the course restarts.

### Combat deck

Cross the cyan edge to enter combat. Leaving the deck area cancels every telegraph and attack, clears incoming shots and hazards, and stands the squad down. The side sockets let you swing around the squad. Use the raised cover to break sight and mantle back into the fight. Marked climb walls stand on both flanks: the east wall near the front and the west wall further back.

A white chevron marks each larger enemy. It turns coral during an attack and gold when the enemy is exposed. A small bar above it shows damage. Arrows on the screen edge point to off-screen attacks, and to every enemy once four or fewer remain. The enemies never start two attacks at the same moment.

In combat, the upper-right radar turns with the camera. The inner ring marks 30 m and the outer ring marks 60 m of horizontal distance. Coral dots mark Skitterers and Weavers. Diamonds mark Striders, Kestrels, Wardens and bosses. Gold marks salvage carriers. A small arrow points up or down when an enemy is at least 4 m above or below you.

| Cue | Enemy | Answer |
| --- | --- | --- |
| **LUNGE** | Strider, a fast ground rusher | It plants and draws a coral line, then locks its aim for the last 45% of the windup. Dash, slide, jump or grapple off the line. Shoot the gold core on its chest or back while it skids to a stop. From Tier 3 it leaps onto cover. |
| **LOCK** | Kestrel, a high sniper | The laser brightens and stops tracking 0.15 seconds before the first shot. From Tier 4 a second beam follows 0.62 seconds later. When that laser brightens, you have 0.30 seconds to step sideways. Aim for the gold reactor underneath. |
| **WAVE** | Warden, a shielded anchor | It slams a coral shockwave across the deck. Jump, grapple, hover or stand on cover to clear it. From Tier 2 a burning ring stays on the floor for 3 seconds. It lobs a mortar at players who stay more than 26 m away. |
| **FLANK** | Warden recovery | Its facing stays locked. Shoot the gold reactor on its back and crown. Its cyan front shield takes reduced damage. |

### Weapons and armor

Silver hit markers with flat tips indicate front armor. White indicates a body hit and gold indicates a core hit. A mixed shot shows gold if any pellet hits the core. Each pellet uses the multiplier for the face it hits. The game adds the damage for each target before rounding.

| Hit location | Multiplier | Carbine | All 13 shotgun pellets at full damage |
| --- | ---: | ---: | ---: |
| Front armor | 0.55× | 15 | 186 |
| Side or rear body | 1× | 28 | 338 |
| Gold core | 2× (carbine 2.5×) | 70 | 676 |

From Tier 3, armor drops to 0.40× and cores rise to 2.25×. The carbine always gets another 25% on cores.

The carbine fires 9 rounds per second with no random spread. Its 30-round magazine takes 1.25 seconds to reload. Recoil moves your aim after each shot. The carbine starts at 0.14° and increases to 0.21° per shot. The total rise stops at 0.84°. Release the trigger for 0.14 seconds to start the 0.28-second recovery. Pull down to compensate during a burst. The shotgun lifts your aim by 1.05° per shot. In Loitering, carbine damage starts to drop at 38 m and reaches 40% at 72 m. Free Practice has no carbine falloff.

The eight-shell shotgun cycles in 0.72 seconds. Its 4° half-angle gives a pattern about 0.98 m wide at 7 m and 1.96 m at 14 m. The sight ring shows the pattern at the center aim point. Each pellet deals 26 damage through 15 m, then gradually drops to 20% at 32 m and beyond.

Every gun fires projectiles. Carbine rounds travel at 360 m/s and shotgun pellets at 280 m/s, for up to 320 m. They keep pace with the target that was under your crosshair, so you do not have to lead it. A carbine round that passes within 16 cm of a machine, or a pellet within 9 cm, still counts as a body hit.

The **Locator** fires 12 darts per second at 95 m/s. Each dart can turn up to 120° per second towards a visible enemy within 7° of its path and 48 m. A wide shot at close range can still miss. Darts favor the enemy in your sights until two darts are chasing it, then spread across nearby targets. They leave sleeping Agents alone unless you aim at one. A dart deals 20 damage, which gives 240 damage per second on one body against the carbine's 252. Damage starts to drop after 40 m of flight and reaches 40% at 70 m. The magazine holds 40.

The **Blaster** fires an orb every 0.62 seconds at 85 m/s. It bursts on contact or as it passes close to a machine. An orb bends slightly towards a flying machine within 8° of its path and bursts up to about 3 m away. Orbs aimed at a machine on the ground ignore anything flying past. A direct hit deals 110 damage. The blast radius is 5 m, with 30% damage at the edge. Growing Concern increases the radius and damage as the orb travels. At level 3, an orb that travels 30 m reaches a 7.5 m radius and deals 143 damage on a direct body hit. Blasts bypass armor, stop at walls and cannot hurt you. Only a direct hit gets the core multiplier. The cell holds 8. Every round keeps the damage bonuses you had when you fired.

**Paid in Full** skips the single-round refund on shots boosted by Last Call. Its level 3 bonus still reloads a third of the magazine on a core kill.

### Default controls

| Action | Default input |
| --- | --- |
| Move | WASD. Sprint forward automatically. |
| Fire | Left click |
| Grapple | Hold the right mouse button. Steer with WASD to power the jets. |
| Jump, climb and mantle | Press Space to jump, or to jump off a wall. Push into a wall in the air to climb it and mantle. |
| Booster dash | Press Shift on the ground or in the air for the same 0.17-second burst. A ground dash stays flat on the deck and has a 0.85-second cooldown. In the air, Shift spends one dash charge. With the cable attached, it boosts your swing. |
| Slide and dive | Hold Ctrl to slide. Press Ctrl in the air to dive. Keep it down through landing to slide. A dive only pays off after a 3.4 m drop or an air dash. |
| Hover | Press Space in the air and hold it, or hold F. Hover starts once you stop rising. Holding Space from the ground is only a jump. Beside a wall, Space jumps off it instead. Turn off **Hover with Jump** in the settings to use only F, or turn on **Toggle hover** to press F once. |
| Change weapons | In Free Practice, Q or mouse wheel to swap. Press 1 for the carbine, 2 for the shotgun, 3 for the Locator or 4 for the Blaster. |
| Reload | R |
| See your build | Hold Tab. Solo play pauses. |
| Both modes | T to restart. F3 for diagnostics. Esc to pause. |

On a controller, the sticks move and look:

| Button | Action |
| --- | --- |
| LT / RT | Grapple / fire |
| LB / RB | Booster dash / hover |
| A / B | Jump, and hover in the air / slide and dive |
| X / Y | Reload / next weapon in Free Practice |
| Right stick press | See your build |
| Start / Back | Pause / restart |

In menus, A confirms, B goes back, and LB and RB turn the settings pages. **Settings → Controls** sets how fast the stick turns and whether it slows near an enemy. Controller buttons cannot be changed yet.

During a swing, use W to accelerate when facing forward. Turn to look back and use S to continue in the same direction. Space stays available for a mantle. Once the hook attaches, press Shift with a movement key to steer the boost along the swing arc. With no movement key held, the boost follows your current swing. A dash before the hook attaches cancels the shot.

After release, use W+A or W+D to turn in the air at high speed. Press Shift with a direction to turn more sharply. Look upward on a forward or forward-diagonal air dash to climb toward higher grapple angles while trading a portion of the flat dash burst; sideways and backward dashes stay level. A sideways air dash carries 88% of your horizontal speed or gives you the normal dash burst, whichever is faster.

Keep steering through touchdown to turn while you slow down. Pull back to brake. At a ledge, jump and keep moving toward the lip. If the ledge is too high for a mantle, you run up the wall for half a second first. Press Space on the way to jump off instead. From a standing jump that reaches ledges up to about 8 m.

### Advanced movement

| Move | Default input | Result |
| --- | --- | --- |
| Wall skim | Sprint and jump alongside a wall. Keep steering along it and press Space again while close to the wall. | You kick off at a shallow angle. At higher speeds, more of the kick goes along the wall. |
| Dash slide | Press Shift on the ground, then press or hold Ctrl during the dash. | You drop into a slide with the full dash speed. Press Space during the dash instead to jump and carry the burst into the air. |

If you swing toward a wall, release the cable before the climb or wall jump. A mantle leaves the lip at 10 m/s or your climb speed, whichever is faster. Hold Ctrl through the top of the mantle to slide along the deck.

Look above your health bar for the move name. If the speed display is on, you also see your horizontal speed before and after the move. The result stays visible for 1.5 seconds. Link different moves in that window to increase the chain count. Timed releases and dive-to-slide transfers count too. The count gives no speed or score bonus. Press F3 to see the last result until another move replaces it or you reset.

### Grappling

The grapple has a **6-second cooldown** after release, a strike, a miss or a canceled shot. Each kill takes a second off, even while you swing. A grapple strike that kills clears it. The timer appears beside your health. Press again when it clears. Holding the button during cooldown does not queue a shot. If the hook never fires, it stays ready. Landing does not shorten the wait.

Aim at a machine and grapple to reel yourself in. You strike it, bounce clear and get your air dash back. The gold bracket around an enemy shows when it is in reach. A gray one means your strike is spent: kill with your gun to earn it back. Until then the hook goes past machines to whatever is behind them.

The hook flies to the point selected when you fire. A 30 m shot takes about 0.06 seconds. You can look away during flight. Release the grapple to cancel. The cable only pulls after the hook arrives.

Aim assist favors unused arches. Aim directly at a wall or pylon within 30 m to select it when the assisted arch is more than 18° from the crosshair.

To swing around a pylon, catch its side and steer along your path. A fast, tight turn increases jet thrust and the available release bonus even when the cable is horizontal.

To pump a swing, press and hold Ctrl as you descend on a taut cable. Watch for bright bands on the cable and listen for the rising cable sound. Let go of Ctrl at the bottom. Holding it on the way up slows the climb.

For a long launch, release the grapple at the bottom or during the first 40° of the climb. A two-note chime and gold sparks confirm a well-timed release on a fast, loaded swing. Near the speed limit you can still hear the chime even when the gold bars show little extra speed.

The hook preserves motion across the cable. The first pull builds over 0.12 seconds. The next new anchor in the air gives up to 85% of a full pull. A fast pass needs less assistance. A wall jump restores one dash and keeps your current pull strength. Landing restores the full pull.

- The open corners mark the next anchor. A gold dot indicates an unused anchor. A smaller dot indicates a partial pull.
- The closed diamond marks the attached hook. When the cable takes the load, the diamond turns gold and the two marks below the sight appear. A new anchor restores a spent air dash at this point.
- Release when the two gold bars meet for the strongest bonus. Returning to the same arch or nearby points on the same wall before landing gives no extra pull, dash or release bonus.

### Practice controls

Try the marked beam at the bottom of the right ramp. Slide under it, let go of Ctrl and fire at the plate beyond it. The character stays low until there is room to stand. Sliding off an edge with Ctrl held gives a normal fall.

Slide out of a run or sprint for a burst of up to 6.5 m/s, to a limit of 26 m/s. The burst takes 3 seconds to come back. A dash or swing that is already faster keeps its speed and does not use it.

Steer across a slide to turn, or pull back to brake. Slopes change your speed. To dive after leaving an edge, release Ctrl and press it again in the air. Hold it through touchdown to transfer some downward speed into the slide. A low impact sound and a fan of dust indicate a speed gain.

Steer at impact to turn up to 45° into the slide, even if you are already above the speed limit for the boost. A shallow landing gives no boost.

Jump as you land from a swing or dash to carry your speed. Repeated jumps gradually reduce excess speed. The same rule applies to manual jumps and automatic hopping.

Use **Settings → Controls** to change bindings, set grapple and aim independently to hold or toggle, and enable automatic hopping. Wheel inputs work for discrete actions.

**Coming from v0.1.0?** Hold the right mouse button to grapple. Hold Space in the air to hover, Shift to dash and Q to switch weapons.

## Progress

The [roadmap](ROADMAP.md) covers the full game, how a run works and what each milestone needs.

| Milestone | Status | Goal |
| --- | --- | --- |
| 1 · Practice | In progress | Finish the offline course and tune movement, combat and sound. |
| 2 · Loitering run | Ready for playtesting | Tune the waves, upgrades and boss fight. |
| 3 · Loitering | Ready for playtesting | Clear three waves and bring down one Agent in the first full Space. |
| 4 · Short run | Ready for playtesting | Connect two Spaces with upgrades and a choice of contract. |
| 5 · Full run | Ready for playtesting | Complete all five Spaces and face the Landlord. |
| 6 · Online co-op | Ready for playtesting | Let one player host up to three others. Keep offline play independent. |

### Available in Practice

- Third-person camera, grappling, wall climbs, wall jumps, mantles, air dashes, and swing boosters.
- Floating islands, four distance lanes, a cover bay, a hover drill, a timed traversal circuit, and four weapons with separate reloads and recoil.
- Music, spatial effects, saved controls and settings, replay tools, and a benchmark.

### Open work for Milestone 1

- Check swing timing, braking, low catches, landing speed and camera clearance.
- Check mantles, island routes, arena edges and the fall warning.
- Check pellet hits, weapon changes, reloads, hit sounds, movement audio, the music loop and saved levels.
- Check the Traversal Trial results with long key names. Compare the same route on Windows x64 and Apple Silicon.

## Movement and animation

See the [arena and HUD design guide](docs/arena-and-hud.md) for platform materials, route markings, retry points and HUD priorities.

See the [movement and animation notes](docs/movement-and-animation.md) for the run cycle, diagonal movement, aiming transitions, and checks for future changes.

See the [grapple and momentum notes](docs/grapple-and-momentum.md) for cable tension, air steering, wall jumps, mantles and anchor selection.

## Running the checks

While you work, run `python tools/check.py changed`. It runs only the checks for files you edited since they last passed. Run `python tools/check.py` for every check before you finish, which takes about a minute. Checks never write to your saved settings or records. Add words to pick checks by name, such as `python tools/check.py hunt hover`. When you run one check yourself, add `--fixed-fps 120` after `--headless`. Without it, Godot holds the simulation to real time.

## Ground movement checks

Run `godot --headless --path godot --script res://tools/roll_check.gd` to test the ground dash with the default controls. The check measures the 21-tick dash from rest, verifies that it stays flat, respects the cooldown and carries its speed into a Ctrl slide, and checks that the pose never inverts.

Run `godot --headless --path godot --script res://tools/encounter_check.gd` to check every encounter preset at Tier 0 and Tier 5. The check confirms the squad spawns inside the combat deck, keeps telegraph starts apart, clears hazards when you leave the deck and resets the squad after a full kill.

Run `godot --headless --path godot --script res://tools/momentum_check.gd` to compare manual jumps and auto-hop on a flat lane. The check compares speed on every tick, checks the first jump for lost momentum and repeats ground dash jumps to check the speed limit.

## Adding an enemy

1. Write the enemy in `godot/combat/enemies/`, extending `enemy.gd` or an existing enemy.
2. Add an entry to `godot/combat/enemy_catalog.gd` with its ID, script and spawn details.
3. Put the ID in a wave in `godot/combat/wave_spawner.gd` or a Free Practice squad in `godot/combat/squads.gd`.
4. Give the Landlord a line for it under `KILLED_BY` in `godot/run/landlord.gd`.

Run `godot --headless --path godot --script res://tools/catalog_check.gd` afterwards. It reports missing entries and unknown IDs, then spawns every enemy in both arenas and waits for it to attack.

## Loitering checks

Run `godot --headless --path godot --script res://tools/arena_run_check.gd` to check a run from the first upgrade to the results. It covers air attacks, trick reloads, every upgrade and piece of salvage, The Constable, winning, losing and restoring Free Practice afterwards. `wave_arena_check.gd` covers the arena itself and the first two waves.

## Co-op check

Run `godot --headless --fixed-fps 120 --path godot --script res://tools/coop_check.gd` to play real sessions over loopback, with every player's game in one process. It covers joining, shared machines and attacks, rescues, contracts, all five Spaces and players who leave. It does not simulate a slow connection. Name tests after `--` to run only those.

Raise `VERSION` in `godot/network/coop.gd` whenever a message between players changes.

`online_check.gd` joins with codes over WebRTC, through a signaling server on this computer. It needs Node. Run `npm ci` in `server` once, then `python tools/check.py online`.

## Main menu check

Run `godot --headless --path godot --script res://tools/title_check.gd` to check navigation, text layout and the framing of the title shot at five window sizes.

## Settings check

Run `godot --headless --path godot --script res://tools/settings_check.gd` to check the settings menu. It measures every tab at five window sizes, then checks saved values, defaults and key binding.

## Benchmark check

Run `godot --headless --path godot --script res://tools/benchmark_check.gd` to check that the benchmark fields the Full Triad and repeats the same route on every lap. It does not measure frame rates.

## Developer tools

To collect your own gameplay for AI training, open **Solo**, turn on **Record for AI** and start a run. With FFmpeg on your PATH, each attempt automatically saves a silent MP4 and a matching data file. Select **Open folder** to see both. See the [human recording guide](docs/human-runs.md) for setup and timing.

While you play from source, Vagrant automatically trains on finished Solo recordings. In **F9 → AI Pilot**, turn on **Imitate my play** and select **Experienced** for the closest match. **Average** reacts more slowly and **Expert** reacts faster. See [training and evaluation](docs/human-runs.md#train-the-imitation-pilot) for requirements and report details.

Debug builds include **Settings → Dev**. To enable it in other builds, start the game with `-- --dev-tools`.

Turn on **Allow all Solo difficulties** to choose any tier from 0 to 5 under **Solo → Enemy difficulty**. The game remembers the setting. It leaves weapon unlocks and co-op difficulty unchanged. Runs above your earned tier give no records or unlocks. Runs on earned tiers still count under the usual rules.

During a Solo run, the **Dev** page also lets you set upgrade levels and use the actions below. Using any of these actions or editing your build disables records and unlocks for that run.

| Key | Action |
| --- | --- |
| F1 | Offer an upgrade |
| F2 | Refill health, hover and ammunition |
| F4 | Defeat the Agent you are fighting, or the closest one |
| F10 | Clear the Space |

**Settings → Unlocks** also gets a button that opens every unlock and Clearance Tier for good.

## Weapon checks

Run `godot --headless --fixed-fps 120 --path godot --script res://tools/gun_check.gd` to check every gun's evolutions and upgrades, including a live hunt with each evolution.

Run `godot --headless --path godot --script res://tools/arsenal_check.gd` to check the Locator and the Blaster. It covers weapon selection, reloads, damage rates, dart steering, crowds, blast range, moving fliers, cover and rounds still in the air at a restart. Name tests after `--` to run only those.

Run `godot --headless --path godot --script res://tools/range_check.gd` to check recoil, manual compensation and recovery. The script also checks the shotgun pattern, sight ring, armor and mixed core hits against a stationary Warden at 7 m and 14 m. It compares damage rates at 26 m. It repeats the shooting checks at both ends of the camera distance slider.

## Traversal & Combat

This developer tool measures three swings, return fire, a wall jump and a landing. It disables the grapple cooldown for consecutive swings and otherwise uses the default movement and controls. It ignores saved settings. Record the scripted route before and after a change, then compare the numbers. The route has one Tier 0 Warden. The Display menu benchmark measures frame rate against the Full Triad and has its own script, as does the short jump replay. Recordings and benchmark results from before December 22, 2026 used different enemies, so do not compare them with new ones.

Use Godot 4.8 with an imported project. Run these examples from the repository root. Give each recording a new output folder. Use 60, 120 or 240 FPS. Physics runs at 120 Hz.

Run `godot --headless --path godot --script res://tools/freestyle_check.gd` to check that the scripted route still completes.

```powershell
godot --path godot --script res://tools/freestyle.gd -- route 120 "$PWD/build/route" phase-1
godot --path godot --script res://tools/freestyle.gd -- replay 60 "$PWD/build/replay60" phase-1 "$PWD/build/route/commands.json"
godot --path godot --script res://tools/freestyle.gd -- record 240 "$PWD/build/manual" phase-1
godot --path godot --script res://tools/freestyle.gd -- standing 120 "$PWD/build/standing" phase-1
godot --path godot --script res://tools/freestyle.gd -- fast 120 "$PWD/build/fast" phase-1
```

- `route` starts at rest, runs to the gold line and attempts the three main arches. It fires back at the Warden, releases the cable and approaches the eastern pylon for a wall jump. Check `crossed_three_airborne`, `taut_ticks` and `jet_ticks` in the summary. The command exits with 1 if the route is incomplete.
- `standing` and `fast` approach the first arch from rest and from an air dash. Compare the catch points in `simulation.json` before comparing the runs. Each entry in `summary.catches` records the flight in physics ticks, speed across the cable before and after attachment, minimum length, speed at first tension and exit speed. Missing tension or exit data means the event did not occur.
- `record` captures live input. Press Esc to save. Recording also ends on defeat or after two minutes. The route checkpoints refer to the main arches.
- `replay` applies the recorded commands and aim on each tick. Use the same input file for all comparisons. Running `route` again would let the driver adjust its aim to the new physics.

The output contains three files. `commands.json` stores the settings, build label and one row per tick with movement X/Y, action bits in header order, yaw, pitch, recoil, weapon slot and signed weapon steps. New recordings use format 4. Format 3 still loads. `simulation.json` stores motion, posture, cable, weapon and encounter data. Tick numbers start at zero. `frames.json` stores render intervals and percentiles in microseconds.

In `simulation.json`, `dash_grounded` marks a dash that started on the deck. The `skim_gain` value gives the speed redirected along the wall in m/s.

Each shot records hit counts and unrounded damage by target ID and location. The `applied` field gives the rounded amount sent to each target, including any overkill. The combat summary counts shots and pellets that hit the Warden, damage by location, dashes and grapple catches from wake-up until either combatant falls. Lateral time counts movement across the line to the Warden at 3 m/s or faster. Encounter time and total course time are separate.

## Build from source

Open `godot/project.godot` in Godot 4.8 stable, press **F5**, then select **Solo** and **Start run**.

To make a standalone build, install the matching export templates and create a `build` folder at the repository root. Export with the **Windows x64** or **macOS** preset. On Windows, keep `libwebrtc_native.windows.template_release.x86_64.dll` beside `Vagrant.exe`. Without it, co-op only works by address. The project uses Forward+, Jolt and 120 physics ticks per second.

### Release an update

Released Windows builds after v0.3.0 look for a newer release on GitHub at launch. They download it in the background and offer a restart on the title screen. If the new version fails to start, the old one comes back. macOS builds link to the download page instead. A build run from source never checks.

1. Set the same version in `godot/project.godot` and in both presets in `godot/export_presets.cfg`, then commit. Players on an equal or later version are not offered the release.
2. Run `python tools/release.py`. It exports both builds, checks them and signs the update. The files go to `build/release/v<version>`.
3. Create a GitHub release tagged `v<version>` and attach all four files, then publish it. Drafts and prereleases are not offered to players. A release without `update.json` turns updates off until the next one that has it.

The signing key is `.vagrant-release/update-key.pem` in your user folder. Set `VAGRANT_UPDATE_KEY` to use another path. Back it up, and never commit it. The game only accepts updates signed with it, so if it is lost, everyone has to download the next version by hand.

`python tools/update_test.py` runs real updates between small test programs, including a broken release and a forged one.

The four player weapons use edited OpenAI Sound recordings in `godot/audio`, named after each gun. Solo, Co-op, Free Practice and Traversal Trial use the same 60-second stereo loop, `practice.ogg`, on the Ambience channel. The menu breeze and machinery fade out when play starts. The original `shot` and `blast` clips still play for enemy attacks and explosions.

To regenerate the Blaster's impact sounds and the legacy dart and orb clips, install NumPy, SciPy and SoundFile and run `python art/arsenal_audio.py`. The Locator and Blaster models come from `blender --background --python art/build_arsenal.py`. Add `-- --preview` to render `art/arsenal.png`. The build bakes the surface of every gun into three textures beside its model, using the recipes in `art/gunsmith.py`.

The Solo intro includes three stereo WAV files. To regenerate them, install NumPy, SciPy and SoundFile, then run `python art/arrival_audio.py`. In **Settings → Audio**, **Ambience** controls the camera descent and **Movement** controls the suit scan and teleport.

The Landlord's voice is synthesized too. Run `python art/voice.py` to regenerate it.

The Skitterer and Weaver models come from `blender -b -t 0 -P art/build_enemies.py -- skitterer weaver`. The score has two extra layers that build with speed and danger. Run `python art/score.py layers` to regenerate them.

## License and credits

The [MIT license](LICENSE) covers the original code and assets. [Chakra Petch](godot/art/fonts/OFL.txt) and [Barlow Semi Condensed](godot/art/fonts/Barlow-OFL.txt) use the SIL Open Font License. Online co-op uses [webrtc-native](https://github.com/godotengine/webrtc-native) 1.2.2 under the MIT license. Its license and those of its libraries are in `godot/addons/webrtc_native`. The following Freesound excerpts in `art/foley` are CC0.

- [Ar15-Real Recording.wav by SuperPhat](https://freesound.org/people/SuperPhat/sounds/432366/) supplied report.wav (75–135 ms). This is the first attack of the processed rifle burst.
- [carbine single.wav by cognito perceptu](https://freesound.org/people/cognito%20perceptu/sounds/46655/) supplied carbine.wav (400–1400 ms) for the crack and outdoor reflections.
- [Saiga 12k Gunshot by Kobrakon47](https://freesound.org/people/Kobrakon47/sounds/569309/) supplied shotgun.wav (137–787 ms) for the close shotgun sound.
- [Medium distance shotgun 1.wav by moosegravy](https://freesound.org/people/moosegravy/sounds/431825/) supplied range.wav (541–1381 ms) for the shotgun and echoes.
- [shotgun_rack.wav by Pacifici](https://freesound.org/people/Pacifici/sounds/351226/) supplied rack.wav (233–873 ms) for the opening and closing action.

The old hitmarkers used [Opening a Can by Colonnades](https://freesound.org/people/Colonnades/sounds/807889/). The original excerpts remain in seal.wav (267–344 ms), tab.wav (2167–2209 ms) and lid.wav (2246–2310 ms).
