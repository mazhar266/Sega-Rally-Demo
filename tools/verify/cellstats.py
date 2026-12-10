# Robust per-cell statistics (web vs godot) that ignore film grain: mean, median and quartiles of the
# scene-linear luminance and the mean of a 3x3 box blur of it.
#   python cellstats.py web.png godot.png r,c r,c ...      (cells of compare.py's 6x4 grid)
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import load
w, h, bpp, web = load(sys.argv[1]); web = b''.join(web)
w2, h2, bpp2, god = load(sys.argv[2]); god = b''.join(god)
def srgb_to_lin(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
cache = {}
def lin(buf, bp, x, y):
    i = (y * w + x) * bp
    r, g, b = srgb_to_lin(buf[i]), srgb_to_lin(buf[i + 1]), srgb_to_lin(buf[i + 2])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
def cell(buf, bp, x0, y0, x1, y1):
    vals = [lin(buf, bp, x, y) for y in range(y0, y1) for x in range(x0, x1)]
    vals.sort()
    n = len(vals)
    # 3x3 blur on every 4th pixel
    bl = []
    for y in range(y0 + 1, y1 - 1, 4):
        for x in range(x0 + 1, x1 - 1, 4):
            s = 0.0
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    s += lin(buf, bp, x + dx, y + dy)
            bl.append(s / 9.0)
    bl.sort()
    return sum(vals) / n, vals[n // 2], vals[n // 4], vals[3 * n // 4], sum(bl) / len(bl), bl[len(bl) // 2]
for arg in sys.argv[3:]:
    r, c = (int(v) for v in arg.split(','))
    x0, x1 = c * w // 6, (c + 1) * w // 6
    y0, y1 = r * h // 4, (r + 1) * h // 4
    a = cell(web, bpp, x0, y0, x1, y1); b = cell(god, bpp2, x0, y0, x1, y1)
    print('r%d c%d  mean %.4f / %.4f = %.2f   blur %.4f / %.4f = %.2f   median %.4f / %.4f = %.2f' % (r, c, a[0], b[0], b[0] / max(a[0], 1e-6), a[4], b[4], b[4] / max(a[4], 1e-6), a[1], b[1], b[1] / max(a[1], 1e-6)))
