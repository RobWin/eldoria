"""Undead grave sword v2 (eldoria-weapon-toy-undead-grave-v2): ORIGINAL design in the traced, painted style.

The owner's RobelioR sheets show no skeleton or undead sword at a usable size (the creature kit has a tiny skeleton), so
nothing is traced here. Design: a long hand-and-a-half blade of grave-green corroded steel with a pale bone-white
edge and a dark fuller, a bone guard with two long up-curved horns and a skull-like centre boss with a green gem, a
dark cloth-wrapped grip with bone rings and a round bone pommel. Trace units are millimetres about the grip origin
(see _blade4.py). Y extents are those of the replaced v3 spec (-0.158 / +0.962 m), guard span 0.30 m as in v3.
Double-edged, symmetric in Z (centre_z true).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import gem_colour, mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-undead-grave-v2"
V_END, V_TIP = -158.0, 962.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Undead toy grave sword v2 (traced style, original design)", weapon_type="sword",
    race="undead", v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-undead-grave-sword-v3",
    replaces_row="SwordUndeadGrave", supersedes="eldoria-weapon-toy-undead-grave-v1",
    supersedes_note="candidate replacing row SwordUndeadGrave; the local v1 candidate is superseded by this one",
    provenance="original design in the owner-accepted traced style; no undead sword on the RobelioR sheets",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; bbox centred in X and Z; double-edged, symmetric; hand-and-a-half",
    label="toy undead-grave v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# blade: (v, uL, uR, h); symmetric, nicked on both edges, flat pyramid-ish tip
HW = 40
STATIONS = [(86, -34, 34, 13), (140, -36, 36, 14), (200, -HW, HW, 14), (330, -HW, HW, 14), (336, -HW, HW - 7, 14),
            (360, -HW + 3, HW - 7, 14), (368, -HW + 3, HW, 14), (520, -HW + 2, HW, 14), (528, -HW + 8, HW, 14),
            (556, -HW + 8, HW - 2, 14), (564, -HW + 2, HW - 2, 14), (700, -HW + 2, HW - 3, 13), (780, -34, 32, 12),
            (860, -22, 20, 10), (920, -9, 8, 7)]
COLS = [(0.0, .30), (0.10, .70), (0.24, 1.0), (0.38, .62), (0.50, .50), (0.62, .62), (0.76, 1.0), (0.90, .70), (1.0, .30)]
STEEL = [(0.0, "#0E1A18"), (0.22, "#2C4A44"), (0.45, "#587C70"), (0.68, "#8FB0A0"), (0.86, "#C4DAC8"), (1.0, "#F0F8EC")]
TONES = [0.84, 0.66, 0.62, 0.30, 0.10, 0.26, 0.50, 0.40, 0.74]
RUNE = [(0.0, "#0A2A1A"), (0.4, "#2C8C4C"), (0.7, "#6CD88A"), (1.0, "#D8FFE0")]
PAINT_BASE = K.painter(STEEL, TONES, 86, 920, grad=0.12, noise=0.07, seed=4.0, rust=("#4C5A2C", 0.7, 0.72))


def paint(ci, f, v, u, si):
    col = PAINT_BASE(ci, f, v, u, si)
    if ci == 4 and si % 3 != 0:  # glowing rune notches down the fuller
        return ramp(RUNE, K.clamp(0.25 + 0.6 * K.hn(ci, si, 8.0)))
    return col


# guard: bone horns curving up, skull boss
BONE = [(0.0, "#2A2418"), (0.25, "#6A5E44"), (0.5, "#A29878"), (0.75, "#D2C8A4"), (1.0, "#F6F0D8")]
ARM_ROWS = [(40, 128, 84, 1.0), (80, 124, 84, 1.0), (116, 132, 90, 0.95), (140, 156, 108, 0.8), (150, 196, 146, 0.5)]
ARM_XS = (13, 22, 24, 22, 12)
ARM_TONES = (0.95, 0.78, 0.55, 0.32, 0.10)
GEM = [(0.0, "#0A3A18"), (0.4, "#2C9C4C"), (0.7, "#74E08C"), (1.0, "#E8FFE8")]

# grip: dark cloth, bone rings; pommel: round bone skull-ball
GRIP = [(24, 90, 0), (26, 82, 0), (26, 40, 0), (30, 34, 1), (26, 28, 0), (26, -20, 0), (30, -26, 1), (26, -32, 0),
        (26, -86, 0), (30, -92, 1), (26, -98, 0), (26, -112, 0), (23, -118, 0)]
CLOTH = [(-1.0, "#4A4A3C"), (-0.5, "#34352A"), (0.0, "#24251C"), (0.5, "#181910"), (1.0, "#0E0F08")]
POMMEL = [(24, -114, .30), (36, -122, .62), (42, -134, .78), (38, -146, .56), (20, -155, .36)]


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, paint, (0, V_TIP, rgb("#F8FFF4")))
    with p.part("guard"):
        for sign in (-1, 1):
            K.arm(p, sign, ARM_ROWS, ARM_XS, ARM_TONES, BONE, f"horn{'LR'[sign > 0]}", shift=0.06 if sign < 0 else -0.04)
        K.slab(p, [[(u, 130), (u, 84)] for u in (-42, 0, 42)], [[26, 26]] * 3,
               lambda i, k: ramp(BONE, (0.80, 0.52)[k] - 0.05 * i), "boss")
        K.pyramid(p, (0, 108), 20, 22, 26, 38, rgb("#0A3A18"), ramp(GEM, 0.9), "gem")
    with p.part("grip"):
        T.lathe(p, "grip", GRIP,
                lambda u, v, t, k: ramp(BONE, K.clamp(0.55 - .22 * u)) if t else ramp(CLOTH, u), sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, .3)],
                lambda u, v, t, k: ramp(BONE, K.clamp(t + .3 * u - (.25 if v < -144 else 0))), 1.0, smooth=False, sides=10)
