"""Dwarf toy spear (eldoria-weapon-toy-dwarf-spear-v2): ORIGINAL design, replaces row SpearDwarf. A broad kite-shaped head of
dark forged steel with a raised centre ridge on a thick iron socket with two brass bands, two long iron langets (straps)
down the dark haft, a leather-wrapped hand grip and a heavy brass butt cap. Parts: blade = head, guard = socket + bands +
langets, grip = haft, pommel = butt cap. Millimetres about the grip origin; Y extents from the WeaponDefs row.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-spear-v2"
CONFIG = S.config(ASSET_ID, "Dwarf toy spear v2 (traced style, original design)", "dwarf", "SpearDwarf", "toy dwarf-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; broad kite head, iron socket with brass bands, langets, brass butt cap; bbox centred in X and Z")

IRON = [(0.0, "#161A1E"), (0.25, "#3A444C"), (0.5, "#66737C"), (0.75, "#9AA8B0"), (1.0, "#E4EBEE")]
STATIONS = [(890, -34, 34, 13), (925, -58, 58, 15), (975, -82, 82, 17), (1030, -74, 74, 16), (1090, -50, 50, 13),
            (1155, -26, 26, 9), (1200, -10, 10, 5)]
COLS = [(0.0, .12), (0.22, .62), (0.5, 1.0), (0.78, .62), (1.0, .12)]
TONES = [0.95, 0.5, 0.82, 0.32, 0.72]


DARK_WOOD = [(0.0, "#140A04"), (0.3, "#2E1A0C"), (0.6, "#4A2E18"), (0.85, "#66452A"), (1.0, "#7E5A38")]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, IRON, 890, 1200, seed=3.0)
    with p.part("guard"):
        S.metal_lathe(p, "socket", [(20, 838, .4), (30, 846, .6), (31, 872, .8), (26, 890, .7), (20, 902, .5)], B.DULL, sides=10)
        for v0, name in ((852, "bandA"), (866, "bandB")):
            S.metal_lathe(p, name, [(32.5, v0, .5), (33.5, v0 + 3, 1.0), (32.5, v0 + 6, .6)], B.BRASS, sides=10)
        for sx, name in ((1, "langetR"), (-1, "langetL")):
            lo, hi = sorted((sx * 14, sx * 21))
            B.box(p, lo, hi, 520, 838, 5, lambda u, v, side: ramp(B.DULL, B.clamp(.55 + .1 * side - .1 * (838 - v) / 320)), name, bevel=2)
    with p.part("grip"):
        S.shaft(p, DARK_WOOD, r=16.5, top=845, leather=B.LEATHER)
    with p.part("pommel"):
        S.ferrule(p, B.BRASS, [(17.5, -82, .5), (24, -88, .9), (25, -96, .7), (20, -103, .5), (10, -108, .4)])
