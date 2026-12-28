"""Human battle axe, toy style (eldoria-weapon-toy-human-battle-axe-v2): arsenal row H10 (docs/WEAPON-ARSENAL.md: broad
crescent head, banded haft; 3.80 studs). A two-handed knight's axe (hands: predicted): a broad steel crescent with a deeply
concave cutting edge between two sharp horns, a rounded back fin, a gold rim along the edge, steel langets and three
brass bands on the upper haft, a leather-wrapped grip at the first hand and the second hand (166..296 mm, like the v3
axes: gripBandHigh 228 mm) and a brass butt cap. Edge on build -Z (right in the front view). Millimetres about the grip.
Y extents: butt end -0.112 m, length 3.80 studs (tip 0.952 m).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-battle-axe-v2"
YMIN, YTIP = B.extent(3.8, 1.5)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy battle axe v2 (traced style)", weapon_type="axe", race="human",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), provenance=B.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; length 3.80 studs of arsenal row H10 (butt end -0.112 m like the two-handed v3 axes); cutting edge (concave crescent bit) on build -Z, back fin on +Z; second hand on the plain haft band at y = 0.228 m",
    label="toy human-battle-axe v2", extra_spec={
        "arsenalId": "H10", "arsenalLengthStuds": 3.8, **A.second_hand_spec(),
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

RAW = [(500, 200, 232, 6), (530, 170, 238, 10), (570, 100, 226, 15), (620, 20, 206, 19), (680, -40, 188, 21),
            (740, -60, 180, 22), (800, -40, 190, 21), (860, 20, 208, 19), (910, 100, 228, 15), (950, 170, 238, 10),
            (975, 200, 232, 6)]
STATIONS = [(round(480 + (v - 500) * 0.88), a, b, c) for v, a, b, c in RAW]
COLS = [(0.0, 1.0), (0.2, 1.0), (0.5, .72), (0.76, .4), (0.9, .18), (1.0, .04)]
TONES = [0.3, 0.42, 0.54, 0.66, 0.82, 1.0]


def patch(ci, f, v, u, si, col):
    return B.mix(col, ramp(B.BRASS, 0.7), 0.8) if ci == 4 else col


def build(p):
    A.head(p, STATIONS, COLS, TONES, A.SILVER, 480, 898, (215, 902, rgb("#F4FAFC")), 2.0, patch=patch)
    A.langets(p, 17, 25, 330, 640, 11, A.IRON, 0.5)
    for v in (360, 440, 520):
        A.collar(p, v, 27, 12, B.BRASS, name=f"band{v}")
    prof = [(19, 900, 0), (19, 600, 0), (20, 420, 0), (20, 320, 0)] + B.banded(21, 296, 166, 15, r_end=19) + [(19, 158, 0)] + \
        B.banded(21, 150, -30, 15, r_end=19) + [(19, -40, 0), (22, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], seed=2)
    with p.part("guard"):
        T.lathe(p, "finial", [(15, 896, (.5, .4, .4)), (24, 910, (.7, .6, .5)), (14, 930, (.7, .6, .5)), (1.5, V_TIP, (.9, .8, .7))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] * .6 + .3 * u + .2)), flat=0.88, sides=10)
    A.butt(p, V_END, 20, B.BRASS, [(20, -60, .4), (28, -72, .7), (28, -90, .75), (20, -104, .55)])
    A.check_second_hand(p)
