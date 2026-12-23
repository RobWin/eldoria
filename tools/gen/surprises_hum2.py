"""Humans batch 4: more interior props, loot/story pieces and two far-LOD horizon silhouettes (Greenvale palette).

Metres, Z up, front -Y, back of wall-hugging pieces at +Y, ground z = 0, one mesh per id, <= 6 materials.
Props are drawn on the 8-stud interior sheet (surprises_trim.INTERIOR_NAMES), tent/haystack/far-* on the exterior sheet.
Snap kinds: wall, floor, loot-spawn, light, prop-slot. The "Front" snap is added by make_piece.
"""
import math

import common as C
from surprises_lib import bx, make_piece, pm, rk


def HM(w):
    return dict(oak=pm(w, "oak"), oakd=pm(w, "oak_dark"), iron=pm(w, "iron"), brass=pm(w, "brass"), st=pm(w, "stone"), std=pm(w, "stone_dark"),
                pl=pm(w, "plaster"), thatch=pm(w, "thatch"), red=pm(w, "barn_red"), roof=pm(w, "roof_red"), glow=pm(w, "lamp_glow"),
                moss=pm(w, "moss"), leaf=pm(w, "leaf"), water=pm(w, "water"))


S = lambda *p: list(p)  # noqa: E731


# ------------------------------------------------------------------ cottage table with benches
def cottage_table(a, rng, w):
    m = HM(w)
    bx(a, "table top", (1.7, 0.9, 0.08), m["oak"], loc=(0, 0, 0.78), bevel=0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"leg {sx}{sy}", (0.09, 0.09, 0.76), m["oakd"], loc=(sx * 0.75, sy * 0.35, 0.38), bevel=0)
    bx(a, "stretcher", (1.5, 0.06, 0.06), m["oakd"], loc=(0, 0, 0.3), bevel=0)
    for sy in (-1, 1):
        bx(a, f"bench {sy}", (1.5, 0.3, 0.06), m["oak"], loc=(0, sy * 0.72, 0.46), bevel=0.02)
        for sx in (-1, 1):
            bx(a, f"bench leg {sx}{sy}", (0.07, 0.25, 0.44), m["oakd"], loc=(sx * 0.6, sy * 0.72, 0.22), bevel=0)
    C.cylinder(a, "bowl", 0.14, 0.07, m["std"], loc=(-0.35, 0.05, 0.85), sides=8, radius_top=0.18, bevel=0)
    C.cylinder(a, "loaf", 0.12, 0.08, m["thatch"], loc=(0.1, -0.1, 0.86), sides=8, bevel=0)
    C.cylinder(a, "candle", 0.03, 0.18, m["pl"], loc=(0.5, 0.0, 0.91), sides=6, bevel=0)
    C.gem(a, "flame", 0.03, 0.06, 0.0, m["glow"], loc=(0.5, 0.0, 1.0), sides=5)


# ------------------------------------------------------------------ wall shelf
def cottage_shelf(a, rng, w):
    m = HM(w)
    for sx in (-1, 1):
        bx(a, f"side {sx}", (0.06, 0.4, 2.0), m["oakd"], loc=(sx * 0.67, 0, 1.0), bevel=0.01)
    bx(a, "back", (1.4, 0.04, 2.0), m["oakd"], loc=(0, 0.18, 1.0), bevel=0)
    for i, z in enumerate((0.1, 0.62, 1.14, 1.66, 2.0)):
        bx(a, f"board {i}", (1.4, 0.4, 0.05), m["oak"], loc=(0, 0, z), bevel=0.01)
    for i in range(4):
        C.cylinder(a, f"jar {i}", 0.07, 0.2, m["std"], loc=(-0.45 + i * 0.2, -0.02, 0.77), sides=8, bevel=0)
    for i in range(6):
        h = 0.26 + 0.04 * (i % 3)
        bx(a, f"book {i}", (0.06, 0.22, h), (m["red"], m["oak"], m["brass"])[i % 3], loc=(-0.55 + i * 0.075, -0.02, 1.17 + h / 2), bevel=0)
    C.cylinder(a, "crock", 0.14, 0.3, m["oak"], loc=(0.4, 0.0, 1.84), sides=8, radius_top=0.16, bevel=0)
    rk(a, "sack", (0.4, 0.3, 0.4), m["thatch"], (-0.35, 0.0, 0.15), 1601, jag=0.08)


# ------------------------------------------------------------------ tavern table and stools
def tavern_table(a, rng, w):
    m = HM(w)
    C.cylinder(a, "top", 0.8, 0.07, m["oak"], loc=(0, 0, 0.8), sides=12, bevel=0)
    C.cylinder(a, "post", 0.12, 0.76, m["oakd"], loc=(0, 0, 0.38), sides=8, bevel=0)
    for i in range(3):
        ang = math.radians(120 * i + 30)
        bx(a, f"foot {i}", (0.7, 0.1, 0.08), m["oakd"], loc=(0.3 * math.cos(ang), 0.3 * math.sin(ang), 0.05), rot=(0, 0, math.degrees(ang)), bevel=0)
        sx, sy = 1.2 * math.cos(ang + 0.6), 1.2 * math.sin(ang + 0.6)
        C.cylinder(a, f"stool {i}", 0.22, 0.06, m["oak"], loc=(sx, sy, 0.46), sides=8, bevel=0)
        for k in range(3):
            lk = math.radians(120 * k)
            bx(a, f"stool {i} leg {k}", (0.05, 0.05, 0.44), m["oakd"], loc=(sx + 0.14 * math.cos(lk), sy + 0.14 * math.sin(lk), 0.22), bevel=0)
        C.cylinder(a, f"tankard {i}", 0.06, 0.13, m["brass"], loc=(0.45 * math.cos(ang + 0.6), 0.45 * math.sin(ang + 0.6), 0.9), sides=8, bevel=0)
    C.cylinder(a, "lantern", 0.07, 0.18, m["iron"], loc=(0, 0, 0.93), sides=6, bevel=0)
    C.gem(a, "lantern glow", 0.05, 0.1, 0.0, m["glow"], loc=(0, 0, 0.93), sides=5)


# ------------------------------------------------------------------ hermit cauldron and herb rack
def hermit_cauldron(a, rng, w):
    m = HM(w)
    for i in range(8):
        ang = math.radians(45 * i)
        rk(a, f"fire stone {i}", (0.28, 0.25, 0.2), m["std"], (0.7 * math.cos(ang), 0.7 * math.sin(ang), 0.0), 1620 + i, jag=0.06)
    C.cylinder(a, "embers", 0.45, 0.05, m["glow"], loc=(0, 0, 0.05), sides=8, bevel=0)
    for i in range(3):
        ang = math.radians(120 * i + 90)
        C.tube(a, f"tripod leg {i}", [(0.65 * math.cos(ang), 0.65 * math.sin(ang), 0.0), (0.0, 0.0, 1.75)], 0.035, m["oakd"], sides=5)
    C.lathe(a, "cauldron", [(0.0, 0.0), (0.3, 0.05), (0.42, 0.3), (0.38, 0.55), (0.0, 0.55)], m["iron"], loc=(0, 0, 0.55), sides=10)
    C.cylinder(a, "brew", 0.36, 0.03, m["moss"], loc=(0, 0, 1.08), sides=10, bevel=0)
    bx(a, "ladle", (0.04, 0.6, 0.04), m["oakd"], loc=(0.25, -0.15, 1.2), rot=(0, 0, 25), bevel=0)
    # herb drying rack
    for sx in (-1, 1):
        bx(a, f"rack post {sx}", (0.07, 0.07, 1.9), m["oakd"], loc=(sx * 1.0, 1.3, 0.95), bevel=0)
    bx(a, "rack bar", (2.1, 0.06, 0.06), m["oak"], loc=(0, 1.3, 1.85), bevel=0)
    for i in range(6):
        x = -0.75 + i * 0.3
        C.cylinder(a, f"herb bundle {i}", 0.05, 0.4, m["leaf"], loc=(x, 1.3, 1.62), sides=5, radius_top=0.1, bevel=0)


# ------------------------------------------------------------------ prisoner cage
def prisoner_cage(a, rng, w):
    m = HM(w)
    bx(a, "floor", (2.0, 2.0, 0.12), m["oakd"], loc=(0, 0, 0.14), bevel=0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"post {sx}{sy}", (0.1, 0.1, 2.1), m["iron"], loc=(sx * 0.95, sy * 0.95, 1.1), bevel=0)
    for z, nm in ((0.22, "low"), (2.12, "top")):
        bx(a, f"ring {nm} x1", (2.0, 0.08, 0.08), m["iron"], loc=(0, 0.95, z), bevel=0)
        bx(a, f"ring {nm} x2", (2.0, 0.08, 0.08), m["iron"], loc=(0, -0.95, z), bevel=0)
        bx(a, f"ring {nm} y1", (0.08, 2.0, 0.08), m["iron"], loc=(0.95, 0, z), bevel=0)
        bx(a, f"ring {nm} y2", (0.08, 2.0, 0.08), m["iron"], loc=(-0.95, 0, z), bevel=0)
    for i in range(7):
        x = -0.72 + i * 0.24
        bx(a, f"bar back {i}", (0.04, 0.04, 1.9), m["iron"], loc=(x, 0.95, 1.17), bevel=0)
        bx(a, f"bar front {i}", (0.04, 0.04, 1.9), m["iron"], loc=(x, -0.95, 1.17), bevel=0)
    for i in range(5):
        y = -0.72 + i * 0.36
        bx(a, f"bar L {i}", (0.04, 0.04, 1.9), m["iron"], loc=(-0.95, y, 1.17), bevel=0)
        bx(a, f"bar R {i}", (0.04, 0.04, 1.9), m["iron"], loc=(0.95, y, 1.17), bevel=0)
    bx(a, "lock", (0.14, 0.06, 0.18), m["brass"], loc=(0.3, -0.99, 1.0), bevel=0.01)
    rk(a, "straw", (1.3, 1.1, 0.2), m["thatch"], (-0.2, 0.2, 0.2), 1630, jag=0.06)
    C.cylinder(a, "bucket", 0.16, 0.26, m["oak"], loc=(0.65, 0.65, 0.33), sides=8, radius_top=0.2, bevel=0)
    C.tube(a, "chain", [(-0.9, 0.9, 0.5), (-0.9, 0.8, 0.2), (-0.7, 0.7, 0.15)], 0.02, m["iron"], sides=4)


# ------------------------------------------------------------------ bandit tent
def bandit_tent(a, rng, w):
    m = HM(w)
    ang = math.degrees(math.atan2(2.2, 1.7))
    L = math.hypot(1.7, 2.2)
    for sx in (-1, 1):
        bx(a, f"tent panel {sx}", (L, 4.0, 0.05), m["thatch"] if sx < 0 else m["red"], loc=(sx * 0.85, 0, 1.12), rot=(0, sx * ang, 0), bevel=0)
    bx(a, "ridge pole", (0.08, 4.4, 0.08), m["oakd"], loc=(0, 0, 2.2), bevel=0)
    for sy in (-1, 1):
        bx(a, f"pole {sy}", (0.08, 0.08, 2.2), m["oakd"], loc=(0, sy * 2.15, 1.1), bevel=0)
    bx(a, "back flap", (3.4, 0.05, 1.3), m["red"], loc=(0, 2.0, 0.65), bevel=0)
    bx(a, "ground sheet", (3.0, 3.6, 0.04), m["oakd"], loc=(0, 0, 0.03), bevel=0)
    rk(a, "bedroll", (0.6, 1.7, 0.25), m["thatch"], (-0.9, 0.2, 0.05), 1640, jag=0.05)
    bx(a, "supply crate", (0.6, 0.5, 0.5), m["oak"], loc=(0.9, 1.3, 0.28), bevel=0.02)
    C.cylinder(a, "lamp", 0.06, 0.16, m["iron"], loc=(0.9, 1.3, 0.6), sides=6, bevel=0)
    C.gem(a, "lamp glow", 0.045, 0.09, 0.0, m["glow"], loc=(0.9, 1.3, 0.7), sides=5)


# ------------------------------------------------------------------ haystack
def haystack(a, rng, w):
    m = HM(w)
    rk(a, "stack", (2.6, 2.4, 2.1), m["thatch"], (0, 0, 0.0), 1650, jag=0.12)
    rk(a, "stack top", (1.5, 1.4, 1.0), m["thatch"], (0.1, 0, 1.4), 1651, jag=0.1, flat=False)
    rk(a, "loose hay", (1.2, 1.0, 0.25), m["thatch"], (1.7, -0.9, 0.0), 1652, jag=0.08)
    bx(a, "pitchfork shaft", (0.04, 0.04, 1.7), m["oakd"], loc=(-1.5, -1.0, 0.85), rot=(12, 0, 0), bevel=0)
    for i in range(3):
        bx(a, f"tine {i}", (0.025, 0.025, 0.3), m["iron"], loc=(-1.5 + (i - 1) * 0.07, -1.22, 1.75), rot=(12, 0, 0), bevel=0)


# ------------------------------------------------------------------ sarcophagus
def sarcophagus(a, rng, w):
    m = HM(w)
    bx(a, "plinth", (1.3, 2.5, 0.25), m["std"], loc=(0, 0, 0.125), bevel=0.04)
    bx(a, "chest", (1.0, 2.2, 0.6), m["st"], loc=(0, 0, 0.55), bevel=0.05)
    bx(a, "lid", (1.1, 2.3, 0.18), m["st"], loc=(0.05, 0.05, 0.94), rot=(0, 0, 3), bevel=0.06)
    bx(a, "carved cross long", (0.1, 1.5, 0.03), m["std"], loc=(0.05, 0.05, 1.05), rot=(0, 0, 3), bevel=0)
    bx(a, "carved cross short", (0.6, 0.1, 0.03), m["std"], loc=(0.05, 0.4, 1.05), rot=(0, 0, 3), bevel=0)
    for sy in (-1, 1):
        C.cylinder(a, f"corner post {sy}", 0.1, 0.9, m["std"], loc=(-0.65, sy * 1.2, 0.45), sides=6, bevel=0)
    C.cylinder(a, "grave candle", 0.05, 0.25, m["pl"], loc=(0.8, -1.0, 0.13), sides=6, bevel=0)
    C.gem(a, "grave flame", 0.03, 0.07, 0.0, m["glow"], loc=(0.8, -1.0, 0.3), sides=5)
    rk(a, "rubble", (0.5, 0.4, 0.2), m["std"], (-0.9, -1.1, 0.0), 1660, jag=0.15)


# ------------------------------------------------------------------ captain's desk
def captain_desk(a, rng, w):
    m = HM(w)
    bx(a, "desk top", (1.8, 0.9, 0.07), m["oakd"], loc=(0, 0.2, 0.82), bevel=0.02)
    for sx in (-1, 1):
        bx(a, f"drawer block {sx}", (0.5, 0.8, 0.78), m["oak"], loc=(sx * 0.65, 0.2, 0.39), bevel=0.02)
    bx(a, "chart", (1.0, 0.7, 0.01), m["pl"], loc=(-0.1, 0.2, 0.87), rot=(0, 0, 8), bevel=0)
    C.cylinder(a, "inkwell", 0.05, 0.1, m["iron"], loc=(0.6, 0.0, 0.91), sides=6, bevel=0)
    bx(a, "quill", (0.01, 0.2, 0.01), m["pl"], loc=(0.62, 0.0, 1.0), rot=(0, 25, 0), bevel=0)
    C.cylinder(a, "spyglass", 0.04, 0.55, m["brass"], loc=(-0.65, 0.05, 0.9), rot=(0, 90, 20), sides=8, bevel=0)
    # chair
    bx(a, "seat", (0.5, 0.5, 0.06), m["oak"], loc=(0, -0.9, 0.5), bevel=0.02)
    bx(a, "chair back", (0.5, 0.06, 0.7), m["oak"], loc=(0, -1.15, 0.9), bevel=0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            bx(a, f"chair leg {sx}{sy}", (0.05, 0.05, 0.5), m["oakd"], loc=(sx * 0.21, -0.9 + sy * 0.21, 0.25), bevel=0)
    # lantern on a hook and sea chest
    bx(a, "sea chest", (0.9, 0.5, 0.45), m["oakd"], loc=(1.4, 0.9, 0.23), bevel=0.02)
    bx(a, "sea chest band", (0.92, 0.07, 0.47), m["iron"], loc=(1.4, 0.9, 0.23), bevel=0)
    C.cylinder(a, "lantern", 0.08, 0.2, m["brass"], loc=(0.9, 0.0, 0.97), sides=6, bevel=0)
    C.gem(a, "lantern glow", 0.06, 0.12, 0.0, m["glow"], loc=(0.9, 0.0, 0.97), sides=5)


# ------------------------------------------------------------------ weapon rack
def weapon_rack(a, rng, w):
    m = HM(w)
    for sx in (-1, 1):
        bx(a, f"upright {sx}", (0.1, 0.1, 1.9), m["oakd"], loc=(sx * 1.0, 0, 0.95), bevel=0)
        bx(a, f"foot {sx}", (0.1, 0.6, 0.08), m["oakd"], loc=(sx * 1.0, 0, 0.04), bevel=0)
    for z in (0.5, 1.3):
        bx(a, f"rail {z}", (2.1, 0.08, 0.08), m["oak"], loc=(0, 0, z), bevel=0)
    for i in range(5):
        x = -0.75 + i * 0.37
        bx(a, f"spear shaft {i}", (0.04, 0.04, 2.1), m["oak"], loc=(x, -0.06, 1.1), rot=(0, 0, 0), bevel=0)
        C.cone(a, f"spear head {i}", 0.06, 0.25, m["iron"], loc=(x, -0.06, 2.25), sides=4) if hasattr(C, "cone") else \
            C.cylinder(a, f"spear head {i}", 0.06, 0.25, m["iron"], loc=(x, -0.06, 2.25), sides=4, radius_top=0.0, bevel=0)
    C.cylinder(a, "shield", 0.4, 0.06, m["red"], loc=(0.0, 0.18, 1.0), rot=(90, 0, 0), sides=12, bevel=0)
    C.cylinder(a, "shield boss", 0.1, 0.1, m["iron"], loc=(0.0, 0.12, 1.0), rot=(90, 0, 0), sides=8, bevel=0)
    for i, x in enumerate((-0.6, 0.6)):
        bx(a, f"sword blade {i}", (0.06, 0.02, 0.9), m["iron"], loc=(x, 0.12, 0.85), bevel=0)
        bx(a, f"sword guard {i}", (0.26, 0.04, 0.04), m["brass"], loc=(x, 0.12, 1.32), bevel=0)


# ------------------------------------------------------------------ far-LOD silhouettes (no collision, low triangles)
def house(a, name, x, y, ww, dd, hh, rh, yaw, wall, roof):
    bx(a, f"{name} walls", (ww, dd, hh), wall, loc=(x, y, hh / 2), rot=(0, 0, yaw), bevel=0)
    C.slab(a, f"{name} roof", [(-ww / 2 - 0.25, 0), (ww / 2 + 0.25, 0), (0, rh)], dd + 0.5, roof, loc=(x, y, hh), rot=(0, 0, yaw), axis="Y")


def far_village(a, rng, w):
    m = HM(w)
    spots = [(-5.5, -4.0, 3.4, 2.8, 2.4, 1.6, 0), (-1.0, -5.5, 3.0, 2.6, 2.3, 1.5, 12), (4.0, -4.0, 3.6, 3.0, 2.5, 1.7, -8),
             (6.5, 0.5, 3.0, 2.6, 2.3, 1.5, 85), (-6.0, 1.5, 3.2, 2.8, 2.4, 1.6, 95), (3.5, 5.0, 3.4, 2.8, 2.4, 1.6, 170),
             (-2.5, 6.0, 3.0, 2.6, 2.3, 1.5, 190), (1.0, -2.3, 3.8, 3.0, 2.8, 1.9, 4)]
    for i, (x, y, ww, dd, hh, rh, yaw) in enumerate(spots):
        house(a, f"house {i}", x, y, ww, dd, hh, rh, yaw, m["pl"], m["roof"] if i % 3 else m["thatch"])
    # chapel with spire
    bx(a, "chapel nave", (3.0, 5.0, 3.2), m["st"], loc=(-0.2, 2.5, 1.6), bevel=0)
    C.slab(a, "chapel roof", [(-1.75, 0), (1.75, 0), (0, 1.8)], 5.4, m["roof"], loc=(-0.2, 2.5, 3.2), axis="Y")
    bx(a, "chapel tower", (1.6, 1.6, 6.0), m["st"], loc=(-0.2, 5.4, 3.0), bevel=0)
    C.cylinder(a, "spire", 1.05, 3.4, m["roof"], loc=(-0.2, 5.4, 7.7), sides=4, radius_top=0.02, rot=(0, 0, 45), bevel=0)
    # smoke columns as thin pale prisms read at distance, well and wall stubs
    C.cylinder(a, "well", 0.7, 0.8, m["std"], loc=(2.0, 2.0, 0.4), sides=6, bevel=0)
    for i in range(3):
        bx(a, f"fence {i}", (2.6, 0.12, 0.8), m["oak"], loc=(-7.5, -6.5 + i * 2.8, 0.4), rot=(0, 0, 90), bevel=0)


def far_chapel_hill(a, rng, w):
    m = HM(w)
    rk(a, "hill", (14.0, 13.0, 3.6), m["moss"], (0, 0, 0.0), 1670, jag=0.05)
    bx(a, "nave", (3.2, 5.6, 6.2), m["st"], loc=(0, 0.2, 4.1), bevel=0)
    bx(a, "ruined wall", (0.5, 5.6, 4.0), m["std"], loc=(1.6, 0.2, 3.0), bevel=0)
    C.slab(a, "gable", [(-1.6, 0), (1.6, 0), (0, 2.4)], 0.5, m["st"], loc=(0, 3.0, 7.2), axis="Y")
    bx(a, "bell pier", (0.5, 0.5, 2.4), m["st"], loc=(-1.1, -2.6, 6.4), bevel=0)
    bx(a, "bell pier b", (0.5, 0.5, 2.4), m["st"], loc=(-0.1, -2.6, 6.4), bevel=0)
    C.slab(a, "bell cap", [(-0.8, 0), (0.8, 0), (0.0, 0.9)], 0.5, m["st"], loc=(-0.6, -2.6, 7.6), axis="Y")
    C.cylinder(a, "trunk", 0.22, 5.0, m["oakd"], loc=(-3.8, -1.5, 3.0), sides=5, bevel=0)
    rk(a, "crown", (3.0, 3.0, 2.4), m["leaf"], (-3.8, -1.5, 5.8), 1671, jag=0.1, flat=False)


PIECES = [
    make_piece("cottage-table", "Humans cottage table with benches", "Plank table, two benches, bowl, loaf and candle (cottage/inn dining prop).", "hum", cottage_table,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("table", "loot-spawn", 0, 0, 0.9, 0), ("candle", "light", 0.5, 0, 1.0, 0)),
               col=[("table", (1.7, 0.95, 0.85), (0, 0, 0.42)), ("bench N", (1.5, 0.35, 0.5), (0, 0.72, 0.25)), ("bench S", (1.5, 0.35, 0.5), (0, -0.72, 0.25))], max_tris=1200),
    make_piece("cottage-shelf", "Humans wall shelf", "Four-shelf wall unit with jars, books, a crock and a sack (cottage/study dressing; back at +Y).", "hum", cottage_shelf,
               snaps=S(("wall", "wall", 0, 0.2, 0, 0), ("shelf", "loot-spawn", 0, -0.02, 1.2, 0)), col=[("shelf", (1.45, 0.45, 2.05), (0, 0, 1.02))], max_tris=1200),
    make_piece("tavern-table", "Humans tavern table with stools", "Round pedestal table, three stools, tankards and a lantern (inn dining prop).", "hum", tavern_table,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("table", "loot-spawn", 0, 0, 0.95, 0), ("lantern", "light", 0, 0, 1.1, 0)),
               col=[("table", (1.7, 1.7, 0.9), (0, 0, 0.45))], max_tris=1200),
    make_piece("hermit-cauldron", "Humans hermit cauldron and herb rack", "Fire ring with tripod and cauldron plus a herb drying rack (hermit hut, HUM-07; variant C poison bait).", "hum", hermit_cauldron,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("fire", "light", 0, 0, 0.2, 0), ("brew", "prop-slot", 0, 0, 1.1, 0), ("herbs", "loot-spawn", 0, 1.3, 1.6, 0)),
               col=[("ring", (1.6, 1.6, 0.4), (0, 0, 0.2)), ("cauldron", (0.9, 0.9, 1.1), (0, 0, 0.55)), ("rack post L", (0.1, 0.1, 1.9), (-1.0, 1.3, 0.95)), ("rack post R", (0.1, 0.1, 1.9), (1.0, 1.3, 0.95))],
               passable=[("rack lane", (1.8, 0.4, 1.7), (0, 1.3, 0.85))], nocol=["drying herbs", "fire glow"], max_tris=1500),
    make_piece("prisoner-cage", "Humans prisoner cage", "Iron-barred cage with straw, bucket and a brass lock (bandit camp variant B, needs KeyRequired).", "hum", prisoner_cage,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("door", "entrance", 0, -1.0, 0, 0), ("prisoner", "prop-slot", -0.2, 0.2, 0.25, 0)),
               col=[("cage", (2.0, 2.0, 2.2), (0, 0, 1.1))], loot={"container": "cage", "tier": 2, "defaultTable": "bandit camp"}, max_tris=1500),
    make_piece("bandit-tent", "Humans bandit tent", "Ridge tent in thatch-brown and red cloth with bedroll, crate and lamp (bandit camp, HUM-10).", "hum", bandit_tent,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("entrance", "entrance", 0, -2.0, 0, 0), ("crate", "loot-spawn", 0.9, 1.3, 0.6, 0), ("lamp", "light", 0.9, 1.3, 0.8, 0)),
               col=[("side L", (0.2, 4.0, 1.4), (-1.5, 0, 0.7)), ("side R", (0.2, 4.0, 1.4), (1.5, 0, 0.7)), ("back", (3.4, 0.2, 1.4), (0, 2.0, 0.7)), ("crate", (0.65, 0.55, 0.55), (0.9, 1.3, 0.28))],
               passable=[("tent lane", (2.6, 2.8, 1.6), (0, -0.5, 0.9))], nocol=["cloth roof above 1.4 m", "ridge pole", "bedroll"], max_tris=1200),
    make_piece("haystack", "Humans haystack", "Hay mound with loose hay and a pitchfork: cover for a hidden cellar trapdoor (HUM-08 variant B).", "hum", haystack,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("trapdoor", "interior-link", 0, 0, 0, 0)), col=[("stack", (2.6, 2.4, 1.8), (0, 0, 0.9))],
               nocol=["loose hay (under 0.3 m)", "pitchfork"], max_tris=1500),
    make_piece("sarcophagus", "Humans sarcophagus", "Stone coffin on a plinth with a carved cross lid, grave candle and rubble (barrow crypt, HUM-03).", "hum", sarcophagus,
               snaps=S(("floor", "floor", 0, 0, 0, 0), ("lid", "loot-spawn", 0, 0, 1.05, 0), ("candle", "light", 0.8, -1.0, 0.3, 0)), col=[("plinth", (1.3, 2.5, 0.25), (0, 0, 0.125)), ("coffin", (1.1, 2.3, 1.0), (0.03, 0.03, 0.75))],
               nocol=["rubble", "grave candle"], max_tris=1200),
    make_piece("captain-desk", "Humans captain's desk", "Desk with chart, quill, spyglass and lamp, chair and sea chest (wreck captain's cabin, HUM-05).", "hum", captain_desk,
               snaps=S(("wall", "wall", 0, 0.7, 0, 0), ("desk", "loot-spawn", 0, 0.2, 0.95, 0), ("chest", "loot-spawn", 1.4, 0.9, 0.5, 0), ("lamp", "light", 0.9, 0, 1.15, 0)),
               col=[("desk", (1.9, 0.95, 0.9), (0, 0.2, 0.45)), ("chest", (0.95, 0.55, 0.5), (1.4, 0.9, 0.25)), ("chair", (0.55, 0.55, 0.55), (0, -0.9, 0.28))], max_tris=1500),
    make_piece("weapon-rack", "Humans weapon rack", "Timber rack with five spears, a round shield and two swords (guard room and bandit camp).", "hum", weapon_rack,
               snaps=S(("wall", "wall", 0, 0.2, 0, 0), ("rack", "loot-spawn", 0, 0, 1.3, 0)), col=[("rack", (2.2, 0.7, 2.0), (0, 0, 1.0))], max_tris=1500),
    make_piece("far-village", "Humans far village silhouette", "Far-LOD horizon silhouette of a village: eight houses, a chapel with spire, well and fence, no collision (use beyond 400 studs).", "hum", far_village,
               solid=False, max_tris=900, snaps=S(("floor", "floor", 0, 0, 0, 0)), col=[("footprint", (17.0, 17.0, 0.4), (0, 0, 0.2))], nocol=["whole model (far-LOD)"]),
    make_piece("far-chapel-hill", "Humans far chapel hill silhouette", "Far-LOD horizon silhouette of a ruined chapel with bell gable on a grassy hill with one oak, no collision (use beyond 400 studs).", "hum", far_chapel_hill,
               solid=False, max_tris=700, snaps=S(("floor", "floor", 0, 0, 0, 0)), col=[("footprint", (13.0, 12.0, 0.4), (0, 0, 0.2))], nocol=["whole model (far-LOD)"]),
]
