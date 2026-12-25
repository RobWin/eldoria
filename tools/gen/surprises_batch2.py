"""Batch 2: orc fortress/siege/camp pieces, dwarf hall pieces, human interior props.
Metres, Z up, front -Y, single mesh per id, <= 6 materials. Lore: LORE-RULEBOOK.md (crude, spiked, rusted, no machined parts)."""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, ring_pts, rune_glow, sm


def spike(a, name, p0, p1, r, mat):
    C.tube(a, name, [p0, p1], [r, 0.0], mat, sides=4)


def O(w):
    return dict(bs=pm(w, "basalt"), ash=pm(w, "ash"), rust=pm(w, "rust"), bone=pm(w, "bone"), iron=pm(w, "iron"), red=pm(w, "red_cloth"),
                hide=pm(w, "hide"), wood=pm(w, "wood"), fire=pm(w, "lava_glow"))


# ------------------------------------------------------------------ orcs
def spiked_tower(a, rng, w):
    """Lean-and-spike pass: crooked stack, uneven spikes, broken teeth, timber props, torn banner (LORE-RULEBOOK: crude, asymmetric)."""
    m = O(w)
    rr = rng.uniform
    bx(a, "plinth", (6.4, 5.8, 1.0), m["bs"], loc=(0.1, 0.0, 0.5), rot=(0, 0, 3), bevel=0.05)
    # (width, height, z, offset xy, tilt rx/ry, yaw): every section leans a little further to the north-east
    secs = [(5.0, 4.5, 1.0, (0.0, 0.0), (0.0, 0.0), 0), (4.3, 4.0, 5.3, (0.25, -0.15), (1.5, -2.0), 6),
            (3.6, 3.4, 9.1, (0.75, -0.35), (3.5, -3.0), -5)]
    for i, (sw, h, z, off, (rx, ry), yaw) in enumerate(secs):
        bx(a, f"section {i}", (sw, sw * rr(0.95, 1.05), h), m["bs"] if i % 2 == 0 else m["ash"],
           loc=(off[0], off[1], z + h / 2), rot=(rx, ry, yaw), bevel=0.05)
        bx(a, f"iron band {i}", (sw + 0.2, sw + 0.2, 0.25), m["iron"], loc=(off[0], off[1], z + h * rr(0.35, 0.65)),
           rot=(rx + rr(-2, 2), ry + rr(-2, 2), yaw + rr(-4, 4)), bevel=0)
    # timber props shoring the leaning side
    for i, (x, y) in enumerate(((2.9, -0.6), (2.6, 1.1))):
        bx(a, f"prop {i}", (0.3, 0.3, 5.2), m["wood"], loc=(x + 0.5, y, 2.3), rot=(0, 24, 0), bevel=0.02)
    bx(a, "prop brace", (0.25, 2.2, 0.25), m["wood"], loc=(3.1, 0.3, 3.4), rot=(0, 0, 0), bevel=0)
    # spikes: uneven length and angle, a few drooping
    for i in range(20):
        ang = i * (360 / 20) + rr(-9, 9)
        z = 2.0 + rr(0, 11.5)
        sec = secs[0] if z < 5.3 else secs[1] if z < 9.1 else secs[2]
        r0 = sec[0] / 2 - 0.1
        d = (math.cos(math.radians(ang)), math.sin(math.radians(ang)))
        ln = rr(0.8, 2.3)
        spike(a, f"spike {i}", (sec[3][0] + d[0] * r0, sec[3][1] + d[1] * r0, z),
              (sec[3][0] + d[0] * (r0 + ln), sec[3][1] + d[1] * (r0 + ln), z + rr(-0.7, 1.1)), rr(0.12, 0.2), m["iron"] if i % 3 else m["rust"])
    # broken, toothed crown
    cx, cy = secs[2][3]
    bx(a, "crown deck", (4.4, 4.2, 0.4), m["bs"], loc=(cx, cy, 13.0), rot=(3.5, -3.0, -5), bevel=0.04)
    for i, (x, y) in enumerate(ring_pts(8, 2.0, 22.5)):
        if i == 5:
            rk(a, "fallen tooth", (0.7, 0.6, 0.4), m["bs"], (cx + x * 1.3, cy + y * 1.3, 0.0), 1301)
            continue
        h = rr(0.7, 1.7)
        bx(a, f"tooth {i}", (rr(0.6, 0.9), rr(0.6, 0.9), h), m["bs"], loc=(cx + x, cy + y, 13.2 + h / 2),
           rot=(rr(-5, 5), rr(-5, 5), math.degrees(math.atan2(y, x)) + rr(-10, 10)), bevel=0.02)
        if i % 2 == 0:
            spike(a, f"tooth spike {i}", (cx + x, cy + y, 13.2 + h), (cx + x + rr(-0.2, 0.2), cy + y + rr(-0.2, 0.2), 13.2 + h + rr(0.6, 1.4)), 0.13, m["iron"])
    C.cylinder(a, "brazier", 0.6, 0.35, m["iron"], loc=(cx, cy, 13.4), rot=(4, -3, 0), sides=7, radius_top=0.8, bevel=0)
    C.gem(a, "flame", 0.4, 1.1, 0.0, m["fire"], loc=(cx, cy, 13.7), sides=5)
    # askew iron door with planks, skulls on the sill
    bx(a, "door", (1.7, 0.25, 2.6), m["iron"], loc=(-0.2, -2.55, 2.3), rot=(0, 0, -3), bevel=0.03)
    for i in range(3):
        bx(a, f"door plank {i}", (0.4, 0.08, 2.4), m["wood"], loc=(-0.65 + i * 0.45, -2.72, 2.3), rot=(0, 0, -3), bevel=0)
    C.banner(a, "banner", 1.0, 2.6, m["red"], loc=(2.6, -1.3, 10.6), rot=(0, 0, 12), tail="swallow")
    for i in range(3):
        rk(a, f"skull {i}", (0.4, 0.45, 0.35), m["bone"], (-1.6 + i * 1.5, -3.3 + rr(-0.2, 0.2), 1.0), 1300 + i, flat=False, detail=0)


def iron_gate(a, rng, w):
    """Lean-and-spike pass: unequal towers (one leaning, one broken), bent bars, crooked lintel, spiked palisade stubs."""
    m = O(w)
    rr = rng.uniform
    # left tower: tall, leaning outward; right tower: shorter, jagged break
    bx(a, "gate tower -1", (3.0, 3.4, 9.2), m["bs"], loc=(-4.8, 0, 4.6), rot=(0, -3.5, 2), bevel=0.05)
    bx(a, "tower cap -1", (3.7, 4.1, 0.6), m["ash"], loc=(-5.1, 0.0, 9.5), rot=(0, -3.5, 2), bevel=0.04)
    for k in range(3):
        h = rr(0.7, 1.3)
        bx(a, f"tooth -1 {k}", (0.8, 0.8, h), m["bs"], loc=(-5.1 - 1.1 + k * 1.1, -1.4, 9.8 + h / 2), rot=(0, -3.5, rr(-8, 8)), bevel=0.02)
    bx(a, "gate tower 1", (3.1, 3.3, 7.4), m["bs"], loc=(4.5, 0, 3.7), rot=(0, 1.5, -3), bevel=0.05)
    for k in range(3):
        bx(a, f"broken top {k}", (rr(0.7, 1.1), rr(0.8, 1.2), rr(0.5, 1.3)), m["bs"], loc=(3.6 + k * 0.9, rr(-0.8, 0.8), 7.8 + 0.3 * (k % 2)), rot=(rr(-8, 8), rr(-8, 8), rr(0, 40)), bevel=0.02)
    for k in range(4):
        rk(a, f"fallen block {k}", (0.8, 0.7, 0.5), m["bs"], (5.6 + rr(-1, 2), -2.4 + rr(-0.6, 0.6), 0), 1340 + k)
    # spikes on both towers: uneven, some bent downward
    for sx, cx, top in ((-1, -4.8, 9.0), (1, 4.5, 7.2)):
        for k in range(7):
            x = cx + rr(-1.3, 1.3)
            z = rr(2.5, top - 0.8)
            spike(a, f"tower spike {sx}{k}", (x, -1.65, z), (x + rr(-0.3, 0.3), -1.65 - rr(0.8, 1.8), z + rr(-0.7, 0.9)), rr(0.11, 0.17), m["iron"] if k % 3 else m["rust"])
    # lintel sagging to the left, skull and an iron arch ring that does not quite close
    bx(a, "lintel", (7.2, 3.0, 1.6), m["bs"], loc=(-0.2, 0, 7.6), rot=(0, 2.5, -1), bevel=0.05)
    pts = [(2.8 * math.cos(math.radians(t)) + rr(-0.12, 0.12), -0.2, 5.0 + 1.5 * math.sin(math.radians(t)) + rr(-0.12, 0.12)) for t in range(0, 181, 20)]
    C.tube(a, "arch ring", pts, 0.3, m["iron"], sides=5)
    for i in range(9):
        if i == 6:
            continue                                                  # one bar torn out
        x = -2.6 + i * 0.65 + rr(-0.05, 0.05)
        top = 5.0 + 1.4 * math.sqrt(max(0.0, 1 - ((x) / 2.8) ** 2)) - (rr(0.0, 0.9) if i in (2, 7) else 0.0)
        bx(a, f"bar {i}", (0.14, 0.14, top - 0.2), m["iron"], loc=(x, -0.3, (top - 0.2) / 2 + 0.2), rot=(rr(-5, 5) if i in (2, 7) else 0.0, rr(-3, 3), 0), bevel=0)
        spike(a, f"bar tip {i}", (x, -0.3, top), (x, -0.3, top + rr(0.3, 0.7)), 0.1, m["iron"])
    for z, tilt in ((1.4, 2.0), (3.2, -3.0), (4.8, 1.5)):
        bx(a, f"cross bar {z}", (5.6, 0.18, 0.18), m["rust"], loc=(0, -0.3, z), rot=(0, tilt, 0), bevel=0)
    C.rock(a, "gate skull", (0.9, 1.0, 0.8), m["bone"], loc=(-0.3, -1.6, 7.0), seed=1310, detail=0, jag=0.08, flat_bottom=False)
    # crude palisade stubs running off to both sides
    for sx in (-1, 1):
        for k in range(4):
            x = sx * (6.9 + k * 0.55)
            h = rr(2.0, 3.4)
            ln = (x, rr(-0.4, 0.4), 0)
            bx(a, f"stake {sx}{k}", (0.34, 0.34, h), m["wood"], loc=(x, ln[1], h / 2), rot=(rr(-5, 5), rr(-7, 7), 0), bevel=0)
            spike(a, f"stake tip {sx}{k}", (x, ln[1], h), (x, ln[1], h + 0.6), 0.17, m["wood"])
    for i in range(5):
        rk(a, f"rubble {i}", (0.8, 0.7, 0.4), m["ash"], (rng.uniform(-6, 6), rng.uniform(-3, -2), 0), 1320 + i)


def siege_ram(a, rng, w):
    m = O(w)
    L = 7.0
    for sx in (-1, 1):
        for y in (-2.2, 2.2):
            C.cylinder(a, f"wheel {sx}{y}", 0.55, 0.18, m["wood"], loc=(sx * 1.35, y, 0.55), rot=(0, 90, 0), sides=10, bevel=0)
            C.cylinder(a, f"hub {sx}{y}", 0.12, 0.3, m["iron"], loc=(sx * 1.35, y, 0.55), rot=(0, 90, 0), sides=6, bevel=0)
        bx(a, f"frame beam {sx}", (0.22, L, 0.22), m["wood"], loc=(sx * 1.1, 0, 1.4), bevel=0.02)
    for y in (-2.8, 0, 2.8):
        bx(a, f"post pair {y}", (2.4, 0.22, 0.22), m["wood"], loc=(0, y, 1.4), bevel=0.02)
        for sx in (-1, 1):
            bx(a, f"upright {sx}{y}", (0.2, 0.2, 1.6), m["wood"], loc=(sx * 1.1, y, 2.2), bevel=0.02)
    C.roof(a, "hide roof", L, 2.8, 0.9, m["hide"], loc=(0, 0, 3.0), rot=(0, 0, 90), overhang=0.2, courses=2, thickness=0.08)
    C.cylinder(a, "ram log", 0.3, L + 1.6, m["wood"], loc=(0, 0.4, 1.9), rot=(90, 0, 0), sides=8, bevel=0)
    C.cylinder(a, "iron cap", 0.36, 0.7, m["iron"], loc=(0, -(L + 1.6) / 2 + 0.7, 1.9), rot=(90, 0, 0), sides=8, bevel=0)
    for sx in (-1, 1):
        spike(a, f"cap horn {sx}", (sx * 0.2, -4.5, 2.1), (sx * 0.6, -5.2, 2.5), 0.1, m["iron"])
    for y in (-1.0, 1.0):
        C.beam(a, f"sling {y}", (0, y, 2.9), (0, y, 2.1), 0.05, 0.05, m["rust"], bevel=0)
    C.cylinder(a, "skull mark", 0.01, 0.01, m["bone"], loc=(0, 0, 0), sides=3, bevel=0) if False else None


def catapult(a, rng, w):
    m = O(w)
    bx(a, "base frame", (2.6, 4.2, 0.35), m["wood"], loc=(0, 0, 0.9), bevel=0.03)
    for sx in (-1, 1):
        for y in (-1.5, 1.5):
            C.cylinder(a, f"wheel {sx}{y}", 0.7, 0.2, m["wood"], loc=(sx * 1.4, y, 0.7), rot=(0, 90, 0), sides=10, bevel=0)
        C.beam(a, f"upright {sx}", (sx * 1.0, 0.4, 1.0), (sx * 0.9, 0.4, 3.6), 0.3, 0.3, m["wood"], bevel=0)
        C.beam(a, f"strut {sx}", (sx * 1.0, -1.4, 1.0), (sx * 0.95, 0.3, 3.3), 0.2, 0.2, m["wood"], bevel=0)
    bx(a, "axle beam", (2.2, 0.3, 0.3), m["wood"], loc=(0, 0.4, 3.5), bevel=0.02)
    C.beam(a, "throwing arm", (0, 1.6, 1.4), (0, -2.8, 4.6), 0.28, 0.28, m["wood"], bevel=0)
    C.cylinder(a, "bucket", 0.55, 0.45, m["iron"], loc=(0, -2.9, 4.5), sides=8, radius_top=0.65, bevel=0)
    for i in range(3):
        rk(a, f"boulder {i}", (0.6, 0.6, 0.5), m["ash"], (-0.6 + i * 0.6, 2.5, 0.0), 1340 + i)
    C.tube(a, "rope", [(0, 1.6, 1.4), (0, 2.2, 1.0), (0, 2.6, 0.4)], 0.04, m["hide"], sides=4)
    C.cylinder(a, "winch", 0.25, 1.6, m["wood"], loc=(0, 2.2, 1.2), rot=(0, 90, 0), sides=8, bevel=0)
    spike(a, "arm tip spike", (0, -2.9, 4.9), (0, -3.1, 5.6), 0.09, m["iron"])


def prison_cage(a, rng, w):
    m = O(w)
    bx(a, "floor", (3.0, 3.0, 0.3), m["wood"], loc=(0, 0, 0.15), bevel=0.02)
    for x, y in ((-1.4, -1.4), (1.4, -1.4), (-1.4, 1.4), (1.4, 1.4)):
        bx(a, f"post {x}{y}", (0.2, 0.2, 3.0), m["iron"], loc=(x, y, 1.8), bevel=0)
    for z in (0.5, 3.3):
        for sx in (-1, 1):
            bx(a, f"rail x {z}{sx}", (3.0, 0.14, 0.14), m["iron"], loc=(0, sx * 1.4, z), bevel=0)
            bx(a, f"rail y {z}{sx}", (0.14, 3.0, 0.14), m["iron"], loc=(sx * 1.4, 0, z), bevel=0)
    for i in range(7):
        t = -1.2 + i * 0.4
        for sx in (-1, 1):
            bx(a, f"bar a {i}{sx}", (0.1, 0.1, 2.8), m["rust"], loc=(t, sx * 1.4, 1.9), bevel=0)
            bx(a, f"bar b {i}{sx}", (0.1, 0.1, 2.8), m["rust"], loc=(sx * 1.4, t, 1.9), bevel=0)
    for i in range(4):
        spike(a, f"roof spike {i}", (-1.2 + i * 0.8, 0, 3.4), (-1.2 + i * 0.8, 0, 4.3), 0.12, m["iron"])
    C.cylinder(a, "chain", 0.05, 1.0, m["iron"], loc=(0, 0, 3.9), sides=4, bevel=0)
    for i in range(4):
        rk(a, f"bone {i}", (0.5, 0.14, 0.14), m["bone"], (rng.uniform(-0.9, 0.9), rng.uniform(-0.9, 0.9), 0.3), 1350 + i, jag=0.05)
    C.rock(a, "skull", (0.35, 0.4, 0.3), m["bone"], loc=(0.6, 0.5, 0.3), seed=1360, detail=0, jag=0.08, flat_bottom=False)


def forge_pit(a, rng, w):
    m = O(w)
    C.cylinder(a, "pit rim", 2.2, 0.5, m["bs"], loc=(0, 0, 0.25), sides=9, bevel=0.03)
    C.cylinder(a, "coals", 1.6, 0.08, m["fire"], loc=(0, 0, 0.52), sides=9, bevel=0)
    bx(a, "bellows", (0.9, 1.6, 0.6), m["hide"], loc=(-2.6, 0.4, 0.5), rot=(0, 0, 20), bevel=0.05)
    C.beam(a, "bellows pipe", (-2.1, 0.2, 0.7), (-1.0, 0.0, 0.7), 0.14, 0.14, m["iron"], bevel=0)
    C.cylinder(a, "anvil stump", 0.4, 0.7, m["wood"], loc=(2.8, -0.5, 0.35), sides=7, bevel=0)
    bx(a, "anvil", (1.0, 0.45, 0.4), m["iron"], loc=(2.8, -0.5, 0.9), rot=(0, 0, 10), bevel=0.04)
    C.cylinder(a, "quench barrel", 0.5, 0.8, m["wood"], loc=(1.6, 2.2, 0.4), sides=8, bevel=0)
    for i in range(3):
        C.beam(a, f"rusted blade {i}", (-1.0 + i * 0.5, -2.6, 0.1), (-0.6 + i * 0.5, -2.2, 1.2), 0.1, 0.03, m["iron"], bevel=0)
    for x, y in ((-1.8, -1.8), (1.8, -1.8)):
        C.cylinder(a, "post", 0.12, 2.4, m["wood"], loc=(x, y, 1.2), sides=5, bevel=0)
    C.beam(a, "hood bar", (-1.8, -1.8, 2.4), (1.8, -1.8, 2.4), 0.14, 0.14, m["wood"], bevel=0)
    C.banner(a, "scrap banner", 0.8, 1.2, m["hide"], loc=(0, -1.8, 2.3), tail="swallow")
    for i in range(4):
        rk(a, f"slag {i}", (0.5, 0.4, 0.3), m["bs"], (rng.uniform(-3.5, 3.5), rng.uniform(-3.5, 3.5), 0), 1370 + i)


def scaffold_lift(a, rng, w):
    m = O(w)
    H = 9.0
    for x, y in ((-2, -1.6), (2, -1.6), (-2, 1.6), (2, 1.6)):
        C.cylinder(a, f"post {x}{y}", 0.18, H, m["wood"], loc=(x, y, H / 2), sides=6, bevel=0)
    for z in (3.0, 6.0, 9.0):
        for sy in (-1.6, 1.6):
            bx(a, f"beam x {z}{sy}", (4.4, 0.2, 0.2), m["wood"], loc=(0, sy, z), bevel=0.01)
        for sx in (-2, 2):
            bx(a, f"beam y {z}{sx}", (0.2, 3.4, 0.2), m["wood"], loc=(sx, 0, z), bevel=0.01)
    for sy in (-1.6, 1.6):
        C.beam(a, f"diag {sy}", (-2, sy, 0.2), (2, sy, 6.0), 0.14, 0.14, m["wood"], bevel=0)
    C.cylinder(a, "lift wheel", 1.2, 0.3, m["wood"], loc=(0, 0, H + 0.8), rot=(0, 90, 0), sides=12, bevel=0)
    for i in range(6):
        ang = i * 60
        C.beam(a, f"spoke {i}", (0, 0, H + 0.8), (0, 1.1 * math.cos(math.radians(ang)), H + 0.8 + 1.1 * math.sin(math.radians(ang))), 0.08, 0.08, m["wood"], bevel=0) if False else None
    bx(a, "platform", (2.6, 2.6, 0.25), m["wood"], loc=(0, 0, 4.0), bevel=0.02)
    for x, y in ((-1.2, -1.2), (1.2, -1.2), (-1.2, 1.2), (1.2, 1.2)):
        C.beam(a, f"chain {x}{y}", (x, y, 4.1), (0, 0, H + 0.6), 0.05, 0.05, m["iron"], bevel=0)
    for i in range(3):
        bx(a, f"crate {i}", (0.7, 0.7, 0.6), m["hide"], loc=(-0.7 + i * 0.7, 0.2, 4.45), bevel=0.02)
    C.banner(a, "tattered banner", 0.8, 2.0, m["red"], loc=(2.0, -1.6, H - 0.2), tail="swallow")
    bx(a, "stone footing", (5.0, 4.0, 0.3), m["bs"], loc=(0, 0, 0.15), bevel=0.03)


def war_brazier(a, rng, w):
    m = O(w)
    for i in range(3):
        ang = i * 120 + 15
        C.beam(a, f"leg {i}", (0.9 * math.cos(math.radians(ang)), 0.9 * math.sin(math.radians(ang)), 0.0),
               (0.25 * math.cos(math.radians(ang)), 0.25 * math.sin(math.radians(ang)), 1.9), 0.16, 0.16, m["iron"], bevel=0)
        spike(a, f"leg spike {i}", (0.9 * math.cos(math.radians(ang)), 0.9 * math.sin(math.radians(ang)), 0.0), (1.1 * math.cos(math.radians(ang)), 1.1 * math.sin(math.radians(ang)), -0.0001), 0.1, m["iron"])
    C.lathe(a, "bowl", [(0.0, 1.8), (0.5, 1.85), (0.9, 2.4), (0.75, 2.4), (0.0, 2.0)], m["iron"], sides=9)
    C.cylinder(a, "embers", 0.7, 0.1, m["fire"], loc=(0, 0, 2.3), sides=9, bevel=0)
    for i in range(3):
        C.gem(a, f"flame {i}", 0.22, 0.9 + 0.3 * i, 0.0, m["fire"], loc=(0.25 * math.cos(i * 2.1), 0.25 * math.sin(i * 2.1), 2.4), sides=5)
    for i in range(6):
        ang = i * 60
        spike(a, f"rim spike {i}", (0.85 * math.cos(math.radians(ang)), 0.85 * math.sin(math.radians(ang)), 2.4), (1.05 * math.cos(math.radians(ang)), 1.05 * math.sin(math.radians(ang)), 2.9), 0.07, m["iron"])
    for i in range(3):
        rk(a, f"skull {i}", (0.3, 0.3, 0.25), m["bone"], (1.3 * math.cos(i * 2.1), 1.3 * math.sin(i * 2.1), 0), 1380 + i, flat=False, detail=0)


# ------------------------------------------------------------------ dwarves
def D(w):
    return dict(g=pm(w, "slate"), gd=pm(w, "slate_dark"), gl=pm(w, "stone"), iron=pm(w, "iron"), brass=pm(w, "brass"), wood=pm(w, "wood"),
                fire=pm(w, "amber_glow"), rune=rune_glow(), cloth=sm("dwarf banner", "#7A2E26", 0.9), leather=pm(w, "leather"))


def switchback_landing(a, rng, w):
    m = D(w)
    bx(a, "landing", (9.0, 9.0, 1.2), m["g"], loc=(0, 0, 0.6), bevel=0.06)
    for sx in (-1, 1):
        bx(a, f"parapet side {sx}", (0.6, 9.0, 1.0), m["gd"], loc=(sx * 4.5, 0, 1.7), bevel=0.04)
    bx(a, "parapet back", (9.0, 0.6, 1.0), m["gd"], loc=(0, 4.5, 1.7), bevel=0.04)
    for k in range(7):
        bx(a, f"step in {k}", (3.6, 0.55, 0.17 * (7 - k)), m["gl"], loc=(-2.4, -4.9 - k * 0.55 + 0.0, 0.085 * (7 - k) + 0.0), bevel=0.01) if False else None
    for k in range(7):
        bx(a, f"step a {k}", (3.4, 0.6, 0.17 * (k + 1)), m["gl"], loc=(-2.4, -4.8 - (6 - k) * 0.6 - 0.0, 0.085 * (k + 1)), bevel=0.01)
    for k in range(7):
        bx(a, f"step b {k}", (3.4, 0.6, 0.17 * (7 - k)), m["gl"], loc=(2.4, -4.8 - k * 0.6, 0.085 * (7 - k)), bevel=0.01)
    for k in range(5):
        bx(a, f"rune {k}", (0.14, 0.1, 0.12), m["rune"], loc=(-3.4 + k * 1.7, -4.5 + 9.0 * 0.5 + 0.0, 1.25), bevel=0)
    bx(a, "brazier", (0.7, 0.7, 0.8), m["gd"], loc=(3.8, 3.6, 2.6), bevel=0.04)
    C.gem(a, "flame", 0.25, 0.6, 0.0, m["fire"], loc=(3.8, 3.6, 3.0), sides=5)


def great_throne(a, rng, w):
    m = D(w)
    for i, (sw, h) in enumerate(((8.0, 0.4), (6.4, 0.4), (4.8, 0.4))):
        bx(a, f"dais {i}", (sw, sw * 0.8, h), m["g"], loc=(0, 0, 0.2 + i * 0.4), bevel=0.04)
    bx(a, "seat", (2.2, 1.8, 1.1), m["gd"], loc=(0, 0.4, 1.95), bevel=0.05)
    bx(a, "back", (2.4, 0.6, 3.6), m["gd"], loc=(0, 1.3, 3.2), bevel=0.05)
    bx(a, "back crown", (3.0, 0.8, 0.6), m["brass"], loc=(0, 1.3, 5.2), bevel=0.04)
    for sx in (-1, 1):
        bx(a, f"arm {sx}", (0.5, 1.8, 1.4), m["gd"], loc=(sx * 1.3, 0.2, 2.1), bevel=0.04)
        bx(a, f"pillar {sx}", (0.9, 0.9, 5.5), m["g"], loc=(sx * 3.6, 1.6, 2.75), bevel=0.05)
        bx(a, f"banner {sx}", (0.9, 0.06, 3.0), m["cloth"], loc=(sx * 3.6, 1.1, 3.4), bevel=0)
        bx(a, f"brazier {sx}", (0.6, 0.6, 0.7), m["gd"], loc=(sx * 3.0, -2.0, 0.75), bevel=0.04)
        C.gem(a, f"flame {sx}", 0.2, 0.5, 0.0, m["fire"], loc=(sx * 3.0, -2.0, 1.15), sides=5)
    for k in range(5):
        bx(a, f"rune {k}", (0.4 - 0.05 * k, 0.05, 0.1), m["rune"], loc=(0, 0.95, 3.0 + k * 0.4), bevel=0)


def hall_table(a, rng, w):
    m = D(w)
    bx(a, "table top", (8.0, 1.6, 0.3), m["gl"], loc=(0, 0, 1.2), bevel=0.04)
    for x in (-3.2, 0, 3.2):
        bx(a, f"table leg {x}", (0.7, 1.2, 1.1), m["g"], loc=(x, 0, 0.55), bevel=0.04)
    for sy in (-1, 1):
        bx(a, f"bench {sy}", (7.4, 0.5, 0.2), m["wood"], loc=(0, sy * 1.5, 0.75), bevel=0.02)
        for x in (-3.0, 0, 3.0):
            bx(a, f"bench leg {sy}{x}", (0.3, 0.4, 0.7), m["wood"], loc=(x, sy * 1.5, 0.35), bevel=0.01)
    for i in range(5):
        C.cylinder(a, f"tankard {i}", 0.14, 0.3, m["brass"], loc=(-2.6 + i * 1.3 + rng.uniform(-0.2, 0.2), rng.uniform(-0.4, 0.4), 1.5), sides=7, bevel=0)
    C.cylinder(a, "platter", 0.45, 0.06, m["iron"], loc=(0.5, 0.0, 1.38), sides=10, bevel=0)
    bx(a, "runner cloth", (7.0, 0.5, 0.03), m["cloth"], loc=(0, 0, 1.37), bevel=0)


def vault_hoard(a, rng, w):
    m = D(w)
    gold = pm(w, "brass")
    bx(a, "sunken floor", (8.0, 8.0, 0.4), m["gd"], loc=(0, 0, 0.2), bevel=0.04)
    for i in range(6):
        ang = rng.uniform(0, 360)
        r = rng.uniform(0, 2.6)
        s = rng.uniform(1.0, 1.9)
        C.cylinder(a, f"coin heap {i}", s, 0.9 * s, gold, loc=(r * math.cos(math.radians(ang)), r * math.sin(math.radians(ang)), 0.4 + 0.45 * s), sides=8, radius_top=0.08, bevel=0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.cylinder(a, f"gilded pillar {sx}{sy}", 0.4, 4.5, m["g"], loc=(sx * 3.4, sy * 3.4, 2.5), sides=8, bevel=0)
            C.torus(a, f"pillar band {sx}{sy}", 0.42, 0.06, gold, loc=(sx * 3.4, sy * 3.4, 1.4), seg=10, rseg=4)
    for i in range(3):
        bx(a, f"chest {i}", (1.0, 0.6, 0.6), m["wood"], loc=(-2.4 + i * 2.4, 3.2, 0.7), rot=(0, 0, rng.uniform(-10, 10)), bevel=0.02)
        bx(a, f"chest band {i}", (1.04, 0.1, 0.64), m["iron"], loc=(-2.4 + i * 2.4, 3.2, 0.7), bevel=0)
    for i in range(6):
        C.gem(a, f"gem {i}", 0.12, 0.2, 0.02, m["rune"], loc=(rng.uniform(-2, 2), rng.uniform(-2, 2), 1.8 + rng.uniform(0, 0.3)), sides=5)


# ------------------------------------------------------------------ humans
def H(w):
    return dict(oak=pm(w, "oak"), oakd=pm(w, "oak_dark"), iron=pm(w, "iron"), brass=pm(w, "brass"), st=pm(w, "stone"), cloth=pm(w, "barn_red"), glow=pm(w, "lamp_glow"), pl=pm(w, "plaster"))


def ornate_chest(a, rng, w):
    m = H(w)
    bx(a, "body", (1.3, 0.75, 0.6), m["oakd"], loc=(0, 0, 0.35), bevel=0.04)
    C.cylinder(a, "lid", 0.38, 1.3, m["oak"], loc=(0, 0, 0.68), rot=(0, 90, 0), sides=8, bevel=0.01)
    for x in (-0.5, 0.5):
        bx(a, f"band {x}", (0.1, 0.8, 0.95), m["brass"], loc=(x, 0, 0.5), bevel=0.01)
    bx(a, "lock", (0.22, 0.06, 0.28), m["brass"], loc=(0, -0.4, 0.55), bevel=0.01)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"corner {sx}{sy}", (0.14, 0.14, 0.14), m["brass"], loc=(sx * 0.6, sy * 0.33, 0.08), bevel=0)


def wardrobe(a, rng, w):
    m = H(w)
    bx(a, "carcass", (1.6, 0.8, 2.2), m["oak"], loc=(0, 0, 1.2), bevel=0.04)
    bx(a, "crown moulding", (1.8, 0.9, 0.2), m["oakd"], loc=(0, 0, 2.4), bevel=0.02)
    bx(a, "plinth", (1.7, 0.85, 0.2), m["oakd"], loc=(0, 0, 0.1), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"door {sx}", (0.72, 0.06, 1.8), m["oakd"], loc=(sx * 0.38, -0.43, 1.2), bevel=0.02)
        bx(a, f"handle {sx}", (0.05, 0.08, 0.2), m["brass"], loc=(sx * 0.1, -0.5, 1.2), bevel=0)
        C.cylinder(a, f"door panel {sx}", 0.0001, 0.0001, m["oak"], loc=(0, 0, 0), sides=3, bevel=0) if False else None
    bx(a, "hanging cloth", (0.5, 0.05, 0.8), m["cloth"], loc=(0.9, -0.2, 1.6), rot=(0, 0, -20), bevel=0)


def reliquary(a, rng, w):
    m = H(w)
    bx(a, "base", (1.2, 0.8, 0.9), m["st"], loc=(0, 0, 0.45), bevel=0.04)
    bx(a, "shrine box", (0.9, 0.55, 0.5), m["oakd"], loc=(0, 0, 1.15), bevel=0.03)
    C.roof(a, "shrine roof", 1.0, 0.7, 0.35, m["brass"], loc=(0, 0, 1.4), overhang=0.06, courses=1, thickness=0.05)
    bx(a, "cross bar", (0.06, 0.06, 0.4), m["brass"], loc=(0, 0, 1.95), bevel=0)
    bx(a, "cross arm", (0.3, 0.06, 0.06), m["brass"], loc=(0, 0, 2.0), bevel=0)
    for sx in (-1, 1):
        C.cylinder(a, f"candle {sx}", 0.05, 0.35, m["pl"], loc=(sx * 0.5, -0.2, 1.1), sides=6, bevel=0)
        C.gem(a, f"flame {sx}", 0.05, 0.15, 0.0, m["glow"], loc=(sx * 0.5, -0.2, 1.3), sides=4)
    bx(a, "donation slot", (0.3, 0.06, 0.05), m["iron"], loc=(0, -0.42, 0.7), bevel=0)


PIECES = [
    make_piece("spiked-tower", "Orcs spiked tower", "Tapering basalt tower with iron bands, radiating spikes, toothed spiked crown, brazier, iron door and banner (landmark).", "orc", spiked_tower, max_tris=6000,
               col=[("tower", (5.0, 5.0, 14.0), (0, 0, 7.0)), ("plinth", (6.0, 6.0, 1.0), (0, 0, 0.5))]),
    make_piece("iron-gate", "Orcs iron gate", "Isengard-style gate: two basalt towers with spikes, lintel with skull, spiked iron bar gate (landmark).", "orc", iron_gate, max_tris=6000,
               col=[("tower L", (3.0, 3.4, 9.2), (-4.9, 0, 4.6)), ("tower R", (3.1, 3.3, 7.4), (4.5, 0, 3.7)), ("lintel", (7.2, 3.0, 1.6), (-0.2, 0, 7.6))],
               passable=[("gate lane", (3.2, 3.0, 5.0), (0, -0.2, 2.6))], nocol=["iron bar gate (open lane through the bars)", "palisade stubs and stake tips", "spikes"]),
    make_piece("siege-ram", "Orcs siege ram", "Wheeled timber ram with hide roof and horned iron cap.", "orc", siege_ram, col=[("ram frame", (2.8, 7.0, 3.2), (0, 0, 1.6))]),
    make_piece("catapult", "Orcs catapult", "Crude timber catapult on wheels with winch, bucket and boulders.", "orc", catapult, col=[("frame", (3.0, 4.5, 3.6), (0, 0, 1.8))]),
    make_piece("prison-cage", "Orcs prison cage", "Square iron-bar cage with spiked roof, chain, bones and skull.", "orc", prison_cage, col=[("cage", (3.0, 3.0, 4.0), (0, 0, 2.0))]),
    make_piece("forge-pit", "Orcs forge pit", "Crude open forge: coal pit, hide bellows, anvil on a stump, quench barrel and rusted blades.", "orc", forge_pit, col=[("pit", (4.4, 4.4, 0.6), (0, 0, 0.3))]),
    make_piece("scaffold-lift", "Orcs scaffold lift", "Timber scaffold with wheel-and-chain lift platform, banner and stone footing.", "orc", scaffold_lift, col=[("footing", (5.0, 4.0, 0.4), (0, 0, 0.2)), ("posts", (4.4, 3.4, 9.0), (0, 0, 4.5))]),
    make_piece("war-brazier", "Orcs war brazier", "Spiked iron tripod brazier with flames and skulls (co-op extraction brazier).", "orc", war_brazier, col=[("brazier", (2.0, 2.0, 2.6), (0, 0, 1.3))]),
    make_piece("switchback-landing", "Dwarves switchback landing", "Parapeted stone landing joining two opposed stair flights, with rune dashes and brazier.", "dwa", switchback_landing, col=[("landing", (9.0, 9.0, 1.2), (0, 0, 0.6)), ("parapet side L", (0.6, 9.0, 1.0), (-4.5, 0, 1.7)), ("parapet side R", (0.6, 9.0, 1.0), (4.5, 0, 1.7)), ("parapet back", (9.0, 0.6, 1.0), (0, 4.5, 1.7))],
               hulls=[("flight A ramp", [(x, y, z) for x in (-4.1, -0.7) for (y, z) in ((-9.0, 0.0), (-4.5, 0.0), (-4.5, 1.2), (-9.0, 0.17))]),
                      ("flight B ramp", [(x, y, z) for x in (0.7, 4.1) for (y, z) in ((-9.0, 0.0), (-4.5, 0.0), (-4.5, 1.2), (-9.0, 0.17))])],
               nocol=["rune dashes", "brazier flame"]),
    make_piece("great-throne", "Dwarves great hall throne", "Stone throne on a three-step dais with pillars, banners, braziers and rune dashes.", "dwa", great_throne, col=[("dais", (8.0, 6.4, 1.2), (0, 0, 0.6)), ("throne", (3.0, 2.0, 5.0), (0, 0.8, 2.5))]),
    make_piece("hall-table", "Dwarves hall table", "Eight-metre stone feast table with benches, tankards, platter and runner cloth.", "dwa", hall_table, col=[("table", (8.0, 1.6, 1.4), (0, 0, 0.7))]),
    make_piece("vault-hoard", "Dwarves vault hoard", "Sunken vault floor with coin heaps, gilded pillars, chests and rune gems (gold only here).", "dwa", vault_hoard, col=[("floor", (8.0, 8.0, 0.4), (0, 0, 0.2))]),
    make_piece("ornate-chest", "Humans ornate chest", "Oak chest with brass bands, lock and corners (noble manor container).", "hum", ornate_chest, col=[("chest", (1.3, 0.75, 1.0), (0, 0, 0.5))]),
    make_piece("wardrobe", "Humans wardrobe", "Farmhouse wardrobe with moulding, handles and hanging cloth.", "hum", wardrobe, col=[("wardrobe", (1.7, 0.85, 2.5), (0, 0, 1.25))]),
    make_piece("reliquary", "Humans reliquary", "Stone-based chapel reliquary with brass-roofed shrine box, candles and donation slot.", "hum", reliquary, col=[("base", (1.2, 0.8, 0.9), (0, 0, 0.45))]),
]
