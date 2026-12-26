"""Mesh and trim-sheet helpers of the elf tree-house kit (tools/gen/elf_kit.py). Blender-embedded Python only.

Everything here is authored in STUDS and written in metres (x 0.28), because gv_lib.finalize works in metres and scales the
result back to studs on save. One P = one mesh = one material: the shared Silverwood trim sheet, or one flat glow colour.
Reused read-only: common.py (bmesh builders), gv_trim (face UV layout, vertex-colour AO), realm_trim (cell lookup),
surprises_trim.Sheet (material of the Silverwood sheet).
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import gv_lib as L  # noqa: E402
import gv_trim as T  # noqa: E402
import realm_trim as R  # noqa: E402
import surprises_trim as ST  # noqa: E402

V = Vector
S = 0.28
PERIOD = 16.0
WHITE = (1.0, 1.0, 1.0)
CELL = {name: R.cell_index("silverwood", name) for name in R.EXTERIOR_CELLS["silverwood"]}
GLOW = {"amber": "#FFB44A", "silver": "#CFE6F2"}


def rad(d):
    return math.radians(d)


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def curve(ctrl, n):
    """Catmull-Rom through the control points, n + 1 samples."""
    c = [V(p) for p in ctrl]
    c = [c[0] * 2 - c[1]] + c + [c[-1] * 2 - c[-2]]
    segs = len(c) - 3
    out = []
    for i in range(n + 1):
        f = i / n * segs
        k = min(int(f), segs - 1)
        t = f - k
        p0, p1, p2, p3 = c[k:k + 4]
        out.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                          + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t))
    return out


def cell_uv(cell, u, v):
    """u to the right, v up, both 0..1 inside the periodic core of a cell."""
    i = CELL[cell]
    px = (i % 4) * T.CELL + T.GUTTER + max(0.0, min(1.0, u)) * T.CORE
    py = (i // 4) * T.CELL + T.GUTTER + (1.0 - max(0.0, min(1.0, v))) * T.CORE
    return (px / T.SHEET, 1.0 - py / T.SHEET)


class P:
    """One mesh in studs: vertices with tint and optional normal, faces with a cell and optional explicit UVs."""

    def __init__(self, name, glow=None, ao=True, seed=1, angle=38):
        self.name, self.glow, self.ao, self.angle = name, glow, ao, angle
        self.co, self.tint, self.nrm, self.faces = [], [], [], []
        self.rng = random.Random(seed)

    def tris(self):
        return sum(len(f[0]) - 2 for f in self.faces)

    def vert(self, p, tint=WHITE, n=None):
        self.co.append(V(p))
        self.tint.append(tint)
        self.nrm.append(n)
        return len(self.co) - 1

    def face(self, idx, cell, uvs=None):
        self.faces.append((tuple(idx), cell, uvs))

    def add_bm(self, bm, cell, tint=WHITE, m=None, bevel=0.0, recalc=True):
        """Append a closed bmesh piece; UVs come from the planar box projection."""
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        if recalc:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if bevel:
            C._bevel(bm, bevel)
        ng = [f for f in bm.faces if len(f.verts) > 4]
        if ng:
            bmesh.ops.triangulate(bm, faces=ng)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-4)
        ng = [f for f in bm.faces if len(f.verts) > 4]
        if ng:
            bmesh.ops.triangulate(bm, faces=ng)
        if m is not None:
            bm.transform(m)
        base = len(self.co)
        bm.verts.index_update()
        for v in bm.verts:
            self.vert(v.co.copy(), tint)
        for f in bm.faces:
            self.face([base + v.index for v in f.verts], cell)
        bm.free()

    # ------------------------------------------------------------ solids
    def box(self, size, loc, cell, tint=WHITE, rot=(0, 0, 0), bevel=0.08):
        self.add_bm(C.bm_box(size), cell, tint, C.xform(loc, rot), min(bevel, 0.3 * min(size)))

    def plate(self, outline, thick, cell, tint=WHITE, m=None, axis="Y", bevel=0.0):
        self.add_bm(C.bm_slab(outline, thick, axis), cell, tint, m, bevel)

    def lathe(self, profile, sides, cell, tint=WHITE, m=None, start=0.0):
        self.add_bm(C.bm_lathe(profile, sides, start), cell, tint, m)

    # ------------------------------------------------------------ sweeps
    def _uwin(self, cell, width):
        """u window for a strip; on the timber cell it stays inside one board so no board gap crosses a beam."""
        if cell == "birch timber":
            k = self.rng.randrange(8)
            return (k * 30 + 5) / 240, (k * 30 + 25) / 240
        w = min(0.9, max(0.08, width / PERIOD))
        o = self.rng.uniform(0.0, 1.0 - w)
        return o, o + w

    def _rings(self, rings, cell, tints, seg, dens=1.0, closed_u=True, cap=True):
        """rings of equal length; grain along the sweep, mirrored u so there is no seam."""
        n = len(rings[0])
        if cell == "birch timber":                      # a beam uses one narrow board: the grain has to be as dense along it
            dens *= 1.8
        circ = max(sum((V(r[k]) - V(r[(k + 1) % n])).length for k in range(n)) for r in rings)
        u0, u1 = self._uwin(cell, circ / 2 * dens)
        per = max(1, round(PERIOD / max(seg * dens, 1e-3)))
        off = self.rng.randrange(per)
        ids = [[self.vert(p, tints[i]) for p in r] for i, r in enumerate(rings)]

        def u(k):
            k, h = k % n, n // 2                            # rises over the first half, falls over the rest: never flat
            return lerp(u0, u1, k / h if k <= h else (n - k) / (n - h))
        for i in range(len(rings) - 1):
            q = (i + off) % per
            v0, v1 = q / per, (q + 1) / per
            for k in range(n):
                j = (k + 1) % n
                self.face((ids[i][k], ids[i][j], ids[i + 1][j], ids[i + 1][k]), cell,
                          (cell_uv(cell, u(k), v0), cell_uv(cell, u(k + 1), v0), cell_uv(cell, u(k + 1), v1), cell_uv(cell, u(k), v1)))
        if cap:
            for ring, i, flip in ((ids[0], 0, True), (ids[-1], -1, False)):
                pts = rings[i]
                c = sum((V(p) for p in pts), V()) / n
                m = self.vert(c, tints[i])
                uc = cell_uv(cell, (u0 + u1) / 2, 0.5)
                for k in range(n):
                    j = (k + 1) % n
                    tri = (ring[j], ring[k], m) if flip else (ring[k], ring[j], m)
                    self.face(tri, cell, (cell_uv(cell, u0, 0.47), cell_uv(cell, u1, 0.47), uc))

    def tube(self, pts, radii, sides=6, cell="root bark", tint=WHITE, dens=1.0, knots=0.0, squash=None, side=None):
        """Round branch. radii: float or list. knots: radius noise. squash: (a, b) factors along side / across it."""
        pts = [V(p) for p in pts]
        n = len(pts)
        rs = list(radii) if isinstance(radii, (list, tuple)) else [radii] * n
        frames = _frames(pts, side)
        rings = []
        for i, (p, (_t, a, b)) in enumerate(zip(pts, frames)):
            ring = []
            for k in range(sides):
                th = 2 * math.pi * k / sides
                r = rs[i] * (1 + (self.rng.uniform(-knots, knots) if knots else 0))
                fa, fb = squash or (1, 1)
                ring.append(p + a * (r * fa * math.cos(th)) + b * (r * fb * math.sin(th)))
            rings.append(ring)
        seg = sum((q - p).length for p, q in zip(pts, pts[1:])) / (n - 1)
        self._rings(rings, cell, [tint] * n, seg, dens)

    def sweep(self, pts, w, h, cell="birch timber", tint=WHITE, side=None, chamfer=0.22, dens=1.0):
        """Rectangular (chamfered) beam along pts; w across `side`, h across the other axis; both may be lists."""
        pts = [V(p) for p in pts]
        n = len(pts)
        ws = list(w) if isinstance(w, (list, tuple)) else [w] * n
        hs = list(h) if isinstance(h, (list, tuple)) else [h] * n
        frames = _frames(pts, side)
        rings = []
        for p, (_t, a, b), wi, hi in zip(pts, frames, ws, hs):
            x, y = wi / 2, hi / 2
            c = min(x, y) * 2 * chamfer
            prof = [(-x, -y), (x, -y), (x, y), (-x, y)] if chamfer <= 0 else \
                [(-x + c, -y), (x - c, -y), (x, -y + c), (x, y - c), (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c)]
            rings.append([p + a * u + b * v for u, v in prof])
        seg = sum((q - p).length for p, q in zip(pts, pts[1:])) / (n - 1)
        self._rings(rings, cell, [tint] * n, seg, dens)

    def scroll(self, centre, r, turns, start, ax, ay, w, cell="birch timber", tint=WHITE, steps=14, sides=4):
        """Spiral volute in the plane ax / ay, running inwards from radius r; w = thickness at the outside."""
        pts, rs = [], []
        ax, ay, centre = V(ax), V(ay), V(centre)
        for i in range(steps + 1):
            t = i / steps
            a = rad(start) + turns * 2 * math.pi * t
            q = r * (1 - 0.86 * t)
            pts.append(centre + ax * (q * math.cos(a)) + ay * (q * math.sin(a)))
            rs.append(w / 2 * (1 - 0.45 * t))
        self.tube(pts, rs, sides, cell, tint, 2.0, side=ax.cross(ay))
        return pts[0]

    def tendril(self, start, lead, centre, r, turns, ax, ay, w, cell="birch timber", tint=WHITE, sides=5, spiral=12):
        """A stem that leaves `start` in direction `lead` and rolls up around `centre` without a kink."""
        ax, ay, centre, start = V(ax), V(ay), V(centre), V(start)
        sg = 1 if turns > 0 else -1
        best = None
        for d in range(0, 360, 15):                     # entry angle whose tangent faces away from the start
            q = centre + ax * (r * math.cos(rad(d))) + ay * (r * math.sin(rad(d)))
            tg = (ay * math.cos(rad(d)) - ax * math.sin(rad(d))) * sg
            way = q - start
            score = way.normalized().dot(tg) if way.length > 1e-6 else -1
            if best is None or score > best[0]:
                best = (score, d, q, tg)
        _s, d0, q0, tg = best
        ln = (q0 - start).length
        pts = []
        p1, p2 = start + V(lead).normalized() * ln * 0.35, q0 - tg * ln * 0.35
        for i in range(6):
            t = i / 6
            pts.append(start * (1 - t) ** 3 + p1 * (3 * t * (1 - t) ** 2) + p2 * (3 * t * t * (1 - t)) + q0 * t ** 3)
        for i in range(spiral + 1):
            t = i / spiral
            a = rad(d0) + turns * 2 * math.pi * t
            q = r * (1 - 0.84 * t)
            pts.append(centre + ax * (q * math.cos(a)) + ay * (q * math.sin(a)))
        n = len(pts) - 1
        self.tube(pts, [w / 2 * (1 - 0.6 * i / n) for i in range(n + 1)], sides, cell, tint, 1.5, side=ax.cross(ay))

    def leaf(self, base, ax, nr, ln, wd, cell, tint, u=0.3, v=0.3, cen=None, fine=False):
        """One folded leaf, lit softly: the normal leans away from `cen`. Two triangles; fine = four, rounder, small texture window."""
        ax = V(ax).normalized()
        nr = V(nr) - ax * V(nr).dot(ax)
        nr = nr.normalized() if nr.length > 1e-4 else ax.orthogonal().normalized()
        side = ax.cross(nr)
        base = V(base)
        rows = ((0.0, 0.0, 0.0), (0.30, 0.46, -0.10), (0.66, 0.36, -0.12), (1.0, 0.0, -0.18), (0.66, -0.36, -0.12), (0.30, -0.46, -0.10)) if fine \
            else ((0.0, 0.0, 0.0), (0.42, 0.5, -0.07), (1.0, 0.0, -0.12), (0.42, -0.5, -0.07))
        k = 0.35 if fine else 1.0
        ids, uv = [], []
        for i, (a, b, c) in enumerate(rows):
            x = base + ax * (ln * a) + side * (wd * b) + nr * (ln * c)
            m = 0.72 if i == 0 else 1.0
            ids.append(self.vert(x, tuple(min(1, q * m) for q in tint), nr * 0.5 + (x - cen).normalized() * 0.6 if cen is not None else nr))
            uv.append(cell_uv(cell, u + k * (0.09 + 0.18 * b), v + k * 0.25 * a))
        fans = ((0, 1, 5), (1, 2, 4), (1, 4, 5), (2, 3, 4)) if fine else ((0, 1, 2), (0, 2, 3))
        for t in fans:
            self.face([ids[i] for i in t], cell, tuple(uv[i] for i in t))

    def board(self, size, m, cell="birch timber", tint=WHITE, grain=0, bevel=0.08):
        """Bevelled board with the grain along local axis `grain` (0 or 1), drawn from a single board of the sheet."""
        bm = C.bm_box(size)
        C._bevel(bm, min(bevel, 0.3 * min(size)))
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        k, v0 = self.rng.randrange(8), self.rng.uniform(0, 0.3)
        o, ln = 1 - grain, size[grain]
        dens = min(1.5, 0.68 * PERIOD / ln)
        bm.verts.index_update()
        base = len(self.co)
        loc = [v.co.copy() for v in bm.verts]
        for c in loc:
            self.vert(m @ c, tint)
        for f in bm.faces:
            uv = []
            for v in f.verts:
                c = loc[v.index]
                w = (c[o] / size[o] + 0.5) if abs(f.normal[o]) < 0.7 else (c.z / size[2] + 0.5)
                a = (k * 30 + 4 + 22 * w) / 240 if cell == "birch timber" else ((k % 5) * 40 + 10 + 34 * w) / 240
                uv.append(cell_uv(cell, a, v0 + (c[grain] + ln / 2) / PERIOD * dens))
            self.face([base + v.index for v in f.verts], cell, uv)
        bm.free()

    def leaf_plate(self, base, axis, nrm, length, width, cell="gold leaf trim", tint=WHITE, thick=0.12):
        """Solid carved leaf (ornament), folded along the midrib."""
        a = V(axis).normalized()
        n = (V(nrm) - a * V(nrm).dot(a)).normalized()
        s = a.cross(n)
        b = V(base)
        rows = [(0.0, 0.10), (0.25, 0.75), (0.45, 1.0), (0.75, 0.55), (1.0, 0.03)]
        rings = []
        for t, w in rows:
            c = b + a * (length * t) + n * (0.16 * length * math.sin(t * 2.6))
            hw = width / 2 * w
            rings.append([c - s * hw - n * (0.18 * hw), c + n * (thick / 2), c + s * hw - n * (0.18 * hw), c - n * (thick / 2 + 0.05 * hw)])
        self._rings(rings, cell, [tint] * len(rings), length / 4, 2.0)

    # ------------------------------------------------------------ write
    def emit(self, a, occluder):
        name = f"{a.name} | {self.name}"
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        uv = bm.loops.layers.uv.new("UVMap")
        layer = bm.verts.layers.float_color.new("Col")      # before the vertices: adding a layer invalidates them
        vs = [bm.verts.new(p * S) for p in self.co]
        for idx, cell, uvs in self.faces:
            f = bm.faces.new([vs[i] for i in idx])
            f.smooth = True
            if self.glow:
                continue
            f.normal_update()
            if uvs is None:
                old, T.PERIOD_M = T.PERIOD_M, PERIOD * S
                T._assign_uv(f, uv, CELL[cell], f.normal)
                T.PERIOD_M = old
            else:
                for lp, q in zip(f.loops, uvs):
                    lp[uv].uv = q
        bm.normal_update()
        if not self.glow:
            if self.ao:
                T._vertex_colors(None, bm, occluder, T._fib_dirs(14))
            else:
                for v in vs:
                    v[layer] = (1, 1, 1, 1)
            for v, t in zip(vs, self.tint):
                c = v[layer]
                v[layer] = (c[0] * t[0], c[1] * t[1], c[2] * t[2], 1.0)
        bm.to_mesh(me)
        bm.free()
        me.materials.append(glow_material(self.glow) if self.glow else ST.Sheet("elf", False).material())
        me.shade_smooth()
        me.set_sharp_from_angle(angle=rad(self.angle))
        if any(n is not None for n in self.nrm):
            corner = [tuple(c.vector) for c in me.corner_normals]
            for i, lp in enumerate(me.loops):
                n = self.nrm[lp.vertex_index]
                if n is not None:
                    corner[i] = tuple(V(n).normalized())
            me.normals_split_custom_set(corner)
        o = bpy.data.objects.new(name, me)
        a.collection.objects.link(o)
        o.parent = a.root
        o.matrix_parent_inverse = Matrix.Identity(4)
        a.objects.append(o)
        return o


def occluder_of(parts):
    verts, polys = [], []
    for p in parts:
        if p.glow:
            continue
        base = len(verts)
        verts += [c * S for c in p.co]
        polys += [tuple(base + i for i in f[0]) for f in p.faces]
    return BVHTree.FromPolygons(verts, polys, epsilon=1e-5) if polys else None


def glow_material(key):
    name = f"Silverwood | glow {key}_Neon"
    return bpy.data.materials.get(name) or C.material(name, GLOW[key], 0.4, neon=True)


def _frames(pts, side=None):
    out = []
    prev = V(side) if side is not None else None
    for i in range(len(pts)):
        t = pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]
        t = t.normalized() if t.length > 1e-9 else V((0, 0, 1))
        if prev is None:
            prev = t.cross(V((0, 0, 1)) if abs(t.z) < 0.9 else V((1, 0, 0)))
        ref = V(side) if side is not None else prev
        a = ref - t * ref.dot(t)
        if a.length < 1e-3:
            a = prev - t * prev.dot(t)
        a = a.normalized() if a.length > 1e-6 else t.orthogonal().normalized()
        prev = a
        out.append((t, a, t.cross(a).normalized()))
    return out
