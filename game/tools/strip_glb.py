"""Оставляет в GLB только нужные анимации и (опц.) меши; пересобирает бинарный буфер."""
import json, struct, sys

def load(p):
    f = open(p, 'rb').read()
    off = 12; j = None; b = b''
    while off < len(f):
        ln, typ = struct.unpack('<II', f[off:off+8]); chunk = f[off+8:off+8+ln]
        if typ == 0x4E4F534A: j = json.loads(chunk)
        else: b = chunk
        off += 8 + ln
    return j, b

def save(p, j, b):
    js = json.dumps(j, separators=(',', ':')).encode()
    js += b' ' * ((4 - len(js) % 4) % 4); b += b'\0' * ((4 - len(b) % 4) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(b))
    out += struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(b), 0x004E4942) + b
    open(p, 'wb').write(out)

def main(src, dst, keep_anims, rename):
    j, b = load(src)
    keep = set(keep_anims)
    j['animations'] = [a for a in j.get('animations', []) if a['name'] in keep]
    for a in j['animations']:
        if a['name'] in rename: a['name'] = rename[a['name']]
    used = set()
    for m in j.get('meshes', []):
        for pr in m['primitives']:
            used.update(pr['attributes'].values())
            if 'indices' in pr: used.add(pr['indices'])
            for t in pr.get('targets', []): used.update(t.values())
    for s in j.get('skins', []):
        if 'inverseBindMatrices' in s: used.add(s['inverseBindMatrices'])
    for a in j['animations']:
        for s in a['samplers']: used.update([s['input'], s['output']])
    imgviews = {im['bufferView'] for im in j.get('images', []) if 'bufferView' in im}
    amap = {}; new_acc = []
    for i, acc in enumerate(j['accessors']):
        if i in used: amap[i] = len(new_acc); new_acc.append(acc)
    usedviews = {a['bufferView'] for a in new_acc if 'bufferView' in a} | imgviews
    vmap = {}; new_views = []; nb = bytearray()
    for i, v in enumerate(j['bufferViews']):
        if i not in usedviews: continue
        while len(nb) % 4: nb.append(0)
        data = b[v.get('byteOffset', 0): v.get('byteOffset', 0) + v['byteLength']]
        nv = dict(v); nv['byteOffset'] = len(nb); nv['buffer'] = 0
        nb += data; vmap[i] = len(new_views); new_views.append(nv)
    for a in new_acc:
        if 'bufferView' in a: a['bufferView'] = vmap[a['bufferView']]
    for im in j.get('images', []):
        if 'bufferView' in im: im['bufferView'] = vmap[im['bufferView']]
    for m in j.get('meshes', []):
        for pr in m['primitives']:
            pr['attributes'] = {k: amap[v] for k, v in pr['attributes'].items()}
            if 'indices' in pr: pr['indices'] = amap[pr['indices']]
            if 'targets' in pr: pr['targets'] = [{k: amap[v] for k, v in t.items()} for t in pr['targets']]
    for s in j.get('skins', []):
        if 'inverseBindMatrices' in s: s['inverseBindMatrices'] = amap[s['inverseBindMatrices']]
    for a in j['animations']:
        for s in a['samplers']: s['input'] = amap[s['input']]; s['output'] = amap[s['output']]
    j['accessors'] = new_acc; j['bufferViews'] = new_views; j['buffers'] = [{'byteLength': len(nb)}]
    save(dst, j, bytes(nb))

if __name__ == '__main__':
    src, dst = sys.argv[1], sys.argv[2]
    anims = []; ren = {}
    for a in sys.argv[3].split(','):
        if '=' in a: o, n = a.split('='); anims.append(o); ren[o] = n
        else: anims.append(a)
    main(src, dst, anims, ren)
