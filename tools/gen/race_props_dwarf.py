"""Dwarf race props (env-dwarf-prop-*): chest, barrel, cupboard (two doors), forged shelf, ore crate. Blender-embedded Python only. Run through tools/gen/race_props.py.

Style reference (private, nothing copied): the owner's dwarf design sheet, rows "Dekoration & Innenausstattung" (forged shelf with jars, wooden cupboard / shelves) and
"Handwerk & Lager" (wooden crate, open ore crate with grey ore). The dwarf touches: stone plinths and caps, warm brown timber, dark iron straps and gold rivets, locks,
handles and ingots. Palette: the side colours of tools/gen/toy_dwarf_landscape.py (branch claude/dwarf-landscape-kit, read only), converted to sRGB tuples below.
Primitives and Part come read-only from toy_orc_landscape_geo.py (the dwarf kit has its own builder in toy_common.py, which is not used here, so the props share the
mesh/material helpers of the other race props); the container geometry is race_props_geo.py. The hinge points are Leaf fields that the builders read.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_orc_landscape import boards  # noqa: E402
from toy_orc_landscape_geo import Part, Rx, Rz, T, V, hx, mul  # noqa: E402

import race_props_geo as G  # noqa: E402
from race_props_core import Box, Built, Item, Leaf  # noqa: E402

RACE = "dwarf"
PREFIX = "env-dwarf-prop-"
# upload record per item (read by race_props.py, so a rebuild keeps it; docs/RACE-PROPS.md): asset id, upload and test date, what was tested
UPLOADS = {name: {"assetId": asset, "date": "2026-12-29", "moderation": "Approved by Roblox 2026-12-29"} for name, asset in {
    "chest": "102474064947313",
    "bed": "107977079516879",
    "bunk-bed": "120091039794322",
    "table": "77613410190508",
    "chair": "74625659746409",
    "storage-rack": "100480086249156",
    "oven": "82837906250658",
}.items()}
UPLOADS["oven"]["note"] = "; the glow mesh needs Neon, an orange colour and a PointLight"
REALM = "dwarf"
MATERIAL_NOTE = ("material name 'Toy orc | flat colour': the shared white flat-colour toy material of the race kits (an exporter name only; no dwarf material exists, "
                 "the colour is the vertex attribute Col)")

# sRGB, converted from the side colours of the dwarf landscape kit (STONES, SHELL, DARK, GOLD, IRON, WOOD, NAVY, CRYSTAL); WOODD / WOODL use its bottom / top colours
STONE = [hx(c) for c in ("#9C99AB", "#918EA1", "#A8A5B5", "#A19BA8", "#888599")]
STONED = [hx(c) for c in ("#5C5969", "#4A4858")]
GOLD, GOLDD, GOLDL = hx("#DE9C2C"), hx("#A36C1D"), hx("#F6C251")
IRON, IROND, IRONL = hx("#403F4A"), hx("#292831"), hx("#5D5C69")
WOOD = [hx(c) for c in ("#925A2C", "#83501F", "#9E6533")]
WOODD = [hx(c) for c in ("#61391A", "#573316", "#6A4120")]
WOODL = [hx(c) for c in ("#AE7039", "#9F6432", "#B97A42")]
NAVY = hx("#2D4A86")
CRYSTAL = [hx(c) for c in ("#2F86E6", "#4BA3F5", "#2470D2")]
ORE = [hx(c) for c in ("#8D8B9D", "#838195", "#9997A7")]
POT = [hx(c) for c in ("#837F92", "#6F6C80")]
PAGE = hx("#E6D9B8")
SACK = [hx(c) for c in ("#B59A6A", "#A88C5C", "#BDA374")]
BLUE = [hx(c) for c in ("#2D4A86", "#34549A", "#27427A")]       # blanket / cushion cloth: blue or navy, never red
BLUEL = hx("#4C6DB5")
EMBER = [hx(c) for c in ("#FF8A1F", "#FFB02E", "#FF6A14")]
COAL = [hx(c) for c in ("#2A2220", "#1E1816")]


def leaf_of(item, name):
    return next(lf for lf in item.leaves if lf.name == name)


def nuggets(p, spots, z, pal=None, k=0.62):
    for i, (x, y) in enumerate(spots):
        p.rock((x, y, z), (k, k * 0.9, k * 0.7), pal or [GOLD, GOLDD], m=Rz(37 * i), cut=0.25)


# ---------------------------------------------------------------------------------------------------------------- chest
CH_W, CH_D, CH_H = 3.4, 2.3, 1.5
CH_HW, CH_RISE = 0.3, 0.45
CH_SIZE = (3.98, 2.82, 2.47)


def build_chest(item):
    hinge = leaf_of(item, "LeafLid").hinge
    b, l = Part("body", 51), Part("Leaf Lid", 52)
    W, D, H = CH_W, CH_D, CH_H
    b.cb((0, 0, 0.2), (W - 0.1, D - 0.1, 0.4), WOODD, b=0.05)
    t = 0.34
    b.cb((0, -D / 2 + t / 2, H / 2), (W, t, H), WOODD, b=0.05)
    b.cb((0, D / 2 - t / 2, H / 2), (W, t, H), WOODD, b=0.05)
    for sg in (-1, 1):
        b.cb((sg * (W / 2 - t / 2), 0, H / 2), (t, D, H), WOODD, b=0.05)
    for y, o in ((-D / 2 - 0.01, -1), (D / 2 + 0.01, 1)):
        boards(b, (-W / 2 + 0.5, y, 0.35), (W / 2 - 0.5, y, 0.35), (W / 2 - 0.5, y, H - 0.1), (-W / 2 + 0.5, y, H - 0.1), 4, (0, o, 0), WOOD, lip=0.11)
    for sg in (-1, 1):
        x = sg * (W / 2 + 0.01)
        boards(b, (x, -D / 2 + 0.5, 0.35), (x, D / 2 - 0.5, 0.35), (x, D / 2 - 0.5, H - 0.1), (x, -D / 2 + 0.5, H - 0.1), 3, (sg, 0, 0), WOOD, lip=0.11)
        b.cb((x + sg * 0.1, 0, 0.8), (0.2, 0.5, 0.5), [IRON], b=0.05)                                                               # side handle: bracket and gold ring
        b.cb((x + sg * 0.22, 0, 0.8), (0.12, 0.9, 0.16), [GOLD], b=0.04)
    for sx in (-1, 1):
        for sy in (-1, 1):
            b.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), H / 2), (0.5, 0.5, H), [IRONL], b=0.08)                                   # iron corner posts
            b.cb((sx * (W / 2 - 0.2), sy * (D / 2 - 0.2), 0.16), (0.7, 0.7, 0.32), STONE, b=0.07)                                    # stone feet
    for x in (-1.05, 1.05):
        b.cb((x, -D / 2 - 0.1, H / 2), (0.4, 0.15, H + 0.02), [IRONL], b=0.05)
        for z in (0.35, H - 0.3):
            b.cb((x, -D / 2 - 0.2, z), (0.18, 0.1, 0.18), [GOLD], b=0.04)
        b.cb((x, D / 2 + 0.1, H - 0.4), (0.5, 0.15, 0.8), [IROND], b=0.05)
    b.cb((0, -D / 2 - 0.1, H - 0.5), (0.9, 0.16, 0.9), [GOLD], b=0.06)                                                              # gold lock plate
    b.cb((0, -D / 2 - 0.2, H - 0.55), (0.22, 0.08, 0.34), [IROND], b=0.03)
    nuggets(b, ((-0.9, -0.4), (-0.2, 0.1), (0.5, -0.45), (0.95, 0.3), (-0.5, 0.55), (0.1, -0.75), (0.65, 0.65)), 0.4)
    b.rock((-1.0, 0.3, 0.4), (0.9, 0.8, 0.8), CRYSTAL, m=Rz(20), cut=0.2)
    b.cb((1.2, -0.2, 0.5), (0.5, 0.3, 0.2), [GOLDL], m=Rz(25), b=0.05)                                                              # an ingot
    with l.at(T(0, 0, H)):
        prof = G.arched_lid(l, W, D, CH_HW, CH_RISE, 7, [WOOD[0], WOOD[1], WOODL[0], WOOD[2]], WOODD[0], y_back=D / 2)
        for x in (-1.05, 1.05):
            for mid, ln, ang in G.along_profile(prof, x, 0.4, 0.09, first=1):
                l.cb(mid, (0.4, ln * 1.04, 0.14), [IRONL], m=Rx(ang), b=0.05)
            for y, z in prof[3:-2:2]:
                l.cb((x, y, z + 0.17), (0.17, 0.17, 0.1), [GOLD], b=0.04)
        l.cb((0, -D / 2 - 0.16, -0.12), (0.6, 0.13, 0.9), [IRON], b=0.05)
        l.cb((0, -D / 2 - 0.22, -0.05), (0.34, 0.1, 0.34), [GOLD], m=Rx(0) @ Rz(45), b=0.04)                                         # gold boss on the clasp
        for x in (-1.05, 1.05):
            l.cb((x, D / 2 + 0.1, CH_HW * 0.5), (0.5, 0.15, CH_HW + 0.1), [IROND], b=0.05)
    return Built([b], {"LeafLid": l})


# ---------------------------------------------------------------------------------------------------------------- barrel
BA_R, BA_H, BA_LID_R, BA_LID_T = 1.5, 3.2, 1.25, 0.22


def build_barrel(item):
    b, l = Part("body", 61), Part("Leaf Lid", 62)
    G.stave_barrel(b, BA_R, BA_H, WOOD, (0.12, 0.30, 0.70, 0.88), (IRON, IRONL, IRONL, IRON), open_top=True, rim=0.2, depth=0.7, inner=WOODD[0], floor=mul(WOODD[1], 0.8))
    for i in range(8):                                                                                                               # ore and gold below the rim
        a = math.tau * i / 7
        q = 0.62 if i < 7 else 0.0
        b.rock((math.cos(a) * q * 0.95, math.sin(a) * q * 0.95, BA_H - 0.92 + 0.15 * (i % 2)), (0.75, 0.75, 0.62), ORE if i % 3 else [GOLD, GOLDD], m=Rz(40 * i), cut=0.2)
    b.rock((0.0, 0.0, BA_H - 0.9), (0.6, 0.6, 0.6), CRYSTAL, m=Rz(15), cut=0.2)
    with l.at(T(0, 0, BA_H)):
        G.lid_disc(l, BA_LID_R, BA_LID_T, 4, [WOODL[0], WOODL[1], WOODL[2], WOOD[2]], WOODD[0], batten=(WOODD[1], 0.7))
        loop = [(math.cos(math.tau * i / 16) * BA_LID_R, math.sin(math.tau * i / 16) * BA_LID_R) for i in range(16)]
        l.band(T(0, 0, BA_LID_T * 0.5), loop, 1, th=0.07, h=BA_LID_T * 0.95, col=IRON)
        for x in (-0.55, 0.55):
            l.cb((x, 0, BA_LID_T + 0.1), (0.22, 0.26, 0.24), [IROND], b=0.05)
        l.cb((0, 0, BA_LID_T + 0.3), (1.3, 0.2, 0.16), [GOLD], b=0.05)                                                              # gold grip
        l.cb((0, -BA_LID_R - 0.04, BA_LID_T / 2), (0.56, 0.14, 0.5), [IROND], b=0.05)
    return Built([b], {"LeafLid": l})


# ---------------------------------------------------------------------------------------------------------------- cupboard
CB_W, CB_D, CB_H = 3.8, 1.9, 5.0
DOOR_T, DOOR_OVER, DOOR_Y = 0.3, 0.12, -CB_D / 2 - 0.15
DOOR_Z0, DOOR_Z1 = 0.6, CB_H - 0.1


def build_cupboard(item):
    c = Part("cupboard", 71)
    W, D, H = CB_W, CB_D, CB_H
    c.cb((0, 0, 0.25), (W + 0.2, D + 0.2, 0.5), STONE, b=0.08)                                                                       # stone plinth
    c.cb((0, D / 2 - 0.12, H / 2), (W - 0.2, 0.24, H - 0.4), WOODD, b=0.04)                                                          # back
    for sg in (-1, 1):
        c.cb((sg * (W / 2 - 0.2), 0, H / 2), (0.4, D, H - 0.3), WOOD, b=0.06, grain=True)                                           # sides
    c.cb((0, 0, 0.62), (W - 0.8, D - 0.2, 0.25), WOODL, b=0.05)                                                                       # floor board
    c.cb((0, 0, H - 0.35), (W - 0.2, D, 0.3), WOODL, b=0.06)                                                                          # top board
    c.cb((0, 0, H - 0.1), (W + 0.3, D + 0.3, 0.3), STONE, b=0.08)                                                                    # stone cap
    shelf = (1.95, 3.35)
    for z in shelf:
        c.cb((0, 0.05, z), (W - 0.8, D - 0.3, 0.25), WOODL, b=0.05, grain=True)
    # bottom: ore chunks and a gold ingot stack; middle: jars and gold-lidded pots; top: books and a gold ingot row
    c.rock((-1.0, 0.0, 0.75), (0.9, 0.8, 0.7), ORE, m=Rz(10), cut=0.3)
    c.rock((-0.2, -0.1, 0.75), (0.7, 0.7, 0.6), CRYSTAL, m=Rz(40), cut=0.25)
    for i in range(3):
        c.cb((0.9, 0.0, 0.88 + 0.26 * i), (1.0 - 0.08 * i, 0.5, 0.24), [GOLD, GOLDL], m=Rz(6 * i), b=0.05)
    for (x, y), r, h, lid in (((-1.2, 0.0), 0.42, 0.9, GOLD), ((-0.4, 0.1), 0.35, 0.7, None), ((0.4, -0.05), 0.45, 0.95, NAVY), ((1.2, 0.05), 0.38, 0.8, GOLDD)):
        G.jar(c, (x, y, shelf[0] + 0.125), r, h, POT, lid=lid, band=GOLD if lid else None, yaw=20 * x)
    x = -1.3
    for i, (w, h, col) in enumerate(((0.28, 1.0, NAVY), (0.3, 1.25, WOODL[1]), (0.24, 0.95, IRONL), (0.3, 1.15, NAVY), (0.26, 1.0, GOLDD), (0.3, 1.2, WOODD[1]))):
        c.cb((x + w / 2, 0.1, shelf[1] + 0.125 + h / 2), (w, 0.9, h), [col], b=0.04)
        x += w + 0.04
    for i in range(3):
        c.cb((0.7 + 0.0, 0.0, shelf[1] + 0.125 + 0.15 + 0.3 * i), (1.0, 0.55, 0.28), [GOLD, GOLDL], m=Rz(4 * i), b=0.05)
    c.cb((0.0, -D / 2 + 0.05, 0.55), (W - 0.3, 0.1, 0.9), WOODD, b=0.03)                                                              # dark front rail under the doors
    return Built([c], {})


def _door(p, sg):
    """One door of the cupboard in the model frame: planks, iron straps with gold rivets, a gold handle at the free edge. sg = -1: the door left of the middle."""
    x_out = sg * (CB_W / 2 + DOOR_OVER)
    x_in = sg * 0.03
    w = abs(x_out - x_in)
    cx = (x_out + x_in) / 2
    h = DOOR_Z1 - DOOR_Z0
    zc = (DOOR_Z0 + DOOR_Z1) / 2
    for i in range(3):
        px = x_in + (x_out - x_in) * (i + 0.5) / 3
        p.cb((px, DOOR_Y, zc), (w / 3 - 0.03, DOOR_T, h), WOOD, b=0.05, grain=True)
    for z in (DOOR_Z0 + 0.7, DOOR_Z1 - 0.7):
        p.cb((cx, DOOR_Y - DOOR_T / 2 - 0.05, z), (w * 0.96, 0.12, 0.42), [IRON], b=0.04)
        for k in (0.2, 0.5, 0.8):
            p.cb((x_out + (x_in - x_out) * k, DOOR_Y - DOOR_T / 2 - 0.13, z), (0.16, 0.08, 0.16), [GOLD], b=0.03)
    p.cb((cx, DOOR_Y - DOOR_T / 2 - 0.03, zc), (w * 0.62, 0.08, 0.7), [IRONL], b=0.04)                                                # a rune plate in the middle
    p.cb((cx, DOOR_Y - DOOR_T / 2 - 0.1, zc), (0.28, 0.08, 0.28), [GOLD], m=Rz(0) @ Rz(45), b=0.04)
    p.cb((x_in - sg * 0.16, DOOR_Y - DOOR_T / 2 - 0.13, zc), (0.14, 0.14, 0.9), [GOLD], b=0.05)                                         # handle bar
    p.cb((x_in - sg * 0.16, DOOR_Y - DOOR_T / 2 - 0.07, zc), (0.2, 0.1, 1.1), [IROND], b=0.04)
    for z in (DOOR_Z0, DOOR_Z1):                                                                                                       # top and bottom rail
        p.cb((cx, DOOR_Y, z), (w, DOOR_T, 0.14), WOODD, b=0.04)


def build_cupboard_doors(item):
    built = build_cupboard(item)
    dl, dr = Part("Leaf Door Left", 72), Part("Leaf Door Right", 73)
    _door(dl, -1)
    _door(dr, 1)
    return Built(built.parts, {"LeafDoorLeft": dl, "LeafDoorRight": dr})


# ---------------------------------------------------------------------------------------------------------------- forged shelf
SH_W, SH_D, SH_H = 4.4, 1.9, 4.8


def build_forged_shelf(item):
    p = Part("shelf", 81)
    W, D, H = SH_W, SH_D, SH_H
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), H / 2), (0.5, 0.5, H), [IRON, IRONL], b=0.08)                             # forged iron posts
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), 0.2), (0.8, 0.8, 0.4), STONE, b=0.07)                                    # stone feet
            for z in (1.0, 2.5, 4.0):
                p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25 - 0.0), z), (0.62, 0.62, 0.16), [IRONL], b=0.04)                       # iron collars
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.04), H - 0.5), (0.14, 0.14, 0.14), [GOLD], b=0.03)
    p.cb((0, 0, H - 0.2), (W, D, 0.4), [IRONL], b=0.08)                                                                                 # iron top plate with a gold rail
    p.cb((0, -D / 2 - 0.02, H - 0.2), (W - 0.3, 0.1, 0.16), [GOLD], b=0.03)
    tops = (0.55, 2.05, 3.5)
    for z in tops:
        p.cb((0, 0, z - 0.14), (W - 0.9, D - 0.3, 0.28), WOOD, b=0.06, grain=True)
        p.cb((0, -D / 2 + 0.2, z - 0.14), (W - 0.7, 0.14, 0.3), [IRON], b=0.04)                                                       # iron edge band at the front
    p.beam((-W / 2 + 0.5, D / 2 - 0.25, 0.5), (W / 2 - 0.5, D / 2 - 0.25, H - 0.6), 0.3, 0.12, IRONL, up=V((0, -1, 0)))             # diagonal back brace
    p.beam((W / 2 - 0.5, D / 2 - 0.25, 0.5), (-W / 2 + 0.5, D / 2 - 0.25, H - 0.6), 0.3, 0.12, IROND, up=V((0, -1, 0)))
    # bottom: gold ingot stack, ore rocks, small crate
    for i in range(3):
        p.cb((-1.35, 0.0, tops[0] + 0.14 + 0.25 * i), (1.0, 0.5, 0.24), [GOLD, GOLDL], m=Rz(5 * i), b=0.05)
    p.rock((-0.1, -0.1, tops[0]), (0.9, 0.8, 0.7), ORE, m=Rz(15), cut=0.3)
    p.rock((0.65, 0.2, tops[0]), (0.6, 0.6, 0.5), CRYSTAL, m=Rz(40), cut=0.25)
    p.cb((1.4, 0.0, tops[0] + 0.4), (0.9, 0.9, 0.8), WOODL, m=Rz(8), b=0.06)
    # middle: pots with gold lids
    for (x, y), r, h, lid in (((-1.5, 0.0), 0.45, 0.9, GOLD), ((-0.6, 0.1), 0.38, 0.72, None), ((0.35, -0.05), 0.5, 1.0, NAVY), ((1.3, 0.05), 0.42, 0.85, GOLDD)):
        G.jar(p, (x, y, tops[1]), r, h, POT, lid=lid, band=GOLD if lid else None, yaw=33 * x)
    # top: hammer, tongs, a gold-lidded pot
    p.beam((-1.6, -0.2, tops[2] + 0.12), (-0.2, -0.2, tops[2] + 0.12), 0.18, 0.18, WOODL, up=V((0, 0, 1)))
    p.cb((-1.7, -0.2, tops[2] + 0.28), (0.7, 0.46, 0.46), [IRON], b=0.06)
    p.beam((0.2, 0.1, tops[2] + 0.1), (1.5, -0.2, tops[2] + 0.1), 0.12, 0.1, IRONL, up=V((0, 0, 1)))
    p.beam((0.2, -0.1, tops[2] + 0.1), (1.5, -0.4, tops[2] + 0.1), 0.12, 0.1, IRON, up=V((0, 0, 1)))
    G.jar(p, (-0.5, 0.3, tops[2]), 0.4, 0.8, POT, lid=GOLD, band=GOLDD)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- ore crate
OC_W, OC_D, OC_H = 3.0, 2.4, 1.6


def build_ore_crate(item):
    p = Part("crate", 91)
    W, D, H = OC_W, OC_D, OC_H
    p.cb((0, 0, 0.2), (W - 0.1, D - 0.1, 0.4), WOODD, b=0.05)
    t = 0.3
    p.cb((0, -D / 2 + t / 2, H / 2), (W, t, H), WOODD, b=0.05)
    p.cb((0, D / 2 - t / 2, H / 2), (W, t, H), WOODD, b=0.05)
    for sg in (-1, 1):
        p.cb((sg * (W / 2 - t / 2), 0, H / 2), (t, D, H), WOODD, b=0.05)
    for y, o in ((-D / 2 - 0.01, -1), (D / 2 + 0.01, 1)):
        boards(p, (-W / 2 + 0.45, y, 0.3), (W / 2 - 0.45, y, 0.3), (W / 2 - 0.45, y, H - 0.1), (-W / 2 + 0.45, y, H - 0.1), 4, (0, o, 0), WOOD, lip=0.11)
    for sg in (-1, 1):
        x = sg * (W / 2 + 0.01)
        boards(p, (x, -D / 2 + 0.45, 0.3), (x, D / 2 - 0.45, 0.3), (x, D / 2 - 0.45, H - 0.1), (x, -D / 2 + 0.45, H - 0.1), 4, (sg, 0, 0), WOOD, lip=0.11)
        p.beam((x + sg * 0.03, -D / 2 + 0.5, 0.35), (x + sg * 0.03, D / 2 - 0.5, H - 0.25), 0.28, 0.12, WOODL, up=V((sg, 0, 0)))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (W / 2 - 0.22), sy * (D / 2 - 0.22), H / 2), (0.44, 0.44, H), WOODL, b=0.07, grain=True)
            p.cb((sx * (W / 2 - 0.18), sy * (D / 2 - 0.18), H - 0.2), (0.6, 0.6, 0.4), [IRON], b=0.06)                              # iron corner caps
            p.cb((sx * (W / 2 - 0.18), sy * (D / 2 - 0.18), 0.16), (0.6, 0.6, 0.32), STONE, b=0.06)
    for x in (-0.8, 0.8):
        p.cb((x, -D / 2 - 0.1, H / 2), (0.34, 0.12, H + 0.02), [IRON], b=0.04)
        p.cb((x, -D / 2 - 0.18, H - 0.3), (0.14, 0.08, 0.14), [GOLD], b=0.03)
    # heap of ore: grey chunks with a few gold and blue ones, reaching above the rim
    spots = ((-0.8, -0.5, 0.95, 0.85), (0.0, -0.6, 1.0, 0.95), (0.8, -0.45, 0.9, 0.8), (-0.85, 0.35, 1.0, 0.9), (0.0, 0.2, 1.1, 1.0), (0.85, 0.35, 0.95, 0.85),
             (-0.3, 0.7, 0.8, 0.7), (0.5, 0.75, 0.8, 0.7), (-0.4, -0.1, 0.8, 1.3), (0.4, -0.05, 0.7, 1.2))
    for i, (x, y, s, z) in enumerate(spots):
        pal = ORE if i % 4 else ([GOLD, GOLDD] if i % 8 == 0 else CRYSTAL)
        p.rock((x, y, 0.45 + (0.35 if z > 1.0 else 0.0)), (s * 0.95, s * 0.9, 0.55 + 0.3 * z), pal, m=Rz(47 * i), cut=0.28)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- bed
BED_W, BED_D, BED_H = 6.4, 3.4, 2.9


def _bed_level(p, z, w, d, blanket, x0=0.0):
    """One sleeping level: side rails, slat deck, linen mattress, a blue blanket over the foot part with a gold-edged turn-down, a linen pillow at the head (x < 0)."""
    p.cb((x0, -d / 2 + 0.14, z), (w - 0.14, 0.24, 0.5), WOOD, b=0.05, grain=True)                                                         # rails (front -Y and back +Y)
    p.cb((x0, d / 2 - 0.14, z), (w - 0.14, 0.24, 0.5), WOOD, b=0.05, grain=True)
    p.cb((x0, 0, z - 0.1), (w - 0.4, d - 0.4, 0.2), WOODD, b=0.04)                                                                  # deck
    p.cb((x0, 0, z + 0.42), (w - 0.5, d - 0.5, 0.5), [PAGE], b=0.15, var=0.03)                                                      # mattress
    p.cb((x0 + 0.55, 0, z + 0.78), (w - 1.8, d - 0.42, 0.24), blanket, b=0.1, var=0.03)                                             # blanket
    p.cb((x0 + 0.55 - (w - 1.8) / 2 + 0.55, 0, z + 0.93), (0.8, d - 0.36, 0.12), [BLUEL], b=0.05)                                    # turned-down band
    p.cb((x0 + 0.55 + (w - 1.8) / 2 - 0.12, 0, z + 0.9), (0.16, d - 0.3, 0.14), [GOLD], b=0.04)                                      # gold trim at the foot end
    p.cb((x0 - w / 2 + 0.95, 0, z + 0.88), (1.1, d * 0.6, 0.34), [PAGE], b=0.14, var=0.04)                                           # pillow


def build_bed(item):
    p = Part("bed", 101)
    W, D, H = BED_W, BED_D, BED_H
    z = 0.95
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (W / 2 - 0.24), sy * (D / 2 - 0.24), (z + 0.12) / 2), (0.40, 0.40, z + 0.12), WOODD, b=0.06, grain=True)                         # legs
            p.cb((sx * (W / 2 - 0.24), sy * (D / 2 - 0.24), 0.14), (0.62, 0.62, 0.28), STONE, b=0.06)                                  # stone feet
    _bed_level(p, z, W, D, BLUE)
    p.cb((-W / 2 + 0.2, 0, 1.45), (0.4, D, 2.9), WOOD, b=0.06, grain=True)                                                          # tall headboard
    p.cb((-W / 2 + 0.2, 0, H - 0.1), (0.5, D + 0.12, 0.26), WOODD, b=0.05)
    for y in (-D / 2 + 0.3, D / 2 - 0.3):
        p.cb((-W / 2 + 0.2, y, H - 0.1), (0.62, 0.34, 0.34), [GOLD], b=0.06)                                                         # gold finials
    p.cb((-W / 2 + 0.0, 0, 1.85), (0.1, 1.5, 0.5), [GOLD, GOLDD], b=0.04)                                                           # gold plate on the headboard
    p.cb((W / 2 - 0.2, 0, 1.25), (0.4, D, 1.4), WOOD, b=0.06, grain=True)                                                            # low footboard
    p.cb((W / 2 - 0.2, 0, 2.0), (0.5, D + 0.1, 0.22), WOODD, b=0.05)
    p.cb((0, -D / 2 - 0.01, z), (W - 1.0, 0.1, 0.16), [IRONL], b=0.03)                                                              # iron band along the front rail
    for x in (-1.6, 0.0, 1.6):
        p.cb((x, -D / 2 - 0.06, z), (0.16, 0.08, 0.14), [GOLD], b=0.03)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- bunk bed
BB_W, BB_D, BB_H = 6.4, 3.4, 6.2


def build_bunk_bed(item):
    p = Part("bunk bed", 111)
    W, D, H = BB_W, BB_D, BB_H
    z1, z2 = 1.0, 3.5
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), H / 2), (0.5, 0.5, H), WOODD, b=0.07, grain=True)                          # four tall posts
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), 0.15), (0.7, 0.7, 0.3), STONE, b=0.06)
            p.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), H - 0.1), (0.62, 0.62, 0.24), [GOLD], b=0.05)                              # gold caps
    _bed_level(p, z1, W - 0.4, D - 0.1, BLUE, 0.0)
    _bed_level(p, z2, W - 0.4, D - 0.1, [hx("#34549A"), hx("#2D4A86")], 0.0)
    p.cb((0, -D / 2 + 0.12, z2 + 1.35), (W - 0.6, 0.2, 0.2), WOOD, b=0.04)                                                          # guard rail on the upper level (front)
    p.cb((0, -D / 2 + 0.12, z2 + 0.95), (W - 0.6, 0.18, 0.18), WOOD, b=0.04)
    p.cb((0, D / 2 - 0.12, z2 + 1.35), (W - 0.6, 0.2, 0.2), WOOD, b=0.04)
    p.cb((-W / 2 + 0.25, 0, H - 0.9), (0.2, D - 0.6, 1.4), WOOD, b=0.05, grain=True)                                                 # headboard panel of the upper level
    p.cb((-W / 2 + 0.25, 0, 2.0), (0.2, D - 0.6, 1.0), WOOD, b=0.05, grain=True)                                                     # headboard panel of the lower level
    lx = W / 2 - 1.5
    for x in (lx - 0.45, lx + 0.45):
        p.cb((x, -D / 2 - 0.0, (z2 + 0.4) / 2), (0.2, 0.2, z2 + 0.4), WOODL, b=0.04)
    for z in (0.9, 1.6, 2.3, 3.0):
        p.cb((lx, -D / 2 - 0.02, z), (1.0, 0.14, 0.16), WOODL, b=0.04)
        for x in (lx - 0.45, lx + 0.45):
            p.cb((x, -D / 2 - 0.12, z), (0.12, 0.08, 0.12), [GOLD], b=0.02)
    p.cb((0, -D / 2 - 0.02, z1 + 0.05), (W - 1.4, 0.1, 0.16), [IRONL], b=0.03)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- table
TB_W, TB_D, TB_H = 4.6, 2.7, 2.5


def build_table(item):
    p = Part("table", 121)
    W, D, H = TB_W, TB_D, TB_H
    th = 0.34
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (W / 2 - 0.45), sy * (D / 2 - 0.4)
            p.cb((x, y, 0.2), (0.7, 0.7, 0.4), STONE, b=0.07)                                                                       # stone feet
            p.cb((x, y, (H - th) / 2 + 0.1), (0.5, 0.5, H - th - 0.2), WOODD, b=0.07, grain=True)                                   # legs
            p.cb((x, y, H - th - 0.12), (0.62, 0.62, 0.24), [IRON], b=0.05)                                                         # iron leg caps
    for sy in (-1, 1):
        p.cb((0, sy * (D / 2 - 0.4), 0.85), (W - 1.0, 0.24, 0.3), WOOD, b=0.05)                                                     # stretchers
    p.cb((0, 0, 0.85), (0.26, D - 0.8, 0.28), WOOD, b=0.05)
    for i in range(3):                                                                                                               # three planks
        y = -D / 2 + D * (i + 0.5) / 3
        p.cb((0, y, H - th / 2), (W, D / 3 - 0.03, th), WOODL if i != 1 else WOOD, b=0.06, grain=True)
    p.cb((0, 0, H - th - 0.05), (W - 0.5, D - 0.5, 0.2), WOODD, b=0.04)                                           # dark apron under the top
    p.cb((0, -D / 2 - 0.04, H - th / 2), (W - 0.5, 0.1, 0.12), [GOLD], b=0.03)                                                      # gold edge line
    for sx in (-1, 1):
        p.cb((sx * (W / 2 - 0.08), 0, H - th / 2), (0.14, D - 0.2, 0.2), [IRONL], b=0.04)                                           # iron end bands
    # on the table: a blue runner, a gold goblet, a clay pot with a gold lid, a loaf and an ore chunk
    p.cb((0.2, 0, H + 0.02), (2.2, D - 0.5, 0.06), [BLUE[0]], b=0.02)
    G.jar(p, (-1.4, -0.45, H), 0.3, 0.55, [GOLD, GOLDD], lid=None, band=GOLDL)
    G.jar(p, (1.5, 0.4, H), 0.4, 0.7, POT, lid=GOLD, band=GOLD)
    p.cb((0.1, -0.35, H + 0.2), (0.9, 0.5, 0.34), [hx("#C58B4A")], b=0.14)
    p.rock((-0.5, 0.45, H), (0.55, 0.5, 0.4), ORE, m=Rz(20), cut=0.25)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- chair
CR_W, CR_D, CR_H = 1.9, 1.9, 3.4


def build_chair(item):
    p = Part("chair", 131)
    W, D, H = CR_W, CR_D, CR_H
    sz = 1.35
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (W / 2 - 0.19), sy * (D / 2 - 0.19)
            p.cb((x, y, sz / 2), (0.34, 0.34, sz), WOODD, b=0.06, grain=True)                                           # legs
            p.cb((x, y, 0.12), (0.5, 0.5, 0.24), STONE, b=0.05)
    for sy in (-1, 1):
        p.cb((0, sy * (D / 2 - 0.18), 0.6), (W - 0.3, 0.16, 0.18), WOOD, b=0.04)                                                    # stretchers
    p.cb((0, 0, sz), (W, D, 0.26), WOODL, b=0.06, grain=True)                                                                         # seat board
    p.cb((0, -0.05, sz + 0.22), (W - 0.3, D - 0.4, 0.22), BLUE, b=0.1, var=0.03)                                                    # blue cushion
    for sx in (-1, 1):
        p.cb((sx * (W / 2 - 0.19), D / 2 - 0.19, (sz + H) / 2), (0.34, 0.34, H - sz), WOODD, b=0.06, grain=True)                    # back posts
        p.cb((sx * (W / 2 - 0.19), D / 2 - 0.19, H + 0.04), (0.46, 0.46, 0.2), [GOLD], b=0.05)
    for z in (sz + 0.7, sz + 1.25, sz + 1.8):
        p.cb((0, D / 2 - 0.18, z), (W - 0.5, 0.16, 0.34), WOOD, b=0.04, grain=True)                                                 # back slats
    p.cb((0, D / 2 - 0.18, H - 0.05), (W, 0.22, 0.3), WOODD, b=0.05)                                                                  # top rail
    p.cb((0, D / 2 - 0.3, H - 0.05), (0.34, 0.06, 0.2), [GOLD], m=Rz(0), b=0.02)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- storage rack
SR_W, SR_D, SR_H = 4.8, 2.1, 5.3


def build_storage_rack(item):
    p = Part("storage rack", 141)
    W, D, H = SR_W, SR_D, SR_H
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (W / 2 - 0.25), sy * (D / 2 - 0.25)
            p.cb((x, y, H / 2), (0.5, 0.5, H), WOODD, b=0.07, grain=True)                                                           # timber posts
            p.cb((x, y, 0.16), (0.74, 0.74, 0.32), STONE, b=0.06)
            p.cb((x, y, H - 0.1), (0.62, 0.62, 0.22), [IRON], b=0.05)
    tops = (0.7, 2.35, 4.0)
    for z in tops:
        p.cb((0, 0, z - 0.14), (W - 0.4, D - 0.2, 0.28), WOODL, b=0.05, grain=True)                                                 # shelf boards
        p.cb((0, -D / 2 + 0.07, z - 0.14), (W - 0.2, 0.2, 0.34), WOOD, b=0.04)
        for x in (-1.4, 1.4):
            p.cb((x, -D / 2 - 0.04, z - 0.14), (0.16, 0.08, 0.16), [GOLD], b=0.03)
    for sx in (-1, 1):                                                                                                               # one diagonal brace on each end
        p.beam((sx * (W / 2 + 0.02), -D / 2 + 0.4, 0.9), (sx * (W / 2 + 0.02), D / 2 - 0.4, H - 0.6), 0.3, 0.1, WOOD, up=V((sx, 0, 0)))
    p.cb((0, D / 2 - 0.1, H / 2), (W - 0.6, 0.12, H - 0.6), WOODD, b=0.03)                                                           # back boards
    # bottom: barrels and sacks, middle: crates and ore, top: jars, a rolled blue cloth and ingots
    for x, r in ((-1.45, 0.62), (-0.3, 0.52)):
        p.cb((x, 0.0, tops[0] + 0.55), (r * 2, r * 1.9, 1.1), WOODD, b=0.18)
        p.cb((x, 0.0, tops[0] + 0.45), (r * 2.06, r * 1.96, 0.14), [IRON], b=0.03)
    for x, y in ((0.85, -0.1), (1.6, 0.15)):
        p.rock((x, y, tops[0]), (0.85, 0.75, 0.85), SACK, m=Rz(30 * x), cut=0.2, top=0.7)
    p.cb((-1.2, 0.0, tops[1] + 0.4), (1.2, 1.1, 0.8), WOODL, m=Rz(5), b=0.06)
    p.cb((-1.2, -0.56, tops[1] + 0.4), (1.0, 0.06, 0.12), [IRON], b=0.02)
    p.rock((0.0, 0.0, tops[1]), (0.8, 0.7, 0.7), ORE, m=Rz(15), cut=0.3)
    p.rock((0.8, 0.1, tops[1]), (0.55, 0.55, 0.5), CRYSTAL, m=Rz(40), cut=0.25)
    for i in range(2):
        p.cb((1.7, 0.0, tops[1] + 0.14 + 0.25 * i), (0.9, 0.5, 0.24), [GOLD, GOLDL], m=Rz(6 * i), b=0.05)
    for (x, y), r, h, lid in (((-1.6, 0.0), 0.4, 0.8, GOLD), ((-0.8, 0.05), 0.34, 0.65, None), ((0.0, 0.0), 0.42, 0.9, NAVY)):
        G.jar(p, (x, y, tops[2]), r, h, POT, lid=lid, band=GOLD if lid else None, yaw=25 * x)
    p.cb((1.1, 0.0, tops[2] + 0.28), (1.6, 0.6, 0.56), BLUE, m=Rz(0), b=0.2, var=0.03)                                               # a folded blue cloth roll
    p.cb((1.1, 0.0, tops[2] + 0.58), (1.2, 0.14, 0.1), [GOLD], b=0.03)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- oven / hearth
OV_W, OV_D, OV_H = 4.6, 3.3, 5.0


def build_oven(item):
    p = Part("oven", 151)
    g = Part("fire-glow", 152, glow=True, ao=False)
    W, D, H = OV_W, OV_D, OV_H
    p.cb((0, 0, 0.3), (W, D, 0.6), STONE, b=0.1)                                                                                       # plinth
    ow, oz0, oz1 = 2.0, 0.6, 2.7                                                                                                       # opening: width, bottom, top
    for sx in (-1, 1):                                                                                                                 # jambs, three courses of stone blocks
        for i, (z0, z1) in enumerate(((0.6, 1.5), (1.5, 2.3), (2.3, 3.2))):
            p.cb((sx * (ow / 2 + (W / 2 - ow / 2) / 2), 0.0, (z0 + z1) / 2), ((W - ow) / 2 - 0.04, D - 0.2, z1 - z0 - 0.05), STONE, b=0.09, var=0.07)
    for i, x in enumerate((-1.3, -0.45, 0.45, 1.3)):                                                                                   # lintel course
        p.cb((x, -0.0, 3.1 + 0.15), (0.84, D - 0.1, 0.62), STONE if i % 2 else [hx("#A8A5B5")], b=0.09, var=0.07)
    p.cb((0, -D / 2 + 0.08, oz1 + 0.15), (ow + 0.5, 0.16, 0.34), [IRONL], b=0.05)                                                     # iron lintel band at the mouth
    for sx in (-1, 1):
        p.cb((sx * (ow / 2 + 0.1), -D / 2 + 0.06, 1.6), (0.26, 0.16, 1.9), [IRON], b=0.04)
    p.cb((0, -D / 2 + 0.05, oz1 + 0.15), (0.34, 0.1, 0.34), [GOLD], m=Rz(45), b=0.04)
    for sx in (-1, 1):                                                                                                                 # dark side liners behind the jamb joints
        p.cb((sx * (ow / 2 + 0.08), 0.0, 1.775), (0.2, D - 0.4, 2.35), [IROND], b=0.02)
    p.cb((0, D / 2 - 0.17, oz0 + 1.25), (W - 0.3, 0.2, 2.5), STONE, b=0.04)                                                           # closed stone rear wall: no light slit
    p.cb((0, 0.45, oz0 + 1.05), (ow, 1.0, 2.1), [IROND], b=0.03)                                                                       # dark back of the firebox
    p.cb((0, 0.0, oz0 + 0.05), (ow, D - 0.4, 0.1), IROND, b=0.02)                                                                      # firebox floor
    p.cb((0, 0, oz1 + 0.25), (ow, D - 0.5, 0.2), IROND, b=0.03)                                                                        # firebox roof
    p.cb((0, 0, 3.65), (W - 0.3, D - 0.3, 0.7), STONE, b=0.1, var=0.07)                                                                # shoulder
    p.cb((0, 0.05, 4.3), (W - 1.4, D - 1.4, 1.0), STONE, b=0.1, taper=0.85, var=0.07)                                                  # tapering chimney stack
    p.cb((0, 0.05, 4.9), (W - 1.9, D - 1.9, 0.2), [IRONL], b=0.04)                                                                     # iron cap
    for x, y, c in ((-0.55, 0.0, 0), (0.15, -0.35, 1), (0.6, 0.15, 0)):                                                                # two logs and ash
        p.cb((x, y, oz0 + 0.3), (1.2, 0.34, 0.34), WOODD, m=Rz(14 * (c * 2 - 1)), b=0.1)
    p.cb((0, -0.1, oz0 + 0.18), (1.6, 1.2, 0.2), COAL, b=0.06)
    for x in (-ow / 2 - 0.75, ow / 2 + 0.75):                                                                                          # a small gold rivet on each jamb block
        p.cb((x, -D / 2 + 0.1, 1.5), (0.14, 0.08, 0.14), [GOLD], b=0.03)
    # embers and flame tongues: the separate glow mesh (flat colour, Neon)
    for i, (x, y, w) in enumerate(((-0.55, -0.2, 0.5), (0.1, -0.25, 0.7), (0.65, -0.1, 0.45), (-0.1, 0.25, 0.5))):
        g.cb((x, y, oz0 + 0.42), (w, w * 0.8, 0.2), [EMBER[i % 3]], m=Rz(20 * i), b=0.05, var=0.0)
    for x, h, w in ((-0.55, 1.0, 0.36), (-0.05, 1.45, 0.44), (0.5, 1.1, 0.38)):
        g.cb((x, -0.2, oz0 + 0.5 + h / 2), (w, w, h), [EMBER[1]], b=0.08, taper=0.35, var=0.0)
    g.cb((-0.05, -0.2, oz0 + 0.5 + 0.35), (0.22, 0.22, 0.7), [hx("#FFE27A")], b=0.05, taper=0.4, var=0.0)
    return Built([p, g])


# ---------------------------------------------------------------------------------------------------------------- the items
def _box(name, w, d, h, c=None):
    return Box(name, (w, d, h), c or (0, 0, h / 2))


_R = ("built only; renders reviewed 2026-12-28 by the building agent: front, side, rear and three-quarter views ({}) opened and compared with the private sheet "
      "(rows Dekoration & Innenausstattung, Handwerk & Lager); toy block shapes, simpler than the painted sheet, no defect found that was left unfixed")
REVIEW = {"chest": _R.format("closed and open"), "barrel": _R.format("closed and open"), "cupboard": _R.format("closed and open"),
          "forged-shelf": _R.format("closed"), "ore-crate": _R.format("closed")}
_F = ("built only; renders not reviewed by the owner: front, side, rear and three-quarter views of all six were opened and reviewed by the building agent on 2026-12-29 "
      "and compared with the private sheet (row Wohn- & Innenraummodule); toy block shapes, cloth is blue instead of the red of the sheet")
REVIEW.update({n: _F for n in ("bed", "bunk-bed", "table", "chair", "storage-rack", "oven")})

ITEMS = {
    "chest": Item(
        "chest", "chest", "Truhe", "chest", CH_SIZE,
        "Dwarf chest: warm brown timber crate with iron corner posts on stone feet, iron straps with gold rivets, gold side handles and a gold lock plate, and a separate "
        "arched stave lid with iron straps and a gold boss; the open box shows gold nuggets, a blue crystal and a gold ingot",
        "lid, gold lock plate and boss on the front side; hinge straps on the back",
        ("chest", "container", "loot", "searchable", "openable", "lid", "storage", "iron", "gold"),
        {"ground": "flat floor indoors, back to a wall (lid opens up and a little backwards)", "maxSlopeDeg": 3, "clearanceStuds": 2.5,
         "goesWith": ["env-dwarf-prop-barrel", "env-dwarf-prop-cupboard"]},
        build=build_chest,
        leaves=(Leaf("LeafLid", "Leaf Lid", "lid", (0.0, CH_D / 2 - 0.05, CH_H), 80.0, edge=(0.0, -CH_D / 2, CH_H)),),
        boxes=(_box("body", CH_W + 0.2, CH_D + 0.2, CH_H + CH_HW + CH_RISE),),
        sheet='row "Handwerk & Lager": Lagerkiste (Holz), with iron and gold',
    ),
    "barrel": Item(
        "barrel", "barrel", "Fass", "barrel", (3.1, 3.1, 3.8),
        "Dwarf barrel: banded stave barrel in warm brown timber with four dark iron hoops, an open mouth with a thick rim showing grey ore, gold nuggets and a blue crystal, "
        "and a separate round plank lid with an iron rim band, a gold grip on two iron posts and a hasp tab",
        "all sides alike; the hasp tab of the lid marks the front",
        ("barrel", "container", "loot", "searchable", "openable", "lid", "storage", "iron", "gold"),
        {"ground": "flat floor or ground, indoors or in a mine", "maxSlopeDeg": 8, "clearanceStuds": 2, "goesWith": ["env-dwarf-prop-ore-crate", "env-dwarf-prop-chest"]},
        build=build_barrel,
        leaves=(Leaf("LeafLid", "Leaf Lid", "lid", (0.0, BA_LID_R, BA_H), 80.0, edge=(0.0, -BA_LID_R, BA_H)),),
        boxes=(_box("barrel", 3.0, 3.0, BA_H + BA_LID_T + 0.1),),
        sheet='row "Handwerk & Lager" / barrel of the dwarf set',
    ),
    "cupboard": Item(
        "cupboard", "cupboard", "Schrank", "cupboard", (4.1, 2.55, 5.05),
        "Dwarf cupboard: tall warm brown timber cupboard on a stone plinth with a stone cap, three compartments holding ore, gold ingots, pots with gold lids and books, "
        "and two separate plank doors with iron straps, gold rivets, a rune plate and gold handles that swing open to the front",
        "two doors with the gold handles at the middle seam",
        ("cupboard", "container", "loot", "searchable", "openable", "door", "storage", "iron", "gold"),
        {"ground": "flat floor indoors against a wall (both doors swing out about 100 degrees)", "maxSlopeDeg": 3, "clearanceStuds": 3.5,
         "goesWith": ["env-dwarf-prop-forged-shelf", "env-dwarf-prop-chest"]},
        build=build_cupboard_doors,
        leaves=(Leaf("LeafDoorLeft", "Leaf Door Left", "door", (-(CB_W / 2 + DOOR_OVER), DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2), 100.0, edge=(-0.03, DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2)),
                Leaf("LeafDoorRight", "Leaf Door Right", "door", ((CB_W / 2 + DOOR_OVER), DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2), 100.0, edge=(0.03, DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2))),
        boxes=(_box("body", CB_W + 0.3, CB_D + 0.3, CB_H + 0.2),),
        sheet='row "Dekoration & Innenausstattung": Buecherregal / Regal as a closed cupboard',
    ),
    "forged-shelf": Item(
        "forged-shelf", "forged shelf", "Schmiederegal", "shelf", (4.7, 2.2, SH_H),
        "Dwarf forged shelf: open shelf of dark iron posts with collars, gold studs and stone feet, three timber shelf boards with iron edge bands and an iron top plate, "
        "holding gold ingots, ore, a small crate, pots with gold and blue lids, a hammer and tongs",
        "open shelf side; the diagonal iron brace is at the back (+Y)",
        ("shelf", "container", "loot", "searchable", "search-only", "storage", "iron", "gold", "jars"),
        {"ground": "flat floor indoors against a wall (forge, store room, hall)", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-dwarf-prop-cupboard", "env-dwarf-prop-ore-crate"]},
        build=build_forged_shelf,
        boxes=(_box("shelf", SH_W, SH_D, SH_H),),
        sheet='row "Dekoration & Innenausstattung": Regal (geschmiedet)',
    ),
    "ore-crate": Item(
        "ore-crate", "ore crate", "Erzkiste", "crate", (3.27, 2.77, 1.74),
        "Dwarf ore crate: open timber crate with raised boards, brown corner posts with iron caps on stone feet, two iron straps with gold rivets on the front, "
        "heaped with grey ore with a few gold and blue chunks",
        "open top; the iron straps are on the front side",
        ("crate", "container", "loot", "searchable", "search-only", "storage", "ore", "iron"),
        {"ground": "flat floor or ground, mine, forge, store room", "maxSlopeDeg": 6, "clearanceStuds": 2, "goesWith": ["env-dwarf-prop-barrel", "env-dwarf-prop-forged-shelf"]},
        build=build_ore_crate,
        boxes=(_box("crate", OC_W, OC_D, OC_H + 0.4),),
        sheet='row "Handwerk & Lager": Erzkiste (Erz)',
    ),
    "bed": Item(
        "bed", "bed", "Bett", "trunk", (6.6, 3.67, 2.97),
        "Dwarf bed: warm brown timber frame on stone feet with a tall headboard and a low footboard with gold finials, a linen mattress and pillow and a blue blanket "
        "with a gold-edged turn-down; the open space under the frame is the hiding place",
        "the long side (-Y) with the iron band and gold rivets on the front rail; headboard at -X",
        ("bed", "furniture", "container", "loot", "searchable", "search-only", "hiding place", "blue", "gold"),
        {"ground": "flat floor in a dwarf dwelling, headboard to a wall", "maxSlopeDeg": 3, "clearanceStuds": 2.5, "goesWith": ["env-dwarf-prop-chest", "env-dwarf-prop-table"]},
        build=build_bed,
        boxes=(_box("body", BED_W, BED_D, BED_H),),
        sheet='row "Wohn- & Innenraummodule": Bett (blue cloth instead of the red of the sheet)',
    ),
    "bunk-bed": Item(
        "bunk-bed", "bunk bed", "Etagenbett", "trunk", (6.6, 3.78, 6.22),
        "Dwarf bunk bed: two stacked beds between four tall timber posts with gold caps, each with linen, a pillow and a blue blanket, a front ladder with gold rivets at the foot end, "
        "guard rails on the upper level; the open space under the lower bed is the hiding place",
        "the long side (-Y) with the ladder at the foot end (+X) and the iron band on the lower rail",
        ("bed", "bunk bed", "furniture", "container", "loot", "searchable", "search-only", "hiding place", "blue", "gold"),
        {"ground": "flat floor in a dwarf dwelling or barracks, headboards to a wall", "maxSlopeDeg": 3, "clearanceStuds": 4, "goesWith": ["env-dwarf-prop-bed", "env-dwarf-prop-storage-rack"]},
        build=build_bunk_bed,
        boxes=(_box("body", BB_W, BB_D, BB_H),),
        sheet='row "Wohn- & Innenraummodule": Etagenbett (blue cloth instead of the red of the sheet)',
    ),
    "table": Item(
        "table", "table", "Tisch", None, (4.6, 2.78, 3.25),
        "Dwarf table: heavy three-plank timber top with iron end bands and a gold edge line on four stout legs with iron caps and stone feet, stretchers below, a blue runner, "
        "a gold goblet, a clay pot with a gold lid, a loaf and an ore chunk on top",
        "all long sides alike; the gold edge line is on the front (-Y)",
        ("table", "furniture", "decoration", "wood", "iron", "gold", "blue"),
        {"ground": "flat floor in a dwarf dwelling or hall", "maxSlopeDeg": 3, "clearanceStuds": 2.5, "goesWith": ["env-dwarf-prop-chair", "env-dwarf-prop-oven"]},
        build=build_table,
        boxes=(_box("body", TB_W, TB_D, TB_H),),
        sheet='row "Wohn- & Innenraummodule": Tisch',
    ),
    "chair": Item(
        "chair", "chair", "Stuhl", None, (2.04, 2.04, 3.54),
        "Dwarf chair: stout timber chair on stone feet with a blue seat cushion, a slatted back between two posts with gold caps and a dark top rail",
        "the seat opens to the front (-Y); the back is at +Y",
        ("chair", "furniture", "decoration", "wood", "gold", "blue"),
        {"ground": "flat floor in a dwarf dwelling or hall, at a table", "maxSlopeDeg": 3, "clearanceStuds": 1.5, "goesWith": ["env-dwarf-prop-table"]},
        build=build_chair,
        boxes=(_box("body", CR_W, CR_D, CR_H),),
        sheet='row "Wohn- & Innenraummodule": Stuhl',
    ),
    "storage-rack": Item(
        "storage-rack", "storage rack", "Lagerregal", "rack", (5.04, 2.34, 5.31),
        "Dwarf storage rack: open timber rack on stone feet with three shelf boards, one diagonal brace on each end and back boards, holding barrels and grain sacks below, "
        "a crate, ore, a crystal and gold ingots in the middle and jars with a folded blue cloth on top",
        "open shelf side (-Y) with gold rivets on the front edge boards",
        ("rack", "storage", "furniture", "container", "loot", "searchable", "search-only", "wood", "gold", "jars"),
        {"ground": "flat floor indoors against a wall (store room, dwelling)", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-dwarf-prop-bunk-bed", "env-dwarf-prop-barrel"]},
        build=build_storage_rack,
        boxes=(_box("body", SR_W, SR_D, SR_H),),
        sheet='row "Wohn- & Innenraummodule": Lager (open storage shelves)',
    ),
    "oven": Item(
        "oven", "oven", "Ofen", None, (4.6, 3.38, 5.0),
        "Dwarf oven: grey stone hearth on a plinth with a lintel course, iron bands and gold rivets, a tapering chimney stack with an iron cap and a firebox with two logs and coals; "
        "the embers and flame tongues are a separate glowing mesh",
        "the firebox opening on the front (-Y)",
        ("oven", "hearth", "fireplace", "furniture", "decoration", "stone", "fire", "glow", "iron", "gold"),
        {"ground": "flat floor in a dwarf dwelling, back to a wall, keep the front free", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["env-dwarf-prop-table", "env-dwarf-prop-chair"]},
        build=build_oven,
        boxes=(_box("body", OV_W, OV_D, OV_H),),
        sheet='row "Wohn- & Innenraummodule": Ofen / Feuerstelle',
    ),
}
