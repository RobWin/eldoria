"""Ten more helmets of the modular human kit: winged, hoplite, crowned great helm, kettle hat, officer helm, sallet,
beak bascinet, barbute with a horse tail, dread helm, warlord mask.

Imported by human_people.py, which builds, checks (human_armour.qa) and exports them. Ported from the concept sheets
(human_concepts.py; its corinthian is the hoplite here) with far fewer triangles; mail became steel lames, glowing eyes
dark ones. One mesh per head kind, rigid on Head. Built in the frame of the reference man's head: the other heads are scaled into it, and wherever a head or a beard needs more room
than the drawn shape gives, the shape is pushed out.

These meshes and, through `piece_unroll`, the rest of the knight set carry the look UV layout: each material has one fixed cell of a palette PNG
(assets/characters/human-armour-looks.json), so new, worn, black or bronze is a texture, never another mesh. Steel is
unrolled round the head over its whole cell, where worn looks have their rust. The leather armour unrolls its own
primary material, the leather, the same way, where worn leather has its stains.
phi = angle round the helmet: 0 = front, + = +X (the character's right).
"""
import copy
import json
import math
from pathlib import Path

from mathutils import Vector

import human_armour as ha
import human_bandit as hbn
import human_body as hb
import orc_body as orc

METAL, DARK, BRASS, ACCENT = ha.METAL, ha.DARK, ha.BRASS, ha.ACCENT
LEATHER, BONE = ha.LEATHER, ha.BONE
PI, TAU = math.pi, math.tau
AXIS_Z = 0.03  # the head's axis, as for the steel helm
LOOKS_REL = "assets/characters/human-armour-looks.json"
LOOKS = json.loads((Path(__file__).resolve().parents[3] / LOOKS_REL).read_text("utf-8"))


# --------------------------------------------------------------------------- look UVs
def cell_box(material):
    """(u0, v0, u1, v1) a face of this material may use: its cell without the inset that keeps the neighbours out."""
    (width, height), (cols, rows), k = LOOKS["image"], LOOKS["grid"], LOOKS["cells"][material]
    du, dv = LOOKS["inset"] / width, LOOKS["inset"] / height
    u, v = k % cols / cols, 1.0 - (k // cols + 1) / rows
    return u + du, v + dv, u + 1 / cols - du, v + 1 / rows - dv


def unrolled(pts):
    """(u, v) in 0..1 of one face: angle round the head (0.5 = front, seam at the back) and height in the hull frame.
    Angles are taken near the face's own middle, so no face runs back across the whole cell at the seam."""
    arms = [Vector((p.x, AXIS_Z - p.z)) for p in pts]  # to the character's right, to the front
    mid = sum(arms, Vector((0.0, 0.0)))
    mid = math.atan2(mid.x, mid.y)
    out = []
    for p, arm in zip(pts, arms):
        phi = mid if arm.length < 0.05 else mid + math.remainder(math.atan2(arm.x, arm.y) - mid, TAU)  # apex: no angle
        out.append((min(1.0, max(0.0, phi / TAU + 0.5)),
                    min(1.0, max(0.0, (p.y - Hull.Y0) / (Hull.Y1 - Hull.Y0)))))
    return out


def folded_down(verts):
    """The vertices for `unrolled`, with what flares out past the skull (brim, nape guard, tail) folded down: there v
    follows the way outwards too, so a nearly level face does not smear one row of the rust across its width."""
    return [Vector((v.x, v.y - 0.5 * max(0.0, math.hypot(v.x, v.z - AXIS_Z) - 0.62), v.z)) for v in verts]


# Body plates and leather, the same unrolled round each piece's own axis. kind -> (axis, centre of the axis on a LEFT piece: (x, z)
# round y, (x, y) round z; lower and upper end of v along the axis; u = 0.5 on the outer side of the limb, not in front).
# One fixed range per kind over all body families, about half the circumference high, so rust is not stretched.
AROUND = {"Chest": ("y", (0.0, 0.0), -0.85, 1.45, False), "Fauld": ("y", (0.0, 0.0), -0.50, 2.30, False),
          "Pauldron": ("y", (0.04, 0.0), -0.72, 0.78, True), "Bracer": ("y", (0.0, 0.0), -0.52, 0.42, True),
          "Gauntlet": ("y", (0.0, 0.0), -0.47, 0.40, True), "Cuisse": ("y", (0.0, 0.0), -0.70, 0.75, True),
          "Greave": ("y", (0.0, 0.0), -0.62, 0.48, True), "Sabaton": ("z", (0.0, 0.0), -0.76, 0.34, False),
          "LeatherChest": ("y", (0.0, 0.0), -0.85, 1.45, False), "PteruBelt": ("y", (0.0, 0.0), -0.50, 2.30, False)}
CAP = 0.2  # beyond this radius the pauldron's v also runs with the way outwards: its domed cap is nearly level


def piece_unroll(kind, side, shoulder=None):
    """`unrolled` for one body piece. side: -1 left, +1 right (the mirrored piece), 0 on the body's middle. Lengthwise
    pieces (the sabaton) have u = 0.5 on top, the seam under the sole and the toe at v = 0. shoulder: for the leather
    shoulder straps and flaps, which lie nearly level: v also runs with |x| beyond this, the way outwards."""
    axis, (cx, c2), lo, hi, outward = AROUND[kind]
    cx *= -side
    turn = side * PI / 2 if outward else 0.0

    def unroll(pts):
        if axis == "y":
            arms = [Vector((p.x - cx, c2 - p.z)) for p in pts]  # to the character's right, to the front
            along = [p.y - (0.5 * max(0.0, arm.length - CAP) if kind == "Pauldron" else 0.0)
                     for p, arm in zip(pts, arms)]
            if shoulder is not None:
                along = [w - (abs(p.x) - shoulder) for w, p in zip(along, pts)]
        else:
            arms = [Vector((p.x - cx, p.y - c2)) for p in pts]  # to the character's right, up
            along = [p.z for p in pts]
        mid = sum(arms, Vector((0.0, 0.0)))
        mid = math.remainder(math.atan2(mid.x, mid.y) - turn, TAU)
        out = []
        for w, arm in zip(along, arms):
            phi = mid if arm.length < 0.05 else mid + math.remainder(math.atan2(arm.x, arm.y) - turn - mid, TAU)
            out.append((min(1.0, max(0.0, phi / TAU + 0.5)), min(1.0, max(0.0, (w - lo) / (hi - lo)))))
        return out

    return unroll


def look_uvs(me, frame, unroll=unrolled, primary=METAL, level=(), unroll_level=None):
    """Put every face on its material's cell of the look palettes, whatever the order of the material slots: the style's
    primary material (steel, or leather) unrolled over the cell, everything else on its centre. The faces in `level`
    (indices) are unrolled with `unroll_level` instead. frame: the vertices in the hull frame for `unrolled`, in the
    host part's frame for `piece_unroll`."""
    if len(frame) != len(me.vertices):
        raise ValueError(f"{me.name}: {len(me.vertices)} vertices, {len(frame)} in the hull frame")
    uv = me.uv_layers[0]
    for poly in me.polygons:
        name = me.materials[poly.material_index].name
        u0, v0, u1, v1 = cell_box(name)
        how = unroll_level if poly.index in level else unroll
        at = how([frame[i] for i in poly.vertices]) if name == primary else [(0.5, 0.5)] * len(poly.vertices)
        for li, (u, v) in zip(poly.loop_indices, at):
            uv.data[li].uv = (u0 + (u1 - u0) * u, v0 + (v1 - v0) * v)


def stray_uvs(me):
    """Number of face corners whose UV lies outside the inset area of their material's cell."""
    n, uv, tol = 0, me.uv_layers[0], 1e-6
    for poly in me.polygons:
        u0, v0, u1, v1 = cell_box(me.materials[poly.material_index].name)
        for li in poly.loop_indices:
            u, v = uv.data[li].uv
            n += not (u0 - tol <= u <= u1 + tol and v0 - tol <= v <= v1 + tol)
    return n


def qa_uvs(objs, names):
    """Every UV of the look meshes inside its cell; counter-checks: one corner two pixels into the inset, and the
    default layout of the other meshes."""
    report = {"stray": {n: stray_uvs(objs[n].data) for n in names}, "nonVacuity": {}}
    errors = [f"{n}: {k} UVs outside their cell" for n, k in report["stray"].items() if k]
    probe = objs[names[0]].data.copy()
    corner = probe.polygons[0].loop_indices[0]
    box = cell_box(probe.materials[probe.polygons[0].material_index].name)
    probe.uv_layers[0].data[corner].uv = (box[2] + 2 / LOOKS["image"][0], box[1])
    report["nonVacuity"]["one corner in the inset"] = stray_uvs(probe)
    ha.cc.palette_uvs(probe)
    report["nonVacuity"]["default layout"] = stray_uvs(probe)
    ha.cc.bpy.data.meshes.remove(probe)
    if report["nonVacuity"]["one corner in the inset"] != 1 or not report["nonVacuity"]["default layout"]:
        errors.append("look UV check vacuous")
    return errors, report


def mesh_looks(names, allowed):
    """Spec section, apart from the geometry: UV layout and allowed looks (stable id -> palette file) per mesh."""
    return {n: {"uvLayout": LOOKS["uvLayout"], "looks": {k: LOOKS["looks"][k]["file"] for k in allowed}} for n in names}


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

    def beside(self, prof, warp=None, keel=0.0):
        """An open piece without a dome (brim, cheek plate, bevor) that keeps clear of the same head."""
        h = copy.copy(self)
        h.prof, h.warp, h.keel, h.dome = prof, warp, keel, (9.0, 10.0, 1.0, 1.0, 0.0)
        return h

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
            add([j * n + i, j * n + k, (j + 1) * n + k, (j + 1) * n + i], METAL)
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


def panel(g, h, phis, lo, hi, n, mat, th=0.03, closed=False):
    """A thick open plate, n rows of cells between the edges lo(phi) and hi(phi)."""
    def y(i, j):
        return lo(phis[i]) + (hi(phis[i]) - lo(phis[i])) * j / n

    hbn.grid_shell(g, len(phis) if closed else len(phis) - 1, n, closed, lambda i, j: h.at(phis[i], y(i, j), th),
                   lambda i, j: h.at(phis[i], y(i, j)), None, mat)


def arc(half, n, mid=0.0):
    """n + 1 columns of an open piece."""
    return [mid - half + 2 * half * k / n for k in range(n + 1)]


def stud(g, p, r, mat):
    """The cheapest rivet or bead: an octahedron."""
    orc.ellipsoid(g, p, (r, r, r), mat, u=4, v=2)


def bump(x, width):
    return math.exp(-(x / width) ** 2)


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


def tent(x, half):
    return max(0.0, 1 - abs(x) / half)


def gauss(x, y, sx, sy):
    return bump(x, sx) * bump(y, sy)


def horn(g, pts, r0, r1, n, segs, tip):
    """A horn along a curve, its last `tip` of n pieces pale."""
    c = curve(pts, n)
    r = [r0 + (r1 - r0) * (k / n) ** 0.85 for k in range(n + 1)]
    hb.sweep(g, c[:n - tip + 1], r[:n - tip + 1], LEATHER, segs=segs)
    hb.sweep(g, c[n - tip:], [v * 0.97 for v in r[n - tip:]], BONE, segs=segs)


def breaths(g, h, spots, r):
    """Breathing holes: flat dark studs."""
    for p, y in spots:
        turn, dot = orc.aligned(h.normal(p, y)), orc.Geo()
        orc.ellipsoid(dot, (0, 0, 0), (r, 0.008, r), DARK, u=5, v=2)
        g.add([turn @ v + h.at(p, y, 0.031) for v in dot.verts], dot.faces, dot.mats)


def dark_eyes(g, h, lo, hi, a, b, n, depth, more=0.03):
    """A dark band behind the sight of each side: no face shows through."""
    for s in (-1, 1):
        ps = [a + (b - a) * k / n for k in range(n + 1)]
        strip(g, h.path([(s * p, (lo(p) + hi(p)) / 2) for p in ps], depth), [hi(p) - lo(p) + 2 * more for p in ps], DARK, hi=0.004,
              lo=-0.008, flat=True)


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
                leaf(s, pts, [w * 0.6, w, w * 0.95, w * 0.7, 0.004], (1, 0, -0.25), 0.022, METAL, n)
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


def great_helm(env):
    """Closed barrel helm: a brass cross with the sight, breaths, riveted seams, a crown of spear leaves and a cloth
    mantling down the back."""
    g = orc.Geo()
    h = Hull([(-0.62, 0.45, 0.50, 0.46), (-0.15, 0.535, 0.60, 0.555), (0.20, 0.56, 0.62, 0.58), (0.44, 0.52, 0.57, 0.54)],
             (0.44, 0.80, 1.25, 0.8, 0.02), env, 0.022, keel=0.09)
    lo = by_phi((0, -0.66), (0.7, -0.50), (1.6, -0.44), (PI, -0.42))
    ph = around(0.09, 0.80, step=0.30)
    shell(g, h, ph, lambda p: [lo(p), -0.20, 0.085, 0.15, 0.44, *rise(0.44, 0.80, 4)], 0.03,
          hole=lambda p, j: j == 2 and 0.09 < abs(p) < 0.80)
    strip(g, h.path([(p, lo(p) + 0.03) for p in ph], 0.03), 0.07, BRASS, hi=0.022, closed=True)
    for y in (0.052, 0.183):  # the cross: the sight between two bars, one long upright
        strip(g, h.path([(p, y) for p in arc(0.95, 8)], 0.03), 0.055, BRASS, hi=0.03, flat=True)
    strip(g, h.path([(0, 0.40 - 1.02 * k / 6) for k in range(7)], 0.03), [0.10] * 5 + [0.12, 0.16], BRASS, hi=0.036,
          flat=True)

    def side(s):
        strip(s, h.path([(0.95, 0.03), (0.95, 0.205)], 0.03), 0.06, BRASS, hi=0.034, flat=True)
        for j in range(3):
            for i in range(4 - (j == 2)):  # breaths
                p, y = 0.26 + 0.14 * i + 0.05 * (j % 2), -0.12 - 0.10 * j
                turn = orc.aligned(h.normal(p, y))
                dot = orc.Geo()
                orc.ellipsoid(dot, (0, 0, 0), (0.024, 0.008, 0.024), DARK, u=5, v=2)
                dot.verts = [turn @ v + h.at(p, y, 0.031) for v in dot.verts]
                s.add(dot.verts, dot.faces, dot.mats)
        for a in (1.35, 2.35):  # riveted seams
            strip(s, h.path([(a, 0.34 - 0.74 * k / 3) for k in range(4)], 0.028), 0.075, DARK, hi=0.02, flat=True)
            for k in range(4):
                stud(s, h.at(a, 0.25 - 0.18 * k, 0.05), 0.026, BRASS)

    both(g, side)
    strip(g, h.path([(p, 0.40) for p in ph], 0.035), 0.13, BRASS, hi=0.035, closed=True, flat=True)
    for i in range(12):  # tallest in front
        p = TAU * i / 12
        tall = 0.62 if i == 0 else (0.44 if i % 2 == 0 else 0.25) * (1 if i in (1, 11) else 0.92)
        a, n = h.at(p, 0.42, 0.045), Vector((math.sin(p), 0, -math.cos(p)))
        up = Vector((0, tall, 0))
        leaf(g, [a - Vector((0, 0.06, 0)), a + up * 0.35 + n * 0.05, a + up * 0.7 + n * 0.10, a + up + n * 0.10],
             [0.085, 0.045, 0.10, 0.06, 0.004], n, 0.030, BRASS, 5)
        stud(g, h.at(p, 0.40, 0.075), 0.038, ACCENT if i % 2 == 0 else METAL)
    for s, x in ((-1, 0.17), (0, 0.0), (1, -0.17)):  # mantling
        leaf(g, [(x * 0.5, 0.62, 0.30), (x, 0.60, 0.62), (x * 1.4, 0.25, 0.80), (x * 1.8, -0.20, 0.80 + 0.06 * s),
                 (x * 2.2, -0.62, 0.96)], [0.08, 0.13, 0.15, 0.17, 0.02], (0, 0.3, 1), 0.035, ACCENT, 6)
    return g


def kettle(env):
    """A dented bowl on a wide bitten brim, a cloth wound round it with two hanging ends, a padded coif, a chin strap
    and an arrow that still sticks in the brim."""
    g = orc.Geo()

    def dent(v, p, y):
        k = bump(math.remainder(p - 0.75, TAU), 0.33) * bump(y - 0.48, 0.13)
        k += 0.7 * bump(math.remainder(p + 2.0, TAU), 0.3) * bump(y - 0.40, 0.12)
        return Vector((v.x * (1 - 0.17 * k), v.y, v.z * (1 - 0.17 * k)))

    def droop(v, p, y):
        out = max(0.0, 0.18 - y)
        return v + Vector((0, out * (0.10 * math.sin(3 * p + 1) + 0.35 * bump(p + 0.35, 0.3) - 0.3 * abs(math.sin(p))), 0))

    h = Hull([(0.0, 0.57, 0.60, 0.60), (0.30, 0.555, 0.585, 0.59)], (0.30, 0.86, 1.7, 0.62, 0.0), env, 0.022,
             warp=dent, keel=0.04)
    shell(g, h, around(step=0.21), lambda p: [0.10, 0.30, *rise(0.30, 0.86, 5)], 0.03)
    brim = h.beside([(-0.18, 1.10, 1.14, 1.12), (-0.08, 0.98, 1.03, 1.0), (0.06, 0.74, 0.78, 0.77), (0.18, 0.57, 0.60, 0.60)],
                    warp=droop)
    ph = around(step=0.16)

    def edge(p):  # notched and bitten
        return (-0.17 + 0.09 * bump(p - 0.55, 0.12) + 0.11 * bump(p + 1.35, 0.13) + 0.05 * bump(p - 2.2, 0.14)
                + 0.012 * math.sin(9 * p))

    panel(g, brim, ph, edge, lambda p: 0.19, 4, METAL, th=0.028, closed=True)
    strip(g, brim.path([(p, edge(p) + 0.012) for p in ph], 0.028), 0.06, DARK, hi=0.014, closed=True)
    for start in (0.0, PI / 2):  # riveted ribs over the bowl
        a = [(start, 0.22 + 0.64 * math.sin(PI / 2 * k / 5)) for k in range(5)]
        rib = [*h.path(a), (h.apex(), Vector((0, 1, 0))), *h.path([(start + PI, y) for _p, y in reversed(a)])]
        strip(g, [(p + n * 0.03, n) for p, n in rib], 0.10, METAL, hi=0.020, flat=True)
        for p, n in resample(rib, 9)[2:-2]:
            stud(g, p + n * 0.055, 0.024, DARK)
    for i in range(12):
        stud(g, h.at(TAU * i / 12 + 0.2, 0.205, 0.035), 0.026, DARK)
    ring = around(step=0.21)
    strip(g, h.path([(p, 0.29 + 0.025 * math.sin(3 * p)) for p in ring], 0.055), [0.12 + 0.03 * math.sin(5 * p) for p in ring],
          ACCENT, hi=0.035, closed=True, flat=True)
    for x, z in ((-0.08, 1.20), (0.10, 1.12)):
        leaf(g, [(x * 0.6, 0.30, 0.62), (x, 0.24, 0.95), (x * 1.6, -0.05, z), (x * 2.4, -0.42, z + 0.04)],
             [0.05, 0.085, 0.10, 0.03], (0, 0.5, 1), 0.02, ACCENT, 6)
    coif = h.beside([(-0.42, 0.44, 0.52, 0.49), (-0.05, 0.535, 0.55, 0.57), (0.20, 0.55, 0.565, 0.59)])
    panel(g, coif, arc(PI - 1.0, 14, mid=PI), lambda p: -0.36, lambda p: 0.14, 2, LEATHER, th=0.02)

    def strap(s):
        pts = ((1.0, 0.14), (0.98, -0.05), (0.85, -0.25), (0.55, -0.44), (0.2, -0.50), (0.0, -0.51))
        strip(s, coif.path(pts, 0.03), 0.075, LEATHER, hi=0.024, flat=True)

    both(g, strap)
    n = coif.normal(0.86, -0.24)
    across = n.cross(Vector((0, 1, 0))).normalized()
    c, up = coif.at(0.86, -0.24, 0.06), across.cross(n)
    strip(g, [(c + across * x + up * y, n) for x, y in ((-0.05, -0.06), (0.05, -0.06), (0.05, 0.06), (-0.05, 0.06))],
          0.024, BRASS, closed=True)
    a, b = Vector((-0.74, 0.52, -1.02)), Vector((-0.60, -0.16, -0.56))
    hb.sweep(g, [a, b], [0.021, 0.021], LEATHER, segs=5)
    d = (a - b).normalized()
    for k in range(3):
        o = Vector((math.cos(TAU * k / 3), 0.0, math.sin(TAU * k / 3)))
        o = (o - d * o.dot(d)).normalized()
        leaf(g, [a - d * 0.25 + o * 0.02, a - d * 0.13 + o * 0.075, a - d * 0.01 + o * 0.055], [0.01, 0.055, 0.03], d.cross(o),
             0.008, ACCENT, 2)
    return g


def officer(env):
    """Open face under a brass peak, hinged cheek plates, a wide nape guard; a crest from ear to ear on a brass rail,
    held off the bowl by posts."""
    g = orc.Geo()
    h = Hull([(-0.30, 0.53, 0.56, 0.56), (0.24, 0.55, 0.60, 0.595)], (0.24, 0.78, 2.0, 0.52, 0.04), env, 0.022)
    lo = by_phi((0, 0.20), (0.85, 0.18), (1.15, 0.06), (1.6, 0.06), (1.95, -0.22), (PI, -0.26))
    ph = around(0.85, 1.15, 1.6, 1.95, step=0.30)
    shell(g, h, ph, lambda p: [lo(p), (lo(p) + 0.26) / 2, 0.26, *rise(0.26, 0.78, 5)], 0.03)
    strip(g, h.path([(p, lo(p) + 0.012) for p in ph], 0.03), 0.045, BRASS, hi=0.018, closed=True)
    peak = h.beside([(0.10, 0.70, 0.88, 0.6), (0.26, 0.56, 0.60, 0.6)])
    panel(g, peak, arc(1.25, 8), lambda p: 0.135 + 0.10 * (abs(p) / 1.25) ** 2, lambda p: 0.275, 1, BRASS, th=0.035)
    strip(g, h.path([(p, 0.31) for p in arc(1.5, 10)], 0.03), 0.07, BRASS, hi=0.035)
    nape = h.beside([(-0.50, 0.94, 0.7, 1.16), (-0.38, 0.80, 0.7, 0.96), (-0.24, 0.62, 0.6, 0.68), (-0.12, 0.56, 0.58, 0.59)])
    back = arc(1.32, 10, mid=PI)

    def nl(p):
        return -0.48 + 0.24 * (abs(p - PI) / 1.32) ** 2.5

    panel(g, nape, back, nl, lambda p: -0.12, 4, METAL)
    strip(g, nape.path([(p, nl(p)) for p in back], 0.03), 0.06, BRASS, hi=0.018)
    for y in (-0.20, -0.29, -0.38):
        strip(g, nape.path([(p, y) for p in arc(0.85, 5, mid=PI)], 0.028), 0.03, BRASS, hi=0.022)
    ck = h.beside([(-0.72, 0.30, 0.48, 0.4), (-0.42, 0.44, 0.565, 0.45), (-0.10, 0.535, 0.60, 0.55), (0.14, 0.575, 0.62, 0.6)])

    def cheek(s):
        def c_lo(p):
            return mono([(0.42, -0.42), (0.55, -0.62), (0.72, -0.66), (1.05, -0.42), (1.42, -0.14)], p)[0]

        def c_hi(p):
            return mono([(0.42, -0.34), (0.55, -0.12), (0.66, -0.10), (0.80, 0.12), (1.42, 0.13)], p)[0]

        ps = (0.42, 0.55, 0.68, 0.80, 1.08, 1.42)
        panel(s, ck, ps, c_lo, c_hi, 3, METAL)
        strip(s, ck.path([(p, c_lo(p)) for p in ps] + [(p, c_hi(p)) for p in reversed(ps)], 0.03), 0.045, BRASS,
              hi=0.022, closed=True)
        leaf(s, [ck.at(0.72, -0.47, 0.03), ck.at(0.85, -0.23, 0.03), ck.at(1.05, 0.03, 0.03)], [0.01, 0.07, 0.01],
             ck.normal(0.9, -0.2), 0.03, BRASS, 4)
        for k in range(3):  # brow swirls on the bowl
            strip(s, h.path([(0.12 + 0.22 * i, 0.40 + 0.085 * k + 0.05 * math.sin(0.76 * i)) for i in range(6)], 0.03),
                  along([0.01, 0.045, 0.035, 0.008], 5), BRASS, hi=0.022)
        stud(s, ck.at(1.25, 0.06, 0.05), 0.045, BRASS)

    both(g, cheek)
    ears = [0.30 + 0.48 * math.sin(PI / 2 * k / 6) for k in range(6)]
    rail = [*h.path([(-PI / 2, y) for y in ears]), (h.apex(), Vector((0, 1, 0))), *h.path([(PI / 2, y) for y in reversed(ears)])]
    up = [(p + n * 0.13, n) for p, n in rail]
    strip(g, up, 0.15, BRASS, hi=0.03, lo=-0.05, flat=True)
    for i in (2, 6, 10):
        p, n = rail[i]
        hb.sweep(g, [p + n * 0.01, p + n * 0.11], [0.045, 0.045], BRASS, segs=4)
    n = 35
    st = resample(up, n)
    step = (st[1][0] - st[0][0]).length
    for i, (p, out) in enumerate(st):  # tufts as in plume, every fifth and sixth pale
        t = (st[min(i + 1, n - 1)][0] - st[max(i - 1, 0)][0]).normalized()
        long = (0.34 + 0.16 * math.sin(PI * i / (n - 1))) * (1.0 + 0.045 * (-1) ** i + 0.03 * math.sin(i * 2.7))
        a = p + out * 0.02
        leaf(g, [a - out * 0.03, a + out * long * 0.55, a + out * long], [step * 0.75, step * 1.35, step * 0.22], t.cross(out),
             0.085, BONE if i % 6 in (2, 3) else ACCENT, 2)
    return g


def sallet(env):
    """Closed: a sight slit under a brow ridge, a long pointed tail, a keeled bevor with a throat lame; an engraved
    band, a comb and three long feathers from a socket at the back."""
    g = orc.Geo()

    def flare(v, p, y):
        k = max(0.0, 0.18 - y) / 0.5
        b = max(0.0, -math.cos(p)) ** 1.5
        return Vector((v.x * (1 - 0.42 * min(k, 1.2) * b), v.y - 0.05 * k * b, v.z + 1.15 * k ** 1.25 * b))

    h = Hull([(-0.36, 0.56, 0.60, 0.56), (0.10, 0.56, 0.62, 0.585), (0.24, 0.555, 0.61, 0.585)],
             (0.24, 0.78, 2.0, 0.55, 0.10), env, 0.022, warp=flare, keel=0.07)
    lo = by_phi((0, -0.06), (0.9, -0.05), (1.5, -0.12), (2.3, -0.27), (PI, -0.36))
    ph = around(0.05, 1.0, step=0.30)

    def slit(p):
        return 0.125 + 0.03 * min(abs(p), 1.2)

    shell(g, h, ph, lambda p: [lo(p), (lo(p) + slit(p)) / 2, slit(p), slit(p) + 0.055, 0.29, *rise(0.29, 0.78, 4)], 0.03,
          hole=lambda p, j: j == 2 and 0.05 < abs(p) < 1.0)
    strip(g, h.path([(p, lo(p) + 0.02) for p in ph], 0.03), 0.065, BRASS, hi=0.018, closed=True)
    strip(g, h.path([(p, slit(p) + 0.085) for p in arc(1.15, 8)], 0.03), 0.05, METAL, hi=0.045)
    strip(g, h.path([(p, 0.335) for p in ph], 0.03), 0.13, BRASS, hi=0.02, closed=True, flat=True)
    for i in range(16):  # lozenges on the band
        p = TAU * i / 16
        n = h.normal(p, 0.335)
        level = Vector((0, 1, 0)).cross(n).normalized()
        gem = orc.Geo()
        orc.ellipsoid(gem, (0, 0, 0), (0.060, 0.038, 0.012), DARK, u=4, v=2)
        gem.verts = [h.at(p, 0.335, 0.052) + level * v.x + n.cross(level) * v.y + n * v.z for v in gem.verts]
        g.add(gem.verts, gem.faces, gem.mats)
    comb = midline(h, 0.40, 0.0, 6)
    strip(g, [(p + n * 0.02, n) for p, n in comb], 0.07, BRASS, hi=0.045)
    for k in range(3):  # lames of the tail
        strip(g, h.path([(PI + d, -0.02 - 0.10 * k + 0.035 * d * d) for d in arc(1.0, 6)], 0.028), 0.028,
              DARK if k % 2 else BRASS, hi=0.020)
    for x, mat, long in ((-0.10, ACCENT, 0.92), (0.0, BONE, 1.12), (0.10, ACCENT, 0.92)):
        pts = [(x * 0.5, 0.52, 0.52), (x * 1.1, 0.98, 0.66), (x * 1.6, 0.52 + long * 0.70, 1.02),
               (x * 2.0, 0.30 + long * 0.55, 1.50), (x * 2.3, -0.02 + long * 0.35, 1.78)]
        leaf(g, pts, [0.03, 0.10, 0.15, 0.15, 0.09, 0.01], (1, 0, -4 * x), 0.035, mat, 12)
    orc.ellipsoid(g, (0, 0.52, 0.54), (0.09, 0.11, 0.09), BRASS, u=6, v=4)
    neck = h.beside([(-0.62, 0.40, 0.40, 0.44), (-0.40, 0.47, 0.46, 0.50), (-0.10, 0.525, 0.52, 0.555), (0.08, 0.53, 0.53, 0.56)])
    for y0, y1, mat in ((-0.50, -0.28, METAL), (-0.30, 0.0, DARK)):  # neck lames under the tail, in place of mail
        panel(g, neck, arc(1.75, 8, mid=PI), lambda p: y0, lambda p: y1, 1, mat, th=0.025 if mat == METAL else 0.015)
    bev = h.beside([(-0.80, 0.42, 0.52, 0.4), (-0.55, 0.47, 0.57, 0.45), (-0.25, 0.565, 0.65, 0.5), (0.06, 0.60, 0.67, 0.5)],
                   keel=0.34)
    front = arc(1.55, 10)

    def top(p):
        return 0.075 - 0.17 * (abs(p) / 1.55) ** 1.5

    def hem(p):
        return -0.58 + 0.05 * abs(p)

    panel(g, bev, front, hem, top, 3, METAL)
    for f in (top, hem):
        strip(g, bev.path([(p, f(p)) for p in front], 0.03), 0.055, BRASS, hi=0.018)
    strip(g, bev.path([(0, 0.05 - 0.60 * k / 4) for k in range(5)], 0.028), 0.05, BRASS, hi=0.03)
    panel(g, bev, front, lambda p: -0.74 + 0.10 * abs(p), lambda p: -0.54 + 0.05 * abs(p), 1, METAL, th=0.018)

    def side(s):
        for k in range(4):  # flutes up the skull
            pts = [(0.45 + 0.55 * k + 0.35 * i / 3, 0.42 + 0.32 * math.sin(PI / 2 * i / 3)) for i in range(4)]
            strip(s, h.path(pts, 0.028), along([0.006, 0.055, 0.04, 0.006], 3), DARK, hi=0.022)
        for k in range(3):  # chased rays sweeping back from the keel
            pts = [(0.12, -0.38 + 0.10 * k), (0.60, -0.34 + 0.11 * k), (1.20 - 0.10 * k, -0.38 + 0.15 * k)]
            strip(s, bev.path(pts, 0.028), [0.006, 0.05, 0.006], DARK, hi=0.018)

    both(g, side)
    return g


def bascinet(env):
    """A tall fluted skull drawn back to a point, a visor drawn out into a beak with a sight on each side, brass pivots,
    chased rays on the cheeks; two neck lames in place of the mail cape."""
    g = orc.Geo()
    h = Hull([(-0.36, 0.50, 0.54, 0.54), (0.10, 0.545, 0.575, 0.585), (0.18, 0.545, 0.57, 0.585)],
             (0.18, 1.10, 1.45, 0.80, 0.30), env, 0.022, keel=0.04)
    lo = by_phi((0, 0.24), (0.9, 0.20), (1.25, -0.22), (1.7, -0.36), (PI, -0.38))
    ph = around(0.9, 1.25, step=0.32)
    shell(g, h, ph, lambda p: [lo(p), lo(p) + (0.25 - lo(p)) * 0.5, 0.25, *rise(0.25, 1.10, 6)], 0.03)
    strip(g, h.path([(p, lo(p) + 0.02) for p in ph], 0.03), 0.06, BRASS, hi=0.018, closed=True)
    strip(g, [(p + n * 0.02, n) for p, n in midline(h, 0.30, -0.34, 7)], 0.06, BRASS, hi=0.05)

    def beak(v, p, y):
        k = max(0.0, 1 - math.hypot(math.sin(p) * 1.02, (y + 0.10) / (0.52 if y > -0.10 else 0.40))) if abs(p) < PI / 2 else 0.0
        return v + Vector((0, -0.10 * k, -0.74 * k ** 0.92))

    vis = h.beside([(-0.52, 0.42, 0.44, 0.4), (-0.25, 0.545, 0.56, 0.5), (0.10, 0.60, 0.63, 0.6), (0.40, 0.575, 0.60, 0.6)], warp=beak)
    half = (0.10, 0.28, 0.46, 0.66, 0.86, 1.18, 1.52)
    cols = [*(-p for p in reversed(half)), 0.0, *half]

    def edge(p):
        return -0.50 + 0.17 * (abs(p) / 1.52) ** 2

    def top(p):
        return 0.40 - 0.20 * (abs(p) / 1.52) ** 2

    def rows(p):
        s = 0.17 - 0.03 * abs(p)
        return [edge(p), -0.27, -0.10, 0.04, s, s + 0.05, top(p)]

    ys = [rows(p) for p in cols]
    hbn.grid_shell(g, len(cols) - 1, 6, False, lambda i, j: vis.at(cols[i], ys[i][j], 0.03), lambda i, j: vis.at(cols[i], ys[i][j]),
                   lambda i, j: not (j == 4 and 0.10 < abs(cols[i] + cols[i + 1]) / 2 < 0.86), METAL)
    for f in (edge, top):
        strip(g, vis.path([(p, f(p)) for p in cols], 0.03), 0.055, BRASS, hi=0.018)
    strip(g, vis.path([(0, y) for y in (0.38, 0.24, 0.10, 0.0, -0.10, -0.20, -0.33, -0.47)], 0.028), 0.035, BRASS, hi=0.02)
    for k in (0, 1):  # neck lames
        neck = h.beside([(-0.70, 0.50, 0.46, 0.50), (-0.45, 0.50, 0.48, 0.52), (-0.24, 0.53, 0.53, 0.57)])
        panel(g, neck, ph, lambda p: (-0.60, -0.45)[k], lambda p: (-0.42, -0.26)[k], 1, (METAL, DARK)[k],
              th=(0.028, 0.014)[k], closed=True)

    def side(s):
        for p in (0.45, 0.95, 1.45, 1.95, 2.5):  # flutes up the skull
            pts = [(p, 0.32 + 0.65 * math.sin(PI / 2 * k / 4)) for k in range(5)]
            strip(s, h.path(pts, 0.028), along([0.006, 0.05, 0.04, 0.03, 0.006], 4), DARK, hi=0.022)
        strip(s, vis.path([(0.06 + 0.225 * k, 0.25 - 0.007 * k) for k in range(5)], 0.03), 0.05, BRASS, hi=0.045)  # brow bar
        breaths(s, vis, [(0.24 + 0.13 * i + 0.065 * (j % 2), 0.04 - 0.095 * j) for j in range(4) for i in range(4 - (j > 1))], 0.021)
        for k in range(4):  # rays running into the beak
            pts = [(1.28 - 0.05 * k, 0.02 - 0.10 * k), (1.02 - 0.03 * k, -0.01 - 0.09 * k), (0.80 - 0.02 * k, -0.05 - 0.075 * k)]
            leaf(s, [vis.at(p, y, 0.03) for p, y in pts], [0.03, 0.028, 0.003], vis.normal(*pts[1]), 0.018, BRASS, 2)
        c = vis.at(1.42, 0.10, 0.04)
        orc.ellipsoid(s, c, (0.05, 0.11, 0.11), BRASS, u=8, v=4)
        stud(s, c + Vector((0.045, 0, 0)), 0.045, METAL)

    both(g, side)
    return g


def barbute(env):
    """A T-shaped opening framed in brass, swept lines from brow to nape, a comb and a long horse tail out of a socket on
    the crown."""
    g = orc.Geo()

    def warp(v, p, y):
        k = max(0.0, -0.20 - y) / 0.45
        return v + Vector((0, 0, 0.16 * k * k * max(0.0, -math.cos(p))))

    h = Hull([(-0.72, 0.40, 0.58, 0.48), (-0.40, 0.505, 0.61, 0.50), (0.0, 0.545, 0.62, 0.56), (0.28, 0.54, 0.60, 0.585)],
             (0.28, 0.92, 1.8, 0.62, 0.10), env, 0.022, warp=warp, keel=0.09)
    lo = by_phi((0, -0.78), (0.35, -0.74), (1.0, -0.52), (1.7, -0.44), (PI, -0.50))
    ph = around(0.085, 0.22, 0.50, 0.80, step=0.30)

    def e_lo(p):
        return mono([(0.0, -0.18), (0.085, -0.18), (0.22, -0.045), (0.5, 0.0), (0.8, 0.075)], abs(p))[0]

    def e_hi(p):
        return mono([(0.0, 0.17), (0.35, 0.215), (0.8, 0.165)], abs(p))[0]

    def rows(p):
        a, b = lo(p), e_lo(p)
        return [a, (a + b) / 2, b, e_hi(p), 0.31, *rise(0.31, 0.92, 5)]

    shell(g, h, ph, rows, 0.035, hole=lambda p, j: (j == 2 and abs(p) < 0.80) or (j < 2 and abs(p) < 0.085))
    half = [(0.085, lo(0.085) + (-0.18 - lo(0.085)) * k / 2) for k in range(3)]
    half += [(p, e_lo(p)) for p in (0.22, 0.5, 0.8)] + [(p, e_hi(p)) for p in (0.8, 0.5, 0.22)]
    strip(g, h.path([*half, (0.0, 0.17), *((-p, y) for p, y in reversed(half))], 0.032), 0.055, BRASS, hi=0.03)
    # from the right edge of the slit round the back to the left one
    strip(g, h.path([(p, lo(p) + 0.02) for p in [p for p in ph if p > 0.08] + [p for p in ph if p < -0.08]], 0.03), 0.06, BRASS, hi=0.018)
    strip(g, [(p + n * 0.02, n) for p, n in midline(h, 0.22, -0.46, 8)], 0.075, BRASS, hi=0.06)

    def side(s):
        for k in range(3):
            pts = [(0.30 + 0.32 * i, 0.33 + 0.10 * k + 0.05 * math.sin(i * 0.93) - 0.040 * i) for i in range(7)]
            strip(s, h.path(pts, 0.035), along([0.012, 0.05, 0.045, 0.008], 6), DARK if k else BRASS, hi=0.018)

    both(g, side)
    top = h.apex()
    hb.sweep(g, [top - Vector((0, 0.06, 0)), top + Vector((0, 0.10, 0.02)), top + Vector((0, 0.20, 0.05))], [0.10, 0.055, 0.085], BRASS,
             segs=8)
    way = [top + Vector((0, 0.10, 0.03)), (0, 1.38, 0.24), (0, 1.36, 0.70), (0, 0.80, 1.02), (0, 0.05, 1.02), (0, -0.62, 0.92)]
    for i in range(17):  # the tail: strands out of one socket
        a, k = i * 2.399, math.sqrt((i + 0.5) / 17)
        off = Vector((math.cos(a) * k, 0, math.sin(a) * k)) * 0.22
        pts = [Vector(p) + off * (0.25 + 0.75 * math.sin(PI * min(1.0, j / 5 * 0.62))) for j, p in enumerate(way)]
        pts[-1].y += 0.10 * math.sin(i * 1.7)
        hb.sweep(g, curve(pts, 7), along([0.045, 0.07, 0.075, 0.055, 0.006], 7), ACCENT, segs=4)
    return g


def dread(env):
    """A keeled mask with a narrow slanting sight under a heavy brow, gills, horns thrown forward, spikes on the jaw and a
    fan of blades behind the crown."""
    g = orc.Geo()
    h = Hull([(-0.80, 0.16, 0.50, 0.46), (-0.52, 0.40, 0.60, 0.50), (-0.15, 0.545, 0.63, 0.55), (0.24, 0.545, 0.61, 0.57)],
             (0.24, 0.90, 1.5, 0.72, 0.14), env, 0.022, keel=0.18)
    lo = by_phi((0, -0.86), (0.5, -0.66), (1.0, -0.46), (1.7, -0.36), (PI, -0.44))
    ph = around(0.07, 0.42, 0.78, step=0.30)

    def s_lo(p):
        return 0.015 + 0.17 * min(abs(p), 0.9)

    def s_hi(p):
        return s_lo(p) + 0.030 + 0.045 * math.sin(PI * min(1.0, abs(p) / 0.80))

    shell(g, h, ph, lambda p: [lo(p), lo(p) * 0.5, s_lo(p), s_hi(p), 0.32, *rise(0.32, 0.90, 5)], 0.03,
          hole=lambda p, j: j == 2 and 0.07 < abs(p) < 0.78)
    dark_eyes(g, h, s_lo, s_hi, 0.05, 0.82, 4, 0.0)
    strip(g, h.path([(p, lo(p) + 0.02) for p in ph], 0.03), 0.05, DARK, hi=0.018, closed=True)
    strip(g, [(p + n * 0.02, n) for p, n in midline(h, -0.62, 0.10, 8)], 0.05, DARK, hi=0.05)

    def side(s):
        brow = [(0.02 + 0.21 * k, s_hi(0.02 + 0.21 * k) + 0.055) for k in range(6)]
        strip(s, h.path(brow, 0.03), along([0.10, 0.12, 0.10, 0.03], 5), METAL, hi=0.10, flat=True)
        for k in range(4):  # gills
            a = 0.30 + 0.17 * k
            pts = [h.at(a, -0.10 - 0.02 * k, 0.034), h.at(a - 0.05, -0.24, 0.036), h.at(a - 0.13, -0.42 + 0.05 * k, 0.034)]
            leaf(s, pts, [0.004, 0.028, 0.004], h.normal(a, -0.24), 0.014, DARK, 2)
        horn(s, [(0.50, 0.26, 0.02), (0.80, 0.24, 0.06), (1.05, 0.34, -0.14), (1.10, 0.52, -0.48), (0.96, 0.66, -0.80)], 0.13, 0.008,
             10, 6, 3)
        orc.ellipsoid(s, (0.54, 0.26, 0.02), (0.08, 0.17, 0.17), DARK, u=8, v=4)
        for k in range(3):  # jaw spikes
            p, n = h.at(0.75 + 0.22 * k, -0.42 + 0.05 * k), h.normal(0.75 + 0.22 * k, -0.40)
            leaf(s, [p, p + n * 0.13 + Vector((0, -0.07, 0.02)), p + n * 0.24 + Vector((0, -0.24, 0.05))], [0.055, 0.04, 0.003],
                 (0, 0, 1), 0.03, METAL, 2)

    both(g, side)
    for k in range(-4, 5):  # the fan
        a = 0.32 * k
        d = Vector((math.sin(a), math.cos(a), 0.0))
        long = 0.98 - 0.085 * abs(k) - (0.14 if k % 2 else 0.0)
        o = Vector((d.x * 0.30, 0.24 + d.y * 0.34, 0.26))
        pts = [o, o + d * long * 0.5 + Vector((0, 0, 0.12)), o + d * long + Vector((0, 0, 0.34))]
        leaf(g, pts, [0.05, 0.075, 0.115, 0.085, 0.003], (0, 0.25, -1), 0.032, DARK, 4)
        leaf(g, [p + Vector((0, 0, -0.024)) for p in (pts[0], pts[1], pts[2].lerp(pts[1], 0.22))], [0.03, 0.045, 0.074, 0.05, 0.003],
             (0, 0.25, -1), 0.030, METAL, 4)
    return g


def warlord(env):
    """A scowling brass mask with dark eyes, a barred mouth and a beard of plates; a broken crown of steel slabs, great
    horns in brass rings and neck lames."""
    g = orc.Geo()
    h = Hull([(-0.64, 0.46, 0.50, 0.52), (-0.25, 0.58, 0.60, 0.60), (0.28, 0.60, 0.63, 0.63)], (0.28, 0.84, 2.0, 0.6, 0.06), env, 0.022)
    lo = by_phi((0, 0.25), (1.05, 0.25), (1.25, -0.50), (PI, -0.62))
    ph = around(1.05, 1.25, step=0.32)
    shell(g, h, ph, lambda p: [lo(p), (lo(p) + 0.30) / 2, 0.30, *rise(0.30, 0.84, 4)], 0.03)
    nape = h.beside([(-0.86, 0.72, 0.6, 0.84), (-0.62, 0.62, 0.6, 0.72), (-0.35, 0.61, 0.6, 0.645)])
    back = arc(2.05, 10, mid=PI)
    for k in range(3):  # neck lames
        lift = 0.035 - 0.015 * k
        plate = h.beside([(y, x + lift, a, b + lift) for y, x, a, b in nape.prof])
        panel(g, plate, back, lambda p: -0.78 + 0.17 * k, lambda p: -0.56 + 0.17 * k, 1, METAL, th=0.026)
        if k == 0:
            strip(g, plate.path([(p, -0.77) for p in back], 0.026), 0.045, DARK, hi=0.016)

    def stern(v, p, y):
        a = abs(p)
        dz = 0.17 * tent(p, 0.13) * bump(y + 0.07, 0.16)  # nose
        dz += 0.12 * bump(y - 0.215 - 0.05 * a, 0.055) * (1 - 0.35 * tent(p, 0.1))  # scowling brow
        dz += 0.07 * gauss(a - 0.55, y + 0.10, 0.20, 0.09)  # cheekbones
        dz -= 0.055 * gauss(a - 0.36, y - 0.075, 0.17, 0.07)  # eye hollows
        dz += 0.09 * gauss(a, y + 0.56, 0.30, 0.10)  # chin
        dz -= 0.04 * gauss(a - 0.45, y + 0.34, 0.2, 0.09)
        return v + Vector((math.sin(p), 0, -math.cos(p))) * dz

    f = h.beside([(-0.70, 0.36, 0.58, 0.5), (-0.40, 0.52, 0.65, 0.55), (0.0, 0.635, 0.69, 0.6), (0.40, 0.64, 0.685, 0.6)], warp=stern)
    half = (0.13, 0.25, 0.40, 0.62, 0.88, 1.18)
    cols = [*(-p for p in reversed(half)), 0.0, *half]

    def e_lo(p):
        return 0.03 + 0.10 * min(abs(p), 0.8)

    def e_hi(p):
        return e_lo(p) + 0.025 + 0.075 * math.sin(PI * min(1.0, max(0.0, (abs(p) - 0.10) / 0.60)))

    def rows(p):
        a, q = abs(p), (p / 1.18) ** 2
        return [-0.70 + 0.30 * q, -0.56 + 0.2 * q, -0.42 + 0.08 * q, -0.30, -0.17, -0.07, e_lo(p), e_hi(p), 0.21 + 0.05 * a,
                0.30 + 0.06 * a, 0.42]

    ys = [rows(p) for p in cols]
    hbn.grid_shell(g, len(cols) - 1, 10, False, lambda i, j: f.at(cols[i], ys[i][j], 0.03), lambda i, j: f.at(cols[i], ys[i][j]),
                   lambda i, j: not (j == 6 and 0.13 < abs(cols[i] + cols[i + 1]) / 2 < 0.62), BRASS)
    dark_eyes(g, f, e_lo, e_hi, 0.10, 0.66, 3, 0.0)
    leaf(g, [f.at(-0.46, -0.42, 0.025), f.at(0, -0.32, 0.035), f.at(0.46, -0.42, 0.025)], [0.02, 0.06, 0.02], (0, 0, -1), 0.03, DARK, 4)
    for k in range(-3, 4):  # clenched bars over the mouth
        strip(g, f.path([(0.105 * k, -0.26), (0.105 * k, -0.43)], 0.045), 0.036, METAL, hi=0.02, lo=-0.03)
    for k in range(-3, 4):  # beard of plates
        o, long = f.at(0.17 * k, -0.60 + 0.06 * abs(k), 0.03), 0.52 - 0.075 * abs(k)
        leaf(g, [o + Vector((0, 0.10, 0.02)), o + Vector((0.024 * k, -long * 0.5, -0.07)), o + Vector((0.03 * k, -long, 0.02))],
             [0.06, 0.075, 0.06, 0.004], (0, 0, -1), 0.034, METAL if k % 2 else BRASS, 3)
    strip(g, h.path([(p, 0.40) for p in ph], 0.075), 0.15, METAL, hi=0.04, closed=True, flat=True)
    for i in range(-5, 6):  # the crown, tallest in front
        p, tall = 0.44 * i, (0.88, 0.50, 0.68, 0.40, 0.52, 0.36)[abs(i)]
        n, o = Vector((math.sin(p), 0, -math.cos(p))), h.at(p, 0.36, 0.09)
        leaf(g, [o, o + Vector((0, tall * 0.55, 0)) + n * 0.07, o + Vector((0, tall, 0)) + n * 0.05], [0.10, 0.085, 0.12, 0.09, 0.004], n,
             0.045, METAL, 4)
        stud(g, h.at(p, 0.40, 0.125), 0.035, BRASS)

    def side(s):
        horn(s, [(0.56, 0.22, 0.06), (0.92, 0.20, 0.14), (1.28, 0.46, 0.16), (1.40, 0.92, 0.04), (1.22, 1.36, -0.10), (0.98, 1.62, -0.16)],
             0.21, 0.010, 10, 8, 4)
        for x, y, r in ((0.60, 0.215, 0.235), (0.84, 0.19, 0.215)):
            orc.ellipsoid(s, (x, y, 0.09), (0.05, r, r), BRASS, u=8, v=4)

    both(g, side)
    return g


# style -> builder, beards worn under the cheek plates, a wide flare (its look UVs go by the way outwards too)
HELMETS = {"Winged": (winged, True, False), "Hoplite": (hoplite, False, False), "Great": (great_helm, False, False),
           "Kettle": (kettle, False, True), "Officer": (officer, True, True), "Sallet": (sallet, False, True),
           "Bascinet": (bascinet, False, True), "Barbute": (barbute, True, False), "Dread": (dread, False, False),
           "Warlord": (warlord, False, True)}


def make_items(items, ctx):
    """One mesh per helmet and head kind, over the heads (and the beards it leaves visible)."""
    out = {}
    base = items[hb.head_name("plain")]["size"]
    for style, (build, bearded, flared) in HELMETS.items():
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
            frame = folded_down(g.verts) if flared else g.verts  # for the UVs: the same on every head kind
            g.verts = [Vector((v.x * k.x, v.y * k.y, v.z * k.z)) for v in g.verts]
            size, centre = hb.recentre(g)
            out[ha.mesh_name("Helm", style, kind)] = {"geo": g, "size": size, "centre": centre, "host": "Head",
                                                       "frame": frame}
    return out
