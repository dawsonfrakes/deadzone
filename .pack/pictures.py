# Writes pictures the way a graphics card keeps them, with all their smaller sizes.
import io, struct
import numpy as np
from PIL import Image

def blocks(im, kind):
    w, h = im.size
    if w % 4 or h % 4: im = im.resize((max(w+3 & ~3, 4), max(h+3 & ~3, 4)), Image.NEAREST)
    b = io.BytesIO(); im.save(b, 'DDS', pixel_format=kind); b = b.getvalue()
    return b[:148 if b[84:88] == b'DX10' else 128], b[148 if b[84:88] == b'DX10' else 128:]

def write(path, im, kind, size=None):
    """kind: DXT1 a color, DXT5 one with holes or that one sees through, BC5 a normal"""
    im = im.convert('RGBA' if kind == 'DXT5' else 'RGB')
    if size and max(im.size) > size: im = im.resize((size*im.size[0]//max(im.size), size*im.size[1]//max(im.size)), Image.LANCZOS)
    head, body = None, b''; levels = 0; w, h = im.size; now = im
    share = (np.asarray(im)[:, :, 3] > 107).mean() if kind == 'DXT5' else 0
    while True:
        level = now
        if kind == 'DXT5' and levels and share:          # leaves would get thinner from afar
            a = np.asarray(now).astype(float); cut = np.quantile(a[:, :, 3], 1-share) if share < 1 else 255
            a[:, :, 3] = np.clip(a[:, :, 3]*(107/max(cut, 20)), 0, 255); level = Image.fromarray(a.astype('u1'), 'RGBA')
        h0, b = blocks(level, kind); head = head or h0; body += b; levels += 1
        if now.size == (1, 1): break
        now = im.resize((max(w >> levels, 1), max(h >> levels, 1)), Image.BOX)
    head = bytearray(head)
    if kind == 'BC5': struct.pack_into('<4I', head, 128, 83, 3, 0, 1)   # two whole channels, and not one of no kind
    flags, = struct.unpack_from('<I', head, 8); struct.pack_into('<I', head, 8, flags | 0x20000); struct.pack_into('<I', head, 28, levels); struct.pack_into('<I', head, 108, 0x401008)
    open(path, 'wb').write(bytes(head)+body)
