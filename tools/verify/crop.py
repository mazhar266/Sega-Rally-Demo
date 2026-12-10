"""Side-by-side crops of matching regions from two screenshots.
   python crop.py a.png b.png out.png x0,y0,x1,y1 [scale]"""
import sys
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import load, save

a, b, out, box = sys.argv[1:5]
scale = int(sys.argv[5]) if len(sys.argv) > 5 else 1
x0, y0, x1, y1 = (int(v) for v in box.split(','))
wa, ha, ba, ra = load(a)
wb, hb, bb, rb = load(b)
w, h = (x1 - x0) * scale, (y1 - y0) * scale
rows = []
for y in range(h):
    sa = ra[y0 + y // scale][(x0) * ba:(x1) * ba]
    sb = rb[y0 + y // scale][(x0) * bb:(x1) * bb]
    line = bytearray()
    for x in range(w):
        line += sa[(x // scale) * ba:(x // scale) * ba + 3]
    line += b'\xff\xff\xff'
    for x in range(w):
        line += sb[(x // scale) * bb:(x // scale) * bb + 3]
    rows.append(bytes(line))
save(out, w * 2 + 1, h, rows)
print(out, w * 2 + 1, 'x', h)
