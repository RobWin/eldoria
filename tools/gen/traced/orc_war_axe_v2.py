"""Orc war axe, toy style (eldoria-weapon-toy-orc-war-axe-v2): replaces row AxeOrcWar (v3 spec eldoria-weapon-orc-war-axe-v3
gives the Y extents -0.112 / 0.98 m and the envelope u -155 .. 218.5 mm). A brutal two-handed axe: a heavy dull-iron head with
a double-lobed bit cut by two deep notches (sharp saw-tooth cutting edge), a long backward spike on the poll, hide lashing and
rusted langets, a bone-pale spike finial; wooden haft with a hide wrap at the first hand (-30..150 mm) and the second hand
(166..296 mm, v3 gripBandHigh 228 mm). Cutting edge on build -Z (right in the front view). Millimetres about the grip origin.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-war-axe-v2"
V_END, V_TIP = -112.0, 980.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy war axe v2 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-orc-war-axe-v3", replaces_row="AxeOrcWar",
    provenance=A.PROVENANCE, centre_z=False,
    frame="haft along Blender +Y (spike up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; cutting edge (notched bit) on build -Z (right in the front view), poll spike on +Z; two-handed: second hand on the plain haft band at y = 0.228 m",
    label="toy orc-war-axe v2", extra_spec={
        **A.second_hand_spec(), "envelopeV3": {"uMm": [-155.0, 218.5], "tolerance": 0.10},
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(580, 30, 120, 9), (610, 0, 170, 14), (650, -30, 214, 18), (690, -34, 218, 20), (718, -34, 186, 20),
            (748, -34, 216, 21), (790, -34, 218, 21), (820, -34, 184, 21), (850, -34, 214, 20), (900, -34, 218, 18),
            (940, -34, 190, 14), (962, -34, 130, 9)]
COLS = [(0.0, 1.0), (0.2, 1.0), (0.48, .74), (0.74, .42), (0.9, .18), (1.0, .04)]
TONES = [0.1, 0.2, 0.3, 0.42, 0.62, 0.98]
ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8F887A"), (1.0, "#E0DAC8")]
RUST = ("#6A3216", 0.45, 0.7)
HIDE = B.LEATHER


def build(p):
    A.head(p, STATIONS, COLS, TONES, ORC_IRON, 580, 962, (40, 968, rgb("#E8E6D8")), 7.0, grad=0.08, noise=0.1, rust=RUST)
    with p.part("blade"):  # poll spike pointing back (+Z)
        B.prism(p, [(-26, 730), (-90, 752), (-155, 790), (-92, 800), (-26, 836)], 0.0, 11,
                lambda s, v, side: ramp(ORC_IRON, B.clamp(.45 - .4 * (-s - 26) / 130 + (.12 if side > 0 else 0) + .06 * B.hn(s, v))), "spike")
    A.langets(p, 17, 26, 330, 590, 11, A.DARK_IRON, 0.4)
    A.collar(p, 560, 27, 36, HIDE, name="lashing", tone=0.5, sides=10)
    A.collar(p, 322, 27, 14, B.BONE)
    prof = [(19, 960, 0), (19, 600, 0), (20, 420, 0), (20, 310, 0)] + B.banded(22, 296, 166, 16, r_end=19) + [(19, 158, 0)] + \
        B.banded(22, 150, -30, 16, r_end=19) + [(19, -40, 0), (23, -66, 0)]
    A.haft(p, prof, [(-30, 150), (166, 296)], wood=B.WOOD, wrap=HIDE, seed=3)
    with p.part("guard"):
        T.lathe(p, "bone", [(17, 955, (.5, .4, .4)), (22, 962, (.7, .6, .5)), (20, 968, (.8, .7, .6)), (8, 974, (.9, .8, .7)),
                            (1.5, V_TIP, (1, .9, .8))],
                lambda u, v, t, k: ramp(B.BONE, B.clamp(t[1] * .7 + .3 * u + .2)), flat=0.88, smooth=False, sides=8)
    A.butt(p, V_END, 22, B.BONE, [(21, -60, .4), (30, -74, .7), (31, -90, .75), (22, -104, .55)], sides=8)
    A.check_envelope(p, -155.0, 218.5)
    A.check_second_hand(p)
