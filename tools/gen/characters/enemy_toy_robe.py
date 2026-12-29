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
def shell_depth(g, z, lower, rear=False):
    """Depth of the face of the leg shell at height z. rear: the back of a robe with a rear tabard is shallower at the top, so a leg swinging back stays behind the flap."""
    if lower:
        return float(np.interp(z, [g.an + .16, g.kn + .14], [.60, .50 if rear else .53]))
    return float(np.interp(z, [g.kn - .04, g.hp + .22], [.50, .47] if rear else [.55, .50]))


def skirt(kit, g, slot, opt, col, panel, trim, back=True):
    """Robe from the hips to just above the boots: one shell per leg part, gold hem, the tabard halves with their gold edge, front and (back) rear. The rear halves have
    straight edges only (no pointed hem), so that they read as part of their leg when the legs part."""
    kn, hp, hem = g.kn, g.hp, g.an + .16

    def row(z, cx, hw, lower, r):
        front, rear = shell_depth(g, z, lower), shell_depth(g, z, lower, back)
        return (z, cx, (rear - front) / 2, hw, (rear + front) / 2, r)

    upper = [TC.blk([row(kn - .04, .47, .52, False, .11), row(hp + .22, .42, .47, False, .11)], col, bevel=.03, m=2)]
    lower = [TC.blk([row(hem, .515, .57, True, .12), row(kn + .14, .44, .49, True, .11)], col, bevel=.03, m=2),
             TC.blk([(hem - .005, .515, 0, .59, .62, .13), (hem + .11, .505, 0, .58, .61, .13)], trim, bevel=.02, m=1),
             TC.prism(hem - .022, hem + .01, .515, 0, .52, .55, .11, panel, bevel=.01, m=1, seg=1)]      # cloth underside: a raised leg shows no gold slab
    for side in (-1, 1) if back else (-1,):
        r = side > 0
        yu = lambda z, side=side, r=r: side * (shell_depth(g, z, False, r) + .015)  # noqa: E731
        yl = lambda z, side=side, r=r: side * (shell_depth(g, z, True, r) + .015)  # noqa: E731
        yu2 = lambda z, side=side, r=r: side * (shell_depth(g, z, False, r) + .032)  # noqa: E731
        yl2 = lambda z, side=side, r=r: side * (shell_depth(g, z, True, r) + .034)  # noqa: E731
        upper += [poly([(.0, kn - .02), (PANEL, kn - .02), (PANEL, hp + .12), (.0, hp + .12)], yu, .03, side, panel),
                  poly([(PANEL - .03, kn - .02), (PANEL + .05, kn - .02), (PANEL + .05, hp + .12), (PANEL - .03, hp + .12)], yu2, .035, side, trim)]
        if r:
            lower += [poly([(.0, hem + .06), (PANEL, hem + .06), (PANEL, kn + .08), (.0, kn + .08)], yl, .03, side, panel),
                      poly([(PANEL - .03, hem + .06), (PANEL + .05, hem + .06), (PANEL + .05, kn + .08), (PANEL - .03, kn + .08)], yl2, .035, side, trim)]
            continue
        lower += [poly([(.0, hem + .06), (PANEL, hem + .24), (PANEL, kn + .08), (.0, kn + .08)], yl, .03, side, panel),
                  poly([(PANEL - .03, hem + .22), (PANEL + .05, hem + .24), (PANEL + .05, kn + .08), (PANEL - .03, kn + .08)], yl2, .035, side, trim),
                  poly([(.0, hem + .02), (PANEL + .05, hem + .22), (PANEL + .03, hem + .31), (.0, hem + .13)], yl2, .035, side, trim)]
    kit.lr(slot, opt, "UpperLeg", "fixed", upper)
    kit.lr(slot, opt, "LowerLeg", "fixed", lower)


def rear_y(g, z):
    """Outer face of the rear flap: it leans out towards its tip, clear of a leg swinging back."""
    return float(np.interp(z, [g.hp - .22, g.w - .12], [.70, .625]))


def rear_z(g):
    """Height of the rear emblem (the rear flap is shorter than the front one)."""
    return g.hp - .02


def on_rear(g, comps):
    """Emblem modelled at y = .625 -> onto the leaning rear flap."""
    for c in comps:
        c.v[:, 1] += np.array([rear_y(g, z) for z in c.v[:, 2]]) - .625
    return comps


def flaps(g, panel, trim, back=True):
    """The upper part of the tabard, hanging from the belt (LowerTorso). Short, so a swinging leg stays behind it; the rear one is a wedge that ends higher."""
    z1 = g.w - .12
    out = []
    for side in (-1, 1) if back else (-1,):
        rear = side > 0
        z0 = g.hp - (.22 if rear else .34)
        y = (lambda z: rear_y(g, z)) if rear else (lambda z: -.625)
        out.append(poly([(-PANEL, z0 + .10), (0, z0), (PANEL, z0 + .10), (PANEL, z1), (-PANEL, z1)], y, .09, side, panel, inner=.475 if rear else None))      # thick enough to sit on the belt
        line = [(x, y(z) + side * .015, z) for x, z in ((-PANEL, z1), (-PANEL, z0 + .12), (0, z0 + .01), (PANEL, z0 + .12), (PANEL, z1))]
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
