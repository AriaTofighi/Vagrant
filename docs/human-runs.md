# Record Solo runs for AI training

1. Start **Play Vagrant.cmd**. In an exported build, start the game with `-- --dev-tools`.
2. Open **Settings → Dev** and turn on **Record for AI**. Go back and select **Solo**. For a baseline, use a random seed, leave practice aids off and play as usual. Keep losses as well as wins.
3. Choose **Start Run**. **AI REC + VIDEO** shows the run ID and elapsed time. The switch stays on for subsequent Solo runs until you turn it off or quit the game.
4. After a win or loss, look for **AI DATA + VIDEO SAVED**. A reset, a return to the main menu or a normal quit also saves the attempt with its own end reason. Each retry gets a new ID.
5. Use **Settings → Dev → Open folder** to see the files. The Windows location is `%APPDATA%\Godot\app_userdata\Vagrant\human_runs`.

Only human Solo runs are recorded. Each attempt produces a pair of files with the same name. The `.jsonl` file contains game commands and state. The silent `.mp4` shows the game and its HUD, including upgrade choices and the pause menu. Desktop windows, microphone input and system audio are excluded. Both files stay on this computer. Recording does not change scores or unlocks. These files are separate from the AI Pilot replay list.

## Train the Imitation pilot

Use the source checkout with Python 3.10 or later and PyTorch. A CPU installation is sufficient. The trainer uses two PyTorch CPU threads. Training reads the JSONL data. The optional MP4 is for visual review.

1. Start **Play Vagrant.cmd** or run the main scene from the editor. The game starts a local monitor automatically. It checks for finished recordings at startup and every five seconds until the game closes. Exports can record runs, but only the source checkout starts training.
2. Turn on **Settings → Dev → Record for AI**. Finish a run with a random seed. You can use **Allow all Solo difficulties** to play a tier you have not unlocked. The run is eligible for training but still cannot earn records or unlocks. Both wins and losses count. You can start another run immediately.
3. Press **F9** on the title screen, turn on **Imitate my play**, select **Experienced** and choose **Watch run**. The pilot loads the latest model when the attempt starts. A later training pass does not change an active attempt. A saved pilot replay uses its recorded commands and loadout.
4. Compare several attempts with your own runs. Check the timing of turns, shots, jumps and dashes. A higher survival rate alone cannot show whether the pilot plays like you.

The monitor waits for each training pass to finish before starting another. It checks for new recordings again after each pass. A pass already in progress can finish after you close the game. The next launch picks up any missed recordings. Unfinished `.partial` files are ignored. Review `build/imitation/monitor.log` for activity, excluded attempts and errors. Set `VAGRANT_PYTHON` to the full path of the Python executable that has PyTorch installed if the default interpreter cannot find it.

For a manual training pass, use **Train Imitation Pilot.cmd** or the first command below. The second command starts a standalone watcher for use while the game is closed. Press **Ctrl+C** to stop that watcher.

```sh
python tools/train_imitation.py
python tools/train_imitation.py --watch
```

The trainer skips frames and choices while invulnerability, unlimited ammunition or unlimited hover is active. If you turn an aid off, training can use the rest of the run. A chosen seed or a developer change to the fight or build excludes the entire attempt. Use `--include-assisted` only to bypass these filters. Use `--folder PATH` for a collection elsewhere. The trainer ignores partial files and skips abandoned attempts, incompatible versions and malformed recordings. If no run qualifies, it leaves the current model in place.

Older recordings only have a combined assistance flag. The trainer skips flagged attempts unless you have reviewed them. The local file `build/imitation/reviewed.json` maps each reviewed JSONL file's lowercase SHA-256 digest to its first allowed physics tick. Use zero for a whole recording or the first tick after an assisted opening. Keep this file for future training passes. The original recordings stay unchanged.

The current model is `build/imitation/model.json`. Each training pass stores a copy and a `report.json` in `build/imitation/runs/<revision>/`. The build folder is local and ignored by Git. The report lists the training runs, scores for new recordings, excluded recordings and the number of positive examples for each action.

### How to read the results

The trainer first measures how well the current model predicts your actions on each new eligible recording. If several runs arrive together, it scores each one with the same model. It then trains a new model from all eligible recordings, including the runs it just scored. Keep the recordings in the folder so future training passes include them.

Each entry in `before_training` identifies the run and the model that made the predictions. A true `seed_seen` means the earlier model trained on another run with the same seed. A new recording can still contain familiar situations. The first training pass has no previous model to score. A manual rebuild with the same recordings also produces no new scores.

Movement accuracy measures how often the predicted direction matches your input, including standing still. Compare it with always choosing the most common training direction. Each button has a Brier score, the mean squared difference between the predicted probability and the actual input. Lower is better. The constant baseline uses that button's frequency in training. These scores measure predictions on recorded situations. They do not measure how well the pilot recovers from its own mistakes.

The network uses the latest observation and one from up to 0.2 seconds earlier. It predicts nine movement directions including idle, plus seven action probabilities. For each weapon the trainer measures which keys you press next, how long you hold them and how your direction changes with the distance to visible enemies. It also measures repeated jumps, fast turns, the angle at which you start firing and how often you aim at a visible Agent during a boss fight. Only training runs contribute to these measurements.

For each weapon the pilot also learns pauses of up to one second between bursts. Time spent looking for another target counts toward that pause. When a jump coincides with a slide, the pilot samples the recorded delay between releasing Slide and pressing Jump. It can also keep holding Slide if you did so in the recordings. A dash can start together with a slide. The pilot avoids starting a dash in the middle of a slide.

The pilot uses a delayed mouse controller for aiming. It does not reproduce individual mouse movements or train on the video. All three skill levels use the same recordings. They vary reaction time, turns, aim error and how long they hold movement keys.

Card choices use how often you selected each option when offered. In **AI Pilot**, choose the weapon independently of the seed. If the model has no recordings for that weapon, it borrows habits from the other weapon in its pair (Carbine and Bow, or Shotgun and Blaster). If neither is available, it uses the first recorded profile. The pilot always equips the weapon you select. Command-line Imitation runs still rotate through recorded loadouts by seed, starting with seed 1.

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
| `choice` | Upgrade IDs, evolution paths or contracts in display order, the text and values of each upgrade shown, current build and zero-based selection |
| `pause` | Break in gameplay for the pause menu or build sheet |
| `end` | End reason, counts, final build, kills, damage, result statistics, assistance flag and video status |

Ticks start at zero. Each command advances the game by one physics tick, normally 1/120 second. Waiting on menus does not advance this counter. The `ms` field measures real milliseconds from the start of the recording. Several ticks can run in one rendered frame.

The normal observation rate is 15 Hz. Each observation precedes the actions in its frame. A single command marked by `state.resumed` can already include a camera change. Skip that frame for imitation. End a sequence at each pause, choice or change of Space. Score each new recording before using any of its frames for training.

- Read action fields in `start.columns` order. Bit `i` of the button mask corresponds to `start.buttons[i]`. Movement is camera-relative. Turn and tilt are effective input changes in radians since the preceding simulation step. Angles include separate pitch and recoil fields. FOV is in degrees.
- Positions are world XYZ in metres. Depth holds nine distances to architecture in screen order, capped at 80 m. Enemy and projectile visibility uses the camera frustum and a ray to a representative point. This approximation can miss partially visible objects. The radar is a separate source of information about nearby enemies behind cover.
- Enemy rows contain ID, type, centre, urgent warning, guarding, warded, slowed or stopped, and health fraction when available. Radar rows contain ID, horizontal offsets X and Z, height band, Agent, guarding, and slowed or stopped flags. Recordings from before levels used that last flag for machines carrying salvage. Bolt rows contain pool slot, position and radius. Slots can be reused. Estimate motion from previous observations.
- Events start with the absolute tick and event name. `fire` carries the shot sequence, weapon, heading and sight target. `hit` carries the same sequence, target ID and counts by body, armour and core. One shot can land more than once. `damage` gives the enemy ID, health lost and health remaining, including effects and strikes. `hurt` gives player health lost and source. Keep events and end statistics out of the model inputs.
- A run can end with `won`, `lost`, `reset`, `left` or `quit`. Only the first two settle the outcome. The `assisted` flag is for game records. New recordings also store `difficulty_override` at the start, `aided` on frames and choices, and `developer_changed` at the end.
