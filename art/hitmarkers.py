"""Render dry, centred hit confirmations from short mechanical impulses."""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

RATE = 48000
ART = Path(__file__).resolve().parent
OUT = ART.parent / "godot/audio"
OUT.mkdir(exist_ok=True)
rng = np.random.default_rng(417)
action = sf.read(ART / "foley/rack.wav")[0]
marker = butter(2, [720, 9500], "bandpass", fs=RATE, output="sos")


def strike(t, offset, decay):
    # Cut a single dry contact from the recorded bolt. Vary the cut by < 1 ms.
    at = round(offset * RATE) + rng.integers(0, 44)
    return action[at:at + len(t)] * np.exp(-t / decay)


def render(name, length, contacts):
    x = np.zeros(round(length * RATE))
    for start, offset, decay, gain in contacts:
        at = round(start * RATE)
        t = np.arange(len(x) - at) / RATE
        x[at:] += gain * strike(t, offset, decay)
    x = sosfilt(marker, np.tanh(x))
    x[-240:] *= np.linspace(1, 0, 240)
    # Leave the first 12 ms for the muzzle crack, including during rapid fire.
    x = np.pad(x, (round(.012 * RATE), 0))
    sf.write(OUT / (name + ".wav"), .89 * x / max(abs(x)), RATE, subtype="PCM_16")


# Use the two mechanical stops. Rhythm distinguishes the confirmations.
click = [(0, .097, .005, 1)]
for i in range(1, 7):
    render(f"hit{i}", .032, click)
for i in range(1, 5):
    render(f"core{i}", .064, click + [(.031, .378, .005, 1)])
for i in range(1, 4):
    render(f"kill{i}", .092, [(0, .367, .016, 1.25), (.012, .094, .009, .85)])
