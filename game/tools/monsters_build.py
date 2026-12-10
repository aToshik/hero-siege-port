"""Quaternius Ultimate Monsters (CC0, glTF с вшитой текстурой 1024) -> компактный GLB:
только нужные анимации и текстура 256x256 (плоские цвета, на телефоне разницы нет).
Запуск: python3 tools/monsters_build.py <папка Ultimate Monsters> assets/monsters"""
import base64, io, json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import strip_glb
from PIL import Image

BIG = ["Orc", "Dino", "Frog", "Cactoro", "Tribal", "Birb", "Orc_Skull", "Yeti", "Alien", "Demon", "MushroomKing", "Ninja", "Fish", "BlueDemon"]
FLY = ["Demon", "Ghost", "Ghost_Skull", "Dragon_Evolved", "Dragon"]
BIG_ANIMS = ["Idle", "Walk", "Run", "Punch", "HitReact", "Death"]
FLY_ANIMS = ["Flying_Idle", "Fast_Flying", "Headbutt", "Punch", "HitReact", "Death"]


def convert(src, dst, anims, size=256):
    j = json.load(open(src))
    uri = j['buffers'][0]['uri']
    b = bytearray(base64.b64decode(uri.split(',', 1)[1]))
    for im in j['images']:
        v = j['bufferViews'][im['bufferView']]
        png = Image.open(io.BytesIO(bytes(b[v['byteOffset']:v['byteOffset'] + v['byteLength']]))).convert('RGB')
        out = io.BytesIO(); png.resize((size, size), Image.LANCZOS).save(out, 'PNG', optimize=True)
        while len(b) % 4: b.append(0)
        v['byteOffset'] = len(b); v['byteLength'] = len(out.getvalue()); b += out.getvalue()
    j['buffers'][0] = {'byteLength': len(b)}
    full = {a['name']: a['name'].split('|')[-1] for a in j.get('animations', [])}
    ren = {k: v for k, v in full.items() if v in anims}
    tmp = dst + '.tmp'
    strip_glb.save(tmp, j, bytes(b))
    strip_glb.main(tmp, dst, list(ren.keys()), ren)
    os.remove(tmp)


if __name__ == '__main__':
    root, out = sys.argv[1], sys.argv[2]
    os.makedirs(out + '/flying', exist_ok=True)
    for n in BIG:
        convert(f"{root}/Big/glTF/{n}.gltf", f"{out}/{n}.glb", BIG_ANIMS)
    for n in FLY:
        convert(f"{root}/Flying/glTF/{n}.gltf", f"{out}/flying/{n}.glb", FLY_ANIMS)
