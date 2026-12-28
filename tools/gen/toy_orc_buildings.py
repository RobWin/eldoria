"""Toy orc building kit: houses, door leaves, searchable furniture and the broken fortress gatehouse (env-toyorc-house-*, -door-*, -furn-*,
-rampart-gatehouse-broken) in the look of the toy orc landscape kit. Notes, contracts and review record: docs/TOY-ORC-BUILDINGS.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_buildings.py -- [--only id,id] [--replace] [--draft] [--list]

Per id: assets/source/<id>.blend, assets/specs/<id>.json, assets/catalog/models/<id>.json (created once) and the git-ignored GLB exports.
The build checks every mesh against the collision boxes of toy_orc_buildings_layout.py: nothing solid without a box, clear doorway, free leaf sweep.
--draft builds on failed checks and writes no sidecar. Geometry only from code; the owner's design sheets are a private style reference, nothing is copied.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

from mathutils import Matrix
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402

import toy_orc_buildings_layout as LAY  # noqa: E402
import toy_orc_landscape as KIT  # noqa: E402
import toy_orc_landscape_layout as BASE  # noqa: E402
from toy_orc_buildings_geo import (CLOTH, HIDE, SOFT, Kit, arc, doorway, interior, ridge, roof, rows, trophy, tusk, wall)  # noqa: E402
from toy_orc_landscape_geo import (BASALT, BONE, BONED, BRASS, CHAR, CREAM, CUT, FLAT, GLOW, IRON, IROND, IRONL, LEATHER, LEATHERD, MORTAR, RED, REDD, REDL, ROPE, S, STONE, STONED,  # noqa: E402
                                   TAU, V, WOOD, WOODD, WOODL, Rx, Ry, Rz, T, banner, bvh_of, emblem, masonry, mix, mul, skull)

BUILD = {}
SACKC = mul(CREAM, 0.88)
DRAFT = "--draft" in sys.argv


def builder(key):
    def deco(fn):
        BUILD[key] = fn
        return fn
    return deco


# ================================================================ houses
@builder("house-chief-hall")
def _(K, h):
    R = h["roofs"][0]
    x0, x1, y0, y1 = h["walls"]
    wall(K, h, "front", "timber", (x0, -7.6, 7.6, x1), seed=3, low=11.4)
    wall(K, h, "back", "timber", (x0, -3.8, 3.8, x1), brace=((-3.2, 3.2),), seed=5, low=11.4)
    for s_ in ("left", "right"):
        ys = (y0, -1.4, 4.4, y1) if s_ == "right" else (-y1, -4.4, 1.4, -y0)
        wall(K, h, s_, "timber", ys, seed=9, brace=((ys[1] + 0.6, ys[2] - 0.6),))
    doorway(K, h)
    interior(K, h)
    roof(K, R, seed=4, tier=6.6)
    ridge(K, R, 0.85, spikes=3, over=0.6)
    b, f, w = K["bone"], K["roof frame"], K["walls"]
    # crown of horns: two huge ones on the front gable, one behind, small ones at the bend and the eaves
    for sg in (-1, 1):
        b.horn((sg * 4.0, -9.6, 21.6), (sg * 0.95, -0.05, 0.30), (sg * -0.05, 0, 1), 13.0, 1.75, segs=8, n=8, collar=True)
        f.beam((sg * 7.6, -10.3, 16.2), (sg * 3.1, -10.3, 16.2), 1.0, 0.9, WOODL, end=CUT)
        for y in (-9.4, 11.4):
            b.horn((sg * 6.7, y, 16.8), (sg * 1, 0, 0.2), (sg * 0.15, 0, 1), 5.0, 0.7, segs=5, collar=True)
            b.horn((sg * 12.2, y, 10.9), (sg * 0.25, 0, 0.6), (sg * -0.2, 0, 1), 4.4, 0.62, segs=5, collar=True)
        # gable frame
        w.beam((sg * 5.4, y0 - 0.75, 13.4), (sg * 0.4, y0 - 0.75, 24.0), 0.8, 0.6, WOODL, up=V((0, -1, 0)))
        # tusk arch over the door
        arc(b, [(sg * 7.7, -11.0, -0.1), (sg * 8.0, -11.05, 4.0), (sg * 7.9, -11.05, 8.0), (sg * 7.0, -11.0, 12.0), (sg * 5.2, -10.9, 14.6), (sg * 2.9, -10.8, 16.0)], [1.1, 1.05, 0.95, 0.75, 0.48, 0.0], 8, collar=0)
        for a in range(4):
            b.rock((sg * 7.7 + math.cos(a * 1.6) * 0.9, -11.0 + math.sin(a * 1.6) * 0.8, 0), (1.4, 1.2, 1.1), STONED, m=Rz(40 * a))
        for y in (-4.314, 1.586, 7.386):                                  # bone buttresses up to the eaves
            arc(b, [(sg * 13.8, y, -0.1), (sg * 13.85, y, 3.0), (sg * 13.7, y, 6.0), (sg * 13.1, y, 8.6), (sg * 11.6, y, 9.8)], [0.62, 0.60, 0.52, 0.42, 0.30], 7, collar=0)
            b.rock((sg * 13.85, y, 0), (1.4, 1.5, 0.9), STONED)
        w.cb((sg * 11.6, -11.5, 1.2), (2.4, 2.4, 2.4), STONED, b=0.35, jit=0.06, taper=0.86)
        KIT.bowl(b, K["fire"], (sg * 11.6, -11.5, 2.3), 1.12, 1.3, 3.4, 5 + sg)
    b.horn((0, 11.2, 27.4), (0, 0.25, 0.9), (0, -0.5, 1), 6.5, 0.95, segs=6, collar=True)
    w.beam((-5.0, y0 - 0.9, 18.9), (5.0, y0 - 0.9, 18.9), 0.9, 0.8, WOOD, end=CUT)
    skull(b, T(0, -10.5, 19.0), 1.75, jaw=False, tusk=1.3, horns=0.0)
    banner(K["cloth"], T(0, -9.75, 20.8), 5.6, 8.1, seed=5, emb=False)
    f.beam((-3.4, -9.6, 20.9), (3.4, -9.6, 20.9), 0.8, 0.8, WOODL, end=CUT)
    f.beam((-2.4, -10.1, 27.9), (2.4, -10.1, 27.9), 1.3, 1.2, WOOD, end=CUT)
    for sg in (-1, 1):
        tusk(b, sg * 10.0, -8.95, 3.6, 0.52)


@builder("house-long-hut")
def _(K, h):
    R, P_ = h["roofs"]
    x0, x1, y0, y1 = h["walls"]
    dx = P_.ridge()[0]
    vy = lambda x: 1.239 - (20.0 - P_.z(x)) / 1.25  # noqa: E731
    wall(K, h, "front", "timber", (x0, -14.3, dx - 6.3, dx + 6.3, 7.6, 13.0, x1), seed=3, brace=((8.2, 12.4),))
    wall(K, h, "back", "timber", (-x1, -12.3, -6.1, 0.0, 6.1, 12.3, -x0), seed=5, brace=((-11.6, -6.8), (6.8, 11.6)), low=8.3)
    wall(K, h, "left", "timber", (-y1, -3.8, 1.4, -y0), seed=7, low=8.3)
    wall(K, h, "right", "timber", (y0, -1.4, 3.8, y1), seed=8, low=8.3)
    doorway(K, h)
    interior(K, h)
    roof(K, R, seed=6, tier=5.4, valley=lambda x: vy(x) if abs(x - dx) < 6.71 else -99.0)
    roof(K, P_, seed=8, tier=5.0, name="porch", end=vy, rafters=0, fringes=0.42)
    ridge(K, R, 0.78, spikes=4, ropes=5, over=0.3)
    ridge(K, P_, 0.66, a0=-10.4, a1=-0.6, ropes=2, name="porch frame", spikes=0)
    b, w = K["bone"], K["walls"]
    for sg in (-1, 1):
        x = dx + sg * 6.95
        w.beam((x, -9.3, 0), (x, -9.3, 10.6), 1.15, 1.15, WOOD, up=V((0, 1, 0)), bev=0.2)
        w.cb((x, -9.3, 0.8), (1.7, 1.7, 1.6), STONED, b=0.25, taper=0.86)
        for z in (3.0, 9.0):
            w.rope_box((x, -9.3, z), (0, 0, 1), 1.15, 1.15, 3, up=V((0, 1, 0)), th=0.16, h=0.34)
        b.horn((dx + sg * 4.4, -9.15, 14.2), (sg * 0.95, -0.02, 0.3), (sg * -0.05, 0, 1), 9.0, 1.15, segs=7, n=8, collar=True)
        w.beam((dx + sg * 5.6, -9.9, 12.6), (dx + sg * 3.0, -9.9, 12.6), 0.8, 0.8, WOODL, end=CUT)
        b.horn((sg * 19.8, 1.239, 21.0), (sg * 0.25, 0, 1), (sg * -0.2, 0, 1), 6.2, 0.85, segs=6, collar=True)
        for y in (-8.7, 9.6):
            if sg > 0 or y > 0:
                b.horn((sg * 20.0, y, 8.6 if y < 0 else 10.2), (sg * 0.2, 0, 1), (sg * -0.2, 0, 1), 3.6, 0.55, segs=5, collar=True)
        trophy(K, 18.6 if sg > 0 else -18.0, -9.95, 6.6 if sg > 0 else 6.0, 0.46)
        K["roof frame"].beam((sg * 20.2, -0.6, 21.6), (sg * 20.2, 3.0, 21.6), 1.0, 0.9, WOOD, end=CUT)
    for x in (-14.5, 9.5, 14.8):                                              # hides over the front eave
        banner(K["cloth"], T(x, y0 - 1.05, 9.6), 3.0, 5.2, seed=int(x + 40), s=1.0)
    skull(b, T(dx, -9.2, 15.0), 1.3, jaw=False, tusk=1.2)
    banner(K["cloth"], T(dx, -9.0, 16.3), 4.2, 4.0, seed=4, emb=False)


@builder("house-loot-hut")
def _(K, h):
    R = h["roofs"][0]
    x0, x1, y0, y1 = h["walls"]
    wall(K, h, "front", "stone", (x0, x1), seed=3)
    wall(K, h, "back", "stone", (x0, 0.0, x1), seed=5)
    wall(K, h, "left", "stone", (-y1, -0.6, -y0), seed=7)
    wall(K, h, "right", "stone", (y0, 0.6, y1), seed=9)
    doorway(K, h, stone=True)
    interior(K, h)
    roof(K, R, seed=7, tier=6.8)
    ridge(K, R, 0.75, spikes=2, over=0.45, ropes=2)
    b, w = K["bone"], K["walls"]
    for sg in (-1, 1):
        for i, z in enumerate((3.3, 3.6, 3.0, 3.5, 3.2, 3.6, 3.1)):
            w.stake(sg * 9.25, -5.6 + i * 1.62, 0, z, 0.56, tip=1.4, n=7, lean=(sg * 0.25, 0.1 * (i % 2)))
        w.log((sg * 9.62, -6.0, 1.5), (sg * 9.62, 4.8, 1.5), 0.28, n=6, pal=WOODL)
        tusk(b, sg * 7.2, -7.55, 6.2, 0.72, lean=0.03)
        b.horn((sg * 3.0, -7.4, 16.2), (sg * 0.95, 0, 0.35), (sg * -0.05, 0, 1), 7.8, 1.05, segs=7, n=8, collar=True)
        b.horn((sg * 8.7, 7.4, 9.8), (sg * 0.2, 0, 1), (sg * -0.2, 0, 1), 3.8, 0.55, segs=5, collar=True)
        w.beam((sg * 4.8, y0 - 0.75, 12.8), (sg * 0.3, y0 - 0.75, 17.6), 0.7, 0.55, WOODL, up=V((0, -1, 0)))
    K["roof frame"].beam((-2.0, -7.7, 19.8), (2.0, -7.7, 19.8), 1.0, 0.9, WOOD, end=CUT)
    skull(b, T(0, -7.3, 15.4), 0.95, jaw=False, tusk=1.2)
    KIT.shield(b, T(0, 7.6, 13.6) @ Rx(-90), 1.7)


@builder("house-hut-ribs")
def _(K, h):
    R = h["roofs"][0]
    x0, x1, y0, y1 = h["walls"]
    wall(K, h, "front", "logs", (x0, x1), base=1.5, seed=3)
    wall(K, h, "back", "logs", (x0, 0.0, x1), base=1.5, seed=5)
    wall(K, h, "left", "logs", (-y1, -1.2, -y0), base=1.5, seed=7)
    wall(K, h, "right", "logs", (y0, 1.2, y1), base=1.5, seed=9)
    doorway(K, h)
    interior(K, h)
    roof(K, R, pal=HIDE, seed=5, tier=6.0, patches=((0.22, (RED, REDL)),), verge=0.8)
    b = K["bone"]
    for i, y in enumerate((-6.3, -2.5, 1.2, 4.9, 7.9)):                       # ribs over the hides
        for sg in (-1, 1):
            arc(b, [(0.0, y, 20.0), (sg * 2.6, y, 18.9), (sg * 5.4, y, 15.6), (sg * 7.6, y, 11.4), (sg * 8.5, y, 9.4), (sg * 8.8, y - 0.1, 7.9)], [0.52, 0.50, 0.47, 0.42, 0.32, 0.0], 7)
    for i in range(9):                                                         # spine
        y = -6.6 + i * 1.82
        b.cb((0, y, 20.0), (1.5, 1.3, 1.1), [BONE, mul(BONE, 0.93)], b=0.26, jit=0.05)
        b.spike((0, y, 20.4), (0, y + 0.5, 21.9), 0.34)
    skull(b, T(0, -7.2, 17.6), 1.4, jaw=False, tusk=1.3, horns=2.6)
    banner(K["cloth"], T(0, -6.4, 15.9), 3.6, 3.4, seed=7, emb=False)
    trophy(K, 8.5, -7.9, 5.8, 0.42)


@builder("house-hut-steep")
def _(K, h):
    R = h["roofs"][0]
    x0, x1, y0, y1 = h["walls"]
    wall(K, h, "front", "timber", (x0, x1), seed=3, base=1.6)
    wall(K, h, "back", "timber", (x0, 0.0, x1), seed=5, base=1.6, brace=((0.8, 6.6),))
    wall(K, h, "left", "timber", (-y1, -0.7, -y0), seed=7, base=1.6)
    wall(K, h, "right", "timber", (y0, 0.7, y1), seed=9, base=1.6)
    doorway(K, h)
    interior(K, h)
    roof(K, R, seed=9, tier=5.8, patches=((0.38, HIDE),), verge=0)
    b, f, c = K["bone"], K["roof frame"], R.ridge()[0]
    k = (24.8 - 8.1) / 8.8
    for y in (-7.5, 0.4, 7.9):                                                # crossed poles along the slope
        for sg in (-1, 1):
            q = lambda o, d=0.75: V((c + sg * (o + d * 0.88), y + sg * 0.32, 24.8 - k * o + d * 0.46))  # noqa: E731
            KIT.pole(f, q(8.15), q(-2.5), 0.48, tip=1.7, pal=WOOD)
        f.rope_round((c, y, 26.0), (0, 1, 0), 1.0, 3, th=0.24, h=0.36)
    f.log((c, -8.2, 25.6), (c, 8.45, 25.6), 0.5, n=7, pal=WOODL)
    for sg in (-1, 1):
        tusk(b, c + sg * 8.3, -7.95, 5.0, 0.55, lean=0.03)
        for y in (-3.6, 4.4):
            K["roof"].slit((c + sg * 5.4, y, 24.8 - k * 5.4 + 0.75), (0, 1, 0), (sg * -0.46, 0, 0.88), (sg * 0.88, 0, 0.46), 3.4, 0.34, WOODD[0])
    skull(b, T(c, -7.6, 20.4), 1.05, jaw=False, tusk=1.2, horns=3.2)
    banner(K["cloth"], T(c, -6.4, 18.0), 3.4, 5.4, seed=6)


@builder("house-hut-scrap")
def _(K, h):
    R = h["roofs"][0]
    x0, x1, y0, y1 = h["walls"]
    wall(K, h, "front", "scrap", (x0, 2.6 + 0.8, x1), seed=3, base=2.0, low=9.4)
    wall(K, h, "back", "scrap", (-x1, 0.0, -x0), seed=5, base=2.0)
    wall(K, h, "left", "scrap", (-y1, -1.0, -y0), seed=7, base=2.0)
    wall(K, h, "right", "scrap", (y0, 1.0, y1), seed=9, base=2.0)
    doorway(K, h)
    interior(K, h)
    roof(K, R, pal=(*WOOD, *WOODL), seed=5, tier=2.9, col=2.2, style="plank", patches=((0.14, (IRON, IROND)), (0.12, (RED, REDL))))
    ridge(K, R, 0.62, ropes=3, over=0.2)
    b, w, f = K["bone"], K["walls"], K["roof frame"]
    rng = random.Random(4)
    for m, spots in ((T(0, y0 - 0.78, 0), ((6.0, 4.6, 2.6, 2.6), (7.0, 11.6, 2.4, 1.9), (-8.35, 8.0, 1.5, 2.8))), (T(x1 + 0.78, 0, 0) @ Rz(90), ((3.6, 4.2, 3.0, 2.4), (-2.2, 9.6, 2.6, 2.2))),
                     (T(x0 - 0.78, 0, 0) @ Rz(-90), ((-3.8, 5.0, 2.6, 2.6), (2.0, 8.8, 2.8, 2.0))), (T(0, y1 + 0.78, 0) @ Rz(180), ((4.2, 4.6, 3.2, 2.4), (-4.6, 5.2, 2.4, 2.4)))):
        with w.at(m):                                                          # riveted plates
            for x, z, a, c in spots:
                with w.at(T(x, 0, z) @ Ry(rng.uniform(-9, 9))):
                    w.cb((0, 0, 0), (a, 0.2, c), [IRON, IROND, mul(IRON, 0.85)], b=0.07)
                    for sx in (-1, 1):
                        for sz in (-1, 1):
                            w.cb((sx * (a / 2 - 0.25), -0.12, sz * (c / 2 - 0.25)), (0.26, 0.16, 0.26), [IRONL], b=0.06)
    # hides pulled over the roof, one on each side
    for (cc, ln, dn_), x, wd in (((-2.4, 5.4, -1), 6.4, 4.2), ((-2.4, 7.5, 1), -4.6, 5.2)):
        sl = (17.8 - 13.1) / 5.2 if dn_ < 0 else (17.8 - 6.6) / 10.75
        grid = [[V((x + wd * (u / 4 - 0.5), cc + dn_ * (ln * t / 4 * (0.86 + 0.14 * (u % 2) if t == 4 else 1)) / math.hypot(1, sl), 0)) for u in range(5)] for t in range(5)]
        for row in grid:
            for v in row:
                v.z = 17.8 - sl * abs(v.y - cc) + 1.15 + 0.12 * math.sin(v.x * 2 + v.y)
        f.sheet(grid, lambda i, j: mul(RED if (i + j) % 3 else REDL, 0.95 + 0.04 * j), 0.18, out=V((0, dn_ * sl, 1)))
    for sg, x in ((-1, -9.55), (1, 4.6)):
        tusk(b, x, -7.6 if sg < 0 else -7.4, 6.4, 0.62, lean=0.0)
    trophy(K, 9.2, -7.4, 7.4, 0.5)
    cx = sum(h["hole"][:2]) / 2
    skull(b, T(cx, -7.1, 14.6), 1.0, jaw=False, tusk=1.2, horns=2.6)
    for sg in (-1, 1):
        b.horn((sg * 9.6, -2.4, 18.8), (sg * 0.2, 0, 1), (sg * -0.3, 0, 1), 3.8, 0.55, segs=5, collar=True)


# ================================================================ watchtower and palisade gate
@builder("house-watchtower")
def _(K, h):
    cx, cy = LAY.TC
    p, d, b, c = K["walls"], K["floor"], K["bone"], K["cloth"]
    with p.at(T(cx, cy, 0)), d.at(T(cx, cy, 0)), b.at(T(cx, cy, 0)), c.at(T(cx, cy, 0)):
        for i in range(4):
            with p.at(Rz(90 * i)), b.at(Rz(90 * i)):
                p.beam((-6.0, -6.0, 2), (-6.0, -6.0, 16.7), 1.85, 1.85, WOOD, up=V((0, 1, 0)), bev=0.3)
                p.cb((-6.6, -6.6, 2.1), (3.4, 3.4, 4.2), STONED, m=Rz((3, -4, 5, -2)[i]), b=0.42, jit=0.08, taper=0.84)
                p.cb((-6.4, -6.4, 4.5), (2.5, 2.5, 0.9), STONE, m=Rz(8), b=0.3, jit=0.08, taper=0.9)
                p.rope_box((-6.0, -6.0, 10.6), (0, 0, 1), 1.85, 1.85, 4, up=V((0, 1, 0)), th=0.24, h=0.4)
                p.beam((-7.7, -6.4, 15.9), (7.7, -6.4, 15.9 + 0.5 * (i % 2)), 1.2, 1.2, WOOD, end=CUT)
                if i:                                                          # plank sides with cross braces above
                    KIT.boards(p, (-5.2, -6.45, 0), (5.2, -6.45, 0), (5.2, -6.45, 8.4), (-5.2, -6.45, 8.4), 7, (0, -1, 0), WOODD, lip=0.24)
                    KIT.boards(p, (-5.2, -6.0, 0), (5.2, -6.0, 0), (5.2, -6.0, 8.4), (-5.2, -6.0, 8.4), 7, (0, 1, 0), WOODD, lip=0.10)
                    p.beam((-6.9, -6.5, 8.3), (6.9, -6.5, 8.3), 0.9, 1.0, WOODL, end=CUT)
                    p.beam((-5.2, -6.3, 8.9), (5.2, -6.3, 15.9), 0.8, 0.8, WOODL, up=V((0, -1, 0)))
                    p.beam((5.2, -6.3, 8.9), (-5.2, -6.3, 15.9), 0.8, 0.8, WOOD, up=V((0, -1, 0)))
                    p.rope_box((0, -6.3, 12.4), (1, 0, 0.67), 1.2, 1.1, 3, up=V((0, -1, 0)))
                else:
                    p.beam((-7.3, -6.1, 13.8), (7.3, -6.1, 13.8), 1.1, 1.1, WOODL, end=CUT)
                # lookout: plank rail, corner posts, horns
                KIT.boards(p, (-6.9, -7.15, 16.6), (6.9, -7.15, 16.6), (6.9, -7.15, 20.6), (-6.9, -7.15, 20.6), 8, (0, -1, 0), WOOD, lip=0.2)
                KIT.boards(p, (-6.5, -6.45, 17.0), (6.5, -6.45, 17.0), (6.5, -6.45, 20.6), (-6.5, -6.45, 20.6), 8, (0, 1, 0), WOODD, lip=0.06)
                p.beam((-7.8, -6.85, 20.75 - 0.2 * (i % 2)), (7.8, -6.85, 20.75 - 0.2 * (i % 2)), 0.95, 0.6, WOODL, end=CUT)
                p.beam((-6.2, -6.2, 16.6), (-6.2, -6.2, 25.9), 1.2, 1.2, WOOD, up=V((0, 1, 0)))
                p.rope_box((-6.2, -6.2, 23.2), (0, 0, 1), 1.2, 1.2, 3, up=V((0, 1, 0)), th=0.2, h=0.36)
                b.horn((-6.9, -6.9, 19.9), (-0.4, -0.4, 0.45), (0.15, 0.15, 1), 4.2, 0.62, segs=6, collar=True)
                p.beam((-7.6, -6.6, 25.6 + 0.6 * (i % 2)), (7.6, -6.6, 25.6 + 0.6 * (i % 2)), 0.95, 0.95, WOOD, end=CUT)
        K["roof"].M = T(cx, cy, 0)
        KIT.ragged_roof(K["roof"], 7.5, 25.9, 34.2, n=4, seed=5, over=0.10, th=0.42, ridge=0.95, tiers=2, pal=CLOTH)
        K["roof"].M = Matrix.Identity(4)
        for i in range(4):
            with b.at(Rz(90 * i)):
                b.horn((-6.9, -6.9, 26.9), (-0.35, -0.35, 0.5), (0.1, 0.1, 1), 4.0, 0.6, segs=5, collar=True)
        p.beam((0, 0, 33.0), (0, 0, 36.2), 1.4, 1.4, WOODL, up=V((0, 1, 0)), taper=0.8)
        p.rope_box((0, 0, 34.9), (0, 0, 1), 1.3, 1.3, 2, up=V((0, 1, 0)))
        b.spike((0, 0, 36.0), (0, 0, 39.6), 0.66)
        p.beam((-3.4, -7.9, 16.4), (3.4, -7.9, 16.4), 0.7, 0.7, WOODL, end=CUT)
        banner(c, T(0, -8.1, 16.2), 5.0, 6.8, seed=9)
    for bx in h["boxes"]:                                                      # deck planks exactly on the floor boxes
        if bx.name.startswith("floor"):
            n = max(1, round(bx.size[0] / 2.2))
            for i in range(n):
                w = bx.size[0] / n
                d.cb((bx.c[0] - bx.size[0] / 2 + w * (i + 0.5), bx.c[1], bx.c[2]), (w - 0.05, bx.size[1], 0.3), WOOD, b=0.05, var=0.1)
        elif bx.name == "barrel":
            KIT.barrel(d, (bx.c[0], bx.c[1], 17.0), 0.86, 3.0)
    (lad,) = h["c"]["ladders"]
    x, y, _z = LAY.b3(lad["position"])
    for sg in (-1, 1):
        d.beam((x + sg * 0.95, y - 0.1, 0), (x + sg * 0.95, y - 0.1, 19.6), 0.36, 0.42, WOODL, up=V((0, 1, 0)))
    for i in range(14):
        d.log((x - 1.15, y - 0.2, 1.0 + i * 1.36), (x + 1.15, y - 0.2, 1.0 + i * 1.36), 0.17, n=6, pal=WOOD, cap=CUT, rings=False)


@builder("house-palisade-gate")
def _(K, h):
    p, b, c = K["walls"], K["bone"], K["cloth"]
    for sg in (-1, 1):
        p.beam((sg * 7.45, 0.75, 0), (sg * 7.45, 0.75, 14.6), 1.7, 2.3, WOOD, up=V((0, 1, 0)), bev=0.3)
        for z in (4.2, 10.4):
            p.rope_box((sg * 7.45, 0.75, z), (0, 0, 1), 1.7, 2.3, 4, up=V((0, 1, 0)), th=0.16, h=0.4)
        masonry(p, *sorted((sg * 8.35, sg * 11.9)), 0, 11.6, -2.5, 2.5, 5, (1.7, 2.0), STONED, seed=11 + sg, jit=0.06, b=0.3)
        p.cb((sg * 10.1, 0, 12.2), (4.0, 5.4, 1.0), WOOD, b=0.24, grain=True)
        p.cb((sg * 10.1, 0, 13.4), (3.2, 4.2, 1.5), STONE, b=0.35, jit=0.06)
        KIT.bowl(p, K["fire"], (sg * 10.1, 0, 14.1), 1.55, 1.5, 4.4, 6 + sg)
        p.beam((sg * 8.6, -2.9, 11.0), (sg * 11.7, -2.9, 11.0), 0.6, 0.6, WOODL, end=CUT)
        banner(c, T(sg * 10.1, -3.0, 10.9), 2.9, 7.4, seed=20 + sg, s=1.0)
        a, e = sorted((sg * 11.95, sg * 16.35))
        KIT.stakes(p, a, e, (15.6, 16.6, 15.4) if sg < 0 else (15.5, 16.4, 15.8), y=0.45, ropes=(4.6, 10.2), rail=True, tip=2.6, seed=5 + sg, lean=0.04)
        for i in range(4):
            x = sg * (12.5 + i * 1.12)
            p.stake(x, -2.3, 0, 3.3 + 0.3 * (i % 2), 0.36, tip=1.5, n=6, lean=(0.0, -0.8))
        p.log((sg * 12.1, -2.35, 1.1), (sg * 16.2, -2.35, 1.1), 0.28, n=6, pal=WOODL)
        b.horn((sg * 6.4, -0.3, 18.0), (sg * 1.0, -0.1, 0.1), (sg * -0.25, 0, 1), 8.6, 1.1, segs=8, n=8, collar=True)
        p.beam((sg * 9.0, 0.3, 14.9), (sg * 4.6, 0.3, 17.6), 2.4, 1.3, WOODL, up=V((0, 1, 0)), bev=0.25)      # raised arch of three timbers
    p.beam((-8.9, 0.3, 15.1), (8.9, 0.3, 15.1), 3.0, 1.6, WOOD, up=V((0, 0, 1)), bev=0.3, end=CUT)
    p.beam((-5.2, 0.3, 17.7), (5.2, 0.3, 17.7), 2.6, 1.3, WOOD, bev=0.25, end=CUT)
    for x in (-5.0, 5.0):
        p.rope_box((x, 0.3, 15.1), (1, 0, 0), 3.0, 1.6, 4, th=0.18, h=0.4)
    for x, z in ((-2.6, 20.6), (0.0, 21.8), (2.6, 20.6)):
        b.spike((x, 0.3, 18.1), (x * 1.06, 0.2, z), 0.55)
    skull(b, T(0, -1.9, 18.0), 1.4, jaw=False, tusk=1.3)


# ================================================================ leaves
def leaf(K, key, bands, kind):
    """Leaf from the hinge line: planks, back frame, bands; the outside faces -y and stays within 0.6 of the hinge plane."""
    w, ht, side, _t = LAY.DOORS[key]
    p, n = K["leaf"], round(w / 1.45)
    X = lambda x: side * x  # noqa: E731
    for i in range(n):
        a, b = w * i / n, w * (i + 1) / n
        p.cb((X((a + b) / 2), 0, ht / 2), (b - a - 0.05, 0.42, ht), WOOD if kind != "hide" else WOODD, b=0.08, var=0.10, grain=True)
    p.cb((X(w / 2), 0.0, ht / 2), (w - 0.2, 0.16, ht - 0.3), [mul(WOODD[0], 0.55)], b=0.02)            # no light through the joints
    for z in bands:
        p.cb((X(w / 2), 0.26, z), (w - 0.3, 0.16, 0.8), WOODD, b=0.05)
    if kind in ("bands", "iron", "gate"):
        for z in bands:
            p.cb((X(w / 2), -0.27, z), (w - 0.06, 0.16, 0.72), [IRON], b=0.05)
            for i in range(max(3, n + 1)):
                p.cb((X(0.35 + (w - 0.7) * i / max(2, n)), -0.38, z), (0.3, 0.16, 0.3), [IRONL], b=0.07)
        for z in bands:
            p.cb((X(0.12), -0.2, z), (0.24, 0.5, 1.1), [IROND], b=0.07)
    return p, w, ht, X


def _double(key):
    @builder(key)
    def _(K, h):
        p, w, ht, X = leaf(K, key, (1.7, 5.6, 9.5), "bands")
        p.poly([(X(w), -0.30, 6.3), (X(w - 1.9), -0.30, 7.5), (X(w - 1.4), -0.30, 8.7), (X(w), -0.30, 8.4)], REDD, (0, -1, 0))
        o = [(w, 6.45), (w - 0.55, 6.6), (w - 1.55, 7.55), (w - 1.3, 7.9), (w - 0.6, 7.6), (w - 0.35, 8.5), (w, 8.35)]
        p.flat([(X(x), z) for x, z in o], -0.44, -0.2, BONE, 0.75)
        arc(p, [(X(w - 0.55), -0.36, 6.7), (X(w - 1.4), -0.42, 6.5), (X(w - 1.8), -0.42, 7.2), (X(w - 1.7), -0.38, 8.0)], [0.2, 0.18, 0.13, 0], 5)
        p.beam((X(w - 0.5), -0.44, 3.4), (X(w - 0.5), -0.44, 4.9), 0.2, 0.2, [BONE], up=V((0, 1, 0)))
        for z in (3.4, 4.9):
            p.cb((X(w - 0.5), -0.34, z), (0.34, 0.3, 0.3), [ROPE], b=0.06)


_double("door-l")
_double("door-r")


@builder("door-iron")
def _(K, h):
    p, w, ht, X = leaf(K, "door-iron", (1.4, 5.6, 9.8), "iron")
    for x, z, a, c in ((2.2, 3.5, 3.0, 2.8), (6.6, 3.4, 3.0, 2.6), (2.4, 7.7, 3.2, 2.7), (6.5, 7.8, 2.9, 2.8)):
        p.cb((x, -0.30, z), (a, 0.16, c), [IROND, mul(IROND, 1.2)], b=0.07)
        for sx in (-1, 1):
            for sz in ((1,) if z < 5 else (-1,)):
                p.cb((x + sx * (a / 2 - 0.3), -0.42, z + sz * (c / 2 - 0.3)), (0.3, 0.16, 0.3), [IRONL], b=0.07)
    p.beam((0.6, -0.46, 1.9), (8.3, -0.46, 9.3), 0.5, 0.26, WOODL, up=V((0, -1, 0)))
    p.cb((4.45, -0.42, 5.75), (3.0, 0.2, 3.0), [IRON], b=0.09)
    emblem(p, T(4.45, -0.50, 5.8), 1.3, dark=IROND)
    p.beam((8.2, -0.5, 4.3), (8.2, -0.5, 6.0), 0.24, 0.24, [IRONL], up=V((0, 1, 0)))
    for z in (4.3, 6.0):
        p.cb((8.2, -0.36, z), (0.34, 0.36, 0.3), [IROND], b=0.06)


@builder("door-hide")
def _(K, h):
    p, w, ht, X = leaf(K, "door-hide", (1.4, 5.6, 9.8), "hide")
    for x in (0.45, w - 0.45):
        p.cb((x, -0.26, ht / 2), (0.86, 0.26, ht), WOOD, b=0.1, grain=True)
    for z in (0.45, 5.7, ht - 0.45):
        p.cb((w / 2, -0.30, z), (w - 0.04, 0.24, 0.8), WOODL, b=0.1, grain=True)
    rng = random.Random(3)
    for (x0, x1, z0, z1), col in (((0.9, 4.6, 0.9, 5.3), HIDE[0]), ((4.3, 7.95, 0.9, 5.3), RED), ((0.9, 5.2, 6.1, 10.4), REDL), ((4.8, 7.95, 6.1, 10.4), HIDE[1])):
        grid = [[V((x0 + (x1 - x0) * u / 4, -0.30 - 0.10 * math.sin(math.pi * u / 4) * math.sin(math.pi * t / 3) - 0.03 * rng.random(), z1 + (z0 - z1) * t / 3)) for u in range(5)] for t in range(4)]
        p.sheet(grid, lambda i, j, col=col: mul(col, (0.94, 1.03, 0.98, 1.05)[j] - 0.03 * i), 0.05)
    for z in (1.6, 2.7, 3.8, 4.9, 6.8, 7.9, 9.0, 10.0):                       # stitches over the seam
        x = 4.45 if z < 5.5 else 5.0
        p.beam((x - 0.4, -0.43, z - 0.12), (x + 0.4, -0.43, z + 0.12), 0.13, 0.13, [ROPE])
    p.beam((8.3, -0.52, 4.4), (8.3, -0.52, 6.9), 0.26, 0.26, [BONE], up=V((0, 1, 0)))
    for z in (4.4, 6.9):
        p.cb((8.3, -0.45, z), (0.4, 0.4, 0.34), [BONE], b=0.08)
    emblem(p, T(4.45, -0.40, 9.0), 1.0)


def _gate_leaf(key):
    @builder(key)
    def _(K, h):
        p, w, ht, X = leaf(K, key, (1.8, 6.7, 11.6), "gate")
        p.beam((X(0.5), -0.36, 2.4), (X(w - 0.4), -0.36, 6.1), 0.7, 0.24, WOODL, up=V((0, -1, 0)))
        p.beam((X(0.5), -0.36, 7.3), (X(w - 0.4), -0.36, 11.0), 0.7, 0.24, WOODL, up=V((0, -1, 0)))
        for z in (1.8, 6.7, 11.6):
            for x in (1.3, 3.1, 4.9):
                p.spike((X(x), -0.3, z), (X(x), -0.70, z), 0.26, n=5, col=IRONL)
        p.beam((X(w - 0.55), -0.5, 3.3), (X(w - 0.55), -0.5, 5.3), 0.24, 0.24, [BONE], up=V((0, 1, 0)))
        for z in (3.3, 5.3):
            p.cb((X(w - 0.55), -0.4, z), (0.4, 0.36, 0.34), [ROPE], b=0.07)


_gate_leaf("door-gate-l")
_gate_leaf("door-gate-r")


# ================================================================ searchable furniture (piece frame: front -y)
def hinge(h, name):
    return LAY.b3(next(lf for lf in h["leaves"] if lf["name"] == name)["hinge"])


def studs(p, pts, n=(0, -1, 0), s=0.09):
    for q in pts:
        p.cb(V(q) + V(n) * 0.02, (s, s, s), [IRONL], b=0.025)


@builder("furn-cupboard")
def _(K, h):
    p = K["Body"]
    for sx in (-1, 1):
        for y in (-0.50, 0.62):
            p.beam((sx * 1.40, y, 0), (sx * 1.40, y, 4.55), 0.28, 0.28, WOODD, up=V((0, 1, 0)), bev=0.06)
            p.spike((sx * 1.40, y, 4.5), (sx * 1.40, y, 5.1), 0.14)
            for z in (0.24, 4.34):
                p.rope_box((sx * 1.40, y, z), (0, 0, 1), 0.28, 0.28, 2, up=V((0, 1, 0)), th=0.045, h=0.09)
        for i in range(3):
            p.cb((sx * 1.40, 0.06, 0.95 + i * 1.32), (0.12, 0.95, 1.26), WOOD, b=0.04, var=0.1)
    for i in range(3):
        p.cb((-0.95 + i * 0.95, 0.68, 2.38), (0.95, 0.12, 4.24), WOODD, b=0.03, var=0.1)
    for z in (0.30, 1.7, 3.05, 4.35):
        p.cb((0, 0.06, z), (2.72, 1.12, 0.13), WOODL, b=0.03, grain=True)
    p.cb((0, 0.02, 4.52), (3.04, 1.42, 0.2), WOOD, b=0.05, grain=True)
    p.beam((-1.58, -0.56, 4.72), (1.58, -0.56, 4.72), 0.3, 0.32, WOODL, end=CUT)
    skull(p, T(0, -0.60, 4.86) @ Matrix.Diagonal((1.0, 0.45, 1.0, 1.0)), 0.21, jaw=False, horns=1.1)
    for x, z, c in ((-0.9, 1.77, REDD), (0.2, 1.77, LEATHERD), (0.85, 3.12, IROND)):       # loot dressing
        p.log((x, 0.1, z), (x, 0.1, z + 0.62), 0.24, 0.17, n=7, pal=[c], cap=CREAM, rings=False)
    p.rock((-0.5, 0.1, 3.1), (1.0, 0.7, 0.6), [LEATHER], cut=0.14)
    p.rock((0.1, 0.1, 0.35), (1.7, 0.7, 0.75), [RED, REDL], cut=0.14)
    KIT.bone(p, (0.55, 0.0, 1.86), (1.1, 0.15, 1.86), 0.07)
    for sg, nm in ((-1, "LeafLeft"), (1, "LeafRight")):
        q, (hx_, hy, hz) = K[nm], hinge(h, nm)
        w, ht = 1.245, 3.78
        X = lambda x: hx_ - sg * x  # noqa: E731
        for i in range(3):
            q.cb((X(w * (i + 0.5) / 3), hy, hz + ht / 2), (w / 3 - 0.02, 0.11, ht - 0.05 * (i % 2)), WOOD, b=0.03, var=0.12, grain=True)
        for z in (0.55, 3.15):
            q.cb((X(w / 2), hy - 0.065, hz + z), (w - 0.04, 0.05, 0.26), [IRON], b=0.015)
            studs(q, [(X(x), hy - 0.09, hz + z) for x in (0.15, 0.62, 1.08)])
        q.beam((X(0.12), hy - 0.07, hz + 0.75), (X(w - 0.12), hy - 0.07, hz + 2.95), 0.2, 0.07, WOODL, up=V((0, -1, 0)))
        KIT.bone(q, (X(w - 0.16), hy - 0.13, hz + 1.6), (X(w - 0.16), hy - 0.13, hz + 2.15), 0.055)


@builder("furn-chest")
def _(K, h):
    p, q, (_x, hy, hz) = K["Body"], K["LeafLid"], hinge(h, "LeafLid")
    f, r_ = -0.76, 0.66
    for i, z in enumerate((0.27, 0.70)):
        for y in (f + 0.05, r_ - 0.05):
            p.cb((0, y, z), (2.36, 0.11, 0.42), WOOD, b=0.04, var=0.1, grain=True)
        for sx in (-1, 1):
            p.cb((sx * 1.15, (f + r_) / 2, z), (0.11, r_ - f - 0.12, 0.42), WOOD, b=0.04, var=0.1)
    p.cb((0, (f + r_) / 2, 0.14), (2.2, 1.2, 0.12), WOODD, b=0.03)
    for sx in (-1, 1):
        for y in (f + 0.03, r_ - 0.05):
            p.cb((sx * 1.16, y, 0.46), (0.22, 0.2, 0.92), [IRON], b=0.04)
        for z in (0.3, 0.68):
            studs(p, [(sx * 1.16, f - 0.08, z)])
        p.cb((sx * 0.62, f - 0.02, 0.46), (0.2, 0.06, 0.86), [IRON], b=0.02)
        p.tube([(sx * 1.21, -0.32, 0.62), (sx * 1.27, -0.2, 0.42), (sx * 1.27, 0.16, 0.42), (sx * 1.21, 0.28, 0.62)], [0.045] * 4, [ROPE] * 4, 5)
    p.rock((-0.25, -0.05, 0.2), (1.5, 0.95, 0.62), [RED, REDL], cut=0.12)
    for x, y in ((0.6, -0.2), (0.82, 0.15), (0.5, 0.2)):
        p.log((x, y, 0.6), (x, y, 0.72), 0.15, n=8, pal=[BRASS], cap=BRASS, rings=False)
    p.cb((0.72, 0.0, 0.42), (0.7, 0.8, 0.36), [BRASS], b=0.12, jit=0.05)
    n, cy, rr = 5, (f + r_) / 2 - 0.02, 0.73                                   # rounded lid, open underneath
    pr = [(cy - math.cos(math.pi * i / n) * rr, hz + 0.02 + math.sin(math.pi * i / n) * 0.52) for i in range(n + 1)]
    for (ya, za), (yb, zb) in zip(pr, pr[1:]):
        a = math.degrees(math.atan2(zb - za, yb - ya))
        ln = math.hypot(yb - ya, zb - za)
        m = Rx(a)
        at = V((0, (ya + yb) / 2, (za + zb) / 2)) + m @ V((0, 0, 0.0))
        q.cb(at, (2.42, ln + 0.03, 0.10), WOODL if (ya + yb) < 2 * cy + 0.1 else WOOD, m=m, b=0.03, var=0.09, grain=True)
        for sx in (-1, 1):
            q.cb(at + m @ V((sx * 0.62, 0, 0.055)), (0.2, ln + 0.05, 0.05), [IRON], m=m, b=0.015)
            q.cb(at + m @ V((sx * 1.10, 0, 0.055)), (0.15, ln + 0.05, 0.06), [BONE], m=m, b=0.02)
            q.cb(at + m @ V((sx * 0.62, 0, 0.09)), (0.09, 0.09, 0.07), [IRONL], m=m, b=0.02)
    for sx in (-1, 1):
        with q.at(Rz(90 * sx)):
            for off, o in ((-1.19, -1), (-1.13, 1)):
                q.poly([(sx * y, off, z) for y, z in pr], WOODD[1], (0, o, 0))
    skull(q, T(0, f - 0.035, hz + 0.16) @ Matrix.Diagonal((1.0, 0.45, 1.0, 1.0)), 0.16, jaw=False)
    q.cb((0, f + 0.0, hz + 0.05), (0.44, 0.08, 0.3), [IROND], b=0.03)


@builder("furn-crate")
def _(K, h):
    p, q, (_x, hy, hz) = K["Body"], K["LeafLid"], hinge(h, "LeafLid")
    e = 0.84
    for i in range(4):
        with p.at(Rz(90 * i)):
            for k in range(3):
                p.cb((0, -e + 0.12, 0.36 + k * 0.50), (1.5, 0.10, 0.495), WOOD, b=0.035, var=0.1, grain=True)
            p.beam((-e + 0.09, -e + 0.09, 0), (-e + 0.09, -e + 0.09, 1.56), 0.2, 0.2, WOODL, up=V((0, 1, 0)), bev=0.04)
            p.rope_box((-e + 0.09, -e + 0.09, 1.2), (0, 0, 1), 0.2, 0.2, 2, up=V((0, 1, 0)), th=0.02, h=0.09)
            for z in (0.14, 1.46):
                p.cb((0, -e + 0.05, z), (1.36, 0.14, 0.2), WOODL, b=0.035)
            p.beam((-0.62, -e + 0.05, 0.28), (0.62, -e + 0.05, 1.32), 0.18, 0.10, WOODD, up=V((0, -1, 0)))
    p.cb((0, 0, 0.12), (1.4, 1.4, 0.14), WOODD, b=0.03)
    p.rock((0.05, 0, 0.2), (1.25, 1.2, 1.05), [LEATHER, SACKC], cut=0.12)
    p.cb((-0.15, -0.1, 1.2), (0.9, 0.7, 0.14), [RED], m=Rz(14), b=0.05)
    for k in range(4):
        q.cb((-0.63 + k * 0.42, 0.0 + (hy - e) / 2 + 0.02, hz + 0.055), (0.40, 1.66, 0.10), WOOD, b=0.035, var=0.1, grain=True)
    for y in (-0.58, 0.12):
        q.cb((0, y, hz + 0.135), (1.66, 0.2, 0.07), WOODL, b=0.02)
    q.cb((0, -0.24, hz + 0.165), (0.22, 1.2, 0.05), [IRON], b=0.015)
    studs(q, [(0, y, hz + 0.175) for y in (-0.6, -0.2, 0.2)], (0, 0, 1), 0.08)
    q.cb((0, -0.86, hz + 0.02), (0.3, 0.07, 0.26), [IROND], b=0.02)


@builder("furn-barrel")
def _(K, h):
    p, q, (_x, hy, hz) = K["Body"], K["LeafLid"], hinge(h, "LeafLid")
    n, top = 12, hz - 0.02
    prof = ((0.70, 0.0), (0.80, 0.5), (0.835, 1.08), (0.80, 1.68), (0.72, top))
    pt = lambda i, r, z: V((math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r, z))  # noqa: E731
    tn = [p.pick(WOOD, 0.13) for _ in range(n)]
    for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
        for i in range(n):
            o = pt(i + 0.5, 1, 0)
            p.poly([pt(i, r0, z0), pt(i + 1, r0, z0), pt(i + 1, r1, z1), pt(i, r1, z1)], tn[i], o)
            p.poly([pt(i, r0 - 0.09, z0), pt(i + 1, r0 - 0.09, z0), pt(i + 1, r1 - 0.09, z1), pt(i, r1 - 0.09, z1)], mul(tn[i], 0.6), -o)
    for i in range(n):
        p.poly([pt(i, 0.72, top), pt(i + 1, 0.72, top), pt(i + 1, 0.63, top), pt(i, 0.63, top)], mul(tn[i], 1.2), (0, 0, 1))
        p.slit(pt(i + 0.5, 0.80, 1.08), (0, 0, 1), pt(i + 3.5, 1, 0), pt(i + 0.5, 1, 0), 0.7, 0.05, mul(tn[i], 0.55)) if i % 2 else None
    p.poly([pt(i, 0.70, 0.0) for i in range(n)], WOODD[0], (0, 0, -1))
    p.poly([pt(i, 0.68, 1.75) for i in range(n)], mul(REDD, 0.8), (0, 0, 1))
    for k in range(5):
        p.rock(pt(k * 2.4, 0.34, 1.62), (0.42, 0.40, 0.42), [RED, REDL], cut=0.2)
    for z, r, c in ((0.34, 0.765, IRON), (0.80, 0.815, IRONL), (1.40, 0.815, IRONL), (1.86, 0.765, IRON)):
        p.band(T(0, 0, z), [(math.cos(TAU * i / n) * r, math.sin(TAU * i / n) * r) for i in range(n)], 1, th=0.05, h=0.17, col=c)
    r = 0.70
    q.loft([[pt(i + 0.5, r, hz) for i in range(n)], [pt(i + 0.5, r, hz + 0.1) for i in range(n)]], [WOODD[0], WOODL[0]])
    for k in range(4):
        x = -0.51 + k * 0.34
        q.cb((x, 0, hz + 0.115), (0.32, 2 * math.sqrt(r * r - (abs(x) + 0.12) ** 2), 0.07), WOODL, b=0.02, var=0.1)
    q.cb((0, 0.05, hz + 0.16), (1.2, 0.17, 0.05), [IRON], b=0.015)
    KIT.bone(q, (-0.17, -0.40, hz + 0.18), (0.17, -0.40, hz + 0.18), 0.035)


@builder("furn-drawers")
def _(K, h):
    p = K["Body"]
    for sx in (-1, 1):
        for y in (-0.52, 0.64):
            p.beam((sx * 1.23, y, 0), (sx * 1.23, y, 2.42), 0.27, 0.27, WOODD, up=V((0, 1, 0)), bev=0.05)
            for z in (0.18, 2.2):
                p.cb((sx * 1.23, y - 0.01, z), (0.33, 0.32, 0.17), [IRON], b=0.03)
        for i in range(2):
            p.cb((sx * 1.24, 0.06, 0.78 + i * 1.09), (0.11, 0.95, 1.07), WOOD, b=0.035, var=0.1)
    for i in range(3):
        p.cb((-0.76 + i * 0.76, 0.70, 1.32), (0.75, 0.10, 2.16), WOODD, b=0.03, var=0.1)
    for z in (0.22, 0.945, 1.63):
        p.cb((0, 0.02, z), (2.28, 1.25, 0.09), WOODL, b=0.02)
    p.cb((0, 0.645, 1.32), (2.28, 0.05, 2.12), WOODD, b=0.01)                     # backing: no light through the joints of the rear boards
    p.cb((0, 0.02, 2.345), (2.28, 1.25, 0.07), WOODD, b=0.015)                    # closed deck and front rail: no gap between the top drawer and the top
    p.cb((0, -0.655, 2.345), (2.2, 0.13, 0.07), WOODD, b=0.015)
    for i in range(3):
        p.cb((0, -0.51 + i * 0.52, 2.46), (2.76, 0.51, 0.17), WOOD, b=0.04, jit=0.01, var=0.1, grain=True)
    p.cb((0.1, 0.0, 2.55), (1.7, 1.2, 0.07), [RED], m=Rz(5), b=0.02)
    for sx in (-1, 1):
        p.cb((sx * 1.22, -0.6, 2.5), (0.3, 0.36, 0.17), [IRON], b=0.03)
    for nm, hh, c in (("LeafLow", 0.58, LEATHER), ("LeafMiddle", 0.56, RED), ("LeafTop", 0.60, LEATHER)):
        q, (_x, hy, hz) = K[nm], hinge(h, nm)
        for k in (-1, 1):
            q.cb((0, hy, hz + k * hh / 4), (2.14, 0.11, hh / 2 - 0.015), WOOD, b=0.03, var=0.12, grain=True)
        for sx in (-1, 1):
            q.cb((sx * 0.92, hy - 0.06, hz), (0.17, 0.05, hh - 0.04), [IRON], b=0.015)
            studs(q, [(sx * 0.92, hy - 0.08, hz + z) for z in (-0.17, 0.17)])
            q.cb((sx * 1.0, hy + 0.58, hz - 0.06), (0.07, 1.08, hh - 0.18), WOODD, b=0.02)
        q.cb((0, hy + 0.58, hz - hh / 2 + 0.07), (1.96, 1.08, 0.07), WOODD, b=0.02)
        q.cb((0, hy + 1.10, hz - 0.06), (1.96, 0.07, hh - 0.18), WOODD, b=0.02)
        q.rock((0.0, hy + 0.55, hz - hh / 2 + 0.1), (1.5, 0.8, hh * 0.62), [c, mul(c, 0.9)], cut=0.12)
        KIT.bone(q, (-0.24, hy - 0.13, hz), (0.24, hy - 0.13, hz), 0.05)
        for x in (-0.13, 0.13):
            q.cb((x, hy - 0.08, hz), (0.07, 0.12, 0.13), [ROPE], b=0.02)


# ================================================================ broken fortress gatehouse
@builder("rampart-gatehouse-broken")
def _(K, h):
    p, g, c = K["walls"], K["fire"], K["cloth"]
    rng = random.Random(8)
    KIT.fort_tower(p, -16.0, (0, 2), 69, inner=(2,))
    with p.at(T(16.0, 0, 0)):                                                  # right tower: stone body only
        p.cb((0, 0, 7.8), (15.2, 15.2, 15.4), [MORTAR], b=0.02)
        for f in (0, 2):
            with p.at(Rz(90 * f)):
                KIT.fort_face(p, -8, 8, -8.0, 71 + f, plinth=f == 0)
        p.beam((-8.4, -8.35, 14.4), (1.0, -8.55, 13.2), 1.0, 1.3, WOOD, end=CUT)
        KIT.fort_deck(p, -8, 8, -8, 8, 71)
        for x, y, z in ((-6.9, 6.9, 24.6), (6.9, 6.9, 21.4), (6.9, -6.9, 23.0)):
            p.beam((x, y, 16), (x, y, z - 1.2), 1.8, 1.8, CHAR, up=V((0, 1, 0)), bev=0.28)
            for k in range(3):
                a = TAU * k / 3 + x
                p.spike((x + math.cos(a) * 0.4, y + math.sin(a) * 0.4, z - 1.5), (x + math.cos(a) * 0.6, y + math.sin(a) * 0.6, z - 0.3 * k), 0.5, n=4, col=WOODL[0])
            p.rope_box((x, y, 18.6), (0, 0, 1), 1.8, 1.8, 3, up=V((0, 1, 0)), th=0.26, h=0.4)
    for sg in (-1, 1):
        with p.at(T(sg * 16, 0, 0) @ Rz(90 * sg)):
            KIT.fort_face(p, -8, 8, -8.0, 76 + sg, plinth=False)
        x0 = 6.0 if sg > 0 else -8.0
        for y, f in ((-8.4, 0), (8.0, 180)):                                   # passage piers and inner sides, as in the whole gatehouse
            with p.at(Rz(f)):
                xa = x0 if f == 0 else -x0 - 2.0
                masonry(p, xa, xa + 2.0, 0, 15.8, -abs(y), -abs(y) + 1.6, 5, (2.0, 2.2), STONED, seed=int(80 + y), jit=0.05, b=0.3, half=True)
        with p.at(T(sg * 8.0, 0, 0) @ Rz(-90 * sg)):
            masonry(p, -7.6, 7.6, 0, 13.8, -2.0, -0.4, 5, (3.0, 4.6), STONED, seed=90 + sg, jit=0.06, b=0.28, half=True)
    for y in (-8.3, 8.0):                                                      # arch ring, two stones fallen at the front
        for i in range(7):
            if y < 0 and i in (1, 2):
                continue
            a = math.pi * (i + 0.5) / 7
            p.cb((math.cos(a) * 7.0, y, max(11.6 + math.sin(a) * 4.0, 12.0)), (3.0, 1.9, 2.5), STONED if i % 2 else BASALT, m=Ry(90 - math.degrees(a)), b=0.32, jit=0.06)
    p.cb((0, 0, 15.1), (12.4, 15.6, 1.7), WOODD, b=0.05)
    for y in (-5.4, -1.8, 1.8, 5.4):
        p.beam((-6.2, y, 14.2), (6.2, y, 14.2), 0.9, 0.9, WOOD)
    KIT.fort_deck(p, -8, 8, -6.4, 8, 77)
    masonry(p, -24, 9.5, 16, 19.4, -8.1, -6.5, 1, (3.2, 4.6), STONED, seed=78, jit=0.07, b=0.3)
    masonry(p, 9.5, 19.0, 16, 18.0, -8.1, -6.5, 1, (2.0, 3.4), STONED, seed=79, jit=0.22, b=0.3)
    masonry(p, 19.0, 24, 16, 19.6, -8.1, -6.5, 1, (2.0, 2.6), STONED, seed=83, jit=0.12, b=0.3)
    for x, w, z in ((-5.2, 3.4, 21.2), (-2.0, 3.8, 23.4), (1.9, 3.6, 21.6), (5.4, 3.0, 20.4)):
        p.cb((x, -7.4, (19.2 + z) / 2), (w, 2.0, z - 19.2), STONED, b=0.36, jit=0.14)
    p.beam((-7.6, -7.6, 19.6), (4.4, -7.8, 19.2), 2.4, 0.9, WOOD, end=CUT)
    skull(p, T(-0.6, -9.6, 20.0) @ Ry(-9), 2.3, jaw=False, tusk=1.4)
    # one giant horn whole, the other snapped
    p.horn((-6.6, -8.8, 17.4), (-1.0, -0.35, 0.12), (0.42, 0.0, 1), 19.0, 2.1, segs=9, n=8, collar=True)
    p.horn((-4.6, -8.6, 21.4), (-0.7, -0.3, 0.6), (0.1, 0, 1), 7.4, 0.95, segs=6, collar=True)
    p.tube([(6.6, -8.8, 17.4), (8.8, -9.5, 17.8), (10.6, -9.9, 18.8), (11.4, -10.0, 19.8)], [2.1, 1.95, 1.7, 1.45], [mul(BONED, 0.9), BONED, BONE, BONE], 8)
    p.rope_round((7.6, -9.1, 17.6), (1, -0.33, 0.15), 2.1, 2, n=8, th=0.5, h=0.9)
    for k in range(4):
        p.spike((11.4 + 0.5 * math.cos(k * 1.6), -10.0, 19.8 + 0.6 * math.sin(k * 1.6)), (12.6, -10.1 + 0.5 * math.sin(k), 20.9 + 0.4 * (k % 2)), 0.6, n=4, col=BONE)
    p.beam((-20.2, -8.85, 15.0), (-12.6, -8.85, 15.0), 0.85, 0.85, WOODL, end=CUT)
    banner(c, T(-16.4, -9.05, 14.8), 6.0, 12.4, seed=79)
    with c.at(T(18.8, -8.9, 13.3) @ Ry(9)):
        banner(c, T(0, 0, 0), 3.4, 7.0, seed=31, emb=False)
    p.cb((-9.3, -9.6, 1.2), (3.0, 2.8, 2.4), STONED, b=0.35, jit=0.08, taper=0.85)
    KIT.bowl(p, g, (-9.3, -9.6, 2.3), 1.5, 1.4, 4.6, 5)
    # fallen grille, leaning on the left pier
    with p.at(T(-3.75, -6.9, 0.0) @ Ry(-7)):
        for x in (-1.2, 0.0, 1.2):
            p.beam((x, 0, 0.0), (x, 0, 8.2), 0.42, 0.42, [IROND], up=V((0, 1, 0)))
        for z in (1.6, 4.0, 6.4):
            p.beam((-1.6, -0.1, z), (1.6, -0.1, z), 0.42, 0.42, [IRON])
    for x, y, z, s in ((12.6, -9.8, 0, 3.0), (15.6, -10.4, 0, 3.6), (18.9, -9.9, 0, 3.2), (20.8, -11.0, 0, 2.2), (13.4, -12.8, 0, 2.4), (17.2, -13.1, 0, 2.4), (14.2, -9.6, 2.0, 2.3), (17.4, -9.8, 2.2, 2.2)):
        p.cb((x, y, z + s * 0.36), (s * 1.15, s, s * 0.76), STONED if rng.random() < 0.7 else BASALT, m=Rz(rng.uniform(0, 90)) @ Rx(rng.uniform(-9, 9)), b=0.34, jit=0.14)
    p.beam((11.8, -13.4, 0.5), (20.6, -11.6, 3.4), 1.1, 1.1, CHAR, end=mul(CUT, 0.6))
    arc(p, [(12.2, -11.4, 1.4), (14.8, -12.0, 2.6), (17.6, -12.2, 3.0), (20.2, -11.9, 2.2)], [1.2, 0.95, 0.6, 0.0], 8)


# ================================================================ mesh checks against the boxes
def tri_points(parts, step=0.9, box=None):
    """Sample points of all triangles; box = (x0, x1, y0, y1, z0, z1): only triangles that touch it."""
    for p in parts:
        for pts, _c in p.faces:
            for i in range(1, len(pts) - 1):
                a, b, c = pts[0], pts[i], pts[i + 1]
                if box and any(max(a[k], b[k], c[k]) < box[2 * k] or min(a[k], b[k], c[k]) > box[2 * k + 1] for k in range(3)):
                    continue
                n = max(1, math.ceil(max((b - a).length, (c - a).length, (c - b).length) / step))
                for u in range(n + 1):
                    for v in range(n + 1 - u):
                        yield p.name, a + (b - a) * (u / n) + (c - a) * (v / n)


def dist(b, q, ax):
    d = [q[i] - b.c[i] for i in range(3)]
    return math.sqrt(sum(max(0.0, abs(sum(d[i] * ax[k][i] for i in range(3))) - b.size[k] / 2) ** 2 for k in range(3)))


def mesh_checks(h, parts, tol=0.62):
    """Solid mesh within reach needs a box, boxes need a mesh, the doorway and the leaf sweep must be free."""
    msg, bs = [], [(b, b.axes()) for b in h["boxes"]]
    lad = [LAY.Box("ladder", LAY.b3(v["position"]), (v["size"][0], v["size"][2], v["size"][1])) for v in h["c"].get("ladders", [])]
    solid = [p for p in parts if p.name.split("-")[0] not in SOFT]
    worst = {}
    near = [(b, ax, V(b.c), sum(v * v for v in b.size) ** 0.5 / 2 + tol) for b, ax in bs + [(v, v.axes()) for v in lad]]
    for nm, q in tri_points(solid, 0.9, (-99, 99, -99, 99, 1.0, 8.2)):
        if 1.0 < q.z < 8.2:
            d = min((dist(b, q, ax) for b, ax, c, r in near if (q - c).length < r), default=9.9)
            if d > tol and d > worst.get(nm, (0,))[0]:
                worst[nm] = (d, tuple(round(v, 1) for v in q))
    msg += [f"{nm}: solid mesh {d:.2f} away from every box at {at}" for nm, (d, at) in worst.items()]
    bvh = bvh_of(parts)
    for b, ax in bs:
        if b.zspan()[0] > 9 or b.name in LAY.KEEP:
            continue
        far = 0.0
        for k in range(3):
            for sg in (-1, 1):
                u, v = [i for i in range(3) if i != k]
                for i in (-0.8, 0.0, 0.8):
                    for j in (-0.8, 0.0, 0.8):
                        q = V(b.c) + V(ax[k]) * sg * b.size[k] / 2 + V(ax[u]) * i * b.size[u] / 2 + V(ax[v]) * j * b.size[v] / 2
                        if 0.6 < q.z < 9 and k != 2:
                            far = max(far, (bvh.find_nearest(q)[0] - q).length)
        if far > 1.35:
            msg.append(f"box {b.name} at {tuple(round(v, 1) for v in b.c)} has an invisible face, mesh {far:.2f} away")
    lv = list(LAY.leaves_of(h))
    if h["kind"] == "house":
        a, b, z = h["hole"]
        y = h["walls"][2]
        vol = [V((x, yy, zz)) for x in (a + 0.02, b - 0.02) for yy in (y - 4, y + LAY.W_IN) for zz in (LAY.FLOOR + 0.08, z - 0.02)]
        quads = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
        hit = bvh.overlap(BVHTree.FromPolygons(vol, quads))
        for nm, q in tri_points(parts, 0.6, (a, b, y - 4, y + LAY.W_IN, LAY.FLOOR, z)):
            if a + 0.03 < q.x < b - 0.03 and y - 4 < q.y < y + LAY.W_IN and LAY.FLOOR + 0.1 < q.z < z - 0.03:
                msg.append(f"doorway: {nm} at {tuple(round(v, 2) for v in q)}")
                break
        del hit
    for op, lf, p, w, _ht, side in lv:
        K = Kit(1)
        key = lf["asset"][len(LAY.PREFIX):]
        if key not in BUILD:
            msg.append(f"no builder for {key}")
            continue
        BUILD[key](K, None)
        vs, fs = [], []
        for q in K.parts.values():
            for pts, _c in q.faces:
                if all(math.hypot(v.x, v.y) > 0.75 for v in pts):
                    fs.append(tuple(range(len(vs), len(vs) + len(pts))))
                    vs += pts
        for k in range(0, 21):
            m = T(*p) @ Rz(-side * op["openAngle"] * k / 20)
            hit = bvh.overlap(BVHTree.FromPolygons([m @ v for v in vs], fs))
            if hit:
                at = m @ vs[fs[hit[0][1]][0]]
                msg.append(f"{lf['name']} cuts the house at {op['openAngle'] * k / 20:g} degrees near {tuple(round(v, 1) for v in at)} ({len(hit)} pairs)")
                break
    return msg


def part_faces(p, o=(0, 0, 0), far=0.0, axis=None):
    """Points and faces of a part relative to o; faces closer than `far` to the hinge axis are left out."""
    vs, fs = [], []
    for pts, _c in p.faces:
        q = [v - V(o) for v in pts]
        if axis is None or all(math.hypot(*(v[a] for a in axis)) > far for v in q):
            fs.append(tuple(range(len(vs), len(vs) + len(q))))
            vs += q
    return vs, fs


def piece_checks(pc, parts, lo, hi):
    """Envelope, swing or slide of every leaf against the body, back swing."""
    w, ht, d = pc["size"]
    msg = []
    if lo[0] < -w / 2 - 0.03 or hi[0] > w / 2 + 0.03 or hi[1] > d / 2 + 0.03 or lo[1] < -d / 2 - 0.2 or lo[2] < -0.01 or hi[2] > ht + 0.03:
        msg.append(f"outside the envelope {pc['size']}: {[round(v, 2) for v in lo]} {[round(v, 2) for v in hi]}")
    if [p.name for p in parts] != ["Body"] + [lf["name"] for lf in pc["leaves"]]:
        msg.append(f"mesh names {[p.name for p in parts]}")
    body = BVHTree.FromPolygons(*part_faces(parts[0]))
    for lf in pc["leaves"]:
        o = LAY.b3(lf["hinge"])
        p = next(q for q in parts if q.name == lf["name"])
        slide = "slide" in lf
        vs, fs = part_faces(p, o, 0.0 if slide else 0.26, None if slide else (0, 1) if lf["axis"] == "y" else (1, 2))
        allv = part_faces(p, o)[0]
        for k in range(1, 11):
            a = pc["openAngle"] * k / 10
            m = T(o[0], o[1] - lf["slide"] * k / 10, o[2]) if slide else T(*o) @ (Rz(lf["sign"] * a) if lf["axis"] == "y" else Rx(-a))
            hit = body.overlap(BVHTree.FromPolygons([m @ v for v in vs], fs))
            if hit and not (slide and k < 10):
                msg.append(f"{lf['name']} cuts the body at {k * 10} % ({len(hit)} pairs near {tuple(round(v, 2) for v in m @ vs[fs[hit[0][1]][0]])})")
                break
        back = max((m @ v).y for v in allv) - d / 2
        if back > pc["backSwing"] + 0.03:
            msg.append(f"{lf['name']} reaches {back:.2f} behind the envelope, contract {pc['backSwing']}")
    return msg


def piece_boxes(pc, parts):
    out = []
    for p in parts:
        a = [min(v[i] for f in p.faces for v in f[0]) for i in range(3)]
        b = [max(v[i] for f in p.faces for v in f[0]) for i in range(3)]
        out.append(LAY.A(p.name, a[0], b[0], a[1], b[1], a[2], b[2]))
    return out


# ================================================================ output
def info(aid):
    """title, summary, category, tags, boxes, wanted bounds."""
    k = aid[len(LAY.PREFIX):]
    if k.startswith("house-"):
        h = LAY.houses()[k[6:]]
        return dict(title=h["title"], summary=h["summary"], cat="structure", tags=["building", "house" if h["kind"] == "house" else h["kind"], *(["enterable", "loot"] if h["kind"] == "house" else ["climbable", "loot"] if h["kind"] == "tower" else ["gate", "openable"])], boxes=h["boxes"], h=h,
                    pivot="middle of the plot on the ground, z = 0; front (door) = -Y", place={"ground": "flat ground inside an orc settlement", "maxSlopeDeg": 2, "clearanceStuds": 9, "goesWith": ["env-toyorc-campfire", "env-toyorc-palisade-straight", "env-toyorc-clan-banner"]})
    if k.startswith("door-"):
        w, ht, side, s = LAY.DOORS[k]
        return dict(title=k.replace("-", " "), summary=s, cat="prop", tags=["door", "openable"], boxes=[LAY.A("leaf", *sorted((0, side * w)), -0.35, 0.35, 0, ht)], h=None,
                    pivot="hinge line at the bottom of the leaf, middle of its thickness; outside = -Y; turns about the vertical", place={"ground": "only as a leaf of env-toyorc-house-*", "goesWith": [h["id"] for h in LAY.houses().values() if any(lf["asset"] == aid for op in h["c"]["openables"] for lf in op["leaves"])]})
    if k.startswith("furn-"):
        q = LAY.pieces()[k[5:]]
        return dict(title=f"orc {q['key']}", summary=q["summary"], cat="prop", tags=["furniture", "loot", "searchable", q["key"]], boxes=None, h=None, piece=q,
                    pivot="floor point under the middle of the piece; front = -Y; a leaf mesh has its pivot at its hinge", place={"ground": "floor of an orc house, back to a wall, free floor in front", "goesWith": [h["id"] for h in LAY.houses().values() if h["kind"] == "house"]})
    g = LAY.broken_gatehouse()
    return dict(title=g["title"], summary=g["summary"], cat="structure", tags=["rampart", "fortress", "gate", "ruin", "banner", "fire", "modular"], boxes=g["boxes"], h=None, gate=g, pivot=BASE.PIVOT,
                place={"ground": "flat ground or flattened rock plateau on the 16 stud grid", "maxSlopeDeg": 2, "goesWith": ["env-toyorc-rampart-straight", "env-toyorc-rampart-broken", "env-toyorc-rampart-tower", "env-toyorc-rampart-stairs"]})


def clean(face):
    """Drops double corners and faces without area (they arise where the porch roof meets the main roof)."""
    keep = [(v, c) for i, (v, c) in enumerate(zip(*face)) if (v - face[0][i - 1]).length > 4e-3]
    if len(keep) < 3:
        return None
    area = sum((((keep[i][0] - keep[0][0]).cross(keep[i + 1][0] - keep[0][0])) for i in range(1, len(keep) - 1)), V()).length / 2
    return ([v for v, _c in keep], [c for _v, c in keep]) if area > 2e-3 * min(1.0, max((a[0] - b[0]).length for a in keep for b in keep)) else None


def build(aid, replace):
    k, i = aid[len(LAY.PREFIX):], info(aid)
    K = Kit(sum(ord(c) * (n + 3) for n, c in enumerate(k)) % 9973)
    BUILD[k](K, i["h"] or i.get("piece") or i.get("gate"))
    piece = i.get("piece")
    parts = [p for p in K.parts.values() if p.faces] if piece else [q for p in K.parts.values() if p.faces for q in p.split()]
    for p in parts:
        p.faces = [([V((v.x, v.y, max(v.z, -0.1))) for v in pts], cols) for pts, cols in p.faces]       # slanted feet end just below the ground
        p.faces = [c for c in map(clean, p.faces) if c]
    lo = [min(v[a] for q in parts for f in q.faces for v in f[0]) for a in range(3)]
    hi = [max(v[a] for q in parts for f in q.faces for v in f[0]) for a in range(3)]
    msg = [f"mesh {q.name} has {q.tris()} triangles" for q in parts if q.tris() > LAY.MAX_TRIS]
    if i["h"]:
        h = i["h"]
        fp = h["c"]["footprint"]
        for a in (0, 1):
            if lo[a] < -fp[a] / 2 - 0.05 or hi[a] > fp[a] / 2 + 0.05:
                msg.append(f"{'xy'[a]} {lo[a]:.2f} to {hi[a]:.2f} leaves the footprint +-{fp[a] / 2:.2f}")
        if abs(hi[2] - h["height"]) > 0.25:
            msg.append(f"height {hi[2]:.2f}, layout {h['height']}")
        msg += mesh_checks(h, parts)
    elif k.startswith("door-"):
        w, ht, side, _s = LAY.DOORS[k]
        a, b = sorted((0, side * w))
        if lo[0] < a - 0.13 or hi[0] > b + 0.13 or lo[1] < -0.72 or hi[1] > 0.36 or lo[2] < -0.01 or hi[2] > ht + 0.01:
            msg.append(f"leaf bounds {[round(v, 2) for v in lo]} {[round(v, 2) for v in hi]}")
    elif piece:
        msg += piece_checks(piece, parts, lo, hi)
        i["boxes"] = piece_boxes(piece, parts)
    else:
        g = i["gate"]
        dims = (hi[0] - lo[0], hi[1] - lo[1], hi[2])
        msg += [f"{'xyz'[a]} {dims[a]:.1f}, layout {g['size'][a]}" for a in range(3) if abs(dims[a] - g["size"][a]) > 0.7]
        msg += mesh_checks(dict(boxes=g["boxes"], kind="module", c=dict(openables=[])), parts, 1.35)
    if msg:
        print("CHECK", aid, *msg, sep="\n   ")
        if not DRAFT:
            raise SystemExit(f"{aid}: {len(msg)} failed checks")
    b = L.Build(aid, "Toy Orc " + i["title"].title(), max_tris=LAY.MAX_TRIS * len(parts), xy_tol=30.0 * S,
                props={"eldoria_world": "orc", "eldoria_solid": False, "eldoria_ground_embed": 0.6 * S, "eldoria_kit": "toy orc buildings"})
    bvh = bvh_of(parts)
    hinge = {lf["name"]: LAY.b3(lf["hinge"]) for lf in piece["leaves"]} if piece else {}
    for q in parts:
        o = hinge.get(q.name, (0, 0, 0))
        b.module(q.name, [q.emit(b.a, bvh)], tuple(v * S for v in o), (1, 1, 1), "glow" if q.glow else "leaf" if q.name in hinge or q.name.startswith("leaf") else "body")
    for bx in i["boxes"]:
        b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], bx.name if piece else parts[0].name, (math.radians(bx.pitch), math.radians(bx.roll), math.radians(bx.yaw)))
    doc = "docs/TOY-ORC-BUILDINGS.md"
    rep = L.finalize(b, dict(description=i["summary"] + ".", generator=LAY.GEN, pivot=i["pivot"], max_triangles=LAY.MAX_TRIS,
                             notes=f"Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Contracts, mapping and review record: {doc}."), previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    n = len(parts)
    spec.update(maxTriangles=LAY.MAX_TRIS * n, maxTrianglesPerMesh=LAY.MAX_TRIS, budgetBasis=f"hard limit {LAY.MAX_TRIS} triangles per mesh x {n} meshes ({doc})", subcategory=i["cat"], realm="orc", group="toy orc buildings", textures=None, exportVertexColor=True)
    spec["collision"]["note"] = "boxes only, single source tools/gen/toy_orc_buildings_layout.py, Roblox data tools/studio/toy_orc_buildings_data.luau" if not piece else "one box per object from the mesh bounds; the visual meshes never collide"
    if i.get("gate"):
        spec["grid"] = {"cellStuds": BASE.CELL, "cells": [list(c) for c in i["gate"]["cells"]], "sockets": [dict(type=q[0], position=list(q[1:4]), directionDeg=q[4]) for q in i["gate"]["sockets"]]}
    if piece:
        spec["leaves"] = piece["leaves"]
    glow = [q.name for q in parts if q.glow]
    spec["colour"] = {"method": "flat palette colour per face x tint x ambient occlusion in the vertex colour attribute Col (sRGB), exported as COLOR_0 (Roblox reads COLOR_0 as sRGB)", "material": f"{FLAT} (white, no texture)", "glowMeshes": glow,
                      "glowNote": f"{GLOW}: white material, amber tones in the vertex colour; set the MeshPart material to Neon in Studio" if glow else None, "studioStatus": "not uploaded, not imported; vertex colour look in Studio not checked for this kit"}
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the owner's design sheets were used as private style reference only, nothing copied, traced or embedded)"
    spec["approval"] = "candidate - not uploaded, not imported, not placed, not walk-tested; no owner approval recorded"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    L.export_glb(L.REPO / "assets/export" / f"{aid}.glb", [o for o in b.a.collection.objects if o.type == "MESH"])
    if not DRAFT:
        sidecar(aid, i)
    print("TOYBUILD", aid, sum(q.tris() for q in parts), rep["dimensions_studs"], [(q.name, q.tris()) for q in parts])


def sidecar(aid, i):
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():                                                    # an existing one may carry hand-written notes
        return
    old = next(o for o, n, _t in LAY.mapping() if n == aid)
    how = "same pivot and gameplay contract, meant as a data-only swap" if "gate" not in i else "NOT a swap: other pivot, cells and walkway height, the place needs a new layout"
    data = {"id": aid, "summary": i["summary"] + ".", "category": i["cat"], "realms": ["orc"], "tags": sorted({"orc", "toy", *i["tags"]}), "ids": [], "placement": i["place"],
            "notes": f"Meant to replace {old} ({how}); the old files and uploads stay untouched. Pivot, front and collision: assets/specs/{aid}.json; doors, loot spots and boxes: tools/studio/toy_orc_buildings_data.luau; rules and review record: docs/TOY-ORC-BUILDINGS.md. "
                     "Built only: not uploaded, not imported, not placed, not walk-tested. No owner approval of the design is recorded."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(LAY.ids()))
        return
    names = [n if n.startswith(LAY.PREFIX) else LAY.PREFIX + n for n in argv[argv.index("--only") + 1].split(",")] if "--only" in argv else LAY.ids()
    failed = []
    for n in names:
        if n[len(LAY.PREFIX):] not in BUILD:
            failed.append(f"{n}: no builder")
            continue
        try:
            build(n, "--replace" in argv)
        except SystemExit as e:
            failed.append(str(e))
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
