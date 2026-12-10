# Per-cell means of a linear HDR readback on both sides: web = the HDRREGION file of web/shots.mjs for the
# box x0,y0,x1,y1, godot = the ".full.raw" of a harness hdrdump (both 1440x810 captures).
#   python hdrcells.py x0,y0,x1,y1 web.region.raw godot.full.raw r,c ...      (cells of compare.py's 6x4 grid)
import sys, struct
X0, Y0, X1, Y1 = (int(v) for v in sys.argv[1].split(','))
web = struct.unpack('<%df' % ((X1 - X0) * (Y1 - Y0) * 3), open(sys.argv[2], 'rb').read())
g = struct.unpack('<%df' % (1440 * 810 * 3), open(sys.argv[3], 'rb').read())
def W(x, y):
    i = ((y - Y0) * (X1 - X0) + (x - X0)) * 3
    return web[i:i + 3]
def G(x, y):
    i = (y * 1440 + x) * 3
    return g[i:i + 3]
for arg in sys.argv[4:]:
    r, c = (int(v) for v in arg.split(','))
    x0, x1 = max(c * 240, X0), min((c + 1) * 240, X1)
    y0, y1 = max(r * 202, Y0), min((r + 1) * 202, Y1)
    n = (x1 - x0) * (y1 - y0)
    sw = [0.0, 0.0, 0.0]; sg = [0.0, 0.0, 0.0]
    for y in range(y0, y1):
        for x in range(x0, x1):
            a = W(x, y); b = G(x, y)
            for k in range(3):
                sw[k] += a[k]; sg[k] += b[k]
    print('r%d c%d  web %.4f %.4f %.4f | godot %.4f %.4f %.4f | ratio %.2f %.2f %.2f' % (r, c, sw[0] / n, sw[1] / n, sw[2] / n, sg[0] / n, sg[1] / n, sg[2] / n, sg[0] / max(sw[0], 1e-6), sg[1] / max(sw[1], 1e-6), sg[2] / max(sw[2], 1e-6)))
