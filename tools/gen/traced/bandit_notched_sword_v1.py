"""Bandit notched shortsword, toy style (eldoria-weapon-toy-bandit-notched-sword-v1): ORIGINAL design for arsenal row B02
(cheap blade with chips, wrapped grip; target length 3.2 studs).

A straight, double-edged cheap blade (72 mm wide, short sharp taper) bitten by four chips along its edges, blotched with
rust and dull grey-blue steel, tip slightly off centre. Bent iron crossguard made of four angled bars, grip wrapped in dark
cloth cord, iron peen nut as pommel. Differs from the goblin rusty sword (single edge, orange rust) by the double-edged
straight cheap blade and the chips. Trace units are millimetres about the grip origin; pommel end -100 mm, tip 796 mm.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-notched-sword-v1"
V_END, V_TIP = -100.0, 796.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy notched shortsword v1 (traced style, original design)", weapon_type="sword",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(-0.1, 0.796), provenance=B.PROVENANCE, centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; length 3.2 studs of arsenal row B02 (pommel end -0.10 m, tip 0.796 m); straight double-edged blade with six chips, tip slightly off centre toward -Z",
    label="toy bandit-notched v1", extra_spec={
        "arsenalId": "B02", "arsenalLengthStuds": 3.2,
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

HW = [(105, 28), (150, 32), (300, 36), (520, 36), (660, 33), (730, 22), (770, 9)]
CHIPS = [(250, 1, 12), (430, -1, 13), (570, 1, 10), (650, -1, 10)]  # (v, side, depth)
BASE = [105, 150, 200, 280, 360, 440, 520, 600, 690, 740, 775]


def stations():
    vs = sorted(set(BASE + [v + d for v, _, _ in CHIPS for d in (-12, -6, 0, 6, 12)]))
    out = []
    for v in vs:
        l = r = poly(HW, v)
        for c, side, depth in CHIPS:
            dip = max(0.0, 1.0 - abs(v - c) / 12.0) * depth
            if side > 0:
                r -= dip
            else:
                l -= dip
        out.append((v, -l, r, 13))
    return out


COLS = [(0.0, .2), (0.18, .75), (0.5, 1.0), (0.82, .75), (1.0, .2)]
TONES = [0.85, 0.42, 0.62, 0.38, 0.8]
PAINT = K.painter(B.STEEL, TONES, 105, 775, grad=0.10, noise=0.06, seed=21.0, rust=("#8A4A24", 0.45, 0.72))
IRON = [(0.0, "#141210"), (0.4, "#34302C"), (0.7, "#5A544C"), (1.0, "#8A8478")]


def iron(u, v, side):
    return ramp(IRON, B.clamp(0.55 - 0.3 * side * u / 100 + 0.2 * B.hn(u, v)))


def build(p):
    with p.part("blade"):
        K.blade(p, stations(), COLS, PAINT, (-5, V_TIP, rgb("#E4E8E6")))
    with p.part("guard"):
        for sg in (1, -1):
            B.prism(p, [(0, 96), (0, 114), (58, 110), (58, 92)], 0.0 if sg > 0 else 3.14159265, 11, iron, f"armIn{sg}")
            B.prism(p, [(58, 92), (58, 110), (104, 96), (104, 80)], 0.0 if sg > 0 else 3.14159265, 11, iron, f"armOut{sg}")
    with p.part("grip"):
        cloth = [(-1.0, "#7A5E3A"), (-0.4, "#54402A"), (0.2, "#3A2C1C"), (0.7, "#241A10"), (1.0, "#160E08")]
        T.lathe(p, "cord", B.banded(21, 94, -56, 12, r_end=19),
                lambda u, v, t, k: mix(ramp(cloth, u), rgb("#0E0804"), .7 if t and abs(u) < .7 else 0), groove=2.5, sides=12)
    with p.part("pommel"):
        T.lathe(p, "nut", [(16, -54, (.4, .4, .4)), (30, -62, (.7, .6, .5)), (33, -72, (.8, .7, .6)), (26, -84, (.6, .5, .4)),
                           (1.5, V_END, (.3, .3, .3))],
                lambda u, v, t, k: ramp(IRON, B.clamp(t[1] + .3 * u)), smooth=False, sides=8)
