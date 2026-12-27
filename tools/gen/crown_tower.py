"""Crown watchtower (env-crown-watchtower-*): grey stone-block tower on a rocky footing with an arched plank door, one lit window, a blue lion
banner, an overhanging wooden lookout platform with posts, braces and railing under a steep blue shingled pyramid roof with a gold finial,
and a palisade yard with rocks and torches. Same flat-colour toy style as the Crown townhouse kit. Plan, clearances, collision data:
tools/gen/crown_tower_layout.py (single source) and docs/CROWN-KIT.md.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_tower.py -- \
      [--only id,id] [--replace] [--list]
  node tools/assets.mjs prepare <id>         (export GLB with COLOR_0, validate, four renders)
  py -I tools/gen/crown_tower_layout.py --write   (tools/studio/crown_tower_data.luau)

Geometry only from code. Authored in studs, z up, ground z = 0, front (door) = -Y, origin = base centre. The shell, top and yard modules share the
origin and are placed at the identity; the door has its pivot at the hinge (axis foot, leaf bottom).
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

import crown_tower_layout as LY  # noqa: E402
from crown_kit import _arch_block, place  # noqa: E402
from crown_kit_geo import (CP, WHITE, Op, S, Tr, V, X, Y, Z, Rz, cbeam, cbox, cbox_y, cpost, lion_banner, tile_slab, wall_faces)  # noqa: E402

GEN = "tools/gen/crown_tower.py"
DR, HALF, IN, FLOOR, TOP = LY.DOOR, LY.HALF, LY.IN, LY.FLOOR, LY.TOP
CORE = LY.CORE_HALF
CF = CORE + 0.25                                    # wall frame: plain wall body outer plane is 0.25 behind it (crown_kit_geo.YO)
DOOR_R = (DR["w"] ** 2 / 4 + DR["rise"] ** 2) / (2 * DR["rise"])
DOOR_ZC = LY.DOOR_ZTOP - DOOR_R
BOUNDS = [4.0, 7.0, 10.0, 14.0, 17.0, 20.5, 24.0, 27.0, 30.5, 34.0]       # nine courses of large facing stones (a boundary at z 14 sits on top of the arch ring)
COURSES = list(zip(BOUNDS, BOUNDS[1:]))
Z0 = BOUNDS[0]
STONES = ("stone light", "stone", "stone light", "stone", "stone dark", "stone light", "stone")


def subtract(rng_, forbid):
    out = [rng_]
    for f0, f1 in forbid:
        nxt = []
        for a, b in out:
            if f1 <= a or f0 >= b:
                nxt.append((a, b))
                continue
            if f0 > a:
                nxt.append((a, f0))
            if f1 < b:
                nxt.append((f1, b))
        out = nxt
    return [(a, b) for a, b in out if b - a > 0.6]


def split(a, b, rng):
    n = max(1, round((b - a) / rng.uniform(4.6, 6.4)))
    edges = [a] + [a + (b - a) * i / n + rng.uniform(-0.3, 0.3) * (b - a) / n for i in range(1, n)] + [b]
    return list(zip(edges, edges[1:]))


def face_blocks(p, rng, side):
    """Facing stones of one tower face: nine courses, every other course reaches the corners, the visible half width follows the taper."""
    for c, (z0, z1) in enumerate(COURSES):
        h = LY.outer_half((z0 + z1) / 2)
        bt = h - (CORE - 0.1)
        main = (c % 2 == 0) == (side in ("front", "back"))
        lo, hi = (-h, h) if main else (-h + bt, h - bt)
        forbid = []
        if side == "front" and z0 < 13.99:
            forbid.append((-5.6, 5.6))                     # arch ring and jambs
        if side == "right" and 20.4 < z0 < 20.6:
            forbid.append((-LY.WINDOW["h"] - 0.9, LY.WINDOW["h"] + 0.9))      # lit window
        for a, b in subtract((lo, hi), forbid):
            for xa, xb in split(a, b, rng):
                t = rng.uniform(0.88, 1.08)
                cell = rng.choice(STONES)
                za, zb = z0 + 0.05, z1 - 0.05
                if side == "front":
                    cbox(p, xa + 0.05, xb - 0.05, -h, -(CORE - 0.1), za, zb, cell, 0.3, (t, t, t))
                elif side == "back":
                    cbox(p, xa + 0.05, xb - 0.05, CORE - 0.1, h, za, zb, cell, 0.3, (t, t, t))
                elif side == "left":
                    cbox_y(p, -h, -(CORE - 0.1), xa + 0.05, xb - 0.05, za, zb, cell, 0.3, (t, t, t))
                else:
                    cbox_y(p, CORE - 0.1, h, xa + 0.05, xb - 0.05, za, zb, cell, 0.3, (t, t, t))


def inner_frame(side):
    """Wall frame whose local +y looks into the room, outer plane (y = -0.25) on the interior face."""
    o = IN - 0.25
    return {"front": Tr(0, -o, 0), "back": Tr(0, o, 0) @ Rz(180), "left": Tr(-o, 0, 0) @ Rz(-90), "right": Tr(o, 0, 0) @ Rz(90)}[side]


# ================================================================ shell
def make_shell():
    rng = random.Random(21)
    core = CP("core", seed=21)
    stones = {s: CP(f"stone-{s}", seed=22 + i) for i, s in enumerate(("front", "back", "left", "right"))}
    foot, door = CP("footing", seed=27), CP("door-frame", seed=28)
    tim, glow, inn, lad, ban = CP("window-timber", seed=29), CP("window", glow="amber", seed=30), CP("interior", seed=31), CP("ladder", seed=32), CP("banner", seed=33)
    dw = DR["w"] / 2
    win = LY.WINDOW
    # ---- plain wall body: one frame per side, door and window cut out
    zc = [(0.0, TOP, "stone dark")]
    for side in ("front", "back", "left", "right"):
        ops = []
        if side == "front":
            ops = [Op("arch", -dw, dw, FLOOR, LY.DOOR_ZTOP + 0.6, "stone", zs=DR["side"], R=DOOR_R, zc=DOOR_ZC)]
        if side == "right":
            ops = [Op("window", -win["h"], win["h"], win["z0"], win["z1"], "stone")]
        with core.at(place(side, 0, 0, 2 * CF, 2 * CF)):
            wall_faces(core, 2 * CF, ops, 0.0, TOP, zc, inner_cell=None, tw=CF - IN)
        stones_p = stones[side]
        face_blocks(stones_p, rng, side)
    # ---- footing ring (rocky base): front is split by the doorstep
    f, e = LY.FOOT["half"], HALF - 0.6
    z1 = LY.FOOT["z1"]

    def course(p, x0, x1, y0, y1, cell="stone dark"):
        for za, zb, off in ((0.0, z1 / 2, 0.0), (z1 / 2, z1, 1.3)):                       # two layers of chunky blocks, the upper one shifted
            x = x0
            first = True
            while x < x1 - 0.3:
                ln = min(rng.uniform(2.6, 3.8) - (off if first and off else 0.0), x1 - x)
                first = False
                if x1 - (x + ln) < 1.2:
                    ln = x1 - x
                t = rng.uniform(0.86, 1.04)
                cbox(p, x + 0.05, x + ln - 0.05, y0, y1, za, zb - 0.04, cell if rng.random() > 0.3 else "stone", 0.4, (t, t, t))
                x += ln
    course(foot, -f, -5.7, -f, -e)
    course(foot, 5.7, f, -f, -e)
    course(foot, -f, f, e, f)
    with foot.at(Rz(90)):
        course(foot, -e, e, e, f)
    with foot.at(Rz(-90)):
        course(foot, -e, e, e, f)
    cbox(foot, -f - 0.2, -5.7, -f - 0.2, -e - 0.3, z1 - 0.5, z1 + 0.35, "stone light", 0.3)
    cbox(foot, 5.7, f + 0.2, -f - 0.2, -e - 0.3, z1 - 0.5, z1 + 0.35, "stone light", 0.3)
    # ---- door: arch ring, jambs, threshold (front frame; the door is symmetric)
    with door.at(place("front", 0, 0, 2 * CF, 2 * CF)):
        cbox(door, -dw - 1.1, dw + 1.1, -0.45, 0.5, 0.0, FLOOR - 0.02, "stone light", 0.08)
        n = 11
        a_l = math.atan2(DR["side"] - DOOR_ZC, -dw)
        a_r = math.atan2(DR["side"] - DOOR_ZC, dw)
        ri, ro = DOOR_R - 0.05, DOOR_R + 1.05
        for i in range(n):
            t0, t1 = a_l + (a_r - a_l) * i / n, a_l + (a_r - a_l) * (i + 1) / n
            pts = [V((r * math.cos(t), 0, DOOR_ZC + r * math.sin(t))) for r, t in ((ri, t0), (ro, t0), (ro, t1), (ri, t1))]
            t = 0.92 + 0.12 * (i % 3) / 2
            _arch_block(door, *pts, -0.4, 0.55, (t, t, t), "stone" if i % 2 else "stone light")
        for sx in (-1, 1):
            xs0, xs1 = (dw, dw + 1.05) if sx > 0 else (-dw - 1.05, -dw)
            z = FLOOR
            while z < DR["side"] - 0.2:
                hh = min(rng.uniform(1.6, 2.4), DR["side"] - z)
                t = rng.uniform(0.9, 1.06)
                cbox(door, xs0 + 0.02, xs1 - 0.02, -0.4, 0.55, z + 0.03, z + hh - 0.03, "stone" if int(z * 3) % 2 else "stone light", 0.2, (t, t, t))
                z += hh
    # ---- arrow slit in the front face (visual only) and the lit window in the +X face (frame, mullions, pane)
    sl = LY.SLIT
    hs = LY.outer_half((sl["z0"] + sl["z1"]) / 2)
    cbox(stones["front"], sl["x"] - sl["w"] / 2 - 0.5, sl["x"] + sl["w"] / 2 + 0.5, -hs - 0.04, -hs + 0.5, sl["z0"] - 0.5, sl["z1"] + 0.5, "stone light", 0.2)
    tim.box(sl["x"] - sl["w"] / 2, sl["x"] + sl["w"] / 2, -hs - 0.08, -hs + 0.45, sl["z0"], sl["z1"], "iron")
    wh, wz0, wz1 = win["h"], win["z0"], win["z1"]
    xi, xo, fw = IN + 0.03, CORE + 0.45, 0.5
    tim.box(xi, xo, -wh - fw, -wh, wz0 - 0.4, wz1 + fw, "oak dark")
    tim.box(xi, xo, wh, wh + fw, wz0 - 0.4, wz1 + fw, "oak dark")
    tim.box(xi, xo, -wh - fw, wh + fw, wz1, wz1 + fw, "oak dark")
    tim.box(xi, xo + 0.2, -wh - fw - 0.3, wh + fw + 0.3, wz0 - 0.7, wz0, "oak")
    tim.box(xi, xo - 0.1, -0.13, 0.13, wz0, wz1, "oak dark")
    tim.box(xi, xo - 0.1, -wh, wh, (wz0 + wz1) / 2 - 0.13, (wz0 + wz1) / 2 + 0.13, "oak dark")
    xp = CORE - 0.05
    pane = [V((xp, -wh, wz0)), V((xp, wh, wz0)), V((xp, wh, wz1)), V((xp, -wh, wz1))]
    glow.poly(pane, "sky", X)
    glow.poly(pane, "sky", -X)
    # ---- banner: lion banner on the front, right of the door
    bn = LY.BANNER
    hb = LY.outer_half(bn["top"] - bn["h"] / 2)
    with ban.at(Tr(bn["x"], -hb, 0) @ Rz(180)):
        lion_banner(ban, bn["w"], bn["h"], bn["point"], bn["top"], zc_off=5.2, lion_k=1.25)
    # ---- interior: floor boards, banded stone walls (door and window openings), ladder
    mi = (-IN, -IN, IN, IN)
    inn.quad(V((mi[0], mi[1], FLOOR)), V((mi[2], mi[1], FLOOR)), V((mi[2], mi[3], FLOOR)), V((mi[0], mi[3], FLOOR)), "floor", Z, vdir=Y)
    for k in range(1, 14):
        x = mi[0] + (mi[2] - mi[0]) * k / 14
        inn.quad(V((x - 0.04, mi[1], FLOOR + 0.01)), V((x + 0.04, mi[1], FLOOR + 0.01)), V((x + 0.04, mi[3], FLOOR + 0.01)), V((x - 0.04, mi[3], FLOOR + 0.01)), "oak dark", Z)
    zi = [(0.0, Z0, "stone dark")] + [(za, zb, "stone light" if c % 2 == 0 else "stone") for c, (za, zb) in enumerate(COURSES)]
    for side in ("front", "back", "left", "right"):
        ops = []
        if side == "front":
            ops = [Op("arch", -dw, dw, FLOOR, LY.DOOR_ZTOP + 0.6, "stone", zs=DR["side"], R=DOOR_R, zc=DOOR_ZC)]
        if side == "right":
            ops = [Op("window", -win["h"], win["h"], win["z0"], win["z1"], "stone")]
        with inn.at(inner_frame(side)):
            wall_faces(inn, 2 * IN, ops, FLOOR, TOP, zi, inner_cell=None, tw=0.25)
    # ladder (visual, behind the climb column): two rails and rungs, from the floor to 0.4 above the railing top (LADDER_TOP; the climb truss is shorter)
    lv = LY.LADDER_VIS
    ym = (lv["y0"] + lv["y1"]) / 2
    ztop = LY.LADDER_TOP + 0.4
    for sx in (-1, 1):
        cpost(lad, sx * 1.0, ym, FLOOR, ztop, 0.5, 0.5, "oak dark", 0.12)
    z = FLOOR + 1.2
    while z < ztop - 0.5:
        cbox(lad, -1.0, 1.0, ym - 0.25, ym + 0.25, z - 0.2, z + 0.2, "oak", 0.08)
        z += 1.7
    # wall plugs of the ladder: two iron brackets per 6 studs are left out (the truss is the support)
    parts = [core, *stones.values(), foot, door, tim, glow, ban, inn, lad]
    return parts, dict(col=LY_shell_boxes(), hull=[], col_note="one floor box, four wall sides (front in two pieces) named wall ..., lintel over the door, 'nocontainer_ladder' marker "
                       "(CanCollide and CanQuery false); the climbable 2 x 2 TrussPart sits half sunk into the back wall (tools/studio/crown_tower_data.luau, ladders); "
                       "facing stones, footing, door frame, window and banner never collide")


def LY_shell_boxes():
    return [b for b in LY.boxes() if b.module == "shell"]


# ================================================================ top: platform, railing, roof
def make_top():
    rng = random.Random(41)
    deck, frame, rail = CP("deck", seed=41), CP("frame", seed=42), CP("railing", seed=43)
    tiles, trim, gold = CP("tiles", seed=44), CP("roof-trim", seed=45), CP("finial", seed=46)
    dk = LY.DECK
    h, z0, z1 = dk["half"], dk["z0"], LY.DECK_TOP
    hx0, hx1, hy0, hy1 = (LY.HATCH[k] for k in ("x0", "x1", "y0", "y1"))
    # planks along x, rows of 1.0 aligned with the hatch edges; the hatch is cut out
    for r in range(22):
        ya, yb = -h + r, -h + r + 1.0
        segs = [(-h, h)] if not (ya >= hy0 and yb <= hy1) else [(-h, hx0), (hx1, h)]
        for a, b in segs:
            t = rng.uniform(0.88, 1.08)
            cbox(deck, a + 0.02, b - 0.02, ya + 0.03, yb - 0.03, z0, z1, "plank", 0.12, (t, t * 0.97, t * 0.93))
    for sy in (-1, 1):                                                           # rim beams around the platform
        cbox(deck, -h - 0.6, h + 0.6, sy * (h + 0.1) - 0.5, sy * (h + 0.1) + 0.5, z0 - 0.7, z1 + 0.25, "oak", 0.25)
        cbox_y(deck, sy * (h + 0.1) - 0.5, sy * (h + 0.1) + 0.5, -h, h, z0 - 0.7, z1 + 0.25, "oak", 0.25)
    cbox(deck, hx0 - 0.45, hx1 + 0.45, hy0 - 0.4, hy0, z1, z1 + 0.45, "oak dark", 0.14)             # hatch coaming (outside the opening)
    cbox_y(deck, hx0 - 0.45, hx0, hy0 - 0.4, hy1, z1, z1 + 0.45, "oak dark", 0.14)
    cbox_y(deck, hx1, hx1 + 0.45, hy0 - 0.4, hy1, z1, z1 + 0.45, "oak dark", 0.14)
    # joists under the platform (they run through the walls and show only under the overhang and inside)
    for x in (-9.8, -7.6, -5.4, -3.7, 3.7, 5.4, 7.6, 9.8):
        cbox_y(deck, x - 0.5, x + 0.5, -10.4, 10.4, 32.7, z0, "oak dark", 0.2)
    for x in (-1.5, 1.5):
        cbox_y(deck, x - 0.5, x + 0.5, -10.4, hy0 - 0.2, 32.7, z0, "oak dark", 0.2)
    # knee braces under the overhang: wall -> rim, three per side
    for k, c in enumerate((-8.2, 0.0, 8.2)):
        for sx, sy, ax in ((0, -1, "x"), (0, 1, "x"), (-1, 0, "y"), (1, 0, "y")):
            if ax == "x":
                a, b = V((c, sy * (HALF - 0.3), 29.0)), V((c, sy * (h - 0.5), z0 - 0.5))
            else:
                a, b = V((sx * (HALF - 0.3), c, 29.0)), V((sx * (h - 0.5), c, z0 - 0.5))
            cbeam(frame, a, b, 1.6, 1.6, "oak", 0.3, Z)
    # posts, eave plate, knee braces between posts and plate
    pp = LY.POST
    for x, y in ((-pp, -pp), (pp, -pp), (-pp, pp), (pp, pp), (0.0, -pp), (0.0, pp), (-pp, 0.0), (pp, 0.0)):
        cpost(frame, x, y, z1, LY.EAVE_Z - 0.2, 2.0, 2.0, "oak dark", 0.35)
    pl0, pl1 = LY.EAVE_Z - 1.2, LY.EAVE_Z - 0.0
    for s in (-1, 1):
        cbox(frame, -pp - 0.7, pp + 0.7, s * pp - 0.55, s * pp + 0.55, pl0, pl1, "oak", 0.25)
        cbox_y(frame, s * pp - 0.55, s * pp + 0.55, -pp - 0.7, pp + 0.7, pl0, pl1, "oak", 0.25)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cbeam(frame, V((sx * pp, sy * (pp - 3.2), pl0 - 0.3)), V((sx * pp, sy * pp, pl0 - 3.4)), 1.4, 1.4, "oak", 0.26, Z)
            cbeam(frame, V((sx * (pp - 3.2), sy * pp, pl0 - 0.3)), V((sx * pp, sy * pp, pl0 - 3.4)), 1.4, 1.4, "oak", 0.26, Z)
    # railing: solid vertical plank panels between the posts, top rail and a sill rail
    o, rz1 = LY.RAIL["off"], z1 + LY.RAIL["h"]
    nb = 20
    for s_ in (-1, 1):
        cbox(rail, -o, o, s_ * o - 0.5, s_ * o + 0.5, rz1 - 0.7, rz1, "oak", 0.22)
        cbox_y(rail, s_ * o - 0.5, s_ * o + 0.5, -o, o, rz1 - 0.7, rz1, "oak", 0.22)
        cbox(rail, -o, o, s_ * o - 0.45, s_ * o + 0.45, z1, z1 + 0.35, "oak dark", 0.12)
        cbox_y(rail, s_ * o - 0.45, s_ * o + 0.45, -o, o, z1, z1 + 0.35, "oak dark", 0.12)
        for k in range(nb):
            ua, ub = -o + 2 * o * k / nb, -o + 2 * o * (k + 1) / nb
            t = rng.uniform(0.88, 1.08)
            rail.box(ua + 0.05, ub - 0.05, s_ * o - 0.3, s_ * o + 0.3, z1 + 0.35, rz1 - 0.7, "plank", (t, t * 0.97, t * 0.93))
            rail.box(s_ * o - 0.3, s_ * o + 0.3, ua + 0.05, ub - 0.05, z1 + 0.35, rz1 - 0.7, "plank", (t, t * 0.97, t * 0.93))
    # roof: four faces, a gentle flare skirt from the eave to the knee, then the main slope to a truncated top; hips, fascia, ceiling boards, cap and gold finial
    E, ze, zp = LY.EAVE_HALF, LY.EAVE_Z, LY.PEAK_Z
    Kh, zk, tt, zt = LY.KNEE_HALF, LY.KNEE_Z, 1.0, LY.CAP_Z
    nrm_f = V((0, -(zk - ze), E - Kh)).normalized()
    nrm_m = V((0, -(zt - zk), Kh - tt)).normalized()
    for k in range(4):
        with tiles.at(Rz(90 * k)):
            tile_slab(tiles, V((-E, -E, ze)), V((E, -E, ze)), V((Kh, -Kh, zk)), V((-Kh, -Kh, zk)), 2, 8, nrm_f, rng, lip=0.6, under=False)
            tile_slab(tiles, V((-Kh, -Kh, zk)), V((Kh, -Kh, zk)), V((tt, -tt, zt)), V((-tt, -tt, zt)), 6, 7, nrm_m, rng, lip=0.7, under=False)
        with trim.at(Rz(90 * k)):
            cbeam(trim, V((-E - 0.2, -E - 0.05, ze + 0.15)), V((E + 0.2, -E - 0.05, ze + 0.15)), 1.3, 0.9, "oak dark", 0.24, nrm_f)             # fascia
            trim.poly([V((-E + 0.6, -E + 0.5, ze - 0.12)), V((E - 0.6, -E + 0.5, ze - 0.12)), V((tt, -tt + 0.1, zt - 0.1)), V((-tt, -tt + 0.1, zt - 0.1))], "plank", -nrm_m)  # ceiling
    for sx in (-1, 1):
        for sy in (-1, 1):
            cbeam(trim, V((sx * (E + 0.15), sy * (E + 0.15), ze + 0.1)), V((sx * (Kh + 0.1), sy * (Kh + 0.1), zk + 0.15)), 1.4, 1.1, "oak dark", 0.3, Z)
            cbeam(trim, V((sx * (Kh + 0.1), sy * (Kh + 0.1), zk + 0.15)), V((sx * tt * 0.9, sy * tt * 0.9, zt + 0.2)), 1.4, 1.1, "oak dark", 0.3, Z)
    trim.box(-tt - 0.2, tt + 0.2, -tt - 0.2, tt + 0.2, zt - 0.05, zt + 0.2, "roof blue dark")
    k_ = LY.FINIAL_H / 3.4
    gold.lathe([(0, 0), (1.4, 0), (1.4, 0.5), (0.6, 0.9), (0.6, 1.1), (1.1, 1.4), (1.3, 1.9), (1.1, 2.4), (0.6, 2.7), (0.3, 2.8), (0.2, 3.2), (0, 3.4)], 10, "gold", WHITE,
               Tr(0, 0, zt + 0.05) @ Matrix.Diagonal((k_, k_, k_, 1)))
    parts = [deck, frame, rail, tiles, trim, gold]
    col = [b for b in LY.boxes() if b.module == "top"]
    return parts, dict(col=[b for b in col if not b.tilted], hull=[b for b in col if b.tilted], col_note="platform deck in six boxes (hatch 6 x 5 open, 2 x 1 notch for the truss), four railing boxes 3.5 high, "
                       "twelve tilted roof slabs (three per face) whose underside is above z 45; posts, braces, joists, trim and finial never collide")


# ================================================================ yard
def rock(p, cx, cy, rx, ry, rz, rng):
    ph = (1 + math.sqrt(5)) / 2
    vs = [V(v).normalized() for v in ((-1, ph, 0), (1, ph, 0), (-1, -ph, 0), (1, -ph, 0), (0, -1, ph), (0, 1, ph), (0, -1, -ph), (0, 1, -ph), (ph, 0, -1), (ph, 0, 1), (-ph, 0, -1), (-ph, 0, 1))]
    fs = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
          (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    cache = {}

    def mid(i, j):
        k = (min(i, j), max(i, j))
        if k not in cache:
            vs.append(((vs[i] + vs[j]) / 2).normalized())
            cache[k] = len(vs) - 1
        return cache[k]
    nf = []
    for a, b, c in fs:
        ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
        nf += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
    f = [rng.uniform(0.74, 1.0) for _ in vs]
    cz = -0.4 + rz
    pts = [V((v.x * f[i] * rx + cx, v.y * f[i] * ry + cy, v.z * f[i] * rz + cz)) for i, v in enumerate(vs)]
    for a, b, c in nf:
        tri = [pts[a], pts[b], pts[c]]
        cen = (tri[0] + tri[1] + tri[2]) / 3 - V((cx, cy, cz))
        top = cen.z > 0.45 * rz
        cell = "moss" if top and rng.random() < 0.3 else rng.choice(("rock", "stone", "rock", "stone dark", "stone light"))
        t = rng.uniform(0.86, 1.1)
        p.poly(tri, cell, cen, (t, t, t))


def torch(post, fire, x, y, k=1.0):
    with post.at(Tr(x, y, 0) @ Matrix.Scale(k, 4)), fire.at(Tr(x, y, 0) @ Matrix.Scale(k, 4)):
        cpost(post, 0, 0, 0.0, 7.4, 1.0, 1.0, "oak dark", 0.2)
        cbox(post, -0.9, 0.9, -0.2, 0.2, 4.2, 4.7, "iron", 0.1)
        post.lathe([(0, 0), (0.7, 0), (1.3, 0.9), (1.3, 1.3), (1.0, 1.3), (0.9, 1.0), (0, 0.7)], 8, "iron", WHITE, Tr(0, 0, 7.2))
        fire.lathe([(0, 0), (0.8, 0), (0.9, 0.4), (0.55, 1.1), (0.2, 1.7), (0, 2.0)], 6, "flower orange", WHITE, Tr(0, 0, 8.3))


def make_yard():
    rng = random.Random(61)
    pal, wing, rocks, post, fire = CP("palisade", seed=61), CP("palisade-front", seed=66), CP("rocks", seed=62), CP("torches", seed=63), CP("torch-fire", glow="amber", seed=64)
    pave, tuft = CP("paving", seed=65), CP("tufts", seed=67)
    p = LY.PAL
    x, y0, y1, fx0, fx1 = p["x"], p["y0"], p["y1"], p["fx0"], p["fx1"]
    # (mesh, start, end, outward unit vector for the rails, skip the first / last stake)
    segs = [(pal, (-x, y0), (-x, y1), (-1, 0), True, False), (pal, (x, y0), (x, y1), (1, 0), True, False), (pal, (-x, y1), (x, y1), (0, 1), True, True),
            (wing, (-fx1, y0), (-fx0, y0), (0, -1), False, False), (wing, (fx0, y0), (fx1, y0), (0, -1), False, False)]
    for mesh, a, b, out, skip0, skip1 in segs:
        ln = math.hypot(b[0] - a[0], b[1] - a[1])
        n = int(ln / 2.4 + 0.5) + 1
        for i in range(n):
            if (i == 0 and skip0) or (i == n - 1 and skip1):
                continue
            u = i / (n - 1)
            sx_, sy_ = a[0] + (b[0] - a[0]) * u + rng.uniform(-0.1, 0.1), a[1] + (b[1] - a[1]) * u + rng.uniform(-0.1, 0.1)
            hgt = rng.uniform(9.6, p["top"] + 0.6)
            r = rng.uniform(1.0, 1.15)
            t = rng.uniform(0.85, 1.08)
            tint = (t, t * 0.97, t * 0.93)
            mesh.lathe([(0, 0), (r, 0), (r, hgt - 2.8), (0, hgt - 2.8)], 6, rng.choice(("oak", "oak dark", "bark", "oak")), tint, Tr(sx_, sy_, 0.0))
            mesh.lathe([(0, 0), (r * 0.97, 0), (0.12, 2.8), (0, 2.8)], 6, "thatch", (t, t, t), Tr(sx_, sy_, hgt - 2.8))
        for z in (3.2, 7.0):                                                           # two binding rails on the visible side
            off = 1.25
            cbeam(mesh, V((a[0] + out[0] * off, a[1] + out[1] * off, z)), V((b[0] + out[0] * off, b[1] + out[1] * off, z)), 0.7, 0.7, "oak light", 0.14, Z)
    for i, (rx, ry, a_, b_, c_) in enumerate(LY.ROCKS):
        rock(rocks, rx, ry, a_, b_, c_, rng)
    for tx, ty, tk in LY.TORCHES:
        torch(post, fire, tx, ty, tk)
    for tx, ty in LY.TUFTS:                                                        # grass tufts: three leaf blades each
        for j in range(5):
            a_ = rng.uniform(0, 6.28)
            hh = rng.uniform(1.0, 1.7)
            tuft.lathe([(0, 0), (0.22, 0), (0, hh)], 4, rng.choice(("leaf", "leaf light", "leaf")), WHITE, Tr(tx + 0.45 * math.cos(a_), ty + 0.45 * math.sin(a_), -0.05))
    # paving: flagstones in front of the door (top at the floor height, nothing above FLOOR)
    xs = [-5.6, -2.7, 0.2, 3.0, 5.6]
    ys = [-HALF + 0.1, -10.9, -12.3, -13.6]
    for j in range(len(ys) - 1):
        for i in range(len(xs) - 1):
            t = rng.uniform(0.92, 1.06)
            cbox(pave, xs[i] + 0.06, xs[i + 1] - 0.06, ys[j + 1] + 0.06, ys[j] - 0.06, 0.0, FLOOR, "stone light" if (i + j) % 2 else "stone", 0.12, (t, t, t))
    parts = [pal, wing, rocks, post, fire, pave, tuft]
    col = [b for b in LY.boxes() if b.module == "yard"]
    return parts, dict(col=col, hull=[], col_note="five palisade boxes (left, right, back and two front wings; a 13 wide path to the door stays open) 9 high; rocks, torches, tufts and paving never collide")


# ================================================================ door
def make_door():
    rng = random.Random(75)
    d, iron = CP("door", seed=76), CP("iron", seed=77)
    back, ln, t = DR["leaf_back"], DR["leaf_len"], DR["leaf_t"]
    top = LY.DOOR_ZTOP - FLOOR - 0.35
    Rin = DOOR_R - 0.4

    def zt(u):                                    # arch height of the leaf at u from the hinge axis
        xw = DR["hinge_x"] + u - DR["x"]
        return DOOR_ZC - FLOOR + math.sqrt(max(Rin * Rin - xw * xw, 0.0))
    n = 6
    u0 = -back
    for i in range(n):
        a, b = u0 + i * (ln - u0) / n + 0.04, u0 + (i + 1) * (ln - u0) / n - 0.04
        tint = rng.uniform(0.88, 1.06)
        tt = (tint, tint * 0.97, tint * 0.93)
        prof = [(a, 0.0), (b, 0.0), (b, min(zt(b), top)), ((a + b) / 2, min(zt((a + b) / 2), top)), (a, min(zt(a), top))]
        d.extrude(prof, -t / 2, t / 2, "door wood", tt)
    for z in (2.6, 8.0):                          # battens on the inner face
        cbox(d, u0 + 0.1, ln - 0.35, t / 2 - 0.02, t / 2 + 0.4, z, z + 1.1, "oak dark", 0.12)
    ro = Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(math.pi, 4, "X")
    for z in (2.3, 8.2):                          # strap hinges on the outer face (-Y) and studs
        cbox(iron, -0.4, 6.4, -t / 2 - 0.22, -t / 2 + 0.05, z, z + 0.55, "iron", 0.12)
        iron.lathe([(0, 0), (0.45, 0), (0.45, 0.3), (0, 0.4)], 8, "iron", WHITE, Tr(6.4, -t / 2 - 0.2, z + 0.27) @ ro)
        for k in range(3):
            iron.lathe([(0, 0), (0.22, 0), (0.18, 0.18), (0, 0.22)], 6, "gold dark", WHITE, Tr(0.9 + 2.0 * k, -t / 2 - 0.25, z + 0.27) @ ro)
    hx, hz = ln - 1.35, 5.2
    iron.lathe([(0, 0), (0.7, 0), (0.7, 0.18), (0, 0.22)], 10, "iron", WHITE, Tr(hx, -t / 2 - 0.2, hz) @ ro)
    for k in range(12):                           # ring handle
        a0, a1 = 2 * math.pi * k / 12, 2 * math.pi * (k + 1) / 12
        r_ = 0.95
        cbeam(iron, V((hx + r_ * math.cos(a0), -t / 2 - 0.45, hz - 0.6 + r_ * math.sin(a0))), V((hx + r_ * math.cos(a1), -t / 2 - 0.45, hz - 0.6 + r_ * math.sin(a1))), 0.22, 0.22, "iron", 0.05)
    return [d, iron], dict(col=[], hull=[], door=True, col_note="no collision on the module: the Studio model adds one Collider box for the closed leaf and removes it when open (docs/OPENABLES.md); the leaf opens OUTWARD")


# ================================================================ registry
KIT = {}


def reg(asset_id, desc, pivot, fn, tags=()):
    KIT[asset_id] = (desc, fn, pivot, tuple(tags))


TOWER_PIVOT = "base centre of the tower footprint, ground z = 0, door at -Y (glTF +Z); shell, top and yard share this origin and are placed at the identity"
reg(LY.PREFIX + "shell", "Crown watchtower shell: square grey stone-block tower (18 x 18 at the foot, tapering, 34 high) on a rocky footing, arched plank-door opening with stone arch, arrow slit, lit window on the right side, "
    "large blue lion banner, enterable 14 x 14 room with a ladder up to the lookout hatch",
    TOWER_PIVOT, make_shell, ("tower", "enterable", "watchtower"))
reg(LY.PREFIX + "top", "Crown watchtower top: overhanging wooden lookout platform 22 x 22 with hatch, posts, braces and railing under a steep blue shingled pyramid roof with a gold finial",
    TOWER_PIVOT, make_top, ("tower", "roof", "watchtower"))
reg(LY.PREFIX + "yard", "Crown watchtower yard: wooden palisade (pale pointed stakes, two rails) on both sides, the back and as front wings with a 13 wide path to the door, a large boulder, rocks, grass tufts, two torches with lit flames, flagstones before the door",
    TOWER_PIVOT, make_yard, ("props", "palisade", "watchtower"))
reg(LY.PREFIX + "door", "Crown watchtower door: single arched plank leaf with iron straps and ring handle, opens outward, 9 x 12.2 studs",
    f"at the hinge: the hinge axis foot (x = 0, y = 0, z = 0 at the leaf bottom); the leaf extends +X (and {DR['leaf_back']} behind the axis), the outer face looks to -Y; "
    f"mount at ({DR['hinge_x']:g}, {DR['mount_y']:g}, {FLOOR:g}) of the tower", make_door, ("door", "openable", "watchtower"))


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
                props={"eldoria_world": "crown", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "crown watchtower", "eldoria_waive": "min Z"})
    occ = occluder_of(parts)
    for p in parts:
        o = p.emit(b.a, occ)
        b.module(p.name, [o], (0, 0, 0), (1, 1, 1), "glow" if p.glow else "tower")
    for bx in info.get("col", []):
        b.col_box(bx.name, [v * S for v in bx.size], [v * S for v in bx.c], parts[0].name)
    for bx in info.get("hull", []):
        b.col_hull(bx.name, [Vector(q) * S for q in bx.corners()], parts[0].name)
    extra = dict(description=desc + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                 notes="Flat-colour toy style; the colour is the vertex attribute Col (sRGB), no texture. Plan and collision data: docs/CROWN-KIT.md, tools/studio/crown_tower_data.luau.")
    rep = L.finalize(b, extra, previews=False, replace=replace, trim=False)
    sp = L.REPO / "assets/specs" / f"{asset_id}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    spec["textures"] = None
    spec["colour"] = {
        "method": "flat palette colour per face cell name in tools/gen/crown_kit_geo.py (PAL); vertex colour attribute Col = sRGB(colour x simple AO x tint), exported as COLOR_0",
        "material": "Crown | flat colour (white, no texture)", "glowMeshes": [p.name for p in parts if p.glow],
        "palette": sorted({f[1] for p in parts for f in p.faces if f[1]}),
        "studioStatus": "not uploaded; vertex colours were confirmed in Studio for the sibling townhouse kit only (MeshPart.Color must be white)",
    }
    spec["exportVertexColor"] = True
    spec["provenance"] = "procedural (generated from code; no third-party meshes or textures; the design sheet was used as private style reference only, nothing copied, traced or embedded)"
    spec["collision"]["note"] = info.get("col_note", "")
    spec["group"] = "tower"
    spec["collisionData"] = "tools/studio/crown_tower_data.luau (generated by tools/gen/crown_tower_layout.py): named boxes with flags, the 2 x 2 TrussPart ladder, door collider and leaf hinge"
    if info.get("door"):
        spec["openable"] = {"hinge": "pivot of the module (leaf extends +X from the hinge axis, DR leaf_back behind it)", "openAngleDeg": DR["angle"], "swing": "OUTWARD (hingeSign -1): the open leaf lies in front of the tower, outside the room",
                            "doc": "docs/OPENABLES.md", "mountAt": [DR["hinge_x"], DR["mount_y"], FLOOR]}
    if "shell" in asset_id:
        spec["doorway"] = {"widthStuds": DR["w"], "clearHeightStuds": round(LY.DOOR_ZTOP - FLOOR, 2), "r15Clearance": "8 x 11 studs required"}
        spec["climb"] = {"trussPart": {"size": [2, 2, round(LY.TRUSS["z1"] - LY.TRUSS["z0"], 2)], "centre": [LY.TRUSS["x"], LY.TRUSS["y"]], "note": "half sunk into the back wall, floor to 0.5 above the deck (visual ladder is taller)"},
                         "status": "walk-tested in Studio 2026-12-27 (Vier Reiche draft v114, not published); NPCs cannot reach the platform"}
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rep["dimensions_studs"], total, [(p.name, p.tris()) for p in parts]


def sidecar(asset_id):
    """Create the catalog sidecar once. Existing sidecars are never touched (they carry hand-written review notes): edit them by hand."""
    desc, _fn, pivot, tags = KIT[asset_id]
    path = L.REPO / "assets/catalog/models" / f"{asset_id}.json"
    if path.exists():
        return
    data = {"id": asset_id, "summary": desc + ".", "category": "structure" if "props" not in tags else "prop", "realms": ["human"],
            "tags": sorted({"crown", "kit", "modular", "watchtower", *tags}), "ids": [],
            "notes": f"Pivot: {pivot}. Plan, collision data and placement rules: docs/CROWN-KIT.md (Watchtower), tools/studio/crown_tower_data.luau. Not yet uploaded or placed. "
                     "NPCs cannot reach the lookout platform."}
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
