#!/usr/bin/env python3
"""Синтез всего звука игры: музыка (слои-стемы) и эффекты. Всё сделано кодом, своё, без чужих сэмплов.

Запуск: python3 tools/gen_audio.py   (нужны numpy и ffmpeg). Кладёт .ogg в assets/audio/.
Звуки детерминированы (seed), так что пересборка даёт те же файлы.
"""
import os
import subprocess
import tempfile
import wave
import numpy as np

SR = 32000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(7)


# ---------------------------------------------------------------- базовые кирпичи
class A(np.ndarray):
    """Массив, который при сложении дополняет короткий нулями, а при умножении режет по короткому."""

    def __add__(self, o):
        if isinstance(o, np.ndarray) and o.ndim == 1 and o.shape != self.shape:
            n = max(len(self), len(o))
            a = np.zeros(n); a[:len(self)] = self
            b = np.zeros(n); b[:len(o)] = o
            return (a + b).view(A)
        return np.add(self, o).view(A)
    __radd__ = __add__

    def __mul__(self, o):
        if isinstance(o, np.ndarray) and o.ndim == 1 and o.shape != self.shape:
            n = min(len(self), len(o))
            return (np.asarray(self)[:n] * np.asarray(o)[:n]).view(A)
        return np.multiply(self, o).view(A)
    __rmul__ = __mul__


def wrapA(fn):
    def w(*a, **k):
        return np.asarray(fn(*a, **k)).view(A)
    w.__name__ = fn.__name__
    return w

def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def env_ad(n, a, d, curve=3.0):
    """Атака и экспоненциальный спад."""
    t = np.arange(n) / SR
    e = np.exp(-curve * t / max(d, 1e-3))
    ai = max(int(a * SR), 1)
    e[:ai] *= np.linspace(0, 1, ai)
    return e


def osc(f, dur, kind="sine"):
    """f: число или массив частот на каждый отсчёт."""
    n = int(dur * SR)
    f = np.broadcast_to(np.asarray(f, dtype=float), (n,))
    ph = np.cumsum(f) / SR
    if kind == "sine":
        return np.sin(2 * np.pi * ph)
    if kind == "saw":
        return 2 * (ph % 1.0) - 1
    if kind == "square":
        return np.sign(np.sin(2 * np.pi * ph))
    if kind == "tri":
        return 2 * np.abs(2 * (ph % 1.0) - 1) - 1
    raise ValueError(kind)


def noise(dur):
    return rng.standard_normal(int(dur * SR))


def lowpass(x, fc):
    """Однополюсный фильтр; fc — число или массив."""
    fc = np.broadcast_to(np.asarray(fc, dtype=float), x.shape)
    a = 1 - np.exp(-2 * np.pi * fc / SR)
    y = np.empty_like(x)
    s = 0.0
    for i in range(len(x)):
        s += a[i] * (x[i] - s)
        y[i] = s
    return y


def lp(x, fc, order=2):
    for _ in range(order):
        x = lowpass(x, fc)
    return x


def hp(x, fc):
    return x - lowpass(x, fc)


def bp(x, fc, w=0.5):
    return lp(hp(x, fc * (1 - w * 0.5)), fc * (1 + w * 0.5), 1)


def sweep(f0, f1, dur, curve=2.0):
    t = np.linspace(0, 1, int(dur * SR))
    return f1 + (f0 - f1) * (1 - t) ** curve if f0 > f1 else f0 + (f1 - f0) * t ** curve


def fadeio(x, a=0.004, b=0.01):
    n = len(x)
    ai, bi = int(a * SR), int(b * SR)
    if ai:
        x[:ai] *= np.linspace(0, 1, ai)
    if bi:
        x[-bi:] *= np.linspace(1, 0, bi)
    return x


def norm(x, peak=0.9):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def mix(*parts, dur=None):
    n = max(len(p) for p in parts) if dur is None else int(dur * SR)
    y = np.zeros(n)
    for p in parts:
        y[:min(n, len(p))] += p[:n]
    return y


def at(x, start, total):
    y = np.zeros(int(total * SR))
    s = int(start * SR)
    m = min(len(x), len(y) - s)
    if m > 0:
        y[s:s + m] = x[:m]
    return y


def echo(x, delay, fb, taps):
    y = x.copy()
    d = int(delay * SR)
    for i in range(1, taps + 1):
        sh = np.zeros_like(x)
        if d * i < len(x):
            sh[d * i:] = x[:len(x) - d * i]
        y += sh * (fb ** i)
    return y


def save(name, x, stereo=False, q=3, ar=None, mono=False):
    path = os.path.join(OUT, name + ".ogg")
    os.makedirs(OUT, exist_ok=True)
    x = np.asarray(x)
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(2 if stereo else 1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp] + (["-ar", str(ar)] if ar else []) + (["-ac", "1"] if mono else []) + ["-c:a", "libvorbis", "-q:a", str(q), path], check=True)
    os.unlink(tmp)
    print("%-14s %5.2f с  %4d КБ" % (name, len(x) / SR, os.path.getsize(path) / 1024))


for _n in ["env_ad", "osc", "noise", "lowpass", "lp", "hp", "bp", "fadeio", "norm", "mix", "at", "echo", "sweep"]:
    globals()[_n] = wrapA(globals()[_n])


# ---------------------------------------------------------------- голоса
def bell(f, dur, bright=1.0):
    """Колокольный звон: негармонические обертоны."""
    n = int(dur * SR)
    y = np.zeros(n)
    for ratio, amp, dec in [(1, 1, 1), (2.0, 0.6, 0.7), (2.76, 0.5, 0.55), (4.07, 0.35 * bright, 0.4), (5.4, 0.25 * bright, 0.3), (0.5, 0.5, 1.2)]:
        y += amp * osc(f * ratio, dur) * env_ad(n, 0.002, dur * dec / 2.2, 3.5)
    return y


def pluck(f, dur):
    n = int(dur * SR)
    y = osc(f, dur, "tri") * 0.7 + osc(f * 2.01, dur, "sine") * 0.25
    return y * env_ad(n, 0.003, dur * 0.45)


def thump(f0, f1, dur, punch=1.0):
    n = int(dur * SR)
    fr = f1 + (f0 - f1) * np.exp(-np.arange(n) / SR * 30)
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * env_ad(n, 0.001, dur * 0.35, 4) * punch


def crack(dur, fc=3000, d=0.05):
    n = int(dur * SR)
    return hp(noise(dur), fc) * env_ad(n, 0.0005, d, 4)


def whoosh(dur, f0, f1, peak=0.5, w=0.7):
    n = int(dur * SR)
    fc = np.exp(np.linspace(np.log(f0), np.log(f1), n))
    y = bp(noise(dur), fc, w)
    e = np.sin(np.pi * np.linspace(0, 1, n) ** peak) ** 1.5
    return y * e


def zap(f0, f1, dur, kind="saw"):
    n = int(dur * SR)
    f = np.exp(np.linspace(np.log(f0), np.log(f1), n))
    return osc(f, dur, kind) * env_ad(n, 0.002, dur * 0.5, 3)


def rattle(dur, hits=7):
    y = np.zeros(int(dur * SR))
    for i in range(hits):
        s = rng.uniform(0, dur * 0.8)
        k = bp(noise(0.05), rng.uniform(1500, 4000), 0.5) * env_ad(int(0.05 * SR), 0.0005, 0.015, 3)
        y += at(k, s, dur) * rng.uniform(0.4, 1)
    return y


def reverb_ir(dur, tone=3000):
    n = int(dur * SR)
    ir = noise(dur) * np.exp(-5.0 * np.arange(n) / n * (3.0 / max(dur, 0.1)) * dur / 1.0)
    ir = lowpass(ir, tone)
    ir[0] = 0
    return ir / np.sqrt(np.sum(ir ** 2))


def verb(x, wet=0.3, dur=1.2, tone=3500, circular=False):
    ir = reverb_ir(dur, tone)
    n = len(x) if circular else len(x) + len(ir)
    N = int(2 ** np.ceil(np.log2(n * (1 if circular else 1) + (0 if circular else 1))))
    if circular:
        # кольцевая свёртка: IR сворачивается в длину петли, шва нет
        irc = np.zeros(len(x))
        for i in range(0, len(ir), len(x)):
            seg = ir[i:i + len(x)]
            irc[:len(seg)] += seg
        y = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(irc), len(x))
        return x * (1 - wet) + y * wet
    y = np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(ir, N), N)[:n]
    out = np.zeros(n)
    out[:len(x)] += x * (1 - wet)
    out += y * wet
    return out


def finish(x, tail=0.0, peak=0.9):
    return fadeio(norm(x, peak), 0.002, 0.02)


# ---------------------------------------------------------------- эффекты
def sfx():
    S = {}

    # Обычные атаки
    def atk_bow(var):
        f = 900 + 140 * var
        y = zap(f * 1.6, f * 0.7, 0.11, "tri") * 0.6 + crack(0.1, 4000, 0.025) * 0.7 + whoosh(0.14, 3500, 900, 0.6) * 0.5
        return finish(y)

    def atk_slash(var):
        y = whoosh(0.2, 700 + 150 * var, 3500, 0.5) * 0.7 + crack(0.12, 1800, 0.04) * 0.8 + thump(180, 70, 0.12) * 0.6
        return finish(y)
    S["atk_ranged"] = atk_bow(0)
    S["atk_ranged2"] = atk_bow(1)
    S["atk_melee"] = atk_slash(0)
    S["atk_melee2"] = atk_slash(1)

    # Твари
    S["hit"] = finish(thump(220, 90, 0.1) * 0.7 + crack(0.07, 2500, 0.02) * 0.6)
    S["hit2"] = finish(thump(260, 110, 0.09) * 0.7 + crack(0.06, 3200, 0.02) * 0.6)
    S["die"] = finish(rattle(0.55, 11) * 0.8 + thump(150, 45, 0.3) * 0.5 + whoosh(0.4, 900, 200, 0.4, 0.9) * 0.3)
    S["die2"] = finish(rattle(0.5, 8) * 0.8 + thump(130, 50, 0.28) * 0.5)
    S["die_big"] = finish(thump(110, 28, 0.9, 1.2) + rattle(0.8, 16) * 0.5 + lp(noise(0.9), 400) * env_ad(int(0.9 * SR), 0.01, 0.4) * 0.8)
    S["spit"] = finish(zap(500, 1400, 0.16, "saw") * 0.35 + whoosh(0.18, 1500, 500, 0.5) * 0.5)
    S["enemy_hit"] = finish(thump(300, 110, 0.07) * 0.6 + crack(0.05, 2000, 0.015) * 0.6)

    # Маяк
    S["lh_hit"] = finish(bell(180, 1.1, 0.6) * 0.8 + thump(120, 50, 0.2) * 0.7)
    S["lh_warn"] = finish(bell(330, 1.4) + bell(247, 1.4) * 0.8)

    # Герой
    S["hurt"] = finish(thump(200, 70, 0.18) * 0.8 + bp(noise(0.14), 700, 0.8) * env_ad(int(0.14 * SR), 0.001, 0.05) * 0.8)
    S["hero_die"] = finish(thump(140, 35, 0.9, 1.2) + bell(110, 1.5, 0.3) * 0.4 + whoosh(0.9, 1500, 120, 0.7) * 0.4)
    S["respawn"] = finish(mix(bell(523, 1.2) * 0.5, at(bell(784, 1.2) * 0.5, 0.12, 1.4), at(bell(1047, 1.2) * 0.4, 0.24, 1.4)))
    S["recall"] = finish(whoosh(0.5, 300, 4000, 1.2, 0.9) * 0.8 + bell(880, 0.6) * 0.3)

    # Интерфейс/награды
    S["coin"] = finish(mix(bell(1568, 0.35, 1.3) * 0.7, at(bell(2093, 0.4, 1.3) * 0.7, 0.05, 0.5)))
    S["levelup"] = finish(mix(*[at(bell(f, 1.0) * 0.6, 0.09 * i, 1.4) for i, f in enumerate([392, 494, 587, 784])]))
    S["facet"] = finish(mix(crack(0.08, 2500, 0.03), bell(1318, 0.9, 1.4) * 0.8, at(bell(1760, 0.8, 1.4) * 0.5, 0.06, 1.0)))
    S["buy"] = finish(mix(*[at(bell(f, 0.5, 1.4) * 0.55, 0.045 * i, 0.9) for i, f in enumerate([1568, 1976, 2349])], crack(0.05, 3000, 0.02) * 0.4))
    S["sell"] = finish(mix(thump(300, 120, 0.06) * 0.5, at(bell(1175, 0.5, 1.3) * 0.6, 0.02, 0.8), at(bell(1568, 0.5, 1.3) * 0.4, 0.07, 0.8)))
    S["craft"] = finish(mix(crack(0.1, 2200, 0.04), bell(660, 1.0, 1.2) * 0.6, at(bell(990, 1.1, 1.4) * 0.5, 0.08, 1.3), at(bell(1320, 1.2, 1.4) * 0.4, 0.16, 1.4), whoosh(0.4, 1500, 6000, 0.7) * 0.25))
    S["amber"] = finish(mix(bell(1245, 0.9, 1.5) * 0.6, at(bell(1865, 0.9, 1.5) * 0.4, 0.05, 1.2)), peak=0.7)
    S["nocast"] = finish(thump(140, 100, 0.1) * 0.5 + bp(noise(0.08), 400) * env_ad(int(0.08 * SR), 0.001, 0.03) * 0.3, peak=0.5)
    S["ui"] = finish(bell(1100, 0.25, 1.2) * 0.6, peak=0.6)
    S["nest_hit"] = finish(thump(90, 40, 0.3, 1.1) + lp(noise(0.35), 600) * env_ad(int(0.35 * SR), 0.003, 0.15) * 0.6)
    S["nest_die"] = finish(thump(70, 20, 1.6, 1.3) + lp(noise(1.6), 500) * env_ad(int(1.6 * SR), 0.01, 0.8) * 0.9 + whoosh(1.4, 3000, 150, 0.8) * 0.5)

    # События
    S["wave_horn"] = _horn(0.0)
    S["herald"] = finish(mix(osc(sweep(90, 55, 1.6), 1.6, "saw") * 0.5, osc(sweep(95, 58, 1.6), 1.6, "saw") * 0.4, lp(noise(1.6), 300) * 0.8) * env_ad(int(1.6 * SR), 0.15, 1.3, 2.2), peak=0.95)
    S["tier_up"] = finish(mix(bell(196, 2.2, 0.6) * 0.9, at(bell(147, 2.2, 0.5) * 0.8, 0.5, 2.7)))
    S["storm"] = finish(mix(lp(noise(2.4), 350) * np.sin(np.pi * np.linspace(0, 1, int(2.4 * SR))) ** 0.8, whoosh(2.4, 200, 1800, 1.3, 0.9) * 0.5, thump(60, 35, 1.0, 1.2) * 0.8), peak=0.95)
    S["win"] = _stinger(True)
    S["lose"] = _stinger(False)

    # Умения: по id (см. config/heroes.json)
    S["flare"] = finish(mix(whoosh(0.5, 400, 3500, 0.5) * 0.8, zap(1800, 500, 0.4, "saw") * 0.3, crack(0.2, 3000, 0.1) * 0.5))
    S["ricochet"] = finish(mix(*[at(zap(2200 - 250 * i, 700, 0.09, "square") * 0.5 + crack(0.06, 4500, 0.02) * 0.6, 0.1 * i, 0.6) for i in range(4)]))
    S["beam"] = finish(mix(osc(sweep(300, 1400, 1.0, 3), 1.0, "saw") * 0.35, osc(sweep(305, 1410, 1.0, 3), 1.0, "square") * 0.2, whoosh(1.0, 800, 6000, 0.8) * 0.5, thump(90, 40, 0.5, 0.8)) * env_ad(int(SR), 0.04, 0.9, 1.5), peak=0.95)
    S["hammer"] = finish(thump(150, 38, 0.7, 1.4) + crack(0.15, 1500, 0.06) * 0.8 + bell(220, 0.8, 0.5) * 0.4 + lp(noise(0.5), 500) * env_ad(int(0.5 * SR), 0.002, 0.2) * 0.6, peak=0.95)
    S["wall"] = finish(mix(thump(110, 50, 0.4, 1.0), bell(330, 1.0, 0.5) * 0.5, bp(noise(0.6), 900, 0.8) * env_ad(int(0.6 * SR), 0.01, 0.25) * 0.6))
    S["anvil"] = finish(mix(thump(100, 40, 0.8, 1.4), bell(262, 2.0, 1.0) * 0.8, at(bell(392, 1.8, 1.0) * 0.5, 0.04, 2.0), crack(0.1, 2000, 0.05)), peak=0.95)
    S["veil"] = finish(mix(whoosh(1.1, 300, 1500, 1.1, 0.9) * 0.9, osc(sweep(400, 250, 1.1), 1.1, "sine") * 0.2) * np.sin(np.pi * np.linspace(0, 1, int(1.1 * SR))))
    S["thrall"] = finish(mix(osc(sweep(300, 120, 0.9), 0.9, "saw") * 0.2, whoosh(0.9, 2500, 300, 0.7, 0.9) * 0.7, bell(220, 1.0, 0.5) * 0.3) * env_ad(int(0.9 * SR), 0.05, 0.7, 2))
    S["calm"] = finish(mix(thump(80, 30, 1.0, 1.0), whoosh(1.5, 3000, 200, 0.6, 0.9) * 0.7, bell(130, 2.0, 0.4) * 0.5, bell(196, 2.0, 0.4) * 0.4), peak=0.95)
    S["soundwave"] = finish(mix(osc(sweep(260, 520, 0.45, 1.5), 0.45, "square") * 0.25, whoosh(0.5, 500, 3000, 0.6) * 0.8, thump(110, 55, 0.3, 0.7)))
    S["bell"] = finish(mix(bell(294, 2.4, 1.0) * 0.9, at(bell(440, 2.0, 1.0) * 0.5, 0.15, 2.4)))
    S["alarm"] = finish(mix(*[at(bell(f, 0.6, 1.3) * 0.7, 0.22 * i, 2.0) for i, f in enumerate([523, 392, 523, 392, 523])], thump(80, 35, 0.6, 1.0)), peak=0.95)
    S["harpoon"] = finish(mix(crack(0.12, 1500, 0.05) * 0.8, whoosh(0.22, 4000, 800, 0.5) * 0.7, at(rattle(0.35, 12) * 0.5, 0.05, 0.5), at(thump(160, 60, 0.12) * 0.8, 0.2, 0.5)))
    S["cleave"] = finish(mix(whoosh(0.3, 500, 4000, 0.4) * 0.9, thump(130, 45, 0.3, 1.1), crack(0.1, 1800, 0.05) * 0.8))
    S["final"] = finish(mix(whoosh(0.35, 400, 5000, 0.4) * 0.9, at(thump(110, 30, 0.8, 1.5), 0.2, 1.1), at(crack(0.2, 1500, 0.1), 0.2, 1.1), at(bell(110, 1.2, 0.5) * 0.5, 0.2, 1.4)), peak=0.95)
    S["puddle"] = finish(mix(lp(noise(0.9), 900) * env_ad(int(0.9 * SR), 0.01, 0.5) * 0.9, *[at(thump(rng.uniform(250, 450), 120, 0.08) * 0.5, rng.uniform(0.05, 0.8), 1.0) for _ in range(6)], whoosh(0.5, 300, 1800, 0.6) * 0.5))
    S["ash_shell"] = finish(mix(thump(160, 55, 0.35, 1.0), whoosh(0.45, 1200, 400, 0.6) * 0.8, crack(0.25, 1000, 0.1) * 0.7, lp(noise(0.5), 800) * env_ad(int(0.5 * SR), 0.01, 0.2) * 0.5))
    S["ash_rain"] = finish(mix(lp(noise(1.6), 1200) * env_ad(int(1.6 * SR), 0.3, 1.4, 1.5) * 0.7, whoosh(1.6, 600, 2500, 1.2) * 0.4, *[at(thump(rng.uniform(100, 200), 40, 0.15) * 0.6, rng.uniform(0.2, 1.4), 1.7) for _ in range(7)], thump(70, 30, 0.8, 1.0)), peak=0.95)
    return S


def _horn(_):
    """Рог большой волны: два низких тона, нарастание."""
    dur = 2.2
    n = int(dur * SR)
    f = 98.0
    y = np.zeros(n)
    for fi, a in [(f, 1.0), (f * 1.5, 0.6), (f * 2.0, 0.4), (f * 3.0, 0.2)]:
        y += a * osc(fi * (1 + 0.004 * np.sin(2 * np.pi * 5 * t_axis(dur))), dur, "saw")
    y = lp(y, np.linspace(250, 1100, n), 2)
    e = np.minimum(np.linspace(0, 1, n) * 6, 1) * np.exp(-np.maximum(np.linspace(0, dur, n) - 1.2, 0) * 2.5)
    y = verb(y * e, 0.25, 1.2)
    return finish(y, peak=0.95)


def _stinger(win):
    notes = [(262, 0), (330, 0.18), (392, 0.36), (523, 0.6)] if win else [(262, 0), (233, 0.35), (196, 0.7), (131, 1.1)]
    parts = []
    for f, s in notes:
        parts.append(at(bell(f, 2.5, 0.7) * 0.6, s, 3.8))
        parts.append(at(lp(osc(f, 2.2, "saw"), 900, 2) * env_ad(int(2.2 * SR), 0.05, 1.2) * 0.25, s, 3.8))
    if not win:
        parts.append(at(thump(70, 30, 1.2, 1.2), 1.1, 3.8))
    return finish(verb(mix(*parts, dur=3.8), 0.3, 1.5), peak=0.95)


# ---------------------------------------------------------------- музыка
BPM = 96.0
BEAT = 60.0 / BPM
BARS = 8
LOOP = BARS * 4 * BEAT   # 20 с
NL = int(LOOP * SR)


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12.0)


# Ля минор, 8 тактов: Am | Am | F | F | C | G | Dm | E(Am)
CHORDS = [(57, [57, 60, 64]), (57, [57, 60, 64]), (53, [53, 57, 60]), (53, [53, 57, 60]),
          (48, [48, 55, 64]), (55, [55, 59, 62]), (50, [50, 57, 62]), (52, [52, 56, 59])]


def place(buf, x, t0):
    """Вставить звук в кольцевой буфер (хвост заворачивается на начало: шов не слышен)."""
    i = int(t0 * SR) % len(buf)
    n = len(x)
    first = min(n, len(buf) - i)
    buf[i:i + first] += x[:first]
    rest = n - first
    while rest > 0:
        m = min(rest, len(buf))
        buf[:m] += x[first:first + m]
        first += m
        rest -= m


def music():
    bar = 4 * BEAT
    # ---- pad: тёмные сложенные пилы, медленный фильтр
    pad = np.zeros(NL)
    for bi, (root, notes) in enumerate(CHORDS):
        d = bar * 1.0 + 1.5
        n = int(d * SR)
        seg = np.zeros(n)
        for nt in notes + [root - 12]:
            for det in (-0.12, 0.0, 0.14):
                seg += osc(midi(nt) * (2 ** (det / 12.0)), d, "saw") * (0.5 if nt == root - 12 else 0.3)
        seg = lp(seg, 650 + 250 * np.sin(np.linspace(0, np.pi, n)), 2)
        e = np.minimum(np.linspace(0, d, n) / 1.2, 1) * np.minimum((d - np.linspace(0, d, n)) / 1.4, 1)
        place(pad, seg * np.clip(e, 0, 1) * 0.55, bi * bar)
    pad = verb(pad, 0.35, 2.2, 2500, circular=True)
    # ---- ветер/дыхание тумана: длинный шум с медленной огибающей
    wind = bp(noise(LOOP), 500 + 300 * np.sin(2 * np.pi * np.arange(NL) / NL * 2), 0.9) * (0.5 + 0.5 * np.sin(2 * np.pi * np.arange(NL) / NL * 2 - 1.0))
    pad = pad + wind * 0.6
    # ---- колокольчики: редкая арпеджио-линия
    bells = np.zeros(NL)
    pattern = [0, 2, 1, 2, 0, 1, 2, 1]
    for bi, (root, notes) in enumerate(CHORDS):
        for k in range(8):
            if bi % 2 == 1 and k % 2 == 1:
                continue
            nt = notes[pattern[k] % 3] + 12 + (12 if k % 4 == 3 else 0)
            place(bells, bell(midi(nt), 1.6, 0.6) * 0.35, bi * bar + k * BEAT * 0.5 + (0 if k % 2 == 0 else 0.0))
    bells = verb(echo(bells, BEAT * 0.75, 0.4, 3), 0.35, 1.8, 4000, circular=True)
    # ---- бой-слой 1: глухие барабаны
    drums = np.zeros(NL)
    for b in range(BARS * 4):
        t0 = b * BEAT
        hard = (b % 4 == 0)
        place(drums, thump(95, 38, 0.45, 1.0) * (0.95 if hard else 0.0), t0)
        if b % 4 == 2:
            place(drums, thump(130, 55, 0.35, 0.8) * 0.8, t0)
        place(drums, thump(150, 70, 0.22, 0.6) * 0.5, t0 + BEAT * 0.75) if b % 2 == 1 else None
    drums = verb(drums, 0.2, 1.0, 2500, circular=True)
    # ---- бой-слой 2: ритм-бас и тяжёлые аккорды
    drive = np.zeros(NL)
    for bi, (root, notes) in enumerate(CHORDS):
        for k in range(8):
            nt = root - 12 + (0 if k % 4 != 3 else 7)
            d = BEAT * 0.5
            y = lp(osc(midi(nt), d, "saw") + 0.6 * osc(midi(nt) * 2.003, d, "square"), 700, 2) * env_ad(int(d * SR), 0.004, d * 0.9, 2.2)
            place(drive, y * (0.9 if k % 2 == 0 else 0.6), bi * bar + k * BEAT * 0.5)
        # мощные «медные» удары на 1 и 3 доли
        for beat in (0, 2):
            d = BEAT * 1.6
            n = int(d * SR)
            y = sum(osc(midi(nt + 12), d, "saw") for nt in notes) * env_ad(n, 0.05, d * 0.7, 2.0)
            y = lp(y, np.linspace(500, 1800, n), 2) * 0.28
            place(drive, y, bi * bar + beat * BEAT)
        # хай-хэт по восьмым
        for k in range(8):
            place(drive, hp(noise(0.05), 6000) * env_ad(int(0.05 * SR), 0.0005, 0.012) * (0.35 if k % 2 == 0 else 0.2), bi * bar + k * BEAT * 0.5)
    drive = verb(drive, 0.2, 1.0, 3000, circular=True)

    def stereo(x, shift=0.012):
        d = int(shift * SR)
        return np.stack([x, np.roll(x, d)], axis=1)

    stems = {"m_pad": pad, "m_bells": bells, "m_drums": drums, "m_drive": drive}
    for name, x in stems.items():
        x = norm(x, 0.8)
        # края петли: стем зациклен кольцевой сверткой, шов не нужен
        # моно 24 кГц: четыре стрима Vorbis в браузере декодируются на главном потоке, телефон их не тянул в стерео 32 кГц
        save(name, stereo(x).reshape(-1), stereo=True, q=2, ar=24000, mono=True)
    # Для телефона: два готовых микса вместо четырёх слоёв, чтобы декодировать один стрим, а не четыре
    st = {k: norm(v, 0.8) for k, v in stems.items()}
    calm = st["m_pad"] * 0.9 + st["m_bells"] * 0.8
    battle = st["m_pad"] * 0.7 + st["m_bells"] * 0.4 + st["m_drums"] * 0.9 + st["m_drive"] * 0.9
    for name, x in (("m_calm", calm), ("m_battle", battle)):
        x = norm(x, 0.8)
        save(name, stereo(x).reshape(-1), stereo=True, q=1, ar=22050, mono=True)


if __name__ == "__main__":
    import sys
    only = sys.argv[1] if len(sys.argv) > 1 else "all"
    if only in ("all", "sfx"):
        for k, v in sfx().items():
            save("s_" + k, v)
    if only in ("all", "music"):
        music()
