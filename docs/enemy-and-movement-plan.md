# Vagrant — Movement Streamlining & Enemy Roster Implementation Specification

> **Purpose:** Complete, handoff-ready engineering and design specification for implementing Vagrant's movement streamlining, three fresh movement-driven enemy archetypes (**Strider**, **Kestrel**, **Warden**), encounter coordination, Practice sandbox controls, and a 6-tier unlockable **Clearance** difficulty loop.
>
> **Update, December 22, 2026:** The Pursuer and drone that this plan keeps for the benchmark are gone. The benchmark now runs against the Full Triad, plates live in `combat/plate.gd`, and the Warden mortar takes a director token like its slam.

---

## 0. Design Guardrails & Engine Context

### Non-Negotiable Design Rules
1. **Simple, Readable Threats — No "Simon Says":** Every enemy has **one clear battlefield job** and **one primary threat** readable within 2 seconds at 30 m/s. Never gate survival behind a specific micro-tech (no enemy should require specifically a Roll-Cancel, Vault-Hop, or Swing Pump to beat).
2. **Emergent Challenge:** Complexity comes from how **2–3 simple enemies overlap** and force continuous 3D movement—not from individual enemies having 5-attack boss movesets.
3. **Optional Mastery Feeds Hover Fuel:** Advanced movement tech (**Timed Slingshot**, **Wall Skim**, **Dive-Slide**, **Swing Pumping**) remains optional skill expression that yields speed, cleaner angles, and `+12%` Hover recharge via [walker.gd](../godot/player/walker.gd#L797-L798).
4. **No Bullet-Sponge Scaling:** Higher Clearance Tiers (`Tier 0`–`Tier 5`) scale primarily through **windup/recovery timing, tracking angular velocity, squad composition, and one clear upgrade per enemy**—not inflated HP bars.

### Engine & Codebase Invariants
- **Engine:** Godot 4.8 (GDScript, Forward+, Jolt Physics), fixed **120 Hz** physics (`dt = 1.0 / 120.0`).
- **Determinism:** All enemy AI, hazard timers, and movement math MUST advance strictly inside `_physics_process` / `step_local(cmd, dt)` using fixed `dt`—never frame delta—to preserve replay determinism and future co-op authority.
- **Physics Collision Layers:**
  - Layer `1` (`bit 0`): Static world geometry, decks, walls, cover, arches, pylons.
  - Layer `2` (`bit 1`): Enemy solid bodies (`CharacterBody3D`, targeted by `Weapon` rays).
  - Layer `4` (`bit 2`): Enemy weak-spot cores (`Area3D`, targeted by `Weapon` rays with `collide_with_areas = true`).
  - Layer `8` (`bit 3`): Player `Walker` (`CharacterBody3D`).
- **Palette ([kit.gd](../godot/art/kit.gd)):**
  - Chassis: `Kit.INK`, `Kit.STEEL`, `Kit.PEARL`, `Kit.COPPER`
  - Armored Faces (`0.55×` base): `Kit.CYAN` (`#27f5fa`)
  - Weak Cores (`2.0×` base): `Kit.GOLD` (`#ffbd31`)
  - Telegraphs, Beams & Hazards: `Kit.CORAL` (`#ff4339`)
- **Player Baseline Stats ([walker.gd](../godot/player/walker.gd), [motion.gd](../godot/tuning/motion.gd), [weapon.gd](../godot/combat/weapon.gd)):**
  - Health: `100 HP`; post-hit invulnerability `protection`: `0.45 s` (scales down at Tier 4+).
  - Capsule: standing `1.85 m` (`radius = 0.4 m`), low/slide `1.10 m`.
  - Speeds: run `13.3 m/s`, sprint `19.95 m/s`, dash `33.75 m/s` (`0.17 s`), dash carry `28.5 m/s`, jump `14.73 m/s`, gravity `42.0 / 48.0 m/s²`.
  - Carbine: `9 rps`, `20` body / `11` armor / `40` core, `30` rounds, `1.5 s` reload, `320 m` range.
  - Shotgun: `0.72 s` cycle, `13` pellets × `17` dmg (`221` body / `442` core at `≤15 m`, linear/smoothstep falloff to `20%` at `≥32 m`), `6` shells.

---

## 1. Phase 0 — Movement Streamlining

Streamline two overlapping movement systems before building enemies so every input has **one clean mental model**:

| Input | Unified Role |
| --- | --- |
| **`Shift` (`Dodge`)** | **Booster Dash** — identical snappy directional burst on ground *and* in air |
| **`Ctrl` (`Slide`)** | **Down / Low** — Slide on ground, Dive in air, Swing Pump on taut grapple descent |
| **`Space` (`Jump`)** | **Up** — Jump, Wall Kick (with automatic Wall Skim), Mantle |
| **`Alt` (`Hover`)** | **Airborne Gunplay** — slow descent + boosted air steering |
| **`RMB` (`Hook`)** | **Grapple** — Swing, Pump (`Ctrl`), and Timed Slingshot release |

### 1.1 Unify Ground & Air Booster Dash (`Shift`)

#### [godot/tuning/motion.gd](../godot/tuning/motion.gd)
- Add `@export var ground_dash_cooldown := 0.85` next to `dash_duration`.

#### [godot/player/walker.gd](../godot/player/walker.gd)
1. **Remove Ground Roll & Roll-Cancel state:**
   - Remove `Mode.ROLL` from `enum Mode` → `enum Mode { GROUND, AIR, SLIDE, DASH, DIVE, MANTLE, HOVER }`.
   - Remove constants `ROLL_DURATION`, `ROLL_RECOVERY`, `ROLL_COMMIT`.
   - Remove fields `roll_started`, `roll_cancelled`, `rolling`, `roll_time`, `_roll_cooldown`, `_queue_slide`, `roll_direction`, and helper `_start_roll()`.
2. **Add Ground Dash state:**
   - Add `var ground_dash_cooldown := 0.0` (public read for HUD/diagnostics if desired) and `var dash_grounded := false` (tracks whether current dash started on the floor).
   - Reset both to `0.0` / `false` in `reset()`.
   - Tick `ground_dash_cooldown = maxf(0.0, ground_dash_cooldown - dt)` every physics step in `step()`.
3. **Triggering Dash in `step()`:**
   - Allow `request_dash` when:
     - **Airborne:** `cmd.dash_pressed and not grounded and not mantling and dash_ready` (consumes `dash_ready = false`, boosts along the swing arc when attached, otherwise cancels hook flight and allows upward `dash_climb` when looking up).
     - **Grounded:** `cmd.dash_pressed and grounded and not mantling and ground_dash_cooldown <= 0.000001 and can_stand()` (sets `ground_dash_cooldown = motion.ground_dash_cooldown`, sets `dash_grounded = true`, keeps `dash_climb = 0.0` so ground dashes always stay flat along the deck, does **not** consume air `dash_ready`).
   - **Physics during a Ground Dash (`mode == Mode.DASH` and `grounded`):**
     - On `dash_started`: compute `dash_direction` from `wish.normalized()` (or camera forward if neutral), set `dash_time = motion.dash_duration`, `entry = maxf(motion.dash_speed, _dash_carry(flat, dash_direction, motion))`, `_dash_excess = maxf(0.0, entry - maxf(dash_exit, carried))`, `flat = dash_direction * entry`. Do **not** add upward `velocity.y` lift while grounded (keep floor snap intact!).
     - While `dash_time > 0.0` on ground: bleed `_dash_excess` over `motion.dash_duration` using the exact same formula as air dash (lines 707–715 of `walker.gd`), keeping `floor_snap_length` active so slopes stay smooth.
     - **Seamless Dash → Slide:** If the player presses/holds `Ctrl` (`cmd.slide_pressed` or `cmd.slide_held`) during or at the end of a ground dash, transition `mode = Mode.SLIDE`, `set_low(true)`, set `dash_time = 0.0`, and **preserve the full current horizontal `velocity`** into `slide_velocity()`. No minimum commit time or special `roll_cancelled` flag needed!
     - **Seamless Dash → Jump:** If the player presses `Space` during a ground dash, apply normal `Jump.GROUND` (`velocity.y = maxf(velocity.y, motion.jump)`), carry horizontal speed, and allow `dash_time` to finish bleeding off in the air.
4. **Update `movement_label()` and `tech_triggered()`:**
   - Remove `Mode.ROLL` branch; show `"Dash"` for `Mode.DASH`.
   - `tech_triggered()` becomes: `return skim_gain > 0.0 or hook.timed_release or slide_gain > 0.0`.

### 1.2 Simplify Mantle (Remove Vault Hop & Vault Slide Buffering)

#### [godot/player/walker.gd](../godot/player/walker.gd)
1. Remove `enum Vault`, `const VAULT_GRACE`, `var vault`, `var _queued_vault`, `var pending_vault`, `var _vault_grace`, `_clear_vault()`, `_prepare_vault()`, and `_vault_exit()`.
2. In `advance_mantle(dt, slide_held)`:
   - When the climb reaches `_mantle_target`:
     - Compute clean exit horizontal velocity: `var exit_speed := maxf(MIN_MANTLE_SPEED, _mantle_velocity.length())` along `_mantle_direction` (clamped by `motion.dash_speed` if needed, never reducing existing speed).
     - Apply `velocity = _mantle_direction * exit_speed`, `apply_floor_snap()`.
     - If `is_on_floor()`: call `land()`. If `slide_held`: immediately call `_start_slide()` so holding `Ctrl` over a ledge flows effortlessly into a slide.
     - If the player taps `Space` on or after the landing tick, normal jump handles it with zero extra buffering rules.

### 1.3 Animation, Camera, Audio, HUD & Tool Cleanups for Phase 0

| File | Exact Changes |
| --- | --- |
| [godot/player/dash_pose.gd](../godot/player/dash_pose.gd) | Remove `ARC`, `KICK`, `TRAIL`, `ROLL_RELEASE`, `ground`, `curl`, `brace`, `recover`, `roll`, `_unfold`, `roll_leg()`. Always drive the `AIR` booster-dash lean/trail pose on `body.dash_started` (both ground and air). For ground dashes (`body.dash_grounded`), stop loading when `body.dash_time <= 0.0` (instead of immediately on `body.is_on_floor()`) and blend out smoothly over `AIR_RELEASE = 0.12 s` so the character leans forward cleanly through the ground boost without feet clipping. |
| [godot/player/slide_pose.gd](../godot/player/slide_pose.gd) | Remove `_from_roll`, `_from_vault`, `body.roll_started`, `body.roll_cancelled`, and `body.vault == Walker.Vault.SLIDE` branches. Trigger slide entry cleanly on `body.low and _load == 0.0`. |
| [godot/player/wanderer.gd](../godot/player/wanderer.gd) | Remove all `_dash.ground`, `_dash.roll`, `_dash.roll_leg(...)`, and `_vault_hand` / `pending_vault` posing blocks. Keep normal mantle hand brace (`_brace`), wall skim (`_skim_hand`), dive (`_dive`), and unified `_dash.weight > 0.0` pose. |
| [godot/player/chase_camera.gd](../godot/player/chase_camera.gd) | Remove `_roll_drop` and `_slide_from_roll` (lines 31–32, 54–55, 145–147, 188). Keep `_roll` (camera banking on swings/skims — unrelated to ground roll!). |
| [godot/practice.gd](../godot/practice.gd) | In `present_movement()`: remove `player.roll_started`, `player.roll_cancelled`, `player.vault` branches. Trigger booster SFX (`"boost"`) + cyan exhaust burst (`fx.burst(player.chest(), exhaust, Color("70edf6"), 12)`) on `player.dash_started` for both ground and air dashes. |
| [godot/ui/hud.gd](../godot/ui/hud.gd) | In `track_tech()`: remove `ROLL CANCEL`, `VAULT HOP`, `VAULT SLIDE` cases; keep `WALL SKIM`, `SLINGSHOT`, `DIVE SLIDE`. |
| [godot/ui/pause.gd](../godot/ui/pause.gd) | Line 177: change `"Dodge": "Roll / air dash"` → `"Dodge": "Dash"`. |
| [godot/tools/roll_check.gd](../godot/tools/roll_check.gd) | Replace/update to verify ground Booster Dash (`dash_started`, `dash_time`, distance traveled, flat `y`, cooldown gate, and smooth Dash→Slide transition). Update [momentum_check.gd](../godot/tools/momentum_check.gd) and [freestyle.gd](../godot/tools/freestyle.gd) so they no longer reference `roll_cancelled` or `vault`. |

---

## 2. Phase 1 — Core Combat Foundation

### 2.1 Polymorphic Hit-Zone Classification in [godot/combat/weapon.gd](../godot/combat/weapon.gd)
Currently `weapon.gd:281-286` hardcodes `Area3D → CORE` and `Target.Kind.PURSUER` front dot check → `ARMOR`.
1. Add a method on `Target` (and override/inherit in `Enemy`):
   ```gdscript
   func hit_zone(hit: Dictionary, _from: Vector3) -> int: # returns Weapon.Zone
       if hit.get("collider") is Area3D:
           return Weapon.Zone.CORE
       return Weapon.Zone.BODY
   ```
2. Update `weapon.gd:281-286` to delegate to the victim:
   ```gdscript
   if impact.victim:
       impact.zone = impact.victim.hit_zone(hit, eye) as Zone
   ```
3. In `weapon.gd:300-305`, allow `DifficultyProfile` multipliers to override `tune.weak_multiplier` and `tune.front_multiplier` (either by updating `tune` from the active `DifficultyProfile` on encounter start or passing active multipliers cleanly). Keeping `tune.weak_multiplier` and `tune.front_multiplier` synced to the active `DifficultyProfile` keeps `Weapon.record()` completely zero-friction!

### 2.2 Clearance Tier Resource — `godot/tuning/difficulty.gd`
Create `godot/tuning/difficulty.gd` (`extends Resource`, matching Vagrant's `preload`-style convention without `class_name`).

**Exact Tier Table (`Tier 0` through `Tier 5`):**

| Field | Tier 0 (Standard) | Tier 1 (Overclock) | Tier 2 (Scorched Deck) | Tier 3 (Relentless) | Tier 4 (Crossfire) | Tier 5 (Vagrant Protocol) |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| `tier` | `0` | `1` | `2` | `3` | `4` | `5` |
| `title` | `"Standard"` | `"Overclock"` | `"Scorched Deck"` | `"Relentless"` | `"Crossfire"` | `"Vagrant Protocol"` |
| `hp_scale` | `1.00` | `1.03` | `1.06` | `1.09` | `1.12` | `1.15` |
| `move_scale` | `1.00` | `1.05` | `1.09` | `1.25` | `1.35` | `1.44` |
| `bolt_scale` | `1.00` | `1.00` | `1.00` | `1.15` | `1.25` | `1.35` |
| `damage_scale` | `1.00` | `1.00` | `1.00` | `1.05` | `1.20` | `1.25` |
| `windup_scale` | `1.00` | `0.88` | `0.85` | `0.82` | `0.78` | `0.75` |
| `recovery_scale` | `1.00` | `0.88` | `0.85` | `0.82` | `0.78` | `0.75` |
| `cooldown_scale` | `1.00` | `0.90` | `0.86` | `0.82` | `0.78` | `0.75` |
| `armor_multiplier` | `0.55` | `0.55` | `0.55` | `0.40` | `0.40` | `0.40` |
| `weak_multiplier` | `2.00` | `2.00` | `2.00` | `2.25` | `2.25` | `2.25` |
| `player_protection` | `0.45` | `0.45` | `0.45` | `0.45` | `0.32` | `0.30` |
| `kestrel_turn_deg` | `42.0` | `48.0` | `55.0` | `58.0` | `62.0` | `65.0` |
| `kestrel_double_shot` | `false` | `false` | `false` | `false` | `true` | `true` |
| `warden_lingering_ring` | `false` | `false` | `true` | `true` | `true` | `true` |
| `strider_cover_leap` | `false` | `false` | `false` | `true` | `true` | `true` |
| `punishes_retreat` | `false` | `false` | `false` | `true` | `true` | `true` |
| `director_stagger` | `0.60` | `0.50` | `0.45` | `0.40` | `0.35` | `0.30` |

Provide a static factory `static func for_tier(level: int) -> Resource` returning a configured `DifficultyProfile` instance.

### 2.3 Shared Enemy Base — `godot/combat/enemy.gd`
Make `godot/combat/enemy.gd` extend `Target` (from [target.gd](../godot/combat/target.gd)) so `Weapon.trace()`, `Weapon.apply_damage()`, `hud.gd`, and `practice.gd`'s `targets: Array[Target]` continue working with zero type friction.

**Recommended inheritance (lowest risk, cleanest fit):**
- Keep `Target` in `target.gd` as the common combatant base (`entity_id`, `hp`, `maximum`, `home`, `awake`, `damage()`, `present_hit()`, `hit_zone()`, `closest()`, `stand_down()`, `reset()`, `tick()`, signals `defeated`, `incoming`).
- Keep `Kind.PLATE`, `Kind.DRONE`, `Kind.PURSUER` intact in `target.gd` so the firing range and `benchmark_runway` stay 100% functional without breaking `tools/benchmark.gd` or `tools/range_check.gd`.
- Extend `Target` with `godot/combat/enemy.gd` adding:
  - `var archetype: String` (`"STRIDER"`, `"KESTREL"`, `"WARDEN"`)
  - `var base_hp: int`
  - `var difficulty: DifficultyProfile`
  - `var director: EncounterDirector`
  - `var hazards: Hazards`
  - `var arena_bounds: AABB` (combat deck extents so enemies stay cleanly inside any arena—not hardcoded to `course.gd` constants!)
  - `var marker_height := 3.2` (vertical offset for HUD chevron)
  - `var threat_label := ""` (empty when neutral, or short crisp cue like `"LUNGE"`, `"LOCK"`, `"WAVE"`, `"FLANK"` when telegraphing/recovering)
  - `var threat_urgent := false` (renders Coral when attacking, Gold when recovering/neutral)
  - `var _flash_parts: Array[MeshInstance3D]` and `var _core_parts: Array[MeshInstance3D]` (clean hit-flash across procedural prototype meshes *and* future `.glb` meshes)
  - `func scaled_damage(base: int) -> int`: `return roundi(base * difficulty.damage_scale)`
  - `func apply_difficulty(profile: DifficultyProfile) -> void`: updates `maximum = roundi(base_hp * profile.hp_scale)`, stores `difficulty = profile`.
  - `func pick_target(players: Array[Walker]) -> Walker`: asks `director` (if present) for balanced co-op targeting, falling back to `closest(players)`.
  - `func cover_line_clear(from: Vector3, to: Vector3) -> bool`: `Kit.ray(get_world_3d().direct_space_state, from, to, 1).is_empty()`.
  - `func update_flash(dt: float) -> void`: handles `_flash` timer cleanup identically for all 3 archetypes.

### 2.4 Shared Hazards System — `godot/combat/hazards.gd`
Create a pooled `Node3D` (`godot/combat/hazards.gd`) owned by `practice.gd` alongside `projectiles: Volley`, emitting `signal incoming(victim: Walker, amount: int)`.

Must pool and tick at 120 Hz:

1. **Shockwave Ring (`Shockwave`):**
   - Fields: `origin: Vector3`, `radius: float`, `max_radius: float`, `speed: float`, `thickness: float`, `height: float`, `damage: int`, `active: bool`, `hit_ids: Dictionary[int, bool]` (each player can only be hit once per expanding wave!).
   - Visual: Procedural ring mesh (24-segment emissive `Kit.CORAL` ribbon/torus strip sitting `0.08–0.45 m` above deck, scaled dynamically by `radius`).
   - Collision check per `Walker` each tick:
     - Let `horiz := Vector2(player.position.x - origin.x, player.position.z - origin.z).length()`.
     - Let `dy := player.position.y - origin.y`.
     - Hit if `absf(horiz - radius) <= thickness * 0.5 + 0.4` (player capsule radius `0.4`) **AND** `dy >= -0.5 and dy <= height` (default `height = 1.15 m`).
     - Notice: A normal jump (`jump = 14.73`, apex `~2.58 m`), Wall Kick, Grapple, Hover, or standing on `≥1.4 m` cover clears `1.15 m` cleanly!
2. **Lingering Floor Hazard Ring (`FloorBurn` — Tier 2+ Warden upgrade):**
   - Fields: `origin: Vector3`, `inner_radius: float`, `outer_radius: float`, `height: float` (`0.65 m`), `ttl: float` (`3.0 s`), `damage: int` (`14`), `active: bool`.
   - Visual: Flat glowing `Kit.CORAL` segmented ground band pulsing with alpha fadeout over the last `0.5 s`.
   - Collision check per `Walker`: hit if `horiz >= inner_radius - 0.35 and horiz <= outer_radius + 0.35 and dy >= -0.4 and dy <= height`. Player's `protection` i-frames (`0.45 s` / `0.32 s`) naturally govern tick cadence—no extra per-player dot timer needed!
3. **Rail Beam Flash (`Beam` — Kestrel shot VFX):**
   - Short-lived (`0.22 s`) thick `Kit.CORAL` outer rod + `Kit.WHITE` inner core spanning `from → to`, fading width/alpha to zero.
4. **Mortar Shell (`Mortar` — Warden anti-camp lob):**
   - Ballistic arc (`gravity = 24.0 m/s²`) from Warden's top launcher toward predicted landing spot, with a visible glowing `Kit.CORAL` **landing target ring** on the deck during flight so the player reads where it will land!
   - On impact (`position.y <= target_y` or raycast hit on layer `1`): explodes (`radius = 4.2 m`, `damage = 18`), plays `"blast"` spatial audio + Coral chip burst.
5. **`clear()` method:** Immediately hides and deactivates all pooled shockwaves, burns, beams, and mortars (called on combat exit, target reset, and run reset).

---

## 3. Phase 2 — Enemy 1: `STRIDER` (`godot/combat/enemies/strider.gd`)

### Role & Readability
- **Job:** Fast ground rusher that flushes the player out of cover and punishes standing still or straight-line strafing.
- **Core Loop:** Sprint around cover → close to `≤16 m` → plant with glowing Coral predictive vector line → fast lunge slash → brief skid recovery → repeat.

### Geometry, Hitboxes & Visuals (Prototype Phase)
- **Collision Body (Layer `2`):** Tall lean torso box `Vector3(1.15, 2.50, 0.95)` centered at `y = 1.35` (overall visual height `~2.9 m`).
- **Weak Core (Layer `4` `Area3D`):** Recessed glowing `Kit.GOLD` diamond/block on upper chest AND mirrored on upper back (`Vector3(0.72, 0.72, 1.08)` centered at `y = 1.85`) so both frontal discipline shots and flank punishes reward good aim cleanly (`2.0×`).
- **Armor:** None (`1.0×` body everywhere, `2.0×` Gold core) — keeps Strider crisp and responsive to fight at high speed.
- **Procedural Prototype Silhouette (`Kit.box`):**
  - Forward-leaning angular torso (`Kit.INK` + `Kit.STEEL`), two swept blade-arms (`Kit.PEARL` with `Kit.CORAL` glowing edges that flare bright during `WINDUP`/`LUNGE`), twin reverse-joint stride legs (`Kit.STEEL` animated with procedural stride oscillation), glowing `Kit.GOLD` chest/back reactor core.

### Stats & State Machine (`120 Hz`)
- **Base HP:** `750` (scaled by `difficulty.hp_scale`).
- **States:** `CHASE`, `LEAP` *(Tier 3+ only)*, `WINDUP`, `LUNGE`, `RECOVER`.

| State | Exact Behavior & Parameters |
| --- | --- |
| **`CHASE`** | Moves at `14.5 m/s` (scaled slightly up to `16.5 m/s` by `1.0 / difficulty.windup_scale` capped at `1.15×`). Navigates around `obstacles` using `chase_point()` (copied/shared from `target.gd` with tighter clearance `+0.85 m` for Strider's slim frame). Keeps within `arena_bounds`. <br>**Trigger `WINDUP`:** when `cooldown <= 0`, `is_on_floor()`, horizontal distance `< 16.0 m`, vertical diff `absf(player.y - position.y) < 3.5 m`, line-of-sight clear, and `director.request_token(self, "STRIDER_LUNGE")` succeeds. <br>**Trigger `LEAP` (Tier 3+ `strider_cover_leap`):** when `is_on_floor()`, player is elevated `1.5–5.5 m` above Strider (e.g. standing on cover) within `18 m` horizontally, and `leap_cooldown <= 0` (`4.0 s`): computes a ballistic jump (`velocity.y = 14.5`, horizontal velocity toward player's cover perch capped at `15 m/s`) with a crisp `"jump"`/`"servo"` cue. |
| **`WINDUP`** | Duration: `0.65 * difficulty.windup_scale` (min `0.48 s`). Stops moving, crouches torso `0.80×` height. <br>**Predictive Lead Aim:** During the **first 65%** of windup, updates `lunge_dir` toward `predicted_pos = player.position + flat_player_vel * lead_t`, where `lead_t = clampf(dist / 36.0, 0.10, 0.42)`. During the **final 35%** of windup, `lunge_dir` **locks completely** (so any Dash, Slide turn, Wall Kick, or Grapple breaks it reliably!). <br>**Telegraph:** Draws pulsing `Kit.CORAL` ground vector rod along `lunge_dir * lunge_dist` (`lunge_dist = clampf(dist + 5.0, 8.0, 19.0)`, clamped inside `arena_bounds` and before walls), sets `threat_label = "LUNGE"`, `threat_urgent = true`, plays `"lock"` spatial audio (`pitch = 1.18`). |
| **`LUNGE`** | Speed: `36.0 m/s` along locked `lunge_dir` for `lunge_dist / 36.0` seconds (or until wall impact). Hides telegraph rod, flares blade edges bright Coral, plays `"dash"` spatial audio (`pitch = 1.15`). <br>**Hitbox:** Each tick while not yet tagged, checks if any `Walker` is within horizontal distance `< 1.75 m` and `absf(victim.chest().y - (position.y + 1.35)) < 1.55 m`. On hit: emits `incoming(victim, scaled_damage(25))` and marks `_tagged = true`. |
| **`RECOVER`** | Duration: `0.95 * difficulty.recovery_scale`. Slides to a halt (`velocity` damped rapidly), exposes glowing core, sets `threat_label = ""`, `threat_urgent = false`. When timer expires → `CHASE`, `cooldown = 1.45 * difficulty.cooldown_scale`. |

---

## 4. Phase 3 — Enemy 2: `KESTREL` (`godot/combat/enemies/kestrel.gd`)

### Role & Readability
- **Job:** High-altitude sniper that paints a bright Coral laser sight on you, punishing straight-line ground movement and lazy Hovering.
- **Core Loop:** Orbit high (`12–22 m`) → pick a clean vantage point → paint Coral tracking laser with rising audio pitch → fire fast high-damage beam → reposition to a new quadrant.

### Geometry, Hitboxes & Visuals (Prototype Phase)
- **Collision Body (Layer `2`):** Horizontal wing/fuselage box `Vector3(3.20, 0.95, 1.90)` centered at origin.
- **Weak Core (Layer `4` `Area3D`):** Prominent glowing `Kit.GOLD` central reactor core `Vector3(1.10, 1.05, 1.10)` visible from below, sides, and above (`2.0×`).
- **Armor:** None (`1.0×` wings/hull, `2.0×` central Gold core) — Kestrel's defense is **altitude and mobility**, not finicky directional armor!
- **Procedural Prototype Silhouette (`Kit.box`):**
  - Sleek swept delta wings (`Kit.PEARL` + `Kit.INK` tips), underslung gimbaled eye housing (`Kit.STEEL` + `Kit.CORAL` lens), large central `Kit.GOLD` reactor core, banking smoothly into turns (`rotation.z` proportional to lateral velocity).

### Stats & State Machine (`120 Hz`)
- **Base HP:** `550` (scaled by `difficulty.hp_scale`).
- **Flight Envelope:** Operates within `arena_bounds` inset by `6.0 m` on X/Z, altitude `y` in `[12.0, 22.0]` (relative to deck `y = 0`). Uses simple steering + world-geometry raycast repulsion (layer `1`, `4.0 m` feelers) so it smoothly clears arches and pylons.
- **States:** `REPOSITION`, `LOCK`, `FIRE`, `FOLLOWUP` *(Tier 4+ only)*, `COOLDOWN`.

| State | Exact Behavior & Parameters |
| --- | --- |
| **`REPOSITION`** | Picks a target vantage point in a different quadrant from current position (distance `18–34 m` from target player, altitude `13–21 m`, verified line-of-sight to player if possible). Flies smoothly at `14.0 m/s` (acceleration `22.0 m/s²`), banking wings into velocity. <br>**Trigger `LOCK`:** when `cooldown <= 0`, within `4.0 m` of vantage (or `reposition_timer >= 2.2 s`), line-of-sight to `victim.chest()` is clear, and `director.request_token(self, "KESTREL_LOCK")` succeeds. |
| **`LOCK`** | Duration: `1.15 * difficulty.windup_scale` (min `0.85 s`). Hovers slowly with slight strafe drift (`2.5 m/s`). <br>**Exact Angular-Rate-Capped Tracking Math (Deterministic 120 Hz):**<br>1. On entering `LOCK`, initialize `beam_dir = global_position.direction_to(victim.chest())`.<br>2. Each tick, compute `desired = global_position.direction_to(victim.chest())`.<br>3. Compute `max_step = deg_to_rad(difficulty.kestrel_turn_deg) * dt`.<br>4. Let `angle = beam_dir.angle_to(desired)`. If `angle > 0.0001`, rotate `beam_dir` toward `desired` by `minf(angle, max_step)` around `beam_dir.cross(desired).normalized()`.<br>5. **Final `0.15 s` Lock-Freeze:** During the last `0.15 s` before firing, freeze `beam_dir` (and flash the laser bright white-coral) so a last-instant lateral Booster Dash cleanly evades!<br>**Line-of-Sight & Cover:** Raycast `global_position → global_position + beam_dir * 120.0` against layer `1` (cover) to clip the visible telegraph laser against cover/pylons. If cover blocks the player for `>0.45 s` continuously, abort lock early and transition to `REPOSITION` to flank! <br>**Telegraph:** Thin `Kit.CORAL` rod (`width` narrows from `0.14 → 0.05` as fire approaches, intensity rises), sets `threat_label = "LOCK"`, `threat_urgent = true`, plays rising-pitch lock cue. |
| **`FIRE`** | Fires hitscan beam along `beam_dir` up to `120.0 m`:<br>1. Raycast against `1 | 8` (cover + player), plus a small forgiveness cylinder check (`radius = 0.28 m` around the beam segment up to the first layer `1` cover hit) so near-misses feel crisp and consistent.<br>2. If player hit: emit `incoming(victim, scaled_damage(30))`.<br>3. Spawn bright `hazards.spawn_beam(muzzle, end_point)` flash + `"shot"`/`"blast"` spatial audio.<br>**Tier 4+ (`kestrel_double_shot`):** Transitions to `FOLLOWUP` (`0.32 s` of tracking at the normal turn rate, then `0.30 s` of fixed aim with a bright laser before the second `22 dmg` beam) before entering `COOLDOWN`. Otherwise transitions directly to `COOLDOWN`. |
| **`COOLDOWN`** | Duration: `1.85 * difficulty.cooldown_scale`. Clears `threat_label`, resets `threat_urgent = false`. Immediately picks a new vantage quadrant (also triggers early reposition if player closes within `9.0 m` or deals `>180 dmg` in `1.0 s`). |

---

## 5. Phase 4 — Enemy 3: `WARDEN` (`godot/combat/enemies/warden.gd`)

### Role & Readability
- **Job:** Slow, heavily armored front-line anchor that slams Coral shockwaves across the floor, pushing the player into the air and rewarding flanking / overhead attacks on its Gold back/top core.
- **Core Loop:** Advance steadily facing player → plant heavy shield → slam expanding Coral shockwave across deck → recover briefly → lob anti-camp mortar if player stays far away.

### Geometry, Hitboxes & Visuals (Prototype Phase)
- **Collision Body (Layer `2`):** Broad armored torso `Vector3(2.50, 3.10, 1.65)` centered at `y = 1.65` (overall visual height `~3.6 m`).
- **Weak Core (Layer `4` `Area3D`):** Large glowing `Kit.GOLD` reactor mounted on the **upper back & top crown**:
  - Back core box: `Vector3(1.30, 1.25, 0.55)` at local `Vector3(0, 2.05, 0.95)` (local `+Z` is rear; local `-Z` is front, matching `target.gd`!).
  - Top crown cap: `Vector3(1.35, 0.50, 1.20)` at local `Vector3(0, 3.30, 0.20)` so hovering or grappling overhead gives a clean `2.0×` Gold target!
- **Directional Front Armor (`hit_zone()` override):**
  - If `hit.collider is Area3D` → `Weapon.Zone.CORE` (`2.0×` / `2.25×` at Tier 3+).
  - Else if `hit.normal.dot(-global_basis.z) > 0.65` → `Weapon.Zone.ARMOR` (`0.55×` / `0.40×` at Tier 3+, Cyan hitmarker + sparks).
  - Else (sides and unshielded rear hull) → `Weapon.Zone.BODY` (`1.0×`).
- **Procedural Prototype Silhouette (`Kit.box`):**
  - Wide angled `Kit.CYAN`-trimmed ceramic front shield plates (`Kit.PEARL` + `Kit.CYAN` bevel strips), heavy `Kit.INK` chassis, thick hydraulic legs (`Kit.STEEL`), oversized glowing `Kit.GOLD` reactor core visible from behind and above, dorsal mortar tube.

### Stats & State Machine (`120 Hz`)
- **Base HP:** `1,300` (scaled by `difficulty.hp_scale`).
- **Turn Rate Limit:** Unlike Strider, Warden turns its facing at a capped `2.1 rad/s` (`~120°/s`) during `ADVANCE`, and **locks rotation completely** during `SLAM_WINDUP` and `SLAM_RECOVER`—so grappling past or dashing behind it genuinely earns clean flanking windows on its Gold core!
- **States:** `ADVANCE`, `SLAM_WINDUP`, `SLAM_RECOVER`, `MORTAR_WINDUP`, `MORTAR_RECOVER`.

| State | Exact Behavior & Parameters |
| --- | --- |
| **`ADVANCE`** | Walks slowly (`5.6 m/s`) toward player using `chase_point()` around `obstacles` (clearance `+1.65 m`), staying inside `arena_bounds`. Tracks `far_timer`: increments when horizontal distance to player `> 26.0 m`, decays at `2×` when closer. <br>**Trigger `SLAM_WINDUP`:** when `slam_cooldown <= 0`, `is_on_floor()`, horizontal distance `<= 22.0 m`, and `director.request_token(self, "WARDEN_SLAM")` succeeds. <br>**Trigger `MORTAR_WINDUP`:** when `far_timer >= 3.2 s` and `mortar_cooldown <= 0` and `is_on_floor()`. |
| **`SLAM_WINDUP`** | Duration: `0.90 * difficulty.windup_scale` (min `0.68 s`). Locks facing, crouches torso `0.82×`, raises arms, gathers glowing `Kit.CORAL` charge ring at its feet (`radius` shrinking `4.0 → 1.4 m`). Sets `threat_label = "WAVE"`, `threat_urgent = true`, plays low bass `"lock"` spatial audio (`pitch = 0.72`). <br>**On expiry:** Slams deck (`"stomp"` + `"blast"` spatial audio), spawns `hazards.spawn_shockwave(origin = position, max_radius = 24.0, speed = 19.0 / difficulty.windup_scale, thickness = 1.4, height = 1.15, damage = scaled_damage(22))`. <br>**Tier 2+ (`warden_lingering_ring`):** Also spawns a `FloorBurn` ring (`inner_radius = 3.5`, `outer_radius = 11.5`, `ttl = 3.0 s`, `damage = scaled_damage(14)`) centered on Warden's slam point so staying grounded right next to it is dangerous—forcing aerial swings, wall kicks, or cover perches! Transitions to `SLAM_RECOVER`. |
| **`SLAM_RECOVER`** | Duration: `1.20 * difficulty.recovery_scale`. Facing stays locked for the first `65%` of recovery so players who jumped/swung over the wave get a juicy Gold core punish window (`threat_label = "FLANK"`, `threat_urgent = false`). Returns to `ADVANCE` with `slam_cooldown = 3.0 * difficulty.cooldown_scale`. |
| **`MORTAR_WINDUP`** | Duration: `0.75 * difficulty.windup_scale`. Aims dorsal tube upward, plays `"volley"` spatial audio (`pitch = 0.75`), launches `1` mortar shell (`2` staggered shells at Tier 4+) via `hazards.spawn_mortar(origin = position + Vector3.UP * 3.4, target = predicted_floor_pos, flight_time = 1.35, radius = 4.2, damage = scaled_damage(18))`. Resets `far_timer = 0.0`, transitions to `MORTAR_RECOVER` (`0.70 s`, `mortar_cooldown = 4.5 * difficulty.cooldown_scale`). |

---

## 6. Phase 5 — Encounter Director, Practice Sandbox, Arena & HUD

### 6.1 Encounter Director — `godot/combat/director.gd`
Lightweight `RefCounted` class owned by `practice.gd`:
- **Token Staggering:** Tracks `_last_attack_time: float` and active tokens. `request_token(enemy, kind) -> bool` returns `false` if elapsed time since the previous enemy started a telegraphed attack is `< difficulty.director_stagger` (`0.60 s` at Tier 0 → `0.30 s` at Tier 5) OR if `>= 2` enemies are already simultaneously in `WINDUP`/`LOCK`.
- **Co-op Target Balancing:** `pick_target(enemy, players) -> Walker` counts how many active enemies currently target each live `Walker` and adds a small distance penalty (`+10.0 m` per existing attacker) so 2–4 co-op players naturally share aggro instead of all enemies piling on one player.
- **`reset()`:** Clears attack timestamps and active token map.

### 6.2 Combat Deck Arena Polish — [godot/course.gd](../godot/course.gd)
In `course.gd`:
- Mirror `kick_wall()` (`combat_offset + Vector3(11.25, 3, -86)`) with a matching west-flank kick wall at `combat_offset + Vector3(-11.25, 3, -102)` (shifted in Z so the arena stays asymmetric and open) so players have continuous wall-kick lanes on *both* flanks when Warden denies the floor.
- Expose `func combat_arena_bounds() -> AABB` returning the exact combat deck AABB (`center = combat_offset + Vector3(0, 0, ARENA_FRONT - ARENA_DEPTH * 0.5)`, `size = Vector3(ARENA_WIDTH, 32.0, ARENA_DEPTH)`) so `Strider`, `Kestrel`, and `Warden` read bounds cleanly from `course` with zero magic numbers.

### 6.3 Practice Sandbox & Encounter Selector — [godot/practice.gd](../godot/practice.gd) & [godot/ui/pause.gd](../godot/ui/pause.gd)
1. **Encounter Presets (`enum Encounter` in `pause.gd`):**
   - `0`: **`Full Triad`** (`1 Strider + 1 Kestrel + 1 Warden`) — *Default on Free Practice!*
   - `1`: **`Strider (Solo)`** (`1 Strider`)
   - `2`: **`Kestrel (Solo)`** (`1 Kestrel`)
   - `3`: **`Warden (Solo)`** (`1 Warden`)
   - `4`: **`Crossfire Squad`** (`1 Strider + 2 Kestrels + 1 Warden` — high-intensity test!)
2. **Clearance Tier Selector in `pause.gd`:**
   - Replace the old `Pursuer HP` and `Drone HP` sliders in the Free Practice tab with:
     - `Encounter` dropdown (`Full Triad`, `Strider (Solo)`, `Kestrel (Solo)`, `Warden (Solo)`, `Crossfire Squad`).
     - `Clearance Tier` dropdown (`Tier 0 · Standard` through `Tier 5 · Vagrant Protocol`).
   - Persist `practice_encounter` and `practice_tier` in `OPTIONS` (`user://practice.cfg`).
3. **Spawning & Lifecycle in `practice.gd`:**
   - If `course.benchmark_runway` is `true`: spawn legacy `drone` + `pursuer` exactly as before so `tools/benchmark.gd` stays 100% untouched and comparable!
   - Otherwise (normal Free Practice): spawn active enemies via `rebuild_encounter()` into `var enemies: Array[Enemy] = []` (and register them in `targets` so `Weapon` traces hit them automatically!):
     - Spawn positions relative to `course.combat_offset`:
       - `Strider`: `Vector3(-10, 0.01, -86)`
       - `Warden`: `Vector3(8, 0.01, -98)`
       - `Kestrel 1`: `Vector3(0, 16.0, -108)`
       - `Kestrel 2` *(Crossfire)*: `Vector3(-18, 18.0, -80)`
   - Sync `tune.front_multiplier = active_difficulty.armor_multiplier` and `tune.weak_multiplier = active_difficulty.weak_multiplier`, and apply `active_difficulty.player_protection` inside `Walker.take_damage(amount, protection_duration)`.
   - On `instant_respawn`: if **all** enemies in the current encounter reach `hp == 0`, wait a crisp `1.2 s` celebration beat (or immediate when `instant_respawn` is checked), then reset the encounter cleanly.
   - Leaving the combat deck (`_combat_active` becomes `false`): calls `hazards.clear()`, `director.reset()`, and `enemy.stand_down()` on every active enemy.

### 6.4 Multi-Enemy HUD — [godot/ui/hud.gd](../godot/ui/hud.gd)
Replace single `pursuer` tracking (`hud.pursuer`) with `var enemies: Array[Target] = []` (keeping `pursuer` fallback for `benchmark_runway`):
- In `_draw()` when `combat_active`: iterate over visible living enemies in `enemies` and draw `mark_enemy(enemy)`:
  - Projects `enemy.position + Vector3.UP * enemy.marker_height` to screen (clamped to viewport edges with a directional arrow when off-screen—crucial when **Kestrel** locks onto you from above/behind!).
  - Color: `DANGER` (`Coral`) when `enemy.threat_urgent` (e.g. `LOCK`, `LUNGE`, `WAVE`), `Kit.GOLD` otherwise.
  - Compact HP bar (`44 × 4 px`) directly above the chevron when damaged (`hp < maximum`) and on-screen.
  - Short crisp `warning_text()` (`LOCK`, `LUNGE`, `WAVE`, `FLANK`) only when `enemy.threat_label != ""` (avoiding HUD clutter!).
- Keep the existing reticle focus HP bar (`weapon.focus`) working automatically for all 3 enemies since they extend `Target`.

---

## 7. Phase 6 — Progression Persistence, Run Loop Hooks & Art/Audio Polish

### 7.1 Progression Save — `godot/tuning/progression.gd`
Create `godot/tuning/progression.gd` persisting to `user://progression-v1.dat` (matching `traversal-v1.dat` binary/JSON `ConfigFile` pattern):
- **Stored Data:**
  - `highest_unlocked_tier: int` (`0` initially, max `5`)
  - `selected_tier: int` (`0..highest_unlocked_tier`)
  - `tier_stats: Dictionary` keyed by tier `0..5`:
    - `clears: int`
    - `best_time: float`
    - `best_rank: String` (`"S"`, `"A"`, `"B"`, `"C"`, or `""`)
    - `lowest_damage_taken: int`
- **Public API (ready for the Loitering Space and full runs in the [roadmap](../ROADMAP.md)):**
  - `load_data()` / `save_data()`
  - `record_run_clear(tier: int, elapsed: float, damage_taken: int, core_ratio: float, tech_chains: int) -> Dictionary`: computes `rank` (`S/A/B/C`), updates `tier_stats[tier]`, and if `tier == highest_unlocked_tier and tier < 5`, unlocks `highest_unlocked_tier = tier + 1` and returns `{unlocked_next: true, rank: ...}`.
  - Note: In **Free Practice**, all 6 tiers remain selectable in the Pause menu for practice/testing without affecting campaign unlock state.

### 7.2 Audio & Visual Polish Plan
- **Audio (`godot/combat/sound.gd` + procedural `.wav` bank):**
  - Phase 2–5 can immediately ship using pitch-shifted existing clips (`lock`, `dash`, `stomp`, `blast`, `volley`, `servo`, `armor`, `breakup`) so audio telegraphing works on Day 1.
  - Phase 6 adds dedicated distinct clips in `art/` → `godot/audio/`:
    - `strider_lock.wav` (metallic blade chime)
    - `kestrel_lock.wav` (clean rising harmonic sniper lock tone)
    - `kestrel_beam.wav` (crisp high-energy rail crack)
    - `warden_slam.wav` (sub-bass seismic impact + shockwave hum)
- **Visual Meshes (`art/build_targets.py` or `art/build_enemies.py`):**
  - Phase 2–5 builds distinct, readable procedural silhouettes with `Kit.box` so gameplay feel and hitboxes can be tuned immediately.
  - Phase 6 authors dedicated Blender Python scripts matching `art/surfaces.py` finishes (`slate`, `ink`, `shell`, `plate`, `amber`, `heart`, `warning`) exporting `godot/art/strider.glb`, `kestrel.glb`, and `warden.glb` with clean bone rigs (Strider blades/legs, Kestrel wings/gimbal, Warden shield arms/mortar).

---

## 8. Implementation Order & Verification Checklist

Execute strictly in phase order, verifying each phase before moving to the next:

```mermaid
flowchart TD
    P0["Phase 0: Movement Cleanup (Shift Dash + Simple Mantle)"]
    P1["Phase 1: Combat Base (weapon hit_zone, enemy.gd, hazards.gd, difficulty.gd)"]
    P2["Phase 2: STRIDER (Chase, Predictive Lunge, Tier 3 Cover Leap)"]
    P3["Phase 3: KESTREL (3D Orbit, Angular-Capped Coral Laser, Tier 4 Double Shot)"]
    P4["Phase 4: WARDEN (Front Shield, Top/Back Core, Shockwave, Tier 2 Burn Ring, Mortar)"]
    P5["Phase 5: Director, West Kick Wall, Practice Encounter/Tier UI, Multi-Enemy HUD"]
    P6["Phase 6: Progression Save (progression.gd) + Blender Meshes & Dedicated Audio"]

    P0 --> P1
    P1 --> P2
    P1 --> P3
    P1 --> P4
    P2 --> P5
    P3 --> P5
    P4 --> P5
    P5 --> P6
```

### Concrete Acceptance Criteria Per Phase
- **Phase 0:**
  - Pressing `Shift` on flat ground triggers a `0.17 s` / `33.75 m/s` flat Booster Dash with cyan exhaust + `"boost"` sound, enters `0.85 s` cooldown, and does not invert the character or trigger a `0.60 s` roll lock.
  - Pressing `Ctrl` during or immediately after a ground dash smoothly enters Slide carrying horizontal momentum.
  - Mantling over any step/cover smoothly exits with `>= 10.0 m/s` forward speed without requiring a second timed `Space`/`Ctrl` press; holding `Ctrl` transitions directly into Slide.
  - Zero remaining references to `Mode.ROLL`, `roll_cancelled`, or `Vault.HOP`/`Vault.SLIDE` across `godot/`.
- **Phase 1:**
  - `Weapon.trace()` resolves `CORE`, `ARMOR`, and `BODY` strictly via `victim.hit_zone(hit, eye)`.
  - `benchmark_runway` still boots and runs with legacy `Pursuer` + `Drone`, and Firing Range `Plate` targets remain unaffected.
  - `DifficultyProfile.for_tier(0..5)` returns all exact parameters from Section 2.2.
- **Phase 2 (`STRIDER`):**
  - Chases smoothly around cover blocks, telegraphs predictive lunge (`lunge_dir` locks during final 35% of windup), deals `25` dmg (scaled) on hit, and whiffs cleanly when the player dashes/slides/jumps laterally.
  - Gold chest/back core registers `2.0×` (or `2.25×` at Tier 3+); body registers `1.0×`.
  - At Tier 3+, leaps onto raised cover when player camps elevated blocks.
- **Phase 3 (`KESTREL`):**
  - Orbits cleanly at `12–22 m` altitude without clipping into arches/pylons.
  - Standing still, sprinting straight, or hanging motionless in Hover gets hit by the Coral rail beam; curving with a Grapple swing, lateral Booster Dash in the final `0.15 s`, or Diving behind cover consistently breaks lock and avoids damage.
  - Cover blocks the rail beam cleanly (no shooting through walls/pylons).
  - At Tier 4+, fires its crisp 2-round beam cadence.
- **Phase 4 (`WARDEN`):**
  - Front shield returns `Weapon.Zone.ARMOR` (Cyan hitmarker, `0.55×` / `0.40×`), sides return `BODY` (`1.0×`), and back/top core returns `CORE` (Gold hitmarker, `2.0×` / `2.25×`).
  - Shockwave expands visibly across the deck; staying grounded gets hit (`22` dmg scaled), while Jumping, Wall-Kicking, Grappling, Hovering, or standing on raised cover clears it cleanly.
  - At Tier 2+, leaves the `3.0 s` glowing Coral floor ring after slamming.
  - Camping `>26 m` away triggers the telegraphed Mortar with a visible deck impact ring.
- **Phase 5 & 6:**
  - `EncounterDirector` staggers telegraphs (`>= director_stagger` apart) so Triad fights feel rhythmic, intense, and fair.
  - Pause menu lets the player switch between all 5 Encounter Presets and all 6 Clearance Tiers (`0–5`) live in Free Practice, resetting the Combat Deck cleanly.
  - HUD displays clean on-screen chevrons/HP bars and off-screen directional Coral warnings (especially for Kestrel locks).
  - `progression.gd` saves and restores `user://progression-v1.dat` across sessions and properly increments `highest_unlocked_tier` on run clears.
