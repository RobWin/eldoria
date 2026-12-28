"""Dwarf bearded axe, toy style (eldoria-weapon-toy-dwarf-bearded-axe-v3): third draft for row AxeDwarfBearded, 2.60 studs
(Y -0.112 / 0.616 m; v2 and the arsenal row D08: 3.70; v2 stays as it is). The old v3 spec eldoria-weapon-dwarf-bearded-axe-v3 gave
other Y extents and an envelope that no longer applies.

Drawing followed: the first axe of the Zwerge row in the "Waffen pro Rasse - Detailansicht" panel of the private sheet
weapons-race-kit (tiny, about 37 px wide; the same axe stands in the dwarf column of the top row): a double-bit head with a
gold-banded centre block, a small horned back crescent on the left and a large bearded crescent bit on the right (long lower
horn, concave inner arc), silver rim round grey faces, brown haft, a gold pommel cap. Trace frame: source pixels of a 7x
crop rotated 44 degrees upright, haft axis x = 60.5, right horn y = 31 (= the Y tip 0.616 m), drawn scale 10.6 mm per pixel.
THE BUILD SCALES THE DRAWING UP (big-head rework 2026-12-28): A.fit_head puts the head from v 320 mm to the tip (10.96 mm per pixel
vertically) and stretches the bits sideways (about 1.20x on the left, 1.13x on the right) so that the head reaches u -230 .. +230 mm
(460 mm wide); the old squeeze of the back crescent no longer applies. The drawn size would be about u -185 .. +196 mm (381 mm). No
clearance span applies; the built numbers are reported in the spec as headFit and the wiring must widen the name envelopes.
The width cap is raised from 0.448 m to 1.0 m on the owner's chat wish "da muss die Schneideklinge deutlich größer werden": this head is 460 mm wide and would exceed the old cap.
Two-handed haft: first hand -30..150 mm, second hand 166..296 mm (v3 gripBandHigh 228 mm).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-bearded-axe-v3"
V_END, V_TIP = -112.0, 616.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy bearded axe v3 (traced style)", weapon_type="axe", race="dwarf",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.112, 0.616), v3_spec="eldoria-weapon-dwarf-bearded-axe-v3", replaces_row="AxeDwarfBearded",
    provenance=A.provenance_v3("the first axe of the Zwerge row in the 'Waffen pro Rasse' detail panel of the sheet weapons-race-kit "
                               "(drawn double-bit)"),
    centre_z=False, width_cap=1.0, supersedes="eldoria-weapon-toy-dwarf-bearded-axe-v2",
    supersedes_note="v3: 2.6 studs (v2: 3.7), big-head rework: head from 320 mm and 460 mm wide, haft x1.4; no clearance span applies",
    frame="haft along Blender +Y (right horn up), width along Z, thickness along X; bearded bit (cutting edge) on build -Z (right in the front view), back crescent on +Z; two-handed: second hand on the plain haft band at y = 0.228 m",
    label="toy dwarf-bearded-axe v3", extra_spec={
        **A.second_hand_spec(),
        "drawing": {"sheet": "weapons-race-kit", "item": "Zwerge row, first axe", "followed": True,
                    "neededExtentMm": {"u": [-185, 196], "widthMm": 381, "note": "at the drawn scale"},
                    "deviation": "scaled up for the big head: 10.96 mm per pixel vertically, bits stretched sideways about 1.20x (left) and 1.13x (right) to u -230..230 mm; no squeeze"},
        "widthCapNote": "width_cap raised from 0.448 m to 1.0 m on the owner's chat wish \"da muss die Schneideklinge deutlich größer werden\"; this head is 460 mm wide and needed the raise",
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

AX, Y0, Y1 = 60.5, 31.0, 58.0
LEFT = [(35, 43.5, 57), (40, 43, 57), (44, 43.5, 57), (47, 44.5, 54), (50, 46, 51.5), (53, 47.5, 50.5), (57, 49.5, 51)]
RIGHT = [(31, 72, 74), (33, 68, 77), (35, 64, 78.5), (42, 64, 79), (47, 64, 78.5), (51, 70, 77), (55, 72, 75.5), (58, 72.5, 73.5)]
FACE = [(0.0, "#24222B"), (0.3, "#4A4856"), (0.55, "#757380"), (0.8, "#A9A7B6"), (1.0, "#F0EFF6")]
TONES = [0.30, 0.42, 0.46, 0.85, 0.94, 1.0]
WOOD = [(0.0, "#2A140A"), (0.3, "#5A3220"), (0.55, "#8A5636"), (0.8, "#B07A4E"), (1.0, "#D8A878")]
GOLD = [(0.0, "#4A2A08"), (0.25, "#8E5A14"), (0.5, "#CC922C"), (0.75, "#EEC25A"), (1.0, "#FFF0B0")]

K_MM, (SXL, SXR), HEAD_BOT = A.fit_head([LEFT, RIGHT], AX, Y0, Y1, V_TIP, (-290.0, 290.0), v0=320.0, cap=4.0)
SXC = (SXL + SXR) / 2


def u_(x):
    return (x - AX) * K_MM * SXC


def v_(y):
    return V_TIP - (y - Y0) * K_MM


def build(p):
    A.bit(p, A.mm_rows(LEFT, AX, Y0, V_TIP, K_MM, sx=SXL), -1, 50, FACE, HEAD_BOT, V_TIP, 5.0, tones=TONES, name="bitL")
    A.bit(p, A.mm_rows(RIGHT, AX, Y0, V_TIP, K_MM, sx=SXR), 1, 50, FACE, HEAD_BOT, V_TIP, 6.0, tones=TONES, name="bitR", lift=0)
    with p.part("guard"):  # gold-banded centre block with a dark inset plate
        B.box(p, u_(56), u_(65), v_(46), v_(33), 48, lambda u, v, side: ramp(GOLD, B.clamp(.55 + .3 * u / 48 - .2 * (900 - v) / 140 + (.08 if side > 0 else 0))),
              "block", bevel=8)
        B.box(p, -24, 24, v_(43), v_(36.5), 49.5, lambda u, v, side: ramp(A.DARK_IRON, B.clamp(.4 + .2 * u / 20)), "inset", bevel=4)
        A.collar(p, v_(49.5), 36, 30, GOLD, name="flare", tone=0.55)
    prof = [(21, v_(40), 0), (22, 310, 0)] + B.banded(23, 296, 166, 15, r_end=21) + [(21, 158, 0)] + \
        B.banded(23, 150, -30, 15, r_end=21) + [(21, -40, 0), (24, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], wood=WOOD, seed=1, thick=1.4)
    A.butt(p, V_END, 23, GOLD, [(22, -60, .4), (30, -72, .75), (31, -90, .8), (22, -104, .55)], thick=1.3)
    A.check_second_hand(p)
    A.head_report(p, ASSET_ID, A.HARD_2H, V_END, V_TIP, CONFIG.extra_spec)
