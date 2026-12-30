"""Crown castle wall kit (env-crownwall-*): crenellated wall, corner, double-cell gate, stair and stackable towers, square and round (base, mid, crown, roof), and a
2 x 2 cell keep, on a 16 stud grid. Same flat-colour toy style as the Crown townhouse and watchtower. Plan, collision and composition rules: crown_wall_layout.py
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
from elf_kit_geo import CELL, occluder_of  # noqa: E402

import crown_kit_geo as KG  # noqa: E402
import crown_wall_layout as LY  # noqa: E402
from crown_kit import _arch_block  # noqa: E402
from crown_kit_geo import CP, WHITE, S, Tr, V, X, Y, Z, Rz, cbeam, cbox, cbox_y, cpost, lion_banner, tile_slab  # noqa: E402
from crown_tower import split, subtract  # noqa: E402

GEN = "tools/gen/crown_wall.py"
for _n, _h in {"glass light": "#CBD8DF", "glass shade": "#BCCBD4"}.items():          # clear panes: same two tones as the crown house kit
    CELL.setdefault(_n, len(CELL))
    KG.LIN[_n] = tuple(KG.s2l(c) for c in KG._rgb(_h))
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


def finial(gold, ban, zt, tt):
    """Gold finial, pole and blue pennant on a roof tip at height zt."""
    gold.lathe([(0, 0), (1.3, 0), (1.3, 0.5), (0.55, 0.9), (0.55, 1.1), (1.1, 1.5), (1.25, 2.0), (1.0, 2.5), (0.4, 2.9), (0.3, 3.0), (0, 3.1)], 10, "gold", WHITE, Tr(0, 0, zt + 0.4))
    gold.lathe([(0, 0), (0.2, 0), (0.2, 5.6), (0, 5.6)], 6, "gold dark", WHITE, Tr(0, 0, zt + 3.3))
    gold.lathe([(0, 0), (0.35, 0.15), (0.4, 0.45), (0, 1.1)], 8, "gold", WHITE, Tr(0, 0, zt + 8.8))
    f0 = zt + 5.6
    ban.extrude([(0.2, f0), (0.2, f0 + 3.0), (6.4, f0 + 1.9), (4.9, f0 + 1.4), (6.0, f0 + 0.7)], -0.12, 0.12, "gold")                       # pennant with a gold hem
    ban.extrude([(0.25, f0 + 0.4), (0.25, f0 + 2.6), (5.0, f0 + 1.75), (4.2, f0 + 1.4), (4.8, f0 + 0.95)], -0.2, 0.2, "banner blue")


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
    finial(gold, ban, zt, tt)
    for side in ("front", "back"):
        with ban.at(FACE[side]):
            banner(ban, 0.0, -E + 1.1, 4.4, 7.0, 1.7, -0.5, 0.85, 3.0)
            for u in (-1.7, 1.7):
                ban.box(u - 0.2, u + 0.2, -E + 0.9, -E + 1.3, -0.3, 1.6, "gold dark")                                      # straps up to the roof boards
    return [tiles, trim, gold, ban], "twelve tilted slabs (three per roof face) above the lantern storey; trim, finial, flag and banners never collide"


# ================================================================ round tower (plan numbers: crown_wall_layout.py, "round tower")
SIDE_FACE = {0: "right", 90: "back", 180: "left"}
SLITS = (45.0, 135.0, 225.0, 315.0)                 # facets with a slit window (a real opening with a clear pane)
SLIT = dict(hw=0.7, z0=2 * ROW, z1=4 * ROW)
RIN, ROUT, RCORE = LY.RI, LY.RO, 10.45
BRICKS = 16                                         # facing stones per course
COURSES = [0.0, ROW, 2 * ROW, 3 * ROW, 4 * ROW, LY.ROUND_ARCH["h"], 5 * ROW, 6 * ROW]


def around(a):
    """Frame of a facet at `a` degrees: -y points outwards, x runs counter-clockwise."""
    return Rz(a + 90)


def wedge(a, half, r0, r1):
    k = 1 / math.cos(math.radians(half))
    return [LY.polar(r * k, a + t) for r, t in ((r0, -half), (r1, -half), (r1, half), (r0, half))]


def keep(poly, f):
    """Part of a convex outline where f(x, y) >= 0 (f linear)."""
    out = []
    for p, q in zip(poly, poly[1:] + poly[:1]):
        a, b = f(*p), f(*q)
        if a >= 0:
            out.append(p)
        if (a > 1e-9 and b < -1e-9) or (a < -1e-9 and b > 1e-9):
            t = a / (a - b)
            out.append((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t))
    return out if len(out) > 2 else []


def area(poly):
    return abs(sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))) / 2


def cut_strip(polys, a, u0, u1):
    """Remove the strip u0..u1 (counter-clockwise coordinate across the direction a) from outlines that lie on that side."""
    c, s_ = LY.polar(1.0, a)
    out = []
    for p in polys:
        if sum(x * c + y * s_ for x, y in p) <= 0:
            out.append(p)
            continue
        for q in (keep(p, lambda x, y: u0 - (y * c - x * s_)), keep(p, lambda x, y: (y * c - x * s_) - u1)):
            if q and area(q) > 0.02:
                out.append(q)
    return out


def ccw_span(side):
    """Opening of a side in the counter-clockwise coordinate (= local x of its FACE frame)."""
    u0, u1 = LY.ROUND_OPEN[side]
    return (u0, u1) if side == 0 else (-u1, -u0)


def openings_cut(polys, za, zb, border, slit_border=None):
    for sd in LY.ROUND_OPEN:
        if za < LY.ROUND_ARCH["h"] - 0.01:
            a, b = ccw_span(sd)
            polys = cut_strip(polys, sd, a - border, b + border)
    if slit_border is not None and za < SLIT["z1"] - 0.01 and zb > SLIT["z0"] + 0.01:
        for w in SLITS:
            polys = cut_strip(polys, w, -SLIT["hw"] - slit_border, SLIT["hw"] + slit_border)
    return polys


def pane(p, u0, u1, z0, z1, y):
    for sy in (-1, 1):
        p.poly([V((u0, y, z0)), V((u0, y, z1)), V((u1, y, z1))], "glass light", Y * sy)
        p.poly([V((u0, y, z0)), V((u1, y, z1)), V((u1, y, z0))], "glass shade", Y * sy)


def round_blocks(p, rng, courses, r0, r1, border, slit_border, cells=STONES, c=0.25):
    """Courses of facing stones, every other one turned by half a stone; stones at an opening are cut to its straight jamb."""
    step = 360 / BRICKS
    hw = r1 * math.tan(math.radians(step / 2))
    for k, (za, zb) in enumerate(courses):
        for i in range(BRICKS):
            a = step * (i + (0.5 if round(za / ROW) % 2 else 0.0))
            whole = wedge(a, step / 2, r0, r1)
            polys = openings_cut([whole], za, zb, border, slit_border)
            cell, tint = rng.choice(cells), gray(rng)
            if len(polys) == 1 and abs(area(polys[0]) - area(whole)) < 1e-6:
                with p.at(around(a)):
                    cbox(p, -hw + 0.05, hw - 0.05, -r1, -r0, za + 0.04, zb - 0.04, cell, c, tint)
                continue
            for q in polys:
                cx, cy = sum(x for x, _ in q) / len(q), sum(y for _, y in q) / len(q)
                if area(q) > 0.15:
                    p.prism([(cx + (x - cx) * 0.975, cy + (y - cy) * 0.975) for x, y in q], za + 0.04, zb - 0.04, cell, tint)


def round_shell(core, st_low, st_high, panes, rng, z_sill):
    n, half = LY.N_FACET, 180 / LY.N_FACET
    for i in range(n):
        a = 2 * half * i
        for r, (za, zb) in enumerate(zip(COURSES, COURSES[1:])):
            end = {"-z", "+z"} if a not in SLITS and za not in (LY.ROUND_ARCH["h"], 0.0) and zb < LY.SEG else set()
            for q in openings_cut([wedge(a, half, RIN, RCORE)], za, zb, 0.0, 0.0):
                core.prism(q, za, min(zb, LY.SEG - 0.32), "stone" if round(za / ROW) % 2 else "stone light", (0.95, 0.95, 0.95), skip=tuple(end))
    cs = list(zip(COURSES, COURSES[1:]))
    round_blocks(st_low, rng, cs[:3], 10.2, ROUT, 1.0, 0.55)
    round_blocks(st_high, rng, cs[3:], 10.2, ROUT, 1.0, 0.55)
    h, z0, z1 = SLIT["hw"], SLIT["z0"], SLIT["z1"]
    for a in SLITS:
        with st_high.at(around(a)), panes.at(around(a)):
            for sx in (-1, 1):
                lo, hi = sorted((sx * h, sx * (h + 0.62)))
                for k in range(3):
                    za, zb = z0 + (z1 - z0) * k / 3, z0 + (z1 - z0) * (k + 1) / 3
                    cbox_y(st_high, lo, hi, -ROUT - 0.14, -10.0, za + 0.02, zb - 0.02, "stone light" if k % 2 else "stone", 0.14, gray(rng, 0.96, 1.06))
            cbox(st_high, -h - 0.95, h + 0.95, -ROUT - 0.32, -10.0, z0 - 0.62, z0, "stone light", 0.18)
            cbox(st_high, -h - 0.85, h + 0.85, -ROUT - 0.22, -10.0, z1, z1 + 0.75, "stone light", 0.18)
            pane(panes, -h, h, z0, z1, -9.5)
    ar = LY.ROUND_ARCH
    for sd, fn in SIDE_FACE.items():
        a, b = ccw_span(sd)
        with core.at(FACE[fn]), st_low.at(FACE[fn]):
            arch_fill(core, (a + b) / 2, b - a, ar["side"], ar["rise"], ar["h"] + 0.3, -10.9, -RIN - 0.02, "stone", border=0.95)
            arch_ring(st_low, (a + b) / 2, b - a, ar["side"], ar["rise"], z_sill, -ROUT - 0.35, -9.1, rng)


def round_band(p, rng, z0=LY.SEG - 0.85, z1=LY.SEG - 0.08, r=ROUT + 0.28):
    hw = r * math.tan(math.pi / LY.N_FACET)
    for i in range(LY.N_FACET):
        with p.at(around(15 * i)):
            cbox(p, -hw + 0.03, hw - 0.03, -r, -10.4, z0, z1, "stone light", 0.2, gray(rng, 0.96, 1.06))


def round_plug(sd, seed, rng, foot=0.0):
    """Walled-up opening with its own slit window (mesh parts plug-<angle> and plug-panes-<angle>)."""
    p, g_ = CP(f"plug-{sd}", seed=seed), CP(f"plug-panes-{sd}", seed=seed + 1)
    g_.ao = False
    ar, (a, b) = LY.ROUND_ARCH, ccw_span(sd)
    a, b, uc = a + 0.02, b - 0.02, (a + b) / 2
    h, z0, z1, yo, yi = SLIT["hw"], 4.4, 8.8, -10.3, -RIN - 0.05
    with p.at(FACE[SIDE_FACE[sd]]), g_.at(FACE[SIDE_FACE[sd]]):
        for x0, x1, c, d in ((a, uc - h, 0.0, ar["side"]), (uc + h, b, 0.0, ar["side"]), (uc - h, uc + h, 0.0, z0), (uc - h, uc + h, z1, ar["side"])):
            p.box(x0, x1, yo + 0.3, yi, c, d, "stone", (0.95, 0.95, 0.95))
        if foot:                                                          # down to the shell top of the segment below
            p.box(a, b, yo + 0.1, yi, -foot, 0.1, "stone dark")
        ashlar(p, a, b, yo, yo + 0.4, rng, [(uc - h - 0.6, uc + h + 0.6, z0 - 0.5, z1 + 0.6)], rows=4, h=ar["side"] / 4)
        p.extrude(arc_pts(uc, b - a, ar["side"], ar["rise"] - 0.03)[0], yo + 0.1, yi, "stone")
        for sx in (-1, 1):
            lo, hi = sorted((uc + sx * h, uc + sx * (h + 0.62)))
            cbox_y(p, lo, hi, yo - 0.12, yo + 0.5, z0, z1, "stone light", 0.14)
        cbox(p, uc - h - 0.9, uc + h + 0.9, yo - 0.25, yo + 0.5, z0 - 0.6, z0, "stone light", 0.16)
        cbox(p, uc - h - 0.8, uc + h + 0.8, yo - 0.18, yo + 0.5, z1, z1 + 0.65, "stone light", 0.16)
        pane(g_, uc - h, uc + h, z0, z1, -9.2)
    return p, g_


def round_door(sd, seed, rng):
    """Sill and the oak leaf, standing open at a right angle (mesh part door-<angle>)."""
    p, lf = CP(f"door-{sd}", seed=seed), LY.ROUND_LEAF
    a, b = ccw_span(sd)
    with p.at(FACE[SIDE_FACE[sd]]):
        cbox(p, a, b, -ROUT - 0.5, -RIN + 0.1, 0.0, LY.FLOOR, "stone light", 0.1)
        x0, x1 = (a - lf["t"], a) if sd == 0 else (b, b + lf["t"])
        n, ar = 5, LY.ROUND_ARCH
        arc = arc_pts(3.0, 6.0, ar["side"], ar["rise"], 2 * n)[0]
        for k in range(n):                                                # planks follow the arch of the doorway
            ya, yb = -lf["d1"] + (lf["d1"] - lf["d0"]) * k / n, -lf["d1"] + (lf["d1"] - lf["d0"]) * (k + 1) / n
            t = rng.uniform(0.92, 1.08)
            cbox_y(p, x0, x1, ya + 0.02, yb - 0.02, LY.FLOOR + 0.12, min(arc[2 * k][1], arc[2 * k + 2][1]) - 0.12 if k not in (0, n - 1) else arc[1][1] - 0.35, "door wood", 0.08, (t, t, t))
        for z in (2.4, 8.9):
            cbox_y(p, x0 - 0.1, x1 + 0.1, -lf["d1"] + 0.25, -lf["d0"] + 0.35, z, z + 0.55, "iron", 0.08)
        for sx in (x0 - 0.22, x1 + 0.22):
            p.box(sx - 0.14, sx + 0.14, -lf["d1"] + 0.6, -lf["d1"] + 1.0, 5.2, 6.4, "gold dark")
    return p


def polar_tiles(p, rng, rings, a0, a1, z0, z1, cells, skip=()):
    for k, (r0, r1, n) in enumerate(rings):
        st = (a1 - a0) / n
        for i in range(n):
            am = a0 + st * (i + 0.5)
            g_ = math.degrees(0.03 / max(r1, 1.0))
            pts = [LY.polar(r0 + 0.02, am - st / 2 + g_)] + [LY.polar(r1 - 0.02, am + st * t) for t in (-0.5 + g_ / st, 0.0, 0.5 - g_ / st)] + ([LY.polar(r0 + 0.02, am + st / 2 - g_)] if r0 > 0.05 else [])
            p.prism(pts, z0, z1, cells[(i + k) % len(cells)], gray(rng, 0.92, 1.04), skip=skip)


def round_deck(p, rng, cells, outer=()):
    """Deck of an upper storey with the stairwell open."""
    ho = LY.HOLE
    full = [(0.0, 2.5, 8), (2.5, ho["r"], 12)]
    ring = [(ho["r"], RIN + 0.06, 20)]
    polar_tiles(p, rng, full, 0.0, 360.0, -0.6, 0.0, cells, skip=("-z",))
    polar_tiles(p, rng, ring, ho["a1"], ho["a0"] + 360, -0.6, 0.0, cells, skip=("-z",))
    if outer:
        polar_tiles(p, rng, outer, 0.0, 360.0, -0.3, 0.0, cells, skip=("-z",))
    p.prism([LY.polar(ho["r"], 15 * i) for i in range(24)], -LY.SLAB_T, -0.5, "oak dark")
    half = 180 / LY.N_FACET
    for sd in () if outer else LY.ROUND_OPEN:                             # thresholds: from the round deck to the wall end at d = 8
        (c, s_), (a, b) = LY.polar(1.0, sd), ccw_span(sd)
        for i in range(-3, 4):
            q = wedge(sd + 2 * half * i, half, RIN - 0.02, RCORE)
            for f in (lambda x, y: LY.HC - (x * c + y * s_), lambda x, y: (y * c - x * s_) - a, lambda x, y: b - (y * c - x * s_)):
                q = q and keep(q, f)
            if q and area(q) > 0.01:
                p.prism(q, -0.33, 0.0, "stone light", skip=("-z",))
    st = (ho["a0"] + 360 - ho["a1"]) / 20
    for i in range(20):
        p.prism([LY.polar(r, ho["a1"] + st * (i + t)) for r, t in ((ho["r"] - 0.1, 0), (RIN + 0.04, 0), (RIN + 0.04, 1), (ho["r"] - 0.1, 1))], -LY.SLAB_T, -0.5, "oak dark")


def round_steps(rng, seed):
    p, fl, n = CP("steps", seed=seed), LY.FLIGHT, 24
    st = (fl["a1"] - fl["a0"]) / n
    for k in range(n):
        a, z = fl["a0"] + st * k, (k + 0.5) * LY.SEG / n
        pts = [LY.polar(r, a + t) for r, t in ((4.95, -0.25), (RIN + 0.05, -0.25), (RIN + 0.05, st + 0.6), (4.95, st + 0.6))]
        p.prism(pts, max(0.0, z - 1.35), z, "stone light" if k % 2 else "stone", gray(rng, 0.96, 1.07))
    return p


def round_rail(seed, a0, a1, end=False):
    p, r = CP("rail", seed=seed), (LY.RAIL["r0"] + LY.RAIL["r1"]) / 2
    n, h = round((a1 - a0) / 15), LY.RAIL["h"]
    pts = [LY.polar(r, a0 + (a1 - a0) * i / n) for i in range(n + 1)]
    if end:
        c, s_ = LY.polar(1.0, 255.0)
        pts = [(q * c - 0.8 * s_, q * s_ + 0.8 * c) for q in (RIN - 0.25, 6.4)] + pts
    for x, y in pts:
        cpost(p, x, y, 0.0, h + 0.3, 0.42, 0.42, "oak dark", 0.08)
    for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
        for z, w in ((h - 0.12, 0.4), (h * 0.52, 0.24)):
            cbeam(p, V((xa, ya, z)), V((xb, yb, z)), w, 0.24, "oak", 0.06)
    return p


def make_round_base():
    rng = random.Random(61)
    core, lo, hi, foot, inn, panes = CP("core", seed=61), CP("stones-low", seed=62), CP("stones-high", seed=63), CP("footing", seed=64), CP("floor", seed=65), CP("panes", seed=66)
    panes.ao = False
    round_shell(core, lo, hi, panes, rng, LY.FLOOR)
    round_band(foot, rng)
    round_blocks(foot, rng, [(0.0, 2.5)], 10.4, ROUT + 0.7, 1.1, None, ("stone dark", "stone dark", "stone"), 0.4)
    polar_tiles(inn, rng, [(0.0, 2.6, 8), (2.6, 5.3, 14), (5.3, RIN + 0.06, 22)], 0.0, 360.0, 0.0, LY.FLOOR, ("stone", "stone light", "stone"), skip=("-z",))
    out = [core, lo, hi, foot, inn, panes, round_steps(rng, 67)]
    for k, sd in enumerate(LY.ROUND_OPEN):
        out += [*round_plug(sd, 70 + 3 * k, rng), round_door(sd, 72 + 3 * k, rng)]
    return out, "24 yawed shell facets with stepped jambs and lintels at the three openings, floor disc of crossed bars, twelve tilted flight boxes; the proxies leave all three openings free: plugBoxes / doorBoxes per side are in the data file"


def make_round_mid():
    rng = random.Random(81)
    core, lo, hi, band_, slab, ban, panes = CP("core", seed=81), CP("stones-low", seed=82), CP("stones-high", seed=83), CP("band", seed=84), CP("slab", seed=85), CP("banners", seed=86), CP("panes", seed=87)
    panes.ao = False
    round_shell(core, lo, hi, panes, rng, 0.0)
    round_band(band_, rng)
    round_deck(slab, rng, ("plank", "floor", "plank"))
    banner(ban, 0.0, -ROUT - 0.16, 5.6, 10.6, 2.5, 14.0, 1.05, 4.5)
    out = [core, lo, hi, band_, slab, ban, panes, round_steps(rng, 88), round_rail(89, 232.5, 337.5)]
    for k, sd in enumerate(LY.ROUND_OPEN):
        out += round_plug(sd, 90 + 3 * k, rng, 0.35)
    return out, "as round-base, plus the deck with the stairwell and its rail; a side of the first mid that meets a wall loses its plug, every other side adds plugBoxes (data file)"


def make_round_crown():
    rng = random.Random(101)
    cor, par, mer, slab = CP("corbels", seed=101), CP("parapet", seed=102), CP("merlons", seed=103), CP("slab", seed=104)
    c = LY.ROUND_CROWN
    r0, r1, tn = c["r0"], c["r1"], math.tan(math.pi / LY.N_FACET)
    for i in range(LY.N_FACET):
        fr = around(15 * i)
        hw = r1 * tn
        with cor.at(fr), par.at(fr), mer.at(fr):
            cbox_y(cor, -0.72, 0.72, -r1 + 0.12, -10.7, -1.95, -0.75, "stone", 0.22, gray(rng))
            cbox_y(cor, -0.58, 0.58, -ROUT - 0.65, -10.7, -3.05, -1.95, "stone dark", 0.22, gray(rng))
            cbox(cor, -hw + 0.03, hw - 0.03, -r1 - 0.08, -10.85, -0.78, 0.0, "stone light", 0.2, gray(rng, 0.95, 1.05))
            par.box(-hw + 0.1, hw - 0.1, -r1 + 0.25, -r0 - 0.25, 0.0, c["rail"] - 0.3, "stone dark", skip=("-z",))
            cbox(par, -hw + 0.04, hw - 0.04, -r1, -r0, 0.0, 1.5, rng.choice(STONES), 0.2, gray(rng))
            cbox(par, -hw + 0.04, hw - 0.04, -r1, -r0, 1.5, c["rail"], rng.choice(STONES), 0.2, gray(rng))
            if i % 2:
                cbox(mer, -hw + 0.02, hw - 0.02, -r1 - 0.04, -r0 + 0.04, c["rail"], c["merlon"] - 0.5, rng.choice(STONES), 0.25, gray(rng))
                cbox(mer, -hw - 0.1, hw + 0.1, -r1 - 0.16, -r0 + 0.14, c["merlon"] - 0.5, c["merlon"], "stone light", 0.18, gray(rng, 1.0, 1.08))
    round_deck(slab, rng, ("stone", "stone light", "stone"), [(RIN + 0.02, r0 + 0.1, 28)])
    return [cor, par, mer, slab, round_rail(105, 262.5, 337.5, end=True)], "deck with the stairwell, overhanging ring, parapet 3 high, twelve merlons to 5.6, rail around the stairwell; corbels never collide; works as an open lookout without round-roof"


def make_round_roof():
    rng = random.Random(111)
    tiles, trim, gold, ban = CP("tiles", seed=111), CP("trim", seed=112), CP("finial", seed=113), CP("pennant", seed=114)
    rr = LY.ROUND_ROOF
    E, ze, zp, n = rr["eave"], rr["z0"], rr["z1"], rr["n"]
    tn, tt = math.tan(math.pi / n), 0.7
    zt = ze + (zp - ze) * (E - tt) / E
    nrm = V((0, -(zp - ze), E)).normalized()
    for k in range(n):
        fr = around(360 / n * k)
        with tiles.at(fr), trim.at(fr):
            h, t = E * tn, tt * tn
            tile_slab(tiles, V((-h, -E, ze)), V((h, -E, ze)), V((t, -tt, zt)), V((-t, -tt, zt)), 6, 2, nrm, rng, lip=0.7)
            cbeam(trim, V((-h - 0.05, -E - 0.02, ze - 0.05)), V((h + 0.05, -E - 0.02, ze - 0.05)), 0.8, 0.8, "oak dark", 0.2, nrm)
            trim.poly([V((-h, -E + 0.1, ze - 0.12)), V((h, -E + 0.1, ze - 0.12)), V((t, -tt, zt - 0.25)), V((-t, -tt, zt - 0.25))], "plank", -nrm)
            cbeam(trim, V((h, -E - 0.05, ze + 0.12)), V((t, -tt, zt + 0.3)), 0.75, 0.75, "roof blue dark", 0.2, Z)
            q = rr["post_r"]
            cbeam(trim, V((-q * tn - 0.1, -q, LY.roof_post_top() - 0.45)), V((q * tn + 0.1, -q, LY.roof_post_top() - 0.45)), 0.9, 0.9, "oak", 0.18)
    for a in LY.roof_posts():
        with trim.at(around(a)):
            cpost(trim, 0.0, -rr["post_r"], LY.ROUND_CROWN["merlon"] - LY.SEG, LY.roof_post_top(), rr["post_w"], rr["post_w"], "oak dark", 0.2)
    finial(gold, ban, zt, tt)
    return [tiles, trim, gold, ban], "twelve roof faces with three tilted slabs each and six posts standing on merlons; eave 9 above the deck; trim, finial and pennant never collide"


# ================================================================ keep (plan numbers: crown_wall_layout.py, "keep")
KH, KI = LY.KH, LY.KI


def keep_walls(parts, rng, name, door=False):
    """Four walls of a storey with real arched openings. parts: core, openings, panes and one stone mesh per side."""
    core, op, panes, st = parts
    wn, ar = LY.KWIN, LY.KDOOR
    for side in ("front", "back", "left", "right"):
        p, full = st[side], side in ("front", "back")
        us = LY.KWINDOWS[side].get(name, ())
        us = [-u for u in us] if side == "left" else us                    # local x of the left face runs against y
        holes = [(u, wn["w"], wn["z0"], wn["side"], wn["rise"], wn["ztop"], 0.75) for u in us]
        if door and side == "front":
            holes.append((0.0, ar["w"], 0.0, ar["side"], ar["rise"], 5 * ROW, 1.15))
        with core.at(FACE[side]), p.at(FACE[side]), op.at(FACE[side]), panes.at(FACE[side]):
            half = KH - 0.6 if full else KI
            for r in range(6):
                za, zb = r * ROW, (r + 1) * ROW
                gaps = [(u - w / 2, u + w / 2) for u, w, z0, _s, _r, zt, _t in holes if z0 < zb - 0.01 and zt > za + 0.01]
                for a, b in subtract((-half, half), gaps):
                    core.box(a, b, -KH + 0.6, -KI, za, min(zb, LY.SEG - 0.42), "stone" if r % 2 else "stone light", (0.95, 0.95, 0.95))
            for k, (u, w, z0, sd, rise, zt, t) in enumerate(holes):
                isdoor = w > 5
                arch_fill(core, u, w, sd, rise, zt, -KH + 0.08, -KI + 0.02, "stone", border=t)
                arch_ring(op, u, w, sd, rise, LY.FLOOR if isdoor else z0, -KH - (0.4 if isdoor else 0.28), -KH + 0.9, rng, t=t, n=13 if isdoor else 7)
                if isdoor:
                    cbox(op, -0.95, 0.95, -KH - 0.75, -KH + 0.6, sd + rise - 0.1, sd + rise + 1.7, "stone light", 0.2)
                    continue
                cbox(op, u - w / 2 - 1.0, u + w / 2 + 1.0, -KH - 0.5, -KH + 0.9, z0 - 0.7, z0, "stone light", 0.18)
                arc, y = arc_pts(u, w - 0.02, sd, rise)[0], -KH + 1.25
                pane(panes, u - w / 2 + 0.01, u + w / 2 - 0.01, z0, sd, y)
                for sy in (-1, 1):
                    panes.poly([V((x, y, z)) for x, z in arc], "glass light", Y * sy)
                op.box(u - 0.13, u + 0.13, y - 0.16, y + 0.16, z0, sd + rise - 0.03, "oak dark")
                for z in (z0 + 1.75, sd - 0.1):
                    op.box(u - w / 2, u + w / 2, y - 0.15, y + 0.15, z - 0.12, z + 0.12, "oak dark")
            ashlar(p, -KH, KH, -KH, -KH + 0.7, rng, [(u - w / 2 - t, u + w / 2 + t, z0 - (0.0 if w > 5 else 0.05), zt) for u, w, z0, _s, _r, zt, t in holes], inset=0 if full else 1)


def quoins(p, rng):
    """Raised corner stones, long and short side in turn."""
    for k in range(4):
        with p.at(Rz(90 * k)):
            for r in range(6):
                a, b = (3.0, 1.9) if r % 2 else (1.9, 3.0)
                z0, z1 = r * ROW + 0.05, (r + 1) * ROW - 0.05
                p.prism([(-KH - 0.3, -KH - 0.3), (-KH + a, -KH - 0.3), (-KH + a, -KH + 0.4), (-KH + 0.4, -KH + 0.4), (-KH + 0.4, -KH + b), (-KH - 0.3, -KH + b)], z0, z1, "stone light" if r % 2 else "stone", gray(rng, 0.96, 1.08))


def keep_band(p, rng):
    for side in FACE:
        with p.at(FACE[side]):
            band(p, -KH + 0.4, KH - 0.4, -KH - 0.3, -KH + 0.4, rng, LY.SEG - 0.85, LY.SEG - 0.1)


def keep_steps(seed, rng, foot):
    """Thin treads on the ramp collider, stone stringer and banister on the open side, no body below."""
    p, r, f, n = CP("steps", seed=seed), CP("banister", seed=seed + 1), LY.KFLIGHT, 20
    run = f["y1"] - f["y0"]
    for k in range(n):
        z = (k + 0.5) * LY.SEG / n
        if z > foot + 0.05:
            cbox(p, f["x0"] - 0.1, f["x1"] - 0.02, f["y0"] + run * k / n - 0.02, f["y0"] + run * (k + 1) / n + (0.25 if k < n - 1 else 0.0), max(foot - 0.1, z - 1.15), z, "stone light" if k % 2 else "stone", 0.1, gray(rng, 0.96, 1.07))
    xm = (LY.KHOLE["x0"] + f["x0"]) / 2

    def at(y, up):
        return V((xm, y, LY.SEG * (y - f["y0"]) / run + up))
    y0, y1 = f["y0"] + 1.0, f["y1"] - 0.25
    cbeam(p, at(y0, -0.35), at(y1, -0.35), 0.4, 1.2, "stone dark", 0.08)
    for k in range(7):
        q = at(y0 + (y1 - y0) * k / 6, 0.0)
        cpost(r, xm, q.y, q.z, q.z + 3.0, 0.4, 0.4, "oak dark", 0.08)
    for up, d in ((2.85, 0.4), (1.5, 0.26)):
        cbeam(r, at(y0 - 0.2, up), at(y1 + 0.2, up), 0.36, d, "oak", 0.06)
    return p, r


def keep_rail(seed, crown):
    p, q, f = CP("rail", seed=seed), LY.KRAIL, LY.KFLIGHT
    xm, h = q["x0"] + q["t"] / 2, q["h"]
    ya, yb = (LY.KHOLE["y0"] - q["t"] / 2 if crown else q["y0"] + 0.2), f["y1"] - 0.2
    runs = [((xm, ya), (xm, yb))] + ([((xm, ya), (KI - 0.2, ya))] if crown else [])
    for (xa, a), (xb, b) in runs:
        n = max(2, round((abs(xb - xa) + abs(b - a)) / 2.4))
        for i in range(1 if xb != xa else 0, n + 1):                       # the corner post belongs to the long run
            cpost(p, xa + (xb - xa) * i / n, a + (b - a) * i / n, 0.0, h + 0.2, 0.42, 0.42, "oak dark", 0.08)
        for z, w in ((h - 0.12, 0.4), (h * 0.52, 0.24)):
            cbeam(p, V((xa, a, z)), V((xb, b, z)), w, 0.24, "oak", 0.06)
    return p


def keep_floor(p, rng, x0, x1, y0, y1, nx, ny, z0, z1, cells):
    for i in range(nx):
        for j in range(ny):
            a, b, c, d = x0 + (x1 - x0) * i / nx, x0 + (x1 - x0) * (i + 1) / nx, y0 + (y1 - y0) * j / ny, y0 + (y1 - y0) * (j + 1) / ny
            p.box(a + 0.03, b - 0.03, c + 0.03, d - 0.03, z0, z1, cells[(i + j) % len(cells)], gray(rng, 0.92, 1.04), skip=("-z",))


def keep_deck(p, rng, cells, ny):
    """Deck beside the stairwell, joists and the frame of the stairwell below it (the ceiling of the storey underneath)."""
    f, ho = LY.KFLIGHT, LY.KHOLE
    x, y, yt = ho["x0"], ho["y0"], f["y1"]
    keep_floor(p, rng, -KI, x, -KI, KI, 7 if ny < 10 else 3, ny, -0.55, 0.0, cells)
    keep_floor(p, rng, x, KI, -KI, y, 2, ny // 2, -0.55, 0.0, cells)
    keep_floor(p, rng, x, KI, yt, KI, 2, max(2, ny // 4), -0.55, 0.0, cells)
    p.box(-KI, x, -KI, KI, -0.75, -0.5, "plank")
    p.box(x, KI, -KI, y, -0.75, -0.5, "plank")
    p.box(x, KI, yt, KI, -0.75, -0.5, "plank")
    for k in range(6):
        u = -11.6 + 4.0 * k
        cbox_y(p, u - 0.45, u + 0.45, -KI, KI, -1.75, -0.7, "oak dark", 0.12)
    for yy in (y - 0.4, yt + 0.4):
        cbox(p, x - 0.2, KI, yy - 0.4, yy + 0.4, -1.0, -0.5, "oak dark", 0.08)


def keep_leaf(lf, rng):
    """One leaf of the portal, closed, in the module frame (the mesh pivot moves to the hinge foot in build)."""
    k = LY.KDOOR
    p, run, hx, y, t = CP(lf["name"], seed=130 + lf["run"]), lf["run"], lf["hinge_x"], k["mount_y"], k["t"]
    _p, R, zc, _a, _b = arc_pts(0.0, k["w"], k["side"], k["rise"])
    xa, xb = sorted((hx - run * k["back"], hx + run * k["len"]))

    def top(x):
        return zc + math.sqrt(R * R - x * x) - 0.12
    z0, n = LY.FLOOR + 0.05, 5
    for i in range(n):
        a, b = xa + (xb - xa) * i / n + 0.03, xa + (xb - xa) * (i + 1) / n - 0.03
        q = rng.uniform(0.9, 1.12)
        p.extrude([(a, z0), (b, z0), (b, top(b)), ((a + b) / 2, top((a + b) / 2)), (a, top(a))], y - t / 2 + 0.08, y + t / 2 - 0.08, "door wood", (q, q, q))
    for za, zb in ((2.2, 3.0), (6.0, 6.7), (9.0, 9.7)):
        cbox(p, xa, xb, y - t / 2, y + t / 2, za, zb, "iron", 0.08)
        for u in (0.7, 2.2, 3.7):
            for sy in (-1, 1):
                p.lathe([(0, 0), (0.2, 0), (0.16, 0.16), (0, 0.2)], 6, "gold dark", WHITE, Tr(hx + run * u, y + sy * t / 2, (za + zb) / 2) @ Matrix.Rotation(math.radians(90 if sy < 0 else -90), 4, "X"))
    for sy in (-1, 1):
        m = Tr(hx + run * (k["len"] - 0.75), y + sy * (t / 2 + 0.12), 5.0)
        for j in range(10):
            a0, a1 = 2 * math.pi * j / 10, 2 * math.pi * (j + 1) / 10
            with p.at(m):
                cbeam(p, V((0.5 * math.cos(a0), 0, 0.5 * math.sin(a0))), V((0.5 * math.cos(a1), 0, 0.5 * math.sin(a1))), 0.16, 0.16, "gold dark", 0.03)
    return p


def keep_parts(seed):
    core, op, panes = CP("core", seed=seed), CP("openings", seed=seed + 1), CP("panes", seed=seed + 2)
    panes.ao = False
    return core, op, panes, {s_: CP(f"stones-{s_}", seed=seed + 3 + i) for i, s_ in enumerate(("front", "back", "left", "right"))}


def make_keep_base():
    rng = random.Random(121)
    parts = core, op, panes, st = keep_parts(121)
    trim, foot, inn, ban = CP("trim", seed=128), CP("footing", seed=129), CP("floor", seed=130), CP("banners", seed=131)
    keep_walls(parts, rng, "keep-base", door=True)
    quoins(trim, rng)
    keep_band(trim, rng)
    dw = LY.KDOOR["w"] / 2 + 1.2
    for side in FACE:
        with foot.at(FACE[side]):
            for a, b in ([(-KH - 0.6, -dw), (dw, KH + 0.6)] if side == "front" else [(-KH - 0.6, KH + 0.6)] if side == "back" else [(-KH + 0.4, KH - 0.4)]):
                plinth(foot, a, b, -KH - 0.6, -KH + 0.4, rng, 2.5)
    cbox(foot, -dw + 0.2, dw - 0.2, -KH - 0.6, -KI, 0.0, LY.FLOOR - 0.02, "stone light", 0.1)
    keep_floor(inn, rng, -KI, KI, -KI, KI, 8, 8, 0.0, LY.FLOOR, ("stone", "stone light"))
    inn.box(-2.6, 2.6, -KI + 0.3, 9.0, LY.FLOOR, LY.FLOOR + 0.07, "gold", skip=("-z",))
    inn.box(-2.2, 2.2, -KI + 0.7, 8.6, LY.FLOOR, LY.FLOOR + 0.1, "banner blue", skip=("-z",))
    for sx in (-1, 1):
        banner(ban, sx * 10.6, -KH - 0.12, 5.0, 10.4, 2.4, 14.2, 1.0, 4.3)
    with ban.at(Tr(0, KI - 0.12, 0) @ Rz(180)):                              # hall side of the back wall, opposite the portal (cloth looks to -Y)
        lion_banner(ban, 5.2, 10.4, 2.4, 13.4, zc_off=4.3, lion_k=1.05)
    steps, bs = keep_steps(132, rng, LY.FLOOR)
    leaves = [keep_leaf(lf, rng) for lf in LY.KDOOR_LEAVES]
    return [core, *st.values(), op, panes, trim, foot, inn, ban, steps, bs, *leaves], ("House boxes: one 'floor', the four sides named wall* (front in two pieces), lintel, 'nocontainer_stair' marker without collision; one thin tilted flight with banister; "
                                                                                 "ONE openable record: closed-leaf collider in the doorway, meshes Leaf1 / Leaf2 with their pivot at the hinge foot")


def make_keep_mid():
    rng = random.Random(141)
    parts = core, op, panes, st = keep_parts(141)
    trim, slab, ban = CP("trim", seed=148), CP("slab", seed=149), CP("banners", seed=150)
    keep_walls(parts, rng, "keep-mid")
    quoins(trim, rng)
    keep_band(trim, rng)
    keep_deck(slab, rng, ("plank", "floor", "plank"), 12)
    for side in ("front", "back"):
        with ban.at(FACE[side]):
            banner(ban, 0.0, -KH - 0.12, 6.6, 11.2, 2.8, 12.2, 1.2, 4.7)
    steps, bs = keep_steps(151, rng, 0.0)
    return [core, *st.values(), op, panes, trim, slab, ban, steps, bs, keep_rail(153, False)], "deck in three boxes around the stairwell at the +X wall, four ring walls, rail beside the stairwell, one thin tilted flight with banister (same side in every storey)"


def make_keep_crown():
    rng = random.Random(161)
    cor, par, mer, slab = CP("corbels", seed=161), CP("parapet", seed=162), CP("merlons", seed=163), CP("slab", seed=164)
    k = LY.KCROWN
    c, t = k["half"], k["t"]
    for i, side in enumerate(FACE):
        with cor.at(FACE[side]), par.at(FACE[side]), mer.at(FACE[side]), slab.at(FACE[side]):
            for j in range(9):
                u = -12.0 + 3.0 * j
                cbox_y(cor, u - 0.75, u + 0.75, -c + 0.12, -KH + 0.2, -2.0, -0.75, "stone", 0.22, gray(rng))
                cbox_y(cor, u - 0.6, u + 0.6, -KH - 0.75, -KH + 0.2, -3.1, -2.0, "stone dark", 0.22, gray(rng))
            for a, b in split(-13.4, 13.4, rng):
                cbox(cor, a + 0.04, b - 0.04, -c - 0.08, -c + t, -0.78, 0.0, "stone light", 0.2, gray(rng, 0.95, 1.05))
            par.box(-13.3, 13.3, -c + 0.25, -c + t - 0.25, 0.0, k["rail"] - 0.3, "stone dark", skip=("-z",))
            for z0, z1 in ((0.0, 1.5), (1.5, k["rail"])):
                for a, b in split(-13.4, 13.4, rng):
                    cbox(par, a + 0.04, b - 0.04, -c, -c + t, z0, z1, rng.choice(STONES), 0.2, gray(rng))
            for u in LY.keep_merlons():
                a, b = u - k["mw"] / 2, u + k["mw"] / 2
                cbox(mer, a, b, -c - 0.04, -c + t + 0.04, k["rail"], k["merlon"] - 0.5, rng.choice(STONES), 0.25, gray(rng))
                cbox(mer, a - 0.12, b + 0.12, -c - 0.16, -c + t + 0.14, k["merlon"] - 0.5, k["merlon"], "stone light", 0.18, gray(rng, 1.0, 1.08))
            e = c - t + 0.05 if i % 2 == 0 else KI                       # walk on the wall tops, up to the parapet
            keep_floor(slab, rng, -e, e, -c + t - 0.05, -KI, 10, 1, -0.4, 0.0, ("stone light", "stone"))
    keep_deck(slab, rng, ("stone", "stone light"), 8)
    return [cor, par, mer, slab, keep_rail(165, True)], "flat roof in three boxes around the stairwell, overhanging ring, parapet 3 high with merlons to 5.6 on every side, rail around the stairwell; the four corners stay open for keep-turret; corbels never collide"


def make_keep_turret():
    rng = random.Random(171)
    st, trim, tiles, gold, ban = CP("stones", seed=171), CP("trim", seed=172), CP("tiles", seed=173), CP("finial", seed=174), CP("pennant", seed=175)
    q = LY.KTURRET
    move, n, rb = Tr(q["c"], q["c"], 0), 12, 3.15
    tn = math.tan(math.pi / n)
    with st.at(move), trim.at(move), tiles.at(move), gold.at(move), ban.at(move):
        for i in range(n):
            a = 15 + 30 * i
            fr = around(a)
            inside = a in (15, 45, 75)                                    # towards the room below: no corbel there
            with st.at(fr), trim.at(fr):
                for r in range(4):
                    z0, z1, hw = r * q["h"] / 4, (r + 1) * q["h"] / 4, rb * tn
                    if a == 225 and r == 2:                              # small arched slit, dark, looks out over the corner
                        st.box(-hw, hw, -rb + 0.25, -1.0, z0, z1, "iron")
                        for sx in (-1, 1):
                            lo, hi = sorted((sx * 0.36, sx * hw))
                            st.box(lo, hi, -rb - 0.1, -1.0, z0, z1, "stone light")
                        continue
                    cbox(st, -hw + 0.03, hw - 0.03, -rb, -1.0, z0 + 0.03, z1 - 0.03, rng.choice(STONES), 0.18, gray(rng))
                st.box(-(rb - 0.2) * tn, (rb - 0.2) * tn, -rb + 0.2, -1.0, 0.0, q["h"], "stone dark", skip=("-z", "+z"))
                for z0, z1, rr in ((-0.1 if inside else -0.9, 0.35, rb + 0.35), (q["h"] - 0.7, q["h"] + 0.1, rb + 0.3)):
                    cbox(trim, -rr * tn, rr * tn, -rr, -1.0, z0, z1, "stone light", 0.16, gray(rng, 0.98, 1.06))
                if not inside:
                    for z0, z1, rr, cell in ((-2.2, -0.9, rb, "stone"), (-3.5, -2.2, rb - 0.7, "stone dark"), (-4.6, -3.5, rb - 1.35, "stone")):
                        cbox(trim, -rr * tn, rr * tn, -rr, -0.6, z0, z1, cell, 0.2, gray(rng))
        m, E, ze, zp, tt = 10, q["eave"], q["h"] - 0.1, q["z1"], 0.35
        zt = ze + (zp - ze) * (E - tt) / E
        nrm, tm = V((0, -(zp - ze), E)).normalized(), math.tan(math.pi / m)
        for k in range(m):
            with tiles.at(around(360 / m * k)), trim.at(around(360 / m * k)):
                h, t = E * tm, tt * tm
                tile_slab(tiles, V((-h, -E, ze)), V((h, -E, ze)), V((t, -tt, zt)), V((-t, -tt, zt)), 5, 1, nrm, rng, lip=0.42)
                cbeam(trim, V((-h, -E, ze - 0.05)), V((h, -E, ze - 0.05)), 0.45, 0.45, "oak dark", 0.1, nrm)
                trim.poly([V((-h, -E + 0.05, ze - 0.1)), V((h, -E + 0.05, ze - 0.1)), V((t, -tt, ze - 0.05)), V((-t, -tt, ze - 0.05))], "plank", -Z)
                cbeam(trim, V((h, -E - 0.02, ze + 0.1)), V((t, -tt, zt + 0.2)), 0.42, 0.42, "roof blue dark", 0.1, Z)
        top = Tr(0, 0, zt - 0.15) @ Rz(225) @ Matrix.Scale(0.55, 4)
        with gold.at(top), ban.at(top):
            finial(gold, ban, 0.0, tt)
    return [st, trim, tiles, gold, ban], "octagonal body of four crossed boxes and two smaller stacks inside the cone; not enterable; corbel, finial and pennant never collide"


# ================================================================ raised front of the keep (podium, outer stair, central turret)
def side_blocks(p, rng, xa, xb, outline, h):
    """Facing stones of a side wall that runs along y: courses clipped to a convex (y, z) outline (counter-clockwise), over a dark backing."""
    ys, zs = [q[0] for q in outline], [q[1] for q in outline]
    cy, cz = sum(ys) / len(ys), sum(zs) / len(zs)
    n = round((max(zs) - min(zs)) / h)
    h = (max(zs) - min(zs)) / n
    with p.at(Rz(90)):                                                      # local x = y of the module, local y = -x
        p.extrude([(cy + (y - cy) * 0.97, cz + (z - cz) * 0.97) for y, z in outline], -xb + 0.15, -xa - 0.15, "stone dark")
        for r in range(n):
            z0 = min(zs) + r * h
            for a, b in split(min(ys), max(ys), rng):
                rect = [(a + 0.04, z0 + 0.03), (b - 0.04, z0 + 0.03), (b - 0.04, z0 + h - 0.03), (a + 0.04, z0 + h - 0.03)]
                q = rect
                for (y0, za), (y1, zb) in zip(outline, outline[1:] + outline[:1]):
                    q = q and keep(q, lambda y, z: (y1 - y0) * (z - za) - (zb - za) * (y - y0))
                cell, tint = rng.choice(STONES), gray(rng)
                if q and abs(area(q) - area(rect)) < 1e-6:
                    cbox(p, a + 0.04, b - 0.04, -xb, -xa, z0 + 0.03, z0 + h - 0.03, cell, 0.22, tint)
                elif q and area(q) > 0.08:
                    p.extrude(q, -xb + 0.02, -xa - 0.02, cell, tint)


def make_keep_plinth():
    rng = random.Random(181)
    core, st, trim = CP("core", seed=181), CP("stones", seed=182), CP("trim", seed=183)
    h = LY.KLIFT
    core.box(-KH + 0.1, KH - 0.1, -KH + 0.1, KH - 0.1, 0.0, h - 0.06, "stone dark")
    f = KH + 0.35
    for side in FACE:
        full = side in ("front", "back")
        with st.at(FACE[side]), trim.at(FACE[side]):
            ashlar(st, -f, f, -f, -KH + 0.4, rng, rows=3, h=h / 3, inset=0 if full else 1)
            e = KH + 0.75 if full else KH - 0.4
            plinth(trim, -e, e, -KH - 0.75, -KH + 0.4, rng, 1.5)
            band(trim, -e, e, -KH - 0.75, -KH + 0.4, rng, h - 0.85, h - 0.04)
    return [core, st, trim], "one solid box 32 x 32 x 6; the facing stones, the foot course and the cap band stand out up to 0.75 and never collide"


def buttress(p, rng, x0, x1, z0, steps):
    """Stepped buttress against the keep front (y = 8). steps: (depth, top); every step ends in a sloped weathering stone."""
    for i, (d, top) in enumerate(steps):
        last = i == len(steps) - 1
        dn = 0.0 if last else steps[i + 1][0]
        rise = min(1.5, 0.75 * (d - dn) + 0.45)
        zt = top - rise if last else top - 0.35
        n = max(1, round((zt - z0) / 2.1))
        for k in range(n):
            za, zb = z0 + (zt - z0) * k / n, z0 + (zt - z0) * (k + 1) / n
            cbox(p, x0 + 0.02, x1 - 0.02, HC - d, HC + 0.1, za + 0.03, zb - 0.03, "stone light" if (k + i) % 2 else "stone", 0.25, gray(rng, 0.94, 1.08))
        with p.at(Rz(90)):
            p.extrude([(HC - d - 0.14, zt), (HC + 0.1, zt), (HC + 0.1, zt + rise + 0.25), (HC - dn, zt + rise + 0.25), (HC - d - 0.14, zt + 0.3)], -x1 + 0.0, -x0 - 0.0, "stone light", gray(rng, 1.0, 1.08))
        z0 = zt


def stair_lantern(p, glass, x, y, z):
    """Standing lantern on a pier: iron frame, clear panes, a white candle; no light and no glow material."""
    with p.at(Tr(x, y, z)), glass.at(Tr(x, y, z)):
        cbox(p, -0.7, 0.7, -0.7, 0.7, 0.0, 0.35, "iron", 0.1)
        cpost(p, 0, 0, 0.3, 1.1, 0.45, 0.45, "iron", 0.1)
        cbox(p, -0.75, 0.75, -0.75, 0.75, 1.1, 1.36, "iron", 0.08)
        cbox(p, -0.75, 0.75, -0.75, 0.75, 3.1, 3.35, "iron", 0.08)
        for sx in (-0.62, 0.62):
            for sy in (-0.62, 0.62):
                p.box(sx - 0.09, sx + 0.09, sy - 0.09, sy + 0.09, 1.3, 3.15, "iron")
        p.lathe([(0, 0), (1.2, 0), (0.3, 0.7), (0, 0.78)], 4, "iron", WHITE, Tr(0, 0, 3.35) @ Rz(45))
        p.lathe([(0, 0), (0.22, 0.1), (0.24, 0.3), (0, 0.5)], 8, "gold dark", WHITE, Tr(0, 0, 4.05))
        p.lathe([(0, 0), (0.2, 0), (0.2, 0.85), (0, 0.9)], 8, "flower white", WHITE, Tr(0, 0, 1.34))
        for k in range(4):
            with glass.at(Rz(90 * k)):
                pane(glass, -0.55, 0.55, 1.36, 3.1, -0.6)


def make_keep_stair():
    rng = random.Random(191)
    core, steps, ck, bt, lan, panes = CP("core", seed=191), CP("steps", seed=192), CP("cheeks", seed=193), CP("buttresses", seed=194), CP("lanterns", seed=195), CP("panes", seed=196)
    panes.ao = False
    s_, h, b = LY.KSTAIR, LY.KLIFT, LY.KBUTT
    y0, y1, hw, cw, n = s_["foot"], s_["edge"], s_["half"], s_["cheek"], s_["steps"]
    core.box(-hw, hw, y1 + 0.1, HC, 0.0, h - 0.45, "stone dark")
    keep_floor(steps, rng, -hw, hw, y1 - 0.1, HC, 6, 2, h - 0.6, h, ("stone light", "stone"))
    run = (y1 - y0) / n
    for k in range(n):                                                       # tread k is centred on the ramp collider: +-half a riser
        z = (k + 0.5) * h / n
        for a, c in split(-hw, hw, rng):
            cbox(steps, a + 0.03, c - 0.03, y0 + run * k, y0 + run * (k + 1) + 0.3, max(0.0, z - 1.5), z, "stone light" if k % 2 else "stone", 0.12, gray(rng, 0.96, 1.08))
    yp, yl, rail = s_["pier_y"], y1 - 1.0, s_["rail"]
    for sx in (-1, 1):
        xa, xb = sorted((sx * hw, sx * (hw + cw)))
        xm = (xa + xb) / 2
        za, zb = LY.kstair_z(yp) + rail - 0.5, LY.kstair_z(yl) + rail - 0.5
        side_blocks(ck, rng, xa, xb, [(yp - 0.1, 0.0), (yl, 0.0), (yl, zb), (yp - 0.1, za)], 1.5)
        side_blocks(ck, rng, xa, xb, [(yl, 0.0), (HC, 0.0), (HC, h + rail - 0.5), (yl, h + rail - 0.5)], 1.55)
        cbeam(ck, V((xm, yp - 0.2, za + 0.22)), V((xm, yl + 0.3, zb + 0.3)), cw + 0.4, 0.5, "stone light", 0.14)
        cbox_y(ck, xa - 0.2, xb + 0.2, yl, HC, h + rail - 0.5, h + rail, "stone light", 0.14)
        for ya, yb, top, foot in ((y0 + 0.1, yp, s_["pier"], 0.0), (yl - 0.2, yl + 2.0, h + rail + 0.7, h - 2.0)):       # foot pier with the lantern, newel at the landing
            xs = (xa - 0.2, xb + 0.2)
            m = max(2, round((top - 0.6 - foot) / 1.5))
            for k in range(m):
                e = 0.12 if k == 0 and foot == 0.0 else 0.0
                cbox(ck, xs[0] - e, xs[1] + e, ya - e, yb + e, foot + (top - 0.6 - foot) * k / m + 0.03, foot + (top - 0.6 - foot) * (k + 1) / m - 0.02, "stone" if k % 2 else "stone light", 0.22, gray(rng, 0.94, 1.08))
            cbox(ck, xs[0] - 0.2, xs[1] + 0.2, ya - 0.2, yb + 0.2, top - 0.6, top, "stone light", 0.2, gray(rng, 1.0, 1.08))
        stair_lantern(lan, panes, xm, (y0 + yp) / 2, s_["pier"])
        ba, bb = sorted((sx * b["x0"], sx * b["x1"]))
        buttress(bt, rng, ba, bb, h, [(b["d0"], b["mid"]), (b["d1"], b["top"])])
        ba, bb = sorted((sx * b["cx0"], sx * b["cx1"]))
        buttress(bt, rng, ba, bb, 0.0, [(b["cd"], b["ctop"])])
    return [core, steps, ck, bt, lan, panes], "ramp 16 wide under the treads (31 degrees), landing 6 deep at 6, solid cheek walls with foot piers and lantern posts, two tall buttresses beside the portal and two low ones at the corners, all outside the swing of the portal leaves"


def make_keep_front_turret():
    rng = random.Random(201)
    st, trim, tiles, gold, ban = CP("stones", seed=201), CP("trim", seed=202), CP("tiles", seed=203), CP("finial", seed=204), CP("banners", seed=205)
    q = LY.KFRONT
    move, n, rb, rows = Tr(0, q["y"], 0), 12, 4.25, 6
    tn = math.tan(math.pi / n)
    with st.at(move), trim.at(move), tiles.at(move), gold.at(move), ban.at(move):
        for i in range(n):
            a = 30 * i
            fr = around(a)
            with st.at(fr), trim.at(fr):
                hw = rb * tn
                for r in range(rows):
                    z0, z1 = r * q["h"] / rows, (r + 1) * q["h"] / rows
                    if a in (30, 90, 150, 210, 330) and r == 3:             # dark arched slits beside the banner and towards the roof
                        st.box(-hw, hw, -rb + 0.3, -2.0, z0, z1, "iron")
                        for sx in (-1, 1):
                            lo, hi = sorted((sx * 0.42, sx * hw))
                            st.box(lo, hi, -rb - 0.1, -2.0, z0, z1, "stone light")
                        continue
                    cbox(st, -hw + 0.03, hw - 0.03, -rb, -2.0, z0 + 0.03, z1 - 0.03, rng.choice(STONES), 0.2, gray(rng))
                st.box(-(rb - 0.2) * tn, (rb - 0.2) * tn, -rb + 0.2, -1.0, 0.0, q["h"], "stone dark", skip=("-z", "+z"))
                out = a in (240, 270, 300)                                  # over the parapet: stepped corbel down to the wall
                bands = [(0.0, 0.5, rb + 0.3, "stone light"), (q["h"] - 0.8, q["h"] + 0.1, rb + 0.35, "stone light"), (5.62, 6.1, rb + 0.22, "stone light")]
                if out:
                    bands += [(-1.0, 0.0, rb + 0.3, "stone light"), (-2.1, -1.0, rb - 0.25, "stone"), (-3.1, -2.1, rb - 0.85, "stone dark")]
                for z0, z1, rr, cell in bands:
                    cbox(trim, -rr * tn, rr * tn, -rr, -2.3, z0, z1, cell, 0.18, gray(rng, 0.98, 1.06))
        m, E, ze, zp, tt = 12, q["eave"], q["h"] - 0.1, q["z1"], 0.45
        zt = ze + (zp - ze) * (E - tt) / E
        nrm, tm = V((0, -(zp - ze), E)).normalized(), math.tan(math.pi / m)
        for k in range(m):
            with tiles.at(around(360 / m * k)), trim.at(around(360 / m * k)):
                h, t = E * tm, tt * tm
                tile_slab(tiles, V((-h, -E, ze)), V((h, -E, ze)), V((t, -tt, zt)), V((-t, -tt, zt)), 6, 1, nrm, rng, lip=0.5)
                cbeam(trim, V((-h, -E, ze - 0.05)), V((h, -E, ze - 0.05)), 0.55, 0.55, "oak dark", 0.12, nrm)
                trim.poly([V((-h, -E + 0.05, ze - 0.1)), V((h, -E + 0.05, ze - 0.1)), V((t, -tt, ze - 0.05)), V((-t, -tt, ze - 0.05))], "plank", -Z)
                cbeam(trim, V((h, -E - 0.02, ze + 0.1)), V((t, -tt, zt + 0.2)), 0.5, 0.5, "roof blue dark", 0.12, Z)
        top = Tr(0, 0, zt - 0.2) @ Matrix.Scale(0.8, 4)
        with gold.at(top), ban.at(top):
            finial(gold, ban, 0.0, tt)
        banner(ban, 0.0, -rb - 0.1, 3.9, 8.0, 1.9, 13.4, 0.8, 3.4)
    return [st, trim, tiles, gold, ban], "one box behind the parapet up to the merlon tops, an octagon of four crossed boxes above it and two smaller stacks inside the cone; the mesh swallows the middle merlon of the front; not enterable; corbel, banner, finial and pennant never collide"


# ================================================================ registry
KIT = {
    "wall": (make_wall, "Crown castle wall, one 16 stud cell: light grey stone blocks, plinth, arrow slit, crenellated front parapet, 9 wide walkway at 16 studs, low rear parapet", ("wall", "battlement")),
    "corner": (make_corner, "Crown castle wall corner, one cell: turns the walkway by 90 degrees (from -X to +Y), outer sides -Y and +X with merlons", ("wall", "corner", "battlement")),
    "gate": (make_gate, "Crown castle gate, two cells (32 wide): arched passage 12 wide and 14 clear with a portcullis lattice hanging in the arch (visual only), walkway deck above, two lion banners, two lit braziers", ("wall", "gate", "battlement")),
    "stair": (make_stair, "Crown castle stair, wall cell plus stair cell behind it: twelve chunky stone steps from the courtyard up to the walkway at 16 studs", ("wall", "stairs", "battlement")),
    "tower-base": (make_base, "Crown castle tower base, one cell, 16 high: enterable 13 x 13 room, arched 9 x 12.2 doorway for the watchtower door, ladder to the walkway storey", ("tower", "enterable")),
    "tower-mid": (make_mid, "Crown castle tower middle, 16 high: floor with hatch, ladder, two large lion banners, side doorways for the walkway that are walled up with lit windows in upper storeys", ("tower", "window")),
    "tower-crown": (make_crown, "Crown castle tower crown, 16 high: overhanging crenellated lookout on corbels with a timber lantern storey, plaster frieze and lit windows", ("tower", "battlement")),
    "round-base": (make_round_base, "Crown castle round tower base, 16 high, outer radius 11 on one cell: enterable round room (clear radius 8) with a stone stair along the wall, three possible openings (wall, ground door with an open oak leaf or walled up), clear slit windows", ("tower", "enterable", "round", "stairs", "window")),
    "round-mid": (make_round_mid, "Crown castle round tower middle, 16 high: deck with stairwell and rail, stone stair along the wall, up to three walkway doorways, clear slit windows, lion banner", ("tower", "enterable", "round", "stairs", "window")),
    "round-crown": (make_round_crown, "Crown castle round tower crown: overhanging lookout on corbels with a parapet and twelve merlons, open to the sky or under the cone roof", ("tower", "battlement", "round")),
    "round-roof": (make_round_roof, "Crown castle round tower roof: blue twelve-sided cone roof on six oak posts, gold finial and blue pennant", ("tower", "roof", "round")),
    "keep-base": (make_keep_base, "Crown castle keep hall, 2 x 2 cells (32 x 32), 16 high: enterable 28 x 28 hall with a large arched double portal (two opening oak leaves), stone stair along the side wall, arched windows with clear panes, lion banners", ("keep", "enterable", "stairs", "window", "openable")),
    "keep-mid": (make_keep_mid, "Crown castle keep middle storey, 2 x 2 cells, 16 high: plank floor with stairwell and rail, stone stair on the same side in every storey, arched windows with clear panes, two large lion banners", ("keep", "enterable", "stairs", "window")),
    "keep-crown": (make_keep_crown, "Crown castle keep crown: flat walkable stone roof on corbels with parapet and merlons, reached by the stair; the four corners carry keep-turret", ("keep", "battlement")),
    "keep-turret": (make_keep_turret, "Crown castle keep corner turret: small round decorative turret with a blue cone roof, gold finial and blue pennant, one on each corner of the keep crown", ("keep", "turret", "roof", "round")),
    "keep-plinth": (make_keep_plinth, "Crown castle keep podium, 2 x 2 cells (32 x 32), 6 high: solid stone plinth that raises the whole keep, only together with keep-stair", ("keep", "plinth")),
    "keep-stair": (make_keep_stair, "Crown castle keep outer stair, 2 x 1 cells: wide stone steps up to the raised portal with a landing, side cheek walls, two lantern posts with clear panes and stepped buttresses, only together with keep-plinth", ("keep", "stairs", "lantern")),
    "keep-front-turret": (make_keep_front_turret, "Crown castle keep central turret: tall round decorative turret above the front of the keep crown with a blue cone roof, lion banner, gold finial and blue pennant", ("keep", "turret", "roof", "round")),
    "tower-roof": (make_roof, "Crown castle tower roof: steep blue pyramid roof with chunky tiles, gold finial, blue pennant and two hanging lion banners", ("tower", "roof")),
}


def pivot_text(name):
    if name in LY.KEEP:
        return {"keep-base": "centre of the 2 x 2 occupied cells, ground z = 0; portal and outside at -Y (glTF +Z); the meshes Leaf1 and Leaf2 pivot at their hinge foot",
                "keep-turret": "centre of the 16 x 16 corner cell of the crown, z = 0 is the deck of the crown; the turret stands over the corner (-X, -Y), so its yaw picks the corner",
                "keep-plinth": "centre of the 2 x 2 cells of the keep, ground z = 0; its top (z = 6) carries the ground of keep-base",
                "keep-stair": "centre of the two cells in front of the portal, ground z = 0; the keep is at +Y, the foot of the stair and the outside at -Y (glTF +Z)",
                "keep-front-turret": "centre of the 2 x 2 cells of the keep, z = 0 is the deck of the crown; the turret stands over the front parapet (-Y, glTF +Z), same yaw as the keep"}.get(
            name, "centre of the 2 x 2 occupied cells, z = 0 is the top of the own floor slab; stack at multiples of 16 studs with the yaw of the base; front at -Y (glTF +Z)")
    if name in LY.TOWERS and not name.endswith("base"):
        return "centre of the 16 x 16 cell, z = 0 is the top of the own floor slab (" + ("round-roof: 16 above the deck of the crown" if name in LY.ROUND else "tower-roof: the top of the crown") + "); stack at multiples of 16 studs with the yaw of the base"
    return {"gate": "centre of the two occupied cells (between them), ground z = 0", "stair": "centre of the two occupied cells (wall cell in front, stair cell behind), ground z = 0"}.get(
        name, "centre of the 16 x 16 cell, ground z = 0") + "; outside of the castle at -Y (glTF +Z)" + ("; the door is on this side" if name == "tower-base" else "; openings at +X, +Y and -X, stair at -Y" if name == "round-base" else "")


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
    mod = LY.modules()[name]
    hinge = {lf["name"]: (lf["hinge_x"] * S, LY.KDOOR["mount_y"] * S, LY.FLOOR * S) for lf in mod["openable"]["leaves"]} if mod.get("openable") else {}
    for p in parts:
        b.module(p.name, [p.emit(b.a, occ)], hinge.get(p.name, (0, 0, 0)), (1, 1, 1), "glow" if p.glow else "wall")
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
    if name in LY.ROUND:
        spec["round"] = {"clearRadiusStuds": LY.RI, "outerRadiusStuds": LY.RO, "note": "wider than the cell: the shell swallows the ends of the walls at the sides flagged wall"}
        if name in LY.GLASS_PARTS:
            spec["glassParts"] = LY.GLASS_PARTS[name]
            spec["openingAnglesDeg"] = list(LY.ROUND_OPEN)
    if name in LY.KEEP and name in LY.GLASS_PARTS:
        spec["glassParts"] = LY.GLASS_PARTS[name]
    if mod.get("openable"):
        op, k = mod["openable"], LY.KDOOR
        spec["openable"] = {"record": "exactly one", "id": op["id"], "clearWidthStuds": k["w"], "clearHeightStuds": round(LY.KDOOR_ZTOP - LY.FLOOR, 2), "leaves": [dict(name=lf["name"], hingeX=lf["hinge_x"], runsX=lf["run"], hingeSign=lf["sign"], length=k["len"], back=k["back"]) for lf in op["leaves"]],
                            "pivot": "each Leaf module pivots at the hinge foot", "swing": "outward", "doc": "docs/OPENABLES.md"}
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
