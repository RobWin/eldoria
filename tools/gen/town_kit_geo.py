"""Mesh helpers of the town kit (tools/gen/town_kit.py). Blender-embedded Python only.

Authored in STUDS (1 unit = 1 stud = 0.28 m) and written in metres by `emit`, like tools/gen/elf_kit_geo.py, whose class `P` is
reused read-only (vertex/face store, lathe, tube, box, sheet UV helpers). What is new here:

* the Greenvale exterior trim sheet (uploaded, assets/studio/trim-sheet-ids.json "Greenvale | trim sheet"): `CELL` of
  elf_kit_geo is re-filled in place with the Greenvale cell order of gv_trim.CELLS;
* every face has its own vertices (no welding): QA counts edges with more than two faces as an error, and the kit overlaps
  timber over plaster on purpose;
* a transform stack (`with p.at(matrix)`), planar UVs with a random window inside one cell (`poly`), oriented boxes and beams
  with the grain along the beam (`obox`, `beam`), extruded profiles, and the material of the Greenvale sheet.
"""
from __future__ import annotations

import math
import sys
from contextlib import contextmanager
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.geometry import tessellate_polygon

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import elf_kit_geo as EG  # noqa: E402
import gv_trim as T  # noqa: E402
import surprises_trim as ST  # noqa: E402
from elf_kit_geo import PERIOD, S, WHITE, cell_uv, rad  # noqa: E402,F401

V = Vector
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
WOOD = ("oak", "oak dark", "shutter blue")
EG.CELL.clear()
EG.CELL.update({n: i for i, n in enumerate(T.CELLS)})
GLOW = {"amber": "#FFB44A", "cold": "#CFE6F2"}


def Rz(deg):
    return Matrix.Rotation(rad(deg), 4, "Z")


def Tr(x, y, z):
    return Matrix.Translation((x, y, z))


def shade(c, k):
    return tuple(min(1.0, x * k) for x in c)


def newell(pts):
    n = V()
    for i, a in enumerate(pts):
        b = pts[(i + 1) % len(pts)]
        n += V(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
    return n


def glow_material(key):
    name = f"Greenvale | glow {key}_Neon"
    return bpy.data.materials.get(name) or C.material(name, GLOW[key], 0.4, neon=True)


class TP(EG.P):
    """EG.P with a transform stack and unwelded, planar-UV faces for the Greenvale sheet."""

    def __init__(self, name, glow=None, ao=True, seed=1, angle=38):
        super().__init__(name, glow, ao, seed, angle)
        self.M = Matrix.Identity(4)
        self._stack = []

    @contextmanager
    def at(self, m):
        self._stack.append(self.M)
        self.M = self.M @ m
        try:
            yield self
        finally:
            self.M = self._stack.pop()

    def vert(self, p, tint=WHITE, n=None):
        q = self.M @ V(p)
        if n is not None:
            n = (self.M.to_3x3() @ V(n)).normalized()
        return super().vert(q, tint, n)

    # ------------------------------------------------------------ faces
    def poly(self, pts, cell, out=None, tint=WHITE, vdir=None, dens=1.0, tints=None, nrm=None):
        """Planar polygon (any convex or simple outline). `out` fixes the winding: the face looks along `out`. UVs: one window of
        the cell, texture up along `vdir` (default: world up on walls, +Y on floors); larger than one period is scaled to fit."""
        pts = [V(p) for p in pts]
        n = newell(pts)
        if n.length < 1e-9:
            return
        n.normalize()
        if out is not None and n.dot(V(out)) < 0:
            pts.reverse()
            n = -n
            if tints:
                tints = tints[::-1]
        vd = V(vdir) if vdir is not None else (Z if abs(n.z) < 0.7 else Y)
        s = vd - n * vd.dot(n)
        if s.length < 1e-4:
            s = n.orthogonal()
        s.normalize()
        u = s.cross(n).normalized()
        A = [q.dot(u) for q in pts]
        B = [q.dot(s) for q in pts]
        ea, eb = max(A) - min(A), max(B) - min(B)
        win = PERIOD * 0.96
        k = max(1.0, ea / win, eb / win) / max(dens, 1e-3) * (1.0 if dens >= 1 else 1.0)
        span = PERIOD * k
        ou = self.rng.uniform(0.01, max(0.011, 0.99 - ea / span)) if ea / span < 0.97 else 0.01
        ov = self.rng.uniform(0.01, max(0.011, 0.99 - eb / span)) if eb / span < 0.97 else 0.01
        ids = [self.vert(q, (tints[i] if tints else tint), nrm) for i, q in enumerate(pts)]
        uv = [cell_uv(cell, ou + (a - min(A)) / span, ov + (b - min(B)) / span) for a, b in zip(A, B)]
        if len(pts) <= 4:
            self.face(ids, cell, uv)
            return
        loops = tessellate_polygon([pts])
        for i, j, l in loops:
            self.face((ids[i], ids[j], ids[l]), cell, (uv[i], uv[j], uv[l]))

    def quad(self, a, b, c, d, cell, out=None, **kw):
        self.poly([a, b, c, d], cell, out, **kw)

    # ------------------------------------------------------------ solids
    def obox(self, c, ex, ey, ez, hx, hy, hz, cell, tint=WHITE, skip=(), vdir=None, dens=1.0, taper=None):
        """Oriented box: centre c, unit axes ex/ey/ez, half sizes. `skip`: names of faces to leave out
        (+x -x +y -y +z -z in the box axes). The grain of wood runs along the longest half size."""
        c, ex, ey, ez = V(c), V(ex), V(ey), V(ez)
        if vdir is None and cell in WOOD:
            vdir = max(((hx, ex), (hy, ey), (hz, ez)), key=lambda t: t[0])[1]
        def pt(a, b, d):
            return c + ex * (a * hx) + ey * (b * hy) + ez * (d * hz)
        for name, ax, o, (ia, ib) in (("+x", ex, 1, (1, 2)), ("-x", ex, -1, (1, 2)), ("+y", ey, 1, (0, 2)), ("-y", ey, -1, (0, 2)),
                                       ("+z", ez, 1, (0, 1)), ("-z", ez, -1, (0, 1))):
            if name in skip:
                continue
            k = "xyz".index(name[1])
            quad = []
            for sa, sb in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                v = [0, 0, 0]
                v[k] = o
                v[ia] = sa
                v[ib] = sb
                quad.append(pt(*v))
            self.poly(quad, cell, ax * o, tint, vdir, dens)

    def box(self, x0, x1, y0, y1, z0, z1, cell, tint=WHITE, skip=(), vdir=None, dens=1.0):
        self.obox(V(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)), X, Y, Z, (x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2,
                  cell, tint, skip, vdir, dens)

    def beam(self, a, b, w, d, cell="oak", tint=WHITE, up=Z, skip=(), dens=1.0):
        """Square-ish beam from a to b, w wide (across, horizontal-ish) and d deep (along `up`)."""
        a, b = V(a), V(b)
        ex = (b - a)
        ln = ex.length
        ex.normalize()
        ey = up.cross(ex)
        if ey.length < 1e-3:
            ey = X.cross(ex)
        ey.normalize()
        ez = ex.cross(ey).normalized()
        self.obox((a + b) / 2, ex, ey, ez, ln / 2, w / 2, d / 2, cell, tint, skip, ex, dens)

    def extrude(self, prof, y0, y1, cell, tint=WHITE, skip=(), vdir=None, dens=1.0):
        """Profile in the x-z plane ((x, z) list, any winding, simple outline) extruded from y0 to y1; the faces at y0 look to -Y."""
        a = [V((x, y0, z)) for x, z in prof]
        b = [V((x, y1, z)) for x, z in prof]
        if "-y" not in skip:
            self.poly(a, cell, -Y, tint, vdir, dens)
        if "+y" not in skip:
            self.poly(b, cell, Y, tint, vdir, dens)
        cen = sum((q for q in a), V()) / len(a)
        for i in range(len(a)):
            j = (i + 1) % len(a)
            q = [a[i], a[j], b[j], b[i]]
            mid = (a[i] + a[j]) / 2 - cen
            self.poly(q, cell, V((mid.x, 0, mid.z)), tint, vdir, dens)

    def prism(self, prof, z0, z1, cell, tint=WHITE, skip=(), vdir=None, dens=1.0):
        """Outline in the x-y plane extruded from z0 to z1."""
        a = [V((x, y, z0)) for x, y in prof]
        b = [V((x, y, z1)) for x, y in prof]
        if "-z" not in skip:
            self.poly(a, cell, -Z, tint, vdir, dens)
        if "+z" not in skip:
            self.poly(b, cell, Z, tint, vdir, dens)
        cen = sum((q for q in a), V()) / len(a)
        for i in range(len(a)):
            j = (i + 1) % len(a)
            mid = (a[i] + a[j]) / 2 - cen
            self.poly([a[i], a[j], b[j], b[i]], cell, V((mid.x, mid.y, 0)), tint, vdir, dens)

    def ring_poly(self, r, n, z, start=0.0):
        return [V((r * math.cos(rad(start + 360.0 * i / n)), r * math.sin(rad(start + 360.0 * i / n)), z)) for i in range(n)]

    def revolve(self, prof, sides, cell, tint=WHITE, start=0.0, m=None, smooth_cell=None):
        """Lathe of (r, z) points, shared vertices (smooth)."""
        self.lathe(prof, sides, cell, tint, m, start)

    # ------------------------------------------------------------ write
    def emit(self, a, occluder):
        name = f"{a.name} | {self.name}"
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        uv = bm.loops.layers.uv.new("UVMap")
        layer = bm.verts.layers.float_color.new("Col")
        vs = [bm.verts.new(p * S) for p in self.co]
        for idx, cell, uvs in self.faces:
            try:
                f = bm.faces.new([vs[i] for i in idx])
            except ValueError:
                continue
            f.smooth = True
            if self.glow:
                continue
            f.normal_update()
            if uvs is None:
                old, T.PERIOD_M = T.PERIOD_M, PERIOD * S
                T._assign_uv(f, uv, EG.CELL[cell], f.normal)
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
        me.materials.append(glow_material(self.glow) if self.glow else ST.Sheet("hum", False).material())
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


# ================================================================ shared shapes
def tile_face(p, A, B, C, D, rows, cols, nrm, cell="roof red", lip=0.36, rng=None, tint=(1.0, 1.0, 1.0), jitter=0.14):
    """Red tiles on a quad face: A bottom left, B bottom right, C top right, D top left (seen from outside, `nrm` points out).
    Each row is a strip that rises by `lip` at its lower edge (the visible edge of the tile) and is tucked under the next row."""
    rng = rng or p.rng
    nrm = V(nrm).normalized()

    def pt(t, u, off):
        lo = A.lerp(D, t)
        hi = B.lerp(C, t)
        return lo.lerp(hi, u) + nrm * off
    for r in range(rows):
        t0, t1 = r / rows, (r + 1) / rows
        for c in range(cols):
            u0, u1 = c / cols, (c + 1) / cols
            k = 1.0 + rng.uniform(-jitter, jitter * 0.6)
            tt = (tint[0] * k, tint[1] * k * 0.97, tint[2] * k * 0.95)
            lf = lip * rng.uniform(0.8, 1.15)
            q = [pt(t0, u0, lf), pt(t0, u1, lf), pt(t1, u1, 0.0), pt(t1, u0, 0.0)]
            q = _dedupe(q)
            if len(q) >= 3:
                p.poly(q, cell, nrm, tt, vdir=(pt(1, 0.5, 0) - pt(0, 0.5, 0)))
            r_ = _dedupe([pt(t0, u0, 0.0), pt(t0, u1, 0.0), pt(t0, u1, lf), pt(t0, u0, lf)])
            if len(r_) >= 3:
                p.poly(r_, cell, -(pt(1, 0.5, 0) - pt(0, 0.5, 0)), shade(tt, 0.78))


def _dedupe(pts):
    out = []
    for q in pts:
        if not out or (q - out[-1]).length > 1e-4:
            out.append(q)
    if len(out) > 1 and (out[0] - out[-1]).length < 1e-4:
        out.pop()
    return out


def arch_pts(cx, cz, r, n=10):
    """Half circle from the left springing to the right springing, (x, z)."""
    return [(cx - r * math.cos(math.pi * i / n), cz + r * math.sin(math.pi * i / n)) for i in range(n + 1)]


def cloth(p, w, h, cell, origin, nx=3, ny=8, wave=0.35, phase=0.0, tint=WHITE, swallow=0.0, side=1.0, normal_out=-1):
    """Hanging cloth in the x-z plane (top edge at z = origin.z, hangs down), facing -Y (normal_out = -1) with a gentle wave in y.
    Two layers (front and back) so it reads from both sides. `swallow`: depth of the V cut at the bottom."""
    o = V(origin)
    grid = []
    for j in range(ny + 1):
        row = []
        for i in range(nx + 1):
            u, v = i / nx, j / ny
            y = wave * math.sin(phase + v * 5.2 + u * 1.6) * (0.25 + 0.75 * v)
            z = -h * v
            if swallow and v > 0.0:
                cut = swallow * h * max(0.0, 1 - abs(u - 0.5) * 2) * v ** 2
                z += cut
            row.append(o + V((w * (u - 0.5), y, z)))
        grid.append(row)
    for j in range(ny):
        for i in range(nx):
            q = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
            p.poly(q, cell, V((0, -1, 0)), tint, vdir=Z)
            p.poly([q[0] + V((0, 0.08, 0)), q[1] + V((0, 0.08, 0)), q[2] + V((0, 0.08, 0)), q[3] + V((0, 0.08, 0))], cell, V((0, 1, 0)), shade(tint, 0.82), vdir=Z)
