"""Render Vagrant's weapon and impact library with NumPy, SciPy and SoundFile.

Run with python art/weapon_audio.py. Each layer starts relative to the game
event, so variations need no timers in the playback code. Durations in seconds.
"""
from pathlib import Path

import numpy as np
from scipy import signal
import soundfile as sf

OUTPUT = Path(__file__).resolve().parents[1] / "godot/audio"
RATE = 48000
TAU = 2 * np.pi
rng = np.random.default_rng(86219)
FOLEY = Path(__file__).resolve().parent / "foley"
REPORT = sf.read(FOLEY / "report.wav")[0]
CARBINE = sf.read(FOLEY / "carbine.wav")[0]
SHOTGUN = sf.read(FOLEY / "shotgun.wav")[0]
RANGE = sf.read(FOLEY / "range.wav")[0]
RACK = sf.read(FOLEY / "rack.wav")[0]


def band(x, low, high):
    sos = signal.butter(2, [low, high], btype="bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def sample(raw, t, speed=1):
    return np.interp(t * RATE * speed, np.arange(len(raw)), raw, left=0, right=0)


class Sound:
    def __init__(self, duration):
        self.wave = np.zeros(round(duration * RATE))

    def time(self, start):
        return np.arange(len(self.wave) - round(start * RATE)) / RATE

    def hiss(self, start, level, low, high, decay, attack=.00015):
        t = self.time(start)
        x = band(rng.normal(size=len(t)), low, high)
        envelope = (1 - np.exp(-t / attack)) * np.exp(-t / decay)
        self.wave[-len(t):] += x * envelope * level / np.std(x)

    def pluck(self, start, level, hz, decay, bend=0, glide=.008):
        t = self.time(start)
        phase = hz * t + bend * glide * (1 - np.exp(-t / glide))
        self.wave[-len(t):] += level * np.sin(TAU * phase) * np.exp(-t / decay)

    def metal(self, start, level, hz, decay):
        # Inharmonic partials on the latch. Higher modes die out first.
        for ratio, gain in [(1, .62), (1.63, .35), (2.41, .26), (3.87, .18), (5.2, .1)]:
            self.pluck(start, level * gain, hz * ratio * rng.uniform(.98, 1.02),
                       decay / ratio**.65)
        self.hiss(start, level * .64, 800, 9600, .003)
        self.hiss(start, level * .44, 180, 1800, .009)

    def slide(self, start, duration, level):
        # Friction and short catches along the rail.
        self.hiss(start, level, 780, 5000, duration * .48, duration * .19)
        for pos in rng.uniform(.02, .96, 12):
            self.hiss(start + pos * duration, level * rng.uniform(.25, .8),
                      2600, 10300, .0015)

    def save(self, name, drive=1):
        x = band(np.tanh(self.wave * drive), 32, 14500)
        x.T[..., -960:] *= np.linspace(1, 0, 960)**2
        x *= 10**(-1 / 20) / np.max(np.abs(x))
        sf.write(OUTPUT / (name + ".wav"), x, RATE, subtype="PCM_16")


def discharge(shotgun, index):
    s = Sound(.62 if shotgun else .32)
    t = s.time(0)
    # Keep the close mic centred. Give the two guns different attacks, and
    # leave space for the bolt to cut through between carbine rounds.
    if shotgun:
        close = sample(SHOTGUN, t, rng.uniform(.79, .87))
        body = sample(RANGE, t + .019, rng.uniform(.74, .84))
        s.wave += 2.1 * band(close, 70, 11200) * np.exp(-t / .098)
        s.wave += 2.0 * band(body, 48, 1200)
        s.hiss(.002, .88, 48, 155, .095, .003)
        s.hiss(.004, .44, 140, 450, .063)
        s.pluck(.001, 1.22, rng.uniform(56, 65), .044, 66, .004)
    else:
        close = sample(REPORT, t + .0016, rng.uniform(.86, .94))
        crack = sample(CARBINE[:, index % 2], t, rng.uniform(.91, 1.02))
        s.wave += 1.95 * band(close, 65, 12800) * np.clip((.06 - t) / .022, 0, 1)
        s.wave += 1.08 * band(crack, 1200, 12000) * np.exp(-t / .025)
        s.hiss(.001, .46, 130, 490, .034)
        s.hiss(.004, .48, 54, 145, .055, .003)
        s.pluck(.0006, 1.05, rng.uniform(78, 87), .029, 78, .003)
    # Short copies of the shot bounce off the deck and nearby walls.
    front = band(s.wave, 170, 4900)
    for delay, gain in [(.009, .32), (.027, .23), (.052, .16)]:
        s.wave += gain * sample(front, t - delay * rng.uniform(.85, 1.15))
    s.save(("blast" if shotgun else "shot") + str(index), 1.08)


def reflections(index):
    # Let the outdoor stereo reflections spread out behind the direct sound.
    s = Sound(1.05)
    t = s.time(0) - rng.uniform(.045, .065)
    speed = rng.uniform(.76, .87)
    s.wave = np.column_stack([sample(channel, t + .085, speed) for channel in CARBINE.T])
    s.wave *= (.64 * np.clip(t / .026, 0, 1) * np.exp(-t / .26))[:, None]
    for side in range(2):
        far = sample(RANGE, t - rng.uniform(.012, .032), rng.uniform(.81, .90))
        s.wave[:, side] += .62 * band(far, 95, 2400)
    s.save("echo" + str(index), 1.25)


def mechanisms():
    # Use short sections of the two stops for the faster carbine action.
    back = RACK[round(.075 * RATE):round(.185 * RATE)]
    forward = RACK[round(.36 * RATE):]
    for i in range(1, 4):
        s = Sound(.14)
        t = s.time(0)
        s.wave += sample(back, t - .024, 1.32)
        s.wave += sample(forward, t - rng.uniform(.058, .065), 1.15)
        s.metal(.068, .52, rng.uniform(410, 480), .014)
        s.save("action" + str(i))
    # Split the recorded action at rest so each stop follows the lever pose.
    for name, raw, stop in [("lever", RACK[:round(.28 * RATE)], .108),
                            ("chamber", RACK[round(.30 * RATE):], .09)]:
        s = Sound(.41)
        s.wave += 1.35 * sample(raw, s.time(0), .84)
        s.metal(stop, .44, 370, .023)
        s.pluck(stop, .64, 122, .022, 73)
        s.save(name)
    # First contact, travel time, stop pitch, weight of final contact.
    for name, first, travel, stop, weight in [
        ("magout", 1220, .166, 735, .41),
        ("magin", 329, .033, 265, 1.53),
        ("shell", 1140, .074, 672, .95),
        ("equip", 262, .184, 795, .84),
    ]:
        s = Sound(travel + .28)
        s.metal(0, .78, first, .024)
        s.slide(.006, travel, .38)
        s.wave += .72 * weight * sample(forward, s.time(0) - travel, .91)
        s.metal(travel, weight * .68, stop, .027)
        s.pluck(travel, weight * .82, stop * .34, .021, 100)
        s.metal(travel + .019, .34, stop * 1.74, .016)
        s.save(name)
    s = Sound(.16)
    s.wave += sample(back, s.time(0), 1.16)
    s.metal(.021, .6, 810, .009)
    s.save("empty")


def impacts():
    # Use different cuts of steel on steel, without a sustained note.
    for name, offset, decay, low in [
        ("plate", .368, .021, 1450),
        ("armor", .091, .009, 680),
    ]:
        s = Sound(.10)
        t = s.time(0)
        s.wave += band(sample(RACK, t + offset), low, 9500) * np.exp(-t / decay)
        s.hiss(0, .38, 2600, 9200, .0015)
        s.save(name, .68)
    s = Sound(.12)
    s.hiss(0, 1.1, 900, 6700, .005)
    s.hiss(.001, .54, 520, 2100, .009)
    s.save("wall")
    s = Sound(.16)
    s.hiss(0, .52, 2400, 8800, .012)
    s.hiss(.009, .23, 1300, 4300, .023)
    s.save("ricochet")


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for n in range(1, 7):
        discharge(False, n)
        discharge(True, n)
    for n in range(1, 4):
        reflections(n)
    mechanisms()
    impacts()
