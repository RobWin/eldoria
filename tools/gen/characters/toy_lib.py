"""Modelling kit for the toy-brick style figures: rounded blocks, padded sheets, swept clumps, bevelled plates, facet stones.

Every builder returns a closed component (vertices in studs, faces, sRGB colour per vertex). to_object() joins the
components of a part, bakes a soft occlusion into the colours and writes area-weighted corner normals that stay sharp over
SHARP degrees (facet stones and blades: less): flat faces look flat, only the bevels catch the light. Nothing is decimated or cut open. Colours are stored
as sRGB numbers in a FLOAT_COLOR corner attribute, like export_hero.kit_object, because Roblox reads COLOR_0 as sRGB.
Deterministic, no randomness.
"""
import math

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

A = np.array
SHARP = 40


def rgb(c):
    if isinstance(c, str):
        return A([int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)])
    return A(c, float)


def mix(a, b, t):
    a, b, t = rgb(a), rgb(b), np.asarray(t, float)
    return a + (b - a) * t[..., None] if t.ndim else a + (b - a) * float(t)


def step(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def frame(n, up=(0, 0, 1)):
    """Rows x, y, z of a frame whose z axis is n and whose y axis is close to up."""
    z = unit(A(n, float))
    x = unit(np.cross(A(up, float), z))
    return A([x, np.cross(z, x), z])


def curve(ctrl, n, closed=False):
    """n points on the Catmull-Rom curve through ctrl (any dimension), evenly spaced along the curve."""
    p = A(ctrl, float)
    m = len(p)
    seg = m if closed else m - 1
    t = np.linspace(0, seg, n * 8, endpoint=not closed)
    i = np.minimum(t.astype(int), seg - 1)
    f = (t - i)[:, None]
    if closed:
        q = [p[(i + k) % m] for k in (-1, 0, 1, 2)]
    else:
        e = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
        q = [e[i + k] for k in (0, 1, 2, 3)]
    d = .5 * (2 * q[1] + (q[2] - q[0]) * f + (2 * q[0] - 5 * q[1] + 4 * q[2] - q[3]) * f ** 2 + (3 * q[1] - q[0] - 3 * q[2] + q[3]) * f ** 3)
    if closed:
        d = np.vstack([d, d[:1]])
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(d, axis=0), axis=1))]
    q = np.linspace(0, s[-1], n, endpoint=not closed)
    return np.stack([np.interp(q, s, d[:, k]) for k in range(d.shape[1])], 1)


class Comp:
    sharp = SHARP                                           # edges over this angle (degrees) stay hard

    def __init__(self, v, f, c):
        self.v, self.f = np.asarray(v, float).reshape(-1, 3), f
        self.c = np.array(np.broadcast_to(rgb(c), self.v.shape))

    def flip(self):
        self.f = [q[::-1] for q in self.f]
        return self

    def outward(self):
        """Closed component: positive volume."""
        v = self.v - self.v.mean(0)
        vol = sum(float(np.dot(v[q[0]], np.cross(v[q[i]], v[q[i + 1]]))) for q in self.f for i in range(1, len(q) - 1))
        return self.flip() if vol < 0 else self

    def move(self, m):
        """Blender 4x4 matrix."""
        m = A(m)
        self.v = self.v @ m[:3, :3].T + m[:3, 3]
        return self.flip() if np.linalg.det(m[:3, :3]) < 0 else self

    def bend(self, fn):
        """fn(vertices) -> vertices."""
        self.v = fn(self.v)
        return self

    def tint(self, fn):
        """fn(vertices, colours) -> colours."""
        self.c = np.clip(fn(self.v, self.c), 0, 1)
        return self


def grid(p, col):
    """Tube from rows of rings (rows x columns x 3), both ends closed with a fan. col: one colour, or rows x columns x 3."""
    m, n = p.shape[:2]
    v = p.reshape(-1, 3)
    c = rgb(col)
    c = np.array(np.broadcast_to(c, v.shape)) if c.ndim == 1 else c.reshape(-1, 3)
    f = [[i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j] for i in range(m - 1) for j in range(n)]
    for r in (0, m - 1):
        ids = list(range(r * n, r * n + n))
        v, c = np.vstack([v, v[ids].mean(0)]), np.vstack([c, c[ids].mean(0)])
        f += [[ids[j], ids[(j + 1) % n], len(v) - 1] if r else [ids[(j + 1) % n], ids[j], len(v) - 1] for j in range(n)]
    return Comp(v, f, c).outward()


def mirror(comps):
    out = []
    for c in comps:
        out.append(Comp(c.v * [-1, 1, 1], [q[::-1] for q in c.f], c.c.copy()))
        out[-1].sharp = c.sharp
    return out


# ---------------------------------------------------------------- blocks
class Block:
    """Upright block with rounded vertical edges from rows (z, cx, cy, half width, half depth, edge radius)."""
    def __init__(self, rows):
        r = A(rows, float)
        self.r = r[np.argsort(r[:, 0])]

    def at(self, z):
        return [np.interp(z, self.r[:, 0], self.r[:, k]) for k in range(1, 6)]

    def section(self, z, off=0.0, arc=5, flat=3):
        cx, cy, hx, hy, r = self.at(z)
        hx, hy = hx + off, hy + off
        r = min(max(r + off, .02), hx, hy)
        pts = []
        for k, (sx, sy) in enumerate(((1, -1), (1, 1), (-1, 1), (-1, -1))):
            for i in range(arc + 1):
                a = math.radians(-90 + 90 * k + 90 * i / arc)
                pts.append((cx + sx * (hx - r) + r * math.cos(a), cy + sy * (hy - r) + r * math.sin(a), z))
            nx, ny = ((1, 1), (-1, 1), (-1, -1), (1, -1))[k]
            a = math.radians(90 * k)
            end = A([cx + nx * (hx - r) + r * math.cos(a), cy + ny * (hy - r) + r * math.sin(a), z])
            pts += [tuple(A(pts[-1]) + (end - A(pts[-1])) * i / (flat + 1)) for i in range(1, flat + 1)]
        return A(pts)

    def solid(self, col, z0=None, z1=None, off=0.0, bevel=.05, m=3, top=None, arc=4, flat=3, seg=3):
        """Closed mesh between z0 and z1 with rounded rims; off: how far it stands out of the block."""
        z0, z1 = self.r[0, 0] if z0 is None else z0, self.r[-1, 0] if z1 is None else z1
        b1 = bevel if top is None else top
        rows = []
        for i in range(seg):
            t = math.pi / 2 * i / seg
            rows.append(self.section(z0 + bevel * (1 - math.cos(t)), off - bevel * (1 - math.cos(math.pi / 2 - t)), arc, flat))
        rows += [self.section(z, off, arc, flat) for z in np.linspace(z0 + bevel, z1 - b1, m)]
        for i in range(seg)[::-1]:
            t = math.pi / 2 * i / seg
            rows.append(self.section(z1 - b1 * (1 - math.cos(t)), off - b1 * (1 - math.cos(math.pi / 2 - t)), arc, flat))
        return grid(A(rows), col)

    def y(self, x, z, side=-1):
        """Depth of the front (side -1) or back (+1) at x, z."""
        cx, cy, hx, hy, r = self.at(z)
        q = np.clip(np.abs(np.asarray(x) - cx) - (hx - r), 0, r)
        return cy + side * (hy - r + np.sqrt(r * r - q * q))


def box(c, half, r, col, fr=None, seg=3, shape=None):
    """Box with rounded edges; shape(vertices) deforms it before it is placed."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2)
    for v in bm.verts:
        v.co = Vector((v.co.x * half[0], v.co.y * half[1], v.co.z * half[2]))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(r, min(half) * .98), segments=seg, profile=.5, affect="EDGES")
    g = from_bmesh(bm, col)
    if shape:
        g.v = shape(g.v)
    if fr is not None:
        g.v = g.v @ A(fr, float)
    g.v = g.v + A(c, float)
    return g.outward()


def from_bmesh(bm, col):
    bm.verts.ensure_lookup_table()
    v = A([v.co[:] for v in bm.verts])
    f = [[q.index for q in p.verts] for p in bm.faces]
    bm.free()
    return Comp(v, f, col)


def ball(c, r, col, n=16, m=10, power=2.0, fr=None):
    """Ellipsoid, or a pillow with a higher power. fr: 3 rows = local axes."""
    a, e = np.linspace(0, 2 * math.pi, n, endpoint=False), np.linspace(-math.pi / 2, math.pi / 2, m)[1:-1]
    q = lambda x: np.sign(x) * np.abs(x) ** (2 / power)  # noqa: E731
    p = np.stack([q(np.cos(e))[:, None] * q(np.cos(a)), q(np.cos(e))[:, None] * q(np.sin(a)), np.repeat(q(np.sin(e))[:, None], n, 1)], -1)
    g = grid(p, col)
    g.v[-2:] = [[0, 0, -1], [0, 0, 1]]
    g.v = g.v * np.broadcast_to(A(r, float), 3)
    if fr is not None:
        g.v = g.v @ A(fr, float)
    g.v = g.v + A(c, float)
    return g


# ---------------------------------------------------------------- sheets, clumps, ornaments
def stations(length, r, n):
    """Distances from 0 to length: dense in the rounded border r, n steps between."""
    r = min(r, length / 2.2)
    e = [r * k for k in (0, .16, .5, 1)]
    return np.r_[e, np.linspace(r, length - r, max(1, n) + 1)[1:-1], [length - q for q in e[::-1]]]


def sheet(fn, t, col, out=(0, -1, 0), r=.03, nu=6, nv=8, base=-.02, puff=0.0):
    """Padded slab. fn(u, v) -> points; it stands t out of them along out; its flat back lies at base."""
    g = np.linspace(0, 1, 30)
    lu, lv = (np.linalg.norm(np.diff(fn(*q), axis=0), axis=1).sum() for q in ((g, 0 * g + .5), (0 * g + .5, g)))
    dv, du = np.meshgrid(stations(lv, r, nv), stations(lu, r, nu), indexing="ij")
    u, v = du / lu, dv / lv
    d = np.minimum(np.minimum(dv, lv - dv), np.minimum(du, lu - du))
    h = np.sqrt(np.clip(1 - (1 - np.minimum(d / min(r, lu / 2.2, lv / 2.2), 1)) ** 2, 0, 1))
    p = fn(u, v) + A(out, float) * (base + (t - base) * h + puff * np.sin(np.pi * u) * np.sin(np.pi * v))[..., None]
    m, n = p.shape[:2]
    f = [[i * n + j, i * n + j + 1, (i + 1) * n + j + 1, (i + 1) * n + j] for i in range(m - 1) for j in range(n - 1)]
    rim = [*range(n), *(i * n + n - 1 for i in range(1, m)), *((m - 1) * n + j for j in range(n - 2, -1, -1)), *(i * n for i in range(m - 2, 0, -1))]
    pts = p.reshape(-1, 3)
    pts = np.vstack([pts, pts[rim].mean(0)])
    f += [[rim[(k + 1) % len(rim)], rim[k], len(pts) - 1] for k in range(len(rim))]
    return Comp(pts, f, col).outward()


def sweep(path, w, h, normal, col, n=12, m=24, power=2.0, closed=False, flat=0.0, ridge=0.0, ends=0.0):
    """Tube along control points. w, h: half width and half height, numbers or fn(t); normal: direction of the height, one
    or one per control point; power: cross section (2 round, 5 boxy); flat: 0..1 lowers the underside; ridge: sharpens the
    middle of the upper side; ends: share of the length that is rounded off at each end."""
    ctrl = A(path, float)
    q = curve(np.hstack([ctrl, np.broadcast_to(A(normal, float), ctrl.shape)]), m, closed)
    p, nn = q[:, :3], q[:, 3:]
    k = np.linspace(0, 1, m, endpoint=not closed)
    if ends:
        x, k = k, np.r_[0, ends * A([.04, .15, .35, .65]), np.linspace(ends, 1 - ends, max(2, m - 10)), 1 - ends * A([.65, .35, .15, .04]), 1]
        p, nn = (np.stack([np.interp(k, x, z[:, i]) for i in range(3)], 1) for z in (p, nn))
    t = unit(np.roll(p, -1, 0) - np.roll(p, 1, 0) if closed else np.gradient(p, axis=0))
    nn = unit(nn - t * (nn * t).sum(1)[:, None])
    s = np.cross(t, nn)
    ww, hh = (np.broadcast_to(z(k) if callable(z) else z, k.shape) for z in (w, h))
    if ends:
        e = np.sqrt(np.clip(1 - (1 - np.minimum(np.minimum(k, 1 - k) / ends, 1)) ** 2, 0, 1)) * .97 + .03
        ww, hh = ww * e, hh * (.25 + .75 * e)
    a = np.linspace(0, 2 * math.pi, n, endpoint=False)
    c, si = np.cos(a), np.sin(a)
    f = (np.abs(c) ** power + np.abs(si) ** power) ** (-1 / power)
    x, y = c * f, si * f
    y = np.where(y < 0, y * (1 - flat), y * (1 - ridge * np.abs(x)))
    pts = p[:, None] + s[:, None] * (ww[:, None] * x)[..., None] + nn[:, None] * (hh[:, None] * y)[..., None]
    if callable(col):
        col = np.repeat(col(k)[:, None], n, 1)
    if not closed:
        return grid(pts, col)
    f = [[i * n + j, i * n + (j + 1) % n, ((i + 1) % m) * n + (j + 1) % n, ((i + 1) % m) * n + j] for i in range(m) for j in range(n)]
    return Comp(pts.reshape(-1, 3), f, col if isinstance(col, str) else col.reshape(-1, 3)).outward()


def gem(outline, h, col, depth=.02, inner=0.0):
    """Faceted ornament in the XZ plane, front -Y: a closed outline that rises to a point (or to a scaled copy, inner) h."""
    o = A(outline, float)
    c = o.mean(0)
    ring = lambda k, y: np.stack([c[0] + (o[:, 0] - c[0]) * k, 0 * o[:, 0] + y, c[1] + (o[:, 1] - c[1]) * k], 1)  # noqa: E731
    g = grid(A([ring(1, depth), ring(1, 0), ring(max(inner, .02), -h)]), col)
    g.sharp = 12
    return g


def plate(outlines, depth, bevel, col, res=2):
    """Flat ornament from closed 2D outlines (the inner ones are holes) in the XZ plane, half thickness depth, round edges."""
    cu = bpy.data.curves.new("plate", "CURVE")
    cu.dimensions, cu.fill_mode = "2D", "BOTH"
    cu.extrude, cu.bevel_depth, cu.bevel_resolution, cu.offset = max(0, depth - bevel), bevel, res, -bevel
    for o in outlines:
        s = cu.splines.new("POLY")
        s.points.add(len(o) - 1)
        for q, p in zip(s.points, o):
            q.co = (p[0], p[1], 0, 1)
        s.use_cyclic_u = True
    ob = bpy.data.objects.new("plate", cu)
    bpy.context.scene.collection.objects.link(ob)
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bpy.data.objects.remove(ob)
    bpy.data.curves.remove(cu)
    bpy.data.meshes.remove(me)
    g = from_bmesh(bm, col)
    g.v = np.stack([g.v[:, 0], -g.v[:, 2], g.v[:, 1]], 1)
    return g.outward()


# ---------------------------------------------------------------- joined part
def triangles(comps):
    v, f, c, lim, k = [], [], [], [], 0
    for q in comps:
        v.append(q.v)
        c.append(q.c)
        for p in q.f:
            tri = [[p[0], p[i], p[i + 1]] for i in range(1, len(p) - 1)]
            if len(p) == 4 and np.linalg.norm(q.v[p[1]] - q.v[p[3]]) < np.linalg.norm(q.v[p[0]] - q.v[p[2]]):
                tri = [[p[0], p[1], p[3]], [p[1], p[2], p[3]]]
            f += [[i + k for i in t] for t in tri]
            lim += [math.cos(math.radians(q.sharp))] * len(tri)
        k += len(q.v)
    return np.vstack(v), np.vstack(c), A(f), A(lim)


def corner_normals(v, f, lim):
    """Per vertex and per corner, weighted by area; a corner only sees neighbours within the limit (cosine per face)."""
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    fu, vi = unit(fn), f.reshape(-1)
    soft = np.zeros_like(v)
    for k in range(3):
        np.add.at(soft, f[:, k], fn)
    order = np.argsort(vi, kind="stable")
    count = np.bincount(vi, minlength=len(v))
    start = np.r_[0, np.cumsum(count)[:-1]]
    rep = count[vi]
    i = np.repeat(np.arange(len(vi)), rep)
    j = order[np.repeat(start[vi], rep) + np.arange(len(i)) - np.repeat(np.r_[0, np.cumsum(rep)[:-1]], rep)]
    ok = (fu[i // 3] * fu[j // 3]).sum(1) > lim[i // 3]
    out = np.zeros((len(vi), 3))
    np.add.at(out, i[ok], fn[j[ok] // 3])
    return unit(soft), unit(out + fn[np.arange(len(vi)) // 3] * 1e-6)


def occlusion(v, n, f, reach, rays=44):
    """Per vertex: 0..1, how much of the near half space is filled, and whether any ray leaves the part at all."""
    bv = BVHTree.FromPolygons(v.tolist(), f.tolist())
    g = math.pi * (3 - math.sqrt(5))
    d = A([(math.sqrt((i + .5) / rays) * math.cos(i * g), math.sqrt((i + .5) / rays) * math.sin(i * g), math.sqrt(1 - (i + .5) / rays)) for i in range(rays)])
    out, free = np.zeros(len(v)), np.zeros(len(v), bool)
    for i, (p, q) in enumerate(zip(v, n)):
        x = unit(np.cross(q, [0, 0, 1] if abs(q[2]) < .9 else [1, 0, 0]))
        o, s = Vector(p + q * .006), 0.0
        for r in (d @ A([x, np.cross(q, x), q])).tolist():
            hit = bv.ray_cast(o, r)
            if hit[0] is None:
                free[i] = True
            elif hit[3] < reach:
                s += 1 - hit[3] / reach
        out[i] = s / rays
    return out, free


def bake(comps, ao=.55, reach=.35):
    """(vertices in studs, shaded colours per vertex, triangles, corner normals) of the joined components: soft occlusion baked in."""
    v, c, f, lim = triangles(comps)
    n, loops = corner_normals(v, f, lim)
    occ, free = occlusion(v, n, f, reach)
    # points buried in a neighbour are black: give them the shade of the visible points beside them
    e = np.vstack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    e = np.vstack([e, e[:, ::-1]])
    e = e[~free[e[:, 0]] & free[e[:, 1]]]
    total, count = np.zeros(len(v)), np.zeros(len(v))
    np.add.at(total, e[:, 0], occ[e[:, 1]])
    np.add.at(count, e[:, 0], 1)
    occ = np.where(count > 0, total / np.maximum(count, 1), occ)
    k = 1 - ao * np.clip(occ * 1.3, 0, 1)[:, None]
    c = np.clip(c * k * (1 + (1 - k) * A([.16, -.02, -.04])), 0, 1)     # shadows stay warm and colourful, never grey
    return v, c, f, loops


def to_object(name, comps, origin, scale, mat, ao=.55, reach=.35):
    """Object of the components; origin in studs; ao: strength of the baked occlusion."""
    v, c, f, loops = bake(comps, ao, reach)
    me = bpy.data.meshes.new(name)
    me.from_pydata(((v - A(origin)) * scale).tolist(), [], f.tolist())
    me.polygons.foreach_set("use_smooth", np.ones(len(f), bool))
    me.normals_split_custom_set(loops.tolist())
    col = np.ones((f.size, 4), np.float32)
    col[:, :3] = c[f.reshape(-1)]
    me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER").data.foreach_set("color", col.reshape(-1))
    me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o
