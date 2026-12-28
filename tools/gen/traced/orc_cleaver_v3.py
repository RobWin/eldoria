"""Orc iron cleaver, toy style (eldoria-weapon-toy-orc-cleaver-v3): third draft for row AxeOrcCleaver, 3.30 studs (v2: 4.47; v2 stays as it is). Y extents
-0.212 / 0.712 m. The head starts at 394 mm; the spine and teeth stay inside u 126 mm (v2 reached 140 mm, over the one-handed span). A one-handed hacking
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

ASSET_ID = "eldoria-weapon-toy-orc-cleaver-v3"
V_END, V_TIP = -212.0, 712.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Orc toy iron cleaver v3 (traced style)", weapon_type="axe", race="orc",
    v_end=V_END, v_tip=V_TIP, y_extent=(-0.212, 0.712), v3_spec="eldoria-weapon-cleaver-v3", replaces_row="AxeOrcCleaver",
    provenance=("original design in the owner-accepted traced toy style (chunky, painted vertex-colour gradients) for the "
                "arsenal row AxeOrcCleaver; no drawing of a cleaver on the owner's private design sheets was traced or "
                "followed: the slab outline, the spine teeth, the rivets and the colours are an original construction; "
                "the Y extents and the envelope follow the v3 spec eldoria-weapon-cleaver-v3"),
    centre_z=False, edge_build_axis="+Z", supersedes="eldoria-weapon-toy-orc-cleaver-v2",
    supersedes_note="v3: 3.3 studs, head starts at 1.4 studs, spine inside the one-handed span, haft x1.4",
    frame="haft along Blender +Y (point up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; CUTTING EDGE on build +Z (left in the front view, as in the v3 spec; WeaponGrips gripRollDeg 180 depends on it), thick spine with teeth on build -Z; one-handed",
    label="toy orc-cleaver v3", extra_spec={
        "drawing": {"followed": False, "note": "no sheet drawing of a cleaver followed"}, "edgeBuildAxis": "+Z", "edgeNote": "cutting edge on build +Z exactly like eldoria-weapon-cleaver-v3 (WeaponGrips AxeOrcCleaver gripRollDeg = 180 relies on it); the generic dimensionGates.gripPosY note names the same axis through Config.edge_build_axis",
        "hands": 1,
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

_S = [(330, -30, 60, 17), (380, -120, 90, 19), (430, -196, 104, 22), (480, -218, 112, 26), (560, -216, 114, 30),
      (700, -218, 114, 32), (840, -216, 112, 30), (930, -208, 108, 26), (1000, -172, 94, 18)]
KV = (700.0 - 394.0) / (1000.0 - 330.0)  # v2 stations restretched to 394..700, spine to 100 mm, thicker
STATIONS = [(394 + (v - 330) * KV, a * 219.0 / 218.0, b * 100.0 / 114.0, h * 1.5) for v, a, b, h in _S]
COLS = [(0.0, .04), (0.1, .18), (0.25, .5), (0.5, .85), (0.75, 1.0), (1.0, 1.0)]
TONES = [1.0, 0.78, 0.55, 0.4, 0.3, 0.2]
ORC_IRON = [(0.0, "#12100E"), (0.3, "#37332E"), (0.55, "#5E5850"), (0.8, "#8F887A"), (1.0, "#E8E2D0")]


def build(p):
    A.head(p, STATIONS, COLS, TONES, ORC_IRON, 394, 700, (-100, 712, rgb("#EDE8D8")), 8.0, grad=0.06, noise=0.08,
           rust=("#6A3216", 0.4, 0.72))
    with p.part("blade"):
        for v in (508, 572, 636):
            B.prism(p, [(88, v - 24), (122, v), (88, v + 24)], 0.0, 26,
                    lambda s, vv, side: ramp(ORC_IRON, B.clamp(.2 + .5 * (s - 88) / 34 + (.1 if side > 0 else 0))), f"tooth{v}")
        for i, v in enumerate((481, 563, 645)):
            K.pyramid(p, (58, v), 12, 12, 44, 52, rgb("#4A3E2C"), rgb("#C8B890"), f"rivet{i}")
    A.collar(p, 362, 36, 32, A.DARK_IRON, name="collar")
    A.collar(p, 324, 36, 34, B.LEATHER, name="lashing", tone=0.5)
    prof = [(19, 600, 0), (19, 360, 0), (20, 300, 0), (19, 250, 0)] + B.banded(21, 160, -30, 15, r_end=19) + \
        [(19, -40, 0), (20, -130, 0), (23, -140, 0)]
    A.haft(p, prof, [(-30, 160)], wrap=B.LEATHER, seed=5, thick=1.4)
    A.butt(p, V_END, 22, B.BONE, [(22, -140, .4), (32, -152, .7), (34, -178, .8), (26, -200, .6)], sides=8, thick=1.3)
    A.head_report(p, ASSET_ID, A.HARD_1H, V_END, V_TIP)
