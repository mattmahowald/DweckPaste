"""The film's soundtrack, made from nothing: no samples, so nothing to license. 120 BPM, D major, cut to the bars in film.js.
Usage: python3 music.py out.wav"""
import sys, wave
from functools import lru_cache
import numpy as np
SR, LEN, BEAT = 48000, 62, .5
N = SR * LEN
rng = np.random.default_rng(4)
bus = {k: np.zeros((N + SR * 6, 2)) for k in ('drums', 'music', 'bass', 'fx')}
send = np.zeros((N + SR * 6, 2))
hz = lambda m: 440 * 2 ** ((m - 69) / 12)
T = lambda d: np.arange(int(d * SR)) / SR

def put(b, t, x, gain=1., pan=0., wet=0.):
    if x.ndim == 1: x = np.stack([x * np.cos((pan + 1) * np.pi / 4), x * np.sin((pan + 1) * np.pi / 4)], 1) * 1.414
    i = int(round(t * SR)); x = x[:len(bus[b]) - i] * gain
    bus[b][i:i + len(x)] += x
    if wet: send[i:i + len(x)] += x * wet

def band(x, lo, hi, soft=.25):
    """A filter with sloping edges, done on the spectrum."""
    f = np.fft.rfftfreq(len(x), 1 / SR) + 1e-9
    g = 1 / (1 + (lo / f) ** (2 / soft)) if lo else 1
    g = g / (1 + (f / hi) ** (2 / soft)) if hi else g
    return np.fft.irfft(np.fft.rfft(x, axis=0) * (g if x.ndim == 1 else g[:, None]), len(x), axis=0)
noise = lambda d: rng.standard_normal(int(d * SR))
fade = lambda x, a=.002, r=.01: x * np.minimum(1, np.minimum(np.arange(len(x)) / (a * SR), (len(x) - np.arange(len(x))) / (r * SR)))[(...,) + (None,) * (x.ndim - 1)]

# ---- Instruments ----
@lru_cache(None)
def pluck(m, d=.9, bright=1.):
    """A muted guitar: each harmonic dies away faster than the one below it, and is stretched a little as on a real string."""
    t, f, x = T(d), hz(m), 0
    for k in range(1, 22):
        fk = f * k * np.sqrt(1 + .00012 * k * k)
        if fk > 15000: break
        a = abs(np.sin(np.pi * k * .19)) / k ** (1.25 / bright)
        x = x + a * np.sin(2 * np.pi * fk * t + k) * np.exp(-t * (3.2 + 1.3 * k / bright))
    return fade(x + .12 * band(noise(d), 1500, 6000) * np.exp(-t * 180), .001, .03)
@lru_cache(None)
def mallet(m, d=1.1):
    t, f = T(d), hz(m)
    x = np.sin(2 * np.pi * f * t) * np.exp(-t * 5) + .32 * np.sin(2 * np.pi * f * 3.93 * t) * np.exp(-t * 16) + .1 * np.sin(2 * np.pi * f * 9.6 * t) * np.exp(-t * 40)
    return fade(x, .001, .05)
@lru_cache(None)
def bell(m, d=2.2):
    t, f = T(d), hz(m)
    return fade(np.sin(2 * np.pi * f * t + 1.1 * np.exp(-t * 4) * np.sin(2 * np.pi * f * 2.001 * t)) * np.exp(-t * 2.6) + .25 * np.sin(2 * np.pi * 2 * f * t) * np.exp(-t * 4), .002, .1)
@lru_cache(None)
def saws(m, d, cut, voices=5, spread=.12):
    t, out = T(d), np.zeros((int(d * SR), 2))
    for v in range(voices):
        u = (v / (voices - 1) * 2 - 1); f, ph = hz(m + u * spread), rng.random() * 6.28; x = 0
        for k in range(1, 40):
            if f * k > 9000: break
            x = x + np.sin(2 * np.pi * f * k * t + ph * k) / k / (1 + (f * k / cut) ** 2.4)
        out += np.stack([x * (1 - .7 * u), x * (1 + .7 * u)], 1)
    return out / voices
@lru_cache(None)
def bassnote(m, d):
    t, f, x = T(d), hz(m), 0
    for k in range(1, 14): x = x + np.sin(2 * np.pi * f * k * t) / k * np.exp(-t * k * .9) / (1 + (f * k / 420) ** 2)
    return fade(np.tanh(1.6 * x), .004, .04)
def kick():
    t = T(.34); return fade(np.tanh(1.8 * np.sin(2 * np.pi * (48 * t + 5.6 * (1 - np.exp(-t * 32)))) * np.exp(-t * 10)) + .22 * band(noise(.34), 2000, 7000) * np.exp(-t * 300), .0005, .03)
def clap():
    d, t = .4, T(.4); e = sum(np.where(t >= o, np.exp(-(t - o) * 130), 0) for o in (0, .011, .021)) + np.where(t >= .03, np.exp(-(t - .03) * 24), 0) * .8
    return band(noise(d), 900, 6500) * e * .5
def snap():
    t = T(.16); return band(noise(.16), 1700, 4200, .15) * np.exp(-t * 55) * 1.5 + .25 * np.sin(2 * np.pi * 2300 * t) * np.exp(-t * 90)
def hat(d=.05): t = T(d * 4); return band(noise(d * 4), 7500, 16000) * np.exp(-t / d * 2.2)
def shaker(): t = T(.11); return band(noise(.11), 5000, 12000) * np.sin(np.pi * np.minimum(1, t / .1)) ** 2
KICK, HAT, OPEN = kick(), hat(), hat(.13)

# ---- Harmony. One chord to a bar. ----
D, A, Bm, G, Em = ('D', 38, [62, 66, 69, 76]), ('A', 33, [61, 64, 69, 76]), ('Bm', 35, [62, 66, 71, 74]), ('G', 31, [62, 67, 71, 78]), ('Em', 40, [64, 67, 71, 74])
BARS = [D, G, Bm, A] + [D, A, Bm, G] * 5 + [Bm, G, A] + [D, A, G, D]          # 0-8, 8-48, 48-54, 54-62
RIFF = [(0, 0), (.75, 2), (1.5, 1), (2, 3), (2.75, 2), (3.25, 1), (3.5, 2)]     # Beat, chord tone.
full = lambda b: 4 <= b < 24 or 27 <= b < 30
pump = np.ones(N + SR * 6)

for b, (_, root, ch) in enumerate(BARS):
    t0 = b * 2.; end = b == 30
    # Plucks: the hook, sparse at first, then doubled an octave up.
    for i, (bt, n) in enumerate(RIFF):
        if end and i: break
        if b == 0 and i > 3: continue
        g = .2 if b < 4 else .17 if full(b) else .12
        put('music', t0 + bt * BEAT, pluck(ch[n] + 0, .9, 1.15 if full(b) else .85), g, -.35, .28)
        if full(b) or b in (2, 3): put('music', t0 + bt * BEAT + .008, mallet(ch[n] + 12), .1, .4, .35)
    if full(b):   # Quieter sixteenths underneath keep it moving.
        for s in range(16):
            if s % 4 != 0: put('music', t0 + s * .125, pluck(ch[(s * 3) % 4] - 12, .3, .8), .05 + .02 * (s % 2), .55 if s % 2 else -.6, .1)
    # Pad.
    d = 2.1 if not end else 3.2
    p = sum(saws(m, d, 650 if b < 4 else 1500 if full(b) else 900) for m in ch + [ch[0] - 12])
    put('music', t0, fade(p, .5 if b == 0 else .06, .3 if not end else 1.8), .05 if full(b) else .046, 0, .3)
    # Off-beat stabs lift the choruses.
    if full(b):
        for bt in (.5, 1.5, 2.5, 3.5) if b % 2 else (.5, 1.5, 2.75, 3.5):
            s = sum(saws(m, .24, 2600, 5, .15) for m in ch); s = s * np.exp(-np.arange(len(s)) / SR * 13)[:, None]
            put('music', t0 + bt * BEAT, fade(s, .003, .03), .085, 0, .3)
    # Bass.
    if full(b):
        for bt, ln, o in [(0, .7, 0), (.75, .45, 0), (1.5, .45, 12), (2, .7, 0), (2.75, .45, 0), (3.5, .4, 7 if b % 2 else 12)]:
            put('bass', t0 + bt * BEAT, bassnote(root + (12 if root < 33 else 0) + o, ln * BEAT + .05), .3)
    elif 24 <= b < 27: put('bass', t0, fade(bassnote(root + (12 if root < 33 else 0), 1.95), .05, .3), .2)
    elif end: put('bass', t0, fade(bassnote(38, 2.), .004, 1.4), .34)
    # Drums.
    if full(b):
        light = b in (12, 13)   # Two bars to breathe as the history opens.
        fill = b in (11, 15, 19, 23)
        for q in range(4) if not light else ():
            if fill and q == 3: continue
            put('drums', t0 + q * BEAT, KICK, .62); i = int((t0 + q * BEAT) * SR); u = T(.42); pump[i:i + len(u)] = np.minimum(pump[i:i + len(u)], .38 + .62 * (u / .42) ** 1.3)
        for q in (1, 3): put('drums', t0 + q * BEAT, clap(), .1 if light else .34, 0, .22); put('drums', t0 + q * BEAT, snap(), .16, .15, .2)
        for s in range(16): put('drums', t0 + s * .125, shaker(), .045 + .035 * (s % 4 == 2), .45)
        for s in (2, 6, 10, 14): put('drums', t0 + s * .125, OPEN if b >= 8 else HAT, .11, -.3)
        if fill:
            for k, s in enumerate((12, 13, 14, 15)): put('drums', t0 + s * .125, clap(), .16 + .06 * k, 0, .2)
    if b in (1, 2, 3) or 24 <= b < 26:
        for q in (1, 3): put('drums', t0 + q * BEAT, snap(), .26, .1, .5)
    if 24 <= b < 26: put('drums', t0, KICK, .4)

# The tune: enters with the history, sings through the cards, returns at the end.
A1 = [(0, 81, 1), (1, 78, .5), (1.5, 76, .5), (2, 78, 1.5), (4, 76, 1), (5, 73, .5), (5.5, 76, 1.5), (8, 78, 1), (9, 76, .5), (9.5, 74, .5), (10, 71, 1.5), (12, 74, .75), (12.75, 76, .75), (13.5, 78, 2)]
def tune(at, g, upto=99):
    for bt, m, _ in A1:
        if bt < upto: put('music', at + bt * BEAT, bell(m), g, .12, .5); put('music', at + bt * BEAT, mallet(m + 12), g * .35, -.2, .5)
tune(24, .075); tune(32, .1); tune(40, .1); tune(54, .11, 8)
for i, m in enumerate((78, 81, 86)): put('music', 58 + i * .5, bell(m), .09, 0, .5)
for i, m in enumerate((62, 69, 74, 78, 81, 86)): put('music', 60 + i * .03, bell(m, 2), .07, (i - 2.5) / 4, .6)
put('drums', 60, KICK, .6); put('drums', 60, clap(), .22, 0, .5)

# ---- Effects, on the film's own times. ----
def riser(t, d, g):
    x = noise(d); u = np.linspace(0, 1, len(x)); lo, hi = band(x, 400, 2500), band(x, 3000, 12000)
    put('fx', t, fade((lo * (1 - u) + hi * u) * u ** 2.4, .01, .012), g, 0, .25)
def whoosh(t, g=.1, d=.6):   # Loudest in the middle, so t is the middle.
    x = band(noise(d), 350, 3200, .5) * np.sin(np.linspace(0, np.pi, int(d * SR))) ** 3; p = np.linspace(.2, .8, len(x))
    put('fx', t - d / 2, np.stack([x * np.cos(p * 1.57), x * np.sin(p * 1.57)], 1), g, 0, .2)
def impact(t, g): u = T(1.6); put('fx', t, np.sin(2 * np.pi * (42 * u + 3 * (1 - np.exp(-u * 14)))) * np.exp(-u * 3.4), g); put('fx', t, band(noise(1.6), 3500, 14000) * np.exp(-u * 3.2), g * .3, 0, .5)
def tap(t, g=.16): u = T(.07); put('fx', t, band(noise(.07), 900, 5000) * np.exp(-u * 110) + .5 * np.sin(2 * np.pi * 190 * u) * np.exp(-u * 70), g, -.2, .06)
def blip(t, m, g=.07): put('fx', t, mallet(m, .5), g, .2, .3)
riser(6, 1.98, .2); impact(8, .42)
riser(52.4, 1.58, .2); impact(54, .42); impact(60, .25)
for t in (4, 12, 20, 24.05, 32, 40, 44): whoosh(t)
whoosh(9.2, .07); whoosh(37.9, .07); whoosh(13.8, .08); whoosh(46.3, .08, .8); whoosh(50.35, .09, 1)
for t in (13, 13.06, 15.5, 15.56, 25, 25.06, 27.5, 28, 28.5, 32.45, 32.47, 32.49, 36.5, 36.625, 36.75, 36.875): tap(t)
tap(29.5, .11)
SCALE = [74, 76, 78, 81, 83, 86, 88, 90]
for i in range(8): blip(16 + i * .25, SCALE[i], .085)            # A bullet each.
for i in range(3): blip(40.5 + i * .5, (78, 81, 86)[i], .09); put('fx', 51.5 + i * .5, KICK, .3)

# ---- Mix ----
def reverb(x):
    d = 2.1; u = T(d); ir = np.stack([band(noise(d), 250, 7000) for _ in (0, 1)], 1) * (np.exp(-u * 3.6) * np.minimum(1, u / .012))[:, None]; ir /= np.sqrt((ir ** 2).sum(0))
    n = len(x) + len(ir); return np.fft.irfft(np.fft.rfft(x, n, axis=0) * np.fft.rfft(ir, n, axis=0), n, axis=0)[:len(x)]
p = np.maximum(pump, np.convolve(pump, np.ones(240) / 240, 'same'))[:, None]
ride = np.interp(np.arange(len(p)) / SR, [0, 7.9, 8, 48, 48.1, 53.9, 54], [1.7, 1.7, 1.9, 1.9, 1.9, 1.9, 1.9])[:, None]
mix = bus['drums'] * .8 + band(bus['music'], 130, None) * p * ride + bus['bass'] * p * .62 + bus['fx'] + band(reverb(send), 220, 9000) * .8 * (.4 + .6 * p)
mix = mix[:N]; mix = band(mix, 28, None); mix += 1.1 * band(mix, 1800, None)   # Air.
print({k: round(20 * np.log10(np.sqrt((v[8 * SR:48 * SR] ** 2).mean()) + 1e-9), 1) for k, v in bus.items()}, 'peak', abs(mix).max().round(2))
mix = np.tanh(mix / np.percentile(abs(mix), 99.7) * .62) / np.tanh(.8); mix[-int(1.2 * SR):] *= np.linspace(1, 0, int(1.2 * SR))[:, None] ** 1.5
with wave.open(sys.argv[1], 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(mix, -1, 1) * .93 * 32767).astype('<i2').tobytes())
