# Wave Arena pilot and replay

The [Wave Arena demo](../README.md#vagrant) shows the AI pilot in Wave 2. The pilot only runs when you launch its script.

## Record a run

Use Godot 4.8 stable from the repository root. Pick a fresh base name for each recording. The three numbers set the pilot seed, wave goal and Clearance Tier. They default to 5, 10 and 0.

```sh
mkdir -p build
godot --headless --path godot --import
godot --headless --path godot --fixed-fps 10 --script res://tools/wave_arena_demo.gd -- run "$PWD/build/take" 5 10 0
```

Omit `--headless --fixed-fps 10` to watch a new run at normal speed. The simulation always processes 120 physics ticks per game second. Runs ignore saved settings, use finite ammo and hover, take normal damage and stop on death. Exit 0 means the goal was cleared, 1 means death or a minute without a kill, and 2 indicates an input or verification error. The pilot never supplies a starting wave or places an enemy.

The pilot samples target visibility about 17 times per second and compares twelve possible headings 12 times per second. It uses the arena geometry, HUD threat markers, enemy positions, attack timing and projectile velocities. It has more precise information than a human looking at the screen. The steering and camera simulate human inputs, including eight-way movement, delayed acquisition, variable aim error, limited turn rate and recoil correction. During heavy pressure it prefers the outer lane. A break in the fight lets it cut inward, search the basin and reload.

## Watch your recording

Use the same Godot version and project revision you recorded with. Close the window to stop early.

```sh
godot --path godot --script res://tools/wave_arena_demo.gd -- replay "$PWD/build/take"
```

## Check consistency

Run three independent attempts and play each back headlessly. This checks the outcome, per-second checkpoints and damage total. It writes the inputs, event logs and console output into a new directory. Use `--goal 10` for the long test.

```sh
python3 tools/arena_test.py build/first-batch --goal 3 --seeds 5 14 31
```

## Recording format

* `take.bin` contains a VGR2 header, tier, goal, pilot seed, tick count, mouse deltas, movement, buttons, weapon selection, upgrade choices and one checkpoint per second. Replay dispatches the saved inputs without running the pilot. Position, velocity, HP, kill count, wave, shots and hits contribute to the checkpoint. A mismatch stops playback and reports the first divergent second. Physics results can vary between platforms or engine versions.
* `take.csv` samples speed, height, HP, wave, kills, hits, shots, live enemies, visible targets and active bolts every tenth of a second and on movement or combat events. A shotgun blast counts as one shot. A hit means the shot damaged at least one target.

## Cut a showcase

Use Python 3, FFmpeg and FFprobe. The first command ranks three alternatives per wave and writes the highest-ranked interval from each. Inspect the action and adjust the list to taste. For example, add `--feature sling` to find timed grapple releases. Each pair gives the tick immediately before the first frame and the final included tick. Use even tick boundaries at 60 FPS.

```sh
python3 tools/arena_highlights.py build/take.csv --seconds 9 --cuts build/cuts.json
python3 tools/arena_movie.py build/take build/cuts.json build/showcase.mp4
```

The renderer needs a graphical display and room for temporary frames and audio. Use `--scale 0.65` to reduce the 3D resolution while keeping the HUD at 1920 × 1080. The encoder keeps game sounds in sync with each cut and plays Slipstream continuously.
