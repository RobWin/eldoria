"""Shared bulky R15 body and helpers of the big toy enemies (demon, treant): broad torso, thick arms with big block fists, short thick legs on wide feet.

Import only after enemy_toy_common (which needs EC.load_deps first). Everything is modelled on the base rig R.Rig(BASE) with the head part top at 5.3 studs, so all numbers
here compare to the player-sized toy enemies; enemy_toy_common.Model carries the kit onto the big rig R.Rig(SCALES) = BASE times one common factor (R.place, all axes alike).
Contents: scales, Brute (Figure with the broad torso), body, foot, bands, hanging cloth, bark (grooved wooden blocks), leaf and leaf clumps. Own procedural work, deterministic.
"""
import math

import numpy as np
import robelior_human as R
import toy_lib as T
from toy_lib import A, Block, box, mix, sweep, unit

import enemy_common as EC
import enemy_toy_robe as RB
import enemy_toy_common as TC

BASE_TOP = 5.3
# Part scales (w, h, d) of the base rig before the heights are fitted to BASE_TOP: broad and heavy, short legs, big hands and feet.
SHAPE = {"Head": (1.12, 1.08, 1.08), "UpperTorso": (.98, 1.0, 1.15), "LowerTorso": (1.12, .95, 1.1), "UpperArm": (.95, 1.08, .95), "LowerArm": (.98, .92, .98),
         "Hand": (1.0, 2.2, 1.0), "UpperLeg": (1.05, .80, 1.05), "LowerLeg": (1.1, .74, 1.1), "Foot": (1.35, 1.75, 1.5)}


def base_scales():
    k = BASE_TOP / EC.head_top(R.Rig(SHAPE))
    return {p: (w, round(h * k, 6), d) for p, (w, h, d) in SHAPE.items()}


def grown(base, target):
    """The base scales times one factor in all three axes, so that the head part top lands at target."""
    k = target / EC.head_top(R.Rig(base))
    return {p: tuple(q * k for q in v) for p, v in base.items()}


class Brute(TC.Figure):
    """Figure with the broad torso; leg and arm centres lean outwards towards foot and hand."""

    def __init__(self, rig):
        super().__init__(rig)
        w, z0 = self.w, self.z0
        self.torso = Block([(w - .05, 0, 0, .90, .56, .18), (w + .45, 0, 0, .94, .59, .20), (w + 1.10, 0, 0, 1.00, .62, .22), (z0 + .06, 0, 0, .96, .57, .22)])
        self.footx, self.legx, self.fistx = self.xl + .22, self.xl + .10, self.xa + .22

    def surf(self, x, z, add=0.0, side=-1):
        """Depth of the front (side -1) or back (+1) of the torso at x, z, add studs outside it."""
        return self.fy(x, z, add, side)


# ---------------------------------------------------------------- body
def rows_of(g):
    """Rows (z, cx, cy, hw, hd, r) of the left limbs, bottom to top."""
    xa, xl, kn, an, hp, el, sh, wr = g.xa, g.xl, g.kn, g.an, g.hp, g.el, g.sh, g.wr
    return {"UpperArm": [(el - .10, xa + .08, 0, .37, .38, .15), (sh + .26, xa - .02, 0, .42, .42, .18)],
            "LowerArm": [(wr - .08, xa + .19, 0, .41, .43, .15), (el + .10, xa + .07, 0, .39, .41, .15)],
            "UpperLeg": [(kn - .10, g.legx, 0, .47, .50, .17), (hp + .14, xl, 0, .44, .50, .18)],
            "LowerLeg": [(an - .02, g.footx - .02, .02, .54, .54, .18), (kn + .10, g.legx, 0, .48, .51, .17)]}


def fist(g, col):
    """Big block fist of the left hand with a blocky thumb."""
    x, wr = g.fistx, g.wr
    taper = lambda v: v * (1 - .10 * np.clip(-v[:, 2:] / .34, -1, 1)) ** [1, 1, 0]  # noqa: E731
    return [box((x, 0, wr - .07), (.31, .32, .14), .08, col, seg=1), box((x, -.01, wr - .42), (.43, .42, .34), .15, col, seg=2, shape=taper),
            box((x - .33, -.22, wr - .35), (.15, .15, .21), .09, col, T.frame((.06, -.22, 1), (0, 1, 0)), 2)]


def foot_rows(g):
    x = g.footx
    return [(0, x, -.20, .64, .82, .20), (.30, x, -.19, .63, .80, .20), (g.an + .18, x, -.08, .57, .64, .20)]


def body(kit, g, slot, opt, col, wrap=None):
    """col: torso, pelvis, upper_arm, lower_arm, hand, leg, foot. wrap(comp, key) may turn a finished block into another component (bark)."""
    wrap = wrap or (lambda comp, key: comp)
    rows = rows_of(g)
    limb = lambda key, c, **k: [wrap(TC.blk(rows[key], col[c], **k), key)]  # noqa: E731
    kit.put(slot, opt, "UpperTorso", "fixed", [wrap(g.torso.solid(col["torso"], bevel=.08, top=.12, m=5, arc=3, flat=2, seg=2), "UpperTorso")])
    kit.put(slot, opt, "LowerTorso", "fixed", [TC.prism(g.hp - .20, g.w + .06, 0, 0, .88, .54, .18, col["pelvis"])])
    kit.lr(slot, opt, "UpperArm", "fixed", limb("UpperArm", "upper_arm", bevel=.13, m=4, flat_=1))
    kit.lr(slot, opt, "LowerArm", "fixed", limb("LowerArm", "lower_arm", bevel=.08, m=4, flat_=1))
    hand = [wrap(c, "Hand") if i == 1 else c for i, c in enumerate(fist(g, col["hand"]))]
    kit.lr(slot, opt, "Hand", "fixed", hand)
    kit.lr(slot, opt, "UpperLeg", "fixed", limb("UpperLeg", "leg", bevel=.08, m=4, flat_=1))
    kit.lr(slot, opt, "LowerLeg", "fixed", limb("LowerLeg", "leg", bevel=.05, m=4, flat_=1))
    kit.lr(slot, opt, "Foot", "fixed", [wrap(TC.blk(foot_rows(g), col["foot"], bevel=.05, top=.13, m=4, flat_=1, seg=2), "Foot")])


# ---------------------------------------------------------------- bands and hanging pieces
def outline(block, z, off, arc=4, flat=2):
    return block.section(z, off, arc, flat)


def band(block, z, off, half, thick, col, lift=None):
    """Closed flat band round a limb block at height z, off studs outside it; half: half its height; lift(point) moves it up or down (a pointed or arched band)."""
    p = outline(block, z, off)
    if lift:
        cx, cy = block.at(z)[:2]
        p[:, 2] += [lift((x - cx, y - cy)) for x, y, _ in p]
        for q in p:                                             # follow the taper of the block
            q[:2] = nearest(outline(block, q[2], off), q)
    return sweep(p, thick, half, (0, 0, 1), col, 4, len(p) + 4, 4.0, True)


def nearest(ring, q):
    return ring[np.argmin(np.hypot(ring[:, 0] - q[0], ring[:, 1] - q[1]))][:2]


def hang(xs, top, hem, y, thick, side, col, rows=6):
    """Hanging cloth or plate: columns xs(t) from height top(x) to hem(x); y(x, z): distance of the outer face from the middle on the side."""
    pts = lambda o: [[(x, side * (y(x, z) + o), z) for x in xs for z in [top(x) + (hem(x) - top(x)) * t]] for t in np.linspace(0, 1, rows)]  # noqa: E731
    return RB.slab(pts(0.0), pts(-thick), col)


def trim(path, y, side, col, half=.045, h=.028, lift=.012, step=.10):
    """Flat border along the (x, z) polyline on the surface side * y(x, z)."""
    pts = TC.lay(lambda x, z, add, s: s * (y(x, z) + add), path, lift, side, step)
    return sweep(pts, half, h, (0, side, 0), col, 4, len(pts) + 2, 4.0)


def polygon(pts, y, side, col, depth=.05, inner=.8):
    """Convex plate standing depth out of the plane at distance y, its front face shrunk to the share inner (a bevelled buckle or gem)."""
    p = A(pts, float)
    c = p.mean(0)
    ring = lambda k, d: [(c[0] + (x - c[0]) * k, side * (y + d), c[1] + (z - c[1]) * k) for x, z in p]  # noqa: E731
    g = T.grid(A([ring(1, -.02), ring(1, depth * .6), ring(inner, depth)]), col)
    g.sharp = 12
    return g


# ---------------------------------------------------------------- wood
def noise(k, seed):
    """Deterministic number 0..1."""
    return (math.sin(k * 127.1 + seed * 311.7) * 43758.5453) % 1.0


def bark(comp, columns, col, dark, seed=1, spacing=.30, depth=.035, half=.032, tone=.10):
    """A grid component (rows of columns points, then the two cap points) -> the same shape as grooved wood: thin dark grooves run down it, wobbling and fading out,
    and the wood between two grooves has its own slightly lighter or darker tone."""
    m = (len(comp.v) - 2) // columns
    p = comp.v[:m * columns].reshape(m, columns, 3)
    mid = p[m // 2]
    run = np.r_[0, np.cumsum(np.linalg.norm(np.roll(mid, -1, 0) - mid, axis=1))]
    total = run[-1]
    n = max(4, int(total / spacing))
    at = [(i + .15 + .7 * noise(i, seed)) / n * total for i in range(n)]
    base = [r for r in run[:-1] if min(abs((r - s + total / 2) % total - total / 2) for s in at) > half * 2.4]
    cols = sorted([(r, -1, 0) for r in base] + [(s + k * half, i, k) for i, s in enumerate(at) for k in (-1, 0, 1)])
    zlo, zhi = p[..., 2].min(), p[..., 2].max()
    light, deep = T.rgb(col), T.rgb(dark)
    out, colour = np.zeros((m, len(cols), 3)), np.zeros((m, len(cols), 3))
    for r in range(m):
        t = np.arange(columns + 1)
        ring = np.vstack([p[r], p[r][:1]])
        k = (p[r][0, 2] - zlo) / (zhi - zlo)
        for j, (s, groove, part) in enumerate(cols):
            if groove >= 0:
                s = s + .022 * math.sin(5 * k + 6.28 * noise(groove, seed + 3))
                a, b = -.4 + .75 * noise(groove, seed + 5), .65 + .75 * noise(groove, seed + 7)      # share of the height it runs over
                on = float(T.step(a - .1, a + .1, k) * (1 - T.step(b - .1, b + .1, k)))
            u = np.interp(s % total, run, t)
            q = A([np.interp(u, t, ring[:, i]) for i in range(3)])
            d = A([np.interp((u + e) % columns, t, ring[:, i]) for e in (.3, -.3) for i in (0, 1)])
            tan = unit(d[:2] - d[2:])
            plank = sum(1 for x in at if x < s)
            shade = 1 + tone * (2 * noise(plank % n, seed + 11) - 1)
            if groove >= 0 and part == 0:
                q[:2] += A([-tan[1], tan[0]]) * depth * on * np.sign(np.dot(p[r].mean(0)[:2] - q[:2], (-tan[1], tan[0])))
            out[r, j] = q
            colour[r, j] = np.clip(light * shade, 0, 1) if not (groove >= 0 and part == 0) else mix(light * shade, deep, on)
    g = T.grid(out, colour)
    g.sharp = 50
    return g


# ---------------------------------------------------------------- leaves
def leaf(path, width, normal, col, tip, crease, thick=.055):
    """One thick leaf along the path (3 points and more): pointed, puffed on both sides of a dark middle crease. normal: its upper side."""
    n = 6
    t = np.linspace(0, 1, n)
    ctrl = A(path, float)
    q = T.curve(np.hstack([ctrl, np.broadcast_to(A(normal, float), ctrl.shape)]), n)
    p, nn = q[:, :3], q[:, 3:]
    d = unit(np.gradient(p, axis=0))
    nn = unit(nn - d * (nn * d).sum(1)[:, None])
    s = np.cross(d, nn)
    w = width * A([.42, .86, 1.0, .86, .50, .03])
    h = thick * A([.7, 1, 1, .95, .7, .2])
    ring = [(-1, 0), (-.5, 1.0), (0, .35), (.5, 1.0), (1, 0), (0, -.8)]
    pts = A([[p[i] + s[i] * w[i] * a + nn[i] * h[i] * b for a, b in ring] for i in range(n)])
    c = A([[mix(crease if abs(a) < .1 else col, tip, .75 * t[i] if abs(a) >= .1 else .25 * t[i]) * (1.0 if b >= 0 else .8) for a, b in ring] for i in range(n)])
    g = T.grid(pts, c)
    g.sharp = 50
    return g


def clump(centre, radii, tiers, col, tip, crease, axis=(0, 0, 1), seed=1, sector=None, forward=(0, -1, 0), droop=.12):
    """Leaves in overlapping tiers over an ellipsoid dome like roof tiles. tiers, outer one first: (start angle from the axis, end angle, number, half width), degrees.
    droop: how far the tips stand out from the dome. axis: middle of the dome; sector: (from, to) azimuth in degrees round the axis measured from forward (default the full circle)."""
    fr = T.frame(axis, A(forward, float))                       # rows x, y (close to forward), z = axis
    c, rad = A(centre, float), A(radii, float)
    lo, hi = sector or (0, 360)

    def at(theta, phi, out=0.0):
        q = A([math.sin(phi) * math.sin(theta), math.cos(phi) * math.sin(theta), math.cos(theta)])
        return c + (q * (rad + out)) @ fr

    res = []
    for k, (t0, t1, n, wd) in enumerate(tiers):
        for i in range(n):
            j = noise(i + 17 * k, seed) - .5
            share = (i + (.5 if sector else .5 * (k % 2))) / n
            phi = math.radians(lo + (hi - lo) * share + 12 * j)
            a, b = math.radians(t0), math.radians(t1 + 8 * (noise(i + 31 * k, seed) - .5))
            off = .03 * k
            pts = [at(a, phi, off), at((a + b) / 2, phi, off + .05), at(b, phi, off + droop)]
            nrm = unit(((pts[1] - c) @ fr.T / rad ** 2) @ fr)
            res.append(leaf(pts, wd * (1 + .2 * j), nrm, mix(col, crease, .22 * (noise(i + 7 * k, seed + 2))), tip, crease))
    return res


def sprig(base, normal, fan, col, tip, crease, down=(0, 0, -1), lean=.10):
    """A small bunch of single leaves from one point, lying on a surface with the given normal. fan, lowest leaf first: (angle from down in degrees, length, half width)."""
    x, y, z = T.frame(normal, A(down, float))
    b, res = A(base, float), []
    for i, (deg, ln, wd) in enumerate(fan):
        a = math.radians(deg)
        d = y * math.cos(a) + x * math.sin(a)
        o = b + z * (.03 + .035 * i) - d * .04
        res.append(leaf([o, o + d * ln * .5 + z * (lean * .8), o + d * ln + z * lean * .5], wd, z, mix(col, crease, .2 * noise(i, 3)), tip, crease))
    return res
