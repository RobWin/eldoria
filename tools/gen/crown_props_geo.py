"""Shape helpers of the Crown props (env-crown-prop-*). Blender-embedded Python only.

Chunky toy look: every solid is a box with ALL twelve edges chamfered (`bb`), curved parts are revolved with explicit outward normals (`rev`).
Faces are unwelded (one vertex set per face) like the Crown townhouse kit, so edges are flat shaded and the chamfers read as bevels.
crown_kit_geo (CP, helpers) is imported read-only.
"""
from __future__ import annotations

import math
import sys
from contextlib import nullcontext
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_props_pal  # noqa: E402,F401  (registers the palette)
from crown_kit_geo import CP, WHITE, Tr, V, X, Y, Z, Rz  # noqa: E402,F401
from mathutils import Matrix  # noqa: E402


def Rx(deg):
    return Matrix.Rotation(math.radians(deg), 4, "X")


def Ry(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Y")


def Sc(x, y, z):
    return Matrix.Diagonal((x, y, z, 1.0))


def jit(rng, lo=0.94, hi=1.06):
    k = rng.uniform(lo, hi)
    return (k, k * 0.995, k * 0.985)


def bb(p, x0, x1, y0, y1, z0, z1, cell, c=0.2, tint=WHITE, skip=(), top=None):
    """Box x0..x1, y0..y1, z0..z1 with every edge and corner chamfered by c (26 faces, 44 triangles). `skip`: "+x", "-y", ... leaves a
    big face out; `top`: other cell for the +z face."""
    c = max(0.01, min(c, (x1 - x0) * 0.45, (y1 - y0) * 0.45, (z1 - z0) * 0.45))
    ax = ((x0, x0 + c, x1 - c, x1), (y0, y0 + c, y1 - c, y1), (z0, z0 + c, z1 - c, z1))

    def pt(i):
        return V((ax[0][i[0]], ax[1][i[1]], ax[2][i[2]]))

    def outer(s):
        return 0 if s < 0 else 3

    def inner(s):
        return 1 if s < 0 else 2
    for sx in (-1, 0, 1):
        for sy in (-1, 0, 1):
            for sz in (-1, 0, 1):
                s = (sx, sy, sz)
                nz = [k for k in range(3) if s[k]]
                if not nz:
                    continue
                cell_ = cell
                if len(nz) == 1:
                    k = nz[0]
                    if ("+" if s[k] > 0 else "-") + "xyz"[k] in skip:
                        continue
                    if k == 2 and s[k] > 0 and top:
                        cell_ = top
                    f = [j for j in range(3) if j != k]
                    quad = []
                    for u, v in ((1, 1), (2, 1), (2, 2), (1, 2)):
                        i = [0, 0, 0]
                        i[k], i[f[0]], i[f[1]] = outer(s[k]), u, v
                        quad.append(pt(i))
                elif len(nz) == 2:
                    f = [j for j in range(3) if not s[j]][0]
                    a, b = nz
                    quad = []
                    for fv, ia, ib in ((1, outer(s[a]), inner(s[b])), (1, inner(s[a]), outer(s[b])), (2, inner(s[a]), outer(s[b])), (2, outer(s[a]), inner(s[b]))):
                        i = [0, 0, 0]
                        i[f], i[a], i[b] = fv, ia, ib
                        quad.append(pt(i))
                else:
                    quad = []
                    for t in range(3):
                        i = [inner(s[k]) for k in range(3)]
                        i[t] = outer(s[t])
                        quad.append(pt(i))
                p.poly(quad, cell_, V(s), tint)


def rev(p, prof, sides, cell, tint=WHITE, closed=False, start=0.0, m=None, tints=None, sy=1.0):
    """Revolve a profile [(r, z), ...] about z with explicit outward normals: the solid lies to the LEFT of the travel direction
    (outer wall bottom to top, top face from the rim inwards, bottom face from the axis outwards). r = 0 gives triangles at a pole.
    `tints`: one tint per sector (cycled), `sy`: stretch in y (ellipse)."""
    pts = list(prof) + ([prof[0]] if closed else [])
    with (p.at(m) if m is not None else nullcontext()):
        for k in range(sides):
            a0 = math.radians(start + 360.0 * k / sides)
            a1 = math.radians(start + 360.0 * (k + 1) / sides)
            am = (a0 + a1) / 2
            tt = tints[k % len(tints)] if tints else tint
            for (r0, z0), (r1, z1) in zip(pts, pts[1:]):
                dr, dz = r1 - r0, z1 - z0
                if (abs(dr) < 1e-9 and abs(dz) < 1e-9) or (r0 < 1e-6 and r1 < 1e-6):
                    continue

                def P(r, a, z):
                    return V((r * math.cos(a), r * math.sin(a) * sy, z))
                if r0 < 1e-6:
                    q = [P(0, a0, z0), P(r1, a0, z1), P(r1, a1, z1)]
                elif r1 < 1e-6:
                    q = [P(r0, a0, z0), P(r0, a1, z0), P(0, a0, z1)]
                else:
                    q = [P(r0, a0, z0), P(r0, a1, z0), P(r1, a1, z1), P(r1, a0, z1)]
                p.poly(q, cell, V((dz * math.cos(am), dz * math.sin(am) * (1.0 / sy if sy else 1), -dr)), tt)


def blob(p, cx, cy, cz, rx, ry, rz, cell, sides=10, rings=6, tint=WHITE, m=None):
    """Smooth ellipsoid (shared vertices via the lathe of P) centred at (cx, cy, cz)."""
    prof = [(math.sin(math.pi * i / rings), -math.cos(math.pi * i / rings)) for i in range(rings + 1)]
    mm = Tr(cx, cy, cz) @ Sc(rx, ry, rz)
    p.lathe(prof, sides, cell, tint, (m @ mm) if m is not None else mm)


def course(p, x0, x1, y0, y1, z0, z1, rng, lo, hi, cells=("cp stone", "cp stone light"), c=0.16, gap=0.04, top=None, light_every=0.3):
    """Row of chunky chamfered stone blocks along x with random lengths lo..hi (the last block takes what is left)."""
    x = x0
    while x < x1 - 0.2:
        ln = min(rng.uniform(lo, hi), x1 - x)
        if x1 - (x + ln) < lo * 0.55:
            ln = x1 - x
        a, b = x + gap, x + ln - gap
        k = rng.uniform(0.93, 1.06)
        cell = cells[1] if rng.random() < light_every else cells[0]
        bb(p, a, b, y0, y1, z0, z1, cell, c, (k, k, k * 0.99), top=top)
        x += ln


def cloth(p, fz, xs, ys, h, cellf, tint=WHITE):
    """Draped cloth sheet of thickness 2h: centre height fz(x, y) over the grid xs x ys, `cellf(i)` colours the x cell i. Top, bottom and the four edges."""
    def P(x, y, dz):
        return V((x, y, fz(x, y) + dz))
    for i in range(len(xs) - 1):
        for j in range(len(ys) - 1):
            a, b, c_, d = (xs[i], ys[j]), (xs[i + 1], ys[j]), (xs[i + 1], ys[j + 1]), (xs[i], ys[j + 1])
            cell = cellf(i)
            p.poly([P(*q, h) for q in (a, b, c_, d)], cell, V((0, 0, 1)), tint)
            p.poly([P(*q, -h) for q in (a, b, c_, d)], cell, V((0, 0, -1)), (0.82, 0.82, 0.86))
    for j in range(len(ys) - 1):
        for x, s in ((xs[0], -1), (xs[-1], 1)):
            p.poly([P(x, ys[j], h), P(x, ys[j + 1], h), P(x, ys[j + 1], -h), P(x, ys[j], -h)], cellf(0 if s < 0 else len(xs) - 2), V((s, 0, 0)), tint)
    for i in range(len(xs) - 1):
        for y, s in ((ys[0], -1), (ys[-1], 1)):
            p.poly([P(xs[i], y, h), P(xs[i + 1], y, h), P(xs[i + 1], y, -h), P(xs[i], y, -h)], cellf(i), V((0, s, 0)), tint)


def loft(p, rings, cell, tint=WHITE, caps=True):
    """Closed solid through a list of point rings (equal length, each star-shaped around its middle), outward normals explicit, both ends capped.
    `cell` may be a list with one cell per band."""
    rings = [[V(q) for q in r] for r in rings]
    mid = [sum(r, V((0, 0, 0))) / len(r) for r in rings]
    n = len(rings[0])
    for i in range(len(rings) - 1):
        a, b, m = rings[i], rings[i + 1], (mid[i] + mid[i + 1]) / 2
        for k in range(n):
            j = (k + 1) % n
            q = [a[k], a[j], b[j], b[k]]
            p.poly(q, cell[i] if isinstance(cell, (list, tuple)) else cell, sum(q, V((0, 0, 0))) / 4 - m, tint)
    if caps:
        first, last = (cell[0], cell[-1]) if isinstance(cell, (list, tuple)) else (cell, cell)
        p.poly(rings[0], first, mid[0] - mid[1], tint)
        p.poly(rings[-1], last, mid[-1] - mid[-2], tint)


def rect_ring(x0, x1, hy, z, c):
    """Horizontal rectangle x0..x1, -hy..hy at height z with the corners cut by c (8 points), for `loft`."""
    return [(x0 + c, -hy, z), (x1 - c, -hy, z), (x1, -hy + c, z), (x1, hy - c, z), (x1 - c, hy, z), (x0 + c, hy, z), (x0, hy - c, z), (x0, -hy + c, z)]


def round_path(pts, radii, steps=6, closed=False):
    """2D polyline whose corners are true arcs of the given radii (keep them larger than the bar radius, or a `tube` along it overlaps itself); open paths keep their ends."""
    out, n = [], len(pts)
    for i, (q, r) in enumerate(zip(pts, radii)):
        if not closed and i in (0, n - 1):
            out.append(q)
            continue
        dirs = []
        for o in (pts[i - 1], pts[(i + 1) % n]):
            d = math.hypot(o[0] - q[0], o[1] - q[1])
            dirs.append(((o[0] - q[0]) / d, (o[1] - q[1]) / d))
        half = math.acos(dirs[0][0] * dirs[1][0] + dirs[0][1] * dirs[1][1]) / 2
        bis = (dirs[0][0] + dirs[1][0], dirs[0][1] + dirs[1][1])
        k = r / math.sin(half) / math.hypot(*bis)
        c = (q[0] + bis[0] * k, q[1] + bis[1] * k)
        a0, a1 = (math.atan2(q[1] + e[1] * r / math.tan(half) - c[1], q[0] + e[0] * r / math.tan(half) - c[0]) for e in dirs)
        turn = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        out += [(c[0] + r * math.cos(a0 + turn * s / steps), c[1] + r * math.sin(a0 + turn * s / steps)) for s in range(steps + 1)]
    return out


def tube(p, path, r, cell, sides=8, closed=False, tint=WHITE):
    """Round bar of radius r along a path [(x, z), ...] in the plane y = 0; an open bar gets rounded ends. No inner or coplanar faces."""
    n, rings = len(path), []

    def ring(c, t, rr):
        return [(c[0] - t[1] * rr * math.cos(a), rr * math.sin(a), c[1] + t[0] * rr * math.cos(a)) for a in (2 * math.pi * k / sides for k in range(sides))]
    for i, c in enumerate(path):
        a, b = (path[i - 1], path[(i + 1) % n]) if closed else (path[max(i - 1, 0)], path[min(i + 1, n - 1)])
        d = math.hypot(b[0] - a[0], b[1] - a[1])
        t = ((b[0] - a[0]) / d, (b[1] - a[1]) / d)
        dome = [(math.sin(f) * r, math.cos(f) * r) for f in (math.radians(75), math.radians(40))]
        if i == 0 and not closed:
            rings += [ring((c[0] - t[0] * o, c[1] - t[1] * o), t, rr) for o, rr in dome]
        rings.append(ring(c, t, r))
        if i == n - 1 and not closed:
            rings += [ring((c[0] + t[0] * o, c[1] + t[1] * o), t, rr) for o, rr in reversed(dome)]
    loft(p, rings + ([rings[0]] if closed else []), cell, tint, caps=not closed)
