"""Dwarf great bearded axe, toy style (eldoria-weapon-toy-dwarf-great-bearded-axe-v2): arsenal row D10 (docs/WEAPON-ARSENAL.md:
oversized head, long haft; 4.30 studs). A two-handed (hands: predicted) dwarf axe with an OVERSIZED head: a long hooked beard,
an upswept horn on top, a gently concave edge with a brass inlay stripe, a square forged poll block on the back, iron langets
and brass bands up the haft, a spiked brass finial; haft wrapped at the first hand and the second hand (166..296 mm, v3
gripBandHigh 228 mm). Edge on build -Z (right in the front view). Millimetres about the grip origin. Y extents: butt end
-0.112 m, length 4.30 studs (tip 1.092 m).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-great-bearded-axe-v2"
YMIN, YTIP = B.extent(4.3, 1.75)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy great bearded axe v2 (traced style)", weapon_type="axe", race="dwarf",
    v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), provenance=B.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; length 4.30 studs of arsenal row D10 (butt end -0.112 m like the two-handed v3 axes); cutting edge on build -Z (right in the front view), poll block on +Z; second hand on the plain haft band at y = 0.228 m",
    label="toy dwarf-great-bearded-axe v2", extra_spec={
        "arsenalId": "D10", "arsenalLengthStuds": 4.3, **A.second_hand_spec(),
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

STATIONS = [(470, 170, 196, 9), (505, 130, 236, 15), (550, 70, 268, 19), (610, 10, 288, 22), (680, -36, 262, 23),
            (740, -36, 254, 23), (800, -36, 270, 23), (860, -36, 294, 22), (920, -36, 296, 20), (965, -36, 250, 17),
            (1000, -36, 170, 13), (1020, -36, 90, 9)]
COLS = [(0.0, 1.0), (0.22, 1.0), (0.5, .72), (0.76, .4), (0.9, .18), (1.0, .04)]
TONES = [0.25, 0.38, 0.5, 0.62, 0.78, 1.0]


def patch(ci, f, v, u, si, col):
    return B.mix(col, ramp(B.BRASS, 0.55 + 0.2 * (si % 2)), 0.85) if ci == 3 else col


def build(p):
    A.head(p, STATIONS, COLS, TONES, A.IRON, 470, 1020, (30, 1026, rgb("#E8EEF0")), 6.0, patch=patch)
    with p.part("blade"):
        B.box(p, -94, -30, 730, 850, 26, lambda u, v, side: ramp(A.DARK_IRON, B.clamp(.45 + .2 * (v - 730) / 120 + (.1 if side > 0 else 0))),
              "poll", bevel=10)
    A.langets(p, 17, 25, 330, 520, 11, A.DARK_IRON, 0.45)
    for v in (330, 400):
        A.collar(p, v, 28, 12, B.BRASS, name=f"band{v}")
    prof = [(19, 1000, 0), (19, 520, 0), (20, 420, 0), (20, 310, 0)] + B.banded(21, 296, 166, 15, r_end=19) + [(19, 158, 0)] + \
        B.banded(21, 150, -30, 15, r_end=19) + [(19, -40, 0), (22, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], seed=6)
    with p.part("guard"):
        T.lathe(p, "ring", [(22, 996, (.4, .4, .4)), (28, 1002, (.7, .6, .5)), (28, 1012, (.7, .6, .5)), (20, 1018, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] * .5 + .3 * u + .25)), flat=0.88, smooth=False, sides=10)
        T.lathe(p, "spike", [(15, 1018, (.5, .4, .4)), (13, 1030, (.7, .6, .5)), (8, 1050, (.7, .6, .5)), (1.5, V_TIP, (.9, .8, .7))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] * .6 + .3 * u + .2)), flat=0.88, sides=10)
    A.butt(p, V_END, 20, B.BRASS, [(20, -60, .4), (28, -72, .7), (28, -90, .75), (20, -104, .55)])
    A.check_second_hand(p)
