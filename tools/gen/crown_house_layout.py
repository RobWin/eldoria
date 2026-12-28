"""Grid, collision data and composition check of the Crown house kit (env-crownhouse-*). Pure Python, no bpy.

  py -I tools/gen/crown_house_layout.py --check        module rules plus the four houses (hut, smithy, small barn, barn); exit 1 on error
  py -I tools/gen/crown_house_layout.py --selftest     every rule with a broken variant: each one must be reported (exit 1 if one passes)
  py -I tools/gen/crown_house_layout.py --write        write tools/studio/crown_house_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_house_layout.py --check-data   exit 1 when that file is stale (tests/crown-house.test.mjs)

Units: studs. Blender frame: x east, y north, z up, front (outside) = -Y. Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign.
A house is n segments of 8 studs long (x) and always two segments (16) deep; the ridge runs along x. Wall modules are centred ON the grid line of the
wall (thickness 1, so +-0.5 about the line), corner posts on the grid corners; wall pivot = middle of its segment(s) on the line, ground z = 0. The door
spans two segments. floor: pivot = middle of its 8 x 8 segment. roof-bay and gable-end are placed at z = 14 (wall top): their local z = 0 is the wall top;
the gable-end stands on the end line of the house and carries the roof overhang on its outside.
Yaw: front 0, right (+X) 90, back 180, left (-X) 270.
"""
from __future__ import annotations

import copy
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from crown_tower_layout import Box, aabb_box, box_row, g, lua  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "tools/studio/crown_house_data.luau"
PREFIX = "env-crownhouse-"
TOL = 1e-6

# ------------------------------------------------------------------ dimensions (single source for generator, collision and data)
SEG, HALF = 8.0, 4.0
DEPTH = 16.0                              # fixed: the roof section fits this depth only
STOREY = 14.0
FLOOR = 0.6                               # floor top
T2 = 0.5                                  # half wall thickness (collider)
POST = 1.6                                # corner post, square
NEED_W, NEED_H = 9.0, 12.0                # smallest clear doorway
DOOR = dict(w=9.0, h=12.0, hinge_x=-4.5, hinge_y=-0.35, leaf_t=0.6, len=8.95, back=0.0, angle=100, seconds=1.0, sign=-1)
WINDOW = dict(x=2.0, z0=4.8, z1=10.0, cols=2, rows=3, frame=0.6, bar=0.3, tones=("amber light", "amber deep"))
OPEN = dict(post=0.8, beam=12.6)          # posts at both segment ends, beam from here to the wall top
SLOPE, EAVE, ROOF_T, VERGE = 0.9, 9.6, 0.5, 1.6
PLATE = 8.5                               # |y| of the outer wall face, where the roof underside is 0.1 above the wall top
RIDGE_Z = 0.1 + SLOPE * PLATE             # roof underside at the ridge and at the eave, relative to the wall top
EAVE_Z = 0.1 + SLOPE * (PLATE - EAVE)
RIDGE_TOP = RIDGE_Z + 0.95                # upper edge of the ridge beam (visual)
GABLE_STEPS = 4
CHEST_HX, CHEST_HZ = 2.35, 1.6
WALLS = ("wall-stone", "wall-plaster", "wall-timber", "wall-timber-brace", "wall-window", "wall-door", "wall-open")
NAMES = ("floor",) + WALLS + ("corner-post", "roof-bay", "gable-end")
SPAN = {n: (1, 1) for n in NAMES}
SPAN.update({"wall-door": (2, 1), "roof-bay": (1, 2), "gable-end": (2, 1)})
YAW = {"front": 0, "right": 90, "back": 180, "left": 270}


def A(name, x0, x1, y0, y1, z0, z1):
    return aabb_box(name, "", x0, x1, y0, y1, z0, z1)


def roof_z(d):
    """Roof underside above the wall top at the distance d from the ridge."""
    return RIDGE_Z - SLOPE * d


def slope_box(name, side, a, b, along):
    """Tilted slab from the ridge to the eave. along "x": roof bay (side = sign of y), along "y": gable overhang (side = sign of x)."""
    ln = math.hypot(EAVE, RIDGE_Z - EAVE_Z)
    nu, nz = side * (RIDGE_Z - EAVE_Z) / ln, EAVE / ln
    u, z = side * EAVE / 2 + nu * ROOF_T / 2, (RIDGE_Z + EAVE_Z) / 2 + nz * ROOF_T / 2
    m = (a + b) / 2
    if along == "x":
        return Box(name, "", (m, u, z), (b - a, ln, ROOF_T), ex=(1, 0, 0), ez=(0, nu, nz))
    return Box(name, "", (u, m, z), (ln, b - a, ROOF_T), ex=(nz, 0, -nu), ez=(nu, 0, nz))


def door_openable():
    d = DOOR
    y0, y1 = d["hinge_y"] - d["leaf_t"] / 2, d["hinge_y"] + d["leaf_t"] / 2
    return dict(id="door-1", label="Door", angle=d["angle"], seconds=d["seconds"], collider=A("closed leaf", -d["w"] / 2, d["w"] / 2, y0, y1, FLOOR, FLOOR + d["h"]),
                leaves=[dict(name="Leaf1", hinge=(d["hinge_x"], d["hinge_y"], FLOOR), run=1, len=d["len"], back=d["back"], sign=d["sign"])])


def modules():
    """name -> dict(boxes (colliders), openable, window, tones)."""
    def mod(*boxes, **kw):
        return dict(dict(boxes=list(boxes), openable=None, window=None, tones=()), **kw)
    m = {"floor": mod(A("floor", -HALF, HALF, -HALF, HALF, 0.0, FLOOR))}
    for n in WALLS[:5]:
        m[n] = mod(A("wall body", -HALF, HALF, -T2, T2, 0.0, STOREY))
    w = WINDOW
    m["wall-window"].update(window=A("pane", -w["x"], w["x"], -T2, T2, w["z0"], w["z1"]), tones=w["tones"])
    c, top = DOOR["w"] / 2, FLOOR + DOOR["h"]
    m["wall-door"] = mod(A("wall jamb left", -SEG, -c, -T2, T2, 0.0, STOREY), A("wall jamb right", c, SEG, -T2, T2, 0.0, STOREY),
                         A("wall lintel", -c, c, -T2, T2, top, STOREY), openable=door_openable())
    o = OPEN
    m["wall-open"] = mod(A("post left", -HALF, -HALF + o["post"], -T2, T2, 0.0, STOREY), A("post right", HALF - o["post"], HALF, -T2, T2, 0.0, STOREY),
                         A("beam", -HALF + o["post"], HALF - o["post"], -T2, T2, o["beam"], STOREY))
    m["corner-post"] = mod(A("post corner", -POST / 2, POST / 2, -POST / 2, POST / 2, 0.0, STOREY))
    m["roof-bay"] = mod(*[slope_box("roof", s, -HALF, HALF, "x") for s in (-1, 1)])
    steps = []
    for k in range(GABLE_STEPS):
        z0, z1 = (RIDGE_Z - 0.5) * k / GABLE_STEPS, (RIDGE_Z - 0.5) * (k + 1) / GABLE_STEPS
        half = (RIDGE_Z - z1) / SLOPE                                             # stays below the roof underside; the stair gap is under one stud of roof slab
        steps.append(A(f"gable {k + 1}", -half, half, -T2, T2, z0, z1))
    m["gable-end"] = mod(*steps, *[slope_box("roof", s, -VERGE, 0.0, "y") for s in (-1, 1)])
    return m


# ------------------------------------------------------------------ rules of single modules
def check_modules(mods):
    errs = []
    if set(mods) != set(NAMES):
        errs.append("module names differ from the kit list")
    for name, m in mods.items():
        w, d = SPAN[name]
        for b in m["boxes"]:
            bb = b.aabb()
            if b.name == "roof":
                continue
            lim_y = d * HALF if name == "floor" else POST / 2
            if bb[0] < -w * HALF - TOL or bb[3] > w * HALF + TOL or bb[1] < -lim_y - TOL or bb[4] > lim_y + TOL or bb[2] < -TOL:
                errs.append(f"{name}: collider '{b.name}' leaves its segment")
            if name != "gable-end" and bb[5] > STOREY + TOL:
                errs.append(f"{name}: collider '{b.name}' is higher than the storey")
        if name in WALLS or name == "corner-post":
            if abs(max(b.aabb()[5] for b in m["boxes"]) - STOREY) > TOL:
                errs.append(f"{name}: does not reach the wall top {STOREY:g}")
        for b in m["boxes"]:
            if b.name.startswith("wall") and (name not in WALLS or name == "wall-open"):
                errs.append(f"{name}: box '{b.name}' would be read as a closed wall by HouseLayout")
            if b.name.startswith("floor") and name != "floor":
                errs.append(f"{name}: box '{b.name}' would be read as a floor by HouseLayout")
        if (m["openable"] is not None) != (name == "wall-door"):
            errs.append(f"{name}: exactly the door module carries one openable record")
        if name == "wall-window" and len(set(m["tones"])) < 2:
            errs.append(f"{name}: the panes need two amber tones")
    errs += door_errors(mods["wall-door"])
    o = mods["wall-open"]["boxes"]
    if min(b.aabb()[2] for b in o if abs(b.c[0]) < 1) < FLOOR + NEED_H - TOL:
        errs.append("wall-open: the beam hangs too low")
    return errs


def door_errors(m):
    op = m["openable"]
    if not isinstance(op, dict):
        return ["wall-door: exactly one openable record per door"]
    errs = []
    left = max(b.aabb()[3] for b in m["boxes"] if b.c[0] < -1)
    right = min(b.aabb()[0] for b in m["boxes"] if b.c[0] > 1)
    head = min([b.aabb()[2] for b in m["boxes"] if abs(b.c[0]) <= 1] or [STOREY])
    if right - left < NEED_W - TOL:
        errs.append(f"wall-door: clear width {right - left:g} is below {NEED_W:g}")
    if head - FLOOR < NEED_H - TOL:
        errs.append(f"wall-door: clear height {head - FLOOR:g} is below {NEED_H:g}")
    c = op["collider"].aabb()
    if c[0] > left + 0.05 or c[3] < right - 0.05 or c[2] > FLOOR + 0.05 or c[5] < head - 0.05:
        errs.append("wall-door: the closed leaf collider does not fill the opening")
    if len(op["leaves"]) != 1 or op["leaves"][0]["name"] != "Leaf1":
        errs.append("wall-door: exactly one leaf mesh named Leaf1")
    else:
        lf = op["leaves"][0]
        if lf["hinge"][0] > left + 0.1 or lf["hinge"][0] + lf["len"] < right - 0.1:
            errs.append("wall-door: the leaf does not close the opening")
        if lf["sign"] != -1:
            errs.append("wall-door: the leaf must open outwards (it would sweep the room)")
    return errs


# ------------------------------------------------------------------ houses
class P:
    def __init__(self, mod, x, y, z=0.0, yaw=0, side=None):
        self.mod, self.x, self.y, self.z, self.yaw, self.side = mod, x, y, z, yaw, side

    def __repr__(self):
        return f"{self.mod}@{self.x:g},{self.y:g}/{self.yaw}"


def rot(x, y, yaw):
    a = math.radians(yaw)
    c, s = round(math.cos(a), 12), round(math.sin(a), 12)
    return x * c - y * s, x * s + y * c


def world_point(p, v):
    x, y = rot(v[0], v[1], p.yaw)
    return (p.x + x, p.y + y, p.z + v[2])


def world_box(p, b):
    """The box in the house frame: axis-parallel ones stay axis-parallel, tilted ones keep their axes turned."""
    if not b.tilted:
        q = [world_point(p, c) for c in b.corners()]
        lo, hi = [min(v[i] for v in q) for i in range(3)], [max(v[i] for v in q) for i in range(3)]
        return A(b.name, lo[0], hi[0], lo[1], hi[1], lo[2], hi[2])
    return Box(b.name, "", world_point(p, b.c), b.size, ex=(*rot(*b.ex[:2], p.yaw), b.ex[2]), ez=(*rot(*b.ez[:2], p.yaw), b.ez[2]))


def house(front, back, left, right, chest):
    """Module names per side: front and back from -X to +X, left and right from the front to the back. A door takes two entries ("wall-door", None)."""
    n = len(front)
    w = n * SEG
    ps = [P("floor", -w / 2 + (i + 0.5) * SEG, y) for i in range(n) for y in (-HALF, HALF)]
    for side, row in (("front", front), ("back", back), ("left", left), ("right", right)):
        ln = w if side in ("front", "back") else DEPTH
        for i, name in enumerate(row):
            if name is None:
                continue
            u = -ln / 2 + (i + SPAN[name][0] / 2) * SEG
            x, y = {"front": (u, -DEPTH / 2), "back": (u, DEPTH / 2), "left": (-w / 2, u), "right": (w / 2, u)}[side]
            ps.append(P(name, x, y, 0.0, YAW[side], side))
    ps += [P("corner-post", sx * w / 2, sy * DEPTH / 2) for sx in (-1, 1) for sy in (-1, 1)]
    ps += [P("roof-bay", -w / 2 + (i + 0.5) * SEG, 0.0, STOREY) for i in range(n)]
    ps += [P("gable-end", -w / 2, 0.0, STOREY, 270, "left"), P("gable-end", w / 2, 0.0, STOREY, 90, "right")]
    return dict(w=w, placements=ps, chest=chest)


HOUSES = {
    "hut": dict(label="Crown hut", closed=True, make=lambda: house(
        ["wall-door", None], ["wall-timber-brace", "wall-window"], ["wall-window", "wall-plaster"], ["wall-timber", "wall-timber-brace"], (-4.4, 5.2))),
    "smithy": dict(label="Crown smithy", closed=False, make=lambda: house(
        ["wall-door", None, "wall-open"], ["wall-stone", "wall-window", "wall-stone"], ["wall-window", "wall-stone"], ["wall-open", "wall-open"], (-8.4, 5.2))),
    "barn_small": dict(label="Crown small barn", closed=True, make=lambda: house(
        ["wall-door", None, "wall-timber-brace"], ["wall-timber", "wall-window", "wall-timber-brace"], ["wall-timber", "wall-timber-brace"], ["wall-window", "wall-timber"], (-8.4, 5.2))),
    "barn": dict(label="Crown barn", closed=True, make=lambda: house(
        ["wall-timber-brace", "wall-door", None, "wall-timber-brace"], ["wall-timber", "wall-window", "wall-timber-brace", "wall-timber"],
        ["wall-timber", "wall-timber-brace"], ["wall-window", "wall-timber"], (-12.4, 5.2))),
}


def spans(items):
    """Merge touching (a, b) intervals."""
    out = []
    for a, b in sorted(items):
        if out and a <= out[-1][1] + 1e-4:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def merged(h, mods):
    """Collision boxes of the whole house: one floor, walls merged along their side, one roof slab per slope, the rest as placed."""
    w, ps = h["w"], h["placements"]
    out = []
    fl = [world_box(p, b).aabb() for p in ps for b in mods[p.mod]["boxes"] if b.name == "floor"]
    for y0, y1 in {(min(f[1] for f in fl), max(f[4] for f in fl))} if fl else ():
        for a, b in spans([(f[0], f[3]) for f in fl]):                                    # reaches to the outer wall face: threshold and open bay included
            out.append(A("floor", a - T2, b + T2, y0 - T2, y1 + T2, 0.0, FLOOR))
    for side in YAW:
        ax = 0 if side in ("front", "back") else 1
        rows = {}
        for p in ps:
            if p.side == side:
                for b in mods[p.mod]["boxes"]:
                    if b.name.startswith("wall"):
                        bb = world_box(p, b).aabb()
                        rows.setdefault((round(bb[1 - ax], 4), round(bb[4 - ax], 4), round(bb[2], 4), round(bb[5], 4)), []).append((bb[ax], bb[ax + 3]))
        k = 0
        for (c0, c1, z0, z1), iv in sorted(rows.items(), key=lambda r: r[0][2]):
            for a, b in spans(iv):
                k += 1
                out.append(A(f"wall {side} {k}", *((a, b, c0, c1) if ax == 0 else (c0, c1, a, b)), z0, z1))
    roofs = {}
    for p in ps:
        for b in mods[p.mod]["boxes"]:
            if b.name == "roof":
                wb = world_box(p, b)
                bb = wb.aabb()
                roofs.setdefault(1 if wb.c[1] > 0 else -1, []).append((bb[0], bb[3]))
            elif b.name != "floor" and not b.name.startswith("wall"):
                out.append(world_box(p, b))
    for s, iv in sorted(roofs.items()):
        for a, b in spans(iv):
            sl = slope_box("roof", s, a, b, "x")
            out.append(Box("roof", "", (sl.c[0], sl.c[1], sl.c[2] + STOREY), sl.size, ex=sl.ex, ez=sl.ez))
    return out


def open_leaf(p, op):
    """Box round the open leaf in the house frame."""
    lf = op["leaves"][0]
    pts = []
    for u in (-lf["back"], lf["len"]):
        for v in (-DOOR["leaf_t"] / 2, DOOR["leaf_t"] / 2):
            x, y = rot(u, v, lf["sign"] * op["angle"])
            pts.append(world_point(p, (lf["hinge"][0] + x, lf["hinge"][1] + y, 0)))
    c = op["collider"].aabb()
    return A("open leaf", min(q[0] for q in pts), max(q[0] for q in pts), min(q[1] for q in pts), max(q[1] for q in pts), c[2], c[5])


def record(h, mods):
    """Everything the data file says about one house."""
    doors = [(p, mods[p.mod]["openable"]) for p in h["placements"] if mods[p.mod]["openable"]]
    return dict(w=h["w"], boxes=merged(h, mods), doors=[(p, op, world_box(p, op["collider"])) for p, op in doors], leaves=[open_leaf(p, op) for p, op in doors],
                windows=[world_box(p, mods[p.mod]["window"]) for p in h["placements"] if mods[p.mod]["window"]], chest=h["chest"], placements=h["placements"])


# ------------------------------------------------------------------ house rules
def hit(a, b, eps=1e-4):
    return all(a[i] < b[i + 3] - eps and b[i] < a[i + 3] - eps for i in range(3))


def flood(solids, w, start, step, body):
    """Cells reached on foot from `start`; solids = (x0, y0, x1, y1), grown by `body`. body 0: a point, finds every gap."""
    nx, ny = int((w / 2 + 6) / step), int((DEPTH / 2 + 6) / step)
    blocked = set()
    for x0, y0, x1, y1 in solids:
        for i in range(max(-nx, math.ceil((x0 - body - TOL) / step)), min(nx, math.floor((x1 + body + TOL) / step)) + 1):
            for k in range(max(-ny, math.ceil((y0 - body - TOL) / step)), min(ny, math.floor((y1 + body + TOL) / step)) + 1):
                blocked.add((i, k))
    s = (round(start[0] / step), round(start[1] / step))
    seen, todo = {s}, [s]
    while todo:
        i, k = todo.pop()
        for c in ((i + 1, k), (i - 1, k), (i, k + 1), (i, k - 1)):
            if abs(c[0]) <= nx and abs(c[1]) <= ny and c not in blocked and c not in seen:
                seen.add(c)
                todo.append(c)
    return seen


def flat(boxes, z0, z1):
    out = []
    for b in boxes:
        bb = b.aabb()
        if b.name not in ("floor", "roof") and bb[2] < z1 and bb[5] > z0:
            out.append((bb[0], bb[1], bb[3], bb[4]))
    return out


def check_house(h, mods, closed, extra=()):
    bad = [p for p in h["placements"] if p.yaw % 90 or p.mod not in mods]
    if bad:
        return [f"{p}: yaw is not a multiple of 90 or the module is unknown" for p in bad]
    errs = []
    w, ps = h["w"], h["placements"]
    # grid: every wall segment, floor segment, corner, roof bay and gable exactly once
    for side in YAW:
        ax = 0 if side in ("front", "back") else 1
        ln = w if ax == 0 else DEPTH
        iv = sorted(((p.x, p.y)[ax] - SPAN[p.mod][0] * HALF, (p.x, p.y)[ax] + SPAN[p.mod][0] * HALF) for p in ps if p.mod in WALLS and p.side == side)
        at = -ln / 2
        for a, b in iv:
            if abs(a - at) > TOL:
                errs.append(f"{side}: wall segments overlap or leave a gap at {at:g}")
            at = b
        if abs(at - ln / 2) > TOL:
            errs.append(f"{side}: the wall line ends at {at:g}, expected {ln / 2:g}")
    n = round(w / SEG)
    for mod, want in (("floor", {(-w / 2 + (i + 0.5) * SEG, y) for i in range(n) for y in (-HALF, HALF)}), ("roof-bay", {(-w / 2 + (i + 0.5) * SEG, 0.0) for i in range(n)}),
                      ("corner-post", {(sx * w / 2, sy * DEPTH / 2) for sx in (-1, 1) for sy in (-1, 1)}), ("gable-end", {(-w / 2, 0.0), (w / 2, 0.0)})):
        got = [(p.x, p.y) for p in ps if p.mod == mod]
        if sorted(got) != sorted(want):
            errs.append(f"{mod}: placements do not match the grid ({len(got)} of {len(want)})")
    r = record(h, mods)
    boxes = r["boxes"] + list(extra)
    if sum(b.name == "floor" for b in boxes) != 1:
        errs.append("the house needs exactly ONE merged floor box")
    for side in ("left", "right"):
        low = [b for b in boxes if b.name.startswith(f"wall {side}")]
        if len(low) != (1 if closed or side == "left" else 0):
            errs.append(f"{side}: {len(low)} side wall boxes (HouseLayout.room needs one merged box, or none on the open side)")
    if not r["doors"]:
        return errs + ["no door"]
    # doorway: the clear opening, three studs to both sides, free of everything but the floor
    for p, op, col in r["doors"]:
        q = [world_point(p, (sx * (DOOR["w"] / 2 - 0.01), sy, 0)) for sx in (-1, 1) for sy in (-3.0, 3.0)]
        way = (min(v[0] for v in q), min(v[1] for v in q), FLOOR + 0.01, max(v[0] for v in q), max(v[1] for v in q), FLOOR + NEED_H - 0.01)
        errs += [f"collider '{b.name}' stands in the doorway" for b in boxes if b.name != "floor" and hit(way, b.aabb())]
        cx, cy = h["chest"]
        if hit(way, (cx - CHEST_HX, cy - CHEST_HZ, FLOOR, cx + CHEST_HX, cy + CHEST_HZ, FLOOR + 3)):
            errs.append("the chest stands in the doorway")
    cx, cy = h["chest"]
    if abs(cx) + CHEST_HX > w / 2 - T2 or abs(cy) + CHEST_HZ > DEPTH / 2 - T2:
        errs.append("the chest does not fit into the room")
    # closed with the door shut: a point must not get in at any height between floor and wall top
    shut = boxes + [col for _p, _o, col in r["doors"]]
    out, step = (0.0, -DEPTH / 2 - 5), 0.25
    leaks = [z for z in (0.9, 4.0, 8.0, 12.4, 13.0, 13.9) if (round(cx / step), round(cy / step)) in flood(flat(shut, z, z), w, out, step, 0.0)]
    if closed and leaks:
        errs.append(f"not closed with the door shut (gap at height {leaks})")
    # on foot (body half width 1): through the door; an open bay lets one in with the door shut, too
    foot = (round(cx / 0.5), round((cy - CHEST_HZ - 1.5) / 0.5))
    if foot not in flood(flat(boxes, FLOOR + 0.6, FLOOR + 6), w, out, 0.5, 1.0):
        errs.append("the chest cannot be reached from outside with the door open")
    if closed is False:
        if foot not in flood(flat(shut, FLOOR + 0.6, FLOOR + 6), w, out, 0.5, 1.0):
            errs.append("the open bay does not lead inside")
        bay = [(bb[0], bb[1], bb[3], bb[4]) for p in ps if p.mod == "wall-open" for bb in [world_box(p, A("", -HALF, HALF, -T2, T2, 0, 1)).aabb()]]
        if foot not in flood(flat(boxes, FLOOR + 0.6, FLOOR + 6) + bay, w, out, 0.5, 1.0):
            errs.append("the door itself does not lead inside")
    # roof over the outer edge of the corner posts
    slabs = [b.aabb() for b in boxes if b.name == "roof"]
    ex, ey = w / 2 + POST / 2, DEPTH / 2 + POST / 2
    for i in range(41):
        for k in range(41):
            x, y = -ex + 2 * ex * i / 40, -ey + 2 * ey * k / 40
            if not any(s[0] - TOL <= x <= s[3] + TOL and s[1] - TOL <= y <= s[4] + TOL for s in slabs):
                return errs + [f"the roof does not cover the footprint at ({x:g}, {y:g})"]
    return errs


def check():
    mods = modules()
    errs = check_modules(mods)
    for name, spec in HOUSES.items():
        errs += [f"{name}: {e}" for e in check_house(spec["make"](), mods, spec["closed"])]
    return errs


def selftest_cases():
    def mod_case(fn):
        m = modules()
        fn(m)
        return check_modules(m)

    def comp(name, fn=None, extra=(), closed=None, mfn=None):
        h, m = HOUSES[name]["make"](), modules()
        if fn:
            fn(h)
        if mfn:
            mfn(m)
        return check_house(h, m, HOUSES[name]["closed"] if closed is None else closed, extra)

    def door(w=9.0, h=12.0):
        def fn(m):
            c, top = w / 2, FLOOR + h
            m["wall-door"]["boxes"] = [A("wall jamb left", -SEG, -c, -T2, T2, 0, STOREY), A("wall jamb right", c, SEG, -T2, T2, 0, STOREY), A("wall lintel", -c, c, -T2, T2, top, STOREY)]
            m["wall-door"]["openable"]["collider"] = A("closed leaf", -c, c, -0.65, -0.05, FLOOR, top)
        return fn

    def leaf(**kw):
        return lambda m: m["wall-door"]["openable"]["leaves"][0].update(kw)

    def drop(mod, k=0):
        def fn(h):
            h["placements"].remove([p for p in h["placements"] if p.mod == mod][k])
        return fn

    def two(m):
        m["wall-door"]["openable"] = [m["wall-door"]["openable"], copy.deepcopy(m["wall-door"]["openable"])]

    def yaw45(h):
        h["placements"][5].yaw = 45

    def chest(at):
        return lambda h: h.update(chest=at)

    def twice(h):
        h["placements"].append(copy.copy([p for p in h["placements"] if p.side == "back"][0]))

    def thin(m):
        m["wall-plaster"]["boxes"] = [A("wall body", -HALF, HALF - 0.5, -T2, T2, 0, STOREY)]

    def short_leaf_box(m):
        m["wall-door"]["openable"]["collider"] = A("closed leaf", -4.5, 3.5, -0.65, -0.05, FLOOR, FLOOR + 12)

    def small_roof(m):
        m["gable-end"]["boxes"] = [b for b in m["gable-end"]["boxes"] if b.name != "roof"]
    solid = [A("crate", 4.0, 8.0, -7.5, 7.5, 0.6, 8.0)]
    return [("door too low", mod_case(door(h=11.0))), ("door too narrow", mod_case(door(w=8.0))), ("two openable records", mod_case(two)),
            ("leaf too short", mod_case(leaf(len=6.0))), ("leaf opens inwards", mod_case(leaf(sign=1))), ("closed leaf leaves a gap", mod_case(short_leaf_box)),
            ("wall too low", mod_case(lambda m: m["wall-stone"].update(boxes=[A("wall body", -HALF, HALF, -T2, T2, 0, 12)]))),
            ("collider leaves its segment", mod_case(lambda m: m["wall-stone"].update(boxes=[A("wall body", -HALF - 1, HALF, -T2, T2, 0, STOREY)]))),
            ("open bay beam named wall", mod_case(lambda m: setattr(m["wall-open"]["boxes"][2], "name", "wall beam"))),
            ("window in one tone", mod_case(lambda m: m["wall-window"].update(tones=("amber light",)))),
            ("yaw 45", comp("hut", yaw45)), ("wall segment missing", comp("hut", drop("wall-plaster"))), ("wall segment twice", comp("barn", twice)),
            ("corner post missing", comp("hut", drop("corner-post"))), ("roof bay missing", comp("barn", drop("roof-bay", 1))), ("gable missing", comp("hut", drop("gable-end"))),
            ("floor segment missing", comp("barn", drop("floor", 2))), ("gap in a wall", comp("hut", mfn=thin)), ("roof without overhang", comp("hut", mfn=small_roof)),
            ("no door", comp("hut", drop("wall-door"))), ("collider in the doorway", comp("hut", extra=[A("post", -1, 1, -9, -7, 0, 14)])),
            ("chest in the doorway", comp("hut", chest((0.0, -5.6)))), ("chest in the wall", comp("hut", chest((-7.0, 5.2)))),
            ("chest walled in", comp("barn", extra=[A("shelf", -15.5, 15.5, 0.0, 1.0, 0, 8)])),
            ("smithy taken as closed", comp("smithy", closed=True)), ("open bay blocked", comp("smithy", extra=[b for b in solid]))]


# ------------------------------------------------------------------ Roblox data
def gsize(s):
    return (s[0], s[2], s[1])


def plain(b):
    return dict(position=g(b.c), size=gsize(b.size))


def openable_rows(op, p, ind):
    lf = op["leaves"][0]
    col = op["collider"] if p is None else world_box(p, op["collider"])
    hinge = lf["hinge"] if p is None else world_point(p, lf["hinge"])
    leaf = dict(name=lf["name"], asset=PREFIX + "wall-door", mesh=lf["name"], position=g(hinge), yaw=0.0 if p is None else p.yaw, hingeX=(1, 0, 0), hingeY=(0, 1, 0), hingeSign=lf["sign"],
                runsX=lf["run"], leafLength=lf["len"], leafBack=lf["back"], leafThickness=DOOR["leaf_t"])
    return [f"{ind}openables = {{", f"{ind}\t{{", f"{ind}\t\tid = {lua(op['id'])}, label = {lua(op['label'])}, openAngle = {lua(op['angle'])}, openSeconds = {lua(op['seconds'])},",
            f"{ind}\t\tclearWidth = {lua(op['collider'].size[0])}, clearHeight = {lua(op['collider'].size[2])},",
            f"{ind}\t\tcollider = {lua(plain(col))},", f"{ind}\t\tleaves = {{ {lua(leaf)} }},", f"{ind}\t}},", f"{ind}}},"]


def data_text():
    mods = modules()
    o = ["-- Generated by tools/gen/crown_house_layout.py. Do not edit by hand.",
         "-- Crown house kit. Frame: x right, y up, front (outside) = +Z, studs, ground y = 0. Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0).",
         "-- Walls stand centred on the 8 stud grid lines, corner posts on the grid corners; roof-bay and gable-end are placed at y = storey (their local y = 0 is the wall top).",
         "-- modules.boxes: colliders of one module. houses.boxes: the SAME colliders merged for the whole house (one floor, one box per closed side wall, one slab per roof slope):",
         "-- use either set, never both. Tilted boxes: CFrame.fromMatrix(position, xAxis, yAxis). Visual meshes never collide.",
         "-- openables: one door record; the collider is the closed leaf and is removed while open. Leaf1 is a mesh inside the wall-door asset with its pivot at the hinge foot;",
         "-- hingeSign -1 opens outwards. houses follow HouseLayout.Input: doors, windows, leaves (door leaf in the open position) as position / size, reserved in its own shape.",
         "-- footprint: outer edge of the corner posts; bounds: roof overhang included, door leaf shut.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ segment = {lua(SEG)}, depth = {lua(DEPTH)}, storey = {lua(STOREY)}, floor = {lua(FLOOR)}, wall = {lua(2 * T2)} }},",
         f"\tdoorway = {{ width = {lua(DOOR['w'])}, height = {lua(DOOR['h'])} }},", "\tmodules = {"]
    for name, m in mods.items():
        o += [f"\t\t[{lua(name)}] = {{", f"\t\t\tasset = {lua(PREFIX + name)},", f"\t\t\tsegments = {lua(SPAN[name])},"]
        if m["window"]:
            o.append(f"\t\t\twindow = {lua(plain(m['window']))},")
        if m["openable"]:
            o += openable_rows(m["openable"], None, "\t\t\t")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\thouses = {"]
    for name, spec in HOUSES.items():
        r = record(spec["make"](), mods)
        p, op, _c = r["doors"][0]
        cx, cy = r["chest"]
        o += [f"\t\t{name} = {{", f"\t\t\tlabel = {lua(spec['label'])}, kind = \"house\", closed = {lua(spec['closed'])},",
              f"\t\t\tfootprint = {lua((r['w'] + POST, DEPTH + POST))}, bounds = {lua((r['w'] + 2 * VERGE, 2 * EAVE))}, height = {lua(STOREY + RIDGE_TOP)},",
              f"\t\t\tdoorPoint = {lua(g((p.x, p.y - 3.5, 0.0)))},", f"\t\t\tchestSpot = {lua(g((cx, cy, FLOOR)))},",
              f"\t\t\treserved = {{ {lua(dict(x=cx, z=-cy, hx=CHEST_HX, hz=CHEST_HZ, turn=0))} }},",
              f"\t\t\tdoors = {lua([plain(c) for _p, _o, c in r['doors']])},", f"\t\t\twindows = {lua([plain(b) for b in r['windows']])},", f"\t\t\tleaves = {lua([plain(b) for b in r['leaves']])},"]
        o += openable_rows(op, p, "\t\t\t")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in r["boxes"]] + ["\t\t\t},", "\t\t\tplacements = {"]
        o += ["\t\t\t\t" + lua(dict(module=q.mod, position=g((q.x, q.y, q.z)), yaw=q.yaw)) + "," for q in r["placements"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "}", ""]
    return "\n".join(o)


def main(argv):
    if "--selftest" in argv:
        ok = check()
        print(f"positive check: {len(ok)} errors")
        bad = bool(ok)
        for label, e in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for line in e[:2]:
                print("   ", line)
            bad = bad or not e
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e = check()
        if e:
            print("\n".join(e))
            return 1
        for name, spec in HOUSES.items():
            h = spec["make"]()
            r = record(h, modules())
            print(f"{name}: {h['w']:g} x {DEPTH:g}, {len(h['placements'])} modules, {len(r['boxes'])} colliders, {'closed' if spec['closed'] else 'open bay'}")
        print("crown house plan OK: modules, hut, smithy, small barn and barn")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA)
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print(f"{DATA} is stale: run py -I tools/gen/crown_house_layout.py --write")
            return 1
        print("crown house data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
