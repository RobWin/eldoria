"""Stage 3 trial: Orc FULL BODY for players as 15 rigid R15 body-part meshes (Eldoria).

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec \
    --python tools/gen/characters/orc_body.py -- \
    [--out assets/source/eldoria-characters-orc-body-v2.blend] [--specs assets/specs] \
    [--render assets/previews/characters-orc-body-v2] [--report FILE] [--threads N]

What it makes (see docs/CHARACTER-PIPELINE.md, decisions 1-2):
- one mesh per R15 body part, named Orc_Body_<Part>, meant to replace the visual of the
  standard R15 MeshPart via MeshPart:ApplyMesh (rig, Motor6Ds, attachments, animation stay R15);
- part sizes and rig attachments are read ONLY from assets/specs/r15-reference-rig.json
  (measured in Studio); chars_common.R15_PARTS / R15_ATTACHMENTS are approximate and not used;
- mesh origin = part centre, and the mesh bounding box EQUALS the part Size (Roblox stretches a
  MeshPart's mesh bounding box to its Size). Each part is modelled to fill its box and then fitted
  exactly per axis; the fit factors are reported;
- joints: limb ends are rounded around the *RigAttachment pivots and contain a joint ball, so that
  rigid parts overlap when bent. QA checks that containment, previews are assembled by chaining the
  rig attachments (standing pose and a bent test pose) and a coverage probe reports seam notches.
Colours are by material only (no vertex colours). No FBX export here (handled separately).
Geometry is built in Roblox part-local studs (X wide, Y up, Z depth, front = -Z) and converted to
Blender metres at the end: Blender (x, y, z) = 0.28 * (-X, Z, Y), character facing -Y.
Deterministic, no randomness. This is a DRAFT trial body, not production art.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402

KIT_ID = "characters-orc-body-v2"
REPO = HERE.parents[2]
SOURCE_REL = "assets/source/eldoria-characters-orc-body-v2.blend"
RIG_REL = "assets/specs/r15-reference-rig.json"
LIBRARY = "Eldoria | Orks Body"
PREFIX = "Orc_Body_"
MAX_PART_TRIS = 2000
MIN_PART_TRIS = 600  # soft target: below is a warning only
MAX_BODY_TRIS = 12000
BBOX_TOL = 0.01  # studs, per axis
CENTRE_TOL = 0.005  # studs
FIT_WARN = 0.06  # warn if the exact-fit scale deviates more than 6 % from the modelled shape

RIG = json.loads((REPO / RIG_REL).read_text(encoding="utf-8"))

cc.PALETTE.update({
    "Orc_Body_Skin": ((104, 130, 70), 0.0, 0.65),
    "Orc_Body_SkinDark": ((66, 88, 46), 0.0, 0.7),
    "Orc_Body_Bone": ((222, 208, 172), 0.0, 0.55),
    "Orc_Body_Eye": ((214, 160, 40), 0.0, 0.3),
    "Orc_Body_Mouth": ((52, 24, 22), 0.0, 0.6),
    "Orc_Body_Nail": ((46, 40, 32), 0.0, 0.5),
})
SKIN, DARK, BONE, EYE, MOUTH, NAIL = ("Orc_Body_Skin", "Orc_Body_SkinDark", "Orc_Body_Bone",
                                      "Orc_Body_Eye", "Orc_Body_Mouth", "Orc_Body_Nail")

PARTS = ["Head", "UpperTorso", "LowerTorso",
         "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
         "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]

# Motor6D chain: (joint, Part0, Part1, attachment name). Pivots come from the JSON on both parts.
JOINTS = [
    ("Waist", "LowerTorso", "UpperTorso", "WaistRigAttachment"),
    ("Neck", "UpperTorso", "Head", "NeckRigAttachment"),
    ("LeftShoulder", "UpperTorso", "LeftUpperArm", "LeftShoulderRigAttachment"),
    ("LeftElbow", "LeftUpperArm", "LeftLowerArm", "LeftElbowRigAttachment"),
    ("LeftWrist", "LeftLowerArm", "LeftHand", "LeftWristRigAttachment"),
    ("RightShoulder", "UpperTorso", "RightUpperArm", "RightShoulderRigAttachment"),
    ("RightElbow", "RightUpperArm", "RightLowerArm", "RightElbowRigAttachment"),
    ("RightWrist", "RightLowerArm", "RightHand", "RightWristRigAttachment"),
    ("LeftHip", "LowerTorso", "LeftUpperLeg", "LeftHipRigAttachment"),
    ("LeftKnee", "LeftUpperLeg", "LeftLowerLeg", "LeftKneeRigAttachment"),
    ("LeftAnkle", "LeftLowerLeg", "LeftFoot", "LeftAnkleRigAttachment"),
    ("RightHip", "LowerTorso", "RightUpperLeg", "RightHipRigAttachment"),
    ("RightKnee", "RightUpperLeg", "RightLowerLeg", "RightKneeRigAttachment"),
    ("RightAnkle", "RightLowerLeg", "RightFoot", "RightAnkleRigAttachment"),
]

# Bent test pose (Motor6D Transform, Roblox axes, degrees). Character faces -Z, so +X rotation
# swings a hanging limb forward. Left arm: forward flexion; right arm: sideways abduction.
BENT_POSE = {
    "LeftShoulder": (60, 0, 0), "LeftElbow": (90, 0, 0),
    "RightShoulder": (0, 0, 60), "RightElbow": (90, 0, 0),
    "LeftHip": (45, 0, 0), "LeftKnee": (-80, 0, 0),
    "RightHip": (45, 0, 0), "RightKnee": (-80, 0, 0),
}

# Joint balls each part must contain (part, attachment, radius studs, ellipsoid X stretch, full/half).
# Radius is limited by the box room past the pivot (e.g. elbow: UpperArm 0.266 below, LowerArm 0.284
# above). A full ball keeps a joint closed for any rotation (X-stretched: rotation about X only);
# shoulder/hip/waist/neck pivots sit on a box face, so only the half on the own side can be held.
JOINT_BALLS = [
    ("LeftUpperArm", "LeftElbowRigAttachment", 0.24, 1.3, "full"),
    ("LeftLowerArm", "LeftElbowRigAttachment", 0.24, 1.3, "full"),
    ("RightUpperArm", "RightElbowRigAttachment", 0.24, 1.3, "full"),
    ("RightLowerArm", "RightElbowRigAttachment", 0.24, 1.3, "full"),
    ("LeftUpperLeg", "LeftKneeRigAttachment", 0.21, 1.3, "full"),
    ("LeftLowerLeg", "LeftKneeRigAttachment", 0.21, 1.3, "full"),
    ("RightUpperLeg", "RightKneeRigAttachment", 0.21, 1.3, "full"),
    ("RightLowerLeg", "RightKneeRigAttachment", 0.21, 1.3, "full"),
    ("LeftUpperLeg", "LeftHipRigAttachment", 0.19, 1.0, "full"),
    ("RightUpperLeg", "RightHipRigAttachment", 0.19, 1.0, "full"),
    ("LowerTorso", "LeftHipRigAttachment", 0.19, 1.0, "half+Y"),
    ("LowerTorso", "RightHipRigAttachment", 0.19, 1.0, "half+Y"),
    ("UpperTorso", "LeftShoulderRigAttachment", 0.15, 1.0, "half+X"),
    ("UpperTorso", "RightShoulderRigAttachment", 0.15, 1.0, "half-X"),
    ("LeftUpperArm", "LeftShoulderRigAttachment", 0.15, 1.0, "half-X"),
    ("RightUpperArm", "RightShoulderRigAttachment", 0.15, 1.0, "half+X"),
    ("UpperTorso", "WaistRigAttachment", 0.2, 1.0, "half+Y"),
    ("LowerTorso", "WaistRigAttachment", 0.2, 1.0, "half-Y"),
    ("UpperTorso", "NeckRigAttachment", 0.2, 1.0, "half-Y"),
    ("Head", "NeckRigAttachment", 0.2, 1.0, "half+Y"),
]


def part_size(part):
    return Vector(RIG["parts"][part]["size"])


def att(part, name):
    return Vector(RIG["parts"][part]["attachments"][name][:3])


# --------------------------------------------------------------------------- geometry (Roblox studs)
class Geo:
    """Vertex/face soup made of closed islands, Roblox part-local studs."""

    def __init__(self):
        self.verts, self.faces, self.mats, self.islands = [], [], [], []

    def add(self, verts, faces, mat):
        base = len(self.verts)
        f0 = len(self.faces)
        self.verts += [Vector(v) for v in verts]
        self.faces += [[base + i for i in f] for f in faces]
        self.mats += mat if isinstance(mat, list) else [mat] * len(faces)
        self.islands.append((f0, len(self.faces)))

    def mirrored_x(self):
        g = Geo()
        g.verts = [Vector((-v.x, v.y, v.z)) for v in self.verts]
        g.faces = [list(reversed(f)) for f in self.faces]
        g.mats = list(self.mats)
        g.islands = list(self.islands)
        return g


def _se(c, e):
    return math.copysign(abs(c) ** (2.0 / e), c)


def R(y, rx, zf, zb=None, cx=0.0, cz=0.0, e=2.2, rxp=None):
    """Loft ring at height y: half-width rx (rxp overrides the +X side), front/back depth zf/zb."""
    return {"y": y, "rxn": rx, "rxp": rx if rxp is None else rxp, "zf": zf, "zb": zf if zb is None else zb,
            "cx": cx, "cz": cz, "e": e}


def ring_points(r, segs):
    pts = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        c, s = math.cos(a), math.sin(a)
        x = r["cx"] + (r["rxp"] if c >= 0 else r["rxn"]) * _se(c, r["e"])
        z = r["cz"] + (r["zb"] if s >= 0 else r["zf"]) * _se(s, r["e"])
        pts.append(Vector((x, r["y"], z)))
    return pts


def _xf(points, rot=None, offset=None):
    m3 = rot if rot is not None else Matrix.Identity(3)
    off = Vector(offset) if offset is not None else Vector((0, 0, 0))
    return [m3 @ p + off for p in points]


def loft(geo, rings, mat, segs=20, bottom=None, top=None, rot=None, offset=None, mat_fn=None, e=None):
    """Closed loft through rings (bottom to top) with pole vertices bottom/top (studs); e overrides ring e."""
    verts, faces = [], []
    loops = []
    for r in sorted(rings, key=lambda ring: ring["y"]):
        if e is not None:
            r = dict(r, e=e)
        base = len(verts)
        verts += ring_points(r, segs)
        loops.append(list(range(base, base + segs)))
    for a, b in zip(loops, loops[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([a[i], a[j], b[j], b[i]])
    for pole, loop, rev in ((bottom, loops[0], True), (top, loops[-1], False)):
        p = len(verts)
        verts.append(Vector(pole))
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([loop[j], loop[i], p] if rev else [loop[i], loop[j], p])
    verts = _xf(verts, rot, offset)
    if mat_fn:
        mats = [mat_fn(sum((verts[i] for i in f), Vector()) / len(f)) or mat for f in faces]
        geo.add(verts, faces, mats)
    else:
        geo.add(verts, faces, mat)


def ellipsoid(geo, c, r, mat, rot=(0, 0, 0), u=10, v=6, e=2.0):
    """(Super)ellipsoid island: u segments around Y, v bands pole to pole. tris = 2u(v-1)."""
    verts, faces, loops = [], [], []
    for j in range(1, v):
        phi = -math.pi / 2 + math.pi * j / v
        cy, sy = math.cos(phi), math.sin(phi)
        ring = {"y": r[1] * sy, "rxn": r[0] * cy, "rxp": r[0] * cy, "zf": r[2] * cy, "zb": r[2] * cy,
                "cx": 0.0, "cz": 0.0, "e": e}
        base = len(verts)
        verts += ring_points(ring, u)
        loops.append(list(range(base, base + u)))
    for a, b in zip(loops, loops[1:]):
        for i in range(u):
            k = (i + 1) % u
            faces.append([a[i], a[k], b[k], b[i]])
    for py, loop, rev in ((-r[1], loops[0], True), (r[1], loops[-1], False)):
        p = len(verts)
        verts.append(Vector((0, py, 0)))
        for i in range(u):
            k = (i + 1) % u
            faces.append([loop[k], loop[i], p] if rev else [loop[i], loop[k], p])
    m3 = Euler(tuple(math.radians(a) for a in rot), "XYZ").to_matrix()
    geo.add(_xf(verts, m3, c), faces, mat)


def aligned(direction):
    """Rotation taking local +Y to direction."""
    return Vector((0, 1, 0)).rotation_difference(Vector(direction).normalized()).to_matrix()


# --------------------------------------------------------------------------- parts (left side / centre)
def build_head():
    g = Geo()
    loft(g, [R(-0.585, 0.36, 0.30, 0.36, cz=0.05), R(-0.45, 0.40, 0.33, 0.40, cz=0.05),
             R(-0.32, 0.47, 0.42, 0.42, cz=0.02), R(-0.15, 0.52, 0.47, 0.46), R(0.05, 0.50, 0.48, 0.52),
             R(0.22, 0.47, 0.49, 0.55), R(0.38, 0.42, 0.42, 0.53), R(0.50, 0.32, 0.30, 0.42, cz=0.04),
             R(0.565, 0.17, 0.15, 0.24, cz=0.05)],
         SKIN, segs=20, bottom=(0, -0.591, 0.05), top=(0, 0.591, 0.05))
    # Heavy, boxy underbite jaw and muzzle (tusk accessories sit in front of it at x +-0.27..0.41).
    ellipsoid(g, (0, -0.30, -0.17), (0.45, 0.17, 0.36), SKIN, u=12, v=7, e=3.0)
    ellipsoid(g, (0, -0.075, -0.40), (0.30, 0.11, 0.15), SKIN, u=12, v=7)
    ellipsoid(g, (0, -0.195, -0.47), (0.27, 0.05, 0.07), DARK, u=10, v=5)   # lower lip
    ellipsoid(g, (0, -0.15, -0.49), (0.23, 0.022, 0.05), MOUTH, u=10, v=4)  # mouth line
    for s in (1, -1):
        ellipsoid(g, (0.12 * s, -0.12, -0.525), (0.035, 0.055, 0.03), BONE, rot=(0, 0, -8 * s), u=6, v=4)
    # Nose: broad, flat, upturned; bridge up to the brow.
    ellipsoid(g, (0, 0.03, -0.49), (0.13, 0.095, 0.10), SKIN, u=10, v=6)
    ellipsoid(g, (0, 0.15, -0.47), (0.075, 0.11, 0.06), SKIN, rot=(18, 0, 0), u=8, v=5)
    for s in (1, -1):
        ellipsoid(g, (0.06 * s, -0.035, -0.545), (0.032, 0.02, 0.03), MOUTH, u=6, v=4)  # nostril
        # Cheekbones, scowling brow (low profile: Orc_BrowRidge sits in front), eyes, ears.
        ellipsoid(g, (0.30 * s, 0.03, -0.33), (0.16, 0.10, 0.12), SKIN, u=8, v=5)
        ellipsoid(g, (0.20 * s, 0.245, -0.455), (0.20, 0.06, 0.08), DARK, rot=(0, 0, 16 * s), u=10, v=5)
        ellipsoid(g, (0.20 * s, 0.145, -0.445), (0.075, 0.045, 0.045), EYE, u=8, v=5)
        ellipsoid(g, (0.20 * s, 0.145, -0.487), (0.022, 0.032, 0.012), MOUTH, u=6, v=4)  # pupil
        # Pointed ears swept up and back; the tips set the head width.
        d = Vector((0.45 * s, 0.55, 0.70))
        loft(g, [R(0.0, 0.04, 0.12, 0.10, e=2.0), R(0.11, 0.045, 0.14, 0.10, e=2.0),
                 R(0.22, 0.035, 0.08, 0.06, e=2.0)], SKIN, segs=8, bottom=(0, -0.03, 0.0),
             top=(0, 0.34, 0.03), rot=aligned(d), offset=(0.41 * s, 0.07, 0.08))
        ellipsoid(g, (0.47 * s, 0.15, 0.13), (0.03, 0.11, 0.07), DARK, rot=(-40, 0, -35 * s), u=6, v=4)
    return g


def build_upper_torso():
    g = Geo()
    # Barrel chest and belly in the loft; the shoulders stay full width up to y 0.7 so the arm tops blend in.
    loft(g, [R(-0.849, 0.86, 0.45, 0.43), R(-0.62, 0.88, 0.50, 0.42), R(-0.30, 0.87, 0.48, 0.44),
             R(0.0, 0.91, 0.44, 0.48), R(0.30, 0.95, 0.44, 0.49), R(0.52, 0.965, 0.42, 0.48, e=2.6),
             R(0.70, 0.95, 0.38, 0.44, e=2.6), R(0.80, 0.70, 0.33, 0.38), R(0.849, 0.40, 0.29, 0.33)],
         SKIN, segs=24, bottom=(0, -0.849, 0), top=(0, 0.849, 0.02))
    for s in (1, -1):
        ellipsoid(g, (0.42 * s, 0.30, -0.22), (0.46, 0.27, 0.28), SKIN, rot=(-8, 0, 8 * s), u=12, v=8,
                  e=2.4)  # pec
        ellipsoid(g, (0.48 * s, 0.67, 0.05), (0.52, 0.15, 0.34), SKIN, rot=(0, 0, -20 * s), u=12, v=7)  # trap
    return g


def build_lower_torso():
    g = Geo()
    loft(g, [R(-0.2005, 0.98, 0.46, 0.47), R(-0.10, 0.99, 0.48, 0.49), R(0.08, 0.94, 0.48, 0.48),
             R(0.2005, 0.86, 0.45, 0.43)], SKIN, segs=28, bottom=(0, -0.2005, 0), top=(0, 0.2005, 0))
    for s in (1, -1):
        ellipsoid(g, (0.44 * s, -0.04, 0.24), (0.42, 0.15, 0.26), SKIN, u=12, v=8)  # glute
    return g


def build_upper_arm():
    """LeftUpperArm: inner side (towards the torso) is +X, shoulder pivot (0.501, 0.419, 0).

    The top slopes from the inner edge (meets the torso shoulder) down to a round outer deltoid.
    """
    g = Geo()
    loft(g, [R(-0.585, 0.25, 0.22), R(-0.50, 0.36, 0.33, 0.34), R(-0.355, 0.40, 0.36, 0.38),
             R(-0.15, 0.44, 0.46, 0.44), R(0.10, 0.48, 0.50, 0.50), R(0.33, 0.50, 0.49, 0.49),
             R(0.46, 0.38, 0.44, 0.44, rxp=0.50), R(0.56, 0.24, 0.32, 0.32, cx=0.18, rxp=0.32)],
         SKIN, segs=24, bottom=(0, -0.621, 0), top=(0.26, 0.621, 0), e=2.0)
    ellipsoid(g, (0.02, -0.06, -0.17), (0.31, 0.32, 0.30), SKIN, u=10, v=7)  # biceps
    ellipsoid(g, (0.0, -0.02, 0.19), (0.30, 0.38, 0.29), SKIN, u=10, v=7)  # triceps
    ellipsoid(g, (-0.06, 0.28, 0.0), (0.44, 0.24, 0.47), SKIN, u=10, v=7)  # deltoid
    return g


def build_lower_arm():
    """LeftLowerArm: elbow pivot (0, 0.275, 0), wrist (0, -0.532, 0)."""
    g = Geo()
    loft(g, [R(0.525, 0.26, 0.25), R(0.42, 0.38, 0.36, 0.38), R(0.275, 0.44, 0.42, 0.42),
             R(0.10, 0.50, 0.50, 0.50), R(-0.15, 0.46, 0.44, 0.44), R(-0.38, 0.38, 0.34, 0.34),
             R(-0.50, 0.36, 0.32, 0.32), R(-0.54, 0.29, 0.26)],
         SKIN, segs=24, bottom=(0, -0.559, 0), top=(0, 0.559, 0), e=2.0)
    ellipsoid(g, (-0.10, 0.10, -0.10), (0.36, 0.34, 0.34), SKIN, u=10, v=7)  # extensors (outer)
    ellipsoid(g, (0.12, 0.06, 0.08), (0.30, 0.32, 0.32), SKIN, u=8, v=6)  # flexors (inner)
    ellipsoid(g, (0.0, 0.30, 0.30), (0.20, 0.16, 0.12), SKIN, u=8, v=5)  # elbow point
    return g


def build_hand():
    """LeftHand fist (the R15 hand box is only 0.316 studs tall, but about 1 stud wide and deep).

    Read as a palm-down punching fist: four knuckles in a row across the front (-Z), fingers curled
    under the palm, thumb on the inner side (+X) wrapping across the front of the fingers.
    """
    g = Geo()
    loft(g, [R(0.13, 0.34, 0.30, 0.32, cz=0.06), R(0.05, 0.42, 0.38, 0.42, cz=0.06),
             R(-0.06, 0.42, 0.34, 0.40, cz=0.06)], SKIN, segs=20, bottom=(0, -0.12, 0.08),
         top=(0, 0.158, 0.06))
    for k, x in enumerate((-0.36, -0.12, 0.12, 0.35)):
        w = 0.118 if k else 0.11
        ellipsoid(g, (x, -0.03, -0.30), (w, 0.13, 0.20), SKIN, u=8, v=6)  # curled finger
        ellipsoid(g, (x, 0.05, -0.38), (w * 0.85, 0.08, 0.1), SKIN, u=6, v=4)  # knuckle
        ellipsoid(g, (x, -0.10, -0.12), (w * 0.9, 0.055, 0.13), DARK, u=6, v=4)  # folded finger tip
    root, tip = Vector((0.42, -0.03, -0.05)), Vector((0.16, -0.06, -0.47))
    rot = tuple(math.degrees(a) for a in aligned(tip - root).to_euler())
    ellipsoid(g, tuple((root + tip) / 2), (0.10, (tip - root).length / 2 + 0.04, 0.10), SKIN, rot=rot, u=8, v=6)
    ellipsoid(g, tuple(tip + (root - tip).normalized() * 0.07), (0.055, 0.06, 0.05), NAIL, rot=rot, u=6, v=4)
    return g


def build_upper_leg():
    """LeftUpperLeg: hip pivot (0, 0.471, 0), knee (0, -0.449, 0)."""
    g = Geo()
    loft(g, [R(-0.645, 0.22, 0.19), R(-0.58, 0.34, 0.30, 0.28), R(-0.449, 0.39, 0.36, 0.34),
             R(-0.25, 0.43, 0.41, 0.40), R(0.0, 0.47, 0.46, 0.46), R(0.25, 0.495, 0.47, 0.485),
             R(0.471, 0.49, 0.46, 0.48), R(0.60, 0.44, 0.42), R(0.66, 0.30, 0.28)],
         SKIN, segs=32, bottom=(0, -0.6815, 0), top=(0, 0.6815, 0), e=2.0)
    ellipsoid(g, (0.0, -0.47, -0.29), (0.17, 0.14, 0.08), SKIN, u=10, v=6)  # kneecap
    return g


def build_lower_leg():
    """LeftLowerLeg: knee pivot (0, 0.413, 0), ankle (0, -0.596, 0)."""
    g = Geo()
    loft(g, [R(-0.63, 0.27, 0.24, 0.26), R(-0.596, 0.34, 0.30, 0.32), R(-0.48, 0.34, 0.30, 0.32),
             R(-0.30, 0.38, 0.36, 0.36), R(-0.05, 0.46, 0.44, 0.46), R(0.20, 0.48, 0.48, 0.47),
             R(0.413, 0.42, 0.40, 0.40), R(0.54, 0.36, 0.34), R(0.62, 0.25, 0.23)],
         SKIN, segs=28, bottom=(0, -0.6505, 0), top=(0, 0.6505, 0), e=2.0)
    ellipsoid(g, (0.0, 0.12, 0.23), (0.40, 0.36, 0.26), SKIN, u=10, v=7)  # calf
    return g


def build_foot():
    """LeftFoot: ankle pivot (0, 0.106, 0); big toe on the inner side (+X)."""
    g = Geo()
    loft(g, [R(0.125, 0.32, 0.30, 0.30, cz=0.08), R(0.04, 0.46, 0.46, 0.44, cz=0.0, e=2.6),
             R(-0.10, 0.50, 0.48, 0.48, e=2.8), R(-0.14, 0.48, 0.46, 0.46, e=2.8)],
         SKIN, segs=24, bottom=(0, -0.156, 0), top=(0, 0.156, 0.08))
    for x, rx in ((0.27, 0.15), (0.0, 0.13), (-0.27, 0.13)):
        ellipsoid(g, (x, -0.075, -0.39), (rx, 0.08, 0.12), SKIN, u=8, v=6)  # toe
        ellipsoid(g, (x, -0.08, -0.5), (rx * 0.6, 0.045, 0.03), NAIL, u=6, v=4)  # claw
    for s in (1, -1):
        ellipsoid(g, (0.30 * s, 0.07, 0.05), (0.08, 0.08, 0.10), SKIN, u=6, v=4)  # ankle bone
    return g


BUILDERS = {
    "Head": (build_head, False), "UpperTorso": (build_upper_torso, False),
    "LowerTorso": (build_lower_torso, False),
    "LeftUpperArm": (build_upper_arm, False), "LeftLowerArm": (build_lower_arm, False),
    "LeftHand": (build_hand, False),
    "RightUpperArm": (build_upper_arm, True), "RightLowerArm": (build_lower_arm, True),
    "RightHand": (build_hand, True),
    "LeftUpperLeg": (build_upper_leg, False), "LeftLowerLeg": (build_lower_leg, False),
    "LeftFoot": (build_foot, False),
    "RightUpperLeg": (build_upper_leg, True), "RightLowerLeg": (build_lower_leg, True),
    "RightFoot": (build_foot, True),
}


# --------------------------------------------------------------------------- fit + Blender mesh
P = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox -> Blender axes (proper rotation, P == P^-1)


def to_blender(v):
    return cc.STUD_M * (P @ Vector(v))


def to_roblox(v):
    return (P @ Vector(v)) / cc.STUD_M


def fit_to_box(geo, size):
    """Map the bounding box exactly onto the part box centred on the origin (per-axis affine)."""
    lo = Vector(tuple(min(v[i] for v in geo.verts) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in geo.verts) for i in range(3)))
    centre = (lo + hi) / 2
    scale = Vector(tuple(size[i] / (hi[i] - lo[i]) for i in range(3)))
    geo.verts = [Vector(tuple((v[i] - centre[i]) * scale[i] for i in range(3))) for v in geo.verts]
    return {"modelledDims": [round(hi[i] - lo[i], 4) for i in range(3)],
            "scale": [round(s, 4) for s in scale], "shift": [round(-c, 4) for c in centre]}


def make_mesh(name, geo):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(to_blender(v)) for v in geo.verts], [], geo.faces)
    names = []
    for mname in geo.mats:
        if mname not in names:
            names.append(mname)
    for mname in names:
        me.materials.append(cc.material(mname))
    for poly, mname in zip(me.polygons, geo.mats):
        poly.material_index = names.index(mname)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.validate()
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(60))
    cc.palette_uvs(me)
    return me


# --------------------------------------------------------------------------- inside tests (Roblox studs)
class Solid:
    """Point-in-mesh test per closed island (ray parity), in Roblox part-local studs."""

    def __init__(self, geo):
        self.trees = []
        for f0, f1 in geo.islands:
            faces = geo.faces[f0:f1]
            idx = sorted({i for f in faces for i in f})
            remap = {i: k for k, i in enumerate(idx)}
            verts = [geo.verts[i] for i in idx]
            self.trees.append(BVHTree.FromPolygons(verts, [[remap[i] for i in f] for f in faces]))

    def inside(self, p):
        d = Vector((0.5773, 0.5831, 0.5714)).normalized()
        for t in self.trees:
            hits, origin = 0, Vector(p)
            for _ in range(64):
                loc, _n, _i, _d = t.ray_cast(origin, d)
                if loc is None:
                    break
                hits += 1
                origin = loc + d * 1e-5
            if hits % 2 == 1:
                return True
        return False


def sphere_points(n=160):
    pts = []
    ga = math.pi * (3 - math.sqrt(5))
    for i in range(n):
        y = 1 - 2 * (i + 0.5) / n
        r = math.sqrt(1 - y * y)
        pts.append(Vector((math.cos(ga * i) * r, y, math.sin(ga * i) * r)))
    return pts


def check_joint_balls(solids):
    out = []
    for part, attachment, radius, xs, mode in JOINT_BALLS:
        c = att(part, attachment)
        fails = total = 0
        for d in sphere_points():
            if mode.startswith("half"):
                sign = 1 if mode[4] == "+" else -1
                axis = "XYZ".index(mode[5])
                if d[axis] * sign < 0.05:  # own half only (pivot lies on the box face)
                    continue
            p = c + Vector((d.x * radius * xs, d.y * radius, d.z * radius))
            total += 1
            if not solids[part].inside(p):
                fails += 1
        out.append({"part": part, "attachment": attachment, "radius": radius, "xStretch": xs, "mode": mode,
                    "samples": total, "outside": fails})
    return out


# --------------------------------------------------------------------------- posing (Roblox world)
def translation(v):
    return Matrix.Translation(Vector(v))


def rot4(deg):
    return Euler(tuple(math.radians(a) for a in deg), "XYZ").to_matrix().to_4x4()


def pose_cframes(pose):
    """Part CFrames: Part1 = Part0 * C0 * Transform * C1^-1 with C0/C1 = rig attachments (no rotation)."""
    cf = {"LowerTorso": Matrix.Identity(4)}
    for joint, p0, p1, a in JOINTS:
        t = rot4(pose.get(joint, (0, 0, 0)))
        cf[p1] = cf[p0] @ translation(att(p0, a)) @ t @ translation(att(p1, a)).inverted()
    return cf


def ground(cf, geos):
    low = min((cf[p] @ v).y for p in PARTS for v in geos[p].verts)
    lift = translation((0, -low, 0))
    return {p: lift @ m for p, m in cf.items()}


def blender_matrix(cf):
    rot = P @ cf.to_3x3() @ P
    m = rot.to_4x4()
    m.translation = to_blender(cf.translation)
    return m


def union_inside(p_world, cf, solids):
    for part in PARTS:
        if solids[part].inside(cf[part].inverted() @ p_world):
            return True
    return False


def seam_probe(cf_stand, cf_bent, solids):
    """Outer-corner coverage at bent joints.

    For each bent joint, march from the pivot outwards (bend plane, directions within +-50 deg of the
    outer bisector) until leaving the union of all parts; report the shortest covered depth. A small
    depth compared with the limb half thickness means a notch where the inside of a joint shows.
    """
    res = {}
    for joint, p0, p1, a in JOINTS:
        if joint not in BENT_POSE:
            continue
        rot = BENT_POSE[joint]
        axis = Vector((1, 0, 0)) if abs(rot[0]) > 0 else Vector((0, 0, 1))
        row = {}
        for label, cf in (("standing", cf_stand), ("bent", cf_bent)):
            m0, m1 = cf[p0], cf[p1]
            c1 = att(p1, a)
            pivot = m1 @ Vector((0.0, c1.y, 0.0))  # on the child's axis (shoulder pivots sit on a face)
            up = (m0.to_3x3() @ Vector((0, 1, 0))).normalized()  # towards Part0
            down = (m1.to_3x3() @ Vector((0, -1, 0))).normalized()  # along Part1
            ax = (m0.to_3x3() @ axis).normalized()
            outer = -(up + down)
            if outer.length < 1e-6:  # straight limb: any direction in the bend plane
                outer = ax.cross(up)
                if rot[0] < 0 or rot[2] < 0:
                    outer = -outer
            outer = outer - ax * outer.dot(ax)
            outer.normalize()
            depths = []
            for ang in range(-50, 51, 10):
                d = Matrix.Rotation(math.radians(ang), 3, ax) @ outer
                depth = 0.0
                while depth < 1.2 and union_inside(pivot + d * (depth + 0.01), cf, solids):
                    depth += 0.01
                depths.append(round(depth, 2))
            row[label] = {"minDepth": min(depths), "depths": depths}
        res[joint] = row
    return res


# --------------------------------------------------------------------------- main
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="orc_body.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None, help="QA report JSON path")
    p.add_argument("--threads", type=int, default=4, help="render threads")
    return p.parse_args(argv)


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    geos, fits = {}, {}
    for part in PARTS:
        fn, mirror = BUILDERS[part]
        g = fn()
        if mirror:
            g = g.mirrored_x()
        fits[part] = fit_to_box(g, part_size(part))
        geos[part] = g
    cf = ground(pose_cframes({}), geos)
    library = bpy.data.collections.new(LIBRARY)
    scene.collection.children.link(library)
    objs = {}
    for part in PARTS:
        name = PREFIX + part
        col = bpy.data.collections.new(f"BODY | {name}")
        library.children.link(col)
        root = bpy.data.objects.new(f"ROOT | {name}", None)
        root.empty_display_type = "ARROWS"
        root.empty_display_size = 0.08
        root.matrix_world = blender_matrix(cf[part])
        col.objects.link(root)
        obj = bpy.data.objects.new(name, make_mesh(name, geos[part]))
        col.objects.link(obj)
        obj.parent = root
        obj.matrix_parent_inverse = Matrix.Identity(4)
        root["eldoria_r15_part"] = part
        root["eldoria_size_studs"] = list(RIG["parts"][part]["size"])
        objs[part] = (root, obj)
    return geos, fits, cf, objs


def qa(geos, fits, cf_stand, objs):
    report = {"parts": {}, "errors": [], "warnings": []}
    bpy.context.view_layer.update()
    total = 0
    for part in PARTS:
        root, obj = objs[part]
        r = cc.qa_mesh(obj, max_tris=MAX_PART_TRIS)
        vs = [to_roblox(v.co) for v in obj.data.vertices]
        lo = Vector(tuple(min(v[i] for v in vs) for i in range(3)))
        hi = Vector(tuple(max(v[i] for v in vs) for i in range(3)))
        dims, centre, size = hi - lo, (lo + hi) / 2, part_size(part)
        r["bboxStuds"] = [round(d, 4) for d in dims]
        r["bboxCentreStuds"] = [round(c + 0.0, 4) for c in centre]
        r["sizeStuds"] = list(RIG["parts"][part]["size"])
        r["fit"] = fits[part]
        report["parts"][part] = r
        report["errors"] += [f"{part}: {e}" for e in r["errors"]]
        for i, axis in enumerate("XYZ"):
            if abs(dims[i] - size[i]) > BBOX_TOL:
                report["errors"].append(f"{part}: bbox {axis} {dims[i]:.4f} != size {size[i]}")
            if abs(centre[i]) > CENTRE_TOL:
                report["errors"].append(f"{part}: bbox centre {axis} {centre[i]:.4f} not at origin")
            if abs(fits[part]["scale"][i] - 1) > FIT_WARN:
                report["warnings"].append(f"{part}: fit scale {axis} {fits[part]['scale'][i]}")
        if r["triangles"] < MIN_PART_TRIS:
            report["warnings"].append(f"{part}: {r['triangles']} tris below the {MIN_PART_TRIS} target")
        if obj.name != PREFIX + part or root.name != f"ROOT | {PREFIX}{part}":
            report["errors"].append(f"{part}: object/ROOT name mismatch")
        for mname in r["material_names"]:
            if mname not in cc.PALETTE or not mname.startswith(PREFIX):
                report["errors"].append(f"{part}: material {mname} is not an own {PREFIX} colour")
        if obj.data.color_attributes:
            report["errors"].append(f"{part}: has colour attributes (colour by material only)")
        total += r["triangles"]
    report["totalTriangles"] = total
    if total > MAX_BODY_TRIS:
        report["errors"].append(f"body {total} tris > {MAX_BODY_TRIS}")
    solids = {p: Solid(geos[p]) for p in PARTS}
    balls = check_joint_balls(solids)
    report["jointBalls"] = balls
    for b in balls:
        if b["outside"] and b["mode"] == "full":
            report["errors"].append(f"{b['part']}: joint ball at {b['attachment']} not contained "
                                    f"({b['outside']}/{b['samples']} samples outside)")
        elif b["outside"]:
            # Pivot on a box face: a rounded shoulder/neck cannot fill the whole half ball; report only.
            report["warnings"].append(f"{b['part']}: half joint ball at {b['attachment']} partly uncovered "
                                      f"({b['outside']}/{b['samples']} samples)")
    report["absolute_paths"] = cc.qa_paths()
    if report["absolute_paths"]:
        report["errors"].append("absolute paths stored")
    return report, solids


def specs(report, specs_dir):
    parts = []
    for part in PARTS:
        r = report["parts"][part]
        parts.append({
            "name": PREFIX + part, "r15Part": part, "sizeStuds": r["sizeStuds"], "bboxStuds": r["bboxStuds"],
            "bboxCentreStuds": r["bboxCentreStuds"], "triangles": r["triangles"],
            "materials": r["material_names"], "fit": r["fit"],
            "rigAttachments": {k: v for k, v in RIG["parts"][part]["attachments"].items() if "Rig" in k},
        })
    kit = {
        "id": KIT_ID,
        "category": "character-body",
        "description": "Stage 3 trial: Orc full body as 15 rigid R15 body-part meshes (replace the visuals of the "
                       "standard R15 MeshParts via ApplyMesh; rig, Motor6Ds and animation stay R15). DRAFT static "
                       "generator output, not production art; unverified in Studio.",
        "source": SOURCE_REL,
        "generator": "tools/gen/characters/orc_body.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "race": "Orc",
        "referenceRig": RIG_REL + " (measured in Studio 2026-12-20)",
        "units": {"blender": "metre", "studM": cc.STUD_M, "specs": "studs, Roblox axes (X wide, Y up, Z depth, "
                  "front -Z)"},
        "forwardAxisBlender": "-Y",
        "meshOrigin": "part centre; mesh bounding box equals the part Size (per axis within "
                      f"{BBOX_TOL} stud)",
        "colouring": "by material only (no vertex colours, no textures); multi-material parts need an atlas or a "
                     "single-colour decision before Roblox shows more than one colour per MeshPart",
        "accessoriesKeptSeparate": ["Orc_Tusks", "Orc_BrowRidge", "Orc_WarKilt", "Orc_Belt", "Orc_WarHarness"],
        "budgets": {"maxTrianglesPerPart": MAX_PART_TRIS, "targetMinTrianglesPerPart": MIN_PART_TRIS,
                    "maxTrianglesBody": MAX_BODY_TRIS, "maxMaterialsPerPart": 6,
                    "note": "project targets, not verified Roblox limits"},
        "totalTriangles": report["totalTriangles"],
        "bentTestPoseDegrees": BENT_POSE,
        "jointBalls": report["jointBalls"],
        "seamProbe": report.get("seamProbe", {}),
        "parts": parts,
        "unverified": ["Studio import / ApplyMesh behaviour", "seams in real animations", "hitbox", "respawn",
                       "accessory fit on this body", "Roblox triangle and moderation limits"],
    }
    cc.write_json(Path(specs_dir) / f"{KIT_ID}.json", kit)


def add_posed_copies(objs, cf, label):
    col = bpy.data.collections.new(f"PREVIEW | {label}")
    bpy.context.scene.collection.children.link(col)
    for part in PARTS:
        src = objs[part][1]
        o = bpy.data.objects.new(f"{label} | {src.name}", src.data)
        o.matrix_world = blender_matrix(cf[part])
        col.objects.link(o)
    return col


def set_visible(collections_on):
    for lc in bpy.context.view_layer.layer_collection.children:
        lc.exclude = lc.collection.name not in collections_on


def world_bounds(col):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in col.all_objects:
        if o.type != "MESH":
            continue
        a, b = cc.bounds(o)
        for i in range(3):
            lo[i], hi[i] = min(lo[i], a[i]), max(hi[i], b[i])
    return lo, hi


def part_bounds(objs, part, cf, pad=0.05):
    me = objs[part][1].data
    m = blender_matrix(cf[part])
    pts = [m @ v.co for v in me.vertices]
    lo = Vector(tuple(min(p[i] for p in pts) - pad for i in range(3)))
    hi = Vector(tuple(max(p[i] for p in pts) + pad for i in range(3)))
    return lo, hi


def render(objs, cf_stand, cf_bent, out_dir, threads):
    out = Path(out_dir)
    library = bpy.data.collections[LIBRARY]
    bent = add_posed_copies(objs, cf_bent, "Bent")
    files = []
    set_visible({LIBRARY})
    lo, hi = world_bounds(library)
    files += cc.render_views(out, "standing-", lo, hi, views=("front", "side", "back", "three-quarter"),
                             resolution=(640, 800), threads=threads, samples=32)
    lo, hi = part_bounds(objs, "Head", cf_stand)
    files += cc.render_views(out, "head-", lo, hi, views=("front", "side", "three-quarter"), threads=threads,
                             samples=32, margin=1.1)
    lo, hi = part_bounds(objs, "LeftHand", cf_stand, pad=0.04)
    files += cc.render_views(out, "hand-left-", lo, hi, views=("front", "side", "three-quarter"),
                             threads=threads, samples=32, margin=1.4)
    set_visible({bent.name})
    lo, hi = world_bounds(bent)
    files += cc.render_views(out, "bent-", lo, hi, views=("front", "side", "three-quarter", "back"),
                             resolution=(800, 800), threads=threads, samples=32)
    set_visible({LIBRARY})
    return files


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    geos, fits, cf_stand, objs = build()
    report, solids = qa(geos, fits, cf_stand, objs)
    cf_bent = ground(pose_cframes(BENT_POSE), geos)
    report["seamProbe"] = seam_probe(cf_stand, cf_bent, solids)
    for part in PARTS:
        r = report["parts"][part]
        print(f"QA {part:14s} tris={r['triangles']:5d} mats={r['materials']} bbox={r['bboxStuds']} "
              f"size={r['sizeStuds']} fit={r['fit']['scale']} errors={r['errors']}")
    print(f"TOTAL tris={report['totalTriangles']} (max {MAX_BODY_TRIS})")
    for b in report["jointBalls"]:
        print(f"BALL {b['part']:14s} {b['attachment']:28s} r={b['radius']} {b['mode']:6s} "
              f"outside={b['outside']}/{b['samples']}")
    for j, row in report["seamProbe"].items():
        print(f"SEAM {j:14s} standing min={row['standing']['minDepth']} bent min={row['bent']['minDepth']} "
              f"bent={row['bent']['depths']}")
    for w in report["warnings"]:
        print("WARN", w)
    if args.report:
        cc.write_json(args.report, report)
    if report["errors"]:
        raise SystemExit("QA failed: " + "; ".join(report["errors"]))
    bpy.context.scene.render.filepath = "//"
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
    print(f"SAVED {out}")
    specs(report, args.specs)
    if args.render:
        for f in render(objs, cf_stand, cf_bent, str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)


if __name__ == "__main__":
    main()
