"""Render the three original stereo cues for the Solo fly-in. NumPy, SciPy, SoundFile."""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 48000
OUT = Path(__file__).resolve().parents[1] / "godot" / "audio"
TAU = 2 * np.pi


def time(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def tone(t, hz, phase=0):
    return np.sin(TAU * hz * t + phase)


def arc(t, center, width):
    return np.exp(-.5 * ((t - center) / width) ** 2)


def decay(t, attack, tail):
    env = -np.expm1(-t / attack) * np.exp(-t / tail)
    return env / env.max()


class Cue:
    def __init__(self, length, seed):
        self.rng = np.random.default_rng(seed)
        self.t = time(length)
        self.mix = np.zeros((len(self.t), 2))

    def add(self, at, x, pan=0):
        i = round(at * RATE)
        n = min(len(x), len(self.mix) - i)
        self.mix[i:i+n] += x[:n, None] * np.sqrt([1 - pan, 1 + pan])

    def noise(self, t, low, high):
        filt = butter(3, [low, high], fs=RATE, btype="bandpass", output="sos")
        x = sosfilt(filt, self.rng.standard_normal(len(t) + RATE // 4))[RATE // 4:]
        return x / x.std()

    def scatter(self, start, stop, count, gain, reverse=False):
        # Short grains of the same A/E partials as Slipstream. Their stereo
        # spread collapses toward the center as the projection closes.
        for i in range(count):
            u = (i + self.rng.random()) / count
            at = start + (stop - start) * (1 - (1 - u) ** 1.4)
            hz = self.rng.choice([660, 880, 1320, 1760, 2640]) * self.rng.uniform(.986, 1.014)
            length = self.rng.uniform(.009, .037)
            t = time(6 * length)
            grain = tone(t, hz) + .3 * self.noise(t, hz * .8, hz * 1.3)
            grain *= decay(t, .002, length) * gain * self.rng.uniform(.35, 1)
            self.add(at, grain[::-1] if reverse else grain, self.rng.uniform(-1, 1) * (1 - .7 * u))

    def render(self, name, space, fade=.09):
        # Early taps and a diffuse stereo tail. Keep the low impact dry.
        dry = self.mix.mean(axis=1)
        dry = sosfilt(butter(2, 320, fs=RATE, btype="highpass", output="sos"), dry)
        t = time(1.3)
        for side in range(2):
            tail = self.noise(t, 380, 5700) * decay(t, .045, .19)
            tail *= space / np.linalg.norm(tail)
            for delay, level in [(.021, .13), (.041, -.08), (.086, .055)]:
                tail[round((delay + side * .006) * RATE)] += level
            self.mix[:, side] += fftconvolve(dry, tail)[:len(dry)]
        x = sosfilt(butter(2, 31, fs=RATE, btype="highpass", output="sos"), self.mix, axis=0)
        x = np.tanh(x * .88)
        n = round(fade * RATE)
        x[-n:] *= np.cos(np.linspace(0, np.pi / 2, n))[:, None] ** 2
        x[:48] *= np.linspace(0, 1, 48)[:, None]
        sf.write(OUT / f"{name}.wav", .88 * x / np.max(np.abs(x)), RATE, "PCM_16")


def descent():
    c = Cue(2.18, 871)
    t = c.t
    # A soft response to the card, then the lens passes through two broad
    # layers of air. Both sides share a low, slowly falling pressure wave.
    c.add(0, .28 * tone(t, 110) * decay(t, .012, .19))
    c.add(0, .19 * tone(t, 440, .33 * tone(t, 1.8)) * decay(t, .008, .29))
    c.add(0, .31 * tone(t, 66, -TAU * 6 * (t-1.15)**2) * arc(t, 1.37, .39))
    c.add(0, .27 * c.noise(t, 85, 240) * arc(t, 1.38, .39))
    for side in (-1, 1):
        c.add(0, .095 * c.noise(t, 780, 3100) * arc(t, .98 + side * .13, .37), .82 * side)
        c.add(0, .14 * c.noise(t, 270, 810) * arc(t, 1.47 + side * .074, .27), .7 * side)
        c.add(0, .085 * tone(t, 329.63 + side * .7) * arc(t, .89, .38), .8 * side)
    c.scatter(.20, 1.69, 34, .072, reverse=True)
    c.render("descent", .11, .22)


def assemble():
    c = Cue(1.09, 523)
    t = c.t
    # Start at the foot ring, then draw the energy inward. A short pocket
    # of silence before the suit locks makes the hit read at low volume.
    c.add(0, .32 * tone(t, 110) * decay(t, .007, .13))
    c.add(0, .23 * c.noise(t, 460, 1700) * decay(t, .012, .065))
    for side in (-1, 1):
        pan = side * .72
        c.add(0, .12 * c.noise(t, 1600, 6500) * arc(t, .93, .15), pan)
        c.add(0, .24 * c.noise(t, 180, 740) * arc(t, .86, .21), pan)
        for hz, level in [(220, .21), (660, .083), (880, .055)]:
            # Slightly detuned partials converge on a common pitch.
            phase = side * TAU * (1 - t)**3 * (hz / 160)
            c.add(0, level * tone(t, hz, phase) * arc(t, .84, .255), pan)
    c.scatter(.07, .93, 22, .16)
    c.render("assemble", .09, .095)


def materialize():
    c = Cue(1.55, 135)
    t = c.t
    # Center the weight and saturate the second harmonic for small speakers.
    phase = TAU * (55 * t - 1.18 * np.exp(-t * 68))
    c.add(0, (1.32 * np.sin(phase) + .49 * np.sin(2 * phase)) * decay(t, .003, .108))
    c.add(0, .46 * c.noise(t, 90, 310) * decay(t, .002, .067))
    c.add(0, .40 * c.noise(t, 430, 1550) * decay(t, .0006, .023))
    # Two halves of a mechanical catch, followed by a wider glassy bloom.
    for at, pan, level in [(0, -.17, .47), (.038, .31, .26)]:
        c.add(at, level * c.noise(t, 1250, 8400) * decay(t, .0004, .008), pan)
        for hz, gain in [(322, .75), (901, .53), (1873, .32), (3790, .17)]:
            c.add(at, level * gain * tone(t, hz) * decay(t, .0007, .026), pan)
    for side in (-1, 1):
        c.add(.017, .115 * c.noise(t, 1100, 5100) * decay(t, .026, .088), side * .82)
        for hz, level, tail in [(220, .16, .25), (660, .13, .31), (880, .076, .22), (1760, .04, .14)]:
            c.add(.011, level * tone(t, hz + side * .66) * decay(t, .014, tail), side * .78)
    c.scatter(.064, .32, 10, .07)
    c.render("materialize", .19, .23)


if __name__ == "__main__":
    descent()
    assemble()
    materialize()
