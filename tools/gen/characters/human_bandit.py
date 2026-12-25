"""Bandit clothing pieces for the modular human body (human_body.py): shabby, ragged, no armour.

Run with Blender's bundled Python (trusted script, writes files):

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/gen/characters/human_bandit.py -- \
    [--out assets/source/eldoria-characters-human-bandits-v1.blend] [--specs assets/specs] \
    [--render assets/previews/characters-human-bandits-v1] [--threads N]

Every piece is an addon of one R15 host part (human_body.assemble places it and applies the host's body-type
scale). Cloth is a closed shell wrapped round the body mesh of its host, sampled by ray casts, so it follows
the body's own limb sizes. "_Belly" variants are sampled round torso plus Human_Belly_Shell (fat type).
Draft art; welding, scaling and fit are unverified in Studio. Deterministic.
"""
import argparse
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE))
import chars_common as cc  # noqa: E402
import orc_body as orc  # noqa: E402
import human_body as hb  # noqa: E402

KIT_ID = "characters-human-bandits-v1"
REPO = HERE.parents[2]
SOURCE_REL = f"assets/source/eldoria-{KIT_ID}.blend"
PREFIX = "Bandit_"
MAX_PIECE_TRIS = 4000
MAX_BANDIT_TRIS = 24000
TAU = 2 * math.pi
FRONT, BACK = 1.5 * math.pi, 0.5 * math.pi  # angle 0 = +X (character's right), front = -Z

_COLOURS = {
    "Sack": (138, 118, 84), "Olive": (88, 88, 56), "Rust": (128, 68, 42), "Slate": (74, 82, 92),
    "Mud": (92, 70, 50), "Soot": (48, 44, 42), "Bone": (164, 152, 126), "Wine": (104, 44, 40),
    "Leather": (96, 62, 36), "LeatherDark": (54, 36, 24), "Rope": (166, 140, 92), "Iron": (100, 102, 106),
    "HairBlack": (32, 27, 24), "HairGinger": (140, 72, 32), "HairAsh": (112, 92, 66),
    "HairSheen": (64, 52, 44),
    # Jerkin is the vest cloth: LeatherDark's colour under its own name, so a dye leaves belts and boots alone.
    "Jerkin": (54, 36, 24),
    "Moss": (76, 88, 50), "MossDark": (52, 62, 40), "Ochre": (136, 104, 56), "Linen": (148, 136, 110),
    "Plum": (86, 62, 74), "SlateDark": (52, 58, 68),
}
for _n, _rgb in _COLOURS.items():
    cc.PALETTE[PREFIX + _n] = (_rgb, 0.5 if _n == "Iron" else 0.0, 0.45 if _n == "Iron" else 0.9)
(SACK, OLIVE, RUST, SLATE, MUD, SOOT, BONE, WINE, LEATHER, DARK, ROPE, IRON, BLACK, GINGER, ASH, SHEEN,
 JERKIN, MOSS, MOSSDARK, OCHRE, LINEN, PLUM, SLATEDARK) = (PREFIX + n for n in _COLOURS)


# --------------------------------------------------------------------------- body envelopes (part frame)
def shifted(item, offset=(0, 0, 0)):
    """A human_body item's geometry in the reference frame of a part (offset = further shift)."""
    g = orc.Geo()
    src = item["geo"]
    d = item["centre"] + Vector(offset)
    g.verts = [v + d for v in src.verts]
    g.faces, g.mats, g.islands = src.faces, src.mats, src.islands
    return g


class Envelope:
    """Outermost radius of a set of body meshes, seen from a vertical axis."""

    def __init__(self, geos, cx=0.0, cz=0.0):
        self.trees = [t for g in geos for t in orc.Solid(g).trees]
        self.cx, self.cz = cx, cz

    def ray(self, y, a):
        d = Vector((math.cos(a), 0.0, math.sin(a)))
        origin = Vector((self.cx, y, self.cz)) + d * 4.0
        best = 0.0
        for t in self.trees:
            hit = t.ray_cast(origin, -d, 4.0)[0]
            if hit is not None:
                best = max(best, (hit - Vector((self.cx, y, self.cz))).dot(d))
        return best

    def radius(self, y, a, dy, da, below=-0.5):
        return max(self.ray(y + i * dy, a + j * da) for i in (below, 0, 0.5) for j in (-0.5, 0, 0.5))

    def point(self, y, a, r):
        return Vector((self.cx + r * math.cos(a), y, self.cz + r * math.sin(a)))


def cord(g, pts, radii, mat, segs=4, **kw):
    """hb.sweep with a low-poly cross-section (3 or 4 sides; triangle budget)."""
    hb.sweep(g, pts, radii, mat, segs=min(segs, 4), **kw)


COLS, ROWS = 0.66, 0.66  # grid density of every shell (assembled budget MAX_BANDIT_TRIS)


def cells_of(n, k=COLS, least=2):
    """A column/row count or index given on the design grid, on the built grid."""
    return max(least, round(n * k))


# --------------------------------------------------------------------------- shells
def grid_shell(g, nu, nv, closed, outer, inner, cells, mat):
    """Closed thick sheet: nu columns x nv rows of cells; side walls wherever a cell has no neighbour."""
    verts, index, faces, mats = [], {}, [], []
    cols = nu if closed else nu + 1

    def vid(side, i, j):
        key = (side, i % cols, j)
        if key not in index:
            index[key] = len(verts)
            verts.append((outer if side == 0 else inner)(i % cols, j))
        return index[key]

    present = {(i, j) for i in range(nu) for j in range(nv) if cells is None or cells(i, j)}
    for i, j in sorted(present):
        ring = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
        m = mat(i, j) if callable(mat) else mat
        faces.append([vid(0, *p) for p in ring])
        faces.append([vid(1, *p) for p in reversed(ring)])
        mats += [m, m]
        for k, (di, dj) in enumerate(((0, -1), (1, 0), (0, 1), (-1, 0))):
            other = ((i + di) % nu if closed else i + di, j + dj)
            if other not in present:
                p, q = ring[k], ring[(k + 1) % 4]
                faces.append([vid(0, *q), vid(0, *p), vid(1, *p), vid(1, *q)])
                mats.append(m)
    g.add(verts, faces, mats)


def noise(a, seed):
    return 0.6 * math.sin(7 * a + seed) + 0.4 * math.sin(13 * a + 2.3 * seed)


class Wrap:
    """One garment panel round an envelope. y0/y1 are floats or functions of the angle."""
    design = None  # row fractions the patches were designed on, if the panel is built with other rows

    def __init__(self, env, y0, y1, gap=0.022, th=0.024, segs=26, rows=8, arc=None, flare=None, hang=False,
                 floor=0.0, ts=None, snug=False, sloped=False):
        self.env, self.gap, self.th = env, gap, th
        self.closed = arc is None
        segs, rows = cells_of(segs, least=8), cells_of(rows, ROWS)
        self.nu = segs
        a0, a1 = arc or (0.0, TAU)
        self.angles = [a0 + (a1 - a0) * i / segs for i in range(segs if self.closed else segs + 1)]
        ts = ts or [j / rows for j in range(rows + 1)]
        self.nv, self.ts = len(ts) - 1, ts
        da = (a1 - a0) / segs
        self.ys, rad = [], []
        for a in self.angles:
            lo = y0(a) if callable(y0) else y0
            hi = y1(a) if callable(y1) else y1
            ys = [lo + (hi - lo) * t for t in ts]
            dy = (hi - lo) / self.nv
            if sloped:  # sample the shoulder slope at its own row spacing, or the garment turns square there
                r = [max(env.radius(y, a, ys[j] - ys[j - 1] if j else dy, da, -0.2), floor)
                     for j, y in enumerate(ys)]
            else:
                r = [max(env.radius(y, a, dy, da, -0.15 if j == self.nv else -0.5), floor)
                     for j, y in enumerate(ys)]
            if snug:
                r[-1] = max(env.radius(hi, a, 0.0, da), floor) - 0.012
            if hang:  # loose cloth never tucks back in below a wider place
                for j in range(self.nv - 1, -1, -1):
                    r[j] = max(r[j], r[j + 1])
            self.ys.append(ys)
            rad.append(r)
        n = len(rad)
        for i in range(n):  # bridge narrow gaps (between toes, under the chin)
            left = rad[(i - 1) % n if self.closed else max(i - 1, 0)]
            right = rad[(i + 1) % n if self.closed else min(i + 1, n - 1)]
            rad[i] = [max(r, (p + q) / 2) for r, p, q in zip(rad[i], left, right)]
        if flare:
            rad = [[r + flare(a, t) for r, t in zip(row, ts)] for a, row in zip(self.angles, rad)]
        self.rad = rad
        self.sloped = sloped

    def point(self, i, j, extra):
        """Garment vertex, extra studs off the sampled surface: outward, or with sloped along the profile
        normal, so that layers keep their distance where the shoulders run almost flat."""
        ys, rad = self.ys[i], self.rad[i]
        out = Vector((1.0, 0.0))
        if self.sloped:
            lo, hi = max(j - 1, 0), min(j + 1, self.nv)
            out = Vector((ys[hi] - ys[lo], max(rad[lo] - rad[hi], 0.0))).normalized()
        return self.env.point(ys[j] + extra * out.y, self.angles[i], rad[j] + extra * out.x)

    def add(self, g, mat, cells=None):
        grid_shell(g, self.nu, self.nv, self.closed, lambda i, j: self.point(i, j, self.gap + self.th),
                   lambda i, j: self.point(i, j, self.gap), cells, mat)
        return self

    def patch(self, g, i0, j0, w, h, mat, lift=0.012):
        """A sewn-on patch: the garment's own cells, lifted."""
        nv = len(self.design) - 1 if self.design else self.nv
        i0, j0 = round(i0 * COLS), int(j0 * ROWS)
        w, h = cells_of(w), min(cells_of(h, ROWS, 1), nv - j0)
        if self.design:  # own row spacing: keep the patch at its designed height and size
            a, b = (min(range(len(self.ts)), key=lambda k: abs(self.ts[k] - self.design[j])) for j in (j0, j0 + h))
            j0, h = a, max(b - a, 1)
        if not self.closed:
            i0 = min(i0, self.nu - w)
        base = self.gap + self.th
        n = len(self.angles)

        def at(extra):
            return lambda i, j: self.point((i0 + i) % n if self.closed else i0 + i, j0 + j, extra)

        grid_shell(g, w, h, False, at(base + lift), at(base - 0.008), None, mat)
        for i in (0, w):  # two crude stitches on each side edge
            for j in range(h // 2, h // 2 + 1):
                a, b = at(base + lift + 0.004)(i, j), at(base + lift + 0.004)(i, j + 1)
                c = a.lerp(b, 0.5)
                axis = self.env.point(c.y, 0, 0)
                side = (b - a).cross(c - axis).normalized() * 0.035
                cord(g, [c - side, c + side], 0.008, DARK, segs=3)

    def col(self, angle):
        """Column index nearest to an angle."""
        return min(range(len(self.angles)),
                   key=lambda i: abs(math.remainder(self.angles[i] - angle, TAU)))

    def surface(self, y, a, extra=0.0):
        return self.env.point(y, a, self.env.radius(y, a, 0.04, 0.12) + self.gap + self.th + extra)


def ragged(base, amp, seed):
    return lambda a: base + amp * noise(a, seed)


# --------------------------------------------------------------------------- torso garments
HOLES = True  # False only for the coverage QA of fitted families: the torn holes would count as gaps
NECK_TS = [0, 0.19, 0.38, 0.56, 0.71, 0.82, 0.89, 0.945, 1.0]  # dense over the shoulder dome
def shirt(e, fat, ts=NECK_TS):  # ts, gap, th, line, segs: only the people kit passes them
    g = orc.Geo()
    bottom = -1.0 if fat else -0.92

    def neck(a):
        front = math.exp(-(math.remainder(a - FRONT, TAU) / 0.30) ** 2)
        return 0.815 - 0.34 * front

    w = Wrap(e, ragged(bottom, 0.055, 1.0), neck, segs=30, ts=ts, snug=True, sloped=True)
    c, m = w.col(FRONT), w.col(BACK)
    holes = {(c + 2, 1), (c - 3, 3), (m + 1, 2), (m + 2, 2), (m + 2, 3)}
    w.design = None if ts is NECK_TS else NECK_TS

    def row(j):  # designed row holding the middle of built row j
        if not w.design:
            return j
        return max(k for k, t in enumerate(w.design) if t <= (ts[j] + ts[j + 1]) / 2)

    w.add(g, SACK, cells=lambda i, j: not HOLES or (i, row(j)) not in holes)
    w.patch(g, 8, 2, 4, 3, OLIVE)
    w.patch(g, 3, 6, 4, 3, MUD)
    cord(g, [w.point(i, w.nv, w.gap + w.th) for i in range(w.nu)], 0.016, MUD, segs=3, closed=True,
             flat_axis=(0, 1, 0))
    lace = [w.surface(y, FRONT + s, 0.0) for y, s in ((0.66, -0.13), (0.60, 0.10), (0.55, -0.05), (0.49, 0.02))]
    cord(g, lace, 0.011, DARK, segs=3)
    return g


def vest(e, fat, ts=NECK_TS):
    g = orc.Geo()
    half = 0.30 if fat else 0.34
    w = Wrap(e, ragged(-0.92 if fat else -0.74, 0.035, 2.0), ragged(0.765, 0.01, 0.0), gap=0.066, th=0.028,
             segs=30, ts=ts, sloped=True, arc=(FRONT + half, FRONT + TAU - half))
    w.add(g, JERKIN)
    w.patch(g, 2, 1, 4, 3, RUST)
    w.patch(g, 22, 5, 4, 2, SACK)
    w.patch(g, 13, 3, 4, 4, OLIVE)
    for i in (0, w.nu):  # edge binding
        cord(g, [w.point(i, j, w.gap + w.th) for j in range(w.nv + 1)], 0.022, LEATHER, segs=3)
    return g


def coat_upper(e, fat, ts=NECK_TS):
    g = orc.Geo()
    w = Wrap(e, -0.97 if fat else -0.86, 0.805, gap=0.072, th=0.030, segs=30, ts=ts, sloped=True,
             arc=(FRONT + 0.27, FRONT + TAU - 0.27))
    w.add(g, SLATE)
    w.patch(g, 3, 3, 3, 3, MUD)
    w.patch(g, 17, 6, 4, 3, SOOT)
    w.patch(g, 23, 1, 3, 3, WINE)
    for i, s in ((0, 1), (w.nu, -1)):  # floppy lapels
        pts = [w.point(i, j, w.gap + w.th + 0.01) for j in range(3, w.nv + 1)]
        cord(g, pts, [0.02 + 0.09 * math.sin(math.pi * k / (len(pts) - 1)) for k in range(len(pts))], SOOT, segs=6, flat=0.3)
    collar = [w.env.point(0.80 + 0.03 * math.sin(3 * a), a, w.env.radius(0.79, a, 0.02, 0.1) + 0.10)
              for a in (FRONT + 0.5 + (TAU - 1.0) * i / 10 for i in range(11))]
    cord(g, collar, [0.03] + [0.075] * 9 + [0.03], SOOT, segs=6, flat=0.55, flat_axis=(0, 1, 0))
    return g


def beside_hand(a):
    """Skirt flare factor: full at the front and back, almost none at the sides where the hands hang."""
    return 1.0 - 0.85 * math.cos(a) ** 2


def coat_flaps(e, fat):
    g = orc.Geo()
    # Two tails split at the back, open at the front.
    for k, (a0, a1, low) in enumerate(((FRONT + 0.42 - TAU, BACK - 0.05, -1.22),
                                       (BACK + 0.05, FRONT - 0.42, -1.06))):
        def hem(a, low=low, k=k):
            return low + 0.13 * noise(a * 1.7, 3.0 + k)

        w = Wrap(e, hem, 0.21, gap=0.085, th=0.032, segs=13, rows=8, arc=(a0, a1), hang=True,
                 flare=lambda a, t: 0.12 * beside_hand(a) * (1 - t) ** 2 + 0.025 * (1 - t) * math.sin(9 * a))
        w.add(g, SLATE)
        w.patch(g, 3 + 3 * k, 1 + k, 3, 2, MUD if k else WINE)
    return g


def tunic_top(e, fat, ts=NECK_TS, low=None):
    g = orc.Geo()

    def neck(a):
        return 0.81 - 0.22 * math.exp(-(math.remainder(a - FRONT, TAU) / 0.42) ** 2)

    w = Wrap(e, low or (-0.98 if fat else -0.85), neck, gap=0.03, th=0.03, segs=30, ts=ts, snug=True,
             sloped=True)
    w.design = None if ts is NECK_TS else NECK_TS
    w.add(g, RUST)
    w.patch(g, 16, 5, 5, 3, SACK)
    w.patch(g, 25, 1, 4, 3, MUD)
    w.patch(g, 6, 4, 4, 3, OLIVE)
    cord(g, [w.point(i, w.nv, w.gap + w.th) for i in range(w.nu)], 0.026, SOOT, segs=5, closed=True,
             flat_axis=(0, 1, 0))
    return g


def tunic_skirt(e, fat):
    g = orc.Geo()
    w = Wrap(e, lambda a: -0.70 + 0.12 * noise(a * 1.3, 5.0), 0.215, gap=0.05, th=0.028, segs=30, rows=7,
             hang=True, flare=lambda a, t: 0.07 * beside_hand(a) * (1 - t) ** 2 + 0.02 * (1 - t) * math.sin(11 * a))
    slits = {w.col(0.0), w.col(math.pi), w.col(FRONT) + 1}
    w.add(g, RUST, cells=lambda i, j: not (i in slits and j < 2))
    w.patch(g, 8, 2, 4, 3, OLIVE)
    w.patch(g, 5, 1, 4, 3, SACK)
    return g


def trousers_hips(e, fat, gap=0.018, th=0.022):
    g = orc.Geo()
    def waist(a):
        return 0.198 - (0.07 * math.exp(-(math.remainder(a - FRONT, TAU) / 0.9) ** 2) if fat else 0.0)

    w = Wrap(e, -0.20, waist, gap=gap, th=th, segs=28, rows=4)
    w.add(g, MUD)
    # Gusset closing the crotch between the legs.
    orc.ellipsoid(g, (0, -0.19, 0.0), (0.46, 0.085, 0.40), MUD, u=8, v=4, e=2.6)
    return g


def belt_ring(e, y, gap, tilt=0.0, n=22):
    """Belt line; it lies closer at the sides, where the forearms hang."""
    return [e.point(y + tilt * math.cos(a), a, e.radius(y + tilt * math.cos(a), a, 0.08, TAU / n)
                    + gap - 0.03 * math.cos(a) ** 4)
            for a in (TAU * i / n for i in range(n))]


def strap(g, ring, e, half_h, th, mat):
    """Closed flat band with a rectangular section: tall, thin in the radial direction."""
    n = len(ring)
    verts = []
    for p in ring:
        out = Vector((p.x - e.cx, 0.0, p.z - e.cz)).normalized() * th / 2
        up = Vector((0.0, half_h, 0.0))
        verts += [p - out - up, p + out - up, p + out + up, p - out + up]
    faces = [[4 * i + k, 4 * i + (k + 1) % 4, 4 * ((i + 1) % n) + (k + 1) % 4, 4 * ((i + 1) % n) + k]
             for i in range(n) for k in range(4)]
    g.add(verts, faces, mat)


def rope_belt(e, fat):
    g = orc.Geo()
    y = -0.02 if fat else 0.10
    gap = 0.115 if fat else 0.13
    for dy in (-0.026, 0.026):
        cord(g, belt_ring(e, y + dy, gap), 0.029, ROPE, segs=3 if dy < 0 else 4, closed=True)
    knot = e.point(y, FRONT + 0.35, e.radius(y, FRONT + 0.35, 0.1, 0.2) + 0.17)
    orc.ellipsoid(g, knot, (0.075, 0.075, 0.055), ROPE, u=8, v=5)
    for dx, l in ((-0.06, 0.42), (0.07, 0.55)):
        cord(g, [knot, knot + Vector((dx, -0.15, -0.07)), knot + Vector((dx * 1.5, -l, -0.09))],
                 [0.030, 0.028, 0.028], ROPE, segs=6)
        orc.ellipsoid(g, knot + Vector((dx * 1.5, -l - 0.02, -0.09)), (0.045, 0.06, 0.045), ROPE, u=6, v=4)
    return g


def leather_belt(e, fat):
    g = orc.Geo()
    y = -0.04 if fat else 0.09
    tilt = 0.02 if fat else 0.05
    strap(g, belt_ring(e, y, 0.105 if fat else 0.095, tilt), e, 0.055, 0.028, DARK)
    c = e.point(y - tilt, FRONT, e.radius(y - tilt, FRONT, 0.08, 0.1) + (0.14 if fat else 0.125))
    cord(g, [c + Vector(p) for p in ((-0.09, -0.07, 0), (0.09, -0.07, 0), (0.09, 0.07, 0), (-0.09, 0.07, 0))],
             0.022, IRON, segs=5, closed=True)
    return g


def pouch(side, size, mat, flap):
    def build(e, fat):
        g = orc.Geo()
        a = FRONT + side
        y = -0.14 if fat else -0.06
        r = max(e.radius(yy, a, 0.1, 0.3) for yy in (y - 0.15, y, y + 0.15))
        c = e.point(y, a, r + 0.12 + size[2] * 0.6)
        turn = math.degrees(math.atan2(math.cos(a), math.sin(a)))
        orc.ellipsoid(g, c, size, mat, rot=(0, turn, 0), u=8, v=5, e=3.2)
        orc.ellipsoid(g, c + Vector((0, size[1] * 0.6, 0)), (size[0] * 1.1, size[1] * 0.45, size[2] * 1.15), flap,
                      rot=(0, turn, 0), u=8, v=4, e=3.2)
        out = Vector((math.cos(a), 0, math.sin(a)))
        orc.ellipsoid(g, c + out * size[2] * 1.15 + Vector((0, size[1] * 0.3, 0)), (0.028, 0.035, 0.02), IRON,
                      rot=(0, turn, 0), u=6, v=4)
        cord(g, [c + Vector((0, size[1], 0)), c - out * 0.09 + Vector((0, size[1] + 0.12, 0))], 0.035, DARK,
                 segs=5)
        return g
    return build


# --------------------------------------------------------------------------- limbs
LEG_TS = [0, 0.07, 0.18, 0.38, 0.65, 0.86, 1.0]  # dense round the knee
SHIN_TS = [0, 0.3, 0.6, 0.8, 0.92, 1.0]
THIGH_TS = [0, 0.02, 0.18, 0.38, 0.65, 0.86, 1.0]  # second ring just above the closed hem
def band(y0, y1, mat, gap=0.022, th=0.024, segs=18, rows=4, rag=0.0, seed=0.0, patches=(), cap=False, ts=None,
         flare=0.0, hems=(), knee=False):
    """A sleeve / trouser leg / arm band round one limb; rag = torn lower edge."""
    def build(e, fat):
        g = orc.Geo()
        lo = ragged(y0, rag, seed) if rag else y0
        w = Wrap(e, lo, y1, gap=gap, th=th, segs=segs, rows=rows,
                 flare=(lambda a, t: flare * (1 - t) ** 2) if flare else None, ts=ts or (CAP_TS if cap else None))
        if cap:  # close over the shoulder / hip dome
            for i in range(len(w.angles)):
                w.rad[i][-1] = 0.0015 - w.gap  # no hole at the top: slanted rays would see the dome through it
                w.rad[i][-2] += 0.02
        if knee:  # close the thigh hem into a bag over the knee ball (no skin seen from below when bent)
            for i in range(len(w.angles)):
                w.rad[i][0] = 0.006 - w.gap
        w.add(g, mat)
        for i0, j0, pw, ph, pm in patches:
            w.patch(g, i0, j0, pw, ph, pm)
        for j, hm in hems:
            cord(g, [w.point(i, j, w.gap + w.th) for i in range(w.nu)], 0.024, hm, segs=5, closed=True,
                     flat_axis=(0, 1, 0))
        return g
    return build


def wraps(y0, y1, turns, mat, mat2, gap=0.018):
    """Spiral cloth strips round a shin or forearm over a thin under-wrap."""
    def build(e, fat):
        g = orc.Geo()
        w = Wrap(e, y0, y1, gap=gap, th=0.016, segs=15, rows=5)
        w.add(g, mat)
        n = turns * 8
        pts = []
        for k in range(n + 1):
            y = y0 + 0.03 + (y1 - y0 - 0.06) * k / n
            a = TAU * k / 8
            pts.append(e.point(y, a, e.radius(y, a, 0.06, TAU / 8) + gap + 0.022))
        cord(g, pts, 0.044, mat2, segs=3, flat=0.45, flat_axis=(0, 1, 0))
        orc.ellipsoid(g, pts[-1], (0.055, 0.055, 0.055), mat2, u=6, v=3)
        cord(g, [pts[-1], pts[-1] + Vector((0.03, -0.12, -0.03)), pts[-1] + Vector((0.04, -0.24, -0.02))],
                 [0.028, 0.022, 0.006], mat2, segs=3, flat=0.5)
        return g
    return build


def boot_shaft(mat, cuff, top):
    def build(e, fat):
        g = orc.Geo()
        w = Wrap(e, -0.645, top, gap=0.04, th=0.035, segs=16, rows=5, flare=lambda a, t: 0.025 * t ** 3)
        w.add(g, mat)
        cord(g, [w.point(i, w.nv, w.gap + w.th) + Vector((0, 0.025 * noise(w.angles[i], 4.0), 0))
                     for i in range(w.nu)], 0.038, cuff, segs=4, closed=True, flat_axis=(0, 1, 0))
        cord(g, [w.point(i, 1, w.gap + w.th) for i in range(w.nu)], 0.022, cuff, segs=3, closed=True,
                 flat_axis=(0, 1, 0))
        return g
    return build


def boot_foot(mat, toe):
    """Closed boot over the whole foot with a flat sole."""
    def build(e, fat):
        g = orc.Geo()
        ys = [-0.175, -0.11, -0.05, 0.02, 0.10, 0.175]
        segs = 12
        rows = []
        for y in ys:
            sy = min(max(y, -0.145), 0.13)
            rows.append([max(e.radius(sy, TAU * i / segs, 0.04, TAU / segs), 0.13) + 0.04 for i in range(segs)])
        verts, faces = [], []
        for y, row in zip(ys, rows):
            verts += [e.point(y, TAU * i / segs, r) for i, r in enumerate(row)]
        for j in range(len(ys) - 1):
            for i in range(segs):
                k = (i + 1) % segs
                faces.append([j * segs + i, j * segs + k, (j + 1) * segs + k, (j + 1) * segs + i])
        for j, y, rev in ((0, -0.18, True), (len(ys) - 1, 0.19, False)):
            p = len(verts)
            verts.append(Vector((e.cx, y, e.cz)))
            for i in range(segs):
                a, b = j * segs + i, j * segs + (i + 1) % segs
                faces.append([b, a, p] if rev else [a, b, p])
        g.add(verts, faces, mat)
        cord(g, [e.point(-0.158, TAU * i / segs, r + 0.008) for i, r in enumerate(rows[1])], 0.032, DARK,
                 segs=3, closed=True, flat_axis=(0, 1, 0))
        cord(g, [e.point(-0.02, a, rows[2][round(a / TAU * segs) % segs] + 0.005)
                     for a in (FRONT + TAU * k / 12 for k in range(-2, 3))], 0.02, toe, segs=3)
        return g
    return build


# --------------------------------------------------------------------------- head
def hairline(front, side, back, rag=0.0, seed=0.0):
    def y(a):
        s = math.sin(a)  # -1 front, +1 back
        base = side + (front - side) * s * s if s < 0 else side + (back - side) * s * s
        return base + rag * noise(a, seed)
    return y


SKULL_TS = [0, 0.25, 0.48, 0.68, 0.82, 0.92, 1.0]
CAP_TS = [0, 0.25, 0.5, 0.7, 0.85, 0.94, 1.0]  # dense over a shoulder or hip dome


def skull_cap(e, g, mat, y0, gap, th, flare=None, segs=26, ts=SKULL_TS):
    w = Wrap(e, y0, 0.585, gap=gap, th=th, segs=segs, ts=ts, flare=flare)
    for i in range(len(w.angles)):
        w.ys[i][-1] = 0.60
        w.rad[i][-1] = 0.02
    w.add(g, mat)
    return w


def crown(y=0.6):
    return Vector((0, y, 0.03))


def clump(w, amp, seed):
    """Break the smooth dome of a hair cap into uneven clumps."""
    for i, a in enumerate(w.angles):
        for j in range(w.nv):
            w.rad[i][j] += amp * (0.5 + 0.5 * math.sin(5 * a + 2.7 * j + seed)) + amp * 0.4 * (i % 2)


def lock(g, w, mat, root, tip, width, lift=0.04, bend=0.0, raise_=0.0):
    """A flat tapered lock lying on the cap from root (y, angle) to tip (y, angle), its end standing off."""
    (y0, a0), (y1, a1) = root, tip
    pts = [w.surface(y0, a0, raise_ - 0.02), w.surface((y0 + y1) / 2, (a0 + a1) / 2 + bend, raise_ + 0.012),
           w.surface(y1, a1, raise_ + lift)]
    out = (pts[1] - Vector((0, 0.1, 0.03))).normalized()
    cord(g, pts, [width * 0.75, width, 0.004], mat, segs=3, flat=0.4, flat_axis=tuple(out))


def jitter(k, seed):
    return math.sin(12.9898 * k + 4.1 * seed)


def hair_messy(e, fat):
    g = orc.Geo()
    w = skull_cap(e, g, ASH, hairline(0.34, 0.10, -0.24, 0.07, 1.0), 0.02, 0.035)
    clump(w, 0.035, 1.0)
    for k in range(13):  # tousled tufts from the crown
        a = TAU * k / 13 + 0.2 * jitter(k, 1)
        lock(g, w, ASH, (0.57, a - 0.9), (0.42 + 0.06 * jitter(k, 2), a + 0.15 * jitter(k, 3)), 0.085,
             lift=0.09 + 0.05 * jitter(k, 4), bend=0.25 * jitter(k, 5))
    hem = hairline(0.34, 0.10, -0.24)
    for k in range(18):  # uneven ends all round the hairline
        a = TAU * k / 18 + 0.12 * jitter(k, 6)
        front = math.sin(a) < -0.6
        end = max(hem(a) - 0.07 - 0.05 * jitter(k, 7), 0.255 if front else -0.34)
        lock(g, w, ASH, (hem(a) + 0.17, a + (0.35 if front else 0.12 * jitter(k, 8))), (end, a), 0.075,
             lift=0.035 + 0.03 * abs(jitter(k, 9)))
    return g


def hair_ponytail(e, fat):
    g = orc.Geo()
    hem = hairline(0.40, 0.12, -0.20, 0.025, 3.0)
    w = skull_cap(e, g, BLACK, hem, 0.018, 0.026)
    clump(w, 0.012, 2.0)
    for k in range(18):  # strands combed back to the tie, two shades so they read
        a = BACK + TAU * (k + 0.5) / 18
        d = math.remainder(a - BACK, TAU)
        lock(g, w, SHEEN if k % 3 else BLACK, (hem(a) + 0.02, a),
             (0.30 + 0.24 * (1 - abs(d) / math.pi), BACK + d * 0.35), 0.055 + 0.012 * jitter(k, 2),
             lift=0.02, raise_=0.022)
    base = w.surface(0.34, BACK, 0.03)
    for dx, l, spread in ((0.0, 1.0, 0.0), (0.09, 0.80, 1.0), (-0.09, 0.90, -1.0)):
        pts = [base + Vector(p) for p in ((0, 0, -0.04), (dx * 0.6, 0.08, 0.16), (dx * 1.3, -0.10, 0.31),
                                          (dx * 1.5 + 0.02 * spread, -0.42 * l, 0.34),
                                          (dx * 1.1 + 0.08, -0.82 * l, 0.27))]
        cord(g, pts, [0.075, 0.095, 0.115, 0.085, 0.006], BLACK, segs=4)
    tie = base + Vector((0, 0.055, 0.10))
    cord(g, [tie + Vector((0.13 * math.cos(a), 0.085 * math.sin(a), -0.05 * math.sin(a)))
                 for a in (TAU * i / 10 for i in range(10))], 0.035, WINE, segs=4, closed=True, flat_axis=(1, 0, 0))
    for s in (-1, 1):  # loose strands at the temples
        a = FRONT + 1.05 * s
        cord(g, [w.surface(0.38, a, -0.01), w.surface(0.18, a + 0.12 * s, 0.05),
                     w.surface(-0.06, a + 0.12 * s, 0.03)], [0.04, 0.032, 0.003], BLACK, segs=3)
    return g


def mohawk(e, fat):
    g = orc.Geo()
    # Shaved sides stay bare skin: only a narrow strip of roots and the spikes.
    path = [(0.40, -0.46), (0.53, -0.37), (0.60, -0.22), (0.62, -0.05), (0.62, 0.12), (0.57, 0.31), (0.46, 0.47),
            (0.30, 0.55), (0.12, 0.57)]
    heights = [0.17, 0.28, 0.36, 0.40, 0.39, 0.34, 0.28, 0.21, 0.13]
    mid = Vector((0, 0.1, 0.03))
    cord(g, [Vector((0, y, z)) for y, z in path], 0.095, GINGER, segs=4, flat=0.4,
             flat_axis=(0, 1, 0.3))
    for k, ((y, z), h) in enumerate(zip(path, heights)):
        for side, scale in ((0.0, 1.0), (1.0 if k % 2 else -1.0, 0.72)):
            p = Vector((0.055 * side, y - 0.01 * abs(side), z + 0.03 * side * side))
            out = (Vector((0, y, z)) - mid).normalized()
            tip = p + out * h * scale + Vector((0.09 * side + 0.02 * jitter(k, 1), 0, 0.09))
            cord(g, [p - out * 0.04, p.lerp(tip, 0.45) + Vector((0, 0, -0.02)), tip], [0.10, 0.08, 0.005],
                     GINGER, segs=4, flat=0.85, flat_axis=(1, 0, 0))
    return g


def hood(e, fat):
    g = orc.Geo()

    def inside_face(w, i, j):
        ys = (w.ys[i][j] + w.ys[(i + 1) % len(w.ys)][j + 1]) / 2
        a = w.angles[i] + math.pi / w.nu
        return abs(math.remainder(a - FRONT, TAU)) < 0.95 and ys < 0.37

    w = Wrap(e, ragged(-0.60, 0.045, 6.0), 0.60, gap=0.07, th=0.035, segs=30, rows=12, floor=0.33,
             flare=lambda a, t: 0.09 * (1 - t) ** 4 + 0.015 * math.sin(8 * a) * (1 - t))
    for i in range(len(w.angles)):
        w.rad[i][-1] = 0.03
        w.rad[i][-2] = max(w.rad[i][-2], 0.24)
    w.add(g, OLIVE, cells=lambda i, j: not inside_face(w, i, j))
    w.patch(g, 9, 5, 4, 3, MUD)
    w.patch(g, 0, 3, 4, 3, SACK)
    tip = w.surface(0.45, BACK, -0.04)
    cord(g, [tip, tip + Vector((0, -0.06, 0.17)), tip + Vector((0.02, -0.30, 0.22))], [0.17, 0.09, 0.008],
             OLIVE, segs=8, flat=0.6, flat_axis=(1, 0, 0))
    return g


def headscarf(e, fat, line=(0.29, 0.18, -0.10), gap=0.02, th=0.03, segs=26, ts=SKULL_TS):
    g = orc.Geo()
    w = skull_cap(e, g, WINE, hairline(*line), gap, th, segs=segs, ts=ts)
    cord(g, [w.point(i, 0, w.gap + w.th) for i in range(w.nu)], 0.028, SOOT, segs=5, closed=True,
             flat_axis=(0, 1, 0))
    knot = w.surface(0.02, BACK, 0.04)
    orc.ellipsoid(g, knot, (0.10, 0.08, 0.075), WINE, u=8, v=4)
    for s in (-1, 1):
        cord(g, [knot, knot + Vector((0.13 * s, -0.16, 0.09)), knot + Vector((0.17 * s, -0.40, 0.07))],
                 [0.05, 0.09, 0.012], WINE, segs=6, flat=0.25)
    for k in (-3, 2, 8):
        p = w.point((w.col(FRONT) + k) % w.nu, 2, w.gap + w.th)
        orc.ellipsoid(g, p, (0.035, 0.035, 0.035), BONE, u=8, v=4)
    return g


def face_mask(e, fat):
    g = orc.Geo()

    def lower(a):
        d = abs(math.remainder(a - FRONT, TAU))
        return -0.56 + 0.34 * min(d / 1.45, 1.0)

    w = Wrap(e, lower, -0.005, gap=0.02, th=0.022, segs=18, rows=6, arc=(FRONT - 1.45, FRONT + 1.45), floor=0.24)
    w.add(g, SOOT)
    w.patch(g, 11, 1, 3, 2, SLATE)
    back = [w.env.point(-0.03 - 0.03 * math.sin((a - FRONT - 1.45) / (TAU - 2.9) * math.pi), a,
                        w.env.radius(-0.05, a, 0.1, 0.2) + 0.012)
            for a in (FRONT + 1.45 + (TAU - 2.9) * i / 14 for i in range(15))]
    cord(g, back, 0.03, SOOT, segs=5, flat=0.5, flat_axis=(0, 1, 0))
    return g


def floppy_hat(e, fat):
    g = orc.Geo()
    skull_cap(e, g, MUD, hairline(0.31, 0.30, 0.24), 0.045, 0.04,
              flare=lambda a, t: 0.02 * math.sin(3 * a + 1) * t)
    n, m = 22, 3
    inner_r = [e.radius(0.31, TAU * i / n, 0.1, TAU / n) + 0.055 for i in range(n)]

    def at(dy):
        def point(i, j):
            a = TAU * i / n
            t = j / m
            width = 0.33 + 0.05 * noise(a, 2.0)
            droop = -0.13 * t * t + 0.07 * t * math.sin(2 * a + 0.6)
            droop += 0.22 * t * math.exp(-(math.remainder(a - FRONT, TAU) / 0.8) ** 2)  # front turned up: eyes show
            p = e.point(0.31, a, inner_r[i] + width * t)
            return p + Vector((0, droop + dy, 0))
        return point

    grid_shell(g, n, m, True, at(0.04), at(0.0), lambda i, j: not (j == m - 1 and i in (4, 13)), MUD)
    cord(g, [e.point(0.37, TAU * i / n, inner_r[i] + 0.05) for i in range(n)], 0.035, DARK, segs=5,
             closed=True, flat_axis=(0, 1, 0))
    p = e.point(0.40, 0.3, e.radius(0.38, 0.3, 0.1, 0.2) + 0.12)
    cord(g, [p, p + Vector((0.09, 0.22, 0.10)), p + Vector((0.07, 0.40, 0.30))], [0.012, 0.055, 0.004], BONE,
             segs=6, flat=0.2, flat_axis=(1, 0, 0))
    return g


def eyepatch(e, fat):
    g = orc.Geo()
    eye_a = math.atan2(-0.47, -0.17)
    r = e.radius(0.105, eye_a, 0.08, 0.2)
    c = e.point(0.105, eye_a, r + 0.012)
    orc.ellipsoid(g, c, (0.12, 0.095, 0.03), DARK, rot=(0, 18, 0), u=10, v=5, e=2.6)
    pts = []
    n = 18
    for k in range(n):
        a = eye_a + TAU * k / n
        y = 0.105 + 0.21 * min(abs(math.remainder(TAU * k / n, TAU)) / 0.6, 1.0)  # over the other brow
        pts.append(e.point(y, a, e.radius(y, a, 0.05, TAU / n) + 0.016))
    cord(g, pts, 0.018, DARK, segs=5, closed=True)
    return g


# --------------------------------------------------------------------------- piece table
def envelopes(items, names=None, belly="Human_Belly_Shell"):
    """(host, fat) -> Envelope in the host part's reference frame. names: part -> item name of another body
    family (default: the Human_ reference parts); belly None = the belly is part of the torso mesh."""
    names = {**{p: "Human_" + p for p in orc.PARTS}, **(names or {})}
    head = shifted(items[names["Head"]])
    extra = [items[belly]] if belly else []
    out = {}
    for part in orc.PARTS:
        cz = 0.03 if part == "Head" else 0.0
        geos = [head if part == "Head" else shifted(items[names[part]])]
        out[part, False] = out[part, True] = Envelope(geos, cz=cz)
    lift = hb.att("LowerTorso", "WaistRigAttachment") - hb.att("UpperTorso", "WaistRigAttachment")
    # Cloth of the upper torso hangs over the pelvis, so it is sampled round both.
    chest = [shifted(items[names["UpperTorso"]]), shifted(items[names["LowerTorso"]], -lift)]
    out["UpperTorso", False] = Envelope(chest)
    out["UpperTorso", True] = Envelope([*chest, *(shifted(b) for b in extra)])
    legs = []
    for side in ("Left", "Right"):
        hip = hb.att("LowerTorso", side + "HipRigAttachment") - hb.att(side + "UpperLeg", side + "HipRigAttachment")
        legs.append(shifted(items[names[side + "UpperLeg"]], hip))
    lower = shifted(items[names["LowerTorso"]])
    out["LowerTorso", False] = Envelope([lower, *legs])
    out["LowerTorso", True] = Envelope([lower, *legs, *(shifted(b, lift) for b in extra)])
    return out


def pieces_table():
    """name -> (builder(envelope, fat), host part, has belly variant)."""
    t = {
        "Shirt_Torn": (shirt, "UpperTorso", True),
        "Vest_Patched": (vest, "UpperTorso", True),
        "Coat_Upper": (coat_upper, "UpperTorso", True),
        "Coat_Flaps": (coat_flaps, "LowerTorso", True),
        "Tunic_Top": (tunic_top, "UpperTorso", True),
        "Tunic_Skirt": (tunic_skirt, "LowerTorso", True),
        "Trousers_Hips": (trousers_hips, "LowerTorso", True),
        "Belt_Rope": (rope_belt, "LowerTorso", True),
        "Belt_Leather": (leather_belt, "LowerTorso", True),
        "Pouch_Left": (pouch(-0.75, (0.14, 0.17, 0.085), LEATHER, DARK), "LowerTorso", True),
        "Pouch_Right": (pouch(0.95, (0.10, 0.13, 0.075), OLIVE, LEATHER), "LowerTorso", True),
        "Hair_Messy": (hair_messy, "Head", False),
        "Hair_Ponytail": (hair_ponytail, "Head", False),
        "Mohawk": (mohawk, "Head", False),
        "Hood_Ragged": (hood, "Head", False),
        "Headscarf": (headscarf, "Head", False),
        "Face_Mask": (face_mask, "Head", False),
        "Hat_Floppy": (floppy_hat, "Head", False),
        "Eyepatch_Left": (eyepatch, "Head", False),
    }
    limb = {
        # arms
        "Sleeve_Upper_Left": ("LeftUpperArm", band(-0.33, 0.64, SACK, rows=7, rag=0.06, seed=1.0, cap=True,
                                                   patches=[(12, 2, 3, 2, OLIVE)])),
        "Sleeve_Upper_Right": ("RightUpperArm", band(-0.24, 0.64, SACK, rows=6, rag=0.08, seed=4.0, cap=True)),
        "TunicSleeve_Left": ("LeftUpperArm", band(-0.13, 0.64, RUST, segs=16, rag=0.05, seed=6.0, cap=True)),
        "TunicSleeve_Right": ("RightUpperArm", band(-0.10, 0.64, RUST, segs=16, rag=0.06, seed=7.0, cap=True)),
        "Sleeve_Lower_Left": ("LeftLowerArm", band(-0.34, 0.33, SACK, rag=0.05, seed=2.0, rows=5,
                                                   patches=[(8, 2, 3, 2, MUD)])),
        "CoatSleeve_Upper_Left": ("LeftUpperArm", band(-0.53, 0.64, SLATE, gap=0.05, th=0.035, rows=8, cap=True,
                                                       patches=[(9, 1, 3, 2, SOOT)])),
        "CoatSleeve_Upper_Right": ("RightUpperArm", band(-0.53, 0.64, SLATE, gap=0.05, th=0.035, rows=8, cap=True,
                                                         patches=[(0, 3, 3, 2, MUD)])),
        "CoatSleeve_Lower_Left": ("LeftLowerArm", band(-0.36, 0.34, SLATE, gap=0.05, th=0.035, rows=6,
                                                       flare=0.07, hems=[(0, SOOT), (1, SOOT)])),
        "CoatSleeve_Lower_Right": ("RightLowerArm", band(-0.28, 0.34, SLATE, gap=0.05, th=0.035, rows=6,
                                                         rag=0.07, seed=3.0, flare=0.05)),
        "ArmBand_Left": ("LeftUpperArm", band(-0.33, -0.17, WINE, rows=2, hems=[(1, SOOT)])),
        "Wraps_Arm_Left": ("LeftLowerArm", wraps(-0.45, 0.02, 4, DARK, BONE)),
        "Wraps_Arm_Right": ("RightLowerArm", wraps(-0.45, 0.10, 4, DARK, LEATHER)),
        # legs
        "Trousers_Upper_Left": ("LeftUpperLeg", band(-0.69, 0.60, MUD, segs=20, cap=True, ts=THIGH_TS, knee=True,
                                                     patches=[(13, 2, 4, 2, OLIVE)])),
        "Trousers_Upper_Right": ("RightUpperLeg", band(-0.69, 0.60, MUD, segs=20, cap=True, ts=THIGH_TS, knee=True,
                                                       patches=[(16, 5, 3, 2, SACK), (6, 3, 3, 2, SOOT)])),
        "Trousers_Shin_Left": ("LeftLowerLeg", band(-0.34, 0.67, MUD, ts=SHIN_TS, cap=True, rag=0.08, seed=2.0,
                                                    patches=[(12, 4, 3, 2, SLATE)])),
        "Trousers_Shin_Right": ("RightLowerLeg", band(-0.36, 0.67, MUD, ts=SHIN_TS, cap=True, rag=0.08, seed=5.0)),
        "Wraps_Leg_Left": ("LeftLowerLeg", wraps(-0.50, 0.12, 5, SOOT, SACK, gap=0.05)),
        "Wraps_Leg_Right": ("RightLowerLeg", wraps(-0.50, 0.0, 4, DARK, BONE, gap=0.05)),
        "Boot_Shaft_Left": ("LeftLowerLeg", boot_shaft(LEATHER, DARK, -0.20)),
        "Boot_Shaft_Right": ("RightLowerLeg", boot_shaft(DARK, MUD, -0.26)),
        "Boot_Foot_Left": ("LeftFoot", boot_foot(LEATHER, DARK)),
        "Boot_Foot_Right": ("RightFoot", boot_foot(DARK, ROPE)),
    }
    t.update({name: (fn, host, False) for name, (host, fn) in limb.items()})
    return t


def make_pieces(items):
    envs = envelopes(items)
    out = {}
    for name, (fn, host, belly) in pieces_table().items():
        for fat in (False, True) if belly else (False,):
            # trousers are worn under the belly, so their variant is sampled without it
            g = fn(envs[host, fat and name != "Trousers_Hips"], fat)
            size, centre = hb.recentre(g)
            out[PREFIX + name + ("_Belly" if fat else "")] = {
                "geo": g, "size": size, "centre": centre, "host": host}
    return out


# --------------------------------------------------------------------------- sample bandits
def b(*names):
    return [PREFIX + n for n in names]


LEGS = ("Trousers_Upper_Left", "Trousers_Upper_Right")
SHINS = ("Trousers_Shin_Left", "Trousers_Shin_Right")
FEET = ("Boot_Foot_Left", "Boot_Foot_Right")
BOOTS = ("Boot_Shaft_Left", "Boot_Shaft_Right", *FEET)
BOOT_LEFT = ("Trousers_Shin_Left", "Boot_Shaft_Left", "Boot_Foot_Left")  # all a peg-legged man can wear below
SLEEVES = ("Sleeve_Upper_Left", "Sleeve_Upper_Right")
TUNIC_SLEEVES = ("TunicSleeve_Left", "TunicSleeve_Right")
COAT_SLEEVES = ("CoatSleeve_Upper_Left", "CoatSleeve_Upper_Right", "CoatSleeve_Lower_Left",
                "CoatSleeve_Lower_Right")
ARM_WRAPS = ("Wraps_Arm_Left", "Wraps_Arm_Right")
LEG_WRAPS = ("Wraps_Leg_Left", "Wraps_Leg_Right")
PEG = ("Human_RightLowerLeg_Peg", "Human_RightFoot_Peg")
STUMP, HOOK = "Human_LeftHand_Stump", "Human_Hook_Left"


def recipe(body, head, tone, pieces, dye, swaps=(), hook=False):
    extra = (["Human_Belly_Shell"] if body == "fat" else []) + ([HOOK] if hook else [])
    return {"body": body, "head": head, "tone": tone, "swaps": [*swaps, *([STUMP] if hook else [])],
            "extra": extra, "pieces": b(*pieces), "palette": dye[0], "remap": dye[1]}


def belly(*names):
    return tuple(n + "_Belly" for n in names)


SAMPLES = {
    "fat-odo": recipe("fat", "stubble", "fair", (
        *belly("Shirt_Torn", "Vest_Patched", "Trousers_Hips", "Belt_Leather", "Pouch_Left"), "Headscarf",
        *SLEEVES, "Wraps_Arm_Right", *SHINS, *LEGS, *BOOTS),
        dye=("moss", {JERKIN: MOSS, SACK: LINEN, OLIVE: OCHRE, MUD: SLATEDARK})),
    "big-bram": recipe("fat", "beard", "tan", (
        *belly("Tunic_Top", "Tunic_Skirt", "Trousers_Hips", "Belt_Rope", "Pouch_Right"), "Hair_Ponytail",
        *TUNIC_SLEEVES, "Wraps_Arm_Left", *SHINS, *LEGS, *BOOTS),
        dye=("slate", {RUST: SLATE, SACK: LINEN, OLIVE: MOSS})),
    "greasy-hamm": recipe("fat", "missing-tooth", "dark", (
        *belly("Shirt_Torn", "Coat_Upper", "Coat_Flaps", "Trousers_Hips", "Belt_Leather"), "Hair_Messy",
        "Eyepatch_Left", *COAT_SLEEVES, *LEGS, *BOOT_LEFT), swaps=PEG,
        dye=("faded plum", {SLATE: PLUM, SACK: LINEN, WINE: OCHRE, MUD: SLATEDARK})),
    "thin-wat": recipe("thin", "plain", "medium", (
        "Shirt_Torn", "Coat_Upper", "Coat_Flaps", "Trousers_Hips", "Belt_Leather", "Hood_Ragged", "Face_Mask",
        *COAT_SLEEVES, *SHINS, *LEGS, *BOOTS),
        dye=("mud", {SLATE: MUD, MUD: SLATEDARK, OLIVE: MOSSDARK, SACK: OCHRE})),
    "nib": recipe("thin", "missing-ear", "tan", (
        "Shirt_Torn", "Trousers_Hips", "Belt_Leather", "Pouch_Left", "ArmBand_Left", *ARM_WRAPS, *LEGS, *SHINS,
        *LEG_WRAPS),
        dye=("undyed linen", {SACK: LINEN, MUD: MOSSDARK, OLIVE: RUST})),
    "bull-garr": recipe("strong", "broken-nose", "tan", (
        "Tunic_Top", "Tunic_Skirt", "Trousers_Hips", "Belt_Rope", "Pouch_Right", "Mohawk", "ArmBand_Left",
        *TUNIC_SLEEVES, *ARM_WRAPS, *SHINS, *LEG_WRAPS, *FEET, *LEGS),
        dye=("moss", {RUST: MOSS, OLIVE: OCHRE, SACK: LINEN, MUD: SLATEDARK})),
    "stumpy-jek": recipe("short", "scar", "brown", (
        "Shirt_Torn", "Vest_Patched", "Trousers_Hips", "Belt_Rope", "Pouch_Left", "Eyepatch_Left",
        *SLEEVES, "Sleeve_Lower_Left", *LEGS, *BOOT_LEFT), swaps=PEG, hook=True,
        dye=("rust", {JERKIN: RUST, RUST: OCHRE, MUD: MOSSDARK})),
    "old-tam": recipe("short", "beard", "fair", (
        "Tunic_Top", "Tunic_Skirt", "Trousers_Hips", "Belt_Rope", "Hair_Messy", *SLEEVES, "Sleeve_Lower_Left",
        *LEGS, *SHINS, *BOOTS),
        dye=("undyed linen", {RUST: LINEN, SACK: OCHRE})),
    "long-silas": recipe("tall", "missing-ear", "fair", (
        "Shirt_Torn", "Vest_Patched", "Trousers_Hips", "Belt_Rope", "Mohawk", *SLEEVES, *ARM_WRAPS, *LEGS,
        *SHINS, *LEG_WRAPS, *FEET),
        dye=("slate", {JERKIN: SLATE, SACK: BONE, RUST: PLUM, MUD: SLATEDARK})),
    "hook-harl": recipe("tall", "stubble", "medium", (
        "Tunic_Top", "Tunic_Skirt", "Trousers_Hips", "Belt_Rope", "Face_Mask", "Hair_Messy", *TUNIC_SLEEVES,
        "Wraps_Arm_Right", *LEGS, *SHINS, *BOOTS), hook=True,
        dye=("faded plum", {RUST: PLUM, SACK: LINEN, MUD: MOSSDARK})),
    "rusk": recipe("lean", "beard", "dark", (
        "Tunic_Top", "Tunic_Skirt", "Trousers_Hips", "Belt_Leather", "Pouch_Left", "Hood_Ragged", *SLEEVES,
        "Sleeve_Lower_Left", "Wraps_Arm_Right", *LEGS, *SHINS, *BOOTS),
        dye=("ochre", {RUST: OCHRE, SACK: LINEN, OLIVE: RUST})),
    "gallows-finn": recipe("lean", "missing-tooth", "fair", (
        "Shirt_Torn", "Vest_Patched", "Trousers_Hips", "Belt_Leather", "Pouch_Right", "Hair_Ponytail", *SLEEVES,
        *ARM_WRAPS, *LEGS, *SHINS, *BOOTS),
        dye=("faded plum", {JERKIN: PLUM, SACK: SLATE, MUD: SLATEDARK, OLIVE: MOSS})),
    "crow-pell": recipe("reference", "broken-nose", "medium", (
        "Shirt_Torn", "Coat_Upper", "Coat_Flaps", "Trousers_Hips", "Belt_Rope", "Hat_Floppy", *COAT_SLEEVES,
        *LEGS, *SHINS, *BOOTS),
        dye=("ochre", {SLATE: OCHRE, SACK: LINEN, MUD: MOSSDARK})),
    "peg-orrin": recipe("reference", "stubble", "brown", (
        "Shirt_Torn", "Vest_Patched", "Trousers_Hips", "Belt_Leather", "Mohawk", "Eyepatch_Left", *SLEEVES,
        *ARM_WRAPS, *LEGS, "Trousers_Shin_Left", "Wraps_Leg_Left", "Boot_Foot_Left"), swaps=PEG,
        dye=("ochre", {JERKIN: OCHRE, SACK: MOSS, OLIVE: LINEN})),
}


def dyed(name, pieces, piece):
    """Materials of a worn piece after the recipe's remap (slot order, one substitution each, no chaining)."""
    remap = SAMPLES[name]["remap"]
    return [remap.get(m, m) for m in dict.fromkeys(pieces[piece]["geo"].mats)]


def dye_character(col, remap):
    """Object-linked material slots, as hb.add_character does for skin: the shared meshes stay untouched."""
    for o in col.objects:
        for slot in o.material_slots:
            if slot.material and slot.material.name in remap:
                target = remap[slot.material.name]
                slot.link = "OBJECT"
                slot.material = cc.material(target)


def sample_parts(name):
    s = SAMPLES[name]
    swaps = [hb.head_name(s["head"]), *s["swaps"]]
    return s["body"], swaps, s["extra"] + s["pieces"], s["tone"]


def assembled_names(name):
    s = SAMPLES[name]
    _body, swaps, addons, _tone = sample_parts(name)
    hosts = {n.split("_")[1] for n in s["swaps"]}
    base = ["Human_" + p for p in orc.PARTS if p != "Head" and p not in hosts]
    return base + swaps + addons


# --------------------------------------------------------------------------- skin coverage QA
# Rays from outside at the windows a recipe's pieces claim to cover; a ray whose first hit is bare body counts.
BARE = {hb.SKIN, hb.LINEN, hb.NAIL}
ALLOWANCES = {  # intentional skin; anything else inside a window is a gap
    "shirt-holes": "Shirt_Torn holes (rows 1-3 of the shirt) lie below the shoulder and above the waist window",
    "sleeveless": "no sleeve piece on an upper arm (Nib): skin of that arm is not counted",
    "ragged-hem": "a shin without boot shaft or leg wraps may show skin below its torn trouser hem",
    "peg-leg": "greasy-hamm, stumpy-jek, peg-orrin: the right lower leg is a peg, not covered",
}
NO_WINDOW = {}  # (sample, "torso" | "leg") -> why that body area is meant to be bare; none today
SHIN_HEM = {"Left": -0.26, "Right": 0.01}  # highest point of the torn hem (y0 + rag)
TORSO_WEAR = ("Shirt_Torn", "Vest_Patched", "Coat_Upper", "Tunic_Top")
SLEEVE_WEAR = ("Sleeve_Upper_", "TunicSleeve_", "CoatSleeve_Upper_")
KNEE_LIMIT = 0  # bent-pose bare rays allowed per sample in the knee-front windows


def sample_desc(sample):
    """What the coverage check needs to know about a sample (body = body-type table name)."""
    body, swaps, addons, _tone = sample_parts(sample)
    return {"body": body, "swaps": swaps, "addons": addons, "peg": PEG[0] in SAMPLES[sample]["swaps"],
            "worn": {n.removeprefix(PREFIX).removesuffix("_Belly") for n in SAMPLES[sample]["pieces"]}}


def coverage_sample(items, sample, pose, log=None, windows=None, desc=None):
    """Bare-ray counts {waist, shin, knee, shoulder} of one sample (or of desc) in one pose."""
    desc = desc or sample_desc(sample)
    body, worn = desc["body"], desc["worn"]
    placed, cf = hb.assemble(items, body, swaps=desc["swaps"], addons=desc["addons"], pose=pose)
    scale = hb.BODY_TYPES[body]
    host_item = {items[n]["host"]: items[n] for n, *_ in placed[:len(orc.PARTS)]}
    solids = []
    for name, m, verts, _s in placed:
        geo = items[name]["geo"]
        world = [m @ v for v in verts]
        bare = [not name.startswith(PREFIX) and mat in BARE for mat in geo.mats]
        solids.append((items[name]["host"], BVHTree.FromPolygons(world, geo.faces), bare))

    def local(part, p):
        s = scale[part]
        rel = p - host_item[part]["centre"]
        return cf[part] @ Vector((rel.x * s[0], rel.y * s[1], rel.z * s[2]))

    def bare_hit(hosts, origin, d, again=True):
        """(hit point, host) of the first surface if it is bare body, else None."""
        best = None
        for host, tree, bare in solids:
            if host in hosts:
                loc, _n, face, dist = tree.ray_cast(origin, d, 8.0)
                if loc is not None and (best is None or dist < best[0]):
                    best = (dist, loc, host, bare[face])
        if not (best and best[3]):
            return None
        # Fitted families: a ray exactly on a mesh edge can slip through a closed shell; confirm 0.0035 studs aside
        # (also ignores the 0.0015 stud pinhole at the closed top of a cap sleeve).
        if again and desc.get("extra") and not bare_hit(hosts, origin + Vector((0.0025, 0.0, 0.0025)), d, False):
            return None
        return best[1], best[2]

    def note(key, hit):
        if log is not None:
            part = hit[1]
            q = cf[part].inverted() @ hit[0]
            log.append((key, part, Vector(tuple(q[i] / scale[part][i] for i in range(3))) + host_item[part]["centre"]))
        return 1

    def band_rays(key, part, y0, y1, hosts, cx=0.0, cz=0.0, step=0.02, turns=72):
        n = 0
        for k in range(int((y1 - y0) / step) + 1):
            y = y0 + k * step
            axis = local(part, Vector((cx, y, cz)))
            for i in range(turns):
                a = TAU * (i + 0.5) / turns
                d = cf[part].to_3x3() @ Vector((math.cos(a), 0.0, math.sin(a)))
                hit = bare_hit(hosts, axis + d * 4.0, -d)
                if hit:
                    n += note(key, hit)
        return n

    windows = set() if windows is None else windows  # body areas this recipe's pieces get checked on
    out = {"waist": 0, "shin": 0, "knee": 0, "shoulder": 0}
    if "Trousers_Hips" in worn:
        out["waist"] = band_rays("waist", "LowerTorso", 0.0, 0.30,
                                 {"UpperTorso", "LowerTorso", "LeftUpperLeg", "RightUpperLeg"})
    for side, sx in (("Left", -1.0), ("Right", 1.0)):
        upper, lower, arm = side + "UpperLeg", side + "LowerLeg", side + "UpperArm"
        peg = side == "Right" and desc["peg"]
        if "Trousers_Shin_" + side in worn and not peg:
            windows.add("leg")
            low = -0.45 if {"Boot_Shaft_" + side, "Wraps_Leg_" + side} & worn else SHIN_HEM[side]
            c = host_item[lower]["centre"]
            out["shin"] += band_rays("shin", lower, low, 0.40, {lower}, c.x, c.z)
        if "Trousers_Upper_" + side in worn:
            windows.add("leg")
            joint = local(lower, hb.att(lower, side + "KneeRigAttachment"))
            rot = [cf[upper].to_3x3(), cf[lower].to_3x3()]
            f = sum((r @ Vector((0, 0, -1)) for r in rot), Vector()).normalized()
            up = sum((r @ Vector((0, 1, 0)) for r in rot), Vector()).normalized()
            right = up.cross(f).normalized()
            for az in range(-60, 61, 5):
                for el in range(-40, 41, 5):
                    a, e = math.radians(az), math.radians(el)
                    d = (f * math.cos(a) + right * math.sin(a)) * math.cos(e) + up * math.sin(e)
                    hit = bare_hit({upper, lower}, joint + d * 3.0, -d)
                    if hit and (hit[0] - joint).length < 0.6 and not (peg and hit[1] == lower):
                        out["knee"] += note("knee-" + side, hit)
        if any(w in worn for w in TORSO_WEAR):
            windows.add("torso")
            sleeved = any(w + side in worn for w in SLEEVE_WEAR)
            joint = local(arm, hb.att(arm, side + "ShoulderRigAttachment"))
            for az in range(-90, 91, 6):
                for el in range(0, 91, 6):
                    a, e = math.radians(az), math.radians(el)
                    d = cf["UpperTorso"].to_3x3() @ Vector(
                        (sx * math.cos(e) * math.cos(a), math.sin(e), math.cos(e) * math.sin(a)))
                    hit = bare_hit({"UpperTorso", arm}, joint + d * 3.0, -d)
                    if hit and (hit[0] - joint).length < 0.55 and (sleeved or hit[1] != arm):
                        out["shoulder"] += note("shoulder-" + side, hit)
    if desc.get("extra"):  # fitted families: chest / belly front and thighs
        out.update(front=0, thigh=0)
        if any(w in worn for w in TORSO_WEAR):
            d = cf["UpperTorso"].to_3x3() @ Vector((0.0, 0.0, -1.0))
            for k in range(33):
                for i in range(25):
                    o = local("UpperTorso", Vector((-0.36 + 0.03 * i, -0.62 + 0.03 * k, 0.0)))
                    hit = bare_hit({"UpperTorso", "LowerTorso"}, o + d * 4.0, -d)
                    if hit:
                        out["front"] += note("front", hit)
        for side in ("Left", "Right"):
            upper = side + "UpperLeg"
            if "Trousers_Upper_" + side in worn:
                c = host_item[upper]["centre"]
                out["thigh"] += band_rays("thigh", upper, -0.30, 0.30, {upper, "LowerTorso", "UpperTorso"}, c.x, c.z)
    return out


def coverage(items):
    out = {}
    for name in SAMPLES:
        windows = set()
        out[name] = {"standing": coverage_sample(items, name, None, windows=windows),
                     "bent": coverage_sample(items, name, orc.BENT_POSE, windows=windows)}
        out[name]["windows"] = sorted(windows)
    return out


def coverage_errors(cov):
    errors = []
    for name, c in cov.items():
        errors += [f"{name}: no {area} window in the coverage check" for area in ("torso", "leg")
                   if area not in c["windows"] and (name, area) not in NO_WINDOW]
        errors += [f"{name}: {c['standing'][k]} bare rays standing at {k}"
                   for k in ("waist", "shin", "shoulder") if c["standing"][k]]
        if c["bent"]["knee"] > KNEE_LIMIT:
            errors.append(f"{name}: {c['bent']['knee']} bare rays bent at knee")
    return errors


# --------------------------------------------------------------------------- build, QA, specs, renders
def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.filepath = "//"
    items = hb.make_geos()
    pieces = make_pieces(items)
    items.update(pieces)
    hb.weather_heads(items)  # after the fits
    used = {n for s in SAMPLES for n in assembled_names(s)} | set(pieces)
    library = bpy.data.collections.new("Eldoria | Menschen Banditen")
    scene.collection.children.link(library)
    objs = {}
    for i, name in enumerate(n for n in items if n in used):
        col = bpy.data.collections.new(f"PIECE | {name}")
        library.children.link(col)
        obj = bpy.data.objects.new(name, hb.make_mesh(name, items[name]))
        col.objects.link(obj)
        item = items[name]
        obj["eldoria_r15_part"] = item["host"]
        obj["eldoria_size_studs"] = [round(v, 4) for v in item["size"]]
        obj["eldoria_centre_studs"] = [round(v, 4) for v in item["centre"]]
        objs[name] = obj
    return items, pieces, objs


def palette_errors(pieces):
    """Dye rules: keys are worn Bandit_ materials, targets exist, patches stay visible, no two torsos alike."""
    errors, torsos = [], {}
    for name, s in SAMPLES.items():
        worn = {m for piece in s["pieces"] for m in pieces[piece]["geo"].mats}
        for key, target in s["remap"].items():
            if not key.startswith(PREFIX) or key not in worn:
                errors.append(f"{name}: remap key {key} is not a {PREFIX} material on a worn piece")
            if target not in cc.PALETTE:
                errors.append(f"{name}: remap target {target} is not in the palette")
        torso = []
        for piece in s["pieces"]:
            mats = dyed(name, pieces, piece)
            if len(set(mats)) != len(mats):
                errors.append(f"{name}: remap merges two materials of {piece}")
            base = piece.removeprefix(PREFIX).removesuffix("_Belly")
            if base in TORSO_WEAR:
                torso.append((base, tuple(mats)))
        key = tuple(sorted(torso))
        if key in torsos:
            errors.append(f"{name}: same torso colours as {torsos[key]}")
        torsos[key] = name
    return errors


def recipe_errors(pieces):
    """Recipe rules: every piece worn, belly pieces only on fat bodies, no cloth on swapped parts, no twins."""
    errors, seen, worn = [], {}, set()
    for name, s in SAMPLES.items():
        fat = s["body"] == "fat"
        if fat != ("Human_Belly_Shell" in s["extra"]):
            errors.append(f"{name}: belly shell and fat body type must go together")
        swapped = {n.split("_")[1] for n in s["swaps"]}
        for piece in s["pieces"]:
            worn.add(piece)
            if piece.endswith("_Belly") and not fat:
                errors.append(f"{name}: {piece} on a body without belly")
            if fat and piece + "_Belly" in pieces:
                errors.append(f"{name}: {piece} needs its _Belly variant")
            if pieces[piece]["host"] in swapped:
                errors.append(f"{name}: {piece} on a swapped part")
        resolved = frozenset((piece, tuple(dyed(name, pieces, piece))) for piece in s["pieces"])
        key = (s["body"], s["head"], frozenset(s["swaps"]), frozenset(s["extra"]), resolved)
        if key in seen:
            errors.append(f"{name}: same recipe as {seen[key]}")
        seen[key] = name
    return errors + [f"unused piece {n}" for n in pieces if n not in worn]


def qa(items, pieces, objs):
    report = {"pieces": {}, "samples": {}, "coverage": coverage(items), "errors": []}
    bpy.context.view_layer.update()
    for name in pieces:
        r = cc.qa_mesh(objs[name], max_tris=MAX_PIECE_TRIS)
        report["errors"] += [f"{name}: {e}" for e in r["errors"]]
        report["pieces"][name] = r
    for sample in SAMPLES:
        total = sum(cc.triangle_count(objs[n]) for n in assembled_names(sample))
        report["samples"][sample] = total
        if total > MAX_BANDIT_TRIS:
            report["errors"].append(f"{sample}: {total} tris > {MAX_BANDIT_TRIS}")
    report["errors"] += recipe_errors(pieces) + palette_errors(pieces)
    report["errors"] += coverage_errors(report["coverage"])
    report["errors"] += [f"absolute path {p}" for p in cc.qa_paths()]
    return report


def specs(pieces, report, specs_dir):
    def rnd(v):
        return [round(x + 0.0, 4) for x in v]

    cc.write_json(Path(specs_dir) / f"{KIT_ID}.json", {
        "id": KIT_ID, "category": "character-clothing", "race": "Human", "baseBody": hb.KIT_ID,
        "description": "Bandit clothing (no armour) as closed shells, one R15 host part each. DRAFT generator "
                       "output, unverified in Studio.",
        "source": SOURCE_REL, "generator": "tools/gen/characters/human_bandit.py",
        "provenance": "procedural (generated by the script above; no external mesh or texture)",
        "frame": "host reference part frame, studs, Roblox axes (front -Z, left -X)",
        "placement": "addon convention of the body kit: offset from host mesh = (piece centre - host mesh centre) "
                     "* bodyType scaleXYZ; piece Size = sizeStuds * scaleXYZ",
        "bellyVariants": "names ending _Belly are for the fat body type with Human_Belly_Shell",
        "budgets": {"maxTrianglesPerPiece": MAX_PIECE_TRIS, "maxTrianglesBandit": MAX_BANDIT_TRIS,
                    "note": "project targets, not verified Roblox limits"},
        "pieces": [{"name": n, "r15Part": p["host"], "sizeStuds": rnd(p["size"]),
                    "centreInReferencePartStuds": rnd(p["centre"]),
                    "triangles": report["pieces"][n]["triangles"],
                    "materials": report["pieces"][n]["material_names"]} for n, p in pieces.items()],
        "samples": {n: {"bodyType": s["body"], "head": hb.head_name(s["head"]), "skinTone": s["tone"],
                        "swaps": s["swaps"], "addons": s["extra"] + s["pieces"],
                        "palette": {"name": s["palette"], "remap": s["remap"],
                                    "srgb": {k: list(cc.PALETTE[v][0]) for k, v in s["remap"].items()}},
                        "triangles": report["samples"][n]} for n, s in SAMPLES.items()},
        "skinCoverage": {"allowances": ALLOWANCES,
                         "bareRays": {n: {k: c[k] for k in ("standing", "bent")}
                                      for n, c in report["coverage"].items()}},
        "unverified": ["welding / attachment of every piece", "Studio import", "body-type scaling in Studio",
                       "clipping in real animations", "layered-clothing or accessory behaviour",
                       "Roblox limits and moderation", "per-recipe palette in Studio (the blend holds library "
                       "pieces only)"],
    })


def render(items, pieces, objs, out_dir, threads):
    out = Path(out_dir)
    files = []

    def shot(cols, prefix, views, res, margin=1.04):
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        boxes = [orc.world_bounds(c) for c in cols]
        lo = Vector(tuple(min(box[0][i] for box in boxes) for i in range(3)))
        hi = Vector(tuple(max(box[1][i] for box in boxes) for i in range(3)))
        files.extend(cc.render_views(out, prefix, lo, hi, views=views, resolution=res, threads=threads,
                                     samples=24, margin=margin))

    # Pieces sheet: every non-belly piece, then the belly variants in the last rows.
    sheet = bpy.data.collections.new("PREVIEW | sheet")
    bpy.context.scene.collection.children.link(sheet)
    order = sorted(pieces, key=lambda n: n.endswith("_Belly"))
    per_row = 10
    for i, name in enumerate(order):
        o = bpy.data.objects.new(f"sheet | {name}", objs[name].data)
        sheet.objects.link(o)
        o.matrix_world = (Matrix.Translation(((i % per_row) * 0.75, 0, -(i // per_row) * 0.62))
                          @ Matrix.Rotation(math.radians(25), 4, "Z"))
    shot([sheet], "pieces-", ("front",), (2000, 1500))

    pitch_x, pitch_z = 1.3, 2.15
    label_mat = bpy.data.materials.new("PREVIEW | label")
    label_mat.use_nodes = True
    nodes = label_mat.node_tree.nodes
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs[0].default_value = (0.85, 0.85, 0.82, 1)
    label_mat.node_tree.links.new(emission.outputs[0], nodes["Material Output"].inputs[0])

    def label(text, x, z):
        col = bpy.data.collections.new(f"PREVIEW | label {text}")
        bpy.context.scene.collection.children.link(col)
        font = bpy.data.curves.new(f"label {text}", "FONT")
        font.body, font.size, font.align_x = text, 0.13, "CENTER"
        font.materials.append(label_mat)
        o = bpy.data.objects.new(f"label {text}", font)
        col.objects.link(o)
        o.location = (x, -0.3, z - 0.18)
        o.rotation_euler = (math.radians(90), 0, 0)
        return col

    def grid(prefix, cells, ncols, pose=None):
        """cells: (sample, turn in degrees, label); returns the collections and the bounds of the sheet."""
        cols, lo, hi = [], Vector((1e9, 1e9, 1e9)), Vector((-1e9, -1e9, -1e9))
        nrows = math.ceil(len(cells) / ncols)
        for i, (sample, angle, text) in enumerate(cells):
            row, column = divmod(i, ncols)
            in_row = min(ncols, len(cells) - row * ncols)
            x, z = (column - (in_row - 1) / 2) * pitch_x, (nrows - 1 - row) * pitch_z
            body, swaps, addons, tone = sample_parts(sample)
            parts = hb.assemble(items, body, swaps=swaps, addons=addons, pose=pose)[0]
            col = hb.add_character(objs, parts, f"{prefix}{i} {sample}", x=x, tone=tone)
            dye_character(col, SAMPLES[sample]["remap"])
            pivot = Matrix.Translation((x, 0, 0))
            turn = pivot @ Matrix.Rotation(math.radians(angle), 4, "Z") @ pivot.inverted()
            for o in col.objects:  # turn on the spot, not the camera, so figures never hide each other
                o.matrix_world = Matrix.Translation((0, 0, z)) @ turn @ o.matrix_world
            cols += [col, label(text, x, z)]
        orc.set_visible({c.name for c in cols})
        bpy.context.view_layer.update()
        for col in cols[::2]:
            a, b_ = orc.world_bounds(col)
            for k in range(3):
                lo[k], hi[k] = min(lo[k], a[k]), max(hi[k], b_[k])
        lo.z -= 0.25  # room for the lowest labels
        lo.x, hi.x = lo.x - 0.4, hi.x + 0.4  # and for labels wider than a side view
        return cols, lo, hi

    def sheet_shot(prefix, cells, ncols, width, pose=None):
        cols, lo, hi = grid(prefix, cells, ncols, pose)
        height = round(width * (hi.z - lo.z) / (hi.x - lo.x))
        orc.set_visible({c.name for c in cols})
        files.extend(cc.render_views(out, prefix, lo, hi, views=("front",), resolution=(width, height),
                                     threads=threads, samples=24, margin=1.05))

    def title(sample):
        return f"{sample.replace('-', ' ').title()} ({SAMPLES[sample]['body']})"

    per_row = math.ceil(len(SAMPLES) / math.ceil(len(SAMPLES) / 6))
    for prefix, angle in (("samples-", 0), ("samples-side-", 90), ("samples-rear-", 180),
                          ("samples-three-quarter-", 38)):
        sheet_shot(prefix, [(s, angle, title(s)) for s in SAMPLES], per_row, 2000)
    sheet_shot("samples-bent-", [(s, 38, title(s)) for s in SAMPLES], per_row, 2000, pose=orc.BENT_POSE)
    fats = [s for s in SAMPLES if SAMPLES[s]["body"] == "fat"]
    sheet_shot("fat-", [(s, angle, title(s)) for angle in (0, 38, 90) for s in fats], len(fats), 1400)
    return files


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser(prog="human_bandit.py")
    p.add_argument("--out", default=str(REPO / SOURCE_REL))
    p.add_argument("--specs", default=str(REPO / "assets" / "specs"))
    p.add_argument("--render", default=None)
    p.add_argument("--threads", type=int, default=8)
    args = p.parse_args(argv)
    out = Path(args.out).resolve()
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite (edit a copy or remove your own scratch file)")
    items, pieces, objs = build()
    report = qa(items, pieces, objs)
    for name, r in report["pieces"].items():
        print(f"QA {name:36s} tris={r['triangles']:5d}")
    print("PIECES", len(pieces), "SAMPLES", report["samples"])
    for name, c in report["coverage"].items():
        print(f"COVER {name:14s} standing={c['standing']} bent={c['bent']}")
    if report["errors"]:
        print("ERRORS", "; ".join(report["errors"]))
        if not args.render or out == (REPO / SOURCE_REL).resolve():
            raise SystemExit("QA failed")
    else:
        out.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(out), relative_remap=True, compress=True)
        print(f"SAVED {out}")
        specs(pieces, report, args.specs)
    if args.render:
        for f in render(items, pieces, objs, str(Path(args.render).resolve()), args.threads):
            print("RENDER", f)


if __name__ == "__main__":
    main()
