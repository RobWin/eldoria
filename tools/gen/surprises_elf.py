"""Elves (Silverwood palette) surprise pieces. Metres, Z up, front -Y. Max 6 materials per piece."""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, ring_pts, sm


def hollow_tree(a, rng, w):
    bark, bd, glow, moss, leaf = pm(w, "bark_silver"), pm(w, "bark_dark"), pm(w, "teal_glow"), pm(w, "moss"), pm(w, "canopy")
    prof = [(2.6, 0), (2.1, 1.5), (1.9, 4.0), (2.0, 6.5), (2.4, 8.5), (2.0, 10.0), (0.0, 10.4)]
    C.lathe(a, "trunk", prof, bark, sides=14)
    for i in range(7):
        ang = i * 360 / 7 + 10
        C.beam(a, f"root {i}", (2.0 * math.cos(math.radians(ang)), 2.0 * math.sin(math.radians(ang)), 1.2),
               (3.9 * math.cos(math.radians(ang)), 3.9 * math.sin(math.radians(ang)), 0.1), 0.7, 0.5, bd, bevel=0)
    C.arch(a, "door frame", 1.5, 2.3, 0.5, 0.3, bd, loc=(0, -2.55, 0.0), bevel=0.02)
    bx(a, "door glow", (1.5, 0.1, 2.3), glow, loc=(0, -2.0, 1.15), bevel=0)
    for i in range(3):
        C.tube(a, f"spiral carve {i}", [(2.0 * math.cos(t), 2.0 * math.sin(t) - 0.3, 3.0 + i * 1.7 + t * 0.4) for t in [k * 0.5 for k in range(-3, 4)]], 0.06, glow, sides=4)
    for i in range(5):
        C.tube(a, f"vine {i}", [(2.2 * math.cos(i * 1.3), 2.2 * math.sin(i * 1.3), 9 - k * 1.4) for k in range(6)], 0.05, moss, sides=4)
    C.foliage(a, "crown stub", 2.6, leaf, loc=(0, 0, 10.3), seed=5, lobes=4)
    for i in range(4):
        rk(a, f"mossy stone {i}", (0.5, 0.4, 0.3), moss, (rng.uniform(-3.5, 3.5), rng.uniform(-4.5, -3.0), 0), 400 + i)


def canopy_platform(a, rng, w):
    bark, bd, wood, leaf, cloth = pm(w, "bark_silver"), pm(w, "bark_dark"), pm(w, "wood"), pm(w, "canopy"), pm(w, "cloth")
    C.lathe(a, "trunk", [(1.4, 0), (1.1, 4), (1.0, 9), (0.9, 12)], bark, sides=12)
    H = 8.0
    C.cylinder(a, "deck", 3.4, 0.2, wood, loc=(0, 0, H), sides=12, bevel=0.02)
    for i in range(8):
        ang = i * 45
        C.beam(a, f"strut {i}", (1.0 * math.cos(math.radians(ang)), 1.0 * math.sin(math.radians(ang)), H - 2.2),
               (3.0 * math.cos(math.radians(ang)), 3.0 * math.sin(math.radians(ang)), H - 0.1), 0.18, 0.18, bd, bevel=0)
    for i, (x, y) in enumerate(ring_pts(12, 3.3)):
        if abs(math.degrees(math.atan2(y, x)) + 90) < 20:
            continue
        C.cylinder(a, f"rail post {i}", 0.05, 1.0, bd, loc=(x, y, H + 0.6), sides=5, bevel=0)
    C.torus(a, "rail", 3.3, 0.04, bd, loc=(0, 0, H + 1.05), seg=18, rseg=4)
    for i in range(14):
        bx(a, f"ladder rung {i}", (0.6, 0.06, 0.06), wood, loc=(0, -1.3 - 0.0, 0.6 + i * 0.55), bevel=0)
    for sx in (-1, 1):
        C.beam(a, f"ladder rope {sx}", (sx * 0.3, -1.4, 0.2), (sx * 0.3, -1.4, H), 0.04, 0.04, cloth, bevel=0)
    NST = 22
    for k in range(NST):                      # spiral stair around the deck, outside radius 3.4 (collision hulls in PIECES)
        mid = -90.0 + (k + 0.5) * 360.0 / NST
        top = 0.355 * (k + 1)
        bx(a, f"stair step {k}", (1.2, 1.25, 0.3), wood, loc=(4.1 * math.cos(math.radians(mid)), 4.1 * math.sin(math.radians(mid)), top - 0.15), rot=(0, 0, mid), bevel=0)
    for sx in (-1, 1):
        C.cylinder(a, f"bridge post {sx}", 0.09, 1.3, bd, loc=(sx * 0.8, 3.45, H + 0.75), sides=5, bevel=0)
    for i in range(3):
        C.beam(a, f"roof rib {i}", (0, 0, H + 3.0), (2.4 * math.cos(math.radians(i * 120 + 30)), 2.4 * math.sin(math.radians(i * 120 + 30)), H + 1.2), 0.07, 0.07, bd, bevel=0)
    C.cylinder(a, "leaf awning", 2.7, 0.9, leaf, loc=(0, 0, H + 2.5), sides=10, radius_top=0.1, bevel=0)
    for i in range(3):
        rk(a, f"cache crate {i}", (0.5, 0.5, 0.4), wood, (rng.uniform(-1.5, 1.5), rng.uniform(0.0, 1.8), H + 0.3), 410 + i)


def rope_bridge(a, rng, w):
    wood, bd, cloth = pm(w, "wood"), pm(w, "bark_dark"), pm(w, "cloth")
    L = 15.0
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.cylinder(a, f"post {sx}{sy}", 0.18, 3.0, bd, loc=(sx * 0.0 + sx * 0.0 + (0 if False else 0) + sx * 0.0 + (sx * 0.0), sy * L / 2, 1.5), sides=6, bevel=0) if sx == 1 else None
    for e in (-1, 1):
        for s in (-0.8, 0.8):
            C.cylinder(a, f"end post {e}{s}", 0.17, 2.4, bd, loc=(s, e * (L / 2), 1.2), sides=6, bevel=0)
    n = 30
    for i in range(n):
        t = i / (n - 1)
        y = -L / 2 + t * L
        z = 1.0 - 0.9 * (1 - (2 * t - 1) ** 2) * 0 - 1.6 * (1 - (2 * t - 1) ** 2) * -1 * 0 + 0.0
        z = 2.0 - 1.6 * (1 - (2 * t - 1) ** 2)
        bx(a, f"plank {i}", (1.4, 0.32, 0.07), wood, loc=(0, y, z), bevel=0)
    for sx in (-1, 1):
        pts = [(sx * 0.75, -L / 2 + k / 10.0 * L, 2.0 - 1.6 * (1 - (2 * k / 10.0 - 1) ** 2) + 0.9) for k in range(11)]
        C.tube(a, f"hand rope {sx}", pts, 0.035, cloth, sides=4)
        pts2 = [(sx * 0.75, -L / 2 + k / 10.0 * L, 2.0 - 1.6 * (1 - (2 * k / 10.0 - 1) ** 2) - 0.04) for k in range(11)]
        C.tube(a, f"base rope {sx}", pts2, 0.04, cloth, sides=4)


def glow_cave_mouth(a, rng, w):
    st, bd, moss, glow, cr = pm(w, "stone"), pm(w, "bark_dark"), pm(w, "moss"), pm(w, "teal_glow"), pm(w, "moon_glow")
    for i, (x, y) in enumerate(ring_pts(7, 3.0, 20)):
        if y < -2.0:
            continue
        rk(a, f"cliff {i}", (3.6, 3.0, 4.5 + rng.uniform(0, 2)), st if i % 2 else bd, (x * 1.3, y + 1.0, 0), 420 + i, jag=0.2)
    C.arch(a, "cave arch", 2.6, 2.8, 1.2, 0.8, bd, loc=(0, -2.2, 0), bevel=0.03)
    for i in range(8):
        ang = rng.uniform(-70, 70)
        x = 2.3 * math.sin(math.radians(ang)) * 1.4
        C.gem(a, f"crystal {i}", rng.uniform(0.18, 0.35), rng.uniform(0.7, 1.5), 0.05, glow if i % 2 else cr, loc=(x, -2.9 + rng.uniform(-0.3, 0.3), 0.8 + rng.uniform(0, 1.8)), rot=(rng.uniform(-30, 30), rng.uniform(-30, 30), 0), sides=5)
    rk(a, "moss cap", (3.0, 2.6, 0.5), moss, (-2.5, -1.2, 3.6), 450, flat=False)


def crystal_vault_door(a, rng, w):
    st, bd, glow, cr, moss = pm(w, "stone"), pm(w, "bark_dark"), pm(w, "teal_glow"), pm(w, "moon_glow"), pm(w, "moss")
    rk(a, "cliff face", (8.0, 3.0, 6.0), st, (0, 1.2, 0), 460, jag=0.12)
    C.cylinder(a, "frame ring", 2.1, 0.5, bd, loc=(0, -0.5, 2.4), rot=(90, 0, 0), sides=20, bevel=0.03)
    C.cylinder(a, "door disc", 1.8, 0.4, st, loc=(0, -0.85, 2.4), rot=(90, 0, 0), sides=20, bevel=0.02)
    for i, (x, z) in enumerate(((0, 3.3), (-1.0, 1.9), (1.0, 1.9))):
        C.cylinder(a, f"socket {i}", 0.3, 0.2, bd, loc=(x, -1.1, z), rot=(90, 0, 0), sides=8, bevel=0)
        C.gem(a, f"crystal {i}", 0.2, 0.35, 0.05, glow if i != 1 else cr, loc=(x, -1.25, z), rot=(90, 0, 0), sides=6)
    C.torus(a, "inlay ring", 1.2, 0.05, glow, loc=(0, -1.07, 2.4), rot=(90, 0, 0), seg=18, rseg=4)
    for sx in (-1, 1):
        bx(a, f"step {sx}", (1.5, 1.2, 0.2), st, loc=(sx * 1.2, -1.8, 0.1), bevel=0.03)
    rk(a, "moss", (1.6, 1.0, 0.3), moss, (2.8, -1.0, 0), 461)


def moon_shrine(a, rng, w):
    st, bd, glow, cr, wat = pm(w, "stone"), pm(w, "bark_dark"), pm(w, "teal_glow"), pm(w, "moon_glow"), sm("moon pool", "#6FB7C9", 0.1)
    C.cylinder(a, "pool rim", 2.6, 0.35, st, loc=(0, 0, 0.18), sides=16, bevel=0.03)
    C.cylinder(a, "water", 2.2, 0.06, wat, loc=(0, 0, 0.36), sides=16, bevel=0)
    for sx in (-1, 1):
        bx(a, f"pillar {sx}", (0.5, 0.5, 4.2), st, loc=(sx * 1.6, 2.6, 2.1), bevel=0.05)
    pts = [(1.6 * math.cos(math.radians(t)), 2.6, 4.2 + 1.6 * math.sin(math.radians(t))) for t in range(0, 181, 20)]
    C.tube(a, "moon arch", pts, 0.18, st, sides=6)
    C.tube(a, "crescent", [(0.9 * math.cos(math.radians(t)), 2.6, 5.0 + 0.9 * math.sin(math.radians(t))) for t in range(40, 321, 40)], 0.07, cr, sides=4)
    bx(a, "altar", (1.2, 0.7, 0.9), st, loc=(0, 1.6, 0.45), bevel=0.04)
    C.gem(a, "altar gem", 0.2, 0.4, 0.05, glow, loc=(0, 1.6, 1.1), sides=6)
    for i, (x, y) in enumerate(ring_pts(5, 3.2, 20)):
        rk(a, f"rim stone {i}", (0.6, 0.5, 0.5), bd, (x, y - 0.4, 0), 470 + i)


def fairy_ring(a, rng, w):
    st, cap, glow, pet, moss = pm(w, "stone"), pm(w, "petal"), pm(w, "teal_glow"), pm(w, "petal"), pm(w, "moss")
    redcap = sm("mushroom cap", "#C2493D", 0.7)
    for i, (x, y) in enumerate(ring_pts(11, 3.0)):
        s = rng.uniform(0.7, 1.4)
        C.lathe(a, f"stem {i}", [(0.1 * s, 0), (0.08 * s, 0.4 * s), (0.1 * s, 0.6 * s)], cap, loc=(x, y, 0), sides=6)
        C.lathe(a, f"cap {i}", [(0.0, 0.85 * s), (0.28 * s, 0.7 * s), (0.4 * s, 0.55 * s), (0.0, 0.55 * s)][:3] + [(0.38 * s, 0.55 * s)], redcap if i % 3 else glow, loc=(x, y, 0.0), sides=7)
    for i, (x, y) in enumerate(ring_pts(4, 1.0, 45)):
        rk(a, f"centre stone {i}", (0.5, 0.4, 0.4 + 0.1 * i), st, (x, y, 0), 480 + i)
    C.gem(a, "centre glow", 0.18, 0.5, 0.05, glow, loc=(0, 0, 0.5), sides=5)
    for i in range(6):
        rk(a, f"moss {i}", (0.5, 0.4, 0.15), moss, (rng.uniform(-4, 4), rng.uniform(-4, 4), 0), 490 + i)


def spirit_totem(a, rng, w):
    st, bd, bark, glow, moss = pm(w, "stone"), pm(w, "bark_dark"), pm(w, "bark_silver"), pm(w, "moon_glow"), pm(w, "moss")
    C.cylinder(a, "plinth", 1.6, 0.6, st, loc=(0, 0, 0.3), sides=8, bevel=0.03)
    C.cylinder(a, "plinth top", 1.2, 0.3, bd, loc=(0, 0, 0.75), sides=8, bevel=0.02)
    # stag
    bx(a, "body", (0.7, 1.7, 0.8), bark, loc=(0, 0, 1.85), bevel=0.12)
    bx(a, "chest", (0.65, 0.6, 1.0), bark, loc=(0, -0.7, 2.25), bevel=0.12)
    bx(a, "neck", (0.35, 0.4, 1.0), bark, loc=(0, -0.95, 3.0), rot=(-20, 0, 0), bevel=0.06)
    bx(a, "head", (0.35, 0.7, 0.35), bark, loc=(0, -1.2, 3.55), bevel=0.06)
    for sx in (-1, 1):
        for y in (-0.55, 0.65):
            C.cylinder(a, f"leg {sx}{y}", 0.1, 1.0, bark, loc=(sx * 0.2, y, 1.3), sides=5, bevel=0)
        pts = [(sx * 0.1, -1.1, 3.7), (sx * 0.5, -1.0, 4.3), (sx * 0.9, -0.9, 4.9), (sx * 1.1, -0.8, 5.5)]
        C.tube(a, f"antler {sx}", pts, 0.05, bark, sides=4)
        C.tube(a, f"antler tine {sx}", [(sx * 0.5, -1.0, 4.3), (sx * 0.9, -1.2, 4.8)], 0.035, bark, sides=4)
    C.gem(a, "glow stone", 0.18, 0.35, 0.05, glow, loc=(0, -0.2, 2.5), sides=6)
    for i, (x, y) in enumerate(ring_pts(6, 2.4, 10)):
        rk(a, f"ring stone {i}", (0.5, 0.4, 0.5), st if i % 2 else moss, (x, y, 0), 500 + i)


def root_portal(a, rng, w):
    bd, bark, glow, moss, st = pm(w, "bark_dark"), pm(w, "bark_silver"), pm(w, "teal_glow"), pm(w, "moss"), pm(w, "stone")
    for sx in (-1, 1):
        C.tube(a, f"root arch {sx}", [(sx * 2.0 + sx * -0.5 * (k / 8.0) ** 2 * 3.0 + sx * 0.0, 0.0, k * 0.5) for k in range(0, 9)][:5] +
               [(sx * (2.0 - 0.9 * (j / 4.0)), 0.0, 2.0 + 2.4 * math.sin(math.radians(j * 22.5))) for j in range(1, 5)], [0.55, 0.5, 0.45, 0.4, 0.38, 0.3, 0.26, 0.22, 0.2], bd, sides=7)
    C.cylinder(a, "portal disc", 1.7, 0.08, glow, loc=(0, 0, 2.3), rot=(90, 0, 0), sides=18, radius_top=1.7, bevel=0)
    for i in range(6):
        ang = i * 60 + 20
        C.beam(a, f"ground root {i}", (2.0 * math.cos(math.radians(ang)), 2.0 * math.sin(math.radians(ang)), 0.16), (3.6 * math.cos(math.radians(ang)), 3.6 * math.sin(math.radians(ang)), 0.05), 0.4, 0.25, bark, bevel=0)
    for i in range(4):
        rk(a, f"moss {i}", (0.6, 0.5, 0.3), moss, (rng.uniform(-3.5, 3.5), rng.uniform(-3, 3), 0), 520 + i)
    for i in range(3):
        rk(a, f"stone {i}", (0.6, 0.5, 0.4), st, (rng.uniform(-3, 3), rng.uniform(1.5, 3.5), 0), 530 + i)


def ruined_moon_arch(a, rng, w):
    st, bd, moss, cr, glow = pm(w, "stone"), pm(w, "bark_dark"), pm(w, "moss"), pm(w, "moon_glow"), pm(w, "teal_glow")
    bx(a, "pillar L", (0.9, 0.9, 6.0), st, loc=(-2.2, 0, 3.0), bevel=0.06)
    bx(a, "pillar R", (0.9, 0.9, 3.4), st, loc=(2.2, 0, 1.7), rot=(0, 5, 0), bevel=0.06)
    pts = [(-2.2 + 2.2 * (1 - math.cos(math.radians(t))), 0, 6.0 + 1.3 * math.sin(math.radians(t))) for t in range(0, 91, 15)]
    C.tube(a, "arch stub", pts, 0.28, st, sides=6)
    bx(a, "fallen keystone", (1.0, 0.8, 0.8), st, loc=(1.0, -1.6, 0.4), rot=(0, 0, 30), bevel=0.05)
    bx(a, "fallen block", (1.4, 0.8, 0.6), st, loc=(2.6, -1.4, 0.3), rot=(0, 0, -12), bevel=0.05)
    for sx, sy in ((-1.5, -3.5), (1.8, -3.8)):
        bx(a, f"mirror plinth {sx}", (0.8, 0.8, 0.9), bd, loc=(sx, sy, 0.45), bevel=0.04)
        C.gem(a, f"mirror gem {sx}", 0.28, 0.5, 0.05, cr, loc=(sx, sy, 1.15), rot=(25, 0, 0), sides=4)
    C.tube(a, "beam hint", [(-1.5, -3.5, 1.4), (-1.0, -1.5, 3.0), (-0.2, 0, 4.8)], 0.025, glow, sides=4)
    for i in range(5):
        C.tube(a, f"vine {i}", [(-2.4 + 0.3 * i, 0.4, 6.0 - k * 0.9) for k in range(5)], 0.04, moss, sides=4)
    for i in range(4):
        rk(a, f"rubble {i}", (0.5, 0.4, 0.3), moss if i % 2 else st, (rng.uniform(-3, 3), rng.uniform(-2, 1), 0), 540 + i)


def _stair_hulls():
    n = 22
    out = []
    for k in range(n):
        a0 = math.radians(-90.0 + k * 360.0 / n)
        a1 = math.radians(-90.0 + (k + 1) * 360.0 / n)
        top = 0.355 * (k + 1)
        pts = [(r * math.cos(ang), r * math.sin(ang), z) for r in (3.5, 4.7) for ang in (a0, a1) for z in (top - 0.3, top)]
        out.append((f"stair {k}", pts))
    return out


def _bridge_hulls():
    L, n, out = 15.0, 8, []
    def zz(t):
        return 2.0 - 1.6 * (1 - (2 * t - 1) ** 2)
    for k in range(n):
        t0, t1 = k / n, (k + 1) / n
        y0, y1 = -L / 2 + t0 * L, -L / 2 + t1 * L
        out.append((f"span {k}", [(x, y, z) for x in (-0.7, 0.7) for (y, z) in ((y0, zz(t0) - 0.1), (y0, zz(t0) + 0.04), (y1, zz(t1) - 0.1), (y1, zz(t1) + 0.04))]))
    return out


FRONT = ("Front", "front", 0.0, -1.0, 0.0, 0)


PIECES = [
    make_piece("hollow-tree-door", "Elves hollow tree with glowing door", "Giant hollow trunk with carved glowing door slit, roots, spiral carvings and vines (ELF-01).", "elf", hollow_tree,
               col=[("jamb L", (1.6, 4.8, 9.0), (-1.6, 0, 4.5)), ("jamb R", (1.6, 4.8, 9.0), (1.6, 0, 4.5)),
                    ("back", (4.8, 2.4, 9.0), (0, 1.2, 4.5)), ("lintel", (1.6, 2.4, 6.6), (0, -1.2, 5.7))],
               passable=[("door lane", (1.5, 2.4, 2.3), (0, -1.2, 1.2))], nocol=["door glow slit (non-solid)", "spiral carvings", "vines"],
               snaps=[FRONT, ("door", "entrance", 0.0, -2.6, 0.0, 0)]),
    make_piece("canopy-platform", "Elves canopy platform", "Tree trunk with a round timber deck 8 m up, rope ladder, rail and leaf awning (ELF-02).", "elf", canopy_platform,
               col=[("trunk", (2.4, 2.4, 11.0), (0, 0, 5.5)), ("deck", (6.8, 6.8, 0.3), (0, 0, 8.0))], hulls=_stair_hulls(),
               nocol=["rope ladder (decor, replaced by the spiral stair)", "leaf awning", "rail", "cache crates"],
               snaps=[FRONT, ("stair foot", "stair", 4.1 * math.cos(math.radians(-90 + 8.2)), 4.1 * math.sin(math.radians(-90 + 8.2)), 0.0, 0),
                      ("bridge anchor", "bridge-end", 0.0, 3.45, 8.15, 90)]),
    make_piece("rope-bridge", "Elves rope bridge section", "15 m sagging plank bridge with end posts and rope rails (ELF-02).", "elf", rope_bridge, solid=False,
               col=[], hulls=_bridge_hulls(), nocol=["hand ropes", "base ropes", "end posts"],
               snaps=[FRONT, ("end A", "bridge-end", 0.0, -7.5, 2.0, 180), ("end B", "bridge-end", 0.0, 7.5, 2.0, 0)]),
    make_piece("glow-cave-mouth", "Elves glowing cave mouth", "Cliff arch with crystal clusters and moss cap (ELF-03/09).", "elf", glow_cave_mouth,
               col=[("wall L", (3.3, 6.0, 5.0), (-2.85, 1.0, 2.5)), ("wall R", (3.3, 6.0, 5.0), (2.85, 1.0, 2.5)), ("roof", (2.4, 6.0, 2.4), (0, 1.0, 3.8))],
               passable=[("tunnel lane", (2.4, 6.0, 2.6), (0, 1.0, 1.3))], nocol=["crystals", "moss cap", "cave arch trim"],
               snaps=[FRONT, ("tunnel mouth", "entrance", 0.0, -2.2, 0.0, 0), ("tunnel end", "interior-link", 0.0, 4.0, 0.0, 0)]),
    make_piece("crystal-vault-door", "Elves crystal vault door", "Round stone vault door in a cliff face with three crystal sockets (ELF-04).", "elf", crystal_vault_door,
               col=[("wall L", (3.0, 3.0, 5.0), (-2.5, 1.2, 2.5)), ("wall R", (3.0, 3.0, 5.0), (2.5, 1.2, 2.5)), ("lintel", (2.0, 3.0, 2.4), (0, 1.2, 3.8))],
               passable=[("vault lane", (2.0, 3.0, 2.3), (0, 1.2, 1.45))],
               nocol=["door disc and frame ring (opening door: set CanCollide=false when the vault opens)", "sockets and crystals", "steps (0.2 m, walkable)", "moss"],
               snaps=[FRONT, ("vault door", "entrance", 0.0, -1.0, 0.0, 0), ("vault inside", "interior-link", 0.0, 2.0, 0.0, 0)]),
    make_piece("moon-shrine", "Elves moon shrine", "Pool with moon arch, crescent, altar gem and rim stones (ELF-05).", "elf", moon_shrine,
               col=[("pool", (5.2, 5.2, 0.4), (0, 0, 0.2)), ("pillar L", (0.5, 0.5, 4.2), (-1.6, 2.6, 2.1)), ("pillar R", (0.5, 0.5, 4.2), (1.6, 2.6, 2.1)),
                    ("altar", (1.2, 0.7, 0.9), (0, 1.6, 0.45)), ("rim stone 0", (0.6, 0.5, 0.5), (3.007, 0.694, 0.25)), ("rim stone 1", (0.6, 0.5, 0.5), (-0.112, 2.798, 0.25)), ("rim stone 2", (0.6, 0.5, 0.5), (-3.076, 0.482, 0.25)), ("rim stone 3", (0.6, 0.5, 0.5), (-1.789, -3.053, 0.25)), ("rim stone 4", (0.6, 0.5, 0.5), (1.970, -2.922, 0.25))],
               nocol=["moon arch and crescent (above head height)", "altar gem", "water"], snaps=[FRONT]),
    make_piece("fairy-ring", "Elves fairy ring", "Ring of eleven mushrooms around four centre stones and a glow gem (ELF-06).", "elf", fairy_ring,
               col=[("centre", (2.0, 2.0, 0.6), (0, 0, 0.3)), ("mushroom 0", (0.3, 0.3, 0.7), (3.000, 0.000, 0.35)), ("mushroom 1", (0.3, 0.3, 0.7), (2.524, 1.622, 0.35)), ("mushroom 2", (0.3, 0.3, 0.7), (1.246, 2.729, 0.35)), ("mushroom 3", (0.3, 0.3, 0.7), (-0.427, 2.969, 0.35)), ("mushroom 4", (0.3, 0.3, 0.7), (-1.965, 2.267, 0.35)), ("mushroom 5", (0.3, 0.3, 0.7), (-2.878, 0.845, 0.35)), ("mushroom 6", (0.3, 0.3, 0.7), (-2.878, -0.845, 0.35)), ("mushroom 7", (0.3, 0.3, 0.7), (-1.965, -2.267, 0.35)), ("mushroom 8", (0.3, 0.3, 0.7), (-0.427, -2.969, 0.35)), ("mushroom 9", (0.3, 0.3, 0.7), (1.246, -2.729, 0.35)), ("mushroom 10", (0.3, 0.3, 0.7), (2.524, -1.622, 0.35))],
               nocol=["moss patches", "centre glow gem", "mushroom caps (above 0.7 m)"], snaps=[FRONT]),
    make_piece("spirit-totem", "Elves spirit stag totem", "Stag statue on an octagonal plinth with ring stones and glow stone (ELF-07).", "elf", spirit_totem,
               col=[("plinth", (3.2, 3.2, 1.0), (0, 0, 0.5))]),
    make_piece("root-portal", "Elves root portal", "Two roots forming an arch with a glowing portal disc (ELF-07).", "elf", root_portal,
               col=[("root L", (1.2, 1.4, 4.0), (-2.0, 0, 2.0)), ("root R", (1.2, 1.4, 4.0), (2.0, 0, 2.0))],
               passable=[("portal lane", (2.2, 1.4, 3.0), (0, 0, 1.7))], nocol=["glowing portal disc (non-solid)", "ground roots (flattened, under 0.2 m)", "moss and stones"], snaps=[FRONT, ("portal", "entrance", 0.0, -1.0, 0.0, 0)]),
    make_piece("ruined-moon-arch", "Elves ruined moon arch", "Broken moon arch with fallen blocks and two mirror plinths with gems (ELF-08).", "elf", ruined_moon_arch,
               col=[("pillar L", (0.9, 0.9, 6.0), (-2.2, 0, 3.0)), ("pillar R", (0.9, 0.9, 3.4), (2.2, 0, 1.7))],
               passable=[("arch lane", (3.0, 2.0, 5.0), (0, 0, 2.6))], nocol=["vines", "mirror gems"]),
]
