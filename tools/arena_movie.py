"""Render selected intervals of a Wave Arena tape. Requires Godot 4.8 and FFmpeg."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

PROJECT = Path(__file__).resolve().parents[1] / 'godot'
HZ = 120
FPS = 60


def render(base, edit, prefix, godot, scale):
    # Godot Movie Maker supplies a synchronized mix even when the GPU cannot
    # keep up. Its window only carries audio. The game has a 1080p SubViewport.
    with tempfile.TemporaryDirectory(dir=prefix.parent) as folder:
        work = Path(folder) / 'godot'
        shutil.copytree(PROJECT, work, ignore=shutil.ignore_patterns(
            'editor', 'export_credentials.cfg', 'mono', 'shader_cache'))
        config = work / 'project.godot'
        lines = config.read_text().splitlines()
        overrides = {'mode': 0, 'viewport_width': 64, 'viewport_height': 36,
                     'min_width': 32, 'min_height': 18}
        for i, line in enumerate(lines):
            for key, value in overrides.items():
                if line.startswith(f'window/size/{key}='):
                    lines[i] = f'window/size/{key}={value}'
        config.write_text('\n'.join(lines) + '\n')
        subprocess.run([godot, '--path', work, '--rendering-method', 'gl_compatibility',
                        '--disable-vsync', '--fixed-fps', str(FPS), '--write-movie',
                        prefix.with_suffix('.avi'), '--script', 'res://tools/wave_arena_demo.gd',
                        '--', 'render', base, edit, prefix.with_suffix('.mjpeg'), str(scale)],
                       check=True)


def encode(cuts, prefix, output):
    total = sum(b - a for a, b in cuts)
    length = total / HZ
    # One setup frame precedes the first command. Keep the native effects in
    # sync at each cut and mix one continuous pass of the original score.
    filters = []
    labels = []
    for i, (a, b) in enumerate(cuts):
        start = a / HZ + 1 / FPS
        duration = (b - a) / HZ
        filters.append(f'[1:a]atrim=start={start}:duration={duration},asetpts=PTS-STARTPTS,'
                       f'afade=t=in:d=0.012,afade=t=out:st={duration-0.02}:d=0.02[s{i}]')
        labels.append(f'[s{i}]')
    filters.append(''.join(labels) + f'concat=n={len(labels)}:v=0:a=1[game]')
    filters.append(f'[2:a]atrim=duration={length},volume=-9dB[ost]')
    filters.append('[game][ost]amix=inputs=2:duration=first:normalize=0,'
                   'alimiter=limit=0.90:level=false:latency=true,'
                   f'afade=t=out:st={max(0,length-0.65)}:d=0.65[out]')
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'warning', '-n',
                    '-f', 'mjpeg', '-framerate', str(FPS), '-i', prefix.with_suffix('.mjpeg'),
                    '-i', prefix.with_suffix('.avi'), '-stream_loop', '-1', '-i',
                    PROJECT / 'audio/slipstream.ogg', '-filter_complex', ';'.join(filters),
                    '-map', '0:v:0', '-map', '[out]', '-vf',
                    f'scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p,'
                    f'fade=out:st={max(0,length-0.35)}:d=0.35',
                    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '17', '-colorspace',
                    'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709',
                    '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart',
                    '-metadata', 'title=Vagrant | Wave Arena', output], check=True)
    probe = subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries',
                                     'stream=codec_type,nb_frames,duration', '-of', 'json', output])
    streams = {s['codec_type']: s for s in json.loads(probe)['streams']}
    if int(streams['video']['nb_frames']) != total // 2 or abs(
            float(streams['audio']['duration']) - length) > 0.05:
        raise RuntimeError(f'Check A/V duration against the edit list ({length} s): {streams}')
    print(f'{output}  {length:g} seconds, 1080p60, stereo')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('base', type=Path, help='recording path without .bin')
    parser.add_argument('edit', type=Path, help='ordered JSON list of [start tick, end tick] ranges')
    parser.add_argument('output', type=Path)
    parser.add_argument('--godot', default='godot')
    parser.add_argument('--scale', type=float, default=1.0)
    parser.add_argument('--from-capture', type=Path, help='reuse .mjpeg and .avi files with this prefix')
    args = parser.parse_args()
    cuts = json.loads(args.edit.read_text())
    previous = 0
    for a, b in cuts:
        if a < previous or b <= a or a % 2 or b % 2:
            parser.error('Use chronological, non-overlapping intervals on even ticks.')
        previous = b
    if not cuts or not 0.5 <= args.scale <= 1.0:
        parser.error('Provide at least one cut and a 3D scale from 0.5 to 1.')
    if args.output.exists():
        parser.error('Choose a new output path.')
    if args.from_capture:
        encode(cuts, args.from_capture, args.output)
        return
    with tempfile.TemporaryDirectory(dir=args.output.resolve().parent) as temp:
        prefix = Path(temp) / 'capture'
        render(args.base.resolve(), args.edit.resolve(), prefix, args.godot, args.scale)
        encode(cuts, prefix, args.output)


if __name__ == '__main__':
    main()
