"""Рисует плитки ловушек Бездны (свои, CC0): assets/traps/trap_stun.png, trap_slow.png.
Запуск: python3 tools/gen_traps.py"""
import math, random
from PIL import Image, ImageDraw, ImageFilter
S = 128
def base(col):
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((6, 6, S - 6, S - 6), fill=(24, 22, 26, 230), outline=(70, 64, 72, 255), width=4)
    random.seed(3)
    for _ in range(40):  # трещины/зернистость
        x, y = random.randint(14, S - 14), random.randint(14, S - 14)
        d.point((x, y), fill=(50, 46, 52, 255))
    return im, d
# оглушение: плита с шипами-молниями
im, d = base(None)
c = S // 2
for k in range(8):
    a = k * math.pi / 4
    d.line((c + math.cos(a) * 14, c + math.sin(a) * 14, c + math.cos(a) * 44, c + math.sin(a) * 44), fill=(200, 170, 60, 255), width=5)
d.ellipse((c - 12, c - 12, c + 12, c + 12), fill=(230, 200, 80, 255))
im.filter(ImageFilter.SMOOTH).save("assets/traps/trap_stun.png")
# замедление: плита с ледяной спиралью
im, d = base(None)
pts = []
for i in range(120):
    a = i * 0.18; r = 6 + i * 0.35
    pts.append((c + math.cos(a) * r, c + math.sin(a) * r))
d.line(pts, fill=(110, 170, 220, 255), width=5)
im.filter(ImageFilter.SMOOTH).save("assets/traps/trap_slow.png")
