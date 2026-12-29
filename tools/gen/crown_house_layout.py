"""Grid, collision data and composition check of the Crown house kit (env-crownhouse-*). Pure Python, no bpy.

  py -I tools/gen/crown_house_layout.py --check        module rules plus the four rectangular houses and the L-house; exit 1 on error
  py -I tools/gen/crown_house_layout.py --selftest     every rule with a broken variant: each one must be reported (exit 1 if one passes)
  py -I tools/gen/crown_house_layout.py --write        write tools/studio/crown_house_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_house_layout.py --check-data   exit 1 when that file is stale (tests/crown-house.test.mjs)

Units: studs. Blender frame: x east, y north, z up, front (outside) = -Y. Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign.
A house is n segments of 8 studs long (x) and always two segments (16) deep; the ridge runs along x. Wall modules are centred ON the grid line of the
wall (thickness 1, so +-0.5 about the line), corner posts on the grid corners; wall pivot = middle of its segment(s) on the line, ground z = 0. The door
spans two segments. floor: pivot = middle of its 8 x 8 segment. roof-bay and gable-end are placed at z = 14 (wall top): their local z = 0 is the wall top;
the gable-end stands on the end line of the house and carries the roof overhang on its outside.
Yaw: front 0, right (+X) 90, back 180, left (-X) 270.
L-house: a main wing along x at the back and a second wing to the front at its left end, both 16 deep. roof-corner (pivot = middle of the 16 x 16 corner cell) covers
the corner and the first bay of each wing (to +X and to -Y): the eaves (9.6) reach past the half depth (8), so plain bays next to the corner would cross.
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
WINDOW = dict(x=2.0, z0=4.8, z1=10.0, cols=2, rows=3, frame=0.6, bar=0.3, lap=0.2, tones=("glass light", "glass shade"))      # lap: hidden edge of the pane sheet
OPEN = dict(post=0.8, beam=12.6)          # posts at both segment ends, beam from here to the wall top
SLOPE, EAVE, ROOF_T, VERGE = 0.9, 9.6, 0.5, 1.6
PLATE = 8.5                               # |y| of the outer wall face, where the roof underside is 0.1 above the wall top
RIDGE_Z = 0.1 + SLOPE * PLATE             # roof underside at the ridge and at the eave, relative to the wall top
EAVE_Z = 0.1 + SLOPE * (PLATE - EAVE)
RIDGE_TOP = RIDGE_Z + 0.95                # upper edge of the ridge beam (visual)
GABLE_STEPS = 4
CHEST_HX, CHEST_HZ = 2.35, 1.6
CORNER_ROWS = 4                           # collision strips per slope of the roof corner
PODEST = dict(w=10.4, y0=-1.6, y1=-T2, top=FLOOR)                        # in front of the door wall line; the door leaf bottom is at FLOOR + 0.08
DORMER = dict(x=2.1, face=-6.7, eave=5.0, over=0.65, front=0.75, wx=1.15, wz0=3.05, wz1=4.75, tones=("glass dark", "glass deep"))      # wall half width, front plane, wall top, roof overhangs, window
WALLS = ("wall-stone", "wall-plaster", "wall-timber", "wall-timber-brace", "wall-window", "wall-door", "wall-open")
NAMES = ("floor",) + WALLS + ("corner-post", "roof-bay", "gable-end", "roof-corner", "dormer", "podest")
ROOFS = ("roof-bay", "gable-end", "roof-corner", "dormer")               # placed at the wall top
SPAN = {n: (1, 1) for n in NAMES}
SPAN.update({"wall-door": (2, 1), "roof-bay": (1, 2), "gable-end": (2, 1), "roof-corner": (3, 3), "dormer": (1, 2), "podest": (2, 1)})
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


def slope_strip(side, d0, d1, a, b, along):
    """The part of a slope slab between the distances d0 and d1 from the ridge (same surface as slope_box)."""
    full = slope_box("roof", side, a, b, along)
    ln = math.hypot(EAVE, RIDGE_Z - EAVE_Z)
    nu, nz = side * (RIDGE_Z - EAVE_Z) / ln, EAVE / ln
    u, z = side * (d0 + d1) / 2 + nu * ROOF_T / 2, roof_z((d0 + d1) / 2) + nz * ROOF_T / 2
    size, m = (d1 - d0) / nz, (a + b) / 2
    if along == "x":
        return Box("roof", "", (m, u, z), (b - a, size, ROOF_T), ex=full.ex, ez=full.ez)
    return Box("roof", "", (u, m, z), (size, b - a, ROOF_T), ex=full.ex, ez=full.ez)


def slab_top(d):
    """Upper face of the roof slabs above the wall top at the distance d from the ridge."""
    return roof_z(d) + ROOF_T * math.hypot(1.0, SLOPE)


def corner_dist(x, y):
    """Distance from the L-shaped ridge in the frame of the roof corner: both wings meet in the vertical mitre plane x + y = 0."""
    return abs(y) if x + y >= 0 else abs(x)


def corner_boxes():
    """Stepped rows: rectangles that end before the hip or the valley, and one low flat box per row that closes the square on the mitre line."""
    out, end = [], DEPTH
    for k in range(CORNER_ROWS):
        d0, d1 = EAVE * k / CORNER_ROWS, EAVE * (k + 1) / CORNER_ROWS
        out += [slope_strip(1, d0, d1, -d0, end, "x"), slope_strip(-1, d0, d1, d1, end, "x"), slope_strip(-1, d0, d1, -end, d0, "y"), slope_strip(1, d0, d1, -end, -d1, "y")]
        top = slab_top(d1)
        out += [A("roof", -d1, -d0, d0, d1, top - ROOF_T, top), A("roof", d0, d1, -d1, -d0, top - ROOF_T, top)]
    return out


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
    m["roof-corner"] = mod(*corner_boxes())
    m["dormer"] = mod()                                                           # visual only: the roof-bay below it carries the collision
    q = PODEST
    m["podest"] = mod(A("entry step", -q["w"] / 2, q["w"] / 2, q["y0"], q["y1"], 0.0, q["top"]))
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
            lim_y = {"floor": d * HALF, "podest": VERGE}.get(name, POST / 2)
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
            errs.append(f"{name}: the panes need two glass tones")
    errs += door_errors(mods["wall-door"])
    o = mods["wall-open"]["boxes"]
    if min(b.aabb()[2] for b in o if abs(b.c[0]) < 1) < FLOOR + NEED_H - TOL:
        errs.append("wall-open: the beam hangs too low")
    errs += roof_errors("roof-corner", mods["roof-corner"]["boxes"], corner_dist, 0.0, (-EAVE, DEPTH, -DEPTH, EAVE), lambda x, y: x <= EAVE or y >= -EAVE)
    if mods["dormer"]["boxes"]:
        errs.append("dormer: visual only, it carries no collider")
    q = DORMER
    if q["x"] + q["over"] > HALF or q["face"] - q["front"] < -EAVE or q["eave"] + SLOPE * q["x"] > RIDGE_Z or q["wz0"] < slab_top(-q["face"]):
        errs.append("dormer: leaves its roof bay, rises above the ridge or its window is under the shingles")
    step = mods["podest"]["boxes"]
    if len(step) != 1:
        errs.append("podest: exactly one step, no lower one")
    for b in step:
        bb = b.aabb()
        if min(-bb[0], bb[3]) < NEED_W / 2 or bb[5] > FLOOR + TOL or bb[4] > -T2 + TOL:
            errs.append("podest: narrower than the doorway, higher than the floor or inside the wall")
    return errs


def roof_errors(name, boxes, dist, base, area, inside):
    """No roof slab rises above the roof surface (the plane of the roof-bay slabs, below the shingle edges) and the slabs cover the whole roof plan."""
    errs, slabs = [], [b for b in boxes if b.name == "roof"]
    for b in slabs:
        for i in range(5):
            for k in range(5):
                a = ((i / 4 - 0.5) * b.size[0], (k / 4 - 0.5) * b.size[1], b.size[2] / 2)
                q = [b.c[j] + b.ex[j] * a[0] + b.ey[j] * a[1] + b.ez[j] * a[2] for j in range(3)]
                if q[2] > base + slab_top(dist(q[0], q[1])) + 1e-4:
                    errs.append(f"{name}: a roof slab rises above the roof at ({q[0]:.2f}, {q[1]:.2f})")
                    break
            else:
                continue
            break
    bbs = [b.aabb() for b in slabs]
    x0, x1, y0, y1 = area
    n = 64
    for i in range(n + 1):
        for k in range(n + 1):
            x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * k / n
            if inside(x, y) and not any(s[0] - TOL <= x <= s[3] + TOL and s[1] - TOL <= y <= s[4] + TOL for s in bbs):
                return errs + [f"{name}: the roof slabs leave a hole at ({x:g}, {y:g})"]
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


def flood(solids, w, start, step, body, depth=DEPTH):
    """Cells reached on foot from `start`; solids = (x0, y0, x1, y1), grown by `body`. body 0: a point, finds every gap."""
    nx, ny = int((w / 2 + 6) / step), int((depth / 2 + 6) / step)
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


# ------------------------------------------------------------------ L-shaped houses (cell based, own rules; the rectangle rules above stay untouched)
def l_house(main, wing, walls, chest, dormers=()):
    """main: segments (8) of the main wing along x, 3 or more; wing: segments the second wing reaches out to the front, 1 or more. Origin = middle of the bounding box.
    walls: module names per wall run; back, front and front inner from -X to +X, left, right and right inner from the front to the back.
    dormers: (segment of the main wing, "front" or "back"), only on a roof-bay (segment 3 or later)."""
    w, d = main * SEG, DEPTH + wing * SEG
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    xj, yj = x0 + DEPTH, y1 - DEPTH                                                 # inner corner: right line of the wing, front line of the main wing
    runs = {"front": (x0, y0), "right inner": (xj, y0), "front inner": (xj, yj), "right": (x1, yj), "back": (x0, y1), "left": (x0, y0)}
    ps = [P("floor", x0 + (i + 0.5) * SEG, y1 - (j + 0.5) * SEG) for j in range(2 + wing) for i in range(main if j < 2 else 2)]
    for key, (sx, sy) in runs.items():
        side = key.split()[0]
        for i, name in enumerate(walls[key]):
            if name is not None:
                u = (i + SPAN[name][0] / 2) * SEG
                ps.append(P(name, *((sx + u, sy) if side in ("front", "back") else (sx, sy + u)), 0.0, YAW[side], key))
                if name == "wall-door":
                    ps.append(P("podest", ps[-1].x, ps[-1].y, 0.0, YAW[side]))
    ps += [P("corner-post", *c) for c in ((x0, y0), (xj, y0), (xj, yj), (x1, yj), (x1, y1), (x0, y1))]
    ps.append(P("roof-corner", x0 + SEG, y1 - SEG, STOREY))
    ps += [P("roof-bay", x0 + (i + 0.5) * SEG, y1 - SEG, STOREY) for i in range(3, main)]
    ps += [P("roof-bay", x0 + SEG, yj - (j + 0.5) * SEG, STOREY, 90) for j in range(1, wing)]
    ps += [P("gable-end", x1, y1 - SEG, STOREY, 90), P("gable-end", x0 + SEG, y0, STOREY, 0)]
    ps += [P("dormer", x0 + (i + 0.5) * SEG, y1 - SEG, STOREY, YAW[side]) for i, side in dormers]
    return dict(main=main, wing=wing, w=w, d=d, inner=(xj, yj), placements=ps, chest=chest, passage=A("passage", x0 + T2, xj - POST / 2, yj - T2, yj + T2, FLOOR, STOREY))


L_HOUSES = {
    "lhouse": dict(label="Crown L-house", make=lambda: l_house(4, 1, {
        "front": ["wall-door", None], "right inner": ["wall-timber"], "front inner": ["wall-window", "wall-timber-brace"], "right": ["wall-window", "wall-timber"],
        "back": ["wall-timber", "wall-window", "wall-timber-brace", "wall-timber"], "left": ["wall-window", "wall-timber-brace", "wall-window"]}, (12.4, 9.2), ((3, "front"),))),
}


def l_plain(main, wing):
    """Other sizes with plain walls: the check runs over them too, so the builder is not tied to the one shipped house."""
    p = "wall-plaster"
    return l_house(main, wing, {"front": ["wall-door", None], "right inner": [p] * wing, "front inner": [p] * (main - 2), "right": [p] * 2, "back": [p] * main, "left": [p] * (2 + wing)},
                   (main * HALF - 3.6, wing * HALF + 5.2))


def merged_l(h, mods):
    """One "floor" box (main wing, the room of HouseLayout), "boards wing" for the other wing, walls merged per wall run, everything else as placed."""
    out, ps, yj = [], h["placements"], h["inner"][1]
    fl = [world_box(p, b).aabb() for p in ps for b in mods[p.mod]["boxes"] if b.name == "floor"]
    main, wing = [f for f in fl if f[1] > yj - 1], [f for f in fl if f[1] < yj - 1]
    if main:
        out.append(A("floor", min(f[0] for f in main) - T2, max(f[3] for f in main) + T2, yj - T2, max(f[4] for f in main) + T2, 0.0, FLOOR))
    if wing:
        out.append(A("boards wing", min(f[0] for f in wing) - T2, max(f[3] for f in wing) + T2, min(f[1] for f in wing) - T2, yj - T2, 0.0, FLOOR))
    for key in dict.fromkeys(p.side for p in ps if p.side):
        ax, rows, k = 0 if key.split()[0] in ("front", "back") else 1, {}, 0
        for p in ps:
            for b in mods[p.mod]["boxes"] if p.side == key else ():
                if b.name.startswith("wall"):
                    bb = world_box(p, b).aabb()
                    rows.setdefault((round(bb[1 - ax], 4), round(bb[4 - ax], 4), round(bb[2], 4), round(bb[5], 4)), []).append((bb[ax], bb[ax + 3]))
        for (c0, c1, z0, z1), iv in sorted(rows.items(), key=lambda q: q[0][2]):
            for a, b in spans(iv):
                k += 1
                out.append(A(f"wall {key} {k}", *((a, b, c0, c1) if ax == 0 else (c0, c1, a, b)), z0, z1))
    return out + [world_box(p, b) for p in ps for b in mods[p.mod]["boxes"] if b.name != "floor" and not b.name.startswith("wall")]


def record_l(h, mods):
    doors = [(p, mods[p.mod]["openable"]) for p in h["placements"] if mods[p.mod]["openable"]]
    return dict(w=h["w"], d=h["d"], boxes=merged_l(h, mods), doors=[(p, op, world_box(p, op["collider"])) for p, op in doors], leaves=[open_leaf(p, op) for p, op in doors],
                windows=[world_box(p, mods[p.mod]["window"]) for p in h["placements"] if mods[p.mod]["window"]], chest=h["chest"], placements=h["placements"], passage=h["passage"])


def check_l(h, mods, extra=()):
    ps, w, d, (xj, yj) = h["placements"], h["w"], h["d"], h["inner"]
    bad = [p for p in ps if p.yaw % 90 or p.mod not in mods]
    if bad:
        return [f"{p}: yaw is not a multiple of 90 or the module is unknown" for p in bad]
    errs = []

    def key(p, x, y, yaw=None):
        a, b = rot(x, y, p.yaw)
        q = (round(p.x + a, 3) + 0.0, round(p.y + b, 3) + 0.0)
        return q if yaw is None else (*q, (p.yaw + yaw) % 360)

    def same(what, got, want):
        if sorted(got) != sorted(want):
            errs.append(f"{what}: placements do not match the L-shaped grid (missing {sorted(set(want) - set(got))[:2]}, extra or twice {[g_ for g_ in sorted(set(got)) if got.count(g_) > want.count(g_)][:2]})")
    cells = [(-w / 2 + (i + 0.5) * SEG, d / 2 - (j + 0.5) * SEG) for j in range(2 + h["wing"]) for i in range(h["main"] if j < 2 else 2)]
    inside = set(cells)
    edges = [(x + dx * HALF, y + dy * HALF, yaw) for x, y in cells for dx, dy, yaw in ((0, -1, 0), (1, 0, 90), (0, 1, 180), (-1, 0, 270)) if (x + dx * SEG, y + dy * SEG) not in inside]
    same("floor", [key(p, 0, 0) for p in ps if p.mod == "floor"], cells)
    same("walls", [key(p, (i + 0.5 - SPAN[p.mod][0] / 2) * SEG, 0, 0) for p in ps if p.mod in WALLS for i in range(SPAN[p.mod][0])], edges)
    near4 = {(x + a, y + b) for x, y in cells for a in (-HALF, HALF) for b in (-HALF, HALF)}
    same("corner-post", [key(p, 0, 0) for p in ps if p.mod == "corner-post"],
         [v for v in near4 if sum((v[0] + a, v[1] + b) in inside for a in (-HALF, HALF) for b in (-HALF, HALF)) in (1, 3)])
    # roof: every cell under exactly one roof module, open profile ends meet each other or a gable
    under = {"roof-bay": [(0, -HALF), (0, HALF)], "roof-corner": [(a, b) for a in (-HALF, HALF) for b in (-HALF, HALF)] + [(12, -HALF), (12, HALF), (-HALF, -12), (HALF, -12)]}
    ends = {"roof-bay": [(HALF, 0, 90), (-HALF, 0, 270)], "roof-corner": [(DEPTH, 0, 90), (0, -DEPTH, 0)]}
    same("roof", [key(p, *c) for p in ps for c in under.get(p.mod, ())], cells)
    free = [key(p, *e) for p in ps for e in ends.get(p.mod, ())]
    same("gable-end", [key(p, 0, 0, 0) for p in ps if p.mod == "gable-end"], [e for e in free if (e[0], e[1], (e[2] + 180) % 360) not in free])
    errs += [f"{p}: wrong level" for p in ps if abs(p.z - (STOREY if p.mod in ROOFS else 0.0)) > TOL]
    bays = [(p.x, p.y, p.yaw % 180) for p in ps if p.mod == "roof-bay"]
    errs += [f"{p}: a dormer sits on a roof-bay with the same ridge" for p in ps if p.mod == "dormer" and (p.x, p.y, p.yaw % 180) not in bays]

    r = record_l(h, mods)
    boxes = r["boxes"] + list(extra)
    if sum(b.name == "floor" for b in boxes) != 1:
        errs.append("HouseLayout.room needs exactly ONE box named floor")
    base = -w / 2 + SEG, d / 2 - SEG
    errs += roof_errors("house", boxes, lambda x, y: corner_dist(x - base[0], y - base[1]), STOREY, (-w / 2 - VERGE, w / 2 + VERGE, -d / 2 - VERGE, d / 2 + VERGE),
                        lambda x, y: x <= xj + VERGE or y >= yj - VERGE)
    bx, by = w / 2 + VERGE, d / 2 + VERGE
    for b in boxes:
        bb = b.aabb()
        if b.name != "roof" and (bb[0] < -bx - TOL or bb[3] > bx + TOL or bb[1] < -by - TOL or bb[4] > by + TOL):
            errs.append(f"collider '{b.name}' leaves the bounds of the house")
    # the junction between the wings has no wall: it must be listed as a passage and stay free
    g_ = h["passage"]
    if g_ is None or abs(g_.c[1] - yj) > TOL or g_.aabb()[0] > -w / 2 + T2 + TOL or g_.aabb()[3] < xj - POST / 2 - TOL:
        errs.append("the open junction between the wings is not listed as a passage")
    else:
        q = g_.aabb()
        way = (q[0], q[1] - 3, FLOOR + 0.01, q[3], q[4] + 3, FLOOR + NEED_H)
        errs += [f"collider '{b.name}' stands in the passage" for b in boxes if hit(way, b.aabb())]
    if len(r["doors"]) != 1:
        return errs + [f"an L-house has exactly one openable door, got {len(r['doors'])}"]
    (p, _op, col), (cx, cy) = r["doors"][0], h["chest"]
    if [(s.x, s.y, s.yaw) for s in ps if s.mod == "podest"] != [(p.x, p.y, p.yaw)]:
        errs.append("exactly one podest, in front of the door")
    q = [world_point(p, (sx * (DOOR["w"] / 2 - 0.01), sy, 0)) for sx in (-1, 1) for sy in (-3.0, 3.0)]
    way = (min(v[0] for v in q), min(v[1] for v in q), FLOOR + 0.01, max(v[0] for v in q), max(v[1] for v in q), FLOOR + NEED_H - 0.01)
    errs += [f"collider '{b.name}' stands in the doorway" for b in boxes if hit(way, b.aabb())]
    if abs(cx) + CHEST_HX > w / 2 - T2 or cy + CHEST_HZ > d / 2 - T2 or cy - CHEST_HZ < yj + T2 + 4:
        errs.append("the chest does not stand in the main wing clear of the passage")
    out, step, shut = (p.x, -d / 2 - 5), 0.25, boxes + [col]
    leaks = [z for z in (0.9, 4.0, 8.0, 12.4, 13.0, 13.9) if (round(cx / step), round(cy / step)) in flood(flat(shut, z, z), w, out, step, 0.0, d)]
    if leaks:
        errs.append(f"not closed with the door shut (gap at height {leaks})")
    if (round(cx / 0.5), round((cy - CHEST_HZ - 1.5) / 0.5)) not in flood(flat(boxes, FLOOR + 0.6, FLOOR + 6), w, out, 0.5, 1.0, d):
        errs.append("the chest cannot be reached from outside with the door open")
    return errs


def check():
    mods = modules()
    errs = check_modules(mods)
    for name, spec in HOUSES.items():
        errs += [f"{name}: {e}" for e in check_house(spec["make"](), mods, spec["closed"])]
    for name, spec in L_HOUSES.items():
        errs += [f"{name}: {e}" for e in check_l(spec["make"](), mods)]
    for size in ((3, 1), (3, 2), (6, 3)):
        errs += [f"L {size[0]} x {size[1]}: {e}" for e in check_l(l_plain(*size), mods)]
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

    def ell(fn=None, extra=(), mfn=None):
        h, m = L_HOUSES["lhouse"]["make"](), modules()
        if fn:
            fn(h)
        if mfn:
            mfn(m)
        return check_l(h, m, extra)

    def put(mod, **kw):
        return lambda h: [p for p in h["placements"] if p.mod == mod][0].__dict__.update(kw)

    def crossing(h):
        drop("roof-corner")(h)
        h["placements"] += [P("roof-bay", x, 4.0, STOREY) for x in (-12.0, -4.0, 4.0)] + [P("roof-bay", -8.0, -8.0, STOREY, 90)]

    def second_door(h):
        drop("wall-window")(h)
        drop("wall-timber-brace")(h)
        h["placements"].append(P("wall-door", 8.0, -4.0, 0.0, 0, "front inner"))

    def step(**kw):
        def fn(m):
            q = dict(PODEST, **kw)
            m["podest"]["boxes"] = [A(q.get("name", "entry step"), -q["w"] / 2, q["w"] / 2, q["y0"], q["y1"], 0.0, q["top"])]
        return fn

    def corner(fn):
        return lambda m: fn(m["roof-corner"]["boxes"])
    high = A("roof", -9.6, -7.2, 7.2, 9.6, 2.0, 2.5)
    l_cases = [("L: wall missing", ell(drop("wall-timber"))), ("L: wall across the junction", ell(lambda h: h["placements"].append(P("wall-plaster", -4.0, -4.0, 0.0, 0, "front inner")))),
               ("L: inner corner post missing", ell(drop("corner-post", 2))), ("L: floor segment missing", ell(drop("floor", 9))), ("L: roof corner missing", ell(drop("roof-corner"))),
               ("L: roof corner turned", ell(put("roof-corner", yaw=90))), ("L: plain bays cross in the corner", ell(crossing)), ("L: gable missing", ell(drop("gable-end", 1))),
               ("L: roof bay missing", ell(drop("roof-bay"))), ("L: roof slab above the roof", mod_case(corner(lambda b: b.append(high)))), ("L: hole in the roof slabs", mod_case(corner(lambda b: b.pop(4)))),
               ("L: two boxes named floor", ell(extra=[A("floor", -16, 0, -12, -4, 0, FLOOR)])), ("L: passage not listed", ell(lambda h: h.update(passage=None))),
               ("L: crate in the passage", ell(extra=[A("crate", -8, -5, -5, -2, FLOOR, 4)])), ("L: two openable doors", ell(second_door)), ("L: no door", ell(drop("wall-door"))),
               ("L: podest away from the door", ell(put("podest", x=-4.0))), ("L: podest beyond the roof edge", ell(mfn=step(y0=-3.0))), ("podest too high", mod_case(step(top=0.8))),
               ("podest too narrow", mod_case(step(w=8.0))), ("podest named floor", mod_case(step(name="floor step"))), ("dormer with a collider", mod_case(lambda m: m["dormer"].update(boxes=[A("box", -1, 1, -5, -3, 3, 5)]))),
               ("L: dormer off the roof bay", ell(put("dormer", x=4.0))), ("L: chest in the front wing", ell(chest((-8.0, -9.0)))), ("L: wall with a gap", ell(mfn=lambda m: m["wall-timber"].update(
                   boxes=[A("wall body", -HALF, HALF - 1.5, -T2, T2, 0, STOREY)])))]
    solid = [A("crate", 4.0, 8.0, -7.5, 7.5, 0.6, 8.0)]
    return [("door too low", mod_case(door(h=11.0))), ("door too narrow", mod_case(door(w=8.0))), ("two openable records", mod_case(two)),
            ("leaf too short", mod_case(leaf(len=6.0))), ("leaf opens inwards", mod_case(leaf(sign=1))), ("closed leaf leaves a gap", mod_case(short_leaf_box)),
            ("wall too low", mod_case(lambda m: m["wall-stone"].update(boxes=[A("wall body", -HALF, HALF, -T2, T2, 0, 12)]))),
            ("collider leaves its segment", mod_case(lambda m: m["wall-stone"].update(boxes=[A("wall body", -HALF - 1, HALF, -T2, T2, 0, STOREY)]))),
            ("open bay beam named wall", mod_case(lambda m: setattr(m["wall-open"]["boxes"][2], "name", "wall beam"))),
            ("window in one tone", mod_case(lambda m: m["wall-window"].update(tones=("glass light",)))),
            ("yaw 45", comp("hut", yaw45)), ("wall segment missing", comp("hut", drop("wall-plaster"))), ("wall segment twice", comp("barn", twice)),
            ("corner post missing", comp("hut", drop("corner-post"))), ("roof bay missing", comp("barn", drop("roof-bay", 1))), ("gable missing", comp("hut", drop("gable-end"))),
            ("floor segment missing", comp("barn", drop("floor", 2))), ("gap in a wall", comp("hut", mfn=thin)), ("roof without overhang", comp("hut", mfn=small_roof)),
            ("no door", comp("hut", drop("wall-door"))), ("collider in the doorway", comp("hut", extra=[A("post", -1, 1, -9, -7, 0, 14)])),
            ("chest in the doorway", comp("hut", chest((0.0, -5.6)))), ("chest in the wall", comp("hut", chest((-7.0, 5.2)))),
            ("chest walled in", comp("barn", extra=[A("shelf", -15.5, 15.5, 0.0, 1.0, 0, 8)])),
            ("smithy taken as closed", comp("smithy", closed=True)), ("open bay blocked", comp("smithy", extra=[b for b in solid]))] + l_cases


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


def l_rows(name, label, r):
    (p, op, col), (cx, cy), (w, d) = r["doors"][0], r["chest"], (r["w"], r["d"])
    front = world_point(p, (0.0, -3.5, 0.0))
    yj = d / 2 - DEPTH
    o = [f"\t\t{name} = {{", f"\t\t\tlabel = {lua(label)}, kind = \"house\", closed = true, shape = \"L\",",
         f"\t\t\toutline = {{ {lua((-w / 2, -d / 2, w / 2, -yj))}, {lua((-w / 2, -yj, -w / 2 + DEPTH, d / 2))} }},",
         f"\t\t\tfootprint = {lua((w + POST, d + POST))}, bounds = {lua((w + 2 * VERGE, d + 2 * VERGE))}, height = {lua(STOREY + RIDGE_TOP)},",
         f"\t\t\tdoorPoint = {lua(g(front))},", f"\t\t\tchestSpot = {lua(g((cx, cy, FLOOR)))},",
         f"\t\t\treserved = {{ {lua(dict(x=cx, z=-cy, hx=CHEST_HX, hz=CHEST_HZ, turn=0))} }},",
         f"\t\t\tdoors = {lua([plain(col), dict(plain(r['passage']), passage=True)])},", f"\t\t\twindows = {lua([plain(b) for b in r['windows']])},",
         f"\t\t\tleaves = {lua([plain(b) for b in r['leaves']])},"]
    o += openable_rows(op, p, "\t\t\t")
    o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in r["boxes"]] + ["\t\t\t},", "\t\t\tplacements = {"]
    return o + ["\t\t\t\t" + lua(dict(module=q.mod, position=g((q.x, q.y, q.z)), yaw=q.yaw)) + "," for q in r["placements"]] + ["\t\t\t},", "\t\t},"]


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
         "-- doors may also hold a passage (passage = true): the open, unwalled junction between the two wings of an L-house, listed so that HouseLayout keeps it free. It has no",
         "-- leaf and no openables record: only openables say what can be opened. L-houses (shape = \"L\"): footprint and bounds are those of the bounding box, outline the two",
         "-- rectangles of the plan on the grid lines (x0, z0, x1, z1); the box named floor is the main wing (the room), boards wing the floor of the other one; roof slabs as placed.",
         "-- roof-corner: one piece for the 16 x 16 corner and the first bay of each wing (to +X and +Z), at y = storey. dormer: visual only, placed like the roof-bay below it.",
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
    for name, spec in L_HOUSES.items():
        o += l_rows(name, spec["label"], record_l(spec["make"](), mods))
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
        for name, spec in L_HOUSES.items():
            h = spec["make"]()
            print(f"{name}: {h['w']:g} x {h['d']:g}, {len(h['placements'])} modules, {len(record_l(h, modules())['boxes'])} colliders, closed, L-shaped")
        print("crown house plan OK: modules, hut, smithy, small barn, barn and L-house")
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
