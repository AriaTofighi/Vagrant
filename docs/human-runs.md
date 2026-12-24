# Record Solo runs for AI training

1. Start **Play Vagrant.cmd**. In an exported build, start the game with `-- --dev-tools`.
2. Select **Solo** and switch **Record for AI** to **ON**. For a baseline, use a random seed, leave practice aids off and play as usual. Keep losses as well as wins.
3. Choose **Start Run**. **AI REC + VIDEO** shows the run ID and elapsed time. The switch stays on for subsequent Solo runs until you turn it off or quit the game.
4. After a win or loss, look for **AI DATA + VIDEO SAVED**. A reset, a return to the main menu or a normal quit also saves the attempt with its own end reason. Each retry gets a new ID.
5. Use **Solo → Open folder** to see the files. The Windows location is `%APPDATA%\Godot\app_userdata\Vagrant\human_runs`.

Only human Solo runs are recorded. Each attempt produces a pair of files with the same name. The `.jsonl` file contains game commands and state. The silent `.mp4` shows the game and its HUD, including upgrade choices and the pause menu. Desktop windows, microphone input and system audio are excluded. Both files stay on this computer. Recording does not change scores or unlocks. These files are separate from the AI Pilot replay list.

## Video setup

Use a build of FFmpeg with the `libx264` encoder. Put FFmpeg on your PATH or set the `FFMPEG` environment variable to the full path of the executable before starting Vagrant. **NO VIDEO** means the recorder is saving data only. Check FFmpeg and free disk space before the next run.

The recorder fits the entire view inside 1280 × 720 at 30 frames per second. It adds black bars if necessary. Capturing frames can affect game performance. If rendering or encoding falls behind, the video holds the previous image to keep the clock in sync. A benchmark started while the game is paused also holds the last game image.

The recorder writes to `.partial` and `.partial.mp4` files until each file closes successfully. A crash or failed write can leave a partial file. **AI RECORDING FAILED** means the game could not save the data. Check space and write access in the folder.

## Compare a video with the data

The six-character ID in the upper right matches the end of both filenames. Seek to a timeline entry in the MP4 to review the corresponding move. The clock includes pauses and time spent choosing upgrades.

From the repository root, use Python 3.10 or later to list attempts or print a timeline. Replace `A1B2C3` with the ID on screen. Add `--folder PATH` for a copied folder.

```sh
python tools/human_runs.py
python tools/human_runs.py --timeline A1B2C3
```

The summary checks tick order, action sizes, event timing and final counts. Play time excludes the opening overview, countdown and resume frames. The timeline lists movement events, hits taken, pauses and choices. To compare a pilot, match the game revision, seed, tier, weapon and upgrades. Once the fights diverge, compare similar situations. Look for changes in target selection, turn speed, shot bursts, distance, dodge timing and recovery after a miss.

## Data format 1

Each line is a JSON object. One file contains one attempt.

| Type | Contents |
| --- | --- |
| `start` | Run ID, game and engine versions, UTC start, seed, unlock pool, tier, weapon, initial settings, simulation rate, action columns and button order |
| `frame` | Observation, first tick, up to eight consecutive commands and their outcome events |
| `choice` | Upgrade IDs or contracts in display order, the text and values of each upgrade shown, current build and zero-based selection |
| `pause` | Break in gameplay for the pause menu or build sheet |
| `end` | End reason, counts, final build, kills, damage, result statistics, assistance flag and video status |

Ticks start at zero. Each command advances the game by one physics tick, normally 1/120 second. Waiting on menus does not advance this counter. The `ms` field measures real milliseconds from the start of the recording. Several ticks can run in one rendered frame.

The normal observation rate is 15 Hz. Each observation precedes the actions in its frame. A single command marked by `state.resumed` can already include a camera change. Skip that frame for imitation. End a sequence at each pause, choice or change of Space. Keep entire runs and repeated seeds together when dividing the data into training and evaluation sets.

- Read action fields in `start.columns` order. Bit `i` of the button mask corresponds to `start.buttons[i]`. Movement is camera-relative. Turn and tilt are effective input changes in radians since the preceding simulation step. Angles include separate pitch and recoil fields. FOV is in degrees.
- Positions are world XYZ in metres. Depth holds nine distances to architecture in screen order, capped at 80 m. Enemy and projectile visibility uses the camera frustum and a ray to a representative point. This approximation can miss partially visible objects. The radar is a separate source of information about nearby enemies behind cover.
- Enemy rows contain ID, type, centre, urgent warning, guarding, warded, carrying salvage and health fraction when available. Radar rows contain ID, horizontal offsets X and Z, height band, Agent, guarding and salvage flags. Bolt rows contain pool slot, position and radius. Slots can be reused. Estimate motion from previous observations.
- Events start with the absolute tick and event name. `fire` carries the shot sequence, weapon, heading and sight target. `hit` carries the same sequence, target ID and counts by body, armour and core. One shot can land more than once. `damage` gives the enemy ID, health lost and health remaining, including effects and strikes. `hurt` gives player health lost and source. Keep events and end statistics out of the model inputs.
- A run can end with `won`, `lost`, `reset`, `left` or `quit`. Only the first two settle the outcome. Use the end record to identify assisted runs, including chosen seeds and developer tools.
