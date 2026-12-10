"""A float raw dump of a bloom step as a PNG (linear values x gain, for looking at).
   python rawtopng.py in.raw out.png w h [gain] [top]
Reads float32 RGB (both engines' dumps) or half float RGBA; the rows start at the bottom (WebGL
readPixels, the web build's dumps) unless the last argument is `top` (the Godot harness)."""
import struct
import sys

from PIL import Image

src, dst, w, h = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
gain = float(sys.argv[5]) if len(sys.argv) > 5 else 1.0
flip = not (len(sys.argv) > 6 and sys.argv[6] == "top")
data = open(src, "rb").read()
bpp = len(data) // (w * h)


def half(u):
    e = (u >> 10) & 0x1F
    m = u & 0x3FF
    return (m / 1024.0) * 2.0 ** (-14) if e == 0 else (2.0 ** (e - 15)) * (1.0 + m / 1024.0) * (-1.0 if u & 0x8000 else 1.0)


img = Image.new("RGB", (w, h))
pix = img.load()
for y in range(h):
    base = y * w * bpp
    if bpp == 8:
        vals = struct.unpack_from("<%dH" % (w * 4), data, base)
        row = [(half(vals[i]), half(vals[i + 1]), half(vals[i + 2])) for i in range(0, w * 4, 4)]
    else:
        vals = struct.unpack_from("<%df" % (w * 3), data, base)
        row = [(vals[i], vals[i + 1], vals[i + 2]) for i in range(0, w * 3, 3)]
    for x in range(w):
        r, g, b = row[x]
        pix[x, h - 1 - y if flip else y] = (max(0, min(255, int(r * gain))), max(0, min(255, int(g * gain))), max(0, min(255, int(b * gain))))
img.save(dst)
print(dst)
