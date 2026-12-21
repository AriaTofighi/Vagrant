"""Render original Vagrant movement, traversal and threat Foley. Requires NumPy, SciPy and SoundFile."""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

RATE = 48000
OUT = Path(__file__).resolve().parents[1] / "godot" / "audio"
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(58476)
uniform = rng.uniform
tau = 2 * np.pi


def band(n, low, high):
    filt = butter(2, [low, high], fs=RATE, btype="bandpass", output="sos")
    x = sosfilt(filt, rng.standard_normal(n + RATE // 2))[RATE // 2:]
    return x / np.std(x)


def save(name, x):
    x = np.tanh(.48 * x)
    sf.write(OUT / f"{name}.wav", x * (10**(-1/20) / np.max(abs(x))), RATE, "PCM_16")


class Cue:
    def __init__(self, seconds):
        self.mix = np.zeros(round(RATE * seconds))

    def layer(self, start, decay, gain, source, rise=.001):
        i = round(start * RATE)
        t = np.arange(min(len(self.mix) - i, int((rise + 8 * decay) * RATE))) / RATE
        env = -np.expm1(-t / rise) * np.exp(-t / decay)
        if callable(source):
            sound = source(t)
        else:
            sound = band(len(t), *source)
        self.mix[i:i+len(t)] += gain * env / max(env) * sound

    def strike(self, at, pitch, gain, length=.035):
        # Inharmonic modes with a short bright attack and a darker sustain.
        for ratio, weight in [(1, 1), (1.47, .54), (2.69, .36), (4.32, .16)]:
            f = pitch * ratio * uniform(.984, 1.016)
            self.layer(at, length / ratio**.55, gain * weight,
                       lambda t: np.sin(tau*f*t), .0006)
        self.layer(at, .005, gain * .93, (850, 6800), .00025)

    def thump(self, at, pitch, gain):
        self.layer(at, .043, gain, lambda t: np.sin(tau*pitch*(t-.018*np.exp(-t*89))))
        self.layer(at, .034, gain * .45, (68, 265))
        self.layer(at, .014, gain * .36, (410, 1650))

    def scuff(self, at, gain, duration):
        self.layer(at, duration, gain*.55, (185, 730), .02)
        self.layer(at, duration*.74, gain*.32, (780, 4580), .015)
        for delay in uniform(0, duration*1.6, 15):
            self.layer(at+delay, uniform(.002, .012), gain*uniform(.04, .27), (730, 3670))

    def render(self, name):
        # Short, irregular deck reflections.
        x = self.mix.copy()
        for delay, weight in [(.027, .103), (.043, -.074), (.081, .055), (.129, .034)]:
            n = int(delay * RATE)
            x[n:] += weight * self.mix[:-n]
        x[-1440:] *= np.linspace(1, 0, 1440)
        save(name, x)


def boots():
    for kind, count in [("step", 4), ("land", 3)]:
        for i in range(count):
            c = Cue(.43 if kind == "step" else .64)
            c.thump(.001, uniform(82, 110), .87)
            c.scuff(0, .52, uniform(.031, .048))
            c.strike(uniform(.004, .008), uniform(310, 390), .26)
            c.strike(uniform(.052, .087), uniform(910, 1110), .11)
            if kind == "land":
                c.thump(uniform(.022, .049), 58, 1.1)
                c.layer(.014, .112, .36, (39, 145))
                c.scuff(.068, .63, .083)
                c.strike(.113, 472, .22, .066)
            c.render(f"{kind}{i+1}")
    for name in ["roll", "jump", "walljump"]:
        c = Cue(.68)
        c.scuff(0, .94, .134 if name == "roll" else .063)
        c.thump(.027, 108, .78)
        if name == "roll":
            c.thump(.213, 79, 1.12)
            c.scuff(.193, .67, .075)
            c.strike(.245, 627, .28)
        else:
            c.layer(.029, .079, .38, (330, 1160), .062)
            c.strike(.075, 865, .16)
            if name == "walljump":
                c.strike(.002, 255, .82, .073)
                c.layer(.038, .061, .29, (1460, 4310))
        c.render(name)


def traversal():
    c = Cue(.66)
    c.strike(.002, 555, .63)
    c.thump(.006, 118, .92)
    c.layer(.008, .068, .49, (530, 3350))
    c.layer(.015, .082, .34, lambda t: np.sin(tau*(590*t+2500*t*t)), .012)
    for i in range(15):
        c.layer(.021 + .014*i - .00033*i*i, .003, .23-i*.012, (1630, 7300))
    c.render("hook")
    for name, pitch, length in [("anchor", 386, .145), ("release", 713, .025), ("tight", 192, .066)]:
        c = Cue(.86)
        c.strike(0, pitch, .82, length)
        c.strike(.021 if name == "tight" else .043, pitch*1.7, .43, length*.6)
        c.thump(.004, 95, .79)
        if name == "release":
            c.layer(.037, .085, .47, (580, 2940), .021)
            c.layer(.041, .077, .34, lambda t: np.sin(tau*(1460*t-1900*t*t)))
        if name == "tight":
            c.layer(.003, .08, .73, lambda t: np.sin(tau*(143*t-1.6*np.exp(-t*105))))
        c.render(name)
    c = Cue(.78)
    c.thump(.002, 69, 1.28)
    c.layer(0, .036, .68, (670, 5230))
    c.layer(.008, .13, .86, (95, 430), .047)
    c.layer(.011, .083, .62, lambda t: np.sin(tau*(61*t-3*np.exp(-t*63))))
    c.render("boost")


def threats():
    c = Cue(.75)
    c.thump(0, 53, 1.32)
    c.strike(.006, 148, .74, .091)
    c.strike(.043, 466, .38)
    c.layer(.044, .083, .33, (340, 1780))
    c.render("stomp")
    c = Cue(.49)
    c.strike(0, 370, .4)
    c.layer(.006, .096, .47, (780, 2430), .027)
    c.layer(.004, .137, .51, lambda t: np.sin(tau*(327*t+550*t*t)+1.3*np.sin(tau*81*t)), .026)
    c.strike(.24, 278, .29)
    c.render("servo")
    c = Cue(.8)
    c.strike(0, 263, .58)
    for at in [0, .267, .481, .64]:
        c.layer(at, .063, .76, lambda t: np.sin(tau*457*t)+.44*np.sin(tau*691*t), .007)
    c.layer(0, 1.2, .31, (83, 420), .67)
    c.layer(0, 1.2, .65, lambda t: np.sin(tau*(136*t+395*t*t)+.68*np.sin(tau*108*t)), .74)
    c.render("lock")
    c = Cue(.81)
    c.thump(0, 64, 1.6)
    c.strike(.009, 230, .66)
    c.layer(.006, .15, .7, (44, 166), .038)
    c.layer(.015, .153, .53, (310, 1670), .09)
    c.layer(.003, .165, .58, lambda t: np.sin(tau*(337*t-205*t*t)+np.sin(tau*87*t)))
    c.render("dash")
    c = Cue(.51)
    for at in [0, .039, .081]:
        c.layer(at, .049, .71, lambda t: np.sin(tau*(245*t-5*np.exp(-t*29))))
        c.layer(at, .021, .46, (460, 3400))
    c.render("volley")
    c = Cue(.41)
    c.layer(0, .082, .43, (640, 2680), .061)
    c.layer(0, .076, .6, lambda t: np.sin(tau*(948*t-711*t*t)), .075)
    c.render("flyby")
    c = Cue(1.62)
    c.thump(0, 49, 1.5)
    c.layer(0, .24, .74, (37, 185))
    c.layer(.02, .138, .42, (270, 1600))
    for at in uniform(.024, .78, 24):
        c.strike(at, uniform(216, 1420), .55*np.exp(-at*2), uniform(.033, .17))
    c.render("breakup")
    c = Cue(.52)
    c.thump(0, 76, 1.22)
    c.layer(0, .076, .52, (195, 794))
    c.layer(.004, .117, .72, lambda t: np.sin(tau*128*t)+np.sin(tau*143*t))
    c.render("hurt")
    c = Cue(2.3)
    c.strike(0, 176, .84, .42)
    c.strike(.173, 257, .42, .31)
    c.layer(.024, .39, .37, (135, 545))
    c.render("metal")


def loops():
    for name, seconds, low, high in [
        ("wind", 4, 48, 260), ("air", 4, 420, 2360), ("ambient", 10, 91, 520),
        ("slide", 3, 182, 1370), ("strain", 3, 255, 847), ("machine", 6, 64, 175)
    ]:
        n = seconds*RATE
        t = np.arange(n)/RATE

        def noise(a, b):
            # Equal power overlap with the continuation across the loop point.
            x = band(n+12000, a, b)
            theta = np.linspace(0, np.pi/2, 12000)
            x[:12000] = x[:12000]*np.sin(theta)+x[n:]*np.cos(theta)
            return x[:n]

        def pulse(cycles):
            return np.sin(tau*cycles*t/seconds)

        x = noise(low, high)*(.62 + .17*pulse(2) + .09*pulse(5))
        if name == "ambient":
            x += noise(431, 1610)*(.11+.06*pulse(3)) + .04*pulse(1480)
        elif name == "machine":
            x += pulse(312)*.63 + pulse(626)*.4 + pulse(1251)*.17 + noise(637, 1010)*.09
        elif name == "slide":
            # Fabric on the deck, with a low boot scrape. Avoid a regular
            # pulse that sounds like a motor when the player holds a slide.
            cloth = noise(680, 2700)
            sole = noise(65, 220)
            x = (.36*x + .14*cloth + .61*sole) * (1 + .07*pulse(3) + .04*pulse(11))
        elif name == "strain":
            x += np.sin(tau*168*t+2*pulse(7))*.76 + pulse(1012)*(.42+.18*pulse(9))
        else:
            x *= 1+.12*pulse(27)+.06*pulse(53)
        save(name, x)


def movement_rewards():
    # The release latch already has a sharp attack. Let two harmonics ring
    # out above its falling whistle, with a small delay between the notes.
    c = Cue(.52)
    for start, pitch, gain in [(.012, 784, .63), (.068, 1176, .78)]:
        c.layer(start, .089, gain, lambda t: np.sin(tau * pitch * t), .003)
        c.layer(start, .034, gain * .30, lambda t: np.sin(tau * pitch * 2.01 * t), .001)
    c.render("slingshot")

    # The boot hits first. A short descending tone leads into the slide bed.
    c = Cue(.54)
    c.thump(.003, 67, 1.22)
    c.strike(.011, 246, .34, .031)
    c.layer(.018, .094, .88, lambda t: np.sin(tau * (51*t - 1.8*np.exp(-t*52))), .009)
    c.scuff(.028, .97, .078)
    c.render("dive_slide")


if __name__ == "__main__":
    boots()
    traversal()
    threats()
    loops()
    movement_rewards()
