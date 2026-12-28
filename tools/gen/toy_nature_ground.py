"""Toy ground tiles (env-toy-*): grass, dirt path, flagstone and the further paving/edge/kerb pieces on the 8 x 8 stud grid.

  mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
      --python tools/gen/toy_nature_ground.py -- [--only id,id] [--list] [--sidecars-only]
Shared helpers: toy_common.py. Tiles are 8 x 8 studs, seamless on the grid, rotate in 90 degree steps.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_common import *  # noqa: E402,F401,F403

GENERATOR = "tools/gen/toy_nature_ground.py"
REALMS = []



def build_grass_tile(rng):
    p = Part()
    patch = ["#6A9E3A", "#70A43F", "#659837"]            # muted olive greens, 2 x 2 stud patches
    h = Vector((0, 0, THICK / 2))
    a = TILE / 2
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, 0.32), (ax, ay, 0.32)], SOIL_SIDE, h)
        p.poly([(ax, ay, 0.32), (bx, by, 0.32), (bx, by, THICK), (ax, ay, THICK)], "#5F9435", h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#3B2A1C", h)
    pc = [[rng.choice(patch) for _ in range(4)] for _ in range(4)]
    for i in range(8):
        for j in range(8):
            x0, y0 = -a + i, -a + j
            p.poly([(x0, y0, THICK), (x0 + 1, y0, THICK), (x0 + 1, y0 + 1, THICK), (x0, y0 + 1, THICK)], pc[i // 2][j // 2], h, tint=rng.uniform(0.985, 1.015))
    return p


def build_dirt_tile(rng):
    p = Part()
    browns = ["#A5774F", "#9E7049", "#AA7C54", "#9A6C47", "#A27350"]
    h = Vector((0, 0, THICK / 2))
    a = TILE / 2
    for (ax, ay, bx, by) in ((-a, -a, a, -a), (a, -a, a, a), (a, a, -a, a), (-a, a, -a, -a)):
        p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, THICK), (ax, ay, THICK)], "#7A5238", h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#3B2A1C", h)
    for i in range(8):
        for j in range(8):
            x0, y0 = -a + i, -a + j
            p.poly([(x0, y0, THICK), (x0 + 1, y0, THICK), (x0 + 1, y0 + 1, THICK), (x0, y0 + 1, THICK)], rng.choice(browns), h, tint=rng.uniform(0.97, 1.03))
    z = THICK + 0.03
    stones = [(-2.2, 1.9), (2.6, -2.8), (0.5, 3.0), (-2.9, -2.2), (1.6, 0.6)]
    placed = list(stones)
    n = 0
    for k in range(400):                                  # fine speckle: many small flecks, none overlapping
        if n >= 56:
            break
        x, y = rng.uniform(-a + 0.4, a - 0.4), rng.uniform(-a + 0.4, a - 0.4)
        if any((x - qx) ** 2 + (y - qy) ** 2 < 0.36 for qx, qy in placed):
            continue
        placed.append((x, y))
        n += 1
        w, d = rng.uniform(0.14, 0.36), rng.uniform(0.14, 0.3)
        c = rng.choice(["#BC9068", "#B28560", "#8A5C3E", "#926244"])
        p.poly(rect(x, y, z, w / 2, d / 2, rng.uniform(0, math.pi)), c, h, tint=1.0)
    for x, y in stones:                                   # small grey stones
        block(p, x, y, THICK, rng.uniform(0.4, 0.7), rng.uniform(0.3, 0.5), 0.14, ("#8F8C86", "#AEABA4", "#5F5C57"), rng, taper=0.9, yaw_deg=40, jit=0.0, tint=1.0)
    return p


def build_flagstone(rng):
    p = Part()
    slab_h = 0.40
    a = TILE / 2
    slab(p, slab_h, ("#6E6A64", "#7E7A73", "#3A3835"))
    rows = [(0.0, 1.5, [3.1, 5.9]), (1.5, 2.7, [1.2, 4.6, 6.9]), (2.7, 4.4, [3.6, 6.3]), (4.4, 5.5, [2.0, 5.1]), (5.5, 7.0, [2.9, 4.9, 7.1]), (7.0, 8.0, [3.9])]
    gap = 0.14
    greys = ["#9A968E", "#A39F96", "#8E8A83", "#AAA59B", "#938F88", "#9C9790", "#A8A096"]
    for (y0, y1, cuts) in rows:
        xs = [0.0] + cuts + [TILE]
        for k in range(len(xs) - 1):
            x0, x1 = xs[k], xs[k + 1]
            bx0, bx1 = x0 + gap / 2 - a, x1 - gap / 2 - a
            by0, by1 = y0 + gap / 2 - a, y1 - gap / 2 - a
            c = rng.choice(greys)
            t = rng.uniform(0.94, 1.07)
            j = lambda: rng.uniform(-0.1, 0.1)
            ins = 0.12
            bot = [Vector(v) for v in ((bx0, by0, slab_h), (bx1, by0, slab_h), (bx1, by1, slab_h), (bx0, by1, slab_h))]
            top = [Vector(v) for v in ((bx0 + ins + abs(j()), by0 + ins + abs(j()), THICK), (bx1 - ins - abs(j()), by0 + ins + abs(j()), THICK),
                                       (bx1 - ins - abs(j()), by1 - ins - abs(j()), THICK + j() * 0.2), (bx0 + ins + abs(j()), by1 - ins - abs(j()), THICK))]
            hh = Vector(((bx0 + bx1) / 2, (by0 + by1) / 2, (slab_h + THICK) / 2))
            p.solid(bot, top, (c, c, c), hint=hh, tint=t, caps=False)
            p.poly(top, c, hh, tint=t * 1.05)
    return p



def paving(p, rng, rows, greys, slab_cols, slab_h, ins=0.12, gap=0.14, lift=0.2):
    """Paving pieces in rows [(y0, y1, [x cuts])] on the 8-stud tile (0..8), each piece a bevelled block on a dark mortar slab."""
    a = TILE / 2
    slab(p, slab_h, slab_cols)
    for (y0, y1, cuts) in rows:
        xs = [0.0] + cuts + [TILE]
        for k in range(len(xs) - 1):
            bx0, bx1 = xs[k] + gap / 2 - a, xs[k + 1] - gap / 2 - a
            by0, by1 = y0 + gap / 2 - a, y1 - gap / 2 - a
            c = rng.choice(greys)
            t = rng.uniform(0.94, 1.07)
            j = lambda: rng.uniform(-0.08, 0.08)
            bot = [Vector(v) for v in ((bx0, by0, slab_h), (bx1, by0, slab_h), (bx1, by1, slab_h), (bx0, by1, slab_h))]
            top = [Vector(v) for v in ((bx0 + ins + abs(j()), by0 + ins + abs(j()), THICK), (bx1 - ins - abs(j()), by0 + ins + abs(j()), THICK),
                                       (bx1 - ins - abs(j()), by1 - ins - abs(j()), THICK + j() * lift), (bx0 + ins + abs(j()), by1 - ins - abs(j()), THICK))]
            hh = Vector(((bx0 + bx1) / 2, (by0 + by1) / 2, (slab_h + THICK) / 2))
            p.solid(bot, top, (c, c, c), hint=hh, tint=t, caps=False)
            p.poly(top, c, hh, tint=t * 1.05)


def build_cobble(rng):
    """Round-ish cobbles: five rows of 1.6 stud stones, odd rows shifted by half a stone (halves across the tile edge join seamlessly)."""
    p = Part()
    rows = []
    for r in range(5):
        cuts = [0.8 + 1.6 * k for k in range(5)] if r % 2 else [1.6 * (k + 1) for k in range(4)]
        rows.append((1.6 * r, 1.6 * (r + 1), cuts))
    paving(p, rng, rows, ["#8E8A83", "#9A968E", "#A39F96", "#857F78", "#948F86", "#A8A096"], ("#4A4540", "#5A554F", "#2E2B28"), 0.34, ins=0.2, gap=0.2, lift=0.5)
    return p


def build_slab(rng):
    """Large square paving slabs (4 x 4 studs, second row shifted by 2) with a few hairline cracks."""
    p = Part()
    rows = [(0.0, 4.0, [4.0]), (4.0, 8.0, [2.0, 6.0])]
    paving(p, rng, rows, ["#A7A39B", "#B0ABA2", "#9E9A92", "#B4AFA6"], ("#55504A", "#6A655E", "#2E2B28"), 0.38, ins=0.16, gap=0.2, lift=0.3)
    for (x, y, ang, ln) in ((-2.2, 1.6, 0.5, 1.2), (2.4, -2.4, 2.1, 1.0), (-0.9, -2.6, 1.2, 0.8), (1.5, 2.6, 0.2, 1.0)):
        c, s = math.cos(ang), math.sin(ang)
        z = THICK + 0.012
        p.poly([(x - c * ln / 2 - s * 0.04, y - s * ln / 2 + c * 0.04, z), (x + c * ln / 2 - s * 0.04, y + s * ln / 2 + c * 0.04, z),
                (x + c * ln / 2 + s * 0.04, y + s * ln / 2 - c * 0.04, z), (x - c * ln / 2 + s * 0.04, y - s * ln / 2 - c * 0.04, z)], "#5F5B55", Vector((x, y, 0)))
    return p


def build_kerb(rng):
    """8 stud kerb along x: three chunky stones, 1.4 wide and 1.0 tall, on the 8-stud grid (the tile's centre line)."""
    p = Part()
    greys = ["#B0ABA2", "#A39F96", "#BAB5AB"]
    xs = [-4.0, -1.35, 1.35, 4.0]
    for k in range(3):
        x0, x1 = xs[k] + 0.07, xs[k + 1] - 0.07
        c = greys[k]
        t = rng.uniform(0.96, 1.05)
        bot = [Vector(v) for v in ((x0, -0.7, 0.0), (x1, -0.7, 0.0), (x1, 0.7, 0.0), (x0, 0.7, 0.0))]
        top = [Vector(v) for v in ((x0 + 0.12, -0.55, 1.0), (x1 - 0.12, -0.55, 1.0 + rng.uniform(-0.03, 0.03)), (x1 - 0.12, 0.55, 1.0), (x0 + 0.12, 0.55, 1.0))]
        p.solid(bot, top, (c, "#C8C3B8", "#6A6761"), tint=t)
    return p


# --- dirt-to-grass edge tiles: an 8 x 8 cell map (i along x, j along y, Blender axes); border cells follow the straight-tile rule so tiles join
def edge_tile(rng, grass_cells, stones):
    p = Part()
    h = Vector((0, 0, THICK / 2))
    a = TILE / 2
    cell = lambda i, j: "G" if (i, j) in grass_cells else "D"
    for i in range(8):
        for j in range(8):
            x0, y0 = -a + i, -a + j
            if cell(i, j) == "G":
                c = GRASS_PATCH[(i // 2 * 3 + j // 2 * 5 + rng.randint(0, 2)) % 3]
                t = rng.uniform(0.985, 1.015)
            else:
                c = rng.choice(DIRT_BROWNS)
                t = rng.uniform(0.97, 1.03)
            p.poly([(x0, y0, THICK), (x0 + 1, y0, THICK), (x0 + 1, y0 + 1, THICK), (x0, y0 + 1, THICK)], c, h, tint=t)
            for (di, dj, edge) in ((0, -1, j == 0), (1, 0, i == 7), (0, 1, j == 7), (-1, 0, i == 0)):
                if not edge:
                    continue
                px = [(x0, y0), (x0 + 1, y0), (x0 + 1, y0 + 1), (x0, y0 + 1)]
                s0, s1 = {(0, -1): (0, 1), (1, 0): (1, 2), (0, 1): (2, 3), (-1, 0): (3, 0)}[(di, dj)]
                (ax, ay), (bx, by) = px[s0], px[s1]
                if cell(i, j) == "G":                        # same rim as the grass tile: soil, then a green lip
                    p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, 0.32), (ax, ay, 0.32)], SOIL_SIDE, h)
                    p.poly([(ax, ay, 0.32), (bx, by, 0.32), (bx, by, THICK), (ax, ay, THICK)], "#5F9435", h)
                else:                                        # same rim as the dirt tile
                    p.poly([(ax, ay, 0), (bx, by, 0), (bx, by, THICK), (ax, ay, THICK)], DIRT_SIDE, h)
    p.poly([(-a, -a, 0), (a, -a, 0), (a, a, 0), (-a, a, 0)], "#3B2A1C", h)
    z = THICK + 0.03
    placed = list(stones)
    n = 0
    for _ in range(300):                                     # speckle on interior dirt cells only (never on the border)
        if n >= 18:
            break
        i, j = rng.randint(1, 6), rng.randint(1, 6)
        if cell(i, j) != "D":
            continue
        x, y = -a + i + rng.uniform(0.25, 0.75), -a + j + rng.uniform(0.25, 0.75)
        if any((x - qx) ** 2 + (y - qy) ** 2 < 0.36 for qx, qy in placed):
            continue
        placed.append((x, y))
        n += 1
        w, d = rng.uniform(0.14, 0.36), rng.uniform(0.14, 0.3)
        p.poly(rect(x, y, z, w / 2, d / 2, rng.uniform(0, math.pi)), rng.choice(["#BC9068", "#B28560", "#8A5C3E", "#926244"]), h, tint=1.0)
    for x, y in stones:
        if cell(int(x + a), int(y + a)) == "D":
            block(p, x, y, THICK, rng.uniform(0.4, 0.6), rng.uniform(0.3, 0.45), 0.14, ("#8F8C86", "#AEABA4", "#5F5C57"), rng, taper=0.9, yaw_deg=40, jit=0.0, tint=1.0)
    return p


def _straight_cells():
    g = {(i, j) for i in range(8) for j in range(4, 8)}
    g -= {(4, 4), (5, 4), (1, 4)}                  # dirt bumps into the grass (interior cells only)
    g |= {(2, 3), (3, 3), (6, 3)}                  # grass notches into the dirt
    return g


def _inner_cells():
    g = {(i, j) for i in range(4, 8) for j in range(4, 8)}
    g -= {(4, 4)}
    g |= {(3, 5), (5, 3)}
    return g


def _outer_cells():
    d = {(i, j) for i in range(4) for j in range(4)} | {(4, 2), (2, 4)}
    d -= {(3, 3), (1, 3)}
    return {(i, j) for i in range(8) for j in range(8)} - d


def build_edge_straight(rng):
    return edge_tile(rng, _straight_cells(), [(-2.2, -2.6), (2.5, -1.6)])


def build_edge_inner(rng):
    return edge_tile(rng, _inner_cells(), [(-2.4, -1.4), (0.2, -2.8), (-2.6, 2.4)])


def build_edge_outer(rng):
    return edge_tile(rng, _outer_cells(), [(-2.5, -2.4), (-1.6, -0.6)])


ASSETS = {
    "env-toy-paving-flagstone": dict(fn=build_flagstone, reviewed="2026-12-27", seed=107, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                     summary="Toy flagstone paving tile: 8 x 8 studs, 0.5 thick, six rows of warm grey flagstones with mortar joints, seamless on the 8-stud grid.",
                                     tags=["toy", "ground", "tile", "paving", "flagstone", "path"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-grass", "env-toy-ground-dirt-path"], density=None),
    "env-toy-ground-dirt-path": dict(fn=build_dirt_tile, reviewed="2026-12-27", seed=108, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                     summary="Toy dirt path tile: 8 x 8 studs, 0.5 thick, speckled brown earth with a few grey pebbles, seamless on the 8-stud grid.",
                                     tags=["toy", "ground", "tile", "dirt", "path"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-grass", "env-toy-paving-flagstone"], density=None),
    "env-toy-ground-grass": dict(fn=build_grass_tile, reviewed="2026-12-27", seed=109, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                 summary="Toy grass ground tile: 8 x 8 studs, 0.5 thick, patchwork of bright greens with a soil rim, seamless on the 8-stud grid.",
                                 tags=["toy", "ground", "tile", "grass", "meadow"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-grass-tuft-a", "env-toy-flower-white-a"], density=None),
    "env-toy-paving-cobble": dict(fn=build_cobble, reviewed="2026-12-27", seed=124, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                  summary="Toy cobble paving tile: 8 x 8 studs, 0.5 thick, five staggered rows of 1.6 stud rounded cobbles on dark mortar, seamless on the 8-stud grid.",
                                  tags=["toy", "ground", "tile", "paving", "cobble", "path", "village"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-kerb-stone", "env-toy-ground-grass"], density=None),
    "env-toy-paving-stone-slab": dict(fn=build_slab, reviewed="2026-12-27", seed=125, cat="terrain", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                      summary="Toy stone slab paving tile: 8 x 8 studs, 0.5 thick, large 4 x 4 stud bevelled slabs in light grey with hairline cracks, seamless on the 8-stud grid.",
                                      tags=["toy", "ground", "tile", "paving", "slab", "plaza", "castle"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-kerb-stone", "env-toy-ground-grass"], density=None),
    "env-toy-kerb-stone": dict(fn=build_kerb, reviewed="2026-12-27", seed=126, cat="terrain", kind="kerb", tris=150, collision=("Box", "kerb", [8.0, 1.4, 1.0], [0, 0, 0.5]),
                               summary="Toy kerb stone: 8 stud long raised edging of three chunky light grey stones, 1.4 wide and 1.0 tall, runs along x on the 8-stud grid.",
                               tags=["toy", "ground", "kerb", "edging", "path", "village"], ground="flat; along path and paving edges on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-paving-cobble", "env-toy-ground-grass", "env-toy-hedge-straight"], density=None),
    "env-toy-ground-edge-straight": dict(fn=build_edge_straight, reviewed="2026-12-27", seed=127, cat="terrain", kind="edge", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                         summary="Toy ground edge, straight: 8 x 8 studs, dirt in the -Y half and grass in the +Y half with a stepped blocky border; the -Y edge matches the dirt tile and the +Y edge the grass tile, seamless along x.",
                                         tags=["toy", "ground", "tile", "edge", "transition", "dirt", "grass"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-dirt-path", "env-toy-ground-grass", "env-toy-ground-edge-outer-corner"], density=None),
    "env-toy-ground-edge-outer-corner": dict(fn=build_edge_outer, reviewed="2026-12-27", seed=128, cat="terrain", kind="edge", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                             summary="Toy ground edge, outer corner: 8 x 8 studs, dirt only in the -X/-Y quadrant (convex dirt corner), grass elsewhere; the -X and -Y edges continue straight edge tiles, +X and +Y match the grass tile.",
                                             tags=["toy", "ground", "tile", "edge", "transition", "corner", "dirt", "grass"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-edge-straight", "env-toy-ground-grass"], density=None),
    "env-toy-ground-edge-inner-corner": dict(fn=build_edge_inner, reviewed="2026-12-27", seed=129, cat="terrain", kind="edge", tris=400, collision=("Box", "tile", [8.0, 8.0, 0.5], [0, 0, 0.25]),
                                             summary="Toy ground edge, inner corner: 8 x 8 studs, dirt everywhere except a grass quadrant in +X/+Y (concave corner); the -X and -Y edges match the dirt tile, +X and +Y continue straight edge tiles.",
                                             tags=["toy", "ground", "tile", "edge", "transition", "corner", "dirt", "grass"], ground="flat; tile on the 8-stud grid", slope=10, spacing=8, with_=["env-toy-ground-edge-straight", "env-toy-ground-dirt-path"], density=None),
}


apply_records(ASSETS)


if __name__ == "__main__":
    run_main(ASSETS, GENERATOR, REALMS)
