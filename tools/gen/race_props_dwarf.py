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


# ---------------------------------------------------------------------------------------------------------------- the items
def _box(name, w, d, h, c=None):
    return Box(name, (w, d, h), c or (0, 0, h / 2))


_R = ("built only; renders reviewed 2026-12-28 by the building agent: front, side, rear and three-quarter views ({}) opened and compared with the private sheet "
      "(rows Dekoration & Innenausstattung, Handwerk & Lager); toy block shapes, simpler than the painted sheet, no defect found that was left unfixed")
REVIEW = {"chest": _R.format("closed and open"), "barrel": _R.format("closed and open"), "cupboard": _R.format("closed and open"),
          "forged-shelf": _R.format("closed"), "ore-crate": _R.format("closed")}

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
}
