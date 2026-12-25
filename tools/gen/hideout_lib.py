"""Helpers for the Hub hideout models (tools/gen/hideout.py). Blender-embedded Python only.

Everything here takes STUDS (1 stud = 0.28 m) with Blender axes: x = game x, y = -game z, z = game y (up), so the
door side (game +z) is Blender -Y. The gv_lib/common builders below work in metres; the conversion happens here.

Materials are named after the trim-sheet CELL they use ("Hideout | thatch"), so the cell choice is always explicit.
finalize() is the wrapper around gv_lib.finalize: one trim sheet per module, one report per LOD, all modules as
ambient-occlusion occluders, all-glow and glass modules left flat.
"""
import json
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
import gv_lib  # noqa: E402
import gv_trim as T  # noqa: E402
import realm_trim as R  # noqa: E402
import surprises_trim as ST  # noqa: E402

S = C.STUD
EXT, INT, FLAT = "ext", "int", "flat"        # greenvale-trim, crownguard-interior-trim, no sheet
_HEX = {**dict(zip(R.INTERIOR_SLOTS, R._INT_HEX["crownguard"])), **T.HEX}
NORMAL_STRENGTH = 0.35                       # full strength turns planks and beams of this size into bark (see docs)
GRAIN_V = {"oak", "oak dark"}                # exterior timber cells: grain along v, planks 30 px wide
GRAIN_U = {"beam dark", "beam light", "shelf wood", "tabletop", "floor planks"}


def M(cell):
    """Palette material named after its sheet cell."""
    return C.material(f"Hideout | {cell}", _HEX[cell], 0.8)


def glow(name, color, strength=4.0):
    return C.material(f"Hideout | {name}", color, 0.5, 0.0, neon=strength)


def glass():
    m = C.material("Hideout | window glass", "#AACDE1", 0.15)
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Alpha"].default_value = 0.4
    return m


def V(p):
    return tuple(c * S for c in p)


class Kit:
    """Drawing helpers in studs plus module bookkeeping."""

    def __init__(self, b, seed):
        self.b, self.a, self.rng = b, b.a, random.Random(seed)
        self.sheet_of, self.mark = {}, b.new_parts()
        self.free = []                       # clearance volumes (name, lo, hi, exempt modules)
        self.colinfo = {}                    # "COL name" -> unrotated size, centre, rotation, fidelity (studs, degrees)

    # ---------------------------------------------------------------- modules
    def module(self, name, sheet, pivot=(0, 0, 0), role="structure", note=""):
        parts = self.b.parts_since(self.mark)
        o = self.b.module(name, parts, V(pivot), (1, 1, 1), role, note)
        self.sheet_of[o.name] = sheet
        self.mark = self.b.new_parts()
        return o

    def since(self, mark):
        return self.b.parts_since(mark)

    def move(self, parts, rot=(0, 0, 0), about=(0, 0, 0), loc=(0, 0, 0)):
        m = C.xform(V(loc)) @ C.xform(V(about), rot) @ C.xform(V([-c for c in about]))
        for o in parts:
            o.data.transform(m)

    def col(self, name, size, loc, module, rot=(0, 0, 0)):
        """Box proxy. Fidelity is set once: axis-aligned = Box, rotated = Hull of the 8 rotated corners, so the
        proxy that is stored, exported and tested is the rotated shape and never its world AABB."""
        rotated = any(abs(r) > 1e-9 for r in rot)
        if rotated:
            m = C.xform(V(loc), rot)                     # Rz * Ry * Rx, degrees, Blender axes
            h = Vector(V(size)) / 2
            pts = [tuple(m @ Vector((sx * h.x, sy * h.y, sz * h.z))) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
            o = self.b.col_hull(name, pts, module)
        else:
            o = self.b.col_box(name, V(size), V(loc), module)
        self.colinfo[o.name] = {"size": list(size), "center": list(loc), "rot": list(rot), "fidelity": "Hull" if rotated else "Box"}

    # ---------------------------------------------------------------- shapes
    def box(self, size, cell, loc, rot=(0, 0, 0), bev=0.08, jit=0.0):
        bm = C.bm_box(V(size))
        for v in bm.verts:
            v.co += Vector([self.rng.uniform(-jit, jit) * S for _ in range(3)])
        bev = min(bev, 0.3 * min(size))
        return C.emit(self.a, "box", bm, M(cell), C.xform(V(loc), rot), True, bevel=bev * S)

    def cyl(self, r, h, cell, loc, rot=(0, 0, 0), sides=10, top=None, bev=0.0):
        mat = M(cell) if isinstance(cell, str) else cell
        return C.cylinder(self.a, "cyl", r * S, h * S, mat, V(loc), rot, sides,
                          None if top is None else top * S, bevel=bev * S)

    def lathe(self, prof, cell, loc, rot=(0, 0, 0), sides=10):
        mat = M(cell) if isinstance(cell, str) else cell
        return C.lathe(self.a, "lathe", [(r * S, z * S) for r, z in prof], mat, V(loc), rot, sides)

    def tube(self, pts, r, cell, sides=5, closed=False):
        r = [x * S for x in r] if isinstance(r, (list, tuple)) else r * S
        mat = M(cell) if isinstance(cell, str) else cell
        o = C.tube(self.a, "tube", [V(p) for p in pts], r, mat, sides=sides, closed=closed)
        if sides > 5:
            o.data.shade_smooth()
            o.data.set_sharp_from_angle(angle=math.radians(65))
        return o

    def rock(self, size, cell, loc, detail=0, jag=0.25, flat=False, rot=None):
        rot = rot or (0, 0, self.rng.uniform(0, 360))
        mat = M(cell) if isinstance(cell, str) else cell
        return C.rock(self.a, "rock", V(size), mat, V(loc), rot, self.rng.randrange(1 << 28), detail, jag, flat)

    def clump(self, r, cell, loc, lobes=4):
        return C.foliage(self.a, "clump", r * S, M(cell), V(loc), self.rng.randrange(1 << 28), lobes, 0, 0.8)

    def slab(self, outline, t, cell, loc=(0, 0, 0), rot=(0, 0, 0), axis="Y", bev=0.0):
        th = (lambda u, v: t(u / S, v / S) * S) if callable(t) else t * S
        return C.slab(self.a, "slab", [(u * S, v * S) for u, v in outline], th, M(cell), V(loc), rot, axis, bevel=bev * S)

    def log(self, p0, p1, r, cell, sides=8, end="oak", wob=0.05):
        """Round trunk with a slightly irregular bark surface and lighter cut faces."""
        p0, p1 = Vector(p0), Vector(p1)
        n = 4
        pts = [p0.lerp(p1, i / n) + Vector([self.rng.uniform(-wob, wob) for _ in range(3)]) * (0 < i < n) for i in range(n + 1)]
        o = self.tube(pts, [r * self.rng.uniform(0.93, 1.07) for _ in pts], cell, sides)
        d = (p1 - p0).normalized()
        o.data.materials.append(M(end))
        for p in o.data.polygons:
            if abs(p.normal.dot(d)) > 0.9:
                p.material_index = 1
        return o

    def sweep(self, pts, w, dd, across, cell, bev=0.0):
        """Rectangular timber along pts; `across` = direction of the depth dd, w = width at right angles to it."""
        across = Vector(across).normalized()
        P = [Vector(p) for p in pts]
        bm = bmesh.new()
        rings = []
        for i, p in enumerate(P):
            d = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            side = d.cross(across).normalized()
            ww = w[i] if isinstance(w, (list, tuple)) else w
            rings.append([bm.verts.new((p + side * (sx * ww / 2) + across * (sy * dd / 2)) * S)
                          for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        C._bridge(bm, rings)
        return C.emit(self.a, "timber", bm, M(cell), None, True, bevel=bev * S)

    def beam(self, p0, p1, w, dd, cell="oak dark", across=(0, 0, 1), bev=0.09):
        return self.sweep([p0, p1], w, dd, across, cell, bev)

    def shell(self, f, nu, nv, off, cell, cellfn=None):
        """Closed cloth shell: f(u, v) in 0..1 -> point, off(u, v) -> thickness vector."""
        bm = bmesh.new()
        top = [[bm.verts.new((Vector(f(i / nu, j / nv)) + Vector(off(i / nu, j / nv))) * S) for j in range(nv + 1)] for i in range(nu + 1)]
        bot = [[bm.verts.new(Vector(f(i / nu, j / nv)) * S) for j in range(nv + 1)] for i in range(nu + 1)]
        cells = [cell] + ([] if cellfn is None else [cellfn[0]])

        def q(vs, k=0):
            fc = bm.faces.new(vs)
            fc.material_index = k
        for i in range(nu):
            for j in range(nv):
                k = 1 if cellfn and cellfn[1]((i + .5) / nu, (j + .5) / nv) else 0
                q((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]), k)
                q((bot[i][j], bot[i][j + 1], bot[i + 1][j + 1], bot[i + 1][j]), k)
        rim = [(i, 0) for i in range(nu)] + [(nu, j) for j in range(nv)] + [(i, nv) for i in range(nu, 0, -1)] + [(0, j) for j in range(nv, 0, -1)]
        for (i, j), (k, m) in zip(rim, rim[1:] + rim[:1]):
            q((top[i][j], bot[i][j], bot[k][m], top[k][m]))
        return C.emit(self.a, "cloth", bm, [M(c) for c in cells], None, True, angle=60)

    def thatch(self, base, nu, courses, thick=1.1, step=0.5, rag=0.35, up=(0, 0, 1)):
        """Layered straw roof panel. base(u, t) = underside point (u along the eave, t 0 eave .. 1 ridge)."""
        r, up = self.rng, Vector(up)
        bm = bmesh.new()
        loops = []
        for i in range(nu + 1):
            u = i / nu
            edge = 0.72 if i in (0, nu) else 1.0
            pts = [Vector(base(u, 0.0)), Vector(base(u, 0.0)) + up * thick * 0.45 * edge]
            for c in range(courses):
                t0 = c / courses + (r.uniform(-rag, rag) * 0.35 / courses if c else -r.uniform(0, rag) * 0.03)
                t1 = (c + 1) / courses
                lip = (thick + step * r.uniform(0.7, 1.15)) * edge
                pts.append(Vector(base(u, t0)) + up * (thick * edge * 0.98 if c else lip * 0.8))
                pts.append(Vector(base(u, t0 + 0.12 / courses)) + up * lip)
                if c == courses - 1:
                    pts.append(Vector(base(u, t1)) + up * thick * edge)
            pts += [Vector(base(u, 1.0)), Vector(base(u, 0.5))]
            loops.append([bm.verts.new(p * S) for p in pts])
        C._bridge(bm, loops)
        return C.emit(self.a, "thatch", bm, M("thatch"), None, True, angle=38)

    def leaf(self, length, width, cell, loc, rot, t=0.16):
        """Carved leaf with a raised midrib, tip up, facing -Y before rot."""
        half = [(0.0, 0.0), (0.32, 0.18), (0.5, 0.42), (0.34, 0.72), (0.0, 1.0)]
        out = [(x * width, z * length) for x, z in half] + [(-x * width, z * length) for x, z in half[-2:0:-1]]
        return self.slab(out, lambda u, v: t * (1.0 - 0.8 * abs(u) / width), cell, loc, rot)


# ---------------------------------------------------------------------- texture wrapper
def _sheet(kind):
    s = ST.Sheet("hum", kind == INT)
    s.alias = {label: label for label in s.labels}
    for n in s.material().node_tree.nodes:
        if n.type == "NORMAL_MAP":
            n.inputs["Strength"].default_value = NORMAL_STRENGTH
    return s


def _assign_uv(orig, sheet):
    """gv_trim projection, except that timber keeps its grain along the longest edge of the face."""
    def fit(a):
        mn, mx = min(a), max(a)
        if mx - mn > 1.0:
            return [(x - mn) / (mx - mn) for x in a]
        d = -math.floor(mn + 1e-4)
        return [x + (d if mx + d <= 1.0 else 1.0 - mx) for x in a]

    def fold(x):                                                 # mirrored repeat: no jump at a period border
        return abs((x % 2.0) - 1.0)

    def put(f, uv, cell, us, vs):
        col, row = cell % 4, cell // 4
        for l, u, v in zip(f.loops, us, vs):
            l[uv].uv = ((col * T.CELL + T.GUTTER + u * T.CORE) / T.SHEET,
                        1.0 - (row * T.CELL + T.GUTTER + (1.0 - v) * T.CORE) / T.SHEET)

    def assign(f, uv, cell, n):
        label = sheet.labels[cell]
        if label == "thatch" or label.startswith("fabric"):      # cloth and straw: continuous over many small faces
            k = 1.0 / T.PERIOD_M
            a, o = (0, 1) if abs(n.y) >= abs(n.x) else (1, 0)
            sg = 1.0 if f.calc_center_median()[o] >= 0 else -1.0
            down = [(l.vert.co.z * 0.6 - sg * l.vert.co[o] * 0.8) * k for l in f.loops]
            if label == "thatch":                                # straw runs down the slope
                vs = [fold(x * 0.3) for x in down]
            else:                                                # keep clear of the gold bands at the cell edges
                vs = [0.17 + 0.66 * fold(x / 0.66) for x in down]
            return put(f, uv, cell, [fold(l.vert.co[a] * k) for l in f.loops], vs)
        if label not in GRAIN_V and label not in GRAIN_U:
            return orig(f, uv, cell, n)
        e = max(f.edges, key=lambda x: x.calc_length())
        g = (e.verts[1].co - e.verts[0].co).normalized()
        w = g.cross(n).normalized()
        k = 1.0 / T.PERIOD_M
        along, over = [l.vert.co.dot(g) * k for l in f.loops], [l.vert.co.dot(w) * k for l in f.loops]
        c = f.calc_center_median()
        c = c - g * c.dot(g)                                     # same plank of the cell for all faces of one timber
        h = sum(q * math.floor(x / 0.9) for q, x in zip((7, 3, 5), c))
        lo, span = min(over), max(over) - min(over)
        if label in GRAIN_V and span * T.CORE <= 34:            # one timber: stay inside one plank of the cell
            room = 24 / T.CORE
            s = min(1.0, room / span) if span else 1.0
            over = [((h % 8) * 30 + 3) / T.CORE + (x - lo) * s for x in over]
        elif label.startswith("beam") and span < 0.35:
            over = [0.1 + (h % 5) * 0.1 + (x - lo) for x in over]
        else:
            over = fit(over)
        along = fit(along)
        us, vs = (over, along) if label in GRAIN_V else (along, over)
        put(f, uv, cell, us, vs)
    return assign


def _bvh(objs):
    vs, tris = [], []
    for o in objs:
        base = len(vs)
        vs += [o.matrix_world @ v.co for v in o.data.vertices]
        o.data.calc_loop_triangles()
        tris += [tuple(i + base for i in t.vertices) for t in o.data.loop_triangles]
    return BVHTree.FromPolygons(vs, tris, epsilon=1e-5)


def _apply(b, kit, sheets):
    """One sheet per module; the reports of all modules are summed into one entry per LOD."""
    bpy.context.view_layer.update()
    rep = {}
    vc, au = T._vertex_colors, T._assign_uv
    for name, objs in ST._groups(b).items():
        total = {"faces": 0, "glow_faces": 0, "moss_switched": 0, "stone_sheet_faces": 0, "flat_modules": 0}
        lit = [o for o in objs if kit.sheet_of[o.name] != FLAT]
        everything = _bvh(lit)                                  # all solid modules occlude each other
        T._vertex_colors = lambda o, bm, _own, dirs: vc(o, bm, everything, dirs)
        try:
            for o in objs:
                kind = kit.sheet_of[o.name]
                if kind == FLAT:
                    total["flat_modules"] += 1
                    continue
                T._assign_uv = _assign_uv(au, sheets[kind])
                one = {}
                ST.process_objects([o], b.id, sheets[kind], one)
                for k in one:
                    total[k] += one[k]
        finally:
            T._vertex_colors, T._assign_uv = vc, au
        rep[name] = total
    return rep


class _Json:
    """Puts the real sheets, collision numbers and runtime contract into the asset spec."""
    loads = staticmethod(json.loads)

    def __init__(self, b, kit, used, rep, contract, col):
        self.b, self.kit, self.used, self.rep, self.contract, self.colspec = b, kit, used, rep, contract, col

    def dumps(self, obj, **kw):
        if isinstance(obj, dict) and "maxTriangles" in obj and "provenance" in obj:
            obj = dict(obj)
            old = obj["textures"]
            obj["textures"] = {
                "convention": "docs/TRIM-SHEET-CONVENTION.md",
                "sheet": " + ".join(s.stem for s in self.used) + " (reused; one sheet per module; nothing new generated)",
                "files": [f for s in self.used for f in s.files.values()],
                "sheetPerModule": {m["name"]: {EXT: "greenvale-trim", INT: "crownguard-interior-trim", FLAT: None}[self.kit.sheet_of[m["obj"].name]]
                                   for m in self.b.modules},
                "cells": {s.stem: sorted(v[1] for v in s.cache.values()) for s in self.used},
                "uvPeriodStuds": {s.stem: s.period_studs for s in self.used},
                "vertexColour": old["vertexColour"], "faces": self.rep,
                "normalStrength": f"{NORMAL_STRENGTH} in the Blender material; a Roblox SurfaceAppearance has no such slider, so Studio needs a softened normal map or none",
                "flatModules": "glow (_Neon) and window glass have no sheet cell and stay flat on purpose",
                "provenance": "procedural, reused: sheets generated by tools/gen/gv_trim.py and realm_trim.py from fixed seeds",
                "license": old["license"], "studioStatus": old["studioStatus"],
            }
            obj["runtimeContract"] = self.contract
            obj["collisionSpec"] = self.colspec
            obj["reuseDecision"] = "docs/HIDEOUT-MODELS.md (gv_lib, surprises_trim.Sheet/process_objects, both trim sheets reused; no new texture or dependency)"
        return json.dumps(obj, **kw)


def _sat_overlap(box_lo, box_hi, obj):
    """True when the convex mesh `obj` (world) and the axis-aligned box overlap or one contains the other (SAT)."""
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    me = obj.data
    axes = [Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))]
    axes += [(obj.matrix_world.to_3x3() @ p.normal).normalized() for p in me.polygons]
    edges = {tuple(sorted(e.vertices)) for e in me.edges}
    dirs = [(pts[j] - pts[i]) for i, j in edges]
    for d in dirs:
        for u in axes[:3]:
            c = u.cross(d)
            if c.length > 1e-9:
                axes.append(c.normalized())
    corners = [Vector((x, y, z)) for x in (box_lo[0], box_hi[0]) for y in (box_lo[1], box_hi[1]) for z in (box_lo[2], box_hi[2])]
    for ax in axes:
        pa, pb = [ax.dot(c) for c in corners], [ax.dot(p) for p in pts]
        if max(pa) <= min(pb) + 1e-6 or max(pb) <= min(pa) + 1e-6:
            return False
    return True


def _clearance(b, kit):
    """Stops the build when a proxy (its effective shape: Box = AABB, Hull = convex hull; SAT, so a volume wholly
    inside a proxy counts) or a visible mesh enters a volume that must stay free (studs)."""
    bpy.context.view_layer.update()
    out = []
    for name, lo, hi, exempt in kit.free:
        lo_m, hi_m = Vector(V(lo)), Vector(V(hi))
        bm = C.bm_box(hi_m - lo_m)
        bmesh.ops.translate(bm, verts=bm.verts, vec=(lo_m + hi_m) / 2)
        tree = BVHTree.FromBMesh(bm)
        bm.free()
        bad = []
        for o, label in [(m["obj"], m["name"]) for m in b.modules]:
            if label in exempt:
                continue
            inside = any(all(lo_m[i] < p[i] < hi_m[i] for i in range(3)) for p in (o.matrix_world @ v.co for v in o.data.vertices))
            if inside or _bvh([o]).overlap(tree):
                bad.append(label)
        for c in b.collision:
            if c["name"] not in exempt and c["module"] not in exempt and _sat_overlap(lo_m, hi_m, c["obj"]):
                bad.append(c["name"])
        if bad:
            raise SystemExit(f"{b.id}: {name} blocked by {sorted(set(bad))}")
        out.append({"name": name, "minStuds": list(lo), "maxStuds": list(hi), "blockedBy": []})
    return out


def finalize(b, kit, extra, contract, footprint, replace):
    free = _clearance(b, kit)
    lo, hi = gv_lib.bounds([m["obj"] for m in b.modules])
    reach = [max(abs(lo[i]), abs(hi[i])) / S for i in (0, 1)]
    if reach[0] > footprint[0] or reach[1] > footprint[1]:
        raise SystemExit(f"{b.id}: reaches {reach} studs, HideoutBuild footprint is {footprint}")
    contract = {"axes": "studs, game axes x, y up, z = -Blender y; door side +z", "footprintHalf": list(footprint),
                "reachHalf": [round(r, 2) for r in reach], **contract}
    boxes = []
    for c in b.collision:
        i = kit.colinfo[c["name"]]
        assert i["fidelity"] == c["fidelity"] == c["obj"]["eldoria_collision_fidelity"], c["name"]
        boxes.append({"name": c["name"], "fidelity": c["fidelity"], "module": c["module"],
                      "centerStuds": [round(v, 2) for v in i["center"]],
                      "sizeStuds": [round(v, 2) for v in i["size"]],
                      "rotationDeg": [round(v, 3) for v in i["rot"]]})
    col = {"rule": "CanCollide only on the COL proxies (Blender axes, z up); every visual mesh CanCollide=false",
           "shape": "sizeStuds is the UNROTATED size, centerStuds the centre, rotationDeg = Blender x,y,z degrees applied as Rz*Ry*Rx; fidelity Hull = rotated, Box = axis-aligned",
           "proxies": boxes, "passable": free, "nonCollidable": extra.pop("nocol")}
    sheets = {EXT: _sheet(EXT), INT: _sheet(INT)}
    real = (gv_lib.apply_trim_sheet, gv_lib.split_trim_sheet, gv_lib.json)

    def apply(bb):
        rep = _apply(bb, kit, sheets)
        used = [s for s in sheets.values() if s.cache]
        gv_lib.json = _Json(bb, kit, used, rep, contract, col)
        return rep
    gv_lib.apply_trim_sheet = apply
    gv_lib.split_trim_sheet = lambda bb: {k: 0 for k in ST._groups(bb)}   # glow already lives in its own modules
    try:
        return gv_lib.finalize(b, extra, previews=False, replace=replace, trim=True)
    finally:
        gv_lib.apply_trim_sheet, gv_lib.split_trim_sheet, gv_lib.json = real
