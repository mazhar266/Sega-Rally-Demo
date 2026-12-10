"""Brightness-boosted copy of a dark screenshot (sRGB-space multiply, for inspection only).
   python gain.py in.png out.png factor"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare import load, save
w, h, bpp, rows = load(sys.argv[1])
f = float(sys.argv[3])
out = []
for row in rows:
    line = bytearray()
    for i in range(0, len(row), bpp):
        for c in range(3):
            line.append(min(255, int(row[i + c] * f)))
    out.append(bytes(line))
save(sys.argv[2], w, h, out)
