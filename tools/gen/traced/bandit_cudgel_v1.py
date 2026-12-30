"""Bandit cudgel, toy style (eldoria-weapon-toy-bandit-cudgel-v1): ORIGINAL design (arsenal B08 sits on the bandit mace,
so this spec carries no arsenalId). A plain thick wooden club: slim wrapped grip, a body swelling to 104 mm across near the
top with a rounded flat end, a pale bark-and-knot painting, a rounded wooden pommel knob. Parts: blade = club body,
grip, pommel; no guard. Length 3.0 studs. Trace units are millimetres about the grip origin; pommel end -100 mm, top
740 mm.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-cudgel-v1"
V_END, V_TIP = -100.0, 740.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy cudgel v1 (traced style, original design)", weapon_type="hammer", race="bandit",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.1, 0.74), provenance=B.PROVENANCE, centre_z=False,
    required_parts=("blade", "grip", "pommel"),
    frame="club axis along Blender +Y (thick end up), body = part blade, no guard part; length 3.0 studs; slightly irregular wooden body (not centred in X/Z)",
    label="toy bandit-cudgel v1", extra_spec={
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

BODY = [(26, 190, 0), (32, 250, 0), (36, 310, 0), (46, 400, 0), (50, 470, 0), (56, 540, 0), (58, 610, 0), (54, 670, 0), (44, 718, 0), (30, 740, 0)]


def bark(u, v, t, k):
    n = B.hn(k, v * 0.03)
    c = ramp(B.WOOD, B.clamp(.46 + .3 * u + .12 * (n - .5) * 2 + .06 * (v - 190) / 550))
    return mix(c, rgb("#1C0E06"), .55 if (k + int(v // 70)) % 5 == 0 and abs(u) < .8 else 0)


def build(p):
    with p.part("blade"):
        B.lathe2(p, "body", BODY, bark, sides=12, wobble=lambda k, v: 1.0 + .16 * (B.hn(k, v * .02) - .5) * 2)
    with p.part("grip"):
        T.lathe(p, "wrap", B.banded(22, 206, -52, 18, r_end=20),
                lambda u, v, t, k: mix(ramp(B.LEATHER, u * .6 - .15), rgb("#140A04"), .7 if t and abs(u) < .7 else 0),
                groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "knob", [(20, -48, (.5, .4, .3)), (30, -58, (.7, .5, .3)), (32, -72, (.8, .6, .4)), (24, -88, (.6, .4, .2)),
                            (1.5, V_END, (.4, .3, .2))],
                lambda u, v, t, k: ramp(B.WOOD, B.clamp(t[1] * .8 + .25 * u)), smooth=True, sides=12)
