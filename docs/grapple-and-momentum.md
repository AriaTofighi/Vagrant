# Grapple and momentum notes

The player reported that movement felt much better after [Phase 1, c97acc0](https://github.com/AriaTofighi/Vagrant/commit/c97acc0951380e46bf4f75a34c6efc8f0212cda9). The speed and acceleration settings stayed the same. Use this revision as a reference for catches, steering and input priority. The feedback applies to the changes as a group.

**Check where speed or control disappears before increasing a limit.** A player can lose a turn even when the speed display stays high. Record the direction of travel as well as the speed. For a visual problem with the legs or torso, see the [movement and animation notes](movement-and-animation.md).

## When the cable takes the load

Hook impact and cable tension can occur at different times. A fast player can move toward the anchor after the hook arrives. The cable stays slack until the player moves out to its full length.

Press Shift in the air after attachment to spend one dash charge. The boost adds up to 16 m/s across the cable. Movement input steers the boost. Without input, it follows the swing. A dash during hook flight still cancels the shot.

At 120 Hz, a player moving outward at 30 m/s covers 25 cm in one step. If 20 cm of slack remains, only the last 5 cm extend past the limit. The old calculation treated that excess as 6 m/s of outward speed. It then marked the cable as taut and lost the chance to convert the rest.

[Grapple.contact_time and constrain](../godot/player/grapple.gd) find the point where the cable becomes taut. At that point, split velocity into motion along the cable and motion across it. With a swing direction available, the speed before jet thrust or braking is

```text
sqrt(across_speed² + (0.70 × outward_speed)²)
```

Apply swing forces only for the time left in the step. The collision sweep covers the free motion and the chord of the arc. The velocity at the end of the arc points along the tangent. [Walker.step](../godot/player/walker.gd) uses that exit velocity only if the sweep is clear. Restoring it after a collision can give back speed that the wall removed.

## When a diagonal stops turning

The old air steering rule stopped all input when the speed along the requested direction reached 13.3 m/s. At a 45° angle this happened at about 18.8 m/s, below the 19.95 m/s sprint speed. A player could jump at a sprint and immediately lose W+D steering.

`Walker.steer` applies the steering input first. It then limits horizontal speed to the greater of the movement target and the speed already carried. This leaves room to turn at high speed. Pulling back still brakes. Keep repeated jump friction separate from this limit.

## When two actions compete

| Symptom | Decision in Phase 1 | What to preserve |
| --- | --- | --- |
| A wall kick weakens the first grapple. | The kick restores the dash and leaves the pull state alone. | Landing restores a full pull. A subsequent new anchor in the air gives up to 40%. A kick keeps the used anchor history. |
| Space pushes the player away from a reachable lip. | Check the top surface and both parts of the climb before applying the kick. Check again after movement for a new contact. | Input can identify the lip after a collision removes inward speed. Carry only the actual horizontal velocity. Leave the kick available if the climb fails. |
| An arch takes a shot aimed at a pylon. | Prefer a valid direct wall hit within 30 m when the assisted socket is more than 18° off center. Add 0.20 to the score of a used arch. Lower scores win. | Keep the visibility, reach and recent release checks. Looking through open space should still select an overhead arch. |

## Compare future changes

Use the [record and replay instructions](../README.md#traversal--combat). Replay the same commands for each revision. The route driver can change its aim when the path changes.

1. Compare the anchor and approach velocity first. For a dive catch, compare speed at first tension and at release. A different anchor changes the arc.
2. Jump at a sprint. Compare W, W+A, W+D and sideways input. Check the change in heading and horizontal speed separately.
3. Kick before the first grapple, then kick between two grapples. Check the pull indicator and whether the anchor is fresh.
4. Approach a clear lip and a blocked lip. Repeat with a tap and a held jump. Aim at a pylon with an arch above it, then aim through the opening.

For each useful comparison, record the revision, input, anchor, approach speed and player feedback. Keep calculated examples separate from measured results.
