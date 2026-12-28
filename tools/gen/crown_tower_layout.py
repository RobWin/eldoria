"""Plan constants, collision data and clearance checks of the Crown watchtower (env-crown-watchtower-*). Pure Python, no bpy.

  py -I tools/gen/crown_tower_layout.py --check        climb column, hatch, door swing, doorway, room, naming rules, dimensions (exit 1 on error)
  py -I tools/gen/crown_tower_layout.py --selftest     the same check with broken variants (rock in the door swing, closed hatch, inward leaf,
                                                       a lintel named "wall ...", a truss reaching the railing) must FAIL (exit 1 if one passes)
  py -I tools/gen/crown_tower_layout.py --write        write tools/studio/crown_tower_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_tower_layout.py --check-data   exit 1 when that file is stale (tests/crown-tower.test.mjs)

Units: studs; Blender frame: x east, y north, z up, origin = middle of the tower footprint at ground z = 0, the door faces -Y (yaw 0 looks south).
The Roblox data file is the same plan turned into the house frame of vr_woodhouse_data.luau (x right, y up, front = +Z): (x, y, z) -> (x, z, -y).
The generator (crown_tower.py) imports these numbers, so the plan in docs/CROWN-KIT.md, the meshes, the collision data and this check cannot
drift apart. Only crown_kit_layout.py (bpy-free) is imported from the sibling kit.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import crown_kit_layout as KL  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "tools/studio/crown_tower_data.luau"
PREFIX = "env-crown-watchtower-"

# ------------------------------------------------------------------ stone tower
HALF, IN, TW = 9.0, 7.0, 2.0            # outer 18 x 18 at the base (collider), interior 14 x 14, walls 2
TOP_HALF = 7.7                           # visible outer half at the stone top (slight taper); the collider stays straight at 9
TAPER_Z0 = 4.0
CORE_HALF = 7.2                          # plane of the plain wall body behind the facing stones
FLOOR = 0.6                              # walking surface: a 0.6 step, no ramp needed (R15 steps up 1.5)
TOP = 34.0                               # stone top
FOOT = dict(half=10.0, z1=4.0)           # rocky footing ring under the facing stones
DOOR = dict(x=0.0, w=9.0, side=11.2, rise=1.6, leaf_len=8.42, leaf_back=0.4, leaf_t=0.9, hinge_x=-3.95, mount_y=-7.5, sign=-1, angle=90)
DOOR_ZTOP = DOOR["side"] + DOOR["rise"]  # 12.8: arch top
WINDOW = dict(h=1.4, z0=21.2, z1=23.4)     # lit window in the +X face, centred on y = 0
SLIT = dict(x=-4.6, w=0.9, z0=21.0, z1=25.5)             # arrow slit in the front face (visual only)
BANNER = dict(x=4.2, w=7.0, h=14.0, top=27.9, point=3.2)

# ------------------------------------------------------------------ lookout platform
DECK = dict(half=11.0, z0=34.0, t=1.0)   # 22 x 22, slab 34..35
DECK_TOP = DECK["z0"] + DECK["t"]
HATCH = dict(x0=-3.0, x1=3.0, y0=2.0, y1=7.0)           # 6 wide x 5 deep, ends at the back wall inner face
TRUSS = dict(x=0.0, y=IN, size=2.0, z0=FLOOR, z1=DECK_TOP + 0.5)   # 2 x 2, half sunk into the back wall; the climb volume ends 0.5 above the deck (a taller one lets a player climb over the railing)
LADDER_TOP = DECK_TOP + 3.5               # top of the visual ladder and of the keep-out columns (railing height); not the climb volume
RAIL = dict(h=3.5, t=0.6, off=10.7)      # railing boxes 3.5 high, centre line at |x|,|y| = 10.7
POST = 10.2                              # corner / mid posts (visual)
EAVE_Z, EAVE_HALF, PEAK_Z = 45.6, 12.6, 55.2
KNEE_HALF, KNEE_RISE, FINIAL_H = 10.9, 0.9, 4.25      # gentle flare: the skirt from the eave to the knee is flatter than the main slope
KNEE_Z = EAVE_Z + KNEE_RISE
CAP_Z = KNEE_Z + (PEAK_Z - KNEE_Z) * (KNEE_HALF - 1.0) / KNEE_HALF      # top of the truncated pyramid (half width 1)
FINIAL_TOP = CAP_Z + 0.05 + FINIAL_H
SLAB_T = 0.6
CLIMB = dict(x=1.5, y0=3.0, y1=6.0)      # where the climber stands: x +-1.5, 3 studs in front of the truss
LADDER_VIS = dict(x=1.4, y0=6.05, y1=6.9)               # visual ladder, behind the climb column

# ------------------------------------------------------------------ yard (all dressing except the palisade boxes)
PAL = dict(x=15.0, y0=-12.5, y1=15.0, t=1.6, h=9.0, top=12.0, fx0=6.5, fx1=20.0)   # palisade on both sides and the back plus front wings (|x| 6.5..20); the path to the door is 13 wide
_ROCKS = [(-7.8, -9.8, 2.3, 1.9, 1.7), (7.6, -9.8, 2.4, 1.9, 1.6), (10.9, -9.0, 2.0, 2.2, 2.2),
         (-11.3, -3.2, 1.9, 2.6, 2.5), (-11.6, 3.0, 2.1, 2.4, 3.0), (-10.6, 8.6, 2.5, 2.1, 2.2),
         (11.2, -2.6, 2.0, 2.7, 2.3), (11.6, 3.8, 2.1, 2.3, 2.9), (10.4, 9.2, 2.4, 2.2, 2.1),
         (-4.6, 11.0, 2.6, 1.9, 2.0), (3.9, 11.4, 2.4, 2.0, 2.4),
         (-13.0, 6.0, 1.2, 1.2, 1.0), (12.8, -5.8, 1.3, 1.1, 1.0), (-6.5, -15.5, 1.4, 1.2, 1.1), (6.8, -16.0, 1.5, 1.3, 1.2)]   # (x, y, rx, ry, rz) x 1.2
ROCKS = [(x, y, round(a * 1.2, 2), round(b * 1.2, 2), round(c * 1.2, 2)) for x, y, a, b, c in _ROCKS]
ROCKS.append((-12.5, -15.8, 3.9, 3.4, 3.7))              # the large boulder at the front left corner
TUFTS = [(-5.9, -10.6), (5.9, -10.8), (7.5, -8.2), (-12.6, -4.8), (12.8, -4.0), (-5.7, -14.6), (6.0, -14.4), (-16.5, -14.6), (17.0, -14.2)]
TORCHES = [(-10.0, -14.0, 1.3), (10.0, -14.0, 1.0)]      # (x, y, scale): the left one is the prominent torch of the sheet
TORCH_H = 8.0

MAIN_ITEMS = []       # no furniture: HouseContainers places containers; the chest spot is reserved
CHEST_SPOT = (-4.4, 3.8)


def outer_half(z):
    """Visible outer half width at height z (taper from 9 at z 2 to 8.45 at the stone top)."""
    t = max(0.0, min(z - TAPER_Z0, TOP - TAPER_Z0)) / (TOP - TAPER_Z0)
    return HALF - (HALF - TOP_HALF) * t


# ------------------------------------------------------------------ oriented boxes
class Box:
    """name, module, centre, size (sx, sy, sz) in the box axes, ex (box x) and ez (box z) as Blender vectors; flags for the data file."""

    def __init__(self, name, module, centre, size, ex=(1, 0, 0), ez=(0, 0, 1), collide=True, query=True):
        self.name, self.module, self.c, self.size, self.ex, self.ez, self.collide, self.query = name, module, centre, size, ex, ez, collide, query

    @property
    def ey(self):
        e, z = self.ex, self.ez
        return (z[1] * e[2] - z[2] * e[1], z[2] * e[0] - z[0] * e[2], z[0] * e[1] - z[1] * e[0])   # z x x

    @property
    def tilted(self):
        return self.ex != (1, 0, 0) or self.ez != (0, 0, 1)

    def corners(self):
        out = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    out.append(tuple(self.c[i] + self.ex[i] * sx * self.size[0] / 2 + self.ey[i] * sy * self.size[1] / 2 + self.ez[i] * sz * self.size[2] / 2 for i in range(3)))
        return out

    def aabb(self):
        pts = self.corners()
        return tuple(min(p[i] for p in pts) for i in range(3)) + tuple(max(p[i] for p in pts) for i in range(3))


def aabb_box(name, module, x0, x1, y0, y1, z0, z1, **kw):
    return Box(name, module, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), **kw)


def roof_slabs():
    """Three stacked tilted slabs per roof face (each rectangle lies inside the face triangle); lowest corner at the eave."""
    out = []
    ln = math.hypot(EAVE_HALF, PEAK_Z - EAVE_Z)
    sl, nz = (PEAK_Z - EAVE_Z) / ln, EAVE_HALF / ln          # slope vector s = (-d * E, dz) / ln, outward normal n = (d * dz, E) / ln
    for fname, d in (("front", (0, -1)), ("back", (0, 1)), ("left", (-1, 0)), ("right", (1, 0))):
        s = (-d[0] * EAVE_HALF / ln, -d[1] * EAVE_HALF / ln, sl)
        n = (d[0] * sl, d[1] * sl, nz)
        along = (abs(d[1]), abs(d[0]), 0.0)                                                       # horizontal axis along the eave
        for k in range(3):
            u0, u1 = k * ln / 3, (k + 1) * ln / 3 if k < 2 else 0.9 * ln
            w = 2 * EAVE_HALF * (1 - u1 / ln)
            um = (u0 + u1) / 2
            mid = (d[0] * EAVE_HALF + s[0] * um - n[0] * SLAB_T / 2, d[1] * EAVE_HALF + s[1] * um - n[1] * SLAB_T / 2, EAVE_Z + s[2] * um - n[2] * SLAB_T / 2)
            out.append(Box(f"roof {fname} {k + 1}", "top", mid, (w, u1 - u0, SLAB_T), ex=along, ez=n))
    return out


def boxes(variant=None):
    """All collision boxes (single source of the generator's collision proxies and of the data file), Blender frame."""
    v = variant or {}
    b = []
    add = b.append
    add(aabb_box("floor", "shell", -HALF, HALF, -HALF, HALF, 0.0, FLOOR))
    add(aabb_box("wall back", "shell", -HALF, HALF, IN, HALF, 0.0, TOP))
    add(aabb_box("wall left", "shell", -HALF, -IN, -IN, IN, 0.0, TOP))
    add(aabb_box("wall right", "shell", IN, HALF, -IN, IN, 0.0, TOP))
    dw = DOOR["w"] / 2
    add(aabb_box("wall front left", "shell", -HALF, -dw, -HALF, -IN, 0.0, TOP))
    add(aabb_box("wall front right", "shell", dw, HALF, -HALF, -IN, 0.0, TOP))
    add(aabb_box(v.get("lintel", "lintel front"), "shell", -dw, dw, -HALF, -IN, DOOR_ZTOP, TOP))
    add(aabb_box("nocontainer_ladder", "shell", -2.0, 2.0, 2.4, IN, FLOOR, FLOOR + 6.0, collide=False, query=False))
    # deck: 22 x 22, hatch 6 x 5 at the back, the 2 x 1 notch of the truss over the wall, solid on both sides of the hatch
    h, z0, z1 = DECK["half"], DECK["z0"], DECK_TOP
    hx0, hx1, hy0, hy1 = HATCH["x0"], HATCH["x1"], HATCH["y0"], HATCH["y1"]
    add(aabb_box("deck front", "top", -h, h, -h, hy0, z0, z1))
    add(aabb_box("deck back left", "top", -h, hx0, hy0, h, z0, z1))
    add(aabb_box("deck back right", "top", hx1, h, hy0, h, z0, z1))
    add(aabb_box("deck strip left", "top", hx0, -TRUSS["size"] / 2, hy1, h, z0, z1))
    add(aabb_box("deck strip right", "top", TRUSS["size"] / 2, hx1, hy1, h, z0, z1))
    add(aabb_box("deck strip mid", "top", -TRUSS["size"] / 2, TRUSS["size"] / 2, hy1 + 1.0, h, z0, z1))
    if v.get("close_hatch"):
        add(aabb_box("deck cover", "top", hx0, hx1, hy0, hy1, z0, z1))
    o, t, rz1 = RAIL["off"], RAIL["t"], DECK_TOP + RAIL["h"]
    add(aabb_box("railing front", "top", -o - t / 2, o + t / 2, -o - t / 2, -o + t / 2, DECK_TOP, rz1))
    add(aabb_box("railing back", "top", -o - t / 2, o + t / 2, o - t / 2, o + t / 2, DECK_TOP, rz1))
    add(aabb_box("railing left", "top", -o - t / 2, -o + t / 2, -o + t / 2, o - t / 2, DECK_TOP, rz1))
    add(aabb_box("railing right", "top", o - t / 2, o + t / 2, -o + t / 2, o - t / 2, DECK_TOP, rz1))
    b += roof_slabs()
    p = PAL
    add(aabb_box("palisade left", "yard", -p["x"] - p["t"] / 2, -p["x"] + p["t"] / 2, p["y0"], p["y1"] + p["t"] / 2, 0.0, p["h"]))
    add(aabb_box("palisade right", "yard", p["x"] - p["t"] / 2, p["x"] + p["t"] / 2, p["y0"], p["y1"] + p["t"] / 2, 0.0, p["h"]))
    for nm, sg in (("palisade front left", -1), ("palisade front right", 1)):
        xa, xb = sorted((sg * (p["fx0"] - 0.8), sg * (p["fx1"] + 0.8)))
        add(aabb_box(nm, "yard", xa, xb, p["y0"] - p["t"] / 2, p["y0"] + p["t"] / 2, 0.0, p["h"]))
    add(aabb_box("palisade back", "yard", -p["x"] + p["t"] / 2, p["x"] - p["t"] / 2, p["y1"] - p["t"] / 2, p["y1"] + p["t"] / 2, 0.0, p["h"]))
    for extra in v.get("extra_boxes", ()):
        add(extra)
    return b


def truss_boxes():
    """The climbable TrussPart (not a collision box): x, y, z0, z1 of the volume."""
    t = TRUSS
    return dict(position=(t["x"], t["y"], (t["z0"] + t["z1"]) / 2), size=(t["size"], t["size"], t["z1"] - t["z0"]))


# ------------------------------------------------------------------ dressing (visible volumes that are not colliders), AABB (x0, y0, z0, x1, y1, z1)
def dressing(variant=None):
    v = variant or {}
    d = []
    f, e = FOOT["half"], HALF - 0.6
    dx = 5.7
    d.append(("footing front left", (-f, -f, 0.0, -dx, -e, FOOT["z1"])))
    d.append(("footing front right", (dx, -f, 0.0, f, -e, FOOT["z1"])))
    d.append(("footing back", (-f, e, 0.0, f, f, FOOT["z1"])))
    d.append(("footing left", (-f, -e, 0.0, -e, e, FOOT["z1"])))
    d.append(("footing right", (e, -e, 0.0, f, e, FOOT["z1"])))
    d.append(("doorstep", (-5.6, -13.6, 0.0, 5.6, -HALF + 0.1, FLOOR)))
    for i, (x, y, rx, ry, rz) in enumerate(ROCKS):
        d.append((f"rock {i + 1}", (x - rx, y - ry, -0.4, x + rx, y + ry, -0.4 + 2 * rz)))
    for i, (x, y, k) in enumerate(TORCHES):
        d.append((f"torch {i + 1}", (x - 1.5 * k, y - 1.5 * k, 0.0, x + 1.5 * k, y + 1.5 * k, (TORCH_H + 2.3) * k)))
    for i, (x, y) in enumerate(TUFTS):
        d.append((f"tuft {i + 1}", (x - 1.0, y - 1.0, 0.0, x + 1.0, y + 1.0, 1.8)))
    bh = BANNER["h"]
    d.append(("banner", (BANNER["x"] - BANNER["w"] / 2 - 0.95, -outer_half(BANNER["top"] - bh / 2) - 1.2, BANNER["top"] - bh,
                         BANNER["x"] + BANNER["w"] / 2 + 0.95, -outer_half(BANNER["top"] - bh / 2) + 0.4, BANNER["top"] + 0.6)))
    d.append(("window frame (+X face)", (IN + 0.02, -WINDOW["h"] - 1.0, WINDOW["z0"] - 1.0, outer_half(22.0) + 0.1, WINDOW["h"] + 1.0, WINDOW["z1"] + 1.0)))
    for k, x in enumerate((-8.2, 0.0, 8.2)):                      # knee braces under the front overhang (the other sides are alike)
        d.append((f"brace front {k + 1}", (x - 0.6, -DECK["half"], 28.4, x + 0.6, -HALF + 0.2, 34.0)))
        d.append((f"brace back {k + 1}", (x - 0.6, HALF - 0.2, 28.4, x + 0.6, DECK["half"], 34.0)))
        d.append((f"brace left {k + 1}", (-DECK["half"], x - 0.6, 28.4, -HALF + 0.2, x + 0.6, 34.0)))
        d.append((f"brace right {k + 1}", (HALF - 0.2, x - 0.6, 28.4, DECK["half"], x + 0.6, 34.0)))
    d.append(("ladder (visual)", (-LADDER_VIS["x"], LADDER_VIS["y0"], FLOOR, LADDER_VIS["x"], LADDER_VIS["y1"], LADDER_TOP + 0.4)))
    for k, x in enumerate((-9.8, -7.6, -5.4, -3.7, 3.7, 5.4, 7.6, 9.8)):
        d.append((f"joist {k + 1}", (x - 0.5, -10.4, 32.7, x + 0.5, 10.4, 34.0)))
    for x in (-1.5, 1.5):
        d.append((f"joist front {x}", (x - 0.5, -10.4, 32.7, x + 0.5, HATCH["y0"] - 0.2, 34.0)))
    pp = POST
    for x, y in ((-pp, -pp), (pp, -pp), (-pp, pp), (pp, pp), (0.0, -pp), (0.0, pp), (-pp, 0.0), (pp, 0.0)):
        d.append((f"post {x:g} {y:g}", (x - 1.1, y - 1.1, DECK_TOP, x + 1.1, y + 1.1, EAVE_Z)))
    d.append(("roof", (-EAVE_HALF - 0.4, -EAVE_HALF - 0.4, EAVE_Z - 0.6, EAVE_HALF + 0.4, EAVE_HALF + 0.4, FINIAL_TOP)))
    p = PAL
    for nm, x0, x1 in (("palisade left", -p["x"] - 0.9, -p["x"] + 1.5), ("palisade right", p["x"] - 1.5, p["x"] + 0.9)):
        d.append((nm, (x0, p["y0"] - 1.6, 0.0, x1, p["y1"] + 0.9, p["top"] + 0.6)))
    for nm, sg in (("palisade front left", -1), ("palisade front right", 1)):
        xa, xb = sorted((sg * (p["fx0"] - 1.1), sg * (p["fx1"] + 1.1)))
        d.append((nm, (xa, p["y0"] - 1.9, 0.0, xb, p["y0"] + 1.2, p["top"] + 0.6)))
    d.append(("palisade back", (-p["x"] - 0.9, p["y1"] - 1.5, 0.0, p["x"] + 0.9, p["y1"] + 0.9, p["top"] + 0.6)))
    for extra in v.get("extra_dressing", ()):
        d.append(extra)
    return d


def aabb_overlap(a, b, eps=1e-6):
    return all(a[i] < b[i + 3] - eps and b[i] < a[i + 3] - eps for i in range(3))


# ------------------------------------------------------------------ door
def leaf_open_rect(door=None):
    """AABB (x0, y0, x1, y1) of the leaf opened by `angle` degrees about the hinge (Blender frame). The leaf extends from -back to +len along
    local x; sign +1 turns it inward (+Y), sign -1 outward (-Y)."""
    d = door or DOOR
    th = math.radians(d["angle"] * d["sign"])
    pts = []
    for u in (-d["leaf_back"], d["leaf_len"]):
        for v in (-d["leaf_t"] / 2, d["leaf_t"] / 2):
            pts.append((d["hinge_x"] + u * math.cos(th) - v * math.sin(th), d["mount_y"] + u * math.sin(th) + v * math.cos(th)))
    xs, ys = zip(*pts)
    return (min(xs), min(ys), max(xs), max(ys))


def swing_zone(door=None):
    """Swept volume of the leaf, conservative: from the closed leaf to the open one, from the floor to the arch top."""
    d = door or DOOR
    r = leaf_open_rect(d)
    x0 = min(r[0], d["hinge_x"] - d["leaf_t"] / 2)
    x1 = d["hinge_x"] + d["leaf_len"]
    y0, y1 = (d["mount_y"] - d["leaf_len"], d["mount_y"] + d["leaf_back"]) if d["sign"] < 0 else (d["mount_y"] - d["leaf_back"], d["mount_y"] + d["leaf_len"])
    return (x0, y0, FLOOR + 0.05, x1, y1, DOOR_ZTOP)


def free_volumes(door=None):
    """(name, AABB, applies to) : 'both' = no collider and no dressing, 'solid' = no collider (dressing allowed)."""
    dw = DOOR["w"] / 2
    return [("climb column", (-CLIMB["x"], CLIMB["y0"], FLOOR, CLIMB["x"], CLIMB["y1"], LADDER_TOP), "both"),
            ("hatch (up to the ladder rails)", (HATCH["x0"], HATCH["y0"], FLOOR, HATCH["x1"], LADDER_VIS["y0"], LADDER_TOP), "both"),
            ("doorway", (-dw, -HALF, FLOOR, dw, -IN, DOOR_ZTOP), "both"),
            ("door apron inside", (-dw, -IN, FLOOR, dw, -IN + 4.0, DOOR_ZTOP), "both"),
            ("door swing", swing_zone(door), "both"),
            ("room", (-IN, -IN, FLOOR, IN, IN, TOP - 0.01), "solid")]


# ------------------------------------------------------------------ check
def check(variant=None):
    """Plan check. variant (used by --selftest and tests): close_hatch, extra_dressing, extra_boxes, lintel (name), door (dict) override the real plan."""
    v = variant or {}
    door = v.get("door", DOOR)
    errs = []
    bx = boxes(v)
    solid = [b for b in bx if b.collide]
    # --- naming rules
    floors = [b for b in bx if b.name == "floor"]
    if len(floors) != 1:
        errs.append(f"{len(floors)} boxes named floor (exactly one)")
    walls = [b for b in bx if b.name.startswith("wall")]
    if sorted(b.name for b in walls) != ["wall back", "wall front left", "wall front right", "wall left", "wall right"]:
        errs.append("boxes starting with 'wall' must be exactly the four sides (front is two pieces): " + ", ".join(b.name for b in walls))
    marker = [b for b in bx if b.name == "nocontainer_ladder"]
    if len(marker) != 1 or marker[0].collide or marker[0].query:
        errs.append("nocontainer_ladder missing or collidable (CanCollide and CanQuery must be false)")
    if any(b.name.startswith("wall") and b.module != "shell" for b in bx):
        errs.append("a non-shell piece is named wall ...")
    # --- dimensions
    if 2 * IN != 14 or HALF - IN != TW or 2 * HALF != 18:
        errs.append("tower must be 18 outer, 14 inner, walls 2")
    if abs(TOP - 34.0) > 1e-9:
        errs.append("stone top must be 34")
    if abs(2 * DECK["half"] - 22) > 0.5:
        errs.append("platform must be about 22 x 22")
    if abs((HATCH["x1"] - HATCH["x0"]) - 6) > 1e-9 or abs((HATCH["y1"] - HATCH["y0"]) - 5) > 1e-9:
        errs.append("hatch must be 6 wide x 5 deep")
    if HATCH["y1"] > IN or abs(HATCH["x0"]) > IN or HATCH["x1"] > IN:
        errs.append("hatch leaves the interior")
    if abs(RAIL["h"] - 3.5) > 1e-9:
        errs.append("railing must be 3.5 high")
    if DOOR["w"] < 8.0 or KL.arch_half_width(11.0, DOOR) * 2 < 8.0:
        errs.append(f"door opening at z = 11 is {KL.arch_half_width(11.0, DOOR) * 2:.2f} wide (needs 8)")
    if DOOR_ZTOP - FLOOR < 11.0:
        errs.append(f"door clear height {DOOR_ZTOP - FLOOR:.2f} < 11")
    if door["hinge_x"] - door["leaf_back"] < -DOOR["w"] / 2 - 1e-6 or door["hinge_x"] + door["leaf_len"] > DOOR["w"] / 2 + 1e-6:
        errs.append("door leaf does not fit the opening")
    if FLOOR > 1.0:
        errs.append(f"walking surface {FLOOR} above ground needs a ramp or step collider")
    if abs(FINIAL_TOP - 58.0) > 1.0:
        errs.append(f"apex {FINIAL_TOP} not about 58")
    slabs = [b for b in bx if b.name.startswith("roof")]
    low = min(b.aabb()[2] for b in slabs)
    if low < 45.0:
        errs.append(f"roof collider underside {low:.2f} < 45")
    if EAVE_Z - DECK_TOP < 10.5:
        errs.append("clear height under the roof posts below 10.5")
    # --- truss: 2 x 2, half sunk into the back wall (centre on the inner face), floor to at most 0.6 above the deck (a taller volume lets a player climb over the railing)
    t = v.get("truss", TRUSS)
    if abs(t["size"] - 2.0) > 1e-9 or abs(t["y"] - IN) > 1e-9:
        errs.append("truss must be 2 x 2 with its centre on the back wall inner face")
    if not (0.0 < t["z1"] - DECK_TOP <= 0.6 + 1e-9) or t["z1"] >= DECK_TOP + RAIL["h"] - 1.0 or t["z0"] > FLOOR + 1e-9:
        errs.append("truss must run from the floor to at most 0.6 above the deck and clearly below the railing top")
    # --- deck coverage: solid on both sides of the hatch, only hatch and truss notch open
    deck = [b for b in solid if b.name.startswith("deck")]
    area = sum(b.size[0] * b.size[1] for b in deck)
    want = (2 * DECK["half"]) ** 2 - (HATCH["x1"] - HATCH["x0"]) * (HATCH["y1"] - HATCH["y0"]) - TRUSS["size"] * 1.0
    if v.get("close_hatch"):
        want += (HATCH["x1"] - HATCH["x0"]) * (HATCH["y1"] - HATCH["y0"])
    if abs(area - want) > 1e-6:
        errs.append(f"deck area {area:.2f} != {want:.2f}: hole or overlap")
    # --- free volumes
    dr = dressing(v)
    for fn, fv, kind in free_volumes(door):
        for b in solid:
            if aabb_overlap(fv, b.aabb()):
                errs.append(f"collider '{b.name}' {tuple(round(q, 2) for q in b.aabb())} intrudes into the {fn}")
        if kind == "both":
            for dn, dv in dr:
                if aabb_overlap(fv, dv):
                    errs.append(f"dressing '{dn}' {tuple(round(q, 2) for q in dv)} intrudes into the {fn}")
    # --- door leaf: opens outward, open leaf lies outside the room
    if door["sign"] > 0:
        errs.append("door leaf must open OUTWARD (hingeSign -1 in the Roblox frame)")
    r = leaf_open_rect(door)
    if r[3] > -IN + 1e-6:
        errs.append(f"open door leaf reaches y = {r[3]:.2f} inside the room (inner face y = {-IN})")
    # --- chest spot inside the room, clear of the ladder marker
    cx, cy = CHEST_SPOT
    if not (-IN + 2.35 <= cx <= IN - 2.35 and -IN + 1.6 <= cy <= IN - 1.6):
        errs.append("chest spot leaves the room")
    if aabb_overlap((cx - 2.35, cy - 1.6, FLOOR, cx + 2.35, cy + 1.6, FLOOR + 1.0), marker[0].aabb() if marker else (0,) * 6):
        errs.append("chest spot overlaps the ladder foot marker")
    # --- streaming: every module below 64 studs
    for name, ext in (("shell", 2 * 10.0), ("top", 2 * EAVE_HALF + 1.5), ("yard", 2 * (PAL["fx1"] + 1.0))):
        if ext >= 64:
            errs.append(f"module {name} extent {ext} >= 64")
    return errs


def bad_door():
    return dict(DOOR, sign=1)


def selftest_cases():
    return [("rock in the door swing", dict(extra_dressing=[("rock (test)", (-1.0, -13.0, 0.0, 1.5, -11.0, 2.0))])),
            ("deck cover closes the hatch", dict(close_hatch=True)),
            ("door leaf opens inward", dict(door=bad_door())),
            ("lintel named wall", dict(lintel="wall front top")),
            ("collider in the climb column", dict(extra_boxes=[aabb_box("crate (test)", "shell", -1.0, 1.0, 3.5, 5.0, FLOOR, FLOOR + 3.0)])),
            ("truss reaches the railing", dict(truss=dict(TRUSS, z1=DECK_TOP + RAIL["h"])))]


# ------------------------------------------------------------------ Roblox data
def g(p):
    return (p[0], p[2], -p[1])


def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, (int, float)):
        return f"{round(float(v), 3) + 0.0:g}"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua(x)}" for k, x in v.items() if x is not None) + " }"
    return "{ " + ", ".join(lua(x) for x in v) + " }"


def box_row(b):
    row = dict(name=b.name, position=g(b.c))
    if b.tilted:
        row["size"] = (b.size[0], b.size[2], b.size[1])
        row["xAxis"], row["yAxis"] = g(b.ex), g(b.ez)
    else:
        row["size"] = (b.size[0], b.size[2], b.size[1])
    if not b.collide:
        row["canCollide"] = False
    if not b.query:
        row["canQuery"] = False
    return row


def data_text():
    d = DOOR
    mount = d["mount_y"]
    allb = boxes()
    ext = max(max(abs(p[0]) for b in allb for p in b.corners()), max(abs(p[1]) for b in allb for p in b.corners()))
    foot = 2 * max(ext, max(abs(a) for _n, dv in dressing() for a in (dv[0], dv[1], dv[3], dv[4])))
    o = ["-- Generated by tools/gen/crown_tower_layout.py. Do not edit by hand.",
         "-- Same format and frame as vr_orchouse_data.luau (x right, y up, front = +Z, studs, ground y = 0, pivot = middle of the tower footprint).",
         "-- boxes: collision parts (visual meshes never collide); without xAxis/yAxis axis-aligned, else CFrame.fromMatrix(position, xAxis, yAxis);",
         "-- canCollide = false / canQuery = false: marker only (nocontainer_ladder keeps containers away from the ladder foot).",
         "-- ladders = climbable TrussPart volumes (climbed from the +Z side). The door leaf opens OUTWARD (hingeSign -1): leafLength / leafBack /",
         "-- leafThickness describe the leaf from the hinge (it extends leafLength along +hingeX and leafBack behind the hinge axis).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tdoorway = {{ width = {lua(d['w'])}, height = {lua(DOOR_ZTOP - FLOOR)} }},", "\thouses = {",
         '\t\t["watchtower"] = {',
         "\t\t\t" + f"asset = {lua(PREFIX + 'shell')},",
         "\t\t\t" + f"assets = {lua(dict(shell=PREFIX + 'shell', top=PREFIX + 'top', yard=PREFIX + 'yard', door=PREFIX + 'door'))},",
         '\t\t\tlabel = "Crownguard watchtower",', '\t\t\tkind = "tower",',
         f"\t\t\tplot = {lua((foot, foot))},", f"\t\t\tfootprint = {lua((foot, foot))},", f"\t\t\theight = {lua(FINIAL_TOP)},",
         f"\t\t\tdoorPoint = {lua(g((0.0, -HALF - 3.5, 0.0)))},", f"\t\t\tchestSpot = {lua(g((CHEST_SPOT[0], CHEST_SPOT[1], FLOOR)))},",
         "\t\t\tlootSpots = {},"]
    tr = truss_boxes()
    o.append("\t\t\tladders = { " + lua(dict(position=g(tr["position"]), size=(tr["size"][0], tr["size"][2], tr["size"][1]))) + " },")
    col = dict(position=g((d["x"], mount, FLOOR + 6.1)), size=(d["w"], 12.2, 0.8))
    leaf = dict(name="Leaf1", asset=PREFIX + "door", position=g((d["hinge_x"], mount, FLOOR)), yaw=0.0, hingeX=(1, 0, 0), hingeY=(0, 1, 0), hingeSign=d["sign"],
                leafLength=d["leaf_len"], leafBack=d["leaf_back"], leafThickness=d["leaf_t"])
    o += ["\t\t\topenables = {", "\t\t\t\t{", f"\t\t\t\t\tid = \"door-1\", label = \"Door\", openAngle = {lua(d['angle'])}, openSeconds = 0.6,",
          f"\t\t\t\t\tcollider = {lua(col)},", "\t\t\t\t\tleaves = {", "\t\t\t\t\t\t" + lua(leaf) + ",", "\t\t\t\t\t},", "\t\t\t\t},", "\t\t\t},", "\t\t\tboxes = {"]
    o += [f"\t\t\t\t{lua(box_row(b))}," for b in allb]
    o += ["\t\t\t},", "\t\t},", "\t},", "}", ""]
    return "\n".join(o)


def main(argv):
    if "--selftest" in argv:
        bad = 0
        ok = check()
        print(f"positive check: {len(ok)} errors")
        bad += 1 if ok else 0
        for label, var in selftest_cases():
            e = check(var)
            print(f"negative check ({label}): {len(e)} errors")
            for line in e[:2]:
                print("   ", line)
            bad += 0 if e else 1
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e = check()
        if e:
            print("\n".join(e))
            return 1
        r = leaf_open_rect()
        print(f"crown watchtower plan OK: door {DOOR['w']} x {DOOR_ZTOP - FLOOR:.1f} (opening {KL.arch_half_width(11.0, DOOR) * 2:.2f} wide at z 11), "
              f"leaf opens outward to y {r[1]:.2f}..{r[3]:.2f}, {len([b for b in boxes() if b.collide])} colliders and {len(dressing())} dressing volumes "
              f"clear of climb column, hatch, doorway and door swing")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA)
        return 0
    if "--check-data" in argv:
        have = DATA.read_text(encoding="ascii") if DATA.exists() else ""
        if have != data_text():
            print(f"{DATA} is stale: run py -I tools/gen/crown_tower_layout.py --write")
            return 1
        print("crown tower data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
