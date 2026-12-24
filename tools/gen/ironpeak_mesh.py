"""Mesh, trim-sheet and render helpers shared by dwarf_kit.py and backdrop_peaks.py (Blender's bundled Python only).

Builders author in STUDS (1 unit = 1 stud, x right, y into the mountain, z up; front = -Y). `Mesh.to_object` writes metres,
because gv_lib.finalize runs its QA in metres and scales the saved file back to studs.

Trim sheet: the uploaded ironpeak-trim (tools/gen/realm_trim.py). Two ways to use a cell:
  tile  - whole 240 px core, faces cut on the period planes (masonry, rock, flagstone, metal);
  patch - a rectangle inside a cell, every face fitted into it (small metal parts).
The exterior sheet has no smooth carved stone. That comes from the uploaded ironpeak-interior-trim ("plaster wall": plain weathered grey
stone). Faces of the two sheets are split into sibling meshes with the same pivot, so every mesh keeps one material.
"""
from __future__ import annotations

import json
import math
import random
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
import gv_trim as T  # noqa: E402
import realm_trim as R  # noqa: E402
import surprises_trim as ST  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
STUD = 0.28
REALM = "ironpeak"
CORE, CELL, GUT, SHEET = T.CORE, T.CELL, T.GUTTER, T.SHEET

# name -> (cell label, period in studs, interior sheet?) for tiling surfaces
TILE = {
    "ashlar": ("grey ashlar", 16.0, False), "ashlar dark": ("ashlar dark", 16.0, False), "flagstone": ("flagstone", 16.0, False),
    "iron": ("iron forged", 16.0, False),
    "stone light": ("plaster wall", 12.0, True), "stone mid": ("plaster wall", 12.0, True), "stone dark": ("plaster wall", 12.0, True),
    "rock": ("plaster wall", 18.0, True),       # cliffs: same stone as the carving, faces are never cut
}
# name -> (x0, y0, x1, y1 in sheet pixels from the top left, texels per stud, interior sheet?)
PATCH = {
    "gold plain": ((780, 300, 1010, 340), 10.0, False), "iron plain": ((140, 560, 250, 605), 8.0, False),
}
# tone by vertex colour (the pieces must also read without it)
TONE = {"stone light": 1.0, "stone mid": 0.80, "stone dark": 0.55}


def interior(name):
    return (TILE.get(name) or PATCH.get(name) or (0, 0, False))[2]


def lerp(a, b, t):
    return a + (b - a) * t


def vnoise(x, y, z, seed=0):
    """Value noise in -1..1 (trilinear, smoothstep)."""
    xi, yi, zi = math.floor(x), math.floor(y), math.floor(z)
    fx, fy, fz = x - xi, y - yi, z - zi
    fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)

    def h(i, j, k):
        n = (i * 374761393 + j * 668265263 + k * 2147483647 + seed * 1274126177) & 0xFFFFFFFF
        n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
        return ((n ^ (n >> 16)) & 0xFFFF) / 32767.5 - 1.0
    v = 0.0
    for i, wx in ((xi, 1 - fx), (xi + 1, fx)):
        for j, wy in ((yi, 1 - fy), (yi + 1, fy)):
            for k, wz in ((zi, 1 - fz), (zi + 1, fz)):
                v += wx * wy * wz * h(i, j, k)
    return v


def fbm(x, y, z, seed=0, octaves=4):
    a, s, n = 0.5, 0.0, 1.0
    for o in range(octaves):
        s += a * vnoise(x * n, y * n, z * n, seed + o * 17)
        a *= 0.5
        n *= 2.03
    return s


# ------------------------------------------------------------------ mesh accumulation
class Mesh:
    """One output MeshPart: a bmesh in studs whose faces carry a surface name."""

    def __init__(self, name, role="structure", note=""):
        self.name, self.role, self.note = name, role, note
        self.bm = bmesh.new()
        self.tag = self.bm.faces.layers.int.new("surf")
        self.names = []

    def surf(self, name):
        if name not in TILE and name not in PATCH and name != "glow":
            raise SystemExit(f"unknown surface {name}")
        if name not in self.names:
            self.names.append(name)
        return self.names.index(name)

    def add(self, bm, surf, matrix=None, closed=None, face=(0, -1, 0)):
        """Merge bm. Closed shells are oriented by volume, open ones so that their flux points along `face`."""
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        bmesh.ops.dissolve_degenerate(bm, dist=1e-4, edges=bm.edges)
        if closed is None:
            closed = all(len(e.link_faces) == 2 for e in bm.edges)
        big = [f for f in bm.faces if len(f.verts) > 4]
        if big:
            bmesh.ops.triangulate(bm, faces=big)
        bm.normal_update()
        if closed:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        elif sum((f.normal * f.calc_area()).dot(Vector(face)) for f in bm.faces) < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        if matrix is not None:
            bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
            if matrix.determinant() < 0:
                bmesh.ops.reverse_faces(bm, faces=bm.faces)
        k = self.surf(surf) if isinstance(surf, str) else None
        vm = {v: self.bm.verts.new(v.co) for v in bm.verts}
        for f in bm.faces:
            try:
                nf = self.bm.faces.new([vm[v] for v in f.verts])
            except ValueError:
                continue
            nf[self.tag] = k if k is not None else self.surf(surf(f))
        bm.free()
        return self

    # ---- primitives
    def box(self, x0, x1, y0, y1, z0, z1, surf, chamfer=0.0, rot=None, drop=()):
        """Axis box; rot = (rx, ry, rz) degrees about its centre; drop = faces to leave out, e.g. ('back', 'bottom')."""
        size = Vector((x1 - x0, y1 - y0, z1 - z0))
        c = Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
        bm = L.C.bm_box(size)
        bm.normal_update()
        axes = {"back": (0, 1, 0), "front": (0, -1, 0), "bottom": (0, 0, -1), "top": (0, 0, 1), "left": (-1, 0, 0), "right": (1, 0, 0)}
        if chamfer > 0:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(chamfer, 0.45 * min(size)), offset_type="OFFSET", segments=1,
                            profile=0.5, affect="EDGES", clamp_overlap=True)
            bm.normal_update()
        dead = [f for f in bm.faces if any(f.normal.dot(Vector(axes[d])) > 0.95 for d in drop)]
        # orient before faces are dropped (an open box has no volume)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if dead:
            bmesh.ops.delete(bm, geom=dead, context="FACES")
        self._raw(bm, surf, L.C.xform(c, rot or (0, 0, 0)))
        return self

    def _raw(self, bm, surf, matrix=None):
        """Merge an already oriented bmesh."""
        big = [f for f in bm.faces if len(f.verts) > 4]
        if big:
            bmesh.ops.triangulate(bm, faces=big)
        if matrix is not None:
            bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
        k = self.surf(surf)
        vm = {v: self.bm.verts.new(v.co) for v in bm.verts}
        for f in bm.faces:
            try:
                self.bm.faces.new([vm[v] for v in f.verts])[self.tag] = k
            except ValueError:      # folded sliver left by the simplifier
                pass
        bm.free()

    def relief(self, outline, y, height, chamfer, surf, side=None, matrix=None, cap=True):
        """Raised (height > 0, towards -Y) or sunk panel: outline [(x, z)] CCW seen from the front, chamfered rim, open back."""
        inner = offset_poly(outline, -abs(chamfer)) if chamfer else outline
        bm = bmesh.new()
        a = [bm.verts.new((x, y, z)) for x, z in outline]
        mid = [bm.verts.new((x, y - height + (abs(chamfer) if height > 0 else 0.0) * 0.999, z)) for x, z in outline] if height > 0 and height > abs(chamfer) + 0.02 else a
        b = [bm.verts.new((x, y - height, z)) for x, z in inner]
        n = len(outline)
        rim = []
        for p, q in ((a, mid), (mid, b)):
            if p is q:
                continue
            for i in range(n):
                j = (i + 1) % n
                rim.append(bm.faces.new((p[i], p[j], q[j], q[i])))
        if cap:
            bm.faces.new(b)
        self.add(bm, surf, matrix, closed=False)
        return self

    def sweep(self, path, profile, surf, closed=False, caps=True, face=(0, -1, 0), matrix=None):
        """Sweep profile [(offset, y)] along path [(x, z)]; offset is to the LEFT of the walking direction, mitred."""
        n = len(path)
        pts = [Vector((p[0], p[1])) for p in path]
        norm = []
        for i in range(n):
            if closed:
                a, b = pts[i] - pts[i - 1], pts[(i + 1) % n] - pts[i]
            else:
                a = pts[i] - pts[i - 1] if i else pts[1] - pts[0]
                b = pts[i + 1] - pts[i] if i < n - 1 else pts[-1] - pts[-2]
            a, b = a.normalized(), b.normalized()
            na, nb = Vector((-a.y, a.x)), Vector((-b.y, b.x))
            m = (na + nb)
            m = m.normalized() if m.length > 1e-6 else na
            norm.append(m / max(0.35, m.dot(na)))
        bm = bmesh.new()
        rings = [[bm.verts.new((pts[i].x + norm[i].x * o, y, pts[i].y + norm[i].y * o)) for o, y in profile] for i in range(n)]
        for i in range(n if closed else n - 1):
            A, B = rings[i], rings[(i + 1) % n]
            for k in range(len(profile) - 1):
                bm.faces.new((A[k], B[k], B[k + 1], A[k + 1]))
        if caps and not closed and len(profile) > 2:
            for r in (rings[0], rings[-1]):
                try:
                    bm.faces.new(r)
                except ValueError:
                    pass
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        self.add(bm, surf, matrix, closed=False, face=face)
        return self

    def rib(self, path, width, height, y, surf, closed=False, caps=True, matrix=None):
        """Raised angular band (trapezoid section) lying on the plane y."""
        w, t = width / 2, width / 2 * 0.55
        return self.sweep(path, [(w, y), (t, y - height), (-t, y - height), (-w, y)], surf, closed, caps, matrix=matrix)

    def loft(self, sections, surf, cap=(True, True), matrix=None):
        """sections [(z, [(x, y)])] with equal counts; closed unless a cap is left out."""
        bm = bmesh.new()
        rings = [[bm.verts.new((x, y, z)) for x, y in pts] for z, pts in sections]
        L.C._bridge(bm, rings, cap[0], cap[1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.normal_update()
        c = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
        if sum(f.calc_area() * f.normal.dot(f.calc_center_median() - c) for f in bm.faces) < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        self._raw(bm, surf, matrix)
        return self

    def ngon_prism(self, sides, levels, surf, cap=(True, True), start=0.0, at=(0, 0), matrix=None):
        """levels [(z, across-flats width)]"""
        k = 1 / math.cos(math.pi / sides)
        secs = []
        for z, w in levels:
            r = w / 2 * k
            secs.append((z, [(at[0] + r * math.cos(math.radians(start) + 2 * math.pi * i / sides),
                              at[1] + r * math.sin(math.radians(start) + 2 * math.pi * i / sides)) for i in range(sides)]))
        return self.loft(secs, surf, cap, matrix)

    def from_object(self, obj, surf, free=True):
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.transform(obj.matrix_world)
        if callable(surf):
            self.add(bm, surf, closed=False if any(len(e.link_faces) == 1 for e in bm.edges) else True)
        else:
            self._raw(bm, surf)
        if free:
            me = obj.data
            bpy.data.objects.remove(obj)
            bpy.data.meshes.remove(me)
        return self


def offset_poly(poly, d):
    """Offset a CCW polygon outwards by d (negative = inwards), mitred."""
    n = len(poly)
    out = []
    for i in range(n):
        p, a, b = Vector(poly[i]), Vector(poly[i - 1]), Vector(poly[(i + 1) % n])
        e1, e2 = (p - a).normalized(), (b - p).normalized()
        n1, n2 = Vector((e1.y, -e1.x)), Vector((e2.y, -e2.x))
        m = n1 + n2
        m = m.normalized() if m.length > 1e-6 else n1
        q = p + m * (d / max(0.3, m.dot(n1)))
        out.append((q.x, q.y))
    return out


def rect(x0, x1, z0, z1):
    return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]


def lancet(x0, x1, z0, z1, shoulder):
    """Dwarven lancet: straight sides, angular shoulders, flat short top."""
    w = (x1 - x0)
    return [(x0, z0), (x1, z0), (x1, z1 - shoulder), (x1 - w * 0.36, z1), (x0 + w * 0.36, z1), (x0, z1 - shoulder)]


def diamond(cx, cz, rx, rz):
    return [(cx, cz - rz), (cx + rx, cz), (cx, cz + rz), (cx - rx, cz)]


# ------------------------------------------------------------------ UV, AO, material
def _material(inner=False):
    return ST.Sheet("dwa", inner).material()


def _cut_tiles(bm, tag, names, faces_min=1.0):
    for axis in range(3):
        planes = {}
        for f in bm.faces:
            nm = names[f[tag]]
            if nm not in TILE or nm == "rock":
                continue
            per = TILE[nm][1]
            cs = [v.co[axis] for v in f.verts]
            lo, hi = min(cs), max(cs)
            if hi - lo <= per * 0.75:          # small faces are shifted inside the cell instead
                continue
            for k in range(math.floor(lo / per + 1e-4) + 1, math.ceil(hi / per - 1e-4)):
                planes.setdefault((per, k), None)
        for per, k in sorted(planes):
            pl = per * k
            sel = []
            for f in bm.faces:
                nm = names[f[tag]]
                if nm not in TILE or nm == "rock" or TILE[nm][1] != per:
                    continue
                cs = [v.co[axis] for v in f.verts]
                if min(cs) < pl - 1e-3 and max(cs) > pl + 1e-3 and max(cs) - min(cs) > per * 0.75:
                    sel.append(f)
            if not sel:
                continue
            geom = list({g: None for f in sel for g in [f, *f.edges, *f.verts]})
            no = Vector((0, 0, 0))
            no[axis] = 1
            bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-4, plane_co=no * pl, plane_no=no)
    big = [f for f in bm.faces if len(f.verts) > 4]
    if big:
        bmesh.ops.triangulate(bm, faces=big)


def L_width(f):
    return sorted(max(v.co[a] for v in f.verts) - min(v.co[a] for v in f.verts) for a in range(3))[1]


def _uv(f, uv, name):
    n = f.normal
    a = max(range(3), key=lambda i: abs(n[i]))
    if a == 2:
        us, vs = [l.vert.co.x for l in f.loops], [l.vert.co.y for l in f.loops]
    elif a == 1:
        us, vs = [-math.copysign(1, n.y) * l.vert.co.x for l in f.loops], [l.vert.co.z for l in f.loops]
    else:
        us, vs = [math.copysign(1, n.x) * l.vert.co.y for l in f.loops], [l.vert.co.z for l in f.loops]
    if name in TILE:
        label, per, inner = TILE[name]
        cell = R.cell_index(REALM, label, inner)

        def fit(q):
            q = [x / per for x in q]
            mn, mx = min(q), max(q)
            if mx - mn > 1.0:
                return [(x - mn) / (mx - mn) for x in q]
            d = -math.floor(mn + 1e-4)
            if mx + d > 1.0:
                d = 1.0 - mx
            return [x + d for x in q]
        us, vs = fit(us), fit(vs)
        x0, y0 = (cell % 4) * CELL + GUT, (cell // 4) * CELL + GUT
        px = [(x0 + u * CORE, y0 + (1 - v) * CORE) for u, v in zip(us, vs)]
    else:
        (x0, y0, x1, y1), dens, _inner = PATCH[name]
        c = f.calc_center_median()
        h = random.Random(zlib.crc32(f"{c.x:.1f},{c.y:.1f},{c.z:.1f}".encode()))

        k = min(dens, (x1 - x0 - 1) / max(max(us) - min(us), 1e-6), (y1 - y0 - 1) / max(max(vs) - min(vs), 1e-6))   # same scale on both axes

        def fit(q, room):
            mn, mx = min(q), max(q)
            start = h.random() * (room - (mx - mn) * k)
            return [start + (x - mn) * k for x in q]
        us, vs = fit(us, x1 - x0), fit(vs, y1 - y0)
        px = [(x0 + u, y1 - v) for u, v in zip(us, vs)]
    for l, (x, y) in zip(f.loops, px):
        l[uv].uv = (x / SHEET, 1.0 - y / SHEET)


def _ao(bms, reach, floor=0.35):
    """Corner colours: ray-cast occlusion against all meshes of the asset."""
    from mathutils.bvhtree import BVHTree
    verts, tris = [], []
    for bm in bms:
        base = len(verts)
        bm.verts.index_update()
        verts += [v.co.copy() for v in bm.verts]
        for f in bm.faces:
            vs = [v.index + base for v in f.verts]
            tris += [(vs[0], vs[j], vs[j + 1]) for j in range(1, len(vs) - 1)]
    bvh = BVHTree.FromPolygons(verts, tris, epsilon=1e-5)
    dirs = T._fib_dirs(16)
    for bm in bms:
        lay = bm.loops.layers.float_color.new("Col")
        for f in bm.faces:
            n = f.normal
            t = n.orthogonal().normalized()
            b = n.cross(t)
            ds = [(t * dx + b * dy + n * dz).normalized() for dx, dy, dz in dirs]
            c = f.calc_center_median()
            for l in f.loops:
                o = l.vert.co.lerp(c, 0.12) + n * 0.06
                occ = 0.0
                for d in ds:
                    hit = bvh.ray_cast(o, d, reach)
                    if hit[0] is not None:
                        occ += 1 - hit[3] / reach
                v = max(floor, 1.0 - 0.85 * occ / len(ds))
                l[lay] = (v, v, v, 1.0)


def finish(b, meshes, spec_extra, *, reach=9.0, replace=True, far=False, collision_spec=None, sharp=32.0, tint=None):
    """Texture, colour and link the meshes, run gv_lib.finalize(trim=False) and complete the spec."""
    mats = {}
    for m in meshes:
        if "glow" in m.names and len(m.names) > 1:
            raise SystemExit(f"{b.id}/{m.name}: glow must be its own mesh (one material per mesh)")
        _cut_tiles(m.bm, m.tag, m.names)
        bmesh.ops.dissolve_degenerate(m.bm, dist=1e-4, edges=m.bm.edges)
        dead = [f for f in m.bm.faces if f.calc_area() < 1e-5]
        if dead:
            bmesh.ops.delete(m.bm, geom=dead, context="FACES")
        m.bm.normal_update()
    _ao([m.bm for m in meshes], reach)
    used, count, parts = {}, 0, {}
    for m in meshes:
        uv = m.bm.loops.layers.uv.new("UVMap")
        glow = m.names == ["glow"]
        col = m.bm.loops.layers.float_color["Col"]
        for f in m.bm.faces:
            nm = m.names[f[m.tag]]
            used[nm] = used.get(nm, 0) + 1
            if not glow:
                _uv(f, uv, nm)
                k = tint(f, nm) if tint else (TONE.get(nm, 1.0),) * 3
                for l in f.loops:
                    l[col] = tuple(l[col][i] * k[i] for i in range(3)) + (1.0,)
        for sheet in sorted({interior(n) for n in m.names}) if not glow else [None]:
            part = m.bm.copy()
            t = part.faces.layers.int["surf"]
            bmesh.ops.delete(part, geom=[f for f in part.faces if sheet is not None and interior(m.names[f[t]]) != sheet], context="FACES")
            if part.faces:
                parts.setdefault(sheet, []).append((m, part))
            else:
                part.free()
        m.bm.free()
    # one MeshPart per sheet where the 3000-triangle cap allows it, split along the authored meshes otherwise
    label = {None: "glow", True: "stone", False: "metal and masonry"}
    for sheet, lst in parts.items():
        packs = []
        for m, part in lst:
            n = sum(len(f.verts) - 2 for f in part.faces)
            for pk in packs:
                if pk[0] + n <= 2990:
                    pk[0] += n
                    pk[1].append((m, part))
                    break
            else:
                packs.append([n, [(m, part)]])
        for _n, pk in packs:
            name = label[sheet] if len(packs) == 1 else f"{label[sheet]} {' '.join(m.name for m, _p in pk)}"
            whole = bmesh.new()
            whole.loops.layers.uv.new("UVMap")
            whole.loops.layers.float_color.new("Col")
            for _m, part in pk:
                part.faces.layers.int.remove(part.faces.layers.int["surf"])
                part.transform(Matrix.Scale(STUD, 4))
                tmp = bpy.data.meshes.new("part")
                part.to_mesh(tmp)
                part.free()
                whole.from_mesh(tmp)
                bpy.data.meshes.remove(tmp)
            me = bpy.data.meshes.new(f"{b.a.name} | {name}")
            whole.to_mesh(me)
            whole.free()
            if sheet is None:
                me.materials.append(L.C.material("Ironpeak | ember", "#FF7A1C", 0.6, neon=1.5))
            else:
                if sheet not in mats:
                    mats[sheet] = _material(sheet)
                me.materials.append(mats[sheet])
            me.shade_smooth()
            me.set_sharp_from_angle(angle=math.radians(sharp))
            o = bpy.data.objects.new(me.name, me)
            b.a.collection.objects.link(o)
            o.parent = b.a.root
            o.matrix_parent_inverse = Matrix.Identity(4)
            b.a.objects.append(o)
            b.module(name, [o], (0, 0, 0), (0, 0, 0), pk[0][0].role, "; ".join(m.note for m, _p in pk if m.note))
            count += 1
    rep = L.finalize(b, spec_extra, previews=False, replace=replace, trim=False)
    sp = REPO / "assets/specs" / f"{b.id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["streaming"] = spec_extra.get("streaming", spec["streaming"])
    if count > 1:
        spec["budgetBasis"] = f"3000 per mesh x {count} meshes (Model kit brief; one material per mesh)"
    for m in spec["modules"]:
        m.pop("cell_origin_m"), m.pop("cell_modules")
    spec["textures"] = spec_extra.get("textures") or {
        "convention": "docs/TRIM-SHEET-CONVENTION.md with the deviations listed in docs/DWARF-KIT.md",
        "sheet": "ironpeak-trim and ironpeak-interior-trim (both uploaded, ids in assets/catalog/roblox-trim-sheet-ids.md); nothing new generated; one sheet per mesh",
        "files": [f"assets/textures/ironpeak/ironpeak-{i}trim-{k}.png" for i in sorted({"interior-" if interior(n) else "" for n in used if n != "glow"})
                  for k in ("albedo", "normal", "roughness")],
        "surfaces": {k: ({"sheet": "interior" if interior(k) else "exterior", "cell": TILE[k][0], "periodStuds": TILE[k][1]} if k in TILE else
                         {"sheet": "interior" if interior(k) else "exterior", "patchPx": list(PATCH[k][0]), "maxTexelsPerStud": PATCH[k][1]} if k in PATCH
                         else {"material": "Neon"}) for k in sorted(used)},
        "vertexColour": "Col: ambient occlusion and stone tone (corner domain, linear); not verified in Studio together with a SurfaceAppearance",
        "studioStatus": "GLB not imported or uploaded",
    }
    if collision_spec:
        spec["collisionSpec"] = collision_spec
    spec["collision"]["note"] = spec_extra.get("collisionNote", "separate Box/Hull proxies; visual meshes CanCollide = false")
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep


# ------------------------------------------------------------------ rendering (previews only)
def cycles(scene, w, h, samples=64):
    p = bpy.context.preferences.addons["cycles"].preferences
    gpu = False
    for kind in ("OPTIX", "CUDA", "HIP"):
        try:
            p.compute_device_type = kind
            p.get_devices()
        except TypeError:
            continue
        for d in p.devices:
            d.use = d.type == kind
            gpu |= d.use
        if gpu:
            break
    scene.render.engine = "CYCLES"
    scene.cycles.device = "GPU" if gpu else "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    scene.render.resolution_x, scene.render.resolution_y = w, h
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"


def sky(scene, sun_dir=(0.5, -0.8, 0.75), sun=3.2, sky_col=(0.45, 0.60, 0.80), strength=0.65, warm=(1.0, 0.90, 0.76), angle=1.5):
    w = bpy.data.worlds.new("sky")
    scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    tc, sep = nt.nodes.new("ShaderNodeTexCoord"), nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = 0.0, 0.45
    ramp.color_ramp.elements[0].color = (*[lerp(c, 0.85, 0.6) for c in sky_col], 1)
    ramp.color_ramp.elements[1].color = (*sky_col, 1)
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = strength
    d = bpy.data.lights.new("sun", "SUN")
    d.energy, d.color, d.angle = sun, warm, math.radians(angle)
    o = bpy.data.objects.new("sun", d)
    o.rotation_euler = (-Vector(sun_dir)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)
    scene.view_settings.view_transform = "AgX"
    return o


def shoot(scene, path, eye, target, lens=35, clip=20000):
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens, cam.data.clip_end, cam.data.clip_start = lens, clip, 0.5
    cam.location = eye
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True, scene=scene.name)
    bpy.data.objects.remove(cam)
    print("RENDER", path)


def instance(blend_id, matrices, scene=None):
    """Append the visual meshes of a kit .blend and place linked copies (studs)."""
    scene = scene or bpy.context.scene
    path = REPO / "assets/source" / f"{blend_id}.blend"
    key = f"src {blend_id}"
    if key not in bpy.data.collections:
        with bpy.data.libraries.load(str(path), link=False) as (src, dst):
            dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
        coll = dst.collections[0]
        coll.name = key
        for o in coll.all_objects:
            if o.type == "MESH":
                for m in o.data.materials:
                    for n in m.node_tree.nodes:
                        if n.type == "TEX_IMAGE":
                            f = REPO / "assets/textures/ironpeak" / Path(n.image.filepath).name
                            n.image.filepath = str(f)
    coll = bpy.data.collections[key]
    for mtx in matrices:
        for o in coll.all_objects:
            if o.type == "MESH":
                d = bpy.data.objects.new(o.name, o.data)
                d.matrix_world = mtx @ Matrix.Translation(o.location)
                scene.collection.objects.link(d)


def qa_views(asset_id, w=900, h=900):
    """front / side / back / three-quarter of one saved asset, sunlit, scale figure included."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    cycles(s, w, h, 48)
    sky(s)
    instance(asset_id, [Matrix.Identity(4)])
    pts = [o.matrix_world @ Vector(c) for o in s.objects if o.type == "MESH" for c in o.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    figure(s, (hi.x + 2.5, lo.y - 1, lo.z))
    c, r = (lo + hi) / 2, (hi - lo).length
    for name, d in (("front", (0, -1, 0.06)), ("side", (1, 0, 0.06)), ("back", (0, 1, 0.06)), ("three-quarter", (0.8, -1, 0.45))):
        shoot(s, REPO / "assets/previews" / asset_id / f"{name}.png", c + Vector(d).normalized() * r * 1.45, c, 50)


def figure(scene, at, colour=(0.55, 0.08, 0.05), yaw=0.0):
    """5-stud person (height reference only)."""
    m = Mesh("figure")
    m.box(-0.95, -0.1, -0.4, 0.4, 0, 2.0, "stone mid", 0.1).box(0.1, 0.95, -0.4, 0.4, 0, 2.0, "stone mid", 0.1)
    m.box(-1, 1, -0.5, 0.5, 2.0, 4.0, "stone mid", 0.15).box(-1.9, -1.05, -0.4, 0.4, 2.0, 4.0, "stone mid", 0.1)
    m.box(1.05, 1.9, -0.4, 0.4, 2.0, 4.0, "stone mid", 0.1).box(-0.55, 0.55, -0.5, 0.5, 4.05, 5.0, "stone mid", 0.2)
    me = bpy.data.meshes.new("figure")
    m.bm.to_mesh(me)
    m.bm.free()
    me.materials.append(L.C.material("figure", "#%02X%02X%02X" % tuple(int(255 * c) for c in colour)))
    o = bpy.data.objects.new("figure", me)
    o.matrix_world = Matrix.Translation(Vector(at)) @ Matrix.Rotation(yaw, 4, "Z")
    scene.collection.objects.link(o)
    return o
