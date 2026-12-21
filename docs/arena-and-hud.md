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

## HUD

Draw uppercase text directly over the scene with a single offset shadow in [hud.gd](../godot/ui/hud.gd). Use Barlow Semi Condensed ExtraBold Italic for all HUD text. Keep tabular digits on so the timer and counters stay aligned. Keep panel backgrounds transparent. Draw coloured bars without outlines or shadows.

Use `words` for the corner displays and `viewport_text` for labels near the sight or a projected target. Both draw the font at its final pixel size and round the baseline to a whole pixel. Use `label_width` to measure the uppercase text at that same size before placing adjacent text. Scaling the canvas after Godot has drawn the letters can blur their edges, especially at fractional scales.

- Use red for the health bar, warm white for current values, gold for available actions and personal bests, muted silver for secondary information, and coral for warnings. Keep cyan on physical route markers.
- Group health, dash and hover at lower left. Keep ammunition and optional horizontal speed at lower right. Give current values larger type than labels and peaks.
- Leave transparent gaps between segments, including in the empty track and damage trail. Each segment represents 10 HP or one round. Keep the magazine visible during a reload and use a separate strip for action progress.
- Give the weapon silhouette a single offset shadow without an outline. If the reload key name needs more room, keep the silhouette and omit the weapon name.
- Keep text shadows at 78% opacity. Place them directly below small labels and slightly to the right under large numbers.
- Show movement results briefly above health. Keep the upper left clear in Free Practice. Reserve that space for timing and splits in Traversal Trial.
- Keep aim and hit feedback in viewport coordinates. Calculate the shotgun spread radius from the camera and weapon. Place the grapple and hover indicators below that radius so the sight stays clear during zoom.
- Use shapes as well as color. Armor hits have capped tips, a loaded hook closes into a smaller diamond, and the two release bars meet at maximum bonus.
