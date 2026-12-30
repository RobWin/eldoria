"""Shared robe gear of the toy casters (orc shaman, shadow cultist, necromancer): robe top, wide sleeves, long skirt, tabard, collar capelet, layered pads, gems, emblems.

Import only after enemy_toy_common (which needs EC.load_deps first). The long skirt is not one rigid bell: each leg carries its own shell (upper and lower leg),
so the robe moves with the legs and they cannot pass through it; the two halves reach over the middle, and an overskirt on the LowerTorso covers the hips. Own procedural work, deterministic.
"""
import numpy as np

import toy_lib as T
from toy_lib import sweep

import enemy_toy_common as TC

PANEL = .30                                             # half width of the tabard


def slab(outer, inner, col):
    """Closed thick sheet between two point grids (rows x columns x 3)."""
    outer, inner = np.asarray(outer, float), np.asarray(inner, float)
    m, n = outer.shape[:2]
    v = np.vstack([outer.reshape(-1, 3), inner.reshape(-1, 3)])
    o = lambda i, j: i * n + j  # noqa: E731
    b = lambda i, j: m * n + i * n + j  # noqa: E731
    f = []
    for i in range(m - 1):
        for j in range(n - 1):
            f += [[o(i, j), o(i, j + 1), o(i + 1, j + 1), o(i + 1, j)], [b(i, j), b(i + 1, j), b(i + 1, j + 1), b(i, j + 1)]]
        f += [[o(i, 0), o(i + 1, 0), b(i + 1, 0), b(i, 0)], [o(i, n - 1), b(i, n - 1), b(i + 1, n - 1), o(i + 1, n - 1)]]
    for j in range(n - 1):
        f += [[o(0, j), b(0, j), b(0, j + 1), o(0, j + 1)], [o(m - 1, j), o(m - 1, j + 1), b(m - 1, j + 1), b(m - 1, j)]]
    c = T.Comp(v, f, col).outward()
    c.sharp = 35
    return c


def poly(pts, ys, thick, side, col, inner=None):
    """Flat convex plate: outline (x, z), depth ys(z) of its outer face on the front (side -1) or back (+1). inner: depth of the back face (a wedge) instead of thick."""
    n = len(pts)
    v = [(x, ys(z), z) for x, z in pts] + [(x, ys(z) - side * thick if inner is None else inner, z) for x, z in pts]
    f = [list(range(n)), [n + i for i in range(n)][::-1]]
    f += [[i, n + i, n + (i + 1) % n, (i + 1) % n] for i in range(n)]
    c = T.Comp(np.array(v, float), f, col).outward()
    c.sharp = 30
    return c


def robe_chest(g):
    """The meshed surface of top()."""
    return TC.chest(g, .05, g.w - .09)


def gem(g, z, col, gold, side=-1, size=.17, off=.06):
    y = robe_chest(g)(0, z, off, side)
    return [TC.diamond((0, y, z), size, size * 1.15, gold, (0, side, 0), .05), TC.diamond((0, y + side * .05, z), size * .55, size * .68, col, (0, side, 0), .05)]


# ---------------------------------------------------------------- arms and shoulders
def sleeves(kit, g, slot, opt, col, trim, flare=.43):
    """Robe sleeves with a wide, gold edged cuff."""
    xa, sh, el, wr = g.xa, g.sh, g.el, g.wr
    kit.lr(slot, opt, "UpperArm", "fixed", [TC.blk([(el - .05, xa, 0, .375, .375, .15), (sh + .20, xa, 0, .39, .39, .18)], col, bevel=.12)])
    kit.lr(slot, opt, "LowerArm", "fixed", [TC.blk([(wr - .02, xa, 0, flare, flare, .15), (el + .08, xa, 0, .37, .37, .15)], col, bevel=.04, m=1),
                                           TC.prism(wr - .04, wr + .11, xa, 0, flare + .025, flare + .025, .16, trim, bevel=.025, m=1)])


def pads(kit, g, slot, opt, col, trim):
    """Layered pointed shoulder pads."""
    TC.shoulders(kit, g, slot, opt, col, trim)
    xa, sh = g.xa, g.sh
    low = [TC.blk([(sh - .34, xa + .02, 0, .42, .43, .16), (sh - .12, xa + .02, 0, .43, .44, .16)], col, bevel=.04, m=1),
           TC.prism(sh - .38, sh - .29, xa + .02, 0, .45, .46, .17, trim, bevel=.025, m=1)]
    kit.lr(slot, opt, "UpperArm", "fixed", low)


# ---------------------------------------------------------------- torso
def top(g, col):
    """Closed robe top reaching down into the belt, so that nothing opens at the waist when the body turns."""
    return TC.jacket(g, col, z0=g.w - .09, off=.05)


def stripes(g, trim, x=.40):
    out = []
    for s in (-1, 1):
        pts = TC.lay(robe_chest(g), ((s * x, g.z0 - .25), (s * x, g.w + .06)), .024, step=.12)
        out.append(sweep(pts, .05, .03, (0, -1, 0), trim, 4, len(pts), 4.0))
    return out


def capelet(g, col, trim, side, depth, half=.80, off=.065):
    """Pointed collar cape on the chest (side -1) or back (+1) with a gold edge."""
    z1 = g.z0 - .06
    rows = [(z1, half), (z1 - depth * .34, half * .93), (z1 - depth * .68, half * .48), (z1 - depth, .03)]
    surf = robe_chest(g)
    zs = sorted({*(z for z, _ in rows), g.z0 - .12, g.z0 - .19}, reverse=True)
    fine = [(z, float(np.interp(z, [r[0] for r in rows][::-1], [r[1] for r in rows][::-1]))) for z in zs]
    pts = lambda o: [[(x, surf(x, z, o, side), z) for x in np.linspace(-hw, hw, 9)] for z, hw in fine]  # noqa: E731
    edge = [(-hw, z) for z, hw in rows] + [(hw, z) for z, hw in rows[::-1]]
    line = TC.lay(surf, edge, off - .02, side, .10)
    return [slab(pts(off), pts(off - .08), col), sweep(line, .055, .035, (0, side, 0), trim, 4, len(line), 4.0)]


# ---------------------------------------------------------------- long skirt
CROSS = .16                                             # how far each leg shell reaches over the middle, so that no seam opens at rest


def profile(g):
    """One flared outline of the whole robe, as (heights, half depth, half width): the overskirt and the leg shells follow it, so that they read as one garment."""
    z = [g.an + .16, g.kn, g.hp - .20, g.w - .06]
    return z, [.71, .63, .60, .555], [1.21, 1.03, .91, .87]


def depth_at(g, z):
    zs, d, _w = profile(g)
    return float(np.interp(z, zs, d))


def width_at(g, z):
    zs, _d, w = profile(g)
    return float(np.interp(z, zs, w))


def leg_shell(g, z0, z1, col, grow=0.0, bevel=.012, m=4):
    """Shell of the left leg between z0 and z1: from CROSS beyond the middle to the flared outline."""
    rows = []
    for z in sorted({z0, z1, *(q for q in profile(g)[0] if z0 < q < z1)}):
        out = width_at(g, z) + grow
        rows.append((z, (out - CROSS) / 2, 0, (out + CROSS) / 2, depth_at(g, z) + grow, .15))
    return TC.blk(rows, col, bevel=bevel, m=m)


def skirt(kit, g, slot, opt, col, panel, trim, back=True):
    """Flared robe from the hips to just above the boots: one shell per leg part, each reaching over the middle, gold hem and the tabard halves with their gold
    edge and pointed hem, front and (back) rear. The hips are covered by the overskirt of flaps() on the LowerTorso."""
    kn, hp, hem = g.kn, g.hp, g.an + .16
    upper = [leg_shell(g, kn - .02, hp + .12, col, 0.0, .006)]
    lower = [leg_shell(g, hem, kn + .12, col, -.003, .006, 5),
             leg_shell(g, hem - .005, hem + .11, trim, .018, .02, 1),
             leg_shell(g, hem - .022, hem + .01, panel, -.05, .01, 1)]      # cloth underside: a raised leg shows no gold slab
    for side in (-1, 1) if back else (-1,):
        def at(add, side=side):
            return lambda z: side * (depth_at(g, z) + add)

        upper.append(poly([(.0, kn - .02), (PANEL, kn - .02), (PANEL, hp - .28), (.0, hp - .28)], at(.016), .04, side, panel))
        upper.append(poly([(PANEL - .03, kn - .02), (PANEL + .05, kn - .02), (PANEL + .05, hp - .28), (PANEL - .03, hp - .28)], at(.032), .045, side, trim))
        lower += [poly([(.0, hem + .06), (PANEL, hem + .24), (PANEL, kn), (PANEL, kn + .08), (.0, kn + .08), (.0, kn)], at(.016), .04, side, panel),
                  poly([(PANEL - .03, hem + .22), (PANEL + .05, hem + .24), (PANEL + .05, kn), (PANEL + .05, kn + .08), (PANEL - .03, kn + .08), (PANEL - .03, kn)], at(.032), .045, side, trim),
                  poly([(.0, hem + .02), (PANEL + .05, hem + .22), (PANEL + .03, hem + .31), (.0, hem + .13)], at(.033), .045, side, trim)]
    kit.lr(slot, opt, "UpperLeg", "fixed", upper)
    kit.lr(slot, opt, "LowerLeg", "fixed", lower)


def overskirt(g, col):
    """Closed flared hip piece on the LowerTorso, from under the belt over the joint of the hips: it hides the split between torso and legs."""
    rows = [(z, 0, 0, width_at(g, z) + .012, depth_at(g, z) + .012, .16) for z in (g.hp - .42, g.hp - .20, g.w - .05)]
    return TC.blk(rows, col, bevel=.006, m=5)


def flap_y(g, z):
    """Distance of the outer face of the belt flaps from the middle: they lean out towards their tip, clear of a swinging leg."""
    return float(np.interp(z, [g.hp - .44, g.hp - .20, g.w - .12], [.73, .665, .625]))


def rear_z(g):
    """Height of the rear emblem."""
    return g.hp - .02


def on_flap(g, comps, side=-1):
    """Emblem modelled at y = side * .625 -> onto the leaning flap."""
    for c in comps:
        c.v[:, 1] += side * (np.array([flap_y(g, z) for z in c.v[:, 2]]) - .625)
    return comps


def flaps(g, col, panel, trim, back=True):
    """The LowerTorso part of the robe: the overskirt (col) and on it the upper part of the tabard, a pointed flap hanging from the belt, front and (back) rear."""
    z1, z0 = g.w - .12, g.hp - .46
    out = [overskirt(g, col)]
    for side in (-1, 1) if back else (-1,):
        def grid(add, side=side):
            rows = []
            for t in np.linspace(0, 1, 6):
                zs = [z0 + .12 * abs(x) / PANEL + (z1 - z0 - .12 * abs(x) / PANEL) * t for x in (-PANEL, 0, PANEL)]
                rows.append([(x, side * (flap_y(g, z) + add), z) for x, z in zip((-PANEL, 0, PANEL), zs)])
            return rows
        out.append(slab(grid(0.0), grid(-.09), panel))
        edge = TC.lay(lambda x, z, add, s: s * (flap_y(g, z) + add), ((-PANEL, z1), (-PANEL, z0 + .14), (0, z0 + .01), (PANEL, z0 + .14), (PANEL, z1)), .015, side, .10)
        out.append(sweep(edge, .045, .022, (0, side, 0), trim, 4, len(edge) + 6, 4.0))
    return out


def emblem_z(g):
    return g.hp - .06


# ---------------------------------------------------------------- emblems (flat, on a surface at depth y facing side)
def flame(y, z, col, side=-1, s=1.0):
    """Stylised flame: a ring-like tongue with two side horns."""
    pt = lambda x, dz: (x * s, y + side * .012, z + dz * s)  # noqa: E731
    n = (0, side, 0)
    out = [sweep([pt(0, -.14), pt(-.095, -.07), pt(-.075, .03), pt(0, .16)], .028 * s, .018, n, col, 4, 9, 3.0),
           sweep([pt(0, -.14), pt(.095, -.07), pt(.075, .03), pt(0, .16)], .028 * s, .018, n, col, 4, 9, 3.0),
           TC.diamond((0, y, z - .04 * s), .04 * s, .065 * s, col, n, .03)]
    for k in (-1, 1):
        out.append(sweep([pt(k * .09, -.09), pt(k * .16, 0), pt(k * .13, .10)], lambda t: (.028 * (1 - t) + .006) * s, .016, n, col, 4, 7, 3.0))
    return out


def trident(y, z, col, side=-1, s=1.0):
    pt = lambda x, dz: (x * s, y + side * .012, z + dz * s)  # noqa: E731
    n = (0, side, 0)
    out = [sweep([pt(0, -.17), pt(0, .17)], lambda t: (.035 * (1 - t ** 4) + .008) * s, .018, n, col, 4, 7, 3.0),
           sweep([pt(-.13, .10), pt(-.12, -.04), pt(0, -.09), pt(.12, -.04), pt(.13, .10)], .027 * s, .018, n, col, 4, 13, 3.0),
           TC.diamond((0, y, z - .17 * s), .06 * s, .05 * s, col, n, .03)]
    return out


def skull(y, z, col, dark, side=-1, s=1.0):
    n = (0, side, 0)
    yy = y + side * .012
    out = [TC.blk([(z - .045 * s, 0, yy, .13 * s, .022, .02), (z + .05 * s, 0, yy, .15 * s, .022, .02), (z + .13 * s, 0, yy, .10 * s, .022, .02)], col, bevel=.015, m=2),
           TC.prism(z - .13 * s, z - .04 * s, 0, yy, .08 * s, .022, .015, col, bevel=.012, m=1, seg=1)]
    for k in (-1, 1):
        out.append(TC.diamond((k * .062 * s, yy + side * .02, z + .012 * s), .042 * s, .045 * s, dark, n, .016))
        out.append(TC.prism(z - .125 * s, z - .075 * s, k * .028 * s, yy + side * .022, .009 * s, .006, .004, dark, bevel=.003, m=1, seg=1))
    out.append(TC.diamond((0, yy + side * .02, z - .048 * s), .018 * s, .022 * s, dark, n, .016))
    return out
