"""Orc race props (env-orc-prop-*): the four loot containers of the orc interiors. Blender-embedded Python only. Run through tools/gen/race_props.py.

Style reference (private, nothing copied): the owner's orc design sheet, rows "Handel & Vorraete" (small wooden crate with a diagonal brace, stave barrels with iron
hoops) and "Dekoration & Innenausstattung" (shelf with small pots, barrel rack). The orc touches are dark timber, iron straps and corners, bone grips and a small skull
clasp. Palette and primitives come read-only from toy_orc_landscape_geo.py / toy_orc_landscape.py; the container geometry is race_props_geo.py.

A dwarf or elf file looks exactly like this one: RACE, PREFIX, ITEMS, and one builder per item. The hinge points are Leaf fields that the builder reads, so the mesh and
tools/studio/race_props_data.luau come from the same numbers. The existing sacks (env-toyorc-sacks) are reused as a search-only container, not rebuilt.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from toy_orc_landscape import boards, bone  # noqa: E402
from toy_orc_landscape_geo import (BONE, BONED, BRASS, BRASSD, CREAM, IRON, IROND, IRONL, LEATHER, LEATHERD, RED, REDD, REDL, ROPE, SACK, V, WOOD, WOODD, WOODL,  # noqa: E402
                                   Part, Rx, Rz, T, banner, mul, skull)
import toy_orc_landscape_layout as LAY  # noqa: E402

import race_props_geo as G  # noqa: E402
from race_props_core import Box, Built, Item, Leaf  # noqa: E402

RACE = "orc"
PREFIX = "env-orc-prop-"
# upload record per item (read by race_props.py, so a rebuild keeps it; docs/RACE-PROPS.md): asset id, upload and test date, what was tested
UPLOADS = {"chest": {"assetId": "83893316704635", "date": "2026-12-29", "moderation": "Approved by Roblox 2026-12-29"}}
REALM = "orc"
MATERIAL_NOTE = "material name 'Toy orc | flat colour' (the orc kit material, white; colour in the vertex attribute Col)"
_R = "built only; renders reviewed 2026-12-28 by the building agent: front, side, rear and three-quarter views ({}) opened, no defect found that was left unfixed; the shelf and the rack are flat-shaded toy shapes without the painted softness of the sheet"
REVIEW = {"chest": _R.format("closed and open"), "barrel": _R.format("closed and open"), "supply-shelf": _R.format("closed"), "barrel-rack": _R.format("closed")}
CLAY = [LEATHER, mul(LEATHER, 0.92), mul(LEATHERD, 1.25)]


def leaf_of(item, name):
    return next(lf for lf in item.leaves if lf.name == name)


# ---------------------------------------------------------------------------------------------------------------- chest
CH_W, CH_D, CH_H = 3.3, 2.2, 1.5            # body footprint and height; the lid adds 0.9
CH_HW, CH_RISE = 0.28, 0.6
CH_SIZE = (4.1, 2.9, 2.6)                   # target w x d x h including grips, clasp and straps


def build_chest(item):
    hinge = leaf_of(item, "LeafLid").hinge
    b, l = Part("body", 11), Part("Leaf Lid", 12)
    W, D, H = CH_W, CH_D, CH_H
    # shell: floor, four walls with a dark core, raised boards outside, corner posts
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
        b.beam((x + sg * 0.03, -D / 2 + 0.55, 0.38), (x + sg * 0.03, D / 2 - 0.55, H - 0.3), 0.3, 0.13, WOODL, up=V((sg, 0, 0)))          # diagonal brace as on the sheet crate
        for y in (-0.5, 0.5):                                                                                                       # bone grip in two iron brackets
            b.cb((x + sg * 0.08, y, 0.92), (0.2, 0.3, 0.34), [IROND], b=0.05)
        bone(b, (x + sg * 0.2, -0.55, 0.92), (x + sg * 0.2, 0.55, 0.92), 0.16)
    for sx in (-1, 1):
        for sy in (-1, 1):
            b.cb((sx * (W / 2 - 0.25), sy * (D / 2 - 0.25), H / 2), (0.5, 0.5, H), WOODL, b=0.08, grain=True)
            b.cb((sx * (W / 2 - 0.2), sy * (D / 2 - 0.2), 0.16), (0.66, 0.66, 0.32), [IROND], b=0.07)
    for x in (-1.15, 1.15):                                                                                                         # iron straps on the front and the back
        b.cb((x, -D / 2 - 0.1, H / 2), (0.44, 0.15, H + 0.02), [IRON], b=0.05)
        for z in (0.35, H / 2, H - 0.3):
            b.cb((x, -D / 2 - 0.21, z), (0.2, 0.1, 0.2), [IRONL], b=0.04)
        b.cb((x, D / 2 + 0.1, H - 0.4), (0.5, 0.15, 0.8), [IROND], b=0.05)                                                           # hinge strap, body half
    b.cb((0, -D / 2 - 0.1, H - 0.5), (1.0, 0.16, 0.9), [IROND], b=0.06)                                                              # lock plate under the clasp
    # contents: brass nuggets, a red cloth and a bone die so an open chest is not empty
    for i, (x, y) in enumerate(((-0.9, -0.4), (-0.2, 0.1), (0.5, -0.45), (0.95, 0.3), (-0.5, 0.55), (0.1, -0.75), (0.65, 0.65))):
        b.rock((x, y, 0.4), (0.62, 0.55, 0.42), [BRASS, BRASSD], m=Rz(37 * i), cut=0.25)
    b.rock((-1.1, 0.35, 0.4), (1.0, 0.9, 0.5), [RED, REDL, REDD], m=Rz(20), cut=0.2)
    b.cb((1.3, -0.2, 0.55), (0.3, 0.3, 0.3), [BONE], m=Rz(25), b=0.07)
    # lid: arched staves, iron straps along the arch, clasp tab with a small skull
    with l.at(T(0, 0, H)):
        prof = G.arched_lid(l, W, D, CH_HW, CH_RISE, 7, [WOOD[0], WOOD[1], WOODL[0], WOOD[3]], WOODD[0], y_back=D / 2)
        for x in (-1.15, 1.15):
            for mid, ln, ang in G.along_profile(prof, x, 0.44, 0.09, first=1):
                l.cb(mid, (0.44, ln * 1.04, 0.14), [IRON], m=Rx(ang), b=0.05)
            for y, z in prof[3:-2:2]:
                l.cb((x, y, z + 0.17), (0.18, 0.18, 0.1), [IRONL], b=0.04)
        l.cb((0, -D / 2 - 0.16, -0.12), (0.62, 0.13, 0.95), [IRON], b=0.05)
        skull(l, T(0, -D / 2 - 0.2, -0.08), 0.26, tusk=1.0, jaw=False)
        for x in (-1.15, 1.15):
            l.cb((x, D / 2 + 0.1, CH_HW * 0.5), (0.5, 0.15, CH_HW + 0.1), [IROND], b=0.05)                                           # hinge strap, lid half
    return Built([b], {"LeafLid": l})


# ---------------------------------------------------------------------------------------------------------------- barrel
BA_R, BA_H, BA_LID_R, BA_LID_T = 1.55, 3.3, 1.30, 0.22


def build_barrel(item):
    b, l = Part("body", 21), Part("Leaf Lid", 22)
    G.stave_barrel(b, BA_R, BA_H, WOOD, (0.12, 0.30, 0.70, 0.88), (IRON, IRONL, IRONL, IRON), open_top=True, rim=0.2, depth=0.7, inner=WOODD[0], floor=mul(WOODD[1], 0.8))
    for i in range(8):                                                                                                               # red fruit inside, below the rim
        a = math.tau * i / 7
        q = 0.62 if i < 7 else 0.0
        b.rock((math.cos(a) * q * 0.95, math.sin(a) * q * 0.95, BA_H - 0.92 + 0.15 * (i % 2)), (0.75, 0.75, 0.62), [RED, REDL, REDD], m=Rz(40 * i), cut=0.2)
    b.cb((0.0, 0.0, BA_H - 0.9), (0.5, 0.5, 0.4), [BONE], m=Rz(15), b=0.08)
    with l.at(T(0, 0, BA_H)):
        G.lid_disc(l, BA_LID_R, BA_LID_T, 4, [WOODL[0], WOODL[1], WOODL[2], WOOD[3]], WOODD[0], batten=(WOODD[1], 0.7))
        loop = [(math.cos(math.tau * i / 16) * BA_LID_R * 1.0, math.sin(math.tau * i / 16) * BA_LID_R * 1.0) for i in range(16)]
        l.band(T(0, 0, BA_LID_T * 0.5), loop, 1, th=0.07, h=BA_LID_T * 0.95, col=IRON)
        for x in (-0.55, 0.55):
            l.cb((x, 0, BA_LID_T + 0.1), (0.22, 0.26, 0.24), [IROND], b=0.05)
        bone(l, (-0.55, 0, BA_LID_T + 0.3), (0.55, 0, BA_LID_T + 0.3), 0.15)
        l.cb((0, -BA_LID_R - 0.04, BA_LID_T / 2), (0.56, 0.14, 0.5), [IROND], b=0.05)                                                  # hasp tab
    return Built([b], {"LeafLid": l})


# ---------------------------------------------------------------------------------------------------------------- supply shelf
SH_W, SH_D, SH_H = 4.4, 2.0, 5.0


def build_shelf(item):
    p = Part("shelf", 31)
    W, D, H = SH_W, SH_D, SH_H
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.cb((sx * (W / 2 - 0.3), sy * (D / 2 - 0.3), H / 2), (0.6, 0.6, H), WOODL, b=0.1, grain=True)
            p.cb((sx * (W / 2 - 0.27), sy * (D / 2 - 0.27), 0.14), (0.78, 0.78, 0.28), [IROND], b=0.06)
    p.cb((0, 0, H - 0.17), (W, D, 0.34), WOOD, b=0.09, grain=True)                                                                   # cap board
    boards(p, (-W / 2 + 0.6, D / 2 - 0.35, 0.3), (W / 2 - 0.6, D / 2 - 0.35, 0.3), (W / 2 - 0.6, D / 2 - 0.35, H - 0.34), (-W / 2 + 0.6, D / 2 - 0.35, H - 0.34), 6, (0, -1, 0), WOODD, lip=0.08)
    tops = (0.52, 2.02, 3.52)
    for z in tops:
        p.cb((0, 0.04, z - 0.15), (W - 1.1, D - 0.5, 0.3), WOODL, b=0.07, grain=True)
        for sx in (-1, 1):                                                                                                           # shelf side cleats
            p.cb((sx * (W / 2 - 0.62), 0, z - 0.4), (0.18, D - 0.7, 0.3), WOOD, b=0.05)
    p.beam((-W / 2 + 0.6, D / 2 - 0.3, 0.45), (W / 2 - 0.6, D / 2 - 0.3, H - 0.5), 0.34, 0.12, WOODL, up=V((0, -1, 0)))                 # back diagonal, as the sheet brace
    # lower shelf: two small sacks and a crate
    from toy_orc_landscape import sack
    sack(p, (-1.25, -0.1, tops[0]), 0.62, 1.15, 25)
    sack(p, (-0.35, 0.1, tops[0]), 0.55, 0.95, -20)
    p.cb((1.0, -0.05, tops[0] + 0.45), (1.05, 0.95, 0.9), WOOD, m=Rz(8), b=0.07)
    p.beam((0.6, -0.55, tops[0] + 0.55), (1.4, -0.55, tops[0] + 0.15), 0.18, 0.09, WOODL, up=V((0, -1, 0)))
    # middle and upper shelves: jars with cloth lids, rope bands and clay lids
    mid = (((-1.45, -0.1), 0.5, 0.95, RED), ((-0.5, 0.1), 0.42, 0.78, None), ((0.4, -0.15), 0.52, 1.0, CREAM), ((1.35, 0.05), 0.45, 0.85, REDD))
    for (x, y), r, h, lid in mid:
        G.jar(p, (x, y, tops[1]), r, h, CLAY, lid=lid, band=ROPE if lid else None, yaw=20 * x)
    up = (((-1.35, 0.0), 0.4, 0.7, None), ((-0.55, -0.1), 0.48, 0.9, RED), ((0.3, 0.1), 0.4, 0.72, CREAM))
    for (x, y), r, h, lid in up:
        G.jar(p, (x, y, tops[2]), r, h, CLAY, lid=lid, band=ROPE if lid else None, yaw=33 * x)
    skull(p, T(1.35, -0.1, tops[2] + 0.55), 0.3, tusk=1.0, jaw=False, horns=0.0)
    banner(p, T(-1.3, -D / 2 - 0.02, H - 0.34), 1.0, 1.15, emb=False, teeth=3, depth=0.1)
    return Built([p])


# ---------------------------------------------------------------------------------------------------------------- barrel rack
RK_W, RK_D, RK_H = 6.4, 3.5, 5.8
RK_R, RK_L = 1.12, 3.0


def build_rack(item):
    f, ba = Part("frame", 41), Part("barrels", 42)
    W, D, H = RK_W, RK_D, RK_H
    yp = D / 2 - 0.3
    for x in (-W / 2 + 0.3, 0.0, W / 2 - 0.3):
        for y in (-yp, yp):
            f.cb((x, y, H / 2), (0.6, 0.6, H), WOODL, b=0.1, grain=True)
            f.cb((x, y, 0.15), (0.8, 0.8, 0.3), [IROND], b=0.06)
    levels = (0.35, 3.0)
    for z0 in levels:
        for cx in (-1.55, 1.55):
            f.cb((cx, 0, z0 + 0.175), (1.1, D - 0.5, 0.35), WOOD, b=0.07, grain=True)                                                # beam under each barrel, along y
        for y in (-yp, yp):
            f.cb((0, y, z0 + 0.175), (W - 0.6, 0.5, 0.35), WOODL, b=0.07, grain=True)                                                # rails between the posts
    for y in (-yp, yp):
        f.cb((0, y, H - 0.17), (W, 0.6, 0.34), WOOD, b=0.08, grain=True)                                                             # top rails
    for x in (-W / 2 + 0.3, W / 2 - 0.3):
        f.cb((x, 0, H - 0.17), (0.6, D, 0.34), WOOD, b=0.08)
        f.beam((x, -yp, 0.7), (x, yp, 2.9), 0.3, 0.13, WOODL, up=V((0, 0, 1)))                                                         # side diagonal
    for sx in (-1, 1):
        f.cb((sx * (W / 2 - 0.3), 0, 0.15), (0.6, D, 0.3), [IROND], b=0.05)
    hoops = (0.12, 0.30, 0.70, 0.88)
    k = 0
    for z0 in levels:
        for cx in (-1.55, 1.55):
            zc = z0 + 0.35 + RK_R * 0.92
            tint = [WOOD, WOODL][(k + (1 if z0 > 1 else 0)) % 2]
            with ba.at(T(cx, RK_L / 2, zc) @ Rx(90)):
                G.stave_barrel(ba, RK_R, RK_L, tint, hoops, (IRON, IRONL, IRONL, IRON), open_top=False, head=mul(WOODL[0], 1.0))
            with ba.at(T(cx, -RK_L / 2, zc) @ Rx(90)):
                G.lid_disc(ba, RK_R * 0.8 * 0.985, 0.16, 3, [WOODL[0], WOODL[1], WOOD[3]], WOODD[0])
            k += 1
    return Built([f, ba])


# ---------------------------------------------------------------------------------------------------------------- the items
def _box(name, w, d, h, c=None):
    return Box(name, (w, d, h), c or (0, 0, h / 2))


ITEMS = {
    "chest": Item(
        "chest", "chest", "Truhe", "chest", CH_SIZE,
        "Orc chest: dark timber crate with raised boards, corner posts, a diagonal brace on each side, bone grips in iron brackets, iron corner caps and straps, and a "
        "separate arched stave lid with iron straps, a hasp tab and a small skull; the open box shows brass nuggets, a red cloth and a bone die",
        "lid, hasp tab with the small skull and the lock plate on the front side; hinge straps on the back",
        ("chest", "container", "loot", "searchable", "openable", "lid", "storage", "iron", "bone"),
        {"ground": "flat floor indoors, back to a wall (lid opens up and a little backwards)", "maxSlopeDeg": 3, "clearanceStuds": 2.5,
         "goesWith": ["env-orc-prop-barrel", "env-orc-prop-supply-shelf"]},
        build=build_chest,
        leaves=(Leaf("LeafLid", "Leaf Lid", "lid", (0.0, CH_D / 2 - 0.05, CH_H), 80.0, edge=(0.0, -CH_D / 2, CH_H)),),
        boxes=(_box("body", CH_W + 0.2, CH_D + 0.2, CH_H + CH_HW + CH_RISE),),
        sheet='row "Handel & Vorraete": Holzkiste (klein), with the orc iron/bone additions',
    ),
    "barrel": Item(
        "barrel", "barrel", "Fass", "barrel", (3.4, 3.4, 3.9),
        "Orc barrel: banded stave barrel with a fat belly and four iron hoops, an open mouth with a thick rim showing red fruit and a bone, and a separate round plank lid "
        "with cross battens below, an iron rim band, a bone grip on two iron posts and a hasp tab",
        "all sides alike; the hasp tab of the lid marks the front",
        ("barrel", "container", "loot", "searchable", "openable", "lid", "storage", "iron"),
        {"ground": "flat floor or ground, indoors or in a camp", "maxSlopeDeg": 8, "clearanceStuds": 2,
         "goesWith": ["env-orc-prop-barrel-rack", "env-orc-prop-chest", "env-toyorc-sacks"]},
        build=build_barrel,
        leaves=(Leaf("LeafLid", "Leaf Lid", "lid", (0.0, BA_LID_R, BA_H), 80.0, edge=(0.0, -BA_LID_R, BA_H)),),
        boxes=(_box("barrel", 3.1, 3.1, BA_H + BA_LID_T + 0.1),),
        sheet='row "Handel & Vorraete": Fass (mit Reif)',
    ),
    "supply-shelf": Item(
        "supply-shelf", "supply shelf", "Vorratsregal", "shelf", (SH_W, 2.3, SH_H),
        "Orc supply shelf: open shelf of heavy light-timber posts with iron feet, a cap board, three shelf boards, dark back boards with a diagonal brace, two small sacks and a "
        "crate on the bottom shelf, clay jars with red and cream cloth lids and rope bands on the two upper shelves, a small skull and a ragged red cloth at the top",
        "open shelf side; the dark back boards face +Y",
        ("shelf", "container", "loot", "searchable", "search-only", "storage", "jars"),
        {"ground": "flat floor indoors against a wall", "maxSlopeDeg": 3, "clearanceStuds": 2,
         "goesWith": ["env-orc-prop-barrel-rack", "env-orc-prop-chest", "env-toyorc-sacks"]},
        build=build_shelf,
        boxes=(_box("shelf", SH_W, SH_D, SH_H),),
        sheet='row "Dekoration & Innenausstattung": Regal (Vorraete)',
    ),
    "barrel-rack": Item(
        "barrel-rack", "barrel rack", "Fassregal", "rack", (RK_W, RK_D, RK_H),
        "Orc barrel rack: two-tier timber rack of six iron-footed posts with a beam under every barrel, rails, top rails and side diagonals, holding four banded stave barrels "
        "that lie with their plank heads to the front",
        "open side with the four barrel heads",
        ("rack", "barrel", "container", "loot", "searchable", "search-only", "storage"),
        {"ground": "flat floor indoors against a wall (store room, cellar, hall)", "maxSlopeDeg": 3, "clearanceStuds": 2.5,
         "goesWith": ["env-orc-prop-barrel", "env-orc-prop-supply-shelf"]},
        build=build_rack,
        boxes=(_box("rack", RK_W, RK_D - 0.2, RK_H),),
        sheet='row "Dekoration & Innenausstattung": Lagerregal (Faesser)',
    ),
}


def _sacks_item():
    m = LAY.modules()["sacks"]
    box = m["boxes"][0]
    return Item(
        "sacks", "sacks", "Säcke", "sacks", tuple(m["size"]),
        m["summary"], "no functional front", ("sack", "container", "searchable", "search-only"), {}, asset=LAY.PREFIX + "sacks",
        boxes=(Box("sacks", tuple(box.size), tuple(box.c)),),
        notes="existing asset reused as a search-only container, not rebuilt",
    )


ITEMS["sacks"] = _sacks_item()
