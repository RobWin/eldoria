"""Orc skull axe, toy style (eldoria-weapon-toy-orc-skull-axe-v3): arsenal row O10 (docs/WEAPON-ARSENAL.md: skull axe, head with a skull
relief; the arsenal gives 3.70 studs). Built 3.20 studs (Y -0.112 / 0.784 m), shortened on the owner's wish "Die Äxte sehen noch zu lang aus". Big-head rework: the head is
scaled up and starts at v 190 mm; no clearance span applies, the numbers are reported in the spec as headFit and the wiring must
widen the name envelopes. The width cap is raised from 0.448 m to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; this head is 660 mm wide and needed the raise.

Drawing followed: the RIGHT axe of the "Ausruestung (Beispiele)" panel of the private sheet sheet-16 (orc character kit): a
double-bit axe whose two bits are broad crescents (the left one with two short swept horns, the right one taller with a long
top horn and a long bottom horn), dark dished faces inside a bronze rim with two small gold dashes, a dark centre block in a
gold frame with a round gold emblem, a short gold-bronze spike on top, a plain brown haft and a round dark-bronze pommel.
Trace frame: source pixels of a 12x crop (grid in 10 px), haft axis x = 37.0, spike tip y = 19.2 (= the Y tip 0.784 m),
drawn scale 4.8 mm per pixel. The build scales it up with A.fit_head to 14.49 mm per pixel vertically and 0.79x (left) / 0.77x (right)
of that sideways; the head reaches the module limit of u -330 .. +330 mm. The drawing carries no skull: the arsenal name stays, the
relief of the older candidate is dropped in favour of the drawing. One-handed (hands: predicted): the haft below the head is wrapped
at the grip (-30..160 mm). Millimetres about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-skull-axe-v3"
YMIN, YTIP = B.extent(3.2, 1.2)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy skull axe v3 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), centre_z=False, width_cap=1.0, supersedes="eldoria-weapon-toy-orc-skull-axe-v2",
    supersedes_note="v3: 3.2 studs (arsenal row O10: 3.7, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"), big-head rework: head from 190 mm, 660 mm wide, haft x1.4; no clearance span applies",
    provenance=("redrawn in the owner-accepted traced toy style after the right axe of the 'Ausruestung (Beispiele)' panel "
                "of the owner's private sheet sheet-16 (orc character kit); the head outline (both bits, horns, concave "
                "inner arcs), the centre block, the spike and the colour regions were traced by eye from a zoomed crop into "
                "numeric tables (source pixels, converted at a fixed mm per pixel), the private sheet is never read by the "
                "build and no pixel of it is in the repo; the head is scaled up from the drawing (see supersedesNote and headFit); the "
                "haft length and its wrap are not drawn on the sheet at that length; the Y extents are our own, the arsenal row "
                "O10's 3.70 studs were shortened on the owner's wish"),
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; length 3.20 studs (arsenal row O10 says 3.70; shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"; butt end -0.112 m); double-bit head, the taller long-horned bit on build -Z (cutting edge of the right-hand view), the shorter bit on +Z",
    label="toy orc-skull-axe v3", extra_spec={
        "arsenalLengthStuds": 3.2, **A.hands_note(1),
        "drawing": {"sheet": "sheet-16", "item": "right axe of the Ausruestung panel", "followed": True,
                    "deviation": "the drawing has no skull; none is modelled"},
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring",
        "arsenalNote": "arsenal row O10 gives 3.70 studs; built 3.20, shortened on the owner's wish \"Die Äxte sehen noch zu lang aus\"",
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 660 mm wide and needed the raise"})

# ---- trace tables (source pixels of the crop, see the docstring): rows (y, x_a, x_b); left bit x_a = outer edge, right bit x_a = inner arc
AX, Y0, Y1 = 37.0, 19.2, 60.2
LEFT = [(25.8, 18.3, 20.2), (27, 16.8, 20.5), (28.5, 14.8, 20.8), (29.8, 13.2, 21), (30.3, 13, 31), (33.3, 10.9, 31), (36, 9.2, 31),
        (39, 8.3, 31), (45, 8.3, 31), (46.3, 8.4, 26), (48, 8.6, 22.5), (50, 9, 21), (54, 10.8, 20.5), (58.3, 16.7, 20), (58.8, 19.6, 20.6)]
RIGHT = [(20.4, 55, 56), (22, 54.5, 57.2), (25, 53.5, 60), (27.5, 52.5, 62.3), (30, 52.5, 64), (30.4, 43, 64.2), (33, 43, 65.3),
         (36.7, 43, 66.3), (43.3, 43, 66.7), (45.4, 45, 66.3), (47.5, 50, 65.6), (50, 52.5, 65), (51.7, 54, 64), (55, 55, 62),
         (56.7, 55.4, 60.5), (59, 56, 58.3), (60.2, 56.4, 57.3)]
ORC_BIT = [(0.0, "#1A1514"), (0.3, "#3E3532"), (0.55, "#6A5A52"), (0.8, "#B58A62"), (1.0, "#F0DCC8")]
BRONZE = [(0.0, "#1C120A"), (0.3, "#4A2E1A"), (0.6, "#7A5232"), (0.85, "#A87A4A"), (1.0, "#D8B080")]
WOOD = [(0.0, "#2A140A"), (0.3, "#5A3220"), (0.55, "#8A5636"), (0.8, "#B07A4E"), (1.0, "#D8A878")]
BLOCK = [(0.0, "#161213"), (0.35, "#322A2C"), (0.6, "#4E4446"), (0.85, "#76696B"), (1.0, "#A89C9C")]
GOLD = B.BRASS
TONES = [0.30, 0.42, 0.46, 0.85, 0.94, 1.0]

K_MM, (SXL, SXR), HEAD_BOT = A.fit_head([LEFT, RIGHT], AX, Y0, Y1, V_TIP, (-330.0, 330.0), v0=190.0, cap=4.0)
SXC = (SXL + SXR) / 2


def u_(x):
    return (x - AX) * K_MM * SXC


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def build(p):
    h = 40.0
    left = A.mm_rows(LEFT, AX, Y0, V_TIP, K_MM, sx=SXL)
    right = A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SXR)
    A.bit(p, left, -1, h, ORC_BIT, 190, V_TIP, 7.0, tones=TONES, name="bitL", lift=0)
    A.bit(p, right, 1, h, ORC_BIT, 190, V_TIP, 9.0, tones=TONES, name="bitR")
    with p.part("blade"):  # centre block: dark iron in a gold frame, round gold emblem, two gold dashes on the bit faces
        B.box(p, u_(31), u_(43), v_(49.2), v_(30), 46, lambda u, v, side: ramp(BLOCK, B.clamp(.5 + .25 * (u / 29) - .25 * (870 - v) / 100 + (.08 if side > 0 else 0))),
              "block", bevel=5)
        B.box(p, u_(31), u_(43), v_(49.2), v_(47.4), 47.5, lambda u, v, side: ramp(GOLD, B.clamp(.55 + .2 * (u / 29))), "frame", bevel=2)
        for x in (24, 50):
            K.pyramid(p, (u_(x), v_(38)), 12, 5, 8.0, 12.5, rgb("#7A4A12"), rgb("#E4B848"), f"dash{x}")
        K.pyramid(p, (0, v_(38.3)), 19, 19, 46, 53, rgb("#B98022"), rgb("#FBEBA0"), "emblem")
    with p.part("guard"):
        T.lathe(p, "spike", [(25, v_(30) - 2, (.4, .4, .4)), (22, v_(26), (.6, .5, .5)), (13, v_(22), (.8, .7, .6)), (1.5, V_TIP, (1, .9, .8))],
                lambda u, v, t, k: ramp(GOLD, B.clamp(t[1] * .6 + .3 * u + .2)), flat=0.88, smooth=False, sides=8)
    A.collar(p, v_(49.2) - 14, 30, 12, GOLD, name="lug", tone=0.5)
    prof = [(19, max(v_(49.2) - 10, 340), 0), (20, 320, 0), (19, 170, 0)] + B.banded(22, 160, -30, 16, r_end=19) + \
        [(19, -40, 0), (23, -66, 0)]
    A.haft(p, prof, [(-30, 160)], wood=WOOD, seed=7, thick=1.4)
    A.butt(p, V_END, 22, BRONZE, [(21, -60, .4), (30, -74, .7), (31, -90, .75), (22, -104, .55)], sides=10, thick=1.3)
    A.head_report(p, ASSET_ID, A.HARD_1H, V_END, V_TIP, CONFIG.extra_spec)
