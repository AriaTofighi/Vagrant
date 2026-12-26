"""Convert validated human Solo recordings into causal, camera-relative examples."""

from collections import Counter, deque
from dataclasses import dataclass, field
import hashlib
import json
import math
from pathlib import Path

from human_runs import read_run

WEAPONS = ("Carbine", "Shotgun", "Bow", "Blaster")
MOVES = [(x, z) for z in (-1, 0, 1) for x in (-1, 0, 1)]
# The hover and grapple buttons are gone. Their places stay for older recordings and models.
BUTTONS = ("fire", "hover", "jump", "dash_pressed", "hook_pressed", "slide_held", "reload_pressed", "exploit")
HISTORY = 3
STRIDE = 8
HZ = 120
SCHEMA = "solo-tactics-v3"
REVIEWED = Path(__file__).resolve().parents[1] / "build/imitation/reviewed.json"


def reviewed_start(path):
    """Older assisted runs lack per-frame aid flags. Only trust the reviewed file."""
    if REVIEWED.is_file():
        reviews = json.loads(REVIEWED.read_text(encoding="utf-8"))
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        tick = reviews.get(digest.hexdigest())
        if type(tick) is int and tick >= 0:
            return tick
    raise ValueError("legacy assisted run requires review")


def features(s):
    """Same order and scales as imitation.gd. Raw entity IDs are never inputs."""
    px, py, pz = s["position"]
    vx, vy, vz = s["velocity"]
    c, sn = math.cos(s["yaw"]), math.sin(s["yaw"])
    enemies = s["enemies"]
    nearest = (0., 0., 0., 1.)
    best = math.inf
    alignment = -1.
    for _, _, (x, y, z), *_ in enemies:
        dx, dy, dz = x - px, y - py, z - pz
        dist = math.sqrt(dx * dx + dy * dy + dz * dz)
        if dist < best:
            best = dist
            nearest = ((dx * c - dz * sn) / 40, dy / 20, (dx * sn + dz * c) / 40, dist / 60)
        ray = [a - b for a, b in zip((x, y, z), s["camera"])]
        dot = sum(a * b for a, b in zip(ray, s["forward"]))
        alignment = max(alignment, dot / max(.001, math.hypot(*ray)))
    sectors = [0.] * 4
    for _, dx, dz, *_ in s["radar"]:
        x, z = dx * c - dz * sn, dx * sn + dz * c
        sector = (0 if x < 0 else 1) if abs(x) > abs(z) else (2 if z < 0 else 3)
        sectors[sector] = max(sectors[sector], 1 - math.hypot(dx, dz) / 60)
    bolt = min((math.dist(pos, s["position"]) for _, pos, _ in s["bolts"]), default=40)
    if len(s["depth"]) != 9 or s["weapon"] not in WEAPONS:
        raise ValueError("incompatible viewport or weapon")
    values = [
        s["hp"] / max(1, s["max_hp"]), s["shield"] / 50, s["spotted"] > 0,
        s["grounded"], s["wall"] > 0, s["dash_ready"], s["ground_dash_cooldown"],
        s["hover_charge"], s["movement"] == "Hover", s["strike_ready"],
        s["hook_point"] is not None, s["hook_target"] is not None, s["hook_cooldown"] / 6,
        s["hook"] in ("SLACK", "TAUT", "REEL", "FLYING"),
        (vx * c - vz * sn) / 35, vy / 25, (vx * sn + vz * c) / 35, py / 30,
        s["pitch"], s["ammo"] / max(1, s["capacity"]), s["action"] == "READY",
        s["crosshair"] is not None, s["obstructed"], len(enemies) / 8,
        any(e[3] for e in enemies), alignment, *nearest, *sectors,
        len(s["bolts"]) / 10, min(1, bolt / 40), len(s["hazards"]) / 3,
        *(d / 80 for d in s["depth"]), *(s["weapon"] == w for w in WEAPONS),
    ]
    if len(values) != 50 or not all(map(math.isfinite, values)):
        raise ValueError("invalid observation")
    return [max(-2., min(2., float(x))) for x in values]


@dataclass
class Examples:
    inputs: list = field(default_factory=list)
    moves: list = field(default_factory=list)
    buttons: list = field(default_factory=list)
    offers: Counter = field(default_factory=Counter)
    picks: Counter = field(default_factory=Counter)
    past: deque = field(default_factory=lambda: deque(maxlen=HISTORY))
    space: int = 0
    # Tick-level key durations survive the 15 Hz network sampling. Group by
    # contiguous play so pauses and decisions never extend a held input.
    holds: list = field(default_factory=lambda: [[] for _ in range(13)])
    transitions: list = field(default_factory=lambda: [[0] * 9 for _ in MOVES])
    range_moves: list = field(default_factory=lambda: [[0] * 9 for _ in range(4)])
    turns: list = field(default_factory=list)
    trigger_alignment: list = field(default_factory=list)
    trigger_gaps: list = field(default_factory=list)
    slide_jumps: list = field(default_factory=list)
    last_fire: int = -HZ * 2
    last_slide: int = -HZ * 2
    jump_chains: list = field(default_factory=list)
    last_jump: int = -HZ * 2
    focus: Counter = field(default_factory=Counter)
    last_tick: int = -1
    last_move: int = -1
    held: set = field(default_factory=set)

    def timing(self, row, alignment):
        if row["tick"] != self.last_tick or not self.past:
            self.last_move = -1
            self.last_jump = -HZ * 2
            self.last_fire = self.last_slide = -HZ * 2
            self.held.clear()
        self.last_tick = row["tick"] + STRIDE
        yaw = 0.
        for offset, action in enumerate(row["actions"]):
            x, y = (action[self.columns[k]] for k in ("move_x", "move_y"))
            move = MOVES.index((round(x), round(y)))
            if self.last_move >= 0 and move != self.last_move:
                self.transitions[self.last_move][move] += 1
            self.last_move = move
            yaw += action[self.columns["turn"]]
            mask = int(action[self.columns["buttons"]])
            tick = row["tick"] + offset
            if mask & self.masks["fire"]:
                # Short releases separate bursts. Longer gaps include looking
                # for the next target, which the live pilot already does.
                released = tick - self.last_fire - 1
                if 0 < released <= HZ:
                    self.trigger_gaps.append(released)
                self.last_fire = tick
            if mask & self.masks["slide_held"]:
                self.last_slide = tick
            if mask & self.masks["jump"]:
                # Zero means the player pressed jump while still holding slide.
                if tick - self.last_slide <= HZ // 4:
                    self.slide_jumps.append(tick - self.last_slide)
                gap = tick - self.last_jump
                if gap > HZ * 1.25:
                    self.jump_chains.append([])
                else:
                    self.jump_chains[-1].append(gap)
                self.last_jump = tick
            if mask & self.masks["fire_pressed"]:
                self.trigger_alignment.append(alignment)
            down = {move}
            for index, key in enumerate(("jump_held", "hook", "fire"), 9):
                if mask & self.masks[key]:
                    down.add(index)
            if row["state"]["movement"] == "Hover":
                down.add(12)
            for index in down:
                if index not in self.held:
                    self.holds[index].append(0)
                self.holds[index][-1] += 1
            self.held = down
        self.turns.append(abs(yaw) * HZ / STRIDE)

    def consume(self, row):
        kind = row["type"]
        if kind == "start":
            if (row["hz"], row["stride"]) != (HZ, STRIDE) or row["weapon"] not in WEAPONS:
                raise ValueError("incompatible timing or loadout")
            self.columns = {name: i for i, name in enumerate(row["columns"])}
            # Runs recorded before the Exploit never pressed it.
            self.masks = {name: 1 << row["buttons"].index(name) if name in row["buttons"] or name != "exploit" else 0
                          for name in (*BUTTONS, "jump_hover", "jump_held", "hook", "fire_pressed")}
            return
        if kind != "frame":
            self.past.clear()
            if kind == "choice":
                cards = row["options"]
                if row["kind"] == "contract":
                    cards = ["agent/" + card["agent"] for card in cards]
                self.offers.update(cards)
                self.picks[cards[row["selected"]]] += 1
            return
        s, actions = row["state"], row["actions"]
        if s["space"] != self.space:
            self.space = s["space"]
            self.past.clear()
        if s["overview"] or s["countdown"] > 0 or s.get("resumed") or len(actions) != STRIDE:
            self.past.clear()
            return
        now = features(s)
        self.timing(row, now[25])
        # Radar identifies the Agent. Count a choice only when the Agent
        # was visible and the player had a machine under the crosshair.
        if s["beat"] == "AGENT" and s["crosshair"] is not None:
            agents = {contact[0] for contact in s["radar"] if contact[4]}
            if any(e[0] in agents for e in s["enemies"]):
                self.focus[s["crosshair"] in agents] += 1
        self.inputs.append(now + (self.past[0] if self.past else now))
        self.past.append(now)
        # A short press can fall between consecutive observations.
        mask = 0
        for action in actions:
            mask |= int(action[self.columns["buttons"]])
        def axis(name):
            mean = sum(a[self.columns[name]] for a in actions) / STRIDE
            return int(mean > .35) - int(mean < -.35)
        move = MOVES.index((axis("move_x"), axis("move_y")))
        self.moves.append(move)
        distance = now[29] * 60
        band = 0 if not s["enemies"] else 1 if distance < 14 else 2 if distance < 30 else 3
        self.range_moves[band][move] += 1
        labels = [bool(mask & self.masks[name]) for name in BUTTONS]
        if not s["grounded"] and mask & self.masks["jump_hover"] and mask & self.masks["jump_held"]:
            labels[1] |= labels[2] or s["movement"] == "Hover"
        self.buttons.append(labels)


def load(path, include_assisted=False):
    examples = Examples()
    first_tick = 0
    tracked = False
    reviewed = False
    excluded = Counter()

    def consume(row):
        nonlocal first_tick, tracked, reviewed
        kind = row["type"]
        if not include_assisted:
            if kind == "start":
                if row["chosen_seed"]:
                    raise ValueError("chosen seed")
                tracked = "difficulty_override" in row
                if not tracked and row["assisted"]:
                    first_tick = reviewed_start(path)
                    reviewed = True
            elif kind in ("frame", "choice"):
                if row["tick"] < first_tick or (tracked and row["aided"] is not False):
                    excluded[kind] += 1
                    examples.past.clear()
                    return
            elif kind == "end":
                if tracked and row["developer_changed"] is not False:
                    raise ValueError("developer tools changed the run")
                if not tracked and row["assisted"] and not reviewed:
                    raise ValueError("legacy run became assisted during play")
        examples.consume(row)

    start, end, _, _ = read_run(path, consume=consume)
    if end["reason"] not in ("won", "lost"):
        raise ValueError("unfinished attempt: " + end["reason"])
    if not examples.inputs:
        raise ValueError("no full gameplay frames")
    info = {k: start[k] for k in ("id", "seed", "tier", "weapon", "version", "pool")}
    info.update(frames=len(examples.inputs), outcome=end["reason"], assisted=end["assisted"])
    info.update(difficulty_override=start.get("difficulty_override"), reviewed=reviewed,
                first_allowed_tick=first_tick, excluded_frames=excluded["frame"],
                excluded_choices=excluded["choice"], choices=sum(examples.picks.values()))
    return info, examples
