"""Train the local Imitation pilot from completed Solo recordings. No Godot process."""

import argparse
from collections import Counter
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import sys
import tempfile
import time

from human_runs import default_folder
from imitation_data import BUTTONS, MOVES, SCHEMA, STRIDE, load

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build/imitation"
TRAINING_POLICY = 4


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    contents = json.dumps(data, allow_nan=False, indent=2 if path.name == "report.json" else None)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as temp:
        temp.write(contents)
    Path(temp.name).replace(path)


def collect(paths, version, assisted):
    accepted, skipped, seen = [], {}, set()
    for path in paths:
        try:
            info, samples = load(path, assisted)
            if info["version"] != version:
                raise ValueError(f"game version {info['version']} differs from {version}")
            if info["id"] in seen:
                raise ValueError("duplicate recording ID")
            seen.add(info["id"])
            info["split"] = "train"
            accepted.append((info, samples))
        except (ValueError, KeyError, IndexError, TypeError, OSError, ArithmeticError, AttributeError) as exc:
            skipped[path.name] = str(exc)
            print(f"Skipped {path.name}: {exc}")
    return accepted, skipped


def previous_model(version):
    try:
        model = json.loads((OUTPUT / "model.json").read_text(encoding="utf-8"))
        if (isinstance(model, dict) and model.get("schema") == SCHEMA
                and model.get("version") == version and model.get("stride") == STRIDE
                and model.get("buttons") == list(BUTTONS) and model.get("moves") == list(map(list, MOVES))):
            return model
    except (OSError, ValueError):
        pass
    return None


def evaluate_new(current, runs):
    """Score each new recording against the same frozen, previously deployed network."""
    import torch

    if not current:
        print("No compatible previous model. Training without a prior score.", flush=True)
        return []
    # A legacy holdout has never contributed to the deployed weights.
    trained = {r["id"]: r["seed"] for r in current["recordings"] if r.get("split") != "holdout"}
    pending = [(info, s) for info, s in runs if info["id"] not in trained]
    if not pending:
        return []
    mode = current.get("most_common_move")
    if mode is None:
        # Older models did not save the baseline. Reconstruct it only if all
        # their original training frames are available.
        counts = Counter(m for info, s in runs if info["id"] in trained for m in s.moves)
        if sum(counts.values()) == current["training_frames"]:
            mode = max(range(len(MOVES)), key=lambda i: counts[i])
    base = torch.tensor(current["positives"]) / current["training_frames"]
    layers = [(torch.tensor(layer["weight"]), torch.tensor(layer["bias"])) for layer in current["layers"]]
    scores = []
    for info, sample in pending:
        # The saved output bias already includes the training prior correction.
        out = torch.tensor(sample.inputs, dtype=torch.float32)
        for i, (weight, bias) in enumerate(layers):
            out = torch.nn.functional.linear(out, weight, bias)
            if i < len(layers) - 1:
                out = out.relu()
        if out.shape[1] != len(MOVES) + len(BUTTONS) or not torch.isfinite(out).all():
            raise ValueError("Invalid predictions from previous model")
        moves = torch.tensor(sample.moves)
        buttons = torch.tensor(sample.buttons, dtype=torch.float32)
        predicted = out[:, :len(MOVES)].argmax(1)
        rates = out[:, len(MOVES):].sigmoid()
        score = {
            "id": info["id"], "weapon": info["weapon"], "frames": len(moves),
            "model_revision": current["revision"], "seed_seen": info["seed"] in trained.values(),
            "move_accuracy": (predicted == moves).float().mean().item(),
            "most_common_move_accuracy": (moves == mode).float().mean().item() if mode is not None else None,
            "buttons": {name: {
                "observed_rate": buttons[:, i].mean().item(),
                "predicted_rate": rates[:, i].mean().item(),
                "brier": (rates[:, i] - buttons[:, i]).square().mean().item(),
                "constant_brier": (base[i] - buttons[:, i]).square().mean().item(),
            } for i, name in enumerate(BUTTONS)},
        }
        scores.append(score)
        print(f"{info['id']}  before training: movement accuracy {score['move_accuracy']:.1%} "
              f"with model {current['revision']}", flush=True)
    return scores


def habits(group):
    """Keep small empirical distributions, not individual input sequences."""
    def distribution(values):
        times = sorted(values)
        return [times[int((j + .5) * len(times) / 64)] for j in range(64)] if times else []

    holds = [distribution(t for sample in group for t in sample.holds[i]) for i in range(13)]
    transitions = [[sum(sample.transitions[i][j] for sample in group) for j in range(9)]
                   for i in range(9)]
    # The transitions already contain the player's overall direction bias.
    # Apply only the change in that bias at each observed enemy distance.
    counts = [[sum(sample.range_moves[i][j] for sample in group) for j in range(9)]
              for i in range(4)]
    totals = [sum(column) for column in zip(*counts)]
    prior = [(n + 1) / (sum(totals) + 9) for n in totals]
    range_bias = [[(n / p + 60) / (sum(row) + 60) for n, p in zip(row, prior)]
                  for row in counts]
    turns = sorted(speed for sample in group for speed in sample.turns)
    alignments = sorted(a for sample in group for a in sample.trigger_alignment)
    chains = [chain for sample in group for chain in sample.jump_chains]
    focus = sum((sample.focus for sample in group), Counter())
    # Preserve runs of repeated jump taps, including early and late presses.
    # Bound the model size as the number of training recordings grows.
    if len(chains) > 256:
        chains = [chains[i * len(chains) // 256] for i in range(256)]
    return {"holds": holds, "transitions": transitions, "sweep": turns[int(.99 * len(turns))],
            "trigger_gaps": distribution(t for sample in group for t in sample.trigger_gaps),
            "slide_jumps": distribution(t for sample in group for t in sample.slide_jumps),
            "jump_chains": chains, "range_bias": range_bias,
            "agent_focus": (focus[True] + 1) / (sum(focus.values()) + 2),
            "trigger_alignment": alignments[len(alignments) // 4] if alignments else 0.98}


def fit(runs, epochs):
    import torch
    from torch import nn

    torch.manual_seed(17)
    train = [samples for _, samples in runs]

    def tensors(group):
        return tuple(torch.cat([torch.tensor(getattr(s, name), dtype=dtype) for s in group])
                     for name, dtype in (("inputs", torch.float32), ("moves", torch.long),
                                         ("buttons", torch.float32)))

    x, moves, buttons = tensors(train)
    count = len(MOVES)
    model = nn.Sequential(nn.Linear(x.shape[1], 64), nn.ReLU(), nn.Linear(64, 32),
                          nn.ReLU(), nn.Linear(32, count + len(BUTTONS)))
    optimizer = torch.optim.AdamW(model.parameters(), lr=.003)
    positives = buttons.sum(0)
    # Give single-tick presses more gradient, then undo the prior shift on export.
    weights = ((len(x) - positives) / positives.clamp_min(1)).sqrt().clamp(1, 10)
    binary = nn.BCEWithLogitsLoss(pos_weight=weights)
    for _ in range(epochs):
        for ids in torch.randperm(len(x)).split(256):
            logits = model(x[ids])
            loss = nn.functional.cross_entropy(logits[:, :count], moves[ids])
            loss = loss + 3 * binary(logits[:, count:], buttons[ids])
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()
    model.eval()
    with torch.no_grad():
        model[-1].bias[count:] -= weights.log()
        layers = [{"weight": layer.weight.tolist(), "bias": layer.bias.tolist()}
                  for layer in model if isinstance(layer, nn.Linear)]
    offers, picks = Counter(), Counter()
    for sample in train:
        offers.update(sample.offers)
        picks.update(sample.picks)
    preferences = {card: (picks[card] + 1) / (n + 3) for card, n in offers.items()}
    # Keep each recorded loadout selectable even after a different weapon
    # becomes more frequent. Use the order of first appearance.
    loadouts = dict.fromkeys((info["weapon"], info["pool"]) for info, _ in runs)
    profiles = []
    for weapon, pool in loadouts:
        group = [sample for info, sample in runs if info["weapon"] == weapon]
        profiles.append(dict(weapon=weapon, pool=pool, **habits(group)))
    return {"layers": layers, "moves": MOVES, "buttons": BUTTONS, "preferences": preferences,
            "profiles": profiles, "positives": positives.int().tolist(),
            "most_common_move": int(moves.mode().values.item()), "training_frames": len(x)}


def train(paths, args):
    project = (ROOT / "godot/project.godot").read_text(encoding="utf-8")
    version = re.search(r'^config/version="([^"]+)"', project, re.M)[1]
    runs, skipped = collect(paths, version, args.include_assisted)
    if not runs:
        print("No eligible finished Solo runs. Existing model unchanged.", flush=True)
        return False
    # An abandoned attempt or an invalid file must not replace a good model.
    sources = [info for info, _ in runs]
    current = previous_model(version)
    if (args.automatic and current and current.get("recordings") == sources
            and current.get("training_policy") == TRAINING_POLICY):
        print("No new eligible recordings. Model unchanged.", flush=True)
        return True
    import torch
    torch.set_num_threads(2)
    try:
        scores = evaluate_new(current, runs)
    except (KeyError, TypeError, ValueError, RuntimeError, IndexError) as exc:
        print(f"Cannot score previous model: {exc}. Continuing with training.", flush=True)
        scores = []
    for info, _ in runs:
        print(f"{info['id']}  {info['split']}  {info['weapon']}  {info['frames']} frames  "
              f"{info['choices']} choices  excluded {info['excluded_frames']} frames, "
              f"{info['excluded_choices']} choices", flush=True)
    model = fit(runs, args.epochs)
    revision = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S-%f")
    archive = OUTPUT / "runs" / revision
    model.update(schema=SCHEMA, revision=revision, version=version, stride=STRIDE, recordings=sources,
                 training_policy=TRAINING_POLICY)
    report = {"revision": revision, "epochs": args.epochs, "version": version,
              "recordings": sources, "skipped": skipped,
              "positive_frames": dict(zip(BUTTONS, model["positives"])), "before_training": scores}
    save(archive / "model.json", model)
    save(archive / "report.json", report)
    save(OUTPUT / "model.json", model)
    print(f"Trained on {len(runs)} runs, {model['training_frames']} frames.")
    print(f"Saved {OUTPUT / 'model.json'}\nReport {archive / 'report.json'}", flush=True)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, default=default_folder())
    parser.add_argument("--automatic", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--include-assisted", action="store_true", help="allow chosen seeds and practice aids")
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--watch", action="store_true", help="retrain when another run finishes, Ctrl+C to stop")
    args = parser.parse_args()
    if args.epochs < 1:
        parser.error("epochs must be positive")
    print(f"Reading {args.folder}", flush=True)
    previous = None
    while True:
        paths = sorted(args.folder.glob("*.jsonl"))
        if paths != previous:
            ready = train(paths, args)
            if not args.watch:
                return 0 if ready else (3 if args.automatic else 1)
            previous = paths
            print("Waiting for another finished recording...", flush=True)
        time.sleep(5)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        pass
