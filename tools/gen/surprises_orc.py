"""Orcs (Ashlands palette) surprise pieces. Metres, Z up, front -Y. Max 6 materials per piece."""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, ring_pts, sm


def fire_altar(a, rng, w):
    bs, ash, bone, lava, iron, rust = pm(w, "basalt"), pm(w, "ash"), pm(w, "bone"), pm(w, "lava_glow"), pm(w, "iron"), pm(w, "rust")
    C.cylinder(a, "plinth", 2.6, 0.4, bs, loc=(0, 0, 0.2), sides=8, bevel=0.03)
    C.cylinder(a, "step", 2.0, 0.3, ash, loc=(0, 0, 0.55), sides=8, bevel=0.03)
    C.lathe(a, "brazier stem", [(0.3, 0.7), (0.2, 1.4), (0.5, 1.7)], iron, sides=8)
    C.lathe(a, "brazier bowl", [(0.0, 1.7), (0.7, 1.8), (0.85, 2.2), (0.65, 2.2), (0.0, 1.95)], iron, sides=10)
    C.cylinder(a, "embers", 0.62, 0.1, lava, loc=(0, 0, 2.15), sides=10, bevel=0)
    for i in range(3):
        C.gem(a, f"flame {i}", 0.18, 0.7 + 0.2 * i, 0.0, lava, loc=(0.2 * math.cos(i * 2.1), 0.2 * math.sin(i * 2.1), 2.4), sides=5)
    for i, (x, y) in enumerate(ring_pts(4, 2.1, 45)):
        bx(a, f"pillar {i}", (0.5, 0.5, 2.0), bs, loc=(x, y, 1.4), bevel=0.04)
        C.rock(a, f"skull {i}", (0.6, 0.7, 0.55), bone, loc=(x, y, 2.4), seed=800 + i, detail=0, jag=0.1, flat_bottom=False)
    C.torus(a, "blood ring", 1.0, 0.04, rust, loc=(0, 0, 0.72), seg=14, rseg=4)
    for i in range(5):
        rk(a, f"ash {i}", (0.5, 0.4, 0.2), ash, (rng.uniform(-3.4, 3.4), rng.uniform(-3.4, 3.4), 0), 810 + i)


def skull_totem(a, rng, w):
    wood, bone, bs, red, iron = pm(w, "wood"), pm(w, "bone"), pm(w, "basalt"), pm(w, "red_cloth"), pm(w, "iron")
    C.cylinder(a, "pole", 0.28, 6.5, wood, loc=(0, 0, 3.25), sides=7, radius_top=0.2, bevel=0)
    for i, z in enumerate((1.2, 2.5, 3.8, 5.0)):
        s = 1.0 - i * 0.12
        C.rock(a, f"skull {i}", (0.8 * s, 0.9 * s, 0.75 * s), bone, loc=(0, -0.25, z), rot=(0, 0, rng.uniform(-15, 15)), seed=820 + i, detail=0, jag=0.08, flat_bottom=False)
        for sx in (-1, 1):
            C.tube(a, f"horn {i}{sx}", [(sx * 0.35 * s, -0.25, z + 0.25 * s), (sx * 0.7 * s, -0.25, z + 0.35 * s), (sx * 0.85 * s, -0.25, z + 0.8 * s)], [0.07 * s, 0.05 * s, 0.01], bone, sides=5)
    bx(a, "crossbar", (2.2, 0.16, 0.16), wood, loc=(0, 0, 5.8), bevel=0.02)
    C.banner(a, "banner", 0.7, 1.4, red, loc=(0.9, 0, 5.7), rot=(0, 0, 0), tail="swallow")
    C.cylinder(a, "base cairn", 1.3, 0.5, bs, loc=(0, 0, 0.25), sides=8, radius_top=0.9, bevel=0.02)
    for i in range(7):
        ang = i * 51
        C.rock(a, f"skull heap {i}", (0.4, 0.45, 0.35), bone, loc=(1.5 * math.cos(math.radians(ang)), 1.5 * math.sin(math.radians(ang)), 0), seed=830 + i, detail=0, jag=0.1)
    for i in range(4):
        rk(a, f"stone {i}", (0.6, 0.5, 0.4), bs, (rng.uniform(-2.4, 2.4), rng.uniform(-2.4, 2.4), 0), 840 + i)


def obsidian_ring(a, rng, w):
    bs, ash, lava, iron = pm(w, "basalt"), pm(w, "ash"), pm(w, "lava_glow"), pm(w, "iron")
    obs = sm("obsidian", "#14101A", 0.12)
    for i, (x, y) in enumerate(ring_pts(9, 4.0, 10)):
        h = rng.uniform(2.6, 5.0)
        yaw = math.degrees(math.atan2(y, x))
        C.gem(a, f"shard {i}", rng.uniform(0.45, 0.75), h, 0.1, obs, loc=(x, y, 0.0), rot=(rng.uniform(-12, 12), rng.uniform(-12, 12), yaw), sides=5)
    C.cylinder(a, "core pedestal", 1.2, 0.8, bs, loc=(0, 0, 0.4), sides=7, bevel=0.03)
    C.gem(a, "core crystal", 0.7, 2.4, 0.2, lava, loc=(0, 0, 0.8), sides=6)
    C.torus(a, "scorch ring", 2.4, 0.05, lava, loc=(0, 0, 0.05), seg=18, rseg=4)
    for i in range(6):
        rk(a, f"ash rock {i}", (0.7, 0.6, 0.4), ash if i % 2 else bs, (rng.uniform(-5.5, 5.5), rng.uniform(-5.5, 5.5), 0), 850 + i)


def bone_pit(a, rng, w):
    bs, bone, ash, wood, rust = pm(w, "basalt"), pm(w, "bone"), pm(w, "ash"), pm(w, "wood"), pm(w, "rust")
    C.cylinder(a, "pit rim", 4.2, 0.5, ash, loc=(0, 0, 0.25), sides=14, radius_top=4.0, bevel=0.02)
    C.cylinder(a, "pit dark", 3.0, 0.06, bs, loc=(0, 0, 0.51), sides=14, bevel=0)
    for i in range(10):
        ang = i * 36 + 8
        r = 4.0
        base = (r * math.cos(math.radians(ang)), r * math.sin(math.radians(ang)), 0.4)
        top = (0.6 * r * math.cos(math.radians(ang)), 0.6 * r * math.sin(math.radians(ang)), 3.9 + rng.uniform(-0.3, 0.4))
        mid = ((base[0] + top[0]) / 2 * 1.15, (base[1] + top[1]) / 2 * 1.15, (base[2] + top[2]) / 2 + 0.7)
        C.tube(a, f"rib {i}", [base, mid, top], [0.18, 0.14, 0.04], bone, sides=5)
    for i in range(9):
        ang = rng.uniform(0, 360)
        C.rock(a, f"skull {i}", (0.45, 0.5, 0.4), bone, loc=(3.4 * math.cos(math.radians(ang)), 3.4 * math.sin(math.radians(ang)), 0.3), seed=860 + i, detail=0, jag=0.1, flat_bottom=False)
    for i in range(5):
        C.beam(a, f"ramp plank {i}", (-5.0 + i * 0.0, -1.2 + i * 0.5, 0.2), (-2.6, -1.0 + i * 0.5, 0.45), 0.5, 0.08, wood, bevel=0)
    for i in range(4):
        rk(a, f"rock {i}", (0.8, 0.7, 0.5), bs, (rng.uniform(-6, 6), rng.uniform(-6, 6), 0), 870 + i)
    C.torus(a, "blood stain", 3.0, 0.03, rust, loc=(0, 0, 0.53), seg=14, rseg=3)


def raider_tent(a, rng, w):
    hide, wood, fur, bone, rust, bs = pm(w, "hide"), pm(w, "wood"), pm(w, "fur"), pm(w, "bone"), pm(w, "rust"), pm(w, "basalt")
    C.cylinder(a, "tent body", 2.6, 2.6, hide, loc=(0, 0, 1.3), sides=8, radius_top=0.15, bevel=0)
    C.cylinder(a, "tent skirt", 2.65, 0.1, hide, loc=(0, 0, 0.05), sides=8, bevel=0)
    bx(a, "door flap", (1.0, 0.08, 1.7), hide, loc=(0, -2.0, 0.9), rot=(-12, 0, 0), bevel=0)
    C.cylinder(a, "pole top", 0.08, 1.6, wood, loc=(0, 0, 3.3), sides=5, bevel=0)
    C.rock(a, "skull topper", (0.4, 0.45, 0.35), bone, loc=(0, 0, 4.0), seed=880, detail=0, jag=0.1, flat_bottom=False)
    for i, (x, y) in enumerate(((2.8, -1.4), (3.4, -0.2), (2.6, 0.9))):
        bx(a, f"crate {i}", (0.8, 0.8, 0.7), wood, loc=(x, y, 0.4), rot=(0, 0, 15 * i), bevel=0.02)
    C.cylinder(a, "barrel", 0.45, 0.9, wood, loc=(-3.0, -1.2, 0.45), sides=8, bevel=0.01)
    for i in range(3):
        C.beam(a, f"spear {i}", (-2.2 + i * 0.35, 2.4, 0.0), (-2.2 + i * 0.25, 2.4 + 0.2, 2.2), 0.05, 0.05, wood, bevel=0)
        C.cylinder(a, f"spear head {i}", 0.06, 0.3, bone, loc=(-2.2 + i * 0.25, 2.6, 2.35), sides=4, radius_top=0.0001, bevel=0)
    C.cylinder(a, "fire ring", 0.7, 0.2, bs, loc=(-1.0, -3.2, 0.1), sides=9, bevel=0)
    C.cylinder(a, "embers", 0.45, 0.06, pm(w, "lava_glow"), loc=(-1.0, -3.2, 0.2), sides=9, bevel=0)
    for i in range(4):
        rk(a, f"ash rock {i}", (0.5, 0.4, 0.3), bs, (rng.uniform(-3.5, 3.5), rng.uniform(-4, 3.5), 0), 890 + i)


def burnt_wagon(a, rng, w):
    bs, wood, iron, rust, ash = pm(w, "basalt"), pm(w, "wood"), pm(w, "iron"), pm(w, "rust"), pm(w, "ash")
    burnt = sm("charred wood", "#241B17", 0.95)
    bx(a, "bed", (2.2, 4.2, 0.2), burnt, loc=(0, 0, 1.0), rot=(0, 3, 0), bevel=0.02)
    for sx in (-1, 1):
        for i in range(5):
            h = 0.9 if i in (1, 3) else rng.uniform(0.3, 0.7)
            bx(a, f"side post {sx}{i}", (0.1, 0.1, h), burnt, loc=(sx * 1.05, -1.8 + i * 0.9, 1.1 + h / 2), bevel=0)
        bx(a, f"side board {sx}", (0.06, 2.2, 0.3), burnt, loc=(sx * 1.05, -0.8, 1.55), bevel=0)
    for sy in (-1.4, 1.4):
        C.torus(a, f"wheel {sy}", 0.75 if sy < 0 else 0.7, 0.07, wood if sy < 0 else burnt, loc=(1.25, sy, 0.8) if sy < 0 else (-1.25, sy + 0.0, 0.2), rot=(0, 90, 0) if sy < 0 else (0, 70, 0), seg=14, rseg=4)
        C.cylinder(a, f"hub {sy}", 0.12, 0.2, iron, loc=(1.25, sy, 0.8) if sy < 0 else (-1.4, sy, 0.3), rot=(0, 90, 0), sides=6, bevel=0)
    C.beam(a, "yoke pole", (0, -2.0, 1.0), (0, -4.6, 0.7), 0.14, 0.14, burnt, bevel=0)
    for i in range(3):
        bx(a, f"crate {i}", (0.7, 0.7, 0.6), burnt, loc=(rng.uniform(-0.6, 0.6), -0.8 + i * 1.0, 1.4), rot=(0, 0, rng.uniform(0, 80)), bevel=0.02)
    bx(a, "arrow", (0.04, 0.9, 0.04), wood, loc=(0.5, 0.3, 1.6), rot=(0, 30, 70), bevel=0)
    for i in range(7):
        rk(a, f"ash pile {i}", (0.7, 0.6, 0.25), ash if i % 2 else bs, (rng.uniform(-2.5, 2.5), rng.uniform(-3.5, 3.5), 0), 900 + i)
    for i in range(3):
        C.cylinder(a, f"rust band {i}", 0.12, 0.05, rust, loc=(rng.uniform(-1, 1), rng.uniform(-3, 3), 0.05), sides=6, bevel=0)


def ash_cave_mouth(a, rng, w):
    bs, ash, bone, lava, rust = pm(w, "basalt"), pm(w, "ash"), pm(w, "bone"), pm(w, "lava_glow"), pm(w, "rust")
    rk(a, "cliff", (10.0, 5.0, 6.5), bs, (0, 2.0, 0), 910, jag=0.16)
    rk(a, "cliff L", (3.5, 3.5, 4.0), ash, (-5.0, 0, 0), 911)
    rk(a, "cliff R", (3.5, 3.5, 4.5), ash, (5.0, 0, 0), 912)
    C.arch(a, "mouth", 2.6, 2.8, 1.2, 0.5, bs, loc=(0, -0.4, 0), bevel=0.03)
    for sx in (-1, 1):
        pts = [(sx * 1.9, -1.0, 0.0), (sx * 2.2, -1.2, 1.8), (sx * 1.5, -1.3, 3.6), (sx * 0.4, -1.2, 4.1)]
        C.tube(a, f"tusk {sx}", pts, [0.4, 0.3, 0.2, 0.05], bone, sides=6)
    for i in range(6):
        x = -1.2 + i * 0.5
        C.cylinder(a, f"jaw tooth {i}", 0.1, 0.5, bone, loc=(x, -1.1, 3.4), sides=4, radius_top=0.02, bevel=0)
    bx(a, "glow in cave", (2.2, 0.2, 2.2), lava, loc=(0, 0.3, 1.2), bevel=0)
    C.torus(a, "geyser vent", 0.5, 0.15, rust, loc=(2.8, -3.0, 0.1), seg=10, rseg=4)
    C.gem(a, "vent glow", 0.25, 0.6, 0.0, lava, loc=(2.8, -3.0, 0.1), sides=5)
    for i in range(5):
        rk(a, f"scatter {i}", (0.7, 0.6, 0.4), bs, (rng.uniform(-4, 4), rng.uniform(-4, -2.2), 0), 920 + i)


def giant_skull(a, rng, w):
    bone, bs, ash, lava = pm(w, "bone"), pm(w, "basalt"), pm(w, "ash"), pm(w, "lava_glow")
    C.rock(a, "cranium", (7.0, 8.0, 5.5), bone, loc=(0, 0, -0.8), seed=930, detail=1, jag=0.08, flat_bottom=False)
    for sx in (-1, 1):
        C.cylinder(a, f"eye socket {sx}", 1.0, 1.2, bs, loc=(sx * 1.8, -3.7, 2.8), rot=(90, 0, 0), sides=10, bevel=0)
    bx(a, "nose gap", (0.9, 1.0, 1.4), bs, loc=(0, -3.9, 1.5), rot=(0, 0, 0), bevel=0)
    bx(a, "jaw", (4.6, 2.2, 0.8), bone, loc=(0, -3.0, 0.4), bevel=0.1)
    for i in range(8):
        C.cylinder(a, f"tooth {i}", 0.28, 0.9, bone, loc=(-2.1 + i * 0.6, -4.0, 0.95), sides=4, radius_top=0.12, bevel=0)
    C.gem(a, "eye ember L", 0.4, 0.7, 0.05, lava, loc=(-1.8, -3.0, 2.6), rot=(90, 0, 0), sides=5)
    C.gem(a, "eye ember R", 0.4, 0.7, 0.05, lava, loc=(1.8, -3.0, 2.6), rot=(90, 0, 0), sides=5)
    for i in range(6):
        rk(a, f"ash drift {i}", (1.2, 1.0, 0.4), ash, (rng.uniform(-5, 5), rng.uniform(-5, 4), 0), 940 + i)


def gibbet_cage(a, rng, w):
    iron, wood, bone, bs, rust = pm(w, "iron"), pm(w, "wood"), pm(w, "bone"), pm(w, "basalt"), pm(w, "rust")
    C.cylinder(a, "post", 0.2, 5.5, wood, loc=(0, 0, 2.75), sides=6, bevel=0)
    C.beam(a, "arm", (0, 0, 5.3), (2.2, 0, 5.3), 0.2, 0.2, wood, bevel=0)
    C.beam(a, "brace", (0, 0, 4.4), (1.3, 0, 5.3), 0.12, 0.12, wood, bevel=0)
    C.cylinder(a, "chain", 0.03, 1.0, iron, loc=(2.0, 0, 4.8), sides=4, bevel=0)
    C.cylinder(a, "cage ring top", 0.5, 0.05, iron, loc=(2.0, 0, 4.2), sides=10, bevel=0)
    C.cylinder(a, "cage ring bottom", 0.4, 0.05, iron, loc=(2.0, 0, 2.9), sides=10, bevel=0)
    for i in range(8):
        ang = i * 45
        C.beam(a, f"bar {i}", (2.0 + 0.5 * math.cos(math.radians(ang)), 0.5 * math.sin(math.radians(ang)), 4.2), (2.0 + 0.4 * math.cos(math.radians(ang)), 0.4 * math.sin(math.radians(ang)), 2.9), 0.04, 0.04, iron, bevel=0)
    C.rock(a, "skull inside", (0.35, 0.4, 0.3), bone, loc=(2.0, 0, 3.0), seed=950, detail=0, jag=0.1, flat_bottom=False)
    C.cylinder(a, "base cairn", 1.2, 0.5, bs, loc=(0, 0, 0.25), sides=7, radius_top=0.8, bevel=0)
    for i in range(5):
        rk(a, f"bone {i}", (0.5, 0.15, 0.15), bone, (rng.uniform(-1.6, 1.6), rng.uniform(-1.6, 1.6), 0), 955 + i, jag=0.05)


PIECES = [
    make_piece("fire-altar", "Orcs fire altar", "Basalt altar with brazier, four skull pillars and blood ring (ORC-01/08).", "orc", fire_altar,
               col=[("plinth", (5.2, 5.2, 0.8), (0, 0, 0.4))]),
    make_piece("skull-totem", "Orcs skull totem", "Pole of four horned skulls with crossbar banner, cairn base and skull heap (ORC-02).", "orc", skull_totem,
               col=[("pole", (0.6, 0.6, 6.0), (0, 0, 3.0)), ("cairn", (2.6, 2.6, 0.5), (0, 0, 0.25))]),
    make_piece("obsidian-ring", "Orcs obsidian shard ring", "Nine obsidian shards around a glowing core crystal on a basalt pedestal (ORC-03).", "orc", obsidian_ring,
               col=[("pedestal", (2.4, 2.4, 0.8), (0, 0, 0.4))]),
    make_piece("bone-pit", "Orcs bone pit", "Pit with rib arches, skulls, plank ramp and blood stain (ORC-04).", "orc", bone_pit,
               col=[("rim", (8.0, 8.0, 0.5), (0, 0, 0.25))]),
    make_piece("raider-tent", "Orcs raider tent stash", "Hide tent with crates, barrel, spear rack and fire ring (ORC-05).", "orc", raider_tent,
               col=[("tent", (5.2, 5.2, 2.6), (0, 0, 1.3))]),
    make_piece("burnt-wagon", "Orcs burnt wagon", "Charred wagon with broken wheels, crates and ash piles (ORC-06).", "orc", burnt_wagon, solid=False,
               col=[("bed", (2.2, 4.2, 1.2), (0, 0, 0.7))]),
    make_piece("ash-cave-mouth", "Orcs ash cave mouth", "Basalt cliff with tusk-and-jaw gate around a glowing cave mouth and a geyser vent (ORC-07/08).", "orc", ash_cave_mouth,
               col=[("cliff", (10.0, 5.0, 6.0), (0, 2.0, 3.0))]),
    make_piece("giant-skull", "Orcs giant skull gate", "Half-buried giant skull with glowing eye sockets, jaw and teeth (ORC-02C).", "orc", giant_skull,
               col=[("cranium", (7.0, 8.0, 4.0), (0, 0, 2.0))]),
    make_piece("gibbet-cage", "Orcs gibbet cage", "Gibbet post with hanging cage, skull and bone scatter (ORC-06/05).", "orc", gibbet_cage,
               col=[("post", (0.4, 0.4, 5.0), (0, 0, 2.5))]),
]
