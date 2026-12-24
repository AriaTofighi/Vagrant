"""Run a set of fresh pilot attempts and verify each replay."""
import argparse
import json
from pathlib import Path
import subprocess

from arena_highlights import load


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('--godot', default='godot')
    parser.add_argument('--goal', type=int, default=3)
    parser.add_argument('--tier', type=int, default=0)
    parser.add_argument('--profile', choices=['average', 'experienced', 'expert', 'reference',
                                              'imitation_average', 'imitation', 'imitation_expert'],
                        default='experienced')
    parser.add_argument('--require-clear', action='store_true',
                        help='Also fail if any pilot does not reach its goal.')
    parser.add_argument('--seeds', nargs='+', type=int, default=[5, 14, 31])
    args = parser.parse_args()
    args.folder.mkdir(exist_ok=True, parents=True)
    cmd = [args.godot, '--headless', '--path', Path(__file__).resolve().parents[1] / 'godot',
           '--fixed-fps', '10', '--script', 'res://tools/pilot_demo.gd', '--']
    cleared = 0
    for seed in args.seeds:
        base = args.folder.resolve() / f'tier{args.tier}-seed{seed}'
        for mode in ['run', 'replay']:
            options = [str(seed), str(args.goal), str(args.tier), args.profile] if mode == 'run' else []
            log = base.with_suffix(f'.{mode}.log')
            with log.open('x') as output:
                result = subprocess.run(cmd + [mode, base, *options],
                                        stdout=output, stderr=subprocess.STDOUT)
            data = log.read_text()
            summary = [line for line in data.splitlines() if line.startswith('END ')]
            if (result.returncode not in (0, 1) or len(summary) != 1 or 'ERROR:' in data
                    or (mode == 'replay' and summary != original)):
                print(f'Invalid run or replay mismatch. See {log}')
                raise SystemExit(2)
            original = summary
        rounds = load(base.with_suffix('.csv'))
        rows = [r for each in rounds.values() for r in each]
        last = json.loads(base.with_suffix('.json').read_text(encoding='utf-8'))
        cleared += result.returncode == 0
        print(f"{last['profile']}   seed {seed}   cleared {int(last['cleared'])}   kills {int(last['kills'])}   "
              f"peak crowd {int(max(r['visible'] for r in rows))}   "
              f"hits {last['hits']/max(1,last['shots']):.1%}   {summary[0]}", flush=True)
    print(f'Cleared {args.goal} rounds in {cleared}/{len(args.seeds)} runs')
    if args.require_clear and cleared != len(args.seeds):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
