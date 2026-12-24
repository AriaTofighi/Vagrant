# Record Solo runs for AI training

1. Start **Play Vagrant.cmd**. In an exported build, start the game with `-- --dev-tools`.
2. Select **Solo** and switch **Record for AI** to **ON**. For a baseline, use a random seed, leave practice aids off and play as usual. Keep losses as well as wins.
3. Choose **Start Run**. **AI REC** shows the run ID and elapsed time. The switch stays on for subsequent Solo runs until you turn it off or quit the game.
4. After a win or loss, look for **AI DATA SAVED**. A reset, a return to the main menu or a normal quit also saves the attempt with its own end reason. Each retry gets a new ID.
5. Use **Solo → Open folder** to see the files. The Windows location is `%APPDATA%\Godot\app_userdata\Vagrant\human_runs`.

Only human Solo runs are recorded. No data leaves the computer. The recorder saves game commands and state. It does not capture desktop input, video or audio. It does not change scores or unlocks. These files are separate from the AI Pilot replay list.

Each attempt streams to a new `.partial` file. A successful close renames it to `.jsonl`. A crash or failed write can leave a partial file. **AI RECORDING FAILED** means the game could not save the data. Check space and write access in the folder.

## Compare a video with the data

For visual review, record the game window separately. Keep the upper right corner visible. The six-character ID matches the end of the data filename. Use the **AI REC** time to find an action even if the video starts early or contains several runs. The clock includes pauses and time spent choosing upgrades.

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
| `choice` | Upgrade IDs or contracts in display order, current build and zero-based selection |
| `pause` | Break in gameplay for the pause menu or build sheet |
| `end` | End reason, counts, final build, kills, damage, result statistics and whether the run used assistance |

Ticks start at zero. Each command advances the game by one physics tick, normally 1/120 second. Waiting on menus does not advance this counter. The `ms` field measures real milliseconds from the start of the recording. Several ticks can run in one rendered frame.

The normal observation rate is 15 Hz. Each observation precedes the actions in its frame. A single command marked by `state.resumed` can already include a camera change. Skip that frame for imitation. End a sequence at each pause, choice or change of Space. Keep entire runs and repeated seeds together when dividing the data into training and evaluation sets.

- Read action fields in `start.columns` order. Bit `i` of the button mask corresponds to `start.buttons[i]`. Movement is camera-relative. Turn and tilt are effective input changes in radians since the preceding simulation step. Angles include separate pitch and recoil fields. FOV is in degrees.
- Positions are world XYZ in metres. Depth holds nine distances to architecture in screen order, capped at 80 m. Enemy and projectile visibility uses the camera frustum and a ray to a representative point. This approximation can miss partially visible objects. The radar is a separate source of information about nearby enemies behind cover.
- Enemy rows contain ID, type, centre, urgent warning, guarding, warded, carrying salvage and health fraction when available. Radar rows contain ID, horizontal offsets X and Z, height band, Agent, guarding and salvage flags. Bolt rows contain pool slot, position and radius. Slots can be reused. Estimate motion from previous observations.
- Events start with the absolute tick and event name. `fire` carries the shot sequence, weapon, heading and sight target. `hit` carries the same sequence, target ID and counts by body, armour and core. One shot can land more than once. `damage` gives the enemy ID, health lost and health remaining, including effects and strikes. `hurt` gives player health lost and source. Keep events and end statistics out of the model inputs.
- A run can end with `won`, `lost`, `reset`, `left` or `quit`. Only the first two settle the outcome. Use the end record to identify assisted runs, including chosen seeds and developer tools.
