"""Humans (Greenvale palette) surprise pieces. Metres, Z up, front -Y."""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, ring_pts, sm, wall


def _stones(world):
    return pm(world, "stone"), pm(world, "stone_dark"), pm(world, "moss")


# ------------------------------------------------------------------ ruin chapel
def chapel(a, rng, w):
    st, dk, ms = _stones(w)
    oak, brass = pm(w, "oak_dark"), pm(w, "brass")
    bx(a, "floor", (6.6, 10.6, 0.25), dk, loc=(0, 0, 0.125), bevel=0.04)
    wall(a, "wall W", (-3, -4.8), (-3, 4.8), 4.2, 0.5, st, rng, broken=0.6, base=0.25)
    # east wall: sill + piers around two windows
    wall(a, "sill E", (3, -4.8), (3, 4.8), 1.5, 0.5, st, rng, broken=0.1, base=0.25)
    for i, y in enumerate((-4.5, -0.9, 3.0, 4.6)):
        hh = (4.2, 3.4, 2.2, 4.0)[i]
        bx(a, f"pier {i}", (0.5, 1.0, hh), st, loc=(3, y, 0.25 + hh / 2), bevel=0.04)
    C.arch(a, "window arch E", 1.3, 1.6, 0.5, 0.35, pm(w, "stone"), loc=(3, -2.9, 1.75), rot=(0, 0, 90), bevel=0.02)
    # rear gable with blind window
    bx(a, "rear wall", (6.0, 0.5, 4.2), st, loc=(0, 4.8, 0.25 + 2.1), bevel=0.04)
    C.slab(a, "rear gable", [(-3, 0), (3, 0), (0, 2.6)], 0.5, st, loc=(0, 4.8, 4.45), axis="Y")
    C.arch(a, "rear window", 1.2, 2.0, 0.2, 0.3, dk, loc=(0, 4.45, 1.4), rot=(0, 0, 0), bevel=0.02)
    # front wall stubs + door arch
    bx(a, "front stub L", (1.9, 0.5, 4.2), st, loc=(-2.05, -4.8, 0.25 + 2.1), bevel=0.04)
    bx(a, "front stub R", (1.9, 0.5, 2.6), st, loc=(2.05, -4.8, 0.25 + 1.3), bevel=0.04)
    C.arch(a, "door arch", 2.2, 2.6, 0.7, 0.4, dk, loc=(0, -4.8, 0.25), bevel=0.03)
    bx(a, "front lintel", (2.4, 0.5, 1.3), st, loc=(0, -4.8, 3.6), bevel=0.04)
    # bell gable on the left front stub
    bx(a, "bell pier L", (0.4, 0.5, 1.8), st, loc=(-2.6, -4.8, 5.15), bevel=0.03)
    bx(a, "bell pier R", (0.4, 0.5, 1.8), st, loc=(-1.5, -4.8, 5.15), bevel=0.03)
    C.slab(a, "bell cap", [(-0.55, 0), (0.55, 0), (0.0, 0.8)], 0.5, st, loc=(-2.05, -4.8, 6.05), axis="Y")
    C.lathe(a, "bell", [(0.05, 0.0), (0.3, 0.05), (0.38, -0.5), (0.0, -0.5)], brass, loc=(-2.05, -4.8, 5.8), sides=8)
    # altar and crypt hatch
    bx(a, "altar", (2.0, 0.9, 1.0), st, loc=(0, 3.7, 0.75), bevel=0.05)
    bx(a, "altar top", (2.2, 1.1, 0.12), dk, loc=(0, 3.7, 1.31), bevel=0.02)
    bx(a, "crypt hatch", (1.2, 1.2, 0.12), dk, loc=(0, 1.2, 0.31), rot=(0, 0, 8), bevel=0.02)
    bx(a, "crypt hatch ajar", (1.2, 0.9, 0.1), oak, loc=(0.3, 1.9, 0.5), rot=(35, 0, 8), bevel=0.01)
    # roof remains: rafters over the rear half
    for i, y in enumerate((1.5, 2.8, 4.0)):
        C.beam(a, f"rafter L {i}", (-3.1, y, 4.4), (0, y, 6.6), 0.2, 0.28, oak, bevel=0)
    C.beam(a, "ridge stub", (0, 1.4, 6.6), (0, 4.4, 6.6), 0.26, 0.26, oak, bevel=0)
    # rubble
    for i in range(10):
        ang = rng.uniform(0, 6.28)
        r = rng.uniform(3.4, 5.2)
        rk(a, f"rubble {i}", (rng.uniform(.5, 1.0), rng.uniform(.4, .8), rng.uniform(.3, .6)), st if i % 2 else dk,
           (r * math.cos(ang) * 0.7, r * math.sin(ang) * 1.1, 0), 40 + i)
    rk(a, "moss mound", (1.4, 1.0, 0.3), ms, (-2.0, 1.0, 0.25), 99)


# ------------------------------------------------------------------ wayshrine
def wayshrine(a, rng, w):
    st, dk, ms = _stones(w)
    brass, glow = pm(w, "brass"), pm(w, "lamp_glow")
    bx(a, "base", (1.8, 1.8, 0.3), dk, loc=(0, 0, 0.15), bevel=0.04)
    bx(a, "step", (1.3, 1.3, 0.2), st, loc=(0, 0, 0.4), bevel=0.03)
    bx(a, "pillar", (0.9, 0.9, 1.6), st, loc=(0, 0, 1.3), bevel=0.04)
    bx(a, "niche", (0.5, 0.2, 0.7), dk, loc=(0, -0.42, 1.5), bevel=0.01)
    C.roof(a, "roof", 1.4, 1.4, 0.55, dk, loc=(0, 0, 2.1), overhang=0.15, courses=3, thickness=0.1)
    C.cylinder(a, "bowl", 0.22, 0.12, brass, loc=(0, -0.55, 0.6), sides=10, bevel=0)
    C.cylinder(a, "flame", 0.07, 0.25, glow, loc=(0, -0.55, 0.78), sides=6, radius_top=0.01, bevel=0)
    C.cylinder(a, "niche candle", 0.05, 0.2, glow, loc=(0, -0.5, 1.25), sides=6, bevel=0)
    for i in range(4):
        rk(a, f"flank {i}", (0.4, 0.4, 0.35), ms if i % 2 else st, (-1.0 + (i % 2) * 2.0, -0.8 + (i // 2) * 1.6, 0), 10 + i)


# ------------------------------------------------------------------ crypt entrance
def crypt(a, rng, w):
    st, dk, ms = _stones(w)
    grass, oak = pm(w, "grass"), pm(w, "oak_dark")
    iron = pm(w, "iron")
    a_mound = C.rock(a, "mound", (9.0, 9.0, 3.4), grass, loc=(0, 1.8, 0), seed=7, detail=1, jag=0.06, flat_bottom=True)
    bx(a, "facade", (4.6, 0.9, 2.9), st, loc=(0, -2.4, 1.45), bevel=0.05)
    C.arch(a, "doorway", 1.6, 2.1, 1.0, 0.45, dk, loc=(0, -2.55, 0), bevel=0.03)
    bx(a, "sealed door", (1.6, 0.14, 2.0), oak, loc=(0, -2.1, 1.05), bevel=0.02)
    C.torus(a, "door ring", 0.16, 0.025, iron, loc=(0.3, -2.2, 1.0), rot=(90, 0, 0), seg=10, rseg=4)
    bx(a, "lintel stone", (3.0, 0.8, 0.5), st, loc=(0, -2.5, 3.15), bevel=0.05)
    for sx in (-1, 1):
        bx(a, f"flank stone {sx}", (0.7, 0.7, 2.6), dk, loc=(sx * 3.2, -3.0, 1.3), rot=(0, 3 * sx, 0), bevel=0.06)
        for k in range(3):
            bx(a, f"step {sx}{k}", (2.2 - k * 0.35, 0.7, 0.18), st, loc=(0, -3.2 - k * 0.7, 0.09 + (2 - k) * 0.0), bevel=0.02) if sx == 1 else None
    for i in range(6):
        rk(a, f"cap stone {i}", (0.6, 0.5, 0.35), st, (rng.uniform(-3, 3), rng.uniform(0.5, 4), 2.3 + rng.uniform(-0.3, 0.3)), 70 + i, jag=0.3, flat=False)
    for i in range(5):
        rk(a, f"scatter {i}", (0.5, 0.4, 0.3), dk, (rng.uniform(-4.2, 4.2), rng.uniform(-4.0, -3.4), 0), 80 + i)


# ------------------------------------------------------------------ giant ribcage
def ribcage(a, rng, w):
    bone = sm("bone", "#D9CFB4", 0.85)
    dk = pm(w, "stone_dark")
    ms = pm(w, "moss")
    n = 8
    spine = [(0, -5.2 + i * 1.4, 4.2 + 0.4 * math.sin(i * 0.5)) for i in range(n)]
    C.tube(a, "spine", spine, 0.2, bone, sides=6)
    for i, (x, y, z) in enumerate(spine):
        s = 1.0 - abs(i - n / 2.0 + 0.5) * 0.09
        for side in (-1, 1):
            # arc from the spine down to the ground
            pts = [(side * 4.2 * s * math.sin(math.radians(k * 15)), y + k * 0.06, z - 3.9 * (1 - math.cos(math.radians(k * 15))) / (1 - math.cos(math.radians(90)))) for k in range(0, 7)]
            pts = [(px, py, max(pz, 0.15)) for px, py, pz in pts]
            C.tube(a, f"rib {i}{'L' if side < 0 else 'R'}", pts, [0.17, 0.16, 0.15, 0.13, 0.1, 0.07, 0.03], bone, sides=5)
    # skull
    C.rock(a, "skull", (1.8, 2.4, 1.5), bone, loc=(0, -7.0, 0), seed=21, detail=1, jag=0.1)
    for sx in (-1, 1):
        C.cylinder(a, f"eye {sx}", 0.28, 0.2, dk, loc=(sx * 0.5, -8.15, 0.95), rot=(90, 0, 0), sides=8, bevel=0)
    for i in range(7):
        rk(a, f"vertebra {i}", (0.6, 0.5, 0.35), bone, (rng.uniform(-0.6, 0.6), 5.6 + rng.uniform(0, 1.4), 0), 120 + i, jag=0.15)
    rk(a, "grass tuft", (1.4, 1.0, 0.3), ms, (0.5, -6.0, 0), 33)


# ------------------------------------------------------------------ shipwreck
def shipwreck(a, rng, w):
    oak, oakd = pm(w, "oak"), pm(w, "oak_dark")
    cloth = pm(w, "thatch")
    st = pm(w, "stone_dark")
    # hull ribs in a tilted frame: build around x = beam, y = length
    L = 14.0
    tilt = 9.0
    for i in range(10):
        y = -L / 2 + i * (L / 9)
        t = (i / 9.0)
        half = 2.4 * math.sin(math.pi * (0.1 + 0.8 * t)) ** 0.6 + 0.2
        h = 2.6 - 0.8 * abs(t - 0.5)
        broken = (i in (2, 3, 7))
        left = [(-half * math.sin(math.radians(k)), y, 0.9 + h * (1 - math.cos(math.radians(k))) * 0.9) for k in range(90, -1, -18)]
        right = [(half * math.sin(math.radians(k)), y, 0.9 + h * (1 - math.cos(math.radians(k))) * 0.9) for k in range(0, 91, 18)]
        pts = left + right[1:]
        if broken:
            pts = pts[:4]
        C.tube(a, f"rib {i}", pts, 0.09, oakd, sides=4)
        C.beam(a, f"deck beam {i}", (-half, y, 0.9 + h * 0.9), (half, y, 0.9 + h * 0.9), 0.18, 0.16, oak, bevel=0) if not broken else None
    # keel and planking patches (hull boards on the intact side)
    C.beam(a, "keel", (0, -L / 2, 0.9), (0, L / 2, 0.9), 0.32, 0.3, oakd, bevel=0)
    for i in range(7):
        y0 = -L / 2 + 5.0 + i * 0.6 if i < 4 else -L / 2 + 1.5 + (i - 4) * 0.7
        for k in range(4):
            xs = -1 if i < 4 else 1
            C.beam(a, f"plank {i}{k}", (xs * (0.5 + k * 0.5), y0, 0.95 + k * 0.4), (xs * (0.75 + k * 0.55), y0 + 2.0, 1.05 + k * 0.45), 0.22, 0.06, oak, bevel=0)
    # bow/stern posts and mast stump
    C.beam(a, "stern post", (0, L / 2 - 0.1, 0.9), (0, L / 2 + 0.6, 4.4), 0.3, 0.3, oakd, bevel=0)
    C.beam(a, "stem", (0, -L / 2 + 0.1, 0.9), (0, -L / 2 - 1.4, 3.7), 0.3, 0.3, oakd, bevel=0)
    C.cylinder(a, "mast", 0.22, 5.2, oakd, loc=(0.1, -1.2, 3.2), rot=(0, 12, 0), sides=8, radius_top=0.14, bevel=0)
    C.banner(a, "torn sail", 2.2, 2.8, cloth, loc=(0.9, -1.0, 5.3), rot=(0, 0, 90), tail="swallow")
    # cargo and sand/rock
    for i in range(4):
        bx(a, f"crate {i}", (0.7, 0.7, 0.6), oak, loc=(rng.uniform(-1.4, 1.4), rng.uniform(-2.5, 2.5), 0.35), rot=(0, 0, rng.uniform(0, 90)), bevel=0.02)
    for i in range(6):
        rk(a, f"rock {i}", (0.9, 0.8, 0.5), st, (rng.uniform(-3.5, 3.5), rng.uniform(-6.5, 6.5), 0), 55 + i)


# ------------------------------------------------------------------ standing stones
def standing_stones(a, rng, w):
    st, dk, ms = _stones(w)
    n = 7
    for i, (x, y) in enumerate(ring_pts(n, 5.0)):
        h = rng.uniform(2.6, 3.6)
        yaw = math.degrees(math.atan2(y, x)) + 90
        rk(a, f"menhir {i}", (1.0, 0.7, h), st if i % 2 else dk, (x, y, 0), 200 + i, rot=(rng.uniform(-3, 3), rng.uniform(-3, 3), yaw), jag=0.12, flat=True)
    # one lintel pair
    p0 = ring_pts(n, 5.0)
    bx(a, "lintel", (3.6, 0.7, 0.5), dk, loc=((p0[0][0] + p0[1][0]) / 2, (p0[0][1] + p0[1][1]) / 2, 3.35), rot=(0, 0, 90 + 180 / n * 0 - 5), bevel=0.05)
    rk(a, "centre slab", (1.8, 1.1, 0.35), dk, (0, 0, 0), 250, jag=0.08)
    for i in range(6):
        rk(a, f"moss {i}", (0.5, 0.4, 0.2), ms, (rng.uniform(-6, 6), rng.uniform(-6, 6), 0), 260 + i)


def rune_dais(a, rng, w):
    st, dk = pm(w, "stone"), pm(w, "stone_dark")
    glow = pm("neutral", "moonstone_glow")
    C.cylinder(a, "dais base", 2.6, 0.3, dk, loc=(0, 0, 0.15), sides=8, bevel=0.04)
    C.cylinder(a, "dais top", 2.1, 0.2, st, loc=(0, 0, 0.4), sides=8, bevel=0.03)
    C.torus(a, "rune ring", 1.5, 0.05, glow, loc=(0, 0, 0.53), seg=16, rseg=4)
    for i, (x, y) in enumerate(ring_pts(3, 1.5, 90)):
        bx(a, f"pedestal {i}", (0.5, 0.5, 0.9), st, loc=(x, y, 0.5 + 0.45), bevel=0.04)
        C.gem(a, f"rune crystal {i}", 0.16, 0.3, 0.1, glow, loc=(x, y, 1.55), sides=6)
    C.gem(a, "centre sigil", 0.3, 0.6, 0.0, glow, loc=(0, 0, 0.8), sides=4)


# ------------------------------------------------------------------ hermit hut
def hermit_hut(a, rng, w):
    st, dk, ms = _stones(w)
    pl, thatch, oak, oakd = pm(w, "plaster"), pm(w, "thatch"), pm(w, "oak"), pm(w, "oak_dark")
    bx(a, "foundation", (3.8, 3.8, 0.3), dk, loc=(0, 0, 0.15), bevel=0.04)
    C.cylinder(a, "hut walls", 1.7, 2.2, pl, loc=(0, 0, 1.4), sides=10, bevel=0.03)
    C.cylinder(a, "roof", 2.35, 1.8, thatch, loc=(0, 0, 3.4), sides=10, radius_top=0.12, bevel=0.0)
    C.cylinder(a, "roof eave", 2.4, 0.15, thatch, loc=(0, 0, 2.55), sides=10, bevel=0)
    bx(a, "door", (0.9, 0.12, 1.7), oak, loc=(0, -1.68, 1.2), bevel=0.02)
    C.arch(a, "door frame", 1.0, 1.6, 0.2, 0.15, oakd, loc=(0, -1.72, 0.3), bevel=0.01)
    bx(a, "shutter", (0.6, 0.1, 0.6), oakd, loc=(1.3, -1.12, 1.7), rot=(0, 0, -40), bevel=0.01)
    bx(a, "chimney", (0.6, 0.6, 2.4), st, loc=(-1.1, 0.9, 2.6), bevel=0.04)
    for i in range(3):
        C.cylinder(a, f"log {i}", 0.14, 1.2, oak, loc=(2.2, -0.5 + i * 0.3, 0.18 + (i % 2) * 0.22), rot=(90, 0, 0), sides=6, bevel=0)
    for sx in (-1, 1):
        C.cylinder(a, f"rack post {sx}", 0.05, 1.6, oakd, loc=(-2.4 + sx * 0.5, -1.4, 0.8), sides=5, bevel=0)
    C.beam(a, "rack bar", (-2.9, -1.4, 1.5), (-1.9, -1.4, 1.5), 0.06, 0.06, oakd, bevel=0)
    for i in range(4):
        C.cylinder(a, f"herb {i}", 0.05, 0.4, thatch, loc=(-2.8 + i * 0.25, -1.4, 1.25), sides=5, radius_top=0.1, bevel=0)
    for i in range(5):
        rk(a, f"stone {i}", (0.5, 0.4, 0.3), st if i % 2 else dk, (rng.uniform(-3, 3), rng.uniform(-3.2, -2.5), 0), 300 + i)


# ------------------------------------------------------------------ cellar hatch
def cellar_hatch(a, rng, w):
    st, dk, ms = _stones(w)
    oak, oakd, thatch = pm(w, "oak"), pm(w, "oak_dark"), pm(w, "thatch")
    brick = sm("brick", "#8A5A44", 0.9)
    bx(a, "plinth", (3.2, 2.6, 0.4), dk, loc=(0, 0, 0.2), bevel=0.04)
    bx(a, "side wall L", (0.4, 2.2, 1.2), brick, loc=(-1.2, 0, 0.8), bevel=0.03)
    bx(a, "side wall R", (0.4, 2.2, 1.2), brick, loc=(1.2, 0, 0.8), bevel=0.03)
    bx(a, "door L", (1.0, 2.1, 0.12), oak, loc=(-0.5, 0, 1.5), rot=(-18, 0, 0), bevel=0.01)
    bx(a, "door R", (1.0, 2.1, 0.12), oak, loc=(0.5, 0, 1.5), rot=(-18, 0, 0), bevel=0.01)
    bx(a, "brace", (2.0, 0.1, 0.1), oakd, loc=(0, -0.1, 1.63), rot=(-18, 0, 0), bevel=0)
    for i in range(3):
        C.cylinder(a, f"barrel {i}", 0.5, 0.95, oakd, loc=(-2.4 + (i % 2) * 0.5, -0.9 + i * 0.95, 0.5), sides=10, radius_top=0.45, bevel=0.01)
        C.cylinder(a, f"hoop {i}", 0.52, 0.06, pm(w, "iron"), loc=(-2.4 + (i % 2) * 0.5, -0.9 + i * 0.95, 0.35), sides=10, bevel=0)
    C.rock(a, "hay stack", (1.8, 1.6, 1.3), thatch, loc=(2.6, 0.6, 0), seed=41, detail=1, jag=0.08)
    bx(a, "hay bale", (0.8, 0.5, 0.45), thatch, loc=(2.2, -1.1, 0.25), rot=(0, 0, 20), bevel=0.04)
    for i in range(3):
        rk(a, f"stone {i}", (0.4, 0.4, 0.25), dk, (rng.uniform(-1.6, 1.6), rng.uniform(-2.0, -1.5), 0), 330 + i)


# ------------------------------------------------------------------ old well
def old_well(a, rng, w):
    st, dk, ms = _stones(w)
    oak, oakd, rf = pm(w, "oak"), pm(w, "oak_dark"), pm(w, "roof_red")
    C.lathe(a, "well ring", [(0.75, 0), (1.15, 0), (1.15, 1.0), (0.75, 1.0), (0.75, 0)][:4], st, sides=14, bevel=0)
    C.cylinder(a, "well cap", 1.25, 0.15, dk, loc=(0, 0, 1.07), sides=14, bevel=0.02)
    C.cylinder(a, "shaft dark", 0.74, 0.1, dk, loc=(0, 0, 0.8), sides=14, bevel=0)
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.2, 0.2, 2.4), oak, loc=(sx * 1.05, 0, 2.2), bevel=0.02)
    C.cylinder(a, "winch", 0.14, 2.0, oakd, loc=(0, 0, 2.7), rot=(0, 90, 0), sides=8, bevel=0)
    C.roof(a, "roof", 2.8, 2.2, 0.9, rf, loc=(0, 0, 3.4), rot=(0, 0, 90), overhang=0.2, courses=3, thickness=0.1)
    C.cylinder(a, "rope", 0.03, 1.3, pm(w, "thatch"), loc=(0, 0, 2.0), sides=4, bevel=0)
    C.cylinder(a, "bucket", 0.16, 0.25, oakd, loc=(0, 0, 1.25), sides=8, radius_top=0.2, bevel=0)
    for i in range(7):
        ang = i * 51.0
        rk(a, f"ground stone {i}", (0.5, 0.4, 0.2), st if i % 2 else dk, (1.9 * math.cos(math.radians(ang)), 1.9 * math.sin(math.radians(ang)), 0), 350 + i)


# ------------------------------------------------------------------ bandit watch platform
def bandit_watch(a, rng, w):
    oak, oakd, cloth = pm(w, "oak"), pm(w, "oak_dark"), pm(w, "barn_red")
    st = pm(w, "stone_dark")
    H = 3.6
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.beam(a, f"leg {sx}{sy}", (sx * 1.4, sy * 1.4, 0), (sx * 1.1, sy * 1.1, H), 0.24, 0.24, oakd, bevel=0)
    for z in (1.2, 2.4):
        for sx in (-1, 1):
            C.beam(a, f"brace x {sx}{z}", (-1.3, sx * 1.25, z), (1.3, sx * 1.25, z + 0.8), 0.1, 0.1, oak, bevel=0)
    bx(a, "deck", (3.0, 3.0, 0.14), oak, loc=(0, 0, H), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"rail x {sx}", (3.0, 0.08, 0.1), oakd, loc=(0, sx * 1.4, H + 0.9), bevel=0)
        bx(a, f"rail y {sx}", (0.08, 3.0, 0.1), oakd, loc=(sx * 1.4, 0, H + 0.9), bevel=0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"post {sx}{sy}", (0.1, 0.1, 1.0), oakd, loc=(sx * 1.4, sy * 1.4, H + 0.55), bevel=0)
    bx(a, "awning", (3.4, 3.4, 0.08), cloth, loc=(0, 0, H + 2.2), rot=(6, 0, 0), bevel=0)
    for sx in (-1, 1):
        C.cylinder(a, f"awning post {sx}", 0.06, 2.2, oakd, loc=(sx * 1.5, 1.4, H + 1.1), sides=5, bevel=0)
    for i in range(7):
        bx(a, f"ladder rung {i}", (0.7, 0.07, 0.07), oak, loc=(0, -1.6 - i * 0.07, 0.4 + i * 0.5), bevel=0)
    for sx in (-1, 1):
        C.beam(a, f"ladder rail {sx}", (sx * 0.38, -1.5, 0.0), (sx * 0.38, -1.95, H), 0.07, 0.07, oak, bevel=0)
    for i in range(5):
        C.cylinder(a, f"palisade {i}", 0.14, 2.0, oakd, loc=(-3.0 + i * 0.3, 2.6, 1.0), sides=5, radius_top=0.05, bevel=0)
    for i in range(4):
        rk(a, f"stone {i}", (0.5, 0.4, 0.3), st, (rng.uniform(-2.6, 2.6), rng.uniform(-3.0, -2.4), 0), 380 + i)


PIECES = [
    make_piece("ruin-chapel", "Humans ruin chapel shell", "Ruined chapel shell with bell gable, round-headed door arch, broken nave walls, altar and crypt hatch (HUM-01).", "hum", chapel,
               col=[("nave floor", (6.6, 10.6, 0.5), (0, 0, 0.25)), ("wall W", (0.5, 9.6, 3.0), (-3, 0, 1.75)), ("wall E", (0.5, 9.6, 2.5), (3, 0, 1.5)),
                    ("rear wall", (6.0, 0.5, 4.0), (0, 4.8, 2.25)), ("front stub L", (1.9, 0.5, 4.0), (-2.05, -4.8, 2.25)), ("front stub R", (1.9, 0.5, 2.6), (2.05, -4.8, 1.55))],
               passable=[("door arch", (1.8, 1.2, 2.2), (0, -4.8, 1.7)), ("nave aisle", (2.0, 7.0, 2.2), (0, -0.5, 1.8))], nocol=["bell gable (decor)", "crypt hatch cover"]),
    make_piece("wayshrine", "Humans wayshrine", "Small roadside votive shrine with niche, candle bowl and tiled roof (HUM-01/02).", "hum", wayshrine,
               col=[("shrine", (1.8, 1.8, 2.4), (0, 0, 1.2))]),
    make_piece("crypt-entrance", "Humans barrow crypt entrance", "Grass barrow mound with stone facade, sealed wooden door, lintel and flank stones (HUM-03).", "hum", crypt,
               col=[("mound", (8.0, 7.0, 3.0), (0, 1.8, 1.5)), ("facade", (4.6, 0.9, 2.9), (0, -2.4, 1.45))]),
    make_piece("giant-ribcage", "Humans giant ribcage", "Giant skeleton: skull, spine and eight pairs of arched ribs, scattered vertebrae (HUM-04).", "hum", ribcage,
               col=[("skull", (1.8, 2.4, 1.5), (0, -7.0, 0.75))]),
    make_piece("shipwreck", "Humans beached shipwreck", "Beached hulk: ribs, partial planking, keel, mast stump, torn sail, cargo (HUM-05).", "hum", shipwreck, solid=False,
               col=[("keel", (1.6, 14, 1.2), (0, 0, 0.8))]),
    make_piece("standing-stones", "Humans standing stone ring", "Ring of seven menhirs with one lintel pair and a centre slab (HUM-06).", "hum", standing_stones,
               col=[("ring", (10.0, 10.0, 0.5), (0, 0, 0.25))]),
    make_piece("rune-dais", "Humans rune dais", "Octagonal stone dais with glowing rune ring and three pedestal crystals (HUM-06).", "hum", rune_dais,
               col=[("dais", (5.2, 5.2, 0.6), (0, 0, 0.3))]),
    make_piece("hermit-hut", "Humans hermit hut", "Round plaster hut with thatch cone roof, chimney, herb rack and log pile (HUM-07).", "hum", hermit_hut,
               col=[("hut", (3.6, 3.6, 3.0), (0, 0, 1.6))]),
    make_piece("cellar-hatch", "Humans cellar hatch", "Bulkhead cellar doors on a brick plinth, barrels and haystack as cover (HUM-08).", "hum", cellar_hatch,
               col=[("plinth", (3.2, 2.6, 1.4), (0, 0, 0.7))]),
    make_piece("old-well", "Humans old well", "Stone well ring with timber frame, winch, bucket and tiled roof (HUM-09).", "hum", old_well,
               col=[("well", (2.4, 2.4, 1.2), (0, 0, 0.6))]),
    make_piece("bandit-watch", "Humans bandit watch platform", "Timber watch platform with ladder, awning and palisade stubs (HUM-10).", "hum", bandit_watch,
               col=[("legs", (3.0, 3.0, 3.6), (0, 0, 1.8))]),
]
