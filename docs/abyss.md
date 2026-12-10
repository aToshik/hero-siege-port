# Спуск в Бездну: каркас (только dev)

Вход: после победы над 4 боссами подземелья у портала выхода (только `is_dev_build()`; в релизе остаётся старая победа).
Отладка: `?abyss=N` в dev или `-- --abyss=N` (N=1..5), `--abyss-unlock` открывает лестницу и ставит героев на неё.

- `scripts/abyss.gd` — генератор: `Abyss.generate(floor, seed)`, геометрия (`push_out`, `has_los`, `field_to`), `pick_cells(data, n, kind, rng)`. Проверка: `godot --headless -s res://tools/abyss_test.gd [-- --dump]`.
- `scripts/abyss_run.gd` — рантайм (`game.abyss_run`, `game.abyss_floor` 0..5): загрузка этажа, спавн, лестница, хуки.
- `config/abyss.json` — этажи (размер, сила тварей, цвета, `mod`).
- Модули подхватываются, если файл есть: `abyss_floors.gd`, `abyss_key.gd`, `abyss_traps.gd`, `abyss_arena.gd` (`Script.new(run)`). Хуки: `on_floor_start(f)`, `on_floor_end(f)`, `on_enemy_killed(u)`, `on_hero_died(h)`, `on_hero_revived(h)`, `on_key_boss_down(pos) -> bool`, `tick(dt)`.
- Данные этажа `run.data`: `start`, `fire`, `shop`, `stairs`, `key_room` (Rect2i блоков), `rooms[]` (kind start/key/stairs/empty/arena), `main_path`, `dead_ends`, `corridor`, `trap_spots`. Метка роли твари: `Unit.tag` ("key_boss").
- Сеть: гость строит этаж по `seed` из снимка (SNAPSHOT VERSION 9), твари приходят снимками.
