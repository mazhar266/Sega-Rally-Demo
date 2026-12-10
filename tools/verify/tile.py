"""Tiles the same crop of several 1440x810 frames side by side, magnified:   tile.py out.png x0,y0,x1,y1[,scale] a.png b.png ...
   Labels are not drawn; frames keep their order. A grey gap separates the tiles."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import load, save

out = sys.argv[1]
x0, y0, x1, y1 = (int(v) for v in sys.argv[2].split(',')[:4])
s = int(sys.argv[3]) if len(sys.argv) > 3 else 2
tiles = [load(p) for p in sys.argv[4:]]
w, h, gap = x1 - x0, y1 - y0, 6
W = len(tiles) * (w * s + gap) - gap
rows = [bytearray([96] * (W * 3)) for _ in range(h * s)]
for t, (iw, ih, bpp, irows) in enumerate(tiles):
    base = t * (w * s + gap)
    for yy in range(h * s):
        srow = irows[y0 + yy // s]
        line = rows[yy]
        for xx in range(w * s):
            p = (x0 + xx // s) * bpp
            o = (base + xx) * 3
            line[o:o + 3] = srow[p:p + 3]
save(out, W, h * s, [bytes(r) for r in rows])
print(out, W, h * s)
