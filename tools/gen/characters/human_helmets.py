"""Two more helmets of the modular human kit: an open winged helm and a closed hoplite helm with a crest.

Imported by human_people.py, which builds, checks (human_armour.qa) and exports them. Ported from the concept sheets
(human_concepts.py: winged, corinthian) with far fewer triangles. One mesh per head kind, rigid on Head. Built in the
frame of the reference man's head: the other heads are scaled into it, and wherever a head or a beard needs more room
than the drawn shape gives, the shape is pushed out.

These meshes carry the look UV layout: each material has one fixed cell of a palette PNG
(assets/characters/human-armour-looks.json), so new, worn, black or bronze is a texture, never another mesh.
phi = angle round the helmet: 0 = front, + = +X (the character's right).
"""
import json
import math
from pathlib import Path

from mathutils import Vector

import human_armour as ha
import human_bandit as hbn
import human_body as hb
import orc_body as orc

METAL, DARK, BRASS, ACCENT, PATCH = ha.METAL, ha.DARK, ha.BRASS, ha.ACCENT, ha.PATCH
PI, TAU = math.pi, math.tau
AXIS_Z = 0.03  # the head's axis, as for the steel helm
LOOKS_REL = "assets/characters/human-armour-looks.json"
LOOKS = json.loads((Path(__file__).resolve().parents[3] / LOOKS_REL).read_text("utf-8"))


# --------------------------------------------------------------------------- look UVs
def look_uvs(me):
    """Put every face on its material's cell of the look palettes, whatever the order of the material slots."""
    cols, rows = LOOKS["grid"]
    uv = me.uv_layers[0]
    for poly in me.polygons:
        k = LOOKS["cells"][me.materials[poly.material_index].name]
        for li in poly.loop_indices:
            uv.data[li].uv = ((k % cols + 0.5) / cols, 1.0 - (k // cols + 0.5) / rows)


def mesh_looks(names):
    """Spec section, apart from the geometry: UV layout and allowed looks (stable id -> palette file) per mesh."""
    return {n: {"uvLayout": LOOKS["uvLayout"], "looks": {k: v["file"] for k, v in LOOKS["looks"].items()}} for n in names}


# --------------------------------------------------------------------------- shape
def mono(keys, x):
    """Smooth interpolation through rows (x, v1, v2, ...) without overshoot."""
    if x <= keys[0][0]:
        return keys[0][1:]
    if x >= keys[-1][0]:
        return keys[-1][1:]
    last = len(keys) - 1
    i = next(k for k in range(last) if x <= keys[k + 1][0])
    h = keys[i + 1][0] - keys[i][0]
    u = (x - keys[i][0]) / h
    out = []
    for c in range(1, len(keys[0])):
        d = [(q[c] - p[c]) / (q[0] - p[0]) for p, q in zip(keys, keys[1:])]

        def slope(k):
            if k in (0, last):
                return d[min(k, last - 1)]
            return 0.0 if d[k - 1] * d[k] <= 0 else 2 * d[k - 1] * d[k] / (d[k - 1] + d[k])

        out.append(keys[i][c] * (1 + 2 * u) * (1 - u) ** 2 + keys[i + 1][c] * u * u * (3 - 2 * u)
                   + h * slope(i) * u * (1 - u) ** 2 - h * slope(i + 1) * u * u * (1 - u))
    return out


def by_phi(*keys):
    return lambda p: mono(keys, abs(math.remainder(p, TAU)))[0]


def around(*marks, step):
    """Columns of a closed piece, with grid lines exactly at +-marks."""
    marks = [0.0, *sorted(marks), PI]
    half = [0.0]
    for a, b in zip(marks, marks[1:]):
        n = max(1, math.ceil((b - a) / step - 1e-6))
        half += [a + (b - a) * (k + 1) / n for k in range(n)]
    return [-p for p in reversed(half[1:])] + half[:-1]


def rise(lo, hi, n):
    """Rows of a dome, denser towards the top; the apex itself closes the shell."""
    return [lo + (hi - lo) * math.sin(PI / 2 * k / n) for k in range(1, n)]


class Hull:
    """The drawn helmet surface round the head's axis: rows (y, half width, front depth, back depth), a dome (spring
    line, top, p, q, lean back) and a free warp(point, phi, y); never closer to the head than `need` asks."""
    COLUMNS, Y0, Y1, ROWS = 48, -0.95, 0.90, 36

    def __init__(self, prof, dome, env, gap, warp=None, keel=0.0):
        self.prof, self.dome, self.warp, self.keel = prof, dome, warp, keel
        n, rows = self.COLUMNS, self.ROWS
        step = (self.Y1 - self.Y0) / rows
        need = [[env.radius(self.Y0 + step * j, TAU * i / n - PI / 2, step, TAU / n) for i in range(n)]
                for j in range(rows + 1)]
        for _ in range(2):  # forged, not sampled: hollows are bridged
            old = [list(r) for r in need]
            for j in range(rows + 1):
                for i in range(n):
                    near = (old[j][i - 1] + old[j][(i + 1) % n] + old[max(j - 1, 0)][i] + old[min(j + 1, rows)][i]) / 4
                    need[j][i] = max(old[j][i], near)
        self.need = [[r + gap if r > 0 else 0.0 for r in row] for row in need]

    def least(self, phi, y):
        u = phi % TAU / TAU * self.COLUMNS
        v = min(max((y - self.Y0) / (self.Y1 - self.Y0), 0.0), 1.0) * self.ROWS
        i, j = int(u) % self.COLUMNS, min(int(v), self.ROWS - 1)
        a, b, k = u - int(u), v - j, (i + 1) % self.COLUMNS
        r = self.need
        return (r[j][i] * (1 - a) + r[j][k] * a) * (1 - b) + (r[j + 1][i] * (1 - a) + r[j + 1][k] * a) * b

    def raw(self, phi, y):
        rx, zf, zb = mono(self.prof, y)
        s, c = math.sin(phi), math.cos(phi)
        return Vector((rx * orc._se(s, 2.2), y, -(zf if c >= 0 else zb) * orc._se(c, 2.2)))

    def pos(self, phi, y):
        phi = math.remainder(phi, TAU)
        spring, top, p, q, lean = self.dome
        v = self.raw(phi, min(y, spring))
        if y > spring:
            k = min(1.0, (y - spring) / (top - spring))
            f = max(0.0, 1 - k ** p) ** q
            v = Vector((v.x * f, y, v.z * f + lean * k * k))
        if self.keel:
            v.z -= self.keel * max(0.0, 1 - abs(phi) / 0.55) * max(0.0, -v.z) / 0.6
        if self.warp:
            v = self.warp(v, phi, y)
        r, least = math.hypot(v.x, v.z - AXIS_Z), self.least(phi, y)
        if r < 0.02 or least <= 0:
            return v
        k = (1 + (least / r) ** 16) ** (1 / 16)  # a soft maximum: no crease where the head takes over
        return Vector((v.x * k, v.y, AXIS_Z + (v.z - AXIS_Z) * k))

    def normal(self, phi, y):
        d = 0.02
        n = (self.pos(phi, y + d) - self.pos(phi, y - d)).cross(self.pos(phi + d, y) - self.pos(phi - d, y))
        return n.normalized() if n.length > 1e-7 else Vector((0, 1, 0))

    def at(self, phi, y, lift=0.0):
        return self.pos(phi, y) + self.normal(phi, y) * lift

    def path(self, pts, lift=0.0):
        return [(self.at(p, y, lift), self.normal(p, y)) for p, y in pts]

    def apex(self, lift=0.0):
        return Vector((0.0, self.dome[1] + lift, self.dome[4]))


# --------------------------------------------------------------------------- pieces
def patchy(phi, y, low):
    """Where a worn look shows its rust: creeping up from the lower edge, and a few areas above. Steel in clean looks."""
    creep = 1.5 * max(0.0, 1 - (y - low) / 0.30)
    return (0.9 * math.sin(2.1 * phi + 0.6) + 0.6 * math.sin(5 * phi + 6 * y) + 0.5 * math.sin(11 * y - 3 * phi)
            + creep > 1.35)


def shell(g, h, phis, rows, th, hole=None, inner=None):
    """A closed thick bowl. rows(phi): heights of a column, the apex comes on top. hole(phi, j): cells left out.
    inner: row numbers kept on the inside (dark), which needs no form of its own; with holes it keeps all."""
    ys = [rows(p) for p in phis]
    n, m = len(phis), len(ys[0])
    keep = list(range(m)) if hole else inner or [0, m // 2, m - 1]
    verts = [h.at(p, ys[i][j], th) for j in range(m) for i, p in enumerate(phis)]
    verts += [h.at(p, ys[i][j]) for j in keep for i, p in enumerate(phis)]
    verts += [h.apex(th), h.apex()]
    base, top = m * n, len(verts) - 2
    faces, mats = [], []

    def add(face, mat):
        faces.append(face)
        mats.append(mat)

    def middle(i):
        return phis[i] + ((phis[i + 1] if i + 1 < n else phis[0] + TAU) - phis[i]) / 2

    def gone(i, j):
        return j < 0 or bool(hole and hole(math.remainder(middle(i % n), TAU), j))

    for i in range(n):
        k = (i + 1) % n
        for j in range(m - 1):
            if gone(i, j):
                continue
            quad = [(j, i), (j, k), (j + 1, k), (j + 1, i)]
            phi = {i: phis[i], k: phis[i] + 2 * (middle(i) - phis[i])}
            halves = (quad[:3], [quad[0], *quad[2:]]) if (i + j) % 2 else (quad[1:], [quad[3], *quad[:2]])
            mats_ = [PATCH if patchy(sum(phi[c] for _j, c in f) / 3, sum(ys[c][r] for r, c in f) / 3,
                                     (ys[i][0] + ys[k][0]) / 2) else METAL for f in halves]
            for f, mat in zip(halves, mats_) if mats_[0] != mats_[1] else ((quad, mats_[0]),):  # a ragged border
                add([r * n + c for r, c in f], mat)
            if hole:
                a, b = base + j * n, base + (j + 1) * n
                add([b + i, b + k, a + k, a + i], DARK)
                ring = [(j, i), (j, k), (j + 1, k), (j + 1, i)]
                for e, beside in enumerate(((i, j - 1), (i + 1, j), (i, j + 1), (i - 1, j))):
                    if beside[1] < m - 1 and gone(*beside):
                        (ja, ia), (jb, ib) = ring[e], ring[(e + 1) % 4]
                        add([jb * n + ib, ja * n + ia, base + ja * n + ia, base + jb * n + ib], METAL)
        if not hole:
            for r in range(len(keep) - 1):
                a, b = base + r * n, base + (r + 1) * n
                add([b + i, b + k, a + k, a + i], DARK)
            add([k, i, base + i, base + k], METAL)
        add([(m - 1) * n + i, (m - 1) * n + k, top], METAL)
        last = base + (len(keep) - 1) * n
        add([last + k, last + i, top + 1], DARK)
    g.add(verts, faces, mats)


def strip(g, path, width, mat, hi=0.022, lo=-0.02, closed=False, flat=False):
    """Raised band along (point, normal) stations: a ridge, or with flat a chamfered band."""
    n = len(path)
    w = width if isinstance(width, list) else [width] * n

    def at(i, x, y):
        p, normal = path[i]
        t = path[(i + 1) % n if closed else min(i + 1, n - 1)][0] - path[i - 1 if closed else max(i - 1, 0)][0]
        return p + normal.cross(t).normalized() * (x * w[i] / 2) + normal * y

    profile = [(-1, lo), (-0.6, hi), (0.6, hi), (1, lo)] if flat else [(-1, lo), (0, hi), (1, lo)]
    ha.band(g, at, n, closed, profile, [mat] * len(profile))


def curve(pts, n):
    """n + 1 points on a Catmull-Rom curve."""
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
    """n + 1 values spread evenly over a list, in straight lines."""
    out = []
    for k in range(n + 1):
        t = k / n * (len(vals) - 1)
        i = min(int(t), len(vals) - 2)
        out.append(vals[i] + (vals[i + 1] - vals[i]) * (t - i))
    return out


def leaf(g, pts, widths, normal, th, mat, n, back=None):
    """A blade with a centre ridge along a curve; normal: that of its flat side; back: material of the other side."""
    c, w = curve(pts, n), along(widths, n)
    big, normal = max(w), Vector(normal)

    def at(i, x, y):
        t = c[min(i + 1, n)] - c[max(i - 1, 0)]
        side = normal.cross(t).normalized()
        return c[i] + side * (x * w[i]) + t.cross(side).normalized() * (y * th * (0.25 + 0.75 * w[i] / big))

    ha.band(g, at, n + 1, False, [(1, 0), (0, 1), (-1, 0), (0, -1)], [mat, mat, back or mat, back or mat])


def both(g, build):
    s = orc.Geo()
    build(s)
    for part in (s, s.mirrored_x()):
        base, f0 = len(g.verts), len(g.faces)
        g.verts += part.verts
        g.faces += [[base + i for i in f] for f in part.faces]
        g.mats += part.mats
        g.islands += [(a + f0, b + f0) for a, b in part.islands]


def midline(h, y0, y1, n):
    """Path over the head: up the front from y0, over the crown, down the back to y1."""
    top = h.dome[1]
    front = [(0.0, y0 + (top - y0) * math.sin(PI / 2 * k / n)) for k in range(n)]
    back = [(PI, y1 + (top - y1) * math.sin(PI / 2 * k / n)) for k in range(n - 1, -1, -1)]
    return [*h.path(front), (h.apex(), Vector((0, 1, 0))), *h.path(back)]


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


def plume(g, path, height, mat, n, thick, lean=0.0, base=0.0):
    """A comb of overlapping tapered tufts on a crest line. height(k), k = 0 front .. 1 back."""
    st = resample(path, n)
    step = (st[1][0] - st[0][0]).length
    for i, (p, normal) in enumerate(st):
        t = (st[min(i + 1, n - 1)][0] - st[max(i - 1, 0)][0]).normalized()
        long = height(i / (n - 1)) * (1.0 + 0.045 * (-1) ** i + 0.03 * math.sin(i * 2.7))
        up = (normal + t * lean).normalized()
        a = p + normal * base
        leaf(g, [a - up * 0.03, a + up * long * 0.55, a + up * long], [step * 0.75, step * 1.35, step * 0.22],
             t.cross(normal), thick, mat, 2)


# --------------------------------------------------------------------------- the helmets (reference head frame)
def winged(env):
    """Open face, cheek points, a nasal under a gem, a low steel comb; three layers of steel feathers swept back from
    a brass boss on each temple."""
    g = orc.Geo()
    h = Hull([(-0.60, 0.42, 0.56, 0.48), (-0.20, 0.535, 0.60, 0.55), (0.25, 0.55, 0.60, 0.585)],
             (0.25, 0.80, 1.8, 0.6, 0.06), env, 0.020, keel=0.08)
    lo = by_phi((0, 0.22), (0.30, 0.165), (0.60, 0.13), (0.70, -0.30), (0.86, -0.60), (1.15, -0.44), (1.5, -0.18),
                (1.9, -0.28), (PI, -0.34))
    ph = around(0.30, 0.60, 0.70, 0.86, step=0.29)
    shell(g, h, ph, lambda p: [lo(p), lo(p) + (0.27 - lo(p)) * 0.33, lo(p) + (0.27 - lo(p)) * 0.67, 0.27,
                               *rise(0.27, 0.80, 5)], 0.03)
    strip(g, h.path([(p, lo(p) + 0.015) for p in ph], 0.03), 0.055, BRASS, hi=0.018, closed=True)
    leaf(g, [h.at(0, 0.60, 0.03), h.at(0, 0.30, 0.055), h.at(0, 0.10, 0.045), h.at(0, -0.12, 0.035)],
         [0.02, 0.09, 0.055, 0.045, 0.004], (0, 0, -1), 0.04, BRASS, 5)
    orc.ellipsoid(g, h.at(0, 0.40, 0.085), (0.05, 0.07, 0.05), ACCENT, u=6, v=4)
    plume(g, midline(h, 0.66, 0.02, 10), lambda k: 0.06 + 0.17 * math.sin(PI * min(1, k * 0.8 + 0.12)), METAL, 10,
          0.030, lean=0.9)

    def side(s):
        for k, wide in ((0, 0.055), (2, 0.045)):  # brow lines sweeping back into the wings
            pts = [(0.04 + 0.266 * i, 0.27 + 0.11 * k + 0.10 * math.sin(PI * i / 6.4) - 0.011 * k * i) for i in range(6)]
            strip(s, h.path(pts, 0.03), along([wide * 0.8, wide, wide * 0.7, 0.012], 5), BRASS if k == 0 else DARK, hi=0.03)
        root = h.at(PI / 2 + 0.14, 0.12)
        for layer, (count, scale, out, n) in enumerate(((6, 1.0, 0.0, 4), (5, 0.64, 0.045, 3), (4, 0.36, 0.085, 3))):
            for k in range(count):
                u = k / (count - 1)
                a = math.radians(6 + 74 * u)
                size = scale * (0.92 + 0.48 * math.sin(PI * (0.18 + 0.62 * u)))
                d = Vector((0.20 + 0.10 * u, math.sin(a), math.cos(a)))
                back = Vector((0.0, -0.05, 0.30))
                start = root + Vector((out + 0.006 * k, 0.05 * u, -0.05 * u))
                pts = [start, start + d * size * 0.5 - back * size * 0.10,
                       start + d * size + back * size * (0.35 + 0.35 * u)]
                w = 0.105 - 0.012 * layer
                mat = PATCH if (layer, k) in ((0, 1), (1, 3)) else METAL
                leaf(s, pts, [w * 0.6, w, w * 0.95, w * 0.7, 0.004], (1, 0, -0.25), 0.022, mat, n)
                if layer == 0 and k in (0, 2, 4, 5):  # a brass edge showing behind some long feathers
                    leaf(s, [p - Vector((0.014, 0, 0)) for p in (pts[0], pts[1], pts[2].lerp(pts[1], -0.06))],
                         [w * 0.6, w * 1.18, w * 1.12, w * 0.84, 0.004], (1, 0, -0.25), 0.016, BRASS, 3, back=METAL)
        orc.ellipsoid(s, root + Vector((0.07, 0, 0)), (0.09, 0.15, 0.15), BRASS, u=8, v=4)
        orc.ellipsoid(s, root + Vector((0.145, 0, 0)), (0.05, 0.075, 0.075), ACCENT, u=6, v=4)

    both(g, side)
    return g


def hoplite(env):
    """Closed face with almond eyes and a slit from nose to chin, brass brows and a spiral on each cheek; a tall
    lengthwise crest that ends in a hanging tail."""
    g = orc.Geo()

    def warp(v, p, y):
        k = max(0.0, -0.10 - y) / 0.4
        return v + Vector((0, 0, 0.17 * k * k * max(0.0, -math.cos(p)) - 0.07 * k * max(0.0, math.cos(p))))

    h = Hull([(-0.80, 0.33, 0.55, 0.46), (-0.45, 0.46, 0.585, 0.47), (-0.10, 0.525, 0.61, 0.53),
              (0.28, 0.555, 0.62, 0.60)], (0.28, 0.84, 2.0, 0.55, 0.12), env, 0.022, warp=warp, keel=0.05)
    lo = by_phi((0, -0.72), (0.25, -0.71), (0.75, -0.56), (1.15, -0.36), (1.7, -0.34), (PI, -0.40))
    ph = around(0.065, 0.12, 0.24, 0.36, 0.50, 0.66, step=0.32)

    def e_lo(p):
        return mono([(0, 0.055), (0.12, 0.055), (0.24, -0.02), (0.36, -0.03), (0.50, 0.015), (0.66, 0.105)], abs(p))[0]

    def e_hi(p):
        return mono([(0, 0.075), (0.12, 0.075), (0.24, 0.145), (0.36, 0.175), (0.50, 0.165), (0.66, 0.125)], abs(p))[0]

    def rows(p):
        a = lo(p)
        return [a, -0.20 if a < -0.3 else a + 0.12, e_lo(p), e_hi(p), 0.28, *rise(0.28, 0.84, 5)]

    shell(g, h, ph, rows, 0.035,
          hole=lambda p, j: (j == 2 and 0.12 < abs(p) < 0.66) or (j < 1 and abs(p) < 0.065))
    xs = (0.12, 0.24, 0.36, 0.50, 0.66)

    def side(s):
        ring = [(p, e_lo(p)) for p in xs] + [(p, e_hi(p)) for p in reversed(xs)]
        strip(s, h.path(ring, 0.032), 0.036, BRASS, hi=0.024, closed=True)
        brow = [(0.03 + 0.15 * k, 0.17 + 0.105 * math.sin(PI * min(1, 0.12 + k * 0.15)) - 0.006 * k) for k in range(7)]
        strip(s, h.path(brow, 0.034), along([0.03, 0.06, 0.05, 0.01], 6), BRASS, hi=0.045)
        spiral = [(1.25 + (0.30 - 0.027 * k) * math.cos(0.75 * k), -0.02 + (0.18 - 0.016 * k) * math.sin(0.75 * k))
                  for k in range(10)]
        strip(s, h.path(spiral, 0.034), along([0.05, 0.035, 0.015], 9), BRASS, hi=0.02)

    both(g, side)
    slit = [(0.065, lo(0.065) + (-0.20 - lo(0.065)) * k / 3) for k in range(4)]
    edge = [(p, lo(p) + 0.02) for p in ph if p >= 0.065] + [(p, lo(p) + 0.02) for p in ph if p <= -0.065]
    strip(g, h.path([*edge, *((-p, y) for p, y in slit[1:]), *((p, y) for p, y in reversed(slit[1:]))], 0.032),
          0.05, BRASS, hi=0.020, closed=True)
    crest = midline(h, 0.30, -0.12, 8)
    strip(g, crest, 0.10, BRASS, hi=0.10, flat=True)
    raised = [(p + n * 0.115, n) for p, n in crest]
    plume(g, raised, lambda k: 0.36 + 0.20 * math.sin(PI * min(1, 0.15 + k * 0.75)) + 0.08 * k, ACCENT, 26, 0.085,
          lean=0.12)
    end = raised[-1][0]
    for i in range(6):  # the tail: strands out of one socket
        a, k = i * 2.399, math.sqrt((i + 0.5) / 6)
        off = Vector((math.cos(a) * k, 0, math.sin(a) * k)) * 0.11
        pts = [end + Vector(p) + off * f for p, f in (((0, 0.05, 0.02), 0.3), ((0, -0.12, 0.24), 0.9),
                                                      ((0, -0.42, 0.30), 1.1), ((0, -0.68 - 0.05 * (i % 3), 0.22), 0.7))]
        hb.sweep(g, curve(pts, 5), along([0.05, 0.075, 0.065, 0.008], 5), ACCENT, segs=4)
    return g


HELMETS = {"Winged": (winged, True), "Hoplite": (hoplite, False)}  # builder, beards worn under the cheek plates


def make_items(items, ctx):
    """One mesh per helmet and head kind, over the heads (and the beards it leaves visible)."""
    out = {}
    base = items[hb.head_name("plain")]["size"]
    for style, (build, bearded) in HELMETS.items():
        for kind in ha.HEAD_KINDS:
            heads = [hb.head_name(k) for k in hb.HEADS] if kind == "man" else [ctx["head_item"](kind)]
            k = Vector((1, 1, 1))
            if kind != "man":
                size = items[heads[0]]["size"]
                k = Vector([min(1.10, max(0.92, size[i] / base[i])) for i in range(3)])
            worn = [ha.shifted(items, n) for n in heads]
            if bearded and not kind.endswith("woman"):
                suffix = "_heavy" if kind.startswith("heavy") else ""
                worn += [ha.shifted(items, f"People_Beard_{s}{suffix}") for s in ("boxed", "full", "long", "very-long")]
            for g in worn:
                g.verts = [Vector((v.x / k.x, v.y / k.y, v.z / k.z)) for v in g.verts]
            g = build(hbn.Envelope(worn, cz=AXIS_Z))
            g.verts = [Vector((v.x * k.x, v.y * k.y, v.z * k.z)) for v in g.verts]
            size, centre = hb.recentre(g)
            out[ha.mesh_name("Helm", style, kind)] = {"geo": g, "size": size, "centre": centre, "host": "Head"}
    return out
