"""Orc skull axe, toy style (eldoria-weapon-toy-orc-skull-axe-v2): arsenal row O10 (docs/WEAPON-ARSENAL.md: head with a skull
relief; 3.70 studs). A one-handed (hands: predicted) orc axe: a heavy dark-iron head with a straight, sharp bit and a hooked
beard, a bone-pale SKULL RELIEF standing proud of both faces (cranium, jaw, dark eye sockets, nose and teeth slots), a long
backward spike, hide lashing and a bone ring, a wrapped haft and a bone spike finial. Edge on build -Z (right in the front
view). Millimetres about the grip origin. Y extents: butt end -0.112 m, length 3.70 studs (tip 0.924 m).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-skull-axe-v2"
YMIN, YTIP = B.extent(3.7, 1.45)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy skull axe v2 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), provenance=A.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; length 3.70 studs of arsenal row O10 (butt end -0.112 m); cutting edge on build -Z (right in the front view), poll spike on +Z; skull relief on both broad faces",
    label="toy orc-skull-axe v2", extra_spec={
        "arsenalId": "O10", "arsenalLengthStuds": 3.7, **A.hands_note(1),
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

STATIONS = [(540, 40, 120, 11), (580, 0, 180, 16), (630, -34, 222, 20), (690, -40, 232, 22), (750, -40, 230, 22),
            (810, -40, 226, 22), (860, -34, 206, 20), (895, -20, 150, 14)]
COLS = [(0.0, 1.0), (0.2, 1.0), (0.48, .74), (0.74, .42), (0.9, .18), (1.0, .04)]
TONES = [0.1, 0.2, 0.3, 0.42, 0.62, 0.98]
ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8F887A"), (1.0, "#E0DAC8")]
SOCKET = rgb("#120C08")


def bone(s, v, side):
    return ramp(B.BONE, B.clamp(.62 + .22 * (1 if side > 0 else -.5) - .25 * (780 - v) / 130 + .04 * B.hn(s, v)))


def build(p):
    A.head(p, STATIONS, COLS, TONES, ORC_IRON, 540, 895, (40, 900, rgb("#E8E6D8")), 11.0, grad=0.08, noise=0.08,
           rust=("#6A3216", 0.4, 0.72))
    with p.part("blade"):
        B.prism(p, [(-26, 690), (-66, 712), (-130, 740), (-68, 754), (-26, 782)], 0.0, 10,
                lambda s, v, side: ramp(ORC_IRON, B.clamp(.4 - .3 * (-s - 26) / 104 + (.12 if side > 0 else 0))), "spike")
        B.prism(p, [(50, 735), (62, 775), (95, 800), (128, 775), (140, 735), (128, 705), (62, 705)], 0.0, 26, bone, "cranium")
        B.prism(p, [(72, 710), (118, 710), (112, 668), (78, 668)], 0.0, 25, bone, "jaw")
        dark = lambda s, v, side: SOCKET  # noqa: E731
        B.prism(p, [(64, 742), (88, 742), (88, 768), (64, 764)], 0.0, 28, dark, "eyeL")
        B.prism(p, [(102, 742), (126, 742), (126, 764), (102, 768)], 0.0, 28, dark, "eyeR")
        B.prism(p, [(89, 722), (95, 735), (101, 722)], 0.0, 28, dark, "nose")
        for i, s in enumerate((84, 95, 106)):
            B.prism(p, [(s - 1.8, 672), (s + 1.8, 672), (s + 1.8, 703), (s - 1.8, 703)], 0.0, 27, dark, f"tooth{i}")
    A.langets(p, 17, 25, 330, 560, 11, A.DARK_IRON, 0.4)
    A.collar(p, 500, 27, 30, B.LEATHER, name="lashing", tone=0.5)
    A.collar(p, 326, 27, 14, B.BONE)
    prof = [(19, 880, 0), (19, 560, 0), (20, 420, 0), (20, 320, 0), (19, 170, 0)] + B.banded(22, 160, -30, 16, r_end=19) + \
        [(19, -40, 0), (23, -66, 0)]
    A.haft(p, prof, [(-30, 160)], seed=7)
    with p.part("guard"):
        T.lathe(p, "bone", [(17, 880, (.5, .4, .4)), (22, 890, (.7, .6, .5)), (20, 900, (.8, .7, .6)), (8, 912, (.9, .8, .7)),
                            (1.5, V_TIP, (1, .9, .8))],
                lambda u, v, t, k: ramp(B.BONE, B.clamp(t[1] * .7 + .3 * u + .2)), flat=0.88, smooth=False, sides=8)
    A.butt(p, V_END, 22, B.BONE, [(21, -60, .4), (30, -74, .7), (31, -90, .75), (22, -104, .55)], sides=8)
