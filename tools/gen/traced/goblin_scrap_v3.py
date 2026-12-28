"""Goblin scrap cleaver-falchion v3 (eldoria-weapon-toy-goblin-scrap-v3): ORIGINAL design in the traced, painted style, a
redraw of the v2 plate-patchwork sword (v2 stays untouched). The owner found v2 a stack of coloured stripes. v3 is ONE worn blade:
a lopsided cleaver-falchion, narrow at the guard (44 mm), swelling to a belly in the upper third (150 mm), a slanted clipped point,
three real notches chewed into the edge, a barbed hook on the spine, mostly dull dark iron with ONE diagonal rust patch held by four
rivets (the "Abgenutzt" worn rarity of the owner's weapon rarity sheet is the mood: no sheet drawing was traced), a bent lopsided
guard (left arm drooping, right arm kinked up and short) and a dirty rag-wrapped grip with a dull iron bolt as pommel.
Same Y extents (-0.070 / +0.658 m) and the same grip origin and hand clearance as v2. Millimetres about the grip origin
(see _blade4.py). Cutting edge on build -Z (right edge in the front view), spine with the hook on +Z.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _bandit as B  # noqa: E402
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-goblin-scrap-v3"
V_END, V_TIP = -70.0, 658.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Goblin toy scrap cleaver-falchion v3 (traced style, original design)", weapon_type="sword",
    race="goblin", v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-goblin-scrap-sword-v3",
    replaces_row="SwordGoblinScrap", supersedes="eldoria-weapon-toy-goblin-scrap-v2",
    supersedes_note="redraw of the v2 patchwork sword (six coloured plates) as one worn dull-iron cleaver-falchion with notches, spine hook and one rust patch; v2 stays as it is",
    provenance="original design in the owner-accepted traced style; no goblin sword on the RobelioR sheets, the mood follows the worn (Abgenutzt) rarity row of the creatures weapon sheets, nothing was traced",
    centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; single-edged: cutting edge on build -Z, spine with the hook on +Z",
    label="toy goblin-scrap v3", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# ---- outline: (v, u) polylines; u > 0 is the edge side (build -Z)
SPINE = [(84, -32), (200, -36), (400, -40), (560, -36), (630, -30), (652, -18)]
EDGE = [(84, 38), (140, 46), (220, 60), (300, 80), (380, 106), (450, 132), (520, 154), (570, 160), (600, 148), (625, 112), (645, 62), (652, 26)]
NOTCHES = [(236, 16), (306, 20), (372, 22), (440, 22), (505, 20), (555, 16)]  # (v, depth mm): V notches 18 mm wide
H = 17.0  # half thickness
COLS = [(0.0, .75), (0.05, 1.0), (0.2, 1.0), (0.5, .9), (0.74, .8), (0.81, .46), (0.865, .32), (0.94, .14), (1.0, .04)]
DULL = [(0.0, "#2A2A2E"), (0.3, "#5C5C64"), (0.55, "#90909A"), (0.8, "#C0C0CA"), (1.0, "#F0F0F6")]
TONES = [0.26, 0.40, 0.48, 0.50, 0.50, 0.62, 0.76, 0.88, 0.98]
RUST = ["#2C1208", "#5C260E", "#86400F"]
PATCH_C = (190.0, 320.0)  # diagonal band: v - 1.15 u between these values


def edge(v):
    e = T.poly(EDGE, v)
    for cv, d in NOTCHES:
        e -= d * max(0.0, 1 - abs(v - cv) / 9.0)
    return e


def rows():
    vs = set(range(84, 652, 12)) | {652}
    for cv, _ in NOTCHES:
        vs |= {cv - 9, cv, cv + 9}
    return sorted(vs)


VS = rows()
STATIONS = [(v, T.poly(SPINE, v), edge(v), H) for v in VS]


def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def paint(ci, f, v, u, si):
    col = ramp(DULL, K.clamp(TONES[ci] + 0.07 * (K.hn(ci, si, 3.0) - .5) * 2 - 0.03 * (v - 84) / 570))
    if K.hn(ci + 2, si, 8.0) > 0.88:
        col = mix(col, rgb("#101012"), 0.45)  # dark pitting
    d = v - 1.15 * u
    k = smooth(PATCH_C[0] - 10, PATCH_C[0] + 6, d) * (1 - smooth(PATCH_C[1] - 6, PATCH_C[1] + 10, d))
    d2 = v + 1.3 * u
    k = max(k, smooth(430, 440, d2) * (1 - smooth(500, 512, d2)), smooth(120, 128, v + 0.9 * u) * (1 - smooth(165, 175, v + 0.9 * u)))
    if k > 0 and f < 0.8:  # one diagonal rust patch on the flat face, never on the ground bevel
        rc = ramp([(0.0, RUST[0]), (0.5, RUST[1]), (1.0, RUST[2])], K.clamp(0.35 + 0.8 * (K.hn(ci, si, 11.0) - .3)))
        col = mix(col, rc, 0.95 * k)
    return col


RIVETS = [(-12, 150), (14, 176), (-14, 236), (16, 259), (0, 310), (26, 334), (-10, 420), (34, 452)]
GUARD_METAL = [(0.0, "#161618"), (0.3, "#38383C"), (0.55, "#5C5C62"), (0.8, "#84848A"), (1.0, "#B4B4B8")]
ARM_L = [(30, 120, 78, 1.0), (66, 116, 78, 1.0), (98, 110, 74, 0.95), (128, 100, 58, 0.8), (146, 92, 46, 0.5)]  # drooping
ARM_R = [(30, 120, 78, 1.0), (62, 124, 80, 1.0), (86, 134, 90, 0.9), (102, 146, 104, 0.55)]  # short, kinked up
ARM_XS = (16, 26, 26, 16)
ARM_TONES = (0.9, 0.62, 0.40, 0.12)

# dirty rag grip, dull iron bolt pommel
GRIP = [(24, 92, 0), (26, 84, 0), (26, 50, 0), (26, 46, 1), (26, 42, 0), (26, 14, 0), (26, 10, 1), (26, 6, 0), (26, -18, 0),
        (26, -22, 1), (26, -26, 0), (26, -44, 0), (22, -48, 0)]
RAG = [(0.0, "#2E261A"), (0.4, "#4C4030"), (0.7, "#6E6048"), (1.0, "#8C7C5E")]
POMMEL = [(20, -44, 0.35), (36, -50, 0.5), (38, -60, 0.6), (28, -67, 0.3)]


def rag(u, v, t, k):
    band = int((v + 100) // 13) % 2
    c = ramp(RAG, K.clamp(0.28 + 0.34 * band + 0.18 * u + 0.18 * (K.hn(k, int(v // 13), 6.0) - .5)))
    if v > 84 or v < -40:
        c = mix(c, ramp(DULL, 0.3), 0.6)  # bare iron collar at both ends of the wrapping
    return c


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, paint, (-8, V_TIP, rgb("#BEBEC2")))
        for u, v in RIVETS:
            K.pyramid(p, (u, v), 13, 13, 16, 28, rgb("#18181A"), ramp(DULL, 0.92), f"rivet{u}_{v}")
        # barbed hook on the spine (convex plate overlapping the spine edge)
        B.prism(p, [(-36, 352), (-70, 384), (-88, 404), (-36, 426)][::-1], 0.0, 8,
                lambda s, vv, side: ramp(DULL, K.clamp(.3 + .3 * (-s - 18) / 44 + (.1 if side > 0 else 0))), "hook")
    with p.part("guard"):
        for sign, arm_rows in ((-1, ARM_L), (1, ARM_R)):
            K.arm(p, sign, arm_rows, ARM_XS, ARM_TONES, GUARD_METAL, f"arm{'LR'[sign > 0]}", shift=0.0)
        K.slab(p, [[(u, 118), (u, 80)] for u in (-38, 0, 38)], [[26, 26]] * 3,
               lambda i, k: ramp(GUARD_METAL, (0.7, 0.46)[k] - 0.05 * i), "hub")
        for u, v in ((-84, 98), (68, 100)):
            K.pyramid(p, (u, v), 8, 8, 20, 25, rgb("#18181A"), ramp(DULL, 0.9), f"bolt{u}")
    with p.part("grip"):
        T.lathe(p, "grip", GRIP, rag, groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, 0.3)], lambda u, v, t, k: ramp(DULL, K.clamp(t + .26 * u)), 1.0, smooth=False,
                sides=6)
