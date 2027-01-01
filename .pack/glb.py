# Reads what the baking scripts need out of a .glb: nodes, meshes, skins and animations.
import json, struct
import numpy as np

TYPES = {5120: 'i1', 5121: 'u1', 5122: '<i2', 5123: '<u2', 5125: '<u4', 5126: '<f4'}
WIDTH = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

class Glb:
    def __init__(g, path):
        b = open(path, 'rb').read()
        n = struct.unpack_from('<I', b, 12)[0]
        g.json = json.loads(b[20:20+n])
        g.bytes = b[28+n:28+n+struct.unpack_from('<I', b, 20+n)[0]] if len(b) > 20+n else b''
        g.nodes = g.json.get('nodes', [])
        g.up = {c: i for i, x in enumerate(g.nodes) for c in x.get('children', [])}
        g.names = {x.get('name', str(i)): i for i, x in sorted(enumerate(g.nodes), key=lambda n: 'mesh' not in n[1])}   # a bone comes before a mesh of the same name

    def read(g, i):
        a = g.json['accessors'][i]; v = g.json['bufferViews'][a['bufferView']]
        t = np.dtype(TYPES[a['componentType']]); w = WIDTH[a['type']]
        at = v.get('byteOffset', 0)+a.get('byteOffset', 0); step = v.get('byteStride', t.itemsize*w)
        raw = np.frombuffer(g.bytes, 'u1', step*(a['count']-1)+t.itemsize*w, at)
        rows = np.lib.stride_tricks.as_strided(raw, (a['count'], t.itemsize*w), (step, 1))
        x = np.ascontiguousarray(rows).view(t).reshape(a['count'], w)
        if a.get('normalized'): x = x.astype('f4')/np.iinfo(t).max
        return x

    def local(g, i, t=None, r=None, s=None):
        n = g.nodes[i]
        if 'matrix' in n and t is None and r is None: return np.array(n['matrix'], float).reshape(4, 4).T
        t = n.get('translation', [0, 0, 0]) if t is None else t
        r = n.get('rotation', [0, 0, 0, 1]) if r is None else r
        s = n.get('scale', [1, 1, 1]) if s is None else s
        m = np.eye(4); m[:3, :3] = turn(r)*np.asarray(s); m[:3, 3] = t
        return m

    # Where each node is. moved holds t, r and s of those that an animation moves
    def places(g, moved={}):
        out = {}
        def at(i):
            if i not in out:
                m = g.local(i, *moved.get(i, (None, None, None)))
                out[i] = at(g.up[i]) @ m if i in g.up else m
            return out[i]
        for i in range(len(g.nodes)): at(i)
        return out

    def clip(g, a):
        tracks = []; most = 0
        for c in a['channels']:
            s = a['samplers'][c['sampler']]; k = g.read(s['input'])[:, 0]; v = g.read(s['output']).astype(float)
            if s.get('interpolation') == 'CUBICSPLINE': v = v.reshape(len(k), 3, -1)[:, 1]
            tracks.append((c['target']['node'], c['target']['path'], k, v, s.get('interpolation'))); most = max(most, k[-1])
        def moved(t):
            out = {}
            for node, path, k, v, how in tracks:
                if path not in ('translation', 'rotation', 'scale'): continue
                i = min(max(np.searchsorted(k, t, 'right')-1, 0), len(k)-1); j = min(i+1, len(k)-1)
                f = 0 if i == j or how == 'STEP' else min(max((t-k[i])/(k[j]-k[i]), 0), 1)
                a, b = v[i], v[j]
                if path == 'rotation' and np.dot(a, b) < 0: b = -b
                x = a+(b-a)*f
                if path == 'rotation': x = x/np.linalg.norm(x)
                row = list(out.get(node, (None, None, None))); row[('translation', 'rotation', 'scale').index(path)] = x; out[node] = tuple(row)
            return out
        return most, moved

    # Every mesh in the world of the file at rest: node, primitive, corners, triangles
    def meshes(g):
        at = g.places()
        for i, n in enumerate(g.nodes):
            if 'mesh' not in n: continue
            for p in g.json['meshes'][n['mesh']]['primitives']:
                v = g.read(p['attributes']['POSITION']).astype(float)
                if 'skin' not in n: v = v @ at[i][:3, :3].T+at[i][:3, 3]
                t = g.read(p['indices'])[:, 0].astype(int) if 'indices' in p else np.arange(len(v))
                yield i, p, v, t.reshape(-1, 3)

def turn(q):
    x, y, z, w = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])

def quat(m):
    m = m/np.linalg.norm(m, axis=0)
    t = m[0, 0]+m[1, 1]+m[2, 2]
    if t > 0: s = 2*np.sqrt(1+t); q = [(m[2, 1]-m[1, 2])/s, (m[0, 2]-m[2, 0])/s, (m[1, 0]-m[0, 1])/s, s/4]
    else:
        i = int(np.argmax(np.diag(m))); j, k = (i+1) % 3, (i+2) % 3
        s = 2*np.sqrt(max(1+m[i, i]-m[j, j]-m[k, k], 1e-12)); q = [0]*4
        q[i] = s/4; q[j] = (m[j, i]+m[i, j])/s; q[k] = (m[k, i]+m[i, k])/s; q[3] = (m[k, j]-m[j, k])/s
    q = np.array(q); return q/np.linalg.norm(q)
