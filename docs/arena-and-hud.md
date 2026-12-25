# Arena and HUD design guide

Players should be able to choose a route before takeoff and see where to land while they are in the air. Keep the middle of a landing open so players can carry speed into the next move.

## Practice

[course.gd](../godot/course.gd) builds the practice map from the same helpers as the Spaces. Give each new drill a grounded retry area, a safe start and a view toward the first move. Place the retry area before the takeoff, so a failed first attempt returns to that drill. Every gap has to work with a jump and a dash. [course_check.gd](../godot/tools/course_check.gd) drives a player around the whole map to prove it.

## Spaces

[realm.gd](../godot/spaces/realm.gd) is the base of every Space in a run. Give each one landmarks that read from the opposite side, a clear middle to fight in, and something worth taking at the top of its climbs. Use `block`, `slab`, `ramp` and `pillar` for anything solid, and `art` for scenery. Blocks that stand on the floor become obstacles that machines route around. Add drop pads to every platform a player can stay on, because machines that cannot climb are sent in again there.

The look is low-poly with flat colours, fog and a dithered picture. Coral means danger and nothing else.

Every route and escape has to work on foot. Keep cover close enough to reach.

## HUD

The HUD shows what the player needs for the next decision and hides everything else. Before adding a readout, check whether the world, a sound or an existing element already says it. Never show the same value twice.

Draw it in [hud.gd](../godot/ui/hud.gd) directly over the scene, without panels. Use Tomorrow Bold Italic for values and ExtraBold Italic for banners, uppercase, with a single offset shadow and tabular digits. Full sentences, such as narration and upgrade descriptions, keep normal capitals. The upgrade and results screens in [run_screen.gd](../godot/ui/run_screen.gd) use the same typeface.

### Color

| Color | Meaning |
| --- | --- |
| Warm white | Information. Health, ammunition, names. |
| Muted silver | Context for a nearby value, such as magazine size. |
| Gold | Yours to use or take. Ready dashes and Exploit, waiting upgrades, hover, tricks, exposed enemies. |
| Coral | A threat or something critically low. Attacks, boss health, low health and ammunition. |

Keep cyan on physical route markers.

### Size

Use `VALUE` (44) for health and ammunition, `TITLE` (24) for names and events, and `LABEL` (18) for support. Only a wave banner is larger. Enemy warnings use 20.

### Placement

- **Lower left:** health, shield, dash arrows, and the Exploit with its cooldown ring and key. The team's level is above them. Gold diamonds count waiting upgrades and a hexagon marks a waiting evolution point.
- **Lower right:** weapon, rounds and magazine size. A thin strip appears only during a reload, swap, shotgun cycle or Blaster recharge. The reload key appears only when ammunition is low.
- **Upper left:** wave number and enemies left.
- **Top center:** boss health.
- **Under the sight:** hover. The gauge is hidden at full charge, and it is the only one.

### Rules

- Draw every bar with `meter`. Bars lean with the italic type and show recent losses as a trail.
- Mark larger enemies in view, and smaller ones only while they attack. Off-screen arrows are for attacks, Agents and the last four enemies. Enemies marked by the Exploit show through walls.
- Hide the HUD while the upgrade or results screen is open.
- Set `bright` on a Space that is nearly white. Its text, bars and weapon icon then get a dark edge, and the colors keep their meaning.
- Use `words` for corner displays and `viewport_text` for labels near the sight or a projected target. Both draw at the final pixel size and round the baseline. Measure with `label_width` before placing adjacent text. Scaling text after it is drawn blurs it.
- Keep aim and hit feedback in viewport coordinates. Calculate the shotgun spread from the camera and weapon, and keep gauges below that radius.
- Use shapes as well as color. Armor hits have capped tips.

## Settings menu

Build it in [pause.gd](../godot/ui/pause.gd) with the colors at the top of that file, which the title, Solo, Co-op and AI pilot pages share. Page titles lean like the logo and everything else is upright. The main action and the selected tab are black on a white block. Gold is only for the logo and the player's record. Give each setting one full-width row, with the name on the left and the control on the right. Group rows under a short section heading.

- Name the setting in a few words. Put the explanation and any side effects in `HINTS`. It appears at the bottom for the row under the pointer or focus.
- Show the unit with the value, not in the name.
- Add sizes through `_fit` in 1440 × 810 layout units so text stays sharp at every window size.
- Use `slider`, `choice` and `check` so a new row gets its hint, highlight and default value.

## Main menu

[main_menu.gd](../godot/ui/main_menu.gd) draws the menu and [title_stage.gd](../godot/ui/title_stage.gd) runs the shot behind it. [title_hall.gd](../godot/ui/title_hall.gd) builds the place: a strip of motherboard between server racks, ending at a white doorway. It takes its shapes and colours from the three Spaces, so a change to a Space's palette shows here too.

- List only what the player can start now. Labels should explain themselves. Add a line of text only for modes a new player could not tell apart, and show a saved record where one exists.
- Draw the logo from [wordmark.gd](../godot/ui/wordmark.gd) at its final pixel size. It stands alone, without a tagline. The gold door in the second A echoes the doorway in the shot.
- Keep the left half for text and the right half for the Wanderer. The shade fades out before it reaches them.
- Set the framing in screen fractions so it survives any window shape. The doorway stands whole between the menu and the Wanderer's head. Run the title check after moving anything.
- Keep everything moving slowly: breath, a glance, blinking lights, a drifting camera that follows the pointer a little. Nothing should pull the eye off the menu.
- The two title lights affect only the Wanderer. They go with the hall when play starts, and the practice course comes back.
- **Retro picture** covers the shot and never the text.
- Cover each cut between the menu and the game with a short fade.
