# Vagrant

Vagrant is a third-person movement shooter. Dash through the machines of Server Central, dive into a slide to reload, and build a loadout to bring down the Agents in your way. Then face the Oracle, alone or with up to three friends.

[![Vagrant gameplay in Server Central. Select the preview for the 12-second video with sound.](docs/server-central.webp)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/server-central.mp4)

[Download Vagrant for Windows or macOS](https://github.com/AriaTofighi/Vagrant/releases/latest) · [Watch gameplay with sound (MP4)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/server-central.mp4) · [Build from source](#build-from-source)

**[v0.5.2](https://github.com/AriaTofighi/Vagrant/releases/tag/v0.5.2)** includes full runs through the three Spaces, solo or in online co-op, along with Free Practice. Both builds are unsigned. On Windows x64, extract the ZIP and keep `Vagrant.exe` and `Vagrant.pck` together. On macOS, extract the ZIP and open `Vagrant.app`. The universal build supports Apple silicon and Intel Macs. From v0.4.0 on, Windows builds update themselves.

| Page | What it covers |
| --- | --- |
| [Design](DESIGN.md) | What the game is and why, its Spaces, its Agents and what has been settled |
| [Roadmap](ROADMAP.md) | What is left to do |
| [Development](docs/development.md) | Checks, Vagrant Studio, developer tools and releases |
| [Progression](docs/progression.md) | How levels, upgrades and evolutions work, and how to add to them |
| [Arena and HUD](docs/arena-and-hud.md) | How to build platforms, Spaces, the HUD and menus |
| [Movement and animation](docs/movement-and-animation.md) | What to check before changing how the player moves |
| [AI pilot](docs/arena-pilot.md), [recording your own runs](docs/human-runs.md), [balance trials](docs/balance-trials.md) | The pilot, how it learns from you and what it measures |
| [Co-op server](server/README.md) | Hosting the server behind join codes |

## Playing

Select **Solo**, choose **Enemy difficulty** and **Starting weapon**, then select **Start run**. You keep that weapon for the whole run. Select **Practice** to try moves and weapons without a run. Use the mouse, the arrow keys and Enter, or a controller. The menu remembers your last choice. Locked difficulties and weapons say what opens them. Leave **Seed** empty for a new run, or enter the code from a results screen to play that run again. Select **Co-op** to play with friends. After a run, select **Build** (X on a controller) to see your upgrades and evolutions.

Open **Settings** to adjust controls, camera, display, audio, or practice options. During a run, press **Esc** to pause. Select **Resume** to continue or **Main Menu** to leave the run. You can also switch between a run and Free Practice under **Game → Practice mode** while paused. This restarts the course when you resume.

The first drop beacon appears after a three-second countdown, when the run clock starts. You can move throughout the intro. Press Fire to take over the camera early.

### A run

A Space is three waves and then one Agent. A run is three Spaces: Server Central, Memory Lane and The White Room. Each has a rule of its own, and [the design page](DESIGN.md#the-game-today) lists them with every Agent's attacks and how to answer them.

1. **Groups overlap.** Look for drop warnings on up to three sides. The next group gets its warning when the number of enemies left falls to half the last group size or less, or after 7 seconds. Large crowds can delay the next group. Change direction often. If you keep running in a straight line, a group can land beside your route. The three bars at the upper left fill as you go.
2. **Clearing a wave opens your upgrades,** one for each level you gained, and restores 20 HP. You have 2 seconds to recover before the next fight.
3. **After the third wave, the Agent drops in.** It wears a crown in the world, on the radar and on its health bar.
4. **At half health, the first two Agents call guards.** Bright lines join the Agent to them, and nothing hurts it until they fall. Then it is stunned and open. The Oracle changes phase instead.

- **Use your Exploit.** Press E or the right mouse button. Glitch's is the EMP, a pulse around you that damages, slows and marks enemies. The ring around its icon shows when it is ready.
- **Dash through machines.** Glitch passes through machines and bolts while dashing. Hazards on the ground still hurt.
- **Climb walls.** Push into a wall in the air to run up it for a moment, and over the top if you reach it. You get one climb until you land, or jump to another wall.
- **Jump off walls.** Press jump in the air beside a wall. It launches you and gives your air dash back. The same wall works once until you land or jump off another. Machines cannot be kicked.
- **Air dashes take a moment to return.** Landing gives one back about a second after you used it. A wall jump gives it back at once.
- **Machines leave gold scrap.** The glowing shards fly to you automatically. Each restores 1 HP. A Skitterer drops 1, a Weaver drops 3, larger machines drop 6 and Agents drop 18. Below 40% health, a kill within 10 m gives 2 extra shards. The white number beside your health shows how much you recovered.
- **Each Agent improves your next choices.** One of your upgrades is Rare or better.
- **Contracts:** after each Agent, choose one of two ways into the next Space. The first shows a kind of upgrade, and your next choices lean that way. The hard one brings a tougher Agent and bigger groups, and pays an Epic or better upgrade.
- **You heal between Spaces.** You enter the next one at full health with your build.
- **Your build** is under the wave bars. Hold **Tab**, or press the right stick, to see it as pictures by family. Point at one, or use the D-pad, for its details. In co-op this shows every player's weapon, class, evolutions and upgrades.
- A card for an upgrade you own shows its whole effect, with the old number struck out beside the new one.
- A gold beam marks the upgrade crate at the end of a climb. Its place changes between runs. Opening it brings two larger machines. It makes your next upgrade Rare or better. A white beam marks a medical crate.
- In your first runs, a key appears for each move you have not made yet. It goes once you make it.

Skitterers follow you during the warning if you back away. Step sideways just before the jump. Weavers fire fans with a gap that alternates sides, aimed streams and rings. Step through the gap to keep firing. With **Slipstream**, a close dodge past a bolt or a dash through an enemy makes you fire faster for 2 seconds.

Skitterers leap at low flyers and Striders charge into the air, so keep changing direction. During a hover, weapon damage can restore up to 60% of the charge you spend. Kills and tricks give their bonuses separately. Wall skims and dive slides load 30% of your magazine and cancel a reload. Close dodges and dashes through machines load less. Chain different tricks within 2.5 seconds to load up to 60%.

With the Shotgun, you take 20% less damage when the nearest enemy is within 7 m. This protection fades to zero at 14 m.

**Settings → Display → Retro picture** draws the world with fewer lines and colours, like an old console. Turn it off for a sharp picture. Text is always sharp.

### Levels, upgrades and evolutions

Defeated machines give experience, and a run goes from level 1 to level 30.

- **Each level gives an upgrade.** You choose one of three when the wave ends. Upgrades you own, and ones that suit your build, come up more often. The card shows the level you will get and highlights the change in gold.
- **Levels 6, 12, 18 and 24 also give an evolution point.** Spend it on your weapon, Exploit, movement or passive. Each path has three tiers, so four points can finish one path and start another, or spread across all four. You can keep a point for later.
- **Your class** sets the Exploit, the dash and the passive. It is separate from the weapon. Glitch is the only class so far.

### Unlocks

Runs earn new options, never permanent power. **Settings → Unlocks** lists each one and how to earn it. The Bow, the Blaster and five upgrades start locked. If you have played an earlier version, you keep every gun. Clearing a Clearance Tier opens the next.

A run's code holds its seed and the options it drew from. Start with the same gun and difficulty to get the same waves and contracts, and the same offers if you make the same choices. Runs with a chosen seed, practice aids or developer tools are not saved and earn nothing.

### Co-op

One player hosts and up to three join. Everyone needs the same version of the game.

1. The host opens **Co-op**, chooses a weapon and **Enemy difficulty**, and selects **Host**. The page shows a code to share.
2. Everyone else opens **Co-op**, chooses a weapon, types that code and selects **Join**.
3. The host selects **Start run**. Nobody can join once it has started.

Nobody needs to forward a port. The game asks a [small server](server/README.md) to introduce the players, then they connect directly. If their routers do not allow that, the server passes the game along. Directly connected players can see each other's IP address.

If the server does not answer, the host's page shows an address instead. Friends on the same network or VPN type that in place of a code.

- **Levels:** the group shares its experience, whoever makes the kill.
- **Upgrades:** everyone gets their own choices and builds their own loadout. The fight waits until everybody has chosen.
- **Contracts:** everyone votes. The host settles a tie.
- **Kills:** Scrap heals the player who made the kill. When an Agent falls, everyone heals.
- **Down:** at zero health you go down. A teammate who stays within 3.4 m for 3 seconds picks you up with 40% health. A fallen Agent or an opened medical crate gets you up too. The run ends when everyone is down.
- **Difficulty:** each extra player adds 60% to Agent health and 25% to other machines, two machines to each group and one more attack at a time.
- **Clearance Tiers** advance for each player who wins at or above their highest unlocked tier. Each win opens one tier, up to Tier 5. Personal records stay solo.

Opening the menu does not pause a co-op run. If the host leaves, the run ends for everyone.

### Weapons and armor

Silver hit markers with flat tips indicate front armor. White indicates a body hit and gold indicates a core hit. A mixed shot shows gold if any pellet hits the core. Each pellet uses the multiplier for the face it hits. The game adds the damage for each target before rounding.

| Hit location | Multiplier | Carbine | All 13 shotgun pellets at full damage |
| --- | ---: | ---: | ---: |
| Front armor | 0.55× | 15 | 186 |
| Side or rear body | 1× | 28 | 338 |
| Gold core | 2× (carbine 2.5×) | 70 | 676 |

From Tier 3, armor drops to 0.40× and cores rise to 2.25×. The carbine always gets another 25% on cores.

The carbine fires 9 rounds per second with no random spread. Its 30-round magazine takes 1.25 seconds to reload. Recoil moves your aim after each shot. The carbine starts at 0.14° and increases to 0.21° per shot. The total rise stops at 0.84°. Release the trigger for 0.14 seconds to start the 0.28-second recovery. Pull down to compensate during a burst. The shotgun lifts your aim by 1.05° per shot. In a run, carbine damage starts to drop at 38 m and reaches 40% at 72 m. Free Practice has no carbine falloff.

The eight-shell shotgun cycles in 0.72 seconds. Its 4° half-angle gives a pattern about 0.98 m wide at 7 m and 1.96 m at 14 m. The sight ring shows the pattern at the center aim point. Each pellet deals 26 damage through 15 m, then gradually drops to 20% at 32 m and beyond.

Every gun fires projectiles. Carbine rounds travel at 360 m/s and shotgun pellets at 280 m/s, for up to 320 m. They keep pace with the target that was under your crosshair, so you do not have to lead it. A carbine round that passes within 16 cm of a machine, or a pellet within 9 cm, still counts as a body hit.

Hold fire to draw the **Bow** and let go to shoot. A full draw takes 0.6 seconds and deals 170 damage, or 340 to a core. The next arrow is ready 0.15 seconds later. You can hold a full draw for as long as you like and move freely with it. A quick tap still looses an arrow, but it deals about 18% damage and drops as it flies. A fully drawn arrow flies straight at 150 m/s, keeps pace with the target under your crosshair and goes through two enemies. The sight closes as you draw and turns gold when the draw is full. Damage starts to drop at 50 m and reaches 50% at 85 m. The quiver holds 12. Pressing R during a draw puts the arrow away and reloads.

The **Blaster** fires an orb every 0.62 seconds at 85 m/s. It bursts on contact or as it passes close to a machine. An orb bends slightly towards a flying machine within 8° of its path and bursts up to about 3 m away. Orbs aimed at a machine on the ground ignore anything flying past. A direct hit deals 110 damage. The blast radius is 5 m, with 30% damage at the edge. Blasts bypass armor, stop at walls and cannot hurt you. Only a direct hit gets the core multiplier. The cell holds 8. Every round keeps the damage bonuses you had when you fired.

### Free Practice

**Free Practice** has no timer. Turn off **Enemy attacks** to practice against passive targets. You can also enable invulnerability, unlimited ammunition, unlimited hover and immediate enemy respawns. Only in Free Practice, you can also turn on **Unlimited jumps**, **Unlimited dashes**, **Unlimited wall climb** and **Half gravity** under **Practice aids**. These four settings have no effect on runs. Choose the squad under **Encounter**: **Full Triad** (default), **Strider (Solo)**, **Kestrel (Solo)**, **Warden (Solo)** or **Crossfire Squad** (one Strider, two Kestrels and one Warden). **Clearance Tier** runs from **Tier 0 · Standard** to **Tier 5 · Vagrant Protocol**. Higher tiers increase health by 3% per tier, up to 15%. Movement speed increases by up to 18%. Enemies track faster and spend less time preparing attacks and recovering. Higher tiers also shorten your hit protection and unlock new enemy attacks. Changing either list rebuilds the squad when you resume. After the last enemy falls, the squad returns after 1.2 seconds, or on the next tick with immediate respawns. Select **Reset targets** to restore all targets without moving your character.

Practice is a drained swimming pool. You start on the deck, with the weapon pads in front of you: cyan for the carbine, gold for the shotgun, white for the Bow and violet for the Blaster. The shooting range is on the right, with targets at 8, 16, 26 and 40 m and a bay for shooting over low cover.

Walk down the slope to fight the squad. It attacks once you cross the pale line and stops when you leave the pool.

The walkway around the pool starts on the left and has a spot for each move, in this order: jump, dash, slide, mantle, climb, hover, wall kick, dive, and one more dash back to the deck. If you fall into a gap, you start again in front of it.

Press **T** to restart from spawn. You can change the restart key under **Controls**.

Speed is hidden by default. Enable **Settings → Game → Speed display** to see current and peak speed above the weapon display. The peak survives a fall and clears when the course restarts.

#### Fighting the squad

Leaving the combat floor cancels every telegraph and attack, clears incoming shots and hazards, and stands the squad down. Use the cover to break sight.

A white chevron marks each larger enemy. It turns coral during an attack and gold when the enemy is exposed. A small bar above it shows damage. Arrows on the screen edge point to off-screen attacks, and to every enemy once four or fewer remain. The enemies never start two attacks at the same moment.

In combat, the upper-right radar turns with the camera. The inner ring marks 30 m and the outer ring marks 60 m of horizontal distance. Coral dots mark Skitterers and Weavers. Diamonds mark Striders, Kestrels, Wardens and bosses. A small arrow points up or down when an enemy is at least 4 m above or below you.

| Cue | Enemy | Answer |
| --- | --- | --- |
| **LUNGE** | Strider, a fast ground rusher | It plants and draws a coral line, then locks its aim for the last 45% of the windup. Dash, slide or jump off the line. Shoot the gold core on its chest or back while it skids to a stop. From Tier 3 it leaps onto cover. |
| **LOCK** | Kestrel, a high sniper | The laser brightens and stops tracking 0.15 seconds before the first shot. From Tier 4 a second beam follows 0.62 seconds later. When that laser brightens, you have 0.30 seconds to step sideways. Aim for the gold reactor underneath. |
| **WAVE** | Warden, a shielded anchor | It slams a coral shockwave across the deck. Jump, hover or stand on cover to clear it. From Tier 2 a burning ring stays on the floor for 3 seconds. It lobs a mortar at players who stay more than 26 m away. |
| **FLANK** | Warden recovery | Its facing stays locked. Shoot the gold reactor on its back and crown. Its cyan front shield takes reduced damage. |

## Controls

### Default controls

| Action | Default input |
| --- | --- |
| Move | WASD. Sprint forward automatically. |
| Fire | Left click |
| Exploit | Press E or the right mouse button. |
| Jump, climb and mantle | Press Space to jump. Press it again in the air to double jump. Landing or jumping off a wall restores your air jump. At maximum Low Gravity, you can jump twice in the air. Push into a wall in the air to climb it and mantle. |
| Booster dash | Press Shift on the ground or in the air for the same 0.17-second burst. A ground dash stays flat on the deck and has a 0.85-second cooldown. In the air, Shift spends one dash charge. |
| Slide and dive | Hold Ctrl to slide. Press Ctrl in the air to dive. Keep it down through landing to slide. A dive only pays off after a 3.4 m drop or an air dash. |
| Hover | Hold Space after a double jump, or hold F to hover without using a jump. Hover starts once you stop rising. Holding Space from the ground is only a jump. Beside a wall, Space jumps off it instead. Turn off **Hover with Jump** in the settings to use only F, or turn on **Toggle hover** to press F once. |
| Change weapons | In Free Practice, Q or mouse wheel to swap. Press 1 for the carbine, 2 for the shotgun, 3 for the Bow or 4 for the Blaster. |
| Reload | R |
| See your build | Hold Tab. Solo play pauses. |
| Both modes | T to restart. F3 for diagnostics. Esc to pause. |

On a controller, the sticks move and look:

| Button | Action |
| --- | --- |
| LT / RT | Exploit / fire |
| LB / RB | Booster dash / hover |
| A / B | Jump, and hover in the air / slide and dive |
| X / Y | Reload / next weapon in Free Practice |
| Left stick press | Exploit |
| Right stick press | See your build |
| Start / Back | Pause / restart |

In menus, A confirms, B goes back, and LB and RB turn the settings pages. **Settings → Controls** sets how fast the stick turns and whether it slows near an enemy. Controller buttons cannot be changed yet.

Use W+A or W+D to turn in the air at high speed. Press Shift with a direction to turn more sharply. Look upward on a forward or forward-diagonal air dash to gain height at the cost of some of the flat dash burst; sideways and backward dashes stay level. A sideways air dash carries 88% of your horizontal speed or gives you the normal dash burst, whichever is faster.

Keep steering through touchdown to turn while you slow down. Pull back to brake. At a ledge, jump and keep moving toward the lip. If the ledge is too high for a mantle, you run up the wall for a moment first. Press Space on the way to jump off instead. From a standing jump that reaches ledges up to about 11 m.

### Advanced movement

| Move | Default input | Result |
| --- | --- | --- |
| Wall skim | Sprint and jump alongside a wall. Keep steering along it and press Space again while close to the wall. | You kick off at a shallow angle. At higher speeds, more of the kick goes along the wall. |
| Dash slide | Press Shift on the ground, then press or hold Ctrl during the dash. | You drop into a slide with the full dash speed. Press Space during the dash instead to jump and carry the burst into the air. |

A mantle leaves the lip at 10 m/s or your climb speed, whichever is faster. Hold Ctrl through the top of the mantle to slide along the deck.

Look above your health bar for the move name. If the speed display is on, you also see your horizontal speed before and after the move. The result stays visible for 1.5 seconds. Link different moves in that window to increase the chain count. Dive-to-slide transfers count too. The count gives no speed or score bonus. Press F3 to see the last result until another move replaces it or you reset.

### Slides and dives

In Free Practice, try the low wall on the walkway. The character stays low until there is room to stand. Sliding off an edge with Ctrl held gives a normal fall.

Slide out of a run or sprint for a burst of up to 6.5 m/s, to a limit of 26 m/s. The burst takes 3 seconds to come back. A dash that is already faster keeps its speed and does not use it.

Steer across a slide to turn, or pull back to brake. Slopes change your speed. To dive after leaving an edge, release Ctrl and press it again in the air. Hold it through touchdown to transfer some downward speed into the slide. A low impact sound and a fan of dust indicate a speed gain.

Steer at impact to turn up to 45° into the slide, even if you are already above the speed limit for the boost. A shallow landing gives no boost.

Jump as you land from a dash to carry your speed. Repeated jumps gradually reduce excess speed. The same rule applies to manual jumps and automatic hopping.

Use **Settings → Controls** to change bindings, choose whether hover is held or toggled, and enable automatic hopping. Wheel inputs work for discrete actions.

## Build from source

Open `godot/project.godot` in Godot 4.8 stable, press **F5**, then select **Solo** and **Start run**. The project uses Forward+, Jolt and 120 physics ticks per second. [Development](docs/development.md) covers exports, checks and releases.

## License and credits

The [MIT license](LICENSE) covers the original code and assets. [Chakra Petch](godot/art/fonts/OFL.txt), [Tomorrow](godot/art/fonts/Tomorrow-OFL.txt) and [Barlow Semi Condensed](godot/art/fonts/Barlow-OFL.txt) use the SIL Open Font License. Online co-op uses [webrtc-native](https://github.com/godotengine/webrtc-native) 1.2.2 under the MIT license. Its license and those of its libraries are in `godot/addons/webrtc_native`. The following Freesound excerpts in `art/foley` are CC0.

- [Ar15-Real Recording.wav by SuperPhat](https://freesound.org/people/SuperPhat/sounds/432366/) supplied report.wav (75–135 ms). This is the first attack of the processed rifle burst.
- [carbine single.wav by cognito perceptu](https://freesound.org/people/cognito%20perceptu/sounds/46655/) supplied carbine.wav (400–1400 ms) for the crack and outdoor reflections.
- [Saiga 12k Gunshot by Kobrakon47](https://freesound.org/people/Kobrakon47/sounds/569309/) supplied shotgun.wav (137–787 ms) for the close shotgun sound.
- [Medium distance shotgun 1.wav by moosegravy](https://freesound.org/people/moosegravy/sounds/431825/) supplied range.wav (541–1381 ms) for the shotgun and echoes.
- [shotgun_rack.wav by Pacifici](https://freesound.org/people/Pacifici/sounds/351226/) supplied rack.wav (233–873 ms) for the opening and closing action.

The old hitmarkers used [Opening a Can by Colonnades](https://freesound.org/people/Colonnades/sounds/807889/). The original excerpts remain in seal.wav (267–344 ms), tab.wav (2167–2209 ms) and lid.wav (2246–2310 ms).
