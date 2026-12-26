"""Geometry helpers of the wooden house kit (tools/gen/wood_house_kit.py). Blender-embedded Python only.

Authored in STUDS (x right, y into the house, z up, front = -y). A `Part` belongs to exactly one uploaded trim sheet:
  bt = "Blacktusk | trim sheet" (raw and weathered planks, bark, iron), gv = "Greenvale | trim sheet" (thatch, oak, plaster, moss).
Every surface is a pixel rectangle of one cell; planks and logs pick one joint-free board of the cell, which gives the colour
variation (the vertex colour only carries grey ambient occlusion). Round things share vertices and are smooth shaded, flat things do not.
"""
from __future__ import annotations

import math
import random
import sys
from contextlib import contextmanager
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ironpeak_mesh as IM  # noqa: E402
import surprises_trim as ST  # noqa: E402

V = Vector
STUD, SHEET, LIMIT = 0.28, 1024, 2990
SHEET_KEY = {"bt": "orc", "gv": "hum"}
SHEET_NAME = {"bt": "blacktusk-trim", "gv": "greenvale-trim"}


def cell(i, x0=0, y0=0, x1=240, y1=240):
    ox, oy = (i % 4) * 256 + 8, (i // 4) * 256 + 8
    return (ox + x0, oy + y0, ox + x1, oy + y1)


def boards(i, width, first, horizontal=False, only=None):
    """Joint-free board rectangles of a plank cell; first[k] = pixel of the first joint of board k, joints are about 120 px apart."""
    out = []
    for k, j in enumerate(first):
        if only is not None and k not in only:
            continue
        a, b = k * width + 5, (k + 1) * width - 5
        for lo in (j + 14, j + 134):
            hi = lo + 92
            if hi <= 240:
                out.append(cell(i, lo, a, hi, b) if horizontal else cell(i, a, lo, b, hi))
    return out


# name -> (sheet, rectangles, texels per stud across, along, grain runs along sheet x?)
SURF = {
    "raw": ("bt", boards(3, 40, (36, 1, 63, 59, 70, 28)), 40, 4, False),
    "weath": ("bt", boards(4, 30, (78, 7, 90, 95, 26, 32, 88, 112)), 40, 4, False),
    "weathdark": ("bt", boards(4, 30, (78, 7, 90, 95, 26, 32, 88, 112), only=(0, 1, 2)), 40, 4, False),
    "red": ("bt", boards(5, 24, (117, 41, 37, 103, 30, 115, 61, 12, 67, 95), True, only=(4, 5, 6, 7, 8, 9)), 40, 4, True),
    "bark": ("bt", [cell(8, 64, 0, 170, 240), cell(8, 0, 0, 40, 240), cell(8, 80, 0, 160, 240)], 36, 4.5, False),
    "iron": ("bt", [cell(11, 10, 20, 120, 170)], 40, 30, False),
    "earth": ("bt", [cell(12)], 30, 30, False),
    "darkthatch": ("bt", [cell(12)], 60, 5, False),
    "rope": ("bt", [cell(7)], 15, 15, True),
    "hide": ("bt", [cell(6, 82, 4, 176, 236)], 30, 30, False),
    "ember": ("bt", [cell(14, 10, 10, 90, 230)], 20, 20, False),
    "oak": ("gv", [cell(0, k * 30 + 5, 0, k * 30 + 26, 240) for k in range(8)], 40, 4.5, False),
    "tar": ("gv", [cell(1, k * 30 + 5, 0, k * 30 + 26, 240) for k in range(4)], 40, 4.5, False),
    "oakdark": ("gv", [cell(1, k * 30 + 5, 0, k * 30 + 26, 240) for k in range(8)], 40, 4.5, False),
    "thatch": ("gv", [cell(8)], 60, 5, False),
    "hay": ("gv", [cell(8)], 50, 7, False),
    "plaster": ("gv", [cell(2)], 30, 30, False),
    "rock": ("gv", [cell(15)], 40, 40, False),
    "moss": ("gv", [cell(6)], 15, 15, False),
    "grass": ("gv", [cell(11)], 15, 15, False),
    "blue": ("gv", [cell(14)], 15, 15, False),
    "gviron": ("gv", [cell(7, 4, 60, 120, 230)], 40, 30, False),
    "rawtile": ("bt", [cell(3)], 15, 15, False),
    "weathtile": ("bt", [cell(4)], 15, 15, False),
}


def tri(x, n):
    """Triangle wave 0..n..0: mirrored tiling without a seam."""
    x = x % (2 * n)
    return x if x <= n else 2 * n - x


class Part:
    def __init__(self, name, sheet):
        self.name, self.sheet = name, sheet
        self.co, self.faces, self.starts = [], [], []        # starts: face index where a primitive begins (split points)


class Model:
    """Parts by (name, sheet), a matrix stack, one random generator."""

    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.parts = {}
        self.solids = []                                       # closed boxes: (part, first face, end face, name), for the winding check
        self.stack = [Matrix.Identity(4)]

    @contextmanager
    def at(self, m):
        self.stack.append(self.stack[-1] @ m)
        try:
            yield self
        finally:
            self.stack.pop()

    @property
    def M(self):
        return self.stack[-1]

    def u(self, a, b):
        return self.rng.uniform(a, b)

    def part(self, name, surf):
        sheet = SURF[surf][0]
        p = self.parts.setdefault((name, sheet), Part(name, sheet))
        p.starts.append(len(p.faces))
        return p

    def vert(self, p, co):
        p.co.append(self.M @ V(co))
        return len(p.co) - 1

    @staticmethod
    def face(p, idx, px):
        p.faces.append((tuple(idx), tuple((x / SHEET, 1.0 - y / SHEET) for x, y in px)))

    def rect_px(self, surf, across, along, rect=None):
        """Function (a across, b along in studs from the corner) -> pixel, inside one rectangle, random window, shrunk to fit."""
        _s, rects, da, dl, hor = SURF[surf]
        x0, y0, x1, y1 = rect or self.rng.choice(rects)
        w, h = (y1 - y0, x1 - x0) if hor else (x1 - x0, y1 - y0)
        ka, kl = min(da, w / max(across, 1e-6)), min(dl, h / max(along, 1e-6))
        oa, ol = self.rng.random() * (w - ka * across), self.rng.random() * (h - kl * along)

        def fn(a, b):
            q, r = oa + a * ka, ol + b * kl
            return (x0 + r, y0 + q) if hor else (x0 + q, y1 - r)
        return fn

    def poly(self, name, surf, pts, out, grain=None, rect=None):
        """Flat polygon (3 or 4 points), own vertices, facing `out`, grain along the vector `grain`."""
        p = self.part(name, surf)
        self._poly(p, surf, [V(q) for q in pts], V(out), grain, rect)

    def _poly(self, p, surf, pts, out, grain=None, rect=None):
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if len(pts) == 4:
            n = (pts[2] - pts[0]).cross(pts[3] - pts[1])
        if n.length < 1e-6:
            return
        if n.dot(out) < 0:
            pts, n = pts[::-1], -n
        n.normalize()
        g = V(grain) if grain is not None else (V((0, 0, 1)) if abs(n.z) < 0.7 else V((0, 1, 0)))
        g = g - n * g.dot(n)
        if g.length < 1e-3:
            g = n.orthogonal()
        g.normalize()
        c = g.cross(n)
        A, B = [q.dot(c) for q in pts], [q.dot(g) for q in pts]
        f = self.rect_px(surf, max(A) - min(A), max(B) - min(B), rect)
        self.face(p, [self.vert(p, q) for q in pts], [f(a - min(A), b - min(B)) for a, b in zip(A, B)])

    # ------------------------------------------------------------ solids
    def box(self, name, surf, c, size, rot=(0, 0, 0), jit=0.0, skip="", grain=None):
        """Box with the grain along the longest side; skip = letters of faces to leave out: x X y Y z Z (lower case = negative side)."""
        p = self.part(name, surf)
        first = len(p.faces)
        R = Euler(rot, "XYZ").to_matrix()
        size = [abs(s) for s in size]                           # reversed extents (y0 > y1) must not turn the box inside out
        hs = [s / 2 for s in size]
        cs = {}
        for i in range(8):
            q = V([(1 if i >> k & 1 else -1) * hs[k] + (self.u(-jit, jit) if jit else 0) for k in range(3)])
            cs[i] = V(c) + R @ q
        k = max(range(3), key=lambda a: size[a]) if grain is None else grain
        g = R.col[k]
        rect = self.rng.choice(SURF[surf][1])
        for nm, ax, sg, idx in (("x", 0, -1, (0, 2, 6, 4)), ("X", 0, 1, (1, 3, 7, 5)), ("y", 1, -1, (0, 1, 5, 4)), ("Y", 1, 1, (2, 3, 7, 6)),
                                ("z", 2, -1, (0, 1, 3, 2)), ("Z", 2, 1, (4, 5, 7, 6))):
            if nm not in skip:
                self._poly(p, surf, [cs[i] for i in idx], R.col[ax] * sg, g, rect)
        self.solids.append((p, first, len(p.faces), name))

    def tube(self, name, surf, rings, caps=(True, True), capsurf=None, dens=None):
        """Closed smooth tube through rings of points (all with n points, counter-clockwise seen from the end); flat end caps."""
        p = self.part(name, surf)
        _s, rects, da, dl, hor = SURF[surf]
        x0, y0, x1, y1 = self.rng.choice(rects)
        w, h = (y1 - y0, x1 - x0) if hor else (x1 - x0, y1 - y0)
        n = len(rings[0])
        circ = max(sum((V(r[i]) - V(r[i - 1])).length for i in range(n)) for r in rings)
        cen = [sum((V(q) for q in r), V()) / n for r in rings]
        ln = [0.0]
        for a, b in zip(cen, cen[1:]):
            ln.append(ln[-1] + (b - a).length)
        if ln[-1] < 1e-6:
            ln = [i * 0.1 for i in range(len(rings))]
        cyc = max(1, round(circ * da / (2 * w)))                      # mirrored turns: seamless around the log
        span = min(w, circ * da / (2 * cyc))
        kl = min(dl, h / ln[-1])
        oa, ol = self.rng.random() * (w - span), self.rng.random() * (h - kl * ln[-1])
        ids = [[self.vert(p, q) for q in r] for r in rings]

        def px(i, j):
            a, b = oa + tri(2 * cyc * span * j / n, span), ol + kl * ln[i]
            return (x0 + b, y0 + a) if hor else (x0 + a, y1 - b)
        for i in range(len(rings) - 1):
            for j in range(n):
                k = (j + 1) % n
                self.face(p, (ids[i][j], ids[i][k], ids[i + 1][k], ids[i + 1][j]), (px(i, j), px(i, j + 1), px(i + 1, j + 1), px(i + 1, j)))
        for on, r, sg in ((caps[0], rings[0], 1), (caps[1], rings[-1], -1)):
            if on:
                cs = capsurf or surf
                q = p if SURF[cs][0] == p.sheet else self.part(name, cs)
                pts = [V(v) for v in (r[::-1] if sg > 0 else r)]
                self._fan(q, cs, pts)

    def _fan(self, p, surf, pts):
        """Flat disc (end grain): centre fan with its own vertices, planar UV."""
        c = sum(pts, V()) / len(pts)
        n = (pts[0] - c).cross(pts[1] - c).normalized()
        e = (pts[0] - c).normalized()
        f = n.cross(e)
        rad = max((q - c).length for q in pts)
        x0, y0, x1, y1 = self.rng.choice(SURF[surf][1])
        k = min(15.0, (x1 - x0) / (2 * rad), (y1 - y0) / (2 * rad))
        mx, my = (x0 + x1) / 2, self.u(y0 + k * rad, y1 - k * rad + 1e-6)
        q = [(mx + (v - c).dot(e) * k, my - (v - c).dot(f) * k) for v in pts]
        ids = [self.vert(p, v) for v in pts]
        m = self.vert(p, c)
        for i in range(len(pts)):
            j = (i + 1) % len(pts)
            self.face(p, (m, ids[i], ids[j]), ((mx, my), q[i], q[j]))

    def log(self, name, surf, a, b, r, r1=None, n=12, bow=0.08, caps=(True, True), end="raw", noise=0.035, mid=1):
        """Round log from a to b: 12 sides, smooth, slightly bowed and tapered."""
        a, b = V(a), V(b)
        d = b - a
        z = d.normalized()
        x = z.cross(V((0, 0, 1)))
        if x.length < 0.2:
            x = z.cross(V((1, 0, 0)))
        x.normalize()
        y = z.cross(x)
        r1 = r if r1 is None else r1
        L = d.length
        bx, by, ph = self.u(-1, 1) * min(bow, L * 0.01), self.u(-1, 1) * min(bow, L * 0.01), self.u(0, 6.28)
        lob = [1 + self.u(-noise, noise) for _ in range(n)]
        rings = []
        for i in range(mid + 2):
            t = i / (mid + 1)
            c = a + d * t + (x * bx + y * by) * math.sin(math.pi * t)
            rr = (r + (r1 - r) * t) * (1 + self.u(-noise, noise) * 0.6)
            rings.append([c + (x * math.cos(ph + math.tau * j / n) + y * math.sin(ph + math.tau * j / n)) * rr * lob[j] for j in range(n)])
        capsurf = end if SURF[end][0] == SURF[surf][0] else surf
        self.tube(name, surf, rings, caps, capsurf)

    def lathe(self, name, surf, c, prof, n=14, jit=0.0, caps=(True, True), capsurf=None):
        """Vertical body of revolution, prof = [(z, radius)] upwards, smooth."""
        lob = [1 + self.u(-jit, jit) for _ in range(n)]
        self.tube(name, surf, [[V(c) + V((math.cos(math.tau * j / n) * r * lob[j], math.sin(math.tau * j / n) * r * lob[j], z)) for j in range(n)]
                               for z, r in prof], caps, capsurf)

    def sheet(self, name, surf, o, ex, ez, w, h, out, holes=()):
        """Flat wall or floor panel with rectangular holes, continuous tiling with the period 240 px / density."""
        p = self.part(name, surf)
        x0, y0, _x1, _y1 = SURF[surf][1][0]
        dens = SURF[surf][2]
        per = 240 / dens
        step = per / 2 if per > 8 else per
        o, ex, ez = V(o), V(ex), V(ez)

        def cuts(n, idx):
            s = {0.0, n} | {k * step for k in range(1, math.ceil(n / step)) if k * step < n - 0.3}
            for q in holes:
                s |= {min(n, max(0.0, q[idx])), min(n, max(0.0, q[idx + 1]))}
            s = sorted(s)
            return [v for i, v in enumerate(s) if i == 0 or v - s[i - 1] > 1e-4]
        xs, zs = cuts(w, 0), cuts(h, 2)
        for a, b in zip(xs, xs[1:]):
            for c, d in zip(zs, zs[1:]):
                if any(q[0] < (a + b) / 2 < q[1] and q[2] < (c + d) / 2 < q[3] for q in holes):
                    continue
                ba, bc = math.floor(a / per + 1e-6) * per, math.floor(c / per + 1e-6) * per
                co = [(a, c), (b, c), (b, d), (a, d)]
                pts = [o + ex * s + ez * t for s, t in co]
                px = [(x0 + (s - ba) * dens, y0 + 240 - (t - bc) * dens) for s, t in co]
                if ex.cross(ez).dot(V(out)) < 0:
                    pts, px = pts[::-1], px[::-1]
                self.face(p, [self.vert(p, q) for q in pts], px)

    # ------------------------------------------------------------ straw
    def thatch(self, name, surf, W, L, courses=6, base=0.95, col=0.85, eave=0.45):
        """Thatched slope in the current frame (x along the eave 0..W, y up the slope 0..L, z outwards): thick coat of continuous
        overlapping courses with a soft, shaggy lower lip each; closed verges; no separate tiles."""
        nc = max(2, round(W / col))
        x0, y0, _x1, _y1 = SURF[surf][1][0]
        per = 5                                                                # columns per cell, mirrored at the cell border
        pc = 240 // per
        e = L / courses
        for c in range(courses):
            p = self.part(name, surf)
            lo, hi = c * e - (eave if c == 0 else 0.0), min(L, (c + 1) * e + 0.45)
            b0 = base * (0.0 if c == 0 else 0.72)
            sh, ph, oy = self.rng.randrange(2 * per), self.u(0, 6), self.u(0, 240 - (hi - lo + 2.5) * 6)
            rows = []
            n1 = [0.0] * (nc + 1)
            for i in range(nc + 1):
                n1[i] = 0.16 * math.sin(i * 0.9 + ph) + 0.10 * math.sin(i * 2.3 + 2 * ph) + self.u(-0.10, 0.10)
            for i in range(nc + 1):
                x = W * i / nc
                jag = 0.6 * n1[i] + (0.13 if i % 2 else -0.13)
                dz = 0.45 * n1[i] + (0.05 if i % 2 else -0.05)
                top = base + 0.52 + dz
                prof = [(lo + 0.24, b0), (lo + jag, b0 + 0.45 * (top - b0)), (lo + 0.28 + jag * 0.8, top), (lo + 0.5 * (hi - lo), base + 0.33 + dz * 0.6), (hi, base + 0.02)]
                rows.append([(x, y, z) for y, z in prof])
            ids = [[self.vert(p, q) for q in r] for r in rows]
            # texel rows: the lip is short, the straw runs down the slope
            def px(i, k):
                q = rows[i]
                s = sum((V(q[m + 1]) - V(q[m])).length for m in range(k))
                return (x0 + tri(i + sh, per) * pc, y0 + 240 - min(239.0, max(0.0, oy) + s * (6 if e > 1 else 9)))
            for i in range(nc):
                for k in range(4):
                    self.face(p, (ids[i][k], ids[i + 1][k], ids[i + 1][k + 1], ids[i][k + 1]), (px(i, k), px(i + 1, k), px(i + 1, k + 1), px(i, k + 1)))
            for i, sg in ((0, -1), (nc, 1)):                               # verge
                q = [V(v) + V((sg * 0.015 * (c % 2), 0, 0)) for v in rows[i]]
                f = V((sg, 0, 0))
                ylim = min(L, (c + 1) * e + 0.45)
                lowa, lowb = V((q[0].x, q[0].y, 0)), V((q[0].x, ylim, 0))
                up = V((q[0].x, ylim, base + 0.02))
                self._poly(p, surf, [lowa, lowb, up, q[3]], f, (0, 1, 0))
                self._poly(p, surf, [lowa, q[3], q[2]], f, (0, 1, 0))
                self._poly(p, surf, [lowa, q[2], q[1]], f, (0, 1, 0))
                if b0 > 0:
                    self._poly(p, surf, [lowa, q[1], q[0]], f, (0, 1, 0))

    def ridge(self, name, surf, W, slope, base=0.95, drop=2.0, spar="oakdark"):
        """Ridge roll over the x axis (apex at the origin): a saddle of straw with ragged edges, pinned with hazel spars."""
        p = self.part(name, surf)
        cs, sn = math.cos(slope), math.sin(slope)
        nc = max(2, round(W / 0.85))
        x0, y0, _a, _b = SURF[surf][1][0]
        per = 5
        pc = 240 // per
        rows = []
        for i in range(nc + 1):
            x = -W / 2 + W * i / nc
            q = []
            for sg in (-1, 1):
                jag = 0.22 * math.sin(i * 1.3 + sg) + (0.16 if i % 2 else -0.16) + self.u(-0.1, 0.1)
                side = [(drop + jag * 0.6, base + 0.3), (drop + jag, base + 0.62), (drop * 0.55, base + 0.9), (0.55, base + 0.92)]
                pts = [V((x, sg * (d * cs + h * sn), -d * sn + h * cs)) for d, h in side]
                q += pts if sg < 0 else pts[::-1]
            top = V((x, 0, (base + 0.98) / cs * 0.93 + 0.14 * math.sin(i * 0.8)))
            rows.append(q[:4] + [top] + q[4:])
        ids = [[self.vert(p, v) for v in r] for r in rows]
        m = len(rows[0])
        for i in range(nc):
            for k in range(m - 1):
                def px(a, b):
                    return (x0 + tri(a, per) * pc, y0 + 236 - abs(b - 4) * 14 if b <= 4 else y0 + 236 - (b - 4) * 14)
                self.face(p, (ids[i][k], ids[i + 1][k], ids[i + 1][k + 1], ids[i][k + 1]), (px(i, k), px(i + 1, k), px(i + 1, k + 1), px(i, k + 1)))
        for i, sg in ((0, -1), (nc, 1)):
            r = rows[i]
            c = V((r[0].x, 0, base * 0.5))
            for k in range(m - 1):
                self._poly(p, surf, [c, r[k], r[k + 1]], V((sg, 0, 0)))
        for sg in (-1, 1):                                                  # long ligger rods and crossing spars
            def on(d, h, x):
                return V((x, sg * (d * cs + h * sn), -d * sn + h * cs))
            for d in (0.7, drop * 0.8):
                self.rod(name, spar, on(d, base + 0.95, -W / 2 + 0.1), on(d, base + 0.95 - (0.12 if d > 1 else 0), W / 2 - 0.1), 0.09)
            k = max(3, round(W / 2.6))
            for i in range(k):
                xa, xb = -W / 2 + W * i / k, -W / 2 + W * (i + 1) / k
                self.rod(name, spar, on(0.7, base + 1.0, xa + 0.15), on(drop * 0.8, base + 0.9, xb - 0.15), 0.07)

    def rod(self, name, surf, a, b, r):
        """Thin 4-sided stick without caps."""
        a, b = V(a), V(b)
        z = (b - a).normalized()
        x = z.cross(V((0, 0, 1)))
        x = (x if x.length > 0.1 else z.cross(V((1, 0, 0)))).normalized()
        y = z.cross(x)
        off = [(x + y) * r, (y - x) * r, (-x - y) * r, (x - y) * r]
        p = self.part(name, surf)
        for i in range(4):
            j = (i + 1) % 4
            self._poly(p, surf, [a + off[i], a + off[j], b + off[j], b + off[i]], off[i] + off[j], z)

    def straws(self, name, surf, spots, ln=(0.7, 1.6), w=0.07, flat=False, n=1):
        """Loose straw or grass blades as thin upright triangles; spots = [(x, y, z)]."""
        for x, y, z in spots:
            for _ in range(n):
                p = self.part(name, surf)
                a, L = self.u(0, math.tau), self.u(*ln)
                d = V((math.cos(a), math.sin(a), 0))
                s = V((-d.y, d.x, 0)) * w
                q = V((x + self.u(-.25, .25), y + self.u(-.25, .25), z))
                tip = q + (d * L + V((0, 0, 0.12)) if flat else d * L * 0.45 + V((0, 0, L)))
                self._poly(p, surf, [q - s, q + s, tip], V((0, 0, 1)) if flat else V((d.x, d.y, 0.2)) * -1, tip - q)

    def mound(self, name, surf, c, rx, ry, h, n=14, rings=3, edge=0.03, seed=0.0):
        """Low irregular heap (straw on a floor, hay on a cart), open underside."""
        p = self.part(name, surf)
        lob = [1 + 0.16 * math.sin(3 * math.tau * j / n + seed) + self.u(-0.1, 0.1) for j in range(n)]
        top = self.vert(p, (c[0], c[1], c[2] + h))

        def px(ids):
            """Random window and direction per face: scattered straw."""
            a = self.u(-0.9, 0.9)
            cs, sn = math.cos(a), math.sin(a)
            q = [p.co[i] for i in ids]
            A, B = [v.x * cs + v.y * sn for v in q], [v.y * cs - v.x * sn for v in q]
            f = self.rect_px(surf, max(A) - min(A), max(B) - min(B))
            return [f(x - min(A), y - min(B)) for x, y in zip(A, B)]
        prev = None
        for i in range(1, rings + 1):
            t = i / rings
            ids = [self.vert(p, (c[0] + math.cos(math.tau * j / n) * rx * lob[j] * t, c[1] + math.sin(math.tau * j / n) * ry * lob[j] * t,
                                 c[2] + (edge if i == rings else max(edge, h * (1 - t ** 2.2) * self.u(0.85, 1.12))))) for j in range(n)]
            for j in range(n):
                m = (j + 1) % n
                q = (top, ids[j], ids[m]) if prev is None else (prev[j], ids[j], ids[m], prev[m])
                self.face(p, q, px(q))
            prev = ids

    # ------------------------------------------------------------ output
    def tris(self):
        return sum(len(f[0]) - 2 for p in self.parts.values() for f in p.faces)

    def shift(self, d):
        for p in self.parts.values():
            p.co = [q + V(d) for q in p.co]

    def bounds(self):
        pts = [q for p in self.parts.values() for q in p.co]
        return V([min(q[i] for q in pts) for i in range(3)]), V([max(q[i] for q in pts) for i in range(3)])

    def chunks(self):
        """(name, sheet, faces) with at most LIMIT triangles, cut only between primitives."""
        out = []
        for (name, sheet), p in self.parts.items():
            total = sum(len(f[0]) - 2 for f in p.faces)
            starts = sorted(set(p.starts)) + [len(p.faces)]
            want = total / math.ceil(total / (LIMIT * 0.94)) if total > LIMIT else total
            packs, cur, n = [], [], 0
            for a, b in zip(starts, starts[1:]):
                g = p.faces[a:b]
                t = sum(len(f[0]) - 2 for f in g)
                if cur and n + t > min(LIMIT, want * 1.04 + 8):
                    packs.append(cur)
                    cur, n = [], 0
                cur, n = cur + g, n + t
            if cur:
                packs.append(cur)
            for i, g in enumerate(packs, 1):
                out.append((name + (f" {i}" if len(packs) > 1 else ""), p, g))
        return out

    def emit(self, b, reach=3.0, floor=0.5):
        """Write the meshes (metres) into the gv_lib build `b`."""
        made = []
        for name, p, faces in self.chunks():
            bm = bmesh.new()
            uv = bm.loops.layers.uv.new("UVMap")
            vm = {}
            for idx, q in faces:
                for i in idx:
                    if i not in vm:
                        vm[i] = bm.verts.new(p.co[i])
                f = bm.faces.new([vm[i] for i in idx])
                f.smooth = True
                for lp, t in zip(f.loops, q):
                    lp[uv].uv = t
            bm.normal_update()
            made.append((name, p, bm))
        IM._ao([x[2] for x in made], reach, floor)
        both = {n for n, _p, _b in made if sum(m[0] == n for m in made) > 1}
        for name, p, bm in made:
            col = bm.loops.layers.float_color["Col"]
            for v in bm.verts:
                k = sum(lp[col][0] for lp in v.link_loops) / len(v.link_loops)
                for lp in v.link_loops:
                    lp[col] = (k, k, k, 1.0)
            bm.transform(Matrix.Scale(STUD, 4))
            label = f"{name} {p.sheet}" if name in both else name
            me = bpy.data.meshes.new(f"{b.a.name} | {label}")
            bm.to_mesh(me)
            bm.free()
            me.materials.append(ST.Sheet(SHEET_KEY[p.sheet], False).material())
            o = bpy.data.objects.new(me.name, me)
            b.a.collection.objects.link(o)
            o.parent = b.a.root
            o.matrix_parent_inverse = Matrix.Identity(4)
            b.a.objects.append(o)
            b.module(label, [o], (0, 0, 0), (1, 1, 1), "structure")
