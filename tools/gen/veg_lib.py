"""Vegetation kit infrastructure (asset ids `env-veg-*`). Executed by Blender's bundled Python only.

Own copy of the build flow of gv_lib.finalize (gv_lib/common stay untouched) with the changes vegetation needs:
open (single-sided / double-sided sheet) leaf geometry is allowed (`eldoria_solid` = False), LODs may be open,
UVs and the vertex colour `Col` are written by the generator itself (atlas cells of veg_trim), vertex normals
can be set explicitly (soft radial shading of leaf clusters), one shared material `Veg | trim sheet`.

Units: authored in metres, scaled by 1/0.28 on save (1 Blender unit = 1 stud), like every Greenvale asset.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402
import gv_lib as L  # noqa: E402
import veg_trim as T  # noqa: E402

REPO = L.REPO
STUD = C.STUD
K = L.K
V = Vector
UP = V((0, 0, 1))


# ------------------------------------------------------------------ material
def veg_material():
    m = bpy.data.materials.get(T.MATERIAL_NAME)
    if m is not None:
        return m
    paths = T.sheet_paths()
    for p in paths.values():
        if not p.exists():
            raise SystemExit(f"missing {p}; run veg_trim.py -- --sheet")
    m = bpy.data.materials.new(T.MATERIAL_NAME)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    def img(kind, cs):
        node = nt.nodes.new("ShaderNodeTexImage")
        im = bpy.data.images.load(str(paths[kind]), check_existing=True)
        im.colorspace_settings.name = cs
        im.filepath = "//../textures/envveg/" + paths[kind].name
        node.image = im
        node.interpolation = "Linear"
        node.extension = "CLIP"
        return node
    ta, tn, tr = img("albedo", "sRGB"), img("normal", "Non-Color"), img("roughness", "Non-Color")
    colnode = nt.nodes.new("ShaderNodeVertexColor")
    colnode.layer_name = "Col"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    nt.links.new(ta.outputs["Color"], mix.inputs["A"])
    nt.links.new(colnode.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    m["eldoria_trim_sheet"] = T.SHEET_NAME
    return m


# ------------------------------------------------------------------ mesh accumulator
class VM:
    """bmesh accumulator: every vertex carries an explicit UV, a vertex colour and optionally a normal."""

    def __init__(self, seed=0):
        self.bm = bmesh.new()
        self.uvl = self.bm.loops.layers.uv.new("UVMap")
        self.cl = self.bm.verts.layers.float_color.new("Col")
        self.uvs, self.nrm = {}, {}
        self.rng = random.Random(seed)

    def vert(self, p, uv, col=(1, 1, 1), n=None):
        v = self.bm.verts.new(tuple(p))
        self.uvs[v] = uv
        v[self.cl] = (col[0], col[1], col[2], 1.0)
        if n is not None:
            self.nrm[v] = V(n).normalized()
        return v

    def face(self, *vs):
        f = self.bm.faces.new(vs)
        for lp in f.loops:
            lp[self.uvl].uv = self.uvs[lp.vert]
        return f

    def tris(self):
        return sum(len(f.verts) - 2 for f in self.bm.faces)


def emit(a, vm, name, embed=0.0):
    """Create the mesh object for asset a from vm (normals set per vertex, one material)."""
    bm = vm.bm
    bm.verts.ensure_lookup_table()
    bm.normal_update()
    normals = []
    for v in bm.verts:
        n = vm.nrm.get(v)
        if n is None:
            n = v.normal.copy()
        normals.append(n if n.length > 1e-6 else UP)
    me = bpy.data.meshes.new(f"{a.name} | {name}")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(veg_material())
    me.shade_smooth()
    me.normals_split_custom_set_from_vertices([tuple(n) for n in normals])
    obj = bpy.data.objects.new(me.name, me)
    a.collection.objects.link(obj)
    obj.parent = a.root
    obj.matrix_parent_inverse = Matrix.Identity(4)
    a.objects.append(obj)
    return obj


# ------------------------------------------------------------------ colour helpers
def lin(c):
    """sRGB 0..1 component -> linear (vertex colour is stored linear)."""
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hexlin(h, k=1.0):
    h = h.lstrip("#")
    return tuple(min(1.0, lin(int(h[i:i + 2], 16) / 255.0) * k) for i in (0, 2, 4))


def jit(rng, base, amt=0.1, k=1.0):
    """Per-instance tint: base (linear rgb) with multiplicative jitter and brightness k."""
    return tuple(min(1.0, max(0.0, b * k * (1.0 + rng.uniform(-amt, amt)))) for b in base)


WHITE = (1.0, 1.0, 1.0)


# ------------------------------------------------------------------ primitives
def _interp_frame(f0, f1, t):
    return tuple((a * (1 - t) + b * t).normalized() for a, b in zip(f0, f1))


def tube(vm, pts, radii, sides=8, cell="bark oak", period=2.8, col=WHITE, ao=None, tip=False, ucount=1.0,
         base_ao=None, region=(0, 0, 1, 1)):
    """Sweep with seam-duplicated rings; v follows the length and restarts every `period` metres (the bark
    cells are periodic, so UVs stay inside one cell). ao(z) -> multiplier for the vertex colour (optional)."""
    pts = [V(p) for p in pts]
    _, frames = C._frames(pts)
    n = len(pts)
    lens = [0.0]
    for i in range(1, n):
        lens.append(lens[-1] + (pts[i] - pts[i - 1]).length)
    strips, cur, s0 = [], [], 0.0
    for i in range(n):
        ring = (pts[i], frames[i], radii[i], lens[i])
        if i > 0:
            k0, k1 = math.floor(lens[i - 1] / period + 1e-9), math.floor(lens[i] / period + 1e-9)
            while k0 < k1:
                bl = (k0 + 1) * period
                t = (bl - lens[i - 1]) / max(1e-9, lens[i] - lens[i - 1])
                if 1e-4 < t < 1 - 1e-4:
                    ir = (pts[i - 1].lerp(pts[i], t), frames[i - 1], radii[i - 1] * (1 - t) + radii[i] * t, bl)
                    cur.append(ir)
                    strips.append((s0, cur))
                    cur, s0 = [ir], bl
                k0 += 1
        cur.append(ring)
    strips.append((s0, cur))
    for s0, rings in strips:
        vrings = []
        for (p, (tt, nn, bb), r, ln) in rings:
            vv = min(1.0, (ln - s0) / period)
            a = ao(p.z) if ao else 1.0
            c = tuple(x * a for x in col)
            if r <= 5e-4:
                vrings.append([vm.vert(p, T.uv(cell, 0.5, vv, region), c, tt)])
                continue
            ring = []
            for k in range(sides + 1):
                th = 2 * math.pi * (k % sides) / sides
                d = nn * math.cos(th) + bb * math.sin(th)
                ring.append(vm.vert(p + d * r, T.uv(cell, min(1.0, k / sides * ucount), vv, region), c, d))
            vrings.append(ring)
        for r0, r1 in zip(vrings, vrings[1:]):
            if len(r0) == 1 and len(r1) == 1:
                continue
            if len(r1) == 1:
                for k in range(sides):
                    vm.face(r0[k], r0[k + 1], r1[0])
            elif len(r0) == 1:
                for k in range(sides):
                    vm.face(r0[0], r1[k + 1], r1[k])
            else:
                for k in range(sides):
                    vm.face(r0[k], r0[k + 1], r1[k + 1], r1[k])
    if tip and vrings and len(vrings[-1]) > 1:
        # close the last ring with a fan
        ring = vrings[-1]
        p = pts[-1] + frames[-1][0] * (radii[-1] * 0.8 + 0.01)
        apex = vm.vert(p, ring[0] and vm.uvs[ring[0]], tuple(x * 0.8 for x in col), frames[-1][0])
        for k in range(sides):
            vm.face(ring[k], ring[k + 1], apex)
    return strips


def _orth(a, nrm):
    a = V(a).normalized()
    nrm = V(nrm) - a * V(nrm).dot(a)
    if nrm.length < 1e-6:
        nrm = a.orthogonal()
    return a, nrm.normalized()


def leaf(vm, base, axis, nrm, L_, W, cell="leaf oak", tint=WHITE, ncen=None, mixr=0.55, double=False,
         curl=0.07, region=(0, 0, 1, 1), droop=0.05, shape="ovate"):
    """One leaf / petal polygon, 4 triangles (ovate) folded along the midrib; local frame: axis (a), normal
    (n, the visible side), right = a x n. Vertex normals blend the face normal with the direction away from `ncen`."""
    a, n = _orth(axis, nrm)
    right = a.cross(n)
    b = V(base)
    if shape == "pointy":
        wpos = 0.36
    elif shape == "round":
        wpos = 0.5
    else:
        wpos = 0.42
    pm = b + a * (wpos * L_) + n * (curl * L_)
    pt = b + a * L_ + n * (-droop * L_)
    if shape == "diamond":
        pl = b + a * (wpos * L_) - right * (W / 2) + n * (-0.16 * W)
        pr = b + a * (wpos * L_) + right * (W / 2) + n * (-0.16 * W)
        pt = b + a * L_ + n * (-droop * 1.4 * L_)
    else:
        pl = b + a * (wpos * L_) - right * (W / 2) + n * (0.01 * L_)
        pr = b + a * (wpos * L_) + right * (W / 2) + n * (0.01 * L_)

    def nrmf(p, sgn=1):
        nn = n * sgn
        if ncen is not None:
            rad = (p - ncen)
            if rad.length > 1e-6:
                nn = (nn * (1 - mixr) + rad.normalized() * mixr * sgn)
        return nn

    uvs = {"b": T.uv(cell, 0.5, 0.0, region), "r": T.uv(cell, 1.0, wpos, region), "m": T.uv(cell, 0.5, wpos, region),
           "t": T.uv(cell, 0.5, 1.0, region), "l": T.uv(cell, 0.0, wpos, region)}
    vb = vm.vert(b, uvs["b"], tint, nrmf(b))
    vr = vm.vert(pr, uvs["r"], tint, nrmf(pr))
    vt = vm.vert(pt, uvs["t"], tint, nrmf(pt))
    vl = vm.vert(pl, uvs["l"], tint, nrmf(pl))
    if shape == "diamond":
        vm.face(vb, vr, vt)
        vm.face(vb, vt, vl)
        if double:
            off = -n * 0.004
            bb = vm.vert(b + off, uvs["b"], tint, nrmf(b, -1))
            br = vm.vert(pr + off, uvs["r"], tint, nrmf(pr, -1))
            bt = vm.vert(pt + off, uvs["t"], tint, nrmf(pt, -1))
            bl = vm.vert(pl + off, uvs["l"], tint, nrmf(pl, -1))
            vm.face(bb, bt, br)
            vm.face(bb, bl, bt)
        return
    vmid = vm.vert(pm, uvs["m"], tint, nrmf(pm))
    vm.face(vb, vr, vmid)
    vm.face(vmid, vr, vt)
    vm.face(vmid, vt, vl)
    vm.face(vb, vmid, vl)
    if double:
        off = -n * 0.004
        bb = vm.vert(b + off, uvs["b"], tint, nrmf(b, -1))
        br = vm.vert(pr + off, uvs["r"], tint, nrmf(pr, -1))
        bm_ = vm.vert(pm + off, uvs["m"], tint, nrmf(pm, -1))
        bt = vm.vert(pt + off, uvs["t"], tint, nrmf(pt, -1))
        bl = vm.vert(pl + off, uvs["l"], tint, nrmf(pl, -1))
        vm.face(bb, bm_, br)
        vm.face(bm_, bt, br)
        vm.face(bm_, bl, bt)
        vm.face(bb, bl, bm_)


def star_leaf(vm, base, axis, nrm, size, cell="leaf maple", tint=WHITE, ncen=None, mixr=0.55, double=False,
              lobes=5, region=(0, 0, 1, 1)):
    """Palmate (maple) leaf: fan around a hub, `lobes` lobes with notches (about 10-12 triangles)."""
    a, n = _orth(axis, nrm)
    right = a.cross(n)
    b = V(base)
    hub = b + a * (0.18 * size)
    pts = []
    for i in range(lobes * 2 + 1):
        t = i / (lobes * 2)
        ang = math.radians(-78 + 156 * t)
        r = size * (1.0 if i % 2 == 0 else 0.52)
        if i % 2 == 0:
            r *= 0.88 + 0.12 * math.cos(ang)
        d = a * math.cos(ang) + right * math.sin(ang)
        p = hub + d * r + n * (-0.04 * size * (r / size))
        pts.append((p, ang, r))

    def nrmf(p, sgn=1):
        nn = n * sgn
        if ncen is not None:
            rad = (p - ncen)
            if rad.length > 1e-6:
                nn = nn * (1 - mixr) + rad.normalized() * mixr * sgn
        return nn

    def uvp(p):
        d = p - hub
        x, y = d.dot(right), d.dot(a)
        return T.uv(cell, 0.5 + x / (2.0 * size * 1.02), 0.12 + (0.18 * size + y) / (1.5 * size), region)

    hubv = vm.vert(hub + n * (0.05 * size), uvp(hub), tint, nrmf(hub))
    vs = [vm.vert(p, uvp(p), tint, nrmf(p)) for p, _, _ in pts]
    for v0, v1 in zip(vs, vs[1:]):
        vm.face(hubv, v1, v0)    # lobes run left -> right (clockwise seen from +n), so the face order is reversed
    sb = vm.vert(b - right * 0.04 * size, T.uv(cell, 0.47, 0.0, region), tint, nrmf(b))
    sc = vm.vert(b + right * 0.04 * size, T.uv(cell, 0.53, 0.0, region), tint, nrmf(b))
    vm.face(sb, sc, hubv)
    if double:
        off = -n * 0.004
        hb = vm.vert(hub + n * (0.05 * size) + off, uvp(hub), tint, nrmf(hub, -1))
        ws = [vm.vert(p + off, uvp(p), tint, nrmf(p, -1)) for p, _, _ in pts]
        for v0, v1 in zip(ws, ws[1:]):
            vm.face(hb, v0, v1)


def ico(vm, c, R, sub=1, scale=(1, 1, 1), jag=0.0, seed=0, uvf=None, col=WHITE, flat_bottom=0.0, ncen=None,
        smooth=True):
    """Closed noise-displaced icosphere. uvf(p_local_unit) -> uv. Returns the vertices."""
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=sub, radius=1.0)
    c = V(c)
    mp = {}
    for v in tmp.verts:
        u = v.co.copy()
        d = 1.0 + jag * noise.noise(u * 1.9 + V((seed * 1.37 % 97, seed * 2.11 % 53, 0.0)))
        p = V((u.x * d * scale[0], u.y * d * scale[1], u.z * d * scale[2]))
        if flat_bottom and p.z < -flat_bottom * R:
            p.z = -flat_bottom * R
        pos = c + p * R
        nn = (pos - ncen) if ncen is not None else u
        mp[v] = vm.vert(pos, uvf(u) if uvf else (0.5, 0.5), col, nn if smooth else None)
    for f in tmp.faces:
        vm.face(*[mp[v] for v in f.verts])
    tmp.free()
    return list(mp.values())


def planar_uv(cell, region=(0, 0, 1, 1), scale=1.0):
    return lambda u: T.uv(cell, 0.5 + 0.5 * u[0] * scale, 0.5 + 0.5 * u[1] * scale, region)


def lathe(vm, profile, sides, centre=(0, 0, 0), cell="mushroom red", region=(0, 0, 1, 1), mode="planar", col=WHITE,
          rmax=None, rot=0.0, sub_uv=None):
    """Surface of revolution; profile [(r, z)] bottom -> top. mode 'planar': UV from x,y (cap top view);
    'cyl': u around, v along the profile."""
    rmax = rmax or max(r for r, _ in profile) or 1.0
    rings = []
    cen = V(centre)
    for i, (r, z) in enumerate(profile):
        # profile normal
        i0, i1 = max(i - 1, 0), min(i + 1, len(profile) - 1)
        dr, dz = profile[i1][0] - profile[i0][0], profile[i1][1] - profile[i0][1]
        nl = math.hypot(dr, dz) or 1.0
        nr, nz = dz / nl, -dr / nl
        if r <= 1e-5:
            p = cen + V((0, 0, z))
            uvp = T.uv(cell, 0.5, 0.5, region) if mode == "planar" else T.uv(cell, 0.5, i / (len(profile) - 1), region)
            rings.append([vm.vert(p, uvp, col, V((0, 0, 1 if nz >= 0 else -1)))])
            continue
        ring = []
        for k in range(sides + 1):
            th = rot + 2 * math.pi * (k % sides) / sides
            x, y = r * math.cos(th), r * math.sin(th)
            if mode == "planar":
                uvp = T.uv(cell, 0.5 + 0.5 * x / rmax, 0.5 + 0.5 * y / rmax, region)
            else:
                uvp = T.uv(cell, k / sides, i / (len(profile) - 1), region)
            ring.append(vm.vert(cen + V((x, y, z)), uvp, col, V((nr * math.cos(th), nr * math.sin(th), nz))))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        if len(r0) == 1 and len(r1) == 1:
            continue
        if len(r1) == 1:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[0])
        elif len(r0) == 1:
            for k in range(sides):
                vm.face(r0[0], r1[k + 1], r1[k])
        else:
            for k in range(sides):
                vm.face(r0[k], r0[k + 1], r1[k + 1], r1[k])
    return rings


def ribbon(vm, pts, widths, cell="blade stem", region=(0, 0, 0.5, 1), tint=WHITE, face=None, double=True,
           thick=0.004, ncen=None, mixr=0.0, vscale=1.0):
    """Strip along pts (width per point, 0 = tip), double-sided by default. `face` = preferred facing normal
    (the strip is oriented so its width direction is perpendicular to both the path and `face`)."""
    pts = [V(p) for p in pts]
    n = len(pts)
    face = V(face) if face is not None else UP
    rows, sides_ = [], []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        right = t.cross(face)
        if right.length < 1e-6:
            right = t.cross(V((1, 0, 0)))
        right.normalize()
        nrm = right.cross(t).normalized()
        sides_.append((right, nrm))
    for i, p in enumerate(pts):
        right, nrm = sides_[i]
        w = widths[i] / 2
        v = i / (n - 1) * vscale
        nn = nrm
        if ncen is not None:
            rad = p - ncen
            if rad.length > 1e-6:
                nn = (nrm * (1 - mixr) + rad.normalized() * mixr).normalized()
        if w <= 1e-5:
            rows.append(((vm.vert(p, T.uv(cell, 0.5, v, region), tint, nn),),
                         (vm.vert(p - nrm * thick, T.uv(cell, 0.5, v, region), tint, -nn),) if double else None))
        else:
            fr = (vm.vert(p - right * w, T.uv(cell, 0.0, v, region), tint, nn),
                  vm.vert(p + right * w, T.uv(cell, 1.0, v, region), tint, nn))
            bk = (vm.vert(p - right * w - nrm * thick, T.uv(cell, 0.0, v, region), tint, -nn),
                  vm.vert(p + right * w - nrm * thick, T.uv(cell, 1.0, v, region), tint, -nn)) if double else None
            rows.append((fr, bk))
    for (f0, b0), (f1, b1) in zip(rows, rows[1:]):
        # front: normal = nrm  (right x t = ... ) ; orientation checked: (l0,r0,r1,l1) is CCW seen from +nrm
        if len(f1) == 1:
            vm.face(f0[0], f0[1], f1[0])
            if b0 and b1:
                vm.face(b0[1], b0[0], b1[0])
        elif len(f0) == 1:
            vm.face(f0[0], f1[1], f1[0])
            if b0 and b1:
                vm.face(b0[0], b1[0], b1[1])
        else:
            vm.face(f0[0], f0[1], f1[1], f1[0])
            if b0 and b1:
                vm.face(b0[1], b0[0], b1[0], b1[1])


def palette_uv(k, jitter=(0.5, 0.5)):
    return T.uv("palette", jitter[0], jitter[1], T.swatch(4, k), inset=0.2)


def petal_region(k):
    return T.swatch(4, k)


# ------------------------------------------------------------------ build + finalize
def tri_total(objs):
    return sum(L.tri_count(o) for o in objs)


class VegBuild(L.Build):
    def __init__(self, asset_id, name, max_tris, realm, xy_tol=1.0, embed=0.12, props=None):
        p = {"eldoria_world": realm, "eldoria_solid": False, "eldoria_ground_embed": embed,
             "eldoria_pivot_note": "ground at the plant centre/trunk; crowns and patches are asymmetric, bbox-centre rule waived via xy tolerance"}
        p.update(props or {})
        super().__init__(asset_id, name, max_tris=max_tris, props=p, xy_tol=xy_tol)


def ao_by_height(hmax, lo=0.55, hi=1.0):
    return lambda z: lo + (hi - lo) * min(1.0, max(0.0, z / hmax))


def finalize(b, extra, replace=True):
    """QA (metres) -> stud scale -> .blend -> LOD/collision GLBs -> spec + build report (copy of gv_lib.finalize
    adapted for open vegetation sheets, no Greenvale trim processing)."""
    a = b.a
    blend = REPO / "assets/source" / f"{b.id}.blend"
    if blend.exists() and not replace:
        raise SystemExit(f"refusing to overwrite {blend}")
    qa = C.check_asset(a.collection)
    mods = b.module_stats()
    issues = list(qa["issues"])
    for m in mods:
        big = max(m["extent_m"]) / STUD
        if big >= L.STREAM_LIMIT_STUDS and not extra.get("allow_wide"):
            issues.append(f"module {m['name']}: extent {big:.1f} studs >= {L.STREAM_LIMIT_STUDS}")
    lod_stats = {}
    for n, (coll, _la) in sorted(b.lods.items()):
        objs = [o for o in coll.all_objects if o.type == "MESH"]
        t = sum(L.tri_count(o) for o in objs)
        lo, hi = L.bounds(objs)
        health = [L.mesh_health(o) for o in objs]
        bad = {k: sum(h[k] for h in health) for k in ("ngons", "nonmanifold", "inconsistent", "flipped", "degenerate")}
        if any(bad.values()):
            issues.append(f"LOD{n}: {bad}")
        lod_stats[n] = {"triangles": t, "extent_m": [round(v, 3) for v in (hi - lo)]}
    if issues:
        print("QA ISSUES", b.id, issues)
        raise SystemExit(f"QA failed for {b.id}: {issues}")
    lo, hi = L.bounds([o for o in a.collection.objects if o.type == "MESH"])
    dims_m = hi - lo
    col_stats = []
    for c in b.collision:
        me = c["obj"].data
        me.calc_loop_triangles()
        col_stats.append({"name": c["name"], "module": c["module"], "fidelity": c["fidelity"], "triangles": len(me.loop_triangles)})
    L.to_studs()
    qa2 = C.check_asset(a.collection)
    if not qa2["ok"]:
        raise SystemExit(f"QA after stud scaling failed for {b.id}: {qa2['issues']}")
    blend.parent.mkdir(parents=True, exist_ok=True)
    if blend.exists():
        blend.unlink()
    C.save_blend(blend)
    for im in bpy.data.images:
        if im.source == "FILE" and im.filepath.startswith("//"):
            im.filepath = str((blend.parent / im.filepath[2:]).resolve())
            im.reload()
    hits = C.scan_blend_for_absolute_paths(blend)
    if hits:
        print("WARNING absolute paths in .blend:", hits)
    exports = []
    exp_dir = REPO / "assets/export"
    if b.collision:
        p = L.export_glb(exp_dir / f"{b.id}-collision.glb", [c["obj"] for c in b.collision], materials=False)
        exports.append(p.name)
    for n, (coll, _la) in sorted(b.lods.items()):
        objs = [o for o in coll.all_objects if o.type == "MESH"]
        p = L.export_glb(exp_dir / f"{b.id}-lod{n}.glb", objs)
        exports.append(p.name)
    studs = [round(v * K, 3) for v in dims_m]
    tris0 = qa["tris"]
    report = {"id": b.id, "generator": extra.get("generator"), "blend": f"assets/source/{b.id}.blend",
              "triangles_lod0": tris0, "modules": mods, "lods": lod_stats, "collision": col_stats,
              "dimensions_m": [round(v, 3) for v in dims_m], "dimensions_studs": studs,
              "materials": qa["materials"], "extra_exports": exports,
              "qa": {k: qa[k] for k in ("ngons", "nonmanifold", "open", "inconsistent", "flipped", "degenerate")}}
    spec = {
        "id": b.id,
        "category": "environment",
        "subcategory": "vegetation",
        "description": extra["description"],
        "maxTriangles": extra["max_triangles"],
        "maxTrianglesPerMesh": extra["max_triangles"],
        "budgetBasis": "per-asset cap declared in the generator before measuring (LOD0 target 1500-3800 tris for trees; instance-friendly for scatter)",
        "dimensions": studs,
        "units": "studs (1 Blender unit = 1 stud = 0.28 m; GLB numbers are studs). ASSUMPTION, unverified in Studio: the importer reads 1 file unit as 1 stud (answered for the Greenvale GLBs, see docs/GREENVALE-STUDIO-IMPORT-TEST.md).",
        "scale": {"authoredIn": "metres", "scaledByOnSave": round(K, 6), "sceneUnitScale": STUD},
        "pivot": extra["pivot"],
        "front": "-Y in Blender (+Z in glTF); static geometry, anchored; plants are radially asymmetric, any yaw is valid",
        "streaming": f"extent < {int(L.STREAM_LIMIT_STUDS)} studs" + (" (waived, see notes)" if extra.get("allow_wide") else " (checked at generation)"),
        "realm": extra["realm"],
        "vegetation": extra["vegetation"],
        "modules": [{k: m[k] for k in ("name", "role", "triangles", "cell_origin_m", "cell_modules", "materials", "note")}
                    | {"extentStuds": [round(v * K, 2) for v in m["extent_m"]]} for m in mods],
        "lods": {f"lod{n}": {"triangles": s["triangles"], "export": f"assets/export/{b.id}-lod{n}.glb"} for n, s in lod_stats.items()},
        "collision": {"export": f"assets/export/{b.id}-collision.glb" if b.collision else None,
                      "proxies": col_stats,
                      "note": extra.get("collision_note", "no collision: foliage, flowers and ground cover never collide (CanCollide false)")},
        "materials": qa["materials"],
        "textures": {
            "convention": "docs/TRIM-SHEET-CONVENTION.md (atlas variant: docs/VEGETATION-KIT.md)",
            "sheet": f"{T.SHEET_NAME} (1024x1024, 4x4 cells of 256 px, 240 px core + 8 px wrapped gutter; RGB, no alpha)",
            "files": [f"assets/textures/envveg/{T.SHEET_NAME}-{k}.png" for k in ("albedo", "normal", "roughness")],
            "emissiveMask": "assets/textures/envveg/env-veg-trim-emissive.png (base sheet only; greyscale; only the glowing mushroom spots; not wired into the GLB)",
            "cells": extra.get("cells", []),
            "vertexColour": "Col (point domain, linear): per-instance tint x ambient-occlusion proxy; multiplies the albedo",
            "alpha": "none: leaf shapes are real polygons (no alpha cards), per the repo's no-alpha convention",
            "provenance": "procedural: tools/gen/veg_trim.py (+ veg_trim_realm.py for realm sheets) from fixed seeds (numpy FFT noise, Voronoi, analytic patterns); "
                          "no photo, scan, external image, generative service, concept board or Eldoria Design Pack content was read or derived",
            "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed",
            "studioStatus": "not uploaded; SurfaceAppearance not created; vertex-colour use in Studio unverified",
        },
        "source": f"assets/source/{b.id}.blend",
        "generator": extra["generator"],
        "provenance": "procedural (generated from code; no third-party meshes or textures; concept boards not used)",
        "license": "First-party, Eldoria Source-Available License; AI-assisted, ownership chain not legally reviewed (see docs/ENVIRONMENT-SLICE-CATALOG.md)",
        "reuseDecision": "built on tools/gen/common.py and gv_lib.Build (reuse); own atlas sheet because the Greenvale trim sheet has no leaf-card, petal or bark-variant cells; no external asset or dependency added",
        "approval": "candidate - not imported, not uploaded, not checked in Roblox Studio",
        "notes": extra.get("notes", ""),
    }
    sp = REPO / "assets/specs" / f"{b.id}.json"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    rp = REPO / "assets/reports" / f"{b.id}.build.json"
    rp.parent.mkdir(parents=True, exist_ok=True)
    rp.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"BUILT {b.id}: LOD0 {tris0} tris" + (", LODs " + ", ".join(f"L{n}={s['triangles']}" for n, s in lod_stats.items()) if lod_stats else "") + f", dims studs {studs}")
    return report


def _scale(vm, spec):
    k = spec.get("scale", 1.0)
    if k != 1.0:
        for v in vm.bm.verts:
            v.co *= k


ANCHOR_TOL = 0.014          # metres, same contact tolerance as the support audit (tools/audit_support.py)
ANCHOR_REPORT = []


def anchor_islands(vm, name="", tol=ANCHOR_TOL):
    """Support pass: every connected piece of the mesh must touch the ground or another supported piece.

    Pieces (islands of welded vertices) that hang in the air (leaf cards, berries, petals, twigs set slightly off their
    support) are moved the shortest way onto the nearest supported piece (down to 0.4 x the contact tolerance), nearest first,
    so chains settle from the ground up. The largest shift is reported in ANCHOR_REPORT."""
    from mathutils.bvhtree import BVHTree
    bm = vm.bm
    bm.verts.index_update()
    bm.verts.ensure_lookup_table()
    n = len(bm.verts)
    if not n:
        return 0
    par = list(range(n))

    def find(a):
        while par[a] != a:
            par[a] = par[par[a]]
            a = par[a]
        return a
    key = {}
    for v in bm.verts:
        k = (round(v.co.x, 4), round(v.co.y, 4), round(v.co.z, 4))
        j = key.setdefault(k, v.index)
        if j != v.index:
            par[find(v.index)] = find(j)
    for f in bm.faces:
        r = find(f.verts[0].index)
        for v in f.verts[1:]:
            par[find(v.index)] = r
    isl = {}
    for v in bm.verts:
        isl.setdefault(find(v.index), []).append(v.index)
    faces = {}
    for f in bm.faces:
        faces.setdefault(find(f.verts[0].index), []).append(f)
    ground = {r for r, vs in isl.items() if min(bm.verts[i].co.z for i in vs) <= tol}
    todo = {r for r in isl if r not in ground and r in faces}
    support = set(ground)
    moved, worst, shifts = 0, 0.0, []

    def bvh_of(roots):
        pts, polys, idx = [], [], {}
        for r in roots:
            for f in faces.get(r, ()):
                poly = []
                for v in f.verts:
                    if v.index not in idx:
                        idx[v.index] = len(pts)
                        pts.append(v.co.copy())
                    poly.append(idx[v.index])
                polys.append(tuple(poly))
        if not polys:
            return None, {}
        owner = {}
        k = 0
        for r in roots:
            for f in faces.get(r, ()):
                owner[k] = r
                k += 1
        return BVHTree.FromPolygons(pts, polys, all_triangles=False), owner

    def samples(r):
        out = []
        seen = set()
        for f in faces.get(r, ()):
            for e in f.edges:
                if e.index in seen:
                    continue
                seen.add(e.index)
                p, q = e.verts[0].co, e.verts[1].co
                m = min(10, max(1, int((q - p).length / 0.03)))
                for t in range(m + 1):
                    out.append(p.lerp(q, t / m))
        return out
    bm.edges.index_update()
    guard = 0
    while todo and guard < 400:
        guard += 1
        tree, _own = bvh_of(support)
        if tree is None:
            break
        ttree, town = bvh_of(todo)
        touched = {town[b] for _a, b in tree.overlap(ttree)}
        if touched:                       # triangles intersect: already in contact, settle without moving
            for r in touched:
                todo.discard(r)
                support.add(r)
            continue
        best = {}
        for r in todo:
            bd, bv = None, None
            for p in samples(r):
                loc, _n, _fi, d = tree.find_nearest(p)
                if loc is not None and (bd is None or d < bd):
                    bd, bv = d, loc - p
            if bd is not None:
                best[r] = (bd, bv)
        if not best:
            break
        dmin = min(d for d, _ in best.values())
        lim = max(dmin * 2.0, 0.06)
        done = [r for r, (d, _) in best.items() if d <= lim]
        for r in done:
            d, vec = best[r]
            if d > tol * 0.8:
                shift = vec * (1.0 - tol * 0.4 / d)
                lo = min(bm.verts[i].co.z for i in isl[r])
                if lo + shift.z < -0.01:            # never sink a piece below the ground line
                    shift.z = -0.01 - lo
                for i in isl[r]:
                    bm.verts[i].co += shift
                moved += 1
                worst = max(worst, shift.length)
                shifts.append(shift.length)
            todo.discard(r)
            support.add(r)
    ANCHOR_REPORT.append((name, moved, round(worst, 3), len(isl), len(ground), guard, sum(1 for x in shifts if x > 0.1)))
    return moved


def build_asset(spec):
    """spec: dict(id, name, realm, max_tris, make(vm, lod) -> None, lods=(1,2), col(b)->None, extra...)."""
    T.use(spec.get("sheet", "base"))
    b = VegBuild(spec["id"], spec["name"], spec["max_tris"], spec["realm"], spec.get("xy_tol", 1.5), spec.get("embed", 0.12))
    objs = []
    vm = VM(spec.get("seed", 1))
    spec["make"](vm, 0)
    _scale(vm, spec)
    anchor_islands(vm, spec["id"])
    obj = emit(b.a, vm, "MOD mesh")
    b.module("mesh", [obj], (0, 0, 0), (1, 1, 1), "scatter-piece", "single mesh, ground pivot")
    for n in spec.get("lods", (1, 2)):
        la = b.lod_asset(n)
        vl = VM(spec.get("seed", 1))
        spec["make"](vl, n)
        _scale(vl, spec)
        anchor_islands(vl, f"{spec['id']} LOD{n}")
        o = emit(la, vl, f"LOD{n}")
        o.hide_render = True
        o["eldoria_lod"] = n
    if spec.get("collide"):
        spec["collide"](b)
    return b
