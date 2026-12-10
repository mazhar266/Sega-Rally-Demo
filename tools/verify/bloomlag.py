# Frame lag of a bloom chain dump: per frame, the stage's brightness around a point against each
# step's, and the ratio at lags 0..5 (a chain that reads earlier frames shows a tight ratio at lag > 0).
#   python bloomlag.py dir first_frame last_frame x0,y0,x1,y1
# (1440x810 captures; box in full resolution pixels, rows from the top; files <dir>/hdr_fFFFFF.full.raw
# and <dir>/bloom_fFFFFF_NN.raw from the harness with dumps at every capture)
import struct
import sys

d = sys.argv[1]
first, last = int(sys.argv[2]), int(sys.argv[3])
x0, y0, x1, y1 = [int(v) for v in sys.argv[4].split(",")]

def load(path, w, h):
    return struct.unpack("<%df" % (w * h * 3), open(path, "rb").read())

def luma(f, x, y, w):
    i = (y * w + x) * 3
    return 0.299 * f[i] + 0.587 * f[i + 1] + 0.114 * f[i + 2]

def box(f, w, bx0, by0, bx1, by1):
    return sum(luma(f, x, y, w) for y in range(max(0, by0), min(len(f) // (w * 3), by1)) for x in range(max(0, bx0), min(w, bx1)))

sizes = {0: (720, 405), 1: (720, 405), 2: (720, 405), 3: (360, 203), 4: (360, 203), 5: (180, 102), 6: (180, 102),
         7: (90, 51), 8: (90, 51), 9: (45, 26), 10: (45, 26), 11: (720, 405)}
rows = []
for fr in range(first, last + 1):
    stage = load("%s/hdr_f%05d.full.raw" % (d, fr), 1440, 810)
    g = box(stage, 1440, x0, y0, x1, y1) / 4.0
    values = []
    for step in range(12):
        w, h = sizes[step]
        f = load("%s/bloom_f%05d_%02d.raw" % (d, fr, step), w, h)
        k = 1 if step <= 2 or step == 11 else 2 ** ((step - 1) // 2)
        values.append(box(f, w, x0 // 2 // k, y0 // 2 // k, x1 // 2 // k, y1 // 2 // k))
    rows.append([fr, g] + values)
print("frame  stage/4   bright    h0     v0     h1     v1     h2     v2     h3     v3     h4     v4  composite")
for r in rows:
    print("%d %9.0f " % (r[0], r[1]) + " ".join("%6.0f" % v for v in r[2:]))
print("ratio to the stage at frame - lag (min-max over the frames):")
print("step      " + " ".join("lag %d             " % k for k in range(6)))
for s in range(12):
    line = "%-9s " % ("bright" if s == 0 else "composite" if s == 11 else "h%d" % (s // 2) if s % 2 else "v%d" % (s // 2 - 1))
    for k in range(6):
        ratios = [rows[i + k][2 + s] / rows[i][1] for i in range(len(rows) - k) if rows[i][1] > 0]
        line += " %.2f-%.2f      " % (min(ratios), max(ratios))
    print(line)
