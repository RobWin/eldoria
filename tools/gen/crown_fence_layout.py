"""Grid, collision data and composition check of the Crown fence kit (env-crownfence-*). Pure Python, no bpy.

  py -I tools/gen/crown_fence_layout.py --check        module rules (jump limits, colliders, gates) plus the example compositions (yard ring, wooden yard, mixed line); exit 1 on error
  py -I tools/gen/crown_fence_layout.py --selftest     every rule with a broken variant: each one must be reported (exit 1 if one passes)
  py -I tools/gen/crown_fence_layout.py --write        write tools/studio/crown_fence_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_fence_layout.py --check-data   exit 1 when that file is stale (tests/crown-fence.test.mjs)

Units: studs. Blender frame: x east, y north, z up, front (outside) = -Y. The grid is one SEGMENT of 8 studs (half of the 16 stud castle cell). A module is
authored about its PIVOT = centre of the bounding rectangle of its occupied segments, ground z = 0. The low wall, the low fence and the half high fence occupy ONE
segment, the high wall, the high fence and both gates TWO along x (16 wide), each corner (stone or wood) an L of three segments in a 2 x 2 footprint (the fourth segment stays empty). A placement is (module, cell, yaw): `cell` is the lowest (x, y) segment of the turned footprint, yaw 0 / 90 / 180 / 270
counter-clockwise seen from above. Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign (CFrame.Angles(0, yaw, 0)).

Height rules (derived from the jump multipliers in src/shared/Eldoria/RaceData.luau and the 1.2 cap; default jump height 7.2 studs, height scales with the square):
  low pieces (wall-low, fence): every collider top <= LOW_LIMIT, so every race can jump onto and over them (slowest race: 7.2 * 0.85^2 = 5.2).
  high pieces (wall-high, both corners, fence-high, fence-high-half, both closed gates): every collider top >= HIGH_MIN = the highest possible jump at the cap plus the low limit
  plus a margin (7.2 * 1.2^2 + 3.8 + 0.5 = 14.7, rounded up to 15), so it cannot be cleared even from an adjoining low piece.

Closed rings (CLOSED): a flood fill over the collision boxes (character radius CHAR_R, gates closed) from the middle of the yard must not reach the outside.
"""
from __future__ import annotations

import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from crown_tower_layout import aabb_box, box_row, g, lua  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "tools/studio/crown_fence_data.luau"
RACE_DATA = REPO / "src/shared/Eldoria/RaceData.luau"
PREFIX = "env-crownfence-"

# ------------------------------------------------------------------ grid and jump rules
SEG = 8.0                                 # one segment; the castle grid is 16
HALF = SEG / 2
JUMP_BASE, JUMP_CAP = 7.2, 1.2            # default Humanoid jump height in studs; the server never lets a multiplier go above the cap
LOW_CAP, LOW_FRACTION, HIGH_MARGIN = 3.8, 0.75, 0.5
TOL = 1e-6
CHAR_R, FLOOD_STEP = 0.9, 0.2              # character radius and grid step of the closed-ring flood fill

# ------------------------------------------------------------------ dimensions (single source for generator, collision and data)
WALL_LOW = dict(t=3.0, body=2.8, end=3.6, end_w=1.4)                 # thickness y +-1.5; body 2.8, raised end blocks to 3.6
WALL_HIGH = dict(t=4.0, body=15.0, end=16.5, end_w=2.8)              # 16 wide, thickness y +-2; body collider to 15, raised end blocks visual only
CORNER = dict(t=4.0, body=15.0, end=16.5, end_w=2.8)                 # L in 2 x 2 segments: arm centrelines y = -4 (to -X) and x = +4 (to +Y), outer corner at (+X, -Y)
FENCE_LOW = dict(post_c=2.8, post_w=1.2, post_d=1.2, top=3.6, rail_t=0.8, rails=((1.0, 1.9), (2.3, 3.2)), col_y=0.6)
FENCE_HIGH = dict(post_c=7.1, post_w=1.6, post_d=1.6, top=15.0, post_top=15.4, tip=16.6, board_t=0.6, rail_t=0.5, rails=((3.0, 4.2), (10.8, 12.0)), col_y=0.8)
FENCE_HALF_POST_C = 3.1                   # one segment version of FENCE_HIGH (posts end 0.1 before the segment edge, as in the 16 wide piece)
# gate: one openable record with Leaf1 (+ Leaf2 for the double gate). hinge_x: hinge axis; the leaf runs `run` (+1 / -1) along x for `len` and `back` behind the axis.
GATE = dict(clear=8.0, need=8.0, top=15.0, side=12.2, peak=15.0, post=(4.0, 6.6), post_d=1.2, panel_d=0.6, col_t=0.4, leaf_t=0.8, angle=100, seconds=1.0,
            leaves=[dict(name="Leaf1", hinge_x=-4.0, run=1, len=7.95, back=0.2, sign=-1)], post_top=15.4, tip=16.6)
GATE_ARCHED = dict(clear=12.0, need=12.0, top=15.0, side=11.5, peak=15.0, post=(6.0, 8.0), post_d=1.7, panel_d=None, col_t=0.4, leaf_t=0.8, angle=100, seconds=1.0,
                   leaves=[dict(name="Leaf1", hinge_x=-6.0, run=1, len=5.95, back=0.2, sign=-1), dict(name="Leaf2", hinge_x=6.0, run=-1, len=5.95, back=0.2, sign=1)],
                   post_top=15.4, tip=16.6)
SEGMENTS = {"wall-low": 1, "fence": 1, "wall-high": 2, "fence-high": 2, "gate": 2, "gate-arched": 2, "wall-corner": 3, "fence-high-half": 1, "fence-corner": 3}
HIGH_NAMES = ("wall-high", "wall-corner", "fence-high", "fence-high-half", "fence-corner", "gate", "gate-arched")
LOW_NAMES = ("wall-low", "fence")
GATES = {"gate": GATE, "gate-arched": GATE_ARCHED}


# ------------------------------------------------------------------ jump limits from RaceData.luau
def race_mults(text=None):
    text = RACE_DATA.read_text(encoding="utf-8") if text is None else text
    return [float(v) for v in re.findall(r"JumpMult\s*=\s*([0-9.]+)", text)]


def jump_limits(mults=None, cap=JUMP_CAP, base=JUMP_BASE):
    """Heights from the jump multipliers: slowest race jumps base * min^2, the cap bounds the highest one."""
    mults = race_mults() if mults is None else mults
    lo, hi = min(mults), cap
    min_h, max_h = base * lo * lo, base * hi * hi
    low = min(LOW_CAP, LOW_FRACTION * min_h)
    return dict(minHeight=min_h, maxHeight=max_h, lowLimit=low, highMin=math.ceil((max_h + low + HIGH_MARGIN) * 2 - 1e-9) / 2, base=base, cap=cap)


def A(name, x0, x1, y0, y1, z0, z1, **kw):
    return aabb_box(name, "", x0, x1, y0, y1, z0, z1, **kw)


def gate_boxes(gt):
    p0, p1, d = gt["post"][0], gt["post"][1], gt["post_d"]
    out = [A("post left", -p1, -p0, -d, d, 0.0, gt["top"]), A("post right", p0, p1, -d, d, 0.0, gt["top"])]
    if gt["panel_d"]:
        pd = gt["panel_d"]
        out += [A("panel left", -HALF * 2, -p1, -pd, pd, 0.0, gt["top"]), A("panel right", p1, HALF * 2, -pd, pd, 0.0, gt["top"])]
    return out


def gate_openable(gt):
    c = gt["clear"]
    return dict(id="gate-1", label="Gate", angle=gt["angle"], seconds=gt["seconds"], collider=A("closed leaf", -c / 2, c / 2, -gt["col_t"], gt["col_t"], 0.0, gt["top"]),
                leaves=[dict(lf) for lf in gt["leaves"]])


def modules():
    """name -> dict(cells, kind low|high, edges ((cell, side) where the line continues), boxes (colliders), openable)."""
    m = {}
    w, h = WALL_LOW, HALF
    m["wall-low"] = dict(cells=[(0, 0)], kind="low", edges=[((0, 0), "W"), ((0, 0), "E")], openable=None, boxes=[
        A("stone body", -h, h, -w["t"] / 2, w["t"] / 2, 0.0, w["body"]),
        A("stone end left", -h, -h + w["end_w"], -w["t"] / 2, w["t"] / 2, w["body"], w["end"]),
        A("stone end right", h - w["end_w"], h, -w["t"] / 2, w["t"] / 2, w["body"], w["end"])])
    w = WALL_HIGH
    m["wall-high"] = dict(cells=[(0, 0), (1, 0)], kind="high", edges=[((0, 0), "W"), ((1, 0), "E")], openable=None, boxes=[
        A("stone body", -SEG, SEG, -w["t"] / 2, w["t"] / 2, 0.0, w["body"])])
    c = CORNER
    t2 = c["t"] / 2
    m["wall-corner"] = dict(cells=[(0, 0), (1, 0), (1, 1)], kind="high", edges=[((0, 0), "W"), ((1, 1), "N")], openable=None, boxes=[
        A("stone body a", -SEG, HALF + t2, -HALF - t2, -HALF + t2, 0.0, c["body"]), A("stone body b", HALF - t2, HALF + t2, -HALF + t2, SEG, 0.0, c["body"])])
    f = FENCE_LOW
    m["fence"] = dict(cells=[(0, 0)], kind="low", edges=[((0, 0), "W"), ((0, 0), "E")], openable=None, boxes=[A("fence body", -h, h, -f["col_y"], f["col_y"], 0.0, f["top"])])
    f = FENCE_HIGH
    m["fence-high"] = dict(cells=[(0, 0), (1, 0)], kind="high", edges=[((0, 0), "W"), ((1, 0), "E")], openable=None, boxes=[
        A("fence body", -SEG, SEG, -f["col_y"], f["col_y"], 0.0, f["top"])])
    for name, gt in GATES.items():
        m[name] = dict(cells=[(0, 0), (1, 0)], kind="high", edges=[((0, 0), "W"), ((1, 0), "E")], openable=gate_openable(gt), boxes=gate_boxes(gt))
    f = FENCE_HIGH
    m["fence-high-half"] = dict(cells=[(0, 0)], kind="high", edges=[((0, 0), "W"), ((0, 0), "E")], openable=None, boxes=[
        A("fence body", -h, h, -f["col_y"], f["col_y"], 0.0, f["top"])])
    cy = f["col_y"]                                                     # same cells, centrelines and edges as wall-corner: interchangeable
    m["fence-corner"] = dict(cells=[(0, 0), (1, 0), (1, 1)], kind="high", edges=[((0, 0), "W"), ((1, 1), "N")], openable=None, boxes=[
        A("fence body a", -SEG, HALF + cy, -HALF - cy, -HALF + cy, 0.0, f["top"]), A("fence body b", HALF - cy, HALF + cy, -HALF + cy, SEG, 0.0, f["top"])])
    return m


def local_cell_rect(mod, c):
    """Local rectangle (x0, y0, x1, y1) of segment c in the module frame (pivot = centre of the bounding rectangle of the segments)."""
    w, d = size_cells(mod)
    x0, y0 = (c[0] - w / 2) * SEG, (c[1] - d / 2) * SEG
    return x0, y0, x0 + SEG, y0 + SEG


# ------------------------------------------------------------------ rules of single modules
def height_errors(name, mod, lim):
    tops = [b.aabb()[5] for b in mod["boxes"] if b.collide]
    if mod.get("openable"):
        tops.append(mod["openable"]["collider"].aabb()[5])
    if mod["kind"] == "low":
        return [f"{name}: collider top {max(tops):g} is above the low limit {lim['lowLimit']:g} (not jumpable by every race)"] if max(tops) > lim["lowLimit"] + TOL else []
    return [f"{name}: collider top {min(tops):g} is below the high minimum {lim['highMin']:g} (could be cleared by a jump)"] if min(tops) < lim["highMin"] - TOL else []


def check_modules(mods, lim=None):
    lim = lim or jump_limits()
    errs = []
    for name, mod in mods.items():
        errs += [f"{name}: box '{b.name}' starts with wall or floor (HouseLayout would read it as a room)" for b in mod["boxes"] if b.name.startswith(("wall", "floor"))]
        errs += height_errors(name, mod, lim)
        n = len(mod["cells"])
        want = SEGMENTS[name]
        if n != want:
            errs.append(f"{name}: {n} segments, expected {want}")
        errs += footprint_errors(name, mod)
        errs += edge_errors(name, mod)
        solid = 2 if name == "fence-corner" else 1                      # one per straight run: only the L has two arms
        if name.startswith("fence") and sum(b.collide for b in mod["boxes"]) != solid:
            errs.append(f"{name}: a fence needs exactly {solid} solid collider(s), one per straight run (separate rails would be climbable)")
        if name in GATES:
            errs += gate_errors(name, mod, GATES[name]["need"])
        elif mod.get("openable"):
            errs.append(f"{name}: only gates are openable")
    return errs


def footprint_errors(name, mod):
    """Every collider lies in the bounding rectangle of the segments and does not reach into an empty segment of it (the corner's fourth cell)."""
    w, d = size_cells(mod)
    errs = []
    empty = [local_cell_rect(mod, (i, j)) for i in range(w) for j in range(d) if (i, j) not in mod["cells"]]
    for b in mod["boxes"] + ([mod["openable"]["collider"]] if mod.get("openable") else []):
        bb = b.aabb()
        if bb[0] < -w * HALF - TOL or bb[3] > w * HALF + TOL or bb[1] < -d * HALF - TOL or bb[4] > d * HALF + TOL or bb[2] < -TOL:
            errs.append(f"{name}: collider '{b.name}' leaves its occupied segments")
        elif any(bb[0] < r[2] - TOL and bb[3] > r[0] + TOL and bb[1] < r[3] - TOL and bb[4] > r[1] + TOL for r in empty):
            errs.append(f"{name}: collider '{b.name}' stands in an empty segment of the footprint")
    return errs


def edge_errors(name, mod):
    """Each declared continuation edge must lie on an occupied segment and a solid collider must reach that footprint edge on the segment's centreline."""
    errs = []
    for c, side in mod["edges"]:
        if c not in mod["cells"]:
            errs.append(f"{name}: edge {side} names the segment {c}, which the module does not occupy")
            continue
        x0, y0, x1, y1 = local_cell_rect(mod, c)
        dx, dy = DIRS[side]
        px, py = (x0 + x1) / 2 + dx * HALF, (y0 + y1) / 2 + dy * HALF
        if not any(b.collide and b.aabb()[0] - TOL <= px <= b.aabb()[3] + TOL and b.aabb()[1] - TOL <= py <= b.aabb()[4] + TOL and b.aabb()[2] <= TOL for b in mod["boxes"]):
            errs.append(f"{name}: no collider reaches the {side} edge of segment {c} on its centreline ({px:g}, {py:g}): the line would not join the neighbour")
    return errs


def gate_errors(name, mod, need):
    errs = []
    op = mod.get("openable")
    if not op:
        return [f"{name}: no openable record"]
    col = op["collider"].aabb()
    clear = col[3] - col[0]
    if clear < need - TOL:
        errs.append(f"{name}: clear width {clear:g} is below {need:g}")
    left = max([b.aabb()[3] for b in mod["boxes"] if b.c[0] < 0] or [-1e9])
    right = min([b.aabb()[0] for b in mod["boxes"] if b.c[0] > 0] or [1e9])
    if right - left < need - TOL:
        errs.append(f"{name}: gap between the fixed colliders is {right - left:g}, below {need:g}")
    for b in mod["boxes"]:
        bb = b.aabb()
        if bb[0] < clear / 2 - TOL and bb[3] > -clear / 2 + TOL:
            errs.append(f"{name}: collider '{b.name}' stands in or over the {clear:g} wide opening (no lintel, nothing overhead)")
    leaves = op["leaves"]
    if [lf["name"] for lf in leaves] != [f"Leaf{i + 1}" for i in range(len(leaves))] or len(leaves) != (2 if name == "gate-arched" else 1):
        errs.append(f"{name}: leaves must be Leaf1{' and Leaf2' if name == 'gate-arched' else ''} in the one openable record")
    spans = sorted(tuple(sorted((lf["hinge_x"] - lf["run"] * lf["back"], lf["hinge_x"] + lf["run"] * lf["len"]))) for lf in leaves)
    cover = -clear / 2
    for a, b in spans:
        if a > cover + 0.3:
            break
        cover = max(cover, b)
    if cover < clear / 2 - 0.3:
        errs.append(f"{name}: the leaves do not close the opening (cover to x = {cover:g})")
    return errs


# ------------------------------------------------------------------ placements
class P:
    def __init__(self, mod, cell, yaw=0):
        self.mod, self.cell, self.yaw = mod, cell, yaw

    def __repr__(self):
        return f"{self.mod}@{self.cell[0]},{self.cell[1]}/{self.yaw}"


def rot(x, y, yaw):
    c, s = {0: (1, 0), 90: (0, 1), 180: (-1, 0), 270: (0, -1)}[yaw % 360]
    return x * c - y * s, x * s + y * c


def size_cells(mod):
    return max(c[0] for c in mod["cells"]) + 1, max(c[1] for c in mod["cells"]) + 1


def pivot(p, mods):
    w, d = size_cells(mods[p.mod])
    if p.yaw % 180:
        w, d = d, w
    return ((p.cell[0] + w / 2) * SEG, (p.cell[1] + d / 2) * SEG, 0.0)


def world_cells(p, mods, pv=None):
    mod = mods[p.mod]
    w, d = size_cells(mod)
    px, py, _ = (pv or pivot)(p, mods)
    out = []
    for i, j in mod["cells"]:
        x, y = rot((i + 0.5 - w / 2) * SEG, (j + 0.5 - d / 2) * SEG, p.yaw)
        out.append((math.floor((px + x) / SEG), math.floor((py + y) / SEG)))
    return out


def world_aabb(p, mods, box, pv):
    px, py, _ = pv(p, mods)
    bb = box.aabb()
    (ax, ay), (bx, by) = rot(bb[0], bb[1], p.yaw), rot(bb[3], bb[4], p.yaw)
    return (px + min(ax, bx), py + min(ay, by), bb[2], px + max(ax, bx), py + max(ay, by), bb[5])


def aabb_overlap(a, b, eps=1e-4):
    return all(a[i] < b[i + 3] - eps and b[i] < a[i + 3] - eps for i in range(3))


DIRS = {"E": (1, 0), "N": (0, 1), "W": (-1, 0), "S": (0, -1)}


def world_edges(p, mods, pv=None):
    """(inside segment, outward direction) of every continuation edge of a placement; the segment is the declared one of the module, turned with the placement."""
    mod = mods[p.mod]
    cells = world_cells(p, mods, pv)
    return [(cells[mod["cells"].index(c)], tuple(round(v) for v in rot(*DIRS[s], p.yaw))) for c, s in mod["edges"]]


def check_composition(ps, mods, allow_ends=0, pv=pivot):
    errs = []
    bad = [p for p in ps if p.yaw % 90 or p.mod not in mods or any(c != int(c) for c in p.cell)]
    if bad:
        return [f"{p}: yaw {p.yaw} is not a multiple of 90, the segment is not whole or the module is unknown" for p in bad], {}
    at = {}
    for p in ps:
        for c in world_cells(p, mods, pv):
            at.setdefault(c, []).append(p)
    errs += [f"segment {c}: footprints overlap ({', '.join(map(str, lst))})" for c, lst in at.items() if len(lst) > 1]
    world = []
    for p in ps:
        cs = world_cells(p, mods, pv)
        x0, x1 = min(c[0] for c in cs) * SEG, (max(c[0] for c in cs) + 1) * SEG
        y0, y1 = min(c[1] for c in cs) * SEG, (max(c[1] for c in cs) + 1) * SEG
        out = []
        for b in mods[p.mod]["boxes"]:
            bb = world_aabb(p, mods, b, pv)
            if bb[0] < x0 - TOL or bb[1] < y0 - TOL or bb[3] > x1 + TOL or bb[4] > y1 + TOL:
                errs.append(f"{p}: collider '{b.name}' leaves the occupied segments (pivot or size wrong)")
            out.append((b, bb))
        world.append((p, out))
    for i, (p, a) in enumerate(world):
        for q, b in world[i + 1:]:
            errs += [f"{p} '{ba.name}' overlaps {q} '{bb_.name}'" for ba, aa in a for bb_, ab in b if aabb_overlap(aa, ab)]
    edges = {id(p): world_edges(p, mods, pv) for p in ps}
    keys = {k for lst in edges.values() for k in lst}
    ends, links = [], 0
    for p in ps:
        for cell, d in edges[id(p)]:
            if ((cell[0] + d[0], cell[1] + d[1]), (-d[0], -d[1])) in keys:
                links += 1
            else:
                ends.append((p, cell, d))
    if len(ends) > allow_ends:
        errs.append(f"{len(ends)} open ends, {allow_ends} allowed: " + ", ".join(f"{p}" for p, _c, _d in ends))
    return errs, dict(modules=len(ps), links=links // 2, ends=ends)


def closed_errors(ps, mods, radius=CHAR_R, step=FLOOD_STEP):
    """Flood fill on the ground plane: a character (circle) starting in the middle of the ring must not get outside. Closed gate leaves count as solid.
    The blocking radius is half a step smaller than the character, so a real gap can never fall between two grid points."""
    rects = [world_aabb(p, mods, b, pivot) for p in ps
             for b in [b for b in mods[p.mod]["boxes"] if b.collide] + ([mods[p.mod]["openable"]["collider"]] if mods[p.mod]["openable"] else [])]
    cells = [c for p in ps for c in world_cells(p, mods)]
    pad = 2 * radius + 1.0
    x0, y0 = min(c[0] for c in cells) * SEG - pad, min(c[1] for c in cells) * SEG - pad
    x1, y1 = (max(c[0] for c in cells) + 1) * SEG + pad, (max(c[1] for c in cells) + 1) * SEG + pad
    nx, ny = int((x1 - x0) / step) + 1, int((y1 - y0) / step) + 1
    r = radius - step / 2
    seen = bytearray(nx * ny)                                           # 1 = blocked or visited
    for bx0, by0, bz0, bx1, by1, _bz1 in rects:
        if bz0 > 5.0:
            continue                                                    # above a character's head
        for i in range(max(0, math.floor((bx0 - r - x0) / step)), min(nx, math.ceil((bx1 + r - x0) / step) + 1)):
            for j in range(max(0, math.floor((by0 - r - y0) / step)), min(ny, math.ceil((by1 + r - y0) / step) + 1)):
                x, y = x0 + i * step, y0 + j * step
                if math.hypot(max(bx0 - x, 0.0, x - bx1), max(by0 - y, 0.0, y - by1)) < r:
                    seen[i * ny + j] = 1
    si, sj = nx // 2, ny // 2
    if seen[si * ny + sj]:
        return ["the middle of the ring is blocked: no place to start the flood fill"]
    seen[si * ny + sj] = 1
    todo = [(si, sj)]
    while todo:
        i, j = todo.pop()
        if i in (0, nx - 1) or j in (0, ny - 1):
            return [f"the ring is not closed: a character of radius {radius:g} walks out to ({x0 + i * step:.1f}, {y0 + j * step:.1f})"]
        for a, b in ((i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)):
            if not seen[a * ny + b]:
                seen[a * ny + b] = 1
                todo.append((a, b))
    return []


def wooden_errors(ps, mods):
    return [f"{p}: not a high wooden piece" for p in ps if not p.mod.startswith(("fence", "gate")) or mods[p.mod]["kind"] != "high"]


# ------------------------------------------------------------------ examples
def yard():
    """Closed 6 x 6 segment ring (48 x 48 studs): four 2 x 2 corners, high wall in the south and east, high fence in the west, double gate in the north."""
    return [P("wall-corner", (4, 0), 0), P("wall-corner", (4, 4), 90), P("wall-corner", (0, 4), 180), P("wall-corner", (0, 0), 270),
            P("wall-high", (2, 0)), P("wall-high", (5, 2), 90), P("fence-high", (0, 2), 90), P("gate-arched", (2, 5), 180)]


def yard_wood():
    """The same 6 x 6 segment ring in wood only: four fence corners, two half pieces in the south, high fences east and west, the simple gate in the north."""
    return [P("fence-corner", (4, 0), 0), P("fence-corner", (4, 4), 90), P("fence-corner", (0, 4), 180), P("fence-corner", (0, 0), 270),
            P("fence-high-half", (2, 0)), P("fence-high-half", (3, 0)), P("fence-high", (5, 2), 90), P("fence-high", (0, 2), 270), P("gate", (2, 5), 180)]


def turned(ps, mods, yaw):
    """The same composition turned by `yaw` about the origin (a ring must stay closed for every yaw)."""
    out = []
    for p in ps:
        px, py, _ = pivot(p, mods)
        x, y = rot(px, py, yaw)
        ny = (p.yaw + yaw) % 360
        w, d = size_cells(mods[p.mod])
        if ny % 180:
            w, d = d, w
        out.append(P(p.mod, (round(x / SEG - w / 2), round(y / SEG - d / 2)), ny))
    return out


def line():
    """Mixed line along x: low wall, low fence, high fence, simple gate, high wall (two open ends)."""
    return [P("wall-low", (0, 0)), P("fence", (1, 0)), P("fence-high", (2, 0)), P("gate", (4, 0)), P("wall-high", (6, 0))]


EXAMPLES = {"yard": (yard, dict(allow_ends=0)), "line": (line, dict(allow_ends=2)), "yardWood": (yard_wood, dict(allow_ends=0))}
CLOSED = ("yard", "yardWood")             # rings that must also pass the flood fill


def selftest_cases():
    lim = jump_limits()

    def mod_case(fn, lm=None):
        m = modules()
        fn(m)
        return check_modules(m, lm)

    def comp(ps, name="yard", **kw):
        opts = dict(EXAMPLES[name][1])
        opts.update(kw)
        return check_composition(ps, modules(), **opts)[0]

    def tall_low(m):
        m["wall-low"]["boxes"][1] = A("stone end left", -HALF, -3, -1.5, 1.5, 3.0, 4.5)

    def short_high(m):
        m["wall-high"]["boxes"] = [A("stone body", -SEG, SEG, -2, 2, 0.0, 12.0)]

    def rails(m):
        m["fence"]["boxes"] = [A("rail 1", -HALF, HALF, -0.4, 0.4, 1.0, 1.9), A("rail 2", -HALF, HALF, -0.4, 0.4, 2.3, 3.2)]

    def named_wall(m):
        m["fence"]["boxes"][0].name = "wall body"

    def wide(m):
        m["wall-high"]["boxes"] = [A("stone body", -SEG - 1.0, SEG, -2, 2, 0.0, 15.0)]

    def one_cell_gate(m):
        m["gate"]["cells"] = [(0, 0)]

    def narrow_gate(m):
        m["gate"]["openable"]["collider"] = A("closed leaf", -3.5, 3.5, -0.4, 0.4, 0.0, 15.0)
        m["gate"]["boxes"] = [A("post left", -5.6, -3.5, -0.8, 0.8, 0.0, 15.0), A("post right", 3.5, 5.6, -0.8, 0.8, 0.0, 15.0)] + m["gate"]["boxes"][2:]

    def narrow_double(m):
        m["gate-arched"]["openable"]["collider"] = A("closed leaf", -5.0, 5.0, -0.4, 0.4, 0.0, 15.0)
        m["gate-arched"]["boxes"] = [A("post left", -8.0, -5.0, -1.0, 1.0, 0.0, 15.0), A("post right", 5.0, 8.0, -1.0, 1.0, 0.0, 15.0)]

    def lintel(m):
        m["gate-arched"]["boxes"].append(A("lintel", -6.0, 6.0, -1.0, 1.0, 15.0, 16.5))

    def two_records(m):
        m["gate"]["openable"] = [m["gate"]["openable"], m["gate"]["openable"]]

    def one_leaf(m):
        m["gate-arched"]["openable"]["leaves"] = m["gate-arched"]["openable"]["leaves"][:1]

    def short_leaf(m):
        m["gate"]["openable"]["leaves"][0]["len"] = 3.0

    def low_collider(m):
        m["gate"]["openable"]["collider"] = A("closed leaf", -4.0, 4.0, -0.4, 0.4, 0.0, 12.0)

    def fence_split(m):
        m["fence-high"]["boxes"] = [A("fence body", -SEG, SEG, -0.8, 0.8, 0.0, 15.0), A("rail", -SEG, SEG, -0.5, 0.5, 4.0, 5.0)]

    def short_edge(m):
        m["wall-high"]["boxes"] = [A("stone body", -SEG, SEG - 2.0, -2, 2, 0.0, 15.0)]

    def corner_fills(m):
        m["wall-corner"]["boxes"].append(A("stone body c", -6.0, -2.0, 2.0, 6.0, 0.0, 15.0))

    def corner_short_arm(m):
        m["wall-corner"]["boxes"][1] = A("stone body b", HALF - 2, HALF + 2, -HALF + 2, 4.0, 0.0, 15.0)

    def split_named(name):
        def fn(m):
            m[name]["boxes"].append(A("rail", -HALF, -HALF + 1.0, -HALF - 0.5, -HALF + 0.5, 0.0, 15.0) if name == "fence-corner" else A("rail", -HALF, HALF, -0.5, 0.5, 0.0, 15.0))
        return fn

    def ring(fn=None, ps=None):
        """Flood fill only: the wooden yard with a broken module or without a piece."""
        m = modules()
        if fn:
            fn(m)
        return closed_errors(ps or yard_wood(), m)

    def half_gap(m):                                                    # 2 studs between the two chained half pieces
        m["fence-high-half"]["boxes"] = [A("fence body", -HALF + 1.0, HALF - 1.0, -0.8, 0.8, 0.0, 15.0)]

    def arms_apart(m):
        m["fence-corner"]["boxes"][1] = A("fence body b", HALF - 0.8, HALF + 0.8, -HALF + 2.8, SEG, 0.0, 15.0)

    def gate_open(m):
        m["gate"]["openable"] = None

    def first_pivot(p, mods):
        return ((p.cell[0] + 0.5) * SEG, (p.cell[1] + 0.5) * SEG, 0.0)

    def swap(ps, cell, new):
        return [p for p in ps if p.cell != cell] + new
    r = yard()
    return [("low piece too tall", mod_case(tall_low)), ("high piece too low", mod_case(short_high)), ("fence with separate rails", mod_case(rails)),
            ("box named wall", mod_case(named_wall)), ("collider leaves its segment", mod_case(wide)), ("gate in one segment", mod_case(one_cell_gate)),
            ("gate opening too narrow", mod_case(narrow_gate)), ("double gate opening too narrow", mod_case(narrow_double)), ("lintel over the gate", mod_case(lintel)),
            ("two openable records", check_gate_records(two_records)), ("double gate with one leaf", mod_case(one_leaf)), ("leaf does not close the opening", mod_case(short_leaf)),
            ("closed gate too low", mod_case(low_collider)), ("fence with two solid boxes", mod_case(fence_split)),
            ("jump cap raised to 1.5", check_modules(modules(), jump_limits(cap=1.5))), ("a very poor jumper (0.5)", check_modules(modules(), jump_limits(mults=[0.5, 1.0]))),
            ("yaw 45", comp([P("wall-high", (2, 0), 45)] + r[1:])), ("segments overlap", comp(r + [P("wall-high", (5, 2), 90)])),
            ("pivot at the first segment", comp(r, pv=first_pivot)),
            ("corner turned the wrong way", comp(swap(r, (4, 0), [P("wall-corner", (4, 0), 90)]))),
            ("missing piece in the yard", comp([p for p in r if p.cell != (5, 2)])),
            ("wall short of its segment edge", mod_case(short_edge)), ("corner collider in the empty segment", mod_case(corner_fills)),
            ("corner arm short of the footprint edge", mod_case(corner_short_arm)),
            ("too many open ends", comp(line(), "line", allow_ends=0)),
            ("gate turned across the line", comp(swap(r, (2, 5), [P("gate-arched", (2, 5), 90)]))),
            ("half fence with two solid boxes", mod_case(split_named("fence-high-half"))), ("fence corner with three solid boxes", mod_case(split_named("fence-corner"))),
            ("wooden yard: half piece removed", ring(ps=[p for p in yard_wood() if p.cell != (3, 0)])), ("wooden yard: gap between half pieces", ring(half_gap)),
            ("wooden yard: corner arms apart", ring(arms_apart)), ("wooden yard: gate open", ring(gate_open)),
            ("wooden yard: stone corner", wooden_errors(yard_wood()[1:] + [P("wall-corner", (4, 0), 0)], modules()))]


def check_gate_records(fn):
    """A gate must carry exactly ONE openable record: a list of records is reported."""
    m = modules()
    fn(m)
    errs = []
    for n in GATES:
        if isinstance(m[n]["openable"], list):
            errs.append(f"{n}: {len(m[n]['openable'])} openable records, exactly one per gate model")
    return errs


def check():
    mods = modules()
    lim = jump_limits()
    errs = check_modules(mods, lim)
    info = {}
    for name, (fn, kw) in EXAMPLES.items():
        e, info[name] = check_composition(fn(), mods, **kw)
        errs += [f"{name}: {x}" for x in e]
    for name in CLOSED:
        ps = EXAMPLES[name][0]()
        errs += [f"{name}: {x}" for x in closed_errors(ps, mods)]
        for yaw in (90, 180, 270):
            errs += [f"{name} turned {yaw}: {x}" for x in check_composition(turned(ps, mods, yaw), mods, allow_ends=0)[0]]
    errs += [f"yardWood: {x}" for x in wooden_errors(yard_wood(), mods)]
    info["limits"] = lim
    return errs, info


# ------------------------------------------------------------------ Roblox data
def gsize(s):
    return (s[0], s[2], s[1])


def data_text():
    mods = modules()
    lim = jump_limits()
    o = ["-- Generated by tools/gen/crown_fence_layout.py. Do not edit by hand.",
         "-- Crown fence kit on an 8 stud segment grid (half the 16 stud castle cell). Frame: x right, y up, front (outside) = +Z, studs, module pivot = centre of its occupied segments at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0), then every box / openable relative to it.",
         "-- (A GLB import may carry its own part yaw of 180 degrees: see assets/catalog/roblox-model-ids-crown.md. This yaw is only the module yaw.)",
         "-- boxes: collision parts, visual meshes never collide. A straight fence is ONE box, the fence corner TWO (one per arm). Gates: exactly ONE openable record per model; its collider is the closed leaf and",
         "-- is removed (CanCollide/CanQuery false) while open. The leaves are the meshes named Leaf1 (and Leaf2 for the double gate) inside the gate asset: the mesh pivot is the hinge foot,",
         "-- position = hinge in the module frame, runsX = +1 / -1 is the direction the leaf extends from the hinge axis (leafBack lies behind it), hingeSign as in vr_orchouse_data.luau.",
         "-- jump: heights derived from the JumpMult values of RaceData.luau and the 1.2 cap. kind low: every collider top <= lowLimit; high: every collider top >= highMin.",
         "-- edges: where the line continues: the segment (cell, as in cells) and its side (x-, x+, back = away from the outside; in the Blender frame W, E, N).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ segment = {lua(SEG)} }},",
         "\tjump = " + lua(dict(baseHeight=lim["base"], cap=lim["cap"], minHeight=round(lim["minHeight"], 3), maxHeight=round(lim["maxHeight"], 3), lowLimit=lim["lowLimit"], highMin=lim["highMin"])) + ",",
         "\tmodules = {"]
    side = {"W": "x-", "E": "x+", "N": "back", "S": "front"}
    for name, m in mods.items():
        tops = [b.aabb()[5] for b in m["boxes"]] + ([m["openable"]["collider"].aabb()[5]] if m["openable"] else [])
        o += [f"\t\t[{lua(name)}] = {{", f"\t\t\tasset = {lua(PREFIX + name)},", f"\t\t\tcells = {lua([[c[0], -c[1]] for c in m['cells']])},", f"\t\t\tkind = {lua(m['kind'])},",
              f"\t\t\tcolliderTop = {lua(max(tops) if m['kind'] == 'low' else min(tops))},", f"\t\t\tedges = {lua([dict(cell=[c[0], -c[1]], side=side[s]) for c, s in m['edges']])},"]
        if m["openable"]:
            op = m["openable"]
            col = op["collider"]
            o += ["\t\t\topenables = {", "\t\t\t\t{", f"\t\t\t\t\tid = {lua(op['id'])}, label = {lua(op['label'])}, openAngle = {lua(op['angle'])}, openSeconds = {lua(op['seconds'])},",
                  f"\t\t\t\t\tclearWidth = {lua(col.size[0])},", f"\t\t\t\t\tcollider = {lua(dict(position=g(col.c), size=gsize(col.size)))},", "\t\t\t\t\tleaves = {"]
            for lf in op["leaves"]:
                row = dict(name=lf["name"], asset=PREFIX + name, mesh=lf["name"], position=g((lf["hinge_x"], 0.0, 0.0)), yaw=0.0, hingeX=(1, 0, 0), hingeY=(0, 1, 0), hingeSign=lf["sign"],
                           runsX=lf["run"], leafLength=lf["len"], leafBack=lf["back"], leafThickness=GATES[name]["leaf_t"])
                o.append("\t\t\t\t\t\t" + lua(row) + ",")
            o += ["\t\t\t\t\t},", "\t\t\t\t},", "\t\t\t},"]
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tcompositions = {"]
    for name, (fn, kw) in EXAMPLES.items():
        ps = fn()
        o += [f"\t\t{name} = {{", "\t\t\tplacements = {"]
        for p in ps:
            o.append("\t\t\t\t" + lua(dict(module=p.mod, position=g(pivot(p, mods)), yaw=p.yaw, cell=[p.cell[0], -p.cell[1]])) + ",")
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
            for line_ in e[:2]:
                print("   ", line_)
            bad += not e
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e, info = check()
        if e:
            print("\n".join(e))
            return 1
        lim = info.pop("limits")
        print(f"jump limits: slowest race {lim['minHeight']:.2f}, cap {lim['maxHeight']:.2f} -> low pieces <= {lim['lowLimit']:g}, high pieces >= {lim['highMin']:g}")
        for n, i in info.items():
            print(f"{n}: {i['modules']} modules, {i['links']} links, {len(i['ends'])} open ends")
        print("crown fence plan OK: modules, yard ring (every yaw), wooden yard (closed by flood fill) and mixed line")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA)
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print(f"{DATA} is stale: run py -I tools/gen/crown_fence_layout.py --write")
            return 1
        print("crown fence data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
