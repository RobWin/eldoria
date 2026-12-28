"""Geometry helpers for the faceted low-poly race figures (lowpoly_*.py).

Everything is authored in studs, Blender axes: +X = the character's left, -Y = front, +Z up, feet at z = 0.
A `Geo` is a buffer of closed solids with one colour per face. Deterministic: no random module, only `rnd`.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

V = Vector


def rnd(*k):
    """Deterministic pseudo-random value in [0, 1) from numbers."""
    s = 0.0
    for i, a in enumerate(k):
        s += (float(a) + 1.37) * (12.9898 + 65.137 * i)
    s = math.sin(s) * 43758.5453
    return s - math.floor(s)


def hexc(h):
    """'#rrggbb' (sRGB) to a linear RGB tuple."""
    h = h.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return tuple(out)


def mul(c, k):
    return tuple(min(1.0, max(0.0, x * k)) for x in (hexc(c) if isinstance(c, str) else c))


def mix(a, b, t):
    a = hexc(a) if isinstance(a, str) else a
    b = hexc(b) if isinstance(b, str) else b
    return tuple(x + (y - x) * t for x, y in zip(a, b))


class Geo:
    def __init__(self):
        self.v, self.f, self.c = [], [], []

    def add(self, vs, fs, col):
        """Append one closed solid; its winding is flipped as a whole if the signed volume is negative."""
        vs = [V(p) for p in vs]
        vol = 0.0
        for f in fs:
            for k in range(1, len(f) - 1):
                vol += vs[f[0]].dot(vs[f[k]].cross(vs[f[k + 1]]))
        base = len(self.v)
        self.v += vs
        for i, f in enumerate(fs):
            f = [base + j for j in f]
            self.f.append(f[::-1] if vol < 0 else f)
            c = col(i) if callable(col) else col
            self.c.append(hexc(c) if isinstance(c, str) else tuple(c))
        return self

    def merge(self, o, m=None):
        b = len(self.v)
        flip = m is not None and m.to_3x3().determinant() < 0
        self.v += [(m @ p) if m is not None else p.copy() for p in o.v]
        self.f += [[b + j for j in (f[::-1] if flip else f)] for f in o.f]
        self.c += list(o.c)
        return self

    def mirrored(self):
        return Geo().merge(self, Matrix.Diagonal((-1, 1, 1, 1)))

    def tris(self):
        return sum(len(f) - 2 for f in self.f)

    def bvh(self):
        return BVHTree.FromPolygons(self.v, self.f)


# ---------------------------------------------------------------- solids
def loft(g, rings, col, diag="short"):
    """Skin consecutive rings (same count, or one-point tips); open ends are capped with a fan.
    col: colour or function(row, column) -> colour."""
    vs, idx = [], []
    for r in rings:
        idx.append(list(range(len(vs), len(vs) + len(r))))
        vs += [V(p) for p in r]
    fs, cs = [], []

    def put(f, i, j):
        fs.append(f)
        cs.append(col(i, j) if callable(col) else col)

    for i in range(len(rings) - 1):
        a, b = idx[i], idx[i + 1]
        if len(a) == 1 and len(b) == 1:
            continue
        n = max(len(a), len(b))
        for j in range(n):
            k = (j + 1) % n
            if len(a) == 1:
                put([a[0], b[k], b[j]], i, j)
            elif len(b) == 1:
                put([a[j], a[k], b[0]], i, j)
            else:
                p, q, r, s = a[j], a[k], b[k], b[j]
                d1, d2 = (vs[p] - vs[r]).length, (vs[q] - vs[s]).length
                one = d1 <= d2 + 1e-5 if diag == "short" else (i + j) % 2 == 0
                if one:
                    put([p, q, r], i, j)
                    put([p, r, s], i, j)
                else:
                    put([p, q, s], i, j)
                    put([q, r, s], i, j)
    for ring, i, rev in ((idx[0], 0, True), (idx[-1], len(rings) - 2, False)):
        if len(ring) > 1:
            c = sum((vs[j] for j in ring), V((0, 0, 0))) / len(ring)
            vs.append(c)
            m = len(vs) - 1
            for j in range(len(ring)):
                k = (j + 1) % len(ring)
                put([ring[k], ring[j], m] if rev else [ring[j], ring[k], m], i, j)
    return g.add(vs, fs, lambda i: cs[i])


def ring(c, rx, ry, n=8, phase=0.5, u=(1, 0, 0), w=(0, 1, 0), mult=None):
    c, u, w = V(c), V(u), V(w)
    out = []
    for i in range(n):
        a = 2 * math.pi * (i + phase) / n
        k = mult[i] if mult else 1.0
        out.append(c + u * (math.cos(a) * rx * k) + w * (math.sin(a) * ry * k))
    return out


def tube(g, pts, radii, col, n=6, up=(1, 0, 0), phase=0.5):
    """Tube along a path; a radius is a number, a pair (across, along) or 0 for a tip."""
    pts = [V(p) for p in pts]
    rings = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = V(up) - t * V(up).dot(t)
        if u.length < 1e-3:
            u = t.orthogonal()
        u.normalize()
        w = t.cross(u)
        r = radii[i]
        if r == 0:
            rings.append([p])
            continue
        a, b = r if isinstance(r, (tuple, list)) else (r, r)
        rings.append(ring(p, a, b, n, phase, u, w))
    return loft(g, rings, col)


def ball(g, c, r, col, n=8):
    rx, ry, rz = r if isinstance(r, (tuple, list)) else (r, r, r)
    c = V(c)
    rs = [[c - V((0, 0, rz))]]
    for e in (-48, -12, 25, 60):
        k, z = math.cos(math.radians(e)), math.sin(math.radians(e))
        rs.append(ring(c + V((0, 0, rz * z)), rx * k, ry * k, n, 0.5))
    rs.append([c + V((0, 0, rz))])
    return loft(g, rs, col)


def prism(g, poly, d, col, bevel=0.0, side=None):
    """Extrude polygon `poly` by vector d; with bevel the far face shrinks towards its centre."""
    poly = [V(p) for p in poly]
    d = V(d)
    c = sum(poly, V((0, 0, 0))) / len(poly)
    top = [p + d + (c - p) * bevel for p in poly]
    n = len(poly)
    fs = [list(range(n))[::-1], list(range(n, 2 * n))] + [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
    return g.add(poly + top, fs, (lambda i: col if i < 2 else (side or col)))


def box(g, c, size, col, m=None, taper=1.0):
    x, y, z = (s / 2 for s in size)
    vs = [V((a * x * (taper if e > 0 else 1), b * y * (taper if e > 0 else 1), e * z))
          for e in (-1, 1) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    if m is not None:
        vs = [m @ p for p in vs]
    vs = [p + V(c) for p in vs]
    return g.add(vs, [[3, 2, 1, 0], [4, 5, 6, 7]] + [[i, (i + 1) % 4, 4 + (i + 1) % 4, 4 + i] for i in range(4)], col)


def spike(g, p, d, r, col, n=5, tip=None, bend=None):
    """Cone from p along d; `bend` moves the tip and gives a horn-like curve."""
    p, d = V(p), V(d)
    t = d.normalized()
    u = t.orthogonal().normalized()
    w = t.cross(u)
    base = p - t * r * 0.4
    if bend is None:
        rings = [ring(base, r, r, n, 0, u, w), [p + d]]
        cf = (lambda i, j: col)
    else:
        b = V(bend)
        rings = [ring(base, r, r, n, 0, u, w)]
        for s in (0.35, 0.7):
            rings.append(ring(p + d * s + b * s * s, r * (1 - s * 0.75), r * (1 - s * 0.75), n, 0, u, w))
        rings.append([p + d + b])
        cf = (lambda i, j: (tip or col) if i >= 2 else col)
    return loft(g, rings, cf)


def stud(g, p, nrm, r, col, h=None, n=4):
    p, nrm = V(p), V(nrm).normalized()
    u = nrm.orthogonal().normalized()
    w = nrm.cross(u)
    return loft(g, [ring(p - nrm * r * 0.5, r, r, n, 0.5, u, w), ring(p + nrm * r * 0.25, r, r, n, 0.5, u, w),
                    [p + nrm * (h or r)]], col)


def torus(g, c, nrm, R, r, col, n=10, m=4):
    c, nrm = V(c), V(nrm).normalized()
    u = nrm.orthogonal().normalized()
    w = nrm.cross(u)
    vs, fs = [], []
    for i in range(n):
        a = 2 * math.pi * i / n
        d = u * math.cos(a) + w * math.sin(a)
        for j in range(m):
            b = 2 * math.pi * (j + 0.5) / m
            vs.append(c + d * (R + r * math.cos(b)) + nrm * r * math.sin(b))
    for i in range(n):
        for j in range(m):
            fs.append([i * m + j, ((i + 1) % n) * m + j, ((i + 1) % n) * m + (j + 1) % m, i * m + (j + 1) % m])
    return g.add(vs, fs, col)


def lock(g, pts, nrms, w, h, col, tip=0.0, start=0.55, twist=0.0, col2=None):
    """Hair lock or strand: ridged ribbon volume along pts with outward normals nrms."""
    pts = [V(p) for p in pts]
    rings, n = [], len(pts)
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        nn = V(nrms[i] if isinstance(nrms, list) else nrms)
        nn = (nn - t * nn.dot(t)).normalized()
        s = t.cross(nn)
        q = i / (n - 1)
        k = start + (1 - start) * min(1, q / 0.35) if q < 0.35 else 1 - (1 - tip) * ((q - 0.35) / 0.65) ** 1.6
        if k < 0.02:
            rings.append([p])
            continue
        a, b = w * k, h * (0.45 + 0.55 * k)
        r = twist
        rings.append([p - s * a - nn * b * 0.5, p + s * a - nn * b * 0.5, p + s * a * 0.98 + nn * b * 0.15,
                      p + s * a * (0.25 + r) + nn * b, p - s * a * (0.45 - r) + nn * b * 0.72,
                      p - s * a * 0.98 + nn * b * 0.05])
    c2 = col2 or mul(col, 0.8)
    pal = [mul(col, 0.65), c2, mul(col, 1.1), col, c2, mul(col, 0.65)]
    return loft(g, rings, lambda i, j: pal[j % 6])


def braid(g, pts, nrm, w, col, col2=None, beads=None):
    """Three-strand look: overlapping slanted lobes left and right along a path; tapers slightly."""
    pts = [V(p) for p in pts]
    seg = [0.0]
    for a, b in zip(pts, pts[1:]):
        seg.append(seg[-1] + (b - a).length)

    def at(s):
        s = min(max(s, 0), seg[-1])
        for i in range(len(pts) - 1):
            if s <= seg[i + 1] + 1e-9:
                k = (s - seg[i]) / max(1e-9, seg[i + 1] - seg[i])
                return pts[i].lerp(pts[i + 1], k), (pts[i + 1] - pts[i]).normalized()
        return pts[-1], (pts[-1] - pts[-2]).normalized()

    L = seg[-1]
    n = max(3, round(L / (w * 0.62)))
    for i in range(n):
        q = i / n
        p, t = at(L * (i + 0.5) / n)
        nn = (V(nrm) - t * V(nrm).dot(t)).normalized()
        s = t.cross(nn) * (1 if i % 2 else -1)
        ww = w * (1 - 0.3 * q)
        lo = ww * 0.95
        a = p + s * ww * 0.62 - t * lo * 0.55       # outer top
        b = p - s * ww * 0.35 + t * lo * 0.75        # inner bottom, crosses the middle
        d = (b - a).normalized()
        e = d.cross(nn).normalized()
        r = ww * 0.42
        mid = (a + b) / 2 + s * ww * 0.12
        cc = col if i % 2 else (col2 or mul(col, 0.86))
        loft(g, [[a], ring(a.lerp(mid, 0.45), r, r * 0.95, 6, 0, e, nn), ring(mid.lerp(b, 0.45), r * 0.95, r * 0.95, 6, 0, e, nn), [b]],
             lambda i, j, cc=cc: mul(cc, 1.1) if j in (0, 1, 2) else mul(cc, 0.8))
    p, t = at(L)
    if beads:
        nn = (V(nrm) - t * V(nrm).dot(t)).normalized()
        e = t.cross(nn)
        r = w * 0.55
        loft(g, [ring(p - t * w * .1, r * .85, r * .85, 6, 0, e, nn), ring(p + t * w * .1, r, r, 6, 0, e, nn),
                 ring(p + t * w * .5, r, r, 6, 0, e, nn), ring(p + t * w * .7, r * .85, r * .85, 6, 0, e, nn)], beads)
        p = p + t * w * .6
    nn = (V(nrm) - t * V(nrm).dot(t)).normalized()
    e = t.cross(nn)
    loft(g, [ring(p, w * .3, w * .3, 5, 0, e, nn), ring(p + t * w * .55, w * .46, w * .42, 5, 0, e, nn), [p + t * w * 1.7]], col)


# ---------------------------------------------------------------- pieces that follow a surface
class Surf:
    """Ray-cast access to finished geometry around a vertical axis (cx, cy)."""

    def __init__(self, geos, cx=0.0, cy=0.0):
        tmp = Geo()
        for o in (geos if isinstance(geos, (list, tuple)) else [geos]):
            tmp.merge(o)
        self.tree, self.cx, self.cy = tmp.bvh(), cx, cy

    def at(self, th, z, off=0.0):
        """Point and normal at angle th (degrees, 0 front, 90 = +X) and height z."""
        a = math.radians(th)
        d = V((math.sin(a), -math.cos(a), 0))
        o = V((self.cx, self.cy, z))
        hit, nr, _, _ = self.tree.ray_cast(o + d * 5, -d, 5.2)
        if hit is None:
            hit, nr = o + d * 0.05, d
        if nr.dot(d) < 0:
            nr = -nr
        return hit + d * off, nr

    def polar(self, p):
        return math.degrees(math.atan2(p.x - self.cx, -(p.y - self.cy))), p.z


def resample(path, closed, step=11.0, zstep=0.075):
    out = []
    n = len(path)
    for i in range(n if closed else n - 1):
        a, b = path[i], path[(i + 1) % n]
        if closed and i == n - 1:
            b = (b[0] + 360 * (1 if a[0] > b[0] else -1), b[1])
        k = max(1, math.ceil(max(abs(b[0] - a[0]) / step, abs(b[1] - a[1]) / zstep)))
        out += [(a[0] + (b[0] - a[0]) * j / k, a[1] + (b[1] - a[1]) * j / k) for j in range(k)]
    if not closed:
        out.append(path[-1])
    return out


def band(g, s, path, w, th, col, closed=False, edge=None, step=11.0, soft=True):
    """Strap that hugs a surface. path: (angle, z) list; w width; th thickness."""
    P = resample(path, closed, step)
    n = len(P)
    pts = [s.at(a, z) for a, z in P]
    rings = []
    for i, (p, nr) in enumerate(pts):
        a = pts[(i - 1) % n if closed else max(i - 1, 0)][0]
        b = pts[(i + 1) % n if closed else min(i + 1, n - 1)][0]
        t = (b - a).normalized()
        d = V((p.x - s.cx, p.y - s.cy, 0)).normalized()
        side = t.cross(d).normalized()
        e = []
        for k in (-1, 1):
            q = p + side * (w / 2 * k)
            ang, z = s.polar(q)
            h, _ = s.at(ang, z)
            if (h - q).length > w * 0.9:
                h = q
            e.append(h)
        m = d * th
        mid = max((p - V((s.cx, s.cy, p.z))).length, ((e[0] + e[1]) / 2 - V((s.cx, s.cy, p.z))).length)
        pm = V((s.cx, s.cy, p.z)) + d * mid
        rings.append([e[0] - d * 0.03, e[0] + m * 0.8, pm + m * 1.15, e[1] + m * 0.8, e[1] - d * 0.03, p - d * 0.05])
    ec = edge or mul(col, 0.7)
    pal = [ec, col, mul(col, 0.92), ec, mul(col, .5), mul(col, .5)]
    if closed:
        vs = [q for r in rings for q in r]
        fs, cs = [], []
        for i in range(n):
            for j in range(6):
                k = (j + 1) % 6
                i2 = (i + 1) % n
                a, b, c, d = i * 6 + j, i * 6 + k, i2 * 6 + k, i2 * 6 + j
                fs += [[a, b, c], [a, c, d]]
                cs += [pal[j]] * 2
        return g.add(vs, fs, lambda i: cs[i])
    return loft(g, rings, lambda i, j: pal[j])


def diamonds(g, s, path, w, step, col, off=0.0, closed=False):
    """Embroidery: raised diamonds along a path on a surface."""
    P = resample(path, closed, 1.5, 0.01)
    acc, last, pts = step / 2, None, []
    for a, z in P:
        p, nr = s.at(a, z)
        if last is not None:
            acc += (p - last).length
        last = p
        if acc >= step:
            acc = 0
            pts.append((p, a, z, len(pts)))
    for i, (p, a, z, _) in enumerate(pts):
        q = pts[i + 1][0] if i + 1 < len(pts) else p + (p - pts[i - 1][0])
        t = (q - p).normalized()
        d = V((p.x - s.cx, p.y - s.cy, 0)).normalized()
        sd = t.cross(d).normalized()
        pp = p + d * off
        poly = [pp - t * step * .46, pp + sd * w / 2, pp + t * step * .46, pp - sd * w / 2]
        loft(g, [[x - d * .02 for x in poly], [x + d * .006 for x in poly], [pp + d * .016]], col)


def fur(g, s, z, cols, n=16, down=0.28, up=0.1, thick=0.07, flare=0.09, a0=0.0, a1=360.0, tilt=None, seed=0, off=0.0):
    """Fur trim: two or three staggered layers of faceted tufts round a surface, jagged at both edges."""
    full = abs(a1 - a0) >= 359
    zf = tilt or (lambda a: 0.0)
    span = (a1 - a0) / n
    for lay, (dl, zz, o, kk) in enumerate(((1.0, 0.0, 0.0, 1), (0.78, 0.055, 0.03, 1), (0.5, 0.09, 0.05, 1), (-up / max(down, 1e-6), 0.05, 0.01, -1))):
        for i in range(n if full else n - (lay % 2)):
            a = a0 + span * (i + (0.5 if lay % 2 else 0.0) + (0 if full else 0.5))
            r1, r2 = rnd(i, lay, seed), rnd(i, lay + 7, seed)
            L = down * dl * (0.75 + 0.5 * r1)
            zc = z + zz * down / 0.28 + zf(a)
            p, _ = s.at(a, zc, o + off)
            l, _ = s.at(a - span * 0.62, zc, o + off)
            r, _ = s.at(a + span * 0.62, zc, o + off)
            d = V((math.sin(math.radians(a)), -math.cos(math.radians(a)), 0))
            sd = V((d.y, -d.x, 0))
            tip = p + d * (flare * (0.7 + 0.7 * r2)) - V((0, 0, L)) + sd * (span * 0.004 * (r2 - .5) * abs(L))
            base = [l - d * 0.05, p + d * thick + V((0, 0, 0.02 * kk)), r - d * 0.05, p - d * 0.06]
            midp = [x.lerp(tip, 0.5) + d * thick * 0.35 for x in base]
            c = cols[int(r2 * 97) % len(cols)]
            loft(g, [base, midp, [tip]], lambda ii, j, c=c, r1=r1: mul(c, (1.08, 0.9, 0.6, 0.6)[j % 4] * (0.94 + .12 * r1)))


def leaf(g, p, d, nrm, L, w, col, vein=None, curl=0.0, th=0.018):
    """Leaf-shaped plate: base p, direction d, outward normal nrm; two folded halves with a raised midrib."""
    p, d = V(p), V(d).normalized()
    nrm = (V(nrm) - d * V(nrm).dot(d)).normalized()
    s = d.cross(nrm)
    prof = ((0, .30, 0), (.22, .86, .035), (.45, 1.0, .05), (.72, .62, .035), (1.0, 0, 0))
    rings = []
    for q, k, h in prof:
        c = p + d * L * q + nrm * (curl * q * q + h * w * 2.2)
        if k == 0:
            rings.append([c])
            continue
        a = w / 2 * k
        rings.append([c - s * a - nrm * w * .16, c, c + s * a - nrm * w * .16, c + s * a - nrm * (w * .16 + th), c - nrm * th * 1.4, c - s * a - nrm * (w * .16 + th)])
    c2 = mul(col, .8)
    pal = [c2, mul(col, 1.08), c2, mul(col, .6), mul(col, .6), c2]
    loft(g, rings, lambda i, j: pal[j])
    if vein:
        tube(g, [p + nrm * .01, p + d * L * .45 + nrm * (curl * .2 + .05 * w * 2.2 + .004), p + d * L * .9 + nrm * (curl * .81 + .012)],
             [.012, .012, .005], vein, n=4, up=s)


def carve(g, cuts, col):
    """Cut spindle-shaped grooves INTO g (boolean difference). cuts: list of (points, normals, width, depth).
    Faces that end up under the old surface get the scar colour."""
    old = g.bvh()
    oldc = list(g.c)
    cut = Geo()
    for pts, nrms, w, dep in cuts:
        n = len(pts)
        rings = []
        for i, p in enumerate(pts):
            p, nr = V(p), V(nrms[i]).normalized()
            t = (V(pts[min(i + 1, n - 1)]) - V(pts[max(i - 1, 0)])).normalized()
            s = t.cross(nr).normalized()
            k = math.sin(math.pi * (i + 0.12) / (n - 1 + 0.24)) ** 0.7
            rings.append([p - nr * dep * k, p + s * w / 2 * k + nr * dep * .35, p + nr * dep * 1.5, p - s * w / 2 * k + nr * dep * .35])
        loft(cut, rings, col)

    def mk(o, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(p) for p in o.v], [], o.f)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob
    a, b = mk(g, "carveA"), mk(cut, "carveB")
    m = a.modifiers.new("b", "BOOLEAN")
    m.operation, m.object, m.solver = "DIFFERENCE", b, "EXACT"
    m.use_self = True
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = bpy.data.meshes.new_from_object(a.evaluated_get(dg))
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    out = Geo()
    out.v = [v.co.copy() for v in bm.verts]
    bm.verts.index_update()
    sc = hexc(col) if isinstance(col, str) else col
    for f in bm.faces:
        c = f.calc_center_median()
        _, _, i, d = old.find_nearest(c)
        out.f.append([v.index for v in f.verts])
        out.c.append(sc if d is None or d > 0.0025 else oldc[i])
    bm.free()
    for ob in (a, b):
        bpy.data.objects.remove(ob)
    if len(out.f) < len(g.f) * 0.8:
        raise RuntimeError("carve lost geometry")
    g.v, g.f, g.c = out.v, out.f, out.c
    return g


# ---------------------------------------------------------------- mesh output
def facet_shade(pts, n, jitter=0.02):
    """Brightness of one facet: a trace of light from above and of random variation. More of either looks patchy."""
    c = sum(pts, V((0, 0, 0))) / len(pts)
    return 1 + 0.03 * n.z + jitter * (rnd(round(abs(c.x), 2), round(c.y, 2), round(c.z, 2)) - 0.5) * 2


def to_mesh(name, g, origin, scale, mat, jitter=0.02):
    """Flat-shaded mesh with one BYTE_COLOR corner attribute; a light per-facet variation is baked in."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    vs = [bm.verts.new((p - origin) * scale) for p in g.v]
    lay = bm.loops.layers.color.new("Color")
    dropped = 0
    for i, f in enumerate(g.f):
        pts = [g.v[j] for j in f]
        n = V((0, 0, 0))
        for k in range(1, len(pts) - 1):
            n += (pts[k] - pts[0]).cross(pts[k + 1] - pts[0])
        if n.length < 1e-9 or len(set(f)) < 3:
            dropped += 1
            continue
        try:
            face = bm.faces.new([vs[j] for j in f])
        except ValueError:
            dropped += 1
            continue
        n.normalize()
        col = mul(g.c[i], facet_shade(pts, n, jitter))
        # bmesh colour layers store sRGB-encoded bytes
        enc = [x * 12.92 if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055 for x in col]
        for lp in face.loops:
            lp[lay] = (*enc, 1.0)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = False
    me.color_attributes.active_color_index = 0
    me.color_attributes.render_color_index = 0
    return me, dropped


def shell(g, s, zs, a0, a1, off, col, step=22.0, th=0.035):
    """Open garment layer over a surface from angle a0 to a1. zs: heights (numbers or functions of the angle),
    a0/a1/off: number or one per row."""
    n = max(2, round((max(a1) if isinstance(a1, (list, tuple)) else a1) / step - (min(a0) if isinstance(a0, (list, tuple)) else a0) / step))
    rs = []
    for i, z in enumerate(zs):
        b0, b1 = (a[i] if isinstance(a, (list, tuple)) else a for a in (a0, a1))
        o = off[i] if isinstance(off, (list, tuple)) else off
        A = [b0 + (b1 - b0) * k / n for k in range(n + 1)]
        zz = [z(a) if callable(z) else z for a in A]
        rs.append([s.at(a, h, o)[0] for a, h in zip(A, zz)] + [s.at(a, h, o - th)[0] for a, h in zip(A[::-1], zz[::-1])])
    m = n + 1
    return loft(g, rs, (lambda i, j: col(i, j, n) if j < n else mul(col(i, min(n - 1, max(0, 2 * n + 1 - j)), n), .6)) if callable(col)
                else (lambda i, j: col if j < n else mul(col, .55)))


def arc_shell(g, c, rows, a0, a1, n, th, col, hem=None):
    """Free-standing curved panel: rows = (z, rx, ry[, dy]); hem(k, n) offsets the last row downwards."""
    rs = []
    for i, r in enumerate(rows):
        z, rx, ry = r[:3]
        dy = r[3] if len(r) > 3 else 0
        out, inn = [], []
        for k in range(n + 1):
            a = math.radians(a0 + (a1 - a0) * k / n)
            zz = z - (hem(k, n) if hem and i == len(rows) - 1 else 0)
            out.append(V((c[0] + math.sin(a) * rx, c[1] + dy - math.cos(a) * ry, zz)))
            inn.append(V((c[0] + math.sin(a) * (rx - th), c[1] + dy - math.cos(a) * (ry - th), zz)))
        rs.append(out + inn[::-1])
    return loft(g, rs, (lambda i, j: col(i, j) if j < n else mul(col(i, min(n - 1, max(0, 2 * n + 1 - j))), .55)) if callable(col)
                else (lambda i, j: col if j < n else mul(col, .55)))


def rivets(g, s, pts, r, col, h=None):
    for a, z, o in pts:
        p, _ = s.at(a, z, o)
        d = V((p.x - s.cx, p.y - s.cy, 0)).normalized()
        stud(g, p, d, r, col, h)


def lame(g, c, r, e0, e1, col, a0=-22, a1=202, n=8, ridge=1.05, grow=.05, th=.07, trim=None, rim=.86):
    """One curved shoulder plate on an ellipsoid r round c, from elevation e0 (lower rim) to e1; +X is outside."""
    c, rs = V(c), []
    for e, k in ((e0, 1.0), (e0 + (e1 - e0) * .16, 1 + grow * .5), (e0 + (e1 - e0) * .55, 1 + grow), (e1, 1 + grow * 1.4)):
        o, inn, er = [], [], math.radians(e)
        for i in range(n + 1):
            a = math.radians(a0 + (a1 - a0) * i / n)
            rd = ridge if i == n // 2 else 1.0
            d = V((math.sin(a) * math.cos(er) * r[0], -math.cos(a) * math.cos(er) * r[1], math.sin(er) * r[2]))
            o.append(c + d * k * rd)
            inn.append(c + d * (k - th))
        rs.append(o + inn[::-1])
    return loft(g, rs, lambda i, j: mul(col, .5) if j > n else (trim or mul(col, rim)) if i == 0 else mul(col, .90 + .2 * rnd(min(j, n - 1 - j) if j < n else 0, i, 9)))


def chain(g, pts, R, r, col, sag=0.0):
    """Row of alternating links between the points of a path."""
    pts = [V(p) for p in pts]
    for a, b in zip(pts, pts[1:]):
        d = b - a
        n = max(1, round(d.length / (R * 1.45)))
        for i in range(n):
            q = (i + .5) / n
            p = a + d * q - V((0, 0, sag * math.sin(math.pi * q)))
            side = d.cross(V((0, 0, 1))).normalized() if abs(d.normalized().z) < .95 else V((0, 1, 0))
            torus(g, p, side if i % 2 else side.cross(d.normalized()), R, r, col, 6, 4)


def skull(g, c, n, k, bone="#d8cba6", dark="#1d1512", tusks=True):
    """Faceted beast skull emblem of height ~k facing n; sockets are dark insets."""
    c, n = V(c), V(n).normalized()
    u = V((0, 0, 1)).cross(n).normalized()
    up = n.cross(u)

    def Q(a, b, o):
        return c + (u * a + up * b + n * o) * k
    sec = [(.50, .16, .02, .10), (.40, .31, .0, .22), (.18, .38, .0, .29), (.0, .36, .0, .27), (-.12, .27, .0, .27), (-.27, .20, .02, .25), (-.36, .15, .04, .20)]
    loft(g, [[Q(-w, b, -.05), Q(-w * .96, b, o1 + .04), Q(-w * .45, b, o2), Q(0, b, o2 * 1.08), Q(w * .45, b, o2), Q(w * .96, b, o1 + .04), Q(w, b, -.05)] for b, w, o1, o2 in sec],
         lambda i, j: mul(bone, (.7, .85, 1.08, 1.08, .85, .7, .4)[j % 7]))
    for s in (1, -1):
        so = [(.07, .02), (.12, .13), (.24, .15), (.29, .05), (.22, -.04), (.11, -.05)]
        prism(g, [Q(s * a, b, .16) for a, b in so], n * .125 * k, dark, .12)
        prism(g, [Q(s * a, b, .22) for a, b in ((.02, -.10), (.02, -.20), (.075, -.20))], n * .07 * k, dark)
        # brow ridge and cheekbone
        loft(g, [[Q(s * a, b - .035, o - .1), Q(s * a, b - .035, o + .05), Q(s * a, b + .05, o + .04), Q(s * a, b + .06, o - .1)] for a, b, o in ((.03, .10, .27), (.17, .19, .28), (.36, .13, .14))], mul(bone, 1.1))
        for i in range(3):
            a = .035 + .055 * i
            loft(g, [[Q(s * (a - .024), -.34, .12), Q(s * (a + .024), -.34, .12), Q(s * (a + .024), -.34, .235 - .02 * i), Q(s * (a - .024), -.34, .235 - .02 * i)], [Q(s * a, -.45 - (.03 if i == 1 else 0), .20 - .02 * i)]], mul(bone, 1.15))
        if tusks:
            spike(g, Q(s * .24, -.20, .14), (u * s * .16 - up * .10 + n * .08) * k, .065 * k, mul(bone, 1.1), 5, bend=(up * .42 + n * .06) * k)
