"""Human toy spear (eldoria-weapon-toy-human-spear-v2), traced after the "Speer" panel of the owner's weapons-rarity-kit sheet
(first, plain steel spear, rotated upright in a crop). Replaces row SpearHuman.

Drawing (crop rotated upright, tip row 150, butt row 1030, axis column 552, all tables below in those pixels): a pale-steel
kite head (widest at row 410, a centre ridge, left face light, right face grey), a gold crossed-ring collar, a plain warm
orange-brown haft and a gold ball butt. The drawing has no wrapped grip, so none is modelled; the original tassel and
side blades of the first version are gone. Parts: blade = head, guard = collar, grip = haft, pommel = ball.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
import traced_lib as T  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-spear-v2"
CONFIG = S.config(ASSET_ID, "Human toy spear v2 (traced, rarity-sheet spear)", "human", "SpearHuman", "toy human-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; steel kite head, gold crossed-ring collar, plain haft, gold ball butt; bbox centred in X and Z",
                  provenance=S.traced_provenance("weapons-rarity-kit sheet, panel Speer, first spear"))

TR = S.Trace(tip_y=150, butt_y=1030, axis_x=552)
TH = S.Trace(tip_y=150, butt_y=1030, axis_x=558)  # the drawn head leans 6 px right of the haft axis; widest row kept symmetric for the gate
STEEL = [(0.0, "#2E3640"), (0.3, "#7C8794"), (0.6, "#B4BDC8"), (0.85, "#C4CCD6"), (1.0, "#E6EAF0")]
HAFT = [(0.0, "#4A2410"), (0.3, "#8A4C22"), (0.6, "#B8743A"), (0.85, "#D08C50"), (1.0, "#E4A468")]
# head rows (y, xl, xr, half thickness mm), bottom to top
STATIONS = [TH.st(*r) for r in [(472, 519, 584, 10), (440, 505, 610, 12), (410, 495, 621, 12), (340, 507, 607, 11),
                                 (270, 521, 588, 10), (205, 536, 569, 8), (170, 545, 560, 5)]]
COLS = [(0.0, .12), (0.25, .65), (0.5, 1.0), (0.75, .65), (1.0, .12)]
TONES = [0.62, 0.78, 0.66, 0.30, 0.20]  # left face light, right face grey
COLLAR = [(28, 530, .4), (50, 524, .7), (60, 512, 1.0), (62, 502, .9), (56, 492, .8), (38, 484, .6), (30, 480, .4)]
BUTT = [(20, 962, .5), (30, 970, .8), (34, 990, .95), (30, 1014, .8), (16, 1026, .55), (6, 1029, .4)]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, STEEL, STATIONS[0][0], S.V_TIP, seed=4.0, grad=0.08, noise=0.03)
    with p.part("guard"):
        S.metal_lathe(p, "collar", TR.prof(COLLAR), T.GOLD, sides=14)
    with p.part("grip"):
        S.shaft(p, HAFT, r=TR.r(25), top=TR.v(528), plain=True, bottom=TR.v(985), sides=14)
    with p.part("pommel"):
        S.ferrule(p, T.GOLD, TR.prof(BUTT)[:-1], sides=14)
