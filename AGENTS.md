# Vagrant

## Choosing checks

Run checks from the repository root. Use [Development](docs/development.md#checks) for setup and the list of checks by feature.

- **Everyday gameplay edits** — Start with `python tools/check.py quick`. It covers movement, all four weapons, upgrades, a scripted clear, scoring, death and reset. It skips the AI pilot, long stress tests and networking.
- **A specific feature or failure** — Run the matching checks directly, especially for areas outside quick coverage. For example, use `python tools/check.py cards` for upgrade layouts, `python tools/check.py coop online` for multiplayer, `python tools/check.py pilot` for pilot behavior or `python tools/check.py soak` for prolonged combat.
- **Several local edits** — Use `python tools/check.py changed` to select jobs by files edited since each job last passed. A cold cache or an unmapped change can run the full suite. Use a named check to repeat a test even when files are unchanged.
- **Broad changes, check runner changes or release validation** — Run `python tools/check.py` for the full suite. For a focused fix, quick and the relevant feature checks are usually enough. For documentation-only edits, verify the instructions and links.

## Godot interface resolution

- Render menus, HUD text and controls at the window's native resolution. Keep the UI separate from the 3D render scale.
- Keep text controls and their parents at `Vector2.ONE` scale. Do not use `Control.scale`, a canvas transform or an enlarged low-resolution viewport to fit a menu to the screen.
- On initial layout and each resize, calculate the size factor from the available width and height. Use it to set integer font sizes, control dimensions, margins and spacing. Use containers and anchors for alignment.
- Rasterize custom vector icons at their final pixel size. Include popups and developer tools in the same sizing pass.
- During code review, check the text and all parent transforms. See `godot/ui/pause.gd` and `godot/ui/pilot_menu.gd` for examples.
