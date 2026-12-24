#!/usr/bin/env python3
"""Synthesize assets/sfx/crowd_bed.wav, the stadium crowd bed (#875).

Original to Crater Bowl: no recordings or samples, only this seeded synthesis (stdlib only), so the
output is the same on every run. A few dozen "voices" (a buzzy source at a speaking pitch through two
vowel formants, talking in syllables and phrases) over a soft noise wash, then a distant-room blur.
The tail is crossfaded into the head, so the 6 s file loops without a seam (the .import sets
edit/loop_mode=Forward). components/crowd.gd plays it on the Crowd bus.

Usage: python3 tools/audio/crowd_bed.py [out.wav]   (default: assets/sfx/crowd_bed.wav)
"""
import math
import random
import struct
import sys
import wave

RATE = 22050
SECONDS = 6.0
FADE = 1.0        # loop crossfade, s
VOICES = 48
BLOCK = 64        # control rate: formants and envelopes update every BLOCK samples
SEED = 875
VOWELS = [(730, 1090), (270, 2290), (530, 1840), (570, 840), (300, 870), (640, 1190), (440, 1020)]


def resonator(freq, bw):
    r = math.exp(-math.pi * bw / RATE)
    return 2.0 * r * math.cos(2.0 * math.pi * freq / RATE), -r * r, 1.0 - r


def voice(rng, n):
    out = [0.0] * n
    f0 = rng.uniform(95.0, 140.0) if rng.random() < 0.55 else rng.uniform(170.0, 250.0)
    gain = rng.uniform(0.25, 1.0) ** 1.5          # near and far fans
    rate = rng.uniform(3.0, 5.5)                  # syllables per second
    ph = rng.random()
    syl = rng.random()
    talking = rng.random() < 0.6
    left = rng.uniform(0.2, 2.0) * RATE
    f1, f2 = rng.choice(VOWELS)
    t1, t2 = f1, f2
    gate = 1.0 if talking else 0.0
    y1 = y2 = z1 = z2 = 0.0
    drift = 0.0
    for b in range(0, n, BLOCK):
        left -= BLOCK
        if left <= 0:
            talking = not talking
            left = (rng.uniform(0.8, 3.0) if talking else rng.uniform(0.3, 1.6)) * RATE
        gate += ((1.0 if talking else 0.0) - gate) * 0.08
        f1 += (t1 - f1) * 0.2
        f2 += (t2 - f2) * 0.2
        a1, a2, g1 = resonator(f1, 90.0)
        b1, b2, g2 = resonator(f2, 140.0)
        drift += (rng.uniform(-1.0, 1.0) - drift * 0.05) * 0.4
        inc = f0 * (1.0 + 0.01 * drift) / RATE
        for i in range(b, min(b + BLOCK, n)):
            syl += rate / RATE
            if syl >= 1.0:
                syl -= 1.0
                t1, t2 = rng.choice(VOWELS)
            env = math.sin(math.pi * syl) ** 2 * gate * gain
            ph += inc
            if ph >= 1.0:
                ph -= 1.0
            src = (2.0 * ph - 1.0) + rng.uniform(-0.3, 0.3)   # buzz plus breath
            y = g1 * src + a1 * y1 + a2 * y2
            y2, y1 = y1, y
            z = g2 * src + b1 * z1 + b2 * z2
            z2, z1 = z1, z
            out[i] = (y + 0.6 * z) * env
    return out


def main(path):
    rng = random.Random(SEED)
    n = int((SECONDS + FADE) * RATE)
    mix = [0.0] * n
    for _ in range(VOICES):
        for i, s in enumerate(voice(rng, n)):
            mix[i] += s
    lo = hi = 0.0                                  # noise wash: white noise band-passed ~150-900 Hz
    k_lo = 1.0 - math.exp(-2.0 * math.pi * 900.0 / RATE)
    k_hi = 1.0 - math.exp(-2.0 * math.pi * 150.0 / RATE)
    for i in range(n):
        lo += (rng.uniform(-1.0, 1.0) - lo) * k_lo
        hi += (lo - hi) * k_hi
        mix[i] += (lo - hi) * 2.5
    d1, d2 = int(0.037 * RATE), int(0.053 * RATE)  # two short combs: the bowl's wash
    for i in range(d2, n):
        mix[i] += 0.35 * mix[i - d1] + 0.25 * mix[i - d2]
    lp = h1 = h2 = 0.0                             # distant: roll off the top, and the pitch boom below 250 Hz
    k = 1.0 - math.exp(-2.0 * math.pi * 2600.0 / RATE)
    k_hp = 1.0 - math.exp(-2.0 * math.pi * 250.0 / RATE)
    for i in range(n):
        lp += (mix[i] - lp) * k
        h1 += (lp - h1) * k_hp
        h2 += (lp - h1 - h2) * k_hp
        mix[i] = lp - h1 - h2
    body, f = int(SECONDS * RATE), int(FADE * RATE)
    out = mix[:body]
    for i in range(f):                             # tail into head: the loop point is seamless
        t = i / f
        out[i] = mix[i] * math.sin(0.5 * math.pi * t) + mix[body + i] * math.cos(0.5 * math.pi * t)
    mean = sum(out) / len(out)
    peak = max(abs(s - mean) for s in out)
    scale = 0.89 / peak                            # -1 dBFS peak
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(round((s - mean) * scale * 32767))) for s in out))
    print("wrote %s: %d samples at %d Hz" % (path, len(out), RATE))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/sfx/crowd_bed.wav")
