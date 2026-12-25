"""Deer (red-deer stag, Eldoria Greenvale / Silverwood wildlife): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/deer.py -- \
    [--out assets/source/creatures-deer-v1.blend] [--spec assets/specs/creatures-deer-v1.json] \
    [--render assets/previews/creatures-deer-v1] [--report FILE] [--threads N]

GLB: `node tools/assets.mjs prepare creatures-deer-v1`. FBX with vertex colours for the Studio import
(git-ignored, root name `Deer`): blender --background --factory-startup --disable-autoexec
assets/source/creatures-deer-v1.blend --python tools/gen/export_vertex_colors.py -- \
assets/export/handoff/deer-color Deer. Roblox reading of FBX vertex colours is unverified.

Same conventions as wolf.py (see wildlife_common.py for the shared QA, spec and render pipeline): one empty
"ROOT | Deer", 12 flat Deer_* meshes with identity transforms baked in rest-pose space, studs in Roblox axes
(front = -Z), 0.28 m per stud. Joint names/order equal CreaturePose.QuadJoints; all four knees flex with
negative X: Knee_F* is the carpus, Knee_B* the stifle (hock baked into Deer_LowerLeg_B*). The head carries the
neck and the antlers. Legs, neck+head and tail are smooth swept tubes (wildlife_common.Limb/sweep) cut into
rigid parts WITH OVERLAP, so there are no joint knobs: both parts share one surface and colour at the seam.
Colour zones follow edge loops (dark back, pale belly, white rump patch). The generator refuses to overwrite an existing .blend or spec.
Deterministic, no randomness.
"""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import wildlife_common as wc  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V

cc.PALETTE.update({
    "Deer_Coat": ((150, 102, 64), 0.0, 0.9),
    "Deer_CoatDark": ((94, 62, 40), 0.0, 0.9),  # back line, mane, forehead, tail top
    "Deer_Belly": ((228, 212, 184), 0.0, 0.9),  # belly, throat, muzzle, inner ear, jaw
    "Deer_White": ((245, 241, 231), 0.0, 0.9),  # rump patch and tail
    "Deer_Antler": ((222, 204, 166), 0.0, 0.75),  # pale tine tips
    "Deer_AntlerBrown": ((112, 82, 56), 0.0, 0.8),  # thick beams
    "Deer_Black": ((34, 28, 26), 0.0, 0.5),  # hooves, nose, eyes
})
COAT, DARK, BELLY, WHITE, ANTLER, BLACK = ("Deer_Coat", "Deer_CoatDark", "Deer_Belly", "Deer_White",
                                           "Deer_Antler", "Deer_Black")
BROWN = "Deer_AntlerBrown"

# Rest-pose design points, Roblox studs (front = -Z). x is given for the RIGHT side; the left side mirrors it.
ROOT_POS = (0.0, 3.3, 0.0)
NECK = (0.0, 4.0, -1.6)
TAIL1 = (0.0, 3.95, 2.2)
TAIL2 = (0.0, 3.9, 2.45)
TAIL_TIP = (0.0, 3.66, 2.7)
SHOULDER = (0.43, 3.55, -1.25)
CARPUS = (0.43, 1.65, -1.22)  # Knee_F*: 46 % of the shoulder-joint height
HIP = (0.44, 3.6, 1.45)
STIFLE = (0.48, 2.55, 0.95)  # Knee_B*

BODY = wc.Body([(-1.95, 3.95, 3.05, 0.28), (-1.72, 4.22, 2.8, 0.52), (-1.2, 4.4, 2.56, 0.64),
                (-0.5, 4.36, 2.6, 0.65), (0.3, 4.27, 2.83, 0.57), (1.0, 4.28, 2.9, 0.58),
                (1.6, 4.3, 2.96, 0.64), (2.05, 4.2, 3.06, 0.5), (2.4, 4.0, 3.22, 0.26)], n=24)
BODY_SEGS = 24

# Whole-leg curves (control points, radii (rx, rz)); parts are cut from them with overlap.
FRONT = wc.Limb(
    [(0.43, 3.78, -1.25), SHOULDER, (0.42, 3.1, -1.17), (0.42, 2.7, -1.12), (0.43, 2.2, -1.17), CARPUS,
     (0.43, 1.0, -1.25), (0.43, 0.45, -1.27), (0.43, 0.3, -1.36), (0.43, 0.18, -1.40), (0.43, 0.08, -1.40)],
    [(0.2, 0.25), (0.24, 0.31), (0.2, 0.25), (0.16, 0.19), (0.125, 0.15), (0.1, 0.115), (0.085, 0.095),
     (0.085, 0.1), (0.075, 0.085), (0.07, 0.095), (0.07, 0.1)])
BACK = wc.Limb(
    [(0.44, 3.78, 1.45), HIP, (0.47, 3.1, 1.25), STIFLE, (0.47, 2.05, 1.45), (0.47, 1.55, 2.0),
     (0.47, 1.0, 1.95), (0.47, 0.5, 1.92), (0.47, 0.3, 1.88), (0.47, 0.17, 1.84), (0.47, 0.08, 1.84)],
    [(0.26, 0.32), (0.33, 0.45), (0.28, 0.36), (0.17, 0.2), (0.12, 0.16), (0.1, 0.12), (0.085, 0.1),
     (0.085, 0.1), (0.075, 0.085), (0.07, 0.095), (0.07, 0.1)])
# Neck + head as one swept surface: base inside the torso, Neck joint at point 1, nose at the end.
HEAD = wc.Limb(
    [(0, 3.8, -1.35), NECK, (0, 4.55, -2.05), (0, 5.05, -2.45), (0, 5.5, -2.85), (0, 5.58, -3.15),
     (0, 5.4, -3.55), (0, 5.22, -3.85), (0, 5.14, -4.02)],
    [(0.62, 0.62), (0.58, 0.64), (0.47, 0.54), (0.38, 0.44), (0.33, 0.4), (0.32, 0.38), (0.26, 0.3),
     (0.21, 0.22), (0.16, 0.15)])
FLAG = wc.Limb([(0, 4.05, 1.95), TAIL1, TAIL2, TAIL_TIP], [(0.2, 0.1), (0.2, 0.1), (0.19, 0.1), (0.12, 0.07)])


def leg_part(g, limb, s0, s1, n, segs, hoof_s):
    end = limb.pos(s1)
    pole = Vector((end.x, 0.0, end.z)) if s1 >= limb.m - 1 else None  # hoof tip touches the ground
    ss = wc.sweep(g, limb, s0, s1, n, COAT, segs=segs, pole1=pole)
    mids = wc.ring_mid(ss)
    wc.recolour_rings(g, len(g.islands) - 1, segs, lambda p, a: BLACK if mids[p] >= hoof_s else (
        BELLY if mids[p] >= hoof_s - 1.2 and mids[p] > 7 else None))


# --------------------------------------------------------------------------- parts
def build_torso():
    g = cr.Geo()
    BODY.add(g, 3.5, COAT, segs=BODY_SEGS, e=2.1)  # island 0 = body (withers QA)
    zs = [(a[0] + b[0]) / 2 for a, b in zip(BODY.rings, BODY.rings[1:])]

    def zones(p, a):
        if wc.near(a, 90, 50):
            return BELLY
        if zs[p] > 1.95:
            return WHITE  # rump patch (edge loop)
        if wc.near(a, 270, 52):
            return DARK  # dark back line
        return None
    wc.recolour_rings(g, 0, BODY_SEGS, zones)
    return g


def build_head():
    g = cr.Geo()
    segs = 16
    ss = wc.sweep(g, HEAD, 0, 8, 22, COAT, segs=segs, cap0=0.1, pole1=(0, 5.12, -4.14))
    mids = wc.ring_mid(ss)

    def zones(p, a):
        s = mids[p]
        if s >= 7.3:
            return BLACK  # large nose pad
        if 6.5 <= s < 7.3:
            return BELLY  # pale ring around the muzzle
        if 5.7 <= s < 6.5 and wc.near(a, 90, 65):
            return BELLY  # pale chin and lower lip
        if 1.4 <= s <= 4.2 and (wc.near(a, 270, 80) or wc.near(a, 90, 50)):
            return DARK  # shaggy mane and dark throat
        if 4.4 <= s <= 5.6 and wc.near(a, 270, 55):
            return DARK  # forehead
        return None
    wc.recolour_rings(g, 0, segs, zones)
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.275, 5.64, -3.32)), (0.07, 0.095, 0.105), BLACK, u=10, v=6)  # large eye
        a, b = V(s, (0.2, 5.85, -2.9)), V(s, (0.82, 6.3, -2.72))
        wc.leaf(g, a, b, 0.2, 0.05, COAT, segs=12)
        wc.ear_inner(g, a, b, 0.13, 0.03, BELLY, 0.05)
        cr.ellipsoid(g, V(s, (0.2, 6.0, -3.0)), (0.12, 0.08, 0.12), BROWN, u=10, v=4)  # rosette
        # Lyre-shaped antlers: beams sweep out and up and curve in again; forward brow and bez tines; pale tips.
        for pts, rad, tip in (
                (((0.2, 6.0, -2.98), (0.5, 6.4, -3.1), (0.9, 6.9, -3.05), (1.18, 7.6, -2.9), (1.2, 8.3, -2.95),
                  (1.0, 8.85, -3.15)), (0.14, 0.12, 0.1, 0.085, 0.065, 0.03), 4.2),  # main beam
                (((0.5, 6.4, -3.1), (0.55, 6.7, -3.6), (0.55, 7.0, -4.0)), (0.08, 0.06, 0.028), 1.2),  # brow tine
                (((0.9, 6.9, -3.05), (1.0, 7.15, -3.5), (1.0, 7.5, -3.9)), (0.07, 0.055, 0.026), 1.2),  # bez tine
                (((1.2, 8.3, -2.95), (1.45, 8.7, -3.1), (1.55, 9.15, -3.2)), (0.06, 0.045, 0.022), 1.2),  # crown
                (((1.0, 8.85, -3.15), (0.92, 9.2, -3.1)), (0.036, 0.02), 0.8)):  # crown tip
            pts = [(x, 6.0 + (y - 6.0) * 0.78, z) for x, y, z in pts]  # compact the lyre height
            limb = wc.Limb([V(s, p) for p in pts], [(r, r) for r in rad])
            nr = 3 * (len(pts) - 1) + 1
            ssa = wc.sweep(g, limb, 0, len(pts) - 1, nr, BROWN, segs=6, cap0=rad[0] * 0.6, cap1=rad[-1] * 1.5)
            midsa = wc.ring_mid(ssa)
            wc.recolour_rings(g, len(g.islands) - 1, 6, lambda p, a: ANTLER if midsa[p] >= len(pts) - 1 - tip * 0.28
                              else None)
    return g


def flag(g, s0, s1, n, white_dark_top):
    ss = wc.sweep(g, FLAG, s0, s1, n, WHITE, segs=12, cap0=0.06, cap1=0.1)
    if white_dark_top:
        wc.recolour_rings(g, len(g.islands) - 1, 12, lambda p, a: DARK if wc.near(a, 270, 50) else None)


def build_tail1():
    g = cr.Geo()
    flag(g, 0, 2.5, 9, True)
    return g


def build_tail2():
    g = cr.Geo()
    flag(g, 1.5, 3, 9, False)
    return g


def build_upper_leg_front(s):
    g = cr.Geo()
    mirror(g, FRONT, 0, 5.7, 16, 14, 99, s)
    return g


def build_lower_leg_front(s):
    g = cr.Geo()
    mirror(g, FRONT, 4.3, 10, 16, 14, 8.5, s)
    return g


def build_upper_leg_back(s):
    g = cr.Geo()
    mirror(g, BACK, 0, 3.7, 14, 14, 99, s)
    return g


def build_lower_leg_back(s):
    g = cr.Geo()
    mirror(g, BACK, 2.3, 10, 22, 14, 8.5, s)
    return g


def mirror(g, limb, s0, s1, n, segs, hoof_s, side):
    """Sweep a limb part; for the left side the curve is mirrored in x."""
    lm = limb if side == 1 else wc.Limb([(-x, y, z) for x, y, z in zip(*limb.cols)], list(zip(*limb.rcols)))
    leg_part(g, lm, s0, s1, n, segs, hoof_s)


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2(),
        "UpperLeg_FL": build_upper_leg_front(-1), "UpperLeg_FR": build_upper_leg_front(1),
        "UpperLeg_BL": build_upper_leg_back(-1), "UpperLeg_BR": build_upper_leg_back(1),
        "LowerLeg_FL": build_lower_leg_front(-1), "LowerLeg_FR": build_lower_leg_front(1),
        "LowerLeg_BL": build_lower_leg_back(-1), "LowerLeg_BR": build_lower_leg_back(1),
    }


# joint name, parent part, child part, rest position (Roblox studs). Order = CreaturePose.QuadJoints.
JOINTS = [
    ("Root", "HumanoidRootPart", "Torso", ROOT_POS),
    ("Neck", "Torso", "Head", NECK),
    ("Tail1", "Torso", "Tail1", TAIL1),
    ("Tail2", "Tail1", "Tail2", TAIL2),
    ("Shoulder_FL", "Torso", "UpperLeg_FL", tuple(V(-1, SHOULDER))),
    ("Shoulder_FR", "Torso", "UpperLeg_FR", tuple(V(1, SHOULDER))),
    ("Hip_BL", "Torso", "UpperLeg_BL", tuple(V(-1, HIP))),
    ("Hip_BR", "Torso", "UpperLeg_BR", tuple(V(1, HIP))),
    ("Knee_FL", "UpperLeg_FL", "LowerLeg_FL", tuple(V(-1, CARPUS))),
    ("Knee_FR", "UpperLeg_FR", "LowerLeg_FR", tuple(V(1, CARPUS))),
    ("Knee_BL", "UpperLeg_BL", "LowerLeg_BL", tuple(V(-1, STIFLE))),
    ("Knee_BR", "UpperLeg_BR", "LowerLeg_BR", tuple(V(1, STIFLE))),
]

# QA limits rescaled from the wolf (withers 3.2-3.45, ruff 3.85, ball 0.1, hip 1.3, root box 2.2x2.0x4.6, knee
# 0.40-0.50, tail drop 30, per part 4000, total 9000): the stag stands about 1.3x taller, so withers 4.2-4.5, torso
# top 4.75, ball 0.07 (slim swept legs), hip height 2.3, root box 1.3x2.0x4.4 centred on the Root joint (bottom =
# hip height), knee ratio range unchanged (a proportion), tail may hang 45 degrees (short white flag). Triangle
# caps: total 9000 as for the wolf (actual 8096), per part 3000 (largest part, the head, is 2704).
SPECIES = wc.Species(
    name="Deer", asset_id="creatures-deer-v1",
    description="Red-deer stag for the Greenvale and Silverwood woods: slender legs, long raised neck, big leaf "
                "ears, branched antlers, white rump patch and short white tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/deer.py",
    min_tris=100, max_tris=3000, max_total=9000, max_materials=6,
    withers_range=(4.2, 4.5), max_torso_top=4.75, ball_radius=0.07, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.3, 2.0, 4.4], "centreStuds": [0, 3.3, 0]}, hip_height=2.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=45.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0, 5.14, -4.06), 0.2, BLACK)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"back": "Deer_CoatDark along the back line, the shaggy neck mane and throat and the forehead", "belly": "Deer_Belly "
                  "under the chest and belly, a pale muzzle ring and chin, inner ears and the pasterns",
                  "rump": "Deer_White rump patch and tail (tail top Deer_CoatDark)",
                  "antlers": "Deer_AntlerBrown beams with Deer_Antler pale tips; hooves, nose pad and eyes Deer_Black"},
    anatomy={"note": "stag; antlers belong to Deer_Head (hornless hind variant would need a second head build)"},
)
if __name__ == "__main__":  # roedeer.py imports this module for its shared parts
    wc.run(SPECIES, "deer.py")
