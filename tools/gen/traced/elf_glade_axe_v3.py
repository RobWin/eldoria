"""Elf glade axe, toy style (eldoria-weapon-toy-elf-glade-axe-v3): third draft of arsenal row E10. The arsenal gives 3.80 studs; built
2.80 studs (Y -0.112 / 0.672 m), shortened on the owner's wish "Die Äxte sehen noch zu lang aus". v2 (3.80, head too small, haft too thin) stays as it is. Big-head rework:
the head is scaled up and starts at v 322 mm; no clearance span applies, the numbers are reported in the spec as headFit and the
wiring must widen the name envelopes. The width cap is raised from 0.448 m to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; this head is 453 mm wide, just
above the old cap, and needed the raise. Haft x1.4.

Drawing followed: the elf axe of the "Elfen" row of the "Waffen pro Rasse" panel of the private sheet weapons-race-kit (12x
crop, grid in 1/12 source pixel; only about 33 x 27 source pixels, so the outline is approximate): a DOUBLE-bit head in
lime-green and gold, a larger left bit with a swept upper horn and a long lower horn under a deep concave arc, a smaller right
bit with a horn at the upper outer corner, a gold centre post with a green gem between them and a gold rim along the edges.
The drawing is tilted about 22 degrees; the outline was traced by eye as two polygons (listed in the module) and rotated back so
the haft axis is vertical. The drawn scale is 10 mm per source pixel (head width about 340 mm); the build scales it up with
A.fit_head to about 14.5 mm per pixel vertically and 0.88x (left) / 1.10x (right) of that sideways. The private sheet is never
read by the build and no pixel of it is in the repo. NOT drawn at that length: the long haft, the hand bands (cord wrapping at
the first hand -30..150 mm and the second hand 166..296 mm, like the v3 axes: gripBandHigh 228 mm; the green cord is an
addition, the drawn haft is plain brown); the Y extents are our own (butt end -0.112 m, tip 0.672 m). Both bits cut; the larger
bit is build +Z. Millimetres about the grip origin.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-glade-axe-v3"
YMIN, YTIP = B.extent(2.8, 1.0)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Elf toy glade axe v3 (traced style)", weapon_type="axe", race="elf",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), centre_z=False, width_cap=1.0, supersedes="eldoria-weapon-toy-elf-glade-axe-v2",
    supersedes_note="v3: 2.8 studs (arsenal row E10: 3.8, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"), big-head rework: head from 322 mm, 453 mm wide, haft x1.4; no clearance span applies",
    provenance=("redrawn in the owner-accepted traced toy style after the elf axe of the 'Waffen pro Rasse' panel of the "
                "private sheet weapons-race-kit (a very small drawing, about 33 x 27 source pixels, so the outline is "
                "approximate): the double-bit head outline, the gold centre post with its gem and the colour regions were "
                "traced by eye from a zoomed crop into polygon tables (source pixels, rotated 22 degrees to straighten the "
                "drawing, converted at a fixed mm per pixel); the private sheet is never read by the build and no pixel of "
                "it is in the repo; the head is scaled up from the drawing (see supersedesNote and headFit); the long haft with its hand "
                "bands and the butt cap are not drawn at that length; the Y extents are our own, the arsenal row E10's 3.80 studs "
                "were shortened on the owner's wish"),
    frame="haft along Blender +Y (top horn up), width along Z, thickness along X; length 2.80 studs (arsenal row E10 says 3.80; shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"; butt end -0.112 m); double-bit head, the larger drawn bit on build +Z, the smaller on build -Z; second hand on the plain haft band at y = 0.228 m",
    label="toy elf-glade-axe v3", extra_spec={
        "arsenalLengthStuds": 2.8, **A.second_hand_spec(),
        "drawing": {"sheet": "weapons-race-kit", "item": "elf axe of the Waffen pro Rasse panel", "followed": True},
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring",
        "arsenalNote": "arsenal row E10 gives 3.80 studs; built 2.80, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"",
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 453 mm wide, just above the old cap, and needed the raise"})

# ---- trace (12x crop pixels, origin source pixel (290, 624)), polygons clockwise from the top horn
ZOOM, TILT, PIVOT = 12.0, 22.0, (375.0, 250.0)
LEFT_POLY = [(245, 115), (300, 170), (375, 215), (375, 300), (295, 292), (250, 295), (200, 330), (165, 385), (140, 300), (150, 230),
             (190, 160)]
RIGHT_POLY = [(375, 215), (470, 250), (545, 225), (552, 262), (500, 340), (440, 420), (395, 452), (410, 400), (395, 350), (375, 330)]
POST = (335, 175, 415, 330)  # x0, y0, x1, y1 before rotation
LEAFFACE = A.LEAF
GOLD = B.BRASS
TONES = [0.34, 0.50, 0.56, 0.78, 0.9, 1.0]


def rot(pt):
    s, c = math.sin(math.radians(TILT)), math.cos(math.radians(TILT))
    dx, dy = pt[0] - PIVOT[0], pt[1] - PIVOT[1]
    return ((PIVOT[0] + dx * c + dy * s) / ZOOM, (PIVOT[1] - dx * s + dy * c) / ZOOM)


def poly_rows(poly, y_lo, y_hi, n):
    """Rows (y, x_min, x_max) of the rotated polygon at n heights between y_lo and y_hi (source pixels)."""
    pts = [rot(q) for q in poly]
    rows = []
    for i in range(n):
        y = y_lo + (y_hi - y_lo) * i / (n - 1)
        xs = []
        for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1]):
            if (y0 <= y < y1) or (y1 <= y < y0):
                xs.append(x0 + (y - y0) / (y1 - y0) * (x1 - x0))
        if len(xs) >= 2:
            rows.append((y, min(xs), max(xs)))
    return rows


_L = [rot(q) for q in LEFT_POLY]
_R = [rot(q) for q in RIGHT_POLY]
Y0 = min(q[1] for q in _L + _R)
AX = rot(((POST[0] + POST[2]) / 2, (POST[1] + POST[3]) / 2))[0]
LEFT = poly_rows(LEFT_POLY, min(q[1] for q in _L), max(q[1] for q in _L) - 0.1, 16)
RIGHT = poly_rows(RIGHT_POLY, min(q[1] for q in _R), max(q[1] for q in _R) - 0.1, 16)
CORD = [(0.0, "#06200A"), (0.3, "#1E5A24"), (0.6, "#3E8A38"), (0.85, "#6AB650"), (1.0, "#B0E080")]

Y1 = max(q[1] for q in _L + _R)
K_MM, (SXL, SXR), HEAD_BOT = A.fit_head([LEFT, RIGHT], AX, Y0, Y1, V_TIP, (-230.0, 230.0), v0=320.0, cap=4.0)


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def u_(x):
    return (x - AX) * K_MM


def patch(ci, f, v, u, si, col):  # gold rim along the edges (the two brightest columns), lime face inside
    return mix(col, ramp(GOLD, 0.62 + 0.2 * (ci - 3)), 0.75) if ci in (4,) else col


def build(p):
    h = 36.0
    v_lo, v_hi = v_(max(q[1] for q in _L + _R)), V_TIP
    A.bit(p, A.mm_rows(LEFT, AX, Y0, V_TIP, K_MM, sx=SXL), -1, h, LEAFFACE, v_lo, v_hi, 4.0, tones=TONES, patch=patch, name="bitL", lift=0)
    A.bit(p, A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SXR), 1, h, LEAFFACE, v_lo, v_hi, 5.0, tones=TONES, patch=patch, name="bitR", lift=0)
    top, bot = v_(rot((375, POST[1]))[1]), v_(rot((375, POST[3]))[1])
    with p.part("blade"):  # gold centre post, thicker than the bits, with the green gem
        B.box(p, -30, 30, bot, top, 44, lambda u, v, side: ramp(GOLD, B.clamp(.55 + .25 * (u / 26) - .1 * (top - v) / 150 + (.08 if side > 0 else 0))),
              "post", bevel=8)
        K.pyramid(p, (0, top - 0.42 * (top - bot)), 14, 20, 34, 41, rgb("#1E6A34"), rgb("#9CF0A8"), "gem")
    with p.part("guard"):
        T.lathe(p, "ferrule", [(29, bot + 2, (.4, .4, .4)), (36, bot - 6, (.7, .6, .5)), (35, bot - 26, (.8, .7, .6)), (25, bot - 36, (.5, .4, .4))],
                lambda u, v, t, k: ramp(GOLD, B.clamp(t[1] * .6 + .3 * u + .25)), flat=0.9, smooth=False, sides=8)
    prof = [(18, max(bot - 30, 350), 0), (19, 320, 0)] + B.banded(20, 296, 166, 15, r_end=18) + [(18, 158, 0)] + \
        B.banded(20, 150, -30, 15, r_end=18) + [(18, -40, 0), (21, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], wood=B.WOOD, wrap=CORD, seed=4, thick=1.4)
    A.butt(p, V_END, 19, GOLD, [(19, -66, .4), (26, -78, .7), (27, -92, .75), (19, -104, .55)], sides=8, smooth=True, thick=1.3)
    A.check_second_hand(p)
    A.head_report(p, ASSET_ID, A.HARD_2H, V_END, V_TIP, CONFIG.extra_spec)
