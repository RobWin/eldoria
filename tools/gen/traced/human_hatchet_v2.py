"""Human hatchet, toy style, second draft (eldoria-weapon-toy-human-hatchet-v2): ORIGINAL design (no sheet drawing), replaces
the v1 mesh for row AxeHumanHatchet (v1 stays as it is). Same 2.8 studs and Y extents as v1 / the v3 spec, but the owner found the
toy axes too long with heads too small and hafts too thin: the head now starts exactly at 1.4 studs (392 mm, the lowest v
at which the clearance tests allow a wide head) and fills the haft up to the top, the haft is 1.4x thicker, the head is thicker.
Cutting edge on build -Z (right in the front view) as in v1 (the limit there is z -0.126 m, the bit stays at u 125 mm); the poll on +Z
grew to 50 mm. Millimetres about the grip origin, u = -build Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-hatchet-v2"
V_END, V_TIP = -112.0, 672.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy hatchet v2 (traced style, original design)", weapon_type="axe", race="human",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-hatchet-v3", replaces_row="AxeHumanHatchet",
    supersedes="eldoria-weapon-toy-human-hatchet-v1",
    supersedes_note="v1 head started at 452 mm and was 154 mm wide, 220 mm long, haft radius 17-19 mm; v2 head starts at 392 mm, haft radius x1.4",
    provenance=B.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (head up), width along Z, thickness along X; Y extents identical to v1 and the v3 spec; cutting edge (bit) on build -Z (right in the front view), flat poll on +Z; one-handed",
    label="toy human-hatchet v2", extra_spec={
        "hands": 1, "handsStatus": "as the row AxeHumanHatchet",
        "wiringNote": "width and thickness differ from v1: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# (v, uL, uR, h): v1 stations stretched from 452..652 to 392..664 (poll flat at u = -50, bit at u = 125)
_S = [(452, 56, 72, 12), (470, 38, 100, 16), (495, 10, 118, 20), (525, -28, 126, 22), (585, -28, 126, 22),
      (615, 2, 116, 20), (636, 30, 98, 16), (652, 48, 68, 12)]
KV = (664.0 - 392.0) / (652.0 - 452.0)
STATIONS = [(392 + (v - 452) * KV, (a - 8) * 1.28 if a < 0 else a * 0.9, b * 125.0 / 126.0, h * 1.5)
            for v, a, b, h in _S]
STATIONS[3] = (STATIONS[3][0], -50.0, STATIONS[3][2], STATIONS[3][3])
STATIONS[4] = (STATIONS[4][0], -50.0, STATIONS[4][2], STATIONS[4][3])
COLS = [(0.0, 1.0), (0.25, 1.0), (0.55, .75), (0.85, .38), (1.0, .12)]
TONES = [0.22, 0.4, 0.5, 0.7, 0.95]
PAINT = K.painter(B.STEEL, TONES, 392, 668, grad=0.10, noise=0.07, seed=4.0)


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (58, 666, rgb("#EEF4F6")))
    with p.part("guard"):
        T.lathe(p, "collar", [(30, 368, (.4, .4, .4)), (40, 378, (.7, .6, .5)), (40, 396, (.7, .6, .5)), (30, 406, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.DULL, B.clamp(t[1] + .3 * u - .15)), flat=0.85, smooth=False, sides=10)
    with p.part("grip"):
        def col(u, v, t, k):
            if -30 < v < 150:
                return A.mix(ramp(B.LEATHER, u * .6 - .1), rgb("#140A04"), .7 if t and abs(u) < .7 else 0)
            return ramp(B.WOOD, .55 + .3 * u + .05 * B.hn(k, v * .05))
        prof = [(19, 672, 0), (19, 600, 0), (22, 470, 0), (19, 380, 0), (17, 260, 0), (17, 160, 0)] + B.banded(20, 150, -30, 15, r_end=18) + \
               [(18, -40, 0), (22, -66, 0)]
        T.lathe(p, "haft", [(r * 1.4, v, t) for r, v, t in prof], col, flat=0.82, groove=2.5, sides=12)
    A.butt(p, V_END, 20, B.WOOD, [(20, -60, .5), (30, -76, .8), (30, -92, .8), (20, -106, .6)], sides=12, thick=1.25)
    A.head_report(p, ASSET_ID, A.HARD_1H, V_END, V_TIP)
