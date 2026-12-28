"""RobelioR volcano sample cone: modular ring sectors (Blender part; the height field is robelior_cone_field.py).

288 stud base diameter x 144 high (about 1/3 scale of the planned 860 x 430 volcano), four rings A..D of sectors
(each module below 64 studs per axis), a crater from four 90 degree sectors, three lava rivers at 90/210/330 degrees
with fixed ports at the ring seams, three foot lakes and one switchback path in the 120 degree sector between the
rivers at 210 and 330 degrees. Registered into robelior_rock.MODULES by entries(); ids from ENV-626.

Every sector module is built in its own frame: cone axis at the origin, sector centre on +x, then the generic Module
finish() centres it on its bounding box. Module.shift (d) gives the axis in module coordinates: place a module for a
sector centred at angle t with rotation t about Z at  axis_world - Rz(t) * d.xy,  height cone_foot_z - d.z.
"""
from __future__ import annotations

import math
import zlib

import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

import robelior_cone_field as F
from robelior_cone_field import DEG, HB, STEP_DEG, hw, ell, surf, path_near, river_lat, carve_hw, ss, BRAIDS

RR = None
FIRST_ID = 626
LATE_IDS = {"cone_a_river_path_330": 661, "cone_b_river_path_330": 662, "cone_d_river_path_210": 663}   # added later: ids 626..660 keep their meaning
CONE_PAL = {"dark": "#1D2027", "mid": "#3F4452", "light": "#707687"}
PATH_PAL = {"dark": "#4A4741", "mid": "#76705F", "light": "#9A927C"}
RINGS = [
    dict(name="A", ro=144.0, ri=112.0, river_w=24, plain=(24, 24, 24, 24)),
    dict(name="B", ro=112.0, ri=82.0, river_w=24, plain=(24, 24, 24, 24)),
    dict(name="C", ro=82.0, ri=56.0, river_w=42, plain=(39, 39)),
    dict(name="D", ro=56.0, ri=34.0, river_w=48, plain=(36, 36)),
]
CRATER_C = (0.0, 90.0, 180.0, 270.0)
INSTANCES = []          # (module key, centre angle deg) for the scenes
LAKE_Z0, LAKE_Z1 = 145.0, 148.0
BENCH_DEV, WALL_DEV = 0.25, 3.0     # allowed |visual - collision| height in studs on the path bench / on its wall strips


# ------------------------------------------------------------------ layout
def ring_sectors(ring):
    out = []
    for p in range(3):
        base = 90.0 + 120.0 * p
        out.append(dict(c=base, w=ring["river_w"], kind="river", j=0))
        start = base + ring["river_w"] / 2
        for j, w in enumerate(ring["plain"], start=1):
            out.append(dict(c=start + w / 2, w=w, kind="plain", j=j))
            start += w
    return out


def grid_axes(ri, ro, c, w, step_r=3.0):
    nr = max(3, round((ro - ri) / step_r))
    nt = int(round(w / STEP_DEG))
    rs = [ri + (ro - ri) * i / nr for i in range(nr + 1)]
    rs[-1] = ro
    tls = [-w / 2 + STEP_DEG * j for j in range(nt + 1)]
    return rs, tls


def touches_path(ring, sec):
    """True if the path bench changes the surface anywhere in the sector (then the sector is its own module)"""
    rs, tls = grid_axes(ring["ri"], ring["ro"], sec["c"], sec["w"])
    for r in rs:
        for tl in tls:
            th = sec["c"] + tl
            if abs(surf(r, th, path=True) - surf(r, th, path=False)) > 1e-9:
                return True
    return False


# ------------------------------------------------------------------ helpers
def _colfn(rng, c_deg, path):
    base = RR.facet_colfn(CONE_PAL, rng, contrast=1.9, top_boost=0.14, noise=0.1)
    pf = RR.facet_colfn(PATH_PAL, rng, contrast=1.2, top_boost=0.1, noise=0.06)
    ca, sa = math.cos(c_deg * DEG), math.sin(c_deg * DEG)

    def f(n, c):
        if path:
            x, y = c.x * ca - c.y * sa, c.x * sa + c.y * ca
            if n.z > 0.5 and path_near(x, y)[0] <= HB:
                return pf(n, c)
        return base(n, c)
    return f


def _max_gap(top, bot):
    bm = bmesh.new()
    res = bmesh.ops.convex_hull(bm, input=[bm.verts.new(p) for p in top + bot])
    bm.normal_update()
    cen = sum((p for p in top + bot), Vector()) / (len(top) + len(bot))
    planes = []
    for f in res["geom"]:
        if isinstance(f, bmesh.types.BMFace):
            n = f.normal.copy()
            if n.dot(f.calc_center_median() - cen) < 0:      # orient outward whatever the hull op returned
                n = -n
            if n.z > 0.05:
                planes.append((n, f.verts[0].co.copy()))
    gap = 0.0
    for p in top:
        zs = [q.z - (n.x * (p.x - q.x) + n.y * (p.y - q.y)) / n.z for n, q in planes]
        if zs:
            gap = max(gap, min(zs) - p.z)
    bm.free()
    return gap


def _tol(top, c_deg, path):
    for p in top:
        r = math.hypot(p.x, p.y)
        th = c_deg + math.degrees(math.atan2(p.y, p.x))
        if path and path_near(r * math.cos(th * DEG), r * math.sin(th * DEG))[0] < HB + 9.0:
            return 0.4
        lat, _rv = river_lat(r, th)
        if lat is not None and r > 30.0 and abs(lat) < carve_hw(r) + 6.0:
            return 1.8
    return 3.2


def _covered_cells(X, Y, c_deg):
    """(grid cells that touch the path corridor, which must not get a patch hull, or lie completely in corridor + wall strip;
    cells partly in the wall strip)"""
    ca, sa = math.cos(c_deg * DEG), math.sin(c_deg * DEG)
    out, near = set(), set()
    for i in range(len(X) - 1):
        for j in range(len(X[0]) - 1):
            ds = []
            for a in range(5):
                for b in range(5):
                    u, v = a / 4, b / 4
                    x, y = (((1 - u) * ((1 - v) * G[i][j] + v * G[i][j + 1]) + u * ((1 - v) * G[i + 1][j] + v * G[i + 1][j + 1])) for G in (X, Y))
                    ds.append(path_near(x * ca - y * sa, x * sa + y * ca)[0])
            if min(ds) < HB + 0.4:
                assert max(ds) < HB + F.STRIP, "a cell at the path corridor is not covered by the wall strip"
                out.add((i, j))
            elif max(ds) < HB + F.STRIP - 0.2:
                out.add((i, j))
            elif min(ds) < HB + F.STRIP:
                near.add((i, j))
    return out, near


def patch_hulls(m, prefix, X, Y, Z, zbot, c_deg, path):
    ni, nj = len(Z), len(Z[0])
    count = [0]
    covered, near = _covered_cells(X, Y, c_deg) if path else (set(), set())

    def quarters(i, j):
        """a cell at the wall foot or crest: four small hulls instead of one that bridges the hollow"""
        P = [[None] * 3 for _ in range(3)]
        for a in range(3):
            for b in range(3):
                u, v = a / 2, b / 2
                x, y = (((1 - u) * ((1 - v) * G[i][j] + v * G[i][j + 1]) + u * ((1 - v) * G[i + 1][j] + v * G[i + 1][j + 1])) for G in (X, Y))
                P[a][b] = Vector((x, y, surf(math.hypot(x, y), c_deg + math.degrees(math.atan2(y, x)))))
        flat = [p for row in P for p in row]
        if _max_gap(flat, [Vector((p.x, p.y, zbot)) for p in flat]) <= 0.8:
            return False
        for a in range(2):
            for b in range(2):
                top = [P[a][b], P[a][b + 1], P[a + 1][b], P[a + 1][b + 1]]
                emit(top, [Vector((p.x, p.y, zbot)) for p in top])
        return True

    def pts(i0, i1, j0, j1):
        top = [Vector((X[i][j], Y[i][j], Z[i][j])) for i in range(i0, i1 + 1) for j in range(j0, j1 + 1)]
        return top, [Vector((p.x, p.y, zbot)) for p in top]

    def emit(top, bot):
        count[0] += 1
        m.hull(f"{prefix}-{count[0]}", [p.copy() for p in top + bot])

    def rec(i0, i1, j0, j1):
        if covered:
            n = sum((i, j) in covered for i in range(i0, i1) for j in range(j0, j1))
            if n == (i1 - i0) * (j1 - j0):
                return
            if n:
                if i1 - i0 >= j1 - j0:
                    rec(i0, (i0 + i1) // 2, j0, j1)
                    rec((i0 + i1) // 2, i1, j0, j1)
                else:
                    rec(i0, i1, j0, (j0 + j1) // 2)
                    rec(i0, i1, (j0 + j1) // 2, j1)
                return
        top, bot = pts(i0, i1, j0, j1)
        if (i1 - i0, j1 - j0) == (1, 1) and (i0, j0) in near and quarters(i0, j0):
            return
        small = 1 if _tol(top, c_deg, path) < 1.0 else 2
        if i1 - i0 <= small and j1 - j0 <= small:
            return emit(top, bot)
        if _max_gap(top, bot) <= _tol(top, c_deg, path):
            return emit(top, bot)
        di = (i1 - i0) * 3.0
        dj = (j1 - j0) * STEP_DEG * DEG * max(math.hypot(X[i1][j0], Y[i1][j0]), 1.0)
        if (di >= dj and i1 - i0 > small) or j1 - j0 <= small:
            mid = (i0 + i1) // 2
            rec(i0, mid, j0, j1)
            rec(mid, i1, j0, j1)
        else:
            mid = (j0 + j1) // 2
            rec(i0, i1, j0, mid)
            rec(i0, i1, mid, j1)
    rec(0, ni - 1, 0, nj - 1)


def sector_solid(m, rs, tls, c_deg, path, zbot_fn):
    """Closed solid below the height field: top grid, side skirts, flat strip bottom. Returns X, Y, Z node grids."""
    nr, nt = len(rs) - 1, len(tls) - 1
    X = [[rs[i] * math.cos(t * DEG) for t in tls] for i in range(nr + 1)]
    Y = [[rs[i] * math.sin(t * DEG) for t in tls] for i in range(nr + 1)]
    Z = [[surf(rs[i], c_deg + t, path=path) for t in tls] for i in range(nr + 1)]
    zbot = zbot_fn(Z)
    bm = bmesh.new()
    pole = rs[0] == 0.0
    T = [[None] * (nt + 1) for _ in range(nr + 1)]
    for i in range(nr + 1):
        for j in range(nt + 1):
            if pole and i == 0 and j > 0:
                T[i][j] = T[0][0]
            else:
                T[i][j] = bm.verts.new((X[i][j], Y[i][j], Z[i][j]))
    B = {}

    def bot(i, j):
        key = (0, 0) if (pole and i == 0) else (i, j)
        if key not in B:
            B[key] = bm.verts.new((X[i][j], Y[i][j], zbot))
        return B[key]
    for i in range(nr):
        for j in range(nt):
            vs = [T[i][j], T[i][j + 1], T[i + 1][j + 1], T[i + 1][j]]
            vs = [v for k, v in enumerate(vs) if v not in vs[:k]]
            if len(vs) >= 3:
                bm.faces.new(vs)
    def wall(a, b):
        (i0, j0), (i1, j1) = a, b
        vs = [T[i0][j0], T[i1][j1], bot(i1, j1), bot(i0, j0)]
        vs = [v for k, v in enumerate(vs) if v not in vs[:k]]
        if len(vs) >= 3:
            bm.faces.new(vs)
    for j in range(nt):
        wall((nr, j), (nr, j + 1))
        if not pole:
            wall((0, j), (0, j + 1))
    for i in range(nr):
        wall((i, 0), (i + 1, 0))
        wall((i, nt), (i + 1, nt))
    for j in range(nt):
        loop = [bot(0, j)]
        loop += [bot(i, j + 1) for i in range(nr + 1)] if j + 1 == nt else [bot(0, j + 1), bot(nr, j + 1)]
        loop += [bot(i, j) for i in range(nr, 0, -1)] if j == 0 else [bot(nr, j)]
        ded = []
        for v in loop:
            if not ded or ded[-1] is not v:
                ded.append(v)
        if len(ded) > 1 and ded[0] is ded[-1]:
            ded.pop()
        bm.faces.new(ded)
    rng = m.rng
    m.part().add_bm(bm, _colfn(rng, c_deg, path))
    return X, Y, Z, zbot


# ------------------------------------------------------------------ path sectors: everything from the one centre line
_ROWS = []


def path_rows():
    """Cross-sections of the path in cone world coordinates, one list of 7 points (x, y, z) per station: outer strip, wall crest
    or toe, bench edge, centre, bench edge, wall crest or toe, outer strip. After the last station follows the half round
    landing: rows of 4 points (centre, edge, crest, strip) turning about the path end."""
    if _ROWS:
        return _ROWS

    def surf_xy(x, y):
        return surf(math.hypot(x, y), math.degrees(math.atan2(y, x)))

    def side(x, y, z, nx, ny):
        u = 0.8
        while u < F.STRIP - 1.0:
            q = surf(math.hypot(x + nx * (HB + u), y + ny * (HB + u)), math.degrees(math.atan2(y + ny * (HB + u), x + nx * (HB + u))))
            if z - F.WALL_DN * u + 0.02 < q < z + F.WALL_UP * u - 0.02:
                break
            u += 0.2
        e = [(x + nx * d, y + ny * d) for d in (HB, HB + u, HB + F.STRIP)]
        return [(*e[0], z), (*e[1], surf_xy(*e[1])), (*e[2], surf_xy(*e[2]))]
    main = []
    for x, y, z, tx, ty in F.PATH:
        r, l_ = side(x, y, z, ty, -tx), side(x, y, z, -ty, tx)
        main.append(r[::-1] + [(x, y, z)] + l_)
    x, y, z, tx, ty = F.PATH[-1]
    cap = []
    for k in range(0, 9):
        a = -math.pi / 2 + math.pi * k / 8
        nx, ny = tx * math.cos(a) - ty * math.sin(a), tx * math.sin(a) + ty * math.cos(a)
        cap.append([(x, y, z)] + side(x, y, z, nx, ny))
    _ROWS.extend((main, cap))
    return _ROWS


_STRIP_BVH = []


def strip_z(x, y):
    """height of the row mesh (bench + wall strips, linear between the cross-sections) at a world point, or None outside it"""
    if not _STRIP_BVH:
        V, T = [], []
        for rows in path_rows():
            for a, b in zip(rows, rows[1:]):
                for i in range(len(a) - 1):
                    k = len(V)
                    V += [Vector(q) for q in (a[i], a[i + 1], b[i], b[i + 1])]
                    T += [(k, k + 1, k + 3), (k, k + 3, k + 2)]
        _STRIP_BVH.append(BVHTree.FromPolygons(V, T))
    h = _STRIP_BVH[0].ray_cast(Vector((x, y, 400.0)), Vector((0, 0, -1)), 500.0)
    return None if h[0] is None else h[0].z


def _in_poly(poly, x, y):
    odd = False
    for (ax, ay), (bx, by) in zip(poly, poly[1:] + poly[:1]):
        if (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay):
            odd = not odd
    return odd


def _outline(rs, tls):
    """sector outline in the local frame: outer arc nodes, side nodes, inner arc nodes (or the pole)"""
    at = lambda r, t: (r * math.cos(t * DEG), r * math.sin(t * DEG))  # noqa: E731
    out = [at(rs[-1], t) for t in tls] + [at(r, tls[-1]) for r in rs[-2:0:-1]]
    out += [(0.0, 0.0)] if rs[0] == 0.0 else [at(rs[0], t) for t in reversed(tls)]
    return out + [at(r, tls[0]) for r in rs[1:-1]]


def path_sector_solid(m, rs, tls, c_deg, zbot_fn):
    """Closed solid of a sector with path: constrained Delaunay mesh whose edges ARE the bench edges, wall crests and
    cross-sections of the centre line; the regular grid is used only outside the wall strips."""
    ca, sa = math.cos(c_deg * DEG), math.sin(c_deg * DEG)
    loc = lambda p: (p[0] * ca + p[1] * sa, -p[0] * sa + p[1] * ca)  # noqa: E731
    outline = _outline(rs, tls)
    pts, zs, edges = list(outline), {}, [(i, (i + 1) % len(outline)) for i in range(len(outline))]
    for r in rs[1:-1]:
        for t in tls[1:-1]:
            x, y = r * math.cos(t * DEG), r * math.sin(t * DEG)
            if path_near(x * ca - y * sa, x * sa + y * ca)[0] > HB + F.STRIP + 1.0:
                pts.append((x, y))
    main, cap = path_rows()
    for rows, first in ((main, 0), (cap, 1)):
        prev = None
        for k, row in enumerate(rows):
            cur = []
            for i, p in enumerate(row):
                if first and (k in (0, len(rows) - 1)) or first and i == 0:
                    # shared with the last main row
                    j = 3 if i == 0 else (3 - i if k == 0 else 3 + i)
                    cur.append(last[j])  # noqa: F821
                    continue
                zs[len(pts)] = p[2]
                cur.append(len(pts))
                pts.append(loc(p))
            edges += list(zip(cur, cur[1:]))
            if prev:
                edges += [(a, b) for a, b in zip(prev, cur) if a != b]
                edges += [(a, b) for a, b in zip(prev, cur[1:]) if a != b]      # the same diagonals as strip_z and the proxies
            prev = cur
        last = prev  # noqa: F841
    vs, _e, fs, ov, _oe, _of = delaunay_2d_cdt([Vector(p) for p in pts], edges, [], 0, 1e-4, True)
    bm = bmesh.new()
    top, zz = {}, {}

    def vert(i):
        if i not in top:
            z = next((zs[o] for o in ov[i] if o in zs), None)
            x, y = vs[i]
            if z is None:
                z = strip_z(x * ca - y * sa, x * sa + y * ca)
            if z is None:
                z = surf(math.hypot(x, y), c_deg + math.degrees(math.atan2(y, x)))
            zz[i] = z
            top[i] = bm.verts.new((x, y, z))
        return top[i]
    keep = []
    for f in fs:
        x, y = sum(vs[i].x for i in f) / len(f), sum(vs[i].y for i in f) / len(f)
        if _in_poly(outline, x, y):
            a = sum(vs[i].x * vs[j].y - vs[j].x * vs[i].y for i, j in zip(f, f[1:] + f[:1]))
            keep.append(f if a > 0 else f[::-1])
    for f in keep:
        bm.faces.new([vert(i) for i in f])
    tris = [[Vector(top[i].co) for i in f] for f in keep]
    zbot = zbot_fn([list(zz.values())])
    nxt = {}
    seen = {(a, b) for f in keep for a, b in zip(f, f[1:] + f[:1])}
    for a, b in seen:
        if (b, a) not in seen:
            assert a not in nxt, "path sector: pinched outline"
            nxt[a] = b
    loop = [min(nxt)]
    while nxt[loop[-1]] != loop[0]:
        loop.append(nxt[loop[-1]])
    assert len(loop) == len(nxt), "path sector: outline is not one loop"
    bot = [bm.verts.new((vs[i].x, vs[i].y, zbot)) for i in loop]
    n = len(loop)
    for k in range(n):
        a, b = k, (k + 1) % n
        bm.faces.new([top[loop[b]], top[loop[a]], bot[a], bot[b]])
    ring = [(vs[i].x, vs[i].y) for i in loop]
    v2, _e, f2, o2, _oe, _of = delaunay_2d_cdt([Vector(p) for p in ring], [(k, (k + 1) % n) for k in range(n)], [], 0, 1e-6, True)
    assert len(v2) == n and all(len(o) == 1 for o in o2), "path sector: bottom outline changed"
    for f in f2:
        x, y = sum(v2[i].x for i in f) / len(f), sum(v2[i].y for i in f) / len(f)
        if _in_poly(ring, x, y):
            bm.faces.new([bot[o2[i][0]] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    m.part().add_bm(bm, _colfn(m.rng, c_deg, True))
    X = [[r * math.cos(t * DEG) for t in tls] for r in rs]
    Y = [[r * math.sin(t * DEG) for t in tls] for r in rs]
    Z = [[surf(r, c_deg + t) for t in tls] for r in rs]
    return X, Y, Z, zbot, tris


def _clip(points, planes):
    """vertices of the convex hull of `points` cut by the half spaces (co, outward normal); [] if nothing is left"""
    if all((p - co).dot(no) <= 1e-6 for co, no in planes for p in points):
        return points
    bm = bmesh.new()
    bmesh.ops.convex_hull(bm, input=[bm.verts.new(p) for p in points])
    for co, no in planes:
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=co, plane_no=no, clear_outer=True)
        if not bm.verts:
            break
        ps = [v.co.copy() for v in bm.verts]
        bm.clear()
        if len(ps) < 4:
            break
        bmesh.ops.convex_hull(bm, input=[bm.verts.new(p) for p in ps])
    out = [v.co.copy() for v in bm.verts if v.link_faces]
    bm.free()
    return out


def path_proxies(m, rs, tls, c_deg, zbot):
    """Explicit collision of the path in one sector: one ramp prism per centre line segment, wall strips on both sides and the
    landing slab, all clipped to the sector (sides and outer edge exactly, the concave inner edge by the local chord)."""
    ca, sa = math.cos(c_deg * DEG), math.sin(c_deg * DEG)
    loc = lambda p: Vector((p[0] * ca + p[1] * sa, -p[0] * sa + p[1] * ca, p[2]))  # noqa: E731
    count = {}
    half = tls[-1]
    sides = [(Vector(), Vector((-math.sin(half * DEG), s * math.cos(half * DEG), 0.0))) for s in (1, -1)]
    outer = []
    for a, b in zip(tls, tls[1:]):
        mid = (a + b) / 2 * DEG
        outer.append((Vector((rs[-1] * math.cos(a * DEG), rs[-1] * math.sin(a * DEG), 0.0)), Vector((math.cos(mid), math.sin(mid), 0.0))))

    def emit(name, top):
        top = [loc(p) for p in top]
        pts = _clip(top + [Vector((p.x, p.y, zbot)) for p in top], sides + outer)
        if pts and rs[0] > 0.0:
            an = [math.degrees(math.atan2(p.y, p.x)) for p in pts]
            a, b = (math.floor(min(an) / STEP_DEG) * STEP_DEG * DEG, math.ceil(max(an) / STEP_DEG) * STEP_DEG * DEG)
            mid = (a + b) / 2
            if b - a < 1.5:
                pts = _clip(pts, [(Vector((rs[0] * math.cos(a), rs[0] * math.sin(a), 0.0)), Vector((-math.cos(mid), -math.sin(mid), 0.0)))])
        if len(pts) < 5 or min(max(p[i] for p in pts) - min(p[i] for p in pts) for i in (0, 1)) < 0.05:
            return
        count[name] = count.get(name, 0) + 1
        m.hull(f"{name}-{count[name]}", pts)

    def over(a, b):
        """how far the hull of the strip between the rows a and b rises above its two-triangle quads"""
        top = [Vector(p) for p in (*a, *b)]
        top += [(Vector(p) + Vector(q)) / 2 for p, q in zip(a, b[1:])]
        return _max_gap(top, [Vector((p.x, p.y, zbot)) for p in top])

    def strip(name, a, b, tol):
        """one hull if the strip is convex within tol, else per quad, else per triangle"""
        if over(a, b) <= tol:
            emit(name, [*a, *b])
        elif len(a) > 2:
            strip(name, a[:2], b[:2], tol)
            strip(name, a[1:], b[1:], tol)
        else:
            emit(name, [a[0], a[1], b[1]])
            emit(name, [a[0], b[1], b[0]])
    main, cap = path_rows()
    for a, b in zip(main, main[1:]):
        if min(math.hypot(p[0], p[1]) for p in a + b) > rs[-1] + 1 or max(math.hypot(p[0], p[1]) for p in a + b) < rs[0] - 1:
            continue
        strip("path-ramp", a[2:5], b[2:5], 0.2)
        strip("path-wall", a[:3], b[:3], 0.4)
        strip("path-wall", a[4:], b[4:], 0.4)
    emit("path-landing", [r[1] for r in cap])
    for a, b in zip(cap, cap[1:]):
        strip("path-wall", a[1:], b[1:], 0.4)


def path_deviation(m, tris, c_deg, rs, tls):
    """asserted: largest |visual - collision| height on the bench and the wall strips (four samples per visual triangle; a 0.15
    stud rim at the module seams is left out, slivers that thin get no proxy of their own)"""
    ca, sa = math.cos(c_deg * DEG), math.sin(c_deg * DEG)
    V, T = [], []
    for n, pts, _k in m.proxies:
        if n.startswith("lava-"):
            continue
        bm = bmesh.new()
        bmesh.ops.convex_hull(bm, input=[bm.verts.new(p) for p in pts])
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.verts.index_update()
        b0 = len(V)
        V += [v.co.copy() for v in bm.verts]
        T += [tuple(b0 + v.index for v in f.verts) for f in bm.faces]
        bm.free()
    bv = BVHTree.FromPolygons(V, T)
    dev = {"bench": 0.0, "wall": 0.0}
    for a, b, c in tris:
        for w in ((1 / 3, 1 / 3, 1 / 3), (0.6, 0.2, 0.2), (0.2, 0.6, 0.2), (0.2, 0.2, 0.6)):
            p = a * w[0] + b * w[1] + c * w[2]
            d = path_near(p.x * ca - p.y * sa, p.x * sa + p.y * ca)[0]
            r, side = math.hypot(p.x, p.y), math.hypot(p.x, p.y) * (tls[-1] * DEG - abs(math.atan2(p.y, p.x)))
            if d >= HB + F.STRIP or side < 0.15 or not rs[0] + 0.15 < r < rs[-1] - 0.2:
                continue
            h = bv.ray_cast(Vector((p.x, p.y, p.z + 30.0)), Vector((0, 0, -1)), 200.0)
            key = "bench" if d < HB - 0.05 else "wall"
            e = 99.0 if h[0] is None else abs(h[0].z - p.z)
            dev[key] = max(dev[key], e)
    m.path_dev = {k: round(v, 2) for k, v in dev.items()}
    print("PATHDEV", m.id, m.key, m.path_dev, "proxies", len(m.proxies))
    assert dev["bench"] <= BENCH_DEV and dev["wall"] <= WALL_DEV, (m.id, m.key, m.path_dev)


def path_module(m, prefix, rs, tls, c_deg, zbot_fn):
    F.path_stats()                             # asserts the layout before any mesh is built
    X, Y, Z, zbot, tris = path_sector_solid(m, rs, tls, c_deg, zbot_fn)
    patch_hulls(m, prefix, X, Y, Z, zbot, c_deg, True)
    path_proxies(m, rs, tls, c_deg, zbot)
    path_deviation(m, tris, c_deg, rs, tls)
    return X, Y, Z, zbot


def zbot_default(ring_a):
    def f(Z):
        if ring_a:
            return 0.0
        return float(math.floor(min(min(r) for r in Z) - 4.0))
    return f


def ctrl_at(thc, r, off, wid, dz=0.3):
    """control point on the groove bed: river centre line plus lateral offset `off` studs; local frame, river at +x."""
    phi = (ell(r) + off) / r
    x, y = r * math.cos(phi), r * math.sin(phi)
    th = thc + math.degrees(phi)
    z = surf(r, th, path=False) + dz
    e = 0.8
    zx = (surf(math.hypot(x + e, y), th + math.degrees(math.atan2(y, x + e) - phi), path=False) - surf(math.hypot(x - e, y), th + math.degrees(math.atan2(y, x - e) - phi), path=False)) / (2 * e)
    zy = (surf(math.hypot(x, y + e), th + math.degrees(math.atan2(y + e, x) - phi), path=False) - surf(math.hypot(x, y - e), th + math.degrees(math.atan2(y - e, x) - phi), path=False)) / (2 * e)
    up = Vector((-zx, -zy, 1.0)).normalized()
    return (x, y, z, wid), (up.x, up.y, up.z)


def river_streams(ri, ro):
    """(list of (r, offset, width fn tag)) per stream between ri and ro: trunk pieces and braid children"""
    cuts = sorted({ri, ro} | {v for lo, hi, _a in BRAIDS for v in (lo, hi) if ri < v < ro})
    streams = []
    for a, b in zip(cuts, cuts[1:]):
        mid = (a + b) / 2
        br = next(((lo, hi, amp) for lo, hi, amp in BRAIDS if lo <= mid <= hi), None)
        n = max(2, round((b - a) / 3.6))
        rs = [a + (b - a) * k / n for k in range(n + 1)]
        if br is None:
            streams.append([(r, 0.0, 1.0) for r in rs])
        else:
            for sg in (-1, 1):
                streams.append([(r, sg * F.ds_braid(r, br[0], br[1], br[2]), 0.55) for r in rs])
    return streams


def river_flows(m, LV, thc, ri, ro, hazard=True):
    n_h = 0
    for st in river_streams(ri, ro):
        ctrl, ups = [], []
        for r, off, wf in st:
            c, u = ctrl_at(thc, r, off, hw(r) * wf)
            ctrl.append(c)
            ups.append(u)
        LV.flow(ctrl, ups=ups, spacing=2.6, core=True, fade=3.0, h=(1.1, 1.45, 1.8))
        if hazard:
            for k in range(0, len(ctrl) - 1, 2):
                seg = ctrl[k:k + 3]
                if len(seg) < 2:
                    continue
                pts = []
                for a, b in zip(seg, seg[1:]):
                    tx, ty = b[0] - a[0], b[1] - a[1]
                    L = math.hypot(tx, ty) or 1.0
                    ex, ey = -ty / L, tx / L
                    for (x, y, z, w) in (a, b):
                        for sg in (-1, 1):
                            pts.append((x + ex * w * 0.9 * sg, y + ey * w * 0.9 * sg, z - 0.6))
                            pts.append((x + ex * w * 0.9 * sg, y + ey * w * 0.9 * sg, z + 2.4))
                n_h += 1
                m.hull(f"lava-river-{n_h}", pts)
    return n_h


def crust_on(m, LV, thc, ri, ro, rng, n=3):
    for k in range(n):
        r = ri + (ro - ri) * (k + 0.5) / n + rng.uniform(-2, 2)
        c, _u = ctrl_at(thc, r, rng.uniform(-1.0, 1.0), hw(r))
        LV.plate(c[0], c[1], c[2] + 1.15, rng.uniform(2.4, 3.4), rng.uniform(2.0, 2.8), rot=rng.uniform(0, 360))


def boulders(m, rs, tls, X, Y, Z, c_deg, path, n, rng):
    nr, nt = len(rs) - 1, len(tls) - 1
    for _ in range(n):
        i, j = rng.randint(1, nr - 1), rng.randint(2, nt - 2)
        r, th = rs[i], c_deg + tls[j]
        x, y = r * math.cos(th * DEG), r * math.sin(th * DEG)
        if path_near(x, y)[0] < HB + 13.0:
            continue
        lat, _rv = river_lat(r, th)
        if lat is not None and abs(lat) < carve_hw(r) + 10.0:
            continue
        s = rng.uniform(3.2, 5.2)
        RR.R(m.part(), rng, (s * 1.3, s, s * 0.8), (X[i][j], Y[i][j], Z[i][j] - 0.9), (0, 0, rng.uniform(0, 360)), pal=RR.BASALT, jag=0.14, cuts=3, bevel=0.3)


# ------------------------------------------------------------------ module builders
def build_sector_module(m, ring, c, w, kind, path):
    m.nofit = True
    rs, tls = grid_axes(ring["ri"], ring["ro"], c, w)
    if path:
        X, Y, Z, zbot = path_module(m, "flank", rs, tls, c, zbot_default(ring["name"] == "A"))
    else:
        X, Y, Z, zbot = sector_solid(m, rs, tls, c, False, zbot_default(ring["name"] == "A"))
        patch_hulls(m, "flank", X, Y, Z, zbot, c, False)
    rng = m.rng
    if kind == "river":
        LV = RR.Lava(m)
        river_flows(m, LV, c, ring["ri"], ring["ro"])
        crust_on(m, LV, c, ring["ri"], ring["ro"], rng, 3 if ring["name"] in "AB" else 2)
    boulders(m, rs, tls, X, Y, Z, c, path, 3 if ring["name"] in "AB" else 2, rng)
    m.placement_info = dict(ring=ring["name"], centreDeg=c, widthDeg=w, radiusStuds=[ring["ri"], ring["ro"]])


def lake_layers(m, LV, c_deg, rr, z0, z1):
    """one sector of the crater lake: three nested fans (edge, body, core), identical heights at the seams"""
    for part, pal, f, dz in ((LV.edge, RR.LAVA_EDGE, 1.0, 0.0), (LV.body, RR.LAVA_BODY, 0.84, 0.35), (LV.core, RR.LAVA_CORE, 0.56, 0.7)):
        pts = []
        for k in range(0, 13):
            a = math.radians(-45.0 + 7.5 * k)
            pts.append(Vector((rr * f * math.cos(a), rr * f * math.sin(a), z0)))
            pts.append(Vector((0.93 * rr * f * math.cos(a), 0.93 * rr * f * math.sin(a), z1 + dz - 0.25 * (1 - f))))
        pts.append(Vector((0, 0, z0)))
        pts.append(Vector((0, 0, z1 + dz + 0.5)))
        part.add_bm(RR.hull_bm(pts), LV.cf(pal))


def build_crater_module(m, c):
    m.nofit = True
    rs, tls = grid_axes(0.0, 34.0, c, 90.0, step_r=3.0)
    zfn = lambda Zg: float(math.floor(min(min(r) for r in Zg) - 3.0))  # noqa: E731
    if touches_path(dict(ri=0.0, ro=34.0), dict(c=c, w=90.0)):
        X, Y, Z, zbot = path_module(m, "rim", rs, tls, c, zfn)
    else:
        X, Y, Z, zbot = sector_solid(m, rs, tls, c, False, zfn)
        patch_hulls(m, "rim", X, Y, Z, zbot, c, False)
    rng = m.rng
    LV = RR.Lava(m)
    lake_layers(m, LV, c, 24.0, LAKE_Z0 + 0.6, LAKE_Z1)
    m.hull("lava-lake", [(24.0 * 0.95 * math.cos(math.radians(-45 + 7.5 * k)), 24.0 * 0.95 * math.sin(math.radians(-45 + 7.5 * k)), z)
                         for k in range(13) for z in (LAKE_Z0 + 0.5, LAKE_Z1 + 1.8)] + [(0, 0, LAKE_Z0 + 0.5), (0, 0, LAKE_Z1 + 1.8)])
    for rv in F.RIVERS:
        d = F.angdiff(rv, c)
        if abs(d) < 45.0:
            ctrl, ups = [], []
            a = math.radians(rv - c)
            for r in (21.0, 24.0, 27.0, 30.0, 32.5, 34.0):
                wid = hw(r) if r >= 30 else 3.6 + 0.5 * (30 - r) / 9.0
                cc, uu = ctrl_at(rv, r, 0.0, wid, dz=0.25)
                x, y = cc[0] * math.cos(a) - cc[1] * math.sin(a), cc[0] * math.sin(a) + cc[1] * math.cos(a)
                ux, uy = uu[0] * math.cos(a) - uu[1] * math.sin(a), uu[0] * math.sin(a) + uu[1] * math.cos(a)
                ctrl.append((x, y, cc[2], wid))
                ups.append((ux, uy, uu[2]))
            LV.flow(ctrl, ups=ups, spacing=2.4, fade=3.0, h=(1.1, 1.45, 1.8))
            pts = []
            for (x, y, z, w_) in ctrl:
                a = math.radians(rv - c)
                ex, ey = -math.sin(a), math.cos(a)
                for sg in (-1, 1):
                    pts += [(x + ex * w_ * 0.9 * sg, y + ey * w_ * 0.9 * sg, z - 0.6), (x + ex * w_ * 0.9 * sg, y + ey * w_ * 0.9 * sg, z + 2.4)]
            m.hull("lava-overflow", pts)
    for ang, rad, hgt, rr in ((0.0, 7.0, 24, 3.4), (-24.0, 13.0, 15, 2.6), (22.0, 15.0, 12, 2.4)):
        a = math.radians(ang)
        x, y = rad * math.cos(a), rad * math.sin(a)
        for part, pal, f, hf in ((LV.edge, RR.LAVA_EDGE, 1.0, 1.0), (LV.body, RR.LAVA_BODY, 0.72, 0.9), (LV.core, RR.LAVA_CORE, 0.42, 0.78)):
            q = rr * f
            base = LAKE_Z1 + 0.4
            pts = [Vector((x + q * math.cos(k * math.tau / 5), y + q * math.sin(k * math.tau / 5), base)) for k in range(5)]
            pts += [Vector((x + 0.5 * q * math.cos(k * math.tau / 5 + 0.5), y + 0.5 * q * math.sin(k * math.tau / 5 + 0.5), base + hgt * hf * 0.65)) for k in range(5)]
            pts.append(Vector((x + rng.uniform(-0.5, 0.5), y + rng.uniform(-0.5, 0.5), base + hgt * hf)))
            part.add_bm(RR.hull_bm(pts), LV.cf(pal))
    for ang, rad in ((-30.0, 17.0), (35.0, 10.0), (4.0, 19.0)):
        a = math.radians(ang)
        LV.plate(rad * math.cos(a), rad * math.sin(a), LAKE_Z1 + 0.9, 2.6, 2.2)
    m.placement_info = dict(ring="crater", centreDeg=c, widthDeg=90.0, radiusStuds=[0.0, 34.0])


def build_foot_lake(m):
    m.nofit = True
    rng = m.rng
    LV = RR.Lava(m)
    R, P = RR.R, m.part()
    R(P, rng, (30.0, 46.0, 1.0), (159.0, 0.0, 0.0), pal=RR.BASALT, jag=0.01, cuts=0, bevel=0.3, bulge=0.0)
    c0, u0 = ctrl_at(0.0, 144.0, 0.0, hw(144.0), dz=0.3)
    zl = 1.0
    LV.flow([c0, (c0[0] + 4.0, c0[1] + 0.4, zl + 0.3, hw(144.0) + 0.6), (c0[0] + 8.0, c0[1] + 0.8, zl + 0.2, hw(144.0) + 1.4)],
            ups=[u0, (0, 0, 1), (0, 0, 1)], spacing=2.6, fade=3.0)
    cy = c0[1]
    LV.pool((158.0, cy, zl), 12.5, 16.0, h=(0.9, 1.3, 1.7), imp=(1.5, 0.0))
    LV.pool((166.0, cy - 14.0, zl), 4.2, 3.4, h=(0.8, 1.1, 1.4))
    LV.pool((165.0, cy + 15.0, zl), 4.6, 3.6, h=(0.8, 1.1, 1.4))
    LV.splash((148.0, cy, zl + 0.2), 5.0, 6)
    for x, y, sx, sy in ((153.0, cy - 4.0, 3.2, 2.6), (160.0, cy + 5.0, 3.6, 3.0), (163.0, cy - 6.0, 2.6, 2.2)):
        LV.plate(x, y, zl + 1.2, sx, sy)
    m.box("foot-floor", (144.0, -23.0, 0.0), (174.0, 23.0, 1.0))
    m.hull("lava-foot-lake", [(158.0 + 12.0 * math.cos(k * math.tau / 12), cy + 15.0 * math.sin(k * math.tau / 12), z) for k in range(12) for z in (zl - 0.2, zl + 2.6)])
    m.hull("lava-foot-inflow", [(143.5, cy - 8.0, zl - 0.2), (150.0, cy - 8.8, zl - 0.2), (143.5, cy + 8.0, zl - 0.2), (150.0, cy + 8.8, zl - 0.2),
                                (143.5, cy - 8.0, zl + 2.6), (150.0, cy - 8.8, zl + 2.6), (143.5, cy + 8.0, zl + 2.6), (150.0, cy + 8.8, zl + 2.6)])
    m.placement_info = dict(ring="foot", centreDeg=90.0, widthDeg=0.0, radiusStuds=[143.0, 177.0])


# ------------------------------------------------------------------ registration
def entries(rr):
    """Module table entries (id, key, name, nominal, summary, category, tags, fn) appended to robelior_rock.MODULES."""
    global RR
    RR = rr
    INSTANCES.clear()
    out = []
    nid = [FIRST_ID]

    def add(key, name, summary, tags, fn):
        late = LATE_IDS.get(key)
        out.append((f"ENV-{late or nid[0]}", key, name, (64, 64, 64), summary, "terrain", ["volcano", "cone", "sector"] + tags, fn))
        nid[0] += 0 if late else 1

    for ring in RINGS:
        secs = ring_sectors(ring)
        nm = ring["name"]
        made = set()
        for sec in secs:
            c, w, kind = sec["c"], sec["w"], sec["kind"]
            path = touches_path(ring, sec)
            if kind == "river":
                key = f"cone_{nm.lower()}_river" + (f"_path_{int(c) % 360}" if path else "")
            elif path:
                key = f"cone_{nm.lower()}_path_{int(c) % 360}"
            else:
                key = f"cone_{nm.lower()}_plain_{sec['j']}"
            INSTANCES.append((key, c % 360.0))
            if key in made:
                continue
            made.add(key)
            what = ("lava river sector with the fixed river ports at both ring seams" if kind == "river" else "plain ridged basalt sector")
            if path:
                what += ("; the edge of the path bench and its walls reaches into this sector" if kind == "river" else "; with a benched switchback path (cut and retaining walls)")
            lab = "river" if kind == "river" else ("path" if path else "plain")
            add(key, f"Robelior cone ring {nm} {lab} {int(c) % 360}" if (path or kind != "river") else f"Robelior cone ring {nm} river",
                f"Volcano cone ring {nm} (r {ring['ri']:.0f}..{ring['ro']:.0f}, {w}-degree sector centred {c % 360:.0f}): {what}",
                [f"ring-{nm}", lab],
                (lambda ring=ring, c=c, w=w, kind=kind, path=path: (lambda m: build_sector_module(m, ring, c, w, kind, path)))())
    for c in CRATER_C:
        add(f"cone_crater_{int(c)}", f"Robelior cone crater sector {int(c)}",
            f"Crater quarter (90 degrees centred {int(c)}): rim, inner wall and bright erupting lava lake; overflow notches at the river angles, rim landing of the path in the sector at 270",
            ["crater", "lava"], (lambda c=c: (lambda m: build_crater_module(m, c)))())
        INSTANCES.append((f"cone_crater_{int(c)}", c))
    add("cone_foot_lake", "Robelior cone foot lake", "Lava foot lake where a cone river ends (reused at 90, 210 and 330 degrees)", ["lake", "lava"], build_foot_lake)
    for rv in F.RIVERS:
        INSTANCES.append(("cone_foot_lake", rv))
    out.sort(key=lambda e: e[0])
    assert nid[0] == 661 and len(out) == 38, "cone module set changed: check LATE_IDS"
    return out
