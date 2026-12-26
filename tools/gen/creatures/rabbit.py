"""Rabbit (Eldoria wildlife, small and peaceful): 12 rigid mesh parts, RigKind "Quad", DRAFT.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/rabbit.py -- \
    [--out assets/source/creatures-rabbit-v1.blend] [--spec assets/specs/creatures-rabbit-v1.json] \
    [--render assets/previews/creatures-rabbit-v1] [--report FILE] [--threads N]

GLB: `node tools/assets.mjs prepare creatures-rabbit-v1`. FBX with vertex colours for the Studio import
(git-ignored, root name `Rabbit`): blender --background --factory-startup --disable-autoexec
assets/source/creatures-rabbit-v1.blend --python tools/gen/export_vertex_colors.py -- \
assets/export/handoff/rabbit-color Rabbit. Roblox reading of FBX vertex colours is unverified.

Same conventions as wolf.py (shared QA, spec and render pipeline in wildlife_common.py): one empty
"ROOT | Rabbit", 12 flat Rabbit_* meshes with identity transforms baked in rest-pose space, studs in Roblox axes
(front = -Z), 0.28 m per stud. Joint names/order equal CreaturePose.QuadJoints. The rest pose is the crouched
alert stance: arched back, short forelegs, big haunches, hind feet lying flat (Knee_B* is the stifle, the hock
and the long foot are baked into Rabbit_LowerLeg_B*). The head carries the long ears. The scut (white tail
puff) is Rabbit_Tail2. The "hop" pose in the renders is a PREVIEW ONLY made of single-axis joint angles; it is
not a CreaturePose.SampleQuad value and the game has no hop animation. The generator refuses to overwrite an
existing .blend or spec. Deterministic, no randomness.
"""
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import wildlife_common as wc  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V

cc.PALETTE.update({
    "Rabbit_Fur": ((142, 114, 84), 0.0, 0.95),
    "Rabbit_FurDark": ((84, 66, 50), 0.0, 0.95),  # back line, ear tips
    "Rabbit_Belly": ((218, 204, 182), 0.0, 0.95),  # belly, chest, chin, hind-foot soles
    "Rabbit_White": ((246, 243, 236), 0.0, 0.95),  # scut
    "Rabbit_Black": ((30, 22, 20), 0.0, 0.5),  # eyes
    "Rabbit_Pink": ((216, 150, 148), 0.0, 0.8),  # nose, inner ears
})
FUR, DARK, BELLY, WHITE, BLACK, PINK = ("Rabbit_Fur", "Rabbit_FurDark", "Rabbit_Belly", "Rabbit_White",
                                        "Rabbit_Black", "Rabbit_Pink")

ROOT_POS = (0.0, 0.8, 0.0)
NECK = (0.0, 1.0, -0.8)
TAIL1 = (0.0, 1.1, 1.18)
TAIL2 = (0.0, 1.15, 1.3)
TAIL_TIP = (0.0, 1.22, 1.45)
SHOULDER = (0.3, 0.95, -0.5)
CARPUS = (0.3, 0.43, -0.66)  # Knee_F*: 45 % of the shoulder-joint height
HIP = (0.5, 0.95, 0.62)
STIFLE = (0.56, 0.58, 0.1)  # Knee_B*

# One continuous rounded silhouette: the haunch is the widest ring of the body loft, the thigh is a swept
# teardrop that starts inside it and grows out of it.
BODY = wc.Body([(-0.95, 1.0, 0.5, 0.18), (-0.7, 1.14, 0.36, 0.36), (-0.3, 1.3, 0.3, 0.52),
                (0.2, 1.42, 0.3, 0.6), (0.7, 1.46, 0.3, 0.7), (1.1, 1.3, 0.36, 0.58),
                (1.38, 1.05, 0.5, 0.3)], n=18)
BODY_SEGS = 20

# Whole-leg curves, cut into rigid parts with overlap (no joint knobs).
FRONT = wc.Limb(
    [SHOULDER, (0.3, 0.75, -0.55), (0.3, 0.58, -0.55), CARPUS, (0.3, 0.2, -0.76),
     (0.3, 0.1, -0.86), (0.3, 0.07, -1.0)],
    [(0.18, 0.24), (0.165, 0.2), (0.13, 0.15), (0.09, 0.1), (0.08, 0.09), (0.09, 0.08),
     (0.095, 0.075)])
THIGH = wc.Limb(
    [HIP, (0.53, 0.72, 0.42), STIFLE, (0.55, 0.45, 0.65), (0.5, 0.3, 1.2), (0.5, 0.26, 1.3)],
    [(0.27, 0.42), (0.27, 0.4), (0.18, 0.23), (0.14, 0.16), (0.095, 0.105), (0.085, 0.09)])
FOOT = wc.Limb(
    [(0.5, 0.26, 1.24), (0.5, 0.1, 1.17), (0.5, 0.09, 0.95), (0.5, 0.09, 0.65), (0.5, 0.09, 0.42)],
    [(0.085, 0.09), (0.1, 0.09), (0.14, 0.09), (0.15, 0.09), (0.12, 0.08)])
HEAD = wc.Limb(
    [(0, 0.95, -0.55), NECK, (0, 1.15, -1.0), (0, 1.12, -1.25), (0, 1.08, -1.45), (0, 1.1, -1.56)],
    [(0.28, 0.3), (0.27, 0.3), (0.31, 0.33), (0.24, 0.25), (0.14, 0.14), (0.08, 0.075)])


def side_limb(limb, side):
    if side == 1:
        return limb
    return wc.Limb([(-x, y, z) for x, y, z in zip(*limb.cols)], list(zip(*limb.rcols)))


# --------------------------------------------------------------------------- parts
def build_torso():
    g = cr.Geo()
    BODY.add(g, 0.85, FUR, segs=BODY_SEGS, e=2.1, cap0=0.04, cap1=0.04)  # island 0 = body (withers QA)
    zs = [(a[0] + b[0]) / 2 for a, b in zip(BODY.rings, BODY.rings[1:])]

    def zones(p, a):
        if wc.near(a, 90, 45):
            return BELLY
        if zs[p] < 0.9 and wc.near(a, 270, 45):
            return DARK
        return None
    wc.recolour_rings(g, 0, BODY_SEGS, zones)
    return g


def build_head():
    g = cr.Geo()
    segs = 16
    ss = wc.sweep(g, HEAD, 0, 5, 16, FUR, segs=segs, cap0=0.1, cap1=0.05)
    mids = wc.ring_mid(ss)
    wc.recolour_rings(g, 0, segs, lambda p, a: PINK if mids[p] >= 4.55 else (
        BELLY if 2.6 <= mids[p] <= 4.4 and wc.near(a, 90, 25) else None))
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.15, 1.04, -1.25)), (0.12, 0.12, 0.15), FUR, u=10, v=6)  # soft cheek, small
        cr.ellipsoid(g, V(s, (0.25, 1.26, -1.12)), (0.055, 0.075, 0.07), BLACK, u=10, v=6)  # eye
        # Long ears: plane faces front/back, slightly splayed, rounded tips; the inner ear follows the shape.
        a, b = V(s, (0.15, 1.4, -0.95)), V(s, (0.34, 2.42, -0.72))
        isl, sg, nr = wc.leaf(g, a, b, 0.27, 0.05, FUR, segs=12)
        wc.recolour_rings(g, isl, sg, lambda p, ang: DARK if p >= nr - 3 else None)
        wc.ear_inner(g, a, b, 0.17, 0.03, PINK, 0.045)
    return g


def build_tail1():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL1, (0.17, 0.17, 0.17), FUR, u=12, v=8)
    cr.ellipsoid(g, TAIL2, (0.16, 0.16, 0.16), WHITE, u=12, v=8)
    return g


def build_tail2():
    g = cr.Geo()
    cr.ellipsoid(g, (0, 1.16, 1.36), (0.21, 0.22, 0.2), WHITE, u=14, v=8)  # scut, half sunk into the rump
    return g


def part(limb, side, s0, s1, n, segs, paw=None, sole=False):
    g = cr.Geo()
    lm = side_limb(limb, side)
    ss = wc.sweep(g, lm, s0, s1, n, FUR, segs=segs)
    mids = wc.ring_mid(ss)
    if paw is not None:
        wc.recolour_rings(g, 0, segs, lambda p, a: BELLY if mids[p] >= paw or (sole and wc.near(a, 90, 40)) else None)
    return g


def haunch(side):
    """Upper hind leg: a rounded haunch blob blended into the body, plus the smooth thigh sweep."""
    g = part(THIGH, side, 0.7, 2.7, 12, 20)
    cr.ellipsoid(g, V(side, (0.5, 0.8, 0.44)), (0.33, 0.46, 0.5), FUR, u=14, v=8, e=2.1)
    return g


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2(),
        "UpperLeg_FL": part(FRONT, -1, 0, 3.6, 12, 12), "UpperLeg_FR": part(FRONT, 1, 0, 3.6, 12, 12),
        "UpperLeg_BL": haunch(-1), "UpperLeg_BR": haunch(1),
        "LowerLeg_FL": part(FRONT, -1, 2.4, 6, 12, 12, paw=4.4), "LowerLeg_FR": part(FRONT, 1, 2.4, 6, 12, 12, paw=4.4),
        "LowerLeg_BL": lower_back(-1), "LowerLeg_BR": lower_back(1),
    }


def lower_back(side):
    g = part(THIGH, side, 1.3, 5, 14, 12)
    foot = side_limb(FOOT, side)
    ss = wc.sweep(g, foot, 0, 4, 14, FUR, segs=12, cap0=0.08, cap1=0.06)
    mids = wc.ring_mid(ss)
    wc.recolour_rings(g, len(g.islands) - 1, 12,
                      lambda p, a: BELLY if mids[p] >= 3.3 or (mids[p] > 1.5 and wc.near(a, 90, 40)) else None)
    return g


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

# Preview only: a hop mid-air (forelegs reaching forward, hind legs thrown back). Single-axis angles in the
# style of CreaturePose.SampleQuad but NOT produced by it: the game has no hop animation.
HOP = {"Neck": (-10, 0, 0), "Shoulder_FL": (45, 0, 0), "Shoulder_FR": (45, 0, 0), "Hip_BL": (-70, 0, 0),
       "Hip_BR": (-70, 0, 0), "Knee_BL": (20, 0, 0), "Knee_BR": (20, 0, 0), "Knee_FL": (-10, 0, 0),
       "Knee_FR": (-10, 0, 0)}

# QA limits rescaled from the wolf (withers 3.2-3.45, ruff 3.85, ball 0.1, hip 1.3, tail drop 30, knee 0.40-0.50):
# the rabbit is about 0.43x the wolf's height, so withers 1.35-1.6, torso top 1.65, ball 0.05, hip height 0.3,
# root box 1.0x1.0x2.0 centred on the Root joint (bottom = hip height); the knee ratio range is unchanged (a
# proportion), the tail rises so the 30 degree drop limit stays; triangle caps total 7500 (actual 6740) and per
# part 2000 (largest part, the head, is 1616), below the wolf's 9000 and 4000.
SPECIES = wc.Species(
    name="Rabbit", asset_id="creatures-rabbit-v1",
    description="Wild rabbit for Greenvale meadows: round body, big haunches and flat hind feet, long upright ears "
                "with pink insides, white scut; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/rabbit.py",
    min_tris=100, max_tris=2000, max_total=7500, max_materials=5,
    withers_range=(1.35, 1.6), max_torso_top=1.65, ball_radius=0.05, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.0, 1.0, 2.0], "centreStuds": [0, 0.8, 0]}, hip_height=0.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tip_checks=[("Head", (0, 1.1, -1.58), 0.1, PINK)],
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"back": "Rabbit_FurDark along the back line (front two thirds) and the ear tips", "belly": "Rabbit_Belly "
                  "under the body, a narrow chin patch, front paws, hind-foot soles and toes",
                  "scut": "Rabbit_White round tail",
                  "face": "Rabbit_Pink nose tip and inner ears; eyes Rabbit_Black"},
    extra_poses={"hop": HOP},
    extra_pose_note="hop is a PREVIEW-ONLY pose (not a CreaturePose.SampleQuad value; no hop animation exists)",
    head_view_pad=0.08,
)
wc.run(SPECIES, "rabbit.py")
