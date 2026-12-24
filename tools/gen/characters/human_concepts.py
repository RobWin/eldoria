"""CONCEPT sheets, not part of the kit: ten helmets, four slim armour styles and a wear study to choose from.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_concepts.py -- [--only SHEETS] [--threads N] [--size K] [--samples N]

SHEETS: helmets, details, styles, wear, compare, pose. Output: assets/previews/armour-concepts/ (not in git).

Nothing here is QA'd or exported. The kit modules are imported read-only; the slimmer body exists in this process only.
Designs are original. Geometry is in Roblox part-local studs like the kit (left limbs built, right ones mirrored), so
hb.assemble poses it. phi = angle round a piece: 0 = front, + = +X (the character's right).
"""
import argparse
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import human_armour as ha  # noqa: E402
import human_bandit as hbn  # noqa: E402
import human_body as hb  # noqa: E402
import human_people as hp  # noqa: E402
import orc_body as orc  # noqa: E402

OUT = hp.REPO / "assets" / "previews" / "armour-concepts"
PI, TAU = math.pi, math.tau
SIDE = PI / 2

cc.PALETTE.update({f"C_{k}": v for k, v in {
    "Steel": ((150, 160, 176), 0.72, 0.30), "SteelDark": ((78, 86, 100), 0.6, 0.42),
    "Gold": ((204, 146, 54), 0.7, 0.30), "Blue": ((28, 58, 148), 0.0, 0.85), "BlueDark": ((16, 34, 92), 0.0, 0.85),
    "Red": ((158, 26, 28), 0.0, 0.85), "RedDark": ((96, 16, 20), 0.0, 0.9), "Cream": ((226, 214, 186), 0.0, 0.9),
    "Worn": ((112, 112, 112), 0.5, 0.50), "WornDark": ((74, 72, 70), 0.4, 0.62),
    "Battered": ((96, 92, 88), 0.4, 0.66), "BatteredDark": ((52, 48, 46), 0.3, 0.75),
    "Stain": ((98, 82, 68), 0.3, 0.75), "Rust": ((104, 62, 38), 0.05, 0.9), "RustDark": ((66, 40, 28), 0.0, 0.95), "Scratch": ((150, 152, 156), 0.6, 0.4),
    "Tarnish": ((142, 112, 60), 0.4, 0.6), "TarnishDark": ((86, 70, 44), 0.25, 0.75),
    "Iron": ((74, 76, 86), 0.65, 0.36), "IronDark": ((30, 31, 36), 0.5, 0.5), "IronEdge": ((134, 136, 146), 0.7, 0.32),
    "OldGold": ((168, 120, 54), 0.6, 0.40), "Bronze": ((178, 112, 52), 0.65, 0.33),
    "BronzeLight": ((226, 172, 88), 0.65, 0.28), "BronzeDark": ((96, 60, 34), 0.5, 0.5),
    "Verdigris": ((84, 108, 88), 0.15, 0.8), "Mail": ((92, 97, 107), 0.55, 0.42),
    "MailDark": ((62, 66, 75), 0.5, 0.5), "Quilt": ((132, 108, 74), 0.0, 0.92), "QuiltDark": ((92, 74, 50), 0.0, 0.95),
    "Leather": ((104, 62, 36), 0.0, 0.7), "LeatherDark": ((54, 34, 24), 0.0, 0.75), "Suit": ((44, 46, 54), 0.0, 0.9),
    "Void": ((5, 5, 7), 0.0, 1.0), "Horn": ((70, 58, 50), 0.0, 0.5), "HornTip": ((206, 190, 156), 0.0, 0.45),
    "Fur": ((58, 48, 42), 0.0, 1.0), "FurLight": ((96, 82, 70), 0.0, 1.0), "Wood": ((150, 112, 70), 0.0, 0.8),
    "BlackCloth": ((44, 16, 20), 0.0, 0.95), "Gem": ((190, 24, 34), 0.1, 0.15), "Ember_Neon": ((255, 74, 20), 0.0, 0.4), "Text_Neon": ((190, 196, 206), 0.0, 1.0),
    "Note_Neon": ((130, 104, 58), 0.0, 1.0),
}.items()})


# --------------------------------------------------------------------------- geometry helpers
def mono(keys, x):
    """Smooth interpolation through rows (x, v1, v2, ...) without overshoot."""
    if x <= keys[0][0]:
        return keys[0][1:]
    if x >= keys[-1][0]:
        return keys[-1][1:]
    n = len(keys)
    i = next(k for k in range(n - 1) if x <= keys[k + 1][0])
    h = keys[i + 1][0] - keys[i][0]
    u = (x - keys[i][0]) / h
    out = []
    for c in range(1, len(keys[0])):
        d = [(keys[k + 1][c] - keys[k][c]) / (keys[k + 1][0] - keys[k][0]) for k in range(n - 1)]

        def slope(k):
            if k in (0, n - 1):
                return d[min(k, n - 2)]
            return 0.0 if d[k - 1] * d[k] <= 0 else 2 * d[k - 1] * d[k] / (d[k - 1] + d[k])
        a, b = keys[i][c], keys[i + 1][c]
        out.append(a * (1 + 2 * u) * (1 - u) ** 2 + b * u * u * (3 - 2 * u) + h * slope(i) * u * (1 - u) ** 2
                   - h * slope(i + 1) * u * u * (1 - u))
    return out


def lin(keys, x):
    return hp.interp(keys, x)


def by_phi(*keys):
    """Height as a function of |phi| from (phi, y) keys, eased."""
    return lambda p: mono(keys, abs(math.remainder(p, TAU)))[0]


def tent(x, half):
    return max(0.0, 1 - abs(x) / half)


def gs(x, s):
    return math.exp(-(x / s) ** 2)


def fill(marks, step=0.2):
    marks = sorted(set(marks))
    out = []
    for a, b in zip(marks, marks[1:]):
        n = max(1, math.ceil((b - a) / step - 1e-6))
        out += [a + (b - a) * k / n for k in range(n)]
    return out + [marks[-1]]


def sym(*marks):
    return [s * v for v in marks for s in (-1, 1)]


def around(*marks, step=0.2):
    """Columns of a closed piece, with grid lines exactly at +-marks."""
    return fill([-PI, 0.0, PI, *sym(*marks)], step)[:-1]


def arc(half, *marks, step=0.2, mid=0.0):
    return [mid + p for p in fill([0.0, *sym(half, *marks)], step)]


def rise(lo, hi, n):
    """Rows of a dome, dense towards the top."""
    return [lo + (hi - lo) * math.sin(SIDE * k / n) for k in range(1, n + 1)]


def curve(pts, n):
    """n + 1 points on a Catmull-Rom curve; also resamples numbers."""
    pts = [Vector(p) for p in pts]
    p = [2 * pts[0] - pts[1], *pts, 2 * pts[-1] - pts[-2]]
    out = []
    for k in range(n + 1):
        t = k / n * (len(pts) - 1)
        i = min(int(t), len(pts) - 2)
        u = t - i
        a, b, c, d = p[i:i + 4]
        out.append(0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u ** 3))
    return out


def along(vals, n):
    return [lin([(i / (len(vals) - 1), v) for i, v in enumerate(vals)], k / n) for k in range(n + 1)]


class Hull:
    """A smooth surface round a vertical axis: rows (y, half width, front depth, back depth), optional dome
    (spring line, top, p, q, lean back) and a free warp(point, phi, y)."""

    def __init__(self, prof, dome=None, e=2.2, warp=None, keel=0.0, cx=0.0):
        self.prof, self.dome, self.e, self.warp, self.keel, self.cx = prof, dome, e, warp, keel, cx

    def raw(self, phi, y):
        rx, zf, zb = mono(self.prof, y)
        s, c = math.sin(phi), math.cos(phi)
        return Vector((self.cx + rx * orc._se(s, self.e), y, -(zf if c >= 0 else zb) * orc._se(c, self.e)))

    def pos(self, phi, y):
        phi = math.remainder(phi, TAU)
        if self.dome and y > self.dome[0]:
            spring, top, p, q, lean = self.dome
            k = min(1.0, (y - spring) / (top - spring))
            v = self.raw(phi, spring)
            f = max(0.0, 1 - k ** p) ** q
            v = Vector((self.cx + (v.x - self.cx) * f, y, v.z * f + lean * k * k))
        else:
            v = self.raw(phi, y)
        if self.keel:
            v.z -= self.keel * tent(phi, 0.55) * max(0.0, -v.z) / 0.6
        return self.warp(v, phi, y) if self.warp else v

    def normal(self, phi, y):
        d = 0.02
        dp = self.pos(phi + d, y) - self.pos(phi - d, y)
        dy = self.pos(phi, y + d) - self.pos(phi, y - d)
        n = dy.cross(dp)
        return n.normalized() if n.length > 1e-7 else Vector((0, 1, 0))

    def at(self, phi, y, lift=0.0):
        return self.pos(phi, y) + self.normal(phi, y) * lift

    def path(self, pts, lift=0.0):
        return [(self.at(p, y, lift), self.normal(p, y)) for p, y in pts]


class Fit(Hull):
    """A hull sampled tight round body meshes, hollows bridged; shape(phi, y) = forged relief on top."""

    def __init__(self, geos, y0, y1, shape=None, dome=None, axis=None, passes=2, ny=26, np=48, warp=None):
        super().__init__(None, dome=dome, warp=warp)
        self.trees = [t for g in geos for t in orc.Solid(g).trees]
        self.y0, self.y1, self.ny, self.np, self.shape = y0, y1, ny, np, shape
        self.axis = axis or (lambda y: (0.0, 0.0))
        r = [[self.ray(TAU * i / np, y0 + (y1 - y0) * j / ny) for i in range(np)] for j in range(ny + 1)]
        for _ in range(passes):
            old = [list(row) for row in r]
            for j in range(ny + 1):
                for i in range(np):
                    mean = (old[j][i - 1] + old[j][(i + 1) % np] + old[max(j - 1, 0)][i] + old[min(j + 1, ny)][i]) / 4
                    r[j][i] = max(old[j][i], mean)
        self.r = r

    def ray(self, phi, y):
        cx, cz = self.axis(y)
        d = Vector((math.sin(phi), 0.0, -math.cos(phi)))
        o = Vector((cx, y, cz))
        best = 0.03
        for t in self.trees:
            hit = t.ray_cast(o + d * 4.0, -d, 4.0)[0]
            if hit is not None:
                best = max(best, (hit - o).dot(d))
        return best

    def raw(self, phi, y):
        u = (phi % TAU) / TAU * self.np
        v = min(max((y - self.y0) / (self.y1 - self.y0), 0.0), 1.0) * self.ny
        i, j = int(u) % self.np, min(int(v), self.ny - 1)
        a, b, k = u - int(u), v - j, (int(u) + 1) % self.np
        r = ((self.r[j][i] * (1 - a) + self.r[j][k] * a) * (1 - b) + (self.r[j + 1][i] * (1 - a) + self.r[j + 1][k] * a) * b)
        if self.shape:
            r += self.shape(math.remainder(phi, TAU), y)
        cx, cz = self.axis(y)
        self.cx = cx
        return Vector((cx + r * math.sin(phi), y, cz - r * math.cos(phi)))


def shell(g, h, phis, rowf, mat, th=0.03, lift=0.0, closed=True, hole=None, hi=None):
    """Thick plate over a hull: columns phis, rows rowf(phi) (or lower edge, upper edge, count as rowf, hi)."""
    if hi is not None:
        lo_, hi_, n = rowf, *hi

        def rowf(p):
            a, b = lo_(p) if callable(lo_) else lo_, hi_(p) if callable(hi_) else hi_
            return [a + (b - a) * k / n for k in range(n + 1)]
    ys = [rowf(p) for p in phis]
    n = len(phis)

    def middle(i):
        return (phis[i] + (phis[(i + 1) % n] if i + 1 < n else phis[0] + TAU)) / 2
    lift_ = lift if callable(lift) else lambda p, y: lift
    hbn.grid_shell(g, n if closed else n - 1, len(ys[0]) - 1, closed,
                   lambda i, j: h.at(phis[i], ys[i][j], lift_(phis[i], ys[i][j]) + th),
                   lambda i, j: h.at(phis[i], ys[i][j], lift_(phis[i], ys[i][j])),
                   (lambda i, j: not hole(middle(i), j)) if hole else None,
                   (lambda i, j: mat(middle(i), j)) if callable(mat) else mat)
    return ys


def strip(g, path, width, mat, hi=0.022, lo=-0.02, closed=False, edge=None):
    """Raised, chamfered band along a path of (point, normal)."""
    n = len(path)
    w = width if isinstance(width, list) else [width] * n

    def at(i, x, y):
        p, nrm = path[i]
        t = path[(i + 1) % n if closed else min(i + 1, n - 1)][0] - path[i - 1 if closed else max(i - 1, 0)][0]
        side = nrm.cross(t)
        side = side.normalized() if side.length > 1e-7 else Vector((1, 0, 0))
        return p + side * (x * w[i] / 2) + nrm * y
    edge = edge or mat
    ha.band(g, at, n, closed, [(-1, lo), (-1, hi * 0.55), (-0.62, hi), (0.62, hi), (1, hi * 0.55), (1, lo)],
            [mat, edge, mat, edge, mat, mat])


def rim(g, h, phis, rowf, mat, width=0.05, lift=0.03, hi=0.018, closed=True, up=0.0):
    strip(g, h.path([(p, rowf(p) + up) for p in phis], lift), width, mat, hi=hi, closed=closed)


def leaf(g, pts, widths, nrm, th, mat, n=8, mat2=None):
    """A blade: lens section with a centre ridge, along a curve. nrm: normal of the flat side."""
    c = curve(pts, n)
    w = along(widths, n)
    big = max(w)
    nrm = Vector(nrm)

    def at(i, x, y):
        t = c[min(i + 1, n)] - c[max(i - 1, 0)]
        side = nrm.cross(t).normalized()
        up = t.cross(side).normalized()
        return c[i] + side * (x * w[i]) + up * (y * th * (0.25 + 0.75 * w[i] / big))
    ha.band(g, at, n + 1, False, [(1, 0), (0, 1), (-1, 0), (0, -1)], [mat, mat2 or mat, mat, mat2 or mat])


def horn(g, pts, r0, r1, mat, tip=None, ridges=0, n=16, segs=8, flat=1.0):
    c = curve(pts, n)
    rad = [(r0 + (r1 - r0) * (k / n) ** 0.85) * (1 + (0.09 if ridges and k % 2 and k < ridges else 0.0)) for k in range(n + 1)]
    cut = round(n * 0.68) if tip else n
    hb.sweep(g, c[:cut + 1], rad[:cut + 1], mat, segs=segs, flat=flat)
    if tip:
        hb.sweep(g, c[cut:], [r * 0.97 for r in rad[cut:]], tip, segs=segs, flat=flat)


def both(g, fn):
    s = orc.Geo()
    fn(s)
    merge(g, s)
    merge(g, s.mirrored_x())


def merge(g, *others):
    for o in others:
        base, f0 = len(g.verts), len(g.faces)
        g.verts += o.verts
        g.faces += [[base + i for i in f] for f in o.faces]
        g.mats += o.mats
        g.islands += [(a + f0, b + f0) for a, b in o.islands]
    return g


def tinted(g, table):
    g.mats = [table.get(m, m) for m in g.mats]
    return g


def dot(g, p, r, mat, squash=1.0):
    orc.ellipsoid(g, p, (r, r * squash, r), mat, u=6, v=4)


def hole_dots(g, h, spots, r=0.02, lift=0.03):
    """Breathing holes: flat dark studs, both sides."""
    for p, y in spots:
        for s in (-1, 1):
            c, n = h.at(s * p, y, lift), h.normal(s * p, y)
            m = orc.aligned(n)
            part = orc.Geo()
            orc.ellipsoid(part, (0, 0, 0), (r, 0.007, r), "C_Void", u=8, v=3)
            part.verts = [m @ v + c for v in part.verts]
            merge(g, part)


def midline(h, y0, y1, n=10, top=None):
    """Path over the head: up the front from y0, over the crown, down the back to y1."""
    top = top or h.dome[1]
    front = [(0.0, y0 + (top - y0) * math.sin(SIDE * k / n)) for k in range(n)]
    back = [(PI, y1 + (top - y1) * math.sin(SIDE * k / n)) for k in range(n - 1, -1, -1)]
    return [*h.path(front), (h.pos(0, top), Vector((0, 1, 0))), *h.path(back)]


def across(h, y0, n=10):
    top = h.dome[1]
    side = [y0 + (top - y0) * math.sin(SIDE * k / n) for k in range(n)]
    return [*h.path([(-SIDE, y) for y in side]), (h.pos(0, top), Vector((0, 1, 0))),
            *h.path([(SIDE, y) for y in reversed(side)])]


def resample(path, n):
    """Evenly spaced (point, normal) stations along a path."""
    d = [0.0]
    for a, b in zip(path, path[1:]):
        d.append(d[-1] + (b[0] - a[0]).length)
    out = []
    for k in range(n):
        x = d[-1] * k / (n - 1)
        i = next(j for j in range(len(d) - 1) if x <= d[j + 1] + 1e-9)
        u = (x - d[i]) / max(d[i + 1] - d[i], 1e-9)
        out.append((path[i][0].lerp(path[i + 1][0], u), path[i][1].lerp(path[i + 1][1], u).normalized()))
    return out


def plume(g, path, height, mats, n=34, thick=0.055, lean=0.0, holder=None, base=0.03):
    """Horsehair comb: overlapping tapered tufts on a crest line, tips serrated. height(k 0..1)."""
    st = resample(path, n)
    step = (st[1][0] - st[0][0]).length
    if holder:
        strip(g, st, 0.13, holder, hi=base + 0.02, lo=-0.04)
    for i, (p, nrm) in enumerate(st):
        t = (st[min(i + 1, n - 1)][0] - st[max(i - 1, 0)][0]).normalized()
        k = i / (n - 1)
        long = height(k) * (1.0 + 0.045 * (-1) ** i + 0.03 * math.sin(i * 2.7))
        up = (nrm + t * lean).normalized()
        a = p + nrm * base
        lateral = t.cross(nrm)
        leaf(g, [a - up * 0.03, a + up * long * 0.55, a + up * long], [step * 0.75, step * 1.35, step * 0.35], lateral,
             thick, mats[i % len(mats)], n=4)


def tail(g, pts, spread, mats, n=26, r=0.034):
    """A hanging horse tail: strands fanning out of one socket."""
    for i in range(n):
        a, k = i * 2.399, math.sqrt((i + 0.5) / n)
        off = Vector((math.cos(a) * k, 0, math.sin(a) * k))
        m = len(pts) - 1
        c = [Vector(p) + off * spread * (0.25 + 0.75 * math.sin(PI * min(1.0, j / m * 0.62))) for j, p in enumerate(pts)]
        c[-1] += Vector((0, 0.10 * math.sin(i * 1.7), 0))
        hb.sweep(g, curve(c, 9), along([r, r * 1.35, r * 1.2, r * 0.9, 0.006], 9), mats[i % len(mats)], segs=4)


def cloth(g, columns, mat, th=0.018):
    """Double-sided sheet from columns of points (each top to bottom); mat may be a function of the cell."""
    nu, nv = len(columns), len(columns[0])

    def nrm(i, j):
        a = columns[min(i + 1, nu - 1)][j] - columns[max(i - 1, 0)][j]
        b = columns[i][min(j + 1, nv - 1)] - columns[i][max(j - 1, 0)]
        n = a.cross(b)
        return n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
    hbn.grid_shell(g, nu - 1, nv - 1, False, lambda i, j: columns[i][j] + nrm(i, j) * th / 2,
                   lambda i, j: columns[i][j] - nrm(i, j) * th / 2, None, mat)


def mail(g, h, phis, lo, hi, rows, closed=True, hole=None, lift=0.0, colours=("C_Mail", "C_MailDark")):
    """Mail reads through a fine two-tone weave and a dagged hem."""
    idx = {round(p, 5): i for i, p in enumerate(phis)}
    lo_ = lo if callable(lo) else lambda p: lo

    def low(p):
        return lo_(p) - (0.045 if idx[round(p, 5)] % 2 else 0.0)

    def weave(p, j):
        i = min(range(len(phis)), key=lambda k: abs(phis[k] - p + 0.02))
        return colours[(i + j) % 2]
    shell(g, h, phis, low, weave, th=0.02, lift=lambda p, y: lift + 0.010 * math.sin(y * 71), closed=closed, hole=hole,
          hi=(hi, rows))


# --------------------------------------------------------------------------- ten helmets (Head frame)
def collar(g, mats=("C_Mail", "C_MailDark"), edge="C_SteelDark"):
    """Neck of the helmet bust in the sheets, not part of a helmet."""
    h = Hull([(-1.02, 0.80, 0.50, 0.54), (-0.86, 0.68, 0.46, 0.50), (-0.70, 0.40, 0.38, 0.40), (-0.42, 0.33, 0.34, 0.36)])
    mail(g, h, around(step=0.09), -1.0, -0.42, 12, colours=mats)
    rim(g, h, around(step=0.2), lambda p: -0.99, edge, width=0.07, lift=0.02)


def eyes_glow(g, h, lo, hi, a, b, mat="C_Ember_Neon", depth=-0.012):
    for s in (-1, 1):
        ps = [a + (b - a) * k / 6 for k in range(7)]
        strip(g, h.path([(s * p, (lo(p) + hi(p)) / 2) for p in ps], depth), 0.030, mat, hi=0.004, lo=-0.012)


def great_helm(m):
    g = orc.Geo()
    h = Hull([(-0.62, 0.45, 0.50, 0.46), (-0.15, 0.535, 0.60, 0.555), (0.20, 0.56, 0.62, 0.58), (0.44, 0.52, 0.57, 0.54)],
             dome=(0.44, 0.80, 1.25, 0.8, 0.02), e=2.35, keel=0.09)
    lo = by_phi((0, -0.66), (0.7, -0.50), (1.6, -0.44), (PI, -0.42))
    ph = around(0.09, 0.80, step=0.17)

    def rows(p):
        return [lo(p), -0.25, 0.0, 0.085, 0.15, 0.30, 0.44, *rise(0.44, 0.799, 5)]
    shell(g, h, ph, rows, m["a"], hole=lambda p, j: j == 3 and 0.09 < abs(p) < 0.80)
    rim(g, h, ph, lo, m["b"], width=0.07, up=0.03)
    for y, w in ((0.052, 0.055), (0.183, 0.055)):  # the cross: slit framed by two bars, one long upright
        strip(g, h.path([(p, y) for p in arc(0.95, step=0.12)], 0.03), w, m["b"], hi=0.03)
    for s in (-1, 1):
        strip(g, h.path([(s * 0.95, 0.03), (s * 0.95, 0.205)], 0.03), 0.06, m["b"], hi=0.034)
    y_ = [0.40 - 1.02 * k / 10 for k in range(11)]
    strip(g, h.path([(0, y) for y in y_], 0.03), [0.10] * 9 + [0.13, 0.16], m["b"], hi=0.034)
    hole_dots(g, h, [(0.26 + 0.13 * i + 0.05 * (j % 2), -0.10 - 0.09 * j) for j in range(4) for i in range(4 - j // 2)], 0.021)
    for s in (-1, 1):  # riveted seams and bands
        for a in (1.35, 2.35):
            strip(g, h.path([(s * a, 0.34 - 0.80 * k / 6) for k in range(7)], 0.028), 0.075, m["d"], hi=0.02)
            for k in range(6):
                dot(g, h.at(s * a, 0.28 - 0.13 * k, 0.05), 0.022, m["b"])
    strip(g, h.path([(p, 0.40) for p in around(step=0.2)], 0.035), 0.13, m["b"], hi=0.035, closed=True)
    for i in range(12):  # crest: a ring of spear leaves, tallest in front
        p = TAU * i / 12
        tall = (0.62 if i == 0 else 0.44 if i % 2 == 0 else 0.25) * (1 if i in (0, 1, 11) else 0.92)
        a, n = h.at(p, 0.42, 0.045), Vector((math.sin(p), 0, -math.cos(p)))
        leaf(g, [a - Vector((0, 0.06, 0)), a + Vector((0, tall * 0.35, 0)) + n * 0.05, a + Vector((0, tall * 0.7, 0)) + n * 0.10,
                 a + Vector((0, tall, 0)) + n * 0.10], [0.085, 0.045, 0.10, 0.06, 0.004], n, 0.030, m["b"], n=9)
        dot(g, h.at(p, 0.40, 0.075), 0.034, "C_Gem" if i % 2 == 0 else m["a"])
    for s, x in ((-1, 0.17), (0, 0.0), (1, -0.17)):  # cloth mantling down the back
        leaf(g, [(x * 0.5, 0.62, 0.30), (x, 0.60, 0.62), (x * 1.4, 0.25, 0.80), (x * 1.8, -0.25, 0.78 + 0.07 * s),
                 (x * 2.2, -0.78, 0.98)], [0.08, 0.13, 0.15, 0.17, 0.02], (0, 0.3, 1), 0.035, m["c"] if s else m["c2"], n=12)
    return g


def flutes(g, h, mat, phis, y0, y1, width=0.05, bend=0.0):
    """Forged fluting: thin dark ridges running up the skull, both sides."""
    for p in phis:
        for s in (-1, 1):
            pts = [(s * (p + bend * k / 8), y0 + (y1 - y0) * math.sin(SIDE * k / 8)) for k in range(9)]
            strip(g, h.path(pts, 0.028), along([0.006, width, width * 0.7, 0.006], 8), mat, hi=0.022)


def bascinet(m):
    g = orc.Geo()
    skull = Hull([(-0.36, 0.50, 0.54, 0.54), (0.10, 0.545, 0.575, 0.585), (0.2, 0.545, 0.57, 0.585)],
                 dome=(0.18, 1.10, 1.45, 0.80, 0.30), keel=0.04)
    lo = by_phi((0, 0.24), (0.9, 0.20), (1.25, -0.22), (1.7, -0.36), (PI, -0.38))
    shell(g, skull, around(step=0.18), lambda p: [lo(p), *[lo(p) + (0.24 - lo(p)) * k / 3 + 0.01 for k in (1, 2, 3)],
                                                 *rise(0.25, 1.099, 8)], m["a"])
    rim(g, skull, around(step=0.18), lo, m["b"], width=0.06, up=0.02)
    strip(g, midline(skull, 0.30, -0.30, 9), 0.06, m["b"], hi=0.06)
    flutes(g, skull, m["d"], (0.45, 0.9, 1.35, 1.8, 2.25, 2.7), 0.32, 0.97)

    def beak(v, p, y):
        k = max(0.0, 1 - math.hypot(math.sin(p) * 1.02, (y + 0.10) / (0.52 if y > -0.10 else 0.40))) if abs(p) < SIDE else 0.0
        return v + Vector((0, -0.10 * k, -0.74 * k ** 0.92))
    vis = Hull([(-0.52, 0.42, 0.44, 0.4), (-0.25, 0.545, 0.56, 0.5), (0.10, 0.60, 0.63, 0.6), (0.40, 0.575, 0.60, 0.6)], warp=beak)
    ph = arc(1.52, 0.05, 0.10, 0.16, 0.86, step=0.13)

    def edge(p):
        return -0.50 + 0.17 * (abs(p) / 1.52) ** 2

    def top(p):
        return 0.40 - 0.20 * (abs(p) / 1.52) ** 2

    def rows(p):
        a, b = edge(p), top(p)
        s = 0.17 - 0.03 * abs(p)
        return [a, a + 0.12, -0.20, -0.10, 0.0, 0.08, s, s + 0.045, (s + b) / 2 + 0.03, b]
    shell(g, vis, ph, rows, m["a"], closed=False, hole=lambda p, j: j == 6 and 0.10 < abs(p) < 0.86)
    for f in (edge, top):
        rim(g, vis, ph, f, m["b"], width=0.055, closed=False)
    for s in (-1, 1):  # brow bar over each slit
        strip(g, vis.path([(s * (0.06 + 0.9 * k / 8), 0.245 - 0.027 * k / 8) for k in range(9)], 0.03), 0.05, m["b"], hi=0.045)
    strip(g, vis.path([(0, 0.38 - 0.84 * k / 14) for k in range(15)], 0.028), 0.035, m["b"], hi=0.02)
    hole_dots(g, vis, [(0.24 + 0.12 * i + 0.06 * (j % 2), 0.05 - 0.085 * j) for j in range(5) for i in range(4 - (j > 1))], 0.022)
    for s in (-1, 1):  # chased rays on the cheeks, running into the beak
        for k in range(4):
            pts = [(s * (1.28 - 0.05 * k), 0.02 - 0.10 * k), (s * (1.02 - 0.03 * k), -0.01 - 0.09 * k), (s * (0.80 - 0.02 * k), -0.05 - 0.075 * k)]
            leaf(g, [vis.at(p, y, 0.03) for p, y in pts], [0.03, 0.028, 0.003], vis.normal(*pts[1]), 0.018, m["b"], n=5)
    for s in (-1, 1):  # visor pivots
        c = vis.at(s * 1.42, 0.10, 0.04)
        orc.ellipsoid(g, c, (0.05, 0.11, 0.11), m["b"], u=10, v=6)
        orc.ellipsoid(g, c + Vector((s * 0.04, 0, 0)), (0.035, 0.05, 0.05), m["a"], u=8, v=4)
    cape = Hull([(-1.06, 0.92, 0.60, 0.66), (-0.86, 0.80, 0.55, 0.62), (-0.62, 0.56, 0.50, 0.57), (-0.24, 0.56, 0.54, 0.60)])
    mail(g, cape, around(step=0.085), lambda p: -1.0 - 0.08 * math.cos(p) ** 2, lambda p: -0.26, 16)
    strip(g, cape.path([(p, -0.30) for p in around(1.3, step=0.2)], 0.02), 0.07, m["b"], hi=0.02, closed=True)
    return g


def sallet(m):
    g = orc.Geo()

    def flare(v, p, y):
        k = max(0.0, 0.18 - y) / 0.5
        b = max(0.0, -math.cos(p)) ** 1.5
        return Vector((v.x * (1 - 0.42 * min(k, 1.2) * b), v.y - 0.05 * k * b, v.z + 1.15 * k ** 1.25 * b))
    h = Hull([(-0.36, 0.56, 0.60, 0.56), (0.10, 0.56, 0.62, 0.585), (0.24, 0.555, 0.61, 0.585)],
             dome=(0.24, 0.78, 2.0, 0.55, 0.10), warp=flare, keel=0.07)
    lo = by_phi((0, -0.06), (0.9, -0.05), (1.5, -0.12), (2.3, -0.27), (PI, -0.36))
    ph = around(0.05, 1.0, step=0.16)

    def slit(p):
        return 0.125 + 0.03 * min(abs(p), 1.2)

    def rows(p):
        s = slit(p)
        return [lo(p), (lo(p) + s) / 2, s, s + 0.055, 0.29, *rise(0.29, 0.779, 6)]
    shell(g, h, ph, rows, m["a"], hole=lambda p, j: j == 2 and 0.05 < abs(p) < 1.0)
    rim(g, h, ph, lo, m["b"], width=0.065, up=0.02)
    strip(g, h.path([(p, slit(p) + 0.085) for p in arc(1.15, step=0.14)], 0.03), 0.05, m["a"], hi=0.045)
    # engraved band: gold ground, dark lozenges and beads
    strip(g, h.path([(p, 0.335) for p in around(step=0.16)], 0.03), 0.13, m["b"], hi=0.02, closed=True)
    for i in range(20):
        p = TAU * i / 20
        pts = [h.at(p + d, 0.335, 0.05) for d in (-0.105, 0, 0.105)]
        leaf(g, pts, [0.004, 0.040, 0.004], h.normal(p, 0.335), 0.014, m["d"], n=4)
        dot(g, h.at(p + PI / 20, 0.335, 0.05), 0.016, m["a"])
    strip(g, midline(h, 0.40, 0.0, 10), 0.07, m["b"], hi=0.055)
    for k in range(3):  # tail lames
        strip(g, h.path([(PI + d, -0.02 - 0.10 * k + 0.035 * d * d) for d in [x * 0.18 for x in range(-6, 7)]], 0.028),
              0.028, m["d"] if k % 2 else m["b"], hi=0.020)
    flutes(g, h, m["d"], (0.45, 0.85, 1.25, 1.65, 2.05, 2.45), 0.42, 0.74, 0.055, bend=0.35)
    for s, mat, long in ((-1, m["c"], 0.92), (0, "C_Cream", 1.12), (1, m["c"], 0.92)):  # three long feathers from the nape socket
        x = 0.10 * s
        pts = [(x * 0.5, 0.52, 0.52), (x * 1.1, 0.98, 0.66), (x * 1.6, 0.52 + long * 0.70, 1.02), (x * 2.0, 0.30 + long * 0.55, 1.50), (x * 2.3, -0.02 + long * 0.35, 1.78)]
        leaf(g, pts, [0.03, 0.10, 0.15, 0.15, 0.09, 0.01], (1, 0, 0) if s == 0 else (1, 0, -0.4 * s), 0.035, mat, n=14)
        leaf(g, pts, [0.012, 0.016, 0.012, 0.004], (0.2, 0, 1), 0.05, m["b"], n=14)
    orc.ellipsoid(g, (0, 0.52, 0.52), (0.09, 0.11, 0.09), m["b"], u=8, v=5)
    coif = Hull([(-0.72, 0.40, 0.40, 0.42), (-0.45, 0.47, 0.46, 0.50), (-0.10, 0.525, 0.52, 0.555), (0.08, 0.53, 0.53, 0.56)])
    mail(g, coif, arc(2.1, step=0.09, mid=PI), -0.70, 0.06, 10, closed=False)
    bev = Hull([(-1.00, 0.52, 0.66, 0.5), (-0.80, 0.42, 0.52, 0.4), (-0.55, 0.47, 0.57, 0.45), (-0.25, 0.565, 0.65, 0.5),
                (0.06, 0.60, 0.67, 0.5)], keel=0.34)
    ph2 = arc(1.55, step=0.14)

    def hi(p):
        return 0.075 - 0.17 * (abs(p) / 1.55) ** 1.5
    shell(g, bev, ph2, lambda p: -0.58 + 0.05 * abs(p), m["a"], closed=False, hi=(hi, 6))
    rim(g, bev, ph2, hi, m["b"], closed=False, width=0.06)
    strip(g, bev.path([(0, 0.05 - 0.60 * k / 8) for k in range(9)], 0.028), 0.05, m["b"], hi=0.03)
    for s in (-1, 1):
        for k in range(4):  # chased rays sweeping back from the keel
            pts = [(s * 0.10, -0.40 + 0.08 * k), (s * 0.60, -0.36 + 0.09 * k), (s * (1.25 - 0.10 * k), -0.40 + 0.125 * k)]
            leaf(g, [bev.at(p, y, 0.03) for p, y in pts], [0.006, 0.030, 0.004], bev.normal(*pts[1]), 0.020, m["d"], n=8)
    shell(g, bev, ph2, lambda p: -0.80 + 0.08 * abs(p), m["a"], closed=False, lift=-0.02, hi=(-0.50, 3))
    shell(g, bev, arc(1.2, step=0.14), lambda p: -1.12 + 0.24 * abs(p), m["a"], closed=False, lift=0.0, hi=(-0.72, 3))
    for f in (lambda p: -0.57 + 0.05 * abs(p), lambda p: -0.79 + 0.08 * abs(p)):
        rim(g, bev, ph2, f, m["b"], closed=False, width=0.035)
    rim(g, bev, arc(1.2, step=0.14), lambda p: -1.11 + 0.24 * abs(p), m["b"], closed=False, width=0.05)
    return g


def barbute(m):
    g = orc.Geo()

    def warp(v, p, y):
        k = max(0.0, -0.20 - y) / 0.45
        return v + Vector((0, 0, 0.16 * k * k * max(0.0, -math.cos(p))))
    h = Hull([(-0.72, 0.40, 0.58, 0.48), (-0.40, 0.505, 0.61, 0.50), (0.0, 0.545, 0.62, 0.56), (0.28, 0.54, 0.60, 0.585)],
             dome=(0.28, 0.92, 1.8, 0.62, 0.10), warp=warp, keel=0.09)
    lo = by_phi((0, -0.78), (0.35, -0.74), (1.0, -0.52), (1.7, -0.44), (PI, -0.50))
    ph = around(0.085, 0.80, 0.30, step=0.17)

    def e_lo(p):
        return mono([(0.0, -0.18), (0.085, -0.18), (0.22, -0.045), (0.5, 0.0), (0.8, 0.075)], abs(p))[0]

    def e_hi(p):
        return mono([(0.0, 0.17), (0.35, 0.215), (0.8, 0.165)], abs(p))[0]

    def rows(p):
        a, b, c = lo(p), e_lo(p) if abs(p) < 0.81 else 0.075, e_hi(p) if abs(p) < 0.81 else 0.165
        return [a, a + (b - a) * 0.35, a + (b - a) * 0.7, b, c, 0.31, *rise(0.31, 0.919, 6)]
    shell(g, h, ph, rows, m["a"], hole=lambda p, j: (j == 3 and abs(p) < 0.80) or (j < 3 and abs(p) < 0.085), th=0.035)
    half = [(0.085, lo(0.085) + (e_lo(0.085) - lo(0.085)) * k / 4) for k in range(5)]
    half += [(p, e_lo(p)) for p in (0.15, 0.22, 0.35, 0.5, 0.65)] + [(0.80, 0.075), (0.80, 0.165)]
    half += [(p, e_hi(p)) for p in (0.65, 0.5, 0.35, 0.2, 0.08)]
    outline = half + [(0.0, 0.17)] + [(-p, y) for p, y in reversed(half)]
    strip(g, h.path(outline, 0.032), 0.055, m["b"], hi=0.03)
    rim(g, h, [p for p in ph if abs(p) >= 0.085], lo, m["b"], width=0.06, up=0.02, closed=False)
    strip(g, midline(h, 0.22, -0.40, 10), 0.075, m["b"], hi=0.075)
    for s in (-1, 1):  # raised swept lines from brow to nape
        for k in range(3):
            pts = [(s * (0.30 + 0.24 * i), 0.33 + 0.10 * k + 0.05 * math.sin(i * 0.7) - 0.030 * i) for i in range(9)]
            strip(g, h.path(pts, 0.035), along([0.012, 0.045, 0.04, 0.008], 8), m["b"] if k == 0 else m["d"], hi=0.016)
    top = Vector((0, 0.92, 0.10))
    hb.sweep(g, [top - Vector((0, 0.06, 0)), top + Vector((0, 0.10, 0.02)), top + Vector((0, 0.20, 0.05))],
             [0.10, 0.055, 0.075], m["b"], segs=8)
    tail(g, [top + Vector((0, 0.10, 0.03)), (0, 1.38, 0.24), (0, 1.36, 0.70), (0, 0.80, 1.02), (0, 0.05, 1.02), (0, -0.62, 0.92)],
         0.24, (m["c"], m["c"], m["c2"]), n=34, r=0.046)
    return g


def winged(m):
    g = orc.Geo()
    h = Hull([(-0.60, 0.42, 0.56, 0.48), (-0.20, 0.535, 0.60, 0.55), (0.25, 0.55, 0.60, 0.585)],
             dome=(0.25, 0.80, 1.8, 0.6, 0.06), keel=0.08)
    lo = by_phi((0, 0.22), (0.30, 0.165), (0.60, 0.13), (0.70, -0.30), (0.86, -0.62), (1.15, -0.44), (1.5, -0.18), (1.9, -0.30),
                (PI, -0.42))
    ph = around(0.30, 0.60, 0.65, 0.70, 0.78, step=0.14)
    shell(g, h, ph, lambda p: [lo(p), *[lo(p) + (0.27 - lo(p)) * k / 4 for k in (1, 2, 3)], 0.27, *rise(0.27, 0.799, 6)], m["a"])
    rim(g, h, ph, lo, m["b"], width=0.05, up=0.015)
    leaf(g, [h.at(0, 0.60, 0.03), h.at(0, 0.30, 0.055), (0, 0.10, -0.665), (0, -0.14, -0.635)], [0.02, 0.09, 0.055, 0.045, 0.004],
         (0, 0, -1), 0.04, m["b"], n=8)
    for s in (-1, 1):  # brow lines sweeping back into the wings
        for k in range(3):
            pts = [(s * (0.04 + 0.19 * i), 0.27 + 0.11 * k + 0.10 * math.sin(PI * i / 9) - 0.055 * k * i / 7) for i in range(8)]
            strip(g, h.path(pts, 0.03), along([0.05, 0.065, 0.045, 0.012], 7), m["b"] if k != 1 else m["d"], hi=0.034 if k == 0 else 0.022)
    dot(g, h.at(0, 0.40, 0.085), 0.055, "C_Gem", 1.4)
    plume(g, midline(h, 0.66, 0.02, 10), lambda k: 0.05 + 0.17 * math.sin(PI * min(1, k * 0.8 + 0.12)), (m["b"],), n=15, thick=0.026,
          lean=0.9, base=0.0)

    def wing(s):
        root = Vector((0.575, 0.12, -0.08))
        for layer, (count, scale, out) in enumerate(((6, 1.0, 0.0), (5, 0.64, 0.045), (4, 0.36, 0.085))):
            for k in range(count):
                u = k / (count - 1)
                a = math.radians(6 + 74 * u)
                size = scale * (0.92 + 0.48 * math.sin(PI * (0.18 + 0.62 * u)))
                d = Vector((0.20 + 0.10 * u, math.sin(a), math.cos(a)))
                back = Vector((0.0, -0.05, 0.30))
                start = root + Vector((out + 0.006 * k, 0.05 * u, -0.05 * u))
                pts = [start, start + d * size * 0.5 - back * size * 0.10, start + d * size + back * size * (0.35 + 0.35 * u)]
                w = 0.105 - 0.012 * layer
                leaf(s, pts, [w * 0.6, w, w * 0.95, w * 0.7, 0.004], (1, 0, -0.25), 0.018, m["b"], n=8)
                tip = pts[2].lerp(pts[1], 0.10)
                leaf(s, [p + Vector((0.012, 0, 0)) for p in (pts[0], pts[1], tip)],
                     [w * 0.40, w * 0.74, w * 0.70, w * 0.46, 0.003], (1, 0, -0.25), 0.024, m["a"], n=8)
        orc.ellipsoid(s, root + Vector((0.07, 0, 0)), (0.09, 0.15, 0.15), m["b"], u=12, v=6)
        orc.ellipsoid(s, root + Vector((0.14, 0, 0)), (0.05, 0.075, 0.075), "C_Gem", u=8, v=5)
    both(g, wing)
    return g


def dread(m):
    g = orc.Geo()
    h = Hull([(-0.80, 0.16, 0.50, 0.46), (-0.52, 0.40, 0.60, 0.50), (-0.15, 0.545, 0.63, 0.55), (0.24, 0.545, 0.61, 0.57)],
             dome=(0.24, 0.90, 1.5, 0.72, 0.14), keel=0.18, e=2.0)
    lo = by_phi((0, -0.86), (0.5, -0.66), (1.0, -0.46), (1.7, -0.36), (PI, -0.44))
    ph = around(0.07, 0.78, step=0.16)

    def s_lo(p):
        return 0.015 + 0.17 * min(abs(p), 0.9)

    def s_hi(p):
        return s_lo(p) + 0.030 + 0.045 * math.sin(PI * min(1.0, abs(p) / 0.80))
    shell(g, h, ph, lambda p: [lo(p), lo(p) * 0.66, lo(p) * 0.33, s_lo(p), s_hi(p), 0.30, *rise(0.30, 0.899, 6)], m["a"],
          hole=lambda p, j: j == 3 and 0.07 < abs(p) < 0.78)
    eyes_glow(g, h, s_lo, s_hi, 0.14, 0.62, depth=-0.03)
    rim(g, h, ph, lo, m["b"], width=0.05, up=0.02)

    def side(s):
        brow = h.path([(0.02 + 0.13 * k, s_hi(0.02 + 0.13 * k) + 0.055) for k in range(9)], 0.03)
        strip(s, brow, along([0.10, 0.12, 0.10, 0.03], 8), m["a"], hi=0.10, edge=m["b"])
        for k in range(4):  # gill slits
            a = 0.30 + 0.17 * k
            pts = [h.at(a, -0.10 - 0.02 * k, 0.034), h.at(a - 0.05, -0.24, 0.036), h.at(a - 0.13, -0.42 + 0.05 * k, 0.034)]
            leaf(s, pts, [0.004, 0.026, 0.004], h.normal(a, -0.24), 0.012, "C_Void", n=5)
        # horns thrown forward
        horn(s, [(0.50, 0.26, 0.02), (0.80, 0.24, 0.06), (1.05, 0.34, -0.14), (1.10, 0.52, -0.48), (0.96, 0.66, -0.80)], 0.13, 0.008,
             m["b2"], tip="C_HornTip", ridges=10, n=18)
        orc.ellipsoid(s, (0.54, 0.26, 0.02), (0.08, 0.17, 0.17), m["b"], u=10, v=6)
        for k in range(3):  # jaw spikes
            p0 = h.at(0.75 + 0.22 * k, -0.42 + 0.05 * k, 0.0)
            n = h.normal(0.75 + 0.22 * k, -0.40)
            leaf(s, [p0, p0 + n * 0.13 + Vector((0, -0.07, 0.02)), p0 + n * 0.24 + Vector((0, -0.24, 0.05))], [0.055, 0.04, 0.003],
                 (0, 0, 1), 0.03, m["b"], n=4)
    both(g, side)
    for k in range(-4, 5):  # fan of blades standing behind the crown
        a = 0.32 * k
        d = Vector((math.sin(a), math.cos(a), 0.0))
        long = 0.98 - 0.085 * abs(k) - (0.14 if k % 2 else 0.0)
        o = Vector((0, 0.24, 0.26)) + Vector((d.x * 0.30, d.y * 0.34, 0))
        pts = [o, o + d * long * 0.5 + Vector((0, 0, 0.12)), o + d * long + Vector((0, 0, 0.34))]
        leaf(g, pts, [0.05, 0.075, 0.115, 0.085, 0.003], (0, 0.25, -1), 0.032, m["b"], n=8)
        leaf(g, [p + Vector((0, 0, -0.022)) for p in (pts[0], pts[1], pts[2].lerp(pts[1], 0.22))], [0.03, 0.045, 0.074, 0.05, 0.003],
             (0, 0.25, -1), 0.030, m["a"], n=8)
    strip(g, midline(h, -0.60, 0.10, 12), 0.045, m["b"], hi=0.045)
    return g


def corinthian(m):
    g = orc.Geo()

    def warp(v, p, y):
        k = max(0.0, -0.10 - y) / 0.4
        return v + Vector((0, 0, 0.17 * k * k * max(0.0, -math.cos(p)) - 0.07 * k * max(0.0, math.cos(p))))
    h = Hull([(-0.80, 0.33, 0.55, 0.46), (-0.45, 0.46, 0.585, 0.47), (-0.10, 0.525, 0.61, 0.53), (0.28, 0.555, 0.62, 0.60)],
             dome=(0.28, 0.84, 2.0, 0.55, 0.12), warp=warp, keel=0.05)
    lo = by_phi((0, -0.84), (0.25, -0.82), (0.75, -0.60), (1.15, -0.36), (1.7, -0.36), (PI, -0.50))
    ph = around(0.065, 0.12, 0.24, 0.36, 0.50, 0.66, step=0.17)

    def e_lo(p):
        return mono([(0, 0.055), (0.12, 0.055), (0.24, -0.02), (0.36, -0.03), (0.50, 0.015), (0.66, 0.105)], min(abs(p), 0.66))[0]

    def e_hi(p):
        return mono([(0, 0.075), (0.12, 0.075), (0.24, 0.145), (0.36, 0.175), (0.50, 0.165), (0.66, 0.125)], min(abs(p), 0.66))[0]

    def rows(p):
        a = lo(p)
        return [a, a + (-0.20 - a) * 0.5, -0.20 if a < -0.3 else a + 0.12, e_lo(p), e_hi(p), 0.25, 0.32, *rise(0.32, 0.839, 6)]
    shell(g, h, ph, rows, m["a"], th=0.035, hole=lambda p, j: (j == 3 and 0.12 < abs(p) < 0.66) or (j < 2 and abs(p) < 0.065))
    xs = (0.12, 0.18, 0.24, 0.30, 0.36, 0.43, 0.50, 0.58, 0.66)
    for s in (-1, 1):
        ring = [(s * p, e_lo(p)) for p in xs] + [(s * p, e_hi(p)) for p in reversed(xs[1:-1])]
        strip(g, h.path(ring, 0.032), 0.036, m["b"], hi=0.024, closed=True)
        brow = [(s * (0.03 + 0.1 * k), 0.17 + 0.105 * math.sin(PI * min(1, 0.12 + k * 0.1)) - 0.004 * k) for k in range(10)]
        strip(g, h.path(brow, 0.034), along([0.03, 0.06, 0.05, 0.01], 9), m["b"], hi=0.045)
        spiral = [(s * (1.25 + (0.30 - 0.027 * k) * math.cos(0.75 * k)), -0.02 + (0.18 - 0.016 * k) * math.sin(0.75 * k)) for k in range(11)]
        strip(g, h.path(spiral, 0.034), along([0.05, 0.035, 0.015], 10), m["b"], hi=0.02)
    mouth = [(0.065, lo(0.065) + (-0.20 - lo(0.065)) * k / 4) for k in range(5)]
    strip(g, h.path(mouth + [(-p, y) for p, y in reversed(mouth)], 0.032), 0.04, m["b"], hi=0.024)
    rim(g, h, [p for p in ph if abs(p) >= 0.065], lo, m["b"], width=0.055, up=0.02, closed=False)
    crest = midline(h, 0.30, -0.12, 12)
    strip(g, crest, 0.10, m["b"], hi=0.10)
    raised = [(p + n * 0.09, n) for p, n in crest]
    plume(g, raised, lambda k: 0.40 + 0.22 * math.sin(PI * min(1, 0.15 + k * 0.75)) + 0.10 * k, (m["c"], m["c"], m["c2"]), n=44, thick=0.085,
          lean=0.12, holder=m["d"])
    end = raised[-1][0]
    tail(g, [end + Vector((0, 0.05, 0.02)), end + Vector((0, -0.12, 0.26)), end + Vector((0, -0.55, 0.34)), end + Vector((0, -0.95, 0.24))],
         0.12, (m["c"], m["c2"]), n=16, r=0.04)
    return g


def officer(m):
    g = orc.Geo()
    h = Hull([(-0.30, 0.53, 0.56, 0.56), (0.24, 0.55, 0.60, 0.595)], dome=(0.24, 0.78, 2.0, 0.52, 0.04))
    lo = by_phi((0, 0.20), (0.85, 0.18), (1.15, 0.06), (1.6, 0.06), (1.95, -0.22), (PI, -0.26))
    ph = around(0.85, 1.15, 1.6, 1.95, step=0.17)
    shell(g, h, ph, lambda p: [lo(p), (lo(p) + 0.26) / 2, 0.26, *rise(0.26, 0.779, 7)], m["a"])
    rim(g, h, ph, lo, m["b"], width=0.045, up=0.012)
    peak = Hull([(0.10, 0.70, 0.88, 0.6), (0.26, 0.56, 0.60, 0.6)])  # brow guard jutting forward
    shell(g, peak, arc(1.25, step=0.16), lambda p: 0.135 + 0.10 * (abs(p) / 1.25) ** 2, m["b"], closed=False, hi=(0.275, 2), lift=0.01)
    strip(g, h.path([(p, 0.31) for p in arc(1.5, step=0.16)], 0.03), 0.07, m["b"], hi=0.035)
    nape = Hull([(-0.50, 0.94, 0.7, 1.16), (-0.38, 0.80, 0.7, 0.96), (-0.24, 0.62, 0.6, 0.68), (-0.12, 0.56, 0.58, 0.59)])
    arc2 = arc(1.32, step=0.15, mid=PI)

    def nl(p):
        return -0.48 + 0.24 * (abs(p - PI) / 1.32) ** 2.5
    shell(g, nape, arc2, nl, m["a"], closed=False, hi=(-0.12, 5))
    rim(g, nape, arc2, nl, m["b"], width=0.06, closed=False)
    for y in (-0.20, -0.29, -0.38):
        strip(g, nape.path([(PI + d * 0.17, y) for d in range(-5, 6)], 0.028), 0.03, m["b"], hi=0.022)
    ck = Hull([(-0.72, 0.30, 0.48, 0.4), (-0.42, 0.44, 0.565, 0.45), (-0.10, 0.535, 0.60, 0.55), (0.14, 0.575, 0.62, 0.6)])

    def cheek(s):
        c_lo = lambda p: mono([(0.42, -0.42), (0.55, -0.66), (0.72, -0.70), (1.05, -0.42), (1.42, -0.14)], p)[0]  # noqa: E731
        c_hi = lambda p: mono([(0.42, -0.34), (0.55, -0.12), (0.66, -0.10), (0.80, 0.12), (1.42, 0.13)], p)[0]  # noqa: E731
        ps = fill([0.42, 0.55, 0.66, 0.80, 1.05, 1.42], 0.12)
        shell(s, ck, ps, c_lo, m["a"], closed=False, hi=(c_hi, 5))
        ring = [(p, c_lo(p)) for p in ps] + [(p, c_hi(p)) for p in reversed(ps)]
        strip(s, ck.path(ring, 0.03), 0.045, m["b"], hi=0.022, closed=True)
        leaf(s, [ck.at(0.72, -0.50, 0.03), ck.at(0.85, -0.25, 0.03), ck.at(1.05, 0.03, 0.03)], [0.01, 0.07, 0.01], ck.normal(0.9, -0.2),
             0.03, m["b"], n=6)
        for k in range(3):  # raised brow swirls on the bowl
            strip(s, h.path([(0.12 + 0.16 * i, 0.40 + 0.085 * k + 0.05 * math.sin(0.55 * i)) for i in range(8)], 0.03),
                  along([0.01, 0.045, 0.035, 0.008], 7), m["b"], hi=0.022)
        dot(s, ck.at(1.25, 0.06, 0.05), 0.04, m["b"])
    both(g, cheek)
    ridge_ = across(h, 0.30, 12)
    up = [(p + n * 0.13, n) for p, n in ridge_]
    strip(g, up, 0.15, m["b"], hi=0.03, lo=-0.05)
    for s in (-1, 0, 1):  # posts carrying the crest box
        p, n = ridge_[len(ridge_) // 2 + s * 7]
        hb.sweep(g, [p - n * 0.02, p + n * 0.11], [0.045, 0.045], m["b"], segs=6)
    plume(g, up, lambda k: 0.34 + 0.16 * math.sin(PI * k), (m["c"],) * 4 + ("C_Cream",) * 2, n=50, thick=0.085, base=0.02)
    return g


def kettle(m):
    g = orc.Geo()
    metal = m["a"]

    def dent(v, p, y):
        k = gs(p - 0.75, 0.33) * gs(y - 0.48, 0.13) + 0.7 * gs(p + 2.0, 0.3) * gs(y - 0.40, 0.12)
        return v * (1 - 0.17 * k)
    h = Hull([(0.0, 0.57, 0.60, 0.60), (0.30, 0.555, 0.585, 0.59)], dome=(0.30, 0.86, 1.7, 0.62, 0.0), warp=dent, keel=0.04)
    shell(g, h, around(step=0.15), lambda p: [0.10, 0.20, 0.30, *rise(0.30, 0.859, 7)], metal)

    def droop(v, p, y):
        out = max(0.0, 0.18 - y)
        return v + Vector((0, 0.10 * out * math.sin(3 * p + 1) + 0.35 * out * gs(p + 0.35, 0.3) - 0.3 * out * abs(math.sin(p)), 0))
    brim = Hull([(-0.18, 1.10, 1.14, 1.12), (-0.08, 0.98, 1.03, 1.0), (0.06, 0.74, 0.78, 0.77), (0.18, 0.57, 0.60, 0.60)], warp=droop, e=2.1)
    ph = around(step=0.13)

    def edge(p):  # notched and bitten
        return -0.17 + 0.10 * gs(p - 0.55, 0.07) + 0.12 * gs(p + 1.35, 0.09) + 0.05 * gs(p - 2.2, 0.10) + 0.012 * math.sin(9 * p)
    shell(g, brim, ph, edge, metal, th=0.028, hi=(0.19, 5))
    rim(g, brim, ph, edge, m["d"], width=0.06, up=0.012, hi=0.014)
    strip(g, h.path([(p, 0.19) for p in ph], 0.03), 0.085, m["d"], hi=0.02, closed=True)
    for path in (midline(h, 0.22, 0.22, 8), across(h, 0.22, 8)):
        strip(g, path, 0.10, m["d"], hi=0.022)
        for p, n in resample(path, 11)[1:-1]:
            dot(g, p + n * 0.05, 0.022, m["a"])
    for i in range(14):
        dot(g, h.at(TAU * i / 14 + 0.2, 0.19, 0.055), 0.022, m["a"])
    coif = Hull([(-1.02, 0.88, 0.56, 0.62), (-0.84, 0.72, 0.50, 0.56), (-0.64, 0.42, 0.42, 0.46), (-0.42, 0.42, 0.52, 0.47),
                 (-0.05, 0.535, 0.55, 0.57), (0.20, 0.55, 0.565, 0.59)])
    phc = around(0.58, step=0.115)
    face = by_phi((0, -0.46), (0.35, -0.42), (0.58, -0.28), (PI, -0.28))

    def rows(p):
        lo = -1.0 - (0.05 if round(p * 40) % 2 else 0.0)
        a = face(p)
        return [lo + (a - lo) * k / 8 for k in range(9)] + [a + (0.19 - a) * k / 6 for k in range(1, 7)]
    count = {}

    def weave(p, j):
        i = count.setdefault(round(p, 4), len(count))
        return ("C_WornDark", "C_BatteredDark", "C_RustDark")[2 if noise.noise(Vector((p * 2, j * 0.4, 5))) > 0.33 else (i + j) % 2]
    shell(g, coif, phc, rows, weave, th=0.02, lift=lambda p, y: 0.01 * math.sin(y * 73), hole=lambda p, j: j > 7 and abs(p) < 0.58)
    for s in (-1, 1):
        strip(g, coif.path([(s * p, y) for p, y in ((1.0, 0.16), (0.98, -0.05), (0.85, -0.25), (0.55, -0.44), (0.2, -0.50), (0, -0.51))], 0.02),
              0.075, "C_Leather", hi=0.028)
    c = coif.at(0.80, -0.30, 0.055)
    strip(g, [(c + Vector((x, y, 0.0)), Vector((0.75, 0, -0.66))) for x, y in ((-0.045, -0.07), (0.045, -0.05), (0.045, 0.07), (-0.045, 0.05))],
          0.022, "C_Tarnish", closed=True)
    # a broken arrow still sticks in the brim
    a, b = Vector((-0.74, 0.52, -1.02)), Vector((-0.60, -0.22, -0.52))
    hb.sweep(g, [a, a.lerp(b, 0.5), b], [0.021, 0.021, 0.021], "C_Wood", segs=6)
    d = (a - b).normalized()
    for k in range(3):
        o = Vector((math.cos(TAU * k / 3), 0.0, math.sin(TAU * k / 3)))
        o = (o - d * o.dot(d)).normalized()
        leaf(g, [a - d * 0.25 + o * 0.02, a - d * 0.13 + o * 0.075, a - d * 0.01 + o * 0.055], [0.01, 0.055, 0.03], d.cross(o), 0.008, m["c"], n=5)
    # torn cloth wound round the bowl, tail hanging at the back
    strip(g, h.path([(p, 0.29 + 0.025 * math.sin(3 * p)) for p in around(step=0.16)], 0.045),
          [0.10 + 0.03 * math.sin(5 * p) for p in around(step=0.16)], m["c"], hi=0.035, closed=True)
    for x, z in ((-0.08, 1.20), (0.10, 1.12)):
        leaf(g, [(x * 0.6, 0.30, 0.60), (x, 0.26, 0.95), (x * 1.6, -0.05, z), (x * 2.4, -0.50, z + 0.04)], [0.05, 0.085, 0.10, 0.03], (0, 0.5, 1),
             0.02, m["c"], n=9)
    return g


def warlord(m):
    g = orc.Geo()
    h = Hull([(-0.64, 0.46, 0.50, 0.52), (-0.25, 0.58, 0.60, 0.60), (0.28, 0.60, 0.63, 0.63)], dome=(0.28, 0.84, 2.0, 0.6, 0.06))
    lo = by_phi((0, 0.10), (1.05, 0.0), (1.25, -0.50), (PI, -0.62))
    shell(g, h, around(1.05, 1.25, step=0.17), lambda p: [lo(p), lo(p) * 0.5 + 0.14, 0.30, *rise(0.30, 0.839, 6)], m["a"])
    nape = Hull([(-0.86, 0.72, 0.6, 0.84), (-0.62, 0.62, 0.6, 0.72), (-0.35, 0.61, 0.6, 0.645)])
    for k in range(3):  # neck lames
        shell(g, nape, arc(2.05, step=0.2, mid=PI), -0.82 + 0.17 * k, m["a"], closed=False, hi=(-0.58 + 0.17 * k, 2), lift=0.03 - 0.015 * k)
        rim(g, nape, arc(2.05, step=0.2, mid=PI), lambda p, k=k: -0.81 + 0.17 * k, m["b"], closed=False, width=0.04, lift=0.055 - 0.015 * k)

    def stern(v, p, y):
        a = abs(p)
        dz = 0.17 * tent(p, 0.13) * gs(y + 0.07, 0.16)  # nose
        dz += 0.12 * gs(y - 0.215 - 0.05 * a, 0.055) * (1 - 0.35 * tent(p, 0.1))  # scowling brow
        dz += 0.07 * gs(a - 0.55, 0.20) * gs(y + 0.10, 0.09)  # cheekbones
        dz -= 0.055 * gs(a - 0.36, 0.17) * gs(y - 0.075, 0.07)  # eye hollows
        dz += 0.09 * gs(a, 0.30) * gs(y + 0.56, 0.10)  # chin
        dz -= 0.04 * gs(a - 0.45, 0.2) * gs(y + 0.34, 0.09)
        return v + Vector((math.sin(p), 0, -math.cos(p))) * dz
    f = Hull([(-0.70, 0.36, 0.58, 0.5), (-0.40, 0.52, 0.65, 0.55), (0.0, 0.635, 0.69, 0.6), (0.40, 0.64, 0.685, 0.6)], warp=stern)
    ph = arc(1.18, 0.09, 0.20, 0.36, 0.62, step=0.09)

    def e_lo(p):
        return 0.03 + 0.10 * min(abs(p), 0.8)

    def e_hi(p):
        return e_lo(p) + 0.02 + 0.075 * math.sin(PI * min(1.0, max(0.0, (abs(p) - 0.10) / 0.60)))

    def rows(p):
        a = -0.70 + 0.30 * (abs(p) / 1.18) ** 2
        return [a, -0.56 + 0.2 * (abs(p) / 1.18) ** 2, -0.42 + 0.08 * (abs(p) / 1.18) ** 2, -0.30, -0.20, -0.12, -0.04, e_lo(p), e_hi(p),
                0.19 + 0.05 * abs(p), 0.25 + 0.08 * abs(p), 0.34 + 0.04 * abs(p), 0.42]
    shell(g, f, ph, rows, m["g"], closed=False, hole=lambda p, j: j == 7 and 0.14 < abs(p) < 0.62)
    eyes_glow(g, f, e_lo, e_hi, 0.18, 0.60, depth=-0.012)
    leaf(g, [f.at(-0.46, -0.42, 0.02), f.at(0, -0.32, 0.03), f.at(0.46, -0.42, 0.02)], [0.02, 0.05, 0.02], (0, 0, -1), 0.03, "C_Void", n=8)
    for k in range(-3, 4):  # clenched bars over the mouth
        a = 0.105 * k
        strip(g, f.path([(a, -0.27), (a, -0.34), (a, -0.43)], 0.045), 0.032, m["b"], hi=0.02, lo=-0.03)
    for k in range(-3, 4):  # beard of plates
        a = 0.17 * k
        o = f.at(a, -0.60 + 0.06 * abs(k), 0.03)
        long = 0.52 - 0.075 * abs(k)
        leaf(g, [o + Vector((0, 0.10, 0.02)), o + Vector((0.06 * k * 0.4, -long * 0.5, -0.07)), o + Vector((0.03 * k, -long, 0.02))],
             [0.06, 0.075, 0.06, 0.004], (0, 0, -1), 0.034, m["g"] if k % 2 == 0 else m["b"], n=7)
    strip(g, h.path([(p, 0.40) for p in around(step=0.2)], 0.075), 0.15, m["b"], hi=0.04, closed=True)
    for i in range(-5, 6):  # broken crown: tall slabs, the front one highest
        p = 0.44 * i
        tall = (0.88, 0.50, 0.68, 0.40, 0.52, 0.36)[abs(i)]
        n = Vector((math.sin(p), 0, -math.cos(p)))
        o = h.at(p, 0.36, 0.09)
        leaf(g, [o, o + Vector((0, tall * 0.55, 0)) + n * 0.07, o + Vector((0, tall, 0)) + n * 0.05], [0.10, 0.085, 0.12, 0.09, 0.004], n, 0.045,
             m["a"], n=8, mat2=m["b"])
        dot(g, h.at(p, 0.40, 0.13), 0.035, m["g"])

    def side(s):
        horn(s, [(0.56, 0.22, 0.06), (0.92, 0.20, 0.14), (1.28, 0.46, 0.16), (1.40, 0.92, 0.04), (1.22, 1.36, -0.10), (0.98, 1.62, -0.16)],
             0.21, 0.010, "C_Horn", tip="C_HornTip", ridges=14, n=22, segs=10)
        for x, y, r in ((0.60, 0.215, 0.235), (0.84, 0.19, 0.215)):
            orc.ellipsoid(s, (x, y, 0.09), (0.05, r, r), m["g"], u=12, v=6)
    both(g, side)
    return g


STEEL = {"a": "C_Steel", "b": "C_Gold", "c": "C_Blue", "c2": "C_BlueDark", "d": "C_SteelDark"}
IRON = {"a": "C_Iron", "b": "C_IronEdge", "b2": "C_Horn", "c": "C_RedDark", "c2": "C_RedDark", "d": "C_IronDark", "g": "C_OldGold"}
BRONZE = {"a": "C_Bronze", "b": "C_BronzeLight", "c": "C_Red", "c2": "C_RedDark", "d": "C_BronzeDark"}
WORN = {"a": "C_Worn", "b": "C_WornDark", "c": "C_RedDark", "c2": "C_RedDark", "d": "C_WornDark"}
HELMETS = [  # number, name, builder, colours, face hidden, bust collar
    (1, "Kronenhelm", great_helm, STEEL, True, True),
    (2, "Schnabelhelm", bascinet, STEEL, True, False),
    (3, "Schweifhelm", sallet, STEEL, True, True),
    (4, "Rossschweif-Helm", barbute, {**STEEL, "c": "C_Red", "c2": "C_RedDark"}, False, True),
    (5, "Schwingenhelm", winged, STEEL, False, True),
    (6, "Dornenhelm", dread, IRON, True, True),
    (7, "Hoplitenhelm", corinthian, BRONZE, False, True),
    (8, "Offiziershelm", officer, {**STEEL, "c": "C_Red", "c2": "C_RedDark"}, False, True),
    (9, "Alter Eisenhut", kettle, WORN, False, False),
    (10, "Kriegsherr (Boss)", warlord, IRON, True, True),
]


# --------------------------------------------------------------------------- slim body (this process only)
hb.BODY_TYPES["concept-slim"] = hb.groups((0.97, 1.03, 0.92), (0.84, 1.07, 0.84), (0.92, 1.0, 0.92), (0.80, 1.18, 0.84), (0.95, 1.0, 1.0),
                                          hb.heads(0.90, 0.93, 0.91))
hb.BODY_TYPES["concept-slim"]["LowerTorso"] = (0.80, 1.03, 0.88)  # narrow hips under the shoulders
hb.BODY_TYPES["concept-boss"] = hb.groups((1.24, 1.10, 1.22), (1.22, 1.12, 1.22), (1.15, 1.1, 1.15), (1.10, 1.36, 1.14), (1.15, 1.1, 1.12),
                                          hb.heads(1.04, 1.04, 1.04))
hb.BODY_TYPES["concept-boss"]["LowerTorso"] = (1.08, 1.10, 1.14)
V_TAPER = [(-0.96, 0.79, 0.84), (-0.60, 0.78, 0.83), (-0.25, 0.86, 0.90), (0.10, 0.97, 0.98), (0.35, 1.02, 1.0), (0.95, 1.0, 1.0)]
HIP_TAPER = [(-0.28, 1.0, 0.92), (-0.08, 0.99, 0.92), (0.14, 0.95, 0.88), (0.34, 0.95, 0.87)]


def slim_items():
    items = hb.make_geos()
    for part, build_, table in (("UpperTorso", hb.build_upper_torso, V_TAPER), ("LowerTorso", hb.build_lower_torso, HIP_TAPER)):
        g = build_()
        for v in g.verts:
            fx, fz = mono(table, v.y)
            v.x, v.z = v.x * fx, v.z * fz
        size, centre = hb.recentre(g)
        items["Concept_" + part] = {"geo": g, "size": size, "centre": centre, "host": part}
    return items


class Kit:
    """Tight hulls round the slim body; every style builds on these."""

    def __init__(self, items):
        def geo(name, by=(0, 0, 0)):
            return hbn.shifted(items[name], by)
        self.geo = geo
        lift = ha.offset("LowerTorso", "UpperTorso", "Waist")
        self.torso = [geo("Concept_UpperTorso"), geo("Concept_LowerTorso", lift)]
        self.hips = [geo("Concept_LowerTorso")]
        for side in ha.SIDES:
            self.hips.append(geo(f"Human_{side}UpperLeg", ha.offset(side + "UpperLeg", "LowerTorso", side + "Hip")))
        self.hipfit = Fit(self.hips, -0.55, 0.32, passes=3)
        slant = lambda y: (lin([(-0.35, -0.095), (0.5, 0.075)], y), 0.0)  # noqa: E731
        self.arm = Fit([geo("Human_LeftUpperArm")], -0.40, 0.58, axis=slant)
        self.fore = Fit([geo("Human_LeftLowerArm")], -0.54, 0.30)
        self.thigh = Fit([geo("Human_LeftUpperLeg")], -0.50, 0.50)
        self.shin = Fit([geo("Human_LeftLowerLeg")], -0.60, 0.42)
        self.elbow = hb.att("LeftUpperArm", "LeftElbowRigAttachment")
        self.knee = hb.att("LeftUpperLeg", "LeftKneeRigAttachment")
        self.foot = ha.Foot(geo("Human_LeftFoot"))
        self.wrist = hbn.Envelope([geo("Human_LeftHand"), geo("Human_LeftLowerArm", ha.offset("LeftLowerArm", "LeftHand", "LeftWrist"))])

    def chest(self, shape=None):
        return Fit(self.torso, -0.86, 0.78, shape=shape, passes=2, ny=34, np=64)


def neckline(front, side, back):
    return by_phi((0, front), (0.55, front + 0.02), (1.25, side), (1.9, side), (2.6, back), (PI, back))


def gorget(g, a, b, top=0.99, wide=1.0):
    h = Hull([(0.50, 0.66 * wide, 0.40, 0.42), (0.66, 0.52 * wide, 0.36, 0.40), (0.80, 0.36 * wide, 0.33, 0.35), (1.0, 0.33 * wide, 0.33, 0.34)], e=2.1)
    ph = around(step=0.2)
    hi = lambda p: top - 0.09 * gs(p, 0.8)  # noqa: E731
    lo = lambda p: 0.60 - 0.14 * gs(p, 0.5)  # noqa: E731
    shell(g, h, ph, lo, a, hi=(hi, 5), lift=0.02)
    rim(g, h, ph, lo, b, width=0.05, lift=0.05, up=0.02)
    rim(g, h, ph, hi, b, width=0.05, lift=0.05, up=-0.02)
    strip(g, h.path([(p, 0.80) for p in ph], 0.05), 0.025, b, hi=0.014, closed=True)


def lames(g, h, phis, count, y0, y1, a, b, point=0.0, lift=0.0, closed=True, step=0.018, overlap=0.35, flare=0.0, half=0.9):
    """Overlapping plates from the bottom (outermost) upwards; point: chevron depth in front."""
    d = (y1 - y0) / count
    for k in range(count):
        lo = lambda p, k=k: y0 + d * k - point * tent(math.remainder(p, TAU), half)  # noqa: E731
        hi = lambda p, k=k: y0 + d * (k + 1 + (overlap if k < count - 1 else 0)) - point * tent(math.remainder(p, TAU), half)  # noqa: E731
        up = lift + step * (count - 1 - k)
        shell(g, h, phis, lo, a, closed=closed, lift=lambda p, y, lo=lo, up=up: up + flare * tent(y - lo(p), d), th=0.024, hi=(hi, 2))
        rim(g, h, phis, lo, b, width=0.038, lift=up + 0.024 + flare, up=0.014, closed=closed, hi=0.014)


def pauldron(kit, m, size=1.0, count=4, ridge=True, spikes=0, rough=None):
    """Left shoulder: a cap following the deltoid and lames down the arm."""
    g = orc.Geo()
    s = size
    h = Hull([(-0.30, 0.30 * s, 0.30 * s, 0.30 * s), (0.05, 0.335 * s, 0.33 * s, 0.33 * s), (0.30, 0.35 * s, 0.345 * s, 0.345 * s), (0.42, 0.34 * s, 0.335 * s, 0.335 * s)],
             dome=(0.36, 0.42 + 0.22 * s, 2.0, 0.5, 0.0), cx=0.015)
    ph = arc(2.15, step=0.2, mid=-SIDE)

    def drop(p):
        return 0.13 * tent(p + SIDE, 1.6) - 0.05 * max(0.0, abs(p + SIDE) - 1.4)
    d = 0.17 * s
    for k in range(count - 1, 0, -1):
        lo = lambda p, k=k: 0.30 - d * k - drop(p)  # noqa: E731
        hi = lambda p, k=k: 0.30 - d * (k - 1) + 0.07 - drop(p) * 0.8  # noqa: E731
        up = 0.030 - 0.010 * k
        shell(g, h, ph, lo, rough or m["a"], closed=False, hi=(hi, 2), th=0.024, lift=lambda p, y, lo=lo, up=up: up + 0.03 * tent(y - lo(p), d))
        rim(g, h, ph, lo, m["b"], width=0.036, lift=up + 0.054, closed=False, up=0.012, hi=0.013)
    lo = lambda p: 0.27 - drop(p)  # noqa: E731
    top = h.dome[1] - 0.001
    shell(g, h, ph, lambda p: [lo(p), (lo(p) + 0.36) / 2, 0.36, *rise(0.36, top, 6)], rough or m["a"], closed=False, lift=0.045, th=0.03)
    rim(g, h, ph, lo, m["b"], width=0.055, lift=0.075, closed=False, up=0.018)
    if ridge:
        strip(g, h.path([(-SIDE, 0.18 + (top - 0.18) * math.sin(SIDE * k / 8)) for k in range(9)], 0.07), along([0.03, 0.07, 0.03], 8), m["b"], hi=0.035)
    for k in range(spikes):
        a = -SIDE + (k - (spikes - 1) / 2) * 0.62
        o, n = h.at(a, 0.50, 0.04), h.normal(a, 0.50)
        horn(g, [o - n * 0.04, o + n * 0.18, o + n * 0.30 + Vector((0, 0.16, 0)), o + n * 0.32 + Vector((0, 0.40 - 0.05 * abs(k - 1), 0))], 0.095, 0.006, m["b"], n=8, segs=6)
        orc.ellipsoid(g, o, (0.11, 0.09, 0.11), m["d"], u=8, v=4)
    return g


def couter(kit, m, fan=True, k=1.0):
    """Elbow cop with a fan on the outside, on the forearm so that it follows the bend."""
    g = orc.Geo()
    h = Hull([(0.13, 0.205, 0.205, 0.205), (0.27, 0.245, 0.235, 0.265), (0.42, 0.215, 0.205, 0.215)])
    ph = arc(1.95, step=0.25, mid=-SIDE - 0.55)
    shell(g, h, ph, 0.13, m["a"], closed=False, hi=(0.42, 4), lift=0.012)
    for y in (0.13, 0.42):
        rim(g, h, ph, lambda p, y=y: y, m["b"], width=0.034, lift=0.040, closed=False)
    if fan:
        for i in range(5):
            a = math.radians(-60 + 30 * i)
            d = Vector((-0.45, math.sin(a), math.cos(a)))
            o = Vector((-0.235, 0.275, 0.04))
            leaf(g, [o, o + d * 0.10 * k, o + d * 0.19 * k], [0.03, 0.045, 0.004], (-1, 0, -0.4), 0.018, m["b"] if i % 2 else m["a"], n=5)
        orc.ellipsoid(g, (-0.27, 0.275, 0.03), (0.035, 0.05, 0.05), m["b"], u=8, v=5)
    return g


def vambrace(kit, m, edge=True, blades=0):
    g = orc.Geo()
    h = kit.fore
    h2 = Fit([kit.geo("Human_LeftLowerArm")], -0.54, 0.30, shape=lambda p, y: 0.030 * tent(math.remainder(p + SIDE, TAU), 0.7) + 0.020 * max(0, (-0.36 - y) / 0.14))
    ph = around(step=0.25)
    hi = lambda p: 0.06 + 0.08 * gs(math.remainder(p + SIDE, TAU), 0.8)  # noqa: E731
    shell(g, h2, ph, -0.48, m["a"], hi=(hi, 5), lift=0.010, th=0.024)
    if edge:
        rim(g, h2, ph, lambda p: -0.48, m["b"], width=0.042, up=0.02)
        rim(g, h2, ph, hi, m["b"], width=0.042, up=-0.015)
        for y in (-0.30, -0.12):
            strip(g, h2.path([(p, y) for p in ph], 0.033), 0.024, m["b"], hi=0.012, closed=True)
    for k in range(blades):
        o = h.at(-SIDE, -0.32 + 0.16 * k, 0.04)
        leaf(g, [o, o + Vector((-0.12, 0.07, 0.03)), o + Vector((-0.17, 0.24, 0.05))], [0.07, 0.05, 0.004], (0, 0, 1), 0.02, m["b"], n=5)
    return g


def rerebrace(kit, m, lo=-0.24, hi=0.20):
    g = orc.Geo()
    ph = around(step=0.28)
    shell(g, kit.arm, ph, lo, m["a"], hi=(hi, 3), lift=0.008, th=0.02)
    rim(g, kit.arm, ph, lambda p: lo, m["b"], width=0.034, lift=0.028, up=0.012)
    return g


def cuisse(kit, m, back=2.2):
    g = orc.Geo()
    h = Fit([kit.geo("Human_LeftUpperLeg")], -0.50, 0.50, shape=lambda p, y: 0.030 * tent(p, 0.6) * min(1.0, max(0.0, (0.3 - y) / 0.4)))
    ph = arc(back, step=0.22, mid=-0.35)
    hi = lambda p: 0.20 + 0.10 * gs(math.remainder(p + SIDE, TAU), 0.9) - 0.05 * gs(p, 0.6)  # noqa: E731
    shell(g, h, ph, -0.30, m["a"], closed=False, hi=(hi, 4), lift=0.010, th=0.024)
    rim(g, h, ph, hi, m["b"], closed=False, width=0.036, up=-0.01)
    lames(g, h, arc(1.75, step=0.22, mid=-0.2), 2, -0.40, -0.24, m["a"], m["b"], closed=False, lift=0.022, step=0.012)
    for y in (-0.16, 0.08):  # straps behind
        strip(g, kit.thigh.path([(p, y) for p in arc(1.0, step=0.25, mid=PI - 0.35)], 0.012), 0.06, "C_Leather", hi=0.018)
    return g


def poleyn(kit, m, wing=True, spike=0.0, face=False):
    """Knee cop in the shin frame."""
    g = orc.Geo()
    y0 = hb.att("LeftLowerLeg", "LeftKneeRigAttachment").y
    h = Hull([(y0 - 0.20, 0.265, 0.265, 0.27), (y0, 0.315, 0.345, 0.30), (y0 + 0.20, 0.275, 0.285, 0.29)],
             warp=lambda v, p, y: v + Vector((0, 0, -0.10 * tent(p, 0.9) * gs(y - y0, 0.13))))
    ph = arc(1.6, step=0.2, mid=-0.1)
    lo, hi = (lambda p: y0 - 0.17 - 0.06 * tent(p, 0.7)), (lambda p: y0 + 0.17 + 0.05 * tent(p, 0.7))
    shell(g, h, ph, lo, m["a"], closed=False, hi=(hi, 6), lift=0.0)
    rim(g, h, ph, lo, m["b"], width=0.042, closed=False, up=0.015)
    rim(g, h, ph, hi, m["b"], width=0.042, closed=False, up=-0.015)
    if wing:
        for i in range(5):
            a = math.radians(-64 + 32 * i)
            d = Vector((-0.35, math.sin(a), math.cos(a)))
            o = Vector((-0.30, y0, 0.03))
            leaf(g, [o, o + d * 0.12, o + d * 0.23], [0.035, 0.056, 0.004], (-1, 0, -0.3), 0.02, m["b"] if i % 2 else m["a"], n=5)
        orc.ellipsoid(g, (-0.325, y0, 0.0), (0.035, 0.062, 0.062), m["b"], u=8, v=5)
    if spike:
        o = h.at(0, y0, 0.0)
        horn(g, [o, o + Vector((0, 0.03, -spike * 0.5)), o + Vector((0, 0.10, -spike))], 0.09, 0.006, m["b"], n=6, segs=6)
    return g


def greave(kit, m, closed=True, spikes=0, muscle=False):
    g = orc.Geo()

    def shape(p, y):
        if muscle:
            a = abs(math.remainder(p, TAU))
            return (0.045 * tent(p, 0.45) + 0.030 * gs(a - 1.0, 0.35) * gs(y - 0.10, 0.22) - 0.018 * gs(a - 0.55, 0.14) * gs(y, 0.3))
        return 0.045 * tent(p, 0.6)
    h = Fit([kit.geo("Human_LeftLowerLeg")], -0.60, 0.42, shape=shape)
    top = 0.42 if muscle else 0.24
    ph = around(step=0.2) if closed else arc(2.35, step=0.17)
    hi = lambda p: 0.10 + (top - 0.10) * max(0.0, math.cos(p)) ** 1.5  # noqa: E731
    lo = lambda p: -0.55 + 0.05 * abs(math.sin(p))  # noqa: E731
    shell(g, h, ph, lo, m["a"], closed=closed, hi=(hi, 9), lift=0.010, th=0.026)
    rim(g, h, ph, lo, m["b"], width=0.045, closed=closed, up=0.02)
    rim(g, h, ph, hi, m["b"], width=0.045, closed=closed, up=-0.02)
    if muscle:
        for y in (-0.35, -0.02):
            strip(g, h.path([(p, y) for p in arc(1.05, step=0.25, mid=PI)], 0.012), 0.055, "C_Leather", hi=0.018)
    else:
        strip(g, h.path([(0, -0.50 + 0.70 * k / 8) for k in range(9)], 0.034), 0.03, m["b"], hi=0.016)
    for k in range(spikes):
        o = h.at(-SIDE - 0.2, -0.22 + 0.17 * k, 0.03)
        leaf(g, [o, o + Vector((-0.10, 0.06, 0.03)), o + Vector((-0.15, 0.20, 0.06))], [0.06, 0.045, 0.004], (0, 0, 1), 0.02, m["b"], n=5)
    return g


def tasset(kit, m, count=3, long=0.42, half=0.72, mid=-0.45, top=0.46):
    """Hanging thigh plates, pointed, close to the leg."""
    g = orc.Geo()
    lames(g, kit.thigh, arc(half, step=0.18, mid=mid), 1, top - long, top - long * 0.55, m["a"], m["b"], closed=False, lift=0.052)
    for k in range(count):
        f = k / count
        lo = lambda p, f=f: top - long * (1 - f) - 0.12 * tent(p - mid, half)  # noqa: E731
        hi = lambda p, f=f: top - long * (1 - f) + long * (1 / count) + 0.04 - (0.10 * tent(p - mid, half) if f + 1 / count < 0.99 else 0.0)  # noqa: E731
        up = 0.072 - 0.012 * k
        shell(g, kit.thigh, arc(half, step=0.18, mid=mid), lo, m["a"], closed=False, hi=(hi, 2), lift=up, th=0.022)
        rim(g, kit.thigh, arc(half, step=0.18, mid=mid), lo, m["b"], width=0.036, lift=up + 0.022, closed=False, up=0.014)
    return g


def folds(x, seed, amp):
    return amp * (math.sin(6.3 * x + seed) + 0.5 * math.sin(13.0 * x + 2 * seed))


def torn(k, x, seed):
    return k * abs(noise.noise(Vector((x * 4.2, seed, 0.3)))) + 0.4 * k * abs(math.sin(x * 23 + seed))


def panel(width0, width1, top, bottom, z0, z1, mat, seed=0.0, tear=0.0, nu=14, nv=12, edge=None, amp=0.022):
    """Hanging cloth in the hips' frame: front (z < 0) or back."""
    g = orc.Geo()
    cols = []
    for i in range(nu + 1):
        u = 2 * i / nu - 1
        low = bottom + torn(tear, u, seed) - 0.05 * (1 - abs(u))
        col = []
        for j in range(nv + 1):
            t = j / nv
            y = top + (low - top) * t
            x = u * (width0 + (width1 - width0) * t) / 2
            z = z0 + (z1 - z0) * t ** 0.8
            col.append(Vector((x, y, z + folds(u, seed, amp) * t - math.copysign(0.10, z0) * u * u * (1 - 0.4 * t))))
        cols.append(col)

    def m_(i, j):
        return edge if edge and (i in (0, nu - 1) or j == nv - 1) else mat
    cloth(g, cols, m_)
    return g


def cape(m, bottom, tear=0.0, shoulder=False, seed=1.0, edge=None):
    """Short cape in the UpperTorso frame, hung from collar and shoulders."""
    g = orc.Geo()
    h = Hull([(-2.4, 1.02, 0.6, 1.00), (-1.2, 0.94, 0.6, 0.80), (-0.4, 0.92, 0.6, 0.72), (0.25, 0.90, 0.55, 0.70), (0.52, 0.84, 0.5, 0.67), (0.70, 0.64, 0.46, 0.58),
              (0.86, 0.46, 0.42, 0.46)], warp=lambda v, p, y: v * 1.0 + Vector((math.sin(p), 0, -math.cos(p))) * folds(p * 1.3, seed, 0.045) * min(1.0, max(0.0, (0.4 - y) / 1.0)))
    ph = arc(1.75, step=0.1, mid=PI)
    n = 14
    cols = []
    for p in ph:
        low = bottom + torn(tear, p, seed) + 0.10 * ((p - PI) / 1.75) ** 2
        cols.append([h.pos(p, 0.83 + (low - 0.83) * j / n) for j in range(n + 1)])
    last = len(ph) - 2
    cloth(g, cols, lambda i, j: edge if edge and (j == n - 1 or i in (0, last)) else m["c2"] if (i // 3) % 3 == 1 else m["c"])
    for s in (-1, 1):
        orc.ellipsoid(g, h.pos(PI + s * 1.72, 0.74), (0.09, 0.09, 0.07), m["b"], u=10, v=5)
    return g


def belt(h, y, mat, plate_, width=0.13, lift=0.03):
    g = orc.Geo()
    strip(g, h.path([(p, y) for p in around(step=0.17)], lift), width, mat, hi=0.03, closed=True)
    c, n = h.at(0, y, lift + 0.05), h.normal(0, y)
    strip(g, [(c + Vector((x, y_, 0)), n) for x, y_ in ((-0.10, -0.07), (0.10, -0.07), (0.10, 0.07), (-0.10, 0.07))], 0.035, plate_, hi=0.02, closed=True)
    leaf(g, [c - Vector((0.08, 0, 0)), c, c + Vector((0.08, 0, 0))], [0.018, 0.018, 0.018], n, 0.02, plate_, n=3)
    return g


def common_steel(out, kit, m, boots=None):
    """Hands and feet of the kit, in the style's colours."""
    table = {ha.METAL: m["a"], ha.BRASS: m["b"], ha.DARK: m["d"], ha.LEATHER: "C_LeatherDark"}
    out["Gauntlet"] = ("Hand", tinted(ha.gauntlet(kit.wrist), table))
    out["Sabaton"] = ("Foot", tinted(ha.sabaton(kit.foot), boots or table))


def royal(kit):
    """A: king's guard."""
    m = STEEL
    limb, body = {}, {}

    def shape(p, y):
        a = abs(p)
        front = max(0.0, math.cos(p))
        return (0.050 * tent(p, 0.5) * math.sin(PI * min(1, max(0, (y + 0.7) / 1.3))) + 0.050 * front * gs(y - 0.22, 0.24)
                + 0.022 * gs(a - 0.55, 0.3) * gs(y - 0.27, 0.16) + 0.02 * gs(a - 2.5, 0.35) * gs(y - 0.3, 0.2))
    h = kit.chest(shape)
    g = orc.Geo()
    ph = around(step=0.14)
    lames(g, h, ph, 4, -0.80, -0.22, m["a"], m["b"], point=0.0, lift=0.0, step=0.010)
    lo = lambda p: -0.27 + 0.10 * abs(math.sin(p)) - 0.26 * tent(p, 0.8) - 0.18 * tent(math.remainder(p - PI, TAU), 0.8)  # noqa: E731
    hi = neckline(0.52, 0.70, 0.64)
    shell(g, h, ph, lo, m["a"], hi=(hi, 9), lift=0.045)
    rim(g, h, ph, lo, m["b"], width=0.06, lift=0.075, up=0.02)
    rim(g, h, ph, hi, m["b"], width=0.05, lift=0.075, up=-0.02)
    for s in (-1, 1):  # gold rays from the breastbone to the shoulders
        for k in range(4):
            pts = [h.at(s * (0.07 + 0.03 * k), 0.02 + 0.07 * k, 0.075), h.at(s * (0.42 - 0.04 * k), 0.10 + 0.12 * k, 0.078),
                   h.at(s * (0.92 - 0.16 * k), 0.27 + 0.085 * k, 0.075)]
            leaf(g, pts, [0.012, 0.036, 0.004], h.normal(s * 0.45, 0.25), 0.016, m["b"], n=7)
    leaf(g, [h.at(0, 0.40, 0.08), h.at(0, 0.10, 0.10), h.at(0, -0.42, 0.08)], [0.004, 0.075, 0.045, 0.004], (0, 0, -1), 0.045, m["b"], n=8)
    orc.ellipsoid(g, h.at(0, 0.12, 0.13), (0.045, 0.065, 0.03), "C_Gem", u=8, v=6)
    gorget(g, m["a"], m["b"])
    body["Chest"] = ("UpperTorso", g)
    body["Belt"] = ("UpperTorso", belt(h, -0.79, "C_Leather", m["b"]))
    f = orc.Geo()
    lames(f, kit.hipfit, around(step=0.18), 3, -0.27, 0.27, m["a"], m["b"], lift=0.012, step=0.016, flare=0.012)
    body["Fauld"] = ("LowerTorso", f)
    body["TabardFront"] = ("LowerTorso", panel(0.44, 0.56, 0.06, -1.30, -0.52, -0.66, m["c"], 0.4, edge=m["b"]))
    body["TabardBack"] = ("LowerTorso", panel(0.50, 0.66, 0.06, -1.20, 0.52, 0.66, m["c"], 1.4, edge=m["b"]))
    body["Cape"] = ("UpperTorso", cape(m, -1.35, edge=m["b"]))
    limb["Pauldron"] = ("UpperArm", pauldron(kit, m, 1.0))
    limb["Rerebrace"] = ("UpperArm", rerebrace(kit, m))
    limb["Couter"] = ("LowerArm", couter(kit, m))
    limb["Vambrace"] = ("LowerArm", vambrace(kit, m))
    limb["Cuisse"] = ("UpperLeg", cuisse(kit, m))
    limb["Tasset"] = ("UpperLeg", tasset(kit, m, mid=-0.62, half=0.66))
    limb["Poleyn"] = ("LowerLeg", poleyn(kit, m))
    limb["Greave"] = ("LowerLeg", greave(kit, m))
    common_steel(limb, kit, m)
    return body, limb, {}


def soldier(kit):
    """B: worn, mismatched, leather and quilt."""
    m = {"a": "C_Worn", "b": "C_WornDark", "c": "C_RedDark", "c2": "C_RedDark", "d": "C_BatteredDark"}
    r = {**m, "a": "C_Battered", "b": "C_Rust"}
    body, limb, one = {}, {}, {}

    def quilt(p, y):
        return 0.018 * abs(math.sin(10 * p))
    h = kit.chest(quilt)
    g = orc.Geo()
    ph = around(step=0.105)
    shell(g, h, ph, -0.86, lambda p, j: "C_QuiltDark" if noise.noise(Vector((p, j * 0.5, 1))) < -0.38 else "C_Quilt", hi=(neckline(0.62, 0.72, 0.68), 12), th=0.028)
    body["Quilt"] = ("UpperTorso", g)
    skirt = Hull([(-0.65, 0.95, 0.52, 0.56), (-0.20, 0.91, 0.49, 0.53), (0.24, 0.79, 0.43, 0.47)],  # one bell, not two legs
                 warp=lambda v, p, y: v + Vector((math.sin(p), 0, -math.cos(p))) * 0.018 * abs(math.sin(10 * p)))
    g = orc.Geo()
    ph2 = fill([-PI, 0.0, PI], 0.105)
    low = lambda p: -0.62 + torn(0.16, p, 2.0)  # noqa: E731
    shell(g, skirt, ph2[:-1], low, lambda p, j: "C_QuiltDark" if j == 0 else "C_Quilt", hi=(0.24, 6), th=0.03)
    hem = Hull([(-0.95, 0.91, 0.48, 0.52), (-0.30, 0.88, 0.45, 0.49), (0.2, 0.76, 0.40, 0.44)])  # old mail showing below the quilt
    mail(g, hem, around(step=0.12), lambda p: -0.80 + torn(0.10, p, 6.0), -0.30, 8, lift=-0.02, colours=("C_WornDark", "C_BatteredDark"))
    body["Skirt"] = ("LowerTorso", g)
    plate_ = kit.chest(lambda p, y: 0.030 + 0.060 * tent(p, 0.8) * math.sin(PI * min(1, max(0, (y + 0.6) / 1.1))) + 0.04 * max(0, math.cos(p)) * gs(y - 0.2, 0.25))
    g = orc.Geo()
    ph3 = arc(1.30, step=0.12)
    lo = lambda p: -0.40 - 0.10 * tent(p, 1.0) + 0.14 * (abs(p) / 1.3) ** 3 + 0.05 * gs(p - 0.7, 0.10)  # noqa: E731
    hi = lambda p: 0.47 - 0.05 * gs(p, 0.6) - 0.12 * (abs(p) / 1.3) ** 4  # noqa: E731
    shell(g, plate_, ph3, lo, m["a"], closed=False, hi=(hi, 9), lift=0.03)
    ring = [(p, lo(p)) for p in ph3] + [(p, hi(p)) for p in reversed(ph3)]
    strip(g, plate_.path(ring, 0.06), 0.05, m["b"], hi=0.016, closed=True)
    for s in (-1, 1):
        strip(g, plate_.path([(s * p, y) for p, y in ((0.80, 0.36), (0.95, 0.52), (1.2, 0.66), (1.55, 0.72), (1.95, 0.68), (2.3, 0.52), (2.6, 0.2), (2.75, -0.2), (2.7, -0.55))], 0.055),
              0.10, "C_Leather", hi=0.02)
        for p in (1.1, 0.35):
            dot(g, plate_.at(s * p, hi(p) - 0.06, 0.07), 0.028, "C_Tarnish")
    strip(g, plate_.path([(p, -0.30 + 0.05 * math.sin(p)) for p in fill([1.25, TAU - 1.25], 0.2)], 0.045), 0.09, "C_Leather", hi=0.02)
    for k in range(3):  # sword scars
        strip(g, plate_.path([(-0.55 + 0.30 * k + 0.05 * i, 0.22 - 0.07 * i - 0.10 * k) for i in range(4)], 0.062), [0.004, 0.018, 0.014, 0.003], "C_Scratch", hi=0.006)
    body["Breast"] = ("UpperTorso", g)
    g = belt(h, -0.72, "C_LeatherDark", "C_Tarnish", 0.15)
    sling = [(p, -0.30 + 0.56 * math.sin(p + 2.5)) for p in around(step=0.15)]  # over the breastplate, not under it
    strip(g, [(h.at(p, y, 0.10 + 0.115 * max(0.0, math.cos(p)) ** 0.5), h.normal(p, y)) for p, y in sling], 0.085, "C_LeatherDark", hi=0.025, closed=True)
    hb.sweep(g, [(0.50, -0.80, -0.32), (0.56, -0.92, -0.36), (0.57, -1.06, -0.35)], [0.11, 0.13, 0.10], "C_Leather", segs=8)
    body["Belts"] = ("UpperTorso", g)
    scarf = Hull([(0.50, 0.54, 0.43, 0.44), (0.66, 0.50, 0.44, 0.44), (0.80, 0.42, 0.40, 0.40), (0.97, 0.33, 0.34, 0.35)],
                 warp=lambda v, p, y: v + Vector((math.sin(p), 0, -math.cos(p))) * 0.028 * math.sin(38 * y + 2.5 * math.sin(p)))
    g = orc.Geo()
    shell(g, scarf, around(step=0.18), lambda p: 0.55 - 0.20 * gs(p, 0.5) + torn(0.05, p, 4), "C_RedDark", hi=(0.93, 9), th=0.03, lift=0.02)
    for x, long in ((0.16, 0.72), (0.34, 0.50)):  # ends thrown over the shoulder
        leaf(g, [(x, 0.74, 0.36), (x * 1.1, 0.62, 0.56), (x * 1.25, 0.30, 0.60), (x * 1.4, 0.70 - long, 0.60)], [0.06, 0.11, 0.13, 0.05], (0, 0, 1),
             0.022, "C_RedDark", n=8)
    body["Scarf"] = ("UpperTorso", g)

    def sleeve(fit, lo_, hi_, n):
        s = orc.Geo()
        q = Fit([fit], lo_, hi_, shape=lambda p, y: 0.014 * abs(math.sin(24 * y)), axis=kit.arm.axis if n else None)
        shell(s, q, around(step=0.25), lo_ + 0.01, "C_Quilt", hi=(hi_, 14), th=0.028, lift=0.004)
        return s
    limb["SleeveUp"] = ("UpperArm", sleeve(kit.geo("Human_LeftUpperArm"), -0.40, 0.54, 1))
    one["SleeveLow_Left"] = ("LeftLowerArm", sleeve(kit.geo("Human_LeftLowerArm"), -0.50, 0.29, 0))
    # left: old steel shoulder; right: leather one
    one["Pauldron_Left"] = ("LeftUpperArm", pauldron(kit, r, 1.0, 4))
    lea = tinted(pauldron(kit, {"a": "C_Leather", "b": "C_LeatherDark", "d": "C_LeatherDark"}, 0.96, 3, ridge=False), {})
    for i in range(7):
        a = -SIDE + (i - 3) * 0.42
        cap_ = Hull([(0.2, 0.335, 0.33, 0.33), (0.4, 0.33, 0.325, 0.325)], cx=-0.02)
        dot(lea, cap_.at(a, 0.33, 0.085), 0.03, "C_Tarnish")
    one["Pauldron_Right"] = ("RightUpperArm", lea.mirrored_x())
    one["Vambrace_Right"] = ("RightLowerArm", merge(vambrace(kit, r), couter(kit, m, fan=False)).mirrored_x())
    w = orc.Geo()
    for k in range(6):  # leather wraps on the shield arm
        strip(w, kit.fore.path([(p, -0.42 + 0.085 * k + 0.03 * math.sin(p + k)) for p in around(step=0.28)], 0.035), 0.075, "C_LeatherDark" if k % 2 else "C_Leather", hi=0.018, closed=True)
    one["Wraps_Left"] = ("LeftLowerArm", w)
    one["Poleyn_Left"] = ("LeftLowerLeg", poleyn(kit, m, wing=False))
    one["Greave_Right"] = ("RightLowerLeg", merge(greave(kit, r, closed=False), poleyn(kit, r, wing=True)).mirrored_x())
    b = orc.Geo()
    shell(b, kit.shin, around(step=0.22), -0.60, "C_LeatherDark", hi=(lambda p: 0.10 + 0.03 * math.sin(3 * p), 7), lift=0.012, th=0.03)
    for k in range(4):
        strip(b, kit.shin.path([(p, -0.42 + 0.15 * k) for p in around(step=0.25)], 0.04), 0.045, "C_Leather", hi=0.016, closed=True)
    one["Boot_Left"] = ("LeftLowerLeg", b)
    b2 = orc.Geo()
    shell(b2, kit.shin, around(step=0.22), -0.60, "C_LeatherDark", hi=(-0.05, 5), lift=0.0, th=0.014)
    one["Boot_Right"] = ("RightLowerLeg", b2.mirrored_x())
    boots = {ha.METAL: "C_LeatherDark", ha.BRASS: "C_Leather", ha.DARK: "C_Leather", ha.LEATHER: "C_Leather"}
    limb["Shoe"] = ("Foot", tinted(ha.sabaton(kit.foot), boots))
    gl = tinted(ha.gauntlet(kit.wrist), {ha.METAL: "C_Leather", ha.BRASS: "C_LeatherDark", ha.LEATHER: "C_LeatherDark"})
    limb["Glove"] = ("Hand", gl)
    return body, limb, one


def brute(kit):
    """C: the boss. Heavy on purpose."""
    m = IRON
    body, limb = {}, {}

    def shape(p, y):
        return 0.09 * tent(p, 0.75) * math.sin(PI * min(1, max(0, (y + 0.7) / 1.3))) + 0.07 * max(0.0, math.cos(p)) * gs(y - 0.18, 0.3)
    h = kit.chest(shape)
    g = orc.Geo()
    ph = around(step=0.15)
    lames(g, h, ph, 3, -0.82, -0.25, m["a"], m["b"], point=0.12, lift=0.01, step=0.018, half=0.8)
    lo = lambda p: -0.30 - 0.22 * tent(p, 0.9) + 0.08 * abs(math.sin(p))  # noqa: E731
    hi = neckline(0.54, 0.70, 0.66)
    shell(g, h, ph, lo, m["a"], hi=(hi, 8), lift=0.06, th=0.04)
    rim(g, h, ph, lo, m["b"], width=0.07, lift=0.10, up=0.02)
    for s in (-1, 1):  # slashed ribs of iron over the breast
        for k in range(4):
            pts = [h.at(s * 0.09, 0.40 - 0.18 * k, 0.10), h.at(s * 0.42, 0.42 - 0.15 * k, 0.13), h.at(s * 0.86, 0.52 - 0.13 * k, 0.09)]
            leaf(g, pts, [0.01, 0.062, 0.045, 0.004], h.normal(s * 0.45, 0.2), 0.045, m["b"] if k == 0 else m["a"], n=7, mat2=m["b"])
    orc.ellipsoid(g, h.at(0, 0.18, 0.13), (0.10, 0.13, 0.05), m["g"], u=10, v=6)
    orc.ellipsoid(g, h.at(0, 0.18, 0.17), (0.045, 0.065, 0.03), "C_Ember_Neon", u=8, v=5)
    col = Hull([(0.52, 0.66, 0.44, 0.46), (0.72, 0.52, 0.42, 0.46), (0.92, 0.50, 0.48, 0.52), (1.14, 0.56, 0.58, 0.62)])
    top = lambda p: 0.80 + 0.30 * (0.5 - 0.5 * math.cos(p))  # noqa: E731  high collar behind the head
    shell(g, col, ph, 0.56, m["a"], hi=(top, 5), lift=0.02, th=0.035)
    rim(g, col, ph, top, m["b"], width=0.05, lift=0.055, up=-0.02)
    body["Chest"] = ("UpperTorso", g)
    fur = orc.Geo()
    for ring in range(2):
        for i in range(34):
            p = TAU * (i + 0.5 * ring) / 34
            o = Vector((0.62 * math.sin(p), 0.66 - 0.05 * ring, -0.45 * math.cos(p) + 0.02))
            d = Vector((math.sin(p), 0, -math.cos(p)))
            long = 0.30 + 0.07 * math.sin(i * 2.3)
            leaf(fur, [o - d * 0.08, o + d * 0.13 + Vector((0, 0.05 - 0.05 * ring, 0)), o + d * 0.21 + Vector((0, -long + 0.05, 0))], [0.05, 0.07, 0.004], d + Vector((0, 0.6, 0)), 0.04,
                 "C_FurLight" if (i + ring) % 3 == 0 else "C_Fur", n=5)
    body["Fur"] = ("UpperTorso", fur)
    g = belt(h, -0.76, "C_LeatherDark", m["g"], 0.18, lift=0.085)
    body["Belt"] = ("UpperTorso", g)
    f = orc.Geo()
    lames(f, kit.hipfit, around(step=0.18), 3, -0.32, 0.28, m["a"], m["b"], lift=0.02, step=0.026, flare=0.02)
    body["Fauld"] = ("LowerTorso", f)
    body["ClothFront"] = ("LowerTorso", panel(0.50, 0.62, 0.06, -1.32, -0.60, -0.70, m["c"], 0.7, tear=0.30))
    body["Cape"] = ("UpperTorso", cape({**m, "c2": "C_BlackCloth"}, -2.15, tear=0.75, seed=3.1))
    limb["Pauldron"] = ("UpperArm", pauldron(kit, m, 1.28, 4, spikes=3))
    limb["Rerebrace"] = ("UpperArm", rerebrace(kit, m))
    limb["Couter"] = ("LowerArm", couter(kit, m, k=1.4))
    limb["Vambrace"] = ("LowerArm", vambrace(kit, m, blades=3))
    limb["Cuisse"] = ("UpperLeg", cuisse(kit, m))
    limb["Tasset"] = ("UpperLeg", tasset(kit, m, 3, 0.56, 0.80, mid=-0.62))
    limb["Poleyn"] = ("LowerLeg", poleyn(kit, m, spike=0.26))
    limb["Greave"] = ("LowerLeg", greave(kit, m, spikes=3))
    common_steel(limb, kit, m)
    return body, limb, {}


def muscles(p, y):
    """Modelled anatomy of the bronze cuirass."""
    a = abs(p)
    back = PI - a
    r = 0.012
    r += 0.075 * gs(a - 0.50, 0.36) * gs(y - 0.27, 0.17)  # chest
    r -= 0.030 * gs(a, 0.07) * gs(y - 0.20, 0.32)  # breastbone
    r -= 0.030 * gs(y - 0.055 - 0.05 * a, 0.035) * gs(a - 0.45, 0.50)  # fold under the chest
    for k, w in ((0, 0.9), (1, 1.0), (2, 1.0)):  # belly
        r += 0.036 * w * gs(a - 0.21, 0.13) * gs(y + 0.09 + 0.175 * k, 0.066)
    r -= 0.022 * gs(a, 0.05) * gs(y + 0.30, 0.30)
    r += 0.030 * gs(a - 0.95, 0.22) * gs(y + 0.18 + 0.10 * math.sin(a * 18), 0.24)  # ribs and flank
    r += 0.040 * gs(a - 0.62, 0.20) * gs(y + 0.62, 0.12)  # hip line
    r += 0.045 * gs(back - 0.55, 0.32) * gs(y - 0.30, 0.22) - 0.035 * gs(back, 0.09) * gs(y, 0.5)
    r += 0.030 * gs(back - 0.95, 0.3) * gs(y - 0.02, 0.25)
    return 0.012 + 1.75 * (r - 0.012)


def pteruges(g, h, phis_, top, long, lift, m, width, tip=True, swing=0.10):
    for i, p in enumerate(phis_):
        o, n = h.at(p, top, lift), Vector((math.sin(p), 0, -math.cos(p)))
        ln = long * (1 + 0.02 * (-1) ** i)
        path = [(o + n * swing * (k / 5) ** 1.2 + Vector((0, -ln * k / 5, 0)), n) for k in range(6)]
        strip(g, path, width, "C_Leather" if i % 2 else "C_LeatherDark", hi=0.018, lo=-0.006)
        if tip:
            q = path[-1][0] + n * 0.014
            strip(g, [(q + Vector((0, 0.09, 0)), n), (q + Vector((0, 0.02, 0)), n), (q - Vector((0, 0.05, 0)), n)], [width * 1.06, width * 1.06, width * 0.4], m["b"], hi=0.018)
            dot(g, path[2][0] + n * 0.022, 0.024, m["b"])


def ancient(kit):
    """D: bronze of the old cities."""
    m = BRONZE
    body, limb = {}, {}
    h = kit.chest(muscles)
    g = orc.Geo()
    ph = around(step=0.07)
    lo = lambda p: -0.72 - 0.15 * gs(p, 0.55) - 0.06 * gs(math.remainder(p - PI, TAU), 0.6) + 0.06 * gs(abs(p) - 1.3, 0.4)  # noqa: E731
    hi = neckline(0.55, 0.70, 0.66)
    shell(g, h, ph, lo, m["a"], hi=(hi, 26), lift=0.015)
    rim(g, h, ph, lo, m["b"], width=0.07, lift=0.045, up=0.025)
    rim(g, h, ph, hi, m["b"], width=0.065, lift=0.045, up=-0.025)
    for s in (-1, 1):  # shoulder yokes tied to the breast, and side hinges
        strip(g, h.path([(s * p, y) for p, y in ((0.52, 0.30), (0.66, 0.44), (0.95, 0.60), (1.45, 0.70), (1.95, 0.69), (2.3, 0.56), (2.5, 0.38))], 0.05),
              [0.10, 0.17, 0.21, 0.22, 0.21, 0.18, 0.12], m["a"], hi=0.03, edge=m["b"])
        dot(g, h.at(s * 0.50, 0.28, 0.08), 0.045, m["b"])
        for y in (-0.05, -0.40):
            strip(g, h.path([(s * p, y) for p in (1.35, 1.5, 1.65, 1.8)], 0.045), 0.08, m["b"], hi=0.02)
        for k in range(2):  # chased scrolls above the chest
            sp = [(s * (0.30 + 0.16 * k + (0.13 - 0.012 * i) * math.cos(0.8 * i)), 0.44 - 0.02 * k + (0.07 - 0.006 * i) * math.sin(0.8 * i)) for i in range(9)]
            strip(g, h.path(sp, 0.046), along([0.03, 0.022, 0.008], 8), m["b"], hi=0.012)
    strip(g, h.path([(p, -0.60 + 0.04 * math.cos(p)) for p in around(step=0.16)], 0.045), 0.10, m["c"], hi=0.03, closed=True)  # knotted sash
    knot = h.at(0.35, -0.58, 0.09)
    orc.ellipsoid(g, knot, (0.07, 0.06, 0.05), m["c"], u=8, v=5)
    for d in (-0.05, 0.05):
        leaf(g, [knot, knot + Vector((d, -0.16, -0.05)), knot + Vector((d * 2.2, -0.46, -0.06))], [0.035, 0.05, 0.02], (0, 0, -1), 0.018, m["c"], n=6)
    body["Cuirass"] = ("UpperTorso", g)
    f = orc.Geo()
    ring = Fit(kit.hips, -0.55, 0.32, passes=4)
    pteruges(f, ring, [TAU * (i + 0.5) / 22 for i in range(22)], 0.13, 0.66, 0.030, m, 0.155, swing=0.12)
    pteruges(f, ring, [TAU * i / 22 for i in range(22)], 0.15, 0.40, 0.075, m, 0.150, swing=0.10)
    under = Fit(kit.hips, -0.55, 0.32, passes=4, shape=lambda p, y: 0.03 * max(0.0, 0.13 - y))
    shell(f, under, around(step=0.18), lambda p: -0.60, m["c2"], hi=(0.16, 6), lift=-0.01, th=0.02)
    strip(f, ring.path([(p, 0.13) for p in around(step=0.18)], 0.08), 0.10, m["b"], hi=0.03, closed=True)
    body["Skirt"] = ("LowerTorso", f)
    s = orc.Geo()
    ah = Hull([(0.05, 0.27, 0.27, 0.27), (0.35, 0.265, 0.255, 0.255), (0.45, 0.25, 0.24, 0.24)], dome=(0.38, 0.635, 2.0, 0.5, 0), cx=0.03)
    ps = arc(2.1, step=0.2, mid=-SIDE)
    pteruges(s, ah, arc(1.55, step=0.32, mid=-SIDE), 0.40, 0.42, 0.012, m, 0.115, swing=0.05)
    shell(s, ah, ps, lambda p: [0.30 - 0.05 * tent(p + SIDE, 1.5), 0.38, *rise(0.38, 0.634, 5)], m["a"], closed=False, lift=0.035)
    rim(s, ah, ps, lambda p: 0.30 - 0.05 * tent(p + SIDE, 1.5), m["b"], closed=False, width=0.05, lift=0.065, up=0.015)
    limb["Shoulder"] = ("UpperArm", s)
    limb["Vambrace"] = ("LowerArm", vambrace(kit, m))
    limb["Greave"] = ("LowerLeg", greave(kit, m, closed=False, muscle=True))
    boots = {ha.METAL: "C_Leather", ha.BRASS: "C_LeatherDark", ha.DARK: "C_LeatherDark", ha.LEATHER: "C_Leather"}
    limb["Sandal"] = ("Foot", tinted(ha.sabaton(kit.foot), boots))
    body["Cape"] = ("UpperTorso", cape({**m}, -1.55, seed=2.3, edge=None))
    return body, limb, {}


STYLES = {  # builder, German name, helmet number, body, part-colour of the body under the armour, face hidden
    "A": (royal, "A Königsgarde", 5, "concept-slim", "C_Suit", False),
    "B": (soldier, "B Alter Söldner", 9, "concept-slim", "C_QuiltDark", False),
    "C": (brute, "C Kriegsherr (Boss)", 10, "concept-boss", "C_IronDark", True),
    "D": (ancient, "D Bronzekrieger", 7, "concept-slim", None, False),
}


# --------------------------------------------------------------------------- scene
SMOOTH = math.radians(34)


def mesh_of(name, geo, scale=(1, 1, 1), wear=0, seed=0.0):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(orc.to_blender((v.x * scale[0], v.y * scale[1], v.z * scale[2]))) for v in geo.verts], [], geo.faces)
    names = list(dict.fromkeys(geo.mats))
    for n in names:
        me.materials.append(cc.material(n))
    for poly, n in zip(me.polygons, geo.mats):
        poly.material_index = names.index(n)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-6, edges=bm.edges)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if wear:
        weather(bm, me, wear, seed)
    bm.to_mesh(me)
    bm.free()
    me.shade_smooth()
    me.set_sharp_from_angle(angle=SMOOTH)
    return me


WEAR = {  # level -> material swaps
    1: {"C_Steel": "C_Worn", "C_Gold": "C_Tarnish", "C_SteelDark": "C_WornDark", "C_Blue": "C_BlueDark"},
    2: {"C_Steel": "C_Battered", "C_Gold": "C_TarnishDark", "C_SteelDark": "C_BatteredDark", "C_Blue": "C_BlueDark", "C_Gem": "C_Void"},
    3: {},  # designs that are old from the start
}
GATE = {1: 0.62, 2: 0.36, 3: 0.44}


def weather(bm, me, level, seed):
    """Finer faces, then rust in clusters (more towards the bottom and on convex edges), scratches and dents."""
    for _ in range(5):
        long = [e for e in bm.edges if e.calc_length() > 0.042 * cc.STUD_M]
        if not long:
            break
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    slots = [m.name for m in me.materials]

    def slot(name):
        if name not in slots:
            slots.append(name)
            me.materials.append(cc.material(name))
        return slots.index(name)
    zs = [v.co.z for v in bm.verts]
    lo, span = min(zs), max(max(zs) - min(zs), 1e-6)
    metals = {"C_Worn", "C_WornDark", "C_Battered"} if level == 3 else {"C_Steel", "C_Gold", "C_SteelDark"}
    metal_verts = set()
    for f in bm.faces:
        old = slots[f.material_index]
        new = WEAR[level].get(old, old)
        if old in metals:
            metal_verts.update(f.verts)
            c = f.calc_center_median() / cc.STUD_M
            n = 0.75 * noise.fractal(c * 2.6 + Vector((seed, 2 * seed, 0)), 1.0, 2.0, 3) + 0.42 * noise.noise(c * 17)
            low = 1 - (f.calc_center_median().z - lo) / span
            sharp = max((e.calc_face_angle_signed(0.0) for e in f.edges), default=0.0) > 0.6
            v = n + 0.42 * low * low + (0.22 if sharp else 0.0)
            gate = GATE[level]
            if v > gate + 0.34 and level > 1:
                new = "C_RustDark"
            elif v > gate + 0.12:
                new = "C_Verdigris" if old == "C_Gold" else "C_Rust"
            elif v > gate:  # a stain round every rust patch
                new = "C_TarnishDark" if old == "C_Gold" else "C_Stain"
            elif old in ("C_Steel", "C_Worn"):
                k = noise.noise(Vector((c.x * 5 + c.z * 9, c.y * 5 + seed, c.z * 31 - c.x * 12)))
                if k > 0.56:
                    new = "C_Scratch"
        f.material_index = slot(new)
    bm.normal_update()
    amp = 0.036 if level == 2 else 0.014
    push = {}
    for v in metal_verts:
        c = v.co / cc.STUD_M
        n = noise.noise(c * 3.6 + Vector((7 + seed, 0, seed)))
        if n > 0.10:
            push[v] = -v.normal * (n - 0.10) * amp * 2.4 * cc.STUD_M
    if level == 2:  # notched rims
        for f in bm.faces:
            if slots[f.material_index] in ("C_TarnishDark", "C_Verdigris"):
                for v in f.verts:
                    k = noise.noise(v.co / cc.STUD_M * 6.5 + Vector((seed, 3, 1)))
                    if k > 0.30:
                        push[v] = (-v.normal * 0.045 + Vector((0, 0, 0.05))) * min(1.0, (k - 0.30) * 5) * cc.STUD_M
    for v, d in push.items():
        v.co += d


def put(col, name, mesh, matrix):
    o = bpy.data.objects.new(name, mesh)
    col.objects.link(o)
    o.matrix_world = matrix
    return o


def collection(label):
    col = bpy.data.collections.new(label)
    bpy.context.scene.collection.children.link(col)
    return col


class Studio:
    def __init__(self, args):
        self.args = args
        self.items = slim_items()
        self.kit = Kit(self.items)
        self.meshes, self.tris, self.pieces, self.extra, self.live = {}, {}, {}, {}, []
        for no, _n, fn, m, _hid, _col in HELMETS:
            self.add(f"Helm{no}", "Head", fn(m))
        for key, (fn, *_r) in STYLES.items():
            body, limb, one = fn(self.kit)
            names = []
            for n, (host, g) in body.items():
                names.append(self.add(f"{key}_{n}", host, g))
            for n, (host, g) in limb.items():
                other = g.mirrored_x()  # before add(): that one moves g to its own centre
                names += [self.add(f"{key}_{n}_Left", "Left" + host, g), self.add(f"{key}_{n}_Right", "Right" + host, other)]
            for n, (host, g) in one.items():
                names.append(self.add(f"{key}_{n}", host, g))
            self.pieces[key] = names
            self.tris[f"style {key} without helmet"] = sum(self.count(n) for n in names)

    def add(self, name, host, g):
        size, centre = hb.recentre(g)
        self.items[name] = {"geo": g, "size": size, "centre": centre, "host": host}
        if name.startswith("Helm"):
            self.tris[name] = self.count(name)
        return name

    def count(self, name):
        return sum(len(f) - 2 for f in self.items[name]["geo"].faces)

    def recoloured(self, name, under):
        """A body part in the colour worn under the armour."""
        key = f"{name}|{under}"
        if key not in self.items:
            src = self.items[name]
            g = orc.Geo()
            s = src["geo"]
            g.verts, g.faces, g.islands = s.verts, s.faces, s.islands
            g.mats = [under] * len(s.faces) if under else [{hb.SKIN: "Human_Skin_Medium"}.get(m, m) for m in s.mats]
            self.items[key] = {**src, "geo": g}
        return key

    def mesh(self, name, scale, wear=0):
        if name == "Helm9" or name.startswith("B_"):
            wear = 3
        key = (name, tuple(scale), wear)
        if key not in self.meshes:
            self.meshes[key] = mesh_of(name, self.items[name]["geo"], scale, wear, seed=(sum(map(ord, name)) % 17) * 0.7)
        return self.meshes[key]

    def figure(self, key, pose=None, turn=0, wear=0, drop=(), extra=(), helm=None):
        """One character of a style as a collection standing at the origin."""
        _fn, _name, own, body, under, hidden = STYLES[key]
        swaps = ["Concept_UpperTorso", "Concept_LowerTorso", hb.head_name("plain")]
        wear_names = [n for n in self.pieces[key] if n not in drop] + [f"Helm{helm or own}", *extra]
        placed = hb.assemble(self.items, body, swaps=swaps, addons=wear_names, pose=pose)[0]
        col = collection(f"C | {key}")
        spin = Matrix.Rotation(math.radians(turn), 4, "Z")
        for name, m, _v, s in placed:
            if name.startswith(("Human_", "Concept_")):
                part = self.items[name]["host"]
                tone = ("C_Void" if hidden else None) if part == "Head" else under
                if under is None and part in ("UpperTorso", "LowerTorso"):
                    tone = "C_RedDark"
                name = self.recoloured(name, tone)
            put(col, name, self.mesh(name, s, 0 if "|" in name else wear), spin @ orc.blender_matrix(m))
        return col

    def bust(self, no, turn=0):
        _no, _n, _fn, _m, hidden, with_collar = HELMETS[no - 1]
        col = collection(f"C | helm {no}")
        spin = Matrix.Rotation(math.radians(turn), 4, "Z")
        if with_collar and "Bust" not in self.items:
            g = orc.Geo()
            collar(g)
            size, centre = hb.recentre(g)
            self.items["Bust"] = {"geo": g, "size": size, "centre": centre, "host": "Head"}
        names = [self.recoloured(hb.head_name("plain"), "C_Void" if hidden else None), f"Helm{no}"] + (["Bust"] if with_collar else [])
        for n in names:
            put(col, n, self.mesh(n, (1, 1, 1)), spin @ Matrix.Translation(orc.to_blender(self.items[n]["centre"])))
        return col

    def current(self, items, body, turn=0):
        """The armour as it is in the kit today."""
        swaps, under, armour = hp.armoured(body)
        placed = hb.assemble(items, hp.table(body), swaps=swaps, addons=[*under, *armour])[0]
        col = collection(f"C | current {body}")
        spin = Matrix.Rotation(math.radians(turn), 4, "Z")
        for name, m, _v, s in placed:
            key = (f"old {name}", tuple(s), 0)
            if key not in self.meshes:
                src = items[name]["geo"]
                g = orc.Geo()
                g.verts, g.faces = src.verts, src.faces
                g.mats = ["Human_Skin_Medium" if x == hb.SKIN else x for x in src.mats]
                self.meshes[key] = mesh_of(name, g, s)
            put(col, name, self.meshes[key], spin @ orc.blender_matrix(m))
        return col

    # ----------------------------------------------------------------------- sheets
    def text(self, body, x, z, size, mat="C_Text_Neon", align="CENTER"):
        font = bpy.data.curves.new("text", "FONT")
        font.body, font.size, font.align_x = body, size, align
        font.materials.append(cc.material(mat))
        o = bpy.data.objects.new("text", font)
        self.stage.objects.link(o)
        o.location = (x, -3.0, z)
        o.rotation_euler = (SIDE, 0, 0)
        bpy.context.view_layer.update()
        return o

    def sheet(self, file, title, rows, gap=0.10, pixels=2000, label=0.085, align=False):
        """rows: lists of (collection, label). Packed by their real width; every image is cropped to its content."""
        self.stage = collection("C | text")
        bpy.context.view_layer.update()
        boxes = [[orc.world_bounds(c) for c, _l in row] for row in rows]
        gap *= 1.0
        widths = [[b[1].x - b[0].x for b in row] for row in boxes]
        if align:  # same column under each other
            n = max(len(w) for w in widths)
            best = [max(w[i] for w in widths if i < len(w)) for i in range(n)]
            widths = [best[:len(w)] for w in widths]
        total = max(sum(w) + gap * (len(w) - 1) for w in widths)
        z = 0.0
        head = total * 0.030
        z -= head * 1.5
        self.text(title, 0, z + head * 0.35, head)
        for row, box, wide in zip(rows, boxes, widths):
            spare = (total - sum(wide)) / (len(wide) + 1) if len(wide) > 1 else 0
            spare = min(spare, gap * 3)
            x = -(sum(wide) + spare * (len(wide) - 1)) / 2
            top, low = max(b[1].z for b in box), min(b[0].z for b in box)
            for (col, name), b, w in zip(row, box, wide):
                shift = Matrix.Translation((x + w / 2 - (b[0].x + b[1].x) / 2, 0, z - top))
                for o in col.objects:
                    o.matrix_world = shift @ o.matrix_world
                if name:
                    self.text(name, x + w / 2, z - (top - low) - label * total / 3.2, label * total / 3.6)
                x += w + spare
            z -= (top - low) + label * total / 3.2 + (label * total * 0.22 if any(n for _c, n in row) else 0) + gap * 0.35
        foot = head * 0.62
        self.text("concept, not QA'd", 0, z - foot * 0.35, foot, "C_Note_Neon")
        z -= foot * 1.0
        self.shoot(file, total * 1.03, -z, z / 2, pixels)
        for col in [c for row in rows for c, _l in row] + [self.stage]:
            for o in list(col.objects):
                bpy.data.objects.remove(o)
            bpy.data.collections.remove(col)

    def shoot(self, file, width, height, mid, pixels):
        a = self.args
        scene = cc.setup_render(threads=a.threads, resolution=100, samples=a.samples)
        px = int(pixels * a.size)
        scene.render.resolution_x, scene.render.resolution_y = px, int(px * height / width)
        light_world(scene.world)
        for name, power, d in (("Key", 2.5, (-1.0, -1.6, 1.7)), ("Fill", 0.6, (1.8, -1.6, 0.4)), ("RimL", 2.2, (-1.6, 1.7, 1.0)),
                               ("RimR", 2.2, (1.6, 1.6, 1.2))):
            o = cc._light(name, "SUN", power, Vector(d) * 5, (0, 0, 0))
            o.data.angle = math.radians(9)
        cam = bpy.data.objects.get("Concept camera")
        if cam is None:
            cam = bpy.data.objects.new("Concept camera", bpy.data.cameras.new("Concept camera"))
            scene.collection.objects.link(cam)
        scene.camera = cam
        cam.data.type = "ORTHO"
        cam.data.clip_end = 100
        cam.data.ortho_scale = max(width, height)
        cam.location = (0, -20, mid)
        cam.rotation_euler = (SIDE, 0, 0)
        OUT.mkdir(parents=True, exist_ok=True)
        scene.render.filepath = str(OUT / file)
        bpy.ops.render.render(write_still=True)
        scene.render.filepath = "//"
        print("SHEET", OUT / file, scene.render.resolution_x, scene.render.resolution_y, flush=True)


def light_world(world):
    """Studio sky for the metals to mirror; the camera itself sees a plain dark ground."""
    if world.get("concept"):
        return
    world["concept"] = 1
    t = world.node_tree
    out = next(n for n in t.nodes if n.type == "OUTPUT_WORLD")
    coord, split, ramp = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeSeparateXYZ"), t.nodes.new("ShaderNodeValToRGB")
    sky, flat, mix, ray = (t.nodes.new(k) for k in ("ShaderNodeBackground", "ShaderNodeBackground", "ShaderNodeMixShader", "ShaderNodeLightPath"))
    r = ramp.color_ramp
    r.elements[0].position, r.elements[0].color = 0.0, (0.05, 0.045, 0.04, 1)
    r.elements[1].position, r.elements[1].color = 1.0, (0.85, 0.89, 0.97, 1)
    e = r.elements.new(0.48)
    e.color = (0.13, 0.13, 0.14, 1)
    e = r.elements.new(0.60)
    e.color = (0.40, 0.42, 0.47, 1)
    add = t.nodes.new("ShaderNodeMath")
    add.operation = "MULTIPLY_ADD"
    add.inputs[1].default_value = add.inputs[2].default_value = 0.5
    flat.inputs[0].default_value = (0.060, 0.066, 0.080, 1)
    t.links.new(coord.outputs["Generated"], split.inputs[0])
    t.links.new(split.outputs["Z"], add.inputs[0])
    t.links.new(add.outputs[0], ramp.inputs[0])
    t.links.new(ramp.outputs[0], sky.inputs[0])
    t.links.new(ray.outputs["Is Camera Ray"], mix.inputs[0])
    t.links.new(sky.outputs[0], mix.inputs[1])
    t.links.new(flat.outputs[0], mix.inputs[2])
    t.links.new(mix.outputs[0], out.inputs[0])


HERO_POSE = {"LeftShoulder": (10, 0, -8), "RightShoulder": (10, 0, 8), "LeftElbow": (14, 0, 0), "RightElbow": (14, 0, 0)}
STRIKE_POSE = {"RightShoulder": (150, 0, -38), "RightElbow": (30, 0, 0), "LeftShoulder": (35, 0, -18), "LeftElbow": (60, 0, 0),
               "LeftHip": (22, 0, -3), "LeftKnee": (-18, 0, 0), "RightHip": (-20, 0, 3), "RightKnee": (-14, 0, 0)}
VIEWS = (("vorne", 0), ("schräg", 35), ("Seite", 90), ("hinten", 180))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="human_concepts.py")
    ap.add_argument("--only", default="helmets,details,styles,wear,compare,pose")
    ap.add_argument("--threads", type=int, default=16)
    ap.add_argument("--size", type=float, default=1.0)
    ap.add_argument("--samples", type=int, default=40)
    args = ap.parse_args(argv)
    only = args.only.split(",")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = Studio(args)
    if "helmets" in only:
        cells = [(s.bust(no, 32), f"{no} {name}") for no, name, *_ in HELMETS]
        s.sheet("01-helmets-overview.png", "10 Helme", [cells[0:3], cells[3:6], cells[6:8], cells[8:10]], pixels=1800)
    if "details" in only:
        for part, nos in (("02-helmets-1-4-all-sides", (1, 2, 3, 4)), ("03-helmets-5-7-all-sides", (5, 6, 7)), ("04-helmets-8-10-all-sides", (8, 9, 10))):
            rows = [[(s.bust(no, turn), f"{no} {view}") for view, turn in VIEWS] for no in nos]
            s.sheet(part + ".png", "Helme von allen Seiten", rows, pixels=1900)
    if "styles" in only:
        s.sheet("05-styles-front.png", "4 Rüstungsstile", [[(s.figure(k, HERO_POSE, t), STYLES[k][1]) for k in "AB"] + [(s.figure("D", HERO_POSE, 0), STYLES["D"][1])]
                                                          + [(s.figure("C", HERO_POSE, 0), STYLES["C"][1])] for t in (0,)], pixels=2200)
        for i, k in enumerate("ABCD"):
            s.sheet(f"0{6 + i}-style-{k}-all-sides.png", STYLES[k][1], [[(s.figure(k, HERO_POSE, turn), view) for view, turn in VIEWS]], pixels=2200)
    if "wear" in only:
        # battered: the left shoulder is gone and replaced by the old soldier's leather one, one knee is missing
        lost = {"A_Pauldron_Left", "A_Poleyn_Right", "A_Vambrace_Left", "A_TabardFront", "A_TabardBack", "A_Cape"}
        m = STEEL
        spare = pauldron(s.kit, {"a": "C_Leather", "b": "C_LeatherDark", "d": "C_LeatherDark"}, 1.0, 3, ridge=False)
        s.add("Spare_Shoulder", "LeftUpperArm", spare)
        s.add("Torn_Front", "LowerTorso", panel(0.44, 0.50, 0.06, -1.20, -0.52, -0.66, "C_BlueDark", 0.4, tear=0.62, nu=22))
        s.add("Torn_Back", "LowerTorso", panel(0.50, 0.60, 0.06, -1.10, 0.52, 0.66, "C_BlueDark", 1.4, tear=0.62, nu=22))
        s.add("Torn_Cape", "UpperTorso", cape({**m, "c": "C_BlueDark", "b": "C_TarnishDark"}, -1.30, tear=0.95))
        wraps = orc.Geo()
        for k in range(6):
            strip(wraps, s.kit.fore.path([(p, -0.42 + 0.085 * k + 0.03 * math.sin(p + k)) for p in around(step=0.28)], 0.012), 0.08,
                  "C_LeatherDark" if k % 2 else "C_Leather", hi=0.018, closed=True)
        s.add("Spare_Wraps", "LeftLowerArm", wraps)
        more = ("Spare_Shoulder", "Torn_Front", "Torn_Back", "Torn_Cape", "Spare_Wraps")
        for file, turn in (("10-wear-front.png", 18), ("11-wear-back.png", 205)):
            s.sheet(file, "Dieselbe Rüstung: neu / gebraucht / ramponiert",
                    [[(s.figure("A", HERO_POSE, turn), "neu"), (s.figure("A", HERO_POSE, turn, wear=1), "gebraucht"),
                      (s.figure("A", HERO_POSE, turn, wear=2, drop=lost, extra=more), "ramponiert")]], pixels=2000)
    if "compare" in only:
        items = hp.make_items()
        rows = []
        for turn in (0, 90):
            rows.append([(s.current(items, "heavy-man", turn), "bisher schwer" if turn else ""), (s.current(items, "reference", turn), "bisher normal" if turn else ""),
                         (s.figure("A", None, turn), "neu A" if turn else ""), (s.figure("D", None, turn), "neu D" if turn else "")])
        s.sheet("12-compare-current-vs-slim.png", "Bisher und neu: schlanker, enger", rows, pixels=1900, align=True)
    if "pose" in only:
        s.sheet("13-pose-raised-arm.png", "Arm oben, im Schritt", [[(s.figure(k, STRIKE_POSE, 28), STYLES[k][1]) for k in "AB"], [(s.figure(k, STRIKE_POSE, 28), STYLES[k][1]) for k in "DC"]],
                pixels=1700)
    for name, tris in s.tris.items():
        print("TRIS", name, tris)
    for k, (_f, name, helm, *_r) in STYLES.items():
        print("TRIS set", name, s.tris[f"style {k} without helmet"] + s.tris[f"Helm{helm}"])


if __name__ == "__main__":
    main()
