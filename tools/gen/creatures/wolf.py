"""Wolf creature (Eldoria, Greenvale): 12 rigid mesh parts in the rest pose, RigKind "Quad", DRAFT.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/wolf.py -- \
    [--out assets/source/eldoria-creatures-wolf-v1.blend] \
    [--spec assets/specs/creatures-wolf-v1.json] [--render assets/previews/creatures-wolf-v1] \
    [--report FILE] [--threads N]

FBX for the Studio import (git-ignored): run tools/gen/export_vertex_colors.py with root name `Wolf`
(without "ROOT | ") and output assets/export/handoff/wolf-color/Wolf.fbx; it does not triangulate.
Note: the head and snout reach about 1.2 studs past the front of the rootBox (nose at z = -3.49 vs -2.3);
that is intentional (the rootBox is only the collision box).

Scene: one empty "ROOT | Wolf" at the origin; the 12 Wolf_* meshes are flat direct children, every mesh
has an identity transform and its vertices are baked in rest-pose space (standing, paws on the ground).
Units and axes as goblin.py: geometry is authored in Roblox studs (X right, Y up, Z back, front = -Z)
and creature_common converts to Blender metres (STUD_M = 0.28 m per stud, Z up, front = Blender -Y).
`_FL`/`_BL` parts sit at Roblox X < 0 (left), `_FR`/`_BR` at X > 0; F parts at Z < 0, B parts at Z > 0.
Joint names/order equal CreaturePose.QuadJoints (src/shared/Eldoria/CreaturePose.luau). All four knees
flex with negative X (lower leg folds back toward +Z): Knee_F* is the carpus, Knee_B* the stifle with the
hock bend baked into Wolf_LowerLeg_B*. The tails sway about Y.
Order: build -> QA in memory -> save -> reopen the .blend -> re-measure -> write the spec from the
REOPENED measurements (and compare them with the in-memory QA) -> only then posed preview copies, lights
and camera (never saved). No FBX here (tools/gen/export_vertex_colors.py), no upload, no Studio.
The generator refuses to overwrite an existing .blend or spec. Deterministic, no randomness.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import creature_common as cr  # noqa: E402

cc = cr.cc
REPO = HERE.parents[2]  # tools/gen/creatures -> repository root
ASSET_ID = "creatures-wolf-v1"
SOURCE_REL = "assets/source/eldoria-creatures-wolf-v1.blend"
SPEC_REL = "assets/specs/creatures-wolf-v1.json"
MAIN = "Eldoria | Wolf"
ROOT_NAME = "ROOT | Wolf"
PREFIX = "Wolf_"
MIN_TRIS, MAX_TRIS, MAX_TOTAL = 100, 4000, 9000
MAX_MATERIALS = 5
SHOULDER_HEIGHT_RANGE = (3.2, 3.45)  # top of the body loft (withers), studs
MAX_RUFF_TOP = 3.85  # neck ruff / hackles may rise above the withers
BALL_RADIUS = 0.1  # studs, QA ball that must sit inside both parts of a rotating joint
ROOT_BOX = {"sizeStuds": [2.2, 2.0, 4.6], "centreStuds": [0, 2.3, 0]}  # factory wolf collision root
HIP_HEIGHT = 1.3
BBOX_TOL = 0.001
MAX_TAIL_DROP_DEG = 30.0

cc.PALETTE.update({
    "Wolf_Fur": ((118, 116, 110), 0.0, 0.85),
    "Wolf_FurDark": ((46, 44, 43), 0.0, 0.8),  # saddle, ears, tail tip; also nose, lips, pupils, claws
    "Wolf_FurLight": ((196, 188, 170), 0.0, 0.85),
    "Wolf_Eye": ((222, 164, 40), 0.0, 0.3),
    "Wolf_Tooth": ((232, 226, 208), 0.0, 0.5),
})
FUR, DARK, LIGHT, EYE, TOOTH = ("Wolf_Fur", "Wolf_FurDark", "Wolf_FurLight", "Wolf_Eye", "Wolf_Tooth")

PARTS = ["Torso", "Head", "Tail1", "Tail2", "UpperLeg_FL", "UpperLeg_FR", "UpperLeg_BL", "UpperLeg_BR",
         "LowerLeg_FL", "LowerLeg_FR", "LowerLeg_BL", "LowerLeg_BR"]
NAMES = [PREFIX + p for p in PARTS]

# Rest-pose design points, Roblox world studs (front = -Z). x is given for the RIGHT side (Roblox +X);
# the left side mirrors x. The joint positions in the spec come from here.
ROOT_POS = (0.0, 2.3, 0.0)
NECK = (0.0, 3.0, -1.55)  # neck base in the ruff; Wolf_Head carries neck + skull
SKULL = (0.0, 3.72, -2.36)
TAIL1 = (0.0, 3.02, 2.08)
TAIL2 = (0.0, 2.66, 2.84)
TAIL_TIP = (0.0, 2.26, 3.78)
SHOULDER = (0.47, 2.62, -1.22)
ELBOW = (0.47, 1.92, -1.06)  # baked into Wolf_UpperLeg_F*
CARPUS = (0.47, 1.17, -1.18)  # Knee_F* (~45 % of the shoulder-joint height)
FETLOCK_F = (0.47, 0.30, -1.26)
PAW_F = (0.47, 0.14, -1.42)
HIP = (0.43, 2.66, 1.36)
STIFLE = (0.47, 1.74, 0.98)  # Knee_B*
HOCK = (0.47, 0.88, 1.66)  # baked into Wolf_LowerLeg_B*
FETLOCK_B = (0.47, 0.28, 1.52)
PAW_B = (0.47, 0.14, 1.36)


def V(s, p):
    return Vector((s * p[0], p[1], p[2]))


def tuft(g, base, tip, r, mat, segs=5):
    """Pointed fur tuft (closed tapered cone) from base to tip."""
    cr.tube(g, base, tip, [(0.0, r, r * 0.7), (0.45, r * 0.8, r * 0.55), (1.0, r * 0.12, r * 0.1)], mat,
            segs=segs, cap0=r * 0.3, cap1=0.02)


def loft_z(g, y0, rings, mat, segs=16, e=2.0, cap0=0.06, cap1=0.06):
    """Closed body loft along +Z. rings: (z, top_y, bottom_y, half_width); straight axis at y0."""
    z0, z1 = rings[0][0], rings[-1][0]
    prof = []
    for z, top, bot, hw in rings:
        centre = (top + bot) / 2
        # tube frame along +Z: local x = +X, local z = -Y, so cz = y0 - centre
        prof.append(((z - z0) / (z1 - z0), hw, (top - bot) / 2, 0.0, y0 - centre))
    cr.tube(g, (0, y0, z0), (0, y0, z1), prof, mat, segs=segs, e=e, cap0=cap0, cap1=cap1)


# --------------------------------------------------------------------------- parts
# Body loft rings (z, top_y, bottom_y, half_width): deep chest, tucked waist, haunch, rump.
BODY = [(-2.02, 3.02, 2.42, 0.34), (-1.85, 3.24, 2.06, 0.50), (-1.30, 3.36, 1.96, 0.58),
        (-0.60, 3.30, 2.06, 0.56), (0.20, 3.20, 2.36, 0.47), (0.90, 3.18, 2.50, 0.45),
        (1.50, 3.26, 2.40, 0.52), (2.00, 3.20, 2.56, 0.45), (2.24, 3.05, 2.76, 0.26)]


def body_at(z):
    """Linear (top, bottom, half_width) of the body loft at z (same interpolation as the tube)."""
    for (za, ta, ba, wa), (zb, tb, bb, wb) in zip(BODY, BODY[1:]):
        if za <= z <= zb:
            t = (z - za) / (zb - za)
            return ta + (tb - ta) * t, ba + (bb - ba) * t, wa + (wb - wa) * t
    raise ValueError(z)


def hugging_band(g, zs, upper, mat, segs=16):
    """Colour band that hugs the body loft: a thin closed loft over the back (upper) or the belly."""
    rings = []
    for i, z in enumerate(zs):
        top, bot, hw = body_at(z)
        end = i in (0, len(zs) - 1)
        if upper:
            rings.append((z, top + (0.0 if end else 0.035), top - 0.3, hw * (0.35 if end else 0.8)))
        else:
            rings.append((z, bot + 0.32, bot - (0.0 if end else 0.035), hw * (0.35 if end else 0.72)))
    loft_z(g, (rings[1][1] + rings[1][2]) / 2, rings, mat, segs=segs, e=2.2, cap0=0.03, cap1=0.03)


def build_torso():
    g = cr.Geo()
    loft_z(g, 2.8, BODY, FUR, segs=18, e=2.2, cap0=0.05, cap1=0.05)  # island 0 = body (withers QA)
    hugging_band(g, [-1.05, -0.8, -0.3, 0.3, 0.9, 1.5, 1.9], True, DARK)  # dark saddle
    hugging_band(g, [-1.7, -1.4, -0.9, -0.3, 0.2, 0.5], False, LIGHT)  # light belly
    cr.ellipsoid(g, (0, 2.62, -1.82), (0.38, 0.5, 0.26), LIGHT, u=12, v=6)  # chest bib
    # Neck ruff: a big mane around the neck base plus pointed tufts.
    cr.ellipsoid(g, (0, 3.12, -1.62), (0.6, 0.52, 0.56), FUR, u=14, v=8)
    cr.ellipsoid(g, (0, 2.86, -1.98), (0.44, 0.44, 0.3), LIGHT, u=12, v=6)  # light throat ruff
    for s in (1, -1):
        for base, tip, r in (((0.4, 3.4, -1.55), (0.7, 3.38, -1.18), 0.16),
                             ((0.48, 3.08, -1.6), (0.76, 2.9, -1.28), 0.16),
                             ((0.42, 2.78, -1.75), (0.62, 2.5, -1.55), 0.14),
                             ((0.26, 3.58, -1.42), (0.46, 3.62, -1.04), 0.14),
                             ((0.5, 3.25, -1.25), (0.66, 3.1, -0.9), 0.13)):
            tuft(g, V(s, base), V(s, tip), r, FUR, segs=6)
        tuft(g, V(s, (0.2, 2.5, -1.95)), V(s, (0.24, 2.05, -1.85)), 0.14, LIGHT, segs=6)  # chest fringe
    for base, tip, r in (((0, 3.55, -1.25), (0, 3.6, -0.8), 0.17), ((0, 3.42, -0.9), (0, 3.44, -0.5), 0.13)):
        tuft(g, base, tip, r, DARK, segs=6)  # hackles
    cr.ellipsoid(g, NECK, (0.3, 0.3, 0.3), FUR, u=10, v=6)  # neck joint ball
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), FUR, u=10, v=6)  # tail root ball
    for s in (1, -1):
        cr.ellipsoid(g, V(s, (0.4, 2.98, -1.12)), (0.24, 0.48, 0.38), FUR, u=12, v=8)  # shoulder blade
        cr.ellipsoid(g, V(s, SHOULDER), (0.22, 0.26, 0.3), FUR, u=10, v=6)  # shoulder joint ball
        cr.ellipsoid(g, V(s, (0.36, 2.76, 1.42)), (0.28, 0.52, 0.58), FUR, u=12, v=8)  # haunch
        cr.ellipsoid(g, V(s, HIP), (0.2, 0.24, 0.26), FUR, u=10, v=6)  # hip joint ball
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, NECK, (0.32, 0.32, 0.32), FUR, u=10, v=6)  # neck joint ball (inside the ruff)
    cr.tube(g, NECK, (0, 3.6, -2.2), [(0.0, 0.34, 0.36), (0.6, 0.32, 0.33), (1.0, 0.3, 0.3)], FUR, segs=12,
            cap0=0.1, cap1=0.1)  # neck
    cr.ellipsoid(g, SKULL, (0.4, 0.36, 0.42), FUR, u=14, v=8)
    cr.ellipsoid(g, (0, 3.84, -2.5), (0.3, 0.2, 0.3), DARK, u=10, v=5)  # dark cap / forehead
    # Muzzle: upper snout, lighter lower jaw, black nose, lip line and fangs.
    cr.tube(g, (0, 3.7, -2.55), (0, 3.58, -3.36), [(0.0, 0.27, 0.26), (0.55, 0.21, 0.19), (1.0, 0.14, 0.12)],
            FUR, segs=12, cap0=0.05, cap1=0.06)
    cr.tube(g, (0, 3.5, -2.55), (0, 3.44, -3.2), [(0.0, 0.21, 0.12), (0.6, 0.16, 0.085), (1.0, 0.11, 0.06)],
            LIGHT, segs=10, cap0=0.03, cap1=0.04)
    cr.ellipsoid(g, (0, 3.6, -3.42), (0.1, 0.075, 0.08), DARK, u=10, v=5)
    for s in (1, -1):
        cr.tube(g, V(s, (0.13, 3.48, -2.72)), V(s, (0.09, 3.47, -3.28)), [(0.0, 0.018, 0.022), (1.0, 0.018, 0.022)],
                DARK, segs=6, cap0=0.01, cap1=0.01)  # lip line
        cr.tube(g, V(s, (0.08, 3.47, -3.18)), V(s, (0.08, 3.37, -3.18)), [(0.0, 0.024, 0.024), (1.0, 0.004, 0.004)],
                TOOTH, segs=6, cap0=0.005, cap1=0.005)  # fang
        rot = Matrix.Rotation(math.radians(-18 * s), 3, "Z")
        cr.ellipsoid(g, V(s, (0.19, 3.8, -2.72)), (0.085, 0.05, 0.05), EYE, rot=rot, u=8, v=5)
        cr.ellipsoid(g, V(s, (0.2, 3.8, -2.755)), (0.025, 0.035, 0.02), DARK, u=6, v=4)  # pupil
        cr.ellipsoid(g, V(s, (0.32, 3.56, -2.32)), (0.18, 0.22, 0.26), LIGHT, u=10, v=6)  # cheek fur
        tuft(g, V(s, (0.36, 3.5, -2.25)), V(s, (0.62, 3.36, -2.0)), 0.14, LIGHT)  # cheek tuft
        # Pointed upright ear: flat front-back, swept slightly out and back.
        cr.tube(g, V(s, (0.22, 3.92, -2.28)), V(s, (0.32, 4.48, -2.16)),
                [(0.0, 0.16, 0.08), (0.5, 0.11, 0.06), (1.0, 0.015, 0.015)], DARK, segs=6, cap0=0.02, cap1=0.02)
        cr.tube(g, V(s, (0.22, 3.96, -2.33)), V(s, (0.3, 4.34, -2.25)),
                [(0.0, 0.1, 0.03), (1.0, 0.02, 0.01)], LIGHT, segs=6, cap0=0.01, cap1=0.01)  # inner ear
    return g


def build_tail1():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL1, (0.2, 0.2, 0.2), FUR, u=10, v=6)
    cr.tube(g, TAIL1, TAIL2, [(0.0, 0.18, 0.18), (0.5, 0.23, 0.24), (1.0, 0.26, 0.28)], FUR, segs=10,
            cap0=0.05, cap1=0.1)
    cr.ellipsoid(g, TAIL2, (0.22, 0.22, 0.22), FUR, u=10, v=6)  # Tail2 joint ball
    return g


def build_tail2():
    g = cr.Geo()
    cr.ellipsoid(g, TAIL2, (0.25, 0.25, 0.25), FUR, u=10, v=6)
    cr.tube(g, TAIL2, TAIL_TIP, [(0.0, 0.26, 0.28), (0.35, 0.31, 0.33), (0.7, 0.25, 0.26), (1.0, 0.12, 0.12)],
            FUR, segs=12, cap0=0.05, cap1=0.12)
    tip = Vector(TAIL2) + (Vector(TAIL_TIP) - Vector(TAIL2)) * 0.9
    d = (Vector(TAIL_TIP) - Vector(TAIL2)).normalized()
    cr.tube(g, tip - d * 0.25, tip + d * 0.3, [(0.0, 0.2, 0.21), (0.5, 0.16, 0.16), (1.0, 0.03, 0.03)], DARK,
            segs=10, cap0=0.05, cap1=0.03)  # dark tail tip
    for s in (1, -1):
        tuft(g, Vector(TAIL2) + d * 0.35 + Vector((0.2 * s, 0, 0)),
             Vector(TAIL2) + d * 0.8 + Vector((0.36 * s, -0.08, 0)), 0.1, FUR)  # bushy side flare
    return g


def build_upper_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, SHOULDER), (0.26, 0.3, 0.3), FUR, u=10, v=6)
    cr.tube(g, V(s, SHOULDER), V(s, ELBOW), [(0.0, 0.22, 0.27), (0.5, 0.2, 0.24), (1.0, 0.16, 0.18)], FUR,
            segs=10, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, V(s, ELBOW) + Vector((0, 0.02, 0.06)), (0.16, 0.17, 0.18), FUR, u=8, v=5)  # elbow
    cr.tube(g, V(s, ELBOW), V(s, CARPUS), [(0.0, 0.14, 0.16), (0.5, 0.12, 0.13), (1.0, 0.1, 0.11)], FUR,
            segs=10, cap0=0.04, cap1=0.04)  # forearm
    cr.ellipsoid(g, V(s, CARPUS), (0.13, 0.13, 0.13), FUR, u=8, v=5)
    return g


def paw(g, s, centre):
    c = V(s, centre)
    cr.ellipsoid(g, c, (0.15, 0.14, 0.22), FUR, u=10, v=6)
    for dx in (-0.08, 0.0, 0.08):
        cr.ellipsoid(g, c + Vector((dx, -0.06, -0.19)), (0.05, 0.07, 0.07), FUR, u=6, v=4)  # toe
        cr.ellipsoid(g, c + Vector((dx, -0.08, -0.27)), (0.02, 0.03, 0.04), DARK, u=6, v=4)  # claw


def build_lower_leg_front(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, CARPUS), (0.13, 0.13, 0.13), FUR, u=8, v=5)
    cr.tube(g, V(s, CARPUS), V(s, FETLOCK_F), [(0.0, 0.11, 0.12), (0.6, 0.095, 0.1), (1.0, 0.1, 0.1)], FUR,
            segs=10, cap0=0.04, cap1=0.06)
    paw(g, s, PAW_F)
    return g


def build_upper_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, HIP), (0.24, 0.28, 0.3), FUR, u=10, v=6)
    cr.tube(g, V(s, HIP), V(s, STIFLE), [(0.0, 0.29, 0.42), (0.45, 0.26, 0.36), (1.0, 0.16, 0.18)], FUR,
            segs=14, cap0=0.06, cap1=0.04)  # muscular thigh
    cr.ellipsoid(g, V(s, STIFLE), (0.15, 0.15, 0.15), FUR, u=8, v=5)
    return g


def build_lower_leg_back(s):
    g = cr.Geo()
    cr.ellipsoid(g, V(s, STIFLE), (0.15, 0.15, 0.15), FUR, u=8, v=5)
    cr.tube(g, V(s, STIFLE), V(s, HOCK), [(0.0, 0.14, 0.17), (0.4, 0.12, 0.15), (1.0, 0.08, 0.09)], FUR,
            segs=10, cap0=0.04, cap1=0.04)  # tibia (gaskin)
    cr.ellipsoid(g, V(s, HOCK) + Vector((0, 0.02, 0.03)), (0.1, 0.12, 0.12), FUR, u=8, v=5)  # baked hock
    cr.tube(g, V(s, HOCK), V(s, FETLOCK_B), [(0.0, 0.09, 0.1), (1.0, 0.095, 0.1)], FUR, segs=10, cap0=0.04,
            cap1=0.06)  # metatarsus
    paw(g, s, PAW_B)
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
QUAD_JOINTS = ["Root", "Neck", "Tail1", "Tail2", "Shoulder_FL", "Shoulder_FR", "Hip_BL", "Hip_BR", "Knee_FL",
               "Knee_FR", "Knee_BL", "Knee_BR"]  # copy of CreaturePose.QuadJoints, checked in QA
BALL_JOINTS = QUAD_JOINTS[1:]

# Preview poses: Motor6D.Transform XYZ degrees, Roblox axes, SampleQuad-style single-axis values.
POSES = {
    "walk-contact": {"Shoulder_FL": (28, 0, 0), "Shoulder_FR": (-28, 0, 0), "Hip_BL": (-30, 0, 0),
                     "Hip_BR": (30, 0, 0), "Tail1": (0, 14, 0), "Tail2": (0, 6, 0), "Neck": (-3, 0, 0)},
    "walk-passing": {"Knee_FL": (-38, 0, 0), "Knee_BR": (-38, 0, 0)},
    "attack-lunge": {"Shoulder_FL": (34, 0, 0), "Shoulder_FR": (34, 0, 0), "Hip_BL": (-12, 0, 0),
                     "Hip_BR": (-12, 0, 0), "Knee_FL": (-10, 0, 0), "Knee_FR": (-10, 0, 0), "Neck": (-22, 0, 0)},
    "idle": {},
}


# --------------------------------------------------------------------------- scene
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="wolf.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--spec", default=str(REPO / SPEC_REL))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None)
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def build_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    geos = build_all()
    col = bpy.data.collections.new(MAIN)
    scene.collection.children.link(col)
    root = bpy.data.objects.new(ROOT_NAME, None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 0.2
    col.objects.link(root)
    objs = {}
    for part in PARTS:
        obj = bpy.data.objects.new(PREFIX + part, cr.make_mesh(PREFIX + part, geos[part]))
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        objs[part] = obj
    bpy.context.view_layer.update()
    return geos, root, objs


def measure(objs):
    out = {}
    for part in PARTS:
        centre, size, lo, hi = cr.bbox_studs(objs[part])
        out[part] = {"centre": [round(c + 0.0, 4) for c in centre], "size": [round(c + 0.0, 4) for c in size],
                     "lo": [round(c, 4) for c in lo], "hi": [round(c, 4) for c in hi]}
    return out


def overall(meas):
    lo = [min(meas[p]["lo"][i] for p in PARTS) for i in range(3)]
    hi = [max(meas[p]["hi"][i] for p in PARTS) for i in range(3)]
    return {"lo": lo, "hi": hi, "size": [round(hi[i] - lo[i], 4) for i in range(3)]}


def side_of(name):
    """(x sign, z sign) expected for a part or joint name: L = -X, R = +X, F = -Z, B = +Z; 0 = free."""
    xs = zs = 0
    for suffix, x, z in (("_FL", -1, -1), ("_FR", 1, -1), ("_BL", -1, 1), ("_BR", 1, 1)):
        if name.endswith(suffix):
            xs, zs = x, z
    if name in ("Head", "Neck"):
        zs = -1
    if name.startswith("Tail"):
        zs = 1
    return xs, zs


def qa(geos, root, objs):
    report = {"parts": {}, "errors": [], "warnings": []}
    err = report["errors"]
    total = 0
    meas = measure(objs)
    if sorted(o.name for o in bpy.data.objects if o.type == "MESH") != sorted(NAMES):
        err.append("mesh object names differ from the 12 expected part names")
    if [j[0] for j in JOINTS] != QUAD_JOINTS:
        err.append("joint order differs from CreaturePose.QuadJoints")
    for part in PARTS:
        obj = objs[part]
        r = cc.qa_mesh(obj, max_tris=MAX_TRIS, max_materials=MAX_MATERIALS)
        r["bbox"] = meas[part]
        report["parts"][part] = r
        err += [f"{part}: {e}" for e in r["errors"]]
        if r["triangles"] < MIN_TRIS:
            err.append(f"{part}: {r['triangles']} tris < {MIN_TRIS}")
        if obj.parent is not root:
            err.append(f"{part}: not a direct child of {ROOT_NAME}")
        if obj.name != PREFIX + part:
            err.append(f"{part}: bad object name {obj.name}")
        # Side and quadrant rules in Roblox and Blender axes (Blender X = -Roblox X, Blender Y = Roblox Z).
        cx, cz = meas[part]["centre"][0], meas[part]["centre"][2]
        n = len(obj.data.vertices)
        bx = sum(v.co.x for v in obj.data.vertices) / n
        by = sum(v.co.y for v in obj.data.vertices) / n
        xs, zs = side_of(part)
        if xs and not (cx * xs > 0 and bx * xs < 0):
            err.append(f"{part}: wrong side, Roblox X {cx}, Blender X {bx:.3f}")
        if not xs and abs(cx) > 1e-3:
            err.append(f"{part}: centre part not centred (Roblox X {cx})")
        if zs and not (cz * zs > 0 and by * zs > 0):
            err.append(f"{part}: wrong front/back, Roblox Z {cz}, Blender Y {by:.3f}")
        total += r["triangles"]
    for name, parent, child, pos in JOINTS:
        xs, zs = side_of(name)
        if xs and not pos[0] * xs > 0:
            err.append(f"joint {name}: x {pos[0]} on the wrong side")
        if zs and not pos[2] * zs > 0:
            err.append(f"joint {name}: z {pos[2]} on the wrong end")
        if child != name and side_of(child) != side_of(name) and name != "Root" and xs:
            err.append(f"joint {name}: child {child} on another side")
    if root.parent is not None or any(abs(x) > 1e-9 for x in root.location) or any(
            abs(x) > 1e-9 for x in root.rotation_euler) or any(abs(x - 1) > 1e-9 for x in root.scale):
        err.append("ROOT not at identity")
    report["totalTriangles"] = total
    if total > MAX_TOTAL:
        err.append(f"total {total} tris > {MAX_TOTAL}")
    ov = overall(meas)
    report["bboxStuds"] = ov
    if abs(ov["lo"][1]) > 0.01:
        err.append(f"lowest y {ov['lo'][1]} not at ground")
    for leg in ("FL", "FR", "BL", "BR"):
        if abs(meas["LowerLeg_" + leg]["lo"][1]) > 0.01:
            err.append(f"LowerLeg_{leg}: lowest y {meas['LowerLeg_' + leg]['lo'][1]} not at ground")
    # Withers = top of the body loft (first island of the torso, built in studs); the neck ruff and
    # hackles may stand above it, up to MAX_RUFF_TOP.
    tg = geos["Torso"]
    f0, f1 = tg.islands[0]
    withers = round(max(tg.verts[i].y for f in tg.faces[f0:f1] for i in f), 4)
    report["withersStuds"] = withers
    report["torsoTopStuds"] = meas["Torso"]["hi"][1]
    if not SHOULDER_HEIGHT_RANGE[0] <= withers <= SHOULDER_HEIGHT_RANGE[1]:
        err.append(f"withers {withers} outside {SHOULDER_HEIGHT_RANGE}")
    if meas["Torso"]["hi"][1] > MAX_RUFF_TOP:
        err.append(f"torso top {meas['Torso']['hi'][1]} > {MAX_RUFF_TOP}")
    if abs(ROOT_BOX["centreStuds"][1] - ROOT_POS[1]) > 1e-9:
        err.append("rootBox centre differs from Root joint")
    if abs((ROOT_BOX["centreStuds"][1] - ROOT_BOX["sizeStuds"][1] / 2) - HIP_HEIGHT) > 1e-6:
        err.append("rootBox bottom differs from hipHeightStuds")
    # Knee_F at ~45 % of the shoulder-joint height; tail axis at most 30 degrees below horizontal.
    ratio = CARPUS[1] / SHOULDER[1]
    report["frontKneeHeightRatio"] = round(ratio, 3)
    if not 0.4 <= ratio <= 0.5:
        err.append(f"Knee_F height ratio {ratio:.3f} outside 0.40..0.50")
    report["tailDropDegrees"] = []
    for a, b in ((TAIL1, TAIL2), (TAIL2, TAIL_TIP)):
        d = Vector(b) - Vector(a)
        drop = math.degrees(math.atan2(-d.y, math.hypot(d.x, d.z)))
        report["tailDropDegrees"].append(round(drop, 2))
        if d.z <= 0 or drop > MAX_TAIL_DROP_DEG:
            err.append(f"tail segment drops {drop:.1f} deg (> {MAX_TAIL_DROP_DEG}) or does not point to +Z")
    # Joint balls: inside at least one closed island of BOTH adjacent parts (per-island ray parity).
    solids = {p: cr.Solid(geos[p]) for p in PARTS}
    by_name = {j[0]: j for j in JOINTS}
    report["jointBalls"] = []
    for jn in BALL_JOINTS:
        _n, parent, child, pos = by_name[jn]
        for part in (parent, child):
            outside, n = cr.ball_outside(solids[part], pos, BALL_RADIUS)
            report["jointBalls"].append({"joint": jn, "part": part, "radius": BALL_RADIUS, "outside": outside,
                                         "samples": n})
            if outside:
                err.append(f"joint {jn}: ball r={BALL_RADIUS} not inside {part} ({outside}/{n} outside)")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        err.append("absolute paths stored")
    return report


def spec_dict(report, meas):
    """Spec from the REOPENED file's measurements (meas); tris/materials from the reopened meshes too."""
    mats = []
    for name in sorted({m for p in PARTS for m in report["parts"][p]["material_names"]}):
        rgb, metallic, rough = cc.PALETTE[name]
        mats.append({"name": name, "baseColourLinearRGB": [round(cc.srgb_to_linear(c / 255.0), 5) for c in rgb],
                     "srgb255": list(rgb), "metallic": metallic, "roughness": rough})
    parts = []
    for part in PARTS:
        r = report["parts"][part]
        parts.append({"name": PREFIX + part, "tris": r["triangles"], "materials": r["material_names"],
                      "bboxCentreStuds": meas[part]["centre"], "bboxSizeStuds": meas[part]["size"]})
    ov = overall(meas)
    return {
        "id": ASSET_ID,
        "category": "creature",
        "creature": "Wolf",
        "rigKind": "Quad",
        "status": "draft, not verified in Studio",
        "description": "Grey timber wolf for Greenvale: lean, long-legged, thick neck ruff, pointed ears, "
                       "bushy dark-tipped tail; stylised low-poly, flat vertex colours like the Goblin",
        "source": SOURCE_REL,
        "generator": "tools/gen/creatures/wolf.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "units": {
            "blenderUnit": "metre", "studM": cc.STUD_M,
            "blenderAxes": "Z up, front faces Blender -Y",
            "robloxFromBlender": "Roblox X = -Blender X, Roblox Y = Blender Z, Roblox Z = Blender Y (studs = metres / studM)",
            "robloxAxes": "X right, Y up, Z back, front faces Roblox -Z, ground y = 0",
            "leftRightRule": "_FL/_BL parts at Roblox X < 0 (Blender +X); _FR/_BR parts at Roblox X > 0 (Blender -X); "
                             "F parts at Roblox Z < 0, B parts and tails at Roblox Z > 0",
        },
        "measuredFrom": "reopened .blend (save -> reopen -> measure)",
        "bboxStuds": ov,
        "withersStuds": report["withersStuds"],
        "torsoTopStuds": meas["Torso"]["hi"][1],
        "withersNote": "withers = top of the body loft; torsoTop includes the neck ruff and hackles",
        "meshTransforms": "all 12 meshes are flat children of 'ROOT | Wolf' with identity transforms; "
                          "vertices baked in rest-pose space, mesh pivot = world origin; no root mesh",
        "rootBox": {**ROOT_BOX, "hipHeightStuds": HIP_HEIGHT},
        "budgets": {"minTrisPerPart": MIN_TRIS, "maxTrisPerPart": MAX_TRIS, "maxTrisTotal": MAX_TOTAL,
                    "maxMaterialsPerPart": MAX_MATERIALS, "note": "project targets, not verified Roblox limits"},
        "totalTriangles": sum(p["tris"] for p in parts),
        "parts": parts,
        "joints": [{"name": n, "parentPart": ("HumanoidRootPart" if p == "HumanoidRootPart" else PREFIX + p),
                    "childPart": PREFIX + c, "positionStuds": [round(x + 0.0, 4) for x in pos]}
                   for n, p, c, pos in JOINTS],
        "jointPositionNote": "design constants of the rest pose (Roblox axes). Each Motor6D pivot sits at "
                             "positionStuds: C0 = parentPart.CFrame:Inverse() * CFrame.new(positionStuds), "
                             "C1 = childPart.CFrame:Inverse() * CFrame.new(positionStuds) (axis-aligned). Knee_F* is "
                             "the carpus, Knee_B* the stifle (hock bend baked into Wolf_LowerLeg_B*). QA checks a ball "
                             f"of radius {BALL_RADIUS} studs around each rotating joint lies inside both parts",
        "anatomy": {"kneeFlexion": "all four knees flex with negative X (lower leg folds back toward +Z)",
                    "tail": "rest axis along +Z, Tail1/Tail2 drop "
                            f"{report['tailDropDegrees']} degrees below horizontal; sway about Y",
                    "frontKneeHeightRatio": report["frontKneeHeightRatio"]},
        "materials": mats,
        "previewPosesDegrees": {"note": "Motor6D.Transform XYZ degrees, Roblox axes; +X swings a hanging limb "
                                        "forward; single-axis values as in CreaturePose.SampleQuad",
                                **{k: {j: list(a) for j, a in v.items()} for k, v in POSES.items()}},
        "unverified": ["Studio import and scale feel", "animation seams", "hitbox and collision",
                       "vertex-colour baking", "Roblox triangle and moderation limits",
                       "Motor6D C0/C1 built from these positions in Studio"],
    }


def posed_copies(label, pose):
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    cfs = cr.pose_matrices([(n, p, c, pos) for n, p, c, pos in JOINTS if p != "HumanoidRootPart"], pose,
                           "Torso")
    for part in PARTS:
        src = bpy.data.objects[PREFIX + part]
        o = bpy.data.objects.new(f"{label} | {src.name}", src.data)
        o.matrix_world = cr.blender_matrix(cfs[part])
        col.objects.link(o)
    return col


def render_all(out_dir, threads):
    out = Path(out_dir)
    if not out.is_absolute():
        out = REPO / out  # a relative path must land in the repository, not the drive root
    files = []
    main = bpy.data.collections[MAIN]
    posed = {k: posed_copies(k, v) for k, v in POSES.items()}
    cr.set_visible({MAIN})
    lo, hi = cr.world_bounds(main)
    files += cc.render_views(out, "standing-", lo, hi,
                             views=("front", "side", "back", "three-quarter", "left-three-quarter"),
                             resolution=(900, 700), threads=threads, samples=32)
    head = bpy.data.objects[PREFIX + "Head"]
    hlo, hhi = cc.bounds(head)
    files += cc.render_views(out, "head-", hlo - Vector((0.05, 0.05, 0.05)), hhi + Vector((0.05, 0.05, 0.05)),
                             views=("front", "side"), resolution=(640, 640), threads=threads, samples=32,
                             margin=1.1)
    for label, col in posed.items():
        cr.set_visible({col.name})
        lo, hi = cr.world_bounds(col)
        files += cc.render_views(out, f"{label}-", lo, hi, views=("side", "three-quarter"), resolution=(900, 700),
                                 threads=threads, samples=32)
    return files


def main():
    args = parse_args()
    out, spec_path = Path(args.out).resolve(), Path(args.spec).resolve()
    for f in (out, spec_path):
        if f.exists():
            raise SystemExit(f"{f} exists; refusing to overwrite (use a scratch path or remove your own file)")
    print("BLENDER", bpy.app.version_string)
    geos, root, objs = build_scene()
    report = qa(geos, root, objs)
    for part in PARTS:
        r = report["parts"][part]
        print(f"QA {part:12s} tris={r['triangles']:5d} mats={r['materials']} size={r['bbox']['size']} "
              f"centre={r['bbox']['centre']} errors={r['errors']}")
    print(f"TOTAL tris={report['totalTriangles']} bbox={report['bboxStuds']} withers={report['withersStuds']} "
          f"tailDrop={report['tailDropDegrees']} kneeRatio={report['frontKneeHeightRatio']}")
    for b in report["jointBalls"]:
        print(f"BALL {b['joint']:12s} {b['part']:12s} outside={b['outside']}/{b['samples']}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    # Reopen the saved file, re-measure, compare with the in-memory QA, then write the spec from the reopen.
    bpy.ops.wm.open_mainfile(filepath=str(out))
    objs2 = {p: bpy.data.objects[PREFIX + p] for p in PARTS}
    meas = measure(objs2)
    bad = []
    for part in PARTS:
        for mk in ("centre", "size"):
            for a, b in zip(report["parts"][part]["bbox"][mk], meas[part][mk]):
                if abs(a - b) > BBOX_TOL:
                    bad.append(f"{part} {mk} {a} vs {b}")
        if not (objs2[part].parent and objs2[part].parent.name == ROOT_NAME):
            bad.append(f"{part}: parent lost")
        tris = cc.triangle_count(objs2[part])
        if tris != report["parts"][part]["triangles"]:
            bad.append(f"{part}: tris {tris} after reopen")
        if [s.name for s in objs2[part].data.materials if s] != report["parts"][part]["material_names"]:
            bad.append(f"{part}: materials changed after reopen")
    print("REOPEN re-measure mismatches:", bad)
    if bad:
        raise SystemExit("reopen check failed: " + "; ".join(bad))
    spec = spec_dict(report, meas)
    cc.write_json(spec_path, spec)
    print(f"SPEC {spec_path}")
    if args.render:
        for f in render_all(args.render, args.threads):
            print("RENDER", f)


main()
