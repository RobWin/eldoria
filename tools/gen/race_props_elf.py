"""Elf race props (env-elf-prop-*): chest, cabinet (two doors), dresser (three drawers), bookshelf, herb shelf. Blender-embedded Python only. Run through tools/gen/race_props.py.

Style reference (private, nothing copied): the owner's elf design sheet, row "Dekoration & Innenausstattung": pale wood furniture with green panels, gold leaf trim, leaf motifs
and gentle curves. Palette (hex sampled from the sheet row): warm honey and brown wood, sage and forest green, gold leaf; no foliage colours. AO is on (default); the chest has real walls, an inner floor and visible contents (gold heap, green cloth, book, gem) below the closed lid, AO baked lid-closed. Crowns are smooth arches (G.arched_lid) with an upright finial. Primitives and Part come read-only from toy_orc_landscape_geo.py. Only chamfered blocks (cb) are used, no boards() quads
(their dark backing quad and the thin cb corner shading show as black patches). One body mesh per model; the dresser has no separate glow mesh (4-mesh cap).
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_orc_landscape_geo import Part, Rx, Ry, Rz, T, hx  # noqa: E402

import race_props_geo as G  # noqa: E402
from race_props_core import Box, Built, Item, Leaf  # noqa: E402

RACE = "elf"
PREFIX = "env-elf-prop-"
# upload record per item (read by race_props.py, so a rebuild keeps it; docs/RACE-PROPS.md): asset id, upload and test date, what was tested
UPLOADS = {"chest": {"assetId": "73616364889652", "date": "2026-12-29", "moderation": "Approved by Roblox 2026-12-29"}}
REALM = "elf"
MATERIAL_NOTE = ("material name 'Toy orc | flat colour': the shared white flat-colour toy material of the race kits (an exporter name only; no elf material exists, "
                 "the colour is the vertex attribute Col)")

PALE = [hx(c) for c in ("#D8A86A", "#D09E60", "#DDB071")]
PALED = [hx(c) for c in ("#B98650", "#AD7B48")]
TAN = [hx(c) for c in ("#9A6A3C", "#8F6036")]
TAND = [hx(c) for c in ("#85572F", "#7A502B")]
GREEN = [hx(c) for c in ("#6E9A5A", "#628F52", "#5A8A50")]
GREEND = [hx(c) for c in ("#3F6B3A", "#3A6236")]
LEAFC = [hx(c) for c in ("#86AE5C", "#7AA656")]
GOLD = [hx(c) for c in ("#D6A532", "#E2BB4A")]
GOLDL = [hx("#EFCB5C")]
STEM = [hx(c) for c in ("#E3D6B4", "#EDE2C6")]
BLOSSOM = [hx(c) for c in ("#CFA0B6", "#DDB4C8")]
BLUE = [hx(c) for c in ("#5E83A0", "#557A98")]
ROPE = [hx("#B99A62")]
POT = [hx(c) for c in ("#CDB88C", "#BFA97C")]
SOIL = [hx("#6E4C34")]


def leaf_of(item, name):
    return next(lf for lf in item.leaves if lf.name == name)


def leaf_motif(p, c, h, col, yaw=0.0, w=None, out=-1):
    """A leaf: a flat diamond on a face whose outward direction is out (-1: front, -Y). Gentle: chamfered block turned 45 degrees."""
    w = w or h * 0.55
    p.cb(c, (w, 0.1, h * 0.9), col, m=Ry(yaw), b=0.03)


def vine(p, x0, x1, y, z, col, leaves=5, h=0.34):
    """A thin green vine bar with alternating small leaves, along x on the plane y."""
    p.cb(((x0 + x1) / 2, y, z), (abs(x1 - x0), 0.1, 0.1), GREEND, b=0.03)
    for i in range(leaves):
        x = x0 + (x1 - x0) * (i + 0.5) / leaves
        p.cb((x, y - 0.02, z + (0.12 if i % 2 else -0.12)), (0.2, 0.1, h * 0.8), col, m=Ry(35 if i % 2 else -35), b=0.03)


# ---------------------------------------------------------------------------------------------------------------- chest
CH_W, CH_D, CH_H = 3.4, 2.2, 1.4
CH_HW, CH_RISE = 0.25, 0.4
CH_SIZE = (3.9, 2.5, 2.1)


def build_chest(item):
    hinge = leaf_of(item, "LeafLid").hinge
    b, l = Part("body", 101), Part("Leaf Lid", 102)
    W, D, H = CH_W, CH_D, CH_H
    b.cb((0, 0, 0.4), (W - 0.2, D - 0.2, 0.24), PALED, b=0.05)                                                                      # inner floor
    wz, wh = (0.28 + H) / 2, H - 0.28
    b.cb((0, -D / 2 + 0.1, wz), (W, 0.2, wh), PALE, b=0.08)                                                                          # front wall
    b.cb((0, D / 2 - 0.1, wz), (W, 0.2, wh), PALE, b=0.08)                                                                           # back wall
    for sx in (-1, 1):
        b.cb((sx * (W / 2 - 0.1), 0, wz), (0.2, D, wh), PALE, b=0.08)                                                                # side walls
    b.rock((-0.8, 0.0, 0.75), (1.0, 0.8, 0.5), GOLD, cut=0.2)                                                                        # gold coin heap
    b.cb((0.7, 0.2, 0.66), (1.0, 0.8, 0.24), GREEN, m=Rz(8), b=0.08)                                                                 # folded green cloth
    b.cb((0.45, -0.3, 0.9), (0.55, 0.4, 0.2), BLUE, m=Rz(-12), b=0.04)                                                               # book
    b.cb((-0.1, -0.1, 1.0), (0.26, 0.26, 0.3), GOLDL, m=Ry(45), b=0.04)                                                              # gem
    b.cb((0, 0, 0.14), (W + 0.1, D + 0.1, 0.28), TAN, b=0.08)                                                                       # warm plinth
    b.cb((0, -D / 2 - 0.02, H - 0.2), (W + 0.06, 0.12, 0.4), GREEN, b=0.04)                                                          # green front rail
    for sx in (-1, 1):
        b.cb((sx * (W / 2 + 0.04), 0, H / 2 + 0.1), (0.3, D + 0.04, H - 0.2), PALED, b=0.1)                                           # side posts
        b.cb((sx * (W / 2 + 0.2), 0, H * 0.55), (0.1, 0.8, 0.5), GOLD, b=0.04)                                                     # gold side ring plate
    for x in (-0.95, 0.0, 0.95):                                                                                                     # green panels with gold leaves on the front
        b.cb((x, -D / 2 - 0.05, 0.62), (0.8, 0.1, 0.75), GREEND, b=0.04)
        leaf_motif(b, (x, -D / 2 - 0.14, 0.62), 0.55, GOLD)
    b.cb((0, -D / 2 - 0.12, H - 0.5), (0.34, 0.1, 0.34), GOLDL, m=Ry(45), b=0.04)                                                 # gold lock leaf
    with l.at(T(0, 0, H)):
        prof = G.arched_lid(l, W + 0.1, D + 0.1, CH_HW, CH_RISE, 7, [PALE[0], PALE[1], PALED[0], PALE[2]], PALED[1], y_back=D / 2)
        for x in (-1.0, 1.0):
            for mid, ln, ang in G.along_profile(prof, x, 0.3, 0.07, first=1):
                l.cb(mid, (0.3, ln * 1.04, 0.1), GOLD, m=Rx(ang), b=0.04)
        for y, z in prof[3:-2:2]:
            l.cb((0.0, y, z + 0.09), (0.2, 0.2, 0.08), GREEN, b=0.03)
        l.cb((0, -D / 2 - 0.12, -0.1), (0.5, 0.1, 0.5), GREEND, b=0.04)
    return Built([b], {"LeafLid": l})


# ---------------------------------------------------------------------------------------------------------------- cabinet
CB_W, CB_D, CB_H = 3.6, 1.8, 5.0
DOOR_T, DOOR_OVER, DOOR_Y = 0.24, 0.1, -CB_D / 2 - 0.12
DOOR_Z0, DOOR_Z1 = 0.7, CB_H - 0.55


def build_cabinet_body(item):
    c = Part("cabinet", 111)
    W, D, H = CB_W, CB_D, CB_H
    c.cb((0, 0, 0.3), (W + 0.2, D + 0.2, 0.6), TAN, b=0.1)                                                                          # warm plinth
    c.cb((0, D / 2 - 0.1, H / 2), (W - 0.2, 0.2, H - 0.3), PALED, b=0.05)                                                           # back
    for sg in (-1, 1):
        c.cb((sg * (W / 2 - 0.15), 0, H / 2), (0.3, D, H - 0.4), PALE, b=0.1)                                                       # sides
    c.cb((0, 0, 0.7), (W - 0.6, D - 0.2, 0.2), PALED, b=0.05)
    c.cb((0, 0, H - 0.55), (W - 0.3, D - 0.1, 0.25), PALED, b=0.05)
    for z in (1.9, 3.2):
        c.cb((0, 0.05, z), (W - 0.6, D - 0.3, 0.16), PALED, b=0.04)
    # inside: jars and books on the lower shelves, a green cloth roll on the top one
    for x, r, hh, lid in ((-1.05, 0.34, 0.7, GREEN), (-0.35, 0.28, 0.55, None), (0.45, 0.36, 0.75, GOLD), (1.15, 0.3, 0.6, BLOSSOM)):
        G.jar(c, (x, 0.0, 0.8), r, hh, POT, lid=lid[0] if lid else None, band=GOLD[0] if lid else None, yaw=20 * x)
    x = -1.2
    for w, h, col in ((0.26, 0.9, GREEN), (0.28, 1.0, TAN), (0.24, 0.8, BLUE), (0.28, 0.95, GREEND), (0.26, 0.85, GOLD)):
        c.cb((x + w / 2, 0.1, 2.0 + h / 2), (w, 0.8, h), col, b=0.04)
        x += w + 0.04
    c.cb((0.7, 0.05, 2.35), (1.2, 0.6, 0.5), STEM, m=Rz(5), b=0.08)
    c.cb((0.0, 0.0, 3.55), (2.4, 0.5, 0.36), GREEN, b=0.1)
    # top: a gentle crown, a pale cornice with a green band and a gold leaf finial
    c.cb((0, 0, H - 0.3), (W + 0.3, D + 0.3, 0.3), PALE, b=0.1)
    c.cb((0, -D / 2 - 0.1, H - 0.3), (W - 0.2, 0.14, 0.2), GREEN, b=0.04)
    with c.at(T(0, 0, H - 0.15)):
        G.arched_lid(c, W + 0.1, D + 0.1, 0.1, 0.55, 7, [PALE[0], PALE[1], PALED[0], PALE[2]], PALED[1])                            # smooth arched crown
    c.cb((0, 0, H + 0.65), (0.24, 0.16, 0.7), GOLDL, b=0.04, taper=0.5)                                                              # upright gold leaf finial
    c.cb((0, -D / 2 - 0.1, 0.65), (W - 0.3, 0.1, 0.4), GREEND, b=0.03)                                                              # base rail under the doors
    return c


def _door(p, sg):
    """One door in the model frame: pale frame, green panel with a gold leaf, a gold handle at the middle seam. sg = -1: left door."""
    x_out = sg * (CB_W / 2 + DOOR_OVER)
    x_in = sg * 0.03
    w = abs(x_out - x_in)
    cx = (x_out + x_in) / 2
    h = DOOR_Z1 - DOOR_Z0
    zc = (DOOR_Z0 + DOOR_Z1) / 2
    p.cb((cx, DOOR_Y, zc), (w, DOOR_T, h), PALE, b=0.1)                                                                              # door slab
    p.cb((cx, DOOR_Y - DOOR_T / 2 - 0.02, zc), (w - 0.5, 0.08, h - 0.6), GREEND, b=0.04)                                              # green panel
    leaf_motif(p, (cx, DOOR_Y - DOOR_T / 2 - 0.1, zc + 0.1), 1.3, GOLD, yaw=45)
    p.cb((cx, DOOR_Y - DOOR_T / 2 - 0.1, zc - 0.7), (0.3, 0.1, 0.3), GOLDL, m=Ry(45), b=0.03)
    p.cb((x_in - sg * 0.16, DOOR_Y - DOOR_T / 2 - 0.1, zc), (0.12, 0.12, 0.8), GOLD, b=0.04)                                         # handle bar


def build_cabinet(item):
    body = build_cabinet_body(item)
    dl, dr = Part("Leaf Door Left", 112), Part("Leaf Door Right", 113)
    _door(dl, -1)
    _door(dr, 1)
    return Built([body], {"LeafDoorLeft": dl, "LeafDoorRight": dr})


# ---------------------------------------------------------------------------------------------------------------- dresser
DR_W, DR_D, DR_H = 3.6, 1.8, 3.2
DR_FRONT = -DR_D / 2 - 0.1
DR_Z = (0.95, 1.85, 2.75)               # drawer centres, bottom to top
DR_FH, DR_TRAVEL = 0.78, 1.0


def build_dresser_body(item):
    c = Part("dresser", 121)
    W, D, H = DR_W, DR_D, DR_H
    c.cb((0, 0, 0.25), (W + 0.1, D + 0.1, 0.5), TAN, b=0.1)                                                                         # plinth
    c.cb((0, D / 2 - 0.1, H / 2), (W - 0.2, 0.2, H - 0.4), PALED, b=0.05)
    for sg in (-1, 1):
        c.cb((sg * (W / 2 - 0.15), 0, H / 2 - 0.05), (0.3, D, H - 0.5), PALE, b=0.1)
        c.cb((sg * (W / 2 - 0.15), -D / 2 - 0.02, H / 2 - 0.05), (0.34, 0.1, H - 0.6), GREEN, b=0.03)                              # green side edge strip
    c.cb((0, 0, 0.55), (W - 0.5, D - 0.2, 0.2), PALED, b=0.05)
    for z in (1.4, 2.3):
        c.cb((0, 0.05, z), (W - 0.5, D - 0.3, 0.14), PALED, b=0.04)                                                                # rails between the drawers
    c.cb((0, 0, H - 0.1), (W + 0.3, D + 0.3, 0.3), PALE, b=0.1)                                                                      # top board
    c.cb((0, -D / 2 - 0.12, H - 0.1), (W - 0.2, 0.1, 0.18), GREEN, b=0.04)
    # small things on the top: a pot with a plant, a gold-lidded jar, a book
    G.jar(c, (-1.0, 0.0, H + 0.05), 0.4, 0.55, POT, lid=GREEN[0], band=GOLD[0])
    c.rock((-1.0, 0.0, H + 0.6), (0.5, 0.5, 0.5), GREEN, cut=0.2)
    c.cb((0.3, 0.1, H + 0.15), (0.7, 0.5, 0.2), BLUE, b=0.04)
    c.cb((0.3, 0.1, H + 0.3), (0.6, 0.45, 0.1), STEM, b=0.03)
    G.jar(c, (1.15, 0.0, H + 0.05), 0.3, 0.45, POT, lid=GOLD[0])
    return c


def _drawer(p, z):
    """One drawer in the model frame: a pale front with a green inset and a gold leaf pull, and a tray behind it that stays in the carcass."""
    fy = DR_FRONT + 0.1
    p.cb((0, fy, z), (DR_W - 0.7, 0.22, DR_FH), PALE, b=0.08)
    p.cb((0, fy - 0.12, z), (DR_W - 1.2, 0.08, DR_FH - 0.28), GREEND, b=0.03)
    p.cb((0, fy - 0.2, z), (0.22, 0.1, 0.22), GOLDL, m=Ry(45), b=0.03)
    p.cb((-0.7, fy - 0.2, z), (0.2, 0.08, 0.4), GOLD, m=Ry(30), b=0.03)
    p.cb((0.7, fy - 0.2, z), (0.2, 0.08, 0.4), GOLD, m=Ry(-30), b=0.03)
    p.cb((0, 0.05, z - DR_FH / 2 + 0.1), (DR_W - 0.9, DR_D - 0.5, 0.1), PALED, b=0.03)                                              # tray floor
    for sg in (-1, 1):
        p.cb((sg * (DR_W / 2 - 0.5), 0.05, z - 0.02), (0.1, DR_D - 0.5, DR_FH - 0.3), PALED, b=0.03)


def build_dresser(item):
    body = build_dresser_body(item)
    parts = {}
    for i, z in enumerate(DR_Z, 1):
        d = Part(f"Leaf Drawer {i}", 121 + i)
        _drawer(d, z)
        parts[f"LeafDrawer{i}"] = d
    return Built([body], parts)


# ---------------------------------------------------------------------------------------------------------------- bookshelf
BS_W, BS_D, BS_H = 4.0, 1.3, 5.0


def build_bookshelf(item):
    p = Part("bookshelf", 131)
    W, D, H = BS_W, BS_D, BS_H
    p.cb((0, 0, 0.2), (W + 0.1, D + 0.1, 0.4), TAN, b=0.08)
    p.cb((0, D / 2 - 0.06, H / 2), (W - 0.2, 0.12, H - 0.4), GREEND, b=0.04)                                                       # green back
    for sg in (-1, 1):
        p.cb((sg * (W / 2 - 0.15), 0, H / 2), (0.3, D, H - 0.3), PALE, b=0.1)
    shelves = (0.55, 1.75, 2.95, 4.15)
    for z in shelves:
        p.cb((0, 0, z), (W - 0.5, D - 0.1, 0.18), PALED, b=0.05)
    p.cb((0, 0, H - 0.15), (W - 0.2, D + 0.1, 0.25), PALE, b=0.08)
    with p.at(T(0, 0, H - 0.02)):
        G.arched_lid(p, W - 0.1, D + 0.1, 0.1, 0.55, 7, [PALE[0], PALE[1], PALED[0], PALE[2]], PALED[1])                            # smooth arched crown
    p.cb((0, 0, H + 0.85), (0.24, 0.16, 0.7), GOLDL, b=0.04, taper=0.5)                                                              # upright gold leaf finial
    cols = (GREEN, TAN, BLUE, STEM, GREEND, GOLD, BLOSSOM, PALED)
    for r, z in enumerate(shelves[:3]):
        x = -W / 2 + 0.6
        i = r
        while x < W / 2 - 0.9 - (r == 1) * 1.0:
            w = 0.22 + 0.05 * ((i * 7) % 4)
            h = 0.8 + 0.07 * ((i * 5) % 5)
            p.cb((x + w / 2, 0.0, z + 0.09 + h / 2), (w, 0.7, h), cols[(i * 3) % len(cols)], m=Ry(0), b=0.03)
            x += w + 0.03
            i += 1
    p.cb((1.2, 0.0, shelves[1] + 0.09 + 0.1), (0.8, 0.8, 0.2), STEM, b=0.05)
    G.jar(p, (1.4, 0.0, shelves[1] + 0.09), 0.3, 0.8, POT, lid=GREEN[0], band=GOLD[0])
    for k in range(3):                                                                                                               # top shelf: lantern jar and a flat stack of books
        p.cb((-0.9, 0.0, shelves[3] + 0.18 + 0.2 * k), (1.3 - 0.1 * k, 0.8, 0.2), cols[(k * 2) % len(cols)], m=Rz(5 * k), b=0.04)
    G.jar(p, (0.6, 0.0, shelves[3] + 0.09), 0.38, 0.9, POT, lid=GOLD[0], band=GREEN[0])
    G.jar(p, (1.3, 0.0, shelves[3] + 0.09), 0.3, 0.6, POT, lid=GREEN[0])
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- herb shelf
HS_W, HS_D, HS_H = 3.6, 1.5, 4.6


def build_herb_shelf(item):
    p = Part("shelf", 141)
    W, D, H = HS_W, HS_D, HS_H
    p.cb((0, 0, 0.18), (W, D + 0.1, 0.36), TAN, b=0.08)
    for sg in (-1, 1):
        for sy in (-1, 1):
            p.cb((sg * (W / 2 - 0.15), sy * (D / 2 - 0.15), H / 2), (0.3, 0.3, H), PALE, b=0.1)                                      # posts
        p.cb((sg * (W / 2 - 0.15), 0, H - 0.1), (0.3, D, 0.25), PALED, b=0.06)
    p.cb((0, D / 2 - 0.05, H / 2), (W - 0.4, 0.1, H - 0.5), PALED, b=0.03)
    tops = (0.5, 1.7, 2.9)
    for z in tops:
        p.cb((0, 0, z), (W - 0.2, D, 0.18), PALE, b=0.06)
        p.cb((0, -D / 2 - 0.02, z - 0.1), (W - 0.1, 0.1, 0.2), GREEN, b=0.03)                                                        # green edge band
    # roof: a curved canopy of leaf-shaped tiers
    for k, (dz, ww) in enumerate(((0.0, W + 0.3), (0.28, W - 0.8), (0.5, W - 1.8))):
        p.cb((0, 0, H + dz), (ww, D + 0.3 - 0.2 * k, 0.28), GREEN if k != 1 else GREEND, b=0.08)
    p.cb((0, -D / 2 - 0.05, H - 0.5), (0.3, 0.1, 0.3), GOLDL, m=Ry(45), b=0.03)
    # bottom: pots with plants and a basket; middle: jars; top: hanging herb bundles and a lantern jar
    for x, col in ((-1.1, GREEN), (-0.4, BLOSSOM), (0.35, LEAFC)):
        G.jar(p, (x, 0.0, tops[0] + 0.09), 0.34, 0.55, POT, lid=None)
        p.rock((x, 0.0, tops[0] + 0.6), (0.55, 0.55, 0.5), col, cut=0.2)
    p.cb((1.15, 0.0, tops[0] + 0.4), (0.9, 0.9, 0.6), TAN, b=0.08)
    p.cb((1.15, 0.0, tops[0] + 0.76), (0.8, 0.8, 0.14), SOIL, b=0.04)
    for x, r, hh, lid in ((-1.2, 0.3, 0.7, GOLD), (-0.5, 0.26, 0.55, GREEN), (0.25, 0.34, 0.8, None), (1.05, 0.28, 0.6, BLOSSOM)):
        G.jar(p, (x, 0.0, tops[1] + 0.09), r, hh, POT, lid=lid[0] if lid else None, band=GOLD[0] if lid else None)
    for x, col in ((-1.1, GREEN), (-0.3, LEAFC), (0.5, BLOSSOM), (1.2, GREEND)):
        p.cb((x, -0.1, H - 0.9 - 0.1), (0.1, 0.1, 0.35), ROPE, b=0.02)
        p.cb((x, -0.1, H - 1.35), (0.4, 0.3, 0.7), col, b=0.1, taper=0.5)
    G.jar(p, (-0.2, 0.2, tops[2] + 0.09), 0.36, 0.8, POT, lid=GOLD[0], band=GREEN[0])
    p.cb((0.7, 0.2, tops[2] + 0.35), (0.7, 0.5, 0.5), STEM, b=0.08)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- the items
def _box(name, w, d, h, c=None):
    return Box(name, (w, d, h), c or (0, 0, h / 2))


_R = ("built only; renders re-reviewed 2026-12-28 by the building agent after the palette, AO and chest-wall fix (honey wood, sage green, gold trim; finial is thin): front, side, rear and three-quarter views ({}) compared with the private sheet "
      "(row Dekoration & Innenausstattung); toy block shapes, simpler than the painted sheet")
REVIEW = {"chest": _R.format("closed and open"), "cabinet": _R.format("closed and open"), "dresser": _R.format("closed and open"),
          "bookshelf": _R.format("closed"), "herb-shelf": _R.format("closed")}

ITEMS = {
    "chest": Item(
        "chest", "chest", "Truhe", "chest", CH_SIZE,
        "Elf chest: pale wood box on a warm plinth with green front panels carrying gold leaves, gold side plates and a gold lock leaf, and a separate gently arched lid "
        "with gold bands and green studs",
        "gold lock leaf and the three green leaf panels on the front side; the hinge side is at the back",
        ("chest", "container", "loot", "searchable", "openable", "lid", "storage", "gold", "leaf"),
        {"ground": "flat floor indoors, back to a wall (lid opens up and a little backwards)", "maxSlopeDeg": 3, "clearanceStuds": 2.5,
         "goesWith": ["env-elf-prop-cabinet", "env-elf-prop-dresser"]},
        build=build_chest,
        leaves=(Leaf("LeafLid", "Leaf Lid", "lid", (0.0, CH_D / 2 - 0.05, CH_H), 80.0, edge=(0.0, -CH_D / 2, CH_H)),),
        boxes=(_box("body", CH_W + 0.2, CH_D + 0.2, CH_H + CH_HW + CH_RISE),),
        sheet='row "Dekoration & Innenausstattung": Truhe in pale wood with green and gold',
    ),
    "cabinet": Item(
        "cabinet", "cabinet", "Schrank", "cupboard", (3.9, 2.35, 6.02),
        "Elf cabinet: tall pale wood cabinet on a warm plinth with a smooth arched crown and gold leaf finial, shelves with jars, books and a green cloth roll, and two separate "
        "doors with green panels, gold leaf motifs and gold handles that swing open to the front",
        "two doors with the gold handles at the middle seam",
        ("cupboard", "cabinet", "container", "loot", "searchable", "openable", "door", "storage", "gold", "leaf"),
        {"ground": "flat floor indoors against a wall (both doors swing out about 100 degrees)", "maxSlopeDeg": 3, "clearanceStuds": 3.5,
         "goesWith": ["env-elf-prop-dresser", "env-elf-prop-bookshelf"]},
        build=build_cabinet,
        leaves=(Leaf("LeafDoorLeft", "Leaf Door Left", "door", (-(CB_W / 2 + DOOR_OVER), DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2), 100.0, edge=(-0.03, DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2)),
                Leaf("LeafDoorRight", "Leaf Door Right", "door", ((CB_W / 2 + DOOR_OVER), DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2), 100.0, edge=(0.03, DOOR_Y, (DOOR_Z0 + DOOR_Z1) / 2))),
        boxes=(_box("body", CB_W + 0.3, CB_D + 0.3, CB_H + 0.2),),
        sheet='row "Dekoration & Innenausstattung": Schrank / Regal as a closed cabinet',
    ),
    "dresser": Item(
        "dresser", "dresser", "Kommode", "drawers", (3.9, 2.1, 4.3),
        "Elf dresser: low pale wood dresser on a warm plinth with green edge strips, three separate drawers with green insets and gold leaf pulls that slide out to the front, "
        "and a pot, a jar and a book on top",
        "three drawer fronts with gold leaf pulls",
        ("dresser", "drawers", "container", "loot", "searchable", "openable", "drawer", "storage", "gold", "leaf"),
        {"ground": "flat floor indoors against a wall (drawers slide out about 1 stud)", "maxSlopeDeg": 3, "clearanceStuds": 2.2,
         "goesWith": ["env-elf-prop-cabinet", "env-elf-prop-chest"]},
        build=build_dresser,
        leaves=tuple(Leaf(f"LeafDrawer{i}", f"Leaf Drawer {i}", "drawer", (0.0, DR_FRONT, DR_Z[i - 1]), DR_TRAVEL) for i in (1, 2, 3)),
        boxes=(_box("body", DR_W + 0.3, DR_D + 0.3, DR_H + 0.2),),
        sheet='row "Dekoration & Innenausstattung": Kommode / Schrank with drawers',
    ),
    "bookshelf": Item(
        "bookshelf", "bookshelf", "Bücherregal", "shelf", (4.1, 1.4, 6.0),
        "Elf bookshelf: pale wood open bookshelf with a green back, three shelves of books, a jar and a leaf-shaped bookmark stack, a smooth arched crown and a gold leaf finial",
        "open shelf side; the green back is at the rear (+Y)",
        ("shelf", "bookshelf", "container", "loot", "searchable", "search-only", "storage", "gold", "leaf", "books"),
        {"ground": "flat floor indoors against a wall", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-elf-prop-cabinet", "env-elf-prop-herb-shelf"]},
        build=build_bookshelf,
        boxes=(_box("shelf", BS_W, BS_D, BS_H),),
        sheet='row "Dekoration & Innenausstattung": Buecherregal',
    ),
    "herb-shelf": Item(
        "herb-shelf", "herb shelf", "Kräuterregal", "shelf", (3.9, 1.8, 5.4),
        "Elf herb shelf: open pale wood shelf with a curved green canopy of leaf tiers, potted plants and a basket below, jars in the middle, hanging herb bundles and a gold-lidded jar",
        "open shelf side with the hanging herb bundles at the front",
        ("shelf", "herb", "container", "loot", "searchable", "search-only", "storage", "plants", "leaf"),
        {"ground": "flat floor indoors or on a platform", "maxSlopeDeg": 3, "clearanceStuds": 2, "goesWith": ["env-elf-prop-bookshelf", "env-elf-prop-chest"]},
        build=build_herb_shelf,
        boxes=(_box("shelf", HS_W, HS_D, HS_H),),
        sheet='row "Dekoration & Innenausstattung": Kraeuterregal',
    ),
}
