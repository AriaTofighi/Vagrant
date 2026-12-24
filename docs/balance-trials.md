# Balance trials

The AI pilot can learn how to fight, then learn again without one of its moves. If a pilot trained without a move does just as well, nobody needs that move. If it does much worse, the game leans on it.

The first question is the one from the first full playthrough: **does the air dash still beat everything else?**

## Run it

Use Godot 4.8 and Python 3 from the repository root. Set `GODOT` if it is not on your path.

```sh
python3 tools/pilot_train.py train build/dash
python3 tools/pilot_train.py test build/dash --tier 3
python3 tools/pilot_train.py test build/dash --tier 0
```

Training takes about 12 minutes on eight cores and saves after each generation. It uses the processor, not the graphics card, and leaves a quarter of it free. The game is copied first, so you can keep working on it. Run it again to carry on. Use a new folder after changing the game, because old scores no longer apply.

Fights run as fast as the processor allows, in [a copy of the game with nothing to see or hear](../godot/tools/bare_game.gd). After changing the game, make sure it still plays like the real one:

```sh
python3 tools/pilot_train.py check
```

The two should match about as often as the real game matches itself.

## What it does

1. Three pilots start from the same hand-written style. One may do anything, one has no air dash, and one has no grapple strikes. The driver enforces the bans.
2. Each generation tries 12 styles for each pilot in the same three fights, one in each of the first three Spaces. The next generation starts around the best four.
3. The final styles play new fights on seeds they never trained on. Every pilot gets the same seeds, so the comparison is between pilots rather than between lucky runs.

A style is 10 numbers in [pilot_style.gd](../godot/tools/pilot_style.gd), such as the distance to keep, how often to dash or strike and how often to hover. Aim, reactions and mouse speed stay at one skill, **Experienced** unless you pass `--skill`, so nothing wins through inhuman aim.

A fight lasts 60 seconds, or less if the Space is cleared or the pilot dies. Later Spaces start with five random upgrades for each Space before them. The score is **rounds cleared, minus one for each 100 damage taken**. Part of a round counts.

## Read the result

A gap counts as **needed** when its whole 95% interval is above a tenth of the full pilot's score, and **spare** when all of it is below. Anything else is **unclear** and needs more `--fights`.

- **Dash needed, strikes spare:** the dash still dominates.
- **Strikes needed, dash spare:** the balance has flipped.
- **Both needed:** compare the two gaps.
- **Dash taken away** is the full pilot losing its dash without retraining. A large gap here that closes after training means the dash was a habit, not a need.

## Next: are strikes the new dominant move?

Machines can no longer be kicked, so strikes can now be banned on their own. Every pilot keeps its wall jumps. The first result may also have favored strikes because the pilot aims badly. Run the same trial at two skills, each in its own folder:

```sh
python3 tools/pilot_train.py train build/strikes-experienced
python3 tools/pilot_train.py train build/strikes-expert --skill Expert
```

Then test each folder at Tier 3 and Tier 0. The score and the 10% margin stay as they are. Decide with the Expert result:

- **Strikes needed at both skills:** strikes dominate, however well you aim.
- **Needed at Experienced only:** strikes make up for poor aim.
- **Spare at both:** earning each strike has already fixed it.

## First result, version 0.3.0

These describe the game before kicks off machines were removed, walls could be climbed and strikes had to be earned. Do not compare new scores with them.

48 new fights for each pilot at each tier. Gaps are how far the full pilot scored ahead, with a 95% interval.

| | Tier 0 | Tier 3 |
| --- | ---: | ---: |
| Full pilot's score | 2.50 | 2.55 |
| Gap to no air dash | -0.02 (-0.28 to +0.25), spare | +0.07 (-0.22 to +0.34), unclear |
| Gap to no strikes or kicks | +0.73 (+0.49 to +0.95), needed | +0.87 (+0.65 to +1.08), needed |

**The air dash no longer dominates for this pilot.** Strikes and kicks are worth far more. At Tier 3 the dash could still be worth a little.

- The pilot hits with under a third of its shots, and a strike always destroys a small machine. Strikes may be worth less to a player who aims better.
- Strikes and kicks were banned together, so this does not say which one matters.
- Training did not clearly beat the hand-written style (+0.15 and +0.22, both unclear). It was not a thorough search for exploits.

## Limits

- It uses the Carbine only and picks upgrades at random.
- The same seed can play out differently. The physics engine sometimes rounds the last digit another way, and a long fight magnifies it. Judge averages, not single fights.
- It knows the map and reads projectile paths better than a person can.
- It takes gold rings only by accident, so this says nothing about each Space's own rule.
- It finds what is strong, not what is fun. Playtests decide that.

## Watch a trained pilot

Copy a style from the end of training. This saves a run from Space 1 that [the replay command](arena-pilot.md#watch-your-recording) can play. For the same reason, a replay can stop early with "Replay mismatch". The values are the style, banned moves or `none`, rounds, Clearance Tier and seed.

```sh
godot --headless --path godot --fixed-fps 10 --script res://tools/pilot_trial.gd -- save "$PWD/build/trained" '{"distance":12}' none 4 0 5
godot --path godot --script res://tools/pilot_demo.gd -- replay "$PWD/build/trained"
```
