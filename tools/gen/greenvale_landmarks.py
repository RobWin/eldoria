"""Greenvale hero landmarks: Willowmill, Kingsbridge, Sunken Abbey (builders only).

Imported by tools/gen/greenvale_hero.py. All dimensions in metres, authored on the 16-stud
(4.48 m) module grid, front = -Y, travel/long axis = +X, Z up. ROOT = forward-most lower
corner (min X, min Y, Z = 0) of the grid footprint. Each module is one MOD object whose own
origin is its grid-cell minimum corner. Static, anchored-friendly geometry only.
"""
import math

import bpy
from mathutils import Matrix, Vector

import common as C
from gv_lib import Build, G, MOD, STUD, X, bx
import gv_trim as T


def S(name):
    """Stone-sheet palette material (gv_trim.STONE_CELLS): masonry variants beyond the base stone/stone dark."""
    return X(name, T.HEX[name], T.ROUGH[name])

W3 = 3 * MOD     # 13.44 m = 48 studs
D2 = 2 * MOD     # 8.96 m  = 32 studs


def shift(parts, d, flip_x_len=None):
    """Translate parts (optionally mirrored in X within [0, flip_x_len]) after local building."""
    for o in parts:
        if flip_x_len is not None:
            o.data.transform(Matrix.Translation((flip_x_len, 0, 0)) @ Matrix.Diagonal((-1, 1, 1, 1)))
            o.data.flip_normals()
        o.data.transform(Matrix.Translation(d))
        o.data.update()


def jitter_stone(a, name, size, mat, loc, bevel=0.03):
    return bx(a, name, size, mat, loc=loc, bevel=bevel)


# ====================================================================== Willowmill
def build_willowmill(replace=False):
    b = Build("env-greenvale-willowmill", "Greenvale Willowmill", max_tris=9000, xy_tol=100.0,
              props={"eldoria_poi": "Willowmill",
                     "eldoria_origin_note": "ROOT = forward-most lower corner of the module grid footprint (not bbox centre); "
                                            "eldoria_xy_tol waives the centre rule for this modular landmark"})
    a = b.a
    st, dk, oak, tim, pl, rf, water = G("stone"), G("stone_dark"), G("oak"), G("oak_dark"), G("plaster"), G("roof_red"), G("water")
    blue = X("shutter blue", "#2C4F8C")
    BASE, EAVE, RH = 2.4, 5.2, 3.6
    W, D = W3, D2
    JET = 0.2

    # ------------------------------------------------------------ millhouse module (3 x 2 cells)
    mk = b.new_parts()
    bx(a, "plinth ledge", (W + 0.2, D + 0.2, 0.35), S("plinth"), loc=(W / 2, D / 2, 0.175), bevel=0.04)
    bx(a, "stone storey", (W, D, BASE - 0.35), S("rubble small"), loc=(W / 2, D / 2, 0.35 + (BASE - 0.35) / 2), bevel=0.05)
    for z in (1.1, 1.75):
        bx(a, f"course {z}", (W + 0.06, D + 0.06, 0.07), dk, loc=(W / 2, D / 2, z))
    rq = a.rng
    for sx in (0, W):
        for sy in (0, D):
            ix, iy = (1 if sx == 0 else -1), (1 if sy == 0 else -1)
            for i in range(4):
                z = 0.65 + i * 0.45
                big = i % 2 == 0
                dx, dy = (0.55, 0.34) if big else (0.34, 0.55)
                bx(a, f"quoin f {sx}{sy}{i}", (dx, 0.1, 0.34), S("dressed"), loc=(sx + ix * dx / 2, sy - iy * 0.03, z))
                bx(a, f"quoin s {sx}{sy}{i}", (0.1, dy, 0.34), S("dressed"), loc=(sx - ix * 0.03, sy + iy * dy / 2, z))
    for k in range(16):
        face = k % 4
        zz = rq.uniform(0.7, 2.0)
        u = rq.uniform(1.0, (W if face < 2 else D) - 1.0)
        sz = (rq.uniform(0.45, 0.8), 0.07, rq.uniform(0.22, 0.36))
        if face == 0:
            bx(a, f"stone mottle {k}", sz, dk, loc=(u, -0.02, zz))
        elif face == 1:
            bx(a, f"stone mottle {k}", sz, dk, loc=(u, D + 0.02, zz))
        elif face == 2:
            bx(a, f"stone mottle {k}", (sz[1], sz[0], sz[2]), dk, loc=(-0.02, u, zz))
        else:
            bx(a, f"stone mottle {k}", (sz[1], sz[0], sz[2]), dk, loc=(W + 0.02, u, zz))
    # jettied timber-frame upper storey
    UH = EAVE - BASE
    bx(a, "upper storey", (W, D + 2 * JET, UH), pl, loc=(W / 2, D / 2, BASE + UH / 2))
    bx(a, "bressummer front", (W + 0.1, 0.3, 0.26), tim, loc=(W / 2, -JET + 0.05, BASE + 0.13))
    bx(a, "bressummer rear", (W + 0.1, 0.3, 0.26), tim, loc=(W / 2, D + JET - 0.05, BASE + 0.13))
    for yface, s in ((-JET, -1), (D + JET, 1)):
        yo = yface + s * 0.06
        for z in (BASE + 0.45, EAVE - 0.28):
            bx(a, f"rail {s}{z}", (W + 0.3, 0.16, 0.22), tim, loc=(W / 2, yo, z))
        zc = (BASE + 0.26 + EAVE - 0.28) / 2
        hh = EAVE - 0.28 - (BASE + 0.26)
        for i in range(7):
            x = i * (W / 6)
            wcorner = 0.3 if i in (0, 6) else 0.2
            bx(a, f"stud {s}{i}", (wcorner, 0.18, hh), tim, loc=(x, yo, zc))
        for x0, sgn in ((0, 1), (W, -1)):
            C.beam(a, f"brace {s}{x0}", (x0 + sgn * 0.2, yo, BASE + 0.5), (x0 + sgn * 1.45, yo, BASE + 1.85), 0.14, 0.14, tim, bevel=0)
            C.beam(a, f"brace hi {s}{x0}", (x0 + sgn * 0.2, yo, EAVE - 0.35), (x0 + sgn * 1.2, yo, EAVE - 1.5), 0.14, 0.14, tim, bevel=0)
    # end walls (gables): posts, king post, tie beam
    for xe, s in ((0, -1), (W, 1)):
        xo = xe + s * 0.06
        for y in (-JET, D / 2, D + JET):
            bx(a, f"gable post {s}{y}", (0.18, 0.22 if y == D / 2 else 0.3, UH - 0.3), tim, loc=(xo, y, BASE + 0.15 + (UH - 0.3) / 2))
        bx(a, f"tie beam {s}", (0.16, D + 2 * JET + 0.1, 0.22), tim, loc=(xo, D / 2, EAVE - 0.1))
    # roof
    C.slab(a, "gable fill", [(-(D / 2 + JET), 0), (D / 2 + JET, 0), (0, RH - 0.14)], W, pl, loc=(W / 2, D / 2, EAVE), axis="X")
    C.roof(a, "roof", W, D + 2 * JET, RH, rf, loc=(W / 2, D / 2, EAVE), overhang=0.55, gable_overhang=0.5, courses=6, thickness=0.18)
    bx(a, "ridge", (W + 1.2, 0.3, 0.3), tim, loc=(W / 2, D / 2, EAVE + RH - 0.02), rot=(45, 0, 0))
    for xe, s in ((0, -1), (W, 1)):
        for sy in (-1, 1):
            C.beam(a, f"barge {s}{sy}", (xe + s * 0.55, sy * (D / 2 + JET + 0.55) + D / 2, EAVE - 0.25),
                   (xe + s * 0.55, D / 2, EAVE + RH + 0.05), 0.12, 0.2, tim, bevel=0)
        bx(a, f"king post out {s}", (0.14, 0.18, RH - 0.5), tim, loc=(xe + s * 0.08, D / 2, EAVE + (RH - 0.5) / 2))
    # chimney
    bx(a, "chimney", (0.95, 0.95, 3.1), S("brick"), loc=(3.4, D / 2 + 1.9, EAVE + 1.35), bevel=0.04)
    bx(a, "chimney cap", (1.2, 1.2, 0.2), S("dressed"), loc=(3.4, D / 2 + 1.9, EAVE + 2.95), bevel=0.03)
    # front door and steps (stone storey)
    dxc = 3.36
    bx(a, "step low", (2.5, 0.6, 0.3), S("plinth"), loc=(dxc, -0.8, 0.15), bevel=0.03)
    bx(a, "step high", (2.3, 0.5, 0.6), S("ashlar large"), loc=(dxc, -0.3, 0.3), bevel=0.03)
    for sx in (-1, 1):
        bx(a, f"door jamb {sx}", (0.22, 0.24, 2.3), dk, loc=(dxc + sx * 0.9, -0.08, 0.6 + 1.15))
    bx(a, "door lintel", (2.0, 0.26, 0.3), dk, loc=(dxc, -0.08, 0.6 + 2.45))
    for sx in (-1, 1):
        bx(a, f"door leaf {sx}", (0.78, 0.1, 2.2), tim, loc=(dxc + sx * 0.4, -0.02, 0.6 + 1.1))
        for k in range(2):
            bx(a, f"door strap {sx}{k}", (0.78, 0.04, 0.1), tim, loc=(dxc + sx * 0.4, -0.08, 0.6 + 0.5 + k * 1.3))
    # windows: ground (small, stone) and upper (timber-framed, blue shutters), front and rear
    for yface, s in ((0, -1), (D, 1)):
        for x in (7.4, 10.6):
            bx(a, f"gw dark {s}{x}", (0.8, 0.14, 0.95), dk, loc=(x, yface + s * 0.01, 1.55))
            bx(a, f"gw lintel {s}{x}", (1.1, 0.2, 0.2), tim, loc=(x, yface + s * 0.04, 2.15))
            bx(a, f"gw sill {s}{x}", (1.1, 0.26, 0.12), tim, loc=(x, yface + s * 0.08, 1.02))
            bx(a, f"gw bar {s}{x}", (0.06, 0.06, 0.95), tim, loc=(x, yface + s * 0.1, 1.55))
        for x in (3.36, 7.84, 12.32):
            yw = (-JET if s == -1 else D + JET)
            zc = BASE + 1.45
            bx(a, f"uw dark {s}{x}", (1.0, 0.16, 1.0), dk, loc=(x, yw + s * 0.02, zc))
            for sx in (-1, 1):
                bx(a, f"uw shutter {s}{x}{sx}", (0.42, 0.07, 1.0), blue, loc=(x + sx * 0.72, yw + s * 0.07, zc))
            bx(a, f"uw bar v {s}{x}", (0.07, 0.07, 1.0), tim, loc=(x, yw + s * 0.1, zc))
            bx(a, f"uw bar h {s}{x}", (1.0, 0.07, 0.07), tim, loc=(x, yw + s * 0.1, zc))
            bx(a, f"uw sill {s}{x}", (1.3, 0.3, 0.1), tim, loc=(x, yw + s * 0.1, zc - 0.6))
    # rear door
    bx(a, "rear door", (1.1, 0.12, 2.0), tim, loc=(4.8, D + 0.02, 0.35 + 1.0))
    bx(a, "rear door frame", (1.4, 0.16, 0.2), dk, loc=(4.8, D + 0.03, 0.35 + 2.1))
    # dormer with sack hoist (front roof)
    dx, dy = 9.3, 1.6
    bx(a, "dormer body", (1.8, 1.5, 1.9), pl, loc=(dx, dy, 6.75))
    C.slab(a, "dormer gable", [(-0.9, 0), (0.9, 0), (0, 0.85)], 1.5, pl, loc=(dx, dy, 7.7), axis="Y")
    C.roof(a, "dormer roof", 1.5, 1.8, 0.85, rf, loc=(dx, dy, 7.7), rot=(0, 0, 90), overhang=0.25, gable_overhang=0.22, thickness=0.12)
    bx(a, "hoist door", (0.9, 0.08, 1.2), tim, loc=(dx, dy - 0.77, 6.75))
    C.beam(a, "hoist beam", (dx, dy - 0.7, 7.85), (dx, dy - 1.5, 7.85), 0.14, 0.18, tim, bevel=0)
    b.module("millhouse", b.parts_since(mk), (0, 0, 0), (3, 2, 2), "structure",
             "stone ground storey, jettied timber-frame upper storey, red-tile gable roof, hoist dormer, chimney")

    # ------------------------------------------------------------ water wheel module (static)
    mk = b.new_parts()
    cx, cy, cz, R = W + 0.95, 6.72, 2.6, 2.1
    hw = 0.62
    N = 16
    angs = [2 * math.pi * i / N for i in range(N)]
    for sx in (-1, 1):
        C.tube(a, f"wheel rim {sx}", [(cx + sx * hw, cy + 1.95 * math.cos(t), cz + 1.95 * math.sin(t)) for t in angs], 0, tim,
               closed=True, section=(0.14, 0.34))
        for j in range(8):
            t = 2 * math.pi * j / 8 + 0.2
            C.beam(a, f"spoke {sx}{j}", (cx + sx * hw, cy + 0.3 * math.cos(t), cz + 0.3 * math.sin(t)),
                   (cx + sx * hw, cy + 1.9 * math.cos(t), cz + 1.9 * math.sin(t)), 0.11, 0.11, oak, bevel=0)
    for i, t in enumerate(angs):
        th = t + math.pi / N
        # shroud plank between the rims and the bucket board standing on it
        bx(a, f"shroud {i}", (2 * hw, 0.62, 0.07), oak, loc=(cx, cy + 2.0 * math.cos(th), cz + 2.0 * math.sin(th)),
           rot=(math.degrees(th) - 90 + 90 * 0, 0, 0))
        bx(a, f"bucket {i}", (2 * hw - 0.1, 0.07, 0.5), tim, loc=(cx, cy + 1.85 * math.cos(t), cz + 1.85 * math.sin(t)),
           rot=(math.degrees(t) - 90 + 28, 0, 0))
    C.cylinder(a, "hub", 0.36, 1.5, tim, loc=(cx, cy, cz), rot=(0, 90, 0), sides=10, bevel=0.02)
    C.cylinder(a, "axle", 0.13, 2.4, oak, loc=(W + 0.18 + 0.35, cy, cz), rot=(0, 90, 0), sides=8)
    bx(a, "bearing block", (0.45, 1.3, 1.2), dk, loc=(W + 0.2, cy, cz), bevel=0.04)
    b.module("waterwheel", b.parts_since(mk), (W, MOD, 0), (1, 1, 1), "static-piece",
             "overshot wheel as a separate STATIC piece (no animation); axle axis along X")

    # ------------------------------------------------------------ headrace flume module (1 x 2)
    mk = b.new_parts()
    fx, y0, y1 = cx, 6.2, 13.44
    L = y1 - y0
    zb = 4.78
    bx(a, "flume bed", (0.95, L, 0.12), oak, loc=(fx, (y0 + y1) / 2, zb + 0.06))
    for sx in (-1, 1):
        bx(a, f"flume side {sx}", (0.1, L, 0.5), tim, loc=(fx + sx * 0.47, (y0 + y1) / 2, zb + 0.37))
    bx(a, "flume water", (0.82, L - 0.2, 0.1), water, loc=(fx, (y0 + y1) / 2 - 0.1, zb + 0.28))
    for yy in (7.0, 9.8, 12.5):
        for sx in (-1, 1):
            bx(a, f"trestle post {yy}{sx}", (0.24, 0.24, zb - 0.02), oak, loc=(fx + sx * 0.6, yy, (zb - 0.02) / 2))
        bx(a, f"trestle cap {yy}", (1.6, 0.26, 0.2), tim, loc=(fx, yy, zb - 0.1))
        for sx in (-1, 1):
            C.beam(a, f"trestle brace {yy}{sx}", (fx + sx * 0.62, yy, 0.4), (fx + sx * 0.2, yy, zb - 0.25), 0.14, 0.14, tim, bevel=0)
        C.beam(a, f"trestle x {yy}", (fx - 0.6, yy, 0.5), (fx + 0.6, yy, 2.4), 0.12, 0.12, tim, bevel=0)
    bx(a, "sluice pier", (1.9, 0.9, zb + 0.9), S("ashlar large"), loc=(fx, y1 - 0.45, (zb + 0.9) / 2), bevel=0.05)
    bx(a, "sluice cap", (2.1, 1.05, 0.2), dk, loc=(fx, y1 - 0.45, zb + 1.0), bevel=0.03)
    bx(a, "sluice gate", (0.8, 0.12, 0.9), oak, loc=(fx, y1 - 0.96, zb + 0.5))
    b.module("headrace-flume", b.parts_since(mk), (W, MOD, 0), (1, 2, 2), "static-piece",
             "raised wooden launder on three trestles, ends over the wheel top; stone sluice pier at the rear")

    # ------------------------------------------------------------ tail race module (1 x 2)
    mk = b.new_parts()
    wx0, wx1 = W + 0.1, W + 1.86
    bx(a, "race floor", (wx1 + 0.6 - wx0, D, 0.2), dk, loc=((wx0 + wx1 + 0.6) / 2, D / 2, 0.1), bevel=0.02)
    bx(a, "race water", (wx1 - wx0 - 0.0, D, 0.25), water, loc=((wx0 + wx1) / 2, D / 2, 0.325))
    bx(a, "race kerb", (0.6, D, 0.95), S("mossy stone"), loc=(wx1 + 0.3, D / 2, 0.475), bevel=0.04)
    bx(a, "race kerb cap", (0.8, D, 0.14), dk, loc=(wx1 + 0.3, D / 2, 1.02), bevel=0.03)
    for yy in (0.4, 2.6, 5.8, 8.5):
        bx(a, f"race kerb stone {yy}", (0.15, 0.7, 0.35), dk, loc=(wx1 + 0.63, yy, 0.6), bevel=0.02)
    moss = G("moss")
    for k, (x, y, z, r) in enumerate(((wx1 + 0.3, 1.2, 0.95, 0.4), (wx1 + 0.3, 5.0, 0.95, 0.36), (wx0 + 0.4, 0.5, 0.35, 0.34), (wx1 + 0.4, 8.3, 0.9, 0.34))):
        C.foliage(a, f"moss {k}", r, moss, loc=(x, y, z), seed=610 + k, lobes=2, detail=0, squash=0.5, jag=0.15)
    b.module("tail-race", b.parts_since(mk), (W, 0, 0), (1, 2, 1), "static-piece",
             "stone-lined channel under the wheel with a water-coloured surface slab")

    # ------------------------------------------------------------ collision proxies
    b.col_box("millhouse walls", (W + 0.2, D + 0.4, EAVE), (W / 2, D / 2, EAVE / 2), "millhouse")
    b.col_hull("millhouse roof", [(x, y, z) for x in (-0.5, W + 0.5) for (y, z) in
                                  ((-0.8, EAVE - 0.3), (D + 0.8, EAVE - 0.3), (D / 2, EAVE + RH))], "millhouse")
    b.col_hull("waterwheel", [(cx + sx * hw, cy + 2.1 * math.cos(t), cz + 2.1 * math.sin(t)) for sx in (-1, 1) for t in angs], "waterwheel")
    b.col_box("flume trough", (1.1, L, 0.75), (fx, (y0 + y1) / 2, zb + 0.3), "headrace-flume")
    b.col_box("flume sluice", (1.9, 0.9, zb + 1.0), (fx, y1 - 0.45, (zb + 1.0) / 2), "headrace-flume")
    for yy in (7.0, 9.8, 12.5):
        b.col_box(f"flume trestle {yy}", (1.5, 0.3, zb), (fx, yy, zb / 2), "headrace-flume")
    b.col_box("race kerb", (0.8, D, 1.1), (wx1 + 0.3, D / 2, 0.55), "tail-race")
    mill_yard(b, W + MOD, 0)
    return b, {"description": "Willowmill: timber-frame water mill (millhouse, static overshot wheel, headrace flume, tail race) on the 16-stud grid.",
               "max_triangles": 9000, "generator": "tools/gen/greenvale_hero.py (greenvale_landmarks.build_willowmill)",
               "pivot": "ROOT = forward-most lower corner of the grid footprint; each MOD object pivots on its grid-cell minimum corner",
               "notes": "Water wheel is a separate static piece; no animation, particles or sounds."}


def mill_yard(b, x0, y0):
    a = b.a
    tim, oak, dk, st = G("oak_dark"), G("oak"), G("stone_dark"), G("stone")
    sack = G("thatch")
    import random
    r = random.Random(63)
    mk = b.new_parts()
    for i, (x, y) in enumerate(((1.0, 1.0), (1.55, 1.2), (1.2, 1.7), (1.35, 1.35))):
        C.rock(a, f"sack {i}", (0.55, 0.4, 0.7), sack, loc=(x, y, 0.3 + (0.45 if i == 3 else 0.0)), rot=(0, 0, r.uniform(0, 90)), seed=1100 + i, detail=1, jag=0.1, flat_bottom=True)
    for i, (x, y) in enumerate(((3.2, 0.9), (3.9, 1.5), (3.1, 2.0))):
        C.cylinder(a, f"barrel {i}", 0.38, 0.9, oak, loc=(x, y, 0.45), sides=10, radius_top=0.33, bevel=0.01)
        for z in (0.2, 0.7):
            C.cylinder(a, f"hoop {i}{z}", 0.395 if z < 0.5 else 0.37, 0.06, dk, loc=(x, y, z), sides=10, bevel=0)
    bx(a, "crate", (0.9, 0.9, 0.7), tim, loc=(2.2, 3.4, 0.35), bevel=0.02)
    bx(a, "crate lid", (0.96, 0.96, 0.08), oak, loc=(2.2, 3.4, 0.74), bevel=0.01)
    C.cylinder(a, "millstone round", 0.75, 0.28, dk, loc=(3.5, 3.4, 0.14), sides=14, bevel=0.03)
    bx(a, "plank walkway", (MOD, 0.9, 0.12), oak, loc=(MOD / 2, MOD - 0.45, 0.06), bevel=0.01)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module("mill-yard", parts, (x0, y0, 0), (1, 1, 1), "scatter-piece", "sacks, barrels, crate, millstone and a plank walkway for the area beside the tail race")
    b.col_box("yard clutter", (MOD - 0.5, MOD - 1.2, 0.8), (x0 + MOD / 2, y0 + 2.1, 0.4), "mill-yard")


# ====================================================================== Kingsbridge
def deck_top(a, x0, length, zd=4.48, sloped=None, mats=None):
    """Roadway, kerbs, parapets and caps for a flat deck segment [x0, x0+length]."""
    st, dk = G("stone"), G("stone_dark")
    road = X("road", "#B89A62", 0.9)
    bx(a, "roadway", (length, 3.38, 0.08), road, loc=(x0 + length / 2, MOD / 2, zd + 0.04))
    for y in (0.62, MOD - 0.62):
        bx(a, f"kerb {y}", (length, 0.16, 0.12), dk, loc=(x0 + length / 2, y, zd + 0.06))
    for y in (0.275, MOD - 0.275):
        bx(a, f"parapet {y}", (length, 0.55, 0.9), S("ashlar large"), loc=(x0 + length / 2, y, zd + 0.45), bevel=0.04)
        bx(a, f"parapet cap {y}", (length, 0.72, 0.14), S("dressed"), loc=(x0 + length / 2, 0.36 if y < 1 else MOD - 0.36, zd + 0.97), bevel=0.03)
    # coping joints
    n = max(1, int(round(length / 1.12)))
    for i in range(1, n):
        for y in (0.275, MOD - 0.275):
            bx(a, f"joint {i}{y}", (0.05, 0.74, 0.16), dk, loc=(x0 + i * length / n, 0.36 if y < 1 else MOD - 0.36, zd + 0.97))


def seg_pts(chord, springing, rise, n, extra=0.0):
    """Points along a segmental arch from x=chord (right) to x=0 (left), interior only unless n includes ends."""
    R = (chord ** 2 / 4 + rise ** 2) / (2 * rise)
    zc = springing + rise - R
    pts = []
    for i in range(n + 1):
        x = chord - chord * i / n
        pts.append((x, zc + math.sqrt((R + extra) ** 2 - (x - chord / 2) ** 2)))
    return pts, R, zc


def arch_span(b, x0, chord=2 * MOD, label="span-arch"):
    a = b.a
    st, dk, pl, moss = G("stone"), G("stone_dark"), G("plaster"), G("moss")
    SPR, RISE, ZD = 0.6, 3.0, 4.48
    mk = b.new_parts()
    intr, R, zc = seg_pts(chord, SPR, RISE, 16)
    outline = [(0, ZD), (chord, ZD), (chord, SPR)] + intr[1:-1] + [(0, SPR)]
    C.slab(a, "barrel", outline, MOD - 0.28, S("ashlar large"), loc=(0, MOD / 2, 0), axis="Y", bevel=0.03)
    extr, _, _ = seg_pts(chord, SPR, RISE, 16, extra=0.5)
    ring = [(0, SPR)] + [(x, z) for x, z in reversed(extr)] + [(chord, SPR)] + intr[1:-1]
    for y in (0.15, MOD - 0.15):
        C.slab(a, f"voussoir ring {y:.2f}", ring, 0.3, S("dressed"), loc=(0, y, 0), axis="Y", bevel=0.02)
    for y in (0.17, MOD - 0.17):
        bx(a, f"keystone {y:.2f}", (0.5, 0.34, 0.8), pl, loc=(chord / 2, y, SPR + RISE + 0.28), bevel=0.03)
        bx(a, f"string course {y:.2f}", (chord, 0.2, 0.22), dk, loc=(chord / 2, 0.1 if y < 1 else MOD - 0.1, ZD - 0.14))
    deck_top(a, 0, chord)
    for k, (x, y, z, r) in enumerate(((0.9, 0.05, 1.5, 0.42), (chord - 1.0, 0.05, 1.3, 0.36), (chord - 1.2, MOD - 0.05, 1.7, 0.4),
                                        (1.3, MOD - 0.05, 1.2, 0.34))):
        C.foliage(a, f"moss {k}", r, moss, loc=(x, y, z), seed=700 + k, lobes=2, detail=0, squash=0.55, jag=0.14)
    parts = b.parts_since(mk)
    shift(parts, (x0, 0, 0))
    b.module(label, parts, (x0, 0, 0), (chord / MOD, 1, 2), "structure",
             "segmental stone arch, 2 modules clear span (springing 0.6 m, rise 3.0 m), deck at 4.48 m")
    zr = ZD + 0.08   # road surface: the walkable top; the arch opening below stays open
    b.col_hull(f"{label} deck", [(x0 + x, y, z) for x in (0, chord) for y in (0, MOD) for z in (3.7, zr)], label)
    for k, y in enumerate((0.275, MOD - 0.275)):
        b.col_box(f"{label} parapet {k}", (chord, 0.55, 1.0), (x0 + chord / 2, y, ZD + 0.5), label)


def pier(b, x0):
    a = b.a
    ZD_ROAD = 4.48 + 0.08
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    mk = b.new_parts()
    bx(a, "pier body", (MOD, MOD, 3.6), S("plinth"), loc=(MOD / 2, MOD / 2, 1.8), bevel=0.05)
    for s, y in ((-1, 0.0), (1, MOD)):
        C.slab(a, f"cutwater {s}", [(0.15, y), (MOD - 0.15, y), (MOD / 2, y + s * 1.15)], 3.1, S("plinth"), loc=(0, 0, 1.55), axis="Z", bevel=0.03)
        C.slab(a, f"cutwater cap {s}", [(0.35, y), (MOD - 0.35, y), (MOD / 2, y + s * 0.95)], 0.2, dk, loc=(0, 0, 3.2), axis="Z", bevel=0.02)
    bx(a, "pier ledge", (MOD + 0.1, MOD + 0.1, 0.2), dk, loc=(MOD / 2, MOD / 2, 3.65), bevel=0.03)
    bx(a, "pier deck block", (MOD, MOD, 0.73), S("ashlar large"), loc=(MOD / 2, MOD / 2, 4.115), bevel=0.04)
    for z in (0.7, 1.7, 2.6):
        bx(a, f"pier course {z}", (MOD + 0.05, MOD + 0.05, 0.08), dk, loc=(MOD / 2, MOD / 2, z))
    deck_top(a, 0, MOD)
    for y in (0.4, MOD - 0.4):
        bx(a, f"pilaster {y:.2f}", (0.78, 0.78, 1.35), S("limestone"), loc=(MOD / 2, y, 4.48 + 0.67 + 0.45), bevel=0.04)
        C.cylinder(a, f"pilaster cap {y:.2f}", 0.62, 0.45, dk, loc=(MOD / 2, y, 4.48 + 0.67 + 0.45 + 0.9), rot=(0, 0, 45), sides=4, radius_top=0.0, bevel=0)
    C.foliage(a, "moss pier", 0.5, moss, loc=(1.0, 0.1, 0.8), seed=741, lobes=2, detail=0, squash=0.5, jag=0.14)
    parts = b.parts_since(mk)
    shift(parts, (x0, 0, 0))
    b.module("pier", parts, (x0, 0, 0), (1, 1, 2), "structure",
             "river pier with two cutwaters (extends 1.15 m past the deck in Y), pilasters on the parapet")
    b.col_box("pier body", (MOD, MOD, ZD_ROAD), (x0 + MOD / 2, MOD / 2, ZD_ROAD / 2), "pier")
    for k, y in enumerate((0.275, MOD - 0.275)):
        b.col_box(f"pier parapet {k}", (MOD, 0.55, 1.0), (x0 + MOD / 2, y, 4.48 + 0.5), "pier")
    b.col_hull("pier cutwater -", [(x0 + p[0], p[1], z) for p in ((0.15, 0), (MOD - 0.15, 0), (MOD / 2, -1.15)) for z in (0.0, 3.1)], "pier")
    b.col_hull("pier cutwater +", [(x0 + p[0], p[1], z) for p in ((0.15, MOD), (MOD - 0.15, MOD), (MOD / 2, MOD + 1.15)) for z in (0.0, 3.1)], "pier")


def ramp(b, x0, flip, label):
    a = b.a
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    L = 3 * MOD
    Z0, ZD = 0.3, 4.48
    slope = (ZD - Z0) / L
    ang = math.degrees(math.atan(slope))
    zs = lambda x: Z0 + slope * x
    road = X("road", "#B89A62", 0.9)
    mk = b.new_parts()
    C.slab(a, "embankment", [(0, 0), (L, 0), (L, ZD), (0, Z0)], MOD - 0.2, S("rubble small"), loc=(0, MOD / 2, 0), axis="Y", bevel=0.03)
    for k, off in enumerate((0.55, 1.45, 2.35)):
        for y in (0.03, MOD - 0.03):
            xs = max(0.5, (off + 0.15 - Z0) / slope)
            C.slab(a, f"course {k}{y:.2f}", [(xs, zs(xs) - off - 0.1), (L, zs(L) - off - 0.1), (L, zs(L) - off + 0.1), (xs, zs(xs) - off + 0.1)],
                   0.08, dk, loc=(0, y, 0), axis="Y")
    length = math.hypot(L, ZD - Z0)
    bx(a, "roadway", (length, 3.38, 0.08), road, loc=(L / 2, MOD / 2, (Z0 + ZD) / 2 + 0.04), rot=(0, -ang, 0))
    for y in (0.62, MOD - 0.62):
        bx(a, f"kerb {y:.2f}", (length, 0.16, 0.12), dk, loc=(L / 2, y, (Z0 + ZD) / 2 + 0.06), rot=(0, -ang, 0))
    for y, yc in ((0.275, 0.36), (MOD - 0.275, MOD - 0.36)):
        C.slab(a, f"parapet {y:.2f}", [(0, zs(0)), (L, zs(L)), (L, zs(L) + 0.9), (0, zs(0) + 0.9)], 0.55, S("ashlar large"), loc=(0, y, 0), axis="Y", bevel=0.03)
        C.slab(a, f"cap {y:.2f}", [(0, zs(0) + 0.9), (L, zs(L) + 0.9), (L, zs(L) + 1.04), (0, zs(0) + 1.04)], 0.72, S("dressed"), loc=(0, yc, 0), axis="Y", bevel=0.02)
        bx(a, f"end post {y:.2f}", (0.7, 0.7, 1.3), S("limestone"), loc=(0.35, yc, zs(0.35) + 0.5), bevel=0.04)
        C.cylinder(a, f"end post cap {y:.2f}", 0.55, 0.4, dk, loc=(0.35, yc, zs(0.35) + 1.35), rot=(0, 0, 45), sides=4, radius_top=0.0)
    for k, (x, y, z, r) in enumerate(((1.0, 0.05, 0.4, 0.45), (3.4, MOD - 0.05, 0.9, 0.4), (6.0, 0.05, 1.2, 0.38))):
        C.foliage(a, f"moss {k}", r, moss, loc=(x, y, z), seed=760 + k, lobes=2, detail=0, squash=0.55, jag=0.14)
    parts = b.parts_since(mk)
    if flip:
        shift(parts, (x0, 0, 0), flip_x_len=L)
    else:
        shift(parts, (x0, 0, 0))
    b.module(label, parts, (x0, 0, 0), (3, 1, 2), "structure",
             "approach ramp: stone embankment rising 4.18 m over 3 modules (about 17 degrees) to deck height"
             + (" (mirrored: high end at -X)" if flip else " (high end at +X)"))
    pts = [(0, 0), (L, 0), (L, ZD + 0.97), (0, Z0 + 0.97)]
    pts = [(L - x if flip else x, z) for x, z in pts]
    pts = [(L - x if flip else x, z) for x, z in [(0, 0), (L, 0), (L, ZD + 0.08), (0, Z0 + 0.08)]]
    b.col_hull(f"{label} body", [(x0 + x, y, z) for x, z in pts for y in (0, MOD)], label)
    for k, (ya, yb) in enumerate(((0, 0.55), (MOD - 0.55, MOD))):
        pp = [(L - x if flip else x, z) for x, z in [(0, zs(0)), (L, zs(L)), (L, zs(L) + 1.0), (0, zs(0) + 1.0)]]
        b.col_hull(f"{label} parapet {k}", [(x0 + x, y, z) for x, z in pp for y in (ya, yb)], label)


def filler_deck(b, x0, y0):
    a = b.a
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    mk = b.new_parts()
    bx(a, "slab deck", (MOD, MOD, 0.95), st, loc=(MOD / 2, MOD / 2, 4.48 - 0.475), bevel=0.04)
    for y in (0.5, MOD - 0.5):
        bx(a, f"soffit beam {y:.2f}", (MOD, 0.5, 0.45), dk, loc=(MOD / 2, y, 3.55 - 0.0), bevel=0.03)
    for x in (0.35, MOD - 0.35):
        bx(a, f"end corbel {x:.2f}", (0.7, MOD, 0.5), dk, loc=(x, MOD / 2, 3.3), bevel=0.03)
    deck_top(a, 0, MOD)
    C.foliage(a, "moss", 0.4, moss, loc=(2.0, 0.05, 3.4), seed=790, lobes=2, detail=0, squash=0.5, jag=0.14)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module("filler-deck", parts, (x0, y0, 0), (1, 1, 2), "variant-piece",
             "1-module flat slab deck for gaps that do not fit an arch; needs bearing on both neighbours (not part of the demo assembly)")
    b.col_hull("filler deck", [(x0 + x, y0 + y, z) for x in (0, MOD) for y in (0, MOD) for z in (3.1, 4.56)], "filler-deck")
    for k, y in enumerate((0.275, MOD - 0.275)):
        b.col_box(f"filler parapet {k}", (MOD, 0.55, 1.0), (x0 + MOD / 2, y0 + y, 4.98), "filler-deck")


def pier_footing(b, x0, y0):
    a = b.a
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    mk = b.new_parts()
    bx(a, "footing", (MOD + 0.6, MOD + 0.6, 1.8), dk, loc=(MOD / 2, MOD / 2, -0.3), bevel=0.05)
    bx(a, "footing course", (MOD + 0.2, MOD + 0.2, 0.3), st, loc=(MOD / 2, MOD / 2, 0.75), bevel=0.03)
    import random
    r = random.Random(77)
    for i in range(8):
        ang = 2 * math.pi * i / 8
        C.rock(a, f"riprap {i}", (0.8, 0.7, 0.5), st if i % 2 else dk, loc=(MOD / 2 + 3.1 * math.cos(ang), MOD / 2 + 3.1 * math.sin(ang) * 1.0, 0.0),
               rot=(0, 0, r.uniform(0, 360)), seed=950 + i, detail=0, jag=0.2)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module("pier-footing", parts, (x0, y0, 0), (1, 1, 1), "variant-piece",
             "buried footing and riprap to seat a pier on uneven river beds; sinks 1.2 m below z = 0 (ground embed)")
    b.col_box("footing", (MOD + 0.6, MOD + 0.6, 1.5), (x0 + MOD / 2, y0 + MOD / 2, 0.0), "pier-footing")


def build_kingsbridge():
    b = Build("env-greenvale-kingsbridge", "Greenvale Kingsbridge", max_tris=12000, xy_tol=100.0,
              props={"eldoria_poi": "Kingsbridge", "eldoria_ground_embed": 1.3,
                     "eldoria_origin_note": "ROOT = forward-most lower corner of the grid footprint (min X, min Y of the deck cell)"})
    L = 3 * MOD
    ramp(b, 0, False, "ramp-west")
    arch_span(b, L, label="span-arch-1")
    pier(b, L + 2 * MOD)
    arch_span(b, L + 3 * MOD, label="span-arch-2")
    ramp(b, L + 5 * MOD, True, "ramp-east")
    # variant row (not part of the demo assembly): short-gap filler deck and a buried pier footing
    filler_deck(b, 0, 2 * MOD)
    pier_footing(b, 2 * MOD, 2 * MOD)
    # cutwaters leave the deck footprint by 1.15 m in Y; ROOT stays on the deck-cell corner
    b.a.root["eldoria_y_overhang_note"] = "pier cutwaters extend 1.15 m beyond the deck cell on both Y sides"
    return b, {"description": "Kingsbridge: modular stone arch bridge (approach ramps, 2-module segmental arch spans, river pier) assembled as ramp+arch+pier+arch+ramp (11 modules long), plus a variant row with a filler deck and a pier footing.",
               "max_triangles": 12000, "generator": "tools/gen/greenvale_hero.py (greenvale_landmarks.build_kingsbridge)",
               "pivot": "ROOT = deck-cell corner; each MOD object pivots on its grid-cell minimum corner; travel axis +X, width 1 module in Y",
               "notes": "Span grammar: a arches need a-1 piers, so a gap is 2a + (a-1) modules wide; ramps add 3 modules at each end. "
                        "Pier foundations stand on z=0; adapt depth to the terrain by embedding (no per-gap foundation mesh yet)."}


# ====================================================================== Sunken Abbey
def abbey_bay(b, x0, y0, kind, label):
    import random
    a = b.a
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    leafl = G("leaf_light")
    P, SPR = 0.5, 4.2
    w = MOD - 2 * P
    TH = 1.0
    yc = MOD / 2

    def arc(cx, r, t0, t1, n):
        return [(cx + r * math.cos(math.radians(t0 + (t1 - t0) * i / n)), SPR + r * math.sin(math.radians(t0 + (t1 - t0) * i / n))) for i in range(n + 1)]

    mk = b.new_parts()
    cR, cL = MOD - P, P
    intr_left = arc(cR, w, 180, 120, 8)             # (0.5,4.2) -> apex
    intr_right = arc(cL, w, 60, 0, 8)               # apex -> (3.98,4.2)
    bx(a, "plinth", (MOD, TH + 0.5, 0.3), S("plinth"), loc=(MOD / 2, yc, 0.15), bevel=0.03)
    if kind == "intact":
        import random
        rr = random.Random(sum(map(ord, label)))
        base = [(0, 7.7, 6.4), (0.8, 8.7, 7.9), (1.6, 8.3, 7.9), (2.24, 9.0, 7.9), (3.0, 8.9, 7.9), (3.6, 8.0, 7.9), (MOD, 8.5, 6.4)]
        top = [(x, max(lo_, z + rr.uniform(-0.9, 0.5))) for x, z, lo_ in base]
        outline = top + [(MOD, 0), (MOD - P, 0)] + list(reversed(intr_right)) + list(reversed(intr_left))[1:] + [(P, 0), (0, 0)]
        C.slab(a, "arcade wall", outline, TH, S("ruin cracked"), loc=(0, yc, 0), axis="Y", bevel=0.03)
    else:
        # broken: ring on the left, right half missing, right pier a stub
        ex_left = arc(cR, w + 0.5, 180, 128, 6)
        in_left = arc(cR, w, 180, 128, 6)
        jag = ((ex_left[-1][0] + in_left[-1][0]) / 2 + 0.25, (ex_left[-1][1] + in_left[-1][1]) / 2 - 0.15)
        outline = [(0, 0), (0, SPR)] + ex_left[1:] + [jag] + list(reversed(in_left)) + [(P, 0)]
        C.slab(a, "arcade wall (broken)", outline, TH, S("mossy stone"), loc=(0, yc, 0), axis="Y", bevel=0.03)
        C.slab(a, "pier stub", [(MOD - P, 0), (MOD, 0), (MOD, 3.0), (MOD - 0.25, 3.6), (MOD - P, 2.7)], TH, S("mossy stone"), loc=(0, yc, 0), axis="Y", bevel=0.03)
        for k, (x, z, s) in enumerate(((2.9, 0.45, 0.6), (3.4, 0.35, 0.45))):
            C.rock(a, f"fallen block {k}", (s * 1.4, s, s * 0.8), S("rubble ruin"), loc=(x, yc + 0.9 + k * 0.5, z), seed=910 + k, detail=0, jag=0.1)
    # impost / base bands
    for z in (0.9, 2.1):
        for k, xb in enumerate((P / 2, MOD - P / 2)):
            bx(a, f"band {z}{k}", (P + 0.02, TH + 0.06, 0.08), S("dressed"), loc=(xb, yc, z))
    # overgrowth
    rs = random.Random(sum(map(ord, label)) + 5) if kind != "intact" else rr
    spots = [(0.3, yc - 0.55, 0.5, rs.uniform(0.4, 0.8)), (MOD - 0.3, yc + 0.55, 0.4, rs.uniform(0.35, 0.7)), (1.2, yc + 0.55, 0.35, rs.uniform(0.3, 0.6)),
             (rs.uniform(0.6, 3.8), yc - 0.55, rs.uniform(0.3, 1.4), rs.uniform(0.35, 0.65))]
    if kind == "intact":
        spots += [(2.2, yc - 0.5, 8.7, 0.45), (0.7, yc + 0.5, 8.0, 0.35), (3.1, yc + 0.45, 8.5, 0.4), (P + 0.05, yc - 0.52, 3.0, 0.3)]
    else:
        spots += [(1.4, yc - 0.5, 7.2, 0.4), (0.3, yc + 0.5, 4.3, 0.35)]
    for k, (x, y, z, r) in enumerate(spots):
        C.foliage(a, f"ivy {k}", r, leaf if k % 2 else leafl, loc=(x, y, z), seed=820 + k + (0 if kind == "intact" else 40),
                  lobes=2, detail=0, squash=0.7, jag=0.18)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module(label, parts, (x0, y0, 0), (1, 1, 3), "structure",
             "pointed-arch arcade bay, " + ("ragged but whole arch, tall wall remnant" if kind == "intact" else "arch broken on the right, pier stub, fallen blocks")
             + "; half-piers meet the next bay on the module boundary")
    if kind == "intact":
        P_ = 0.5
        b.col_box(f"{label} pier L", (P_, TH, 8.0), (x0 + P_ / 2, y0 + yc, 4.0), label)
        b.col_box(f"{label} pier R", (P_, TH, 8.0), (x0 + MOD - P_ / 2, y0 + yc, 4.0), label)
        b.col_box(f"{label} wall above arch", (MOD - 2 * P_, TH, 1.4), (x0 + MOD / 2, y0 + yc, 8.0), label)
    else:
        b.col_box(f"{label} left pier+ring", (1.6, TH, 7.0), (x0 + 0.8, y0 + yc, 3.5), label)
        b.col_box(f"{label} right stub", (0.5, TH, 3.0), (x0 + MOD - 0.25, y0 + yc, 1.5), label)


def abbey_gable(b, x0):
    a = b.a
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    leafl = G("leaf_light")
    Y = 3 * MOD
    TH = 1.0
    xw = MOD - TH / 2   # local; shift() adds x0
    mk = b.new_parts()
    left = [(0, 0), (0, 8.5), (1.2, 10.3), (2.1, 9.2), (3.0, 10.9), (3.9, 9.6), (4.72, 8.7), (4.72, 0)]
    right = [(8.72, 0), (8.72, 9.0), (9.6, 11.2), (10.5, 9.8), (11.5, 10.6), (12.4, 9.0), (Y, 7.4), (Y, 0)]
    C.slab(a, "wall left", left, TH, S("castle dark"), loc=(xw, 0, 0), axis="X", bevel=0.03)
    C.slab(a, "wall right", right, TH, S("castle dark"), loc=(xw, 0, 0), axis="X", bevel=0.03)
    bx(a, "window sill block", (TH, 4.0, 3.5), S("dressed"), loc=(xw, 6.72, 1.75), bevel=0.03)
    C.arch(a, "window arch", 2.6, 5.0, TH, 0.7, dk, loc=(xw, 6.72, 3.5), rot=(0, 0, 90), segments=10, bevel=0.03)
    C.slab(a, "wall above window", [(4.72, 9.0), (8.72, 9.0), (8.72, 10.0), (7.0, 11.6), (5.8, 10.4), (4.72, 9.6)], TH, S("castle dark"), loc=(xw, 0, 0), axis="X", bevel=0.03)
    bx(a, "mullion", (0.3, 0.22, 5.0), dk, loc=(xw, 6.72, 6.0), bevel=0.03)
    bx(a, "transom", (0.3, 2.6, 0.2), dk, loc=(xw, 6.72, 6.1), bevel=0.03)
    C.torus(a, "tracery ring", 0.55, 0.09, dk, loc=(xw, 6.72, 7.7), rot=(0, 90, 0), seg=14, rseg=5)
    for yb in (2.4, 11.0):
        prof = [(MOD, 0), (MOD - 1.9, 0), (MOD - 1.9, 2.4), (MOD - 1.5, 4.0), (MOD - 1.0, 5.6), (MOD, 6.3)]
        C.slab(a, f"buttress {yb}", prof, 0.9, S("ashlar large"), loc=(0, yb, 0), axis="Y", bevel=0.03)
        bx(a, f"buttress base {yb}", (2.3, 1.2, 0.35), S("plinth"), loc=(MOD - 1.15, yb, 0.175), bevel=0.03)
    bx(a, "door sill step", (1.2, 4.2, 0.2), dk, loc=(MOD - 1.0 - 0.1, 6.72, 0.1), bevel=0.02)
    for k, (y, z, r) in enumerate(((0.9, 0.5, 0.6), (12.8, 0.5, 0.55), (5.0, 9.3, 0.5), (8.5, 10.1, 0.5), (3.0, 10.5, 0.45), (10.8, 10.9, 0.5),
                                    (6.7, 3.6, 0.5), (2.4, 6.4, 0.4), (11.0, 6.6, 0.4))):
        C.foliage(a, f"ivy {k}", r, leaf if k % 2 else leafl, loc=(xw - 0.5, y, z), seed=860 + k, lobes=2, detail=0, squash=0.7, jag=0.18)
    parts = b.parts_since(mk)
    shift(parts, (x0 - 0.0, 0, 0))
    b.module("gable-end", parts, (x0, 0, 0), (1, 3, 3), "structure",
             "ruined west gable wall: 3 modules wide, round-headed window with mullion and tracery ring, two buttresses")
    b.col_box("gable left", (TH, 4.72, 8.5), (x0 + xw, 2.36, 4.25), "gable-end")
    b.col_box("gable right", (TH, Y - 8.72, 7.4), (x0 + xw, (8.72 + Y) / 2, 3.7), "gable-end")
    b.col_box("gable sill", (TH, 4.0, 3.5), (x0 + xw, 6.72, 1.75), "gable-end")
    b.col_box("gable window top", (TH, 4.0, 2.5), (x0 + xw, 6.72, 9.2 + 0.4), "gable-end")


def _beam(a, name, y0, z0, y1, z1, x, w, mat):
    """Timber from (y0, z0) to (y1, z1) in the plane x, cross section w x w."""
    dy, dz = y1 - y0, z1 - z0
    bx(a, name, (w, math.hypot(dy, dz), w), mat, loc=(x, (y0 + y1) / 2, (z0 + z1) / 2), rot=(math.degrees(math.atan2(dz, dy)), 0, 0))


def build_abbey_roof():
    """Roof remnant for the nave: two trusses, purlins and patches of slate. Base z=0 is at 6.4 m nave height; the plates sit on broken stone piers above the arcade walls."""
    b = Build("env-greenvale-abbey-roof", "Greenvale Abbey Roof Remnant", max_tris=1500, xy_tol=100.0,
              props={"eldoria_poi": "Sunken Abbey", "eldoria_origin_note": "ROOT = forward-most lower corner; z = 0 is the foot of the clerestory piers (6.4 m nave height)"})
    a = b.a
    oak, tim, moss, slate = G("oak"), G("oak_dark"), G("moss"), S("slate")
    W, RISE, mid = D2, 3.0, D2 / 2
    # The plates sit on the arcade wall centres (nave y = MOD/2 and 2.5 MOD). Intact wall tops vary between
    # 6.4 and 9.5 m, so the roof stands on broken clerestory piers from z = 0 (= 6.4 m in the nave); where the wall is higher they sit inside it.
    # Piers are 0.9 m deep, inside the 1.0 m wall (no coplanar faces).
    SEAT, Y0 = 3.2, MOD / 2
    mk = b.new_parts()
    for y in (0.0, W):
        bx(a, f"wall plate {y}", (MOD, 0.4, 0.25), tim, loc=(MOD / 2, y, 0.125))
        for e, x in enumerate((0.45, MOD - 0.45)):
            z = -(SEAT - 0.05)
            for c, (h, w, dx) in enumerate(((1.15, 0.85, 0.0), (0.95, 0.64, 0.07), (1.05, 0.76, -0.04))):
                wx = x + (dx if e == 0 else -dx)
                bx(a, f"pier {y} {e} {c}", (w, 0.9, h), S("ruin cracked") if c != 1 else S("mossy stone"),
                   loc=(wx, y, z + h / 2), bevel=0.03)
                z += h
    for i, x in enumerate((0.3, MOD - 0.3)):
        bx(a, f"tie beam {i}", (0.3, W, 0.3), tim, loc=(x, mid, 0.4))
        _beam(a, f"rafter south {i}", 0.0, 0.45, mid, RISE, x, 0.24, oak)
        if i == 0:
            _beam(a, f"rafter north {i}", mid, RISE, W, 0.45, x, 0.24, oak)
        else:   # broken rafter: only the upper half remains
            _beam(a, f"rafter north {i}", mid, RISE, mid + 1.9, RISE - 1.15, x, 0.24, oak)
        bx(a, f"king post {i}", (0.22, 0.22, RISE - 0.5), tim, loc=(x, mid, 0.5 + (RISE - 0.5) / 2))
    bx(a, "ridge", (MOD, 0.2, 0.2), tim, loc=(MOD / 2, mid, RISE))
    pitch = math.degrees(math.atan2(RISE - 0.45, mid))
    for j, f in enumerate((0.33, 0.66)):
        bx(a, f"purlin s{j}", (MOD, 0.16, 0.16), oak, loc=(MOD / 2, mid * f, 0.45 + (RISE - 0.45) * f + 0.16))
    bx(a, "purlin n", (MOD * 0.55, 0.16, 0.16), oak, loc=(MOD * 0.28, W - mid * 0.66, 0.45 + (RISE - 0.45) * 0.66 + 0.16))
    slope = math.hypot(mid, RISE - 0.45)
    # slate patches lie on the south slope; (x centre, fraction up the slope, width, length)
    for k, (x, f, wx, ln) in enumerate(((0.85, 0.2, 1.7, 1.9), (2.5, 0.2, 1.5, 1.5), (0.9, 0.55, 1.6, 1.4), (1.3, 0.83, 1.1, 1.1), (3.75, 0.14, 0.9, 1.0))):
        y, z = mid * f, 0.45 + (RISE - 0.45) * f + 0.3
        bx(a, f"slate patch {k}", (wx, min(ln, slope), 0.08), slate, loc=(x, y, z + 0.008 * k), rot=(pitch, 0, 0))
    C.rock(a, "moss on slate", (1.1, 0.8, 0.14), moss, loc=(1.0, mid * 0.33, 0.45 + (RISE - 0.45) * 0.33 + 0.38), seed=1301, detail=0, jag=0.2, flat_bottom=True)
    parts = b.parts_since(mk)
    shift(parts, (0, Y0, SEAT - 0.05))
    b.module("roof-remnant", parts, (0, 0, 0), (1, 3, 1), "structure", "two trusses with a broken rafter and slate patches; spans the nave, sits on the arcade wall tops")
    for i, x in enumerate((0.3, MOD - 0.3)):
        b.col_box(f"tie beam {i}", (0.3, W, 0.3), (x, Y0 + mid, SEAT - 0.05 + 0.4), "roof-remnant")
    for y in (Y0, Y0 + W):
        for x in (0.45, MOD - 0.45):
            b.col_box(f"pier {y} {x}", (0.85, 0.9, SEAT - 0.05), (x, y, (SEAT - 0.05) / 2), "roof-remnant")
    return b, {"description": "Greenvale Sunken Abbey roof remnant: oak trusses with a broken rafter, purlins and slate patches over one nave module, on broken stone clerestory piers.",
               "max_triangles": 1500, "generator": "tools/gen/greenvale_hero.py (greenvale_landmarks.build_abbey_roof)",
               "pivot": "ROOT = nave grid corner of the bay (x = bay start, y = 0), z = 0 at 6.4 m nave height",
               "notes": "Place at nave x = a bay with intact arcades on both sides (first bay: 16 studs), y = 0, z = 6.4 m / 22.9 studs; plates then sit on the wall centres at 9.6 m on broken stone piers that rise out of the walls. Broken bays need it left off. Seating untested in Studio."}


def build_abbey_crypt():
    """Walkable half-ruined crypt chamber on one module; built above ground, entrance faces -Y."""
    b = Build("env-greenvale-abbey-crypt", "Greenvale Abbey Crypt", max_tris=3000, xy_tol=100.0,
              props={"eldoria_poi": "Sunken Abbey", "eldoria_ground_embed": 0.0,
                     "eldoria_origin_note": "ROOT = forward-most lower corner; door in the -Y wall, floor top at 0.1 m"})
    a = b.a
    st, dk, moss = G("stone"), G("stone_dark"), G("moss")
    mass, trimst = S("ruin cracked"), S("dressed")
    T_, H, DW, DH = 0.45, 2.6, 1.4, 2.1
    mk = b.new_parts()
    cols = []

    def wall(name, size, loc, mat):
        bx(a, name, size, mat, loc=loc, bevel=0.02)
        cols.append((name, size, loc))

    bx(a, "floor", (MOD, MOD, 0.1), dk, loc=(MOD / 2, MOD / 2, 0.05), bevel=0)
    cols.append(("floor", (MOD, MOD, 0.1), (MOD / 2, MOD / 2, 0.05)))
    wall("wall back", (MOD, T_, H), (MOD / 2, MOD - T_ / 2, H / 2), mass)
    wall("wall left", (T_, MOD - 2 * T_, H), (T_ / 2, MOD / 2, H / 2), mass)
    wall("wall right low", (T_, MOD - 2 * T_, 1.6), (MOD - T_ / 2, MOD / 2, 0.8), mass)
    bx(a, "wall right remnant", (T_, 1.5, 1.0), mass, loc=(MOD - T_ / 2, MOD - T_ - 0.75, 2.1), bevel=0.02)
    cols.append(("wall right remnant", (T_, 1.5, 1.0), (MOD - T_ / 2, MOD - T_ - 0.75, 2.1)))
    jw = (MOD - DW) / 2
    wall("jamb left", (jw, T_, H), (jw / 2, T_ / 2, H / 2), mass)
    wall("jamb right", (jw, T_, H), (MOD - jw / 2, T_ / 2, H / 2), mass)
    wall("lintel", (DW, T_, H - DH), (MOD / 2, T_ / 2, DH + (H - DH) / 2), trimst)
    for s_ in (-1, 1):
        bx(a, f"door frame {s_}", (0.18, T_ + 0.1, DH), trimst, loc=(MOD / 2 + s_ * (DW / 2 + 0.09), T_ / 2, DH / 2), bevel=0.02)
    bx(a, "door hood", (DW + 0.6, T_ + 0.14, 0.2), trimst, loc=(MOD / 2, T_ / 2, DH + 0.1), bevel=0.02)
    # half-ruined ceiling: back half intact, a broken strip towards the left wall
    ceil_back = ((MOD, 2.3, 0.28), (MOD / 2, MOD - 1.15, H + 0.14))
    ceil_left = ((1.3, MOD - 2.3, 0.28), (0.65, (MOD - 2.3) / 2, H + 0.14))
    wall("ceiling back", ceil_back[0], ceil_back[1], dk)
    wall("ceiling left", ceil_left[0], ceil_left[1], dk)
    for k, x in enumerate((0.9, 2.24, 3.6)):
        bx(a, f"rib {k}", (0.24, 2.3, 0.18), trimst, loc=(x, MOD - 1.15, H - 0.09), bevel=0.02)
    wall("sarcophagus", (1.9, 0.9, 0.7), (MOD / 2, MOD - 1.3, 0.45), st)
    bx(a, "sarcophagus lid", (2.05, 1.0, 0.16), trimst, loc=(MOD / 2 + 0.06, MOD - 1.32, 0.88), rot=(0, 0, 4), bevel=0.03)
    for k, (x, y, z, sc) in enumerate(((MOD - 0.9, 0.9, 0.3, 0.55), (MOD - 0.75, 1.5, 0.22, 0.4), (MOD - 0.85, 2.3, 0.22, 0.45))):
        C.rock(a, f"rubble {k}", (sc * 1.3, sc, sc * 0.8), S("rubble ruin"), loc=(x, y, z), seed=1320 + k, detail=0, jag=0.15)
    for k, (size, loc) in enumerate((((1.6, 1.2, 0.14), (1.2, MOD - 0.9, H + 0.3)), ((0.6, 1.4, 0.12), (0.3, 1.0, H + 0.3)))):
        C.rock(a, f"moss {k}", size, moss, loc=loc, seed=1330 + k, detail=0, jag=0.2, flat_bottom=True)
    parts = b.parts_since(mk)
    b.module("crypt-chamber", parts, (0, 0, 0), (1, 1, 1), "structure", "walkable crypt: doorway 1.4 x 2.0 m, sarcophagus, half-fallen ceiling")
    for name, size, loc in cols:
        b.col_box(name, size, loc, "crypt-chamber")
    return b, {"description": "Greenvale Sunken Abbey crypt: walkable half-ruined stone chamber with doorway, ribbed ceiling remnant and a sarcophagus.",
               "max_triangles": 3000, "generator": "tools/gen/greenvale_hero.py (greenvale_landmarks.build_abbey_crypt)",
               "pivot": "ROOT = forward-most lower corner of the 16-stud module; door faces -Y",
               "notes": "Box collision per wall part with an open doorway; loot placement and lighting are Studio work. Walkability untested in Studio."}


def abbey_floor(b, x0, y0, label="floor-flagstone"):
    a = b.a
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    import random
    r = random.Random(31)
    mk = b.new_parts()
    bx(a, "floor slab", (MOD, MOD, 0.12), dk, loc=(MOD / 2, MOD / 2, 0.06), bevel=0.0)
    n = 4
    for i in range(n):
        for j in range(n):
            if (i * 3 + j * 5) % 7 == 0:
                continue   # missing flag: bare ground shows through the slab seams
            w = MOD / n
            bx(a, f"flag {i}{j}", (w - 0.12, w - 0.12, 0.06 + r.uniform(0, 0.05)), st if (i + j) % 2 else dk,
               loc=((i + 0.5) * w, (j + 0.5) * w, 0.12 + 0.03), bevel=0.015)
    for k in range(4):
        C.foliage(a, f"grass tuft {k}", 0.3, leaf if k % 2 else moss, loc=(r.uniform(0.5, 4.0), r.uniform(0.5, 4.0), 0.14),
                  seed=980 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module(label, parts, (x0, y0, 0), (1, 1, 1), "scatter-piece", "cracked flagstone nave floor cell with missing flags and grass tufts")
    b.col_box(f"{label} slab", (MOD, MOD, 0.2), (x0 + MOD / 2, y0 + MOD / 2, 0.1), label)


def abbey_chancel(b, x0, y0, label="chancel-steps"):
    a = b.a
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    mk = b.new_parts()
    tops = (0.3, 0.6, 0.92)
    for i in range(3):
        ys = 0.5 + i * 1.3
        bx(a, f"step {i}", (MOD - 0.4, MOD - ys, tops[i]), st if i % 2 == 0 else dk, loc=(MOD / 2, (ys + MOD) / 2, tops[i] / 2), bevel=0.03)
    for k, (x, y, z, r) in enumerate(((0.5, 3.2, 0.5, 0.35), (3.9, 2.8, 0.45, 0.3), (2.2, 0.3, 1.0, 0.4))):
        C.foliage(a, f"moss {k}", r, moss if k % 2 else leaf, loc=(x, y, z), seed=1010 + k, lobes=2, detail=0, squash=0.5, jag=0.18)
    C.rock(a, "broken corner", (0.9, 0.7, 0.5), dk, loc=(0.6, 1.0, 1.1), seed=1021, detail=0, jag=0.15)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module(label, parts, (x0, y0, 0), (1, 1, 1), "scatter-piece", "three worn steps up to a raised chancel platform (0.92 m), weathered and mossy")
    for i in range(3):
        ys = 0.5 + i * 1.3
        b.col_box(f"{label} step {i}", (MOD - 0.4, MOD - ys, tops[i]), (x0 + MOD / 2, y0 + (ys + MOD) / 2, tops[i] / 2), label)


def abbey_rubble(b, x0, y0, seed, label):
    a = b.a
    st, dk, moss, leaf = G("stone"), G("stone_dark"), G("moss"), G("leaf")
    import random
    r = random.Random(seed)
    mk = b.new_parts()
    for i in range(7):
        s = r.uniform(0.35, 0.9)
        C.rock(a, f"rubble {i}", (s * 1.3, s, s * 0.7), S("rubble ruin") if i % 2 else S("stone soot"), loc=(r.uniform(0.5, MOD - 0.5), r.uniform(0.5, MOD - 0.5), s * 0.28),
               rot=(0, 0, r.uniform(0, 360)), seed=seed + i, detail=1, jag=0.2)
    C.cylinder(a, "column drum", 0.5, 1.6, S("sandstone"), loc=(2.3, 2.0, 0.5), rot=(r.uniform(-8, 8), 90, 25), sides=10, bevel=0.03)
    bx(a, "broken slab", (1.5, 0.9, 0.18), S("stone soot"), loc=(1.3, 3.3, 0.14), rot=(0, 7, 20), bevel=0.03)
    for k in range(3):
        C.foliage(a, f"moss tuft {k}", 0.5, moss if k % 2 else leaf, loc=(r.uniform(0.7, 3.8), r.uniform(0.7, 3.8), 0.18),
                  seed=seed + 20 + k, lobes=2, detail=0, squash=0.45, jag=0.2)
    parts = b.parts_since(mk)
    shift(parts, (x0, y0, 0))
    b.module(label, parts, (x0, y0, 0), (1, 1, 1), "scatter-piece", "fallen stone, column drum and moss tufts filling a nave cell")
    b.col_hull(f"{label} pile", [(x0 + x, y0 + y, z) for x in (0.5, MOD - 0.5) for y in (0.5, MOD - 0.5) for z in (0.0, 0.5)] +
               [(x0 + 2.3, y0 + 2.0, 1.0)], label)


def build_sunken_abbey():
    b = Build("env-greenvale-sunken-abbey", "Greenvale Sunken Abbey", max_tris=12000, xy_tol=100.0,
              props={"eldoria_poi": "Sunken Abbey", "eldoria_ground_embed": 0.1,
                     "eldoria_origin_note": "ROOT = forward-most lower corner of the grid footprint; nave floor is NOT modelled, "
                                            "the 'sunken' ground is terrain work in Studio"})
    abbey_gable(b, 0)
    kinds = ["intact", "intact", "broken", "intact"]
    for i, k in enumerate(kinds[:3]):
        abbey_bay(b, (1 + i) * MOD, 0, k, f"arcade-{i}-south")
    for i, k in enumerate(("intact", "broken", "intact")):
        abbey_bay(b, (1 + i) * MOD, 2 * MOD, k, f"arcade-{i}-north")
    abbey_floor(b, MOD, MOD)
    abbey_chancel(b, 4 * MOD, MOD)
    abbey_rubble(b, 2 * MOD, MOD, 101, "rubble-a")
    abbey_rubble(b, 3 * MOD, MOD, 202, "rubble-b")
    return b, {"description": "Sunken Abbey: overgrown ruined abbey nave: ruined west gable wall with tracery window, six pointed-arch arcade bays (intact and broken), rubble cells and a flagstone floor cell.",
               "max_triangles": 12000, "generator": "tools/gen/greenvale_hero.py (greenvale_landmarks.build_sunken_abbey)",
               "pivot": "ROOT = forward-most lower corner; each MOD object pivots on its grid-cell minimum corner; nave runs along +X",
               "notes": "Only one nave floor cell and no roof are modelled; the sunken ground, water and larger vegetation are terrain/scatter work."}
