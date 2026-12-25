"""Render the Bow's sounds. Run python art/bow_audio.py.

Shares the layers in weapon_audio.py, with its own seed, so neither script
changes the other's output.
"""
import numpy as np

import weapon_audio as kit
from weapon_audio import TAU, Sound

kit.rng = np.random.default_rng(51903)


def draw():
    # Wood and string under load: small slips that crowd together and rise.
    s = Sound(.68)
    at = .01
    while at < .58:
        t = at / .6
        s.pluck(at, .25 + .4 * t, kit.rng.uniform(240, 300) * (1 + .9 * t), .012, 60, .003)
        s.hiss(at, .16 + .2 * t, 900, 4200, .003)
        at += kit.rng.uniform(.6, 1.4) * (.042 - .026 * t)
    t = s.time(0)
    s.wave += .16 * np.sin(TAU * (92 * t + 60 * t**2)) * np.clip(t / .5, 0, 1) * np.clip((.64 - t) / .06, 0, 1)
    s.save("bow_draw", .9)


def full():
    # A bright tick that says the string is as far back as it goes.
    s = Sound(.22)
    s.metal(0, .8, 1180, .035)
    s.pluck(.001, .5, 2360, .05)
    s.pluck(0, .7, 190, .018)
    s.save("bow_full", 1)


def nock():
    s = Sound(.14)
    s.pluck(0, .9, 520, .014, 160, .002)
    s.hiss(0, .5, 1800, 8000, .003)
    s.pluck(.018, .5, 880, .02)
    s.save("bow_nock", 1)


def loose(index):
    # The string's slap, the limbs' thump, then a hum and the arrow's rush.
    s = Sound(.55)
    bend = kit.rng.uniform(.95, 1.05)
    s.hiss(0, 1.1, 1300, 9800, .005)
    s.pluck(0, 1.7, 74 * bend, .055, 130, .006)
    s.pluck(.0008, 1.0, 168 * bend, .075, 110, .008)
    s.pluck(.001, .42, 338 * bend, .11, 60, .01)
    s.pluck(.001, .2, 511 * bend, .09)
    s.hiss(.008, .75, 700, 4600, .055, .012)
    s.hiss(.03, .28, 2400, 9000, .09, .02)
    s.save("bow" + str(index), 1.2)


def thud(index):
    # A deep knock, then the shaft shivering.
    s = Sound(.42)
    bend = kit.rng.uniform(.92, 1.08)
    s.pluck(0, 1.7, 88 * bend, .038, 150, .004)
    s.hiss(0, 1.0, 500, 7000, .006)
    s.hiss(.001, .6, 120, 700, .022)
    t = s.time(.012)
    hum = np.sin(TAU * 232 * bend * t) + .5 * np.sin(TAU * 471 * bend * t)
    s.wave[-len(t):] += .34 * hum * np.exp(-t / .075) * (.55 + .45 * np.sin(TAU * 31 * t))
    s.save("arrow" + str(index), 1.15)


if __name__ == "__main__":
    draw()
    full()
    nock()
    for n in range(1, 4):
        loose(n)
        thud(n)
