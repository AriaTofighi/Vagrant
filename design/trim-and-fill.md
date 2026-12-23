# Vagrant: trim and fill

Keep the game's shape, cut what isn't yours, then fill the gaps yourself. To start from a blanker page, use [from-scratch.md](from-scratch.md). You don't need both.

**How to use it**

- Write after the colons, in any order. Rough is fine.
- Write "cut" where you want something gone. Anything still blank at the end is a candidate to cut.
- Put sketches, photos and audio in this folder and write the file name in the slot.
- Claude builds what you write and points out clashes. It does not fill in blanks. Undecided things show in the game as "Upgrade 07" or "Agent 03".

---

## Part 1: Trim

Tick what stays. Tick anything that was your idea, or that you'd miss. Everything unticked goes. This lists what each thing does, because you can keep an effect and still rename it in Part 2.

### Shared upgrades (23 now, aim for about 10)

Do a thing, deal more damage. Keep one or two:

- [ ] No Fixed Address: the faster you move, the more damage
- [ ] Adrenaline: Momentum lasts longer and adds more damage
- [ ] Air Miles: time in the air adds damage
- [ ] Whiplash: the first shots after a grapple strike or fast swing hit harder
- [ ] Trick Shot: rounds loaded by a trick hit harder
- [ ] Dead Air: more damage while you hover
- [ ] Last Call: the end of the magazine hits harder
- [ ] Foot Traffic: each kick adds damage until you land

Movement sets off an area burst. These overlap:

- [ ] Sonic Boom: passing 32 m/s sends out a shockwave
- [ ] Hard Landing: diving into the ground sends out a shockwave
- [ ] Backdraft: an air dash leaves an explosion behind
- [ ] Rebound: kicking off something shocks the three nearest enemies

The rest:

- [ ] Slipstream: grapple strikes and fast swings raise fire rate
- [ ] Kinetic Plating: starting a slide at speed gives a shield
- [ ] Second Wind: one or two extra air dashes
- [ ] Right of Entry: grapple strikes hit harder and blast the area
- [ ] Clean Getaway: any kill gives back an air dash and some hover
- [ ] Chain Reaction: enemies explode when they die
- [ ] Aftershock: every blast goes off a second time
- [ ] Split Round: hits throw fragments into the enemies behind
- [ ] Bank Shot: shots bounce to another enemy
- [ ] Live Wire: the grapple line shocks enemies near it
- [ ] Static Charge: anything but a shot charges enemies, and your next shot sets it off

### Extra gun upgrades (12 now, suggested 0)

- [ ] Carbine, Paid in Full: core hits put rounds back
- [ ] Carbine, Return Address: misses bounce off walls into an enemy
- [ ] Carbine, Marked: repeated hits on one enemy set off a blast
- [ ] Shotgun, Personal Space: close kills load shells
- [ ] Shotgun, Heating Bill: hits set enemies alight
- [ ] Shotgun, Air Rights: tighter pattern and longer reach in the air
- [ ] Locator, Forwarding: a dart that kills sends out more
- [ ] Locator, Knock Knock: kicks fire darts
- [ ] Locator, Late Fees: each dart in an enemy makes the next hit harder
- [ ] Blaster, Raise the Roof: your own bursts launch you
- [ ] Blaster, Afterglow: bursts leave burning plasma
- [ ] Blaster, Growing Concern: orbs grow as they fly

### Salvage (8 now, aim for 3 or 4)

An easy contract pays two different kinds, so the minimum is 2.

- [ ] Long Line: longer grapple
- [ ] Deep Pockets: bigger magazines
- [ ] Quick Hands: faster reloads
- [ ] Spare Tank: longer hover
- [ ] Greased Soles: slides hold their speed
- [ ] Fresh Legs: ground dash comes back faster
- [ ] Loose Rounds: tricks load more ammo
- [ ] Thick Coat: +20 maximum health

### Agents (9 now, aim for 5)

You meet one in each of the first four Spaces, never the same one twice. Five is the fewest that always leaves two to choose from.

On foot, fast:

- [ ] Constable: a long charge, a stomp and a fan of bolts
- [ ] Bailiff: a chain that hauls you in for a stomp
- [ ] Runner: leaps to where you are heading *(suggested cut)*

Flying:

- [ ] Witness: a sniper beam with bolts between
- [ ] Surveyor: a fence that closes around you
- [ ] Informant: a weak beam that marks you for everyone else *(suggested cut)*

Slow and heavy:

- [ ] Magistrate: shells the spot where you will land
- [ ] Turnkey: slams, bolt rings and mortars from behind a shield *(suggested cut)*
- [ ] Locksmith: a ring of blasts that go off in turn *(suggested cut)*

### Everything else

- [ ] The Landlord as the final boss
- [ ] The Landlord talking to you during a run
- [ ] The rent and legal theme
- [ ] The five Space names: Loitering, Trespass, Breaking In, Resisting, Eviction
- [ ] The word "Agent"
- [ ] The word "Space"
- [ ] The word "Realm"
- [ ] Painted signs in the Spaces: The Beat, The Overlook, The Cells, The Long Yard, The Gatehouse, The Bench, The Front Door, The Landing, The Safe, and three Blocks

### One decision the trim forces

A run hands out about 16 to 23 upgrade choices, not counting the gun evolution. Ten upgrades with three levels each only hold 30. Every run would end up with more than half of everything, so builds would feel alike.

Pick one, or write your own. Fewer choices is the suggestion, because each one then matters more.

- [ ] Fewer choices per run. How many:
- [ ] More than ten upgrades. How many:
- [ ] Leave it and see how it plays

---

## Part 2: Fill

### 1. The world

Everything below leans on this, so it's worth doing first. A few sentences each.

- Who is the vagrant:
- What do they want:
- What is this place:
- Who runs it, and what do they want from the vagrant:
- Why does each run end up back at the start:
- What should it feel like, in three words:
- What is it definitely not:

### 2. Music

- Mood:
- Songs or artists to steer by:
- Tempo and length, if not the current 128 BPM and 90 seconds:
- One set of loops for the whole game, or one per Space or Agent:
- Files:

**Needs:** three loops that play together. The base always plays, including on the title screen, so it has to work alone. **Speed** fades in from 14 to 34 m/s. **Danger** fades in with nearby enemies, an Agent, later waves and low health.

**Limits**

- 48 kHz stereo WAV, all three exactly the same length, with reverb tails wrapped into the start.
- The two layers should not need each other. Either can play over the base without the other.
- Leave room at 1–4 kHz for attack warnings. The game also turns the two layers down when one sounds, but not the base.
- Current loudness, as a guide: base −16.5 LUFS, danger −20, speed −21.
- More than one set needs new playback code, so say so before you write much.

### 3. The vagrant

- In one sentence:
- Sketch, front:
- Sketch, back:
- What makes the outline recognisable in solid black:
- What moves when they run and swing:

**Limits**

- You see their back almost all the time, so the back matters most.
- About 1.85 m tall and human in proportion, or every animation has to be redone.
- Hands stay free for a gun and the grapple. The boots have thrusters.
- Loose cloth can move freely. The two scarf tails already do.
- In co-op, four of them need telling apart.

### 4. Palette and type

One colour per job. Hex codes, paint chips or a photo to sample all work.

- Danger (enemy attacks, and nothing else):
- Reward and weak spots:
- Protected (shields, and anything you can't hurt yet):
- Main text:
- Quiet text:
- Panels and dark shapes:
- The vagrant's own colour:
- Machines:

**Limits:** the first three have to be told apart at a glance, at speed, against every sky, and by colour-blind players.

- Font for headings:
- Font for reading:
- Lettering on signs, if there are any:
- Logo, drawn or typed:

**Limits:** any font needs a licence that allows shipping it in a game. The reading font has to stay clear at about 14 pixels and include numbers and `% + × · “ ”`. A hand-drawn logo works best as black on white, at least 2000 pixels wide.

### 5. Spaces

The rule of each one is built and stays unless you change it. The rest is open.

**Space 01**: teaches the hunt. Enemies come for anyone who stands still. A gold ring drops a bell that stuns.

- Name:
- What is this place:
- Landmark you can see from anywhere:
- Sky, light and time of day:

**Space 02**: a searchlight sweeps open ground, and being seen helps enemies aim. A gold ring turns the light on them.

- Name:
- What is this place:
- Landmark:
- Sky, light and time of day:

**Space 03**: goes down. Each of the first two waves opens the floor to the next level. A gold ring drops a safe on enemies.

- Name:
- What is this place:
- Landmark:
- Sky, light and time of day:

**Space 04**: walls rise and sink during the fight. A gold ring moves them at once.

- Name:
- What is this place:
- Landmark:
- Sky, light and time of day:

**Space 05**: only the final boss, who brings back the rules of the other four.

- Name:
- What is this place:
- Landmark:
- Sky, light and time of day:

### 6. Agents

**Needs:** at least one of each body type, so the fights feel different. **Limits:** names up to about 20 letters. Every attack needs a warning you can read and a way to dodge it. The weak spot has to be visible on the body. The portrait is small, so the outline does the work.

**Agent 01**

- Name:
- Body (on foot, flying or heavy):
- How it bullies you, in one sentence:
- What it does below half health:
- Sketch:

**Agent 02**

- Name:
- Body:
- How it bullies you:
- Below half health:
- Sketch:

**Agent 03**

- Name:
- Body:
- How it bullies you:
- Below half health:
- Sketch:

**Agent 04**

- Name:
- Body:
- How it bullies you:
- Below half health:
- Sketch:

**Agent 05**

- Name:
- Body:
- How it bullies you:
- Below half health:
- Sketch:

**Final boss**

- Name:
- Who are they to the vagrant:
- How they bully you, in one sentence:
- Sketch:
- What happens when you win:

The final fight has four stages, each adding one attack. The current body has two hands that attack on their own. A different body probably means new attacks.

### 7. Upgrades

Start with the moment, then the name. A moment is something you'd tell a friend about: what you did, and what the game did back.

**Limits:** names up to about 18 letters. Descriptions under about 130 characters, including what the top level adds. No plain "+10% damage". At least three should be rare, because Agents pay with rare ones.

**Upgrade 01**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 02**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 03**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 04**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 05**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 06**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 07**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 08**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 09**

- Moment:
- Name:
- What more levels add:
- Rare or common:

**Upgrade 10**

- Moment:
- Name:
- What more levels add:
- Rare or common:

### 8. Guns and evolutions

Each run uses one gun. The first Agent you beat offers its two evolutions, and you keep one. The effects are built, so these only need names, or a better idea.

**Gun 01**: automatic rifle

- Name:
- Slow, heavy shots that pierce everything in line:
- Fire rate climbs while you shoot on the move:

**Gun 02**: shotgun

- Name:
- One long-range slug instead of pellets:
- Two shells at once, and the kick throws you back in the air:

**Gun 03**: fires homing darts

- Name:
- Darts circle you while you hold fire, then strike together:
- Darts link enemies, so hurting one shocks the rest:

**Gun 04**: fires slow, exploding orbs

- Name:
- Orbs hang in place and drag enemies in before they burst:
- Every burst scatters four more:

### 9. Salvage

Small boosts that stack, taken instantly with no menu.

- Salvage 01, name and effect:
- Salvage 02, name and effect:
- Salvage 03, name and effect:
- Salvage 04, name and effect:

### 10. The voice

Skip this if nobody talks to you. A moment left blank stays silent.

- Who is talking:
- How they talk, in one sentence:
- How they change as you get closer to them:

**Limits:** up to about 60 characters, on one line. A line shows for 2 to 4 seconds and never during an attack warning. No line repeats within a run, so frequent moments need a few each.

- A run starts:
- A run starts, after a death:
- A wave is cleared:
- The third wave is cleared, and the Agent is next:
- You take salvage:
- You are close to death:
- An Agent gets angry:
- An Agent dies:
- Entering Space 02:
- Entering Space 03:
- Entering Space 04:
- Entering Space 05:
- The final boss loses a quarter of their health:
- You die:
- You win:

To record it yourself, send one dry mono WAV per line at 48 kHz. Recorded lines need a little new code, because the current voice is made of random syllables.

### 11. Small words

- Title on the results screen when you win (now "Notice refused"):
- Title when you lose (now "Evicted"):
- The meter that rewards fast, close fighting (now "Momentum"):
- The choice between two Agents (now "Contract"):
- The six difficulties, easiest first (now Standard, Overclock, Scorched Deck, Relentless, Crossfire, Vagrant Protocol):

### 12. Sound effects (later)

Your own recordings of these three would be heard the most. Dry mono WAV at 48 kHz. Several takes help, so repeats don't sound identical.

- Grapple: the hook catching, the line pulling tight, the release (now 0.7 to 0.9 seconds each):
- Kick off a wall or a machine (now 0.7 seconds):
- Kill confirmation (now 0.1 seconds, and it has to cut through everything):

### Anything else
