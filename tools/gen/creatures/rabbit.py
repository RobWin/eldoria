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
SKULL = (0.0, 1.18, -1.05)
TAIL1 = (0.0, 1.18, 1.2)
TAIL2 = (0.0, 1.3, 1.4)
TAIL_TIP = (0.0, 1.4, 1.56)
SHOULDER = (0.3, 0.95, -0.5)
ELBOW = (0.3, 0.6, -0.52)
CARPUS = (0.3, 0.43, -0.66)  # Knee_F*: 45 % of the shoulder-joint height
FETLOCK_F = (0.3, 0.14, -0.76)
HIP = (0.5, 0.95, 0.62)
STIFLE = (0.56, 0.58, 0.1)  # Knee_B*
HOCK = (0.5, 0.32, 1.22)  # baked into Rabbit_LowerLeg_B*
FOOT_END = (0.5, 0.1, 0.9)

BODY = wc.Body([(-0.95, 1.0, 0.5, 0.18), (-0.75, 1.15, 0.36, 0.32), (-0.3, 1.3, 0.3, 0.42),
                (0.25, 1.42, 0.3, 0.5), (0.75, 1.46, 0.3, 0.54), (1.1, 1.3, 0.36, 0.46),
                (1.35, 1.05, 0.5, 0.26)], n=16)


def axis_zone(a, b, up):
    a, b, up = Vector(a), Vector(b), Vector(up).normalized()

    def zone(c):
        t = wc.tube_t(c, a, b)
        off = c - (a + (b - a) * t)
        return t, (off.dot(up) / off.length if off.length > 1e-6 else 0.0)
    return zone


def build_torso():
    g = cr.Geo()
    BODY.add(g, 0.85, FUR, segs=18, e=2.1, cap0=0.04, cap1=0.04)  # island 0 = body (withers QA)

    def zones(c):
        rel, _lat = BODY.rel(c)
        if rel < 0.3:
            return BELLY
        if rel > 0.82 and c.z < 0.9:
            return DARK
        return None
    wc.recolour(g, 0, zones)
    cr.ellipsoid(g, (0, 0.62, -0.7), (0.26, 0.3, 0.3), BELLY, u=12, v=8)  # fluffy chest
    cr.ellipsoid(g, NECK, (0.22, 0.22, 0.22), FUR, u=12, v=8)  # neck joint ball
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), FUR, u=12, v=8)  # tail root ball
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.3, 0.98, -0.55)), (0.14, 0.22, 0.26), FUR, u=10, v=6)  # shoulder
        cr.ellipsoid(g, V(s, SHOULDER), (0.14, 0.17, 0.18), FUR, u=10, v=6)  # shoulder joint ball
        cr.ellipsoid(g, V(s, (0.5, 0.92, 0.62)), (0.26, 0.46, 0.52), FUR, u=12, v=6)  # haunch
        cr.ellipsoid(g, V(s, HIP), (0.2, 0.22, 0.24), FUR, u=10, v=6)  # hip joint ball
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, NECK, (0.22, 0.22, 0.22), FUR, u=12, v=8)  # neck joint ball
    cr.tube(g, NECK, SKULL, [(0.0, 0.24, 0.26), (1.0, 0.28, 0.3)], FUR, segs=14, cap0=0.05, cap1=0.1)  # neck
    cr.ellipsoid(g, SKULL, (0.3, 0.31, 0.36), FUR, u=18, v=10)
    cr.ellipsoid(g, (0, 1.1, -1.36), (0.17, 0.16, 0.22), FUR, u=14, v=8)  # snout
    cr.ellipsoid(g, (0, 0.97, -1.3), (0.12, 0.08, 0.18), BELLY, u=10, v=6)  # chin
    cr.ellipsoid(g, (0, 1.12, -1.57), (0.075, 0.058, 0.055), PINK, u=10, v=6)  # nose
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.2, 1.04, -1.22)), (0.2, 0.2, 0.24), FUR, u=12, v=8)  # puffy cheek
        cr.ellipsoid(g, V(s, (0.24, 1.27, -1.15)), (0.062, 0.08, 0.075), BLACK, u=10, v=6)  # eye
        # Long ears: plane faces front/back, splayed slightly out and back, pink inside, dark tips.
        a, b = V(s, (0.15, 1.42, -0.92)), V(s, (0.36, 2.62, -0.66))
        wc.leaf(g, a, b, 0.2, 0.05, FUR, segs=12, bulge=0.45)
        zone = axis_zone(a, b, (0, 0, 1))
        wc.recolour(g, len(g.islands) - 1, lambda c, z=zone: DARK if z(c)[0] > 0.85 else None)
        wc.leaf(g, a + Vector((0, 0.04, -0.045)), b + Vector((-0.03 * s, -0.25, -0.045)), 0.12, 0.03, PINK,
                segs=10, bulge=0.45)
    return g


def build_tail1():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), FUR, u=12, v=8)
    cr.tube(g, TAIL1, TAIL2, [(0.0, 0.16, 0.17), (1.0, 0.17, 0.18)], FUR, segs=12, cap0=0.05, cap1=0.1)
    cr.ellipsoid(g, TAIL2, (0.17, 0.17, 0.17), WHITE, u=12, v=8)  # Tail2 joint ball
    return g


def build_tail2():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL2, (0.17, 0.17, 0.17), WHITE, u=12, v=8)
    cr.ellipsoid(g, (0, 1.36, 1.46), (0.22, 0.22, 0.22), WHITE, u=14, v=8)  # round white scut
    return g


def build_upper_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, SHOULDER), (0.14, 0.18, 0.18), FUR, u=12, v=8)
    cr.tube(g, V(s, SHOULDER), V(s, ELBOW), [(0.0, 0.15, 0.17), (1.0, 0.12, 0.13)], FUR, segs=12, cap0=0.04,
            cap1=0.04)
    cr.tube(g, V(s, ELBOW), V(s, CARPUS), [(0.0, 0.11, 0.12), (1.0, 0.085, 0.095)], FUR, segs=12, cap0=0.03,
            cap1=0.03)
    cr.ellipsoid(g, V(s, CARPUS), (0.085, 0.09, 0.09), FUR, u=12, v=8)
    return g


def build_lower_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, CARPUS), (0.085, 0.09, 0.09), FUR, u=12, v=8)
    cr.tube(g, V(s, CARPUS), V(s, FETLOCK_F), [(0.0, 0.085, 0.095), (1.0, 0.08, 0.09)], FUR, segs=10,
            cap0=0.03, cap1=0.04)
    cr.ellipsoid(g, V(s, (0.3, 0.07, -0.86)), (0.09, 0.07, 0.16), BELLY, u=12, v=6)  # paw
    for dx in (-0.045, 0.045):
        cr.ellipsoid(g, V(s, (0.3 + dx, 0.04, -1.0)), (0.035, 0.04, 0.06), BELLY, u=8, v=4)  # toes
    return g


def build_upper_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, HIP), (0.2, 0.22, 0.24), FUR, u=12, v=8)
    cr.ellipsoid(g, V(s, (0.54, 0.74, 0.38)), (0.25, 0.3, 0.38), FUR, u=12, v=6)  # big thigh
    cr.tube(g, V(s, HIP), V(s, STIFLE), [(0.0, 0.24, 0.3), (0.5, 0.2, 0.24), (1.0, 0.13, 0.15)], FUR, segs=14,
            cap0=0.05, cap1=0.04)
    cr.ellipsoid(g, V(s, STIFLE), (0.13, 0.13, 0.13), FUR, u=10, v=6)
    return g


def build_lower_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, STIFLE), (0.13, 0.13, 0.13), FUR, u=10, v=6)
    cr.tube(g, V(s, STIFLE), V(s, HOCK), [(0.0, 0.12, 0.14), (0.4, 0.1, 0.12), (1.0, 0.075, 0.085)], FUR,
            segs=10, cap0=0.04, cap1=0.04)  # tibia
    cr.ellipsoid(g, V(s, HOCK) + Vector((0, 0.0, 0.04)), (0.1, 0.12, 0.12), FUR, u=10, v=6)  # baked hock
    # Big hind foot lying flat: heel, long metatarsus on the ground, toes.
    cr.tube(g, V(s, HOCK), V(s, FOOT_END), [(0.0, 0.09, 0.1), (0.5, 0.1, 0.09), (1.0, 0.1, 0.075)], FUR, segs=12,
            cap0=0.04, cap1=0.05)
    cr.ellipsoid(g, V(s, (0.5, 0.11, 0.82)), (0.15, 0.11, 0.46), FUR, u=12, v=6)  # foot
    cr.ellipsoid(g, V(s, (0.5, 0.07, 0.42)), (0.14, 0.07, 0.14), BELLY, u=10, v=6)  # toe pad
    for dx in (-0.055, 0.055):
        cr.ellipsoid(g, V(s, (0.5 + dx * 1.3, 0.035, 0.31)), (0.045, 0.035, 0.08), BELLY, u=8, v=4)
    return g


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(), "Tail1": build_tail1(), "Tail2": build_tail2(),
        "UpperLeg_FL": build_upper_leg_front(-1), "UpperLeg_FR": build_upper_leg_front(1),
        "UpperLeg_BL": build_upper_leg_back(-1), "UpperLeg_BR": build_upper_leg_back(1),
        "LowerLeg_FL": build_lower_leg_front(-1), "LowerLeg_FR": build_lower_leg_front(1),
        "LowerLeg_BL": build_lower_leg_back(-1), "LowerLeg_BR": build_lower_leg_back(1),
    }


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
# the rabbit is about 0.43x the wolf's height, so withers 1.35-1.6, hump limit 1.65, ball 0.05, hip height 0.3;
# the knee ratio range is unchanged (a proportion), the tail rises so the 30 degree drop limit stays.
SPECIES = wc.Species(
    name="Rabbit", asset_id="creatures-rabbit-v1",
    description="Wild rabbit for Greenvale meadows: round body, big haunches and flat hind feet, long upright ears "
                "with pink insides, white scut; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/rabbit.py",
    min_tris=100, max_tris=2500, max_total=9000, max_materials=5,
    withers_range=(1.35, 1.6), max_torso_top=1.65, ball_radius=0.05, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.0, 1.0, 2.0], "centreStuds": [0, 0.8, 0]}, hip_height=0.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=30.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"back": "Rabbit_FurDark along the back line and the ear tips", "belly": "Rabbit_Belly under the "
                  "body, chest, chin, paws and hind-foot toes", "scut": "Rabbit_White round tail",
                  "face": "Rabbit_Pink nose and inner ears; eyes Rabbit_Black"},
    extra_poses={"hop": HOP},
    extra_pose_note="hop is a PREVIEW-ONLY pose (not a CreaturePose.SampleQuad value; no hop animation exists)",
    head_view_pad=0.08,
)
wc.run(SPECIES, "rabbit.py")
