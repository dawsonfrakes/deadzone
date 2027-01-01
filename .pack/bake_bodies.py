# Makes world/bodies.bin and look/things/*.dds: people, guns, cars and all that is not fixed to the ground, as triangles that hang on bones.
#     python .pack/bake_bodies.py <art>
# client/bodies.jai says what the numbers mean.
import glob, io, os, shutil, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from glb import *
import pictures
from PIL import Image
from bake_people import JOINTS, ARMS, order

art  = sys.argv[1]; here = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); look = os.path.join(here, 'look', 'things')
os.makedirs(look, exist_ok=True)
people, things = os.path.join(art, 'people'), os.path.join(art, 'things')

# ---- All small pictures into few large ones
SIDE, EDGE = 2048, 8
def images(g):
    j = g.json; m = j['materials'][0]; p = m['pbrMetallicRoughness']; out = []
    for t in (p['baseColorTexture'], m['normalTexture'], p['metallicRoughnessTexture']):
        v = j['bufferViews'][j['images'][j['textures'][t['index']]['source']]['bufferView']]; at = v.get('byteOffset', 0); out.append(bytes(g.bytes[at:at+v['byteLength']]))
    return tuple(out)
files = {os.path.basename(f)[:-4]: Glb(f) for f in sorted(glob.glob(os.path.join(things, '*.glb')))}
whole = {n: Glb(os.path.join(people, n+'.glb')) for n in ('person_a', 'person_b', 'arms', 'parachute')}
sets, place = [], {}                      # place: where a file's own picture went: set, and uv*scale+offset
def write(name, three):
    for what, im in zip(('color', 'normal', 'surface'), three): pictures.write(os.path.join(look, f'{name}_{what}.dds'), im, 'BC5' if what == 'normal' else 'DXT1')
for n, g in whole.items(): place[n] = (len(sets), (1, 1), (0, 0)); sets.append(n); write(n, [Image.open(io.BytesIO(b)) for b in images(g)])
want = {}
for n, g in files.items(): want.setdefault(images(g), []).append(n)
sheets = []
def room(w, h):
    for s in sheets:
        for r in s['rows']:
            if h <= r['h'] and r['x']+w <= SIDE and h > r['h']*0.7: x = r['x']; r['x'] += w; return s, x, r['y']
        if s['y']+h <= SIDE: s['rows'].append({'y': s['y'], 'h': h, 'x': w}); s['y'] += h; return s, 0, s['y']-h
    sheets.append({'rows': [], 'y': 0, 'im': [Image.new('RGB', (SIDE, SIDE), c) for c in ((90, 90, 90), (128, 128, 255), (255, 200, 0))], 'set': len(sets)}); sets.append(f'things_{len(sheets)}')
    return room(w, h)
def padded(im, size):
    a = np.asarray(im.convert('RGB').resize(size, Image.LANCZOS)); return Image.fromarray(np.pad(a, ((EDGE, EDGE), (EDGE, EDGE), (0, 0)), 'edge'))
for three, names in sorted(want.items(), key=lambda w: -max(Image.open(io.BytesIO(b)).size[1] for b in w[0])):
    ims = [Image.open(io.BytesIO(b)) for b in three]; w, h = (max(i.size[k] for i in ims) for k in (0, 1))
    s, x, y = room(w+2*EDGE, h+2*EDGE)
    for to, im in zip(s['im'], ims): to.paste(padded(im, (w, h)), (x, y))
    for n in names: place[n] = (s['set'], (w/SIDE, h/SIDE), ((x+EDGE)/SIDE, (y+EDGE)/SIDE))
for s in sheets: write(sets[s['set']], s['im'])

# ---- Triangles
corners, orders, parts, models, rigs, bones, sockets, count = [], [], [], [], [], [], [], 0
def packed(n):
    q = np.clip(np.round((n+1)*511.5), 0, 1023).astype('u4'); return q[:, 0] | q[:, 1] << 10 | q[:, 2] << 20
def add(p, n, uv, color, joints, weights):
    global count
    P, U = p.reshape(-1, 3, 3), uv.reshape(-1, 3, 2)
    e1, e2 = P[:, 1]-P[:, 0], P[:, 2]-P[:, 0]; d1, d2 = U[:, 1]-U[:, 0], U[:, 2]-U[:, 0]
    r = d1[:, 0]*d2[:, 1]-d2[:, 0]*d1[:, 1]; r = np.where(np.abs(r) < 1e-12, 1e-12, r)[:, None]
    t = np.repeat((e1*d2[:, 1:]-e2*d1[:, 1:])/r, 3, 0); b = np.repeat((e2*d1[:, :1]-e1*d2[:, :1])/r, 3, 0)
    t = t/np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
    # smooth over all corners that are one
    _, k = np.unique(np.round(np.concatenate([p, n, uv], 1), 4), axis=0, return_inverse=True); k = k.reshape(-1)
    s = np.zeros((k.max()+1, 3)); np.add.at(s, k, t); t = s[k]
    t = t-n*(t*n).sum(1, keepdims=True); l = np.linalg.norm(t, axis=1, keepdims=True); t = np.where(l > 1e-9, t/np.maximum(l, 1e-9), np.array([1.0, 0, 0]))
    sign = ((np.cross(n, t)*b).sum(1) < 0).astype('u4')
    v = np.zeros(len(p), [('p', '<f4', 3), ('n', '<u4'), ('t', '<u4'), ('uv', '<f4', 2), ('c', '<u4'), ('j', 'u1', 4), ('w', 'u1', 4)])
    v['p'] = p; v['n'] = packed(n); v['t'] = packed(t) | sign << 30; v['uv'] = uv; v['j'] = joints
    c = np.clip(np.round(np.maximum(np.array(color), 0)**(1/2.2)*255), 0, 255).astype('u4'); v['c'] = c[0] | c[1] << 8 | c[2] << 16 | 0xff000000
    w = np.round(weights/weights.sum(1, keepdims=True)*255).astype(int); w[np.arange(len(w)), w.argmax(1)] += 255-w.sum(1); v['w'] = w
    corners.append(v); first = count; count += len(v); return first, len(v)

def rows(m): return [*m[:3, 3], *quat(m[:3, :3])]
def rig(name, names, at):
    first = len(bones)
    for m in at: bones.append((*rows(m), *rows(np.linalg.inv(m))))
    rigs.append((name, first, len(at))); return len(rigs)-1

def mesh(g, file, title, nodes, r, names, skinned, glass):
    """One thing that is drawn: the meshes of these nodes"""
    at = g.places(); first = len(parts); low, high = np.full(3, 1e9), np.full(3, -1e9); by = {}
    for i in nodes:
        n = g.nodes[i]; m = at[i]
        for p in g.json['meshes'][n['mesh']]['primitives']:
            a = p['attributes']; k = g.read(p['indices'])[:, 0].astype(int) if 'indices' in p else np.arange(len(g.read(a['POSITION']))); mat = g.json['materials'][p['material']]; seen = mat.get('alphaMode') == 'BLEND'
            v, nn, uv = g.read(a['POSITION']).astype(float), g.read(a['NORMAL']).astype(float), g.read(a['TEXCOORD_0']).astype(float)
            if 'skin' in n:
                s = g.json['skins'][n['skin']]; to = np.array([names.index(g.nodes[j]['name']) for j in s['joints']]); j = to[g.read(a['JOINTS_0']).astype(int)]; w = g.read(a['WEIGHTS_0']).astype(float)
                j = np.where(w > 0, j, 0)
            else:
                v = v @ m[:3, :3].T+m[:3, 3]; nn = nn @ m[:3, :3].T; j = np.zeros((len(v), 4), int); j[:, 0] = names.index(n['name']) if n['name'] in names else 0; w = np.zeros((len(v), 4)); w[:, 0] = 1
            nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-9)
            s, scale, move = place[file]
            if not seen: uv = np.clip(uv, 0, 1)*scale+move
            by.setdefault((s, seen), []).append((v[k], nn[k], uv[k], mat['pbrMetallicRoughness'].get('baseColorFactor', [1, 1, 1, 1])[:3], j[k], w[k]))
            low, high = np.minimum(low, v.min(0)), np.maximum(high, v.max(0))
    for (s, seen), pieces in by.items():
        got = [add(*x) for x in pieces]; parts.append((s, int(seen), got[0][0], sum(x[1] for x in got)))
    models.append((title, r, first, len(parts)-first, *low, *high))

def skin_places(g, names): at = g.places(); return [at[g.names[n]] for n in names]
for short, file in (('a', 'person_a'), ('b', 'person_b')):
    g = whole[file]; names = order(g, JOINTS); r = rig(file, names, skin_places(g, names))
    for i, n in enumerate(g.nodes):
        if 'mesh' in n: mesh(g, file, f"{short}_{n['name']}", [i], r, names, True, False)
g = whole['arms']; names = order(g, ARMS); r = rig('arms', names, skin_places(g, names))
for i, n in enumerate(g.nodes):
    if 'mesh' in n: mesh(g, 'arms', f"arms_{n['name']}", [i], r, names, True, False)
g = whole['parachute']; chute = [g.nodes[j]['name'] for j in g.json['skins'][0]['joints']]; r = rig('parachute', chute, skin_places(g, chute))
mesh(g, 'parachute', 'parachute', [i for i, n in enumerate(g.nodes) if 'mesh' in n], r, chute, True, False)
MOVING = ['root', 'trigger', 'magazine', 'bolt', 'pump', 'cylinder', 'limb_top', 'limb_bottom', 'string']
WHEELS = ['body', 'wheel_fl', 'wheel_fr', 'wheel_rl', 'wheel_rr', 'steering']
for file, g in files.items():
    at = g.places(); nodes = [i for i, n in enumerate(g.nodes) if 'mesh' in n]
    if 'skins' in g.json:
        own = [g.nodes[j]['name'] for j in g.json['skins'][0]['joints']]; names = MOVING
        r = rig(file, names, [at[g.names[n]] if n in own else np.eye(4) for n in names])
    elif file.startswith(('car_', 'wreck_')): names = WHEELS; r = rig(file, names, [at[g.names[n]] for n in names])
    else: names = ['root']; r = rig(file, names, [np.eye(4)])
    mesh(g, file, file, nodes, r, names, False, False)
    for s in ('muzzle', 'eject', 'left_hand'):
        if s in g.names and 'skins' in g.json: sockets.append((len(models)-1, ('muzzle', 'eject', 'left_hand').index(s), *at[g.names[s]][:3, 3]))

g = whole['parachute']; moves, frames = [], []
for a in g.json['animations']:
    long, moved = g.clip(a); n = max(int(round(long*30)), 1)+1; moves.append((a['name'], len(frames)//len(chute), n, long))
    for i in range(n):
        at = g.places(moved(min(i/30, long)))
        for j in chute: frames.append(rows(at[g.names[j]]))

v = np.concatenate(corners); u, k = np.unique(v, return_inverse=True); k = k.reshape(-1).astype('<u4')
with open(os.path.join(here, 'world', 'bodies.bin'), 'wb') as f:
    f.write(struct.pack('<I10i', 0x424f4431, len(sets), len(rigs), len(bones), len(models), len(parts), len(sockets), len(moves), len(frames), len(k), len(u)))
    for s in sets: f.write(struct.pack('<20s', s.encode()))
    for r in rigs: f.write(struct.pack('<28s2i', r[0].encode(), *r[1:]))
    f.write(np.array(bones, '<f4').tobytes())
    for m in models: f.write(struct.pack('<28s3i6f', m[0].encode(), *m[1:]))
    for p in parts: f.write(struct.pack('<4i', *p))
    for s in sockets: f.write(struct.pack('<2i3f', *s))
    for m in moves: f.write(struct.pack('<24s2if', m[0].encode(), *m[1:]))
    f.write(np.array(frames, '<f4').tobytes()); f.write(k.tobytes()); f.write(u.tobytes())
print(len(sets), 'sets', len(rigs), 'rigs', len(bones), 'bones', len(models), 'models', len(parts), 'parts', len(sockets), 'sockets', len(moves), 'moves', len(frames), 'chute joints', len(k)//3, 'triangles', len(u), 'corners')

# ---- Icons in one picture, and the sheets of fire and smoke
icons = sorted(glob.glob(os.path.join(things, 'icons', '*.png'))); sheet = Image.new('RGBA', (1600, 1120), (0, 0, 0, 0))
for i, f in enumerate(icons): sheet.paste(Image.open(f).convert('RGBA').resize((152, 152), Image.LANCZOS), (i % 10*160+4, i//10*160+4))
pictures.write(os.path.join(here, 'look', 'icons.dds'), sheet, 'DXT5')
open(os.path.join(here, '.pack', 'icons.txt'), 'w', newline='\n').write(' '.join(os.path.basename(f)[:-4] for f in icons)+'\n')
FX = 'dust smoke gas blood flame fireball muzzle sparks'.split(); sheet = Image.new('RGBA', (4096, 2048))    # four beside another, as FX_ in client/effects.jai
for i, n in enumerate(FX): sheet.paste(Image.open(os.path.join(things, 'fx', 'fx_'+n+'.png')).convert('RGBA'), (1024*(i % 4), 1024*(i//4)))
pictures.write(os.path.join(here, 'look', 'fx.dds'), sheet, 'DXT5')
os.makedirs(os.path.join(here, 'sounds'), exist_ok=True)
for d in ('people', 'things', 'world'):
    for f in glob.glob(os.path.join(art, d, 'sounds', '*.wav')): shutil.copyfile(f, os.path.join(here, 'sounds', os.path.basename(f)))
