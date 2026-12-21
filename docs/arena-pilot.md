# Wave Arena pilot and replay

Use the Godot 4.8 stable executable and run from the repository root. The pilot runs only when you launch its script. The regular Practice menu leaves the controls with you.

## Watch a recording

The 23-minute, 53-second replay is in `docs/arena/`. On Windows, double-click **Watch Wave Arena.cmd**. On Linux or macOS, run `sh tools/watch_arena.sh`. The scripts import the game before playback. Set the `GODOT` environment variable to the full executable path if needed.

Use the engine version and project revision that recorded it. To launch it directly, import the assets once, then play.

```sh
godot --headless --path godot --import
godot --path godot --script res://tools/wave_arena_demo.gd -- replay "$PWD/docs/arena/wave10"
```

The player starts at the regular spawn on Wave 1. The chase camera, weapons, sound and live HUD all run in the game. Close the window to stop early. For software rendering, add `--rendering-method gl_compatibility` before `--script`.

## Run the AI

Pick a fresh base name for each run. The three numbers select the pilot seed, last wave to clear and Clearance Tier. They default to 5, 10 and 0. Use a goal of 1 for a short smoke test.

```sh
mkdir -p build
godot --headless --path godot --fixed-fps 10 --script res://tools/wave_arena_demo.gd -- run "$PWD/build/take" 5 10 0
godot --headless --path godot --fixed-fps 10 --script res://tools/wave_arena_demo.gd -- replay "$PWD/build/take"
```

Omit `--headless --fixed-fps 10` to watch a new run at normal speed. The simulation always processes 120 physics ticks per game second. Runs ignore saved settings, use finite ammo and hover, take normal damage and stop on death. Exit 0 means the goal was cleared, 1 means death or a minute without a kill, and 2 indicates an input or verification error. The pilot never supplies a starting wave or places an enemy.

The pilot samples target visibility about 17 times per second and compares twelve possible headings 12 times per second. It uses the arena geometry, HUD threat markers, enemy positions, attack timing and projectile velocities. It has more precise information than a human looking at the screen. The steering and camera simulate human inputs, including eight-way movement, delayed acquisition, variable aim error, limited turn rate and recoil correction. During heavy pressure it prefers the outer lane. A break in the fight lets it cut inward, search the basin and reload.

## Check consistency

Run three independent attempts and play each back headlessly. This checks the outcome, per-second checkpoints and damage total. It writes the inputs, event logs and console output into a new directory. Use `--goal 10` for the long test.

```sh
python3 tools/arena_test.py build/first-batch --goal 3 --seeds 5 14 31
```

## Recording format

* `take.bin` contains a VGR1 header, tier, goal, pilot seed, tick count, mouse deltas, movement, buttons, weapon selection and one checkpoint per second. Replay dispatches the saved inputs without running the pilot. Position, velocity, HP, kill count, wave, shots and hits contribute to the checkpoint. A mismatch stops playback and reports the first divergent second. Physics results can vary between platforms or engine versions.
* `take.csv` samples speed, height, HP, wave, kills, hits, shots, live enemies, visible targets and active bolts every tenth of a second and on movement or combat events. A shotgun blast counts as one shot. A hit means the shot damaged at least one target.
* In the included Standard run, Wave 6 starts around 7:03 and Wave 10 around 20:36. The final clear comes at 23:51. The 522 cumulative kills include 84 enemies in Wave 10. At most 14 can be active or incoming together.

## Cut a showcase

Use Python 3, FFmpeg and FFprobe. The first command ranks three alternatives per wave and writes the highest-ranked interval from each. Inspect the action and adjust the list to taste. For example, add `--feature sling` to find timed grapple releases. Each pair gives the tick immediately before the first frame and the final included tick. Use even tick boundaries at 60 FPS.

```sh
python3 tools/arena_highlights.py build/take.csv --seconds 9 --cuts build/cuts.json
python3 tools/arena_movie.py build/take build/cuts.json build/showcase.mp4
```

For the bundled edit, use `docs/arena/wave10` and `docs/arena/showcase.json`. A 90-second edit contains 10,800 physics ticks. The renderer needs a graphical display and room for temporary frames and the soundtrack. Use `--scale 0.65` to reproduce the software capture, or leave the default at full 3D resolution. The 1920 × 1080 HUD stays at full resolution. The encoder keeps the game sound at each cut and uses one continuous pass of Slipstream. The last section holds the Wave 10 fight for almost 17 seconds before cutting to the final kills.

For an uncut movie, the engine also accepts `--write-movie` on the regular replay command. Use an output format and disk with enough capacity for the whole run. The native replay is much smaller.

### Moments in the bundled edit

| Video time | What to watch |
| --- | --- |
| 0:00 | Dash out of spawn, slide, draw the shotgun, then swing into a dive-slide. |
| 0:26 | Wave 4 packs eleven targets into view during a crossfire. |
| 0:34 | A quieter chase around the rim links a wall skim to a grapple before the last kill. |
| 0:41 | A timed release carries the player above a crowded fight. |
| 0:56 | Seven kills in under six seconds in Wave 8. |
| 1:07.5 | Wave 10, with sixteen kills in a continuous shot. |
| 1:24 | The last two enemies and the Wave 10 clear. |

The full input recording and edit list are part of the project. The downloadable replay bundle also includes the original event log beside the recording.
