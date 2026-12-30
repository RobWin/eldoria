"""Human bastard sword v2 (eldoria-weapon-toy-human-bastard-v2), traced after the owner's RobelioR design sheets.

The sheets are private. The two-handed human sword of the weapons-race-kit is the third (tallest) sword of the top
"Menschen" row (about 15 x 60 px at source, looked at on a 10x upscale; the second sword of the detail row is its
counterpart): a long straight flat blade with ONE slanted chisel cut across the top, a straight crossbar with
drooping ends and a small teal gem, a short brown grip and a round pommel. The crop shows no further detail, so the
inlay line, ricasso sleeve, ferrule and red pommel gem below are original additions, not traced. The sheet has no
sheet-wide "bastard"; the grip here stays hand-and-a-half (v3 Y extents kept). Trace unit = 1 mm (v = y in mm, u =
width, x = half thickness); pommel end v = -214.6, blade tip v = 989 (Y extents of bastard sword v3).

Design (different from the arming sword and the longsword): straight blade 0.14 m wide with a chisel point, dark
inlay line, gold ricasso sleeve, chunky crossguard 0.37 m wide with drooping ends, long diagonal-wrapped grip with a
gold ferrule, flat wheel pommel with a red gem. Thickness is estimated.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import _kit_human as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import gold, mix, poly, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-human-bastard-v2"
V_END, V_TIP = -214.6, 989.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Human toy bastard sword v2 (traced)", weapon_type="sword", race="human",
    v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-bastard-sword-v3", replaces_row="SwordHumanBastard",
    supersedes_note="candidate replacing row SwordHumanBastard (bastard sword v3)",
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; double-edged, chisel point, hand-and-a-half (two-handed on the sheet) grip",
    label="toy human-bastard v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

VC = 108  # guard centre (gem)
# ================================================================ blade
ROWS = [92, 150, 210, 300, 500, 640, 820, 920]
HALF = [(92, 62), (210, 70), (920, 70)]
TIP_V0 = 920  # chisel point: one slanted cut across the top (sheet 2H, long flat blade)
COLS = [("OL", -1.0), ("BL", -0.55), ("RL", -0.07), ("RR", 0.07), ("BR", 0.55), ("OR", 1.0)]
H = {"OL": 5, "BL": 12, "RL": 15, "RR": 15, "BR": 12, "OR": 5}
INLAY = [(92, "#C8C6D4"), (200, "#C8C6D4"), (232, "#46527C"), (640, "#56628E"), (700, "#B6B4C6")]
INLAY_R = [(92, "#76748A"), (200, "#76748A"), (232, "#2E3858"), (640, "#38426A"), (700, "#7E7C92")]
PAINT = {
    "OL": [(92, "#B2B0C0"), (210, "#D4D2E0"), (989, "#FAFAFF")],
    "BL": [(92, "#9896A8"), (210, "#BDBBCB"), (989, "#E4E2F0")],
    "RL": INLAY, "RR": INLAY_R,
    "BR": [(92, "#5C5A6C"), (210, "#76748A"), (989, "#A6A4BA")],
    "OR": [(92, "#444254"), (210, "#585668"), (989, "#8C8AA2")],
}


def edge(v):
    w = poly(HALF, v) if v <= TIP_V0 else poly(HALF, TIP_V0) * (V_TIP - v) / (V_TIP - TIP_V0)
    return -w, w


def height(n, v):
    return H[n] * (1.0 if v <= TIP_V0 else 0.40 + 0.60 * (V_TIP - v) / (V_TIP - TIP_V0))


# ================================================================ guard: wide bar sweeping up, gold sleeve on the blade base
# (u, centre offset up, half height) about VC
ARM = [(0, 0, 28), (40, 0, 20), (95, 0, 18), (135, -2, 20), (156, -6, 26), (170, -10, 30), (180, -12, 26), (186, -14, 12)]
ARM_F = (-1.0, -0.6, -0.2, 0.2, 0.6, 1.0)  # section points as fraction of the half height, top down is reversed below
ARM_X = (11, 19, 23, 23, 19, 11)
ARM_TONE = (1.0, .88, .62, .44, .30, .04)
ARM_XM = [1.0, 1.0, .95, .95, 1.0, 1.2, 1.2, .6]


def build_arm(p, sign):
    shift = 0.06 if sign < 0 else -0.06
    stations, xs = [], []
    for (u, c, hh), xm in zip(ARM, ARM_XM):
        stations.append([(sign * u, VC + c - hh * f) for f in ARM_F[::-1]][::-1])
        xs.append([x * xm for x in ARM_X])
    K.slab(p, stations, xs, lambda i, k: gold(ARM_TONE[k] + shift - 0.05 * i / len(ARM)), f"arm{'LR'[sign > 0]}")


def build_sleeve(p):
    top = {-52: 156, 0: 190, 52: 156}
    stations = [[(u, VC - 14), (u, t)] for u, t in top.items()]
    K.slab(p, stations, [(11, 11), (19, 19), (11, 11)], lambda i, k: gold(.78 - .2 * k + (.1 if i == 0 else -.1 if i == 2 else 0)),
           "sleeve")


# ================================================================ grip, ferrule, pommel wheel
COLLAR = [(24, 94, .50), (27, 88, .58), (27, 80, .34), (24, 74, .10)]
GRIP = dict(r=20, v_top=76, v_bot=-148, pitch=112, depth=2.6)
FERRULE = [(22, -146, .30), (26, -150, .60), (26, -155, .40), (21, -159, .10)]
WHEEL = [(12, -158, (.80, .50, .20)), (34, -164, (.95, .74, .50)), (44, -176, (.99, .84, .60)), (46, -188, (.92, .68, .42)),
         (44, -200, (.80, .56, .28)), (34, -209, (.64, .44, .16))]
WHEEL_FLAT = 0.6
WHEEL_GEM_V = -187


def build(p):
    with p.part("blade"):
        K.blade(p, ROWS, COLS, edge, height, PAINT, V_TIP, 58)
    with p.part("guard"):
        build_arm(p, -1)
        build_arm(p, 1)
        build_sleeve(p)
        K.gem(p, (0, VC), 30, 22, K.TEAL, "gem")
    with p.part("grip"):
        T.lathe(p, "collar", COLLAR, lambda u, v, t, k: gold(t - .22 * u))
        K.wrap_grip(p, "grip", **GRIP)
        T.lathe(p, "ferrule", FERRULE, lambda u, v, t, k: gold(t - .22 * u))
    with p.part("pommel"):
        T.lathe(p, "pommel", WHEEL + [(1.5, V_END, (.4, .3, .1))],
                lambda u, v, t, k: gold(poly([(-1, t[0]), (-.3, t[1]), (.38, t[1]), (.71, t[2]), (1, t[2] + .06)], u)),
                WHEEL_FLAT, smooth=False)
        K.gem(p, (0, WHEEL_GEM_V), 17, 28.5, K.RED, "pgem")
