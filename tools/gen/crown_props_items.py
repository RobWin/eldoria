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
            bb(p, xa, xb, y0, y1, 0, h, "cp wood", 0.14, jit(rng, 0.95, 1.0))                                           # square posts
            bb(p, xa - 0.04, xb + 0.04, y0 - 0.04, y1 + 0.04, h - 0.02, h + 0.35, "cp wood light", 0.1)                   # flat square caps, slightly wider
        bb(p, xa, xb - 0.1 if sx > 0 else xa + 0.1, -3.4, 3.4, 0.25, 1.05, "cp wood light", 0.14, jit(rng, 0.97, 1.03))  # lower side rails: the mattress shows above
    bb(p, -1.62, 1.62, -3.4, 3.4, 0.25, 1.0, "cp wood dark", 0.1)                                                      # closed underside
    prof = [(-1.64, 0.25), (1.64, 0.25), (1.64, 2.25)] + [(1.64 * math.cos(math.pi * i / 10), 2.25 + 0.65 * math.sin(math.pi * i / 10)) for i in range(1, 10)] + [(-1.64, 2.25)]
    p.extrude(prof, 3.45, 3.88, "cp wood", (1, 1, 1))                                                                  # arched head board panel
    p.extrude([(-1.64, 1.75), (1.64, 1.75), (1.64, 1.95), (-1.64, 1.95)], 3.40, 3.92, "cp wood light", (1, 1, 1))     # head rail
    for z0, z1 in ((0.25, 1.2), (1.23, 1.73)):                                                                          # foot board: two planks
        bb(p, -1.64, 1.64, -3.88, -3.45, z0, z1, "cp wood", 0.14, jit(rng, 0.95, 1.03))
    bb(p, -1.58, 1.58, -3.42, 3.32, 1.15, 2.05, "cp linen", 0.34)                                                      # mattress, sits high above the rails
    bb(p, -1.9, 1.9, -3.3, 1.3, 1.25, 2.38, "cp blue", 0.36)                                                           # blanket hanging over both sides, bottom above the rail tops (1.05)
    bb(p, -1.66, 1.66, 1.2, 2.3, 1.92, 2.4, "cp linen", 0.2)                                                           # white sheet fold
    blob(p, 0, 2.55, 2.45, 1.3, 0.8, 0.46, "cp linen", 14, 7, m=Rx(-5))                                                # plump pillow
    return [p], dict(col=[("frame", (4.6, 7.4, 2.4), (0, -0.1, 1.2)), ("head", (4.6, 0.8, 3.0), (0, 3.65, 1.5)), ("foot", (4.6, 0.8, 2.2), (0, -3.65, 1.1))],
                     note="three Box proxies: frame with mattress and blanket (4.6 x 7.4 x 2.4), head board with posts (4.6 x 0.8 x 3.0, the arch is boxed) and foot board with posts (4.6 x 0.8 x 2.2); pillow and blanket are not separate")


# ================================================================ table
def make_table():
    rng = random.Random(22)
    p = CP("table", seed=22)
    bb(p, -3.0, 3.0, -2.0, 2.0, 2.4, 2.8, "cp wood light", 0.09, jit(rng, 0.98, 1.03))                                 # flat top (0.4 thick), small chamfer
    for sx in (-1, 1):
        for sy in (-1, 1):
            bb(p, sx * 2.3 - 0.4, sx * 2.3 + 0.4, sy * 1.3 - 0.4, sy * 1.3 + 0.4, 0, 2.4, "cp wood", 0.1, jit(rng, 0.9, 0.97))   # short thick legs up to the top
    for sy in (-1, 1):                                                                                                 # aprons
        bb(p, -2.0, 2.0, sy * 1.3 - 0.15, sy * 1.3 + 0.15, 1.45, 2.4, "cp wood dark", 0.06)
    for sx in (-1, 1):
        bb(p, sx * 2.3 - 0.15, sx * 2.3 + 0.15, -1.0, 1.0, 1.45, 2.4, "cp wood dark", 0.06)
    col = [("top", (6.0, 4.0, 0.4), (0, 0, 2.6))] + [(f"leg {i}", (0.8, 0.8, 2.4), (sx * 2.3, sy * 1.3, 1.2)) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)))]
    return [p], dict(col=col, note="Box per body part: the top (6 x 4 x 0.4) and four leg boxes (0.8 x 0.8 x 2.4); the aprons do not collide")


# ================================================================ chair
def make_chair():
    rng = random.Random(23)
    p = CP("chair", seed=23)
    bb(p, -1.2, 1.2, -1.2, 1.2, 1.55, 2.05, "cp wood light", 0.12, jit(rng, 0.98, 1.03))                                 # seat (0.5 thick)
    for sx in (-1, 1):
        bb(p, sx * 0.85 - 0.21, sx * 0.85 + 0.21, -0.9 - 0.21, -0.9 + 0.21, 0, 1.6, "cp wood", 0.1, jit(rng, 0.9, 0.97))     # front legs
        bb(p, sx * 0.85 - 0.21, sx * 0.85 + 0.21, 0.9 - 0.21, 0.9 + 0.21, 0, 3.2, "cp wood", 0.1, jit(rng, 0.9, 0.97))       # back posts
        bb(p, sx * 0.85 - 0.1, sx * 0.85 + 0.1, -0.75, 0.75, 0.6, 0.95, "cp wood dark", 0.04)                           # side stretchers
    bb(p, -1.2, 1.2, 0.6, 1.2, 3.0, 4.1, "cp wood light", 0.16, jit(rng, 0.97, 1.03))                                   # broad top board
    return [p], dict(col=[("seat and legs", (2.4, 2.4, 2.05), (0, 0, 1.025)), ("back", (2.4, 0.6, 2.0), (0, 0.9, 3.1))],
                     note="two Box proxies: seat with legs (2.4 x 2.4 x 2.05) and the back rest (2.4 x 0.6 x 2.0, the gap below the top board is filled)")


# ================================================================ barrel
def make_barrel():
    rng = random.Random(24)
    p = CP("barrel", seed=24)
    H = 3.1

    def rad(z):
        return 1.0 + 0.40 * max(0.0, math.sin(math.pi * z / H)) ** 1.15
    zs = [H * i / 12 for i in range(13)]
    n = 64
    tints = []
    for _ in range(16):                                                                                               # 16 staves of 4 facets, the 4th one a dark seam
        t = jit(rng, 1.02, 1.12)
        tints += [t, t, t, (0.66, 0.62, 0.6)]
    rev(p, [(0.0, 0.0)] + [(rad(z), z) for z in zs], n, "cp wood", tints=tints)
    LD = 0.12                                                                                                         # shallow lid recess
    rev(p, [(rad(H), H), (0.8, H)], 32, "cp wood light", tint=(1.0, 1.0, 1.0))                                       # rim
    rev(p, [(0.8, H), (0.8, H - LD)], 32, "cp wood dark")                                                              # inner wall of the rim
    rev(p, [(0.8, H - LD), (0.0, H - LD)], 32, "cp wood", tint=(1.12, 1.1, 1.05))                                      # lid, a different wood tone
    for lx in (-0.27, 0.27):
        bb(p, lx - 0.025, lx + 0.025, -0.7, 0.7, H - LD - 0.005, H - LD + 0.02, "cp wood deep", 0.01)                   # plank seams in the lid
    for z0, z1 in ((0.45, 0.69), (H - 0.69, H - 0.45)):                                                               # two narrow hoops
        zz = [z0 + (z1 - z0) * i / 3 for i in range(4)]
        outer = [(rad(z) + 0.09 - 0.03 * abs(z - (z0 + z1) / 2) / 0.12, z) for z in zz]
        inner = [(rad(z) - 0.06, z) for z in reversed(zz)]
        rev(p, outer + inner, 24, "cp iron", closed=True)
    pts = [Vector((rad(z) * math.cos(2 * math.pi * k / 16), rad(z) * math.sin(2 * math.pi * k / 16), z)) for z in (0.0, H / 2, H) for k in range(16)]
    return [p], dict(hull=[("body", pts)], note="one Hull proxy (convex bulge, 16-gon rings at z 0, 1.55 and 3.1)")


# ================================================================ fireplace
def make_fireplace():
    """8.4 x 4 x 7.2 studs (footprint x -4.2..4.2, y -2..2, back against the wall; low and wide like the sheet). Meshes: stone (one row of flat wide base slabs, pillars,
    one row of flat wide mantel slabs), stone-chimney (arch voussoirs, spandrels, short two-tier chimney, hearth, coal, logs), fire (flames only) and fire-glow (flames
    only), so the fire can be animated or swapped later."""
    rng = random.Random(25)
    st = CP("stone", seed=25)
    ch = CP("stone-chimney", seed=26)
    fire = CP("fire", ao=False, seed=27)
    glow = CP("fire-glow", glow="amber", seed=28)
    z0, zm, zt, zc_top = 0.6, 4.2, 5.1, 7.2
    fb = 0.76                                                                                                           # hearth floor top
    BW = 3.8                                                                                                            # body half width (plinth and mantel overhang to 4.2)

    def blk(q, a, b, ya, yb, za, zb, cell, c=0.14, top=None):
        k = rng.uniform(0.95, 1.05)
        cell = cell if isinstance(cell, str) else cell[rng.randrange(len(cell))]
        bb(q, a + 0.02, b - 0.02, ya + 0.02, yb - 0.02, za + (0.015 if za > 0 else 0.0), zb - 0.015, cell, c, (k, k, k * 0.99), top=top)

    def rows(q, spec, za, zb, c, cells=("cp stone", "cp stone light"), top=None):
        for ya, yb, xs in spec:
            for a, b in zip(xs, xs[1:]):
                blk(q, a, b, ya, yb, za, zb, cells, c, top)
    rows(st, ((-2.0, 2.0, (-4.2, -2.55, -0.85, 0.85, 2.55, 4.2)),), 0.0, z0, 0.2, top="cp stone light")             # base: one row of flat wide slabs
    zs, hw, rise = 2.5, 2.0, 1.0
    Rr = (hw * hw + rise * rise) / (2 * rise)
    zc = zs + rise - Rr
    Ro = Rr + 0.5
    xo = hw * Ro / Rr + 0.15                                                                                            # outer foot of the arch ring at the spring height (flared)
    for sx in (-1, 1):
        def mx(a, b):
            return (a, b) if sx > 0 else (-b, -a)
        for za, zb, ys in ((z0, 1.55, (-1.6, -0.4, 0.6, 1.6)), (1.55, zs, (-1.6, -0.7, 0.2, 1.6))):                   # pillar courses up to the spring of the arch
            for ya, yb in zip(ys, ys[1:]):
                blk(st, *mx(hw, BW), ya, yb, za, zb, ("cp stone", "cp stone light"), 0.12)
        for za, zb, ys in ((zs, 3.3, (-1.6, -0.5, 0.5, 1.6)), (3.3, zm, (-1.6, -0.8, 0.3, 1.6))):                     # upper courses beside the arch ring
            for ya, yb in zip(ys, ys[1:]):
                blk(st, *mx(xo, BW), ya, yb, za, zb, ("cp stone light", "cp stone"), 0.12)
    bb(st, -BW, BW, 1.6, 2.0, z0, zm, "cp stone", 0.08)                                                                # back panel
    rows(st, ((-2.0, 2.0, (-4.2, -2.4, -0.7, 0.9, 2.6, 4.2)),), zm, zt, 0.2, top="cp stone light")                      # mantel: one row of flat wide slabs
    # ---- arch: separate voussoirs (flush with the pillar fronts at y = -1.6) with a thin gap, a warm lining behind them
    a_l, a_r = math.atan2(zs - zc, -hw), math.atan2(zs - zc, hw)
    N, gap = 7, 0.012

    def pol(R, t):
        return (R * math.cos(t), zc + R * math.sin(t))
    for k in range(N):
        ta, tb = a_l + (a_r - a_l) * k / N, a_l + (a_r - a_l) * (k + 1) / N
        if k > 0:
            ta -= gap
        if k < N - 1:
            tb += gap
        ts = [ta + (tb - ta) * i / 3 for i in range(4)]
        prof = [pol(Rr, t) for t in ts] + [pol(Ro, t) for t in reversed(ts)]
        if k == 0:
            prof.append((-xo, zs))
        if k == N - 1:
            prof.insert(4, (xo, zs))
        t_ = rng.uniform(0.95, 1.05)
        cell = "cp stone light" if k % 2 == 0 else "cp stone"
        ch.extrude(prof, -1.6, -1.2, cell, (t_, t_, t_))
        ch.extrude(prof, -1.2, 0.0, "cp hearth in", (0.9, 0.88, 0.86))
    for sx in (-1, 1):                                                                                                # spandrels between the ring and the mantel
        for xa, xb, cell in ((0.05, xo / 2, "cp stone"), (xo / 2 + 0.04, xo, "cp stone light")):
            xs = [xa + (xb - xa) * i / 5 for i in range(6)]
            pr = [(sx * x, zc + math.sqrt((Ro + 0.03) ** 2 - x * x)) for x in xs] + [(sx * xb, zm), (sx * xa, zm)]
            t_ = rng.uniform(0.95, 1.05)
            ch.extrude(pr, -1.6, -0.4, cell, (t_, t_, t_))
    for sx in (-1, 1):                                                                                                # warm side linings
        bb(ch, hw - 0.15 if sx > 0 else -hw + 0.01, hw - 0.01 if sx > 0 else -hw + 0.15, -1.2, 0.0, fb, zs, "cp hearth in", 0.04, (0.85, 0.82, 0.8))
    arcp = [pol(Rr, a_l + (a_r - a_l) * i / 10) for i in range(11)]
    ch.extrude([(-hw, fb)] + arcp + [(hw, fb)], 0.0, 0.3, "cp hearth in", (0.92, 0.9, 0.88), skip=("+y",))            # back wall of the opening
    bb(ch, -hw, hw, -1.6, 0.0, z0, fb, "cp stone dark", 0.05)                                                          # hearth floor
    # ---- chimney: two short tiers of small blocks
    rows(ch, ((-1.2, 0.4, (-2.5, -0.8, 0.7, 2.5)), (0.4, 2.0, (-2.5, 0.3, 2.5))), zt, 6.15, 0.16, ("cp stone", "cp stone light"), top="cp stone light")
    rows(ch, ((-1.0, 0.5, (-2.1, -0.5, 1.0, 2.1)), (0.5, 2.0, (-2.1, 0.2, 2.1))), 6.15, zc_top, 0.16, ("cp stone light", "cp stone"), top="cp stone light")
    # ---- coal and logs (stone mesh; the flames sit in the separate fire meshes)
    bb(ch, -1.6, 1.6, -0.95, -0.1, fb, fb + 0.22, "cp coal", 0.08)
    for y, zl, ln, rr in ((-0.72, fb + 0.42, 1.6, 0.27), (-0.35, fb + 0.4, 1.65, 0.25)):
        ch.lathe([(0, -ln), (rr, -ln), (rr, ln), (0, ln)], 10, "cp wood deep", (1, 1, 1), Tr(0, y, zl) @ Ry(90))
    # ---- flames: three layers of leaning tongues (outer red, orange, bright core), only in the fire mesh, scaled up to the wider and taller opening
    def tongue(x, y, h, w, cell, lean):
        h, w, x = h * 1.12, w * 1.15, x * 1.25
        fire.lathe([(0, 0), (0.7 * w, 0.0), (w, 0.22 * h), (0.85 * w, 0.5 * h), (0.5 * w, 0.78 * h), (0.18 * w, 0.93 * h), (0, h)], 9, cell, (1, 1, 1), Tr(x, y, fb + 0.35) @ Ry(lean))
    for x, h, w, lean in ((-1.2, 1.1, 0.42, -12), (-0.75, 1.7, 0.5, -8), (-0.25, 1.45, 0.5, -3), (0.3, 1.95, 0.52, 3), (0.8, 1.6, 0.48, 8), (1.2, 1.0, 0.4, 12)):
        tongue(x, -0.3, h, w, "cp fire red", lean)
    for x, h, w, lean in ((-0.7, 1.15, 0.42, -6), (-0.1, 1.55, 0.46, 0), (0.5, 1.3, 0.42, 5), (0.95, 0.85, 0.34, 9)):
        tongue(x, -0.42, h, w, "cp fire", lean)
    for x, h, w, lean in ((-0.4, 0.7, 0.32, -4), (0.1, 1.0, 0.36, 0), (0.55, 0.65, 0.3, 4)):
        tongue(x, -0.58, h, w, "cp fire yellow", lean)
    garc = [pol(Rr - 0.1, a_r + (a_l - a_r) * i / 8) for i in range(9)]
    outline = [V((-hw + 0.1, -0.05, fb + 0.1)), V((hw - 0.1, -0.05, fb + 0.1))] + [V((x, -0.05, z)) for x, z in garc]
    glow.poly(outline, "sky", -Y_)
    glow.poly(outline, "sky", Y_)
    return [st, ch, fire, glow], dict(col=[("body", (8.4, 4.0, 5.1), (0, 0, 2.55)), ("chimney", (5.2, 3.2, 2.1), (0, 0.4, 6.15))],
                                      note="two Box proxies: base, body and mantel (8.4 x 4 x 5.1) and the chimney stack (5.2 x 3.2 x 2.1); the opening is not carved out; "
                                           "fits the townhouse main room (tools/gen/crown_props_defs.py --check); flames only in the meshes fire and fire-glow")


# ================================================================ market stall
def _awning_z(x, y):
    """Centre height of the pitched canopy: ridge at y = 1.0 (z 7.6), shallow long front slope (0.42 per stud) down to the front, short back slope (0.5 per stud)."""
    return 7.6 - 0.42 * (1.0 - y) if y <= 1.0 else 7.6 - 0.5 * (y - 1.0)


def make_market_stall():
    rng = random.Random(26)
    p = CP("stall", seed=26)
    aw = CP("awning", seed=27)
    zf, zb = _awning_z(4.2, -2.3) - 0.4, _awning_z(4.2, 2.3) - 0.4                                                    # post tops under the rafters
    for sx in (-1, 1):
        x = sx * 4.2
        bb(p, x - 0.45, x + 0.45, -2.3 - 0.45, -2.3 + 0.45, 0, zf, "cp wood", 0.2, jit(rng, 0.9, 1.0))                  # front posts
        bb(p, x - 0.45, x + 0.45, 2.3 - 0.45, 2.3 + 0.45, 0, zb, "cp wood", 0.2, jit(rng, 0.9, 1.0))                    # back posts
        for ya, yb, ln in ((-2.9, 1.0, 4.35), (1.0, 2.9, 2.2)):                                                           # rafters under both slopes
            ym = (ya + yb) / 2
            ang = math.degrees(math.atan2(_awning_z(x, yb) - _awning_z(x, ya), yb - ya))
            with p.at(Tr(x, ym, _awning_z(x, ym) - 0.45) @ Rx(ang)):
                bb(p, -0.27, 0.27, -ln / 2, ln / 2, -0.25, 0.25, "cp wood dark", 0.12)
        bb(p, x - 0.2, x + 0.2, -2.3, 2.3, 0.7, 1.15, "cp wood dark", 0.12)                                             # low rails under the shelf
        with p.at(Tr(sx * 3.2, -2.3, zf - 1.2) @ Ry(-45 * sx)):                                                        # corner braces under the front crossbeam
            bb(p, -0.14, 0.14, -0.14, 0.14, -0.85, 0.85, "cp wood dark", 0.06)
    bb(p, -4.75, 4.75, -2.3 - 0.25, -2.3 + 0.25, zf - 0.7, zf - 0.05, "cp wood dark", 0.14)                             # front crossbeam under the roof
    bb(p, -4.75, 4.75, 2.3 - 0.25, 2.3 + 0.25, zb - 0.7, zb - 0.05, "cp wood dark", 0.14)                              # back crossbeam
    bb(p, -4.7, 4.7, -2.5, 2.7, 1.15, 1.65, "cp wood light", 0.2, jit(rng, 0.98, 1.03))                                # counter top
    bb(p, -4.75, 4.75, -3.0, -2.35, 0.85, 2.0, "cp wood light", 0.2, jit(rng, 0.98, 1.03))                             # thick front rail of the counter frame
    bb(p, -4.75, 4.75, 2.55, 2.95, 0.9, 1.9, "cp wood", 0.16)                                                          # back rail
    xs = [-5.0 + 10.0 * i / 21 for i in range(22)]
    ys = [-2.9, -1.6, -0.3, 1.0, 2.0, 2.9]
    cloth(aw, _awning_z, xs, ys, 0.17, lambda i: "cp awning blue" if (i // 3) % 2 == 0 else "cp awning white")           # straight flat stripes
    for s in range(7):                                                                                                 # short scalloped valance hanging in front
        xa, xb = xs[3 * s] + (0.05 if s == 0 else 0), xs[3 * s + 3] - (0.05 if s == 6 else 0)                         # inset the end caps so they are not coplanar with the cloth end faces
        cell = "cp awning blue" if s % 2 == 0 else "cp awning white"
        ze = _awning_z(0, -2.9)
        top = [(xa, ze + 0.17), (xb, ze + 0.17)]
        bot = []
        for u in range(8, -1, -1):
            xx = xa + (xb - xa) * u / 8
            bot.append((xx, ze - 0.17 - 0.25 - 0.4 * math.sin(math.pi * u / 8) ** 0.7))
        aw.extrude(top + bot, -3.02, -2.72, cell, (1, 1, 1))
    hull = []
    for x in (-5.0, 5.0):
        for y, z in ((-3.02, _awning_z(0, -2.9) - 0.8), (-3.02, _awning_z(0, -2.9) + 0.17), (1.0, 7.77), (2.9, _awning_z(0, 2.9) + 0.17), (2.9, _awning_z(0, 2.9) - 0.17)):
            hull.append(Vector((x, y, z)))
    col = [(f"post {i}", (0.9, 0.9, h), (sx * 4.2, sy * 2.3, h / 2)) for i, (sx, sy, h) in enumerate(((-1, -1, zf), (1, -1, zf), (-1, 1, zb), (1, 1, zb)))]
    col.append(("counter", (9.5, 5.5, 0.8), (0, 0.1, 1.4)))
    return [p, aw], dict(col=col, hull=[("awning", hull)],
                         note="Box per body part: four posts (0.9 wide) and the counter (9.5 x 5.5 x 0.8), one Hull for the two-slope striped canopy with valance; rails, rafters, crossbeams and braces do not collide")


# ================================================================ well
def make_well():
    """8 x 8 x 8.7 studs: a low wide stone ring (diameter about 0.9 of the total height) of three tight courses, wooden posts with a gable truss, a blue tiled roof, windlass and crown-shaped golden bucket."""
    rng = random.Random(27)
    st = CP("well-stone", seed=27)
    wd = CP("well-wood", seed=28)
    rf = CP("well-roof", seed=29)
    n, r_in, zr = 15, 3.05, 2.7
    for ci, (za, zb, ro) in enumerate(((0.0, 0.9, 4.0), (0.9, 1.8, 3.9), (1.8, 2.7, 4.0))):                          # three tight courses
        for k in range(n):
            ang = 360.0 * (k + 0.5 * (ci % 2)) / n + rng.uniform(-1.5, 1.5)
            t = rng.uniform(0.95, 1.05)
            with st.at(Rz(ang)):
                bb(st, r_in, ro, -0.8, 0.8, za + (0.0 if ci == 0 else 0.015), zb - 0.015, "cp stone light" if (k * 7 + ci * 3) % 5 < 2 else "cp stone", 0.11, (t, t, t),
                   top="cp stone light" if ci == 2 else None)
    rev(st, [(3.0, zr), (3.0, 0.0)], 24, "cp stone dark")
    rev(st, [(3.0, 1.8), (0.0, 1.8)], 24, "cp water")
    for sx in (-1, 1):
        x = sx * 3.25
        bb(wd, x - 0.45, x + 0.45, -0.45, 0.45, zr - 0.1, 6.2, "cp wood", 0.18, jit(rng, 0.92, 1.0))                  # posts
        bb(wd, x - 0.22, x + 0.22, -3.1, 3.1, 6.05, 6.5, "cp wood dark", 0.12)                                           # tie beam of the gable truss
        bb(wd, x - 0.2, x + 0.2, -0.2, 0.2, 6.45, 8.0, "cp wood dark", 0.1)                                              # king post
        for s in (-1, 1):
            with wd.at(Tr(x, s * 1.35, 7.0) @ Rx(-s * 31)):
                bb(wd, -0.17, 0.17, -1.2, 1.2, -0.17, 0.17, "cp wood dark", 0.08)                                       # struts
    zr_c, ze, hs = 8.2, 6.4, 3.2
    ang = math.degrees(math.atan2(zr_c - ze, hs))
    L_ = math.hypot(hs, zr_c - ze)
    for s in (-1, 1):
        with rf.at(Tr(0, s * hs / 2, (zr_c + ze) / 2) @ Rx(-s * ang)):
            bb(rf, -4.0, 4.0, -L_ / 2 - 0.02, L_ / 2 + 0.05, -0.17, 0.17, "cp roof dark", 0.12)
            for sx in (-1, 1):
                bb(rf, sx * 3.88 - 0.14, sx * 3.88 + 0.14, -L_ / 2 - 0.04, L_ / 2 + 0.08, -0.2, 0.32, "cp wood", 0.12)       # barge boards
            rows = 2
            th_ = (L_ - 0.2) / rows
            for r in range(rows):
                edges = [-3.75 + 1.5 * k for k in range(6)] if r % 2 == 0 else [-3.75] + [-3.0 + 1.5 * k for k in range(5)] + [3.75]
                for a, b in zip(edges, edges[1:]):
                    k = rng.uniform(0.93, 1.07)
                    bb(rf, a + 0.05, b - 0.05, -L_ / 2 + 0.02 + r * th_ + 0.04, -L_ / 2 + 0.02 + (r + 1) * th_ - 0.03, 0.14, 0.34, "cp roof", 0.11, (k, k, k * 1.02))
    bb(wd, -4.0, 4.0, -0.3, 0.3, zr_c - 0.05, zr_c + 0.5, "cp wood", 0.16)                                              # ridge
    bb(wd, -3.25, 3.25, -0.2, 0.2, 5.5, 5.95, "cp wood deep", 0.1)                                                      # windlass
    bb(wd, -0.07, 0.07, -0.07, 0.07, 4.85, 5.55, "cp rope", 0.03)
    wd.lathe([(0, 0), (0.55, 0.0), (0.72, 0.2), (0.8, 0.9), (0.66, 0.95), (0, 0.95)], 12, "cp gold bright", (1, 1, 1), Tr(0, 0, 3.9))   # golden bucket body
    for k in range(6):                                                                                                # crown points around the rim
        a_ = math.radians(30 + 60 * k)
        wd.lathe([(0, 0), (0.17, 0.0), (0.1, 0.3), (0, 0.52)], 6, "cp gold bright", (1, 1, 1), Tr(0.72 * math.cos(a_), 0.72 * math.sin(a_), 4.8))
    wd.lathe([(0.0, 0.0), (0.84, 0.0), (0.84, 0.16), (0.0, 0.16)], 12, "cp gold bright", (1, 1, 1), Tr(0, 0, 4.2))   # band
    for a in (0, 120, 240):
        with wd.at(Tr(0, 0, 4.85) @ Rz(a)):
            bb(wd, 0.35, 0.55, -0.05, 0.05, 0, 0.5, "cp gold bright", 0.02)
    pts = [Vector((4.0 * math.cos(2 * math.pi * k / 16), 4.0 * math.sin(2 * math.pi * k / 16), z)) for z in (0.0, zr) for k in range(16)]
    roof = []
    for x in (-4.0, 4.0):
        for y, z in ((-3.3, 6.1), (3.3, 6.1), (0.0, 8.7)):
            roof.append(Vector((x, y, z)))
    col = [("post -x", (0.9, 0.9, 3.6), (-3.25, 0, 4.4)), ("post +x", (0.9, 0.9, 3.6), (3.25, 0, 4.4))]
    return [st, wd, rf], dict(col=col, hull=[("ring", pts), ("roof", roof)],
                              note="Hull for the round stone ring (16-gon, 0 to 2.7), a Box per post (0.9 x 0.9 x 3.6) and one Hull for the low gabled roof; bucket, rope, windlass and truss do not collide")


BUILDERS = {"bed": make_bed, "table": make_table, "chair": make_chair, "fireplace": make_fireplace, "barrel": make_barrel,
            "market-stall": make_market_stall, "well": make_well}
