# Balance trials

The AI pilot can learn how to fight, then learn again without one of its moves. If a pilot trained without a move does just as well, nobody needs that move. If it does much worse, the game leans on it.

**Start again after the change to three Spaces.** The only results so far are from version 0.3.0, with other Spaces, no levels and a grapple in every run. They no longer apply.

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

1. Two pilots start from the same hand-written style. One may do anything and the other has no air dash. The driver enforces the ban.
2. Each generation tries 12 styles for each pilot in the same three fights, one in each Space. The next generation starts around the best four.
3. The final styles play new fights on seeds they never trained on. Every pilot gets the same seeds, so the comparison is between pilots rather than between lucky runs.

A style is 8 numbers in [pilot_style.gd](../godot/tools/pilot_style.gd), such as the distance to keep, how often to dash and how often to hover. Aim, reactions and mouse speed stay at one skill, **Experienced** unless you pass `--skill`, so nothing wins through inhuman aim.

A fight lasts 60 seconds, or less if the Space is cleared or the pilot dies. Later Spaces start at the level a run has by then, with random upgrades and evolutions to match. The score is **rounds cleared, minus one for each 100 damage taken**. Part of a round counts.

## Read the result

A gap counts as **needed** when its whole 95% interval is above a tenth of the full pilot's score, and **spare** when all of it is below. Anything else is **unclear** and needs more `--fights`.

- **Dash taken away** is the full pilot losing its dash without retraining. A large gap here that closes after training means the dash was a habit, not a need.

## Limits

- It uses the Carbine only and picks upgrades at random.
- The same seed can play out differently. The physics engine sometimes rounds the last digit another way, and a long fight magnifies it. Judge averages, not single fights.
- It knows the map and reads projectile paths better than a person can.
- It finds what is strong, not what is fun. Playtests decide that.

## Watch a trained pilot

Copy a style from the end of training. This saves a run from Space 1 that [the replay command](arena-pilot.md#watch-your-recording) can play. For the same reason, a replay can stop early with "Replay mismatch". The values are the style, banned moves or `none`, rounds, Clearance Tier and seed.

```sh
godot --headless --path godot --fixed-fps 10 --script res://tools/pilot_trial.gd -- save "$PWD/build/trained" '{"distance":12}' none 4 0 5
godot --path godot --script res://tools/pilot_demo.gd -- replay "$PWD/build/trained"
```
