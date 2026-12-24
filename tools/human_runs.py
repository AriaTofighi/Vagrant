"""Inspect local Solo demonstrations without launching Godot. Python 3.10+."""

import argparse
import json
import math
import os
import sys
from collections import Counter
from pathlib import Path


def default_folder():
    if sys.platform == "win32":
        root = Path(os.environ["APPDATA"])
    elif sys.platform == "darwin":
        root = Path.home() / "Library/Application Support"
    else:
        root = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    return root / ("godot" if sys.platform.startswith("linux") else "Godot") / "app_userdata/Vagrant/human_runs"


def clock(ms):
    minutes, remainder = divmod(ms, 60000)
    return f"{minutes:02d}:{remainder / 1000:06.3f}"


def read_run(path, timeline=False, consume=None):
    """Validate in order. Consumers must discard their samples if the footer fails."""
    ticks = frames = choices = play_ticks = last_ms = 0
    counts = Counter()
    end = None
    with path.open(encoding="utf-8") as stream:
        start = json.loads(stream.readline())
        if (start["type"], start["source"], start["format"]) != ("start", "human_solo", 1):
            raise ValueError("unsupported recording")
        if consume:
            consume(start)
        columns = start["columns"]
        time_index = columns.index("ms")
        mask_index = columns.index("buttons")
        for line, raw in enumerate(stream, 2):
            row = json.loads(raw)
            kind = row["type"]
            if end is not None or row.get("tick", row.get("ticks")) != ticks:
                raise ValueError(f"unexpected tick or data after end on line {line}")
            if kind == "frame":
                state, actions = row["state"], row["actions"]
                if not 1 <= len(actions) <= start["stride"]:
                    raise ValueError(f"invalid frame length on line {line}")
                for action in actions:
                    if len(action) != len(columns) or not all(map(math.isfinite, action)):
                        raise ValueError(f"invalid command on line {line}")
                    if not 0 <= action[mask_index] < 1 << len(start["buttons"]) or action[time_index] < last_ms:
                        raise ValueError(f"invalid buttons or clock on line {line}")
                    last_ms = action[time_index]
                for tick, name, *details in row["events"]:
                    if not ticks <= tick < ticks + len(actions):
                        raise ValueError(f"event outside frame on line {line}")
                    counts[name] += 1
                    if timeline and name not in ("fire", "hit", "damage"):
                        print(clock(actions[tick - ticks][time_index]), f"Space {state['space']}", name, *details)
                if not (state["overview"] or state["countdown"] > 0 or state.get("resumed")):
                    play_ticks += len(actions)
                ticks += len(actions)
                frames += 1
                if consume:
                    consume(row)
                continue
            if row["ms"] < last_ms:
                raise ValueError(f"clock went backwards on line {line}")
            last_ms = row["ms"]
            if kind == "choice":
                if not 0 <= row["selected"] < len(row["options"]):
                    raise ValueError(f"invalid choice on line {line}")
                choices += 1
                if timeline:
                    print(clock(last_ms), row["kind"], row["options"][row["selected"]])
            elif kind == "pause":
                if timeline:
                    print(clock(last_ms), "pause")
            elif kind == "end":
                end = row
            else:
                raise ValueError(f"unknown record on line {line}")
            if consume:
                consume(row)
    if end is None or end["frames"] != frames or end["choices"] != choices:
        raise ValueError("missing or inconsistent end record")
    return start, end, counts, play_ticks


def inspect_run(path, timeline=False):
    start, end, counts, play_ticks = read_run(path, timeline)
    choices = end["choices"]
    seconds = play_ticks / start["hz"]
    flag = " assisted" if end["assisted"] else ""
    video = end.get("video", {})
    footage = "data only"
    if video.get("saved"):
        movie = path.with_suffix(".mp4")
        footage = movie.name if movie.is_file() else "MP4 missing"
    elif path.with_suffix(".partial.mp4").is_file():
        footage = "incomplete MP4"
    print(f"{start['id']}  {start['code']}  Tier {start['tier']}  {start['weapon']}  "
          f"{end['reason']}{flag}  Space {end['space']}  {seconds:.1f}s play  {choices} choices  "
          f"{counts['fire']} shots  {counts['air_dash']} air dashes  {counts['launch']} grapples  "
          f"{end['kills']} kills  {end['damage_taken']} damage taken  {footage}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, default=default_folder())
    parser.add_argument("--timeline", metavar="ID", help="show video timestamps for one run")
    args = parser.parse_args()
    files = sorted(args.folder.glob("*.jsonl"))
    if args.timeline:
        files = [p for p in files if p.stem.endswith("-" + args.timeline.upper())]
    else:
        for partial in sorted(args.folder.glob("*.partial")):
            print("Recording in progress or incomplete, skipped", partial.name)
    if not files:
        print("No matching recordings in", args.folder)
        return 1
    failed = False
    for path in files:
        try:
            inspect_run(path, bool(args.timeline))
        except (OSError, ValueError, TypeError, IndexError, KeyError, AttributeError, ArithmeticError) as exc:
            print(f"{path.name}: {exc}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
