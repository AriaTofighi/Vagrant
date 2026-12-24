"""Train the AI pilot with and without a move, to see how much the game leans on it.

    python tools/pilot_train.py train build/dash       evolve one pilot for each set of rules
    python tools/pilot_train.py test build/dash        compare them on fights they never saw
    python tools/pilot_train.py check                  make sure the fast game still plays like the real one

Training saves after every generation. Run the same command again to carry on.
See docs/balance-trials.md for what the numbers mean. Set GODOT to the editor's
path if it is not on PATH, and TRIAL_WORKERS to change how many fights run at once.
"""
import argparse
import atexit
import functools
import json
import os
import random
import re
import statistics
import shutil
import subprocess
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent / 'godot'
GODOT = os.environ.get('GODOT') or 'godot'
# Leave a quarter of the processor free. Past that, more fights at once stop helping.
WORKERS = int(os.environ.get('TRIAL_WORKERS', 0)) or max(1, min(12, (os.cpu_count() or 4) * 3 // 4))
# What each pilot has to do without. Each trains for its own rules, so a ban
# shows what the move is worth to someone who has learned to play without it.
ARMS = {'everything': 'none', 'no air dash': 'air_dash', 'no strikes': 'strike'}
SPACES = [1, 2, 3]
# Losing a full health bar costs as much as one round.
HEALTH_BAR = 100.0
# A difference smaller than this share of the full pilot's score is too small to
# matter. Fixed before the first experiment.
MARGIN = 0.10
# Training and testing never share a seed.
TRAIN_SEEDS, TEST_SEEDS = 1000, 900000


def genes():
    text = (PROJECT / 'tools/pilot_style.gd').read_text(encoding='utf-8')
    found = re.findall(r'^\t"(\w+)": \[([\d.]+), ([\d.]+), ([\d.]+)\]', text, re.M)
    return {name: tuple(map(float, numbers)) for name, *numbers in found}


GENES = genes()


@functools.lru_cache
def training_copy():
    """Copy the game, so edits made during a run cannot change it halfway."""
    folder = Path(tempfile.mkdtemp(prefix='vagrant-training-'))
    atexit.register(shutil.rmtree, folder, ignore_errors=True)
    copy = folder / 'godot'
    shutil.copytree(PROJECT, copy)
    # Side by side, Godots with a helper thread for every core get in each other's way.
    with open(copy / 'project.godot', 'a', encoding='utf-8') as settings:
        settings.write('\n[threading]\n\nworker_pool/max_threads=1\n')
    return copy


class Player:
    """One Godot that stays open and plays one fight after another."""
    everyone = []
    mine = threading.local()

    def __init__(self, project):
        self.log = tempfile.TemporaryFile('w+', encoding='utf-8', errors='replace')
        self.game = subprocess.Popen(
            [GODOT, '--headless', '--path', str(project), '--fixed-fps', '1',
             '--script', 'res://tools/pilot_trial.gd', '--', 'serve'],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.log, text=True, encoding='utf-8', errors='replace')
        Player.everyone.append(self)

    def errors(self):
        self.log.seek(0)
        return self.log.read()

    def play(self, job):
        # A fight that hangs should not hang the training.
        alarm = threading.Timer(60 + 3 * job['seconds'], self.game.kill)
        alarm.start()
        row, said = None, []
        try:
            self.game.stdin.write(json.dumps(job) + '\n')
            self.game.stdin.flush()
            for line in self.game.stdout:
                if line.startswith('TRIAL '):
                    row = json.loads(line[6:])
                    break
                said.append(line)
        except OSError:
            pass
        finally:
            alarm.cancel()
        errors = self.errors()
        if row is None or 'SCRIPT ERROR' in errors:
            self.game.kill()
            raise RuntimeError(f'A fight failed: {json.dumps(job)}\n{"".join(said)[-1500:]}\n{errors[-1500:]}')
        return row


def close_players():
    for player in Player.everyone:
        player.game.kill()
        player.game.wait()


def fight(style, bans, seconds, tier, skill, space, seed, full=False):
    """Play one fight. Every thread keeps a Godot of its own."""
    if not hasattr(Player.mine, 'player'):
        Player.mine.player = Player(training_copy())
    row = Player.mine.player.play({'style': style, 'bans': bans, 'seconds': seconds, 'tier': tier, 'skill': skill,
                                   'space': space, 'seed': seed, 'full': full})
    row['score'] = score(row, seconds)
    return row


def score(row, seconds):
    # Clearing a Space early counts for the time it saved.
    pace = seconds / max(row['seconds'], 1.0) if row['cleared'] else 1.0
    return row['rounds'] * pace - row['damage'] / HEALTH_BAR


def mean(rows, key='score'):
    return statistics.fmean(float(row[key]) for row in rows)


def to_style(point):
    return {name: round(low + (high - low) * value, 3)
            for value, (name, (_, low, high)) in zip(point, GENES.items())}


def save(path, data):
    part = path.with_suffix('.part')
    part.write_text(json.dumps(data, indent=1), encoding='utf-8')
    part.replace(path)


def train(folder, args):
    """The cross-entropy method: try styles around a guess, then move it to the best."""
    path = folder / 'train.json'
    setup = {'seconds': args.seconds, 'tier': args.tier, 'population': args.population, 'skill': args.skill}
    if path.exists():
        state = json.loads(path.read_text(encoding='utf-8'))
        if state['setup'] != setup:
            raise SystemExit(f'{path} used other settings: {state["setup"]}')
    else:
        start = [(first - low) / (high - low) for first, low, high in GENES.values()]
        state = {'setup': setup, 'arms': {arm: {'mean': start, 'spread': [0.28] * len(start), 'history': []}
                                          for arm in ARMS}}
    elite = max(2, args.population // 3)
    with ThreadPoolExecutor(WORKERS) as pool:
        while (number := len(state['arms']['everything']['history'])) < args.generations:
            began = time.monotonic()
            # Everyone in a generation meets the same fights, so luck cancels out.
            fights = [(space, TRAIN_SEEDS + number * 10 + space) for space in SPACES]
            jobs = {}
            for arm, bans in ARMS.items():
                now = state['arms'][arm]
                rng = random.Random(f'{arm} {number}')
                # The current guess always plays too.
                points = [now['mean']] + [
                    [min(1.0, max(0.0, rng.gauss(m, s))) for m, s in zip(now['mean'], now['spread'])]
                    for _ in range(args.population - 1)]
                jobs[arm] = [(point, [pool.submit(fight, to_style(point), bans, args.seconds, args.tier, args.skill, *each)
                                      for each in fights]) for point in points]
            for arm, tried in jobs.items():
                now = state['arms'][arm]
                ranked = sorted(((mean([job.result() for job in played]), point) for point, played in tried), reverse=True)
                best = [point for _, point in ranked[:elite]]
                columns = list(zip(*best))
                now['mean'] = [0.3 * old + 0.7 * statistics.fmean(c) for old, c in zip(now['mean'], columns)]
                # Never settle completely, because three fights are a noisy judge.
                now['spread'] = [max(0.05, 0.3 * old + 0.7 * statistics.stdev(c))
                                 for old, c in zip(now['spread'], columns)]
                now['history'].append({'best': ranked[0][0], 'average': statistics.fmean(s for s, _ in ranked)})
                print(f'generation {number + 1}   {arm:20}   average {now["history"][-1]["average"]:.2f}   '
                      f'best {ranked[0][0]:.2f}', flush=True)
            save(path, state)
            print(f'  {time.monotonic() - began:.0f} s', flush=True)
    for arm in ARMS:
        print(arm, json.dumps(to_style(state['arms'][arm]['mean'])))


def gap(rows, others):
    """The mean difference on the same fights, and a 95% interval for it."""
    pairs = [a['score'] - b['score'] for a, b in zip(rows, others, strict=True)]
    rng = random.Random(1)
    means = sorted(statistics.fmean(rng.choices(pairs, k=len(pairs))) for _ in range(4000))
    return statistics.fmean(pairs), means[100], means[-101]


def test(folder, args):
    state = json.loads((folder / 'train.json').read_text(encoding='utf-8'))
    styles = {arm: to_style(state['arms'][arm]['mean']) for arm in ARMS}
    entries = {arm: (styles[arm], bans) for arm, bans in ARMS.items()}
    # The hand-written defaults, and the full pilot losing its dash without warning.
    entries['untrained'] = ({}, 'none')
    entries['dash taken away'] = (styles['everything'], 'air_dash')
    seconds, skill = state['setup']['seconds'], state['setup']['skill']
    path = folder / f'test-tier{args.tier}.json'
    fights = [(SPACES[i % 3], TEST_SEEDS + i) for i in range(args.fights)]
    with ThreadPoolExecutor(WORKERS) as pool:
        jobs = {name: [pool.submit(fight, style, bans, seconds, args.tier, skill, *each) for each in fights]
                for name, (style, bans) in entries.items()}
        results = {name: [job.result() for job in played] for name, played in jobs.items()}
    save(path, {'tier': args.tier, 'seconds': seconds, 'skill': skill, 'styles': styles, 'results': results})
    report(results, args.tier)


def report(results, tier):
    print(f'Tier {tier}, {len(results["everything"])} unseen fights each, on the same seeds')
    print(f'{"":20} score rounds damage  died | per minute: air dash strike climb swing | hover  range')
    for name, rows in results.items():
        minutes = sum(row['seconds'] for row in rows) / 60
        rate = {key: sum(row[key] for row in rows) / minutes for key in ('air_dashes', 'strikes', 'climbs', 'swings')}
        print(f'{name:20} {mean(rows):5.2f}  {mean(rows, "rounds"):5.2f} {mean(rows, "damage"):6.1f}  {mean(rows, "died"):4.0%} |'
              f'             {rate["air_dashes"]:8.1f} {rate["strikes"]:6.1f} {rate["climbs"]:5.1f} {rate["swings"]:5.1f} |'
              f' {mean(rows, "hover"):5.0%} {mean(rows, "nearest"):5.0f} m')
    full = results['everything']
    margin = MARGIN * mean(full)
    needs = {}
    for name in ('no air dash', 'no strikes', 'dash taken away', 'untrained'):
        middle, low, high = gap(full, results[name])
        needs[name] = 'needed' if low > margin else 'spare' if high < margin else 'unclear'
        print(f'everything beats {name:20} by {middle:+.2f}  (95% {low:+.2f} to {high:+.2f})   {needs[name]}')
    dash, moves = needs['no air dash'], needs['no strikes']
    print(f'A gap under {margin:.2f} is too small to matter.')
    if 'unclear' in (dash, moves):
        print('VERDICT  Not settled. Run more fights.')
    elif dash == 'needed' and moves == 'spare':
        print('VERDICT  The air dash still dominates: it is needed, and strikes are not.')
    elif dash == 'needed':
        print('VERDICT  Both matter. Compare the two gaps for which matters more.')
    elif moves == 'needed':
        print('VERDICT  Strikes dominate: they are needed, and the air dash is not.')
    else:
        print('VERDICT  This pilot can do without either.')


def check(args):
    """Play the same fights in the fast game and in the real one."""
    fights = [(SPACES[i % 3], TEST_SEEDS + i) for i in range(args.fights)]
    ways = {'real': True, 'real again': True, 'fast': False}
    with ThreadPoolExecutor(WORKERS) as pool:
        jobs = {way: [pool.submit(fight, {}, 'none', args.seconds, args.tier, args.skill, *each, full)
                      for each in fights] for way, full in ways.items()}
        rows = {way: [job.result() for job in played] for way, played in jobs.items()}
    # The real game does not always repeat itself, so that is the bar to meet.
    same = {way: sum(a == b for a, b in zip(rows['real'], rows[way])) for way in ways}
    print(f'The real game repeats itself in {same["real again"]} of {len(fights)} fights')
    print(f'The fast game matches it in     {same["fast"]} of {len(fights)} fights')
    for way in ways:
        print(f'{way:12} score {mean(rows[way]):.2f}   damage {mean(rows[way], "damage"):.1f}   kills {mean(rows[way], "kills"):.1f}')
    middle, low, high = gap(rows['real'], rows['fast'])
    print(f'The real game scores {middle:+.2f} more  (95% {low:+.2f} to {high:+.2f})')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('action', choices=['train', 'test', 'check'])
    parser.add_argument('folder', type=Path, nargs='?')
    parser.add_argument('--tier', type=int, default=3, choices=range(6))
    parser.add_argument('--skill', default='Experienced', choices=['Average', 'Experienced', 'Expert'],
                        help='how well the pilot sees and aims. Testing uses the one it trained with')
    parser.add_argument('--seconds', type=int, default=60, help='length of a training fight')
    parser.add_argument('--generations', type=int, default=8)
    parser.add_argument('--population', type=int, default=12)
    parser.add_argument('--fights', type=int, default=48, help='test fights for each pilot')
    args = parser.parse_args()
    if args.population < 4 or args.fights < 3 or args.fights % 3 or args.seconds < 10:
        parser.error('Use a population of 4 or more, fights in threes and at least 10 seconds')
    training_copy()
    atexit.register(close_players)
    if args.action == 'check':
        return check(args)
    if not args.folder:
        parser.error('Name a folder to keep the results in')
    args.folder.mkdir(parents=True, exist_ok=True)
    (train if args.action == 'train' else test)(args.folder, args)


if __name__ == '__main__':
    main()
