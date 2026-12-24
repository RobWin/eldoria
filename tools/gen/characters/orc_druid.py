"""Orc DRUID caster character (Eldoria): the shared hero orc body + druid garments, hold/cast poses, own QA.

Run with Blender's bundled Python (trusted script, writes files):

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/orc_druid.py -- [--out assets/source/eldoria-characters-orc-druid-v1.blend] \
    [--force] [--report-only] [--render assets/previews/characters-orc-druid-v1] [--no-render] [--quick] [--threads N]

The hero files (hero_body.py, heroes.py, hands.py) are imported as a library and NOT modified: the body is
hero_body.PROPORTIONS["orc"], hands come from hands.build_race (right hand "grip" holds the staff, left hand "open"),
install_hero_rig runs after the hands. Garments are druid-only styles registered here (antlers, beard braids, face paint,
fur + leaf mantle, shoulder caps, spiral wraps, hide robe, belt). QA is druid-specific (the hero QA needs hero_pauldron and
rejects unused CROSS_OK rows): module/layer QA of the kit, cross-part shell and skin overlaps in standing, bent, hold and
cast poses, shoulder-zone skin visibility, joint balls, hand and staff checks. Every finding not listed in the tables below
FAILS the build (non-zero exit); listed ones carry a measured cap and a reason. Deterministic; refuses to overwrite.
The staff (tools/gen/build_staff_orc_druid.py) is built into the scene and placed from the grip frame of the right hand.
"""
import argparse
import hashlib
import json
import math
import re
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
import chars_common as cc  # noqa: E402
import hands  # noqa: E402
import hero_body as hbd  # noqa: E402
import heroes  # noqa: E402
import orc_body as ob  # noqa: E402
import orc_variants as ov  # noqa: E402
import variant_common as vc  # noqa: E402
import variant_qa as vc_qa  # noqa: E402
from variant_common import ellipsoid, spike, spline, tube  # noqa: E402
import build_staff_orc_druid as bst  # noqa: E402
import druid_render as dr  # noqa: E402
import druid_blend  # noqa: E402

REPO = vc.REPO
KIT_ID = "characters-orc-druid-v1"
SOURCE_REL = "assets/source/eldoria-characters-orc-druid-v1.blend"
PREVIEW_REL = "assets/previews/characters-orc-druid-v1"
M = ov.M
vc.MAX_BODY_PART_TRIS, vc.MAX_SHELL_TRIS, vc.MAX_CHARACTER_TRIS = 2000, 1500, 30000
SKIN_TONE = "grey_green"

for _n, _v in {"Paint_Ochre": ((196, 142, 48), 0.0, 0.8), "Paint_Teal": ((40, 138, 130), 0.0, 0.8),
               "Leaf_Moss": ((96, 140, 58), 0.0, 0.75), "Leaf_Dark": ((52, 92, 44), 0.0, 0.75),
               "Leaf_Olive": ((126, 140, 62), 0.0, 0.75), "Moss": ((88, 120, 54), 0.0, 0.95),
               "Antler": ((186, 168, 128), 0.0, 0.7), "Hair_MossGrey": ((172, 178, 150), 0.0, 0.8),
               "Hide": ((120, 88, 58), 0.0, 0.85), "HideDark": ((74, 54, 40), 0.0, 0.85),
               "Wrap": ((150, 122, 78), 0.0, 0.85),
               "Fur_Umber": ((88, 58, 38), 0.0, 0.95), "Fur_Tip": ((184, 142, 88), 0.0, 0.95),
               "Scar": ((84, 47, 38), 0.0, 0.85)}.items():
    cc.PALETTE[f"OrcV_{_n}"] = _v
ov.SLOT_RANK["wrap"] = 1.5
SCAR_CHOICES = ("none", "cheek", "claw", "temple")
DEFAULT_SCAR = "claw"  # three tapered claw grooves on the side of the face


# --------------------------------------------------------------------------- helpers
def leaf(geo, p, d, length, width, mat, thick=0.035, curl=0.2):
    """Closed pointed leaf (3 rings x 4, 24 triangles) from p along d, bending towards its upper face."""
    f = Vector(d).normalized()
    ref = Vector((0, 1, 0)) if abs(f.y) < 0.8 else Vector((0, 0, 1))
    s = f.cross(ref).normalized()
    n = s.cross(f).normalized()
    rings = []
    for t, w in ((0.20, 0.65), (0.50, 1.0), (0.78, 0.68)):
        c = Vector(p) + f * (t * length) + n * (curl * length * t * t)
        rings.append([c + s * width * w, c + n * thick * w, c - s * width * w, c - n * thick * w * 0.6])
    vc.ring_loft(geo, rings, mat, cap0=Vector(p), cap1=Vector(p) + f * length + n * curl * length)


def radial(a):
    return Vector((math.sin(math.radians(a)), 0.0, -math.cos(math.radians(a))))


def curved_wrap(c, mat, y0, y1, hem=None, top=None, **kw):
    reg = c.wrap(mat, y0, y1, hem=hem, top=top, **kw)
    reg["mask"] = lambda y, a: (y0 + (hem(a) if hem else 0.0)) <= y <= (y1 + (top(a) if top else 0.0))
    return reg


def spiral(turns, amp, y0, y1):
    return lambda y, a, r: r + amp * max(0.0, math.sin(2 * math.pi * (turns * (y - y0) / (y1 - y0) + a / 360.0)))


SEATED = {}  # (style, body part) -> [(kind, name, first vertex, end vertex, root vertices)], filled by the builders, read by druid_seat_qa
SEAT_EXPECTED = {("druid_wraps", "LeftLowerArm"): 7, ("druid_wraps", "RightLowerArm"): 7, ("druid_wraps", "LeftLowerLeg"): 7,
                 ("druid_wraps", "RightLowerLeg"): 7, ("druid_mantle", "UpperTorso"): 26}
SEAT_DEPTHS = (0.005, 0.015, 0.025, 0.035, 0.045, 0.055)  # studs the leaf root is sunk into its surface: the smallest one that really cuts in is used


def seated_leaf(c, style, kind, name, tree, y, a, r, d, length, width, mat, **kw):
    """Leaf blade or cloth tab whose root half cuts into the surface `tree`; no surface or no contact stops the build, never a silent skip."""
    if r is None:
        raise RuntimeError(f"{style} {c.part}: no surface for {kind} {name} at y {y}, azimuth {a:.0f}")
    for depth in SEAT_DEPTHS:
        p, probe = vc.pol(y, a, r - depth), vc.Geo()
        leaf(probe, p, d, length, width, mat, **kw)
        f = Vector(d).normalized()
        root = [i for i, v in enumerate(probe.verts) if (v - p).dot(f) <= 0.55 * length]
        faces = [tuple(q) for q in probe.faces if all(i in root for i in q)]
        if BVHTree.FromPolygons([tuple(v) for v in probe.verts], faces).overlap(tree):
            start = len(c.geo.verts)
            leaf(c.geo, p, d, length, width, mat, **kw)
            SEATED.setdefault((style, c.part), []).append((kind, name, start, len(c.geo.verts), [start + i for i in root]))
            return
    raise RuntimeError(f"{style} {c.part}: {kind} {name} does not reach its surface")


# --------------------------------------------------------------------------- head
def moss_tuft(geo, p, seed, size=1.0):
    """Irregular moss clump: three flattened lumps of different size and a fan of three leaves."""
    leaves = [M("Leaf_Moss"), M("Leaf_Olive"), M("Leaf_Dark")]
    for i in range(2):
        a = seed * 1.7 + i * 2.1
        off = Vector((math.cos(a) * 0.07, 0.012 * i, math.sin(a) * 0.07)) * size
        r = (0.055 + 0.022 * ((seed + i) % 3)) * size
        ellipsoid(geo, tuple(Vector(p) + off), (r * 1.3, r * 0.65, r * 1.1), M("Moss"), u=6, v=3)
    for i in range(3):
        a = seed * 0.9 + i * 2.2
        d = Vector((math.cos(a) * 0.6, 0.55 + 0.15 * ((seed + i) % 3), math.sin(a) * 0.6))
        leaf(geo, p, d, (0.20 + 0.05 * i) * size, 0.055 * size, leaves[(seed + i) % 3], curl=0.25)


def druid_antlers(c):
    """Rope band that hugs the skull (low at the brow, high at the back); the antlers grow out of burrs on the band."""
    A, D = M("Antler"), M("LeatherDark")
    c.wrap_noear(D, 0.20, 0.40, rows=4, cols=18, t=0.07, emb=0.12, dilate=0, hem=lambda a: -0.05 * math.cos(math.radians(a)),
                 top=lambda a: -0.05 * math.cos(math.radians(a)),
                 t_fn=lambda y, a: 0.030 + 0.024 * abs(math.sin(math.radians(a) * 7.0)))
    for s in (1, -1):
        h = c.surf_noear.ray((0.30 * s, 4.0, 0.10), (0, -1, 0))
        root = h[0] if h else Vector((0.30 * s, 0.42, 0.10))
        beam = [(root.x * s, root.y - 0.02, root.z), (0.40, 0.78, 0.16), (0.56, 1.10, 0.10), (0.62, 1.45, -0.06), (0.50, 1.75, -0.22)]
        pts = spline([Vector((x * s, y, z)) for x, y, z in beam], per=3)
        n = len(pts)
        tube(c.geo, pts, [0.100 - 0.075 * (k / (n - 1)) ** 0.8 if k < n - 1 else 0.0 for k in range(n)], A, segs=6)
        ellipsoid(c.geo, (root.x, root.y + 0.01, root.z), (0.15, 0.09, 0.15), A, u=8, v=5)  # burr grows out of the band
        for base, tip, r in (((0.41, 0.82, 0.16), [(0.44, 1.04, -0.12), (0.40, 1.30, -0.36)], 0.050),
                             ((0.57, 1.15, 0.10), [(0.70, 1.40, 0.10), (0.84, 1.66, 0.04)], 0.045),
                             ((0.62, 1.45, -0.06), [(0.70, 1.68, -0.18), (0.78, 1.92, -0.20)], 0.038)):
            tp = spline([Vector((base[0] * s, base[1], base[2]))] + [Vector((x * s, y, z)) for x, y, z in tip], per=2)
            m = len(tp)
            tube(c.geo, tp, [r * (1 - k / (m - 1)) if k < m - 1 else 0.0 for k in range(m)], A, segs=6)
        moss_tuft(c.geo, root + Vector((0.0, 0.04, 0.0)), 3 + s, 1.25)  # moss collar around the antler root
        moss_tuft(c.geo, pts[10], 8 + s, 0.8)


BEARD_LOCKS_FRONT = (0.0, 0.12, -0.12, 0.235, -0.235, 0.335, -0.335)  # root x on the chin and jaw front
BEARD_LOCKS_UNDER = (0.0, 0.13, -0.13, 0.26, -0.26)  # root x of the shorter row on the underside of the jaw
# name, root x, length, sway, axis points (y, z) below the chin: over the collar, over the leaf row, end; they follow the surfaces listed at CHEST_FRONT
BEARD_BRAIDS = (("minusX", -0.30, 0.88, -0.15, ((-0.88, -0.750), (-1.10, -0.795), -0.800)),
                ("middle", 0.02, 1.08, 0.03, ((-0.90, -0.715), (-1.18, -0.774), -0.700)),
                ("plusX", 0.30, 0.74, 0.15, ((-0.87, -0.758), (-1.02, -0.778), -0.800)))
BEARD_EXPECTED = {"lock": 12, "braid": 3, "bead": 6, "tassel": 9}  # what must really be built; a miss or a skip fails the build
BEARD_ROOT_EMBED = 0.05  # studs the root ring centre lies inside the jaw skin
BEARD_UNDER_Z = -0.35  # depth of the under row: behind the front locks, in front of the neck
BEARD_PARTS = []  # filled by druid_beard: (kind, name, first vertex, end vertex, vertices of the root section), read by druid_beard_qa
# Front of the chest skin (z) by head-local height y, standing pose, measured 2026-12-24. The clothes over it, measured again after the collar and
# leaf front was flattened, near the braids (head-local, before the head scale 1.04): fur collar z -0.63 to -0.68 (y -0.88 to -1.12), leaf row
# z -0.65 to -0.70 (y -1.06 to -1.29), tunic z -0.58 to -0.64 below. The beads (radius 0.082) need the most room; druid_braid_gap_qa checks the result.
CHEST_FRONT = ((-0.50, -0.26), (-0.60, -0.35), (-0.70, -0.44), (-0.80, -0.50), (-0.90, -0.54), (-1.00, -0.55))


def chest_front(y):
    pts = CHEST_FRONT
    if y >= pts[0][0]:
        return pts[0][1]
    for (y0, z0), (y1, z1) in zip(pts, pts[1:]):
        if y >= y1:
            return z0 + (z1 - z0) * (y - y0) / (y1 - y0)
    return pts[-1][1]


def beard_root(c, name, x, y=None, z=None):
    """Skin point of the jaw front at (x, y) or of the jaw underside at (x, z); a miss is an error, never a silently missing strand."""
    h = ov.front_hit(c, x, y) if z is None else c.surf.ray((x, -4.0, z), (0, 1, 0))
    if not h:
        raise RuntimeError(f"druid_beard: no head surface for the root of {name} at x {x}, y {y}, z {z}")
    return h[0]


def druid_beard(c):
    """Tapered locks that grow out of the chin and jaw (root ring inside the skin) and hang close to the chest, and three braids with
    bone beads that lie on the fur collar, the leaf row and the tunic; mouth, tusks and eyes stay free."""
    H, B = M("Hair_MossGrey"), M("Bone")
    BEARD_PARTS.clear()

    def part(kind, name, start, root_verts):
        BEARD_PARTS.append((kind, name, start, len(c.geo.verts), root_verts))

    def lock(name, skin, inward, ln, r, k, forward):
        x, y = skin.x, skin.y
        pts = [skin + Vector(inward) * BEARD_ROOT_EMBED]
        for t, fx in ((0.35, 0.10), (0.70, 0.20), (1.0, 0.28)):
            yy = y - ln * t
            rr = r * (1 - t ** 1.5)
            z = min(skin.z - forward, chest_front(yy) - rr - 0.035)  # no further forward than the chest needs
            pts.append(Vector((x * (1 + fx), yy, min(z, pts[-1].z - 0.01))))
        pts = spline(pts, per=2)
        n = len(pts)
        start = len(c.geo.verts)
        tube(c.geo, pts, [r * (1 - (j / (n - 1)) ** 1.5) * (1 + 0.10 * math.sin(j * 2.0 + k)) if j < n - 1 else 0.0 for j in range(n)], H, segs=5)
        part("lock", name, start, 10)

    for k, x in enumerate(BEARD_LOCKS_FRONT):
        w = abs(x) / 0.6
        lock(f"front{k}", beard_root(c, f"front{k}", x, y=-0.40 + 0.04 * w), (0, 0, 1), 0.24 + 0.20 * (1 - w ** 1.6) + 0.03 * math.sin(k * 2.3), 0.098, k, 0.05)
    for k, x in enumerate(BEARD_LOCKS_UNDER):
        lock(f"under{k}", beard_root(c, f"under{k}", x, z=BEARD_UNDER_Z), (0, 1, 0), 0.24 + 0.10 * (1 - abs(x) / 0.6) + 0.03 * math.sin(k * 1.9), 0.090, k, 0.0)
    for name, x, length, sway, ((y2, z2), (y3, z3), z_end) in BEARD_BRAIDS:
        y = -0.41
        skin = beard_root(c, name, x, y=y)
        end = y - length
        ctrl = [skin + Vector((0, 0, BEARD_ROOT_EMBED)), Vector((x + sway * 0.25, -0.62, -0.585)), Vector((x + sway * 0.55, y2, z2)),
                Vector((x + sway * 0.8, y3, z3)), Vector((x + sway, end, z_end))]
        pts = spline(ctrl, per=3)
        n = len(pts)
        radii = [0.066 * (1 - 0.40 * (j / (n - 1)) ** 1.2) * (1 + 0.05 * math.sin(j * 1.3)) for j in range(n)]
        start = len(c.geo.verts)
        plait(c.geo, pts, radii, H, twist=42.0, phase=x * 300.0)
        part("braid", name, start, 12)
        for i, by in enumerate((end + 0.28, end + 0.05)):  # carved bone beads threaded on the braid, 0.23 studs apart in height
            j = next(j for j in range(1, n) if pts[j].y <= by)
            start = len(c.geo.verts)
            bead(c.geo, pts[j - 1].lerp(pts[j], (pts[j - 1].y - by) / (pts[j - 1].y - pts[j].y)), B)
            part("bead", f"{name}.{i}", start, 0)
        for d in (-1, 0, 1):  # frayed hair tassel at the end of the braid
            e = pts[-1]
            start = len(c.geo.verts)
            spike(c.geo, e + Vector((0, 0.05, 0)), e + Vector((d * 0.05, -0.20 - 0.03 * d * d, -0.02 * d)), 0.035, H, segs=3)
            part("tassel", f"{name}.{d + 1}", start, 0)


def plait(geo, pts, radii, mat, twist=40.0, phase=0.0, lobe=0.42):
    """Twisted three-lobed rope (six points per ring, alternate radius, ring turned by `twist` degrees per step): reads as a plait."""
    n = len(pts)
    rings = []
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, n - 1)] - pts[max(k - 1, 0)]).normalized()
        sv = (Vector((1, 0, 0)) - t * t.x).normalized()
        nv = t.cross(sv)
        ph = math.radians(phase + twist * k)
        rings.append([p + (sv * math.cos(ph + math.pi * i / 3) + nv * math.sin(ph + math.pi * i / 3)) * radii[k] * (1.0 if i % 2 == 0 else 1.0 - lobe)
                      for i in range(6)])
    tail = (pts[-1] - pts[-2]).normalized()
    vc.ring_loft(geo, rings, mat, cap0="flat", cap1=pts[-1] + tail * radii[-1] * 1.2)


def bead(geo, p, mat):
    """Rounded bone bead: a fat barrel-shaped superellipsoid, threaded on the braid."""
    ellipsoid(geo, tuple(p), (0.082, 0.068, 0.082), mat, u=7, v=4, e=2.3)


def druid_paint(c):
    T, O = M("Paint_Teal"), M("Paint_Ochre")
    for x in (-0.16, 0.0, 0.16):  # forehead dabs
        h = ov.front_hit(c, x, 0.40)
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.065, 0.12, 0.05), T, u=8, v=4)
    for s in (1, -1):  # ochre cheek bars, teal chin dabs
        h = ov.front_hit(c, 0.34 * s, -0.14)
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.15, 0.045, 0.05), O, u=8, v=4)
        h = ov.front_hit(c, 0.18 * s, -0.34)
        if h:
            ellipsoid(c.geo, tuple(h[0]), (0.05, 0.10, 0.05), T, u=8, v=4)


# --------------------------------------------------------------------------- battle scar: V grooves cut into the head skin
# Lines are fitted Head studs (y0, azimuth0, y1, azimuth1), azimuth 0 = front, negative = the character's left (-X, Roblox).
# stations = cross sections (left lip, floor, right lip) between the two pointed ends; mouth = widest opening; depth = deepest floor.
SCARS = {
    "cheek": [dict(line=(0.13, -76.0, -0.09, -54.0), stations=5, mouth=0.052, depth=0.032)],
    "claw": [dict(line=(0.13, -64.0, -0.08, -56.0), stations=3, mouth=0.046, depth=0.030),
             dict(line=(0.15, -75.0, -0.11, -66.0), stations=4, mouth=0.050, depth=0.033),
             dict(line=(0.12, -86.0, -0.07, -78.0), stations=3, mouth=0.044, depth=0.028)],
    "temple": [dict(line=(0.16, -62.0, -0.07, -80.0), stations=5, mouth=0.050, depth=0.032)],
}
SCAR_DEPTH_RANGE = (0.02, 0.035)
SCAR_MIN_RIDGE = 0.025  # untouched skin between neighbouring groove mouths, studs
HEAD_SEGS, HEAD_RINGS = 20, 9  # skull loft of orc_variants.head(): island 0, vertex = ring * segs + i, quad = ring * segs + i
SCAR_CUT = {}  # filled by the cut: pristine skull, grooves, new vertices (used by the shading pass and the QA)


class SkullGrid:
    """Bilinear parametrisation (column, ring) of the skull loft in fitted studs: every quad edge is a straight grid line."""

    def __init__(self, verts):
        self.v = verts
        n = [Vector((0, 0, 0)) for _ in verts]
        for r in range(HEAD_RINGS - 1):  # area-weighted vertex normals of the quads (the cuts stay away from the poles)
            for c in range(HEAD_SEGS):
                q = self.corners(c, r)
                fn = (verts[q[2]] - verts[q[0]]).cross(verts[q[3]] - verts[q[1]])
                mid = sum((verts[i] for i in q), Vector((0, 0, 0)))
                for i in q:
                    n[i] += fn if fn.x * mid.x + fn.z * mid.z > 0 else -fn
        self.n = [x.normalized() for x in n]

    def corners(self, col, ring):
        a = lambda r, i: r * HEAD_SEGS + i % HEAD_SEGS
        return a(ring, col), a(ring, col + 1), a(ring + 1, col + 1), a(ring + 1, col)

    def weights(self, gu, gv):
        col, ring = int(math.floor(gu + 1e-9)), min(int(math.floor(gv + 1e-9)), HEAD_RINGS - 2)
        u, v = gu - col, gv - ring
        return zip(self.corners(col, ring), ((1 - u) * (1 - v), u * (1 - v), u * v, (1 - u) * v))

    def blend(self, gu, gv, values):
        return sum((values[i] * w for i, w in self.weights(gu, gv)), Vector((0, 0, 0)))

    def normal(self, gu, gv):
        """Smooth outward normal: no jump where a groove crosses a quad edge."""
        return self.blend(gu, gv, self.n).normalized()

    def ring_y(self, ring):
        return self.v[ring * HEAD_SEGS].y

    def locate(self, y, az):
        """Grid position of the skull surface at height y in direction az (degrees)."""
        ring = next(r for r in range(HEAD_RINGS - 1) if self.ring_y(r) - 1e-9 <= y < self.ring_y(r + 1) - 1e-9)
        t = max(0.0, (y - self.ring_y(ring)) / (self.ring_y(ring + 1) - self.ring_y(ring)))
        dx, dz = math.sin(math.radians(az)), -math.cos(math.radians(az))
        for col in range(HEAD_SEGS):
            a, b, c, d = (self.v[i] for i in self.corners(col, ring))
            p, q = a.lerp(d, t), b.lerp(c, t)
            cp, cq = p.x * dz - p.z * dx, q.x * dz - q.z * dx  # signed side of the ray through the head axis
            if (cp <= 0 <= cq or cq <= 0 <= cp) and (p.x + q.x) * dx + (p.z + q.z) * dz > 0:
                return Vector((col + cp / (cp - cq), ring + t))
        raise SystemExit(f"scar: no skull surface at y {y} azimuth {az}")


def groove_sections(grid, g):
    """Cross sections [(left lip, floor, right lip), floor depth] in grid coordinates, from pointed end to pointed end."""
    y0, a0, y1, a1 = g["line"]
    n = g["stations"]
    ts = [(k + 1) / (n + 1) for k in range(n)]
    for r in range(HEAD_RINGS):  # a section exactly on a crossed ring edge: the edge then needs no extra vertices
        tc = (y0 - grid.ring_y(r)) / (y0 - y1)
        if 0.05 < tc < 0.95:
            k = min(range(n), key=lambda i: abs(ts[i] - tc))
            ts = [t / ts[k] * tc if t <= ts[k] else tc + (t - ts[k]) / (1 - ts[k]) * (1 - tc) for t in ts]
    out = []
    for t in [0.0] + ts + [1.0]:
        y, az = y0 + (y1 - y0) * t, a0 + (a1 - a0) * t
        for r in range(HEAD_RINGS):
            if abs(y - grid.ring_y(r)) < 1e-6:
                y = grid.ring_y(r)
        f = grid.locate(y, az)
        shape = math.sin(math.pi * t) ** 0.6 if 0 < t < 1 else 0.0
        p = grid.blend(f.x, f.y, grid.v)
        rad = math.hypot(p.x, p.z)
        slant = math.hypot(y1 - y0, rad * math.radians(a1 - a0)) / abs(y1 - y0)
        half = math.degrees(0.5 * g["mouth"] * shape * slant / rad)
        out.append((grid.locate(y, az - half) if shape else f, f, grid.locate(y, az + half) if shape else f, g["depth"] * shape))
    return out


def groove_depth(sections, p):
    """Inward depth at grid point p, or None outside the groove; also whether p is on the floor line."""
    for (l0, f0, r0, d0), (l1, f1, r1, d1) in zip(sections, sections[1:]):
        lo, hi = min(f0.y, f1.y), max(f0.y, f1.y)
        if lo - 1e-6 <= p.y <= hi + 1e-6:
            t = (p.y - f0.y) / (f1.y - f0.y)
            l, f, r, d = l0.lerp(l1, t).x, f0.lerp(f1, t).x, r0.lerp(r1, t).x, d0 + (d1 - d0) * t
            if not min(l, r) - 1e-6 <= p.x <= max(l, r) + 1e-6:
                return None
            side = l if (p.x - f) * (l - f) > 0 else r
            k = abs(p.x - f) / abs(side - f) if abs(side - f) > 1e-9 else 0.0
            return max(0.0, d * (1 - k))
    return None


def outside_spans(grooves, a, b):
    """Parts of the quad edge a-b outside every groove: a seam running through a groove would put a kink into its walls."""
    ts = {0.0, 1.0}
    for sec in grooves:
        for s0, s1 in zip(sec, sec[1:]):
            for k in (0, 2):
                p, d, e = s0[k], b - a, s1[k] - s0[k]
                den = d.cross(e)
                if abs(den) < 1e-12:
                    continue
                t, u = (p - a).cross(e) / den, (p - a).cross(d) / den
                if -1e-9 <= u <= 1 + 1e-9 and 0 < t < 1:
                    ts.add(t)
    ts = sorted(ts)
    return [(a.lerp(b, t0), a.lerp(b, t1)) for t0, t1 in zip(ts, ts[1:])
            if t1 - t0 > 1e-6 and all(groove_depth(sec, a.lerp(b, (t0 + t1) / 2)) is None for sec in grooves)]


def cut_scar(geo, fit, scar):
    """Cut the grooves of one scar variant into the raw elder head: only the touched skull quads are re-triangulated, new
    vertices are appended (vertex tags stay valid) and later island ranges are shifted."""
    skull = [vc.vmul(v - fit.centre, fit.scale) for v in geo.verts[:HEAD_SEGS * HEAD_RINGS]]
    assert geo.islands[0][0] == 0 and geo.islands[0][1] == HEAD_SEGS * (HEAD_RINGS + 1), "scar: unexpected skull topology"
    grid = SkullGrid(skull)
    grooves = [groove_sections(grid, g) for g in SCARS[scar]]
    touched = set()
    for sec in grooves:
        for (l0, _f, r0, _d), (l1, _g, r1, _e) in zip(sec, sec[1:]):
            for k in range(41):
                for a, b in ((l0, l1), (r0, r1)):
                    p = a.lerp(b, k / 40)
                    for eu in (-1e-4, 1e-4):
                        for ev in (-1e-4, 1e-4):
                            touched.add((int(math.floor(p.x + eu)), int(math.floor(p.y + ev))))
    pts, edges, index = [], [], {}

    def pt(x, y):
        key = (round(x, 7), round(y, 7))
        if key not in index:
            index[key] = len(pts)
            pts.append(Vector((x, y)))
        return index[key]

    quads = []
    for col, ring in sorted(touched):
        ids = [pt(col, ring), pt(col + 1, ring), pt(col + 1, ring + 1), pt(col, ring + 1)]
        quads.append(ids)
        for a, b in zip(ids, ids[1:] + ids[:1]):
            for p, q in outside_spans(grooves, pts[a].copy(), pts[b].copy()):
                edges.append((pt(*p), pt(*q)))
    for sec in grooves:
        for s0, s1 in zip(sec, sec[1:]):
            edges += [(pt(*s0[k]), pt(*s1[k])) for k in range(3)]
    edges = sorted({tuple(sorted(e)) for e in edges if e[0] != e[1]})
    out_v, _oe, out_f, *_ = delaunay_2d_cdt(pts, edges, [], 0, 1e-6)
    qface = {(c, r): r * HEAD_SEGS + c % HEAD_SEGS for c, r in touched}
    first = geo.faces[min(qface.values())]
    c0, r0 = min(qface, key=lambda k: qface[k])
    flip = first.index(grid.corners(c0, r0)[1]) != (first.index(grid.corners(c0, r0)[0]) + 1) % 4
    vid, new, floor = {}, {}, []
    for k, p in enumerate(out_v):
        if abs(p.x - round(p.x)) < 1e-6 and abs(p.y - round(p.y)) < 1e-6:
            vid[k] = grid.corners(int(round(p.x)), int(round(p.y)) if round(p.y) < HEAD_RINGS - 1 else HEAD_RINGS - 2)[0]
            continue
        d = max((x for x in (groove_depth(sec, p) for sec in grooves) if x is not None), default=0.0)
        d = d if d > 1e-5 else 0.0
        pos = grid.blend(p.x, p.y, skull) - grid.normal(p.x, p.y) * d
        vid[k] = len(geo.verts)
        new[vid[k]] = (p.x, p.y, d)
        geo.verts.append(Vector(tuple(pos[i] / fit.scale[i] + fit.centre[i] for i in range(3))))
    faces, mats = [], []
    for f in out_f:
        c = sum((out_v[i] for i in f), Vector((0, 0))) / len(f)
        if (int(math.floor(c.x)), int(math.floor(c.y))) not in touched:
            continue  # convex hull filler of the triangulation
        assert len(f) == 3
        area = (out_v[f[1]] - out_v[f[0]]).cross(out_v[f[2]] - out_v[f[0]])
        tri = [vid[i] for i in (f if (area > 0) != flip else reversed(f))]
        inside = any(groove_depth(sec, c) is not None for sec in grooves)
        faces.append(tri)
        mats.append(M("Scar") if inside else ov.SKIN)
    gone = set(qface.values())
    f0, f1 = geo.islands[0]
    keep = [i for i in range(f0, f1) if i not in gone]
    shift = len(faces) - len(gone)
    geo.faces[f0:f1], geo.mats[f0:f1] = [geo.faces[i] for i in keep] + faces, [geo.mats[i] for i in keep] + mats
    geo.islands = [(f0, f1 + shift)] + [(a + shift, b + shift) for a, b in geo.islands[1:]]
    SCAR_CUT.clear()
    SCAR_CUT.update(scar=scar, grid=grid, grooves=grooves, new=new, corners={i for q in quads for i in (vid[k] for k in range(len(out_v)) if vid[k] not in new)},
                    addedTriangles=len(faces) - 2 * len(gone))
    return geo


def install_scar(scar):
    """Wrap the elder head builder at runtime (same style name, so ids and caps patterns stay); none leaves it untouched."""
    SCAR_CUT.clear()
    if scar == "none":
        return
    build, fit = ov.BODY_STYLES["Head"]["elder"], ov.build_fits()["Head"]
    ov.BODY_STYLES["Head"]["elder"] = lambda: cut_scar(build(), fit, scar)


def shade_scar(lib):
    """Crisp groove mouth and floor; the re-triangulated skin keeps the smooth normals of the uncut skull (no dented patches)."""
    if not SCAR_CUT:
        return
    m = lib.modules["body.Head.elder"]
    me, new, grid = m.mesh, SCAR_CUT["new"], SCAR_CUT["grid"]
    scar = {p.index for p, mat in zip(me.polygons, m.geo.mats) if mat == M("Scar")}
    by_edge = {}
    for p in me.polygons:
        for k in p.edge_keys:
            by_edge.setdefault(k, []).append(p.index)
    floor = {i for i, (_u, _v, d) in new.items() if d > 0}
    tips = {i for i, (u, v, _d) in new.items() if any((Vector((u, v)) - s[1]).length < 1e-5 for sec in SCAR_CUT["grooves"] for s in (sec[0], sec[-1]))}
    for e in me.edges:
        fs = by_edge[e.key]
        mouth = len(set(fs) & scar) == 1
        if mouth or (set(fs) <= scar and all(i in floor | tips for i in e.vertices)):
            e.use_edge_sharp = True
        elif set(fs) <= scar:
            e.use_edge_sharp = False  # the walls stay smooth along the groove
    normals = [Vector(n.vector) for n in me.corner_normals]
    f1 = m.geo.islands[0][1]
    for p in me.polygons:
        if p.index >= f1 or p.index in scar:
            continue
        for li in p.loop_indices:
            i = me.loops[li].vertex_index
            n = grid.normal(*new[i][:2]) if i in new else grid.n[i] if i in SCAR_CUT["corners"] else None
            if n is not None:
                normals[li] = Vector(vc.to_blender(n)).normalized()
    me.normals_split_custom_set(normals)


def scar_qa(lib, scar):
    """Measured on the built head: groove depth against the uncut skull, mouth width, skin ridge between grooves, free sight on the floor."""
    if scar == "none":
        return {"variant": "none", "grooves": [], "addedHeadTriangles": 0}, []
    geo, grid, errors, rows = lib.modules["body.Head.elder"].geo, SCAR_CUT["grid"], [], []
    quads = [grid.corners(c, r) for r in range(HEAD_RINGS - 1) for c in range(HEAD_SEGS)]
    uncut = BVHTree.FromPolygons([tuple(v) for v in grid.v], quads)
    others = BVHTree.FromPolygons([tuple(v) for v in geo.verts], geo.faces[geo.islands[0][1]:])
    lips = []
    for k, (g, sec) in enumerate(zip(SCARS[scar], SCAR_CUT["grooves"])):
        P = lambda q: grid.blend(q.x, q.y, grid.v)
        mine = [i for i, (u, v, d) in SCAR_CUT["new"].items() if d > 0 and groove_depth(sec, Vector((u, v))) is not None]
        depths = [uncut.find_nearest(geo.verts[i])[3] for i in mine]
        for i in mine:
            n = grid.normal(*SCAR_CUT["new"][i][:2])
            if others.ray_cast(geo.verts[i], n, 0.5)[0] is not None:
                errors.append(f"scar {scar} line {k + 1}: floor vertex {i} is covered by another head island")
        y0, a0, y1, a1 = g["line"]
        axis = (P(sec[-1][1]) - P(sec[0][1])).normalized()
        mouth = max(((P(s[2]) - P(s[0])) - axis * (P(s[2]) - P(s[0])).dot(axis)).length for s in sec)
        lips.append([[P(a[j].lerp(b[j], t / 10)) for a, b in zip(sec, sec[1:]) for t in range(11)] for j in (0, 2)])
        depth = max(depths, default=0.0)
        rows.append({"lineYAzimuth": list(g["line"]), "stations": g["stations"], "floorVertices": len(mine), "measuredMaxDepthStuds": round(depth, 4),
                     "measuredMouthStuds": round(mouth, 4), "lengthStuds": round((P(sec[-1][1]) - P(sec[0][1])).length, 4)})
        if not SCAR_DEPTH_RANGE[0] <= depth <= SCAR_DEPTH_RANGE[1]:
            errors.append(f"scar {scar} line {k + 1}: measured depth {depth:.4f} outside {SCAR_DEPTH_RANGE}")
    ridge = [min((p - q).length for sa in a for p in sa for sb in b for q in sb) for a, b in zip(lips, lips[1:])]
    if any(r < SCAR_MIN_RIDGE for r in ridge):
        errors.append(f"scar {scar}: skin ridge between grooves {min(ridge):.4f} < {SCAR_MIN_RIDGE}")
    return {"variant": scar, "material": M("Scar"), "method": "V grooves cut into the skull skin of the elder head, tapered to zero at both ends",
            "grooves": rows, "minSkinRidgeStuds": round(min(ridge), 4) if ridge else None, "addedHeadTriangles": SCAR_CUT["addedTriangles"]}, errors


# --------------------------------------------------------------------------- torso, shoulders
ARCS = ((-66, 66), (114, 246))


def collar_front(a):
    """1 on the chest under the beard braids, 0 from 55 degrees to the sides and on the back."""
    return 1.0 - vc.smoothstep(25.0, 55.0, abs(ov.adiff(a, 0.0)))


def collar_end(arc, a):
    """1 at the ends of a collar arc (where a lifted arm swings in), 0 from 30 degrees inside."""
    return 1.0 - vc.smoothstep(0.0, 30.0, min(a - arc[0], arc[1] - a))


def druid_collar_fur(c):
    """Fur ring, flat on the chest so the braids can lie close to the body, and thinner at the arc ends for the lifted arms."""
    F, D = M("Fur_Grey"), M("Fur_Dark")
    for arc in ARCS:
        c.wrap(D, 0.16, 0.50, rows=3, cols=11, arc=arc, t=0.10, emb=0.07,
               t_fn=lambda y, a, arc=arc: 0.10 - 0.05 * collar_front(a) - 0.04 * collar_end(arc, a))
        curved_wrap(c, F, 0.30, 0.70, rows=5, cols=12, arc=arc, t=0.16, emb=0.08, dilate=1,
                    hem=lambda a: -0.07 - 0.06 * math.sin(math.radians(a) * 7 + 0.4),
                    top=lambda a, arc=arc: -0.32 * max(0.0, math.cos(math.radians(a))) ** 0.7 - 0.15 * collar_end(arc, a),  # lower at the front so the beard braids hang over it
                    t_fn=lambda y, a, arc=arc: 0.16 - 0.09 * collar_front(a) - 0.11 * collar_end(arc, a),
                    shape=lambda y, a, r: r + 0.04 * (1 - collar_front(a)))


MANTLE_EDGE = 20  # degrees of azimuth the leaf rows stay away from the arc ends (the shoulder caps start there)


def druid_mantle_leaves(c):
    mats = [M("Leaf_Moss"), M("Leaf_Dark"), M("Leaf_Olive")]
    SEATED.pop(("druid_mantle", c.part), None)
    k = 0
    for row, y in enumerate((0.58, 0.45, 0.32)):
        for arc in ARCS:
            n = 7 - row // 2
            if row <= 1 and arc == ARCS[0]:
                continue  # the front arc starts one row lower so the beard braids hang over fur, not over leaf blades
            for j in range(n):
                a = arc[0] + MANTLE_EDGE + (arc[1] - arc[0] - 2 * MANTLE_EDGE) * (j + 0.5 * (row % 2)) / n
                flat = collar_front(a)  # the front leaves lie flat under the braids
                seated_leaf(c, "druid_mantle", "leaf", f"{'front' if arc == ARCS[0] else 'back'}{row}.{j}", c.surf.tree, y, a, c.surf.radius(y, a),
                            radial(a) * (0.35 - 0.12 * flat) + Vector((0, -1, 0)), 0.40, 0.125, mats[k % 3], curl=0.22 - 0.16 * flat)
                k += 1
    surf = vc.Surface(c.geo)
    for a in (-34, 0, 34, 146, 180, 214):  # bone studs on the collar
        h = surf.ray(vc.pol(0.44, a, 3.0), -radial(a))
        if h:
            spike(c.geo, h[0] - h[1] * 0.03, h[0] + h[1] * 0.12 + Vector((0, -0.18, 0)), 0.05, M("Bone"), segs=5)


CAP_TUFTS = ((0.0, 0, 0.24), (0.20, 20, 0.20), (0.20, 140, 0.26), (0.20, 260, 0.18), (0.40, 0, 0.18), (0.40, 50, 0.28), (0.40, 100, 0.18),
             (0.40, 150, 0.24), (0.40, 205, 0.20), (0.40, 260, 0.28), (0.40, 315, 0.18))


def druid_shoulders(c):
    """Shaggy fur mantle over the shoulder, lower than a dome: three overlapping tiers (dark brown with a lighter tawny tip band)
    whose hems are cut into jagged tufts, fur colours distinct from the grey collar, a few leaves as accents."""
    FU, FD, FT = M("Fur_Umber"), M("Fur_Dark"), M("Fur_Tip")
    mats = [M("Leaf_Moss"), M("Leaf_Olive"), M("Leaf_Dark")]
    ox = c.outx
    cols = 16

    def jag(phase, amp):
        """Zigzag hem: every second column is a tuft tip dropping by amp (varied per tuft)."""
        def f(a):
            j = a / (360.0 / cols)
            return -amp * (1.0 - abs((j % 2.0) - 1.0)) * (0.65 + 0.35 * math.sin(math.radians(a) * 3.0 + phase))
        return f

    def inner(a):  # 1 on the side facing the body: the lower tiers are flatter there, further from chest and collar
        return 1.0 - vc.smoothstep(35.0, 70.0, abs(ov.adiff(a, -90.0 * ox)))

    def tier(mat, y0, y1, rows, hem, shape, tuft, **kw):
        base = len(c.geo.verts)
        reg = c.wrap(mat, y0, y1, rows=rows, cols=cols, t=0.10, emb=0.06, hem=hem, shape=shape, **kw)
        reg["y0"] = y0  # the declared coverage ends at the tuft notches; the tuft tips hang below it
        for j in range(1, cols, 2):  # a lighter tapered tuft grows out of every hem tooth (3-sided, 4 triangles)
            p = c.geo.verts[base + j]  # outer bottom row; odd columns are the tooth tips
            a = j * 360.0 / cols
            if abs(ov.adiff(a, -90.0 * ox)) <= 50.0:
                continue
            out = radial(a)
            ln = tuft * (0.8 + 0.4 * math.sin(j * 1.7 + y0 * 9.0))
            spike(c.geo, p + Vector((0, 0.07, 0)) - out * 0.03, p + out * 0.05 + Vector((0, -ln, 0)), 0.085, FT, segs=3)
    tier(FU, 0.36, 0.86, 5, jag(0.3, 0.07), lambda y, a, r: (r + 0.04) * (1 - 0.5 * vc.smoothstep(0.40, 0.86, y) ** 1.4) + 0.02, 0.13, cap_top=True)
    tier(FU, 0.14, 0.50, 3, jag(1.7, 0.12), lambda y, a, r: r + 0.110 - 0.105 * inner(a), 0.14)
    tier(FD, -0.18, 0.28, 3, jag(3.1, 0.12), lambda y, a, r: r + 0.16 - 0.13 * inner(a), 0.11)
    for reg in c.regions:
        reg["mask"] = lambda y, a: abs(ov.adiff(a, -90.0 * ox)) > 50.0
    surf = vc.Surface(c.geo)
    for i, (rho, a, ln) in enumerate(CAP_TUFTS):  # tufts standing on the dome: they break the smooth outline (lengths and lean differ)
        if abs(ov.adiff(a, -90.0 * ox)) < 50.0:
            continue
        h = surf.ray(Vector((rho * math.sin(math.radians(a)), 4.0, -rho * math.cos(math.radians(a)))), Vector((0, -1, 0)))
        if h:
            lean = radial(a) * (0.35 + 0.9 * rho / 0.40) if rho else Vector((0.9 * ox, 0.0, 0.0))
            spike(c.geo, h[0] - h[1] * 0.05, h[0] + (h[1] * 0.45 + lean + Vector((0, 0.10, 0))).normalized() * ln, 0.115, FT if i % 3 else FU, segs=3)
    k = 0
    for row, y in enumerate((0.36, 0.10)):
        for j in range(4):
            a = 360.0 * (j + 0.5 * (row % 2)) / 4 + 10.0
            if abs(ov.adiff(a, -90.0 * ox)) < 50:
                continue
            h = surf.ray(vc.pol(y, a, 3.0), -radial(a))
            if h:
                leaf(c.geo, h[0] - h[1] * 0.02, radial(a) * 0.45 + Vector((0, -1, 0)), 0.34, 0.10, mats[k % 3], curl=0.25)
                k += 1


# --------------------------------------------------------------------------- wraps, robe, belt
def _wrap(c, y0, y1, rows, amp=0.05, turns=3, straps=(), toggles=False, slim_inner=0.0, flat_top=False):
    """Spiral cloth bands (visible ridges), a dark cuff at the y1 end, dark straps with a bone toggle at the given fractions."""
    ridge = spiral(turns, amp, y0, y1)

    def shape(y, a, r):  # flatter ridges on the side of an arm that faces the body, so the hanging arm clears belt and hip
        inner = 1.0 - vc.smoothstep(40.0, 80.0, abs(ov.adiff(a, -90.0 * c.outx))) if slim_inner else 0.0  # slim_inner: studs taken off there
        top = vc.smoothstep(y1 - 0.25, y1 - 0.05, y) if flat_top else 0.0  # an upper arm swings its top ring into the collar
        return r + (ridge(y, a, r) - r) * (1 - max(inner, top)) - slim_inner * inner * (1.0 - vc.smoothstep(0.20, 0.40, y))
    c.wrap(M("Wrap"), y0, y1, rows=rows, cols=14, t=0.04, emb=0.045, dilate=1, shape=shape)
    c.wrap(M("LeatherDark"), y1 - 0.06, y1, rows=2, cols=14, t=0.055 if flat_top else 0.075, emb=0.05, check=False)
    for f in straps:
        ys = y0 + (y1 - y0) * f
        c.wrap(M("LeatherDark"), ys, ys + 0.07, rows=2, cols=14, t=0.085, emb=0.05, check=False)
        if toggles:
            r = c.surf.radius(ys + 0.035, 90.0 * c.outx)  # outer side of the arm, not the side towards the body
            if r:
                p = vc.pol(ys + 0.035, 90.0 * c.outx, r + 0.10)
                ellipsoid(c.geo, tuple(p), (0.05, 0.075, 0.05), M("Bone"), u=6, v=3)


def wrap_tabs(c, y, length, curl, out):
    """Seven cloth tabs sewn onto the outer face of the wrap built so far."""
    SEATED.pop(("druid_wraps", c.part), None)
    surf = vc.Surface(c.geo)
    for j in range(7):
        a = 360.0 * (j + 0.5) / 7
        seated_leaf(c, "druid_wraps", "tab", str(j), surf.tree, y, a, surf.radius(y, a), radial(a) * out + Vector((0, -1, 0)), length, 0.05,
                    M("Wrap"), thick=0.03, curl=curl)


def druid_wrap_upperarm(c):
    _wrap(c, -0.65, -0.16, 6, amp=0.055, turns=3, straps=(0.45,), toggles=True, slim_inner=0.045, flat_top=True)


def druid_wrap_lowerarm(c):
    _wrap(c, 0.0, 0.58, 6, amp=0.05, turns=3, straps=(0.40,), toggles=True, slim_inner=0.03)
    wrap_tabs(c, 0.015, 0.13, 0.03, 0.0)  # hanging from the lower edge over the forearm; at y 0 a ray only grazes that edge


def druid_wrap_lowerleg(c):
    _wrap(c, -0.56, 0.02, 6, amp=0.045, turns=4, straps=(0.50,), toggles=False)
    wrap_tabs(c, -0.26, 0.15, 0.05, 0.0)  # hanging from the strap at half height, below the skirt hem


def druid_arm_paint(c):
    T, O = M("Paint_Teal"), M("Paint_Ochre")
    sd = c.outx or 1.0  # mirrored: the bands wrap the outer half of both arms (front, outside, back)
    for k, y in enumerate((-0.36, -0.18) if c.gen == "LowerArm" else (0.0, 0.10)):
        c.strip(T if k % 2 == 0 else O, vc.cyl_rays([(y, sd * a) for a in (-20, 40, 90, 140, 190)], 18), width=0.07,
                height=0.02, emb=0.05)


def druid_robe(c):
    """Hide skirt hanging from the hip on the thigh part: long front panel (to below the knee, tongue hem), shorter back panel,
    bare split over the hips so bending and casting work; a shorter dark under-layer on the front."""
    def w_front(a):
        return max(0.0, math.cos(math.radians(a))) ** 0.8

    def hem(a):
        ra = math.radians(a)
        return -0.46 * w_front(a) - 0.11 * (0.5 + 0.5 * math.sin(9 * ra + 0.7)) - 0.02

    def waist(a):  # the waist edge ends lower at the front, where a lifted thigh swings it into belt and tunic
        return -0.22 * w_front(a)

    def keep(y, a):
        return abs(a) < 60 or abs(a) > 135 or y > 0.10

    def r_ref(a):
        return c.surf.radius(-0.40, a) or 0.45

    def shape(y, a, r):
        return max(r, r_ref(a)) * (1.0 + 0.12 * vc.smoothstep(-0.1, -1.0, y)) + 0.06
    reg = c.wrap(M("Hide"), -0.56, 0.60, rows=9, cols=20, arc=(-180, 180), t=0.05, emb=0.05, dilate=0, hem=hem, top=waist, mask=keep, shape=shape)
    reg["mask"] = lambda y, a: keep(y, a) and -0.56 + hem(a) <= y <= 0.57 + waist(a)  # the covered region follows the ragged hem

    def keep2(y, a):
        return abs(a) < 40

    def hem2(a):
        return -0.28 * w_front(a) - 0.09 * (0.5 + 0.5 * math.sin(7 * math.radians(a) + 2.0)) - 0.03

    reg = c.wrap(M("HideDark"), -0.20, 0.33, rows=5, cols=24, arc=(-180, 180), t=0.05, emb=0.02, dilate=0, hem=hem2, mask=keep2,
                 shape=lambda y, a, r: shape(y, a, r) + 0.06)
    reg["mask"] = lambda y, a: keep2(y, a) and y >= -0.20 + hem2(a)


ARMHOLE_Y, ARMHOLE_HALF = -0.20, 30.0  # torso-local y above which the tunic sides are open, half width in degrees of azimuth


def druid_tunic(c):
    """Hide chest wrap / tunic over the torso with a ragged hem, a diagonal strap and bone toggles down the front."""
    D, B = M("HideDark"), M("Bone")
    c.wrap(M("Hide"), -0.98, 0.14, rows=5, cols=26, t=0.05, emb=0.06, dilate=1,
           mask=lambda y, a: not (y > ARMHOLE_Y and abs(abs(ov.adiff(a, 0.0)) - 90.0) < ARMHOLE_HALF),  # sleeveless: the arms hang through open sides
           hem=lambda a: -0.05 * (0.5 + 0.5 * math.sin(math.radians(a) * 6 + 0.3)),
           shape=lambda y, a, r: r + 0.025 + 0.02 * math.sin(math.radians(a) * 9 + y * 3.0)
                 # the sides under the arms are flatter: clear of the hanging upper arm wraps
                 - 0.03 * abs(math.sin(math.radians(a))) ** 4 * max(0.0, 1.0 - abs(y + 0.42) / 0.25))
    surf = vc.Surface(c.geo)
    vc.strip(c.geo, surf, D, vc.cyl_rays([(0.12, -95), (-0.15, -60), (-0.45, -15), (-0.70, 30), (-0.90, 62)], 16), width=0.22, height=0.045, emb=0.03)
    for y in (0.0, -0.25, -0.50, -0.75):
        h = surf.ray((0.0, y, -4.0), (0, 0, 1))
        if h:
            ellipsoid(c.geo, tuple(h[0] + h[1] * 0.02), (0.05, 0.085, 0.04), B, u=6, v=3)


def druid_yoke(c):
    c.wrap(M("Hide"), -0.28, 0.137, rows=4, cols=26, t=0.07, emb=0.02, dilate=1,
           hem=lambda a: -0.055 * (1.0 - vc.smoothstep(50.0, 80.0, abs(ov.adiff(a, 0.0)))),  # reaches over the lowered skirt waist at the front
           t_fn=lambda y, a: 0.075 - 0.04 * math.sin(math.radians(a)) ** 2)


def druid_belt(c):
    L, D, B, CD = M("Leather"), M("HideDark"), M("Bone"), M("Cord")
    c.wrap(L, 0.02, 0.30, rows=3, cols=28, t=0.085, emb=0.05, t_fn=lambda y, a: 0.095 - 0.060 * math.sin(math.radians(a)) ** 2)
    for a in (-32, 34, 150):
        r = c.surf.radius(0.06, a)
        if r:
            p = vc.pol(-0.08, a, r + 0.10)
            ellipsoid(c.geo, tuple(p), (0.17, 0.20, 0.11), D, u=10, v=6)
            ellipsoid(c.geo, tuple(p + Vector((0, 0.13, 0)) + radial(a) * 0.02), (0.18, 0.07, 0.12), L, u=10, v=4)
    h = ov.front_hit(c, 0.0, 0.16)
    if h:
        ov.pad(c.geo, h[0], h[1], 0.16, 0.13, 0.10, 0.05, M("Cord"))
    r = c.surf.radius(0.10, -54)
    if r:  # small skull and fetish bundle
        p = vc.pol(-0.14, -54, r + 0.06)
        ov.skull(c.geo, (p.x, p.y, p.z), 0.8, B)
    r = c.surf.radius(0.10, 70)
    if r:
        p = vc.pol(0.02, 70, r + 0.06)
        tube(c.geo, [p, p + Vector((0.02, -0.22, -0.02))], [0.02, 0.02], CD, segs=5)
        leaf(c.geo, p + Vector((0.02, -0.2, -0.02)), Vector((0.1, -1, 0)), 0.34, 0.07, M("Leaf_Moss"), curl=0.1)
        spike(c.geo, p + Vector((-0.05, -0.1, 0.0)), p + Vector((-0.07, -0.36, 0.0)), 0.04, B, segs=5)


def register_druid_styles():
    def S(name, cat, desc, entries, excludes=()):
        st = ov.style(name, cat, "shell", desc, excludes)
        for gen, slot, fn, *att in entries:
            if gen in st["parts"]:  # ov.part() keys by body part: a second entry silently replaces the first (the fur collar was lost this way)
                raise SystemExit(f"style {name}: body part {gen} registered twice ({st['parts'][gen]['fn'].__name__} replaced by {fn.__name__})")
            ov.part(st, gen, slot, fn, att[0] if att else None)
    S("druid_antlers", "headgear", "antlers on a braided circlet with moss and leaves", [("Head", "headgear", druid_antlers, "HatAttachment")])
    S("druid_beard", "beard", "moss-grey beard of tapered locks with three braids and bone beads", [("Head", "beard", druid_beard)])
    S("druid_paint", "facemark", "ochre and teal face paint", [("Head", "facemark", druid_paint)])
    S("druid_collar", "armour", "grey fur collar ring around the neck base", [("UpperTorso", "armour", druid_collar_fur)])
    S("druid_mantle", "clothes", "three rows of leaves with bone studs hanging over the collar", [("UpperTorso", "cape", druid_mantle_leaves, "NeckAttachment")])
    S("druid_shoulders", "armour", "three-tier fur shoulder caps with leaves", [("UpperArm", "armour", druid_shoulders)])
    S("druid_wraps", "clothes", "spiral cloth wraps with straps and tabs on the arms and shins",
      [("UpperArm", "wrap", druid_wrap_upperarm), ("LowerArm", "wrap", druid_wrap_lowerarm),
       ("LowerLeg", "wrap", druid_wrap_lowerleg)])
    S("druid_tunic", "clothes", "hide chest wrap with strap and bone toggles", [("UpperTorso", "cloth", druid_tunic)])
    S("druid_arm_paint", "facemark", "ochre and teal arm bands", [("LowerArm", "facemark", druid_arm_paint)])
    S("druid_robe", "clothes", "split hide robe on the thighs, irregular hems", [("UpperLeg", "cloth", druid_robe)])
    S("druid_yoke", "clothes", "hide hip yoke", [("LowerTorso", "cloth", druid_yoke)])
    S("druid_belt", "trophy", "wide belt with pouches, skull and fetishes", [("LowerTorso", "belt", druid_belt)])


# --------------------------------------------------------------------------- poses and staff placement
STAND = None
BENT = vc.BENT_POSE
HOLD = {"RightShoulder": (20, 0, 0), "RightElbow": (0, 0, 0), "LeftShoulder": (8, 0, 0), "LeftElbow": (22, 0, 0)}
CAST = {"RightShoulder": (62, 0, 12), "RightElbow": (35, 0, 0), "LeftShoulder": (50, 0, -22), "LeftElbow": (45, 0, 0)}
HAND_ZONE_STUDS = 0.0


def staff_frame(cfs, lift, roll, slide):
    """Roblox world CFrame of the staff (local Y = crown) from the right-hand grip frame; roll about the axis, slide in studs."""
    u = -hands.E_Z
    x0 = Vector((1, 0, 0))
    z0 = x0.cross(u)
    rg = Matrix(((x0.x, u.x, z0.x), (x0.y, u.y, z0.y), (x0.z, u.z, z0.z))).to_4x4()
    rg = rg @ Matrix.Rotation(roll, 4, "Y")
    return Matrix.Translation((0, lift, 0)) @ cfs["RightHand"] @ Matrix.Translation(hands.GRIP) @ rg @ Matrix.Translation((0, slide, 0))


def staff_axes(m):
    return m.to_3x3() @ Vector((0, 1, 0)), m.to_3x3() @ Vector((0, 0, -1))


def solve_roll(cfs, lift):
    best = None
    for k in range(360):
        r = math.radians(k)
        up, front = staff_axes(staff_frame(cfs, lift, r, 0.0))
        score = front.dot(Vector((0, 0, -1)))
        if best is None or score > best[0]:
            best = (score, r)
    return best[1]


def staff_foot_y(m, handle):
    low = 1e9
    for v in handle.data.vertices:
        q = vc.P_ROB @ v.co / vc.STUD_M
        low = min(low, (m @ q).y)
    return low


def solve_hold(inst, handle, scales):
    """Pick the right elbow angle so the staff axis leans a few degrees forward; foot slid to the ground along the axis."""
    best = None
    for ex in range(40, 131):
        pose = dict(HOLD, RightElbow=(float(ex), 0, 0))
        cfs = vc.chain_cframes(ov.RIG, scales, pose)
        roll = solve_roll(cfs, inst.lift)
        up, _f = staff_axes(staff_frame(cfs, inst.lift, roll, 0.0))
        tilt = math.degrees(math.acos(max(-1, min(1, up.y))))
        fwd = up.z < 0
        score = abs(tilt - 6.0) + (0 if fwd else 20)
        if best is None or score < best[0]:
            best = (score, ex, roll, tilt)
    _s, ex, roll, tilt = best
    pose = dict(HOLD, RightElbow=(float(ex), 0, 0))
    cfs = vc.chain_cframes(ov.RIG, scales, pose)
    m0 = staff_frame(cfs, inst.lift, roll, 0.0)
    up, _f = staff_axes(m0)
    slide = -staff_foot_y(m0, handle) / up.y
    return pose, roll, slide, tilt


# --------------------------------------------------------------------------- QA (druid specific)
# Shell pairs on different parts that overlap in a pose: key frozenset(styles) -> (cap on triangle pairs, reason)
_RIGID = "rigid shells without joint relief or cloth simulation"
CROSS_OK = {frozenset(k): v for k, v in {}.items()}
CROSS_OK_PATH = HERE / "orc_druid_cross_ok.json"


def load_cross_ok():
    out = {}
    if CROSS_OK_PATH.exists():
        for row in json.loads(CROSS_OK_PATH.read_text(encoding="utf-8")):
            out[frozenset(row["styles"])] = (row["cap"], row["reason"], row.get("previousCap"))
    return out


def _world_tree(cf, scales, m):
    mat, sc = cf[m.part], scales[m.part]
    verts = [mat @ vc.vmul(sc, v) for v in m.geo.verts]
    return BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(f) for f in m.geo.faces])


def pose_cframes(scales, lift):
    out = {}
    for name, pose in (("standing", STAND), ("bent", BENT), ("hold", HOLD_POSE["pose"]), ("cast", CAST)):
        cf = vc.chain_cframes(ov.RIG, scales, pose)
        out[name] = {p: Matrix.Translation((0, lift, 0)) @ m for p, m in cf.items()}
    return out


HOLD_POSE = {}


def staff_tree_for(pose_name, pose, scales, lift):
    """World BVH (Roblox studs) of the joined staff mesh in a pose; hold uses the solved slide, cast the nominal grip."""
    cfs = vc.chain_cframes(ov.RIG, scales, pose)
    m = staff_frame(cfs, lift, STAFF["roll"], STAFF["slide"] if pose_name == "hold" else 0.0)
    me = STAFF["handle"].data
    verts = [m @ (vc.P_ROB @ v.co / vc.STUD_M) for v in me.vertices]
    return BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(p.vertices) for p in me.polygons])


STAFF = {}


def druid_cross_qa(inst, ok_table):
    """Shell-vs-shell and skin-vs-shell overlaps across DIFFERENT parts per pose; the staff against everything but the
    right hand. Same-style pairs on different parts are judged like the others (key = the single style). Pairs not in ok_table, or above their cap, are errors; table
    rows that never occur are errors. Returns (errors, record)."""
    errors, rec, seen = [], {"poses": [], "overlaps": [], "unused": [], "staff": []}, set()
    cfsets = pose_cframes(inst.scales, inst.lift)
    for pose, cf in cfsets.items():
        rec["poses"].append(pose)
        items = [(m, _world_tree(cf, inst.scales, m)) for m in inst.mods]
        for i, (a, ta) in enumerate(items):
            for b, tb in items[i + 1:]:
                if a.part == b.part or (a.kind == "body" and b.kind == "body"):
                    continue
                n = len(ta.overlap(tb))
                if not n:
                    continue
                sa = "skin" if a.kind == "body" else a.style
                sb = "skin" if b.kind == "body" else b.style
                pair = frozenset((sa, sb))
                row = {"pose": pose, "styles": sorted(pair), "parts": sorted((a.part, b.part)), "triangles": n}
                seen.add(pair)
                row["pair"] = "+".join(sorted(pair))
                rec["overlaps"].append(row)
        if pose in ("hold", "cast"):  # staff against every body piece and garment except the gripping right hand
            stree = staff_tree_for(pose, HOLD_POSE["pose"] if pose == "hold" else CAST, inst.scales, inst.lift)
            for m, tm in items:
                n = len(tm.overlap(stree))
                if m.kind == "body" and m.part == "RightHand":  # the gripping hand: excluded, recorded to prove the staff mesh is live
                    near = sum(1 for v in m.geo.verts if stree.find_nearest(cf[m.part] @ vc.vmul(inst.scales[m.part], v), 0.2)[0] is not None)
                    rec.setdefault("staffRightHandProbe", {})[pose] = near  # right-hand vertices within 0.2 studs of the staff
                    continue
                if n:
                    sx = "skin" if m.kind == "body" else m.style
                    row = {"pose": pose, "styles": sorted(("staff", sx)), "parts": sorted((m.part, "staff")), "triangles": n}
                    row["pair"] = "+".join(row["styles"])
                    rec["overlaps"].append(row)
                    rec["staff"].append(dict(row))
    agg = {}
    for r in rec["overlaps"]:
        key = (frozenset(r["styles"]), r["pose"], tuple(r["parts"]))
        agg.setdefault(frozenset(r["styles"]), 0)
        agg[frozenset(r["styles"])] = max(agg[frozenset(r["styles"])], r["triangles"])
    rec["measuredMaxPerStylePair"] = {"+".join(sorted(k)): v for k, v in sorted(agg.items(), key=lambda kv: sorted(kv[0]))}
    for pair, n in agg.items():
        ok = ok_table.get(pair)
        if ok is None:
            errors.append(f"cross overlap {sorted(pair)} {n} triangle pairs, not in the accepted table")
        elif n > ok[0]:
            errors.append(f"cross overlap {sorted(pair)} {n} > cap {ok[0]}")
    for pair in ok_table:
        if pair not in agg:
            errors.append(f"accepted cross row {sorted(pair)} never occurs: remove it")
    rec["allowed"] = [dict({"styles": sorted(p), "cap": v[0], "reason": v[1]}, **({"previousCap": v[2]} if len(v) > 2 and v[2] is not None else {}))
                      for p, v in sorted(ok_table.items(), key=lambda kv: sorted(kv[0]))]
    return errors, rec


def druid_skin_qa(inst):
    """No skin visible in the shoulder zone (within 0.30 studs of a druid_shoulders shell, 0.12 above its lowest edge)."""
    rows, errors = [], []
    dirs = [d for d in ob.sphere_points(160) if d.y >= -0.2]
    items = vc_qa.build_items(inst, ov.rank_of)
    soup = vc_qa.Soup(items)
    for zone in [it for it in items if it.mod.style == "druid_shoulders"]:
        lo, _hi = zone.bounds()
        ztree = BVHTree.FromPolygons([tuple(v) for v in zone.verts], [tuple(f) for f in zone.faces])
        by = {}
        for it in items:
            if it.mod.kind != "body" or vc.split_part(it.mod.part)[0] in ("Head", "Hand"):
                continue
            for fi, f in enumerate(it.faces):
                if it.mod.geo.mats[fi] not in heroes.SKIN_MATS:
                    continue
                vs = [it.verts[i] for i in f]
                cen = sum(vs, Vector()) / len(vs)
                if cen.y < lo.y + heroes.SKIN_RIM_BAND or ztree.find_nearest(cen, heroes.SKIN_ZONE_REACH)[0] is None:
                    continue
                nrm = (vs[1] - vs[0]).cross(vs[2] - vs[0])
                if nrm.length < 1e-12:
                    continue
                nrm.normalize()
                if "Torso" in it.mod.part and (abs(nrm.x) < 0.5 or abs(cen.x) < 0.7):
                    continue
                row = by.setdefault(it.mod.part, {"checkedFaces": 0, "visibleFaces": 0, "visibleAt": []})
                row["checkedFaces"] += 1
                if vc_qa.face_visible(soup, cen, [d for d in dirs if d.dot(nrm) > 0.05]):
                    row["visibleFaces"] += 1
                    if len(row["visibleAt"]) < 6:
                        row["visibleAt"].append(vc.r4(cen, 3))
        for part, row in sorted(by.items()):
            rows.append(dict(row, zone=zone.key, part=part))
            if row["visibleFaces"]:
                errors.append(f"skin: {row['visibleFaces']}/{row['checkedFaces']} skin faces of {part} visible in the {zone.key} zone {row['visibleAt']}")
    if not rows:
        errors.append("skin visibility check had no zone or no skin face to test")
    return rows, errors


BEAD_MIN_VISIBLE = 0.6  # fraction of the bone bead faces that must be visible from the front half space, per pose


def druid_bead_qa(inst):
    """Fail closed: the bone beads of the beard braids must read from the front in the standing and hold pose, not hide in the
    chest, collar or tunic. A bead face counts as visible when a ray along a direction within 70 degrees of the front
    (-Z) and facing the face leaves the whole assembled character (skin and all shells) unhindered."""
    rows, errors = [], []
    bone = M("Bone")
    cfsets = pose_cframes(inst.scales, inst.lift)
    dirs = [d for d in ob.sphere_points(200) if d.z < -0.34]
    for pose in ("standing", "hold"):
        items = [vc_qa.Item(m, cfsets[pose][m.part], inst.scales[m.part], ov.rank_of(m)) for m in inst.mods]
        soup = vc_qa.Soup(items)
        total = vis = 0
        hidden_by = {}
        for it in items:
            if it.mod.style != "druid_beard":
                continue
            for fi, f in enumerate(it.faces):
                if it.mod.geo.mats[fi] != bone:
                    continue
                vs = [it.verts[i] for i in f]
                cen = sum(vs, Vector()) / len(vs)
                nrm = (vs[1] - vs[0]).cross(vs[2] - vs[0])
                if nrm.length < 1e-12:
                    continue
                nrm.normalize()
                if nrm.z > -0.2:  # faces turned away from the front cannot be judged from the front
                    continue
                ds = [d for d in dirs if d.dot(nrm) > 0.05]
                total += 1
                if ds and vc_qa.face_visible(soup, cen, ds):
                    vis += 1
                elif ds:
                    h = soup.ray(cen + ds[0] * 0.004, ds[0])
                    who = items[h[2]].mod.style if h and items[h[2]].mod.kind != "body" else (f"skin:{items[h[2]].mod.part}" if h else "none")
                    hidden_by[who] = hidden_by.get(who, 0) + 1
        frac = vis / total if total else 0.0
        rows.append({"pose": pose, "beadFaces": total, "visibleFaces": vis, "fraction": round(frac, 3), "hiddenFirstBlocker": hidden_by})
        if not total:
            errors.append(f"bead visibility ({pose}): no bone bead faces on druid_beard")
        elif frac < BEAD_MIN_VISIBLE:
            errors.append(f"bead visibility ({pose}): only {vis}/{total} bead faces visible from the front (need {BEAD_MIN_VISIBLE:.0%}); blocked by {hidden_by}")
    return rows, errors


def druid_beard_qa(inst):
    """Fail closed: the beard has exactly the expected strands, every lock and braid root cuts into the head skin, every bead and
    tassel touches its own braid. Records triangle-pair counts per strand against head, torso skin, collar and mantle (max over poses)."""
    mod = next(m for m in inst.mods if m.style == "druid_beard")
    errors, rows, counts = [], [], {}
    owner = {}
    for i, (kind, _name, a, b, _r) in enumerate(BEARD_PARTS):
        counts[kind] = counts.get(kind, 0) + 1
        owner.update((v, i) for v in range(a, b))
    if counts != BEARD_EXPECTED:
        errors.append(f"beard strands built {counts}, expected {BEARD_EXPECTED}")
    faces = [[] for _ in BEARD_PARTS]
    if len(owner) != len(mod.geo.verts):
        errors.append(f"beard bookkeeping covers {len(owner)} of {len(mod.geo.verts)} vertices")
        return {"counts": counts, "strands": rows}, errors
    for f in mod.geo.faces:
        ids = {owner[v] for v in f}
        if len(ids) != 1:
            errors.append("beard face spans two strands: vertex bookkeeping is wrong")
            continue
        faces[ids.pop()].append(tuple(f))
    targets = {"head": lambda m: m.kind == "body" and m.part == "Head", "torso": lambda m: m.kind == "body" and "Torso" in m.part,
               "collar": lambda m: m.style == "druid_collar", "mantle": lambda m: m.style == "druid_mantle"}
    best = [dict.fromkeys(targets, 0) for _ in BEARD_PARTS]
    root = [None] * len(BEARD_PARTS)
    for cf in pose_cframes(inst.scales, inst.lift).values():
        mat, sc = cf[mod.part], inst.scales[mod.part]
        verts = [tuple(mat @ vc.vmul(sc, v)) for v in mod.geo.verts]
        trees = {k: [_world_tree(cf, inst.scales, m) for m in inst.mods if want(m)] for k, want in targets.items()}
        own = [BVHTree.FromPolygons(verts, fs) for fs in faces]
        for i, (kind, name, a, _b, nr) in enumerate(BEARD_PARTS):
            for k, ts in trees.items():
                best[i][k] = max(best[i][k], sum(len(own[i].overlap(t)) for t in ts))
            if kind in ("lock", "braid"):  # only the faces of the first two rings count as the root
                rt = BVHTree.FromPolygons(verts, [f for f in faces[i] if min(f) < a + nr])
                n = sum(len(rt.overlap(t)) for t in trees["head"])
                root[i] = n if root[i] is None else min(root[i], n)
            else:
                braid = next(j for j, p in enumerate(BEARD_PARTS) if p[0] == "braid" and p[1] == name.split(".")[0])
                n = len(own[i].overlap(own[braid]))
                root[i] = n if root[i] is None else min(root[i], n)
    for i, (kind, name, *_r) in enumerate(BEARD_PARTS):
        rows.append({"kind": kind, "name": name, "attachedTo": "head" if kind in ("lock", "braid") else "braid", "attachPairs": root[i],
                     "headPairs": best[i]["head"], "torsoPairs": best[i]["torso"], "collarPairs": best[i]["collar"], "mantlePairs": best[i]["mantle"]})
        if not root[i]:
            errors.append(f"beard {kind} {name} is detached: its {'root does not intersect the head' if kind in ('lock', 'braid') else 'mesh does not touch its braid'}")
    return {"expected": BEARD_EXPECTED, "counts": counts, "strands": rows}, errors


def druid_seat_qa(inst):
    """Fail closed: every wrap tab and every mantle leaf, checked one by one, cuts with its root half into the surface it hangs on (tab: the wrap
    of the same limb; leaf: fur collar, tunic or chest skin). A missing piece is an error too. Rigid with its part, so one pose is enough."""
    errors, rows = [], []
    for (style, part), want in SEAT_EXPECTED.items():
        mod = next((m for m in inst.mods if m.style == style and m.part == part), None)
        pieces = SEATED.get((style, part), [])
        if mod is None or len(pieces) != want:
            errors.append(f"{style} {part}: {len(pieces)} seated pieces, expected {want}")
            continue
        verts = [tuple(v) for v in mod.geo.verts]
        own = {v for _k, _n, a, b, _r in pieces for v in range(a, b)}
        if style == "druid_wraps":
            hosts = [BVHTree.FromPolygons(verts, [tuple(f) for f in mod.geo.faces if not any(v in own for v in f)])]
        else:
            hosts = [BVHTree.FromPolygons([tuple(v) for v in m.geo.verts], [tuple(f) for f in m.geo.faces]) for m in inst.mods
                     if m.part == part and (m.kind == "body" or m.style in ("druid_collar", "druid_tunic"))]
        for kind, name, _a, _b, root in pieces:
            rs = set(root)
            faces = [tuple(f) for f in mod.geo.faces if all(v in rs for v in f)]
            n = sum(len(BVHTree.FromPolygons(verts, faces).overlap(h)) for h in hosts) if faces else 0
            rows.append({"style": style, "part": part, "kind": kind, "name": name, "rootPairs": n})
            if not n:
                errors.append(f"{kind} {name} of {style} {part} floats: its root does not cut into the surface it hangs on")
    return {"expected": {f"{s}.{p}": n for (s, p), n in SEAT_EXPECTED.items()}, "pieces": rows}, errors


BRAID_MAX_GAP = 0.09  # studs between a braid ring and the nearest of tunic, collar and mantle, below the free span
BRAID_MAX_FREE = 0.65  # studs of braid that may hang free between the chin and its first ring near the collar


def druid_braid_gap_qa(inst):
    """Fail closed: each braid lies on the clothes. Per ring the gap is the smallest distance of its vertices to tunic, collar or mantle. The rings
    before the first one within BRAID_MAX_GAP are the free span between chin and collar; its length is limited as well."""
    mod = next(m for m in inst.mods if m.style == "druid_beard")
    rows, errors = [], []
    cfsets = pose_cframes(inst.scales, inst.lift)
    for pose in ("standing", "hold"):
        cf = cfsets[pose]
        trees = [_world_tree(cf, inst.scales, m) for m in inst.mods if m.style in ("druid_tunic", "druid_collar", "druid_mantle")]
        for kind, name, a, b, _r in BEARD_PARTS:
            if kind != "braid":
                continue
            vs = [cf[mod.part] @ vc.vmul(inst.scales[mod.part], v) for v in mod.geo.verts[a:b]]
            rings = [vs[i:i + 6] for i in range(0, len(vs) - 5, 6)]
            gaps = [min(t.find_nearest(v)[3] for t in trees for v in ring) for ring in rings]
            cens = [sum(ring, Vector()) / 6 for ring in rings]
            first = next((i for i, g in enumerate(gaps) if g <= BRAID_MAX_GAP), None)
            if first is None:
                errors.append(f"braid {name} ({pose}) never comes near the clothes: smallest gap {min(gaps):.3f}")
                continue
            free = sum((q - p).length for p, q in zip(cens[:first], cens[1:first + 1]))
            row = {"pose": pose, "braid": name, "freeSpanStuds": round(free, 3), "maxGapStuds": round(max(gaps[first:]), 3),
                   "meanGapStuds": round(sum(gaps[first:]) / len(gaps[first:]), 3), "ringsChecked": len(gaps) - first}
            rows.append(row)
            if row["maxGapStuds"] > BRAID_MAX_GAP:
                errors.append(f"braid {name} ({pose}) hangs {row['maxGapStuds']} studs off the clothes, limit {BRAID_MAX_GAP}")
            if free > BRAID_MAX_FREE:
                errors.append(f"braid {name} ({pose}) hangs free for {free:.3f} studs, limit {BRAID_MAX_FREE}")
    return {"maxGapStuds": BRAID_MAX_GAP, "maxFreeSpanStuds": BRAID_MAX_FREE, "rows": rows}, errors


JB_ACCEPT = [
    {"id": "orc-hand-wrist-ball-left", "module": "body.LeftHand.druid_open", "attachment": "LeftWristRigAttachment", "radius": 0.2},
    {"id": "orc-hand-wrist-ball-right", "module": "body.RightHand.druid_grip", "attachment": "RightWristRigAttachment", "radius": 0.2},
]
JB_REASON = {
    "orc-hand-wrist-ball": ("orc-specific: the orc hand is built around a wrist ball of r 0.12 (hands.py wrist_ball_r) which hands.py's "
                            "own check contains; the shared 0.2 half ball is wider than the orc wrist. Same finding as the hero."),
}
JB_CAPS_PATH = HERE / "orc_druid_caps.json"


def joint_ball_qa(lib, caps):
    results, errors, accepted = [], [], []
    saved = ob.JOINT_BALLS
    st = hbd.style_name("orc")
    try:
        for mid, m in sorted(lib.modules.items()):
            if m.kind != "body":
                continue
            gen, _s = vc.split_part(m.part)
            if gen == "Hand":
                table = [(m.part, m.part.replace("Hand", "") + "WristRigAttachment", 0.2, 1.0, "half-Y")]
            elif gen == "Head" or m.style == st:
                table = hbd.ball_table("orc", m.part)
            else:
                continue
            ob.JOINT_BALLS = table
            for r in ob.check_joint_balls({m.part: ob.Solid(m.geo)}):
                r = dict(r, module=mid)
                results.append(r)
                if not r["outside"]:
                    continue
                e = next((e for e in JB_ACCEPT if (e["module"], e["attachment"], e["radius"]) == (mid, r["attachment"], r["radius"])), None)
                cap = caps.get("jointBalls", {}).get(e["id"]) if e else None
                if e and cap is not None and r["outside"] <= cap:
                    accepted.append(dict(e, outside=r["outside"], samples=r["samples"], maxOutside=cap,
                                         reason=next(v for k, v in JB_REASON.items() if e["id"].startswith(k))))
                else:
                    errors.append(f"joint ball {mid} {r['attachment']} r={r['radius']} not contained ({r['outside']}/{r['samples']}), "
                                  f"no cap" if e is None or cap is None else f"joint ball {mid} {r['attachment']} {r['outside']} > cap {cap}")
    finally:
        ob.JOINT_BALLS = saved
    return results, errors, accepted


def make_pattern(e):
    toks = re.split(r"(\d+(?:\.\d+)?|~[0-9a-f]{6})", e)
    return "".join(re.escape(t) if i % 2 == 0 else (r"\d+(?:\.\d+)?" if t[0].isdigit() else "~[0-9a-f]{6}") for i, t in enumerate(toks))


GENERIC_REASONS = ("measured poke of rigid pieces", "measured in ")


def reason_ok(r):
    return isinstance(r, str) and len(r) >= 40 and not r.startswith(GENERIC_REASONS) and "TODO" not in r


def reason_errors():
    """Every accepted row needs its own specific reason (not the generic template, not empty, not a TODO); a raised cap says so."""
    errs = []
    caps = json.loads(JB_CAPS_PATH.read_text(encoding="utf-8")) if JB_CAPS_PATH.exists() else {}
    rows = [("layer", r.get("pattern", "?")[:60], r) for r in caps.get("layer", [])]
    rows += [("cross", "+".join(r["styles"]), r) for r in json.loads(CROSS_OK_PATH.read_text(encoding="utf-8"))]
    for kind, key, r in rows:
        if not reason_ok(r.get("reason")):
            errs.append(f"accepted {kind} row {key}: the reason is missing, generic or TODO")
        prev = r.get("previousCap")
        if prev is not None and r["cap"] > prev and "raised" not in r.get("reason", "").lower():
            errs.append(f"accepted {kind} row {key}: cap raised {prev} -> {r['cap']} but the reason does not justify it (say 'raised')")
    return errs


def write_caps(layer_errs, balls, cross_rec):
    """Record what the strict build measures now as capped, reasoned accepted findings (review the diff before committing)."""
    old_layer = {r["pattern"]: r for r in (json.loads(JB_CAPS_PATH.read_text(encoding="utf-8")).get("layer", []) if JB_CAPS_PATH.exists() else [])}
    old_cross = {tuple(sorted(r["styles"])): r for r in (json.loads(CROSS_OK_PATH.read_text(encoding="utf-8")) if CROSS_OK_PATH.exists() else [])}
    rows = {}
    for e in layer_errs:
        if "poke through" not in e:
            continue
        pat = make_pattern(e)
        n = int(re.match(r"[^:]*: (\d+)", e).group(1))
        row = rows.setdefault(pat, {"pattern": pat, "cap": 0, "example": re.sub(r"~[0-9a-f]{6}", "", e)})
        row["cap"] = max(row["cap"], n)
        old = old_layer.get(pat, {})
        row["reason"] = old["reason"] if reason_ok(old.get("reason")) else "TODO specific reason"
        prev = old.get("previousCap", old.get("cap"))
        if prev is not None and prev != row["cap"]:
            row["previousCap"] = prev
    jb = {r["id"] if False else e["id"]: r["outside"] for r in balls for e in JB_ACCEPT
          if (e["module"], e["attachment"], e["radius"]) == (r["module"], r["attachment"], r["radius"]) and r["outside"]}
    JB_CAPS_PATH.write_text(json.dumps({"jointBalls": jb, "layer": sorted(rows.values(), key=lambda r: r["pattern"])}, indent=1) + "\n", encoding="utf-8")
    out = []
    agg = {}
    for r in cross_rec["overlaps"]:
        if r["styles"] == [] :
            continue
        key = tuple(r["styles"])
        a = agg.setdefault(key, {"cap": 0, "poses": set(), "parts": set()})
        a["cap"] = max(a["cap"], r["triangles"])
        a["poses"].add(r["pose"])
        a["parts"] |= set(r["parts"])
    for key, a in sorted(agg.items()):
        old = old_cross.get(tuple(sorted(key)), {})
        row = {"styles": list(key), "cap": a["cap"], "reason": old["reason"] if reason_ok(old.get("reason")) else "TODO specific reason"}
        prev = old.get("previousCap", old.get("cap"))
        if prev is not None and prev != a["cap"]:
            row["previousCap"] = prev
        out.append(row)
    CROSS_OK_PATH.write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    print("WROTE caps", JB_CAPS_PATH, CROSS_OK_PATH, len(rows), len(out))


def layer_findings(errors, caps):
    """Kit layer/poke findings that the strict build accepts: regex id -> cap on the first number (vertex count)."""
    acc, rest = [], []
    table = caps.get("layer", [])
    for e in errors:
        hit = None
        for row in table if "poke through" in e else []:
            if re.fullmatch(row["pattern"], e):
                m = re.match(r"[^:]*: (\d+)", e)
                n = int(m.group(1)) if m else 0
                if n <= row["cap"]:
                    hit = dict(row, measured=n)
                break
        (acc if hit else rest).append(hit or e)
    return acc, rest


# --------------------------------------------------------------------------- build
def recipe(scar=DEFAULT_SCAR):
    body = {gen: hbd.style_name("orc") for gen in hbd.BUILDERS}
    body.update({"Head": "elder", "LeftHand": "druid_open", "RightHand": "druid_grip"})
    return {"id": "orc_druid_v1", "name": "Orc druid", "bodyType": "hero_orc", "skin": SKIN_TONE, "recolor": {}, "body": body,
            "mods": ["druid_antlers", "druid_beard", "druid_paint", "tusks_short", "druid_collar", "druid_mantle", "druid_shoulders", "druid_wraps",
                     "druid_arm_paint", "druid_robe", "druid_tunic", "druid_yoke", "druid_belt"], "scar": scar}


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="orc_druid.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--force", action="store_true")
    p.add_argument("--no-render", action="store_true")
    p.add_argument("--quick", action="store_true", help="small low-sample renders")
    p.add_argument("--write-caps", action="store_true", help="write the measured caps of the accepted findings to the two JSON tables and exit")
    p.add_argument("--report-only", action="store_true", help="print all QA findings and write nothing (no renders, no blend, no spec), exit 0")
    p.add_argument("--scar", choices=SCAR_CHOICES, default=DEFAULT_SCAR,
                   help="battle-scar variant; only the default is written to the .blend and spec, another one renders head views to a preview subdirectory")
    p.add_argument("--threads", type=int, default=4)
    return p.parse_args(argv)


def main():
    args = parse_args()
    out = Path(args.out).resolve()
    variant_run = args.scar != DEFAULT_SCAR  # a non-default scar is a preview: no blend, no spec, no caps
    if variant_run and args.write_caps:
        raise SystemExit(f"--write-caps refused for --scar {args.scar}: the caps tables describe the default scar ({DEFAULT_SCAR}) only")
    if out.exists() and not args.force and not args.report_only and not variant_run:
        raise SystemExit(f"{out} exists; refusing to overwrite (use --force for your own file)")
    caps = json.loads(JB_CAPS_PATH.read_text(encoding="utf-8")) if JB_CAPS_PATH.exists() else {}
    ok_table = load_cross_ok()
    errors0 = reason_errors() if not args.write_caps else []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system, scene.unit_settings.scale_length = "METRIC", 1.0
    scene.render.filepath = "//"
    race = heroes.RACES["orc"]
    hand_rig, hand_report = hands.build_race(race["hands"])
    errors = errors0 + [f"hands: {e}" for e in hand_report["errors"]]
    register_druid_styles()
    heroes.install_hero_rig("orc")
    heroes.register_hero_body("orc")
    ov.BODY_TYPES.clear()
    ov.BODY_TYPES["hero_orc"] = race["bodyTable"]
    ov.BODY_STYLES["Hand"]["druid_grip"] = heroes.hero_hand_builder(hand_rig["grip"])
    ov.BODY_STYLES["Hand"]["druid_open"] = heroes.hero_hand_builder(hand_rig["open"])
    ov.PREFITTED.update({("Hand", "druid_grip"), ("Hand", "druid_open")})
    ov.TONES.setdefault(SKIN_TONE, ov.TONES[SKIN_TONE])
    ov.KIT_ID, ov.SOURCE_REL = KIT_ID, SOURCE_REL
    ov.LIB_NAME, ov.VAR_NAME = "Eldoria | Orc Druid Modules", "Eldoria | Orc Druid"
    ov.FIT_SKIP.update({"druid_beard", "druid_wraps", "druid_robe", "druid_yoke", "druid_tunic", "druid_arm_paint", "druid_paint", "druid_mantle", "druid_collar", "druid_antlers", "druid_shoulders", "druid_belt"})
    install_scar(args.scar)
    rc = recipe(args.scar)
    errs = ov.validate_recipes([rc])
    if errs:
        raise SystemExit("recipe validation failed:\n" + "\n".join(errs))
    fits = ov.build_fits()
    lib = ov.Library(fits)
    ov.resolve(rc, lib)
    ov.create_library_objects(lib)
    shade_scar(lib)
    scar_rep, scar_err = scar_qa(lib, args.scar)
    errors += scar_err
    print("SCAR", json.dumps(scar_rep), "head tris", lib.modules["body.Head.elder"].geo.tris())
    errors += ov.module_qa(lib)
    balls, jb_err, jb_acc = joint_ball_qa(lib, caps)
    errors += jb_err
    for k in ("grip", "open"):
        w = hand_report["poses"][k]["wristBall"]
        if w["outside"]:
            errors.append(f"hands.py own wrist ball ({k}) not contained: {w['outside']}")
    insts, e2 = ov.assemble_all(lib, [rc])
    errors += e2
    inst = insts[0]
    poke, e3 = ov.variant_poke_qa(insts)
    layer, e4 = ov.layer_qa(insts)
    acc_layer, rest = layer_findings(e3 + e4, caps)
    errors += rest
    shape_errs, _rows = ov.module_shape_qa(lib)
    errors += shape_errs
    errors += ov.tone_selftest(insts)
    # staff
    _coll, handle, spts, sqa = bst.build(bst.ASSET_ID, reset=False)
    if not sqa["ok"]:
        errors.append(f"staff QA: {sqa['issues']}")
    pose_hold, roll, slide, tilt = solve_hold(inst, handle, inst.scales)
    HOLD_POSE["pose"] = pose_hold
    hz = [hands.h2g(v).z for v, m in zip(lib.modules["body.RightHand.druid_grip"].geo.verts, lib.modules["body.RightHand.druid_grip"].geo.mats)
          if m == ob.SKIN]
    hand_lo, hand_hi = min(hz), max(hz)
    gh = bst.PARAMS[bst.ASSET_ID]["gripHalfM"] / vc.STUD_M
    s_lo, s_hi = -hand_hi - slide, -hand_lo - slide  # hand span along the staff axis (crown +) from the nominal grip centre, studs
    staff_rep = {"holdPose": {k: list(v) for k, v in pose_hold.items()}, "castPose": {k: list(v) for k, v in CAST.items()},
                 "rollAboutAxisDeg": round(math.degrees(roll), 2), "tiltFromVerticalDeg": round(tilt, 2),
                 "slideAlongAxisStuds": round(slide, 4), "gripZoneHalfStuds": round(gh, 4),
                 "handSpanAlongAxisStuds": [round(s_lo, 4), round(s_hi, 4)],
                 "gripRadiusStuds": round(spts["gripRadiusM"] / vc.STUD_M, 4), "gripLimitStuds": bst.GRIP_LIMIT_STUDS}
    if s_lo < -gh or s_hi > gh:
        errors.append(f"hand span {s_lo:.3f}..{s_hi:.3f} along the staff leaves the grip zone +-{gh:.3f} studs")
    STAFF.update(handle=handle, roll=roll, slide=slide)
    cross_err, cross_rec = druid_cross_qa(inst, ok_table)
    errors += cross_err
    skin_rows, skin_err = druid_skin_qa(inst)
    errors += skin_err
    bead_rows, bead_err = druid_bead_qa(inst)
    errors += bead_err
    for r in bead_rows:
        print("BEADS", r)
    beard_rep, beard_err = druid_beard_qa(inst)
    errors += beard_err
    for r in beard_rep["strands"]:
        print("BEARD", " ".join(str(v) for v in r.values()))
    gap_rep, gap_err = druid_braid_gap_qa(inst)
    errors += gap_err
    for r in gap_rep["rows"]:
        print("BRAID-GAP", r)
    seat_rep, seat_err = druid_seat_qa(inst)
    errors += seat_err
    print("SEATED", len(seat_rep["pieces"]), "pieces, fewest root pairs", min((r["rootPairs"] for r in seat_rep["pieces"]), default=0))
    total = inst.tris
    if args.write_caps:
        write_caps(e3 + e4, balls, cross_rec)
        return
    for e in errors:
        print("ERROR", e)
    for e in acc_layer:
        print("ACCEPTED-LAYER", e)
    for e in jb_acc:
        print("ACCEPTED-JB", e["id"], e["outside"], "/", e["samples"], "cap", e["maxOutside"])
    print(f"DRUID tris={total} height={ov.height_studs(inst)} slide={slide:.3f} tilt={tilt:.1f} roll={math.degrees(roll):.0f}")
    for pair, n in cross_rec["measuredMaxPerStylePair"].items():
        print("MEASURED-CROSS", pair, n)
    detail = {}
    for r in cross_rec["overlaps"]:
        d = detail.setdefault(r["pair"], {})
        key = f"{r['pose']}:{'/'.join(r['parts'])}"
        d[key] = max(d.get(key, 0), r["triangles"])
    for pair, d in sorted(detail.items()):
        print("CROSS-DETAIL", pair, dict(sorted(d.items())))
    print("MODULE-TRIS", {m.id[:34]: m.geo.tris() for m in inst.mods if m.kind != "body"})
    if errors and not args.report_only:
        raise SystemExit(f"QA failed: {len(errors)} errors")
    # ---- posed instances + staff objects + renders
    if variant_run:  # preview only: head views into their own subdirectory, then return before the blend and the spec are touched
        if not args.report_only and not args.no_render:
            render_heads(inst, (REPO / args.render if args.render else REPO / PREVIEW_REL) / f"scar-{args.scar}", args)
        return
    if not args.no_render and not args.report_only:  # --report-only writes nothing, not even renders
        render_all(inst, lib, handle, roll, slide, (REPO / args.render) if args.render else REPO / PREVIEW_REL, args)
    if args.report_only:
        return
    qa = {"strict": True, "moduleErrors": errors, "acceptedLayerFindings": acc_layer, "acceptedFindings": [e for e in jb_acc],
          "pokeCheck": poke, "layerQa": layer, "crossQa": cross_rec, "skinVisibleInShoulderZone": skin_rows, "beadVisibility": bead_rows, "beardStrands": beard_rep, "braidGap": gap_rep, "seatedPieces": seat_rep, "jointBalls": balls,
          "scarQa": scar_rep, "handQa": {"errors": hand_report["errors"], "warnings": hand_report["warnings"],
                     "ownWristBall": {k: hand_report["poses"][k]["wristBall"] for k in ("grip", "open")},
                     "gripEnclosure": hand_report["poses"]["grip"].get("gripEnclosure")},
          "staffQa": dict(staff_rep, clearance="measured, fail-closed: crossQa.staff rows against crossQa.allowed caps (staff+X styles)"), "triangleTotals": {inst.id: total},
          "posesChecked": ["standing", "bent", "hold", "cast"],
          "unchecked": ["posed poke of body vertices through shells is covered only by the cross-part skin and shell overlap rows",
                        "no skinning or cloth simulation: garments are rigid per part, so bent and cast overlaps are capped, not removed",
                        "staff clearance is measured as triangle-pair overlaps of the joined staff mesh against all pieces except the right hand, "
                        "in the hold and cast pose only (crossQa.staff); other poses and animation are not checked"]}
    spec = build_spec(lib, fits, rc, insts, qa, race)
    druid_blend.save_clean(out)  # scanned temp file replaces the target only when clean; the spec is written after that
    vc.write_json(Path(args.specs) / f"{KIT_ID}.json", spec)
    print("SAVED", out)


staff_rep = {}


def build_spec(lib, fits, rc, insts, qa, race):
    spec = ov.build_spec(lib, fits, [rc], insts, qa, None)
    heroes.hero_body_spec(spec, lib, insts, race, rc)
    used = {n.partition(":")[0] for n in rc["mods"]}
    spec.update({"id": KIT_ID, "category": "character-variants", "race": "Orc", "source": SOURCE_REL,
                 "description": "Orc druid caster on the shared hero orc body: antler headpiece, braided beard with bone beads, fur collar with leaf rows, "
                                "spiral wraps, hide robe; right hand holds the druid staff. DRAFT generator output, Blender only.",
                 "generator": "tools/gen/characters/orc_druid.py (+ hero_body.py, heroes.py, hands.py, orc_variants.py)",
                 "provenance": "procedural (no external mesh or texture); body hero_body.py, hands hands.py",
                 "styles": {k: v for k, v in spec["styles"].items() if k in used},
                 "skinTones": {SKIN_TONE: spec["skinTones"][SKIN_TONE]}})
    spec["unverified"] = spec["unverified"] + ["Studio import, rig fit, animation of the posed arms", "staff attachment in Studio"]
    r = spec["recipes"][0]
    r.update({"role": "caster", "weaponClass": "staff", "weaponId": None, "arsenalId": "O15", "twoHanded": False,
              "weaponInModel": False, "scar": rc["scar"], "staff": staff_rep,
              "recipeModules": list(rc["mods"]),
              "hands": {"right": "grip pose, hands.py hand_geo unchanged", "left": "open pose, mirrored_x", "scaleApplied": [1, 1, 1]}})
    return spec


def render_heads(inst, out_dir, args):
    """Head close-ups only (front, three-quarter, side) of a scar preview; nothing else is rendered or saved."""
    k = 0.45 if args.quick else 1.0
    spp = 14 if args.quick else 48
    res = (int(1500 * k), int(1500 * k))
    heads = [o for o, m in inst.objs if m.part == "Head"]
    for o in inst.objs:
        o[0].hide_render = True
    vc.set_render_visible(heads)
    bpy.context.view_layer.update()
    lo, hi = vc.objs_bounds([o for o, m in inst.objs if m.part == "Head" and m.kind == "body"])  # the bare head: antlers and braids stay out of the framing
    for view, d in (("head-front", (0, -1, 0.04)), ("head-three-quarter", (0.7, -1, 0.15)), ("head-side", (1, -0.2, 0.04))):
        print("RENDER", vc.render_ortho(out_dir / f"{view}.png", lo, hi, d, resolution=res, samples=spp, threads=args.threads, margin=1.1))


def render_all(inst, lib, handle, roll, slide, out_dir, args):
    k = 0.45 if args.quick else 1.0
    spp = 14 if args.quick else 48
    res = (int(1500 * k), int(1500 * k))
    written = []
    col = bpy.data.collections.new("POSED")
    bpy.context.scene.collection.children.link(col)
    handle.hide_render = True
    pv = dr.preview_mesh(handle, bst.COLOR_ATTR)
    pv.hide_render = True

    def posed(pose, origin, with_staff, name, staff_slide, staff_roll):
        pi = vc.instantiate(name, inst.mods, ov.RIG, inst.scales, origin, col, prefix=name, pose=pose, base_lift=inst.lift,
                            overrides=ov.skin_overrides(inst.recipe))
        objs = [o for o, _m in pi.objs]
        if with_staff:
            cfs = vc.chain_cframes(ov.RIG, inst.scales, pose)
            m = staff_frame(cfs, inst.lift, staff_roll, staff_slide)
            so = bpy.data.objects.new(name + "-staff", pv.data)
            col.objects.link(so)
            so.matrix_world = Matrix.Translation(origin) @ vc.bl_matrix(m)
            objs.append(so)
        return pi, objs

    jobs = []
    stand_objs = [o for o, _m in inst.objs]
    for o in stand_objs:
        o.hide_render = False
    pl = vc.make_plinth(inst.origin, radius=0.6)
    bpy.context.view_layer.update()
    for view, d in (("front", (0, -1, 0.08)), ("side", (1, 0, 0.08)), ("rear", (0, 1, 0.08))):
        vc.set_render_visible(stand_objs + [pl])
        lo, hi = vc.objs_bounds(stand_objs + [pl])
        written.append(vc.render_ortho(out_dir / f"{view}.png", lo, hi, d, resolution=res, samples=spp, threads=args.threads, margin=1.08))
    heads = [o for o, m in inst.objs if m.part == "Head"]
    vc.set_render_visible(heads)
    lo, hi = vc.objs_bounds([o for o, m in inst.objs if m.part == "Head" and m.kind == "body"])  # bare head: antlers and braids stay out of the framing
    for view, d in (("head-front", (0, -1, 0.04)), ("head-three-quarter", (0.7, -1, 0.15)), ("head-side", (1, -0.2, 0.04))):
        written.append(vc.render_ortho(out_dir / f"{view}.png", lo, hi, d, resolution=res, samples=spp, threads=args.threads, margin=1.1))
    bpy.data.objects.remove(pl)
    for name, pose, org, stf, sl, view_list in (
            ("hold", HOLD_POSE["pose"], Vector((0, 40.0, 0)), True, slide, (("three-quarter", (0.8, -1, 0.3)), ("hold-side", (1, 0, 0.08)))),
            ("bent", BENT, Vector((0, 60.0, 0)), False, 0.0, (("bent", (0.8, -1, 0.3)),)),
            ("cast", CAST, Vector((0, 80.0, 0)), True, 0.0, (("cast", (0.8, -1, 0.3)),))):
        pi, objs = posed(pose, org, stf, name, sl, roll)
        plx = vc.make_plinth(org, radius=0.6)
        bpy.context.view_layer.update()
        for vname, d in view_list:
            vc.set_render_visible(objs + [plx])
            lo, hi = vc.objs_bounds(objs + [plx])
            written.append(vc.render_ortho(out_dir / f"{vname}.png", lo, hi, d, resolution=res, samples=spp, threads=args.threads, margin=1.08))
        bpy.data.objects.remove(plx)
    for w in written:
        print("RENDER", w)


if __name__ == "__main__":
    main()
