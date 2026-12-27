"""Wolf creature (Eldoria, Greenvale): 13 rigid mesh parts (12 quad parts + the lower jaw) in the rest pose, RigKind "Quad", DRAFT.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/wolf.py -- \
    [--out assets/source/eldoria-creatures-wolf-v1.blend] \
    [--spec assets/specs/creatures-wolf-v1.json] [--render assets/previews/creatures-wolf-v1] \
    [--report FILE] [--threads N] [--eyes blue|yellow]

FBX for the Studio import (git-ignored): run tools/gen/export_vertex_colors.py with root name `Wolf`
(without "ROOT | ") and output assets/export/handoff/wolf-color/Wolf.fbx; it does not triangulate.
Note: the head and snout reach about 1.2 studs past the front of the rootBox (nose at z = -3.49 vs -2.3);
that is intentional (the rootBox is only the collision box).

Scene: one empty "ROOT | Wolf" at the origin; the 13 Wolf_* meshes are flat direct children, every mesh
has an identity transform and its vertices are baked in rest-pose space (standing, paws on the ground).
Units and axes as goblin.py: geometry is authored in Roblox studs (X right, Y up, Z back, front = -Z)
and creature_common converts to Blender metres (STUD_M = 0.28 m per stud, Z up, front = Blender -Y).
`_FL`/`_BL` parts sit at Roblox X < 0 (left), `_FR`/`_BR` at X > 0; F parts at Z < 0, B parts at Z > 0.
Joint names/order equal CreaturePose.QuadJoints (src/shared/Eldoria/CreaturePose.luau); the last one, Jaw (parent Head,
hinge at the mouth corner), is the wolf's only. Negative X opens the mouth. All four knees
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
from mathutils.bvhtree import BVHTree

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
MAX_MATERIALS = 9  # the head: three greys, cream, dark, black, eye, ear and scar
SHOULDER_HEIGHT_RANGE = (3.2, 3.45)  # top of the body loft (withers), studs
MAX_RUFF_TOP = 3.85  # neck ruff / hackles may rise above the withers
BALL_RADIUS = 0.1  # studs, QA ball that must sit inside both parts of a rotating joint
ROOT_BOX = {"sizeStuds": [2.2, 2.0, 4.6], "centreStuds": [0, 2.3, 0]}  # factory wolf collision root
HIP_HEIGHT = 1.3
BBOX_TOL = 0.001
MAX_TAIL_DROP_DEG = 30.0

# Flat colours of the RobelioR toy style (sRGB), as painted on the design sheet; FurDeep lies between FurDark and Fur for the shingled leaves.
cc.PALETTE.update({
    "Wolf_Fur": ((113, 108, 122), 0.0, 0.85),
    "Wolf_FurDeep": ((95, 90, 105), 0.0, 0.85),
    "Wolf_FurDark": ((48, 43, 50), 0.0, 0.6),  # nose, claws, pads
    "Wolf_Black": ((20, 17, 20), 0.0, 0.5),  # pupils, eye rims, nostrils, mouth line
    "Wolf_FurGrey": ((164, 157, 165), 0.0, 0.85),
    "Wolf_FurPale": ((198, 188, 185), 0.0, 0.85),  # light mane leaves
    "Wolf_FurLight": ((218, 207, 201), 0.0, 0.85),
    "Wolf_FurBeige": ((202, 188, 179), 0.0, 0.85),  # shaded cream: legs and belly under the cream leaves
    "Wolf_Ear": ((160, 98, 82), 0.0, 0.85),
    "Wolf_Scar": ((166, 88, 62), 0.0, 0.8),
    "Wolf_Eye": ((38, 150, 240), 0.0, 0.3),
})
EYE_COLOURS = {"blue": (38, 150, 240), "yellow": (250, 190, 24)}  # --eyes
FUR, DEEP, DARK, GREY, LIGHT = ("Wolf_Fur", "Wolf_FurDeep", "Wolf_FurDark", "Wolf_FurGrey", "Wolf_FurLight")
BEIGE, PALE, EAR, SCAR, EYE, BLACK = ("Wolf_FurBeige", "Wolf_FurPale", "Wolf_Ear", "Wolf_Scar", "Wolf_Eye",
                                      "Wolf_Black")

PARTS = ["Torso", "Head", "Tail1", "Tail2", "UpperLeg_FL", "UpperLeg_FR", "UpperLeg_BL", "UpperLeg_BR",
         "LowerLeg_FL", "LowerLeg_FR", "LowerLeg_BL", "LowerLeg_BR", "Jaw"]
NAMES = [PREFIX + p for p in PARTS]

# Rest-pose design points, Roblox world studs (front = -Z). x is given for the RIGHT side (Roblox +X);
# the left side mirrors x. The joint positions in the spec come from here.
ROOT_POS = (0.0, 2.3, 0.0)
NECK = (0.0, 3.0, -1.55)  # neck base in the ruff; Wolf_Head carries neck + skull
JAW = (0.0, 2.80, -2.56)  # hinge at the mouth corner
TAIL1 = (0.0, 3.02, 2.08)
TAIL2 = (0.0, 2.66, 2.84)
TAIL_TIP = (0.0, 2.13, 3.80)  # end of the tail core (bone axis); the fur leaves hang lower
SHOULDER = (0.47, 2.62, -1.22)
CARPUS = (0.47, 1.17, -1.18)  # Knee_F* (~45 % of the shoulder-joint height)
PAW_F = (0.47, 0.14, -1.36)
HIP = (0.43, 2.66, 1.36)
STIFLE = (0.47, 1.74, 0.98)  # Knee_B*
PAW_B = (0.47, 0.14, 1.50)


def V(s, p):
    return Vector((s * p[0], p[1], p[2]))


class Skin:
    """Surface of a loft: closed point rings (first point = dorsal / back, then towards +X).

    p(v, a): v = ring index (float), a = 0..1 around the ring; normal and flow directions for fur leaves.
    """

    def __init__(self, rings):
        self.rings = [[Vector(p) for p in r] for r in rings]
        self.mid = [sum(r, Vector()) / len(r) for r in self.rings]

    def p(self, v, a):
        n = len(self.rings[0])
        v = min(max(v, 0.0), len(self.rings) - 1.0)
        i = min(int(v), len(self.rings) - 2)
        u = (a % 1.0) * n
        k = int(u) % n

        def on(r):
            return r[k].lerp(r[(k + 1) % n], u - int(u))
        return on(self.rings[i]).lerp(on(self.rings[i + 1]), v - i)

    def frame(self, v, a):
        """(point, outward normal, direction along the rings, direction around towards larger a)."""
        lo, hi = max(v - 0.4, 0.0), min(v + 0.4, len(self.rings) - 1.0)
        along = (self.p(hi, a) - self.p(lo, a)).normalized()
        around = (self.p(v, a + 0.05) - self.p(v, a - 0.05)).normalized()
        n = along.cross(around).normalized()
        at = self.p(v, a)
        i = min(int(v), len(self.mid) - 2)
        if n.dot(at - self.mid[i].lerp(self.mid[i + 1], v - i)) < 0:
            n = -n
        return at, n, along, around

    def solid(self, g, mat, cap0=0.05, cap1=0.05):
        """Add the closed loft; mat: name or function (ring span, ring segment) -> name."""
        fn = mat if callable(mat) else (lambda i, k: mat)
        n, last = len(self.rings[0]), len(self.rings) - 1
        verts = [p for r in self.rings for p in r]
        faces, mats = [], []
        for i in range(last):
            for k in range(n):
                j = (k + 1) % n
                faces.append([i * n + k, i * n + j, (i + 1) * n + j, (i + 1) * n + k])
                mats.append(fn(i, k))
        for ring, inner, cap in ((0, 1, cap0), (last, last - 1, cap1)):
            pole = len(verts)
            verts.append(self.mid[ring] + (self.mid[ring] - self.mid[inner]).normalized() * cap)
            for k in range(n):
                faces.append([ring * n + k, ring * n + (k + 1) % n, pole])
                mats.append(fn(min(ring, last - 1), k))
        island(g, verts, faces, mats)
        return self


def island(g, verts, faces, mats):
    """One closed island with a material per face."""
    f0 = len(g.faces)
    g.add(verts, faces, mats[0])
    g.mats[f0:] = mats


def half_ring(z, half):
    """Ring in the XY plane from a right-half profile [(x, y)] that starts and ends on the centre line."""
    return [(x, y, z) for x, y in half] + [(-x, y, z) for x, y in half[-2:0:-1]]


def sweep(path, radii, n=8, e=2.0):
    """Rings around a path [(x, y, z)] in a plane of constant x. radii: (side radius, radius in the YZ plane)."""
    path = [Vector(p) for p in path]
    rings = []
    for i, c in enumerate(path):
        d = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
        d = Vector((0, d.y, d.z)).normalized()
        up = d.cross(Vector((1, 0, 0)))
        rx, ry = radii[i]
        rings.append([c + Vector((1, 0, 0)) * rx * cr._se(math.sin(2 * math.pi * k / n), e)
                      + up * ry * cr._se(math.cos(2 * math.pi * k / n), e) for k in range(n)])
    return Skin(rings)


def blade(g, root, tip, width, mat, n=None, bulge=0.07, thick=0.15, sink=0.07):
    """Pointed fur leaf from a root (hidden under the leaf in front) to a sharp tip: softly keeled, widest at a third.

    n: outward direction; default = away from the body axis. 16 tris, narrow leaves 10.
    """
    a, b = Vector(root), Vector(tip)
    d = b - a
    if n is None:
        m = a.lerp(b, 0.5)
        n = Vector((m.x, 0.42 * (m.y - 2.55), 0.0))
    n = Vector(n)
    n = (n - d.normalized() * n.dot(d.normalized())).normalized()
    w = d.normalized().cross(n)
    rows = ((0.0, 0.55), (0.36, 1.0), (0.70, 0.70)) if width >= 0.3 else ((0.0, 0.6), (0.42, 1.0))
    verts = []
    for t, wide in rows:
        c = a + d * t + n * (-sink if t == 0 else bulge * 4 * t * (1 - t))
        half, h = w * width * wide / 2, width * thick * wide
        verts += [c - half - n * h * 0.4, c + n * h, c + half - n * h * 0.4]
    verts.append(b)
    faces, last = [[0, 1, 2]], (len(rows) - 1) * 3
    for i in range(0, last, 3):
        faces += [[i + p, i + q, i + 3 + q, i + 3 + p] for p, q in ((0, 1), (1, 2), (2, 0))]
    faces += [[last + p, last + q, last + 3] for p, q in ((0, 1), (1, 2), (2, 0))]
    g.add(verts, faces, mat)


CREST_THICK = 0.22  # the centre leaves are seen edge-on from the side


def tufts(g, rows, **kw):
    """Fur leaves [(root, tip, width, colour)]: centre leaves (x = 0) once, all others on both sides."""
    for root, tip, width, mat in rows:
        for s in (1, -1) if root[0] or tip[0] else (1,):
            k = dict(kw)
            if not (root[0] or tip[0]):
                k["thick"] = max(k.get("thick", 0.15), CREST_THICK)
            if k.get("n") is not None:
                k["n"] = V(s, k["n"])
            blade(g, V(s, root), V(s, tip), width, mat, **k)


def fur(g, skin, v, a, length, width, mat, swing=0.0, lift=0.03, **kw):
    """Fur leaf lying on a skin, flowing along the rings; swing (degrees) turns it towards larger a."""
    at, n, along, around = skin.frame(v, a)
    r = math.radians(swing)
    blade(g, at, at + (along * math.cos(r) + around * math.sin(r)) * length + n * lift, width, mat, n=n, **kw)


def gem(g, centre, normal, up, outline, front, back, mat):
    """Closed facet plate: outline [(side, up)] around centre, a front apex (front) and a back apex (-back).

    side points towards +X for a plate that faces -Z.
    """
    n = Vector(normal).normalized()
    y = (Vector(up) - n * Vector(up).dot(n)).normalized()
    x = n.cross(y)
    if x.x < 0:
        x = -x
    c = Vector(centre)
    mx = sum(o[0] for o in outline) / len(outline)
    my = sum(o[1] for o in outline) / len(outline)
    verts = [c + x * ox + y * oy for ox, oy in outline]
    k = len(verts)
    verts += [c + x * mx + y * my + n * front, c + x * mx + y * my - n * back]
    faces = [[i, (i + 1) % k, k] for i in range(k)] + [[(i + 1) % k, i, k + 1] for i in range(k)]
    g.add(verts, faces, mat)


def mirrored(src):
    """Copy of a Geo mirrored to the other side (x -> -x)."""
    g = cr.Geo()
    for f0, f1 in src.islands:
        idx = sorted({i for f in src.faces[f0:f1] for i in f})
        at = {i: k for k, i in enumerate(idx)}
        island(g, [(-src.verts[i].x, src.verts[i].y, src.verts[i].z) for i in idx],
               [[at[i] for i in reversed(f)] for f in src.faces[f0:f1]], src.mats[f0:f1])
    return g


def merge(g, src):
    for f0, f1 in src.islands:
        idx = sorted({i for f in src.faces[f0:f1] for i in f})
        at = {i: k for k, i in enumerate(idx)}
        island(g, [src.verts[i] for i in idx], [[at[i] for i in f] for f in src.faces[f0:f1]], src.mats[f0:f1])


def both(g, build):
    """Add build(geo) for the right side (+X) and its mirror image."""
    sub = cr.Geo()
    build(sub)
    merge(g, sub)
    merge(g, mirrored(sub))


# --------------------------------------------------------------------------- parts
# Body loft: (z, right half profile from the spine to the belly line). Withers, mid-back dip, rump.
BODY = [
    (-2.02, [(0, 2.95), (0.22, 2.90), (0.36, 2.66), (0.34, 2.30), (0.18, 2.02), (0, 1.94)]),
    (-1.68, [(0, 3.28), (0.42, 3.18), (0.70, 2.85), (0.68, 2.24), (0.36, 1.72), (0, 1.60)]),
    (-1.05, [(0, 3.42), (0.44, 3.32), (0.76, 2.90), (0.74, 2.20), (0.38, 1.64), (0, 1.53)]),
    (-0.25, [(0, 3.34), (0.40, 3.25), (0.70, 2.86), (0.68, 2.22), (0.36, 1.70), (0, 1.60)]),
    (0.50, [(0, 3.20), (0.36, 3.13), (0.61, 2.82), (0.58, 2.32), (0.31, 1.90), (0, 1.80)]),
    (1.10, [(0, 3.24), (0.39, 3.16), (0.65, 2.84), (0.62, 2.38), (0.33, 2.06), (0, 1.98)]),
    (1.65, [(0, 3.27), (0.37, 3.18), (0.62, 2.82), (0.58, 2.40), (0.30, 2.20), (0, 2.14)]),
    (2.22, [(0, 3.12), (0.24, 3.06), (0.38, 2.84), (0.34, 2.58), (0.18, 2.46), (0, 2.42)]),
]
# Mane core: a cone that widens and rises backwards, so its fur leaves also face the viewer in front.
RUFF = [
    (-2.00, [(0, 3.40), (0.34, 3.30), (0.56, 2.96), (0.54, 2.46), (0.30, 2.08), (0, 1.98)]),
    (-1.50, [(0, 3.70), (0.46, 3.58), (0.78, 3.05), (0.76, 2.36), (0.42, 1.78), (0, 1.66)]),
    (-0.95, [(0, 3.72), (0.50, 3.58), (0.88, 3.02), (0.82, 2.36), (0.42, 1.74), (0, 1.60)]),
    (-0.42, [(0, 3.54), (0.44, 3.44), (0.76, 2.94), (0.71, 2.40), (0.36, 1.90), (0, 1.78)]),
    (0.20, [(0, 3.28), (0.38, 3.20), (0.67, 2.86), (0.65, 2.32), (0.34, 1.84), (0, 1.74)]),
    (0.60, [(0, 3.08), (0.30, 3.00), (0.50, 2.78), (0.48, 2.36), (0.25, 1.98), (0, 1.90)]),
]
# Leaves are (root, tip, width, colour) for the right side; the outlines are read off the side and front views.
MANE_LIGHT = [  # raised pale ring over the shoulders
    ((0, 3.58, -1.40), (0, 3.66, -0.36), 0.60, GREY),
    ((0.28, 3.62, -1.42), (0.36, 3.70, -0.26), 0.56, GREY),
    ((0.54, 3.46, -1.42), (0.74, 3.38, -0.14), 0.58, GREY),
    ((0.76, 3.12, -1.42), (1.00, 3.00, -0.28), 0.58, PALE),
    ((0.80, 2.86, -1.55), (1.18, 2.58, -0.66), 0.56, PALE),
    ((0.76, 2.68, -1.78), (1.15, 2.22, -1.10), 0.52, PALE),
    ((0.62, 2.60, -1.95), (0.92, 1.94, -1.46), 0.46, PALE),
]
MANE_DARK = [  # second ring behind it, running out over the back
    ((0, 3.50, -0.80), (0, 3.27, 0.40), 0.58, FUR),
    ((0.30, 3.44, -0.80), (0.35, 3.15, 0.36), 0.54, DEEP),
    ((0.58, 3.22, -0.82), (0.66, 2.94, 0.32), 0.54, FUR),
    ((0.78, 2.92, -0.86), (0.84, 2.64, 0.16), 0.54, DEEP),
    ((0.80, 2.64, -1.00), (0.88, 2.24, -0.18), 0.52, FUR),
    ((0.76, 2.40, -1.00), (0.84, 1.92, -0.42), 0.46, DEEP),
]
BACK = [  # flat shingles along the spine
    ((0, 3.32, -0.25), (0, 3.26, 0.95), 0.52, DEEP),
    ((0.28, 3.25, -0.10), (0.32, 3.19, 1.10), 0.48, FUR),
    ((0.50, 2.98, 0.10), (0.60, 2.90, 1.00), 0.46, FUR),
    ((0, 3.22, 0.75), (0, 3.34, 1.62), 0.52, FUR),
    ((0.30, 3.17, 0.90), (0.36, 3.20, 1.80), 0.48, DEEP),
    ((0.52, 2.98, 0.85), (0.60, 2.90, 1.85), 0.46, FUR),
    ((0, 3.27, 1.38), (0, 3.20, 2.22), 0.50, DEEP),
    ((0.24, 3.18, 1.55), (0.32, 3.00, 2.32), 0.46, FUR),
]
BIB = [  # cream chest, lowest layer first
    ((0, 2.20, -1.90), (0, 1.46, -1.72), 0.56, LIGHT),
    ((0.26, 2.25, -1.90), (0.27, 1.54, -1.74), 0.46, BEIGE),
    ((0.48, 2.32, -1.82), (0.54, 1.68, -1.62), 0.44, LIGHT),
    ((0.16, 2.60, -2.12), (0.15, 1.86, -2.00), 0.42, LIGHT),
    ((0.42, 2.66, -2.04), (0.46, 2.00, -1.92), 0.44, BEIGE),
    ((0, 2.84, -2.22), (0, 2.12, -2.22), 0.44, LIGHT),
    ((0.28, 2.88, -2.16), (0.32, 2.28, -2.20), 0.42, LIGHT),
    ((0.52, 2.86, -2.02), (0.70, 2.24, -1.86), 0.42, GREY),
]


def build_torso():
    g = cr.Geo()
    body = Skin([half_ring(*r) for r in BODY])
    # island 0 = body (withers QA); cream belly = the lower two strips on each side
    body.solid(g, lambda i, k: BEIGE if k in (3, 4, 5, 6) else FUR)
    Skin([half_ring(*r) for r in RUFF]).solid(g, lambda i, k: BEIGE if k in (3, 4, 5, 6) else FUR)
    tufts(g, BACK, bulge=0.03, thick=0.09, sink=0.05)
    tufts(g, MANE_DARK, bulge=0.05, thick=0.13)
    tufts(g, MANE_LIGHT, bulge=0.07)
    tufts(g, BIB, n=(0.25, 0.1, -1), bulge=0.05)

    def side(q):  # jagged slate edge over the cream belly
        for v, ln, w in ((2.5, 0.66, 0.50), (2.9, 0.66, 0.50), (3.3, 0.66, 0.50), (3.7, 0.62, 0.48), (4.1, 0.54, 0.44)):
            fur(q, body, v, 0.262, ln, w, FUR, swing=34, lift=0.015, bulge=0.015, thick=0.06, sink=0.03)
    both(g, side)
    return g


# Skull and muzzle: (z, right half profile crown -> brow -> temple -> cheek -> lip -> jaw -> chin).
SKULL_RINGS = [
    (-3.34, [(0, 3.23), (0.12, 3.20), (0.18, 3.10), (0.20, 2.98), (0.17, 2.88), (0.10, 2.80), (0, 2.78)]),
    (-3.05, [(0, 3.42), (0.13, 3.38), (0.22, 3.22), (0.27, 3.02), (0.24, 2.86), (0.13, 2.74), (0, 2.71)]),
    (-2.86, [(0, 3.57), (0.16, 3.53), (0.28, 3.34), (0.36, 3.08), (0.33, 2.86), (0.18, 2.72), (0, 2.69)]),
    (-2.66, [(0, 3.87), (0.22, 3.83), (0.43, 3.58), (0.47, 3.20), (0.41, 2.88), (0.21, 2.71), (0, 2.67)]),
    (-2.38, [(0, 4.06), (0.31, 3.98), (0.57, 3.68), (0.60, 3.20), (0.50, 2.84), (0.25, 2.68), (0, 2.64)]),
    (-2.02, [(0, 4.08), (0.35, 3.98), (0.62, 3.62), (0.64, 3.15), (0.50, 2.78), (0.25, 2.64), (0, 2.60)]),
    (-1.70, [(0, 3.95), (0.34, 3.86), (0.58, 3.52), (0.58, 3.10), (0.44, 2.76), (0.22, 2.64), (0, 2.60)]),
]
# Neck core on the head part, again a cone that widens backwards; it ends 0.4 studs behind the Neck pivot.
MANE = [
    (-2.30, [(0, 3.96), (0.34, 3.88), (0.58, 3.58), (0.58, 3.10), (0.34, 2.72), (0, 2.62)]),
    (-1.85, [(0, 4.12), (0.46, 3.98), (0.74, 3.50), (0.74, 2.95), (0.42, 2.52), (0, 2.42)]),
    (-1.45, [(0, 4.00), (0.46, 3.86), (0.76, 3.34), (0.74, 2.86), (0.40, 2.46), (0, 2.38)]),
    (-1.15, [(0, 3.72), (0.30, 3.62), (0.48, 3.20), (0.46, 2.86), (0.26, 2.62), (0, 2.56)]),
]
NECK_BACK = [
    ((0, 4.10, -1.95), (0, 3.98, -1.02), 0.58, FUR),
    ((0.28, 4.03, -1.95), (0.34, 4.03, -1.00), 0.54, FUR),
    ((0.54, 3.80, -1.95), (0.74, 3.70, -0.98), 0.54, GREY),
    ((0.70, 3.46, -1.96), (0.98, 3.26, -0.98), 0.54, FUR),
    ((0.72, 3.14, -2.00), (1.17, 2.88, -1.10), 0.52, GREY),
    ((0.68, 2.92, -2.05), (1.02, 2.58, -1.36), 0.48, DEEP),
    ((0.56, 2.80, -2.15), (0.84, 2.38, -1.66), 0.44, FUR),
    ((0.34, 2.72, -2.25), (0.52, 2.26, -1.96), 0.40, LIGHT),
]
NECK_FRONT = [
    ((0, 4.08, -2.42), (0, 4.28, -1.52), 0.48, FUR),
    ((0.24, 4.02, -2.30), (0.28, 4.27, -1.46), 0.48, FUR),
    ((0.50, 3.78, -2.20), (0.74, 4.00, -1.36), 0.48, FUR),
    ((0.62, 3.56, -2.28), (0.96, 3.56, -1.40), 0.46, DEEP),
    ((0.60, 3.32, -2.25), (1.12, 3.14, -1.50), 0.46, FUR),
    ((0.54, 3.02, -2.25), (0.92, 2.72, -1.70), 0.42, FUR),
]
CHEEKS = [
    ((0.50, 3.50, -2.52), (1.10, 3.34, -1.78), 0.38, FUR),
    ((0.42, 3.22, -2.62), (1.00, 2.98, -1.90), 0.46, LIGHT),
    ((0.36, 2.98, -2.62), (0.78, 2.70, -2.12), 0.40, LIGHT),
    ((0.24, 2.84, -2.58), (0.44, 2.50, -2.24), 0.36, LIGHT),
]
SCAR_SIDE = -1  # the scar crosses the wolf's left eye (Roblox X < 0), as on the design sheet

# The muzzle is split along the mouth line: (z, lip height) in front of the mouth corner.
LIPS = [(-3.34, 2.875), (-3.05, 2.885), (-2.86, 2.925), (-2.68, 2.970)]
THROAT_Z, THROAT_END_Z = -2.68, -2.66  # the back wall of the mouth: palate -> full skull profile
JAW_TUCK = [(-2.52, 0.90), (-2.40, 0.75)]  # (z, scale): rear of the lower jaw, hidden inside the skull


def skull_profile(z):
    for (z0, a), (z1, b) in zip(SKULL_RINGS, SKULL_RINGS[1:]):
        if z0 <= z <= z1:
            t = (z - z0) / (z1 - z0)
            return [(p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t) for p, q in zip(a, b)]
    raise ValueError(z)


def upper_rings():
    """Skull rings: in front of the throat the underside is the flat palate on the mouth line."""
    out = []
    for z, lip in LIPS:
        p = skull_profile(z)
        k = 0.0 if z == LIPS[0][0] else 1.0  # the lips meet at the front: no slit when closed
        out.append((z, p[:4] + [(p[4][0], lip), (p[4][0] * 0.6, lip + 0.02 * k), (0, lip + 0.03 * k)]))
    out.append((THROAT_END_Z, skull_profile(THROAT_END_Z)))
    return out + [r for r in SKULL_RINGS if r[0] > THROAT_END_Z]


def jaw_rings():
    """Lower jaw: the skull profile below the mouth line, with a slightly sunken mouth floor."""
    out = []
    for z, lip in LIPS[:-1] + [(THROAT_END_Z - 0.005, LIPS[-1][1])]:
        p = skull_profile(z)
        low = p[4] if p[4][1] < lip - 0.02 else ((p[4][0] + p[5][0]) / 2 * 1.08, (lip + p[5][1]) / 2)
        k = 0.0 if z == LIPS[0][0] else 1.0
        out.append((z, [(0, lip - 0.045 * k), (p[4][0] * 0.65, lip - 0.03 * k), (p[4][0], lip), low, p[5], p[6]]))
    last = out[-1][1]
    return out + [(z, [(x * k, JAW[1] + (y - JAW[1]) * k) for x, y in last]) for z, k in JAW_TUCK]


def tooth(g, root, tip, r):
    cr.tube(g, root, tip, [(0.0, r, r), (1.0, 0.004, 0.004)], LIGHT, segs=4, cap0=0.004, cap1=0.003)


def build_jaw():
    g = cr.Geo()
    rings = [half_ring(*r) for r in jaw_rings()]
    n = len(rings[0])
    Skin(rings).solid(g, lambda i, k: BLACK if min(k, n - 1 - k) < 2 else LIGHT, cap0=0.03, cap1=0.05)
    g.mats[-2 * n:] = [LIGHT] * (2 * n)  # both caps are outer fur
    cr.ellipsoid(g, (0, 2.862, -2.96), (0.105, 0.022, 0.27), EAR, u=8, v=4)  # tongue

    def side(q):
        tooth(q, (0.085, 2.83, -3.27), (0.09, 2.935, -3.285), 0.028)  # lower canine
        for z in (-3.10, -2.96):
            tooth(q, (0.17, 2.85, z), (0.175, 2.915, z), 0.02)
    both(g, side)
    return g


def surface(g):
    return BVHTree.FromPolygons(g.verts, g.faces)


def on_face(tree, x, y, z=-4.5):
    """Point of the skull surface seen from the front at (x, y)."""
    hit = tree.ray_cast(Vector((x, y, z)), Vector((0, 0, 1)))[0]
    return hit if hit is not None else Vector((x, y, -2.4))


def marking(g, tree, edges, mat, out, depth=0.07):
    """Closed band that follows the skull surface: edges = [((x, y), (x, y))] in front view, out = height of the middle."""
    verts = []
    for a, b in edges:
        s = 1 if a[0] + b[0] >= 0 else -1
        n = Vector((0.45 * s, 0.2, -0.87))
        pa, pb = on_face(tree, *a), on_face(tree, *b)
        m = on_face(tree, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        verts += [pa + n * out * 0.35, m + n * out, pb + n * out * 0.35, m - n * depth]
    faces, last = [[0, 1, 2, 3]], (len(edges) - 1) * 4
    for i in range(0, last, 4):
        faces += [[i + k, i + (k + 1) % 4, i + 4 + (k + 1) % 4, i + 4 + k] for k in range(4)]
    faces.append([last + k for k in range(4)])
    g.add(verts, faces, mat)


def ring_of(rx, ry, n, cx=0.0, cy=0.0):
    return [(cx + rx * math.cos(2 * math.pi * k / n), cy + ry * math.sin(2 * math.pi * k / n)) for k in range(n)]


def build_head():
    g = cr.Geo()
    skull = Skin([half_ring(*r) for r in upper_rings()])
    whole = cr.Geo()  # the unsplit skull carries the mouth line
    Skin([half_ring(*r) for r in SKULL_RINGS]).solid(whole, FUR, cap0=0.03, cap1=0.1)
    lips = surface(whole)

    def face_colour(i, k):
        k = min(k, 11 - k)  # both sides alike: 0 bridge, 1 brow, 2 temple, 3 lip, 4 jaw, 5 chin
        if k >= 4 and i <= 3:
            return BLACK  # palate and throat wall (the lower jaw covers them when closed)
        if i > 3:
            i -= 1  # the throat wall is an extra ring span
        if i < 2:
            return GREY if k == 0 else LIGHT
        if k == 2 and i == 2:
            return GREY  # pale mask under the eye
        return FUR if k < 2 or (k == 2 and i > 2) else LIGHT
    skull.solid(g, face_colour, cap0=0.03, cap1=0.1)
    first = len(g.mats) - 24  # front cap: outer fur, also below the mouth line's inner edge
    g.mats[first:first + 12] = [GREY if min(k, 11 - k) == 0 else LIGHT for k in range(12)]
    tree = surface(g)
    Skin([half_ring(*r) for r in MANE]).solid(g, lambda i, k: LIGHT if k in (3, 4, 5, 6) else FUR)

    def brow(q):
        # Heavy soft brow that grows out of the skull; the pale patch and the scar follow its surface.
        marking(q, tree, [((0.09, 3.43), (0.08, 3.62)), ((0.20, 3.455), (0.18, 3.78)), ((0.36, 3.50), (0.34, 3.88)),
                          ((0.50, 3.53), (0.50, 3.82)), ((0.575, 3.52), (0.57, 3.62))], FUR, 0.13)
    both(g, brow)
    relief = surface(g)
    both(g, lambda q: marking(q, relief, [((0.105, 3.47), (0.10, 3.58)), ((0.20, 3.51), (0.18, 3.71)), ((0.33, 3.57), (0.31, 3.78)),
                                               ((0.44, 3.63), (0.44, 3.77)), ((0.53, 3.68), (0.53, 3.71))], LIGHT, 0.028))
    relief = surface(g)
    tufts(g, NECK_BACK)
    tufts(g, NECK_FRONT)
    tufts(g, CHEEKS, n=(0.75, 0.25, -0.6), bulge=0.05, thick=0.17)

    def side(q):
        # Round eye in a dark almond rim.
        n, up = Vector((0.66, 0.10, -0.74)).normalized(), Vector((-0.16, 1, 0))
        c = on_face(tree, 0.325, 3.41) + n * 0.032
        gem(q, c, n, up, [(-0.23, -0.10), (-0.16, 0.06), (-0.04, 0.14), (0.09, 0.15), (0.18, 0.12), (0.25, 0.09),
                          (0.18, -0.07), (0.07, -0.150), (-0.08, -0.155)], 0.012, 0.16, BLACK)
        gem(q, c + n * 0.016, n, up, ring_of(0.138, 0.128, 10, 0.01, 0.005), 0.014, 0.05, EYE)
        gem(q, c + n * 0.032, n, up, ring_of(0.050, 0.068, 8, 0.01, 0.0), 0.008, 0.03, BLACK)
        gem(q, c + n * 0.042, n, up, ring_of(0.024, 0.024, 5, 0.055, 0.035), 0.006, 0.02, LIGHT)
        gem(q, c + n * 0.036, n, up, [(-0.24, -0.05), (-0.12, 0.035), (0.02, 0.068), (0.15, 0.080), (0.25, 0.095),
                                      (0.17, 0.140), (0.04, 0.155), (-0.10, 0.11)], 0.010, 0.18, BLACK)  # upper lid
        # Ear: thick rounded shell, reddish inside, pale tufts that grow from the inner edge.
        en, eu, ec = Vector((0.62, 0.0, -0.78)), Vector((0.27, 1, 0.12)), Vector((0.45, 3.80, -2.20))
        gem(q, ec, en, eu, [(-0.33, -0.10), (-0.31, 0.22), (-0.19, 0.52), (-0.07, 0.70), (0.03, 0.70), (0.15, 0.55),
                            (0.28, 0.24), (0.32, -0.10)], -0.05, 0.24, DEEP)
        gem(q, ec + en * 0.012, en, eu, [(-0.23, -0.05), (-0.21, 0.22), (-0.11, 0.46), (-0.02, 0.59), (0.09, 0.46),
                                        (0.20, 0.21), (0.23, -0.05)], -0.04, 0.10, EAR)
        ex = en.cross(eu).normalized()
        ex = ex if ex.x > 0 else -ex
        for (x0, y0), (x1, y1), w in (((-0.20, -0.02), (-0.08, 0.36), 0.16), ((-0.10, -0.06), (0.05, 0.24), 0.15)):
            blade(q, ec + ex * x0 + eu * y0, ec + ex * x1 + eu * y1 + en * 0.0, w, LIGHT, n=en, bulge=0.03, sink=0.03)
        # Mouth line: lies on the lips, thins out at the corner.
        pts = []
        for z, y in ((-3.33, 2.875), (-3.18, 2.865), (-3.00, 2.89), (-2.86, 2.93), (-2.77, 2.975)):
            hit = lips.ray_cast(Vector((2, y, z)), Vector((-1, 0, 0)))[0]
            pts.append(hit)
        pts.insert(0, Vector((0.012, 2.90, -3.372)))
        rad = (0.018, 0.02, 0.02, 0.02, 0.018, 0.006)
        for a, b, r0, r1 in zip(pts, pts[1:], rad, rad[1:]):
            cr.tube(q, a, b, [(0.0, r0, r0), (1.0, r1, r1)], BLACK, segs=4, cap0=0.004, cap1=0.004)
        cr.ellipsoid(q, (0.088, 3.05, -3.488), (0.045, 0.032, 0.014), BLACK, u=6, v=4)  # nostril
    both(g, side)

    def fangs(q):
        tooth(q, (0.12, 2.93, -3.19), (0.125, 2.805, -3.20), 0.034)  # upper canine
        for z, y in ((-3.04, 2.91), (-2.90, 2.94)):
            tooth(q, (0.19, y, z), (0.195, y - 0.085, z), 0.022)
    both(g, fangs)
    blade(g, (0, 3.76, -2.72), (0, 4.24, -2.12), 0.28, DEEP, n=(0, 0.8, -0.6), bulge=0.02, thick=0.08, sink=0.05)  # forehead
    # Nose: broad on top, narrow below.
    nose = Skin([[(0, 3.21, z), (w * 0.8, 3.19, z), (w, 3.09, z), (w * 0.62, 2.98, z), (0, 2.94, z), (-w * 0.62, 2.98, z),
                  (-w, 3.09, z), (-w * 0.8, 3.19, z)] for z, w in ((-3.22, 0.19), (-3.41, 0.215))])
    nose.rings.append([Vector((p.x * 0.72, 3.085 + (p.y - 3.085) * 0.72, -3.485)) for p in nose.rings[1]])
    nose.mid.append(sum(nose.rings[2], Vector()) / 8)
    nose.solid(g, DARK, cap0=0.02, cap1=0.015)
    cr.tube(g, (0, 2.97, -3.385), (0, 2.89, -3.375), [(0.0, 0.016, 0.016), (1.0, 0.016, 0.016)], BLACK, segs=4,
            cap0=0.004, cap1=0.004)
    # Scar over one eye: a slash with a side branch above, one below on the cheek.
    s = SCAR_SIDE
    for edges in (
            [((0.20, 3.98), (0.205, 3.98)), ((0.225, 3.84), (0.275, 3.85)), ((0.24, 3.70), (0.32, 3.70)),
             ((0.30, 3.56), (0.35, 3.57)), ((0.355, 3.50), (0.36, 3.50))],
            [((0.36, 3.88), (0.365, 3.88)), ((0.29, 3.76), (0.33, 3.74)), ((0.27, 3.66), (0.28, 3.66))],
            [((0.33, 3.28), (0.335, 3.28)), ((0.35, 3.19), (0.40, 3.21)), ((0.40, 3.08), (0.43, 3.09)),
             ((0.44, 3.00), (0.445, 3.00))]):
        marking(g, relief, [((s * a[0], a[1]), (s * b[0], b[1])) for a, b in edges], SCAR, 0.03)
    return g


def build_tail1():
    g = cr.Geo()
    core = sweep([(0, 3.03, 1.92), TAIL1, (0, 2.84, 2.46), TAIL2, (0, 2.48, 3.06)],
                 [(0.22, 0.20), (0.30, 0.28), (0.38, 0.38), (0.40, 0.40), (0.28, 0.28)], n=8)
    core.solid(g, FUR, cap0=0.05, cap1=0.08)
    tufts(g, [
        ((0.20, 2.62, 2.15), (0.30, 1.86, 2.62), 0.42, BEIGE),
        ((0.30, 2.70, 2.10), (0.50, 2.04, 2.72), 0.42, GREY),
        ((0.30, 2.86, 2.08), (0.52, 2.38, 2.90), 0.44, DEEP),
        ((0.20, 3.08, 2.02), (0.36, 2.74, 2.98), 0.46, FUR),
        ((0, 3.22, 2.05), (0, 3.00, 2.98), 0.48, DEEP),
    ], n=(0.8, 0.5, 0.25), bulge=0.08)
    return g


def build_tail2():
    """Tail core along the 30 degree axis; a drooping cream core and three layers of long leaves make the plume."""
    g = cr.Geo()
    a, b = Vector(TAIL2), Vector(TAIL_TIP)
    core = sweep([a.lerp(b, t) for t in (-0.12, 0.0, 0.3, 0.55, 0.75)],
                 [(0.28, 0.28), (0.40, 0.40), (0.46, 0.46), (0.38, 0.40), (0.2, 0.2)], n=8)
    core.solid(g, FUR, cap0=0.06, cap1=0.1)
    sweep([(0, 2.40, 2.95), (0, 2.00, 3.14), (0, 1.50, 3.36), (0, 1.05, 3.55)],
          [(0.34, 0.36), (0.42, 0.44), (0.34, 0.36), (0.14, 0.16)], n=8).solid(g, BEIGE, cap0=0.06, cap1=0.1)
    out = (0.85, 0.2, 0.35)
    tufts(g, [  # cream, hanging
        ((0.22, 2.10, 2.66), (0.30, 1.16, 2.86), 0.46, BEIGE),
        ((0.34, 2.05, 2.86), (0.46, 0.94, 3.20), 0.50, BEIGE),
        ((0.22, 1.60, 3.10), (0.20, 0.66, 3.46), 0.46, LIGHT),
        ((0.38, 2.14, 3.06), (0.54, 1.10, 3.50), 0.54, LIGHT),
        ((0.26, 1.95, 3.34), (0.30, 0.82, 3.72), 0.52, LIGHT),
    ], n=out, bulge=0.12, thick=0.20)
    tufts(g, [((0, 1.70, 2.98), (0, 0.76, 3.36), 0.46, BEIGE)], n=(0, -0.4, -1), bulge=0.08)
    blade(g, (0, 1.95, 3.40), (0, 0.44, 3.70), 0.46, LIGHT, n=(0, 0.2, 1), bulge=0.17, thick=0.2)
    tufts(g, [((0.13, 1.95, 3.44), (0.03, 0.46, 3.74), 0.50, LIGHT)], n=(0.7, 0.2, 0.7), bulge=0.14, thick=0.22)
    tufts(g, [  # slate, on top
        ((0.36, 2.44, 2.70), (0.56, 1.76, 3.02), 0.44, GREY),
        ((0.34, 2.44, 3.14), (0.46, 1.78, 3.64), 0.48, DEEP),
        ((0.38, 2.62, 2.80), (0.58, 2.02, 3.36), 0.48, FUR),
        ((0.22, 2.88, 2.84), (0.34, 2.32, 3.60), 0.48, FUR),
    ], n=out, bulge=0.09)
    tufts(g, [((0.12, 2.50, 3.36), (0.06, 1.70, 3.84), 0.44, DEEP), ((0.10, 2.96, 2.90), (0.04, 2.36, 3.74), 0.44, FUR)],
          n=(0.5, 0.5, 0.6), bulge=0.09)
    return g


def upper_colours(cut):
    """Fur above ring span `cut`, cream below."""
    return lambda i, k: FUR if i < cut else BEIGE


def build_upper_leg_front():
    g = cr.Geo()
    x, y, z = SHOULDER
    leg = sweep([(x + 0.02, 2.96, z), (x + 0.07, 2.62, z), (x + 0.09, 2.20, -1.13), (x + 0.08, 1.66, -1.07),
                 (x + 0.07, 1.36, -1.08), (x + 0.06, 1.06, -1.12)],
                [(0.24, 0.32), (0.38, 0.54), (0.38, 0.50), (0.34, 0.45), (0.30, 0.37), (0.25, 0.29)], n=8, e=2.2)
    leg.solid(g, upper_colours(3), cap0=0.08, cap1=0.08)
    cr.ellipsoid(g, CARPUS, (0.24, 0.24, 0.26), BEIGE, u=6, v=4)
    for root, tip, w, mat, n in (
            ((0.80, 2.02, -1.18), (0.86, 1.18, -1.20), 0.38, FUR, (1, 0, -0.2)),  # slate tongues over the cream shin
            ((0.80, 2.00, -0.95), (0.86, 1.42, -0.86), 0.34, FUR, (1, 0, 0.2)),
            ((0.66, 2.00, -1.42), (0.68, 1.34, -1.44), 0.34, FUR, (0.4, 0, -1)),
            ((0.40, 2.00, -1.40), (0.42, 1.50, -1.44), 0.30, FUR, (-0.3, 0, -1)),
            ((0.82, 2.72, -0.92), (0.94, 2.02, -0.55), 0.46, FUR, (1, 0.1, 0)),
            ((0.84, 2.62, -1.42), (0.94, 1.80, -1.42), 0.44, DEEP, (1, 0, -0.5)),
            ((0.88, 2.62, -1.16), (1.00, 1.68, -0.94), 0.50, FUR, (1, 0.1, 0))):
        blade(g, root, tip, w, mat, n=n, bulge=0.04, thick=0.13)
    for root, tip, w in (((0.56, 1.98, -0.86), (0.60, 1.46, -0.44), 0.40), ((0.56, 1.62, -0.90), (0.60, 1.14, -0.54), 0.36)):
        blade(g, root, tip, w, BEIGE, n=(1, 0, 0.3), bulge=0.0, thick=0.36, sink=0.0)
    return g


def paw(g, centre, y_top):
    """Chunky paw under the leg: rounded foot, four arched toes with big claws, dark pads that touch the ground."""
    cx, _y, cz = centre
    cx += 0.12  # the big paws stand a little wider than the joint line
    foot = Skin([[(cx + x, y, cz + z) for x, z in ((0, zb), (wx * 0.75, zb * 0.85), (wx, 0.05), (wx * 0.8, zf * 0.8), (0, zf),
                                                    (-wx * 0.8, zf * 0.8), (-wx, 0.05), (-wx * 0.75, zb * 0.85))]
                 for y, wx, zb, zf in ((y_top, 0.24, 0.30, -0.12), (0.40, 0.32, 0.44, -0.22), (0.20, 0.38, 0.49, -0.34),
                                       (0.03, 0.35, 0.45, -0.36))])
    foot.solid(g, BEIGE, cap0=0.05, cap1=0.0)
    for dx, dz, w in ((-0.30, 0.09, 0.095), (-0.105, 0.0, 0.108), (0.105, 0.0, 0.108), (0.30, 0.09, 0.095)):
        toe = [(0.30, -0.02, 0.13), (0.30, -0.24, 0.19), (0.18, -0.45, 0.15)]  # height, z, radius
        rings = [[(cx + dx + w * k * math.sin(math.pi * j / 3), max(0.02, h + r * 1.05 * math.cos(math.pi * j / 3)),
                   cz + dz + z) for j in range(6)] for (h, z, r), k in zip(toe, (0.95, 1.0, 0.86))]
        Skin(rings).solid(g, BEIGE, cap0=0.02, cap1=0.04)
        # claw: thick at the root, bent down to the ground
        c = Vector((cx + dx, 0.0, cz + dz - 0.45))
        verts = [c + Vector(o) for o in ((0, 0.29, 0.05), (0.070, 0.16, 0.02), (0, 0.07, 0.02), (-0.070, 0.16, 0.02),
                                         (0, 0.23, -0.12), (0.055, 0.11, -0.12), (0, 0.04, -0.08), (-0.055, 0.11, -0.12),
                                         (0, 0.005, -0.21))]
        g.add(verts, [[0, 1, 2, 3]] + [[k, (k + 1) % 4, 4 + (k + 1) % 4, 4 + k] for k in range(4)]
              + [[4 + k, 4 + (k + 1) % 4, 8] for k in range(4)], DARK)
        gem(g, (cx + dx, 0.02, cz + dz - 0.28), (0, -1, 0), (0, 0, -1),
            [(-0.07, -0.08), (-0.06, 0.07), (0.06, 0.07), (0.07, -0.08)], 0.02, 0.04, DARK)
    gem(g, (cx, 0.02, cz + 0.06), (0, -1, 0), (0, 0, -1),
        [(-0.22, -0.15), (-0.18, 0.05), (0, 0.17), (0.18, 0.05), (0.22, -0.15)], 0.02, 0.05, DARK)


def build_lower_leg_front():
    g = cr.Geo()
    x = CARPUS[0]
    leg = sweep([(x + 0.05, 1.36, -1.10), (x + 0.06, 1.17, -1.13), (x + 0.08, 0.86, -1.13), (x + 0.10, 0.60, -1.14),
                 (x + 0.12, 0.38, -1.20)],
                [(0.20, 0.23), (0.29, 0.34), (0.26, 0.29), (0.25, 0.28), (0.30, 0.29)], n=8, e=2.2)
    leg.solid(g, BEIGE, cap0=0.05, cap1=0.05)
    for root, tip, w in (((0.56, 1.22, -0.92), (0.60, 0.74, -0.64), 0.34), ((0.57, 0.92, -0.96), (0.60, 0.46, -0.74), 0.30)):
        blade(g, root, tip, w, BEIGE, n=(1, 0, 0.3), bulge=0.0, thick=0.36, sink=0.0)
    paw(g, PAW_F, 0.50)
    return g


def build_upper_leg_back():
    g = cr.Geo()
    x, y, z = HIP
    leg = sweep([(x - 0.02, 3.04, 1.44), (x + 0.05, 2.70, 1.42), (x + 0.11, 2.34, 1.30), (x + 0.12, 2.02, 1.16),
                 (x + 0.10, 1.74, 1.04), (x + 0.06, 1.50, 0.98)],
                [(0.22, 0.40), (0.36, 0.62), (0.40, 0.66), (0.37, 0.56), (0.31, 0.42), (0.22, 0.28)], n=8, e=2.1)
    leg.solid(g, lambda i, k: BEIGE if (k in (0, 7) and i > 1) or i > 3 else FUR, cap0=0.08, cap1=0.06)
    cr.ellipsoid(g, STIFLE, (0.28, 0.28, 0.30), BEIGE, u=6, v=4)
    for root, tip, w, mat, n in (  # shingled haunch
            ((0.66, 2.10, 0.76), (0.68, 1.50, 0.74), 0.40, FUR, (0.4, 0, -1)),
            ((0.42, 2.10, 0.76), (0.42, 1.60, 0.72), 0.36, DEEP, (-0.3, 0, -1)),
            ((0.84, 2.20, 1.02), (0.86, 1.52, 1.06), 0.44, FUR, (1, 0, -0.3)),
            ((0.86, 2.30, 1.38), (0.86, 1.56, 1.46), 0.46, DEEP, (1, 0, 0.2)),
            ((0.70, 2.80, 1.02), (0.92, 2.06, 0.98), 0.46, FUR, (1, 0.2, -0.3)),
            ((0.74, 2.80, 1.40), (0.94, 2.04, 1.52), 0.50, FUR, (1, 0.2, 0.1)),
            ((0.62, 2.86, 1.66), (0.78, 2.24, 1.98), 0.44, DEEP, (0.9, 0.2, 0.5))):
        blade(g, root, tip, w, mat, n=n, bulge=0.03, thick=0.09, sink=0.05)
    for root, tip, w in (((0.52, 2.50, 1.72), (0.56, 1.86, 1.98), 0.42), ((0.54, 2.10, 1.52), (0.58, 1.56, 1.80), 0.36)):
        blade(g, root, tip, w, BEIGE, n=(1, 0, 0.3), bulge=0.0, thick=0.4, sink=0.0)
    return g


def build_lower_leg_back():
    g = cr.Geo()
    x = STIFLE[0]
    leg = sweep([(x + 0.05, 1.94, 1.02), (x + 0.07, 1.70, 1.10), (x + 0.08, 1.38, 1.38), (x + 0.09, 1.08, 1.70),
                 (x + 0.09, 0.84, 1.80), (x + 0.10, 0.58, 1.72), (x + 0.12, 0.36, 1.66)],
                [(0.22, 0.24), (0.32, 0.42), (0.31, 0.42), (0.27, 0.32), (0.25, 0.28), (0.25, 0.28), (0.30, 0.29)], n=8, e=2.2)
    leg.solid(g, BEIGE, cap0=0.05, cap1=0.05)
    cr.ellipsoid(g, STIFLE, (0.24, 0.24, 0.26), BEIGE, u=6, v=4)
    for root, tip, w in (((0.82, 1.92, 1.20), (0.82, 1.18, 1.62), 0.38), ((0.80, 1.86, 1.00), (0.82, 1.32, 1.18), 0.32)):
        blade(g, root, tip, w, FUR, n=(1, 0, 0), bulge=0.02, thick=0.08, sink=0.05)  # slate tongues of the thigh
    paw(g, PAW_B, 0.50)
    return g


def build_all():
    """The left legs are exact mirror images of the right ones."""
    out = {"Torso": build_torso(), "Head": build_head(), "Jaw": build_jaw(), "Tail1": build_tail1(), "Tail2": build_tail2()}
    for part, build in (("UpperLeg_F", build_upper_leg_front), ("UpperLeg_B", build_upper_leg_back),
                        ("LowerLeg_F", build_lower_leg_front), ("LowerLeg_B", build_lower_leg_back)):
        out[part + "R"] = build()
        out[part + "L"] = mirrored(out[part + "R"])
    return {p: out[p] for p in PARTS}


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
    ("Jaw", "Head", "Jaw", JAW),
]
QUAD_JOINTS = ["Root", "Neck", "Tail1", "Tail2", "Shoulder_FL", "Shoulder_FR", "Hip_BL", "Hip_BR", "Knee_FL",
               "Knee_FR", "Knee_BL", "Knee_BR", "Jaw"]  # copy of CreaturePose.QuadJoints, checked in QA
BALL_JOINTS = QUAD_JOINTS[1:]

# Preview poses: Motor6D.Transform XYZ degrees, Roblox axes, SampleQuad-style single-axis values.
POSES = {
    "walk-contact": {"Shoulder_FL": (28, 0, 0), "Shoulder_FR": (-28, 0, 0), "Hip_BL": (-30, 0, 0),
                     "Hip_BR": (30, 0, 0), "Tail1": (0, 14, 0), "Tail2": (0, 6, 0), "Neck": (-3, 0, 0)},
    "walk-passing": {"Knee_FL": (-38, 0, 0), "Knee_BR": (-38, 0, 0)},
    "attack-lunge": {"Shoulder_FL": (34, 0, 0), "Shoulder_FR": (34, 0, 0), "Hip_BL": (-12, 0, 0),
                     "Hip_BR": (-12, 0, 0), "Knee_FL": (-10, 0, 0), "Knee_FR": (-10, 0, 0), "Neck": (-22, 0, 0)},
    "idle": {},
    "jaw-open": {"Jaw": (-30, 0, 0)},
}


# --------------------------------------------------------------------------- scene
def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="wolf.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--spec", default=str(REPO / SPEC_REL))
    p.add_argument("--render", default=None)
    p.add_argument("--report", default=None)
    p.add_argument("--eyes", choices=sorted(EYE_COLOURS), default="blue")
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
        obj.data.shade_flat()  # faceted toy look, this animal only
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
    if name in ("Head", "Neck", "Jaw"):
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
        err.append("mesh object names differ from the 13 expected part names")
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
        "description": "Toy-style timber wolf for Greenvale: faceted low-poly body with big overlapping fur leaves, "
                       "huge neck ruff, heavy brow, scar over the left eye, chunky paws, bushy hanging tail with a "
                       "cream tip; flat shading and flat colours",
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
        "meshTransforms": "all 13 meshes are flat children of 'ROOT | Wolf' with identity transforms; "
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
    cc.PALETTE["Wolf_Eye"] = (EYE_COLOURS[args.eyes], *cc.PALETTE["Wolf_Eye"][1:])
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
