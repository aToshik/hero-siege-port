# Ассеты и лицензии

Все 3D-модели и текстуры — паки KayKit by Kay Lousberg (www.kaylousberg.com), лицензия **CC0 1.0** (общественное достояние, указание автора не обязательно, но мы указываем).

| Папка | Пак | Что взяли |
|---|---|---|
| `heroes/` | KayKit Character Pack: Adventurers 2.0 (FREE) + KayKit Character Animations 1.1 (Rig_Medium, 133 клипа) | Ranger, Rogue, Rogue_Hooded, Knight, Mage, Barbarian (10 героев, см. `scripts/hero_models.gd`). Модели 2.0 идут без анимаций: нужные клипы дописаны в .glb скриптом `tools/kaykit2_build.py` (список по моделям в HEROES там же, имена клипов короткие: Idle, Run, Chop, JumpChop, Spin, DualChop, Shoot2H, Cast, Summon…). Проверка клипов: `tools/anim_sheet.gd` (лист кадров героя). `rogue_mist_texture.png` (Мглорез) и `mage_storm_texture.png` (Громоотводчица) — наши перекраски текстур пака |
| `heroes/gear/` | KayKit Adventurers 2.0 (FREE) | оружие на кистях (handslot.r/l): меч, щиты, посох, жезл, книга, топоры, кинжалы, арбалеты |
| `creatures/` | KayKit Character Pack: Skeletons 1.0 | 4 скелета как твари Мглы, их оружие |
| `env/` | KayKit Medieval Hexagon Pack 1.0 | плиты островов, скалы, деревья, горы, ящики, флаги, здание лавки (building_market_yellow) |
| `halloween/` | KayKit Halloween Bits 1.0 | мёртвые деревья, колонны, арка, фонари на мосту |
| `traps/` | свои, рисует `tools/gen_traps.py` (CC0) | плитки ловушек Бездны: оглушение, замедление |
| `items/` | KayKit Adventurers 2.0 (FREE), KayKit Halloween Bits 1.0, части тел героев | иконки 21 вещи лавки: отрендерены из моделей скриптом `tools/item_icons.gd` (оружие, фонари, части одежды героев: пояс, сапоги, жилет, кираса, наручи, плащ, шлем). Кольцо, обереги, лампадка, кристалл, Око и колокол собраны в том же скрипте из примитивов |

Источники: github.com/KayKit-Game-Assets. Тексты лицензий лежат рядом (`LICENSE.txt` в каждой папке).

Маяк, мост, гнездо, Мгла, псы и орёл Псаря (`world3d.make_beast`), эффекты и интерфейс сделаны в коде и шейдерах (`scripts/world3d.gd`, `shaders/`).

## Звук

`audio/` — музыка, звуки Маяка и особые эффекты синтезированы кодом (`tools/gen_audio.py`, numpy + ffmpeg), лицензия CC0 1.0. Пересборка: `python3 tools/gen_audio.py` (или `... sfx` / `... music`).

Часть эффектов заменена записями из бесплатных паков: `python3 tools/import_sfx.py <этап>` (что откуда — таблица STAGES в скрипте; паки берутся из зеркала github.com/ChristopherOko96/2D-PixelDungeon, `assets/audio/library`). Запускать после `gen_audio.py`, иначе синтез перезапишет файлы. Паки с NC/SA не используем.

| Этап | Файлы | Паки и лицензии |
|---|---|---|
| `hits` — удары и смерти тварей | s_atk_melee*, s_atk_ranged*, s_hit*, s_die*, s_die_big, s_cry1–4, s_spit, s_enemy_hit, s_hurt | Kenney Impact Sounds (Kenney, CC0); Bones rattle / Bones 2 (blukotek, congusbongus, AntumDeluge, CC0); 80 CC0 creature SFX и 75 CC0 breaking/falling/hit sfx (rubberduck, CC0); Zombie/Skeleton/Monster Voice Effects (ArcadeParty, CC0); Monster Sound Pack Vol. 1 (Ogrebane, CC0); Big scary troll sounds (Darsycho, CC0); **JC Sounds — Fantasy SFX Pack Vol 1** (JC Sounds, **CC BY 4.0**, взмахи меча и выстрел лука) |
| `spells` — умения 10 героев по стихиям | s_flare, s_charge, s_hammer, s_throw, s_avatar, s_veil, s_thrall, s_calm, s_harpoon, s_cleave, s_final, s_puddle, s_ash_shell, s_ash_rain, s_whirl, s_mist_step, s_twins, s_pack, s_roar, s_eagle, s_shell, s_grapeshot, s_barrage, s_chain_lightning, s_strike, s_rod | **8 Magic Attacks** и **8 Heals and Buffs SFX** (Leohpaz, **CC BY 4.0**); **JC Sounds — Fantasy SFX Pack Vol 1** (**CC BY 4.0**); Kenney Impact; rubberduck 80 RPG SFX / 75 breaking / 80 creature SFX; Chain winch (bart); Dog Snarl Grunt Grumble и Ghost Monster Voice (qubodup); Bear Growls (AntumDeluge); wind1 (Luke.RUSTLTD); 4 Space/Portal Sounds (Écrivain); Fire Crackling (AntumDeluge); Ice breaking/shattering (IgnasD) — всё перечисленное без пометки CC0 |
| `ui` — интерфейс, лут, лавка, джинглы | s_coin, s_amber, s_buy, s_sell, s_craft, s_ui, s_nocast, s_levelup, s_recall, s_respawn | rubberduck 80 RPG SFX (монеты, камни); Kenney RPG Audio, Impact, Interface Sounds, Music Jingles (копия github.com/ismetcabbar9-oss/kenney-audio-assets) — всё CC0; 8 Heals and Buffs SFX (Leohpaz, **CC BY 4.0**); 4 Space/Portal Sounds (Écrivain, CC0) |
| `voices` — голоса героев | s_v_m_*, s_v_f_* | Male Grunt/Yelling (HaelDB), 15 vocal male strain/hurt (qubodup), Female RPG Voice Starter Pack (cicifyre), Female Hurt Grunts & Groans (Nocturnal_Vanguard), Dying Voices — Female (Galacti-Chron, голос Sky Rae) — всё CC0 |

Колокола Звонаря (s_soundwave, s_bell, s_alarm), Луч Маяка (s_beam), звуки Маяка, Гнёзд, события забега, смерть героя, победа и поражение остаются синтезом.

Указание авторства для CC BY (обязательно; держать здесь, а когда появятся титры в меню — и там):
- "JC Sounds - Fantasy SFX Pack Vol 1" by JC Sounds, https://opengameart.org/content/jc-sounds-fantasy-sfx-pack-vol-1 — CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Обрезано, сведено в моно, изменена громкость.
- "8 Magic Attacks" by Leohpaz, https://opengameart.org/content/8-magic-attacks — CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Обрезано, смешано с другими звуками, изменена громкость.
- "8 Heals and Buffs SFX" by Leohpaz, https://opengameart.org/content/8-heals-and-buffs-sfx — CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Обрезано, смешано с другими звуками, изменена громкость.
Иконки интерфейса — game-icons.net (CC BY 3.0, авторы Lorc, Delapouite, Skoll, Caro Asercion), список в `icons/CREDITS.md`.

Музыка «Осада» и тяжёлые синтезированные звуки сгенерированы поверх базового набора: `python3 tools/gen_audio.py` (база), затем `python3 tools/gen_music_v2.py assets/audio game`. Голоса героев и крики тварей теперь из паков (`tools/import_sfx.py`), `tools/gen_voices.py` оставлен как запасной синтез. Порядок: синтез, затем `python3 tools/import_sfx.py all`, иначе синтез перезапишет файлы.

## Эффекты умений

`vfx/` — спрайты эффектов (128–256 px, ~180 КБ), лицензия **CC0 1.0**: Kenney Particle Pack 1.1 (Kenney Vleugels, kenney.nl; копия github.com/Calinou/kenney-particle-pack) и Godot-particle-and-vfx-textures (Raffaele Picca, github.com/RPicster). Перевод в белый с альфой и уменьшение: glow, rune, slash, trace, smoke, twirl, flame, fire, scorch, star, lightning, blood, halo, claws — Kenney; rays, swirl, flare — RPicster. `plus.png` (плюсик лечения) и `shard.png` (осколок) нарисованы скриптом, CC0. Тексты лицензий рядом.

## Музыка (2026-12)

Старые синтезированные дорожки заменены двумя готовыми (перекодированы в ogg, без обработки):
- `m_siege.ogg` — «Clash» из пака *Essentials Pack for Fantasy Games – LOOP BOX #3*, Of Far Different Nature (https://fardifferent.carrd.co/), CC BY 4.0. Играет у Маяка.
- `m_dungeon.ogg` — «In Darkness» из того же пака, CC BY 4.0. Играет в подземелье.
Источник: https://opengameart.org/content/essentials-pack-for-fantasy-games-loop-box-3-orchestral-soundtracks-for-rpgs-and-adventures
Блок про синтез музыки (`gen_audio.py music`, `gen_music_v2.py`) выше устарел: он больше не нужен и перезапишет эти файлы не должен.

## Монстры (dev): Quaternius — Ultimate Monsters
CC0 (общественное достояние), https://quaternius.com. Лежат в `assets/monsters/`, собраны `tools/monsters_build.py` (текстура 256, только нужные клипы). Показываются только в dev (Main.is_dev), отключить: `--classic-models`.

## Пушка Канонира: Kenney Pirate Kit
CC0, https://kenney.nl, `assets/heroes/gear/cannon.gltf` (подвешивается в `hero_look.gd`).
