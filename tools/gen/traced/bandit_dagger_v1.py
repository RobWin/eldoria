"""Bandit working knife, toy style (eldoria-weapon-toy-bandit-dagger-v1): ORIGINAL design, replaces row DaggerBandit.

A big clip-point knife: straight spine, deep belly, the spine swept down to a sharp tip near the centre line (clip
point), dark patina near the spine and a bright worn edge; small brass bolster; fat oval wooden slab handle with three
brass rivets; brass butt cap. Trace units are millimetres about the grip origin (see _bandit.py). Y extents follow the
WeaponDefs row (lengthStuds 2.2, gripOffsetStuds 0.841). Cutting edge on build -Z (right edge in the front view).
Differs from the other bandit knives in the clip point and the brass-bolstered wooden slab handle.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-dagger-v1"
YMIN, YTIP = B.extent(2.2, 0.841)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy working knife v1 (traced style, original design)", weapon_type="dagger",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="DaggerBandit",
    provenance=B.PROVENANCE, centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents from the WeaponDefs row (lengthStuds 2.2, gripOffsetStuds 0.841); single-edged clip-point knife, cutting edge on build -Z, spine on +Z",
    label="toy bandit-dagger v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# (v, uL, uR, h): spine at uL, edge at uR; clip point from v=410 up
STATIONS = [(110, -28, 26, 13), (150, -29, 34, 13), (200, -30, 42, 13), (260, -30, 50, 14), (320, -30, 54, 14),
            (370, -30, 56, 14), (410, -27, 56, 14), (450, -18, 52, 13), (485, -6, 42, 11), (515, 6, 26, 9)]
COLS = [(0.0, .55), (0.10, 1.0), (0.30, .82), (0.52, .86), (0.78, .52), (1.0, .18)]
TONES = [0.22, 0.46, 0.34, 0.5, 0.72, 0.96]
PAINT = K.painter(B.STEEL, TONES, 110, 515, grad=0.12, noise=0.06, seed=3.0)


def slab_col(u, v, side):
    return ramp(B.WOOD, B.clamp(0.52 + 0.22 * (v + 20) / 160 - 0.2 * side * u / 120 + 0.12 * B.hn(u * 0.1, v * 0.07)))


def brass(u, v, side):
    return ramp(B.BRASS, B.clamp(0.55 - 0.25 * side * u / 40 + 0.2 * (v - 98) / 30))


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (14, V_TIP, rgb("#F4F8FA")))
    with p.part("guard"):
        B.box(p, -34, 34, 84, 114, 18, brass, "bolster", bevel=7)
    with p.part("grip"):
        B.lathe2(p, "slab", [(21, 90, 0), (25, 78, 0), (26, 40, 0), (25, 0, 0), (26, -30, 0), (25, -52, 0)],
                 lambda u, v, t, k: slab_col(u * 25, v, 1 if k < 6 else -1), sides=12, flat=0.62)
        for v in (62, 10, -34):
            B.rivet(p, (0, v), 15.5, 6, rgb("#6A4A12"), rgb("#F2D060"), f"rivet{v}")
    with p.part("pommel"):
        T.lathe(p, "butt", [(19, -50, (.5, .4, .3)), (24, -58, (.8, .6, .4)), (22, -66, (.7, .5, .3)), (12, -70, (.5, .4, .3)),
                            (1.5, V_END, (.3, .2, .1))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] + .25 * u)), flat=0.8, smooth=False, sides=12)
