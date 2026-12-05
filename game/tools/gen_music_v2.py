#!/usr/bin/env python3
"""Тёмная музыка и «мясные» звуки, версия 2. Использует кирпичи из gen_audio.py.

python3 tools/gen_music_v2.py <папка>   — три варианта музыки и демо-набор эффектов.
Всё синтезировано кодом (хор формантами, дроны, тайко, струнный остинато), чужих сэмплов нет.
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_audio as g
from gen_audio import SR, osc, noise, lp, hp, bp, norm, mix, at, env_ad, thump, bell, whoosh, crack, rattle, verb, echo, A, midi, place

OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/music_v2"
os.makedirs(OUT, exist_ok=True)
g.OUT = OUT

VOWELS = {  # форманты (Гц), усиление
    "ah": [(800, 1.0, 90), (1150, 0.5, 110), (2900, 0.15, 200)],
    "oh": [(450, 1.0, 70), (800, 0.4, 90), (2830, 0.08, 200)],
    "oo": [(325, 1.0, 60), (700, 0.2, 80), (2530, 0.05, 200)],
}


def choir(f0, dur, vowel="ah", voices=3, vib=5.0, level=1.0, attack=1.2, release=1.5):
    """Хор: гармоники голоса, взвешенные формантами гласной, с вибрато и дыханием."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for v in range(voices):
        det = (v - (voices - 1) / 2) * 0.35 / 12.0
        phase = rng_phase = np.random.default_rng(100 + v).uniform(0, 6.28)
        vibr = 1 + 0.004 * np.sin(2 * np.pi * (vib + 0.3 * v) * t + v)
        freq = f0 * 2 ** (det / 1.0) * vibr
        ph = np.cumsum(freq) / SR
        nh = int(min(40, 5000 // max(f0, 40)))
        for k in range(1, nh + 1):
            fk = k * f0
            a = 0.0
            for (F, G, bw) in VOWELS[vowel]:
                a += G * np.exp(-0.5 * ((fk - F) / bw) ** 2)
            a = a / (k ** 0.35) * 0.9 + (0.06 / k)
            out += a * np.sin(2 * np.pi * k * ph + phase * k)
    out += lp(noise(dur), 2500, 1) * 0.015   # дыхание
    e = np.minimum(t / attack, 1) * np.minimum((dur - t) / release, 1)
    return out * np.clip(e, 0, 1) * level / voices


def drone(f, dur, level=1.0, swell=0.0):
    n = int(dur * SR)
    y = osc(f, dur, "sine") * 1.0 + osc(f * 2, dur, "sine") * 0.35 + osc(f * 3.003, dur, "sine") * 0.12
    sa = osc(f * 1.004, dur, "saw") + osc(f * 0.996, dur, "saw")
    y = y + lp(sa, 220 + 140 * np.sin(np.linspace(0, 2 * np.pi * (1 + swell), n)), 2) * 0.35
    return y * level


def taiko(level=1.0, size=1.0):
    d = 1.4 * size
    n = int(d * SR)
    body = thump(110 * 1.0, 38, d, 1.3) * 1.0
    skin = bp(noise(d), 180, 0.8) * env_ad(n, 0.001, 0.12, 4) * 0.9
    slap = hp(noise(0.05), 1500) * env_ad(int(0.05 * SR), 0.0005, 0.015, 4) * 0.35
    return np.tanh((body + skin + slap) * 1.4) * level


def string_stab(f, dur, level=1.0):
    n = int(dur * SR)
    y = sum(osc(f * m, dur, "saw") * a for m, a in [(0.997, 0.5), (1.0, 0.7), (1.004, 0.5), (2.0, 0.2)])
    return lp(y, np.linspace(1800, 500, n), 2) * env_ad(n, 0.01, dur * 0.8, 2.5) * level * 0.5


def brass(f, dur, level=1.0):
    n = int(dur * SR)
    y = osc(f, dur, "saw") + osc(f * 1.005, dur, "saw") + 0.5 * osc(f * 0.5, dur, "saw")
    cut = 200 + 1500 * np.sin(np.pi * np.linspace(0, 1, n)) ** 2
    e = np.minimum(np.linspace(0, dur, n) / (dur * 0.45), 1) * np.minimum((dur - np.linspace(0, dur, n)) / (dur * 0.3), 1)
    return lp(y, cut, 2) * np.clip(e, 0, 1) * level * 0.45


def bass_exciter(x):
    """Телефонный динамик не играет ниже ~150 Гц: низ приглушаем, а его гармоники (2f, 3f) добавляем."""
    x = np.asarray(x)
    low = lp(x, 150, 2)
    mid = x - low
    m = np.max(np.abs(low)) + 1e-9
    harm = np.tanh(low / m * 3.0) * m
    harm = harm - lp(harm, 150, 2)          # только то, что выше 150 Гц
    return mid + 0.12 * low + 0.9 * harm


def finalize(name, x, q=4):
    x = bass_exciter(x)
    # громкость по тому, что слышно на телефоне (выше 150 Гц), а не по пику, который делает сабу
    X = np.fft.rfft(x)
    X[np.fft.rfftfreq(len(x), 1 / SR) < 150] = 0
    mid_rms = np.fft.irfft(X, len(x)).std()
    x = np.tanh(x * (0.09 / max(mid_rms, 1e-6)) * 0.8) / 0.8
    L = norm(x, 0.85)
    R = np.roll(L, int(0.011 * SR))
    st = np.stack([L, R], axis=1).reshape(-1)
    g.save(name, st, stereo=True, q=q)


def loop_buf(sec):
    return np.zeros(int(sec * SR))


# ------------------------------------------------------------------ вариант A: «Туман» (мрачный эмбиент, хор и дроны)
def track_fog():
    bpm = 60
    bar = 4 * 60 / bpm
    L = bar * 8
    buf = loop_buf(L)
    place(buf, drone(55.0, L + 2, 0.9), 0)           # A1 пол
    place(buf, drone(82.4, L + 2, 0.35, 1), 0)       # E2
    chords = [(220, [220, 261.6, 329.6], "oh"), (174.6, [174.6, 220, 261.6], "ah"), (146.8, [146.8, 174.6, 220], "oh"), (164.8, [164.8, 207.7, 246.9], "ah")]
    for i, (root, notes, vw) in enumerate(chords):
        for nt in notes:
            place(buf, choir(nt, bar * 2 + 2.5, vw, 3, level=0.9, attack=2.5, release=2.5), i * bar * 2)
        place(buf, choir(root / 2, bar * 2 + 2.5, "oo", 2, level=0.9, attack=3, release=2.5), i * bar * 2)
    for b in (0, 4):
        place(buf, bell(110, 7, 0.4) * 0.5 + bell(165, 7, 0.4) * 0.25, b * bar)
    wind = bp(noise(L), 400 + 300 * np.sin(2 * np.pi * np.arange(int(L * SR)) / (L * SR) * 3), 0.9) * 0.25
    buf = verb(buf + wind, 0.45, 3.5, 2200, circular=True)
    finalize("v1_tuman_ambient", buf)


# ------------------------------------------------------------------ вариант B: «Осада» (тайко, низкая медь, струнный остинато, хор)
def siege_stems():
    """Слои «Осады»: низ (дрон и медь), хор, барабаны тайко, струнный остинато. Одинаковая длина, зациклены."""
    bpm = 84
    beat = 60 / bpm
    bar = 4 * beat
    L = bar * 8
    buf = loop_buf(L)
    drums = loop_buf(L)
    roots = [38, 38, 39, 38, 41, 39, 38, 37]   # D, D, Eb (фригийский), D, F, Eb, D, C#
    for b in range(8):
        t0 = b * bar
        place(drums, taiko(1.0, 1.0), t0)
        place(drums, taiko(0.7, 0.8), t0 + 2 * beat)
        place(drums, taiko(0.5, 0.6), t0 + 2.5 * beat)
        place(drums, taiko(0.55, 0.7), t0 + 3.5 * beat)
        if b % 4 == 3:
            for k in range(6):
                place(drums, taiko(0.35 + 0.1 * k, 0.5), t0 + 3 * beat + k * beat / 6)
        place(drums, hp(noise(0.5), 900) * env_ad(int(0.5 * SR), 0.001, 0.18, 4) * 0.25, t0 + beat * 1.0)
    drums = verb(drums, 0.28, 2.2, 1800, circular=True)
    strings = loop_buf(L)
    for b in range(8):
        for k in range(8):
            nt = roots[b] + (0 if k % 4 != 3 else 12)
            place(strings, string_stab(midi(nt), beat * 0.45, 0.8 if k % 2 == 0 else 0.5), b * bar + k * beat * 0.5)
    strings = verb(strings, 0.25, 1.4, 2500, circular=True)
    for b in range(0, 8, 2):
        place(buf, brass(midi(roots[b] - 12), bar * 2.2, 1.0), b * bar)
    place(buf, drone(36.7, L + 1, 0.7), 0)
    chorus = loop_buf(L)
    for b in range(4, 8):
        for nt in (50, 53, 57):
            place(chorus, choir(midi(nt + (0 if b < 7 else -1)), bar * 1.1, "oh", 3, level=1.0, attack=0.25, release=0.5), b * bar)
    # тихий фон хора на первых четырёх тактах, чтобы спокойная фаза не была пустой
    for b in (0, 2):
        for nt in (50, 57):
            place(chorus, choir(midi(nt), bar * 2.2, "oo", 2, level=0.45, attack=1.2, release=1.2), b * bar)
    chorus = verb(chorus, 0.4, 3.0, 2500, circular=True)
    return {"pad": buf, "choir": chorus, "drums": drums, "strings": strings}


WEIGHTS = {"pad": 0.9, "choir": 0.9, "drums": 1.2, "strings": 0.9}


def track_siege():
    st = siege_stems()
    finalize("v2_osada_boevaya", sum(st[k] * WEIGHTS[k] for k in st))


def export_game(outdir):
    """Слои для игры: m_pad/m_bells/m_drums/m_drive (ПК) и два микса m_calm/m_battle (телефон)."""
    g.OUT = outdir
    st = siege_stems()
    ex = {k: bass_exciter(v * WEIGHTS[k]) for k, v in st.items()}
    full = sum(ex.values())
    X = np.fft.rfft(full)
    X[np.fft.rfftfreq(len(full), 1 / SR) < 150] = 0
    mid_rms = np.fft.irfft(X, len(full)).std()
    k = min(0.075 / max(mid_rms, 1e-6), 0.9 / np.max(np.abs(full)))
    print("gain", round(float(k), 2))
    names = {"pad": "m_pad", "choir": "m_bells", "drums": "m_drums", "strings": "m_drive"}
    def out(name, x, ar, q):
        L = x
        g.save(name, np.stack([L, np.roll(L, int(0.011 * SR))], axis=1).reshape(-1), stereo=True, q=q, ar=ar, mono=True)
    for key, nm in names.items():
        out(nm, ex[key] * k, 24000, 2)
    calm = (ex["pad"] + ex["choir"]) * k
    out("m_calm", calm * 1.3, 22050, 1)
    out("m_battle", full * k, 22050, 1)


# ------------------------------------------------------------------ вариант C: «Тёмная заря» (медленный хор-мелодия, сердцебиение, смычки)
def track_dawn():
    bpm = 66
    beat = 60 / bpm
    bar = 4 * beat
    L = bar * 8
    buf = loop_buf(L)
    place(buf, drone(41.2, L + 2, 0.9), 0)   # E1
    # мелодия E-минор (Е, G, B, A, F#, ...) по долям
    mel = [(0, 76, 4), (4, 74, 2), (6, 71, 2), (8, 72, 4), (12, 71, 4),
           (16, 76, 4), (20, 79, 2), (22, 78, 2), (24, 74, 4), (28, 71, 4)]
    for st, nt, ln in mel:
        place(buf, choir(midi(nt - 12), ln * beat + 1.2, "ah", 3, level=1.1, attack=0.7, release=1.2), st * beat)
        place(buf, choir(midi(nt - 24), ln * beat + 1.2, "oo", 2, level=0.7, attack=0.9, release=1.2), st * beat)
    # смычковая подкладка
    for i, (nts) in enumerate([[40, 47, 55], [36, 43, 52], [38, 45, 54], [35, 42, 51]]):
        for nt in nts:
            n = int((bar * 2 + 2) * SR)
            y = sum(osc(midi(nt) * m, bar * 2 + 2, "saw") * 0.3 for m in (0.995, 1.0, 1.006))
            y = lp(y, 700, 2) * np.minimum(np.linspace(0, 1, n) * 4, 1) * np.minimum(np.linspace(1, 0, n) * 4, 1)
            place(buf, y * 0.5, i * bar * 2)
    # сердцебиение
    heart = loop_buf(L)
    for b in range(8):
        place(heart, thump(80, 38, 0.5, 1.2) * 0.9, b * bar)
        place(heart, thump(70, 34, 0.45, 1.0) * 0.6, b * bar + beat * 0.5)
        place(heart, thump(80, 38, 0.5, 1.2) * 0.9, b * bar + 2 * beat)
        place(heart, thump(70, 34, 0.45, 1.0) * 0.6, b * bar + 2.5 * beat)
    heart = verb(heart, 0.3, 2.0, 1500, circular=True)
    for b in (0, 4):
        place(buf, bell(165, 8, 0.4) * 0.4, b * bar + 2 * beat)
    buf = verb(buf, 0.5, 3.8, 2200, circular=True)
    finalize("v3_dark_dawn", buf + heart * 0.9)


# ------------------------------------------------------------------ эффекты v2: тяжелее, «мясные»
def sat(x, drive=2.0):
    return np.tanh(np.asarray(x) * drive) / np.tanh(drive)


def fx_pack():
    S = {}

    def wet(dur, f0=260, f1=60):
        n = int(dur * SR)
        sq = lp(noise(dur), 500 + 1500 * np.exp(-np.arange(n) / SR * 18), 2) * env_ad(n, 0.001, dur * 0.4, 3.5)
        return sq * 1.1

    S["hit_flesh"] = sat(mix(thump(180, 55, 0.22, 1.4), wet(0.2) * 0.9, crack(0.05, 1800, 0.015) * 0.6), 2.2)
    S["hit_bone"] = sat(mix(thump(220, 70, 0.16, 1.2), rattle(0.25, 6) * 0.7, crack(0.05, 3000, 0.012) * 0.8), 2.0)
    S["die_flesh"] = verb(sat(mix(thump(130, 32, 0.7, 1.5), wet(0.55) * 0.9, lp(noise(0.7), 300) * env_ad(int(0.7 * SR), 0.005, 0.3) * 0.8, rattle(0.4, 7) * 0.4), 2.0), 0.18, 0.9)
    S["die_big_roar"] = verb(sat(mix(thump(100, 24, 1.3, 1.6), wet(0.9) * 0.9, osc(np.linspace(90, 40, int(1.2 * SR)), 1.2, "saw") * env_ad(int(1.2 * SR), 0.02, 0.6) * 0.6, lp(noise(1.2), 500) * env_ad(int(1.2 * SR), 0.01, 0.5)), 2.3), 0.25, 1.4)
    S["hero_hurt"] = sat(mix(thump(160, 60, 0.2, 1.2), bp(noise(0.2), 600, 0.8) * env_ad(int(0.2 * SR), 0.001, 0.07), wet(0.15) * 0.5), 1.8)
    S["slash_heavy"] = sat(mix(whoosh(0.22, 500, 4200, 0.45) * 0.9, thump(130, 45, 0.25, 1.2), crack(0.12, 2000, 0.05) * 0.7, wet(0.14) * 0.5), 1.8)
    S["lighthouse_hit"] = verb(sat(mix(bell(150, 1.8, 0.5) * 0.9, thump(90, 35, 0.35, 1.4)), 1.8), 0.25, 1.6)
    S["nest_burst"] = verb(sat(mix(thump(70, 20, 1.8, 1.6), wet(1.2) * 1.0, lp(noise(1.8), 600) * env_ad(int(1.8 * SR), 0.01, 0.9)), 2.2), 0.3, 2.0)
    return S


def save_fx_pack():
    for k, v in fx_pack().items():
        g.save("fx_" + k, norm(bass_exciter(v), 0.9), q=4)


def export_sfx(outdir):
    """Подмена боевых звуков игры тяжёлыми версиями (имена файлов как у gen_audio.py)."""
    g.OUT = outdir
    A1, A2 = fx_pack(), fx_pack()   # два прогона шума дают разные варианты
    m = {"hit": A1["hit_flesh"], "hit2": A2["hit_bone"], "die": A1["die_flesh"], "die2": A2["die_flesh"],
         "die_big": A1["die_big_roar"], "hurt": A1["hero_hurt"], "atk_melee": A1["slash_heavy"], "atk_melee2": A2["slash_heavy"],
         "lh_hit": A1["lighthouse_hit"], "nest_hit": A2["hit_flesh"], "nest_die": A1["nest_burst"], "enemy_hit": A1["hit_bone"]}
    for k, v in m.items():
        g.save("s_" + k, norm(bass_exciter(v), 0.9), q=4)


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[2] == "game":
        export_game(OUT)
        export_sfx(OUT)
        sys.exit(0)
    track_fog()
    track_siege()
    track_dawn()
    save_fx_pack()
