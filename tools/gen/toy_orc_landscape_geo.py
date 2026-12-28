"""Palette and mesh primitives of the toy orc landscape kit (tools/gen/toy_orc_landscape.py). Blender-embedded Python only.

Flat-colour toy style, same convention as tools/gen/crown_kit_geo.py: no texture, no UVs that matter; every face corner carries an sRGB colour
(palette x block tint x facet tint x ambient occlusion) in the vertex attribute `Col` (Roblox reads COLOR_0 as sRGB) and the material is one white
flat material. Fire, embers and lava are separate meshes with a white `_Neon` material and their own vertex colours in several amber tones.

Authored in STUDS (1 unit = 1 stud), z up, front = -Y; `Part.emit` writes metres because gv_lib.finalize scales the asset back to studs.
Faces are never welded (every face owns its corners), so shading is faceted and overlapping solids are allowed.
"""
from __future__ import annotations

import math
import random
import sys
from contextlib import contextmanager
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402

V = Vector
S = C.STUD
TAU = math.tau
FLAT, GLOW = "Toy orc | flat colour", "Toy orc | glow_Neon"


def hx(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))


# sRGB, after the owner's orc sheets: warm dark timber, tan rope, cream bone, violet-grey stone, near-black fortress basalt, dark red cloth
WOOD = [hx(c) for c in ("#6B3F23", "#754628", "#60371D", "#7E4D2D")]
WOODD = [hx(c) for c in ("#472A19", "#4F2F1C", "#3F2415")]
WOODL = [hx(c) for c in ("#8F5F38", "#9A683E", "#845530")]
CUT = hx("#D29A5C")
ROPE = hx("#D8AC66")
BONE, BONED = hx("#F2E0B8"), hx("#C39A66")
TIP = hx("#F3D7A2")
STONE = [hx(c) for c in ("#7B7887", "#86838F", "#706D7C", "#8D8996")]
STONED = [hx(c) for c in ("#4B4954", "#56545F", "#45434E", "#605D69")]
MORTAR = hx("#34323B")
BASALT = [hx(c) for c in ("#35363E", "#41424B", "#2C2D34", "#4C4D57")]
RED, REDD, REDL = hx("#A8242A"), hx("#6F141B"), hx("#C93A36")
CREAM, LEATHER, LEATHERD = hx("#E3CD9F"), hx("#B98A55"), hx("#7D5733")
IRON, IROND, IRONL = hx("#5A5B66"), hx("#383942"), hx("#8B8D99")
BRASS, BRASSD = hx("#D9A03A"), hx("#96651E")
ASH = [hx(c) for c in ("#5F5752", "#67605A", "#585049", "#6E665E")]
ASHD, ASHSIDE = hx("#443E3B"), hx("#36302D")
PATH = [hx(c) for c in ("#8A6A4C", "#937353", "#806146", "#9A7B5A")]
CHAR = [hx(c) for c in ("#2B2523", "#36302D", "#231E1D", "#403835")]
SACK = [hx(c) for c in ("#CDAA72", "#C29F67", "#D6B57F")]
# glow tones, deep rim to hot core
G_RIM, G_RED, G_ORANGE, G_AMBER, G_HOT = hx("#A8200A"), hx("#D93C0E"), hx("#FF7A14"), hx("#FFA826"), hx("#FFD95A")
LIGHT = V((-0.42, -0.60, 0.68)).normalized()


def mul(c, k):
    return tuple(max(0.0, min(1.0, v * k)) for v in c)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def T(x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x, y, z))


def Rx(d):
    return Matrix.Rotation(math.radians(d), 4, "X")


def Ry(d):
    return Matrix.Rotation(math.radians(d), 4, "Y")


def Rz(d):
    return Matrix.Rotation(math.radians(d), 4, "Z")


def Sc(k):
    return Matrix.Scale(k, 4)


def frame(a, b, up=V((0, 0, 1))):
    """Matrix with the origin at a and local +Z towards b; local +Y is as close to `up` as possible (X for vertical axes)."""
    a, b = V(a), V(b)
    z = (b - a).normalized()
    u = V(up)
    if abs(z.dot(u)) > 0.96:
        u = V((0, 1, 0))
    x = u.cross(z).normalized()
    y = z.cross(x)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = a
    return m


class Part:
    """One mesh: faces with a colour per corner."""

    def __init__(self, name, seed=1, glow=False, ao=True):
        self.name, self.glow, self.ao = name, glow, ao
        self.rng = random.Random(seed)
        self.faces = []                 # (points, colours)
        self.M = Matrix.Identity(4)

    @contextmanager
    def at(self, m):
        old = self.M
        self.M = old @ m
        try:
            yield self
        finally:
            self.M = old

    # -------------------------------------------------------------- faces
    def pick(self, pal, var=0.05):
        c = self.rng.choice(pal) if isinstance(pal, list) else pal
        return mul(c, self.rng.uniform(1 - var, 1 + var))

    def poly(self, pts, col, out, shade=True):
        """Planar polygon. out: direction the face looks along (local). col: one colour or one per point."""
        q = [self.M @ V(p) for p in pts]
        n = V((0, 0, 0))
        for i, a in enumerate(q):
            b = q[(i + 1) % len(q)]
            n += V(((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y)))
        if n.length < 1e-5:
            return
        n.normalize()
        o = self.M.to_3x3() @ V(out)
        cols = list(col) if isinstance(col[0], (tuple, list)) else [col] * len(q)
        if n.dot(o) < 0:
            q.reverse()
            cols.reverse()
            n = -n
        if shade and not self.glow:
            k = 0.94 + 0.13 * max(0.0, n.dot(LIGHT)) - (0.16 if n.z < -0.5 else 0.0)
            cols = [mul(c, k) for c in cols]
        if len(q) <= 4 and (len(q) == 3 or self._convex(q, n)):
            self.faces.append((q, cols))
        else:
            for t in tessellate_polygon([q]):
                a, b, c = (q[i] for i in t)
                tri, tc = [a, b, c], [cols[i] for i in t]
                cr = (b - a).cross(c - a)
                if cr.length < 1e-6:
                    continue
                if cr.dot(n) < 0:
                    tri.reverse()
                    tc.reverse()
                self.faces.append((tri, tc))

    @staticmethod
    def _convex(q, n):
        for i in range(4):
            a, b, c = q[i], q[(i + 1) % 4], q[(i + 2) % 4]
            if (b - a).cross(c - b).dot(n) < -1e-6:
                return False
        return True

    def tris(self):
        return sum(len(f[0]) - 2 for f in self.faces)

    def slit(self, c, u, v, n, ln, w, col):
        """Thin dark lens on a face: wood grain or a stone crack. c centre on the face, u along, v across, n face normal."""
        c, u, v, n = V(c), V(u), V(v), V(n)
        c = c + n * 0.025
        self.poly([c - u * ln / 2, c + v * w / 2 - u * ln * 0.08, c + u * ln / 2, c - v * w / 2 + u * ln * 0.10], col, n)

    # -------------------------------------------------------------- solids
    def cb(self, c, size, pal, m=None, b=None, jit=0.0, taper=1.0, edge=1.14, var=0.05, side=0.04, skip=(), bot=1.0, grain=False):
        """Chamfered block: centre c, size (x, y, z), optional rotation m, bevel b, corner jitter, +z end scaled by taper (float or (x, y))."""
        rng = self.rng
        col = self.pick(pal, var)
        h = [s / 2 for s in size]
        b = min(size) * 0.16 if b is None else min(b, min(size) * 0.42)
        tp = taper if isinstance(taper, tuple) else (taper, taper)
        at = T(*c) @ (m if m is not None else Matrix.Identity(4))
        P = {}
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    k = tp if sz > 0 else (bot, bot)
                    s = (sx, sy, sz)
                    j = V([rng.uniform(-jit, jit) for _ in range(3)]) if jit else V((0, 0, 0))
                    base = V((sx * h[0] * k[0], sy * h[1] * k[1], sz * h[2])) + j
                    for ax in range(3):
                        P[s, ax] = base - V([0 if i == ax else s[i] * b for i in range(3)])
        with self.at(at):
            for ax in range(3):
                u, w = (ax + 1) % 3, (ax + 2) % 3
                for sg in (-1, 1):
                    nm = "+-"[sg < 0] + "xyz"[ax]
                    if nm in skip:
                        continue
                    pts = []
                    for a, d in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                        s = [0, 0, 0]
                        s[ax], s[u], s[w] = sg, a, d
                        pts.append(P[tuple(s), ax])
                    o = [0, 0, 0]
                    o[ax] = sg
                    self.poly(pts, mul(col, rng.uniform(1 - side, 1 + side)), o)
                    q = [V(x) for x in pts]
                    a_, b_ = q[1] - q[0], q[3] - q[0]
                    if grain and max(a_.length, b_.length) > 2.4 and min(a_.length, b_.length) > 0.45:
                        lng, sht = (a_, b_) if a_.length > b_.length else (b_, a_)
                        for _k in range(1 if lng.length < 7 else 2):
                            f_, e_ = rng.uniform(0.2, 0.8), rng.uniform(0.22, 0.78)
                            self.slit(q[0] + lng * f_ + sht * e_, lng.normalized(), sht.normalized(), V(o), min(lng.length * 0.3, rng.uniform(1.4, 2.8)), min(0.16, sht.length * 0.14), mul(col, 0.60))
            for ax in range(3):                                      # 12 edge chamfers (edge parallel to ax)
                u, w = (ax + 1) % 3, (ax + 2) % 3
                for a in (-1, 1):
                    for d in (-1, 1):
                        if ("+-"[a < 0] + "xyz"[u]) in skip or ("+-"[d < 0] + "xyz"[w]) in skip:
                            continue
                        s0, s1 = [0, 0, 0], [0, 0, 0]
                        s0[ax], s1[ax] = -1, 1
                        s0[u] = s1[u] = a
                        s0[w] = s1[w] = d
                        o = [0, 0, 0]
                        o[u], o[w] = a, d
                        self.poly([P[tuple(s0), u], P[tuple(s1), u], P[tuple(s1), w], P[tuple(s0), w]], mul(col, edge), o)
            if skip:
                return
            for s in {k[0] for k in P}:
                self.poly([P[s, 0], P[s, 1], P[s, 2]], mul(col, edge * 1.04), s)

    def beam(self, a, b, w, d, pal=None, up=V((0, 0, 1)), bev=None, jit=0.0, taper=1.0, end=None, var=0.06):
        """Timber from a to b, w across and d along `up`. end: colour of small pale cut-wood plates on both ends."""
        a, b = V(a), V(b)
        ln = (b - a).length
        m = frame(a, b, up)
        with self.at(m):
            self.cb((0, 0, ln / 2), (w, d, ln), pal or WOOD, b=bev if bev is not None else min(w, d) * 0.17, jit=jit, taper=taper, var=var, side=0.07, grain=ln > 3.2 and min(w, d) > 0.6)
            if end:
                for z, s in ((-0.02, -1), (ln + 0.02, 1)):
                    k = 0.33 if s < 0 else 0.33 * (taper if not isinstance(taper, tuple) else min(taper))
                    self.poly([(-w * k, -d * k, z), (w * k, -d * k, z), (w * k, d * k, z), (-w * k, d * k, z)], end, (0, 0, s))

    def loft(self, rings, cols, caps=(True, True), hint=None):
        """Closed loops of equal length joined to a tube. cols: colour per ring, or per ring gap a list per side."""
        n = len(rings[0])
        for i in range(len(rings) - 1):
            A, B = rings[i], rings[i + 1]
            ca = sum((V(p) for p in A), V()) / n
            cbm = sum((V(p) for p in B), V()) / n
            for k in range(n):
                j = (k + 1) % n
                mid = (V(A[k]) + V(A[j]) + V(B[k]) + V(B[j])) / 4
                out = mid - (ca + cbm) / 2
                c0, c1 = cols[i], cols[i + 1]
                f = 1.0
                self.poly([A[k], A[j], B[j], B[k]], [mul(c0, f), mul(c0, f), mul(c1, f), mul(c1, f)], out)
        if caps[0]:
            self.poly(rings[0], cols[0], V(self._c(rings[0])) - V(self._c(rings[1])))
        if caps[1]:
            self.poly(rings[-1], cols[-1], V(self._c(rings[-1])) - V(self._c(rings[-2])))

    @staticmethod
    def _c(r):
        return sum((V(p) for p in r), V()) / len(r)

    def log(self, a, b, r0, r1=None, n=8, pal=None, cap=CUT, var=0.10, start=22.5, rings=True):
        """Faceted round timber with per-side tints and pale cut ends (a darker bark rim when rings)."""
        r1 = r0 if r1 is None else r1
        a, b = V(a), V(b)
        ln = (b - a).length
        col = self.pick(pal or WOOD, 0.05)
        ang = [math.radians(start) + TAU * i / n for i in range(n)]
        ca, sa = [math.cos(t) for t in ang], [math.sin(t) for t in ang]
        with self.at(frame(a, b)):
            for i in range(n):
                j = (i + 1) % n
                k = self.rng.uniform(1 - var, 1 + var)
                self.poly([(ca[i] * r0, sa[i] * r0, 0), (ca[j] * r0, sa[j] * r0, 0), (ca[j] * r1, sa[j] * r1, ln), (ca[i] * r1, sa[i] * r1, ln)], mul(col, k), (ca[i] + ca[j], sa[i] + sa[j], 0))
            for z, r, s in ((0, r0, -1), (ln, r1, 1)):
                if cap is None:
                    self.poly([(ca[i] * r, sa[i] * r, z) for i in range(n)], mul(col, 1.05), (0, 0, s))
                elif not rings:
                    self.poly([(ca[i] * r, sa[i] * r, z) for i in range(n)], cap, (0, 0, s))
                else:
                    q = r * 0.76
                    for i in range(n):
                        j = (i + 1) % n
                        self.poly([(ca[i] * r, sa[i] * r, z), (ca[j] * r, sa[j] * r, z), (ca[j] * q, sa[j] * q, z), (ca[i] * q, sa[i] * q, z)], mul(col, 1.16), (0, 0, s))
                    self.poly([(ca[i] * q, sa[i] * q, z) for i in range(n)], mul(cap, self.rng.uniform(0.94, 1.04)), (0, 0, s))

    def stake(self, x, y, z0, z1, r, tip=2.6, n=8, lean=(0.0, 0.0), pal=None, tcol=TIP, flat=1.0):
        """Palisade stake: faceted trunk, a small shoulder, then a long pale cut point."""
        rng = self.rng
        col = self.pick(pal or WOOD, 0.08)
        st = rng.uniform(0, TAU)
        zt = z1 - tip
        ln = z1 - z0
        def ring(z, q, rr=1.0):
            f = (z - z0) / ln
            return [V((x + lean[0] * f + math.cos(st + TAU * i / n) * q * rr, y + lean[1] * f + math.sin(st + TAU * i / n) * q * rr * flat, z)) for i in range(n)]
        r0, r1, r2 = ring(z0, r * 1.04), ring(zt, r * 0.98), ring(zt + 0.18, r * 0.86)
        ap = V((x + lean[0] + rng.uniform(-0.12, 0.12) * r, y + lean[1], z1))
        rm = ring(zt + tip * 0.45, r * 0.56)
        for i in range(n):
            j = (i + 1) % n
            o = (r0[i] + r0[j]) / 2 - V((x, y, z0))
            k = rng.choice((0.84, 0.95, 1.04, 1.12)) * rng.uniform(0.97, 1.03)
            self.poly([r0[i], r0[j], r1[j], r1[i]], [mul(col, k * 0.88)] * 2 + [mul(col, k)] * 2, o)
            self.poly([r1[i], r1[j], r2[j], r2[i]], mul(tcol, 0.72), o + V((0, 0, 0.6)))
            if rng.random() < 0.62:
                q = r0[i].lerp(r0[j], rng.uniform(0.35, 0.65)).lerp(r1[i].lerp(r1[j], 0.5), rng.uniform(0.12, 0.88))
                e = (r0[j] - r0[i]).normalized()
                nn = e.cross((r1[i] - r0[i]).normalized())
                self.slit(q, (r1[i] - r0[i]).normalized(), e, nn if nn.dot(o) > 0 else -nn, rng.uniform(1.2, 2.8), 0.15, mul(col, k * 0.58))
            f = 1.0 if i % 2 else 0.90
            self.poly([r2[i], r2[j], rm[j], rm[i]], [mul(tcol, f * 0.90)] * 2 + [mul(tcol, f)] * 2, o + V((0, 0, 0.4)))
            self.poly([rm[i], rm[j], ap], mul(tcol, f * 1.05), o + V((0, 0, 0.4)))
        self.poly(r0, mul(col, 0.7), (0, 0, -1))

    def band(self, m, loop, turns=2, th=0.22, h=0.34, col=ROPE, gap=0.0):
        """Rope wound round a post: loop = (x, y) outline in the frame m (z along the post); each turn is a rounded ring with a twist pattern."""
        n = len(loop)
        with self.at(m):
            for t in range(turns):
                zc = (t - (turns - 1) / 2) * (h + gap)
                k0 = self.rng.uniform(0.93, 1.05)
                off = []
                for x, y in loop:
                    l_ = math.hypot(x, y) or 1.0
                    off.append((x / l_, y / l_))
                for i in range(n):
                    j = (i + 1) % n
                    a, b, oa, ob = loop[i], loop[j], off[i], off[j]
                    lo0, lo1 = (a[0], a[1], zc - h / 2), (b[0], b[1], zc - h / 2 )
                    md0, md1 = (a[0] + oa[0] * th, a[1] + oa[1] * th, zc), (b[0] + ob[0] * th, b[1] + ob[1] * th, zc)
                    hi0, hi1 = (a[0], a[1], zc + h / 2), (b[0], b[1], zc + h / 2)
                    o = (oa[0] + ob[0], oa[1] + ob[1])
                    k = k0 * (1.0 if (i + t) % 2 else 0.88)
                    self.poly([lo0, lo1, md1, md0], mul(col, k * 0.78), (*o, -0.6))
                    self.poly([md0, md1, hi1, hi0], mul(col, k * 1.03), (*o, 0.6))

    def rope_round(self, a, axis, r, turns=2, n=8, **kw):
        """Rope ring(s) round a log of radius r at point a, axis = log direction."""
        a = V(a)
        loop = [(math.cos(TAU * (i + 0.5) / n) * r, math.sin(TAU * (i + 0.5) / n) * r) for i in range(n)]
        self.band(frame(a, a + V(axis)), loop, turns, **kw)

    def rope_box(self, a, axis, w, d, turns=2, up=V((0, 0, 1)), **kw):
        """Rope ring(s) round a square timber (w across, d along up) at point a."""
        a = V(a)
        w, d, c = w / 2 + 0.03, d / 2 + 0.03, min(w, d) * 0.16
        loop = [(-w + c, -d), (w - c, -d), (w, -d + c), (w, d - c), (w - c, d), (-w + c, d), (-w, d - c), (-w, -d + c)]
        self.band(frame(a, a + V(axis), up), loop, turns, **kw)

    def tube(self, pts, radii, cols, n=6, caps=(True, True), start=0.0, tint=0.08):
        """Bent tube through points; radius 0 at the last point gives a tip."""
        pts = [V(p) for p in pts]
        N = len(pts)
        fr = []
        prev = None
        for i in range(N):
            d = (pts[min(N - 1, i + 1)] - pts[max(0, i - 1)]).normalized()
            if prev is None:
                x = (V((0, 0, 1)) if abs(d.z) < 0.9 else V((1, 0, 0))).cross(d).normalized()
            else:
                x = (prev - d * prev.dot(d)).normalized()
            prev = x
            y = d.cross(x)
            fr.append([pts[i] + (x * math.cos(start + TAU * k / n) + y * math.sin(start + TAU * k / n)) * radii[i] for k in range(n)])
        ft = [self.rng.uniform(1 - tint, 1 + tint) for _ in range(n)]
        for i in range(N - 1):
            cm = (pts[i] + pts[i + 1]) / 2
            for k in range(n):
                j = (k + 1) % n
                c0, c1 = mul(cols[i], ft[k]), mul(cols[i + 1], ft[k])
                if radii[i + 1] < 1e-4:
                    q, cc = [fr[i][k], fr[i][j], pts[i + 1]], [c0, c0, c1]
                else:
                    q, cc = [fr[i][k], fr[i][j], fr[i + 1][j], fr[i + 1][k]], [c0, c0, c1, c1]
                self.poly(q, cc, sum(q, V()) / len(q) - cm + (pts[i + 1] - pts[i]) * (radii[i] - radii[i + 1]) * 0.05)
        if caps[0]:
            self.poly(fr[0], cols[0], pts[0] - pts[1])
        if caps[1] and radii[-1] > 1e-4:
            self.poly(fr[-1], cols[-1], pts[-1] - pts[-2])

    def horn(self, base, d0, d1, length, r, segs=6, n=6, col=BONE, dark=BONED, collar=False):
        """Curved tusk or horn: starts along d0 and bends towards d1, tapering to a point."""
        p, d0, d1 = V(base), V(d0).normalized(), V(d1).normalized()
        pts, rad, cols = [p.copy()], [r], [mul(dark, 0.9)]
        for i in range(segs):
            t = (i + 0.5) / segs
            d = d0.slerp(d1, t) if d0.angle(d1) < 3.1 else d0
            p = p + d * (length / segs)
            u = (i + 1) / segs
            pts.append(p.copy())
            rad.append(r * (1 - u ** 1.5) if i < segs - 1 else 0.0)
            cols.append(mix(dark, col, min(1.0, u * 2.2)))
        self.tube(pts, rad, cols, n)
        if collar:
            self.rope_round(V(base) + d0 * r * 0.5, d0, r * 1.0, turns=2, n=n, th=r * 0.28, h=r * 0.45)

    def spike(self, base, top, r, n=6, col=TIP):
        """Straight bone or wood spike."""
        a, b = V(base), V(top)
        m = a.lerp(b, 0.4)
        self.tube([a, m, b], [r, r * 0.72, 0.0], [mul(col, 0.74), col, mul(col, 1.04)], n, tint=0.09)

    def rock(self, c, size, pal=STONE, m=None, cut=0.30, seedpts=10, top=0.74, var=0.08):
        """Chunky faceted boulder standing on local z = 0 of c: convex hull of a jittered, cut block."""
        rng = self.rng
        sx, sy, sz = (s / 2 for s in size)
        pts = []
        for x in (-1, 1):
            for y in (-1, 1):
                f = 1 - rng.uniform(0.0, cut)
                pts.append(V((x * sx * f, y * sy, 0)))
                pts.append(V((x * sx, y * sy * (1 - rng.uniform(0.1, cut + 0.1)), 0)))
                pts.append(V((x * sx * rng.uniform(0.86, 1.0), y * sy * rng.uniform(0.86, 1.0), 2 * sz * rng.uniform(0.35, 0.62))))
                pts.append(V((x * sx * top * rng.uniform(0.75, 1.0), y * sy * top * rng.uniform(0.75, 1.0), 2 * sz * rng.uniform(0.84, 1.0))))
        pts.append(V((0, 0, 2 * sz)) if rng.random() < 0.3 else V((rng.uniform(-0.3, 0.3) * sx, rng.uniform(-0.3, 0.3) * sy, 2 * sz)))
        self.hull(pts, pal, T(*c) @ (m if m is not None else Matrix.Identity(4)), var)

    def hull(self, pts, pal, m=None, var=0.08, edge=None):
        bm = bmesh.new()
        for q in pts:
            bm.verts.new(q)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.02)
        bmesh.ops.convex_hull(bm, input=bm.verts, use_existing_faces=False)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(9), verts=bm.verts, edges=bm.edges)
        bm.normal_update()
        cen = sum((v.co for v in bm.verts), V()) / max(1, len(bm.verts))
        col = self.pick(pal, 0.04)
        with self.at(m if m is not None else Matrix.Identity(4)):
            for f in sorted(bm.faces, key=lambda f: tuple(round(x, 3) for x in f.calc_center_median())):
                k = self.rng.uniform(1 - var, 1 + var) * (1.14 if f.normal.z > 0.6 else 1.0)
                self.poly([v.co.copy() for v in f.verts], mul(col, k), f.calc_center_median() - cen)
        bm.free()

    def crystal(self, base, r, h, lean=(0.0, 0.0), n=6, pal=BASALT, cutk=0.75):
        """Basalt column / spike: prism with a slanted faceted head."""
        rng = self.rng
        b = V(base)
        st = rng.uniform(0, TAU)
        col = self.pick(pal, 0.05)
        def ring(f, rr):
            return [b + V((lean[0] * f + math.cos(st + TAU * i / n) * r * rr * rng.uniform(0.92, 1.06), lean[1] * f + math.sin(st + TAU * i / n) * r * rr * rng.uniform(0.92, 1.06), h * f)) for i in range(n)]
        a, m = ring(0, 1.0), ring(cutk, 0.70)
        t = b + V((lean[0], lean[1], h))
        cen = b + V((lean[0] * 0.4, lean[1] * 0.4, h * 0.4))
        for i in range(n):
            j = (i + 1) % n
            k = (0.86, 1.02, 1.14)[i % 3] * rng.uniform(0.96, 1.04)
            self.poly([a[i], a[j], m[j], m[i]], [mul(col, k * 0.82)] * 2 + [mul(col, k)] * 2, (a[i] + m[j]) / 2 - cen)
            self.poly([m[i], m[j], t], mul(col, k * 1.22), (m[i] + m[j]) / 2 - cen + V((0, 0, h * 0.2)))
        self.poly(a, mul(col, 0.6), (0, 0, -1))

    # -------------------------------------------------------------- sheets
    def sheet(self, grid, col, th=0.16, back=None, out=V((0, -1, 0))):
        """Cloth or hide: grid[row][col] of points; col(r, c) gives the colour of a cell. Closed: front, back (shifted by th) and rim."""
        R_, K_ = len(grid), len(grid[0])
        g = [[V(p) for p in row] for row in grid]
        nrm = [[None] * K_ for _ in range(R_)]
        o = V(out)
        for r in range(R_):
            for c in range(K_):
                du = g[r][min(K_ - 1, c + 1)] - g[r][max(0, c - 1)]
                dv = g[min(R_ - 1, r + 1)][c] - g[max(0, r - 1)][c]
                n = du.cross(dv)
                n = n.normalized() if n.length > 1e-6 else o
                nrm[r][c] = n if n.dot(o) >= 0 else -n
        bk = [[g[r][c] - nrm[r][c] * th for c in range(K_)] for r in range(R_)]
        for r in range(R_ - 1):
            for c in range(K_ - 1):
                n = nrm[r][c] + nrm[r + 1][c + 1]
                q = [(r, c), (r, c + 1), (r + 1, c + 1), (r + 1, c)]
                k = col(r, c)
                kb = back(r, c) if back else mul(k, 0.72)
                for tri in (((0, 1, 2), (0, 2, 3)) if (r + c) % 2 else ((0, 1, 3), (1, 2, 3))):
                    self.poly([g[q[i][0]][q[i][1]] for i in tri], k, n)
                    self.poly([bk[q[i][0]][q[i][1]] for i in tri], kb, -n)
        rim = [(0, c) for c in range(K_)] + [(r, K_ - 1) for r in range(1, R_)] + [(R_ - 1, c) for c in range(K_ - 2, -1, -1)] + [(r, 0) for r in range(R_ - 2, 0, -1)]
        cen = sum((g[r][c] for r, c in rim), V()) / len(rim)
        for i, (r, c) in enumerate(rim):
            r2, c2 = rim[(i + 1) % len(rim)]
            a, b = g[r][c], g[r2][c2]
            out2 = (b - a).cross(nrm[r][c])
            if out2.dot((a + b) / 2 - cen) < 0:
                out2 = -out2
            self.poly([a, b, bk[r2][c2], bk[r][c]], mul(col(min(r, R_ - 2), min(c, K_ - 2)), 1.12), out2)

    def flat(self, outline, y0, y1, col, side=0.8):
        """Extruded outline in the x-z plane, front at y0 (towards -Y); only front and rim."""
        a = [V((x, y0, z)) for x, z in outline]
        b = [V((x, y1, z)) for x, z in outline]
        self.poly(a, col, (0, -1, 0))
        ar = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(outline, outline[1:] + outline[:1]))
        for i in range(len(a)):
            j = (i + 1) % len(a)
            dx, dz = outline[j][0] - outline[i][0], outline[j][1] - outline[i][1]
            o = V((dz, 0, -dx)) * (1 if ar > 0 else -1)
            self.poly([a[i], a[j], b[j], b[i]], mul(col, side), o)

    # -------------------------------------------------------------- output
    def split(self, limit=2900):
        """Cut a too large part into several meshes of at most `limit` triangles (faces keep their order, so solids mostly stay whole)."""
        if self.tris() <= limit:
            return [self]
        k = math.ceil(self.tris() / limit)
        per = self.tris() / k
        out, cur, n = [], [], 0
        for f in self.faces:
            t = len(f[0]) - 2
            if n + t > min(limit, per + 40) and cur:
                out.append(cur)
                cur, n = [], 0
            cur.append(f)
            n += t
        out.append(cur)
        res = []
        for i, fs in enumerate(out):
            q = Part(f"{self.name}-{i + 1}", 1, self.glow, self.ao)
            q.faces = fs
            res.append(q)
        return res

    def emit(self, a, bvh, ground=True):
        name = f"{a.name} | {self.name}"
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        layer = bm.verts.layers.float_color.new("Col")
        dirs = _dirs(18)
        cache = {}
        for pts, cols in self.faces:
            n = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
            vs = []
            cen = sum(pts, V()) / len(pts)
            for p, c in zip(pts, cols):
                k = 1.0
                if self.ao and bvh is not None:
                    key = (round(p.x, 2), round(p.y, 2), round(p.z, 2), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                    k = cache.get(key)
                    if k is None:
                        k = cache[key] = _ao(bvh, p.lerp(cen, 0.08) + n * 0.05, n, dirs, ground)
                v = bm.verts.new(p * S)
                v[layer] = (*mul(c, k), 1.0)
                vs.append(v)
            bm.faces.new(vs)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bad = [f for f in bm.faces if f.calc_area() < 2e-9]
        if bad:
            bmesh.ops.delete(bm, geom=bad, context="FACES")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(material(self.glow))
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = me.color_attributes.find("Col")
        me.shade_flat()
        o = bpy.data.objects.new(name, me)
        a.collection.objects.link(o)
        o.parent = a.root
        o.matrix_parent_inverse = Matrix.Identity(4)
        a.objects.append(o)
        return o


def material(glow):
    """White kit material; the vertex colour is wired into Base Color, otherwise the glTF exporter leaves COLOR_0 out."""
    nm = GLOW if glow else FLAT
    m = bpy.data.materials.get(nm)
    if m is None:
        m = C.material(nm, "#FFFFFF", 0.4, neon=1.0) if glow else C.material(nm, "#FFFFFF", 0.85)
        nt = m.node_tree
        vc = nt.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Col"
        nt.links.new(vc.outputs["Color"], next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
    return m


def _dirs(n):
    out = []
    g = math.pi * (3 - math.sqrt(5))
    for i in range(n):
        z = 1 - (i + 0.5) / n * 0.95
        r = math.sqrt(max(0.0, 1 - z * z))
        out.append((r * math.cos(g * i), r * math.sin(g * i), z))
    return out


def _ao(bvh, org, n, dirs, ground, dist=3.2):
    t = n.cross(V((0, 0, 1)) if abs(n.z) < 0.9 else V((1, 0, 0))).normalized()
    b = n.cross(t)
    occ = 0.0
    for dx, dy, dz in dirs:
        d = t * dx + b * dy + n * dz
        hit = bvh.ray_cast(org, d, dist)
        q = hit[3] if hit[0] is not None else None
        if ground and d.z < -0.02:
            g = org.z / -d.z
            if g < dist and (q is None or g < q):
                q = max(g, 0.0)
        if q is not None:
            occ += 1.0 - q / dist
    return max(0.60, 1.0 - 0.62 * occ / len(dirs))


def bvh_of(parts):
    verts, polys = [], []
    for p in parts:
        if p.glow:
            continue
        for pts, _c in p.faces:
            i = len(verts)
            verts += pts
            polys.append(tuple(range(i, i + len(pts))))
    return BVHTree.FromPolygons(verts, polys, epsilon=1e-5) if polys else None


# ================================================================ composite pieces
_EMB = [(0.0, 0.56), (0.20, 0.60), (0.36, 0.86), (0.60, 1.16), (0.66, 0.80), (0.86, 0.46), (0.80, 0.16), (0.60, -0.04), (0.50, -0.30), (0.60, -0.52), (0.58, -0.98),
        (0.38, -0.70), (0.30, -0.52), (0.24, -0.94), (0.12, -0.62), (0.0, -0.66)]


def emblem(p, m, s, col=BONE, dark=REDD, th=0.12):
    """Pale Blacktusk style skull with horn ears, slanted eyes and tusks; faces -Y in the frame m, about 2 s high."""
    out = [(x * s, z * s) for x, z in _EMB] + [(-x * s, z * s) for x, z in reversed(_EMB[1:-1])]
    with p.at(m):
        p.flat(out, -th, 0.0, col, 0.72)
        for sg in (-1, 1):
            eye = [(0.12, 0.10), (0.58, 0.36), (0.54, 0.08), (0.26, -0.06)]
            p.flat([(sg * x * s, z * s) for x, z in eye], -th - 0.05, -th, dark)
        p.flat([(0.0, -0.12), (0.09, -0.36), (-0.09, -0.36)] if s < 0 else [(0.0, -0.10 * s), (0.10 * s, -0.36 * s), (-0.10 * s, -0.36 * s)], -th - 0.05, -th, dark)


def banner(p, m, w, h, s=None, teeth=5, border=True, emb=True, seed=3, col=RED, depth=0.16):
    """Hanging ragged cloth: top edge at local z = 0, hangs down by h, faces -Y; emblem in the middle."""
    rng = random.Random(seed)
    K_ = teeth * 2 + 1
    xs = [(-0.5 + i / (K_ - 1)) * w for i in range(K_)]
    low = []
    for i in range(K_):
        mid = 1 - abs(i - (K_ - 1) / 2) / ((K_ - 1) / 2)
        low.append(-h * (0.70 + 0.20 * mid + (0.12 if i % 2 else 0.0) + rng.uniform(-0.03, 0.03)))
    rows = 5
    grid = []
    for r in range(rows):
        f = r / (rows - 1)
        grid.append([V((x * (1 - 0.04 * math.sin(f * 3)), 0.14 * math.sin(i * 1.7 + r * 0.8) * (0.3 + f), low[i] * f)) for i, x in enumerate(xs)])
    tint = [rng.uniform(0.86, 1.10) for _ in xs]
    def cc(r, c):
        b = REDD if border and (c == 0 or c == K_ - 2) else col
        return mul(b, tint[c] * (1.06 - 0.05 * r))
    with p.at(m):
        p.sheet(grid, cc, depth, back=lambda r, c: mul(REDD, tint[c]))
        if emb:
            s = s or w * 0.36
            emblem(p, T(0, -0.30, -h * 0.40), s)


def skull(p, m, s=1.0, horns=0.0, jaw=True, tusk=1.0, col=BONE):
    """Tusked beast skull, front -Y, origin at the middle of the head; s = 1 gives about 2.4 wide and 2.8 high."""
    dk = hx("#2A1712")
    c0 = [col, mul(col, 0.95)]
    with p.at(m @ Sc(s)):
        p.cb((0, 0.35, 0.50), (2.30, 1.90, 1.50), c0, b=0.42, taper=(0.86, 0.80))              # cranium
        p.cb((0, 0.05, -0.30), (1.70, 1.50, 1.30), [mul(col, 0.74)], b=0.2)                     # inner face block behind the sockets
        for sg in (-1, 1):
            p.cb((sg * 0.60, -0.62, 0.42), (1.12, 0.62, 0.46), c0, m=Ry(sg * -20) @ Rz(sg * 10), b=0.14)                   # brow
            p.cb((sg * 0.92, -0.42, -0.42), (0.52, 0.85, 0.52), c0, m=Ry(sg * 14), b=0.14)                                  # cheek
            p.poly([(sg * 0.18, -0.735, -0.18), (sg * 0.80, -0.735, 0.22), (sg * 0.88, -0.735, -0.14), (sg * 0.46, -0.735, -0.32)], dk, (0, -1, 0), shade=False)   # eye socket
        p.cb((0, -0.62, -0.42), (0.80, 0.72, 1.10), c0, b=0.16, taper=(0.55, 0.8))              # nose bridge / snout
        p.poly([(-0.17, -1.0, -0.62), (0.17, -1.0, -0.62), (0, -0.985, -0.30)], dk, (0, -1, 0), shade=False)
        p.cb((0, -0.52, -1.00), (1.36, 0.80, 0.42), c0, b=0.12)                                 # upper jaw
        for x in (-0.36, -0.12, 0.12, 0.36):
            p.spike((x, -0.86, -1.12), (x, -0.90, -1.52), 0.11, n=4, col=col)
        if jaw:
            p.cb((0, -0.30, -1.62), (1.30, 0.95, 0.34), c0, b=0.12)
        for sg in (-1, 1):
            if tusk:
                p.horn((sg * 0.66, -0.72, -1.14), (sg * 0.25, -0.35, -1), (sg * 0.12, -0.2, -1), 1.15 * tusk, 0.21, segs=3, n=5, col=col, dark=mul(col, 0.86))
            if horns:
                p.horn((sg * 0.95, 0.35, 0.62), (sg * 1.0, 0, 0.15), (sg * 0.05, -0.1, 1.0), horns, 0.40, segs=6, n=6, col=col)


def fire(g, base, r, h, n=7, seed=1):
    """Flames: a ring of outer tongues and hot inner ones, each graded from yellow foot over orange to a dark red tip."""
    rng = random.Random(seed)
    b = V(base)
    items = [(0.0, 0.0, 0.56, 1.0, 1.0)]
    for i in range(n):
        a = TAU * i / n + rng.uniform(-0.2, 0.2)
        items.append((math.cos(a) * 0.55, math.sin(a) * 0.55, rng.uniform(0.34, 0.46), rng.uniform(0.42, 0.78), 0.86))
    for x, y, q, hh, hot in items:
        c = b + V((x * r, y * r, 0))
        H, Q = h * hh, r * q
        sw = V((rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), 0)) * r * 1.6
        k = 6
        st = rng.uniform(0, TAU)
        def ring(z, rr, off):
            return [c + off + V((math.cos(st + TAU * i / k) * rr, math.sin(st + TAU * i / k) * rr, z)) for i in range(k)]
        rs = [ring(0, Q * 0.75, V()), ring(H * 0.22, Q, sw * 0.1), ring(H * 0.55, Q * 0.62, sw * -0.25)]
        cs = [mix(G_AMBER, G_HOT, hot), mix(G_ORANGE, G_HOT, 0.55 * hot), G_ORANGE]
        tip = c + sw * 0.35 + V((0, 0, H))
        g.loft(rs, cs, caps=(True, False))
        for i in range(k):
            j = (i + 1) % k
            g.poly([rs[-1][i], rs[-1][j], tip], [G_ORANGE, G_ORANGE, G_RED], (rs[-1][i] + rs[-1][j]) / 2 - c)


def coals(p, g, base, r, n=9, seed=2, s=0.5):
    """Bed of dark coals with glowing faces between them."""
    rng = random.Random(seed)
    b = V(base)
    g.poly([b + V((math.cos(TAU * i / 10) * r, math.sin(TAU * i / 10) * r, 0.02)) for i in range(10)], G_RED, (0, 0, 1))
    for i in range(n):
        a, q = TAU * i / n + rng.uniform(-0.3, 0.3), r * (0.35 if i % 3 == 0 else 0.75)
        w = s * rng.uniform(0.8, 1.3)
        pp = p if i % 3 else g
        pp.cb(b + V((math.cos(a) * q, math.sin(a) * q, w * 0.3)), (w, w * 0.9, w * 0.8), CHAR if i % 3 else [G_ORANGE, G_RED], m=Rz(rng.uniform(0, 90)) @ Rx(rng.uniform(-20, 20)), b=0.1)


def masonry(p, x0, x1, z0, z1, y0, y1, rows, wide, pal, seed=5, jit=0.05, b=0.22, gap=0.10, hole=None, proud=0.18, half=False):
    """Courses of chamfered blocks between the planes y0 (front) and y1. wide = (min, max) block width. hole(x0, x1, z0, z1) True leaves a block out.
    Blocks reach exactly x0 and x1, so segments join without a gap."""
    rng = random.Random(seed)
    if isinstance(rows, int):
        hs = [(z1 - z0) / rows * rng.uniform(0.9, 1.1) for _ in range(rows)]
    else:
        hs = list(rows)
    k = (z1 - z0) / sum(hs)
    z = z0
    for r, hh in enumerate(hs):
        hh *= k
        xs = [x0]
        first = True
        while xs[-1] < x1 - 1e-6:
            w = rng.uniform(*wide) * (0.62 if first and r % 2 else 1.0)
            first = False
            nx = xs[-1] + w
            xs.append(x1 if x1 - nx < wide[0] * 0.6 else nx)
        for a, c in zip(xs, xs[1:]):
            if hole and hole(a, c, z, z + hh):
                continue
            fy = y0 + rng.uniform(0, proud)
            by = y1 - (0 if half else rng.uniform(0, proud))
            p.cb(((a + c) / 2, (fy + by) / 2, z + hh / 2), (c - a - (0 if a in (x0,) and c in (x1,) else gap * 0.6), by - fy, hh - gap * 0.6), pal, b=b, jit=jit, skip=("+y",) if half else ())
        z += hh
