"""Crown townhouse (env-crown-townhouse-*): a two-storey half-timbered town house with a low wing, a lean-to porch and a blue
tiled roof, in a bright flat-colour toy style. Plan, clearances and placement: docs/CROWN-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_kit.py -- \
      [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>         (export GLB with COLOR_0, validate, four renders)
  ... --python tools/gen/crown_kit_preview.py   (assembled house renders)
  py -I tools/gen/crown_kit_layout.py --check   (door swing, passage, headroom)

Geometry only from code: nothing is traced or textured from a reference image. No texture, no UV trim: every face cell name is a flat
palette colour and the vertex attribute `Col` carries sRGB(colour x AO x tint); lit panes and lanterns are separate `_Neon` meshes.
Authored in studs, z up, ground z = 0, front (door gable) = -Y. The shell, roof and props modules share the origin (middle of the main
body) and are placed at the identity; the door has its pivot at the hinge.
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

import crown_kit_layout as LY  # noqa: E402
PILLAR = LY.PILLAR
from crown_kit_geo import (CP, LIN, WHITE, Op, S, Tr, V, X, Y, Z, Rz, YO, YT, cbeam, cbox, cbox_y, cpost, lit_window,  # noqa: E402
                           planks, planter, shade, tile_slab, wall_faces, wall_lantern)

GEN = "tools/gen/crown_kit.py"
W, D, TW, FLOOR, PLINTH, H1, UP1, JET = LY.W, LY.D, LY.TW, LY.FLOOR, LY.PLINTH, LY.H1, LY.UP1, LY.JET
WG, DR, PS, PO = LY.WING, LY.DOOR, LY.PASS, LY.PORCH
PITCH = math.radians(LY.PITCH_MAIN)
TAN = math.tan(PITCH)
UP_Y0, UP_Y1, DOOR_ZTOP = LY.UP_Y0, LY.UP_Y1, LY.DOOR_ZTOP
DOOR_R = (DR["w"] ** 2 / 4 + DR["rise"] ** 2) / (2 * DR["rise"])
DOOR_ZC = DOOR_ZTOP - DOOR_R


# ================================================================ wall frames
def place(side, cx, cy, Wd, Dd):
    """Matrix wall frame (x along the wall, +y outwards, outer plane y = 0) -> house frame, for a rectangle of Wd x Dd about (cx, cy)."""
    if side == "front":
        return Tr(cx, cy - Dd / 2, 0) @ Rz(180)
    if side == "back":
        return Tr(cx, cy + Dd / 2, 0) @ Rz(0)
    if side == "right":
        return Tr(cx + Wd / 2, cy, 0) @ Rz(-90)
    return Tr(cx - Wd / 2, cy, 0) @ Rz(90)


def fx(side, u, cx, cy):
    """Wall-frame x of the world coordinate u along the wall (x for front / back, y for the sides)."""
    return {"front": cx - u, "back": u - cx, "right": cy - u, "left": u - cy}[side]


def span(side, u0, u1, cx, cy):
    a, b = sorted((fx(side, u0, cx, cy), fx(side, u1, cx, cy)))
    return a, b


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


def stone_course(p, x0, x1, y0, y1, z0, z1, rng, lo=2.2, hi=3.6, cell="stone", skip=()):
    """Row of chunky chamfered stone blocks along x (skip: (a, b) ranges left out)."""
    x = x0
    while x < x1 - 0.2:
        ln = min(rng.uniform(lo, hi), x1 - x)
        if x1 - (x + ln) < 1.2:
            ln = x1 - x
        a, b = x + 0.04, x + ln - 0.04
        if not any(s[0] < (a + b) / 2 < s[1] for s in skip):
            t = rng.uniform(0.9, 1.08)
            cbox(p, a, b, y0, y1, z0, z1, cell if rng.random() > 0.2 else "stone light", 0.28, (t, t, t))
        x += ln


# ================================================================ shell
def make_shell():
    rng = random.Random(11)
    walls, stone = CP("walls", seed=11), CP("stone", seed=12)
    tm, tw, inn = CP("timber-main", seed=13), CP("timber-wing", seed=14), CP("interior", seed=15)
    glow = CP("windows", glow="amber", seed=16)
    stone_w, tp = CP("stone-wing", seed=18), CP("timber-porch", seed=19)
    zg = [(0.0, PLINTH, "stone dark"), (PLINTH, H1, "plaster")]
    wz = [(0.0, PLINTH, "stone dark"), (PLINTH, WG["top"], "plaster")]

    # ------------------------------------------------------------ main body ground storey
    ops = {
        "front": [Op("arch", -DR["w"] / 2, DR["w"] / 2, FLOOR, DOOR_ZTOP + 0.6, "stone", zs=DR["side"], R=DOOR_R, zc=DOOR_ZC)],
        "right": [Op("window", *span("right", -9.6, -6.4, 0, 0), 5.8, 10.4)],
        "back": [Op("window", *span("back", -8.6, -5.4, 0, 0), 5.8, 10.4)],
        "left": [Op("window", *span("left", PS["y0"], PS["y1"], 0, 0), FLOOR, PS["h"] + FLOOR, "plaster", sill=False)],
    }
    for side in ("front", "right", "back", "left"):
        Lw = W if side in ("front", "back") else D
        with walls.at(place(side, 0, 0, W, D)):
            wall_faces(walls, Lw, ops[side], 0.0, H1, zg, inner_cell="plaster in", grid_x=[v for o in ops[side] for v in (o.x0 - 0.8, o.x1 + 0.8)])
    # windows (frames, lattice and lit panes)
    for side, wl in (("right", ops["right"]), ("back", ops["back"])):
        with tm.at(place(side, 0, 0, W, D)), glow.at(place(side, 0, 0, W, D)):
            for o in wl:
                lit_window(tm, glow, o.x0, o.x1, o.z0, o.z1)
    # corner posts, plates and brackets of the ground storey
    for sx in (-1, 1):
        for sy in (-1, 1):
            cpost(tm, sx * (W / 2 - 0.55), sy * (D / 2 - 0.55) + (0.0), PLINTH, H1 - 0.3, 1.9, 1.9, "oak dark", 0.3)
    for side in ("right", "back", "left"):
        Lw = W if side == "back" else D
        with tm.at(place(side, 0, 0, W, D)):
            if side == "right":
                cbox(tm, -Lw / 2 - 0.5, Lw / 2 + 0.6, -0.5, 1.4, 13.9, 16.3, "oak", 0.35)               # jetty beam wraps the side
                for yw in (-12.0, -4.0, 4.0, 12.0):                                                      # bracket knees under it
                    plate_yz(tm, [(0.2, 11.4), (0.2, 14.0), (1.45, 14.0), (1.45, 13.4), (0.9, 12.6)], fx("right", yw, 0, 0) - 0.5, fx("right", yw, 0, 0) + 0.5, "oak dark")
            else:
                cbox(tm, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.5, 13.9, H1 - 0.1, "oak", 0.25)            # top plate
            cbox(tm, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.25, PLINTH, PLINTH + 0.9, "oak dark", 0.2)   # foot rail
            if side == "right":                                                                         # studs and braces
                for yw in (-6.5, -1.5, PO["y0"] - 0.6, PO["y1"] + 0.6):
                    x = fx("right", yw, 0, 0)
                    cpost(tm, x, 0.0, PLINTH + 0.9, 13.9, 1.1, 1.0, "oak", 0.18)
    # front: jetty, bressummer, joist ends and brackets (world frame)
    cbox(tm, -W / 2 - 0.7, W / 2 + 0.7, UP_Y0 - 0.65, UP_Y0 + 0.75, 14.0, 16.3, "oak", 0.3)
    for k in range(-3, 4):
        x = k * 3.6
        cbox_y(tm, x - 0.5, x + 0.5, UP_Y0 + 0.7, -D / 2 + 0.2, 14.3, 15.5, "oak dark", 0.2)
    walls.quad(V((-W / 2 - 0.4, UP_Y0 + 0.7, 14.3)), V((W / 2 + 0.4, UP_Y0 + 0.7, 14.3)), V((W / 2 + 0.4, -D / 2, 14.3)), V((-W / 2 - 0.4, -D / 2, 14.3)), "oak dark", -Z)
    for x in (-W / 2 + 1.6, -DR["w"] / 2 - 1.5, DR["w"] / 2 + 1.5, W / 2 - 1.6):                    # bracket knees under the jetty
        pts = [(-D / 2 - 0.1, 10.3), (-D / 2 - 0.1, 14.4), (UP_Y0 + 0.5, 14.4), (UP_Y0 + 0.5, 13.5), (UP_Y0 * 0.5 - D / 4 + 0.4, 12.3)]
        plate_yz(tm, pts, x - 0.55, x + 0.55, "oak dark")

    # ------------------------------------------------------------ stone: plinth, door arch, jambs, quoins
    for side in ("front", "right", "back", "left"):
        Lw = W if side in ("front", "back") else D
        sk = []
        if side == "front":
            sk = [(-DR["w"] / 2 - 0.2, DR["w"] / 2 + 0.2)]
        if side == "left":
            sk = [(a, b) for a, b in [span("left", PS["y0"] - 0.1, PS["y1"] + 0.1, 0, 0)]]
        with stone.at(place(side, 0, 0, W, D)):
            stone_course(stone, -Lw / 2 - 0.5, Lw / 2 + 0.5, -0.45, 0.65, 0.0, PLINTH, rng, skip=sk)
            cbox(stone, -Lw / 2 - 0.5, Lw / 2 + 0.5, -0.45, 0.95, PLINTH, PLINTH + 0.4, "stone light", 0.12) if side != "left" else None
    # door: threshold, arch ring and jambs (front frame: x mirrors, the door is symmetric)
    with stone.at(place("front", 0, 0, W, D)):
        w2 = DR["w"] / 2
        cbox(stone, -w2 - 1.0, w2 + 1.0, -1.0, 2.3, 0.0, 0.55, "stone light", 0.1)
        cbox(stone, -w2, w2, -1.0, 0.0, 0.0, FLOOR + 0.05, "stone", 0.05)
        # arch ring: radial stone blocks around the segmental arch
        n = 11
        a_l = math.atan2(DR["side"] - DOOR_ZC, -w2)
        a_r = math.atan2(DR["side"] - DOOR_ZC, w2)
        ri, ro = DOOR_R - 0.05, DOOR_R + 1.05
        for i in range(n):
            t0, t1 = a_l + (a_r - a_l) * i / n, a_l + (a_r - a_l) * (i + 1) / n
            pts = [V((r * math.cos(t), 0, DOOR_ZC + r * math.sin(t))) for r, t in ((ri, t0), (ro, t0), (ro, t1), (ri, t1))]
            t = 0.92 + 0.12 * (i % 3) / 2
            _arch_block(stone, *pts, -0.4, 0.55, (t, t, t), "stone" if i % 2 else "stone light")
        for sx in (-1, 1):                              # jamb blocks beside the arch (stacked ashlar)
            xs0, xs1 = (w2 + 0.0, w2 + 1.05) if sx > 0 else (-w2 - 1.05, -w2)
            z = FLOOR
            while z < DR["side"] - 0.2:
                hh = min(rng.uniform(1.6, 2.4), DR["side"] - z)
                t = rng.uniform(0.9, 1.06)
                cbox(stone, xs0 + 0.02, xs1 - 0.02, -0.4, 0.55, z + 0.03, z + hh - 0.03, "stone" if int(z * 3) % 2 else "stone light", 0.2, (t, t, t))
                z += hh
        # chunky stacks of ashlar against the plinth on both sides of the door
        for sx, ex_ in ((1, 3.8), (-1, 2.9)):
            x0 = sx * (w2 + 1.6)
            for c, hh in enumerate((2.5, 2.1)):
                z0 = PLINTH + 0.4 + (0.0 if c == 0 else 2.5)
                wdt = ex_ - 0.5 * c
                a, b = sorted((x0, x0 + sx * wdt))
                cbox(stone, a, b, -0.45, 1.0, z0, z0 + hh - 0.05, "stone light" if c == 0 else "stone", 0.28)
    # right-front corner pillar: chunky stacked ashlar, dimensions from the layout (outside the wall shell)
    pz = PILLAR["z0"]
    for c, (wdt, hh) in enumerate(PILLAR["courses"]):
        t = (0.96, 0.96, 0.96) if c % 2 else (1.04, 1.04, 1.04)
        cbox(stone, PILLAR["x1"] - wdt, PILLAR["x1"], PILLAR["y0"] + 0.15 * c, PILLAR["y1"], pz, pz + hh - 0.06, "stone light" if c % 2 == 0 else "stone", 0.34, t)
        pz += hh
    cbox(stone, PILLAR["x1"] - PILLAR["courses"][-1][0] - 0.25, PILLAR["x1"] + 0.25, PILLAR["y0"] + 0.1, PILLAR["y1"], pz - 0.06, pz + 0.5, "stone dark", 0.2)
    # ------------------------------------------------------------ upper storey (sealed, jettied)
    tm_main, tm = tm, CP("timber-upper", seed=17)
    tu = tm
    cxu, cyu, Du = 0.0, -1.0, UP_Y1 - UP_Y0
    zu = [(H1, UP1, "plaster")]
    ops_u = {
        "front": [Op("window", -2.9, 2.9, 18.4, 22.2)],
        "right": [Op("window", *span("right", 6.4, 9.6, cxu, cyu), 18.4, 22.2)],
        "back": [Op("window", *span("back", -8.6, -5.4, cxu, cyu), 18.4, 22.2), Op("window", *span("back", 5.4, 8.6, cxu, cyu), 18.4, 22.2)],
        "left": [Op("window", *span("left", 7.4, 10.6, cxu, cyu), 18.4, 22.2)],
    }
    for side in ("front", "right", "back", "left"):
        Lw = W if side in ("front", "back") else Du
        with walls.at(place(side, cxu, cyu, W, Du)):
            wall_faces(walls, Lw, ops_u[side], H1, UP1, zu, inner_cell=None, grid_x=[v for o in ops_u[side] for v in (o.x0 - 0.8, o.x1 + 0.8)])
        with tm.at(place(side, cxu, cyu, W, Du)), glow.at(place(side, cxu, cyu, W, Du)):
            for o in ops_u[side]:
                lit_window(tm, glow, o.x0, o.x1, o.z0, o.z1)
            sill, rail, plate = (16.2, 17.5), (22.6, 23.5), (UP1 - 1.3, UP1 - 0.05)
            cbox(tm, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.35, sill[0], sill[1], "oak", 0.25)
            cbox(tm, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.35, plate[0], plate[1], "oak dark", 0.25)
            cpost(tm, -Lw / 2 + 0.75, 0.0, H1, UP1, 1.5, 1.3, "oak dark", 0.25)
            cpost(tm, Lw / 2 - 0.75, 0.0, H1, UP1, 1.5, 1.3, "oak dark", 0.25)
            if side == "front":
                cbox(tm, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.2, rail[0], rail[1], "oak dark", 0.2)
                for x in (-7.2, 7.2):
                    cpost(tm, x, 0.0, sill[1], plate[0], 1.0, 0.9, "oak", 0.18)
                for sx in (-1, 1):
                    cbeam(tm, V((sx * 12.0, 0.0, sill[1] + 0.2)), V((sx * 8.8, 0.0, rail[0] - 0.3)), 0.9, 0.8, "oak", 0.15, Y)
            else:
                nst = max(2, round(Lw / 12.0))
                xs = [-Lw / 2 + 0.75 + (Lw - 1.5) * i / nst for i in range(nst + 1)]
                for i, (a, b) in enumerate(zip(xs, xs[1:])):
                    if i > 0:
                        cpost(tm, a, 0.0, sill[1], plate[0], 1.7, 1.2, "oak", 0.25)
                    if i > 0 or side == "left" or any(o.x0 - 1.2 < (a + b) / 2 < o.x1 + 1.2 for o in ops_u[side]):
                        continue                                                                          # one diagonal per wall, in the first bay
                    lo, hi = (a + 0.6, b - 0.6) if i % 2 == 0 else (b - 0.6, a + 0.6)
                    cbeam(tm, V((lo, 0.0, sill[1] + 0.15)), V((hi, 0.0, plate[0] - 0.15)), 1.3, 1.0, "oak", 0.2, Y)
    tm = tm_main
    # ------------------------------------------------------------ left wing
    cx, cy, Ww, Dw = WG["cx"], WG["cy"], WG["W"], WG["D"]
    ops_w = {
        "front": [Op("window", *span("front", cx - 2.6, cx + 2.6, cx, cy), 5.2, 10.0)],
        "left": [Op("window", *span("left", cy - 2.2, cy + 2.2, cx, cy), 6.0, 10.0)],
        "back": [Op("window", *span("back", cx - 2.2, cx + 2.2, cx, cy), 6.0, 10.0)],
    }
    for side in ("front", "left", "back"):
        Lw = Ww if side in ("front", "back") else Dw
        with walls.at(place(side, cx, cy, Ww, Dw)):
            wall_faces(walls, Lw, ops_w[side], 0.0, WG["top"], wz, inner_cell="plaster in", grid_x=[v for o in ops_w[side] for v in (o.x0 - 0.8, o.x1 + 0.8)])
        with tw.at(place(side, cx, cy, Ww, Dw)), glow.at(place(side, cx, cy, Ww, Dw)):
            for o in ops_w[side]:
                lit_window(tw, glow, o.x0, o.x1, o.z0, o.z1)
            cbox(tw, -Lw / 2 - 0.4, Lw / 2 + 0.4, -0.6, YT + 0.7, WG["top"] - 1.8, WG["top"] + 0.05, "oak", 0.3)       # eave plate
            cbox(tw, -Lw / 2 + 0.2, Lw / 2 - 0.2, -0.5, YT + 0.25, PLINTH, PLINTH + 0.9, "oak dark", 0.2)
            for x in (-Lw / 2 + 0.7, Lw / 2 - 0.7):
                cpost(tw, x, 0.0, PLINTH, WG["top"] - 1.7, 1.7, 1.5, "oak dark", 0.28)
            if side != "back":
                for x in (-Lw / 2 + 4.0, Lw / 2 - 4.0):
                    cpost(tw, x, 0.0, PLINTH + 0.9, WG["top"] - 1.8, 0.95, 0.9, "oak", 0.18)
        with stone_w.at(place(side, cx, cy, Ww, Dw)):
            stone_course(stone_w, -Lw / 2 - 0.5, Lw / 2 + 0.5, -0.45, 0.65, 0.0, PLINTH, rng)
            cbox(stone_w, -Lw / 2 - 0.5, Lw / 2 + 0.5, -0.45, 0.95, PLINTH, PLINTH + 0.4, "stone light", 0.12)

    # ------------------------------------------------------------ interior: floors, ceilings, beams
    mi = LY.MAIN_IN
    inn.quad(V((mi[0], mi[1], FLOOR)), V((mi[2], mi[1], FLOOR)), V((mi[2], mi[3], FLOOR)), V((mi[0], mi[3], FLOOR)), "floor", Z, vdir=X)
    wi = LY.WING_IN
    inn.quad(V((wi[0], wi[1], FLOOR)), V((wi[2], wi[1], FLOOR)), V((wi[2], wi[3], FLOOR)), V((wi[0], wi[3], FLOOR)), "floor", Z, vdir=X)
    for k in range(1, 9):                                          # floor board seams
        y = mi[1] + (mi[3] - mi[1]) * k / 9
        inn.quad(V((mi[0], y - 0.04, FLOOR + 0.01)), V((mi[2], y - 0.04, FLOOR + 0.01)), V((mi[2], y + 0.04, FLOOR + 0.01)), V((mi[0], y + 0.04, FLOOR + 0.01)), "oak dark", Z)
    inn.quad(V((mi[0], mi[1], LY.CEIL)), V((mi[2], mi[1], LY.CEIL)), V((mi[2], mi[3], LY.CEIL)), V((mi[0], mi[3], LY.CEIL)), "oak light", -Z, vdir=X)
    inn.quad(V((wi[0], wi[1], WG["ceil"])), V((wi[2], wi[1], WG["ceil"])), V((wi[2], wi[3], WG["ceil"])), V((wi[0], wi[3], WG["ceil"])), "oak light", -Z, vdir=X)
    for k in range(5):
        y = mi[1] + (mi[3] - mi[1]) * (k + 0.5) / 5
        cbox(inn, mi[0], mi[2], y - 0.5, y + 0.5, LY.CEIL - LY.BEAM, LY.CEIL, "oak dark", 0.18)
    for k in range(4):
        x = wi[0] + (wi[2] - wi[0]) * (k + 0.5) / 4
        cbox_y(inn, x - 0.5, x + 0.5, wi[1], wi[3], WG["ceil"] - LY.BEAM, WG["ceil"], "oak dark", 0.18)
    # inner door-step and passage reveal posts
    for yy in (PS["y0"] - 0.45, PS["y1"] + 0.45):
        cpost(inn, -W / 2 + 0.55, yy, FLOOR, PS["h"] + FLOOR, 0.9, 0.9, "oak dark", 0.18)

    # ------------------------------------------------------------ porch (open lean-to on the right wall)
    por = tp
    x0, x1, y0, y1 = PO["x0"], PO["x1"], PO["y0"], PO["y1"]
    px = PO["post_x"]
    cbox(stone, x0, x1 + 0.6, y0 - 0.2, y1 + 0.2, 0.0, 0.4, "stone light", 0.14)
    for yy in (y0 + 0.9, (y0 + y1) / 2, y1 - 0.9):
        cbox(stone, px - 1.35, px + 1.35, yy - 1.35, yy + 1.35, 0.0, 1.9, "stone", 0.3)
        cpost(por, px, yy, 1.9, PO["beam_z"] + 1.2, 2.0, 2.0, "oak dark", 0.3)
    cbox_y(por, px - 0.9, px + 0.9, y0 - 0.8, y1 + 0.8, PO["beam_z"], PO["beam_z"] + 1.35, "oak", 0.28)
    cbox_y(por, x0, x0 + 1.2, y0 - 0.8, y1 + 0.8, PO["high"] - 1.4, PO["high"] - 0.1, "oak", 0.25)
    # counter between the back posts, closed on the wall side
    ym = (y0 + y1) / 2
    cbox(por, px - 0.8, px + 0.8, ym + 0.9, y1 - 0.5, 3.8, 4.5, "oak light", 0.22)
    cbox(por, px - 0.55, px + 0.55, ym + 0.9, y1 - 0.5, 0.4, 3.8, "oak", 0.2)

    parts = [walls, stone, stone_w, tm, tu, tw, tp, inn, glow]
    parts = [p for p in dict.fromkeys(parts) if p is not None]
    col = _shell_collision()
    return parts, dict(col=col, waive="min Z", col_note=("one box per wall and per floor, none in the doorway (arched door 10 wide x 12.5 clear, leaf is the separate "
                                                          "door module), none in the main-to-wing passage (9 x 12); the upper storey is one sealed solid box; "
                                                          "windows, planters, brackets and the plinth never collide"))


def _arch_block(p, a, b, c, d, y0, y1, tint, cell):
    """Stone block of the arch ring: quad (a, b, c, d) in the x-z plane (y = 0), extruded from y0 to y1."""
    q = [(v.x, v.z) for v in (a, b, c, d)]
    p.extrude(q, y0, y1, cell, tint, ())


def _shell_collision():
    return LY.shell_boxes() + LY.porch_boxes()


# ================================================================ roof
def make_roof():
    rng = random.Random(70)
    ft = CP("frame", seed=71)
    stone = CP("chimney", seed=72)
    tl, tr_, tw_ = CP("tiles-main-left", seed=73), CP("tiles-main-right", seed=74), CP("tiles-wing", seed=75)
    dorm = CP("dormer", seed=76)
    glow = CP("dormer-window", glow="amber", seed=77)
    porch = CP("porch-roof", seed=78)
    mr = LY.main_roof()
    hh, xe, ze, zr, y0, y1 = mr["hh"], mr["xe"], mr["ze"], mr["zr"], mr["y0"], mr["y1"]
    dz = zr - ze
    for pt, s in ((tl, -1), (tr_, 1)):
        nrm = V((s * dz, 0, xe)).normalized()

        def P_(t, y, off, s=s):
            return V((s * xe * (1 - t), y, ze + dz * t)) + nrm * off
        rows = max(8, round(math.hypot(xe, dz) / 2.9))
        cols = max(8, round((y1 - y0) / 3.7))
        tile_slab(pt, P_(0, y0, 0), P_(0, y1, 0), P_(1, y1, 0), P_(1, y0, 0), rows, cols, nrm, rng, lip=0.62)
        # eave board along the lower edge (fascia) and thick soffit
        a, b = P_(0, y0 - 0.05, 0.1), P_(0, y1 + 0.05, 0.1)
        cbeam(ft, a - nrm * 0.25, b - nrm * 0.25, 0.9, 0.6, "oak dark", 0.18, nrm)
    # ridge beams and verge boards (thick, rounded)
    cbeam(ft, V((0, y0 - 0.3, zr + 0.35)), V((0, y1 + 0.3, zr + 0.35)), 1.7, 1.5, "oak light", 0.4)
    for yy in (y0 - 0.1, y1 + 0.1):
        for s in (-1, 1):
            cbeam(ft, V((s * (xe + 0.2), yy, ze - 0.2)), V((s * 0.3, yy, zr + 0.25)), 1.35, 1.1, "oak dark", 0.3, Y)
    with ft.at(Tr(0, y0 - 0.5, zr - 0.6) @ Matrix.Rotation(math.radians(90), 4, "X")):      # carved pendant at the front apex
        ft.lathe([(0, 0), (0.45, 0), (0.45, 0.9), (0.85, 1.4), (0.3, 2.2), (0, 2.7)], 8, "oak dark")
    # gables (plaster triangles with timber), front and back
    for gy, front in ((UP_Y0 + 0.25, True), (UP_Y1 - 0.25, False)):
        out = -Y if front else Y
        tri = [V((-hh, gy, UP1)), V((hh, gy, UP1)), V((0, gy, zr - 0.3))]
        ft.poly(tri, "plaster", out)
        yt0, yt1 = (gy - 0.7, gy + 0.1) if front else (gy - 0.1, gy + 0.7)
        ymid = (yt0 + yt1) / 2
        cbox(ft, -hh - 0.4, hh + 0.4, yt0, yt1, UP1 - 0.1, UP1 + 1.3, "oak dark", 0.25)
        ft.box(-0.7, 0.7, yt0, yt1, UP1 + 1.2, zr - 1.2, "oak dark")
        zc = UP1 + 7.0
        cbox(ft, -8.4, 8.4, yt0, yt1, zc - 0.45, zc + 0.45, "oak", 0.2)                                    # collar rail
        for s_ in (-1, 1):                                                                              # two braces under the apex, post to rafters
            cbeam(ft, V((s_ * 0.6, ymid, zc + 4.6)), V((s_ * 4.4, ymid, zc + 0.5)), 0.95, yt1 - yt0, "oak", 0.17, Y)
    # ---------------------------------------------------------- chimney near the back end of the ridge
    cy_, zb = D / 2 - 7.0, zr - 5.0
    top = zr + 7.6
    z = zb
    k = 0
    while z < top - 2.6:
        hgt = 1.6
        t = 0.9 + 0.12 * ((k * 5) % 3) / 2
        cbox(stone, -3.2, 3.2, cy_ - 2.7, cy_ + 2.7, z, z + hgt - 0.05, "stone" if k % 2 else "stone light", 0.22, (t, t, t))
        z += hgt
        k += 1
    cbox(stone, -3.8, 3.8, cy_ - 3.25, cy_ + 3.25, top - 2.6, top - 1.55, "stone dark", 0.28)
    cbox(stone, -3.1, 3.1, cy_ - 2.6, cy_ + 2.6, top - 1.55, top - 0.7, "stone", 0.22)
    for dx_ in (-1.2, 1.2):
        stone.lathe([(0, top - 0.7), (1.0, top - 0.7), (0.85, top + 0.3), (1.0, top + 1.1), (0.7, top + 1.5), (0, top + 1.5)], 8, "stone dark", WHITE, Tr(dx_, cy_, 0))
    # ---------------------------------------------------------- wing roof (ridge along x, slopes to front and back)
    cx, cy, Ww, Dw = WG["cx"], WG["cy"], WG["W"], WG["D"]
    wr = LY.wing_roof()
    wt, hy, wze, wzr, wx0, wx1 = wr["wt"], wr["hy"], wr["ze"], wr["zr"], wr["x0"], wr["x1"]
    wdz = wzr - wze
    for s in (-1, 1):                              # s = -1: front slope (-Y), s = +1: back slope
        nrm = V((0, s * wdz, hy)).normalized()

        def Q_(t, x, off, s=s):
            return V((x, cy + s * hy * (1 - t), wze + wdz * t)) + nrm * off
        rows = max(5, round(math.hypot(hy, wdz) / 2.9))
        cols = max(5, round((wx1 - wx0) / 3.7))
        tile_slab(tw_, Q_(0, wx0, 0), Q_(0, wx1, 0), Q_(1, wx1, 0), Q_(1, wx0, 0), rows, cols, nrm, rng, lip=0.62)
        a, b = Q_(0, wx0 - 0.05, 0.1), Q_(0, wx1, 0.1)
        cbeam(ft, a - nrm * 0.25, b - nrm * 0.25, 0.9, 0.6, "oak dark", 0.18, nrm)
    cbeam(ft, V((wx0 - 0.3, cy, wzr + 0.3)), V((wx1, cy, wzr + 0.3)), 1.5, 1.3, "oak light", 0.35)
    for s in (-1, 1):
        cbeam(ft, V((wx0 + 0.05, cy + s * (hy + 0.15), wze - 0.15)), V((wx0 + 0.05, cy, wzr + 0.2)), 1.2, 1.0, "oak dark", 0.28, X)
    gx = cx - Ww / 2 + 0.25                        # wing end gable
    ft.poly([V((gx, cy - Dw / 2, WG["top"])), V((gx, cy + Dw / 2, WG["top"])), V((gx, cy, wzr - 0.3))], "plaster", -X)
    cbox_y(ft, gx - 0.5, gx + 0.1, cy - Dw / 2 - 0.4, cy + Dw / 2 + 0.4, WG["top"] - 0.1, WG["top"] + 1.1, "oak dark", 0.22)
    ft.box(gx - 0.55, gx + 0.1, cy - 0.5, cy + 0.5, WG["top"] + 1.0, wzr - 1.0, "oak dark")
    for s in (-1, 1):
        cbeam(ft, V((gx - 0.2, cy + s * 0.3, wzr - 3.0)), V((gx - 0.2, cy + s * 4.6, WG["top"] + 1.1)), 0.9, 0.7, "oak", 0.15, X)
    # ---------------------------------------------------------- dormer on the front wing slope
    dg = LY.dormer()
    dxc, hw, yw, z_slope, ztop, s_wall = dg["xc"], dg["hw"], dg["yw"], dg["z_slope"], dg["ztop"], dg["wall"]
    dorm.poly([V((dxc - hw, yw, z_slope - 0.2)), V((dxc + hw, yw, z_slope - 0.2)), V((dxc + hw, yw, ztop)), V((dxc - hw, yw, ztop))], "plaster", -Y)
    # window in the dormer front (lit, framed)
    wx0_, wx1_, wz0, wz1 = dxc - 2.5, dxc + 2.5, z_slope + 1.0, z_slope + dg["h"] - 0.9
    cbox_y(dorm, dxc - hw - 0.45, dxc - hw + 0.65, yw - 0.5, yw + 0.1, z_slope - 0.2, ztop + 0.1, "oak dark", 0.18)
    cbox_y(dorm, dxc + hw - 0.65, dxc + hw + 0.45, yw - 0.5, yw + 0.1, z_slope - 0.2, ztop + 0.1, "oak dark", 0.18)
    cbox(dorm, wx0_ - 0.5, wx1_ + 0.5, yw - 0.55, yw + 0.1, wz1, wz1 + 0.6, "oak dark", 0.15)
    cbox(dorm, wx0_ - 0.5, wx1_ + 0.5, yw - 0.6, yw + 0.1, wz0 - 0.55, wz0, "oak", 0.15)
    cbox_y(dorm, wx0_ - 0.5, wx0_, yw - 0.55, yw + 0.1, wz0, wz1, "oak dark", 0.12)
    cbox_y(dorm, wx1_, wx1_ + 0.5, yw - 0.55, yw + 0.1, wz0, wz1, "oak dark", 0.12)
    cbox_y(dorm, dxc - 0.15, dxc + 0.15, yw - 0.6, yw + 0.1, wz0, wz1, "oak dark", 0.06)
    cbox(dorm, wx0_, wx1_, yw - 0.6, yw + 0.1, (wz0 + wz1) / 2 - 0.15, (wz0 + wz1) / 2 + 0.15, "oak dark", 0.06)
    glow.poly([V((wx0_, yw - 0.3, wz0)), V((wx1_, yw - 0.3, wz0)), V((wx1_, yw - 0.3, wz1)), V((wx0_, yw - 0.3, wz1))], "sky", -Y)
    glow.poly([V((wx0_, yw - 0.3, wz0)), V((wx1_, yw - 0.3, wz0)), V((wx1_, yw - 0.3, wz1)), V((wx0_, yw - 0.3, wz1))], "sky", Y)
    s_hit = (wzr - ztop) / wt                                   # distance from the ridge where the slope reaches the wall top
    for sx in (-1, 1):                                    # cheeks
        xw = dxc + sx * hw
        dorm.poly([V((xw, yw, z_slope - 0.2)), V((xw, yw, ztop)), V((xw, cy - s_hit - 0.1, ztop))], "plaster", X * sx)
    dzr, dy0, dy1, de = dg["dzr"], dg["dy0"], dg["dy1"], dg["de"]
    for sx in (-1, 1):
        a = V((dxc + sx * (hw + de), dy0, ztop - de * 0.9))
        b = V((dxc + sx * (hw + de), dy1, ztop - de * 0.9))
        c = V((dxc, dy1, dzr))
        d = V((dxc, dy0, dzr))
        nr = (b - a).cross(d - a)
        nr = nr if nr.dot(V((sx, 0, 1))) > 0 else -nr
        tile_slab(dorm, a, b, c, d, 4, 4, nr, rng, lip=0.5)
    cbeam(dorm, V((dxc, dy0 - 0.2, dzr + 0.25)), V((dxc, dy1, dzr + 0.25)), 0.9, 0.8, "oak light", 0.2)
    for sx in (-1, 1):
        cbeam(dorm, V((dxc + sx * (hw + de + 0.05), dy0 - 0.05, ztop - de * 0.9 - 0.1)), V((dxc, dy0 - 0.05, dzr + 0.15)), 0.75, 0.7, "oak dark", 0.18, Y)
    dorm.poly([V((dxc - hw, yw - 0.02, ztop)), V((dxc + hw, yw - 0.02, ztop)), V((dxc, yw - 0.02, dzr - 0.05))], "plaster", -Y)
    # ---------------------------------------------------------- porch roof (plank lean-to)
    x0, x1, y0p, y1p = PO["x0"], PO["x1"] + 0.8, PO["y0"] - 0.9, PO["y1"] + 0.9
    A, B_, C_, D_ = V((x1, y0p, PO["low"] + 0.35)), V((x1, y1p, PO["low"] + 0.35)), V((x0, y1p, PO["high"] + 0.25)), V((x0, y0p, PO["high"] + 0.25))
    nr = (B_ - A).cross(D_ - A)
    planks(porch, A, B_, C_, D_, 11, nr, rng, "plank", 0.3)
    for k in range(7):
        yy = y0p + 0.3 + (y1p - y0p - 0.6) * k / 6
        cbeam(porch, V((x0 + 0.1, yy, PO["high"] - 0.3)), V((x1 - 0.5, yy, PO["low"] - 0.2)), 0.8, 0.8, "oak", 0.15, Y)
    cbox_y(porch, x1 - 0.7, x1 + 0.2, y0p - 0.1, y1p + 0.1, PO["low"] - 0.9, PO["low"] + 0.4, "oak light", 0.22)
    for yy in (y0p, y1p):
        cbeam(porch, V((x0, yy, PO["high"] + 0.1)), V((x1 + 0.1, yy, PO["low"] + 0.1)), 0.95, 0.8, "oak dark", 0.22, Y)

    parts = [ft, tl, tr_, tw_, dorm, stone, porch, glow]
    return parts, dict(hull=LY.hulls(), col=[LY.porch_roof_box()],
                       waive="min Z", col_note="two convex hulls (main roof prism, wing roof prism that starts above the wing wall top and stops at the main wall plane) and one box for the porch roof above head height; chimney, dormer and ridge do not collide; all from tools/gen/crown_kit_layout.py, checked free of rooms, passage and doorway")


# ================================================================ props
def make_props():
    rng = random.Random(91)
    pr, flw, gl = CP("props", seed=92), CP("flowers", seed=93), CP("lights", glow="amber", seed=94)
    fwall, fup = CP("flowers-wall", seed=96), CP("flowers-upper", seed=97)
    pl = CP("props-left", seed=95)
    wallx = W / 2
    # banner on the right wall (faces +X), hung from an iron-capped rod under the jetty beam
    zb_top, bw, bh, point = 22.5, 9.6, 14.5, 3.6
    with pr.at(Tr(wallx + 1.9, -3.0, 0) @ Rz(-90)):
        cbox(pr, -bw / 2 - 0.9, bw / 2 + 0.9, -0.3, 0.55, zb_top, zb_top + 0.55, "oak dark", 0.15)
        for sx in (-1, 1):
            pr.lathe([(0, 0), (0.45, 0), (0.45, 0.4), (0.3, 0.8), (0, 0.9)], 8, "gold", WHITE, Tr(sx * (bw / 2 + 1.05), 0.12, zb_top + 0.27) @ Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Identity(4))
        for sx in (-1, 1):
            cbox_y(pr, sx * (bw / 2 - 0.5) - 0.2, sx * (bw / 2 - 0.5) + 0.2, 0.0, 0.5, zb_top - 0.3, zb_top + 0.1, "gold dark", 0.05)
        out = [(-bw / 2, zb_top), (bw / 2, zb_top), (bw / 2, zb_top - bh + point), (0, zb_top - bh), (-bw / 2, zb_top - bh + point)]
        inn_ = [(-bw / 2 + 0.55, zb_top - 0.4), (bw / 2 - 0.55, zb_top - 0.4), (bw / 2 - 0.55, zb_top - bh + point + 0.28), (0, zb_top - bh + 0.8), (-bw / 2 + 0.55, zb_top - bh + point + 0.28)]
        pr.extrude(out, 0.12, 0.4, "gold")
        pr.extrude(inn_, 0.38, 0.62, "banner blue", skip=("-y",))
        zc = zb_top - 5.4
        lion = pr.at(Tr(0, 0, zc) @ Matrix.Scale(1.5, 4) @ Tr(0, 0, -zc))
        lion.__enter__()
        # lion head in gold: mane, face, ears, cheeks, eyes and nose
        mane = []
        for i in range(16):
            r = 2.25 if i % 2 == 0 else 1.75
            a = 2 * math.pi * i / 16
            mane.append((r * math.cos(a), zc + r * math.sin(a)))
        pr.extrude(mane, 0.6, 0.78, "gold dark", skip=("-y",))
        face = [(1.25 * math.cos(2 * math.pi * i / 12), zc - 0.1 + 1.3 * math.sin(2 * math.pi * i / 12)) for i in range(12)]
        pr.extrude(face, 0.76, 0.95, "gold", skip=("-y",))
        for sx in (-1, 1):
            ear = [(sx * 0.9 + 0.55 * math.cos(2 * math.pi * i / 8), zc + 1.45 + 0.55 * math.sin(2 * math.pi * i / 8)) for i in range(8)]
            pr.extrude(ear, 0.74, 0.92, "gold", skip=("-y",))
            pr.extrude([(sx * 0.35, zc + 0.25), (sx * 0.85, zc + 0.35), (sx * 0.85, zc + 0.05), (sx * 0.4, zc + 0.0)], 0.94, 1.02, "banner blue", skip=("-y",))
            pr.extrude([(sx * 0.9, zc - 0.55), (sx * 1.35, zc - 0.35), (sx * 1.35, zc - 0.95), (sx * 0.9, zc - 0.95)], 0.93, 1.0, "gold dark", skip=("-y",))
        pr.extrude([(-0.4, zc - 0.25), (0.4, zc - 0.25), (0.0, zc - 0.75)], 0.94, 1.03, "banner blue", skip=("-y",))
        pr.extrude([(-0.5, zc - 1.05), (0.5, zc - 1.05), (0.4, zc - 1.25), (-0.4, zc - 1.25)], 0.94, 1.0, "banner blue", skip=("-y",))
        lion.__exit__(None, None, None)
    # lanterns beside the door (wall plane y = -D/2 + 0.25) and one on the porch post side
    wall_lantern(pr, gl, -DR["w"] / 2 - 2.9, -D / 2 + 0.15, 7.6, 0.0)
    wall_lantern(pr, gl, DR["w"] / 2 + 2.9, -D / 2 + 0.15, 7.6, 0.0)
    # round plaque on the wing, next to the door side
    with pr.at(Tr(-W / 2 - 2.2, -D / 2 + 0.1, 8.6)):
        pr.revolve([(0, 0), (0.95, 0), (1.05, 0.2), (0.7, 0.35), (0, 0.4)], 12, "gold dark", WHITE, m=Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Translation((0, 0, 0)))
    # barrel (left of the wing front)
    bx0, by0 = LY.BARREL["x"], LY.BARREL["y"]
    with pl.at(Tr(bx0, by0, 0) @ Matrix.Scale(1.7, 4)):
        pl.lathe([(0, 0), (1.55, 0), (1.85, 0.7), (2.1, 2.3), (1.85, 3.9), (1.55, 4.6), (0, 4.6)], 14, "barrel", WHITE)
        pl.lathe([(0, 4.6), (1.5, 4.6), (1.5, 4.75), (0, 4.75)], 14, "oak light")
        for z in (0.55, 2.3, 4.0):
            r = 1.62 + 0.45 * math.sin(math.pi * (z - 0.0) / 4.6) ** 1.0 * 0.62
            pl.lathe([(r - 0.14, z - 0.16), (r + 0.1, z - 0.16), (r + 0.1, z + 0.16), (r - 0.14, z + 0.16)], 14, "iron")
    # bench in the porch along the main wall
    bx = LY.bench_rect()
    cbox_y(pr, bx[0], bx[2], bx[1], bx[3], 2.7, 3.2, "oak light", 0.15)
    for yy in (bx[1] + 0.7, bx[3] - 0.7):
        cbox(pr, bx[0] + 0.25, bx[2] - 0.25, yy - 0.3, yy + 0.3, 0.0, 2.7, "oak", 0.12)
    # planters: wing front (on a stand), right wall, upper window box, porch tub
    pw = LY.PLANTERS
    a_, b_, c_, d_, e_, f_ = pw["wing front"]
    for xx in (a_ + 0.9, (a_ + b_) / 2, b_ - 0.9):                      # stand: legs from the ground up to the box
        cbox(pl, xx - 0.45, xx + 0.45, c_ + 0.5, d_ - 0.5, 0.0, e_ + 0.1, "oak dark", 0.12)
    cbox(pl, a_ - 0.3, b_ + 0.3, c_ + 0.3, d_ - 0.3, e_ - 0.3, e_ + 0.1, "oak dark", 0.12)
    planter(pl, a_, b_, c_, d_, e_, f_, rng=rng, flowers=("flower red", "flower orange", "flower white", "flower yellow"), full=True)
    rx0, rx1, ry0, ry1, rz0, rz1 = pw["right wall"]
    with fwall.at(Rz(90)):                                                # along the right wall: local x = world y, local y = -world x
        planter(fwall, ry0, ry1, -rx1, -rx0, rz0, rz1, rng=rng, flowers=("flower yellow", "flower orange", "flower yellow"), full=True)
    planter(fup, *pw["upper window"], rng=rng, flowers=("flower red", "flower orange", "flower white"), full=True)
    # flowers in a tub on the porch counter
    planter(flw, *pw["porch tub"], rng=rng, n=3)
    parts = [pr, pl, flw, fwall, fup, gl]
    return parts, dict(col=[], waive="min Z", col_note="no collision: banner, barrel, planters, lanterns and the porch bench are dressing (the barrel is walkable-around only by placement)")


# ================================================================ door
def make_door():
    rng = random.Random(95)
    d = CP("door", seed=96)
    iron = CP("iron", seed=97)
    w = DR["leaf_w"]
    t = DR["leaf_t"]
    top = DOOR_ZTOP - FLOOR - 0.4
    Rin = DOOR_R - 0.45

    def zt(u):                                   # arch height of the leaf at u from the hinge (door centre is at u = 5)
        xw = u - DR["w"] / 2
        v = Rin * Rin - xw * xw
        return DOOR_ZC - FLOOR + math.sqrt(max(v, 0.0))
    n = 6
    bw = w / n
    u0 = 0.25
    for i in range(n):
        a, b = u0 + i * (w - 0.25) / n + 0.04, u0 + (i + 1) * (w - 0.25) / n - 0.04
        tint = rng.uniform(0.88, 1.06)
        tt = (tint, tint * 0.97, tint * 0.93)
        prof = [(a, 0.0), (b, 0.0), (b, min(zt(b), top)), ((a + b) / 2, min(zt((a + b) / 2), top)), (a, min(zt(a), top))]
        d.extrude(prof, -t / 2, t / 2, "door wood", tt)
    # frame rails on the inside (planks hold together): two battens
    for z in (2.6, 8.0):
        cbox(d, u0 + 0.1, u0 + w - 0.35, t / 2 - 0.02, t / 2 + 0.4, z, z + 1.1, "oak dark", 0.12)
    # iron: two long strap hinges and a ring handle
    for z in (2.3, 8.2):
        cbox(iron, 0.0, 6.4, -t / 2 - 0.22, -t / 2 + 0.05, z, z + 0.55, "iron", 0.12)
        iron.lathe([(0, 0), (0.45, 0), (0.45, 0.3), (0, 0.4)], 8, "iron", WHITE, Tr(6.4, -t / 2 - 0.2, z + 0.27) @ Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi, 4, "X"))
        for k in range(3):
            iron.lathe([(0, 0), (0.22, 0), (0.18, 0.18), (0, 0.22)], 6, "gold dark", WHITE,
                       Tr(0.9 + 2.0 * k, -t / 2 - 0.25, z + 0.27) @ Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi, 4, "X"))
    hx, hz = w - 1.35, 5.2
    iron.lathe([(0, 0), (0.7, 0), (0.7, 0.18), (0, 0.22)], 10, "iron", WHITE, Tr(hx, -t / 2 - 0.2, hz) @ Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi, 4, "X"))
    for k in range(12):                                       # ring handle
        a0, a1 = 2 * math.pi * k / 12, 2 * math.pi * (k + 1) / 12
        r_ = 0.95
        cbeam(iron, V((hx + r_ * math.cos(a0), -t / 2 - 0.45, hz - 0.6 + r_ * math.sin(a0))), V((hx + r_ * math.cos(a1), -t / 2 - 0.45, hz - 0.6 + r_ * math.sin(a1))), 0.22, 0.22, "iron", 0.05)
    parts = [d, iron]
    return parts, dict(col=[], door=True, waive="min Z", col_note="no collision on the module: the studio model adds one Collider box for the closed leaf and removes it when open (docs/OPENABLES.md)")


# ================================================================ registry
KIT = {}


def reg(asset_id, desc, pivot, fn, tags=()):
    KIT[asset_id] = (desc, fn, pivot, tuple(tags))


HOUSE_PIVOT = "middle of the main body footprint, ground z = 0, door gable at -Y (glTF +Z); all house modules share this origin and are placed at the identity"
reg("env-crown-townhouse-shell", "Crown townhouse shell: two-storey cream plaster body with brown timber framing on a low grey stone plinth, jettied upper floor, "
    "arched plank-door opening, enterable ground floor and left wing joined by a 9 x 12 passage, lit windows, open lean-to porch on the right",
    HOUSE_PIVOT, make_shell, ("house", "enterable", "townhouse"))
reg("env-crown-townhouse-roof", "Crown townhouse roof: royal-blue chunky tiled main gable roof with thick ridge and verge beams, braced front gable, stone chimney, "
    "lower wing roof with a lit dormer, brown plank porch roof",
    HOUSE_PIVOT, make_roof, ("house", "roof", "townhouse"))
reg("env-crown-townhouse-props", "Crown townhouse dressing: blue banner with gold border and lion head, wall lanterns, wooden barrel, porch bench, flower planters",
    HOUSE_PIVOT, make_props, ("props", "townhouse"))
reg("env-crown-townhouse-door", "Crown townhouse door: single arched plank leaf with iron straps and ring handle, 9.6 x 12 studs",
    f"at the hinge: the hinge axis foot (x = 0, y = 0, z = 0 at the leaf bottom); the leaf extends +X, the outer face looks to -Y; mount at ({DR['hinge_x']:g}, {-D / 2 + TW / 2:g}, {FLOOR:g}) of the house", make_door, ("door", "openable", "townhouse"))


def build(asset_id, replace):
    desc, fn, pivot, tags = KIT[asset_id]
    parts, info = fn()
    parts = [p for p in parts if p.faces]
    for p in parts:
        if p.tris() > 3000:
            raise SystemExit(f"{asset_id}: mesh {p.name} has {p.tris()} triangles (> 3000), split it")
    total = sum(p.tris() for p in parts)
    title = asset_id.replace("env-", "").replace("-", " ").title()
    b = L.Build(asset_id, title, max_tris=3000 * len(parts), xy_tol=100.0,
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "crown townhouse",
                       "eldoria_waive": info.get("waive", "")})
    occ = occluder_of(parts)
    for p in parts:
        o = p.emit(b.a, occ)
        b.module(p.name, [o], (0, 0, 0), (1, 1, 1), "glow" if p.glow else "house")
    for name, a, c in info.get("col", []):
        b.col_box(name, [v * S for v in a], [v * S for v in c], parts[0].name)
    for name, pts in info.get("hull", []):
        b.col_hull(name, [Vector(q) * S for q in pts], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Plan: docs/CROWN-KIT.md.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{asset_id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = None
    spec["colour"] = {
        "method": "flat palette colour per face cell name in tools/gen/crown_kit_geo.py (PAL); vertex colour attribute Col = sRGB(colour x simple AO x tint), "
                  "exported as COLOR_0 (Roblox reads COLOR_0 as sRGB, as tools/gen/characters/export_hero.py)",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [p.name for p in parts if p.glow],
        "palette": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "studioStatus": "not uploaded; whether Studio applies COLOR_0 on a plain material is unverified",
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the design sheet was used as private style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = info.get("col_note", "")
    spec["group"] = "house"
    if info.get("door"):
        spec["openable"] = {"hinge": "pivot of the module (leaf extends +X from the hinge axis)", "openAngleDeg": 90, "swing": "inward, clear of the plan furniture (docs/CROWN-KIT.md)",
                            "doc": "docs/OPENABLES.md", "mountAt": [DR["hinge_x"], -D / 2 + TW / 2, FLOOR]}
    spec["doorway"] = {"widthStuds": DR["w"], "clearHeightStuds": round(DOOR_ZTOP - FLOOR, 2), "passageToWing": {"widthStuds": PS["y1"] - PS["y0"], "heightStuds": PS["h"]},
                       "r15Clearance": "8 x 11 studs required"} if "shell" in asset_id else spec.get("doorway")
    if spec.get("doorway") is None:
        spec.pop("doorway", None)
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], total, [(p.name, p.tris()) for p in parts]


def sidecar(asset_id):
    """Create the catalog sidecar once. Existing sidecars are never touched (they carry hand-written review notes): edit them by hand."""
    desc, _fn, pivot, tags = KIT[asset_id]
    path = L.REPO / "assets/catalog/models" / f"{asset_id}.json"
    if path.exists():
        return
    data = {"id": asset_id, "summary": desc + ".", "category": "structure" if "props" not in tags else "prop", "realms": ["human"],
            "tags": sorted({"crown", "kit", "modular", "townhouse", *tags}), "ids": [],
            "notes": f"Pivot: {pivot}. Plan and placement rules: docs/CROWN-KIT.md. Built only: not imported, uploaded or placed."}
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
            dims, tris, per = build(i, "--replace" in argv)
        except SystemExit as e:
            failed.append(f"{i}: {e}")
            continue
        sidecar(i)
        print("KIT", i, tris, dims, per)
    if failed:
        raise SystemExit("\n".join(["FAILED"] + failed))


if __name__ == "__main__":
    main()
