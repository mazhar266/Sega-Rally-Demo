"""Compares the bloom chain of the two builds level by level: the mean of every blurred level.
   python bloomcmp.py <web prefix> <godot prefix> <strength> [WxH]
Web: web/shots.mjs with BLOOMDUMP=<prefix> -> <prefix>_0..4.raw (the five blurred levels) and
<prefix>_5.raw (their weighted sum, already multiplied by the bloom strength as three.js composites it).
Godot: the harness's bloomdump=<prefix> -> <prefix>_00..11.raw (bright pass, then horizontal and
vertical blur per level; the vertical ones, steps 2, 4, .. 10, are the levels) and <prefix>_11.raw
(the weighted sum times strength^2 x 3: one strength for the sum, strength x 3 for the alpha of the
additive blend that three.js applies to the frame). The last line divides that blend factor out, so
it should read 1.000 when both chains agree."""
import struct
import sys

web, godot = sys.argv[1], sys.argv[2]
strength = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
width, height = (int(v) for v in (sys.argv[4] if len(sys.argv) > 4 else "1440x810").split("x"))


def mean(path):
    data = open(path, "rb").read()
    return sum(struct.unpack("<%df" % (len(data) // 4), data)) / (len(data) // 4)


def halve(size):
    # three.js rounds half up (Math.round); Python's round does not
    return int(size / 2 + 0.5)


w, h = halve(width), halve(height)
print("level  size       web mean   godot mean  ratio")
for level in range(5):
    if level:
        w, h = halve(w), halve(h)
    a, b = mean("%s_%d.raw" % (web, level)), mean("%s_%02d.raw" % (godot, 2 + 2 * level))
    print("  %d    %4dx%-4d %10.6f  %10.6f  %.4f" % (level + 1, w, h, a, b, b / a if a else float("nan")))
a, b = mean("%s_5.raw" % web), mean("%s_11.raw" % godot)
print("sum    %4dx%-4d %10.6f  %10.6f  %.4f" % (halve(width), halve(height), a, b, b / a if a else float("nan")))
if strength and a:
    print("godot sum / web sum / (strength x 3 = %.4f): %.4f" % (strength * 3.0, b / a / (strength * 3.0)))
