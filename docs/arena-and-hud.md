# Arena and HUD design guide

Players should be able to choose a route before takeoff and see where to land while they are in the air. Keep the middle of a landing open so players can carry speed into the next move.

## Platforms

Build the walking surface with `Architecture.deck` in [architecture.gd](../godot/art/architecture.gd). The body origin sits on the walking plane. The same dimensions drive the collision slab, shader inset and edge panels. The arena adds supports underneath. The shallow version preserves the timed circuit's original clearance.

Use warm, matte paving for the walking surface, dark steel for structure, ivory for the outer panels and brass for joints. The paired amber lamps identify platform corners from a low approach. Keep bevels, fittings and lamps inside the existing collision profile where a player can touch them. Batch static details through `_place` and `_bake`. Include each dimension or option that changes a mesh in its cache key.

## Routes

| Decision | Cue | Placement |
| --- | --- | --- |
| Which way do I turn? | Gold chevrons | Aim them from the approach toward the actual destination, including the sideways offset. |
| Where do I jump? | Gold takeoff mark | Place it just inside the lip. Give the distance once. |
| Where can I land? | Cyan corners | Mark the near edge of the receiving deck. Keep the center open. |
| Which move do I use? | Short floor stencil | Name the drill at its entrance. Read key names from the current bindings. |
| Where do I shoot? | Target plate with a visible core | Keep the firing lane separate from the run-up. Put cover in its own bay. |

Use the helpers in [course.gd](../godot/course.gd). Give each new drill a grounded retry area, a safe start and a view toward the first move. Place the retry area before the takeoff so a failed first attempt returns to that drill. Flyovers do not change the retry point. Leave the outer island recovery space open.

## Districts

Loitering has three districts, built in [districts.gd](../godot/combat/districts.gd). Give each one a landmark that reads from the opposite rim, one way of moving that it rewards, and something worth taking at the top of its climb. Keep a clear yard around the Agent's post. Register grounded walls as obstacles so machines route around them, and leave raised pieces out.

Every Space also hangs gold rings, from [pull.gd](../godot/combat/pull.gd). Place each one where a player on the ground can see it, over open floor where machines gather. Use the same ring everywhere and change only what hangs from it, so the load shows what will happen.

## HUD

The HUD shows what the player needs for the next decision and hides everything else. Before adding a readout, check whether the world, a sound or an existing element already says it. Never show the same value twice.

Draw it in [hud.gd](../godot/ui/hud.gd) directly over the scene, without panels. Use Barlow Semi Condensed ExtraBold Italic, uppercase, with a single offset shadow and tabular digits. Full sentences, such as the Landlord's lines and upgrade descriptions, keep normal capitals. The upgrade and results screens in [run_screen.gd](../godot/ui/run_screen.gd) use the same typeface.

### Color

| Color | Meaning |
| --- | --- |
| Warm white | Information. Health, ammunition, names. |
| Muted silver | Context for a nearby value, such as magazine size. |
| Gold | Yours to use or take. Ready dashes, hover, salvage, tricks, exposed enemies. |
| Coral | A threat or something critically low. Attacks, boss health, low health and ammunition. |

Keep cyan on physical route markers.

### Size

Use `VALUE` (44) for health and ammunition, `TITLE` (24) for names and events, and `LABEL` (18) for support. Only a wave banner is larger. Enemy warnings use 20.

### Placement

- **Lower left:** health, shield and dash arrows. The last trick appears above them.
- **Bottom center:** Momentum and its damage bonus, hidden at zero. Upgrades loaded into the next shot appear above it.
- **Lower right:** weapon, rounds and magazine size. A thin strip appears only during a reload, swap, shotgun cycle or Blaster recharge. The reload key appears only when ammunition is low.
- **Upper left:** wave number and enemies left. In the hunt, each Agent still standing with its salvage and the attack it learns next. A name turns coral once that Agent is fighting. Traversal Trial uses this space for timing and splits.
- **Top center:** boss health, then the Landlord.
- **Under the sight:** release bars, then hover. The hover gauge is hidden at full charge, and it is the only one.

### Rules

- Draw every bar with `meter`. Bars lean with the italic type and show recent losses as a trail.
- Mark larger enemies in view, and smaller ones only while they attack. Off-screen arrows are for attacks, salvage, Agents and the last four enemies.
- Hide the HUD while the upgrade or results screen is open.
- Use `words` for corner displays and `viewport_text` for labels near the sight or a projected target. Both draw at the final pixel size and round the baseline. Measure with `label_width` before placing adjacent text. Scaling text after it is drawn blurs it.
- Keep aim and hit feedback in viewport coordinates. Calculate the shotgun spread from the camera and weapon, and keep gauges below that radius.
- Use shapes as well as color. Armor hits have capped tips, a loaded hook closes into a smaller diamond, and the two release bars meet at maximum bonus.

## Settings menu

Build it in [pause.gd](../godot/ui/pause.gd) with the HUD's typeface and colors. Gold marks the main action, the selected tab and values the player has set. Give each setting one full-width row, with the name on the left and the control on the right. Group rows under a short section heading.

- Name the setting in a few words. Put the explanation and any side effects in `HINTS`. It appears at the bottom for the row under the pointer or focus.
- Show the unit with the value, not in the name.
- Add sizes through `_fit` in 1440 × 810 layout units so text stays sharp at every window size.
- Use `slider`, `choice` and `check` so a new row gets its hint, highlight and default value.

## Main menu

[main_menu.gd](../godot/ui/main_menu.gd) draws the menu and [title_stage.gd](../godot/ui/title_stage.gd) runs the shot behind it.

- List only what the player can start now. Labels should explain themselves. Add a line of text only for modes a new player could not tell apart, and show a saved record where one exists.
- Draw the logo from [wordmark.gd](../godot/ui/wordmark.gd) at its final pixel size. It stands alone, without a tagline.
- Skip key prompts while the menu is mouse and keyboard only. Revisit this when controllers are supported.
- Keep the left half for text and the right half for the Wanderer. The shade fades out before it reaches them.
- Set the framing in screen fractions so it survives any window shape. The sun belongs inside the first arch, beside the Wanderer's head. If you move that arch or the sun, run the title check and find a new mark.
- Keep everything moving slowly: scarf, breath, a glance, a drifting camera that follows the pointer a little. Nothing should pull the eye off the menu.
- The two title lights affect only the Wanderer. Turn them and the lens off when play starts.
- Cover each cut between the menu and the game with a short fade.
