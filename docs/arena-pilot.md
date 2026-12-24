# AI pilot and replay

The AI pilot plays a run by itself. It starts only from the developer menu or the command line.

## Watch in the game

Run **Play Vagrant.cmd** or launch the project from the editor. On the title screen, press **F9** or select **AI Pilot** in the lower right. To show the same tools in an export built from this revision, start the executable with `-- --dev-tools`.

1. Set **Pilot skill** to **Average**, **Experienced** (default) or **Expert**. Turn on **Imitate my play** to use your [locally trained model](human-runs.md#train-the-imitation-pilot). This switch starts on when the menu finds a model. Turn it off for the standard pilots.
2. Pick a **Weapon** for the run. The menu defaults to Carbine. Changing or rolling the seed keeps your weapon selection. This applies to both standard and Imitation pilots.
3. Set **Enemy difficulty** and **Rounds to clear** (1–17). Each Space has four rounds: three waves and an Agent. The Landlord is the last. Enemy difficulty is the arena's Clearance Tier. Tier 0 is Standard. Higher tiers shorten attack warnings, improve enemy tracking and add attacks. The highest tiers also increase enemy health and damage. Every attempt starts with the opening upgrade.
4. Enter a seed or select **Roll**. Keep the same seed and window size to compare profiles. Leave **Save recording** on to keep the attempt.
5. Select **Watch run**. The pilot chooses its own upgrades, takes normal damage and uses finite ammunition and hover. Pilot runs never change your personal records or practice settings.

To compare profiles, select an Experienced recording and choose **Use settings**. Change only **Pilot skill** and watch the new run. Compare damage taken, rounds cleared and accuracy for each weapon across several seeds. **Replay** uses the saved inputs. Start a new run to see changes to the AI. Old Reference recordings are available for replay only in the menu.

Press **Space** to pause or resume. **H** toggles the pilot display. **Esc** stops playback or ends a live attempt and keeps the portion recorded so far. Losing window focus pauses the viewer.

Select a recording to see the duration, settings, kills, damage taken and accuracy by weapon. **Replay** plays the saved inputs. **Use settings** copies the setup for a new attempt. **Delete** asks for confirmation before removing the recording and its statistics. **Open folder** shows `user://pilot_runs` in the file manager. On Windows this is normally `%APPDATA%\Godot\app_userdata\Vagrant\pilot_runs`.

Recordings contain inputs, so use the same game revision and engine version for playback. Keep the matching `.bin` and `.json` files together. The JSON summary includes shots and hits by weapon, movement and attention state. One shotgun blast counts as one shot. The slingshot category includes the first third of a second after release. A replay mismatch stops playback and identifies the tick.

## How pilot skill works

With **Imitate my play** on, all three skills share the same model. **Experienced** follows your recorded timing. **Average** holds directions longer and makes slower, less accurate corrections. **Expert** changes direction sooner and corrects aim faster. These differences affect input timing and precision. They do not guarantee an outcome.

Imitation chooses movement keys from the camera view, radar, player state and recent observations. It learns which keys you tend to press next and how long you hold them. It can back into walls, start a dash too early, miss a grapple or keep firing through a miss. The mouse controller follows delayed sightings and coarse radar bearings. It has no access to hidden projectile paths, enemy attack timers or automatic route selection.

During a swing, Imitation looks down into the arena and uses the radar's above and below indicators. Recorded grapple holds set the maximum duration. The pilot can release earlier if targets disappear for a few seconds or it goes six seconds without a shot. These rules apply to swings only. Grappling an enemy still uses the normal reel and strike controls.

### Standard pilots

| Skill | Directions compared | Typical time between route decisions | Projectile prediction |
| --- | ---: | ---: | ---: |
| Average | 8 | 192 ms | 0.36 s |
| Experienced | 10 | 142 ms | 0.52 s |
| Expert | 12 | 108 ms | 0.68 s |
| Original AI (Reference) | 12 | 83 ms | 0.85 s |

Higher skill lets the pilot adjust movement keys sooner during a turn, steer more precisely in the air and chain dashes and jumps more quickly after landing. Average attempts fewer grapples and can release the rope late. The pilot can follow the outer terraces and use a directional dash during a swing. All profiles use the same movement physics. The standard planner knows arena geometry, attack timing and projectile velocities, which gives it an advantage over a human player. Reference is available from the command line.

Average, Experienced and Expert have separate settings for reaction time, mouse speed and aim error. At Experienced, the shooter samples visible positions roughly 8–12 times a second and processes each observation about 92–158 ms later under normal conditions. It estimates velocity from consecutive sightings. Losing sight breaks that estimate. Threat markers give a rough bearing. A committed burst can continue briefly after losing a target. Reference reads exact target position and velocity and checks aiming error before firing.

The pilot makes an initial sweep and slower corrections. It estimates recoil, fires shorter carbine bursts at range and sometimes commits early to a shotgun shot. Acceleration, turns, traversal and the apparent speed of the target affect tracking. Hover is relatively stable. Focus narrows attention, pressure slows observation and abrupt changes in motion briefly disrupt aim. There is no forced hit rate.

## Record a run

Use Godot 4.8 stable from the repository root. Pick a fresh base name for each recording. The optional arguments set the pilot seed, rounds to clear, Clearance Tier and profile. The example uses the defaults.

```sh
mkdir -p build
godot --headless --path godot --import
godot --headless --path godot --fixed-fps 10 --script res://tools/pilot_demo.gd -- run "$PWD/build/take" 5 4 0 experienced
```

Use `imitation_average`, `imitation` or `imitation_expert` as the last argument for the three imitation skills. Omit `--headless --fixed-fps 10` to watch a new run at normal speed. The simulation always processes 120 physics ticks per game second. Runs ignore saved settings, use finite ammo and hover, take normal damage and stop on death. Exit 0 means the goal was cleared, 1 means death or 90 seconds without a kill, and 2 indicates an input or verification error. The pilot never skips a wave or places an enemy.

## Watch your recording

Use the same Godot version and project revision you recorded with. Close the window to stop early.

```sh
godot --path godot --script res://tools/pilot_demo.gd -- replay "$PWD/build/take"
```

## Check consistency

Run three independent attempts and play each back headlessly. This checks the outcome, per-second checkpoints and damage total. It writes the inputs, event logs and console output into a new directory. Use `--goal 17` for the long test.

```sh
python3 tools/arena_test.py build/first-batch --profile experienced --goal 3 --seeds 5 14 31
```

The batch tool accepts verified defeats and stalls. Add `--require-clear` to return exit code 1 if any attempt misses the goal. Invalid runs and replay mismatches return 2.

## Recording format

* `take.bin` contains a VGR3 header, tier, goal, pilot seed, tick count, mouse deltas, movement, buttons, weapon selection, upgrade choices and one checkpoint per second. Replay dispatches the saved inputs without running the pilot. Position, velocity, HP, kill count, rounds cleared, shots and hits contribute to the checkpoint. A mismatch stops playback and reports the first divergent second. Physics results can vary between platforms or engine versions.
* `take.json` stores the starting weapon, other settings, outcome, statistics and a final checkpoint that covers the last partial second. Keep it with the matching binary so **Replay** and **Use settings** can restore the weapon.
* `take.csv` is an extra command-line log. It samples speed, height, HP, round, kills, hits, shots, live enemies, visible targets and active bolts every tenth of a second and on movement or combat events. A hit means the shot damaged at least one target.

## Cut a showcase

Use Python 3, FFmpeg and FFprobe. The first command ranks three alternatives per round and writes the highest-ranked interval from each. Inspect the action and adjust the list to taste. For example, add `--feature sling` to find timed grapple releases. Each pair gives the tick immediately before the first frame and the final included tick. Use even tick boundaries at 60 FPS.

```sh
python3 tools/arena_highlights.py build/take.csv --seconds 9 --cuts build/cuts.json
python3 tools/arena_movie.py build/take build/cuts.json build/showcase.mp4
```

The renderer needs a graphical display and room for temporary frames and audio. Use `--scale 0.65` to reduce the 3D resolution while keeping the HUD at 1920 × 1080. The encoder keeps game sounds in sync with each cut and plays Slipstream continuously.
