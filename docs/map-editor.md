# Map editor

Press **F5** anywhere in a build from source to edit the map you are standing on, from where you are looking. Press **F5** again to play from the camera. You do not need to save first. **Settings → Dev → Map editor** opens it too. It covers Server Central, Memory Lane, The White Room and Practice.

## Play and edit

| Key | Action |
| --- | --- |
| F5 | Play from here. If you came from a run, the run goes on with the same build. Otherwise you walk round the map alone |
| Shift+F5 | Play from here with the machines of that Space |
| Ctrl+F5 | Walk round alone, even during a run |
| Ctrl+S | Save |
| F1 | Every key and click |

A run on an unsaved map, or one started from the editor, gives no records or unlocks and is never recorded for the pilot. Co-op always uses the saved maps.

Unsaved edits stay open when you leave the editor. They are also kept on disk, so after a crash the editor offers them back. Each save keeps the version it replaces in `build/map-history`, up to 60 for each map.

## Build

- **Add** lists every piece with a picture. Press **Space** to search it. Click once to put a piece down at its usual size, or drag to size it. Slopes and other pieces with two ends run from where you press to where you let go.
- **Drag** the selection to slide it, **Ctrl+drag** to lift it and **Alt+drag** to copy it. **Shift+drag** a face to pull it. The opposite face stays where it is.
- **Ctrl+D** copies again by the same step, so one Alt+drag and a few presses make a row.
- **Swap**, on the Piece page, turns the selection into another kind. Place, size and colour carry over where the new kind has them.
- **C** takes a copy of whatever is under the pointer. **G** selects everything alike.
- **Drop a `.glb` file** on the window to add a model. It goes to `godot/maps/assets` and can be placed at once. The editor shows a new export of the same file by itself.
- **Save as part** keeps the selection under Add, for any map.

## Numbers

Drag the name of a number to change it, or type a sum. `+=2` adds to every selected piece. `*=1.5` scales them. A sum can use `i`, the place of each piece in the selection, so `+=i*2` makes stairs.

**Arrange** works on the selection:

| Way | Result |
| --- | --- |
| Line, Ring, Grid | Copies at even steps |
| Between | Fills the way between two pieces, blending place, size and colour |
| Scatter | Copies at random, with a smallest gap |
| Vary | Random changes to place, turn and size |
| Shuffle | Deals the same places, sizes or colours out again |
| Align, Space evenly, Snap | Tidies what is there |
| Mirror, Scale | Works on the selection as a whole |
| Formula | A sum for each of place, turn and size |

After **Apply** the numbers stay live. Change them and watch, or press **Throw again** for other dice. One undo takes the whole arrangement back.

Formulas can use `x`, `y`, `z`, `w`, `h`, `d` and `turn` for the piece, `i` and `n` for its place in the selection, `t` from 0 to 1 along it and `r` for a random number.

## Groups that repeat

A group can repeat what is in it by a turn, a step or a mirror. Change any copy and the rest follow. Server Central's sides are one side repeated four times. **Make copies real** turns the copies into pieces of their own, for when one of them has to differ.

## Checks while you build

The **Map** page lists what is likely to be wrong, such as a drop pad in the air, a slope too steep for machines or a Space with no start. Click a line to go there. The tape measure, **M**, says whether a player can make the jump between two points. The bottom line counts triangles and solids. These are hints. Play the route to be sure.

## Files

Each map is a file in [godot/maps](../godot/maps), with one piece on each line so changes read well in Git. You can edit it by hand or with a script while the editor is open, and the editor loads the new version. If you have changes of your own, it asks first.

[pieces.gd](../godot/spaces/pieces.gd) says what each kind of piece is and builds it. To add a kind, add an entry to `KINDS`, any new fields to `FIELDS`, and a builder. The editor gets its tile and its rows from there. [map_file.gd](../godot/spaces/map_file.gd) reads and writes the files. The comment at the top of [map_editor.gd](../godot/editor/map_editor.gd) lists the rest.

Moving things a Space's rules depend on, such as bus routes, stations or Agent areas, can break those rules. Run the checks for that Space after a large change. `python tools/check.py changed` picks them for you. Some of those checks expect the present layout, and will need new numbers when you change it on purpose.
