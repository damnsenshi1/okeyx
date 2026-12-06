"""OKEYX ses efektleri üreticisi (sentez, telifsiz). python3 synth.py -> assets/sfx/*.ogg
Her ses kısa, yumuşak ve telefonda yorucu olmayacak düzeyde normalize edilir."""
import os, subprocess, sys, tempfile, wave
import numpy as np

SR = 44100
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'sfx')
rng = np.random.default_rng(7)


def t(d): return np.arange(int(SR * d)) / SR
def env(n, a=0.002, d=0.1, curve=4.0):
    x = np.arange(n) / SR
    att = np.clip(x / max(a, 1e-4), 0, 1)
    dec = np.exp(-np.maximum(x - a, 0) * curve / max(d, 1e-4))
    return att * dec
def noise(d): return rng.standard_normal(int(SR * d))
def lp(x, fc):
    a = np.exp(-2 * np.pi * fc / SR); y = np.zeros_like(x); s = 0.0
    for i, v in enumerate(x): s = (1 - a) * v + a * s; y[i] = s
    return y
def hp(x, fc): return x - lp(x, fc)
def bp(x, lo, hi): return hp(lp(x, hi), lo)
def sine(f, d, ph=0): return np.sin(2 * np.pi * f * t(d) + ph)
def sweep(f0, f1, d):
    ff = np.geomspace(f0, f1, int(SR * d)); return np.sin(2 * np.pi * np.cumsum(ff) / SR)
def place(buf, x, at):
    i = int(at * SR); n = min(len(x), len(buf) - i)
    if n > 0: buf[i:i + n] += x[:n]
    return buf
def bell(f, d, bright=1.0):
    n = int(SR * d); x = np.zeros(n)
    for k, (m, a, dec) in enumerate([(1, 1, 1.0), (2.01, .5 * bright, .6), (3.0, .3 * bright, .4), (4.2, .18 * bright, .3), (5.4, .1 * bright, .2)]):
        x += a * sine(f * m, d) * env(n, .002, d * dec, 5)
    return x
def mix(*xs):
    n = max(len(x) for x in xs); out = np.zeros(n)
    for x in xs: out[:len(x)] += x
    return out
def norm(x, peak=0.85):
    m = np.max(np.abs(x)) or 1; return x / m * peak
def fade(x, ms=8):
    k = int(SR * ms / 1000); x[-k:] *= np.linspace(1, 0, k); return x

def save(name, x, peak=0.8):
    x = fade(norm(x, peak))
    pcm = (np.clip(x, -1, 1) * 32767).astype('<i2')
    with tempfile.NamedTemporaryFile(suffix='.wav', delete=False) as f:
        w = wave.open(f.name, 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes()); w.close()
        subprocess.run(['ffmpeg', '-nostdin', '-y', '-loglevel', 'error', '-i', f.name, '-c:a', 'libvorbis', '-q:a', '4', os.path.join(OUT, name + '.ogg')], check=True)
        os.unlink(f.name)
    print('ok', name, round(len(x) / SR, 2))

S = {}
# --- Taşlar: kadife çuha üstünde yumuşak "tok" ---
def tok(f=170, bright=2200, d=.09, click=.25):
    n = int(SR * d)
    body = sine(f, d) * env(n, .001, .035, 6) + .4 * sine(f * 2.3, d) * env(n, .001, .02, 6)
    c = lp(noise(d), bright) * env(n, .0005, .008, 6) * click
    return body + c
S['tile_pick'] = lambda: tok(210, 3200, .08, .35)
S['tile_drop'] = lambda: tok(150, 2000, .1, .22)
S['discard_soft'] = lambda: tok(135, 1800, .12, .2) + .25 * place(np.zeros(int(SR * .12)), tok(260, 2500, .05, .15), .018)
S['rack_slide_soft'] = lambda: bp(noise(.16), 300, 1800) * env(int(SR * .16), .03, .1, 4) * .5
# --- Yıldız ---
def star_rise():
    b = np.zeros(int(SR * .9))
    for i, f in enumerate([1046.5, 1318.5, 1568, 2093]): place(b, bell(f, .5, .6) * .7, i * .08)
    sp = hp(noise(.9), 5000) * env(int(SR * .9), .2, .6, 3) * .15
    return b + sp
S['star_rise'] = star_rise
S['star_land'] = lambda: mix(bell(1760, .8, 1.0), .6 * bell(2637, .6, .6), hp(noise(.8), 6000) * env(int(SR * .8), .001, .3, 4) * .2)
# --- Çark ---
S['wheel_tick'] = lambda: bp(noise(.03), 1500, 5000) * env(int(SR * .03), .0005, .01, 6) + .6 * sine(900, .03) * env(int(SR * .03), .0005, .012, 6)
S['wheel_spin'] = lambda: bp(noise(.7), 200, 2500) * np.linspace(.2, 1, int(SR * .7)) ** 2 * env(int(SR * .7), .4, .3, 3)
def win_chime(root=523.25, d=1.8):
    b = np.zeros(int(SR * d))
    for i, m in enumerate([1, 1.26, 1.5, 2, 2.52, 3]): place(b, bell(root * m, 1.0, .7) * .55, i * .07)
    place(b, (sine(root, 1.1) + .5 * sine(root * 1.5, 1.1) + .4 * sine(root * 2, 1.1)) * env(int(SR * 1.1), .02, .9, 2.5) * .5, .42)
    return b + hp(noise(d), 6000) * env(int(SR * d), .3, 1.2, 2) * .12
S['wheel_win'] = win_chime
# --- Sandık ---
def rattle():
    b = np.zeros(int(SR * .7))
    for k in range(9): place(b, tok(120 + rng.integers(0, 60), 1500, .06, .5), k * .07 + rng.uniform(0, .02))
    return b
S['chest_shake'] = rattle
S['chest_unlock'] = lambda: sum(a * sine(f, .35) * env(int(SR * .35), .001, .12, 5) for f, a in [(1890, .5), (2870, .35), (4120, .25), (620, .6)]) + lp(noise(.35), 4000) * env(int(SR * .35), .0005, .01, 6) * .6
def chest_open():
    d = 1.4; n = int(SR * d)
    creak = np.sin(2 * np.pi * np.cumsum(180 + 60 * np.sin(2 * np.pi * 7 * t(d)) + 40 * t(d)) / SR) * env(n, .05, .4, 3) * .35
    creak = bp(creak + .3 * np.sign(creak) * .2, 150, 3000)
    whoosh = bp(noise(d), 500, 4000) * env(n, .35, .6, 3) * .4
    b = creak + whoosh
    place(b, win_chime(659.25, 1.0) * .6, .4)
    return b
S['chest_open'] = chest_open
# --- Kazı kazan ---
def scratch():
    d = .5; n = int(SR * d)
    am = .55 + .45 * np.sin(2 * np.pi * 14 * t(d))
    return bp(noise(d), 1800, 7000) * am * env(n, .02, .45, 1.5) * .6
S['scratch_rub'] = scratch
S['scratch_reveal'] = lambda: win_chime(783.99, 1.2) * .8
# --- At yarışı ---
def gallop():
    d = .8; b = np.zeros(int(SR * d))
    for beat in [0, .12, .2, .4, .52, .6]:
        place(b, (sine(90, .09) * env(int(SR * .09), .001, .04, 6) + lp(noise(.09), 1200) * env(int(SR * .09), .0005, .02, 6) * .6), beat)
    return b
S['horse_gallop'] = gallop
S['race_bell'] = lambda: sum(bell(f, 1.0, .9) * a for f, a in [(1174.66, .7), (1567.98, .5)]) + place(np.zeros(int(SR * 1.0)), bell(1174.66, .7, .9) * .6, .25)
def crowd():
    d = 2.2; n = int(SR * d)
    x = sum(bp(noise(d), lo, hi) * (.6 + .4 * np.sin(2 * np.pi * rng.uniform(3, 7) * t(d) + rng.uniform(0, 6))) for lo, hi in [(300, 900), (700, 1600), (1500, 3200)])
    return x * env(n, .25, 1.6, 2.2)
S['crowd_cheer'] = crowd
# --- Slot büyük kazanç ---
def brass(f, d):
    n = int(SR * d); x = np.zeros(n)
    for k in range(1, 9): x += np.sin(2 * np.pi * f * k * t(d)) / k * (1 if k < 4 else .6)
    return lp(x, 2600) * env(n, .03, d * .9, 1.8)
def mega(level=1):
    d = 2.6; b = np.zeros(int(SR * d))
    roots = [392, 493.88, 587.33, 783.99]
    for i, f in enumerate(roots): place(b, brass(f, .55) * .5, i * .12)
    for f in (783.99, 987.77, 1174.66): place(b, brass(f, 1.6) * .35, .55)
    place(b, hp(noise(1.6), 4000) * env(int(SR * 1.6), .002, 1.2, 2) * .25, .55)
    if level > 1:
        place(b, win_chime(1046.5, 1.6) * .5, .7)
    return b
S['win_big'] = lambda: mega(1)
S['win_mega'] = lambda: mega(2)
# --- Oyun başlıyor / sayım ---
def heartbeat():
    b = np.zeros(int(SR * .5))
    place(b, sine(62, .14) * env(int(SR * .14), .002, .08, 5), 0)
    place(b, sine(55, .14) * env(int(SR * .14), .002, .08, 5) * .7, .16)
    return lp(b, 400)
S['count_beat'] = heartbeat
S['game_go'] = lambda: place(np.zeros(int(SR * 1.1)), sine(80, .5) * env(int(SR * .5), .002, .25, 4), 0) + bp(noise(1.1), 600, 6000) * env(int(SR * 1.1), .005, .5, 3) * .5 + place(np.zeros(int(SR * 1.1)), win_chime(587.33, .9) * .5, .05)
def shuffle():
    d = 1.4; b = np.zeros(int(SR * d))
    for k in range(70): place(b, tok(220 + rng.integers(-40, 80), 4000, .04, .6) * rng.uniform(.3, 1), rng.uniform(0, d - .05))
    return b * env(int(SR * d), .2, 1.0, 1.5)
S['tile_shuffle'] = shuffle
# --- Açılış logosu ---
S['logo_whoosh'] = lambda: bp(noise(1.0), 200, 3500) * np.concatenate([np.linspace(0, 1, int(SR * .55)) ** 2, np.linspace(1, 0, SR - int(SR * .55)) ** 1.5]) * .7 + sweep(120, 60, 1.0) * env(SR, .4, .5, 3) * .35
S['logo_ting'] = lambda: mix(bell(2093, 1.6, .5) * .8, bell(3135.96, 1.2, .4) * .4, hp(noise(1.6), 7000) * env(int(SR * 1.6), .001, .8, 3) * .15)
# --- Günlük ödül ---
def claim():
    b = np.zeros(int(SR * 1.3))
    for i in range(8): place(b, bell(1568 + 120 * (i % 3), .35, 1.0) * .45, i * .06)
    place(b, win_chime(783.99, 1.0) * .6, .35)
    return b
S['daily_claim'] = claim
S['ui_pop'] = lambda: sweep(400, 900, .08) * env(int(SR * .08), .002, .05, 5)
S['lobby_whoosh'] = lambda: bp(noise(.6), 300, 3000) * np.hanning(int(SR * .6)) * .6

# --- Slot makinesi (v1.0): mekanik makara tıkırtısı + sıcak motor uğultusu + parıltı ---
def reel_click(f=2600, d=.018, v=1.0):
    n = int(SR * d)
    return (bp(noise(d), f * .6, f * 1.6) * env(n, .0003, .006, 6) + .5 * sine(f * .35, d) * env(n, .0005, .008, 6)) * v
def slot_loop():
    d = 2.3; n = int(SR * d); b = np.zeros(n)
    # makara dişlisi: hızlanan, sonra sabit seyreden tık-tık-tık
    at, rate = 0.0, 14.0
    while at < d - .03:
        place(b, reel_click(2400 + rng.integers(-200, 200), .018, rng.uniform(.55, .8)), at)
        rate = min(26.0, rate + 1.6)
        at += 1.0 / rate
    hum = (sine(55, d) * .5 + sine(110, d) * .3 + sine(165, d) * .12) * (0.85 + .15 * sine(7, d))
    whirr = bp(noise(d), 300, 1400) * .35
    body = (hum * .35 + whirr) * np.concatenate([np.linspace(0, 1, int(SR * .25)), np.ones(n - int(SR * .25))])
    # hafif parıltı: arka planda yükselen arcade notaları
    notes = [659.25, 783.99, 987.77, 1174.66, 1318.51, 1567.98]
    for i in range(9):
        place(b, bell(notes[i % len(notes)], .22, .6) * .12, .12 + i * .23)
    out = b + body * .55
    k = int(SR * .45); out[-k:] *= np.linspace(1, 0, k) ** 1.5  # son makara dururken söner
    return out
def slot_stop():
    d = .32; n = int(SR * d)
    thunk = sine(95, d) * env(n, .001, .07, 6) + .6 * sine(190, d) * env(n, .001, .04, 6)
    latch = bp(noise(d), 900, 4200) * env(n, .0005, .02, 6) * .7
    ding = bell(1760, d, .4) * .18
    return mix(thunk, latch, place(np.zeros(n), ding, .02))
def slot_lever_pull():
    d = .9; n = int(SR * d); b = np.zeros(n)
    for k in range(9):  # kolu çekerken cırcır
        place(b, reel_click(1800 + 90 * k, .02, .6), .03 + k * .045)
    place(b, sine(70, .35) * env(int(SR * .35), .001, .12, 6) * 1.1, .45)     # aşağıda "ka"
    place(b, bp(noise(.2), 700, 3000) * env(int(SR * .2), .0005, .03, 6) * .8, .45)
    place(b, sweep(300, 900, .22) * env(int(SR * .22), .002, .12, 4) * .25, .55)  # yayın dönüşü
    place(b, sine(120, .25) * env(int(SR * .25), .001, .08, 6) * .6, .78)     # yukarıda "çunk"
    return b
S['slot_reel_loop'] = slot_loop
S['slot_reel_stop'] = slot_stop
S['slot_lever'] = slot_lever_pull

if __name__ == '__main__':
    only = set(sys.argv[1:])
    for k, f in S.items():
        if only and k not in only: continue
        save(k, f())
