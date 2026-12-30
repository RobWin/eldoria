"""Dwarf toy spear (eldoria-weapon-toy-dwarf-spear-v2), traced after the dwarf spear drawn on the owner's weapons-race-kit
sheet (small drawing, crop rotated upright by 8 degrees). Replaces row SpearDwarf.

Drawing (crop rotated upright, tip row 172, butt row 1095, axis column 556, all tables below in those pixels): a half-kite
steel head with a nearly straight right edge and a long curved left edge, a flat gold flange ring, a short gold-ivory socket,
a plain warm brown haft and a gold ball butt. No wrapped grip and no langets are drawn, so none are modelled.
Parts: blade = head, guard = flange + socket, grip = haft, pommel = ball.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _spear as S  # noqa: E402
import traced_lib as T  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-spear-v2"
CONFIG = S.config(ASSET_ID, "Dwarf toy spear v2 (traced, race-sheet spear)", "dwarf", "SpearDwarf", "toy dwarf-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; half-kite steel head, gold flange and socket, plain haft, gold ball butt; bbox centred in X and Z",
                  provenance=S.traced_provenance("weapons-race-kit sheet, dwarf column, spear"))

TR = S.Trace(tip_y=172, butt_y=1095, axis_x=556)
TH = S.Trace(tip_y=172, butt_y=1095, axis_x=549)  # head drawn leaning left of the haft; widest row kept symmetric for the gate
STEEL = [(0.0, "#2A2F3A"), (0.3, "#6E7684"), (0.6, "#A6AEBB"), (0.85, "#C8CEDA"), (1.0, "#E4E8EE")]
HAFT = [(0.0, "#4A2410"), (0.3, "#8A4C22"), (0.6, "#B8743A"), (0.85, "#D08C50"), (1.0, "#E4A468")]
STATIONS = [TH.st(*r) for r in [(484, 486, 612, 11), (440, 492, 610, 12), (380, 502, 600, 11), (300, 524, 592, 10),
                                 (240, 538, 584, 8), (200, 551, 574, 5)]]
COLS = [(0.0, .12), (0.25, .65), (0.5, 1.0), (0.75, .65), (1.0, .12)]
TONES = [0.70, 0.82, 0.62, 0.30, 0.18]  # left facets light, right face dark grey
FLANGE = [(40, 508, .45), (56, 504, .8), (66, 497, 1.0), (64, 484, .85), (46, 476, .55), (36, 474, .4)]
SOCKET = [(26, 596, .5), (31, 588, .8), (31, 516, .9), (27, 508, .6)]
BUTT = [(18, 1034, .5), (30, 1042, .8), (36, 1062, .95), (31, 1085, .8), (16, 1093, .55)]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, STEEL, STATIONS[0][0], S.V_TIP, seed=3.0, grad=0.08, noise=0.03)
    with p.part("guard"):
        S.metal_lathe(p, "flange", TR.prof(FLANGE), T.GOLD, sides=14)
        S.metal_lathe(p, "socket", TR.prof(SOCKET), T.GOLD, sides=14)
    with p.part("grip"):
        S.shaft(p, HAFT, r=TR.r(25), top=TR.v(580), plain=True, bottom=TR.v(1050), sides=14)
    with p.part("pommel"):
        S.ferrule(p, T.GOLD, TR.prof(BUTT)[:-1], sides=14)
