"""Fur texture pilot for the red stag (creatures-deer-v1), Blender's bundled Python, own-work procedural maps. DRAFT.

Run with Blender's bundled Python (trusted script, writes files). Opt-in per species: only the stag is supported;
the flat-colour .blend, spec and QA of every species (rabbit, roedeer, ...) are not touched.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/creatures/fur_texture.py -- \
    [--src assets/source/creatures-deer-v1.blend] [--out-blend assets/source/creatures-deer-v1-fur.blend] \
    [--tex assets/textures/creatures/creatures-deer-v1] [--size 1024] [--work DIR] [--render DIR --engine eevee]

What it does: triangulate the 12 rigid parts, unwrap them into ONE shared 0..1 UV set (layer "FurUV", islands of all
parts packed together, no overlaps, checked by a raster test), give them ONE material "Deer_Fur", and write the three
maps (colour sRGB, OpenGL tangent normal, roughness; each <= 1024 px). Instead of a Cycles bake the maps are rasterised
straight from the rest-pose mesh: every texel knows its 3D point, normal, part and colour zone, so the strand
structure can follow the growth direction (flank: front to back and slightly down, legs: down, neck/head: along the
neck curve, ears and antlers: along their own axis). The old flat-colour zones (Deer_Coat, Deer_CoatDark, Deer_Belly,
Deer_White, Deer_Antler, Deer_AntlerBrown, Deer_Black) are read from the face materials and smoothed over the mesh
topology for soft transitions; the colours, scales and strand widths are own work chosen after looking at owner
reference photos (reference only, nothing sampled or copied). The tip colour QA of the flat species identifies colours
by material name; with one material it samples the baked colour map instead (same points, same expectation).
Deterministic (hash noise, no randomness). Intermediates (--work) stay git-ignored. Not verified in Roblox.
"""
import argparse
import hashlib
import json
import math
import struct
import sys
import zlib
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import deer as D  # noqa: E402  (palette, limbs, SPECIES; main guarded)
import fur_render as fr  # noqa: E402
import wildlife_common as wc  # noqa: E402

cr, cc = wc.cr, wc.cc
REPO = HERE.parents[2]
ASSET_ID = "creatures-deer-v1"
MATERIAL = "Deer_Fur"
UV_LAYER = "FurUV"
ZONES = [D.COAT, D.DARK, D.BELLY, D.WHITE, D.ANTLER, D.BROWN, D.BLACK]
Z_COAT, Z_DARK, Z_BELLY, Z_WHITE, Z_ANTLER, Z_BROWN, Z_BLACK = range(7)
# UV density per part relative to the unified texel density (head and neck are seen closest, legs and tail least).
ROOT_PART = "Torso"  # active object of the unwrap; a species module may name another part
PART_DENSITY = {"Head": 1.45, "Torso": 1.0, "Tail1": 0.6, "Tail2": 0.6}
LEG_DENSITY = 0.85
PAD = 5  # texels of edge padding for the maps

# sRGB 0..255, own palette (red deer, autumn coat): warm brown flank, dark shaggy neck, pale buff belly and rump.
C_COAT = np.array((158, 106, 66), np.float32) / 255
C_DARK = np.array((78, 51, 35), np.float32) / 255
C_BELLY = np.array((192, 154, 114), np.float32) / 255
C_WHITE = np.array((226, 206, 174), np.float32) / 255
C_LEG = np.array((92, 66, 50), np.float32) / 255
C_ANT_BASE = np.array((124, 94, 68), np.float32) / 255
C_ANT_TIP = np.array((226, 210, 176), np.float32) / 255
C_BLACK = np.array((27, 23, 22), np.float32) / 255
C_HOOF = np.array((38, 33, 30), np.float32) / 255


# --------------------------------------------------------------------------- noise
def _hash(ix, iy, iz, seed):
    h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
    h &= 0xFFFFFFFF
    h ^= h >> 13
    h = (h * 0x5bd1e995) & 0xFFFFFFFF
    h ^= h >> 15
    return (h & 0xFFFF).astype(np.float32) / 65535.0


def vnoise(q, seed):
    """Value noise in 0..1 at points q (N, 3)."""
    i = np.floor(q).astype(np.int64)
    f = (q - i).astype(np.float32)
    u = f * f * (3 - 2 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = ((u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1])
                     * (u[:, 2] if dz else 1 - u[:, 2]))
                out = out + w * _hash(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def frame(g):
    ref = np.where((np.abs(g[:, 2]) > 0.85)[:, None], np.array([1.0, 0, 0], np.float32), np.array([0, 0, 1.0], np.float32))
    a = np.cross(g, ref)
    a /= np.linalg.norm(a, axis=1, keepdims=True) + 1e-9
    return a.astype(np.float32), np.cross(g, a).astype(np.float32)


def aniso(P, fr_, lg, lw, seed):
    """Noise stretched along the growth direction: strand length lg, strand width lw (metres, scalars or arrays).

    fr_ = (g, a, b, origin, along0): P is taken relative to a per-texel anchor so a turning growth direction
    (neck curve, ear and antler axes) does not smear the pattern; along0 carries the arc length of the anchor."""
    g, a, b, o, a0 = fr_
    d = P - o
    q = np.stack([((d * g).sum(1) + a0) / lg, (d * a).sum(1) / lw, (d * b).sum(1) / lw], 1)
    return vnoise(q, seed)


def iso(P, scale, seed):
    return vnoise(P / scale, seed)


def sstep(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# --------------------------------------------------------------------------- mesh preparation
def part_objs():
    return {p: bpy.data.objects["Deer_" + p] for p in wc.PARTS}


def triangulate(me):
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    me.update()


def mark_seams(me):
    """One seam per closed tube/sac component: the cheapest path from its first to its last end along the underside
    (so every component unwraps into one disc instead of many strips)."""
    import heapq
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    for e in bm.edges:
        e.seam = False
    comp = components(len(bm.verts), np.array([[v.index for v in f.verts] for f in bm.faces]))
    for c in np.unique(comp):
        idx = np.where(comp == c)[0]
        if len(idx) < 12:
            continue
        p = np.array([tuple(bm.verts[i].co) for i in idx], np.float64)
        ctr = p.mean(0)
        q = p - ctr
        _, vec = np.linalg.eigh(q.T @ q)
        ax = vec[:, -1]
        ref = np.array([0, 0, -1.0]) - ax * np.dot(ax, [0, 0, -1.0])
        if np.linalg.norm(ref) < 0.3:
            ref = np.array([0, 1.0, 0]) - ax * ax[1]
        e1 = ref / np.linalg.norm(ref)
        e2 = np.cross(ax, e1)
        ang = np.arctan2(q @ e2, q @ e1)  # 0 = underside; the seam hugs +-pi (the side opposite... top) -> use 0
        cost = np.abs(ang) / math.pi  # seam along the underside (angle 0)
        along = q @ ax
        src, dst = int(np.argmin(along)), int(np.argmax(along))
        loc = {int(g): k for k, g in enumerate(idx)}
        dist = {src: 0.0}
        prev = {}
        heap = [(0.0, src)]
        while heap:
            d, k = heapq.heappop(heap)
            if k == dst:
                break
            if d > dist.get(k, 1e18):
                continue
            for e in bm.verts[int(idx[k])].link_edges:
                o = loc[e.other_vert(bm.verts[int(idx[k])]).index]
                w = e.calc_length() * 0.05 + (cost[k] + cost[o]) * 0.5 * 4.0 * e.calc_length() / (np.ptp(along) + 1e-9)
                nd = d + w
                if nd < dist.get(o, 1e18):
                    dist[o], prev[o] = nd, k
                    heapq.heappush(heap, (nd, o))
        k = dst
        while k in prev:
            a = bm.verts[int(idx[prev[k]])]
            b = bm.verts[int(idx[k])]
            for e in a.link_edges:
                if e.other_vert(a) == b:
                    e.seam = True
            k = prev[k]
    bm.to_mesh(me)
    bm.free()


def thicken_legs(objs, k_max=0.12):
    """Fur variant only: widen the legs near the body (smooth function of height, so both parts of a leg keep one
    shared surface). Scales x/z about the leg's own centre line; triangle counts and UVs are untouched."""
    for pname, o in objs.items():
        if not pname.startswith(("UpperLeg", "LowerLeg")):
            continue
        limb = D.FRONT if pname.endswith(("FL", "FR")) else D.BACK
        sign = 1 if pname.endswith("R") else -1
        ss = np.arange(0, limb.m - 1 + 1e-6, 0.1)
        cl = np.array([(sign * limb.pos(float(x)).x, limb.pos(float(x)).y, limb.pos(float(x)).z) for x in ss])
        me = o.data
        for v in me.vertices:
            r = cr.to_roblox(v.co)
            c = cl[np.argmin(((cl - np.array(tuple(r))) ** 2).sum(1))]
            ry = np.array([r.y])
            if pname.endswith(("FL", "FR")):  # front legs: bulge peaks mid-height and fades before the shoulder
                k = 1 + 0.08 * float((sstep(ry, 2.2, 3.0) * (1 - sstep(ry, 3.2, 3.9)))[0])
            else:
                k = 1 + k_max * float(sstep(ry, 2.2, 3.7)[0])
            r2 = Vector((c[0] + (r.x - c[0]) * k, r.y, c[2] + (r.z - c[2]) * k))
            v.co = cr.to_blender(r2)
        me.update()


def unwrap(objs):
    """One shared UV set over all parts: smart project, equal texel density, per-part density, one pack."""
    for o in objs.values():
        me = o.data
        for layer in list(me.uv_layers):
            me.uv_layers.remove(layer)
        me.uv_layers.new(name=UV_LAYER)
    for o in objs.values():
        mark_seams(o.data)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs.values():
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[ROOT_PART]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=0.004, correct_aspect=True)
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    for part, o in objs.items():  # per-part density: scale every island about its own centre
        k = PART_DENSITY.get(part, LEG_DENSITY)
        if k == 1.0:
            continue
        me = o.data
        uv = np.zeros(len(me.loops) * 2, np.float32)
        me.uv_layers[UV_LAYER].uv.foreach_get("vector", uv)
        uv = uv.reshape(-1, 2)
        polys = np.zeros((len(me.polygons), 3), np.int64)
        me.polygons.foreach_get("vertices", polys.ravel())
        for isl in uv_islands(me, polys, uv):
            idx = np.concatenate([[3 * f, 3 * f + 1, 3 * f + 2] for f in isl])
            c = (uv[idx].min(0) + uv[idx].max(0)) / 2
            uv[idx] = c + (uv[idx] - c) * math.sqrt(k)
        me.uv_layers[UV_LAYER].uv.foreach_set("vector", uv.ravel())
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="SCALED", margin=0.006, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")


def uv_islands(me, polys, uv):
    """Face groups joined by edges whose UVs coincide on both ends."""
    n = len(polys)
    parent = list(range(n))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    seen = {}
    for f in range(n):
        for k in range(3):
            a, b = int(polys[f, k]), int(polys[f, (k + 1) % 3])
            ua, ub = tuple(np.round(uv[3 * f + k], 4)), tuple(np.round(uv[3 * f + (k + 1) % 3], 4))
            key = (min(a, b), max(a, b))
            sig = (ua, ub) if a < b else (ub, ua)
            if key in seen and seen[key][1] == sig:
                parent[find(f)] = find(seen[key][0])
            else:
                seen.setdefault(key, (f, sig))
    groups = {}
    for f in range(n):
        groups.setdefault(find(f), []).append(f)
    return list(groups.values())


def components(nv, polys):
    parent = list(range(nv))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    for t in polys:
        parent[find(int(t[1]))] = find(int(t[0]))
        parent[find(int(t[2]))] = find(int(t[0]))
    return np.array([find(i) for i in range(nv)])


# --------------------------------------------------------------------------- gather mesh tables
class Tables:
    def __init__(self, objs):
        pos, nrm, part, comp, wts, tri, tri_uv, tri_part, axis = [], [], [], [], [], [], [], [], []
        off = 0
        self.part_names = list(objs)
        for pi, (pname, o) in enumerate(objs.items()):
            me = o.data
            nv = len(me.vertices)
            p = np.zeros(nv * 3, np.float32)
            me.vertices.foreach_get("co", p)
            n = np.zeros(nv * 3, np.float32)
            me.vertices.foreach_get("normal", n)
            polys = np.zeros((len(me.polygons), 3), np.int64)
            me.polygons.foreach_get("vertices", polys.ravel())
            mi = np.zeros(len(me.polygons), np.int64)
            me.polygons.foreach_get("material_index", mi)
            names = [m.name for m in me.materials]
            zone = np.array([ZONES.index(names[i]) for i in mi])
            uv = np.zeros(len(me.loops) * 2, np.float32)
            me.uv_layers[UV_LAYER].uv.foreach_get("vector", uv)
            uv = uv.reshape(-1, 3, 2)
            w = zone_weights(nv, polys, zone)
            comp_ids = components(nv, polys)
            ax = comp_axes(p.reshape(-1, 3), comp_ids)
            pos.append(p.reshape(-1, 3))
            nrm.append(n.reshape(-1, 3))
            part += [pi] * nv
            comp.append(comp_ids + off)  # unique across parts
            wts.append(w)
            axis.append(ax)
            tri.append(polys + off)
            tri_uv.append(uv)
            tri_part += [pi] * len(polys)
            off += nv
        self.pos, self.nrm = np.concatenate(pos), np.concatenate(nrm)
        self.part, self.comp, self.w = np.array(part), np.concatenate(comp), np.concatenate(wts)
        self.axis = np.concatenate(axis)
        self.tri, self.tri_uv, self.tri_part = np.concatenate(tri), np.concatenate(tri_uv), np.array(tri_part)


def zone_weights(nv, polys, zone):
    """Per-vertex zone weights: adjacent-face average, then Laplacian smoothing over the mesh (soft transitions).

    Fur zones get more smoothing than the surfaces with their own material (nose, hooves, antlers)."""
    w = np.zeros((nv, len(ZONES)), np.float32)
    for k in range(3):
        np.add.at(w, (polys[:, k], zone), 1.0)
    w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
    edges = np.concatenate([polys[:, [0, 1]], polys[:, [1, 2]], polys[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    deg = np.bincount(edges[:, 0], minlength=nv).astype(np.float32)
    out = w.copy()
    for it in range(5):
        acc = np.zeros_like(out)
        np.add.at(acc, edges[:, 0], out[edges[:, 1]])
        out = 0.5 * out + 0.5 * acc / np.maximum(deg, 1)[:, None]
        if it == 1:
            hard = out[:, Z_BLACK:Z_BLACK + 1].copy()  # nose, eyes, hooves keep a tighter edge than the fur
    out[:, Z_BLACK:Z_BLACK + 1] = hard
    return out


def comp_axes(p, comp):
    """Principal axis of every connected component (ears, antler tines, eyes) as a per-vertex vector."""
    ax = np.zeros((len(p), 6), np.float32)  # axis (3) and component centroid (3)
    for c in np.unique(comp):
        m = comp == c
        ax[m, 3:] = p[m].mean(0)
        if m.sum() < 4:
            ax[m, :3] = (0, 0, 1)
            continue
        q = p[m] - p[m].mean(0)
        _, v = np.linalg.eigh(q.T @ q)
        ax[m, :3] = v[:, -1]
    return ax


# --------------------------------------------------------------------------- rasterise
def rasterise(tb, size):
    tri_id = -np.ones((size, size), np.int32)
    bary = np.zeros((size, size, 3), np.float32)
    strict = np.zeros((size, size), np.int32)
    ys, xs = np.mgrid[0:size, 0:size]
    for t in range(len(tb.tri)):
        uv = tb.tri_uv[t] * size
        x0, x1 = int(max(np.floor(uv[:, 0].min()), 0)), int(min(np.ceil(uv[:, 0].max()), size - 1))
        y0, y1 = int(max(np.floor(uv[:, 1].min()), 0)), int(min(np.ceil(uv[:, 1].max()), size - 1))
        if x1 < x0 or y1 < y0:
            continue
        px = xs[y0:y1 + 1, x0:x1 + 1] + 0.5
        py = ys[y0:y1 + 1, x0:x1 + 1] + 0.5
        (ax, ay), (bx, by), (cx, cy) = uv
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-12:
            continue
        l0 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / den
        l1 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= -1e-6) & (l1 >= -1e-6) & (l2 >= -1e-6)
        sub = (slice(y0, y1 + 1), slice(x0, x1 + 1))
        strict[sub] += ((l0 > 1e-4) & (l1 > 1e-4) & (l2 > 1e-4)).astype(np.int32)
        take = inside & (tri_id[sub] < 0)
        tri_id[sub][take] = t
        bary[sub][take] = np.stack([l0, l1, l2], -1)[take]
    return tri_id, bary, strict


def dilate(a, valid, n):
    a, valid = a.copy(), valid.copy()
    for _ in range(n):
        new = valid.copy()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sv, sa = np.roll(valid, (dy, dx), (0, 1)), np.roll(a, (dy, dx), (0, 1))
            m = (~new) & sv
            a[m] = sa[m]
            new |= m
        valid = new
    return a


# --------------------------------------------------------------------------- surface model
def head_curve():
    """Centre line of neck and head in Blender metres (samples and unit tangents)."""
    s = np.arange(0, D.HEAD.m - 1 + 1e-6, 0.05)
    pts = np.array([tuple(cr.to_blender(D.HEAD.pos(float(x)))) for x in s], np.float32)
    tan = np.gradient(pts, axis=0)
    tan /= np.linalg.norm(tan, axis=1, keepdims=True)
    return s.astype(np.float32), pts, tan


def surface(tb, tri_id, bary, valid):
    """Per-texel attributes at the valid texels: position, normal, zone weights, growth direction, tags."""
    t = tri_id[valid]
    b = bary[valid]
    vi = tb.tri[t]  # (N, 3) global vertex ids
    P = np.einsum("nk,nkc->nc", b, tb.pos[vi])
    N = np.einsum("nk,nkc->nc", b, tb.nrm[vi])
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    W = np.einsum("nk,nkc->nc", b, tb.w[vi])
    part = tb.tri_part[t]
    comp = tb.comp[vi[:, 0]]
    ax, cen = tb.axis[vi[:, 0], :3], tb.axis[vi[:, 0], 3:]
    pn = np.array(tb.part_names)[part]
    g = np.zeros_like(P)
    back, down = np.array([0, 1.0, 0], np.float32), np.array([0, 0, -1.0], np.float32)
    # torso: front to back, flanks also slightly down
    m = pn == "Torso"
    g[m] = back + down * 0.18
    m = np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
    g[m] = down
    m = np.char.startswith(pn, "Tail")
    g[m] = back * 0.3 + down
    # head: along the neck curve; ears, antler tines and eyes follow their own axis
    s_curve, pts, tan = head_curve()
    arc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]).astype(np.float32)
    s_tex = np.zeros(len(P), np.float32)
    origin = np.zeros_like(P)
    along0 = np.zeros(len(P), np.float32)
    m = np.where(pn == "Head")[0]
    comp_sizes = {c: n for c, n in zip(*np.unique(tb.comp[tb.part == tb.part_names.index("Head")], return_counts=True))}
    main_comp = max(comp_sizes, key=comp_sizes.get)
    for lo in range(0, len(m), 20000):
        sel = m[lo:lo + 20000]
        d = ((P[sel][:, None, :] - pts[None]) ** 2).sum(2)
        k = d.argmin(1)
        g[sel] = tan[k]
        s_tex[sel] = s_curve[k]
        origin[sel], along0[sel] = pts[k], arc[k]
    other = (pn == "Head") & (comp != main_comp)
    g[other] = ax[other]
    origin[other], along0[other] = cen[other], 0.0
    g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
    capw = sstep(np.abs((N * g).sum(1)), 0.35, 0.8) * ((pn == "Torso") | np.char.startswith(pn, "Tail"))  # rump, chest
    g = g * (1 - capw)[:, None] + down * capw[:, None]
    g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
    return dict(origin=origin, along0=along0, P=P, N=N, W=W, g=g, pn=pn, s=s_tex, other=other, comp=comp, t=t)


def fur_maps(S):
    """Colour (0..1 sRGB), height (0..1) and roughness (0..1) for every valid texel."""
    P, N, W, pn = S["P"], S["N"], S["W"], S["pn"]
    n = len(P)
    fr_ = (S["g"],) + frame(S["g"]) + (S["origin"], S["along0"])

    # zone colours (fur zones renormalised so a texel is always a blend of the four coat colours)
    fw = W[:, :4] / np.maximum(W[:, :4].sum(1, keepdims=True), 1e-6)
    big = iso(P, 0.14, 11)
    mott = iso(P, 0.05, 12)
    zs, ys = P[:, 1] / cc.STUD_M, P[:, 2] / cc.STUD_M  # Roblox z (front = -z) and height in studs
    isleg = np.char.startswith(pn.astype(str), "UpperLeg") | np.char.startswith(pn.astype(str), "LowerLeg")
    # Chest, shoulder and neck colour is ONE smooth field of position, replacing the per-part zone weights there
    # (the head tube and the torso carry different Deer_CoatDark/Deer_Belly weights, which showed as a straight
    # edge where the neck enters the chest). Ears (own components) and the face keep their zones.
    zone_area = (pn == "Torso") + ((pn == "Head") & ~S["other"]) * (1 - sstep(S["s"], 3.6, 4.8))  # fades along the neck
    mo = (sstep(-zs, 0.8, 1.7) * zone_area * (~isleg)).astype(np.float32)
    nd = ((0.12 + 0.7 * sstep(-zs, 2.1, 3.9)) * (0.6 + 0.4 * sstep(ys, 3.2, 4.5))).astype(np.float32)
    pos = np.stack([1 - nd, nd, 0 * nd, 0 * nd], 1)
    fw = fw * (1 - mo[:, None]) + pos * mo[:, None]
    # soften zone borders with noise so they are ragged like real fur
    fw = np.clip(fw + (iso(P, 0.025, 13)[:, None] - 0.5) * 0.35, 0, None)
    fw /= fw.sum(1, keepdims=True) + 1e-9
    col = (fw[:, 0:1] * C_COAT + fw[:, 1:2] * C_DARK + fw[:, 2:3] * C_BELLY + fw[:, 3:4] * C_WHITE)
    # the neck tube meets the chest at a geometric crease that lights about 20 % darker on the neck side: lift the
    # colour of the front/underside of the neck tube toward its base (smooth in s and in facing; sides, top, ears and
    # face untouched). Recorded in the spec as textured.lightingCompensation.
    facing = sstep(-0.6 * N[:, 1] - 0.8 * N[:, 2], 0.1, 0.55)
    col = col * (1 + 0.2 * ((pn == "Head") & ~S["other"]) * (1 - sstep(S["s"], 2.2, 4.2)) * facing)[:, None]
    # darker lower legs and a dark shaggy neck (follows the photo references: legs and neck read darker than the flank)
    leg = sstep(1.3 - P[:, 2], 0.0, 0.8) * ((pn != "Head") & (pn != "Torso") & (np.char.find(pn.astype(str), "Tail") < 0))
    leg *= 1 - fw[:, 2] * 0.85  # pale pasterns stay pale
    col = col * (1 - leg[:, None] * 0.85) + C_LEG * leg[:, None] * 0.85
    # darker face / muzzle toward the nose and gradual shoulder darkening
    face = ((pn == "Head") * sstep(S["s"], 4.6, 6.2)).astype(np.float32) * (1 - fw[:, 2]) * 0.35
    col = col * (1 - face[:, None]) + C_DARK * 1.15 * face[:, None]

    # strand structure (longer hair on the dark mane)
    mane = np.clip(fw[:, 1], 0, 1)
    lg_mul = 1 + 1.6 * mane
    clump = aniso(P, fr_, 0.10 * lg_mul, 0.013, 21)
    lwk = np.where(isleg | np.char.startswith(pn.astype(str), "Tail"), 0.5, 1.0).astype(np.float32)  # thin parts: finer hair
    strand = aniso(P, fr_, 0.040 * lg_mul, 0.0048 * lwk, 22)
    fine = aniso(P, fr_, 0.016, 0.0024 * lwk, 23)
    fine2 = aniso(P, fr_, 0.010, 0.0016 * lwk, 24)
    c = lambda x, k: 0.5 + (x - 0.5) * k  # noqa: E731 contrast
    mod = ((clump - 0.5) * 0.28 + (c(strand, 1.5) - 0.5) * 0.62 + (c(fine, 1.4) - 0.5) * 0.45
           + (fine2 - 0.5) * 0.22 + (big - 0.5) * 0.30 + (mott - 0.5) * 0.18)
    # surfaces facing along the growth direction (rump end, hoof and nose tips) cut the strands across: calm them
    calm = 1 - 0.7 * sstep(np.abs((N * S["g"]).sum(1)), 0.4, 0.9)
    mod = mod * calm * (1 - 0.45 * (lwk < 1))
    lum = col.mean(1, keepdims=True)
    col = lum + (col - lum) * (1 - mod[:, None] * 0.3)  # darker strands are a little more saturated
    col = col * (1 + mod[:, None])
    # pale guard-hair tips and a dark undercoat seen between the strands
    tips = sstep(fine, 0.72, 0.95) * (0.35 + 0.65 * sstep(strand, 0.4, 0.8)) * (1 - 0.6 * mane) * calm
    col = col + (np.array([0.20, 0.15, 0.10], np.float32) * tips[:, None]) * (1 - 0.7 * fw[:, 1:2])
    under = sstep(1 - strand, 0.78, 0.97) * 0.28 * calm
    col = col * (1 - under[:, None]) + col * np.array([0.55, 0.50, 0.48], np.float32) * under[:, None]
    # belly and rump get a bit of softer, longer wool: lower contrast
    soft = np.clip(fw[:, 2] + fw[:, 3], 0, 1)
    col = col * (1 - soft[:, None] * 0.15) + lum * soft[:, None] * 0.15
    height = 0.42 * c(strand, 1.5) + 0.28 * c(fine, 1.3) + 0.15 * fine2 + 0.15 * clump
    rough = 0.74 + 0.16 * (fine - 0.5) + 0.10 * (strand - 0.5) - 0.06 * tips

    # --- surfaces with their own material: antlers, hooves, nose pad, eyes
    ant_w = np.clip(W[:, Z_ANTLER] + W[:, Z_BROWN], 0, 1)
    ant = sstep(ant_w + (iso(P, 0.02, 31) - 0.5) * 0.3, 0.4, 0.6)
    tipw = np.clip(W[:, Z_ANTLER] / np.maximum(ant_w, 1e-6), 0, 1)
    tipw = sstep(tipw + (iso(P, 0.012, 32) - 0.5) * 0.4, 0.12, 0.5)
    ridge = aniso(P, fr_, 0.12, 0.0045, 33)
    ridge2 = aniso(P, fr_, 0.05, 0.0022, 34)
    knob = iso(P, 0.0075, 35)
    base_w = 1 - tipw
    a_h = 0.55 * c(ridge, 1.6) + 0.2 * ridge2 + 0.25 * knob * (0.35 + 0.65 * base_w)
    a_col = C_ANT_BASE * (1 - tipw[:, None]) + C_ANT_TIP * tipw[:, None]
    a_col = a_col * 0.7 + (C_ANT_TIP * 0.8 + C_ANT_BASE * 0.2) * 0.3 * (0.4 + 0.6 * ridge2)[:, None]
    a_col = a_col * (0.62 + 0.55 * a_h)[:, None] + np.array([0.02, 0.015, 0.01], np.float32) * knob[:, None]
    a_rough = 0.62 + 0.22 * (ridge2 - 0.5) - 0.08 * tipw
    col = col * (1 - ant[:, None]) + a_col * ant[:, None]
    height = height * (1 - ant) + a_h * ant
    rough = rough * (1 - ant) + a_rough * ant

    blk = sstep(W[:, Z_BLACK] + (iso(P, 0.012, 41) - 0.5) * 0.25, 0.35, 0.6)
    hoof = (P[:, 2] < 0.1).astype(np.float32)
    nose = ((pn == "Head") & (S["s"] > 7.0)).astype(np.float32)
    eye = ((pn == "Head") & (~(S["s"] > 7.0)) & S["other"]).astype(np.float32)
    ridges_h = aniso(P, fr_, 0.05, 0.003, 42)
    pores = iso(P, 0.0028, 43)
    b_col = (C_BLACK * (1 - hoof[:, None]) + C_HOOF * hoof[:, None]) * (0.85 + 0.3 * (ridges_h * hoof + pores * nose + 0.5 * (1 - hoof - nose))[:, None])
    b_col = b_col * (1 - eye[:, None]) + np.array([0.06, 0.045, 0.04], np.float32) * eye[:, None]
    b_h = 0.5 + 0.35 * (ridges_h - 0.5) * hoof + 0.4 * (pores - 0.5) * nose
    b_rough = 0.5 - 0.15 * hoof - 0.2 * nose - 0.42 * eye + 0.05 * (pores - 0.5)
    col = col * (1 - blk[:, None]) + b_col * blk[:, None]
    height = height * (1 - blk) + b_h * blk
    rough = rough * (1 - blk) + b_rough * blk
    return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)


# --------------------------------------------------------------------------- maps and files
def write_png(path, arr):
    """Deterministic PNG (filter 0, zlib 9, no ancillary chunks); arr = top-down uint8 (h, w) or (h, w, 3)."""
    h, w = arr.shape[:2]
    ctype = 0 if arr.ndim == 2 else 2
    raw = b"".join(b"\x00" + arr[y].tobytes() for y in range(h))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(png)


def to_u8(a):
    return np.clip(np.rint(a * 255), 0, 255).astype(np.uint8)


def build_maps(tb, size, normal_strength=3.2):
    tri_id, bary, strict = rasterise(tb, size)
    valid = tri_id >= 0
    overlap = int((strict > 1).sum())
    S = surface(tb, tri_id, bary, valid)
    col, h, rough = fur_maps(S)
    cmap = np.zeros((size, size, 3), np.float32)
    hmap = np.zeros((size, size), np.float32)
    rmap = np.zeros((size, size), np.float32)
    cmap[valid], hmap[valid], rmap[valid] = col, h, rough
    cmap, hmap, rmap = dilate(cmap, valid, PAD), dilate(hmap, valid, PAD + 1), dilate(rmap, valid, PAD)
    # OpenGL tangent-space normal from the height field in UV space (rows run bottom-up, +V = +G)
    dhdu = (np.roll(hmap, -1, 1) - np.roll(hmap, 1, 1)) * 0.5
    dhdv = (np.roll(hmap, -1, 0) - np.roll(hmap, 1, 0)) * 0.5
    nx, ny = -normal_strength * dhdu, -normal_strength * dhdv
    nz = np.ones_like(nx)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    nmap = np.stack([nx / ln, ny / ln, nz / ln], -1) * 0.5 + 0.5
    return dict(color=cmap, normal=nmap, roughness=rmap, valid=valid, overlap=overlap, tri_id=tri_id, bary=bary)


def save_maps(m, tex_dir, work):
    paths = {}
    for role, suffix, arr in (("color", "color", to_u8(m["color"])), ("normal", "normal", to_u8(m["normal"])),
                              ("roughness", "roughness", to_u8(m["roughness"]))):
        path = Path(tex_dir) / f"{ASSET_ID}_{suffix}.png"
        write_png(path, np.ascontiguousarray(arr[::-1]))  # rows were bottom-up (V up)
        paths[role] = path
    if work:
        Path(work).mkdir(parents=True, exist_ok=True)
        write_png(Path(work) / "valid.png", np.ascontiguousarray((m["valid"][::-1] * 255).astype(np.uint8)))
    return paths


# --------------------------------------------------------------------------- QA
def tip_check_textured(tb, objs, colour_map, size):
    """Same checks as wildlife_common.qa (faces near a point must carry the claimed colour), but the colour is
    sampled from the baked colour map at the face's UV centroid and compared with the palette colour."""
    results, errors = [], []
    for part, pt, radius, mat in D.SPECIES.tip_checks:
        pi = tb.part_names.index(part)
        sel = np.where(tb.tri_part == pi)[0]
        cen = tb.pos[tb.tri[sel]].mean(1)
        want = np.array(cc.PALETTE[mat][0], np.float32) / 255
        pt_b = np.array(cr.to_blender(Vector(pt)), np.float32)
        near = sel[np.linalg.norm(cen - pt_b, axis=1) <= radius * cc.STUD_M]
        hit = 0
        for t in near:
            u, v = tb.tri_uv[t].mean(0) * size
            got = colour_map[int(np.clip(v, 0, size - 1)), int(np.clip(u, 0, size - 1))]
            if np.linalg.norm(got - want) <= 0.2:
                hit += 1
        ok = len(near) > 0 and hit >= len(near) / 2
        results.append({"part": part, "point": list(pt), "material": mat, "faces": int(len(near)), "matching": hit,
                        "ok": bool(ok)})
        if not ok:
            errors.append(f"tip check: {part} faces near {pt} are not {mat} in the colour map ({hit}/{len(near)})")
    return results, errors


def negative_control(tb, colour_map, size):
    """The textured tip check must reject a wrong claim (the nose is not the rump white)."""
    saved = D.SPECIES.tip_checks
    D.SPECIES.tip_checks = [("Head", (0, 5.14, -4.06), 0.2, D.WHITE)]
    try:
        _, errs = tip_check_textured(tb, None, colour_map, size)
    finally:
        D.SPECIES.tip_checks = saved
    return bool(errs)


# --------------------------------------------------------------------------- blender material and file
def make_material(tex_dir_rel):
    mat = bpy.data.materials.new(MATERIAL)
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, links = nt.nodes, nt.links
    bsdf = nodes["Principled BSDF"]
    uv = nodes.new("ShaderNodeUVMap")
    uv.uv_map = UV_LAYER

    def img(role, suffix, cs):
        n = nodes.new("ShaderNodeTexImage")
        im = bpy.data.images.load(f"//{tex_dir_rel}/{ASSET_ID}_{suffix}.png", check_existing=True)
        im.colorspace_settings.name = cs
        n.image = im
        n.interpolation = "Linear"
        links.new(uv.outputs["UV"], n.inputs["Vector"])
        n.label = role
        return n
    col, nor, rou = img("ColorMap", "color", "sRGB"), img("NormalMap", "normal", "Non-Color"), \
        img("RoughnessMap", "roughness", "Non-Color")
    nm = nodes.new("ShaderNodeNormalMap")
    nm.uv_map, nm.space = UV_LAYER, "TANGENT"
    links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(nor.outputs["Color"], nm.inputs["Color"])
    links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    links.new(rou.outputs["Color"], bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Sheen Weight"].default_value = 0.35
    bsdf.inputs["Sheen Roughness"].default_value = 0.45
    bsdf.inputs["Specular IOR Level"].default_value = 0.35
    return mat


def scrub():
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras, bpy.data.lights):
        for b in list(coll):
            if b.users == 0:
                coll.remove(b)
    for im in bpy.data.images:
        if im.filepath and not im.filepath.startswith("//"):
            raise SystemExit(f"absolute image path {im.filepath}")


SLOTS = {"color": ("colour", "SurfaceAppearance.ColorMap", "sRGB", 3), "normal": ("normal", "SurfaceAppearance.NormalMap",
         "Non-Color", 3), "roughness": ("roughness", "SurfaceAppearance.RoughnessMap", "Non-Color", 1)}


def update_spec(paths, size, out_blend):
    """Record the maps and the fur blend in the deer spec and catalog entry (idempotent, generated, not hand-edited)."""
    spec_path = REPO / "assets/specs" / f"{ASSET_ID}.json"
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    spec["description"] = spec["description"].replace(
        "peaceful, flat vertex colours", "peaceful; flat vertex-colour variant plus a fur-textured variant (textured)")
    spec["textures"] = [{"role": SLOTS[k][0], "robloxSlot": SLOTS[k][1],
                         "path": str(p.relative_to(REPO)).replace("\\", "/"), "size": [size, size], "bitDepth": 8,
                         "channels": SLOTS[k][3], "alpha": False, "colourSpace": SLOTS[k][2],
                         "sha256": hashlib.sha256(p.read_bytes()).hexdigest(), "tracked": True}
                        for k, p in paths.items()]
    spec["textured"] = {
        "blend": str(out_blend.relative_to(REPO)).replace("\\", "/"), "material": MATERIAL, "uvLayer": UV_LAYER,
        "generator": "tools/gen/creatures/fur_texture.py",
        "provenance": "procedural fur maps, own work (hash noise, no randomness); owner reference photos were looked at "
                      "for colour only, nothing sampled, copied or stored. Project licence applies; no third-party rights",
        "geometryNote": "fur variant only: back legs widened by up to 12 % near the body, front legs by up to 8 % mid-height (tapering out at the shoulder), triangles triangulated "
                        "(same counts); the flat variant and the measurements above are the unchanged source .blend",
        "lightingCompensation": "colour lift of up to 20 % on the front and underside of the neck tube (head part, arc "
                                "parameter s < 4.2, fading with s and with surface facing) to cancel a lighting step "
                                "at the neck/chest crease; measured step 27 -> about 10 of 255 on a front render "
                                "(uniform-grey render: 29.5). Sides, top, ears and face are not lifted",
        "handoff": "blender --background --factory-startup --disable-autoexec assets/source/creatures-deer-v1-fur.blend "
                   "--python tools/gen/export_vertex_colors.py -- --textured --maps assets/textures/creatures/"
                   "creatures-deer-v1 assets/export/handoff/deer-fur Deer (no vertex-colour layer; tangents opt-in "
                   "via --tangents; maps are copied next to the FBX). Not verified in Roblox"}
    cc.write_json(spec_path, spec)
    cat_path = REPO / "assets/catalog/models" / f"{ASSET_ID}.json"
    cat = cat_path.read_text(encoding="utf-8")
    mark = " Fur-textured variant: assets/source/creatures-deer-v1-fur.blend with maps in assets/textures/creatures/creatures-deer-v1 (tools/gen/creatures/fur_texture.py, own work, not verified in Studio)."
    if mark not in cat:
        i = cat.index('"notes": "') + len('"notes": "')
        j = cat.index('"', i)
        cat = cat[:j] + mark + cat[j:]
        cat_path.write_text(cat, encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="fur_texture.py")
    ap.add_argument("--src", default="assets/source/creatures-deer-v1.blend")
    ap.add_argument("--out-blend", default="assets/source/creatures-deer-v1-fur.blend")
    ap.add_argument("--tex", default="assets/textures/creatures/creatures-deer-v1")
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--work", default=None, help="git-ignored folder for intermediates")
    ap.add_argument("--report", default=None)
    ap.add_argument("--force", action="store_true", help="overwrite the textured .blend and maps")
    args = ap.parse_args(argv)
    if args.size > 1024:
        raise SystemExit("maps are limited to 1024 px")
    src, out_blend, tex = (Path(x) if Path(x).is_absolute() else REPO / x for x in (args.src, args.out_blend, args.tex))
    if out_blend.exists() and not args.force:
        raise SystemExit(f"{out_blend} exists; use --force to regenerate")
    bpy.ops.wm.open_mainfile(filepath=str(src))
    objs = part_objs()
    for o in objs.values():
        triangulate(o.data)
    thicken_legs(objs)
    unwrap(objs)
    tb = Tables(objs)
    m = build_maps(tb, args.size)
    errors = []
    if m["overlap"]:
        errors.append(f"{m['overlap']} texels covered by overlapping UV triangles")
    if (tb.tri_uv < -1e-6).any() or (tb.tri_uv > 1 + 1e-6).any():
        errors.append("UVs outside 0..1")
    tips, terr = tip_check_textured(tb, objs, m["color"], args.size)
    errors += terr
    if not negative_control(tb, m["color"], args.size):
        errors.append("tip check negative control did not fail")
    paths = save_maps(m, tex, args.work)
    rel_tex = str(tex.relative_to(REPO)).replace("\\", "/") if tex.is_relative_to(REPO) else None
    if rel_tex is None:
        raise SystemExit("--tex must be inside the repository")
    # material and file: one material on every part, relative image paths
    mat = make_material("../" + rel_tex.split("assets/", 1)[1])  # relative to assets/source
    qa_errs = []
    for part, o in objs.items():
        me = o.data
        me.materials.clear()
        me.materials.append(mat)
        zeros = np.zeros(len(me.polygons), np.int32)
        me.polygons.foreach_set("material_index", zeros)
        me.uv_layers.active = me.uv_layers[UV_LAYER]
        r = cc.qa_mesh(o, max_tris=D.SPECIES.max_tris, max_materials=1)
        qa_errs += [f"{part}: {e}" for e in r["errors"]]
    errors += qa_errs
    scrub()
    bpy.context.scene.render.filepath = "//"
    out_blend.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out_blend), relative_remap=True, compress=True)
    absolute = cc.qa_paths()
    if absolute:
        errors.append(f"absolute paths stored: {absolute}")
    sizes = {k: p.stat().st_size for k, p in paths.items()}
    report = {"assetId": ASSET_ID, "generator": "tools/gen/creatures/fur_texture.py", "sizePx": args.size,
              "uvLayer": UV_LAYER, "material": MATERIAL, "uvOverlapTexels": m["overlap"],
              "coverage": round(float(m["valid"].mean()), 4), "tipChecks": tips, "maps": {
                  k: {"file": p.name, "bytes": sizes[k], "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
                  for k, p in paths.items()}, "errors": errors}
    print(json.dumps(report, indent=1))
    if not errors:
        update_spec(paths, args.size, out_blend)
    if args.report:
        Path(args.report).write_text(json.dumps(report, indent=1), encoding="utf-8")
    if errors:
        raise SystemExit("fur texture QA failed: " + "; ".join(errors))
    print("SAVED", out_blend)


if __name__ == "__main__":
    main()
