"""Batch 3: interior props and loot containers for all four realms (LORE-RULEBOOK.md: hand-built timber, stone, iron, flame light).

Metres, Z up, front -Y, back of wall-hugging pieces at +Y, ground z = 0, one mesh per id, <= 6 materials. All pieces are drawn on the
realm's 8-stud interior trim sheet (surprises_trim.INTERIOR_NAMES). Snap points (name, kind, x, y, z, yawDeg) are in metres here and
written into the asset spec in studs; kinds: wall (pivot against a wall at +Y), floor, loot-spawn, light, prop-slot, corner.
"""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk, rune_glow


def hoop(a, name, r, z, mat, minor=0.03):
    C.torus(a, name, r, minor, mat, loc=(0, 0, z), seg=10, rseg=4)


def barrel_at(a, name, wood, iron, x, y, r=0.42, h=0.95):
    C.cylinder(a, name, r, h, wood, loc=(x, y, h / 2), sides=10, radius_top=r * 0.88, bevel=0)
    for k, f in enumerate((0.22, 0.78)):
        C.torus(a, f"{name} hoop {k}", r * (1.0 - 0.12 * f) + 0.012, 0.03, iron, loc=(x, y, h * f), seg=10, rseg=4)
    C.cylinder(a, f"{name} lid", r * 0.86, 0.05, wood, loc=(x, y, h + 0.02), sides=10, bevel=0)


# ------------------------------------------------------------------ humans (greenvale)
def HM(w):
    return dict(oak=pm(w, "oak"), oakd=pm(w, "oak_dark"), iron=pm(w, "iron"), brass=pm(w, "brass"), st=pm(w, "stone"), std=pm(w, "stone_dark"),
                pl=pm(w, "plaster"), thatch=pm(w, "thatch"), red=pm(w, "barn_red"), glow=pm(w, "lamp_glow"))


def cottage_hearth(a, rng, w):
    m = HM(w)
    bx(a, "hearth floor", (2.6, 1.4, 0.2), m["st"], loc=(0, -0.1, 0.1), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"jamb {sx}", (0.5, 0.9, 1.7), m["st"], loc=(sx * 0.95, 0.3, 1.05), bevel=0.03)
    bx(a, "mantel beam", (2.6, 1.0, 0.3), m["oakd"], loc=(0, 0.25, 1.95), bevel=0.02)
    bx(a, "firebox back", (1.4, 0.2, 1.6), m["std"], loc=(0, 0.72, 1.0), bevel=0)
    bx(a, "chimney breast", (2.2, 0.8, 1.6), m["pl"], loc=(0, 0.55, 2.9), bevel=0.02)
    bx(a, "flue", (1.0, 0.7, 0.9), m["st"], loc=(0, 0.6, 3.95), bevel=0.02)
    C.gem(a, "fire", 0.3, 0.7, 0.0, m["glow"], loc=(0, 0.35, 0.3), sides=5)
    for i, x in enumerate((-0.3, 0.1, 0.35)):
        C.cylinder(a, f"log {i}", 0.07, 0.8, m["oakd"], loc=(x, 0.4, 0.26), rot=(0, 90, 20 * i - 20), sides=6, bevel=0)
    C.cylinder(a, "crane post", 0.04, 1.5, m["iron"], loc=(0.8, 0.55, 1.0), sides=5, bevel=0)
    bx(a, "crane arm", (0.9, 0.05, 0.05), m["iron"], loc=(0.4, 0.55, 1.7), bevel=0)
    C.cylinder(a, "pot", 0.26, 0.3, m["iron"], loc=(0.05, 0.5, 1.4), sides=8, radius_top=0.3, bevel=0)
    bx(a, "stool", (0.4, 0.4, 0.4), m["oak"], loc=(-1.5, -0.6, 0.2), bevel=0.02)
    C.cylinder(a, "broom handle", 0.025, 1.4, m["oak"], loc=(1.35, 0.1, 0.72), rot=(0, 8, 0), sides=5, bevel=0)
    bx(a, "broom head", (0.25, 0.18, 0.3), m["thatch"], loc=(1.38, 0.1, 0.1), bevel=0)


def inn_bar(a, rng, w):
    m = HM(w)
    bx(a, "counter body", (3.6, 0.8, 1.0), m["oakd"], loc=(0, -0.6, 0.5), bevel=0.03)
    bx(a, "counter top", (3.8, 1.0, 0.1), m["oak"], loc=(0, -0.6, 1.05), bevel=0.02)
    bx(a, "back shelf", (3.4, 0.35, 0.1), m["oak"], loc=(0, 0.7, 1.7), bevel=0.01)
    bx(a, "back shelf low", (3.4, 0.35, 0.1), m["oak"], loc=(0, 0.7, 1.2), bevel=0.01)
    for i in range(3):
        x = -1.2 + i * 1.2
        C.cylinder(a, f"keg {i}", 0.35, 0.6, m["oak"], loc=(x, 0.75, 0.3 + (0.0 if i != 1 else 0.0)), sides=8, radius_top=0.3, bevel=0)
        C.torus(a, f"keg hoop {i}", 0.34, 0.025, m["iron"], loc=(x, 0.75, 0.3), seg=8, rseg=4)
    for i in range(5):
        C.cylinder(a, f"tankard {i}", 0.07, 0.16, m["brass"], loc=(-1.4 + i * 0.7, -0.6, 1.18), sides=6, bevel=0)
    for i in range(3):
        C.cylinder(a, f"stool top {i}", 0.24, 0.07, m["oak"], loc=(-1.0 + i * 1.0, -1.5, 0.72), sides=8, bevel=0)
        C.cylinder(a, f"stool leg {i}", 0.04, 0.72, m["oakd"], loc=(-1.0 + i * 1.0, -1.5, 0.36), sides=5, bevel=0)
    C.gem(a, "lamp", 0.08, 0.2, 0.0, m["glow"], loc=(1.4, -0.6, 1.1), sides=5)
    bx(a, "sign board", (1.0, 0.06, 0.5), m["oak"], loc=(0, -1.15, 1.75), bevel=0)
    for px in (-0.45, 0.45):
        bx(a, f"sign post {px}", (0.06, 0.06, 1.5), m["oakd"], loc=(px, -1.15, 0.75), bevel=0)
    for px in (-1.72, 1.72):
        bx(a, f"shelf post {px}", (0.08, 0.35, 1.75), m["oakd"], loc=(px, 0.7, 0.88), bevel=0)


def smithy_anvil(a, rng, w):
    m = HM(w)
    C.cylinder(a, "stump", 0.32, 0.6, m["oakd"], loc=(0, -0.9, 0.3), sides=8, radius_top=0.28, bevel=0)
    bx(a, "anvil waist", (0.3, 0.2, 0.18), m["iron"], loc=(0, -0.9, 0.68), bevel=0.01)
    bx(a, "anvil face", (0.85, 0.24, 0.14), m["iron"], loc=(0, -0.9, 0.84), bevel=0.01)
    C.wedge(a, "anvil horn", (0.2, 0.4, 0.14), m["iron"], loc=(0.55, -0.9, 0.84), rot=(0, 0, -90), bevel=0)
    bx(a, "forge hearth", (1.7, 1.2, 0.9), m["st"], loc=(0.5, 0.6, 0.45), bevel=0.03)
    bx(a, "forge hood", (1.5, 0.9, 0.12), m["std"], loc=(0.5, 0.75, 2.2), bevel=0.02)
    bx(a, "forge flue", (0.8, 0.6, 1.3), m["st"], loc=(0.5, 0.85, 2.9), bevel=0.02)
    bx(a, "hood support", (1.0, 0.5, 1.3), m["st"], loc=(0.5, 0.85, 1.55), bevel=0.02)
    C.gem(a, "coals", 0.4, 0.3, 0.0, m["glow"], loc=(0.5, 0.55, 0.95), sides=5)
    bx(a, "bellows board", (0.5, 0.9, 0.08), m["oak"], loc=(-0.6, 0.6, 0.75), rot=(0, -12, 0), bevel=0)
    C.wedge(a, "bellows leather", (0.4, 0.8, 0.4), m["oakd"], loc=(-0.6, 0.6, 0.55), bevel=0)
    for sy in (0.25, 0.95):
        bx(a, f"bellows leg {sy}", (0.06, 0.06, 0.4), m["oakd"], loc=(-0.6, sy, 0.2), bevel=0)
    barrel_at(a, "quench barrel", m["oak"], m["iron"], -1.5, -0.2, r=0.4, h=0.8)
    for i in range(3):
        bx(a, f"tong {i}", (0.04, 0.04, 0.5), m["iron"], loc=(1.4, 0.3 + 0.12 * i, 0.25), rot=(0, 8, 0), bevel=0)
    bx(a, "tool rack", (1.2, 0.1, 0.3), m["oakd"], loc=(-0.3, 1.05, 1.4), bevel=0)
    for px in (-0.85, 0.25):
        bx(a, f"tool rack post {px}", (0.08, 0.08, 1.55), m["oakd"], loc=(px, 1.05, 0.78), bevel=0)


def hum_barrel(a, rng, w):
    m = HM(w)
    barrel_at(a, "barrel", m["oak"], m["iron"], 0, 0, r=0.45, h=1.0)
    bx(a, "ladle", (0.04, 0.4, 0.04), m["oakd"], loc=(0.2, 0.0, 1.07), bevel=0)


def hum_crates(a, rng, w):
    m = HM(w)
    for i, (x, y, z, s) in enumerate(((0, 0, 0.35, 0.7), (0.75, 0.1, 0.3, 0.6), (0.1, 0.05, 1.0, 0.55))):
        bx(a, f"crate {i}", (s, s, s), m["oak"], loc=(x, y, z), rot=(0, 0, 11 * i), bevel=0.02)
        bx(a, f"crate strap {i}", (s + 0.02, 0.06, s + 0.02), m["iron"], loc=(x, y, z), rot=(0, 0, 11 * i), bevel=0)
    rk(a, "sack", (0.5, 0.45, 0.6), m["thatch"], (-0.7, 0.1, 0.0), 1501, jag=0.1, flat=True)
    rk(a, "sack b", (0.45, 0.4, 0.5), m["thatch"], (-0.55, -0.5, 0.0), 1502, jag=0.1, flat=True)


def cottage_bed(a, rng, w):
    m = HM(w)
    bx(a, "frame", (1.2, 2.0, 0.3), m["oakd"], loc=(0, 0, 0.3), bevel=0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"post {sx}{sy}", (0.1, 0.1, 0.5), m["oakd"], loc=(sx * 0.58, sy * 0.95, 0.25), bevel=0)
    bx(a, "head board", (1.3, 0.1, 0.9), m["oak"], loc=(0, 1.0, 0.7), bevel=0.02)
    bx(a, "straw tick", (1.05, 1.85, 0.2), m["thatch"], loc=(0, 0, 0.55), bevel=0.04)
    bx(a, "blanket", (1.1, 1.0, 0.1), m["red"], loc=(0, -0.45, 0.7), bevel=0.03)
    bx(a, "pillow", (0.6, 0.35, 0.14), m["pl"], loc=(0, 0.7, 0.72), bevel=0.04)
    bx(a, "chest at foot", (0.9, 0.5, 0.4), m["oak"], loc=(0, -1.35, 0.2), bevel=0.02)


# ------------------------------------------------------------------ elves (silverwood)
def EL(w):
    return dict(wood=pm(w, "wood"), bark=pm(w, "bark_silver"), barkd=pm(w, "bark_dark"), gold=pm(w, "leaf_gold"), moss=pm(w, "moss"),
                cloth=pm(w, "cloth"), stone=pm(w, "stone"), moon=pm(w, "moon_glow"), teal=pm(w, "teal_glow"), canopy=pm(w, "canopy"))


def root_table(a, rng, w):
    m = EL(w)
    C.cylinder(a, "table top", 0.95, 0.12, m["wood"], loc=(0, 0, 0.82), sides=12, bevel=0)
    C.cylinder(a, "inlay ring", 0.7, 0.02, m["gold"], loc=(0, 0, 0.89), sides=12, bevel=0)
    for i in range(4):
        ang = math.radians(90 * i + 20)
        p0 = (0.75 * math.cos(ang), 0.75 * math.sin(ang), 0.78)
        pm1 = (0.95 * math.cos(ang), 0.95 * math.sin(ang), 0.35)
        p2 = (0.7 * math.cos(ang + 0.3), 0.7 * math.sin(ang + 0.3), 0.0)
        C.tube(a, f"root leg {i}", [p0, pm1, p2], [0.1, 0.13, 0.2], m["bark"], sides=5)
    for i in range(3):
        ang = math.radians(120 * i)
        C.cylinder(a, f"bowl {i}", 0.14, 0.08, m["stone"], loc=(0.45 * math.cos(ang), 0.45 * math.sin(ang), 0.92), sides=8, radius_top=0.17, bevel=0)
    C.gem(a, "moon lantern", 0.09, 0.22, 0.0, m["moon"], loc=(0, 0, 0.88), sides=6)
    for i in range(2):
        C.cylinder(a, f"stump seat {i}", 0.32, 0.45, m["barkd"], loc=(-1.4 + 2.8 * i, -0.4 - 0.2 * i, 0.22), sides=8, bevel=0)


def talan_bed(a, rng, w):
    m = EL(w)
    C.cylinder(a, "bed base", 1.1, 0.3, m["wood"], loc=(0, 0, 0.2), sides=12, bevel=0)
    C.cylinder(a, "mattress", 0.95, 0.2, m["cloth"], loc=(0, 0, 0.47), sides=12, bevel=0)
    C.cylinder(a, "blanket", 0.7, 0.08, m["canopy"], loc=(0, -0.2, 0.62), sides=10, bevel=0)
    for i in range(4):
        ang = math.radians(90 * i + 45)
        C.tube(a, f"canopy pole {i}", [(1.0 * math.cos(ang), 1.0 * math.sin(ang), 0.1), (0.9 * math.cos(ang), 0.9 * math.sin(ang), 2.2), (0.0, 0.0, 2.7)], 0.05, m["bark"], sides=5)
    C.torus(a, "canopy ring", 0.2, 0.04, m["gold"], loc=(0, 0, 2.7), seg=8, rseg=4)
    C.banner(a, "drape", 1.0, 1.8, m["cloth"], loc=(0.9, -0.3, 2.3), rot=(0, 0, 90), tail="swallow")
    C.gem(a, "moon lamp", 0.07, 0.18, 0.0, m["moon"], loc=(0, 0.9, 0.75), sides=6)


def elf_chest(a, rng, w):
    m = EL(w)
    bx(a, "body", (1.1, 0.65, 0.55), m["wood"], loc=(0, 0, 0.3), bevel=0.04)
    C.cylinder(a, "lid", 0.33, 1.1, m["wood"], loc=(0, 0, 0.58), rot=(0, 90, 0), sides=8, bevel=0)
    for x in (-0.4, 0.4):
        bx(a, f"gold band {x}", (0.08, 0.7, 0.85), m["gold"], loc=(x, 0, 0.45), bevel=0.01)
    C.gem(a, "moonstone lock", 0.07, 0.14, 0.0, m["moon"], loc=(0, -0.34, 0.5), rot=(90, 0, 0), sides=6)
    for sx in (-1, 1):
        bx(a, f"root foot {sx}", (0.15, 0.55, 0.1), m["bark"], loc=(sx * 0.45, 0, 0.05), bevel=0.02)


def leaf_shelf(a, rng, w):
    m = EL(w)
    for sx in (-1, 1):
        bx(a, f"upright {sx}", (0.1, 0.35, 2.0), m["bark"], loc=(sx * 0.85, 0.1, 1.0), bevel=0.02)
    for z in (0.3, 0.95, 1.6):
        bx(a, f"shelf {z}", (1.8, 0.4, 0.07), m["wood"], loc=(0, 0.1, z), bevel=0.01)
    for i in range(4):
        C.cylinder(a, f"jar {i}", 0.07, 0.2, m["teal"] if i % 2 == 0 else m["stone"], loc=(-0.6 + i * 0.35, 0.1, 1.05), sides=6, bevel=0)
    for i in range(3):
        C.cylinder(a, f"scroll {i}", 0.04, 0.4, m["gold"], loc=(-0.5 + i * 0.12, 0.1, 1.76), rot=(0, 90, 0), sides=5, bevel=0)
    for i in range(3):
        bx(a, f"book {i}", (0.06, 0.22, 0.3), m["canopy"], loc=(0.3 + i * 0.09, 0.1, 0.5), bevel=0)
    C.gem(a, "moon glow", 0.06, 0.15, 0.0, m["moon"], loc=(0.7, 0.1, 1.0), sides=6)


# ------------------------------------------------------------------ dwarves (ironpeak)
def DW(w):
    return dict(g=pm(w, "slate"), gd=pm(w, "slate_dark"), iron=pm(w, "iron"), steel=pm(w, "steel"), brass=pm(w, "brass"), wood=pm(w, "wood"),
                leather=pm(w, "leather"), fire=pm(w, "amber_glow"), rune=rune_glow())


def dwa_hall_corner(a, rng, w):
    m = DW(w)
    bx(a, "wall A", (4.0, 0.7, 4.5), m["g"], loc=(0, 0.35, 2.25), bevel=0.04)
    bx(a, "wall B", (0.7, 4.0, 4.5), m["g"], loc=(-1.65, -1.6, 2.25), bevel=0.04)
    bx(a, "corner pier", (1.1, 1.1, 4.8), m["gd"], loc=(-1.75, 0.45, 2.4), bevel=0.05)
    bx(a, "pier base", (1.4, 1.4, 0.4), m["gd"], loc=(-1.75, 0.45, 0.2), bevel=0.03)
    bx(a, "pier capital", (1.4, 1.4, 0.3), m["gd"], loc=(-1.75, 0.45, 4.7), bevel=0.03)
    bx(a, "rune dash A", (1.4, 0.04, 0.12), m["rune"], loc=(0.4, -0.01, 1.2), bevel=0)
    bx(a, "rune dash B", (0.04, 1.4, 0.12), m["rune"], loc=(-1.29, -1.6, 1.2), bevel=0)
    bx(a, "bracket", (0.1, 0.5, 0.1), m["iron"], loc=(0.9, -0.1, 2.6), bevel=0)
    C.cylinder(a, "brazier bowl", 0.22, 0.15, m["iron"], loc=(0.9, -0.35, 2.55), sides=8, radius_top=0.3, bevel=0)
    C.gem(a, "brazier flame", 0.2, 0.5, 0.0, m["fire"], loc=(0.9, -0.35, 2.7), sides=5)
    bx(a, "bench", (1.6, 0.4, 0.45), m["wood"], loc=(0.6, -0.4, 0.22), bevel=0.02)
    bx(a, "floor slab", (4.4, 4.4, 0.12), m["gd"], loc=(-0.2, -1.4, 0.06), bevel=0.01)


def dwa_barrel(a, rng, w):
    m = DW(w)
    barrel_at(a, "barrel", m["wood"], m["iron"], 0, 0, r=0.48, h=1.0)
    C.torus(a, "brass hoop", 0.46, 0.03, m["brass"], loc=(0, 0, 0.5), seg=10, rseg=4)


def dwa_tool_locker(a, rng, w):
    m = DW(w)
    bx(a, "carcass", (1.3, 0.6, 2.1), m["iron"], loc=(0, 0, 1.05), bevel=0.03)
    for sx in (-1, 1):
        bx(a, f"door {sx}", (0.58, 0.06, 1.9), m["g"], loc=(sx * 0.31, -0.32, 1.1), bevel=0.02)
        bx(a, f"door band {sx}", (0.58, 0.07, 0.12), m["brass"], loc=(sx * 0.31, -0.33, 1.6), bevel=0)
        bx(a, f"handle {sx}", (0.05, 0.08, 0.3), m["brass"], loc=(sx * 0.07, -0.39, 1.1), bevel=0)
    bx(a, "pick on wall", (0.06, 0.06, 0.9), m["wood"], loc=(1.1, 0.1, 1.2), rot=(0, 20, 0), bevel=0)
    C.wedge(a, "pick head", (0.06, 0.5, 0.15), m["steel"], loc=(1.28, 0.1, 1.62), bevel=0)
    bx(a, "rune dash", (0.6, 0.03, 0.1), m["rune"], loc=(0, -0.37, 2.0), bevel=0)


def dwa_bunk(a, rng, w):
    m = DW(w)
    for sx in (-1, 1):
        bx(a, f"post {sx}", (0.15, 0.15, 2.0), m["wood"], loc=(sx * 0.55, 0.9, 1.0), bevel=0)
        bx(a, f"post front {sx}", (0.15, 0.15, 2.0), m["wood"], loc=(sx * 0.55, -0.9, 1.0), bevel=0)
    for z in (0.45, 1.35):
        bx(a, f"bed board {z}", (1.2, 2.0, 0.1), m["wood"], loc=(0, 0, z), bevel=0.01)
        bx(a, f"straw {z}", (1.05, 1.8, 0.14), m["leather"], loc=(0, 0, z + 0.12), bevel=0.04)
    bx(a, "stone footing", (1.5, 2.3, 0.2), m["gd"], loc=(0, 0, 0.1), bevel=0.02)
    bx(a, "ladder", (0.08, 0.08, 1.3), m["wood"], loc=(0.45, -1.05, 0.7), rot=(0, 0, 0), bevel=0)
    bx(a, "axe on post", (0.05, 0.4, 0.05), m["steel"], loc=(-0.55, -0.9, 1.7), bevel=0)


def dwa_kitchen_hearth(a, rng, w):
    m = DW(w)
    bx(a, "hearth block", (3.0, 1.2, 1.1), m["g"], loc=(0, 0.5, 0.55), bevel=0.04)
    bx(a, "firebox", (1.6, 0.6, 0.7), m["gd"], loc=(0, 0.2, 0.55), bevel=0)
    C.gem(a, "fire", 0.35, 0.6, 0.0, m["fire"], loc=(0, 0.2, 0.25), sides=5)
    bx(a, "hood", (2.2, 1.0, 0.15), m["gd"], loc=(0, 0.5, 2.0), bevel=0.02)
    bx(a, "chimney", (1.0, 0.8, 1.6), m["g"], loc=(0, 0.6, 2.9), bevel=0.03)
    bx(a, "spit rod", (2.0, 0.05, 0.05), m["iron"], loc=(0, -0.05, 1.25), bevel=0)
    C.cylinder(a, "cauldron", 0.3, 0.4, m["iron"], loc=(0.6, 0.1, 0.4), sides=8, radius_top=0.34, bevel=0)
    bx(a, "prep table", (1.6, 0.7, 0.8), m["wood"], loc=(-0.2, -1.2, 0.4), bevel=0.03)
    for i in range(3):
        C.cylinder(a, f"pot {i}", 0.09, 0.14, m["brass"], loc=(-0.8 + i * 0.4, -1.2, 0.87), sides=7, bevel=0)
    bx(a, "rune dash", (1.4, 0.03, 0.1), m["rune"], loc=(0, -0.12, 1.0), bevel=0)


# ------------------------------------------------------------------ orcs (ashlands)
def OR(w):
    return dict(bs=pm(w, "basalt"), rust=pm(w, "rust"), bone=pm(w, "bone"), iron=pm(w, "iron"), red=pm(w, "red_cloth"), hide=pm(w, "hide"),
                wood=pm(w, "wood"), fire=pm(w, "lava_glow"))


def orc_armoury_rack(a, rng, w):
    m = OR(w)
    for sx in (-1, 1):
        bx(a, f"upright {sx}", (0.18, 0.18, 2.2), m["wood"], loc=(sx * 1.2, 0, 1.1), rot=(0, rng.uniform(-4, 4), rng.uniform(-6, 6)), bevel=0)
    for z in (0.7, 1.5):
        bx(a, f"rail {z}", (2.7, 0.14, 0.14), m["wood"], loc=(0, 0, z), rot=(0, rng.uniform(-3, 3), 0), bevel=0)
    for i in range(5):
        x = -0.95 + i * 0.48
        bx(a, f"blade {i}", (0.1, 0.04, rng.uniform(1.0, 1.5)), m["rust"], loc=(x, -0.05, 1.1), rot=(0, rng.uniform(-8, 8), rng.uniform(-6, 6)), bevel=0)
        bx(a, f"grip {i}", (0.08, 0.06, 0.25), m["hide"], loc=(x, -0.05, 1.75), bevel=0)
    C.cylinder(a, "shield", 0.45, 0.08, m["wood"], loc=(0.7, 0.2, 0.5), rot=(90, 0, 0), sides=8, bevel=0)
    C.cylinder(a, "shield boss", 0.12, 0.1, m["iron"], loc=(0.7, 0.14, 0.5), rot=(90, 0, 0), sides=6, bevel=0)
    rk(a, "skull", (0.3, 0.35, 0.3), m["bone"], (-1.2, -0.1, 2.25), 1560, flat=False, detail=0)
    bx(a, "club", (0.14, 0.14, 0.9), m["wood"], loc=(-0.5, 0.05, 0.45), rot=(0, 12, 0), bevel=0)


def orc_chest(a, rng, w):
    m = OR(w)
    bx(a, "body", (1.2, 0.7, 0.6), m["wood"], loc=(0, 0, 0.3), rot=(0, 0, 3), bevel=0.02)
    bx(a, "hide wrap", (1.25, 0.72, 0.25), m["hide"], loc=(0, 0, 0.5), rot=(0, 0, 3), bevel=0.04)
    bx(a, "lid", (1.2, 0.7, 0.2), m["wood"], loc=(0, 0, 0.72), rot=(0, 0, 3), bevel=0.02)
    for x in (-0.4, 0.4):
        bx(a, f"iron strap {x}", (0.1, 0.76, 0.85), m["iron"], loc=(x, 0, 0.45), rot=(0, 0, 3), bevel=0)
    rk(a, "bone latch", (0.14, 0.14, 0.2), m["bone"], (0, -0.4, 0.5), 1565, flat=False, detail=0)


def orc_barrel(a, rng, w):
    m = OR(w)
    barrel_at(a, "barrel", m["wood"], m["iron"], 0, 0, r=0.48, h=1.0)
    bx(a, "pitch drip", (0.1, 0.05, 0.6), m["bs"], loc=(0.3, -0.45, 0.6), bevel=0)


def orc_war_table(a, rng, w):
    m = OR(w)
    bx(a, "table top", (2.6, 1.3, 0.14), m["wood"], loc=(0, 0, 0.85), rot=(0, 0, 2), bevel=0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"leg {sx}{sy}", (0.16, 0.16, 0.85), m["wood"], loc=(sx * 1.1, sy * 0.5, 0.42), rot=(rng.uniform(-4, 4), rng.uniform(-4, 4), 0), bevel=0)
    bx(a, "map hide", (1.4, 0.9, 0.03), m["hide"], loc=(0, 0, 0.94), rot=(0, 0, -5), bevel=0)
    for i in range(3):
        bx(a, f"dagger {i}", (0.05, 0.4, 0.04), m["rust"], loc=(0.8, -0.3 + i * 0.25, 0.95), rot=(0, 0, 25 * i), bevel=0)
    rk(a, "skull cup", (0.22, 0.25, 0.2), m["bone"], (-0.9, 0.25, 0.92), 1570, flat=False, detail=0)
    C.gem(a, "candle stub", 0.05, 0.14, 0.0, m["fire"], loc=(-0.5, -0.3, 0.92), sides=4)
    for i, x in enumerate((-1.6, 1.6)):
        bx(a, f"bench {i}", (0.3, 1.5, 0.45), m["wood"], loc=(x * 1.0, 0, 0.22), bevel=0)


# ------------------------------------------------------------------ registry
def S(*pts):
    return list(pts)


PIECES = [
    # humans
    make_piece("cottage-hearth", "Humans cottage hearth", "Stone hearth with mantel, chimney breast, crane and pot, stool and broom: cottage focal prop with a story prop (HUM interiors).", "hum", cottage_hearth,
               snaps=S(("wall", "wall", 0, 0.9, 0, 0), ("fire", "light", 0, 0.35, 0.5, 0), ("pot", "loot-spawn", 0.05, 0.5, 1.7, 0), ("stool", "prop-slot", -1.5, -0.6, 0.4, 0)),
               col=[("hearth", (2.6, 1.4, 2.2), (0, 0.2, 1.1))]),
    make_piece("inn-bar", "Humans inn bar", "Inn counter with kegs, tankards, stools, lamp and sign board (inn focal prop).", "hum", inn_bar,
               snaps=S(("wall", "wall", 0, 1.0, 0, 0), ("stool L", "prop-slot", -1.0, -1.5, 0.75, 0), ("stool R", "prop-slot", 1.0, -1.5, 0.75, 0), ("counter", "loot-spawn", 0, -0.6, 1.1, 0), ("lamp", "light", 1.4, -0.6, 1.2, 0)),
               col=[("counter", (3.8, 1.0, 1.1), (0, -0.6, 0.55)), ("kegs", (3.4, 0.7, 0.7), (0, 0.75, 0.35))]),
    make_piece("smithy-anvil", "Humans smithy anvil and forge", "Anvil on a stump, brick forge with hood and flue, bellows, quench barrel, tongs (blacksmith focal prop).", "hum", smithy_anvil,
               snaps=S(("wall", "wall", 0.5, 1.2, 0, 0), ("anvil", "prop-slot", 0, -0.9, 0.9, 0), ("coals", "light", 0.5, 0.55, 1.0, 0), ("barrel", "loot-spawn", -1.5, -0.2, 0.85, 0)),
               col=[("forge", (1.7, 1.2, 2.2), (0.5, 0.6, 1.1)), ("anvil", (0.9, 0.5, 0.9), (0, -0.9, 0.45))]),
    make_piece("barrel", "Humans barrel (loot container)", "Hooped oak barrel with lid and ladle: loot container variant 'barrel', tier low.", "hum", hum_barrel,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0, 0, 1.0, 0)), loot={"container": "barrel", "tier": 1, "defaultTable": "household"},
               col=[("barrel", (0.9, 0.9, 1.0), (0, 0, 0.5))]),
    make_piece("crate-stack", "Humans crate stack (loot container)", "Strapped crates and two sacks: loot container variant 'crate', tier low-mid.", "hum", hum_crates,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0.1, 0.05, 1.3, 0)), loot={"container": "crate", "tier": 2, "defaultTable": "trade goods"},
               col=[("stack", (1.8, 1.2, 1.3), (0.1, 0, 0.65))]),
    make_piece("cottage-bed", "Humans cottage bed", "Plain timber bed with straw tick, blanket, pillow and chest at the foot (cottage story prop).", "hum", cottage_bed,
               snaps=S(("wall", "wall", 0, 1.1, 0, 0), ("chest", "loot-spawn", 0, -1.35, 0.45, 0)), col=[("bed", (1.3, 2.6, 0.8), (0, -0.2, 0.4))]),
    # elves
    make_piece("root-table", "Elves root-hall table", "Round table on four living-root legs with bowls, a moonstone lantern and stump seats (root-hall focal prop).", "elf", root_table,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("lantern", "light", 0, 0, 1.1, 0), ("seat A", "prop-slot", -1.4, -0.4, 0.45, 0), ("seat B", "prop-slot", 1.4, -0.6, 0.45, 0)),
               col=[("table", (2.0, 2.0, 0.95), (0, 0, 0.48))]),
    make_piece("talan-bed", "Elves talan bed", "Round moss bed on a wooden dais under a drape canopy with a moon lamp (talan interior story prop).", "elf", talan_bed,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("lamp", "light", 0, 0.9, 0.9, 0)), col=[("bed", (2.2, 2.2, 0.7), (0, 0, 0.35))]),
    make_piece("carved-chest", "Elves carved chest (loot container)", "Silver-wood chest with leaf-gold bands, moonstone lock and root feet: loot container 'chest', tier mid.", "elf", elf_chest,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0, 0, 0.9, 0)), loot={"container": "chest", "tier": 3, "defaultTable": "fine goods"},
               col=[("chest", (1.1, 0.65, 0.9), (0, 0, 0.45))]),
    make_piece("leaf-shelf", "Elves leaf shelf (loot container)", "Three-level shelf with jars, scrolls, books and a moon glow: loot container 'rack' (alchemy and lore).", "elf", leaf_shelf,
               snaps=S(("wall", "wall", 0, 0.4, 0, 0), ("loot", "loot-spawn", 0, 0.1, 1.1, 0), ("glow", "light", 0.7, 0.1, 1.1, 0)), loot={"container": "rack", "tier": 2, "defaultTable": "alchemy and lore"},
               col=[("shelf", (1.9, 0.4, 2.0), (0, 0.1, 1.0))]),
    # dwarves
    make_piece("hall-corner", "Dwarves hall corner", "Two stone walls meeting at a corner pier with rune dashes, a wall brazier and a bench: modular hall corner with one dominant light.", "dwa", dwa_hall_corner,
               snaps=S(("corner", "corner", -1.75, 0.45, 0, 0), ("wall A end", "wall", 2.0, 0.35, 0, 0), ("wall B end", "wall", -1.65, -3.6, 0, 90), ("brazier", "light", 0.9, -0.35, 2.7, 0), ("bench", "prop-slot", 0.6, -0.4, 0.45, 0)),
               col=[("wall A", (4.0, 0.7, 4.5), (0, 0.35, 2.25)), ("wall B", (0.7, 4.0, 4.5), (-1.65, -1.6, 2.25))]),
    make_piece("barrel", "Dwarves barrel (loot container)", "Iron-hooped ale barrel with a brass hoop: loot container 'barrel', tier low.", "dwa", dwa_barrel,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0, 0, 1.0, 0)), loot={"container": "barrel", "tier": 1, "defaultTable": "provisions"},
               col=[("barrel", (1.0, 1.0, 1.0), (0, 0, 0.5))]),
    make_piece("tool-locker", "Dwarves tool locker (loot container)", "Iron locker with slate doors, brass bands, rune dash and a pick on the wall: loot container 'locker', tier mid.", "dwa", dwa_tool_locker,
               snaps=S(("wall", "wall", 0, 0.3, 0, 0), ("loot", "loot-spawn", 0, -0.2, 1.1, 0)), loot={"container": "locker", "tier": 2, "defaultTable": "tools and ore"},
               col=[("locker", (1.3, 0.6, 2.1), (0, 0, 1.05))]),
    make_piece("bunk", "Dwarves barracks bunk", "Two-tier timber bunk on a stone footing with leather bedding (barracks prop).", "dwa", dwa_bunk,
               snaps=S(("wall", "wall", 0, 1.2, 0, 0), ("lower", "loot-spawn", 0, 0, 0.7, 0)), col=[("bunk", (1.5, 2.3, 2.0), (0, 0, 1.0))]),
    make_piece("kitchen-hearth", "Dwarves kitchen hearth", "Stone hearth with hood and chimney, spit rod, cauldron, prep table with pots and a rune dash (kitchen focal prop).", "dwa", dwa_kitchen_hearth,
               snaps=S(("wall", "wall", 0, 1.1, 0, 0), ("fire", "light", 0, 0.2, 0.5, 0), ("table", "loot-spawn", -0.2, -1.2, 0.95, 0)),
               col=[("hearth", (3.0, 1.2, 1.1), (0, 0.5, 0.55)), ("table", (1.6, 0.7, 0.8), (-0.2, -1.2, 0.4))]),
    # orcs
    make_piece("armoury-rack", "Orcs armoury rack (loot container)", "Crooked timber rack with notched rusted blades, a club, a shield and a skull: loot container 'rack', tier mid.", "orc", orc_armoury_rack,
               snaps=S(("wall", "wall", 0, 0.3, 0, 0), ("loot", "loot-spawn", 0, -0.05, 1.2, 0)), loot={"container": "rack", "tier": 2, "defaultTable": "weapons (rusted)"},
               col=[("rack", (2.7, 0.5, 2.2), (0, 0, 1.1))]),
    make_piece("loot-chest", "Orcs hide-bound chest (loot container)", "Crude timber chest wrapped in hide with iron straps and a bone latch: loot container 'chest', tier mid.", "orc", orc_chest,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0, 0, 0.9, 0)), loot={"container": "chest", "tier": 2, "defaultTable": "plunder"},
               col=[("chest", (1.2, 0.7, 0.8), (0, 0, 0.4))]),
    make_piece("barrel", "Orcs pitch barrel (loot container)", "Blackened barrel with iron hoops and a pitch drip: loot container 'barrel', tier low.", "orc", orc_barrel,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("loot", "loot-spawn", 0, 0, 1.0, 0)), loot={"container": "barrel", "tier": 1, "defaultTable": "pitch and grog"},
               col=[("barrel", (1.0, 1.0, 1.0), (0, 0, 0.5))]),
    make_piece("war-table", "Orcs war table", "Rough table with a hide map, daggers, a skull cup and a candle stub, flanked by benches (longhouse focal prop).", "orc", orc_war_table,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("map", "loot-spawn", 0, 0, 1.0, 0), ("candle", "light", -0.5, -0.3, 1.0, 0)),
               col=[("table", (2.6, 1.3, 0.95), (0, 0, 0.48))]),
]
