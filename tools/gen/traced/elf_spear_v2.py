"""Elf toy spear (eldoria-weapon-toy-elf-spear-v2): ORIGINAL design, replaces row SpearElf. A long slim willow-leaf head of
silvered steel with a fine centre ridge and green-tinted edges, two swept leaf-shaped wings at the socket, a pale ash haft with
a green leaf-binding grip and a silver leaf-shaped butt. Parts: blade = head, guard = socket + wings, grip = haft, pommel =
butt. Millimetres about the grip origin; Y extents from the WeaponDefs row.
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-spear-v2"
CONFIG = S.config(ASSET_ID, "Elven toy spear v2 (traced style, original design)", "elf", "SpearElf", "toy elf-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; long willow-leaf head, two leaf wings, green leaf-binding grip, leaf butt; bbox centred in X and Z")

SILVER = [(0.0, "#1F3A36"), (0.25, "#5E8A80"), (0.5, "#A4C8C0"), (0.75, "#D6EEE8"), (1.0, "#FAFFFC")]
LEAF = [(0.0, "#12301A"), (0.3, "#2A6A32"), (0.6, "#4E9E48"), (0.85, "#86CC70"), (1.0, "#C4F0A0")]
ASH = [(0.0, "#4A3E2A"), (0.3, "#8A7650"), (0.6, "#C2AE80"), (0.85, "#E2D4AA"), (1.0, "#F4EAC8")]
STATIONS = [(850, -14, 14, 8), (900, -26, 26, 10), (960, -34, 34, 10), (1030, -30, 30, 9), (1100, -20, 20, 7),
            (1170, -9, 9, 4)]
COLS = [(0.0, .10), (0.2, .55), (0.5, 1.0), (0.8, .55), (1.0, .10)]
TONES = [0.85, 0.5, 0.9, 0.3, 0.7]
WING = [(14, 862), (44, 868), (72, 892), (86, 930), (60, 922), (34, 904), (16, 888)]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, SILVER, 850, 1170, seed=5.0, tip_col=rgb("#FFFFFF"))
    with p.part("guard"):
        S.metal_lathe(p, "socket", [(15, 818, .5), (22, 826, .8), (22, 850, .9), (17, 866, .7), (12, 876, .5)], B.BRASS, sides=10)
        for th, nm in ((0.0, "wingA"), (math.pi, "wingB")):
            B.prism(p, WING, th, 3.0, lambda s, v, side: ramp(LEAF, B.clamp(.35 + .45 * (v - 860) / 70 + .12 * side)), nm)
    with p.part("grip"):
        def wrap(u, v, t, k):
            return mix(ramp(LEAF, .3 + u * .25 + (.22 if t else 0)), rgb("#0E2A12"), .35 if t and abs(u) < .7 else 0)
        S.shaft(p, ASH, r=14.0, top=830, wrap_col=wrap)
    with p.part("pommel"):
        S.ferrule(p, SILVER, [(15, -82, .5), (19, -88, .8), (17, -97, .7), (9, -105, .5)])
