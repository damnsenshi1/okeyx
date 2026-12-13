"""Dostum ve çiftlik sesleri (sentez, telifsiz).

python3 tool/sfx/pet_synth.py -> assets/sfx/pet_*.ogg, farm_*.ogg
Eskiden dost ve çiftlik başka ekranların "bam bum" seslerini ödünç alıyordu.
Artık her eylemin kendi sesi var: sevince mırlama / mutlu havlama, yemekte
çıtır mama, banyoda köpük, oyunda oyuncak gıcırtısı, uykuda esneme ve horlama;
çiftlikte inek böğürmesi, tavuk gıdaklaması ve yem kemirme.
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import numpy as np
from gift_synth import SR, t, env, adsr, noise, lp, hp, bp, place, save, rng


def formant(src, f0s, bws=None):
    """Kaynak sinyale basit formant süzgeci (paralel bant geçiren)."""
    out = np.zeros_like(src)
    for i, f in enumerate(f0s):
        bw = (bws or [80] * len(f0s))[i]
        out += bp(src, max(20, f - bw), f + bw) * (1.0 / (i + 1))
    return out


def glide_saw(f_start, f_end, d, curve=1.0, vib=(6, .02)):
    n = int(SR * d); x = np.linspace(0, 1, n) ** curve
    f = f_start + (f_end - f_start) * x
    f = f * (1 + vib[1] * np.sin(2 * np.pi * vib[0] * np.arange(n) / SR))
    ph = np.cumsum(f) / SR
    s = np.zeros(n)
    for h in range(1, 14):
        s += np.sin(2 * np.pi * h * ph) / h * (0.92 ** h)
    return s, f


def purr():
    # Kedi mırlaması: ~26 Hz darbelerle genlik modülasyonlu, alçak geçiren gürültü + 2 nefes.
    d = 1.6; n = int(SR * d); tt = t(d)
    body = lp(noise(d), 380) + lp(noise(d), 120) * 1.5
    am = (0.5 + 0.5 * np.sin(2 * np.pi * 26 * tt)) ** 3
    breath = 0.6 + 0.4 * np.sin(2 * np.pi * 1.25 * tt - 1.2)
    return body * am * breath * adsr(n, .12, .3)


def meow():
    s, f = glide_saw(520, 760, .26, .6)
    s2, _ = glide_saw(760, 430, .38, 1.4)
    x = np.concatenate([s, s2])
    x = formant(x, [800, 1700, 3000], [180, 300, 400]) * adsr(len(x), .03, .12)
    return x


def bark_happy():
    out = np.zeros(int(SR * .75))
    for at, base in ((0, 620), (.22, 700), (.44, 660)):
        s, _ = glide_saw(base, base * .62, .13, .8, vib=(30, .03))
        s = s + lp(noise(.13), 2500) * .4
        s = formant(s, [900, 1900, 3200], [250, 350, 450]) * env(len(s), .006, .09, 3)
        place(out, s, at)
    return out


def crunch():
    # Mama yeme: kısa çıtırtılar + çiğneme gürültüsü, 3 lokma.
    out = np.zeros(int(SR * 1.35))
    for bite in range(3):
        base = bite * .42
        for k in range(5):
            d = .03 + rng.random() * .02
            c = bp(noise(d), 1800, 6500) * env(int(SR * d), .001, .02, 6)
            place(out, c * (0.6 + rng.random() * .4), base + k * .045 + rng.random() * .01)
        d = .18
        place(out, lp(noise(d), 600) * env(int(SR * d), .01, .1, 4) * .5, base + .22)
    return out


def lap():
    # Su/sulu mama: hızlı yalama-şapırtı.
    out = np.zeros(int(SR * 1.0))
    for k in range(6):
        d = .07
        s = np.sin(2 * np.pi * (380 + 260 * np.linspace(1, 0, int(SR * d)) ** 2) * t(d))
        s = s * env(int(SR * d), .004, .04, 5) + bp(noise(d), 900, 3000) * env(int(SR * d), .002, .02, 6) * .5
        place(out, s, k * .15)
    return out


def bubbles():
    out = np.zeros(int(SR * 1.4))
    for k in range(22):
        d = .06 + rng.random() * .06
        f0 = 500 + rng.random() * 1400
        n = int(SR * d)
        f = f0 * (1 + 1.4 * np.linspace(0, 1, n) ** 2)
        s = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, .002, d * .5, 4)
        place(out, s * (0.3 + rng.random() * .5), rng.random() * 1.25)
    out += lp(noise(1.4), 1800) * .08 * adsr(len(out), .2, .3)
    return out


def squeak():
    out = np.zeros(int(SR * .7))
    for at, (a, b) in ((0, (1300, 1900)), (.3, (1500, 2100))):
        d = .2; n = int(SR * d)
        f = a + (b - a) * np.sin(np.linspace(0, np.pi, n))
        s = np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) * .35 + np.sin(2 * np.pi * np.cumsum(f) / SR)
        place(out, lp(s, 4500) * adsr(n, .02, .05), at)
    return out


def yawn():
    s, _ = glide_saw(300, 180, .9, 1.2, vib=(4, .015))
    x = formant(s, [700, 1200], [200, 250]) + lp(noise(.9), 1200) * .25
    return x * adsr(len(x), .2, .35)


def snore():
    d = 1.6; n = int(SR * d); tt = t(d)
    inhale = lp(noise(d), 300) * (0.5 + 0.5 * np.sin(2 * np.pi * 38 * tt)) ** 2
    shape = np.clip(np.sin(np.pi * tt / .9), 0, 1)
    exhale = lp(noise(d), 900) * .25 * np.clip(np.sin(np.pi * (tt - .95) / .6), 0, 1)
    return (inhale * shape + exhale) * adsr(n, .05, .2)


def love():
    # Sevme: sıcak "pıt" kalp tınısı + kısa mırıltı.
    out = np.zeros(int(SR * 1.1))
    for i, f in enumerate((659, 784, 988)):
        d = .5; n = int(SR * d)
        place(out, np.sin(2 * np.pi * f * t(d)) * env(n, .01, .3, 3) * .35, i * .08)
    p = purr()[: int(SR * .9)] * .6
    place(out, p, .15)
    return out


def moo():
    s, _ = glide_saw(118, 92, 1.1, .7, vib=(5, .02))
    s2, _ = glide_saw(92, 140, .35, 1.0)
    x = np.concatenate([glide_saw(95, 118, .25, 1.0)[0], s, s2[: int(SR * .2)]])
    x = formant(x, [500, 900, 2300], [150, 200, 300]) + lp(noise(len(x) / SR), 600) * .06
    return x * adsr(len(x), .12, .3)


def cluck():
    out = np.zeros(int(SR * .9))
    for at, f in ((0, 760), (.13, 820), (.26, 700), (.5, 980)):
        d = .07 if at < .5 else .2
        s, _ = glide_saw(f, f * (0.8 if at < .5 else 1.25), d, 1.0, vib=(40, .05))
        s = formant(s, [1200, 2600], [300, 500]) * env(len(s), .003, d * .6, 4)
        place(out, s, at)
    return out


def munch():
    # Çiftlik hayvanı yem kemirmesi: tok, yavaş çiğneme.
    out = np.zeros(int(SR * 1.2))
    for k in range(4):
        d = .16; n = int(SR * d)
        c = bp(noise(d), 250, 1500) * env(n, .02, .1, 4)
        place(out, c, k * .28)
        d2 = .05
        place(out, bp(noise(d2), 1500, 4000) * env(int(SR * d2), .001, .02, 6) * .4, k * .28 + .03)
    return out


def water():
    # Sulama: süzgeçten akan su — yumuşak hışırtı + damla tıkırtıları + toprağa düşüş.
    d = 1.6; n = int(SR * d); tt = t(d)
    shape = np.clip(tt / .18, 0, 1) * np.clip((d - tt) / .35, 0, 1)
    stream = bp(noise(d), 900, 5200) * .55 + bp(noise(d), 300, 900) * .25
    stream *= (0.75 + 0.25 * np.sin(2 * np.pi * 7 * tt + np.sin(2 * np.pi * 1.3 * tt)))
    out = stream * shape
    for k in range(26):
        at = .2 + rng.random() * 1.2
        dd = .03
        f0 = 900 + rng.random() * 1600
        m = int(SR * dd)
        drop = np.sin(2 * np.pi * np.cumsum(f0 * (1 + .8 * np.linspace(0, 1, m))) / SR) * env(m, .001, .015, 6)
        place(out, drop * (.12 + rng.random() * .18), at)
    return out


SOUNDS = {
    'pet_purr': purr, 'pet_meow': meow, 'pet_bark': bark_happy, 'pet_crunch': crunch,
    'pet_lap': lap, 'pet_bubbles': bubbles, 'pet_squeak': squeak, 'pet_yawn': yawn,
    'pet_snore': snore, 'pet_love': love, 'farm_moo': moo, 'farm_cluck': cluck, 'farm_munch': munch, 'farm_water': water,
}

if __name__ == '__main__':
    for name, fn in SOUNDS.items():
        save(name, fn())
