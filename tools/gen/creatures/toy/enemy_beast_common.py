"""Shared builder for the static toy-style creature enemies (spider, basilisk, dragon), Blender's bundled Python only.

Geometry is authored in Roblox studs (X right, Y up, front = -Z, ground y = 0) into creature_common.Geo islands, one Geo per named
mesh part, with the loft / blade / plate helpers of toy_common plus the bevelled helpers below. Every face has one flat palette colour
("key" or "key:factor"); contact shadow is baked per corner into the vertex colours. Static meshes: no rig, no clips, no collision.
Moving parts are separate meshes; joints() of a generator gives PROVISIONAL pivots for a later rig. Deterministic, nothing runs on import.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python enemy_<name>.py -- [--write] [--render DIR [--preset ID]]

--write saves the .blend of the default preset, the spec and the presets file (measured from the reopened .blend). Afterwards run
`mise exec -- node tools/scrub-blend-paths.mjs FILE` and the same with --check. GLB: export_enemy_beasts.py.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_common as tc  # noqa: E402

cr = tc.cr
Geo, REPO, STUD_M = cr.Geo, tc.wc.REPO, cr.cc.STUD_M
MAX_MESH_TRIS = 8000
TIERS = ["Common", "Uncommon", "Rare", "Legendary"]
ATTR = "Color"


def vec(p):
    return Vector(p)


# --------------------------------------------------------------------------- geometry
def shade(mat, k):
    key, _, f = mat.partition(":")
    return f"{key}:{float(f or 1) * k:.3f}"


def hull(g, pts, mat, bevel=0.06, paint=None, edge=1.10):
    """Bevelled convex block around pts. paint(normal, centre) -> colour overrides mat; bevel faces are a little lighter."""
    bm = bmesh.new()
    for p in pts:
        bm.verts.new(p)
    bmesh.ops.convex_hull(bm, input=bm.verts[:])
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(3), verts=bm.verts[:], edges=bm.edges[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    tag = bm.faces.layers.int.new("mat")
    names = []
    for i, f in enumerate(bm.faces):
        names.append(paint(f.normal, f.calc_center_median()) if paint else mat)
        f[tag] = i + 1
    if bevel:
        made = bmesh.ops.bevel(bm, geom=bm.edges[:] + bm.verts[:], offset=bevel, segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        rim = set(made["faces"])
    else:
        rim = set()
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-4, edges=bm.edges[:])
    bm.verts.index_update()
    # bmesh lists the faces in a different order on every run: sort them and cut the convex polygons here, so that builds repeat exactly
    polys = []
    for f in bm.faces:
        m = names[max(f[tag], 1) - 1]
        loop = [v.index for v in f.verts]
        k = loop.index(min(loop))
        polys.append((loop[k:] + loop[:k], shade(m, edge) if f in rim else m))
    verts = [v.co.copy() for v in bm.verts]
    bm.free()
    faces, mats = [], []
    for loop, m in sorted(polys):
        fans = []
        for k in range(len(loop)):
            q = loop[k:] + loop[:k]
            tris = [[q[0], q[i], q[i + 1]] for i in range(1, len(q) - 1)]
            fans.append((-round(min((verts[y] - verts[x]).cross(verts[z] - verts[x]).length for x, y, z in tris), 5), k, tris))
        faces += min(fans)[2]
        mats += [m] * (len(loop) - 2)
    tc._add(g, verts, faces, mats)


def block(g, c, size, mat, top=(1, 1), shift=(0, 0), rot=(0, 0, 0), cut=0.0, bevel=0.06, paint=None):
    """Bevelled box; top: x/z scale of the upper face, shift: its x/z offset, cut: share of chamfered vertical corners."""
    pts = []
    for y, (sx, sz), (ox, oz) in ((-.5, (1, 1), (0, 0)), (.5, top, shift)):
        for x, z in ([(-.5, -.5 + cut), (-.5 + cut, -.5), (.5 - cut, -.5), (.5, -.5 + cut), (.5, .5 - cut), (.5 - cut, .5), (-.5 + cut, .5), (-.5, .5 - cut)]
                     if cut else [(-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5)]):
            pts.append(Vector((x * size[0] * sx + ox, y * size[1], z * size[2] * sz + oz)))
    m = cr.rot4(rot)
    hull(g, [m @ p + Vector(c) for p in pts], mat, bevel, paint)


def spline(pts, step):
    """Catmull-Rom resampling with equal arc steps; returns points."""
    p = [Vector(q) for q in pts]
    p = [2 * p[0] - p[1]] + p + [2 * p[-1] - p[-2]]
    dense = []
    for i in range(1, len(p) - 2):
        a, b, c, d = p[i - 1:i + 3]
        for k in range(24):
            t = k / 24
            dense.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    dense.append(p[-2])
    run = [0.0]
    for a, b in zip(dense, dense[1:]):
        run.append(run[-1] + (b - a).length)
    n = max(2, round(run[-1] / step))
    out, j = [], 0
    for i in range(n + 1):
        s = run[-1] * i / n
        while j < len(run) - 2 and run[j + 1] < s:
            j += 1
        out.append(dense[j].lerp(dense[j + 1], min(1, max(0, (s - run[j]) / max(run[j + 1] - run[j], 1e-9)))))
    return out


def lerp_list(vals, t):
    x = t * (len(vals) - 1)
    i = min(int(x), len(vals) - 2)
    a, b = vals[i], vals[i + 1]
    f = x - i
    return a + (b - a) * f if not isinstance(a, tuple) else tuple(p + (q - p) * f for p, q in zip(a, b))


def ring_loft(g, rings, colour, closed=False):
    """toy_common.loft, or the same without caps when the last ring joins the first one."""
    if not closed:
        return tc.loft(g, rings, colour)
    n, m = len(rings[0]), len(rings)
    faces, mats = [], []
    for p in range(m):
        q = (p + 1) % m
        for i in range(n):
            j = (i + 1) % n
            for t, f in enumerate(tc._split(p * n + i, p * n + j, q * n + j, q * n + i, tc.alternate(p, i))):
                faces.append(f)
                mats.append(colour(p, i, t))
    tc._add(g, [Vector(v) for r in rings for v in r], faces, mats)


def tube(g, path, sizes, section, colour, ref, groove=0.0, gap=0.05, dark=0.55, closed=False):
    """Segmented body along path. section: unit (a, b) points (a sideways, b along ref); sizes: per share (half a, half b).

    ref(share) -> direction the section's +b points to. colour(segment, side) -> palette colour. groove > 0 cuts a dark notch
    of that relative depth between neighbouring segments (one segment per path step).
    """
    path = [Vector(p) for p in path]
    n = len(path)
    rings, tags = [], []

    def ring(c, i, share, k):
        a = path[(i - 1) % n] if closed or i else path[0]
        b = path[(i + 1) % n] if closed or i < n - 1 else path[-1]
        t = (b - a).normalized()
        up = Vector(ref(share))
        up = (up - t * up.dot(t)).normalized()
        side = t.cross(up)
        sa, sb = lerp_list(sizes, share)
        return [c + side * (x * sa * k) + up * (y * sb * k) for x, y in section]
    last = n if closed else n - 1
    for i in range(n if closed else n):
        share = i / last
        if groove and (closed or 0 < i < n - 1):
            prev, nxt = path[(i - 1) % n], path[(i + 1) % n]
            c = path[i]
            rings += [ring(c + (prev - c).normalized() * gap, i, share, 1), ring(c, i, share, 1 - groove), ring(c + (nxt - c).normalized() * gap, i, share, 1)]
            tags += [("d", i), ("d", i), ("s", i)]
        else:
            rings.append(ring(path[i], i, share, 1))
            tags.append(("s", i))

    def paint(p, i, t):
        kind, seg = tags[p]
        m = colour(seg, i)
        return shade(m, dark) if kind == "d" else m
    ring_loft(g, rings, paint, closed)
    return rings


def ngon(n, turn=0.5, e=1.0):
    return [(math.cos(2 * math.pi * (k + turn) / n) * e, math.sin(2 * math.pi * (k + turn) / n) * e) for k in range(n)]


def horn(g, pts, radii, mat, n=6, flat=1.0, step=None, groove=0.0, tip=None, ref=(0, 0, -1)):
    """Curved tapering spike with a blunt end; tip: colour of the last fifth."""
    path = spline(pts, step or max(.12, sum((Vector(b) - Vector(a)).length for a, b in zip(pts, pts[1:])) / 5))
    last = len(path) - 2
    tube(g, path, [(r, r * flat) for r in radii], ngon(n), lambda s, i: tip if tip and s >= last else shade(mat, 1.08 if i % 2 else 1), lambda s: ref,
         groove, .04, .6)


def strap(g, pts, normals, w, t, mat, closed=False, sink=0.05):
    """Raised bevelled band (half width w, thickness t) through pts lying on a surface with the given outward normals."""
    pts, normals = [Vector(p) for p in pts], [Vector(n).normalized() for n in normals]
    n = len(pts)
    rings = []
    for i in range(n):
        d0 = (pts[i] - pts[i - 1]).normalized() if closed or i else None
        d1 = (pts[(i + 1) % n] - pts[i]).normalized() if closed or i < n - 1 else None
        d0, d1 = d0 or d1, d1 or d0
        t_ = (d0 + d1)
        t_ = t_.normalized() if t_.length > 1e-4 else d1
        s = t_.cross(normals[i]).normalized()
        k = min(1.8, 1 / max(.5, s.dot(d1.cross(normals[i]).normalized())))
        rings.append([pts[i] + s * (a * w * k) + normals[i] * b for a, b in ((-1, -sink), (-1, t * .55), (-.6, t), (.6, t), (1, t * .55), (1, -sink))])
    ring_loft(g, rings, lambda p, i, tt: shade(mat, 1.1) if i in (1, 3) else (shade(mat, .9) if i == 5 else mat), closed)


class Surface:
    """Outer surface of a Geo for laying straps and scales on it."""

    def __init__(self, g):
        self.tree = BVHTree.FromPolygons([tuple(v) for v in g.verts], g.faces)

    def hit(self, frm, to):
        frm, to = Vector(frm), Vector(to)
        p, n, _, _ = self.tree.ray_cast(frm, (to - frm).normalized())
        if p is None:
            raise ValueError(f"no surface between {tuple(frm)} and {tuple(to)}")
        return p, (n if n.dot(frm - to) > 0 else -n)

    def wrap(self, g, corners, centre, w, t, mat, closed=False, step=0.22, far=6.0):
        """Strap through corner directions (from centre), sampled so that it follows the surface."""
        c = Vector(centre)
        dirs = [Vector(d).normalized() for d in corners]
        pairs = list(zip(dirs, dirs[1:] + dirs[:1])) if closed else list(zip(dirs, dirs[1:]))
        pts, nor = [], []
        for a, b in pairs:
            pa, pb = self.hit(c + a * far, c)[0], self.hit(c + b * far, c)[0]
            k = max(1, round((pa - pb).length / step))
            for i in range(k):
                d = a.lerp(b, i / k).normalized()
                p, _ = self.hit(c + d * far, c)
                pts.append(p)
                nor.append(d)
        if not closed:
            pts.append(self.hit(c + dirs[-1] * far, c)[0])
            nor.append(dirs[-1])
        strap(g, pts, nor, w, t, mat, closed)


def leaf(g, a, b, normal, w, mat, thick=0.09, lift=0.0):
    """Chunky pointed scale from root a to tip b with a ridge; lighter on one half."""
    n = Vector(normal).normalized()
    a, b = Vector(a), Vector(b) + n * lift
    tc.blade(g, a, b, n, [(0, w * .72), (.38, w), (.72, w * .62)], thick, thick * .7, (shade(mat, 1.12), mat, shade(mat, .72)))


def panel(g, rib_a, rib_b, depth, thick, mat, u=5, v=4, bulge=0.0):
    """Closed skin between two ribs (root to tip); depth: how far the free edge is scalloped back towards the root."""
    def rib(r, s):
        return lerp_list([Vector(p) for p in r], s)
    grid = []
    for i in range(u + 1):
        a = i / u
        s1 = 1 - depth * 4 * a * (1 - a)
        grid.append([rib(rib_a, s1 * j / v).lerp(rib(rib_b, s1 * j / v), a) for j in range(v + 1)])
    nor = [[None] * (v + 1) for _ in range(u + 1)]
    for i in range(u + 1):
        for j in range(v + 1):
            du = grid[min(i + 1, u)][j] - grid[max(i - 1, 0)][j]
            dv = grid[i][min(j + 1, v)] - grid[i][max(j - 1, 0)]
            m = du.cross(dv)
            nor[i][j] = m.normalized() if m.length > 1e-9 else Vector((0, 0, 1))
    n = (u + 1) * (v + 1)
    verts = [grid[i][j] + nor[i][j] * (s * thick + bulge * math.sin(math.pi * i / u) * j / v) for s in (1, -1) for i in range(u + 1) for j in range(v + 1)]
    faces, mats = [], []

    def at(i, j):
        return i * (v + 1) + j
    for i in range(u):
        for j in range(v):
            q = (at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1))
            for f in tc._split(*q, i >= u / 2):
                faces += [f, [n + k for k in reversed(f)]]
                mats += [mat, mat]
    edge = [at(i, 0) for i in range(u)] + [at(u, j) for j in range(v)] + [at(i, v) for i in range(u, 0, -1)] + [at(0, j) for j in range(v, 0, -1)]
    for a, b in zip(edge, edge[1:] + edge[:1]):
        faces += [[a, n + a, n + b], [a, n + b, b]]
        mats += [shade(mat, 1.1)] * 2
    tc._add(g, verts, faces, mats)


def gem(g, c, normal, w, h, gold, core, up=(0, 1, 0), thick=0.14):
    """Diamond emblem: raised frame, dark bed, pyramid."""
    u, v, n = tc.basis(normal, up)
    c = Vector(c)
    corners = [(0, -1), (1, 0), (0, 1), (-1, 0)]
    strap(g, [c + u * (a * w) + v * (b * h) for a, b in corners], [n] * 4, min(w, h) * .2, thick, gold, True, .12)
    hull(g, [c + u * (a * w * .95) + v * (b * h * .95) + n * d for a, b in corners for d in (-.1, thick * .25)], shade(gold, .5), 0)
    hull(g, [c + u * (a * w * .52) + v * (b * h * .52) + n * (thick * .25) for a, b in corners] + [c + n * thick * 1.25], core, 0,
         lambda m, p: shade(core, 1.18 if m.dot(v) > 0 else .9))


def brow(g, a, b, normal, h, mat, thick=0.09):
    """Angry brow bar between a (outer) and b (inner), slanted ends."""
    a, b, n = Vector(a), Vector(b), Vector(normal).normalized()
    v = (b - a).cross(n).normalized()
    v = v if v.y > 0 else -v
    hull(g, [p + v * s * h + n * d for p in (a, b) for s in (-.5, .5) for d in (-.05, thick)], mat, .015)


def oval(w, h, n=10):
    return [(w * math.cos(2 * math.pi * k / n), h * math.sin(2 * math.pi * k / n)) for k in range(n)]


def mirror(src, dst):
    """Append the mirror image (x -> -x) of a Geo."""
    base = len(dst.verts)
    dst.verts += [Vector((-v.x, v.y, v.z)) for v in src.verts]
    f0 = len(dst.faces)
    dst.faces += [[base + i for i in reversed(f)] for f in src.faces]
    dst.mats += src.mats
    dst.islands += [(f0 + a, f0 + b) for a, b in src.islands]


class Parts(dict):
    """Mesh name -> Geo. pair(): builds a right-hand part (+X) and its mirrored left twin."""

    def __missing__(self, key):
        self[key] = Geo()
        return self[key]

    def pair(self, name, build):
        g = Geo()
        build(g)
        mirror(g, self[name + "_l"])
        base = Geo()
        mirror(g, base)
        mirror(base, self[name + "_r"])

    def both(self, name, build):
        """Right half built by build, plus its mirror image, in one mesh."""
        g = Geo()
        build(g)
        base = Geo()
        mirror(g, base)
        mirror(g, self[name])
        mirror(base, self[name])


# --------------------------------------------------------------------------- colours
def rgb(hexa):
    return Vector(int(hexa[i:i + 2], 16) / 255 for i in (1, 3, 5))


def colour_of(pal, mat):
    key, _, f = mat.partition(":")
    c = rgb(pal[key]) * float(f or 1)
    return Vector(min(1, max(0, x)) for x in c)


RAYS = [d for d in cr.sphere_points(40)]


def bake(parts, pal, reach=1.1, strength=0.42):
    """sRGB numbers per face corner: palette colour, a small tone step per face, contact shadow of the whole creature and the ground."""
    verts, faces = [], []
    for g in parts.values():
        base = len(verts)
        verts += [tuple(v) for v in g.verts]
        faces += [[base + i for i in f] for f in g.faces]
    k = len(verts)
    verts += [(-40, 0, -40), (40, 0, -40), (40, 0, 40), (-40, 0, 40)]
    faces += [[k, k + 1, k + 2], [k, k + 2, k + 3]]
    tree = BVHTree.FromPolygons(verts, faces)
    out = {}
    for name, g in parts.items():
        cols = []
        glow = name.endswith("_glow")
        for fi, (f, m) in enumerate(zip(g.faces, g.mats)):
            p = [g.verts[i] for i in f]
            n = (p[1] - p[0]).cross(p[2] - p[0]).normalized()
            tone = 1 if glow else 1 + .025 * math.sin(fi * 12.9898 + len(g.faces))
            c = colour_of(pal, m) * tone
            mid = (p[0] + p[1] + p[2]) / 3
            for q in p:
                if glow:
                    cols.append(tuple(min(1, x) for x in c))
                    continue
                o = q.lerp(mid, .12) + n * .015
                hit = tot = 0.0
                for d in RAYS:
                    w = d.dot(n)
                    if w <= .08:
                        continue
                    tot += w
                    h = tree.ray_cast(o, d, reach)
                    if h[0] is not None:
                        hit += w * (1 - h[3] / reach)
                cols.append(tuple(min(1, x * (1 - strength * hit / tot)) for x in c))
        out[name] = cols
    return out


def orient(parts):
    """Outward face winding for every island, then a check that every island is closed and has positive volume."""
    for name, g in parts.items():
        bm = bmesh.new()
        vs = [bm.verts.new(v) for v in g.verts]
        bm.verts.index_update()
        for f in g.faces:
            bm.faces.new([vs[i] for i in f])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        g.faces = [[v.index for v in f.verts] for f in bm.faces]
        bm.free()
        for a, b in g.islands:
            edges, vol = set(), 0.0
            for f in g.faces[a:b]:
                p = [g.verts[i] for i in f]
                assert (p[1] - p[0]).cross(p[2] - p[0]).length > 1e-7, (name, "face without area")
                vol += (p[0] - g.verts[g.faces[a][0]]).dot((p[1] - p[0]).cross(p[2] - p[0]))
                edges |= {(f[i], f[(i + 1) % 3]) for i in range(3)}
            assert len(edges) == 3 * (b - a) and all((y, x) in edges for x, y in edges), (name, "island is not closed and manifold")
            if vol < 0:
                g.faces[a:b] = [f[::-1] for f in g.faces[a:b]]


def size_of(parts):
    vs = [v for g in parts.values() for v in g.verts]
    lo, hi = (Vector(f(v[i] for v in vs) for i in range(3)) for f in (min, max))
    return lo, hi


def fit(parts, height):
    """Uniform scale and lift: ground at 0, highest vertex at height. Returns the transform for the joints."""
    lo, hi = size_of(parts)
    k = height / (hi.y - lo.y)
    for g in parts.values():
        g.verts = [Vector((v.x * k, (v.y - lo.y) * k, v.z * k)) for v in g.verts]
    return lambda p: [round(p[0] * k, 3), round((p[1] - lo.y) * k, 3), round(p[2] * k, 3)]


def build(gen, preset):
    """(name -> dict(verts, faces, colours), joints) of one preset, in studs / Roblox axes, checked."""
    parts = gen.build(gen.PRESETS[preset])
    parts = {f"{gen.SLUG}__{k}": g for k, g in parts.items() if g.faces}
    place = fit(parts, gen.HEIGHT)
    orient(parts)
    cols = bake(parts, gen.PRESETS[preset]["palette"])
    meshes = {k: {"verts": g.verts, "faces": g.faces, "colours": cols[k]} for k, g in sorted(parts.items())}
    total = sum(len(m["faces"]) for m in meshes.values())
    worst = max(meshes, key=lambda k: len(meshes[k]["faces"]))
    assert len(meshes[worst]["faces"]) <= MAX_MESH_TRIS, (worst, len(meshes[worst]["faces"]))
    assert total <= gen.MAX_TRIS, (preset, total, gen.MAX_TRIS)
    joints = [{"mesh": f"{gen.SLUG}__{m}", "parent": f"{gen.SLUG}__{p}" if p else None, "pivotStuds": place(at)} for m, p, at in gen.joints()]
    listed = {j["mesh"] for j in joints}
    assert set(meshes) <= listed, set(meshes) - listed
    return meshes, [j for j in joints if j["mesh"] in meshes]


# --------------------------------------------------------------------------- Blender scene, spec
def linear(c):
    return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4


def material(name, glow):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeVertexColor")
    a.layer_name = ATTR
    nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = .75
    b.inputs["Specular IOR Level"].default_value = .15
    if glow:
        nt.links.new(a.outputs["Color"], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = .5
    return m


def scene(gen, meshes, scale=STUD_M, linear_colour=True, materials=True):
    """Fresh scene with one flat-shaded object per mesh under an empty; front = Blender -Y."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    link = bpy.context.scene.collection.objects.link
    root = None
    if materials:
        body, glow = material("Beast | vertex colour", False), material("Beast | glow", True)
        root = bpy.data.objects.new(f"ROOT | {gen.TITLE}", None)
        link(root)
    objects = []
    for name, m in sorted(meshes.items()):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(scale * (cr.P @ v)) for v in m["verts"]], [], m["faces"])
        a = me.color_attributes.new(ATTR, "FLOAT_COLOR", "CORNER")
        flat = [x for c in m["colours"] for x in ((*(linear(v) for v in c), 1) if linear_colour else (*c, 1))]
        a.data.foreach_set("color", flat)
        me.color_attributes.active_color_index = me.color_attributes.render_color_index = 0
        me.shade_flat()
        o = bpy.data.objects.new(name, me)
        assert o.name == name, (o.name, name)
        link(o)
        if materials:
            me.materials.append(glow if name.endswith("_glow") else body)
            o.parent = root
        objects.append(o)
    return objects


def write_json(rel, doc):
    (REPO / rel).write_text(json.dumps(doc, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def write(gen):
    table = []
    for pid in gen.PRESETS:
        meshes, joints = build(gen, pid)
        lo, hi = (Vector(f(v[i] for m in meshes.values() for v in m["verts"]) for i in range(3)) for f in (min, max))
        table.append({"id": pid, "tier": gen.PRESETS[pid]["tier"], "look": gen.PRESETS[pid]["look"], "triangles": sum(len(m["faces"]) for m in meshes.values()),
                      "largestMeshTriangles": max(len(m["faces"]) for m in meshes.values()), "meshCount": len(meshes),
                      "glowMeshes": [n for n in meshes if n.endswith("_glow")], "sizeStuds": [round(x, 3) for x in hi - lo]})
        if pid == gen.DEFAULT:
            default = meshes, joints
    meshes, joints = default
    scene(gen, meshes)
    blend = REPO / "assets/source" / f"{gen.ID}.blend"
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(blend), compress=True)
    bpy.ops.wm.open_mainfile(filepath=str(blend))
    parts, lo, hi = [], Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in sorted((o for o in bpy.data.objects if o.type == "MESH"), key=lambda o: o.name):
        qa = cr.cc.qa_mesh(o, MAX_MESH_TRIS)
        assert not qa["errors"], (o.name, qa["errors"])
        c, s, a, b = cr.bbox_studs(o)
        lo, hi = Vector(map(min, lo, a)), Vector(map(max, hi, b))
        parts.append({"name": o.name, "tris": qa["triangles"], "centreStuds": [round(x, 3) for x in c], "sizeStuds": [round(x, 3) for x in s],
                      "glow": o.name.endswith("_glow")})
    assert {p["name"]: p["tris"] for p in parts} == {n: len(m["faces"]) for n, m in meshes.items()}
    status = "built in Blender and rendered; uploaded 2026-12-30, loaded in a Studio edit view (static); not wired into the game, no rig, no collision, no clips"
    write_json(f"assets/specs/{gen.ID}.json", {
        "id": gen.ID, "category": "creature", "creature": gen.TITLE, "description": gen.DESCRIPTION, "status": status,
        "source": f"assets/source/{gen.ID}.blend", "generator": f"tools/gen/creatures/toy/{Path(gen.__file__).name}",
        "sharedModules": ["tools/gen/creatures/toy/enemy_beast_common.py", "tools/gen/creatures/toy/toy_common.py"],
        "exporter": "tools/gen/creatures/toy/export_enemy_beasts.py",
        "provenance": "procedural, own work: generated by the scripts above. The owner's design sheet was looked at for shape and colours only; nothing was traced or projected, and the sheet is not part of the repository.",
        "license": "project licence (see LICENSE); no third-party content",
        "units": {"blenderUnit": "metre", "studM": STUD_M, "blenderAxes": "Z up, front faces Blender -Y",
                  "robloxAxes": "X right, Y up, Z back, front faces Roblox -Z, ground y = 0", "leftRightRule": "_l at Roblox X < 0, _r at Roblox X > 0"},
        "glb": "1 unit = 1 stud, +Y up, creature faces +Z, COLOR_0 holds sRGB numbers, no materials; *_glow meshes are meant for the Neon material",
        "meshTransforms": "flat children of one empty, identity transforms, vertices baked in rest space, mesh pivot = world origin (ground centre)",
        "preset": gen.DEFAULT, "heightStuds": gen.HEIGHT, "playerHeightStuds": 5.3,
        "bboxStuds": {"lo": [round(x, 3) for x in lo], "hi": [round(x, 3) for x in hi], "size": [round(x, 3) for x in hi - lo]},
        "maxTriangles": gen.MAX_TRIS, "maxTrianglesPerMesh": MAX_MESH_TRIS, "totalTriangles": sum(p["tris"] for p in parts), "parts": parts,
        "joints": {"status": "PROVISIONAL pivots for a later rig, never tested in motion", "list": joints}, "presets": table, "deviations": gen.DEVIATIONS})
    write_json(f"assets/characters/beast-{gen.SLUG}.presets.json", {
        "generatedBy": f"tools/gen/creatures/toy/{Path(gen.__file__).name} --write", "kit": "enemy-beasts",
        "tiers": "names follow the item rarities; Uncommon is the default and has the colours of the owner's sheet",
        "presets": [{"id": r["id"], "creature": gen.SLUG, "tier": r["tier"], "maxTriangles": gen.MAX_TRIS, "palette": gen.PRESETS[r["id"]]["palette"],
                     "options": gen.PRESETS[r["id"]]["options"]} for r in table]})
    for r in table:
        print("PRESET", r["id"], r["triangles"], "tris, largest", r["largestMeshTriangles"], r["meshCount"], "meshes", r["sizeStuds"], r["glowMeshes"])


def review_scene(res):
    """Cycles scene with a soft key and fill sun in front of the pale backdrop of the design sheets; returns (scene, camera, key, fill)."""
    sc = bpy.context.scene
    sc.render.engine, sc.cycles.samples, sc.cycles.use_denoising = "CYCLES", 24, True
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.view_settings.view_transform = "Standard"
    sc.render.image_settings.file_format = "PNG"
    sc.world = bpy.data.worlds.new("Review")
    sc.world.use_nodes = True
    nt = sc.world.node_tree
    nt.nodes.clear()
    out, mix, path = (nt.nodes.new(n) for n in ("ShaderNodeOutputWorld", "ShaderNodeMixShader", "ShaderNodeLightPath"))
    amb, back = (nt.nodes.new("ShaderNodeBackground") for _ in range(2))
    amb.inputs[0].default_value, amb.inputs[1].default_value = (.95, .95, 1, 1), .55
    back.inputs[0].default_value = (.8, .77, .84, 1)
    nt.links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(amb.outputs[0], mix.inputs[1])
    nt.links.new(back.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    lamps = []
    for name, energy, angle, colour in (("Key", 2.6, 12, (1, .97, .92)), ("Fill", .7, 60, (.9, .93, 1))):
        ob = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
        ob.data.energy, ob.data.angle, ob.data.color = energy, math.radians(angle), colour
        sc.collection.objects.link(ob)
        lamps.append(ob)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type, cam.data.clip_end = "ORTHO", 1000
    sc.collection.objects.link(cam)
    sc.camera = cam
    return sc, cam, *lamps


def render(gen, out, only, res, names):
    out = Path(out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    for pid in ([only] if only else gen.PRESETS):
        meshes, _ = build(gen, pid)
        print("BUILD", pid, sum(len(m["faces"]) for m in meshes.values()), {k.split("__")[1]: len(m["faces"]) for k, m in meshes.items()})
        objs = scene(gen, meshes)
        sc, cam, key, fill = review_scene(res)
        pts = [v.co for o in objs for v in o.data.vertices]
        c = (Vector(min(p[i] for p in pts) for i in range(3)) + Vector(max(p[i] for p in pts) for i in range(3))) / 2
        for name, d in {"front": (0, -1, .05), "side": (1, 0, .05), "back": (0, 1, .05), "threequarter": (-.62, -1, .3), "backquarter": (-.62, 1, .35)}.items():
            if names and name not in names.split(","):
                continue
            d = Vector(d).normalized()
            right = Vector((0, 0, 1)).cross(d).normalized()
            up = d.cross(right)
            xs, ys = [(p - c).dot(right) for p in pts], [(p - c).dot(up) for p in pts]
            cam.data.ortho_scale = max(max(xs) - min(xs), max(ys) - min(ys)) * 1.06
            cam.location = c + right * (max(xs) + min(xs)) / 2 + up * (max(ys) + min(ys)) / 2 + d * 30
            cam.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
            for lamp, frm in ((key, d + up * .9 - right * .7), (fill, d * .6 + right + up * .1)):
                lamp.rotation_euler = frm.to_track_quat("Z", "Y").to_euler()
            sc.render.filepath = str(out / f"{pid}-{name}.png")
            bpy.ops.render.render(write_still=True)


def main(gen):
    ap = argparse.ArgumentParser()
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--render")
    ap.add_argument("--preset")
    ap.add_argument("--views")
    ap.add_argument("--res", type=int, default=800)
    a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if a.write:
        write(gen)
    if a.render:
        render(gen, a.render, a.preset, a.res, a.views)
