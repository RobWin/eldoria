"""Orc war axe, toy style (eldoria-weapon-toy-orc-war-axe-v3): third draft for row AxeOrcWar, 3.50 studs (Y -0.112 / 0.868 m; v2 and the
arsenal row O09: 3.90; v2 stays as it is). Big-head rework: the head is scaled up and starts at v 320 mm; no clearance span applies,
the numbers are reported in the spec as headFit and the wiring must widen the name envelopes. The width cap is raised from 0.448 m
to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden"; this head is 660 mm wide and needed the raise.

Drawing followed: the left axe of the "Ausruestung (Beispiele)" panel of the private sheet sheet-16 (orc character kit): a
double-bit axe whose two bits are crescents (left one with two long swept horns, right one squarer with a short top corner),
dark dished faces inside a bright rim, a dark centre block with a gold emblem and four gold studs, a round gold knob on top and a
gold flare under it, a brown haft with leather ties, a gold pommel cap. Trace frame: source pixels of a 6x crop (grid in 10 px),
haft axis x = 60.5, top horn y = 24 (= the Y tip 0.868 m), drawn scale 5.95 mm per pixel. The build scales it up with A.fit_head to
10.54 mm per pixel vertically and 0.98x (left) / 1.02x (right) of that sideways; the head reaches the module limit of u -330 .. +330 mm.
The haft is much longer than drawn (two-handed, second hand band 166..296 mm, v3 gripBandHigh 228 mm); wooden haft wrapped at the
first hand (-30..150 mm) and the second hand. Millimetres about the grip.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-war-axe-v3"
V_END, V_TIP = -112.0, 868.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy war axe v3 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.112, 0.868), v3_spec="eldoria-weapon-orc-war-axe-v3", replaces_row="AxeOrcWar",
    provenance=A.provenance_v3("the left axe of the 'Ausruestung (Beispiele)' panel of the sheet sheet-16 (orc character kit)"),
    centre_z=False, width_cap=1.0, supersedes="eldoria-weapon-toy-orc-war-axe-v2",
    supersedes_note="v3: 3.5 studs (v2: 3.9), big-head rework: head from 320 mm, 660 mm wide, haft x1.4; no clearance span applies",
    frame="haft along Blender +Y (top horn up), width along Z, thickness along X; double-bit head, the sharper long-horned bit on build +Z, the squarer bit (the cutting edge of the right-hand view) on build -Z; two-handed: second hand on the plain haft band at y = 0.228 m",
    label="toy orc-war-axe v3", extra_spec={
        **A.second_hand_spec(),
        "drawing": {"sheet": "sheet-16", "item": "left axe of the Ausruestung panel", "followed": True},
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring",
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 660 mm wide and needed the raise"})

# ---- trace tables (source pixels of the crop, see the docstring): rows (y, x_a, x_b); left bit x_a = outer edge, right bit x_a = inner arc
AX, Y0, Y1 = 60.5, 24.0, 76.0
LEFT = [(24, 39, 42), (27, 36, 42.2), (30, 33.5, 42.5), (32.5, 32, 42.5), (34, 31, 47), (35.5, 30.5, 52), (36.5, 30, 56), (45, 28.5, 56), (54, 29, 53), (58, 29.5, 48),
        (62, 30.5, 45), (66, 32.5, 43.5), (70, 35.5, 42.5), (74, 38.5, 42), (76, 40, 42.5)]
RIGHT = [(30.5, 88, 91), (33, 80, 91), (35, 71, 91.2), (36, 65, 91.2), (50, 65, 91.2), (53, 65, 91), (57, 72, 90), (62, 78.5, 88.5),
         (67, 81, 86.5), (71, 81.5, 84.5), (74, 81, 83)]
ORC_FACE = [(0.0, "#1C1819"), (0.3, "#403A3B"), (0.55, "#645D5E"), (0.8, "#9A9294"), (1.0, "#E4DEDE")]
WOOD = [(0.0, "#2A140A"), (0.3, "#5A3220"), (0.55, "#8A5636"), (0.8, "#B07A4E"), (1.0, "#D8A878")]
BLOCK = [(0.0, "#161213"), (0.35, "#322A2C"), (0.6, "#4E4446"), (0.85, "#76696B"), (1.0, "#A89C9C")]
GOLD = B.BRASS
TONES = [0.30, 0.42, 0.46, 0.85, 0.94, 1.0]

K_MM, (SXL, SXR), HEAD_BOT = A.fit_head([LEFT, RIGHT], AX, Y0, Y1, V_TIP, (-330.0, 330.0), v0=320.0, cap=4.0)
SXC = (SXL + SXR) / 2


def u_(x):
    return (x - AX) * K_MM * SXC


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def build(p):
    h = 40.0
    left = A.mm_rows(LEFT, AX, Y0, V_TIP, K_MM, sx=SXL)
    right = A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SXR)
    A.bit(p, left, -1, h, ORC_FACE, HEAD_BOT, V_TIP, 7.0, tones=TONES, name="bitL", lift=0)
    A.bit(p, right, 1, h, ORC_FACE, HEAD_BOT, V_TIP, 9.0, tones=TONES, name="bitR")
    with p.part("blade"):  # centre block: dark iron, a little thicker than the bits
        B.box(p, u_(55), u_(66), v_(55), v_(34), 48, lambda u, v, side: ramp(BLOCK, B.clamp(.5 + .25 * (u / 33) - .25 * (920 - v) / 130 + (.08 if side > 0 else 0))),
              "block", bevel=7)
        for x, y in ((45, 41), (75.5, 42)):  # gold studs on the bit faces
            K.pyramid(p, (u_(x), v_(y)), 15, 12, 15.0, 23.0, rgb("#7A4A12"), rgb("#E4B848"), f"stud{x}")
        for dx in (-1, 1):  # gold studs flanking the emblem on the block
            K.pyramid(p, (dx * 17, v_(43)), 6, 6, 38, 42, rgb("#7A4A12"), rgb("#E4B848"), f"bstud{dx}")
        K.pyramid(p, (0, v_(41)), 14, 18, 38, 45, rgb("#B98022"), rgb("#FBEBA0"), "emblem")
    with p.part("guard"):
        T.lathe(p, "knob", [(14, v_(34) - 2, (.4, .4, .4)), (28, v_(32), (.7, .6, .5)), (30, v_(30), (.8, .7, .6)),
                            (21, v_(27.4), (.9, .8, .7)), (4, v_(26.5), (1, .9, .8))],
                lambda u, v, t, k: ramp(GOLD, B.clamp(t[1] * .6 + .3 * u + .25)), flat=0.9, smooth=True, sides=10)
        T.lathe(p, "flare", [(31, v_(50), (.4, .4, .4)), (39, v_(53), (.7, .6, .5)), (27, v_(56.5), (.6, .5, .5)), (29, v_(58), (.4, .4, .4))],
                lambda u, v, t, k: ramp(GOLD, B.clamp(t[1] * .5 + .3 * u + .15)), flat=0.9, smooth=False, sides=10)
    for y in (326, 346, 366):  # leather ties of the drawing, below the head (v in mm)
        A.collar(p, y, 34, 12, B.LEATHER, name=f"tie{y}", tone=0.45, sides=10)
    prof = [(22, v_(55), 0), (23, 310, 0)] + B.banded(24, 296, 166, 16, r_end=22) + [(22, 158, 0)] + \
        B.banded(24, 150, -30, 16, r_end=22) + [(22, -40, 0), (25, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], wood=WOOD, wrap=B.LEATHER, seed=3, thick=1.4)
    A.butt(p, V_END, 25, GOLD, [(24, -60, .4), (31, -74, .75), (32, -92, .8), (24, -106, .55)], sides=10, thick=1.3)
    A.check_second_hand(p)
    A.head_report(p, ASSET_ID, A.HARD_2H, V_END, V_TIP, CONFIG.extra_spec)
