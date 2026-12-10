"""Tread and sidewall textures of the rally tyre. scripts/tire.gd builds the carcass to the same layout
and cuts the same block pattern into its geometry; these maps add what the geometry cannot carry at
its vertex count: sipes, moulded ribs, the sidewall lettering, worn and shaded rubber.

    python tools/tire_textures.py        -> assets/textures/tire_albedo.png, tire_normal.png

Layout: u runs once around the carcass (180 segments, the mesh's own), v from the inner bead (0) over
the tread (V_TREAD0 .. V_TREAD1) to the outer bead (1). tire_albedo is sRGB with the roughness in its
alpha, tire_normal is a tangent-space normal map. Needs Pillow and a bold system font.
"""
import hashlib
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "textures")

W, H = 4096, 1024
SEGMENTS = 180
BLOCKS = 30            # per block row: 6 segments each, 2 of them the groove
SHOULDER_LUGS = 15     # per shoulder: 12 segments each, 4 of them the notch
V_TREAD0, V_TREAD1 = 0.335, 0.665
BEAD_RADIUS, SHOULDER_RADIUS = 0.195, 0.345
RUBBER = (92, 90, 88)      # sRGB: about 10 % reflectance. New rubber reflects half that, but a
                           # rally tyre picks up road dust within a corner, and at 4 % it vanished into the rim
LETTERS = (232, 230, 222)
SIDE_LEVEL = 240        # the sidewalls are dustier than the tread: RUBBER is what they reflect on average
RING = [("MUD & TERRAIN", 40, 0.276, 0.25), ("RALLY GRAVEL", 40, 0.276, 0.75),
        ("205/65 R15", 20, 0.225, 0.10), ("M + S", 20, 0.225, 0.60), ("TUBELESS", 20, 0.225, 0.85)]


def font(size):
    for name in ("ariblk.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def sidewall_x(t):
    """Axial half width of the sidewall, from the bead (t = 0) to the shoulder (t = 1)."""
    return 0.095 + 0.030 * math.sin(math.pi * t) ** 0.8 + 0.013 * t ** 3


def sidewall_r(t):
    return BEAD_RADIUS + (SHOULDER_RADIUS - BEAD_RADIUS) * t


# The mesh samples the sidewall at these t and spaces v by the running chord length, as here
SIDE_T = [0.0, 0.08, 0.18, 0.30, 0.43, 0.56, 0.68, 0.79, 0.885, 0.95, 1.0]
SIDE_POINTS = [(sidewall_x(t), sidewall_r(t)) for t in SIDE_T]
SIDE_CHORDS = [math.dist(SIDE_POINTS[i], SIDE_POINTS[i + 1]) for i in range(len(SIDE_POINTS) - 1)]
SIDE_RUNS = [sum(SIDE_CHORDS[:i]) for i in range(len(SIDE_CHORDS) + 1)]


def side_v(t, sign):
    """v along a sidewall at parameter t; sign -1 is the inner wall, +1 the outer one."""
    f = min(max(t, 0.0), 1.0)
    for i in range(len(SIDE_T) - 1):
        if f <= SIDE_T[i + 1] or i == len(SIDE_T) - 2:
            local = (f - SIDE_T[i]) / (SIDE_T[i + 1] - SIDE_T[i])
            run = SIDE_RUNS[i] + SIDE_CHORDS[i] * min(max(local, 0.0), 1.0)
            break
    fraction = run / SIDE_RUNS[-1]
    return V_TREAD0 * (1.0 - fraction) if sign < 0 else V_TREAD1 + fraction * (1.0 - V_TREAD1)


def ring_v(radius, sign):
    """v at which a sidewall has the given radius (the radius grows linearly enough to bisect)."""
    lo, hi = 0.0, 1.0
    for _ in range(30):
        mid = 0.5 * (lo + hi)
        if sidewall_r(mid) < radius:
            lo = mid
        else:
            hi = mid
    return side_v(0.5 * (lo + hi), sign)


def groove(seg, a):
    """The block pattern at segment `seg` (0 .. 179) and tread coordinate a (-1 .. 1): 1 in a void."""
    if abs(a) < 0.14:
        return 0                                                        # centre rib
    if 0.58 <= abs(a) < 0.70:
        return 1                                                        # circumferential grooves
    if abs(a) < 0.58:                                                   # two block rows, staggered
        return 1 if (seg + (3 if a < 0.0 else 0)) % 6 < 2 else 0
    return 1 if (seg + (7 if a < 0.0 else 1)) % 12 < 4 else 0           # shoulder lugs


def scaled_noise(w, h, blur):
    """Blotchy greyscale noise around 128, built small and enlarged."""
    return Image.effect_noise((w, h), 46).convert("L").resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(blur))


def lut(expression):
    """A 256-entry lookup for Image.point from an expression in v (the pixel value) and the module's
    constants, clamped to bytes."""
    return [max(0, min(255, int(eval(expression, globals(), {"v": v})))) for v in range(256)]


IMPORT_UID = {"tire_albedo.png": "uid://dadhik6ba4j4u", "tire_normal.png": "uid://bbq8fnv2dm5pr"}


def write_import(name, normal_map):
    """The map's Godot import settings. Mipmaps stay on: the tyre is seen from half a metre and from
    twenty, and without them the lettering breaks into blocks and the tread shimmers."""
    source = "res://assets/textures/" + name
    dest = "res://.godot/imported/%s-%s.ctex" % (name, hashlib.md5(source.encode()).hexdigest())
    normal = 1 if normal_map else 0
    text = """[remap]

importer="texture"
type="CompressedTexture2D"
uid="{uid}"
path="{dest}"
metadata={{
"vram_texture": false
}}

[deps]

source_file="{source}"
dest_files=["{dest}"]

[params]

compress/mode=0
compress/high_quality=false
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map={normal}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
""".format(uid=IMPORT_UID[name], dest=dest, source=source, normal=normal)
    with open(os.path.join(OUT, name + ".import"), "w", newline="\n") as handle:
        handle.write(text)


def main():
    os.makedirs(OUT, exist_ok=True)
    v0, v1 = int(V_TREAD0 * H), int(V_TREAD1 * H)

    # --- masks of the block pattern ----------------------------------------------------------------------
    groove_mask = Image.new("L", (W, H), 0)
    crown = Image.new("L", (W, H), 0)
    gp, cp = groove_mask.load(), crown.load()
    for y in range(v0, v1 + 1):
        a = -1.0 + 2.0 * (y - v0) / float(v1 - v0)
        for x in range(W):
            if groove((x * SEGMENTS) // W, a):
                gp[x, y] = 255
            else:
                cp[x, y] = 255

    # --- height for the normal map: sipes, hairlines, moulded rings, lettering ----------------------------
    height = Image.new("L", (W, H), 128)
    hp = height.load()
    for y in range(v0, v1 + 1):
        a = -1.0 + 2.0 * (y - v0) / float(v1 - v0)
        rib_line = abs(abs(a) - 0.07) < 0.012 or abs(abs(a) - 0.85) < 0.012
        for x in range(W):
            if gp[x, y]:
                continue
            if rib_line:
                hp[x, y] = 84                                  # longitudinal hairlines
            elif 0.14 <= abs(a) < 0.58 and ((x * SEGMENTS) // W + (3 if a < 0.0 else 0)) % 6 == 3 and x % 12 == 0:
                hp[x, y] = 64                                  # a sipe across the middle of each block
    draw = ImageDraw.Draw(height)
    letters = Image.new("L", (W, H), 0)
    for sign in (1, -1):
        for text, cap_px, radius, centre_u in RING:
            f = font(int(cap_px * 1.42))
            box = f.getbbox(text)
            strip = Image.new("L", (box[2] - box[0] + 24, int(cap_px * 1.8)), 0)
            ImageDraw.Draw(strip).text((0, -box[1]), text, font=f, fill=255)
            # seen from the other side of the car the ring runs the other way: turn the line around
            strip = strip if sign > 0 else strip.rotate(180)
            centre = ring_v(radius, sign)
            x = int(centre_u * W - strip.width * 0.5)
            y = int(centre * H - strip.height * 0.5)
            for dx in (0, -W, W):
                letters.paste(strip, (x + dx, y))
        # a rim protector rib above the bead and a lip at the shoulder
        for radius, half in ((0.222, 2), (0.3345, 3)):
            y = int(ring_v(radius, sign) * H)
            draw.rectangle((0, y - half, W, y + half), fill=158)
    height = ImageChops.add(height, letters.point(lut("v * 150 / 255")))
    grain = scaled_noise(2048, 512, 0.4).point(lut("128 + (v - 128) / 16"))
    height = ImageChops.add(height, grain, 1.0, -128)

    # --- albedo (sRGB) with the roughness in alpha ---------------------------------------------------------
    blotch = scaled_noise(256, 64, 1.2)
    wear = scaled_noise(1024, 256, 0.5)
    shade = blotch.point(lut("SIDE_LEVEL * (1 + (v - 128) * 0.12 / 255)"))
    outer = wear.point(lut("255 * (1 + (v - 128) * 0.06 / 255)"))
    inner = Image.composite(wear.point(lut("255 * (0.84 + (v - 128) * 0.16 / 255)")), outer, crown)
    multiplier = Image.new("L", (W, H), 0)
    multiplier.paste(inner.crop((0, v0, W, v1 + 1)), (0, v0))
    multiplier.paste(Image.new("L", (W, v0), 255), (0, 0))
    multiplier.paste(Image.new("L", (W, H - v1 - 1), 255), (0, v1 + 1))
    multiplier = Image.composite(Image.new("L", (W, H), 110), multiplier, groove_mask)
    shade = ImageChops.multiply(shade, multiplier)
    albedo = Image.merge("RGB", [shade.point(lut("v * %d / %d" % (c, SIDE_LEVEL))) for c in RUBBER])
    keep = ImageChops.multiply(letters, blotch.point(lut("255 * (0.55 + (v - 70) / 110.0)"))).convert("RGB")
    letter_colour = Image.merge("RGB", [channel.point(lut("v * %d / 255" % c)) for channel, c in zip(keep.split(), LETTERS)])
    albedo = ImageChops.add(ImageChops.subtract(albedo, ImageChops.multiply(albedo, keep)), letter_colour)

    rough = Image.new("L", (W, H), 127)
    rough.paste(wear.point(lut("158 + (v - 128) / 12")).crop((0, v0, W, v1 + 1)), (0, v0))
    rough = Image.composite(Image.new("L", (W, H), 190), rough, groove_mask)
    albedo.putalpha(rough)
    albedo.save(os.path.join(OUT, "tire_albedo.png"), optimize=True)

    # --- normal map from the height gradient ---------------------------------------------------------------
    # (x along u, y along v); the texels are near square (0.46 mm x 0.59 mm)
    strength = 0.55
    gx = height.filter(ImageFilter.Kernel((3, 3), [1, 0, -1, 0, 0, 0, 0, 0, 0], scale=1.0 / strength, offset=128))
    gy = height.filter(ImageFilter.Kernel((3, 3), [0, 1, 0, 0, 0, 0, 0, -1, 0], scale=1.0 / strength, offset=128))
    Image.merge("RGB", (gx, gy, Image.new("L", (W, H), 252))).save(os.path.join(OUT, "tire_normal.png"), optimize=True)
    write_import("tire_albedo.png", False)
    write_import("tire_normal.png", True)
    print("wrote tire_albedo.png and tire_normal.png, %dx%d; run the editor import to pick them up" % (W, H))


if __name__ == "__main__":
    sys.exit(main())
