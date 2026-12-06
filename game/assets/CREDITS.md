# Ассеты и лицензии

Все 3D-модели и текстуры — паки KayKit by Kay Lousberg (www.kaylousberg.com), лицензия **CC0 1.0** (общественное достояние, указание автора не обязательно, но мы указываем).

| Папка | Пак | Что взяли |
|---|---|---|
| `heroes/` | KayKit Character Pack: Adventurers 2.0 (FREE) + KayKit Character Animations 1.1 (Rig_Medium, 133 клипа) | Ranger, Rogue, Rogue_Hooded, Knight, Mage, Barbarian (10 героев, см. `scripts/hero_models.gd`). Модели 2.0 идут без анимаций: нужные клипы дописаны в .glb скриптом `tools/kaykit2_build.py` (список по моделям в HEROES там же, имена клипов короткие: Idle, Run, Chop, JumpChop, Spin, DualChop, Shoot2H, Cast, Summon…). Проверка клипов: `tools/anim_sheet.gd` (лист кадров героя). `rogue_mist_texture.png` (Мглорез) и `mage_storm_texture.png` (Громоотводчица) — наши перекраски текстур пака |
| `heroes/gear/` | KayKit Adventurers 2.0 (FREE) | оружие на кистях (handslot.r/l): меч, щиты, посох, жезл, книга, топоры, кинжалы, арбалеты |
| `creatures/` | KayKit Character Pack: Skeletons 1.0 | 4 скелета как твари Мглы, их оружие |
| `env/` | KayKit Medieval Hexagon Pack 1.0 | плиты островов, скалы, деревья, горы, ящики, флаги, здание лавки (building_market_yellow) |
| `halloween/` | KayKit Halloween Bits 1.0 | мёртвые деревья, колонны, арка, фонари на мосту |

Источники: github.com/KayKit-Game-Assets. Тексты лицензий лежат рядом (`LICENSE.txt` в каждой папке).

Маяк, мост, гнездо, Мгла, псы и орёл Псаря (`world3d.make_beast`), эффекты и интерфейс сделаны в коде и шейдерах (`scripts/world3d.gd`, `shaders/`).

## Звук

`audio/` — вся музыка и все эффекты синтезированы кодом (`tools/gen_audio.py`, numpy + ffmpeg), чужих сэмплов нет. Файлы и скрипт — наши, лицензия CC0 1.0. Пересборка: `python3 tools/gen_audio.py` (или `... sfx` / `... music`).
Иконки интерфейса — game-icons.net (CC BY 3.0, авторы Lorc, Delapouite, Skoll, Caro Asercion), список в `icons/CREDITS.md`.

Финальные звуки боя, музыка «Осада» и голоса героев и тварей сгенерированы поверх базового набора: `python3 tools/gen_audio.py` (база), затем `python3 tools/gen_music_v2.py assets/audio game` (тёмная музыка, тяжёлые удары) и `python3 tools/gen_voices.py assets/audio` (голоса). Файлы перезаписываются по именам.

## Эффекты умений

`vfx/` — спрайты эффектов (128–256 px, ~180 КБ), лицензия **CC0 1.0**: Kenney Particle Pack 1.1 (Kenney Vleugels, kenney.nl; копия github.com/Calinou/kenney-particle-pack) и Godot-particle-and-vfx-textures (Raffaele Picca, github.com/RPicster). Перевод в белый с альфой и уменьшение: glow, rune, slash, trace, smoke, twirl, flame, fire, scorch, star, lightning, blood, halo, claws — Kenney; rays, swirl, flare — RPicster. `plus.png` (плюсик лечения) и `shard.png` (осколок) нарисованы скриптом, CC0. Тексты лицензий рядом.
