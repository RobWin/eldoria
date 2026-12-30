"""Crown house kit (env-crownhouse-*): half-timbered wall modules, floor, corner post, blue shingle roof bay and gable end on an 8 stud grid, 16 deep.
Same flat-colour toy style as the Crown townhouse. Numbers, collision and composition rules: crown_house_layout.py (single source); plans: docs/CROWN-HOUSE-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_house.py -- [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>              (export GLB with COLOR_0, validate, four renders)
  py -I tools/gen/crown_house_layout.py --write   (tools/studio/crown_house_data.luau)

Geometry only from code. Studs, z up, front (outside) = -Y. Walls look the same from inside (every timber goes through the wall). Leaf1 of the door is a module
whose pivot is the hinge foot; it extends along +X.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy  # noqa: F401
from mathutils import Matrix

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
import crown_kit_geo as KG  # noqa: E402
from elf_kit_geo import CELL, occluder_of  # noqa: E402

import crown_house_layout as LY  # noqa: E402
from crown_kit_geo import CP, WHITE, S, Tr, V, X, Y, Z, cbeam, cbox, cbox_y, cpost, tile_slab  # noqa: E402

GEN = "tools/gen/crown_house.py"
# Pane tones (vertex colour, no glow): glass light/shade tint the transparent window panes; the dark pair is for the dormer, whose opaque panes have only the roof behind them.
KIT_PAL = {"glass light": "#CBD8DF", "glass shade": "#BCCBD4", "glass dark": "#52636F", "glass deep": "#465661"}
for _n, _h in KIT_PAL.items():
    CELL.setdefault(_n, len(CELL))
    KG.LIN[_n] = tuple(KG.s2l(c) for c in KG._rgb(_h))
H, ST, T2 = LY.HALF, LY.STOREY, LY.T2
STONES = ("stone light",) * 5 + ("stone",) * 4 + ("stone dark",)
BODY, TIM = 0.42, 0.58                                                # half thickness of the plaster body and of the timbers
PLINTH, PLATE = 2.2, 13.0                                             # top of the stone foot, underside of the top plate
RO = Matrix.Rotation(math.pi / 2, 4, "X")


def gray(rng, a=0.88, b=1.08):
    t = rng.uniform(a, b)
    return (t, t, t)


def wood(rng, a=0.88, b=1.08):
    t = rng.uniform(a, b)
    return (t, t * 0.97, t * 0.93)


def courses(p, x0, x1, z0, z1, rows, rng, d=0.55, target=2.4, c=0.18):
    """Staggered courses of chunky blocks through the whole wall."""
    h = (z1 - z0) / rows
    for r in range(rows):
        n = max(1, round((x1 - x0) / target)) + (r % 2 if x1 - x0 > 5 else 0)
        e = [x0 + (x1 - x0) * i / n + (rng.uniform(-0.25, 0.25) if 0 < i < n else 0.0) for i in range(n + 1)]
        for a, b in zip(e, e[1:]):
            cbox(p, a + 0.03, b - 0.03, -d, d, z0 + r * h + 0.03, z0 + (r + 1) * h - 0.03, rng.choice(STONES), c, gray(rng))


def stud(p, x0, x1, z0, z1, rng, cell="oak dark", d=TIM):
    cpost(p, (x0 + x1) / 2, 0.0, z0, z1, x1 - x0, 2 * d, cell, 0.12, wood(rng))


def rail(p, x0, x1, z0, z1, rng, cell="oak dark", d=TIM):
    cbox(p, x0, x1, -d, d, z0, z1, cell, 0.12, wood(rng))


def brace(p, a, b, rng, w=0.75, d=TIM - 0.05, cell="oak"):
    cbeam(p, V((a[0], 0, a[1])), V((b[0], 0, b[1])), w, 2 * d, cell, 0.12, Y, wood(rng))


def frame(stone, tim, x0, x1, rng, plinth=True):
    """Common parts of every half-timbered field: stone foot, sill, top plate, a half post at both ends."""
    if plinth:
        courses(stone, x0, x1, 0.0, PLINTH - 0.5, 1, rng, 0.62, 2.2)
        rail(tim, x0, x1, PLINTH - 0.5, PLINTH, rng, d=TIM + 0.04)
    rail(tim, x0, x1, PLATE, ST, rng, d=TIM + 0.04)
    for a, b in ((x0, x0 + 0.5), (x1 - 0.5, x1)):
        stud(tim, a, b, PLINTH if plinth else 0.0, PLATE, rng)


def plaster(p, x0, x1, z0, z1, rng):
    t = rng.uniform(0.97, 1.02)
    p.box(x0, x1, -BODY, BODY, z0, z1, "plaster", (t, t, t))


def new(seed):
    return CP("plaster", seed=seed), CP("timber", seed=seed + 1), CP("stones", seed=seed + 2), random.Random(seed)


# ================================================================ walls
def make_floor():
    rng = random.Random(3)
    p = CP("floor", seed=3)
    p.box(-H, H, -H, H, 0.0, LY.FLOOR - 0.15, "oak dark")
    for i in range(6):
        a = -H + 8 * i / 6
        cut = rng.uniform(-2, 2)
        for y0, y1 in ((-H, cut - 0.03), (cut + 0.03, H)):
            t = wood(rng, 0.85, 1.12)
            cbox_y(p, a + 0.04, a + 8 / 6 - 0.04, y0, y1, 0.2, LY.FLOOR - 0.04, "floor", 0.06, t)
    return [p], "one box 8 x 8 x 0.6; a house uses one merged floor box"


def make_stone():
    _pl, tim, st, rng = new(5)
    courses(st, -H, H, 0.0, PLATE, 6, rng, 0.5, 2.5, 0.2)
    rail(tim, -H, H, PLATE, ST, rng, d=TIM + 0.04)
    return [st, tim], "one box 8 x 1 x 14"


def make_plaster():
    pl, tim, st, rng = new(7)
    frame(st, tim, -H, H, rng)
    plaster(pl, -H, H, PLINTH, PLATE, rng)
    rail(tim, -H + 0.5, H - 0.5, 7.4, 8.1, rng, "oak")
    return [pl, tim, st], "one box 8 x 1 x 14"


def make_timber():
    pl, tim, st, rng = new(9)
    frame(st, tim, -H, H, rng)
    plaster(pl, -H, H, PLINTH, PLATE, rng)
    n = 7                                                          # boarded lower half, studs above
    for i in range(n):
        a, b = -H + 0.5 + 7.0 * i / n, -H + 0.5 + 7.0 * (i + 1) / n
        cpost(tim, (a + b) / 2, 0.0, PLINTH, 7.4, b - a - 0.08, 1.0, "plank", 0.07, wood(rng, 0.82, 1.1))
    rail(tim, -H + 0.5, H - 0.5, 7.4, 8.2, rng)
    for x in (-1.35, 1.35):
        stud(tim, x - 0.35, x + 0.35, 8.2, PLATE, rng, "oak")
    return [pl, tim, st], "one box 8 x 1 x 14"


def make_brace():
    pl, tim, st, rng = new(11)
    frame(st, tim, -H, H, rng)
    plaster(pl, -H, H, PLINTH, PLATE, rng)
    brace(tim, (-3.4, PLINTH + 0.1), (3.4, PLATE - 0.1), rng)
    brace(tim, (-3.4, PLATE - 0.1), (3.4, PLINTH + 0.1), rng, d=TIM - 0.09)
    return [pl, tim, st], "one box 8 x 1 x 14"


def make_window():
    pl, tim, st, rng = new(13)
    panes = CP("panes", seed=16)
    panes.ao = False
    w = LY.WINDOW
    x, z0, z1, f = w["x"], w["z0"], w["z1"], w["frame"]
    frame(st, tim, -H, H, rng)
    plaster(pl, -H, H, PLINTH, z0, rng)
    plaster(pl, -H, H, z1, PLATE, rng)
    plaster(pl, -H, -x, z0, z1, rng)
    plaster(pl, x, H, z0, z1, rng)
    d = TIM + 0.12
    for a, b in ((-x - f, -x), (x, x + f)):                                                         # dark frame, deeper than the timbers
        stud(tim, a, b, z0 - 0.1, z1 + 0.1, rng, "oak dark", d)
    rail(tim, -x - f - 0.2, x + f + 0.2, z1, z1 + f + 0.1, rng, "oak dark", d + 0.06)
    rail(tim, -x - f - 0.4, x + f + 0.4, z0 - f - 0.1, z0, rng, "oak", d + 0.3)
    for s in (-1, 1):                                                                               # studs from the frame to the top plate
        stud(tim, s * (x + f / 2) - 0.3, s * (x + f / 2) + 0.3, z1 + f, PLATE, rng, "oak")
    nc, nr, bar = w["cols"], w["rows"], w["bar"]
    for i in range(1, nc):
        u = -x + 2 * x * i / nc
        stud(tim, u - bar / 2, u + bar / 2, z0, z1, rng, "oak dark", 0.3)
    for k in range(1, nr):
        v = z0 + (z1 - z0) * k / nr
        rail(tim, -x, x, v - bar / 2, v + bar / 2, rng, "oak dark", 0.26)
    light, deep = w["tones"]
    lap = w["lap"]                                                                                  # the sheet ends inside frame and plaster: no slit at its edge
    for i in range(nc):
        for k in range(nr):
            a0, a1 = -x + 2 * x * i / nc - lap * (i == 0), -x + 2 * x * (i + 1) / nc + lap * (i == nc - 1)
            b0, b1 = z0 + (z1 - z0) * k / nr - lap * (k == 0), z0 + (z1 - z0) * (k + 1) / nr + lap * (k == nr - 1)
            hi, lo = (light, deep) if (i + k) % 2 == 0 else (deep, light)
            for sy in (-1, 1):                                                                      # every pane is split along its diagonal, both sides
                y = sy * 0.12
                panes.poly([V((a0, y, b0)), V((a0, y, b1)), V((a1, y, b1))], hi, Y * sy)
                panes.poly([V((a0, y, b0)), V((a1, y, b1)), V((a1, y, b0))], lo, Y * sy)
    return [pl, tim, st, panes], "one box 8 x 1 x 14 (the glass is solid)"


def make_door():
    pl, tim, st, rng = new(17)
    c, top = LY.DOOR["w"] / 2, LY.FLOOR + LY.DOOR["h"]
    for a, b in ((-2 * H, -c), (c, 2 * H)):
        courses(st, a, b, 0.0, PLINTH - 0.5, 1, rng, 0.62, 2.2)
        rail(tim, a, b, PLINTH - 0.5, PLINTH, rng, d=TIM + 0.04)
        plaster(pl, a, b, PLINTH, ST - 0.2, rng)
        s = -1 if a < 0 else 1
        stud(tim, *sorted((s * 2 * H, s * (2 * H - 0.5))), PLINTH, PLATE, rng)
        cpost(tim, s * (c + 0.45), 0.0, 0.0, ST - 0.05, 0.86, 1.5, "oak dark", 0.14, wood(rng))
        brace(tim, (s * (c + 0.9), PLINTH + 0.2), (s * (2 * H - 0.4), 7.4), rng, 0.6)
        rail(tim, *sorted((s * (c + 0.8), s * (2 * H - 0.4))), 7.4, 8.1, rng, "oak")
        rail(tim, *sorted((s * (c + 0.8), s * 2 * H)), PLATE, ST, rng, d=TIM + 0.04)
    tim.box(-c, c, -0.7, 0.7, top + 0.03, ST, "oak dark", wood(rng))                                    # plain lintel box: a beam's random offset would hang into the opening
    st.box(-c, c, -0.75, 0.0, 0.0, LY.FLOOR - 0.02, "stone light")                                    # threshold
    d = LY.DOOR
    lf = CP("Leaf1", seed=21)
    hy, t = d["hinge_y"], 0.18
    x0, x1, zb, zt = d["hinge_x"] + 0.03, d["hinge_x"] + d["len"], LY.FLOOR + 0.08, top - 0.08
    n = 7
    for i in range(n):
        a, b = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
        lf.box(a + 0.03, b - 0.03, hy - t, hy + t, zb, zt, "plank", wood(rng, 0.8, 1.1))
    for z in (2.4, 9.9):
        lf.box(x0, x1, hy - 0.29, hy + 0.29, z, z + 1.0, "oak", wood(rng))
        lf.box(x0, x0 + 6.2, hy - 0.36, hy - 0.2, z + 0.3, z + 0.75, "iron")
        for k in range(3):
            lf.lathe([(0, 0), (0.2, 0), (0.16, 0.14), (0, 0.18)], 6, "gold dark", WHITE, Tr(x0 + 0.9 + 2.2 * k, hy - 0.36, z + 0.52) @ RO)
    cbeam(lf, V((x0 + 0.6, hy, 3.5)), V((x1 - 0.6, hy, 9.8)), 0.9, 0.5, "oak", 0.07, Y, wood(rng))
    for sy in (-1, 1):                                                                              # ring handle on both faces
        for k in range(10):
            a0, a1 = 2 * math.pi * k / 10, 2 * math.pi * (k + 1) / 10
            cbeam(lf, V((x1 - 1.1 + 0.55 * math.cos(a0), hy + sy * 0.38, 6.2 + 0.55 * math.sin(a0))), V((x1 - 1.1 + 0.55 * math.cos(a1), hy + sy * 0.38, 6.2 + 0.55 * math.sin(a1))), 0.18, 0.18, "iron", 0.04)
    return [pl, tim, st, lf], "two jambs and a lintel; one openable record (closed leaf 9 x 12, opens outwards); the threshold is part of the merged floor box"


def make_open():
    _pl, tim, st, rng = new(23)
    o = LY.OPEN
    for s in (-1, 1):
        a, b = sorted((s * H, s * (H - o["post"])))
        stud(tim, a, b, 0.9, o["beam"], rng, "oak dark", 0.5)
        st.box(a - (0.15 if s > 0 else 0), b + (0.15 if s < 0 else 0), -0.65, 0.65, 0.0, 1.1, "stone", gray(rng))
        brace(tim, (s * (H - o["post"] + 0.1), 9.9), (s * 1.2, o["beam"] + 0.3), rng, 0.7, 0.35)
    rail(tim, -H, H, o["beam"] + 0.05, ST, rng, "oak dark", TIM)
    st.box(-H, H, -0.6, 0.0, 0.0, LY.FLOOR - 0.02, "stone light")
    return [tim, st], "two posts and the beam (12 clear above the floor, 6.4 wide); the small braces are visual only; no box is named wall, so the house is not read as a closed room"


def make_post():
    _pl, tim, st, rng = new(25)
    w = LY.POST
    cpost(tim, 0, 0, 1.6, ST, w - 0.1, w - 0.1, "oak dark", 0.2, wood(rng))
    cpost(st, 0, 0, 0.0, 1.7, w + 0.15, w + 0.15, "stone", 0.2, gray(rng))
    return [tim, st], "one box 1.6 x 1.6 x 14"


# ================================================================ roof (local z = 0 is the wall top)
def slope_tiles(p, s, a, b, along, rng, cols):
    """Shingles, sheathing under them (visible from inside) for one slope between a and b along the ridge."""
    ln = math.hypot(LY.EAVE, LY.RIDGE_Z - LY.EAVE_Z)
    nu, nz = s * (LY.RIDGE_Z - LY.EAVE_Z) / ln, LY.EAVE / ln

    def pt(t, v, off):
        u, z = s * LY.EAVE * (1 - t) + nu * off, LY.EAVE_Z + (LY.RIDGE_Z - LY.EAVE_Z) * t + nz * off
        return V((v, u, z)) if along == "x" else V((u, v, z))
    n = pt(0, a, 1) - pt(0, a, 0)
    tile_slab(p, pt(0, a, 0.25), pt(0, b, 0.25), pt(1, b, 0.25), pt(1, a, 0.25), 6, cols, n, rng, lip=0.5)
    p.poly([pt(0, a, 0), pt(0, b, 0), pt(1, b, 0), pt(1, a, 0)], "plank", -n)
    return pt, n


def roof_parts(tiles, tim, rng, tie=True):
    """One plain bay, ridge along x; make_roof is exactly this, the roof corner repeats it up to the mitre plane."""
    for s in (-1, 1):
        pt, n = slope_tiles(tiles, s, -H, H, "x", rng, 3)
        cbeam(tim, pt(0, -H, 0.12), pt(0, H, 0.12), 0.7, 0.5, "oak dark", 0.12, n, wood(rng))         # eave board
        for x in (-2.7, 0.0, 2.7):                                                                   # rafters seen from below
            cbeam(tim, pt(0.03, x, -0.15), pt(0.97, x, -0.15), 0.5, 0.4, "oak", 0.08, X, wood(rng))
    zr = LY.RIDGE_TOP - 0.5
    cbox(tim, -H, H, -0.95, 0.95, zr - 0.45, zr + 0.45, "oak light", 0.25, wood(rng, 1.0, 1.05))
    if tie:
        cbox_y(tim, -0.45, 0.45, -LY.SEG, LY.SEG, 0.15, 0.95, "oak dark", 0.12, wood(rng))               # tie beam and king post
        cpost(tim, 0, 0, 0.9, LY.RIDGE_Z - 0.2, 0.7, 0.7, "oak", 0.12, wood(rng))


def make_roof():
    rng = random.Random(31)
    tiles, tim = CP("tiles", seed=31), CP("timber", seed=32)
    roof_parts(tiles, tim, rng)
    return [tiles, tim], "two tilted slabs (one per slope, ridge along x); rafters, tie beam (14.2 above the ground) and ridge are visual only"


def make_gable():
    rng = random.Random(37)
    pl, tim, tiles = CP("plaster", seed=37), CP("timber", seed=38), CP("tiles", seed=39)
    r, sl = LY.RIDGE_Z, LY.SLOPE
    w = (r - 0.02) / sl
    pl.extrude([(-w, 0.0), (w, 0.0), (0.0, r - 0.02)], -BODY, BODY, "plaster")
    rail(tim, -LY.PLATE + 0.5, LY.PLATE - 0.5, 0.0, 0.7, rng)
    for s in (-1, 1):                                                                              # rafters on the plaster
        cbeam(tim, V((s * (w - 0.75), 0, 0.2)), V((s * 0.1, 0, r - 0.55)), 0.7, 2 * TIM, "oak dark", 0.12, Y, wood(rng))
        brace(tim, (s * 0.3, 3.4), (s * 3.9, 0.6), rng, 0.6)
        pt, n = slope_tiles(tiles, s, -LY.VERGE, 0.0, "y", rng, 1)
        cbeam(tim, pt(-0.01, -LY.VERGE - 0.05, 0.15), pt(1.0, -LY.VERGE - 0.05, 0.15), 0.5, 1.0, "oak dark", 0.12, n, wood(rng))    # barge board
        cbeam(tim, pt(0, -LY.VERGE, 0.12), pt(0, 0, 0.12), 0.7, 0.5, "oak dark", 0.12, n, wood(rng))
    stud(tim, -0.4, 0.4, 0.6, r - 0.7, rng, d=TIM + 0.12)
    rail(tim, -(r - 4.4) / sl + 0.3, (r - 4.4) / sl - 0.3, 3.6, 4.3, rng, "oak")
    zr = LY.RIDGE_TOP - 0.5
    cbox_y(tim, -0.95, 0.95, -LY.VERGE - 0.45, 0.0, zr - 0.45, zr + 0.45, "oak light", 0.25, wood(rng, 1.0, 1.05))
    return [pl, tim, tiles], "four stacked boxes for the triangle (none named wall) and two tilted slabs for the roof overhang"


class Cut(CP):
    """CP whose faces are cut at planes (keep n * p >= c, frame of the module) and optionally moved by `after` (the mirror of the mitre)."""

    def __init__(self, name, seed, planes=(), after=None):
        super().__init__(name, seed=seed)
        self.planes, self.after = [(V(n), c) for n, c in planes], after

    def poly(self, pts, cell, out=None, tint=WHITE, vdir=None, dens=1.0):
        q = [self.M @ V(p) for p in pts]
        out = self.M.to_3x3() @ V(out) if out is not None else None
        for n, c in self.planes:
            new_, dist = [], [n.dot(p) - c for p in q]
            for i, p in enumerate(q):
                j = (i + 1) % len(q)
                if dist[i] >= -1e-6:
                    new_.append(p)
                if (dist[i] > 1e-6 and dist[j] < -1e-6) or (dist[i] < -1e-6 and dist[j] > 1e-6):
                    new_.append(p.lerp(q[j], dist[i] / (dist[i] - dist[j])))
            q = new_
        q = [p for i, p in enumerate(q) if (p - q[i - 1]).length > 1e-3]
        if len(q) < 3 or sum(((q[i] - q[0]).cross(q[i + 1] - q[0]) for i in range(1, len(q) - 1)), V((0, 0, 0))).length < 2e-3:
            return
        if self.after:
            q, out = [self.after(p) for p in q], self.after(out) if out is not None else None
        keep, self.M = self.M, Matrix.Identity(4)
        try:
            super().poly(q, cell, out, tint)
        finally:
            self.M = keep


def mitre_mirror(p):
    return V((-p.y, -p.x, p.z))


def make_roof_corner():
    """Two wings of plain roof bays (same mesh as roof-bay, so the open ends fit), cut in the mitre plane x + y = 0; the second is the mirror image of the first."""
    parts = []
    for name, seed, after in (("main", 41, None), ("wing", 43, mitre_mirror)):
        rng, cut = random.Random(seed), [((1, 1, 0), 0.0)]
        tiles, tim = Cut(f"tiles {name}", seed, cut, after), Cut(f"timber {name}", seed + 1, cut, after)
        for k in (12, 4, -4, -12):
            with tiles.at(Tr(k, 0, 0)), tim.at(Tr(k, 0, 0)):
                roof_parts(tiles, tim, rng, tie=k == 12)
        parts += [tiles, tim]
    rng, tim = random.Random(45), parts[1]
    tim.planes = []
    e = LY.EAVE + 0.35
    n = V((-1, 1, 2 / LY.SLOPE)).normalized()
    zr = LY.RIDGE_Z + 0.62
    cbeam(tim, V((-0.4, 0.4, zr - 0.4 * LY.SLOPE)), V((-e, e, zr - e * LY.SLOPE)), 1.25, 0.95, "oak light", 0.25, n, wood(rng, 1.0, 1.05))                 # hip cap over the shingles
    v0, v1 = 0.6, LY.EAVE + 0.1
    vn = V((1, -1, 2 / LY.SLOPE)).normalized()
    cbeam(parts[0], V((v0, -v0, LY.RIDGE_Z + 0.42 - v0 * LY.SLOPE)), V((v1, -v1, LY.RIDGE_Z + 0.42 - v1 * LY.SLOPE)), 1.1, 0.3, "roof blue dark", 0.08, vn)   # valley gutter
    a = LY.SEG - 0.4
    cbeam(tim, V((-a, a, 0.55)), V((a, -a, 0.55)), 0.9, 0.8, "oak dark", 0.12, Z, wood(rng))                                                               # diagonal tie beam, king post
    cpost(tim, 0, 0, 0.9, LY.RIDGE_Z - 0.2, 0.7, 0.7, "oak", 0.12, wood(rng))
    return parts, "stepped rows of tilted slabs on the surface of the roof-bay slabs that end before the hip and the valley, one low flat box per row closes the mitre line; shingles, beams and hip cap are visual only"


def make_dormer():
    """Dormer on the front slope of a roof-bay. Everything is cut a little above the sheathing, so nothing hangs into the attic."""
    d, rng = LY.DORMER, random.Random(47)
    ln = math.hypot(1.0, LY.SLOPE)
    skin = [((0, -LY.SLOPE, 1), LY.RIDGE_Z + 0.1 * ln)]                                              # z >= RIDGE_Z - SLOPE * |y| + 0.1 along the slope normal, y < 0
    pl, tim, tiles, panes = Cut("plaster", 47, skin), Cut("timber", 48, skin), Cut("tiles", 49, skin), CP("panes", seed=50)
    panes.ao = False
    x, f, e, sl = d["x"], d["face"], d["eave"], LY.SLOPE
    top = e + sl * x
    wx, z0, z1 = d["wx"], d["wz0"], d["wz1"]
    for a, b, c0, c1 in ((-x, -wx, 0.5, e), (wx, x, 0.5, e), (-wx, wx, 0.5, z0), (-wx, wx, z1, e)):
        pl.box(a, b, f, f + 0.4, c0, c1, "plaster")
    pl.extrude([(-x, e), (x, e), (0.0, top)], f, f + 0.4, "plaster")
    for s in (-1, 1):
        pl.box(*sorted((s * x, s * (x - 0.3))), f + 0.4, 0.0, 0.5, e, "plaster")
        cpost(tim, s * (x - 0.15), f + 0.1, 0.5, e, 0.55, 0.75, "oak dark", 0.1, wood(rng))
        cpost(tim, s * (wx + 0.14), f + 0.05, z0 - 0.1, z1 + 0.1, 0.3, 0.6, "oak dark", 0.06, wood(rng))
    cbox(tim, -wx - 0.6, wx + 0.6, f - 0.5, f + 0.3, z0 - 0.35, z0, "oak", 0.1, wood(rng))
    tim.box(-x + 0.1, x - 0.1, f - 0.06, f + 0.2, 0.5, z0 - 0.3, "oak dark", wood(rng))                                     # apron: no light plaster between the shingle edges
    cbox(tim, -x, x, f - 0.28, f + 0.4, z1, z1 + 0.4, "oak dark", 0.1, wood(rng))
    cbox(tim, -wx, wx, f - 0.12, f + 0.3, (z0 + z1) / 2 - 0.09, (z0 + z1) / 2 + 0.09, "oak dark", 0.04, wood(rng))
    cpost(tim, 0, f + 0.09, z0, z1, 0.2, 0.44, "oak dark", 0.04, wood(rng))
    cpost(tim, 0, f + 0.05, z1 + 0.4, top - 0.2, 0.45, 0.5, "oak dark", 0.08, wood(rng))
    light, deep = d["tones"]
    for i in range(2):
        for k in range(2):
            a0, a1 = -wx + wx * i, -wx + wx * (i + 1)
            b0, b1 = z0 + (z1 - z0) * k / 2, z0 + (z1 - z0) * (k + 1) / 2
            hi, lo = (light, deep) if (i + k) % 2 == 0 else (deep, light)
            panes.poly([V((a0, f + 0.12, b0)), V((a0, f + 0.12, b1)), V((a1, f + 0.12, b1))], hi, -Y)
            panes.poly([V((a0, f + 0.12, b0)), V((a1, f + 0.12, b1)), V((a1, f + 0.12, b0))], lo, -Y)
    w = x + d["over"]
    y0, y1 = f - d["front"], -0.3
    for s in (-1, 1):
        n = V((s * sl, 0, 1)).normalized()

        def pt(t, y, off, s=s, n=n):
            return V((s * w * (1 - t), y, top + 0.06 - sl * w * (1 - t))) + n * off
        tile_slab(tiles, pt(0, y0, 0.15), pt(0, y1, 0.15), pt(1, y1, 0.15), pt(1, y0, 0.15), 3, 4, n, rng, lip=0.36)
        tiles.poly([pt(0, y0, 0), pt(0, y1, 0), pt(1, y1, 0), pt(1, y0, 0)], "plank", -n)
        cbeam(tim, pt(-0.02, y0 - 0.02, 0.05), pt(1.0, y0 - 0.02, 0.05), 0.35, 0.65, "oak dark", 0.08, n, wood(rng))          # barge board and eave board
        cbeam(tim, pt(0, y0, 0.08), pt(0, y1, 0.08), 0.4, 0.3, "oak dark", 0.07, n, wood(rng))
    cbox_y(tim, -0.45, 0.45, y0 - 0.3, y1, top + 0.12, top + 0.68, "oak light", 0.14, wood(rng, 1.0, 1.05))
    return [pl, tim, tiles, panes], "none: visual only, the roof-bay below it carries the collision"


def make_podest():
    rng, st, q = random.Random(51), CP("stones", seed=51), LY.PODEST
    h, y0 = q["w"] / 2, q["y0"]
    st.box(-h + 0.15, h - 0.15, y0 + 0.2, -0.7, 0.0, 0.4, "stone dark")
    n = 4
    for i in range(n):
        a, b = -h + 0.03 + (2 * h - 0.06) * i / n, -h + 0.03 + (2 * h - 0.06) * (i + 1) / n
        cbox(st, a + 0.04, b - 0.04, y0 + 0.08, -0.86, 0.0, LY.FLOOR - 0.09, rng.choice(("stone light", "stone light", "stone")), 0.12, gray(rng))
    return [st], "one box 10.4 x 1.1 x 0.6 named entry step (never floor: HouseLayout.room takes one floor box only)"


# ================================================================ registry
KIT = {
    "floor": (make_floor, "Crown house floor, one 8 x 8 stud segment: warm brown boards on a dark base, 0.6 high", ("floor", "wood")),
    "wall-stone": (make_stone, "Crown house wall, 8 stud segment, 14 high: six courses of chunky grey stone blocks under a dark top plate", ("wall", "stone")),
    "wall-plaster": (make_plaster, "Crown house wall, 8 stud segment, 14 high: cream plaster field with one mid rail, dark timber frame, stone foot", ("wall", "plaster")),
    "wall-timber": (make_timber, "Crown house wall, 8 stud segment, 14 high: boarded lower half, two studs in cream plaster above, stone foot", ("wall", "wood")),
    "wall-timber-brace": (make_brace, "Crown house wall, 8 stud segment, 14 high: cream plaster with a large crossed timber brace, stone foot", ("wall", "wood", "brace")),
    "wall-window": (make_window, "Crown house wall with window, 8 stud segment, 14 high: six clear panes in two pale blue-grey tones behind dark mullions, deep dark frame", ("wall", "window")),
    "wall-door": (make_door, "Crown house wall with door, two 8 stud segments (16 wide), 14 high: 9 x 12 stud doorway, one plank leaf with iron straps that opens outwards", ("wall", "door", "openable")),
    "wall-open": (make_open, "Crown house open bay, 8 stud segment, 14 high: two posts on stone feet with a braced beam, for a smithy or shed", ("wall", "open", "wood")),
    "corner-post": (make_post, "Crown house corner post, 1.6 stud square and 14 high: dark oak on a stone foot", ("corner", "post", "wood")),
    "roof-bay": (make_roof, "Crown house roof bay, 8 studs long and 16 deep: both slopes with royal blue shingles, rafters, tie beam and a light ridge beam", ("roof", "shingles")),
    "gable-end": (make_gable, "Crown house gable end for the 16 stud deep roof: half-timbered cream triangle with the blue shingle overhang and dark barge boards", ("roof", "gable")),
    "roof-corner": (make_roof_corner, "Crown house roof corner for L-shaped houses: one mitred piece over the 16 x 16 corner and the first 8 stud bay of both wings, hip with a light oak cap outside, valley inside, royal blue shingles", ("roof", "corner", "shingles")),
    "dormer": (make_dormer, "Crown house dormer for the front slope of a roof bay: small cream gable with a four pane dark blue-grey window, dark frame and its own blue shingle roof", ("roof", "dormer", "window")),
    "podest": (make_podest, "Crown house entrance step, 10.4 studs wide and 0.6 high: four chunky light stone blocks in front of a door wall", ("step", "entrance", "stone")),
}
PIVOTS = {"floor": "middle of the 8 x 8 segment, ground z = 0", "corner-post": "middle of the post (a grid corner), ground z = 0",
          "roof-bay": "middle of the 8 x 16 bay; z = 0 is the wall top (place at 14); eaves hang below it",
          "gable-end": "middle of the end line of the house; z = 0 is the wall top (place at 14); outside at -Y (glTF +Z)",
          "wall-door": "middle of the 16 stud wall line, ground z = 0; outside at -Y (glTF +Z); Leaf1 has its own pivot at the hinge foot",
          "roof-corner": "middle of the 16 x 16 corner cell; z = 0 is the wall top (place at 14); the wings leave to +X and -Y (glTF +Z), open ends 16 from the pivot",
          "dormer": "same as roof-bay (middle of the 8 x 16 bay, place at 14); window at -Y (glTF +Z), yaw 180 for the other slope",
          "podest": "same as wall-door: middle of the 16 stud wall line, ground z = 0; the step lies at -Y (glTF +Z)"}


def pivot_text(name):
    return PIVOTS.get(name, "middle of the 8 stud wall line (wall centred on the grid line), ground z = 0; outside at -Y (glTF +Z)")


def build(name, replace):
    fn, desc, _tags = KIT[name]
    aid = LY.PREFIX + name
    parts, note = fn()
    parts = [p for p in parts if p.faces]
    for p in parts:
        if p.tris() > 3000:
            raise SystemExit(f"{aid}: mesh {p.name} has {p.tris()} triangles (> 3000), split it")
    b = L.Build(aid, aid.replace("env-", "").replace("-", " ").title(), max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "crown house", "eldoria_waive": "min Z"})
    occ = occluder_of(parts)
    mod = LY.modules()[name]
    hinge = {lf["name"]: tuple(v * S for v in lf["hinge"]) for lf in mod["openable"]["leaves"]} if mod["openable"] else {}
    for p in parts:
        b.module(p.name, [p.emit(b.a, occ)], hinge.get(p.name, (0, 0, 0)), (1, 1, 1), "wall")
    for k, bx in enumerate(mod["boxes"]):
        if bx.tilted or name == "roof-corner":                                  # boxes of the same name need a number
            b.col_hull(f"{bx.name} {k + 1}", [[v * S for v in c] for c in bx.corners()], parts[0].name)
        else:
            b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot_text(name), max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Grid, collision and floor plans: docs/CROWN-HOUSE-KIT.md, tools/studio/crown_house_data.luau.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = None
    spec["colour"] = {
        "method": "flat palette colour per face cell name in tools/gen/crown_kit_geo.py (PAL) and crown_house.py (KIT_PAL); vertex colour attribute Col = sRGB(colour x simple AO x tint), exported as COLOR_0",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [], "palette": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "studioStatus": "not uploaded; vertex colours were confirmed in Studio for sibling kits only (MeshPart.Color must be white)",
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the design sheet was used as private style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = note
    spec["group"] = "building"
    spec["collisionData"] = "tools/studio/crown_house_data.luau (generated by tools/gen/crown_house_layout.py)"
    spec["grid"] = {"cellStuds": LY.SEG, "segments": list(LY.SPAN[name]), "houseDepthStuds": LY.DEPTH, "yaw": "multiples of 90 degrees"}
    if mod["openable"]:
        op = mod["openable"]
        spec["openable"] = {"record": "exactly one", "clearWidthStuds": op["collider"].size[0], "clearHeightStuds": op["collider"].size[2],
                            "leaves": [dict(name=lf["name"], hinge=list(lf["hinge"]), runsX=lf["run"], hingeSign=lf["sign"], length=lf["len"], back=lf["back"]) for lf in op["leaves"]],
                            "pivot": "Leaf1 pivots at the hinge foot", "doc": "docs/OPENABLES.md"}
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], [(p.name, p.tris()) for p in parts]


def sidecar(name):
    """Create the catalog sidecar; an existing one only gets the current summary, the rest is edited by hand."""
    aid = LY.PREFIX + name
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        data = json.loads(path.read_text(encoding="utf-8"))
        data["summary"] = KIT[name][1] + "."
    else:
        data = {"id": aid, "summary": KIT[name][1] + ".", "category": "structure", "realms": ["human"], "tags": sorted({"crown", "house", "kit", "modular", *KIT[name][2]}), "ids": [],
                "notes": f"Pivot: {pivot_text(name)}. Grid, collision data and floor plans: docs/CROWN-HOUSE-KIT.md, tools/studio/crown_house_data.luau. Not uploaded, not placed, not tested in Studio."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(LY.PREFIX + n for n in KIT))
        return
    names = [n.replace(LY.PREFIX, "") for n in argv[argv.index("--only") + 1].split(",")] if "--only" in argv else list(KIT)
    failed = []
    for n in names:
        try:
            dims, per = build(n, "--replace" in argv)
        except SystemExit as e:
            failed.append(f"{n}: {e}")
            continue
        sidecar(n)
        print("KIT", n, sum(t for _, t in per), dims, per)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
