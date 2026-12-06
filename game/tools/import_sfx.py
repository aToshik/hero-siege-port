#!/usr/bin/env python3
"""Звуки из бесплатных паков (CC0 / CC-BY) вместо синтеза.

Берёт записи из зеркала паков на GitHub (ChristopherOko96/2D-PixelDungeon, assets/audio/library: копии
паков с OpenGameArt и kenney.nl, уже в OGG), склеивает слои, обрезает, и кладёт поверх старых файлов
assets/audio/s_<имя>.ogg. Имена не меняются, поэтому audio.gd и .import трогать не нужно.

Громкость: новый звук подгоняется под старый синтезированный файл того же имени (по самому громкому
окну 100 мс), чтобы баланс в audio.gd (SOUNDS, дБ) остался прежним. Пик ограничен -1 дБ.

    python3 tools/import_sfx.py <этап>... [--lib ПАПКА] [--out ПАПКА]
    этапы: hits (удары и смерти тварей); all — все.
    --lib: готовая папка library (по умолчанию клонируется в /tmp/sfx-library).

Лицензии паков — в SOURCES ниже и в assets/CREDITS.md. Паки с NC/SA не брать: репозиторий публичный.
"""
import os
import subprocess
import sys

import numpy as np

SR = 32000
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "audio")
MIRROR = "https://github.com/ChristopherOko96/2D-PixelDungeon.git"
MIRROR_DIR = "assets/audio/library"

# папка зеркала -> (пак, автор, лицензия)
SOURCES = {
    "kenney_impact": ("Impact Sounds", "Kenney", "CC0 1.0"),
    "kenney_rpg": ("RPG Audio", "Kenney", "CC0 1.0"),
    "bones": ("Bones rattle / Bones 2", "blukotek, congusbongus, AntumDeluge", "CC0 1.0"),
    "creatures_1": ("80 CC0 creature SFX", "rubberduck", "CC0 1.0"),
    "rubberduck_80_rpg": ("80 CC0 RPG SFX", "rubberduck", "CC0 1.0"),
    "rubberduck_75_breaking": ("75 CC0 breaking / falling / hit sfx", "rubberduck", "CC0 1.0"),
    "zombie_skeleton_monster_voice": ("Zombie / Skeleton / Monster Voice Effects", "ArcadeParty", "CC0 1.0"),
    "monster_pack_vol1": ("Monster Sound Pack, Volume 1", "Ogrebane", "CC0 1.0"),
    "big_scary_troll": ("Big scary troll sounds", "Darsycho", "CC0 1.0"),
    "jc_sounds_fantasy_vol1": ("JC Sounds - Fantasy SFX Pack Vol 1", "JC Sounds", "CC BY 4.0"),
}

# имя -> {"layers": [(файл, дБ, задержка с)], "len": макс. длина с, "fade": затухание с}
STAGES = {
    # Этап 1: удары героев, попадания по тварям, смерти и крики тварей (твари — скелеты KayKit).
    "hits": {
        "atk_melee": {"layers": [("jc_sounds_fantasy_vol1/single_heavy_sword_swing_01.ogg", 0, 0)], "len": 0.45},
        "atk_melee2": {"layers": [("jc_sounds_fantasy_vol1/single_heavy_sword_swing_03.ogg", 0, 0)], "len": 0.45},
        "atk_ranged": {"layers": [("jc_sounds_fantasy_vol1/single_bow_arrow_shoot_01.ogg", 0, 0)], "len": 0.3},
        "atk_ranged2": {"layers": [("jc_sounds_fantasy_vol1/single_bow_arrow_shoot_02.ogg", 0, 0)], "len": 0.3},
        # попадание: глухой удар + щелчок костей
        "hit": {"layers": [("kenney_impact/impact_punch_medium_000.ogg", 0, 0), ("bones/bones_rattle_2.ogg", -6, 0.01)], "len": 0.32},
        "hit2": {"layers": [("kenney_impact/impact_punch_heavy_002.ogg", 0, 0), ("bones/bones_rattle_6.ogg", -6, 0.015)], "len": 0.35},
        # смерть: хрип и осыпающиеся кости
        "die": {"layers": [("zombie_skeleton_monster_voice/zombiedeath2.ogg", 0, 0), ("bones/bones-2.ogg", -3, 0.12),
                           ("kenney_impact/impact_soft_medium_000.ogg", -8, 0.1)], "len": 1.25},
        "die2": {"layers": [("zombie_skeleton_monster_voice/zombiedeath3.ogg", 0, 0), ("bones/bones-2.ogg", -4, 0.18),
                            ("rubberduck_75_breaking/bfh1_hit_04.ogg", -6, 0.2)], "len": 1.3},
        # крупная тварь: рёв и обвал
        "die_big": {"layers": [("big_scary_troll/troll-roars_0_s06.ogg", 0, 0), ("rubberduck_75_breaking/bfh1_rock_breaking_02.ogg", -2, 0.55),
                               ("bones/bones-2.ogg", -5, 0.6)], "len": 2.0},
        "cry1": {"layers": [("zombie_skeleton_monster_voice/zombieyell1.ogg", 0, 0)], "len": 1.0},
        "cry2": {"layers": [("zombie_skeleton_monster_voice/zombieyell6.ogg", 0, 0)], "len": 1.0},
        "cry3": {"layers": [("monster_pack_vol1/monster-4.ogg", 0, 0)], "len": 1.0},
        "cry4": {"layers": [("creatures_1/grunt_04.ogg", 0, 0)], "len": 1.0},
        "spit": {"layers": [("creatures_1/spit_01.ogg", 0, 0)], "len": 0.45},
        "enemy_hit": {"layers": [("kenney_impact/impact_soft_medium_001.ogg", 0, 0), ("bones/bones_rattle_9.ogg", -8, 0.01)], "len": 0.25},
        # удар твари по своему герою
        "hurt": {"layers": [("kenney_impact/impact_punch_heavy_001.ogg", 0, 0)], "len": 0.4},
    },
}


def decode(path: str) -> np.ndarray:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64)


def loud(y: np.ndarray) -> float:
    """Самое громкое окно 100 мс (RMS)."""
    w = int(0.1 * SR)
    if len(y) <= w:
        return float(np.sqrt(np.mean(y ** 2)) + 1e-9)
    c = np.cumsum(np.concatenate([[0.0], y ** 2]))
    return float(np.sqrt(np.max(c[w:] - c[:-w]) / w) + 1e-9)


def trim_head(y: np.ndarray, thr=0.01) -> np.ndarray:
    idx = np.nonzero(np.abs(y) > thr * np.max(np.abs(y)))[0]
    return y[max(0, idx[0] - int(0.003 * SR)):] if len(idx) else y


def build(spec: dict, lib: str) -> np.ndarray:
    parts = []
    for f, db, delay in spec["layers"]:
        y = trim_head(decode(os.path.join(lib, f)))
        y = y / (np.max(np.abs(y)) + 1e-9) * 10 ** (db / 20)
        parts.append(np.concatenate([np.zeros(int(delay * SR)), y]))
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    n = min(n, int(spec.get("len", 9.0) * SR))
    out = out[:n]
    fade = min(int(spec.get("fade", 0.06) * SR), n // 3)
    if fade > 0:
        out[-fade:] *= np.linspace(1, 0, fade) ** 2
    # хвост тише -60 дБ отрезаем
    idx = np.nonzero(np.abs(out) > 0.001 * np.max(np.abs(out)))[0]
    return out[:idx[-1] + 1] if len(idx) else out


def write(y: np.ndarray, path: str) -> None:
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f64le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "3", path], input=y.astype(np.float64).tobytes(), check=True)


def fetch_lib() -> str:
    dst = "/tmp/sfx-library"
    lib = os.path.join(dst, MIRROR_DIR)
    if os.path.isdir(lib):
        return lib
    subprocess.run(["git", "clone", "-q", "--depth", "1", "--filter=blob:none", "--no-checkout", MIRROR, dst], check=True)
    subprocess.run(["git", "-C", dst, "sparse-checkout", "set", "--no-cone", MIRROR_DIR], check=True)
    subprocess.run(["git", "-C", dst, "checkout", "-q"], check=True)
    return lib


def main(argv):
    lib = None
    out = OUT
    stages = []
    i = 0
    while i < len(argv):
        if argv[i] == "--lib":
            lib = argv[i + 1]
            i += 2
        elif argv[i] == "--out":
            out = argv[i + 1]
            i += 2
        else:
            stages.append(argv[i])
            i += 1
    if not stages or "all" in stages:
        stages = list(STAGES)
    lib = lib or fetch_lib()
    for st in stages:
        for name, spec in STAGES[st].items():
            path = os.path.join(out, "s_%s.ogg" % name)
            y = build(spec, lib)
            ref = os.path.join(OUT, "s_%s.ogg" % name)
            # громкость как у старого синтеза; эталон хранится рядом, чтобы повторный запуск не сдвигал баланс
            target = REF_LOUD.get(name) or (loud(decode(ref)) if os.path.exists(ref) else 0.25)
            y = y * (target / loud(y))
            pk = np.max(np.abs(y))
            if pk > 0.89:
                y = np.tanh(y / pk * 1.6) / np.tanh(1.6) * 0.89   # мягкий ограничитель
            write(y, path)
            print("%-14s %.2f с  %s" % (name, len(y) / SR, ", ".join(l[0] for l in spec["layers"])))


# громкость старого синтеза (самое громкое окно 100 мс), снята до замены: так перезапуск даёт тот же результат
REF_LOUD = {
    "atk_melee": 0.326, "atk_melee2": 0.326, "atk_ranged": 0.188, "atk_ranged2": 0.194, "hit": 0.323, "hit2": 0.260,
    "die": 0.428, "die2": 0.427, "die_big": 0.409, "cry1": 0.315, "cry2": 0.315, "cry3": 0.424, "cry4": 0.368,
    "spit": 0.224, "enemy_hit": 0.254, "hurt": 0.287,
}

if __name__ == "__main__":
    main(sys.argv[1:])
