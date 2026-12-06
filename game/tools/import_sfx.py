#!/usr/bin/env python3
"""Звуки из бесплатных паков (CC0 / CC-BY) вместо синтеза.

Берёт записи из зеркала паков на GitHub (ChristopherOko96/2D-PixelDungeon, assets/audio/library: копии
паков с OpenGameArt и kenney.nl, уже в OGG), склеивает слои, обрезает, и кладёт поверх старых файлов
assets/audio/s_<имя>.ogg. Имена не меняются, поэтому audio.gd и .import трогать не нужно.

Громкость: новый звук подгоняется под старый синтезированный файл того же имени (по самому громкому
окну 100 мс), чтобы баланс в audio.gd (SOUNDS, дБ) остался прежним. Пик ограничен -1 дБ.

    python3 tools/import_sfx.py <этап>... [--lib ПАПКА] [--out ПАПКА]
    этапы: hits (удары и смерти тварей), spells (умения героев), ui (интерфейс, лут, джинглы), voices (голоса героев); all — все.
    --lib: готовая папка library (по умолчанию клонируется в /tmp/sfx-library); --lib2: папка Kenney Jingle sounds.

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
# второе зеркало: полные паки Kenney (Music Jingles целиком); в STAGES пути с префиксом "@kenney/"
MIRROR2 = "https://github.com/ismetcabbar9-oss/kenney-audio-assets.git"
MIRROR2_DIR = "Audio (295 files)/Jingle sounds (85 sounds)"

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
    "leohpaz_8_magic_attacks": ("8 Magic Attacks", "Leohpaz", "CC BY 4.0"),
    "leohpaz_8_heals_buffs": ("8 Heals and Buffs SFX", "Leohpaz", "CC BY 4.0"),
    "rubberduck_100_metal_wood": ("100 CC0 metal and wood SFX", "rubberduck", "CC0 1.0"),
    "creatures_2": ("80 CC0 creature SFX #2", "rubberduck", "CC0 1.0"),
    "chain_winch": ("Chain winch sounds", "bart", "CC0 1.0"),
    "dog_snarl": ("Dog Snarl Grunt Grumble", "qubodup", "CC0 1.0"),
    "bear_growls": ("Bear Growls", "AntumDeluge (U.S. Fish & Wildlife Service)", "CC0 1.0"),
    "wind1": ("wind1", "Luke.RUSTLTD", "CC0 1.0"),
    "portal_sounds_4": ("4 Space / Portal Sounds", "Écrivain", "CC0 1.0"),
    "fire_crackling": ("Fire Crackling", "AntumDeluge", "CC0 1.0"),
    "ice_shattering": ("Ice breaking/shattering", "IgnasD", "CC0 1.0"),
    "ghost_monster_moaning": ("Ghost Monster Voice Moaning & Growling", "qubodup", "CC0 1.0"),
    "kenney_interface_sounds": ("Interface Sounds", "Kenney", "CC0 1.0"),
    "@kenney": ("Music Jingles", "Kenney", "CC0 1.0"),
    "male_grunt_yelling": ("Male Grunt/Yelling sounds", "HaelDB", "CC0 1.0"),
    "qubodup_15_male_strain": ("15 vocal male strain/hurt/pain/jump sounds", "qubodup", "CC0 1.0"),
    "female_rpg_voice_starter": ("Female RPG Voice Starter Pack", "cicifyre", "CC0 1.0"),
    "female_hurt_grunts": ("Female Hurt Grunts & Groans", "Nocturnal_Vanguard", "CC0 1.0"),
    "dying_voices_female": ("Dying Voices - Female - RPG", "Galacti-Chron (voice: Sky Rae)", "CC0 1.0"),
}

J = "jc_sounds_fantasy_vol1/single_"

# имя -> {"layers": [(файл, дБ, задержка с)], "len": макс. длина с, "fade": затухание с,
#         "ref": по громкости какого старого звука равняться (по умолчанию — само имя)}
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
    # Этап 2: умения 10 героев по стихиям. Колокола Звонаря (soundwave, bell, alarm) и Луч Маяка (beam) — синтез.
    "spells": {
        # Сигнальщик: ракеты и заряды
        "flare": {"layers": [(J + "fireball_launch_01.ogg", 0, 0), ("rubberduck_80_rpg/spell_fire_07.ogg", -5, 0.05)], "len": 0.9, "ref": "flare"},
        "charge": {"layers": [("leohpaz_8_magic_attacks/45_charge_05.ogg", 0, 0)], "len": 1.1, "ref": "flare"},
        # Ковальщица: металл и жар горна
        "hammer": {"layers": [("kenney_impact/impact_metal_heavy_000.ogg", 0, 0), ("kenney_impact/impact_plate_heavy_001.ogg", -3, 0.0),
                              ("rubberduck_75_breaking/bfh1_rock_breaking_01.ogg", -6, 0.04)], "len": 1.0, "ref": "hammer"},
        "throw": {"layers": [(J + "heavy_sword_swing_02.ogg", -2, 0), ("kenney_impact/impact_metal_heavy_003.ogg", 0, 0.22),
                             ("kenney_impact/impact_punch_heavy_003.ogg", -4, 0.22)], "len": 1.0, "ref": "hammer"},
        "avatar": {"layers": [("leohpaz_8_heals_buffs/17_def_buff_01.ogg", 0, 0), ("rubberduck_80_rpg/spell_fire_05.ogg", -4, 0.1),
                              ("kenney_impact/impact_metal_heavy_004.ogg", -5, 0.0)], "len": 1.8, "ref": "anvil"},
        # Ткач Тумана: ветер, вода, холод
        "veil": {"layers": [("leohpaz_8_magic_attacks/25_wind_01.ogg", 0, 0), ("leohpaz_8_magic_attacks/22_water_02.ogg", -6, 0.05)], "len": 1.4, "ref": "veil"},
        "thrall": {"layers": [("leohpaz_8_heals_buffs/21_debuff_01.ogg", 0, 0), ("ghost_monster_moaning/qubodup-ghostmoan02.ogg", -9, 0.1)], "len": 1.6, "ref": "thrall"},
        "calm": {"layers": [(J + "ice_spell_buildup.ogg", -3, 0), ("leohpaz_8_magic_attacks/13_ice_explosion_01.ogg", 0, 0.5),
                            ("ice_shattering/ledasluzta33.ogg", -6, 0.55)], "len": 2.2, "ref": "calm"},
        # Гарпунёр: цепь, тяжёлый клинок
        "harpoon": {"layers": [(J + "dagger_swing_03.ogg", -1, 0), ("chain_winch/winch_-_marker_3.ogg", -3, 0.08),
                               ("kenney_impact/impact_punch_heavy_000.ogg", -5, 0.12)], "len": 0.95, "ref": "harpoon"},
        "cleave": {"layers": [(J + "heavy_sword_swing_02.ogg", 0, 0), ("kenney_impact/impact_punch_heavy_004.ogg", -4, 0.12)], "len": 0.7, "ref": "cleave"},
        "final": {"layers": [(J + "heavy_sword_swing_01.ogg", -2, 0), (J + "heavy_sword_hit_metal_03.ogg", 0, 0.2),
                             ("kenney_impact/impact_punch_heavy_002.ogg", -2, 0.2), ("rubberduck_75_breaking/bfh1_rock_breaking_02.ogg", -6, 0.24)], "len": 1.4, "ref": "final"},
        # Пеплоносец: огонь
        "puddle": {"layers": [("rubberduck_80_rpg/spell_fire_03.ogg", 0, 0), ("fire_crackling/fire-1_s01.ogg", -6, 0.1)], "len": 1.2, "ref": "puddle"},
        "ash_shell": {"layers": [(J + "fireball_launch_02.ogg", 0, 0), ("rubberduck_80_rpg/spell_fire_06.ogg", -3, 0.08)], "len": 1.0, "ref": "ash_shell"},
        "ash_rain": {"layers": [("leohpaz_8_magic_attacks/04_fire_explosion_04_medium.ogg", 0, 0), (J + "fireball_impact_02.ogg", -4, 0.35),
                                ("rubberduck_75_breaking/bfh1_rock_falling_02.ogg", -6, 0.4), (J + "fireball_impact_03.ogg", -6, 0.8)], "len": 2.2, "ref": "ash_rain"},
        # Мглорез: клинки и туман
        "whirl": {"layers": [(J + "dagger_swing_01.ogg", 0, 0), (J + "dagger_swing_02.ogg", -2, 0.13), (J + "dagger_swing_01.ogg", -4, 0.26),
                             ("leohpaz_8_magic_attacks/25_wind_01.ogg", -9, 0)], "len": 0.9, "ref": "cleave"},
        "mist_step": {"layers": [(J + "teleport_out.ogg", 0, 0)], "len": 0.8, "ref": "veil"},
        "twins": {"layers": [(J + "teleport_in.ogg", 0, 0), ("portal_sounds_4/2.ogg", -7, 0.05)], "len": 1.4, "ref": "thrall"},
        # Псарь Маяка: звери
        "pack": {"layers": [("dog_snarl/dog-snarl.ogg", 0, 0), ("creatures_1/barking_01.ogg", -3, 0.3)], "len": 1.0, "ref": "thrall"},
        "roar": {"layers": [("bear_growls/bear_01.ogg", 0, 0), ("leohpaz_8_heals_buffs/16_atk_buff_04.ogg", -6, 0.15)], "len": 1.4, "ref": "alarm"},
        "eagle": {"layers": [("wind1/wind4_s01.ogg", -2, 0), ("creatures_1/howl.ogg", -8, 0.0), ("kenney_impact/impact_soft_heavy_000.ogg", 0, 0.5),
                             ("rubberduck_75_breaking/bfh1_rock_breaking_01.ogg", -4, 0.52)], "len": 1.3, "fade": 0.3, "ref": "harpoon"},
        # Пушкарь бастиона: порох и ядра
        "shell": {"layers": [("leohpaz_8_magic_attacks/30_earth_02.ogg", 0, 0), ("kenney_impact/impact_plate_heavy_000.ogg", -3, 0)], "len": 1.3, "ref": "harpoon"},
        "grapeshot": {"layers": [("leohpaz_8_magic_attacks/04_fire_explosion_04_medium.ogg", 0, 0), ("rubberduck_80_rpg/stones_03.ogg", -4, 0.05)], "len": 1.2, "ref": "ash_shell"},
        "barrage": {"layers": [("leohpaz_8_magic_attacks/30_earth_02.ogg", 0, 0), ("leohpaz_8_magic_attacks/04_fire_explosion_04_medium.ogg", -3, 0.3),
                               ("leohpaz_8_magic_attacks/30_earth_02.ogg", -5, 0.65), ("kenney_impact/impact_plate_heavy_002.ogg", -6, 0.9)], "len": 2.4, "ref": "ash_rain"},
        # Громоотводчица: молния
        "chain_lightning": {"layers": [(J + "electric_spell_launch_01.ogg", 0, 0), (J + "electric_spell_hit_02.ogg", -4, 0.15)], "len": 1.0, "ref": "ricochet"},
        "strike": {"layers": [("leohpaz_8_magic_attacks/18_thunder_02.ogg", 0, 0)], "len": 1.5, "ref": "hammer"},
        "rod": {"layers": [(J + "electric_spell_buildup.ogg", -2, 0), ("jc_sounds_fantasy_vol1/loop_electric_spell_hold_loop.ogg", -4, 0.6),
                           ("leohpaz_8_heals_buffs/39_absorb_04.ogg", -5, 0.4)], "len": 2.4, "fade": 0.5, "ref": "calm"},
    },
    # Этап 3: интерфейс, лут, лавка, джинглы. Победа/поражение, смерть героя и события забега — синтез (под музыку).
    "ui": {
        "coin": {"layers": [("rubberduck_80_rpg/item_coins_01.ogg", 0, 0)], "len": 0.35},
        "amber": {"layers": [("rubberduck_80_rpg/item_gem_04.ogg", 0, 0), ("rubberduck_80_rpg/item_gem_01.ogg", -5, 0.08)], "len": 0.6},
        "buy": {"layers": [("kenney_rpg/handlecoins2.ogg", 0, 0), ("kenney_interface_sounds/confirmation_001.ogg", -6, 0.12)], "len": 0.6},
        "sell": {"layers": [("rubberduck_80_rpg/item_coins_04.ogg", 0, 0)], "len": 0.6},
        "craft": {"layers": [("kenney_impact/impact_metal_medium_001.ogg", 0, 0), ("kenney_impact/impact_metal_light_002.ogg", -3, 0.16),
                             ("rubberduck_80_rpg/item_gem_04.ogg", -3, 0.3)], "len": 0.95},
        "ui": {"layers": [("kenney_interface_sounds/switch_001.ogg", 0, 0)], "len": 0.2},
        "nocast": {"layers": [("kenney_interface_sounds/error_004.ogg", 0, 0)], "len": 0.15},
        "levelup": {"layers": [("@kenney/jingles_HIT/jingles_HIT15.ogg", 0, 0), ("leohpaz_8_heals_buffs/48_speed_up_02.ogg", -7, 0.05)], "len": 1.4, "fade": 0.25},
        "recall": {"layers": [("portal_sounds_4/1.ogg", 0, 0)], "len": 0.9, "fade": 0.25},
        "respawn": {"layers": [("leohpaz_8_heals_buffs/30_revive_03.ogg", 0, 0)], "len": 1.6, "fade": 0.3},
    },
    # Этап 4: голоса героев (усилие, боль, смерть; высоту под героя задаёт audio.gd VOICES).
    "voices": {
        "v_m_eff1": {"layers": [("male_grunt_yelling/3grunt1.ogg", 0, 0)], "len": 0.6},
        "v_m_eff2": {"layers": [("male_grunt_yelling/3grunt5.ogg", 0, 0)], "len": 0.6},
        "v_m_hurt1": {"layers": [("qubodup_15_male_strain/slightscream-02.ogg", 0, 0)], "len": 0.6},
        "v_m_hurt2": {"layers": [("qubodup_15_male_strain/slightscream-11.ogg", 0, 0)], "len": 0.6},
        "v_m_die": {"layers": [("male_grunt_yelling/2yell3.ogg", 0, 0)], "len": 1.2, "fade": 0.2},
        "v_f_eff1": {"layers": [("female_rpg_voice_starter/type_2_attack1.ogg", 0, 0)], "len": 0.5},
        "v_f_eff2": {"layers": [("female_rpg_voice_starter/type_2_attack2.ogg", 0, 0)], "len": 0.5},
        "v_f_hurt1": {"layers": [("female_rpg_voice_starter/type_2_damaged1.ogg", 0, 0)], "len": 0.6},
        "v_f_hurt2": {"layers": [("female_hurt_grunts/female_hurt_grunts_groans_1_s03.ogg", 0, 0)], "len": 0.6},
        "v_f_die": {"layers": [("dying_voices_female/death_--_high_dying_noise.ogg", 0, 0)], "len": 1.5, "fade": 0.3},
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


def build(spec: dict, lib: str, lib2: str) -> np.ndarray:
    parts = []
    for f, db, delay in spec["layers"]:
        src = os.path.join(lib2, f[len("@kenney/"):]) if f.startswith("@kenney/") else os.path.join(lib, f)
        y = trim_head(decode(src))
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


def fetch_lib(url=MIRROR, sub=MIRROR_DIR, dst="/tmp/sfx-library") -> str:
    lib = os.path.join(dst, sub)
    if os.path.isdir(lib):
        return lib
    subprocess.run(["git", "clone", "-q", "--depth", "1", "--filter=blob:none", "--no-checkout", url, dst], check=True)
    subprocess.run(["git", "-C", dst, "sparse-checkout", "set", "--no-cone", sub], check=True)
    subprocess.run(["git", "-C", dst, "checkout", "-q"], check=True)
    return lib


def main(argv):
    lib = None
    lib2 = None
    out = OUT
    stages = []
    i = 0
    while i < len(argv):
        if argv[i] == "--lib":
            lib = argv[i + 1]
            i += 2
        elif argv[i] == "--lib2":
            lib2 = argv[i + 1]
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
    lib2 = lib2 or fetch_lib(MIRROR2, MIRROR2_DIR, "/tmp/sfx-kenney")
    for st in stages:
        for name, spec in STAGES[st].items():
            path = os.path.join(out, "s_%s.ogg" % name)
            y = build(spec, lib, lib2)
            ref = os.path.join(OUT, "s_%s.ogg" % name)
            # громкость как у старого синтеза; эталон хранится рядом, чтобы повторный запуск не сдвигал баланс
            target = REF_LOUD.get(spec.get("ref", name)) or (loud(decode(ref)) if os.path.exists(ref) else 0.25)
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
    "flare": 0.296, "ricochet": 0.284, "hammer": 0.392, "anvil": 0.32, "veil": 0.268, "thrall": 0.33, "calm": 0.284,
    "harpoon": 0.252, "cleave": 0.27, "final": 0.248, "puddle": 0.268, "ash_shell": 0.342, "ash_rain": 0.282, "alarm": 0.272,
    "coin": 0.229, "amber": 0.196, "buy": 0.235, "sell": 0.217, "craft": 0.185, "ui": 0.097, "nocast": 0.065,
    "levelup": 0.224, "recall": 0.229, "respawn": 0.234,
    "v_m_eff1": 0.303, "v_m_eff2": 0.311, "v_m_hurt1": 0.375, "v_m_hurt2": 0.37, "v_m_die": 0.415,
    "v_f_eff1": 0.4, "v_f_eff2": 0.386, "v_f_hurt1": 0.48, "v_f_hurt2": 0.451, "v_f_die": 0.387,
}

if __name__ == "__main__":
    main(sys.argv[1:])
