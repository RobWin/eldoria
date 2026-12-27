"""Bandit cutlass, toy style (eldoria-weapon-toy-bandit-cutlass-v1): ORIGINAL design for arsenal row B01 (curved blade,
shell guard, wood grip; target length 3.5 studs).

NOT a thin even crescent (the owner rejected that look as a banana): a BROAD blade, 100 mm wide at the belly, only a gentle
sweep (60 mm over 780 mm, tip toward the spine side), a clipped back that swings to a sharp tip, a dark painted fuller
along the spine and a bright worn edge. Fluted brass shell guard (eight flutes), turned wooden grip with groove bands, brass
knob pommel. Single-edged: cutting edge on build -Z (right edge in the front view). Trace units are millimetres about the
grip origin; the pommel end is at -100 mm, the tip at 880 mm (3.5 studs of length with the grip 0.357 studs from the butt).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-bandit-cutlass-v1"
V_END, V_TIP = -100.0, 880.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Bandit toy cutlass v1 (traced style, original design)", weapon_type="sword", race="bandit",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.1, 0.88), provenance=B.PROVENANCE, centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; length 3.5 studs of arsenal row B01 (pommel end -0.10 m, tip 0.88 m); broad gently curved single-edged blade, cutting edge on build -Z, tip swept toward +Z (spine side); shell guard centred on the grip axis",
    label="toy bandit-cutlass v1", extra_spec={
        "arsenalId": "B01", "arsenalLengthStuds": 3.5,
        "wiringNote": "no WeaponDefs row yet; meshSizeStuds must be set from these values at wiring"})

SWEEP = 46.0
EDGE = [(100, 28), (150, 40), (210, 52), (280, 60), (350, 64), (430, 66), (510, 64), (590, 58), (660, 52), (720, 42), (780, 34), (840, 14)]
SPINE = [(100, -28), (300, -34), (600, -34), (660, -30), (720, -22), (780, -12), (840, -3)]


def off(v):
    return -SWEEP * ((v - 100) / 780.0) ** 2


STATIONS = [(v, off(v) + poly(SPINE, v), off(v) + poly(EDGE, v), 15) for v, _ in EDGE]
COLS = [(0.0, .5), (0.1, 1.0), (0.28, .78), (0.42, .78), (0.6, 1.0), (0.85, .55), (1.0, .16)]
TONES = [0.3, 0.52, 0.16, 0.2, 0.55, 0.78, 0.96]
PAINT = K.painter(B.STEEL, TONES, 100, 820, grad=0.14, noise=0.05, seed=9.0)


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (off(V_TIP) + 2, V_TIP, rgb("#F8FBFC")))
    with p.part("guard"):
        B.lathe2(p, "shell", [(18, 94, 0), (104, 96, 0), (110, 108, 1), (100, 128, 0), (76, 148, 0), (44, 162, 0), (20, 170, 0)],
                 lambda u, v, t, k: ramp(B.BRASS, B.clamp(.5 + .25 * u + (.14 if k % 2 else -.1) + (.2 if t else 0)
                                                           - .2 * (v - 94) / 76)),
                 sides=16, wobble=lambda k, v: 1.0 + (0.07 if k % 2 else -0.03) * min(1.0, (v - 94) / 20))
    with p.part("grip"):
        T.lathe(p, "wood", B.banded(22, 92, -52, 20, r_end=20),
                lambda u, v, t, k: mix(ramp(B.WOOD, .5 + .35 * u + .05 * B.hn(k, v)), rgb("#1A0C04"), .6 if t and abs(u) < .7 else 0),
                groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "knob", [(16, -48, (.5, .4, .3)), (28, -56, (.8, .6, .4)), (32, -68, (.9, .7, .5)), (26, -82, (.7, .5, .3)),
                            (14, -94, (.5, .4, .3)), (1.5, V_END, (.4, .3, .2))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] + .25 * u)), smooth=True, sides=12)
