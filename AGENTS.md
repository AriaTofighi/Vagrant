# Vagrant

## Godot interface resolution

- Render menus, HUD text and controls at the window's native resolution. Keep the UI separate from the 3D render scale.
- Keep text controls and their parents at `Vector2.ONE` scale. Do not use `Control.scale`, a canvas transform or an enlarged low-resolution viewport to fit a menu to the screen.
- On initial layout and each resize, calculate the size factor from the available width and height. Use it to set integer font sizes, control dimensions, margins and spacing. Use containers and anchors for alignment.
- Rasterize custom vector icons at their final pixel size. Include popups and developer tools in the same sizing pass.
- During code review, check the text and all parent transforms. See `godot/ui/pause.gd` and `godot/ui/pilot_menu.gd` for examples.
