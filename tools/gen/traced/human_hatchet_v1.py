"""Human hatchet, toy style (eldoria-weapon-toy-human-hatchet-v1): ORIGINAL design, replaces row AxeHumanHatchet (v3 spec
eldoria-weapon-hatchet-v3 gives the Y extents -0.112 / 0.672 m). A chunky one-handed hatchet: flat-backed steel head with a
broad rounded bit and pointed beard and toe, a dark iron collar under it, a gently swelling oval wooden haft with a wrapped
leather grip and a wooden butt knob. Cutting edge on build -Z (right in the front view). Trace units are millimetres
about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-hatchet-v1"
V_END, V_TIP = -112.0, 672.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy hatchet v1 (traced style, original design)", weapon_type="axe", race="human",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-hatchet-v3", replaces_row="AxeHumanHatchet",
    provenance=B.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (head up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; cutting edge (bit) on build -Z, flat poll on +Z",
    label="toy human-hatchet v1", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# (v, uL, uR, h): poll flat at u = -28 around the eye, beard and toe sweep out to the bit on the right (cutting edge)
STATIONS = [(452, 56, 72, 12), (470, 38, 100, 16), (495, 10, 118, 20), (525, -28, 126, 22), (585, -28, 126, 22),
            (615, 2, 116, 20), (636, 30, 98, 16), (652, 48, 68, 12)]
COLS = [(0.0, 1.0), (0.25, 1.0), (0.55, .75), (0.85, .38), (1.0, .12)]
TONES = [0.22, 0.4, 0.5, 0.7, 0.95]
PAINT = K.painter(B.STEEL, TONES, 452, 656, grad=0.10, noise=0.07, seed=4.0)


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (58, 654, rgb("#EEF4F6")))
    with p.part("guard"):
        T.lathe(p, "collar", [(23, 438, (.4, .4, .4)), (29, 446, (.7, .6, .5)), (29, 462, (.7, .6, .5)), (22, 470, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .15)), flat=0.85, smooth=False, sides=10)
    with p.part("grip"):
        def col(u, v, t, k):
            if -30 < v < 150:
                return mix(ramp(B.LEATHER, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
            return ramp(B.WOOD, .55 + .3 * u + .05 * B.hn(k, v * .05))
        prof = [(19, 672, 0), (19, 600, 0), (22, 470, 0), (19, 380, 0), (17, 260, 0), (17, 160, 0)] + B.banded(20, 150, -30, 15, r_end=18) + \
               [(18, -40, 0), (22, -66, 0)]
        T.lathe(p, "haft", prof, col, flat=0.82, groove=2.5, sides=12)
    with p.part("pommel"):
        T.lathe(p, "knob", [(20, -60, (.5, .4, .3)), (30, -76, (.8, .6, .4)), (30, -92, (.8, .6, .4)), (20, -106, (.6, .5, .4)),
                            (1.5, V_END, (.4, .3, .3))],
                lambda u, v, t, k: ramp(B.WOOD, B.clamp(t[1] * .8 + .25 * u + .1)), flat=0.82, smooth=False, sides=12)
