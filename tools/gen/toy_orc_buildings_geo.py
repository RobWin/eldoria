"""Assemblies of the toy orc building kit: walls, ragged roofs, frames and furniture. Blender-embedded Python only.
Palette and primitives come from toy_orc_landscape_geo.py, small props from toy_orc_landscape.py; used by tools/gen/toy_orc_buildings.py."""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_buildings_layout as LAY  # noqa: E402
import toy_orc_landscape as KIT  # noqa: E402
from toy_orc_landscape_geo import (BASALT, BONE, BONED, CREAM, CUT, IRON, IROND, IRONL, LEATHER, LEATHERD, MORTAR, RED, REDD, REDL, ROPE, SACK, STONE, STONED, TAU, V, WOOD, WOODD, WOODL,  # noqa: E402
                                   Part, Rx, Ry, Rz, T, coals, fire, masonry, mix, mul, skull)

CLOTH = (RED, REDL, mul(RED, 0.86), RED)
HIDE = (LEATHER, mul(LEATHER, 0.86), mul(LEATHER, 1.10), mul(LEATHERD, 1.15))
SOFT = ("cloth", "fire", "goods")                        # parts without collision: hangings, flames, small things on tables and shelves


class Kit:
    """Named parts of one asset. Roof parts have their own names, so the preview can leave them out."""

    def __init__(self, seed):
        self.seed, self.parts = seed, {}

    def __getitem__(self, name):
        if name not in self.parts:
            i = len(self.parts)
            self.parts[name] = Part(name, self.seed + 13 * i, glow=name == "fire", ao=name != "fire")
        return self.parts[name]


# ------------------------------------------------------------------ bone
def arc(p, pts, radii, n=8, collar=None):
    """Tusk through given points, dark at the root."""
    m = len(pts) - 1
    p.tube(pts, radii, [mix(BONED, BONE, min(1.0, 0.25 + i / m * 1.8)) for i in range(m + 1)], n)
    if collar is not None:
        a, b = V(pts[collar]), V(pts[collar + 1])
        p.rope_round(a.lerp(b, 0.3), b - a, radii[collar] * 1.0, 3, n=n, th=0.24, h=0.42)


def tusk(p, x, y, h, r, lean=0.12, inward=0.0):
    """Upright ground tusk; lean > 0 leans to the outside (sign of x), the tip bends by `inward`."""
    s = 1 if x > 0 else -1
    pts = [(x, y, -0.1), (x + s * lean * h * 0.35, y - 0.1, h * 0.35), (x + s * lean * h * 0.45, y - 0.1, h * 0.7), (x + s * (lean * h * 0.3 - inward), y, h)]
    arc(p, pts, [r, r * 0.9, r * 0.6, 0.0], 7)
    p.rope_round((x + s * lean * h * 0.12, y, h * 0.13), (s * lean, 0, 1), r * 1.0, 3, n=7, th=0.18, h=0.32)
    for k in range(3):
        a = TAU * k / 3 + 0.5
        p.rock((x + math.cos(a) * r * 0.9, y + math.sin(a) * r * 0.9, 0), (r * 1.1, r, r * 0.8), STONED, m=Rz(50 * k))


def trophy(K, x, y, h, s=0.62):
    p = K["bone"]
    p.log((x, y, 0), (x, y, h - 1.6), 0.26, n=6, pal=WOODD)
    skull(p, T(x, y - 0.05, h - 1.15), s, jaw=False, horns=1.2)
    p.rope_round((x, y, h - 2.3), (0, 0, 1), 0.28, 3, n=6, th=0.12, h=0.24)
    p.rock((x, y, 0), (1.3, 1.2, 0.8), STONED)


# ------------------------------------------------------------------ walls
def frame_of(h, side):
    """Matrix and top function of a wall; local x along the wall, -y = outside, y = 0 on the wall line."""
    x0, x1, y0, y1 = h["walls"]
    f = h["top"][side]
    if side == "front":
        return T(0, y0, 0), x0, x1, f, 1
    if side == "back":
        return T(0, y1, 0) @ Rz(180), -x1, -x0, lambda x: f(-x), -1
    if side == "left":
        return T(x0, 0, 0) @ Rz(-90), -y1, -y0, lambda x: f(-x), -1
    return T(x1, 0, 0) @ Rz(90), y0, y1, f, 1


def col_boards(p, x0, x1, w, zlo, top, y, out, pal, lip=0.16, breaks=()):
    """Upright boards from zlo(x) to top(x) on the plane y; every board one raised face with sides."""
    n = max(1, round((x1 - x0) / w))
    xs = sorted({round(x0 + (x1 - x0) * i / n, 3) for i in range(n + 1)} | {b for b in breaks if x0 < b < x1})
    for a, b in zip(xs, xs[1:]):
        za, zb, ta, tb = zlo(a), zlo(b), top(a), top(b)
        if b - a < 0.05 or max(ta - za, tb - zb) < 0.1:
            continue
        ta, tb = max(ta, za), max(tb, zb)
        g, col, k = 0.05, p.pick(pal, 0.12), lip * p.rng.uniform(0.5, 1.4) * out
        p.poly([(a, y, za), (b, y, zb), (b, y, tb), (a, y, ta)], mul(pal[0], 0.45), (0, out, 0))
        p.poly([(a + g, y + k, za), (b - g, y + k, zb), (b - g, y + k, tb), (a + g, y + k, ta)], [mul(col, 0.88)] * 2 + [mul(col, 1.05)] * 2, (0, out, 0))
        p.poly([(a + g, y, za), (a + g, y + k, za), (a + g, y + k, ta), (a + g, y, ta)], mul(col, 1.15), (-1, 0, 0))
        p.poly([(b - g, y, zb), (b - g, y + k, zb), (b - g, y + k, tb), (b - g, y, tb)], mul(col, 0.7), (1, 0, 0))


def rows(p, x0, x1, z0, z1, hh, y, pal, seed=1, round_=False):
    """Lying planks (or round logs) between x0 and x1 on the outside."""
    n = max(1, round((z1 - z0) / hh))
    for i in range(n):
        a, b = z0 + (z1 - z0) * i / n, z0 + (z1 - z0) * (i + 1) / n
        if round_:
            p.log((x0, y + 0.42, (a + b) / 2), (x1, y + 0.42, (a + b) / 2), (b - a) * 0.60, n=8, pal=pal, cap=CUT, rings=False)
        else:
            col, k = p.pick(pal, 0.12), y - 0.12 - 0.10 * (i % 2)
            p.poly([(x0, y, a), (x1, y, a), (x1, y, b), (x0, y, b)], mul(col, 0.45), (0, -1, 0))
            p.poly([(x0, k, a + 0.10), (x1, k, a + 0.10), (x1, k, b - 0.10), (x0, k, b - 0.10)], [mul(col, 0.90)] * 2 + [mul(col, 1.04)] * 2, (0, -1, 0))
            p.poly([(x0, k, b - 0.10), (x1, k, b - 0.10), (x1, y, b - 0.02), (x0, y, b - 0.02)], mul(col, 1.25), (0, -1, 1))
            p.poly([(x0, k, a + 0.10), (x1, k, a + 0.10), (x1, y, a + 0.02), (x0, y, a + 0.02)], mul(col, 0.62), (0, -1, -1))
            if x1 - x0 > 2:
                p.slit((x0 + (x1 - x0) * p.rng.uniform(0.25, 0.75), k, a + (b - a) * p.rng.uniform(0.35, 0.65)), (1, 0, 0), (0, 0, 1), (0, -1, 0), min(2.6, (x1 - x0) * 0.4), 0.14, mul(col, 0.58))


def wall(K, h, side, style, posts, base=2.6, brace=(), gable_pal=WOODD, seed=5, low=None):
    """One wall: basalt course, frame posts with rope, plank or log rows below, upright boards above, boards inside."""
    p, q = K["walls"], K["inner walls"]
    m, x0, x1, top, _s = frame_of(h, side)
    R = h["roofs"][0]
    hole = h["hole"] if side == "front" else None
    e0, e1 = x0 - 0.45, x1 + 0.45
    low = low or min(top(x0), top(x1))                                  # the lying rows end here
    drop = 0.0                                                           # under an eave the roof falls to the outside: frame timbers stay below it
    if (R.axis == "y") != (side in ("front", "back")):
        c = h["walls"][{"left": 0, "right": 1, "front": 2, "back": 3}[side]]
        s_ = -1 if side in ("left", "front") else 1
        drop = max(0.0, R.z(c) - R.z(c + s_ * 1.1)) + 0.15
        low = min(low, R.z(c) - drop * 0.4)
    br = [R.ridge()[0] * _s] if (R.axis == "y") == (side in ("front", "back")) else []
    if len(h["roofs"]) > 1 and side == "front":
        c = h["roofs"][1].ridge()[0]
        br += [c, c - 6.72, c + 6.72]
    spans = [(e0, hole[0] - 1.3), (hole[1] + 1.3, e1)] if hole else [(e0, e1)]
    solid = [(e0, hole[0]), (hole[1], e1)] if hole else [(e0, e1)]
    with p.at(m), q.at(m):
        for i, (a, b) in enumerate(solid):
            col_boards(q, a, b, 1.9, lambda x: 0.4, top, 0.30, 1, WOOD, 0.14, br)
        for i, (a, b) in enumerate(spans):
            if style == "stone":
                masonry(p, a, b, 0, low - 0.3, -0.95, 0.0, max(2, round(low / 2.3)), (2.6, 4.4), STONED, seed=seed + i, jit=0.06, b=0.26, half=True, proud=0.22)
                z0 = low - 0.3
            else:
                masonry(p, a, b, 0, base, -1.0, -0.1, 2 if base > 2 else 1, (2.5, 4.2), STONED if i % 2 else STONE, seed=seed + i, jit=0.08, b=0.24, half=True, proud=0.3)
                z0 = base
                ps = [x for x in posts if a - 0.3 < x < b + 0.3]
                xs = sorted({a, b, *ps})
                for c, d in zip(xs, xs[1:]):
                    rows(p, c, d, z0, low, 1.5 if style != "logs" else 1.7, -0.38, WOOD if style != "scrap" else [*WOOD, *WOODL, *WOODD], round_=style == "logs")
        if max(top(x0), top(x1), *(top(b) for b in br or [x0])) > low + 0.4 or hole:
            for a, b in solid:
                col_boards(p, a, b, 1.55, lambda x: low - 0.1, top, -0.42, -1, gable_pal, 0.2, br)
            if hole:
                for k, out in ((-0.42, -1), (0.30, 1)):
                    col_boards(p if out < 0 else q, hole[0], hole[1], 1.55, lambda x: LAY.DOOR_TOP + 0.05, top, k, out, gable_pal if out < 0 else WOOD, 0.2, br)
        for x in posts:
            if hole and hole[0] - 1.5 < x < hole[1] + 1.5:
                continue
            t = top(x) + 0.05 - drop
            p.beam((x, -0.5, 0), (x, -0.5, t), 1.15, 0.95, WOODD if style == "stone" else WOOD, up=V((0, 1, 0)), bev=0.2)
            for z in (base + 0.6, low - 1.0):
                if z < t - 0.8:
                    p.rope_box((x, -0.5, z), (0, 0, 1), 1.15, 0.95, 3, up=V((0, 1, 0)), th=0.12, h=0.32)
        for a, b in brace:
            t0, t1 = base + 0.4, min(low, top(a) - drop, top(b) - drop) - 0.8
            p.beam((a, -0.78, t0), (b, -0.78, t1), 0.62, 0.5, WOODL, up=V((0, -1, 0)))
            p.beam((b, -0.84, t0), (a, -0.84, t1), 0.62, 0.5, WOODL, up=V((0, -1, 0)))
            p.rope_box(((a + b) / 2, -0.86, (t0 + t1) / 2), (b - a, 0, t1 - t0), 1.0, 0.95, 2, up=V((0, -1, 0)), th=0.16, h=0.32)
        for a, b in spans:
            zb = low if not drop else min(low, R.z(c) - drop - 0.5)
            p.beam((a - 0.2, -0.62, zb), (b + 0.2, -0.62, zb), 0.95, 1.0, WOODL, end=CUT)


def doorway(K, h, stone=False):
    """Frame of the clear opening 9 x 11.4: posts stay behind the leaves, the head beam lies above them."""
    p = K["walls"]
    y0 = h["walls"][2]
    a, b, z = h["hole"]
    for sg, x in ((-1, a), (1, b)):
        if stone:
            masonry(p, *sorted((x, x + sg * 1.5)), 0, z + 0.1, y0 - 0.62, y0 + 0.5, 6, (1.5, 1.6), STONE, seed=int(9 + x), jit=0.0, b=0.22, proud=0.0)
        else:
            p.cb((x + sg * 0.75, y0 - 0.05, z / 2), (1.5, 1.14, z), WOODD, b=0.2, grain=True)
        p.cb((x + sg * 0.95, y0 - 0.1, 0.9), (1.9, 1.2, 1.8), STONED, b=0.25)
    e = next((v for v in (2.3, 1.8, 1.3, 0.9) if min(h["top"]["front"](a - v), h["top"]["front"](b + v)) > z + 1.7), 0.6)
    p.cb(((a + b) / 2, y0 - 0.55, z + 0.95), (b - a + 2 * e, 2.2, 1.7), WOOD, b=0.32, grain=True)
    for sg, x in ((-1, a - 1.2), (1, b + 1.2)) if e > 1.9 else ():
        p.rope_box((x, y0 - 0.55, z + 0.95), (1, 0, 0), 2.2, 1.7, 4, th=0.2, h=0.36)
    p.cb(((a + b) / 2, y0 - 0.1, 0.32), (b - a, 1.6, 0.42), STONED, b=0.1)                         # threshold, below the floor top


# ------------------------------------------------------------------ roof
def roof(K, R, pal=CLOTH, tier=6.0, col=3.4, seed=3, rag=1.5, th=0.40, name="roof", valley=None, end=None, patches=(), rafters=4.4, verge=0.95, style="hide", under=WOODD, fringes=1.0):
    """Ragged roof on the slabs of R. valley(a) = lowest c of the front slope (long hut), end(c) = last a of the porch roof."""
    p, rng = K[name], random.Random(seed)
    top = R.ridge()[0]
    segs = list(zip(R.prof, R.prof[1:]))
    A0, A1 = R.a0, R.a1

    def world(a, c, z):
        return (c, a, z) if R.axis == "y" else (a, c, z)
    for si, ((c0, z0), (c1, z1)) in enumerate(segs):
        if z1 < z0:                                                        # work upwards from the eave on both sides
            (c0, z0), (c1, z1) = (c1, z1), (c0, z0)
        ln = math.hypot(c1 - c0, z1 - z0)
        nc, nz = -(z1 - z0) / ln * (1 if c1 > c0 else -1), abs(c1 - c0) / ln
        N = V(world(0, nc, nz))
        dn = V(world(0, c0 - c1, z0 - z1)).normalized()
        front = valley and c0 < c1

        def pt(a, s, off=0.0):
            f = s / ln
            c = c0 + (c1 - c0) * f
            if front and c < valley(a):
                c = min(valley(a), c1)
            if end:
                a = min(a, end(c))
            z = z0 + (z1 - z0) * (c - c0) / (c1 - c0)
            return V(world(a, c + nc * off, z + nz * off))
        nt, nx = max(1, round(ln / tier)), max(2, round((A1 - A0) / col))
        eave = abs(c0 - top) > abs(c1 - top) and (c0, z0) in (R.prof[0], R.prof[-1])
        xs = [A0 + (A1 - A0) * i / nx for i in range(nx + 1)]
        if front:
            xs = sorted({*xs, *(x for cut in R.cuts for x in cut[:2])})
        for a, b in zip(xs, xs[1:]):                                       # closed deck: boards seen from inside, dark layer above
            for off, out, cc in ((0.0, -N, mul(rng.choice(under), rng.uniform(0.85, 1.15))), (0.12, N, mul(REDD, 0.6))):
                q = [pt(a, 0, off), pt(b, 0, off), pt(b, ln, off), pt(a, ln, off)]
                p.poly(q, cc, out)
        for tr in range(nt):
            s0, s1 = ln * tr / nt, min(ln, ln * (tr + 1) / nt + 0.55)
            sh = 0.5 if tr % 2 else 0.0
            for i in range(nx + (1 if sh else 0)):
                a, b = max(A0, A0 + (A1 - A0) * (i - sh) / nx), min(A1, A0 + (A1 - A0) * (i + 1 - sh) / nx)
                if b - a < 0.3:
                    continue
                if front:                                                  # skip what lies fully in the valley cut
                    lim = max(valley(a), valley(b))
                    if c0 + (c1 - c0) * s1 / ln < lim + 0.2:
                        continue
                base = rng.choice(pal)
                for kk, pp in patches:
                    if rng.random() < kk:
                        base = rng.choice(pp)
                cc = mul(base, rng.uniform(0.94, 1.06) * (0.90 if tr % 2 else 1.0))
                k, g = th * rng.uniform(0.75, 1.35), 0.04
                w = lambda a_, v: pt(a_, s0, k) + dn * v  # noqa: E731
                if style == "plank":
                    v = rng.uniform(0.0, 0.5)
                    lo = [w(a + g, v), w(b - g, v)]
                elif eave and tr == 0:                                      # the eave edge itself; its teeth are the hanging fringe
                    lo = [w(a + g, 0.1), w(b - g, 0.1)]
                else:
                    us = (0.0, rng.uniform(0.16, 0.28), rng.uniform(0.42, 0.55), rng.uniform(0.70, 0.84), 1.0)
                    lo = [w(a + g + (b - a - 2 * g) * u, rag * (rng.uniform(0.55, 1.0) if j % 2 else rng.uniform(0.0, 0.22))) for j, u in enumerate(us)]
                hi = [pt(b - g, s1, 0.16), pt(a + g, s1, 0.16)]
                if (hi[0] - lo[-1]).length < 0.3 and (hi[1] - lo[0]).length < 0.3 or (hi[0] - hi[1]).length < 0.15:
                    continue
                nl = len(lo)
                up = [hi[1].lerp(hi[0], j / (nl - 1)) for j in range(nl)]
                for j in range(nl - 1):
                    if (lo[j] - up[j]).length < 0.2 and (lo[j + 1] - up[j + 1]).length < 0.2:
                        continue
                    f_ = 1.0 if j % 2 else 0.95                             # folds of the cloth
                    p.poly([lo[j], lo[j + 1], up[j + 1]], [mul(cc, 0.88 * f_), mul(cc, 0.88 * f_), mul(cc, 1.06 * f_)], N)
                    p.poly([lo[j], up[j + 1], up[j]], [mul(cc, 0.88 * f_), mul(cc, 1.06 * f_), mul(cc, 1.06 * f_)], N)
                t = N * -k * 0.95
                for u, v in zip(lo, lo[1:]):
                    p.poly([u, v, v + t, u + t], mul(cc, 1.2), dn)
                sd = V(world(1, 0, 0))
                p.poly([lo[0], lo[0] + t, hi[1]], mul(cc, 0.7), -sd)
                p.poly([lo[-1], lo[-1] + t, hi[0]], mul(cc, 0.7), sd)
                if style == "plank" and rng.random() < 0.7:
                    m_ = lo[0].lerp(lo[-1], 0.5).lerp(hi[0].lerp(hi[1], 0.5), 0.12) + N * 0.05
                    p.cb(m_, (0.3, 0.3, 0.3), [IRONL], b=0.08)
        if eave and style != "plank":
            for a, b in zip(xs, xs[1:]):
                if not (front and any(u < (a + b) / 2 < v for u, v, _l in R.cuts)):
                    fringe(K["cloth"], pt(a, 0.15, 0.30), pt(b, 0.15, 0.30), dn, pal, rng, 0.75)
        if fringes and style != "plank":
            for a, o in ((A0 - 0.12, -1), (A1 + 0.12, 1))[:1 if end else 2]:
                fringe(K["cloth"], pt(a, ln * 0.04, 0.32), pt(a, ln, 0.32), V(world(o, 0, 0)), pal, rng, fringes)
        if verge:                                                          # rafters at the gable ends and inside
            f = K[name + " frame"]
            for a in ([A0 + 0.15] if end else [A0 + 0.15, A1 - 0.15]):
                f.beam(pt(a, -0.4, 0.45), pt(a, ln + 0.2, 0.45), verge, verge * 0.85, WOOD, up=N, end=CUT, bev=0.2)
            if rafters:
                n = max(1, round((A1 - A0) / rafters))
                for i in range(1, n):
                    a = A0 + (A1 - A0) * i / n
                    u, v = pt(a, 0.8, -0.18), pt(a, ln - 0.1, -0.18)
                    if (v - u).length > 1.5 and not (end and a > end(c0) - 0.5):
                        f.beam(u, v, 0.55, 0.42, WOODD, up=N)


def fringe(p, a, b, out, pal, rng, k=1.0):
    """Jagged cloth edge hanging from the line a to b; seen from both sides."""
    n = max(1, round((b - a).length / 2.6))
    for i in range(n):
        u, v = a.lerp(b, i / n), a.lerp(b, (i + 1) / n)
        cc = mul(rng.choice(pal), rng.uniform(0.92, 1.05))
        lo = [u.lerp(v, f) + V((0, 0, -d * k)) + out * (0.12 * d * k) for f, d in ((0.0, 0.45), (rng.uniform(0.2, 0.34), rng.uniform(1.5, 2.5)), (0.52, 0.65), (rng.uniform(0.66, 0.82), rng.uniform(1.1, 2.0)), (1.0, 0.45))]
        for j in range(4):
            q = [u.lerp(v, j / 4), u.lerp(v, (j + 1) / 4), lo[j + 1], lo[j]]
            p.poly(q, [mul(cc, 1.08), mul(cc, 1.08), mul(cc, 0.86), mul(cc, 0.86)], out)
            p.poly([x - out * 0.14 for x in q], mul(REDD, 0.8), -out)


def ridge(K, R, r=0.72, a0=None, a1=None, spikes=0, name="roof frame", ropes=3, over=0.9):
    """Ridge log with rope wraps and small bone spikes."""
    p = K[name]
    c, z = R.ridge()
    w = (lambda a, dz=0.0: (c, a, z + dz)) if R.axis == "y" else (lambda a, dz=0.0: (a, c, z + dz))
    a0, a1 = (R.a0 - over if a0 is None else a0), (R.a1 + over if a1 is None else a1)
    p.log(w(a0, 0.75), w(a1, 0.75), r, n=8, pal=WOODL)
    d = V(w(1)) - V(w(0))
    for i in range(ropes):
        p.rope_round(w(a0 + (a1 - a0) * (i + 0.5) / ropes, 0.75), d, r, 4, th=0.2, h=0.4)
    for i in range(spikes):
        a = a0 + (a1 - a0) * (i + 1) / (spikes + 1)
        p.horn(w(a, 1.2), (0, 0, 1), d * 0.35 + V((0, 0, 1)), 2.3, 0.42, segs=4)


# ------------------------------------------------------------------ inside
def bed(p, b):
    x, y, z = b.c
    w, d, _h = b.size
    z0 = LAY.FLOOR
    with p.at(T(x, y, z0)):
        p.cb((0, 0, 0.42), (w - 0.3, d - 0.3, 0.5), WOODD, b=0.1)
        for sx in (-1, 1):
            for sy in (-1, 1):
                p.beam((sx * (w / 2 - 0.25), sy * (d / 2 - 0.25), 0), (sx * (w / 2 - 0.25), sy * (d / 2 - 0.25), 1.6 if sx < 0 else 1.25), 0.45, 0.45, WOOD, up=V((0, 1, 0)))
            p.beam((-w / 2, sx * (d / 2 - 0.12), 0.5), (w / 2, sx * (d / 2 - 0.12), 0.5), 0.3, 0.5, WOOD, end=CUT)
        p.cb((0.1, 0, 0.86), (w - 0.7, d - 0.6, 0.42), [LEATHER], b=0.14, jit=0.05)
        p.cb((0.9, 0, 1.0), (w - 2.4, d - 0.45, 0.36), [RED], b=0.13, jit=0.07)
        p.cb((-0.65, 0, 1.03), (0.7, d - 0.4, 0.40), [CREAM], b=0.13, jit=0.05)
        p.cb((-w / 2 + 0.95, 0, 1.16), (1.05, d - 1.1, 0.42), [CREAM], b=0.18, jit=0.06)


def hearth(K, b, seed=1):
    p, g = K["inside"], K["fire"]
    x, y, _z = b.c
    r = b.size[0] / 2
    n = 9
    for i in range(n):
        a = TAU * i / n
        p.cb((x + math.cos(a) * (r - 0.48), y + math.sin(a) * (r - 0.48), LAY.FLOOR + 0.42), (1.0, r * 0.66, 0.9), STONE if i % 2 else STONED, m=Rz(math.degrees(a)), b=0.2, jit=0.07, taper=0.86)
    c = (x, y, LAY.FLOOR + 0.1)
    coals(p, g, c, r - 0.9, 8, seed, s=0.55)
    for a in (20, 80, 140):
        with p.at(T(x, y, LAY.FLOOR + 0.55) @ Rz(a)):
            p.log((-r * 0.6, 0, -0.1), (r * 0.6, 0, 0.25), 0.22, n=6, pal=WOODD)
    fire(g, (x, y, LAY.FLOOR + 0.35), r * 0.5, 2.8, 5, seed)


def table(p, b, goods, rnd=3):
    x, y, _z = b.c
    w, d = b.size[0], b.size[1]
    z, rng = b.zspan()[1], random.Random(rnd)
    n = 3
    for i in range(n):
        p.cb((x - w / 2 + w * (i + 0.5) / n, y, z - 0.2), (w / n - 0.04, d, 0.4), WOODL, b=0.09, jit=0.03, grain=True, var=0.1)
    for sy in (-1, 1):
        for sx in (-1, 1):
            p.beam((x + sx * (w / 2 - 0.35), y + sy * (d / 2 - 0.6), LAY.FLOOR), (x + sx * (w / 2 - 0.55), y + sy * (d / 2 - 0.75), z - 0.3), 0.5, 0.5, WOOD, up=V((0, 1, 0)))
        p.beam((x - w / 2 + 0.2, y + sy * (d / 2 - 0.68), z - 1.2), (x + w / 2 - 0.2, y + sy * (d / 2 - 0.68), z - 1.2), 0.32, 0.4, WOODD, end=CUT)
    for i in range(3):
        cx, cy = x + rng.uniform(-0.5, 0.5), y - d * 0.32 + d * 0.32 * i
        if i == 1:
            goods.cb((cx, cy, z + 0.12), (1.2, 1.1, 0.2), [WOODD[0]], b=0.08)
            goods.rock((cx, cy, z + 0.15), (0.8, 0.7, 0.55), [REDD])
        else:
            goods.log((cx, cy, z), (cx, cy, z + 0.6), 0.26, n=7, pal=WOODL, cap=WOODD[0], rings=False)


def rack(p, b):
    """Weapon rack; long side along the longer side of the box, front to the room."""
    w, d = b.size[0], b.size[1]
    turn = 0 if w > d else 90 if b.c[0] < 0 else -90
    w = max(w, d)
    z = b.zspan()[1] - LAY.FLOOR
    with p.at(T(b.c[0], b.c[1], LAY.FLOOR) @ Rz(turn)):
        for sg in (-1, 1):
            p.beam((sg * (w / 2 - 0.35), 0.1, 0), (sg * (w / 2 - 0.35), 0.1, z), 0.6, 0.6, WOOD, up=V((0, 1, 0)))
            p.spike((sg * (w / 2 - 0.35), 0.1, z - 0.05), (sg * (w / 2 - 0.35), 0.1, z + 0.5), 0.26)
            p.cb((sg * (w / 2 - 0.35), 0, 0.2), (0.75, 0.98, 0.4), WOODD, b=0.1)
        for zz in (1.1, 3.7):
            p.beam((-w / 2, 0.1, zz), (w / 2, 0.1, zz), 0.4, 0.5, WOODL, end=CUT)
        KIT.axe(p, T(-1.35, -0.25, 0.35), ln=4.5, k=0.85)
        KIT.spear(p, (-0.2, -0.25, 0.2), (0.0, -0.1, z + 0.45), r=0.13, head=1.3)
        KIT.axe(p, T(1.1, -0.25, 0.35), ln=4.2, double=True, k=0.62)


def throne(p, b):
    x, y, _z = b.c
    with p.at(T(x, y, LAY.FLOOR)):
        p.cb((0, 0, 0.35), (5.6, 3.8, 0.7), STONED, b=0.2, jit=0.05)
        p.cb((0, 0.1, 1.35), (3.6, 2.8, 1.4), WOODD, b=0.18)
        p.cb((0, -0.05, 2.15), (3.3, 2.6, 0.34), [RED], b=0.14, jit=0.05)
        for i in (-1, 0, 1):
            p.cb((i * 1.15, 1.45, 2.6 + 0.15 * (i == 0)), (1.1, 0.5, 3.6 + 0.3 * (i == 0)), WOOD, b=0.14, grain=True)
        p.cb((0, 1.16, 3.1), (2.2, 0.2, 1.9), [REDD], b=0.08)
        for sg in (-1, 1):
            p.cb((sg * 1.95, 0, 2.6), (0.6, 2.9, 0.42), WOODL, b=0.12)
            p.beam((sg * 1.95, -1.2, 0.6), (sg * 1.95, -1.2, 2.5), 0.55, 0.55, WOOD, up=V((0, 1, 0)))
            arc(p, [(sg * 1.9, 1.5, 0.6), (sg * 2.4, 1.5, 2.2), (sg * 2.3, 1.4, 3.6), (sg * 1.5, 1.3, 4.9)], [0.42, 0.40, 0.28, 0.0], 6)
        skull(p, T(0, 1.05, 4.35), 0.5, horns=1.3, jaw=False)


def shelf(p, b, goods, seed=4):
    x, y, z = b.c
    w, d = b.size[0], b.size[1]
    rng = random.Random(seed)
    p.cb((x, y, z), (w, d, 0.3), WOODL, b=0.08, grain=True)
    for i in range(5):
        u = x - w / 2 + 0.8 + (w - 1.6) * i / 4
        p.beam((u, y + d / 2 - 0.12, z - 1.5), (u, y - d / 2 + 0.3, z - 0.15), 0.32, 0.32, WOODD)
    for i in range(9):
        u = x - w / 2 + 0.8 + (w - 1.6) * i / 8 + rng.uniform(-0.2, 0.2)
        k = i % 3
        if k == 0:
            KIT.sack(goods, (u, y, z + 0.15), 0.55, 1.1)
        elif k == 1:
            goods.log((u, y, z + 0.15), (u, y, z + 1.0), 0.42, 0.34, n=7, pal=[LEATHER, LEATHERD], cap=CREAM, rings=False)
        else:
            goods.cb((u, y, z + 0.55), (0.95, 0.9, 0.8), WOOD, m=Rz(12), b=0.1)


def sacks(p, b):
    x, y, _z = b.c
    for dx, dy, r, h, op in ((-0.85, -0.45, 0.9, 1.7, False), (0.8, -0.5, 0.95, 1.6, True), (-0.1, 0.65, 0.85, 1.95, False)):
        KIT.sack(p, (x + dx, y + dy, LAY.FLOOR), r, h, yaw=dx * 40, open_=op)


def interior(K, h):
    p = K["inside"]
    x0, x1, y0, y1 = h["walls"]
    n = round((x1 - x0) / 2.1)
    f = K["floor"]
    f.cb(((x0 + x1) / 2, (y0 + y1) / 2, 0.12), (x1 - x0 - 0.6, y1 - y0 - 0.6, 0.2), [mul(WOODD[0], 0.6)], b=0.02)
    for i in range(n):
        a, b = x0 + 0.35 + (x1 - x0 - 0.7) * i / n, x0 + 0.35 + (x1 - x0 - 0.7) * (i + 1) / n
        f.cb(((a + b) / 2, (y0 + y1) / 2, 0.25), (b - a - 0.05, y1 - y0 - 0.7, 0.5), WOOD, b=0.05, var=0.10, grain=True, skip=("-z",))
    for i, b in enumerate(h["boxes"]):
        fn = {"bed": lambda: bed(p, b), "hearth": lambda: hearth(K, b, i), "table": lambda: table(p, b, K["goods"]), "weapon rack": lambda: rack(p, b), "throne": lambda: throne(p, b), "shelf": lambda: shelf(p, b, K["goods"]), "sacks": lambda: sacks(p, b)}.get(b.name)
        if fn:
            fn()
        elif b.name == "post":
            z = b.zspan()[1]
            p.beam((b.c[0], b.c[1], LAY.FLOOR), (b.c[0], b.c[1], z), b.size[0], b.size[1], WOOD, up=V((0, 1, 0)), bev=0.2)
            for zz in (3.4, z - 3.0):
                p.rope_box((b.c[0], b.c[1], zz), (0, 0, 1), b.size[0], b.size[1], 3, up=V((0, 1, 0)), th=0.12, h=0.32)
            skull(p, T(b.c[0], b.c[1] - b.size[1] / 2 - 0.2, min(9.6, z - 2.2)), 0.5, jaw=False)
