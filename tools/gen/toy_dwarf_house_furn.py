"""Furniture builders of the toy dwarf house kit: pivot = floor point under the middle, front = -Y, back at +y. Blender only."""
from __future__ import annotations

import math

from mathutils import Matrix, Vector

import toy_dwarf_house_geo as G
from toy_dwarf_house_geo import (AMBER, CLOTH, COAL, DARK, DWOOD, EMBER, FLAME, GOLD, IRON, LEATHER, LINEN, NAVY, PALE, SHELL, SOOT, STONES, WOOD, HKit, L, cb, raw, ring_h, tn)

GLOW = (AMBER, FLAME, EMBER)


def runes(p, x, z, h, y, n, cols=GOLD, gap=0.9):
    for i in range(n):
        L.rune(p, x + (i - (n - 1) / 2) * gap, z, h, y, i, cols)


def barrel(p, cx, cy, z0, r, h, rng, lid=True):
    rings = [(z0, r * 0.86), (z0 + h * 0.3, r * 1.0), (z0 + h * 0.5, r * 1.06), (z0 + h * 0.7, r * 1.0), (z0 + h, r * 0.88)]
    rg = [tn.ring(cx, cy, z, rr, rr, 10, 0.15) for z, rr in rings]
    L.loft(p, rg, WOOD[1], tint=1.0, top=lid)
    for f in (0.2, 0.8):
        z = z0 + h * f
        rr = r * (1.0 + 0.05 * math.sin(math.pi * f))
        ring_h(p, cx, cy, z - 0.14, z + 0.14, rr + 0.1, rr + 0.1, 10, IRON, caps=False, yaw=0.15)


def book_row(p, x0, x1, y, z, hmax, rng):
    x = x0
    while x < x1 - 0.3:
        w = rng.uniform(0.28, 0.5)
        h = rng.uniform(hmax * 0.6, hmax)
        raw(p, x, min(x + w, x1), y - 0.55, y + 0.55, z, z + h, G.BOOKS[rng.randrange(6)], rng.uniform(0.9, 1.1))
        x += w + 0.03


def frame_posts(p, w, d, h, cols, t=0.45):
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb(p, sx * (w / 2 - t / 2) - t / 2, sx * (w / 2 - t / 2) + t / 2, sy * (d / 2 - t / 2) - t / 2, sy * (d / 2 - t / 2) + t / 2, 0, h, cols, 0.06)


def build_bed(rng):
    k = HKit()
    p = k.body
    for sy, top in ((-1, 3.0), (1, 5.6)):
        for sx in (-1, 1):
            x, y = sx * 2.4, sy * 4.4
            cb(p, x - 0.45, x + 0.45, y - 0.45, y + 0.45, 0, top, WOOD[0], 0.1)
            cb(p, x - 0.55, x + 0.55, y - 0.55, y + 0.55, top, top + 0.35, GOLD, 0.1)
            cb(p, x - 0.6, x + 0.6, y - 0.6, y + 0.6, 0.0, 0.5, DWOOD, 0.1)
    cb(p, -2.6, 2.6, -4.7, 4.7, 1.2, 2.0, WOOD[2], 0.08)                                  # frame
    cb(p, -2.35, 2.35, -4.5, 4.5, 2.0, 2.8, LINEN, 0.3)                                   # mattress
    cb(p, -2.45, 2.45, -4.6, 1.4, 2.7, 3.15, NAVY, 0.18)                                  # blanket
    L.stroke(p, (-2.2, -4.58), (2.2, -4.58), 0, 0, GOLD) if False else None
    raw(p, -2.5, 2.5, -4.65, -4.3, 2.0, 3.05, GOLD)
    raw(p, -2.5, 2.5, 0.9, 1.3, 2.75, 3.2, GOLD)
    cb(p, -1.9, 1.9, 2.6, 4.0, 2.8, 3.6, LINEN, 0.35)                                     # pillow
    cb(p, -2.7, 2.7, 4.1, 4.8, 2.0, 5.1, WOOD[0], 0.1)                                    # headboard
    L.diamond(p, 0, 4.0, 0.7, 4.1)
    cb(p, -2.7, 2.7, 4.0, 4.9, 5.1, 5.6, GOLD, 0.1)
    for i in range(3):
        L.rune(p, (i - 1) * 1.1, 2.4, 0.9, 4.1, i, GOLD)
    return k


def build_chest(rng):
    k = HKit()
    p = k.body
    cb(p, -2.3, 2.3, -1.4, 1.4, 0, 2.4, WOOD[1], 0.1)
    for x in (-1.6, 0, 1.6):
        cb(p, x - 0.28, x + 0.28, -1.5, 1.5, 0.0, 2.4, IRON, 0.04)
    for sx in (-1, 1):
        cb(p, sx * 2.1 - 0.3, sx * 2.1 + 0.3, -1.55, 1.55, 0, 0.45, GOLD, 0.06)
        for sy in (-1, 1):
            raw(p, sx * 2.0 - 0.25, sx * 2.0 + 0.25, sy * 1.5 - 0.1, sy * 1.5 + 0.1, 1.7, 2.1, GOLD)
    cb(p, -2.4, 2.4, -1.45, 1.45, 0, 0.4, DWOOD, 0.08)
    m = k.leaf("LeafLid", (0, 1.4, 2.4))
    sec = [(-1.4, 2.4), (-1.4, 2.9), (-0.8, 3.3), (0.8, 3.3), (1.4, 2.9), (1.4, 2.4)]
    G.prism(m, sec, -2.3, 2.3, WOOD[0])
    for x in (-1.6, 0, 1.6):
        G.prism(m, [(-1.45, 2.4), (-1.45, 2.92), (-0.82, 3.35), (0.82, 3.35), (1.45, 2.92), (1.45, 2.4)], x - 0.28, x + 0.28, IRON)
    raw(m, -0.4, 0.4, -1.55, -1.38, 2.0, 2.9, GOLD)
    raw(m, -0.15, 0.15, -1.6, -1.55, 2.2, 2.6, IRON)
    return k


def build_crate(rng):
    k = HKit()
    p = k.body
    cb(p, -1.8, 1.8, -1.8, 1.8, 0, 3.2, WOOD[2], 0.08)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb(p, sx * 1.55 - 0.25 - (0.0), sx * 1.55 + 0.25, sy * 1.55 - 0.25, sy * 1.55 + 0.25, 0, 3.2, DWOOD, 0.05)
    for sy in (-1, 1):
        for z in (0.4, 2.7):
            raw(p, -1.85, 1.85, sy * 1.85 - 0.04, sy * 1.85 + 0.04, z - 0.2, z + 0.2, IRON)
    L.stroke(p, (-1.5, 0.3), (1.5, 2.8), -1.85, 0.3, DWOOD, 0.1)
    raw(p, -0.6, 0.6, -1.95, -1.85, 1.2, 1.9, GOLD)
    m = k.leaf("LeafLid", (0, 1.8, 3.2))
    cb(m, -1.85, 1.85, -1.85, 1.85, 3.2, 3.6, WOOD[0], 0.06)
    raw(m, -1.85, 1.85, -0.3, 0.3, 3.6, 3.7, IRON)
    for sx in (-1, 1):
        raw(m, sx * 1.6 - 0.2, sx * 1.6 + 0.2, -1.8, 1.8, 3.6, 3.68, DWOOD)
    return k


def build_barrel_rack(rng):
    k = HKit()
    p = k.body
    for sx in (-1, 1):
        cb(p, sx * 3.2 - 0.3, sx * 3.2 + 0.3, -1.6, 1.6, 0, 5.4, DWOOD, 0.06)
        cb(p, sx * 3.2 - 0.4, sx * 3.2 + 0.4, -1.7, 1.7, 5.2, 5.6, GOLD, 0.06)
    cb(p, -3.4, 3.4, -1.6, 1.6, 0, 0.35, DWOOD, 0.06)
    for x in (-2.1, 2.1):
        barrel(p, x, -0.4, 0.3, 1.4, 2.25, rng, lid=(x > 0))
        cb(p, x - 0.15, x + 0.15, -1.7, 1.7, 0, 0.2, IRON, 0.03) if False else None
    barrel(p, 0, -0.4, 2.65, 1.25, 2.55, rng)
    raw(p, -3.0, 3.0, -1.7, -1.5, 2.45, 2.75, DWOOD)
    m = k.leaf("LeafLid", (-2.1, -0.4, 2.55))
    ring_h(m, -2.1, -0.4, 2.55, 2.75, 1.3, 1.25, 10, WOOD[0], caps=True, yaw=0.15)
    raw(m, -2.4, -1.8, -0.55, -0.25, 2.75, 2.95, IRON)
    return k


def build_forged_shelf(rng):
    k = HKit()
    p = k.body
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb(p, sx * 3.0 - 0.2, sx * 3.0 + 0.2, sy * 0.7 - 0.2, sy * 0.7 + 0.2, 0, 8.0, IRON, 0.04)
        raw(p, sx * 3.0 - 0.28, sx * 3.0 + 0.28, -0.95, 0.95, 7.7, 8.0, GOLD)
    for i, z in enumerate((0.7, 2.9, 5.1, 7.3)):
        cb(p, -3.2, 3.2, -0.9, 0.9, z, z + 0.4, WOOD[i % 3], 0.06)
        for x in (-3.0, 3.0):
            raw(p, x - 0.1, x + 0.1, -0.95, -0.85, z + 0.1, z + 0.3, GOLD)
    raw(p, -3.0, 3.0, 0.75, 0.9, 0.7, 7.7, DWOOD)
    for x in (-2.3, -1.1, 0.4):                                                           # ingots
        for j in range(2):
            cb(p, x + j * 0.5 - 0.0, x + j * 0.5 + 1.0, -0.4, 0.4, 1.1, 1.7, GOLD if (x > 0) else IRON, 0.1)
    for x, z, r in ((-2.4, 3.3, 0.5), (-1.2, 3.3, 0.45), (1.8, 3.3, 0.55)):
        ring_h(p, x, 0, z, z + 1.1, r, r * 0.8, 6, WOOD[2])
        raw(p, x - 0.2, x + 0.2, -0.2, 0.2, z + 1.1, z + 1.35, DWOOD)
    L.beam(p, (-2.5, 0.0, 5.5), (-0.5, 0.0, 6.9), 0.25, 0.25, WOOD[0])
    cb(p, -2.8, -1.8, -0.3, 0.3, 5.5, 6.2, IRON, 0.08)
    for x in (0.3, 1.2, 2.2):
        raw(p, x - 0.2, x + 0.2, -0.3, 0.3, 5.5, 5.5 + rng.uniform(0.8, 1.5), G.BOOKS[rng.randrange(6)])
    cb(p, 1.0, 2.6, -0.4, 0.4, 7.7, 8.5, IRON, 0.08) if False else None
    return k


def build_bookshelf(rng):
    k = HKit()
    p = k.body
    for sx in (-1, 1):
        cb(p, sx * 3.0 - 0.3 - (0.0), sx * 3.0 + 0.3, -0.9, 0.9, 0, 8.0, WOOD[0], 0.08)
    raw(p, -3.2, 3.2, 0.7, 0.9, 0.3, 7.9, DWOOD)
    for i, z in enumerate((0.0, 2.4, 4.6, 6.8)):
        cb(p, -3.2, 3.2, -0.9, 0.9, z, z + 0.4, WOOD[1], 0.05)
    for z in (0.4, 2.8, 5.0):
        book_row(p, -2.7, 2.7, 0.0, z, 1.8, rng)
    book_row(p, -2.7, 0.5, 0.0, 7.2, 0.9, rng)
    for x in (1.4, 2.0):                                                                  # scrolls
        ring_h(p, x, 0, 7.2, 7.2 + 0.7, 0.28, 0.28, 6, LINEN) if False else raw(p, x - 0.25, x + 0.25, -0.4, 0.4, 7.2, 7.9, LINEN)
    cb(p, -3.4, 3.4, -1.0, 1.0, 8.0, 8.4, WOOD[0], 0.1)
    cb(p, -3.1, 3.1, -1.05, 0.9, 7.55, 8.0, GOLD, 0.06) if False else None
    for i in range(3):
        L.rune(p, (i - 1) * 1.3, 8.05, 0.28, -1.0, i, GOLD) if False else None
    L.diamond(p, 0, 8.2, 0.16, -1.0)
    return k


def build_weapon_rack(rng):
    k = HKit()
    p = k.body
    for sx in (-1, 1):
        cb(p, sx * 3.0 - 0.3, sx * 3.0 + 0.3, -0.5, 0.5, 0, 6.2, DWOOD, 0.06)
        cb(p, sx * 3.0 - 0.45, sx * 3.0 + 0.45, -0.7, 0.7, 6.2, 6.6, GOLD, 0.08)
        cb(p, sx * 3.0 - 0.45, sx * 3.0 + 0.45, -0.9, 0.9, 0, 0.4, DWOOD, 0.06)
    cb(p, -3.2, 3.2, -0.4, 0.4, 5.6, 6.1, WOOD[0], 0.06)
    cb(p, -3.2, 3.2, -0.4, 0.4, 1.8, 2.2, WOOD[0], 0.06)
    raw(p, -3.0, 3.0, 0.4, 0.5, 2.2, 5.6, DWOOD)
    for x, kind in ((-2.2, "axe"), (-0.9, "hammer"), (1.3, "axe"), (2.5, "hammer")):       # weapons hang in front of the board
        L.beam(p, (x, -0.55, 1.2), (x, -0.55, 5.0), 0.28, 0.28, WOOD[1])
        if kind == "axe":
            tn.obox(p, (x + 0.55, -0.55, 4.5), (0.65, 0.16, 0.8), Matrix.Identity(3), IRON, tint=1.1)
            tn.obox(p, (x + 1.1, -0.55, 4.5), (0.12, 0.2, 0.95), Matrix.Identity(3), GOLD)
        else:
            tn.obox(p, (x, -0.55, 4.9), (0.6, 0.35, 0.45), Matrix.Identity(3), IRON, tint=1.1)
            tn.obox(p, (x, -0.55, 4.9), (0.65, 0.2, 0.15), Matrix.Identity(3), GOLD)
    ring_h(p, 0.2, -0.75, 2.4, 2.4, 1, 1, 3, IRON) if False else None
    sh = [Vector((0.2 + math.cos(a) * 1.15, -0.8, 3.9 + math.sin(a) * 1.15)) for a in [i * math.pi / 4 for i in range(8)]]
    L.plate(p, [(v.x, v.z) for v in sh], -0.6, -0.95, NAVY, 0.1)
    L.plate(p, [(0.2 + math.cos(a) * 0.5, 3.9 + math.sin(a) * 0.5) for a in [i * math.pi / 4 for i in range(8)]], -0.9, -1.1, GOLD, 0.06)
    return k


def build_table(rng):
    k = HKit()
    p = k.body
    cb(p, -4.0, 4.0, -2.0, 2.0, 3.0, 3.8, WOOD[2], 0.1)
    raw(p, -4.1, 4.1, -2.1, -1.95, 3.0, 3.8, IRON)
    raw(p, -4.1, 4.1, 1.95, 2.1, 3.0, 3.8, IRON)
    raw(p, -4.1, -3.95, -2.1, 2.1, 3.0, 3.8, IRON)
    raw(p, 3.95, 4.1, -2.1, 2.1, 3.0, 3.8, IRON)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 3.2, sy * 1.2
            cb(p, x - 0.55, x + 0.55, y - 0.55, y + 0.55, 0, 2.7, WOOD[1], 0.14)
            cb(p, x - 0.7, x + 0.7, y - 0.7, y + 0.7, 2.4, 3.0, GOLD, 0.1)
            cb(p, x - 0.75, x + 0.75, y - 0.75, y + 0.75, 0, 0.35, DWOOD, 0.08)
    cb(p, -3.2, 3.2, -0.2, 0.2, 0.9, 1.4, DWOOD, 0.06)
    for i in range(3):
        L.diamond(p, (i - 1) * 2.4, 3.4, 0.28, -2.15) if False else None
    for i in range(4):
        L.rune(p, (i - 1.5) * 1.5, 3.1, 0.55, -2.12, i, GOLD)
    return k


def build_bench(rng):
    k = HKit()
    p = k.body
    cb(p, -3.2, 3.2, -0.9, 0.9, 1.7, 2.2, WOOD[0], 0.1)
    for sx in (-1, 1):
        cb(p, sx * 2.4 - 0.35, sx * 2.4 + 0.35, -0.8, 0.8, 0, 1.7, WOOD[1], 0.1)
        raw(p, sx * 2.4 - 0.45, sx * 2.4 + 0.45, -0.9, 0.9, 1.4, 1.7, GOLD)
    cb(p, -2.4, 2.4, -0.25, 0.25, 0.5, 0.9, DWOOD, 0.05)
    raw(p, -3.25, -3.1, -0.95, 0.95, 1.7, 2.2, IRON)
    raw(p, 3.1, 3.25, -0.95, 0.95, 1.7, 2.2, IRON)
    return k


def build_chair(rng):
    k = HKit()
    p = k.body
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb(p, sx * 0.85 - 0.3, sx * 0.85 + 0.3, sy * 0.85 - 0.3, sy * 0.85 + 0.3, 0, 2.3, WOOD[1], 0.08)
    cb(p, -1.2, 1.2, -1.2, 1.2, 2.0, 2.5, WOOD[2], 0.1)
    cb(p, -1.2, 1.2, 0.8, 1.2, 2.5, 5.0, WOOD[0], 0.1)
    cb(p, -1.3, 1.3, 0.75, 1.3, 4.6, 5.0, GOLD, 0.1)
    L.diamond(p, 0, 3.7, 0.55, 0.8)
    for sx in (-1, 1):
        raw(p, sx * 0.9 - 0.2, sx * 0.9 + 0.2, 0.75, 1.15, 2.5, 4.6, DWOOD)
    return k


def build_fireplace(rng):
    k = HKit()
    p, n = k.body, k.neon
    cb(p, -3.8, 3.8, -1.6, 1.6, 0, 0.7, STONES[4], 0.15)
    for sx in (-1, 1):
        for i, (a, b) in enumerate(((0.7, 3.0), (3.0, 5.2), (5.2, 6.9))):
            cb(p, sx * 3.05 - 0.75 + (0 if sx > 0 else 0), sx * 3.05 + 0.75, -1.5, 1.2, a, b, STONES[(i + sx) % 5], 0.14)
    raw(p, -2.3, 2.3, 1.0, 1.6, 0.7, 6.9, SOOT)
    cb(p, -3.8, 3.8, -1.5, 1.2, 6.9, 7.6, STONES[2], 0.15)
    G.prism(p, [(-2.3, 6.9), (-1.9, 7.4), (1.9, 7.4), (2.3, 6.9)], -2.4, 2.4, STONES[3]) if False else None
    cb(p, -4.0, 4.0, -1.75, 1.4, 7.6, 8.1, GOLD, 0.1)
    cb(p, -2.4, 2.4, -1.2, 1.4, 8.1, 9.6, STONES[3], 0.12)
    for z in (8.6,):
        raw(p, -2.5, 2.5, -1.3, -1.2, z, z + 0.3, GOLD)
    L.diamond(p, 0, 7.25, 0.35, -1.5)
    raw(p, -2.3, 2.3, 0.6, 1.0, 0.7, 6.9, DARK)
    for x in (-1.2, 0.4):                                                                   # logs and fire
        L.beam(p, (x - 0.9, -0.3, 1.0), (x + 0.9, 0.2, 1.1), 0.6, 0.6, DWOOD)
    for i, (x, r, h) in enumerate(((0, 0.9, 3.0), (-1.0, 0.6, 2.0), (1.0, 0.6, 2.3))):
        base = tn.ring(x, 0.1, 1.3, r, r * 0.8, 5, i * 0.6)
        n.solid(base, Vector((x, 0.1, 1.3 + h)), (FLAME, AMBER, EMBER), apex=True, caps=False)
    raw(n, -2.0, 2.0, -0.6, 0.5, 0.75, 1.3, (EMBER, EMBER, EMBER))
    k.body.glows.append((Vector((0, -2.0, 2.5)), 6.0, 0.7))
    return k


def build_forge(rng):
    k = HKit()
    p, n = k.body, k.neon
    cb(p, -3.2, 3.2, -2.5, 2.5, 0, 3.6, STONES[4], 0.15)
    for i, z in enumerate((0.0, 1.2, 2.4)):
        cb(p, -3.25, 3.25, -2.55, 2.55, z, z + 1.1, STONES[i], 0.14)
    raw(p, -2.2, 2.2, -2.56, -2.3, 0.7, 2.0, SOOT)                                           # fire mouth
    raw(n, -2.0, 2.0, -2.6, -2.35, 0.8, 1.8, (EMBER, AMBER, EMBER))
    cb(p, -3.2, 3.2, -2.5, 1.0, 3.6, 4.0, IRON, 0.08)
    for x in (-2.0, -0.7, 0.7, 2.0):
        n.solid(tn.ring(x, -0.8, 4.0, 0.7, 0.7, 5, x), Vector((x, -0.8, 4.0 + 0.7)), (EMBER, FLAME, AMBER), apex=True, caps=False)
    G.prism(p, [(-2.5, 4.0), (1.2, 4.0), (1.2, 12.8), (0.0, 12.8), (-1.6, 6.5)], -3.1, 3.1, IRON) if False else None
    hood = [Vector((x, y, z)) for z, (hx, y0, y1) in ((4.1, (3.2, -2.5, 1.2)), (7.0, (2.6, -1.6, 1.2)))
            for x, y in ((-hx, y0), (hx, y0), (hx, y1), (-hx, y1))]
    p.solid(hood[:4], hood[4:], IRON, tint=1.0)
    raw(p, -1.8, 1.8, 1.2, 2.5, 7.0, 12.8, STONES[3])
    cb(p, -2.0, 2.0, 1.1, 2.55, 7.0, 7.5, GOLD, 0.08)
    cb(p, -2.0, 2.0, 1.1, 2.55, 12.0, 12.8, STONES[2], 0.12)
    for sx in (-1, 1):
        cb(p, sx * 3.0 - 0.2, sx * 3.0 + 0.2, -2.55, -2.35, 4.1, 4.7, GOLD, 0.03)
    cb(p, 3.2, 4.2, -1.2, 1.0, 0.0, 1.2, WOOD[0], 0.1) if False else None
    tn.obox(p, (-3.5, -0.5, 1.4), (0.3, 1.4, 0.8), Matrix.Identity(3), LEATHER)               # bellows
    L.beam(p, (-3.5, -0.5, 1.5), (-3.3, -1.5, 1.6), 0.3, 0.3, WOOD[1])
    cb(p, 3.2, 3.6, -2.0, 0.0, 0.0, 1.8, WOOD[2], 0.08)
    raw(p, 3.25, 3.4, -1.9, -0.1, 0.9, 1.6, (AMBER,) * 3) if False else None
    for z in (6.0, 8.0):
        for sy in (-1, 1):
            pass
    k.body.glows.append((Vector((0, -3.2, 1.8)), 7.0, 0.8))
    return k


def build_anvil(rng):
    k = HKit()
    p = k.body
    ring_h(p, 0, 0, 0, 1.5, 1.05, 0.95, 8, WOOD[2])
    for z in (0.3, 1.2):
        ring_h(p, 0, 0, z - 0.1, z + 0.1, 1.12, 1.12, 8, IRON, caps=False) if False else None
        ring_h(p, 0, 0, z - 0.12, z + 0.12, 1.1, 1.1, 8, IRON, caps=False)
    cb(p, -1.0, 1.0, -1.1, 1.1, 1.5, 2.0, IRON, 0.08)
    cb(p, -0.55, 0.55, -0.7, 0.7, 2.0, 2.6, IRON, 0.06)
    cb(p, -1.15, 1.15, -1.5, 1.4, 2.6, 3.45, IRON, 0.12, 1.1)
    p.solid([Vector((-0.8, -1.5, 2.6)), Vector((0.8, -1.5, 2.6)), Vector((0.8, -1.5, 3.45)), Vector((-0.8, -1.5, 3.45))], Vector((0, -2.3, 3.2)), IRON, apex=True, caps=False)
    raw(p, -1.18, 1.18, -1.2, 1.1, 3.45, 3.6, tn.hx("#6A6A78") and (tn.hx("#6A6A78"),) * 3)
    raw(p, -1.2, 1.2, -1.5, 1.4, 2.55, 2.75, GOLD)
    return k


def build_workbench(rng):
    k = HKit()
    p = k.body
    cb(p, -3.5, 3.5, -1.4, 1.2, 2.8, 3.3, WOOD[2], 0.08)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb(p, sx * 3.0 - 0.35, sx * 3.0 + 0.35, sy * 0.9 - 0.3 + 0.0, sy * 0.9 + 0.3, 0, 2.8, WOOD[1], 0.08)
    cb(p, -3.2, 3.2, -1.1, 0.9, 0.9, 1.2, DWOOD, 0.05)
    cb(p, -1.2, 1.2, -1.35, 0.9, 0.9, 1.6, DWOOD, 0.05)
    raw(p, -1.0, 1.0, -1.5, -1.3, 1.1, 1.4, GOLD)
    cb(p, -3.4, -2.1, -1.6, -0.5, 3.3, 3.9, IRON, 0.08)                                       # vise
    L.beam(p, (-3.6, -1.2, 3.6), (-4.0, -1.2, 3.6), 0.3, 0.3, IRON)
    raw(p, -3.5, 3.5, 1.0, 1.4, 3.3, 3.8, DWOOD)                                              # tool board
    tn.obox(p, (0.5, 0.95, 3.3), (0.5, 0.15, 0.2), Matrix.Identity(3), IRON)
    L.beam(p, (-1.0, -0.2, 3.35), (0.0, -0.2, 3.5), 0.18, 0.5, WOOD[0])
    L.beam(p, (1.8, -0.5, 3.35), (2.9, -0.5, 3.5), 0.12, 0.7, IRON)
    cb(p, 1.8, 3.2, -1.2, -0.3, 3.3, 3.8, GOLD, 0.06) if False else None
    return k


def build_cupboard(rng):
    k = HKit()
    p = k.body
    cb(p, -2.4, 2.4, -0.7, 1.1, 0.3, 6.6, WOOD[0], 0.08)
    raw(p, -2.3, 2.3, -1.1, -0.7, 0.4, 0.4, DWOOD) if False else None
    for sx in (-1, 1):
        cb(p, sx * 2.1 - 0.4, sx * 2.1 + 0.4, -1.1, -0.8, 0.4, 6.4, DWOOD, 0.06)
        cb(p, sx * 2.0 - 0.45, sx * 2.0 + 0.45, -1.0, 1.0, 0, 0.5, DWOOD, 0.08)
    cb(p, -2.6, 2.6, -1.1, 1.1, 6.6, 7.0, GOLD, 0.1)
    cb(p, -2.45, 2.45, -1.0, 1.0, 6.4, 6.6, DWOOD, 0.06)
    for sgn, nm in ((-1, "LeafL"), (1, "LeafR")):
        m = k.leaf(nm, (sgn * 2.2, -1.1, 0.4))
        a, b = sorted((sgn * 2.2, 0.03 * sgn))
        cb(m, a, b, -1.1, -0.8, 0.4, 6.4, WOOD[1 if sgn < 0 else 2], 0.08)
        raw(m, a + 0.15 if sgn < 0 else a + 0.1, b - 0.1 if sgn < 0 else b - 0.15, -1.2, -1.1, 0.8, 6.0, DWOOD)
        L.diamond(m, sgn * 1.1, 3.4, 0.6, -1.2)
        for z in (1.2, 5.4):
            cb(m, a, b, -1.25, -1.1, z, z + 0.3, IRON, 0.04)
        raw(m, -sgn * 0.2 - 0.12 + sgn * 0.0, -sgn * 0.2 + 0.12, -1.25, -1.1, 3.0, 3.8, GOLD) if False else raw(m, sgn * 0.45 - 0.12, sgn * 0.45 + 0.12, -1.3, -1.1, 3.0, 3.8, GOLD)
    return k


def build_drawers(rng):
    k = HKit()
    p = k.body
    cb(p, -2.6, 2.6, -0.9, 1.1, 0.3, 3.4, WOOD[0], 0.08)
    for sx in (-1, 1):
        cb(p, sx * 2.3 - 0.4, sx * 2.3 + 0.4, -1.05, 1.05, 0, 0.45, DWOOD, 0.08)
    cb(p, -2.7, 2.7, -1.1, 1.1, 3.4, 3.8, WOOD[2], 0.1)
    for i, nm in enumerate("ABC"):
        z0 = 0.5 + i * 0.97
        m = k.leaf(f"Leaf{nm}", (0, -1.1, 0.4))
        cb(m, -2.3, 2.3, -1.1, -0.85, z0, z0 + 0.88, WOOD[i % 3], 0.07)
        raw(m, -2.3, 2.3, -0.85, 0.9, z0 + 0.05, z0 + 0.1, DWOOD)
        raw(m, -0.45, 0.45, -1.3, -1.1, z0 + 0.3, z0 + 0.6, IRON)
        for sx in (-1, 1):
            raw(m, sx * 2.2 - 0.2, sx * 2.2 + 0.2, -1.15, -1.1, z0 + 0.02, z0 + 0.3, GOLD)
    for i in range(2):
        L.rune(p, (i - 0.5) * 1.5, 3.45, 0.3, -1.1, i + 2, GOLD)
    return k


BUILDERS = {"bed": build_bed, "chest": build_chest, "barrel-rack": build_barrel_rack, "forged-shelf": build_forged_shelf, "bookshelf": build_bookshelf, "weapon-rack": build_weapon_rack,
            "table": build_table, "bench": build_bench, "chair": build_chair, "fireplace": build_fireplace, "forge": build_forge, "anvil": build_anvil, "workbench": build_workbench,
            "crate": build_crate, "cupboard": build_cupboard, "drawers": build_drawers}
