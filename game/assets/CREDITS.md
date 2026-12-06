# Ассеты и лицензии

Все 3D-модели и текстуры — паки KayKit by Kay Lousberg (www.kaylousberg.com), лицензия **CC0 1.0** (общественное достояние, указание автора не обязательно, но мы указываем).

| Папка | Пак | Что взяли |
|---|---|---|
| `heroes/` | KayKit Character Pack: Adventurers 1.0 | Rogue_Hooded, Rogue, Knight, Mage, Barbarian (6 героев, см. `scripts/hero_models.gd`). Анимации урезаны до нужных (13–15 на модель: бег, удары, броски, касты) скриптом `tools/strip_glb.py`, общий набор `1H_Melee_Attack_Chop=Chop,1H_Ranged_Shoot=Shoot,2H_Melee_Attack_Chop=Chop2H,2H_Ranged_Shoot=Shoot2H,Cheer,Death_A=Death,Hit_A=Hit,Idle,Running_A=Run,Spellcast_Raise=Raise,Spellcast_Shoot=Cast,Throw` плюс Rogue/Knight: `1H_Melee_Attack_Slice_Diagonal=Slice,1H_Melee_Attack_Slice_Horizontal=SliceH` (Rogue ещё `Block_Attack=Bash`), Rogue_Hooded: `1H_Ranged_Shooting=ShootFast,Dualwield_Melee_Attack_Chop=DualChop,Dualwield_Melee_Attack_Slice=DualSlice,Dualwield_Melee_Attack_Stab=DualStab,2H_Melee_Attack_Spinning=Spin,Dodge_Forward=Dodge` (Мглорез), Mage: `Spellcast_Long=CastLong`, Barbarian: `2H_Melee_Attack_Slice=Slice2H,2H_Melee_Attack_Spin=Spin` |
| `heroes/gear/` | KayKit Adventurers 1.0 | меч, щит, арбалет `crossbow_2handed` (Пушкарь). `heroes/rogue_mist_texture.png` — наша перекраска `rogue_texture.png` для Мглореза |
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
