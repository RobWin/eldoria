"""Vegetation kit, war damage set: what is left of a village or forest after an attack and fire. Stumps, snapped trunks,
fallen logs, ash and trampled ground, burnt crop rows and hedges for humans (ash sheet), dwarves (frost sheet: sooty
mountain wood in snow) and elves (lumen sheet: pale, dying silver wood). Geometry only; the look comes from the sheet."""
from __future__ import annotations

import math
import random

from mathutils import Vector as V

import veg_lib as VL
import veg_plants as P
import veg_trees as TR
import veg_shrubs as SH
from veg_lib import WHITE, hexlin, jit, tube
import veg_trim as T
from veg_realm import _spec

W = WHITE


def render_broken(vm, p, lod):
    """Trunk with a torn top: splinters of different heights, optional broken limb stubs and a few exposed roots."""
    rnd = random.Random(p["seed"])
    BK = p.get("bark", "bark dead")
    H, r0 = p["h"], p["tr0"]
    bcol = hexlin(p.get("tint", "#FFFFFF"))
    ao = VL.ao_by_height(H * 1.2, 0.45, 1.0)
    sides = (9, 6, 4)[lod]
    pts, rad = [], []
    n = 7
    for i in range(n):
        t = i / (n - 1)
        pts.append(V((p.get("lean", 0.0) * t * t * H * 0.15 + math.sin(t * 5 + p["seed"]) * 0.05 * H * t, math.cos(t * 4 + p["seed"]) * 0.04 * H * t, H * t)))
        r = r0 * (1 - 0.32 * t) * (1.0 + 0.8 * math.exp(-H * t / 0.7))
        rad.append(r * (1.0 + 0.1 * math.sin(t * 15 + p["seed"])))
    tube(vm, pts, rad, sides, BK, 2.6, bcol, ao, tip=True)
    top, rt = pts[-1], rad[-1]
    for i in range(p.get("splinters", 5) if lod < 2 else 3):
        a = 6.283 * i / max(1, p.get("splinters", 5)) + rnd.uniform(-0.3, 0.3)
        d = V((math.cos(a), math.sin(a), 0))
        ln = rnd.uniform(0.25, 0.9) * min(H * 0.6, 1.6) * (1.3 if i % 2 else 0.8)
        q = [top + d * (rt * 0.55) - V((0, 0, 0.1)), top + d * (rt * 0.7) + V((0, 0, ln * 0.5)), top + d * (rt * (0.45 + 0.2 * rnd.random())) + V((0, 0, ln))]
        tube(vm, q, [rt * 0.4, rt * 0.28, 0.02], max(3, sides - 4), BK, 2.0, bcol, ao, tip=True)
    if lod < 2:
        for i in range(p.get("stubs", 0)):
            t = 0.35 + 0.5 * (i + 1) / (p.get("stubs", 1) + 1)
            f = t * (n - 1)
            j = min(int(f), n - 2)
            base = pts[j].lerp(pts[j + 1], f - j)
            a = i * 2.4 + p["seed"]
            d = V((math.cos(a), math.sin(a), 0.45)).normalized()
            ln = rnd.uniform(0.5, 1.1)
            tube(vm, [base, base + d * (ln * 0.5), base + d * ln], [rt * 0.55, rt * 0.4, 0.04], max(3, sides - 3), BK, 2.0, bcol, ao, tip=True)
        for i in range(p.get("roots", 6)):
            ang = 6.283 * i / p.get("roots", 6) + rnd.uniform(-0.2, 0.2)
            d = V((math.cos(ang), math.sin(ang), 0))
            tube(vm, [d * (r0 * 0.4) + V((0, 0, 0.5)), d * (r0 * 1.1) + V((0, 0, 0.15)), d * (r0 * rnd.uniform(1.8, 2.4)) + V((0, 0, -0.08))],
                 [r0 * 0.5, r0 * 0.35, max(0.08, r0 * 0.15)], max(4, sides - 3), BK, 2.4, bcol, ao)


def broken_collide(p):
    def f(b):
        pts = []
        for z, k in ((0.0, 1.45), (p["h"] * 0.5, 0.95), (p["h"], 0.7)):
            r = p["tr0"] * k
            pts += [(r * math.cos(2 * math.pi * i / 8), r * math.sin(2 * math.pi * i / 8), z) for i in range(8)]
        b.col_hull("trunk", pts, "mesh")
    return f


def render_log(vm, p, lod):
    """Fallen trunk lying on the ground: broken ends, limb stubs, a moss/litter bed under it."""
    rnd = random.Random(p["seed"])
    BK = p.get("bark", "bark dead")
    L, r = p["len"], p["r"]
    bcol = hexlin(p.get("tint", "#FFFFFF"))
    sides = (9, 6, 4)[lod]
    n = 6
    pts, rad = [], []
    for i in range(n):
        t = i / (n - 1)
        pts.append(V((-L / 2 + L * t, math.sin(t * 3.0 + p["seed"]) * 0.12, r * 0.88 + math.sin(t * 2.2 + p["seed"]) * 0.05)))
        rad.append(r * (1.0 - 0.28 * t) * (1 + 0.06 * math.sin(t * 13 + p["seed"])))
    tube(vm, pts, rad, sides, BK, 2.6, bcol, None, tip=True)
    if lod < 2:
        for i in range(p.get("stubs", 3)):
            t = rnd.uniform(0.2, 0.8)
            j = min(int(t * (n - 1)), n - 2)
            b = pts[j].lerp(pts[j + 1], t * (n - 1) - j)
            a = rnd.choice((-1, 1)) * rnd.uniform(0.9, 1.9)
            d = V((rnd.uniform(-0.3, 0.3), math.sin(a), 0.5 + 0.4 * abs(math.cos(a)))).normalized()
            ln = rnd.uniform(0.4, 0.9)
            tube(vm, [b, b + d * ln * 0.5, b + d * ln], [r * 0.3, r * 0.22, 0.03], max(3, sides - 3), BK, 2.0, bcol, None, tip=True)
        for sgn in (-1, 1):
            e = pts[0] if sgn < 0 else pts[-1]
            for k in range(3):
                a = rnd.uniform(0, 6.283)
                d = V((sgn * 0.5, math.cos(a) * 0.4, math.sin(a) * 0.4 + 0.2)).normalized()
                tube(vm, [e, e + d * rnd.uniform(0.15, 0.4)], [rad[0 if sgn < 0 else -1] * 0.3, 0.02], 3, BK, 1.6, bcol, None, tip=True)
    cell = "litter" if T.SHEET_KEY == "ash" else "moss clover"
    region = (0, 0, 1, 1)
    sw = p.get("bed", (0.7, 0.7, 0.68))
    P.mound(vm, V((0, 0, -0.02)), L * 0.42, r * 0.3, rnd, cell, region, sw, 0, 0.18)


def render_ash_patch(vm, lod, seed, R, soot):
    """Flat scorched/ash-covered ground with a few lying charred sticks."""
    rnd = random.Random(seed)
    cell = "litter"
    P.mound(vm, V((0, 0, -0.02)), R, 0.07, rnd, cell, (0, 0, 1, 1), soot, 1 if lod < 2 else 0, 0.15)
    for i in range(5 if lod == 0 else (3 if lod == 1 else 0)):
        a = rnd.uniform(0, 6.283)
        d = rnd.uniform(0.1, 0.8) * R
        c = V((math.cos(a) * d, math.sin(a) * d, 0.05))
        dd = V((math.cos(a + 1.1), math.sin(a + 1.1), 0.0))
        ln = rnd.uniform(0.4, 0.9)
        tube(vm, [c, c + dd * ln * 0.5 + V((0, 0, 0.03)), c + dd * ln], [0.04, 0.035, 0.015], 4, "bark dead", 1.8, hexlin("#FFFFFF"), None, tip=True)
    for i in range(3 if lod < 2 else 1):
        a = rnd.uniform(0, 6.283)
        P.mound(vm, V((math.cos(a) * R * 0.6, math.sin(a) * R * 0.6, -0.02)), R * 0.3, 0.05, rnd, cell, (0, 0, 1, 1), soot, 0, 0.2)


def render_crops(vm, lod, seed, rows, per, burnt):
    """Field rows after the attack: burnt stubble (burnt=True) or flattened trampled stalks (burnt=False)."""
    rnd = random.Random(seed)
    for r in range(rows):
        y = (r - (rows - 1) / 2) * 0.55
        for i in range(per):
            if lod == 2 and i % 2:
                continue
            x = -per * 0.12 + i * 0.24 + rnd.uniform(-0.04, 0.04)
            base = V((x, y + rnd.uniform(-0.05, 0.05), 0))
            a = rnd.uniform(0, 6.283)
            d = V((math.cos(a), math.sin(a), 0))
            if burnt:
                P.blade(vm, base, d, rnd.uniform(0.08, 0.4), 0.05, rnd.uniform(0.1, 0.9), jit(rnd, W, 0.08, 0.6), "blade stem", P.BLADE_R, 2)
            else:
                P.blade(vm, base, d, rnd.uniform(0.35, 0.7), 0.05, rnd.uniform(0.85, 1.0), jit(rnd, W, 0.1, 0.8), "blade stem", P.BLADE_R, 3)


def render_pile(vm, lod, seed, n, L, soot):
    """Heap of charred branches and brush left after the fire."""
    rnd = random.Random(seed)
    for i in range(n if lod < 2 else max(3, n // 2)):
        a = rnd.uniform(0, 6.283)
        z = 0.16 + 0.09 * (i % 4)
        c = V((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), z))
        d0 = 0
        d = V((math.cos(a), math.sin(a), rnd.uniform(0.0, 0.12))).normalized()
        ln = L * rnd.uniform(0.55, 1.0)
        tube(vm, [c - d * ln * 0.5, c, c + d * ln * 0.5 + V((0, 0, 0.05))], [0.05, 0.045, 0.02], 5 if lod == 0 else 4, "bark dead", 1.8, hexlin("#4A4644"), None, tip=True)
    P.mound(vm, V((0, 0, -0.02)), L * 0.55, 0.06, rnd, "litter", (0, 0, 1, 1), soot, 0, 0.15)


def registry():
    R = {}
    add = lambda s: R.__setitem__(s["id"], s)
    E = "env-veg-war-"
    D = [("stump-a", "Burnt Stump A", dict(seed=2001, h=0.9, tr0=0.5, splinters=6, stubs=0, roots=7, lean=0.0)),
         ("stump-b", "Burnt Stump B", dict(seed=2003, h=1.6, tr0=0.34, splinters=5, stubs=1, roots=6, lean=0.3)),
         ("snapped-tree-a", "Snapped Burnt Tree A", dict(seed=2005, h=4.4, tr0=0.45, splinters=6, stubs=2, roots=7, lean=0.6, bark="bark oak")),
         ("snapped-tree-b", "Snapped Burnt Tree B", dict(seed=2007, h=3.0, tr0=0.28, splinters=5, stubs=2, roots=6, lean=-0.5, bark="bark birch"))]
    for k, nm, p in D:
        add(_spec(E + k, nm, "human", "ash", lambda vm, lod, p=p: TR.with_foot(render_broken)(vm, p, lod), 2600, p["seed"], 3.0, 0.2, collide=broken_collide(p)))
    for k, nm, p, realm, sheet in [
        ("snapped-spruce", "Snapped Sooty Spruce", dict(seed=2011, h=5.8, tr0=0.4, splinters=6, stubs=3, roots=6, lean=0.4, bark="bark conifer", tint="#6A6A70"), "dwarf", "frost"),
        ("stump-dwarf", "Sooty Mountain Stump", dict(seed=2013, h=1.1, tr0=0.4, splinters=5, stubs=0, roots=6, lean=0.0, bark="bark conifer", snow=True, tint="#6A6A70"), "dwarf", "frost"),
        ("snapped-silverleaf", "Snapped Ashen Silverleaf", dict(seed=2015, h=4.8, tr0=0.42, splinters=6, stubs=2, roots=7, lean=0.5, bark="bark oak"), "elf", "lumen"),
        ("stump-elf", "Ashen Silverleaf Stump", dict(seed=2017, h=1.0, tr0=0.45, splinters=6, stubs=0, roots=7, lean=0.0, bark="bark oak"), "elf", "lumen")]:
        add(_spec(E + k, nm, realm, sheet, lambda vm, lod, p=p: TR.with_foot(render_broken)(vm, p, lod), 2600, p["seed"], 3.0, 0.2, collide=broken_collide(p)))
    for k, nm, p, realm, sheet in [
        ("fallen-log-a", "Burnt Fallen Log A", dict(seed=2021, len=4.2, r=0.38, stubs=3, bark="bark oak"), "human", "ash"),
        ("fallen-log-b", "Burnt Fallen Log B", dict(seed=2023, len=2.8, r=0.26, stubs=2, bark="bark birch"), "human", "ash"),
        ("fallen-log-dwarf", "Sooty Fallen Spruce Log", dict(seed=2025, len=4.6, r=0.3, stubs=4, bark="bark conifer", tint="#6A6A70"), "dwarf", "frost"),
        ("fallen-log-elf", "Ashen Fallen Silverleaf Log", dict(seed=2027, len=3.8, r=0.34, stubs=3, bark="bark oak"), "elf", "lumen")]:
        add(_spec(E + k, nm, realm, sheet, lambda vm, lod, p=p: render_log(vm, p, lod), 1800, p["seed"], 2.0, 0.1))
    add(_spec(E + "ash-patch", "Ash and Cinder Patch", "human", "ash", lambda vm, lod: render_ash_patch(vm, lod, 2031, 1.8, (0.55, 0.52, 0.5)), 1400, 2031, 1.5, 0.05))
    add(_spec(E + "ash-patch-dwarf", "Sooty Snow Patch", "dwarf", "frost", lambda vm, lod: render_ash_patch(vm, lod, 2033, 1.8, (0.3, 0.3, 0.32)), 1400, 2033, 1.5, 0.05))
    add(_spec(E + "ash-patch-elf", "Ashen Moss Patch", "elf", "lumen", lambda vm, lod: render_ash_patch(vm, lod, 2035, 1.8, (0.7, 0.72, 0.74)), 1400, 2035, 1.5, 0.05))
    add(_spec(E + "burnt-crops", "Burnt Crop Rows", "human", "ash", lambda vm, lod: render_crops(vm, lod, 2041, 5, 14, True), 2600, 2041, 1.5, 0.05))
    add(_spec(E + "trampled-crops", "Trampled Field Rows", "human", "base", lambda vm, lod: render_crops(vm, lod, 2043, 5, 14, False), 2600, 2043, 1.5, 0.05))
    hp = dict(seed=2051, stems=11, spread=2.4, h=0.9, R=0.45, stem_r=0.035, cells=["leaf light", "leaf oak"], tints=[W, W], nleaves=8, leaf_len=0.3, squash=0.6, bark="bark dead")
    add(_spec(E + "burnt-hedge", "Burnt Hedge", "human", "ash", lambda vm, lod: SH.render_bush(vm, hp, lod), 2400, 2051, 3.0, 0.1))
    add(_spec(E + "charred-sapling", "Charred Sapling", "human", "ash", lambda vm, lod, p=dict(seed=2061, h=1.9, tr0=0.1, splinters=3, stubs=1, roots=4, lean=0.4, bark="bark birch", tint="#3E3A38"): TR.with_foot(render_broken)(vm, p, lod), 1200, 2061, 3.0, 0.2))
    add(_spec(E + "charred-sapling-b", "Charred Sapling B", "human", "ash", lambda vm, lod, p=dict(seed=2063, h=1.3, tr0=0.08, splinters=2, stubs=1, roots=4, lean=-0.6, bark="bark oak"): TR.with_foot(render_broken)(vm, p, lod), 1200, 2063, 3.0, 0.2))
    add(_spec(E + "fallen-log-c", "Burnt Fallen Log C (big)", "human", "ash", lambda vm, lod: render_log(vm, dict(seed=2029, len=6.2, r=0.55, stubs=4, bark="bark oak"), lod), 2200, 2029, 2.0, 0.1))
    add(_spec(E + "branch-pile", "Charred Branch Pile", "human", "ash", lambda vm, lod: render_pile(vm, lod, 2071, 14, 1.8, (0.45, 0.42, 0.4)), 1600, 2071, 1.5, 0.05))
    add(_spec(E + "scorched-grass", "Scorched Grass Patch", "human", "ash", lambda vm, lod: render_ash_patch(vm, lod, 2073, 2.6, (0.38, 0.33, 0.24)), 1400, 2073, 1.5, 0.05))
    add(_spec(E + "burnt-crops-b", "Burnt Crop Rows B", "human", "ash", lambda vm, lod: render_crops(vm, lod, 2045, 4, 12, True), 2200, 2045, 1.5, 0.05))
    add(_spec(E + "trampled-crops-b", "Trampled Field Rows B", "human", "base", lambda vm, lod: render_crops(vm, lod, 2047, 4, 12, False), 2200, 2047, 1.5, 0.05))
    hp2 = dict(seed=2053, stems=9, spread=1.6, h=1.2, R=0.4, stem_r=0.04, cells=["leaf light", "leaf oak"], tints=[W, W], nleaves=5, leaf_len=0.3, squash=0.7, bark="bark dead")
    add(_spec(E + "burnt-bush", "Burnt Bush", "human", "ash", lambda vm, lod: SH.render_bush(vm, hp2, lod), 2000, 2053, 3.0, 0.1))
    return R
