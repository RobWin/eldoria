"""Builders of the seven Crown props (env-crown-prop-*), second visual round: rounder toy shapes (large chamfers), shapes matched to the owner's
private design sheet crops (style reference only, nothing copied). Blender-embedded Python only. Each builder returns (meshes, info) for crown_props.build.
Units: studs, z up, floor z = 0, pivot middle of the footprint, front = -Y.
"""
from __future__ import annotations

import math
import random

from mathutils import Vector

from crown_props_geo import CP, Rx, Ry, Rz, Tr, V, bb, blob, cloth, jit, rev  # noqa: F401

Y_ = V((0, 1, 0))


# ================================================================ bed
def make_bed():
    rng = random.Random(21)
    p = CP("bed", seed=21)
    for sx in (-1, 1):
        xa, xb = (1.6, 2.3) if sx > 0 else (-2.3, -1.6)
        for y0, y1, h in ((3.3, 4.0, 2.65), (-4.0, -3.3, 1.85)):
            bb(p, xa, xb, y0, y1, 0, h, "cp wood", 0.16, jit(rng, 0.92, 1.0))                                           # square posts
            bb(p, xa, xb, y0, y1, h - 0.02, h + 0.35, "cp wood light", 0.16)                                            # square caps, flush with the post
        bb(p, xa, xb - 0.1 if sx > 0 else xa + 0.1, -3.4, 3.4, 0.25, 1.45, "cp wood light", 0.14, jit(rng, 0.97, 1.03))  # deep side boards
    bb(p, -1.62, 1.62, -3.4, 3.4, 0.25, 1.0, "cp wood dark", 0.1)                                                      # closed underside
    for z0, z1 in ((0.25, 1.35), (1.38, 2.03), (2.06, 2.58)):                                                           # head board: three planks
        bb(p, -1.64, 1.64, 3.45, 3.88, z0, z1, "cp wood dark" if z0 > 1.4 else "cp wood", 0.14, jit(rng, 0.95, 1.03))
    for z0, z1 in ((0.25, 1.2), (1.23, 1.73)):                                                                          # foot board: two planks
        bb(p, -1.64, 1.64, -3.88, -3.45, z0, z1, "cp wood", 0.14, jit(rng, 0.95, 1.03))
    bb(p, -1.58, 1.58, -3.42, 3.32, 0.95, 1.8, "cp linen", 0.34)                                                       # mattress
    bb(p, -1.25, 1.25, -3.3, 1.35, 1.72, 2.12, "cp blue", 0.19)                                                        # narrower blanket: the white mattress edge shows
    bb(p, -1.25, 1.25, 1.25, 2.3, 1.72, 2.1, "cp linen", 0.17)                                                         # white sheet fold
    blob(p, 0, 2.75, 2.28, 1.3, 0.78, 0.3, "cp linen", 14, 6, m=Rx(-6))                                                # flat pillow
    return [p], dict(col=[("frame", (4.6, 7.4, 2.1), (0, -0.1, 1.05)), ("head", (4.6, 0.8, 3.0), (0, 3.65, 1.5)), ("foot", (4.6, 0.8, 2.2), (0, -3.65, 1.1))],
                     note="three Box proxies: frame with mattress (4.6 x 7.4 x 2.1), head board with posts (4.6 x 0.8 x 3.0) and foot board with posts (4.6 x 0.8 x 2.2); pillow and blanket are not separate")


# ================================================================ table
def make_table():
    rng = random.Random(22)
    p = CP("table", seed=22)
    bb(p, -3.0, 3.0, -2.0, 2.0, 2.6, 3.2, "cp wood light", 0.24, jit(rng, 0.98, 1.03))                                 # top slab
    for sx in (-1, 1):
        for sy in (-1, 1):
            bb(p, sx * 2.3 - 0.3, sx * 2.3 + 0.3, sy * 1.3 - 0.3, sy * 1.3 + 0.3, 0, 2.65, "cp wood", 0.16, jit(rng, 0.9, 0.97))
    for sy in (-1, 1):                                                                                                 # aprons
        bb(p, -2.0, 2.0, sy * 1.3 - 0.12, sy * 1.3 + 0.12, 2.0, 2.62, "cp wood dark", 0.08)
    for sx in (-1, 1):
        bb(p, sx * 2.3 - 0.12, sx * 2.3 + 0.12, -1.0, 1.0, 2.0, 2.62, "cp wood dark", 0.08)
    col = [("top", (6.0, 4.0, 0.6), (0, 0, 2.9))] + [(f"leg {i}", (0.6, 0.6, 2.65), (sx * 2.3, sy * 1.3, 1.325)) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)))]
    return [p], dict(col=col, note="Box per body part: the top (6 x 4 x 0.6) and four leg boxes (0.6 x 0.6 x 2.65); the aprons do not collide")


# ================================================================ chair
def make_chair():
    rng = random.Random(23)
    p = CP("chair", seed=23)
    bb(p, -1.1, 1.1, -1.1, 1.1, 1.85, 2.3, "cp wood light", 0.17, jit(rng, 0.98, 1.03))                                # thin seat
    for sx in (-1, 1):
        bb(p, sx * 0.8 - 0.2, sx * 0.8 + 0.2, -0.85 - 0.2, -0.85 + 0.2, 0, 1.9, "cp wood", 0.1, jit(rng, 0.9, 0.97))      # front legs
        bb(p, sx * 0.8 - 0.2, sx * 0.8 + 0.2, 0.85 - 0.2, 0.85 + 0.2, 0, 4.0, "cp wood", 0.1, jit(rng, 0.9, 0.97))       # back posts
        bb(p, sx * 0.8 - 0.1, sx * 0.8 + 0.1, -0.7, 0.7, 0.8, 1.2, "cp wood dark", 0.05)                                 # side stretchers
    bb(p, -1.1, 1.1, 0.64, 1.06, 3.4, 4.4, "cp wood light", 0.2, jit(rng, 0.97, 1.03))                                  # broad top board, gap below
    return [p], dict(col=[("seat and legs", (2.2, 2.2, 2.3), (0, 0, 1.15)), ("back", (2.2, 0.45, 2.1), (0, 0.85, 3.35))],
                     note="two Box proxies: seat with legs (2.2 x 2.2 x 2.3) and the back rest (2.2 x 0.45 x 2.1, the gap below the top board is filled)")


# ================================================================ barrel
def make_barrel():
    rng = random.Random(24)
    p = CP("barrel", seed=24)
    H = 3.14

    def rad(z):
        return 1.0 + 0.40 * max(0.0, math.sin(math.pi * z / H)) ** 1.15
    zs = [H * i / 12 for i in range(13)]
    n = 64
    tints = []
    for _ in range(16):                                                                                               # 16 staves of 4 facets, the 4th one a dark seam
        t = jit(rng, 0.96, 1.05)
        tints += [t, t, t, (0.55, 0.52, 0.5)]
    rev(p, [(0.0, 0.0)] + [(rad(z), z) for z in zs], n, "cp wood", tints=tints)
    rev(p, [(rad(H), H), (0.9, H), (0.9, 2.85), (0.0, 2.85)], 32, "cp wood light", tint=(0.9, 0.9, 0.9))              # rim, inside wall, lid
    for z0, z1 in ((0.42, 0.6), (2.5, 2.68)):                                                                         # two thin hoops (sheet: about 1/3 of the old height)
        zz = [z0 + (z1 - z0) * i / 3 for i in range(4)]
        outer = [(rad(z) + 0.07 - 0.03 * abs(z - (z0 + z1) / 2) / 0.09, z) for z in zz]
        inner = [(rad(z) - 0.05, z) for z in reversed(zz)]
        rev(p, outer + inner, 24, "cp iron", closed=True)
    pts = [Vector((rad(z) * math.cos(2 * math.pi * k / 16), rad(z) * math.sin(2 * math.pi * k / 16), z)) for z in (0.0, H / 2, H) for k in range(16)]
    return [p], dict(hull=[("body", pts)], note="one Hull proxy (convex bulge, 16-gon rings at z 0, 1.57 and 3.14)")


# ================================================================ fireplace
def make_fireplace():
    rng = random.Random(25)
    st = CP("stone", seed=25)
    ch = CP("stone-chimney", seed=26)
    fire = CP("fire", seed=27)
    glow = CP("fire-glow", glow="amber", seed=28)
    z0 = 0.7

    def blk(q, a, b, ya, yb, za, zb, cell, c=0.17, top=None):
        k = rng.uniform(0.95, 1.05)
        bb(q, a, b, ya, yb, za, zb, cell, c, (k, k, k * 0.99), top=top)
    for a, b in ((-3.5, -1.15), (-1.15, 1.2), (1.2, 3.5)):                                                            # wide plinth
        blk(st, a + 0.02, b - 0.02, -1.3, 1.3, 0, z0, "cp stone", 0.22, "cp stone light")
    for sx in (-1, 1):                                                                                                # two flush pillars
        a, b = (1.7, 3.0) if sx > 0 else (-3.0, -1.7)
        for k, (za, zb) in enumerate(((z0, 2.0), (2.0, 3.3), (3.3, 4.6))):
            blk(st, a, b, -1.0, 1.0, za + 0.02, zb - 0.02, "cp stone light" if (k + sx) % 2 else "cp stone", 0.2)
    hw, rise, zs = 1.7, 0.8, 2.75
    Rr = (hw * hw + rise * rise) / (2 * rise)
    zc = zs + rise - Rr
    a_l, a_r = math.atan2(zs - zc, -hw), math.atan2(zs - zc, hw)
    arcp = [(Rr * math.cos(t), zc + Rr * math.sin(t)) for t in [a_l + (a_r - a_l) * i / 10 for i in range(11)]]
    arcp = [(-q[0], q[1]) if False else q for q in arcp]
    fill = [(-hw, zs)] + sorted(arcp, key=lambda q: q[0])[1:-1] + [(hw, zs), (hw, 4.6), (-hw, 4.6)]
    ths = [a_l + (a_r - a_l) * i / 10 for i in range(11)]
    inn = sorted(((Rr * math.cos(t), zc + Rr * math.sin(t)) for t in ths), key=lambda q: q[0])
    ring = inn + [((Rr + 0.55) * math.cos(t), zc + (Rr + 0.55) * math.sin(t)) for t in sorted(ths, key=lambda t: -math.cos(t))]
    st.extrude(ring, -1.2, 1.0, "cp stone light")                                                                     # one continuous solid arch ring, 0.2 proud of the fill
    st.extrude(fill, -1.0, -0.7, "cp stone")                                                                          # stone front over the arch
    st.extrude(fill, -0.7, 1.0, "cp hearth in")                                                                       # warm inner arch
    # (no extra blocks over the fill: they left dark slits under the mantel)
    # blk(st, -1.7, 0.0, -1.0, 1.0, 4.1, 4.62, "cp stone light", 0.1)
    # blk(st, 0.0, 1.7, -1.0, 1.0, 4.1, 4.62, "cp stone", 0.1)
    bb(st, -1.7, 1.7, 0.5, 1.0, z0, 3.5, "cp hearth in", 0.08, jit(rng, 0.9, 1.0))                                     # warm back wall
    for sx in (-1, 1):
        bb(st, 1.58 if sx > 0 else -1.74, 1.74 if sx > 0 else -1.58, -0.8, 0.55, z0, zs, "cp hearth in", 0.05, (0.85, 0.82, 0.8))
    bb(st, -1.7, 1.7, -1.0, 0.5, z0, z0 + 0.14, "cp stone dark", 0.05)                                                # hearth stone
    for a, b in ((-3.45, 0.0), (0.0, 3.45)):                                                                          # wide mantel slab
        blk(st, a + 0.02, b - 0.02, -1.3, 1.3, 4.6, 5.3, "cp stone", 0.24, "cp stone light")
    blk(ch, -2.1, 0.2, -0.95, 0.95, 5.3, 6.65, "cp stone", 0.2)                                                       # two-row chimney block
    blk(ch, 0.2, 2.1, -0.95, 0.95, 5.3, 6.65, "cp stone light", 0.2)
    blk(ch, -1.8, -0.3, -0.8, 0.8, 6.67, 8.0, "cp stone light", 0.2, "cp stone light")
    blk(ch, -0.3, 1.8, -0.8, 0.8, 6.67, 8.0, "cp stone", 0.2, "cp stone light")
    fb = z0 + 0.14
    bb(fire, -1.2, 1.2, -0.65, 0.3, fb, fb + 0.2, "cp coal", 0.08)
    for y, zl, ln, rr in ((-0.3, fb + 0.35, 1.3, 0.3), (0.1, fb + 0.38, 1.35, 0.28)):
        fire.lathe([(0, -ln), (rr, -ln), (rr, ln), (0, ln)], 10, "cp wood deep", (1, 1, 1), Tr(0, y, zl) @ Ry(90))
    for x, y, h, w, cell in ((-0.95, 0.0, 1.5, 0.55, "cp fire red"), (0.95, 0.05, 1.4, 0.55, "cp fire red"), (-0.55, -0.1, 2.1, 0.7, "cp fire"), (0.55, -0.05, 1.95, 0.68, "cp fire"),
                             (0.0, 0.1, 2.3, 0.8, "cp fire"), (0.0, -0.3, 1.7, 0.62, "cp fire yellow"), (-0.5, -0.4, 1.2, 0.46, "cp fire yellow"),
                             (0.5, -0.4, 1.15, 0.46, "cp fire yellow"), (0.0, -0.5, 0.9, 0.4, "cp fire yellow")):
        fire.lathe([(0, 0), (0.7 * w, 0.0), (w, 0.22 * h), (0.9 * w, 0.5 * h), (0.55 * w, 0.78 * h), (0.2 * w, 0.93 * h), (0, h)], 9, cell, (1, 1, 1), Tr(x, y, fb + 0.3))
    arc = [(math.cos(t) * (Rr - 0.05), zc + math.sin(t) * (Rr - 0.05)) for t in [a_r + (a_l - a_r) * i / 8 for i in range(9)]]
    outline = [V((-hw, 0.42, fb + 0.1)), V((hw, 0.42, fb + 0.1))] + [V((x, 0.42, zz)) for x, zz in arc]
    glow.poly(outline, "sky", -Y_)
    glow.poly(outline, "sky", Y_)
    return [st, ch, fire, glow], dict(col=[("body", (7.0, 2.6, 5.3), (0, 0, 2.65)), ("chimney", (4.2, 1.9, 2.7), (0, 0, 6.65))],
                                      note="two Box proxies: base, body and mantel (7 x 2.6 x 5.3) and the chimney stack (4.2 x 1.9 x 2.7); the opening is not carved out; "
                                           "fits the townhouse main room (tools/gen/crown_props_defs.py --check)")


# ================================================================ market stall
def _awning_z(x, y):
    t = (y + 2.9) / 5.8
    return 5.9 + 2.95 * max(t, 0.0) ** 0.7 - 0.55 * (1 - (x / 5.0) ** 2) * (1 - t) ** 1.5


def make_market_stall():
    rng = random.Random(26)
    p = CP("stall", seed=26)
    aw = CP("awning", seed=27)
    zf, zb = _awning_z(4.2, -2.3) - 0.9, _awning_z(4.2, 2.3) - 0.7                                                    # post tops under the beams
    for sx in (-1, 1):
        x = sx * 4.2
        bb(p, x - 0.45, x + 0.45, -2.3 - 0.45, -2.3 + 0.45, 0, zf, "cp wood", 0.2, jit(rng, 0.9, 1.0))                  # front posts
        bb(p, x - 0.45, x + 0.45, 2.3 - 0.45, 2.3 + 0.45, 0, zb, "cp wood", 0.2, jit(rng, 0.9, 1.0))                    # back posts
        ang = math.degrees(math.atan2(zb - zf, 4.6))
        with p.at(Tr(x, 0, (zf + zb) / 2 + 0.05) @ Rx(ang)):                                                           # sloped beams under the cloth
            bb(p, -0.27, 0.27, -2.75, 2.75, -0.25, 0.25, "cp wood dark", 0.14)
        bb(p, x - 0.2, x + 0.2, -2.3, 2.3, 0.7, 1.15, "cp wood dark", 0.12)                                             # low rails under the shelf
    bb(p, -4.7, 4.7, -2.7, 2.7, 1.15, 1.75, "cp wood light", 0.22, jit(rng, 0.98, 1.03))                               # low flat shelf
    xs = [-5.0 + 10.0 * i / 21 for i in range(22)]
    ys = [-2.9 + 5.8 * j / 8 for j in range(9)]
    cloth(aw, _awning_z, xs, ys, 0.17, lambda i: "cp awning blue" if (i // 3) % 2 == 0 else "cp awning white")
    for s in range(7):                                                                                                 # short scalloped valance hanging in front
        xa, xb = xs[3 * s], xs[3 * s + 3]
        cell = "cp awning blue" if s % 2 == 0 else "cp awning white"
        top = [(xa + (xb - xa) * u / 3, _awning_z(xa + (xb - xa) * u / 3, -2.9) + 0.17) for u in range(4)]
        bot = []
        for u in range(8, -1, -1):
            xx = xa + (xb - xa) * u / 8
            bot.append((xx, _awning_z(xx, -2.9) - 0.17 - 0.45 - 0.5 * math.sin(math.pi * u / 8) ** 0.7))
        aw.extrude(top + bot, -3.02, -2.72, cell, (1, 1, 1))
    hull = []
    for x in (-5.0, 5.0):
        for y, z in ((-3.02, 4.95), (-3.02, 6.2), (2.9, 8.7), (2.9, 9.0), (-2.0, 6.7)):
            hull.append(Vector((x, y, z)))
    col = [(f"post {i}", (0.9, 0.9, h), (sx * 4.2, sy * 2.3, h / 2)) for i, (sx, sy, h) in enumerate(((-1, -1, zf), (1, -1, zf), (-1, 1, zb), (1, 1, zb)))]
    col.append(("shelf", (9.4, 5.4, 0.6), (0, 0, 1.45)))
    return [p, aw], dict(col=col, hull=[("awning", hull)],
                         note="Box per body part: four posts (0.9 wide) and the low shelf (9.4 x 5.4 x 0.6), one Hull for the draped awning with valance; rails and beams do not collide")


# ================================================================ well
def make_well():
    rng = random.Random(27)
    st = CP("well-stone", seed=27)
    wd = CP("well-wood", seed=28)
    rf = CP("well-roof", seed=29)
    n = 10
    for ci, (za, zb) in enumerate(((0.0, 0.92), (0.92, 1.84), (1.84, 2.76))):                                          # three courses of big blocks
        for k in range(n):
            ang = 360.0 * (k + 0.5 * (ci % 2)) / n
            t = rng.uniform(0.96, 1.04)
            with st.at(Rz(ang)):
                bb(st, 2.2, 2.85, -0.9, 0.9, za + 0.02, zb - 0.02, "cp stone" if (k + ci) % 3 else "cp stone light", 0.2, (t, t, t))
    rev(st, [(2.97, 2.74), (3.0, 2.8), (3.0, 3.0), (2.92, 3.14), (2.4, 3.14), (2.3, 3.0), (2.3, 2.76)], 24, "cp stone light")  # flat rim ledge
    rev(st, [(2.3, 2.76), (2.3, 0.0)], 24, "cp stone dark")
    rev(st, [(2.3, 2.3), (0.0, 2.3)], 24, "cp water")
    for sx in (-1, 1):
        bb(wd, sx * 2.3 - 0.4, sx * 2.3 + 0.4, -0.4, 0.4, 3.1, 7.05, "cp wood", 0.18, jit(rng, 0.92, 1.0))              # posts
        bb(wd, sx * 2.3 - 0.2, sx * 2.3 + 0.2, -2.3, 2.3, 6.15, 6.65, "cp wood dark", 0.12)                              # tie beam of the gable truss
        bb(wd, sx * 2.3 - 0.2, sx * 2.3 + 0.2, -0.2, 0.2, 6.6, 7.95, "cp wood dark", 0.1)                                # king post
        for s in (-1, 1):
            with wd.at(Tr(sx * 2.3, s * 1.35, 7.05) @ Rx(-s * 45)):
                bb(wd, -0.17, 0.17, -0.85, 0.85, -0.17, 0.17, "cp wood dark", 0.08)                                       # struts
    zr_c, ze, hs = 8.45, 6.9, 3.0
    ang = math.degrees(math.atan2(zr_c - ze, hs))
    L_ = math.hypot(hs, zr_c - ze)
    for s in (-1, 1):
        with rf.at(Tr(0, s * hs / 2, (zr_c + ze) / 2) @ Rx(-s * ang)):
            bb(rf, -3.0, 3.0, -L_ / 2 - 0.02, L_ / 2 + 0.05, -0.17, 0.17, "cp roof dark", 0.12)
            for sx in (-1, 1):
                bb(rf, sx * 2.9 - 0.14, sx * 2.9 + 0.14, -L_ / 2 - 0.04, L_ / 2 + 0.08, -0.2, 0.32, "cp wood", 0.12)       # barge boards
            rows = 3
            th_ = (L_ - 0.2) / rows
            for r in range(rows):
                edges = [-2.75 + 1.375 * k for k in range(5)] if r % 2 == 0 else [-2.75] + [-2.0625 + 1.375 * k for k in range(4)] + [2.75]
                for a, b in zip(edges, edges[1:]):
                    k = rng.uniform(0.93, 1.07)
                    bb(rf, a + 0.05, b - 0.05, -L_ / 2 + 0.02 + r * th_ + 0.04, -L_ / 2 + 0.02 + (r + 1) * th_ - 0.03, 0.14, 0.34, "cp roof", 0.11, (k, k, k * 1.02))
    bb(wd, -3.0, 3.0, -0.3, 0.3, zr_c - 0.05, zr_c + 0.5, "cp wood", 0.16)                                              # ridge
    bb(wd, -2.3, 2.3, -0.18, 0.18, 5.55, 5.95, "cp wood deep", 0.1)                                                     # windlass
    bb(wd, -0.07, 0.07, -0.07, 0.07, 5.3, 5.6, "cp rope", 0.03)
    wd.lathe([(0, 0), (0.5, 0.0), (0.62, 0.35), (0.55, 0.75), (0, 0.75)], 10, "cp gold", (1, 1, 1), Tr(0, 0, 4.6))      # golden bucket
    for a in (0, 120, 240):
        with wd.at(Tr(0, 0, 5.3) @ Rz(a)):
            bb(wd, 0.3, 0.5, -0.05, 0.05, 0, 0.45, "cp gold", 0.02)
    pts = [Vector((3.0 * math.cos(2 * math.pi * k / 12 + 0.26), 3.0 * math.sin(2 * math.pi * k / 12 + 0.26), z)) for z in (0.0, 3.14) for k in range(12)]
    roof = []
    for x in (-3.0, 3.0):
        for y, z in ((-3.0, 6.7), (3.0, 6.7), (0.0, 8.95)):
            roof.append(Vector((x, y, z)))
    col = [("post -x", (0.8, 0.8, 3.95), (-2.3, 0, 5.08)), ("post +x", (0.8, 0.8, 3.95), (2.3, 0, 5.08))]
    return [st, wd, rf], dict(col=col, hull=[("ring", pts), ("roof", roof)],
                              note="Hull for the round stone ring (12-gon, 0 to 3.14), a Box per post (0.8 x 0.8 x 3.95) and one Hull for the low gabled roof; bucket, rope, windlass and truss do not collide")


BUILDERS = {"bed": make_bed, "table": make_table, "chair": make_chair, "fireplace": make_fireplace, "barrel": make_barrel,
            "market-stall": make_market_stall, "well": make_well}
