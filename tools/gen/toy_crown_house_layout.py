"""Single source of the toy crown house kit (env-toycrown-house-*): module contracts, colliders, house plans, checks. Pure Python, no bpy.

  py -I tools/gen/toy_crown_house_layout.py --check        contracts, doors, leaf sweeps, stairs, headroom, reachability; exit 1 on error
  py -I tools/gen/toy_crown_house_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_crown_house_layout.py --list         ids
  py -I tools/gen/toy_crown_house_layout.py --plans        ASCII floor plans of the three houses

Units: studs, 1 Blender unit = 1 stud, x right, y into the house (front = -Y), z up. Roblox frame: (x, y, z) -> (x, z, -y).
Grid: 12 stud bays between wall centre lines, storey height 14 (a wall module is 14 high), floor boards 0.6 above the storey origin. A module of a
storey stands on that storey origin z (ground floor 0, first floor 14). Yaw is counter-clockwise seen from above, multiples of 90 degrees only;
yaw 0 puts the front (-Y, the outside of a wall) towards -Y. The layout owns every collider (boxes and convex prisms), the placement lists of the
houses and the sweep of every door leaf; tools/gen/toy_crown_house.py reads them and checks its meshes against them.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[2]
PREFIX = "env-toycrown-house-"
GEN = "tools/gen/toy_crown_house.py"

BAY, STOREY, FLOOR = 12.0, 14.0, 0.6
WALL_T, PART_T, CORNER = 2.0, 1.2, 2.8
DOOR_W, DOOR_H = 9.0, 12.0                  # clear opening for every race, measured from the floor boards
JAMB = (BAY - DOOR_W) / 2
AVATAR_H, ORC_H, AVATAR_R = 5.5, 8.0, 1.25  # ORC_H: head room that the tallest race needs; AVATAR_R: body radius at the orc width scale
DOOR_DEPTH = 3.0                            # a doorway is kept free this far to both sides of the wall (leaf sweep included)
STEP_UP = 1.0                               # lower solids do not stop the avatar
LEAF_W, LEAF_H, LEAF_T, HINGE_X = 4.1, 11.8, 0.5, 4.14
RISE, EAVE, ROOF_T = 9.0, 13.6, 1.3         # roof: rise over half span 12, eave edge at +-13.6, vertical thickness
RAIL_H = 4.2
STAIR = dict(land=4.0, run=16.0, rise=14.0, w=6.0, y0=-1.0, y1=5.0)     # y0 = open side, y1 = wall side (inner face of the wall at y = 5)
MAX_TRIS, MAX_DIM = 3000, 64.0
STAIR_LEN = STAIR["land"] * 2 + STAIR["run"]


def ramp_z(x):
    """Collider surface of the flight (half a step above the lower line through the tread noses), clipped at the floor above."""
    return min(STAIR["rise"] + FLOOR, FLOOR + 0.5 + (x - RAMP_X0) * STAIR["rise"] / STAIR["run"])


RAMP_X0, RAMP_X1 = -STAIR["run"] / 2, STAIR["run"] / 2


def hole_x0():
    """West end of the stairwell hole: where the flight is low enough for the tallest race under the floor above (rounded down to 0.1)."""
    z_ok = STOREY - ORC_H - FLOOR - 0.5 - 0.6         # ramp height above its start at which the head (0.6 wide margin) still clears the ceiling
    return math.floor((RAMP_X0 + z_ok / STAIR["rise"] * STAIR["run"]) * 10) / 10


HX0, HX1 = hole_x0(), STAIR_LEN / 2 - STAIR["land"]    # hole in x of the stairwell module; the top landing slab starts at HX1


# ------------------------------------------------------------------ solids
class _Extra:
    mod, x, y = "extra", 0.0, 0.0


class Solid:
    """Axis-aligned box (lo, hi) or convex prism (verts). kind: wall floor roof stair rail furn post door doorbody."""

    def __init__(self, name, kind, lo=None, hi=None, verts=None, removable=False):
        self.name, self.kind, self.removable, self.owner = name, kind, removable, _Extra()
        self.verts = verts if verts is not None else [(x, y, z) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
        self.box = verts is None

    def zspan(self):
        if not hasattr(self, "_z"):
            z = [v[2] for v in self.verts]
            self._z = (min(z), max(z))
        return self._z

    def lo(self):
        if not hasattr(self, "_lo"):
            self._lo = tuple(min(v[i] for v in self.verts) for i in range(3))
        return self._lo

    def hi(self):
        if not hasattr(self, "_hi"):
            self._hi = tuple(max(v[i] for v in self.verts) for i in range(3))
        return self._hi

    def plan(self):
        if not hasattr(self, "_plan"):
            self._plan = hull2([(v[0], v[1]) for v in self.verts])
        return self._plan

    def moved(self, x, y, z, yaw):
        c, s = round(math.cos(math.radians(yaw))), round(math.sin(math.radians(yaw)))
        vs = [(v[0] * c - v[1] * s + x, v[0] * s + v[1] * c + y, v[2] + z) for v in self.verts]
        return Solid(self.name, self.kind, verts=vs, removable=self.removable) if not self.box else _from_box(self, vs)

    def proxy(self):
        """Spec proxy in the landscape kit's format (Box or Hull)."""
        lo, hi = self.lo(), self.hi()
        d = {"name": f"COL {self.name}", "module": "mesh", "fidelity": "Box" if self.box else "Hull", "sizeStuds": [round(b - a, 3) for a, b in zip(lo, hi)],
             "centerStuds": [round((a + b) / 2, 3) for a, b in zip(lo, hi)]}
        if not self.box:
            d["verticesStuds"] = [[round(c, 4) + 0.0 for c in v] for v in self.verts]
        if self.removable:
            d["removable"] = True
        return d


def _from_box(src, vs):
    s = Solid(src.name, src.kind, verts=vs, removable=src.removable)
    s.box = True
    return s


def B(name, kind, x0, x1, y0, y1, z0, z1, **kw):
    return Solid(name, kind, (x0, y0, z0), (x1, y1, z1), **kw)


def P(name, kind, verts, **kw):
    return Solid(name, kind, verts=[tuple(v) for v in verts], **kw)


def prism_y(name, kind, section, y0, y1, **kw):
    """Prism along y with the (x, z) section; section is convex."""
    return P(name, kind, [(x, y, z) for y in (y0, y1) for x, z in section], **kw)


def prism_x(name, kind, section, x0, x1, **kw):
    """Prism along x with the (y, z) section."""
    return P(name, kind, [(x, y, z) for x in (x0, x1) for y, z in section], **kw)


def hull2(pts):
    pts = sorted(set((round(p[0], 6), round(p[1], 6)) for p in pts))
    if len(pts) < 3:
        return pts

    def half(seq):
        out = []
        for q in seq:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (q[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (q[0] - out[-2][0]) <= 1e-9:
                out.pop()
            out.append(q)
        return out[:-1]
    return half(pts) + half(pts[::-1])


def sat(p, q, eps=0.02):
    """Overlap of two convex polygons by more than eps (touching does not count)."""
    for poly in (p, q):
        for i in range(len(poly)):
            (x0, y0), (x1, y1) = poly[i], poly[(i + 1) % len(poly)]
            n = (y1 - y0, x0 - x1)
            ln = math.hypot(*n) or 1.0
            a, b = [(x * n[0] + y * n[1]) / ln for x, y in p], [(x * n[0] + y * n[1]) / ln for x, y in q]
            if max(a) <= min(b) + eps or max(b) <= min(a) + eps:
                return False
    return True


def dist2(poly, x, y):
    """Distance from a point to a convex polygon (0 inside)."""
    inside, best = True, 1e9
    for i in range(len(poly)):
        (x0, y0), (x1, y1) = poly[i], poly[(i + 1) % len(poly)]
        ex, ey = x1 - x0, y1 - y0
        ln2 = ex * ex + ey * ey or 1e-12
        t = max(0.0, min(1.0, ((x - x0) * ex + (y - y0) * ey) / ln2))
        best = min(best, math.hypot(x - (x0 + ex * t), y - (y0 + ey * t)))
        if ex * (y - y0) - ey * (x - x0) < -1e-9:
            inside = False
    return 0.0 if inside else best


def overlap3(a, b, eps=0.05):
    za, zb = a.zspan(), b.zspan()
    return za[0] < zb[1] - eps and zb[0] < za[1] - eps and sat(a.plan(), b.plan(), eps)


# ------------------------------------------------------------------ modules
class Mod:
    def __init__(self, key, title, summary, cat, tags, solids, size, leaves=(), search=None, place=None, with_=()):
        self.key, self.id, self.title, self.summary, self.cat, self.tags = key, PREFIX + key, title, summary, cat, tags
        self.solids, self.size, self.leaves, self.search, self.place, self.with_ = list(solids), size, list(leaves), search, place or {}, list(with_)


def _wall(key, title, summary, tags, door=False):
    z1 = STOREY
    if door:
        s = [B("jamb left", "wall", -6, -DOOR_W / 2, -1, 1, 0, z1), B("jamb right", "wall", DOOR_W / 2, 6, -1, 1, 0, z1), B("lintel", "wall", -DOOR_W / 2, DOOR_W / 2, -1, 1, FLOOR + DOOR_H, z1),
             B("threshold", "floor", -DOOR_W / 2, DOOR_W / 2, -1, 1, 0, FLOOR), B("doors", "doorbody", -DOOR_W / 2, DOOR_W / 2, -0.25, 0.25, FLOOR, FLOOR + DOOR_H, removable=True)]
    else:
        s = [B("wall", "wall", -6, 6, -1, 1, 0, z1)]
    return Mod(key, title, summary, "structure", ["building", "wall", "modular", *tags], s, (BAY, WALL_T, z1), place={"ground": "on the 12 stud grid, wall line = centre line; outside = -Y", "maxSlopeDeg": 2})


def _leaf_meta(name, hinge, axis, sign, open_deg, slide=None):
    d = {"name": name, "hinge": list(hinge), "axis": axis, "sign": sign, "openAngle": open_deg}
    if slide:
        d["slide"] = slide
    return d


def gable_solids():
    h = RISE
    return [prism_y("gable left", "wall", [(-12, 0), (0, 0), (0, h)], -1, 1), prism_y("gable right", "wall", [(0, 0), (12, 0), (0, h)], -1, 1)]


def roof_solid():
    """Front slope of the roof (ridge at y = 0, x along the ridge, 12 long)."""
    u = lambda y: RISE * (1 + y / 12.0)  # noqa: E731
    return prism_x("roof slab", "roof", [(-EAVE, u(-EAVE)), (0, RISE), (0, RISE + ROOF_T), (-EAVE, u(-EAVE) + ROOF_T)], -6, 6)


def stair_solids():
    x0, x1, y0, y1 = RAMP_X0, RAMP_X1, STAIR["y0"], STAIR["y1"]
    xt = RAMP_X0 + (STAIR["rise"] + FLOOR - FLOOR - 0.5) * STAIR["run"] / STAIR["rise"]       # where the surface reaches the floor above
    ramp = prism_y("flight", "stair", [(x0, 0), (x1, 0), (x1, STAIR["rise"] + FLOOR), (xt, STAIR["rise"] + FLOOR), (x0, ramp_z(x0))], y0, y1)
    top = B("top landing block", "stair", x1, STAIR_LEN / 2, y0, y1, 0, STOREY)
    rail = P("stair rail", "rail", [(x, y, ramp_z(x) + dz) for x in (x0, x1) for y in (y0, y0 + 0.5) for dz in (0.0, 3.8)])
    return [ramp, top, rail]


def stairwell_solids():
    hy0, hy1 = STAIR["y0"], STAIR["y1"]
    return [B("slab west", "floor", -12, HX0, -6, 6, 0, FLOOR), B("slab top landing", "floor", HX1, 12, -6, 6, 0, FLOOR), B("slab front strip", "floor", HX0, HX1, -6, hy0, 0, FLOOR),
            B("slab wall strip", "floor", HX0, HX1, hy1, 6, 0, FLOOR),
            B("rail front", "rail", HX0, HX1, hy0 - 0.6, hy0 - 0.1, FLOOR, FLOOR + RAIL_H), B("rail west", "rail", HX0 - 0.5, HX0, hy0 - 0.6, hy1, FLOOR, FLOOR + RAIL_H)]


def furn(key, title, summary, w, d, h, boxes, search=None, leaves=(), tags=(), place=None, with_=()):
    """Furniture: pivot = floor point under the middle, front = -Y, back at +y. boxes: (name, x0, x1, y0, y1, z0, z1)."""
    sol = [B(n, "furn", x0, x1, y0, y1, z0, z1) for n, x0, x1, y0, y1, z0, z1 in boxes]
    return Mod(key, title, summary, "prop", ["furniture", "interior", *tags], sol, (w, d, h), leaves, search, place or {"ground": "floor inside a Crownguard house, back to a wall unless it is a table or bench", "maxSlopeDeg": 2}, with_)


def _fb(w, d, h):
    return [("body", -w / 2, w / 2, -d / 2, d / 2, 0, h)]


def modules():
    m = {}

    def add(mod):
        m[mod.key] = mod
    add(_wall("wall-stone", "stone wall", "Crownguard stone wall bay: plinth of big blocks, dressed granite courses, gold string course and cornice; plain face inside", ["stone", "ground-floor"]))
    add(_wall("wall-window", "stone wall with window", "Crownguard stone wall bay with a lattice window: stone frame with gold sill, iron bars, clear see-through glass pane (not glowing)", ["stone", "window"]))
    add(_wall("wall-door", "stone wall with door", "Crownguard stone wall bay with a 9 x 12 door opening: heavy lintel with gold keystone and a gold diamond, stone jambs; the door leaves are a separate module", ["stone", "door", "entrance"], door=True))
    add(_wall("wall-timber", "timber-framed wall", "Crownguard upper-storey wall bay: dark timber frame with braces over pale stone infill, gold pegs; plain face inside", ["timber", "upper-floor"]))
    add(_wall("wall-timber-window", "timber-framed wall with window", "Crownguard upper-storey timber wall bay with a lattice window of clear see-through glass (not glowing), gold sill and shutters", ["timber", "upper-floor", "window"]))
    add(Mod("corner-post", "corner post", "Crownguard corner post: stacked granite quoins with a gold band and a carved cap, two stories tall when stacked", "structure", ["building", "corner", "stone", "modular"],
            [B("post", "post", -CORNER / 2, CORNER / 2, -CORNER / 2, CORNER / 2, 0, STOREY)], (CORNER, CORNER, STOREY), place={"ground": "at the crossing of two wall lines", "maxSlopeDeg": 2}))
    add(Mod("floor", "plank floor", "Crownguard floor cell 12 x 12: dark planks with iron nails and a stone edge; ground floor and upper floor alike (the upper one is the ceiling below)", "structure",
            ["building", "floor", "wood", "modular"], [B("slab", "floor", -6, 6, -6, 6, 0, FLOOR)], (BAY, BAY, FLOOR), place={"ground": "one per 12 x 12 cell, under the walls' centre lines", "maxSlopeDeg": 2}))
    add(Mod("floor-stairwell", "floor with stairwell", "Crownguard floor of two cells with the opening for the stair: iron guard rails on the open sides, planks around", "structure",
            ["building", "floor", "stairwell", "railing", "modular"], stairwell_solids(), (2 * BAY, BAY, FLOOR + RAIL_H), place={"ground": "upper floor, over the stair module, same footprint", "maxSlopeDeg": 2}, with_=["stair"]))
    add(Mod("stair", "stair", "Crownguard stone stair: 4 stud landing, flight of 14 steps climbing 14 studs over 16, 4 stud landing block; iron hand rail on the open side, gold nosing", "structure",
            ["building", "stair", "stone", "modular", "railing"], stair_solids(), (STAIR_LEN, STAIR["w"], STOREY + FLOOR), place={"ground": "ground floor, against a wall, climbs towards +x", "maxSlopeDeg": 2}, with_=["floor-stairwell"]))
    add(Mod("partition", "partition wall", "Crownguard inner wall: plaster panels in a dark timber frame, gold pegs and a skirting board", "structure", ["building", "partition", "timber", "modular"],
            [B("wall", "wall", -6, 6, -PART_T / 2, PART_T / 2, 0, STOREY)], (BAY, PART_T, STOREY), place={"ground": "on the 12 stud grid between rooms", "maxSlopeDeg": 2}))
    add(Mod("partition-door", "partition wall with door", "Crownguard inner wall with a 9 x 12 door opening: heavy timber lintel with gold studs, posts with iron foot", "structure", ["building", "partition", "door", "timber", "modular"],
            [B("jamb left", "wall", -6, -DOOR_W / 2, -PART_T / 2, PART_T / 2, 0, STOREY), B("jamb right", "wall", DOOR_W / 2, 6, -PART_T / 2, PART_T / 2, 0, STOREY),
             B("lintel", "wall", -DOOR_W / 2, DOOR_W / 2, -PART_T / 2, PART_T / 2, FLOOR + DOOR_H, STOREY), B("threshold", "floor", -DOOR_W / 2, DOOR_W / 2, -PART_T / 2, PART_T / 2, 0, FLOOR), B("doors", "doorbody", -DOOR_W / 2, DOOR_W / 2, -0.25, 0.25, FLOOR, FLOOR + DOOR_H, removable=True)],
            (BAY, PART_T, STOREY), place={"ground": "on the 12 stud grid between rooms; leaves open towards +Y", "maxSlopeDeg": 2}))
    add(Mod("door-leaf", "door leaf", "Crownguard door leaf 4.1 wide and 11.8 high: vertical planks, iron straps with studs, gold plate boss and ring handle; use two per door, the right one turned by 180 degrees", "prop",
            ["door", "openable", "wood", "iron"], [], (LEAF_W, LEAF_T, LEAF_H), leaves=[_leaf_meta("Leaf", (0, 0, 0), "z", 1, 90)], place={"ground": "only as leaf of wall-door and partition-door; hinge on the jamb", "maxSlopeDeg": 0}))
    add(Mod("gable-end", "gable end", "Crownguard gable wall 24 wide under the roof: stone courses with a timber cross frame, a gold diamond and a dark round ornament (not glowing)", "structure",
            ["building", "gable", "roof", "modular"], gable_solids(), (24.0, WALL_T, RISE), place={"ground": "on the top of the end walls, ridge along the long axis", "maxSlopeDeg": 2}))
    add(Mod("roof-slope", "roof slope", "Crownguard roof panel 12 long: slate tiles in staggered rows, gold ridge trim and eave edge, visible rafters below", "structure",
            ["building", "roof", "slate", "modular"], [roof_solid()], (BAY, EAVE, RISE + ROOF_T), place={"ground": "on the wall tops; yaw 0 is the front slope, yaw 180 the rear slope; ridge on y = 0", "maxSlopeDeg": 2}))
    add(Mod("chimney", "chimney", "Crownguard chimney stack: stone shaft with a gold band and a slate hood, soot on the opening", "structure", ["building", "chimney", "stone", "modular"],
            [B("stack", "post", -1.9, 1.9, -1.9, 1.9, 0, 11.0)], (3.8, 3.8, 11.0), place={"ground": "through the roof at the ridge, over a fireplace or forge", "maxSlopeDeg": 2}))
    pz = 13.0
    add(Mod("porch", "porch", "Crownguard entrance porch 12 wide: stone step and deck, two carved posts with gold caps, a slate pent roof, two royal blue lion banners and a lantern", "structure",
            ["building", "porch", "entrance", "banner", "lantern", "glow"],
            [B("step", "floor", -6, 6, -7.5, -5.2, 0, 0.3), B("deck", "floor", -6, 6, -5.2, -1.0, 0, FLOOR), B("post left", "post", -5.9, -4.9, -6.5, -5.5, 0, pz - 1.0), B("post right", "post", 4.9, 5.9, -6.5, -5.5, 0, pz - 1.0),
             prism_x("pent roof", "roof", [(-7.4, pz - 1.6), (-1, pz + 0.2), (-1, pz + 1.6), (-7.4, pz - 0.2)], -6.4, 6.4)], (13.0, 7.5, pz + 1.6),
            place={"ground": "in front of a wall-door, deck flush with the floor boards, step in front", "maxSlopeDeg": 2}, with_=["wall-door"]))
    # ---------------------------------------------------------------- furniture
    sx = lambda w: -w / 2  # noqa: E731
    add(furn("bed", "bed", "Crownguard bed: chunky carved posts with gold caps, plank frame, plain royal blue blanket, white pillow, gold-studded headboard", 5.6, 9.6, 5.6,
             [("mattress", -2.8, 2.8, -4.8, 4.8, 0, 3.2), ("headboard", -2.8, 2.8, 4.1, 4.8, 3.2, 5.6)], tags=["bed", "sleep"], place={"ground": "bedroom floor, head to a wall", "maxSlopeDeg": 2}))
    add(furn("chest", "chest", "Crownguard chest to search: planks with iron bands, gold corners and a lock plate, rounded lid on a hinge", 4.6, 2.8, 3.4, _fb(4.6, 2.8, 3.4),
             search=dict(kind="chest", label="Chest"), leaves=[_leaf_meta("LeafLid", (0, 1.4, 2.4), "x", -1, 90)], tags=["chest", "searchable", "loot"]))
    add(furn("barrel-rack", "barrel rack", "Crownguard barrel rack to search: timber frame holding three iron-hooped barrels, one with a hinged lid", 7.0, 3.4, 5.6, _fb(7.0, 3.4, 5.6),
             search=dict(kind="barrel", label="Barrels"), leaves=[_leaf_meta("LeafLid", (-1.5, 0.72, 2.55), "x", -1, 95)], tags=["barrel", "rack", "searchable", "loot"]))
    add(furn("forged-shelf", "forged shelf", "Crownguard forged shelf to search: black iron frame with gold rivets and plank shelves holding ingots, jars and tools", 6.4, 1.8, 8.0, _fb(6.4, 1.8, 8.0),
             search=dict(kind="shelf", label="Shelf"), tags=["shelf", "iron", "searchable", "loot"]))
    add(furn("bookshelf", "bookshelf", "Crownguard bookshelf to search: carved oak frame with gold diamonds, shelves of coloured books and scrolls", 6.4, 1.8, 8.4, _fb(6.4, 1.8, 8.4),
             search=dict(kind="shelf", label="Bookshelf"), tags=["shelf", "books", "searchable", "loot"]))
    add(furn("weapon-rack", "weapon rack", "Crownguard weapon rack to search: timber frame with iron hooks holding axes, war hammers and a round shield", 6.4, 1.8, 6.6, _fb(6.4, 1.8, 6.6),
             search=dict(kind="rack", label="Weapon rack"), tags=["rack", "weapons", "searchable", "loot"]))
    add(furn("table", "table", "Crownguard table: thick plank top with an iron rim and a gold diamond, chunky carved legs joined by a stretcher", 8.0, 4.0, 3.8, _fb(8.0, 4.0, 3.8), tags=["table"]))
    add(furn("bench", "bench", "Crownguard bench: thick seat plank on two carved slab legs with iron bands", 6.4, 1.8, 2.2, _fb(6.4, 1.8, 2.2), tags=["bench", "seat"]))
    add(furn("chair", "chair", "Crownguard chair: square seat, tall carved back with a gold rhomb, thick turned legs", 2.4, 2.4, 5.0, _fb(2.4, 2.4, 5.0), tags=["chair", "seat"]))
    add(furn("fireplace", "fireplace", "Crownguard fireplace: stone hearth with a deep arched opening, glowing logs, gold-trimmed mantel and a flue", 7.6, 3.2, 9.6, _fb(7.6, 3.2, 9.6), tags=["fireplace", "fire", "glow"]))
    add(furn("forge", "forge", "Crownguard forge: stone hearth with glowing coals, iron hood into a flue, bellows, quench trough and tool hooks", 6.4, 5.0, 12.8,
             [("hearth", -3.2, 3.2, -2.5, 2.5, 0, 4.0), ("hood", -3.2, 3.2, 1.2, 2.5, 4.0, 12.8)], tags=["forge", "fire", "smith", "glow"], place={"ground": "against the wall under a chimney", "maxSlopeDeg": 2}))
    forge = m["forge"]
    forge.solids[1] = prism_x("hood", "furn", [(-2.5, 4.0), (2.5, 4.0), (2.5, 12.8), (1.2, 12.8), (-1.6, 7.0)], -3.2, 3.2)
    add(furn("anvil", "anvil", "Crownguard anvil: black iron anvil with a gold stripe on a stump base bound with iron", 2.6, 4.6, 3.6, _fb(2.6, 4.6, 3.6), tags=["anvil", "smith"]))
    add(furn("workbench", "workbench", "Crownguard workbench: thick top with a vise, tools hanging on a rack behind, drawers below", 7.0, 2.8, 3.8, _fb(7.0, 2.8, 3.8), tags=["workbench", "smith"]))
    add(furn("crate", "crate", "Crownguard crate to search: framed planks with iron corners and a gold stripe, hinged plank lid", 3.6, 3.6, 3.6, _fb(3.6, 3.6, 3.6),
             search=dict(kind="crate", label="Crate"), leaves=[_leaf_meta("LeafLid", (0, 1.8, 3.2), "x", -1, 90)], tags=["crate", "searchable", "loot"]))
    add(furn("cupboard", "cupboard", "Crownguard cupboard to search: tall carved cabinet with two doors with iron hinges and a gold rhomb, crown moulding", 4.8, 2.2, 7.0, _fb(4.8, 2.2, 7.0),
             search=dict(kind="cupboard", label="Cupboard"), leaves=[_leaf_meta("LeafL", (-1.7, -1.1, 0.55), "z", -1, 100), _leaf_meta("LeafR", (1.7, -1.1, 0.55), "z", 1, 100)], tags=["cupboard", "searchable", "loot"]))
    add(furn("drawers", "chest of drawers", "Crownguard chest of drawers to search: three plank drawers with iron pulls, gold corners and gold studs on top", 5.2, 2.2, 3.8, _fb(5.2, 2.2, 3.8),
             search=dict(kind="drawers", label="Drawers"), leaves=[_leaf_meta(f"Leaf{i}", (0, -1.1, 0.4), "y", -1, 0, slide=1.6) for i in "ABC"], tags=["drawers", "searchable", "loot"]))
    return m


MODS = modules()
FURNI = [k for k, v in MODS.items() if "furniture" in v.tags]
STRUCT = [k for k in MODS if k not in FURNI]


def ids():
    return [m.id for m in MODS.values()]


# ------------------------------------------------------------------ houses
class Pl:
    """One module placed in a house. x, y: module origin in the house frame; z: ground of the storey the piece stands on; yaw: degrees."""

    def __init__(self, mod, x, y, z=0.0, yaw=0.0, storey=0, tag=""):
        self.mod, self.x, self.y, self.z, self.yaw, self.storey, self.tag = mod, x, y, z, yaw, storey, tag

    def solids(self):
        return [s.moved(self.x, self.y, self.z, self.yaw) for s in MODS[self.mod].solids]


def _ring(pl, W, D, z, st, front, east, north, west, kinds_up=False):
    """Wall ring of one storey on the 12 stud grid. front/east/north/west: wall module per bay, in order of increasing x (or y for the sides)."""
    nx, ny = int(W / BAY), int(D / BAY)
    for i in range(nx):
        x = -W / 2 + BAY / 2 + i * BAY
        pl.append(Pl(front[i], x, -D / 2, z, 0, st))
        pl.append(Pl(north[i], x, D / 2, z, 180, st))
    for j in range(ny):
        y = -D / 2 + BAY / 2 + j * BAY
        pl.append(Pl(east[j], W / 2, y, z, 90, st))
        pl.append(Pl(west[j], -W / 2, y, z, 270, st))
    for sx in (-1, 1):
        for sy in (-1, 1):
            pl.append(Pl("corner-post", sx * W / 2, sy * D / 2, z, 0, st))


def _floors(pl, W, D, z, st, skip=()):
    for i in range(int(W / BAY)):
        for j in range(int(D / BAY)):
            x, y = -W / 2 + BAY / 2 + i * BAY, -D / 2 + BAY / 2 + j * BAY
            if (round(x), round(y)) not in skip:
                pl.append(Pl("floor", x, y, z, 0, st))


def _roof(pl, W, z, ridge_chimney=None, st=0):
    gx = W / 2 - 1.0
    for i in range(int(W / BAY)):
        x = -W / 2 + BAY / 2 + i * BAY
        pl.append(Pl("roof-slope", x, 0, z, 0, st))
        pl.append(Pl("roof-slope", x, 0, z, 180, st))
    pl.append(Pl("gable-end", gx, 0, z, 90, st))
    pl.append(Pl("gable-end", -gx, 0, z, 270, st))
    for cx in ridge_chimney or ():
        pl.append(Pl("chimney", cx, 0, z + RISE - 4.0, 0, st))


def _doors(pl):
    """Adds the two leaves of every door module: hinge on the jamb, leaves open towards the module's +Y."""
    out = []
    for p in pl:
        if p.mod not in ("wall-door", "partition-door"):
            continue
        for sg in (-1, 1):
            hx, hy = _rot(sg * HINGE_X, 0.0, p.yaw)
            out.append(Pl("door-leaf", p.x + hx, p.y + hy, p.z + FLOOR + 0.05, p.yaw + (0 if sg < 0 else 180), p.storey, f"leaf {'L' if sg < 0 else 'R'} of {p.mod}"))
    return out


def _rot(x, y, yaw):
    c, s = round(math.cos(math.radians(yaw))), round(math.sin(math.radians(yaw)))
    return x * c - y * s, x * s + y * c


class House:
    def __init__(self, key, title, W, D, storeys, summary):
        self.key, self.title, self.W, self.D, self.storeys, self.summary = key, title, W, D, storeys, summary
        self.pl, self.rooms, self.entrance = [], [], None

    def furniture(self):
        return [p for p in self.pl if p.mod in FURNI]

    def solids(self, with_doorbodies=True):
        out = []
        for p in self.pl:
            for s in p.solids():
                s.owner = p
                if s.kind == "doorbody" and not with_doorbodies:
                    continue
                out.append(s)
        return out

    def floor_z(self, storey):
        return storey * STOREY + FLOOR


def house_lager():
    h = House("lager", "Lager (storehouse)", 24, 24, 1, "Storehouse 24 x 24, one storey: one door with porch, barrels, crates, shelves and chests along the walls")
    pl = h.pl
    _ring(pl, 24, 24, 0, 0, ["wall-door", "wall-window"], ["wall-stone", "wall-window"], ["wall-stone", "wall-stone"], ["wall-window", "wall-stone"])
    pl.append(Pl("porch", -6, -12, 0, 0, 0))
    _floors(pl, 24, 24, 0, 0)
    _roof(pl, 24, STOREY)
    f = FLOOR
    pl += [Pl("barrel-rack", -7.05, 9.3, f, 0, 0), Pl("crate", -1.55, 8.3, f, 0, 0), Pl("crate", 2.15, 8.3, f, 0, 0), Pl("forged-shelf", 7.3, 10.1, f, 0, 0),
           Pl("cupboard", 9.9, 2.0, f, 270, 0), Pl("drawers", 9.9, -3.6, f, 270, 0), Pl("crate", 6.4, -8.0, f, 180, 0),
           Pl("chest", -8.2, 2.6, f, 90, 0), Pl("weapon-rack", -10.1, -3.5, f, 90, 0), Pl("barrel-rack", 3.0, -1.0, f, 0, 0)]
    pl += _doors(pl)
    h.rooms = [("storeroom", 0, -4.0, -1.0), ("door hall", 0, -6.0, -8.5), ("east side", 0, 6.0, -5.0), ("north west", 0, -6.0, 5.0)]
    h.entrance = (-6.0, -16.0, 0)
    return h


def house_wohnhaus():
    h = House("wohnhaus", "Wohnhaus (dwelling)", 36, 24, 2, "Dwelling 36 x 24, two storeys: living room with fireplace, back hall with stair and kitchen, two bedrooms and a landing upstairs, closed roof")
    pl = h.pl
    _ring(pl, 36, 24, 0, 0, ["wall-window", "wall-door", "wall-window"], ["wall-stone", "wall-window"], ["wall-window", "wall-stone", "wall-door"], ["wall-window", "wall-stone"])
    pl.append(Pl("porch", 0, -12, 0, 0, 0))
    _floors(pl, 36, 24, 0, 0)
    pl += [Pl("partition", -12, 0, 0, 0, 0), Pl("partition-door", 0, 0, 0, 0, 0), Pl("partition", 12, 0, 0, 0, 0)]
    sx = -5.0                                                                   # flight from x = -17 (inner face of the west wall) to +7
    pl.append(Pl("stair", sx, 6.0, 0, 0, 0))
    _ring(pl, 36, 24, STOREY, 1, ["wall-timber-window", "wall-timber", "wall-timber-window"], ["wall-timber", "wall-timber-window"], ["wall-timber-window", "wall-timber", "wall-timber-window"],
          ["wall-timber-window", "wall-timber"])
    z1 = STOREY
    pl += [Pl("floor", -12, -6, z1, 0, 1), Pl("floor", 0, -6, z1, 0, 1), Pl("floor", 12, -6, z1, 0, 1), Pl("floor", 13, 6, z1, 0, 1), Pl("floor-stairwell", sx, 6.0, z1, 0, 1)]
    pl += [Pl("partition-door", -12, 0, z1, 180, 1), Pl("partition", 0, 0, z1, 0, 1), Pl("partition-door", 12, 0, z1, 180, 1), Pl("partition", -6, -6, z1, 90, 1)]
    _roof(pl, 36, 2 * STOREY, ridge_chimney=[14.0])
    f, g = FLOOR, STOREY + FLOOR
    pl += [Pl("fireplace", 15.4, -4.4, f, 270, 0), Pl("table", -11.5, -7.2, f, 0, 0), Pl("bench", -11.5, -10.1, f, 0, 0), Pl("chair", -6.2, -7.2, f, 270, 0),
           Pl("bookshelf", -12.0, -1.5, f, 0, 0), Pl("weapon-rack", 9.5, -1.5, f, 0, 0), Pl("drawers", 7.8, -9.9, f, 180, 0),
           Pl("cupboard", 15.9, 5.0, f, 270, 0)]
    pl += [Pl("bed", -11.6, -8.2, g, 90, 1), Pl("bed", -2.2, -5.4, g, 0, 1), Pl("bed", 3.8, -5.4, g, 0, 1),
           Pl("cupboard", 9.3, -9.9, g, 180, 1), Pl("chest", 14.3, -7.8, g, 180, 1),
           Pl("bookshelf", 9.2, 10.1, g, 0, 1), Pl("chest", -13.5, 7.8, g, 0, 1), Pl("drawers", 15.7, 6.0, g, 270, 1)]
    pl += _doors(pl)
    h.rooms = [("living room", 0, 0.0, -9.0), ("kitchen", 0, 12.0, 7.5), ("back hall", 0, 0.0, 3.0), ("stair foot", 0, -15.0, 3.0),
               ("landing", 1, 5.0, 8.0), ("hall east", 1, 12.0, 5.0), ("bedroom west", 1, -12.0, -3.0), ("bedroom east", 1, 10.0, -5.0)]
    h.entrance = (0.0, -17.0, 0)
    return h


def house_schmiede():
    h = House("schmiede", "Schmiede (smithy)", 36, 24, 1, "Smithy 36 x 24, one storey: forge room with forge, anvil and workbench, partition door to a storage room, back door")
    pl = h.pl
    _ring(pl, 36, 24, 0, 0, ["wall-window", "wall-door", "wall-window"], ["wall-stone", "wall-stone"], ["wall-window", "wall-window", "wall-door"], ["wall-window", "wall-stone"])
    pl.append(Pl("porch", 0, -12, 0, 0, 0))
    _floors(pl, 36, 24, 0, 0)
    pl += [Pl("partition", -6, -6, 0, 90, 0), Pl("partition-door", -6, 6, 0, 270, 0)]
    _roof(pl, 36, STOREY, ridge_chimney=[14.0, -12.0])
    f = FLOOR
    pl += [Pl("forge", 14.5, 0.0, f, 270, 0), Pl("anvil", 8.6, 0.0, f, 90, 0), Pl("workbench", 3.5, 9.6, f, 0, 0), Pl("weapon-rack", -4.5, -3.2, f, 90, 0),
           Pl("barrel-rack", 9.2, -8.8, f, 180, 0), Pl("forged-shelf", 16.1, -7.0, f, 270, 0),
           Pl("forged-shelf", -13.3, 10.1, f, 0, 0), Pl("barrel-rack", -12.5, -8.8, f, 180, 0), Pl("drawers", -15.9, 2.0, f, 90, 0), Pl("chest", -9.8, -3.0, f, 270, 0)]
    pl += _doors(pl)
    h.rooms = [("forge room", 0, 3.0, 0.0), ("front hall", 0, 0.0, -8.0), ("back door area", 0, 12.0, 7.0), ("storage room", 0, -12.0, 0.0)]
    h.entrance = (0.0, -17.0, 0)
    return h


def houses():
    return {k: f() for k, f in (("lager", house_lager), ("wohnhaus", house_wohnhaus), ("schmiede", house_schmiede))}


# ------------------------------------------------------------------ checks
STEP = 0.25


class World:
    """Colliders of one house in the house frame, with the queries that the checks need."""

    def __init__(self, h, solids=None):
        self.h = h
        self.solids = solids if solids is not None else h.solids()
        self.hw, self.hd = h.W / 2 + 9, h.D / 2 + 9

    def band(self, z0, z1, ignore_doors=True):
        return [s for s in self.solids if not (ignore_doors and s.removable) and s.zspan()[0] < z1 - 1e-6 and s.zspan()[1] > z0 + 1e-6]

    def floors(self, storey):
        top = storey * STOREY + FLOOR
        return [s for s in self.solids if s.kind == "floor" and abs(s.zspan()[1] - top) < 0.02]

    def standable(self, storey, x, y):
        if storey == 0 and (abs(x) > self.h.W / 2 + 1.0 or abs(y) > self.h.D / 2 + 1.0):
            return True                                                   # open ground outside
        for s in self.floors(storey):
            lo, hi = s.lo(), s.hi()
            if lo[0] - 1e-6 <= x <= hi[0] + 1e-6 and lo[1] - 1e-6 <= y <= hi[1] + 1e-6:
                return True
        return storey == 0 and any(s.kind == "floor" and s.zspan()[1] < 0.5 and s.plan() and dist2(s.plan(), x, y) == 0 for s in self.solids)

    def blocked(self, band, x, y, r=AVATAR_R):
        for s in band:
            lo, hi = s.lo(), s.hi()
            if lo[0] - r > x or hi[0] + r < x or lo[1] - r > y or hi[1] + r < y:
                continue
            if dist2(s.plan(), x, y) < r - 1e-6:
                return True
        return False

    def reach(self, storey, start, r=None, band_extra=()):
        r = AVATAR_R if r is None else r
        z0 = storey * STOREY + FLOOR
        band = self.band(z0 + STEP_UP, z0 + AVATAR_H) + list(band_extra)
        cache = {}

        def ok(i, j):
            k = (i, j)
            if k not in cache:
                x, y = i * STEP, j * STEP
                cache[k] = abs(x) <= self.hw and abs(y) <= self.hd and self.standable(storey, x, y) and not self.blocked(band, x, y, r)
            return cache[k]
        s = (round(start[0] / STEP), round(start[1] / STEP))
        if not ok(*s):
            return set(), ok
        seen, todo = set(), [s]
        while todo:
            n = todo.pop()
            if n in seen or not ok(*n):
                continue
            seen.add(n)
            todo += [(n[0] + 1, n[1]), (n[0] - 1, n[1]), (n[0], n[1] + 1), (n[0], n[1] - 1)]
        return seen, ok


def near(cells, x, y, tol=0.8):
    i, j = round(x / STEP), round(y / STEP)
    k = int(tol / STEP) + 1
    return any((i + a, j + b) in cells and math.hypot(a * STEP, b * STEP) <= tol for a in range(-k, k + 1) for b in range(-k, k + 1))


def leaf_poly(hx, hy, yaw, side, ang, w=LEAF_W, t=LEAF_T):
    """Plan outline of a leaf turned by ang degrees to the inside of its door module (+Y of the module)."""
    a = math.radians(yaw)
    pts = []
    sw = math.radians(ang * side)                                         # left leaf (side -1 hinge) turns counter-clockwise in module frame
    for lx, ly in ((0.0, -t / 2), (w, -t / 2), (w, t / 2), (0.0, t / 2)):
        lx, ly = lx * math.cos(sw) - ly * math.sin(sw), lx * math.sin(sw) + ly * math.cos(sw)
        pts.append((hx + lx * math.cos(a) - ly * math.sin(a), hy + lx * math.sin(a) + ly * math.cos(a)))
    return pts


def leaves_of(h):
    """(door placement, hinge world position, module yaw, side, leaf z0) for every leaf."""
    for p in h.pl:
        if p.mod in ("wall-door", "partition-door"):
            for sg in (-1, 1):
                hx, hy = _rot(sg * HINGE_X, 0.0, p.yaw)
                yield p, p.x + hx, p.y + hy, p.yaw + (0 if sg < 0 else 180), (1 if sg < 0 else -1), p.z + FLOOR + 0.05


def check_house(h, solids=None):
    e = []
    bad = lambda t: e.append(f"{h.key}: {t}")  # noqa: E731
    W = World(h, solids)
    sol = W.solids
    # modules and sizes
    for p in h.pl:
        if p.mod not in MODS:
            bad(f"unknown module {p.mod}")
    for s in sol:
        lo, hi = s.lo(), s.hi()
        if max(b - a for a, b in zip(lo, hi)) >= MAX_DIM:
            bad(f"{s.name} is {max(b - a for a, b in zip(lo, hi)):.1f} long")
    # closed walls: every wall line of every storey is covered at 0.4 stud steps (door openings only below the lintel)
    for st in range(h.storeys):
        z0 = st * STOREY
        for nm, x0, y0, x1, y1 in (("front", -h.W / 2, -h.D / 2, h.W / 2, -h.D / 2), ("back", -h.W / 2, h.D / 2, h.W / 2, h.D / 2), ("west", -h.W / 2, -h.D / 2, -h.W / 2, h.D / 2), ("east", h.W / 2, -h.D / 2, h.W / 2, h.D / 2)):
            n = int(math.hypot(x1 - x0, y1 - y0) / 0.4)
            for i in range(n + 1):
                x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
                for z in (z0 + 1.0, z0 + 3.0, z0 + 6.0, z0 + 9.0, z0 + 11.0, z0 + 13.4):
                    inside = any(s.zspan()[0] - 1e-6 <= z <= s.zspan()[1] + 1e-6 and not s.removable and s.kind in ("wall", "post", "doorbody") and dist2(s.plan(), x, y) < 1e-6 for s in sol)
                    door = any(p.mod == "wall-door" and abs(p.y - y) < 1.01 and abs(p.x - x) < DOOR_W / 2 and abs(p.z - z0) < 0.1 and z < z0 + FLOOR + DOOR_H for p in h.pl if p.storey == st) or \
                        any(p.mod == "wall-door" and abs(p.x - x) < 1.01 and abs(p.y - y) < DOOR_W / 2 and abs(p.z - z0) < 0.1 and z < z0 + FLOOR + DOOR_H for p in h.pl if p.storey == st)
                    if not inside and not door:
                        bad(f"hole in the {nm} wall of storey {st} at ({x:.1f}, {y:.1f}), z {z:.1f}")
                        break
                else:
                    continue
                break
    # roof: closed over the ridge line (a slope solid at each 12 stud panel and both slopes)
    roofs = [s for s in sol if s.name == "roof slab"]
    if len(roofs) != 2 * int(h.W / BAY):
        bad(f"{len(roofs)} roof slabs, expected {2 * int(h.W / BAY)}")
    # floors: every storey is covered, except the stairwell hole
    for st in range(h.storeys):
        top = st * STOREY + FLOOR
        for ix in range(-int(h.W / 2) + 1, int(h.W / 2)):
            for iy in range(-int(h.D / 2) + 1, int(h.D / 2)):
                x, y = ix + 0.5, iy + 0.5
                if st and any(HX0 < (x - p.x) < HX1 and STAIR["y0"] < (y - p.y) < STAIR["y1"] for p in h.pl if p.mod == "floor-stairwell"):
                    continue
                if not W.standable(st, x, y):
                    bad(f"no floor under ({x:.1f}, {y:.1f}) in storey {st}")
                    break
            else:
                continue
            break
        del top
    # furniture and partitions: no overlap with each other or with walls
    fs = [s for s in sol if s.kind == "furn"]
    st_solids = [s for s in sol if s.kind in ("wall", "post", "stair", "rail")]
    for i, a in enumerate(fs):
        for b in fs[i + 1:]:
            if overlap3(a, b, 0.05):
                bad(f"{a.owner.mod} at ({a.owner.x:g}, {a.owner.y:g}) overlaps {b.owner.mod} at ({b.owner.x:g}, {b.owner.y:g})")
        for b in st_solids:
            if overlap3(a, b, 0.05):
                bad(f"{a.owner.mod} at ({a.owner.x:g}, {a.owner.y:g}) overlaps {b.owner.mod} {b.name}")
    # doors: clear opening, outside cell, leaf sweep
    for p, hx, hy, yaw, side, z in leaves_of(h):
        for ang in range(0, 91, 5):
            poly = leaf_poly(hx, hy, yaw, side, ang)
            for s in sol:
                if s.removable or s.zspan()[1] <= z + 0.02 or s.zspan()[0] >= z + LEAF_H - 0.02:
                    continue
                if sat(poly, s.plan(), 0.02):
                    bad(f"{p.mod} at ({p.x:g}, {p.y:g}) leaf hits {s.owner.mod} {s.name} at {ang} degrees")
                    break
            else:
                continue
            break
    for p in h.pl:
        if p.mod in ("wall-door", "partition-door"):
            ex, ey = _rot(-DOOR_W / 2 + 0.05, -DOOR_DEPTH, p.yaw)
            c, d = _rot(DOOR_W / 2 - 0.05, DOOR_DEPTH, p.yaw)
            vol = [(min(p.x + ex, p.x + c), min(p.y + ey, p.y + d)), (max(p.x + ex, p.x + c), min(p.y + ey, p.y + d)), (max(p.x + ex, p.x + c), max(p.y + ey, p.y + d)), (min(p.x + ex, p.x + c), max(p.y + ey, p.y + d))]
            for s in W.band(p.z + FLOOR + STEP_UP, p.z + FLOOR + DOOR_H - 0.05):
                if s.kind != "roof" and sat(vol, s.plan(), 0.02):
                    bad(f"doorway {p.mod} at ({p.x:g}, {p.y:g}) is blocked by {s.owner.mod} {s.name}")
    # reachability and headroom per storey
    ex, ey, _ = h.entrance
    ground, ok0 = W.reach(0, (ex, ey))
    if not ground:
        bad("the entrance cell is blocked")
    # every other ground-floor door is plugged: the rooms and container fronts must be reachable through the front door alone
    backs = [p for p in h.pl if p.mod == "wall-door" and p.storey == 0 and math.hypot(p.x - ex, p.y - ey) > 8.0]
    plugs = [B("plug", "wall", -DOOR_W / 2, DOOR_W / 2, -1, 1, 0, FLOOR + DOOR_H).moved(p.x, p.y, p.z, p.yaw) for p in backs]
    plugged, _ = W.reach(0, (ex, ey), band_extra=plugs) if plugs else (ground, ok0)
    for nm, st, x, y in h.rooms:
        if st == 0 and not near(plugged, x, y, 1.6):
            bad(f"room {nm} cannot be reached from the entrance with the back door plugged")
    for p in backs:                                                        # and the back door must work from outside
        ox, oy = _rot(0.0, -3.0, p.yaw)
        out, _ = W.reach(0, (p.x + ox, p.y + oy))
        if not near(out, ex, ey, 0.8):
            bad(f"the door at ({p.x:g}, {p.y:g}) cannot be walked through from outside")
        for nm, st, x, y in h.rooms:
            if st == 0 and not near(out, x, y, 1.6):
                bad(f"room {nm} cannot be reached from outside the door at ({p.x:g}, {p.y:g})")
    # headroom at every reachable cell
    for st, cells in ((0, ground),):
        z0 = st * STOREY + FLOOR
        low = [s for s in sol if not s.removable and z0 + AVATAR_H <= s.zspan()[0] < z0 + ORC_H and s.kind != "stair"]
        for (i, j) in cells:
            x, y = i * STEP, j * STEP
            if abs(x) > h.W / 2 or abs(y) > h.D / 2:
                continue
            for s in low:
                if dist2(s.plan(), x, y) < AVATAR_R:
                    bad(f"headroom: {s.owner.mod} {s.name} hangs at z {s.zspan()[0]:.1f} over a walkable cell ({x:.1f}, {y:.1f})")
                    break
            else:
                continue
            break
    # container fronts
    for p in h.furniture():
        m = MODS[p.mod]
        if not m.search:
            continue
        if p.storey:
            continue                                                       # upstairs fronts are checked with the stair
        w, d, _ = m.size
        fx, fy = _rot(0.0, -(d / 2 + 1.4), p.yaw)
        if not near(plugged, p.x + fx, p.y + fy, 0.8):
            bad(f"{p.mod} at ({p.x:g}, {p.y:g}) has no free standing cell in front of it")
    if h.storeys > 1:
        e += check_stairs(h, W, plugged)
    return e


def check_stairs(h, W, ground):
    e = []
    bad = lambda t: e.append(f"{h.key}: {t}")  # noqa: E731
    sts = [p for p in h.pl if p.mod == "stair"]
    wells = [p for p in h.pl if p.mod == "floor-stairwell"]
    if len(sts) != 1 or len(wells) != 1:
        return [f"{h.key}: {len(sts)} stairs and {len(wells)} stairwells (one each needed)"]
    st, well = sts[0], wells[0]
    if (st.x, st.y, st.yaw) != (well.x, well.y, well.yaw) or abs(well.z - st.z - STOREY) > 1e-6:
        bad("stairwell is not over the stair")
    rise = STAIR["rise"]
    top = ramp_z(RAMP_X1) - 0.0
    if abs(top - (rise + FLOOR)) > 0.02:
        bad(f"flight ends at z {top:.2f}, the floor above is at {rise + FLOOR:.2f}")
    if abs(HX1 - RAMP_X1) > 1e-6:
        bad("the hole does not end where the flight ends")
    # headroom along the flight: every point of the centre line needs ORC_H of free height under the floor above
    for i in range(0, 161):
        x = RAMP_X0 + (RAMP_X1 - RAMP_X0) * i / 160
        z = ramp_z(x)
        for yy in (STAIR["y0"] + 1.2, (STAIR["y0"] + STAIR["y1"]) / 2, STAIR["y1"] - 1.0):
            wx, wy = st.x + x, st.y + yy
            for s in W.solids:
                if s.removable or s.kind == "stair" or s.zspan()[0] < z - 0.01:
                    continue
                if s.zspan()[0] < z + ORC_H - 1e-6 and dist2(s.plan(), wx, wy) < 0.5 and s.kind != "rail" or (s.kind == "rail" and s.zspan()[0] < z + ORC_H and dist2(s.plan(), wx, wy) < 0.01 and s.zspan()[0] > z + 4.5):
                    bad(f"headroom on the flight at x {x:+.1f}: {s.owner.mod} {s.name} at z {s.zspan()[0]:.1f}, step {z:.1f}")
                    return e
    # every side of the hole that an upper-floor walker can reach has a rail; the walls guard the rest
    hx0, hx1, hy0, hy1 = st.x + HX0, st.x + HX1, st.y + STAIR["y0"], st.y + STAIR["y1"]
    rails = [s for s in W.solids if s.kind == "rail" and s.zspan()[1] >= well.z + FLOOR + RAIL_H - 0.05]
    z_rail = well.z + FLOOR + 1.0
    for k in range(0, 41):
        for nm, x, y in (("south", hx0 + (hx1 - hx0) * k / 40, hy0 - 0.35), ("west", hx0 - 0.25, hy0 + (hy1 - hy0) * k / 40)):
            if not any(s.zspan()[0] < z_rail < s.zspan()[1] and dist2(s.plan(), x, y) < 1e-6 for s in rails):
                bad(f"hole edge {nm} has no guard at ({x:.1f}, {y:.1f})")
                return e
    # reachability upstairs from the top landing, and the connection from the foot
    foot = (st.x + RAMP_X0 - 1.5, st.y + (STAIR["y0"] + STAIR["y1"]) / 2)
    if not near(ground, foot[0], foot[1], 1.2):
        bad("the foot of the stair cannot be reached")
    topland = (st.x + (HX1 + STAIR_LEN / 2) / 2, st.y + 1.5)
    cells, _ = W.reach(1, topland)
    if not cells:
        bad("the top landing is blocked")
    for nm, s_, x, y in h.rooms:
        if s_ == 1 and not near(cells, x, y, 1.6):
            bad(f"upstairs room {nm} cannot be reached from the top of the stair")
    for p in h.furniture():
        m = MODS[p.mod]
        if p.storey == 1 and m.search:
            w, d, _ = m.size
            fx, fy = _rot(0.0, -(d / 2 + 1.4), p.yaw)
            if not near(cells, p.x + fx, p.y + fy, 0.8):
                bad(f"{p.mod} upstairs at ({p.x:g}, {p.y:g}) has no free standing cell in front of it")
    return e


def check(hs=None):
    hs = hs or houses()
    e = []
    for h in hs.values():
        e += _check_with_stairs(h)
    for k, m in MODS.items():
        if max(m.size) >= MAX_DIM:
            e.append(f"{k}: size {m.size}")
        for s in m.solids:
            lo = s.lo()
            if k in FURNI and not (lo[2] >= -1e-6):
                e.append(f"{k}: {s.name} below the floor")
    if len(set(ids())) != len(ids()) or len(ids()) != 32:
        e.append(f"{len(ids())} ids, expected 32 distinct")
    if len(STRUCT) != 16 or len(FURNI) != 16:
        e.append(f"{len(STRUCT)} structure modules and {len(FURNI)} furniture pieces, expected 16 and 16")
    return e


def _check_with_stairs(h, solids=None):
    return check_house(h, solids)


# ------------------------------------------------------------------ plans (ASCII)
def ascii_plan(h, storey):
    """One character per stud; row 0 is the back (north) wall, so the plan reads like a map with the door at the bottom."""
    W, D = int(h.W) + 6, int(h.D) + 6
    g = [[" "] * W for _ in range(D)]
    z0 = storey * STOREY + FLOOR
    letters = {"bed": "B", "chest": "C", "barrel-rack": "R", "forged-shelf": "F", "bookshelf": "K", "weapon-rack": "W", "table": "T", "bench": "b", "chair": "c", "fireplace": "Y", "forge": "Q", "anvil": "A",
               "workbench": "M", "crate": "X", "cupboard": "U", "drawers": "D"}
    for s in h.solids():
        if s.kind == "floor" and abs(s.zspan()[1] - z0) < 0.02:
            ch = "."
        elif s.removable or s.kind in ("roof",) or s.zspan()[1] <= z0 + 0.7 or s.zspan()[0] > z0 + AVATAR_H:
            continue
        else:
            ch = {"wall": "#", "post": "+", "stair": "S", "rail": "|", "furn": letters.get(s.owner.mod, "?")}.get(s.kind, "?")
        lo, hi = s.lo(), s.hi()
        for ix in range(math.floor(lo[0] + W / 2 + 1e-6), math.ceil(hi[0] + W / 2 - 1e-6)):
            for iy in range(math.floor(lo[1] + D / 2 + 1e-6), math.ceil(hi[1] + D / 2 - 1e-6)):
                if 0 <= ix < W and 0 <= iy < D and (ch != "." or g[iy][ix] == " "):
                    cx, cy = ix + 0.5 - W / 2, iy + 0.5 - D / 2
                    if s.box or dist2(s.plan(), cx, cy) < 1e-6:
                        g[iy][ix] = ch
    for p, hx, hy, yaw, side, z in leaves_of(h):
        if abs(z - (z0 + 0.05 - FLOOR + FLOOR)) < 0.2:
            ix, iy = int(hx + W / 2), int(hy + D / 2)
            if 0 <= ix < W and 0 <= iy < D:
                g[iy][ix] = "d"
    return "\n".join("".join(r).rstrip() for r in reversed(g)).rstrip()


# ------------------------------------------------------------------ selftest
def selftest_cases():
    def mod(key, fn):
        hs = houses()
        r = fn(hs[key])
        return _check_with_stairs(hs[key], r if isinstance(r, list) and r and isinstance(r[0], Solid) else None)

    def drop(h, mod_, pred=lambda p: True):
        h.pl = [p for p in h.pl if not (p.mod == mod_ and pred(p))]

    def add(h, *pls):
        h.pl += list(pls)

    def extra(h, *solids):
        return h.solids() + list(solids)

    def shut(h, pred):
        for p in h.pl:
            if p.mod == "partition-door" and pred(p):
                p.mod = "partition"
    return [
        ("wall bay left out", mod("lager", lambda h: drop(h, "wall-stone", lambda p: p.y == 12))),
        ("floor cell left out", mod("lager", lambda h: drop(h, "floor", lambda p: p.x < 0 and p.y < 0))),
        ("roof slope left out", mod("lager", lambda h: drop(h, "roof-slope", lambda p: p.x > 0 and p.yaw == 0))),
        ("crate in the leaf sweep", mod("lager", lambda h: add(h, Pl("crate", -5.0, -8.8, FLOOR, 0, 0)))),
        ("crate in the doorway", mod("lager", lambda h: add(h, Pl("crate", -6.0, -12.0, FLOOR, 0, 0)))),
        ("chest with a crate in front of it", mod("lager", lambda h: add(h, Pl("crate", -6.7, 3.0, FLOOR, 0, 0)))),
        ("chest walled in", mod("lager", lambda h: add(h, Pl("weapon-rack", -8.0, 3.0, FLOOR, 90, 0), Pl("weapon-rack", -3.3, 3.0, FLOOR, 90, 0)))),
        ("furniture inside a wall", mod("lager", lambda h: add(h, Pl("crate", 11.5, 7.0, FLOOR, 0, 0)))),
        ("two pieces overlap", mod("lager", lambda h: add(h, Pl("crate", -8.0, 6.4, FLOOR, 0, 0)))),
        ("room cut off by a partition", mod("wohnhaus", lambda h: shut(h, lambda p: p.storey == 0))),
        ("living room walled in", mod("wohnhaus", lambda h: add(h, Pl("partition", 0, -12, 0, 0, 0)))),
        ("front door removed", mod("wohnhaus", lambda h: [p.__setattr__("mod", "wall-stone") for p in h.pl if p.mod == "wall-door" and p.y < 0])),
        ("lintel too low", mod("schmiede", lambda h: extra(h, B("lintel", "wall", -4.5, 4.5, -13, -11, FLOOR + 9.5, FLOOR + 11.0)))),
        ("beam too low over the hall", mod("schmiede", lambda h: extra(h, B("beam", "wall", -3, 3, -8, -7, 6.4, 7.4)))),
        ("stairwell missing in the floor", mod("wohnhaus", lambda h: [h.pl.remove(p) for p in list(h.pl) if p.mod == "floor-stairwell"] and add(h, Pl("floor", -12, 6, STOREY, 0, 1), Pl("floor", 0, 6, STOREY, 0, 1)))),
        ("stairwell guard rail removed", mod("wohnhaus", lambda h: [s for s in h.solids() if s.kind != "rail" or "stair rail" == s.name])),
        ("stair without its stairwell", mod("wohnhaus", lambda h: [h.pl.remove(p) for p in list(h.pl) if p.mod == "floor-stairwell"] and add(h, Pl("floor-stairwell", -6.0, 6.0, STOREY, 0, 1)))),
        ("upper room cut off", mod("wohnhaus", lambda h: shut(h, lambda p: p.storey == 1 and p.x < 0))),
        ("hanging beam over the stair", mod("wohnhaus", lambda h: extra(h, B("beam", "wall", -11, -10, 5, 11, 6.5, 7.5)))),
        ("bed across the landing", mod("wohnhaus", lambda h: add(h, Pl("bed", 5.0, 5.0, STOREY + FLOOR, 90, 1), Pl("bed", 5.0, 5.0, STOREY + FLOOR, 0, 1)))),
        ("door leaf hits the forge", mod("schmiede", lambda h: add(h, Pl("anvil", 3.0, -8.7, FLOOR, 0, 0)))),
        # each of these must be reported with the named cause (third element)
        ("kitchen passage only 2.0 wide fits radius 1.0 but not 1.25", mod("wohnhaus", lambda h: add(h, Pl("crate", 10.8, 2.4, FLOOR, 180, 0))), "plugged"),
        ("kitchen sealed, only the back door leads in", mod("wohnhaus", lambda h: add(h, Pl("crate", 9.0, 2.4, FLOOR, 180, 0), Pl("crate", 12.7, 2.4, FLOOR, 180, 0))), "back door plugged"),
        ("drawers cover the east bedroom door", mod("wohnhaus", lambda h: add(h, Pl("drawers", 14.0, 2.4, STOREY + FLOOR, 180, 1))), "doorway"),
        ("crate 2.5 studs inside the front door", mod("lager", lambda h: add(h, Pl("crate", -6.0, -8.0, FLOOR, 0, 0))), "doorway"),
        ("back door blocked from outside", mod("schmiede", lambda h: add(h, Pl("crate", 12.0, 15.0, 0, 0, 0))), "from outside"),
    ]


def main(argv):
    if "--list" in argv:
        print("\n".join(ids()))
        return 0
    if "--plans" in argv:
        for k, h in houses().items():
            for st in range(h.storeys):
                print(f"== {k}, storey {st} (# wall, + post, d door leaf hinge, . floor, S stair, | rail, letters furniture)")
                print(ascii_plan(h, st))
        return 0
    if "--selftest" in argv:
        ok = check()
        print(f"positive check: {len(ok)} errors")
        bad = bool(ok)
        for label, e, *want in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or not e
            if want and not any(want[0] in x for x in e):
                print(f"    expected an error containing '{want[0]}'")
                bad = True
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e = check()
        if e:
            print("\n".join(e))
            print(f"{len(e)} errors")
            return 1
        for k, h in houses().items():
            print(f"{k}: {len(h.pl)} placements, {len(h.solids())} colliders, {len(list(leaves_of(h)))} leaves swept, {sum(1 for p in h.furniture() if MODS[p.mod].search)} container fronts free")
        print(f"toy crown house plan OK: {len(ids())} ids")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
