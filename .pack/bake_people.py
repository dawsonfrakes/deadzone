# Makes world/people.bin: where the joints are in every clip, for hits on the server and for what people hold and wear.
#     python .pack/bake_people.py <art>/people
import os, struct, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
from glb import *

RATE   = 30
JOINTS = ['hips', 'spine', 'chest', 'neck', 'head'] + [n+s for s in ('_l', '_r') for n in ('upper_arm', 'lower_arm', 'hand', 'grip', 'thigh', 'shin', 'foot', 'toe')]

ARMS   = ['grip_r', 'grip_l']
def order(g, first):
    # the ones that the rules know, and then all others that hold skin
    return first+[g.nodes[j]['name'] for j in g.json['skins'][0]['joints'] if g.nodes[j]['name'] not in first]

def bake(g, joints):
    clips, rows, first = b'', [], 0
    for a in g.json['animations']:
        long, moved = g.clip(a); n = max(int(round(long*RATE)), 1)+1
        for i in range(n):
            at = g.places(moved(min(i/RATE, long)))
            for j in joints: m = at[g.names[j]]; rows.append([*m[:3, 3], *quat(m[:3, :3])])
        clips += struct.pack('<24s2if', a['name'].encode(), first, n, long); first += n
    return clips, np.array(rows, '<f4'), first, len(g.json['animations'])

if __name__ == '__main__':
    art, out = sys.argv[1], os.path.join(os.path.dirname(__file__), '..', 'world')
    g = Glb(os.path.join(art, 'person_a.glb'))
    # What skins the corners is the bone, but the grips are plain nodes: both are in the world of the file.
    clips, rows, frames, n = bake(g, order(g, JOINTS))
    h = Glb(os.path.join(art, 'arms.glb'))
    arms, arm_rows, arm_frames, arm_n = bake(h, order(h, ARMS))
    with open(os.path.join(out, 'people.bin'), 'wb') as f:
        f.write(struct.pack('<I6i', 0x504f5345, n, frames, len(order(g, JOINTS)), arm_n, arm_frames, len(order(h, ARMS)))+clips+arms+rows.tobytes()+arm_rows.tobytes())
    print(n, 'clips', frames, 'frames;', arm_n, 'of the arms', arm_frames, 'frames')
    rest = {j: rows[k] for k, j in enumerate(JOINTS)}
    for j in ('hips', 'head', 'grip_r', 'foot_l'): print(j, rest[j].round(3))
