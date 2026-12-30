"""Faceted low-poly toy style for rigid-part animals (Eldoria), Blender's bundled Python only, DRAFT.

Reusable mesh helpers for the toy redesign of the animals. Everything is authored in Roblox studs, rest pose
(X right, Y up, Z back, front = -Z), into the same creature_common.Geo soup of closed islands that the current
animals use, so wildlife_common's QA, joints, spec writer and the preview clips work unchanged. Differences:
every quad is split into two triangles (visible facets), every face is flat shaded and carries one flat palette
colour (material = palette cell, PaletteUV layer included). Nothing runs on import. Deterministic, no randomness.

Building blocks: half_loft (mirrored body/neck/head), loft (legs), blade (ear, fur tuft), plate (eye, nose),
stick (antler, horn), run (flat-shaded wildlife_common.run).

After every save of a .blend (this repository is public): `mise exec -- node tools/scrub-blend-paths.mjs FILE...`, then the
same with `--check`. Blender stores personal absolute paths in later zstd frames, so a plain zstd decompress looks clean.
"""
import math
import sys
from pathlib import Path

from mathutils import Vector

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import wildlife_common as wc  # noqa: E402

cr, cc, V = wc.cr, wc.cc, wc.V


# --------------------------------------------------------------------------- lofts
def prof(bottom, top, pts):
    """Half ring from bottom centre to top centre. bottom/top: (z, y); pts: (share of the way up, half width)."""
    (zb, yb), (zt, yt) = bottom, top
    return [Vector((w, yb + (yt - yb) * f, zb + (zt - zb) * f)) for f, w in pts]


def _split(a, b, c, d, diag):
    """Two triangles of the quad a-b (ring p) / d-c (ring p+1); the first one touches ring p."""
    return ([a, b, d], [b, c, d]) if diag else ([a, b, c], [a, c, d])


def alternate(p, s):
    return (p + s) % 2


def _add(g, verts, faces, mats):
    """Append one closed island with a material per face."""
    g.add(verts, faces, mats[0])
    g.mats[-len(mats):] = mats


def half_loft(g, halves, colour, cap0=0.05, cap1=0.05, diag=alternate):
    """Closed left/right symmetric loft. halves: half rings (prof), all with the same point count.

    colour(pair, seg, tri) -> material; seg counts from the bottom centre up, tri 0 touches ring `pair`, tri 1
    the next ring. diag(pair, seg) -> bool picks the split; the default alternates like a faceted toy.
    """
    k = len(halves[0])
    n = 2 * (k - 1)
    verts, faces, mats = [], [], []
    for h in halves:
        if len(h) != k or abs(h[0].x) > 1e-9 or abs(h[-1].x) > 1e-9:
            raise ValueError("half_loft: rings need equal point counts and centred ends")
        verts += h + [Vector((-p.x, p.y, p.z)) for p in reversed(h[1:-1])]
    for p in range(len(halves) - 1):
        a0, b0 = p * n, (p + 1) * n
        for s in range(k - 1):
            for left in (False, True):
                i, j = ((n - s) % n, n - s - 1) if left else (s, s + 1)
                for t, f in enumerate(_split(a0 + i, a0 + j, b0 + j, b0 + i, diag(p, s))):
                    faces.append(f)
                    mats.append(colour(p, s, t))
    last = len(halves) - 1
    for r, cap, nb in ((0, cap0, 1), (last, cap1, last - 1)):
        c = sum(verts[r * n:(r + 1) * n], Vector((0, 0, 0))) / n
        d = c - sum(verts[nb * n:(nb + 1) * n], Vector((0, 0, 0))) / n
        pole = len(verts)
        verts.append(Vector((0, c.y, c.z)) + d.normalized() * cap)
        for i in range(n):
            s = i if i < k - 1 else n - 1 - i
            faces.append([r * n + i, r * n + (i + 1) % n, pole])
            mats.append(colour(min(r, last - 1), s, 1 if r else 0))
    _add(g, verts, faces, mats)


def loft(g, rings, colour, side=1, cap0=0.0, cap1=0.0, diag=alternate):
    """Closed loft through rings of equal length (3D points, right side; side -1 mirrors x)."""
    n = len(rings[0])
    verts, faces, mats = [V(side, p) for r in rings for p in r], [], []
    for p in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            for t, f in enumerate(_split(p * n + i, p * n + j, (p + 1) * n + j, (p + 1) * n + i, diag(p, i))):
                faces.append(f)
                mats.append(colour(p, i, t))
    last = len(rings) - 1
    for r, cap, nb in ((0, cap0, 1), (last, cap1, last - 1)):
        c = sum(verts[r * n:(r + 1) * n], Vector((0, 0, 0))) / n
        d = c - sum(verts[nb * n:(nb + 1) * n], Vector((0, 0, 0))) / n
        pole = len(verts)
        verts.append(c + d.normalized() * cap)
        for i in range(n):
            faces.append([r * n + i, r * n + (i + 1) % n, pole])
            mats.append(colour(min(r, last - 1), i, 1 if r else 0))
    _add(g, verts, faces, mats)


def box_ring(y, x0, x1, z0, z1, cut=0.3, dy=()):
    """Eight-sided bevelled rectangle at height y (x0 inner, x1 outer, z0 front, z1 back).

    Point order: front inner, front outer, outer front, outer back, back outer, back inner, inner back, inner
    front. dy: optional height offset per point (zigzag fur edges).
    """
    cx, cz = (x1 - x0) * cut, (z1 - z0) * cut
    pts = [(x0 + cx, z0), (x1 - cx, z0), (x1, z0 + cz), (x1, z1 - cz), (x1 - cx, z1), (x0 + cx, z1), (x0, z1 - cz),
           (x0, z0 + cz)]
    return [Vector((x, y + o, z)) for (x, z), o in zip(pts, dy or (0.0,) * 8)]


# --------------------------------------------------------------------------- plates, blades, sticks
def basis(normal, up=(0, 1, 0)):
    """(u, v, n): u sideways, v upwards in the plane, n the outward normal."""
    n = Vector(normal).normalized()
    u = Vector(up).cross(n).normalized()
    return u, n.cross(u), n


def plate(g, centre, normal, outline, mat, thick=0.03, dome=0.02, side=1, up=(0, 1, 0)):
    """Small closed domed plate (eye, highlight). outline: (u, v) points in the plane, see basis."""
    u, v, n = basis(normal, up)
    c = Vector(centre)
    k = len(outline)
    front = [c + u * a + v * b for a, b in outline]
    mid = sum(front, Vector((0, 0, 0))) / k
    verts = front + [p - n * thick for p in front] + [mid + n * dome, mid - n * thick]
    faces = []
    for i in range(k):
        j = (i + 1) % k
        faces += [[i, j, 2 * k], [k + j, k + i, 2 * k + 1], [i, k + i, k + j], [i, k + j, j]]
    _add(g, [V(side, p) for p in verts], faces, [mat] * len(faces))


def bar(g, a, b, r, mat, side=1):
    """Thin square rod from a to b (mouth line)."""
    a, b = Vector(a), Vector(b)
    t = (b - a).normalized()
    up = Vector((0, 1, 0))
    w = t.cross(up).normalized()
    up = w.cross(t)
    rings = [[p + w * r + up * r, p - w * r + up * r, p - w * r - up * r, p + w * r - up * r] for p in (a, b)]
    loft(g, rings, lambda p, i, t: mat, side)


def blade(g, a, b, normal, stations, front, back, mats, side=1):
    """Pointed leaf from a to b: fur tuft or ear. stations: (t, half width); the tip is added at b.

    front/back: offset of the centre line along +normal / -normal. mats: (one front half, other front half, back).
    """
    a, b = Vector(a), Vector(b)
    axis = b - a
    n = Vector(normal)
    n = (n - axis * (n.dot(axis) / axis.length_squared)).normalized()
    w = axis.normalized().cross(n)
    m = (mats[0], mats[1], mats[2], mats[2])
    verts, faces, cols = [], [], []
    for t, hw in stations:
        c, fade = a + axis * t, 1.0 - 0.45 * t
        verts += [c - w * hw, c + n * front * fade, c + w * hw, c - n * back * fade]
    tip = len(verts)
    verts.append(b)
    for i in range(len(stations) - 1):
        for s in range(4):
            q = (s + 1) % 4
            for f in _split(4 * i + s, 4 * i + q, 4 * i + 4 + q, 4 * i + 4 + s, s % 2):
                faces.append(f)
                cols.append(m[s])
    e = 4 * (len(stations) - 1)
    for s in range(4):
        faces.append([e + s, e + (s + 1) % 4, tip])
        cols.append(m[s])
    faces += [[0, 3, 1], [1, 3, 2]]
    cols += [mats[2]] * 2
    _add(g, [V(side, p) for p in verts], faces, cols)


def clump(g, pts, widths, thick, normal, mat, side=1):
    """Thick pointed fur clump (ruff, mane, tail) along a curve; the last point is the tip.

    widths: half width per point except the tip; thick: half thickness. Bevelled six-sided cross-section.
    """
    pts = [Vector(p) for p in pts]
    rings = []
    for i, p in enumerate(pts[:-1]):
        t = (pts[i + 1] - pts[max(i - 1, 0)]).normalized()
        n = Vector(normal)
        n = (n - t * n.dot(t)).normalized()
        w, h = t.cross(n) * widths[i], n * thick
        rings.append([p - w, p - w * .5 + h, p + w * .5 + h, p + w, p + w * .5 - h, p - w * .5 - h])
    tip = pts[-1]
    rings.append([tip + (q - pts[-2]) * .12 for q in rings[-1]])  # blunt tip, thick toy look
    loft(g, rings, lambda p, i, t: mat, side)


def stick(g, pts, radii, mats, segs=5, side=1, flat=1.0):
    """Faceted tapering branch ending in a point: one ring per control point but the last. mats per segment."""
    pts = [Vector(p) for p in pts]
    verts, faces, cols = [], [], []
    x = Vector((0, 0, 1))
    for i, p in enumerate(pts[:-1]):
        t = (pts[i + 1] - pts[max(i - 1, 0)]).normalized()
        x = x - t * x.dot(t)
        if x.length < 1e-3:
            x = Vector((1, 0, 0)) - t * t.x
        x.normalize()
        y = t.cross(x)
        for k in range(segs):
            ang = 2 * math.pi * k / segs
            verts.append(p + x * (radii[i] * math.cos(ang)) + y * (radii[i] * flat * math.sin(ang)))
    rings = len(pts) - 1
    for r in range(rings - 1):
        for k in range(segs):
            q = (k + 1) % segs
            for f in _split(r * segs + k, r * segs + q, (r + 1) * segs + q, (r + 1) * segs + k, alternate(r, k)):
                faces.append(f)
                cols.append(mats[r])
    tip = len(verts)
    verts += [pts[-1], sum(verts[:segs], Vector((0, 0, 0))) / segs]
    for k in range(segs):
        q = (k + 1) % segs
        faces += [[(rings - 1) * segs + k, (rings - 1) * segs + q, tip], [q, k, tip + 1]]
        cols += [mats[-1], mats[0]]
    _add(g, [V(side, p) for p in verts], faces, cols)


# --------------------------------------------------------------------------- pipeline
_smooth_mesh = cr.make_mesh


def flat_mesh(name, geo):
    """creature_common.make_mesh, but flat shaded (the toy look) and without sharp-edge data."""
    me = _smooth_mesh(name, geo)
    sharp = me.attributes.get("sharp_edge")
    if sharp:
        me.attributes.remove(sharp)
    me.shade_flat()
    for mat in me.materials:  # matte toy look: no grey sheen on black eyes and hooves
        mat.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.1
    return me


def run(species, prog):
    """wildlife_common.run with flat-shaded meshes; use --out/--spec scratch paths while the style is a draft."""
    cr.make_mesh = flat_mesh  # this Blender process only; the shared module file stays untouched
    try:
        wc.run(species, prog)
    finally:
        cr.make_mesh = _smooth_mesh
