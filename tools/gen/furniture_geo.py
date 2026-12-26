"""Geometry helpers of the furniture kit (tools/gen/furniture_kit.py). Blender-embedded Python only.

Builds on wood_house_geo.Model (studs, x right, y to the back, z up, front = -y). One piece uses ONE uploaded trim sheet:
  humans gv = greenvale-trim, elves sw = silverwood-trim, dwarves ip = ironpeak-trim, orcs bt = blacktusk-trim.
A piece has a Body and moving leaves (Leaf*); `with p.leaf(...)` sends all geometry to that leaf, authored in the closed pose.
"""
from __future__ import annotations

import math
from contextlib import contextmanager

from mathutils import Euler, Matrix, Vector
from mathutils.geometry import tessellate_polygon

import wood_house_geo as G

V = Vector
cell = G.cell
G.SHEET_KEY.update(sw="elf", ip="dwa")
G.SHEET_NAME.update(sw="silverwood-trim", ip="ironpeak-trim")


def planks(i, ks):
    return [cell(i, k * 30 + 5, 0, k * 30 + 26, 240) for k in ks]


G.SURF.update({
    # humans
    "linen": ("gv", [cell(2, 90, 60, 170, 235)], 100, 90, False),
    "clay": ("gv", [cell(0, 126, 0, 145, 240)], 100, 90, False),
    "hiron": ("gv", [cell(7, 4, 70, 120, 230), cell(7, 60, 100, 160, 160)], 100, 90, False),
    # elves
    "birch": ("sw", planks(3, (0, 1, 6, 7)), 110, 12, False),
    "birchdk": ("sw", planks(3, (2, 4, 5)), 110, 12, False),
    "warm": ("sw", G.boards(4, 40, (104, 56, 47, -1, 63, 61)), 110, 12, False),
    "gold": ("sw", [cell(12, 5, 56, 235, 94), cell(12, 5, 105, 235, 141)], 100, 90, True),
    "leafg": ("sw", [cell(9)], 100, 90, False),
    "leafd": ("sw", [cell(11, 5, 40, 235, 215)], 100, 90, False),
    "gem": ("sw", [cell(10, 76, 106, 104, 134)], 100, 90, False),
    "ivory": ("sw", [cell(1)], 100, 90, False),
    # dwarves
    "stone": ("ip", [(62, 148, 130, 192), (140, 148, 190, 194), (199, 147, 247, 192), (8, 62, 80, 98), (92, 62, 142, 98)], 100, 90, True),
    "stonedk": ("ip", [(332, 42, 386, 62), (386, 164, 442, 186), (320, 72, 366, 92)], 100, 90, True),
    "diron": ("ip", [(10, 594, 120, 636), (140, 538, 250, 574), (10, 538, 120, 574)], 100, 90, True),
    "dgold": ("ip", [(780, 312, 1010, 340)], 100, 90, True),
    "dwood": ("ip", planks(3, (2, 3, 4, 5, 6)), 110, 12, False),
    "dlight": ("ip", planks(4, (2, 3, 4)), 110, 12, False),
    "copper": ("ip", [(372, 530, 480, 740)], 100, 90, False),
    "navy": ("ip", [(780, 555, 1010, 730)], 100, 90, False),
    "ore": ("ip", [cell(10)], 100, 90, False),
    # orcs
    "bone": ("bt", [cell(10, 5, 5, 98, 235), cell(10, 126, 5, 212, 235)], 100, 90, False),
    "rust": ("bt", [cell(11, 150, 5, 238, 105), cell(11, 30, 175, 125, 238), cell(11, 10, 20, 120, 170)], 100, 90, False),
    "oiron": ("bt", [cell(11, 10, 20, 120, 170)], 100, 90, False),
    "dark": ("bt", [cell(2, 60, 60, 220, 180)], 100, 90, False),
    "redcloth": ("bt", [cell(9)], 100, 90, False),
    "orope": ("bt", [cell(7)], 100, 90, True),
    "ohide": ("bt", [cell(6, 82, 4, 176, 236)], 100, 90, False),
})
for _s in ("raw", "weath", "weathdark", "bark", "oak", "oakdark"):      # furniture is seen from close by: finer grain than on a house wall
    _q = G.SURF[_s]
    G.SURF[_s] = (_q[0], _q[1], 110, 12, _q[4])
RUNES = [(522 + 60 * i + 4, 266 + 60 * j + 4, 522 + 60 * i + 56, 266 + 60 * j + 56) for j in range(4) for i in range(4)]
FLOWER = cell(1, 1, 2, 61, 62)
INLAY = cell(2, 1, 2, 61, 62)


def curve(pts, k=4):
    """Catmull-Rom through the points, k steps per span."""
    p = [V(q) for q in pts]
    p = [2 * p[0] - p[1], *p, 2 * p[-1] - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        a, b, c, d = p[i - 1:i + 3]
        for s in range(k):
            t = s / k
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return [*out, p[-2]]


class Piece(G.Model):
    def __init__(self, seed, size):
        super().__init__(seed)
        self.size = size                              # w, h, d (closed envelope, studs)
        self.cur = "Body"
        self.leaves = {}
        self.angle = 90.0

    @contextmanager
    def leaf(self, name, hinge, axis="", sign=1, slide=None):
        self.leaves[name] = dict(hinge=V(hinge), axis=axis, sign=sign, slide=slide)
        self.cur = name
        try:
            yield self
        finally:
            self.cur = "Body"

    # ------------------------------------------------------------ flat faces
    def planar(self, s, faces, out, grain=None, rect=None, smooth=False):
        """Several faces in (about) one plane with one common texture window."""
        n = V(out).normalized()
        g = V(grain) if grain is not None else (V((0, 0, 1)) if abs(n.z) < 0.7 else V((0, 1, 0)))
        g = g - n * g.dot(n)
        g = (g if g.length > 1e-3 else n.orthogonal()).normalized()
        c = g.cross(n)
        faces = [[V(q) for q in f] for f in faces]
        A, B = [q.dot(c) for f in faces for q in f], [q.dot(g) for f in faces for q in f]
        fn = self.rect_px(s, max(A) - min(A), max(B) - min(B), rect)
        p, shared = self.part(self.cur, s), {}
        for f in faces:
            nn = (f[1] - f[0]).cross(f[2] - f[0]) if len(f) == 3 else (f[2] - f[0]).cross(f[3] - f[1])
            if nn.length < 1e-8:
                continue
            f = f if nn.dot(n) > 0 else f[::-1]
            ids = []
            for q in f:
                key = tuple(round(x, 4) for x in q)
                if not smooth or key not in shared:
                    shared[key] = self.vert(p, q)
                ids.append(shared[key])
            if len(set(ids)) == len(ids):
                self.face(p, ids, [fn(q.dot(c) - min(A), q.dot(g) - min(B)) for q in f])

    def cb(self, s, c, size, ch=0.03, rot=(0, 0, 0), jit=0.0, skip="", grain=None, full=False, top=(1, 1)):
        """Box with chamfered edges along the grain (28 triangles) or on all edges (full, 44). top = scale of the upper end (x, y)."""
        k = max(range(3), key=lambda a: size[a]) if grain is None else grain
        ch = min(ch, min(size) * 0.45)
        R = Euler(rot, "XYZ").to_matrix()
        c = V(c)
        rect = self.rng.choice(G.SURF[s][1])
        sg = [[1 if i >> a & 1 else -1 for a in range(3)] for i in range(8)]
        jt = [[self.u(-jit, jit) if jit else 0.0 for _ in range(3)] for _ in range(8)]

        def pt(i, owner):
            q = []
            for a in range(3):
                e = size[a] / 2
                if a != owner and (full or a != k):
                    e -= ch
                q.append(sg[i][a] * e)
            if sg[i][2] > 0:
                q[0], q[1] = q[0] * top[0], q[1] * top[1]
            return c + R @ (V(q) + V(jt[i]))
        g = R.col[k]
        for a in range(3):
            b, d = (a + 1) % 3, (a + 2) % 3
            for sd in (-1, 1):
                if "xyz"[a].upper() * (sd > 0) + "xyz"[a] * (sd < 0) in skip:
                    continue
                order = [next(i for i in range(8) if sg[i][a] == sd and sg[i][b] == m and sg[i][d] == n) for m, n in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                out = R.col[a] * sd
                if full or a != k:
                    self.planar(s, [[pt(i, a) for i in order]], out, g, rect)
                else:                                                   # octagonal end
                    o = []
                    for j, i in enumerate(order):
                        o += [pt(i, d), pt(i, b)] if j % 2 else [pt(i, b), pt(i, d)]
                    self.planar(s, [[o[0], o[1], o[2], o[7]], [o[7], o[2], o[3], o[6]], [o[6], o[3], o[4], o[5]]], out, None, rect)
        for a in range(3):                                              # edges parallel to axis a
            if not full and a != k:
                continue
            b, d = (a + 1) % 3, (a + 2) % 3
            for m in (-1, 1):
                for n in (-1, 1):
                    i, j = [next(i for i in range(8) if sg[i][a] == e and sg[i][b] == m and sg[i][d] == n) for e in (-1, 1)]
                    self.planar(s, [[pt(i, b), pt(j, b), pt(j, d), pt(i, d)]], R.col[b] * m + R.col[d] * n, R.col[a], rect)
        if full:
            for i in range(8):
                self.planar(s, [[pt(i, 0), pt(i, 1), pt(i, 2)]], R @ V(sg[i]), g, rect)

    def prism(self, s, outline, c, N, U, th, ch=0.03, back=False, grain=None):
        """Plate with a free outline [(u, v)] (counter-clockwise seen from the front), bevelled front edge; c on the back plane."""
        c, N, U = V(c), V(N).normalized(), V(U).normalized()
        W = N.cross(U)
        area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(outline, outline[1:] + outline[:1]))
        o = [V((q[0], q[1])) for q in (outline if area > 0 else outline[::-1])]
        n, ins = len(o), []
        for i in range(n):
            e0, e1 = (o[i] - o[i - 1]).normalized(), (o[(i + 1) % n] - o[i]).normalized()
            m = V((-(e0.y + e1.y), e0.x + e1.x))
            m = m.normalized() if m.length > 1e-6 else V((-e0.y, e0.x))
            ins.append(o[i] + m * min(ch * 2.2, ch / max(0.25, m.dot(V((-e0.y, e0.x))))))

        def at(q, h):
            return c + U * q.x + W * q.y + N * h
        tr = tessellate_polygon([[V((q.x, q.y, 0)) for q in ins]])
        rect = self.rng.choice(G.SURF[s][1])
        self.planar(s, [[at(ins[i], th) for i in t] for t in tr], N, grain, rect)
        for i in range(n):
            j = (i + 1) % n
            e = o[j] - o[i]
            out = U * e.y - W * e.x
            self.planar(s, [[at(o[i], th - ch), at(o[j], th - ch), at(ins[j], th), at(ins[i], th)]], out.normalized() + N, U * e.x + W * e.y, rect)
            if th > ch:
                self.planar(s, [[at(o[i], 0), at(o[j], 0), at(o[j], th - ch), at(o[i], th - ch)]], out, U * e.x + W * e.y, rect)
        if back:
            self.planar(s, [[at(o[i], 0) for i in t] for t in tessellate_polygon([[V((q.x, q.y, 0)) for q in o]])], -N, grain, rect)

    def slab(self, s, xs, lo, hi, yf, yb, ch=0.0, back=True, grain=None, ends=True, under=True):
        """Board standing in the x-z plane with curved lower and upper edge: lo, hi, yf, yb are numbers or functions of x."""
        f = [(q if callable(q) else (lambda x, q=q: q)) for q in (lo, hi, yf, yb)]
        lo, hi, yf, yb = f
        rect = self.rng.choice(G.SURF[s][1])
        r = [dict(a=V((x, yf(x), lo(x) + ch)), b=V((x, yf(x), hi(x) - ch)), c=V((x, yf(x) + ch, hi(x))), d=V((x, yb(x), hi(x))),
                  e=V((x, yb(x), lo(x))), f=V((x, yf(x) + ch, lo(x)))) for x in xs]
        rows = [("a", "b", (0, -1, 0))] + ([("b", "c", (0, -1, 1)), ("f", "a", (0, -1, -1))] if ch else [])
        rows += [("c", "d", (0, 0, 1))] + ([("d", "e", (0, 1, 0))] if back else []) + ([("e", "f", (0, 0, -1))] if under else [])
        for p, q, out in rows:
            fc = [[u[p], w[p], w[q], u[q]] for u, w in zip(r, r[1:]) if (u[q] - u[p]).length + (w[q] - w[p]).length > 1e-5]
            if fc:
                self.planar(s, fc, out, grain or ((0, 0, 1) if out[1] else (1, 0, 0)), rect, smooth=True)
        if ends:
            for w, sg in ((r[0], -1), (r[-1], 1)):
                self.planar(s, [[w["f"], w["c"], w["d"], w["e"]]] + ([[w["a"], w["b"], w["c"], w["f"]]] if ch else []), (sg, 0, 0), (0, 0, 1), rect)

    def decal(self, s, rect, c, N, U, w, h):
        """One texture tile fitted exactly into a rectangle."""
        c, N, U = V(c), V(N).normalized(), V(U).normalized()
        W = N.cross(U)
        p = self.part(self.cur, s)
        ids = [self.vert(p, c + U * a * w / 2 + W * b * h / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        x0, y0, x1, y1 = rect
        self.face(p, ids, ((x0, y1), (x1, y1), (x1, y0), (x0, y0)))

    def plaque(self, s, rect, c, N, U, w, h, th=0.05, frame="dgold", fw=0.05):
        """Rune or ornament tile sunk into a bevelled frame."""
        c, N, U = V(c), V(N).normalized(), V(U).normalized()
        W = N.cross(U)
        self.decal(s, rect, c + N * th * 0.35, N, U, w - 2 * fw, h - 2 * fw)
        q = [(-1, -1), (1, -1), (1, 1), (-1, 1)]

        def ring(e, z):
            return [c + U * a * (w / 2 - e) + W * b * (h / 2 - e) + N * z for a, b in q]
        r = [ring(0, 0), ring(0.35 * fw, th), ring(0.75 * fw, th), ring(fw, th * 0.35)]
        for i in range(4):
            j = (i + 1) % 4
            o = U * (q[i][0] + q[j][0]) + W * (q[i][1] + q[j][1])
            for a, b, out in ((0, 1, o + N * 0.3), (1, 2, N), (2, 3, N * 0.6 - o)):
                self.planar(frame, [[r[a][i], r[a][j], r[b][j], r[b][i]]], out, r[0][j] - r[0][i])

    # ------------------------------------------------------------ round and swept forms
    def pipe(self, s, pts, rad, n=6, closed=False, caps=(True, True), flat=None):
        """Smooth tube along a path; rad = number, list or function of 0..1; flat = (axis vector, factor) squashes the section."""
        p = [V(q) for q in pts]
        m = len(p)
        r = rad if callable(rad) else (lambda t: rad[min(m - 1, round(t * (m - 1)))]) if isinstance(rad, (list, tuple)) else (lambda t: rad)
        tan = [(p[(i + 1) % m] - p[i - 1]) if closed else (p[min(m - 1, i + 1)] - p[max(0, i - 1)]) for i in range(m)]
        x = tan[0].orthogonal().normalized()
        rings = []
        for i in range(m):
            t = tan[i].normalized()
            x = (x - t * x.dot(t)).normalized()
            y = t.cross(x)
            rr = r(i / (m - 1))
            ring = []
            for j in range(n):
                d = (x * math.cos(math.tau * j / n) + y * math.sin(math.tau * j / n)) * rr
                if flat:
                    a = V(flat[0]).normalized()
                    d -= a * d.dot(a) * (1 - flat[1])
                ring.append(p[i] + d)
            rings.append(ring)
        if closed:                                                      # close with the best matching rotation
            k = min(range(n), key=lambda k: (rings[0][k] - rings[-1][0]).length)
            rings.append([rings[0][(j + k) % n] for j in range(n)])
            caps = (False, False)
        self.tube(self.cur, s, rings, caps)

    def ring(self, s, c, A, B, R, r, seg=10, n=5, arc=(0, 360)):
        """Ring (or arc in degrees) in the plane of A and B."""
        c, A, B = V(c), V(A).normalized(), V(B).normalized()
        full = arc[1] - arc[0] >= 360
        k = seg if full else seg + 1
        a = [math.radians(arc[0] + (arc[1] - arc[0]) * i / seg) for i in range(k)]
        self.pipe(s, [c + (A * math.cos(t) + B * math.sin(t)) * R for t in a], r, n, closed=full)

    def stud(self, s, c, N, r=0.05, h=None, n=6):
        """Rivet: smooth low cone."""
        c, N = V(c), V(N).normalized()
        x = N.orthogonal().normalized()
        y = N.cross(x)
        q = [c + (x * math.cos(math.tau * i / n) + y * math.sin(math.tau * i / n)) * r for i in range(n)]
        t = c + N * (r * 0.8 if h is None else h)
        self.planar(s, [[q[i], q[(i + 1) % n], t] for i in range(n)], N, None, None, smooth=True)

    def spike(self, s, c, d, r, ln, n=6, bend=(0, 0, 0)):
        c, d, b = V(c), V(d).normalized(), V(bend)
        self.pipe(s, [c + d * ln * t + b * t * t for t in (0, 0.35, 0.7, 1.0)], [r, r * 0.78, r * 0.42, r * 0.05], n)

    def blob(self, s, c, r, n=8, rows=5):
        """Ellipsoid, r = (rx, ry, rz)."""
        c = V(c)
        rg = []
        for i in range(rows + 1):
            a = -math.pi / 2 + math.pi * i / rows
            k = max(0.04, math.cos(a))
            rg.append([c + V((math.cos(math.tau * j / n) * r[0] * k, math.sin(math.tau * j / n) * r[1] * k, math.sin(a) * r[2])) for j in range(n)])
        self.tube(self.cur, s, rg, (False, False))

    def pot(self, s, c, prof, n=10, caps=(False, True)):
        self.lathe(self.cur, s, c, prof, n, caps=caps)

    def bone(self, a, b, r, s="bone"):
        a, b = V(a), V(b)
        d = (b - a).normalized()
        x = d.orthogonal().normalized()
        self.pipe(s, [a, a.lerp(b, 0.12), a.lerp(b, 0.5), a.lerp(b, 0.88), b], [r * 1.5, r * 1.05, r * 0.8, r * 1.05, r * 1.5], 5, caps=(False, False))
        for q in (a, b):
            for sg in (-1, 1):
                self.blob(s, q + x * sg * r * 0.85, (r * 1.2,) * 3, 5, 3)

    def leafy(self, s, c, d, N, ln, w, h=0.05, curl=0.0, both=False, rib=None):
        """Carved leaf: raised midrib, edges on the surface, pointed tip; curl lifts the tip along N."""
        c, d, N = V(c), V(d).normalized(), V(N)
        N = (N - d * N.dot(d)).normalized()
        sd = N.cross(d)
        T = ((0, 0.12), (0.16, 0.62), (0.38, 1.0), (0.64, 0.74), (0.84, 0.34), (1, 0))
        mid = [c + d * ln * t + N * (h * (1 - t ** 3) + curl * t * t) for t, _ in T]
        for sg in (-1, 1):
            e = [c + d * ln * (t + (0.03 if 0 < i < 5 else 0)) + sd * sg * w / 2 * k + N * (curl * t * t) for i, (t, k) in enumerate(T)]
            fc = [[mid[i], mid[i + 1], e[i + 1], e[i]] for i in range(4)] + [[mid[4], mid[5], e[4]]]
            self.planar(s, fc, N + sd * sg * 0.3, d, None, smooth=True)
            if both:
                lo = [[q - N * 0.012 for q in f] for f in fc]
                self.planar(s, lo, -N, d, None, smooth=True)
        if rib:
            self.pipe(rib, [q + N * 0.005 for q in mid[:5]], [h * 0.32, h * 0.32, h * 0.28, h * 0.2, h * 0.1], 4, caps=(False, False))

    def strap(self, s, pts, nrm, side, w, t=0.03, ends=True):
        """Flat metal band that follows a path on a surface; nrm = one normal or one per point."""
        p = [V(q) for q in pts]
        N = [V(q).normalized() for q in nrm] if isinstance(nrm[0], (tuple, list, Vector)) else [V(nrm).normalized()] * len(p)
        sd = V(side).normalized() * w / 2
        rect = self.rng.choice(G.SURF[s][1])
        for i in range(len(p) - 1):
            a, b, na, nb = p[i], p[i + 1], N[i] * t, N[i + 1] * t
            g = b - a
            self.planar(s, [[a + na - sd * 0.86, b + nb - sd * 0.86, b + nb + sd * 0.86, a + na + sd * 0.86]], na + nb, g, rect)
            for k in (-1, 1):
                self.planar(s, [[a + sd * k, b + sd * k, b + nb + sd * k * 0.86, a + na + sd * k * 0.86]], sd * k + (na + nb) * 2, g, rect)
        if ends:
            for q, n, o in ((p[0], N[0], p[0] - p[1]), (p[-1], N[-1], p[-1] - p[-2])):
                self.planar(s, [[q - sd, q + sd, q + sd * 0.86 + n * t, q - sd * 0.86 + n * t]], o, sd, rect)

    # ------------------------------------------------------------ shells
    def staves(self, surfs, pos, n, vs, th, groove=0.025, edge=0.12, rim=True, inner=None, ins=None, jv=0.0):
        """Closed shell of n boards: pos(u, v, depth) with u round (0..1) and depth inwards. Boards are smooth, joints are real grooves."""
        for k in range(n):
            s = surfs[self.rng.randrange(len(surfs))] if not isinstance(surfs, str) else surfs
            p = self.part(self.cur, s)
            rc = self.rng.choice(G.SURF[s][1])
            hor = G.SURF[s][4]
            cols = [(k + e) / n for e in (0, edge, 1 - edge, 1)]
            dv = self.u(-jv, jv)
            vv = [*vs[:-1], vs[-1] + dv]
            P = [[V(pos(c, v, groove if i in (0, 3) else 0.0)) for i, c in enumerate(cols)] for v in vv]
            ids = [[self.vert(p, q) for q in row] for row in P]
            ln = [0.0]
            for a, b in zip(P, P[1:]):
                ln.append(ln[-1] + (b[1] - a[1]).length)

            def px(i, j):
                a, b = (0.02, edge, 1 - edge, 0.98)[j], ln[i] / max(ln[-1], 1e-6) * min(1.0, ln[-1] * 14 / 240)
                return (rc[0] + b * (rc[2] - rc[0]), rc[1] + a * (rc[3] - rc[1])) if hor else (rc[0] + a * (rc[2] - rc[0]), rc[3] - b * (rc[3] - rc[1]))
            for i in range(len(vv) - 1):
                for j in range(3):
                    self.face(p, (ids[i][j], ids[i][j + 1], ids[i + 1][j + 1], ids[i + 1][j]), (px(i, j), px(i, j + 1), px(i + 1, j + 1), px(i + 1, j)))
            if rim:
                a, b = P[-1][0], P[-1][3]
                i0, i1 = V(pos(cols[0], vv[-1], th)), V(pos(cols[3], vv[-1], th))
                m0, m1 = P[-1][1], P[-1][2]
                self.planar(s, [[a, m0, i0], [m0, m1, i1, i0], [m1, b, i1]], (0, 0, 1) if P[-1][1].z > P[0][1].z else (0, 0, -1), b - a, rc)
            if inner:
                w = ins or [vs[0], vs[-1]]
                w = [*w[:-1], w[-1] + dv]
                for a, b in zip(w, w[1:]):
                    q = [V(pos(cols[0], a, th)), V(pos(cols[3], a, th)), V(pos(cols[3], b, th)), V(pos(cols[0], b, th))]
                    c = sum(q, V()) / 4
                    o = V(pos((k + 0.5) / n, (a + b) / 2, 0.0)) - c
                    self.planar(inner, [q], -o, (0, 0, 1))

    def vault(self, surfs, prof, x0, x1, th, ch=0.025, inner=None):
        """Lid of boards along x over the outer profile [(y, z)] from the front to the back; th = thickness inwards."""
        m = len(prof)
        P = [V((0, *q)) for q in prof]
        nr = []
        for i in range(m):
            t = (P[min(m - 1, i + 1)] - P[max(0, i - 1)]).normalized()
            nr.append(V((0, -t.z, t.y)))
        X0, X1 = V((x0, 0, 0)), V((x1, 0, 0))
        for i in range(m - 1):
            s = surfs if isinstance(surfs, str) else surfs[self.rng.randrange(len(surfs))]
            rc = self.rng.choice(G.SURF[s][1])
            a, b = P[i], P[i + 1]
            t = (b - a).normalized() * ch
            n = V((0, -t.z, t.y)).normalized()
            a1, b1, a0, b0 = a + t, b - t, a - nr[i] * ch, b - nr[i + 1] * ch
            ia, ib = a - nr[i] * th, b - nr[i + 1] * th
            for q0, q1, o in ((a1, b1, n), (a0, a1, n - t * 20), (b1, b0, n + t * 20), (ia, ib, -n)):
                self.planar(inner or s if o == -n else s, [[q0 + X0, q0 + X1, q1 + X1, q1 + X0]], o, (1, 0, 0), None if o == -n and inner else rc)
            for X, sg in ((X0, -1), (X1, 1)):
                self.planar(s, [[a0 + X, a1 + X, b1 + X, b0 + X], [a0 + X, b0 + X, ib + X, ia + X]], (sg, 0, 0), (0, 1, 0), rc)
        for i, sg in ((0, -1), (m - 1, 1)):
            q = P[i]
            self.planar(s, [[q + X0, q + X1, q - nr[i] * th + X1, q - nr[i] * th + X0]], (0, sg * 0.2, -1), (1, 0, 0))

    def gable(self, s, prof, x, sg, t, grain=(0, 1, 0)):
        """End wall under a vault profile."""
        o = [(q[0], q[1]) for q in prof]
        self.prism(s, [(y * sg, z) for y, z in o], (x - sg * t, 0, 0), (sg, 0, 0), (0, sg, 0), t, 0.012, back=True, grain=grain)

    def hoop(self, s, z0, z1, r0, r1, t, n=16, c=(0, 0)):
        """Flat band round a vertical axis; r0, r1 = radius of the surface at z0, z1."""
        rect = self.rng.choice(G.SURF[s][1])
        for i in range(n):
            a = [math.tau * (i + e) / n for e in (0, 1)]
            q = [[V((c[0] + math.cos(x) * r, c[1] + math.sin(x) * r, z)) for x in a] for r, z in ((r0, z0), (r0 + t, z0 + t * 0.4), (r1 + t, z1 - t * 0.4), (r1, z1))]
            o = V((math.cos(sum(a) / 2), math.sin(sum(a) / 2), 0))
            for k, w in ((0, o * 0.4 + V((0, 0, -1))), (1, o), (2, o * 0.4 + V((0, 0, 1)))):
                self.planar(s, [[q[k][0], q[k][1], q[k + 1][1], q[k + 1][0]]], w, q[0][1] - q[0][0], rect)

    def disc(self, s, z, r, th, n=16, boards=0, ch=0.03, under=True):
        """Round plate, top at z + th; boards > 0: made of that many planks along y."""
        ring = [V((math.cos(math.tau * (i + 0.5) / n) * r, math.sin(math.tau * (i + 0.5) / n) * r)) for i in range(n)]
        if not boards:
            self.prism(s, [tuple(q) for q in ring], (0, 0, z), (0, 0, 1), (1, 0, 0), th, ch, back=under)
            return
        w = 2 * r / boards
        for k in range(boards):
            a, b = -r + k * w + 0.012, -r + (k + 1) * w - 0.012
            xs = [a, (a + b) / 2, b]
            y = [math.sqrt(max(0.0, r * r - min(abs(x), r * 0.985) ** 2)) for x in xs]
            o = [(xs[0], -y[0]), (xs[1], -y[1]), (xs[2], -y[2]), (xs[2], y[2]), (xs[1], y[1]), (xs[0], y[0])]
            self.prism(s, o, (0, 0, z), (0, 0, 1), (1, 0, 0), th, ch * 0.7, back=under, grain=(0, 1, 0))

    # ------------------------------------------------------------ joinery
    def boards(self, s, axis, a0, a1, fixed, z0, z1, t, n, ch=0.02, gap=-0.02, jit=0.0, up=False, alt=None, jz=0.0, skip=""):
        """Wall of n boards: axis 'x'/'y' = running direction of the wall, fixed = its middle plane; up = boards stand.
        The boards overlap a little (negative gap): the chamfers draw the joint, no light shines through."""
        for i in range(n):
            q = alt[self.rng.randrange(len(alt))] if alt else s
            if up:
                w = (a1 - a0) / n
                m, zz = a0 + w * (i + 0.5), z1 + self.u(-jz, jz)
                c, sz = ((m, fixed, (z0 + zz) / 2), (w - gap, t, zz - z0)) if axis == "x" else ((fixed, m, (z0 + zz) / 2), (t, w - gap, zz - z0))
                self.cb(q, c, sz, ch, jit=jit, grain=2, skip=skip)
            else:
                w = (z1 - z0) / n
                m = z0 + w * (i + 0.5)
                e = self.u(-jz, jz)
                c, sz = (((a0 + a1) / 2 + e, fixed, m), (a1 - a0, t, w - gap)) if axis == "x" else ((fixed, (a0 + a1) / 2 + e, m), (t, a1 - a0, w - gap))
                self.cb(q, c, sz, ch, jit=jit, grain=0 if axis == "x" else 1, skip=skip)

    def tray(self, s, x0, x1, y0, y1, z0, z1, t=0.08):
        """Open drawer box behind its front."""
        cx, cy, cz = (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2
        self.box(self.cur, s, (cx, cy, z0 + t / 2), (x1 - x0, y1 - y0, t))
        for x in (x0 + t / 2, x1 - t / 2):
            self.box(self.cur, s, (x, cy, cz), (t, y1 - y0, z1 - z0))
        self.box(self.cur, s, (cx, y1 - t / 2, cz), (x1 - x0 - 2 * t, t, z1 - z0))

    def heap(self, s, c, rx, ry, h, n=12, rings=2, seed=0.0):
        p = self.part(self.cur, s)
        a = len(p.co)
        self.mound(self.cur, s, c, rx, ry, h, n, rings, 0.02, seed)
        for q in p.co[a:]:                             # stay inside the container
            q.x, q.y = c[0] + max(-rx, min(rx, q.x - c[0])), c[1] + max(-ry, min(ry, q.y - c[1]))

    def bounds(self, names=None):
        pts = [q for (nm, _s), p in self.parts.items() if names is None or nm in names for q in p.co]
        return V([min(q[i] for q in pts) for i in range(3)]), V([max(q[i] for q in pts) for i in range(3)])

    def pose(self, name, k):
        """Blender matrix of a leaf at opening 0..1, same maths as src/client/EldoriaDoors.client.luau."""
        f = self.leaves[name]
        if f["slide"]:
            return Matrix.Translation((0, -f["slide"] * k, 0))
        m = Matrix.Translation(f["hinge"])
        return m @ Matrix.Rotation(math.radians(self.angle * f["sign"] * k), 4, f["axis"]) @ m.inverted()
