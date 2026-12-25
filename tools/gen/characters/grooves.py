"""Recessed grooves (scars, notches, wrinkles) cut INTO the front of a closed head mesh. Runs only inside Blender's Python.

Owner rule: on every face these marks go inward, never raised on top. carve() replaces the skin faces under a groove by
a local re-triangulation (the mesh stays closed, no loose strips): a V-shaped cut, rim on the original skin, floor line
pushed in along the skin normal, the cut painted with the darker floor material. check() is the gate: carve() raises when a groove vertex lies outside
the skin it was cut from, when a floor is not recessed, or when the island is no longer closed.

  import grooves
  report = grooves.carve(geo, [grooves.Groove([(x, y), ...], width, depth)], skin_mat, floor_mat, island=0)

Points are (x, y) in part-local studs (front = -Z). The visible front surface along a groove must belong to the named
island; grooves must not touch each other. Self-test:
  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/grooves.py
"""
import math
from collections import Counter, namedtuple

from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt, intersect_line_line_2d

Groove = namedtuple("Groove", "points width depth steps", defaults=(5,))  # steps: segments along the groove
TOL = 1e-5  # studs, numerical noise of the ray cast
FACE_TOL = 0.003  # studs: chords of re-triangulated skin over a hollow of the original
MIN_RECESS = 0.010  # studs, deepest point of every groove
Z_FAR = 4.0


def _tree(verts, faces):
    return BVHTree.FromPolygons([tuple(v) for v in verts], [tuple(f) for f in faces])


def _front(tree, x, y):
    hit = tree.ray_cast(Vector((x, y, -Z_FAR)), Vector((0, 0, 1)))
    if hit[0] is None:
        raise ValueError(f"groove point ({x:.3f}, {y:.3f}) misses the skin")
    return hit


def _normal(tree, x, y, r=0.025):
    """Outward skin normal averaged over the facets around the point."""
    hits = [_front(tree, x + dx, y + dy)[1] for dx, dy in ((0, 0), (r, 0), (-r, 0), (0, r), (0, -r))]
    return sum((n if n.z < 0 else -n for n in hits), Vector()).normalized()


def _inside(p, poly):
    odd = False
    for a, b in zip(poly, poly[1:] + poly[:1]):
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]:
            odd = not odd
    return odd


def _curve(points, steps):
    """Catmull-Rom through the 2D control points, resampled to `steps` equally long segments."""
    p = [Vector((x, y)) for x, y in points]
    ext = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    fine = []
    for a, b, c, d in zip(ext, ext[1:], ext[2:], ext[3:]):
        for k in range(12):
            t = k / 12
            fine.append(0.5 * (b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t * t
                               + (b * 3 - a - c * 3 + d) * t ** 3))
    fine.append(p[-1])
    at = [0.0]
    for a, b in zip(fine, fine[1:]):
        at.append(at[-1] + (b - a).length)
    out, k = [fine[0]], 0
    for n in range(1, steps):
        s = at[-1] * n / steps
        while at[k + 1] < s:
            k += 1
        out.append(fine[k].lerp(fine[k + 1], (s - at[k]) / (at[k + 1] - at[k])))
    return out + [fine[-1]]


def _rows(groove):
    """(point, vector to the left rim, depth) from tip to tip; width and depth fade out at both tips."""
    pts = _curve(groove.points, groove.steps)
    n, rows = len(pts) - 1, []
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, n)] - pts[max(k - 1, 0)]).normalized()
        f = math.sin(math.pi * k / n) ** 0.7 if 0 < k < n else 0.0
        rows.append((p, Vector((-t.y, t.x)) * groove.width / 2 * f, groove.depth * f))
    return rows


def carve(geo, grooves, skin, floor, island=0, clear=0.009):
    """Cut the grooves into geo (in place) and return the measured report of check()."""
    f0, f1 = geo.islands[island]
    faces = [list(f) for f in geo.faces[f0:f1]]
    before = [Vector(v) for v in geo.verts]
    skin_tree, all_tree = _tree(before, faces), _tree(before, geo.faces)
    new, rims, lines, per = [], [], [], []  # new: (xy, final position); rims: xy polygons; lines: index pairs into new
    touched = set()
    for g in grooves:
        rows = _rows(g)
        mid, m, base = rows[1:-1], len(rows) - 2, len(new)
        for p in (rows[0][0], rows[-1][0], *(p + w for p, w, _d in mid), *(p - w for p, w, _d in mid)):
            new.append((p, _front(skin_tree, p.x, p.y)[0]))
        for p, _w, depth in mid:
            new.append((p, _front(skin_tree, p.x, p.y)[0] - _normal(skin_tree, p.x, p.y) * depth))
        left, right, low = ([base + 2 + m * k + i for i in range(m)] for k in range(3))
        for chain in (left, right, low):
            chain = [base, *chain, base + 1]
            lines += zip(chain, chain[1:])
        rim = [new[i][0] for i in (base, *left, base + 1, *reversed(right))]
        rims.append(rim)
        per.append(range(base, len(new)))
        for a, b in zip(rim, rim[1:] + rim[:1]):
            for k in range(4):
                q = a.lerp(b, k / 4)
                hit = _front(skin_tree, q.x, q.y)
                if _front(all_tree, q.x, q.y)[0].z < hit[0].z - TOL:
                    raise ValueError(f"groove at ({q.x:.3f}, {q.y:.3f}) is covered by another island")
                touched.add(hit[2])
    ring_verts = {i for k in touched for i in faces[k]}
    patch = {k for k, f in enumerate(faces) if ring_verts & set(f)}
    edges = Counter(frozenset(e) for k in patch for e in zip(faces[k], faces[k][1:] + faces[k][:1]))
    border = [tuple(e) for e, n in edges.items() if n == 1]
    keep = {i for e in border for i in e}
    segs = [(new[a][0], new[b][0]) for a, b in lines]

    def far(i):
        p = before[i].xy
        for a, b in segs:
            d = b - a
            t = min(1.0, max(0.0, (p - a).dot(d) / d.length_squared))
            if (p - a - d * t).length < clear:
                return False
        return not any(_inside(p, rim) for rim in rims)

    old = sorted(keep | {i for k in patch for i in faces[k] if far(i)})
    at = {i: k for k, i in enumerate(old)}
    xy = [before[i].xy for i in old] + [q for q, _p in new]
    cons = [(at[a], at[b]) for a, b in border]
    cons += [(len(old) + a, len(old) + b) for a, b in lines]
    kept = [tuple(e) for e, n in edges.items() if n > 1]
    for k in sorted(patch):  # a bent quad is split along the diagonal that lies further in, so no skin moves outward
        if len(faces[k]) == 4:
            a, b, c, d = faces[k]
            kept.append((a, c) if before[a].z + before[c].z > before[b].z + before[d].z else (b, d))
    for a, b in kept:  # original mesh edges stay where no groove cuts them, so the skin keeps its shape
        if a in at and b in at and not any(
                intersect_line_line_2d(before[a].xy, before[b].xy, c, d) for c, d in segs):
            cons.append((at[a], at[b]))
    cv, _ce, cf, orig, _oe, _of = delaunay_2d_cdt(xy, cons, [], 0, 1e-7)
    if len(cv) != len(xy) or any(len(o) != 1 for o in orig):
        raise ValueError("grooves cross each other or the border of their skin patch")
    base = len(geo.verts)
    ids = [old[o[0]] if o[0] < len(old) else base + o[0] - len(old) for o in orig]
    outline = [[before[i].xy for i in faces[k]] for k in patch]
    out, mats = [], []
    for f in cf:
        c = sum((cv[i] for i in f), Vector((0, 0))) / 3
        if not any(_inside(c, poly) for poly in outline):
            continue
        a, b, d = (cv[i] for i in f)
        if (b - a).cross(d - a) > 0:  # front faces look to -Z: clockwise in the (x, y) plane
            f = list(reversed(f))
        out.append([ids[i] for i in f])
        mats.append(floor if any(_inside(c, rim) for rim in rims) else skin)
    geo.verts += [Vector(p) for _q, p in new]
    keep_f = [k for k in range(f1 - f0) if k not in patch]
    geo.mats[f0:f1] = [geo.mats[f0 + k] for k in keep_f] + mats
    geo.faces[f0:f1] = [faces[k] for k in keep_f] + out
    shift = len(keep_f) + len(out) - (f1 - f0)
    geo.islands = [(a + shift, b + shift) if a >= f1 else (a, b + shift) if (a, b) == (f0, f1) else (a, b)
                   for a, b in geo.islands]
    per = [[base + i for i in ids_] for ids_ in per]
    report = check(before, faces, geo, island, per, len(keep_f))
    _compact(geo)
    return report


def check(skin_verts, skin_faces, geo, island, groove_verts, first_new=0):
    """Gate: every groove vertex on or below the original skin, every groove recessed, the island still closed."""
    tree = _tree(skin_verts, skin_faces)
    depth = [[(geo.verts[i] - (h := _front(tree, geo.verts[i].x, geo.verts[i].y))[0]).dot(
        h[1] if h[1].z > 0 else -h[1]) for i in ids] for ids in groove_verts]
    out_v = max(-min(d) for d in depth)
    if out_v > TOL:
        raise ValueError(f"groove vertex {out_v:.5f} studs OUTSIDE the original skin (marks go inward)")
    f0, f1 = geo.islands[island]
    out_f = 0.0
    for f in geo.faces[f0 + first_new:f1]:  # the re-triangulated patch
        q = [geo.verts[i] for i in f]
        for p in [sum(q, Vector()) / len(q)] + [(a + b) / 2 for a, b in zip(q, q[1:] + q[:1])]:
            h = _front(tree, p.x, p.y)
            out_f = max(out_f, (h[0].z - p.z) * abs(h[1].z))
    directed = Counter(e for f in geo.faces[f0:f1] for e in zip(f, f[1:] + f[:1]))
    if any(n != 1 or directed[(b, a)] != 1 for (a, b), n in list(directed.items())):
        raise ValueError("the carved island is not closed and consistently oriented")
    if out_f > FACE_TOL:
        raise ValueError(f"re-triangulated skin {out_f:.5f} studs outside the original skin > {FACE_TOL}")
    shallow = min(max(d) for d in depth)
    if shallow < MIN_RECESS:
        raise ValueError(f"a groove is only {shallow:.4f} studs deep < {MIN_RECESS}")
    return {"grooves": len(groove_verts), "vertices": sum(map(len, groove_verts)), "maxOutsideStuds": abs(round(max(out_v, 0.0), 5)),
            "maxSkinFaceOutsideStuds": round(out_f, 4), "shallowestGrooveStuds": round(shallow, 4),
            "deepestGrooveStuds": round(max(max(d) for d in depth), 4)}


def _compact(geo):
    used = sorted({i for f in geo.faces for i in f})
    at = {i: k for k, i in enumerate(used)}
    geo.verts = [geo.verts[i] for i in used]
    geo.faces = [[at[i] for i in f] for f in geo.faces]
    geo.tags = {k: {at[i] for i in s if i in at} for k, s in geo.tags.items()}


def selftest():
    import variant_common as vc

    def ball():
        g = vc.Geo()
        vc.ellipsoid(g, (0, 0, 0), (0.5, 0.6, 0.5), "skin", u=30, v=20)
        return g

    def rejected(fn, text):
        try:
            fn()
        except ValueError as e:
            assert text in str(e), e
            return
        raise AssertionError(f"not rejected: {text}")

    line = Groove([(-0.10, 0.05), (0.0, 0.0), (0.12, 0.04)], 0.03, 0.02)
    g, src = ball(), ball()
    rep = carve(g, [line], "skin", "dark")
    assert rep["maxOutsideStuds"] == 0.0 and rep["deepestGrooveStuds"] > 0.015 and "dark" in g.mats, rep
    floor = {i for f, m in zip(g.faces, g.mats) if m == "dark" for i in f}
    low = max(floor, key=lambda i: g.verts[i].z)
    g.verts[low] = g.verts[low] + Vector((0, 0, -0.03))  # the same vertex raised above the skin
    rejected(lambda: check(src.verts, src.faces, g, 0, [sorted(floor)]), "OUTSIDE")
    rejected(lambda: carve(ball(), [line._replace(depth=-0.02)], "skin", "dark"), "OUTSIDE")
    rejected(lambda: carve(ball(), [line._replace(depth=0.002)], "skin", "dark"), "deep")
    rejected(lambda: carve(ball(), [line, Groove([(0, -0.1), (0, 0.1)], 0.03, 0.02)], "skin", "dark"), "cross")
    covered = ball()
    vc.ellipsoid(covered, (0, 0, -0.5), (0.05, 0.05, 0.05), "skin")
    rejected(lambda: carve(covered, [line], "skin", "dark"), "covered")
    print("GROOVES SELFTEST OK", rep)


if __name__ == "__main__":
    import sys
    from pathlib import Path
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    selftest()
