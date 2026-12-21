"""Goblin creature (Eldoria): 13 rigid mesh parts in the rest pose, DRAFT, Blender step only.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/goblin.py -- \
    [--out assets/source/eldoria-creatures-goblin-v1.blend] \
    [--spec assets/specs/creatures-goblin-v1.json] [--render assets/previews/creatures-goblin-v1] \
    [--report FILE] [--threads N]

Scene: one empty "ROOT | Goblin" at the origin; the 13 Goblin_* meshes are flat direct children, every
mesh has an identity transform and its vertices are baked in rest-pose space (standing, arms hanging
slightly forward, feet at ground). Units: Blender metre, STUD_M = 0.28 m per stud, Z up, front = -Y.
Roblox position = (-x, z, y) / STUD_M studs: Roblox X = -Blender X, Y = Blender Z, Z = Blender Y,
front = Roblox -Z. `_L` parts (and the shield) sit at Roblox X < 0, `_R` parts (and the dagger) at X > 0.
Order: build -> QA in memory -> save -> write spec -> reopen the .blend and re-measure against the spec
-> only then posed preview copies, lights and camera (never saved). No FBX, no upload, no Studio.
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
REPO = HERE.parents[1]
ASSET_ID = "creatures-goblin-v1"
SOURCE_REL = "assets/source/eldoria-creatures-goblin-v1.blend"
SPEC_REL = "assets/specs/creatures-goblin-v1.json"
RENDER_REL = "assets/previews/creatures-goblin-v1"
MAIN = "Eldoria | Goblin"
ROOT_NAME = "ROOT | Goblin"
MIN_TRIS, MAX_TRIS, MAX_TOTAL = 100, 2500, 12000
MAX_MATERIALS = 5
HEIGHT_RANGE = (3.9, 4.1)
BALL_RADIUS = 0.12  # studs, QA ball that must sit inside both parts of a rotating joint
ROOT_BOX = {"sizeStuds": [1.9, 2.0, 1.3], "centreStuds": [0, 2.4, 0]}  # src/server/EldoriaServer.server.luau:620
HIP_HEIGHT = 1.4
BBOX_TOL = 0.001

cc.PALETTE.update({
    "Goblin_Skin": ((112, 142, 62), 0.0, 0.7),
    "Goblin_SkinDark": ((70, 96, 44), 0.0, 0.75),
    "Goblin_Leather": ((170, 122, 54), 0.0, 0.8),
    "Goblin_Cloth": ((112, 30, 42), 0.0, 0.9),
    "Goblin_Wood": ((122, 82, 46), 0.0, 0.8),
    "Goblin_Iron": ((106, 86, 74), 0.25, 0.65),
    "Goblin_Eye": ((232, 202, 40), 0.0, 0.3),
    "Goblin_Tooth": ((222, 208, 172), 0.0, 0.55),
})
SKIN, DARK, LEATHER, CLOTH, WOOD, IRON, EYE, TOOTH = (
    "Goblin_Skin", "Goblin_SkinDark", "Goblin_Leather", "Goblin_Cloth", "Goblin_Wood", "Goblin_Iron",
    "Goblin_Eye", "Goblin_Tooth")

PARTS = ["Torso", "Head", "UpperArm_L", "LowerArm_L", "UpperArm_R", "LowerArm_R", "Thigh_L", "Shin_L",
         "Thigh_R", "Shin_R", "Dagger", "Shield", "Rags"]
NAMES = ["Goblin_" + p for p in PARTS]

# Rest-pose design points, Roblox world studs (front = -Z). x is given for the character's right side
# (Roblox +X); the left side mirrors x. The joint positions in the spec come from here.
HIP = (0.38, 1.50, 0.0)
KNEE = (0.42, 0.85, -0.18)
ANKLE = (0.42, 0.22, -0.02)
SHOULDER = (0.80, 2.80, -0.34)
ELBOW = (0.92, 2.15, -0.40)
WRIST = (0.95, 1.50, -0.65)
NECK = (0.0, 3.05, -0.40)
WAIST = (0.0, 1.60, 0.0)
ROOT_POS = (0.0, 2.4, 0.0)
HEAD_C = (0.0, 3.55, -0.62)
DAGGER_DIR = Vector((0.0, 0.35, -0.94)).normalized()
SHIELD_N = Vector((0.707, 0.0, -0.707))  # right-side convention; mirrored for the left forearm


def V(s, p):
    return Vector((s * p[0], p[1], p[2]))


def hand_centre():
    return Vector(WRIST) + (Vector(WRIST) - Vector(ELBOW)).normalized() * 0.12


def dagger_grip(s=1):
    return V(s, hand_centre())


def shield_centre(s=-1):
    mid = (Vector(ELBOW) + Vector(WRIST)) / 2
    return V(s, mid) + Vector((s * SHIELD_N.x, 0, SHIELD_N.z)) * 0.26


# --------------------------------------------------------------------------- parts
def build_torso():
    g = cr.Geo()
    cr.tube(g, (0, 1.40, 0.12), (0, 3.02, -0.42),
            [(0.0, 0.42, 0.32), (0.2, 0.52, 0.42), (0.45, 0.55, 0.43), (0.7, 0.6, 0.38), (0.9, 0.55, 0.30),
             (1.0, 0.3, 0.22)], SKIN, segs=14, cap0=0.1, cap1=0.1)
    cr.ellipsoid(g, (0, 1.9, -0.36), (0.44, 0.34, 0.28), DARK, u=12, v=6)  # pot belly
    cr.ellipsoid(g, (0, 2.85, 0.0), (0.38, 0.30, 0.30), SKIN, u=10, v=6)  # hunched back
    cr.tube(g, (0, 2.0, -0.08), (0, 2.85, -0.35),
            [(0.0, 0.6, 0.49), (0.5, 0.65, 0.46), (0.9, 0.6, 0.36), (1.0, 0.48, 0.24)], LEATHER, segs=14,
            cap0=0.0, cap1=0.03)  # ragged leather vest
    cr.ellipsoid(g, NECK, (0.25, 0.25, 0.25), SKIN, u=10, v=6)  # neck joint ball
    for s in (1, -1):
        cr.ellipsoid(g, V(s, SHOULDER), (0.3, 0.28, 0.28), SKIN, u=10, v=6)  # shoulder
        cr.ellipsoid(g, V(s, HIP), (0.3, 0.3, 0.3), SKIN, u=10, v=6)  # pelvis / hip joint ball
    return g


def build_head():
    g = cr.Geo()
    cr.ellipsoid(g, HEAD_C, (0.46, 0.45, 0.48), SKIN, u=16, v=10)
    cr.ellipsoid(g, NECK, (0.22, 0.22, 0.22), SKIN, u=10, v=6)  # neck joint ball (chin to neck)
    cr.tube(g, (0, 3.55, -0.95), (0, 3.40, -1.30),
            [(0.0, 0.11, 0.13), (0.5, 0.09, 0.10), (1.0, 0.035, 0.04)], SKIN, segs=8, cap1=0.05)  # long nose
    cr.ellipsoid(g, (0, 3.74, -1.02), (0.4, 0.07, 0.10), DARK, u=12, v=5)  # heavy brow
    cr.ellipsoid(g, (0, 3.31, -1.02), (0.22, 0.035, 0.08), DARK, u=10, v=4)  # mouth
    for s in (1, -1):
        cr.ellipsoid(g, (0.2 * s, 3.64, -1.04), (0.09, 0.07, 0.06), EYE, u=8, v=5)
        cr.ellipsoid(g, (0.2 * s, 3.64, -1.085), (0.03, 0.04, 0.02), DARK, u=6, v=4)  # pupil
        cr.ellipsoid(g, (0.12 * s, 3.29, -1.04), (0.035, 0.07, 0.035), TOOTH, u=6, v=4)  # underbite tusk
        # Broad pointed ear swept out, up and back.
        base = Vector((0.42 * s, 3.62, -0.55))
        d = Vector((0.85 * s, 0.35, 0.40))
        cr.tube(g, base, base + d.normalized() * 0.85,
                [(0.0, 0.20, 0.08), (0.3, 0.21, 0.06), (0.7, 0.13, 0.04), (1.0, 0.02, 0.015)], SKIN, segs=8,
                cap0=0.0, cap1=0.05)
    return g


def build_upper_arm(s):
    g = cr.Geo()
    cr.tube(g, V(s, SHOULDER), V(s, ELBOW),
            [(0.0, 0.22, 0.22), (0.3, 0.20, 0.20), (1.0, 0.17, 0.17)], SKIN, segs=10, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, V(s, SHOULDER), (0.26, 0.26, 0.26), SKIN, u=10, v=6)
    cr.ellipsoid(g, V(s, ELBOW), (0.2, 0.2, 0.2), SKIN, u=10, v=6)
    return g


def build_lower_arm(s):
    g = cr.Geo()
    cr.tube(g, V(s, ELBOW), V(s, WRIST),
            [(0.0, 0.17, 0.17), (0.4, 0.15, 0.15), (1.0, 0.11, 0.11)], SKIN, segs=10, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, V(s, ELBOW), (0.2, 0.2, 0.2), SKIN, u=10, v=6)
    h = V(s, hand_centre())
    cr.ellipsoid(g, h, (0.16, 0.15, 0.16), SKIN, u=10, v=6)  # palm
    if s > 0:  # right: fist closed around the dagger grip
        for i, x in enumerate((-0.11, -0.04, 0.04, 0.11)):
            cr.ellipsoid(g, h + Vector((x, -0.04, -0.13)), (0.05, 0.06, 0.07), SKIN, u=6, v=4)
        cr.ellipsoid(g, h + Vector((-0.14, 0.04, -0.06)), (0.05, 0.05, 0.09), SKIN, u=6, v=4)  # thumb
    else:  # left: loose clawed fingers
        for x in (-0.09, 0.0, 0.09):
            cr.ellipsoid(g, h + Vector((x, -0.17, -0.05)), (0.04, 0.11, 0.04), SKIN, u=6, v=4)
            cr.ellipsoid(g, h + Vector((x, -0.29, -0.05)), (0.02, 0.04, 0.02), TOOTH, u=6, v=4)
    return g


def build_thigh(s):
    g = cr.Geo()
    cr.tube(g, V(s, HIP), V(s, KNEE),
            [(0.0, 0.26, 0.26), (0.4, 0.23, 0.24), (1.0, 0.17, 0.17)], SKIN, segs=10, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, V(s, HIP), (0.26, 0.26, 0.26), SKIN, u=10, v=6)
    cr.ellipsoid(g, V(s, KNEE), (0.2, 0.2, 0.2), SKIN, u=10, v=6)
    return g


def build_shin(s):
    g = cr.Geo()
    cr.tube(g, V(s, KNEE), V(s, ANKLE),
            [(0.0, 0.18, 0.18), (0.5, 0.14, 0.15), (1.0, 0.10, 0.10)], SKIN, segs=10, cap0=0.05, cap1=0.03)
    cr.ellipsoid(g, V(s, KNEE), (0.2, 0.2, 0.2), SKIN, u=10, v=6)
    fx = s * ANKLE[0]
    cr.ellipsoid(g, (fx, 0.12, -0.22), (0.18, 0.12, 0.38), SKIN, u=10, v=6)  # foot
    cr.ellipsoid(g, (fx, 0.14, 0.02), (0.14, 0.14, 0.14), SKIN, u=8, v=5)  # heel
    for dx in (-0.1, 0.0, 0.1):
        cr.ellipsoid(g, (fx + dx, 0.08, -0.62), (0.06, 0.08, 0.1), SKIN, u=6, v=4)  # toe
        cr.ellipsoid(g, (fx + dx, 0.07, -0.74), (0.02, 0.03, 0.04), TOOTH, u=6, v=4)  # claw
    return g


def build_dagger():
    g = cr.Geo()
    grip = dagger_grip(1)
    d = DAGGER_DIR
    cr.tube(g, grip - d * 0.2, grip + d * 0.2,
            [(0.0, 0.055, 0.055), (0.5, 0.065, 0.065), (1.0, 0.055, 0.055)], LEATHER, segs=8, cap0=0.03,
            cap1=0.03)
    cr.tube(g, grip + d * 0.22 + Vector((-0.14, 0, 0)), grip + d * 0.22 + Vector((0.14, 0, 0)),
            [(0.0, 0.04, 0.05), (1.0, 0.04, 0.05)], IRON, segs=8, cap0=0.02, cap1=0.02)  # cross guard
    cr.tube(g, grip + d * 0.24, grip + d * 1.10,
            [(0.0, 0.03, 0.11), (0.35, 0.03, 0.10), (0.75, 0.025, 0.06), (1.0, 0.01, 0.02)], IRON, segs=8,
            cap0=0.0, cap1=0.06)  # rusty blade
    cr.ellipsoid(g, grip - d * 0.24, (0.06, 0.06, 0.06), WOOD, u=8, v=4)  # pommel
    return g


def build_shield():
    g = cr.Geo()
    s = -1
    n = Vector((s * SHIELD_N.x, 0, SHIELD_N.z))
    c = shield_centre(s)
    r = 0.44
    cr.tube(g, c - n * 0.05, c + n * 0.05, [(0.0, r * 0.95, r * 0.95), (0.5, r, r), (1.0, r * 0.96, r * 0.96)],
            WOOD, segs=20, cap0=0.0, cap1=0.0)
    cr.tube(g, c - n * 0.07, c - n * 0.03, [(0.0, r + 0.05, r + 0.05), (1.0, r + 0.05, r + 0.05)], LEATHER,
            segs=20, cap0=0.0, cap1=0.0)  # backing rim
    cr.tube(g, c + n * 0.05, c + n * 0.15, [(0.0, 0.16, 0.16), (0.6, 0.13, 0.13), (1.0, 0.05, 0.05)], IRON,
            segs=12, cap0=0.0, cap1=0.02)  # boss
    arm = (V(s, WRIST) - V(s, ELBOW)).normalized()
    for t in (0.25, 0.75):
        p = V(s, ELBOW) + (V(s, WRIST) - V(s, ELBOW)) * t
        cr.tube(g, p - arm * 0.04, p + arm * 0.04, [(0.0, 0.2, 0.2), (1.0, 0.2, 0.2)], LEATHER, segs=10,
                cap0=0.0, cap1=0.0)  # forearm strap
        cr.ellipsoid(g, p + n * 0.12, (0.07, 0.07, 0.07), LEATHER, u=6, v=4)  # standoff to the shield
    return g


def build_rags():
    g = cr.Geo()
    cr.tube(g, (0, 1.50, 0.07), (0, 1.72, 0.03), [(0.0, 0.54, 0.44), (0.5, 0.57, 0.46), (1.0, 0.54, 0.44)],
            LEATHER, segs=16, cap0=0.04, cap1=0.04)  # belt
    cr.tube(g, (0, 1.65, -0.44), (0, 0.85, -0.38),
            [(0.0, 0.26, 0.05), (0.5, 0.25, 0.045), (0.85, 0.2, 0.04), (1.0, 0.08, 0.03)], CLOTH, segs=10,
            cap0=0.02, cap1=0.05)  # front flap
    cr.tube(g, (0.1, 1.6, -0.5), (0.13, 1.05, -0.47),
            [(0.0, 0.13, 0.04), (0.8, 0.12, 0.035), (1.0, 0.04, 0.03)], LEATHER, segs=8, cap0=0.02,
            cap1=0.04)  # leather patch over the flap
    cr.tube(g, (0, 1.65, 0.44), (0, 0.95, 0.38),
            [(0.0, 0.3, 0.05), (0.6, 0.28, 0.045), (1.0, 0.06, 0.03)], CLOTH, segs=10, cap0=0.02,
            cap1=0.05)  # back flap
    return g


def build_all():
    return {
        "Torso": build_torso(), "Head": build_head(),
        "UpperArm_L": build_upper_arm(-1), "LowerArm_L": build_lower_arm(-1),
        "UpperArm_R": build_upper_arm(1), "LowerArm_R": build_lower_arm(1),
        "Thigh_L": build_thigh(-1), "Shin_L": build_shin(-1),
        "Thigh_R": build_thigh(1), "Shin_R": build_shin(1),
        "Dagger": build_dagger(), "Shield": build_shield(), "Rags": build_rags(),
    }


# joint name, parent part, child part, rest position (Roblox studs). Root has HumanoidRootPart as parent.
JOINTS = [
    ("Root", "HumanoidRootPart", "Torso", ROOT_POS),
    ("Neck", "Torso", "Head", NECK),
    ("Shoulder_L", "Torso", "UpperArm_L", tuple(V(-1, SHOULDER))),
    ("Shoulder_R", "Torso", "UpperArm_R", tuple(V(1, SHOULDER))),
    ("Hip_L", "Torso", "Thigh_L", tuple(V(-1, HIP))),
    ("Hip_R", "Torso", "Thigh_R", tuple(V(1, HIP))),
    ("Waist", "Torso", "Rags", WAIST),
    ("Elbow_L", "UpperArm_L", "LowerArm_L", tuple(V(-1, ELBOW))),
    ("Elbow_R", "UpperArm_R", "LowerArm_R", tuple(V(1, ELBOW))),
    ("Knee_L", "Thigh_L", "Shin_L", tuple(V(-1, KNEE))),
    ("Knee_R", "Thigh_R", "Shin_R", tuple(V(1, KNEE))),
    ("Wrist_R", "LowerArm_R", "Dagger", tuple(dagger_grip(1))),
    ("Forearm_L", "LowerArm_L", "Shield", tuple(V(-1, (Vector(ELBOW) + Vector(WRIST)) / 2))),
]
BALL_JOINTS = ["Neck", "Shoulder_L", "Shoulder_R", "Elbow_L", "Elbow_R", "Hip_L", "Hip_R", "Knee_L", "Knee_R"]

# Preview poses: Motor6D.Transform XYZ degrees, Roblox axes; +X swings a hanging limb forward (front = -Z).
WALK_POSE = {"Hip_L": (32, 0, 0), "Knee_L": (-35, 0, 0), "Hip_R": (-26, 0, 0), "Knee_R": (-12, 0, 0),
             "Shoulder_L": (-28, 0, 0), "Elbow_L": (12, 0, 0), "Shoulder_R": (28, 0, 0), "Elbow_R": (40, 0, 0),
             "Wrist_R": (-35, 0, 0)}
ATTACK_POSE = {"Neck": (-10, 0, 0), "Shoulder_R": (78, 0, 0), "Elbow_R": (8, 0, 0), "Wrist_R": (-70, 0, 0),
               "Shoulder_L": (35, 0, 0), "Elbow_L": (55, 0, 0), "Hip_L": (28, 0, 0), "Knee_L": (-28, 0, 0),
               "Hip_R": (-22, 0, 0), "Knee_R": (-14, 0, 0)}


# --------------------------------------------------------------------------- scene
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="goblin.py")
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
        obj = bpy.data.objects.new("Goblin_" + part, cr.make_mesh("Goblin_" + part, geos[part]))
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


def qa(geos, root, objs):
    report = {"parts": {}, "errors": [], "warnings": []}
    err = report["errors"]
    total = 0
    meas = measure(objs)
    if sorted(o.name for o in bpy.data.objects if o.type == "MESH") != sorted(NAMES):
        err.append("mesh object names differ from the 13 expected part names")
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
        if obj.name != "Goblin_" + part:
            err.append(f"{part}: bad object name {obj.name}")
        # Left/right rule in Roblox and in Blender axes.
        cx = meas[part]["centre"][0]
        bx = sum(v.co.x for v in obj.data.vertices) / len(obj.data.vertices)
        left = part.endswith("_L") or part == "Shield"
        right = part.endswith("_R") or part == "Dagger"
        if left and not (cx < 0):
            err.append(f"{part}: expected Roblox X < 0, got {cx}")
        if right and not (cx > 0):
            err.append(f"{part}: expected Roblox X > 0, got {cx}")
        if left and not (bx > 0):
            err.append(f"{part}: expected Blender X > 0")
        if right and not (bx < 0):
            err.append(f"{part}: expected Blender X < 0")
        total += r["triangles"]
    if root.parent is not None or any(abs(x) > 1e-9 for x in root.location) or any(
            abs(x) > 1e-9 for x in root.rotation_euler) or any(abs(x - 1) > 1e-9 for x in root.scale):
        err.append("ROOT not at identity")
    report["totalTriangles"] = total
    if total > MAX_TOTAL:
        err.append(f"total {total} tris > {MAX_TOTAL}")
    all_lo = min(meas[p]["lo"][1] for p in PARTS)
    all_hi = max(meas[p]["hi"][1] for p in PARTS)
    report["heightStuds"] = round(all_hi - all_lo, 4)
    if not HEIGHT_RANGE[0] <= all_hi <= HEIGHT_RANGE[1] or abs(all_lo) > 0.01:
        err.append(f"height {all_hi:.3f} (low {all_lo:.3f}) outside {HEIGHT_RANGE}")
    for side in ("L", "R"):
        if abs(meas["Shin_" + side]["lo"][1]) > 0.01:
            err.append(f"Shin_{side}: lowest y {meas['Shin_' + side]['lo'][1]} not at ground")
    rags = report["parts"]["Rags"]
    if rags["non_manifold_edges"]:
        err.append("Rags not closed")
    if abs((ROOT_BOX["centreStuds"][1] - ROOT_BOX["sizeStuds"][1] / 2) - HIP_HEIGHT) > 1e-6:
        err.append("rootBox bottom differs from hipHeightStuds")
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


def spec_dict(report):
    mats = []
    for name in sorted({m for p in PARTS for m in report["parts"][p]["material_names"]}):
        rgb, metallic, rough = cc.PALETTE[name]
        mats.append({"name": name, "baseColourLinearRGB": [round(cc.srgb_to_linear(c / 255.0), 5) for c in rgb],
                     "srgb255": list(rgb), "metallic": metallic, "roughness": rough})
    parts = []
    for part in PARTS:
        r = report["parts"][part]
        parts.append({"name": "Goblin_" + part, "tris": r["triangles"], "materials": r["material_names"],
                      "bboxCentreStuds": r["bbox"]["centre"], "bboxSizeStuds": r["bbox"]["size"]})
    return {
        "id": ASSET_ID,
        "category": "creature",
        "creature": "Goblin",
        "status": "draft, not verified in Studio",
        "source": SOURCE_REL,
        "generator": "tools/gen/creatures/goblin.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "units": {
            "blenderUnit": "metre", "studM": cc.STUD_M,
            "blenderAxes": "Z up, front faces Blender -Y",
            "robloxFromBlender": "Roblox X = -Blender X, Roblox Y = Blender Z, Roblox Z = Blender Y (studs = metres / studM)",
            "robloxAxes": "X right, Y up, Z back, front faces Roblox -Z, ground y = 0",
            "leftRightRule": "_L parts and Goblin_Shield at Roblox X < 0 (Blender +X); _R parts and Goblin_Dagger at Roblox X > 0 (Blender -X)",
        },
        "heightStuds": report["heightStuds"],
        "meshTransforms": "all 13 meshes are flat children of 'ROOT | Goblin' with identity transforms; "
                          "vertices baked in rest-pose space, mesh pivot = world origin",
        "rootBox": {**ROOT_BOX, "hipHeightStuds": HIP_HEIGHT},
        "budgets": {"minTrisPerPart": MIN_TRIS, "maxTrisPerPart": MAX_TRIS, "maxTrisTotal": MAX_TOTAL,
                    "maxMaterialsPerPart": MAX_MATERIALS, "note": "project targets, not verified Roblox limits"},
        "totalTriangles": report["totalTriangles"],
        "parts": parts,
        "joints": [{"name": n, "parentPart": ("HumanoidRootPart" if p == "HumanoidRootPart" else "Goblin_" + p),
                    "childPart": "Goblin_" + c, "positionStuds": [round(x + 0.0, 4) for x in pos]}
                   for n, p, c, pos in JOINTS],
        "jointPositionNote": "design constants of the rest pose (Roblox axes); QA checks a ball of radius "
                             f"{BALL_RADIUS} studs around each rotating joint lies inside both parts",
        "materials": mats,
        "previewPosesDegrees": {"note": "Motor6D.Transform XYZ degrees, Roblox axes; +X swings a hanging limb forward",
                                "walk": {k: list(v) for k, v in WALK_POSE.items()},
                                "attack": {k: list(v) for k, v in ATTACK_POSE.items()}},
        "unverified": ["Studio import and scale feel", "animation seams", "hitbox and collision",
                       "vertex-colour baking", "Roblox triangle and moderation limits"],
    }


def posed_copies(label, pose):
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    cfs = cr.pose_matrices([(n, p, c, pos) for n, p, c, pos in JOINTS if p != "HumanoidRootPart"], pose,
                           "Torso")
    for part in PARTS:
        src = bpy.data.objects["Goblin_" + part]
        o = bpy.data.objects.new(f"{label} | {src.name}", src.data)
        o.matrix_world = cr.blender_matrix(cfs[part])
        col.objects.link(o)
    return col


def render_all(out_dir, threads):
    out = Path(out_dir)
    files = []
    main = bpy.data.collections[MAIN]
    walk, attack = posed_copies("Walk", WALK_POSE), posed_copies("Attack", ATTACK_POSE)
    cr.set_visible({MAIN})
    lo, hi = cr.world_bounds(main)
    files += cc.render_views(out, "standing-", lo, hi,
                             views=("front", "side", "back", "three-quarter", "left-three-quarter"),
                             resolution=(640, 800), threads=threads, samples=32)
    head = bpy.data.objects["Goblin_Head"]
    hlo, hhi = cc.bounds(head)
    files += cc.render_views(out, "head-", hlo - Vector((0.05, 0.05, 0.05)), hhi + Vector((0.05, 0.05, 0.05)),
                             views=("front",), resolution=(640, 640), threads=threads, samples=32, margin=1.1)
    cr.set_visible({walk.name})
    lo, hi = cr.world_bounds(walk)
    files += cc.render_views(out, "walk-", lo, hi, views=("side",), resolution=(800, 800), threads=threads,
                             samples=32)
    cr.set_visible({attack.name})
    lo, hi = cr.world_bounds(attack)
    files += cc.render_views(out, "attack-", lo, hi, views=("left-three-quarter",), resolution=(800, 800),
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
        print(f"QA {part:11s} tris={r['triangles']:5d} mats={r['materials']} size={r['bbox']['size']} "
              f"centre={r['bbox']['centre']} errors={r['errors']}")
    print(f"TOTAL tris={report['totalTriangles']} height={report['heightStuds']}")
    for b in report["jointBalls"]:
        print(f"BALL {b['joint']:10s} {b['part']:11s} outside={b['outside']}/{b['samples']}")
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    spec = spec_dict(report)
    cc.write_json(spec_path, spec)
    print(f"SPEC {spec_path}")
    # Reopen the saved file and re-measure against the spec.
    bpy.ops.wm.open_mainfile(filepath=str(out))
    objs2 = {p: bpy.data.objects["Goblin_" + p] for p in PARTS}
    meas = measure(objs2)
    bad = []
    for sp in spec["parts"]:
        part = sp["name"][len("Goblin_"):]
        for key, mk in (("bboxCentreStuds", "centre"), ("bboxSizeStuds", "size")):
            for a, b in zip(sp[key], meas[part][mk]):
                if abs(a - b) > BBOX_TOL:
                    bad.append(f"{part} {key} {a} vs {b}")
        if not (objs2[part].parent and objs2[part].parent.name == ROOT_NAME):
            bad.append(f"{part}: parent lost")
    print("REOPEN re-measure mismatches:", bad)
    if bad:
        raise SystemExit("reopen check failed: " + "; ".join(bad))
    if args.render:
        for f in render_all(args.render, args.threads):
            print("RENDER", f)


main()
