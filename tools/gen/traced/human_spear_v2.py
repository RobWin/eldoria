"""Human toy spear (eldoria-weapon-toy-human-spear-v2): ORIGINAL design, replaces row SpearHuman. A tall straight-edged
steel head (long diamond point with a sharp ridge and a flat shoulder), two short upswept side blades (a winged partisan
spear) on a gold-banded socket, a blue cloth tassel under the head, a warm ash haft with a leather grip and a gold-ringed steel
butt. Parts: blade = head + side blades, guard = socket + bands + tassel, grip = haft, pommel = butt. Millimetres about the grip origin.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import ramp  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-spear-v2"
CONFIG = S.config(ASSET_ID, "Human toy spear v2 (traced style, original design)", "human", "SpearHuman", "toy human-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; long diamond head with two upswept side blades, gold bands, blue tassel; bbox centred in X and Z")

BLUE = [(0.0, "#0A1632"), (0.3, "#1C3C80"), (0.6, "#2E62C0"), (0.85, "#5C92E0"), (1.0, "#9AC4F6")]
STEEL = [(0.0, "#222A32"), (0.25, "#566470"), (0.5, "#94A6B2"), (0.75, "#CAD8E0"), (1.0, "#FAFDFF")]
ASH = [(0.0, "#2E1C0C"), (0.3, "#5C3A1C"), (0.6, "#8E6234"), (0.85, "#B88850"), (1.0, "#D8AE74")]
STATIONS = [(900, -22, 22, 11), (940, -32, 32, 12), (990, -34, 34, 12), (1060, -26, 26, 10), (1140, -14, 14, 7),
            (1200, -6, 6, 4)]
COLS = [(0.0, .10), (0.25, .60), (0.5, 1.0), (0.75, .60), (1.0, .10)]
TONES = [0.95, 0.5, 0.85, 0.35, 0.8]
SIDE = [(20, 888), (50, 904), (80, 950), (92, 1000), (66, 972), (36, 936), (22, 924)]  # upswept side blade (right)


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, STEEL, 900, 1200, seed=4.0)
        for th, nm in ((0.0, "sideA"), (math.pi, "sideB")):
            B.prism(p, SIDE, th, 4.0, lambda s, v, side: ramp(STEEL, B.clamp(.30 + .5 * (v - 888) / 112 + .1 * side)), nm)
    with p.part("guard"):
        S.metal_lathe(p, "socket", [(16, 836, .4), (24, 844, .7), (24, 880, .85), (20, 898, .7), (14, 908, .5)], B.DULL, sides=10)
        for v0, nm in ((852, "goldA"), (884, "goldB")):
            S.metal_lathe(p, nm, [(25, v0, .5), (26.5, v0 + 4, 1.0), (25, v0 + 8, .6)], B.BRASS, sides=10)
        S.tassel(p, [(16, 850), (40, 834), (52, 784), (40, 748), (26, 784), (14, 800)], BLUE, "tass", v_ref=850)
    with p.part("grip"):
        S.shaft(p, ASH, r=15.5, top=850)
    with p.part("pommel"):
        S.ferrule(p, STEEL, [(16.5, -82, .5), (21, -88, .8), (20, -96, .7), (11, -104, .5)])
