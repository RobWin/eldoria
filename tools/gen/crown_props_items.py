"""Builders of the Crown props (env-crown-prop-*): the first seven (second visual round) and five more from handcart on. Style: rounder toy shapes (large chamfers), shapes matched to the owner's
private design sheet crops (style reference only, nothing copied). Blender-embedded Python only. Each builder returns (meshes, info) for crown_props.build.
Units: studs, z up, floor z = 0, pivot middle of the footprint, front = -Y.
"""
from __future__ import annotations

import math
import random

from mathutils import Vector

from crown_props_geo import CP, Rx, Ry, Rz, Sc, Tr, V, bb, blob, cloth, jit, loft, rect_ring, rev, round_path, tube  # noqa: F401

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


# ================================================================ handcart
def make_handcart():
    """8 x 4 x 3.9 studs, long axis along x: short thick drawbar towards -X, open bed end at -X, a wheel towards the front (-Y) and one towards the back."""
    rng = random.Random(31)
    p = CP("cart", seed=31)
    wh = CP("wheels", seed=32)
    x0, x1, hw, zb, zt = -1.55, 3.95, 1.5, 2.0, 3.85                                                                  # bed ends, half width over the frame, underside, top of the rails
    zm = (zb + 0.42 + zt - 0.36) / 2                                                                                   # joint of the two side boards
    boards = ((zb + 0.4, zm - 0.015), (zm + 0.015, zt - 0.34))
    bb(p, x0 + 0.1, x1 - 0.1, -hw + 0.2, hw - 0.2, zb + 0.12, zb + 0.42, "cp crate", 0.05, jit(rng, 1.0, 1.04), top="cp crate light")   # bed floor
    for y in (-0.5, 0.5):
        bb(p, x0 + 0.42, x1 - 0.42, y - 0.02, y + 0.02, zb + 0.4, zb + 0.435, "cp wood dark", 0.01)                     # plank seams of the floor
    for s in (-1, 1):
        ya, yb = (-hw, -hw + 0.34) if s < 0 else (hw - 0.34, hw)
        bb(p, x0 - 0.04, x1 + 0.05, ya - 0.03, yb + 0.03, zb, zb + 0.44, "cp crate light", 0.08, jit(rng, 0.94, 0.98))   # bottom beam
        for z0, z1 in boards:                                                                                          # two recessed side boards
            bb(p, x0 + 0.15, x1 - 0.3, ya + 0.09, yb - 0.09, z0, z1, "cp crate", 0.05, jit(rng, 0.93, 1.03))
        bb(p, x0 + 0.15, x1 - 0.3, (ya + yb) / 2 - 0.04, (ya + yb) / 2 + 0.04, zm - 0.07, zm + 0.07, "cp wood deep", 0.01)         # dark seam strip, closes the gap
        bb(p, x0 + 0.05, x1 - 0.2, ya, yb, zt - 0.4, zt, "cp crate light", 0.08, jit(rng, 0.98, 1.03))                  # top rail
        with p.at(Tr(x0 + 0.27, 0, zb + 0.4) @ Ry(-6)):                                                                # front corner post, leaning towards the drawbar, a little higher
            bb(p, -0.27, 0.27, ya - 0.06, yb + 0.08, 0, zt + 0.08 - zb - 0.4, "cp crate light", 0.08, jit(rng, 0.95, 1.0))
        bb(p, x1 - 0.46, x1, ya - 0.04, yb + 0.04, zb + 0.4, zt + 0.05, "cp crate light", 0.08, jit(rng, 0.95, 1.0))    # rear corner post
    bb(p, x1 - 0.34, x1 + 0.02, -hw + 0.3, hw - 0.3, zb, zb + 0.44, "cp crate light", 0.08, jit(rng, 0.94, 0.98))        # closed rear end
    for z0, z1 in boards:
        bb(p, x1 - 0.27, x1 - 0.07, -hw + 0.3, hw - 0.3, z0, z1, "cp crate", 0.05, jit(rng, 0.93, 1.03))
    bb(p, x1 - 0.21, x1 - 0.13, -hw + 0.3, hw - 0.3, zm - 0.07, zm + 0.07, "cp wood deep", 0.01)
    bb(p, x1 - 0.36, x1 - 0.01, -hw + 0.3, hw - 0.3, zt - 0.4, zt, "cp crate light", 0.08, jit(rng, 0.98, 1.03))
    bb(p, x0 + 0.02, x0 + 0.36, -hw + 0.3, hw - 0.3, zb + 0.02, zb + 0.4, "cp crate", 0.08)                              # low sill at the open end
    dw, d0, d1 = 0.27, zb - 0.4, zb + 0.1                                                                              # drawbar: half width, underside, top
    bb(p, -4.0, 1.2, -dw, dw, d0, d1, "cp crate light", 0.1, jit(rng, 0.97, 1.0))                                        # one short thick drawbar, as drawn
    R, xw, yw = 1.7, 2.1, 1.78                                                                                         # wheel radius and centre
    bb(p, xw - 0.22, xw + 0.22, -yw + 0.2, yw - 0.2, R - 0.2, R + 0.2, "cp wood deep", 0.08)                           # axle
    bb(p, xw - 0.42, xw + 0.42, -1.2, 1.2, R + 0.1, zb + 0.16, "cp wood dark", 0.05)                                   # axle block
    for s in (-1, 1):
        with wh.at(Tr(xw, s * yw, R) @ Rx(90 if s < 0 else -90)):                                                      # local +z = outwards
            rev(wh, [(R - 0.34, -0.15), (R - 0.05, -0.15), (R - 0.05, 0.15), (R - 0.34, 0.15)], 32, "cp wheel", closed=True)
            rev(wh, [(R - 0.06, -0.18), (R - 0.03, -0.18), (R, -0.14), (R, 0.14), (R - 0.03, 0.18), (R - 0.06, 0.18)], 32, "cp tyre", closed=True)
            for k in range(8):
                with wh.at(Rz(45 * k)):
                    bb(wh, 0.2, R - 0.28, -0.1, 0.1, -0.09, 0.09, "cp crate light", 0.035, jit(rng, 0.94, 1.02))
            wh.lathe([(0, -0.15), (0.3, -0.15), (0.32, 0.12), (0.27, 0.18), (0, 0.18)], 16, "cp wheel")
            wh.lathe([(0, 0.16), (0.19, 0.16), (0.19, 0.22), (0.14, 0.26), (0, 0.26)], 12, "cp lamp light")
    ring = [Vector((xw + R * math.cos(2 * math.pi * k / 16), 0, R + R * math.sin(2 * math.pi * k / 16))) for k in range(16)]
    hulls = [(f"wheel {n}", [q + Vector((0, y, 0)) for q in ring for y in ys]) for n, ys in (("front", (-yw - 0.26, -yw + 0.18)), ("back", (yw - 0.18, yw + 0.26)))]
    L_, xm = x1 - x0, (x0 + x1) / 2
    zs, hs = (zb + 0.44 + zt + 0.05) / 2, zt + 0.05 - zb - 0.44                                                        # walls: from the floor to the post tops
    col = [("floor", (L_, 2 * hw, 0.44), (xm, 0, zb + 0.22)), ("side front", (L_, 0.4, hs), (xm, -hw + 0.17, zs)), ("side back", (L_, 0.4, hs), (xm, hw - 0.17, zs)),
           ("rear", (0.4, 2 * hw, hs), (x1 - 0.18, 0, zs)), ("drawbar", (x0 + 4.0, 2 * dw, d1 - d0), ((x0 - 4.0) / 2, 0, (d0 + d1) / 2))]
    return [p, wh], dict(col=col, hull=hulls, note="Box for the bed floor, both side walls, the rear wall and the drawbar (the bed stays open on top and at -X), one 16-gon Hull per wheel; axle and spokes are not separate, the slight lean of the front posts is ignored")


# ================================================================ street lantern
def make_street_lantern():
    """2.1 x 2.1 x 10 studs, square and identical on all four sides. Meshes: lantern (metal) and lantern-glow (Neon glass)."""
    p = CP("lantern", seed=33)
    g = CP("lantern-glow", glow="lantern", seed=34)
    bb(p, -0.78, 0.78, -0.78, 0.78, 0.0, 0.62, "cp lamp", 0.12, top="cp lamp light")                                    # foot slab
    taper(p, 0.6, 0.52, 0.56, 1.92, "cp lamp", 0.1)                                                                   # pedestal
    bb(p, -0.62, 0.62, -0.62, 0.62, 1.86, 2.12, "cp lamp light", 0.09)                                                 # its cap
    taper(p, 0.32, 0.28, 2.05, 5.6, "cp lamp", 0.1)                                                                    # post
    bb(p, -0.45, 0.45, -0.45, 0.45, 5.5, 5.8, "cp lamp light", 0.1)                                                    # collar
    taper(p, 0.25, 0.25, 5.75, 6.25, "cp lamp", 0.07)
    bb(p, -0.8, 0.8, -0.8, 0.8, 6.2, 6.46, "cp lamp light", 0.09)                                                  # tray under the glass
    z0, z1, r0, r1 = 6.42, 8.42, 0.66, 0.9
    for sx in (-1, 1):                                                                                                 # corner bars follow the flared glass
        for sy in (-1, 1):
            p.sweep([(sx * r0, sy * r0, z0), (sx * r1, sy * r1, z1)], 0.13, 0.13, "cp lamp warm", chamfer=0.2)
    bb(p, -0.96, 0.96, -0.96, 0.96, 8.36, 8.52, "cp lamp", 0.06)                                                        # frame under the roof
    a, b = r0 - 0.03, r1 - 0.03
    lo = [V((sx * a, sy * a, z0)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    hi = [V((sx * b, sy * b, z1)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for i in range(4):
        j = (i + 1) % 4
        g.poly([lo[i], lo[j], hi[j], hi[i]], "sky", (lo[i] + lo[j]) / 2)
    e = 1.05                                                                                                           # hipped roof with a thick eave
    prof = [(e - 0.06, 8.48), (e, 8.54), (e, 8.66), (e - 0.06, 8.73), (0.2, 9.46)]
    rings = [[V((sx * r, sy * r, z)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for r, z in prof]
    p.poly(rings[0], "cp lamp", V((0, 0, -1)))
    for q, r in zip(rings, rings[1:]):
        for i in range(4):
            j = (i + 1) % 4
            m = (q[i] + q[j]) / 2
            p.poly([q[i], q[j], r[j], r[i]], "cp lamp light", V((m.x, m.y, 0.3 if r is not rings[1] else -0.3)))
    p.poly(rings[-1], "cp lamp light", V((0, 0, 1)))
    bb(p, -0.25, 0.25, -0.25, 0.25, 9.38, 9.58, "cp lamp", 0.06)
    blob(p, 0, 0, 9.76, 0.22, 0.22, 0.24, "cp lamp light", 12, 8)                                                      # ball on top
    return [p, g], dict(col=[("foot", (1.56, 1.56, 2.12), (0, 0, 1.06)), ("post", (0.64, 0.64, 4.1), (0, 0, 4.15)), ("lamp", (2.1, 2.1, 3.8), (0, 0, 8.1))],
                        note="three Box proxies: foot with pedestal (1.56 x 1.56 x 2.12), post (0.64 x 0.64 x 4.1) and lamp head (2.1 x 2.1 x 3.8); the mesh lantern-glow is Neon glass only, a light source has to be added in Studio")


def taper(p, h0, h1, z0, z1, cell, c):
    """Square chamfered shaft, half width h0 at z0 to h1 at z1 (8 sides, no caps: both ends sit inside other parts)."""
    def ring(h, z):
        return [V((x, y, z)) for x, y in ((h - c, -h), (h, -h + c), (h, h - c), (h - c, h), (-h + c, h), (-h, h - c), (-h, -h + c), (-h + c, -h))]
    a, b = ring(h0, z0), ring(h1, z1)
    for i in range(8):
        j = (i + 1) % 8
        m = a[i] + a[j]
        p.poly([a[i], a[j], b[j], b[i]], cell, V((m.x, m.y, 0)))


# ================================================================ crates
def crate(p, rng, w, d, h, f, faces, lid=True):
    """Framed crate (footprint w x d centred on the local origin, floor z = 0, frame boards f wide): recessed darker panels, corner posts, top and bottom rails.
    `faces`: {"-y": "/", "+x": "\\\\", ...} diagonal brace per side as seen from outside (the ends run into the frame)."""
    r = f * 0.55                                                                                                       # panel recess
    top_in = h - 0.06 if lid else h - 0.5
    bb(p, -w / 2 + r, w / 2 - r, -d / 2 + r, d / 2 - r, 0.05, top_in, "cp crate in", 0.03, jit(rng, 0.96, 1.02), top="cp crate light" if lid else "cp wood deep")
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (w / 2 - f / 2), sy * (d / 2 - f / 2)
            bb(p, x - f / 2, x + f / 2, y - f / 2, y + f / 2, 0, h - f * (0.5 if lid else 1.0), "cp crate", 0.05, jit(rng, 1.0, 1.08))
    e = 0.03
    tf = f if lid else 0.27                                                                                            # rim boards of an open crate are thinner
    for s in (-1, 1):
        for z0, z1, o, cell in ((0.05, f, -0.02, "cp crate"), (h - f * 1.05, h, e, "cp crate light")):
            tn = jit(rng, 1.0, 1.06) if cell == "cp crate" else jit(rng, 0.93, 0.99)
            ya, yb = sorted((s * (d / 2 + o), s * (d / 2 - (tf if o > 0 else f) + 0.02)))
            bb(p, -w / 2 - o if o > 0 else -w / 2 + 0.06, w / 2 + o if o > 0 else w / 2 - 0.06, ya, yb, z0, z1, cell, 0.055, tn)
            xa, xb = sorted((s * (w / 2 + o), s * (w / 2 - (tf if o > 0 else f) + 0.02)))
            bb(p, xa, xb, -d / 2 + (tf if o > 0 else f) * 0.9, d / 2 - (tf if o > 0 else f) * 0.9, z0, z1 - 0.004, cell, 0.055, tn)
    if lid:
        bb(p, -w / 2 + f * 0.8, w / 2 - f * 0.8, -d / 2 + f * 0.8, d / 2 - f * 0.8, h - f, h - 0.05, "cp crate", 0.03, (1.08, 1.06, 1.03))     # flush top boards
    for side, kind in faces.items():
        ln, rot = {"-y": (w, 0), "+x": (d, 90), "+y": (w, 180), "-x": (d, 270)}[side]
        dist = (d if side[1] == "y" else w) / 2
        iw, ih = ln - 2 * f, h - 2.05 * f
        ang = math.degrees(math.atan2(ih, iw)) * (1 if kind[0] == "/" else -1)
        with p.at(Rz(rot) @ Tr(0, -dist + r * 0.66, f + ih / 2) @ Ry(-ang)):
            lg = math.hypot(iw, ih) + f * 0.7
            hb = (0.42 if lid else 0.5) * f
            bb(p, -lg / 2, lg / 2, -r * 0.42, r * 0.42, -hb, hb, "cp crate", 0.03, jit(rng, 0.92, 0.98))


def make_crate_stack():
    """5.2 x 4.2 x 5 studs: a big crate at the left, a somewhat smaller one in front at the right, a small one on top and a low narrow one behind."""
    rng = random.Random(35)
    p = CP("crates-large", seed=35)
    q = CP("crates-small", seed=36)
    with p.at(Tr(-1.1, 0.6, 0) @ Rz(5)):
        crate(p, rng, 2.64, 2.64, 2.92, 0.4, {"-y": "\\", "-x": "\\", "+y": "/", "+x": "/"})
    with p.at(Tr(1.44, -0.95, 0) @ Rz(-6)):
        crate(p, rng, 2.15, 2.15, 2.25, 0.35, {"-y": "/", "-x": "/", "+y": "\\", "+x": "/"})
    with q.at(Tr(-0.73, 0.6, 2.865) @ Rz(2)):
        crate(q, rng, 1.9, 1.9, 2.135, 0.31, {"-y": "/", "-x": "\\", "+y": "/", "+x": "\\"})
    with q.at(Tr(1.38, 1.1, 0)):
        crate(q, rng, 1.3, 1.16, 2.7, 0.26, {"+y": "/", "+x": "\\"})
    col = [("big crate", (2.9, 2.9, 2.92), (-1.1, 0.6, 1.46)), ("front crate", (2.36, 2.36, 2.25), (1.44, -0.95, 1.125)), ("top crate", (1.96, 1.96, 2.08), (-0.73, 0.6, 3.96)),
           ("back crate", (1.36, 1.22, 2.7), (1.38, 1.1, 1.35))]
    return [p, q], dict(col=col, note="one axis-aligned Box per crate (the crates are turned by at most 7 degrees); the crates are solid and closed, not a loot container")


def make_goods_crate():
    """3 x 3 x 2.8 studs: open framed crate (2.15 high) with a heap of red, orange and yellow fruit."""
    rng = random.Random(37)
    p = CP("crate", seed=37)
    fr = CP("fruit", seed=38)
    crate(p, rng, 2.9, 2.9, 2.15, 0.42, {"-y": "/", "-x": "\\", "+y": "/", "+x": "\\"}, lid=False)
    spots = ((-0.62, -0.5, 1.95, 0.41, "cp fruit red"), (0.1, -0.7, 1.95, 0.43, "cp fruit red"), (0.78, -0.42, 1.95, 0.41, "cp fruit orange"),
             (-0.8, 0.3, 1.97, 0.41, "cp fruit orange"), (0.02, 0.05, 1.98, 0.42, "cp fruit orange"), (0.8, 0.42, 1.97, 0.42, "cp fruit orange"),
             (-0.35, 0.85, 1.95, 0.41, "cp fruit red"), (0.42, 0.86, 1.95, 0.41, "cp fruit red"),
             (-0.42, 0.18, 2.4, 0.38, "cp fruit yellow"), (0.32, 0.4, 2.4, 0.4, "cp fruit lime"), (-0.1, 0.62, 2.36, 0.36, "cp fruit yellow"))
    for x, y, z, r, cell in spots:
        k = rng.uniform(0.97, 1.05)
        blob(fr, x, y, z, r, r, r * 0.94, cell, 12, 8, (k, k, k), m=None)
    pts = [Vector((x, y, 2.0)) for x in (-1.2, 1.2) for y in (-1.2, 1.2)] + [Vector((x, y, 2.76)) for x in (-0.6, 0.6) for y in (-0.2, 0.5)]
    return [p, fr], dict(col=[("crate", (3.0, 3.0, 2.15), (0, 0, 1.075))], hull=[("fruit", pts)],
                         note="one Box for the crate (3.0 x 3.0 x 2.15, the opening is filled) and one low Hull for the fruit heap; single fruits are decoration in the mesh fruit, not pickable items")


# ================================================================ grain sack
def make_grain_sack():
    """2.6 x 2.2 x 2.2 studs: squat plump cloth sack, widest near the foot, pinched neck with folds, thick rolled rim, grain inside, two pinched corners at the foot (+X and -X, a little to the front)."""
    p = CP("sack", seed=39, angle=80)
    n = 48
    # (radius x, radius y, z, fold depth, tint, how far the two foot corners stick out); outside up, over the rolled rim, down inside
    prof = [(0.93, 0.85, 0.0, 0, 0.86, 0.13), (1.03, 0.94, 0.05, 0, 0.92, 0.24), (1.08, 0.985, 0.14, 0, 0.95, 0.28), (1.12, 1.02, 0.25, 0, 0.97, 0.23), (1.145, 1.045, 0.38, 0, 0.98, 0.1),
            (1.16, 1.06, 0.58, 0, 1.0, 0.02), (1.15, 1.05, 0.83, 0, 1.0, 0), (1.1, 1.01, 1.06, 0.008, 1.0, 0), (1.01, 0.925, 1.27, 0.035, 1.0, 0), (0.89, 0.82, 1.45, 0.075, 1.0, 0),
            (0.76, 0.7, 1.59, 0.115, 0.95, 0), (0.655, 0.605, 1.69, 0.1, 0.84, 0), (0.62, 0.57, 1.75, 0.04, 0.76, 0),
            (0.71, 0.66, 1.77, 0.01, 0.9, 0), (0.81, 0.75, 1.81, 0, 1.0, 0), (0.86, 0.8, 1.9, 0, 1.04, 0), (0.855, 0.795, 2.01, 0, 1.06, 0), (0.8, 0.74, 2.11, 0, 1.08, 0), (0.72, 0.66, 2.15, 0, 1.08, 0),
            (0.63, 0.58, 2.11, 0, 1.0, 0), (0.59, 0.54, 2.0, 0, 0.88, 0), (0.58, 0.53, 1.8, 0, 0.72, 0)]
    rows = []
    for i, (rx, ry, z, fd, t, lobe) in enumerate(prof):
        row = []
        for k in range(n):
            a = 2 * math.pi * k / n
            w = 0.5 + 0.5 * math.cos(8 * a + 0.9 * math.sin(2 * a))                                                     # 8 uneven folds
            q = 1.0 - fd * 2 * (1 - w)
            wob = 0.03 * math.cos(2 * a) + 0.015 * math.sin(3 * a + 0.6) if i >= 15 else 0.0                           # the rim is not flat: a little higher at the sides
            tt = t * (1.0 - 2.2 * fd * (1 - w))
            q += max(math.exp(-(math.remainder(a - c, 2 * math.pi) / 0.14) ** 2) for c in (-0.36, math.pi + 0.36)) * lobe      # pinched corner at the foot
            row.append(p.vert((rx * q * math.cos(a), ry * q * math.sin(a), z + wob), (tt, tt * 0.99, tt * 0.97)))
        rows.append(row)
    for a, b in zip(rows, rows[1:]):
        for k in range(n):
            j = (k + 1) % n
            p.face((a[k], a[j], b[j], b[k]), "cp sack")
    p.poly([p.co[i] for i in rows[0]], "cp sack", V((0, 0, -1)), (0.8, 0.79, 0.77))
    blob(p, 0, 0, 1.82, 0.59, 0.54, 0.14, "cp grain", 20, 8)                                                            # grain
    pts = [Vector((rx * math.cos(2 * math.pi * k / 12), ry * math.sin(2 * math.pi * k / 12), z)) for rx, ry, z in ((1.03, 0.94, 0.0), (1.16, 1.06, 0.5), (1.1, 1.01, 1.06), (0.86, 0.8, 1.95), (0.76, 0.7, 2.15))
           for k in range(12)]
    return [p], dict(hull=[("body", pts)], note="one Hull proxy (12-gon rings, the neck is filled); the pinched corners at the foot do not collide; not a loot container")


# ================================================================ interior shelves: shelf, bookcase, barrel rack, bench
def bottle(p, x, y, z, r, h, cell):
    """Flask (radius r, height h): round body, narrow neck and a light cork cap."""
    n = 0.3 * r
    rev(p, [(0.0, 0.0), (0.85 * r, 0.0), (r, 0.07 * h), (r, 0.4 * h), (0.45 * r, 0.58 * h), (n, 0.64 * h), (n, 0.9 * h), (0.0, 0.9 * h)], 20, cell, m=Tr(x, y, z))
    rev(p, [(0.0, 0.9 * h), (1.3 * n, 0.9 * h), (1.3 * n, h), (0.0, h)], 12, "cp wood light", m=Tr(x, y, z))


def make_shelf():
    """3.4 x 1.5 x 3.8 studs: low open shelf with a thick top board, two shelf boards, a dark back, full-height side panels between square front and back posts with a notch under them,
    and three bottles, a green flask and a bowl as goods. Meshes: shelf (wood) and goods."""
    rng = random.Random(41)
    p = CP("shelf", seed=41)
    g = CP("goods", seed=42)
    bb(p, -1.7, 1.7, -0.75, 0.75, 3.3, 3.8, "cp wood light", 0.1, jit(rng, 0.98, 1.02))                                  # thick top board with a small overhang
    for sx in (-1, 1):
        xa, xb = (1.3, 1.62) if sx > 0 else (-1.62, -1.3)
        bb(p, xa, xb, -0.62, 0.62, 0.55, 3.32, "cp wood dark", 0.05, jit(rng, 0.95, 1.0))                                # side panel, sits between the posts
        for y0, y1 in ((-0.7, -0.38), (0.38, 0.7)):
            bb(p, xa - 0.04 if sx < 0 else xa - 0.1, xb + 0.1 if sx < 0 else xb + 0.04, y0, y1, 0.0, 3.3, "cp wood", 0.08, jit(rng, 0.94, 1.0))    # square posts down to the floor
    bb(p, -1.3, 1.3, 0.5, 0.68, 0.55, 3.32, "cp wood deep", 0.03)                                                       # dark back
    for z0, z1 in ((0.55, 0.85), (1.95, 2.25)):
        bb(p, -1.32, 1.32, -0.66, 0.56, z0, z1, "cp wood light", 0.06, jit(rng, 0.97, 1.03))                             # shelf boards
    gl = ("cp glass green", "cp glass yellow", "cp glass blue")
    for x, c, r, h in ((-0.8, gl[0], 0.34, 0.8), (0.0, gl[1], 0.3, 0.72), (0.8, gl[2], 0.3, 0.7)):
        bottle(g, x, 0.0, 2.25, r, h, c)                                                                                 # upper compartment
    bottle(g, -0.85, 0.0, 0.85, 0.34, 0.8, "cp glass lime")
    rev(g, [(0.0, 0.0), (0.28, 0.0), (0.4, 0.12), (0.5, 0.24), (0.5, 0.3), (0.4, 0.3), (0.3, 0.12), (0.0, 0.12)], 20, "cp bowl", m=Tr(0.55, 0.0, 0.85))
    return [p, g], dict(col=[("body", (3.4, 1.5, 3.8), (0, 0, 1.9))],
                        note="one Box proxy for the whole shelf (3.4 x 1.5 x 3.8): the compartments and the notch under the side panels are filled; bottles and bowl are decoration, not pickable items")


def make_bookcase():
    """3.8 x 1.6 x 4.6 studs: tall open bookcase with a thick top board, light front posts, darker side panels, a front base plank, three rows divided by two shelf boards, short
    vertical dividers in the lower two rows, a dark back and 21 coloured books. Meshes: bookcase (wood) and books."""
    rng = random.Random(43)
    p = CP("bookcase", seed=43)
    g = CP("books", seed=44)
    bb(p, -1.9, 1.9, -0.8, 0.8, 4.15, 4.6, "cp wood light", 0.1, jit(rng, 0.98, 1.02))                                  # thick top board
    for sx in (-1, 1):
        xa, xb = (1.45, 1.9) if sx > 0 else (-1.9, -1.45)
        bb(p, xa + 0.04, xb - 0.04, -0.5, 0.74, 0.0, 4.17, "cp wood", 0.06, jit(rng, 0.94, 1.0))                        # side panel
        bb(p, xa, xb, -0.8, -0.46, 0.0, 4.17, "cp wood light", 0.08, jit(rng, 0.96, 1.02))                              # front post
    bb(p, -1.92, 1.92, -0.84, -0.46, 0.0, 0.55, "cp wood light", 0.1, jit(rng, 0.97, 1.0))                              # front base plank, a little proud of the posts
    bb(p, -1.5, 1.5, 0.58, 0.78, 0.4, 4.17, "cp wood deep", 0.03)                                                        # dark back
    for z0, z1 in ((0.4, 0.65), (1.6, 1.85), (2.85, 3.1)):
        bb(p, -1.5, 1.5, -0.7, 0.6, z0, z1, "cp wood light", 0.06, jit(rng, 0.97, 1.03))                                 # shelf boards
    for x, z0, z1 in ((0.25, 1.85, 2.85), (0.05, 0.65, 1.6)):
        bb(p, x - 0.07, x + 0.07, -0.66, 0.6, z0, z1, "cp wood", 0.03)                                                   # short dividers
    rows = {
        3.1: [(-1.15, 0.36, 0.95, "purple"), (-0.78, 0.3, 0.95, "green"), (-0.48, 0.3, 0.82, "teal"), (0.15, 0.5, 0.4, "orange"), (1.1, 0.36, 0.9, "blue")],
        1.85: [(-1.2, 0.36, 0.78, "brown"), (-0.72, 0.46, 0.88, "teal"), (-0.33, 0.2, 0.95, "red"), (0.62, 0.36, 0.9, "navy"), (1.02, 0.36, 0.88, "blue")],
        0.65: [(-1.15, 0.36, 0.88, "navy"), (-0.75, 0.42, 0.86, "green"), (-0.4, 0.3, 0.88, "teal"), (-0.12, 0.2, 0.95, "yellow"), (0.45, 0.3, 0.82, "brown"),
               (0.8, 0.36, 0.84, "orange"), (1.15, 0.3, 0.76, "red")],
    }
    for z0, bks in rows.items():
        for x, w, h, c in bks:
            k = rng.uniform(0.97, 1.03)
            bb(g, x - w / 2, x + w / 2, -0.45, 0.35, z0, z0 + h * k, "cp book " + c, 0.04, jit(rng, 0.97, 1.03))
    return [p, g], dict(col=[("body", (3.8, 1.6, 4.6), (0, 0, 2.3))],
                        note="one Box proxy for the whole bookcase (3.8 x 1.6 x 4.6): the rows are filled; the books are decoration, not pickable items")


def rack_barrel(p, rng, x, zc, R, L=2.4):
    """Barrel lying along y (bulge radius R, length L, ends 0.82 R), its lighter lid with a rim at the front (-Y); no hoops, as on the sheet."""
    def rad(z):
        return R * (0.82 + 0.18 * math.cos(math.pi * z / L))
    zs = [-L / 2 + L * i / 8 for i in range(9)]
    tints = []
    for _ in range(8):                                                                                                # 8 staves of 4 facets, the 4th one a dark seam
        t = jit(rng, 1.0, 1.1)
        tints += [t, t, t, (0.68, 0.64, 0.62)]
    ld, re_ = 0.12, rad(L / 2)
    with p.at(Tr(x, 0, zc) @ Rx(90)):
        rev(p, [(0.0, -L / 2)] + [(rad(z), z) for z in zs], 32, "cp wood dark", tints=tints)
        rev(p, [(re_, L / 2), (0.8 * re_, L / 2)], 32, "cp wood")                                                       # rim
        rev(p, [(0.8 * re_, L / 2), (0.8 * re_, L / 2 - ld)], 32, "cp wood deep")                                       # inner wall of the rim
        rev(p, [(0.8 * re_, L / 2 - ld), (0.0, L / 2 - ld)], 32, "cp wood light")                                       # lid


def make_barrel_rack():
    """5.4 x 2.8 x 5.2 studs: two-tier wooden rack with four corner posts, side beams and front/back rails at two levels, holding two bigger barrels on the top tier and two
    smaller ones below, lying with their lids to the front. Meshes: rack (wood) and barrels."""
    rng = random.Random(45)
    p = CP("rack", seed=45)
    g = CP("barrels-upper", seed=46)
    h = CP("barrels-lower", seed=47)
    for sx in (-1, 1):
        for sy in (-1, 1):
            xa, xb = (2.2, 2.7) if sx > 0 else (-2.7, -2.2)
            ya, yb = (0.9, 1.4) if sy > 0 else (-1.4, -0.9)
            bb(p, xa, xb, ya, yb, 0.0, 5.2, "cp wood", 0.1, jit(rng, 0.94, 1.0))                                         # corner posts rise above the top barrels
    for z0, z1 in ((0.4, 0.9), (2.45, 2.95)):
        for sy in (-1, 1):
            ya, yb = (0.93, 1.37) if sy > 0 else (-1.37, -0.93)
            bb(p, -2.55, 2.55, ya, yb, z0, z1, "cp wood light", 0.1, jit(rng, 0.97, 1.03))                                # front and back rails
        for sx in (-1, 1):
            bb(p, sx * 2.45 - 0.2, sx * 2.45 + 0.2, -1.3, 1.3, z0, z1, "cp wood light", 0.1, jit(rng, 0.95, 1.0))   # side beams, a little proud
    for sx in (-1, 1):
        bb(p, sx * 2.45 - 0.2, sx * 2.45 + 0.2, -0.3, 0.3, 0.0, 0.42, "cp wood dark", 0.06)                               # short foot blocks under the lower side beam
    for q, x, zc, R in ((g, -1.15, 3.83, 1.05), (g, 1.15, 3.83, 1.05), (h, -1.0, 1.57, 0.8), (h, 1.05, 1.57, 0.8)):
        rack_barrel(q, rng, x, zc, R)
    return [p, g, h], dict(col=[("lower tier", (5.4, 2.8, 2.5), (0, 0, 1.25)), ("upper tier", (5.4, 2.8, 2.7), (0, 0, 3.85))],
                        note="two Box proxies, one per tier (5.4 x 2.8 x 2.5 and 5.4 x 2.8 x 2.7): the barrels are filled in and fixed, not pickable or rollable; the posts above the top tier do not collide separately")


def make_bench():
    """6.4 x 1.9 x 2.1 studs: long bench with a thick light top slab, four stubby square legs set in from the ends, a cross brace at each end and a dark stretcher between the ends."""
    rng = random.Random(47)
    p = CP("bench", seed=47)
    bb(p, -3.2, 3.2, -0.95, 0.95, 1.55, 2.1, "cp wood light", 0.1, jit(rng, 0.98, 1.03))                                # thick top slab
    for sx in (-1, 1):
        for sy in (-1, 1):
            bb(p, sx * 2.7 - 0.3, sx * 2.7 + 0.3, sy * 0.55 - 0.3, sy * 0.55 + 0.3, 0.0, 1.6, "cp wood", 0.08, jit(rng, 0.92, 0.99))     # legs
        bb(p, sx * 2.7 - 0.14, sx * 2.7 + 0.14, -0.55, 0.55, 0.7, 1.05, "cp wood dark", 0.05)                          # end brace
    bb(p, -2.7, 2.7, -0.14, 0.14, 0.7, 1.05, "cp wood deep", 0.04)                                                       # stretcher between the ends
    col = [("top", (6.4, 1.9, 0.55), (0, 0, 1.825))] + [(f"leg {i}", (0.6, 0.6, 1.6), (sx * 2.7, sy * 0.55, 0.8)) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)))]
    return [p], dict(col=col, note="Box per body part: the top (6.4 x 1.9 x 0.55) and four leg boxes (0.6 x 0.6 x 1.6); braces and stretcher do not collide")



def make_oven():
    """7 x 5 x 6.4 studs: baking oven. Meshes: stone (base pillars, slab), stone-dome (vault, front arch ring, cap, chimney, lining, coal, logs), fire (flames in
    the opening, and in the lower alcove a dark back with a red shimmer and a heap of ember lumps in five shades from hot orange to charred) and fire-glow (only the glow plane behind the upper flames), so
    the fire can get the game fire kit later."""
    rng = random.Random(51)
    st = CP("stone", seed=51)
    dm = CP("stone-dome", seed=52)
    fire = CP("fire", ao=False, seed=53)
    glow = CP("fire-glow", glow="amber", seed=54)
    zb, zs = 2.9, 2.2                                                                                                   # slab top, pillar top
    cells = ("cp stone", "cp stone light")

    def blk(q, a, b, ya, yb, za, zb_, cell, c=0.12, top=None):
        k = rng.uniform(0.95, 1.05)
        bb(q, a + 0.02, b - 0.02, ya + 0.02, yb - 0.02, za + (0.015 if za > 0 else 0.0), zb_ - 0.015, cell, c, (k, k, k * 0.99), top=top)
    for sx in (-1, 1):                                                                                                  # two pillars: two courses of two blocks
        for za, zz, xs in ((0.0, 1.1, (1.6, 2.45, 3.3)), (1.1, zs, (1.6, 2.15, 3.3))):
            for a, b in zip(xs, xs[1:]):
                a_, b_ = (a, b) if sx > 0 else (-b, -a)
                blk(st, a_, b_, -2.1, 2.1, za, zz, cells[rng.randrange(2)])
    bb(st, -1.6, 1.6, 1.5, 2.1, 0.0, zs, "cp stone", 0.06, (1.02, 1.02, 1.02))                                                          # back of the alcove
    for a, b in ((-3.5, -2.1), (-2.1, -0.5), (-0.5, 1.2), (1.2, 2.5), (2.5, 3.5)):                                     # slab: flat wide blocks, thicker than the pillars
        blk(st, a, b, -2.5, 2.5, zs, zb, cells[rng.randrange(2)], 0.14, top="cp stone light")
    # ---- vault: ellipse Rx x Hz, front arch ring of voussoirs, inner opening hw x rise
    Rx, Hz, hw, rise, N = 2.5, 2.7, 1.25, 1.9, 9

    def pe(rx, hz, t):
        return (rx * math.cos(t), zb + hz * math.sin(t))
    ts = [math.pi * (1 - k / N) for k in range(N + 1)]
    for k in range(N):
        a, b = ts[k], ts[k + 1]
        sub = [a + (b - a) * i / 2 for i in range(3)]
        cell = "cp stone dark" if k < 3 else cells[k % 2]
        q = rng.uniform(0.95, 1.05)
        ring = [pe(hw * 1.1, rise * 1.1, t) for t in sub] + [pe(Rx, Hz, t) for t in reversed(sub)]
        dm.extrude(ring, -1.9, 0.3, cell, (q, q, q))                                                                     # vault shell around the opening
        ring2 = [pe(hw, rise, t) for t in sub] + [pe(Rx, Hz, t) for t in reversed(sub)]
        q = rng.uniform(0.97, 1.05)
        dm.extrude(ring2, -2.2, -1.9, "cp stone light" if k % 2 == 0 else "cp stone", (q, q, q))                         # front voussoirs, flush face at y = -2.2
        lin = [pe(hw, rise, t) for t in sub] + [pe(hw * 1.1, rise * 1.1, t) for t in reversed(sub)]
        dm.extrude(lin, -1.9, 0.3, "cp hearth in", (0.9, 0.88, 0.86))                                                    # warm lining
        wedge = [(0.0, zb), pe(Rx, Hz, a), pe(Rx, Hz, b)]
        dm.extrude(wedge, 0.3, 1.6, cell, (q, q, q), skip=("-y",))                                                       # solid behind the opening
    inner = [pe(hw, rise, t) for t in ts]
    dm.extrude(inner, 0.3, 0.5, "cp hearth in", (0.92, 0.9, 0.88), skip=("+y",))                                         # back wall of the opening
    rev(dm, [(Rx * 0.99 * math.cos(t), zb + Hz * 0.99 * math.sin(t)) for t in [i * math.pi / 2 / 6 for i in range(7)]], 18, "cp stone", m=Tr(0, 1.6, 0), sy=0.32,
        tints=[(0.97, 0.97, 0.97), (1.04, 1.04, 1.03)])                                                                  # rounded back cap
    bb(dm, -1.5, -0.2, 0.3, 1.5, 4.9, 6.4, "cp stone", 0.12, (1.0, 1.0, 1.02), top="cp stone light")                    # chimney
    bb(dm, -1.0, 1.0, -1.9, 0.0, zb, zb + 0.18, "cp coal", 0.06)                                                         # coal bed in the opening
    for y, ln in ((-0.9, 0.8), (-0.4, 0.75)):
        dm.lathe([(0, -ln), (0.2, -ln), (0.2, ln), (0, ln)], 10, "cp wood deep", (1, 1, 1), Tr(0, y, zb + 0.35) @ Ry(90))
    bb(dm, -1.5, 1.5, 1.2, 1.5, 0.0, zs - 0.3, "cp coal", 0.05)                                                          # lower alcove: coal bed and two logs
    bb(dm, -1.5, 1.5, -1.8, 1.2, 0.0, 0.2, "cp coal", 0.05)
    for y in (0.3, 0.8):
        dm.lathe([(0, -1.1), (0.22, -1.1), (0.22, 1.1), (0, 1.1)], 10, "cp wood deep", (1, 1, 1), Tr(0, y, 0.45) @ Ry(90))

    def tongue(x, y, h, w, cell, lean):
        fire.lathe([(0, 0), (0.7 * w, 0.0), (w, 0.22 * h), (0.85 * w, 0.5 * h), (0.5 * w, 0.78 * h), (0.18 * w, 0.93 * h), (0, h)], 9, cell, (1, 1, 1), Tr(x, y, zb + 0.3) @ Ry(lean))
    for x, h, w, lean in ((-0.7, 0.8, 0.3, -10), (-0.3, 1.25, 0.34, -4), (0.2, 1.0, 0.34, 4), (0.65, 0.7, 0.28, 10)):
        tongue(x, -0.7, h, w, "cp fire red", lean)
    for x, h, w, lean in ((-0.4, 0.85, 0.3, -4), (0.3, 0.9, 0.3, 4)):
        tongue(x, -0.9, h, w, "cp fire", lean)
    tongue(0.0, -1.05, 0.6, 0.26, "cp fire yellow", 0)
    arc = [V((x, -0.1, z)) for x, z in [pe(hw * 0.92, rise * 0.92, t) for t in ts]]
    glow.poly(arc, "sky", -Y_)
    glow.poly(arc, "sky", Y_)
    # ---- lower alcove: embers with depth, only in the fire mesh (vertex colours, no glow plane)
    er = random.Random(55)
    bb(fire, -1.5, 1.5, 1.08, 1.19, 0.2, zs - 0.25, "cp ember back", 0.03)                                               # dark back
    fire.extrude([(0.95 * math.cos(math.pi * k / 10), 0.45 + 0.95 * math.sin(math.pi * k / 10)) for k in range(11)], 1.03, 1.1, "cp ember deep")          # red shimmer on the back
    cy, rx, ry, rz = 0.1, 1.28, 0.92, 0.46                                                                               # heap: a dark red mound covered with lumps, it covers the two logs almost completely
    rev(fire, [(math.cos(math.pi * k / 10), math.sin(math.pi * k / 10)) for k in range(6)], 14, "cp ember deep", m=Tr(0, cy, 0.19) @ Sc(rx, ry, rz))
    n = 40
    for i in range(n):
        d, a = math.sqrt((i + 0.5) / n), i * 2.39996                                                                     # sunflower spread over the mound
        x, y, z = rx * d * math.cos(a), cy + ry * d * math.sin(a), 0.19 + rz * math.sqrt(1 - d * d)
        r = er.uniform(0.13, 0.2)
        heat = 1.05 - 0.85 * d + er.uniform(-0.28, 0.22)                                                                 # hot in the middle, dark at the rim
        cell = "cp ember hot" if heat > 0.85 else "cp ember" if heat > 0.55 else "cp ember red" if heat > 0.3 else "cp ember deep" if heat > 0.12 else "cp ember back"
        with fire.at(Tr(max(-1.38, min(1.38, x)), min(y, 0.86), z + 0.04) @ Rz(er.uniform(0, 90)) @ Ry(er.uniform(-25, 25))):
            bb(fire, -r, r, -r * 0.85, r * 0.85, -r * 0.75, r * 0.75, cell, r * 0.4)
    return [st, dm, fire, glow], dict(col=[("base", (7.0, 5.0, 2.9), (0, 0, 1.45)), ("dome", (5.0, 4.6, 2.7), (0, 0.1, 4.25)), ("chimney", (1.3, 1.2, 1.5), (-0.85, 0.9, 5.65))],
                                      note="three Box proxies: base with slab (7 x 5 x 2.9, the lower alcove is filled in), dome (5 x 4.6 x 2.7, the opening is not carved out) and the chimney (1.3 x 1.2 x 1.5); "
                                           "flames and the embers of the lower alcove only in the mesh fire, the glow plane behind the upper flames only in fire-glow; neither collides")


def make_workbench():
    """7 x 3.9 x 4.85 studs: smith's workbench. Thick warm-wood top, four thick legs, side rails, a low shelf with a front rail, an iron anvil on top (left; tapered
    round horn to -X, wedge heel to +X, waisted body, dark splayed foot with a gap in the middle), a pair of tongs at the back
    right and a small wooden toolbox on the floor in front."""
    rng = random.Random(61)
    p = CP("workbench", seed=61)
    bb(p, -3.5, 3.5, -1.8, 1.8, 2.7, 3.3, "cp wood light", 0.12, jit(rng, 0.98, 1.03))                                   # thick top
    for sx in (-1, 1):
        for sy in (-1, 1):
            bb(p, sx * 3.0 - 0.4, sx * 3.0 + 0.4, sy * 1.15 - 0.4, sy * 1.15 + 0.4, 0.0, 2.75, "cp wood", 0.1, jit(rng, 0.9, 0.97))      # legs
        bb(p, sx * 3.0 - 0.15, sx * 3.0 + 0.15, -0.9, 0.9, 2.05, 2.5, "cp wood dark", 0.05)                             # side rails
    bb(p, -2.7, 2.7, -1.15 - 0.12, -1.15 + 0.12, 1.7, 2.1, "cp wood dark", 0.05)                                         # front rail under the top
    bb(p, -2.7, 2.7, 1.15 - 0.12, 1.15 + 0.12, 1.7, 2.1, "cp wood dark", 0.05)
    bb(p, -2.65, 2.65, -1.0, 1.0, 0.95, 1.3, "cp wood dark", 0.06)                                                       # low shelf
    bb(p, -2.7, 2.7, -1.22, -0.96, 1.2, 1.55, "cp wood", 0.05, jit(rng, 0.95, 1.0))                                      # front rail of the shelf
    bb(p, -1.9, -0.4, -0.5, 0.3, 1.3, 1.55, "cp wood deep", 0.05)                                                        # tools resting on the shelf
    bb(p, 0.6, 2.1, -0.4, 0.4, 1.3, 1.5, "cp iron", 0.05)
    # ---- anvil (left of the middle): splayed foot, concave waist, face, round horn to -X, wedge heel to +X
    ax = -0.6
    for s in (-1, 1):                                                                                                    # two splayed toes with a gap between them
        def toe(a, b, hy, z, c):
            return rect_ring(ax + min(s * a, s * b), ax + max(s * a, s * b), hy, z, c)
        loft(p, [toe(0.36, 1.1, 0.7, 3.29, 0.1), toe(0.36, 1.1, 0.7, 3.42, 0.1), toe(0.2, 0.86, 0.6, 3.62, 0.09)], "cp iron")
    body = [(0.93, 0.63, 3.55), (0.7, 0.53, 3.74), (0.52, 0.45, 3.93), (0.46, 0.42, 4.08), (0.54, 0.44, 4.18), (0.78, 0.5, 4.28), (1.04, 0.58, 4.38)]
    loft(p, [rect_ring(ax - hx, ax + hx, hy, z, 0.09) for hx, hy, z in body], ["cp iron", "cp iron", "cp stone dark", "cp stone dark", "cp stone", "cp stone"])
    bb(p, ax - 1.1, ax + 1.1, -0.64, 0.64, 4.34, 4.85, "cp stone", 0.07, (1.04, 1.04, 1.06), top="cp stone light")       # face
    horn = [(1.04, 0.54, 0.23, 4.59), (1.3, 0.5, 0.215, 4.6), (1.6, 0.41, 0.18, 4.63), (1.88, 0.28, 0.135, 4.67), (2.06, 0.17, 0.085, 4.7), (2.14, 0.08, 0.04, 4.71)]
    loft(p, [[(ax - d, ry * math.cos(math.pi * k / 6), z + rz * math.sin(math.pi * k / 6)) for k in range(12)] for d, ry, rz, z in horn], "cp stone light")
    heel = [(1.04, 0.56, 4.39, 4.82), (1.4, 0.49, 4.57, 4.82), (1.75, 0.4, 4.71, 4.82)]
    loft(p, [[(ax + d, -hy, zl), (ax + d, hy, zl), (ax + d, hy, zu), (ax + d, -hy, zu)] for d, hy, zl, zu in heel], "cp stone", (1.02, 1.02, 1.04))
    # ---- tongs at the back right
    p.sweep([(2.2, 1.1, 3.3), (2.45, 1.1, 4.5)], 0.13, 0.13, "cp lamp light", chamfer=0.2)
    p.sweep([(2.45, 1.1, 3.3), (2.7, 1.1, 4.4)], 0.13, 0.13, "cp lamp", chamfer=0.2)
    bb(p, 2.1, 2.7, 0.9, 1.3, 3.3, 3.5, "cp wood deep", 0.05)
    # ---- toolbox on the floor in front
    bb(p, 0.4, 2.1, -2.1, -1.4, 0.0, 0.85, "cp wood light", 0.1, jit(rng, 0.98, 1.03))
    bb(p, 1.0, 1.5, -2.14, -1.34, 0.8, 1.0, "cp wood dark", 0.06)                                                        # handle
    col = [("top", (7.0, 3.6, 0.6), (0, 0, 3.0)), ("anvil", (2.2, 1.4, 1.55), (-0.6, 0, 4.07))] + \
          [(f"leg {i}", (0.8, 0.8, 2.7), (sx * 3.0, sy * 1.15, 1.35)) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)))]
    return [p], dict(col=col, note="Box per body part: the top (7 x 3.6 x 0.6), four leg boxes (0.8 x 0.8 x 2.7) and the anvil (2.2 x 1.4 x 1.55: foot, waist and face; horn and heel are not boxed); shelf, rails, tongs and the toolbox do not collide")


def make_tool_set():
    """3.2 x 0.4 x 5.8 studs: two upright tools side by side, a spade with a rounded D-grip (left) and a square shovel with a rounded U-grip (right), standing on their blades.
    Round warm orange-wood handles and grips, pink-grey steel blades with a tapering socket."""
    p = CP("tool-set", ao=False, seed=62)                                                                                 # no baked AO: ends buried in a joint would turn black
    xl, xr = -0.95, 0.95
    for x, zt, k in ((xl, 4.96, 1.0), (xr, 5.08, 0.97)):
        rev(p, [(0.165, 1.9), (0.165, 4.6), (0.125, zt)], 10, "cp crate light", (k, k, k), m=Tr(x, 0, 0))                  # handle shaft, both ends inside other parts
        rev(p, [(0, 0.55), (0.09, 0.62), (0.2, 1.5), (0.2, 2.02), (0.15, 2.1)], 12, "cp lamp light", (0.86, 0.86, 0.88), m=Tr(x, 0, 0))    # steel socket running out on the blade
    d_grip = [(0.0, 4.85), (0.92, 5.66), (-0.92, 5.66)]                                                                   # rounded triangle, outer half width 0.75
    tube(p, [(xl + a, z) for a, z in round_path(d_grip, (0.18, 0.2, 0.2), closed=True)], 0.14, "cp crate light", closed=True)
    u_grip = [(-0.56, 5.665), (-0.56, 5.06), (0.56, 5.06), (0.56, 5.665)]
    tube(p, [(xr + a, z) for a, z in round_path(u_grip, (0, 0.32, 0.32, 0))], 0.14, "cp crate light", tint=(0.97, 0.97, 0.97))
    spade = [(-0.54, 1.55), (0.54, 1.55), (0.58, 1.1), (0.52, 0.68), (0.38, 0.32), (0.2, 0.09), (0.0, 0.0), (-0.2, 0.09), (-0.38, 0.32), (-0.52, 0.68), (-0.58, 1.1)]
    p.extrude([(xl + a, z) for a, z in spade], -0.08, 0.08, "cp lamp light", (1, 1, 1))
    sq = [(-0.6, 1.5), (0.6, 1.5), (0.55, 0.25), (0.48, 0.07), (0.34, 0.0), (-0.34, 0.0), (-0.48, 0.07), (-0.55, 0.25)]
    p.extrude([(xr + a, z) for a, z in sq], -0.08, 0.08, "cp lamp light", (1.06, 1.04, 1.04))
    return [p], dict(col=[("spade", (1.2, 0.3, 5.8), (-0.95, 0, 2.9)), ("shovel", (1.2, 0.3, 5.8), (0.95, 0, 2.9))],
                     note="two thin Box proxies, one per tool (1.2 x 0.3 x 5.8); the tools are fixed upright, not pickable; the grips are boxed with the handle (the D-grip is up to 0.16 wider per side)")


def make_bucket():
    """2.4 x 2.4 x 2.45 studs: stubby wood stave bucket, slightly wider at the top, two blue-grey hoops, two raised ear staves at the sides, open top."""
    p = CP("bucket", seed=63)
    H, R0, R1, t = 2.3, 0.98, 1.2, 0.18

    def r(z):
        return R0 + (R1 - R0) * z / H
    stave = [(1.0, 1.0, 1.0), (0.93, 0.93, 0.92), (1.05, 1.05, 1.04), (0.97, 0.97, 0.96)]
    rev(p, [(0, 0), (R0, 0), (R1, H)], 24, "cp wood", tints=stave)                                                       # bottom and outer staves
    rev(p, [(R1, H), (R1, H + 0.0), (R1 - t, H)], 24, "cp wood light")                                                   # rim
    rev(p, [(R1 - t, H), (R0 - t, 0.25)], 24, "cp wood dark", tints=stave)                                               # inner wall
    rev(p, [(R0 - t, 0.25), (0, 0.25)], 24, "cp wood deep")                                                              # inner floor
    for z0, z1 in ((0.4, 0.62), (1.62, 1.84)):                                                                          # hoops
        rev(p, [(r(z0) - 0.02, z0), (r(z0) + 0.06, z0), (r(z1) + 0.06, z1), (r(z1) - 0.02, z1)], 24, "cp iron", closed=True)
    for s in (-1, 1):                                                                                                    # raised ear staves
        bb(p, s * 1.0 - 0.2, s * 1.0 + 0.2, -0.3, 0.3, H - 0.05, H + 0.14, "cp wood light", 0.06)
    ring = [(R1 * math.cos(math.pi * k / 6), R1 * math.sin(math.pi * k / 6)) for k in range(12)]
    ring0 = [(R0 * math.cos(math.pi * k / 6), R0 * math.sin(math.pi * k / 6)) for k in range(12)]
    pts = [(x, y, 0.0) for x, y in ring0] + [(x, y, H + 0.14) for x, y in ring]
    return [p], dict(hull=[("body", pts)], note="one 12-gon Hull (radius 0.98 at the foot, 1.2 at the top, 2.44 high); the opening is not carved out")


def make_signpost():
    """3.9 x 0.87 x 6.4 studs: thick square post with a rounded top, an upper arrow board pointing to +X and a shorter lower board with rounded ends, nail heads."""
    p = CP("signpost", seed=71)
    bb(p, -0.3, 0.3, -0.3, 0.3, 0, 6.4, "cp wood dark", 0.22, (1.0, 0.99, 0.98))                                          # post, big chamfers read as rounded
    cut = 0.2
    arrow = [(-1.95 + cut, 4.3), (1.4, 4.3), (1.95, 4.9), (1.4, 5.5), (-1.95 + cut, 5.5), (-1.95, 5.5 - cut), (-1.95, 4.3 + cut)]
    p.extrude(arrow, -0.52, -0.16, "cp wood light", (1, 1, 1))                                                          # upper arrow board in front of the post
    bb(p, -1.95, 1.25, -0.5, -0.14, 3.05, 4.0, "cp wood", 0.17, (1.02, 1.0, 0.99))                                      # lower board, rounded ends
    for x, z, y in ((-1.45, 4.9, -0.52), (0.95, 4.9, -0.52), (-1.45, 3.52, -0.5), (0.7, 3.52, -0.5)):
        bb(p, x - 0.12, x + 0.12, y - 0.05, y + 0.02, z - 0.12, z + 0.12, "cp iron", 0.05)                              # nail heads
    return [p], dict(col=[("post", (0.6, 0.6, 6.4), (0, 0, 3.2)), ("boards", (3.9, 0.4, 2.45), (0, -0.33, 4.28))],
                     note="Box post (0.6 x 0.6 x 6.4) and one Box for both boards (3.9 x 0.4 x 2.45, the gap between them is filled)")


def make_shop_sign():
    """5.0 x 0.7 x 5.3 studs: free-standing frame of two posts with a top crossbar and small foot crossbars, a dark sign board hanging from two iron loops, a relief beer mug with foam."""
    p = CP("shop-sign", seed=72)
    for sx in (-1, 1):
        x = sx * 2.05
        bb(p, x - 0.27, x + 0.27, -0.27, 0.27, 0, 5.3, "cp wood", 0.2, jit(random.Random(5 + sx), 0.97, 1.03))              # posts
        bb(p, x - 0.45, x + 0.45, -0.3, 0.3, 0.5, 1.0, "cp wood light", 0.14)                                              # foot cross piece (the post passes through)
    bb(p, -2.4, 2.4, -0.25, 0.25, 4.55, 5.05, "cp wood light", 0.17)                                                      # top crossbar, sticks out past the posts
    bb(p, -1.75, 1.75, -0.1, 0.12, 1.15, 4.1, "cp sign board", 0.12, (1.0, 0.98, 0.97))                                   # hanging board
    bb(p, -1.8, 1.8, -0.14, 0.14, 1.05, 1.3, "cp wood dark", 0.08)                                                        # board bottom rail
    for x in (-1.05, 1.05):
        bb(p, x - 0.09, x + 0.09, -0.07, 0.07, 4.1, 4.56, "cp iron", 0.04)                                                # iron strap from the bar to the board
    my = -0.22                                                                                                             # mug front plane: the board front face
    with p.at(Tr(-0.15, my, 0)):
        rev(p, [(0.0, 1.55), (0.8, 1.55), (0.86, 3.0), (0.0, 3.0)], 18, "cp beer", tints=[(1, 1, 1), (0.93, 0.93, 0.92), (1.05, 1.04, 1.02), (0.97, 0.96, 0.95)], sy=0.32)
        rev(p, [(0.0, 3.0), (0.86, 3.0), (0.9, 3.12), (0.0, 3.12)], 18, "cp foam", sy=0.32)                                # glass rim
        for cx, cz, r in ((-0.5, 3.3, 0.42), (0.0, 3.45, 0.5), (0.5, 3.3, 0.42), (0.2, 3.25, 0.4)):
            blob(p, cx, 0.0, cz, r, r * 0.4, r * 0.8, "cp foam", 10, 5)                                                    # foam
        tube(p, round_path([(0.82, 2.8), (1.55, 2.8), (1.55, 1.95), (0.82, 1.95)], [0, 0.4, 0.4, 0], 5), 0.17, "cp beer dark", 6)   # D handle
    return [p], dict(col=[("post-left", (0.9, 0.6, 5.3), (-2.05, 0, 2.65)), ("post-right", (0.9, 0.6, 5.3), (2.05, 0, 2.65)), ("board", (3.6, 0.3, 3.0), (0, 0, 2.6))],
                     note="two Box posts (0.9 x 0.6 x 5.3 with the foot cross pieces) and a Box for the hanging board; the passage between the posts is open below the board")


def make_notice_board():
    """6.3 x 0.9 x 5.0 studs: two thick posts with a log-like gable roof (rounded ends), a brown board with a bottom ledge and eight cream notes pinned on it."""
    p = CP("notice-board", seed=73)
    for sx in (-1, 1):
        bb(p, sx * 2.75 - 0.3, sx * 2.75 + 0.3, -0.4, 0.4, 0, 4.0, "cp wood", 0.2, jit(random.Random(8 + sx), 0.97, 1.02))
    p.extrude([(-2.45, 0.95), (2.45, 0.95), (2.45, 3.95), (0, 4.5), (-2.45, 3.95)], -0.05, 0.3, "cp wood dark", (1, 1, 1))     # board with a gable top
    bb(p, -2.45, 2.45, -0.5, 0.25, 0.85, 1.4, "cp wood light", 0.16)                                                          # ledge
    bb(p, -2.45, 2.45, -0.1, 0.25, 3.55, 3.9, "cp wood", 0.12)                                                                # inner top rail
    bb(p, -2.45, -2.1, -0.1, 0.25, 1.3, 3.6, "cp wood", 0.1)                                                                  # inner side rails
    bb(p, 2.1, 2.45, -0.1, 0.25, 1.3, 3.6, "cp wood", 0.1)
    path = round_path([(-2.75, 3.75), (0.0, 4.7), (2.75, 3.75)], [0, 1.0, 0], 8)
    with p.at(Tr(0, 0.0, 0)):
        tube(p, path, 0.32, "cp wood light", 10)                                                                           # gable roof logs (rounded ends)
    notes = [(-1.55, 2.95, 0.95, 1.1, -4), (-0.4, 3.1, 0.7, 0.55, 6), (0.75, 2.95, 0.85, 1.15, -3), (1.9, 3.0, 0.8, 0.9, 5),
             (-1.5, 1.85, 1.05, 1.0, 3), (-0.35, 2.05, 0.9, 1.5, -2), (0.85, 1.8, 0.85, 1.05, 4), (1.65, 1.95, 0.85, 1.3, -5)]
    rng = random.Random(3)
    for i, (cx, cz, w, h, a) in enumerate(notes):
        with p.at(Tr(cx, 0, cz) @ Ry(a)):
            bb(p, -w / 2, w / 2, -0.19 - 0.012 * i, -0.06, -h / 2, h / 2, "cp paper" if i % 3 else "cp paper dark", 0.04, jit(rng, 0.94, 1.04))
        with p.at(Tr(cx, 0, cz + h * 0.4) @ Ry(a)):
            bb(p, -0.08, 0.08, -0.25 - 0.012 * i, -0.17 - 0.012 * i, -0.08, 0.08, "cp fruit red" if i % 2 else "cp iron", 0.03)       # pin
    return [p], dict(col=[("post-left", (0.6, 0.8, 4.0), (-2.75, 0, 2.0)), ("post-right", (0.6, 0.8, 4.0), (2.75, 0, 2.0)), ("board", (5.0, 0.4, 3.6), (0, 0.05, 2.7))],
                     note="two Box posts and one Box for the board and notes (5.0 x 0.4 x 3.6); the roof logs are not boxed; decoration only, no quest function")


def soft_block(p, lo, hi, cell, r, tint=(1, 1, 1), top=None):
    """Box lo..hi with rounded edges and corners: 3 x 3 quads per side whose outer rows lie on a radius r (108 triangles)."""
    inner = [(a + r, b - r) for a, b in zip(lo, hi)]
    for k in range(3):
        u, v = [j for j in range(3) if j != k]
        for s in (-1, 1):
            def pt(i, j):
                d, q = [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]
                d[k], d[u], d[v] = s, (-1, 0, 0, 1)[i], (-1, 0, 0, 1)[j]
                q[k], q[u], q[v] = inner[k][s > 0], inner[u][i > 1], inner[v][j > 1]
                return V(q) + V(d).normalized() * r
            for i in range(3):
                for j in range(3):
                    n = [0.0, 0.0, 0.0]
                    n[k], n[u], n[v] = s, (i - 1) * 0.5, (j - 1) * 0.5
                    p.poly([pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j + 1)], top if top and k == 2 and s > 0 else cell, V(n), tint)


def make_hay_bales():
    """5.7 x 3.6 x 3.4 studs: two layers of squarish bright yellow bales, two large ones below and two smaller ones on top; the bindings are shallow grooves in the same hue."""
    p = CP("hay-bales", seed=74)
    rng = random.Random(11)
    gap, sink = 0.1, 0.13                                                                       # groove width at its bottom, groove depth
    # x0, x1, y0, y1, z0, z1, parts in x, parts in y (a groove runs around the bale between two parts)
    for x0, x1, y0, y1, z0, z1, nx, ny in ((-2.85, 0.01, -1.8, 1.74, 0.0, 1.7, 2, 2), (-0.01, 2.85, -1.72, 1.8, 0.0, 1.68, 2, 2),
                                           (-1.5, 0.21, -1.3, 1.45, 1.67, 3.35, 1, 2), (0.19, 1.9, -1.2, 1.55, 1.67, 3.4, 1, 2)):
        t = jit(rng, 0.98, 1.0)
        bb(p, x0 + sink, x1 - sink, y0 + sink, y1 - sink, z0 + sink, z1 - sink, "cp straw dark", 0.1, t)                     # core: only its strips in the grooves are visible
        wx, wy = (x1 - x0 - gap * (nx - 1)) / nx, (y1 - y0 - gap * (ny - 1)) / ny
        for i in range(nx):
            for j in range(ny):
                a, b = x0 + i * (wx + gap), y0 + j * (wy + gap)
                soft_block(p, (a, b, z0), (a + wx, b + wy, z1), "cp straw", 0.2, t, top="cp straw light")
    return [p], dict(col=[("lower-layer", (5.7, 3.6, 1.7), (0, 0, 0.85)), ("upper-layer", (3.4, 2.85, 1.7), (0.2, 0.125, 2.55))],
                     note="two Box proxies, one per layer (lower 5.7 x 3.6, upper 3.4 x 2.85 studs, 1.7 high each); the grooves and rounded corners are filled")


def make_market_table():
    """6.0 x 3.7 x 2.55 studs: low market table, thick light top on four square corner legs with dark rails, a cream cloth runner laid across it whose ends hang over the front and the back in a point."""
    rng = random.Random(81)
    p = CP("market-table", seed=81)
    c = CP("cloth", seed=82)
    bb(p, -3.0, 3.0, -1.62, 1.62, 1.85, 2.5, "cp wood light", 0.09, jit(rng, 0.99, 1.02))                                # thick top
    for sx in (-1, 1):
        for sy in (-1, 1):
            bb(p, sx * 2.55 - 0.33, sx * 2.55 + 0.33, sy * 1.2 - 0.33, sy * 1.2 + 0.33, 0.0, 1.9, "cp wood", 0.07, jit(rng, 0.96, 1.05))   # corner legs
        bb(p, sx * 2.55 - 0.13, sx * 2.55 + 0.13, -1.0, 1.0, 1.3, 1.88, "cp wood dark", 0.05)                            # end rails
    for sy in (-1, 1):
        bb(p, -2.4, 2.4, sy * 1.2 - 0.13, sy * 1.2 + 0.13, 1.3, 1.88, "cp wood dark", 0.05)                              # long rails
    # ---- runner: one sheet per hanging end (folds grow downwards) and the flat part on the top
    x0, w, t = -1.3, 2.05, 0.05
    us = (0.0, 0.14, 0.28, 0.42, 0.54, 0.68, 0.82, 1.0)
    zb = (1.42, 1.36, 1.27, 1.0, 0.68, 1.0, 1.32, 1.42)                                                                  # lower edge with the point right of the middle
    fold = (0.0, 0.05, 0.0, 0.03, 0.12, 0.02, 0.06, 0.0)
    yo = 1.65
    for s in (-1, 1):
        def q(i, k, d):                                                                                                  # k = 0 upper edge, 1 bend, 2 lower edge; d = distance off the table side
            z = (2.5 + t, 2.4, zb[i])[k]
            y = (yo - 0.08, yo + 0.0, yo + 0.02 + fold[i])[k]
            return V((x0 + w * us[i], s * (y + (d if k else 0.0)), z - (0.0 if k or d else t)))
        for i in range(len(us) - 1):
            k_ = 0.95 if i % 2 else 1.02
            for k in (0, 1):
                n = V((0, s, 0.8 if k == 0 else 0))
                c.poly([q(i, k, t), q(i + 1, k, t), q(i + 1, k + 1, t), q(i, k + 1, t)], "cp cloth", n, (k_, k_, k_))
                c.poly([q(i, k, 0), q(i + 1, k, 0), q(i + 1, k + 1, 0), q(i, k + 1, 0)], "cp cloth", -n, (0.85, 0.85, 0.86))
            c.poly([q(i, 2, 0), q(i + 1, 2, 0), q(i + 1, 2, t), q(i, 2, t)], "cp cloth", V((0, 0, -1)), (0.9, 0.9, 0.9))
        for i, sx in ((0, -1), (len(us) - 1, 1)):
            for k in (0, 1):
                c.poly([q(i, k, 0), q(i, k + 1, 0), q(i, k + 1, t), q(i, k, t)], "cp cloth", V((sx, 0, 0)), (0.93, 0.93, 0.93))
    ye = yo - 0.08
    c.poly([V((x0, -ye, 2.5 + t)), V((x0 + w, -ye, 2.5 + t)), V((x0 + w, ye, 2.5 + t)), V((x0, ye, 2.5 + t))], "cp cloth", V((0, 0, 1)))
    for x, sx in ((x0, -1), (x0 + w, 1)):
        c.poly([V((x, -ye, 2.5)), V((x, ye, 2.5)), V((x, ye, 2.5 + t)), V((x, -ye, 2.5 + t))], "cp cloth", V((sx, 0, 0)), (0.93, 0.93, 0.93))
    col = [("top", (6.0, 3.24, 0.65), (0, 0, 2.175))] + [(f"leg {i}", (0.66, 0.66, 1.85), (sx * 2.55, sy * 1.2, 0.925)) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)))]
    return [p, c], dict(col=col, note="Box per body part: the top (6 x 3.24 x 0.65) and four leg boxes (0.66 x 0.66 x 1.85); rails and cloth do not collide")


def rope(p, path, r, cell, twist=17.0, sides=9):
    """Twisted rope of radius r along a 3D path (never vertical): three strands as lobes that wind along the path, darker in the grooves, both ends capped."""
    path = [V(q) for q in path]
    n, rings = len(path), []
    for i, c in enumerate(path):
        t = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        a = t.cross(V((0, 0, 1))).normalized()
        b = a.cross(t)
        ring = []
        for k in range(sides):
            f = 2 * math.pi * k / sides + math.radians(twist * i)                                                         # the ring turns with the path: grooves are clean spirals
            lobe = 0 if k % 3 == 0 else 1                                                                                 # every third point lies in a groove
            ring.append((c + (a * math.cos(f) + b * math.sin(f)) * r * (0.8 + 0.2 * lobe), lobe))
        rings.append(ring)
    ids = [[p.vert(v, tuple((0.7 + 0.33 * l) * w for w in (1, 0.99, 0.97))) for v, l in ring] for ring in rings]           # shared vertices: smooth shading, the strands wind around
    for i in range(n - 1):
        for k in range(sides):
            j = (k + 1) % sides
            p.face((ids[i][j], ids[i][k], ids[i + 1][k], ids[i + 1][j]), cell, [(0.5, 0.5)] * 4)
    p.poly([v for v, _l in rings[0]], cell, path[0] - path[1], (0.8, 0.76, 0.7))
    p.poly([v for v, _l in rings[-1]], cell, path[-1] - path[-2], (0.8, 0.76, 0.7))


def make_rope():
    """2.9 x 2.9 x 1.2 studs: coil of thick twisted rope, three loose loops on top of each other, the inner end turned into the middle, the outer end comes out on the right and lies across the front with its cut end."""
    p = CP("rope-coil", seed=83)
    e = CP("rope-end", seed=84)
    r = 0.21
    keys = [(0.0, 0.0, 0.0, 1.22, r), (0.7, 0.0, 0.0, 1.22, r), (1.05, 0.0, 0.0, 1.0, 0.58), (1.7, 0.1, 0.02, 1.0, 0.6), (2.05, 0.02, 0.0, 1.12, 0.96), (2.75, -0.08, 0.0, 1.12, 0.985),
            (3.1, 0.0, 0.0, 0.74, 0.85), (3.6, 0.0, 0.0, 0.7, 0.66)]                                                      # turns, centre x, y, loop radius, height

    def at(t):
        for (t0, *a), (t1, *b) in zip(keys, keys[1:]):
            if t <= t1 + 1e-9:
                f = (t - t0) / (t1 - t0)
                f = f * f * (3 - 2 * f)
                x, y, R, z = [u + (v - u) * f for u, v in zip(a, b)]
                g = math.radians(60 + 360 * t)
                return (x + R * math.cos(g), y + R * math.sin(g), z)
    rope(p, [at(3.6 * i / 126) for i in range(127)], r, "cp rope light")
    end = []
    for i in range(27):
        f = i / 26
        g = math.radians(40 - 114 * f)
        R = 1.0 + 0.24 * min(1.0, f * 2.0)
        end.append((R * math.cos(g), R * math.sin(g), 0.6 - 0.03 * f))
    rope(e, end, r * 0.95, "cp rope light")
    low = min(v.z for v in p.co)                                                                                         # the lobes do not reach the full radius: set the coil down on z = 0
    for q in (p, e):
        q.co = [v - V((0, 0, low)) for v in q.co]
    pts = [(1.43 * math.cos(math.pi * k / 6), 1.43 * math.sin(math.pi * k / 6), z) for z in (0.0, 1.19) for k in range(12)]
    return [p, e], dict(hull=[("coil", pts)], note="one 12-gon Hull around the coil (radius 1.43, 1.19 high); the hole in the middle is filled")


WALL_WAIVE = "origin off ground centre"      # wall and hanging props: the pivot sits on the back face, not in the middle of the footprint (DEF.PIVOTS)


def make_wall_lantern():
    """1.55 x 3.8 x 4.4 studs: wooden wall post on two pegs, a round metal arm away from the wall with a ball end and a curved brace, a square flared lantern hanging from it. Pivot on the wall (y = 0).
    Meshes: wall-lantern (wood, metal and the orange rims of the panes) and lantern-glow (Neon core of each pane)."""
    p = CP("wall-lantern", seed=85)
    g = CP("lantern-glow", glow="lantern", seed=86)
    out = Rz(-90)                                                                                                        # local +x = away from the wall (-Y)
    lx = 2.98                                                                                                            # lantern axis
    with p.at(out):
        bb(p, 0.14, 0.72, -0.28, 0.28, 0.75, 4.12, "cp wood", 0.13)                                                      # wall post
        bb(p, 0.1, 0.76, -0.32, 0.32, 3.98, 4.4, "cp wood light", 0.15)                                                  # its rounded head
        for z in (1.1, 3.7):
            rev(p, [(0, 0), (0.2, 0), (0.2, 0.3), (0, 0.3)], 12, "cp lamp", m=Tr(0, 0, z) @ Ry(90))                       # pegs into the wall
            for s in (-1, 1):
                blob(p, 0.45, s * 0.28, z, 0.17, 0.1, 0.17, "cp wood light" if z < 2 else "cp lamp light", 10, 6)          # bolt heads on both sides
        rev(p, [(0.17, 0.5), (0.17, 3.1)], 12, "cp lamp light", m=Tr(0, 0, 3.7) @ Ry(90))                                    # arm
        for a in (0.78, 2.7):
            rev(p, [(0.16, a), (0.23, a), (0.23, a + 0.13), (0.16, a + 0.13)], 12, "cp lamp", m=Tr(0, 0, 3.7) @ Ry(90))    # collars
        blob(p, 3.14, 0, 3.7, 0.27, 0.27, 0.27, "cp lamp light", 14, 8)                                                   # ball end
        tube(p, round_path([(0.72, 1.85), (0.98, 3.0), (1.95, 3.66)], [0, 0.95, 0], 8), 0.11, "cp lamp warm", 8)          # curved brace
        blob(p, 0.84, 0, 1.86, 0.17, 0.17, 0.2, "cp wood", 10, 6)                                                        # brace foot
        rev(p, [(0.07, 2.62), (0.07, 3.45)], 8, "cp lamp", m=Tr(lx, 0, 0))                                                # hanger
        blob(p, lx, 0, 3.18, 0.14, 0.14, 0.12, "cp lamp light", 10, 6)
        blob(p, lx, 0, 2.86, 0.19, 0.19, 0.15, "cp lamp light", 10, 6)

    def sq(h, z):
        return [V((sx * h, sy * h, z)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    with p.at(out @ Tr(lx, 0, 0)):
        prof = [(0.7, 1.98), (0.77, 2.03), (0.77, 2.13), (0.7, 2.2), (0.15, 2.74)]                                       # hipped roof
        rs = [sq(*q) for q in prof]
        p.poly(rs[0], "cp lamp", V((0, 0, -1)))
        p.poly(rs[-1], "cp lamp light", V((0, 0, 1)))
        for k, (a, b) in enumerate(zip(rs, rs[1:])):
            for i in range(4):
                j = (i + 1) % 4
                m = (a[i] + a[j]) / 2
                p.poly([a[i], a[j], b[j], b[i]], "cp lamp light" if k == 3 else "cp lamp", V((m.x, m.y, -0.3 if k == 0 else 0.4)))
        r0, r1, z0, z1 = 0.47, 0.6, 0.56, 2.0                                                                            # flared body, wider at the top
        bb(p, -0.57, 0.57, -0.57, 0.57, 0.4, 0.58, "cp lamp warm", 0.06)                                                 # tray
        for sx in (-1, 1):
            for sy in (-1, 1):
                p.sweep([(sx * r0, sy * r0, z0 - 0.04), (sx * r1, sy * r1, z1)], 0.14, 0.14, "cp lamp warm", chamfer=0.2)
        blob(p, 0, 0, 0.27, 0.16, 0.16, 0.16, "cp lamp light", 10, 6)                                                    # finial
        rev(p, [(0, 0.0), (0.08, 0.05), (0.1, 0.18)], 8, "cp lamp")
        for i in range(4):                                                                                               # panes: two orange rims (vertex colour) step out to a Neon core
            rot = Rz(90 * i)

            def pt(u, v, d):
                h = r0 + (r1 - r0) * v
                return V((u * h, -h - d, z0 + (z1 - z0) * v))
            frames = [[pt(*c_) for c_ in ((-m, lo, d), (m, lo, d), (m, hi, d), (-m, hi, d))] for m, lo, hi, d in ((1.0, 0.0, 1.0, -0.06), (0.74, 0.12, 0.88, -0.02), (0.5, 0.24, 0.76, 0.03))]
            with p.at(rot):
                for a, b, cell in ((frames[0], frames[1], "cp fire"), (frames[1], frames[2], "cp ember hot")):
                    for k in range(4):
                        j = (k + 1) % 4
                        p.poly([a[k], a[j], b[j], b[k]], cell, V((0, -1, 0)))
            with g.at(out @ Tr(lx, 0, 0) @ rot):
                g.poly(frames[2], "sky", V((0, -1, 0)))
    return [p, g], dict(waive=WALL_WAIVE, col=[("post", (0.72, 0.81, 3.65), (0, -0.405, 2.575)), ("arm", (0.62, 2.7, 0.62), (0, -2.12, 3.7)), ("lamp", (1.54, 1.54, 2.75), (0, -lx, 1.375))],
                        note="three Box proxies: wall post (0.72 x 0.81 x 3.65), arm (0.62 x 2.7 x 0.62) and lantern (1.54 x 1.54 x 2.75); the brace does not collide; the mesh lantern-glow is Neon only, a light source has to be added in Studio")


def make_banner():
    """5.5 x 0.9 x 6.5 studs: Crownguard wall banner. Round wooden rod on a wooden wall batten at the left, a blue pointed cloth with a gold border, a light sleeve around the rod and a golden lion head. Pivot on the wall (y = 0)."""
    p = CP("banner", seed=87)
    c = CP("banner-cloth", seed=88)
    zr, yr = 6.11, -0.5                                                                                                  # rod axis
    bb(p, -2.3, -1.56, -0.42, 0.0, 0.12, 6.2, "cp wood dark", 0.09)                                                      # wall batten behind the cloth edge
    bb(p, 1.2, 1.7, -0.42, 0.0, 5.9, 6.3, "cp wood dark", 0.08)                                                          # short wall block at the right end of the rod
    with p.at(Tr(0, yr, zr)):
        tube(p, [(-2.4, 0), (2.4, 0)], 0.3, "cp wood", 14)
        for s in (-1, 1):
            blob(p, s * 2.4, 0, 0, 0.36, 0.37, 0.37, "cp wood light", 14, 8)                                              # rounded ends
    x0, x1, zt, zc, b = -1.6, 2.0, 6.05, 1.8, 0.34
    xm = (x0 + x1) / 2
    for a, d, cell, r in ((x0, x0 + 0.42, "cp gold", 0.385), (x0 + 0.42, x1 - 0.42, "cp banner sleeve", 0.365), (x1 - 0.42, x1, "cp gold", 0.385)):
        rev(c, [(0.28, a), (r, a), (r, d), (0.28, d)], 16, cell, m=Tr(0, yr, zr) @ Ry(90))                                # sleeve and gold loops
    c.extrude([(x0, zc), (xm, 0.0), (x1, zc), (x1, zt), (x0, zt)], -0.6, -0.46, "cp gold")                              # gold border
    dz = b * math.hypot(zc, xm - x0) / (xm - x0)                                                                          # vertical offset that keeps the slanted border as wide as the straight one
    slope = zc / (xm - x0)
    zi = zc + dz - b * slope
    c.extrude([(x0 + b, zi), (xm, dz), (x1 - b, zi), (x1 - b, zt), (x0 + b, zt)], -0.645, -0.59, "cp banner blue", skip=("+y",))
    # ---- lion head: ragged mane with a pointed beard, raised face, brown eyes, nose and mouth
    with c.at(Tr(xm, 0, 3.55)):
        mane = []
        for i in range(48):
            f = 2 * math.pi * i / 48
            r = 1.0 + 0.13 * (1 - abs(math.sin(6 * f)))
            mane.append((r * math.cos(f), r * 1.12 * math.sin(f)))
        for k in range(48):                                                                                              # fan: the outline is not convex
            j = (k + 1) % 48
            a, d = mane[k], mane[j]
            c.poly([V((0, -0.72, 0)), V((a[0], -0.7, a[1])), V((d[0], -0.7, d[1]))], "cp gold bright", V((0, -1, 0)), (1.0, 0.86, 0.72))
            c.poly([V((a[0], -0.7, a[1])), V((d[0], -0.7, d[1])), V((d[0], -0.64, d[1])), V((a[0], -0.64, a[1]))], "cp gold", V((a[0] + d[0], 0, a[1] + d[1])), (0.86, 0.8, 0.75))
        c.extrude([(-0.42, -0.95), (0.0, -1.55), (0.42, -0.95)], -0.7, -0.64, "cp gold", skip=("+y",))                    # beard tip
        face = [(-0.74, 0.5), (-0.62, -0.25), (-0.36, -0.72), (0.0, -1.0), (0.36, -0.72), (0.62, -0.25), (0.74, 0.5), (0.4, 0.78), (0.0, 0.86), (-0.4, 0.78)]
        c.extrude([(x * 1.08, z * 1.05) for x, z in face], -0.77, -0.7, "cp gold bright", (1.0, 0.95, 0.95), skip=("+y",))
        for s in (-1, 1):
            c.extrude([(s * 0.3, 0.2), (s * 0.42, 0.31), (s * 0.56, 0.3), (s * 0.54, 0.12), (s * 0.4, 0.07)], -0.795, -0.765, "cp wood deep", skip=("+y",))      # eyes
            c.extrude([(0.0, -0.44), (s * 0.05, -0.5), (s * 0.34, -0.66), (s * 0.3, -0.74), (0.0, -0.56)], -0.79, -0.765, "cp wood deep", skip=("+y",))   # mouth
        c.extrude([(-0.2, -0.16), (0.2, -0.16), (0.07, -0.4), (-0.07, -0.4)], -0.81, -0.765, "cp wood deep", skip=("+y",))                       # nose
    return [p, c], dict(waive=WALL_WAIVE, col=[("banner", (5.5, 0.9, 6.5), (0, -0.45, 3.25))],
                        note="one thin Box around rod, batten and cloth (5.5 x 0.9 x 6.5); hangs on a wall, the cloth is rigid and does not move")


# ================================================================ pennant, bunting, stall cover and stall sides (sheet rows "Stadt-Dekoration & Kleinteile" and "Markt & Handel")
def make_pennant():
    """Pole 7.0 high with a ball finial and a blue pointed pennant with a gold rim and a small golden lion head, pointing to +X. Pivot at the pole foot (x = y = 0, z = 0)."""
    p = CP("pennant-pole", seed=91)
    c = CP("pennant-cloth", seed=92)
    rev(p, [(0.0, 0.0), (0.42, 0.0), (0.42, 0.18), (0.3, 0.3), (0.3, 6.3), (0.0, 6.3)], 14, "cp wood")                      # pole with a flared foot
    blob(p, 0, 0, 6.5, 0.5, 0.5, 0.48, "cp wood light", 14, 8)                                                              # ball finial
    for z in (3.0, 6.0):
        rev(p, [(0.3, z), (0.37, z), (0.37, z + 0.13), (0.3, z + 0.13)], 14, "cp wood dark")                                # collars where the flag is tied on
    out = [(0.3, 3.1), (1.4, 3.35), (2.5, 3.6), (3.4, 3.95), (4.5, 4.65), (5.95, 5.32), (3.8, 5.64), (3.3, 5.5), (1.9, 5.94), (0.3, 6.1)]   # lower edge to the tip, upper edge back (counter-clockwise from the front)
    c.extrude(out, -0.12, 0.12, "cp gold")
    ox, oz = 0.3, 4.55
    c.extrude([(ox + (x - ox) * 0.93, oz + (z - oz) * 0.86) for x, z in out], -0.17, -0.1, "cp banner blue", skip=("+y",))
    with c.at(Tr(1.6, 0, 4.55) @ Sc(0.62, 0.62, 0.62)):                                                                     # small lion head: ragged mane, raised face, brown eyes and nose
        mane = [((1.0 + 0.13 * (1 - abs(math.sin(6 * f)))) * math.cos(f), 1.1 * (1.0 + 0.13 * (1 - abs(math.sin(6 * f)))) * math.sin(f)) for f in (2 * math.pi * i / 36 for i in range(36))]
        c.extrude(mane, -0.23, -0.17, "cp gold bright", (1.0, 0.9, 0.8), skip=("+y",))
        c.extrude([(-0.62, 0.3), (-0.5, -0.4), (0.0, -0.85), (0.5, -0.4), (0.62, 0.3), (0.0, 0.6)], -0.29, -0.23, "cp gold", skip=("+y",))
        for s in (-1, 1):
            c.extrude([(s * 0.18, 0.12), (s * 0.4, 0.22), (s * 0.44, 0.06), (s * 0.24, 0.0)], -0.32, -0.29, "cp wood deep", skip=("+y",))
        c.extrude([(-0.14, -0.1), (0.14, -0.1), (0.0, -0.32)], -0.32, -0.29, "cp wood deep", skip=("+y",))
    return [p, c], dict(waive="origin off ground centre", col=[("pole", (1.0, 1.0, 7.0), (0, 0, 3.5)), ("flag", (5.7, 0.3, 2.9), (3.1, 0, 4.6))],
                        note="two Box proxies: pole (1.0 x 1.0 x 7.0) and flag (5.7 x 0.3 x 2.9); the pivot is the pole foot, so the flag is off centre (+X) on purpose")


def make_bunting():
    """Festive garland 11.2 studs wide: a string sagging between two end hooks with five hanging pennants (blue, yellow, blue, yellow, blue). Pivot in the middle of the line between the two end points; everything hangs below it."""
    p = CP("bunting-string", seed=93)
    c = CP("bunting-flags", seed=94)
    L, sag = 5.5, 2.0

    def zs(x):
        return -sag * (1 - (x / L) ** 2)
    path = [(-L + 2 * L * i / 24, zs(-L + 2 * L * i / 24)) for i in range(25)]
    tube(p, path[3:22], 0.12, "cp cloth", 8)                                                                                 # light string
    tube(p, path[:4], 0.14, "cp gold", 8)
    tube(p, path[21:], 0.14, "cp gold", 8)
    for sx in (-1, 1):
        blob(p, sx * L, 0, 0, 0.2, 0.2, 0.2, "cp gold", 10, 6)                                                              # end knobs
    for k, xc in enumerate((-4.1, -2.05, 0.0, 2.05, 4.1)):
        xa, xb = xc - 0.98, xc + 0.98
        top = zs(xc)
        tilt = -0.18 * xc / L
        c.extrude([(xa, zs(xa) - 0.08), (xc + tilt, top - 3.0 + 0.4 * (1 - abs(xc) / L)), (xb, zs(xb) - 0.08)], -0.06, 0.06, "cp awning blue" if k % 2 == 0 else "cp straw")
    return [p, c], dict(waive="min Z", col=[("garland", (11.4, 0.4, 4.8), (0, 0, -2.26))],
                        note="one thin Box around the string and the five pennants (11.4 x 0.4 x 4.8, centre 2.26 below the pivot); it hangs from two hooks and does not move")


def make_stall_cover():
    """Red and white striped market stall cover (sheet 'Dach (Plane)'): the two-slope cloth of the market stall with a scalloped front edge (like the stall valance), five stripes red/white/red/white/red,
    plus two front posts with a brace each as drawn, in the separate mesh `posts`. Cloth: pivot and fit of env-crown-prop-market-stall (middle of the stall footprint, z = 0 is the stall floor) and replaces its `awning` mesh;
    the cloth floats above z = 0. Posts: at the stall front post places (x +-4.2, y -2.3), reaching z = 0 in that frame; omitted when the cover is used on the stall (it has its own posts).
    Deviation from the sheet: the sheet drawing has a single slope, the kept cloth has the stall's two-slope roof."""
    p = CP("stall-cover", seed=95)
    q = CP("posts", seed=98)
    xs = [-5.0 + 10.0 * i / 20 for i in range(21)]
    ys = [-2.9, -1.6, -0.3, 1.0, 2.0, 2.9]
    cloth(p, _awning_z, xs, ys, 0.17, lambda i: "cp awning red" if (i // 4) % 2 == 0 else "cp awning white")
    ze = _awning_z(0, -2.9)
    for s in range(5):                                                                                                       # scalloped front edge, one scallop per stripe
        xa, xb = xs[4 * s] + (0.05 if s == 0 else 0), xs[4 * s + 4] - (0.05 if s == 4 else 0)
        top = [(xa, ze + 0.17), (xb, ze + 0.17)]
        bot = [(xa + (xb - xa) * u / 10, ze - 0.17 - 0.25 - 0.4 * math.sin(math.pi * u / 10) ** 0.7) for u in range(10, -1, -1)]
        p.extrude(top + bot, -3.02, -2.72, "cp awning red" if s % 2 == 0 else "cp awning white", (1, 1, 1))
    zf = _awning_z(4.2, -2.3) - 0.4                                                                                          # post top under the cloth (the stall's front post height)
    rng = random.Random(98)
    for sx in (-1, 1):
        x = sx * 4.2
        bb(q, x - 0.45, x + 0.45, -2.3 - 0.45, -2.3 + 0.45, 0, zf, "cp wood", 0.2, jit(rng, 0.9, 1.0))                      # front post
        with q.at(Tr(x, -1.6, zf - 0.28) @ Rx(-37.3)):                                                                       # brace from the post up and back under the cloth
            bb(q, -0.14, 0.14, -0.14, 0.14, -1.1, 1.1, "cp wood dark", 0.06)
    hull = []
    for x in (-5.0, 5.0):
        for y, z in ((-3.02, ze - 0.82), (-3.02, ze + 0.17), (1.0, 7.77), (2.9, _awning_z(0, 2.9) + 0.17), (2.9, _awning_z(0, 2.9) - 0.17)):
            hull.append(Vector((x, y, z)))
    col = [(f"post {i}", (0.9, 0.9, zf), (sx * 4.2, -2.3, zf / 2)) for i, sx in enumerate((-1, 1))]
    return [p, q], dict(hull=[("cover", hull)], col=col,
                        note="one Hull for the two-slope cover with its scalloped front edge (same outline as the market stall awning hull) and one Box per front post (0.9 x 0.9 x 5.8); the braces do not collide; "
                             "the cloth keeps the stall pivot and floats about 5 to 8 studs above the stall floor; when the cover is used on the market stall omit the mesh `posts` and the two post proxies (the stall has its own posts)")


def make_stall_sides():
    """Freestanding A-frame wooden rack with a cream cloth draped over its top rail (sheet 'Seitenteile (Plane)'), a small dark item on top. Floor pivot (middle of the footprint, z = 0 lowest point); not stall-fitted.
    Two A-frames of splayed legs at x = +-2.7 joined by a round top rail with rounded ends and a low back bar; the cloth hangs longer on the front (-Y) than on the back."""
    p = CP("stall-sides-rack", seed=96)
    c = CP("stall-sides-cloth", seed=97)
    zr, rr, hw, cc = 4.55, 0.4, 0.3, 0.1                                                                                       # rail height and radius, leg half width, leg chamfer
    rng = random.Random(96)
    dy, dz = 1.45, 4.3                                                                                                      # each leg rises 1.45 towards the middle over 4.3 (centre line)
    ang = math.atan2(dy, dz)
    ln = math.hypot(dy, dz) + 0.5
    zc = ln / 2 * math.cos(ang) + (hw - cc) * math.sin(ang)                                                                   # lowest chamfered corner of the foot on z = 0
    for sx in (-1, 1):
        for sy in (-1, 1):
            with p.at(Tr(sx * 2.7, sy * 1.475, zc) @ Rx(sy * math.degrees(ang))):
                bb(p, -hw, hw, -hw, hw, -ln / 2, ln / 2, "cp wood", cc, jit(rng, 0.92, 1.0))
    rev(p, [(0.0, 0.0), (rr, 0.0), (rr, 6.0), (0.0, 6.0)], 12, "cp wood light", m=Tr(-3.0, 0, zr) @ Ry(90))                    # round top rail along x
    for sx in (-1, 1):
        blob(p, sx * 3.0, 0, zr, 0.5, 0.5, 0.5, "cp wood light", 12, 8)                                                        # rounded rail ends
    bb(p, -2.7, 2.7, 1.1, 1.5, 0.9, 1.3, "cp wood dark", 0.1)                                                                 # low back bar between the frames
    path = [(-1.1, 1.9), (-0.9, 3.2), (-0.62, 4.1)] + [(0.5 * math.cos(math.radians(a)), zr + 0.5 * math.sin(math.radians(a))) for a in range(170, 9, -20)] + [(0.65, 4.1), (0.8, 3.3)]
    off = 0.07
    inner, outer = [], []
    for i, (u, z) in enumerate(path):
        u0, z0 = path[max(i - 1, 0)]
        u1, z1 = path[min(i + 1, len(path) - 1)]
        tx, tz = u1 - u0, z1 - z0
        n = math.hypot(tx, tz)
        nu, nz = -tz / n, tx / n                                                                                              # left normal of the travel direction = outside of the drape
        inner.append((u - nu * off, z - nz * off))
        outer.append((u + nu * off, z + nz * off))
    with c.at(Rz(90)):                                                                                                       # local x = world y, thickness along world -x
        c.extrude(inner + outer[::-1], -2.3, 2.3, "cp cloth", (1, 1, 1))
        zt = zr + 0.5 + off
        c.extrude([(-0.4, zt - 0.03), (0.4, zt - 0.03), (0.4, zt + 0.17), (-0.4, zt + 0.17)], -0.85, 0.85, "cp book navy", (1, 1, 1))   # small dark item on top
    col = [("rack", (7.0, 5.1, 5.3), (0, 0, 2.65))]
    return [p, c], dict(col=col, note="one Box around the rack and the drape (7.0 x 5.1 x 5.3); the cloth and the small item on top do not collide separately; a freestanding prop on the floor, not stall-fitted")


BUILDERS = {"bed": make_bed, "table": make_table, "chair": make_chair, "fireplace": make_fireplace, "barrel": make_barrel,
            "market-stall": make_market_stall, "well": make_well,
            "handcart": make_handcart, "street-lantern": make_street_lantern, "crate-stack": make_crate_stack, "goods-crate": make_goods_crate, "grain-sack": make_grain_sack,
            "shelf": make_shelf, "bookcase": make_bookcase, "barrel-rack": make_barrel_rack, "bench": make_bench,
            "oven": make_oven,
            "workbench": make_workbench, "tool-set": make_tool_set, "bucket": make_bucket,
            "signpost": make_signpost, "shop-sign": make_shop_sign, "notice-board": make_notice_board, "hay-bales": make_hay_bales,
            "market-table": make_market_table, "rope": make_rope, "wall-lantern": make_wall_lantern, "banner": make_banner,
            "pennant": make_pennant, "bunting": make_bunting, "stall-cover": make_stall_cover, "stall-sides": make_stall_sides}
