"""Rank continuous, unmodified gameplay excerpts by action and readability."""
import csv
import json
from bisect import bisect_left
from collections import Counter
from pathlib import Path
import argparse


def shortlist(rows, seconds, feature=None):
    # Use fixed time samples for averages. Fast action also generates extra rows.
    ends = [r['tick'] for r in rows]
    duration = 120 * seconds
    choices = []
    for start in range((ends[0] + 29) // 30 * 30, ends[-1] - duration, 30):
        seq = rows[bisect_left(ends, start):bisect_left(ends, start + duration)]
        events = Counter(tag for r in seq for tag in r['event'].split())
        if feature and not events[feature]:
            continue
        samples = [r for r in seq if r['tick'] % 12 == 0]
        kills = seq[-1]['kills'] - seq[0]['kills']
        hits = seq[-1]['hits'] - seq[0]['hits']
        crowd = max(r['visible'] for r in samples)
        action = sum(min(r['visible'], 6) + min(r['bolts'], 15)*0.16
                     + min(r['speed'], 45)*0.035 - (3 if not r['visible'] else 0)
                     for r in samples) / len(samples)
        score = (action + 0.45*kills + 0.05*hits + 0.35*crowd
                 + sum(weight for tag, weight in dict(sling=2, skim=1.6, dive=1.2,
                       shotgun=0.7, hook=0.6, hurt=0.4).items() if events[tag]))
        choices.append((score, start, start + duration, kills, crowd, list(events)))
    picked = []
    for choice in sorted(choices, reverse=True):
        if all(abs(choice[1] - other[1]) >= duration * 0.75 for other in picked):
            picked.append(choice)
            if len(picked) == 3:
                break
    return picked


def load(path):
    rounds = {}
    with open(path) as f:
        for r in csv.DictReader(f):
            if r['event'] is None:
                continue
            row = {k: v if k == 'event' else float(v) for k, v in r.items()}
            row['tick'] = int(row['tick'])
            rounds.setdefault(int(row['round']), []).append(row)
    return rounds


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    parser.add_argument('--seconds', type=int, default=9)
    parser.add_argument('--feature')
    parser.add_argument('--cuts', type=Path)
    args = parser.parse_args()
    cuts = []
    for number, rows in load(args.log).items():
        top = shortlist(rows, args.seconds, args.feature)
        if top:
            cuts.append(top[0][1:3])
            for score, start, end, kills, crowd, tags in top:
                print(f'R{number:02} {start:6}-{end:6} {score:4.1f}  kills {kills:g}  '
                      f'on screen {crowd:g}  {" ".join(tags)}')
    if args.cuts:
        args.cuts.write_text(json.dumps(cuts))
