"""Toy orc great hall interior kit (env-toyorc-hall-in-*, outer orc zone): dark stone panels with timber and iron, corner, tusk entrance, forge hearth, tables, benches, rug, post, paving.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_hall.py -- [--only key,key] [--replace] [--draft] [--list]

Same output files per id as tools/gen/toy_orc_gate.py. Ids, sizes, sockets and colliders come from the bpy-free toy_orc_hall_layout.py; primitives, palette and shared assemblies from the
landscape and gate kits. Geometry only from code; the arrangement follows a private owner reference; no picture is stored in the repo. Notes: docs/TOY-ORC-HALL.md.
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

import toy_orc_hall_layout as LAY  # noqa: E402
from toy_orc_gate import BRICK, IVORY, TIMB, flag, mark, plate, rivet, strap  # noqa: E402
from toy_orc_landscape import boxes_to_collision, coals, shield, slab_grid, tile_base  # noqa: E402
from toy_orc_landscape_geo import (CREAM, CUT, FLAT, G_AMBER, G_HOT, G_ORANGE, GLOW, IRON, IROND, IRONL, LEATHER, MORTAR, REDD, S, STONE, TAU, V, WOODD, WOODL, Part, Rx, Ry, Rz,  # noqa: E402
                                   T, banner, bvh_of, fire, hx, masonry, mul)

BUILD = {}
HS = [hx(c) for c in ("#3E3C47", "#46434F", "#393741", "#4D4A56")]               # hall stone: dark violet grey
HSL = [hx(c) for c in ("#6A6670", "#736F79", "#615D67")]                         # plinth and hearth stone, a step lighter
FLOORC = [hx(c) for c in ("#7B6E6F", "#85787A", "#716467", "#8A7D7E")]           # warm grey-brown flagstones
TIMD = [hx(c) for c in ("#7A3E27", "#84462E", "#6E3622", "#8A4A32")]             # roof timber, darker than the outdoor red-brown
RUG, RUGD = hx("#9E2B2E"), hx("#7A1F24")
H = LAY.HEIGHT


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


# ================================================================ shared pieces
def lantern(p, g, x, y, ztop, drop=3.0):
    """Iron lantern on a chain from a beam at ztop: cap, four corner posts, glowing panes (glow mesh), foot."""
    p.beam((x, y, ztop), (x, y, ztop - drop), 0.22, 0.22, [IROND])
    p.cb((x, y, ztop - drop - 0.25), (0.9, 0.9, 0.5), [IROND], b=0.08)
    z = ztop - drop - 0.5
    p.cb((x, y, z - 0.15), (2.0, 2.0, 0.4), [IROND], b=0.08, taper=0.55)
    p.cb((x, y, z - 2.55), (1.7, 1.7, 0.3), [IROND], b=0.06)
    for f in range(4):
        with g.at(T(x, y, 0) @ Rz(90 * f)), p.at(T(x, y, 0) @ Rz(90 * f)):
            c, w = V((0, -0.70, z - 1.35)), 0.62
            qd = [V((-w, -0.70, z - 2.30)), V((w, -0.70, z - 2.30)), V((w, -0.70, z - 0.45)), V((-w, -0.70, z - 0.45))]
            for i in range(4):
                g.poly([c, qd[i], qd[(i + 1) % 4]], [G_HOT, G_AMBER, G_ORANGE], (0, -1, 0))
            p.cb((0.70, -0.70, z - 1.35), (0.26, 0.26, 2.1), [IROND], b=0.05)
            p.cb((0, -0.74, z - 1.35), (1.3, 0.12, 0.14), [IROND], b=0.03)


def hammer_beam(p, x, face, reach=5.5, z=20.2):
    """Hammer beam bracket under the roof: stone corbel, projecting beam with iron cap and a knee brace; returns the end point (for a lantern)."""
    p.cb((x, face - 0.5, z - 2.2), (3.4, 2.0, 1.7), HSL, b=0.3, taper=(0.9, 0.9))
    end = V((x, face - reach, z + 0.2))
    p.beam((x, face - 0.2, z), end, 1.5, 1.3, TIMB, up=V((1, 0, 0)), end=CUT)
    p.beam((x, face - 0.4, z - 5.6), (x, face - reach + 0.9, z - 0.7), 0.95, 0.8, TIMD, up=V((1, 0, 0)), end=CUT)
    p.cb((x, face - reach + 0.35, z + 0.2), (1.8, 0.7, 1.9), [IRON, IROND], b=0.1)
    for sx in (-0.55, 0.55):
        rivet(p, (x + sx, face - reach - 0.02, z + 0.2), (0, -1, 0), 0.3)
    return end


def timber_frame(p, face=-4.15):
    """Posts at both ends with iron straps, tie beam with plates, top plate and diagonal braces; face = centre of the posts in y."""
    for sg in (-1, 1):
        x = sg * 7.2
        p.beam((x, face, 0), (x, face, H), 1.6, 1.2, TIMB, up=V((0, 1, 0)))
        for z in (3.2, 9.0, 15.0, 21.0):
            strap(p, (x, face, z), (0, 0, 1), 1.6, 1.2, 0.9, 0.16, up=V((0, 1, 0)))
        p.beam((sg * 6.4, face - 0.3, 16.0), (sg * 3.2, face - 0.3, 21.2), 0.9, 0.7, TIMD, up=V((0, 1, 0)))
    p.beam((-7.9, face - 0.35, 17.0), (7.9, face - 0.35, 17.0), 1.3, 1.5, TIMB)
    for x in (-5.0, 5.0):
        strap(p, (x, face - 0.35, 17.0), (1, 0, 0), 1.3, 1.5, 0.8, 0.14)
    plate(p, (0, face - 1.1, 17.0), 2.2, 1.9)
    p.beam((-7.9, face - 0.15, 23.0), (7.9, face - 0.15, 23.0), 1.4, 1.9, TIMD)


def panel_core(p, seed):
    masonry(p, -8, 8, 0, H, -4.0, 4.0, [3.8, 3.6, 3.4, 3.3, 3.1, 3.6, 3.2], (3.0, 5.2), HS, seed=seed, jit=0.07, b=0.28, proud=0.2)
    p.cb((0, -4.35, 0.95), (15.9, 1.0, 1.9), HSL, b=0.3, taper=(0.99, 0.96))
    timber_frame(p)


# ================================================================ panels
@builder("hall-in-panel-stone")
def _(p, g, r):
    panel_core(p, 11)
    hammer_beam(p, 0.0, -4.0)


@builder("hall-in-panel-shields")
def _(p, g, r):
    panel_core(p, 13)
    end = hammer_beam(p, 0.0, -4.0, 4.6)
    lantern(p, g, 0.0, end.y + 0.1, end.z - 0.95, 2.6)
    for x, k in ((-3.7, 1.0), (3.7, -1.0)):
        shield(p, T(x, -4.25, 9.6) @ Rx(90), 2.75)


@builder("hall-in-panel-banner")
def _(p, g, r):
    panel_core(p, 17)
    hammer_beam(p, 0.0, -4.0)
    p.beam((-3.0, -5.0, 16.4), (3.0, -5.0, 16.4), 0.5, 0.5, [IROND])
    flag(p, T(0, -5.15, 16.1), 4.8, 10.5, 1.9, 6)
    for sx in (-1, 1):
        p.cb((sx * 3.1, -5.0, 16.4), (0.6, 0.6, 0.6), [IRONL], b=0.12)


@builder("hall-in-corner")
def _(p, g, r):
    masonry(p, -8, 4, 0, H, -4.0, 4.0, [3.8, 3.6, 3.4, 3.3, 3.1, 3.6, 3.2], (3.0, 5.2), HS, seed=23, jit=0.07, b=0.28, proud=0.2)
    with p.at(Rz(-90)):
        masonry(p, 4, 8, 0, H, -4.0, 4.0, [3.8, 3.6, 3.4, 3.3, 3.1, 3.6, 3.2], (3.0, 5.2), HS, seed=29, jit=0.07, b=0.28, proud=0.2)
    p.cb((-4.5, -4.5, 0.95), (4.6, 1.0, 1.9), HSL, b=0.3, taper=(0.96, 0.96))
    c = -4.0
    p.cb((c, c, 1.0), (3.3, 3.3, 2.0), HSL, b=0.3, taper=0.9)
    p.beam((c, c, 1.8), (c, c, H), 2.6, 2.6, TIMB, up=V((0, 1, 0)))
    for z in (3.4, 9.0, 15.0, 21.0):
        strap(p, (c, c, z), (0, 0, 1), 2.6, 2.6, 1.0, 0.16, up=V((0, 1, 0)))
    p.beam((-7.9, -4.5, 17.0), (c, -4.5, 17.0), 1.3, 1.5, TIMB)
    with p.at(Rz(-90)):
        p.beam((4.0, -4.5, 17.0), (7.9, -4.5, 17.0), 1.3, 1.5, TIMB)
    p.beam((-7.9, -4.3, 23.0), (-3.4, -4.3, 23.0), 1.4, 1.9, TIMD)
    with p.at(Rz(-90)):
        p.beam((3.4, -4.3, 23.0), (7.9, -4.3, 23.0), 1.4, 1.9, TIMD)
    p.beam((c, c, 19.5), (-7.0, -7.0, 21.4), 0.9, 0.8, TIMB, up=V((0, 0, 1)), end=CUT)
    p.beam((c - 0.4, c - 0.4, 15.6), (-6.4, -6.4, 20.6), 0.7, 0.6, TIMD, up=V((0, 0, 1)), end=CUT)
    lantern(p, g, -7.0, -7.0, 21.0, 2.6)


# ================================================================ entrance
@builder("hall-in-door-frame")
def _(p, g, r):
    R, Z = LAY.ARCH["r"], LAY.ARCH["z"]
    D = 4.3                                                    # half depth of the arch stones
    for sg in (-1, 1):
        p.cb((sg * 12.3, 0, 7.2), (7.4, 6.8, 14.4), [MORTAR], b=0.02)
        p.cb((sg * 7.9, 0, 12.9), (2.6, 7.2, 3.4), HS, b=0.2)
        p.cb((sg * 5.3, 0, 13.9), (2.8, 7.2, 1.6), HS, b=0.2)
    p.cb((0, 0, 19.5), (32.0, 6.8, 9.0), [MORTAR], b=0.02)

    def hole(a, c, z0, z1):                                    # blocks that would reach into the arch stones stay out
        x = 0.0 if a < 0 < c else min(abs(a), abs(c))
        return math.hypot(x, max(0.0, max(z0 - Z, 0))) < R + 1.25 if z1 > Z else x < R + 1.4
    for sg in (-1, 1):
        x0, x1 = sorted((sg * 7.9, sg * 16.0))
        masonry(p, x0, x1, 0, 14.6, -4.0, 4.0, [3.2, 2.9, 2.9, 2.8, 2.8], (2.4, 4.0), HS, seed=31 + sg, jit=0.09, b=0.30, hole=hole)
    masonry(p, -16, 16, 14.6, H, -4.0, 4.0, [3.2, 3.1, 3.1], (2.6, 4.4), HS, seed=37, jit=0.09, b=0.30)
    masonry(p, -9.6, 9.6, 13.2, 15.2, -3.4, 3.4, [1.0, 1.0], (2.6, 4.2), HS, seed=9, jit=0.05, b=0.2)
    ring_t = 2.7
    n = 11
    da = math.pi / n
    for i in range(n):                                         # arch stones, bevelled voussoirs
        th = 90 - math.degrees(da * (i + 0.5))
        w = ring_t + (0.35 if i % 2 else 0.0)
        with p.at(T(0, 0, Z) @ Ry(th)):
            p.cb((0, 0, R + w / 2), (2 * R * math.tan(da / 2) * 0.995, 2 * D + (0.3 if i % 2 else 0.0), w), HSL, b=0.24, jit=0.04, taper=((R + w) / R, 1.0))
    for sg in (-1, 1):
        z = 0.0
        for i, (h, w) in enumerate(((2.3, 3.5), (1.9, 3.0), (1.8, 2.7))):
            p.cb((sg * (R + w / 2), 0, z + h / 2), (w, 2 * D - i * 0.2, h - 0.05), HSL, b=0.26, jit=0.05)
            z += h
        # timber post beside the arch with iron straps, sloped stone footing outside it
        x = sg * 9.95
        p.beam((x, -4.25, 0.0), (x, -4.25, H), 1.8, 1.2, TIMB, up=V((0, 1, 0)))
        for zz in (3.6, 8.6, 13.2, 20.4):
            strap(p, (x, -4.25, zz), (0, 0, 1), 1.8, 1.2, 0.9, 0.16, up=V((0, 1, 0)))
        p.cb((sg * 13.6, -4.4, 2.1), (4.6, 1.2, 4.2), HSL, b=0.3, taper=(0.84, 0.8))
        p.beam((x + sg * 0.5, -4.45, 11.4), (sg * 13.7, -4.45, 16.0), 0.9, 0.8, TIMD, up=V((0, 1, 0)), end=CUT)
        p.beam((sg * 13.7, -4.25, 0.0), (sg * 13.7, -4.25, H), 1.6, 1.2, TIMB, up=V((0, 1, 0)))
        for zz in (6.0, 12.0, 18.4):
            strap(p, (sg * 13.7, -4.25, zz), (0, 0, 1), 1.6, 1.2, 0.8, 0.16, up=V((0, 1, 0)))
        # lantern on a bracket
        p.beam((x, -4.5, 20.0), (sg * 11.9, -8.6, 20.6), 0.8, 0.8, TIMB, up=V((0, 0, 1)), end=CUT)
        p.beam((x, -4.5, 14.6), (sg * 11.9, -8.4, 19.8), 0.7, 0.6, TIMD, up=V((0, 0, 1)), end=CUT)
        lantern(p, g, sg * 11.9, -8.6, 20.2, 2.4)
        # curved ivory horn on an iron collar over the beam
        p.horn((sg * 4.6, -5.5, 16.6), (sg * 0.9, 0, 0.55), (sg * -0.8, 0, 0.9), 8.6, 1.3, segs=8, n=8, col=IVORY, dark=hx("#B58A5A"), collar=True)
    # crossbeam over the arch with plates and straps
    p.beam((-13.7, -4.55, 15.6), (13.7, -4.55, 15.6), 1.5, 1.8, TIMB, end=CUT)
    for x in (-8.0, -3.4, 3.4, 8.0):
        strap(p, (x, -4.55, 15.6), (1, 0, 0), 1.5, 1.8, 0.8, 0.15)
    plate(p, (0, -5.55, 15.6), 3.6, 2.4)
    p.beam((-13.7, -4.25, 21.0), (13.7, -4.25, 21.0), 1.3, 1.6, TIMD)
    p.beam((-13.7, -4.45, 23.0), (13.7, -4.45, 23.0), 1.4, 1.9, TIMD)


# ================================================================ forge hearth
@builder("hall-in-hearth-forge")
def _(p, g, r):
    W, Dp, B = LAY.HEARTH["w"] / 2, LAY.HEARTH["d"] / 2, LAY.HEARTH["base"]
    o = 5.5                                                    # half width of the firebox
    # cores
    for sg in (-1, 1):
        p.cb((sg * (o + W) / 2, 0, B / 2), (W - o - 0.2, 2 * Dp - 0.4, B - 0.2), [MORTAR], b=0.02)
    p.cb((0, 1.9, B / 2), (2 * o, 6.2, B - 0.2), [MORTAR], b=0.02)
    for sg in (-1, 1):
        x0, x1 = sorted((sg * o, sg * W))
        masonry(p, x0, x1, 0, B, -Dp, Dp, [3.4, 3.2, 2.9], (2.6, 4.0), HSL, seed=41 + sg, jit=0.08, b=0.3, proud=0.2)
    masonry(p, -o, o, B - 1.5, B + 0.4, -Dp, Dp, [1.9], (2.4, 3.4), HSL, seed=43, jit=0.06, b=0.3, proud=0.15)
    masonry(p, -o, o, 0, 2.4, -Dp, -1.0, [2.4], (2.4, 3.8), HSL, seed=44, jit=0.05, b=0.26, proud=0.15)
    p.cb((0, 1.9, 4.6), (2 * o - 0.6, 1.0, 5.6), HS, b=0.2)                                       # sooty back of the firebox at y -1
    p.cb((0, -0.55, 4.6), (2 * o - 0.4, 0.3, 5.4), [IROND], b=0.05)
    # grate with bars and a log
    for i in range(-4, 5):
        p.beam((i * 1.1, -4.3, 2.4), (i * 1.1, -1.6, 2.6), 0.32, 0.32, [IROND])
    p.beam((-4.4, -4.2, 2.8), (4.4, -4.2, 2.8), 0.4, 0.4, [IRON])
    p.log((-3.6, -3.4, 3.3), (3.0, -2.6, 3.3), 0.62, n=7, pal=TIMD, cap=CUT)
    p.log((-2.4, -2.0, 3.0), (3.6, -3.2, 3.0), 0.55, n=7, pal=TIMD, cap=CUT)
    coals(p, g, (0, -2.4, 2.4), 3.6, 9, 5, 0.6)
    fire(g, (0, -2.5, 2.7), 3.7, 4.8, 7, 3)
    # iron band across the lintel with rivets
    p.cb((0, -Dp - 0.2, B + 0.35), (2 * o + 1.8, 0.4, 0.7), [IRON, IROND], b=0.08)
    for x in (-4.6, -2.3, 0, 2.3, 4.6):
        rivet(p, (x, -Dp - 0.42, B + 0.35), (0, -1, 0), 0.3)
    # hood in four tiers, then the chimney
    tiers = ((B, 14.0, 14.0, 5.0), (14.0, 16.6, 10.2, 3.5), (16.6, 19.0, 7.8, 2.4), (19.0, H, 4.4, 1.4))
    for z0, z1, hw, fy in tiers:
        p.cb((0, (5.0 - fy) / 2, (z0 + z1) / 2), (2 * hw, 5.0 + fy, z1 - z0), HSL if z0 < 17 else HS, b=0.34, jit=0.08, taper=(0.92, 0.96))
    for z0, hw, fy in ((14.0, 10.8, 3.6), (16.6, 8.4, 2.5), (19.0, 5.2, 1.5)):
        p.cb((0, (5.0 - fy) / 2, z0), (2 * hw, 5.0 + fy + 0.4, 0.8), [IROND, IRON], b=0.1)
    for z in (20.8, 23.0):
        p.cb((0, 1.6, z), (9.4, 6.8, 0.8), [IRON, IROND], b=0.1)
    for x in (-3.4, 0, 3.4):
        rivet(p, (x, -1.95, 20.8), (0, -1, 0), 0.34)
    # skull banner on the second tier, hung from an iron bar
    p.beam((-3.0, -3.8, 16.5), (3.0, -3.8, 16.5), 0.5, 0.5, [IROND])
    flag(p, T(0, -3.98, 16.2), 4.4, 6.2, 1.7, 8)
    # tools hung on the left block: tongs and a hammer
    for sg, nm in ((-1, "tongs"), (1, "hammer")):
        x = sg * 9.6
        p.beam((x, -Dp - 0.3, 6.2), (x, -Dp - 0.3, 8.8), 0.28, 0.28, [IRON])
        if nm == "hammer":
            p.cb((x, -Dp - 0.3, 8.9), (1.1, 0.5, 0.6), [IROND], b=0.1)
        else:
            p.beam((x + 0.5, -Dp - 0.3, 6.4), (x - 0.5, -Dp - 0.3, 8.6), 0.26, 0.26, [IRON])


# ================================================================ furniture
def trestle(p, x, y0, y1, h, w=1.4):
    """Pair of splayed legs under a plank top at x with a cross piece; legs from y0 to y1 (outer feet to inner tops)."""
    for sg in (-1, 1):
        p.beam((x, sg * y0, 0.0), (x, sg * y1, h), w, w, TIMB, up=V((1, 0, 0)))
    p.beam((x, -y0 + 0.2, 1.4), (x, y0 - 0.2, 1.4), w * 0.8, 0.8, TIMD, up=V((1, 0, 0)))
    strap(p, (x, -y1, h - 0.7), (0, 0.2, 1.0), w, w, 0.6, 0.13)
    strap(p, (x, y1, h - 0.7), (0, -0.2, 1.0), w, w, 0.6, 0.13)


def candle(p, g, x, y, z, seed):
    p.cb((x, y, z + 0.18), (1.5, 1.5, 0.36), [IROND], b=0.1, taper=0.8)
    p.cb((x, y, z + 0.60), (0.5, 0.5, 0.5), [CREAM], b=0.12)
    fire(g, (x, y, z + 0.84), 0.28, 0.9, 4, seed)


@builder("hall-in-table-feast")
def _(p, g, r):
    top = 4.9
    for i in range(6):                                         # planks
        y = -3.0 + 6.0 * (i + 0.5) / 6
        p.cb((0, y, top - 0.45), (24.0, 6.0 / 6 - 0.06, 0.9), TIMB, b=0.07, jit=0.02, grain=True, var=0.08)
    for sg in (-1, 1):                                         # aprons
        p.beam((-11.4, sg * 2.5, top - 1.5), (11.4, sg * 2.5, top - 1.5), 0.7, 1.2, TIMD)
    for x in (-8.0, 8.0):
        trestle(p, x, 2.5, 2.1, top - 0.9, 1.5)
    p.beam((-8.0, 0, 1.4), (8.0, 0, 1.4), 0.9, 0.9, TIMD)
    for x in (-8.0, 8.0):
        p.cb((x, 0, 1.4), (1.2, 1.2, 1.2), [IRON, IROND], b=0.1)
    # runner: red with cream edge lines, hangs over both ends
    p.cb((0, 0, top + 0.07), (23.2, 2.7, 0.14), [RUG, mul(RUG, 0.94)], b=0.03, var=0.04)
    for sg in (-1, 1):
        p.cb((0, sg * 1.18, top + 0.15), (23.2, 0.22, 0.1), [CREAM], b=0.02)
        p.cb((sg * 11.7, 0, top - 0.95), (0.16, 2.7, 2.1), [RUG], b=0.03, var=0.05)
        for k in range(5):
            p.cb((sg * 11.74, -1.1 + 0.55 * k, top - 2.15), (0.16, 0.42, 0.7 + 0.2 * (k % 2)), [REDD], b=0.03)
        p.cb((sg * 11.8, 0, top - 0.95), (0.14, 0.24, 2.1), [CREAM], b=0.02)
    candle(p, g, -4.5, 0.0, top + 0.14, 3)
    candle(p, g, 4.5, 0.0, top + 0.14, 4)


@builder("hall-in-bench-long")
def _(p, g, r):
    top = 2.8
    for sg in (-1, 1):
        p.cb((0, sg * 0.7, top - 0.35), (24.0, 1.35, 0.7), TIMB, b=0.07, jit=0.02, grain=True, var=0.08)
    for x in (-8.0, 8.0):
        for sg in (-1, 1):
            p.beam((x, sg * 1.3, 0.0), (x, sg * 0.95, top - 0.7), 0.9, 0.9, TIMB, up=V((1, 0, 0)))
        strap(p, (x, 0, top - 0.7), (1, 0, 0), 2.6, 0.8, 0.5, 0.12, up=V((0, 0, 1)), studs=False)
    p.beam((-8.0, 0, 0.9), (8.0, 0, 0.9), 0.6, 0.6, TIMD)


@builder("hall-in-table-small")
def _(p, g, r):
    top = 4.4
    for i in range(4):
        p.cb((0, -2.7 + 5.4 * (i + 0.5) / 4, top - 0.35), (8.0, 5.4 / 4 - 0.06, 0.7), TIMB, b=0.06, jit=0.02, grain=True, var=0.08)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.beam((sx * 3.3, sy * 2.1, 0), (sx * 3.2, sy * 2.0, top - 0.7), 0.9, 0.9, TIMB, up=V((1, 0, 0)))
        p.beam((sx * 3.3, -2.0, 1.2), (sx * 3.3, 2.0, 1.2), 0.5, 0.6, TIMD)
    p.beam((-3.3, 0, 1.2), (3.3, 0, 1.2), 0.5, 0.6, TIMD)
    p.cb((0, 0, 1.15), (6.6, 3.8, 0.35), WOODD, b=0.05)
    p.cb((-2.2, -0.6, top + 0.45), (2.0, 1.8, 0.9), WOODL, b=0.1, m=Rz(8))
    p.cb((0.8, 0.9, top + 0.28), (1.4, 1.2, 0.56), WOODL, b=0.1, m=Rz(-14))
    p.beam((2.4, -1.2, top + 0.24), (3.5, -1.5, top + 0.24), 0.26, 0.26, [WOODD[0]])
    p.cb((1.9, -1.3, top + 0.3), (0.9, 0.6, 0.55), [IROND], b=0.1, m=Rz(10))
    p.beam((1.0, -1.4, top + 0.18), (2.6, -0.4, top + 0.18), 0.22, 0.22, [IRON])


@builder("hall-in-rug-red")
def _(p, g, r):
    p.cb((0, 0, 0.12), (16.0, 12.0, 0.24), [RUG, mul(RUG, 0.96)], b=0.04, var=0.03)
    p.cb((0, 0, 0.27), (15.0, 11.0, 0.08), [RUGD], b=0.02)
    for sg in (-1, 1):
        p.cb((0, sg * 5.0, 0.33), (14.2, 0.35, 0.1), [CREAM], b=0.02)
        p.cb((sg * 7.1, 0, 0.33), (0.35, 10.0, 0.1), [CREAM], b=0.02)
        for k in range(15):
            p.cb((sg * 8.15, -6.0 + 12.0 * (k + 0.5) / 15, 0.1), (0.5, 0.42, 0.2), [CREAM, mul(CREAM, 0.88)], b=0.03)
    p.cb((0, 0, 0.35), (5.0, 3.6, 0.08), [mul(RUG, 0.84)], b=0.02)
    mark(p, T(0, 0.2, 0.42) @ Rx(-90), 1.15, 0.06)


@builder("hall-in-post-beam")
def _(p, g, r):
    p.cb((0, 0, 1.0), (4.4, 4.4, 2.0), HSL, b=0.32, jit=0.06, taper=0.86)
    p.beam((0, 0, 1.8), (0, 0, 22.0), 2.4, 2.4, TIMB, up=V((0, 1, 0)))
    for z in (4.0, 9.0, 14.0, 19.0):
        strap(p, (0, 0, z), (0, 0, 1), 2.4, 2.4, 0.9, 0.16, up=V((0, 1, 0)))
    p.cb((0, 0, 22.5), (3.4, 3.4, 1.8), TIMD, b=0.2)
    for f in range(4):
        with p.at(Rz(90 * f)):
            p.beam((0, 0, 23.0), (0, -6.0, 23.0), 1.8, 2.0, TIMB, end=CUT)
            p.beam((0, -1.0, 17.6), (0, -4.8, 22.3), 0.9, 0.8, TIMD, up=V((1, 0, 0)), end=CUT)
            p.cb((0, -5.6, 23.0), (1.9, 0.7, 2.1), [IRON, IROND], b=0.1)
            rivet(p, (0.5, -5.97, 23.0), (0, -1, 0), 0.3)
            rivet(p, (-0.5, -5.97, 23.0), (0, -1, 0), 0.3)
    lantern(p, g, 0.0, -5.2, 21.9, 2.6)


# ================================================================ paving
@builder("hall-in-paving-a")
def _(p, g, r):
    tile_base(p, mul(MORTAR, 0.9), 0.4)
    slab_grid(p, 4, 0.60, FLOORC, jit=0.34, seed=21, gap=0.16, zj=0.03, merge=(((0, 0), (1, 0)), ((2, 0), (3, 1)), ((0, 1), (0, 2)), ((1, 2), (2, 3))), bev=0.14)


@builder("hall-in-paving-b")
def _(p, g, r):
    tile_base(p, mul(MORTAR, 0.9), 0.4)
    slab_grid(p, 5, 0.60, FLOORC, jit=0.30, seed=27, gap=0.16, zj=0.03, merge=(((0, 0), (2, 0)), ((3, 0), (4, 0)), ((0, 1), (1, 1)), ((2, 1), (4, 1)), ((0, 2), (0, 3)), ((1, 2), (3, 2)), ((4, 2), (4, 3))), bev=0.14)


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
    if mod["cells"] and mod["sockets"]:                       # the mesh must reach every join edge and not pass it by more than a hair
        for s in mod["sockets"]:
            ax, sg = (0, 1 if s[4] == 0 else -1) if s[4] % 180 == 0 else (1, 1 if s[4] == 90 else -1)
            reach = hi[ax] if sg > 0 else -lo[ax]
            edge = abs(s[1 + ax])
            if reach < edge - 0.35 or reach > edge + 0.4:
                bad.append(f"join face {s[4]} at {reach:.2f}, wanted {edge}")
    for i, q in enumerate(mod["clear"], 1):
        near = [v for v in pts if q[0] + 0.05 < v.x < q[1] - 0.05 and q[2] < v.y < q[3] and q[4] + 0.3 < v.z < q[5]]
        if near:
            bad.append(f"{len(near)} mesh corners in free volume {i}, e.g. {tuple(round(c, 1) for c in near[0])}")
    if any(q.tris() > LAY.MAX_TRIS for q in parts):
        bad.append("too many triangles in one mesh")
    tris = sum(q.tris() for q in parts)
    line = f"TOYORC {aid} {tris} tris in {len(parts)} meshes, size {tuple(round(d, 1) for d in dims)} low {tuple(round(v, 1) for v in lo)} high {tuple(round(v, 1) for v in hi)}"
    if bad and not draft:
        raise SystemExit(f"{line}\n  {aid}: " + "; ".join(bad))
    if draft:
        print(line, "| SIZE " + "; ".join(bad) if bad else "")
        return
    b = L.Build(aid, "Toy Orc " + mod["title"].title(), max_tris=LAY.MAX_TRIS * len(parts), xy_tol=3.0 * S, props={"eldoria_world": "orc", "eldoria_solid": False, "eldoria_ground_embed": 0.6 * S, "eldoria_kit": "toy orc great hall"})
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
    spec.update(maxTriangles=LAY.MAX_TRIS * n, maxTrianglesPerMesh=LAY.MAX_TRIS, budgetBasis=f"hard limit {LAY.MAX_TRIS} triangles per mesh x {n} meshes ({LAY.DOC})", subcategory=mod["cat"], realm="orc", group="toy orc great hall interior", textures=None, exportVertexColor=True)
    spec["collision"]["note"] = ("boxes only, single source tools/gen/toy_orc_hall_layout.py, Roblox data tools/studio/toy_orc_hall_data.luau" if mod["boxes"] else "no collision (flat, walked over)") + ("; barrier: tops <= 3.8 or >= 15 studs" if mod["barrier"] else "")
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
    all_ = LAY.merged()
    place["goesWith"] = [LAY.PREFIX + k for k in place["goesWith"] if k != key and k in all_]
    st = LAY.status_texts(aid)
    data = {"id": aid, "summary": mod["summary"] + ".", "category": mod["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", "outer-zone", *mod["tags"]}), "ids": [{"type": "Model", "id": st[3], "state": "current"}] if st[3] else [], "placement": place,
            "notes": f"Pivot, front, sockets and collision: assets/specs/{aid}.json. Kit rules, composition and review record: {LAY.DOC}. {st[2]} No owner approval of the design is recorded. Interior of the great hall, part of the outer orc zone set; replaces no old model."}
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
