"""Goblin rusty shortsword v2 (eldoria-weapon-toy-goblin-rusty-v2): ORIGINAL design in the traced, painted style.

The owner's RobelioR sheets show no goblin sword at a usable size (the creature kit only shows a goblin with a tiny
weapon), so nothing is traced here. Design: a short, broad, single-edged blade, pitted and orange with rust, nicked
along the cutting edge, tip bent over to the back; crude bent iron crossguard; rag-wrapped grip with a knot; a stub
pommel. Colours follow the grey/orange/olive goblin palette of the creature kit. Trace units are millimetres about the
grip origin (see _blade4.py). Y extents are those of the replaced v3 spec (-0.086 / +0.586 m). Cutting edge on build -Z
(right edge in the front view), thick spine on +Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-goblin-rusty-v2"
V_END, V_TIP = -86.0, 586.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Goblin toy rusty shortsword v2 (traced style, original design)", weapon_type="sword",
    race="goblin", v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-goblin-rusty-shortsword-v3",
    replaces_row="SwordGoblinRusty", supersedes="eldoria-weapon-toy-goblin-rusty-v1",
    supersedes_note="candidate replacing row SwordGoblinRusty; the local v1 candidate is superseded by this one",
    provenance="original design in the owner-accepted traced style; no goblin sword on the RobelioR sheets",
    centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; single-edged: nicked cutting edge on build -Z, thick spine on +Z",
    label="toy goblin-rusty v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# (v, uL, uR, h): broad leaf, nicks on the right (cutting) edge, tip bent to the spine side
STATIONS = [(84, -34, 36, 12), (130, -36, 42, 13), (190, -38, 50, 13), (250, -40, 56, 14), (300, -40, 58, 14),
            (330, -40, 50, 14), (352, -40, 58, 14), (400, -39, 57, 14), (430, -38, 48, 14), (452, -38, 56, 14),
            (500, -36, 50, 13), (540, -36, 32, 12), (566, -40, 8, 10)]
COLS = [(0.0, .45), (0.14, .9), (0.34, 1.0), (0.52, .78), (0.72, 1.0), (0.90, .62), (1.0, .24)]
IRON = [(0.0, "#1C1A1A"), (0.25, "#4A4540"), (0.5, "#7A736A"), (0.72, "#A39B8C"), (1.0, "#D8D0BE")]
TONES = [0.34, 0.50, 0.70, 0.40, 0.60, 0.44, 0.82]
PAINT = K.painter(IRON, TONES, 84, 566, grad=0.10, noise=0.07, seed=7.0, rust=("#B2501C", 0.85, 0.38))

# guard: a bent, hammered iron strip
GUARD_METAL = [(0.0, "#1A1210"), (0.3, "#46301E"), (0.6, "#7C5232"), (0.85, "#A87848"), (1.0, "#D0A878")]
ARM_ROWS = [(30, 116, 80, 1.0), (56, 112, 78, 1.0), (76, 122, 84, 0.9), (88, 146, 106, 0.6)]
ARM_XS = (12, 18, 18, 12)
ARM_TONES = (0.92, 0.66, 0.40, 0.10)

# grip: dirty rag wrap, knots; pommel: stub
GRIP = [(23, 92, 0), (26, 84, 0), (26, 54, 0), (28, 49, 1), (26, 44, 0), (26, 12, 0), (28, 7, 1), (26, 2, 0), (26, -28, 0),
        (28, -33, 1), (26, -38, 0), (26, -58, 0), (23, -64, 0)]
RAG = [(-1.0, "#8A8C54"), (-0.5, "#6C6E3E"), (0.0, "#52542E"), (0.5, "#3A3C20"), (1.0, "#262812")]
POMMEL = [(24, -60, (.42, .34, .24)), (34, -68, (.62, .48, .30)), (36, -76, (.72, .56, .36)), (22, -83, (.5, .38, .2))]


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, PAINT, (-30, V_TIP, rgb("#E8E0D0")))
    with p.part("guard"):
        for sign in (-1, 1):
            K.arm(p, sign, ARM_ROWS, ARM_XS, ARM_TONES, GUARD_METAL, f"arm{'LR'[sign > 0]}", shift=0.06 if sign < 0 else -0.04)
        K.slab(p, [[(u, 120), (u, 80)] for u in (-34, 0, 34)], [[19, 19]] * 3,
               lambda i, k: ramp(GUARD_METAL, (0.8, 0.5)[k] - 0.06 * i), "hub")
        K.pyramid(p, (0, 100), 14, 16, 19, 30, rgb("#3A2A18"), rgb("#C09050"), "stud")
    with p.part("grip"):
        T.lathe(p, "grip", GRIP, lambda u, v, t, k: mix(ramp(RAG, u), rgb("#14160A"), .7 if t and abs(u) < .6 else 0),
                groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, (.3, .2, .1))],
                lambda u, v, t, k: ramp(GUARD_METAL, K.clamp(t[1] + .25 * u)), 1.0, smooth=False, sides=8)
