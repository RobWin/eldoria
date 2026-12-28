"""Orc iron cleaver, toy style (eldoria-weapon-toy-orc-cleaver-v2): replaces row AxeOrcCleaver (v3 spec
eldoria-weapon-cleaver-v3 gives the Y extents -0.212 / 1.04 m and the envelope u -218.5 .. 121.2 mm). A one-handed hacking
cleaver: a huge slab of dark iron, thick and ribbed along the spine (three spiked teeth, three rivets), tapering to a long
straight sharp edge with a hooked lower corner and a clipped, pointed top; hide lashing and an iron collar at the root, a
wrapped wooden haft and a heavy bone-pale butt knob. CUTTING EDGE ON BUILD +Z (left in the front view), exactly like the v3
spec: WeaponGrips AxeOrcCleaver gripRollDeg = 180 depends on it. Millimetres about the grip origin, u = -build Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _axe as A  # noqa: E402
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-orc-cleaver-v2"
V_END, V_TIP = -212.0, 1040.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy iron cleaver v2 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-cleaver-v3", replaces_row="AxeOrcCleaver",
    provenance=("original design in the owner-accepted traced toy style (chunky, painted vertex-colour gradients) for the "
                "arsenal row AxeOrcCleaver; no drawing of a cleaver on the owner's private design sheets was traced or "
                "followed: the slab outline, the spine teeth, the rivets and the colours are an original construction; "
                "the Y extents and the envelope follow the v3 spec eldoria-weapon-cleaver-v3"),
    centre_z=False, edge_build_axis="+Z",
    frame="haft along Blender +Y (point up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; CUTTING EDGE on build +Z (left in the front view, as in the v3 spec; WeaponGrips gripRollDeg 180 depends on it), thick spine with teeth on build -Z; one-handed",
    label="toy orc-cleaver v2", extra_spec={
        "drawing": {"followed": False, "note": "no sheet drawing of a cleaver followed"}, "edgeBuildAxis": "+Z", "edgeNote": "cutting edge on build +Z exactly like eldoria-weapon-cleaver-v3 (WeaponGrips AxeOrcCleaver gripRollDeg = 180 relies on it); the generic dimensionGates.gripPosY note names the same axis through Config.edge_build_axis",
        "envelopeV3": {"uMm": [-218.5, 121.2], "tolerance": 0.10}, "hands": 1,
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

STATIONS = [(330, -30, 60, 17), (380, -120, 90, 19), (430, -196, 104, 22), (480, -218, 112, 26), (560, -216, 114, 30),
            (700, -218, 114, 32), (840, -216, 112, 30), (930, -208, 108, 26), (1000, -172, 94, 18)]
COLS = [(0.0, .04), (0.1, .18), (0.25, .5), (0.5, .85), (0.75, 1.0), (1.0, 1.0)]
TONES = [1.0, 0.78, 0.55, 0.4, 0.3, 0.2]
ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8F887A"), (1.0, "#E8E2D0")]


def build(p):
    A.head(p, STATIONS, COLS, TONES, ORC_IRON, 330, 1000, (-100, 1040, rgb("#EDE8D8")), 8.0, grad=0.06, noise=0.08,
           rust=("#6A3216", 0.4, 0.72))
    with p.part("blade"):
        for v in (580, 720, 860):
            B.prism(p, [(96, v - 34), (140, v), (96, v + 34)], 0.0, 15,
                    lambda s, vv, side: ramp(ORC_IRON, B.clamp(.2 + .5 * (s - 96) / 44 + (.1 if side > 0 else 0))), f"tooth{v}")
        for i, v in enumerate((520, 700, 880)):
            K.pyramid(p, (66, v), 12, 12, 29, 36, rgb("#4A3E2C"), rgb("#C8B890"), f"rivet{i}")
    A.collar(p, 300, 27, 32, A.DARK_IRON, name="collar")
    A.collar(p, 262, 27, 34, B.LEATHER, name="lashing", tone=0.5)
    prof = [(19, 900, 0), (19, 360, 0), (20, 300, 0), (19, 250, 0)] + B.banded(21, 160, -30, 15, r_end=19) + \
        [(19, -40, 0), (20, -130, 0), (23, -140, 0)]
    A.haft(p, prof, [(-30, 160)], wrap=B.LEATHER, seed=5)
    A.butt(p, V_END, 22, B.BONE, [(22, -140, .4), (32, -152, .7), (34, -178, .8), (26, -200, .6)], sides=8)
    A.check_envelope(p, -218.5, 121.2)
