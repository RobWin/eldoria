"""Goblin scrap sword v2 (eldoria-weapon-toy-goblin-scrap-v2): ORIGINAL design in the traced, painted style.

The owner's RobelioR sheets show no goblin sword at a usable size, so nothing is traced here. Design: a long cleaver
blade riveted together from mismatched scrap plates (blue-grey, rust brown, dull yellow, dark seams), straight chopped
tip, single-edged; a bolted scrap plate as guard; wire-wrapped wooden grip; a big hex bolt as pommel. Trace units are
millimetres about the grip origin (see _blade4.py). Y extents are those of the replaced v3 spec (-0.070 / +0.658 m).
Cutting edge on build -Z (right edge in the front view).
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _blade4 as K  # noqa: E402
import traced_lib as T  # noqa: E402
from traced_lib import mix, ramp, rgb  # noqa: E402

ASSET_ID = "eldoria-weapon-toy-goblin-scrap-v2"
V_END, V_TIP = -70.0, 658.0
CONFIG = T.Config(
    asset_id=ASSET_ID, name="Goblin toy scrap sword v2 (traced style, original design)", weapon_type="sword",
    race="goblin", v_end=V_END, v_tip=V_TIP, v3_spec="eldoria-weapon-goblin-scrap-sword-v3",
    replaces_row="SwordGoblinScrap", supersedes="eldoria-weapon-toy-goblin-scrap-v1",
    supersedes_note="candidate replacing row SwordGoblinScrap; the local v1 candidate is superseded by this one",
    provenance="original design in the owner-accepted traced style; no goblin sword on the RobelioR sheets",
    centre_z=False,
    frame="blade along Blender +Y (tip up), width along Z, thickness along X; Y extents identical to the replaced v3 spec; single-edged: cutting edge on build -Z, thick spine on +Z",
    label="toy goblin-scrap v2", extra_spec={
        "wiringNote": "width and thickness differ from v3: meshSizeStuds in WeaponDefs.luau must change at wiring"})

# cleaver: spine straight, edge swells to the belly, chopped square tip. Plates are stacked along v:
# (v from, v to, metal ramp name); seams are one dark station between plates
SEAMS = [(144, 160), (244, 260), (344, 360), (444, 460), (554, 570)]  # dark grooves between the six plates
EDGE_R = [(84, 40), (150, 48), (250, 54), (350, 58), (450, 60), (560, 62), (640, 60), (652, 54)]
STATIONS, PLATE_OF, SEAM = [(84, -38, 40, 12)], [0], {}
for _i, (_a, _b) in enumerate(SEAMS):
    # plate edge (13 mm) just before the groove, groove (9 mm, near black), plate edge just after it
    for _v, _h, _pl, _seam in ((_a - 4, 13, _i, False), (_a, 9, _i, True), (_b, 9, _i + 1, True), (_b + 4, 13, _i + 1, False)):
        if _seam:
            SEAM[len(STATIONS)] = .93
        STATIONS.append((_v, -40, T.poly(EDGE_R, _v), _h))
        PLATE_OF.append(_pl)
STATIONS += [(640, -40, 60, 12), (652, -40, 54, 11)]
PLATE_OF += [5, 5]
COLS = [(0.0, .45), (0.16, .9), (0.40, 1.0), (0.64, 1.0), (0.86, .66), (1.0, .26)]
BLUE = [(0.0, "#14181E"), (0.3, "#3C4856"), (0.55, "#6C7C8E"), (0.8, "#A4B4C4"), (1.0, "#DCE8F2")]
BROWN = [(0.0, "#1E1008"), (0.3, "#5A2E14"), (0.55, "#8E4C22"), (0.8, "#C47A3C"), (1.0, "#EEB878")]
YELLOW = [(0.0, "#1E1A0A"), (0.3, "#5C5220"), (0.55, "#908432"), (0.8, "#C4B652"), (1.0, "#F0E8A0")]
GREY = [(0.0, "#161618"), (0.3, "#44444C"), (0.55, "#74747E"), (0.8, "#A8A8B4"), (1.0, "#DCDCE6")]
PLATE_METAL = [BLUE, BROWN, GREY, YELLOW, BLUE, BROWN]
TONES = [0.34, 0.50, 0.72, 0.52, 0.44, 0.86]


def paint(ci, f, v, u, si):
    t = TONES[ci] + 0.08 * (K.hn(ci, si, 3.0) - .5) + (0.14 if PLATE_OF[si] % 2 else 0)
    col = ramp(PLATE_METAL[PLATE_OF[si]], K.clamp(t))
    if si in SEAM:
        col = mix(col, rgb("#120E0C"), SEAM[si])  # seam shadow
    if K.hn(ci + 1, si, 9.0) > 0.7:
        col = mix(col, rgb("#A8501C"), 0.45)  # rust spots
    return col


GUARD_METAL = [(0.0, "#14181E"), (0.3, "#3C4856"), (0.55, "#6C7C8E"), (0.8, "#A4B4C4"), (1.0, "#DCE8F2")]
ARM_ROWS = [(26, 118, 80, 1.0), (56, 116, 80, 1.0), (74, 116, 82, 0.95), (84, 112, 90, 0.6)]
ARM_XS = (12, 20, 20, 12)
ARM_TONES = (0.94, 0.70, 0.46, 0.12)

# wood handle with wire wraps, hex bolt pommel
GRIP = [(24, 92, 0), (26, 84, 0), (26, 50, 0), (26, 46, 1), (26, 42, 0), (26, 14, 0), (26, 10, 1), (26, 6, 0), (26, -18, 0),
        (26, -22, 1), (26, -26, 0), (26, -44, 0), (22, -48, 0)]
WOOD = [(-1.0, "#C69A5E"), (-0.5, "#A67A3E"), (0.0, "#7E5628"), (0.5, "#583814"), (1.0, "#3A220A")]
BOLT = [(0.0, "#1A1A1E"), (0.35, "#52525C"), (0.6, "#84848E"), (0.85, "#B8B8C4"), (1.0, "#EAEAF2")]
POMMEL = [(20, -44, 0.45), (38, -50, 0.62), (40, -60, 0.78), (30, -67, 0.40)]
RIVETS = [(14, 100, 0.9), (-4, 196, .9), (28, 210, .9), (6, 300, .9), (30, 312, .9), (-10, 400, .9), (28, 410, .9), (4, 504, .9), (32, 514, .9), (0, 606, .9)]


def build(p):
    with p.part("blade"):
        K.blade(p, STATIONS, COLS, paint, (-24, V_TIP, rgb("#E6E6EE")))
        for u, v, k in RIVETS:
            K.pyramid(p, (u, v), 10, 10, 13, 23, rgb("#101014"), ramp(BOLT, k + .1), f"rivet{u}_{v}")
    with p.part("guard"):
        for sign in (-1, 1):
            K.arm(p, sign, ARM_ROWS, ARM_XS, ARM_TONES, GUARD_METAL, f"arm{'LR'[sign > 0]}", shift=0.04 if sign < 0 else -0.06)
        K.slab(p, [[(u, 118), (u, 80)] for u in (-30, 0, 30)], [[20, 20]] * 3,
               lambda i, k: ramp(GUARD_METAL, (0.78, 0.5)[k] - 0.06 * i), "hub")
        for u in (-60, 60):
            K.pyramid(p, (u, 99), 8, 8, 20, 26, rgb("#2A2A30"), rgb("#D8D8E4"), f"bolt{u}")
    with p.part("grip"):
        T.lathe(p, "grip", GRIP, lambda u, v, t, k: mix(ramp(WOOD, u), rgb("#BCBCC8"), .55 if t and abs(u) < .6 else 0),
                groove=3, sides=12)
    with p.part("pommel"):
        T.lathe(p, "pommel", POMMEL + [(1.5, V_END, 0.3)],
                lambda u, v, t, k: ramp(BOLT, K.clamp(t + .28 * u)), 1.0, smooth=False, sides=6)
