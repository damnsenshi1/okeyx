"""Madde 10: hediyelere özel sesler (sentez, telifsiz).

python3 tool/sfx/gift_synth.py -> assets/sfx/gift_*.ogg
Önceden bu hediyeler başka ekranların seslerini ödünç alıyordu (zurna = şans
sesi, maytap = cam kırılması, halay = slot ikramiyesi gibi). Her biri artık
kendi karakterinde: çalgılar gerçek çalgı tınısına yakın, yiyecekler kendi
doğal sesine (çıtır simit, cızırtılı döner, ayran dökülmesi) benzer.
"""
import os, subprocess, tempfile, wave
import numpy as np

SR = 44100
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'sfx')
rng = np.random.default_rng(1115)


def t(d): return np.arange(int(SR * d)) / SR
def env(n, a=0.005, d=0.2, curve=4.0):
    x = np.arange(n) / SR
    return np.clip(x / max(a, 1e-4), 0, 1) * np.exp(-np.maximum(x - a, 0) * curve / max(d, 1e-4))
def adsr(n, a=.02, r=.08):
    x = np.ones(n); ka = int(SR * a); kr = int(SR * r)
    x[:ka] = np.linspace(0, 1, ka); x[-kr:] *= np.linspace(1, 0, kr); return x
def noise(d): return rng.standard_normal(int(SR * d))
def lp(x, fc):
    from scipy.signal import lfilter
    a = np.exp(-2 * np.pi * fc / SR); return lfilter([1 - a], [1, -a], x)
def hp(x, fc): return x - lp(x, fc)
def bp(x, lo, hi): return hp(lp(x, hi), lo)
def place(buf, x, at):
    i = int(at * SR); n = min(len(x), len(buf) - i)
    if n > 0: buf[i:i + n] += x[:n]
    return buf
def norm(x, peak=0.8):
    m = np.max(np.abs(x)) or 1; return x / m * peak
def fade(x, ms=12):
    k = int(SR * ms / 1000); x[-k:] *= np.linspace(1, 0, k); return x


def save(name, x, peak=0.78):
    x = fade(norm(x, peak))
    pcm = (np.clip(x, -1, 1) * 32767).astype('<i2')
    with tempfile.NamedTemporaryFile(suffix='.wav', delete=False) as f:
        w = wave.open(f.name, 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes()); w.close()
        subprocess.run(['ffmpeg', '-nostdin', '-y', '-loglevel', 'error', '-i', f.name, '-c:a', 'libvorbis', '-q:a', '4', os.path.join(OUT, name + '.ogg')], check=True)
        os.unlink(f.name)
    print('ok', name, round(len(x) / SR, 2))


def tone(freqs, durs, harmonics, vib=(5.5, .012), breath=0.0, glide=.03):
    """Ezgi: frekans dizisi, yumuşak geçiş (glide), vibrato ve nefes gürültüsü."""
    total = sum(durs); n = int(SR * total)
    f = np.zeros(n); i = 0
    for fr, d in zip(freqs, durs):
        k = int(SR * d); f[i:i + k] = fr; i += k
    f[i:] = freqs[-1]
    g = max(1, int(SR * glide)); f = np.convolve(f, np.ones(g) / g, mode='same')
    tt = np.arange(n) / SR
    f = f * (1 + vib[1] * np.sin(2 * np.pi * vib[0] * tt))
    ph = 2 * np.pi * np.cumsum(f) / SR
    y = sum(a * np.sin(h * ph) for h, a in harmonics)
    if breath:
        y += breath * bp(noise(total)[:n], 800, 5000)
    return y * adsr(n, .03, .12)


def zurna():
    # Keskin, genizden çift kamışlı: tek harmonikler güçlü, hızlı süslemeli ezgi.
    notes = [587, 659, 587, 523, 587, 698, 659, 587]
    durs = [.14, .1, .1, .12, .14, .1, .12, .3]
    harm = [(1, 1), (2, .55), (3, .9), (4, .35), (5, .6), (6, .2), (7, .35), (9, .2)]
    return tone(notes, durs, harm, vib=(6.5, .015), breath=.05, glide=.015)


def duduk():
    # Hakem düdüğü (mağazadaki adı "Düdük"): bilyeli düdüğün titrek tizi, iki üfleme.
    out = np.zeros(int(SR * 1.2))
    for at, d in ((0, .25), (.38, .6)):
        tt = t(d); n = len(tt)
        trill = .55 + .45 * np.sin(2 * np.pi * 34 * tt)
        f = 2850 * (1 + .01 * np.sin(2 * np.pi * 34 * tt))
        y = np.sin(2 * np.pi * np.cumsum(f) / SR) * trill + .25 * bp(noise(d)[:n], 2000, 6000)
        place(out, y * adsr(n, .01, .05), at)
    return out


def kemence():
    # Yaylı: testere dişine yakın, glissando ve yay sürtünmesi.
    harm = [(k, 1 / k) for k in range(1, 12)]
    y = tone([440, 494, 523, 587, 523, 494], [.22, .18, .2, .3, .18, .4], harm, vib=(6, .02), breath=.0, glide=.06)
    bow = bp(noise(len(y) / SR)[:len(y)], 1500, 6000) * .06
    return lp(y + bow, 5000)


def drum_hit(big=True):
    d = .45 if big else .18
    n = int(SR * d); tt = t(d)
    f = (90 if big else 180) * (1 + .6 * np.exp(-tt * 30))
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, .001, d * .5, 5)
    skin = bp(noise(d), 200 if big else 1500, 3000 if big else 7000) * env(n, .0005, .03, 6) * (.5 if big else .9)
    return body + skin


def davul_pattern(bars=1):
    # Tokmak (kalın) + çubuk (ince) — "düm tek tek düm tek" düğün davulu.
    out = np.zeros(int(SR * 1.6 * bars))
    beat = .2
    pattern = [('D', 0), ('t', 1), ('t', 2), ('D', 3), ('t', 4), ('D', 5.5), ('t', 6.5), ('D', 7)]
    for b in range(bars):
        for kind, at in pattern:
            place(out, drum_hit(kind == 'D') * (1 if kind == 'D' else .55), b * 1.6 + at * beat)
    return out


def davul():
    return davul_pattern(1)


def halay():
    # Davul + zurna birlikte: halay havası.
    d = davul_pattern(2)
    z = zurna()
    z = np.concatenate([z, z])[:len(d)]
    out = np.zeros(max(len(d), len(z)))
    out[:len(d)] += d * .9
    out[:len(z)] += z * .45
    return out


def maytap():
    # Maytap (el fişeği): çıtırtılı kıvılcım + tutuşma fısıltısı.
    d = 1.6; n = int(SR * d); out = lp(hp(noise(d), 2500), 9000) * .08 * adsr(n, .1, .4)
    for _ in range(140):
        at = rng.uniform(0, d - .02); k = int(SR * .004)
        click = noise(.004)[:k] * np.exp(-np.arange(k) / (SR * .0007)) * rng.uniform(.3, 1)
        place(out, click, at)
    return out


def tesbih():
    # Tesbih taneleri: art arda yumuşak tık, sonunda püskül şıkırtısı.
    out = np.zeros(int(SR * 1.3))
    at = 0.0
    for i in range(11):
        f = rng.uniform(2200, 2900); d = .05; n = int(SR * d)
        bead = np.sin(2 * np.pi * f * t(d)) * env(n, .0005, .012, 6) + .4 * bp(noise(d), 3000, 8000) * env(n, .0003, .006, 6)
        place(out, bead * (.7 + .3 * (i % 2)), at)
        at += .07 + .02 * np.sin(i)
    place(out, bp(noise(.25), 4000, 9000) * env(int(SR * .25), .01, .12, 4) * .35, at + .05)
    return out


def ghost():
    # "Uuuu": inip çıkan, tüylü hayalet sesi.
    d = 1.3; tt = t(d)
    f = 330 + 90 * np.sin(2 * np.pi * .9 * tt) - 60 * tt
    ph = 2 * np.pi * np.cumsum(f * (1 + .02 * np.sin(2 * np.pi * 7 * tt))) / SR
    y = np.sin(ph) + .3 * np.sin(2 * ph) + .15 * bp(noise(d), 300, 1500)
    return lp(y, 2500) * adsr(len(tt), .2, .4)


def simit():
    # Çıtır ısırık: kısa kırılma gürültüleri + susam serpilmesi.
    out = np.zeros(int(SR * .55))
    for i, at in enumerate([0, .06, .11]):
        d = .07; n = int(SR * d)
        place(out, bp(noise(d), 1200, 7000) * env(n, .001, .03, 5) * (1 - i * .2), at)
    for _ in range(30):
        place(out, hp(noise(.003), 5000) * .25, rng.uniform(.15, .5))
    return out


def doner():
    # Cızırtı: ızgarada yağ, bıçak sürtünmesi.
    d = 1.0; n = int(SR * d)
    sizzle = bp(noise(d), 3000, 10000) * (.5 + .5 * np.abs(np.sin(2 * np.pi * 13 * t(d)))) * adsr(n, .05, .3)
    knife = np.zeros(n)
    for at in (.2, .5):
        k = int(SR * .18); s = bp(noise(.18), 2500, 6000) * np.sin(np.linspace(0, np.pi, k)) * .7
        place(knife, s, at)
    return sizzle * .6 + knife


def ayran():
    # Bardağa dökülme + "lık lık" yudum + köpük.
    d = 1.1; n = int(SR * d)
    pour = lp(noise(d), 1800) * adsr(n, .05, .2) * .5
    out = pour.copy()
    for i, at in enumerate([.45, .7, .92]):
        k = int(SR * .12); f = 260 + 40 * i
        gl = np.sin(2 * np.pi * np.cumsum(np.linspace(f, f * 1.8, k)) / SR) * env(k, .002, .05, 5)
        place(out, gl * .9, at)
    return out


def fener():
    # Fener yanınca: kibrit çakması + sıcak ışık tınısı.
    out = np.zeros(int(SR * 1.4))
    place(out, bp(noise(.12), 1500, 6000) * env(int(SR * .12), .001, .05, 4), 0)
    for k, f in enumerate([523, 659, 784, 1047]):
        d = 1.1; n = int(SR * d)
        bell = np.sin(2 * np.pi * f * t(d)) * env(n, .003, .5, 4) + .3 * np.sin(2 * np.pi * f * 2.01 * t(d)) * env(n, .003, .25, 4)
        place(out, bell * .5, .12 + k * .07)
    return out


def lokum():
    # Yumuşak "pof" + pudra şekeri serpilmesi + tatlı çan.
    out = np.zeros(int(SR * 1.0))
    place(out, lp(noise(.15), 600) * env(int(SR * .15), .005, .06, 4), 0)
    place(out, hp(noise(.5), 6000) * adsr(int(SR * .5), .05, .2) * .15, .08)
    d = .7; n = int(SR * d)
    place(out, (np.sin(2 * np.pi * 880 * t(d)) + .3 * np.sin(2 * np.pi * 1320 * t(d))) * env(n, .003, .35, 4) * .45, .15)
    return out


def nazar():
    # Nazar boncuğu: cam tıngırtı + koruyucu parıltı.
    out = np.zeros(int(SR * 1.2))
    for k, f in enumerate([1568, 2093, 2637]):
        d = .9; n = int(SR * d)
        g = np.sin(2 * np.pi * f * t(d)) * env(n, .001, .3, 5) + .4 * np.sin(2 * np.pi * f * 2.76 * t(d)) * env(n, .001, .15, 5)
        place(out, g * .5, k * .09)
    place(out, hp(noise(.6), 7000) * adsr(int(SR * .6), .1, .3) * .12, .2)
    return out


def balloon():
    # Balon şişip sonra "pat".
    d = .7; tt = t(d); n = len(tt)
    infl = bp(noise(d), 400, 2500) * np.linspace(.1, .6, n) * .5
    out = np.zeros(int(SR * 1.0)); place(out, infl, 0)
    place(out, (bp(noise(.08), 300, 8000) + np.sin(2 * np.pi * 120 * t(.08))) * env(int(SR * .08), .0005, .03, 6) * 1.4, d)
    return out


def heart():
    # Kalp: iki yumuşak "güm güm" + sıcak akor.
    out = np.zeros(int(SR * 1.3))
    for at in (0, .22, .7, .92):
        d = .18; n = int(SR * d)
        place(out, np.sin(2 * np.pi * 70 * t(d)) * env(n, .003, .07, 5), at)
    for f in (523, 659, 784):
        d = 1.0; n = int(SR * d)
        place(out, np.sin(2 * np.pi * f * t(d)) * env(n, .05, .5, 3) * .18, .3)
    return out


SOUNDS = {
    'gift_zurna': zurna, 'gift_duduk': duduk, 'gift_kemence': kemence, 'gift_davul': davul,
    'gift_halay': halay, 'gift_maytap': maytap, 'gift_tesbih': tesbih, 'gift_ghost': ghost,
    'gift_simit': simit, 'gift_doner': doner, 'gift_ayran': ayran, 'gift_fener': fener,
    'gift_lokum': lokum, 'gift_nazar': nazar, 'gift_balloon': balloon, 'gift_heart': heart,
}

if __name__ == '__main__':
    for name, fn in SOUNDS.items():
        save(name, fn())
