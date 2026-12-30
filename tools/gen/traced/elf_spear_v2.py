"""Elf toy spear (eldoria-weapon-toy-elf-spear-v2), traced after the elf spear drawn on the owner's weapons-race-kit sheet
(small drawing, upright crop). Replaces row SpearElf.

Drawing (crop, tip row 70, butt row 1010, haft axis column 362, all tables below in those pixels): a slim arrow-shaped head,
white at the tip and green at the centre, with two gold-edged barbs at the base, a gold knob collar with a red-orange
centre, a slim haft that is pale ivory on the left and orange on the right with one gold band, and a shield-shaped ivory
butt cap with a gold rim. No wrapped grip is drawn, so none is modelled. Parts: blade = head, guard = knob, grip = haft +
band, pommel = butt cap.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _spear as S  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-spear-v2"
CONFIG = S.config(ASSET_ID, "Elven toy spear v2 (traced, race-sheet spear)", "elf", "SpearElf", "toy elf-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; slim green-white arrow head with gold barbs, gold knob, ivory-orange haft with a gold band, ivory shield butt; bbox centred in X and Z",
                  provenance=S.traced_provenance("weapons-race-kit sheet, elf column, spear"))

TR = S.Trace(tip_y=70, butt_y=1010, axis_x=362)
TH = S.Trace(tip_y=70, butt_y=1010, axis_x=374)  # head drawn 12 px right of the haft; widest row kept symmetric for the gate
LEAFSTEEL = [(0.0, "#2E5A44"), (0.3, "#6AA882"), (0.6, "#B4DCC0"), (0.85, "#DCEEE0"), (1.0, "#F2FAF4")]
HAFT = [(0.0, "#7A4420"), (0.3, "#B8743A"), (0.6, "#E0A468"), (0.85, "#EAD2A4"), (1.0, "#F4E8C8")]
IVORY = [(0.0, "#6A5C44"), (0.3, "#A89874"), (0.6, "#D8CCA8"), (0.85, "#EEE6CC"), (1.0, "#FBF6E6")]
GOLDC = rgb("#E0A828")
# head rows (y, xl, xr, half thickness mm), bottom to top; rows 318 and 296 are the barbs
STATIONS = [TH.st(*r) for r in [(350, 349, 399, 7), (322, 314, 434, 8), (298, 312, 436, 8), (262, 333, 415, 8),
                                 (200, 346, 402, 7), (130, 359, 389, 5), (92, 366, 381, 3)]]
COLS = [(0.0, .12), (0.25, .65), (0.5, 1.0), (0.75, .65), (1.0, .12)]
TONES = [0.80, 0.88, 0.70, 0.36, 0.28]


def patch(ci, f, v, u, si, col):
    return mix(col, GOLDC, 0.75) if si in (1, 2) and ci in (0, 4) else col


KNOB = [(22, 460, .5), (38, 454, .85), (46, 432, 1.0), (44, 408, .9), (33, 390, .65), (20, 382, .5)]
NECK = [(11, 394, .5), (13, 380, .6), (13, 352, .7), (9, 340, .6)]  # slim steel stem between head and knob
BAND = [(28, 656, .5), (31, 650, 1.0), (31, 632, 1.0), (28, 626, .5)]
BUTT = [(26, 908, .5), (36, 916, .85), (37, 950, .9), (30, 985, .8), (14, 1004, .55), (5, 1008, .4)]


def build(p):
    with p.part("blade"):
        from _blade4 import painter, blade  # noqa: F401  (patch needs the painter directly)
        paint = painter(LEAFSTEEL, TONES, STATIONS[0][0], S.V_TIP, grad=0.08, noise=0.03, seed=5.0, patch=patch)
        blade(p, STATIONS, COLS, paint, (0, S.V_TIP, T.ramp(LEAFSTEEL, 1.0)), name="blade")
    with p.part("guard"):
        S.metal_lathe(p, "neck", TR.prof(NECK), LEAFSTEEL, sides=12)
        S.metal_lathe(p, "knob", TR.prof(KNOB), T.GOLD, sides=14)
    with p.part("grip"):
        S.shaft(p, HAFT, r=TR.r(26), top=TR.v(446), plain=True, bottom=TR.v(920), sides=14)
        S.metal_lathe(p, "band", TR.prof(BAND), T.GOLD, sides=14)
    with p.part("pommel"):
        S.ferrule(p, IVORY, TR.prof(BUTT)[:-1], sides=14)
