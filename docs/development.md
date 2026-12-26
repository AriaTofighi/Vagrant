# Development

How to build, check, change and release Vagrant. [Build from source](../README.md#build-from-source) covers opening the project.

## Vagrant Studio

Run [Open Vagrant Studio.cmd](../Open%20Vagrant%20Studio.cmd) on Windows. On other systems, run `python3 tools/studio/server.py` from the repository. Studio needs Python 3.10 or newer. It opens a local browser page. Close the terminal to stop the server.

- **Game Design** opens [DESIGN.md](../DESIGN.md). Search the sections and answers in the contents list. **Split** shows the Markdown source and preview together.
- **Upgrades** includes every upgrade. Edit names, card text and combat values. Keep fields such as `{damage_pct}` in the text. The game inserts the number for the current level. The list filters by family, rarity and weapon. Offer weight is a percentage of the usual draw weight. Zero disables the card.
- **Evolutions** edits the text and values of every evolution path and class ability.
- **Levels** edits experience, evolution points and the odds behind an offer. See the [progression guide](progression.md).
- **Compare** asks which of three upgrades you would take. Select a card to save your pick and draw the next three. **Skip offer** records nothing. **Undo last simulated pick** cancels the most recent choice made here. Draws follow the same rules and odds as a run with the weapon you choose, and the build grows with your picks. They assume every card is unlocked. You can also set each card and level yourself.
- **Compare → View results** shows picks divided by offers, with the lowest rates first. It counts the picks you make here and the ones from your [recorded Solo runs](human-runs.md). Choose **My runs** or **Simulated** to see one kind. New recordings load when you open the results or come back to the window. Filter by level or select a card to review it. **Earlier versions** shows picks from before a card changed, which never count in the current rates. **Keep**, **Rework** and **Remove** record decisions and advance to the next unreviewed card. They do not change the catalogue.

Studio saves the three offers, their levels, your pick and your review decisions in `.studio/preferences.json` on this computer. Git ignores this file. Results count only offers for the current version of each card. Earlier picks stay in the file. Picks from recordings go in `.studio/recorded-picks.json`, so they remain if you delete a recording. Use the rates to find cards to investigate. A low rate can reflect personal taste or the other cards in the offer.

**Ctrl+S** saves the current file and keeps a backup in `build/studio-history/`. If another editor changed the file, copy your pending edits before reloading. Card edits update [the catalogue](../godot/run/catalogue.gd). The other two pages update the files beside it in `godot/run`. Restart the local game from source to use them. Exported builds need a new export. Triggers, level count and artwork still require source edits.

## Checks

| When | Command | Coverage |
| --- | --- | --- |
| Iterating on gameplay | `python tools/check.py quick` | Eight jobs covering the opening, dashes and slides, all four weapons, upgrade choices, a scripted clear of all three Spaces, scoring, death and reset. No network setup needed. |
| Checking local edits | `python tools/check.py changed` | Checks affected by files edited since each job last passed. A fresh checkout or a change without a known mapping runs everything. |
| Working on one feature | `python tools/check.py hunt climb` | Jobs matching either word. Use `pilot` for the AI training checks or `soak` for long combat tests. |
| Broad changes, check runner changes or release validation | `python tools/check.py` | Every check, including the pilot, long fights, individual maps and enemies, menus, audio, updater and co-op. |

Set `GODOT` to the Godot 4.8 executable outside the default Windows installation. Import the project once before running checks. Set `CHECK_WORKERS` to override the number of parallel jobs. Checks leave saved settings and records alone.

Each check is a script in `godot/tools`, and the comment at the top says what it covers. To run one yourself:

```sh
godot --headless --fixed-fps 120 --path godot --script res://tools/hunt_check.gd -- waves
```

Without `--fixed-fps`, Godot holds the simulation to real time. The runner uses `--fixed-fps 10` for selected simulations so Godot can run twelve physics ticks between draws. Physics still runs at 120 ticks per game second. Menu and network checks keep one frame per tick. Most checks take names after `--` to run only those parts.

| Working on | Checks |
| --- | --- |
| A whole run | `hunt_check`, `arena_run_check`, `encounter_check` |
| A Space and its Agent | `space_check`, then `server_central_check`, `memory_lane_check` or `white_room_check` |
| Levels, upgrades and evolutions | `build_check`, `gun_check`, `progression_check` |
| Guns | `arsenal_check`, `range_check` |
| Movement | `flip_check`, `roll_check`, `momentum_check`, `climb_check`, `reward_check`, `course_check` |
| Enemies | `catalog_check`, and one each for the larger machines |
| Maps and the map editor | `map_editor_check` |
| Menus | `title_check`, `settings_check`, `class_menu_check`, at several window sizes |
| Co-op | `coop_check`, `online_check` |

- `coop_check` plays real sessions over loopback, with every player's game in one process. It does not simulate a slow connection.
- `online_check` joins with codes over WebRTC, through a signaling server on this computer. It needs Node. Run `npm ci` in `server` once.
- Raise `VERSION` in `godot/network/coop.gd` whenever a message between players changes.
- `build_power.gd` compares the damage of whole builds, and `stress.gd` times a simulation tick with a large crowd. `benchmark_check.gd` checks that the benchmark repeats itself, not its frame rate.

## Adding an enemy

1. Write the enemy in `godot/combat/enemies/`, extending `enemy.gd` or an existing enemy.
2. Add an entry to `godot/combat/enemy_catalog.gd` with its ID, script and spawn details.
3. Give it a letter in `LETTERS` in `godot/combat/hunt.gd` and use that in `SPACE_WAVES`, or put the ID in a Free Practice squad in `godot/combat/squads.gd`.

Run `godot --headless --path godot --script res://tools/catalog_check.gd` afterwards. It reports missing entries and unknown IDs, then spawns every enemy in both arenas and waits for it to attack.

The [progression guide](progression.md) covers adding an upgrade, evolution, weapon, Exploit, class or Space.

## Editing maps

Press **F5** in a build from source to edit the map you are on, and again to play it. The [map editor guide](map-editor.md) covers the rest.

## Developer page

Debug builds include **Settings → Dev**. Every developer tool goes there, and none on the title, Solo or Co-op pages. To enable it in other builds, start the game with `-- --dev-tools`.

Turn on **Allow all Solo difficulties** to choose any tier from 0 to 5 under **Solo → Enemy difficulty**. The game remembers the setting. It leaves weapon unlocks and co-op difficulty unchanged. Runs above your earned tier give no records or unlocks. Runs on earned tiers still count under the usual rules.

During a Solo run, the **Dev** page also lets you gain levels, set upgrades, choose an evolution preset, send machines and see the computed values. These actions have keys. Using any of these tools disables records and unlocks for that run.

| Key | Action |
| --- | --- |
| F1 | Offer an upgrade |
| F2 | Refill health and ammunition |
| F4 | Defeat the Agent you are fighting, or the closest one |
| F10 | Clear the Space |

The page also has a button that opens every unlock and Clearance Tier for good, the [map editor](map-editor.md), the [AI pilot](arena-pilot.md) and the switch that [records your runs](human-runs.md) for it.

## Exports

To make a standalone build, install the matching export templates and create a `build` folder at the repository root. Export with the **Windows x64** or **macOS** preset. On Windows, keep `libwebrtc_native.windows.template_release.x86_64.dll` beside `Vagrant.exe`. Without it, co-op only works by address. The project uses Forward+, Jolt and 120 physics ticks per second.

## Release an update

Released Windows builds after v0.3.0 look for a newer release on GitHub at launch. They download it in the background and offer a restart on the title screen. If the new version fails to start, the old one comes back. macOS builds link to the download page instead. A build run from source never checks.

1. Set the same version in `godot/project.godot` and in both presets in `godot/export_presets.cfg`, then commit. Players on an equal or later version are not offered the release.
2. Run `python tools/release.py`. It exports both builds, checks them and signs the update. The files go to `build/release/v<version>`.
3. Create a GitHub release tagged `v<version>` and attach all four files, then publish it. Drafts and prereleases are not offered to players. A release without `update.json` turns updates off until the next one that has it.

The signing key is `.vagrant-release/update-key.pem` in your user folder. Set `VAGRANT_UPDATE_KEY` to use another path. Back it up, and never commit it. The game only accepts updates signed with it, so if it is lost, everyone has to download the next version by hand.

`python tools/update_test.py` runs real updates between small test programs, including a broken release and a forged one.

## Regenerate sounds and models

The four player weapons use edited OpenAI Sound recordings in `godot/audio`, named after each gun. Solo, Co-op and Free Practice use the same 60-second stereo loop, `practice.ogg`, on the Ambience channel. The menu breeze and machinery fade out when play starts. The original `shot` and `blast` clips still play for enemy attacks and explosions.

To regenerate the Blaster's impact sounds and the legacy dart and orb clips, install NumPy, SciPy and SoundFile and run `python art/arsenal_audio.py`. The Bow is drawn in code, in `godot/art/bow.gd`, and `python art/bow_audio.py` renders its sounds. The Blaster model comes from `blender --background --python art/build_arsenal.py`. Add `-- --preview` to render `art/arsenal.png`. The build bakes the surface of the gun into three textures beside its model, using the recipes in `art/gunsmith.py`.

The Solo intro includes three stereo WAV files. To regenerate them, install NumPy, SciPy and SoundFile, then run `python art/arrival_audio.py`. In **Settings → Audio**, **Ambience** controls the camera descent and **Movement** controls the suit scan and teleport.

The Skitterer and Weaver models come from `blender -b -t 0 -P art/build_enemies.py -- skitterer weaver`. The score has two extra layers that build with speed and danger. Run `python art/score.py layers` to regenerate them.
