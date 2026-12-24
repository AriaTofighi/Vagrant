# Movement and animation notes

## What improved the run

The goal is a fast, athletic run with a clear push-off and a relaxed recovery. The player reported that the revised forward and diagonal runs felt much better. [Commit dac0622](https://github.com/AriaTofighi/Vagrant/commit/dac062275a393237b54b0bc8ac8254fdb0b22fe1) records the changes. Use it as a starting point for future comparisons.

**If the legs look short, check the pose first.** The old sprint held the hips low and kept the supporting knee bent. Raising the belt by 4 cm at full speed reduced the estimated knee bend from 61° to 49° as the foot passed under the hip. These figures come from flat-ground geometry. They exclude foot locking and terrain. The [model](../art/build_wanderer.py) still has a 41.5 cm thigh and a 40.2 cm shin.

**If a diagonal run looks weak, check which direction counts as sideways.** The old pose treated W+D as a partial sidestep. At 45°, it removed about 37% of the heel lift and 35% of the boot pitch. It also shortened the two steps differently. Both W and W+D select sprint speed under the same conditions. They should have the same energy.

## How to turn while running

[RunPose.advance](../godot/player/run_pose.gd) controls the direction of the hips and chest relative to the camera. [Wanderer.pose](../godot/player/wanderer.gd) applies that direction to the skeleton.

| Situation | Intended movement |
| --- | --- |
| Free run or sprint | Turn the hips, chest and carried weapon toward travel. Let the head follow the camera within 72° of the chest. |
| Fire or hover on a forward diagonal | Keep the full 45° leg turn. Align the gun immediately. Let the spine absorb the difference as the chest returns toward the camera. |
| Move sideways while aiming | Face the camera and take shorter side steps. Keep the hips steady near 90° so small direction changes cannot flip the knees. |
| Move backward while aiming | Turn the hips toward the opposite diagonal and backpedal. Keep the weapon on target. |

For a steady W+D sprint, the camera sees 45° of travel to the right. The pelvis also turns 45° to the right. In the pelvis frame, the step goes straight forward. This is why the diagonal preserves heel lift. Apply the side-step corrections in `pose_leg` **after** this rotation. Use the same frame for the boot path, knee bend direction, shin guards and planted foot.

Firing leaves sprint speed available. Hovering also keeps the gun raised. [Walker](../godot/player/walker.gd) owns physical movement.

## What to tune

| Symptom | First place to look | Baseline at dac0622 |
| --- | --- | --- |
| The runner crouches or bounces too much | `Wanderer.pose` | The 4 cm rise fades in with gait. The belt drops 6.4 cm per step at a run and 7.3 cm at a sprint. Adjust height and compression separately. |
| The knee snaps straight | `RunPose.soften`, `fit_step` | Ease extension from 79 cm toward 81.1 cm. Lift the free boot in the air. Near contact, shorten the step along the surface. |
| The boots slide or cross | `Footprint.follow`, `pose_leg` | Hold the contact point in world space. Check the heel and toe as the boot rolls. At full gait each boot starts 11.5 cm from the centerline. |
| The shoulders move rigidly with the hips | `Wanderer.pose` | The hip swing has a phase offset of 0.32 radians. The shoulder drive uses 0.08 radians in the opposite direction. Reduce shoulder motion when aiming. |
| Turning feels slow | `RunPose.advance` | Free turns use a rate of 20 per second. Aim uses 32. For a fixed target these cover about 95% of the turn in 0.15 s and 0.09 s respectively. The stride direction also has its own smoothing. |
| The legs flicker near sideways travel | `RunPose.advance` | The aim twist has a 55° limit. Twist fades to zero when the forward or backward component of the unit travel vector falls to 0.10 or less. |

### Keep timing and distance separate

Use actual horizontal displacement after collisions for grounded steps. Input alone can make a player run in place against a wall. At the default [movement speeds](../godot/tuning/motion.gd), `advance_stride` gives about 2.22 complete cycles per second at 13.3 m/s and 2.72 at 19.95 m/s. Each cycle has two steps.

The sprint covers about 7.34 m per cycle. That distance sets the speed of the backward foot sweep during contact. The ankle only travels within the reach of the leg. Tune `STRIDE_KEYS` for the shape of the swing. Keep four poses easy to distinguish at game speed.

1. The boot sweeps back into contact.
2. The hips drop as the supporting knee bends.
3. The trailing leg extends as the heel rises.
4. Both feet clear the ground. The knee leads the recovering boot forward.

### Keep the shot independent of the shoulder turn

[Practice](../godot/practice.gd) updates equipment, poses the player, then calls `fire_weapon`. [Weapon.wants_fire](../godot/combat/weapon.gd) includes a queued shotgun shot. Carbine rounds and shotgun pellets fly along the camera's line of sight, and [bullets.gd](../godot/combat/bullets.gd) finds what they hit. The muzzle position only affects where they appear to start.

Raise the barrel on the trigger tick. Allow about 0.1 s for the chest to turn. The pose holds aim for at least 0.10 s on input. A shot sets the hold to 0.15 s for the carbine or 0.54 s for the shotgun. Check these timers if the gun drops between shots.

## Wall contact and release

The walker checks the next jump window after movement. A nearby wall can permit a wall jump before the boot touches it. Only a surface within 4.5 cm of the capsule can slow the descent of the [walker](../godot/player/walker.gd) or be climbed. Upward speed and travel along the wall stay independent of the brake. Push into the wall to climb. No button is needed, so jump always leaves the wall. A jump keeps its own rise first, and the climb takes over once that slows to `climb_speed`. `climb_speed` and `climb_time` are in [motion.gd](../godot/tuning/motion.gd). [climb_check.gd](../godot/tools/climb_check.gd) covers the reach.

The [wall pose](../godot/player/wall_pose.gd) raises the near arm above the shoulder. The hips turn toward the wall and the knees bend together. Both boots press into the surface at the toes, with a 5 cm height difference. On a climb the boots take turns and the hand pulls in time with them. The pose keeps the same lead side if the camera turns. Separate checks at the glove and second boot detect short ledges and corners. The hand returns to the weapon for aiming or reloading. Both legs extend on a wall jump, which applies immediately.

For review, approach both sides of the climb wall and a diagonal face. Turn the camera during descent, fire, climb, jump off and grapple. Check the boot against the dust trail. Check that a passing grapple does not slow down.

## Advanced movement poses

Use the [Practice controls](../README.md#advanced-movement) and compare the pose with the move name above the health bar. F3 keeps the latest result. The movement code determines success. The rig can start to prepare for a vault while the player is still climbing.

| Move | What to look for | Where to adjust it |
| --- | --- | --- |
| Roll cancel | The body unfolds from the current roll angle onto the left hip. The left shin folds under the body as the right heel kicks forward. | [DashPose](../godot/player/dash_pose.gd) releases the roll over 0.11 s. [SlidePose](../godot/player/slide_pose.gd) controls the hip, palm and boots. |
| Vault hop | The left hand pushes off, both knees tuck up and the left boot reaches down first. | [Wanderer](../godot/player/wanderer.gd) starts the tuck during a buffered climb and unfolds the legs after takeoff. |
| Vault slide | The right heel clears the edge first. The hips drop behind it as the left hand sweeps back to brace the slide. | [Wanderer](../godot/player/wanderer.gd) starts the leg swing. [SlidePose](../godot/player/slide_pose.gd) continues it into the slide. |
| Swing | The trunk hangs in line with the cable under load. The legs trail as a second, looser link, stretch at the bottom and tuck when the weight comes off. Chest and hips turn into the direction of travel, and the body carries its momentum for a moment after release. | [SwingPose](../godot/player/swing_pose.gd) works out the pull from the player's real acceleration. `hang_from_cable` in [Wanderer](../godot/player/wanderer.gd) moves the body with it. Aiming limits the lean. |

Compare early and late roll cancels. For each vault, compare a press during the climb with a press just after landing. A late input skips the preparation at the edge.

## Compare future changes

Change one setting at a time. Use the same camera, terrain and input for each comparison. The [record and replay instructions](../README.md#traversal--combat) describe how to repeat an input sequence. Review the run at normal speed first. Slow it down to locate a problem.

- Alternate W, W+A and W+D. Compare heel height, push-off, shoulder swing and the time each foot stays on the ground.
- Hold a diagonal. Tap fire, hold fire, hover and release. Check the first shot, the return to carry and a queued shotgun shot near cover.
- While aiming, move from a forward diagonal through a sidestep into a backward diagonal. Repeat on the other side. Watch for a sudden knee or head turn.
- Brake on a ramp, reverse, jump, land and roll. Check for sliding soles, locked knees and a leftover turn when the player stops.

When a change feels better, record the commit, the symptom, the setting that changed and the conditions used for comparison here.

## Design references

- [Epic Games, Animation in Lyra](https://dev.epicgames.com/documentation/unreal-engine/animation-in-lyra-sample-game-in-unreal-engine) explains how to rotate the lower body and adapt stride length to movement.
- [Valve, Source SDK player animation](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/shared/base_playeranimstate.cpp#L737-L807) shows how to track the direction of the feet separately from the view.
- [Rune Skovbo Johansen, LegAnimator](https://github.com/runevision/LocomotionSystem/blob/master/Assets/Locomotion%20System%20Files/Locomotion%20System/LegAnimator.cs#L1459-L1547) shows how to calculate hip height from available leg reach.
- [Daniel Holden, Motion Matching](https://github.com/orangeduck/Motion-Matching/blob/main/controller.cpp#L786-L920) shows how to lock and release a foot and limit leg extension.
- [ALS Refactored, standing animation](https://github.com/Sixze/ALS-Refactored/blob/main/Source/ALS/Private/AlsAnimationInstance.cpp#L909-L939) separates stride length from playback speed.
- [Jason Martinsen, Animating Dynamic Run Cycles](https://www.animationmentor.com/blog/animating-dynamic-run-cycles/) shows how to make the main poses distinct in a stylized run.
