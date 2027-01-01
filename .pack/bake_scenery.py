# Makes world/scenery.bin and look/world/*.png: what stands on the map, the roads and the lakes, as triangles for the card.
#     python .pack/bake_scenery.py <art>/world
# client/scenery.jai says what the numbers mean.
import glob, math, os, shutil, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from glb import *
import io, pictures
from PIL import Image

art  = sys.argv[1]; here = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); look = os.path.join(here, 'look', 'world')
LEFT, TOP, CELL, STEP = 112-4096, -246-4096, 4.0, 0.02
land = np.fromfile(os.path.join(art, 'land.bin'), '<u2')[:2049*2049].reshape(2049, 2049)*STEP

sets, drawables, parts, corners, count = [], [], [], [], 0        # sets: (name, cut, double)
used = {}

def picture(g, j, t):
    i = j['images'][j['textures'][t['index']]['source']]; v = j['bufferViews'][i['bufferView']]
    at = v.get('byteOffset', 0); return bytes(g.bytes[at:at+v['byteLength']])

def set_of(g, m):
    j = g.json; p = m['pbrMetallicRoughness']
    three = picture(g, j, p['baseColorTexture']), picture(g, j, m['normalTexture']), picture(g, j, p['metallicRoughnessTexture'])
    if three not in used:
        name = m['name'].split(':')[0]; n = [s[0] for s in sets].count(name); name += '' if not n else str(n)
        used[three] = len(sets); sets.append((name, m.get('alphaMode') == 'MASK', m.get('doubleSided', False)))
        for what, data in zip(('color', 'normal', 'surface'), three): pictures.write(os.path.join(look, f'{name}_{what}.dds'), Image.open(io.BytesIO(data)), 'BC5' if what == 'normal' else 'DXT5' if what == 'color' and m.get('alphaMode') == 'MASK' else 'DXT1')
    return used[three]

def packed(n):
    q = np.clip(np.round((n+1)*511.5), 0, 1023).astype('u4'); return q[:, 0] | q[:, 1] << 10 | q[:, 2] << 20

def add(p, n, uv, color):
    """Triangles with everything for each corner. The tangent comes out of the uv."""
    global count
    P, U = p.reshape(-1, 3, 3), uv.reshape(-1, 3, 2)
    e1, e2 = P[:, 1]-P[:, 0], P[:, 2]-P[:, 0]; d1, d2 = U[:, 1]-U[:, 0], U[:, 2]-U[:, 0]
    r = d1[:, 0]*d2[:, 1]-d2[:, 0]*d1[:, 1]; r = np.where(np.abs(r) < 1e-12, 1e-12, r)[:, None]
    t = (e1*d2[:, 1:]-e2*d1[:, 1:])/r; b = (e2*d1[:, :1]-e1*d2[:, :1])/r
    t, b = np.repeat(t, 3, 0), np.repeat(b, 3, 0)
    t = t-n*(t*n).sum(1, keepdims=True); l = np.linalg.norm(t, axis=1, keepdims=True); t = np.where(l > 1e-9, t/np.maximum(l, 1e-9), np.array([1.0, 0, 0]))
    sign = ((np.cross(n, t)*b).sum(1) < 0).astype('u4')
    v = np.zeros(len(p), [('p', '<f4', 3), ('n', '<u4'), ('t', '<u4'), ('uv', '<f4', 2), ('c', '<u4')])
    v['p'] = p; v['n'] = packed(n); v['t'] = packed(t) | sign << 30; v['uv'] = uv
    c = np.clip(np.round(np.maximum(color, 0)**(1/2.2)*255), 0, 255).astype('u4'); v['c'] = c[0] | c[1] << 8 | c[2] << 16 | 0xff000000
    corners.append(v); first = count; count += len(v); return first, len(v)

def model(name):
    g = Glb(os.path.join(art, name+'.glb')); at = g.places(); by = {}; low, high = 1e9, -1e9
    for i, n in enumerate(g.nodes):
        if 'mesh' not in n: continue
        m = at[i]; turn_n = np.linalg.inv(m[:3, :3]).T
        for p in g.json['meshes'][n['mesh']]['primitives']:
            a = p['attributes']; k = g.read(p['indices'])[:, 0].astype(int)
            v = (g.read(a['POSITION']) @ m[:3, :3].T+m[:3, 3])[k]; nn = (g.read(a['NORMAL']) @ turn_n.T)[k]; nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-9)
            uv = g.read(a['TEXCOORD_0'])[k].astype(float); mat = g.json['materials'][p['material']]
            by.setdefault(set_of(g, mat), []).append((v, nn, uv, mat['pbrMetallicRoughness'].get('baseColorFactor', [1, 1, 1, 1])[:3]))
            low, high = min(low, v[:, 1].min()), max(high, v[:, 1].max())
    first = len(parts)
    for s, rows in sorted(by.items()):
        start, n = None, 0
        for v, nn, uv, c in rows:
            f, k = add(v, nn, uv, np.array(c)); start = f if start is None else start; n += k
        parts.append((s, start, n))
    drawables.append((name, first, len(parts)-first, low, high))

names = sorted(os.path.basename(f)[:-4] for f in glob.glob(os.path.join(art, '*.glb')) if not f.endswith('_solid.glb'))
for n in names: model(n)

# ---- Roads, in pieces that are near each other
def ground(x, z):
    u, v = (x-LEFT)/CELL, (z-TOP)/CELL; i, j = np.clip(u.astype(int), 0, 2047), np.clip(v.astype(int), 0, 2047); u, v = u-i, v-j
    a, b, c, d = land[j, i], land[j, i+1], land[j+1, i], land[j+1, i+1]
    return np.where(u+v <= 1, a+u*(b-a)+v*(c-a), d+(1-u)*(c-d)+(1-v)*(b-d))
def normal(x, z):
    n = np.stack([ground(x-1, z)-ground(x+1, z), np.full_like(x, 2.0), ground(x, z-1)-ground(x, z+1)], -1); return n/np.linalg.norm(n, axis=-1, keepdims=True)
chunks = []
def chunk(kind, p, n, uv):
    f, k = add(p, n, uv, np.ones(3)); m = (p.max(0)+p.min(0))/2
    chunks.append((kind, f, k, *m, float(np.linalg.norm(p-m, axis=1).max())))
for l in open(os.path.join(art, 'roads.txt')):
    w, *v = map(float, l.split()); q = np.array(v).reshape(-1, 2); d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))])
    if d[-1] < 0.5: continue
    s = np.linspace(0, d[-1], max(int(d[-1]/2), 1)+1); x, z = np.interp(s, d, q[:, 0]), np.interp(s, d, q[:, 1])
    tx, tz = np.gradient(x), np.gradient(z); k = np.maximum(np.hypot(tx, tz), 1e-9); tx, tz = tx/k, tz/k
    a = np.linspace(-0.5, 0.5, max(int(w/1.5), 4)+1)
    X, Z = x[:, None]-tz[:, None]*a*w, z[:, None]+tx[:, None]*a*w; Y = ground(X, Z)+0.035
    P = np.stack([X, Y, Z], -1); N = normal(X, Z); U = np.stack([np.broadcast_to(a+0.5, X.shape), np.broadcast_to(s[:, None]/8, X.shape)], -1)
    def quads(M, i, j): A, B, C, D = M[i:j, :-1], M[i:j, 1:], M[i+1:j+1, 1:], M[i+1:j+1, :-1]; return np.stack([A, C, B, A, D, C], 2).reshape(-1, M.shape[-1])
    for i in range(0, len(s)-1, 48): j = min(i+48, len(s)-1); chunk(0, quads(P, i, j), quads(N, i, j), quads(U, i, j))

# ---- Lakes: cut off one ear after the other
for l in open(os.path.join(art, 'lakes.txt')):
    y, *v = map(float, l.split()); q = [tuple(v[i:i+2]) for i in range(0, len(v), 2)]
    if q[0] == q[-1]: q.pop()
    side = lambda a, b, c: (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    if sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(q, q[1:]+q[:1])) < 0: q.reverse()
    out = []
    while len(q) > 3:
        for i in range(len(q)):
            a, b, c = q[i-1], q[i], q[(i+1) % len(q)]
            if side(a, b, c) > 0 and not any(side(a, b, p) >= 0 and side(b, c, p) >= 0 and side(c, a, p) >= 0 for p in q if p not in (a, b, c)): out += [a, c, b]; q.pop(i); break
        else: raise SystemExit('a lake crosses itself')
    out += [q[0], q[2], q[1]]; p = np.array([(a, y, b) for a, b in out]); chunk(1, p, np.tile([0.0, 1, 0], (len(p), 1)), p[:, [0, 2]]/8)

for n in ('road', 'ground_dry_grass', 'ground_dirt', 'ground_rock', 'ground_sand', 'ground_asphalt', 'ground_gravel', 'ground_forest_floor', 'ground_field', 'ground_lake_bed'):
    for what in ('color', 'normal', 'surface'): pictures.write(os.path.join(look, f'{n}_{what}.dds'), Image.open(os.path.join(art, f'{n}_{what}.png')), 'BC5' if what == 'normal' else 'DXT1')
pictures.write(os.path.join(here, 'look', 'map.dds'), Image.open(os.path.join(art, 'map.png')), 'DXT1')

every = np.concatenate(corners); spots, order = np.unique(every.view('V32').reshape(-1), return_inverse=True)
with open(os.path.join(here, 'world', 'corners.bin'), 'wb') as f: f.write(spots.tobytes())
with open(os.path.join(here, 'world', 'scenery.bin'), 'wb') as f:
    f.write(struct.pack('<I6i', 0x53434e31, len(sets), len(drawables), len(parts), len(chunks), count, len(spots)))
    for s in sets: f.write(struct.pack('<20s2i', s[0].encode(), s[1], s[2]))
    for d in drawables: f.write(struct.pack('<20s2i2f', d[0].encode(), *d[1:]))
    for p in parts: f.write(struct.pack('<3i', *p))
    for c in chunks: f.write(struct.pack('<3i4f', *c))
    f.write(order.astype('<u4').tobytes())
print(len(sets), 'sets', len(drawables), 'drawables', len(parts), 'parts', len(chunks), 'chunks', count, 'triangles times three', len(spots), 'corners')
