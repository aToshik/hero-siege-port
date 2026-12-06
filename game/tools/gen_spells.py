#!/usr/bin/env python3
"""Звуки 18 умений, версия «тяжёлая»: без чистых пилообразных и квадратных тонов (они давали 8-битный писк).

Каждый звук собран из слоёв: удар (глубокий удар + шум), шипение/свист (полосовой шум), металл (низкие неровные колокола),
хор (форманты), потрескивание; всё перегружено tanh, под телефон добавлены гармоники баса и реверберация.
python3 tools/gen_spells.py <папка>   — кладёт s_<id>.ogg (для игры: assets/audio).
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as g
from gen_audio import SR, noise, lp, hp, bp, norm, mix, at, env_ad, thump, bell, whoosh, rattle, verb, echo, osc
import gen_music_v2 as m2

OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/spells"
os.makedirs(OUT, exist_ok=True)
g.OUT = OUT


def sat(x, d=2.0):
    return np.tanh(np.asarray(x) * d) / np.tanh(d)


def boom(d=0.9, f0=120, f1=32, punch=1.4, grit=0.8):
    n = int(d * SR)
    return sat(thump(f0, f1, d, punch) + lp(noise(d), 380) * env_ad(n, 0.002, d * 0.3, 4) * grit, 1.8)


def rush(d, f0, f1, peak=0.7, w=0.9, amp=1.0):
    return sat(whoosh(d, f0, f1, peak, w) * 2.0, 1.5) * amp


def sizzle(d, amp=0.6, fc=3200):
    n = int(d * SR)
    y = hp(noise(d), fc) * (0.4 + 0.6 * (noise(d) > 0.8))   # потрескивание: случайные всплески шума
    return y * env_ad(n, 0.005, d * 0.6, 2.2) * amp


def crackles(d, count, fc=1800, amp=0.7):
    y = np.zeros(int(d * SR))
    for _ in range(count):
        s = np.random.default_rng(len(y) + _).uniform(0, d * 0.95)
        k = hp(noise(0.06), fc * np.random.default_rng(_).uniform(0.6, 1.8)) * env_ad(int(0.06 * SR), 0.0004, 0.014, 4)
        y = y + at(k, s, d) * np.random.default_rng(_ + 5).uniform(0.4, 1.0) * amp
    return y


def metal(f, d, amp=1.0):
    """Низкий неровный металл: колокольные обертоны без чистого писка."""
    return bell(f, d, 0.35) * amp


def choir(f0, d, vowel="oh", level=0.7, attack=0.1, release=0.4):
    return m2.choir(f0, d, vowel, 3, level=level, attack=attack, release=release)


def grit_buzz(d, f=55, amp=0.5):
    """Электрический треск без тона: шум, нарезанный на частоте сети."""
    t = np.arange(int(d * SR)) / SR
    gate = (np.sin(2 * np.pi * f * t) > 0.2).astype(float)
    return bp(noise(d), 900, 1.0) * gate * amp


MAXLEN = {"flare": 1.0, "ricochet": 0.9, "hammer": 1.5, "wall": 1.3, "soundwave": 1.1, "harpoon": 0.8, "cleave": 0.7,
          "ash_shell": 1.1, "puddle": 1.6, "veil": 2.0, "thrall": 1.8}


def post(x, rev=0.2, room=0.8):
    x = np.asarray(x)
    x = verb(x, rev, room, 2600)
    return norm(m2.bass_exciter(x), 0.9)


def trim(name, x):
    m = MAXLEN.get(name)
    if m and len(x) > int(m * SR):
        x = np.array(x[:int(m * SR)])
        f = int(0.12 * SR)
        x[-f:] *= np.linspace(1, 0, f)
    return x


def build():
    S = {}
    S["flare"] = post(mix(rush(0.7, 300, 3200, 0.5), sizzle(0.7, 0.6), at(boom(0.5, 140, 45, 1.0), 0.28, 0.9), crackles(0.7, 14)), 0.18)
    # Рикошет: выстрел-хлопок с отдачей, затем 3 глухих удара пули о камень, каждый тише и дальше. Без звонкого металла.
    shot = mix(boom(0.28, 210, 55, 1.6, 1.0), crackles(0.18, 6, 1200, 1.0), hp(noise(0.12), 1500) * env_ad(int(0.12 * SR), 0.0005, 0.03, 4) * 0.9, rush(0.2, 3000, 700, 0.35, 0.9, 0.8))
    parts = [shot]
    for i in range(3):
        k = 1.0 - 0.25 * i
        hit = mix(thump(240 - 30 * i, 80, 0.12, 1.2) * 0.9 * k,
                  bp(noise(0.1), 1400 - 200 * i, 0.9) * env_ad(int(0.1 * SR), 0.0005, 0.025, 4) * 0.9 * k,
                  lp(noise(0.08), 3500) * env_ad(int(0.08 * SR), 0.0005, 0.015, 4) * 0.6 * k)
        whine = bp(noise(0.25), 1800 - 300 * i, 0.5) * env_ad(int(0.25 * SR), 0.01, 0.07, 3) * 0.28 * k   # короткий свист пули, не тон
        parts.append(at(mix(sat(hit, 1.8), whine), 0.17 + 0.15 * i, 1.0))
    S["ricochet"] = post(mix(*parts), 0.16, 0.6)
    S["beam"] = post(mix(lp(noise(1.5), np.linspace(150, 1600, int(1.5 * SR)), 2) * np.linspace(0.1, 1, int(1.5 * SR)) * 1.6, choir(110, 1.5, "ah", 0.8, 0.5, 0.5), rush(1.5, 400, 5500, 1.6) * 0.8, at(boom(0.9, 130, 30, 1.6), 0.7, 1.7), grit_buzz(1.5, 60, 0.35) * np.linspace(0.2, 1, int(1.5 * SR))), 0.25, 1.3)
    S["hammer"] = post(mix(boom(1.0, 110, 28, 1.7), at(metal(196, 1.2, 0.9), 0.02, 1.3), rattle(0.6, 14) * 0.6, lp(noise(0.8), 260) * env_ad(int(0.8 * SR), 0.005, 0.35) * 0.9), 0.22, 1.1)
    S["wall"] = post(mix(boom(0.7, 90, 30, 1.4), lp(noise(0.9), 500) * env_ad(int(0.9 * SR), 0.05, 0.45, 2) * 1.0, rattle(0.7, 18) * 0.5, at(metal(147, 0.9, 0.6), 0.15, 1.1)), 0.22)
    S["anvil"] = post(mix(boom(1.2, 105, 26, 1.9), metal(130, 2.4, 1.0), at(metal(196, 2.2, 0.7), 0.03, 2.5), at(metal(311, 2.0, 0.4), 0.05, 2.5), crackles(0.3, 8, 2500, 0.6)), 0.3, 1.6)
    S["veil"] = post(mix(rush(1.3, 250, 1400, 1.0, 1.0, 0.9), choir(147, 1.3, "oo", 0.8, 0.4, 0.5), bp(noise(1.3), 2200, 1.2) * np.sin(np.pi * np.linspace(0, 1, int(1.3 * SR))) * 0.35), 0.35, 1.4)
    S["thrall"] = post(mix(choir(185, 1.1, "oh", 0.9, 0.08, 0.7) * np.linspace(1, 0.4, int(1.1 * SR)), rush(0.9, 2500, 300, 0.6, 1.0, 0.8), metal(98, 1.2, 0.6), boom(0.5, 90, 35, 0.9)), 0.3, 1.3)
    S["calm"] = post(mix(boom(1.3, 90, 24, 1.8), choir(98, 2.0, "oo", 1.0, 0.3, 1.0), rush(1.8, 3500, 150, 0.5, 1.0, 0.9), metal(82, 2.2, 0.6)), 0.35, 1.8)
    S["soundwave"] = post(mix(boom(0.8, 140, 40, 1.6), rush(0.6, 400, 4500, 0.6, 0.9, 1.1), metal(262, 0.8, 0.5), lp(noise(0.5), 700) * env_ad(int(0.5 * SR), 0.003, 0.2) * 0.8), 0.25)
    S["bell"] = post(mix(metal(147, 3.0, 1.2), at(metal(220, 2.6, 0.8), 0.18, 3.0), boom(0.5, 100, 40, 0.9)), 0.35, 2.2)
    S["alarm"] = post(mix(*[at(metal(f, 2.0, 0.9), 0.3 * i, 2.8) for i, f in enumerate([196, 147, 196, 147])], boom(0.8, 90, 30, 1.5), rush(1.5, 1200, 200, 0.9, 1.0, 0.6)), 0.35, 2.0)
    S["harpoon"] = post(mix(rattle(0.5, 22) * 1.0, at(rush(0.25, 3500, 700, 0.4), 0.05, 0.6), at(boom(0.25, 160, 60, 1.2), 0.22, 0.6), at(m2.wet(0.2) if hasattr(m2, "wet") else lp(noise(0.2), 900) * env_ad(int(0.2 * SR), 0.001, 0.08), 0.22, 0.6)), 0.12, 0.6)
    S["cleave"] = post(mix(rush(0.28, 600, 4800, 0.4, 0.9, 1.3), at(boom(0.35, 120, 38, 1.5), 0.12, 0.5), at(lp(noise(0.2), 900) * env_ad(int(0.2 * SR), 0.001, 0.08), 0.12, 0.5), crackles(0.2, 5, 2500, 0.5)), 0.15, 0.6)
    S["final"] = post(mix(rush(0.4, 500, 6000, 0.4, 0.9, 1.4), at(boom(1.4, 100, 24, 2.0), 0.22, 1.8), at(choir(110, 1.2, "ah", 1.0, 0.03, 0.7), 0.22, 1.8), at(metal(98, 1.6, 0.7), 0.22, 1.8), at(rattle(0.5, 12) * 0.5, 0.25, 1.8)), 0.3, 1.5)
    # лужа огня: булькающий низ, шипение, вспышка
    bub = np.zeros(int(1.2 * SR))
    for i in range(10):
        s = np.random.default_rng(300 + i).uniform(0.05, 1.0)
        f = np.random.default_rng(400 + i).uniform(150, 420)
        bub = bub + at(thump(f, f * 0.5, 0.09, 0.9) * 0.6, s, 1.2)
    S["puddle"] = post(mix(lp(noise(1.2), 700) * env_ad(int(1.2 * SR), 0.02, 0.6, 2.0) * 0.9, bub, sizzle(1.2, 0.7), rush(0.5, 250, 1800, 0.6, 0.9, 0.9)), 0.22)
    S["ash_shell"] = post(mix(boom(0.7, 150, 40, 1.6), rush(0.6, 1500, 300, 0.5, 0.9, 1.1), crackles(0.6, 16, 1500, 0.7), lp(noise(0.7), 600) * env_ad(int(0.7 * SR), 0.01, 0.3) * 0.7, sizzle(0.6, 0.4)), 0.25)
    rain = np.zeros(int(2.2 * SR))
    for i in range(10):
        s = np.random.default_rng(500 + i).uniform(0.2, 1.9)
        rain = rain + at(boom(0.35, np.random.default_rng(600 + i).uniform(90, 170), 40, 1.0) * 0.6, s, 2.2)
    S["ash_rain"] = post(mix(lp(noise(2.2), 1400) * env_ad(int(2.2 * SR), 0.4, 1.8, 1.4) * 0.9, rush(2.2, 500, 3000, 1.3, 1.0, 0.6), rain, crackles(2.0, 30, 1800, 0.6), boom(0.9, 80, 26, 1.3), choir(82, 2.0, "oo", 0.6, 0.6, 0.9)), 0.3, 1.6)
    return S


if __name__ == "__main__":
    for k, v in build().items():
        g.save("s_" + k, trim(k, v), q=4)
