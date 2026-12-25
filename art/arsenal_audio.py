"""Render the Blaster's sounds and the legacy darts. Run python art/arsenal_audio.py.

Shares the layers in weapon_audio.py, with its own seed, so neither script
changes the other's output.
"""
import numpy as np

import weapon_audio as kit
from weapon_audio import TAU, Sound, band

kit.rng = np.random.default_rng(40417)


def sweep(s, start, level, high, low, glide, decay, wobble=0, depth=0):
    """A tone that falls from high to low, with optional frequency wobble."""
    t = s.time(start)
    hz = low + (high - low) * np.exp(-t / glide)
    if depth:
        hz = hz + depth * np.sin(TAU * wobble * t)
    phase = np.cumsum(hz) / kit.RATE
    s.wave[-len(t):] += level * np.sin(TAU * phase) * np.exp(-t / decay) * (1 - np.exp(-t / .0004))


def dart(index):
    # A dry snap with a falling chirp. Short enough to stay clear at 12 a second.
    s = Sound(.20)
    bend = kit.rng.uniform(.94, 1.06)
    s.hiss(0, .85, 1700, 11500, .006)
    s.hiss(.001, .5, 240, 900, .016)
    sweep(s, 0, .62, 3100 * bend, 620 * bend, .013, .030)
    sweep(s, .002, .34, 4700 * bend, 1240 * bend, .010, .022)
    s.pluck(.0005, .95, 118 * bend, .024, 90, .003)
    s.save("dart" + str(index), 1.05)


def orb(index):
    # Capacitor thump, then a rising throb as the orb leaves.
    s = Sound(.55)
    bend = kit.rng.uniform(.95, 1.05)
    s.pluck(0, 1.35, 58 * bend, .085, 120, .006)
    s.hiss(0, .8, 300, 5200, .018)
    s.hiss(.004, .5, 60, 240, .08, .003)
    sweep(s, .003, .7, 980 * bend, 170 * bend, .045, .10, 38, 26)
    sweep(s, .008, .33, 1950 * bend, 420 * bend, .05, .085, 51, 60)
    s.metal(.13, .20, 340 * bend, .03)
    s.save("orb" + str(index), 1.1)


def burst(index):
    # A deep hit with a crackling electric tail.
    s = Sound(.95)
    bend = kit.rng.uniform(.93, 1.07)
    s.pluck(0, 1.7, 44 * bend, .15, 95, .010)
    s.hiss(0, 1.15, 180, 6800, .034)
    s.hiss(.006, .85, 45, 190, .19, .005)
    sweep(s, .002, .55, 1400 * bend, 90 * bend, .06, .16, 29, 40)
    for at in np.sort(kit.rng.uniform(.03, .46, 26)):
        s.hiss(at, .55 * np.exp(-at / .22) * kit.rng.uniform(.4, 1), 2400, 11000, .0028)
    front = band(s.wave, 150, 3200)
    t = s.time(0)
    for delay, gain in [(.031, .24), (.068, .17), (.12, .11)]:
        s.wave += gain * kit.sample(front, t - delay)
    s.save("burst" + str(index), 1.15)


if __name__ == "__main__":
    for n in range(1, 5):
        dart(n)
    for n in range(1, 4):
        orb(n)
        burst(n)
