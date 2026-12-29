"""Toy orc market square kit (env-toyorc-*, outer orc zone): awning stalls, smith wagon, forge stall, great hall front (door, wings, ends, steps), lantern hook post, goods and an anvil block.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_market.py -- [--only key,key] [--replace] [--draft] [--list]

Same output files per id as tools/gen/toy_orc_gate.py. Ids, sizes, sockets and colliders come from the bpy-free toy_orc_market_layout.py; primitives, palette and shared
pieces (rivets, straps, plates, flags, window frames, fire basket) from the gate and landscape kits. Geometry only from code. Notes: docs/TOY-ORC-MARKET.md.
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

import toy_orc_market_layout as LAY  # noqa: E402
from toy_orc_gate import GATE, RING, TIMB, flag, plate, rivet, strap, stave_basket  # noqa: E402
from toy_orc_landscape import barrel, boards, boxes_to_collision, crate, sack, wheel  # noqa: E402
from toy_orc_landscape_geo import (CUT, FLAT, G_AMBER, G_HOT, G_ORANGE, G_RED, GLOW, IRON, IROND, IRONL, MORTAR, S, STONE, STONED, TAU, V, WOOD, WOODD,  # noqa: E402
                                   WOODL, Part, Rx, Rz, Ry, Sc, T, bvh_of, coals, fire, hx, masonry, mul, skull)

BUILD = {}
CLOTH_R = [hx(c) for c in ("#A8392D", "#B44031", "#9C3328", "#B84735")]            # brick-red awning cloth
CLOTH_T = [hx(c) for c in ("#CDAE7C", "#D6B988", "#C4A472", "#D9BE8F")]            # sandy canvas
CLAY = [hx(c) for c in ("#B8643A", "#A5532F", "#C47448", "#8F4528")]
FRUIT = [hx(c) for c in ("#B8332A", "#C94A32", "#9E2A26", "#D2692E")]
PLANK_R = [hx(c) for c in ("#8B2F28", "#98352C", "#7E2A25", "#A63F34")]             # red roof planks of the forge stall
WEAVE = [hx(c) for c in ("#B88C55", "#C69A60", "#A97F4B")]


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


def lerp(a, b, t):
    return a + (b - a) * t


# ================================================================ shared pieces
def lantern(p, g, x, y, z, s=1.0):
    """Hanging lantern, hook point at z: iron cap, four corner bars, lit pane block (glow mesh) and a base plate."""
    p.cb((x, y, z - 0.45 * s), (0.22 * s, 0.22 * s, 0.9 * s), [IROND], b=0.04)
    cz = z - 1.05 * s
    p.cb((x, y, cz), (1.8 * s, 1.8 * s, 0.34 * s), [IROND], b=0.08, taper=0.55)
    zb = cz - 0.17 * s - 1.7 * s
    g.cb((x, y, zb + 0.85 * s), (1.25 * s, 1.25 * s, 1.7 * s), [G_AMBER, G_ORANGE], b=0.12 * s, var=0.02)
    g.cb((x, y, zb + 0.9 * s), (0.9 * s, 0.9 * s, 1.2 * s), [G_HOT], b=0.1 * s, var=0.01)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((x + sx * 0.68 * s, y + sy * 0.68 * s, zb + 0.85 * s), (0.2 * s, 0.2 * s, 1.8 * s), [IROND], b=0.04)
    p.cb((x, y, zb - 0.1 * s), (1.7 * s, 1.7 * s, 0.26 * s), [IROND], b=0.06)


def pot(p, c, r, h, col=None, n=8):
    """Clay pot or jug on c: belly, narrow neck, dark mouth."""
    col = col or p.pick(CLAY, 0.06)
    prof = [(0.5, 0.0), (0.92, 0.22), (1.0, 0.48), (0.84, 0.76), (0.52, 0.88), (0.62, 1.0)]
    cx, cy, cz = c
    rings = [[V((cx + math.cos(TAU * i / n) * r * q, cy + math.sin(TAU * i / n) * r * q, cz + z * h)) for i in range(n)] for q, z in prof]
    p.loft(rings, [mul(col, k) for k in (0.76, 1.0, 1.08, 1.0, 0.9, 1.12)], caps=(True, False))
    p.poly([V((cx + math.cos(TAU * i / n) * r * 0.42, cy + math.sin(TAU * i / n) * r * 0.42, cz + h * 0.985)) for i in range(n)], mul(col, 0.32), (0, 0, 1))


def fruit(p, c, s, n=1, spread=0.0):
    rng = random.Random(int(abs(c[0] * 7 + c[1] * 13)) + 3)
    for i in range(n):
        d = V((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * spread
        p.cb((c[0] + d.x, c[1] + d.y, c[2] + s * 0.42 + (0.55 * s if i > 2 else 0)), (s, s, s * 0.86), FRUIT, b=s * 0.36, var=0.08)


def basket(p, c, r, h, col=None):
    cx, cy, cz = c
    n = 9
    col = col or p.pick(WEAVE, 0.04)
    prof = [(0.74, 0.0), (0.96, 0.45), (1.0, 1.0)]
    rings = [[V((cx + math.cos(TAU * i / n) * r * q, cy + math.sin(TAU * i / n) * r * q, cz + z * h)) for i in range(n)] for q, z in prof]
    p.loft(rings, [mul(col, 0.8), col, mul(col, 1.1)], caps=(True, False))
    p.poly([V((cx + math.cos(TAU * i / n) * r * 0.92, cy + math.sin(TAU * i / n) * r * 0.92, cz + h * 0.98)) for i in range(n)], mul(col, 0.4), (0, 0, 1))
    p.band(T(cx, cy, cz + h * 0.55), [(math.cos(TAU * i / n) * r * 1.0, math.sin(TAU * i / n) * r * 1.0) for i in range(n)], 1, th=0.1, h=0.22, col=mul(col, 0.7))


def post(p, x, y, h, w=1.5, foot=True):
    """Square timber post on a stone foot with an iron strap near the base and an iron cap block with a rivet."""
    if foot:
        p.cb((x, y, 0.5), (w + 0.8, w + 0.8, 1.0), STONE, b=0.28, jit=0.07, taper=0.86)
    p.beam((x, y, 0.4), (x, y, h), w, w, TIMB, up=V((0, 1, 0)))
    strap(p, (x, y, 2.4), (0, 0, 1), w, w, 0.7, up=V((0, 1, 0)))
    p.cb((x, y, h + 0.15), (w + 0.9, w + 0.9, 1.0), [IRON, IROND], b=0.12)
    rivet(p, (x, y - (w + 0.9) / 2, h + 0.15), (0, -1, 0), 0.38)


def counter(p, x0, x1, y0, y1, h=3.4):
    """Board-fronted counter with a heavy top; the top face is at h + 0.05."""
    p.cb(((x0 + x1) / 2, (y0 + y1) / 2, (h - 0.5) / 2), (x1 - x0 - 0.4, y1 - y0 - 0.3, h - 0.5), WOODD, b=0.15)
    boards(p, (x0 + 0.3, y0 - 0.02, 0.3), (x1 - 0.3, y0 - 0.02, 0.3), (x1 - 0.3, y0 - 0.02, h - 0.7), (x0 + 0.3, y0 - 0.02, h - 0.7), max(4, int((x1 - x0) / 1.4)), (0, -1, 0), TIMB, 0.16)
    p.cb(((x0 + x1) / 2, (y0 + y1) / 2, h - 0.22), (x1 - x0 + 0.5, y1 - y0 + 0.7, 0.5), WOODL, b=0.1, grain=True)
    for x in (x0 + 0.5, (x0 + x1) / 2, x1 - 0.5):
        p.cb((x, y0 - 0.12, (h - 0.7) / 2 + 0.3), (0.5, 0.3, h - 0.7), [IRON, IROND], b=0.06)


def awning(p, w, yr, zr, yf, zf, cols, seed, over=1.5, lift=1.0, drop=0.8):
    """Cloth from the rear beam (yr, zr) over the front beam (yf, zf), hanging over by `over`; scalloped front edge, sagging between the rafters."""
    rng = random.Random(seed)
    K, R = 13, 5
    xs = [(-0.5 + i / (K - 1)) * w for i in range(K)]
    yfe = yf - over
    sl = (zf - zr) / (yf - yr)
    tint = [rng.uniform(0.93, 1.07) for _ in range(K)]
    grid = []
    for r in range(R):
        f = r / (R - 1)
        y = lerp(yr + 0.5, yfe, f)
        z = zr + sl * (y - yr) + lift
        row = []
        for i, x in enumerate(xs):
            sag = 0.30 * math.sin(math.pi * f) * (1 if i % 2 else 0.5)
            hang = (drop if i % 2 == 0 else 0.0) * (1 if r == R - 1 else 0)
            row.append(V((x * (1 - 0.03 * f), y - 0.2 * (1 if r == R - 1 else 0), z - sag + 0.12 * math.sin(i * 1.9 + r) * f - hang)))
        grid.append(row)
    p.sheet(grid, lambda r, c: mul(cols[(c // 2) % len(cols)], tint[c] * (1.05 - 0.035 * r)), 0.2, back=lambda r, c: mul(cols[0], 0.6), out=V((0, -0.35, 1)))


def rafters(p, xs, yr, zr, yf, zf, over=1.5):
    sl = (zf - zr) / (yf - yr)
    for x in xs:
        a = (x, yr, zr)
        yb = yf - over + 0.3
        p.beam(a, (x, yb, zr + sl * (yb - yr)), 0.85, 0.95, TIMB, end=CUT)


# ================================================================ stalls
def stall(p, g, w, d, hf, hr, cols, seed, tan=False):
    px, yf, yr = w / 2 - 0.9, -(d / 2 - 1.2), d / 2 - 1.2
    for sx in (-1, 1):
        post(p, sx * px, yf, hf)
        post(p, sx * px, yr, hr)
    # frame: front and rear beams, rafters with iron cap plates, braces
    p.beam((-px - 1.0, yf, hf - 0.1), (px + 1.0, yf, hf - 0.1), 1.2, 1.3, TIMB, end=CUT)
    p.beam((-px - 1.0, yr, hr - 0.1), (px + 1.0, yr, hr - 0.1), 1.2, 1.3, TIMB, end=CUT)
    rafters(p, (-px, -px / 3, px / 3, px), yr, hr + 0.1, yf, hf + 0.1)
    for sx in (-1, 1):
        p.beam((sx * px, yf, hf - 2.6), (sx * px, yf + 2.6, hf - 0.2), 0.7, 0.6, TIMB, up=V((1, 0, 0)))
        p.beam((sx * px, yr, hr - 2.6), (sx * px, yr - 2.6, hr - 0.2), 0.7, 0.6, TIMB, up=V((1, 0, 0)))
        p.beam((sx * (px - 2.4), yf - 0.1, hf - 0.1), (sx * px, yf - 0.1, hf - 2.5), 0.7, 0.6, TIMB, up=V((0, 1, 0)))
        plate(p, (sx * px, yf - 1.0, hf - 1.3), 1.2, 1.0, 0.18, n=4)
    awning(p, w + 1.2, yr, hr + 0.1, yf, hf + 0.1, cols, seed)
    # back boards and the shelf
    boards(p, (-px + 0.8, yr + 0.9, 0.3), (px - 0.8, yr + 0.9, 0.3), (px - 0.8, yr + 0.9, hr - 2.4), (-px + 0.8, yr + 0.9, hr - 2.4), 9, (0, -1, 0), WOODD, 0.12)
    boards(p, (px - 0.8, yr + 1.0, 0.3), (-px + 0.8, yr + 1.0, 0.3), (-px + 0.8, yr + 1.0, hr - 2.4), (px - 0.8, yr + 1.0, hr - 2.4), 9, (0, 1, 0), TIMB, 0.12)
    for z in (2.2, 4.4):
        p.cb((0, yr + 0.15, z), (2 * px - 1.4, 1.5, 0.3), WOODL, b=0.08)
    counter(p, -px + 0.8, px - 0.8, yf - 0.4, yf + 1.9, 3.4)
    rng = random.Random(seed)
    # goods
    if not tan:
        for i, x in enumerate((-4.2, -2.0, 0.4, 2.7, 4.5)):
            pot(p, (x, yr + 0.15, 2.35), rng.uniform(0.55, 0.75), rng.uniform(1.2, 1.8))
            pot(p, (x + 0.2, yr + 0.15, 4.55), rng.uniform(0.5, 0.7), rng.uniform(1.1, 1.6))
        pot(p, (-3.6, yf + 0.7, 3.45), 0.85, 1.5)
        pot(p, (-2.2, yf + 0.9, 3.45), 0.7, 1.9)
        basket(p, (0.4, yf + 0.7, 3.45), 1.3, 1.0)
        fruit(p, (0.4, yf + 0.7, 4.3), 0.7, 5, 0.5)
        pot(p, (3.0, yf + 0.7, 3.45), 0.9, 1.3)
        pot(p, (4.3, yf + 1.0, 3.45), 0.6, 1.1)
        lantern(p, g, px, yf - 0.9, hf - 0.1, 1.0)
        p.beam((px, yf - 0.1, hf - 0.3), (px, yf - 0.95, hf - 0.3), 0.35, 0.35, [IROND])
    else:
        for i, x in enumerate((-4.0, -1.8, 1.6, 4.0)):
            sack(p, (x, yr + 0.5, 0.0), 1.15, 2.2, rng.uniform(0, 90), open_=i % 2 == 0)
        basket(p, (-3.6, yf + 0.7, 3.45), 1.2, 0.9)
        fruit(p, (-3.6, yf + 0.7, 4.2), 0.7, 5, 0.45)
        basket(p, (-1.4, yf + 0.7, 3.45), 1.0, 0.8)
        fruit(p, (-1.4, yf + 0.7, 4.1), 0.62, 4, 0.35)
        for i in range(3):
            p.cb((1.8 + 0.3 * (i % 2), yf + 0.7, 3.65 + 0.42 * i), (2.2, 1.5, 0.4), [mul(CLOTH_R[0], 0.9), mul(CLOTH_R[1], 1.0)], b=0.08)
        pot(p, (4.0, yf + 0.7, 3.45), 0.85, 1.4)
        lantern(p, g, -px, yf - 0.9, hf - 0.1, 0.95)
        sack(p, (px - 0.2, yr - 1.0, 0.0), 1.2, 2.5, 20)


@builder("stall-awning-red")
def _(p, g, r):
    stall(p, g, 13.2, 9.6, 8.4, 10.0, CLOTH_R, 11)


@builder("stall-awning-tan")
def _(p, g, r):
    stall(p, g, 12.0, 8.6, 7.8, 9.2, CLOTH_T, 12, tan=True)


# ================================================================ smith wagon
def anvil(p, c, yaw=0.0, k=1.0):
    """Iron anvil, long axis along x, horn to +x, standing on c."""
    with p.at(T(*c) @ Rz(yaw) @ Sc(k)):
        p.cb((0, 0, 0.45), (2.4, 3.2, 0.9), [IROND], b=0.2, taper=0.8)
        p.cb((0, 0, 1.3), (1.5, 2.2, 0.9), [IRON], b=0.15)
        p.cb((0, 0, 2.1), (2.1, 5.2, 0.95), [IRON, IRONL], m=Rz(90), b=0.22)
        p.cb((3.8, 0, 2.15), (1.1, 1.1, 2.7), [IRON, IRONL], m=Ry(90), b=0.2, taper=0.3)
        p.cb((-3.0, 0, 2.2), (1.0, 1.4, 0.85), [IRON], b=0.18)


@builder("smithy-wagon")
def _(p, g, r):
    rng = random.Random(5)
    # bed with board front, axles, wheels
    p.cb((0, 0, 2.55), (17.2, 8.0, 1.1), WOODD, b=0.15)
    boards(p, (-8.4, -4.06, 2.05), (8.4, -4.06, 2.05), (8.4, -4.06, 3.1), (-8.4, -4.06, 3.1), 11, (0, -1, 0), TIMB, 0.15)
    p.cb((0, 0, 3.2), (17.6, 8.4, 0.34), WOODL, b=0.1, grain=True)
    for y in (-4.3, 4.3):
        p.beam((-8.7, y, 3.55), (8.7, y, 3.55), 0.7, 0.7, [IRON, IROND], end=None)
    for sx in (-1, 1):
        p.log((sx * 5.8, -4.9, 3.0), (sx * 5.8, 4.9, 3.0), 0.5, n=6, pal=WOODD)
        for sy in (-1, 1):
            wheel(p, T(sx * 5.8, sy * 5.0, 3.0) @ Rx(90), 3.0, 0.75, TIMB, 6)
            p.cb((sx * 5.8, sy * 5.9, 3.0), (1.0, 0.5, 1.0), [IRONL], b=0.12)
    # forge box with a lit coal bed
    masonry(p, -7.6, -2.0, 3.35, 5.2, -2.7, 2.1, [0.95, 0.9], (1.8, 2.6), STONE, seed=3, jit=0.05, b=0.2)
    p.cb((-4.8, -0.3, 4.2), (5.0, 4.2, 1.7), [MORTAR], b=0.05)
    for y in (-2.8, 2.2):
        p.cb((-4.8, y, 5.35), (5.9, 0.7, 0.55), [IRON, IROND], b=0.1)
    for x in (-7.7, -1.9):
        p.cb((x, -0.3, 5.35), (0.7, 5.4, 0.55), [IRON, IROND], b=0.1)
    g.poly([V((-4.8 + math.cos(TAU * i / 10) * 2.0, -0.3 + math.sin(TAU * i / 10) * 1.6, 5.1)) for i in range(10)], G_RED, (0, 0, 1))
    coals(p, g, (-4.8, -0.3, 5.1), 1.9, 8, 4, 0.5)
    fire(g, (-4.8, -0.3, 5.2), 1.5, 1.9, 6, 5)
    # anvil on a stump
    p.log((3.2, -0.6, 3.35), (3.2, -0.6, 4.5), 1.25, 1.4, n=8, pal=WOODD)
    anvil(p, (3.2, -0.6, 4.5), 0, 0.62)
    # posts, rails, awning
    for sx in (-1, 1):
        post(p, sx * 8.0, -3.6, 10.4, 1.4, foot=False)
        post(p, sx * 8.0, 3.6, 12.0, 1.4, foot=False)
    p.beam((-9.0, -3.6, 10.3), (9.0, -3.6, 10.3), 1.2, 1.3, TIMB, end=CUT)
    p.beam((-9.0, 3.6, 11.9), (9.0, 3.6, 11.9), 1.2, 1.3, TIMB, end=CUT)
    rafters(p, (-8.0, -2.7, 2.7, 8.0), 3.6, 12.0, -3.6, 10.4, over=1.4)
    for sx in (-1, 1):
        p.beam((sx * 8.0, -3.6, 8.0), (sx * 8.0, -0.9, 10.2), 0.7, 0.6, TIMB, up=V((1, 0, 0)))
        p.beam((sx * 5.6, -3.7, 10.2), (sx * 8.0, -3.7, 8.0), 0.7, 0.6, TIMB, up=V((0, 1, 0)))
        plate(p, (sx * 8.0, -4.55, 9.0), 1.2, 1.0, 0.18)
    awning(p, 18.8, 3.6, 12.0, -3.6, 10.4, CLOTH_R, 21, over=1.4)
    # tool rail with hammers and tongs
    p.beam((-6.0, -3.2, 8.4), (6.0, -3.2, 8.4), 0.55, 0.55, WOODD)
    for i, x in enumerate((-4.2, -2.6, -0.8, 1.2, 3.0)):
        p.beam((x, -3.2, 8.3), (x, -3.2, 6.9 - (i % 2) * 0.4), 0.28, 0.28, WOODL)
        p.cb((x, -3.2, 7.1 - (i % 2) * 0.4), (1.2 if i % 3 != 2 else 0.5, 0.5, 0.55), [IRON, IRONL], b=0.08)
    lantern(p, g, 6.3, -4.5, 10.2, 0.9)
    # barrel and iron-bound crate on the ground
    barrel(p, (-10.4, -1.3, 0.0), 1.55, 4.0)
    barrel(p, (-10.6, 1.6, 0.0), 1.2, 3.0, m=Rz(40))
    crate(p, (10.4, -3.6, 0.0), 3.4, 12, TIMB, 3.4)
    for sx in (-1, 1):
        for sy in (-1, 1):
            with p.at(T(10.4, -3.6, 0.0) @ Rz(12)):
                p.cb((sx * 1.6, sy * 1.6, 1.7), (0.55, 0.55, 3.1), [IRON, IROND], b=0.08)
                p.cb((sx * 1.55, sy * 1.55, 3.45), (0.9, 0.9, 0.4), [IRONL], b=0.1)


# ================================================================ forge stall
@builder("forge-stall")
def _(p, g, r):
    px, py = 7.0, 5.0
    hf, hr = 12.2, 14.0
    for sx in (-1, 1):
        post(p, sx * px, -py, hf, 1.8)
        post(p, sx * px, py, hr, 1.8)
    # roof: rafters, plank cover, fascia
    zl, zu = 11.5, 15.0
    y0, y1 = -6.7, 6.4
    for x in (-7.0, -3.5, 0.0, 3.5, 7.0):
        p.beam((x, y1, zu - 0.45), (x, y0, zl - 0.45), 0.95, 1.1, TIMB, end=CUT)
    p.beam((-8.4, -py, hf - 0.2), (8.4, -py, hf - 0.2), 1.3, 1.5, TIMB, end=CUT)
    p.beam((-8.4, py, hr - 0.2), (8.4, py, hr - 0.2), 1.3, 1.5, TIMB, end=CUT)
    a, b, c, d = (-8.6, y0, zl), (8.6, y0, zl), (8.6, y1, zu), (-8.6, y1, zu)
    boards(p, a, b, c, d, 16, (0, -0.28, 1), PLANK_R, 0.2, 0.04)
    p.poly([a, b, c, d], mul(WOODD[0], 0.7), (0, 0.28, -1))
    for x in (-8.6, 8.6):
        p.beam((x, y1, zu - 0.3), (x, y0, zl - 0.3), 0.8, 0.9, TIMB, end=CUT)
    p.beam((-8.7, y0 - 0.05, zl - 0.3), (8.7, y0 - 0.05, zl - 0.3), 0.9, 1.3, TIMB, end=CUT)
    for x in (-6.2, -2.1, 2.1, 6.2):
        plate(p, (x, y0 - 0.8, zl - 0.35), 1.1, 0.9, 0.16, n=2)
    for sx in (-1, 1):                                        # braces and front horns
        p.beam((sx * px, -py, hf - 3.0), (sx * px, -py + 3.2, hf - 0.2), 0.8, 0.7, TIMB, up=V((1, 0, 0)))
        p.beam((sx * (px - 3.0), -py - 0.1, hf - 0.1), (sx * px, -py - 0.1, hf - 3.0), 0.8, 0.7, TIMB, up=V((0, 1, 0)))
        p.horn((sx * 7.6, -6.2, zl - 0.2), (sx * 0.55, -0.12, 0.8), (sx * 0.03, 0, 1), 6.4, 1.2, segs=8, n=8)
        for z in (3.3,):
            strap(p, (sx * px, -py, z), (0, 0, 1), 1.8, 1.8, 0.8, up=V((0, 1, 0)))
    # furnace with an arched, glowing mouth
    cx, cz, rr = 0.0, 2.9, 2.3

    def hole(x0, x1, z0, z1):
        return x0 < rr + 0.2 and x1 > -rr - 0.2 and z0 < cz + rr + 0.2 and z1 > 0.7
    p.cb((0, 4.0, 3.6), (9.0, 3.6, 7.0), [MORTAR], b=0.04)
    masonry(p, -4.6, 4.6, 0, 7.0, 1.45, 2.5, [1.7, 1.7, 1.7, 1.9], (2.0, 3.0), STONE, seed=9, jit=0.06, b=0.24, hole=hole)
    for i in range(7):
        th = -90 + 180 * (i + 0.5) / 7
        with p.at(T(0, 1.35, cz) @ Ry(th)):
            p.cb((0, 0, rr + 0.55), (2 * (rr + 0.5) * math.tan(math.pi / 14) * 0.98, 1.1, 1.1), RING, b=0.2, jit=0.03)
    for sg in (-1, 1):
        p.cb((sg * (rr + 0.5), 1.35, 1.8), (1.1, 1.1, 2.2), RING, b=0.2)
    p.cb((0, 1.5, 0.6), (5.8, 1.2, 1.2), STONED, b=0.2)
    ring = [V((math.cos(math.pi * i / 8) * (rr - 0.1) + cx, 2.45, cz + math.sin(math.pi * i / 8) * (rr - 0.1))) for i in range(9)]
    pts = [V((cx + rr - 0.1, 2.45, 0.95)), *ring, V((cx - rr + 0.1, 2.45, 0.95))]
    mid = V((0, 2.45, 2.7))
    for i in range(len(pts)):
        q = pts[(i + 1) % len(pts)]
        g.poly([mid, pts[i], q], [G_HOT, G_ORANGE if i % 2 else G_AMBER, G_ORANGE], (0, -1, 0))
    masonry(p, -4.6, 4.6, 0, 7.0, 5.5, 6.1, [1.7, 1.7, 1.7, 1.9], (2.0, 3.0), STONE, seed=10, jit=0.06, b=0.24)
    for z0, z1, w_, dd in ((7.0, 10.8, 4.8, 3.9), (10.8, 13.6, 4.1, 3.4), (13.6, 16.6, 3.4, 2.9)):
        p.cb((0, 4.0, (z0 + z1) / 2), (w_, dd, z1 - z0), STONE, b=0.3, jit=0.07, taper=0.92)
    p.cb((0, 4.0, 16.75), (3.9, 3.4, 0.45), [IRON, IROND], b=0.1)
    # wood stack, quench barrel, hanging lantern and a small banner
    for row, (n, z) in enumerate(((3, 0.6), (2, 1.65), (1, 2.7))):
        for i in range(n):
            y = -2.4 + 1.15 * i + 0.58 * (3 - n)
            p.log((-6.0, y, z + 0.3), (-4.4, y + 0.1, z + 0.3), 0.58, n=7, pal=WOOD)
    p.cb((-5.2, -0.9, 0.2), (2.4, 4.0, 0.4), WOODD, b=0.05)
    barrel(p, (5.9, -0.3, 0.0), 1.2, 4.2)
    lantern(p, g, 0.0, -py - 0.4, hf - 0.8, 1.0)
    flag(p, T(-3.6, -py - 1.05, hf - 0.3), 2.2, 4.4, 0.9, 7)


# ================================================================ hall front
def door_face(p, rear=False):
    """Timber frame on one face of the hall door: legs, arch ring, cross beam, outer posts. Faces -Y at y = -5.6."""
    pl, R, Z = LAY.PLINTH, LAY.DOOR["r"], LAY.DOOR["z"]
    y = -5.7
    for sg in (-1, 1):
        p.beam((sg * 7.15, y, pl), (sg * 7.15, y, Z), 1.5, 1.4, TIMB, up=V((0, 1, 0)))
        strap(p, (sg * 7.15, y, pl + 1.8), (0, 0, 1), 1.5, 1.4, 0.7, up=V((0, 1, 0)))
        strap(p, (sg * 7.15, y, Z - 1.0), (0, 0, 1), 1.5, 1.4, 0.7, up=V((0, 1, 0)))
    n = 9
    da = math.pi / n
    for i in range(n):
        th = 90 - math.degrees(da * (i + 0.5))
        with p.at(T(0, y, Z) @ Ry(th)):
            p.cb((0, 0, R + 0.75 + 0.1), (2 * (R + 0.8) * math.tan(da / 2) * 0.99, 1.4, 1.5), TIMB, b=0.2, jit=0.03)
    for i in range(1, n, 2):
        th = 90 - math.degrees(da * (i + 0.5)) + math.degrees(da / 2) * 0
        with p.at(T(0, y - 0.45, Z) @ Ry(th)):
            p.cb((0, 0, R + 0.85), (1.2, 0.35, 1.7), [IRON, IROND], b=0.07)
    for sg in (-1, 1):                                        # outer posts with iron cap
        x = sg * 14.6
        p.beam((x, -5.4, pl), (x, -5.4, 24.3), 1.8, 1.8, TIMB, up=V((0, 1, 0)))
        p.cb((x, -5.4, 24.45), (2.8, 2.8, 1.1), [IRON, IROND], b=0.12)
        rivet(p, (x, -5.4 - 1.4, 24.45), (0, -1, 0), 0.4)
        for z in (7.0, 14.0):
            strap(p, (x, -5.4, z), (0, 0, 1), 1.8, 1.8, 0.8, up=V((0, 1, 0)))
    p.beam((-15.0, -5.5, 19.0), (-0.1, -5.5, 19.0), 1.6, 1.8, TIMB, end=CUT)
    p.beam((0.1, -5.5, 19.05), (15.0, -5.5, 19.05), 1.6, 1.8, TIMB, end=CUT)
    for x in (-9.6, -4.4, 4.4, 9.6):
        strap(p, (x, -5.5, 19.0), (1, 0, 0), 1.6, 1.8, 0.7)
    for sg in (-1, 1):
        p.beam((sg * 14.6, -5.5, 15.6), (sg * 11.3, -5.5, 19.0), 0.9, 0.8, TIMB, up=V((0, 1, 0)))


@builder("hall-front-door")
def _(p, g, r):
    pl, R, Z, W = LAY.PLINTH, LAY.DOOR["r"], LAY.DOOR["z"], LAY.DOOR["ring"]
    p.cb((0, 0, pl / 2), (32, 12.6, pl - 0.1), [MORTAR], b=0.02)
    masonry(p, -16, 16, 0, pl, -6.3, 6.3, [1.9, 1.7], (3.2, 5.2), GATE, seed=3, jit=0.08, b=0.3)
    p.cb((0, 0, pl + 0.1), (12.4, 12.2, 0.2), TIMB, b=0.05, grain=True)
    for sg in (-1, 1):
        p.cb((sg * 11.6, 0, (pl + 21.4) / 2), (8.0, 9.2, 21.4 - pl), [MORTAR], b=0.02)
        p.cb((sg * 7.6, 0, Z + 5.0), (3.2, 9.2, 5.4), [MORTAR], b=0.02)
        p.cb((sg * 5.2, 0, Z + 7.6), (3.4, 9.2, 3.2), [MORTAR], b=0.02)
    p.cb((0, 0, 19.6), (20.0, 9.0, 4.6), [MORTAR], b=0.02)

    def hole(a, c, z0, z1):
        x = 0.0 if a < 0 < c else min(abs(a), abs(c))
        return math.hypot(x, max(z0 - Z, 0)) < R + 1.25 if z1 > Z else x < R + 1.4
    for sg in (-1, 1):
        x0, x1 = sorted((sg * 7.6, sg * 16.0))
        masonry(p, x0, x1, pl, 21.4, -4.8, 4.8, [3.1, 2.9, 3.0, 2.9, 3.0, 2.9], (2.6, 4.2), GATE, seed=21 + sg, jit=0.09, b=0.30, hole=hole)
    masonry(p, -10.0, 10.0, 17.4, 21.4, -4.6, 4.6, [2.0, 2.0], (2.6, 4.2), GATE, seed=8, jit=0.09, b=0.30)
    for x, w, z0, h in ((-14.2, 3.0, 21.2, 1.0), (-11.0, 3.0, 21.2, 1.7), (-7.8, 3.0, 21.2, 1.0), (7.8, 3.0, 21.2, 1.0), (11.0, 3.0, 21.2, 1.7), (14.2, 3.0, 21.2, 1.0)):
        p.cb((x, 0, z0 + h / 2), (w, 5.6, h), GATE, b=0.3, jit=0.1, taper=0.9)
    n = 11
    da = math.pi / n
    for i in range(n):                                        # stone ring, full depth
        th = 90 - math.degrees(da * (i + 0.5))
        w = W + (0.3 if i % 2 else 0.0)
        with p.at(T(0, 0, Z) @ Ry(th)):
            p.cb((0, 0, R + w / 2), (2 * R * math.tan(da / 2) * 0.995, 9.6 + (0.4 if i % 2 else 0), w), RING, b=0.24, jit=0.04, taper=((R + w) / R, 1.0))
    for sg in (-1, 1):
        z = pl
        for i, (h, w) in enumerate(((2.1, 3.0), (2.0, 2.7), (1.9, 2.4))):
            p.cb((sg * (R + w / 2), 0, z + h / 2), (w, 9.6 - i * 0.3, h - 0.05), RING, b=0.26, jit=0.05)
            z += h
        boards(p, (sg * R, -4.7, pl + 0.15), (sg * R, 4.7, pl + 0.15), (sg * R, 4.7, Z - 0.1), (sg * R, -4.7, Z - 0.1), 9, (-sg, 0, 0), WOODD, 0.12)
    # cross tie inside the passage with two lanterns
    p.beam((-5.6, 0, 14.5), (5.6, 0, 14.5), 1.2, 1.5, TIMB, end=CUT)
    for x in (-3.0, 3.0):
        lantern(p, g, x, 0, 13.7, 1.0)
    door_face(p)
    with p.at(Rz(180)):
        door_face(p, True)
    # skull banners, horns and a timber crest on the front
    for sg in (-1, 1):
        flag(p, T(sg * 9.9, -6.15, 18.3), 3.3, 7.6, 1.35, 6 + sg)
        p.horn((sg * 11.4, -1.6, 21.5), (sg * 0.75, 0.0, 0.7), (sg * 0.02, 0, 1), 9.5, 1.6, segs=9, n=8)
        p.horn((sg * 4.4, -1.8, 21.5), (sg * 0.55, 0.0, 1.0), (sg * 0.05, 0, 1), 5.2, 1.0, segs=6, n=7)
    for x, h in ((-8.0, 24.6), (-5.6, 25.4), (-2.8, 24.8), (2.8, 24.8), (5.6, 25.4), (8.0, 24.6)):
        p.stake(x, -3.6, 21.2, h, 0.78, tip=2.3, pal=TIMB)
    p.beam((-3.5, -5.9, 22.4), (3.5, -5.9, 22.4), 0.7, 0.7, TIMB, end=CUT)
    flag(p, T(0, -6.1, 22.0), 3.8, 5.7, 1.5, 4)
    skull(p, T(0, -4.7, 24.0), 0.95, tusk=0.6)


def wing_body(p, x0, x1, seed):
    """Wall piece between x0 and x1: block masonry, a timber storey with posts every 4 studs, braces, iron plates and a crest of stakes."""
    xc, ln = (x0 + x1) / 2, x1 - x0
    p.cb((xc, 0, 4.4), (ln - 0.2, 4.8, 8.8), [MORTAR], b=0.02)
    masonry(p, x0, x1, 0, 9.0, -2.8, 2.8, [3.4, 3.0, 2.6], (2.8, 5.0), GATE, seed=seed, jit=0.10, b=0.34)
    p.cb((xc, 0, 12.0), (ln - 0.2, 4.4, 6.0), [MORTAR], b=0.02)
    boards(p, (x0, -2.45, 9.1), (x1, -2.45, 9.1), (x1, -2.45, 14.8), (x0, -2.45, 14.8), max(4, int(ln / 1.05)), (0, -1, 0), WOODD, 0.12)
    boards(p, (x1, 2.45, 9.1), (x0, 2.45, 9.1), (x0, 2.45, 14.8), (x1, 2.45, 14.8), max(4, int(ln / 1.05)), (0, 1, 0), WOODD, 0.12)
    p.beam((x0, -2.85, 9.2), (x1, -2.85, 9.2), 1.2, 1.3, TIMB, end=CUT)
    p.beam((x0, -2.85, 14.9), (x1, -2.85, 14.9), 1.2, 1.3, TIMB, end=CUT)
    p.beam((x0, 2.85, 14.9), (x1, 2.85, 14.9), 1.2, 1.3, TIMB, end=CUT)
    posts = [x for x in (-14, -10, -6, -2, 2, 6, 10, 14) if x0 + 0.3 < x < x1 - 0.3]
    for x in posts:
        p.beam((x, -2.85, 9.2), (x, -2.85, 15.0), 1.1, 1.3, TIMB, up=V((0, 1, 0)))
        plate(p, (x, -3.4, 12.0), 0.9, 0.9, 0.14, n=2)
    for a, b in zip(posts, posts[1:]):
        k = int((a + b) / 8) % 2
        p.beam((a if k else b, -2.8, 9.6), (b if k else a, -2.8, 14.5), 0.7, 0.6, TIMB, up=V((0, 1, 0)))
    rng = random.Random(seed)
    for i in range(int(ln / 2)):
        x = x0 + 1.0 + 2.0 * i
        if x < x1:
            p.stake(x, 0.0, 14.9, (17.7, 18.4, 17.3, 18.2)[i % 4] + rng.uniform(-0.1, 0.1), 0.72, tip=2.2, lean=(0.05 * (-1) ** i, 0), pal=TIMB)


@builder("hall-front-wing")
def _(p, g, r):
    wing_body(p, -8, 8, 41)


def end_piece(p, g, sg):
    """Corner tower on the closed side (x = sg * 8.2 .. sg * 1), the wall piece on the inner side."""
    wing_body(p, *sorted((sg * 1.0, -sg * 8.0)), 43 + sg)
    xs = sorted((sg * 7.9, sg * 1.0))
    xc = sg * 4.45
    p.cb((xc, 0, 8.0), (6.6, 6.8, 16.0), [MORTAR], b=0.02)
    masonry(p, xs[0], xs[1], 0, 16.2, -3.8, 3.8, [3.4, 3.1, 3.1, 3.2, 3.4], (2.2, 3.8), GATE, seed=51 + sg, jit=0.09, b=0.32)
    p.cb((xc, 0, 16.5), (7.4, 8.2, 0.9), RING, b=0.3, jit=0.05, taper=1.0)
    for ex in (-1, 1):
        for ey in (-1, 1):
            p.beam((xc + ex * 3.0, ey * 3.4, 16.9), (xc + ex * 3.0, ey * 3.4, 19.0), 0.7, 0.7, TIMB, up=V((0, 1, 0)))
            p.horn((xc + ex * 2.8, ey * 3.0, 17.0), (ex * 0.35, ey * 0.35, 1.0), (ex * 0.05, ey * 0.05, 1.0), 4.2, 0.8, segs=6, n=7)
    for z in (6.0, 12.4):
        strap(p, (xc, -0.0, z), (0, 0, 1), 7.2, 7.6, 0.8, 0.16)
    p.beam((xs[0] - 0.1, -3.95, 14.2), (xs[1] + 0.1, -3.95, 14.2), 0.9, 0.9, TIMB, end=CUT)
    flag(p, T(xc, -4.2, 14.0), 3.0, 8.0, 1.25, 8 + sg)
    p.beam((xc - 1.6, -4.4, 14.0), (xc + 1.6, -4.4, 14.0), 0.5, 0.5, [IROND])
    with p.at(T(xc, 0, 0)):
        stave_basket(p, g, 17.0, flame=2.5, seed=4)


@builder("hall-front-end-left")
def _(p, g, r):
    end_piece(p, g, -1)


@builder("hall-front-end-right")
def _(p, g, r):
    end_piece(p, g, 1)


@builder("hall-steps")
def _(p, g, r):
    rng = random.Random(9)
    for k in range(1, 5):
        yk = -4.4 + 2.2 * (k - 1)
        p.cb((0, (yk + 4.4) / 2, STEP_H * k / 2), (14.0, 4.4 - yk, STEP_H * k), STONE, b=0.22, jit=0.03, taper=0.99)
        for x in (-3.5, 3.5):
            p.slit((x + rng.uniform(-1, 1), yk + 1.1, STEP_H * k + 0.02), V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1)), 2.2, 0.12, mul(STONE[0], 0.6))
    for sg in (-1, 1):
        for k in range(1, 5):
            yk = -4.4 + 2.2 * (k - 1)
            h = 0.8 + STEP_H * k
            p.cb((sg * 7.8, yk + 1.1, h / 2), (1.6, 2.2, h), STONED, b=0.26, jit=0.05, taper=0.94)
            p.cb((sg * 7.8, yk + 1.1, h + 0.12), (1.9, 2.4, 0.3), STONE, b=0.1)


STEP_H = LAY.STEP


# ================================================================ props
@builder("lantern-hook-post")
def _(p, g, r):
    p.cb((-1.8, 0, 0.55), (3.6, 3.2, 1.1), STONE, b=0.28, jit=0.07, taper=0.88)
    p.beam((-1.8, 0, 0.9), (-1.8, 0, 11.2), 1.4, 1.4, TIMB, up=V((0, 1, 0)))
    strap(p, (-1.8, 0, 3.0), (0, 0, 1), 1.4, 1.4, 0.7, up=V((0, 1, 0)))
    p.cb((-1.8, 0, 11.45), (2.3, 2.3, 0.9), [IRON, IROND], b=0.12)
    rivet(p, (-1.8, -1.15, 11.45), (0, -1, 0), 0.36)
    p.beam((-1.8, 0, 10.0), (3.1, 0, 10.0), 0.6, 0.6, [IROND, IRON], end=None)
    p.beam((-1.8, 0, 7.6), (1.4, 0, 9.8), 0.55, 0.5, [IROND], up=V((0, 1, 0)))
    p.cb((3.1, 0, 10.05), (0.5, 0.5, 0.5), [IRONL], b=0.1)
    plate(p, (-1.8, -0.85, 9.0), 1.0, 1.0, 0.14, n=2)
    lantern(p, g, 3.1, 0, 9.9, 1.15)


@builder("goods-table-pots")
def _(p, g, r):
    rng = random.Random(6)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.beam((sx * 3.8, sy * 1.5, 0.0), (sx * 3.8, sy * 1.5, 3.0), 0.8, 0.8, TIMB, up=V((0, 1, 0)))
    p.cb((0, 0, 3.15), (8.6, 3.8, 0.55), WOODL, b=0.12, grain=True)
    p.cb((0, 0, 1.2), (7.6, 3.0, 0.3), WOODD, b=0.06)
    for sx in (-1, 1):
        strap(p, (sx * 3.8, -1.5, 2.4), (0, 0, 1), 0.8, 0.8, 0.5, 0.1, up=V((0, 1, 0)))
    zt = 3.45
    for i, x in enumerate((-3.4, -2.0, -0.4)):
        pot(p, (x, rng.uniform(-0.7, 0.7), zt), rng.uniform(0.6, 0.8), rng.uniform(1.3, 2.2))
    basket(p, (2.0, -0.6, zt), 1.25, 1.0)
    fruit(p, (2.0, -0.6, zt + 0.9), 0.7, 5, 0.5)
    pot(p, (3.5, 0.6, zt), 0.7, 1.2)
    for k in range(3):
        p.cb((0.7, 0.9, zt + 0.17 + 0.34 * k), (1.5 - 0.15 * k, 1.5 - 0.15 * k, 0.34), CLAY, b=0.1)
    pot(p, (-3.0, 0.9, 1.5), 0.8, 1.2)
    pot(p, (-1.8, 0.9, 1.5), 0.6, 0.9)


@builder("goods-barrels")
def _(p, g, r):
    barrel(p, (-1.85, -1.55, 0.0), 1.6, 4.2)
    barrel(p, (1.85, -0.95, 0.0), 1.6, 4.2, m=Rz(30))
    barrel(p, (-0.05, 2.1, 0.0), 1.6, 4.2, m=Rz(70))
    sack(p, (2.5, 2.2, 0.0), 1.0, 2.0, 30)


@builder("goods-crates")
def _(p, g, r):
    def corners(c, s, h, yaw):
        with p.at(T(*c) @ Rz(yaw)):
            for sx in (-1, 1):
                for sy in (-1, 1):
                    p.cb((sx * (s / 2 - 0.05), sy * (s / 2 - 0.05), h / 2), (0.5, 0.5, h * 0.96), [IRON, IROND], b=0.07)
                    for z in (0.25, h - 0.25):
                        p.cb((sx * (s / 2 - 0.12), sy * (s / 2 - 0.12), z), (1.0, 1.0, 0.5), [IRONL, IRON], b=0.1)
            rivet(p, (0, -s / 2 - 0.02, h * 0.5), (0, -1, 0), 0.32)
    crate(p, (-1.2, -0.3, 0.0), 4.2, 6, TIMB, 3.8)
    corners((-1.2, -0.3, 0.0), 4.2, 3.8, 6)
    crate(p, (0.4, 0.0, 3.8), 3.2, -14, TIMB, 2.6)
    corners((0.4, 0.0, 3.8), 3.2, 2.6, -14)
    crate(p, (2.2, -1.3, 0.0), 2.4, 20, TIMB, 3.0)
    corners((2.2, -1.3, 0.0), 2.4, 3.0, 20)
    sack(p, (2.6, 1.7, 0.0), 1.1, 2.2, 10)


@builder("anvil-stone-block")
def _(p, g, r):
    p.cb((0, 0, 1.4), (8.6, 6.2, 2.8), STONE, b=0.4, jit=0.07, taper=(0.9, 0.9))
    p.cb((0, 0.1, 3.1), (7.6, 5.2, 0.9), STONED, b=0.3, jit=0.05, taper=(0.94, 0.9))
    for x in (-2.8, 2.8):
        p.cb((x, -3.25, 1.4), (0.8, 0.4, 2.7), [IRON, IROND], b=0.07)
    p.cb((0, -3.3, 2.0), (8.0, 0.4, 0.5), [IRON, IROND], b=0.07)
    anvil(p, (-0.7, 0, 3.55), 0, 0.82)
    p.beam((2.8, -1.8, 3.62), (4.0, -2.1, 3.62), 0.35, 0.3, WOODL)
    p.cb((4.35, -2.2, 3.7), (0.95, 0.55, 0.55), [IRON, IRONL], b=0.08, m=Rz(18))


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
    for i, q in enumerate(mod["clear"], 1):
        near = [v for v in pts if q[0] + 0.05 < v.x < q[1] - 0.05 and q[2] < v.y < q[3] and q[4] + 0.3 < v.z < q[5]]
        if near:
            bad.append(f"{len(near)} mesh corners in free volume {i}, e.g. {tuple(round(c, 1) for c in near[0])}")
    if any(q.tris() > LAY.MAX_TRIS for q in parts):
        bad.append("too many triangles in one mesh")
    tris = sum(q.tris() for q in parts)
    line = f"TOYORC {aid} {tris} tris in {len(parts)} meshes, size {tuple(round(d, 1) for d in dims)} low {tuple(round(v, 1) for v in lo)}"
    if bad and not draft:
        raise SystemExit(f"{line}\n  {aid}: " + "; ".join(bad))
    b = L.Build(aid, "Toy Orc " + mod["title"].title(), max_tris=LAY.MAX_TRIS * len(parts), xy_tol=3.0 * S, props={"eldoria_world": "orc", "eldoria_solid": False, "eldoria_ground_embed": 0.6 * S, "eldoria_kit": "toy orc market square"})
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
    spec.update(maxTriangles=LAY.MAX_TRIS * n, maxTrianglesPerMesh=LAY.MAX_TRIS, budgetBasis=f"hard limit {LAY.MAX_TRIS} triangles per mesh x {n} meshes ({LAY.DOC})", subcategory=mod["cat"], realm="orc", group="toy orc market square", textures=None, exportVertexColor=True)
    spec["collision"]["note"] = ("boxes only, single source tools/gen/toy_orc_market_layout.py, Roblox data tools/studio/toy_orc_market_data.luau" if mod["boxes"] else "no collision") + ("; barrier: tops <= 3.8 or >= 15 studs" if mod["barrier"] else "")
    if mod["cells"]:
        spec["grid"] = {"cellStuds": LAY.CELL, "cells": [list(c) for c in mod["cells"]], "sockets": [dict(type=s[0], position=list(s[1:4]), directionDeg=s[4]) for s in mod["sockets"]]}
    glow = [q.name for q in parts if q.glow]
    spec["colour"] = {"method": "flat palette colour per face x tint x ambient occlusion in the vertex colour attribute Col (sRGB), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)", "material": f"{FLAT} (white, no texture)", "glowMeshes": glow,
                      "glowNote": f"{GLOW}: white material, amber tones in the vertex colour; set the MeshPart material to Neon in Studio" if glow else None, "studioStatus": status[0]}
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures)"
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
    data = {"id": aid, "summary": mod["summary"] + ".", "category": mod["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", "outer-zone", "market", *mod["tags"]}), "ids": [{"type": "Model", "id": st[3], "state": "current"}] if st[3] else [], "placement": place,
            "notes": f"Pivot, front, sockets and collision: assets/specs/{aid}.json. Kit rules, composition and review record: {LAY.DOC}. {st[2]} No owner approval of the design is recorded. Part of the outer orc zone market square; replaces no old model."}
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
    if new:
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
    if not draft and not failed and "--only" not in argv:
        pictures()
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
