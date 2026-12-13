"""Make the NgcFarm_Restocker textures from the NgcFarm logo:

    python tools/make_icon.py <NgcFarm>/curseforge/logo.png [preview.png]

Media/restocker.tga (64 px: TOC IconTexture, Modules list, module menu, Restocker window) and
Media/restocker_logo.tga (128 px: page header) = the original logo (paw, gold ring) with a badge
in the bottom-right corner, overlapping the ring like the X of NgcDestroyer, the envelope of the
Mailer and the coins of NgcFinances: a dark round plate with a thin gold edge and a green
"refill" arrow (a circle arrow around a small gold up-arrow), large enough to read at 16 px.
Transparent background, 32-bit TGA (what the WoW client reads).
"""
import math
import pathlib
import sys

from PIL import Image, ImageDraw

src = Image.open(sys.argv[1]).convert('RGBA')
S = 512
base = src.resize((S, S), Image.LANCZOS)
d = ImageDraw.Draw(base)

DARK = (18, 18, 20, 255)
GOLD = (217, 161, 107, 255)
GREEN = (98, 214, 120, 255)

r = 114                      # badge radius (the same as NgcDestroyer's)
cx, cy = S - r - 10, S - r - 10
d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=DARK)
d.ellipse((cx - r + 10, cy - r + 10, cx + r - 10, cy + r - 10), outline=GOLD, width=10)

# circle arrow: an arc of ~260 degrees with a dark outline, the head at its end (clockwise)
ar = int(r * 0.60)           # arc radius
start, end = -30, 200        # degrees (PIL: 0 = 3 o'clock, clockwise); the gap is at the top right
box = (cx - ar, cy - ar, cx + ar, cy + ar)
d.arc(box, start, end, fill=DARK, width=40)
d.arc(box, start, end, fill=GREEN, width=24)


def point(angle, radius):
    a = math.radians(angle)
    return cx + radius * math.cos(a), cy + radius * math.sin(a)


# the head sits at `end` and points further clockwise (towards the gap)
tip = point(end + 38, ar)
back_l, back_r = point(end - 2, ar + 34), point(end - 2, ar - 34)
d.polygon([tip, back_l, back_r], fill=DARK)
mx, my = (tip[0] + back_l[0] + back_r[0]) / 3, (tip[1] + back_l[1] + back_r[1]) / 3
d.polygon([(mx + (x - mx) * .68, my + (y - my) * .68) for x, y in (tip, back_l, back_r)], fill=GREEN)
tx, ty = point(start, ar)
d.ellipse((tx - 12, ty - 12, tx + 12, ty + 12), fill=GREEN)   # round end of the tail

# small gold up-arrow in the middle: "more"
d.polygon([(cx, cy - 40), (cx - 30, cy - 6), (cx + 30, cy - 6)], fill=DARK)
d.rectangle((cx - 16, cy - 10, cx + 16, cy + 36), fill=DARK)
d.polygon([(cx, cy - 31), (cx - 21, cy - 9), (cx + 21, cy - 9)], fill=GOLD)
d.rectangle((cx - 9, cy - 10, cx + 9, cy + 29), fill=GOLD)

ROOT = pathlib.Path(__file__).resolve().parent.parent
(ROOT / 'Media').mkdir(exist_ok=True)
for size, out in ((64, 'restocker.tga'), (128, 'restocker_logo.tga')):
    base.resize((size, size), Image.LANCZOS).save(ROOT / 'Media' / out)
if len(sys.argv) > 2:        # optional preview sheet (16, 32, 64, 128 px on the NgcFarm background)
    sheet = Image.new('RGBA', (16 + 32 + 64 + 128 + 50, 140), (14, 14, 15, 255))
    x = 10
    for size in (16, 32, 64, 128):
        sheet.alpha_composite(base.resize((size, size), Image.LANCZOS), (x, 6))
        x += size + 10
    sheet.save(sys.argv[2])
