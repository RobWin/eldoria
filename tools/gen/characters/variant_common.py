"""Race-agnostic toolkit for character VARIANT portfolios (Eldoria, R15 enemy rigs).

Runs only inside Blender's bundled Python (trusted script helpers, no side effects on import).
Used by tools/gen/characters/orc_variants.py; elves and dwarves can reuse everything here and only
supply their own body modules, style tables, palette and recipes.

Contents
- rig loading from assets/specs/r15-reference-rig.json (measured attachments only),
- geometry soup (Geo) in Roblox part-local studs plus primitives: rings, tubes, boxes, ellipsoids,
  grid solids, surface-following "wraps" (closed per-part shells) and surface strips (scars, straps),
- one fixed fit transform per R15 part (derived from the BASE part, applied unchanged to all variants),
- module library (one Blender mesh per module) and assembly by joint chain with per-part body-type
  scale tables, object-linked material overrides (skin tones, recolours),
- QA: budgets, body-through-shell check, material-slot check, joint-ball wrapper, ground contact,
- preview rendering helpers (rows, head sheet, close-ups, bent poses).

Conventions
- Geometry is authored in Roblox part-local studs (X wide, Y up, Z depth, front = -Z) and converted
  to Blender metres at mesh creation: Blender (x, y, z) = 0.28 * (-X, Z, Y); character faces -Y.
- Module origin: body modules at the part centre; accessory modules at a measured rig attachment.
- Deterministic: no randomness anywhere.
"""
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

STUD_M = cc.STUD_M
REPO = HERE.parents[2]

MAX_BODY_PART_TRIS = 2000
MAX_SHELL_TRIS = 1500
MAX_ACCESSORY_TRIS = 4000
MAX_CHARACTER_TRIS = 30000
MAX_MATERIALS = 6
POKE_TOL = 0.03  # studs: body vertices may sit this far outside a shell's outer surface

PARTS = ["Head", "UpperTorso", "LowerTorso",
         "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
         "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]
CENTRE_PARTS = ("Head", "UpperTorso", "LowerTorso")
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
# Bent test pose (Motor6D Transform, Roblox axes, degrees); same convention as orc_body.BENT_POSE.
BENT_POSE = {
    "LeftShoulder": (60, 0, 0), "LeftElbow": (90, 0, 0),
    "RightShoulder": (0, 0, 60), "RightElbow": (90, 0, 0),
    "LeftHip": (45, 0, 0), "LeftKnee": (-80, 0, 0),
    "RightHip": (45, 0, 0), "RightKnee": (-80, 0, 0),
}


def split_part(part):
    """'LeftUpperArm' -> ('UpperArm', 'L'); 'Head' -> ('Head', None). Left = character's left."""
    if part.startswith("Left"):
        return part[4:], "L"
    if part.startswith("Right"):
        return part[5:], "R"
    return part, None


def full_part(generic, side):
    if generic in CENTRE_PARTS or side is None:
        return generic
    return ("Left" if side == "L" else "Right") + generic


def vmul(a, b):
    return Vector((a[0] * b[0], a[1] * b[1], a[2] * b[2]))


def r4(v, n=4):
    return [round(float(x) + 0.0, n) for x in v]


# --------------------------------------------------------------------------- rig
class Rig:
    """Measured R15 rig (assets/specs/r15-reference-rig.json): part sizes and attachments in studs."""

    def __init__(self, path):
        self.path = Path(path)
        self.data = json.loads(self.path.read_text(encoding="utf-8"))

    def size(self, part):
        return Vector(self.data["parts"][part]["size"])

    def att(self, part, name):
        return Vector(self.data["parts"][part]["attachments"][name][:3])

    def attachments(self, part):
        return self.data["parts"][part]["attachments"]


# --------------------------------------------------------------------------- geometry soup
def signed_volume(verts, faces):
    vol = 0.0
    for f in faces:
        a = verts[f[0]]
        for k in range(1, len(f) - 1):
            vol += a.dot(verts[f[k]].cross(verts[f[k + 1]]))
    return vol / 6.0


class Geo:
    """Vertex/face soup of closed islands in Roblox part-local studs (duck-compatible with orc_body.Geo)."""

    def __init__(self):
        self.verts, self.faces, self.mats, self.islands = [], [], [], []
        self.tags = {}

    @classmethod
    def adopt(cls, other):
        g = cls()
        g.verts = [Vector(v) for v in other.verts]
        g.faces = [list(f) for f in other.faces]
        g.mats = list(other.mats)
        g.islands = list(other.islands)
        g.fix_orientation()
        return g

    def fix_orientation(self):
        """Reverse islands whose signed volume is negative (outward normals = positive volume)."""
        for f0, f1 in self.islands:
            if signed_volume(self.verts, self.faces[f0:f1]) < 0:
                for k in range(f0, f1):
                    self.faces[k] = list(reversed(self.faces[k]))

    def add(self, verts, faces, mat, fix=True):
        verts = [Vector(v) for v in verts]
        faces = [list(f) for f in faces]
        if fix and signed_volume(verts, faces) < 0:
            faces = [list(reversed(f)) for f in faces]
        base, f0 = len(self.verts), len(self.faces)
        self.verts += verts
        self.faces += [[base + i for i in f] for f in faces]
        self.mats += mat if isinstance(mat, list) else [mat] * len(faces)
        self.islands.append((f0, len(self.faces)))

    def mark(self, tag, first_vert):
        self.tags.setdefault(tag, set()).update(range(first_vert, len(self.verts)))

    def merge(self, other):
        base, f0 = len(self.verts), len(self.faces)
        self.verts += [Vector(v) for v in other.verts]
        self.faces += [[base + i for i in f] for f in other.faces]
        self.mats += list(other.mats)
        self.islands += [(a + f0, b + f0) for a, b in other.islands]
        for k, s in other.tags.items():
            self.tags.setdefault(k, set()).update(base + i for i in s)

    def mirrored_x(self):
        g = Geo()
        g.verts = [Vector((-v.x, v.y, v.z)) for v in self.verts]
        g.faces = [list(reversed(f)) for f in self.faces]
        g.mats = list(self.mats)
        g.islands = list(self.islands)
        g.tags = {k: set(s) for k, s in self.tags.items()}
        return g

    def mapped(self, fn):
        g = Geo()
        g.verts = [Vector(fn(v)) for v in self.verts]
        g.faces = [list(f) for f in self.faces]
        g.mats = list(self.mats)
        g.islands = list(self.islands)
        g.tags = {k: set(s) for k, s in self.tags.items()}
        return g

    def bbox(self):
        lo = Vector(tuple(min(v[i] for v in self.verts) for i in range(3)))
        hi = Vector(tuple(max(v[i] for v in self.verts) for i in range(3)))
        return lo, hi

    def tris(self):
        return sum(len(f) - 2 for f in self.faces)

    def material_names(self):
        out = []
        for m in self.mats:
            if m not in out:
                out.append(m)
        return out


class Fit:
    """Fixed per-part fit transform derived from the BASE part: v' = (v - centre) * scale per axis."""

    def __init__(self, base_geo, size):
        lo, hi = base_geo.bbox()
        self.centre = (lo + hi) / 2
        self.scale = Vector(tuple(size[i] / (hi[i] - lo[i]) for i in range(3)))

    def apply(self, geo):
        return geo.mapped(lambda v: vmul(v - self.centre, self.scale))

    def info(self):
        return {"scale": r4(self.scale), "shift": r4(-self.centre)}


# --------------------------------------------------------------------------- primitives
def _se(c, e):
    return math.copysign(abs(c) ** (2.0 / e), c)


def R(y, rx, zf, zb=None, cx=0.0, cz=0.0, e=2.2, rxp=None):
    """Loft ring at height y (copy of orc_body.R)."""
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


def aligned(direction):
    """Rotation taking local +Y to direction."""
    return Vector((0, 1, 0)).rotation_difference(Vector(direction).normalized()).to_matrix()


def euler_m3(rot_deg):
    return Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()


def loft(geo, rings, mat, segs=20, bottom=None, top=None, rot=None, offset=None, e=None):
    """Closed loft through rings (bottom to top) with pole vertices bottom/top (copy of orc_body.loft)."""
    verts, faces, loops = [], [], []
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
    geo.add(_xf(verts, rot, offset), faces, mat)


def ellipsoid(geo, c, r, mat, rot=(0, 0, 0), u=10, v=6, e=2.0):
    """(Super)ellipsoid island (copy of orc_body.ellipsoid). tris = 2u(v-1)."""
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
    geo.add(_xf(verts, euler_m3(rot), c), faces, mat)


def ring_loft(geo, rings, mat, cap0="flat", cap1="flat"):
    """Closed loft through equally sized point rings; caps are pole vertices or 'flat' (centroid)."""
    verts, loops = [], []
    for ring in rings:
        base = len(verts)
        verts += [Vector(p) for p in ring]
        loops.append(list(range(base, base + len(ring))))
    n = len(rings[0])
    faces = []
    for a, b in zip(loops, loops[1:]):
        for i in range(n):
            j = (i + 1) % n
            faces.append([a[i], a[j], b[j], b[i]])
    for cap, loop, rev in ((cap0, loops[0], True), (cap1, loops[-1], False)):
        if isinstance(cap, str):
            pole = sum((verts[i] for i in loop), Vector()) / len(loop)
        else:
            pole = Vector(cap)
        p = len(verts)
        verts.append(pole)
        for i in range(n):
            j = (i + 1) % n
            faces.append([loop[j], loop[i], p] if rev else [loop[i], loop[j], p])
    geo.add(verts, faces, mat)


def spline(ctrl, per=3):
    """Catmull-Rom through control points (Vectors), `per` samples per segment (end points included)."""
    p = [Vector(c) for c in ctrl]
    if len(p) < 3:
        return p
    ext = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for k in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[k - 1], ext[k], ext[k + 1], ext[k + 2]
        for s in range(per):
            t = s / per
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
                              (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(p[-1])
    return out


def lerp_list(a, b, n):
    return [a + (b - a) * (i / (n - 1)) for i in range(n)]


def tube(geo, pts, radii, mat, segs=8, cap0=0.0, cap1=0.0, flat=(1.0, 1.0), up=(0, 1, 0)):
    """Closed tube along a polyline. A radius <= 0 at an end makes that end a pointed apex.

    cap0/cap1 > 0 round the open ends by moving the pole that far along the tangent.
    """
    pts = [Vector(p) for p in pts]
    n = len(pts)
    tang = []
    for k in range(n):
        a, b = pts[max(k - 1, 0)], pts[min(k + 1, n - 1)]
        tang.append((b - a).normalized())
    ref = Vector(up)
    if abs(tang[0].dot(ref)) > 0.95:
        ref = Vector((1, 0, 0))
    nrm = (ref - tang[0] * ref.dot(tang[0])).normalized()
    rings, first, last = [], None, None
    for k in range(n):
        nrm = nrm - tang[k] * nrm.dot(tang[k])
        nrm = nrm.normalized()
        bin_ = tang[k].cross(nrm)
        if radii[k] <= 0:
            continue
        if first is None:
            first = k
        last = k
        ring = []
        for i in range(segs):
            th = 2 * math.pi * i / segs
            ring.append(pts[k] + (nrm * math.cos(th) * flat[0] + bin_ * math.sin(th) * flat[1]) * radii[k])
        rings.append(ring)
    if radii[0] <= 0:
        c0 = pts[0]
    else:
        c0 = "flat" if cap0 == 0 else pts[0] - tang[0] * cap0
    if radii[-1] <= 0:
        c1 = pts[-1]
    else:
        c1 = "flat" if cap1 == 0 else pts[-1] + tang[-1] * cap1
    ring_loft(geo, rings, mat, c0, c1)


def spike(geo, p0, p1, r, mat, segs=6, r1=0.0):
    tube(geo, [Vector(p0), Vector(p1)], [r, r1], mat, segs=segs)


def box(geo, c, size, mat, rot=(0, 0, 0), taper=(1.0, 1.0)):
    """Closed box (12 tris) centred at c; taper scales the +Y face in x,z."""
    sx, sy, sz = size
    rings = []
    for y, tp in ((-sy / 2, (1.0, 1.0)), (sy / 2, taper)):
        ring = [Vector((x * tp[0] * sx / 2, y, z * tp[1] * sz / 2)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        rings.append(ring)
    m3 = euler_m3(rot)
    rings = [[m3 @ p + Vector(c) for p in ring] for ring in rings]
    ring_loft(geo, rings, mat)


def torus(geo, centre, normal, big, small, mat, major=14, minor=6):
    """Closed ring (donut) around `centre` in the plane perpendicular to normal."""
    n = Vector(normal).normalized()
    ref = Vector((0, 1, 0)) if abs(n.y) < 0.9 else Vector((1, 0, 0))
    u = (ref - n * ref.dot(n)).normalized()
    v = n.cross(u)
    rings = []
    for i in range(major):
        ph = 2 * math.pi * i / major
        radial = u * math.cos(ph) + v * math.sin(ph)
        c = Vector(centre) + radial * big
        rings.append([c + (radial * math.cos(2 * math.pi * k / minor) + n * math.sin(2 * math.pi * k / minor)) * small
                      for k in range(minor)])
    verts, faces = [], []
    for ring in rings:
        verts += ring
    for i in range(major):
        i2 = (i + 1) % major
        for k in range(minor):
            k2 = (k + 1) % minor
            faces.append([i * minor + k, i * minor + k2, i2 * minor + k2, i2 * minor + k])
    geo.add(verts, faces, mat)


# --------------------------------------------------------------------------- grid solids and surface wraps
def grid_solid(geo, mat, O, I, periodic=False, keep=None, cap_top=None, cap_bottom=None):
    """Closed thick shell from an outer and an inner grid (rows bottom to top, columns around).

    keep(i, j) removes cells; every boundary edge gets a rim quad between outer and inner surface, so the
    result is always closed. cap_top/cap_bottom: (pole_outer, pole_inner) vertices to close a ring end.
    """
    rows, cols = len(O), len(O[0])
    verts = [Vector(O[i][j]) for i in range(rows) for j in range(cols)]
    n_out = len(verts)
    verts += [Vector(I[i][j]) for i in range(rows) for j in range(cols)]

    def o(i, j):
        return i * cols + (j % cols)

    twin = {k: k + n_out for k in range(n_out)}
    polys = []
    ncell = cols if periodic else cols - 1
    for i in range(rows - 1):
        for j in range(ncell):
            if keep is not None and not keep(i, j):
                continue
            polys.append([o(i, j), o(i, j + 1), o(i + 1, j + 1), o(i + 1, j)])
    for cap, i_row, upward in ((cap_top, rows - 1, True), (cap_bottom, 0, False)):
        if cap is None:
            continue
        po = len(verts)
        verts.append(Vector(cap[0]))
        pi = len(verts)
        verts.append(Vector(cap[1]))
        twin[po] = pi
        cell_row = rows - 2 if upward else 0
        for j in range(ncell):
            if keep is not None and not keep(cell_row, j):
                continue
            if upward:
                polys.append([o(i_row, j), o(i_row, j + 1), po])
            else:
                polys.append([o(i_row, j + 1), o(i_row, j), po])
    faces = [list(p) for p in polys]
    faces += [[twin[v] for v in reversed(p)] for p in polys]
    edges = set()
    for p in polys:
        for k in range(len(p)):
            edges.add((p[k], p[(k + 1) % len(p)]))
    for (u, v) in sorted(edges):
        if (v, u) not in edges:
            faces.append([v, u, twin[u], twin[v]])
    geo.add(verts, faces, mat)


class Surface:
    """Ray queries against a fitted body geometry (BVH over all islands)."""

    def __init__(self, geo, exclude_tag=None, rmax=4.0):
        skip = geo.tags.get(exclude_tag, set()) if exclude_tag else set()
        faces = [tuple(f) for f in geo.faces if not any(i in skip for i in f)]
        self.tree = BVHTree.FromPolygons([tuple(v) for v in geo.verts], faces)
        self.rmax = rmax

    def ray(self, origin, direction):
        loc, nrm, _i, _d = self.tree.ray_cast(Vector(origin), Vector(direction).normalized())
        return (loc, nrm) if loc is not None else None

    def radius(self, y, a_deg, cx=0.0, cz=0.0):
        """Outermost surface distance from the vertical axis (cx, cz) at height y, azimuth a (0 = front -Z, +90 = +X)."""
        a = math.radians(a_deg)
        d = Vector((math.sin(a), 0.0, -math.cos(a)))
        loc, _n, _i, dist = self.tree.ray_cast(Vector((cx, y, cz)) + d * self.rmax, -d)
        return None if loc is None else self.rmax - dist


def pol(y, a_deg, r, cx=0.0, cz=0.0):
    a = math.radians(a_deg)
    return Vector((cx + r * math.sin(a), y, cz - r * math.cos(a)))


def smoothstep(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def wrap(geo, surf, mat, y0, y1, rows=6, arc=(0, 360), cols=24, t=0.06, emb=0.04, cx=0.0, cz=0.0,
         hem=None, top=None, mask=None, cap_top=False, cap_bottom=False, dilate=1, shape=None, t_fn=None,
         rmin=0.06, decay=0.9, cap_lift=0.04, tag_y=None, grow=0.0):
    """Closed shell that follows the body surface: outer r + thickness, inner r - embedding.

    Radii come from rays towards the axis (cx, cz); rows without a hit continue the last radius times decay;
    a 3x3 max filter (dilate) keeps the shell outside local bumps; shape(y, a, r) reshapes afterwards.
    hem(a)/top(a) offset the bottom/top edge per column (ragged hems). Returns the QA region record.
    """
    periodic = abs((arc[1] - arc[0]) - 360) < 1e-6
    ncol = cols if periodic else cols + 1
    angles = [arc[0] + (arc[1] - arc[0]) * j / cols for j in range(ncol)]
    ys = []
    for i in range(rows):
        row = []
        for a in angles:
            b = y0 + (hem(a) if hem else 0.0)
            tp = y1 + (top(a) if top else 0.0)
            row.append(b + (tp - b) * i / (rows - 1))
        ys.append(row)
    rad = [[surf.radius(ys[i][j], angles[j], cx, cz) for j in range(ncol)] for i in range(rows)]
    for j in range(ncol):
        col = [rad[i][j] for i in range(rows)]
        valid = [i for i, v in enumerate(col) if v is not None]
        if not valid:
            others = [v for row in rad for v in row if v is not None]
            fallback = (sum(others) / len(others)) if others else 0.3
            for i in range(rows):
                rad[i][j] = fallback
            continue
        for i in range(valid[0] - 1, -1, -1):
            rad[i][j] = rad[i + 1][j] * decay
        for i in range(valid[-1] + 1, rows):
            rad[i][j] = rad[i - 1][j] * decay
        for i in range(valid[0], valid[-1] + 1):
            if rad[i][j] is None:
                rad[i][j] = rad[i - 1][j]
    if dilate:
        src = [row[:] for row in rad]
        for i in range(rows):
            for j in range(ncol):
                m = src[i][j]
                for di in range(-dilate, dilate + 1):
                    ii = i + di
                    if ii < 0 or ii >= rows:
                        continue
                    for dj in range(-dilate, dilate + 1):
                        jj = j + dj
                        if periodic:
                            jj %= ncol
                        elif jj < 0 or jj >= ncol:
                            continue
                        m = max(m, src[ii][jj])
                rad[i][j] = m
    O, I = [], []
    for i in range(rows):
        orow, irow = [], []
        for j in range(ncol):
            y, a, r = ys[i][j], angles[j], rad[i][j]
            if shape:
                r = shape(y, a, r)
            th = t_fn(y, a) if t_fn else t
            orow.append(pol(y, a, r + th, cx, cz))
            irow.append(pol(y, a, max(r - emb, rmin * 0.5), cx, cz))
        O.append(orow)
        I.append(irow)

    def centre(i, j):
        ya = (ys[i][j] + ys[i + 1][j] + ys[i][(j + 1) % ncol] + ys[i + 1][(j + 1) % ncol]) / 4
        a0 = angles[j]
        a1 = angles[j + 1] if j + 1 < ncol else angles[0] + 360
        return ya, (a0 + a1) / 2

    keep = (lambda i, j: mask(*centre(i, j))) if mask else None

    def pole(row_i, lift):
        ya = sum(ys[row_i][j] for j in range(ncol)) / ncol
        if not periodic:  # partial arc: close towards the centroid of the row, not the far-away vertical axis
            co = sum((O[row_i][j] for j in range(ncol)), Vector((0, 0, 0))) / ncol
            ci = sum((I[row_i][j] for j in range(ncol)), Vector((0, 0, 0))) / ncol
            return (Vector((co.x, ya + lift, co.z)), Vector((ci.x, ya - emb * 0.5, ci.z)))
        return (Vector((cx, ya + lift, cz)), Vector((cx, ya - emb * 0.5, cz)))

    ct = pole(rows - 1, cap_lift) if cap_top else None
    cb = pole(0, -cap_lift) if cap_bottom else None
    grid_solid(geo, mat, O, I, periodic=periodic, keep=keep, cap_top=ct, cap_bottom=cb)
    amp_b = max(abs(hem(a)) for a in angles) if hem else 0.0
    amp_t = max(abs(top(a)) for a in angles) if top else 0.0
    return {"y0": y0 - amp_b, "y1": y1 + amp_t, "arc": [arc[0], arc[1]], "cx": cx, "cz": cz,
            "capTop": bool(cap_top), "capBottom": bool(cap_bottom), "mask": mask}


def interp_path(ctrl, n):
    """n points along a polyline of control tuples (linear, by segment length in tuple space)."""
    segs = []
    total = 0.0
    for a, b in zip(ctrl, ctrl[1:]):
        d = math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))
        segs.append(d)
        total += d
    out = []
    for k in range(n):
        s = total * k / (n - 1)
        acc = 0.0
        for idx, d in enumerate(segs):
            if s <= acc + d + 1e-9 or idx == len(segs) - 1:
                f = 0.0 if d == 0 else min(1.0, max(0.0, (s - acc) / d))
                out.append(tuple(x + (y - x) * f for x, y in zip(ctrl[idx], ctrl[idx + 1])))
                break
            acc += d
    return out


def strip(geo, surf, mat, rays, width=0.2, height=0.05, emb=0.04, widths=None):
    """Raised closed strip following the surface hit by a list of (origin, direction) probe rays."""
    pts = []
    for origin, direction in rays:
        hit = surf.ray(origin, direction)
        if hit:
            pts.append(hit)
    if len(pts) < 2:
        return False
    rings = []
    for k, (p, nrm) in enumerate(pts):
        a, b = pts[max(k - 1, 0)][0], pts[min(k + 1, len(pts) - 1)][0]
        tg = (b - a).normalized()
        side = nrm.cross(tg)
        if side.length < 1e-6:
            continue
        side.normalize()
        w = (widths[k] if widths else width) / 2
        rings.append([p + side * w + nrm * height, p - side * w + nrm * height,
                      p - side * w - nrm * emb, p + side * w - nrm * emb])
    ring_loft(geo, rings, mat)
    return True


def cyl_rays(ctrl, n, cx=0.0, cz=0.0, rmax=4.0):
    """Probe rays from the vertical axis outward along a (y, azimuth) polyline."""
    rays = []
    for y, a in interp_path(ctrl, n):
        d = Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))
        rays.append((Vector((cx, y, cz)) + d * rmax, -d))
    return rays


def down_rays(ctrl, n, y_top=4.0):
    """Probe rays from above straight down along an (x, z) polyline."""
    return [(Vector((x, y_top, z)), Vector((0, -1, 0))) for x, z in interp_path(ctrl, n)]


def front_rays(ctrl, n, z_front=-4.0):
    """Probe rays from the front (-Z) towards +Z along an (x, y) polyline."""
    return [(Vector((x, y, z_front)), Vector((0, 0, 1))) for x, y in interp_path(ctrl, n)]


class ShellCtx:
    """Everything a shell/accessory builder needs: the fitted body of the part and an output Geo."""

    def __init__(self, part, body_geo, size, rig_att, layers_geo=None):
        """layers_geo: the body PLUS the lower layers actually worn (and joint-adjacent parts), in this part's
        local space. Surface probes use it so every garment is sculpted over what lies beneath it; self.body
        stays the bare body (fractional heights, eye positions)."""
        self.part = part
        self.gen, self.side = split_part(part)
        self.body = body_geo
        self.size = size
        probe = layers_geo if layers_geo is not None else body_geo
        self.surf = Surface(probe)
        self.surf_noear = Surface(probe, exclude_tag="ear") if "ear" in probe.tags else self.surf
        self.lo, self.hi = body_geo.bbox()
        self.geo = Geo()
        self.regions = []
        self.att = rig_att  # name -> Vector (studs, part-local)
        # character side to Roblox x sign: character left = -X
        self.outx = {"L": -1.0, "R": 1.0, None: 0.0}[self.side]

    def y(self, f):
        return self.lo.y + f * (self.hi.y - self.lo.y)

    def wrap(self, mat, y0, y1, check=True, **kw):
        reg = wrap(self.geo, self.surf, mat, y0, y1, **kw)
        if check:
            self.regions.append(reg)
        return reg

    def wrap_noear(self, mat, y0, y1, check=True, **kw):
        reg = wrap(self.geo, self.surf_noear, mat, y0, y1, **kw)
        if check:
            self.regions.append(reg)
        return reg

    def strip(self, mat, rays, **kw):
        return strip(self.geo, self.surf, mat, rays, **kw)


# --------------------------------------------------------------------------- blender conversion
P_ROB = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox -> Blender axes (proper rotation, == own inverse)


def to_blender(v):
    return STUD_M * (P_ROB @ Vector(v))


def bl_matrix(cf):
    m = (P_ROB @ cf.to_3x3() @ P_ROB).to_4x4()
    m.translation = to_blender(cf.translation)
    return m


def bl_diag(scale):
    return Matrix.Diagonal((scale[0], scale[2], scale[1], 1.0))


def make_mesh(name, geo, origin=(0, 0, 0), sharp_deg=60):
    """Blender mesh from a Geo (part-local studs). Vertices are shifted by -origin so the mesh origin is the attachment."""
    org = Vector(origin)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(to_blender(v - org)) for v in geo.verts], [], geo.faces)
    names = geo.material_names()
    for mname in names:
        me.materials.append(cc.material(mname))
    for poly, mname in zip(me.polygons, geo.mats):
        poly.material_index = names.index(mname)
    me.validate()
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(sharp_deg))
    cc.palette_uvs(me)
    return me


# --------------------------------------------------------------------------- modules and library
class Module:
    def __init__(self, mid, kind, part, slot, style, geo, attach=None, attach_pos=None, regions=None,
                 base_style=None, notes=None):
        self.id = mid
        self.kind = kind  # body | shell | accessory
        self.part = part
        self.slot = slot
        self.style = style
        self.geo = geo
        self.attach = attach
        self.attach_pos = Vector(attach_pos) if attach_pos is not None else Vector((0, 0, 0))
        self.regions = regions or []
        self.base_style = base_style
        self.notes = notes or {}
        self.mesh = None
        self.qa = None

    def bbox(self):
        lo, hi = self.geo.bbox()
        lo, hi = lo - self.attach_pos, hi - self.attach_pos
        return {"sizeStuds": r4(hi - lo), "centreOffsetStuds": r4((hi + lo) / 2),
                "centreInPartStuds": r4((self.geo.bbox()[0] + self.geo.bbox()[1]) / 2)}


# --------------------------------------------------------------------------- body types and assembly
def chain_cframes(rig, scales, pose=None):
    """Part CFrames (Roblox world): child = parent * T(S_p * attP) * Rot * T(-S_c * attC)."""
    cf = {"LowerTorso": Matrix.Identity(4)}
    for joint, p0, p1, a in JOINTS:
        rot = Euler(tuple(math.radians(v) for v in (pose or {}).get(joint, (0, 0, 0))), "XYZ").to_matrix().to_4x4()
        cf[p1] = (cf[p0] @ Matrix.Translation(vmul(scales[p0], rig.att(p0, a))) @ rot @
                  Matrix.Translation(-vmul(scales[p1], rig.att(p1, a))))
    return cf


def scales_for(body_type, table):
    """Per R15 part (x, y, z) scale from a generic-group table."""
    out = {}
    for part in PARTS:
        gen, _ = split_part(part)
        out[part] = Vector(table[body_type].get(gen, (1.0, 1.0, 1.0)))
    return out


def ground_lift(cf, scales, modules):
    low = 1e9
    for m in modules:
        mat = cf[m.part]
        s = scales[m.part]
        for v in m.geo.verts:
            y = (mat @ vmul(s, v)).y
            if y < low:
                low = y
    return -low


def apply_overrides(obj, mapping):
    """Object-linked material overrides (skin tones, recolours): the mesh data stays shared."""
    for slot in obj.material_slots:
        base = slot.material.name if slot.material else None
        if base in mapping:
            slot.link = "OBJECT"
            slot.material = cc.material(mapping[base])


def effective_material_names(obj):
    return [s.material.name if s.material else None for s in obj.material_slots]


class Instance:
    """One assembled variant (or posed copy): objects per module plus placement data."""

    def __init__(self, vid, collection):
        self.id = vid
        self.collection = collection
        self.objs = []  # (obj, module)
        self.cf = {}
        self.scales = {}
        self.origin = Vector((0, 0, 0))
        self.lift = 0.0

    def head_world_bl(self):
        return self.origin + bl_matrix(self.cf["Head"]).translation


def instantiate(vid, modules, rig, scales, origin_bl, parent_collection, prefix="VARIANT", pose=None,
                overrides=None, base_lift=None):
    """Create one object per module sharing the module mesh, placed by the joint chain with body-type scales."""
    cf = chain_cframes(rig, scales, pose)
    lift = ground_lift(cf, scales, modules) if base_lift is None else base_lift
    lift_m = Matrix.Translation((0, lift, 0))
    cf = {p: lift_m @ m for p, m in cf.items()}
    col = bpy.data.collections.new(f"{prefix} | {vid}")
    parent_collection.children.link(col)
    inst = Instance(vid, col)
    inst.cf, inst.scales, inst.origin, inst.lift = cf, scales, Vector(origin_bl), lift
    org = Matrix.Translation(Vector(origin_bl))
    for m in modules:
        obj = bpy.data.objects.new(f"{prefix} | {vid} | {m.part} | {m.slot}", m.mesh)
        s = scales[m.part]
        att_bl = to_blender(m.attach_pos)
        mat = (org @ bl_matrix(cf[m.part]) @ Matrix.Translation(vmul((s[0], s[2], s[1]), att_bl)) @ bl_diag(s))
        obj.matrix_world = mat
        col.objects.link(obj)
        if overrides:
            apply_overrides(obj, overrides)
        obj["eldoria_module"] = m.id
        obj["eldoria_part"] = m.part
        obj["eldoria_slot"] = m.slot
        inst.objs.append((obj, m))
    return inst


# --------------------------------------------------------------------------- QA helpers
def poke_check(body_geo, shell_geo, regions, scale, tol=POKE_TOL, skip_tags=("ear",)):
    """Body-through-shell check in the body-type scaled space.

    For every body vertex inside a shell region (height margin 0.1, arc margin 4 deg, region mask honoured)
    a ray from the vertex minus tol along the radial direction must hit the shell; no hit means the vertex
    pokes through the outer surface by more than tol. Returns (checked, failures, worst depth in studs).
    """
    if not regions:
        return 0, 0, 0.0
    s = Vector(scale)
    sv = [vmul(s, v) for v in shell_geo.verts]
    tree = BVHTree.FromPolygons([tuple(v) for v in sv], [tuple(f) for f in shell_geo.faces])
    skip = set()
    for tg in skip_tags:
        skip |= body_geo.tags.get(tg, set())
    checked = fails = 0
    worst = 0.0
    for idx, v in enumerate(body_geo.verts):
        if idx in skip:
            continue
        for reg in regions:
            cx, cz = reg["cx"], reg["cz"]
            dx, dz = v.x - cx, v.z - cz
            if math.hypot(dx, dz) < 0.12:
                continue
            m = 0.1
            lo_y = reg["y0"] + (0.0 if reg["capBottom"] else m)
            hi_y = reg["y1"] - (0.0 if reg["capTop"] else m)
            if v.y < lo_y or v.y > hi_y:
                continue
            a = math.degrees(math.atan2(dx, -dz))
            a0, a1 = reg["arc"]
            if a1 - a0 < 360:
                aa = a
                while aa < a0 - 4:
                    aa += 360
                while aa > a0 + 360 - 4:
                    aa -= 360
                if aa < a0 + 4 or aa > a1 - 4:
                    continue
            else:
                aa = a
            if reg["mask"] is not None:  # exempt openings and a cell-width border around them
                if not all(reg["mask"](v.y + dy, a + da) for dy in (-0.07, 0.0, 0.07) for da in (-8, 0, 8)):
                    continue
            d = Vector((dx, 0.0, dz))
            d = vmul(s, d).normalized()
            p = vmul(s, v) - d * tol
            checked += 1
            loc, _n, _i, _dist = tree.ray_cast(p, d)
            if loc is None:
                fails += 1
                out = vmul(s, v) + d * 3.0
                loc2, _n2, _i2, _d2 = tree.ray_cast(out, -d)
                if loc2 is not None:
                    worst = max(worst, (vmul(s, v) - loc2).dot(d))
    return checked, fails, worst


def check_object_materials(obj, max_materials=MAX_MATERIALS):
    errs = []
    names = effective_material_names(obj)
    if len(names) > max_materials:
        errs.append(f"{len(names)} material slots > {max_materials}")
    if any(n is None for n in names):
        errs.append("empty material slot")
    return errs


# --------------------------------------------------------------------------- rendering
def _world(color=(0.34, 0.36, 0.39)):
    world = bpy.data.worlds.get("Preview world") or bpy.data.worlds.new("Preview world")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (*color, 1.0)
    bg.inputs[1].default_value = 1.0


def render_ortho(path, lo, hi, direction, resolution=(1200, 900), samples=24, threads=4, margin=1.08,
                 pad_xy=None):
    """Orthographic render of the bounds lo..hi (Blender metres) seen from direction (camera side)."""
    scene = cc.setup_render(threads=threads, resolution=resolution[0], samples=samples)
    scene.render.resolution_x, scene.render.resolution_y = resolution
    _world()
    d = Vector(direction).normalized()
    cam = bpy.data.objects.get("QA camera")
    if cam is None:
        cam = bpy.data.objects.new("QA camera", bpy.data.cameras.new("QA camera"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = "ORTHO"
    centre = (lo + hi) / 2
    fwd = -d
    right = fwd.cross(Vector((0, 0, 1))).normalized()
    upv = right.cross(fwd).normalized()
    corners = [Vector((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
    rs = [(c - centre).dot(right) for c in corners]
    us = [(c - centre).dot(upv) for c in corners]
    w, h = max(rs) - min(rs), max(us) - min(us)
    cshift = right * (max(rs) + min(rs)) / 2 + upv * (max(us) + min(us)) / 2
    aspect = resolution[0] / resolution[1]
    cam.data.ortho_scale = max(w, h * aspect) * margin
    target = centre + cshift
    size = (hi - lo).length
    cam.location = target + d * (size * 3 + 2)
    cam.data.clip_end = size * 10 + 10
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    cc._light("Key", "SUN", 3.2, target + (-right * 2.0 + upv * 3.0 + d * 3.0), target)
    cc._light("Fill", "AREA", 120.0, target + (right * 3.0 + upv * 0.5 + d * 2.5), target, size=2.0)
    cc._light("Rim", "AREA", 160.0, target + (-d * 3.5 + upv * 2.5 + right * 1.5), target, size=2.0)
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    scene.render.filepath = "//"
    return Path(path)


def set_render_visible(objects):
    keep = set(objects)
    for o in bpy.data.objects:
        if o.type in {"MESH", "FONT"}:
            o.hide_render = o not in keep


def objs_bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        a, b = cc.bounds(o)
        for i in range(3):
            lo[i], hi[i] = min(lo[i], a[i]), max(hi[i], b[i])
    return lo, hi


def make_label(text, loc, size=0.13, facing="front", name="LABEL"):
    """Upright emissive text; facing 'front' reads from -Y, 'back' from +Y."""
    curve = bpy.data.curves.new(name, "FONT")
    curve.body = text
    curve.size = size
    curve.align_x = "CENTER"
    curve.align_y = "TOP"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    obj.rotation_euler = (math.radians(90), 0, 0 if facing == "front" else math.radians(180))
    obj.location = loc
    mat = bpy.data.materials.get("LabelWhite")
    if mat is None:
        mat = bpy.data.materials.new("LabelWhite")
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Emission Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Emission Strength"].default_value = 2.0
    curve.materials.append(mat)
    return obj


def make_plinth(loc, radius=0.46, name="PLINTH"):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=radius, radius2=radius * 0.96, depth=0.03)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    mat = bpy.data.materials.get("PlinthGrey")
    if mat is None:
        mat = bpy.data.materials.new("PlinthGrey")
        mat.use_nodes = True
        mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.12, 0.13, 1)
        mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9
    me.materials.append(mat)
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = (loc[0], loc[1], loc[2] - 0.015)
    return obj


def write_json(path, data):
    cc.write_json(path, data)
