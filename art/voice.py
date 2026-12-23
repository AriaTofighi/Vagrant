"""Synthesize the Landlord's voice: spoken syllables over a cheap intercom.

The game strings these together to match the length of each line, so nothing
here is a real word.
"""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, lfilter, sosfilt

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "godot/audio"
rng = np.random.default_rng(1906)
line = butter(3, [330, 3300], "bandpass", fs=RATE, output="sos")

# First three formants of an elderly, rather nasal speaker.
VOWELS = {"a": (720, 1180, 2500), "e": (520, 1750, 2480), "i": (310, 2150, 2900),
          "o": (460, 860, 2400), "u": (340, 980, 2250), "er": (500, 1380, 1720)}
# Onset: length of the noise, its band, and whether the mouth closes first.
ONSETS = {"p": (.012, 500, 1800, .02), "t": (.018, 2200, 6000, .02), "k": (.022, 1100, 2800, .02),
          "s": (.055, 2600, 7000, 0), "m": (0, 0, 0, .035), "l": (0, 0, 0, .018)}


def formant(x, centre, width):
    r = np.exp(-np.pi * width / RATE)
    theta = 2 * np.pi * centre / RATE
    return lfilter([1 - r], [1, -2 * r * np.cos(theta), r * r], x)


def syllable(number, onset, start, end, length):
    t = np.arange(round(length * RATE)) / RATE
    glide = t / length
    pitch = 128 * (1.06 - .16 * glide) * (1 + .012 * np.sin(2 * np.pi * 5.6 * t + number))
    phase = np.cumsum(pitch) / RATE
    # A soft pulse with a little breath behind it.
    source = np.exp(-9 * (phase % 1)) - .11 + .035 * rng.standard_normal(len(t))
    voice = np.zeros(len(t))
    for i, width in enumerate((90, 120, 190)):
        a = formant(source, VOWELS[start][i], width)
        b = formant(source, VOWELS[end][i], width)
        voice += (a * (1 - glide) + b * glide) * (1, .8, .42)[i]
    voice /= max(abs(voice))
    burst, low, high, shut = ONSETS[onset]
    voice *= np.clip((t - shut * .4) / .016, 0, 1) * np.clip((length - t) / .045, 0, 1)
    if onset in "ml":
        voice[:round(shut * RATE)] *= .4
    if burst:
        n = round(burst * RATE)
        noise = sosfilt(butter(2, [low, high], "bandpass", fs=RATE, output="sos"), rng.standard_normal(n))
        noise *= np.hanning(n) / max(abs(noise))
        voice = np.concatenate([noise * .34, voice])
    # The speaker is small, and turned up too far.
    voice = sosfilt(line, np.tanh(2.4 * voice))
    voice = np.round(voice * 90) / 90
    voice[-200:] *= np.linspace(1, 0, 200)
    sf.write(OUT / f"voice{number}.wav", .8 * voice / max(abs(voice)), RATE, subtype="PCM_16")


for i, spec in enumerate([
        ("p", "a", "er", .13), ("t", "e", "i", .11), ("k", "o", "u", .13), ("s", "i", "i", .10),
        ("m", "er", "a", .14), ("l", "e", "er", .12), ("t", "o", "er", .12), ("p", "u", "i", .12),
        ("k", "a", "i", .14), ("m", "i", "er", .12), ("s", "a", "o", .12), ("l", "o", "u", .14)]):
    syllable(i + 1, *spec)
