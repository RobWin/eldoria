"""Toy orc gate village kit (env-toyorc-*, outer orc zone): tusk gate, chain ramp, flank, lookout, tall banner, fire plinths, round huts, warm ground, tufts.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_gate.py -- [--only key,key] [--replace] [--draft] [--list]

Same output files per id as tools/gen/toy_orc_landscape.py. Ids, sizes, sockets and colliders come from the bpy-free toy_orc_gate_layout.py; primitives,
palette and shared assemblies from the landscape kit. Geometry only from code; the arrangement follows a private owner reference; no picture is stored in the repo. Notes: docs/TOY-ORC-GATE.md.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402

import toy_orc_gate_layout as LAY  # noqa: E402
from toy_orc_landscape import boards, boxes_to_collision, chain, coals, crate, earth, prism, ragged_roof  # noqa: E402,F401
from toy_orc_landscape_geo import (BONE, BONED, CUT, FLAT, G_AMBER, G_HOT, G_ORANGE, G_RED, G_RIM, GLOW, IRON, IROND, IRONL, LEATHER, MORTAR, RED, REDD, REDL, S, STONE, TAU, TIP, V, WOOD,  # noqa: E402
                                   WOODD, WOODL, Part, Rx, Ry, Rz, T, banner, bvh_of, emblem, fire, frame, hx, masonry, mix, mul)

BUILD = {}
GATE = [hx(c) for c in ("#59555F", "#625E68", "#504C56", "#6B6771")]           # gate masonry: grey violet, between STONE and STONED
RING = [hx(c) for c in ("#6A6670", "#736F79", "#615D67")]                      # arch stones, a step lighter
TIMB = [hx(c) for c in ("#7A4A2C", "#855232", "#6F4227", "#8C5936")]           # warm red-brown timber
DIRT = [hx(c) for c in ("#84614D", "#896651", "#805D49", "#8E6B55")]
BRICK, IVORY = hx("#98352C"), hx("#E9D8B6")
GRAS = [hx(c) for c in ("#76803A", "#7F8A40", "#6E7836")]
STRAW = [hx(c) for c in ("#C99A56", "#D6A961", "#BB8B4A", "#DDB46E")]
BLADE = [hx(c) for c in ("#7C9A34", "#88A83A", "#6F8C2E")]
LAMP = (G_ORANGE, G_AMBER, G_HOT)


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


# ================================================================ small shared pieces
def rivet(p, c, n=(0, -1, 0), s=0.34):
    """Pyramid-headed rivet at c on a face with normal n."""
    with p.at(frame(c, V(c) + V(n))):
        p.cb((0, 0, 0.02), (s, s, s * 0.7), [IRONL], b=s * 0.2)


def plate(p, c, w, h, t=0.22, col=None, n=4, m=None):
    """Iron plate in the x-z plane, facing -Y, with n corner rivets."""
    with p.at(T(*c) @ (m or T())):
        p.cb((0, 0, 0), (w, t, h), col or [IRON, IROND], b=0.07)
        pts = [(-1, -1), (1, -1), (1, 1), (-1, 1)] if n == 4 else [(-1, 0), (1, 0)]
        for a, b in pts:
            rivet(p, (a * (w / 2 - 0.32), -t / 2, b * (h / 2 - 0.32)), s=0.28)


def strap(p, a, axis, w, d, ln=0.8, t=0.16, up=V((0, 0, 1)), studs=True):
    """Iron strap round a square timber (w across, d along up) at a."""
    a = V(a)
    with p.at(frame(a, a + V(axis), up)):
        p.cb((0, 0, 0), (w + 2 * t, d + 2 * t, ln), [IRON, IROND], b=0.08)
        if studs:
            for sx, sy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                rivet(p, (sx * (w / 2 + t), sy * (d / 2 + t), 0), (sx, sy, 0), min(0.32, ln * 0.4))


def tusk(p, pts, radii, n=9, collar=None):
    """Big ivory tusk along pts, darker at the root; collar = index of the segment that gets a riveted iron band."""
    N = len(pts)
    cols = [mix(mul(BONED, 0.72), IVORY, min(1.0, i / (N - 1) * 1.5)) for i in range(N)]
    p.tube(pts, radii, cols, n, tint=0.05)
    if collar is not None:
        a, b, r = V(pts[collar]), V(pts[collar + 1]), max(radii[collar], radii[collar + 1])
        ln = (b - a).length
        with p.at(frame(a, b)):
            def rg(q, z):
                return [V((math.cos(TAU * i / 8 + 0.39) * q, math.sin(TAU * i / 8 + 0.39) * q, z)) for i in range(8)]
            p.loft([rg(r * 1.10, 0), rg(r * 1.20, 0.14), rg(r * 1.20, ln - 0.14), rg(r * 1.10, ln)], [IROND, IRON, IRON, IRONL])
            for i in range(8):
                t_ = TAU * i / 8 + TAU / 16 + 0.39
                d = V((math.cos(t_), math.sin(t_), 0))
                rivet(p, d * r * 1.12 + V((0, 0, ln / 2)), d, 0.42)


def pillar(p, x, y0, y1, w, z1, rows, seed, pal=GATE, flare=0.5):
    """Free stone pillar of single big blocks, wider at the foot."""
    rng = random.Random(seed)
    z = 0.0
    for i, h in enumerate(rows):
        h = h * z1 / sum(rows)
        k = flare * (1 - i / len(rows))
        p.cb((x + rng.uniform(-0.08, 0.08), (y0 + y1) / 2 - k / 2, z + h / 2), (w + 2 * k, y1 - y0 + k, h - 0.06), pal, b=0.26, jit=0.09, taper=(0.95, 0.97))
        z += h


def window(p, g, m, w=1.7, h=1.9):
    """Lit window facing -Y at m: timber frame with sill, a cross bar and panes that go from orange at the rim to a hot core."""
    with p.at(m), g.at(m):
        for x0, x1 in ((-w / 2, 0), (0, w / 2)):
            for z0, z1 in ((-h / 2, 0), (0, h / 2)):
                q = [V((x0, -0.12, z0)), V((x1, -0.12, z0)), V((x1, -0.12, z1)), V((x0, -0.12, z1))]
                c = V((x0 + (x1 - x0) * (0.7 if x0 < 0 else 0.3), -0.12, z0 + (z1 - z0) * (0.75 if z0 < 0 else 0.25)))
                for i in range(4):
                    g.poly([c, q[i], q[(i + 1) % 4]], [LAMP[2], LAMP[0] if i % 2 else LAMP[1], LAMP[0]], (0, -1, 0))
        for sg in (-1, 1):
            p.cb((sg * (w / 2 + 0.18), -0.22, 0), (0.42, 0.55, h + 0.5), WOODD, b=0.08)
        p.cb((0, -0.24, h / 2 + 0.22), (w + 1.0, 0.62, 0.44), WOODD, b=0.08)
        p.cb((0, -0.30, -h / 2 - 0.22), (w + 1.2, 0.8, 0.44), TIMB, b=0.08)
        p.cb((0, -0.2, 0), (0.2, 0.2, h), WOODD, b=0.03)
        p.cb((0, -0.2, 0), (w, 0.2, 0.2), WOODD, b=0.03)


_MARK = [(0, 0.38), (0.20, 0.45), (0.36, 0.42), (0.60, 0.60), (0.68, 0.84), (0.60, 1.18), (0.93, 0.88), (0.96, 0.54), (0.76, 0.26), (0.52, 0.14), (0.55, -0.02), (0.45, -0.20), (0.30, -0.34), (0.36, -0.78), (0.20, -0.62), (0.13, -1.08), (0.0, -0.80)]


def mark(p, m, s, th=0.10):
    """Pale horned beast skull with a long muzzle and hanging tusks, faces -Y, about 2.3 s high."""
    with p.at(m):
        p.flat([(x * s, z * s) for x, z in _MARK] + [(-x * s, z * s) for x, z in reversed(_MARK[1:-1])], -th, 0.0, IVORY, 0.72)
        for sg in (-1, 1):
            for q in (((0.10, -0.03), (0.44, 0.14), (0.38, -0.08), (0.18, -0.15)), ((0.04, -0.40), (0.13, -0.50), (0.05, -0.62))):
                p.flat([(sg * x * s, z * s) for x, z in q], -th - 0.05, -th, REDD)


def flag(p, m, w, h, s, seed):
    """Ragged brick-red banner with the horned skull."""
    banner(p, m, w, h, teeth=3, emb=False, seed=seed, col=BRICK, depth=0.14)
    mark(p, m @ T(0, -0.30, -h * 0.40), s)


def stave_basket(p, g, z, r=1.15, h=1.55, flame=2.3, seed=3):
    """Fire basket of timber staves in two iron hoops, foot at height z; the glow shows between the staves."""
    n = 9
    def rg(q, zz, k=n):
        return [V((math.cos(TAU * (i + 0.5) / k) * q, math.sin(TAU * (i + 0.5) / k) * q, zz)) for i in range(k)]
    p.cb((0, 0, z + 0.14), (r * 1.7, r * 1.7, 0.28), [IROND], b=0.06)
    g.loft([rg(r * 0.70, z + 0.28), rg(r * 0.80, z + h * 0.5), rg(r * 0.86, z + h * 0.86)], [G_RED, G_AMBER, G_HOT], caps=(False, True))
    for i in range(n):
        a = TAU * i / n
        d = V((math.cos(a), math.sin(a), 0))
        p.beam(d * r * 0.84 + V((0, 0, z + 0.16)), d * r * 1.10 + V((0, 0, z + h * (1.06 if i % 2 else 0.96))), 0.50, 0.24, TIMB, up=d, end=None)
    for f, q in ((0.24, 0.99), (0.74, 1.14)):
        lo = [(v.x, v.y) for v in rg(r * q, 0, 12)]
        p.band(T(0, 0, z + h * f), lo, 1, th=0.10, h=0.30, col=IRON)
    coals(p, g, (0, 0, z + h * 0.84), r * 0.80, 8, seed, 0.46)
    fire(g, (0, 0, z + h * 0.86), r * 0.86, flame, 7, seed)


def blades(p, x, y, r, h, n, seed):
    """Tuft of broad folded pointed blades, dark foot and light tips."""
    rng = random.Random(seed)
    for k in range(n):
        inner = k >= n * 0.6
        a = TAU * k / max(1, round(n * 0.6)) + rng.uniform(-0.3, 0.3)
        o, s = V((math.cos(a), math.sin(a), 0)), V((-math.sin(a), math.cos(a), 0))
        hh, out, w = h * (rng.uniform(0.85, 1.0) if inner else rng.uniform(0.45, 0.72)), r * (rng.uniform(0.08, 0.32) if inner else rng.uniform(0.7, 1.0)), r * rng.uniform(0.13, 0.18)
        c = V((x, y, -0.05)) + o * r * 0.08
        m, t = c + o * out * 0.45 + V((0, 0, hh * 0.5)), c + o * out + V((0, 0, hh))
        up = (V((0, 0, 1)) * out - o * hh).normalized()
        col = p.pick(BLADE, 0.06)
        c0, c2 = mul(col, 0.74), mix(col, hx("#CBD66A"), 0.6)
        for sg in (-1, 1):
            q = 1.08 if sg > 0 else 0.86
            p.poly([c + s * sg * w * 0.5, m + s * sg * w, m + up * w * 0.5, c], [mul(c0, q), mul(col, q), mul(col, q), mul(c0, q)], up + s * sg * 0.4)
            p.poly([m + s * sg * w, t, m + up * w * 0.5], [mul(col, q), mul(c2, q), mul(col, q)], up + s * sg * 0.4)
        p.poly([c - s * w * 0.5, c + s * w * 0.5, m + s * w, t, m - s * w], mul(col, 0.74), -up)


# ================================================================ gate
def gate_front(p, rear=False):
    """Everything that hangs on one face of the gate, facing -Y at y = -3.4; the rear is plainer."""
    # timber beam over the arch with straps, two struts across the arch stones
    p.beam((-8.9, -4.0, 15.0), (0.3, -4.0, 15.2), 1.5, 1.7, TIMB, end=CUT)
    p.beam((0.1, -4.1, 15.25), (8.9, -4.1, 14.95), 1.5, 1.7, TIMB, end=CUT)
    for x in (-6.2, -3.2, 3.2, 6.2):
        strap(p, (x, -4.05, 15.1), (1, 0, 0), 1.5, 1.7, 0.7)
    for sg in (-1, 1):
        a = math.radians(27)
        u = V((sg * math.sin(a), 0, math.cos(a)))
        c = V((0, -4.75, LAY.ARCH["z"]))
        p.beam(c + u * 6.1, c + u * 9.4, 1.35, 0.7, TIMB, up=V((0, -1, 0)), end=CUT)
        for q in (6.7, 8.7):
            rivet(p, c + u * q + V((0, -0.36, 0)), s=0.42)


@builder("gate-tusk")
def _(p, g, r):
    R, Z, W = LAY.ARCH["r"], LAY.ARCH["z"], LAY.ARCH["ring"]
    # core behind the joints
    for sg in (-1, 1):
        p.cb((sg * 12.3, 0, 7.2), (7.0, 5.6, 14.4), [MORTAR], b=0.02)
    p.cb((0, 0, 15.2), (18.0, 5.4, 2.4), [MORTAR], b=0.02)
    for sg in (-1, 1):                                        # closes the corners between the round arch and the square masonry
        p.cb((sg * 7.9, 0, 12.9), (2.6, 5.8, 3.4), GATE, b=0.2)
        p.cb((sg * 5.3, 0, 13.9), (2.8, 5.8, 1.6), GATE, b=0.2)

    def hole(a, c, z0, z1):                                   # blocks that would reach into the arch stones stay out
        x = 0.0 if a < 0 < c else min(abs(a), abs(c))
        return math.hypot(x, max(0.0, max(z0 - Z, 0))) < R + 1.25 if z1 > Z else x < R + 1.4
    for sg in (-1, 1):
        x0, x1 = sorted((sg * 7.9, sg * 16.0))
        masonry(p, x0, x1, 0, 14.6, -3.2, 3.2, [3.2, 2.9, 2.9, 2.8, 2.8], (2.4, 4.0), GATE, seed=21 + sg, jit=0.09, b=0.30, hole=hole)
    masonry(p, -9.6, 9.6, 13.2, 16.5, -3.0, 3.0, [1.6, 1.7], (2.6, 4.2), GATE, seed=8, jit=0.09, b=0.30)
    # stepped crest
    for x, w, z0, h in ((-14.2, 3.2, 14.4, 1.5), (-10.7, 3.0, 14.4, 2.3), (-7.2, 3.0, 16.3, 1.5), (-4.0, 3.5, 16.3, 2.5), (0, 4.6, 16.3, 3.0), (4.1, 3.6, 16.3, 2.6), (7.3, 2.9, 16.3, 1.4), (10.8, 3.1, 14.4, 2.2), (14.3, 3.2, 14.4, 1.6)):
        p.cb((x, 0, z0 + h / 2), (w, 5.4, h), GATE, b=0.38, jit=0.12, taper=(0.9, 0.9))
    # arch stones: full depth, so the passage has a clean stone lining
    n = 11
    da = math.pi / n
    for i in range(n):
        th = 90 - math.degrees(da * (i + 0.5))
        w = W + (0.35 if i % 2 else 0.0)
        with p.at(T(0, 0, Z) @ Ry(th)):
            p.cb((0, 0, R + w / 2), (2 * R * math.tan(da / 2) * 0.995, 9.0 + (0.5 if i % 2 else 0), w), RING, b=0.24, jit=0.04, taper=((R + w) / R, 1.0))
    for sg in (-1, 1):
        z = 0.0
        for i, (h, w) in enumerate(((2.3, 3.5), (1.9, 3.0), (1.8, 2.7))):
            p.cb((sg * (R + w / 2), 0, z + h / 2), (w, 9.7 - i * 0.3, h - 0.05), RING, b=0.26, jit=0.05)
            z += h
        # great tusk in its collar, one per side, front face
        pts = [(sg * x, y, zz) for x, y, zz in ((7.1, -4.7, 10.0), (7.9, -5.0, 11.1), (8.7, -5.2, 12.4), (9.35, -5.3, 13.8), (9.6, -5.25, 15.2), (9.3, -5.1, 16.7), (8.5, -4.9, 18.0), (7.2, -4.7, 19.0))]
        tusk(p, pts, [1.05, 1.32, 1.50, 1.52, 1.36, 1.02, 0.60, 0.0], collar=1)
        # stone pillar with an iron cap and a timber head
        pillar(p, sg * 13.3, -4.9, -2.6, 2.9, 12.4, (3.0, 2.6, 2.4, 2.3, 2.1), 5 + sg)
        p.cb((sg * 13.3, -3.7, 13.2), (3.7, 3.2, 1.9), [IRON, IROND], b=0.16)
        for x in (-1.2, 1.2):
            for z in (12.7, 13.7):
                rivet(p, (sg * 13.3 + x, -5.3, z), s=0.42)
        p.beam((sg * 13.3, -3.7, 14.1), (sg * 13.3, -3.7, 16.2), 2.7, 2.5, TIMB, up=V((0, 1, 0)), taper=0.94)
        for x in (-0.65, 0.65):
            p.cb((sg * 13.3 + x, -3.7, 16.2), (1.15, 2.2, 0.3), TIMB, b=0.1)
        # side banner on a timber bar
        x = sg * 12.6
        p.beam((x - 2.1, -5.7, 11.6), (x + 2.1, -5.7, 11.6), 0.62, 0.62, TIMB, end=CUT)
        for e in (-1, 1):
            strap(p, (x + e * 1.75, -5.7, 11.6), (1, 0, 0), 0.62, 0.62, 0.45, 0.12)
            p.beam((x + e * 1.2, -5.6, 11.6), (x + e * 1.2, -4.4, 11.6), 0.4, 0.4, [IROND])
        flag(p, T(x, -5.85, 11.4), 3.3, 7.4, 1.35, 6 + sg)
    gate_front(p)
    with p.at(Rz(180)):
        gate_front(p, True)
        p.beam((-2.2, -5.0, 17.2), (2.2, -5.0, 17.2), 0.6, 0.6, TIMB, end=CUT)
        flag(p, T(0, -5.2, 17.0), 3.2, 4.3, 1.15, 9)
    # centre banner in an iron-tipped timber frame, two horns behind it
    for sg in (-1, 1):
        p.horn((sg * 1.7, -4.6, 16.2), (sg * 1.0, 0, 0.12), (sg * -0.12, 0, 1.0), 5.0, 0.78, segs=7, n=8)
        p.beam((sg * 1.95, -5.2, 13.2), (sg * 1.95, -5.2, 17.6), 0.5, 0.5, [IRON, IROND], up=V((0, 1, 0)))
        for z in (13.6, 17.1):
            rivet(p, (sg * 1.95, -5.45, z), s=0.3)
    p.beam((-2.4, -5.25, 17.4), (2.4, -5.25, 17.4), 0.62, 0.62, TIMB, end=CUT)
    flag(p, T(0, -5.5, 17.4), 3.5, 4.9, 1.38, 4)


@builder("gate-ramp")
def _(p, g, r):
    H, Y, RZ = LAY.RAMP["half"], LAY.RAMP["y"], LAY.RISE
    a = math.degrees(math.atan2(RZ, 2 * Y))
    ln = math.hypot(RZ, 2 * Y)
    with p.at(T(0, -Y, 0) @ Rx(a)):
        n = 9
        w = (2 * H - 0.7) / n
        for i in range(n):                                    # long planks, staggered cuts
            x = -H + 0.35 + w * (i + 0.5)
            cut = (6.4, 10.6, 8.2)[i % 3]
            for y0, y1 in ((0.0, cut), (cut, ln)):
                p.cb((x, (y0 + y1) / 2, -0.22), (w - 0.07, y1 - y0 - 0.06, 0.44), TIMB, b=0.07, jit=0.02, grain=True, var=0.10)
        for sg in (-1, 1):                                    # iron kerbs
            p.cb((sg * (H - 0.14), ln / 2, -0.10), (0.44, ln, 0.56), [IRON, IROND], b=0.10)
        for y in (0.45, 6.2, ln - 0.5):
            p.cb((0, y, -0.02), (2 * H, 0.95, 0.34), [IRON, IROND], b=0.10)
            for i in range(5):
                rivet(p, (-H + 1.1 + (2 * H - 2.2) * i / 4, y, 0.14), (0, 0, 1), 0.42)
    # stone cheeks under the deck
    for sg in (-1, 1):
        for y0, y1 in ((-3.4, 0.4), (0.4, 4.2), (4.2, 7.95)):
            h0 = (y0 + Y) * RZ / (2 * Y) - 0.34
            p.cb((sg * (H - 0.75), (y0 + y1) / 2, h0 / 2), (1.2, y1 - y0 - 0.06, h0), GATE, b=0.14, jit=0.04)
    p.cb((0, Y - 0.6, 0.9), (2 * H - 2.4, 1.1, 1.8), GATE, b=0.14)
    for sg in (-1, 1):                                        # bollards in iron shoes
        x = sg * 6.92
        p.cb((x, -7.4, 0.28), (2.0, 2.0, 0.56), [IRON, IROND], b=0.12)
        for e in (-1, 1):
            rivet(p, (x + e * 0.65, -8.4, 0.28), s=0.28)
        p.beam((x, -7.4, 0.4), (x, -7.4, 3.3), 1.62, 1.62, TIMB, up=V((0, 1, 0)))
        p.cb((x, -7.4, 3.36), (1.5, 1.5, 0.34), WOODL, b=0.14, taper=0.7)
    for (a_, b_) in LAY.CHAIN:
        p.cb(V(a_) + V((0, 0, -0.35)), (0.7, 0.9, 0.7), [IROND], b=0.12)
        chain(p, a_, b_, 1.12)
        p.cb(V(b_) + V((0, 0, 0.18)), (0.8, 0.8, 0.5), [IROND], b=0.1)


@builder("gate-flank")
def _(p, g, r):
    p.cb((0, 0, 4.4), (15.4, 2.8, 8.6), [MORTAR], b=0.02)
    masonry(p, -8, 8, 0, 9.0, -2.1, 2.1, [3.4, 3.0, 2.6], (2.8, 5.0), GATE, seed=41, jit=0.10, b=0.34)
    for x, w, h in ((-6.3, 3.3, 1.3), (-1.0, 2.8, 0.8), (5.6, 3.6, 1.6)):
        p.cb((x, 0, 8.9 + h / 2), (w, 4.1, h), GATE, b=0.32, jit=0.1, taper=0.9)
    # battered buttresses: low block solid, the upper ones lie back against the wall face
    for x, w, k in ((-4.7, 4.2, 1.0), (4.9, 3.6, 0.9)):
        p.cb((x, -2.75, 1.85), (w, 2.4 * k, 3.7), RING, b=0.34, jit=0.10, taper=(0.92, 0.88))
        p.cb((x + 0.1, -2.30, 5.0), (w * 0.84, 1.7, 2.7), RING, b=0.30, jit=0.10, taper=(0.90, 0.8))
        p.cb((x - 0.1, -2.15, 7.2), (w * 0.70, 1.3, 1.8), RING, b=0.28, jit=0.10, taper=(0.88, 0.7))
    # timber frame with iron plates
    p.beam((-8.0, -2.75, 9.5), (8.0, -2.75, 9.5), 1.1, 1.25, TIMB, end=CUT)
    for x in (-7.35, 0.4, 7.35):
        strap(p, (x, -2.75, 9.5), (1, 0, 0), 1.1, 1.25, 0.95)
    p.beam((0.4, -2.45, 3.2), (0.4, -2.45, 9.0), 1.15, 0.9, TIMB, up=V((0, 1, 0)))
    p.beam((0.8, -2.5, 4.6), (4.4, -2.5, 9.0), 0.85, 0.7, TIMB, up=V((0, 1, 0)))
    plate(p, (0.4, -2.95, 4.4), 1.5, 1.4)
    # open palisade: pointed stakes with two rails
    for i, h in enumerate((14.7, 15.8, 14.4, 15.5, 14.6, 15.9, 14.5)):
        x = -7.0 + 14.0 * i / 6
        p.stake(x, 0.1, 8.4, h, 0.84 if i % 2 else 0.68, tip=2.1, lean=(0.08 * (-1) ** i, 0.0), pal=TIMB)
        plate(p, (x, -1.05, 12.2), 0.9, 0.8, 0.12, n=2)
    for z in (10.6, 12.2):
        p.beam((-7.98, -0.75, z), (7.98, -0.75, z), 0.62, 0.5, TIMB, end=CUT)


@builder("lookout-horned")
def _(p, g, r):
    t = LAY.TOWER
    q, d, k, e, ap = t["post"], t["deck"], t["half"], t["eave"], t["apex"]
    cs = ((-1, -1), (1, -1), (1, 1), (-1, 1))
    for i, (sx, sy) in enumerate(cs):
        p.cb((sx * q, sy * q, 1.0), (2.2, 2.2, 2.0), STONE, m=Rz(7 * i), b=0.32, jit=0.1, taper=0.84)
        p.beam((sx * q, sy * q, 0.4), (sx * q, sy * q, d - 0.6), 1.45, 1.45, TIMB, up=V((0, 1, 0)))
        strap(p, (sx * q, sy * q, 3.0), (0, 0, 1), 1.45, 1.45, 0.8, up=V((0, 1, 0)))
        p.beam((sx * q, sy * q, d), (sx * q, sy * q, e + 0.6), 0.95, 0.95, TIMB, up=V((0, 1, 0)))
    for f in range(4):
        with p.at(Rz(90 * f)):
            p.beam((-q, -q - 0.2, 8.2), (q, -q - 0.2, d - 1.4), 0.7, 0.55, TIMB, up=V((0, 1, 0)))
            p.beam((q, -q - 0.1, 8.2), (-q, -q - 0.1, d - 1.4), 0.7, 0.5, WOODD, up=V((0, 1, 0)))
            # deck rim: iron band with rivets over a timber sill
            p.cb((0, -k, d - 0.45), (2 * k + 0.7, 0.55, 1.35), [IRON, IROND], b=0.12)
            for x in (-3.3, -1.1, 1.1, 3.3):
                rivet(p, (x, -k - 0.28, d - 0.45), s=0.42)
            p.beam((-k, -k + 0.5, d - 1.35), (k, -k + 0.5, d - 1.35), 0.8, 0.8, TIMB, end=CUT)
            # rail
            gap = f == 2
            for x in (-k + 0.3, -1.7, 1.7):
                p.beam((x, -k + 0.3, d), (x, -k + 0.3, d + 3.0), 0.55, 0.5, TIMB, up=V((0, 1, 0)))
            for z in (d + 1.5, d + 2.9):
                for x0, x1 in (((-k, -1.5), (1.5, k)) if gap else ((-k, k),)):
                    p.beam((x0, -k + 0.3, z), (x1, -k + 0.3, z), 0.5, 0.42, TIMB, end=CUT)
            # roof rim
            p.cb((0, -k - 0.5, e + 0.25), (2 * k + 1.6, 0.6, 0.75), [IRON, IROND], b=0.12)
            for x in (-2.9, 0, 2.9):
                rivet(p, (x, -k - 0.8, e + 0.25), s=0.36)
            sl = V((0, -1, 0))
            boards(p, (-k - 0.6, -k - 0.6, e + 0.5), (k + 0.6, -k - 0.6, e + 0.5), (0.9, -0.9, ap), (-0.9, -0.9, ap), 7, V((0, -(ap - e), k)) if sl else sl, TIMB, 0.24)
            p.poly([(-k - 0.6, -k - 0.6, e + 0.5), (k + 0.6, -k - 0.6, e + 0.5), (0, 0, e + 1.3)], mul(WOODD[0], 0.8), (0, 0, -1))
    for sx, sy in cs:
        p.beam((sx * (k + 0.55), sy * (k + 0.55), e + 0.5), (sx * 0.7, sy * 0.7, ap + 0.25), 0.7, 0.55, WOODD)
        p.horn((sx * (k + 0.3), sy * (k + 0.3), e + 0.4), (sx, sy, 0.15), (sx * -0.05, sy * -0.05, 1), 3.2, 0.60, segs=6, n=7)
    for i in range(12):
        p.cb((0, -k + 0.45 + (2 * k - 0.9) * i / 11, d - 0.12), (2 * k - 0.6, 0.76, 0.24), WOODL, b=0.05)
    p.cb((0, 0, ap + 0.2), (2.0, 2.0, 0.8), [IRON], b=0.14)
    tusk(p, [(0, 0, ap + 0.4), (0.05, 0, ap + 1.2), (0.0, 0, ap + 1.9), (-0.1, 0, ap + 2.5)], [0.62, 0.55, 0.32, 0.0], 7)
    # lantern under the roof
    z = e - 0.1
    p.cb((0, 0, z + 0.4), (0.24, 0.24, 1.4), [IROND], b=0.04)
    p.cb((0, 0, z - 0.3), (1.7, 1.7, 0.3), [IROND], b=0.08, taper=0.6)
    for f in range(4):
        with g.at(Rz(90 * f)), p.at(Rz(90 * f)):
            c, w = V((0, -0.62, z - 1.1)), 0.6
            qd = [V((-w, -0.62, z - 1.75)), V((w, -0.62, z - 1.75)), V((w, -0.62, z - 0.45)), V((-w, -0.62, z - 0.45))]
            for i in range(4):
                g.poly([c, qd[i], qd[(i + 1) % 4]], [G_HOT, G_AMBER, G_ORANGE], (0, -1, 0))
            p.cb((0.62, -0.62, z - 1.1), (0.22, 0.22, 1.4), [IROND], b=0.04)
    p.cb((0, 0, z - 1.85), (1.6, 1.6, 0.24), [IROND], b=0.06)
    for sg in (-1, 1):                                        # ladder at the rear
        p.beam((sg * 0.95, k + 0.45, 0), (sg * 0.95, k + 0.45, d + 2.6), 0.36, 0.36, TIMB, up=V((0, 1, 0)))
    for i in range(12):
        p.beam((-0.9, k + 0.45, 0.9 + i), (0.9, k + 0.45, 0.9 + i), 0.28, 0.28, WOODL)


# ================================================================ props
@builder("banner-tall")
def _(p, g, r):
    p.beam((-2.0, 0.2, 0.45), (2.0, 0.2, 0.45), 1.9, 0.9, TIMB, end=CUT)
    p.beam((0, -1.3, 0.55), (0, 1.7, 0.55), 1.9, 1.1, TIMB, up=V((0, 0, 1)), end=CUT)
    p.cb((0, 0.2, 1.5), (2.4, 2.2, 0.9), TIMB, b=0.16, taper=0.86)
    p.beam((0, 0.2, 1.0), (0, 0.2, 10.7), 1.5, 1.5, TIMB, up=V((0, 1, 0)))
    p.cb((0, 0.2, 10.8), (1.7, 1.7, 0.45), WOODL, b=0.14, taper=0.85)
    strap(p, (0, 0.2, 2.8), (0, 0, 1), 1.5, 1.5, 0.7, up=V((0, 1, 0)))
    p.beam((-2.6, -0.75, 9.5), (2.6, -0.75, 9.5), 0.8, 0.8, TIMB)
    plate(p, (0, -1.24, 9.9), 1.5, 0.95)
    for sg in (-1, 1):
        strap(p, (sg * 2.35, -0.75, 9.5), (1, 0, 0), 0.8, 0.8, 0.8, 0.14)
        p.beam((sg * 0.5, 0.0, 7.7), (sg * 1.9, -0.45, 9.2), 0.42, 0.42, WOODD)
    flag(p, T(0, -1.30, 9.3), 4.5, 7.1, 1.85, 11)


def basket_on(p, g, z, fl):
    stave_basket(p, g, z, flame=fl)


@builder("fire-plinth")
def _(p, g, r):
    p.cb((0, 0, 0.3), (3.6, 3.6, 0.6), RING, b=0.18, jit=0.06, taper=0.95)
    p.cb((0, 0, 1.55), (3.2, 3.2, 2.0), RING, b=0.34, jit=0.08, taper=0.86)
    basket_on(p, g, 2.5, 1.9)


@builder("fire-plinth-tall")
def _(p, g, r):
    p.cb((0, 0.1, 1.3), (3.9, 3.8, 2.6), RING, b=0.36, jit=0.08, taper=0.92)
    p.cb((0, 0.1, 3.7), (3.1, 3.1, 2.3), RING, b=0.30, jit=0.08, taper=0.88)
    basket_on(p, g, 4.8, 2.1)


# ================================================================ round huts
def hut_body(p, g, seed):
    H = LAY.HUT
    R, top, dr = H["r"], H["top"], H["door"]
    side = 2 * R * math.tan(math.pi / 8)
    p.poly([(math.cos(TAU * (i + 0.5) / 8) * (R + 0.2) * 1.08, math.sin(TAU * (i + 0.5) / 8) * (R + 0.2) * 1.08, 0.12) for i in range(8)], mul(DIRT[2], 0.8), (0, 0, 1))
    rng = random.Random(seed)
    for i in range(8):
        with p.at(Rz(45 * i)), g.at(Rz(45 * i)):
            door = i == 0
            if not door:
                boards(p, (-side / 2, -R - 0.1, 0.4), (side / 2, -R - 0.1, 0.4), (side / 2, -R - 0.1, top), (-side / 2, -R - 0.1, top), 6, (0, -1, 0), TIMB, 0.22, 0.04)
                boards(p, (-side / 2, -R + 0.35, 0.1), (side / 2, -R + 0.35, 0.1), (side / 2, -R + 0.35, top), (-side / 2, -R + 0.35, top), 5, (0, 1, 0), WOODD, 0.10, 0.04)
                for z in (2.3, 6.9):
                    p.beam((-side / 2, -R - 0.42, z), (side / 2, -R - 0.42, z), 0.6, 0.5, WOODL)
                w = side / 3
                for j in range(3):                            # boulder footing
                    hh = rng.uniform(1.1, 1.75)
                    p.cb((-side / 2 + w * (j + 0.5), -R - 0.45, hh / 2), (w * 1.02, 1.5, hh), STONE, m=Rz(rng.uniform(-6, 6)), b=0.28, jit=0.10, taper=(0.9, 0.75))
                if i in (1, 7, 3, 5):
                    window(p, g, T(0, -R - 0.35, 4.7))
            else:
                for sg in (-1, 1):
                    p.beam((sg * (dr + 0.3), -R - 0.15, 0), (sg * (dr + 0.3), -R - 0.15, H["clear"] + 0.5), 0.75, 1.1, TIMB, up=V((0, 1, 0)))
                    strap(p, (sg * (dr + 0.3), -R - 0.15, 1.6), (0, 0, 1), 0.75, 1.1, 0.6, 0.1, up=V((0, 1, 0)))
                p.beam((-dr - 1.0, -R - 0.2, H["clear"] + 0.45), (dr + 1.0, -R - 0.2, H["clear"] + 0.45), 1.2, 0.85, TIMB, end=CUT)
                p.cb((0, -R, (H["clear"] + 0.8 + top) / 2), (side, 0.5, top - H["clear"] - 0.6), WOODD, b=0.05)
                p.cb((0, -R - 0.9, 0.16), (2 * dr + 0.6, 2.0, 0.32), STONE, b=0.12)
        a = TAU * (i + 0.5) / 8 - TAU / 4
        q = R / math.cos(math.pi / 8)
        p.log((math.cos(a) * q, math.sin(a) * q, 0), (math.cos(a) * q, math.sin(a) * q, top + 0.1), 0.62, 0.55, n=7, pal=TIMB)
        p.rope_round((math.cos(a) * q, math.sin(a) * q, 5.9), (0, 0, 1), 0.60, turns=2, n=7, th=0.12, h=0.26)
    # inside: hide on the ground, a small hearth at the back
    p.cb((0.4, -0.8, 0.16), (4.6, 3.4, 0.14), [LEATHER], m=Rz(14), b=0.05, jit=0.25)
    for i in range(6):
        t_ = TAU * i / 6
        p.cb((math.cos(t_) * 1.25, 3.0 + math.sin(t_) * 1.25, 0.42), (0.95, 0.75, 0.7), STONE, m=Rz(math.degrees(t_) + 90), b=0.16, jit=0.05)
    coals(p, g, (0, 3.0, 0.3), 0.9, 7, 5, 0.42)


def roof_plan(half, z0, z1, u, t, i, off=0.0):
    """Point on roof side i: u -1..1 across, t 0 eave .. 1 apex."""
    n = V((0, -(z1 - z0), half)).normalized()
    v = V((u * half * math.tan(math.pi / 8) * (1 - t), -half * (1 - t), z0 + (z1 - z0) * t)) + V((0, -n.y * -1, n.z)) * off
    return Rz(45 * i) @ v


def eave_ring(p, half, z0, col):
    """Thick straw edge under the roof strips, so the eave does not look like paper."""
    for i in range(8):
        with p.at(Rz(45 * i)):
            w = 2 * half * math.tan(math.pi / 8)
            p.cb((0, -half + 0.35, z0 + 0.1), (w * 0.97, 1.0, 0.7), col, b=0.22, jit=0.10)


@builder("hut-round-thatch")
def _(p, g, r):
    H = LAY.HUT
    hut_body(p, g, 5)
    half, z0, z1 = H["over"], H["eave"], H["apex"]
    eave_ring(p, half, z0 - 0.1, [mul(c, 0.82) for c in STRAW])
    ragged_roof(p, half + 0.2, z0, z1, 5, STRAW, 0.05, 6, sides=8, tiers=4, th=0.42, cap=0.94)
    # red cloth thrown over the left front, held by two poles
    for i, u0, u1, t0, t1 in ((7, -0.95, 0.75, 0.02, 0.44), (6, -0.1, 0.98, 0.10, 0.46)):
        rows = [[roof_plan(half, z0, z1, u0 + (u1 - u0) * c / 4, t1 + (t0 - t1) * k / 3 + (0.03 * (-1) ** c if k == 3 else 0), i, 0.75) for c in range(5)] for k in range(4)]
        o = Rz(45 * i) @ V((0, -0.6, 0.8))
        p.sheet(rows, lambda k, c: mul(BRICK, (1.0, 0.92, 1.05, 0.96)[c] * (0.94 + 0.05 * k)), 0.14, out=o)
    for i in range(8):                                        # binding poles on the thatch
        p.log(roof_plan(half, z0, z1, -1, 0.36, i, 0.62), roof_plan(half, z0, z1, 1, 0.36, i, 0.62), 0.17, n=5, pal=TIMB, rings=False)
    # tied crown with two horns
    p.log((0, 0, z1 - 1.5), (0, 0, z1 + 0.5), 1.25, 0.72, n=8, pal=STRAW, cap=STRAW[3], rings=False)
    p.rope_round((0, 0, z1 - 0.35), (0, 0, 1), 1.0, turns=2, th=0.2, h=0.32)
    for sg in (-1, 1):
        p.horn((sg * 0.5, 0, z1 - 0.1), (sg, 0, 0.35), (sg * 0.05, 0, 1), 2.9, 0.42, segs=5, n=7)
    for sg in (-1, 1):
        p.horn((sg * 1.6, -half + 0.6, z0 + 0.6), (sg * 0.9, -0.5, 0.2), (sg * 0.2, -0.2, 1), 2.0, 0.34, segs=5, n=6)


@builder("hut-round-hide")
def _(p, g, r):
    H = LAY.HUT
    hut_body(p, g, 9)
    half, z0, z1 = H["over"], H["eave"], H["apex"] - 0.6
    eave_ring(p, half, z0 - 0.1, TIMB)
    rng = random.Random(4)
    ragged_roof(p, half + 0.1, z0, z1, 4, STRAW, 0.05, 12, sides=8, tiers=3, th=0.36, cap=0.92)
    for i in (0, 1, 3, 4, 6):                                 # red hide panels stretched between the hips
        rows = [[roof_plan(half + 0.2, z0, z1, u, t + (rng.uniform(-0.03, 0.03) if k == 3 else 0), i, 0.62) for u in (-0.94, -0.45, 0.05, 0.5, 0.94)] for k, t in enumerate((0.86, 0.6, 0.3, -0.01))]
        o = Rz(45 * i) @ V((0, -0.6, 0.8))
        tn = [rng.uniform(0.9, 1.1) for _ in range(4)]
        p.sheet(rows, lambda k, c, tn=tn: mul(BRICK, tn[c] * (0.94 + 0.05 * k)), 0.16, out=o)
    for i in range(8):                                        # timber hips with eave horns
        a, b = roof_plan(half + 0.5, z0, z1, 1, 0.0, i, 0.75), roof_plan(half + 0.5, z0, z1, 1, 0.9, i, 0.75)
        p.beam(a, b, 0.55, 0.5, TIMB, end=CUT)
        if i % 2 == 0:
            d = V((a.x, a.y, 0)).normalized()
            p.horn(a - d * 0.5, d + V((0, 0, 0.1)), d * 0.1 + V((0, 0, 1)), 2.6, 0.45, segs=5, n=7)
    p.log((0, 0, z1 - 1.2), (0, 0, z1 + 0.4), 1.5, 1.1, n=8, pal=[IROND], cap=None)
    p.log((0, 0, z1 + 0.2), (0, 0, z1 + 2.0), 0.95, 0.80, n=8, pal=[hx("#6B5548")], cap=hx("#1D1512"))
    p.rope_round((0, 0, z1 + 1.8), (0, 0, 1), 0.86, turns=1, th=0.18, h=0.42, col=hx("#8A6F5C"))
    p.horn((1.0, 0, z1 - 0.2), (1, 0, 0.3), (0.05, 0, 1), 2.4, 0.38, segs=5, n=7)
    p.horn((-1.0, 0, z1 - 0.2), (-1, 0, 0.3), (-0.05, 0, 1), 2.4, 0.38, segs=5, n=7)


# ================================================================ ground
def ground_tile(p, green, seed, stones):
    """Flat faceted ground; green(x, y) True paints olive ground. Every border vertex is at z = 0.6, so tiles meet flush."""
    rng = random.Random(seed)

    def col(x, y):
        pal = GRAS if green(x, y) else DIRT
        return mul(rng.choice(pal), rng.uniform(0.98, 1.02))
    earth(p, 14, 0.6, col, 0.03, seed=seed)
    for pal in (GRAS, DIRT):                                  # calm the facet tints of earth(), the ground must read as one surface
        for i, (pts, cc) in enumerate(p.faces):
            c = sum(pts, V()) / len(pts)
            if green(c.x, c.y) == (pal is GRAS):
                p.faces[i] = (pts, [mix(q, pal[0], 0.45) for q in cc])
    for x, y, w, a in stones:
        n = 6
        prism(p, [(x + math.cos(TAU * i / n + a) * w * rng.uniform(0.8, 1.05), y + math.sin(TAU * i / n + a) * w * 0.75 * rng.uniform(0.8, 1.05)) for i in range(n)], 0.5, 0.6 + 0.10 + 0.05 * w, STONE, bev=0.08)
    for a, b, o in (((-8, -8), (8, -8), (0, -1)), ((8, -8), (8, 8), (1, 0)), ((8, 8), (-8, 8), (0, 1)), ((-8, 8), (-8, -8), (-1, 0))):
        p.poly([(*a, 0), (*b, 0), (*b, 0.6), (*a, 0.6)], mul(DIRT[2], 0.62), (*o, 0))


def ragged(t):
    """Ragged border offset that is 0 on the tile edges."""
    return math.sin(math.pi * (t + 8) / 16) * (1.5 * math.sin(t * 0.9 + 0.6) + 0.8 * math.sin(t * 2.3))


@builder("ground-dirt")
def _(p, g, r):
    ground_tile(p, lambda x, y: False, 3, ((-4.6, 2.2, 0.42, 0.4), (3.4, 5.6, 0.30, 1.0), (5.4, -3.6, 0.48, 2.0), (-2.0, -6.0, 0.28, 0.0)))


@builder("ground-dirt-edge")
def _(p, g, r):
    ground_tile(p, lambda x, y: x > LAY.GREEN_X + ragged(y), 5, ((-1.4, 3.4, 0.55, 0.3), (0.6, -4.6, 0.42, 1.2), (-5.5, -1.0, 0.3, 0.8), (2.6, 0.4, 0.36, 2.2)))


@builder("ground-dirt-corner")
def _(p, g, r):
    ground_tile(p, lambda x, y: x > LAY.GREEN_X + ragged(y) * (y < LAY.GREEN_X) or y > LAY.GREEN_X + ragged(x), 7, ((-3.4, -2.6, 0.5, 0.3), (1.2, -5.0, 0.36, 1.2), (-5.2, 1.4, 0.4, 0.8)))


@builder("ground-green")
def _(p, g, r):
    ground_tile(p, lambda x, y: math.hypot(x + 3.2, y - 2.4) > 1.5 + 0.4 * math.sin(x * 2), 11, ((4.4, -4.8, 0.45, 0.2), (-3.4, 2.6, 0.4, 1.0)))


@builder("tuft-green-a")
def _(p, g, r):
    blades(p, 0, 0, 1.65, 2.3, 17, 4)


@builder("tuft-green-b")
def _(p, g, r):
    blades(p, -0.8, 0.4, 0.95, 1.4, 11, 5)
    blades(p, 0.9, 0.7, 0.75, 1.0, 9, 6)
    blades(p, 0.4, -0.8, 0.70, 0.9, 9, 7)


# ================================================================ output
def build(key, replace, draft):
    mod = LAY.modules()[key]
    aid = LAY.PREFIX + key
    seed = sum(ord(c) * (i + 3) for i, c in enumerate(key)) % 9973
    p, g = Part("body", seed), Part("fire", seed + 1, glow=True, ao=False)
    BUILD[key](p, g, mod)
    parts = [q for a in (p, g) if a.faces for q in a.split()]
    pts = [v for q in parts for f in q.faces for v in f[0]]
    lo, hi = [min(v[i] for v in pts) for i in range(3)], [max(v[i] for v in pts) for i in range(3)]
    dims, want = (hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]), mod["size"]
    bad = [f"{'xyz'[i]} {dims[i]:.1f} (layout {want[i]})" for i in range(3) if abs(dims[i] - want[i]) > max(0.4, want[i] * 0.04)]
    if mod["cells"] and mod["sockets"]:
        edge = 8 * LAY.BASE.cells_wh(mod)[0]
        if min(hi[0], -lo[0]) < edge - 0.35 or max(hi[0], -lo[0]) > edge + 0.4:
            bad.append(f"join faces at {lo[0]:.2f} and {hi[0]:.2f}, wanted +-{edge}")
    for i, q in enumerate(mod["clear"], 1):                   # the mesh itself, at every height of the free volume
        near = [v for v in pts if q[0] + 0.05 < v.x < q[1] - 0.05 and q[2] < v.y < q[3] and q[4] + 0.3 < v.z < q[5]]
        if near:
            bad.append(f"{len(near)} mesh corners in free volume {i}, e.g. {tuple(round(c, 1) for c in near[0])}")
    if any(q.tris() > LAY.MAX_TRIS for q in parts):
        bad.append("too many triangles in one mesh")
    tris = sum(q.tris() for q in parts)
    line = f"TOYORC {aid} {tris} tris in {len(parts)} meshes, size {tuple(round(d, 1) for d in dims)} low {tuple(round(v, 1) for v in lo)}"
    if bad and not draft:
        raise SystemExit(f"{line}\n  {aid}: " + "; ".join(bad))
    b = L.Build(aid, "Toy Orc " + mod["title"].title(), max_tris=LAY.MAX_TRIS * len(parts), xy_tol=3.0 * S, props={"eldoria_world": "orc", "eldoria_solid": False, "eldoria_ground_embed": 0.6 * S, "eldoria_kit": "toy orc gate village"})
    bvh = bvh_of(parts)
    for q in parts:
        b.module(q.name, [q.emit(b.a, bvh)], (0, 0, 0), (1, 1, 1), "glow" if q.glow else "body")
    boxes_to_collision(b, mod, parts[0].name)
    extra = dict(description=mod["summary"] + ".", generator=LAY.GEN, pivot=LAY.PIVOT, max_triangles=LAY.MAX_TRIS,
                 notes=f"Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Module list, rules and review record: {LAY.DOC}.")
    L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    n = len(parts)
    status = LAY.status_texts(aid)
    spec.update(maxTriangles=LAY.MAX_TRIS * n, maxTrianglesPerMesh=LAY.MAX_TRIS, budgetBasis=f"hard limit {LAY.MAX_TRIS} triangles per mesh x {n} meshes ({LAY.DOC})", subcategory=mod["cat"], realm="orc", group="toy orc gate village", textures=None, exportVertexColor=True)
    spec["collision"]["note"] = ("boxes only, single source tools/gen/toy_orc_gate_layout.py, Roblox data tools/studio/toy_orc_gate_data.luau" if mod["boxes"] else "no collision (scattered dressing)") + ("; barrier: tops <= 3.8 or >= 15 studs" if mod["barrier"] else "")
    if mod["cells"]:
        spec["grid"] = {"cellStuds": LAY.CELL, "cells": [list(c) for c in mod["cells"]], "sockets": [dict(type=s[0], position=list(s[1:4]), directionDeg=s[4]) for s in mod["sockets"]]}
    glow = [q.name for q in parts if q.glow]
    spec["colour"] = {"method": "flat palette colour per face x tint x ambient occlusion in the vertex colour attribute Col (sRGB), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)", "material": f"{FLAT} (white, no texture)", "glowMeshes": glow,
                      "glowNote": f"{GLOW}: white material, amber tones in the vertex colour; set the MeshPart material to Neon in Studio" if glow else None, "studioStatus": status[0]}
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the arrangement follows a private owner reference; no picture is stored in the repo)"
    spec["approval"] = status[1]
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    L.export_glb(L.REPO / "assets/export" / f"{aid}.glb", [o for o in b.a.collection.objects if o.type == "MESH"])
    print(line, "| SIZE " + "; ".join(bad) if bad else "")


def sidecar(key):
    """Create the catalogue sidecar once; an existing one may carry hand-written notes and is never touched."""
    mod, aid = LAY.modules()[key], LAY.PREFIX + key
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        return
    place = dict(mod["place"])
    place["goesWith"] = [LAY.PREFIX + k for k in place["goesWith"] if k != key]
    st = LAY.status_texts(aid)
    data = {"id": aid, "summary": mod["summary"] + ".", "category": mod["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", "outer-zone", *mod["tags"]}), "ids": [{"type": "Model", "id": st[3], "state": "current"}] if st[3] else [], "placement": place,
            "notes": f"Pivot, front, sockets and collision: assets/specs/{aid}.json. Kit rules, compositions and review record: {LAY.DOC}. {st[2]} No owner approval of the design is recorded. Part of the outer orc zone set; replaces no old model."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def pictures():
    """Design entries of assets/catalog/catalog-pictures.json for ids that have none; other entries stay as they are."""
    f = L.REPO / "assets/catalog/catalog-pictures.json"
    text = f.read_text(encoding="utf-8")
    d = json.loads(text)
    new = {}
    for k, m in LAY.modules().items():
        if LAY.PREFIX + k not in d:
            new[LAY.PREFIX + k] = {"design": {"file": "robelior-design/buildings-orc.webp", "sheetSize": [1448, 1086], "crop": list(m["crop"]), "caption": f"Blacktusk-Orks, Bauteil- und Beispielbogen, Stilvorbild (keine direkte Vorlage) fuer {m['de']}"}}
    if new:                                                   # append only, so the rest of the file keeps its bytes
        body = json.dumps(new, indent=1, ensure_ascii=False)[1:]
        head = text.rstrip()
        assert head.endswith("}")
        f.write_text(head[:-1].rstrip() + "," + body + ("\n" if text.endswith("\n") else ""), encoding="utf-8", newline="\n")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    mods = LAY.modules()
    if "--list" in argv:
        print("\n".join(LAY.PREFIX + k for k in mods))
        return
    draft = "--draft" in argv
    names = argv[argv.index("--only") + 1].split(",") if "--only" in argv else list(mods)
    failed = [f"{k}: no builder" for k in mods if k not in BUILD]
    for n in (x.replace(LAY.PREFIX, "") for x in names):
        try:
            build(n, "--replace" in argv, draft)
        except SystemExit as e:
            failed.append(str(e))
            continue
        if not draft:
            sidecar(n)
    if not draft and not failed:
        pictures()
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
