"""Bandit stiletto, toy style (eldoria-weapon-toy-bandit-dagger-stiletto-v1): ORIGINAL design, replaces row
DaggerBanditStiletto. A long, slim, three-faced triangular needle blade (the thin triangular blade of the arsenal row),
a thin round disc guard with a short bar quillon, a turned dark wooden grip with brass rings and a ball pommel. Differs
from the knives by the needle blade, the disc guard and the turned grip. Trace units are millimetres about the grip
origin. Y extents follow the WeaponDefs row (lengthStuds 1.7, gripOffsetStuds 0.58); bbox centred in X and Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-dagger-stiletto-v1"
YMIN, YTIP = B.extent(1.7, 0.58)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy stiletto v1 (traced style, original design)", weapon_type="dagger",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="DaggerBanditStiletto",
    provenance=B.PROVENANCE,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents from the WeaponDefs row (lengthStuds 1.7, gripOffsetStuds 0.58); slim triangular needle blade, disc guard with bar quillon, bbox centred in X and Z",
    label="toy bandit-dagger-stiletto v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(96, -23, 23, 15), (150, -21, 21, 14), (220, -19, 19, 13), (290, -15, 15, 11), (350, -9, 9, 8), (384, -3.5, 3.5, 4)]
COLS = [(0.0, .25), (0.5, 1.0), (1.0, .25)]
TONES = [0.95, 0.4, 0.8]
PAINT = K.painter(B.STEEL, TONES, 96, 384, grad=0.12, noise=0.04, seed=8.0)
BRASS_COL = lambda t: (lambda u, v, tone, k: ramp(B.BRASS, B.clamp(tone[1] + .3 * u)))  # noqa: E731


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (0, V_TIP, rgb("#FAFCFD")))
    with p.part("guard"):
        T.lathe(p, "disc", [(12, 82, (.3, .3, .3)), (38, 84, (.8, .6, .4)), (38, 90, (.8, .6, .4)), (12, 94, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.STEEL, B.clamp(t[1] * .8 + .3 * u)), smooth=False, sides=16)
        B.box(p, -52, 52, 92, 102, 7, lambda u, v, side: ramp(B.STEEL, B.clamp(.5 - .25 * side * u / 52)), "quillon", bevel=4)
    with p.part("grip"):
        wood = [(-1.0, "#6A4226"), (-0.4, "#4A2A14"), (0.2, "#2E180A"), (0.7, "#1C0E06"), (1.0, "#120804")]
        prof = [(11, 80, 0), (13, 70, 1), (16, 58, 0), (15, 20, 0), (13, -6, 0), (16, -22, 0), (14, -34, 1), (12, -44, 0)]
        T.lathe(p, "turned", prof,
                lambda u, v, t, k: ramp(B.BRASS, .5 + .2 * u) if t else ramp(wood, u), smooth=True, groove=-2.0, sides=12)
    with p.part("pommel"):
        T.lathe(p, "ball", [(9, -42, (.5, .4, .3)), (19, -48, (.8, .6, .4)), (23, -56, (.9, .7, .5)), (18, -66, (.7, .5, .3)),
                            (1.5, V_END, (.4, .3, .2))],
                lambda u, v, t, k: ramp(B.STEEL, B.clamp(t[1] * .9 + .25 * u)), smooth=True, sides=12)
