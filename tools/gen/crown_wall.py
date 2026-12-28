"""Crown castle wall kit (env-crownwall-*): crenellated wall, corner, double-cell gate, stair and a stackable square tower (base, mid, crown, roof) on
a 16 stud grid. Same flat-colour toy style as the Crown townhouse and watchtower. Plan, collision and composition rules: crown_wall_layout.py
(single source) and docs/CROWN-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_wall.py -- [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>              (export GLB with COLOR_0, validate, four renders)
  py -I tools/gen/crown_wall_layout.py --write    (tools/studio/crown_wall_data.luau)

Geometry only from code. Studs, z up, front (outside) = -Y, origin = centre of the occupied cells (tower segments: top of their own floor slab).
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

import bpy  # noqa: F401
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gv_lib as L  # noqa: E402
from elf_kit_geo import occluder_of  # noqa: E402

import crown_wall_layout as LY  # noqa: E402
from crown_kit import _arch_block  # noqa: E402
from crown_kit_geo import CP, WHITE, S, Tr, V, X, Y, Z, Rz, cbeam, cbox, cbox_y, cpost, lion_banner, tile_slab  # noqa: E402
from crown_tower import split, subtract  # noqa: E402

GEN = "tools/gen/crown_wall.py"
W, HC, LN, TOP = LY.WALL_H, LY.HC, LY.LANE, LY.WALK
H, I = LY.HALF, LY.IN
ROW = LY.SEG / 6
STONES = ("stone light",) * 7 + ("stone",) * 4 + ("stone dark",)          # calmer mix than the watchtower: long walls
FACE = {"front": Tr(0, 0, 0), "right": Rz(90), "back": Rz(180), "left": Rz(-90)}        # local frame of a side: x along it, -y outwards


def gray(rng, a=0.88, b=1.08):
    t = rng.uniform(a, b)
    return (t, t, t)


def ashlar(p, u0, u1, yo, yi, rng, cuts=(), rows=6, z0=0.0, h=ROW, inset=None, cells=STONES):
    """Courses of large facing stones on the plane y = yo (outside -y), back at yi. cuts: (u0, u1, z0, z1). inset: every other row starts that much later
    at both ends (tower corners, where the neighbouring face reaches through); a number is the parity of the first full row."""
    d = yi - yo
    for r in range(rows):
        za, zb = z0 + r * h, z0 + (r + 1) * h
        a0, a1 = (u0, u1) if inset is None or r % 2 == inset else (u0 + d, u1 - d)
        for a, b in subtract((a0, a1), [(c[0], c[1]) for c in cuts if c[2] < zb - 0.05 and c[3] > za + 0.05]):
            for xa, xb in split(a, b, rng):
                cbox(p, xa + 0.05, xb - 0.05, yo, yi, za + 0.04, zb - 0.04, rng.choice(cells), 0.3, gray(rng))


def arc_pts(uc, w, side, rise, n=10):
    R = (w * w / 4 + rise * rise) / (2 * rise)
    zc = side + rise - R
    a0, a1 = math.atan2(side - zc, -w / 2), math.atan2(side - zc, w / 2)
    return [(uc + R * math.cos(a0 + (a1 - a0) * i / n), zc + R * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)], R, zc, a0, a1


def arch_fill(p, uc, w, side, rise, ztop, yo, yi, cell="stone", border=1.05):
    """Solid between an arch and the height ztop (rectangular block with the arch cut out), plus `border` beside the opening above the springing."""
    pts = arc_pts(uc, w, side, rise)[0]
    for (xa, za), (xb, zb) in zip(pts, pts[1:]):
        p.extrude([(xa, za), (xb, zb), (xb, ztop), (xa, ztop)], yo, yi, cell)
    for sx in (-1, 1):
        a, b = sorted((uc + sx * w / 2, uc + sx * (w / 2 + border)))
        p.box(a, b, yo, yi, side, ztop, cell)


def arch_ring(p, uc, w, side, rise, z0, yo, yi, rng, t=1.05, n=9):
    """Voussoirs and stacked jamb stones around an arched opening."""
    _pts, R, zc, a0, a1 = arc_pts(uc, w, side, rise)
    for i in range(n):
        t0, t1 = a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1) / n
        q = [V((uc + r * math.cos(k), 0, zc + r * math.sin(k))) for r, k in ((R - 0.05, t0), (R + t, t0), (R + t, t1), (R - 0.05, t1))]
        _arch_block(p, *q, yo, yi, gray(rng, 0.96, 1.08), "stone" if i % 2 else "stone light")
    k = max(3, round((side - z0) / 2.1))
    for sx in (-1, 1):
        a, b = sorted((uc + sx * w / 2, uc + sx * (w / 2 + t)))
        for j in range(k):
            za, zb = z0 + (side - z0) * j / k, z0 + (side - z0) * (j + 1) / k
            cbox(p, a + 0.02, b - 0.02, yo, yi, za + 0.03, zb - 0.03, "stone light" if (j + (sx > 0)) % 2 else "stone", 0.2, gray(rng, 0.92, 1.08))


def slit(p, u, z0, z1, yo):
    cbox(p, u - 1.0, u + 1.0, yo - 0.12, yo + 0.4, z0 - 0.7, z1 + 0.7, "stone light", 0.2)
    p.box(u - 0.4, u + 0.4, yo - 0.32, yo + 0.3, z0, z1, "iron")


def banner(p, u, y, w, h, point, top, k, off):
    with p.at(Tr(u, y, 0) @ Rz(180)):
        lion_banner(p, w, h, point, top, zc_off=off, lion_k=k)


# ================================================================ straight strips
def battlement(p, u0, u1, centres, rng, z=TOP, yo=-W, yi=-LN, back=False, merlons=True):
    """Parapet blocks from u0 to u1 with merlons (front) or a low capped rail (rear); local frame, outside -y."""
    h = LY.PAR_BACK_H if back else LY.PAR_H
    p.box(u0 + 0.02, u1 - 0.02, yo + 0.25, yi - 0.25, z, z + h - 0.5, "stone dark", skip=("-z",))       # backing: no daylight through the joints
    for a, b in split(u0, u1, rng):
        cbox(p, a + 0.05, b - 0.05, yo, yi, z, z + h - (0.45 if back else 0.0), rng.choice(STONES), 0.25, gray(rng))
    if back:
        cbox(p, u0, u1, yo - 0.12, yi + 0.12, z + h - 0.45, z + h, "stone light", 0.16, gray(rng, 0.98, 1.05))
        return
    for c in centres:
        a, b = c - LY.MERLON_W / 2, c + LY.MERLON_W / 2
        cbox(p, a, b, yo - 0.05, yi + 0.05, z + h, z + LY.MERLON_H - 0.5, rng.choice(STONES), 0.25, gray(rng))
        cbox(p, a - 0.12, b + 0.12, yo - 0.18, yi + 0.12, z + LY.MERLON_H - 0.5, z + LY.MERLON_H, "stone light", 0.2, gray(rng, 1.0, 1.08))


def band(p, u0, u1, yo, yi, rng, z0=TOP - 0.85, z1=TOP - 0.05):
    for a, b in split(u0, u1, rng):
        cbox(p, a + 0.04, b - 0.04, yo, yi, z0, z1, "stone light", 0.22, gray(rng, 0.96, 1.06))


def paving(p, x0, x1, y0, y1, rng):
    nx, ny = max(1, round((x1 - x0) / 3.2)), max(1, round((y1 - y0) / 3.0))
    for j in range(ny):
        for i in range(nx):
            a, b, c, d = x0 + (x1 - x0) * i / nx, x0 + (x1 - x0) * (i + 1) / nx, y0 + (y1 - y0) * j / ny, y0 + (y1 - y0) * (j + 1) / ny
            p.box(a + 0.05, b - 0.05, c + 0.05, d - 0.05, TOP - 0.3, TOP, "stone" if (i + j) % 2 else "stone light", gray(rng, 0.9, 1.02), skip=("-z",))


def plinth(p, u0, u1, yo, yi, rng, h=2.2):
    for a, b in split(u0, u1, rng):
        cbox(p, a + 0.04, b - 0.04, yo, yi, 0.0, h, "stone dark" if rng.random() < 0.6 else "stone", 0.4, gray(rng, 0.92, 1.1))


def strip(stones, top, length, yc, rng, front_cuts=(), back_cuts=(), gap=None, plinth_cuts=None, back_plinth=True):
    h = length / 2
    pc = front_cuts if plinth_cuts is None else plinth_cuts
    with stones.at(Tr(0, yc, 0)), top.at(Tr(0, yc, 0)):
        ashlar(stones, -h, h, -W, -W + 0.8, rng, front_cuts)
        for a, b in subtract((-h, h), [(c[0], c[1]) for c in pc]):
            plinth(stones, a, b, -W - 0.4, -W + 0.5, rng)
        band(top, -h, h, -W - 0.3, -W + 0.4, rng)
        battlement(top, -h, h, LY.merlon_centres(length), rng)
        paving(top, -h, h, -LN, LN, rng)
        with stones.at(FACE["back"]), top.at(FACE["back"]):
            ashlar(stones, -h, h, -W, -W + 0.8, rng, back_cuts)
            if back_plinth:
                for a, b in subtract((-h, h), [(c[0], c[1]) for c in back_cuts]):
                    plinth(stones, a, b, -W - 0.4, -W + 0.5, rng)
            for a, b in subtract((-h, h), [gap] if gap else []):
                band(top, a, b, -W - 0.3, -W + 0.4, rng)
                battlement(top, a, b, (), rng, back=True)
        if gap:
            paving(top, gap[0], gap[1], LN, W, rng)


def make_wall():
    rng = random.Random(3)
    core, st, top = CP("core", seed=1), CP("stones", seed=2), CP("battlement", seed=3)
    core.box(-HC, HC, -W + 0.6, W - 0.6, 0.0, TOP - 0.3, "stone dark")
    strip(st, top, LY.CELL, 0.0, rng)
    slit(st, 0.0, 6.6, 10.4, -W)
    return [core, st, top], "body, front parapet with three merlons and a low rear parapet; facing stones never collide"


def make_corner():
    rng = random.Random(5)
    core, st, top = CP("core", seed=5), CP("stones", seed=6), CP("battlement", seed=7)
    c = 0.6
    core.box(-HC, W - c, -W + c, W - c, 0.0, TOP - 0.3, "stone dark")
    core.box(-W + c, W - c, W - c, HC, 0.0, TOP - 0.3, "stone dark")
    p, hm = LY.MERLON_P, LY.MERLON_W / 2
    ashlar(st, -HC, W, -W, -W + 0.8, rng, inset=None)
    plinth(st, -HC, W + 0.4, -W - 0.4, -W + 0.5, rng)
    band(top, -HC, W + 0.3, -W - 0.3, -W + 0.4, rng)
    battlement(top, -HC, W, (-p, 0.0, W - hm), rng)
    with st.at(FACE["right"]), top.at(FACE["right"]):                 # local x = y of the module
        ashlar(st, -W + 0.8, HC, -W, -W + 0.8, rng)
        plinth(st, -W + 0.5, HC, -W - 0.4, -W + 0.5, rng)
        band(top, -W + 0.4, HC, -W - 0.3, -W + 0.4, rng)
        battlement(top, -LN, HC, (0.0, p), rng)
        cbox(top, -LN, -W + LY.MERLON_W, -W - 0.05, -LN + 0.05, TOP + LY.PAR_H, TOP + LY.MERLON_H - 0.5, "stone", 0.25)
        cbox(top, -LN, -W + LY.MERLON_W + 0.12, -W - 0.18, -LN + 0.12, TOP + LY.MERLON_H - 0.5, TOP + LY.MERLON_H, "stone light", 0.2)
    with st.at(FACE["back"]), top.at(FACE["back"]):                   # inner angle: x -8..-6 at y = 6
        ashlar(st, W, HC, -W, -W + 0.8, rng)
        plinth(st, W, HC, -W - 0.4, -W + 0.5, rng)
        battlement(top, LN, HC, (), rng, back=True)
    with st.at(FACE["left"]), top.at(FACE["left"]):                   # inner angle: x = -6, y 6..8
        ashlar(st, -HC, -W, -W, -W + 0.8, rng)
        plinth(st, -HC, -W, -W - 0.4, -W + 0.5, rng)
        battlement(top, -HC, -W, (), rng, back=True)
    paving(top, -HC, LN, -LN, LN, rng)
    paving(top, -LN, LN, LN, HC, rng)
    return [core, st, top], "two body boxes (the walkway turns from -X to +Y), outer parapet with merlons on -Y and +X, low inner parapets"


def brazier(p, fire, x, y):
    with p.at(Tr(x, y, 0)), fire.at(Tr(x, y, 0)):
        cbox(p, -1.3, 1.3, -1.3, 1.3, 0.0, 0.8, "stone dark", 0.25)
        cbox(p, -0.9, 0.9, -0.9, 0.9, 0.8, 3.6, "stone", 0.25)
        cbox(p, -1.2, 1.2, -1.2, 1.2, 3.6, 4.2, "stone light", 0.2)
        p.lathe([(0, 0), (0.7, 0), (1.55, 0.9), (1.7, 1.6), (1.35, 1.6), (1.2, 1.1), (0, 0.9)], 10, "iron", WHITE, Tr(0, 0, 4.2))
        for k in range(4):
            with p.at(Rz(90 * k + 45)):
                p.box(1.45, 1.75, -0.18, 0.18, 5.2, 6.3, "iron")
        for dx, dy, r, h, cell in ((0, 0, 1.1, 2.9, "flower orange"), (0.45, 0.3, 0.6, 2.0, "flower yellow"), (-0.45, -0.2, 0.65, 2.2, "flower yellow")):
            fire.lathe([(0, 0), (r * 0.85, 0.1), (r, 0.6), (r * 0.55, h * 0.55), (r * 0.2, h * 0.85), (0, h)], 7, cell, WHITE, Tr(dx, dy, 5.3))


def make_gate():
    rng = random.Random(9)
    ga = LY.GATE
    hw, L2 = ga["w"] / 2, LY.CELL
    core, arch = CP("core", seed=9), CP("arch", seed=10)
    st, top = CP("stones", seed=11), CP("battlement", seed=12)
    iron, br, fire, ban = CP("portcullis", seed=13), CP("braziers", seed=14), CP("brazier-fire", glow="orange", seed=15), CP("banners", seed=16)
    c = 0.6
    for sx in (-1, 1):                                                # piers with banded passage walls
        for r in range(6):
            a, b = sorted((sx * hw, sx * L2))
            core.box(a, b, -W + c, W - c, r * ROW, min((r + 1) * ROW, TOP - 0.3), "stone" if r % 2 else "stone light", (0.93, 0.93, 0.93), skip=("+z", "-z"))
    arch_fill(core, 0.0, ga["w"], ga["side"], ga["rise"], TOP - 0.3, -W + 0.1, W - 0.1, "stone", border=1.35)
    cut = [(-hw - 1.3, hw + 1.3, 0.0, 16.0)]
    strip(st, top, 2 * L2, 0.0, rng, cut, cut)
    for side in ("front", "back"):
        with arch.at(FACE[side]):
            arch_ring(arch, 0.0, ga["w"], ga["side"], ga["rise"], 0.0, -W - 0.55, -W + 0.9, rng, t=1.35, n=11)
            cbox(arch, -0.95, 0.95, -W - 0.8, -W + 0.6, ga["clear"] + 0.02, ga["clear"] + 1.75, "stone light", 0.2)
    # portcullis: visual only (no collision box). A lattice hangs in the arch like the sheet: teeth tips at tooth_z (9), two cross bars, bars up into the arch crown
    R_pts = arc_pts(0.0, ga["w"], ga["side"], ga["rise"], 24)[0]

    def arch_z(x):
        return next(za + (zb - za) * (x - xa) / (xb - xa) for (xa, za), (xb, zb) in zip(R_pts, R_pts[1:]) if xa <= x <= xb)

    _p, Rr, zc, _a0, _a1 = arc_pts(0.0, ga["w"], ga["side"], ga["rise"])

    def arch_half(z):
        return hw if z <= ga["side"] else math.sqrt(max(0.0, Rr * Rr - (z - zc) ** 2))
    yp, tz = -W + 2.0, ga["tooth_z"]
    for i in range(9):
        x = -5.2 + 1.3 * i
        cpost(iron, x, yp, tz + 0.75, arch_z(x) + 0.15, 0.55, 0.55, "iron", 0.1)
        iron.lathe([(0, 0), (0.4, 0.75), (0, 0.75)], 4, "iron", WHITE, Tr(x, yp, tz) @ Rz(45))
    for zb in (tz + 0.95, tz + 3.3):
        hw2 = min(5.6, arch_half(zb + 0.4) - 0.2)
        cbox(iron, -hw2, hw2, yp - 0.3, yp + 0.3, zb, zb + 0.4, "iron", 0.1)
    for x, y in LY.BRAZIERS:
        brazier(br, fire, x, y)
    b = LY.GATE_BANNER
    for sx in (-1, 1):
        banner(ban, sx * b["x"], -W - 0.12, b["w"], b["h"], b["point"], b["top"], 0.92, 3.7)
    return [core, arch, st, top, iron, br, fire, ban], ("two piers, deck slab z 14..16 over the 12 wide passage (free to z 14), parapets and merlons; portcullis lattice (visual only, tips z 9), braziers and banners never collide")


def make_stair():
    rng = random.Random(17)
    core, st, top, steps = CP("core", seed=17), CP("stones", seed=18), CP("battlement", seed=19), CP("steps", seed=20)
    yc, r = LY.STAIR_Y, LY.RAMP
    core.box(-HC, HC, yc - W + 0.6, yc + W - 0.6, 0.0, TOP - 0.3, "stone dark")
    hw = r["half"]
    strip(st, top, LY.CELL, yc, rng, back_cuts=[(-hw, hw, 0.0, TOP)], gap=(-hw, hw))
    slit(st, 0.0, 6.6, 10.4, yc - W)
    n, run = r["steps"], r["y1"] - r["y0"]
    for k in range(1, n + 1):                                         # tread k is centred on the ramp collider: +-half a riser
        ztop = (k - 0.5) * TOP / n
        ya, yb = r["y1"] - run * k / n, r["y1"] - run * (k - 1) / n
        m = -hw + 2 * hw * rng.uniform(0.35, 0.65)
        for a, b in ((-hw, m), (m, hw)):
            cbox(steps, a + 0.03, b - 0.03, ya - 0.3, yb, max(0.0, ztop - 1.5), ztop, "stone light" if k % 2 else "stone", 0.14, gray(rng, 0.96, 1.08))
    for sx in (-1, 1):                                                # stepped side walls: courses that end where the ramp passes them
        xa, xb = sorted((sx * hw, sx * (hw + 1.0)))
        for q in range(6):
            zt = (q + 1) * ROW
            ye = min(r["y1"], r["y1"] - run * (zt - 1.0) / TOP)
            for a, b in split(r["y0"], ye, rng):
                cbox_y(steps, xa, xb, a + 0.04, b - 0.04, q * ROW + 0.03, zt - 0.03, rng.choice(STONES), 0.25, gray(rng))
        cbox(steps, xa - 0.25, xb + 0.25, r["y0"] - 0.1, r["y0"] + 1.5, TOP - 0.4, TOP + 2.4, "stone light", 0.25)        # newel blocks at the top
    return [core, st, top, steps], "wall body with an open rear parapet, a 41.6 degree ramp under the treads (foot at the ground, top at the walkway), two low curbs and support boxes below the ramp"


# ================================================================ tower
def tower_ring(core, stones, rng, side, op=None, cuts=()):
    """One side of a tower storey in its local frame. op: arched opening dict(u0, u1, side, rise, z0)."""
    yo, yc = -H, -H + 0.6
    full = side in ("front", "back")
    half = H - 0.6 if full else I
    cut = list(cuts)
    segs, ztop = [(-half, half)], 0.0
    if op:
        ztop = 5 * ROW
        cut.append((op["u0"] - 1.05, op["u1"] + 1.05, 0.0, ztop))
        segs = [(-half, op["u0"]), (op["u1"], half)]
        w, uc = op["u1"] - op["u0"], (op["u0"] + op["u1"]) / 2
        arch_fill(core, uc, w, op["side"], op["rise"], ztop, yo + 0.08, -I)
        arch_ring(stones, uc, w, op["side"], op["rise"], op["z0"], yo - 0.35, yo + 0.7, rng)
    for r in range(6):
        for a, b in (segs if r * ROW < ztop - 0.01 else [(-half, half)]):
            core.box(a, b, yc, -I, r * ROW, (r + 1) * ROW, "stone" if r % 2 else "stone light", (0.95, 0.95, 0.95), skip=() if r in (0, 5) else ("+z", "-z"))
    ashlar(stones, -H, H, yo, yc + 0.1, rng, cut, inset=0 if full else 1)


def ladder(p, z0, z1):
    y = I - 0.45
    for sx in (-1, 1):
        cpost(p, sx * 1.0, y, z0, z1, 0.45, 0.45, "oak dark", 0.1)
    z = z0 + 0.9
    while z < z1 - 0.2:
        p.box(-1.0, 1.0, y - 0.2, y + 0.2, z - 0.2, z + 0.2, "oak")
        z += 1.6


def floor_slab(p, rng):
    """Planks of a storey slab (top z = 0) with the hatch open."""
    ha = LY.HATCH
    ys = [-I + (ha["y0"] + I) * k / 6 for k in range(7)] + [ha["y0"] + (I - ha["y0"]) * k / 3 for k in range(1, 4)]
    for ya, yb in zip(ys, ys[1:]):
        for a, b in ([(-I, I)] if yb <= ha["y0"] + 1e-6 else [(-I, ha["x0"]), (ha["x1"], I)]):
            t = rng.uniform(0.88, 1.08)
            p.box(a + 0.02, b - 0.02, ya + 0.04, yb - 0.04, -0.55, 0.0, "plank", (t, t * 0.97, t * 0.93))
    for x in (-4.6, 4.6):
        p.box(x - 0.45, x + 0.45, -I, I, -LY.SLAB_T, -0.55, "oak dark")
    p.box(ha["x0"] - 0.5, ha["x0"], ha["y0"], I, -LY.SLAB_T, -0.02, "oak dark")
    p.box(ha["x1"], ha["x1"] + 0.5, ha["y0"], I, -LY.SLAB_T, -0.02, "oak dark")
    p.box(ha["x0"] - 0.5, ha["x1"] + 0.5, ha["y0"] - 0.5, ha["y0"], -LY.SLAB_T, -0.02, "oak dark")


def make_base():
    rng = random.Random(23)
    core, foot, inn, lad = CP("core", seed=23), CP("footing", seed=26), CP("floor", seed=27), CP("ladder", seed=28)
    st = {"front": CP("stones-front-back", seed=24), "left": CP("stones-sides", seed=25)}
    st["back"], st["right"] = st["front"], st["left"]
    d = LY.DOOR
    dw = d["w"] / 2
    for side in ("front", "back", "left", "right"):
        p = st[side]
        with core.at(FACE[side]), p.at(FACE[side]), foot.at(FACE[side]):
            tower_ring(core, p, rng, side, dict(u0=-dw, u1=dw, side=d["side"], rise=d["rise"], z0=LY.FLOOR) if side == "front" else None)
            band(p, -H - (0.3 if side in ("front", "back") else -0.4), H + (0.3 if side in ("front", "back") else -0.4), -H - 0.3, -H + 0.4, rng, LY.SEG - 0.85, LY.SEG - 0.1)
            for a, b in ([(-H - 0.7, -dw - 1.1), (dw + 1.1, H + 0.7)] if side == "front" else [(-H - 0.7, H + 0.7)] if side == "back" else [(-H + 0.4, H - 0.4)]):
                plinth(foot, a, b, -H - 0.7, -H + 0.4, rng, 2.9)
            if side == "back":
                slit(p, 0.0, 6.6, 10.6, -H)
            if side == "front":
                cbox(foot, -dw - 1.0, dw + 1.0, -H - 0.9, -I, 0.0, LY.FLOOR - 0.02, "stone light", 0.1)
    n = 9
    for k in range(n):
        a, b = -I + 2 * I * k / n, -I + 2 * I * (k + 1) / n
        t = rng.uniform(0.9, 1.06)
        inn.box(a + 0.03, b - 0.03, -I, I, 0.0, LY.FLOOR, "floor", (t, t, t), skip=("-z",))
    ladder(lad, LY.FLOOR, LY.SEG + 0.5)
    return [core, st["front"], st["left"], foot, inn, lad], ("House boxes: one 'floor', the four sides named wall* (front in two pieces), lintel, 'nocontainer_ladder' marker without collision; the TrussPart is in the data file")


def make_mid():
    rng = random.Random(31)
    core, slab, lad, ban = CP("core", seed=31), CP("slab", seed=34), CP("ladder", seed=35), CP("banners", seed=36)
    plugs, glow, st = CP("doorway-plugs", seed=37), CP("doorway-plug-windows", glow="amber", seed=38), {"front": CP("stones-front-back", seed=32), "left": CP("stones-sides", seed=33)}
    st["back"], st["right"] = st["front"], st["left"]
    s = LY.SIDE_DOOR
    for side in ("front", "back", "left", "right"):
        p = st[side]
        fb = side in ("front", "back")
        op = None if fb else dict(u0=s["y0"] if side == "right" else -s["y1"], u1=s["y1"] if side == "right" else -s["y0"], side=s["side"], rise=s["rise"], z0=0.0)
        with core.at(FACE[side]), p.at(FACE[side]), plugs.at(FACE[side]), glow.at(FACE[side]), ban.at(FACE[side]):
            tower_ring(core, p, rng, side, op)
            e = 0.3 if fb else -0.4
            band(p, -H - e, H + e, -H - 0.3, -H + 0.4, rng, LY.SEG - 0.85, LY.SEG - 0.1)
            if fb:
                banner(ban, 0.0, -H - 0.12, 6.6, 11.6, 2.8, 14.2, 1.22, 4.9)
                continue
            u0, u1 = op["u0"], op["u1"]
            uc = (u0 + u1) / 2
            ashlar(plugs, u0 + 0.03, u1 - 0.03, -H + 0.35, -I - 0.1, rng, [(uc - 1.5, uc + 1.5, 3.6, 8.6)], rows=5, h=s["side"] / 5)
            plugs.extrude(arc_pts(uc, u1 - u0 - 0.06, s["side"], s["rise"] - 0.03)[0], -H + 0.35, -I - 0.1, "stone")
            z0, z1, y0, y1 = 4.2, 8.3, -H + 0.1, -I - 0.02
            for a, b, c, dd in ((u0 + 0.03, uc - 1.25, 0.0, s["side"]), (uc + 1.25, u1 - 0.03, 0.0, s["side"]), (uc - 1.25, uc + 1.25, 0.0, z0), (uc - 1.25, uc + 1.25, z1, s["side"])):
                plugs.box(a, b, -H + 0.5, -I - 0.05, c, dd, "stone")              # wall around the window, the facing stones stand in front of it
            for a, b, c, dd in ((uc - 1.9, uc - 1.25, 3.7, 8.9), (uc + 1.25, uc + 1.9, 3.7, 8.9), (uc - 1.9, uc + 1.9, 8.3, 9.0), (uc - 2.2, uc + 2.2, 3.4, 4.2), (uc - 0.12, uc + 0.12, z0, z1), (uc - 1.25, uc + 1.25, 6.1, 6.35)):
                plugs.box(a, b, y0, y1, c, dd, "oak dark")
            for y, o in ((-H + 0.4, -Y), (-I - 0.15, Y)):
                glow.poly([V((uc - 1.25, y, z0)), V((uc + 1.25, y, z0)), V((uc + 1.25, y, z1)), V((uc - 1.25, y, z1))], "sky", o)
    floor_slab(slab, rng)
    ladder(lad, 0.5, LY.SEG + 0.5)
    return [core, st["front"], st["left"], slab, lad, ban, plugs, glow], ("floor slab with hatch, ring walls with a 6 x 12 doorway on both sides at the walkway; the proxies are those of the FIRST mid: upper mids add plugBoxes and keep the "
                                                                           "meshes doorway-plugs / doorway-plug-windows (tools/studio/crown_wall_data.luau)")


def make_crown():
    rng = random.Random(41)
    st, par, tim, pl, glow, slab = CP("corbels", seed=41), CP("parapet", seed=42), CP("timber", seed=43), CP("frieze", seed=44), CP("windows", glow="amber", seed=45), CP("slab", seed=46)
    c = LY.CROWN
    C, t, q, pw = c["half"], c["t"], c["post"], c["post_w"] / 2
    for i, side in enumerate(("front", "right", "back", "left")):
        with st.at(FACE[side]), par.at(FACE[side]), tim.at(FACE[side]), pl.at(FACE[side]), glow.at(FACE[side]):
            for k in range(5):                                        # stepped corbels under the overhanging ring
                u = -7.2 + 3.6 * k
                cbox_y(st, u - 0.75, u + 0.75, -C + 0.1, -H + 0.2, -1.9, -0.7, "stone", 0.25, gray(rng))
                cbox_y(st, u - 0.6, u + 0.6, -H - 0.8, -H + 0.2, -3.0, -1.9, "stone dark", 0.25, gray(rng))
            full = i % 2 == 0
            for a, b in split(-C, C - t, rng):          # pinwheel: every side starts at its left corner and stops before the next one
                cbox(st, a + 0.04, b - 0.04, -C - 0.05, -C + t, -0.75, 0.0, "stone light", 0.2, gray(rng, 0.95, 1.05))
            fl = C - t if full else H                                 # strip between parapet and wall top
            st.box(-fl, fl, -C + t, -H + 0.02, -0.7, 0.0, "stone", (0.92, 0.92, 0.92))
            par.box(-C + 0.25, C - t, -C + 0.25, -C + t - 0.25, 0.0, c["rail"] - 0.4, "stone dark", skip=("-z",))
            for a, b in split(-C, C - t, rng):
                cbox(par, a + 0.04, b - 0.04, -C, -C + t, 0.0, c["rail"], rng.choice(STONES), 0.25, gray(rng))
            for k, (a, b) in enumerate(LY.crown_merlons()):
                a, b = (a, b) if full else (a + (t if k == 0 else 0.0), b - (t if k == 3 else 0.0))
                cbox(par, a, b, -C - 0.04, -C + t + 0.04, c["rail"], c["merlon"] - 0.5, rng.choice(STONES), 0.25, gray(rng))
                ea, eb = (0.1 if full or 0 < k else 0.0), (0.1 if full or k < 3 else 0.0)
                cbox(par, a - ea, b + eb, -C - 0.16, -C + t + 0.12, c["merlon"] - 0.5, c["merlon"], "stone light", 0.18, gray(rng, 1.0, 1.08))
            # timber lantern storey: posts, braces, plaster frieze with lit windows
            fz, zt = c["frieze"], LY.SEG
            cpost(tim, -q, -q, 0.0, zt + 0.12, 2 * pw, 2 * pw, "oak dark", 0.25)
            pl.box(-q, q, -q - 0.3, -q + 0.3, fz + 0.3, zt, "plaster")
            cbox(tim, -q - pw - 0.4, q + pw + 0.4, -q - 0.65, -q + 0.65, fz, fz + 0.95, "oak", 0.22)
            cbox(tim, -q - pw - 0.2, q + pw + 0.2, -q - 0.6, -q + 0.6, zt - 0.8, zt - 0.02, "oak", 0.2)
            for u in (-5.3, -3.0, 3.0, 5.3) if full else (-4.3, -2.0, 2.0, 4.3):
                tim.box(u - 0.28, u + 0.28, -q - 0.5, -q + 0.5, fz + 0.9, zt - 0.7, "oak dark")
            for u in (-4.15, 4.15) if full else (-3.15, 3.15):
                tim.box(u - 0.95, u + 0.95, -q - 0.46, -q + 0.46, fz + 2.1, fz + 2.3, "oak dark")
                for y, o in ((-q - 0.36, -Y), (-q + 0.36, Y)):
                    glow.poly([V((u - 0.85, y, fz + 0.95)), V((u + 0.85, y, fz + 0.95)), V((u + 0.85, y, zt - 0.8)), V((u - 0.85, y, zt - 0.8))], "sky", o)
            for sx in (-1, 1):
                cbeam(tim, V((sx * q, -q, fz - 3.2)), V((sx * (q - 3.0), -q, fz + 0.2)), 0.95, 0.95, "oak", 0.2, Y)
    floor_slab(slab, rng)
    return [st, par, tim, pl, glow, slab], "floor slab with hatch, overhanging ring, parapet 3 high with merlons to 5.6, four posts and the frieze above z 11.6; corbels and braces never collide"


def make_roof():
    rng = random.Random(51)
    tiles, trim, gold, ban = CP("tiles", seed=51), CP("trim", seed=52), CP("finial", seed=53), CP("banners", seed=54)
    E, ze, zp = LY.EAVE_HALF, LY.EAVE_Z, LY.PEAK_Z
    tt = 0.7
    zt = ze + (zp - ze) * (E - tt) / E
    n = V((0, -(zp - ze), E)).normalized()
    for k in range(4):
        with tiles.at(Rz(90 * k)), trim.at(Rz(90 * k)):
            tile_slab(tiles, V((-E, -E, ze)), V((E, -E, ze)), V((tt, -tt, zt)), V((-tt, -tt, zt)), 6, 6, n, rng, lip=0.75, under=False)
            cbeam(trim, V((-E - 0.2, -E - 0.05, ze - 0.05)), V((E + 0.2, -E - 0.05, ze - 0.05)), 1.0, 1.0, "oak dark", 0.24, n)
            trim.poly([V((-E + 0.2, -E + 0.1, ze - 0.1)), V((E - 0.2, -E + 0.1, ze - 0.1)), V((tt, -tt, zt - 0.2)), V((-tt, -tt, zt - 0.2))], "plank", -n)
            cbeam(trim, V((-E - 0.1, -E - 0.1, ze + 0.2)), V((-tt, -tt, zt + 0.35)), 1.2, 1.0, "roof blue dark", 0.3, Z)
    trim.box(-tt - 0.3, tt + 0.3, -tt - 0.3, tt + 0.3, zt - 0.1, zt + 0.5, "roof blue dark")
    gold.lathe([(0, 0), (1.3, 0), (1.3, 0.5), (0.55, 0.9), (0.55, 1.1), (1.1, 1.5), (1.25, 2.0), (1.0, 2.5), (0.4, 2.9), (0.3, 3.0), (0, 3.1)], 10, "gold", WHITE, Tr(0, 0, zt + 0.4))
    gold.lathe([(0, 0), (0.2, 0), (0.2, 5.6), (0, 5.6)], 6, "gold dark", WHITE, Tr(0, 0, zt + 3.3))
    gold.lathe([(0, 0), (0.35, 0.15), (0.4, 0.45), (0, 1.1)], 8, "gold", WHITE, Tr(0, 0, zt + 8.8))
    f0 = zt + 5.6
    ban.extrude([(0.2, f0), (0.2, f0 + 3.0), (6.4, f0 + 1.9), (4.9, f0 + 1.4), (6.0, f0 + 0.7)], -0.12, 0.12, "gold")                       # pennant with a gold hem
    ban.extrude([(0.25, f0 + 0.4), (0.25, f0 + 2.6), (5.0, f0 + 1.75), (4.2, f0 + 1.4), (4.8, f0 + 0.95)], -0.2, 0.2, "banner blue")
    for side in ("front", "back"):
        with ban.at(FACE[side]):
            banner(ban, 0.0, -E + 1.1, 4.4, 7.0, 1.7, -0.5, 0.85, 3.0)
            for u in (-1.7, 1.7):
                ban.box(u - 0.2, u + 0.2, -E + 0.9, -E + 1.3, -0.3, 1.6, "gold dark")                                      # straps up to the roof boards
    return [tiles, trim, gold, ban], "twelve tilted slabs (three per roof face) above the lantern storey; trim, finial, flag and banners never collide"


# ================================================================ registry
KIT = {
    "wall": (make_wall, "Crown castle wall, one 16 stud cell: light grey stone blocks, plinth, arrow slit, crenellated front parapet, 9 wide walkway at 16 studs, low rear parapet", ("wall", "battlement")),
    "corner": (make_corner, "Crown castle wall corner, one cell: turns the walkway by 90 degrees (from -X to +Y), outer sides -Y and +X with merlons", ("wall", "corner", "battlement")),
    "gate": (make_gate, "Crown castle gate, two cells (32 wide): arched passage 12 wide and 14 clear with a portcullis lattice hanging in the arch (visual only), walkway deck above, two lion banners, two lit braziers", ("wall", "gate", "battlement")),
    "stair": (make_stair, "Crown castle stair, wall cell plus stair cell behind it: twelve chunky stone steps from the courtyard up to the walkway at 16 studs", ("wall", "stairs", "battlement")),
    "tower-base": (make_base, "Crown castle tower base, one cell, 16 high: enterable 13 x 13 room, arched 9 x 12.2 doorway for the watchtower door, ladder to the walkway storey", ("tower", "enterable")),
    "tower-mid": (make_mid, "Crown castle tower middle, 16 high: floor with hatch, ladder, two large lion banners, side doorways for the walkway that are walled up with lit windows in upper storeys", ("tower", "window")),
    "tower-crown": (make_crown, "Crown castle tower crown, 16 high: overhanging crenellated lookout on corbels with a timber lantern storey, plaster frieze and lit windows", ("tower", "battlement")),
    "tower-roof": (make_roof, "Crown castle tower roof: steep blue pyramid roof with chunky tiles, gold finial, blue pennant and two hanging lion banners", ("tower", "roof")),
}


def pivot_text(name):
    if name in LY.TOWER and name != "tower-base":
        return "centre of the 16 x 16 cell, z = 0 is the top of the own floor slab (tower-roof: the top of the crown); stack at multiples of 16 studs with the yaw of the base"
    return {"gate": "centre of the two occupied cells (between them), ground z = 0", "stair": "centre of the two occupied cells (wall cell in front, stair cell behind), ground z = 0"}.get(
        name, "centre of the 16 x 16 cell, ground z = 0") + "; outside of the castle at -Y (glTF +Z)" + ("; the door is on this side" if name == "tower-base" else "")


def build(name, replace):
    fn, desc, _tags = KIT[name]
    aid = LY.PREFIX + name
    parts, note = fn()
    parts = [p for p in parts if p.faces]
    for p in parts:
        if p.tris() > 3000:
            raise SystemExit(f"{aid}: mesh {p.name} has {p.tris()} triangles (> 3000), split it")
    b = L.Build(aid, aid.replace("env-", "").replace("-", " ").title(), max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "crown wall", "eldoria_waive": "min Z"})
    occ = occluder_of(parts)
    for p in parts:
        b.module(p.name, [p.emit(b.a, occ)], (0, 0, 0), (1, 1, 1), "glow" if p.glow else "wall")
    mod = LY.modules()[name]
    for bx in mod["boxes"]:
        if bx.tilted:
            b.col_hull(bx.name, [Vector(q) * S for q in bx.corners()], parts[0].name)
        else:
            b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot_text(name), max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Grid, collision and composition rules: docs/CROWN-KIT.md (Castle walls), tools/studio/crown_wall_data.luau.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{aid}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = None
    spec["colour"] = {
        "method": "flat palette colour per face cell name in tools/gen/crown_kit_geo.py (PAL); vertex colour attribute Col = sRGB(colour x simple AO x tint), exported as COLOR_0",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [p.name for p in parts if p.glow], "palette": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "studioStatus": "not uploaded; vertex colours were confirmed in Studio for the sibling townhouse kit only (MeshPart.Color must be white)",
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the design sheet was used as private style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = note
    spec["group"] = "castle"
    spec["collisionData"] = "tools/studio/crown_wall_data.luau (generated by tools/gen/crown_wall_layout.py)"
    spec["grid"] = {"cellStuds": LY.CELL, "storeyStuds": LY.SEG, "walkwayStuds": LY.WALK, "cells": [list(c) for c in mod["cells"]], "yaw": "multiples of 90 degrees"}
    if name == "tower-base":
        d = LY.DOOR
        spec["doorway"] = {"widthStuds": d["w"], "clearHeightStuds": round(LY.DOOR_ZTOP - LY.FLOOR, 2), "doorAsset": LY.DOOR_ASSET, "mountAt": [d["hinge_x"], d["mount_y"], LY.FLOOR], "swing": "OUTWARD (hingeSign -1)"}
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], [(p.name, p.tris()) for p in parts]


def sidecar(name):
    """Create the catalog sidecar once; existing ones are edited by hand."""
    aid = LY.PREFIX + name
    path = L.REPO / "assets/catalog/models" / f"{aid}.json"
    if path.exists():
        return
    data = {"id": aid, "summary": KIT[name][1] + ".", "category": "structure", "realms": ["human"], "tags": sorted({"castle", "crown", "kit", "modular", *KIT[name][2]}), "ids": [],
            "notes": f"Pivot: {pivot_text(name)}. Grid, collision data and composition rules: docs/CROWN-KIT.md (Castle walls), tools/studio/crown_wall_data.luau. "
                     "Not uploaded, not placed, not tested in Studio."}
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
