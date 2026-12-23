"""Slipstream. A 48-bar atmospheric loop. Requires NumPy, SciPy and FFmpeg.

python art/score.py            all three layers
python art/score.py layers     only the two that build with speed and danger

The layers are as long as the main loop and play in step with it.
"""
from pathlib import Path
import subprocess
import sys

import numpy as np
from scipy.signal import butter, sosfilt

RATE = 48000
BEAT = RATE * 60 // 128
SIZE = 48 * 4 * BEAT
tau = 2 * np.pi
rng = np.random.default_rng(716)
field = np.zeros((SIZE, 2), 'f')
rhythm = np.zeros_like(field)


def place(track, beat, wave, gain, pan=0):
    # Let long releases carry over into the next lap.
    start = round(beat * BEAT) % SIZE
    stereo = wave[:, None] * gain * np.sqrt([1-pan, 1+pan])
    n = min(SIZE-start, len(wave))
    track[start:start+n] += stereo[:n]
    track[:len(wave)-n] += stereo[n:]


def haze(beat, key, pan, level):
    t = np.arange(24 * BEAT) / RATE
    p = tau * 440 * 2**((key-69)/12) * t
    drift = np.sin(tau * t / 7 + key)
    wave = np.sin(p + .58*drift) + .58*np.sin(p*1.002 - .32*drift)
    wave += (.19 + .12*drift)*np.sin(2*p) + .08*np.sin(3*p)
    # Eight-beat overlaps soften each change in harmony.
    fade = np.minimum(1, np.minimum(t, t[-1]-t) / (8*BEAT/RATE))
    place(field, beat-4, wave * np.sin(fade*np.pi/2)**2, level, pan)


# Common tones stay in place as the upper harmonies gradually open and close.
clouds = [(45, 52, 59), (45, 52, 60), (45, 55, 60), (45, 55, 62),
          (45, 52, 62), (45, 52, 59), (45, 53, 60), (45, 52, 60),
          (45, 50, 57), (45, 52, 59), (45, 55, 62), (45, 52, 62)]
for i, chord in enumerate(clouds):
    for j, key in enumerate(chord):
        haze(16*i, key, [.05, -.54, .58][j], [.072, .077, .053][j])

# A low, muted kick and a single bass pitch provide motion without a lead.
t = np.arange(BEAT) / RATE
kick = np.sin(tau*(53*t - 1.15*np.exp(-44*t))) * np.exp(-13*t)
kick *= 1-np.exp(-600*t)
p = tau*55*t
bass = np.tanh(np.sin(p) + .48*np.sin(2*p) + .19*np.sin(3*p))
bass *= (1-np.exp(-65*t))*np.exp(-9*t)*(1-(t/t[-1])**4)
filt = butter(2, [1100, 4300], 'bandpass', fs=RATE, output='sos')
for bar in range(48):
    b = 4*bar
    depth = .5 - .5*np.cos(tau*bar/24)
    for j in range(4):
        if j % 2 == 0 or 8 <= bar < 20 or 32 <= bar < 44:
            place(rhythm, b+j, kick, .35 if j % 2 == 0 else .17)
        place(rhythm, b+j+.5, bass, (.15 + depth*.065) * (1 if j%2 == 0 else .72))
    if 21 <= bar < 25 or bar >= 46:
        continue
    for j in (1, 3):
        noise = sosfilt(filt, rng.standard_normal(len(t)))
        brush = noise * (1-np.exp(-240*t)) * np.exp(-25*t)
        place(rhythm, b+j, brush, .088, -.27 if j == 1 else .27)

# Diffuse reflections stay behind the dry pulse.
mix = rhythm + field
for seconds, gain in [(.073, .18), (.139, .12), (.41, .09)]:
    mix += gain*np.roll(field[:, ::-1], round(seconds*RATE), axis=0)
mix *= min(.82/np.max(abs(mix)), .128/np.sqrt(np.mean(mix**2)))
folder = Path(__file__).resolve().parents[1]/'godot/audio'
folder.mkdir(exist_ok=True)


def write(name, wave):
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'f32le', '-ar', str(RATE),
                    '-ac', '2', '-i', '-', '-c:a', 'libvorbis', '-q:a', '6', str(folder/name)],
                   input=wave.astype('<f4').tobytes(), check=True)


if 'layers' not in sys.argv:
    write('slipstream.ogg', mix)


def level(track, loud):
    return track * min(.7/np.max(abs(track)), loud/np.sqrt(np.mean(track**2)))


# Speed. Muted sixteenths follow the harmony, with a soft shaker on top. Both
# stay out of 1-4 kHz, where the attack warnings sit.
speed = np.zeros((SIZE, 2), 'f')
t = np.arange(BEAT) / RATE
air = butter(2, [7000, 11000], 'bandpass', fs=RATE, output='sos')
dull = butter(4, 900, 'lowpass', fs=RATE, output='sos')
for step in range(48*16):
    chord = clouds[step//64]
    key = chord[[0, 1, 2, 1, 0, 2, 1, 2][step % 8]] + (12 if step % 16 in (6, 14) else 0)
    p = tau * 440 * 2**((key-69)/12) * t
    pluck = np.sin(p) + .5*np.sin(2*p)*np.exp(-20*t) + .2*np.sin(3*p)*np.exp(-30*t)
    pluck = sosfilt(dull, pluck * (1-np.exp(-400*t)) * np.exp(-11*t))
    accent = 1 if step % 4 == 0 else (.8 if step % 4 == 2 else .55)
    place(speed, step/4, pluck, .2*accent, .45 if step % 2 else -.45)
    shaker = sosfilt(air, rng.standard_normal(len(t))) * (1-np.exp(-300*t)) * np.exp(-42*t)
    place(speed, step/4, shaker, .12*accent, -.2 if step % 2 else .2)
write('slipstream_speed.ogg', level(speed, .07))

# Danger. A low, uneven pattern of drums over a growling root.
danger = np.zeros((SIZE, 2), 'f')
long = np.arange(2*BEAT) / RATE
drum = np.sin(tau*(62*long - 1.7*np.exp(-30*long))) * np.exp(-7*long)
drum += .22*sosfilt(dull, rng.standard_normal(len(long))) * np.exp(-26*long)
drum *= 1-np.exp(-900*long)
high = np.sin(tau*(104*long - 1.2*np.exp(-36*long))) * np.exp(-10*long) * (1-np.exp(-900*long))
for bar in range(48):
    for at, gain in [(0, 1), (.75, .6), (1.5, .85), (2.75, .6), (3.25, .5)]:
        place(danger, 4*bar+at, drum, .42*gain)
    for at in ([2.25, 3.5, 3.75] if bar % 2 else [2.25, 3.75]):
        place(danger, 4*bar+at, high, .24, .35 if at > 3 else -.35)
    for j in range(8):
        root = 41 if bar % 8 == 7 else 33
        p = tau * 440 * 2**((root-69)/12) * t
        growl = np.tanh(2.4*(np.sin(p) + .6*np.sin(2.01*p) + .35*np.sin(3*p)))
        growl = sosfilt(dull, growl) * (1-np.exp(-90*t)) * np.exp(-6*t) * (1-(t/t[-1])**4)
        place(danger, 4*bar+j*.5, growl, .16 if j % 2 else .22)
write('slipstream_danger.ogg', level(danger, .1))
