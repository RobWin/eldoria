"""Human battle axe, toy style (eldoria-weapon-toy-human-battle-axe-v3): third draft of arsenal row H10. The arsenal gives 3.80 studs;
built 3.20 studs (Y -0.112 / 0.784 m), shortened on the owner's wish "Die Äxte sehen noch zu lang aus". v2 (3.80, head too small, haft too thin) stays as it is. Big-head
rework: the head is scaled up and starts at v 322 mm; no clearance span applies, the numbers are reported in the spec as headFit and
the wiring must widen the name envelopes. The width cap is raised from 0.448 m to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; this head is 560 mm wide and
needed the raise. Haft x1.4.

Drawing followed: the axe of the "Waffen" panel of the private sheet sheet-14 (human character kit, 8x crop, grid in 1/8
source pixel): a DOUBLE-bit steel head, two broad crescents whose cutting edges curve inward under a swept horn at each outer
corner, a wide bright silver rim along the outer edge and a dark dished grey face inside it, a gold strap with four cream studs
running over the middle of the head, a gold ferrule under it and a brown haft with raised ridges (the ridges are not reproduced: plain brown haft). The drawing is slightly tilted;
the head outline was traced by eye as two polygons (8x crop pixels, listed in the module) and rotated 10 degrees back so the
haft axis is vertical. The drawn scale is 6 mm per source pixel (head width about 400 mm); the build scales it up with A.fit_head
to about 9.9 mm per pixel vertically and 0.82x / 0.83x of that sideways (left / right bit). The private sheet is never read by the
build and no pixel of it is in the repo. NOT drawn at that length: the long haft, the hand bands (leather wrapping at the first
hand -30..150 mm and the second hand 166..296 mm, like the v3 axes: gripBandHigh 228 mm); the Y extents are our own (butt end
-0.112 m, tip 0.784 m). The butt is a gold ferrule with a dark steel knob as at the foot of the drawn axe (the drawing's short haft).
Edge side: both bits cut; the build +Z bit is the left drawn bit. Millimetres about the grip.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-battle-axe-v3"
YMIN, YTIP = B.extent(3.2, 1.2)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy battle axe v3 (traced style)", weapon_type="axe", race="human",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), centre_z=False, width_cap=1.0, supersedes="eldoria-weapon-toy-human-battle-axe-v2",
    supersedes_note="v3: 3.2 studs (arsenal row H10: 3.8, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"), big-head rework: head from 322 mm, 560 mm wide, haft x1.4; no clearance span applies",
    provenance=("redrawn in the owner-accepted traced toy style after the axe of the 'Waffen' panel of the private sheet "
                "sheet-14 (human character kit): the double-bit head outline (two crescents with swept horns), the gold "
                "strap, the ferrule and the colour regions were traced by eye from a zoomed crop into polygon tables "
                "(source pixels, rotated 10 degrees to straighten the drawing, converted at a fixed mm per pixel); the "
                "private sheet is never read by the build and no pixel of it is in the repo; the head is scaled up from the drawing (see "
                "supersedesNote and headFit); the long haft with its hand bands and the butt cap are not drawn at that length; the "
                "Y extents are our own, the arsenal row H10's 3.80 studs were shortened on the owner's wish"),
    frame="haft along Blender +Y (top of the head up), width along Z, thickness along X; length 3.20 studs (arsenal row H10 says 3.80; shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"; butt end -0.112 m); double-bit head, the left drawn bit on build +Z, the right drawn bit on build -Z; second hand on the plain haft band at y = 0.228 m",
    label="toy human-battle-axe v3", extra_spec={
        "arsenalLengthStuds": 3.2, **A.second_hand_spec(),
        "drawing": {"sheet": "sheet-14", "item": "axe of the Waffen panel", "followed": True},
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring",
        "arsenalNote": "arsenal row H10 gives 3.80 studs; built 3.20, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"",
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 560 mm wide and needed the raise"})

# ---- trace (8x crop pixels, origin source pixel (140, 690)), polygons clockwise from the top horn
ZOOM, TILT, PIVOT = 8.0, 10.0, (400.0, 230.0)
LEFT_POLY = [(185, 90), (255, 100), (365, 140), (350, 320), (270, 322), (215, 345), (185, 385), (150, 420), (125, 350), (120, 270),
             (135, 190), (160, 130)]
RIGHT_POLY = [(455, 140), (575, 140), (635, 125), (665, 180), (680, 260), (640, 360), (590, 430), (545, 465), (500, 430), (470, 385),
              (440, 360), (400, 350)]
STRAP = (350, 100, 470, 350)  # x0, y0, x1, y1 before rotation (centre line used)
FACE = A.DARK_IRON
GOLD = B.BRASS
TONES = [0.30, 0.38, 0.40, 0.80, 0.92, 1.0]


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


_ALL = [rot(q) for q in LEFT_POLY + RIGHT_POLY]
Y0 = min(q[1] for q in _ALL)
Y1 = max(q[1] for q in _ALL)
AX = rot(((STRAP[0] + STRAP[2]) / 2, (STRAP[1] + STRAP[3]) / 2))[0]
LEFT = poly_rows(LEFT_POLY, min(rot(q)[1] for q in LEFT_POLY), Y1 - 0.2, 18)
RIGHT = poly_rows(RIGHT_POLY, Y0, max(rot(q)[1] for q in RIGHT_POLY) - 0.2, 18)

K_MM, (SXL, SXR), HEAD_BOT = A.fit_head([LEFT, RIGHT], AX, Y0, Y1, V_TIP, (-280.0, 280.0), v0=320.0, cap=4.0)


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def u_(x):
    return (x - AX) * K_MM


def build(p):
    h = 34.0
    v_lo, v_hi = v_(Y1), V_TIP
    left = A.mm_rows(LEFT, AX, Y0, V_TIP, K_MM, sx=SXL)
    right = A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SXR)
    A.bit(p, left, -1, h, FACE, v_lo, v_hi, 7.0, tones=TONES, name="bitL", lift=0)
    A.bit(p, right, 1, h, FACE, v_lo, v_hi, 9.0, tones=TONES, name="bitR", lift=0)
    strap_top, strap_bot = v_(rot((410, STRAP[1]))[1]) - 2, v_(rot((380, STRAP[3]))[1])
    with p.part("blade"):  # the gold strap over the middle of the head, a little thicker than the bits
        # tapered strap: a wedge-shaped gap used to open between the left blade and the strap, so the strap widens upwards in steps
        steps = [(strap_bot, 520.0, 45.0), (518.0, 580.0, 51.0), (578.0, 640.0, 57.0), (638.0, 725.0, 62.0), (723.0, strap_top, 40.0)]
        for si, (s_lo, s_hi, s_w) in enumerate(steps):
            s_hi = min(s_hi, strap_top)
            if s_hi <= s_lo:
                continue
            B.box(p, -s_w, s_w, s_lo, s_hi, 36, lambda u, v, side: ramp(GOLD, B.clamp(.55 + .25 * (u / 36) - .12 * (strap_top - v) / 160 + (.08 if side > 0 else 0))),
                  f"strap{si}", bevel=8)
        for i in range(4):  # the four cream studs of the drawing
            vv = strap_top - 30 - i * (strap_top - strap_bot - 50) / 3
            K.pyramid(p, (0, vv), 9, 9, 36, 42, rgb("#B98022"), rgb("#FFF4D0"), f"stud{i}")
    with p.part("guard"):
        T.lathe(p, "ferrule", [(34, strap_bot + 2, (.4, .4, .4)), (43, strap_bot - 8, (.7, .6, .5)), (41, strap_bot - 32, (.8, .7, .6)),
                               (27, strap_bot - 44, (.5, .4, .4))],
                lambda u, v, t, k: ramp(GOLD, B.clamp(t[1] * .6 + .3 * u + .25)), flat=0.9, smooth=False, sides=10)
    prof = [(20, max(strap_bot - 40, 340), 0), (21, 320, 0)] + B.banded(22, 296, 166, 15, r_end=20) + [(20, 158, 0)] + \
        B.banded(22, 150, -30, 15, r_end=20) + [(20, -40, 0), (22, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], seed=2, thick=1.4)
    A.butt(p, V_END, 22, A.DARK_IRON, [(22, -66, .4), (28, -78, .7), (28, -96, .75), (20, -106, .55)], thick=1.3)
    A.check_second_hand(p)
    A.head_report(p, ASSET_ID, A.HARD_2H, V_END, V_TIP, CONFIG.extra_spec)
