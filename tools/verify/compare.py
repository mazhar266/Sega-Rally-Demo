"""Compares a screenshot of the web build with one of the Godot build: a tinted copy plus per-cell means.
   python compare.py web.png godot.png out.png
The output is the Godot frame, tinted where the two differ: red = Godot brighter, blue = Godot darker
(the tint grows with the log2 ratio, saturated at a factor of 2); the cells of a 6x4 grid print
their mean linear luminance in both (web | godot | ratio godot/web).
Also the PNG reader and writer the other scripts share: load(path) -> w, h, bytes per pixel, rows."""
import struct, zlib, sys, math


def load(path):
    d = open(path, 'rb').read()
    p = 8; idat = b''; w = h = ct = 0
    while p < len(d):
        ln, = struct.unpack('>I', d[p:p + 4]); typ = d[p + 4:p + 8]; body = d[p + 8:p + 8 + ln]; p += 12 + ln
        if typ == b'IHDR':
            w, h, bd, ct = struct.unpack('>IIBB', body[:10])
        elif typ == b'IDAT':
            idat += body
    raw = zlib.decompress(idat); bpp = {2: 3, 6: 4, 0: 1, 4: 2}[ct]; stride = w * bpp
    rows = []; prev = bytearray(stride); i = 0
    for y in range(h):
        f = raw[i]; line = bytearray(raw[i + 1:i + 1 + stride]); i += 1 + stride
        if f:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0; b = prev[x]; c = prev[x - bpp] if x >= bpp else 0
                if f == 1: line[x] = (line[x] + a) & 255
                elif f == 2: line[x] = (line[x] + b) & 255
                elif f == 3: line[x] = (line[x] + ((a + b) >> 1)) & 255
                else:
                    pa = abs(b - c); pb = abs(a - c); pc = abs(a + b - 2 * c)
                    pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                    line[x] = (line[x] + pr) & 255
        rows.append(bytes(line)); prev = line
    return w, h, bpp, rows


def save(path, w, h, rgb_rows):
    def chunk(typ, body):
        return struct.pack('>I', len(body)) + typ + body + struct.pack('>I', zlib.crc32(typ + body) & 0xffffffff)
    raw = b''.join(b'\x00' + r for r in rgb_rows)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b'')
    open(path, 'wb').write(data)


def srgb_to_linear(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


if __name__ == '__main__':
    a, b, out = sys.argv[1:4]
    w, h, ba, ra = load(a); w2, h2, bb, rb = load(b)
    assert (w, h) == (w2, h2), (w, h, w2, h2)
    cols, rows_n = 6, 4
    print('mean linear luminance per cell (web | godot | ratio godot/web), %dx%d grid' % (cols, rows_n))
    sums = [[[] for _ in range(cols)] for _ in range(rows_n)]
    out_rows = []
    for y in range(h):
        line = bytearray()
        for x in range(w):
            pa = ra[y][x * ba:x * ba + 3]; pb = rb[y][x * bb:x * bb + 3]
            la = 0.2126 * srgb_to_linear(pa[0]) + 0.7152 * srgb_to_linear(pa[1]) + 0.0722 * srgb_to_linear(pa[2])
            lb = 0.2126 * srgb_to_linear(pb[0]) + 0.7152 * srgb_to_linear(pb[1]) + 0.0722 * srgb_to_linear(pb[2])
            sums[min(y * rows_n // h, rows_n - 1)][min(x * cols // w, cols - 1)].append((la, lb))
            d = math.log2((lb + 0.004) / (la + 0.004))
            s = max(-1.0, min(1.0, d)) * 0.85
            line += bytes([
                min(255, int(pb[0] * (1 - s if s > 0 else 1) + 255 * (s if s > 0 else 0))),
                min(255, int(pb[1] * (1 - abs(s)))),
                min(255, int(pb[2] * (1 + s if s < 0 else 1) + 255 * (-s if s < 0 else 0)))])
        out_rows.append(line)
    save(out, w, h, out_rows)
    for r in range(rows_n):
        cells = []
        for c in range(cols):
            la = sum(v[0] for v in sums[r][c]) / len(sums[r][c]); lb = sum(v[1] for v in sums[r][c]) / len(sums[r][c])
            cells.append('%.3f|%.3f|%.2f' % (la, lb, lb / max(la, 1e-4)))
        print('  '.join(cells))
