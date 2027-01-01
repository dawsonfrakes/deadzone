# Makes world/cars.bin: the triangles of the cars that stop a bullet.
#     python .pack/bake_cars.py <art>/things
import os, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from glb import *

art, out = sys.argv[1], os.path.join(os.path.dirname(__file__), '..', 'world')
first, faces = [0, 0], []
for name in ('patrol', 'offroad', 'pickup', 'atv'):
    g = Glb(os.path.join(art, f'car_{name}.glb')); own = []
    for i, p, v, t in g.meshes():
        if g.nodes[i]['name'] != 'glass': own.append(v[t])
    own = np.concatenate(own)
    # Near ones together, since each 32 have one box: split in halves along the longest side
    def halves(t):
        if len(t) <= 32: return [t]
        c = t.mean(1); a = int(np.argmax(c.max(0)-c.min(0))); n = max(32*round(len(t)/64), 32); k = np.argsort(c[:, a])
        return halves(t[k[:n]])+halves(t[k[n:]])
    own = np.concatenate(halves(own))
    pad = -len(own) % 32
    faces.append(np.concatenate([own, np.repeat(own[-1:], pad, 0)])); first.append(first[-1]+len(faces[-1]))
faces = np.concatenate(faces).astype('<f4')
with open(os.path.join(out, 'cars.bin'), 'wb') as f: f.write(struct.pack('<6i', *first)+faces.tobytes())
print(first, len(faces))
