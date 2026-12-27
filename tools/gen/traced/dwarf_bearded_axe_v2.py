"""Dwarf bearded axe, toy style (eldoria-weapon-toy-dwarf-bearded-axe-v2): replaces row AxeDwarfBearded (v3 spec
eldoria-weapon-dwarf-bearded-axe-v3 gives the Y extents -0.112 / 0.924 m and the envelope u -40 .. 218.5 mm). A two-handed
dwarf axe: a flat-backed iron head whose lower corner hangs down into a long hooked beard, a straight sharp bit with a
brass inlay stripe along it, iron langets down the haft, a brass collar and a spiked brass finial; wooden haft wrapped in
leather at the first hand (-30..150 mm) and the second hand (166..296 mm, v3 gripBandHigh 228 mm). Cutting edge on build -Z
(right in the front view). Trace units are millimetres about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-dwarf-bearded-axe-v2"
V_END, V_TIP = -112.0, 924.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Dwarf toy bearded axe v2 (traced style)", weapon_type="axe", race="dwarf",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-dwarf-bearded-axe-v3", replaces_row="AxeDwarfBearded",
    provenance=A.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; cutting edge (bit) on build -Z (right in the front view), flat poll on +Z; two-handed: second hand on the plain haft band at y = 0.228 m",
    label="toy dwarf-bearded-axe v2", extra_spec={
        **A.second_hand_spec(), "envelopeV3": {"uMm": [-40.0, 218.5], "tolerance": 0.10},
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(430, 120, 150, 9), (460, 90, 190, 14), (500, 50, 212, 17), (550, 0, 204, 19), (610, -36, 190, 20),
            (670, -36, 184, 20), (720, -36, 200, 20), (762, -36, 214, 20), (800, -36, 218, 19), (826, -36, 196, 16)]
COLS = [(0.0, 1.0), (0.22, 1.0), (0.5, .72), (0.76, .4), (0.9, .18), (1.0, .04)]
TONES = [0.25, 0.38, 0.5, 0.62, 0.78, 1.0]


def patch(ci, f, v, u, si, col):
    return B.mix(col, ramp(B.BRASS, 0.55 + 0.2 * (si % 2)), 0.85) if ci == 3 else col


def build(p):
    A.head(p, STATIONS, COLS, TONES, A.IRON, 430, 828, (60, 834, rgb("#E8EEF0")), 5.0, patch=patch)
    with p.part("blade"):
        B.box(p, -62, -30, 600, 700, 24, lambda u, v, side: ramp(A.DARK_IRON, B.clamp(.45 + .2 * (v - 600) / 100 + (.1 if side > 0 else 0))), "poll", bevel=9)
    A.langets(p, 17, 25, 330, 500, 11, A.DARK_IRON, 0.45)
    A.collar(p, 326, 28, 14, B.BRASS)
    prof = [(19, 900, 0), (19, 520, 0), (20, 420, 0), (20, 310, 0)] + B.banded(21, 296, 166, 15, r_end=19) + [(19, 158, 0)] + \
        B.banded(21, 150, -30, 15, r_end=19) + [(19, -40, 0), (22, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], seed=1)
    with p.part("guard"):
        T.lathe(p, "ring", [(22, 858, (.4, .4, .4)), (28, 864, (.7, .6, .5)), (28, 874, (.7, .6, .5)), (20, 880, (.4, .4, .4))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] * .5 + .3 * u + .25)), flat=0.88, smooth=False, sides=10)
        T.lathe(p, "spike", [(15, 880, (.5, .4, .4)), (13, 892, (.7, .6, .5)), (8, 906, (.7, .6, .5)), (1.5, V_TIP, (.9, .8, .7))],
                lambda u, v, t, k: ramp(B.BRASS, B.clamp(t[1] * .6 + .3 * u + .2)), flat=0.88, smooth=True, sides=10)
    A.butt(p, V_END, 20, B.BRASS, [(20, -60, .4), (28, -72, .7), (28, -90, .75), (20, -104, .55)])
    A.check_envelope(p, -40.0, 218.5)
    A.check_second_hand(p)
