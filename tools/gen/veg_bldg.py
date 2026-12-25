"""Vegetation that grows on and around buildings: climbers on walls, moss and grass along foundations, shrub rows against walls,
roof moss, weeds in stone bases. Wall pieces lie in the plane y = 0 (wall) and grow toward -Y (front); strips run along +X.
All pieces are modular lengths (about 4.5 m = 16 studs) so they can be tiled along walls. No collision."""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
import veg_plants as P
import veg_shrubs as SH
import veg_trim as T
from veg_lib import WHITE, hexlin, jit, leaf, ico, tube
from veg_realm import _spec

FRONT = V((0, -1, 0))


def shift_since(vm, n0, dx, dy):
    vm.bm.verts.ensure_lookup_table()
    for v in list(vm.bm.verts)[n0:]:
        v.co.x += dx
        v.co.y += dy


# ------------------------------------------------------------------ wall climbers
def render_climber(vm, lod, seed, W, H, nv, cell, tints, lsize, bark_tint, step=0.105, flowers=None, bare=0.0, base_cell="moss clover"):
    """Vines from the ground up a wall: nv main stems with side branches; leaf cards lie on the wall plane."""
    rnd = random.Random(seed)
    paths = []
    for v in range(nv):
        x0 = (v - (nv - 1) / 2) * (W / max(1, nv)) + rnd.uniform(-0.15, 0.15)
        h = H * rnd.uniform(0.7, 1.0)
        pts = []
        for k in range(11):
            t = k / 10
            pts.append(V((x0 + 0.25 * math.sin(t * 5.5 + v * 1.7) * (0.4 + t), -0.02 - 0.015 * math.sin(t * 9 + v), h * t)))
        paths.append((pts, 0.03))
        for b in range(2 if lod < 2 else 1):
            t0 = rnd.uniform(0.2, 0.65)
            i0 = int(t0 * 10)
            s = pts[i0]
            sgn = rnd.choice((-1, 1))
            L_ = H * rnd.uniform(0.25, 0.45)
            br = [V((s.x + sgn * L_ * 0.75 * k / 6 + 0.07 * math.sin(k * 2 + b), -0.02, s.z + L_ * 0.55 * k / 6)) for k in range(7)]
            paths.append((br, 0.018))
    for pts, r0 in paths:
        n = len(pts)
        if lod < 2:
            tube(vm, pts, [r0 * (1 - 0.6 * k / n) for k in range(n)], 4 if lod == 0 else 3, "bark dead", 1e9, bark_tint, None, tip=True)
        total = sum((pts[i + 1] - pts[i]).length for i in range(n - 1))
        cnt = max(2, int(total / (step * (1.0, 1.9, 3.5)[lod])))
        for k in range(cnt):
            t = (k + 0.5) / cnt
            f = t * (n - 1)
            i = min(int(f), n - 2)
            p = pts[i].lerp(pts[i + 1], f - i)
            if rnd.random() < bare:
                continue
            side = 1 if k % 2 else -1
            ang = rnd.uniform(-0.9, 0.9)
            ax = V((side * math.cos(ang), 0.0, math.sin(ang) * 0.9 + 0.15)).normalized()
            size = lsize * rnd.uniform(0.75, 1.2)
            tint = jit(rnd, tints[k % len(tints)], 0.12, rnd.uniform(0.75, 1.0))
            leaf(vm, p + V((0, -0.012, 0)), ax, FRONT, size, size * 0.85, cell, tint, None, 0.0, False, curl=0.05, droop=0.1, shape="diamond")
            if flowers and lod == 0 and p.z > 0.4 and k % flowers["every"] == 0:
                c = p + V((rnd.uniform(-0.05, 0.05), -0.08, rnd.uniform(-0.05, 0.05)))
                P.petal_ring(vm, c, 5, flowers["L"], flowers["L"] * 0.7, FRONT, 0.35, flowers["sw"], WHITE, rnd, 0.12)
    # ground tuft at the roots so the climber does not start from bare stone
    mnd = random.Random(seed + 9)
    for v in range(nv):
        x0 = paths[v * (3 if lod < 2 else 2)][0][0].x
        P.mound(vm, V((x0, -0.2, -0.02)), 0.34, 0.1, mnd, base_cell, (0, 0, 1, 1), jit(mnd, WHITE, 0.08, 0.95), 0, 0.15)


def render_curtain(vm, lod, seed, W, H, nstr, cell, tints, lsize, bark_tint):
    """Hanging strands from a ledge band down to the ground (castle walls, arches)."""
    rnd = random.Random(seed)
    top = [V((-W / 2 + W * k / 8, -0.03, H + 0.02 * math.sin(k * 2))) for k in range(9)]
    if lod < 2:
        tube(vm, top, [0.035] * 9, 4 if lod == 0 else 3, "bark dead", 1e9, bark_tint, None, tip=False)
    for s in range(nstr):
        x0 = -W / 2 + W * (s + 0.5) / nstr + rnd.uniform(-0.1, 0.1)
        pts = [V((x0 + 0.1 * math.sin(k * 0.9 + s), -0.03 - 0.02 * math.sin(k + s), H - H * k / 9)) for k in range(10)]
        for q in pts:
            q.z = max(0.0, q.z)
        if lod < 2:
            tube(vm, pts, [0.022 * (1 - 0.4 * k / 10) for k in range(10)], 4 if lod == 0 else 3, "bark dead", 1e9, bark_tint, None, tip=True)
        cnt = int(H / (0.16 * (1.0, 1.9, 3.5)[lod]))
        for k in range(cnt):
            t = (k + 0.5) / cnt
            f = t * 9
            i = min(int(f), 8)
            p = pts[i].lerp(pts[i + 1], f - i)
            if p.z < 0.3:
                continue
            side = 1 if k % 2 else -1
            ax = V((side * 0.55, 0.0, -0.8)).normalized()
            size = lsize * rnd.uniform(0.8, 1.2)
            leaf(vm, p + V((0, -0.012, 0)), ax, FRONT, size, size * 0.85, cell, jit(rnd, tints[k % len(tints)], 0.12, rnd.uniform(0.75, 1.0)), None, 0.0, False,
                 curl=0.05, droop=0.1, shape="diamond")


# ------------------------------------------------------------------ foundation strips
def render_moss_strip(vm, lod, seed, L_, cell, tint, creep=0.0, tufts=True):
    """Moss mounds along the foot of a wall, optionally creeping up the wall plane (creep = height in m)."""
    rnd = random.Random(seed)
    n = int(L_ / 0.36)
    for i in range(n):
        x = -L_ / 2 + L_ * (i + 0.5) / n + rnd.uniform(-0.1, 0.1)
        R = rnd.uniform(0.38, 0.65)
        P.mound(vm, V((x, -rnd.uniform(0.05, 0.4), -0.02)), R, rnd.uniform(0.09, 0.17), rnd, cell, (0, 0, 1, 1), jit(rnd, tint, 0.1, rnd.uniform(0.85, 1.0)),
                1 if lod == 0 else 0, 0.14)
    if creep > 0:
        for i in range(n):
            if lod == 2 and i % 2:
                continue
            x = -L_ / 2 + L_ * (i + 0.5) / n + rnd.uniform(-0.15, 0.15)
            hh = creep * rnd.uniform(0.5, 1.0)
            z = 0.3
            while z < hh:
                R = rnd.uniform(0.22, 0.38) * (1 - 0.5 * z / creep)
                z = max(z, R * 0.9)
                ico(vm, V((x + rnd.uniform(-0.08, 0.08), -0.025, z)), R, 0 if lod else 1, (1.0, 0.1, 0.85), 0.12, rnd.randrange(999), VL.planar_uv(cell, (0, 0, 1, 1)),
                    jit(rnd, tint, 0.1, rnd.uniform(0.85, 1.0)), ncen=V((x, 0.6, z)))
                z += R * 1.2
    if tufts and lod < 2:
        for i in range(n):
            x = -L_ / 2 + L_ * (i + 0.5) / n
            for j in range(3 if lod == 0 else 1):
                a = rnd.uniform(0, 6.28)
                P.blade(vm, V((x + rnd.uniform(-0.3, 0.3), -rnd.uniform(0.1, 0.35), 0.0)), V((math.cos(a), math.sin(a), 0)), rnd.uniform(0.12, 0.28), 0.04, rnd.uniform(0.2, 0.7),
                        jit(rnd, WHITE, 0.1, 0.9), "blade stem", P.BLADE_R, 2)


def render_grass_fringe(vm, lod, seed, L_, tint, weeds=True, dry=0.0):
    rnd = random.Random(seed)
    n = int(L_ / 0.2)
    for i in range(n):
        x = -L_ / 2 + L_ * (i + 0.5) / n + rnd.uniform(-0.1, 0.1)
        y0 = -rnd.uniform(0.02, 0.3)
        for j in range((7, 4, 2)[lod]):
            a = rnd.uniform(0, 6.28)
            h = rnd.uniform(0.18, 0.5) * (1 - 0.4 * dry)
            P.blade(vm, V((x + rnd.uniform(-0.12, 0.12), y0 + rnd.uniform(-0.05, 0.05), 0.0)), V((math.cos(a), math.sin(a), 0)), h, 0.045, rnd.uniform(0.2, 0.8),
                    jit(rnd, tint, 0.12, rnd.uniform(0.8, 1.0)), "blade stem", P.BLADE_R, 3)
    if weeds and lod < 2:
        for i in range(0, n, 3):
            x = -L_ / 2 + L_ * (i + 0.5) / n
            P.basal_leaves(vm, V((x, -0.12, 0.0)), 5, 0.3, rnd) if hasattr(P, "basal_leaves") else None


def render_shrub_row(vm, lod, seed, sheet_tints, bark="bark oak", fruit=False):
    """Three clipped foundation shrubs in a row against a wall."""
    for k in range(3):
        hp = dict(seed=seed + k * 7, stems=9, spread=1.4, h=1.0 + 0.15 * (k % 2), R=0.55, stem_r=0.04, cells=["leaf light", "leaf oak"], tints=sheet_tints,
                  nleaves=11, leaf_len=0.28, squash=0.8, bark=bark)
        n0 = len(vm.bm.verts)
        SH.render_bush(vm, hp, lod)
        shift_since(vm, n0, (k - 1) * 1.6, -0.75)


def render_roof_moss(vm, lod, seed, R, cell, tint, tufts):
    rnd = random.Random(seed)
    n = int(R * 4.5)
    for i in range(n):
        a = rnd.uniform(0, 6.28)
        d = R * 0.7 * math.sqrt(rnd.random())
        r = rnd.uniform(0.28, 0.55)
        P.mound(vm, V((math.cos(a) * d * 1.3, math.sin(a) * d * 0.8, 0.0)), r, rnd.uniform(0.1, 0.16), rnd, cell, (0, 0, 1, 1), jit(rnd, tint, 0.1, rnd.uniform(0.85, 1.0)),
                1 if lod == 0 else 0, 0.14)
    if tufts and lod < 2:
        for i in range(8 if lod == 0 else 3):
            a = rnd.uniform(0, 6.28)
            d = R * 0.6 * math.sqrt(rnd.random())
            b = V((math.cos(a) * d * 1.3, math.sin(a) * d * 0.8, 0.0))
            for j in range(4):
                aa = rnd.uniform(0, 6.28)
                P.blade(vm, b + V((rnd.uniform(-0.1, 0.1), rnd.uniform(-0.1, 0.1), 0)), V((math.cos(aa), math.sin(aa), 0)), rnd.uniform(0.15, 0.3), 0.04, rnd.uniform(0.2, 0.6),
                        jit(rnd, WHITE, 0.1, 0.9), "blade stem", P.BLADE_R, 2)


def render_wall_weeds(vm, lod, seed, L_, tint, flower_sw=None):
    """Weeds and small flowers pushing out at the foot of a stone wall or from cracks."""
    rnd = random.Random(seed)
    n = int(L_ / 0.4)
    for i in range(n):
        x = -L_ / 2 + L_ * (i + 0.5) / n + rnd.uniform(-0.1, 0.1)
        b = V((x, -rnd.uniform(0.03, 0.15), 0.0))
        for j in range((6, 3, 2)[lod]):
            a = rnd.uniform(0, 6.28)
            P.blade(vm, b + V((rnd.uniform(-0.05, 0.05), rnd.uniform(-0.04, 0.0), 0)), V((math.cos(a), math.sin(a) - 0.4, 0)), rnd.uniform(0.2, 0.55), 0.05, rnd.uniform(0.3, 0.9),
                    jit(rnd, tint, 0.14, rnd.uniform(0.75, 1.0)), "blade stem", P.BLADE_R, 3)
        if flower_sw is not None and lod == 0 and i % 3 == 1:
            top = b + V((0, -0.05, rnd.uniform(0.3, 0.5)))
            P.stem(vm, b, top, 0.008, 0.005, bend=V((0, -0.05, 0)), sides=3, segs=3, col=WHITE)
            P.petal_ring(vm, top, 6, 0.07, 0.05, V((0, -0.3, 1)).normalized(), 0.3, flower_sw, WHITE, rnd, 0.1)


# ------------------------------------------------------------------ registry
def registry():
    R = {}
    add = lambda s: R.__setitem__(s["id"], s)
    E = "env-veg-bldg-"
    G1, G2 = [hexlin("#9CB888"), hexlin("#B4CC96")], [hexlin("#7FA070"), hexlin("#9CB888")]
    add(_spec(E + "ivy-wall-a", "Ivy Wall Panel Large", "human", "base", lambda vm, lod: render_climber(vm, lod, 3101, 4.5, 4.5, 6, "leaf oak", G1, 0.26, hexlin("#A8906E")), 3600, 3101, 3.0, 0.1))
    add(_spec(E + "ivy-wall-b", "Ivy Tower Panel Tall", "human", "base", lambda vm, lod: render_climber(vm, lod, 3103, 3.0, 8.0, 5, "leaf oak", G2, 0.3, hexlin("#A8906E"), step=0.15), 3600, 3103, 3.0, 0.1))
    add(_spec(E + "rose-wall", "Climbing Rose Panel", "human", "base", lambda vm, lod: render_climber(vm, lod, 3105, 3.5, 3.5, 5, "leaf light", G1, 0.2, hexlin("#8A7A5E"), flowers=dict(every=7, L=0.09, sw=5)), 3600, 3105, 3.0, 0.1))
    add(_spec(E + "vine-curtain", "Hanging Vine Curtain", "human", "base", lambda vm, lod: render_curtain(vm, lod, 3107, 4.0, 4.0, 11, "leaf oak", G1, 0.24, hexlin("#A8906E")), 3000, 3107, 3.0, 0.1))
    add(_spec(E + "moss-strip-a", "Foundation Moss Strip", "human", "base", lambda vm, lod: render_moss_strip(vm, lod, 3111, 4.5, "moss clover", hexlin("#E8F4D0")), 2400, 3111, 3.0, 0.1))
    add(_spec(E + "moss-strip-b", "Foundation Moss Creeping Up the Wall", "human", "base", lambda vm, lod: render_moss_strip(vm, lod, 3113, 4.5, "moss clover", hexlin("#DCEBC4"), creep=1.3), 3200, 3113, 3.0, 0.1))
    add(_spec(E + "grass-fringe", "Foundation Grass Fringe", "human", "base", lambda vm, lod: render_grass_fringe(vm, lod, 3121, 4.5, WHITE), 3000, 3121, 3.0, 0.1))
    add(_spec(E + "shrub-row", "Foundation Shrub Row", "human", "base", lambda vm, lod: render_shrub_row(vm, lod, 3131, [WHITE, hexlin("#EAF6DC")]), 3800, 3131, 3.0, 0.1))
    add(_spec(E + "roof-moss-a", "Roof Moss Patch A", "human", "base", lambda vm, lod: render_roof_moss(vm, lod, 3141, 1.4, "moss clover", hexlin("#E8F4D0"), True), 1800, 3141, 3.0, 0.05))
    add(_spec(E + "roof-moss-b", "Roof Moss Patch B", "human", "base", lambda vm, lod: render_roof_moss(vm, lod, 3143, 2.2, "moss clover", hexlin("#DCEBC4"), False), 1800, 3143, 3.0, 0.05))
    add(_spec(E + "wall-weeds", "Wall Foot Weeds", "human", "base", lambda vm, lod: render_wall_weeds(vm, lod, 3151, 4.5, WHITE, 0), 3000, 3151, 3.0, 0.1))
    # elves (lumen sheet)
    LU = [hexlin("#A8E0C8"), hexlin("#C8F0D8")]
    add(_spec(E + "starvine-wall-large", "Starlight Vine Wall Panel Large", "elf", "lumen", lambda vm, lod: render_climber(vm, lod, 3201, 4.5, 4.5, 6, "leaf oak", LU, 0.26, hexlin("#B8C8D8"),
             flowers=dict(every=9, L=0.08, sw=0)), 3600, 3201, 3.0, 0.1))
    add(_spec(E + "moss-strip-elf", "Foundation Glow Moss Strip", "elf", "lumen", lambda vm, lod: render_moss_strip(vm, lod, 3211, 4.5, "moss clover", hexlin("#BFF0D8"), creep=1.0), 3200, 3211, 3.0, 0.1))
    # dwarves (frost sheet)
    FR = [hexlin("#B8CCB8"), hexlin("#C8D8C8")]
    add(_spec(E + "frost-creeper-wall", "Frost Creeper Wall Panel", "dwarf", "frost", lambda vm, lod: render_climber(vm, lod, 3301, 4.5, 4.0, 5, "leaf light", FR, 0.2, hexlin("#8A8A90"), bare=0.25), 3000, 3301, 3.0, 0.1))
    add(_spec(E + "frost-moss-strip", "Foundation Frost Lichen Strip", "dwarf", "frost", lambda vm, lod: render_moss_strip(vm, lod, 3311, 4.5, "moss clover", hexlin("#C8D8CC"), creep=0.8, tufts=False), 3000, 3311, 3.0, 0.1))
    # orcs (ash sheet)
    AS = [hexlin("#8A7A66"), hexlin("#A89478")]
    add(_spec(E + "ash-creeper-wall", "Ash Creeper Wall Panel", "orc", "ash", lambda vm, lod: render_climber(vm, lod, 3401, 4.5, 4.0, 5, "leaf oak", AS, 0.2, hexlin("#4A4644"), bare=0.5), 2600, 3401, 3.0, 0.1))
    add(_spec(E + "ash-weeds-strip", "Foundation Dry Weeds", "orc", "ash", lambda vm, lod: render_grass_fringe(vm, lod, 3421, 4.5, hexlin("#B8A890"), weeds=False, dry=1.0), 2600, 3421, 3.0, 0.1))
    return R
