"""Orc toy barbed spear (eldoria-weapon-toy-orc-barbed-spear-v2): ORIGINAL design, replaces row SpearOrc. A crude dark-iron
head with two pairs of backswept barbs and a thick ridge, bound with rust-red hide strips and an iron collar with two spikes, on
a rough knotted dark haft with a hide-wrapped grip and an iron spike butt. Parts: blade = head, guard = collar + spikes + hide, grip = haft,
pommel = butt spike. Millimetres about the grip origin; Y extents from the WeaponDefs row.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _spear as S  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-barbed-spear-v2"
CONFIG = S.config(ASSET_ID, "Orc toy barbed spear v2 (traced style, original design)", "orc", "SpearOrc", "toy orc-barbed-spear v2",
                  "spear axis along Blender +Y (head up), Y extents from the WeaponDefs row; dark-iron head with two pairs of barbs, hide lashing, spiked collar, knotted haft, iron spike butt; bbox centred in X and Z")

ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8F887A"), (1.0, "#E8E2D0")]
HIDE = [(0.0, "#2A0E08"), (0.3, "#5C2414"), (0.6, "#8A3C20"), (0.85, "#B05C34"), (1.0, "#D08A56")]
BLACK_WOOD = [(0.0, "#100A06"), (0.3, "#26180C"), (0.6, "#42291A"), (0.85, "#5E3E28"), (1.0, "#785238")]
STATIONS = [(880, -20, 20, 12), (928, -22, 22, 13), (938, -64, 64, 12), (975, -38, 38, 13), (1002, -26, 26, 13),
            (1012, -50, 50, 12), (1050, -26, 26, 11), (1120, -17, 17, 8), (1190, -8, 8, 5)]
COLS = [(0.0, .15), (0.25, .75), (0.5, 1.0), (0.75, .75), (1.0, .15)]
TONES = [0.9, 0.45, 0.75, 0.3, 0.8]


def build(p):
    with p.part("blade"):
        S.head(p, STATIONS, COLS, TONES, ORC_IRON, 880, 1190, seed=9.0, grad=0.06, noise=0.10, fixed=(-24, 24))
    with p.part("guard"):
        S.metal_lathe(p, "collar", [(19, 836, .4), (27, 846, .6), (28, 872, .75), (23, 892, .6), (17, 904, .5)], B.DULL, sides=10)
        for th, nm in ((0.0, "spikeA"), (3.1415927, "spikeB")):
            B.prism(p, [(24, 850), (62, 856), (24, 868)], th, 5.0, lambda s, v, side: ramp(ORC_IRON, B.clamp(.55 - .4 * (s - 24) / 40 + .1 * side)), nm)
        S.tassel(p, [(18, 846), (42, 830), (52, 776), (38, 744), (28, 788), (14, 800)], HIDE, "hide", v_ref=846)
    with p.part("grip"):
        def wrap(u, v, t, k):
            return mix(ramp(HIDE, u * .5 + .25), rgb("#1A0804"), .6 if t and abs(u) < .7 else 0)
        S.shaft(p, BLACK_WOOD, r=16.5, top=850, wrap_col=wrap, bumps=((700, 5.0), (560, 4.0), (440, 5.5), (330, 4.5)),
                bump_col=lambda u, v, t, k: ramp(BLACK_WOOD, .1 + .2 * u))
    with p.part("pommel"):
        S.ferrule(p, ORC_IRON, [(17, -82, .4), (22, -88, .7), (14, -97, .5), (7, -104, .4)])
