#!/usr/bin/env python3
"""Голоса героев (усилие, кряхтение, крик смерти; мужской и женский) и крики тварей.

Синтез формантами: гармоники голосовой связки взвешены гласными, поверх шум дыхания, хрип и перегруз.
python3 tools/gen_voices.py <папка>   — кладёт s_v_* и s_cry* в папку (для игры: assets/audio).
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as g
from gen_audio import SR, noise, lp, hp, bp, norm, env_ad, verb
import gen_music_v2 as m2

OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/voices"
os.makedirs(OUT, exist_ok=True)
g.OUT = OUT
rng = np.random.default_rng(21)

V = {  # гласные: формантные центры и ширины
    "ah": [(800, 1.0, 100), (1200, 0.55, 120), (2800, 0.15, 220)],
    "uh": [(550, 1.0, 90), (1000, 0.5, 110), (2600, 0.12, 200)],
    "oh": [(450, 1.0, 80), (800, 0.45, 100), (2700, 0.08, 200)],
    "eh": [(600, 1.0, 90), (1700, 0.6, 130), (2600, 0.2, 200)],
    "ee": [(300, 1.0, 70), (2300, 0.6, 160), (3000, 0.3, 220)],
}


def voice(f0, dur, v0="ah", v1=None, fscale=1.0, breath=0.05, rough=0.0, fry=0.0, drive=1.0, env=None, nh=36):
    """f0: массив частот (Гц) по времени. v0 → v1: плавный переход гласных. rough: амплитудная дрожь, fry: треск."""
    n = int(dur * SR)
    f0 = np.broadcast_to(np.asarray(f0, float), (n,)).copy()
    t = np.arange(n) / SR
    ph = np.cumsum(f0) / SR
    morph = np.linspace(0, 1, n) if v1 else np.zeros(n)
    y = np.zeros(n)
    for k in range(1, nh + 1):
        fk = k * f0
        a = np.zeros(n)
        for i in range(3):
            F0, G0, B0 = V[v0][i]
            F1, G1, B1 = V[v1][i] if v1 else (F0, G0, B0)
            F = (F0 * (1 - morph) + F1 * morph) * fscale
            G = G0 * (1 - morph) + G1 * morph
            B = (B0 * (1 - morph) + B1 * morph) * fscale
            a += G * np.exp(-0.5 * ((fk - F) / B) ** 2)
        a = a / (k ** 0.5) + 0.04 / k
        a = np.where(fk < SR / 2 - 800, a, 0)
        y += a * np.sin(2 * np.pi * k * ph)
    y = y / (np.max(np.abs(y)) + 1e-9)
    if rough:
        y = y * (1 - rough + rough * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * rng.uniform(38, 52) * t))))
    if fry:
        y = y * (1 - fry * (rng.random(n) < 0.35))
    br = bp(noise(dur), 1800 * fscale, 0.9)
    y = y + breath * br / (np.max(np.abs(br)) + 1e-9)
    if drive != 1.0:
        y = np.tanh(y * drive) / np.tanh(drive)
    e = env if env is not None else np.ones(n)
    return y * e


def adsr(dur, a=0.02, d=0.12, s=0.6, r=0.1):
    n = int(dur * SR)
    e = np.ones(n)
    ai, di, ri = int(a * SR), int(d * SR), int(r * SR)
    e[:ai] = np.linspace(0, 1, ai)
    e[ai:ai + di] = np.linspace(1, s, di)
    e[ai + di:n - ri] = s
    e[n - ri:] = np.linspace(s, 0, ri)
    return e


def contour(dur, pts):
    """Кусочно-линейный контур по точкам (время 0..1, значение)."""
    n = int(dur * SR)
    xs, ys = zip(*pts)
    return np.interp(np.linspace(0, 1, n), xs, ys)


def hero_set(sex):
    f = 1.0 if sex == "m" else 1.85
    fs = 1.0 if sex == "m" else 1.17
    S = {}

    def effort(seed_shift, dur):
        base = 125 * f * (1 + 0.04 * seed_shift)
        c = contour(dur, [(0, base * 1.15), (0.25, base * 1.3), (1, base * 0.8)])
        y = voice(c, dur, "ah", "uh", fs, breath=0.35, rough=0.15, drive=1.6, env=adsr(dur, 0.015, 0.1, 0.5, 0.08))
        return y

    S["eff1"] = effort(0, 0.22)
    S["eff2"] = effort(1, 0.28)

    def hurt(shift, dur):
        base = 150 * f
        c = contour(dur, [(0, base * 1.3 * (1 + 0.05 * shift)), (0.3, base * 1.1), (1, base * 0.7)])
        return voice(c, dur, "uh", "oh", fs, breath=0.12, rough=0.3, fry=0.15, drive=2.2, env=adsr(dur, 0.01, 0.08, 0.7, 0.14))

    S["hurt1"] = hurt(0, 0.35)
    S["hurt2"] = hurt(1, 0.42)
    # крик смерти: вскрик вверх, потом падающий вой с хрипом и дыханием
    dur = 1.5
    base = 190 * f
    c = contour(dur, [(0, base * 1.1), (0.12, base * 1.9), (0.45, base * 1.5), (1, base * 0.55)])
    vib = 1 + 0.03 * np.sin(2 * np.pi * 5.5 * np.arange(int(dur * SR)) / SR)
    S["die"] = verb(voice(c * vib, dur, "ah", "oh", fs, breath=0.22, rough=0.25, fry=0.2, drive=2.6, env=adsr(dur, 0.02, 0.2, 0.8, 0.6)), 0.15, 0.8)
    return S


def creature_set():
    S = {}
    # хриплое рычание скелета (низкое, шумное)
    for i, (f, dur) in enumerate([(70, 0.55), (58, 0.7)]):
        c = contour(dur, [(0, f * 1.2), (0.4, f), (1, f * 0.6)])
        y = voice(c, dur, "uh", "oh", 0.8, breath=0.5, rough=0.45, fry=0.3, drive=3.0, env=adsr(dur, 0.03, 0.2, 0.7, 0.2))
        y = y + bp(noise(dur), 900, 0.8) * env_ad(int(dur * SR), 0.01, dur * 0.5, 2.5) * 0.4
        S["cry%d" % (i + 1)] = verb(y, 0.12, 0.6)
    # визг (высокий, режущий) и костяной вой
    dur = 0.8
    c = contour(dur, [(0, 500), (0.25, 1500), (0.7, 1900), (1, 900)])
    y = voice(c, dur, "ee", "eh", 1.0, breath=0.5, rough=0.2, fry=0.1, drive=3.2, env=adsr(dur, 0.02, 0.15, 0.75, 0.25), nh=30)
    S["cry3"] = verb(y * 0.8, 0.2, 0.9)
    dur = 1.1
    c = contour(dur, [(0, 140), (0.3, 320), (0.8, 260), (1, 120)])
    vib = 1 + 0.05 * np.sin(2 * np.pi * 6 * np.arange(int(dur * SR)) / SR)
    y = voice(c * vib, dur, "oh", "ee", 0.9, breath=0.4, rough=0.35, fry=0.2, drive=2.8, env=adsr(dur, 0.1, 0.2, 0.7, 0.4))
    S["cry4"] = verb(y, 0.3, 1.2)
    return S


def save_all():
    for sex in ("m", "f"):
        for k, v in hero_set(sex).items():
            g.save("s_v_%s_%s" % (sex, k), norm(m2.bass_exciter(v) if sex == "m" else v, 0.85), q=3)
    for k, v in creature_set().items():
        g.save("s_" + k, norm(m2.bass_exciter(v), 0.85), q=3)


if __name__ == "__main__":
    save_all()
