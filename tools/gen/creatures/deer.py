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
neck and the antlers. Colour zones come from per-face zone colouring of smooth lofts (dark back, pale belly,
white rump patch), not from separate strips. The generator refuses to overwrite an existing .blend or spec.
Deterministic, no randomness.
"""
import sys
from pathlib import Path

from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import wildlife_common as wc  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V

cc.PALETTE.update({
    "Deer_Coat": ((150, 102, 64), 0.0, 0.9),
    "Deer_CoatDark": ((94, 62, 40), 0.0, 0.9),  # back line, mane, forehead, tail top
    "Deer_Belly": ((228, 212, 184), 0.0, 0.9),  # belly, throat, muzzle, inner ear, jaw
    "Deer_White": ((245, 241, 231), 0.0, 0.9),  # rump patch and tail
    "Deer_Antler": ((214, 196, 158), 0.0, 0.75),
    "Deer_Black": ((34, 28, 26), 0.0, 0.5),  # hooves, nose, eyes
})
COAT, DARK, BELLY, WHITE, ANTLER, BLACK = ("Deer_Coat", "Deer_CoatDark", "Deer_Belly", "Deer_White",
                                           "Deer_Antler", "Deer_Black")

# Rest-pose design points, Roblox studs (front = -Z). x is given for the RIGHT side; the left side mirrors it.
ROOT_POS = (0.0, 3.3, 0.0)
NECK = (0.0, 4.0, -1.6)
NECK_TOP = (0.0, 5.45, -2.75)
SKULL = (0.0, 5.55, -2.95)
TAIL1 = (0.0, 4.12, 2.2)
TAIL2 = (0.0, 4.04, 2.5)
TAIL_TIP = (0.0, 3.88, 2.78)
SHOULDER = (0.43, 3.55, -1.25)
ELBOW = (0.42, 2.7, -1.12)
CARPUS = (0.43, 1.65, -1.22)  # Knee_F*: 46 % of the shoulder-joint height
FETLOCK_F = (0.43, 0.45, -1.27)
HIP = (0.44, 3.6, 1.45)
STIFLE = (0.48, 2.55, 0.95)  # Knee_B*
HOCK = (0.47, 1.55, 2.0)  # baked into Deer_LowerLeg_B*
FETLOCK_B = (0.47, 0.46, 1.92)

BODY = wc.Body([(-1.95, 3.95, 3.05, 0.28), (-1.72, 4.22, 2.82, 0.5), (-1.2, 4.38, 2.58, 0.62),
                (-0.5, 4.34, 2.62, 0.63), (0.3, 4.26, 2.85, 0.55), (1.0, 4.28, 2.92, 0.54),
                (1.6, 4.30, 2.98, 0.58), (2.05, 4.18, 3.08, 0.45), (2.35, 3.95, 3.2, 0.26)], n=24)


def axis_zone(a, b, up):
    """fn(c) -> (t along a->b, dorsal component -1..1 against the unit vector `up`) for tube colour zones."""
    a, b, up = Vector(a), Vector(b), Vector(up).normalized()

    def zone(c):
        t = wc.tube_t(c, a, b)
        off = c - (a + (b - a) * t)
        return t, (off.dot(up) / off.length if off.length > 1e-6 else 0.0)
    return zone


# --------------------------------------------------------------------------- parts
def build_torso():
    g = cr.Geo()
    BODY.add(g, 3.5, COAT, segs=22, e=2.1)  # island 0 = body (withers QA)

    def zones(c):
        rel, _lat = BODY.rel(c)
        if c.z > 1.7 and rel > 0.2:
            return WHITE  # rump patch
        if rel < 0.2 + 0.1 * min(1.0, max(0.0, (c.z + 0.6) / 1.6)):  # belly line dips back to the flank
            return BELLY
        if rel > 0.8 and c.z < 1.6:
            return DARK  # dark back line
        return None
    wc.recolour(g, 0, zones)
    cr.ellipsoid(g, (0, 4.1, -1.8), (0.46, 0.5, 0.62), COAT, u=16, v=10)  # chest-neck mass (blends the neck into the withers)
    cr.ellipsoid(g, NECK, (0.3, 0.3, 0.3), COAT, u=12, v=8)  # neck joint ball
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), WHITE, u=12, v=6)  # tail root ball
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.43, 3.8, -1.15)), (0.2, 0.46, 0.5), COAT, u=12, v=8)  # shoulder blade
        cr.ellipsoid(g, V(s, SHOULDER), (0.22, 0.28, 0.3), COAT, u=12, v=8)  # shoulder joint ball
        cr.ellipsoid(g, V(s, (0.43, 3.5, 1.5)), (0.28, 0.6, 0.7), COAT, u=14, v=8)  # haunch
        cr.ellipsoid(g, V(s, HIP), (0.22, 0.26, 0.28), COAT, u=12, v=8)  # hip joint ball
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, NECK, (0.32, 0.32, 0.32), COAT, u=12, v=8)  # neck joint ball (inside the mane base)
    cr.tube(g, NECK, NECK_TOP, [(0.0, 0.46, 0.48), (0.35, 0.36, 0.38), (0.8, 0.26, 0.28), (1.0, 0.23, 0.25)],
            COAT, segs=16, cap0=0.1, cap1=0.1)
    zone = axis_zone(NECK, NECK_TOP, (0, 0.62, 0.78))
    wc.recolour(g, 1, lambda c: DARK if zone(c)[1] > 0.6 else (BELLY if zone(c)[1] < -0.8 else None))
    cr.ellipsoid(g, SKULL, (0.27, 0.3, 0.4), COAT, u=16, v=10)
    cr.ellipsoid(g, (0, 5.8, -2.85), (0.2, 0.12, 0.26), DARK, u=12, v=6)  # forehead
    mz_a, mz_b = (0, 5.5, -3.1), (0, 5.1, -4.05)
    cr.tube(g, mz_a, mz_b, [(0.0, 0.19, 0.2), (0.5, 0.15, 0.15), (1.0, 0.115, 0.115)], COAT, segs=14,
            cap0=0.05, cap1=0.06)
    mz = axis_zone(mz_a, mz_b, (0, 0.92, 0.38))
    wc.recolour(g, len(g.islands) - 1, lambda c: BELLY if mz(c)[0] > 0.86 or (mz(c)[1] < -0.6 and mz(c)[0] > 0.4) else None)
    cr.tube(g, (0, 5.3, -3.1), (0, 5.02, -3.95), [(0.0, 0.14, 0.13), (1.0, 0.09, 0.09)], BELLY, segs=10,
            cap0=0.03, cap1=0.05)  # lower jaw
    cr.ellipsoid(g, (0, 5.07, -4.1), (0.1, 0.085, 0.09), BLACK, u=10, v=6)  # nose pad
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.2, 5.45, -3.0)), (0.1, 0.17, 0.2), COAT, u=10, v=6)  # cheek
        rot = Matrix.Rotation(0.0, 3, "Z")
        cr.ellipsoid(g, V(s, (0.228, 5.68, -3.18)), (0.054, 0.08, 0.088), BLACK, rot=rot, u=10, v=6)  # eye
        # Big leaf ears: plane faces forward and out, pale inside.
        a, b = V(s, (0.2, 5.82, -2.75)), V(s, (0.8, 6.28, -2.5))
        wc.leaf(g, a, b, 0.2, 0.05, COAT, segs=12)
        wc.leaf(g, a + Vector((0, 0.01, -0.05)), b + Vector((-0.04 * s, -0.04, -0.05)), 0.13, 0.03, BELLY, segs=10)
        # Antlers (stag): main beam, brow tine and three further tines; a rosette hides the root.
        cr.ellipsoid(g, V(s, (0.17, 5.93, -2.72)), (0.1, 0.07, 0.1), ANTLER, u=10, v=4)
        beam = [V(s, p) for p in ((0.16, 5.95, -2.72), (0.30, 6.45, -2.85), (0.50, 6.95, -2.7),
                                   (0.62, 7.45, -2.35), (0.55, 7.95, -2.05))]
        wc.branch(g, beam, [0.1, 0.082, 0.068, 0.056, 0.034], ANTLER, segs=8)
        for pts, rad in ((((0.30, 6.45, -2.85), (0.28, 6.72, -3.2), (0.26, 6.97, -3.5)), (0.058, 0.044, 0.02)),
                         (((0.50, 6.95, -2.7), (0.78, 7.3, -2.75), (0.95, 7.72, -2.7)), (0.054, 0.042, 0.019)),
                         (((0.62, 7.45, -2.35), (0.88, 7.8, -2.25), (1.02, 8.2, -2.2)), (0.047, 0.036, 0.017)),
                         (((0.55, 7.95, -2.05), (0.42, 8.3, -1.95)), (0.034, 0.016))):
            wc.branch(g, [V(s, p) for p in pts], list(rad), ANTLER, segs=6)
    return g


def build_tail1():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), WHITE, u=12, v=6)
    cr.tube(g, TAIL1, TAIL2, [(0.0, 0.18, 0.19), (0.5, 0.2, 0.22), (1.0, 0.2, 0.21)], WHITE, segs=12,
            cap0=0.05, cap1=0.1)
    zone = axis_zone(TAIL1, TAIL2, (0, 0.95, 0.3))
    wc.recolour(g, 1, lambda c: DARK if zone(c)[1] > 0.5 else None)
    cr.ellipsoid(g, TAIL2, (0.2, 0.2, 0.2), WHITE, u=12, v=6)  # Tail2 joint ball
    return g


def build_tail2():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL2, (0.22, 0.22, 0.22), WHITE, u=12, v=6)
    cr.tube(g, TAIL2, TAIL_TIP, [(0.0, 0.2, 0.2), (0.5, 0.2, 0.17), (1.0, 0.1, 0.09)], WHITE, segs=12,
            cap0=0.05, cap1=0.08)
    return g


def build_upper_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, SHOULDER), (0.24, 0.3, 0.3), COAT, u=12, v=8)
    cr.tube(g, V(s, SHOULDER), V(s, ELBOW), [(0.0, 0.22, 0.28), (0.5, 0.2, 0.23), (1.0, 0.16, 0.19)], COAT,
            segs=14, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, V(s, ELBOW) + Vector((0, 0.02, 0.05)), (0.16, 0.17, 0.18), COAT, u=10, v=6)  # elbow
    cr.tube(g, V(s, ELBOW), V(s, CARPUS), [(0.0, 0.15, 0.18), (0.55, 0.11, 0.13), (1.0, 0.095, 0.11)], COAT,
            segs=12, cap0=0.04, cap1=0.04)
    cr.ellipsoid(g, V(s, CARPUS), (0.12, 0.13, 0.12), COAT, u=12, v=8)
    return g


def hoof(g, s, x, z):
    wc.hoof_pair(g, (s * x, 0.0, z), (0.06, 0.1, 0.14), BLACK)


def build_lower_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, CARPUS), (0.12, 0.13, 0.12), COAT, u=12, v=8)
    cr.tube(g, V(s, CARPUS), V(s, FETLOCK_F), [(0.0, 0.1, 0.11), (0.5, 0.082, 0.092), (1.0, 0.08, 0.095)],
            COAT, segs=12, cap0=0.04, cap1=0.05)
    cr.ellipsoid(g, V(s, FETLOCK_F), (0.095, 0.1, 0.11), COAT, u=10, v=6)  # fetlock
    cr.tube(g, V(s, FETLOCK_F), V(s, (0.43, 0.2, -1.36)), [(0.0, 0.08, 0.09), (1.0, 0.07, 0.08)], BELLY,
            segs=10, cap0=0.02, cap1=0.05)  # pale pastern
    hoof(g, s, 0.43, -1.42)
    return g


def build_upper_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, HIP), (0.24, 0.28, 0.3), COAT, u=12, v=8)
    cr.tube(g, V(s, HIP), V(s, STIFLE), [(0.0, 0.29, 0.4), (0.4, 0.27, 0.36), (1.0, 0.15, 0.17)], COAT,
            segs=16, cap0=0.06, cap1=0.04)  # muscular thigh
    cr.ellipsoid(g, V(s, STIFLE), (0.15, 0.15, 0.15), COAT, u=10, v=6)
    return g


def build_lower_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, STIFLE), (0.15, 0.15, 0.15), COAT, u=10, v=6)
    cr.tube(g, V(s, STIFLE), V(s, HOCK), [(0.0, 0.15, 0.18), (0.4, 0.12, 0.15), (1.0, 0.095, 0.11)], COAT,
            segs=12, cap0=0.04, cap1=0.04)  # gaskin
    cr.ellipsoid(g, V(s, HOCK) + Vector((0, 0.0, 0.05)), (0.1, 0.14, 0.13), COAT, u=10, v=6)  # baked hock
    cr.tube(g, V(s, HOCK), V(s, FETLOCK_B), [(0.0, 0.095, 0.11), (0.5, 0.08, 0.09), (1.0, 0.08, 0.095)], COAT,
            segs=12, cap0=0.04, cap1=0.05)  # metatarsus
    cr.ellipsoid(g, V(s, FETLOCK_B), (0.095, 0.1, 0.11), COAT, u=10, v=6)
    cr.tube(g, V(s, FETLOCK_B), V(s, (0.47, 0.2, 1.87)), [(0.0, 0.08, 0.09), (1.0, 0.07, 0.08)], BELLY,
            segs=10, cap0=0.02, cap1=0.05)
    hoof(g, s, 0.47, 1.81)
    return g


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

# QA limits rescaled from the wolf (withers 3.2-3.45, ruff 3.85, ball 0.1, hip 1.3, tail drop 30):
# the stag stands about 1.3x taller, so withers 4.2-4.5, mane top 4.75, ball 0.09 (slimmer legs), hip height
# 2.3, tail may hang 40 degrees (short white flag).
SPECIES = wc.Species(
    name="Deer", asset_id="creatures-deer-v1",
    description="Red-deer stag for the Greenvale and Silverwood woods: slender legs, long raised neck, big leaf "
                "ears, branched antlers, white rump patch and short white tail; peaceful, flat vertex colours",
    generator_rel="tools/gen/creatures/deer.py",
    min_tris=100, max_tris=4000, max_total=12000, max_materials=5,
    withers_range=(4.2, 4.5), max_torso_top=4.75, ball_radius=0.09, root_pos=ROOT_POS,
    root_box={"sizeStuds": [1.3, 2.0, 4.4], "centreStuds": [0, 3.3, 0]}, hip_height=2.3,
    knee_ratio_range=(0.4, 0.5), max_tail_drop_deg=40.0, shoulder=SHOULDER, carpus=CARPUS,
    tail_chain=(TAIL1, TAIL2, TAIL_TIP), joints=JOINTS, build_all=build_all,
    colour_zones={"back": "Deer_CoatDark along the back line and the upper neck", "belly": "Deer_Belly under the "
                  "chest and belly, throat, muzzle ring, lower jaw, inner ears, pasterns",
                  "rump": "Deer_White rump patch and tail (tail top Deer_CoatDark)",
                  "antlers": "Deer_Antler; hooves, nose and eyes Deer_Black"},
    anatomy={"note": "stag; antlers belong to Deer_Head (hornless hind variant would need a second head build)"},
)
wc.run(SPECIES, "deer.py")
