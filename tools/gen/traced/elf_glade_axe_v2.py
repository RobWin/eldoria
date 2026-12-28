"""Elf glade axe, toy style (eldoria-weapon-toy-elf-glade-axe-v2): arsenal row E10 (docs/WEAPON-ARSENAL.md: leaf-shaped head,
long haft; 3.80 studs). A two-handed woodland axe (hands: predicted): a slim silver leaf head with a raised green-tinted midrib
and a sharp, sweeping edge on one side, leaf-shaped silver langets, silver collars on a pale wooden haft wrapped in green cord at
the first hand and the second hand (166..296 mm, like the v3 axes: gripBandHigh 228 mm) and a leaf-bud butt cap. Edge on
build -Z (right in the front view). Millimetres about the grip origin. Y extents: butt end -0.112 m, length 3.80 studs.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-elf-glade-axe-v2"
YMIN, YTIP = B.extent(3.8, 1.5)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Elf toy glade axe v2 (traced style)", weapon_type="axe", race="elf",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), provenance=B.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (bud up), width along Z, thickness along X; length 3.80 studs of arsenal row E10 (butt end -0.112 m like the two-handed v3 axes); leaf head, cutting edge on build -Z (right in the front view); second hand on the plain haft band at y = 0.228 m",
    label="toy elf-glade-axe v2", extra_spec={
        "arsenalId": "E10", "arsenalLengthStuds": 3.8, **A.second_hand_spec(),
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

STATIONS = [(520, 0, 26, 10), (560, -24, 80, 15), (620, -30, 135, 19), (690, -30, 172, 21), (760, -30, 176, 21),
            (830, -28, 138, 19), (880, -20, 80, 15), (912, -10, 36, 9)]
COLS = [(0.0, .9), (0.2, 1.0), (0.4, .85), (0.62, .55), (0.84, .24), (1.0, .04)]
TONES = [0.16, 0.26, 0.38, 0.52, 0.74, 1.0]
CORD = [(0.0, "#06200A"), (0.3, "#1E5A24"), (0.6, "#3E8A38"), (0.85, "#6AB650"), (1.0, "#B0E080")]


def patch(ci, f, v, u, si, col):
    return mix(col, ramp(A.LEAF, 0.45 + 0.25 * (si % 2)), 0.8) if ci in (1, 2) else col


def build(p):
    A.head(p, STATIONS, COLS, TONES, A.SILVER, 520, 912, (10, 920, rgb("#F4FFF8")), 9.0, grad=0.08, noise=0.04, patch=patch)
    A.langets(p, 16, 24, 330, 590, 10, A.SILVER, 0.55)
    for v in (330, 380):
        A.collar(p, v, 26, 10, A.SILVER, name=f"band{v}")
    prof = [(18, 905, 0), (18, 600, 0), (19, 420, 0), (19, 320, 0)] + B.banded(20, 296, 166, 15, r_end=18) + [(18, 158, 0)] + \
        B.banded(20, 150, -30, 15, r_end=18) + [(18, -40, 0), (21, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], wood=B.PALE_WOOD, wrap=CORD, seed=4)
    with p.part("guard"):
        T.lathe(p, "bud", [(14, 900, (.5, .4, .4)), (22, 912, (.7, .6, .5)), (14, 930, (.7, .6, .5)), (1.5, V_TIP, (.9, .8, .7))],
                lambda u, v, t, k: ramp(A.SILVER, B.clamp(t[1] * .6 + .3 * u + .25)), flat=0.88, sides=8)
    A.butt(p, V_END, 19, A.SILVER, [(19, -60, .4), (26, -72, .7), (27, -88, .75), (19, -102, .55)], sides=8, smooth=True)
    A.check_second_hand(p)
