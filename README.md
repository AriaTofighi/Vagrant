# Vagrant

Vagrant is a movement shooter set on floating islands. Swing through the arches, dash between platforms, and fire midair as you close in on the Pursuer.

[![Watch Vagrant gameplay in third and first person](docs/vagrant-practice.webp)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/vagrant-practice.mp4)

[Watch the Practice demo with sound (MP4)](https://github.com/AriaTofighi/Vagrant/raw/refs/heads/main/docs/vagrant-practice.mp4) · [Download the offline build for Windows x64 or macOS](https://github.com/AriaTofighi/Vagrant/releases/tag/v0.1.0)

**Practice is playable offline now.** The Windows x64 and universal macOS builds are unsigned.

**Planned for the full game** — Hunt Agents in any order and choose upgrades as you move from one area to the next. Take on a run solo or team up with up to three friends online.

## Practice

Defeat the Pursuer to stop the timer. Its gold back plate takes double damage. Take the center path to the arena or turn right to practice on the firing range. The gold platform gives you the shotgun. The cyan platform gives you the carbine.

Use WASD to move and the mouse to aim. Hold F to swing and Shift to boost. Press Space to jump, Shift in the air to dash, and C on the ground to roll. Hold the left mouse button to fire and the right button to zoom. Press R to reload, V to change views, T to restart, and Esc to pause.

## Progress

| Milestone | Status | Goal |
| --- | --- | --- |
| 1 · Practice | In progress | Finish the offline course and tune movement, combat and sound. |
| 2 · Dawn Array | Proposed | Hunt three Agents in any order in one arena. Keep Practice available. |
| 2.5 · Online co-op | Planned | Let one player host up to three other players. Keep offline play independent. |
| 3 · Short run | Planned | Connect two areas and add the first upgrade choice. |
| 4 · Full run | Planned | Complete the full sequence of areas and upgrades. |

### Available in Practice

- First-person and third-person views, Freestyle and Classic grapple modes, wall jumps, mantles, air dashes, and swing boosters.
- Floating islands, four firing lanes, moving plates, a timed arena, and two weapons with separate reloads and recoil.
- Music, spatial effects, saved controls and settings, replay tools, and a benchmark.
- A separate loopback tool for network development. Online play is still pending.

### Open work for Milestone 1

- Compare swing timing, braking, low catches, landing speed and camera clearance in both modes.
- Check mantles, island routes, arena edges and the fall warning in both views.
- Check pellet hits, weapon changes, reloads, hit sounds, movement audio, the music loop and saved levels.
- Check the victory panel with long key names. Compare the same route on Windows x64 and Apple Silicon.

## Build from source

Open `godot/project.godot` in Godot 4.8 stable. Install the matching export templates and create a `build` folder at the repository root. Export with the **Windows x64** or **macOS** preset. The project uses Forward+, Jolt and 120 physics ticks per second.

## License and credits

The [MIT license](LICENSE) covers the original code and assets. Chakra Petch uses the [SIL Open Font License](godot/art/fonts/OFL.txt). The following Freesound excerpts in `art/foley` are CC0.

- [Ar15-Real Recording.wav by SuperPhat](https://freesound.org/people/SuperPhat/sounds/432366/) supplied report.wav (75–135 ms). This is the first attack of the processed rifle burst.
- [carbine single.wav by cognito perceptu](https://freesound.org/people/cognito%20perceptu/sounds/46655/) supplied carbine.wav (400–1400 ms) for the crack and outdoor reflections.
- [Saiga 12k Gunshot by Kobrakon47](https://freesound.org/people/Kobrakon47/sounds/569309/) supplied shotgun.wav (137–787 ms) for the close shotgun sound.
- [Medium distance shotgun 1.wav by moosegravy](https://freesound.org/people/moosegravy/sounds/431825/) supplied range.wav (541–1381 ms) for the shotgun and echoes.
- [shotgun_rack.wav by Pacifici](https://freesound.org/people/Pacifici/sounds/351226/) supplied rack.wav (233–873 ms) for the opening and closing action.

The old hitmarkers used [Opening a Can by Colonnades](https://freesound.org/people/Colonnades/sounds/807889/). The original excerpts remain in seal.wav (267–344 ms), tab.wav (2167–2209 ms) and lid.wav (2246–2310 ms).
