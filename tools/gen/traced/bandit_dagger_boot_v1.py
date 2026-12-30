"""Bandit boot knife, toy style (eldoria-weapon-toy-bandit-dagger-boot-v1): ORIGINAL design, replaces row DaggerBanditBoot.
A short, broad, double-edged leaf dagger (spear-point section with a raised centre ridge), a little horn crossguard, a
dark leather-wrapped grip and a small brass ball pommel. Differs from the two working knives (single-edged, slab or cord
handle) by the symmetric leaf blade and the horn guard. Trace units are millimetres about the grip origin. Y extents
follow the WeaponDefs row (lengthStuds 1.5, gripOffsetStuds 0.546).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-dagger-boot-v1"
YMIN, YTIP = B.extent(1.5, 0.546)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy boot knife v1 (traced style, original design)", weapon_type="dagger",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="DaggerBanditBoot",
    provenance=B.PROVENANCE,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents from the WeaponDefs row (lengthStuds 1.5, gripOffsetStuds 0.546); symmetric double-edged leaf blade with a centre ridge, bbox centred in X and Z",
    label="toy bandit-dagger-boot v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(92, -18, 18, 10), (130, -25, 25, 10), (175, -33, 33, 10), (220, -37, 37, 10), (262, -34, 34, 9),
            (300, -24, 24, 8), (332, -11, 11, 6)]
COLS = [(0.0, .18), (0.22, .7), (0.5, 1.0), (0.78, .7), (1.0, .18)]
TONES = [0.9, 0.55, 0.85, 0.35, 0.78]
PAINT = K.painter(B.STEEL, TONES, 92, 332, grad=0.12, noise=0.05, seed=5.0)


def horn(u, v, side):
    return ramp(B.BONE, B.clamp(0.55 + 0.25 * (v - 86) / 16 - 0.3 * abs(u) / 44 + 0.1 * side))


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (0, V_TIP, rgb("#F6FAFC")))
    with p.part("guard"):
        B.box(p, -44, 44, 78, 96, 12, horn, "horn", bevel=8)
    with p.part("grip"):
        T.lathe(p, "wrap", B.banded(16, 76, -34, 10, r_end=14),
                lambda u, v, t, k: mix(ramp(B.LEATHER, u * .6 - .3), rgb("#120A04"), .7 if t and abs(u) < .7 else 0),
                groove=2.5, sides=12)
    with p.part("pommel"):
        T.lathe(p, "ball", [(11, -32, (.5, .4, .3)), (19, -38, (.8, .6, .4)), (21, -46, (.9, .7, .5)), (15, -53, (.7, .5, .3)),
                            (1.5, V_END, (.4, .3, .2))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] + .25 * u)), smooth=False, sides=12)
