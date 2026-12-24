"""Dwarf mountain-fortress kit (Erebor / Moria / Iron Hills inspiration, own original designs) and dwarf props.

Metres, Z up, front -Y, one single-mesh module per id, every extent < 18 m (64 studs) so they stream and chain.
Palette: Ironpeak (granite slate, slate dark, stone, iron, bronze/copper/brass, snow), forge amber glow, rune cyan glow.
"""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, rune_glow, ring_pts, sm, wall


def M(w):
    return dict(g=pm(w, "slate"), gd=pm(w, "slate_dark"), gl=pm(w, "stone"), iron=pm(w, "iron"), bronze=pm(w, "brass"),
                brass=pm(w, "brass"), wood=pm(w, "wood"), snow=pm(w, "snow"), fire=pm(w, "amber_glow"), rune=rune_glow())


def rune_band(a, m, name, x0, x1, y, z, thick=0.08, gap=0.35, h=0.12):
    """Row of short rune dashes (boxes) along X at depth y, height z."""
    n = max(1, int((x1 - x0) / gap))
    for i in range(n):
        x = x0 + (i + 0.5) * (x1 - x0) / n
        bx(a, f"{name} {i}", (0.14 + 0.05 * (i % 3), thick, h + 0.05 * (i % 2)), m["rune"], loc=(x, y, z), bevel=0)


# ------------------------------------------------------------------ grand gate portal
def gate_portal(a, rng, w, lod=0):
    m = M(w)
    W, H = 9.0, 14.0
    for sx in (-1, 1):
        bx(a, f"pylon {sx}", (2.3, 3.0, H), m["g"], loc=(sx * (W / 2 - 1.15), 0, H / 2), bevel=0.06)
        bx(a, f"pylon plinth {sx}", (2.8, 3.4, 1.0), m["gd"], loc=(sx * (W / 2 - 1.15), 0, 0.5), bevel=0.06)
        bx(a, f"pylon cap {sx}", (2.7, 3.3, 0.7), m["gd"], loc=(sx * (W / 2 - 1.15), 0, H + 0.2), bevel=0.05)
    bx(a, "lintel", (W + 0.4, 3.0, 2.2), m["gd"], loc=(0, 0, 11.6), bevel=0.08)
    bx(a, "lintel crown", (W - 1.5, 2.6, 1.0), m["g"], loc=(0, 0, 13.2), bevel=0.06)
    bx(a, "lintel brass band", (W + 0.5, 0.12, 0.3), m["bronze"], loc=(0, -1.56, 11.9), bevel=0)
    bx(a, "head brass band", (5.8, 0.1, 0.2), m["bronze"], loc=(0, -1.22, 9.85), bevel=0)
    bx(a, "door head", (5.6, 2.4, 0.6), m["gl"], loc=(0, 0, 10.2), bevel=0.04)
    for sx in (-1, 1):
        bx(a, f"jamb {sx}", (0.5, 2.6, 9.4), m["gl"], loc=(sx * 2.55, 0, 5.1), bevel=0.04)
    if lod == 0:
        for sx in (-1, 1):
            bx(a, f"door leaf {sx}", (1.9, 0.4, 8.6), m["gd"], loc=(sx * 1.55, 0.9, 4.6), rot=(0, 0, sx * -38), bevel=0.04)
            bx(a, f"door boss {sx}", (0.5, 0.2, 0.5), m["bronze"], loc=(sx * 1.2, 0.5, 4.5), bevel=0.03)
        rune_band(a, m, "head runes", -2.6, 2.6, -1.25, 10.55)
        for sx in (-1, 1):
            for k in range(6):
                bx(a, f"pylon rune {sx}{k}", (0.14, 0.08, 0.5 + 0.1 * (k % 2)), m["rune"], loc=(sx * (W / 2 - 1.15), -1.54, 2.5 + k * 1.2), bevel=0)
        for i in range(4):
            bx(a, f"step {i}", (6.0 + i * 1.2, 0.9, 0.22), m["gl"], loc=(0, -2.3 - i * 0.85, 0.11 + (3 - i) * 0.0), bevel=0.03)
        for sx in (-1, 1):
            bx(a, f"brazier base {sx}", (0.9, 0.9, 1.0), m["gd"], loc=(sx * 3.9, -3.2, 0.5), bevel=0.04)
            C.cylinder(a, f"brazier bowl {sx}", 0.55, 0.3, m["gd"], loc=(sx * 3.9, -3.2, 1.2), sides=8, radius_top=0.7, bevel=0)
            C.gem(a, f"brazier flame {sx}", 0.3, 0.7, 0.0, m["fire"], loc=(sx * 3.9, -3.2, 1.35), sides=5)
    else:
        for i in range(2):
            bx(a, f"step {i}", (7.0 + i * 1.2, 1.4, 0.3), m["gl"], loc=(0, -2.6 - i * 1.2, 0.15), bevel=0)


# ------------------------------------------------------------------ gate recess (funnel + forecourt)
def gate_recess(a, rng, w, lod=0):
    m = M(w)
    H = 12.0
    for sx in (-1, 1):
        outline = [(sx * 2.8, 5.0), (sx * 7.2, -6.5), (sx * 8.2, -6.5), (sx * 8.2, 6.0), (sx * 2.8, 6.0)]
        C.slab(a, f"funnel wall {sx}", outline, H, m["g"], loc=(0, 0, H / 2), axis="Z", bevel=0.0)
        outline2 = [(sx * 2.8, 5.0), (sx * 4.8, 5.0), (sx * 7.6, -6.5), (sx * 7.2, -6.5)]
        C.slab(a, f"funnel face {sx}", outline2, 0.5, m["gd"], loc=(0, 0, 3.0), axis="Z", bevel=0.0)
        for k in range(4 if lod == 0 else 1):
            bx(a, f"ledge {sx}{k}", (1.6, 3.0 - k * 0.3, 0.35), m["gl"], loc=(sx * (5.0 + k * 0.5), -1.0 + k * 1.2, 4.0 + k * 2.0), bevel=0.02)
    C.slab(a, "forecourt", [(-4.8, -6.5), (4.8, -6.5), (2.8, 5.0), (-2.8, 5.0)], 0.4, m["gl"], loc=(0, 0, 0.2), axis="Z")
    steps = 5 if lod == 0 else 2
    for i in range(steps):
        bx(a, f"forecourt step {i}", (5.4 - i * 0.3, 1.0, 0.25), m["gd"], loc=(0, -6.0 + i * 1.5, 0.45 + i * 0.25), bevel=0.02)
    if lod == 0:
        for i in range(9):
            bx(a, f"causeway slab {i}", (2.2, 0.9, 0.2), m["gl"], loc=(0, -6.2 - 0.0, 0.1), bevel=0) if False else None
        for sx in (-1, 1):
            for k in range(5):
                bx(a, f"kerb rune {sx}{k}", (0.1, 0.5, 0.1), m["rune"], loc=(sx * (3.2 + k * 0.1), -5.0 + k * 2.0, 0.5 + 0.0), bevel=0)


# ------------------------------------------------------------------ colossal king statue (seated)
def king_statue_lod1(a, w):
    """Far proxy: same silhouette from ~16 unbevelled boxes (no runes, axes as slabs)."""
    m = M(w)
    bx(a, "base", (6.0, 6.5, 1.6), m["gd"], loc=(0, 0, 0.8), bevel=0)
    bx(a, "throne", (6.4, 4.6, 3.4), m["g"], loc=(0, 0.3, 3.3), bevel=0)
    bx(a, "throne back", (4.8, 1.0, 9.5), m["gd"], loc=(0, 2.7, 6.1), bevel=0)
    bx(a, "legs", (3.6, 3.4, 1.4), m["g"], loc=(0, -1.0, 4.6), bevel=0)
    bx(a, "shins", (3.6, 1.3, 3.2), m["g"], loc=(0, -2.7, 3.2), bevel=0)
    bx(a, "torso", (3.0, 2.0, 3.6), m["g"], loc=(0, 0.3, 6.6), bevel=0)
    bx(a, "shoulders", (5.0, 1.5, 1.2), m["gd"], loc=(0, 0.4, 8.0), bevel=0)
    bx(a, "head", (1.7, 1.6, 2.0), m["g"], loc=(0, 0.2, 9.2), bevel=0)
    bx(a, "helm", (2.0, 1.9, 1.5), m["gd"], loc=(0, 0.2, 10.4), bevel=0)
    C.wedge(a, "beard", (1.5, 1.2, 3.2), m["g"], loc=(0, -0.9, 7.7), rot=(0, 0, 0), bevel=0)
    for sx in (-1, 1):
        bx(a, f"arm {sx}", (1.0, 1.0, 2.6), m["g"], loc=(sx * 2.0, -0.2, 6.5), bevel=0)
        bx(a, f"axe {sx}", (0.25, 1.4, 5.0), m["iron"], loc=(sx * 1.6, -2.2, 6.6), bevel=0)


def king_statue(a, rng, w, lod=0):
    if lod == 1:
        return king_statue_lod1(a, w)
    m = M(w)
    bx(a, "base", (6.0, 6.5, 1.6), m["gd"], loc=(0, 0, 0.8), bevel=0.06)
    bx(a, "throne seat", (4.6, 4.6, 2.2), m["g"], loc=(0, 0.3, 2.7), bevel=0.06)
    bx(a, "throne back", (4.8, 1.0, 9.5), m["gd"], loc=(0, 2.7, 6.1), bevel=0.06)
    for sx in (-1, 1):
        bx(a, f"throne arm {sx}", (0.9, 4.2, 3.4), m["gd"], loc=(sx * 2.7, 0.2, 3.5), bevel=0.05)
        bx(a, f"leg {sx}", (1.4, 3.4, 1.4), m["g"], loc=(sx * 1.1, -1.0, 4.6), bevel=0.08)
        bx(a, f"shin {sx}", (1.3, 1.3, 3.2), m["g"], loc=(sx * 1.1, -2.7, 3.2), bevel=0.08)
        bx(a, f"boot {sx}", (1.4, 2.0, 0.8), m["g"], loc=(sx * 1.1, -3.4, 1.8), bevel=0.06)
        bx(a, f"arm {sx}", (1.0, 1.0, 2.6), m["g"], loc=(sx * 2.0, -0.2, 6.5), rot=(-8, 0, 0), bevel=0.06)
        bx(a, f"hand {sx}", (1.1, 1.3, 0.9), m["g"], loc=(sx * 1.6, -1.6, 5.2), bevel=0.06)
        bx(a, f"shoulder {sx}", (1.5, 1.5, 1.2), m["gd"], loc=(sx * 2.0, 0.4, 8.0), bevel=0.08)
    bx(a, "torso", (3.0, 2.0, 3.6), m["g"], loc=(0, 0.3, 6.6), bevel=0.1)
    bx(a, "belt", (3.2, 2.2, 0.5), m["bronze"], loc=(0, 0.3, 5.0), bevel=0.04)
    bx(a, "head", (1.7, 1.6, 1.8), m["g"], loc=(0, 0.2, 9.0), bevel=0.1)
    bx(a, "helm", (2.0, 1.9, 0.9), m["gd"], loc=(0, 0.2, 10.1), bevel=0.08)
    bx(a, "helm crest", (0.3, 1.7, 0.8), m["bronze"], loc=(0, 0.2, 10.8), bevel=0.04)
    C.wedge(a, "beard", (1.5, 1.2, 3.2), m["g"], loc=(0, -0.9, 7.7), rot=(0, 0, 0), bevel=0.04)
    for sx in (-1, 1):
        bx(a, f"axe haft {sx}", (0.2, 0.2, 5.0), m["gd"], loc=(sx * 1.6, -1.9, 6.0), bevel=0.02)
        C.wedge(a, f"axe blade {sx}", (0.2, 1.4, 1.6), m["iron"], loc=(sx * 1.6, -2.4, 8.2), bevel=0.02)
    if lod == 0:
        for k in range(5):
            bx(a, f"beard rune {k}", (0.5 - 0.06 * k, 0.06, 0.12), m["rune"], loc=(0, -1.55 + 0.0, 8.4 - k * 0.5), bevel=0)
        rune_band(a, m, "base runes", -2.4, 2.4, -3.3, 1.0)
        bx(a, "eye L", (0.25, 0.1, 0.12), m["rune"], loc=(-0.45, -0.65, 9.2), bevel=0)
        bx(a, "eye R", (0.25, 0.1, 0.12), m["rune"], loc=(0.45, -0.65, 9.2), bevel=0)


# ------------------------------------------------------------------ carved cliff facade
def cliff_facade(a, rng, w, lod=0):
    m = M(w)
    W = 16.0
    tiers = [(16.0, 4.6, 0.0), (13.0, 3.8, 4.6), (9.5, 3.4, 8.4)]
    for i, (tw, th, z0) in enumerate(tiers):
        depth = 6.0 - i * 1.2
        bx(a, f"tier {i}", (tw, depth, th), m["g"], loc=(0, 1.0 + i * 0.6, z0 + th / 2), bevel=0.08)
        bx(a, f"trim band {i}", (tw + 0.35, 0.12, 0.18), m["bronze"], loc=(0, 1.0 + i * 0.6 - (6.0 - i * 1.2) / 2 - 0.36, z0 + th + 0.05), bevel=0)
        bx(a, f"parapet {i}", (tw + 0.3, 0.5, 0.7), m["gd"], loc=(0, 1.0 + i * 0.6 - depth / 2 - 0.1, z0 + th + 0.35), bevel=0.04)
        n = 5 if i == 0 else 4
        for k in range(n if lod == 0 else 0):
            x = -tw / 2 + (k + 0.5) * tw / n
            bx(a, f"merlon {i}{k}", (0.9, 0.5, 0.5), m["gd"], loc=(x, 1.0 + i * 0.6 - depth / 2 - 0.1, z0 + th + 0.95), bevel=0.02)
        if lod == 0:
            for k in range(n):
                x = -tw / 2 + (k + 0.5) * tw / n
                bx(a, f"pilaster {i}{k}", (0.7, 0.4, th - 0.6), m["gl"], loc=(x - tw / (2 * n) + 0.3 if k else x, 1.0 + i * 0.6 - depth / 2 - 0.15, z0 + th / 2), bevel=0.03) if False else None
            for k in range(n):
                x = -tw / 2 + (k + 0.5) * tw / n
                bx(a, f"slit window {i}{k}", (0.45, 0.2, 1.1), m["fire"], loc=(x, 1.0 + i * 0.6 - depth / 2 - 0.12, z0 + th * 0.55), bevel=0)
                bx(a, f"slit frame {i}{k}", (0.8, 0.3, 1.5), m["gd"], loc=(x, 1.0 + i * 0.6 - depth / 2 - 0.05, z0 + th * 0.55), bevel=0.03)
    C.slab(a, "rock crown", [(-9.0, 0), (9.0, 0), (6.0, 6.0), (0.0, 10.0), (-5.0, 7.0)], 5.0, m["gd"], loc=(0, 2.0, 12.0 + 0.0), axis="Y") if False else None
    rk(a, "rock mass", (14.0, 7.0, 4.0), m["gd"], (0, 2.8, 11.8), 1000, jag=0.18, flat=True)
    rk(a, "snow cap", (10.0, 5.0, 1.1), m["snow"], (0, 2.8, 13.3), 1001, jag=0.2, flat=True)
    bx(a, "door arch", (2.4, 0.7, 3.4), m["gd"], loc=(0, -2.5, 1.7), bevel=0.06)
    bx(a, "door dark", (1.6, 0.2, 2.8), m["gd"], loc=(0, -2.9, 1.4), bevel=0)
    if lod == 0:
        rune_band(a, m, "tier runes", -6.0, 6.0, -2.15, 4.7, gap=0.5)


# ------------------------------------------------------------------ terrace ledge
def terrace_ledge(a, rng, w):
    m = M(w)
    bx(a, "ledge lower", (12.0, 5.0, 1.6), m["g"], loc=(0, 0, 0.8), bevel=0.06)
    bx(a, "ledge upper", (10.0, 3.0, 1.6), m["g"], loc=(0, 1.0, 2.4), bevel=0.06)
    bx(a, "parapet front", (12.0, 0.5, 0.9), m["gd"], loc=(0, -2.3, 2.05), bevel=0.03)
    bx(a, "parapet upper", (10.0, 0.5, 0.9), m["gd"], loc=(0, -0.3, 3.65), bevel=0.03)
    for i in range(6):
        bx(a, f"merlon {i}", (1.0, 0.5, 0.5), m["gd"], loc=(-5.0 + i * 2.0, -2.3, 2.75), bevel=0.02)
    for i in range(5):
        bx(a, f"merlon up {i}", (1.0, 0.5, 0.5), m["gd"], loc=(-4.0 + i * 2.0, -0.3, 4.35), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"end stair {sx}", (1.4, 1.6, 0.4), m["gl"], loc=(sx * 5.6, -3.2, 0.2), bevel=0.02)
    rune_band(a, m, "front runes", -5.0, 5.0, -2.58, 1.2, gap=0.6)
    bx(a, "brazier", (0.6, 0.6, 0.7), m["gd"], loc=(4.5, -0.3, 4.45), bevel=0.04)
    C.gem(a, "flame", 0.25, 0.6, 0.0, m["fire"], loc=(4.5, -0.3, 4.8), sides=5)


# ------------------------------------------------------------------ rock-cut staircase
def rock_stair(a, rng, w):
    m = M(w)
    n = 14
    for i in range(n):
        bx(a, f"step {i}", (3.6, 0.6, 0.22 * (i + 1)), m["gl"] if i % 2 else m["g"], loc=(0, i * 0.6, 0.11 * (i + 1)), bevel=0.02)
        if i % 3 == 0:
            bx(a, f"riser rune {i}", (1.4, 0.06, 0.1), m["rune"], loc=(0, i * 0.6 - 0.3, 0.22 * (i + 1) - 0.12), bevel=0)
    for sx in (-1, 1):
        C.slab(a, f"stringer wall {sx}", [(0, 0), (n * 0.6 + 0.3, 0), (n * 0.6 + 0.3, 0.22 * n + 1.2), (0, 1.2)], 0.7, m["gd"], loc=(sx * 2.15, n * 0.3 - 0.0, 0.0), axis="X") if False else None
        bx(a, f"side wall {sx}", (0.7, n * 0.6, 1.0), m["gd"], loc=(sx * 2.15, n * 0.3 - 0.3, 0.5 + 0.11 * n), rot=(math.degrees(math.atan(0.22 / 0.6)), 0, 0), bevel=0.04)
    bx(a, "landing", (4.2, 2.0, 0.22 * n), m["g"], loc=(0, n * 0.6 + 0.7, 0.11 * n), bevel=0.04)


# ------------------------------------------------------------------ chasm bridge (intact / broken)
def _bridge(a, rng, w, broken):
    m = M(w)
    L = 16.0
    for e in (-1, 1):
        bx(a, f"abutment {e}", (4.2, 3.6, 2.2), m["gd"], loc=(0, e * (L / 2 - 1.0), 1.1), bevel=0.05)
    n = 8
    for i in range(n):
        y = -L / 2 + 2.0 + (i + 0.5) * (L - 4.0) / n
        if broken and 3 <= i <= 4:
            continue
        if broken and i == 5:
            bx(a, f"span {i} tilted", (3.4, (L - 4.0) / n + 0.05, 0.6), m["g"], loc=(0.2, y, 1.6), rot=(18, 0, 6), bevel=0.04)
            continue
        z = 2.2 + 0.6 * (1 - ((i + 0.5) / n * 2 - 1) ** 2)
        bx(a, f"span {i}", (3.4, (L - 4.0) / n + 0.05, 0.7), m["g"] if i % 2 else m["gl"], loc=(0, y, z - 0.35 + 0.35), bevel=0.04)
        if not broken or i < 3 or i > 5:
            pass
    for e in (-1, 1):
        C.arch(a, f"under arch {e}", 2.2, 1.6, 3.6, 0.6, m["gd"], loc=(0, e * (L / 2 - 1.0), 0.0), rot=(0, 0, 90), bevel=0.03) if False else None
    for k in range(6):
        sx = -1 if k % 2 else 1
        bx(a, f"edge rune {k}", (0.1, 0.3, 0.06), m["rune"], loc=(sx * 1.6, -L / 2 + 2.5 + k * 2.2, 2.95), bevel=0) if not broken or k in (0, 5) else None
    if broken:
        for i in range(5):
            rk(a, f"fallen block {i}", (1.2, 1.0, 0.7), m["g"], (rng.uniform(-1.8, 1.8), rng.uniform(-1.5, 1.5), 0), 1100 + i, jag=0.12)


def bridge_ok(a, rng, w):
    _bridge(a, rng, w, False)


def bridge_broken(a, rng, w):
    _bridge(a, rng, w, True)


# ------------------------------------------------------------------ hall column and hall wall
def hall_column(a, rng, w):
    m = M(w)
    H = 10.0
    bx(a, "plinth", (2.6, 2.6, 0.8), m["gd"], loc=(0, 0, 0.4), bevel=0.05)
    C.cylinder(a, "shaft", 0.85, H - 2.0, m["g"], loc=(0, 0, 0.8 + (H - 2.0) / 2), sides=8, radius_top=0.7, bevel=0.02)
    for k in range(4):
        bx(a, f"rune {k}", (0.1, 0.1, 0.5), m["rune"], loc=(0.82 * math.cos(math.radians(k * 90 + 22.5)), 0.82 * math.sin(math.radians(k * 90 + 22.5)), 3.0 + k * 0.9), rot=(0, 0, k * 90 + 22.5), bevel=0)
    bx(a, "capital", (2.2, 2.2, 0.9), m["gd"], loc=(0, 0, H - 1.0), bevel=0.05)
    bx(a, "abacus", (2.8, 2.8, 0.5), m["g"], loc=(0, 0, H - 0.3), bevel=0.04)
    C.torus(a, "bronze band", 0.88, 0.05, m["bronze"], loc=(0, 0, 2.5), seg=10, rseg=4)
    C.torus(a, "bronze band 2", 0.76, 0.05, m["bronze"], loc=(0, 0, 7.2), seg=10, rseg=4)


def hall_wall(a, rng, w):
    m = M(w)
    W, H = 12.0, 9.0
    bx(a, "wall base", (W, 1.2, 1.2), m["gd"], loc=(0, 0, 0.6), bevel=0.04)
    for i in range(4):
        x = -W / 2 + 0.7 + i * (W - 1.4) / 3
        bx(a, f"pier {i}", (1.4, 1.2, H - 1.2), m["g"], loc=(x, 0, 1.2 + (H - 1.2) / 2), bevel=0.05)
    for i in range(3):
        x = -W / 2 + 0.7 + (i + 0.5) * (W - 1.4) / 3
        bx(a, f"arch infill {i}", ((W - 1.4) / 3 - 1.4, 1.0, 1.0), m["gd"], loc=(x, 0, 6.6), bevel=0.04)
        pts = [(x + 1.55 * math.cos(math.radians(t)) * 0.97, 0, 6.1 + 1.0 * math.sin(math.radians(t))) for t in range(0, 181, 30)]
        C.tube(a, f"arch ring {i}", pts, 0.2, m["gl"], sides=5)
        bx(a, f"bracket {i}", (0.2, 0.3, 0.2), m["iron"], loc=(x, -0.7, 3.2), bevel=0)
        C.gem(a, f"torch flame {i}", 0.14, 0.4, 0.0, m["fire"], loc=(x, -0.7, 3.6), sides=5)
    bx(a, "cornice", (W + 0.4, 1.5, 0.5), m["gd"], loc=(0, 0, H + 0.25 - 0.0), bevel=0.04)
    rune_band(a, m, "frieze runes", -W / 2 + 1, W / 2 - 1, -0.64, H - 0.6, gap=0.5)


# ------------------------------------------------------------------ working forge furnace unit
def forge_furnace(a, rng, w):
    m = M(w)
    bx(a, "floor", (7.0, 6.0, 0.25), m["gd"], loc=(0, 0, 0.125), bevel=0.03)
    bx(a, "furnace body", (3.4, 2.4, 3.2), m["g"], loc=(0, 1.8, 1.85), bevel=0.06)
    bx(a, "furnace mouth", (1.6, 0.3, 1.1), m["fire"], loc=(0, 0.55, 1.0), bevel=0)
    bx(a, "mouth lintel", (2.0, 0.5, 0.4), m["gd"], loc=(0, 0.5, 1.75), bevel=0.04)
    C.wedge(a, "hood", (2.8, 2.0, 1.6), m["gd"], loc=(0, 1.0, 3.9), rot=(0, 0, 180), bevel=0.03)
    bx(a, "flue into rock", (1.4, 1.4, 2.4), m["gd"], loc=(0, 2.4, 5.2), bevel=0.05)
    bx(a, "lava channel", (0.5, 4.0, 0.12), m["fire"], loc=(-2.4, -0.6, 0.3), bevel=0)
    for sx in (-1, 1):
        bx(a, f"channel curb {sx}", (0.2, 4.0, 0.25), m["gd"], loc=(-2.4 + sx * 0.4, -0.6, 0.35), bevel=0.02)
    for i, x in enumerate((1.9, 2.9)):
        C.cylinder(a, f"anvil stump {i}", 0.32, 0.7, m["wood"], loc=(x, -1.2, 0.6), sides=8, bevel=0)
        bx(a, f"anvil {i}", (1.0, 0.4, 0.3), m["iron"], loc=(x, -1.2, 1.1), bevel=0.03)
        C.wedge(a, f"anvil horn {i}", (0.5, 0.3, 0.3), m["iron"], loc=(x - 0.7, -1.2, 1.1), rot=(0, 0, 90), bevel=0.01)
    bx(a, "bellows", (0.9, 1.5, 0.6), m["wood"], loc=(-1.5, 1.9, 0.6), rot=(0, 0, 15), bevel=0.05)
    C.beam(a, "bellows nozzle", (-1.1, 1.3, 0.8), (-0.2, 0.9, 0.9), 0.14, 0.14, m["bronze"], bevel=0)
    C.cylinder(a, "quench trough", 0.6, 0.55, m["bronze"], loc=(-2.4, -2.2, 0.55), sides=10, bevel=0)
    bx(a, "tool rack", (1.8, 0.2, 1.4), m["wood"], loc=(3.0, 2.8, 1.2), bevel=0.02)
    for i in range(4):
        C.beam(a, f"tool {i}", (2.4 + i * 0.4, 2.7, 0.8), (2.4 + i * 0.4, 2.7, 1.8), 0.06, 0.06, m["iron"], bevel=0)


# ------------------------------------------------------------------ vent cut in the mountain face
def vent_face(a, rng, w):
    m = M(w)
    rk(a, "rock face", (6.0, 3.5, 7.0), m["gd"], (0, 0.5, 0), 1200, jag=0.12)
    bx(a, "vent hood", (2.4, 1.0, 0.8), m["g"], loc=(0, -1.1, 5.3), bevel=0.06)
    bx(a, "vent slot", (1.6, 0.4, 0.5), m["iron"], loc=(0, -1.55, 5.2), bevel=0)
    bx(a, "ember glow", (1.2, 0.1, 0.18), m["fire"], loc=(0, -1.77, 5.1), bevel=0)
    for k in range(4):
        bx(a, f"soot streak {k}", (0.25, 0.05, 2.0 - 0.3 * k), m["iron"], loc=(-0.6 + k * 0.4, -1.55, 6.4 + 0.2), bevel=0)
    rune_band(a, m, "vent runes", -1.4, 1.4, -1.58, 4.5, gap=0.4)
    rk(a, "snow cap", (4.0, 2.5, 0.8), m["snow"], (0, 0.5, 6.7), 1201, flat=False)


# ------------------------------------------------------------------ chain lift platform
def chain_lift(a, rng, w):
    m = M(w)
    H = 8.0
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.6, 0.6, H), m["wood"], loc=(sx * 2.4, 0, H / 2), bevel=0.04)
    bx(a, "crossbeam", (5.6, 0.7, 0.7), m["wood"], loc=(0, 0, H + 0.2), bevel=0.04)
    for sx in (-1, 1):
        C.beam(a, f"brace {sx}", (sx * 2.4, 0, H - 2.0), (sx * 1.2, 0, H + 0.1), 0.3, 0.3, m["wood"], bevel=0)
    C.cylinder(a, "winch drum", 0.5, 2.0, m["wood"], loc=(0, 0, H - 0.5), rot=(0, 90, 0), sides=10, bevel=0)
    C.torus(a, "winch wheel", 0.9, 0.06, m["iron"], loc=(2.1, 0.8, H - 0.5), rot=(0, 90, 0), seg=14, rseg=4)
    bx(a, "platform", (3.8, 3.4, 0.3), m["wood"], loc=(0, 0, 3.2), bevel=0.03)
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.beam(a, f"chain {sx}{sy}", (sx * 1.8, sy * 1.5, 3.3), (sx * 0.9, 0, H - 0.5), 0.06, 0.06, m["iron"], bevel=0)
        bx(a, f"rail {sx}", (0.08, 3.4, 0.08), m["iron"], loc=(sx * 1.9, 0, 4.0), bevel=0)
    bx(a, "stone pit rim", (6.0, 5.0, 0.4), m["gd"], loc=(0, 0, 0.2), bevel=0.04)
    for i in range(3):
        bx(a, f"ore crate {i}", (0.7, 0.7, 0.6), m["wood"], loc=(-1.0 + i * 0.9, 0.2, 3.65), bevel=0.02)


# ------------------------------------------------------------------ props
def rune_chest(a, rng, w):
    m = M(w)
    bx(a, "body", (1.2, 0.7, 0.55), m["gd"], loc=(0, 0, 0.3), bevel=0.04)
    C.cylinder(a, "lid", 0.35, 1.2, m["g"], loc=(0, 0, 0.62), rot=(0, 90, 0), sides=8, bevel=0.01)
    for sx in (-0.45, 0.45):
        bx(a, f"band {sx}", (0.1, 0.75, 0.85), m["bronze"], loc=(sx, 0, 0.45), bevel=0.01)
    bx(a, "lock plate", (0.3, 0.06, 0.3), m["bronze"], loc=(0, -0.37, 0.5), bevel=0.01)
    for k in range(3):
        bx(a, f"rune {k}", (0.1, 0.05, 0.12), m["rune"], loc=(-0.2 + k * 0.2, -0.38, 0.28), bevel=0)
    for sx in (-1, 1):
        bx(a, f"foot {sx}", (0.15, 0.15, 0.1), m["gd"], loc=(sx * 0.5, 0, 0.05), bevel=0)


def weapon_rack(a, rng, w):
    m = M(w)
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.14, 0.14, 1.9), m["wood"], loc=(sx * 1.0, 0, 0.95), bevel=0.01)
    for z in (0.7, 1.4):
        bx(a, f"bar {z}", (2.2, 0.1, 0.1), m["wood"], loc=(0, 0, z), bevel=0)
    for i in range(3):
        C.beam(a, f"axe haft {i}", (-0.7 + i * 0.35, 0, 0.5), (-0.7 + i * 0.35, 0, 1.7), 0.05, 0.05, m["wood"], bevel=0)
        C.wedge(a, f"axe blade {i}", (0.05, 0.3, 0.3), m["iron"], loc=(-0.7 + i * 0.35, 0, 1.55), bevel=0)
    for i in range(2):
        C.beam(a, f"hammer haft {i}", (0.5 + i * 0.3, 0, 0.5), (0.5 + i * 0.3, 0, 1.5), 0.05, 0.05, m["wood"], bevel=0)
        bx(a, f"hammer head {i}", (0.28, 0.14, 0.14), m["iron"], loc=(0.5 + i * 0.3, 0, 1.6), bevel=0.01)
    bx(a, "shield", (0.5, 0.06, 0.5), m["bronze"], loc=(-0.2, 0.1, 0.25), bevel=0.02)


def ore_crates(a, rng, w):
    m = M(w)
    for i, (x, y, r) in enumerate(((0, 0, 8), (0.9, 0.2, -12), (0.3, 0.1, 5))):
        bx(a, f"crate {i}", (0.8, 0.8, 0.6), m["wood"], loc=(x, y, 0.3 + (0.6 if i == 2 else 0)), rot=(0, 0, r), bevel=0.02)
        bx(a, f"iron strap {i}", (0.84, 0.06, 0.62), m["iron"], loc=(x, y, 0.3 + (0.6 if i == 2 else 0)), rot=(0, 0, r), bevel=0)
    for i in range(7):
        C.gem(a, f"ore {i}", 0.1, 0.16, 0.02, m["bronze"] if i % 2 else m["brass"], loc=(rng.uniform(-0.3, 0.4), rng.uniform(-0.3, 0.4), 1.25), sides=5)
    C.cylinder(a, "sack", 0.3, 0.6, m["g"], loc=(-0.9, 0.2, 0.3), sides=7, radius_top=0.2, bevel=0)


PIECES = [
    make_piece("gate-portal", "Dwarves grand gate portal", "Monumental dwarven gate: two pylons, stepped lintel, ajar stone doors, rune bands, braziers and forecourt steps (landmark, LOD1).", "dwa",
               lambda a, r, w: gate_portal(a, r, w, 0), max_tris=4000, lod1=lambda a, r, w: gate_portal(a, r, w, 1),
               col=[("pylon L", (2.0, 3.4, 14.5), (-3.45, 0, 7.25)), ("pylon R", (2.0, 3.4, 14.5), (3.45, 0, 7.25)), ("lintel", (9.4, 3.0, 4.0), (0, 0, 12.0))],
               passable=[("gate passage", (3.6, 3.0, 8.5), (0, 0, 4.6))], nocol=["ajar stone door leaves (left open, passage stays clear)", "brazier flames"]),
    make_piece("gate-recess", "Dwarves gate recess funnel", "Funnel of carved cliff walls narrowing to a gate, stepped forecourt and rune kerbs (landmark, LOD1).", "dwa",
               lambda a, r, w: gate_recess(a, r, w, 0), max_tris=4000, lod1=lambda a, r, w: gate_recess(a, r, w, 1),
               col=[("wall L", (4.6, 12.5, 12.0), (-6.0, 0, 6.0)), ("wall R", (4.6, 12.5, 12.0), (6.0, 0, 6.0)), ("forecourt", (9.6, 12.0, 0.6), (0, 0, 0.3))],
               passable=[("funnel lane", (3.2, 12.0, 6.0), (0, -0.5, 4.0))], nocol=["wall ledges (decor)"]),
    make_piece("king-statue", "Dwarves seated king statue", "Colossal seated king statue (11 m seated) with axes, runed beard and throne (landmark, LOD1).", "dwa",
               lambda a, r, w: king_statue(a, r, w, 0), max_tris=4000, lod1=lambda a, r, w: king_statue(a, r, w, 1),
               col=[("base", (6.0, 6.5, 1.6), (0, 0, 0.8)), ("throne", (5.0, 5.0, 11.0), (0, 1.0, 5.5))]),
    make_piece("cliff-facade", "Dwarves carved cliff facade", "Three-tier carved fortress facade with parapets, slit windows lit by forge glow, rune bands, rock crown and snow cap (landmark, LOD1).", "dwa",
               lambda a, r, w: cliff_facade(a, r, w, 0), max_tris=6000, lod1=lambda a, r, w: cliff_facade(a, r, w, 1),
               col=[("tiers", (16.0, 6.0, 13.0), (0, 1.0, 6.5)), ("rock", (14.0, 8.0, 6.0), (0, 3.5, 15.0))]),
    make_piece("terrace-ledge", "Dwarves terrace ledge", "Two-step carved terrace with crenellated parapets, end stairs, runes and a brazier.", "dwa", terrace_ledge,
               col=[("ledge lower", (12.0, 5.0, 1.6), (0, 0, 0.8)), ("ledge upper", (10.0, 3.0, 1.6), (0, 1.0, 2.4))]),
    make_piece("rock-stair", "Dwarves rock-cut staircase", "Fourteen-step carved stair with rune risers, side walls and landing.", "dwa", rock_stair,
               col=[("landing", (4.2, 2.0, 3.08), (0, 9.1, 1.54)), ("side wall L", (0.7, 8.4, 3.6), (-2.15, 4.0, 1.8)), ("side wall R", (0.7, 8.4, 3.6), (2.15, 4.0, 1.8))],
               hulls=[("stair ramp", [(x, y, z) for x in (-1.8, 1.8) for (y, z) in ((-0.3, 0.0), (8.1, 0.0), (8.1, 3.08), (-0.3, 0.22))])],
               nocol=["rune risers (decor)"]),
    make_piece("chasm-bridge", "Dwarves stone chasm bridge", "Rail-less arched stone slab bridge, 16 m, with abutments and edge runes.", "dwa", bridge_ok,
               col=[("span", (3.4, 12.0, 0.8), (0, 0, 2.5)), ("abutment N", (4.2, 3.6, 2.2), (0, 7.0, 1.1)), ("abutment S", (4.2, 3.6, 2.2), (0, -7.0, 1.1))]),
    make_piece("chasm-bridge-broken", "Dwarves broken chasm bridge", "Broken variant of the stone bridge: two spans missing, one tilted, fallen blocks.", "dwa", bridge_broken,
               col=[("abutment N", (4.2, 3.6, 2.2), (0, 7.0, 1.1)), ("abutment S", (4.2, 3.6, 2.2), (0, -7.0, 1.1))]),
    make_piece("hall-column", "Dwarves hall column", "Stone hall column (1:6) with bronze bands, rune accents, capital and abacus.", "dwa", hall_column,
               col=[("shaft", (1.8, 1.8, 10.0), (0, 0, 5.0))]),
    make_piece("hall-wall", "Dwarves arched hall wall", "Hall wall segment with four piers, three arched bays, flame torches and a rune frieze.", "dwa", hall_wall,
               col=[("base", (12.0, 1.2, 1.2), (0, 0, 0.6)), ("pier 0", (1.4, 1.2, 9.0), (-5.3, 0, 4.5)), ("pier 1", (1.4, 1.2, 9.0), (-1.767, 0, 4.5)),
                    ("pier 2", (1.4, 1.2, 9.0), (1.767, 0, 4.5)), ("pier 3", (1.4, 1.2, 9.0), (5.3, 0, 4.5)), ("arch band", (12.0, 1.2, 2.4), (0, 0, 7.8))],
               passable=[(f"bay {i}", (1.8, 1.0, 4.4), (x, 0, 3.6)) for i, x in enumerate((-3.53, 0.0, 3.53))], nocol=["arch rings and infill (above the clear height)"]),
    make_piece("forge-furnace", "Dwarves working forge", "Furnace with glowing mouth and flue into the rock, lava channel, anvils, bellows, quench trough and tool rack.", "dwa", forge_furnace,
               col=[("furnace", (3.4, 2.4, 3.2), (0, 1.8, 1.85)), ("floor", (7.0, 6.0, 0.25), (0, 0, 0.125))]),
    make_piece("vent-face", "Dwarves mountain vent", "Rock face with a vent hood cut into it, soot streaks, ember glow and rune dashes; smoke source for forges (no free-standing chimney).", "dwa", vent_face,
               col=[("rock", (6.0, 3.5, 6.5), (0, 0.5, 3.2))]),
    make_piece("chain-lift", "Dwarves chain lift platform", "Timber winch frame with chain-hung platform, stone pit rim, ore crates (wheel-and-chain lift).", "dwa", chain_lift,
               col=[("posts", (5.6, 0.7, 8.0), (0, 0, 4.0)), ("rim", (6.0, 5.0, 0.4), (0, 0, 0.2))]),
    make_piece("rune-chest", "Dwarves rune chest", "Iron-banded stone chest with rune locks (rare loot container).", "dwa", rune_chest,
               col=[("chest", (1.2, 0.7, 0.8), (0, 0, 0.4))]),
    make_piece("weapon-rack", "Dwarves weapon rack", "Timber rack with axes, hammers and a bronze shield.", "dwa", weapon_rack,
               col=[("rack", (2.2, 0.3, 1.9), (0, 0, 0.95))]),
    make_piece("ore-crates", "Dwarves ore crates", "Stack of iron-strapped ore crates with ore and a sack.", "dwa", ore_crates,
               col=[("stack", (1.8, 1.0, 1.2), (0.4, 0, 0.6))]),
]
