"""Dwarves (Ironpeak palette) surprise pieces. Metres, Z up, front -Y. Max 6 materials per piece."""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, ring_pts, rune_glow, sm, wall


def _ice():
    return sm("ice", "#BFE3F0", 0.15)


def mine_shaft_entrance(a, rng, w):
    sl, sd, wood, iron, glow, snow = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "wood"), pm(w, "iron"), pm(w, "amber_glow"), pm(w, "snow")
    rk(a, "rock face", (9.0, 4.0, 5.5), sl, (0, 1.8, 0), 600, jag=0.14)
    rk(a, "rock L", (3.0, 3.0, 3.0), sd, (-4.2, 0, 0), 601)
    rk(a, "rock R", (3.0, 3.0, 3.5), sd, (4.2, 0, 0), 602)
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.4, 0.4, 3.0), wood, loc=(sx * 1.5, -1.6, 1.5), bevel=0.03)
    bx(a, "header", (3.8, 0.45, 0.45), wood, loc=(0, -1.6, 3.2), bevel=0.03)
    for sx in (-1, 1):
        C.beam(a, f"knee brace {sx}", (sx * 1.5, -1.6, 2.4), (sx * 0.8, -1.6, 3.2), 0.2, 0.2, wood, bevel=0)
    bx(a, "dark void", (2.6, 0.3, 2.8), iron, loc=(0, -1.2, 1.4), bevel=0)
    for sx in (-0.5, 0.5):
        C.beam(a, f"rail {sx}", (sx, -1.4, 0.05), (sx, -7.0, 0.05), 0.07, 0.07, iron, bevel=0)
    for i in range(7):
        bx(a, f"sleeper {i}", (1.6, 0.18, 0.08), wood, loc=(0, -1.8 - i * 0.8, 0.04), bevel=0)
    C.cylinder(a, "lantern", 0.15, 0.3, glow, loc=(1.1, -1.9, 2.5), sides=6, bevel=0)
    bx(a, "sign", (0.8, 0.06, 0.5), wood, loc=(-1.1, -1.9, 2.7), bevel=0.01)
    rk(a, "snow cap", (5.0, 2.5, 0.6), snow, (0, 1.8, 5.2), 603, flat=False)


def collapsed_rubble(a, rng, w):
    sl, sd, wood, iron, snow = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "wood"), pm(w, "iron"), pm(w, "stone")
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.4, 0.4, 3.0), wood, loc=(sx * 1.6, 0, 1.5), rot=(0, 6 * sx, 0), bevel=0.03)
    bx(a, "header broken", (2.2, 0.45, 0.45), wood, loc=(-1.0, 0, 3.0), rot=(0, 12, 0), bevel=0.03)
    for i in range(14):
        ang = rng.uniform(-70, 70)
        rk(a, f"rubble {i}", (rng.uniform(0.7, 1.8), rng.uniform(0.7, 1.4), rng.uniform(0.5, 1.4)), sl if i % 2 else sd,
           (rng.uniform(-2.2, 2.2), rng.uniform(-3.0, 0.8), rng.uniform(0, 1.2) * (1 if i > 5 else 0)), 610 + i, jag=0.3, flat=(i <= 5), rot=(0, 0, ang))
    for i in range(4):
        C.beam(a, f"broken timber {i}", (rng.uniform(-1.5, 1.5), -0.5, 0.8), (rng.uniform(-2, 2), -2.6, 1.6 + i * 0.2), 0.2, 0.2, wood, bevel=0)
    C.beam(a, "bent rail", (-0.5, -1.5, 0.9), (0.4, -4.5, 0.15), 0.07, 0.07, iron, bevel=0)
    rk(a, "dust pile", (3.0, 2.0, 0.4), snow, (0, -3.0, 0), 640)


def rune_stone(a, rng, w):
    sl, sd, glow, st = pm(w, "slate"), pm(w, "slate_dark"), rune_glow(), pm(w, "stone")
    rk(a, "monolith", (1.6, 1.0, 5.2), sl, (0, 0, 0), 620, jag=0.06, rot=(0, 0, 0))
    for i, z in enumerate((1.4, 2.4, 3.4)):
        bx(a, f"rune panel {i}", (0.6, 0.08, 0.5), glow, loc=(0, -0.55, z), bevel=0)
        bx(a, f"rune bar {i}", (0.35 + 0.1 * i, 0.09, 0.08), sd, loc=(0, -0.56, z), bevel=0)
    C.cylinder(a, "base ring", 2.4, 0.2, sd, loc=(0, 0, 0.1), sides=10, bevel=0.03)
    for i, (x, y) in enumerate(ring_pts(3, 1.8, 270)):
        bx(a, f"plinth {i}", (0.6, 0.6, 0.6), st, loc=(x, y - 0.4, 0.5), bevel=0.04)
        bx(a, f"plinth rune {i}", (0.3, 0.05, 0.25), glow, loc=(x, y - 0.72, 0.6), bevel=0)
    for i in range(4):
        rk(a, f"rubble {i}", (0.5, 0.4, 0.3), sd, (rng.uniform(-2.8, 2.8), rng.uniform(0.5, 2.5), 0), 625 + i)


def vault_door(a, rng, w):
    sl, sd, iron, brass, glow = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "iron"), pm(w, "copper"), rune_glow()
    rk(a, "cliff", (9.0, 3.0, 6.5), sl, (0, 1.4, 0), 650, jag=0.1)
    # stone door in a stepped frame (Doors-of-Durin style): no wheel, no spokes
    bx(a, "frame outer", (4.6, 0.8, 4.8), sd, loc=(0, -0.7, 2.4), bevel=0.05)
    bx(a, "door slab", (3.2, 0.5, 4.0), sl, loc=(0, -1.25, 2.1), bevel=0.04)
    bx(a, "door head", (3.8, 0.6, 0.5), sd, loc=(0, -1.2, 4.3), bevel=0.04)
    for sx in (-1, 1):
        bx(a, f"door jamb {sx}", (0.35, 0.6, 4.0), sd, loc=(sx * 1.75, -1.2, 2.1), bevel=0.03)
        for k in range(5):
            bx(a, f"door rune {sx}{k}", (0.12, 0.06, 0.3), glow, loc=(sx * 1.2, -1.52, 0.8 + k * 0.65), bevel=0)
    bx(a, "seam", (0.06, 0.06, 3.8), iron, loc=(0, -1.52, 2.1), bevel=0)
    for i, z in enumerate((1.6, 2.4, 3.2)):
        bx(a, f"bronze lock plate {i}", (0.35, 0.06, 0.35), brass, loc=(0.0, -1.55, z), bevel=0.02)
        C.gem(a, f"lock gem {i}", 0.1, 0.2, 0.02, glow, loc=(0.0, -1.6, z), rot=(90, 0, 0), sides=6)
    bx(a, "threshold", (3.4, 1.4, 0.25), sd, loc=(0, -1.8, 0.12), bevel=0.04)
    for sx in (-1, 1):
        bx(a, f"guard stone {sx}", (0.8, 0.8, 2.2), sd, loc=(sx * 3.2, -1.6, 1.1), bevel=0.05)


def cliff_hut(a, rng, w):
    sl, sd, wood, thatch, snow, iron = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "wood"), pm(w, "leather"), pm(w, "snow"), pm(w, "iron")
    rk(a, "ledge rock", (8.0, 6.0, 3.0), sd, (0, 1.0, 0), 660, jag=0.1)
    bx(a, "hut walls", (4.2, 3.4, 2.4), sl, loc=(-0.6, 0.6, 4.2), bevel=0.05)
    C.roof(a, "roof", 4.8, 4.0, 1.3, wood, loc=(-0.6, 0.6, 5.4), overhang=0.3, courses=3, thickness=0.12)
    bx(a, "snow roof", (4.8, 2.0, 0.12), snow, loc=(-0.6, 1.5, 6.3), rot=(-20, 0, 0), bevel=0)
    bx(a, "door", (0.9, 0.12, 1.8), wood, loc=(-0.6, -1.15, 3.9), bevel=0.02)
    bx(a, "balcony", (3.0, 1.4, 0.15), wood, loc=(2.0, -1.4, 3.1), bevel=0.02)
    for sx in (1.0, 3.2):
        C.beam(a, f"stilt {sx}", (sx, -1.9, 0.0), (sx, -1.9, 3.05), 0.2, 0.2, wood, bevel=0)
    bx(a, "balcony rail", (3.0, 0.08, 0.08), wood, loc=(2.0, -2.05, 3.9), bevel=0)
    bx(a, "chimney", (0.6, 0.6, 2.0), sd, loc=(-2.0, 1.0, 6.0), bevel=0.04)


def forge_ruin(a, rng, w):
    sl, sd, iron, copper, glow, wood = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "iron"), pm(w, "copper"), pm(w, "amber_glow"), pm(w, "wood")
    bx(a, "floor", (7.0, 6.0, 0.25), sd, loc=(0, 0, 0.125), bevel=0.03)
    wall(a, "wall back", (-3.4, 3.1), (3.4, 3.1), 3.2, 0.5, sl, rng, broken=0.5, base=0.25)
    wall(a, "wall W", (-3.4, -2.8), (-3.4, 2.8), 2.4, 0.5, sl, rng, broken=0.6, base=0.25)
    wall(a, "wall E", (3.4, -0.5), (3.4, 2.8), 1.8, 0.5, sl, rng, broken=0.5, base=0.25)
    bx(a, "flue breast", (1.8, 0.9, 3.6), sd, loc=(1.6, 2.35, 2.1), bevel=0.05)  # flue runs into the rock behind the ruin wall; no free-standing chimney
    bx(a, "hearth", (2.6, 1.6, 1.0), sl, loc=(1.6, 1.5, 0.75), bevel=0.05)
    bx(a, "hearth glow", (1.4, 0.2, 0.4), glow, loc=(1.6, 0.68, 0.7), bevel=0)
    C.cylinder(a, "anvil base", 0.35, 0.7, wood, loc=(-1.2, -0.3, 0.6), sides=8, bevel=0)
    bx(a, "anvil top", (1.1, 0.4, 0.3), iron, loc=(-1.2, -0.3, 1.1), bevel=0.03)
    C.wedge(a, "anvil horn", (0.5, 0.3, 0.3), iron, loc=(-1.9, -0.3, 1.1), rot=(0, 0, 90), bevel=0.01)
    bx(a, "bellows body", (0.8, 1.4, 0.5), wood, loc=(-0.3, 1.8, 0.55), rot=(0, 0, 20), bevel=0.05)
    C.beam(a, "bellows pipe", (0.2, 1.4, 0.7), (0.9, 1.2, 0.8), 0.14, 0.14, copper, bevel=0)
    C.cylinder(a, "quench trough", 0.6, 0.5, copper, loc=(-2.6, -1.8, 0.5), sides=10, bevel=0)
    for i in range(3):
        C.beam(a, f"fallen beam {i}", (-3, -2.5 + i * 0.4, 3.0), (rng.uniform(-1, 0.6), -1.0 + i * 0.9, 0.3), 0.22, 0.22, wood, bevel=0)
    for i in range(6):
        rk(a, f"rubble {i}", (0.6, 0.5, 0.4), sl if i % 2 else sd, (rng.uniform(-3.6, 3.6), rng.uniform(-3.4, -2.8), 0), 670 + i)


def ore_outcrop(a, rng, w):
    sl, sd, brass, copper, glow = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "brass"), pm(w, "copper"), pm(w, "amber_glow")
    rk(a, "main rock", (4.5, 3.5, 3.6), sl, (0, 0, 0), 680, jag=0.28)
    rk(a, "side rock", (2.6, 2.2, 2.2), sd, (-3.0, 0.8, 0), 681, jag=0.25)
    rk(a, "low rock", (2.4, 2.0, 1.4), sd, (2.8, -0.8, 0), 682, jag=0.25)
    for i in range(9):
        ang = rng.uniform(200, 340)
        C.gem(a, f"ore crystal {i}", rng.uniform(0.15, 0.3), rng.uniform(0.35, 0.8), 0.03,
              (glow if i % 4 == 0 else brass) if i % 3 else copper,
              loc=(2.2 * math.cos(math.radians(ang)) * 0.8, -1.6 + rng.uniform(-0.3, 0.2), 0.8 + rng.uniform(0, 1.8)),
              rot=(rng.uniform(-50, -20), rng.uniform(-25, 25), 0), sides=5)
    for i in range(6):
        rk(a, f"chips {i}", (0.35, 0.3, 0.2), sd, (rng.uniform(-3, 3), rng.uniform(-3, -2), 0), 690 + i)


def mine_cart(a, rng, w):
    iron, wood, sd, brass, copper = pm(w, "iron"), pm(w, "wood"), pm(w, "slate_dark"), pm(w, "brass"), pm(w, "copper")
    for sx in (-0.45, 0.45):
        C.beam(a, f"timber rail {sx}", (sx, -3.0, 0.14), (sx, 3.0, 0.14), 0.12, 0.12, wood, bevel=0)
        for k in range(6):
            bx(a, f"iron strap {sx}{k}", (0.14, 0.2, 0.03), iron, loc=(sx, -2.5 + k * 1.0, 0.21), bevel=0)
    for i in range(9):
        bx(a, f"sleeper {i}", (1.4, 0.2, 0.1), wood, loc=(0, -3.0 + i * 0.75, 0.05), bevel=0)
    bx(a, "cart body", (1.1, 1.5, 0.7), wood, loc=(0, 0, 0.85), bevel=0.05)
    for z in (0.65, 1.0):
        bx(a, f"cart band {z}", (1.14, 1.54, 0.06), iron, loc=(0, 0, z), bevel=0)
    bx(a, "cart rim", (1.25, 1.65, 0.1), wood, loc=(0, 0, 1.25), bevel=0.02)
    for sx in (-0.5, 0.5):
        for sy in (-0.5, 0.5):
            C.cylinder(a, f"wheel {sx}{sy}", 0.22, 0.1, sd, loc=(sx, sy, 0.3), rot=(0, 90, 0), sides=10, bevel=0)
    for i in range(7):
        C.gem(a, f"ore {i}", 0.14, 0.2, 0.03, brass if i % 2 else copper, loc=(rng.uniform(-0.35, 0.35), rng.uniform(-0.5, 0.5), 1.25 + rng.uniform(0, 0.15)), sides=5)
    bx(a, "buffer stop", (1.4, 0.3, 0.5), wood, loc=(0, 3.2, 0.3), bevel=0.03)


def ice_cave_mouth(a, rng, w):
    sl, sd, snow = pm(w, "slate"), pm(w, "slate_dark"), pm(w, "snow")
    ice = _ice()
    rk(a, "rock mass", (9.0, 5.0, 5.5), sl, (0, 1.8, 0), 700, jag=0.14)
    C.arch(a, "ice arch", 2.6, 2.6, 1.0, 0.7, ice, loc=(0, -1.4, 0), bevel=0.02)
    for i in range(9):
        x = -1.6 + i * 0.4
        h = 0.5 + rng.uniform(0, 0.9)
        C.cylinder(a, f"icicle {i}", 0.12, h, ice, loc=(x, -1.7, 2.75 - h / 2 + 0.2), sides=5, radius_top=0.0001 + 0.001, bevel=0)
    for i in range(5):
        C.gem(a, f"ice crystal {i}", 0.25, rng.uniform(0.8, 1.6), 0.05, ice, loc=(rng.uniform(-3.5, 3.5), rng.uniform(-2.4, -1.8), 0.4), rot=(rng.uniform(-25, 25), rng.uniform(-25, 25), 0), sides=5)
    rk(a, "snow drift", (4.5, 2.2, 0.9), snow, (-3.0, -1.8, 0), 710, flat=False)
    rk(a, "snow cap", (5.5, 3.0, 0.7), snow, (0, 1.8, 5.1), 711, flat=False)
    rk(a, "boulder", (1.5, 1.2, 1.0), sd, (3.6, -2.2, 0), 712)


def frozen_wreck(a, rng, w):
    """Ice-locked timber longship (Fell Winter style): clinker hull, one mast stump, dragon prow; no balloon, no engine."""
    wood, iron, snow, sd = pm(w, "wood"), pm(w, "iron"), pm(w, "snow"), pm(w, "slate_dark")
    ice = _ice()
    L = 13.0
    n = 9
    for i in range(n):
        y = -L / 2 + i * L / (n - 1)
        t = i / (n - 1)
        half = 1.5 * math.sin(math.pi * (0.06 + 0.88 * t)) ** 0.7 + 0.15
        rise = 0.9 + 1.2 * abs(t - 0.5) ** 2 * 4
        pts = [(-half * math.sin(math.radians(k)), y, 0.5 + rise * (1 - math.cos(math.radians(k)))) for k in range(90, -1, -22)] + \
              [(half * math.sin(math.radians(k)), y, 0.5 + rise * (1 - math.cos(math.radians(k)))) for k in range(22, 91, 22)]
        if i in (2, 6):
            pts = pts[:4]
        C.tube(a, f"rib {i}", pts, 0.1, wood, sides=4)
    C.beam(a, "keel", (0, -L / 2, 0.5), (0, L / 2, 0.5), 0.3, 0.25, wood, bevel=0)
    for side in (-1, 1):
        for k in range(3):
            C.beam(a, f"strake {side}{k}", (side * (0.5 + k * 0.4), -3.5, 0.7 + k * 0.55), (side * (0.7 + k * 0.45), 3.8, 0.8 + k * 0.6), 0.22, 0.06, wood, bevel=0)
    C.tube(a, "prow post", [(0, -L / 2, 0.5), (0, -L / 2 - 0.4, 2.0), (0, -L / 2 - 0.1, 3.4), (0, -L / 2 + 0.5, 3.7)], 0.16, wood, sides=5)
    C.tube(a, "stern post", [(0, L / 2, 0.5), (0, L / 2 + 0.5, 2.0), (0, L / 2 + 0.2, 3.0)], 0.14, wood, sides=5)
    C.cylinder(a, "mast stump", 0.2, 3.4, wood, loc=(0.0, -0.8, 2.0), rot=(0, 7, 0), sides=7, radius_top=0.15, bevel=0)
    for side in (-1, 1):
        C.torus(a, f"shield {side}", 0.3, 0.05, iron, loc=(side * 1.35, 2.0, 1.4), rot=(0, 90, 0), seg=10, rseg=4)
    bx(a, "thwart", (2.0, 0.2, 0.15), wood, loc=(0, 1.0, 1.2), bevel=0)
    bx(a, "thwart 2", (2.0, 0.2, 0.15), wood, loc=(0, 3.0, 1.2), bevel=0)
    rk(a, "ice mound L", (4.5, 6.5, 1.8), ice, (-2.8, -1.5, 0), 720, flat=True)
    rk(a, "ice mound R", (4.0, 6.0, 1.9), ice, (2.8, 2.5, 0), 721)
    rk(a, "snow drift", (4.5, 3.0, 0.9), snow, (0, -6.0, 0), 722, flat=False)
    rk(a, "rock", (1.5, 1.2, 1.0), sd, (3.8, -4.0, 0), 723)



PIECES = [
    make_piece("mine-shaft-entrance", "Dwarves mine shaft entrance", "Timber-framed mine mouth in a rock face with rails, sleepers, lantern and sign (DWA-01).", "dwa", mine_shaft_entrance,
               col=[("rock face", (9.0, 4.0, 5.0), (0, 1.8, 2.5))]),
    make_piece("collapsed-rubble", "Dwarves collapsed shaft rubble", "Collapsed mine mouth filled with rubble, broken timber and bent rail (DWA-01).", "dwa", collapsed_rubble,
               col=[("rubble", (4.4, 3.6, 1.6), (0, -1.2, 0.8))]),
    make_piece("rune-stone", "Dwarves rune stone", "Tall monolith with three glowing rune panels, base ring and plinths (DWA-03).", "dwa", rune_stone,
               col=[("monolith", (1.6, 1.0, 5.0), (0, 0, 2.5))]),
    make_piece("vault-door", "Dwarves vault door", "Stone vault door in a stepped frame with rune bands and three bronze lock plates in a cliff face (DWA-03/08).", "dwa", vault_door,
               col=[("cliff", (9.0, 3.0, 6.0), (0, 1.4, 3.0))]),
    make_piece("cliff-hut", "Dwarves cliff hut", "Slate hut on a rock ledge with stilted balcony, chimney and snow roof (DWA-04).", "dwa", cliff_hut,
               col=[("ledge", (8.0, 6.0, 3.0), (0, 1.0, 1.5)), ("hut", (4.2, 3.4, 2.4), (-0.6, 0.6, 4.2))]),
    make_piece("forge-ruin", "Dwarves abandoned forge", "Ruined forge: broken slate walls, tall chimney, hearth, anvil, bellows and quench trough (DWA-05).", "dwa", forge_ruin,
               col=[("floor", (7.0, 6.0, 0.5), (0, 0, 0.25)), ("hearth", (2.6, 1.6, 1.5), (1.6, 1.5, 0.75)), ("flue breast", (1.8, 0.9, 3.6), (1.6, 2.35, 2.1))]),
    make_piece("ore-outcrop", "Dwarves ore outcrop", "Rock cluster with brass, copper and glowing amber crystal veins (DWA-06).", "dwa", ore_outcrop,
               col=[("main rock", (4.5, 3.5, 3.0), (0, 0, 1.5))]),
    make_piece("mine-cart", "Dwarves mine cart on rails", "Timber ore cart with iron straps and brass ore on a wooden rail section with buffer stop (DWA-06).", "dwa", mine_cart,
               col=[("cart", (1.2, 1.6, 1.3), (0, 0, 0.65))]),
    make_piece("ice-cave-mouth", "Dwarves ice cave mouth", "Frozen cave arch with icicles, ice crystals, snow drift and boulder (DWA-07/08).", "dwa", ice_cave_mouth,
               col=[("rock mass", (9.0, 5.0, 5.0), (0, 1.8, 2.5))]),
    make_piece("frozen-wreck", "Dwarves frozen longship wreck", "Ice-locked timber longship: ribs, keel, strakes, prow post, mast stump, shields and ice mounds (DWA-02).", "dwa", frozen_wreck, solid=False,
               col=[("keel", (2.0, 13.0, 2.0), (0, 0, 1.6))]),
]
