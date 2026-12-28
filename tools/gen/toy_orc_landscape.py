"""Toy orc landscape kit (env-toyorc-*): ash ground, dead nature, palisades, stone walls, a basalt fortress, watchtowers, tents, camp and war props and a
lava tee for the orc realm, in the blocky low-poly toy style. Notes, commands and the review record: docs/TOY-ORC-LANDSCAPE.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_landscape.py -- [--only key,key] [--replace] [--list]

Per id: assets/source/<id>.blend, assets/specs/<id>.json, assets/catalog/models/<id>.json (created once) and the git-ignored assets/export/<id>.glb and
<id>-collision.glb. Ids, sizes, sockets and colliders come from the bpy-free toy_orc_landscape_layout.py; primitives and palette from
toy_orc_landscape_geo.py. Geometry only from code; the owner's design sheets are a private style reference, nothing is traced, copied or stored.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402

import toy_orc_landscape_layout as LAY  # noqa: E402
from toy_orc_landscape_geo import (ASH, ASHD, ASHSIDE, BASALT, BONE, BONED, BRASS, BRASSD, CHAR, CREAM, CUT, FLAT, G_AMBER, G_HOT, G_ORANGE, G_RED, G_RIM,  # noqa: E402
                                   GLOW, IRON, IROND, IRONL, LEATHER, LEATHERD, MORTAR, PATH, RED, REDD, REDL, ROPE, S, SACK, STONE, STONED, TAU, TIP, V, WOOD, WOODD, WOODL, Part,
                                   Rx, Ry, Rz, Sc, T, banner, bvh_of, coals, emblem, fire, frame, hx, masonry, mix, mul, skull)

BUILD = {}


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


# ================================================================ shared assemblies
def stakes(p, x0, x1, tops, r=None, y=0.0, ropes=(5.0, 10.6), rail=True, tip=3.0, seed=4, base=0.0, turns=2, lean=0.10):
    """Row of touching stakes from x0 to x1, one per entry in tops, tied with rope at the given heights to a rear rail."""
    rng = random.Random(seed)
    n = len(tops)
    w = (x1 - x0) / n
    r = r or w * 0.54
    for i, h in enumerate(tops):
        x = x0 + w * (i + 0.5)
        q = r * rng.uniform(0.94, 1.04) if 0 < i < n - 1 else r * 0.96
        yy = y + rng.uniform(-0.12, 0.12)
        p.stake(x, yy, base, h, q, tip=tip * rng.uniform(0.88, 1.1), lean=(rng.uniform(-lean, lean), rng.uniform(-lean, lean)))
        for z in ropes:
            if z < h - tip - 0.6:
                p.rope_round((x, yy, z + rng.uniform(-0.22, 0.22)), (rng.uniform(-0.05, 0.05), 0, 1), q * 1.0, turns=turns, th=0.24, h=0.42)
    if rail:
        for z in ropes:
            p.log((x0 + 0.02, y + r + 0.42, z), (x1 - 0.02, y + r + 0.42, z), 0.5, n=6, pal=WOODD)


def pebbles(p, n, area, pal=STONE, seed=9, s=(0.5, 1.2), z=0.0):
    rng = random.Random(seed)
    for _ in range(n):
        w = rng.uniform(*s)
        p.rock((rng.uniform(area[0], area[1]), rng.uniform(area[2], area[3]), z), (w * 1.3, w, w * 0.8), pal, m=Rz(rng.uniform(0, 360)))


def boards(p, a, b, c, d, n, out, pal=WOODD, lip=0.12, gap=0.05, var=0.12):
    """Boards on the quad a b (lower edge) c d (upper edge, c above b); each is one raised face with two thin sides."""
    a, b, c, d, o = V(a), V(b), V(c), V(d), V(out).normalized()
    for i in range(n):
        u0, u1 = (i + gap) / n, (i + 1 - gap) / n
        col = p.pick(pal, var)
        k = lip * p.rng.uniform(0.5, 1.3)
        q0, q1, q2, q3 = a.lerp(b, u0), a.lerp(b, u1), d.lerp(c, u1), d.lerp(c, u0)
        p.poly([q0 + o * k, q1 + o * k, q2 + o * k, q3 + o * k], [mul(col, 0.86)] * 2 + [mul(col, 1.05)] * 2, o)
        sd = (b - a).normalized()
        p.poly([q0, q0 + o * k, q3 + o * k, q3], mul(col, 1.15), -sd)
        p.poly([q1, q1 + o * k, q2 + o * k, q2], mul(col, 0.7), sd)
    p.poly([a, b, c, d], mul(pal[0], 0.45), o)


def ragged_roof(p, half, z0, z1, n=6, pal=(RED, REDL, REDD), over=0.10, seed=6, ridge=0.75, yaw=0.0, sides=4, tiers=2, th=0.32, start=0.0, under=True, cap=0.96):
    """Pyramid (or cone with more sides) of overlapping ragged strips with timber hips. half: apothem at the eave z0; apex z1."""
    rng = random.Random(seed)
    hw = math.tan(math.pi / sides)
    for s_ in range(sides):
        with p.at(Rz(yaw + 360 / sides * s_)):
            nrm = V((0, -(z1 - z0), half)).normalized()

            def pt(u, t, off=0.0):
                q = 1 - t
                return V((u * half * hw * q, -half * q, z0 + (z1 - z0) * t)) + nrm * off
            if under:
                p.poly([pt(-1, -0.01), pt(1, -0.01), pt(1, 0.99), pt(-1, 0.99)], mul(REDD, 0.55), -nrm)
                p.poly([pt(-1, 0, 0.02), pt(1, 0, 0.02), pt(1, 0.99, 0.02), pt(-1, 0.99, 0.02)], mul(REDD, 0.7), nrm)
            for tr in range(tiers):
                t0, t1 = tr / tiers, min(cap, (tr + 1) / tiers + 0.06)
                m = max(2, round(n * (1 - tr / tiers * 0.55)))
                for i in range(m):
                    sh = 0.5 if tr % 2 else 0.0
                    u0, u1 = max(-1, -1 + 2 * (i - sh) / m), min(1, -1 + 2 * (i + 1 - sh) / m)
                    cols = (rng.choice(pal), rng.uniform(0.88, 1.12))
                    col = mul(*cols)
                    j0, j1 = -rng.uniform(0.0, over), -rng.uniform(0.0, over)
                    jm = -rng.uniform(0.02, over * 1.6)
                    um = u0 + (u1 - u0) * rng.uniform(0.35, 0.65)
                    e, k = 0.02 / m, th * rng.uniform(0.8, 1.35)
                    lo = [pt(u0 + e, t0 + j0, k), pt(um, t0 + jm, k), pt(u1 - e, t0 + j1, k)]
                    hi = [pt(u1 - e, t1, 0.05), pt(u0 + e, t1, 0.05)]
                    p.poly([lo[0], lo[1], lo[2], hi[0], hi[1]], col, nrm)
                    for a_, b_ in ((lo[0], lo[1]), (lo[1], lo[2])):
                        p.poly([a_, b_, b_ - nrm * k * 1.1, a_ - nrm * k * 1.1], mul(col, 1.18), V((0, -1, -0.4)))
                    p.poly([lo[0], lo[0] - nrm * k * 0.9, hi[1]], mul(col, 0.7), (-1, 0, 0))
                    p.poly([lo[2], lo[2] - nrm * k * 0.9, hi[0]], mul(col, 0.7), (1, 0, 0))
                if tr == tiers - 1 and sh:
                    pass
            if ridge:
                p.beam(pt(1, -0.05, 0.16), pt(1, 0.97, 0.10), ridge, ridge * 0.9, WOOD, up=V((1, -1, 0)), end=CUT)


def bowl(p, g, c, r=1.5, h=1.3, flame=4.6, seed=3):
    """Iron fire bowl with coals and flames, foot at c."""
    c = V(c)
    n = 8
    rg = lambda q, z: [c + V((math.cos(TAU * i / n + 0.39) * q, math.sin(TAU * i / n + 0.39) * q, z)) for i in range(n)]  # noqa: E731
    p.loft([rg(r * 0.55, 0), rg(r * 0.95, h * 0.55), rg(r, h)], [IROND, IRON, IRON], caps=(True, False))
    p.loft([rg(r * 1.12, h * 0.8), rg(r * 1.12, h * 1.12)], [IRONL, IRONL], caps=(True, False))
    p.loft([rg(r * 0.86, h * 1.12), rg(r * 0.86, h * 0.6)], [IROND, IROND], caps=(False, False))
    for i in range(n):
        j = (i + 1) % n
        a, b, d, e = rg(r * 1.12, h * 1.12)[i], rg(r * 1.12, h * 1.12)[j], rg(r * 0.86, h * 1.12)[j], rg(r * 0.86, h * 1.12)[i]
        p.poly([a, b, d, e], mul(IRONL, 1.1), (0, 0, 1))
    coals(p, g, c + V((0, 0, h * 0.72)), r * 0.84, 8, seed, s=r * 0.42)
    fire(g, c + V((0, 0, h * 0.85)), r * 0.95, flame, 6, seed)


def prism(p, pts, z0, z1, pal, bev=0.14, var=0.07, edge=1.14, ztilt=0.0):
    """Bevelled flat slab with the outline pts (x, y)."""
    col = p.pick(pal, var)
    cx, cy = sum(q[0] for q in pts) / len(pts), sum(q[1] for q in pts) / len(pts)
    tl = [p.rng.uniform(-ztilt, ztilt) for _ in pts]
    def ins(q, d):
        l_ = math.hypot(q[0] - cx, q[1] - cy) or 1
        return (cx + (q[0] - cx) * (1 - d / l_), cy + (q[1] - cy) * (1 - d / l_))
    n = len(pts)
    top = [V((*ins(q, bev * 1.4), z1 + t)) for q, t in zip(pts, tl)]
    mid = [V((*q, z1 - bev + t)) for q, t in zip(pts, tl)]
    low = [V((*q, z0)) for q in pts]
    p.poly(top, col, (0, 0, 1))
    for i in range(n):
        j = (i + 1) % n
        o = (mid[i] + mid[j]) / 2 - V((cx, cy, z1))
        o.z = 0
        p.poly([mid[i], mid[j], top[j], top[i]], mul(col, edge), o.normalized() + V((0, 0, 1)))
        p.poly([low[i], low[j], mid[j], mid[i]], mul(col, 0.8), o)


def tile_base(p, col=ASHSIDE, z=0.36, h=8.0):
    p.cb((0, 0, z / 2), (2 * h, 2 * h, z), [col], b=0.02)


def slab_grid(p, n, z, pal, jit=0.42, seed=3, gap=0.12, zj=0.10, merge=(), skip=(), half=8.0, bev=0.16):
    """n x n shared-corner slabs covering the tile up to its border; merge: ((i, j), (i2, j2)) cells drawn as one slab."""
    rng = random.Random(seed)
    s = 2 * half / n
    g = {}
    for i in range(n + 1):
        for j in range(n + 1):
            x, y = -half + s * i, -half + s * j
            if 0 < i < n:
                x += rng.uniform(-jit, jit) * s * 0.5
            if 0 < j < n:
                y += rng.uniform(-jit, jit) * s * 0.5
            g[i, j] = (x, y)
    done = set(skip)
    cells = [((i, j), (i, j)) for i in range(n) for j in range(n)]
    for a, b in list(merge) + cells:
        cs = {(i, j) for i in range(a[0], b[0] + 1) for j in range(a[1], b[1] + 1)}
        if cs & done:
            continue
        done |= cs
        q = [g[a[0], a[1]], g[b[0] + 1, a[1]], g[b[0] + 1, b[1] + 1], g[a[0], b[1] + 1]]
        cx, cy = sum(x for x, _ in q) / 4, sum(y for _, y in q) / 4
        out = []
        for x, y in q:
            l_ = math.hypot(x - cx, y - cy)
            e = gap / l_
            out.append((x + (cx - x) * e, y + (cy - y) * e))
        prism(p, out, 0.0, z + rng.uniform(-zj, zj), pal, bev=bev, ztilt=0.03)


# ================================================================ stage 1: style models
@builder("ground-ash-a")
def _(p, g, r):
    tile_base(p, mul(ASHD, 0.8), 0.34)
    slab_grid(p, 4, 0.60, ASH, seed=11, merge=(((0, 0), (1, 0)), ((2, 1), (3, 2)), ((1, 3), (2, 3))))
    pebbles(p, 5, (-6.5, 6.5, -6.5, 6.5), STONE, 5, (0.4, 0.8), 0.5)


@builder("palisade-straight")
def _(p, g, r):
    stakes(p, -8, 8, [15.8, 17.0, 14.9, 16.5, 15.3, 16.9, 15.5], seed=4, tip=3.6)
    pebbles(p, 4, (-7, 7, -1.6, -1.35), STONE, 3, (0.7, 1.2))


@builder("stonework-spiked")
def _(p, g, r):
    p.cb((0, 0, 7.2), (15.2, 3.0, 14.2), [MORTAR], b=0.02)
    masonry(p, -8, 8, 0, 12.0, -2.15, 2.15, [3.3, 3.0, 2.9, 2.8], (3.2, 5.6), STONE, seed=21, jit=0.09, b=0.30)
    masonry(p, -8, 8, 12.0, 15.2, -2.4, 2.4, 1, (4.4, 5.8), STONE, seed=8, jit=0.09, b=0.36, proud=0.1)
    for i, x in enumerate((-6.1, -3.0, 0.2, 3.2, 6.2)):
        h = (4.6, 5.0, 4.4, 5.2, 4.7)[i]
        p.spike((x, 0.1, 14.8), (x + (-0.15, 0.1, 0, 0.12, -0.1)[i], 0.1, 15.2 + h), 0.95, n=6)
    pebbles(p, 4, (-7, 7, -2.6, -2.2), STONE, 13, (0.9, 1.5))


@builder("palisade-gate")
def _(p, g, r):
    for sg in (-1, 1):
        cx = sg * 10.1
        # stone footing
        rng = random.Random(5 + sg)
        for x, y, w, d, h in ((8.0, -3.1, 3.4, 3.0, 5.2), (11.9, -3.3, 3.8, 3.2, 6.2), (9.9, -4.0, 2.6, 1.9, 2.8), (8.0, 3.1, 3.4, 3.0, 4.8), (12.0, 3.2, 3.6, 3.0, 5.6), (13.4, -0.2, 2.0, 3.2, 3.8)):
            p.cb((sg * x, y, h / 2), (w, d, h), STONED, m=Rz(rng.uniform(-7, 7)), b=0.38, jit=0.14, taper=0.86)
        # timber tower
        for x in (7.6, 12.6):
            for y in (-2.3, 2.3):
                p.beam((sg * x, y, 0), (sg * x, y, 21.6), 1.7, 1.7, WOOD, up=V((0, 1, 0)), bev=0.24)
        for y, o in ((-2.2, -1), (2.2, 1)):
            boards(p, (sg * 7.6, y, 2), (sg * 12.6, y, 2), (sg * 12.6, y, 20.6), (sg * 7.6, y, 20.6), 5, (0, o, 0))
        for x, o in ((7.5, -1), (12.7, 1)):
            boards(p, (sg * x, -2.3, 2), (sg * x, 2.3, 2), (sg * x, 2.3, 20.6), (sg * x, -2.3, 20.6), 4, (sg * o, 0, 0))
        for z, e in ((7.6, 0.5), (15.8, 0.7)):
            for y in (-3.3, 3.3):
                p.beam((cx - 3.6 - e, y, z), (cx + 3.6 + e, y, z), 0.9, 1.3, WOOD, end=CUT)
            for x in (-3.4, 3.4):
                p.beam((cx + x, -3.7 - e, z + 0.9), (cx + x, 3.7 + e, z + 0.9), 1.0, 1.0, WOODD, end=CUT)
        for x in (7.6, 12.6):
            p.rope_box((sg * x, -2.3, 11.8), (0, 0, 1), 1.7, 1.7, 3, up=V((0, 1, 0)))
        # head platform
        p.cb((cx, 0, 20.7), (8.4, 7.4, 1.0), WOODD, b=0.2)
        for y in (-3.9, 3.9):
            p.beam((cx - 4.7, y, 21.7), (cx + 4.7, y, 21.7), 1.2, 1.4, WOOD, end=CUT)
        for x in (-4.1, 4.1):
            p.beam((cx + x, -4.7, 22.6), (cx + x, 4.7, 22.6), 1.2, 1.1, WOODL, end=CUT)
        for x in (-1, 1):
            for y in (-1, 1):
                p.horn((cx + x * 4.0, y * 3.9, 22.4), (x * 0.8, y * 0.4, 0.5), (-x * 0.12, 0, 1), 4.0, 0.72, segs=5)
        bowl(p, g, (cx, 0, 21.4), 2.0, 1.9, 5.8, 3 + sg)
        # banner on the front
        p.beam((cx - 3.3, -4.0, 19.1), (cx + 3.3, -4.0, 19.1), 0.7, 0.7, WOODL, end=CUT)
        banner(p, T(cx + sg * 0.3, -4.15, 18.9), 4.7, 11.4, seed=4 + sg)
        for x in (-1.9, 1.9):
            p.rope_box((cx + x, -4.0, 19.1), (1, 0, 0), 0.7, 0.7, 2, th=0.16, h=0.3)
        # palisade stub to the neighbour
        for y, h in ((0.0, 16.2),):
            p.stake(sg * 14.92, y, 0, h, 1.12, tip=3.4)
            for z in (5.0, 10.6):
                p.rope_round((sg * 14.92, y, z), (0, 0, 1), 1.12, 2, th=0.24, h=0.42)
                p.log((sg * 13.4, 1.6, z), (sg * 15.98, 1.6, z), 0.5, n=6, pal=WOODD)
        # bone spikes at the foot
        for x, y, h in ((13.6, -4.6, 5.4), (7.2, -4.8, 4.4)):
            p.spike((sg * x, y, 0), (sg * (x + 0.3), y - 0.5, h), 0.95)
        # jamb and arch
        arc = [(7.0, 0), (7.0, 12.8), (5.0, 16.4), (0, 18.2)]
        for i, ((x0, z0), (x1, z1)) in enumerate(zip(arc, arc[1:])):
            for y in (-1.5, 1.5):
                a, b = V((sg * x0, y, z0)), V((sg * x1, y, z1))
                e = (b - a).normalized() * (0.0 if i == 0 else 0.35)
                p.beam(a - e, b + e, 1.7, 2.0, (WOOD, WOODL, WOOD)[i], up=V((sg * -0.8, 0, 0.6)), bev=0.28)
        for z in (4.6, 11.4):
            p.rope_box((sg * 7.0, -1.5, z), (0, 0, 1), 2.0, 1.7, 3, up=V((0, 1, 0)))
        p.beam((sg * 6.2, 0, 10.6), (sg * 3.9, 0, 14.6), 0.9, 0.9, WOODD)
        # tusks on the arch
        p.horn((sg * 4.7, -2.4, 16.2), (sg * 0.75, -0.35, 0.35), (sg * -0.12, -0.05, 1), 7.6, 1.05, segs=7, collar=True)
        p.horn((sg * 2.4, -1.4, 19.6), (sg * 0.5, -0.2, 0.7), (sg * -0.12, 0, 1), 5.0, 0.8, segs=6, collar=True)
        p.horn((sg * 6.6, -2.5, 9.6), (sg * -0.2, -1, 0.1), (sg * -0.1, -0.35, 1), 3.0, 0.55, segs=4)
        # basalt keystones on top of the arch
        for x, z, w, a in ((5.9, 17.2, 2.4, 38), (3.9, 18.9, 2.6, 22), (1.4, 19.7, 2.8, 6)):
            p.cb((sg * x, 0.2, z), (w, 3.4, 1.7), STONED, m=Ry(sg * a), b=0.32, jit=0.12)
    skull(p, T(0, -2.2, 18.6), 2.05, jaw=False, tusk=1.5)
    # raised portcullis
    for x in (-4.5, -3.0, -1.5, 0.0, 1.5, 3.0, 4.5):
        zt = 17.4 - abs(x) * 0.42
        p.beam((x, 0, 14.0), (x, 0, zt), 0.42, 0.42, [IROND], up=V((0, 1, 0)))
        p.spike((x, 0, 14.05), (x, 0, 12.9), 0.36, n=4, col=IRONL)
    p.beam((-5.6, 0, 14.7), (5.6, 0, 14.7), 0.6, 0.7, WOODD)
    p.beam((-4.6, 0, 16.0), (4.6, 0, 16.0), 0.5, 0.5, [IROND])


def tower_top(p, g, z, seed=2, flame=True):
    """Lookout of the watchtowers: beam frame, plank rail, posts, horns, ragged red roof; deck at z."""
    H = 7.6
    p.cb((0, 0, z + 0.3), (2 * H, 2 * H, 0.8), WOODD, b=0.1)
    for k, (zz, w) in enumerate(((z + 0.2, 1.5), (z + 4.3, 1.05))):
        e = 1.7 - 0.5 * k
        for s_ in (-1, 1):
            p.beam((-H - e, s_ * H, zz), (H + e, s_ * H, zz), w, w, WOOD, end=CUT)
            p.beam((s_ * H, -H - e, zz + w * 0.62), (s_ * H, H + e, zz + w * 0.62), w, w, WOODL if k else WOOD, end=CUT)
    for i in range(4):
        with p.at(Rz(90 * i)):
            boards(p, (-H, -H + 0.1, z + 0.8), (H, -H + 0.1, z + 0.8), (H, -H + 0.1, z + 4.2), (-H, -H + 0.1, z + 4.2), 9, (0, -1, 0), WOOD, lip=0.22)
            p.poly([(-H, -H + 0.45, z + 0.8), (H, -H + 0.45, z + 0.8), (H, -H + 0.45, z + 4.2), (-H, -H + 0.45, z + 4.2)], WOODD[0], (0, 1, 0))
            p.beam((-H + 0.3, -H + 0.3, z), (-H + 0.8, -H + 0.8, z + 11.4), 1.45, 1.45, WOOD, up=V((0, 1, 0)))
            p.rope_box((-H + 0.45, -H + 0.45, z + 6.4), (0.05, 0.05, 1), 1.45, 1.45, 3, up=V((0, 1, 0)))
            p.horn((-H - 0.3, -H - 0.3, z + 4.8), (-0.8, -0.8, 0.2), (0.12, 0.12, 1), 5.2, 0.85, segs=6, collar=True)
            p.spike((0, -H - 0.75, z + 3.4), (0, -H - 1.3, z + 6.9), 0.62)
            p.beam((-H + 0.9, -H + 0.9, z + 8.4), (-H + 3.6, -H + 0.9, z + 11.0), 0.7, 0.7, WOODD)
    zr = z + 11.0
    for s_ in (-1, 1):
        p.beam((-H - 0.9, s_ * (H - 0.8), zr), (H + 0.9, s_ * (H - 0.8), zr), 1.0, 1.2, WOOD, end=CUT)
        p.beam((s_ * (H - 0.8), -H - 0.9, zr + 0.8), (s_ * (H - 0.8), H + 0.9, zr + 0.8), 1.0, 1.0, WOOD, end=CUT)
    ragged_roof(p, 9.0, zr + 0.7, zr + 8.0, n=6, seed=seed, over=0.16, th=0.42, ridge=1.0)
    for i in range(4):
        with p.at(Rz(90 * i)):
            p.horn((-8.4, -8.4, zr + 1.2), (-0.8, -0.8, 0.15), (0.05, 0.05, 1), 4.4, 0.72, segs=5, collar=True)
    p.beam((0, 0, zr + 6.6), (0, 0, zr + 9.6), 1.5, 1.5, WOODL, up=V((0, 1, 0)), taper=0.8)
    p.rope_box((0, 0, zr + 8.3), (0, 0, 1), 1.4, 1.4, 2, up=V((0, 1, 0)))
    p.spike((0, 0, zr + 9.4), (0, 0, zr + 11.9), 0.62)
    if flame:
        p.beam((0, 0, z + 0.4), (0, 0, z + 3.0), 1.4, 1.4, WOODD, up=V((0, 1, 0)))
        bowl(p, g, (0, 0, z + 2.6), 2.3, 1.7, 5.0, seed)


def stone_foot(p, x, y, seed, pal=STONE, k=1.0):
    rng = random.Random(seed)
    sx, sy = (1 if x > 0 else -1), (1 if y > 0 else -1)
    for dx, dy, w, d, h in ((0.0, 0.0, 4.6, 4.6, 4.4), (0.2, 0.2, 3.9, 3.9, 6.6), (-2.7, 0.7, 2.4, 2.6, 2.6), (0.7, -2.7, 2.6, 2.4, 3.0)):
        p.cb((x + sx * dx * k, y + sy * dy * k, h * k / 2), (w * k, d * k, h * k), pal, m=Rz(rng.uniform(-6, 6)), b=0.42, jit=0.16, taper=0.84)


@builder("watchtower")
def _(p, g, r):
    z = 16.0
    a, b = 6.5, 5.7
    for i in range(4):
        with p.at(Rz(90 * i)):
            stone_foot(p, -6.7, -6.7, 30 + i)
            p.beam((-a, -a, 3), (-b, -b, z + 0.4), 2.1, 2.1, WOOD, up=V((0, 1, 0)), bev=0.3)
            boards(p, (-a + 0.6, -a + 1.0, 0.0), (a - 0.6, -a + 1.0, 0.0), (b - 0.4, -b + 1.0, z), (-b + 0.4, -b + 1.0, z), 9, (0, -1, 0.05), WOODD, lip=0.2)
            p.beam((-a - 0.7, -a - 0.1, 7.9), (a + 0.7, -a - 0.1, 7.9), 1.0, 1.3, WOODL, end=CUT)
            if i:
                p.beam((-5.6, -a - 0.1, 8.6), (5.2, -b - 0.2, 15.4), 0.8, 0.95, WOOD, up=V((0, -1, 0)))
                p.beam((5.6, -a - 0.2, 8.6), (-5.2, -b - 0.3, 15.4), 0.8, 0.95, WOODL, up=V((0, -1, 0)))
                p.rope_box((0, -6.25, 12.0), (1, 0, 0.62), 1.3, 1.5, 3)
            p.rope_box((-a + 0.35, -a + 0.35, 10.2), (0.05, 0.05, 1), 2.1, 2.1, 3, up=V((0, 1, 0)), th=0.28, h=0.42)
    # door with a gable of two beams
    boards(p, (-1.8, -7.0, 0), (1.8, -7.0, 0), (1.8, -7.0, 5.2), (-1.8, -7.0, 5.2), 4, (0, -1, 0), WOOD)
    for sg in (-1, 1):
        p.beam((sg * 2.4, -7.3, 0), (sg * 2.4, -7.3, 5.4), 1.1, 1.1, WOODL, up=V((0, 1, 0)))
        p.beam((sg * 3.2, -7.5, 4.7), (sg * -0.3, -7.5, 7.1), 1.2, 1.0, WOOD, up=V((0, -1, 0)), end=CUT)
    p.cb((0.9, -7.25, 2.6), (0.35, 0.3, 0.8), [IROND], b=0.08)
    tower_top(p, g, z)
    p.beam((-3.4, -8.75, 15.4), (3.4, -8.75, 15.4), 0.8, 0.8, WOODL, end=CUT)
    banner(p, T(0, -8.95, 15.2), 5.4, 9.6, seed=9)
    for x, y, h in ((-3.6, -9.0, 3.6), (8.9, -9.1, 4.0), (-9.2, -9.0, 3.2)):
        p.spike((x, y, 0), (x * 1.03, y - 0.3, h), 0.72)


@builder("tent-small")
def _(p, g, r):
    H, W, y0, y1 = 10.4, 6.4, -5.8, 6.8
    rng = random.Random(12)
    for sg in (-1, 1):
        rows, colsn = 6, 7
        tn = [rng.uniform(0.86, 1.1) for _ in range(colsn)]
        rag = [rng.uniform(-0.05, 0.05) for _ in range(colsn)]
        grid = []
        for i in range(rows):
            f = i / (rows - 1)
            row = []
            for j in range(colsn):
                y = y0 + (y1 - y0) * j / (colsn - 1)
                flare = (j - (colsn - 1) / 2) / ((colsn - 1) / 2) * 0.5 * f
                ff = f * (1 + (rag[j] if i == rows - 1 else 0))
                sag = math.sin(f * math.pi) * (0.55 + 0.22 * (j % 2))
                x, z = W * ff + 0.05, H * (1 - ff) + 0.1
                n = V((H, 0, W)).normalized()
                q = V((x, y + flare, max(0.12, z))) - n * sag
                row.append(V((sg * q.x, q.y, q.z)))
            grid.append(row)
        def cc(i, j, sg=sg):
            if (sg, i, j) in ((-1, 2, 1), (-1, 3, 1), (1, 1, 3), (1, 3, 4), (-1, 1, 4)):
                return mul(LEATHER, tn[j])
            return mul(REDD if i == 4 or j in (0, 5) else RED, tn[j] * (1.10 - 0.05 * i))
        p.sheet(grid, cc, 0.22, back=lambda i, j: mul(LEATHERD, 0.8), out=V((sg, 0, 0.6)))
        # flap at the open front
        fl = []
        for i in range(5):
            f = i / 4
            xo, zz = W * f * 0.98, H * (1 - f) + 0.05
            xi = 0.15 + 2.5 * f ** 0.8
            fl.append([V((sg * (xi + (xo - xi) * k / 2), y0 + 0.1 - 0.5 * math.sin(f * 3) * (1 - k / 2), max(0.1, zz * (1 - 0.0 * k)))) for k in range(3)])
        for i in range(5):                                   # flap points must stay below the roof line
            for k in range(3):
                q = fl[i][k]
                q.z = min(q.z, H * (1 - abs(q.x) / W) - 0.05) if abs(q.x) < W else 0.1
                q.z = max(0.08, q.z)
        p.sheet(fl, lambda i, j: mul(CREAM if j == 0 else LEATHER, 0.92 + 0.05 * ((i + j) % 2)), 0.16, back=lambda i, j: LEATHERD, out=V((0, -1, 0)))
        # crossed poles, stick out over the ridge
        for y in (y0 - 0.35, y1 + 0.3):
            a, b = V((sg * (W + 0.3), y, 0)), V((-sg * 1.35, y + (0.25 if sg > 0 else -0.25), H + 2.3))
            p.log(a, b, 0.46, 0.38, n=7, pal=WOOD)
            d = (b - a).normalized()
            p.spike(b - d * 0.2, b + d * 1.5, 0.36, n=6)
        for y in (-2.6, 2.6):
            p.log((sg * (W + 1.2), y, 0.1), (sg * (W + 0.5), y, 1.5), 0.24, n=5, pal=WOODL)
            p.beam((sg * (W + 0.75), y, 0.95), (sg * 4.4, y, 3.3), 0.12, 0.12, [ROPE])
    p.log((0, y0 - 1.2, H + 0.35), (0, y1 + 1.0, H + 0.35), 0.42, n=7, pal=WOODL)
    for y in (y0 - 0.35, y1 + 0.3):
        p.rope_round((0, y, H + 0.2), (0, 1, 0), 0.92, 3, th=0.24, h=0.36)
    for y in (-2.4, 0.6, 3.6):
        p.horn((0, y, H + 0.5), (0, -0.3, 1), (0, 0.5, 1), 2.0, 0.42, segs=4)
    back = [[V((x * W * 0.97 * f, y1 - 0.25 + 0.2 * math.sin(x * 5), max(0.1, H * (1 - f)))) for x in (-1, -0.5, 0, 0.5, 1)] for f in (0.02, 0.35, 0.7, 1.0)]
    p.sheet(back, lambda i, j: mul(RED, (0.92, 1.03, 0.97)[j % 3] - 0.07 * i), 0.18, back=lambda i, j: LEATHERD, out=V((0, 1, 0)))
    skull(p, T(0, y0 - 1.35, H + 0.15) @ Rx(6), 0.82, horns=2.6)
    p.cb((-2.7, 1.8, 0.35), (2.6, 6.4, 0.6), [LEATHER], b=0.2)
    p.log((-3.9, 4.6, 0.95), (-1.5, 4.6, 0.95), 0.5, n=7, pal=[CREAM], cap=CREAM)
    p.cb((2.8, 3.6, 0.8), (1.9, 1.8, 1.6), WOOD, m=Rz(12))
    pebbles(p, 5, (-7, 7, -7.4, -6.6), STONE, 2, (0.5, 1.0))


@builder("campfire")
def _(p, g, r):
    rng = random.Random(3)
    for i in range(10):
        a = TAU * i / 10 + rng.uniform(-0.1, 0.1)
        s = rng.uniform(0.9, 1.15)
        p.cb((math.cos(a) * 3.0, math.sin(a) * 3.0, 0.62 * s), (1.5 * s, 1.75 * s, 1.35 * s), STONE, m=Rz(math.degrees(a)) @ Rx(rng.uniform(-8, 8)), b=0.32, jit=0.12, taper=0.8)
    p.poly([(math.cos(TAU * i / 12) * 2.8, math.sin(TAU * i / 12) * 2.8, 0.12) for i in range(12)], CHAR[2], (0, 0, 1))
    coals(p, g, (0, 0, 0.14), 2.2, 13, 4, 0.8)
    for i in range(6):
        a = TAU * i / 6 + 0.3
        p.log((math.cos(a) * 2.7, math.sin(a) * 2.7, 0.35), (math.cos(a + 0.35) * -0.5, math.sin(a + 0.35) * -0.5, 3.0), 0.42, 0.34, n=6, pal=CHAR if i % 2 else WOODD, cap=mul(CUT, 0.8))
    fire(g, (0, 0, 0.6), 2.0, 6.2, 8, 5)
    p.log((-3.9, -3.2, 0.36), (-1.6, -4.1, 0.36), 0.36, n=7, pal=WOOD)
    p.log((3.4, 2.6, 0.32), (2.2, 3.9, 0.36), 0.32, n=7, pal=WOOD)


@builder("clan-banner")
def _(p, g, r):
    for x, y, w, h in ((-0.9, -0.2, 1.9, 1.9), (0.95, 0.1, 1.8, 1.6), (0.1, 1.05, 1.7, 1.3), (0.2, -1.1, 1.5, 1.1)):
        p.cb((x, y, h / 2), (w, w * 0.95, h), STONED, m=Rz(20 * x), b=0.28, jit=0.1, taper=0.82)
    p.beam((0, 0.3, 0), (0, 0.3, 15.6), 1.15, 1.15, WOOD, up=V((0, 1, 0)), taper=0.86)
    for z in (4.2, 9.4):
        p.rope_box((0, 0.3, z), (0, 0, 1), 1.1, 1.1, 3, up=V((0, 1, 0)))
    p.beam((-3.9, -0.35, 14.0), (3.9, -0.35, 14.0), 0.95, 0.95, WOODL, end=CUT)
    p.rope_box((0, 0.0, 14.0), (0.35, 0, 1), 1.2, 1.9, 4, up=V((0, 1, 0)), th=0.25)
    for sg in (-1, 1):
        p.horn((sg * 3.8, -0.35, 14.0), (sg, 0, 0.05), (sg * -0.1, 0, 1), 3.0, 0.52, segs=5, collar=True)
        p.rope_box((sg * 2.3, -0.35, 14.0), (1, 0, 0), 0.95, 0.95, 2)
        p.beam((sg * 0.35, 0.3, 11.2), (sg * 2.4, 0.0, 13.6), 0.5, 0.5, WOODD)
    p.spike((0, 0.3, 15.4), (0, 0.3, 17.5), 0.52)
    banner(p, T(0, -0.95, 13.6), 6.4, 10.6, seed=5)


# ================================================================ small shared pieces
def earth(p, n, z, colf, amp=0.10, half=8.0, seed=1):
    """Faceted ground surface; the border stays exactly at z so tiles meet flush."""
    rng = random.Random(seed)
    s = 2 * half / n
    g = {(i, j): V((-half + s * i + (rng.uniform(-0.3, 0.3) * s if 0 < i < n else 0), -half + s * j + (rng.uniform(-0.3, 0.3) * s if 0 < j < n else 0), z + (rng.uniform(-amp, amp) if 0 < i < n and 0 < j < n else 0))) for i in range(n + 1) for j in range(n + 1)}
    for i in range(n):
        for j in range(n):
            q = [g[i, j], g[i + 1, j], g[i + 1, j + 1], g[i, j + 1]]
            for t in ((0, 1, 2), (0, 2, 3)) if (i + j) % 2 else ((0, 1, 3), (1, 2, 3)):
                c = sum((q[k] for k in t), V()) / 3
                p.poly([q[k] for k in t], mul(colf(c.x, c.y), rng.uniform(0.95, 1.05)), (0, 0, 1))


def pole(p, a, b, r, tip=1.8, pal=WOOD, n=7, tcol=TIP):
    """Pointed pole from a to b with a pale tip."""
    a, b = V(a), V(b)
    d = (b - a).normalized()
    p.log(a, b - d * tip, r, r * 0.92, n=n, pal=pal, rings=False)
    p.spike(b - d * tip, b, r * 0.86, n=n, col=tcol)


def bone(p, a, b, r, col=BONE):
    a, b = V(a), V(b)
    d = (b - a).normalized()
    s = d.cross(V((0, 0, 1)) if abs(d.z) < 0.9 else V((1, 0, 0))).normalized()
    c = [col, mul(col, 0.93)]
    p.log(a, b, r * 0.72, r * 0.72, n=6, pal=c, cap=None)
    for e, sg in ((a, -1), (b, 1)):
        for k in (-1, 1):
            p.cb(e + d * sg * r * 0.3 + s * k * r * 0.75, (r * 1.5, r * 1.5, r * 1.7), c, m=frame((0, 0, 0), d), b=r * 0.45)


def axe(p, m, ln=6.0, double=False, k=1.0):
    """Crude orc axe along local +Z, blade towards -X, faces -Y."""
    with p.at(m):
        p.beam((0, 0, 0), (0, 0, ln), 0.34 * k, 0.40 * k, WOODL, up=V((0, 1, 0)))
        p.rope_box((0, 0, ln * 0.25), (0, 0, 1), 0.34 * k, 0.4 * k, 3, up=V((0, 1, 0)), th=0.09, h=0.2)
        z = ln - 0.75 * k
        for sg in (-1, 1) if double else (-1,):
            out = [(0.1, 0.5), (0.75, 0.62), (1.45, 1.25), (1.75, 0.1), (1.5, -1.25), (0.8, -0.55), (0.1, -0.5)]
            pts = [(sg * x * k, z + y * k) for x, y in out]
            p.flat(pts, -0.20 * k, 0.20 * k, IRON, 0.8)
            p.flat([(x, y) for x, y in reversed(pts)], 0.21 * k, 0.20 * k, IRON, 0.8)
            p.poly([(x, 0.205 * k, y) for x, y in pts], mul(IRON, 0.9), (0, 1, 0))
            e = [pts[2], pts[3], pts[4], (sg * 1.35 * k, z - 0.55 * k), (sg * 1.5 * k, z + 0.1 * k), (sg * 1.2 * k, z + 0.7 * k)]
            p.poly([(x, -0.225 * k, y) for x, y in e], IRONL, (0, -1, 0))
            p.poly([(x, 0.23 * k, y) for x, y in e], IRONL, (0, 1, 0))
        p.cb((0, 0, z), (0.62 * k, 0.6 * k, 1.15 * k), [IROND], b=0.12 * k)


def spear(p, a, b, r=0.17, head=1.6):
    a, b = V(a), V(b)
    d = (b - a).normalized()
    p.log(a, b - d * head, r, n=6, pal=WOODL, rings=False)
    p.rope_round(b - d * (head + 0.35), d, r * 1.1, 3, n=6, th=0.09, h=0.18)
    m = b - d * head
    p.tube([m, m + d * head * 0.35, b], [r * 1.0, r * 2.6, 0], [IROND, IRON, IRONL], 4)


def cleaver(p, m, ln=5.0, k=1.0):
    """Broad orc blade along local +Z, faces -Y."""
    with p.at(m):
        p.beam((0, 0, 0), (0, 0, 1.5), 0.36, 0.36, LEATHERD if isinstance(LEATHERD, list) else [LEATHERD], up=V((0, 1, 0)))
        p.cb((0, 0, 1.6), (1.5, 0.42, 0.36), [IROND], b=0.1)
        o = [(-0.42, 1.7), (0.42, 1.7), (0.62, ln * 0.7), (0.9, ln * 0.82), (-0.1, ln), (-0.55, ln * 0.8), (-0.42, ln * 0.6), (-0.6, ln * 0.5)]
        p.flat(o, -0.12 * k, 0.12 * k, IRON, 0.8)
        p.poly([(x, 0.12 * k, z) for x, z in o], mul(IRON, 0.9), (0, 1, 0))
        e = [(0.42, 1.8), (0.62, ln * 0.7), (0.9, ln * 0.82), (-0.1, ln), (0.35, ln * 0.78), (0.2, 1.9)]
        for y in (-0.135 * k, 0.135 * k):
            p.poly([(x, y, z) for x, z in e], IRONL, (0, y, 0))


def arrow(p, a, d, ln=2.6):
    """Arrow sticking in the ground at a, shaft along d, dark red fletching."""
    a, d = V(a), V(d).normalized()
    b = a + d * ln
    p.log(a - d * 0.2, b, 0.075, n=4, pal=WOODL, cap=None)
    with p.at(frame(b - d * 0.75, b)):
        for an in (0, 120, 240):
            with p.at(Rz(an)):
                for s_ in (-1, 1):
                    p.poly([(0.05, s_ * 0.01, 0), (0.34, s_ * 0.01, 0.15), (0.34, s_ * 0.01, 0.8), (0.05, s_ * 0.01, 0.65)], RED if s_ > 0 else REDD, (0, s_, 0))


def shield(p, m, r=1.6, broken=False, col=RED):
    """Round plank shield facing local +Z with iron rim, boss and spikes."""
    n = 10
    with p.at(m):
        rg = lambda q, z, a0=0, a1=n: [(math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z) for i in range(a0, a1)]  # noqa: E731
        hi = n - 3 if broken else n
        face = rg(r, 0.12, 0, hi)
        for i in range(-3, 3):                                # planks: strips of the disc
            x0, x1 = i * r / 3, (i + 1) * r / 3
            y0, y1 = (math.sqrt(max(0.0, r * r - x * x)) for x in (x0, x1))
            cut = -0.15 * r if broken and i >= 1 else None
            lo = (cut + 0.2 * (i % 2), cut - 0.15) if cut is not None else (-y0, -y1)
            pts = [(x0 + 0.03, lo[0], 0.14), (x1 - 0.03, lo[1], 0.14), (x1 - 0.03, y1, 0.14), (x0 + 0.03, y0, 0.14)]
            p.poly(pts, mul(col if i % 2 else REDD, 1.05), (0, 0, 1))
            p.poly([(x, y, -0.12) for x, y, _ in pts], WOODD[0], (0, 0, -1))
        del face
        for i in range(hi if not broken else n - 4):
            a, b = TAU * i / n - (0.0 if not broken else -0.2), TAU * (i + 1) / n + (0.0 if not broken else 0.2)
            p.beam((math.cos(a) * r, math.sin(a) * r, 0), (math.cos(b) * r, math.sin(b) * r, 0), 0.30, 0.42, [IRON], bev=0.08)
        p.cb((0, 0, 0.25), (0.95, 0.95, 0.5), [IRONL], b=0.2, taper=0.6)
        p.spike((0, 0, 0.4), (0, 0, 1.0), 0.22, n=5, col=IRONL)


def wheel(p, m, r=2.2, w=0.7, pal=WOOD, spokes=6, iron=True):
    """Spoked wheel, axle along local +Z."""
    n = 12
    with p.at(m):
        for i in range(n):
            a, b = TAU * i / n, TAU * (i + 1) / n
            p.beam((math.cos(a) * r, math.sin(a) * r, 0), (math.cos(b) * r, math.sin(b) * r, 0), w, 0.55, pal, up=V((math.cos((a + b) / 2), math.sin((a + b) / 2), 0)), bev=0.1)
        for i in range(spokes):
            a = TAU * i / spokes + 0.2
            p.beam((0, 0, 0), (math.cos(a) * r, math.sin(a) * r, 0), 0.36, 0.36, pal, bev=0.06)
        p.log((0, 0, -w * 0.8), (0, 0, w * 0.8), 0.55, n=8, pal=pal)
        if iron:
            p.log((0, 0, w * 0.75), (0, 0, w * 1.05), 0.28, n=6, pal=[IRON], cap=IRONL, rings=False)


def crate(p, c, s, yaw=0.0, pal=WOOD, h=None):
    """Framed plank crate standing on c, edge length s."""
    h = h or s
    with p.at(T(*c) @ Rz(yaw)):
        p.cb((0, 0, h / 2), (s * 0.9, s * 0.9, h * 0.94), WOODD, b=0.05)
        e, t = s / 2, s * 0.14
        for i in range(4):
            with p.at(Rz(90 * i)):
                boards(p, (-e + t, -e * 0.9, t * 0.6), (e - t, -e * 0.9, t * 0.6), (e - t, -e * 0.9, h - t * 0.6), (-e + t, -e * 0.9, h - t * 0.6), 4, (0, -1, 0), pal, lip=0.09)
                p.beam((-e + t / 2, -e + t / 2, 0), (-e + t / 2, -e + t / 2, h), t, t, WOODL, up=V((0, 1, 0)))
                for z in (t / 2, h - t / 2):
                    p.beam((-e + t, -e + t / 2 - 0.02, z), (e - t, -e + t / 2 - 0.02, z), t, t, WOODL)
                p.beam((-e + t, -e + t * 0.30, t), (e - t, -e + t * 0.30, h - t), t * 0.8, t * 0.6, pal, up=V((0, -1, 0)))
        boards(p, (-e + t, -e + t, h - t * 0.35), (e - t, -e + t, h - t * 0.35), (e - t, e - t, h - t * 0.35), (-e + t, e - t, h - t * 0.35), 4, (0, 0, 1), pal, lip=0.09)


def barrel(p, c, r=1.6, h=4.2, m=None, lid=WOODL, pal=WOOD):
    n = 12
    c = V(c)
    with p.at(T(*c) @ (m if m is not None else Rz(0))):
        prof = [(0.80, 0.0), (0.96, 0.22), (1.0, 0.5), (0.96, 0.78), (0.80, 1.0)]
        tn = [p.pick(pal, 0.10) for _ in range(n)]
        pt = lambda i, q, z: V((math.cos(TAU * i / n) * r * q, math.sin(TAU * i / n) * r * q, z * h))  # noqa: E731
        for (q0, z0), (q1, z1) in zip(prof, prof[1:]):
            for i in range(n):
                p.poly([pt(i, q0, z0), pt(i + 1, q0, z0), pt(i + 1, q1, z1), pt(i, q1, z1)], tn[i], V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0)))
        for z, q in ((0.14, 0.885), (0.36, 0.965), (0.64, 0.965), (0.86, 0.885)):
            loop = [(math.cos(TAU * i / n) * r * q, math.sin(TAU * i / n) * r * q) for i in range(n)]
            p.band(T(0, 0, z * h), loop, 1, th=0.16 * min(1, r / 1.6), h=0.36 * min(1, r / 1.6), col=IRONL if z in (0.36, 0.64) else IRON)
        for i in range(n):
            p.poly([pt(i, 0.80, 1), pt(i + 1, 0.80, 1), pt(i + 1, 0.68, 1), pt(i, 0.68, 1)], mul(tn[i], 1.2), (0, 0, 1))
            p.poly([pt(i, 0.68, 1), pt(i + 1, 0.68, 1), pt(i + 1, 0.68, 0.96), pt(i, 0.68, 0.96)], WOODD[0], -V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0)))
        p.poly([pt(i, 0.69, 0.96) for i in range(n)], mul(lid[0], 1.05), (0, 0, 1))
        p.poly([pt(i, 0.8, 0) for i in range(n)], WOODD[0], (0, 0, -1))


def sack(p, c, r=1.4, h=2.6, yaw=0.0, open_=False):
    n = 9
    col = p.pick(SACK, 0.05)
    with p.at(T(*c) @ Rz(yaw) @ Sc(1.0)):
        prof = [(0.80, 0.0), (1.0, 0.16), (1.04, 0.40), (0.82, 0.66), (0.40, 0.82), (0.30, 0.86), (0.52, 1.0)] if not open_ else [(0.80, 0.0), (1.0, 0.18), (1.04, 0.5), (0.92, 0.80), (1.0, 0.90), (0.88, 0.94)]
        ph = [p.rng.uniform(0.94, 1.06) for _ in range(n)]
        rs = [[V((math.cos(TAU * i / n) * r * q * ph[i], math.sin(TAU * i / n) * r * q * ph[i] * 0.88, z * h)) for i in range(n)] for q, z in prof]
        for a, b in zip(rs, rs[1:]):
            for i in range(n):
                j = (i + 1) % n
                o = (a[i] + a[j]) / 2
                p.poly([a[i], a[j], b[j], b[i]], mul(col, (0.92, 1.0, 1.06)[i % 3]), V((o.x, o.y, 0.15 * (a[0].length - b[0].length))))
        if open_:
            p.poly([q * 0.96 + V((0, 0, -0.05)) for q in rs[-1]], LEATHERD, (0, 0, 1))
            for k in range(9):
                a = TAU * k / 8
                q = 0.55 if k < 8 else 0.0
                p.rock((math.cos(a) * r * q, math.sin(a) * r * q * 0.88, h * 0.86), (0.85, 0.85, 0.75), [RED, REDL, REDD], m=Rz(40 * k), cut=0.2)
        else:
            p.poly(rs[-1], mul(col, 0.7), (0, 0, 1))
            p.band(T(0, 0, h * 0.85), [(q.x * 1.05, q.y * 1.05) for q in rs[-2]], 2, th=0.12, h=0.2)


def limb(p, a, d, ln, r, cols, rng, n=6, segs=4, bend=0.35, tip=True):
    """Crooked branch; returns the points."""
    pts, d = [V(a)], V(d).normalized()
    rad = [r]
    for i in range(segs):
        d = (d + V((rng.uniform(-bend, bend), rng.uniform(-bend, bend), rng.uniform(-0.05, bend * 0.9)))).normalized()
        pts.append(pts[-1] + d * ln / segs)
        rad.append(r * (1 - (i + 1) / segs * (0.85 if not tip else 0.8)) if i < segs - 1 or not tip else 0.0)
    p.tube(pts, rad, [mix(cols[0], cols[1], i / segs) for i in range(segs + 1)], n, tint=0.13)
    return pts, rad


def dead_tree(p, h, r, lean, seed, limbs, bark=("#5B3A26", "#8A6244"), broken=False, twigs=2, spread=1.0):
    rng = random.Random(seed)
    cols = (hx(bark[0]), hx(bark[1]))
    pts, rad, cc = [], [], []
    segs = 6
    for i in range(segs + 1):
        f = i / segs
        pts.append(V((lean[0] * f * f + rng.uniform(-0.45, 0.45) * (i > 0), lean[1] * f * f + rng.uniform(-0.45, 0.45) * (i > 0), h * f)))
        rad.append(r * (1.18 if i == 0 else 1.0 - 0.62 * f))
        cc.append(mix(cols[0], cols[1], 0.25 + 0.6 * f))
    p.tube(pts, rad, cc, 8, caps=(True, True), tint=0.16)
    for i in range(6):                                         # root flare
        a = TAU * i / 6 + rng.uniform(-0.25, 0.25)
        e = V((math.cos(a), math.sin(a), 0))
        ln = rng.uniform(1.9, 2.9) * r / 1.7
        p.tube([e * r * 0.25 + V((0, 0, r * 1.25)), e * r * 1.05 + V((0, 0, r * 0.52)), e * (r * 0.9 + ln) + V((0, 0, 0.05))], [r * 0.50, r * 0.42, 0.0], [cc[1], cc[0], mul(cols[0], 0.9)], 5, tint=0.12)
    for k, (f, az, el, ln) in enumerate(limbs):
        i = min(segs - 1, int(f * segs))
        base = pts[i].lerp(pts[i + 1], f * segs - i)
        rb = r * (1.0 - 0.62 * f)
        a, e = math.radians(az), math.radians(el)
        d = V((math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e)))
        q, rq = limb(p, base, d, ln, rb * 0.62, (cc[3], cols[1]), rng, 6, 4, 0.34)
        for t in range(twigs):
            j = 1 + t
            dd = (q[j + 1] - q[j]).normalized()
            sd = V((-dd.y, dd.x, rng.uniform(0.25, 0.8))) * (1 if t % 2 else -1)
            sd.z = abs(sd.z)
            limb(p, q[j], dd * 0.6 + sd * 0.8, ln * rng.uniform(0.36, 0.52), rq[j] * 0.62, (cols[1], mul(cols[1], 1.1)), rng, 5, 3, 0.35)
    if broken:
        top = pts[-1]
        for i in range(5):
            a = TAU * i / 5
            p.spike(top + V((math.cos(a), math.sin(a), 0)) * rad[-1] * 0.55 + V((0, 0, -0.5)), top + V((math.cos(a) * 0.5, math.sin(a) * 0.5, rng.uniform(0.9, 2.4))), rad[-1] * 0.36, n=4, col=CUT)
    return pts, rad


# ================================================================ ground
@builder("ground-ash-b")
def _(p, g, r):
    tile_base(p, ASHSIDE, 0.5)
    earth(p, 8, 0.6, lambda x, y: ASH[(int(x + 40) // 3 + int(y + 40) // 4) % 4], 0.10, seed=5)
    pebbles(p, 9, (-7, 7, -7, 7), STONE, 6, (0.4, 0.9), 0.5)
    rng = random.Random(8)
    for x, y, a in ((-4.6, 3.2, 20), (3.8, -4.4, 130), (5.0, 4.2, 75)):
        bone(p, (x, y, 0.72), (x + math.cos(math.radians(a)) * 1.3, y + math.sin(math.radians(a)) * 1.3, 0.72), 0.2)
    for x, y in ((-5.2, -4.8), (0.6, -1.2), (5.4, 0.6), (-1.6, 5.2), (-5.6, 0.6), (2.6, -5.8)):
        w = rng.uniform(1.0, 1.7)
        prism(p, [(x + math.cos(TAU * i / 6) * w * rng.uniform(0.8, 1.1), y + math.sin(TAU * i / 6) * w * 0.8 * rng.uniform(0.8, 1.1)) for i in range(6)], 0.4, 0.78, ASH, bev=0.14)


@builder("ground-cracked")
def _(p, g, r):
    tile_base(p, CHAR[2], 0.34)
    rng = random.Random(4)
    n = 10
    s = 16 / n
    c = {(i, j): rng.choice((G_RIM, G_RED, G_ORANGE, G_ORANGE, G_AMBER, G_HOT)) for i in range(n + 1) for j in range(n + 1)}
    for i in range(n):
        for j in range(n):
            q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            g.poly([(-8 + s * a, -8 + s * b, 0.42) for a, b in q], [c[k] for k in q], (0, 0, 1))
    slab_grid(p, 5, 0.66, CHAR, jit=0.62, seed=17, gap=0.24, zj=0.10, merge=(((0, 3), (1, 4)), ((3, 0), (4, 1)), ((2, 2), (3, 2))), bev=0.18)
    pebbles(p, 6, (-6.5, 6.5, -6.5, 6.5), BASALT, 7, (0.5, 1.0), 0.6)


@builder("ground-path")
def _(p, g, r):
    tile_base(p, ASHSIDE, 0.5)
    w = lambda y: 4.7 + 0.35 * math.sin(y * math.pi / 4)  # noqa: E731
    earth(p, 9, 0.6, lambda x, y: PATH[(int(x + 40) // 2 + int(y + 40) // 3) % 4] if abs(x) < w(y) else ASH[int(x + y + 50) % 4], 0.08, seed=9)
    rng = random.Random(6)
    for x, y, q in ((-2.2, -5.6, 1.7), (1.6, -4.6, 1.5), (-1.2, -1.8, 1.6), (2.4, -0.9, 1.7), (-2.5, 1.7, 1.5), (0.9, 2.6, 1.8), (-1.5, 5.4, 1.7), (2.3, 6.0, 1.4)):
        prism(p, [(x + math.cos(TAU * i / 7) * q * rng.uniform(0.82, 1.08), y + math.sin(TAU * i / 7) * q * 0.84 * rng.uniform(0.85, 1.08)) for i in range(7)], 0.4, 0.74, STONE, bev=0.14)
    for i in range(9):
        y = -7.2 + 1.8 * i
        for sg in (-1, 1):
            q = rng.uniform(0.8, 1.35)
            if rng.random() < 0.75:
                p.rock((sg * (w(y) + 0.3), y, 0.45), (q * 1.2, q, q * 0.62), STONE, m=Rz(rng.uniform(0, 360)))


@builder("ground-mound")
def _(p, g, r):
    rng = random.Random(8)
    n = 14
    jit = [rng.uniform(0.92, 1.04) for _ in range(n)]
    rings = []
    for q, z in ((7.6, 0.0), (7.0, 0.42), (5.6, 1.15), (3.8, 1.85), (2.0, 2.15)):
        rings.append([V((math.cos(TAU * i / n) * q * jit[i] * rng.uniform(0.97, 1.03), math.sin(TAU * i / n) * q * 0.97 * jit[i] * rng.uniform(0.97, 1.03), z)) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            o = (a[i] + a[j]) / 2
            for t in ((a[i], a[j], b[j]), (a[i], b[j], b[i])):
                p.poly(t, p.pick(ASH, 0.07), V((o.x, o.y, 6)))
    p.poly(rings[-1], p.pick(ASH, 0.03), (0, 0, 1))
    for x, y, q, z, t in ((-3.4, -3.6, 2.0, 1.25, 10), (3.9, -2.2, 1.8, 1.3, -10), (0.3, 1.0, 1.9, 2.1, 0), (-4.2, 2.4, 1.6, 1.2, 12), (2.6, 4.0, 1.7, 1.25, -5)):
        with p.at(T(x, y, z) @ Rx(-t if y > 0 else t) @ Ry(x * 2.2)):
            prism(p, [(math.cos(TAU * i / 6) * q * rng.uniform(0.85, 1.05), math.sin(TAU * i / 6) * q * 0.8 * rng.uniform(0.85, 1.05)) for i in range(6)], -0.5, 0.18, STONE, bev=0.14)
    bone(p, (1.6, -5.0, 0.95), (3.4, -4.4, 1.0), 0.26)
    bone(p, (-6.0, -0.6, 0.85), (-5.0, 0.8, 0.95), 0.24)
    for x, y in ((-1.0, -4.9), (0.1, -5.1), (1.0, -5.0)):
        p.horn((x, y, 0.6), (-0.1, -0.5, 1), (0, 0.8, 1), 1.5, 0.24, segs=4)
    pebbles(p, 7, (-6, 6, -6, 6), STONE, 5, (0.5, 1.0), 0.7)


# ================================================================ nature
@builder("rock-small")
def _(p, g, r):
    for x, y, z, w, d, h, a in ((-1.3, 0.3, 0, 3.9, 3.6, 3.6, 12), (1.6, -0.2, 0, 3.2, 3.2, 2.4, 40), (0.5, 1.7, 0, 3.0, 2.4, 2.0, 70), (-0.1, -1.8, 0, 2.4, 1.8, 1.3, 15), (-3.0, -1.0, 0, 1.6, 1.4, 0.9, 50), (3.2, 1.4, 0, 1.3, 1.2, 0.8, 0)):
        p.rock((x, y, z), (w, d, h), STONE, m=Rz(a), cut=0.24)
    pebbles(p, 5, (-3.2, 3.2, -2.5, 2.5), STONE, 4, (0.4, 0.8))


@builder("rock-spikes")
def _(p, g, r):
    for x, y, rr, h, lx, ly in ((0, 0.4, 1.7, 11.0, 0.5, 0.2), (-1.9, -0.3, 1.5, 7.8, -1.7, -0.5), (2.0, -0.2, 1.45, 8.6, 1.9, -0.3), (-0.4, -1.9, 1.25, 5.4, -0.5, -1.4), (1.4, -2.0, 1.1, 4.0, 1.0, -1.4), (-2.9, 1.5, 1.2, 5.0, -1.6, 0.9), (0.9, 2.3, 1.3, 6.4, 0.8, 1.4), (3.4, 1.4, 1.05, 4.2, 1.4, 0.8), (-3.3, -1.7, 0.9, 2.8, -0.8, -0.8)):
        p.crystal((x, y, 0), rr, h, (lx, ly), pal=STONED)
    for x, y, w in ((-2.0, -3.0, 1.6), (3.2, -2.4, 1.8), (-3.8, 0.2, 1.4), (2.4, 3.2, 1.5)):
        p.rock((x, y, 0), (w * 1.2, w, w * 0.8), STONED, m=Rz(x * 40))


@builder("tree-dead-a")
def _(p, g, r):
    """Thick S-shaped trunk that forks into bent, blunt limbs."""
    c = [hx("#5B3A26"), hx("#74492F"), hx("#8A5C3C"), hx("#A0714C")]

    def branch(pts, r0, r1, k0=1, n=7):
        m = len(pts) - 1
        rad = [r0 + (r1 - r0) * (i / m) ** 0.8 for i in range(m + 1)]
        p.tube(pts, rad, [mix(c[k0], c[3], i / m) for i in range(m + 1)], n, caps=(True, True), tint=0.12)
    p.tube([(0, 0, 0), (0.15, 0, 2.2), (-0.35, 0.1, 4.6), (0.1, 0.1, 7.2), (0.5, 0.1, 9.0)], [2.25, 1.7, 1.45, 1.4, 1.35], [c[0], c[0], c[1], c[1], c[2]], 9, caps=(True, True), tint=0.14)
    branch([(-0.1, 0, 7.4), (-1.7, -0.3, 9.6), (-2.3, -0.5, 12.0), (-1.9, -0.4, 14.4), (-2.7, -0.6, 17.0), (-2.4, -0.6, 19.2)], 1.2, 0.34)
    branch([(-2.2, -0.5, 12.2), (-3.9, -1.2, 13.5), (-5.6, -1.6, 14.0), (-6.5, -1.7, 15.8)], 0.72, 0.28, 2, 6)
    branch([(-2.0, -0.4, 14.6), (-0.6, 0.2, 16.2), (-0.3, 0.4, 18.2)], 0.58, 0.26, 2, 6)
    branch([(0.4, 0, 8.4), (2.3, 0.4, 10.0), (4.1, 0.5, 11.6), (4.4, 0.4, 14.0), (3.7, 0.2, 16.2), (4.4, 0.3, 18.2)], 1.15, 0.32)
    branch([(4.1, 0.5, 11.7), (5.8, 1.1, 12.2), (7.0, 1.5, 13.6), (7.2, 1.6, 15.2)], 0.66, 0.27, 2, 6)
    branch([(4.3, 0.4, 14.2), (5.5, -0.6, 15.5), (5.7, -1.0, 17.0)], 0.5, 0.25, 2, 6)
    branch([(-0.4, 0, 5.0), (-2.6, -0.5, 6.0), (-4.6, -0.9, 6.7), (-5.7, -1.0, 8.4), (-6.8, -1.1, 9.2)], 0.82, 0.28, 1, 6)
    branch([(0.3, 0.6, 8.0), (0.6, 2.2, 10.0), (0.2, 3.4, 11.6), (0.7, 4.0, 14.0)], 0.85, 0.28, 1, 6)
    branch([(0.2, -0.8, 7.4), (0.9, -2.4, 9.0), (1.1, -3.6, 9.8), (0.6, -4.1, 11.6)], 0.68, 0.26, 1, 6)
    for i in range(7):                                         # broad roots
        a = TAU * i / 7 + 0.2 * (i % 3)
        e, ln = V((math.cos(a), math.sin(a), 0)), 3.9 + 0.5 * (i % 3)
        p.tube([e * 0.7 + V((0, 0, 2.3)), e * 1.9 + V((0, 0, 1.0)), e * 3.0 + V((0, 0, 0.35)), e * ln + V((0, 0, 0.02))], [0.85, 0.85, 0.55, 0.12], [c[1], c[1], c[0], c[0]], 6, caps=(True, True), tint=0.12)


@builder("tree-dead-b")
def _(p, g, r):
    dead_tree(p, 12.5, 1.8, (4.2, 0.4), 11, [(0.40, 180, 30, 6.6), (0.52, 60, 24, 4.6), (0.64, 300, 30, 4.8), (0.74, 10, 26, 5.2), (0.84, 150, 52, 5.0)], bark=("#4E382C", "#7C6350"), broken=True, twigs=2)


@builder("tree-burnt")
def _(p, g, r):
    rng = random.Random(3)
    n = 8
    prof = [(2.3, 0.0), (1.75, 2.0), (1.6, 5.0), (1.45, 8.4), (1.3, 11.4)]
    off = [V((0, 0, 0)), V((0.1, 0, 0)), V((0.35, 0.1, 0)), V((0.3, -0.1, 0)), V((0.55, 0, 0))]
    pt = lambda i, k: off[k] + V((math.cos(TAU * i / n) * prof[k][0], math.sin(TAU * i / n) * prof[k][0], prof[k][1]))  # noqa: E731
    tn = [p.pick(CHAR, 0.14) for _ in range(n)]
    for k in range(4):
        for i in range(n):
            a, b, c, d = pt(i, k), pt(i + 1, k), pt(i + 1, k + 1), pt(i, k + 1)
            o = V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0))
            p.poly([a, b, c, d], mul(tn[i], (1.0, 1.15, 0.95, 1.1)[(i + k) % 4]), o)
            if (i * 3 + k * 5) % 4 < 2:                       # ember crack: dark red rim, orange lens, hot core
                m, u = (a + b + c + d) / 4 + V((0, 0, rng.uniform(-0.5, 0.5))), ((c + d) - (a + b)).normalized()
                v = (b - a).normalized()
                ln = rng.uniform(1.4, 2.4)
                g.slit(m + o * 0.01, u, v, o, ln, 0.52, G_RIM)
                g.slit(m + o * 0.03, u, v, o, ln * 0.78, 0.32, G_ORANGE)
                g.slit(m + o * 0.05, u, v, o, ln * 0.45, 0.15, G_HOT)
    for i in range(n):
        a = pt(i, 4)
        p.spike(a * 0.8 + off[4] * 0.2 + V((0, 0, 1.6)), a + V((rng.uniform(-0.3, 0.3), 0, rng.uniform(1.2, 3.6))), 0.5, n=4, col=CHAR[3] if i % 3 else mul(CUT, 0.55))
    p.poly([pt(i, 4) for i in range(n)], CHAR[2], (0, 0, 1))
    for i in range(6):
        a = TAU * i / 6 + 0.2
        e = V((math.cos(a), math.sin(a), 0))
        p.tube([e * 0.8 + V((0, 0, 2.0)), e * 2.1 + V((0, 0, 0.8)), e * 4.3 + V((0, 0, 0.05))], [0.8, 0.65, 0.0], [CHAR[0], CHAR[1], CHAR[3]], 5)
    for az, z, ln in ((200, 7.4, 4.6), (30, 9.0, 3.8), (110, 6.0, 3.2), (300, 10.0, 3.0)):
        a = math.radians(az)
        q, _r = limb(p, (0.3, 0, z), (math.cos(a), math.sin(a), 0.45), ln, 0.62, (CHAR[0], CHAR[3]), rng, 6, 3, 0.25)
        limb(p, q[2], (math.cos(a + 0.9), math.sin(a + 0.9), 0.6), ln * 0.4, 0.26, (CHAR[1], CHAR[3]), rng, 5, 2, 0.2)
    for x, y, w in ((3.2, -2.6, 0.9), (-2.8, -3.0, 1.1), (-3.6, 2.2, 0.8)):
        p.cb((x, y, 0.35), (w * 1.5, w, w * 0.7), CHAR, m=Rz(x * 50), b=0.12)


@builder("stump-axe")
def _(p, g, r):
    n = 10
    rng = random.Random(2)
    ph = [rng.uniform(0.93, 1.06) for _ in range(n)]
    rg = lambda q, z: [V((math.cos(TAU * i / n) * q * ph[i], math.sin(TAU * i / n) * q * ph[i], z)) for i in range(n)]  # noqa: E731
    a, b = rg(2.45, 0), rg(2.05, 2.5)
    for i in range(n):
        j = (i + 1) % n
        p.poly([a[i], a[j], b[j], b[i]], p.pick(WOOD, 0.14), (a[i] + a[j]) / 2)
    for (q0, z0, q1, z1, c) in ((2.05, 2.5, 1.75, 2.62, WOODL[0]), (1.75, 2.62, 1.3, 2.62, CUT), (1.3, 2.62, 1.1, 2.61, mul(CUT, 0.78)), (1.1, 2.61, 0.65, 2.62, mul(CUT, 1.05)), (0.65, 2.62, 0.45, 2.61, mul(CUT, 0.78))):
        x, y = rg(q0, z0), rg(q1, z1)
        for i in range(n):
            j = (i + 1) % n
            p.poly([x[i], x[j], y[j], y[i]], c, (0, 0, 1))
    p.poly(rg(0.45, 2.62), mul(CUT, 1.05), (0, 0, 1))
    for i in range(6):
        t = TAU * i / 6 + 0.25
        e = V((math.cos(t), math.sin(t), 0))
        p.tube([e * 1.5 + V((0, 0, 1.5)), e * 2.4 + V((0, 0, 0.6)), e * 3.4 + V((0, 0, 0.03))], [0.75, 0.55, 0.0], [WOOD[0], WOOD[2], WOOD[1]], 5, tint=0.12)
    axe(p, T(1.45, 0.1, 5.95) @ Ry(-130), 4.3, k=1.15)
    for x, y, t in ((2.6, -2.0, 30), (-2.4, -2.6, 100), (0.7, -3.0, 10)):
        p.cb((x, y, 0.12), (1.0, 0.45, 0.22), [CUT, WOODL[0]], m=Rz(t), b=0.05)


@builder("log-fallen")
def _(p, g, r):
    rng = random.Random(5)
    c = [hx("#5B3A26"), hx("#7A5238"), hx("#82583C"), hx("#7A5238")]
    p.tube([(-6.6, 0.2, 1.75), (-3.0, -0.2, 1.7), (1.5, 0.2, 1.62), (6.4, -0.1, 1.5)], [1.75, 1.6, 1.5, 1.35], c, 9, tint=0.15)
    for i in range(5):
        a = TAU * i / 5
        p.spike((6.2, math.cos(a) * 0.8 - 0.1, 1.5 + math.sin(a) * 0.8), (6.4 + rng.uniform(1.0, 2.0), math.cos(a) * 0.6, 1.5 + math.sin(a) * 0.55), 0.55, n=4, col=CUT)
    for i in range(8):                                         # torn roots
        a = TAU * i / 8 + 0.2
        e = V((0, math.cos(a), math.sin(a)))
        z = lambda v: V((v.x, v.y, max(0.08, v.z)))  # noqa: E731
        o = V((-6.3, 0.2, 1.75))
        p.tube([z(o + e * 0.8), z(o + e * 2.1 + V((-0.8, 0, 0))), z(o + e * rng.uniform(2.9, 3.8) + V((-1.9, 0, 0.5)))], [0.7, 0.45, 0.0], [c[0], c[1], c[2]], 5)
    for x, az, ln in ((-1.6, 70, 5.2), (1.8, 118, 4.8), (3.6, 50, 3.4), (0.2, -52, 2.4)):
        a = math.radians(az)
        q, rq = limb(p, (x, 0, 2.0), (0.35, -math.cos(a), abs(math.sin(a))), ln, 0.72, (c[1], c[2]), rng, 6, 3, 0.25)
        limb(p, q[1], (0.9, 0.3, 0.7), ln * 0.45, 0.3, (c[1], c[2]), rng, 5, 2, 0.3)
    pebbles(p, 4, (-5, 5, -2.6, -1.8), STONE, 3, (0.5, 0.9))


# ================================================================ palisade and stone fence
@builder("palisade-tall")
def _(p, g, r):
    stakes(p, -8, 8, [21.4, 23.2, 20.2, 22.6, 21.0, 23.0, 20.8], seed=14, tip=4.2, ropes=(6.4, 14.4), y=0.55)
    stakes(p, -8, 8, [12.6, 14.2, 11.8, 13.6, 12.4, 14.0], seed=15, tip=3.2, ropes=(4.4,), y=-1.35, r=1.12, rail=False)
    pebbles(p, 4, (-7, 7, -2.6, -2.3), STONE, 3, (0.7, 1.2))


@builder("palisade-corner")
def _(p, g, r):
    stakes(p, -8, -1.15, [16.4, 15.2, 16.8], seed=24, tip=3.6)
    with p.at(Rz(90)):
        stakes(p, 1.15, 8, [16.2, 15.0, 16.6], seed=25, tip=3.6)
    p.stake(0.1, -0.1, 0, 18.4, 1.75, tip=4.2)
    for z in (5.2, 6.4, 11.2):
        p.rope_round((0.1, -0.1, z), (0, 0, 1), 1.78, 3, th=0.28, h=0.42)
    p.horn((0.9, -0.9, 12.2), (0.7, -0.7, 0.15), (0.05, -0.05, 1), 4.0, 0.62, segs=5, collar=True)
    for x, y, h, w in ((1.7, -1.9, 2.1, 2.2), (-0.8, -2.2, 1.3, 1.6), (2.1, 0.8, 1.3, 1.5)):
        p.cb((x * 0.9, y * 0.9, h / 2), (w, w * 0.8, h), STONE, m=Rz(x * 25), b=0.3, jit=0.1, taper=0.82)


@builder("palisade-end")
def _(p, g, r):
    stakes(p, -8, 1.1, [16.8, 15.4, 16.6, 15.2], seed=34, tip=3.6)
    p.beam((2.3, 0, 0), (2.3, 0, 14.4), 2.1, 2.1, WOOD, up=V((0, 1, 0)), bev=0.34, end=CUT)
    for z in (5.0, 10.6):
        p.rope_box((2.3, 0, z), (0, 0, 1), 2.1, 2.1, 3, up=V((0, 1, 0)), th=0.28, h=0.42)
    p.beam((3.8, 0.4, 0), (2.4, 0.4, 7.6), 1.0, 1.0, WOODL, up=V((0, 1, 0)), end=CUT)
    skull(p, T(2.3, -0.2, 15.6), 0.95, horns=0)
    for x, y, h, w in ((2.2, -1.7, 1.9, 2.0), (3.5, -0.9, 1.3, 1.4), (0.6, -1.7, 1.1, 1.4)):
        p.cb((x, y, h / 2), (w, w * 0.8, h), STONE, m=Rz(x * 15), b=0.3, jit=0.1, taper=0.82)


@builder("palisade-broken")
def _(p, g, r):
    stakes(p, -8, -1.4, [16.4, 15.2, 16.9], seed=44, tip=3.6)
    rng = random.Random(4)
    for x, h in ((4.55, 3.9), (6.0, 2.6), (7.2, 4.4)):           # snapped stubs
        q = 1.0 if x < 7 else 0.8
        p.log((x, 0, 0), (x + 0.1, 0.05, h - 1.1), q * 1.05, n=8, pal=WOOD, cap=mul(CUT, 0.8), rings=False)
        for i in range(6):
            a = TAU * i / 6
            p.spike((x + math.cos(a) * q * 0.66, math.sin(a) * q * 0.66, h - 1.3), (x + math.cos(a) * q * 0.6, math.sin(a) * q * 0.6, h - 0.6 + rng.uniform(-0.2, 1.3)), 0.42 * q, n=4, col=CUT if i % 2 else WOODL[0])
        p.rope_round((x, 0, 1.2), (0, 0, 1), q * 1.08, 2, th=0.22, h=0.38)
    pole(p, (4.4, 0.8, 1.0), (1.5, 5.4, 4.6), 0.9, 2.6)           # fallen inwards
    pole(p, (6.6, 1.2, 0.95), (3.2, 5.0, 0.95), 0.9, 2.4, pal=WOODD)
    pole(p, (6.4, -1.3, 0.9), (0.6, -3.7, 0.9), 0.85, 2.6)
    p.beam((-1.2, 1.7, 10.4), (1.5, 1.9, 8.2), 0.8, 0.8, WOODD, end=CUT)
    p.rope_round((0.1, 1.78, 9.3), (0.8, 0.05, -0.6), 0.5, 3)
    for x, y, a in ((-3.0, -1.25, 5), (-5.4, -1.2, -8), (6.2, -0.9, 10)):
        arrow(p, (x, y, 6.0 + a * 0.2 if x < 0 else 1.5), (0.1 * (a > 0), -1, 0.35), 2.2)
    pebbles(p, 7, (-1, 4, -3, 3), STONE, 5, (0.6, 1.2))
    for x, y, t in ((1.6, -1.2, 40), (2.8, 1.6, 110), (0.4, 2.8, 10)):
        p.cb((x, y, 0.16), (1.6, 0.6, 0.3), WOODL, m=Rz(t), b=0.08)


@builder("spike-row")
def _(p, g, r):
    p.log((-7.98, 1.0, 0.8), (7.98, 1.0, 0.8), 0.8, n=8, pal=WOODD)
    rng = random.Random(6)
    for i in range(9):
        x = -7.1 + i * 1.775
        s_ = rng.uniform(-0.3, 0.3)
        pole(p, (x, 2.2, 0.0), (x + s_, -2.8 - rng.uniform(0, 0.4), 4.5 + rng.uniform(-0.6, 0.7)), 0.56, 2.0)
        p.rope_round((x + s_ * 0.3, 0.62, 1.42), (0, -1, 0.95), 0.6, 2, th=0.18, h=0.32)
    pebbles(p, 6, (-7, 7, 1.7, 2.6), STONE, 5, (0.7, 1.2))
    for x in (-5.2, -0.2, 5.0):
        p.log((x, 2.2, 0.1), (x + 0.1, 1.7, 2.4), 0.36, n=6, pal=WOODL)


@builder("cheval")
def _(p, g, r):
    p.log((-5.0, 0, 2.75), (5.0, 0, 2.75), 0.72, n=8, pal=WOOD)
    for i in range(6):
        x = -4.0 + i * 1.6
        for sg in (-1, 1):
            k = 0.35 * sg
            pole(p, (x + k, sg * 2.45, 0.02), (x + k, -sg * 2.9, 5.75), 0.44, 1.8, pal=WOOD if sg > 0 else WOODL)
        p.rope_round((x, 0, 2.75), (1, 0, 0), 0.92, 3, th=0.2, h=0.34)
    skull(p, T(-5.2, 0, 2.7) @ Rz(-90), 0.55)


@builder("stonework-low")
def _(p, g, r):
    rng = random.Random(5)
    p.cb((0, 0, 1.4), (15.2, 2.6, 2.6), [MORTAR], b=0.02)
    masonry(p, -8, 8, 0, 2.3, -2.0, 2.0, 1, (3.2, 4.6), STONE, seed=3, jit=0.18, b=0.42, proud=0.25)
    for x, w, h, a in ((-6.4, 3.0, 1.5, 0), (-3.4, 2.8, 1.9, 3), (-0.7, 2.6, 2.6, -4), (2.0, 2.9, 1.9, 4), (5.0, 3.1, 1.4, -2), (7.05, 1.8, 1.5, 0)):
        p.cb((x, rng.uniform(-0.1, 0.1), 2.25 + h / 2), (w, 3.3, h), STONE, m=Rz(a), b=0.42, jit=0.18, taper=0.88)
    p.cb((-0.6, 0.0, 4.75), (1.0, 1.2, 0.5), STONE, b=0.2)
    pebbles(p, 6, (-7, 7, -2.5, -2.1), STONE, 8, (0.8, 1.4))


@builder("stonework-high")
def _(p, g, r):
    p.cb((0, 0, 7.0), (15.2, 3.0, 13.8), [MORTAR], b=0.02)
    masonry(p, -8, 8, 0, 15.0, -2.2, 2.2, [3.4, 3.0, 3.0, 2.8, 2.8], (3.0, 5.6), STONE, seed=33, jit=0.10, b=0.32)
    for x, w, h in ((-6.4, 3.0, 2.2), (6.2, 3.4, 2.3), (-3.6, 2.2, 1.2)):
        p.cb((x, 0, 14.9 + h / 2), (w, 4.4, h), STONE, b=0.36, jit=0.1, taper=0.92)
    pebbles(p, 4, (-7, 7, -2.6, -2.2), STONE, 14, (0.9, 1.5))


# ================================================================ fortress
FR = (3.9, 3.2, 3.0, 2.9, 3.0)


def fort_face(p, x0, x1, y, seed, z1=16.0, plinth=True, wide=(3.6, 5.6), pal=STONED, hole=None):
    """Front face of a basalt wall at local y (faces -Y): dark blocks, plinth of larger battered blocks."""
    masonry(p, x0, x1, 0.0, z1, y, y + 1.5, list(FR), wide, pal, seed=seed, jit=0.08, b=0.30, half=True, hole=hole, proud=0.30)
    if plinth:
        rng = random.Random(seed + 7)
        x = x0
        while x < x1 - 0.1:
            w = rng.uniform(3.4, 4.8)
            w = x1 - x if x1 - x - w < 2.0 else w
            h = rng.uniform(3.2, 5.6)
            if not (hole and hole(x, x + w, 0, h)):
                p.cb((x + w / 2, y - 0.1, h / 2), (w - 0.08, 2.1, h), pal, b=0.38, jit=0.08, taper=(0.96, 0.62), skip=("+y",))
            x += w


def fort_deck(p, x0, x1, y0, y1, seed=3):
    rng = random.Random(seed)
    y = y0
    while y < y1 - 0.1:
        d = min(3.2, y1 - y) if y1 - y > 4.4 else y1 - y
        x = x0
        while x < x1 - 0.1:
            w = rng.uniform(2.6, 4.4)
            w = x1 - x if x1 - x - w < 1.8 else w
            prism(p, [(x + 0.05, y + 0.05), (x + w - 0.05, y + 0.05), (x + w - 0.05, y + d - 0.05), (x + 0.05, y + d - 0.05)], 15.4, 16.0, STONED, bev=0.10)
            x += w
        y += d


def parapet(p, x0, x1, merlons, seed=5, y0=-6.0, y1=-4.6, tusk=True):
    """Crenellated parapet in front with timber-capped merlons and tusks; local frame faces -Y."""
    masonry(p, x0, x1, 16.0, 19.2, y0, y1, 1, (3.0, 4.4), STONED, seed=seed, jit=0.07, b=0.28)
    for x in merlons:
        p.cb((x, (y0 + y1) / 2, 20.3), (3.7, y1 - y0 + 0.25, 2.3), STONED, b=0.32, jit=0.07)
        p.beam((x - 2.2, (y0 + y1) / 2, 21.7), (x + 2.2, (y0 + y1) / 2, 21.7), y1 - y0 + 0.5, 0.62, WOOD, end=CUT)
        if tusk:
            p.horn((x, y0 - 0.1, 21.0), (0, -1, 0.35), (0, 0.05, 1), 4.3, 0.62, segs=5, collar=True)


@builder("rampart-straight")
def _(p, g, r):
    p.cb((0, 1.0, 7.8), (15.6, 12.4, 15.4), [MORTAR], b=0.02)
    fort_face(p, -8, 8, -6.1, 41)
    with p.at(Rz(180)):
        fort_face(p, -8, 8, -8.0, 43, plinth=False)
    fort_deck(p, -8, 8, -4.6, 8.0, 4)
    p.beam((-7.98, -6.3, 14.6), (7.98, -6.3, 14.6), 1.0, 1.2, WOOD, end=CUT)
    for x in (-6.2, -2.1, 2.1, 6.2):
        p.beam((x, -5.6, 14.6), (x, -7.5, 14.6), 0.9, 0.9, WOODL, end=CUT)
    parapet(p, -8, 8, (-5.4, 5.4), 46)
    p.spike((0, -5.3, 18.9), (0, -5.5, 22.4), 0.6)
    pebbles(p, 5, (-7, 7, -7.8, -7.2), STONED, 6, (0.8, 1.5))


@builder("rampart-broken")
def _(p, g, r):
    rng = random.Random(9)
    for sg, x0, x1, xi in ((-1, -8.0, -3.2, -3.2), (1, 3.4, 8.0, 3.4)):
        cx, w = (x0 + x1) / 2, x1 - x0
        p.cb((cx, 1.0, 7.6), (w - 0.6, 12.4, 15.0), [MORTAR], b=0.02)
        fort_face(p, x0, x1, -6.1, 50 + sg, wide=(2.6, 4.2))
        with p.at(Rz(180)):
            fort_face(p, -x1, -x0, -8.0, 52 + sg, plinth=False, wide=(2.6, 4.2))
        with p.at(T(xi, 1.0, 0) @ Rz(90 if sg < 0 else -90)):          # torn inner face, blocks stick out by different amounts
            z = 0.0
            for k in range(6):
                h = 16.0 / 6
                x = -6.8
                while x < 6.6:
                    d = rng.uniform(2.2, 3.6)
                    q = rng.uniform(-0.35, 0.65) - 0.10 * k
                    p.cb((x + d / 2, 0.7 - q, z + h / 2), (d - 0.05, 2.0, h - 0.06), STONED, b=0.3, jit=0.14, skip=("+y",))
                    x += d
                z += h
        fort_deck(p, x0, x1, -4.6, 8.0, 6 + sg)
    masonry(p, -8, -4.4, 16, 19.2, -6, -4.6, 1, (1.7, 2.2), STONED, seed=4, jit=0.12)
    masonry(p, 4.6, 8, 16, 19.2, -6, -4.6, 1, (1.7, 2.2), STONED, seed=5, jit=0.12)
    p.cb((-6.6, -5.3, 20.2), (2.7, 1.6, 2.0), STONED, m=Ry(6), b=0.32, jit=0.14)
    p.horn((-6.8, -6.0, 20.6), (0, -1, 0.35), (0, 0.05, 1), 4.0, 0.62, segs=5, collar=True)
    p.beam((-7.98, -6.3, 14.6), (-2.0, -6.4, 13.9), 1.0, 1.2, WOOD, end=CUT)
    p.beam((7.98, -6.3, 14.6), (4.2, -6.3, 14.6), 1.0, 1.2, WOOD, end=CUT)
    p.beam((2.4, -6.9, 0.8), (4.8, -7.5, 11.0), 1.0, 1.0, CHAR, end=mul(CUT, 0.6))
    p.beam((-2.6, 5.0, 1.0), (1.8, 7.0, 7.4), 0.9, 0.9, WOODD, end=CUT)
    for i in range(24):                                              # rubble, flat enough to cross
        y = rng.uniform(-9.6, 10.4)
        x = rng.uniform(-2.7, 2.9) * (1.0 if -6 < y < 8 else 1.5)
        s = rng.uniform(1.3, 2.7)
        p.cb((x, y, s * 0.28), (s * 1.2, s, s * 0.72), STONED, m=Rz(rng.uniform(0, 90)) @ Rx(rng.uniform(-10, 10)), b=0.25, jit=0.12)


def fort_tower(p, cx, faces, seed, banners=(), inner=()):
    """Tower on one cell at x = cx: four stone faces (0 front, 1 right, 2 back, 3 left), timber posts, crown with tusks.
    faces = which sides get visible stone; banners = sides with a hanging banner; inner = sides whose plinth is left out."""
    P_, z0 = LAY.TOWER_POST, 16.0
    with p.at(T(cx, 0, 0)):
        p.cb((0, 0, 7.8), (15.2, 15.2, 15.4), [MORTAR], b=0.02)
        for f in faces:
            with p.at(Rz(90 * f)):
                fort_face(p, -8, 8, -8.0, seed + f, plinth=f not in inner)
                p.beam((-8.4, -8.35, 14.4), (8.4, -8.35, 14.4), 1.0, 1.3, WOOD, end=CUT)
        rng = random.Random(seed)
        for sx in (-1, 1):                                      # corner boulders where two plinth faces meet
            for sy in (-1, 1):
                fa, fb = (0 if sy < 0 else 2), (1 if sx > 0 else 3)
                if fa in faces and fb in faces and fa not in inner and fb not in inner:
                    p.cb((sx * 7.8, sy * 7.8, 3.2), (3.2, 3.2, 6.4), STONED, m=Rz(rng.uniform(-5, 5)), b=0.5, jit=0.12, taper=0.80)
        fort_deck(p, -8, 8, -8, 8, seed)
        for sx in (-1, 1):
            for sy in (-1, 1):
                p.beam((sx * P_, sy * P_, z0), (sx * P_, sy * P_, 27.8), 1.8, 1.8, WOOD, up=V((0, 1, 0)), bev=0.28)
                p.rope_box((sx * P_, sy * P_, 22.4), (0, 0, 1), 1.8, 1.8, 3, up=V((0, 1, 0)), th=0.26, h=0.4)
        for f in range(4):
            with p.at(Rz(90 * f)):
                for sg in (-1, 1):
                    p.beam((sg * (P_ - 0.6), -P_, 24.0), (sg * (P_ - 3.6), -P_, 27.4), 0.85, 0.85, WOODD)
                p.beam((-9.7, -8.2, 28.0 + 0.45 * (f % 2)), (9.7, -8.2, 28.0 + 0.45 * (f % 2)), 1.3, 1.3, WOOD, end=CUT)
                boards(p, (-8.3, -8.4, 28.8), (8.3, -8.4, 28.8), (8.3, -8.4, 31.0), (-8.3, -8.4, 31.0), 8, (0, -1, 0), WOOD, lip=0.2)
                p.poly([(-8.2, -7.9, 28.8), (8.2, -7.9, 28.8), (8.2, -7.9, 31.0), (-8.2, -7.9, 31.0)], WOODD[0], (0, 1, 0))
                p.beam((-9.0, -8.2, 31.1), (9.0, -8.2, 31.1), 0.9, 0.7, WOODL, end=CUT)
                for x in (-5.6, 0.0, 5.6):
                    p.cb((x, -8.2, 32.2), (3.0, 1.0, 1.9), WOOD, b=0.2)
                p.spike((-2.8, -8.2, 31.2), (-2.8, -8.5, 34.4), 0.5)
                p.spike((2.8, -8.2, 31.2), (2.8, -8.5, 34.4), 0.5)
                p.horn((-8.4, -8.4, 31.2), (-0.75, -0.75, 0.35), (0.08, 0.08, 1), 5.6, 0.9, segs=6, collar=True)
        p.cb((0, 0, 28.6), (16.6, 16.6, 0.8), WOODD, b=0.05)
        for f in banners:
            with p.at(Rz(90 * f)):
                p.beam((-3.6, -8.85, 14.0), (3.6, -8.85, 14.0), 0.8, 0.8, WOODL, end=CUT)
                banner(p, T(0, -9.05, 13.8), 5.6, 11.4, seed=seed + f)


@builder("rampart-tower")
def _(p, g, r):
    fort_tower(p, 0.0, (0, 1, 2, 3), 60, banners=(0, 1), inner=(2, 3))
    masonry(p, -8, 8, 16, 19.2, -8, -6.5, 1, (3.0, 4.2), STONED, seed=61, jit=0.07, b=0.28)
    with p.at(Rz(90)):
        masonry(p, -6.5, 8, 16, 19.2, -8, -6.5, 1, (3.0, 4.2), STONED, seed=62, jit=0.07, b=0.28)
    p.beam((0, 0, 28.8), (0, 0, 34.2), 1.2, 1.2, WOODL, up=V((0, 1, 0)))
    p.rope_box((0, 0, 32.6), (0, 0, 1), 1.2, 1.2, 3, up=V((0, 1, 0)))
    p.spike((0, 0, 34.0), (0, 0, 37.6), 0.62)


@builder("rampart-gatehouse")
def _(p, g, r):
    h, clear = LAY.FORT["half"], 14.0
    for sg in (-1, 1):
        fort_tower(p, sg * 16.0, (0, 2), 70 + sg, inner=(2,))
        with p.at(T(sg * 16, 0, 0) @ Rz(90 * sg)):                   # outer flank above the neighbouring wall
            fort_face(p, -8, 8, -8.0, 76 + sg, plinth=False)
        # passage pier
        x0 = 6.0 if sg > 0 else -8.0
        for y, f in ((-8.4, 0), (8.0, 180)):
            with p.at(Rz(f)):
                xa = x0 if f == 0 else -x0 - 2.0
                masonry(p, xa, xa + 2.0, 0, 15.8, -abs(y), -abs(y) + 1.6, 5, (2.0, 2.2), STONED, seed=int(80 + y), jit=0.05, b=0.3, half=True)
        with p.at(T(sg * 8.0, 0, 0) @ Rz(-90 * sg)):                 # inner side of the passage
            masonry(p, -7.6, 7.6, 0, 13.8, -2.0, -0.4, 5, (3.0, 4.6), STONED, seed=90 + sg, jit=0.06, b=0.28, half=True)
        # banners and fire bowls on the gate towers
        with p.at(T(sg * 16.4, -8.85, 0)):
            p.beam((-3.8, 0, 15.0), (3.8, 0, 15.0), 0.85, 0.85, WOODL, end=CUT)
            banner(p, T(0, -0.2, 14.8), 6.0, 12.4, seed=80 + sg)
        p.cb((sg * 9.3, -9.6, 1.2), (3.0, 2.8, 2.4), STONED, b=0.35, jit=0.08, taper=0.85)
        bowl(p, g, (sg * 9.3, -9.6, 2.3), 1.5, 1.4, 4.6, 5 + sg)
        # giant horns over the gate
        p.horn((sg * 6.6, -8.8, 17.4), (sg * 1.0, -0.35, 0.12), (sg * -0.42, 0.0, 1), 19.0, 2.1, segs=9, n=8, collar=True)
        p.horn((sg * 4.6, -8.6, 21.4), (sg * 0.7, -0.3, 0.6), (sg * -0.1, 0, 1), 7.4, 0.95, segs=6, collar=True)
    # arch ring of dark blocks (front and back)
    n = 7
    for y, s_ in ((-8.3, -1), (8.0, 1)):
        for i in range(n):
            a = math.pi * (i + 0.5) / n
            c = (math.cos(a) * 7.0, 11.6 + math.sin(a) * 4.0)
            p.cb((c[0], y, max(c[1], 12.0)), (3.0, 1.9, 2.5), STONED if i % 2 else BASALT, m=Ry(90 - math.degrees(a)) if s_ < 0 else Ry(90 - math.degrees(a)), b=0.32, jit=0.06)
    p.cb((0, 0, 15.1), (12.4, 15.6, 1.7), WOODD, b=0.05)
    for y in (-5.4, -1.8, 1.8, 5.4):
        p.beam((-6.2, y, 14.2), (6.2, y, 14.2), 0.9, 0.9, WOOD)
    fort_deck(p, -8, 8, -6.4, 8, 77)
    masonry(p, -8, 8, 16, 19.4, -8.2, -6.5, 1, (3.6, 4.6), STONED, seed=78, jit=0.07, b=0.3)
    for sg in (-1, 1):
        masonry(p, min(sg * 8, sg * 24), max(sg * 8, sg * 24), 16, 19.4, -8.1, -6.5, 1, (3.0, 4.6), STONED, seed=79 + sg, jit=0.07, b=0.3)
    # crest: stepped blocks with a big skull
    for x, w, z in ((-5.2, 3.4, 21.2), (5.2, 3.4, 21.2), (-2.0, 3.8, 23.4), (2.0, 3.8, 23.4)):
        p.cb((x, -7.4, (19.2 + z) / 2), (w, 2.0, z - 19.2), STONED, b=0.36, jit=0.08)
    p.beam((-7.6, -7.6, 19.6), (7.6, -7.6, 19.6), 2.4, 0.9, WOOD, end=CUT)
    p.spike((0, -7.4, 23.2), (0, -7.6, 28.4), 0.9)
    skull(p, T(0, -9.7, 20.4), 2.5, jaw=False, tusk=1.4)
    # raised portcullis
    for x in (-4.6, -3.1, -1.55, 0.0, 1.55, 3.1, 4.6):
        p.beam((x, -6.6, 13.7), (x, -6.6, 15.6), 0.45, 0.45, [IROND], up=V((0, 1, 0)))
        p.spike((x, -6.6, 13.8), (x, -6.6, 12.5), 0.4, n=4, col=IRONL)
    p.beam((-5.8, -6.6, 14.3), (5.8, -6.6, 14.3), 0.5, 0.6, [IROND])


@builder("rampart-stairs")
def _(p, g, r):
    st = LAY.STAIR
    n = st["steps"]
    d, h = 32.0 / n, 16.0 / n
    rng = random.Random(3)
    for i in range(n):
        y, z = -16 + d * i, h * (i + 1)
        xs = [-6.6, rng.uniform(-3.2, -1.2), rng.uniform(1.6, 3.4), 6.6]
        for a, b in zip(xs, xs[1:]):
            t = z - rng.uniform(0.0, 0.06)
            p.cb(((a + b) / 2, y + d / 2 + 0.15, t - h * 0.55), (b - a - 0.06, d + 0.3, h * 1.1), STONE, b=0.16, jit=0.03, skip=("-z", "+y"))
    for sg in (-1, 1):
        for i in range(6):
            y0, y1 = -16 + 32 / 6 * i, -16 + 32 / 6 * (i + 1)
            top = 16 * (i + 1) / 6 + 1.0
            z = 0.0
            k = 0
            while z < top - 0.05:
                hh = min(top - z, 3.4 if k % 2 else 4.0) if top - z > 4.6 else top - z
                p.cb((sg * 7.35, (y0 + y1) / 2, z + hh / 2), (1.7, y1 - y0 - 0.05, hh - 0.05), STONED, b=0.28, jit=0.06, skip=("+x" if sg < 0 else "-x",) if z + hh < top - 1.5 else ())
                z += hh
                k += 1
        p.horn((sg * 7.4, -15.0, 3.6), (sg * 0.35, -0.8, 0.5), (0, 0.1, 1), 4.6, 0.75, segs=5, collar=True)
        p.horn((sg * 7.4, 15.0, 16.8), (sg * 0.7, -0.4, 0.5), (0, 0.1, 1), 2.8, 0.55, segs=5, collar=True)
    with p.at(Rz(180)):
        fort_face(p, -8, 8, -15.98, 95, plinth=False, z1=15.4)
    p.cb((0, 14.6, 15.4), (13.0, 2.7, 1.0), STONE, b=0.1, skip=("-z",))


@builder("platform")
def _(p, g, r):
    for i in range(4):
        with p.at(Rz(90 * i)):
            p.cb((-6.9, -6.9, 1.0), (3.4, 3.4, 2.0), STONED, m=Rz(8 - 5 * i), b=0.4, jit=0.12, taper=0.86)
            p.beam((-6.9, -6.9, 0), (-6.9, -6.9, 14.6), 2.0, 2.0, WOOD, up=V((0, 1, 0)), bev=0.3)
            for z in (4.6, 12.0):
                p.rope_box((-6.9, -6.9, z), (0, 0, 1), 2.0, 2.0, 3, up=V((0, 1, 0)), th=0.26, h=0.4)
            p.beam((-7.4, -7.5, 14.4 - 0.1 * (i % 2)), (7.4, -7.5, 14.4 - 0.1 * (i % 2)), 1.0, 1.5, WOOD, end=CUT)
            p.beam((-5.8, -6.9, 9.4), (-2.2, -6.9, 14.0), 0.9, 0.9, WOODD)
            p.beam((5.8, -6.9, 9.4), (2.2, -6.9, 14.0), 0.9, 0.9, WOODD)
            p.beam((-7.3, -7.3, 15.6), (-7.3, -7.3, 18.6), 1.3, 1.3, WOODL, up=V((0, 1, 0)), end=CUT)
            p.rope_box((-7.3, -7.3, 17.5), (0, 0, 1), 1.3, 1.3, 2, up=V((0, 1, 0)))
            p.horn((-7.5, -7.5, 18.2), (-0.55, -0.55, 0.5), (0.1, 0.1, 1), 3.2, 0.55, segs=5)
    rng = random.Random(5)
    x = -8.0
    for w in (2.1, 1.9, 2.0, 2.2, 1.8, 2.1, 1.9, 2.0):
        p.cb((x + w / 2, 0, 15.6 + rng.uniform(-0.04, 0.0)), (w - 0.08, 15.9, 0.8), WOODL if rng.random() < 0.4 else WOOD, b=0.12, var=0.10, grain=True)
        x += w
    for y in (-4, 4):
        p.beam((-7.2, y, 14.6), (7.2, y, 14.6), 0.9, 1.1, WOODD)


@builder("rope-bridge")
def _(p, g, r):
    z_ = LAY.bridge_z
    rng = random.Random(4)
    n = 17
    for i in range(n):
        y = -16 + 32 * (i + 0.5) / n
        s_ = (z_(y + 0.5) - z_(y - 0.5))
        p.cb((rng.uniform(-0.2, 0.2), y, z_(y) - 0.24), (8.2 + rng.uniform(-0.5, 0.5), 32 / n - 0.16, 0.44), WOODL if i % 3 == 0 else WOOD, m=Rx(math.degrees(math.atan(s_))) @ Rz(rng.uniform(-2, 2)), b=0.12, var=0.12, grain=True)
    for sg in (-1, 1):
        for off, zz, rr in ((3.3, -0.55, 0.26), (4.3, 3.0, 0.24)):
            ys = [-16 + 32 * i / 10 for i in range(11)]
            p.tube([(sg * off, y, z_(y) + zz) for y in ys], [rr] * 11, [mul(ROPE, 0.92 + 0.12 * (i % 2)) for i in range(11)], 6)
        for i in range(1, 10):
            y = -16 + 3.2 * i
            p.log((sg * 4.0, y, z_(y) - 0.4), (sg * 4.3, y, z_(y) + 3.05), 0.13, n=4, pal=[ROPE], cap=None)
            p.cb((sg * 4.3, y, z_(y) + 3.0), (0.62, 0.62, 0.62), [mul(ROPE, 0.86)], b=0.2)
        for e in (-1, 1):
            p.beam((sg * 4.9, e * 15.2, 12.6), (sg * 4.9, e * 15.2, 20.0), 1.4, 1.4, WOOD, up=V((0, 1, 0)), bev=0.24, end=CUT)
            p.rope_box((sg * 4.9, e * 15.2, 18.6), (0, 0, 1), 1.4, 1.4, 4, up=V((0, 1, 0)), th=0.24)
            p.rope_box((sg * 4.9, e * 15.2, 14.6), (0, 0, 1), 1.4, 1.4, 2, up=V((0, 1, 0)), th=0.24)
            p.spike((sg * 4.9, e * 15.2, 19.8), (sg * 5.0, e * 15.2, 21.6), 0.5)
    for e in (-1, 1):
        p.beam((-5.8, e * 15.3, 14.4), (5.8, e * 15.3, 14.4), 1.1, 1.1, WOODD, end=CUT)


# ================================================================ towers
@builder("watchtower-stone")
def _(p, g, r):
    z = 16.0
    n = 8
    ap = 6.4
    half = ap * math.tan(math.pi / n)
    core = [(math.cos(TAU * (i + 0.5) / n) * ap * 1.02, math.sin(TAU * (i + 0.5) / n) * ap * 1.02) for i in range(n)]
    p.loft([[V((x, y, 0.2)) for x, y in core], [V((x * 0.93, y * 0.93, z)) for x, y in core]], [MORTAR, MORTAR])
    for i in range(n):
        with p.at(Rz(360 / n * i)):
            hole = (lambda a, b, c, d: b > -1.4 and a < 1.4 and d > 6.5 and c < 9.6) if i % 2 == 0 and i else None
            if i == 0:
                hole = lambda a, b, c, d: b > -2.0 and a < 2.0 and c < 6.4  # noqa: E731
            masonry(p, -half, half, 0, z, -ap - 0.45, -ap + 0.9, [3.2, 3.2, 3.2, 3.2, 3.2], (2.4, 3.4), STONE, seed=20 + i, jit=0.10, b=0.30, half=True, hole=hole, proud=0.3)
            if i:
                p.cb((0, -ap - 0.6, 1.5 + 0.3 * (i % 3)), (4.6, 2.0, 3.0 + 0.6 * (i % 3)), STONE, m=Rz(3 * (i % 2)), b=0.42, jit=0.14, taper=(0.9, 0.65), skip=("+y",))
            if hole and i:
                for sx in (-1, 1):
                    p.cb((sx * 1.42, -ap - 0.2, 8.0), (1.9, 1.3, 3.3), STONE, b=0.25, jit=0.06, skip=("+y",))
                p.poly([(-0.75, -ap + 0.02, 6.4), (0.75, -ap + 0.02, 6.4), (0.75, -ap + 0.02, 9.6), (-0.75, -ap + 0.02, 9.6)], hx("#17110F"), (0, -1, 0))
    boards(p, (-1.8, -ap - 0.2, 0), (1.8, -ap - 0.2, 0), (1.8, -ap - 0.2, 5.6), (-1.8, -ap - 0.2, 5.6), 4, (0, -1, 0), WOOD)
    for sg in (-1, 1):
        p.beam((sg * 2.2, -ap - 0.5, 0), (sg * 2.2, -ap - 0.5, 5.8), 1.0, 1.0, WOODL, up=V((0, 1, 0)))
        for y in (-1, 1):
            p.beam((sg * 5.0, y * 5.0, 12.0), (sg * 7.2, y * 7.2, 16.2), 1.2, 1.2, WOOD)
    p.beam((-3.2, -ap - 0.6, 6.1), (3.2, -ap - 0.6, 6.1), 1.0, 1.2, WOOD, end=CUT)
    for k in (-1.1, 1.1):
        p.cb((0, -ap - 0.42, 2.8 + k), (3.4, 0.22, 0.4), [IROND], b=0.08)
    tower_top(p, g, z, seed=12)
    p.beam((-3.4, -8.75, 15.4), (3.4, -8.75, 15.4), 0.8, 0.8, WOODL, end=CUT)
    banner(p, T(0, -8.95, 15.2), 5.0, 8.4, seed=19)


@builder("watchtower-burnt")
def _(p, g, r):
    rng = random.Random(6)
    ch = [CHAR[0], CHAR[3], mul(WOODD[0], 0.8), CHAR[1]]
    a, b = 6.5, 5.7
    tops = (22.5, 15.0, 9.5, 17.5)
    for i in range(4):
        with p.at(Rz(90 * i)):
            stone_foot(p, -6.7, -6.7, 60 + i, STONED)
            f = tops[i] / 16.0
            q = -a + (a - b) * f
            p.beam((-a, -a, 3), (q, q, tops[i]), 2.0, 2.0, ch, up=V((0, 1, 0)), bev=0.3)
            for k in range(3):
                p.spike((q + rng.uniform(-0.6, 0.6), q + rng.uniform(-0.6, 0.6), tops[i] - 0.4), (q + rng.uniform(-0.8, 0.8), q + rng.uniform(-0.8, 0.8), tops[i] + rng.uniform(1.0, 2.6)), 0.55, n=4, col=CHAR[3])
            for j in range(8):                                    # surviving, jagged boards
                x = -5.0 + j * 1.35
                h = rng.uniform(1.5, 11.0) if i != 2 else rng.uniform(0.8, 4.0)
                if rng.random() < 0.8:
                    p.cb((x, -5.5, h / 2), (1.15, 0.4, h), ch, m=Ry(rng.uniform(-4, 4)), b=0.08, taper=(rng.uniform(0.3, 1.0), 1.0), var=0.15)
            if i != 2:
                p.beam((-a - 0.7, -a - 0.1, 7.9), (a * (1 if i % 2 else 0.4), -a - 0.1, 7.9 - (0 if i % 2 else 1.6)), 1.0, 1.3, ch, end=mul(CUT, 0.55))
    p.beam((-8.6, -6.0, 15.6), (8.4, -6.8, 13.2), 1.4, 1.4, ch, end=mul(CUT, 0.55))
    p.beam((-6.4, -8.4, 17.4), (-5.6, 7.6, 16.6), 1.4, 1.4, ch, end=mul(CUT, 0.55))
    p.beam((-7.0, 5.8, 17.4), (3.4, 5.2, 13.4), 1.2, 1.2, ch, end=mul(CUT, 0.55))
    for i in range(6):                                            # hanging deck planks
        x = -6.0 + i * 1.7
        p.cb((x, -4.4 + 0.4 * (i % 2), 15.8 - i * 0.7), (1.5, 5.4 - i * 0.5, 0.4), ch, m=Rx(-12 - 7 * i) @ Ry(6), b=0.08, var=0.14)
    p.horn((-6.5, -6.5, 18.6), (-0.8, -0.8, 0.2), (0.12, 0.12, 1), 4.6, 0.8, segs=6, collar=True)
    banner(p, T(-1.8, -7.6, 14.4) @ Ry(5), 4.6, 8.0, seed=33, col=mul(RED, 0.72), emb=False)
    emblem(p, T(-1.8, -7.95, 11.3) @ Ry(12), 1.4, col=mul(BONE, 0.8))
    for k in range(13):                                           # rubble heap with embers
        x, y = rng.uniform(-3.8, 4.6), rng.uniform(-3.8, 3.8)
        ln = rng.uniform(3.0, 6.5)
        t = rng.uniform(0, TAU)
        p.beam((x, y, 0.5), (x + math.cos(t) * ln, y + math.sin(t) * ln, rng.uniform(0.6, 3.0)), 0.8, 0.8, ch, end=mul(CUT, 0.5))
    coals(p, g, (0, -0.2, 0.1), 4.2, 17, 7, 1.3)
    fire(g, (2.4, -2.8, 0.4), 1.0, 2.8, 5, 4)
    fire(g, (-3.0, 1.8, 0.4), 0.8, 2.2, 4, 6)
    for x, y in ((6.0, -8.6), (-3.6, -8.4), (8.4, 4.0)):
        p.cb((x * 0.95, y * 0.95, 0.3), (2.6, 0.7, 0.5), ch, m=Rz(x * 20), b=0.1)


# ================================================================ tents
@builder("tent-large")
def _(p, g, r):
    R0, zt = 10.2, 8.8
    n = 8
    vtx = [V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0)) * R0 for i in range(n)]
    for i, v in enumerate(vtx):
        p.cb((v.x * 1.02, v.y * 1.02, 0.7), (2.2, 2.0, 1.5), STONED, m=Rz(45 * i), b=0.32, jit=0.1, taper=0.82)
        p.beam((v.x, v.y, 0), (v.x, v.y, zt + 0.8), 1.35, 1.35, WOOD, up=v.normalized(), bev=0.22)
        p.rope_box((v.x, v.y, 6.0), (0, 0, 1), 1.35, 1.35, 3, up=v.normalized(), th=0.22)
    ap = R0 * math.cos(math.pi / n)
    hw = R0 * math.sin(math.pi / n)
    for i in range(n):
        ang = 360 / n * i                                          # side i = 0 is the open front (-Y)
        with p.at(Rz(ang)):
            p.beam((-hw - 0.2, -ap, zt), (hw + 0.2, -ap, zt), 0.9, 0.9, WOODD)
            if i == 0:
                for sg in (-1, 1):                                  # tied back flaps
                    grid = [[V((sg * (hw - 0.5 - (0.9 + 1.9 * abs(f - 0.55)) * k), -ap - 0.2 - 0.35 * k, zt - 0.6 - (zt - 0.9) * f)) for k in (0, 0.5, 1.0)] for f in (0, 0.25, 0.5, 0.75, 1.0)]
                    p.sheet(grid, lambda a, b: mul(CREAM if b else LEATHER, 0.95), 0.18, back=lambda a, b: LEATHERD)
                    p.rope_box((sg * (hw - 0.9), -ap - 0.3, 4.6), (0, 0, 1), 1.9, 1.0, 2, up=V((0, 1, 0)), th=0.14)
                continue
            tn = [p.rng.uniform(0.88, 1.08) for _ in range(5)]
            grid = [[V((-hw + 0.5 + (2 * hw - 1.0) * k / 4, -ap + 0.1 - 0.25 * math.sin(k * 1.9 + f * 5), zt - 0.4 - (zt - 0.55 - (0.45 * ((k + i) % 2) if f == 1 else 0)) * f)) for k in range(5)] for f in (0, 0.33, 0.66, 1.0)]
            c = LEATHER if i % 2 else hx("#9C7146")
            p.sheet(grid, lambda a, b: mul(c, tn[b] * (1.05 - 0.07 * a)), 0.18, back=lambda a, b: LEATHERD)
            if i in (2, 6):
                banner(p, T(0, -ap - 0.35, zt - 0.6), 4.0, 6.8, seed=40 + i)
            else:
                p.beam((-hw + 0.4, -ap - 0.25, 1.2), (hw - 0.4, -ap - 0.25, 1.6), 0.5, 0.5, WOODL, end=CUT)
                for x in (-1.6, 1.5):
                    p.spike((x, -ap - 0.35, 6.9), (x, -ap - 0.55, 4.6), 0.34, n=5)
    ragged_roof(p, 12.4, 8.2, 17.4, n=3, seed=9, over=0.14, th=0.42, sides=8, ridge=0.8, tiers=2, cap=0.86)
    ragged_roof(p, 4.6, 16.0, 20.4, n=2, seed=19, over=0.16, th=0.36, sides=8, ridge=0.0, tiers=1)
    for i, v in enumerate(vtx):
        e = v.normalized()
        p.horn(e * 13.0 + V((0, 0, 8.6)), e + V((0, 0, 0.2)), V((0, 0, 1)) - e * 0.1, 2.9, 0.5, segs=4, collar=True)
    p.beam((0, 0, 18.0), (0, 0, 21.6), 1.5, 1.5, WOODL, up=V((0, 1, 0)), end=CUT)
    p.rope_box((0, 0, 20.3), (0, 0, 1), 1.5, 1.5, 4, up=V((0, 1, 0)))
    for sg in (-1, 1):
        p.horn((sg * 0.5, 0, 20.9), (sg, 0, 0.1), (sg * -0.15, 0, 1), 5.4, 0.82, segs=7)
    p.beam((-4.8, -ap - 0.9, zt + 0.3), (4.8, -ap - 0.9, zt + 0.3), 0.9, 1.1, WOODL, end=CUT)
    skull(p, T(0, -ap - 1.9, zt + 1.0), 1.15, horns=3.4)
    p.cb((0, 6.4, 0.9), (5.0, 3.0, 1.8), WOOD, b=0.25)
    p.cb((0, 7.4, 2.8), (5.0, 1.0, 3.4), WOODD, b=0.25)


@builder("tent-leanto")
def _(p, g, r):
    zf, zb = 9.4, 0.5
    rng = random.Random(2)
    for sg in (-1, 1):
        p.beam((sg * 6.1, -4.0, 0), (sg * 6.1, -4.0, 9.6), 1.15, 1.15, WOOD, up=V((0, 1, 0)))
        p.rope_box((sg * 6.1, -4.0, 8.6), (0, 0, 1), 1.15, 1.15, 3, up=V((0, 1, 0)))
        p.beam((sg * 6.6, -4.9, 10.0), (sg * 6.6, 5.4, 0.35), 0.75, 0.75, WOODL, end=CUT)
        p.horn((sg * 6.7, -4.6, 9.9), (sg * 0.6, -0.5, 0.4), (0, 0, 1), 1.7, 0.4, segs=4, collar=True)
        p.cb((sg * 6.1, -4.0, 0.5), (2.0, 1.8, 1.0), STONE, m=Rz(sg * 12), b=0.28, jit=0.1, taper=0.8)
    p.beam((-7.4, -4.1, 9.9), (7.4, -4.1, 9.9), 0.95, 0.95, WOOD, end=CUT)
    cols = 8
    tn = [rng.uniform(0.86, 1.1) for _ in range(cols)]
    rag = [rng.uniform(-0.10, 0.02) for _ in range(cols + 1)]
    grid = []
    for i in range(6):
        f = i / 5
        row = []
        for j in range(cols + 1):
            ff = f if i else rag[j] - 0.06 * (j % 2)
            row.append(V((-6.7 + 13.4 * j / cols, -4.3 + 9.4 * ff, zf + 0.95 - (zf - zb + 0.75) * ff - math.sin(max(0, f) * math.pi) * (0.35 + 0.25 * (j % 2)))) if i else V((-6.7 + 13.4 * j / cols, -4.95, zf - 0.1 - 0.9 * (j % 2) - 6 * abs(rag[j]))))
        grid.append(row)
    grid.insert(1, [V((v.x, -4.75, zf + 0.75)) for v in grid[0]])
    pat = {(2, 2), (2, 3), (4, 5), (3, 6)}
    p.sheet(grid, lambda i, j: mul(LEATHER, tn[j]) if (i, j) in pat else mul(REDD if i in (0, 5) else RED, tn[j]), 0.22, back=lambda i, j: LEATHERD, out=V((0, 0.3, 1)))
    skull(p, T(0, -5.5, 9.9), 0.85, horns=2.4, jaw=False)
    for sg, x in ((-1, -6.3), (1, 6.3)):                            # side hides
        p.sheet([[V((x, y, (zf - 0.3 - (y + 4.0) * 0.98) * (1 - f) + 0.15)) for y in (-1.6, 0.8, 3.4)] for f in (0.05, 0.5, 1.0)], lambda i, j: mul(hx("#9C7146"), 0.94 + 0.08 * j), 0.16, out=V((sg, 0, 0)))
    p.cb((-3.0, 0.6, 0.35), (4.6, 2.6, 0.6), [LEATHER], b=0.2)
    p.cb((-2.2, 0.6, 0.72), (2.8, 2.7, 0.3), [RED], b=0.1)
    p.log((-4.9, -0.5, 0.9), (-4.9, 1.7, 0.9), 0.48, n=7, pal=[CREAM], cap=CREAM)
    crate(p, (4.5, 1.4, 0), 2.4, 8)
    sack(p, (2.2, 1.8, 0), 0.95, 1.9)
    pebbles(p, 2, (-5, 5, 4.9, 5.3), STONE, 2, (0.8, 1.3))


@builder("market-stall")
def _(p, g, r):
    for sx in (-1, 1):
        for y, h in ((-3.7, 9.4), (3.7, 11.6)):
            p.beam((sx * 6.2, y, 0), (sx * 6.2, y, h), 1.05, 1.05, WOOD, up=V((0, 1, 0)))
            p.rope_box((sx * 6.2, y, h - 1.5), (0, 0, 1), 1.05, 1.05, 3, up=V((0, 1, 0)))
        p.beam((sx * 6.2, -5.4, 8.75), (sx * 6.2, 5.0, 11.35), 0.75, 0.75, WOODL, end=CUT)
        p.beam((sx * 6.2, -3.4, 5.6), (sx * 4.2, -3.6, 8.6), 0.6, 0.6, WOODD)
        p.spike((sx * 6.2, 3.7, 11.4), (sx * 6.2, 3.7, 12.7), 0.4)
    for y, z in ((-3.8, 9.2), (3.8, 11.2)):
        p.beam((-7.2, y, z), (7.2, y, z), 0.8, 0.8, WOOD, end=CUT)
    k_ = 9
    grid = []
    for i in range(6):
        f = i / 5
        row = []
        for j in range(2 * k_ + 1):
            x = -7.0 + 14.0 * j / (2 * k_)
            if i == 5:
                row.append(V((x, -5.5, 7.6 - (0.9 if j % 2 else 0.0) - 0.25 * ((j * 7) % 3))))
            else:
                g_ = i / 4
                row.append(V((x, 4.6 - 9.9 * g_, 12.0 - 2.75 * g_ - 0.45 * math.sin(g_ * math.pi))))
        grid.append(row)
    p.sheet(grid, lambda i, j: mul(RED if (j // 2) % 2 == 0 else CREAM, 1.02 - 0.03 * i), 0.2, back=lambda i, j: REDD if (j // 2) % 2 == 0 else LEATHER, out=V((0, -0.4, 1)))
    # counter
    for x in (-5.0, 0, 5.0):
        for y in (-3.2, -1.4):
            p.beam((x, y, 0), (x, y, 3.1), 0.8, 0.8, WOOD, up=V((0, 1, 0)))
    boards(p, (-5.2, -3.45, 0.5), (5.2, -3.45, 0.5), (5.2, -3.45, 2.9), (-5.2, -3.45, 2.9), 9, (0, -1, 0), WOODD, lip=0.16)
    for y in (-3.1, -2.3, -1.5):
        p.cb((0, y, 3.4), (11.6, 0.76, 0.55), WOODL, b=0.12, var=0.08, grain=True)
    skull(p, T(-4.3, -2.4, 4.55), 0.52)
    for x, y in ((-2.4, -2.8), (-1.5, -2.0), (-2.5, -1.9)):         # meat on the bone
        bone(p, (x - 0.55, y, 4.05), (x + 0.55, y - 0.2, 4.05), 0.16)
        p.rock((x, y - 0.1, 3.66), (1.0, 0.8, 0.8), [hx("#9C4B32"), hx("#8A3D2A")], cut=0.2)
    barrel(p, (0.6, -2.3, 3.66), 0.62, 1.3)
    barrel(p, (2.0, -2.1, 3.66), 0.5, 1.0)
    p.cb((4.1, -2.3, 3.95), (2.2, 1.6, 0.6), WOOD, b=0.1)
    for k in range(6):
        p.rock((3.45 + 0.62 * (k % 3), -2.65 + 0.7 * (k // 3), 4.1), (0.75, 0.75, 0.65), [REDL, RED, BRASS], cut=0.2)
    crate(p, (-4.2, 2.0, 0), 2.6, 6)
    crate(p, (3.4, 2.4, 0), 2.2, -10)
    sack(p, (0.6, 2.2, 0), 1.1, 2.1)
    p.beam((-6.0, 3.7, 6.6), (6.0, 3.7, 6.6), 0.5, 0.5, WOODD)
    for x in (-3.6, -1.2, 1.4, 3.8):
        p.log((x, 3.6, 6.5), (x, 3.6, 5.9), 0.07, n=4, pal=[ROPE], cap=None)
        p.rock((x, 3.6, 4.2), (0.9, 0.8, 1.7), [hx("#8A3D2A"), hx("#B98A55")], cut=0.25)


# ================================================================ props
@builder("fire-basket")
def _(p, g, r):
    for i in range(3):
        a = TAU * i / 3 + TAU * 0.25
        e = V((math.cos(a), math.sin(a), 0))
        p.tube([e * 1.9 + V((0, 0, 0.02)), e * 1.5 + V((0, 0, 0.5)), e * 0.75 + V((0, 0, 2.2)), e * 1.05 + V((0, 0, 3.3))], [0.30, 0.28, 0.26, 0.24], [IRON, IROND, IRON, IRON], 5)
    n = 8
    rg = lambda q, z: [V((math.cos(TAU * (i + 0.5) / n) * q, math.sin(TAU * (i + 0.5) / n) * q, z)) for i in range(n)]  # noqa: E731
    p.loft([rg(0.7, 2.6), rg(1.15, 3.0)], [IROND, IROND], caps=(True, True))
    for z, q in ((3.0, 1.2), (4.1, 1.55), (5.1, 1.8)):
        p.band(T(0, 0, z), [(v.x, v.y) for v in rg(q, 0)], 1, th=0.2, h=0.36, col=IRONL)
        p.band(T(0, 0, z) , [(v.x * 0.9, v.y * 0.9) for v in rg(q, 0)], 1, th=0.02, h=0.34, col=IROND)
    for i in range(n):
        a, b = rg(1.2, 3.0)[i], rg(1.88, 5.2)[i]
        d = (b - a).normalized()
        p.log(a, b, 0.15, n=4, pal=[IRON], cap=None)
        p.spike(b - d * 0.1, b + d * 0.9 + V((0, 0, 0.2)), 0.18, n=4, col=IRONL)
    coals(p, g, (0, 0, 3.9), 1.35, 10, 4, 0.75)
    for i in range(3):
        a = TAU * i / 3 + 0.5
        p.log((math.cos(a) * 1.3, math.sin(a) * 1.3, 4.2), (-math.cos(a) * 0.5, -math.sin(a) * 0.5, 5.9), 0.26, n=6, pal=CHAR, cap=mul(CUT, 0.6))
    fire(g, (0, 0, 4.2), 1.35, 4.1, 7, 9)


@builder("torch-post")
def _(p, g, r):
    for x, y, w, h in ((-0.6, -0.5, 1.5, 1.2), (0.7, -0.3, 1.4, 1.0), (0.1, 0.7, 1.5, 0.9)):
        p.cb((x, y, h / 2), (w, w * 0.9, h), STONED, m=Rz(x * 30), b=0.26, jit=0.08, taper=0.8)
    p.beam((0, 0, 0), (0, 0, 7.4), 0.9, 0.9, WOOD, up=V((0, 1, 0)), taper=1.0)
    for z in (2.6, 5.4):
        p.rope_box((0, 0, z), (0, 0, 1), 0.9, 0.9, 3, up=V((0, 1, 0)), th=0.18, h=0.3)
    n = 6
    rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
    p.loft([rg(0.55, 7.0), rg(0.95, 7.7), rg(1.0, 8.1)], [IROND, IRON, IRONL], caps=(True, True))
    for i in range(n):
        a = TAU * i / n
        p.tube([(math.cos(a) * 0.95, math.sin(a) * 0.95, 7.9), (math.cos(a) * 1.15, math.sin(a) * 1.15, 8.7), (math.cos(a) * 0.95, math.sin(a) * 0.95, 9.4)], [0.13, 0.11, 0.0], [IRON, IRON, IRONL], 4)
    coals(p, g, (0, 0, 8.1), 0.75, 6, 3, 0.5)
    fire(g, (0, 0, 8.2), 0.78, 3.0, 6, 5)


@builder("totem")
def _(p, g, r):
    for x, y, w, h in ((-1.6, -1.2, 2.0, 1.5), (1.7, -1.0, 1.9, 1.7), (0.1, -1.8, 1.7, 1.0), (1.4, 1.4, 1.9, 1.2), (-1.5, 1.4, 2.0, 1.4)):
        p.cb((x, y, h / 2), (w, w * 0.9, h), STONED, m=Rz(x * 16), b=0.32, jit=0.1, taper=0.82)
    dk = hx("#24140D")
    for k, (z, w, h) in enumerate(((2.2, 3.4, 4.0), (6.3, 3.0, 3.8), (10.1, 3.2, 3.2))):
        p.cb((0, 0, z), (w, w * 0.92, h), WOOD if k % 2 else WOODL, b=0.34, var=0.04, grain=False)
        f = -w * 0.46
        for sg in (-1, 1):
            p.cb((sg * w * 0.24, f - 0.05, z + h * 0.24), (w * 0.46, 0.42, h * 0.14), WOODD, m=Ry(sg * -18), b=0.1)       # brow
            p.poly([(sg * 0.18, f - 0.03, z + 0.05), (sg * w * 0.42, f - 0.03, z + h * 0.16), (sg * w * 0.40, f - 0.03, z - 0.15)], dk, (0, -1, 0), shade=False)
            p.poly([(sg * 0.42, f - 0.045, z + 0.06), (sg * w * 0.30, f - 0.045, z + h * 0.09), (sg * w * 0.30, f - 0.045, z - 0.06)], BRASS if k != 1 else REDL, (0, -1, 0), shade=False)
            p.horn((sg * w * 0.24, f - 0.05, z - h * 0.40), (sg * 0.2, -0.6, 0.6), (0, 0, 1), 1.15, 0.24, segs=3, n=5)
            if k == 1:
                p.beam((sg * w * 0.45, 0, z), (sg * (w * 0.45 + 2.0), 0, z + 1.4), 0.9, 1.2, WOOD, end=CUT)
                p.horn((sg * (w * 0.45 + 1.8), 0, z + 1.4), (sg, 0, 0.4), (0, 0, 1), 1.8, 0.4, segs=4, collar=True)
        p.cb((0, f - 0.12, z - h * 0.06), (w * 0.2, 0.55, h * 0.24), WOODD, b=0.12)
        p.poly([(-w * 0.32, f - 0.03, z - h * 0.20), (w * 0.32, f - 0.03, z - h * 0.20), (w * 0.26, f - 0.03, z - h * 0.38), (-w * 0.26, f - 0.03, z - h * 0.38)], dk, (0, -1, 0), shade=False)
    for z, w in ((4.3, 2.9), (8.35, 2.9)):
        p.rope_box((0, 0, z), (0, 0, 1), w, w * 0.92, 2, up=V((0, 1, 0)), th=0.3, h=0.42)
    skull(p, T(0, -0.5, 13.0), 1.25, horns=4.6)
    for sg in (-1, 1):
        p.log((sg * 1.5, -1.6, 8.4), (sg * 1.5, -1.65, 7.0), 0.07, n=4, pal=[ROPE], cap=None)
        p.spike((sg * 1.5, -1.65, 7.1), (sg * 1.5, -1.7, 6.0), 0.2, n=4)


@builder("skull-post")
def _(p, g, r):
    for x, y, w, h in ((-0.7, -0.5, 1.5, 1.1), (0.8, -0.3, 1.5, 1.3), (0.1, 0.8, 1.6, 0.9)):
        p.cb((x, y, h / 2), (w, w * 0.9, h), STONE, m=Rz(x * 30), b=0.26, jit=0.08, taper=0.8)
    p.beam((0, 0, 0), (0, 0.1, 6.4), 1.05, 1.05, WOOD, up=V((0, 1, 0)), taper=0.9)
    for z in (2.6, 5.4):
        p.rope_box((0, 0.05, z), (0, 0, 1), 1.05, 1.05, 3, up=V((0, 1, 0)), th=0.2, h=0.32)
    skull(p, T(0, -0.3, 7.6), 1.12)
    for sg in (-1, 1):
        p.log((sg * 0.72, -0.5, 5.5), (sg * 0.85, -0.65, 4.2), 0.06, n=4, pal=[ROPE], cap=None)
        p.spike((sg * 0.85, -0.65, 4.4), (sg * 0.9, -0.7, 3.2), 0.18, n=4)


@builder("bone-pile")
def _(p, g, r):
    rng = random.Random(6)
    for i in range(13):
        a, q = TAU * i / 13 * 2.0, rng.uniform(0.4, 2.7)
        z = max(0.3, 1.75 - q * 0.45) + rng.uniform(-0.1, 0.2)
        t = rng.uniform(0, TAU)
        ln = rng.uniform(1.9, 2.8)
        c = V((math.cos(a) * q, math.sin(a) * q * 0.82, z))
        d = V((math.cos(t), math.sin(t), rng.uniform(-0.25, 0.25))) * ln
        d.z = max(d.z, 0.35 - z)
        c.z = max(c.z, 0.35)
        bone(p, c - V((d.x, d.y, 0)) * 0.5, c + V((d.x * 0.5, d.y * 0.5, d.z)), rng.uniform(0.17, 0.23), BONE if i % 3 else mul(BONE, 0.88))
    p.rock((0, 0, 0), (4.8, 4.0, 1.2), [ASH[0], ASH[1]], cut=0.34)
    skull(p, T(-0.8, -1.0, 2.05) @ Rx(-8) @ Rz(-14), 0.98, jaw=False)
    skull(p, T(2.0, -1.4, 1.3) @ Rz(28) @ Ry(10), 0.72, jaw=False)
    for x, y in ((1.0, 1.4), (1.8, 1.0), (2.5, 0.5)):
        p.horn((x, y, 0.4), (0.5, 0.4, 1), (-0.8, -0.2, 0.6), 2.4, 0.24, segs=5)


@builder("ribcage")
def _(p, g, r):
    c = [BONE, mul(BONE, 0.93)]
    for i, y in enumerate((-4.6, -2.6, -0.7, 1.2, 3.1, 5.0, 6.8, 8.5)):       # spine overhead
        z = 10.6 - 0.055 * (y - 0.5) ** 2 - (0.25 if i in (0, 7) else 0)
        p.cb((0, y, z), (1.7, 1.5, 1.4), c, m=Rx(-(y - 0.5) * 5), b=0.36)
        p.cb((0, y, z + 1.0), (0.55, 0.9, 1.2), c, m=Rx(-(y - 0.5) * 5 - 14), b=0.18, taper=0.5)
    for y, k in ((-2.6, 0.95), (0.8, 1.05), (4.2, 1.0), (7.4, 0.82)):
        zt = 10.2 - 0.055 * (y - 0.5) ** 2
        for sg in (-1, 1):
            pts = [(sg * 0.6, y, zt), (sg * 3.4 * k, y - 0.2, zt + 0.1), (sg * 5.8 * k, y - 0.4, zt - 2.0), (sg * 6.5 * k, y - 0.5, zt - 5.0), (sg * 5.8 * k, y - 0.6, 2.2), (sg * 4.7 * k, y - 0.6, 0.0)]
            p.tube(pts, [0.55, 0.66, 0.70, 0.66, 0.55, 0.30], [mul(BONED, 1.05), BONE, BONE, BONE, mul(BONE, 0.95), mul(BONED, 0.9)], 6, tint=0.07)
            p.rock((sg * 5.0 * k, y - 0.5, 0), (2.0, 1.8, 0.8), ASH, m=Rz(40 * y), cut=0.25)
    for i, (y, z, w) in enumerate(((10.2, 6.1, 0.95), (10.9, 5.0, 0.85), (11.4, 4.0, 0.75), (11.7, 3.1, 0.6))):       # tail
        p.cb((0, y * 0.94, z), (w * 1.4, w * 1.2, w * 1.5), c, m=Rx(-40 - 15 * i), b=0.25)
    for i, (y, z) in enumerate(((-5.9, 8.6), (-6.7, 7.0), (-7.0, 5.6))):
        p.cb((0, y, z), (1.4, 1.2, 1.3), c, m=Rx(35 + 10 * i), b=0.3)
    skull(p, T(0, -8.0, 4.5) @ Rx(6), 1.75, horns=3.6, jaw=False, tusk=1.3)


@builder("weapon-rack")
def _(p, g, r):
    for sg in (-1, 1):
        p.beam((sg * 4.0, 0, 0), (sg * 4.0, 0, 6.6), 0.95, 0.95, WOOD, up=V((0, 1, 0)))
        p.beam((sg * 4.0, -1.8, 0.4), (sg * 4.0, 1.8, 0.4), 0.95, 0.8, WOODD, end=CUT)
        p.beam((sg * 4.0, 1.5, 0.6), (sg * 4.0, 0.3, 3.0), 0.6, 0.6, WOODD)
        for z in (2.4, 5.7):
            p.rope_box((sg * 4.0, 0, z), (0, 0, 1), 0.95, 0.95, 3, up=V((0, 1, 0)), th=0.18, h=0.3)
        p.spike((sg * 4.0, 0, 6.4), (sg * 4.0, 0, 8.0), 0.42)
    for z in (2.4, 5.4):
        p.beam((-4.6, -0.35, z), (4.6, -0.35, z), 0.7, 0.8, WOODL, end=CUT)
    axe(p, T(-2.5, -1.15, 0.3) @ Rx(-4), 7.4, k=1.0)
    axe(p, T(0.5, -1.15, 0.3) @ Rx(-4), 7.9, double=True, k=0.95)
    cleaver(p, T(2.35, -1.05, 0.9) @ Rx(-3), 6.0)
    spear(p, (3.4, -1.15, 0.2), (3.25, -0.7, 8.7))


@builder("war-drum")
def _(p, g, r):
    n = 12
    rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
    prof = [(2.2, 0.8), (2.65, 1.9), (2.65, 3.6), (2.25, 4.7)]
    for (q0, z0), (q1, z1) in zip(prof, prof[1:]):
        a, b = rg(q0, z0), rg(q1, z1)
        for i in range(n):
            j = (i + 1) % n
            p.poly([a[i], a[j], b[j], b[i]], mul(RED, (0.92, 1.05)[i % 2]), (a[i] + a[j]) / 2 - V((0, 0, z0)))
    for i in range(n):                                              # cream zigzag lacing
        z0, z1 = (1.2, 4.3) if i % 2 else (4.3, 1.2)
        q0, q1 = (2.42, 2.42)
        a, b = rg(q0, z0)[i], rg(q1, z1)[(i + 1) % n]
        o = V((math.cos(TAU * (i + 0.5) / n), math.sin(TAU * (i + 0.5) / n), 0))
        m = (a + b) / 2 + o * 0.30
        for u, v in ((a, m), (m, b)):
            p.beam(u + o * 0.05, v + o * 0.05, 0.26, 0.18, [CREAM], up=o)
    p.poly(rg(2.3, 5.02), mul(CREAM, 1.04), (0, 0, 1))
    p.poly(rg(2.2, 0.8), WOODD[0], (0, 0, -1))
    for z, q in ((4.75, 2.32), (0.95, 2.3)):
        p.band(T(0, 0, z), [(v.x, v.y) for v in rg(q, 0)], 1, th=0.3, h=0.62, col=LEATHERD)
        p.band(T(0, 0, z), [(v.x * 1.10, v.y * 1.10) for v in rg(q, 0)], 1, th=0.16, h=0.30)
    for i in range(4):
        with p.at(Rz(45 + 90 * i)):
            p.beam((2.5, 0, 0), (1.9, 0, 2.2), 0.8, 0.8, WOOD, end=CUT)
            p.horn((2.6, 0, 0.9), (1, 0, 0.1), (0, 0, 1), 1.7, 0.4, segs=4)
    p.beam((-1.7, -1.7, 0.7), (1.7, 1.7, 0.7), 0.7, 0.5, WOODD)
    p.beam((-1.7, 1.7, 0.65), (1.7, -1.7, 0.65), 0.7, 0.5, WOODD)
    bone(p, (-1.0, -1.1, 5.2), (1.3, 0.2, 5.25), 0.26)
    bone(p, (-0.6, 1.0, 5.2), (1.2, -0.9, 5.65), 0.24)


@builder("gong")
def _(p, g, r):
    for sg in (-1, 1):
        p.beam((sg * 4.0, 0, 0), (sg * 4.0, 0, 8.6), 1.05, 1.05, WOOD, up=V((0, 1, 0)))
        p.beam((sg * 4.0, -1.9, 0.4), (sg * 4.0, 1.9, 0.4), 1.1, 0.8, WOODD, end=CUT)
        for z in (3.0, 7.4):
            p.rope_box((sg * 4.0, 0, z), (0, 0, 1), 1.05, 1.05, 3, up=V((0, 1, 0)), th=0.18, h=0.32)
        p.horn((sg * 4.1, 0, 8.9), (sg, 0, 0.3), (sg * -0.15, 0, 1), 2.0, 0.42, segs=5, collar=True)
        p.log((sg * 1.4, 0, 8.2), (sg * 1.3, 0, 6.6), 0.12, n=5, pal=[ROPE], cap=None)
    p.beam((-4.7, 0, 8.6), (4.7, 0, 8.6), 1.0, 1.1, WOODL, end=CUT)
    n = 14
    c = V((0, 0, 4.4))
    rg = lambda q, y: [c + V((math.cos(TAU * i / n) * q, y, math.sin(TAU * i / n) * q)) for i in range(n)]  # noqa: E731
    p.loft([rg(2.75, 0.28), rg(2.75, -0.18)], [BRASSD, BRASSD], caps=(False, False))
    for y, s_ in ((-0.18, -1), (0.28, 1)):
        for q0, q1, y1, col in ((2.75, 2.3, y, BRASSD), (2.3, 1.95, y + s_ * -0.12, BRASS), (1.95, 0.95, y + s_ * 0.05, mul(BRASS, 1.06)), (0.95, 0.75, y + s_ * 0.3, BRASSD), (0.75, 0.0, y + s_ * 0.42, mul(BRASS, 1.12))):
            pass
        rs = [(2.75, y, BRASSD), (2.25, y + s_ * -0.03, BRASS), (1.9, y + s_ * -0.10, mul(BRASS, 1.08)), (1.0, y + s_ * 0.02, BRASSD), (0.75, y + s_ * 0.3, mul(BRASS, 1.12))]
        for (q0, y0, _c), (q1, y1, col) in zip(rs, rs[1:]):
            a, b = rg(q0, y0), rg(q1, y1)
            for i in range(n):
                j = (i + 1) % n
                p.poly([a[i], a[j], b[j], b[i]], mul(col, 0.96 + 0.06 * (i % 2)), (0, s_, 0))
        p.poly(rg(0.75, y + s_ * 0.3), mul(BRASS, 1.14), (0, s_, 0))
    with p.at(T(5.1, -0.9, 0) @ Ry(-9)):
        p.log((0, 0, 0.1), (0, 0, 5.0), 0.2, n=6, pal=WOODL)
        p.log((-0.75, 0, 5.2), (0.75, 0, 5.2), 0.55, n=8, pal=[LEATHER], cap=CREAM)


@builder("pennant-string")
def _(p, g, r):
    for sg in (-1, 1):
        x = sg * 8.0
        for dx, dy, w, h in ((-0.5, -0.6, 1.3, 1.1), (0.4, -0.3, 1.3, 1.3), (0.0, 0.7, 1.3, 0.9)):
            p.cb((x + dx, dy, h / 2), (w, w * 0.9, h), STONED, m=Rz(dx * 40), b=0.24, jit=0.08, taper=0.8)
        p.beam((x, 0, 0), (x, 0, 12.0), 0.95, 0.95, WOOD, up=V((0, 1, 0)), taper=0.9)
        for z in (3.4, 10.9):
            p.rope_box((x, 0, z), (0, 0, 1), 0.95, 0.95, 4, up=V((0, 1, 0)), th=0.18, h=0.3)
        p.spike((x, 0, 11.8), (x, 0, 13.5), 0.42)
    z_ = lambda x: 11.2 - 1.7 * (1 - (x / 8.0) ** 2)  # noqa: E731
    xs = [-8 + 16 * i / 14 for i in range(15)]
    p.tube([(x, -0.1, z_(x)) for x in xs], [0.14] * 15, [mul(ROPE, 0.9 + 0.12 * (i % 2)) for i in range(15)], 5)
    rng = random.Random(3)
    for i in range(7):
        x = -6.35 + i * 2.12
        w, h = 0.86, rng.uniform(2.1, 2.7)
        tn = rng.uniform(0.9, 1.1)
        grid = [[V((x - w, -0.15, z_(x - w))), V((x, -0.25, z_(x))), V((x + w, -0.15, z_(x + w)))], [V((x - w * 0.62, -0.3, z_(x) - h * 0.5)), V((x, -0.4, z_(x) - h * 0.55)), V((x + w * 0.62, -0.3, z_(x) - h * 0.48))], [V((x - 0.32, -0.2, z_(x) - h * 0.8)), V((x, -0.25, z_(x) - h)), V((x + 0.34, -0.2, z_(x) - h * 0.84))]]
        p.sheet(grid, lambda a, b: mul(RED if a else REDL, tn * (1 if b else 0.92)), 0.12, back=lambda a, b: REDD)
        if i % 2 == 0:
            emblem(p, T(x, -0.42, z_(x) - 0.95), 0.44)


@builder("crate-stack")
def _(p, g, r):
    crate(p, (-1.75, 0.1, 0), 3.5, 5)
    crate(p, (1.95, 0.0, 0), 3.2, -7, WOODL)
    crate(p, (0.1, 0.1, 3.5), 3.1, 13)
    p.cb((2.9, -2.6, 0.55), (1.5, 1.2, 1.1), WOOD, m=Rz(20), b=0.12)
    p.rope_box((-1.75, 0.1, 1.75), Rz(5).to_3x3() @ V((1, 0, 0)), 3.6, 3.6, 2, up=V((0, 0, 1)), th=0.12, h=0.26)


@builder("barrel")
def _(p, g, r):
    barrel(p, (0, 0, 0), 1.85, 4.5)


@builder("sacks")
def _(p, g, r):
    sack(p, (-1.4, 0.5, 0), 1.6, 3.9, 10)
    sack(p, (1.45, 0.5, 0), 1.45, 3.3, 60)
    sack(p, (0.4, -1.25, 0), 1.15, 2.2, 0, open_=True)
    for x, y in ((2.2, -1.9), (-1.3, -1.9)):
        p.rock((x, y, 0), (0.8, 0.8, 0.7), [RED, REDL], cut=0.2)


@builder("anvil")
def _(p, g, r):
    p.log((0, 0, 0), (0, 0, 2.0), 1.75, 1.6, n=10, pal=WOOD)
    p.rope_round((0, 0, 1.0), (0, 0, 1), 1.68, 3, n=10, th=0.13, h=0.28)
    for i in range(5):
        a = TAU * i / 5 + 0.3
        p.tube([(math.cos(a) * 1.4, math.sin(a) * 1.4, 0.7), (math.cos(a) * 1.9, math.sin(a) * 1.9, 0.02)], [0.5, 0.2], [WOOD[2], WOOD[0]], 5)
    c = [IRON]
    p.cb((0, 0, 2.35), (2.6, 1.7, 0.7), c, b=0.2)
    p.cb((0, 0, 3.05), (1.4, 1.0, 1.0), [IROND], b=0.15, taper=1.15)
    p.cb((0.2, 0, 4.0), (3.0, 1.5, 1.0), c, b=0.18, edge=1.4)
    p.cb((0.2, 0, 4.52), (2.7, 1.25, 0.12), [IRONL], b=0.04)
    p.tube([(-1.2, 0, 4.05), (-2.1, 0, 4.15), (-3.0, 0, 4.4)], [0.62, 0.42, 0.0], [IRON, IRON, IRONL], 6)
    p.cb((2.0, 0, 4.2), (0.8, 1.0, 0.5), c, b=0.12)
    with p.at(T(0.2, -0.1, 4.85) @ Rz(28)):
        p.beam((-0.4, 0, 0), (2.6, 0, 0.0), 0.26, 0.26, WOODL)
        p.cb((-0.5, 0, 0.05), (0.75, 1.5, 0.75), [IROND], b=0.14)


@builder("cauldron")
def _(p, g, r):
    for i in range(3):
        a = TAU * i / 3 + TAU * 0.25
        pole(p, (math.cos(a) * 4.3, math.sin(a) * 4.3, 0), (-math.cos(a) * 1.25, -math.sin(a) * 1.25, 11.6), 0.42, 1.3)
    p.rope_round((0, 0, 9.0), (0, 0, 1), 0.62, 3, th=0.16, h=0.32)
    p.log((0, 0, 8.9), (0, 0, 6.6), 0.13, n=5, pal=[IROND], cap=None)
    n = 10
    rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
    p.loft([rg(1.1, 2.1), rg(2.05, 2.8), rg(2.4, 3.9), rg(2.15, 4.9)], [IROND, IROND, IRON, IROND], caps=(True, False))
    p.loft([rg(2.55, 4.8), rg(2.55, 5.3)], [IRONL, IRONL], caps=(True, False))
    a, b = rg(2.55, 5.3), rg(2.0, 5.3)
    for i in range(n):
        j = (i + 1) % n
        p.poly([a[i], a[j], b[j], b[i]], IRONL, (0, 0, 1))
    p.poly(rg(2.05, 5.12), hx("#7A8A3A"), (0, 0, 1))
    for x, y, q in ((0.6, -0.5, 0.42), (-0.7, 0.3, 0.5), (0.2, 0.9, 0.34), (-0.4, -1.0, 0.3)):
        p.rock((x, y, 5.05), (q * 2, q * 2, q), [hx("#A0AF50")], cut=0.2)
    bone(p, (0.9, 0.6, 5.0), (1.7, 1.1, 6.3), 0.2)
    p.tube([(-2.4, 0, 5.1), (-1.6, 0, 6.3), (0, 0, 6.8), (1.6, 0, 6.3), (2.4, 0, 5.1)], [0.14] * 5, [IRON] * 5, 5)
    rng = random.Random(3)
    for i in range(9):
        t = TAU * i / 9
        p.cb((math.cos(t) * 2.5, math.sin(t) * 2.5, 0.5), (1.3, 1.5, 1.1), STONE, m=Rz(math.degrees(t)), b=0.28, jit=0.1, taper=0.8)
    coals(p, g, (0, 0, 0.12), 1.8, 10, 4, 0.7)
    for i in range(4):
        t = TAU * i / 4 + 0.4
        p.log((math.cos(t) * 2.0, math.sin(t) * 2.0, 0.4), (0, 0, 1.0 + rng.uniform(0, 0.2)), 0.3, n=6, pal=CHAR, cap=mul(CUT, 0.7))
    fire(g, (0, 0, 0.4), 1.5, 2.3, 8, 7)


@builder("wagon-burnt")
def _(p, g, r):
    ch = [CHAR[3], WOODD[0], WOOD[2], CHAR[1]]
    rng = random.Random(7)
    with p.at(T(0, 0, 0) @ Rx(-6) @ Ry(7)):                          # bed tilts to the lost wheel
        for y in (-2.0, 2.0):
            p.beam((-6.6, y, 2.2), (6.2, y, 2.2), 0.9, 0.9, ch, end=mul(CUT, 0.6))
        for i in range(8):
            if i == 5:
                continue
            p.cb((-5.6 + i * 1.55, rng.uniform(-0.2, 0.2), 2.85), (1.4, 5.8, 0.45), ch, b=0.1, var=0.16)
        for sg, m_ in ((-1, 6), (1, 7)):
            for i in range(m_):
                if (sg, i) in ((-1, 3), (1, 5)):
                    continue
                h = rng.uniform(1.4, 2.7)
                p.cb((-5.6 + i * 1.75, sg * 2.95, 3.0 + h / 2), (1.55, 0.42, h), ch, m=Rx(sg * -7), b=0.1, var=0.16, taper=(rng.uniform(0.5, 1.0), 1))
            p.beam((-6.2, sg * 3.2, 4.6), (1.0 if sg < 0 else 5.6, sg * 3.2, 4.6), 0.55, 0.6, ch, end=mul(CUT, 0.6))
        for i, (x, k) in enumerate(((-5.2, 1.0), (-1.6, 1.0), (2.2, 0.55))):         # bent cover hoops
            pts = [(x, -3.0, 3.0), (x, -3.2, 5.6), (x + 0.1, -1.8, 7.9), (x + 0.2, 0.2, 8.6), (x + 0.2, 1.9, 7.8), (x, 3.1, 5.6), (x, 3.0, 3.2)]
            pts = pts if k == 1 else pts[:4]
            p.tube(pts, [0.24] * len(pts), [CHAR[3]] * len(pts), 5)
        cl = [[V((-5.6 + 4.3 * k / 5, y, z - 0.25 * math.sin(k * math.pi / 5) - (0.5 * (k % 2) if j == 4 else 0))) for k in range(6)] for j, (y, z) in enumerate(((3.2, 5.3), (2.0, 7.9), (0.2, 8.75), (-1.9, 8.0), (-3.3, 5.9)))]
        p.sheet(cl, lambda i, j: mul(CREAM if j < 4 else CHAR[3], (0.62 + 0.14 * ((i * 2 + j) % 3)) * (0.9 if j < 4 else 1.5)), 0.14, back=lambda i, j: mul(LEATHERD, 0.6), out=V((0, 0, 1)))
    for x, y in ((-4.4, -3.9), (-4.4, 3.9), (4.0, 3.9)):
        wheel(p, T(x, y, 2.45) @ Rx(90), 2.15, 0.7, ch)
    p.log((-4.4, -3.8, 2.45), (-4.4, 3.8, 2.45), 0.32, n=6, pal=ch)
    p.log((4.0, -3.3, 1.2), (4.0, 3.8, 2.45), 0.32, n=6, pal=ch)
    wheel(p, T(5.4, -5.0, 0.55) @ Rx(-9) @ Ry(6), 2.15, 0.7, ch)       # lost wheel on the ground
    p.beam((6.0, 0.4, 1.8), (9.2, 1.0, 0.4), 0.7, 0.7, ch, end=mul(CUT, 0.6))
    crate(p, (-7.0, -4.8, 0), 2.2, 24, WOOD)
    p.cb((-1.0, -4.9, 0.25), (3.0, 0.8, 0.4), ch, m=Rz(16), b=0.1)
    for x, y, z, d in ((-2.6, -3.4, 4.2, (0.2, -1, 0.5)), (0.2, -3.3, 3.8, (-0.3, -1, 0.6)), (-5.0, -3.4, 4.0, (0.0, -1, 0.3)), (2.6, -5.6, 0, (0.3, -0.2, 1))):
        arrow(p, (x, y, z), d, 2.5)
    coals(p, g, (2.6, 0.2, 3.15), 1.7, 9, 5, 0.75)
    fire(g, (2.6, 0.3, 3.3), 0.95, 2.9, 5, 3)
    coals(p, g, (1.8, -4.6, 0.05), 1.0, 7, 6, 0.55)


@builder("catapult-broken")
def _(p, g, r):
    for sg in (-1, 1):
        p.beam((sg * 2.9, -7.6, 2.4), (sg * 2.9, 7.4, 2.4), 1.3, 1.6, WOOD, end=CUT, bev=0.24)
        p.beam((sg * 2.9, -3.6, 3.0), (sg * 2.9, 0.4, 9.2), 1.1, 1.1, WOOD, end=CUT)
        if sg < 0:
            p.beam((sg * 2.9, 4.6, 3.0), (sg * 2.9, 0.4, 9.2), 1.1, 1.1, WOODL, end=CUT)
        else:                                                         # snapped strut
            p.beam((2.9, 4.6, 3.0), (3.1, 3.0, 5.6), 1.1, 1.1, WOODL)
            p.beam((4.6, 4.2, 0.5), (5.0, 0.2, 0.5), 1.0, 1.0, WOODL, end=CUT)
        p.rope_box((sg * 2.9, 0.4, 8.7), (0, 0, 1), 1.5, 1.5, 3, up=V((0, 1, 0)), th=0.22)
        for y in (-5.6, 5.2):
            if sg > 0 and y > 0:
                continue
            p.log((sg * 3.7, y, 1.75), (sg * 4.8, y, 1.75), 1.75, n=12, pal=WOOD)
            p.log((sg * 4.75, y, 1.75), (sg * 5.1, y, 1.75), 0.5, n=6, pal=[IRON], cap=IRONL)
        for y in (-6.6, 6.4):
            p.cb((sg * 2.9, y, 2.5), (1.6, 0.6, 1.9), [IROND], b=0.12)
    p.log((5.6, 7.4, 0.55), (6.0, 7.2, 1.6), 1.75, n=12, pal=WOOD)      # lost wheel
    for y in (-6.0, 0.4, 5.8):
        p.beam((-3.6, y, 2.4), (3.6, y, 2.4), 1.0, 1.1, WOODD, end=CUT)
    p.beam((-3.8, 0.4, 9.4), (3.8, 0.4, 9.4), 1.3, 1.3, WOODL, end=CUT)
    p.log((-2.6, -4.2, 3.2), (2.6, -4.2, 3.2), 0.85, n=8, pal=[mul(ROPE, 0.9)], cap=ROPE)
    for x in (-1.8, -0.9, 0.0, 0.9, 1.8):
        p.rope_round((x, -4.2, 3.2), (1, 0, 0), 0.86, 2, th=0.18, h=0.36)
    p.beam((0, -4.4, 3.4), (0.3, 0.2, 7.6), 1.15, 1.15, WOOD)             # stump of the arm
    for i in range(5):
        p.spike((0.3 + 0.35 * math.cos(i * 1.3), 0.1, 7.2 + 0.3 * math.sin(i * 1.3)), (0.4 + 0.5 * math.cos(i * 1.3), 0.9 + 0.3 * (i % 2), 8.4 + 0.4 * math.sin(i * 1.3)), 0.34, n=4, col=CUT)
    p.beam((-0.6, 2.4, 3.6), (-2.4, 9.2, 0.7), 1.0, 1.0, WOOD, end=CUT)   # broken arm with the bowl
    with p.at(T(-2.6, 9.8, 0.72) @ Rx(-24)):
        n = 8
        rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
        p.loft([rg(0.7, -0.5), rg(1.6, 0.3), rg(1.7, 0.9)], [IROND, IRON, IRONL], caps=(True, False))
        p.loft([rg(1.45, 0.9), rg(1.1, 0.1)], [IROND, IROND], caps=(False, True))
    for sg in (-1, 1):
        p.horn((sg * 2.9, -7.6, 2.8), (sg * 0.3, -1, 0.1), (0, -0.1, 1), 3.2, 0.55, segs=5, collar=True)
        p.tube([(sg * 2.6, 0.2, 8.6), (sg * 2.0, -1.4, 5.4), (sg * 1.4, -2.4, 3.4), (sg * 1.6, -3.0, 2.9)], [0.13] * 4, [ROPE] * 4, 5)
    for x, y, q in ((-5.0, -1.6, 1.7), (-5.2, 0.6, 1.4), (-4.3, -0.4, 1.3), (4.8, -8.0, 1.5)):
        p.rock((x, y, 0), (q * 1.05, q, q * 0.95), STONED, m=Rz(x * 30), cut=0.18, top=0.82)
    for x, y, d in ((-3.0, -7.9, (0.2, -0.8, 0.7)), (3.6, -2.2, (1, -0.3, 0.5))):
        arrow(p, (x, y, 2.8), d, 2.4)


@builder("debris-battle")
def _(p, g, r):
    rng = random.Random(12)
    for i in range(11):
        a = TAU * i / 11 + rng.uniform(-0.2, 0.2)
        q = rng.uniform(2.6, 6.2)
        arrow(p, (math.cos(a) * q, math.sin(a) * q * 0.85, 0), (rng.uniform(-0.45, 0.15), rng.uniform(-0.45, 0.05), 1), rng.uniform(2.2, 2.9))
    spear(p, (4.2, 1.8, 0.0), (5.9, 2.9, 6.3), 0.2, 1.4)
    p.log((-5.4, 2.6, 0), (-4.7, 3.0, 4.6), 0.2, n=6, pal=WOODL)
    cleaver(p, T(-1.6, 0.6, 5.0) @ Ry(168) @ Rz(10), 5.4)
    axe(p, T(1.9, -2.6, 3.8) @ Ry(150) @ Rz(-20), 4.4)
    shield(p, T(-3.9, -2.4, 0.55) @ Rx(14) @ Ry(-8), 1.75)
    shield(p, T(3.6, -0.4, 0.35) @ Rx(-6) @ Rz(40), 1.7, broken=True, col=WOODL[0])
    shield(p, T(0.6, 4.2, 1.35) @ Rx(68) @ Rz(15), 1.5, col=WOOD[1])
    # dented helmet
    with p.at(T(1.0, 0.8, 0.2) @ Ry(-24)):
        n = 8
        rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
        p.loft([rg(1.0, 0.1), rg(1.0, 0.8), rg(0.65, 1.4), rg(0.15, 1.7)], [IROND, IRON, IRON, IRONL])
        for sg in (-1, 1):
            p.horn((sg * 0.85, 0, 0.8), (sg, 0, 0.2), (0, 0, 1), 1.5, 0.28, segs=4)
    for x, y, t, w in ((-1.6, -4.6, 20, 3.4), (5.2, -4.0, 70, 2.8), (-5.6, 0.0, 100, 3.0), (2.6, 2.6, 35, 2.4), (-2.6, 4.8, -20, 3.0)):
        p.cb((x, y, 0.22), (w, 0.75, 0.36), [CHAR[3], WOODD[0], WOOD[2]], m=Rz(t) @ Ry(3), b=0.1, var=0.12)
    grid = [[V((-6.6 + 0.9 * k + 0.2 * i, -4.9 + 1.0 * i + 0.15 * (k % 2), 0.22 + 0.18 * ((i + k) % 2))) for k in range(4)] for i in range(4)]
    p.sheet(grid, lambda i, j: mul(RED, 0.8 + 0.1 * ((i + j) % 3)), 0.12, out=V((0, 0, 1)))
    prism(p, [(math.cos(TAU * i / 9) * 3.0 * rng.uniform(0.8, 1.1) + 0.4, math.sin(TAU * i / 9) * 2.3 * rng.uniform(0.8, 1.1) - 1.4) for i in range(9)], 0.0, 0.10, CHAR, bev=0.05)
    pebbles(p, 9, (-6, 6, -5, 5), STONE, 4, (0.5, 1.0))
    bone(p, (4.6, -2.6, 0.3), (5.8, -2.2, 0.3), 0.22)


# ================================================================ lava (port profile of feat/robelior-mountains: bed z 0.6, half width 6.2)
LAVA_LAYERS = ((("#A8200A", "#D93C0E", "#F25A14"), 1.00, 1.10, 1.0), (("#F2651A", "#FF8618", "#FFA826"), 0.70, 1.45, 0.9), (("#FFBE2C", "#FFE156", "#FFF0A8"), 0.38, 1.80, 0.8))
LAVA_T = (-1.0, -0.8, -0.45, 0.0, 0.45, 0.8, 1.0)


def lava_flow(g, ctrl, seed, spacing=2.4, open0=True, open1=True):
    """Three nested ribbons (dark red rim, orange body, amber core) along ctrl = (x, y, half width). At an open end the cross-section equals the port
    of ENV-610 / 672 / 673 / 674, elsewhere the edge wobbles."""
    rng = random.Random(seed)
    pts = []
    for (x0, y0, w0), (x1, y1, w1) in zip(ctrl, ctrl[1:]):
        n = max(1, round(math.hypot(x1 - x0, y1 - y0) / spacing))
        pts += [(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, w0 + (w1 - w0) * i / n) for i in range(n)]
    pts.append(ctrl[-1])
    N = len(pts)
    ph = rng.uniform(0, 6)
    for pal, wf, hh, tend in LAVA_LAYERS:
        cols = [hx(c) for c in pal]
        rows = []
        for i, (x, y, w) in enumerate(pts):
            a, b = pts[max(0, i - 1)], pts[min(N - 1, i + 1)]
            d = V((b[0] - a[0], b[1] - a[1], 0)).normalized()
            rt = V((d.y, -d.x, 0))
            e = min(1.0, i / 2 if open0 else 1.0, (N - 1 - i) / 2 if open1 else 1.0)
            row = []
            for t in LAVA_T:
                q = w * wf * (tend + (e * 0.12 * math.sin(1.7 * i + ph + 2 * t) if abs(t) > 0.5 else 0))
                z = LAY.LAVA_BED + hh * (0.34 + 0.66 * (1 - abs(t) ** 2.4)) + e * rng.uniform(-0.09, 0.09) * hh * (0.3 if abs(t) == 1 else 1)
                row.append(V((x, y, z)) + rt * (t * q))
            rows.append(row)
        for i in range(N - 1):
            for k in range(6):
                q = [rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k]]
                c = rng.choice(cols)
                g.poly(q, [mul(c, rng.uniform(0.94, 1.04)) for _ in q], (0, 0, 1))
            for k, s_ in ((0, -1), (6, 1)):
                a, b = rows[i][k], rows[i + 1][k]
                out = (rows[i][k] - rows[i][3])
                g.poly([a, b, V((b.x, b.y, LAY.LAVA_BED - 0.05)), V((a.x, a.y, LAY.LAVA_BED - 0.05))], cols[0], out)
        for i, on in ((0, open0), (N - 1, open1)):
            r_ = rows[i]
            out = V(r_[3]) - V(rows[1 if i == 0 else N - 2][3])
            g.poly([V((r_[0].x, r_[0].y, LAY.LAVA_BED - 0.05))] + r_ + [V((r_[6].x, r_[6].y, LAY.LAVA_BED - 0.05))], cols[0], V((out.x, out.y, 0)))


def crust(p, x, y, z, w, d, seed, pal=CHAR, th=0.7):
    rng = random.Random(seed)
    n = 7
    a0 = rng.uniform(0, 1)
    prism(p, [(x + math.cos(TAU * i / n + a0) * w / 2 * rng.uniform(0.8, 1.1), y + math.sin(TAU * i / n + a0) * d / 2 * rng.uniform(0.8, 1.1)) for i in range(n)], z - th, z, pal, bev=0.2, ztilt=0.08)


def lava_banks(p, spots, seed, clamp):
    """Boulders of dark basalt; clamp(v) keeps every corner out of the channel and inside the footprint."""
    rng = random.Random(seed)
    for x, y, w, d, h in spots:
        pts = []
        t = rng.uniform(-0.2, 0.2)
        for sx in (-1, 1):
            for sy in (-1, 1):
                for f, k in ((0.0, 1.0), (0.45, rng.uniform(0.92, 1.04)), (1.0, rng.uniform(0.62, 0.82))):
                    a, b = sx * w / 2 * k * rng.uniform(0.92, 1.04), sy * d / 2 * k * rng.uniform(0.92, 1.04)
                    pts.append(clamp(V((x + a * math.cos(t) - b * math.sin(t), y + a * math.sin(t) + b * math.cos(t), h * f * (rng.uniform(0.9, 1.0) if f == 1 else 1)))))
        pts.append(clamp(V((x + rng.uniform(-0.2, 0.2) * w, y + rng.uniform(-0.2, 0.2) * d, h * 1.04))))
        p.hull(pts, BASALT if rng.random() < 0.6 else STONED[2:3] + BASALT[3:4], var=0.12)


@builder("lava-tee")
def _(p, g, r):
    p.cb((0, 0, 0.3), (32, 32, 0.6), [BASALT[2]], b=0.05)
    lava_flow(g, [(0, -16.3, 6.2), (0, 16.3, 6.2)], 3)
    lava_flow(g, [(0.5, 0, 4.6), (6.5, 0, 6.6), (16.3, 0, 6.2)], 5, open0=False)
    cl = lambda v: V((max(-16, min(-7.2, v.x)), max(-16, min(16, v.y)), max(0, v.z)))  # noqa: E731
    lava_banks(p, [(-11.2, -12.4, 8.6, 8.0, 8.0), (-11.4, -4.6, 8.8, 8.6, 9.6), (-11.0, 3.8, 8.4, 8.6, 7.4), (-11.4, 11.8, 9.0, 9.0, 9.0), (-14.0, -8.4, 4.4, 5.0, 4.4), (-14.2, 7.6, 4.2, 5.4, 4.8), (-13.8, 0, 4.6, 5.0, 5.2)], 7, cl)
    for sg in (-1, 1):
        cr = lambda v, sg=sg: V((max(7.2, min(16, v.x)), max(7.2, min(16, v.y * sg)) * sg, max(0, v.z)))  # noqa: E731
        lava_banks(p, [(11.0, sg * 11.0, 7.4, 7.6, 9.6), (9.6, sg * 14.0, 5.4, 5.2, 6.2), (14.0, sg * 9.6, 5.2, 5.4, 6.0), (14.0, sg * 14.0, 4.8, 4.8, 4.6)], 17 + sg, cr)
    for x, y, w, d, s_ in ((-2.2, -11.4, 3.6, 3.0, 1), (2.0, -6.4, 2.8, 3.4, 2), (-1.4, 1.2, 3.8, 3.2, 3), (1.8, 9.2, 3.2, 3.6, 4), (-2.6, 12.6, 2.6, 2.4, 5), (9.2, -1.6, 3.0, 2.8, 6), (12.6, 1.8, 3.0, 2.6, 7)):
        crust(p, x, y, 2.6, w, d, s_)
    pebbles(p, 8, (-15, -8, -14, 14), BASALT, 8, (0.8, 1.6), 0.5)


@builder("lava-crust-end")
def _(p, g, r):
    p.cb((0, 0, 0.3), (30, 16, 0.6), [BASALT[2]], b=0.05)
    lava_flow(g, [(0, 8.3, 6.2), (0, 2.0, 6.4), (0.3, -3.5, 6.8)], 6, open1=False)
    # glowing bed under the plates of the cooled tongue
    n, m_ = 12, 6
    rng = random.Random(5)
    pal = [G_RIM, G_RED, G_ORANGE, G_ORANGE, G_AMBER]
    c = {(i, j): rng.choice(pal) for i in range(n + 1) for j in range(m_ + 1)}
    q_ = lambda i, j: (-10.8 + 21.6 * i / n, -6.6 + 7.0 * j / m_, 1.35 + 1.0 * math.sin(math.pi * i / n) * math.sin(math.pi * min(0.8, 0.25 + j / m_)))  # noqa: E731
    for i in range(n):
        for j in range(m_):
            ks = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            g.poly([q_(*k) for k in ks], [c[k] for k in ks], (0, 0, 1))
    for i in range(6):
        for j in range(3):
            x, y = -9.2 + i * 3.7 + (0.9 if j % 2 else 0), -6.0 + j * 2.5
            z = 1.75 + 1.25 * math.sin(math.pi * (x + 10.8) / 21.6 if abs(x) < 10.8 else 0) * (0.72 + 0.2 * j) + rng.uniform(-0.15, 0.2)
            crust(p, x, y, z, 3.9, 2.75, 10 * i + j, th=1.3)
    for x, y, w, d, s_ in ((-2.6, 3.8, 3.4, 2.8, 71), (2.4, 2.4, 3.2, 3.0, 72), (0.2, 5.8, 2.6, 2.2, 73)):
        crust(p, x, y, 2.6, w, d, s_)
    for sg in (-1, 1):
        cl = lambda v, sg=sg: V((max(7.2, min(15.4, v.x * sg)) * sg, max(-8, min(8, v.y)), max(0, v.z)))  # noqa: E731
        lava_banks(p, [(sg * 10.6, 5.2, 7.0, 6.4, 6.2), (sg * 13.2, 1.0, 4.6, 5.6, 4.4), (sg * 13.0, -4.2, 4.2, 5.0, 3.0)], 31 + sg, cl)
    lava_banks(p, [(-7.4, -6.9, 5.4, 2.4, 2.6), (-1.6, -7.0, 6.0, 2.4, 2.2), (4.6, -6.9, 6.0, 2.4, 2.8), (9.6, -6.6, 4.6, 2.8, 2.2)], 41, lambda v: V((v.x, max(-8.2, min(-5.8, v.y)), max(0, v.z))))


# ================================================================ toy versions of the old env-ashlands-* and env-surprise-orc-* models
OBS = [hx(c) for c in ("#322C40", "#3B344C", "#29243A", "#463E5A")]
ASHL = [hx(c) for c in ("#A39A90", "#AFA69B", "#978E85")]
STRAW, SCORCH = hx("#A98A4E"), hx("#3A2C22")


def chain(p, a, b, s=0.62):
    """Iron chain of alternating flat links."""
    a, b = V(a), V(b)
    n = max(2, round((b - a).length / (s * 0.82)))
    m = frame(a, b)
    ln = (b - a).length / n
    for i in range(n):
        with p.at(m @ T(0, 0, ln * (i + 0.5)) @ Rz(90 * (i % 2))):
            p.cb((0, 0, 0), (s * 0.62, s * 0.26, ln * 1.18), [IROND, IRON], b=0.06)


def ember(g, pts, out, core=0.5):
    """Glowing opening: dark red rim, orange body, small amber core (never one flat tone)."""
    pts = [V(q) for q in pts]
    c = sum(pts, V()) / len(pts)
    mid = [c.lerp(q, core) for q in pts]
    for i in range(len(pts)):
        j = (i + 1) % len(pts)
        g.poly([c, mid[i], mid[j]], [G_AMBER, G_ORANGE, G_ORANGE], out)
        g.poly([mid[i], pts[i], pts[j], mid[j]], [G_ORANGE, G_RIM, G_RIM, G_ORANGE], out)


def seam(g, pts, w, n):
    """Glowing crack along pts on a surface with normal n (one or one per point): orange middle, dark red edges, pointed ends."""
    pts = [V(q) for q in pts]
    ns = [V(q).normalized() for q in n] if isinstance(n, list) else [V(n).normalized()] * len(pts)
    N = len(pts)
    row = []
    for i, q in enumerate(pts):
        d = (pts[min(N - 1, i + 1)] - pts[max(0, i - 1)]).normalized()
        k = w * (0.12 if i in (0, N - 1) else (1.0 if i % 2 else 0.7))
        s_ = ns[i].cross(d).normalized() * k
        row.append((q - s_, q + ns[i] * 0.06, q + s_))
    for i in range(N - 1):
        a, b = row[i], row[i + 1]
        for x, y in ((0, 1), (1, 2)):
            cc = lambda t: G_RIM if t != 1 else (G_AMBER if 0 < i < N - 2 else G_ORANGE)  # noqa: E731, B023
            g.poly([a[x], a[y], b[y], b[x]], [cc(x), cc(y), cc(y), cc(x)], ns[i])


def needle(p, prof, n, pal, seed, jit=0.10, var=0.13):
    """Faceted crooked solid through prof = (z, radius, x, y); radius 0 closes to a point. Returns the point rings."""
    rng = random.Random(seed)
    st = rng.uniform(0, TAU)
    rings = []
    for z, r_, x, y in prof:
        rings.append([V((x + math.cos(st + TAU * i / n) * r_ * rng.uniform(1 - jit, 1 + jit), y + math.sin(st + TAU * i / n) * r_ * rng.uniform(1 - jit, 1 + jit), z)) for i in range(n)])
    tone = [rng.choice((0.82, 0.96, 1.10, 1.26)) for _ in range(n)]
    base = p.pick(pal, 0.03)
    for l_, (a, b) in enumerate(zip(rings, rings[1:])):
        c = V((prof[l_][2] + prof[l_ + 1][2], prof[l_][3] + prof[l_ + 1][3], 0)) / 2
        for i in range(n):
            j = (i + 1) % n
            o = (a[i] + a[j] + b[i] + b[j]) / 4 - c
            o.z = (a[i] - a[j]).length * 0.02
            if prof[l_ + 1][1] < 1e-4:
                p.poly([a[i], a[j], b[i]], mul(base, tone[i] * 1.1), o)
                continue
            for t in ((a[i], a[j], b[j]), (a[i], b[j], b[i])) if (i + l_) % 2 else ((a[i], a[j], b[i]), (a[j], b[j], b[i])):
                p.poly(t, mul(base, tone[i] * rng.uniform(1 - var, 1 + var)), o)
    if prof[-1][1] > 1e-4:
        p.poly(rings[-1], mul(base, 1.3), (0, 0, 1))
    p.poly(rings[0], mul(base, 0.6), (0, 0, -1))
    return rings


def face_mid(ring, i, off=0.10, axis=(0, 0)):
    q = (ring[i % len(ring)] + ring[(i + 1) % len(ring)]) / 2
    e = ring[(i + 1) % len(ring)] - ring[i % len(ring)]
    nn = V((e.y, -e.x, 0)).normalized()
    if nn.dot(V((q.x - axis[0], q.y - axis[1], 0))) < 0:
        nn = -nn
    return q + nn * off, nn


def shard(p, x, y, r, h, lean, pal=OBS, seed=1, n=5):
    """Obsidian blade: pentagonal, slightly bulged, bent towards its point."""
    lx, ly = lean
    return needle(p, [(0, r, x, y), (h * 0.34, r * 0.96, x + lx * 0.24, y + ly * 0.24), (h * 0.72, r * 0.56, x + lx * 0.62, y + ly * 0.62), (h, 0, x + lx, y + ly)], n, pal, seed, jit=0.10)


def ashcap(p, start, k=0.55, pal=ASHL):
    """Colour every upper face since index start like lying ash."""
    for i in range(start, len(p.faces)):
        q, cols = p.faces[i]
        nn = (q[1] - q[0]).cross(q[2] - q[0])
        if nn.length > 1e-6 and nn.normalized().z > k:
            c = p.pick(pal, 0.05)
            p.faces[i] = (q, [c] * len(q))


def clip_ground(p, z0=-0.2):
    """Cut everything below z0 (half buried pieces)."""
    out = []
    for q, cols in p.faces:
        if min(v.z for v in q) >= z0:
            out.append((q, cols))
            continue
        nq, nc = [], []
        for i, a in enumerate(q):
            b, ca, cb_ = q[(i + 1) % len(q)], cols[i], cols[(i + 1) % len(q)]
            if a.z >= z0:
                nq.append(a)
                nc.append(ca)
            if (a.z - z0) * (b.z - z0) < 0:
                t = (z0 - a.z) / (b.z - a.z)
                nq.append(a.lerp(b, t))
                nc.append(mix(ca, cb_, t))
        if len(nq) > 2:
            for i in range(1, len(nq) - 1):
                if (nq[i] - nq[0]).cross(nq[i + 1] - nq[0]).length > 1e-5:
                    out.append(([nq[0], nq[i], nq[i + 1]], [nc[0], nc[i], nc[i + 1]]))
    p.faces = out


def hexcol(p, x, y, r, h, lean=(0.0, 0.0), pal=STONED, seed=1, z0=0.0, drum=4.6):
    """Basalt column of cracked hexagonal drums with a pale slanted cut top."""
    rng = random.Random(seed)
    k = max(1, round(h / drum))
    cuts = [0.0] + sorted(h * (i + rng.uniform(-0.18, 0.18)) / k for i in range(1, k)) + [h]
    a0 = rng.uniform(-0.08, 0.08)
    for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
        f = (a + b) / 2 / h
        q = r * rng.uniform(0.95, 1.03)
        with p.at(T(x + lean[0] * f + rng.uniform(-0.12, 0.12), y + lean[1] * f + rng.uniform(-0.12, 0.12), z0) @ Rz(math.degrees(a0) + rng.uniform(-4, 4))):
            s0 = len(p.faces)
            prism(p, [(math.cos(TAU * j / 6) * q, math.sin(TAU * j / 6) * q) for j in range(6)], a - (0.05 if i else 0), b, pal, bev=0.24, ztilt=0.35 if i == k - 1 else 0.02)
            if i == k - 1:
                fs, cc = p.faces[s0]
                p.faces[s0] = (fs, [mul(c, 1.55) for c in cc])


def iron_band(p, h, z, w=1.0, t=0.42, studs=3):
    """Square iron band with studs round a tower of half width h."""
    for f in range(4):
        with p.at(Rz(90 * f)):
            p.cb((0, -h - t / 2 + 0.1, z), (2 * h + 2 * t, t, w), [IRON], b=0.1)
            for i in range(studs):
                x = -h * 0.8 + 1.6 * h * i / max(1, studs - 1)
                p.cb((x, -h - t - 0.05, z), (w * 0.5, 0.34, w * 0.5), [IRONL], b=0.1)


def tier(p, h, z0, z1, rows, seed, wide=(3.8, 5.8), faces=(0, 1, 2, 3), pal=STONED):
    """Square storey of basalt blocks, half width h."""
    p.cb((0, 0, (z0 + z1) / 2), (2 * h - 1.2, 2 * h - 1.2, z1 - z0), [MORTAR], b=0.02)
    for f in faces:
        with p.at(Rz(90 * f)):
            masonry(p, -h, h, z0, z1, -h, -h + 1.6, rows, wide, pal, seed=seed + f, jit=0.09, b=0.32, half=True, proud=0.3)


# ---------------------------------------------------------------- obsidian spire (three stacked modules)
@builder("spire-base")
def _(p, g, r):
    prof = [(0, 15.4, 0, 0.6), (5.5, 14.2, 0.3, 0.6), (12, 11.4, -0.4, 0.4), (18.5, 9.6, 0.5, 0.2), (25, 7.9, -0.2, 0), (32.2, 6.9, 0, 0)]
    rg = needle(p, prof, 11, BASALT, 5, jit=0.09, var=0.10)
    for k, (i0, i1) in ((1, (0, 3)), (4, (1, 5)), (6, (0, 2)), (9, (0, 4)), (10, (2, 5))):
        q = [face_mid(rg[i], k, 0.14) for i in range(i0, i1 + 1)]
        pts, ns = [], []
        for (a, na), (b, nb) in zip(q, q[1:]):
            pts += [a, a.lerp(b, 0.5) + V((-na.y, na.x, 0)) * 0.5]
            ns += [na, (na + nb).normalized()]
        seam(g, pts + [q[-1][0]], 0.62, ns + [q[-1][1]])
    rng = random.Random(8)
    for i in range(15):                                                  # rubble skirt
        a = TAU * i / 15 + rng.uniform(-0.1, 0.1)
        if abs(math.degrees(a) - 270) < 24:
            continue
        w = rng.uniform(4.4, 7.4)
        q = 15.6 + rng.uniform(-0.6, 1.0)
        p.rock((math.cos(a) * q, math.sin(a) * q * 1.08 + 0.4, 0), (w * 1.1, w, w * rng.uniform(0.7, 1.15)), BASALT if i % 3 else STONED, m=Rz(math.degrees(a)), cut=0.24)
    for i, (a, q, rr, h, l_) in enumerate(((35, 12.5, 2.2, 21, 3.4), (62, 13.6, 1.7, 14, 3.4), (118, 12.6, 2.3, 23, 3.0), (150, 13.8, 1.7, 13, 3.6), (196, 13.0, 2.1, 18, 3.6), (222, 14.4, 1.6, 11.5, 2.4), (318, 14.0, 1.8, 13.5, 2.8), (345, 12.8, 2.2, 19, 3.6), (90, 14.8, 1.8, 11, 3.6))):
        c, s_ = math.cos(math.radians(a)), math.sin(math.radians(a))
        shard(p, c * q, s_ * q, rr, h, (c * l_, s_ * l_), seed=20 + i)
    for i in range(7):                                                   # collar of small blades round the seat
        a = TAU * i / 7 + 0.3
        needle(p, [(27, 1.5, math.cos(a) * 7.0, math.sin(a) * 7.0), (31.5, 1.15, math.cos(a) * 7.8, math.sin(a) * 7.8), (33.6 + 2.2 * (i % 2), 0, math.cos(a) * 8.4, math.sin(a) * 8.4)], 5, OBS, 40 + i)
    # hearth
    for sg in (-1, 1):
        for z, w in ((1.7, 3.4), (4.9, 3.0), (7.7, 2.8)):
            p.cb((sg * 4.0, -17.2, z), (2.8, 5.8, w), STONED, m=Rz(sg * 3), b=0.4, jit=0.12)
        p.horn((sg * 4.6, -19.4, 9.4), (sg * 0.9, -0.4, 0.3), (sg * -0.2, -0.1, 1), 5.6, 0.8, segs=6, collar=True)
    p.cb((0, -17.2, 10.2), (11.4, 6.0, 2.4), STONED, b=0.45, jit=0.12)
    p.cb((0, -13.6, 4.6), (6, 1.0, 9), [BASALT[2]], b=0.05)
    p.cb((0, -17.0, 0.4), (6, 6, 0.8), [BASALT[2]], b=0.1)
    ember(g, [(-2.5, -14.15, 0.9), (2.5, -14.15, 0.9), (2.5, -14.15, 5.4), (0, -14.15, 7.8), (-2.5, -14.15, 5.4)], (0, -1, 0), 0.42)
    coals(p, g, (0, -16.8, 0.85), 2.3, 12, 4, 1.0)
    fire(g, (0, -16.2, 1.0), 1.7, 5.6, 7, 6)
    for x in (-1.8, -0.6, 0.6, 1.8):
        p.beam((x, -19.6, 0.2), (x, -19.6, 9.2), 0.4, 0.4, [IROND], up=V((0, 1, 0)))
    for z in (3.0, 6.4):
        p.beam((-3.0, -19.7, z), (3.0, -19.7, z), 0.44, 0.5, [IRON])
    skull(p, T(0, -20.4, 11.2), 1.35, horns=2.4, jaw=False, tusk=1.2)
    for x, y, h in ((-11.4, -18.8, 9.4), (11.6, -18.2, 8.4)):
        p.beam((x, y, 0), (x, y, h), 0.9, 0.9, WOOD, up=V((0, 1, 0)))
        p.rope_box((x, y, h * 0.6), (0, 0, 1), 0.9, 0.9, 3, up=V((0, 1, 0)))
        skull(p, T(x, y - 0.3, h + 0.9), 0.9, horns=1.8, jaw=False)
        for k in range(3):
            p.rock((x + (k - 1) * 1.1, y + 0.5 * (k % 2) - 0.2, 0), (1.5, 1.4, 1.2), STONED, m=Rz(50 * k))


@builder("spire-shaft")
def _(p, g, r):
    prof = [(0, 6.3, 0, 0), (6, 5.7, 1.0, 0.3), (12.5, 5.5, -1.1, -0.4), (18, 4.5, -1.5, 0.3), (25, 5.0, 1.0, 0.6), (31.5, 4.2, 1.6, -0.2), (38.5, 4.2, -0.5, -0.4), (48.05, 3.8, 0, 0)]
    rg = needle(p, prof, 8, OBS, 11, jit=0.10, var=0.12)
    for k, i0, i1 in ((5, 0, 3), (6, 3, 6), (1, 1, 4), (3, 3, 7), (7, 4, 7)):
        q = [face_mid(rg[i], k, 0.12, (prof[i][2], prof[i][3])) for i in range(i0, i1 + 1)]
        pts, ns = [], []
        for (a, na), (b, nb) in zip(q, q[1:]):
            pts += [a, a.lerp(b, 0.5) + V((-na.y, na.x, 0)) * 0.35 + na * 0.1]
            ns += [na, (na + nb).normalized()]
        seam(g, pts + [q[-1][0]], 0.42, ns + [q[-1][1]])
    for i, (z, a, h, out) in enumerate(((2, 20, 13, 4.2), (1, 160, 16, 4.0), (0.5, 265, 11, 3.0), (1, 80, 9, 2.6), (14, 200, 12, 3.6), (17, 345, 13, 4.2), (20, 90, 9, 2.8), (28, 175, 11, 3.6), (30, 30, 10, 3.4), (33, 280, 9, 2.6))):
        c, s_ = math.cos(math.radians(a)), math.sin(math.radians(a))
        q = 4.6 - z * 0.05
        needle(p, [(z, 1.3, c * (q - 1.0), s_ * (q - 1.0)), (z + h * 0.35, 1.5, c * (q + out * 0.4), s_ * (q + out * 0.4)), (z + h, 0, c * (q + out), s_ * (q + out))], 5, OBS, 60 + i)
    for z, rr, x, y in ((9.0, 6.3, 0.0, 0.0), (28.0, 5.4, 1.3, 0.3), (43.5, 4.6, -0.2, -0.2)):                 # iron bands
        n = 8
        for i in range(n):
            a, b = TAU * (i + 0.5) / n, TAU * (i + 1.5) / n
            A_, B_ = V((x + math.cos(a) * rr, y + math.sin(a) * rr, z)), V((x + math.cos(b) * rr, y + math.sin(b) * rr, z))
            p.beam(A_, B_, 0.5, 1.5, [IRON])
            if i % 2:
                m_ = (A_ + B_) / 2
                o = (m_ - V((x, y, z))).normalized()
                p.spike(m_, m_ + o * 2.4 + V((0, 0, 0.8)), 0.42, n=4, col=IRONL)
    chain(p, (5.6, -3.4, 27.8), (4.6, -5.0, 9.4), 0.9)
    chain(p, (-4.0, -3.6, 27.8), (-4.6, -4.6, 9.4), 0.9)
    clip_ground(p, -0.05)


@builder("spire-crown")
def _(p, g, r):
    needle(p, [(0, 3.5, 0, 0), (4, 3.0, 0.4, 0), (8.6, 3.6, 0, 0), (10.4, 4.6, 0, 0)], 8, OBS, 13, jit=0.06)
    H = 8.2
    for f in range(4):
        with p.at(Rz(90 * f)):
            p.beam((-2.2, -2.4, 2.6), (-6.6, -7.2, 10.6), 1.0, 1.1, WOOD)
            p.beam((2.0, -3.0, 4.2), (3.4, -7.6, 10.6), 0.8, 0.9, WOODD)
            p.beam((-H - 1.6, -H, 10.9 + 0.5 * (f % 2)), (H + 1.6, -H, 10.9 + 0.5 * (f % 2)), 1.2, 1.3, WOOD, end=CUT)
            boards(p, (-H + 0.3, -H - 0.4, 11.8), (H - 0.3, -H - 0.4, 11.8), (H - 0.3, -H - 0.4, 14.0), (-H + 0.3, -H - 0.4, 14.0), 7, (0, -1, 0), WOOD, lip=0.2)
            p.poly([(-H, -H + 0.1, 11.6), (H, -H + 0.1, 11.6), (H, -H + 0.1, 14.0), (-H, -H + 0.1, 14.0)], WOODD[0], (0, 1, 0))
            p.cb((0, -H - 0.2, 14.2), (2 * H + 0.4, 0.8, 0.6), [IRON], b=0.12)
            for x in (-4.4, 0.0, 4.4):
                p.cb((x, -H - 0.75, 12.8), (0.9, 0.3, 2.6), [IROND], b=0.08)
            p.beam((-H, -H, 9.6), (-H, -H, 15.4), 1.5, 1.5, WOODL, up=V((0, 1, 0)), end=CUT)
            p.rope_box((-H, -H, 13.0), (0, 0, 1), 1.5, 1.5, 3, up=V((0, 1, 0)))
            chain(p, (-H, -H - 0.9, 10.2), (-H + 0.3, -H - 0.7, 5.2), 0.8)
    p.cb((0, 0, 11.3), (2 * H + 0.6, 2 * H + 0.6, 0.8), WOODD, b=0.1)
    boards(p, (-H, -H, 11.75), (H, -H, 11.75), (H, H, 11.75), (-H, H, 11.75), 10, (0, 0, 1), WOOD)
    # claws
    for i in range(6):
        a = TAU * i / 6 + math.radians(30)
        c, s_ = math.cos(a), math.sin(a)
        h = (33.5, 36.3, 32.4, 35.4, 34.2, 36.0)[i]
        needle(p, [(11.4, 1.7, c * 6.4, s_ * 6.4), (17.5, 1.7, c * 8.6, s_ * 8.6), (24, 1.35, c * 8.2, s_ * 8.2), (30, 0.8, c * 5.4, s_ * 5.4), (h, 0, c * 2.0, s_ * 2.0)], 5, OBS, 80 + i, jit=0.05)
        for z, q in ((14.2, 7.4), (19.5, 8.75)):
            with p.at(T(c * q, s_ * q, z) @ Rz(math.degrees(a))):
                p.cb((0, 0, 0), (3.7, 3.7, 0.8), [IRON], b=0.35)
        p.spike((c * 9.6, s_ * 9.6, 19.6), (c * 11.3, s_ * 11.3, 20.8), 0.42, n=4, col=IRONL)
    # crucible
    for i in range(8):
        a = TAU * i / 8
        p.cb((math.cos(a) * 3.0, math.sin(a) * 3.0, 12.9), (2.2, 2.0, 2.4), STONED, m=Rz(math.degrees(a)), b=0.3, jit=0.1, taper=0.86)
    bowl(p, g, (0, 0, 13.2), 3.5, 3.0, 11.0, 4)
    chain(p, (4.4, 3.4, 27.4), (2.6, 1.6, 17.0), 0.8)
    chain(p, (-4.6, 3.2, 27.4), (-2.6, 1.6, 17.0), 0.8)


# ---------------------------------------------------------------- rocks and ground
@builder("obsidian-shards")
def _(p, g, r):
    for i, (x, y, rr, h, lx, ly) in enumerate(((0.8, 0.6, 2.5, 18.4, 2.0, 0.6), (-1.6, 1.2, 2.2, 14.4, -2.2, 1.6), (-3.2, -1.2, 2.0, 11.0, -4.6, -1.0), (3.6, -0.6, 2.0, 12.4, 4.6, -1.4), (0.2, -2.8, 1.8, 8.6, -0.8, -4.0), (2.6, 3.0, 1.9, 10.2, 2.6, 4.2), (-1.4, 3.8, 1.6, 7.6, -2.0, 4.0), (3.2, -3.4, 1.3, 5.4, 2.4, -3.0), (-4.0, 2.2, 1.4, 6.0, -3.6, 2.0))):
        shard(p, x, y, rr, h, (lx, ly), seed=3 + i)
    rng = random.Random(4)
    for i in range(12):
        a = TAU * i / 12 + rng.uniform(-0.15, 0.15)
        w = rng.uniform(1.7, 3.2)
        q = rng.uniform(5.6, 7.6)
        p.rock((math.cos(a) * q, math.sin(a) * q * 1.1, 0), (w * 1.2, w, w * 0.72), STONED if i % 3 else BASALT, m=Rz(rng.uniform(0, 360)))
    for i in range(6):
        a = TAU * i / 6 + 0.4
        shard(p, math.cos(a) * 7.6, math.sin(a) * 8.6, 0.55, 1.9, (math.cos(a) * 0.7, math.sin(a) * 0.7), seed=30 + i, n=4)


@builder("basalt-columns")
def _(p, g, r):
    s = 3.35
    n = 0
    for u in range(-3, 4):
        for v in range(-2, 3):
            x, y = u * s * 0.87, (v + (0.5 if u % 2 else 0)) * s
            d = math.hypot(x + 0.6, y - 1.6)
            if d > 9.4:
                continue
            n += 1
            h = max(2.8, 23.0 - d * 2.35 + (1.8, -1.6, 0.6, -0.4, 1.2)[n % 5]) if d > 0.9 else 22.8
            hexcol(p, x, y, s * 0.555, h, (x * 0.05, y * 0.05), STONED if n % 4 else BASALT[1:2] + BASALT[3:], 10 + n)
    for x, y, h in ((-10.6, -3.8, 5.0), (-11.6, 3.0, 6.4), (11.0, 1.4, 5.8), (9.6, -5.6, 3.6), (2.0, 11.6, 4.6), (-5.0, 11.0, 6.2), (-4.4, -8.6, 3.4)):
        hexcol(p, x, y, 1.8, h, (x * 0.04, y * 0.04), STONED, int(x * 7) + 90)
    for (x, y, a, ln), k in zip(((6.0, -12.0, 24, 8.4), (-2.6, -13.6, -8, 5.0)), (1, 2)):                   # fallen column in two pieces
        with p.at(T(x, y, 1.72) @ Rz(a) @ Ry(90) @ Rz(30)):
            hexcol(p, 0, 0, 1.78, ln, pal=STONED, seed=70 + k, z0=-ln / 2, drum=4.0)
    rng = random.Random(6)
    for i in range(16):
        a = TAU * i / 16
        w = rng.uniform(1.0, 2.4)
        p.rock((math.cos(a) * rng.uniform(10, 13.4), math.sin(a) * rng.uniform(10.5, 14.4), 0), (w * 1.2, w, w * 0.7), STONED, m=Rz(40 * i))


@builder("ash-boulder")
def _(p, g, r):
    n = 15
    rng = random.Random(3)
    rings = [[V((math.cos(TAU * i / n) * q * rng.uniform(0.94, 1.04), math.sin(TAU * i / n) * q * 0.84 * rng.uniform(0.94, 1.04), z)) for i in range(n)] for q, z in ((9.4, 0.0), (8.6, 0.5), (6.6, 1.1))]
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            for t in ((a[i], a[j], b[j]), (a[i], b[j], b[i])):
                p.poly(t, p.pick(ASHL[2:] + ASH[3:], 0.05), (t[0].x, t[0].y, 8))
    p.poly(rings[-1], ASHL[2], (0, 0, 1))
    s0 = len(p.faces)
    with p.at(T(-0.6, 0.3, 0) @ Rz(14) @ Matrix.Diagonal((1.0, 0.86, 1.0, 1.0))):
        needle(p, [(0, 5.7, 0, 0), (2.3, 6.1, 0.1, 0), (4.4, 5.3, -0.3, 0.2), (6.3, 3.7, -0.5, 0.4), (7.4, 1.5, -0.4, 0.3)], 11, STONED, 31, jit=0.11, var=0.09)
    p.rock((3.4, -1.6, 0), (7.4, 6.4, 4.9), STONED, m=Rz(48), cut=0.22)
    p.rock((-4.4, -2.0, 0), (5.4, 5.0, 3.7), STONED, m=Rz(-20), cut=0.24)
    p.rock((1.0, 3.6, 0), (6.4, 4.4, 3.4), STONED, m=Rz(5), cut=0.24)
    p.rock((7.6, -4.6, 0.1), (3.6, 3.0, 2.1), STONED, m=Rz(30))
    p.rock((-7.6, 3.2, 0.1), (3.0, 2.8, 1.8), STONED, m=Rz(70))
    ashcap(p, s0, 0.50)
    s0 = len(p.faces)
    pebbles(p, 9, (-7.4, 7.4, -6, 6), STONED, 7, (0.6, 1.2), 0.35)
    ashcap(p, s0, 0.7)
    for x, y in ((5.2, 4.8), (-3.2, -6.0)):
        p.log((x, y, 0.9), (x + 2.4, y + 0.6, 1.1), 0.2, 0.12, n=5, pal=CHAR, cap=None)


@builder("lava-crust-rock")
def _(p, g, r):
    rng = random.Random(5)
    edge = lambda a: 1.0 + 0.10 * math.sin(2 * a + 0.6) + 0.06 * math.sin(5 * a)  # noqa: E731
    top = lambda x, y: 0.5 + 2.1 * max(0.0, 1 - (x / 10.4) ** 2 - (y / 8.0) ** 2) ** 0.6  # noqa: E731
    n = 22
    pal = (G_RIM, G_RED, G_ORANGE, G_ORANGE, G_AMBER)
    rr = [0.0, 0.35, 0.65, 0.92]
    pt = [[V((math.cos(TAU * i / n) * 9.8 * q * edge(TAU * i / n), math.sin(TAU * i / n) * 7.5 * q * edge(TAU * i / n), 0)) for i in range(n)] for q in rr]
    for ring in pt:
        for v in ring:
            v.z = top(v.x, v.y)
    col = [[rng.choice(pal) if k < 3 else G_RIM for _ in range(n)] for k in range(4)]
    for k in range(3):
        for i in range(n):
            j = (i + 1) % n
            g.poly([pt[k][i], pt[k][j], pt[k + 1][j], pt[k + 1][i]] if k else [pt[0][0], pt[1][j], pt[1][i]], [col[k][i], col[k][j], col[k + 1][j], col[k + 1][i]] if k else [G_ORANGE, col[1][j], col[1][i]], (0, 0, 1))
    outer = [V((v.x * 1.1, v.y * 1.1, 0)) for v in pt[3]]
    for i in range(n):
        j = (i + 1) % n
        p.poly([outer[i], outer[j], pt[3][j] + V((0, 0, 0.15)), pt[3][i] + V((0, 0, 0.15))], p.pick(BASALT, 0.1), (outer[i].x, outer[i].y, 6))
    # crust plates: jittered staggered grid, clipped to the hump
    for j in range(-2, 3):
        for i in range(-4, 5):
            x = i * 2.75 + (1.35 if j % 2 else 0) + rng.uniform(-0.25, 0.25)
            y = j * 2.9 + rng.uniform(-0.25, 0.25)
            a = math.atan2(y / 7.5, x / 9.8)
            if math.hypot(x / 9.8, y / 7.5) > 0.96 * edge(a):
                continue
            z = top(x, y)
            with p.at(T(x, y, z) @ Rx(y * 2.2 + rng.uniform(-3, 3)) @ Ry(x * 1.9 + rng.uniform(-3, 3))):
                m_ = 7
                a0 = rng.uniform(0, 1)
                prism(p, [(math.cos(TAU * k / m_ + a0) * 1.62 * rng.uniform(0.86, 1.08), math.sin(TAU * k / m_ + a0) * 1.62 * rng.uniform(0.86, 1.08)) for k in range(m_)], -0.5, 0.42 + rng.uniform(0, 0.35), CHAR if (i + j) % 3 else BASALT, bev=0.2, ztilt=0.1)
    for x, y, w, h, a in ((-8.2, -4.4, 4.8, 3.4, 20), (-9.2, 0.6, 3.2, 2.2, 60), (7.8, 5.0, 4.2, 2.8, 10), (9.2, -3.2, 3.0, 2.0, 40), (4.6, -6.8, 2.8, 1.7, 75), (-3.4, 6.8, 3.2, 1.9, 5)):
        s0 = len(p.faces)
        p.rock((x, y, 0), (w * 1.1, w * 0.86, h), BASALT, m=Rz(a), cut=0.24)
        ashcap(p, s0, 0.86, STONED)
    pebbles(p, 8, (-9.6, 9.6, -7.6, 7.6), BASALT, 9, (0.6, 1.2))


@builder("grass-scorched")
def _(p, g, r):
    rng = random.Random(9)
    n = 16
    edge = [rng.uniform(0.86, 1.04) for _ in range(n)]
    P_ = [[V((math.cos(TAU * i / n) * 8.9 * q * edge[i], math.sin(TAU * i / n) * 8.3 * q * edge[i], z + (rng.uniform(-0.05, 0.05) if q < 0.95 else 0))) for i in range(n)] for q, z in ((1.0, 0.0), (0.93, 0.2), (0.62, 0.30), (0.3, 0.34))]
    burnt = [mix(ASHD, SCORCH, 0.5), SCORCH, mix(SCORCH, PATH[2], 0.35), CHAR[3]]
    for k in range(3):
        for i in range(n):
            j = (i + 1) % n
            for t in ((P_[k][i], P_[k][j], P_[k + 1][j]), (P_[k][i], P_[k + 1][j], P_[k + 1][i])):
                p.poly(t, p.pick([mix(PATH[2], SCORCH, 0.45)] if k == 0 else burnt, 0.10), (0, 0, 1))
    p.poly(P_[3], burnt[0], (0, 0, 1))
    for i in range(34):                                                  # tufts: thick outside, thin and black in the burnt middle
        a = rng.uniform(0, TAU)
        q = math.sqrt(rng.uniform(0.10, 0.86))
        x, y = math.cos(a) * 8.2 * q, math.sin(a) * 7.6 * q
        m_ = 7 if q > 0.6 else 4
        for k in range(m_):
            b = TAU * k / m_ + rng.uniform(-0.4, 0.4)
            h = rng.uniform(0.7, 1.6) * (1.0 if q > 0.6 else 0.6)
            w = rng.uniform(0.16, 0.26)
            o = V((math.cos(b), math.sin(b), 0))
            s_ = V((-o.y, o.x, 0))
            c = V((x, y, 0.2)) + o * 0.22
            tip = c + o * h * rng.uniform(0.35, 0.8) + V((0, 0, h))
            dark, lite = mul(CHAR[1], 1.1), (mix(STRAW, SCORCH, rng.uniform(0.0, 0.45)) if q > 0.6 else mix(CHAR[3], STRAW, 0.25))
            tri = [c - s_ * w, c + s_ * w, c - o * w * 1.2]
            for u in range(3):
                e, f = tri[u], tri[(u + 1) % 3]
                p.poly([e, f, tip], [dark, dark, lite], (e + f) / 2 - c)
    for x, y, a, ln in ((-2.6, -1.2, 25, 3.8), (1.8, 2.4, 110, 3.2), (3.4, -2.8, -30, 3.0), (-4.0, 3.0, 70, 2.6)):
        with p.at(T(x, y, 0.42) @ Rz(a)):
            p.log((-ln / 2, 0, 0), (ln / 2, 0, 0.25), 0.2, 0.11, n=5, pal=CHAR, cap=mul(CUT, 0.6), rings=False)
            p.log((ln * 0.1, 0, 0.05), (ln * 0.36, 0.8, 0.3), 0.11, 0.05, n=4, pal=CHAR, cap=None)
    pebbles(p, 9, (-6.4, 6.4, -6, 6), STONED, 5, (0.4, 0.8), 0.2)


# ---------------------------------------------------------------- camp and war props
@builder("pyre")
def _(p, g, r):
    ch = [CHAR[3], CHAR[1], WOODD[0], WOODD[2], CHAR[3]]
    z = 0.65
    for lay, (n, ln, sp) in enumerate(((5, 11.4, 2.3), (4, 10.4, 2.6), (4, 9.2, 2.2), (3, 8.0, 2.6))):
        for i in range(n):
            q = (i - (n - 1) / 2) * sp
            j = p.rng.uniform(-0.6, 0.6)
            if lay % 2:
                p.log((q, -ln / 2 + j, z), (q + j * 0.4, ln / 2 + j, z), 0.66, 0.60, n=7, pal=ch, cap=mul(CUT, 0.72))
            else:
                p.log((-ln / 2 + j, q, z), (ln / 2 + j, q + j * 0.4, z), 0.66, 0.60, n=7, pal=ch, cap=mul(CUT, 0.72))
        z += 1.12
    g.poly([(math.cos(TAU * i / 12) * 4.4, math.sin(TAU * i / 12) * 4.4, 0.14) for i in range(12)], [G_RIM if i % 2 else G_RED for i in range(12)], (0, 0, 1))
    coals(p, g, (0, 0, 2.2), 3.2, 16, 5, 1.1)
    coals(p, g, (0, 0, 4.2), 2.2, 10, 8, 0.8)
    p.beam((0, 0, 0.5), (0, 0, 11.0), 1.3, 1.3, WOODD, up=V((0, 1, 0)), bev=0.24)
    p.beam((-3.0, -0.2, 8.6), (3.0, -0.2, 8.6), 0.95, 0.95, WOOD, end=CUT)
    p.rope_box((0, -0.05, 8.6), (0.3, 0, 1), 1.4, 1.6, 4, up=V((0, 1, 0)))
    p.rope_box((0, 0, 6.2), (0, 0, 1), 1.3, 1.3, 3, up=V((0, 1, 0)))
    for sg in (-1, 1):
        p.horn((sg * 2.9, -0.2, 8.6), (sg, 0, 0.1), (0, 0, 1), 1.7, 0.34, segs=4, collar=True)
        chain(p, (sg * 2.2, -0.35, 8.1), (sg * 2.3, -0.35, 6.4), 0.5)
    skull(p, T(0, -0.5, 10.6), 0.95, horns=1.6, jaw=False)
    rng = random.Random(4)
    for i in range(11):
        a = TAU * i / 11 + rng.uniform(-0.1, 0.1)
        w = rng.uniform(1.5, 2.4)
        p.rock((math.cos(a) * 7.0, math.sin(a) * 7.0, 0), (w * 1.15, w, w * 0.78), STONE if i % 2 else STONED, m=Rz(math.degrees(a)), cut=0.22)
    for a in (40, 130, 215, 305):
        c, s_ = math.cos(math.radians(a)), math.sin(math.radians(a))
        p.log((c * 6.6, s_ * 6.6, 0.4), (c * 3.4, s_ * 3.4, 4.4), 0.42, 0.34, n=6, pal=ch, cap=mul(CUT, 0.7))


@builder("war-table")
def _(p, g, r):
    for i, y in enumerate((-1.86, -0.62, 0.62, 1.86)):
        p.cb((p.rng.uniform(-0.12, 0.12), y, 2.96), (9.0 + 0.3 * (i % 2), 1.2, 0.62), WOOD, b=0.13, jit=0.04, var=0.10, grain=True)
    for x in (-3.0, 3.0):
        p.beam((x, -2.4, 2.45), (x, 2.4, 2.45), 0.8, 0.5, WOODD, end=CUT)
        for sg in (-1, 1):
            p.beam((x, sg * 2.0, 0), (x, -sg * 0.7, 2.4), 0.62, 0.62, WOOD, end=CUT)
        p.rope_box((x, 0, 1.45), (1, 0, 0), 1.0, 0.9, 2, th=0.12, h=0.22)
    p.beam((-3.6, 0, 1.4), (3.6, 0, 1.4), 0.5, 0.6, WOODL, end=CUT)
    rng = random.Random(4)
    out = [(math.cos(TAU * i / 14) * 2.9 * rng.uniform(0.86, 1.08) - 0.5, math.sin(TAU * i / 14) * 1.75 * rng.uniform(0.86, 1.08)) for i in range(14)]
    prism(p, out, 3.27, 3.36, [LEATHER], bev=0.05)
    for a, b, c in (((-2.4, -0.6), (-1.2, 0.4), RED), ((-1.2, 0.4), (0.2, 0.1), RED), ((0.2, 0.1), (1.4, 0.9), RED), ((-1.6, -1.0), (0.6, -0.9), LEATHERD), ((0.6, -0.9), (1.5, -0.3), LEATHERD)):
        p.cb(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, 3.385), (math.dist(a, b), 0.13, 0.05), [c], m=Rz(math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))), b=0.01)
    for x, y, c in ((-2.3, 0.7, RED), (-0.2, 0.8, RED), (1.0, 0.2, IRON)):           # markers
        p.cb((x, y, 3.56), (0.42, 0.42, 0.4), [c], b=0.1, taper=0.6)
        p.spike((x, y, 3.7), (x, y, 4.2), 0.12, n=4)
    for x, y, a in ((2.7, -1.2, 40), (-3.6, -1.2, 160)):                              # daggers, one stuck in the wood
        with p.at(T(x, y, 3.38) @ Rz(a)):
            p.beam((-0.7, 0, 0), (0, 0, 0), 0.22, 0.2, [LEATHERD])
            p.cb((0.05, 0, 0.02), (0.14, 0.66, 0.2), [IROND], b=0.04)
            p.tube([(0.1, 0, 0), (0.9, 0, 0), (1.6, 0, 0)], [0.17, 0.2, 0], [IRON, IRONL, IRONL], 4)
    p.beam((0.5, -0.2, 4.6), (0.55, -0.25, 4.0), 0.22, 0.22, [LEATHERD])
    p.spike((0.55, -0.25, 4.05), (0.6, -0.3, 3.3), 0.16, n=4, col=IRONL)
    skull(p, T(3.5, 1.1, 3.86) @ Rz(-25), 0.36, jaw=False, tusk=0.8)
    p.log((-3.8, 1.2, 3.27), (-3.8, 1.2, 3.42), 0.5, n=8, pal=[IROND], cap=IRON, rings=False)
    p.log((-3.8, 1.2, 3.4), (-3.8, 1.2, 3.95), 0.24, 0.2, n=7, pal=[CREAM], cap=CREAM, rings=False)
    g.tube([(-3.8, 1.2, 3.95), (-3.8, 1.2, 4.2), (-3.75, 1.2, 4.62)], [0.07, 0.14, 0], [G_AMBER, G_ORANGE, G_RED], 5)
    for sg in (-1, 1):
        p.cb((sg * 5.55, 0, 1.45), (1.35, 4.9, 0.6), WOODL, b=0.14, jit=0.05, grain=True)
        for y in (-1.6, 1.6):
            p.log((sg * 5.55, y, 0), (sg * 5.55, y, 1.2), 0.5, n=7, pal=WOODD)


def slab_roof(p, w, h0, h1, y0, y1, seed, rows=3):
    """Gable roof of ragged hide strips along Y with a ridge log; eaves at x = +-w, z = h0, ridge at h1."""
    rng = random.Random(seed)
    for sg in (-1, 1):
        nn = V((sg * (h1 - h0), 0, w)).normalized()
        at = lambda t, y, off=0.0: V((sg * w * t, y, h1 + (h0 - h1) * t)) + nn * off  # noqa: E731, B023
        p.poly([at(0, y0), at(0, y1), at(1.0, y1), at(1.0, y0)], mul(LEATHERD, 0.7), -nn)
        for r_ in reversed(range(rows)):
            t0, t1 = r_ / rows, min(1.08, (r_ + 1) / rows + 0.09)
            y = y0
            while y < y1 - 0.1:
                d = rng.uniform(2.2, 3.6)
                d = y1 - y if y1 - y - d < 1.4 else d
                c = mul(rng.choice((RED, REDL, REDD, RED, LEATHER)), rng.uniform(0.86, 1.08))
                k = 0.16 + 0.14 * (rows - r_) + rng.uniform(0, 0.12)
                lo = [at(t1 + rng.uniform(-0.05, 0.05), y + 0.04, k), at(t1 + rng.uniform(0.0, 0.10), y + d * 0.5, k), at(t1 + rng.uniform(-0.05, 0.05), y + d - 0.04, k)]
                p.poly([at(max(0, t0 - 0.02), y + 0.04, k * 0.8), *lo, at(max(0, t0 - 0.02), y + d - 0.04, k * 0.8)], c, nn)
                for a, b in zip(lo, lo[1:]):
                    p.poly([a, b, b - nn * 0.3, a - nn * 0.3], mul(c, 1.16), (sg, 0, -0.4))
                p.poly([lo[0], lo[0] - nn * 0.28, at(t0, y + 0.04, 0)], mul(c, 0.7), (0, -1, 0))
                p.poly([lo[2], lo[2] - nn * 0.28, at(t0, y + d - 0.04, 0)], mul(c, 0.7), (0, 1, 0))
                y += d
        for y in (y0 - 0.1, y1 + 0.1):
            p.beam(at(-0.06, y, 0.1), at(1.10, y, 0.1), 0.6, 0.75, WOOD, up=nn, end=CUT)
    p.log((0, y0 - 1.0, h1 + 0.35), (0, y1 + 1.0, h1 + 0.35), 0.52, n=7, pal=WOODL)


def block_wheel(p, sg, x, y, r=1.9, w=1.1):
    """Solid timber wheel with iron rim plates and hub; axle along x."""
    p.log((sg * x, y, r * 0.985), (sg * (x + w), y, r * 0.985), r, n=12, pal=WOOD)
    p.log((sg * (x + w - 0.05), y, r), (sg * (x + w + 0.32), y, r), r * 0.32, n=6, pal=[IRON], cap=IRONL, rings=False)
    with p.at(T(sg * (x + w + 0.06), y, r)):
        p.cb((0, 0, 0), (0.16, r * 1.7, 0.42), [IROND], b=0.05)


@builder("siege-ram")
def _(p, g, r):
    for sg in (-1, 1):
        p.beam((sg * 3.5, -12.6, 2.9), (sg * 3.5, 14.8, 2.9), 1.3, 1.5, WOOD, end=CUT, bev=0.24)
        for y in (-9.4, 1.0, 11.4):
            block_wheel(p, sg, 4.2, y, 2.0, 1.05)
        for y in (-10.6, -2.6, 5.4, 13.4):
            p.beam((sg * 3.5, y, 3.4), (sg * 3.5, y, 10.0), 1.0, 1.0, WOOD, up=V((0, 1, 0)))
            p.rope_box((sg * 3.5, y, 8.4), (0, 0, 1), 1.0, 1.0, 3, up=V((0, 1, 0)), th=0.18)
        p.beam((sg * 3.5, -12.0, 9.9), (sg * 3.5, 14.6, 9.9), 0.9, 1.0, WOODD, end=CUT)
        for y in (-6.6, 9.4):
            p.beam((sg * 3.55, y - 3.2, 3.8), (sg * 3.55, y + 3.2, 9.4), 0.6, 0.7, WOODL)
        with p.at(T(sg * 4.35, 1.4, 6.4) @ Rz(90 * sg)):                    # shields on the flank
            for x, c in ((-5.6, RED), (3.0, WOODL[0])):
                shield(p, T(x, 0, 0) @ Rx(90), 1.55, col=c)
        p.horn((sg * 3.5, -12.8, 3.2), (sg * 0.4, -1, 0.1), (0, -0.2, 1), 3.0, 0.5, segs=5, collar=True)
    for y in (-12.0, -4.6, 6.0, 14.2):
        p.beam((-3.9, y, 2.9), (3.9, y, 2.9), 1.0, 1.1, WOODD)
    for y in (-10.6, -2.6, 5.4, 13.4):
        p.beam((-4.3, y, 10.0), (4.3, y, 10.0), 0.8, 0.8, WOOD, end=CUT)
    slab_roof(p, 4.7, 9.9, 13.1, -11.4, 14.2, 5)
    for y in (-9.6, -4.8, 0.0, 4.8, 9.6):
        p.spike((0, y, 13.2), (0, y - 0.3, 13.9 if abs(y) > 9 else 13.85), 0.3, n=5)
    # ram
    p.log((0, -14.0, 5.6), (0, 12.6, 5.6), 1.5, 1.35, n=10, pal=WOODL)
    for y in (-10.8, -6.6, -2.4, 1.8, 6.0, 10.2):
        p.rope_round((0, y, 5.6), (0, 1, 0), 1.45, 3 if y in (-6.6, 6.0) else 2, n=10, th=0.18, h=0.36)
    for y in (-6.6, 6.0):
        for sg in (-1, 1):
            p.log((sg * 1.35, y, 6.0), (sg * 2.6, y, 9.8), 0.16, n=5, pal=[ROPE], cap=None)
    # iron beast head
    c = [IRON, IROND]
    p.log((0, -14.4, 5.6), (0, -12.4, 5.6), 1.85, n=10, pal=[IROND], cap=IRON, rings=False)
    p.cb((0, -15.2, 5.7), (3.0, 2.4, 2.9), c, m=Rx(90), b=0.5, taper=(0.74, 0.7))
    p.cb((0, -16.6, 5.1), (1.8, 1.8, 1.7), c, b=0.36)
    p.spike((0, -17.2, 5.2), (0, -18.4, 5.1), 0.7, n=4, col=IRONL)
    for sg in (-1, 1):
        p.cb((sg * 0.85, -15.9, 6.6), (1.2, 1.0, 0.5), [IRONL], m=Ry(sg * -22), b=0.14)
        p.poly([(sg * 0.35, -16.38, 6.0), (sg * 1.05, -16.3, 6.35), (sg * 1.0, -16.3, 5.95)], hx("#2A1712"), (0, -1, 0), shade=False)
        p.horn((sg * 1.35, -14.6, 6.5), (sg, -0.2, 0.2), (sg * 0.05, -0.75, 0.8), 4.2, 0.62, segs=6, collar=True)
        p.horn((sg * 0.75, -16.9, 4.6), (sg * 0.4, -0.8, -0.1), (0, -0.2, 1), 1.6, 0.3, segs=4)


@builder("scaffold-lift")
def _(p, g, r):
    X, Y = 6.7, 5.0
    lv = (11.0, 21.5, 32.0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (X + 0.2), sy * (Y + 0.2), 1.1), (3.4, 3.2, 2.2), STONED, m=Rz(sx * sy * 6), b=0.4, jit=0.12, taper=0.84)
            p.beam((sx * X, sy * Y, 1.2), (sx * X, sy * Y, 34.2), 1.5, 1.5, WOOD, up=V((0, 1, 0)), bev=0.26, end=CUT)
            for z in (9.4, 19.8, 30.4):
                p.rope_box((sx * X, sy * Y, z), (0, 0, 1), 1.5, 1.5, 3, up=V((0, 1, 0)), th=0.24, h=0.4)
    for z in lv:
        for sy in (-1, 1):
            p.beam((-X - 1.7, sy * (Y + 0.95), z), (X + 1.7, sy * (Y + 0.95), z), 0.9, 1.2, WOODL if z == 21.5 else WOOD, end=CUT)
        for sx in (-1, 1):
            p.beam((sx * (X + 0.95), -Y - 1.6, z + 0.9), (sx * (X + 0.95), Y + 1.6, z + 0.9), 0.9, 1.0, WOOD, end=CUT)
    for sx in (-1, 1):                                                   # braces on the flanks only; front and back stay free
        for z0, z1 in ((2.4, 10.6), (12.6, 21.0), (23.2, 31.4)):
            p.beam((sx * (X + 0.3), -Y, z0), (sx * (X + 0.3), Y, z1), 0.6, 0.75, WOODD, up=V((1, 0, 0)))
            p.beam((sx * (X - 0.3), Y, z0), (sx * (X - 0.3), -Y, z1), 0.6, 0.75, WOODL, up=V((1, 0, 0)))
    for sy in (-1, 1):
        for sx in (-1, 1):
            p.beam((sx * X, sy * Y, 27.6), (sx * (X - 3.6), sy * Y, 31.6), 0.7, 0.8, WOODD)
    # head frame with the hoist wheel
    for sy in (-1, 1):
        p.beam((-1.9, sy * 1.7, 32.4), (0, sy * 1.7, 36.0), 0.9, 0.9, WOOD)
        p.beam((1.9, sy * 1.7, 32.4), (0, sy * 1.7, 36.0), 0.9, 0.9, WOOD)
    for x in (-1.9, 1.9):
        p.beam((x, -Y - 1.4, 32.5), (x, Y + 1.4, 32.5), 1.0, 1.0, WOODL, end=CUT)
    p.log((0, -2.6, 35.3), (0, 2.6, 35.3), 0.45, n=8, pal=[IRON], cap=IRONL, rings=False)
    wheel(p, T(0, 0, 35.3) @ Rx(90), 3.5, 0.9, WOOD, 6)
    for sg in (-1, 1):
        chain(p, (sg * 3.3, 0, 35.0), (sg * 3.3, 0, 21.4), 0.8)
        for sy in (-1, 1):
            p.log((sg * 3.3, 0, 21.4), (sg * 4.2, sy * 3.2, 16.2), 0.15, n=5, pal=[ROPE], cap=None)
        p.cb((sg * 3.3, 0, 21.3), (0.9, 0.9, 0.9), [IRON], b=0.2)
    # lift deck
    for i in range(6):
        p.cb((-3.9 + i * 1.56, 0, 15.75), (1.48, 7.0, 0.5), WOOD, b=0.1, var=0.1, jit=0.04)
    for y in (-2.6, 2.6):
        p.beam((-5.0, y, 15.1), (5.0, y, 15.1), 0.8, 0.8, WOODD, end=CUT)
    crate(p, (-2.0, 0.6, 16.0), 3.0, 8)
    barrel(p, (2.0, -0.8, 16.0), 1.25, 3.2)
    sack(p, (2.2, 1.9, 16.0), 1.0, 1.9)
    p.beam((-X - 1.0, -Y - 1.6, 30.2), (-X + 4.4, -Y - 1.6, 30.2), 0.6, 0.6, WOODL, end=CUT)
    banner(p, T(-X + 1.7, -Y - 1.75, 30.0), 4.2, 9.6, seed=6)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.horn((sx * X, sy * Y, 34.0), (sx * 0.6, sy * 0.5, 0.6), (sx * -0.1, 0, 1), 3.2, 0.6, segs=5, collar=True)
    p.log((-3.0, 5.0, 0.6), (3.4, 5.4, 0.6), 0.55, n=7, pal=WOODL)


@builder("obsidian-ring")
def _(p, g, r):
    rng = random.Random(6)
    for i in range(9):
        a = math.radians(90 + 40 * i)
        q = 14.4 + (0.6 if i % 2 else -0.4)
        h = (17.0, 12.6, 14.8, 11.6, 13.4, 13.0, 12.0, 15.4, 12.2)[i]
        with p.at(T(math.cos(a) * q, math.sin(a) * q, 0) @ Rz(math.degrees(a) + 90) @ Rx(6 + 2 * (i % 3))):
            needle(p, [(-0.6, 2.35, 0, 0), (h * 0.30, 2.2, 0.1, 0), (h * 0.68, 1.7, 0.25 * (-1) ** i, 0), (h * 0.86, 1.05, 0.5 * (-1) ** i, 0), (h, 0, 0.9 * (-1) ** i, 0)], 6, OBS, 100 + i, jit=0.07)
        for k in range(3):
            b = a + (k - 1) * 0.16
            w = rng.uniform(1.6, 2.6)
            p.rock((math.cos(b) * (q + 1.8 - 0.8 * (k % 2)), math.sin(b) * (q + 1.8 - 0.8 * (k % 2)), 0), (w * 1.2, w, w * 0.7), STONED if k else BASALT, m=Rz(70 * k + 20 * i))
        # seam from the pedestal to the stone, broken by the ground
        pts = [(math.cos(a + (0.05 if j % 2 else -0.04)) * d, math.sin(a + (0.05 if j % 2 else -0.04)) * d, 0.13) for j, d in enumerate((4.6, 6.2, 7.8, 9.4, 11.2))]
        seam(g, pts, 0.32, (0, 0, 1))
        for s_ in (-1, 1):
            x, y = math.cos(a + s_ * 0.2) * 9.2, math.sin(a + s_ * 0.2) * 9.2
            prism(p, [(x + math.cos(TAU * j / 7) * 2.0 * rng.uniform(0.8, 1.1), y + math.sin(TAU * j / 7) * 1.7 * rng.uniform(0.8, 1.1)) for j in range(7)], 0, 0.3, ASH if i % 2 else STONED, bev=0.12)
    for i in range(8):                                                   # pedestal
        a = TAU * i / 8
        p.cb((math.cos(a) * 2.9, math.sin(a) * 2.9, 1.0), (2.7, 2.6, 2.0), STONED, m=Rz(math.degrees(a)), b=0.36, jit=0.10, taper=0.88)
        p.cb((math.cos(a + 0.39) * 2.0, math.sin(a + 0.39) * 2.0, 2.7), (2.0, 1.9, 1.9), BASALT, m=Rz(math.degrees(a + 0.39)), b=0.3, jit=0.08, taper=0.84)
    p.log((0, 0, 0), (0, 0, 3.5), 1.9, n=8, pal=BASALT, cap=BASALT[3], rings=False)
    for i in range(5):                                                   # claws of dark glass round the core
        a = TAU * i / 5 + 0.3
        c, s_ = math.cos(a), math.sin(a)
        needle(p, [(3.0, 0.7, c * 1.9, s_ * 1.9), (6.2, 0.75, c * 2.6, s_ * 2.6), (9.6, 0, c * 1.5, s_ * 1.5)], 4, OBS, 130 + i, jit=0.04)
    st = [(3.4, 0.7), (5.4, 1.45), (8.0, 1.15)]
    k_ = 6
    rs = [[V((math.cos(TAU * i / k_) * q, math.sin(TAU * i / k_) * q, z)) for i in range(k_)] for z, q in st]
    cs = (G_RIM, G_RED, G_ORANGE)
    for l_ in range(2):
        for i in range(k_):
            j = (i + 1) % k_
            g.poly([rs[l_][i], rs[l_][j], rs[l_ + 1][j], rs[l_ + 1][i]], [mul(cs[l_], (0.70, 1.0, 0.85)[i % 3]), mul(cs[l_], (0.70, 1.0, 0.85)[i % 3]), mul(cs[l_ + 1], (0.74, 1.0, 0.88)[i % 3]), mul(cs[l_ + 1], (0.74, 1.0, 0.88)[i % 3])], rs[l_][i] + rs[l_][j])
    for i in range(k_):
        j = (i + 1) % k_
        g.poly([rs[2][i], rs[2][j], (0, 0, 10.6)], [G_ORANGE, G_RED if i % 2 else G_ORANGE, G_AMBER], rs[2][i] + rs[2][j])
    for a, q in ((15, 17.8), (100, 16.4), (190, 17.6), (262, 17.0), (330, 16.8)):
        shard(p, math.cos(math.radians(a)) * q, math.sin(math.radians(a)) * q * 0.94, 0.8, 2.6, (0.6, 0.3), seed=a, n=4)
    clip_ground(p, -0.05)


@builder("prison-cage")
def _(p, g, r):
    H = 4.45
    p.cb((0, 0, 0.9), (9.4, 9.4, 0.9), WOODD, b=0.1)
    boards(p, (-4.4, -4.4, 1.36), (4.4, -4.4, 1.36), (4.4, 4.4, 1.36), (-4.4, 4.4, 1.36), 7, (0, 0, 1), WOOD)
    for f in range(4):
        with p.at(Rz(90 * f)):
            p.beam((-H - 0.68, -H, 0.75 + 0.1 * (f % 2)), (H + 0.68, -H, 0.75 + 0.1 * (f % 2)), 1.2, 1.4, WOOD, end=CUT)
            p.beam((-H, -H, 0.4), (-H, -H, 12.4), 1.2, 1.2, WOOD, up=V((0, 1, 0)), bev=0.22)
            for z in (2.6, 10.4):
                p.rope_box((-H, -H, z), (0, 0, 1), 1.2, 1.2, 3, up=V((0, 1, 0)), th=0.2, h=0.34)
            p.beam((-H - 0.5, -H, 12.2), (H + 0.5, -H, 12.2), 1.0, 0.9, [IRON])
            p.cb((0, -H, 7.0), (8.4, 0.5, 0.7), [IRON], b=0.12)
            for i in range(6):
                x = -3.35 + 1.34 * i
                p.beam((x, -H, 1.3), (x, -H, 12.0), 0.42, 0.42, [IROND, IRON], up=V((0, 1, 0)), bev=0.1)
                p.cb((x, -H, 7.0), (0.66, 0.74, 0.5), [IRONL], b=0.1)
            p.horn((-H, -H, 12.4), (-0.45, -0.45, 0.7), (0.1, 0.1, 1), 3.0, 0.5, segs=5, collar=True)
            for x in (-2.0, 0.2, 2.4):
                p.spike((x, -H, 12.5), (x, -H - 0.15, 14.6), 0.34, n=4, col=IRONL)
            p.beam((-H, -H, 12.3), (0, 0, 14.4), 0.6, 0.6, [IROND])
    # door: iron frame and padlock
    for x in (-2.7, 2.7):
        p.cb((x, -H - 0.42, 6.4), (0.6, 0.4, 9.8), [IRON], b=0.1)
    for z in (1.9, 11.0):
        p.cb((0, -H - 0.42, z), (6.0, 0.4, 0.6), [IRON], b=0.1)
    for z in (3.2, 9.6):
        p.log((-3.05, -H - 0.5, z - 0.5), (-3.05, -H - 0.5, z + 0.5), 0.36, n=6, pal=[IRONL], cap=IRONL, rings=False)
    p.cb((2.6, -H - 0.95, 6.4), (1.5, 0.6, 1.4), [BRASS], b=0.16)
    p.tube([(2.15, -H - 0.95, 7.0), (2.15, -H - 0.95, 7.7), (2.6, -H - 0.95, 8.0), (3.05, -H - 0.95, 7.7), (3.05, -H - 0.95, 7.0)], [0.14] * 5, [IRONL] * 5, 5)
    p.cb((2.6, -H - 1.27, 6.3), (0.24, 0.06, 0.5), [IROND], b=0.01)
    p.cb((0, 0, 14.5), (1.4, 1.4, 0.7), [IRON], b=0.2)
    p.spike((0, 0, 14.7), (0, 0, 15.8), 0.4, n=4, col=IRONL)
    chain(p, (0, 0, 14.2), (0, 0, 8.4), 0.8)
    p.cb((0, 0, 8.2), (1.3, 0.5, 0.5), [IRON], b=0.12)
    skull(p, T(1.0, 0.2, 2.3) @ Rz(20), 0.72, jaw=False)
    for a, b in (((-2.6, -1.6, 1.7), (-0.8, -2.2, 1.7)), ((-2.2, 1.0, 1.7), (-1.0, 2.4, 1.75)), ((2.4, 2.0, 1.7), (3.2, 0.4, 1.7)), ((-3.2, 0.0, 1.8), (-1.6, 0.2, 2.1))):
        bone(p, a, b, 0.22)
    pebbles(p, 5, (-3.6, 3.6, -5.35, -5.3), STONED, 4, (0.4, 0.7))


@builder("gibbet-cage")
def _(p, g, r):
    x0, cx = -3.0, 3.4
    rng = random.Random(3)
    for i in range(8):
        a = TAU * i / 8
        w = rng.uniform(1.9, 2.7)
        p.cb((x0 + math.cos(a) * 2.2, math.sin(a) * 1.9, w * 0.42), (w, w * 0.95, w * 0.9), STONED if i % 3 else STONE, m=Rz(math.degrees(a)) @ Rx(rng.uniform(-7, 7)), b=0.4, jit=0.12, taper=0.8)
    p.beam((x0, 0, 0.3), (x0, 0, 18.4), 1.6, 1.6, WOOD, up=V((0, 1, 0)), bev=0.28, taper=0.88)
    for z in (4.6, 11.0):
        p.rope_box((x0, 0, z), (0, 0, 1), 1.55, 1.55, 4, up=V((0, 1, 0)), th=0.22, h=0.36)
    p.beam((x0 - 2.2, 0, 17.2), (cx + 1.5, 0, 17.2), 1.2, 1.3, WOODL, end=CUT)
    p.beam((x0 + 0.4, 0, 12.2), (cx - 1.4, 0, 16.7), 0.9, 0.95, WOOD)
    p.rope_box((x0, 0, 17.2), (0.5, 0, 1), 1.7, 1.7, 4, up=V((0, 1, 0)), th=0.24)
    p.spike((x0, 0, 18.2), (x0, 0, 19.9), 0.62)
    p.horn((cx + 1.4, 0, 17.3), (1, 0, 0.2), (-0.1, 0, 1), 2.4, 0.46, segs=5, collar=True)
    p.horn((x0 - 2.1, 0, 17.3), (-1, 0, 0.2), (0.1, 0, 1), 2.0, 0.42, segs=5, collar=True)
    skull(p, T(x0, -1.1, 14.4), 0.72, horns=1.5, jaw=False)
    p.rope_box((cx, 0, 17.2), (1, 0, 0), 1.3, 1.2, 2)
    chain(p, (cx, 0, 16.6), (cx, 0, 15.0), 0.62)
    # cage: eight bent bars, three bands
    n = 8
    prof = [(9.0, 1.45), (10.6, 1.8), (13.2, 1.75), (14.4, 1.1), (15.1, 0.2)]
    for i in range(n):
        a = TAU * (i + 0.5) / n
        p.tube([(cx + math.cos(a) * q, math.sin(a) * q, z) for z, q in prof], [0.17] * 5, [IROND, IRON, IRON, IRON, IROND], 5)
    for z, q in ((9.1, 1.6), (11.6, 1.95), (13.6, 1.8)):
        p.band(T(cx, 0, z), [(math.cos(TAU * i / 10) * q, math.sin(TAU * i / 10) * q) for i in range(10)], 1, th=0.16, h=0.5, col=IRONL)
    for z, o in ((9.16, 1), (9.0, -1)):
        p.poly([(cx + math.cos(TAU * i / 10) * 1.6, math.sin(TAU * i / 10) * 1.6, z) for i in range(10)], WOODD[0], (0, 0, o))
    p.cb((cx, 0, 15.1), (0.9, 0.9, 0.5), [IRON], b=0.14)
    skull(p, T(cx, -0.2, 10.15) @ Rz(12), 0.68, jaw=False)
    bone(p, (cx - 0.9, 0.7, 9.4), (cx + 0.8, 0.9, 9.6), 0.18)
    for a, b in (((1.4, -2.8, 0.3), (3.2, -3.4, 0.3)), ((4.8, -1.2, 0.3), (5.8, 0.4, 0.3)), ((1.8, 1.6, 0.3), (3.6, 2.6, 0.3)), ((6.0, -2.8, 0.3), (6.9, -2.0, 0.3))):
        bone(p, a, b, 0.24)
    skull(p, T(3.6, 0.2, 0.55) @ Rx(-14) @ Rz(-30), 0.5, jaw=False)
    pebbles(p, 7, (-6.6, 6.6, -3.2, 3.2), STONED, 5, (0.6, 1.1))


@builder("iron-gate")
def _(p, g, r):
    half, clear = LAY.IRON_GATE["half"], LAY.IRON_GATE["clear"]
    for sg, top, rows in ((-1, 32.0, 9), (1, 27.0, 8)):
        cx = sg * 16.6
        with p.at(T(cx, 0, 0)), g.at(T(cx, 0, 0)):
            tier(p, 6.2, 0, top - 4.0, rows, 21 + sg, wide=(3.8, 5.6))
            tier(p, 6.7, top - 4.0, top, 1, 31 + sg, wide=(4.0, 5.4))
            for z in (top * 0.30, top * 0.62):
                iron_band(p, 6.35, z, 1.3)
            for f in range(4):
                with p.at(Rz(90 * f)):
                    for x in (-4.6, 0, 4.6):
                        p.cb((x, -6.0, top + 1.0), (3.0, 1.9, 2.2), STONED, b=0.36, jit=0.10)
                    for x in (-2.3, 2.3):
                        p.spike((x, -6.2, top), (x, -6.7, top + 4.6), 0.55, n=4, col=IRONL)
                    p.horn((-6.2, -6.2, top + 0.6), (-0.6, -0.6, 0.6), (0.08, 0.08, 1), 7.8, 1.0, segs=6, collar=True)
            for f, h in ((0, 4.8), (1, 4.0), (2, 4.2), (3, 4.4)):        # plinth, kept out of the lane
                if (sg < 0 and f == 1) or (sg > 0 and f == 3):
                    continue
                with p.at(Rz(90 * f)):
                    for x, w in ((-4.3, 4.0), (-0.2, 4.0), (4.1, 4.2)):
                        x += (-0.5 if x > 0 else 0) if f in (0, 2) else 0
                        p.cb((x, -6.3, h / 2 - 0.3 * (x > 0)), (w, 2.0, h), STONED, b=0.42, jit=0.10, taper=(0.94, 0.62), skip=("+y",))
            p.poly([(-6.0, -6.0, top + 0.1), (6.0, -6.0, top + 0.1), (6.0, 6.0, top + 0.1), (-6.0, 6.0, top + 0.1)], STONED[2], (0, 0, 1))
            bowl(p, g, (0, 0, top + 0.1), 2.2, 2.0, 5.4, 5 + sg)
            p.beam((-3.4, -7.0, top - 5.2), (3.4, -7.0, top - 5.2), 0.8, 0.8, WOODL, end=CUT)
            banner(p, T(0, -7.25, top - 5.4), 5.4, 13.0 if sg < 0 else 11.0, seed=14 + sg)
        stakes(p, min(sg * 22.8, sg * 31), max(sg * 22.8, sg * 31), [16.4, 14.8, 16.9, 15.4] if sg < 0 else [15.2, 16.6, 14.7, 16.0], seed=30 + sg, tip=3.4)
        for x, y, h in ((sg * 24.6, -4.0, 6.0), (sg * 27.4, -3.6, 5.0), (sg * 29.6, -2.8, 4.0)):
            p.spike((x, y, 0), (x + sg * 0.3, y - 1.8, h), 0.8)
        p.cb((sg * 12.6, -8.2, 1.3), (2.8, 2.4, 2.6), STONED, b=0.36, jit=0.08, taper=0.85)
        bowl(p, g, (sg * 12.6, -8.2, 2.5), 1.35, 1.3, 4.0, 8 + sg)
        # chains of the portcullis
        chain(p, (sg * 7.6, -3.4, 24.6), (sg * 7.6, -2.4, 19.4), 1.1)
        p.horn((sg * 5.0, -3.8, 24.0), (sg * 0.9, -0.5, 0.25), (sg * -0.25, 0, 1), 11.0, 1.4, segs=8, n=7, collar=True)
        p.cb((sg * 9.4, 0, 16.0), (1.8, 6.4, 3.4), [IROND], b=0.4)                # corbel, above the free height at its inner edge
    # lintel: two iron-bound beams and a stone crest
    for y in (-2.3, 2.3):
        p.beam((-11.0, y, 19.6), (11.0, y, 19.6), 2.2, 3.2, WOOD, bev=0.4)
        for x in (-8.4, -4.2, 0, 4.2, 8.4):
            p.cb((x, y, 19.6), (1.0, 2.5, 3.6), [IRON], b=0.12)
    masonry(p, -10.4, 10.4, 21.2, 25.0, -3.2, 3.2, 1, (3.6, 4.8), STONED, seed=44, jit=0.10, b=0.36)
    for x, w, h in ((-6.6, 3.4, 1.8), (-2.6, 3.8, 3.0), (2.6, 3.8, 3.0), (6.6, 3.4, 1.8)):
        p.cb((x, 0, 25 + h / 2), (w, 4.4, h), STONED, b=0.4, jit=0.1, taper=0.9)
        p.spike((x, 0, 24.8 + h), (x, -0.3, 28.6 + h), 0.6, n=4, col=IRONL)
    skull(p, T(0, -4.6, 22.6), 2.5, jaw=False, tusk=1.4)
    # raised portcullis with iron teeth, lowest point just above the free height
    for i in range(9):
        x = -8.4 + 2.1 * i
        p.beam((x, 0, clear + 1.4), (x, 0, 21.0), 0.62, 0.62, [IROND], up=V((0, 1, 0)))
        p.spike((x, 0, clear + 1.6), (x, 0, clear + 0.1), 0.56, n=4, col=IRONL)
    p.beam((-9.6, 0, clear + 2.0), (9.6, 0, clear + 2.0), 0.6, 0.8, [IRON])
    for x, y, w in ((-26, 3.4, 2.4), (27.4, 3.0, 2.0), (-12.6, 7.8, 2.0), (13.4, 7.8, 2.4), (-20.0, -8.6, 2.0), (21.0, -8.6, 1.8)):
        p.rock((x, y, 0), (w * 1.2, w, w * 0.8), STONED, m=Rz(x * 11))


@builder("loot-chest")
def _(p, g, r):
    W, D = 2.1, 1.3
    p.cb((0, 0, 0.95), (2 * W - 0.2, 2 * D - 0.2, 1.7), WOODD, b=0.06)
    for y, o in ((-D + 0.05, -1), (D - 0.05, 1)):
        for k, z in enumerate((0.42, 0.98, 1.54)):
            p.cb((0, y, z), (2 * W, 0.24, 0.52), WOOD, b=0.07, var=0.10, grain=True)
    for sg in (-1, 1):
        for z in (0.42, 0.98, 1.54):
            p.cb((sg * (W - 0.05), 0, z), (0.24, 2 * D, 0.52), WOOD, b=0.07, var=0.1)
        for y in (-D + 0.02, D - 0.02):
            p.cb((sg * (W - 0.08), y, 1.0), (0.46, 0.46, 1.9), [IRON], b=0.08)
            p.cb((sg * (W - 0.08), y, 0.16), (0.62, 0.62, 0.32), WOODD, b=0.08)
    # rounded lid of five staves
    n = 5
    for i in range(n):
        a = math.pi * (i + 0.5) / n
        p.cb((0, -math.cos(a) * (D - 0.06), 1.92 + math.sin(a) * 1.0), (2 * W + 0.14, 0.92, 0.30), WOODL if i % 2 else WOOD, m=Rx(90 - math.degrees(a)), b=0.08, var=0.08, grain=True)
    for sg in (-1, 1):
        with p.at(Rz(90 * sg)):
            p.poly([(math.cos(math.pi * i / 8) * (D - 0.02), -W, 1.86 + math.sin(math.pi * i / 8) * 1.02) for i in range(9)], WOODD[1], (0, -1, 0))
    for x in (-1.35, 1.35):                                              # studded straps
        for i in range(n):
            a = math.pi * (i + 0.5) / n
            p.cb((x, -math.cos(a) * (D + 0.06), 1.94 + math.sin(a) * 1.12), (0.46, 0.96, 0.16), [IRON], m=Rx(90 - math.degrees(a)), b=0.05)
            p.cb((x, -math.cos(a) * (D + 0.16), 1.94 + math.sin(a) * 1.23), (0.2, 0.2, 0.14), [IRONL], m=Rx(90 - math.degrees(a)), b=0.05)
        p.cb((x, -D - 0.1, 0.95), (0.46, 0.14, 1.7), [IRON], b=0.05)
        for z in (0.4, 0.95, 1.5):
            p.cb((x, -D - 0.2, z), (0.2, 0.12, 0.2), [IRONL], b=0.05)
    p.cb((0, -D - 0.12, 1.75), (1.1, 0.2, 1.2), [IROND], b=0.1)
    skull(p, T(0, -D - 0.22, 1.95), 0.34, tusk=1.3, jaw=False)
    for sg in (-1, 1):
        p.tube([(sg * (W + 0.08), -0.5, 1.4), (sg * (W + 0.22), -0.35, 1.05), (sg * (W + 0.22), 0.35, 1.05), (sg * (W + 0.08), 0.5, 1.4)], [0.09] * 4, [ROPE] * 4, 5)


@builder("giant-skull")
def _(p, g, r):
    s = 9.8
    M = T(0, 2.6, 10.6) @ Rx(-5) @ Ry(4)
    skull(p, M, s, jaw=False, tusk=1.25)
    with p.at(M @ Sc(s)):
        # dents, sutures and cracks on the forehead, all recessed looking dark lenses
        for a, b, w in (((0.18, -0.52, 1.02), (0.42, -0.50, 0.72), 0.05), ((0.42, -0.5, 0.74), (0.34, -0.5, 0.56), 0.04), ((-0.62, -0.5, 0.98), (-0.38, -0.5, 0.78), 0.05)):
            a, b = V(a), V(b)
            d = (b - a).normalized()
            p.slit((a + b) / 2 + V((0, -0.05, 0)), d, V((d.z, 0, -d.x)), V((0, -1, 0)), (b - a).length * 1.2, w, hx("#5A4430"))
        # hole in the cranium with a dark inside
        for x, y, q in ((0.55, 0.2, 0.26), (0.78, 0.42, 0.16)):
            pts = [(x + math.cos(TAU * i / 7) * q * (0.8 + 0.3 * (i % 2)), y + math.sin(TAU * i / 7) * q * (0.8 + 0.3 * (i % 3) / 2), 1.262) for i in range(7)]
            p.poly(pts, hx("#2A1712"), (0, 0, 1), shade=False)
    for sg in (-1, 1):
        with g.at(M @ Sc(s)):                                            # embers deep in the sockets
            ember(g, [(sg * 0.36, -0.742, -0.16), (sg * 0.70, -0.742, 0.08), (sg * 0.74, -0.742, -0.12), (sg * 0.50, -0.742, -0.24)], (0, -1, 0), 0.5)
    # horns: left one whole, right one broken
    p.horn((-9.4, 5.6, 15.8), (-1, -0.1, 0.15), (0.12, -0.35, 1), 13.4, 2.4, segs=8, n=8, collar=True)
    p.tube([(9.2, 5.6, 15.6), (12.2, 5.4, 16.4), (14.4, 5.0, 18.2)], [2.5, 2.2, 1.9], [BONED, mix(BONED, BONE, 0.5), BONE], 8, caps=(True, True))
    p.rope_round((10.6, 5.5, 15.9), (1, 0, 0.3), 2.4, 2, n=8, th=0.6, h=1.0)
    for i in range(6):
        a = TAU * i / 6
        c = V((14.2, 5.0, 18.0)) + V((0.2, math.cos(a) * 1.3, math.sin(a) * 1.3))
        p.spike(c, c + V((1.2 + 0.6 * (i % 2), 0, 1.4 + 0.5 * (i % 3))), 0.7, n=4, col=BONE)
    with p.at(T(14.0, -5.4, 1.0) @ Rz(-35)):                              # the broken point on the ground
        p.horn((-3.4, 0, 0), (1, 0.2, 0.05), (1, -0.5, 0.1), 6.8, 1.4, segs=6, n=7)
    clip_ground(p, -0.2)
    rng = random.Random(7)
    for i in range(19):
        a = TAU * i / 19 + rng.uniform(-0.1, 0.1)
        x, y = math.cos(a) * 13.6, 1.0 + math.sin(a) * 13.0
        w = rng.uniform(2.0, 4.6)
        s0 = len(p.faces)
        p.rock((x, y, 0), (w * 1.2, w, w * rng.uniform(0.5, 0.8)), STONED if i % 3 else BASALT, m=Rz(rng.uniform(0, 360)))
        ashcap(p, s0, 0.75, ASH)
    for a, b in (((-5.0, -13.2, 0.4), (-2.2, -13.8, 0.4)), ((5.8, -12.6, 0.4), (8.0, -13.8, 0.4)), ((-12.6, -9.4, 0.5), (-10.6, -11.0, 0.5))):
        bone(p, a, b, 0.42)
    for x, y, a in ((-10.4, -9.2, 0.6), (10.6, -10.0, -0.4)):
        p.spike((x, y, 0), (x + a, y - 0.8, 5.0), 0.9)


@builder("fire-altar")
def _(p, g, r):
    rng = random.Random(4)
    n = 8
    pt = lambda q, a: (math.cos(a) * q, math.sin(a) * q)  # noqa: E731
    for q, z0, z1, pal in ((10.4, 0, 0.8, STONED), (8.7, 0.7, 1.6, STONED)):
        for i in range(n):
            a0, a1 = TAU * (i - 0.5) / n, TAU * (i + 0.5) / n
            m0, m1 = V((*pt(q, a0), 0)), V((*pt(q, a1), 0))
            mid = (m0 + m1) / 2 * rng.uniform(1.0, 1.02)
            for u, v in ((m0, mid), (mid, m1)):
                w0, w1 = u * 0.62, v * 0.62
                e = (v - u).normalized() * 0.05
                prism(p, [((u + e).x, (u + e).y), ((v - e).x, (v - e).y), ((w1 - e).x, (w1 - e).y), ((w0 + e).x, (w0 + e).y)], z0, z1 + rng.uniform(-0.04, 0.04), pal, bev=0.16)
        prism(p, [pt(q * 0.6, TAU * (i + 0.5) / n) for i in range(n)], z0, z1, [BASALT[1]], bev=0.1)
    # blood channel: dark red inlay ring with a run-off to the front
    for i in range(16):
        a0, a1 = TAU * i / 16, TAU * (i + 1) / 16
        p.poly([(*pt(4.5, a0), 1.70), (*pt(4.5, a1), 1.70), (*pt(3.75, a1), 1.70), (*pt(3.75, a0), 1.70)], mul(REDD, 0.9 + 0.2 * (i % 2)), (0, 0, 1))
    p.poly([(-0.42, -4.3, 1.71), (0.42, -4.3, 1.71), (0.34, -8.0, 1.71), (-0.3, -8.0, 1.71)], REDD, (0, 0, 1))
    p.poly([(-0.6, -8.8, 0.9), (0.7, -8.8, 0.9), (0.9, -9.7, 0.9), (0.0, -10.0, 0.9), (-0.9, -9.6, 0.9)], mul(REDD, 0.85), (0, 0, 1))
    # pedestal
    for i in range(6):
        with p.at(Rz(60 * i)):
            p.cb((0, -1.75, 2.6), (2.4, 1.5, 2.0), STONED, b=0.34, jit=0.08, taper=0.86)
    p.log((0, 0, 1.6), (0, 0, 5.6), 1.7, 1.45, n=6, pal=BASALT, cap=BASALT[3], rings=False)
    for i in range(6):
        with p.at(Rz(60 * i + 30)):
            p.horn((0, -1.5, 3.6), (0, -1, 0.3), (0, -0.25, 1), 3.4, 0.46, segs=5)
    emblem(p, T(0, -2.6, 2.75), 0.72, dark=REDD, th=0.2)
    bowl(p, g, (0, 0, 5.4), 3.0, 2.2, 6.4, 5)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 5.9, sy * 5.9
            with p.at(T(x, y, 1.6) @ Rz(math.degrees(math.atan2(y, x)) + 90)):
                p.cb((0, 0, 0.6), (2.6, 2.6, 1.3), STONED, b=0.34, jit=0.08, taper=0.88)
                p.cb((0, 0, 3.6), (1.7, 1.7, 5.0), BASALT, b=0.3, jit=0.08, taper=0.9)
                p.cb((0, 0, 6.2), (2.3, 2.3, 0.9), STONED, b=0.26, jit=0.06)
                p.band(T(0, 0, 3.8), [(-0.86, -0.6), (-0.6, -0.86), (0.6, -0.86), (0.86, -0.6), (0.86, 0.6), (0.6, 0.86), (-0.6, 0.86), (-0.86, 0.6)], 3, th=0.16, h=0.3)
                skull(p, T(0, 0, 7.9), 0.95, horns=1.8, jaw=False)
    for a, w in ((-60, 1.8), (20, 1.5), (110, 2.0), (165, 1.5), (235, 1.4)):
        x, y = pt(9.9, math.radians(a))
        p.rock((x, y, 0), (w * 1.1, w, w * 0.9), STONED, m=Rz(a))


@builder("forge-pit")
def _(p, g, r):
    rng = random.Random(5)
    cy = 0.5
    for i in range(12):
        a = TAU * i / 12
        w = rng.uniform(2.3, 2.9)
        p.cb((math.cos(a) * 4.7, cy + math.sin(a) * 4.3, 0.9), (2.2, w, 1.9), STONED if i % 4 else STONE, m=Rz(math.degrees(a)) @ Rx(rng.uniform(-5, 5)), b=0.36, jit=0.12, taper=0.86)
    p.poly([(math.cos(TAU * i / 14) * 4.4, cy + math.sin(TAU * i / 14) * 4.0, 0.7) for i in range(14)], CHAR[2], (0, 0, 1))
    coals(p, g, (0, cy, 0.8), 3.6, 24, 4, 1.15)
    fire(g, (-0.4, cy + 0.4, 1.2), 2.4, 4.8, 9, 8)
    for k, (x, y, a) in enumerate(((-1.4, -4.4, -8), (0.3, -4.6, 4), (1.9, -4.2, 14))):      # raw blades in the fire
        with p.at(T(x, y, 2.1) @ Rz(a)), g.at(T(x, y, 2.1) @ Rz(a)):
            p.beam((0, -2.8, -0.3), (0, 0.2, 0.0), 0.42, 0.3, [IRON])
            p.cb((0, -3.2, -0.34), (0.3, 1.2, 0.3), [LEATHERD], b=0.06)
            g.beam((0, 0.2, 0.0), (0, 2.0, 0.1), 0.44, 0.3, [(G_RED, G_ORANGE, G_RED)[k]])
    for sg in (-1, 1):
        p.beam((sg * 6.8, 0.5, 0), (sg * 6.8, 0.5, 9.4), 1.3, 1.3, WOOD, up=V((0, 1, 0)), bev=0.24)
        p.cb((sg * 6.8, 0.5, 0.6), (2.2, 2.2, 1.2), STONED, m=Rz(8 * sg), b=0.34, jit=0.1, taper=0.86)
        p.beam((sg * 6.8, 0.5, 5.6), (sg * 4.4, 0.5, 8.2), 0.75, 0.75, WOODD)
        p.rope_box((sg * 6.8, 0.5, 8.4), (0, 0, 1), 1.3, 1.3, 3, up=V((0, 1, 0)))
        p.horn((sg * 8.2, 0.5, 8.7), (sg, 0, 0.2), (sg * -0.1, 0, 1), 1.9, 0.44, segs=5, collar=True)
    p.beam((-8.4, 0.5, 8.6), (8.4, 0.5, 8.6), 1.1, 1.2, WOODL, end=CUT)
    chain(p, (0.8, 0.5, 8.0), (0.8, 0.5, 5.6), 0.7)
    p.tube([(0.8, 0.5, 5.6), (0.8, 0.5, 5.0), (1.2, 0.5, 4.6), (1.6, 0.5, 5.0)], [0.16, 0.18, 0.18, 0.05], [IRON] * 4, 5)
    skull(p, T(0, -0.3, 8.9), 0.7, horns=1.4, jaw=False)
    # bellows on the left, nozzle to the pit
    with p.at(T(-9.5, -0.2, 0) @ Rz(4)):
        p.cb((0, 0, 0.5), (3.6, 4.4, 0.6), WOOD, b=0.12)
        for k in range(4):
            p.cb((-0.1, 0.1, 1.0 + 0.42 * k), (3.3 - 0.12 * (k % 2), 4.2 - 0.12 * (k % 2), 0.44), [mul(RED, 0.8), REDD], m=Ry(-1.6 * k), b=0.18)
        p.cb((-0.2, 0.1, 2.75), (3.6, 4.4, 0.36), WOODL, m=Ry(-7), b=0.12)
        p.beam((-1.6, 0.1, 2.9), (-2.2, 0.1, 4.2), 0.34, 0.34, WOODD, end=CUT)
        p.tube([(1.6, 0, 0.9), (3.4, 0.2, 1.1), (4.9, 0.3, 1.3)], [0.6, 0.4, 0.3], [IROND, IRON, IRONL], 7)
    with p.at(T(9.0, -4.4, 0) @ Rz(12) @ Sc(0.82)):
        BUILD["anvil"](p, g, r)
    barrel(p, (9.5, 4.9, 0), 1.6, 3.8)
    p.poly([(9.5 + math.cos(TAU * i / 10) * 1.05, 4.9 + math.sin(TAU * i / 10) * 1.05, 3.72) for i in range(10)], hx("#3E5560"), (0, 0, 1))
    cleaver(p, T(9.2, 4.4, 6.4) @ Rx(168) @ Rz(30), 4.6)
    crate(p, (-8.2, 6.4, 0), 2.6, 14)
    for x, y, w in ((-8.4, 6.2, 0.8), (-7.8, 6.8, 0.7)):
        p.rock((x, y, 2.5), (w * 1.3, w * 1.2, w), CHAR, m=Rz(x * 30))
    for x, y, a in ((5.4, -7.4, 30), (3.8, -8.2, 70), (-5.8, -7.6, -20)):
        with p.at(T(x, y, 0.2) @ Rz(a)):
            p.cb((0, 0, 0), (2.2, 0.7, 0.36), [IRON, IRONL], b=0.1)
    pebbles(p, 9, (-7, 7, -8.6, 9), STONED, 6, (0.6, 1.2))


@builder("ash-cave-mouth")
def _(p, g, r):
    # filler so that no gap opens between the boulders; it also forms the sides, the back and the top of the alcove
    dk = [BASALT[2]]
    for sg in (-1, 1):
        p.cb((sg * 10.2, 4.6, 7.0), (8.0, 17.0, 14.0), dk, b=0.3)
        p.cb((sg * 17.0, 5.0, 4.6), (7.0, 13.0, 9.2), dk, b=0.3)
    p.cb((0, 12.0, 8.0), (13.0, 3.0, 16.0), dk, b=0.1)
    p.cb((0, 4.6, 14.8), (17.0, 16.6, 4.4), dk, b=0.2)
    p.poly([(-6.2, -4.4, 0.06), (6.2, -4.4, 0.06), (6.2, 10.6, 0.06), (-6.2, 10.6, 0.06)], CHAR[0], (0, 0, 1))
    rng = random.Random(8)
    s0 = len(p.faces)
    rocks = ((-11.4, -1.2, 0, 10.0, 9.4, 13.0, 0), (11.6, -1.0, 0, 10.2, 9.0, 12.4, 0), (-17.6, 3.0, 0, 10.6, 13.0, 10.4, 8), (17.8, 3.6, 0, 10.4, 13.4, 11.6, -6), (-12.8, 8.4, 0, 12.0, 11.2, 18.0, 5), (12.6, 8.6, 0, 12.4, 11.0, 19.6, -8),
             (-20.2, -3.0, 0, 6.4, 7.4, 6.2, 20), (20.4, -2.6, 0, 6.0, 7.0, 5.6, -20), (0, 12.9, 0, 13.0, 4.0, 21.0, 0))
    for x, y, z, w, d, h, a in rocks:
        with p.at(T(x, y, z) @ Rz(a)):
            p.rock((0, 0, 0), (w, d, h), STONED if rng.random() < 0.55 else BASALT[1:2] + BASALT[3:], cut=0.16, top=0.72)
    for x, y, z, w, d, h, a in ((0.6, 1.8, 13.4, 14.0, 13.0, 8.8, 4), (-7.4, 2.4, 12.4, 10.0, 11.0, 6.4, -6), (7.8, 2.0, 12.6, 9.4, 11.0, 5.6, 6), (1.6, 7.0, 17.0, 9.0, 9.0, 7.8, 20)):
        with p.at(T(x, y, z) @ Rz(a)):
            p.rock((0, 0, 0), (w, d, h), STONED, cut=0.16, top=0.66)
    ashcap(p, s0, 0.80, ASH)
    # jagged frame blocks round the opening
    for sg in (-1, 1):
        for z, w, h in ((2.0, 2.8, 4.2), (6.0, 2.4, 4.0), (9.6, 2.6, 3.6)):
            p.cb((sg * (6.4 + w / 2 - 0.4), -5.8, z), (w, 2.6, h), STONED, m=Rz(sg * -6), b=0.5, jit=0.2)
        p.horn((sg * 8.4, -7.6, 0.2), (sg * 0.5, -0.35, 1), (sg * -0.75, 0.0, 0.62), 18.6, 1.55, segs=10, n=8)
        p.rope_round((sg * 9.1, -8.05, 2.4), (sg * 0.4, -0.3, 1), 1.55, 4, n=8, th=0.35, h=0.6)
        p.cb((sg * 8.6, -7.4, 0.8), (4.2, 3.6, 1.8), STONED, m=Rz(sg * 10), b=0.45, jit=0.15, taper=0.84)
    p.beam((-11.4, -8.6, 0), (-11.4, -8.6, 8.4), 0.9, 0.9, WOOD, up=V((0, 1, 0)))
    skull(p, T(-11.4, -8.9, 9.2), 0.95, horns=2.0, jaw=False)
    p.rope_box((-11.4, -8.6, 5.4), (0, 0, 1), 0.9, 0.9, 3, up=V((0, 1, 0)))
    p.cb((0, -6.0, 13.0), (13.6, 2.6, 2.4), [BONE], b=0.5, jit=0.15)          # upper jaw of the giant beast
    for i in range(7):
        x = -5.1 + 1.7 * i
        h = (2.0, 1.4, 1.9, 1.3, 1.8, 1.4, 2.0)[i]
        p.spike((x, -6.4, 12.6), (x, -6.7, 12.3 - h * 0.35), 0.6, n=5, col=BONE)
    skull(p, T(0, -7.0, 15.8), 2.0, horns=0, jaw=False, tusk=1.2)
    # lava glow at the back
    ember(g, [(-4.6, 10.42, 0.8), (4.4, 10.42, 0.8), (5.0, 10.42, 4.6), (2.6, 10.42, 8.2), (-1.4, 10.42, 9.2), (-4.4, 10.42, 6.4)], (0, -1, 0), 0.45)
    for a in ((-4.4, 3.4, 9.6), (-1.2, 4.2, 10.0), (2.6, 3.6, 9.8), (4.6, 2.4, 9.4), (0.6, 1.8, 9.0), (-2.8, 1.6, 9.2)):
        p.rock((a[0], a[2], 0), (2.6, 1.8, a[1]), BASALT, m=Rz(a[0] * 20), cut=0.2, top=0.5)
    n, m_ = 6, 3
    c = {(i, j): rng.choice((G_RIM, G_RED, G_ORANGE, G_ORANGE, G_AMBER)) for i in range(n + 1) for j in range(m_ + 1)}
    q_ = lambda i, j: (-5.8 + 11.6 * i / n, 6.4 + 3.9 * j / m_, 0.35 + 0.35 * j / m_)  # noqa: E731
    for i in range(n):
        for j in range(m_):
            ks = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            g.poly([q_(*k) for k in ks], [c[k] for k in ks], (0, 0, 1))
    for x, y in ((-3.6, 7.2), (0.4, 7.6), (3.4, 7.0)):
        crust(p, x, y, 0.85, 2.6, 1.7, int(x * 9) + 50, th=0.6)
    for i, y in enumerate((-9.0, -4.0, 0.6, 4.0)):
        seam(g, [(-3.4 + i, y, 0.12), (-2.2 + i, y + 1.0, 0.12), (-1.8 + i, y + 2.2, 0.12), (-0.4 + i, y + 3.0, 0.12)], 0.26, (0, 0, 1))
    # ember vent
    for i in range(8):
        a = TAU * i / 8
        p.rock((15.0 + math.cos(a) * 2.1, -10.0 + math.sin(a) * 2.1, 0), (2.0, 1.8, 2.7 + 0.4 * (i % 2)), BASALT, m=Rz(math.degrees(a)), cut=0.2, top=0.62)
    coals(p, g, (15.0, -10.0, 1.7), 1.5, 8, 6, 0.7)
    fire(g, (15.0, -10.0, 1.9), 1.0, 3.6, 5, 4)
    for x, y, w in ((-17.0, -8.6, 3.0), (-6.4, -11.4, 2.0), (21.0, -8.4, 2.4), (8.6, -12.6, 1.6), (-21.4, -6.8, 2.0), (4.4, -13.4, 1.3)):
        p.rock((x, y, 0), (w * 1.2, w, w * 0.75), STONED, m=Rz(x * 17))
    bone(p, (-9.0, -11.6, 0.4), (-7.4, -12.8, 0.4), 0.3)
    skull(p, T(6.6, -11.0, 0.8) @ Rz(-20) @ Rx(-10), 0.62, jaw=False)
    clip_ground(p, -0.2)


@builder("bone-pit")
def _(p, g, r):
    rng = random.Random(6)
    n = 18
    # trodden bed with a dark stain
    rs = [[V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z + rng.uniform(-0.05, 0.05))) for i in range(n)] for q, z in ((14.4, 0.55), (9.6, 0.6), (5.6, 0.55), (2.6, 0.5))]
    for k, (a, b) in enumerate(zip(rs, rs[1:])):
        for i in range(n):
            j = (i + 1) % n
            for t in ((a[i], a[j], b[j]), (a[i], b[j], b[i])):
                base = p.pick(ASH, 0.07)
                p.poly(t, mix(base, REDD, (0.0, 0.18, 0.62)[k] * rng.uniform(0.6, 1.0)), (0, 0, 1))
    p.poly(rs[-1], mix(ASHD, REDD, 0.6), (0, 0, 1))
    for x, y, q in ((6.4, 1.6, 1.3), (-3.8, -5.6, 1.1), (1.6, 6.8, 0.9)):
        p.poly([(x + math.cos(TAU * i / 8) * q * rng.uniform(0.7, 1.1), y + math.sin(TAU * i / 8) * q * 0.8 * rng.uniform(0.7, 1.1), 0.70) for i in range(8)], mix(ASHD, REDD, 0.65), (0, 0, 1))
    # rubble rim, gap at the front
    for i in range(22):
        a = TAU * i / 22 + math.radians(98)
        x, y = math.cos(a) * 13.7, math.sin(a) * 13.7
        if y < 0 and abs(x) < 4.6:
            continue
        w = rng.uniform(3.6, 4.7)
        s0 = len(p.faces)
        p.rock((x, y, 0), (3.6, w, rng.uniform(2.5, 3.4)), STONED if i % 3 else BASALT, m=Rz(math.degrees(a)), cut=0.2, top=0.7)
        ashcap(p, s0, 0.82, ASH)
    # rib arches
    for i in range(12):
        a = math.radians(-90 + 15 + 30 * i)
        c, s_ = math.cos(a), math.sin(a)
        h = 15.6 if i % 2 == 0 else 13.6
        pts = [(c * 13.0, s_ * 13.0, 0.6), (c * 14.6, s_ * 14.6, h * 0.30), (c * 14.5, s_ * 14.5, h * 0.58), (c * 12.6, s_ * 12.6, h * 0.83), (c * 9.4, s_ * 9.4, h)]
        p.tube(pts, [0.95, 1.0, 0.86, 0.6, 0.0], [BONED, mix(BONED, BONE, 0.5), BONE, BONE, mul(BONE, 1.02)], 6, tint=0.08)
        p.rope_round((c * 14.2, s_ * 14.2, h * 0.24), (c * 0.25, s_ * 0.25, 1), 1.0, 2, n=6, th=0.24, h=0.42)
    # bones in the pit
    for i in range(20):
        a, q = rng.uniform(0, TAU), rng.uniform(3.4, 10.4)
        b = rng.uniform(0, TAU)
        x, y, ln = math.cos(a) * q, math.sin(a) * q, rng.uniform(0.9, 1.6)
        bone(p, (x - math.cos(b) * ln, y - math.sin(b) * ln, 0.95), (x + math.cos(b) * ln, y + math.sin(b) * ln, 0.95 + rng.uniform(0, 0.4)), rng.uniform(0.24, 0.36))
    for x, y, s_, a in ((-4.6, 3.2, 1.25, 20), (4.2, 4.4, 1.0, -25), (0.4, 8.6, 1.5, 0), (7.0, -2.6, 0.85, -50), (-7.4, -2.0, 0.9, 45)):
        skull(p, T(x, y, 0.5 + 1.0 * s_) @ Rz(a) @ Rx(-8), s_, jaw=False, horns=1.6 if s_ > 1.2 else 0)
    # plank ramp
    for i in range(5):
        x = -2.2 + 1.1 * i
        p.cb((x, -13.6, 0.42), (1.02, 6.6 + 0.4 * (i % 2), 0.32), WOOD, m=Rx(5.2), b=0.08, jit=0.03, var=0.10, grain=True)
    for y, z in ((-11.8, 0.42), (-15.0, 0.12)):
        p.beam((-3.1, y, z), (3.1, y, z), 0.6, 0.36, WOODD, end=CUT)
    for sg in (-1, 1):
        p.beam((sg * 4.2, -14.6, 0), (sg * 4.2, -14.6, 6.6), 1.0, 1.0, WOOD, up=V((0, 1, 0)))
        p.rope_box((sg * 4.2, -14.6, 4.4), (0, 0, 1), 1.0, 1.0, 3, up=V((0, 1, 0)))
        skull(p, T(sg * 4.2, -14.9, 7.5), 0.85, horns=1.6, jaw=False)
    clip_ground(p, -0.1)


@builder("catapult")
def _(p, g, r):
    for sg in (-1, 1):
        p.beam((sg * 3.0, -9.8, 3.0), (sg * 3.0, 9.8, 3.0), 1.4, 1.7, WOOD, end=CUT, bev=0.26)
        for y in (-7.0, 7.0):
            block_wheel(p, sg, 3.75, y, 2.2, 1.1)
        p.beam((sg * 3.0, -5.6, 3.6), (sg * 3.0, -1.6, 13.0), 1.2, 1.2, WOOD, end=CUT)
        p.beam((sg * 3.0, 3.4, 3.6), (sg * 3.0, -0.9, 12.8), 1.2, 1.2, WOODL, end=CUT)
        p.beam((sg * 3.0, -3.6, 8.0), (sg * 3.0, 1.6, 8.0), 0.9, 0.9, WOODD)
        p.rope_box((sg * 3.0, -1.3, 11.9), (0, 0, 1), 1.6, 2.4, 3, up=V((0, 1, 0)), th=0.24)
        for y in (-9.0, 0.0, 9.0):
            p.cb((sg * 3.0, y, 3.05), (1.75, 0.8, 2.0), [IROND], b=0.12)
        p.horn((sg * 3.0, -9.8, 3.4), (sg * 0.35, -1, 0.1), (0, -0.15, 1), 3.4, 0.58, segs=5, collar=True)
        p.cb((sg * 4.0, -2.6, 4.2), (0.7, 2.6, 2.6), [IRON], b=0.2)            # torsion plates
        p.log((sg * 4.2, -2.6, 4.2), (sg * 4.75, -2.6, 4.2), 0.8, n=8, pal=[IRONL], cap=IRON, rings=False)
    for y in (-8.4, 3.4, 8.8):
        p.beam((-3.6, y, 3.0), (3.6, y, 3.0), 1.1, 1.2, WOODD)
    boards(p, (-2.3, -6.6, 3.7), (2.3, -6.6, 3.7), (2.3, -4.0, 3.7), (-2.3, -4.0, 3.7), 3, (0, 0, 1), WOOD)
    # stop beam, padded
    p.beam((-4.3, -1.3, 13.0), (4.3, -1.3, 13.0), 1.5, 1.5, WOODL, end=CUT)
    p.log((-1.7, -1.1, 13.0), (1.7, -1.1, 13.0), 1.25, n=10, pal=[RED], cap=REDD, rings=False)
    for x in (-1.5, 0, 1.5):
        p.rope_round((x, -1.1, 13.0), (1, 0, 0), 1.25, 2, n=10, th=0.18, h=0.32)
    # torsion drum and arm
    p.log((-2.9, -2.6, 4.2), (2.9, -2.6, 4.2), 1.05, n=10, pal=[mul(ROPE, 0.85)], cap=ROPE)
    for x in (-2.1, -1.3, 1.3, 2.1):
        p.rope_round((x, -2.6, 4.2), (1, 0, 0), 1.06, 2, n=10, th=0.2, h=0.38)
    a, b = V((0, -2.9, 3.8)), V((0, 7.4, 16.6))
    d = (b - a).normalized()
    p.beam(a, b, 1.35, 1.5, WOOD, up=V((0, -0.78, 0.63)), bev=0.26)
    for t in (0.34, 0.55, 0.78):
        p.rope_box(a.lerp(b, t), d, 1.35, 1.5, 4, up=V((0, -0.78, 0.63)), th=0.2, h=0.36)
    with p.at(T(0, 8.3, 17.0) @ Rx(-10)):
        n = 10
        rg = lambda q, z: [V((math.cos(TAU * i / n) * q, math.sin(TAU * i / n) * q, z)) for i in range(n)]  # noqa: E731
        p.loft([rg(0.9, -0.9), rg(2.0, 0.0), rg(2.4, 1.1)], [IROND, IRON, IRON], caps=(True, False))
        p.loft([rg(2.62, 0.9), rg(2.62, 1.5)], [IRONL, IRONL], caps=(True, False))
        aa, bb = rg(2.62, 1.5), rg(2.05, 1.5)
        for i in range(n):
            p.poly([aa[i], aa[(i + 1) % n], bb[(i + 1) % n], bb[i]], IRONL, (0, 0, 1))
        p.poly(rg(2.1, 1.1), IROND, (0, 0, 1))
        for i in range(4):
            e = TAU * i / 4 + 0.4
            p.spike((math.cos(e) * 2.5, math.sin(e) * 2.5, 1.1), (math.cos(e) * 3.0, math.sin(e) * 3.0, 2.7), 0.26, n=4, col=IRONL)
        p.rock((0, 0, 0.4), (3.4, 3.2, 3.2), STONED, cut=0.16, top=0.76)
    # winch at the rear with ropes to the arm
    p.log((-4.6, 7.6, 4.9), (4.6, 7.6, 4.9), 0.62, n=8, pal=WOODL)
    for sg in (-1, 1):
        p.cb((sg * 3.0, 7.6, 4.6), (1.0, 1.6, 2.0), WOOD, b=0.18)
        for e in (20, 80, 140):
            with p.at(T(sg * 4.45, 7.6, 4.9) @ Rx(e)):
                p.beam((0, -1.7, 0), (0, 1.7, 0), 0.3, 0.3, WOODD)
    for x in (-0.8, 0.0, 0.8):
        p.rope_round((x, 7.6, 4.9), (1, 0, 0), 0.64, 2, th=0.2, h=0.36)
    for x in (-0.5, 0.5):
        p.log((x, 7.3, 5.4), (x, 5.3, 13.6), 0.13, n=5, pal=[ROPE], cap=None)
    skull(p, T(0, -10.0, 3.5), 0.85, horns=1.6, jaw=False)
    for x, y, z, q in ((-1.1, 0.8, 0, 1.8), (1.0, 1.4, 0, 1.6), (0.0, 0.3, 1.2, 1.5)):
        p.rock((x, y, z), (q * 1.05, q, q * 0.95), STONED, m=Rz(x * 60), cut=0.16, top=0.8)


@builder("spiked-tower")
def _(p, g, r):
    # stepped storeys, slightly turned against each other
    lv = ((9.8, 0.0, 14.0, 4, 0), (8.6, 14.0, 26.0, 4, 3), (7.4, 26.0, 37.0, 4, -2), (8.7, 38.4, 43.6, 2, 0))
    for i, (h, z0, z1, rows, a) in enumerate(lv):
        with p.at(Rz(a)), g.at(Rz(a)):
            tier(p, h, z0, z1, rows, 50 + 5 * i, wide=(4.6, 6.6))
            if i < 3:
                iron_band(p, h + 0.15, z1 - 0.9, 1.5, 0.5)
                for f in range(4):
                    with p.at(Rz(90 * f)), g.at(Rz(90 * f)):
                        for x in (-h * (0.62 if i else 0.72), h * (0.62 if i else 0.72)):
                            q = (4.6, 5.0, 5.4)[i]
                            p.spike((x, -h, z1 - 0.9), (x * 1.12, -h - q, z1 + 1.4), 0.72, n=5, col=IRONL)
                        p.horn((-h, -h, z1 - 0.6), (-0.7, -0.7, 0.25), (0.05, 0.05, 1), (6.4, 5.8, 5.2)[i], 0.95, segs=6, collar=True)
                        if i:                                          # arrow slit with a dim glow
                            zc = (z0 + z1) / 2 - 0.4
                            if not (f == 0 and i == 1):
                                p.cb((0, -h - 0.10, zc), (2.2, 0.8, 4.6), [BASALT[3]], b=0.25)
                                p.poly([(-0.55, -h - 0.52, zc - 1.6), (0.55, -h - 0.52, zc - 1.6), (0.55, -h - 0.52, zc + 1.6), (-0.55, -h - 0.52, zc + 1.6)], hx("#1B1214"), (0, -1, 0), shade=False)
                                ember(g, [(-0.4, -h - 0.55, zc - 1.4), (0.4, -h - 0.55, zc - 1.4), (0.4, -h - 0.55, zc + 1.0), (-0.4, -h - 0.55, zc + 1.0)], (0, -1, 0), 0.3)
    rng = random.Random(9)
    for f in range(4):                                                   # boulder plinth
        with p.at(Rz(90 * f)):
            for k, x in enumerate((-8.4, -4.6, 4.6, 8.4)):
                if f == 0 and abs(x) < 5:
                    x *= 1.25
                w = rng.uniform(3.6, 4.6)
                p.cb((x, -10.4, w * 0.55), (w, 3.0, w * 1.15), STONED if k % 2 else BASALT, m=Rz(rng.uniform(-8, 8)), b=0.5, jit=0.16, taper=0.76)
            p.cb((-10.6, -10.6, 2.9), (4.4, 4.4, 5.8), STONED, m=Rz(rng.uniform(-10, 10)), b=0.6, jit=0.16, taper=0.72)
            p.spike((-12.6, -12.4, 0), (-13.6, -13.6, 6.0), 1.0)
    # door
    boards(p, (-2.4, -10.5, 0.6), (2.4, -10.5, 0.6), (2.4, -10.5, 8.0), (-2.4, -10.5, 8.0), 4, (0, -1, 0), WOODD, lip=0.2)
    for z in (2.2, 4.6, 7.0):
        p.cb((0, -10.9, z), (5.0, 0.4, 0.7), [IRON], b=0.1)
        for x in (-1.8, -0.6, 0.6, 1.8):
            p.cb((x, -11.15, z), (0.4, 0.3, 0.4), [IRONL], b=0.1)
    for sg in (-1, 1):
        p.cb((sg * 3.5, -10.7, 4.0), (2.0, 2.4, 8.0), STONED, b=0.4, jit=0.1)
        p.cb((sg * 1.9, -10.7, 9.0), (4.2, 2.6, 2.2), STONED, m=Ry(sg * 14), b=0.4, jit=0.1)
        p.horn((sg * 3.6, -11.9, 8.4), (sg * 0.7, -0.6, 0.2), (sg * -0.2, 0, 1), 4.6, 0.7, segs=5, collar=True)
    p.cb((0, -12.2, 0.4), (6.4, 3.0, 0.8), STONED, b=0.24, jit=0.08)
    skull(p, T(0, -12.1, 10.6), 1.35, jaw=False, tusk=1.3)
    p.beam((-3.8, -9.6, 25.2), (3.8, -9.6, 25.2), 0.9, 0.9, WOODL, end=CUT)
    banner(p, T(0, -9.9, 25.0), 5.8, 12.6, seed=11)
    # flared crown
    for f in range(4):
        with p.at(Rz(90 * f)):
            for x in (-5.4, 0, 5.4):
                p.cb((x, -7.9, 37.6), (2.0, 2.6, 2.2), BASALT, m=Rx(-24), b=0.34)
            for x in (-6.6, -2.2, 2.2, 6.6):
                p.cb((x, -8.0, 44.8), (3.2, 2.0, 2.6), STONED, b=0.4, jit=0.12)
            for x, h in ((-4.4, 51.0), (0.0, 53.4), (4.4, 51.0)):
                p.spike((x, -8.1, 43.4), (x * 1.08, -9.6, h), 0.85, n=5, col=IRONL)
            p.horn((-8.5, -8.5, 43.6), (-0.65, -0.65, 0.5), (0.12, 0.12, 1), 14.8, 1.5, segs=8, n=7, collar=True)
    iron_band(p, 8.85, 41.0, 1.5, 0.5, 4)
    p.cb((0, 0, 43.4), (16.4, 16.4, 0.7), [BASALT[2]], b=0.1)
    p.log((0, 0, 43.6), (0, 0, 46.0), 2.2, 1.8, n=8, pal=BASALT, cap=BASALT[3], rings=False)
    bowl(p, g, (0, 0, 45.8), 3.2, 2.4, 8.6, 6)


# ================================================================ volcano gorge set
CRYS = [hx(c) for c in ("#D2202A", "#C41A26", "#DE2C30")]
DRY = [hx(c) for c in ("#D9AE22", "#E6BE2E", "#CDA01C")]
DRYD, DRYL = hx("#9C7413"), hx("#F6DB5C")
SULF = [hx(c) for c in ("#E8BC1C", "#F2CB2C", "#DDAE16")]
PALE = [hx(c) for c in ("#8E8B98", "#9895A1", "#858290")]
BRONZE, BRONZED, BRONZEL = hx("#5E4130"), hx("#3F2B21"), hx("#80593F")


def twist(p, pts, r, turns, col=ROPE, n=5):
    """Rope of two strands wound round each other along pts; whole turns, so the ends of two pieces meet strand on strand."""
    pts = [V(q) for q in pts]
    N = len(pts) - 1
    for h in (0, 1):
        row = []
        for i, q in enumerate(pts):
            d = (pts[min(N, i + 1)] - pts[max(0, i - 1)]).normalized()
            s_ = d.cross(V((0, 0, 1)) if abs(d.z) < 0.95 else V((0, 1, 0))).normalized()
            a = TAU * turns * i / N + math.pi * h
            row.append(q + (s_ * math.cos(a) + d.cross(s_) * math.sin(a)) * r * 0.52)
        p.tube(row, [r * 0.62] * len(row), [mul(col, (1.02, 0.80)[h] * (1.0 if i % 2 else 0.93)) for i in range(len(row))], n)


def gem(p, x, y, r, h, lean, seed, z=0.0, pal=CRYS):
    """Six-sided crystal: narrow foot, widest below the shoulder, faceted point with bright cut faces."""
    rng = random.Random(seed)
    st, n = rng.uniform(0, TAU), 6
    base = p.pick(pal, 0.04)
    ring = lambda f, q: [V((x + lean[0] * f + math.cos(st + TAU * i / n) * r * q, y + lean[1] * f + math.sin(st + TAU * i / n) * r * q, z + h * f)) for i in range(n)]  # noqa: E731
    a, b = ring(-0.06, 0.70), ring(0.64, 1.0)
    tip = V((x + lean[0], y + lean[1], z + h))
    tone = [(0.72, 0.92, 1.14, 1.28, 1.02, 0.84)[(i + seed) % 6] for i in range(n)]
    for i in range(n):
        j = (i + 1) % n
        o = (a[i] + a[j] + b[i] + b[j]) / 4 - V((x + lean[0] * 0.3, y + lean[1] * 0.3, z + h * 0.3))
        o.z = 0
        lite = mix(mul(base, tone[i]), hx("#FF8A78"), 0.30 if tone[i] > 1 else 0.10)
        p.poly([a[i], a[j], b[j], b[i]], [mul(base, tone[i] * 0.78)] * 2 + [mul(base, tone[i])] * 2, o)
        p.poly([b[i], b[j], tip], lite, o + V((0, 0, 0.4)))


def tuft(p, x, y, r, h, n, seed, z=0.0):
    """Dry grass: broad pointed folded blades spreading from one point, ochre foot, bright yellow tips."""
    rng = random.Random(seed)
    for k in range(n):
        inner = k >= n * 0.62
        a = TAU * k / max(1, round(n * 0.62)) + rng.uniform(-0.25, 0.25)
        o, s_ = V((math.cos(a), math.sin(a), 0)), V((-math.sin(a), math.cos(a), 0))
        hh = h * (rng.uniform(0.86, 1.0) if inner else rng.uniform(0.45, 0.72))
        out = r * (rng.uniform(0.10, 0.34) if inner else rng.uniform(0.72, 1.0))
        w = r * rng.uniform(0.15, 0.20)
        c = V((x, y, z - 0.05)) + o * r * 0.10
        m = c + o * out * 0.42 + V((0, 0, hh * 0.46))
        t = c + o * out + V((0, 0, hh))
        up = (V((0, 0, 1)) * out + o * -hh).normalized()                     # upper side of the blade
        col = p.pick(DRY, 0.06)
        c0, c1, c2 = mix(DRYD, col, 0.25), col, mix(col, DRYL, 0.65)
        rid = m + up * w * 0.55
        for sg in (-1, 1):
            k_ = 1.08 if sg > 0 else 0.84
            e0, e1 = c + s_ * sg * w * 0.55, m + s_ * sg * w
            p.poly([c, e0, e1], [mul(c0, k_), mul(c0, k_), mul(c1, k_)], up + s_ * sg * 0.5)
            p.poly([c, e1, rid], [mul(c0, k_), mul(c1, k_), mul(c1, k_)], up + s_ * sg * 0.5)
            p.poly([rid, e1, t], [mul(c1, k_), mul(c1, k_), mul(c2, k_)], up + s_ * sg * 0.5)
        l_, q_ = c - s_ * w * 0.55, c + s_ * w * 0.55
        p.poly([l_, q_, m + s_ * w, m - s_ * w], [mul(c0, 0.8)] * 2 + [mul(c1, 0.8)] * 2, -up)
        p.poly([m - s_ * w, m + s_ * w, t], [mul(c1, 0.8), mul(c1, 0.8), mul(c2, 0.85)], -up)


@builder("lantern-post")
def _(p, g, r):
    p.cb((0, 0, 0.45), (3.3, 3.3, 0.9), PALE, b=0.18, jit=0.04)
    p.cb((0, 0, 2.55), (2.6, 2.6, 3.5), PALE, b=0.18, taper=0.84, jit=0.03)
    p.cb((0, 0, 4.75), (3.0, 3.0, 1.0), PALE, b=0.2, jit=0.04)
    for q, a in (((-1.29, 0.3, 3.0), -90), ((0.5, -1.29, 2.1), 0), ((1.26, -0.2, 3.3), 90)):          # chipped lines in the stone
        with p.at(T(*q) @ Rz(a)):
            p.slit((0, 0, 0), (0.5, 0, 1), (1, 0, -0.5), (0, -1, 0), 0.9, 0.12, mul(PALE[0], 0.55))
    p.cb((0, 0, 5.42), (2.3, 2.3, 0.34), [BRONZED], b=0.08)
    p.cb((0, 0, 5.68), (2.0, 2.0, 0.24), [BRONZE], b=0.06)
    h, z0, z1 = 0.84, 5.78, 7.50
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * h, sy * h, (z0 + z1) / 2), (0.30, 0.30, z1 - z0), [BRONZE], b=0.06)
    p.cb((0, 0, (z0 + z1) / 2), (1.30, 1.30, z1 - z0), [BRONZED], b=0.02)                             # dark core behind the panes: no view through
    for k in range(4):
        with p.at(Rz(90 * k)), g.at(Rz(90 * k)):
            for z in (z0 + 0.12, z1 - 0.12):
                p.cb((0, -h, z), (1.5, 0.24, 0.26), [BRONZE], b=0.04)
            y, zc = -h + 0.12, (z0 + z1) / 2
            O = [(-0.70, z0 + 0.22), (0.70, z0 + 0.22), (0.70, z1 - 0.22), (-0.70, z1 - 0.22)]
            I = [(-0.36, zc - 0.40), (0.36, zc - 0.40), (0.36, zc + 0.40), (-0.36, zc + 0.40)]
            for i in range(4):
                j = (i + 1) % 4
                g.poly([(O[i][0], y, O[i][1]), (O[j][0], y, O[j][1]), (I[j][0], y, I[j][1]), (I[i][0], y, I[i][1])], hx("#F08A18") if i % 2 else hx("#F79A20"), (0, -1, 0))
            g.poly([(x, y, z) for x, z in I], hx("#FFC23A"), (0, -1, 0))
            p.cb((0, y - 0.05, zc), (0.12, 0.10, z1 - z0 - 0.4), [BRONZE], b=0.02)                    # glazing bar
    p.cb((0, 0, 7.62), (2.7, 2.7, 0.28), [BRONZED], b=0.08)
    p.cb((0, 0, 8.08), (2.5, 2.5, 0.70), [BRONZE], b=0.06, taper=0.40)
    p.cb((0, 0, 8.55), (0.86, 0.86, 0.30), [BRONZEL], b=0.06)
    p.cb((0, 0, 8.94), (0.52, 0.52, 0.62), [BRONZE], b=0.10, taper=0.55)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * 1.24, sy * 1.24, 7.62), (0.34, 0.34, 0.40), [BRONZEL], b=0.06)


def crystal_foot(p, rocks):
    for x, y, w, d, h, a in rocks:
        p.rock((x, y, 0), (w, d, h), STONED, m=Rz(a), var=0.12)


@builder("crystal-red-a")
def _(p, g, r):
    crystal_foot(p, [(-0.2, 0.4, 4.6, 3.8, 1.2, 10), (2.0, -1.4, 2.2, 1.8, 0.9, 40), (-2.0, -1.5, 2.0, 2.2, 0.8, 70), (0.4, 2.3, 2.4, 1.6, 0.8, 0)])
    for i, (x, y, q, h, l_) in enumerate(((0.0, 0.3, 0.92, 4.1, (0.15, 0.1)), (-1.2, -0.2, 0.62, 2.6, (-1.0, -0.3)), (1.2, -0.3, 0.66, 2.7, (1.1, -0.5)), (0.3, 1.4, 0.55, 2.1, (0.3, 1.1)), (-0.3, -1.3, 0.42, 1.4, (-0.2, -0.9)))):
        gem(p, x, y, q, h, l_, 3 + i, z=0.6)


@builder("crystal-red-b")
def _(p, g, r):
    crystal_foot(p, [(-0.2, 0.3, 4.0, 3.0, 1.0, 5), (1.7, -0.9, 1.9, 1.7, 1.1, 30), (-1.9, -0.6, 1.6, 1.8, 0.7, 60)])
    gem(p, -0.5, 0.3, 1.02, 4.5, (-0.25, 0.1), 12, z=0.5)
    gem(p, 0.9, 0.1, 0.70, 2.9, (1.5, -0.2), 7, z=0.5)
    gem(p, -0.6, -1.1, 0.36, 1.3, (-0.5, -0.5), 9, z=0.3)


@builder("crystal-red-c")
def _(p, g, r):
    crystal_foot(p, [(-1.7, 0.3, 2.4, 2.8, 1.0, 12), (1.7, 0.2, 2.4, 2.6, 1.1, -15), (0.0, 1.4, 2.6, 1.6, 0.8, 0)])
    for i in range(7):
        f = (i - 3) / 3
        gem(p, f * 0.9, -0.1 + 0.25 * (i % 2), 0.50 - 0.12 * abs(f) + 0.05 * (i % 2), 2.8 - 1.0 * abs(f) - 0.4 * (i % 2), (f * 1.5, -0.6 if i % 2 else 0.2), 20 + i, z=0.3)
    gem(p, 0.5, -1.3, 0.32, 1.1, (0.4, -0.6), 31, z=-0.1)


@builder("grass-dry-a")
def _(p, g, r):
    tuft(p, 0, 0, 1.95, 2.7, 13, 4)


@builder("grass-dry-b")
def _(p, g, r):
    rng = random.Random(8)
    n = 11
    turf = [mix(DRYD, PATH[0], 0.45), mix(DRYD, PATH[2], 0.55)]
    prism(p, [(math.cos(TAU * i / n) * 3.7 * rng.uniform(0.82, 1.03), math.sin(TAU * i / n) * 2.9 * rng.uniform(0.82, 1.03)) for i in range(n)], 0.0, 0.16, turf, bev=0.07)
    prism(p, [(0.4 + math.cos(TAU * i / 8) * 2.1 * rng.uniform(0.8, 1.05), 0.1 + math.sin(TAU * i / 8) * 1.6 * rng.uniform(0.8, 1.05)) for i in range(8)], 0.1, 0.28, [mul(turf[0], 1.14)], bev=0.07)
    tuft(p, -1.0, 0.5, 1.7, 2.25, 11, 5, 0.18)
    tuft(p, 1.7, -0.5, 1.35, 1.6, 10, 6, 0.18)
    tuft(p, 0.5, 1.5, 0.9, 1.1, 7, 7, 0.12)
    pebbles(p, 4, (-2.8, 2.6, -2.0, -1.0), STONE, 3, (0.3, 0.55), 0.1)


@builder("drawbridge")
def _(p, g, r):
    D = LAY.DRAW
    z = D["z"]
    p.cb((0, 0, 0.3), (16, 14.2, 0.6), [BASALT[2]], b=0.05)
    lava_flow(g, [(-8.3, 0, 6.2), (8.3, 0, 6.2)], 8)
    for x, y, w, d, s_ in ((-5.2, 2.6, 3.0, 2.4, 1), (2.6, -3.0, 2.8, 2.2, 2), (5.6, 3.2, 2.2, 2.0, 3)):
        crust(p, x, y, 2.5, w, d, s_)
    masonry(p, -8, 8, 0, z, -10.4, -7.14, [1.5, 1.45, 1.45], (3.0, 5.0), STONE, seed=5, jit=0.03, proud=0.0)
    masonry(p, -8, 8, 0, z, 8.24, 10.4, [1.5, 1.45, 1.45], (3.0, 5.0), STONE, seed=9, jit=0.03, proud=0.0)
    for y, d in ((-8.77, 3.0), (9.32, 1.9)):                                                          # dark core: no view through the joints
        p.cb((0, y, z / 2 - 0.1), (15.6, d, z - 0.3), [MORTAR], b=0.02)
    masonry(p, -8, 8, 0, 3.42, 7.0, 8.3, [1.7, 1.72], (3.4, 5.4), STONED, seed=3, jit=0.02, proud=0.0)
    for sg in (-1, 1):
        for i in range(5):                                                                            # steps 0.88 high
            y0 = -16 + 1.12 * i
            y1 = y0 + 1.14
            masonry(p, -5, 5, 0, 0.88 * (i + 0.62), *((y0, y1) if sg < 0 else (-y1, -y0)), [1], (2.6, 4.2), PALE, seed=20 + i + 7 * sg, jit=0.03, proud=0.0, b=0.13)
        for sx in (-1, 1):
            p.cb((sx * 6.5, sg * 11.72, 2.7), (2.96, 2.58, 5.4), STONE, b=0.34, jit=0.10, taper=0.93)
            p.cb((sx * 6.5, sg * 14.5, 1.8), (2.96, 2.94, 3.6), STONE, b=0.34, jit=0.08, taper=0.92)
    for sx in (-1, 1):
        x, y = sx * 6.15, -8.6
        p.cb((sx * 6.45, y, z + 0.55), (2.85, 2.7, 1.1), WOODD, b=0.16, grain=True)
        p.beam((x, y, z), (x, y, 20.7), 1.9, 1.9, WOOD, up=V((0, 1, 0)), bev=0.2, end=CUT)
        p.beam((sx * 7.55, y, z + 0.9), (sx * 6.75, y, 11.6), 0.75, 0.9, WOODD, up=V((0, 1, 0)))
        for zz, hh in ((19.2, 1.5), (7.0, 0.7)):
            p.cb((x, y, zz), (2.26, 2.26, hh), [IRON], b=0.10)
            for a in range(4):
                with p.at(T(x, y, zz) @ Rz(90 * a)):
                    for u in (-0.7, 0.7):
                        p.cb((u, -1.16, 0), (0.30, 0.20, 0.30), [IRONL], b=0.07)
        p.cb((x, y, 20.75), (2.2, 2.2, 0.5), WOODL, b=0.14, taper=0.8)
        q = D["ropes"][0 if sx < 0 else 1][0]                                                         # pulley: axle along x, rope end point on its front
        p.log((sx * 5.3, y + 0.0, 19.3), (sx * 4.62, y + 0.0, 19.3), 0.72, n=8, pal=[IRONL], cap=IRON, rings=False)
        p.rope_round((sx * 4.94, y, 19.3), (1, 0, 0), 0.72, turns=1, th=0.16, h=0.36)
        assert (V(q) - V((sx * 4.94, y, 19.3))).length < 0.9
        a, b = V((sx * 5.0, y - 0.6, 19.5)), V((sx * 6.4, -14.3, 3.8))
        twist(p, [a.lerp(b, i / 26) for i in range(27)], 0.24, 9)
        p.cb((sx * 6.4, -14.35, 3.72), (0.8, 0.8, 0.4), [IRON], b=0.1)
        p.tube([(sx * 6.4 + 0.42 * math.cos(TAU * i / 8), -14.3, 3.95 + 0.42 * math.sin(TAU * i / 8)) for i in range(9)], [0.12] * 9, [IRONL] * 9, 4)
        p.cb((sx * 4.76, D["y"] - 0.35, z + 0.12), (0.34, 1.2, 0.34), [IRON], b=0.08)                 # hinge bracket beside the deck root


@builder("drawbridge-deck")
def _(p, g, r):
    D = LAY.DRAW
    L_, H, t = D["length"], D["half"], D["t"]
    n = 11
    for i in range(n):
        y0 = 0.12 + (L_ - 0.24) * i / n
        w = (L_ - 0.24) / n
        p.cb((0, y0 + w / 2, -0.26), (2 * H - 1.5, w - 0.07, 0.42), WOOD if i % 3 else WOODL, b=0.09, var=0.12, grain=True)
    for sx in (-1, 1):
        p.cb((sx * (H - 0.45), L_ / 2, -t / 2 + 0.02), (0.88, L_ - 0.06, t - 0.08), WOODD, b=0.12, grain=True)
        for y in (0.72, L_ - 0.72):
            p.cb((sx * (H - 0.48), y, -t / 2 + 0.03), (0.96, 1.40, t - 0.02), [IRON], b=0.08)
            for d in (-0.4, 0.4):
                p.cb((sx * (H - 0.48), y + d, 0.03), (0.26, 0.26, 0.12), [IRONL], b=0.03)
        q = V(D["ropes"][0 if sx < 0 else 1][1])
        p.tube([(q.x, q.y + 0.3 * math.cos(math.pi * i / 6), 0.0 + 0.07 * math.sin(math.pi * i / 6)) for i in range(7)], [0.07] * 7, [IRONL] * 7, 4)
    for y in (2.6, 7.5, 12.4):
        p.cb((0, y, -0.66), (2 * H - 1.6, 0.9, 0.42), WOODD, b=0.08, grain=True)


@builder("winch")
def _(p, g, r):
    masonry(p, -3.6, 2.8, 0, 1.4, -1.9, 1.9, [1], (1.9, 2.5), PALE, seed=4, jit=0.05, b=0.2, proud=0.1)
    zc = 4.15
    for x in (-2.75, 1.95):
        p.cb((x, 0, 1.68), (1.55, 2.0, 0.56), [IRONL], b=0.10)
        p.beam((x, 0, 1.6), (x, 0, 6.05), 1.12, 1.6, WOOD, up=V((0, 1, 0)), bev=0.14)
        p.cb((x, 0, 6.02), (1.36, 1.84, 0.62), [IRONL], b=0.12)
        for u in (-0.55, 0.55):
            p.cb((x, u, 6.36), (0.28, 0.28, 0.12), [IRON], b=0.04)
            p.cb((x, -0.98, 6.02 + u * 0.25), (0.24, 0.16, 0.24), [IRON], b=0.04) if u > 0 else None
    p.cb((-0.4, 0, 1.75), (3.7, 1.0, 0.62), WOODD, b=0.1, grain=True)
    p.log((-2.4, 0, zc), (1.6, 0, zc), 0.55, n=8, pal=WOODD, cap=None)
    for x in (-1.95, 1.05):
        p.log((x - 0.02, 0, zc), (x + 0.20, 0, zc), 1.62, n=12, pal=[IROND], cap=IRON, rings=False)
    p.log((-1.75, 0, zc), (1.05, 0, zc), 1.12, n=12, pal=[ROPE], cap=None)
    for i in range(6):
        p.rope_round((-1.50 + 0.46 * i, 0, zc), (1, 0, 0), 1.10 + 0.05 * (i % 2), turns=1, n=12, th=0.20, h=0.46)
    twist(p, [V((0.1, 1.28, zc - 0.1)).lerp(V((0.1, 1.9, 1.5)), i / 8) for i in range(9)], 0.2, 2)
    p.log((2.4, 0, zc), (3.0, 0, zc), 0.62, n=8, pal=[IRON], cap=IRONL, rings=False)
    p.beam((2.98, 0, zc + 0.3), (2.98, -0.35, zc - 1.75), 0.34, 0.62, [IRONL], up=V((1, 0, 0)), bev=0.08)
    p.log((3.0, -0.33, zc - 1.6), (3.3, -0.33, zc - 1.6), 0.36, n=8, pal=[IRON], cap=IRONL, rings=False)
    p.log((3.25, -0.33, zc - 1.6), (4.6, -0.33, zc - 1.6), 0.30, 0.34, n=8, pal=WOODL, cap=CUT, rings=False)


def railing(p, sides, seed):
    rng = random.Random(seed)
    p.cb((0, 0, 0.42), (2.4, 2.4, 0.84), PALE, b=0.16, jit=0.03)
    p.cb((0, 0, 2.35), (1.75, 1.75, 3.1), PALE, b=0.16, taper=0.92, jit=0.03)
    p.cb((0, 0, 4.18), (2.15, 2.15, 0.62), PALE, b=0.18, jit=0.03)
    zr = lambda x: 2.35 + 1.05 * ((8 - abs(x)) / 7.1) ** 2  # noqa: E731
    for sg in sides:
        twist(p, [(sg * (8 - 7.2 * i / 24), 0, zr(8 - 7.2 * i / 24)) for i in range(25)], 0.34, 4, col=hx("#B9793C"), n=6)
        p.cb((sg * 0.92, 0, zr(0.9)), (0.30, 0.95, 0.95), [IRON], b=0.12)
        xs = [1.15, 3.3, 5.6, 8.0]
        for a, b in zip(xs, xs[1:]):
            p.cb((sg * (a + b) / 2, rng.uniform(-0.08, 0.08), 0.42), (b - a - (0.0 if b == 8.0 else 0.08), 1.5, rng.uniform(0.74, 0.92)), STONE, b=0.16, jit=0.0 if b == 8.0 else 0.04)


@builder("rope-railing")
def _(p, g, r):
    railing(p, (-1, 1), 3)


@builder("rope-railing-end")
def _(p, g, r):
    railing(p, (-1,), 5)


@builder("sulfur-vent")
def _(p, g, r):
    rng = random.Random(12)
    n = 11
    ring = lambda q, z, j=0.07: [V((math.cos(TAU * i / n) * q * rng.uniform(1 - j, 1 + j), math.sin(TAU * i / n) * q * 0.94 * rng.uniform(1 - j, 1 + j), z)) for i in range(n)]  # noqa: E731
    R0, R1, R2 = ring(4.0, 0.0), ring(3.2, 1.7), ring(2.2, 3.45, 0.04)
    tone = [rng.choice((0.84, 0.98, 1.12, 1.24)) for _ in range(n)]
    base = STONED[1]
    for A_, B_ in ((R0, R1), (R1, R2)):
        for i in range(n):
            j = (i + 1) % n
            o = (A_[i] + B_[j]) / 2
            for tr in ((A_[i], A_[j], B_[j]), (A_[i], B_[j], B_[i])):
                p.poly(tr, mul(base, tone[i] * rng.uniform(0.93, 1.07)), V((o.x, o.y, 1.5)))
    top = [v * 1.0 + V((0, 0, 0.33)) for v in R2]
    out = [V((v.x * 1.09, v.y * 1.09, 3.42)) for v in R2]
    inn = [V((v.x * 0.62, v.y * 0.62, 3.62)) for v in R2]
    low = [V((v.x * 0.50, v.y * 0.50, 1.9)) for v in R2]
    for i in range(n):
        j = (i + 1) % n
        o = V((top[i].x + top[j].x, top[i].y + top[j].y, 0)).normalized()
        c = p.pick(SULF, 0.06)
        p.poly([top[i], top[j], inn[j], inn[i]], mul(c, 1.10), (0, 0, 1))
        p.poly([out[i], out[j], top[j], top[i]], c, o + V((0, 0, 0.5)))
        p.poly([inn[i], inn[j], low[j], low[i]], [mul(SULF[2], 0.55)] * 2 + [CHAR[2]] * 2, -o)
        ln = (0.45, 0.95, 0.30, 0.80, 0.60, 0.25, 0.90, 0.40, 0.70, 0.35, 0.85)[i] * 1.7               # crust running down the facet, pointed
        f0 = lambda q, w: R2[i].lerp(R2[j], q).lerp(R1[i].lerp(R1[j], q), w) + o * 0.13 + V((0, 0, 0.06))  # noqa: E731, B023
        pts = [out[i], out[j], f0(0.84, ln * 0.28), f0(0.58, min(0.98, ln * 0.62)), f0(0.34, ln * 0.36), f0(0.10, ln * 0.18)]
        p.poly([pts[0], pts[1], pts[2], pts[5]], mul(c, 0.96), o + V((0, 0, 0.4)))
        p.poly([pts[5], pts[2], pts[3], pts[4]], mul(c, 0.88), o + V((0, 0, 0.4)))
        p.poly([pts[3], pts[2], f0(0.84, ln * 0.28) - o * 0.2, f0(0.58, min(0.98, ln * 0.62)) - o * 0.2], mul(c, 0.7), -V((0, 0, 1)) + o * 0.2)
        p.poly([pts[4], pts[3], f0(0.58, min(0.98, ln * 0.62)) - o * 0.2, f0(0.34, ln * 0.36) - o * 0.2], mul(c, 0.7), -V((0, 0, 1)) + o * 0.2)
    p.poly(low, CHAR[2], (0, 0, 1))
    for k, (x, y, q) in enumerate(((3.4, -2.5, 1.8), (-3.7, -1.7, 1.45), (-1.2, -3.6, 1.4), (2.6, 3.0, 1.5), (-3.0, 2.9, 1.2))):
        m_ = 7
        prism(p, [(x + math.cos(TAU * i / m_ + k) * q * rng.uniform(0.75, 1.05), y + math.sin(TAU * i / m_ + k) * q * 0.8 * rng.uniform(0.75, 1.05)) for i in range(m_)], 0.0, 0.24 + 0.05 * (k % 2), SULF, bev=0.09)
    for x, y, w, a in ((3.9, 0.9, 1.5, 20), (-2.3, -3.1, 1.1, 50), (1.2, -4.0, 0.9, 10), (-4.2, 0.9, 1.0, 80)):
        p.rock((x, y, 0), (w * 1.2, w, w * 0.8), STONED, m=Rz(a))


def sweep_check(frame_part, deck):
    """Mesh test of the drawbridge: the deck turned from 0 to the raised angle never cuts the frame."""
    from mathutils.bvhtree import BVHTree

    def tree(part, m):
        vs, fs = [], []
        for pts, _c in part.faces:
            fs.append(tuple(range(len(vs), len(vs) + len(pts))))
            vs += [m @ q for q in pts]
        return BVHTree.FromPolygons(vs, fs), vs, fs
    D = LAY.DRAW
    fixed = tree(frame_part, Matrix.Identity(4))[0]
    for i in range(int(D["up"] / 3) + 1):
        t, vs, fs = tree(deck, T(0, D["y"], D["z"]) @ Rx(3 * i))
        hit = fixed.overlap(t)
        if hit:
            q = vs[fs[hit[0][1]][0]]
            return f"deck mesh cuts the frame at {3 * i} degrees ({len(hit)} pairs near {tuple(round(v, 2) for v in q)})"
    return None


# ================================================================ output
def boxes_to_collision(b, mod, first):
    for bx in mod["boxes"]:
        rot_ = (math.radians(bx.pitch), math.radians(bx.roll), math.radians(bx.yaw))
        b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], first, rot_)


def build(key, replace, sizes):
    mod = LAY.modules()[key]
    aid = LAY.PREFIX + key
    seed = sum(ord(c) * (i + 3) for i, c in enumerate(key)) % 9973
    p, g = Part("body", seed), Part("glow", seed + 1, glow=True, ao=False)
    g.name = "lava" if key.startswith("lava") or key in ("ground-cracked", "drawbridge") else "fire"
    BUILD[key](p, g, mod)
    parts = [q for a in (p, g) if a.faces for q in a.split()]
    lo = [min(v[i] for q in parts for f in q.faces for v in f[0]) for i in range(3)]
    hi = [max(v[i] for q in parts for f in q.faces for v in f[0]) for i in range(3)]
    want = mod["size"]
    dims = (hi[0] - lo[0], hi[1] - lo[1], hi[2] - (lo[2] if mod["leaf"] else 0))
    bad = [f"{'xyz'[i]} {dims[i]:.1f} (layout {want[i]})" for i in range(3) if abs(dims[i] - want[i]) > max(0.7, want[i] * 0.06)]
    sizes[key] = (tuple(round(d, 1) for d in dims), tuple(round(v, 2) for v in lo), bad)
    if mod["leaf"]:
        fr = next(k for k, q in LAY.modules().items() if q["draw"] and q["draw"]["leaf"] == key)
        q = Part("frame", 1)
        BUILD[fr](q, Part("lava", 1, glow=True, ao=False), LAY.modules()[fr])
        bad += [x for x in [sweep_check(q, p)] if x]
    if mod["cells"] and mod["sockets"]:                       # join faces: the mesh must reach the join edge, and only a hair beyond it is allowed on joined axes
        nx, ny = LAY.cells_wh(mod)
        for s in mod["sockets"]:
            if s[0] in ("palisade", "stonework", "rampart", "railing"):
                ax, sg = (0, 1 if s[4] == 0 else -1) if s[4] % 180 == 0 else (1, 1 if s[4] == 90 else -1)
                reach = hi[ax] if sg > 0 else -lo[ax]
                if reach < 8 * (nx, ny)[ax] - 0.35:
                    bad.append(f"mesh ends at {reach:.2f} before the join edge {'xy'[ax]}{'+' if sg > 0 else '-'}")
    if bad and "--draft" not in sys.argv:
        raise SystemExit(f"{aid}: " + "; ".join(bad))
    tris = sum(q.tris() for q in parts)
    b = L.Build(aid, "Toy Orc " + mod["title"].title(), max_tris=LAY.MAX_TRIS * len(parts), xy_tol=(30.0 if mod["leaf"] else 4.0 if key == "rope-railing-end" else 3.0) * S,
                props={**({"eldoria_waive": "min Z"} if key == "rope-bridge" or mod["leaf"] else {}), "eldoria_world": "orc", "eldoria_solid": False, "eldoria_ground_embed": 0.6 * S, "eldoria_kit": "toy orc landscape"})
    bvh = bvh_of(parts)
    for q in parts:
        if q.tris() > LAY.MAX_TRIS:
            raise SystemExit(f"{aid}: mesh {q.name} has {q.tris()} triangles")
        b.module(q.name, [q.emit(b.a, bvh)], (0, 0, 0), (1, 1, 1), "glow" if q.glow else "body")
    boxes_to_collision(b, mod, parts[0].name)
    extra = dict(description=mod["summary"] + ".", generator=LAY.GEN, pivot=LAY.PIVOT if not mod["leaf"] else "hinge line (X axis) at the top edge of the deck root; the deck lies along +Y (towards the rear)", max_triangles=LAY.MAX_TRIS,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Module list, rules and review record: docs/TOY-ORC-LANDSCAPE.md.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    n = len(parts)
    spec["maxTriangles"] = LAY.MAX_TRIS * n
    spec["maxTrianglesPerMesh"] = LAY.MAX_TRIS
    spec["budgetBasis"] = f"hard limit {LAY.MAX_TRIS} triangles per mesh x {n} meshes (docs/TOY-ORC-LANDSCAPE.md)"
    spec["subcategory"], spec["realm"], spec["group"] = mod["cat"], "orc", "toy orc landscape"
    spec["textures"] = None
    spec["exportVertexColor"] = True
    hz = [x.name for x in mod["boxes"] if x.hazard]
    spec["collision"]["note"] = (("boxes only, single source tools/gen/toy_orc_landscape_layout.py, Roblox data tools/studio/toy_orc_landscape_data.luau" if mod["boxes"] else "no collision (scattered dressing)")
                                 + (f"; non-solid hazard volumes: {', '.join(hz)}" if hz else "") + ("; barrier: tops <= 3.8 or >= 15 studs, one box per fence segment" if mod["barrier"] else ""))
    if mod["cells"]:
        spec["grid"] = {"cellStuds": LAY.CELL, "cells": [list(c) for c in mod["cells"]], "sockets": [dict(type=s[0], position=list(s[1:4]), directionDeg=s[4]) for s in mod["sockets"]]}
    if mod["draw"]:
        d = mod["draw"]
        spec["leaves"] = [dict(name="deck", asset=LAY.PREFIX + d["leaf"], hinge=[0, d["y"], d["z"]], axis=d["axis"], loweredDeg=0, raisedDeg=d["up"], note="Blender frame; +angle about +X lifts the deck; colliders per state in tools/studio/toy_orc_landscape_data.luau")]
    spec["colour"] = {"method": "flat palette colour per face x tint x ambient occlusion in the vertex colour attribute Col (sRGB), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)",
                      "material": f"{FLAT} (white, no texture)", "glowMeshes": [q.name for q in parts if q.glow],
                      "glowNote": f"{GLOW}: white material, amber tones in the vertex colour; set the MeshPart material to Neon in Studio" if any(q.glow for q in parts) else None,
                      "studioStatus": "not uploaded, not imported; vertex colour look in Studio not checked for this kit"}
    spec["provenance"] = ("procedural (generated from code; no third-party meshes or textures; the owner's design sheets were used as private style reference only, "
                          "nothing copied, traced or embedded)")
    spec["approval"] = "candidate - not uploaded, not imported, not placed, not walk-tested; no owner approval recorded"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    objs = [o for o in b.a.collection.objects if o.type == "MESH"]
    L.export_glb(L.REPO / "assets/export" / f"{aid}.glb", objs)
    return rep["dimensions_studs"], tris, [(q.name, q.tris()) for q in parts]


def sidecar(key):
    """Create the catalogue sidecar once; an existing one may carry hand-written notes and is never touched."""
    mod = LAY.modules()[key]
    aid = LAY.PREFIX + key
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        return
    place = dict(mod["place"])
    if "goesWith" in place:
        place["goesWith"] = [LAY.PREFIX + k for k in place["goesWith"] if k != key]
    olds = [f"Replaces the look of {o} ({st}); pivot = old position + ({off[0]:g}, {off[1]:g}) in the Blender frame of the old model." for o, new, off, st, _n in LAY.MAPPING if key in new]
    data = {"id": aid, "summary": mod["summary"] + ".", "category": mod["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", "landscape", *mod["tags"]}), "ids": [], "placement": place,
            "notes": f"Pivot, front, sockets and collision: assets/specs/{aid}.json. Kit rules, sample scene and review record: docs/TOY-ORC-LANDSCAPE.md. Built only: not uploaded, not imported, not placed, not walk-tested. "
                     "No owner approval of the design is recorded. " + (" ".join(olds) or ("Part of the volcano gorge set; replaces no old model." if key in LAY.GORGE else "") or "Meant to replace the look of the trim-textured env-ashlands-* pieces.") + " Old files and uploads stay untouched."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    mods = LAY.modules()
    if "--list" in argv:
        print("\n".join(LAY.PREFIX + k for k in mods))
        return
    names = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(mods)
    missing = [k for k in mods if k not in BUILD]
    if missing:
        print("NO BUILDER YET:", ", ".join(missing))
    failed, sizes = [], {}
    for n in names:
        n = n.replace(LAY.PREFIX, "")
        if n not in BUILD:
            failed.append(f"{n}: no builder")
            continue
        try:
            dims, tris, per = build(n, "--replace" in argv, sizes)
        except SystemExit as e:
            failed.append(str(e))
            continue
        if "--draft" not in argv:
            sidecar(n)
        print("TOYORC", LAY.PREFIX + n, tris, dims, per, "SIZE " + "; ".join(sizes[n][2]) if sizes[n][2] else "")
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
