"""Grid, collision data and composition check of the Crown castle wall kit (env-crownwall-*). Pure Python, no bpy.

  py -I tools/gen/crown_wall_layout.py --check        module rules plus the two example compositions (gate line, closed ring); exit 1 on error
  py -I tools/gen/crown_wall_layout.py --selftest     every rule with a broken variant: each one must be reported (exit 1 if one passes)
  py -I tools/gen/crown_wall_layout.py --write        write tools/studio/crown_wall_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_wall_layout.py --check-data   exit 1 when that file is stale (tests/crown-wall.test.mjs)

Units: studs. Blender frame: x east, y north, z up, front (outside of the castle) = -Y. A module is authored about its PIVOT = centre of the
bounding rectangle of its occupied 16 x 16 cells, ground z = 0 (tower segments: bottom of the segment, z = 0 is the walking surface of its slab).
A placement is (module, cell, yaw, level): `cell` is the lowest (x, y) cell of the turned footprint, yaw is 0 / 90 / 180 / 270 counter-clockwise
seen from above, level counts 16 stud storeys (towers only). Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign (CFrame.Angles(0, yaw, 0)).
The generator (crown_wall.py) and the preview import these numbers.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from crown_tower_layout import DOOR as WATCH_DOOR, Box, aabb_box, aabb_overlap, box_row, g, lua  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "tools/studio/crown_wall_data.luau"
PREFIX = "env-crownwall-"
DOOR_ASSET = "env-crown-watchtower-door"

# ------------------------------------------------------------------ grid
CELL, SEG, WALK = 16.0, 16.0, 16.0       # cell size, storey height, walkway top
HC = CELL / 2
WALL_H = 6.0                              # wall strip: y +-6 (12 deep), centred in the cell, so every module works at any yaw
LANE = 4.5                                # deck between the parapets: +-4.5 (9 wide)
PAR_H, PAR_BACK_H, MERLON_H = 3.0, 2.0, 5.5      # above the walkway: front parapet, rear parapet, merlon top
MERLON_W, MERLON_P = 3.2, CELL / 3
HEADROOM = 11.5
MIN_LANE = 5.0                            # narrowest accepted common opening of two walkway edges

# ------------------------------------------------------------------ gate (2 cells)
GATE = dict(w=12.0, clear=14.0, side=10.5, rise=3.5, tooth_z=9.0)
PORTCULLIS_TIP_MIN = 8.5                  # visual lattice only (no collider): tips may hang this low in the passage, not lower (jumping clips it)
BRAZIERS = [(-8.9, -8.0), (8.9, -8.0)]
GATE_BANNER = dict(x=12.2, w=4.2, h=9.0, top=14.6, point=2.0)

# ------------------------------------------------------------------ stair (wall cell in front, stair cell behind)
STAIR_Y = -HC                             # centre line of the wall strip in the stair module
RAMP = dict(half=LANE, y0=STAIR_Y + WALL_H, y1=CELL, steps=12)      # top edge y0 (z 16), foot y1 (z 0)

# ------------------------------------------------------------------ tower
HALF, IN, TW = 8.0, 6.5, 1.5              # outer 16 x 16 (one cell), interior 13 x 13
FLOOR = 0.6
DOOR = dict(WATCH_DOOR, mount_y=-(HALF + IN) / 2)       # 9 x 12.2, same leaf asset, opens outward
DOOR_ZTOP = DOOR["side"] + DOOR["rise"]
SIDE_DOOR = dict(y0=-LANE, y1=1.5, h=12.0, side=10.4, rise=1.6)      # doorways of the first mid in the +-X faces (6 wide)
HATCH = dict(x0=-3.0, x1=3.0, y0=2.0, y1=IN)
SLAB_T = 1.0
TRUSS = dict(x=0.0, y=IN, size=2.0, over=0.5)           # every segment: ends 0.5 above the deck it serves
CROWN = dict(half=9.5, t=1.2, rail=3.0, merlon=5.6, corbel=3.0, post=6.4, post_w=1.6, frieze=11.6)
EAVE_HALF, EAVE_Z, PEAK_Z = 9.4, 0.6, 12.6
CHEST_SPOT = (-4.1, 4.2)
MARK_X = 1.7
TOWER = ("tower-base", "tower-mid", "tower-crown", "tower-roof")


def A(name, x0, x1, y0, y1, z0, z1, **kw):
    return aabb_box(name, "", x0, x1, y0, y1, z0, z1, **kw)


def merlon_centres(length):
    n = round(length / MERLON_P)
    return [-length / 2 + MERLON_P * (i + 0.5) for i in range(n)]


def strip_boxes(length, yc=0.0, gap=None):
    """Parapets and merlons of a straight wall strip (walkway along x) about y = yc; gap = (x0, x1) open in the rear parapet."""
    h, l, z = length / 2, LANE, WALK
    out = [A("parapet front", -h, h, yc - WALL_H, yc - l, z, z + PAR_H)]
    for i, c in enumerate(merlon_centres(length)):
        out.append(A(f"merlon {i + 1}", c - MERLON_W / 2, c + MERLON_W / 2, yc - WALL_H, yc - l, z + PAR_H, z + MERLON_H))
    if gap:
        out += [A("parapet back left", -h, gap[0], yc + l, yc + WALL_H, z, z + PAR_BACK_H), A("parapet back right", gap[1], h, yc + l, yc + WALL_H, z, z + PAR_BACK_H)]
    else:
        out.append(A("parapet back", -h, h, yc + l, yc + WALL_H, z, z + PAR_BACK_H))
    return out


def ramp_z(y):
    return WALK * (RAMP["y1"] - y) / (RAMP["y1"] - RAMP["y0"])


def ramp_boxes():
    y0, y1, hw = RAMP["y0"], RAMP["y1"], RAMP["half"]
    run, ln = y1 - y0, math.hypot(y1 - y0, WALK)
    n = (0.0, WALK / ln, run / ln)
    mid = (0.0, (y0 + y1) / 2, WALK / 2)

    def slab(name, x, w, t, up):
        return Box(name, "", (x, mid[1] + n[1] * (up - t / 2), mid[2] + n[2] * (up - t / 2)), (w, ln, t), ez=n)
    out = [slab("ramp", 0.0, 2 * hw, 1.0, 0.0), slab("curb left", -hw - 0.5, 1.0, 2.0, 1.0), slab("curb right", hw + 0.5, 1.0, 2.0, 1.0)]
    for k in range(3):                    # solid support, always below the ramp surface
        a, b = y0 + run * k / 4, y0 + run * (k + 1) / 4
        out.append(A(f"support {k + 1}", -hw - 1.0, hw + 1.0, a, b, 0.0, ramp_z(b)))
    return out


def slab_boxes(hatch):
    """Floor slab of a segment above the ground: top at z = 0, between the walls of the segment below, hatch at the back wall."""
    z0 = -SLAB_T
    return [A("slab front", -IN, IN, -IN, hatch["y0"], z0, 0.0), A("slab back left", -IN, hatch["x0"], hatch["y0"], IN, z0, 0.0),
            A("slab back right", hatch["x1"], IN, hatch["y0"], IN, z0, 0.0)]


def roof_boxes():
    out = []
    rise = PEAK_Z - EAVE_Z
    ln = math.hypot(EAVE_HALF, rise)
    sl, nz, t = rise / ln, EAVE_HALF / ln, 0.6
    for fname, d in (("front", (0, -1)), ("back", (0, 1)), ("left", (-1, 0)), ("right", (1, 0))):
        n = (d[0] * sl, d[1] * sl, nz)
        for k in range(3):
            u0, u1 = k * ln / 3, ((k + 1) * ln / 3 if k < 2 else 0.9 * ln)
            um = (u0 + u1) / 2
            r = EAVE_HALF * (1 - um / ln)
            c = (d[0] * (r - sl * t / 2), d[1] * (r - sl * t / 2), EAVE_Z + sl * um - nz * t / 2)
            out.append(Box(f"roof {fname} {k + 1}", "", c, (2 * EAVE_HALF * (1 - u1 / ln), u1 - u0, t), ex=(abs(d[1]), abs(d[0]), 0.0), ez=n))
    return out


def truss(z0, z1):
    return (TRUSS["x"], TRUSS["y"], TRUSS["size"], z0, z1)


def modules():
    """name -> dict(cells, boxes, plug (boxes of a mid that is not the first one), trusses, edges, lanes, aprons, height).
    edges: walkway edges at z = WALK of the composition: (side W/E/N/S, along0, along1, x, y of the edge line centre).
    lanes: rectangles (x0, y0, x1, y1) that must be solid deck with free headroom. aprons: cells that must stay empty (door, passage, stair foot)."""
    w, h, l, t2 = WALL_H, HC, LANE, GATE["w"] / 2
    m = {}
    m["wall"] = dict(cells=[(0, 0)], boxes=[A("body", -h, h, -w, w, 0.0, WALK)] + strip_boxes(CELL), edges=[("W", -l, l, -h, 0.0), ("E", -l, l, h, 0.0)],
                     lanes=[(-h, -l, h, l)], aprons=[])
    top, par, mer = WALK, WALK + PAR_H, WALK + MERLON_H
    p, hm = MERLON_P, MERLON_W / 2
    m["corner"] = dict(cells=[(0, 0)], edges=[("W", -l, l, -h, 0.0), ("N", -l, l, 0.0, h)], lanes=[(-h, -l, l, l), (-l, -l, l, h)], aprons=[], boxes=[
        A("body", -h, w, -w, w, 0.0, WALK), A("body arm", -w, w, w, h, 0.0, WALK),
        A("parapet front", -h, w, -w, -l, top, par), A("parapet right", l, w, -l, h, top, par),
        A("merlon 1", -p - hm, -p + hm, -w, -l, par, mer), A("merlon 2", -hm, hm, -w, -l, par, mer),
        A("merlon corner a", w - MERLON_W, w, -w, -l, par, mer), A("merlon corner b", l, w, -l, -w + MERLON_W, par, mer),
        A("merlon 3", l, w, -hm, hm, par, mer), A("merlon 4", l, w, p - hm, p + hm, par, mer),
        A("parapet inner a", -h, -l, l, w, top, top + PAR_BACK_H), A("parapet inner b", -w, -l, w, h, top, top + PAR_BACK_H)])
    m["gate"] = dict(cells=[(0, 0), (1, 0)], edges=[("W", -l, l, -CELL, 0.0), ("E", -l, l, CELL, 0.0)], lanes=[(-CELL, -l, CELL, l)],
                     aprons=[(0, -1), (1, -1), (0, 1), (1, 1)],
                     boxes=[A("pier left", -CELL, -t2, -w, w, 0.0, WALK), A("pier right", t2, CELL, -w, w, 0.0, WALK),
                            A("deck", -t2, t2, -w, w, GATE["clear"], WALK)] + strip_boxes(2 * CELL))
    m["stair"] = dict(cells=[(0, 0), (0, 1)], edges=[("W", -l, l, -h, STAIR_Y), ("E", -l, l, h, STAIR_Y)], lanes=[(-h, STAIR_Y - l, h, STAIR_Y + l), (-l, STAIR_Y + l, l, STAIR_Y + w)],
                      aprons=[(0, 2)], ramp=True,
                      boxes=[A("body", -h, h, STAIR_Y - w, STAIR_Y + w, 0.0, WALK)] + strip_boxes(CELL, STAIR_Y, (-l, l)) + ramp_boxes())
    dw = DOOR["w"] / 2
    H, I = HALF, IN
    m["tower-base"] = dict(cells=[(0, 0)], edges=[], lanes=[], aprons=[(0, -1)], trusses=[truss(FLOOR, SEG + TRUSS["over"])], boxes=[
        A("floor", -H, H, -H, H, 0.0, FLOOR), A("wall back", -H, H, I, H, 0.0, SEG), A("wall left", -H, -I, -I, I, 0.0, SEG), A("wall right", I, H, -I, I, 0.0, SEG),
        A("wall front left", -H, -dw, -H, -I, 0.0, SEG), A("wall front right", dw, H, -H, -I, 0.0, SEG), A("lintel front", -dw, dw, -H, -I, DOOR_ZTOP, SEG),
        A("nocontainer_ladder", -MARK_X, MARK_X, 1.9, I, FLOOR, FLOOR + 6.0, collide=False, query=False)])
    s = SIDE_DOOR
    mid = slab_boxes(HATCH) + [A("ring back", -H, H, I, H, 0.0, SEG), A("ring front", -H, H, -H, -I, 0.0, SEG)]
    plug = []
    for nm, x0, x1 in (("left", -H, -I), ("right", I, H)):
        mid += [A(f"ring {nm} a", x0, x1, -I, s["y0"], 0.0, SEG), A(f"ring {nm} b", x0, x1, s["y1"], I, 0.0, SEG), A(f"lintel {nm}", x0, x1, s["y0"], s["y1"], s["h"], SEG)]
        plug.append(A(f"plug {nm}", x0, x1, s["y0"], s["y1"], 0.0, s["h"]))
    m["tower-mid"] = dict(cells=[(0, 0)], edges=[("W", s["y0"], s["y1"], -H, 0.0), ("E", s["y0"], s["y1"], H, 0.0)], lanes=[(-H, s["y0"], H, s["y1"])], aprons=[],
                          trusses=[truss(TRUSS["over"], SEG + TRUSS["over"])], boxes=mid, plug=plug)
    c, t = CROWN["half"], CROWN["t"]
    cb = slab_boxes(HATCH)
    for nm, x0, x1, y0, y1 in (("front", -c, c, -c, -H), ("back", -c, c, H, c), ("left", -c, -H, -H, H), ("right", H, c, -H, H)):
        cb.append(A(f"corbel {nm}", x0, x1, y0, y1, -CROWN["corbel"] / 2, 0.0))
    for nm, x0, x1, y0, y1 in (("front", -c, c, -c, -c + t), ("back", -c, c, c - t, c), ("left", -c, -c + t, -c + t, c - t), ("right", c - t, c, -c + t, c - t)):
        cb.append(A(f"parapet {nm}", x0, x1, y0, y1, 0.0, CROWN["rail"]))
    for i, u in enumerate(crown_merlons()):
        a, b = u
        cb += [A(f"merlon front {i + 1}", a, b, -c, -c + t, CROWN["rail"], CROWN["merlon"]), A(f"merlon back {i + 1}", a, b, c - t, c, CROWN["rail"], CROWN["merlon"]),
               A(f"merlon left {i + 1}", -c, -c + t, a, b, CROWN["rail"], CROWN["merlon"]), A(f"merlon right {i + 1}", c - t, c, a, b, CROWN["rail"], CROWN["merlon"])]
    q, pw, fz = CROWN["post"], CROWN["post_w"] / 2, CROWN["frieze"]
    for sx in (-1, 1):
        for sy in (-1, 1):
            cb.append(A(f"post {sx} {sy}", sx * q - pw, sx * q + pw, sy * q - pw, sy * q + pw, 0.0, fz))
    cb += [A("frieze front", -q - pw, q + pw, -q - pw, -q + pw, fz, SEG), A("frieze back", -q - pw, q + pw, q - pw, q + pw, fz, SEG),
           A("frieze left", -q - pw, -q + pw, -q + pw, q - pw, fz, SEG), A("frieze right", q - pw, q + pw, -q + pw, q - pw, fz, SEG)]
    m["tower-crown"] = dict(cells=[(0, 0)], edges=[], lanes=[], aprons=[], boxes=cb)
    m["tower-roof"] = dict(cells=[(0, 0)], edges=[], lanes=[], aprons=[], boxes=roof_boxes())
    for v in m.values():
        v.setdefault("trusses", [])
        v.setdefault("plug", [])
    return m


def crown_merlons():
    c = CROWN["half"]
    return [(-c, -c + 3.4), (-3.9, -0.7), (0.7, 3.9), (c - 3.4, c)]


# ------------------------------------------------------------------ placements
class P:
    def __init__(self, mod, cell, yaw=0, level=0):
        self.mod, self.cell, self.yaw, self.level = mod, cell, yaw, level

    def __repr__(self):
        return f"{self.mod}@{self.cell[0]},{self.cell[1]}/{self.level}"


def tower(cell, yaw=0, mids=1):
    return [P("tower-base", cell, yaw, 0)] + [P("tower-mid", cell, yaw, k + 1) for k in range(mids)] + [P("tower-crown", cell, yaw, mids + 1), P("tower-roof", cell, yaw, mids + 2)]


def rot(x, y, yaw):
    c, s = {0: (1, 0), 90: (0, 1), 180: (-1, 0), 270: (0, -1)}[yaw % 360]
    return x * c - y * s, x * s + y * c


def size_cells(mod):
    xs, ys = [c[0] for c in mod["cells"]], [c[1] for c in mod["cells"]]
    return max(xs) + 1, max(ys) + 1


def pivot(p, mods):
    w, d = size_cells(mods[p.mod])
    if p.yaw % 180:
        w, d = d, w
    return ((p.cell[0] + w / 2) * CELL, (p.cell[1] + d / 2) * CELL, p.level * SEG)


def world_cells(p, mods, which="cells"):
    mod = mods[p.mod]
    w, d = size_cells(mod)
    px, py, _ = pivot(p, mods)
    out = []
    for i, j in mod[which]:
        x, y = rot((i + 0.5 - w / 2) * CELL, (j + 0.5 - d / 2) * CELL, p.yaw)
        out.append((math.floor((px + x) / CELL), math.floor((py + y) / CELL)))
    return out


def module_boxes(p, mods):
    return mods[p.mod]["boxes"] + (mods[p.mod]["plug"] if p.level != 1 else [])


def to_world(p, mods, box, pv=None):
    px, py, pz = pv or pivot(p, mods)

    def r(v):
        return (*rot(v[0], v[1], p.yaw), v[2])
    c = r(box.c)
    return Box(box.name, repr(p), (c[0] + px, c[1] + py, c[2] + pz), box.size, r(box.ex), r(box.ez), box.collide, box.query)


DIRS = {"E": (1, 0), "N": (0, 1), "W": (-1, 0), "S": (0, -1)}


def world_edge(p, mods, e):
    side, a0, a1, ex, ey = e
    dx, dy = rot(*DIRS[side], p.yaw)
    ax = (0, 1) if side in "WE" else (1, 0)
    q0 = rot(ex + ax[0] * a0, ey + ax[1] * a0, p.yaw)
    q1 = rot(ex + ax[0] * a1, ey + ax[1] * a1, p.yaw)
    px, py, _ = pivot(p, mods)
    k = 1 if dx else 0
    lo, hi = sorted((q0[k] + (py if k else px), q1[k] + (py if k else px)))
    line = (px + q0[0]) if dx else (py + q0[1])
    return dict(p=p, dir=(round(dx), round(dy)), line=round(line, 4), lo=lo, hi=hi, along="y" if dx else "x")


def walk_edges(p, mods):
    if p.mod == "tower-mid" and p.level != 1:
        return []
    return [world_edge(p, mods, e) for e in mods[p.mod]["edges"]]


def edge_neighbour(e):
    mid = (e["lo"] + e["hi"]) / 2
    x, y = (e["line"] + e["dir"][0] * 1.0, mid) if e["along"] == "y" else (mid, e["line"] + e["dir"][1] * 1.0)
    return math.floor(x / CELL), math.floor(y / CELL)


# ------------------------------------------------------------------ rules of single modules
def portcullis_errors(tooth_z, collider_names):
    """The portcullis is visual only: tips stay at or above PORTCULLIS_TIP_MIN and no collision box of the gate may be a portcullis."""
    errs = [f"gate: portcullis tips at {tooth_z:g} hang below the clearance {PORTCULLIS_TIP_MIN:g}"] if tooth_z < PORTCULLIS_TIP_MIN else []
    return errs + [f"gate: collider '{n}' is a portcullis (it must stay visual only)" for n in collider_names if "portcullis" in n]


def check_modules(mods):
    errs = []
    for name, mod in mods.items():
        bx = mod["boxes"] + mod["plug"]
        if name != "tower-base":
            errs += [f"{name}: box '{b.name}' starts with wall or floor (only tower-base is a House)" for b in bx if b.name.startswith(("wall", "floor"))]
        else:
            if sum(b.name == "floor" for b in bx) != 1:
                errs.append("tower-base: exactly one box named floor")
            if sorted(b.name for b in bx if b.name.startswith("wall")) != ["wall back", "wall front left", "wall front right", "wall left", "wall right"]:
                errs.append("tower-base: the wall* boxes must be exactly the four sides (front in two pieces)")
            mk = [b for b in bx if b.name == "nocontainer_ladder"]
            if len(mk) != 1 or mk[0].collide or mk[0].query:
                errs.append("tower-base: nocontainer_ladder missing or collidable")
        want = 2 if name in ("gate", "stair") else 1
        if len(mod["cells"]) != want:
            errs.append(f"{name}: {len(mod['cells'])} cells, expected {want}")
        for tr in mod["trusses"]:
            if (tr[0], tr[1], tr[2]) != (TRUSS["x"], TRUSS["y"], TRUSS["size"]):
                errs.append(f"{name}: truss is not at the common climb column position")
            over = tr[4] - SEG
            if abs(over - 0.5) > 1e-6 or over > min(CROWN["rail"], PAR_BACK_H) - 1.0:
                errs.append(f"{name}: truss ends {over:g} above the served deck (must be 0.5 and at least 1 below any railing)")
            col = (-1.5, IN - 4.4, tr[3], 1.5, IN - 1.0, SEG)
            errs += [f"{name}: collider '{b.name}' stands in the climb column" for b in mod["boxes"] if b.collide and aabb_overlap(col, b.aabb())]
        if mod.get("ramp"):
            if abs(ramp_z(RAMP["y0"]) - WALK) > 1e-6 or math.degrees(math.atan2(WALK, RAMP["y1"] - RAMP["y0"])) > 45.0:
                errs.append("stair: ramp must reach the walkway at no more than 45 degrees")
    gb = {b.name: b.aabb() for b in mods["gate"]["boxes"]}
    clear = (-GATE["w"] / 2, -WALL_H, 0.0, GATE["w"] / 2, WALL_H, GATE["clear"])
    errs += [f"gate: collider '{n}' stands in the 12 x 14 passage" for n, bb in gb.items() if aabb_overlap(clear, bb)]
    errs += portcullis_errors(GATE["tooth_z"], [b.name for b in mods["gate"]["boxes"] if b.collide])
    leaf = (DOOR["hinge_x"] - DOOR["leaf_back"], DOOR["hinge_x"] + DOOR["leaf_len"])
    if leaf[0] < -DOOR["w"] / 2 - 1e-6 or leaf[1] > DOOR["w"] / 2 + 1e-6 or DOOR["sign"] != -1:
        errs.append("tower-base: door leaf does not fit or opens inward")
    cx, cy = CHEST_SPOT
    if cx - 2.35 < -IN or cx + 2.35 > -MARK_X or cy + 1.6 > IN:
        errs.append("tower-base: chest spot leaves the room or touches the ladder marker")
    return errs


# ------------------------------------------------------------------ rules of a composition
def check_composition(ps, mods, allow_ends=0, ring=False, need_access=None, pivot_fn=pivot):
    """Returns (errors, info). info: open walkway ends, links, access kinds."""
    errs = []
    bad = [p for p in ps if p.yaw % 90 or p.mod not in mods or any(c != int(c) for c in p.cell)]
    if bad:
        return [f"{p}: yaw {p.yaw} is not a multiple of 90, the cell is not whole or the module is unknown" for p in bad], {}
    # --- cells and stacks
    at = {}
    for p in ps:
        for c in world_cells(p, mods):
            at.setdefault(c, []).append(p)
    for c, lst in at.items():
        tw = sorted((p for p in lst if p.mod in TOWER), key=lambda p: p.level)
        rest = [p for p in lst if p.mod not in TOWER]
        if len(rest) + (1 if tw else 0) > 1:
            errs.append(f"cell {c}: footprints overlap ({', '.join(map(str, lst))})")
        errs += [f"{p}: wall pieces stand on the ground (level 0)" for p in rest if p.level]
        if tw:
            names = [p.mod for p in tw]
            n = len(names)
            if [p.level for p in tw] != list(range(n)) or n < 4 or names != ["tower-base"] + ["tower-mid"] * (n - 3) + ["tower-crown", "tower-roof"]:
                errs.append(f"cell {c}: tower must be base + 1 or more mids + crown + roof, found {names} at levels {[p.level for p in tw]}")
            if len({p.yaw % 360 for p in tw}) != 1:
                errs.append(f"cell {c}: all segments of a tower must share one yaw")
    for p in ps:
        for c in world_cells(p, mods, "aprons"):
            if c in at:
                errs.append(f"{p}: door, passage or stair foot opens into the occupied cell {c}")
    # --- colliders: inside their own cells, no overlap between placements
    world = []
    for p in ps:
        cs = world_cells(p, mods)
        x0, x1 = min(c[0] for c in cs) * CELL, (max(c[0] for c in cs) + 1) * CELL
        y0, y1 = min(c[1] for c in cs) * CELL, (max(c[1] for c in cs) + 1) * CELL
        out = []
        for b in module_boxes(p, mods):
            if not b.collide:
                continue
            wb = to_world(p, mods, b, pivot_fn(p, mods))
            bb = wb.aabb()
            tol = 2.0 if bb[2] >= WALK + MERLON_H else 1.2 if b.tilted else 1e-6
            if bb[0] < x0 - tol or bb[1] < y0 - tol or bb[3] > x1 + tol or bb[4] > y1 + tol:
                errs.append(f"{p}: collider '{b.name}' leaves the occupied cells (pivot or size wrong)")
            out.append((b, bb))
        world.append((p, out))
    for i, (p, a) in enumerate(world):
        for q, b in world[i + 1:]:
            for ba, aa in a:
                for bb_, ab in b:
                    if aabb_overlap(aa, ab, 1e-4):
                        errs.append(f"{p} '{ba.name}' overlaps {q} '{bb_.name}'")
    # --- walkway edges
    edges = [e for p in ps for e in walk_edges(p, mods)]
    links, ends = [], []
    for i, e in enumerate(edges):
        mate = [f for f in edges if f["along"] == e["along"] and f["line"] == e["line"] and f["dir"] == (-e["dir"][0], -e["dir"][1]) and min(e["hi"], f["hi"]) > max(e["lo"], f["lo"])]
        if mate:
            f = mate[0]
            if min(e["hi"], f["hi"]) - max(e["lo"], f["lo"]) < MIN_LANE:
                errs.append(f"{e['p']} and {f['p']}: common walkway opening narrower than {MIN_LANE:g}")
            links.append((e["p"], f["p"]))
        elif edge_neighbour(e) in at:
            errs.append(f"{e['p']}: walkway edge meets {at[edge_neighbour(e)][0]} without an opening")
        else:
            ends.append(e)
    if len(ends) > allow_ends:
        errs.append(f"{len(ends)} open walkway ends, {allow_ends} allowed: " + ", ".join(repr(e["p"]) for e in ends))
    # --- lanes: solid deck at the walkway height, free headroom, over the real world boxes
    flat = [(p, b, bb) for p, lst in world for b, bb in lst if not b.tilted]
    for p in ps:
        if p.mod == "tower-mid" and p.level != 1:
            continue
        px, py, _ = pivot(p, mods)
        for lx0, ly0, lx1, ly1 in mods[p.mod]["lanes"]:
            (ax, ay), (bx, by) = rot(lx0, ly0, p.yaw), rot(lx1, ly1, p.yaw)
            x0, x1, y0, y1 = px + min(ax, bx), px + max(ax, bx), py + min(ay, by), py + max(ay, by)
            near = [bb for _q, _b, bb in flat if bb[0] < x1 and bb[3] > x0 and bb[1] < y1 and bb[4] > y0]
            hole = block = 0
            for i in range(int((x1 - x0) * 2)):
                for j in range(int((y1 - y0) * 2)):
                    x, y = x0 + 0.25 + i / 2, y0 + 0.25 + j / 2
                    over = [bb for bb in near if bb[0] <= x <= bb[3] and bb[1] <= y <= bb[4]]
                    hole += not any(abs(bb[5] - WALK) < 1e-3 for bb in over)
                    block += any(bb[5] > WALK + 1e-3 and bb[2] < WALK + HEADROOM for bb in over)
            if hole:
                errs.append(f"{p}: walk lane has no solid deck at {hole} of its sample points (hatch or gap)")
            if block:
                errs.append(f"{p}: walk lane is blocked at {block} of its sample points")
    # --- connection, access from the ground, ring
    nodes = [p for p in ps if walk_edges(p, mods)]
    adj = {id(p): set() for p in nodes}
    for a, b in links:
        adj[id(a)].add(id(b))
    seen, todo = set(), [id(nodes[0])] if nodes else []
    while todo:
        k = todo.pop()
        if k not in seen:
            seen.add(k)
            todo += adj[k]
    if len(seen) != len(nodes):
        errs.append(f"walkway falls into pieces ({len(seen)} of {len(nodes)} modules connected)")
    access = {"stair" for p in nodes if p.mod == "stair"} | {"ladder" for p in nodes if p.mod == "tower-mid" and mods["tower-base"]["trusses"]}
    if not access:
        errs.append("walkway cannot be reached from the ground (no stair, no tower)")
    if need_access and need_access not in access:
        errs.append(f"walkway has no {need_access}")
    if ring and (ends or any(len(adj[id(p)]) != 2 for p in nodes) or len(seen) != len(nodes)):
        errs.append("ring does not close")
    return errs, dict(ends=ends, links=len(links) // 2, access=sorted(access), nodes=len(nodes))


def endcap(e, mods):
    """Plain stone Part that closes an open walkway end (Blender frame centre, size): 1 thick, 4 high, just inside the edge."""
    c, w = (e["lo"] + e["hi"]) / 2, e["hi"] - e["lo"]
    ln = e["line"] - 0.5 * (e["dir"][0] or e["dir"][1])
    return ((ln, c, WALK + 2.0), (1.0, w, 4.0)) if e["along"] == "y" else ((c, ln, WALK + 2.0), (w, 1.0, 4.0))


# ------------------------------------------------------------------ examples
def gate_line():
    """Tower, wall, gate, wall, tower. The towers are turned 180: their doors open into the castle."""
    return tower((0, 0), 180) + [P("wall", (1, 0)), P("gate", (2, 0)), P("wall", (4, 0))] + tower((5, 0), 180)


def ring():
    """Closed 5 x 5 ring: front (south) with an inline tower, gate in the east side (yaw 90), stair in the north side."""
    return [P("corner", (4, 0), 0), P("corner", (4, 4), 90), P("corner", (0, 4), 180), P("corner", (0, 0), 270),
            P("wall", (1, 0)), *tower((2, 0), 180), P("wall", (3, 0)),
            P("wall", (4, 1), 90), P("gate", (4, 2), 90),
            P("wall", (3, 4), 180), P("stair", (2, 3), 180), P("wall", (1, 4), 180),
            P("wall", (0, 3), 270), P("wall", (0, 2), 270), P("wall", (0, 1), 270)]


EXAMPLES = {"gate_line": (gate_line, dict(allow_ends=2, need_access="ladder")), "ring": (ring, dict(ring=True, need_access="stair"))}


def swap(ps, old, new):
    """Replace the placement(s) in the same cell as `old` by `new`."""
    return [p for p in ps if p.cell != old] + new


def selftest_cases():
    def mod_case(fn):
        m = modules()
        fn(m)
        return check_modules(m)

    def comp(ps, name="ring", fn=None, **kw):
        m = modules()
        if fn:
            fn(m)
        opts = dict(EXAMPLES[name][1])
        opts.update(kw)
        return check_composition(ps, m, **opts)[0]

    def rename(m):
        m["tower-mid"]["boxes"][3].name = "wall back"

    def second_floor(m):
        m["tower-base"]["boxes"].append(A("floor", -1, 1, -1, 1, 0, 0.6))

    def tall_truss(m):
        t = m["tower-mid"]["trusses"][0]
        m["tower-mid"]["trusses"] = [(*t[:4], SEG + CROWN["rail"])]

    def moved_truss(m):
        t = m["tower-mid"]["trusses"][0]
        m["tower-mid"]["trusses"] = [(2.0, *t[1:])]

    def crate(m):
        m["tower-base"]["boxes"].append(A("crate", -1, 1, 3, 5, 0.6, 3))

    def low_deck(m):
        m["gate"]["boxes"].append(A("beam", -6, 6, -1, 1, 12, 14))

    def low_portcullis():
        return portcullis_errors(GATE["tooth_z"] - 1.0, [])

    def hatch_in_lane(m):
        b = m["tower-mid"]["boxes"]
        m["tower-mid"]["boxes"] = slab_boxes(dict(HATCH, y0=-1.0)) + b[3:]

    def fat_slab(m):
        m["tower-mid"]["boxes"][0] = A("slab front", -HALF, HALF, -HALF, HATCH["y0"], -SLAB_T, 0.0)

    def lane_post(m):
        m["wall"]["boxes"].append(A("post", -0.5, 0.5, -0.5, 0.5, WALK, WALK + 5))

    def narrow(m):
        m["tower-mid"]["edges"] = [("W", -1.5, 1.5, -HALF, 0.0), ("E", -1.5, 1.5, HALF, 0.0)]

    def first_cell_pivot(p, mods):
        return ((p.cell[0] + 0.5) * CELL, (p.cell[1] + 0.5) * CELL, p.level * SEG)
    r, ln = ring, gate_line
    t0 = [p for p in r() if p.cell != (2, 0)]
    base, mid, crown, roof = tower((2, 0), 180)
    return [("mid box named wall", mod_case(rename)), ("second floor box", mod_case(second_floor)), ("truss reaches the railing", mod_case(tall_truss)),
            ("truss moved", mod_case(moved_truss)), ("collider in the climb column", mod_case(crate)), ("beam in the gate passage", mod_case(low_deck)), ("portcullis hangs too low", low_portcullis()),
            ("yaw 45", comp([P("wall", (1, 0), 45)] + r()[1:])), ("cells overlap", comp(r() + [P("wall", (4, 2), 90)])),
            ("pivot at the first cell", comp(r(), pivot_fn=first_cell_pivot)),
            ("tower base and roof only", comp(t0 + [base, P("tower-roof", (2, 0), 180, 1)])), ("tower without crown", comp(t0 + [base, mid, P("tower-roof", (2, 0), 180, 2)])),
            ("tower segment turned", comp(t0 + [base, mid, P("tower-crown", (2, 0), 90, 2), roof])),
            ("walkway meets a closed tower face", comp(swap(r(), (2, 0), tower((2, 0), 90)))),
            ("missing wall in the ring", comp([p for p in r() if p.cell != (0, 2)])), ("too many open ends", comp(ln(), "gate_line", allow_ends=0)),
            ("corner turned the wrong way", comp(swap(r(), (0, 0), [P("corner", (0, 0), 90)]))), ("hatch in the walk lane", comp(r(), fn=hatch_in_lane)),
            ("post in the walk lane", comp(r(), fn=lane_post)), ("opening too narrow", comp(r(), fn=narrow)), ("slab overlaps the walls below", comp(r(), fn=fat_slab)),
            ("door cell occupied", comp(r() + [P("wall", (2, 1), 0)])),
            ("no way up", comp([p for p in swap(r(), (2, 0), [P("wall", (2, 0))]) if p.mod != "stair"] + [P("wall", (2, 4), 180)], need_access=None))]


def check():
    mods = modules()
    errs = check_modules(mods)
    info = {}
    for name, (fn, kw) in EXAMPLES.items():
        e, info[name] = check_composition(fn(), mods, **kw)
        errs += [f"{name}: {x}" for x in e]
    for mids in (2, 3):                                        # the generic grammar: taller towers
        e, _ = check_composition(swap(ring(), (2, 0), tower((2, 0), 180, mids)), mods, **EXAMPLES["ring"][1])
        errs += [f"ring with {mids} mids: {x}" for x in e]
    return errs, info


# ------------------------------------------------------------------ Roblox data
def gsize(s):
    return (s[0], s[2], s[1])


def data_text():
    mods = modules()
    d = DOOR
    o = ["-- Generated by tools/gen/crown_wall_layout.py. Do not edit by hand.",
         "-- Crown castle wall kit on a 16 stud grid. Frame: x right, y up, front (outside) = +Z, studs, module pivot = centre of its occupied cells at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0), then every box / ladder / openable relative to it.",
         "-- (A GLB import may carry its own part yaw of 180 degrees: see assets/catalog/roblox-model-ids-crown.md. This yaw is only the module yaw.)",
         "-- boxes: collision parts as in crown_tower_data.luau (visual meshes never collide). ladders = climbable TrussPart volumes.",
         "-- tower-mid: the first mid (placement first = true) is open to the walkway: remove the mesh parts named in plugParts; every other mid keeps them and adds plugBoxes.",
         "-- Only tower-base is a House (one box 'floor', walls 'wall*'). endcaps: plain visible stone Parts that close an open walkway end (world frame of the example).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, storey = {lua(SEG)}, walkway = {lua(WALK)} }},",
         f"\tdoorway = {{ width = {lua(d['w'])}, height = {lua(DOOR_ZTOP - FLOOR)} }},", "\tmodules = {"]
    for name, m in mods.items():
        o += [f"\t\t[{lua(name)}] = {{", f"\t\t\tasset = {lua(PREFIX + name)},", f"\t\t\tcells = {lua([[c[0], -c[1]] for c in m['cells']])},"]
        if name == "tower-base":
            o += [f"\t\t\tassets = {lua(dict(shell=PREFIX + name, door=DOOR_ASSET))},", '\t\t\tlabel = "Crownguard wall tower",', '\t\t\tkind = "tower",', "\t\t\thouse = true,",
                  f"\t\t\tplot = {lua((CELL, CELL))},", f"\t\t\tfootprint = {lua((CELL, CELL))},", f"\t\t\theight = {lua(SEG)},",
                  f"\t\t\tdoorPoint = {lua(g((0.0, -HALF - 3.5, 0.0)))},", f"\t\t\tchestSpot = {lua(g((*CHEST_SPOT, FLOOR)))},", "\t\t\tlootSpots = {},"]
        if m["trusses"]:
            o.append("\t\t\tladders = { " + ", ".join(lua(dict(position=g((t[0], t[1], (t[3] + t[4]) / 2)), size=(t[2], t[4] - t[3], t[2]))) for t in m["trusses"]) + " },")
        if name == "tower-base":
            col = dict(position=g((d["x"], d["mount_y"], FLOOR + 6.1)), size=(d["w"], 12.2, 0.8))
            leaf = dict(name="Leaf1", asset=DOOR_ASSET, position=g((d["hinge_x"], d["mount_y"], FLOOR)), yaw=0.0, hingeX=(1, 0, 0), hingeY=(0, 1, 0), hingeSign=d["sign"],
                        leafLength=d["leaf_len"], leafBack=d["leaf_back"], leafThickness=d["leaf_t"])
            o += ["\t\t\topenables = {", "\t\t\t\t{", f"\t\t\t\t\tid = \"door-1\", label = \"Door\", openAngle = {lua(d['angle'])}, openSeconds = 0.6,",
                  f"\t\t\t\t\tcollider = {lua(col)},", "\t\t\t\t\tleaves = {", "\t\t\t\t\t\t" + lua(leaf) + ",", "\t\t\t\t\t},", "\t\t\t\t},", "\t\t\t},"]
        if m["plug"]:
            o += ['\t\t\tplugParts = { "doorway-plugs", "doorway-plug-windows" },', "\t\t\tplugBoxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["plug"]] + ["\t\t\t},"]
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tcompositions = {"]
    for name, (fn, kw) in EXAMPLES.items():
        ps = fn()
        _e, info = check_composition(ps, mods, **kw)
        o += [f"\t\t{name} = {{", "\t\t\tplacements = {"]
        for p in ps:
            row = dict(module=p.mod, position=g(pivot(p, mods)), yaw=p.yaw, cell=[p.cell[0], -p.cell[1]], level=p.level)
            if p.mod == "tower-mid":
                row["first"] = p.level == 1
            o.append(f"\t\t\t\t{lua(row)},")
        o += ["\t\t\t},", "\t\t\tendcaps = {"]
        for e in info["ends"]:
            c, s = endcap(e, mods)
            o.append(f"\t\t\t\t{lua(dict(position=g(c), size=gsize(s)))},")
        o += ["\t\t\t},", "\t\t},"]
    o += ["\t},", "}", ""]
    return "\n".join(o)


def main(argv):
    if "--selftest" in argv:
        bad = 0
        ok, _ = check()
        print(f"positive check: {len(ok)} errors")
        bad += bool(ok)
        for label, e in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for line in e[:2]:
                print("   ", line)
            bad += not e
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e, info = check()
        if e:
            print("\n".join(e))
            return 1
        for n, i in info.items():
            print(f"{n}: {i['nodes']} walkway modules, {i['links']} links, {len(i['ends'])} open ends, access {'+'.join(i['access'])}")
        print("crown wall plan OK: modules, gate line and closed ring")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA)
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print(f"{DATA} is stale: run py -I tools/gen/crown_wall_layout.py --write")
            return 1
        print("crown wall data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
