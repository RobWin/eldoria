"""Dwarf great bearded axe, toy style (eldoria-weapon-toy-dwarf-great-bearded-axe-v2): arsenal row D10 (docs/WEAPON-ARSENAL.md:
oversized head, long haft; 4.30 studs; Y extents -0.112 / 1.092 m).

Drawing followed: the SECOND axe of the Zwerge row of the "Waffen pro Rasse - Detailansicht" panel of the private sheet
weapons-race-kit: a single-bit hammer-axe. A square grey poll slab on the left with a bright rim, a square centre block in a
gold-and-grey frame with a gold inlay plate, ONE broad bit on the right (flat top edge running up to a top horn, a rounded
outer edge, a long concave under-arc ending in a bottom horn), a small gold lug under the block, a plain brown haft and a
gold pommel cap. The drawing is tilted about 36 degrees; it was straightened (rotated) before tracing. Trace frame: source
pixels of the straightened 12x crop (grid in 10 px), haft axis x = 40.4, top of the block y = 18.75 (= the Y tip 1.092 m),
7.0 mm per pixel. The haft is much longer and thinner than drawn (two-handed arsenal length, second hand band 166..296 mm,
v3-style gripBandHigh 228 mm); wooden haft wrapped at the first hand (-30..150 mm) and at the second hand. Edge on build -Z
(right in the front view), poll slab on +Z. Millimetres about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-great-bearded-axe-v3"
YMIN, YTIP = B.extent(3.0, 1.1)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy great bearded axe v3 (traced style)", weapon_type="axe", race="dwarf",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), centre_z=False, supersedes="eldoria-weapon-toy-dwarf-great-bearded-axe-v2",
    supersedes_note="v3: 3.0 studs, head starts at 1.4 studs and fills the two-handed clearance span, haft x1.4",
    provenance=("redrawn in the owner-accepted traced toy style after the second axe of the Zwerge row of the 'Waffen pro Rasse "
                "- Detailansicht' panel of the owner's private sheet weapons-race-kit; the bit outline, the poll slab and the "
                "centre block were traced by eye from a zoomed, straightened crop into numeric tables (source pixels, "
                "converted at a fixed mm per pixel), the private sheet is never read by the build and no pixel of it is in "
                "the repo; the long haft with its hand bands, the pommel cap and the Y extents follow the arsenal row, they "
                "are not drawn on the sheet at that length"),
    frame="haft along Blender +Y (block up), width along Z, thickness along X; length 3.00 studs of arsenal row D10 (butt end -0.112 m like the two-handed v3 axes); single bit: cutting edge on build -Z (right in the front view), poll slab on +Z; second hand on the plain haft band at y = 0.228 m",
    label="toy dwarf-great-bearded-axe v3", extra_spec={
        "arsenalLengthStuds": 3.0, **A.second_hand_spec(),
        "drawing": {"sheet": "weapons-race-kit", "item": "second axe of the Zwerge row, Detailansicht panel", "followed": True},
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

# ---- trace tables (source pixels of the straightened crop, see the docstring)
AX, Y0, Y1 = 40.4, 18.75, 48.3
RIGHT = [(19.6, 55, 58.4), (20.8, 48, 59.2), (23, 46, 60.2), (27.5, 46, 60.8), (35, 46, 61.3), (37, 46, 61), (39.2, 50, 59.8),
         (42.5, 52.5, 58.7), (46, 55, 57.6), (48.3, 56.2, 57.2)]
POLL = (26.3, 35.4, 22.0, 39.2)  # x0, x1, y0, y1 of the grey poll slab
BLK = (35.4, 45.8, 18.75, 36.7)  # centre block
DW_IRON = [(0.0, "#2A2C34"), (0.25, "#5A5D68"), (0.5, "#9A9CA8"), (0.75, "#D2D0DC"), (1.0, "#F6F2FC")]
TONES = [0.2, 0.32, 0.38, 0.8, 0.94, 1.0]
FRAME = [(0.0, "#2A2C32"), (0.4, "#585C66"), (0.7, "#8E909A"), (1.0, "#D8D6E0")]

K_MM, (SX,), HEAD_BOT = A.fit_head([RIGHT + [(Y0, POLL[0], POLL[1]), (Y0, BLK[0], BLK[1])]], AX, Y0, Y1, V_TIP, A.FIT_2H)


def u_(x):
    return (x - AX) * K_MM * SX


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def build(p):
    right = A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SX)
    A.bit(p, right, 1, 30.0, DW_IRON, HEAD_BOT, V_TIP, 6.0, tones=TONES, name="bitR")
    with p.part("blade"):
        x0, x1, y0, y1 = POLL
        B.box(p, u_(x0), u_(x1), v_(y1), v_(y0), 36, lambda u, v, side: ramp(DW_IRON, B.clamp(.42 + .25 * (u + 99) / 64 - .12 * (1092 - v) / 140 + (.08 if side > 0 else 0))),
              "poll", bevel=6)
        x0, x1, y0, y1 = BLK
        B.box(p, u_(x0), u_(x1), v_(y1), v_(y0), 40, lambda u, v, side: ramp(FRAME, B.clamp(.55 + .3 * (u / 38) - .15 * (1092 - v) / 120 + (.08 if side > 0 else 0))),
              "block", bevel=5)
        B.box(p, u_(37.0), u_(44.2), v_(33.6), v_(20.6), 43, lambda u, v, side: ramp(B.BRASS, B.clamp(.62 + .2 * (u / 25) - .1 * (1092 - v) / 90 + (.06 if side > 0 else 0))),
              "inlay", bevel=3)
    A.collar(p, v_(42.5), 36, v_(39.2) - v_(42.5) + 2, B.BRASS, name="lug", tone=0.55)
    prof = [(22, v_(30), 0), (22, 320, 0)] + B.banded(23, 296, 166, 15, r_end=21) + [(21, 158, 0)] + \
        B.banded(23, 150, -30, 15, r_end=21) + [(21, -40, 0), (24, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], seed=6, thick=1.4)
    A.butt(p, V_END, 22, B.BRASS, [(22, -60, .4), (30, -72, .7), (30, -90, .75), (22, -104, .55)], thick=1.3)
    A.check_second_hand(p)
    A.head_report(p, ASSET_ID, A.HARD_2H, V_END, V_TIP)
