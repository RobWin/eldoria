"""Bandit duelling blade, toy style (eldoria-weapon-toy-bandit-duelling-blade-v1): ORIGINAL design for arsenal row B03
(slim blade, cup guard; target length 3.8 studs).

A SLIM but straight, sharply tapering blade (40 mm at the base, diamond section with twin fullers and a bright ridge), a
deep smooth brass-trimmed steel cup guard with a short bar quillon above it, a wire-wrapped dark grip and a brass pear
pommel. Not a crescent: the axis is dead straight. Trace units are millimetres about the grip origin; pommel end -100 mm,
tip 964 mm. Bbox centred in X and Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-duelling-blade-v1"
V_END, V_TIP = -100.0, 964.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy duelling blade v1 (traced style, original design)", weapon_type="sword",
    race="bandit", v_end=V_END, v_tip=V_TIP, y_extent=(-0.1, 0.964), provenance=B.PROVENANCE,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; length 3.8 studs of arsenal row B03 (pommel end -0.10 m, tip 0.964 m); slim straight double-edged blade, cup guard, bbox centred in X and Z",
    label="toy bandit-duelling v1", extra_spec={
        "arsenalId": "B03", "arsenalLengthStuds": 3.8,
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

STATIONS = [(110, -23, 23, 11), (200, -22, 22, 10.5), (400, -18, 18, 10), (600, -14, 14, 8.5), (780, -9, 9, 7), (890, -4, 4, 5),
            (944, -1.5, 1.5, 3)]
COLS = [(0.0, .2), (0.22, .8), (0.4, .55), (0.5, 1.0), (0.6, .55), (0.78, .8), (1.0, .2)]
TONES = [0.9, 0.55, 0.3, 0.95, 0.3, 0.45, 0.8]
PAINT = K.painter(B.STEEL, TONES, 110, 944, grad=0.12, noise=0.04, seed=6.0)


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (0, V_TIP, rgb("#FAFCFD")))
    with p.part("guard"):
        cup = [(104, 90, 1), (104, 97, 1), (100, 116, 0), (90, 140, 0), (73, 161, 0), (52, 177, 0), (27, 187, 0), (16, 192, 0)]
        B.lathe2(p, "cup", cup,
                 lambda u, v, t, k: ramp(B.BRASS, B.clamp(.62 + .3 * u + .1 * (v - 100) / 90)) if t else
                 ramp(B.STEEL, B.clamp(.5 + .3 * u + .18 * (v - 90) / 100)), sides=16)
        B.box(p, -74, 74, 196, 208, 6, lambda u, v, side: ramp(B.BRASS, B.clamp(.55 - .25 * side * u / 74)), "quillon", bevel=4)
    with p.part("grip"):
        wire = [(-1.0, "#5A5A5E"), (-0.4, "#34343A"), (0.2, "#1E1E22"), (0.7, "#101014"), (1.0, "#08080A")]
        T.lathe(p, "wire", B.banded(15, 84, -50, 9, r_end=13),
                lambda u, v, t, k: ramp(B.STEEL, .55 + .2 * u) if t and abs(u) < .7 else ramp(wire, u), groove=1.5, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pear", [(10, -52, (.5, .4, .3)), (22, -60, (.8, .6, .4)), (28, -72, (.9, .7, .5)), (26, -84, (.7, .5, .3)),
                            (14, -94, (.5, .4, .3)), (1.5, V_END, (.4, .3, .2))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] + .25 * u)), smooth=True, sides=12)
