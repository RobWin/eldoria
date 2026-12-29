"""Shared robe gear of the toy casters (orc shaman, shadow cultist, necromancer): robe top, wide sleeves, long skirt, tabard, collar capelet, layered pads, gems, emblems.

Import only after enemy_toy_common (which needs EC.load_deps first). The long skirt is not one rigid bell: each leg carries its own shell (upper and lower leg),
so the robe moves with the legs and they cannot pass through it; the two halves meet in the middle and the tabard covers that line. Own procedural work, deterministic.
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


def poly(pts, ys, thick, side, col):
    """Flat convex plate: outline (x, z), depth ys(z) of its outer face on the front (side -1) or back (+1)."""
    n = len(pts)
    v = [(x, ys(z), z) for x, z in pts] + [(x, ys(z) - side * thick, z) for x, z in pts]
    f = [list(range(n)), [n + i for i in range(n)][::-1]]
    f += [[i, n + i, n + (i + 1) % n, (i + 1) % n] for i in range(n)]
    c = T.Comp(np.array(v, float), f, col).outward()
    c.sharp = 30
    return c


def gem(g, z, col, gold, side=-1, size=.17, off=.14):
    y = g.fy(0, z, off, side)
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
        pts = [(s * x, g.fy(s * x, z, .10), z) for z in np.linspace(g.z0 - .25, g.w + .06, 6)]
        out.append(sweep(pts, .05, .03, (0, -1, 0), trim, 4, 8, 4.0))
    return out


def capelet(g, col, trim, side, depth, half=.80, off=.115):
    """Pointed collar cape on the chest (side -1) or back (+1) with a gold edge."""
    z1 = g.z0 - .06
    rows = [(z1, half), (z1 - depth * .34, half * .93), (z1 - depth * .68, half * .48), (z1 - depth, .03)]
    pts = lambda o: [[(x, g.fy(x, z, o, side), z) for x in np.linspace(-hw, hw, 7)] for z, hw in rows]  # noqa: E731
    edge = [(-hw, z) for z, hw in rows] + [(hw, z) for z, hw in rows[::-1]]
    line = [(x, g.fy(x, z, off + .015, side), z) for x, z in edge]
    return [slab(pts(off), pts(off - .08), col), sweep(line, .055, .035, (0, side, 0), trim, 4, 22, 4.0)]


# ---------------------------------------------------------------- long skirt
def shell_depth(g, z, lower):
    """Half depth of the leg shell at height z."""
    if lower:
        return float(np.interp(z, [g.an + .16, g.kn + .14], [.60, .53]))
    return float(np.interp(z, [g.kn - .04, g.hp + .22], [.55, .50]))


def skirt(kit, g, slot, opt, col, panel, trim, back=True):
    """Robe from the hips to just above the boots: one shell per leg part, gold hem, the tabard halves with their gold edge, front and (back) rear."""
    kn, hp, hem = g.kn, g.hp, g.an + .16
    upper = [TC.blk([(kn - .04, .47, 0, .52, .55, .11), (hp + .22, .42, 0, .47, .50, .11)], col, bevel=.03, m=2)]
    lower = [TC.blk([(hem, .515, 0, .57, .60, .12), (kn + .14, .44, 0, .49, .53, .11)], col, bevel=.03, m=2),
             TC.blk([(hem - .005, .515, 0, .59, .62, .13), (hem + .11, .505, 0, .58, .61, .13)], trim, bevel=.02, m=1),
             TC.prism(hem - .022, hem + .01, .515, 0, .52, .55, .11, panel, bevel=.01, m=1, seg=1)]      # cloth underside: a raised leg shows no gold slab
    for side in (-1, 1) if back else (-1,):
        yu = lambda z, side=side, k=.015: side * (shell_depth(g, z, False) + k)  # noqa: E731
        yl = lambda z, side=side, k=.015: side * (shell_depth(g, z, True) + k)  # noqa: E731
        yu2 = lambda z, side=side: side * (shell_depth(g, z, False) + .032)  # noqa: E731
        yl2 = lambda z, side=side: side * (shell_depth(g, z, True) + .034)  # noqa: E731
        upper += [poly([(.0, kn - .02), (PANEL, kn - .02), (PANEL, hp + .12), (.0, hp + .12)], yu, .03, side, panel),
                  poly([(PANEL - .03, kn - .02), (PANEL + .05, kn - .02), (PANEL + .05, hp + .12), (PANEL - .03, hp + .12)], yu2, .035, side, trim)]
        lower += [poly([(.0, hem + .06), (PANEL, hem + .24), (PANEL, kn + .08), (.0, kn + .08)], yl, .03, side, panel),
                  poly([(PANEL - .03, hem + .22), (PANEL + .05, hem + .24), (PANEL + .05, kn + .08), (PANEL - .03, kn + .08)], yl2, .035, side, trim),
                  poly([(.0, hem + .02), (PANEL + .05, hem + .22), (PANEL + .03, hem + .31), (.0, hem + .13)], yl2, .035, side, trim)]
    kit.lr(slot, opt, "UpperLeg", "fixed", upper)
    kit.lr(slot, opt, "LowerLeg", "fixed", lower)


def flaps(g, panel, trim, back=True):
    """The upper part of the tabard, hanging from the belt (LowerTorso). Short, so a swinging leg stays behind it."""
    z1, z0 = g.w - .12, g.hp - .34
    out = []
    for side in (-1, 1) if back else (-1,):
        y = lambda z, side=side: side * .625  # noqa: E731
        out.append(poly([(-PANEL, z0 + .10), (0, z0), (PANEL, z0 + .10), (PANEL, z1), (-PANEL, z1)], y, .09, side, panel))      # thick enough to sit on the belt
        line = [(-PANEL, side * .64, z1), (-PANEL, side * .64, z0 + .12), (0, side * .64, z0 + .01), (PANEL, side * .64, z0 + .12), (PANEL, side * .64, z1)]
        for a, b in zip(line, line[1:]):
            out.append(sweep([a, b], .045, .022, (0, side, 0), trim, 4, 3, 4.0))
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
