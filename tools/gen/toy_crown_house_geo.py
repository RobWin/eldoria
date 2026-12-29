"""Geometry builders of the toy crown house kit (env-toycrown-house-*): one function per module, local frame of tools/gen/toy_crown_house_layout.py.
Blender only (imports toy_dwarf_landscape for the mesh helpers). Every builder returns an HKit: body, neon (glow) and leaf meshes (door leaves, lids, drawers)."""
from __future__ import annotations

import math
import sys
from pathlib import Path

from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_dwarf_landscape as L  # noqa: E402
import toy_crown_house_layout as LAY  # noqa: E402

tn = L.tn
STONES, PALE, DARK, GOLD, IRON, WOOD, SHELL = L.STONES, L.PALE, L.DARK, L.GOLD, L.IRON, L.WOOD, L.SHELL
AMBER, FLAME, EMBER = L.AMBER, L.FLAME, L.EMBER


def tri(h, up=1.16, down=0.66):
    c = tn.hx(h)
    return (c, tuple(min(1, v * up) for v in c), tuple(v * down for v in c))


ROYAL = tri("#2347A6")   # Crownguard royal blue (the dwarf landscape NAVY is a darker steel blue)
NAVY = ROYAL            # blankets, shields and banners of this kit are royal blue
PLASTER, PLASTER2 = tri("#D4C8A8"), tri("#C4B898")
DWOOD = tri("#5E3A1E")
SLATES = [tri("#56648A"), tri("#4C5A80"), tri("#606E94"), tri("#525F86")]
CLOTH, LINEN, LEATHER = tri("#A83A34"), tri("#E8E0CC"), tri("#7A4A2A")
BOOKS = [tri(c) for c in ("#A83A34", "#2D4A86", "#3E7A4A", "#C79A2C", "#6A3A7A", "#8A5A2C")]
COAL, SOOT = tri("#2A2024"), tri("#1E1A20")


def stud(p, x, z, h, y, index=0, cols=GOLD):
    """Neutral gold stud (small gold block with a darker rim), on a wall facing -Y at y."""
    r = h * 0.38
    L.plate(p, [(x - r, z - r), (x + r, z - r), (x + r, z + r), (x - r, z + r)], y, y - 0.12, cols, 0.04)


def studs(p, x, z, h, y, n, cols=GOLD, gap=0.9):
    for i in range(n):
        stud(p, x + (i - (n - 1) / 2) * gap, z, h, y, i, cols)


def lion(p, x, z, s, y):
    """Blocky gold lion head emblem about 2 * s tall: mane ring, face, ears, muzzle and nose, on a wall facing -Y at y."""
    def box(cx, cz, hw, hh, d, cols):
        L.plate(p, [(cx - hw, cz - hh), (cx + hw, cz - hh), (cx + hw, cz + hh), (cx - hw, cz + hh)], y - d, y - d - 0.1, cols)
    mane = [(x + math.cos(a) * s * (1.0 if i % 2 == 0 else 0.78), z + math.sin(a) * s * (1.0 if i % 2 == 0 else 0.78)) for i, a in enumerate(j * math.pi / 8 for j in range(16))]
    L.plate(p, mane, y, y - 0.1, GOLD, 0.05)
    box(x, z - 0.02 * s, 0.52 * s, 0.56 * s, 0.1, (GOLD[1], GOLD[1], GOLD[0]))
    box(x - 0.34 * s, z + 0.62 * s, 0.17 * s, 0.17 * s, 0.1, GOLD)
    box(x + 0.34 * s, z + 0.62 * s, 0.17 * s, 0.17 * s, 0.1, GOLD)
    box(x - 0.2 * s, z + 0.14 * s, 0.09 * s, 0.07 * s, 0.2, DARK)
    box(x + 0.2 * s, z + 0.14 * s, 0.09 * s, 0.07 * s, 0.2, DARK)
    box(x, z - 0.22 * s, 0.24 * s, 0.17 * s, 0.2, GOLD)
    box(x, z - 0.1 * s, 0.1 * s, 0.07 * s, 0.3, DARK)


def lion_banner(p, x, z0, z1, w, y):
    """Royal blue banner with gold trim, a pointed tail and a gold lion head, on a wall facing -Y at y (local copy; the dwarf landscape banner has hammers)."""
    def shape(i):
        a, tip = w / 2 - i, w * 0.42
        return [(x, z0 + i * 1.3), (x + a, z0 + tip + i * 0.55), (x + a, z1 - i), (x - a, z1 - i), (x - a, z0 + tip + i * 0.55)]
    L.plate(p, shape(0), y, y - 0.16, GOLD, 0.05)
    L.plate(p, shape(0.24), y - 0.1, y - 0.22, ROYAL)
    r = w / 2 + 0.35
    L.plate(p, [(x - r, z1 - 0.2), (x + r, z1 - 0.2), (x + r, z1 + 0.22), (x - r, z1 + 0.22)], y, y - 0.42, GOLD, 0.1)
    lion(p, x, z0 + (z1 - z0) * 0.56, w * 0.32, y - 0.26)


def crown_band(p, x0, x1, z0, z1, y, rng, step=2.0):
    """Carved band: dark recessed panel between two gold strips with gold diamonds (no runes)."""
    L.plate(p, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y + 1.4, y + 0.12, DARK, 0, 1.1)
    for a, b in ((z0, z0 + 0.34), (z1 - 0.34, z1)):
        L.plate(p, [(x0, a), (x1, a), (x1, b), (x0, b)], y + 1.4, y - 0.16, GOLD, 0.09, rng.uniform(0.96, 1.04))
    n = max(1, round((x1 - x0) / step))
    w, zc, r = (x1 - x0) / n, (z0 + z1) / 2, (z1 - z0) / 2 - 0.42
    for i in range(n):
        L.diamond(p, x0 + w * (i + 0.5), zc, r, y + 0.12)
STONE_DK = tri("#6E6B7E")
GLASS = tri("#AACDE1", 1.0, 1.0)   # pale glass tint, documented alpha about 0.4 (Roblox Transparency 0.6)


class HKit:
    def __init__(self):
        self.body, self.neon, self.glass, self.leaves = L.Mesh(), L.Mesh(neon=True), L.Mesh(), {}

    def leaf(self, name, hinge=(0, 0, 0)):
        m = L.Mesh()
        self.leaves[name] = (m, tuple(hinge))
        return m

    def place(self, m):
        self.body.M = self.neon.M = self.glass.M = m


def raw(p, x0, x1, y0, y1, z0, z1, cols, tint=1.0, bottom=True):
    if x1 - x0 < 1e-6 or y1 - y0 < 1e-6 or z1 - z0 < 1e-6:
        return
    bot, top = tn.rect((x0 + x1) / 2, (y0 + y1) / 2, z0, (x1 - x0) / 2, (y1 - y0) / 2), tn.rect((x0 + x1) / 2, (y0 + y1) / 2, z1, (x1 - x0) / 2, (y1 - y0) / 2)
    p.solid(bot, top, cols, tint=tint, caps=True)


def cb(p, x0, x1, y0, y1, z0, z1, cols, c=0.12, tint=1.0):
    L.cbox(p, x0, x1, y0, y1, z0, z1, cols, c, tint)


def prism(p, section, x0, x1, cols, tint=1.0, axis="x"):
    """Convex (y, z) section extruded along x (or (x, z) along y)."""
    if axis == "x":
        a, b = [Vector((x0, y, z)) for y, z in section], [Vector((x1, y, z)) for y, z in section]
    else:
        a, b = [Vector((x, x0, z)) for x, z in section], [Vector((x, x1, z)) for x, z in section]
    p.solid(a, b, cols, tint=tint)


def around(p, x0, x1, y0, y1, z0, z1, hole, cols, tint=1.0):
    hx0, hx1, hz0, hz1 = hole
    raw(p, x0, x1, y0, y1, z0, hz0, cols, tint)
    raw(p, x0, x1, y0, y1, hz1, z1, cols, tint)
    raw(p, x0, hx0, y0, y1, hz0, hz1, cols, tint)
    raw(p, hx1, x1, y0, y1, hz0, hz1, cols, tint)


def rect_o(x0, x1, z0, z1):
    return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]


def ring_h(p, cx, cy, z0, z1, r0, r1, n, cols, tint=1.0, yaw=0.0, caps=True):
    p.solid(tn.ring(cx, cy, z0, r0, r0, n, yaw), tn.ring(cx, cy, z1, r1, r1, n, yaw), cols, tint=tint, caps=caps)


# ------------------------------------------------------------------ walls
def stone_face(k, rng, hole=None, plinth=True, front=True):
    """Outer face (-Y side) of a stone wall bay: plinth, courses, gold string course, cornice. hole = (x0, x1, z0, z1) left open."""
    p = k.body
    zs = [2.4, 4.3, 6.2, 8.1, 10.0, 11.9, 12.7]
    skip = None
    if hole:
        skip = lambda a, b, z0, z1: b > hole[0] - 0.35 and a < hole[1] + 0.35 and z1 > hole[2] - 0.3 and z0 < hole[3] + 0.3 and not (hole[2] < 0.1 and z1 < 2.5)  # noqa: E731
    if plinth:
        pl_skip = hole is not None and hole[2] < 0.1
        for a, b in ((-6, -4.5), (4.5, 6)) if pl_skip else ((-6, -2), (-2, 2), (2, 6)):
            cb(p, a + 0.02, b - 0.02, -1.5, -0.95, 0, 2.4, STONES[4], 0.22, rng.uniform(0.92, 1.04))
    L.ashlar(p, -6, 6, zs, -1.0, -1.2, rng, 2.2, 3.8, skip)
    cb(p, -6, 6, -1.32, -0.95, 12.7, 13.25, GOLD, 0.08)
    cb(p, -6, 6, -1.5, -0.95, 13.25, 14.0, STONES[2], 0.2)


def inner_face(k, rng, hole=None):
    """Inner face (+Y): plain big blocks and a wood skirting; built mirrored."""
    p = k.body
    old = p.M
    p.M = L.turn(180)
    zs = [0.9, 3.8, 6.8, 9.8, 12.8]
    skip = None
    if hole:
        skip = lambda a, b, z0, z1: b > hole[0] - 0.2 and a < hole[1] + 0.2 and z1 > hole[2] - 0.2 and z0 < hole[3] + 0.2  # noqa: E731
    L.ashlar(p, -6, 6, zs, -1.0, -1.12, rng, 3.0, 5.0, skip, rough=0.05)
    for a, b in ((-6, hole[0]), (hole[1], 6)) if hole and hole[2] < 0.1 else ((-6, 6),):
        cb(p, a, b, -1.0, -1.25, 0, 0.9, DWOOD, 0.06)
    cb(p, -6, 6, -1.0, -1.2, 12.8, 14.0, WOOD[1], 0.06)
    p.M = old


def window_unit(k, rng, x=0.0, z0=4.6, w=5.2, h=5.8, timber=False):
    """Recessed lattice window: reveal lining, see-through glass pane (own mesh _Glass, pale tint, alpha about 0.4) in the middle of the wall, iron bars in front, gold sill, stone surround."""
    p, g = k.body, k.glass
    a = w / 2
    for sgn in (-1, 1):
        raw(p, x + sgn * a - (0.0 if sgn > 0 else 0.0), x + sgn * a + sgn * 0.0, -1.0, 1.0, z0, z0 + h, STONES[3])
    raw(p, x - a, x + a, -1.0, 1.0, z0 - 0.15, z0, WOOD[0] if timber else STONES[3])
    raw(p, x - a, x + a, -1.0, 1.0, z0 + h, z0 + h + 0.15, STONES[3])
    pane = [(x - a, z0), (x + a, z0), (x + a, z0 + h), (x - a, z0 + h)]
    L.plate(g, pane, 0.03, -0.03, GLASS, 0.0)
    for gx in (-a / 3, a / 3):                                 # bars, both sides of the pane
        raw(p, x + gx - 0.1, x + gx + 0.1, -0.35, -0.1, z0, z0 + h, IRON)
    raw(p, x - a, x + a, -0.35, -0.1, z0 + h * 0.5 - 0.1, z0 + h * 0.5 + 0.1, IRON)
    raw(p, x - a, x + a, 0.1, 0.3, z0 + h * 0.5 - 0.1, z0 + h * 0.5 + 0.1, IRON)
    s = 1.0
    for side in (-1, 1):                                       # stone surround proud of the face (outside) and sill
        pass
    cb(p, x - a - 0.8, x - a, -1.5, -1.0, z0 - 0.3, z0 + h + 0.7, PALE, 0.14)
    cb(p, x + a, x + a + 0.8, -1.5, -1.0, z0 - 0.3, z0 + h + 0.7, PALE, 0.14)
    cb(p, x - a - 0.8, x + a + 0.8, -1.5, -1.0, z0 + h, z0 + h + 0.7, PALE, 0.14)
    cb(p, x - a - 1.1, x + a + 1.1, -1.75, -1.0, z0 - 0.6, z0 - 0.15, GOLD, 0.1)
    cb(p, x - a - 0.5, x + a + 0.5, 0.95, 1.5, z0 - 0.3, z0 - 0.05, WOOD[2], 0.06)
    return s


def build_wall_stone(rng, window=False, door=False):
    k = HKit()
    p = k.body
    if door:
        hole = (-4.5, 4.5, 0.0, 12.6)
        around(p, -6, 6, -1, 1, 0, 14, hole, DARK)
        raw(p, -4.5, 4.5, -1, 1, 0, 0.6, STONES[4])                                  # threshold
        stone_face(k, rng, hole)
        inner_face(k, rng, hole)
        cb(p, -4.9, 4.9, -1.5, -0.95, 12.6, 13.25, STONES[2], 0.15)                  # lintel block
        L.diamond(p, 0, 13.0, 0.3, -1.5)
        for s in (-1, 1):
            cb(p, s * 4.5 - (0.35 if s < 0 else 0), s * 4.5 + (0.35 if s > 0 else 0), -1.4, -0.95, 0.6, 12.6, GOLD, 0.06)
            cb(p, s * 5.3 - 0.4, s * 5.3 + 0.4, -1.5, -0.95, 3.0, 3.6, GOLD, 0.06)
        crown_band(p, -4.0, 4.0, 13.3, 13.9, -1.45, rng, 2.0)
    elif window:
        hole = (-2.6, 2.6, 4.6, 10.4)
        around(p, -6, 6, -1, 1, 0, 14, hole, DARK)
        stone_face(k, rng, (-4.1, 4.1, 4.0, 11.0))
        inner_face(k, rng, (-3.1, 3.1, 4.3, 10.7))
        window_unit(k, rng, 0.0, 4.6, 5.2, 5.8)
        L.lantern  # unused
    else:
        raw(p, -6, 6, -1, 1, 0, 14, DARK)
        stone_face(k, rng)
        inner_face(k, rng)
        L.diamond(p, 0, 7.6, 1.2, -1.2)
        L.stroke(p, (-4.5, 7.6), (-2.2, 7.6), -1.2, 0.35, GOLD, 0.1)
        L.stroke(p, (2.2, 7.6), (4.5, 7.6), -1.2, 0.35, GOLD, 0.1)
    return k


def timber_face(k, rng, hole=None, inner=False):
    p = k.body
    old = p.M
    if inner:
        p.M = L.turn(180)
    y = -1.0
    pan = [(-5.5, 0.9, 6.5, 13.2)]
    panels = [(-5.2, -0.4, 0.8, 6.6), (0.4, 5.2, 0.8, 6.6), (-5.2, -0.4, 7.2, 13.2), (0.4, 5.2, 7.2, 13.2)]
    for a, b, z0, z1 in panels:
        if hole and b > hole[0] and a < hole[1] and z1 > hole[2] and z0 < hole[3]:
            continue
        L.plate(p, rect_o(a, b, z0, z1), y, y - 0.12, PLASTER if not inner else PLASTER2, 0.05, rng.uniform(0.95, 1.05))
    f = 0.28 if not inner else 0.2
    for a, b in ((-6, -5.2), (-0.4, 0.4), (5.2, 6)):                                   # posts (the centre post stops short of a window hole)
        segs = [(0.6, 13.4)]
        if hole and b > hole[0] and a < hole[1]:
            segs = [(0.6, hole[2]), (hole[3], 13.4)]
        for za, zb in segs:
            cb(p, a, b, y - f, y, za, zb, DWOOD, 0.05)
    cb(p, -6, 6, y - f, y, 0, 0.8, STONES[4], 0.08)                                    # sill
    if hole and hole[2] < 7.2 and hole[3] > 6.6:                                         # mid rail leaves the window open
        cb(p, -6, hole[0], y - f, y, 6.6, 7.2, DWOOD, 0.05)
        cb(p, hole[1], 6, y - f, y, 6.6, 7.2, DWOOD, 0.05)
    else:
        cb(p, -6, 6, y - f, y, 6.6, 7.2, DWOOD, 0.05)
    cb(p, -6, 6, y - f - 0.1, y, 13.2, 14.0, DWOOD, 0.06)
    if not hole:
        for sx in (-1, 1):                                                              # braces
            L.beam(p, (sx * 5.2, y - f * 0.5, 0.9), (sx * 0.5, y - f * 0.5, 6.5), 0.45, f, DWOOD, 1.0)
            L.beam(p, (sx * 0.5, y - f * 0.5, 7.3), (sx * 5.2, y - f * 0.5, 13.1), 0.45, f, DWOOD, 1.0)
    for x in (-5.6, 0.0, 5.6):
        for z in (3.0, 10.0):
            if hole and hole[0] - 0.2 < x < hole[1] + 0.2 and hole[2] - 0.2 < z < hole[3] + 0.2:
                continue
            raw(p, x - 0.18, x + 0.18, y - f - 0.12, y - f, z - 0.18, z + 0.18, GOLD)
    p.M = old


def build_wall_timber(rng, window=False):
    k = HKit()
    p = k.body
    if window:
        hole = (-2.6, 2.6, 4.6, 10.4)
        around(p, -6, 6, -1, 1, 0, 14, hole, PLASTER2)
        timber_face(k, rng, (-3.6, 3.6, 3.8, 11.2))
        timber_face(k, rng, (-3.6, 3.6, 3.8, 11.2), inner=True)
        window_unit(k, rng, 0.0, 4.6, 5.2, 5.8, timber=True)
        for s in (-1, 1):                                                               # open shutters
            L.plate(p, rect_o(s * 2.9, s * 4.2, 4.6, 10.4), -1.0, -1.16, WOOD[0], 0.05)
            for z in (5.5, 9.5):
                raw(p, s * 2.9, s * 4.2, -1.3, -1.16, z - 0.15, z + 0.15, IRON)
    else:
        raw(p, -6, 6, -1, 1, 0, 14, PLASTER2)
        timber_face(k, rng)
        timber_face(k, rng, inner=True)
    return k


def build_corner_post(rng):
    k = HKit()
    p = k.body
    zs = [0, 2.2, 4.4, 6.6, 8.8, 11.0, 12.9]
    for i, (a, b) in enumerate(zip(zs, zs[1:])):
        w = 1.4 + (0.0 if i % 2 else 0.06)
        cb(p, -w, w, -w, w, a + 0.02, b - 0.02, STONES[i % 5], 0.15, rng.uniform(0.94, 1.06))
    cb(p, -1.5, 1.5, -1.5, 1.5, 6.4, 6.9, GOLD, 0.08)
    cb(p, -1.55, 1.55, -1.55, 1.55, 12.9, 14.0, STONES[2], 0.2)
    cb(p, -1.3, 1.3, -1.3, 1.3, 0, 0.5, STONES[4], 0.1)
    return k


def boards(p, x0, x1, y0, y1, z0, ztop, rng, w=1.5):
    raw(p, x0, x1, y0, y1, z0, ztop - 0.1, DWOOD)
    n = max(1, round((x1 - x0) / w))
    d = (x1 - x0) / n
    for i in range(n):
        raw(p, x0 + i * d + 0.04, x0 + (i + 1) * d - 0.04, y0, y1, ztop - 0.12, ztop, WOOD[(i + int(x0 * 3)) % 3], rng.uniform(0.92, 1.06))
        for y in (y0 + 0.6, y1 - 0.6):
            raw(p, x0 + i * d + d / 2 - 0.1, x0 + i * d + d / 2 + 0.1, y - 0.1, y + 0.1, ztop - 0.02, ztop + 0.03, IRON)


def build_floor(rng):
    k = HKit()
    boards(k.body, -6, 6, -6, 6, 0, 0.6, rng)
    cb(k.body, -6, 6, -6, -5.7, 0.3, 0.6, STONES[4], 0.05)
    return k


def rail(p, x0, x1, y, z, h=LAY.RAIL_H, axis="x"):
    """Iron guard rail with posts, gold caps; along x at y, or along y at x."""
    n = max(2, round(abs(x1 - x0) / 2.4) + 1)
    for i in range(n):
        t = x0 + (x1 - x0) * i / (n - 1)
        (cb(p, t - 0.2, t + 0.2, y - 0.2, y + 0.2, z, z + h, IRON, 0.05) if axis == "x" else cb(p, y - 0.2, y + 0.2, t - 0.2, t + 0.2, z, z + h, IRON, 0.05))
        (raw(p, t - 0.28, t + 0.28, y - 0.28, y + 0.28, z + h, z + h + 0.25, GOLD) if axis == "x" else raw(p, y - 0.28, y + 0.28, t - 0.28, t + 0.28, z + h, z + h + 0.25, GOLD))
    if axis == "x":
        raw(p, x0, x1, y - 0.15, y + 0.15, z + h - 0.5, z + h - 0.2, IRON)
        raw(p, x0, x1, y - 0.15, y + 0.15, z + h * 0.45, z + h * 0.45 + 0.25, IRON)
    else:
        raw(p, y - 0.15, y + 0.15, x0, x1, z + h - 0.5, z + h - 0.2, IRON)
        raw(p, y - 0.15, y + 0.15, x0, x1, z + h * 0.45, z + h * 0.45 + 0.25, IRON)


def build_floor_stairwell(rng):
    k = HKit()
    p, F, hy0, hy1 = k.body, LAY.FLOOR, LAY.STAIR["y0"], LAY.STAIR["y1"]
    for x0, x1, y0, y1 in ((-12, LAY.HX0, -6, 6), (LAY.HX1, 12, -6, 6), (LAY.HX0, LAY.HX1, -6, hy0), (LAY.HX0, LAY.HX1, hy1, 6)):
        boards(p, x0, x1, y0, y1, 0, F, rng)
    rail(p, LAY.HX0, LAY.HX1, hy0 - 0.35, F)
    rail(p, hy0 - 0.35, hy1, LAY.HX0 - 0.25, F, axis="y")
    return k


def build_stair(rng):
    k = HKit()
    p, F = k.body, LAY.FLOOR
    n = 14
    x0, run, y0, y1 = LAY.RAMP_X0, LAY.STAIR["run"], LAY.STAIR["y0"], LAY.STAIR["y1"]
    for i in range(n):
        a, b = x0 + run * i / n, x0 + run * (i + 1) / n
        top = F + (i + 1) * LAY.STAIR["rise"] / n
        cb(p, a, b + 0.02, y0 + 0.5, y1, 0, top, STONES[i % 5], 0.1, rng.uniform(0.94, 1.06), )
        raw(p, a - 0.1, a + 0.35, y0 + 0.4, y1, top - 0.28, top, GOLD)
    cb(p, x0 + run, LAY.STAIR_LEN / 2, y0, y1, 0, LAY.STOREY, STONES[2], 0.15)
    raw(p, x0 + run, LAY.STAIR_LEN / 2, y0 - 0.02, y0, 12.0, 13.2, GOLD)
    for i in range(n // 2):                                                              # stringer on the open side
        a, b = x0 + run * 2 * i / n, x0 + run * (2 * i + 2) / n
        cb(p, a, b + 0.02, y0, y0 + 0.5, 0, F + (2 * i + 2) * LAY.STAIR["rise"] / n, STONES[(i + 2) % 5], 0.1)
    for i in range(0, n + 1, 2):                                                         # rail posts and hand rail
        x = x0 + run * i / n
        z = LAY.ramp_z(x)
        raw(p, x - 0.2, x + 0.2, y0 + 0.05, y0 + 0.45, z, z + 3.6, IRON)
        raw(p, x - 0.28, x + 0.28, y0, y0 + 0.5, z + 3.6, z + 3.85, GOLD)
    L.beam(p, (x0, y0 + 0.25, LAY.ramp_z(x0) + 3.5), (x0 + run, y0 + 0.25, LAY.STAIR["rise"] + F + 3.5), 0.35, 0.3, IRON)
    L.beam(p, (x0, y0 + 0.25, LAY.ramp_z(x0) + 1.8), (x0 + run, y0 + 0.25, LAY.STAIR["rise"] + F + 1.8), 0.25, 0.25, IRON)
    cb(p, x0 - 4.0, x0, y0 + 0.5, y1, 0.6, 0.75, STONES[4], 0.05)                       # landing slab at the foot
    return k


def partition_face(p, rng, door, yy):
    t = LAY.PART_T / 2
    xs = [(-6, -4.5), (4.5, 6)] if door else [(-6, 6)]
    for a, b in xs:
        L.plate(p, rect_o(a + 0.2, b - 0.2, 0.9, 12.9), yy, yy - 0.1 * (1 if yy < 0 else -1), PLASTER, 0.04, rng.uniform(0.95, 1.05))


def build_partition(rng, door=False):
    k = HKit()
    p, t = k.body, LAY.PART_T / 2
    if door:
        around(p, -6, 6, -t, t, 0, 14, (-4.5, 4.5, 0, 12.6), PLASTER2)
        raw(p, -4.5, 4.5, -t, t, 0, 0.6, STONES[4])
    else:
        raw(p, -6, 6, -t, t, 0, 14, PLASTER2)
    for side in (-1, 1):
        y = side * t
        d = side * 0.18
        spans = [(-6, -4.5), (4.5, 6)] if door else [(-6, 6)]
        for a, b in spans:
            cb(p, a, b, min(y, y + d), max(y, y + d), 0, 0.9, DWOOD, 0.04)                 # skirting
            for i in range(int((b - a) / 3.0) + 1):
                x = min(max(a + i * (b - a) / max(1, int((b - a) / 3.0)), a + 0.35), b - 0.35)
                if a - 1e-6 <= x <= b + 1e-6:
                    cb(p, x - 0.3, x + 0.3, min(y, y + d), max(y, y + d), 0.9, 13.2, DWOOD, 0.04)
            for z in (0.9, 6.8):
                cb(p, a, b, min(y, y + d), max(y, y + d), z, z + 0.5, DWOOD, 0.04)
        cb(p, -6, 6, min(y, y + d * 1.4), max(y, y + d * 1.4), 13.2, 14.0, DWOOD, 0.06)
        if door:
            cb(p, -4.9, 4.9, min(y, y + d * 1.5), max(y, y + d * 1.5), 12.6, 13.2, DWOOD, 0.08)
            for x in (-3.6, -1.2, 1.2, 3.6):
                raw(p, x - 0.2, x + 0.2, min(y + d * 1.5, y + d * 1.9), max(y + d * 1.5, y + d * 1.9), 12.8, 13.1, GOLD)
        for x in (-5.0, 0.0, 5.0):
            if not (door and abs(x) < 4.5):
                raw(p, x - 0.2, x + 0.2, min(y + d, y + d * 2.1), max(y + d, y + d * 2.1), 3.8, 4.2, GOLD)
    return k


def build_door_leaf(rng):
    k = HKit()
    p = k.leaf("Leaf")
    w, h, t = LAY.LEAF_W, LAY.LEAF_H, LAY.LEAF_T / 2
    n = 5
    for i in range(n):
        a, b = 0.35 + (w - 0.35) * i / n, 0.35 + (w - 0.35) * (i + 1) / n
        cb(p, a + 0.02, b - 0.02, -t, t, 0.05, h - 0.05, WOOD[i % 3], 0.07, rng.uniform(0.94, 1.06))
    ring_h(p, 0, 0, 0.0, h, 0.25, 0.25, 6, IRON, caps=True)
    for z in (1.4, 5.7, 10.2):                                                          # straps with studs
        cb(p, 0.3, w, -t - 0.04, t + 0.04, z, z + 0.7, IRON, 0.03)
        for x in [1.4 + 0.7 * i for i in range(int((w - 1.4) / 0.7))]:
            for s in (-1, 1):
                a, b = s * (t + 0.04), s * (t + 0.08)
                raw(p, x - 0.13, x + 0.13, min(a, b), max(a, b), z + 0.22, z + 0.48, GOLD)
    cb(p, 0.3, w, -t - 0.05, t + 0.05, h - 0.9, h - 0.05, DWOOD, 0.08)
    for s in (-1, 1):
        y = s * (t + 0.04)
        raw(p, w - 1.3, w - 0.5, min(y, y + s * 0.1), max(y, y + s * 0.1), 5.4, 6.2, GOLD)
        raw(p, w - 1.15, w - 0.65, min(y + s * 0.08, y + s * 0.26), max(y + s * 0.08, y + s * 0.26), 4.2, 5.4, IRON)
    return k


def build_gable(rng):
    k = HKit()
    p, H = k.body, LAY.RISE
    tri_o = [(-12, 0), (12, 0), (0, H)]
    raw_tri = [Vector((x, y, z)) for y in (-1.0, 1.0) for x, z in tri_o]
    p.solid(raw_tri[:3], raw_tri[3:], STONES[3], tint=0.9)
    lim = lambda a, b, z0, z1: z1 > H * (1 - max(abs(a), abs(b)) / 12) + 0.15  # noqa: E731
    L.ashlar(p, -12, 12, [0.0, 1.8, 3.6, 5.4, 7.2, 9.0], -1.0, -1.18, rng, 2.4, 4.2, lim)
    old = p.M
    p.M = L.turn(180)
    L.ashlar(p, -12, 12, [0.0, 2.4, 4.8, 7.2, 9.0], -1.0, -1.1, rng, 3.0, 5.0, lim, rough=0.04)
    p.M = old
    for s in (-1, 1):                                                                    # timber frame on the outside
        L.beam(p, (s * 11.6, -1.3, 0.3), (s * 0.4, -1.3, H - 0.8), 0.5, 0.4, DWOOD)
    L.beam(p, (-11.0, -1.3, 0.6), (11.0, -1.3, 0.6), 0.5, 0.4, DWOOD)
    L.beam(p, (0, -1.3, 0.6), (0, -1.3, H - 0.9), 0.5, 0.4, DWOOD)
    L.diamond(p, 0, 2.9, 1.5, -1.2)
    L.plate(p, [(math.cos(a) * 1.55, 5.2 + math.sin(a) * 1.55) for a in [i * math.pi / 4 for i in range(8)]], -0.95, -1.3, GOLD, 0.1)
    L.plate(p, [(math.cos(a) * 1.0, 5.2 + math.sin(a) * 1.0) for a in [i * math.pi / 4 for i in range(8)]], -0.95, -1.36, DARK, 0.05)   # solid masonry behind: a dark ornament, not glass, not glowing
    return k


def slate_tiles(p, section0, y_a, y_b, x0, x1, rng, rows=None):
    """Staggered slate tiles on the roof plane: eave point (y_a, z_a) to ridge (y_b, z_b)."""
    (ya, za), (yb, zb) = section0
    d = Vector((0, yb - ya, zb - za))
    ln = d.length
    n = rows or int(ln / 2.0)
    rot = d.to_track_quat("Y", "Z").to_matrix()
    nrm = rot @ Vector((0, 0, 1))
    for r in range(n):
        s0, s1 = ln * r / n, ln * (r + 1) / n + 0.25
        mid = Vector((0, ya, za)) + d.normalized() * ((s0 + s1) / 2)
        off = 0.0 if r % 2 else 1.0
        wt = 2.0
        cnt = int((x1 - x0) / wt)
        for i in range(cnt):
            cx = x0 + wt * (i + 0.5) + (off - 0.5) * 0.0
            c = mid + Vector((cx, 0, 0)) + nrm * (0.12 + 0.04 * (r % 2))
            tn.obox(p, c, (wt / 2 - 0.05, (s1 - s0) / 2, 0.14), rot, SLATES[(i + r * 3) % 4], tint=rng.uniform(0.94, 1.06))


def build_roof(rng):
    k = HKit()
    p, R, T, E = k.body, LAY.RISE, LAY.ROOF_T, LAY.EAVE
    u = lambda y: R * (1 + y / 12.0)  # noqa: E731
    sec = [(-E, u(-E)), (0, R), (0, R + T), (-E, u(-E) + T)]
    prism(p, sec, -6, 6, DARK)
    slate_tiles(p, ((-E, u(-E) + T), (-0.3, R + T - 0.2)), 0, 0, -6, 6, rng)
    raw(p, -6, 6, -E - 0.1, -E + 0.35, u(-E) + T - 0.05, u(-E) + T + 0.4, GOLD)                 # eave trim
    prism(p, [(-0.9, R + T - 0.3), (0, R + T - 0.3), (0, R + T + 0.55), (-0.5, R + T + 0.6)], -6, 6, GOLD)
    for i in range(5):                                                                    # rafters seen from inside
        x = -5.0 + i * 2.5
        L.beam(p, (x, -E + 0.3, u(-E) - 0.2), (x, -0.2, R - 0.2), 0.45, 0.45, DWOOD)
    return k


def build_chimney(rng):
    k = HKit()
    p = k.body
    cb(p, -1.9, 1.9, -1.9, 1.9, 0, 0.8, STONES[4], 0.15)
    for i, side in enumerate((0, 90, 180, 270)):
        p.M = L.turn(side)
        L.ashlar(p, -1.7, 1.7, [0.8, 2.6, 4.4, 6.2, 8.0, 9.4], -1.62, -1.9, rng, 1.6, 3.4, rough=0.1)
    p.M = Matrix.Identity(4)
    raw(p, -1.5, 1.5, -1.5, 1.5, 0.8, 9.4, STONES[3])
    cb(p, -1.95, 1.95, -1.95, 1.95, 6.6, 7.1, GOLD, 0.08)
    cb(p, -2.1, 2.1, -2.1, 2.1, 9.4, 10.2, STONES[2], 0.15)
    raw(p, -1.3, 1.3, -1.3, 1.3, 10.2, 10.3, SOOT)
    for s in (-1, 1):
        raw(p, s * 1.55 - 0.2, s * 1.55 + 0.2, -1.6, 1.6, 10.2, 11.0, SHELL)
        raw(p, -1.6, 1.6, s * 1.55 - 0.2, s * 1.55 + 0.2, 10.2, 11.0, SHELL)
    return k


def build_porch(rng):
    k = HKit()
    p, pz = k.body, 13.0
    cb(p, -6, 6, -7.5, -5.2, 0, 0.3, STONES[4], 0.1)
    cb(p, -6, 6, -5.2, -0.9, 0, 0.6, STONES[2], 0.12)
    cb(p, -6.1, 6.1, -5.25, -5.0, 0.55, 0.62, GOLD, 0.03)
    for sx in (-1, 1):
        x = sx * 5.4
        cb(p, x - 0.5, x + 0.5, -6.0, -5.0, 0.6, 1.4, STONES[4], 0.12)
        cb(p, x - 0.42, x + 0.42, -5.92, -5.08, 1.4, pz - 1.4, WOOD[sx], 0.1)
        cb(p, x - 0.55, x + 0.55, -6.05, -4.95, 6.0, 6.3, GOLD, 0.05)
        cb(p, x - 0.6, x + 0.6, -6.1, -4.9, pz - 1.4, pz - 1.0, GOLD, 0.08)
        L.beam(p, (x, -5.6, pz - 3.2), (x - sx * 2.0, -5.6, pz - 1.0), 0.5, 0.45, DWOOD)
    raw(p, -6.2, 6.2, -6.2, -4.8, pz - 1.0, pz - 0.2, DWOOD)
    sec = [(-7.4, pz - 0.2), (-1, pz + 1.6), (-1, pz + 2.0), (-7.4, pz + 0.2)]
    sec = [(-7.4, pz - 0.2), (-1, pz + 1.6), (-1, pz + 1.7), (-7.4, pz + 0.1)]
    prism(p, [(-7.4, pz - 1.6), (-1, pz + 0.2), (-1, pz + 1.6), (-7.4, pz - 0.2)], -6.4, 6.4, DARK)
    slate_tiles(p, ((-7.4, pz - 0.2), (-1.1, pz + 1.55)), 0, 0, -6.4, 6.4, rng, rows=3)
    raw(p, -6.5, 6.5, -7.6, -7.25, pz - 1.7, pz - 0.0, GOLD)
    for sx in (-1, 1):
        lion_banner(p, sx * 5.45, 3.0, 10.0, 2.0, -6.3)
    k.neon.faces  # lanterns hang from the beam
    for sx in (-1, 1):
        x, y, z = sx * 2.9, -4.2, pz - 3.8
        raw(p, x - 0.06, x + 0.06, y - 0.06, y + 0.06, z + 1.4, pz - 1.0, IRON)
        raw(k.neon, x - 0.4, x + 0.4, y - 0.4, y + 0.4, z, z + 1.3, (AMBER, FLAME, EMBER))
        raw(p, x - 0.55, x + 0.55, y - 0.55, y + 0.55, z - 0.2, z, GOLD)
        raw(p, x - 0.55, x + 0.55, y - 0.55, y + 0.55, z + 1.3, z + 1.5, GOLD)
    return k
