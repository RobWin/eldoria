"""Bandit mace, toy style (eldoria-weapon-toy-bandit-mace-v1): ORIGINAL design, replaces row HammerBanditMace.
A flanged mace: six thick iron flanges around a round iron core with a short spike on top, riveted collar, a plain wooden
haft wrapped in dark leather over the hand, a cheap iron butt cap. Head = part "blade" (striking part), no guard.
Trace units are millimetres about the grip origin. Y extents follow the WeaponDefs row (lengthStuds 3.0,
gripOffsetStuds 0.95); bbox centred in X and Z (flanges at 0/60/.../300 degrees).
"""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-mace-v1"
YMIN, YTIP = B.extent(3.0, 0.95)
V_END, V_TIP = YMIN * 1000, YTIP * 1000
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy mace v1 (traced style, original design)", weapon_type="hammer",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(YMIN, YTIP), replaces_row="HammerBanditMace",
    provenance=B.PROVENANCE, required_parts=("blade", "grip", "pommel"),
    frame="blade axis along Blender +Y (spike up), head = part blade, no guard part; Y extents from the WeaponDefs row (lengthStuds 3.0, gripOffsetStuds 0.95); six flanges, bbox centred in X and Z",
    label="toy bandit-mace v1", extra_spec={
        "wiringNote": "width and thickness differ from the old mesh: meshSizeStuds in WeaponDefs.luau must change at wiring"})

FLANGE = [(20, 494), (70, 512), (84, 560), (78, 612), (58, 642), (20, 652)]  # (radial s, v), convex


def iron(t):
    return ramp(B.DULL, B.clamp(t))


def build(p):
    with p.part("blade"):
        core = [(22, 470, 0), (34, 492, 0), (40, 556, 0), (36, 622, 0), (26, 646, 0), (15, 664, 0), (0, V_TIP, 0)]
        B.lathe2(p, "core", core, lambda u, v, t, k: iron(0.5 + .3 * u - .15 * (v - 470) / 200 + .06 * B.hn(k, v)), sides=12)
        for i in range(6):
            th = math.radians(60 * i)
            lit = 0.12 * math.cos(th)
            B.prism(p, FLANGE, th, 9, lambda s, v, side, lit=lit: iron(0.42 + .3 * (s / 84) * (1 if side > 0 else .5) + lit
                                                                       + .06 * B.hn(s, v)), f"flange{i}")
        T.lathe(p, "collar", [(28, 466, (.4, .4, .4)), (36, 474, (.7, .6, .5)), (36, 484, (.7, .6, .5)), (28, 492, (.4, .4, .4))],
                lambda u, v, t, k: iron(t[1] + .25 * u - .2), smooth=False, sides=12)
    with p.part("grip"):
        wood = lambda u, v, t, k: (mix(ramp(B.LEATHER, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)  # noqa: E731
                                   if -70 < v < 210 else mix(ramp(B.WOOD, .55 + .3 * u + .05 * B.hn(k, v)), rgb("#1A0C04"), 0))
        prof = [(21, 476, 0), (20, 420, 0), (19, 330, 0), (19, 240, 0)] + B.banded(23, 210, -70, 18, r_end=21) + [(20, -76, 0)]
        T.lathe(p, "haft", prof, wood, groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "cap", [(20, -72, (.4, .4, .4)), (28, -84, (.7, .6, .5)), (30, -100, (.8, .7, .6)), (24, -122, (.6, .5, .4)),
                           (16, -140, (.5, .4, .3)), (1.5, V_END, (.3, .3, .3))],
                lambda u, v, t, k: iron(t[1] + .3 * u), smooth=False, sides=10)
