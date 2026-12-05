# Ассеты и лицензии

Все 3D-модели и текстуры — паки KayKit by Kay Lousberg (www.kaylousberg.com), лицензия **CC0 1.0** (общественное достояние, указание автора не обязательно, но мы указываем).

| Папка | Пак | Что взяли |
|---|---|---|
| `heroes/` | KayKit Character Pack: Adventurers 1.0 | Rogue_Hooded (Сигнальщик), Knight (Ковальщица, в шлеме). Анимации урезаны до 10 нужных скриптом `tools/strip_glb.py` |
| `creatures/` | KayKit Character Pack: Skeletons 1.0 | 4 скелета как твари Мглы, их оружие |
| `env/` | KayKit Medieval Hexagon Pack 1.0 | плиты островов, скалы, деревья, горы, ящики, флаги |
| `halloween/` | KayKit Halloween Bits 1.0 | мёртвые деревья, колонны, арка, фонари на мосту |

Источники: github.com/KayKit-Game-Assets. Тексты лицензий лежат рядом (`LICENSE.txt` в каждой папке).

Маяк, мост, гнездо, Мгла, эффекты и интерфейс сделаны в коде и шейдерах (`scripts/world3d.gd`, `shaders/`).

## Звук

`audio/` — вся музыка и все эффекты синтезированы кодом (`tools/gen_audio.py`, numpy + ffmpeg), чужих сэмплов нет. Файлы и скрипт — наши, лицензия CC0 1.0. Пересборка: `python3 tools/gen_audio.py` (или `... sfx` / `... music`).
Иконки интерфейса — game-icons.net (CC BY 3.0, авторы Lorc, Delapouite, Skoll, Caro Asercion), список в `icons/CREDITS.md`.

Финальные звуки боя, музыка «Осада» и голоса героев и тварей сгенерированы поверх базового набора: `python3 tools/gen_audio.py` (база), затем `python3 tools/gen_music_v2.py assets/audio game` (тёмная музыка, тяжёлые удары) и `python3 tools/gen_voices.py assets/audio` (голоса). Файлы перезаписываются по именам.
