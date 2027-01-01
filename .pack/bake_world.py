#
# Packs the map: what Astra drew and wrote down goes in, land.bin and world.bin come out.
#
#     python .pack/bake_world.py FOLDER_WITH_THE_WORLD
#
# shared/world/land.jai says what the numbers mean.
#

import json, math, os, struct, sys
import numpy as np

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
art  = sys.argv[1]
out  = os.path.join(here, 'world')

MIDDLE_X, MIDDLE_Z, HALF, CELL, STEP = 112.0, -246.0, 4096.0, 4.0, 0.02
WADE = 0.9                                         # nobody sinks deeper into a lake

SURFACE = dict(stone=1, plaster=1, earth=3, wood=4, metal=5)
GROUND  = [2, 3, 1, 3, 1, 1, 2, 2, 3]              # dry grass, dirt, rock, sand, asphalt, gravel, forest floor, field, lake bed
COVER   = dict(barrel_red=1, barrel_blue=1, tent=3, fence_wood=4, crate_wood=4, bench=4, table=4, fence_wire=5, gate=5,
               sign_1=6, sign_2=6, sign_3=6, sign_4=6)
POROUS  = {'fence_wire', 'gate'}
SHEETS  = {'depot_freight', 'garage_bay', 'hangar_rill', 'station_grid', 'shop_cafe', 'shop_clinic', 'shop_market'}   # metal doors
SPOT    = dict(gun=1, gear=2, ammo=3, medical=4, small=5)
TREES   = ['tree_pine_1', 'tree_pine_2', 'tree_pine_3', 'tree_oak_1', 'tree_oak_2', 'tree_oak_3', 'tree_birch_1', 'tree_birch_2', 'tree_dead']
CARS    = dict(patrol=1, offroad=2, pickup=3, atv=4)
TYPES   = {5121: 'u1', 5123: '<u2', 5125: '<u4', 5126: '<f4'}

def path(name): return os.path.join(art, name)

def triangles(name):
    """[(material, 3 x 3 array)] of NAME_solid.glb"""
    data = open(path(name+'_solid.glb'), 'rb').read()
    n    = struct.unpack('<I', data[12:16])[0]
    doc  = json.loads(data[20:20+n]); binary = data[28+n:]

    def read(i):
        a = doc['accessors'][i]; v = doc['bufferViews'][a['bufferView']]
        wide = dict(SCALAR=1, VEC3=3)[a['type']]; kind = np.dtype(TYPES[a['componentType']])
        at = v.get('byteOffset', 0)+a.get('byteOffset', 0); stride = v.get('byteStride', wide*kind.itemsize)
        return np.ndarray((a['count'], wide), kind, binary, at, (stride, kind.itemsize)).copy()

    def turned(node):
        if 'matrix' in node: return np.array(node['matrix'], float).reshape(4, 4).T
        x, y, z, w = node.get('rotation', [0, 0, 0, 1]); m = np.eye(4)
        m[:3, :3] = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                              [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])*np.array(node.get('scale', [1, 1, 1]))
        m[:3, 3] = node.get('translation', [0, 0, 0]); return m

    result = []
    def visit(i, above):
        node = doc['nodes'][i]; m = above@turned(node)
        if 'mesh' in node:
            mesh = doc['meshes'][node['mesh']]
            word = next((w for w in SURFACE if (mesh.get('name') or node.get('name', '')).startswith(w)), 'stone')
            for p in mesh['primitives']:
                v = read(p['attributes']['POSITION'])@m[:3, :3].T+m[:3, 3]
                for t in read(p['indices']).reshape(-1, 3): result.append((SURFACE[word], v[t.astype(int)]))
        for c in node.get('children', []): visit(c, m)
    for i in doc['scenes'][doc.get('scene', 0)]['nodes']: visit(i, np.eye(4))
    return result

def lines(name): return [l.split() for l in open(path(name)) if l.strip()]
def text(s, n):  return s.encode()[:n-1].ljust(n, b'\0')

# The ground, and the lakes in it

heights = np.fromfile(path('land.bin'), '<u2').reshape(2049, 2049).astype(float)*STEP
ground  = np.fromfile(path('ground.bin'), 'u1').reshape(2048, 2048)
surface = np.array(GROUND, 'u1')[ground]

def inside(outline, xs, zs):
    x, z = np.meshgrid(xs, zs); hit = np.zeros(x.shape, bool)
    for (x0, z0), (x1, z1) in zip(outline, outline[1:]+outline[:1]):
        if z0 == z1: continue
        hit ^= ((z0 > z) != (z1 > z)) & (x < (x1-x0)*(z-z0)/(z1-z0)+x0)
    return hit

west, north = MIDDLE_X-HALF, MIDDLE_Z-HALF
points      = np.arange(2049)*CELL
for lake in lines('lakes.txt'):
    water = float(lake[0]); outline = [(float(a), float(b)) for a, b in zip(lake[1::2], lake[2::2])]
    wet   = inside(outline, west+points, north+points)
    heights = np.where(wet, np.maximum(heights, water-WADE), heights)
    middle  = (heights[:-1, :-1]+heights[1:, :-1]+heights[:-1, 1:]+heights[1:, 1:])/4
    wet     = inside(outline, west+points[:-1]+CELL/2, north+points[:-1]+CELL/2)
    surface[wet & (middle < water-0.05)] = 11
    surface[wet & (middle < water-0.5)]  = 10
with open(os.path.join(out, 'land.bin'), 'wb') as f:
    f.write(np.round(heights/STEP).astype('<u2').tobytes()); f.write(surface.tobytes())
    f.write(ground.tobytes())     # only for the picture

def height(x, z):
    u, v = (x-west)/CELL, (z-north)/CELL; i, j = int(u), int(v); u -= i; v -= j
    a, b, c, d = heights[j, i], heights[j, i+1], heights[j+1, i], heights[j+1, i+1]
    return a+u*(b-a)+v*(c-a) if u+v <= 1 else d+(1-u)*(c-d)+(1-v)*(b-d)

# What stands on it

places = lines('places.txt')
names  = sorted({p[0] for p in places}, key=lambda n: (not os.path.exists(path(n+'.txt')), n))
kinds, faces, panels, spots = b'', b'', b'', b''
n_faces = n_panels = n_spots = 0
inside_out = []
for name in names:
    first = n_faces, n_panels, n_spots
    solid = triangles(name) if os.path.exists(path(name+'_solid.glb')) else []
    volume = sum(np.dot(t[0], np.cross(t[1], t[2])) for _, t in solid)/6
    if solid and volume < 0: inside_out.append(name)
    for tag, t in solid:
        if volume < 0: t = t[::-1]
        faces += struct.pack('<9fI', *t.flatten(), tag); n_faces += 1
    every = np.concatenate([t for _, t in solid]) if solid else np.zeros((1, 3))
    building = os.path.exists(path(name+'.txt'))
    for l in lines(name+'.txt') if building else []:
        if l[0] in ('door', 'window'):
            kind = 1 if l[0] == 'door' else 2
            panels += struct.pack('<6f2I', *map(float, l[1:7]), kind, int(kind == 1 and name in SHEETS)); n_panels += 1
        elif l[0] == 'loot':
            spots += struct.pack('<3fI', *map(float, l[1:4]), SPOT[l[4]]); n_spots += 1
    kinds += struct.pack('<6i4I3f20s', first[0], n_faces-first[0], first[1], n_panels-first[1], first[2], n_spots-first[2],
                         COVER.get(name, 0), int(name in POROUS), int(name == 'barrel_red'), int(building),
                         float(np.hypot(every[:, 0], every[:, 2]).max()), every[:, 1].min(), every[:, 1].max(), text(name, 20))
number = {n: i for i, n in enumerate(names)}
# Buildings first, so that their numbers stay when Astra moves a fence.
places.sort(key=lambda p: not os.path.exists(path(p[0]+'.txt')))
placed = b''.join(struct.pack('<4fI', *map(float, p[1:5]), number[p[0]]) for p in places)

trees = np.fromfile(path('trees.bin'), '<f4').reshape(-1, 5)
plant = np.zeros(len(trees), [('at', '<f4', 4), ('kind', '<u4')]); plant['at'] = trees[:, :4]; plant['kind'] = trees[:, 4].astype(int)
trunks = b''
for name in TREES:
    v = np.concatenate([t for _, t in triangles(name)])
    trunks += struct.pack('<3f20s', float((v[:, 0].max()-v[:, 0].min()+v[:, 2].max()-v[:, 2].min())/4), v[:, 1].max(), v[:, 1].max(), text(name, 20))

towns = lines('names.txt')
named = b''.join(struct.pack('<3f28s', *map(float, t[:3]), text(' '.join(t[3:]), 28)) for t in towns)

parked = b''
cars   = lines('cars.txt')
for c in cars:
    x, y, z, a = map(float, c[1:5]); s, k = math.sin(a), math.cos(a)
    grade = (height(x+1.3*s, z+1.3*k)-height(x-1.3*s, z-1.3*k))/2.6; bank = (height(x+0.8*k, z-0.8*s)-height(x-0.8*k, z+0.8*s))/1.6
    parked += struct.pack('<I6f', CARS[c[0]], x, height(x, z), z, a, math.atan(grade), math.atan(bank))

with open(os.path.join(out, 'world.bin'), 'wb') as f:
    f.write(struct.pack('<I9i', 0x444c5a31, len(places), len(names), n_faces, n_panels, n_spots, len(trees), len(TREES), len(towns), len(cars)))
    for part in (placed, kinds, faces, panels, spots, plant.tobytes(), trunks, named, parked): f.write(part)
sizes = dict(zip(names, [0]*len(names)))
print(f'{len(places)} places of {len(names)} kinds, {n_faces} faces, {n_panels} panels, {n_spots} spots, {len(trees)} trees, {len(towns)} names, {len(cars)} cars')
if inside_out: print('turned around because they were inside out:', *inside_out)
