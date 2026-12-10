"""Reduced copies of whole frames in a horizontal strip (for a quick look at everything at once).
   python shrink.py out.png factor a.png b.png ..."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import load, save
out, f = sys.argv[1], int(sys.argv[2])
imgs = [load(p) for p in sys.argv[3:]]
w, h = imgs[0][0] // f, imgs[0][1] // f
gap = 6
W = len(imgs) * (w + gap) - gap
rows = [bytearray([96] * (W * 3)) for _ in range(h)]
for t, (iw, ih, bpp, irows) in enumerate(imgs):
    base = t * (w + gap)
    for y in range(h):
        line = rows[y]
        srow = irows[y * f + f // 2]
        for x in range(w):
            q = (x * f + f // 2) * bpp
            line[(base + x) * 3:(base + x) * 3 + 3] = srow[q:q + 3]
save(out, W, h, [bytes(r) for r in rows])
print(out, W, h)
