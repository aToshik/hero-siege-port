#!/usr/bin/env python3
"""Перекраски палитр KayKit для «узнаваемых» Смотрителей: assets/heroes/looks/<герой>.png.
Правила на героя: cloth — сдвиг оттенка ярких цветов одежды (кожа/волосы/дерево, hue 8–38°, не трогаем),
grey — тонирование серого металла (hue, sat, val-множитель). python3 tools/hero_recolor.py"""
import colorsys, os
from PIL import Image
H = os.path.join(os.path.dirname(__file__), "..", "assets", "heroes")
# герой: (исходная текстура, cloth-сдвиг°, sat×, val×, grey(hue°, sat, val×) | None)
LOOKS = {
    "signal":      ("Ranger_ranger_texture", 175, 1.35, 1.1, None),          # сигнальный оранжевый -> холодный сине-бирюзовый кант
    "smith":       ("Rogue_rogue_texture",   150, 1.2, 0.95, (22, 0.22, 1.0)),
    "weaver":      ("Mage_mage_texture",     0,   1.15, 1.0, None),
    "bellringer":  ("Knight_knight_texture", 0,   1.0, 1.0, (44, 0.62, 1.15)),   # золотая броня
    "harpooner":   ("Barbarian_barbarian_texture", 0, 1.0, 1.0, (190, 0.22, 1.0)),
    "ashbearer":   ("Mage_mage_texture",     150, 1.3, 0.8, (8, 0.18, 0.75)),
    "houndmaster": ("Barbarian_barbarian_texture", 0, 1.0, 0.9, (28, 0.28, 0.9)),
    "stormcaller": ("Mage_mage_texture",     -60, 1.2, 1.1, (200, 0.14, 1.0)),
    "lightbearer": ("Rogue_rogue_texture",   0,   0.6, 1.35, (48, 0.25, 1.35)),
    "sapper":      ("Ranger_ranger_texture", 40,  1.2, 1.0, (22, 0.2, 0.9)),
    "gunner":      ("Knight_knight_texture", 0,   1.0, 1.0, (215, 0.34, 0.8)),
}
def run():
    os.makedirs(os.path.join(H, "looks"), exist_ok=True)
    for hero, (src, shift, sm, vm, grey) in LOOKS.items():
        im = Image.open(os.path.join(H, src + ".png")).convert("RGBA")
        px = im.load()
        for y in range(im.height):
            for x in range(im.width):
                r, g, b, a = px[x, y]
                h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
                hd = h * 360
                if s > 0.2 and not (8 <= hd <= 38):
                    h = ((hd + shift) % 360) / 360
                    s = min(1, s * sm); v = min(1, v * vm)
                elif s <= 0.2 and grey and 0.15 < v < 0.9:
                    h = grey[0] / 360; s = grey[1] * (0.5 + v); v = min(1, v * grey[2])
                r, g, b = colorsys.hsv_to_rgb(h, min(s, 1), v)
                px[x, y] = (int(r * 255), int(g * 255), int(b * 255), a)
        im.save(os.path.join(H, "looks", hero + ".png"), optimize=True)
        print(hero)
run()
