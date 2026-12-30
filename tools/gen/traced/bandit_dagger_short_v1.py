"""Bandit short working knife, toy style (eldoria-weapon-toy-bandit-dagger-short-v1): ORIGINAL design, replaces row
DaggerBanditShort. A squared-off butcher knife: straight spine, straight edge, the tip cut at a slant (spine side falls
away to a sharp point), dull grey cheap steel with blotchy wear, small iron bolster plate, round handle wrapped in red
cord with a dark iron mushroom cap. Differs from the long working knife (clip point, wooden slab, brass) by the
rectangular blade, the cord wrap and the iron fittings. Trace units are millimetres about the grip origin. Y extents
follow the WeaponDefs row (lengthStuds 1.7, gripOffsetStuds 0.591). Cutting edge on build -Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-dagger-short-v1"
YMIN, YTIP = B.extent(1.7, 0.591)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy short working knife v1 (traced style, original design)", weapon_type="dagger",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="DaggerBanditShort",
    provenance=B.PROVENANCE, centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents from the WeaponDefs row (lengthStuds 1.7, gripOffsetStuds 0.591); single-edged squared butcher-style knife with a slanted tip, cutting edge on build -Z, spine on +Z",
    label="toy bandit-dagger-short v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(104, -32, 32, 12), (140, -36, 38, 12), (190, -38, 40, 12), (250, -38, 41, 12), (310, -38, 41, 12),
            (346, -37, 40, 11), (372, -22, 38, 9), (392, 2, 35, 6)]
COLS = [(0.0, .6), (0.12, 1.0), (0.4, .9), (0.7, .7), (0.9, .42), (1.0, .16)]
TONES = [0.28, 0.5, 0.4, 0.5, 0.68, 0.9]
PAINT = K.painter(B.DULL, TONES, 104, 392, grad=0.10, noise=0.12, seed=11.0)
IRON = [(0.0, "#141210"), (0.4, "#34302C"), (0.7, "#5A544C"), (1.0, "#8A8478")]


def iron(u, v, side):
    return ramp(IRON, B.clamp(0.6 - 0.3 * side * u / 40 + 0.15 * B.hn(u, v)))


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (28, V_TIP, rgb("#ECE8DA")))
    with p.part("guard"):
        B.box(p, -30, 30, 84, 102, 14, iron, "plate", bevel=5)
    with p.part("grip"):
        cord = [(-1.0, "#D8604C"), (-0.4, "#B02E26"), (0.2, "#8A1E1A"), (0.7, "#5E1210"), (1.0, "#3E0A0A")]
        T.lathe(p, "wrap", B.banded(22, 82, -42, 14, r_end=19),
                lambda u, v, t, k: mix(ramp(cord, u), rgb("#2A0606"), .75 if t and abs(u) < .7 else 0), groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "cap", [(19, -40, (.4, .4, .4)), (26, -50, (.7, .6, .5)), (28, -58, (.8, .7, .6)), (20, -66, (.6, .5, .4)),
                           (1.5, V_END, (.3, .3, .3))],
                lambda u, v, t, k: ramp(IRON, B.clamp(t[1] + .3 * u)), smooth=False, sides=10)
