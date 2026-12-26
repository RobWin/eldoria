"""Modular half-timbered town kit (env-townkit-*). Plan and placement rules: docs/TOWN-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/town_kit.py -- \
      [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>          (export GLB, validate, four renders)
  ... --python tools/gen/town_kit_preview.py  (assembled town-square renders)

Authored in studs, z up, ground z = 0, pivot at the middle of the footprint, front = -Y (glTF +Z). Only the uploaded Greenvale
exterior trim sheet is used (assets/studio/trim-sheet-ids.json); lit panes and lamps are separate flat `_Neon` meshes.
The ground storey of every house is a hollow shell with a door of 9 x 12 studs (R15 needs 8 x 11) and one collision box per wall.
House modules: ground (enterable) + upper (jettied, sealed) + roof (gable to the street). They stack at z = 0 / 14 / 26 and
share the footprint, so any width combination of the three widths S, M, L is built from three meshes-groups with one id each.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as C  # noqa: E402,F401
import gv_lib as L  # noqa: E402
from elf_kit_geo import occluder_of  # noqa: E402
from town_kit_geo import TP, Rz, S, Tr, V, X, Y, Z, rad, shade  # noqa: E402

GEN = "tools/gen/town_kit.py"
WHITE = (1.0, 1.0, 1.0)

# ---------------------------------------------------------------- house constants (studs)
HOUSES = {
    "s": dict(W=16.0, D=18.0, door=0.0, win_f=[], win_s=[0.0], win_b=[0.0], up_f=[-3.8, 3.8], up_s=[0.0], up_b=[0.0]),
    "m": dict(W=22.0, D=20.0, door=-4.0, win_f=[5.7], win_s=[-3.5, 4.5], win_b=[-6.0], up_f=[-5.5, 5.5], up_s=[-4.0, 4.0], up_b=[-5.0, 5.0]),
    "l": dict(W=28.0, D=22.0, door=-7.5, win_f=[2.5, 9.0], win_s=[-4.0, 4.0], win_b=[-6.0], up_f=[-9.0, 0.0, 9.0], up_s=[-5.0, 5.0], up_b=[-7.0, 0.0, 7.0]),
}
TW = 1.0                    # wall thickness
FLOOR = 0.5                 # walking surface above the ground
PLINTH = 2.2                # stone base height
H1 = 14.0                   # top of the ground storey
JET = 2.6                   # overhang of the upper floor at the front
UP0, UP1 = 14.0, 26.0       # upper storey from / to
DOOR_W, DOOR_H = 9.0, 12.0  # R15 needs 8 x 11
YO, YT = -0.25, 0.30        # plaster face and timber face in the wall frame (outer plane of the plan = 0)
PITCH = math.radians(52.0)
TAN = math.tan(PITCH)


# ================================================================ walls
class Op:
    """Opening of a wall in the wall frame (x along the wall, z up)."""

    def __init__(self, kind, x0, x1, z0, z1, shutters="both"):
        self.kind, self.x0, self.x1, self.z0, self.z1, self.shutters = kind, x0, x1, z0, z1, shutters

    def inside(self, xc, zc):
        return self.x0 < xc < self.x1 and self.z0 < zc < self.z1


def wall_ops(side, door_x, wins, z0, z1, door=None, shutters="both"):
    """Openings of one wall from world-axis centres (x for front and back, y for the sides)."""
    sg = {"front": -1, "right": -1, "left": 1, "back": 1}[side]
    ops = []
    for c, w in wins:
        a, b = sorted((sg * (c - w / 2), sg * (c + w / 2)))
        ops.append(Op("window", a, b, z0, z1, shutters))
    if door is not None:
        a, b = sorted((sg * (door - DOOR_W / 2), sg * (door + DOOR_W / 2)))
        ops.append(Op("door", a, b, FLOOR, FLOOR + DOOR_H))
    return ops


def cuts(lo, hi, extra):
    return sorted({lo, hi, *[e for e in extra if lo < e < hi]})


def shell_wall(p, L_, ops, z0, z1, zones, inner=True, inner_cell="plaster", grid_x=(), tint_rng=None, plinth_cut=True):
    """Plaster / stone body of one wall with openings. Wall frame: outer plane at y = YO, inner plane at y = -TW."""
    xs = cuts(-L_ / 2, L_ / 2, [v for o in ops for v in (o.x0, o.x1)] + list(grid_x))
    zs = cuts(z0, z1, [v for o in ops for v in (o.z0, o.z1)] + [e for z in zones for e in z[:2]])
    rng = tint_rng or p.rng
    for i in range(len(xs) - 1):
        for j in range(len(zs) - 1):
            xa, xb, za, zb = xs[i], xs[i + 1], zs[j], zs[j + 1]
            xc, zc = (xa + xb) / 2, (za + zb) / 2
            if any(o.inside(xc, zc) for o in ops):
                continue
            cell = next(z[2] for z in zones if z[0] <= zc <= z[1])
            t = rng.uniform(0.93, 1.0)
            p.quad(V((xa, YO, za)), V((xb, YO, za)), V((xb, YO, zb)), V((xa, YO, zb)), cell, Y, tint=(t, t, t))
            if inner:
                p.quad(V((xa, -TW, za)), V((xb, -TW, za)), V((xb, -TW, zb)), V((xa, -TW, zb)), inner_cell, -Y)
    for o in ops:
        cell = "oak" if o.kind == "door" else "plaster"
        for a, b, out in ((V((o.x0, 0, o.z0)), V((o.x0, 0, o.z1)), X), (V((o.x1, 0, o.z0)), V((o.x1, 0, o.z1)), -X)):
            p.quad(V((a.x, YO, a.z)), V((a.x, -TW, a.z)), V((b.x, -TW, b.z)), V((b.x, YO, b.z)), cell, out)
        if o.kind == "window":
            p.quad(V((o.x0, YO, o.z0)), V((o.x1, YO, o.z0)), V((o.x1, -TW, o.z0)), V((o.x0, -TW, o.z0)), cell, Z)
        p.quad(V((o.x0, YO, o.z1)), V((o.x1, YO, o.z1)), V((o.x1, -TW, o.z1)), V((o.x0, -TW, o.z1)), cell, -Z)


def tbox(p, x0, x1, z0, z1, cell="oak", y0=-0.5, y1=YT, tint=WHITE, skip=("-y",)):
    p.box(x0, x1, y0, y1, z0, z1, cell, tint, skip)


def knee(p, x, z, sx, sz, size=2.4, cell="oak"):
    """Corner brace plate with a concave edge in the plane of the wall. (x, z) is the inner corner, sx, sz point along the legs."""
    pts = [(x, z), (x + sx * size, z), (x + sx * size * 0.55, z + sz * size * 0.14), (x + sx * size * 0.14, z + sz * size * 0.55), (x, z + sz * size)]
    p.extrude(pts, -0.5, YT + 0.12, cell, skip=("-y",))


def plate_yz(p, pts, x0, x1, cell, tint=WHITE):
    """Plate in the y-z plane ((y, z) outline) from x0 to x1."""
    a = [V((x0, y, z)) for y, z in pts]
    b = [V((x1, y, z)) for y, z in pts]
    p.poly(a, cell, -X, tint)
    p.poly(b, cell, X, tint)
    cen = sum((q for q in a), V()) / len(a)
    for i in range(len(a)):
        j = (i + 1) % len(a)
        m = (a[i] + a[j]) / 2 - cen
        p.poly([a[i], a[j], b[j], b[i]], cell, V((0, m.y, m.z)), tint)


def window_detail(p, o, rng, sill=True, shutter_cell="shutter blue", flower=False):
    """Frame, lattice, pane, sill and shutters of a cut window opening (wall frame)."""
    w, h = o.x1 - o.x0, o.z1 - o.z0
    fw = 0.55
    tbox(p, o.x0 - fw, o.x0, o.z0 - 0.45, o.z1 + 0.55, "oak dark", y1=YT + 0.12)
    tbox(p, o.x1, o.x1 + fw, o.z0 - 0.45, o.z1 + 0.55, "oak dark", y1=YT + 0.12)
    tbox(p, o.x0 - fw, o.x1 + fw, o.z1, o.z1 + 0.55, "oak dark", y1=YT + 0.12)
    if sill:
        tbox(p, o.x0 - fw - 0.25, o.x1 + fw + 0.25, o.z0 - 0.5, o.z0 + 0.1, "oak", y0=-0.5, y1=YT + 0.65)
    # pane and lead lattice, inset into the opening
    ym = -0.62
    pane = [V((o.x0, ym, o.z0)), V((o.x1, ym, o.z0)), V((o.x1, ym, o.z1)), V((o.x0, ym, o.z1))]
    p.poly(pane, "iron", Y, tint=(0.62, 0.7, 0.8))
    p.poly(pane, "iron", -Y, tint=(0.62, 0.7, 0.8))
    nx, nz = max(2, round(w / 1.7)), max(2, round(h / 1.7))
    for i in range(nx + 1):
        x = o.x0 + w * i / nx
        tbox(p, x - 0.11, x + 0.11, o.z0, o.z1, "oak dark", y0=-0.72, y1=-0.40, skip=("-y", "+z", "-z", "-x", "+x") if 0 < i < nx else ("-y",))
    for j in range(nz + 1):
        z = o.z0 + h * j / nz
        if 0 < j < nz:
            tbox(p, o.x0, o.x1, z - 0.11, z + 0.11, "oak dark", y0=-0.72, y1=-0.40, skip=("-y", "-x", "+x", "+z", "-z"))
    # shutters folded back against the wall
    if o.shutters != "none":
        sw = w / 2 + 0.05
        for side in ((-1, 1) if o.shutters == "both" else (o.shutters == "left" and -1 or 1,)):
            xa = o.x0 - fw - 0.1 - sw if side < 0 else o.x1 + fw + 0.1
            tbox(p, xa, xa + sw, o.z0 - 0.45, o.z1 + 0.55, shutter_cell, y0=YT - 0.05, y1=YT + 0.32)
            for k in (0.28, 0.72):                 # strap hinges
                z = o.z0 - 0.45 + (h + 1.0) * k
                tbox(p, xa, xa + sw, z - 0.2, z + 0.2, "iron", y0=YT + 0.3, y1=YT + 0.42)
    if flower:
        tbox(p, o.x0 - 0.3, o.x1 + 0.3, o.z0 - 1.5, o.z0 - 0.45, "oak", y0=YT - 0.1, y1=YT + 1.1)
        for i in range(5):
            x = o.x0 + w * (i + 0.5) / 5
            p.lathe([(0, 0), (0.55, 0.0), (0.62, 0.3), (0.4, 0.62), (0, 0.7)], 7, "leaf", (0.8 + 0.2 * rng.random(), 1, 0.8), Tr(x, YT + 0.5, o.z0 - 1.2) @ Matrix.Diagonal((1, 1, 1.3, 1)))


def frame_wall(p, L_, ops, rails, zlo, zhi, rng, braces=True, stud_gap=4.3, door_knee=True, flowers=False, windows_sill=True):
    """Timber frame of one wall in the wall frame: rails, jamb posts, studs, braces, door frame and window details."""
    xa, xb = -L_ / 2 + 1.2, L_ / 2 - 1.2
    for za, zb in rails:
        segs = [(xa, xb)]
        for o in ops:
            if o.kind == "door" and o.z0 < zb and o.z1 > za:
                nxt = []
                for s, e in segs:
                    if o.x1 + 0.9 <= s or o.x0 - 0.9 >= e:
                        nxt.append((s, e))
                        continue
                    if s < o.x0 - 0.9:
                        nxt.append((s, o.x0 - 0.9))
                    if e > o.x1 + 0.9:
                        nxt.append((o.x1 + 0.9, e))
                segs = nxt
        for s, e in segs:
            tbox(p, s, e, za, zb, "oak", y1=YT + 0.05)
    blocked = []
    for o in ops:
        jw = 1.0 if o.kind == "door" else 0.55
        blocked.append((o.x0 - jw, o.x1 + jw))
        if o.kind == "door":
            tbox(p, o.x0 - 1.0, o.x0, o.z0, rails[-1][0] + 0.02, "oak dark", y1=YT + 0.14)
            tbox(p, o.x1, o.x1 + 1.0, o.z0, rails[-1][0] + 0.02, "oak dark", y1=YT + 0.14)
            if door_knee:
                knee(p, o.x0, o.z1, 1, -1, 2.6, "oak dark")
                knee(p, o.x1, o.z1, -1, -1, 2.6, "oak dark")
            # stone threshold step
            p.box(o.x0 - 0.5, o.x1 + 0.5, YO - 1.1, YO + 0.4, 0.0, 0.3, "stone", skip=("-z",))
        else:
            window_detail(p, o, rng, windows_sill, flower=flowers)
    free = [(xa, xb)]
    for bx0, bx1 in sorted(blocked):
        nxt = []
        for s, e in free:
            if bx1 <= s or bx0 >= e:
                nxt.append((s, e))
                continue
            if s < bx0:
                nxt.append((s, bx0))
            if e > bx1:
                nxt.append((bx1, e))
        free = nxt
    idx = 0
    for s, e in free:
        w = e - s
        n = int(w // stud_gap)
        xs = [s] + [s + w * (i + 1) / (n + 1) for i in range(n)] + [e]
        for x in xs[1:-1]:
            tbox(p, x - 0.35, x + 0.35, zlo, zhi, "oak", y1=YT + 0.02)
        for a, b in zip(xs, xs[1:]):
            idx += 1
            pw = b - a
            if braces and 3.2 < pw < 9.0 and (idx % 2 == 0 or a == s or b == e):
                lo, hi = rails[0][1], rails[-2][0] if len(rails) > 2 else rails[-1][0]
                left = (a + b) / 2 < 0
                p0, p1 = (V(((a + 0.3 if left else b - 0.3), -0.1, lo)), V(((b - 0.3 if left else a + 0.3), -0.1, hi)))
                p.beam(p0, p1, 0.62, 0.8, "oak", up=Y)


# ================================================================ house ground storey
def corner_posts(p, W, D, z0, z1, y_front=None, cell="oak dark"):
    y_front = -D / 2 if y_front is None else y_front
    for sx in (-1, 1):
        for y in (y_front, D / 2):
            sy = -1 if y == y_front else 1
            x0, x1 = (sx * W / 2 - (0.30 if sx < 0 else -1.3), sx * W / 2 + (1.3 if sx < 0 else 0.30)) if True else (0, 0)
            y0, y1 = (y - 0.30, y + 1.3) if sy < 0 else (y - 1.3, y + 0.30)
            p.box(min(x0, x1), max(x0, x1), y0, y1, z0, z1, cell, skip=("-z", "+z"))


def place(side, W, D, cu=0.0, yf=None):
    """Matrix from the wall frame to the house frame. cu: shift of the wall middle along its axis."""
    yf = -D / 2 if yf is None else yf
    if side == "front":
        return Tr(cu, yf, 0) @ Rz(180)
    if side == "back":
        return Tr(cu, D / 2, 0) @ Rz(0)
    if side == "right":
        return Tr(W / 2, cu, 0) @ Rz(-90)
    return Tr(-W / 2, cu, 0) @ Rz(90)


def make_ground(key):
    h = HOUSES[key]
    W, D, dx = h["W"], h["D"], h["door"]
    shell, tim = TP("shell", seed=11 + len(key)), TP("timber", seed=21 + len(key))
    rng = random.Random(5 + len(key))
    zones = [(0.0, PLINTH, "stone"), (PLINTH, H1, "plaster")]
    z0, z1 = 0.6, 9.2                                    # window sill and head: 4.3 high, wide 4.4
    wins = {
        "front": [(c, 4.4 if key != "l" else 5.2) for c in h["win_f"]], "back": [(c, 4.4) for c in h["win_b"]],
        "right": [(c, 4.4) for c in h["win_s"]], "left": [(c, 4.4) for c in h["win_s"]],
    }
    ops_of = {}
    for side in ("front", "right", "back", "left"):
        door = dx if side == "front" else None
        ops = wall_ops(side, dx, wins[side], 4.3, 9.1, door)
        ops_of[side] = ops
        Lw = W if side in ("front", "back") else D
        with shell.at(place(side, W, D)):
            shell_wall(shell, Lw, ops, 0.0, H1, zones, grid_x=[o for q in ops for o in (q.x0 - 0.55, q.x1 + 0.55)])
        with tim.at(place(side, W, D)):
            frame_wall(tim, Lw, ops, [(PLINTH, PLINTH + 0.9), (9.55, 10.3), (12.6, H1)], PLINTH, 12.7, rng)
            # plinth cap and foot course
            tim.box(-Lw / 2 - 0.1, Lw / 2 + 0.1, YO - 0.1, YT + 0.35, PLINTH - 0.35, PLINTH, "stone dark", skip=("-y",))
    corner_posts(tim, W, D, PLINTH, H1)
    # corner stone quoins below the posts
    for sx in (-1, 1):
        for sy in (-1, 1):
            x0 = sx * W / 2
            y0 = sy * D / 2
            tim.box(min(x0, x0 + sx * (0.5)) - 0.4 * (sx > 0) - 0.0, max(x0, x0 + sx * 0.5) + 0.4 * (sx < 0), min(y0, y0 + sy * 0.5) - 0.4 * (sy > 0),
                    max(y0, y0 + sy * 0.5) + 0.4 * (sy < 0), 0.0, PLINTH, "stone dark", skip=("-z",))
    # floor, door sill, ceiling
    ix, iy = W / 2 - TW, D / 2 - TW
    shell.box(-W / 2 + 0.1, W / 2 - 0.1, -D / 2 + 0.1, D / 2 - 0.1, 0.0, FLOOR, "oak dark", skip=("-z", "+x", "-x", "+y", "-y"))
    shell.quad(V((-ix, -iy, 13.25)), V((ix, -iy, 13.25)), V((ix, iy, 13.25)), V((-ix, iy, 13.25)), "oak", -Z, vdir=X)
    nb = max(2, int(D // 6.5))
    for i in range(nb):
        y = -iy + (2 * iy) * (i + 0.5) / nb
        tim.box(-ix, ix, y - 0.6, y + 0.6, 12.2, 13.25, "oak dark")
    # jetty brackets: carved knees under the front overhang
    for x in [-W / 2 + 1.55, W / 2 - 1.55, dx - DOOR_W / 2 - 1.8, dx + DOOR_W / 2 + 1.8]:
        pts = [(-0.3, 10.6), (-0.3, 14.0), (-JET - 0.1, 14.0), (-JET - 0.1, 13.4), (-JET * 0.62, 12.5), (-JET * 0.2, 11.4)]
        with tim.at(Tr(x, -D / 2, 0)):
            plate_yz(tim, pts, -0.45, 0.45, "oak dark")
    col = []
    ztop = H1
    xl, xr = -W / 2, W / 2
    d0, d1 = dx - DOOR_W / 2, dx + DOOR_W / 2
    col += [("floor", (W, D, FLOOR), (0, 0, FLOOR / 2)),
            ("wall front left", (d0 - xl, TW, ztop), ((xl + d0) / 2, -D / 2 + TW / 2, ztop / 2)),
            ("wall front right", (xr - d1, TW, ztop), ((xr + d1) / 2, -D / 2 + TW / 2, ztop / 2)),
            ("lintel front", (DOOR_W, TW, ztop - FLOOR - DOOR_H), (dx, -D / 2 + TW / 2, (ztop + FLOOR + DOOR_H) / 2)),
            ("wall back", (W, TW, ztop), (0, D / 2 - TW / 2, ztop / 2)),
            ("wall left", (TW, D - 2 * TW, ztop), (-W / 2 + TW / 2, 0, ztop / 2)),
            ("wall right", (TW, D - 2 * TW, ztop), (W / 2 - TW / 2, 0, ztop / 2)),
            ("ceiling", (W, D, 1.0), (0, 0, ztop - 0.5))]
    col = [(n, s, c) for n, s, c in col if s[0] > 0.05 and s[2] > 0.05]
    return [shell, tim], dict(col=col, door=(dx, DOOR_W, DOOR_H))


# ================================================================ house upper storey (jettied, sealed)
UP_SILL = 15.4                                   # top of the bressummer, start of the wall frame
UP_WIN = (17.2, 21.4)


def make_upper(key):
    h = HOUSES[key]
    W, D = h["W"], h["D"]
    yf = -D / 2 - JET
    sh, tm = TP("shell", seed=31 + len(key)), TP("timber", seed=41 + len(key))
    rng = random.Random(15 + len(key))
    zones = [(14.0, UP1, "plaster")]
    ww = 4.0
    wins = {"front": [(c, ww) for c in h["up_f"]], "back": [(c, ww) for c in h["up_b"]], "right": [(c, ww) for c in h["up_s"]], "left": [(c, ww) for c in h["up_s"]]}
    rails = [(UP_SILL, UP_SILL + 0.85), (21.8, 22.5), (24.4, UP1)]
    for side in ("front", "right", "back", "left"):
        ops = wall_ops(side, 0, wins[side], UP_WIN[0], UP_WIN[1])
        Lw = W if side in ("front", "back") else D + JET
        cu = 0.0 if side in ("front", "back") else -JET / 2
        yfs = yf if side == "front" else None
        with sh.at(place(side, W, D, cu, yf)):
            shell_wall(sh, Lw, ops, 14.0, UP1, zones, inner=False, grid_x=[o for q in ops for o in (q.x0 - 0.55, q.x1 + 0.55)])
        with tm.at(place(side, W, D, cu, yf)):
            frame_wall(tm, Lw, ops, rails, UP_SILL, 24.5, rng, flowers=(side == "front"), door_knee=False)
    corner_posts(tm, W, D, UP_SILL, UP1, y_front=yf)
    # bressummer and jetty joists
    tm.box(-W / 2 - 0.3, W / 2 + 0.3, yf - 0.3, yf + 1.5, 13.0, UP_SILL, "oak dark")
    n = max(3, round(W / 2.9))
    for i in range(n + 1):
        x = -W / 2 + 0.9 + (W - 1.8) * i / n
        tm.box(x - 0.45, x + 0.45, yf, -D / 2 + 0.6, 13.5, 14.8, "oak dark", skip=("+y",))
    tm.quad(V((-W / 2 - 0.3, yf + 1.5, 14.8)), V((W / 2 + 0.3, yf + 1.5, 14.8)), V((W / 2 + 0.3, -D / 2, 14.8)), V((-W / 2 - 0.3, -D / 2, 14.8)), "oak", -Z, vdir=X)
    # side plates that carry the jetty and a sill plate along the long walls
    for x in (-W / 2 - 0.3, W / 2 + 0.3 - 0.6):
        tm.box(x, x + 0.6, yf - 0.3, D / 2, 13.3, UP_SILL - 0.8, "oak", skip=("-z",))
    col = [("upper", (W, D + JET, UP1 - 14.0), (0, -JET / 2, (UP1 + 14.0) / 2))]
    return [sh, tm], dict(col=col, waive="min Z", col_note="one solid box; the upper storey is sealed in this version, not enterable")


# ================================================================ roof
def roof_geo(key):
    h = HOUSES[key]
    W, D = h["W"], h["D"]
    hh = W / 2 + 0.3
    eave = 1.5
    xe = hh + eave
    ze = UP1 - eave * TAN
    zr = UP1 + hh * TAN
    yf = -D / 2 - JET
    return dict(W=W, D=D, hh=hh, xe=xe, ze=ze, zr=zr, yf=yf, y0=yf - 1.3, y1=D / 2 + 0.9)


def make_roof(key):
    g = roof_geo(key)
    W, D, hh, xe, ze, zr, yf, y0, y1 = (g[k] for k in ("W", "D", "hh", "xe", "ze", "zr", "yf", "y0", "y1"))
    rng = random.Random(70 + len(key))
    tiles = [TP("tiles-left", seed=51), TP("tiles-right", seed=53)]
    fr = TP("frame", seed=57)
    stone = TP("chimney", seed=59)
    dz = zr - ze
    ln = math.hypot(xe, dz)
    for pt, s in zip(tiles, (-1, 1)):
        t_dir = V((-s * xe, 0, dz)).normalized()               # up the slope
        nrm = V((s * dz, 0, xe)).normalized()                  # outward / up
        nrows = max(8, round(ln / 1.3))
        ncols = max(8, math.ceil((y1 - y0) / 1.7))
        def P_(t, y, off):
            return V((s * xe * (1 - t), y, ze + dz * t)) + nrm * off
        for r in range(nrows):
            ta, tb = r / nrows, (r + 1) / nrows
            for c in range(ncols):
                ya, yb = y0 + (y1 - y0) * c / ncols, y0 + (y1 - y0) * (c + 1) / ncols
                lip = 0.36 * rng.uniform(0.8, 1.15)
                k = rng.uniform(0.86, 1.04)
                tt = (k, k * 0.96, k * 0.94)
                a, b = P_(ta, ya, lip), P_(ta, yb, lip)
                c2, d2 = P_(tb, yb, 0.0), P_(tb, ya, 0.0)
                pt.poly([a, b, c2, d2], "roof red", nrm, tt, vdir=t_dir)
                pt.poly([P_(ta, ya, 0.0), P_(ta, yb, 0.0), b, a], "roof red", -t_dir, shade(tt, 0.8), vdir=Z)
        # under side (soffit) and eave fascia
        a, b = P_(0, y0, -0.55), P_(0, y1, -0.55)
        c2, d2 = P_(1, y1, -0.55), P_(1, y0, -0.55)
        pt.poly([a, b, c2, d2], "oak dark", -nrm, vdir=t_dir)
        pt.poly([P_(0, y0, -0.55), P_(0, y1, -0.55), P_(0, y1, 0.0), P_(0, y0, 0.0)], "oak dark", -t_dir, vdir=Y)
    # ridge cap
    fr.extrude([(-1.0, zr - 0.2), (-0.5, zr + 0.65), (0.5, zr + 0.65), (1.0, zr - 0.2)], y0 - 0.15, y1 + 0.15, "roof red")
    # barge boards along the rakes, pendant and finial at the front, tie beam and frame in the gables
    for yy, sgn in ((y0 - 0.1, -1), (y1 + 0.1, 1)):
        for s in (-1, 1):
            a = V((s * (xe + 0.15), yy, ze - 0.2))
            b = V((0, yy, zr + 0.35))
            fr.beam(a, b, 1.15, 0.5, "oak dark", up=Y)
        if sgn < 0:
            with fr.at(Tr(0, yy - 0.05, zr - 1.0) @ Matrix.Rotation(rad(90), 4, "X")):
                fr.lathe([(0, 0), (0.38, 0), (0.38, 1.0), (0.7, 1.45), (0.28, 2.2), (0, 2.7)], 8, "oak dark")
            for s in (-1, 1):                         # eave pendants
                with fr.at(Tr(s * (xe + 0.15), yy - 0.05, ze - 0.5) @ Matrix.Rotation(rad(90), 4, "X")):
                    fr.lathe([(0, 0), (0.3, 0), (0.3, 0.6), (0.52, 0.95), (0.2, 1.5), (0, 1.8)], 8, "oak dark")
    for gy, front in ((yf - 0.25, True), (D / 2 - 0.25 + 0.25, False)):
        out = -Y if front else Y
        tri = [V((-hh, gy, UP1)), V((hh, gy, UP1)), V((0, gy, zr - 0.4))]
        fr.poly(tri, "plaster", out)
        yt0, yt1 = (gy - 0.05, gy + 0.55) if front else (gy - 0.55, gy + 0.05)
        yt0, yt1 = (gy - 0.55, gy + 0.05) if front else (gy - 0.05, gy + 0.55)
        fr.box(-hh, hh, yt0, yt1, UP1 - 0.05, UP1 + 0.9, "oak")
        fr.box(-0.45, 0.45, yt0, yt1, UP1 + 0.9, zr - 1.6, "oak")
        for s in (-1, 1):
            fr.beam(V((s * hh * 0.18, (yt0 + yt1) / 2, UP1 + 0.9)), V((s * hh * 0.62, (yt0 + yt1) / 2, UP1 + 0.9 + (hh * 0.44) * TAN * 0.95)), 0.7, yt1 - yt0, "oak", up=Y)
            fr.beam(V((s * (hh - 0.5), (yt0 + yt1) / 2, UP1 + 0.2)), V((s * 0.3, (yt0 + yt1) / 2, zr - 1.6)), 0.75, yt1 - yt0, "oak", up=Y)
        zc = UP1 + hh * 0.5 * TAN
        fr.box(-hh * 0.5, hh * 0.5, yt0, yt1, zc - 0.35, zc + 0.35, "oak")
        if front:                                   # attic window on the plaster
            zw0, zw1, ww = zc + 1.5, zc + 5.3, 3.0
            yw = gy - 0.12
            fr.box(-ww / 2 - 0.5, ww / 2 + 0.5, yw - 0.45, yw + 0.1, zw0 - 0.5, zw1 + 0.45, "oak dark")
            fr.quad(V((-ww / 2, yw - 0.46, zw0)), V((ww / 2, yw - 0.46, zw0)), V((ww / 2, yw - 0.46, zw1)), V((-ww / 2, yw - 0.46, zw1)), "iron", -Y, tint=(0.6, 0.68, 0.8))
            for x in (-ww / 6, ww / 6):
                fr.box(x - 0.1, x + 0.1, yw - 0.58, yw - 0.4, zw0, zw1, "oak dark")
            fr.box(-ww / 2, ww / 2, yw - 0.58, yw - 0.4, (zw0 + zw1) / 2 - 0.1, (zw0 + zw1) / 2 + 0.1, "oak dark")
            fr.box(-ww / 2 - 0.9, ww / 2 + 0.9, yw - 1.0, yw - 0.3, zw0 - 0.62, zw0 - 0.2, "oak")
            for s in (-1, 1):
                x = s * (ww / 2 + 0.5 + 0.1) + s * 0.7 / 2 + 0.0
                fr.box((s * (ww / 2 + 0.55) if s > 0 else s * (ww / 2 + 0.55) - 1.7), (s * (ww / 2 + 0.55) + 1.7 if s > 0 else s * (ww / 2 + 0.55)), yw - 0.75, yw - 0.4, zw0 - 0.2, zw1 + 0.2, "shutter blue")
    # chimney through the ridge, rear third
    cy = D / 2 - 5.2
    cx = 0.0
    zb = zr - 3.4
    top = zr + 8.0
    stone.box(cx - 2.9, cx + 2.9, cy - 2.45, cy + 2.45, zb, zr + 1.0, "stone", skip=("-z",))
    stone.box(cx - 2.6, cx + 2.6, cy - 2.2, cy + 2.2, zr + 1.0, top - 2.6, "stone", skip=())
    stone.box(cx - 3.15, cx + 3.15, cy - 2.7, cy + 2.7, top - 2.6, top - 1.5, "stone dark")
    stone.box(cx - 2.4, cx + 2.4, cy - 2.0, cy + 2.0, top - 1.5, top - 0.7, "stone")
    for dx_ in (-1.0, 1.0):
        stone.lathe([(0, top - 0.7), (0.95, top - 0.7), (0.8, top + 0.2), (0.95, top + 1.0), (0.65, top + 1.5), (0, top + 1.5)], 8, "roof red", WHITE, Tr(cx + dx_ * 1.15, cy, 0))
    # collision: the roof prism as a hull
    pts = [(-xe, y0, ze), (xe, y0, ze), (0, y0, zr + 0.6), (-xe, y1, ze), (xe, y1, ze), (0, y1, zr + 0.6)]
    return tiles + [fr, stone], dict(hull=("roof", pts), col=[], waive="min Z", col_note="one convex hull of the roof prism; chimney pots do not collide")


# ================================================================ registry
KIT = {}


def reg(asset_id, desc, pivot, group, fn, tags=()):
    KIT[asset_id] = (desc, fn, pivot, group, tuple(tags))


FOOT = "middle of the footprint, ground z = 0, front (street side, door) at -Y (glTF +Z)"
for k, w in (("s", 16), ("m", 22), ("l", 28)):
    reg(f"env-townkit-house-ground-{k}", f"Enterable ground storey {w} studs wide: stone plinth, half-timbered walls, door 9 x 12, windows with shutters, hollow with floor and beams; one collision box per wall",
        FOOT, "house", (lambda k=k: make_ground(k)), ("house", "enterable"))


for k, w in (("s", 16), ("m", 22), ("l", 28)):
    reg(f"env-townkit-house-upper-{k}", f"Jettied upper storey {w} studs wide on the ground storey: 2.6 studs front overhang with joist ends and bressummer, half-timbered walls, windows with shutters and flower boxes; sealed",
        "middle of the ground footprint, z = 0 is the ground: place at the same x/y as the ground storey, the module itself starts at z = 13", "house", (lambda k=k: make_upper(k)), ("house",))
    reg(f"env-townkit-house-roof-{k}", f"Steep gable roof for the {w}-stud house, gable to the street: red tiles in rows, carved barge boards, framed gables with attic window, ridge cap, stone chimney with two pots",
        "middle of the ground footprint, z = 0 is the ground: same x/y as the ground storey, the module starts at z = 24", "house", (lambda k=k: make_roof(k)), ("house", "roof"))


import town_kit_pier as PR  # noqa: E402
import town_kit_square as SQ  # noqa: E402

for _m in SQ.MODULES + PR.MODULES:
    reg(*_m)


def build(asset_id, replace):
    desc, fn, pivot, group, tags = KIT[asset_id]
    parts, info = fn()
    parts = [p for p in parts if p.faces]
    total = sum(p.tris() for p in parts)
    title = asset_id.replace("env-", "").replace("-", " ").title()
    b = L.Build(asset_id, title, max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "greenvale", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "town kit",
                       "eldoria_waive": info.get("waive", "")})
    occ = occluder_of(parts)
    for p in parts:
        o = p.emit(b.a, occ)
        b.module(p.name, [o], (0, 0, 0), (1, 1, 1), "glow" if p.glow else group)
    for name, a, c in info.get("col", []):
        b.col_box(f"{name}", [v * S for v in a], [v * S for v in c], parts[0].name)
    if info.get("hull"):
        b.col_hull(info["hull"][0], [Vector(q) * S for q in info["hull"][1]], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                 notes="Visual shell of the town kit; the collision proxies are one box per wall, see docs/TOWN-KIT.md.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{asset_id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = {
        "convention": "docs/TRIM-SHEET-CONVENTION.md",
        "sheet": "greenvale-trim (exterior sheet, uploaded: assets/studio/trim-sheet-ids.json 'Greenvale | trim sheet')",
        "files": [f"assets/textures/greenvale/greenvale-trim-{k}.png" for k in ("albedo", "normal", "roughness")],
        "cells": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "uv": "planar UVs inside one cell core per face (grain along beams), one random window per face, 16-stud period",
        "vertexColour": "Col: ambient occlusion x tint; whether Studio applies it is unverified",
        "glowMeshes": [p.name for p in parts if p.glow],
        "studioStatus": "not uploaded",
    }
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; general medieval-town genre only, no copied design)"
    spec["collision"]["note"] = info.get("col_note", "one box per wall, doorway left open (9 x 12 studs); shutters, flowers, lattice and banners never collide")
    if info.get("door"):
        spec["doorway"] = {"centreX": info["door"][0], "widthStuds": info["door"][1], "heightStuds": info["door"][2], "r15Clearance": "8 x 11 studs required"}
    if info.get("snaps"):
        spec["snapPoints"] = info["snaps"]
    spec["group"] = group
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], total


def sidecar(asset_id):
    desc, _fn, pivot, group, tags = KIT[asset_id]
    path = L.REPO / "assets/catalog/models" / f"{asset_id}.json"
    if path.exists():
        return
    cat = "structure" if group in ("house", "tower", "pier", "wall", "paving") else "prop"
    data = {"id": asset_id, "summary": desc + ".", "category": cat, "realms": ["human"],
            "tags": sorted({"townkit", "kit", "modular", group, *tags}), "ids": [],
            "notes": f"Pivot: {pivot}. Plan and placement rules: docs/TOWN-KIT.md. Built only: not imported, uploaded or placed."}
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--list" in argv:
        print("\n".join(KIT))
        return
    ids = list(KIT)
    if "--only" in argv:
        ids = argv[argv.index("--only") + 1].split(",")
    failed = []
    for i in ids:
        try:
            dims, tris = build(i, "--replace" in argv)
        except SystemExit as e:
            failed.append(f"{i}: {e}")
            continue
        sidecar(i)
        print("KIT", i, tris, dims)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
