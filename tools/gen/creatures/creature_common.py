"""Small helpers for rigid-part creature generators (Eldoria), Blender's bundled Python only.

Geometry is built in Roblox world studs, rest pose (X right, Y up, Z back, front = -Z) and
converted to Blender metres at the end: Blender (x, y, z) = STUD_M * (-X, Z, Y); the creature faces
Blender -Y. Imports chars_common for material, QA and render helpers; nothing here runs on import.
Deterministic, no randomness.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True  # Blender's Python ignores PYTHONDONTWRITEBYTECODE
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "characters"))
import chars_common as cc  # noqa: E402

P = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox -> Blender axes (proper rotation, P == P^-1)


def to_blender(v):
    return cc.STUD_M * (P @ Vector(v))


def to_roblox(v):
    return (P @ Vector(v)) / cc.STUD_M


# --------------------------------------------------------------------------- geometry
class Geo:
    """Vertex/face soup made of closed islands (Roblox world studs)."""

    def __init__(self):
        self.verts, self.faces, self.mats, self.islands = [], [], [], []

    def add(self, verts, faces, mat):
        base = len(self.verts)
        f0 = len(self.faces)
        self.verts += [Vector(v) for v in verts]
        self.faces += [[base + i for i in f] for f in faces]
        self.mats += [mat] * len(faces)
        self.islands.append((f0, len(self.faces)))


def _se(c, e):
    return math.copysign(abs(c) ** (2.0 / e), c)


def frame(direction):
    """Right-handed frame (columns: side, axis, back) for a tube along direction."""
    d = Vector(direction).normalized()
    x = d.cross(Vector((0, 0, 1)))
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    z = x.cross(d)
    return Matrix((x, d, z)).transposed()


def tube(geo, a, b, prof, mat, segs=10, e=2.0, cap0=None, cap1=None):
    """Closed tapered tube from point a to point b.

    prof: rings (t, rx, rz[, cx, cz]); t 0..1 along a->b; rx is the local side axis (X for a vertical
    tube), rz the depth axis. cap0/cap1: pole distance beyond the first/last ring (studs).
    """
    a, b = Vector(a), Vector(b)
    axis = b - a
    length = axis.length
    f = frame(axis)
    verts, faces, loops = [], [], []
    for r in prof:
        t, rx, rz = r[0], r[1], r[2]
        cx = r[3] if len(r) > 3 else 0.0
        cz = r[4] if len(r) > 4 else 0.0
        base = len(verts)
        for i in range(segs):
            ang = 2 * math.pi * i / segs
            lx = cx + rx * _se(math.cos(ang), e)
            lz = cz + rz * _se(math.sin(ang), e)
            verts.append(a + f @ Vector((lx, t * length, lz)))
        loops.append(list(range(base, base + segs)))
    for p, q in zip(loops, loops[1:]):
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([p[i], p[j], q[j], q[i]])
    first, last = prof[0], prof[-1]
    c0 = 0.3 * min(first[1], first[2]) if cap0 is None else cap0
    c1 = 0.3 * min(last[1], last[2]) if cap1 is None else cap1
    for ring, t, cap, loop, rev in ((first, first[0], c0, loops[0], True), (last, last[0], c1, loops[-1], False)):
        cx = ring[3] if len(ring) > 3 else 0.0
        cz = ring[4] if len(ring) > 4 else 0.0
        sgn = -1 if rev else 1
        pv = len(verts)
        verts.append(a + f @ Vector((cx, t * length + sgn * cap, cz)))
        for i in range(segs):
            j = (i + 1) % segs
            faces.append([loop[j], loop[i], pv] if rev else [loop[i], loop[j], pv])
    geo.add(verts, faces, mat)


def ellipsoid(geo, c, r, mat, rot=None, u=10, v=6, e=2.0):
    """(Super)ellipsoid island, poles on local Y. tris = 2u(v-1). rot: optional 3x3 matrix."""
    verts, faces, loops = [], [], []
    for j in range(1, v):
        phi = -math.pi / 2 + math.pi * j / v
        cy, sy = math.cos(phi), math.sin(phi)
        base = len(verts)
        for i in range(u):
            ang = 2 * math.pi * i / u
            verts.append(Vector((r[0] * cy * _se(math.cos(ang), e), r[1] * sy,
                                 r[2] * cy * _se(math.sin(ang), e))))
        loops.append(list(range(base, base + u)))
    for p, q in zip(loops, loops[1:]):
        for i in range(u):
            k = (i + 1) % u
            faces.append([p[i], p[k], q[k], q[i]])
    for py, loop, rev in ((-r[1], loops[0], True), (r[1], loops[-1], False)):
        pv = len(verts)
        verts.append(Vector((0, py, 0)))
        for i in range(u):
            k = (i + 1) % u
            faces.append([loop[k], loop[i], pv] if rev else [loop[i], loop[k], pv])
    m3 = rot if rot is not None else Matrix.Identity(3)
    geo.add([m3 @ p + Vector(c) for p in verts], faces, mat)


# --------------------------------------------------------------------------- Blender mesh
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


def bbox_studs(obj):
    """(centre, size) of the object's baked vertices in Roblox axes (studs)."""
    vs = [to_roblox(v.co) for v in obj.data.vertices]
    lo = Vector(tuple(min(v[i] for v in vs) for i in range(3)))
    hi = Vector(tuple(max(v[i] for v in vs) for i in range(3)))
    return (lo + hi) / 2, hi - lo, lo, hi


# --------------------------------------------------------------------------- inside tests
class Solid:
    """Point-in-mesh test per closed island (ray parity), Roblox studs. Inside = inside any island."""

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


def ball_outside(solid, centre, radius):
    """(outside, total) sample points of a sphere surface that are not inside the solid."""
    pts = [Vector(centre) + d * radius for d in sphere_points()]
    return sum(1 for p in pts if not solid.inside(p)), len(pts)


# --------------------------------------------------------------------------- posing
def translation(v):
    return Matrix.Translation(Vector(v))


def rot4(deg):
    return Euler(tuple(math.radians(a) for a in deg), "XYZ").to_matrix().to_4x4()


def pose_matrices(joints, pose, root_part):
    """World matrices (Roblox rest-world studs) per part. joints: (name, parent, child, pos)."""
    m = {root_part: Matrix.Identity(4)}
    for name, parent, child, pos in joints:
        if parent not in m:
            continue
        pos = Vector(pos)
        m[child] = m[parent] @ translation(pos) @ rot4(pose.get(name, (0, 0, 0))) @ translation(-pos)
    return m


def blender_matrix(m_roblox):
    rot = P @ m_roblox.to_3x3() @ P
    mat = rot.to_4x4()
    mat.translation = to_blender(m_roblox.translation)
    return mat


def set_visible(names_on):
    for lc in bpy.context.view_layer.layer_collection.children:
        lc.exclude = lc.collection.name not in names_on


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
