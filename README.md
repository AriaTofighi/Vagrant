# Vagrant

Vagrant is a third-person movement shooter. Swing above the machines in Loitering, dive into a slide to reload, and build a loadout to bring down the Agents in your way. Then face the Landlord, alone or with up to three friends.

[![Vagrant trailer: swinging through the Spaces, fighting Agents and facing the Landlord](docs/trailer.webp)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/trailer.mp4)

[Download Vagrant for Windows or macOS](https://github.com/AriaTofighi/Vagrant/releases/latest) · [Watch the trailer with sound (MP4)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/trailer.mp4) · [Build from source](#build-from-source)

**[v0.3.0](https://github.com/AriaTofighi/Vagrant/releases/tag/v0.3.0)** includes the full Agent hunt, solo or in online co-op, along with Free Practice and Traversal Trial. Both builds are unsigned. On Windows x64, extract the ZIP and keep `Vagrant.exe` and `Vagrant.pck` together. On macOS, extract the ZIP and open `Vagrant.app`. The universal build supports Apple silicon and Intel Macs.

**The hunt** — Clear three waves in each Space, bring down the Agent that answers, and build a loadout on the way to the Landlord in the fifth. Play solo or with up to three friends online. The full run and co-op are built but not yet tuned by play. See the [roadmap](ROADMAP.md).

## Practice

Select **Solo**, choose **Enemy difficulty** and **Starting weapon**, then select **Start run**. You keep that weapon for the whole run. Select **Practice** for **Free Practice** and **Traversal Trial**. Use the mouse, the arrow keys and Enter, or a controller. The menu remembers your last choice. Locked difficulties and weapons say what opens them. Leave **Seed** empty for a new run, or enter the code from a results screen to play that run again. Select **Co-op** to play with friends.

### Co-op

One player hosts and up to three join. Everyone needs the same version of the game.

1. The host opens **Co-op**, chooses a weapon and **Enemy difficulty**, and selects **Host**. The page shows the addresses to share.
2. Everyone else opens **Co-op**, chooses a weapon, types that address and selects **Join**.
3. The host selects **Start run**. Nobody can join once it has started.

On the same network, use the address on the host's page. Over the internet, the host forwards UDP port 27641 to their computer and shares their public address. A private network such as a VPN also works.

- **Upgrades:** everyone gets their own choices and builds their own loadout. The fight waits until everybody has chosen. Salvage goes to the whole group.
- **Contracts:** everyone votes. The host settles a tie.
- **Kills:** Momentum and health go to whoever made the kill. When an Agent falls, everyone heals.
- **Down:** at zero health you go down. A teammate who stays within 3.4 m for 3 seconds picks you up with 40% health. A fallen Agent or an opened medical crate gets you up too. The run ends when everyone is down.
- **Difficulty:** each extra player adds 60% to Agent health and 25% to other machines, two machines to each group and one more attack at a time.
- **Records:** co-op runs count towards unlocks, but not records or Clearance Tiers.

Opening the menu does not pause a co-op run. If the host leaves, the run ends for everyone.

Open **Settings** to adjust controls, camera, display, audio, or practice options. During a run, press **Esc** to pause. Select **Resume** to continue or **Main Menu** to leave the run. You can also change modes under **Game → Practice mode** while paused. This restarts the course when you resume.

**Loitering** is the first level. After you choose an upgrade, the arena takes shape as the camera descends. The three-second countdown starts as the camera nears your character. You can move throughout the intro. Fire or grapple to take over the camera early. The first drop beacon appears at zero, when the run clock starts.

The arena spans 224 m. Use the white grapple lights to cross the open center. Follow the bank to carry speed around the bowl or slide downhill from any direction. Each side has a pair of walls near the rim for alternating wall jumps.

A Space is three waves and then one Agent. A run is five Spaces: Loitering, Trespass, Breaking In, Resisting and Eviction. The last holds only the Landlord.

1. **A wave lands in small groups.** Each comes down in one or two places ahead of you. The next arrives when the last is nearly gone. The three bars at the upper left fill as you go.
2. **Clearing a wave pays an upgrade** and a little health.
3. **After the third wave, the Agent drops in.** It wears a crown in the world, on the radar and on its health bar.
4. **At half health it calls guards.** Bright lines join it to them, and nothing hurts it until they fall. Then it is stunned and open.

- **Grapple into machines.** A strike destroys anything small and cracks the larger ones open: they are stunned, and take 50% more damage while they glow gold. You get your air dash back, but you can be hit on the way in.
- **Earn each strike.** You hold one at a time. Killing with your gun or hooking a gold ring brings it back. The gold bracket beside your health shows it is ready.
- **Climb walls.** Push into a wall in the air to run up it for half a second, and over the top if you reach it. You get one climb until you land, jump to another wall or grapple somewhere new.
- **Jump off walls.** Press jump in the air beside a wall. It launches you and gives your air dash back. The same wall works once until you land, jump off another or grapple somewhere new. Machines cannot be kicked.
- **Air dashes take a moment to return.** Landing gives one back 1.8 seconds after you used it. A strike or a wall jump gives it back at once.
- **Gold rings do the Space's work for you.** Hook one and it goes off, holds your swing, then takes 15 to 24 seconds to come back.
- **Machines leave gold scrap.** It flies to you, heals you and feeds Momentum. This is how you stay alive, so the small ones are worth the shots.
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

| Space | Where | Its rule | Its gold rings |
| --- | --- | --- | --- |
| **Loitering** | A shopping square under a giant clock | Stand around for 4 seconds and a spotlight finds you, followed by Skitterers. | Bells. The toll stuns every machine within 42 m. |
| **Trespass** | The grounds of a manor | A watchtower sweeps the yards. If a beam catches you in the open, bolts fly faster and beams follow you more tightly for 5 seconds. A roof shakes it off. A sunken lane runs round under the decks, out of the light. | Lamps at the foot of the tower. They turn the light on the machines for 7 seconds. It burns and stuns them, and stops looking for you. |
| **Breaking In** | Inside a bank vault | It goes down. Each wave you clear opens a shutter to the next of three levels. | Safes. They drop on whatever is below. |
| **Resisting** | A burning prison city | Every 13 seconds one set of walls sinks and the other rises, after a 2-second warning. A rising wall throws you up, and hurts any machine it lifts. | Counterweights. The walls change places at once. |
| **Eviction** | A street of crooked houses, by moonlight | The Landlord, and all four rules in turn. | Safes, for the Landlord. |

**The Landlord** has four quarters. Each brings in the rule of an earlier Space. Nothing hurts them while they show it off, and then they are out of breath and take 50% more damage. Shoot the lit windows. One hit never skips a quarter.

The Landlord talks to you through the run and grows less sure of themselves as you get closer. **Landlord taunts** turns off the lines and the voice.

### Unlocks

Runs earn new options, never permanent power. **Settings → Unlocks** lists each one and how to earn it. The Locator, the Blaster, five upgrades and one piece of salvage start locked. If you have played an earlier version, you keep every gun. Beating the Landlord lets any of the nine Agents turn up in Loitering. Clearing a Clearance Tier opens the next.

A run's code holds its seed and the options it drew from. Start with the same gun and difficulty to get the same Agents, salvage and choices. Runs with a chosen seed, practice aids or developer tools are not saved and earn nothing.

There are 23 shared upgrades in five families: Speed, Tricks, Blasts, Shots and Shock. Each gun adds a family of its own. Most have up to three levels. The second level of a shared upgrade makes it stronger, and the third adds something new, such as shots that explode or a shield that bursts when it breaks. Each family has its own symbol and color. The rim around the symbol shows the rarity, and the marks at the bottom of a card show its level. Upgrades you own, and the rest of their families, are more likely to appear. Effects can set each other off, so an exploding enemy can start a chain.

Your first Agent kill lets you evolve your gun. Pick one of two forms and keep it for the run. Three more upgrades for each gun turn up among the shared ones.

| Gun | Evolutions | Upgrades |
| --- | --- | --- |
| Carbine | **Rail Order** pierces everything in line with slow, heavy shots. **Runaway Fire** raises the fire rate by up to 70% as you shoot on the move. | **Paid in Full** returns rounds for core hits. **Return Address** bounces misses into an enemy. **Marked** sets off a blast after repeated hits. |
| Shotgun | **Final Demand** fires one long-range slug. **Both Barrels** fires two shells and throws you backwards in the air. | **Personal Space** loads shells for close kills. **Heating Bill** sets enemies alight. **Air Rights** tightens the pattern in the air. |
| Locator | **Swarm** gathers darts around you, then sends them together. **Party Line** links enemies so they share damage. | **Forwarding** sends a new dart after a kill. **Knock Knock** fires darts from wall jumps and grapple strikes. **Late Fees** adds damage for each dart in an enemy. |
| Blaster | **Sinkhole** drags enemies in before it bursts. **Break Clause** scatters four more blasts. | **Raise the Roof** launches you with your own bursts. **Afterglow** leaves burning plasma. **Growing Concern** strengthens orbs in flight. |

**Momentum** raises your damage by up to 50%. Build it with swings, grapple strikes, wall jumps, slides and dives within 40 m of an enemy, and by landing tricks, hitting gold cores and killing at close range. A dash holds it up without building it. Running does neither. It drains about a second after your last move or when you stay far from the fight, and each hit costs some. Landing shots while you hover holds off the drain. Kills within 30 m restore health. Closer kills, larger enemies and more Momentum restore more. With the Shotgun, you take 30% less damage while an enemy is within 11 m.

Skitterers leap at low flyers and Striders charge into the air, so keep changing direction. Hover refills slowly here. Grapple strikes, slingshots, wall skims and dive slides load 30% of your magazine and cancel a reload. Chain different tricks within 2.5 seconds to load up to 60%.

The game's AI pilot plays in the trailer. In a development build, press **F9** on the title screen or select **AI Pilot**. **Pilot skill** controls aiming and movement. Choose **Enemy difficulty** (Clearance Tier), **Rounds to clear** and **Seed**, then select **Watch run**. **Experienced** and **Save recording** are on by default. Press **Space** to pause, **H** to hide the pilot display or **Esc** to stop and return to the recordings. See the [Loitering pilot guide](docs/arena-pilot.md) for playback, statistics and video export. To see how much the game leans on one move, [train the pilot without it](docs/balance-trials.md).

**Free Practice** has no timer. Enemy attacks start over the far combat deck. Turn off **Enemy attacks** to practice across the entire arena with passive targets. You can also enable invulnerability, unlimited ammunition, unlimited hover and immediate enemy respawns. Choose the squad under **Encounter**: **Full Triad** (default), **Strider (Solo)**, **Kestrel (Solo)**, **Warden (Solo)** or **Crossfire Squad** (one Strider, two Kestrels and one Warden). **Clearance Tier** runs from **Tier 0 · Standard** to **Tier 5 · Vagrant Protocol**. Higher tiers shorten windups and recoveries, track faster, shorten your hit protection and add one upgrade per enemy. Changing either list rebuilds the squad when you resume. After the last enemy falls, the squad returns after 1.2 seconds, or on the next tick with immediate respawns. Select **Reset targets** to restore all targets without moving your character.

In Free Practice, turn right at spawn for four distance lanes and a fifth bay for shooting over low cover. Each weapon has a pad at spawn: cyan for the carbine, gold for the shotgun, white for the Locator and violet for the Blaster. For movement drills, take the right turn closer to the launch edge. This path stays clear of the firing lanes.

**Traversal Trial** is a separate circuit without enemy attacks. Move, jump, slide, dash or grapple to start the clock. Cross the ten gates in order. Gold marks the current gate and cyan marks the next one. Choose your own route between them. Press T to restart. A fall below the circuit also restarts the run. Pauses do not count.

Each split shows elapsed time and the difference from your best run at that gate. Negative values mean you are ahead. The finish panel lists all ten splits. The game saves your fastest time and splits locally in `user://traversal-v1.dat`. Runs under five minutes also save a ghost with 30 poses per second. Toggle **Race your best ghost** in Game settings. The ghost has no collision and does not affect grapple selection.

### Arena route

Hold W and jump at the gold line, 10 m from spawn. Hold the right mouse button to grapple the center arch. Its central socket is 26 m past the edge and 11 m above the launch deck.

Follow the three arches to the combat arena. The first is straight ahead, the second is 5 m left of center and the third is 6 m right of center. Cyan marks the start of each landing. On the two intermediate decks, gold arrows point toward the next arch and a gold stripe marks takeoff.

To practice one swing at a time, land on each deck and jump again at the gold stripe. To stay airborne, look toward the next arch as you pass under the current one. Release on the upswing and grapple again before you touch down. After the third swing, pass either side of the central barrier to reach the combat deck.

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
| **LUNGE** | Strider, a fast ground rusher | It plants and draws a coral line, then locks its aim for the last third of the windup. Dash, slide, jump or grapple off the line. Shoot the gold core on its chest or back while it skids to a stop. From Tier 3 it leaps onto cover. |
| **LOCK** | Kestrel, a high sniper | A coral laser tracks you at a capped turn rate and freezes for the final 0.15 seconds. Curve, dash late or break sight behind cover. Its gold reactor shows from below. From Tier 4 it fires twice. |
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

The carbine fires 9 rounds per second with no random spread. Its 30-round magazine takes 1.25 seconds to reload. Recoil moves your aim after each shot. The carbine starts at 0.40° and increases to 0.60° per shot. The total rise stops at 2.4°. Release the trigger for 0.14 seconds to start the 0.28-second recovery. Pull down to compensate during a burst. The shotgun lifts your aim by 1.05° per shot. In Loitering, carbine damage starts to drop at 38 m and reaches 40% at 72 m. Free Practice has no carbine falloff.

The eight-shell shotgun cycles in 0.72 seconds. Its 4° half-angle gives a pattern about 0.98 m wide at 7 m and 1.96 m at 14 m. The sight ring shows the pattern at the center aim point. Each pellet deals 26 damage through 15 m, then gradually drops to 20% at 32 m and beyond. The carbine and shotgun trace up to 320 m.

The **Locator** fires 12 darts per second at 72 m/s. Each dart turns towards an enemy within 10° of its path and 48 m, as long as nothing blocks the way. The turn is limited, so a wide shot at close range still misses. Darts favor the enemy in your sights, then spill over to its neighbors. They leave sleeping Agents alone unless you aim at one. A dart deals 18 damage, which gives 216 damage per second on one body against the carbine's 252. Damage starts to drop after 40 m of flight and reaches 40% at 70 m. The magazine holds 40.

The **Blaster** fires an orb every 0.62 seconds at 85 m/s. It bursts on contact or as it passes close to a machine. Against flying machines it acts like flak: an orb bends slightly towards one within 8° of its path and bursts up to about 3 m away. Orbs aimed at a machine on the ground ignore anything flying past. The blast deals 120 damage at the center and falls to 45% at its 5.5 m edge. It reaches around armor but not through walls, and it cannot hurt you. A direct hit on a gold core takes the core multiplier. The cell holds 8. Darts and orbs keep the damage bonuses you had when you fired.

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

Aim at a machine and grapple to reel yourself in. You strike it, bounce clear and get your air dash back. Speed adds damage. The gold bracket around an enemy shows when it is in reach. A gray one means your strike is spent: kill with your gun or hook a gold ring to earn it back. Until then the hook goes past machines to whatever is behind them.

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

## Main menu check

Run `godot --headless --path godot --script res://tools/title_check.gd` to check navigation, text layout and the framing of the title shot at five window sizes.

## Settings check

Run `godot --headless --path godot --script res://tools/settings_check.gd` to check the settings menu. It measures every tab at five window sizes, then checks saved values, defaults and key binding.

## Benchmark check

Run `godot --headless --path godot --script res://tools/benchmark_check.gd` to check that the benchmark fields the Full Triad and repeats the same route on every lap. It does not measure frame rates.

## Developer tools

Debug builds add a **Dev** page to the pause menu during a Solo run. Set any upgrade to any level there, or use these actions. Start any other build with `-- --dev-tools` to include them. A run that uses these tools is never saved.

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

This developer tool measures how a movement or combat change affects a full run: three swings, return fire, a wall jump and a landing. Record the scripted route before and after the change, then compare the numbers. It is separate from the Display menu benchmark, which measures frame rate. It uses the default movement and controls. It ignores saved settings. It fights one Tier 0 Warden. The Display menu benchmark runs against the Full Triad and has its own script, as does the short jump replay. Recordings and benchmark results from before December 22, 2026 used different enemies, so do not compare them with new ones.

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

To make a standalone build, install the matching export templates and create a `build` folder at the repository root. Export with the **Windows x64** or **macOS** preset. The project uses Forward+, Jolt and 120 physics ticks per second.

The four player weapons use edited OpenAI Sound recordings in `godot/audio`, named after each gun. Solo, Co-op, Free Practice and Traversal Trial use the same 60-second stereo loop, `practice.ogg`, on the Ambience channel. The menu breeze and machinery fade out when play starts. The original `shot` and `blast` clips still play for enemy attacks and explosions.

To regenerate the Blaster's impact sounds and the legacy dart and orb clips, install NumPy, SciPy and SoundFile and run `python art/arsenal_audio.py`. The Locator and Blaster models come from `blender --background --python art/build_arsenal.py`. Add `-- --preview` to render `art/arsenal.png`.

The Solo intro includes three stereo WAV files. To regenerate them, install NumPy, SciPy and SoundFile, then run `python art/arrival_audio.py`. In **Settings → Audio**, **Ambience** controls the camera descent and **Movement** controls the suit scan and teleport.

The Landlord's voice is synthesized too. Run `python art/voice.py` to regenerate it.

The Skitterer and Weaver models come from `blender -b -t 0 -P art/build_enemies.py -- skitterer weaver`. The score has two extra layers that build with speed and danger. Run `python art/score.py layers` to regenerate them.

## License and credits

The [MIT license](LICENSE) covers the original code and assets. [Chakra Petch](godot/art/fonts/OFL.txt) and [Barlow Semi Condensed](godot/art/fonts/Barlow-OFL.txt) use the SIL Open Font License. The following Freesound excerpts in `art/foley` are CC0.

- [Ar15-Real Recording.wav by SuperPhat](https://freesound.org/people/SuperPhat/sounds/432366/) supplied report.wav (75–135 ms). This is the first attack of the processed rifle burst.
- [carbine single.wav by cognito perceptu](https://freesound.org/people/cognito%20perceptu/sounds/46655/) supplied carbine.wav (400–1400 ms) for the crack and outdoor reflections.
- [Saiga 12k Gunshot by Kobrakon47](https://freesound.org/people/Kobrakon47/sounds/569309/) supplied shotgun.wav (137–787 ms) for the close shotgun sound.
- [Medium distance shotgun 1.wav by moosegravy](https://freesound.org/people/moosegravy/sounds/431825/) supplied range.wav (541–1381 ms) for the shotgun and echoes.
- [shotgun_rack.wav by Pacifici](https://freesound.org/people/Pacifici/sounds/351226/) supplied rack.wav (233–873 ms) for the opening and closing action.

The old hitmarkers used [Opening a Can by Colonnades](https://freesound.org/people/Colonnades/sounds/807889/). The original excerpts remain in seal.wav (267–344 ms), tab.wav (2167–2209 ms) and lid.wav (2246–2310 ms).
