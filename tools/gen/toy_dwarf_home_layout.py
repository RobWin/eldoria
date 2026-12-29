"""Single source of the toy dwarf home kit layout (env-toydwarf-home-*): module contracts, colliders, the sample quarter, checks. Pure Python, no bpy.

LAYOUT ONLY: no meshes, specs, uploads or Studio test exist yet. This file fixes plans and colliders before any art is made.

  py -I tools/gen/toy_dwarf_home_layout.py --check        contracts, doors, leaf sweeps, stairs, headroom, reachability; exit 1 on error
  py -I tools/gen/toy_dwarf_home_layout.py --selftest     broken variants: every one must be reported with its own error (exit 1 if one passes)
  py -I tools/gen/toy_dwarf_home_layout.py --list         ids
  py -I tools/gen/toy_dwarf_home_layout.py --plans        ASCII plans of both levels of the sample quarter

Units: studs, 1 Blender unit = 1 stud, x right, y into the room (front = -Y), z up. Roblox frame: (x, y, z) -> (x, z, -y).
Grid 8 (matches tools/gen/toy_dwarf_landscape.py: level 16, floor tile 8 x 8, stairs rise 16 / run 32 / width 16, landing 16 x 16). A level n has its walkable
surface at z = 16 n. Floor slabs are sunk 0.5 (slab 16n-0.5 .. 16n, so the slab is also the ceiling of the level below); walls and the ceiling underside end at
16n + 15.5. Walls are 2 thick and stay inside one 8 cell (the thin axis never crosses a grid line). Corridors are 16 wide. Doorways are 9 wide x 12 high clear.
Yaw is counter-clockwise seen from above, multiples of 90 degrees only; yaw 0 puts the front (-Y, the visible face of a wall) towards -Y.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[2]
PREFIX = "env-toydwarf-home-"

LEVEL, SLAB, CLEAR, GRID, WALL_T = 16.0, 0.5, 15.5, 8.0, 2.0
DOOR_W, DOOR_H = 9.0, 12.0
AVATAR_H, ORC_H, AVATAR_R = 5.5, 8.0, 1.25     # orc: tallest race, widest body (radius at orc width scale)
HEAD_MARGIN = 0.6                              # extra head room on the flight
DOOR_DEPTH, STEP_UP = 3.0, 1.0
LEAF_W, LEAF_H, LEAF_T, HINGE_X = 4.1, 11.8, 0.5, 4.14
RAIL_H = 4.2
STAIR = dict(rise=16.0, run=32.0, w=16.0, landing=16.0)
STEP = 0.5
MAX_DIM = 64.0


# ------------------------------------------------------------------ solids
class _Extra:
    mod, x, y = "extra", 0.0, 0.0


class Solid:
    """Axis-aligned box or convex prism. kind: floor ceiling wall pier rail stair furn rug deco doorbody (extra kinds in selftests: beam)."""

    def __init__(self, name, kind, lo=None, hi=None, verts=None, removable=False):
        self.name, self.kind, self.removable, self.owner = name, kind, removable, _Extra()
        self.verts = verts if verts is not None else [(x, y, z) for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
        self.box = verts is None
        zs = [v[2] for v in self.verts]
        self.z0, self.z1 = min(zs), max(zs)
        self.lo = tuple(min(v[i] for v in self.verts) for i in range(3))
        self.hi = tuple(max(v[i] for v in self.verts) for i in range(3))
        self._plan = None

    def plan(self):
        if self._plan is None:
            self._plan = hull2([(v[0], v[1]) for v in self.verts])
        return self._plan

    def moved(self, x, y, z, yaw):
        c, s = round(math.cos(math.radians(yaw))), round(math.sin(math.radians(yaw)))
        vs = [(v[0] * c - v[1] * s + x, v[0] * s + v[1] * c + y, v[2] + z) for v in self.verts]
        r = Solid(self.name, self.kind, verts=vs, removable=self.removable)
        r.box = self.box
        return r

    def proxy(self):
        """Spec proxy in the landscape kit's format (Box or Hull), for the later generator."""
        d = {"name": f"COL {self.name}", "module": "mesh", "fidelity": "Box" if self.box else "Hull", "sizeStuds": [round(b - a, 3) for a, b in zip(self.lo, self.hi)],
             "centerStuds": [round((a + b) / 2, 3) for a, b in zip(self.lo, self.hi)]}
        if not self.box:
            d["verticesStuds"] = [[round(c, 4) + 0.0 for c in v] for v in self.verts]
        if self.removable:
            d["removable"] = True
        return d


def B(name, kind, x0, x1, y0, y1, z0, z1, **kw):
    return Solid(name, kind, (x0, y0, z0), (x1, y1, z1), **kw)


def prism_x(name, kind, section, x0, x1, **kw):
    """Prism along x with the (y, z) section (convex)."""
    return Solid(name, kind, verts=[(x, y, z) for x in (x0, x1) for y, z in section], **kw)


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


def dist_s(s, x, y):
    if s.box:
        return math.hypot(max(s.lo[0] - x, 0.0, x - s.hi[0]), max(s.lo[1] - y, 0.0, y - s.hi[1]))
    return dist2(s.plan(), x, y)


def overlap3(a, b, eps=0.05):
    return a.z0 < b.z1 - eps and b.z0 < a.z1 - eps and sat(a.plan(), b.plan(), eps)


class Idx:
    """Bucket index of solids by their plan bounding box (8 stud buckets)."""

    def __init__(self, solids, c=8.0):
        self.c, self.b = c, {}
        for s in solids:
            for i in range(math.floor(s.lo[0] / c), math.floor(s.hi[0] / c) + 1):
                for j in range(math.floor(s.lo[1] / c), math.floor(s.hi[1] / c) + 1):
                    self.b.setdefault((i, j), []).append(s)

    def near(self, x0, x1, y0, y1):
        c, out, seen = self.c, [], set()
        for i in range(math.floor(x0 / c), math.floor(x1 / c) + 1):
            for j in range(math.floor(y0 / c), math.floor(y1 / c) + 1):
                for s in self.b.get((i, j), ()):
                    if id(s) not in seen:
                        seen.add(id(s))
                        out.append(s)
        return out


# ------------------------------------------------------------------ module builders (local frame, z = 0 is the walkable surface of the level)
def fl(name, x0, x1, y0, y1):
    return B(name, "floor", x0, x1, y0, y1, -SLAB, 0.0)


def ce(name, x0, x1, y0, y1, z=CLEAR):
    return B(name, "ceiling", x0, x1, y0, y1, z, z + SLAB)


def wl(name, x0, x1, y0, y1, z0=0.0):
    return B(name, "wall", x0, x1, y0, y1, z0, z0 + CLEAR)


def passage(L, W, walls=(), piers=()):
    """Corridor-like cell: floor, ceiling and inherent walls on the listed local sides (N +y, S -y, E +x, W -x). The run is along x."""
    t, hx, hy = WALL_T, L / 2, W / 2
    s = [fl("floor", -hx, hx, -hy, hy), ce("ceiling", -hx, hx, -hy, hy)]
    side = {"N": (-hx, hx, hy - t, hy), "S": (-hx, hx, -hy, -hy + t), "E": (hx - t, hx, -hy, hy), "W": (-hx, -hx + t, -hy, hy)}
    for k in walls:
        s.append(wl(f"wall {k}", *side[k]))
    for k in piers:
        sx, sy = (1 if "E" in k else -1), (1 if "N" in k else -1)
        s.append(wl(f"pier {k}", min(sx * hx, sx * (hx - t)), max(sx * hx, sx * (hx - t)), min(sy * hy, sy * (hy - t)), max(sy * hy, sy * (hy - t))))
        s[-1].kind = "pier"
    return s


def room(w):
    return passage(w, 16.0, walls="WEN")                  # front (S) is open: the dwelling front stands in the corridor strip


def wall_line(length):
    return [wl("wall", -length / 2, length / 2, -1.0, 1.0)]


def opening_wall(wo, ho, door=False):
    j = wo / 2
    s = [wl("jamb left", -8.0, -j, -1.0, 1.0), wl("jamb right", j, 8.0, -1.0, 1.0), B("lintel", "wall", -j, j, -1.0, 1.0, ho, CLEAR), B("threshold", "floor", -j, j, -1.0, 1.0, -SLAB, 0.0)]
    if door:
        s.append(B("doors", "doorbody", -j, j, -0.25, 0.25, 0.0, ho, removable=True))
    return s


def stairs_flight():
    run, rise, w = STAIR["run"], STAIR["rise"], STAIR["w"]
    sec = [(-run / 2, 0.0), (run / 2, rise), (run / 2, -SLAB), (-run / 2, -SLAB)]
    s = [prism_x("flight", "stair", sec, -w / 2, w / 2)]
    for sg in (-1, 1):
        xa, xb = sorted((sg * (w / 2 - 0.5), sg * w / 2))
        s.append(prism_x("stair rail", "rail", [(-run / 2, 0.0), (run / 2, rise), (run / 2, rise + RAIL_H), (-run / 2, RAIL_H)], xa, xb))
    return s


def stairs_landing(walls=""):
    L = STAIR["landing"]
    s = [fl("landing", -L / 2, L / 2, -L / 2, L / 2), ce("ceiling", -L / 2, L / 2, -L / 2, L / 2)]
    for sg, nm in ((-1, "rail W"), (1, "rail E")):
        s.append(B(nm, "rail", min(sg * 7.5, sg * 8), max(sg * 7.5, sg * 8), -8.0, 8.0, 0.0, RAIL_H))
    if "N" in walls:
        s.append(wl("wall N", -8.0, 8.0, 6.0, 8.0))
    return s


def hole_y0():
    """Local y where the level-1 floor ends over the flight: the flight is low enough for the tallest race (head margin included) under the slab, rounded down to the 8 grid."""
    y_flight0 = -STAIR["run"] / 2
    z_ok = CLEAR - ORC_H - HEAD_MARGIN
    return math.floor((y_flight0 + z_ok * STAIR["run"] / STAIR["rise"]) / GRID) * GRID


HOLE0 = hole_y0()     # -8 in the hall frame (origin = middle of the 16 x 64 hall)


def stair_hall():
    """Open two-level hall 16 x 64 (local y -32..32): foot landing at level 0, flight rising 16 over 32, level 1 top landing; the flight runs under a slab and then
    in an open shaft whose two long sides are walls (east one can be exchanged for gallery railings)."""
    run, rise, w, t = STAIR["run"], STAIR["rise"], STAIR["w"], WALL_T
    sec = [(-run / 2, 0.0), (run / 2, rise), (run / 2, -SLAB), (-run / 2, -SLAB)]
    L1 = LEVEL
    return [fl("floor foot landing", -8, 8, -32, -16), prism_x("flight", "stair", sec, -w / 2, w / 2),
            wl("wall W0", -8, -8 + t, -32, 16), wl("wall E0", 8 - t, 8, -32, 16), ce("ceiling level 0", -8, 8, -32, HOLE0),
            B("floor top landing", "floor", -8, 8, 16, 32, L1 - SLAB, L1), wl("wall W1 hole", -8, -8 + t, HOLE0, 16, L1), wl("wall E1 hole", 8 - t, 8, HOLE0, 16, L1),
            wl("wall N1", -8, 8, 32 - t, 32, L1), ce("ceiling level 1", -8, 8, HOLE0, 32, L1 + CLEAR)]


def hall_geom():
    """Local rects (x0, x1, y0, y1): foot landing, flight, top landing, plus the foot and top standing points."""
    return dict(land0=(-8, 8, -32, -16), flight=(-8, 8, -16, 16), land1=(-8, 8, 16, 32), foot=(0.0, -18.0), top=(0.0, 18.0))


# ------------------------------------------------------------------ modules
class Mod:
    def __init__(self, key, title, summary, cat, tags, solids, size, leaves=(), search=None):
        self.key, self.id, self.title, self.summary, self.cat, self.tags = key, PREFIX + key, title, summary, cat, tags
        self.solids, self.size, self.leaves, self.search = list(solids), size, list(leaves), search


def furn(key, title, summary, w, d, h, boxes=None, search=None, tags=()):
    """Furniture: pivot = floor point under the middle, front = -Y (the side to stand on when searching), back at +y."""
    sol = [B(n, "furn", x0, x1, y0, y1, z0, z1) for n, x0, x1, y0, y1, z0, z1 in (boxes or [("body", -w / 2, w / 2, -d / 2, d / 2, 0.0, h)])]
    return Mod(key, title, summary, "prop", ["furniture", "interior", "dwarf", *tags], sol, (w, d, h), search=search and dict(search, front_only=True))


def modules():
    m = {}

    def add(mod):
        m[mod.key] = mod

    def struct(key, title, summary, tags, solids, size, **kw):
        add(Mod(key, title, summary, "structure", ["building", "dwarf", "modular", *tags], solids, size, **kw))
    struct("corridor-straight-short", "short corridor", "Corridor cell 16 x 16, run along x, rock walls on both flanks (a flank can be left to a wall-line module)", ["corridor"], passage(16, 16, "NS"), (16, 16, LEVEL))
    struct("corridor-straight-long", "long corridor", "Corridor cell 32 x 16, run along x, rock walls on both flanks", ["corridor"], passage(32, 16, "NS"), (32, 16, LEVEL))
    struct("corridor-corner", "corridor corner", "Corridor corner 16 x 16: open to west and south, walls north and east at yaw 0", ["corridor", "corner"], passage(16, 16, "NE"), (16, 16, LEVEL))
    struct("corridor-t", "corridor T", "Corridor T 16 x 16: open to west, east and south, wall north at yaw 0", ["corridor", "junction"], passage(16, 16, "N"), (16, 16, LEVEL))
    struct("corridor-cross", "corridor cross", "Corridor cross 16 x 16: open to all four sides, rock pier in each corner", ["corridor", "junction"], passage(16, 16, "", ("NE", "NW", "SE", "SW")), (16, 16, LEVEL))
    struct("passage-wide", "wide passage", "Market passage 16 long x 32 wide, run along x, walls on both long flanks, both ends open", ["passage", "market"], passage(16, 32, "NS"), (16, 32, LEVEL))
    struct("arch-small", "small arch", "Wall strip 16 x 2 with a 9 x 12 stone arch opening, no door", ["arch", "doorway"], opening_wall(DOOR_W, DOOR_H), (16, 2, LEVEL))
    struct("arch-large", "large arch", "Wall strip 16 x 2 with a 12 x 14 stone arch opening, no door", ["arch", "doorway"], opening_wall(12.0, 14.0), (16, 2, LEVEL))
    for k, t, d in (("simple", "simple dwelling front", "bare stone with a plain door"), ("standard", "standard dwelling front", "carved door frame, two wall lanterns and see-through window slits"),
                    ("comfort", "comfort dwelling front", "carved frame, lanterns, window slits and a navy banner")):
        struct(f"front-{k}", t, f"Dwelling front wall strip 16 x 2 with a {DOOR_W:g} x {DOOR_H:g} doorway: {d}; the door leaves are a separate module", ["front", "door", "dwelling"],
               opening_wall(DOOR_W, DOOR_H, door=True), (16, 2, LEVEL))
    struct("room-16x16", "room shell 16 x 16", "Dwelling room 16 x 16: floor, ceiling and rock walls west, east and north; the front side is closed by a dwelling front", ["room", "dwelling"], room(16), (16, 16, LEVEL))
    struct("room-24x16", "room shell 24 x 16", "Dwelling room 24 x 16: floor, ceiling and rock walls west, east and north; the front side is closed by a front and a plain wall", ["room", "dwelling"], room(24), (24, 16, LEVEL))
    struct("wall-plain", "plain wall", "Plain rock wall strip 8 x 2", ["wall"], wall_line(8), (8, 2, LEVEL))
    add(Mod("door-leaf", "door leaf", f"Door leaf {LEAF_W:g} x {LEAF_H:g}: use two per front, the right one turned by 180 degrees; hinge on the jamb, opens into the room", "prop", ["door", "openable", "dwarf"], [],
            (LEAF_W, LEAF_T, LEAF_H), leaves=[dict(name="Leaf", hinge=[0, 0, 0], axis="z", sign=1, openAngle=90)]))
    struct("wall-window", "window wall", "Wall strip 16 x 2 with see-through glass windows (clear pane, not glowing); the collider is solid", ["wall", "window"], wall_line(16), (16, 2, LEVEL))
    struct("wall-niche", "niche wall", "Wall strip 16 x 2 with a carved niche for a lantern or banner", ["wall", "niche"], wall_line(16), (16, 2, LEVEL))
    struct("floor-rune", "rune floor tile", "Floor tile 8 x 8 with an inlaid rune (flat, no glow plate)", ["floor", "rune"], [fl("tile", -4, 4, -4, 4)], (8, 8, SLAB))
    struct("floor-grate", "grate floor tile", "Floor tile 8 x 8 with an iron drain grate (flat, walkable)", ["floor", "grate"], [fl("tile", -4, 4, -4, 4)], (8, 8, SLAB))
    struct("gallery-railing", "gallery railing", f"Railing section 8 long, {RAIL_H} high, stone posts and iron bars; guards an open edge", ["railing", "gallery"], [B("rail", "rail", -4, 4, -0.25, 0.25, 0.0, RAIL_H)], (8, 0.5, RAIL_H))
    struct("stairs-flight", "stairs flight", "Stairs without snow: flight rising 16 over 32 along +y, 16 wide, stone rail on both sides", ["stairs"], stairs_flight(), (16, 32, LEVEL + RAIL_H))
    struct("stairs-landing", "stairs landing", "Landing 16 x 16 with floor, ceiling and stone rails west and east", ["stairs", "landing"], stairs_landing(), (16, 16, LEVEL))
    struct("stairs-landing-corner", "stairs landing corner", "Landing 16 x 16 with rails west and east and a wall north (turning landing)", ["stairs", "landing", "corner"], stairs_landing("N"), (16, 16, LEVEL))
    struct("stair-hall", "open stair hall", "Open two-level hall 16 x 64: foot landing, flight rising 16 over 32 under a slab and then an open shaft, top landing on level 1; wall or railing on the shaft sides",
           ["stairs", "hall", "two-level"], stair_hall(), (16, 64, 2 * LEVEL))
    struct("wall-lantern", "wall lantern", "Iron wall lantern with a warm glass, mounted high on a wall face", ["lantern", "glow"], [B("lantern", "deco", -0.6, 0.6, -0.7, 0.0, 9.0, 11.0)], (1.2, 0.7, 2.0))
    struct("banner-navy", "navy banner", "Navy cloth banner 3 x 8 with a gold hammer, hung on a wall face", ["banner", "navy"], [B("banner", "deco", -1.5, 1.5, -0.3, 0.0, 3.5, 11.5)], (3, 0.3, 8.0))
    add(furn("bed", "bed", "Dwarf bed with carved posts, navy blanket and a rune headboard", 5.6, 9.6, 5.6,
             [("mattress", -2.8, 2.8, -4.8, 4.8, 0.0, 3.2), ("headboard", -2.8, 2.8, 4.1, 4.8, 3.2, 5.6)], tags=["bed"]))
    add(furn("bunk-bed", "bunk bed", "Dwarf bunk bed: two sleeping places over each other with a ladder at the foot", 5.6, 9.6, 11.0,
             [("lower bed", -2.8, 2.8, -4.8, 4.1, 0.0, 3.2), ("upper bed", -2.8, 2.8, -4.8, 4.1, 5.4, 8.0), ("headboard", -2.8, 2.8, 4.1, 4.8, 0.0, 11.0)], tags=["bed"]))
    add(furn("table", "table", "Dwarf table with a thick plank top and an iron rim", 8.0, 4.0, 3.8, tags=["table"]))
    add(furn("chair", "chair", "Dwarf chair with a tall carved back", 2.4, 2.4, 5.0, tags=["seat"]))
    add(furn("cupboard", "cupboard", "Dwarf cupboard to search: two doors with iron hinges", 4.8, 2.2, 7.0, search=dict(kind="cupboard", label="Cupboard"), tags=["searchable", "loot"]))
    add(furn("shelf", "shelf", "Dwarf shelf to search: carved oak frame with books, jars and tools", 6.4, 1.8, 8.4, search=dict(kind="shelf", label="Shelf"), tags=["searchable", "loot"]))
    add(furn("chest", "chest", "Dwarf chest to search: iron bands and a rounded lid", 4.6, 2.8, 3.4, search=dict(kind="chest", label="Chest"), tags=["searchable", "loot"]))
    add(furn("storage-rack", "storage rack", "Dwarf storage rack to search: timber frame with barrels and sacks", 7.0, 3.4, 5.6, search=dict(kind="barrel", label="Storage rack"), tags=["searchable", "loot"]))
    add(furn("oven", "oven", "Dwarf stone oven with an iron door and a short flue", 6.0, 3.6, 8.0, tags=["fire"]))
    add(furn("rug", "rug", "Woven rug, flat and walkable", 8.0, 5.6, 0.2, boxes=[("rug", -4.0, 4.0, -2.8, 2.8, 0.0, 0.2)], tags=["rug"]))
    m["rug"].solids[0].kind = "rug"
    return m


MODS = modules()
FURNI = [k for k, v in MODS.items() if "furniture" in v.tags]
STRUCT = [k for k in MODS if k not in FURNI]
FRONTS = ("front-simple", "front-standard", "front-comfort")


def ids():
    return [m.id for m in MODS.values()]


# ------------------------------------------------------------------ placements
def _rot(x, y, yaw):
    c, s = round(math.cos(math.radians(yaw))), round(math.sin(math.radians(yaw)))
    return x * c - y * s, x * s + y * c


class Pl:
    """One module placed in the quarter. x, y: module origin; z: walkable surface of its level (16 n); yaw degrees; drop: names of solids left out."""

    def __init__(self, mod, x, y, z=0.0, yaw=0.0, level=0, tag="", drop=()):
        self.mod, self.x, self.y, self.z, self.yaw, self.level, self.tag, self.drop = mod, x, y, z, yaw, level, tag, tuple(drop)

    def solids(self):
        return [s.moved(self.x, self.y, self.z, self.yaw) for s in MODS[self.mod].solids if s.name not in self.drop]

    def world(self, lx, ly):
        dx, dy = _rot(lx, ly, self.yaw)
        return self.x + dx, self.y + dy


class Quarter:
    def __init__(self):
        self.pl, self.rooms, self.start = [], [], (0, -52.0, 0.0)

    def furniture(self):
        return [p for p in self.pl if p.mod in FURNI]

    def solids(self):
        out = []
        for p in self.pl:
            if p.mod not in MODS:
                continue
            for s in p.solids():
                s.owner = p
                out.append(s)
        return out


L16_SIMPLE = [("bed", -3.1, 1.2, 0), ("cupboard", 3.6, 4.9, 0), ("chest", 4.6, -1.2, 270), ("rug", 0.5, -1.5, 0)]
L16_BUNK = [("bunk-bed", -3.2, 1.2, 0), ("shelf", 2.8, 5.1, 0), ("chest", 4.6, -1.2, 270), ("rug", 0.5, -1.5, 0)]
L24_STD = [("bed", -7.1, 1.2, 0), ("cupboard", -1.6, 4.9, 0), ("shelf", 4.9, 5.1, 0), ("table", 2.4, -2.0, 0), ("oven", 8.2, 0.0, 270),
           ("chest", 8.6, -5.5, 270), ("rug", -4.0, -4.0, 0)]
L24_COMFORT = [("bunk-bed", -7.1, 1.2, 0)] + L24_STD[1:]


def dwelling(q, level, sx, sy, yaw, shell, front, fx, layout, name):
    """Room shell with its front in the corridor strip 9 studs in front of the shell middle, door leaves, lanterns and furniture. fx: front offset in the
    shell frame (0 for 16 wide shells, -4 or +4 for 24 wide ones; layouts are drawn for fx -4 and mirrored for +4)."""
    z = LEVEL * level
    q.pl.append(Pl(shell, sx, sy, z, yaw, level, name))
    sh = q.pl[-1]
    fxw, fyw = sh.world(fx, -9.0)
    fr = Pl(front, fxw, fyw, z, yaw, level, name + " front")
    q.pl.append(fr)
    if shell == "room-24x16":
        px, py = sh.world(-2 * fx, -9.0)
        q.pl.append(Pl("wall-plain", px, py, z, yaw, level, name + " plain"))
    if front != "front-simple":
        lx, ly = fr.world(6.2, -1.0)
        q.pl.append(Pl("wall-lantern", lx, ly, z, yaw, level, name + " lantern"))
    if front == "front-comfort":
        bx, by = fr.world(-6.0, -1.0)
        q.pl.append(Pl("banner-navy", bx, by, z, yaw, level, name + " banner"))
    mir = fx > 0
    for mod, lx, ly, rot in layout:
        if mir:
            lx, rot = -lx, (-rot) % 360
        x, y = sh.world(lx, ly)
        q.pl.append(Pl(mod, x, y, z, yaw + rot, level, name))
    ax, ay = sh.world(fx, -5.5)
    q.rooms.append((name, level, ax, ay))


def _doors(pl):
    out = []
    for p in pl:
        if p.mod in FRONTS:
            for sg in (-1, 1):
                hx, hy = p.world(sg * HINGE_X, 0.0)
                out.append(Pl("door-leaf", hx, hy, p.z + 0.05, p.yaw + (0 if sg < 0 else 180), p.level, f"leaf {'L' if sg < 0 else 'R'} of {p.tag}"))
    return out


def quarter():
    q = Quarter()
    NS = ("wall N", "wall S")

    def add(mod, x, y, level=0, yaw=0, tag="", drop=()):
        q.pl.append(Pl(mod, x, y, LEVEL * level, yaw, level, tag, drop))
    # ---- level 0: entry stub, main street (east-west), north branch with plaza, stair hall north of the T
    add("corridor-straight-short", -56, 0, tag="entry stub")
    add("wall-plain", -63, -4, yaw=90)
    add("wall-plain", -63, 4, yaw=90)
    add("arch-small", -47, 0, yaw=90)
    add("corridor-straight-short", -40, 0, drop=NS, tag="street")
    add("corridor-straight-long", -16, 0, drop=NS, tag="street")
    add("floor-rune", -16, 0)
    add("corridor-t", 8, 0, yaw=180, tag="hall junction")
    add("arch-large", 8, 7)
    add("corridor-straight-short", 24, 0, drop=NS, tag="street")
    add("floor-grate", 24, 0)
    add("corridor-corner", 40, 0, yaw=270, tag="east corner")
    add("wall-plain", -4, 7)
    add("wall-plain", -4, -7, yaw=180)
    dwelling(q, 0, -40, 16, 0, "room-16x16", "front-simple", 0, L16_SIMPLE, "dwelling N1")
    dwelling(q, 0, -40, -16, 180, "room-16x16", "front-simple", 0, L16_BUNK, "dwelling S1")
    dwelling(q, 0, -20, 16, 0, "room-24x16", "front-standard", -4, L24_STD, "dwelling N2")
    dwelling(q, 0, -20, -16, 180, "room-24x16", "front-standard", 4, L24_STD, "dwelling S2")
    dwelling(q, 0, 24, 16, 0, "room-16x16", "front-comfort", 0, L16_BUNK, "dwelling N3")
    dwelling(q, 0, 24, -16, 180, "room-16x16", "front-comfort", 0, L16_SIMPLE, "dwelling S3")
    add("corridor-straight-short", 40, 16, yaw=90, drop=NS, tag="north branch")
    add("corridor-straight-short", 40, 32, yaw=90, drop=NS, tag="north branch")
    add("wall-plain", 33, 12, yaw=90)
    add("wall-plain", 33, 20, yaw=90)
    add("wall-plain", 47, 36, yaw=270)
    dwelling(q, 0, 56, 20, 270, "room-24x16", "front-comfort", 4, L24_COMFORT, "dwelling E1")
    dwelling(q, 0, 24, 32, 90, "room-16x16", "front-simple", 0, L16_SIMPLE, "dwelling N4")
    add("passage-wide", 40, 48, yaw=90, tag="plaza")
    add("wall-plain", 28, 41, yaw=180)
    add("wall-plain", 52, 41, yaw=180)
    add("wall-niche", 32, 55)
    add("wall-window", 48, 55)
    add("banner-navy", 32, 54)
    add("wall-lantern", 44, 54)
    add("storage-rack", 27.7, 48, yaw=90)
    add("table", 40, 50)
    add("chair", 40, 46.8, yaw=180)
    add("chest", 52.6, 48, yaw=270)
    add("stair-hall", 8, 40, tag="stair hall", drop=("wall E1 hole",))   # the east side of the shaft is the gallery railing
    # ---- level 1: west wing, top landing, gallery over the stair shaft, dwellings
    add("corridor-straight-short", -8, 64, 1, drop=NS, tag="west wing")
    add("wall-niche", -8, 57, 1, 180)
    add("banner-navy", -8, 58, 1, 180)
    add("wall-window", -15, 64, 1, 90)
    dwelling(q, 1, -8, 80, 0, "room-16x16", "front-standard", 0, L16_BUNK, "dwelling W1")
    add("corridor-corner", 24, 64, 1, tag="gallery corner")
    add("corridor-straight-long", 24, 40, 1, 90, drop=NS, tag="gallery")
    add("wall-plain", 17, 28, 1, 90)
    for y in (36, 44, 52):
        add("gallery-railing", 17, y, 1, 90)
    add("wall-niche", 31, 32, 1, 270)
    add("wall-window", 31, 48, 1, 270)
    add("wall-lantern", 30, 40, 1, 270)
    dwelling(q, 1, 24, 16, 180, "room-16x16", "front-standard", 0, L16_SIMPLE, "dwelling D2")
    q.pl += _doors(q.pl)
    q.rooms += [("entry stub", 0, -52, 0), ("street west", 0, -24, 0), ("hall foot", 0, 8, 16), ("street east", 0, 24, 0), ("north branch", 0, 40, 28), ("plaza", 0, 40, 44),
                ("top landing", 1, 8, 64), ("west wing", 1, -8, 64), ("gallery", 1, 24, 44), ("gallery corner", 1, 24, 64)]
    return q


def leaves_of(q):
    """(front placement, hinge x, hinge y, leaf yaw, side, leaf z) for every leaf."""
    for p in q.pl:
        if p.mod in FRONTS:
            for sg in (-1, 1):
                hx, hy = p.world(sg * HINGE_X, 0.0)
                yield p, hx, hy, p.yaw + (0 if sg < 0 else 180), (1 if sg < 0 else -1), p.z + 0.05


def hall_links(q):
    """Stair links of every hall: (level a, point a, level b, point b) and the mouth rects (level, landing rect, flight rect) in the world."""
    links, mouths = [], []
    g = hall_geom()
    for p in q.pl:
        if p.mod != "stair-hall":
            continue

        def rect(r):
            a, b = p.world(r[0], r[2]), p.world(r[1], r[3])
            return (min(a[0], b[0]), max(a[0], b[0]), min(a[1], b[1]), max(a[1], b[1]))
        n0 = round(p.z / LEVEL)
        links.append((n0, p.world(*g["foot"]), n0 + 1, p.world(*g["top"])))
        mouths.append((n0, rect(g["land0"]), rect(g["flight"])))
        mouths.append((n0 + 1, rect(g["land1"]), rect(g["flight"])))
    return links, mouths


# ------------------------------------------------------------------ checks
class World:
    def __init__(self, q, solids=None):
        self.q = q
        self.sol = solids if solids is not None else q.solids()
        self.levels = sorted({round(s.z1 / LEVEL) for s in self.sol if s.kind == "floor" and abs(s.z1 / LEVEL - round(s.z1 / LEVEL)) < 1e-6})
        self.fl = {n: Idx([s for s in self.sol if s.kind == "floor" and abs(s.z1 - LEVEL * n) < 1e-6]) for n in self.levels}
        block = ("wall", "pier", "rail", "furn", "deco", "beam")
        self.bl = {n: Idx([s for s in self.sol if s.kind in block and not s.removable and s.z0 < LEVEL * n + AVATAR_H - 1e-6 and s.z1 > LEVEL * n + STEP_UP + 1e-6]) for n in self.levels}
        self.hang = {n: [s for s in self.sol if s.kind not in ("floor", "ceiling", "stair", "rug") and not s.removable and LEVEL * n + AVATAR_H <= s.z0 < LEVEL * n + ORC_H] for n in self.levels}
        self.ceil = Idx([s for s in self.sol if s.kind == "ceiling" or s.kind == "floor"])
        self.links, self.mouths = hall_links(q)
        self._ok, self._st = {}, {}
        self.lk = {}
        for a, pa, b, pb in self.links:
            ka, kb = (a, round(pa[0] / STEP), round(pa[1] / STEP)), (b, round(pb[0] / STEP), round(pb[1] / STEP))
            self.lk.setdefault(ka, []).append(kb)
            self.lk.setdefault(kb, []).append(ka)

    def standable(self, n, i, j):
        k = (n, i, j)
        if k not in self._st:
            x, y = i * STEP, j * STEP
            idx = self.fl.get(n)
            self._st[k] = bool(idx) and any(s.lo[0] - 1e-6 <= x <= s.hi[0] + 1e-6 and s.lo[1] - 1e-6 <= y <= s.hi[1] + 1e-6 for s in idx.near(x, x, y, y))
        return self._st[k]

    def ok(self, n, i, j):
        k = (n, i, j)
        if k not in self._ok:
            x, y = i * STEP, j * STEP
            r = AVATAR_R
            self._ok[k] = self.standable(n, i, j) and not any(dist_s(s, x, y) < r - 1e-6 for s in self.bl[n].near(x - r, x + r, y - r, y + r))
        return self._ok[k]

    def explore(self, start):
        n0, x, y = start
        s = (n0, round(x / STEP), round(y / STEP))
        seen, todo = set(), [s]
        while todo:
            c = todo.pop()
            if c in seen or not self.ok(*c):
                continue
            seen.add(c)
            n, i, j = c
            todo += [(n, i + 1, j), (n, i - 1, j), (n, i, j + 1), (n, i, j - 1)]
            todo += self.lk.get(c, [])
        return seen

    def has_ceiling(self, n, x, y):
        for s in self.ceil.near(x, x, y, y):
            if s.lo[0] - 1e-6 <= x <= s.hi[0] + 1e-6 and s.lo[1] - 1e-6 <= y <= s.hi[1] + 1e-6 and abs(s.z0 - (LEVEL * n + CLEAR)) < 1e-6:
                return True
        return False


def near(cells, n, x, y, tol=0.8):
    i, j = round(x / STEP), round(y / STEP)
    k = int(tol / STEP) + 1
    return any((n, i + a, j + b) in cells and math.hypot(a * STEP, b * STEP) <= tol for a in range(-k, k + 1) for b in range(-k, k + 1))


def leaf_poly(hx, hy, yaw, side, ang, w=LEAF_W, t=LEAF_T):
    a = math.radians(yaw)
    sw = math.radians(ang * side)
    pts = []
    for lx, ly in ((0.0, -t / 2), (w, -t / 2), (w, t / 2), (0.0, t / 2)):
        lx, ly = lx * math.cos(sw) - ly * math.sin(sw), lx * math.sin(sw) + ly * math.cos(sw)
        pts.append((hx + lx * math.cos(a) - ly * math.sin(a), hy + lx * math.sin(a) + ly * math.cos(a)))
    return pts


def check_module_contracts():
    e = []
    if len(set(ids())) != len(ids()) or len(ids()) != 36:
        e.append(f"{len(ids())} ids, expected 36 distinct")
    if len(STRUCT) != 26 or len(FURNI) != 10:
        e.append(f"{len(STRUCT)} structure modules and {len(FURNI)} furniture pieces, expected 26 and 10")
    for k, m in MODS.items():
        if max(m.size) >= MAX_DIM + 1e-6 and k != "stair-hall":
            e.append(f"{k}: size {m.size}")
        if k in FURNI and any(s.lo[2] < -1e-6 for s in m.solids):
            e.append(f"{k}: a solid is below the floor")
        if k in FURNI and MODS[k].search and not MODS[k].search.get("front_only"):
            e.append(f"{k}: searchable furniture must be searched from the front only")
    for k in FRONTS + ("arch-small",):
        ms = {s.name: s for s in MODS[k].solids}
        gap = ms["jamb right"].lo[0] - ms["jamb left"].hi[0]
        if abs(gap - DOOR_W) > 1e-6 or abs(ms["lintel"].z0 - DOOR_H) > 1e-6:
            e.append(f"{k}: doorway is {gap:g} x {ms['lintel'].z0:g}, expected {DOOR_W:g} x {DOOR_H:g}")
    ms = {s.name: s for s in MODS["arch-large"].solids}
    if ms["jamb right"].lo[0] - ms["jamb left"].hi[0] < DOOR_W or ms["lintel"].z0 < DOOR_H:
        e.append("arch-large: opening smaller than the small arch")
    fl_ = MODS["stairs-flight"].solids[0]
    if (fl_.hi[1] - fl_.lo[1], fl_.hi[2] - 0.0, fl_.hi[0] - fl_.lo[0]) != (STAIR["run"], STAIR["rise"], STAIR["w"]):
        e.append("stairs-flight does not rise 16 over 32 at width 16")
    if HOLE0 > -STAIR["run"] / 2 + (CLEAR - ORC_H - HEAD_MARGIN) * STAIR["run"] / STAIR["rise"] + 1e-6:
        e.append(f"stair hall hole starts at y {HOLE0}, too early for the tallest race")
    return e


def check_solids(sol):
    """Grid contracts of every world solid."""
    e = []
    for s in sol:
        mod = getattr(s.owner, "mod", "extra")
        tag = f"{mod} {s.name}"
        if s.kind == "floor":
            if abs(s.z1 % LEVEL) > 1e-6 and abs(s.z1 % LEVEL - LEVEL) > 1e-6:
                e.append(f"floor {tag}: top z {s.z1:g} is not on the 16 n grid")
            elif abs(s.z1 - s.z0 - SLAB) > 1e-6:
                e.append(f"floor {tag}: slab is {s.z1 - s.z0:g} thick, expected {SLAB:g}")
        elif s.kind == "ceiling":
            if abs((s.z0 % LEVEL) - CLEAR) > 1e-6:
                e.append(f"ceiling {tag}: underside z {s.z0:g} is not 15.5 above its level")
        elif s.kind in ("wall", "pier"):
            if abs(s.z0 % LEVEL) > 1e-6 and abs(s.z0 % LEVEL - LEVEL) > 1e-6 or abs((s.z1 % LEVEL) - CLEAR) > 1e-6:
                if not (s.name in ("lintel",) and abs(s.z1 % LEVEL - CLEAR) < 1e-6):
                    e.append(f"wall {tag}: z span {s.z0:g}..{s.z1:g} is not 16 n .. 16 n + 15.5")
            for ax in (0, 1):
                ext = s.hi[ax] - s.lo[ax]
                if ext <= WALL_T + 1e-6 and math.floor(s.lo[ax] / GRID + 1e-9) != math.floor((s.hi[ax] - 1e-6) / GRID):
                    e.append(f"wall {tag} straddles an 8 grid line on axis {'xy'[ax]} ({s.lo[ax]:g}..{s.hi[ax]:g})")
            if (s.name.startswith("wall") or s.name == "rail") and max(s.hi[0] - s.lo[0], s.hi[1] - s.lo[1]) >= GRID - 1e-6:
                ax = 0 if s.hi[0] - s.lo[0] >= s.hi[1] - s.lo[1] else 1
                if abs(s.lo[ax] / GRID - round(s.lo[ax] / GRID)) > 1e-6:
                    e.append(f"wall {tag}: long edge starts at {s.lo[ax]:g}, off the 8 grid")
    return e


def check_quarter(q, solids=None):
    e = []
    bad = lambda t: e.append(t)  # noqa: E731
    for p in q.pl:
        if p.mod not in MODS:
            bad(f"unknown module {p.mod}")
    W = World(q, solids)
    sol = W.sol
    for t in check_solids(sol):
        bad(t)
    # furniture: no overlap with each other or with structure
    fs = [s for s in sol if s.kind == "furn"]
    st = Idx([s for s in sol if s.kind in ("wall", "pier", "rail", "stair", "furn", "beam")])
    seen = set()
    for a in fs:
        for b in st.near(a.lo[0], a.hi[0], a.lo[1], a.hi[1]):
            if b is a or (id(b), id(a)) in seen:
                continue
            seen.add((id(a), id(b)))
            if overlap3(a, b, 0.05):
                bad(f"{a.owner.mod} at ({a.owner.x:g}, {a.owner.y:g}) overlaps {b.owner.mod} {b.name}")
    # doorways and leaf sweeps
    blockers = Idx([s for s in sol if s.kind not in ("floor", "ceiling", "rug", "stair") and not s.removable])
    for p in q.pl:
        if p.mod not in FRONTS:
            continue
        a, b = p.world(-DOOR_W / 2 + 0.05, -DOOR_DEPTH), p.world(DOOR_W / 2 - 0.05, DOOR_DEPTH)
        vol = [(min(a[0], b[0]), min(a[1], b[1])), (max(a[0], b[0]), min(a[1], b[1])), (max(a[0], b[0]), max(a[1], b[1])), (min(a[0], b[0]), max(a[1], b[1]))]
        for s in blockers.near(vol[0][0], vol[1][0], vol[0][1], vol[2][1]):
            if s.z0 < p.z + DOOR_H - 0.05 and s.z1 > p.z + STEP_UP and sat(vol, s.plan(), 0.02):
                bad(f"doorway {p.tag} is blocked by {s.owner.mod} {s.name}")
                break
    for p, hx, hy, yaw, side, z in leaves_of(q):
        done = False
        for ang in range(0, 91, 5):
            poly = leaf_poly(hx, hy, yaw, side, ang)
            xs, ys = [v[0] for v in poly], [v[1] for v in poly]
            for s in blockers.near(min(xs), max(xs), min(ys), max(ys)):
                if s.z1 <= z + 0.02 or s.z0 >= z + LEAF_H - 0.02:
                    continue
                if sat(poly, s.plan(), 0.02):
                    bad(f"{p.tag}: door leaf hits {s.owner.mod} {s.name} at {ang} degrees")
                    done = True
                    break
            if done:
                break
    # reachability, including the level change
    n0, x0, y0 = q.start
    cells = W.explore(q.start)
    if not cells:
        bad("the start cell is blocked")
    hall = [p for p in q.pl if p.mod == "stair-hall"]
    for a, pa, b, pb in W.links:
        if not near(cells, a, pa[0], pa[1], 0.1):
            bad(f"stair foot cannot be reached at ({pa[0]:g}, {pa[1]:g}) level {a}")
        elif not near(cells, b, pb[0], pb[1], 0.1):
            bad(f"stair top cannot be reached from the foot at ({pb[0]:g}, {pb[1]:g}) level {b}")
    for nm, n, x, y in q.rooms:
        if not near(cells, n, x, y, 2.0):
            bad(f"room {nm} (level {n}) cannot be reached from the start")
    # fall edges: a reachable cell next to a cell without floor, except the mouth of a stair
    edges, hole = [], []
    for (n, i, j) in cells:
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if W.standable(n, i + di, j + dj):
                continue
            x, y, nx, ny = i * STEP, j * STEP, (i + di) * STEP, (j + dj) * STEP
            allowed, in_hole = False, False
            for lv, land, fr in W.mouths:
                if lv != n:
                    continue
                in_fr = fr[0] - 1e-6 <= nx <= fr[1] + 1e-6 and fr[2] - 1e-6 <= ny <= fr[3] + 1e-6
                in_land = land[0] - 1e-6 <= x <= land[1] + 1e-6 and land[2] - 1e-6 <= y <= land[3] + 1e-6
                if in_fr and in_land:
                    allowed = True
                elif in_fr and n > 0:
                    in_hole = True
            if not allowed:
                (hole if in_hole else edges).append((n, x, y))
    if hole:
        n, x, y = hole[0]
        bad(f"missing hole guard: the stair shaft is open at ({x:g}, {y:g}) level {n} ({len(hole)} cells)")
    if edges:
        n, x, y = edges[0]
        bad(f"fall edge: walkable ground ends at ({x:g}, {y:g}) level {n} with no wall or rail ({len(edges)} cells)")
    # ceiling over every walkable cell (sampled every 2 studs) and head room
    miss = [(n, i * STEP, j * STEP) for (n, i, j) in cells if i % 4 == 0 and j % 4 == 0 and not W.has_ceiling(n, i * STEP, j * STEP) and not W.has_ceiling(n + 1, i * STEP, j * STEP)]
    if miss:
        bad(f"no ceiling over ({miss[0][1]:g}, {miss[0][2]:g}) level {miss[0][0]} ({len(miss)} samples)")
    for (n, i, j) in cells:
        if i % 2 or j % 2:
            continue
        x, y = i * STEP, j * STEP
        for s in W.hang[n]:
            if dist_s(s, x, y) < AVATAR_R:
                bad(f"headroom: {s.owner.mod} {s.name} hangs at z {s.z0:g} over a walkable cell ({x:g}, {y:g}) level {n}")
                break
        else:
            continue
        break
    # head room along every flight
    above = Idx([s for s in sol if s.kind not in ("stair", "rug") and not s.removable])
    for p in hall:
        run, rise = STAIR["run"], STAIR["rise"]
        for k in range(0, 81):
            ly = -run / 2 + run * k / 80
            z = p.z + ly * rise / run + rise / 2
            for lx in (-5.0, 0.0, 5.0):
                wx, wy = p.world(lx, ly)
                for s in above.near(wx - 0.5, wx + 0.5, wy - 0.5, wy + 0.5):
                    if s.kind == "stair" or s.z0 < z - 0.01:
                        continue
                    if s.z0 < z + ORC_H + HEAD_MARGIN - 1e-6 and dist_s(s, wx, wy) < 0.5:
                        bad(f"headroom on the flight at y {ly:+.1f}: {s.owner.mod} {s.name} at z {s.z0:g}, step {z:.1f}")
                        break
                else:
                    continue
                break
            else:
                continue
            break
        else:
            continue
    # searchable furniture: a free standing cell in front
    for p in q.furniture():
        m = MODS[p.mod]
        if not m.search:
            continue
        fx, fy = p.world(0.0, -(m.size[1] / 2 + 1.4))
        if not near(cells, p.level, fx, fy, 0.8):
            bad(f"{p.mod} at ({p.x:g}, {p.y:g}) level {p.level} has no free standing cell in front of it")
    return e


def check(q=None):
    return check_module_contracts() + check_quarter(q or quarter())


# ------------------------------------------------------------------ plans (ASCII)
LETTERS = {"bed": "B", "bunk-bed": "K", "table": "T", "chair": "c", "cupboard": "U", "shelf": "F", "chest": "C", "storage-rack": "R", "oven": "O", "rug": ","}


def ascii_plan(q, level):
    """One character per stud, north at the top. # wall, + pier, | rail, . floor, S flight, d door leaf hinge, N banner, L lantern, letters furniture."""
    sol = q.solids()
    fls = [s for s in sol if s.kind == "floor"]
    ox, oy = math.floor(min(s.lo[0] for s in fls) - 1e-6), math.floor(min(s.lo[1] for s in fls) - 1e-6)
    W, D = math.ceil(max(s.hi[0] for s in fls) - ox + 1e-6), math.ceil(max(s.hi[1] for s in fls) - oy + 1e-6)
    g = [[" "] * W for _ in range(D)]
    z0 = LEVEL * level

    def paint(s, ch, thin=False):
        for ix in range(max(0, math.floor(s.lo[0] - ox)), min(W, math.ceil(s.hi[0] - ox))):
            for iy in range(max(0, math.floor(s.lo[1] - oy)), min(D, math.ceil(s.hi[1] - oy))):
                cx, cy = ix + ox + 0.5, iy + oy + 0.5
                if s.box:
                    ex = min(s.hi[0], ix + ox + 1) - max(s.lo[0], ix + ox)
                    ey = min(s.hi[1], iy + oy + 1) - max(s.lo[1], iy + oy)
                    hit = ex >= (0.25 if thin else 0.5) and ey >= (0.25 if thin else 0.5)
                else:
                    hit = dist2(s.plan(), cx, cy) < 1e-6
                if hit:
                    g[iy][ix] = ch
    order = ["floor", "rug", "stair", "wall", "pier", "rail", "furn", "deco"]
    for kind in order:
        for s in sol:
            if s.kind != kind or s.removable:
                continue
            if kind == "floor":
                if abs(s.z1 - z0) < 1e-6:
                    paint(s, ".")
            elif kind == "rug":
                if abs(s.z0 - z0) < 1e-6:
                    paint(s, ",")
            elif kind == "stair":
                if level == round(s.z0 / LEVEL + 0.5) - 1 or abs(s.z0 + SLAB - z0) < 1e-6:
                    paint(s, "S")
            elif s.z0 < z0 + AVATAR_H - 1e-6 and s.z1 > z0 + 1.0 + 1e-6 or (kind == "deco" and z0 <= s.z0 < z0 + CLEAR):
                if kind == "furn":
                    ch = LETTERS.get(s.owner.mod, "?")
                elif kind == "deco":
                    ch = "N" if s.owner.mod == "banner-navy" else "L"
                else:
                    ch = {"wall": "#", "pier": "+", "rail": "|"}[kind]
                paint(s, ch, thin=kind in ("rail", "deco"))
    for p, hx, hy, yaw, side, z in leaves_of(q):
        if abs(z - 0.05 - z0) < 1e-6:
            ix, iy = math.floor(hx - ox), math.floor(hy - oy)
            if 0 <= ix < W and 0 <= iy < D:
                g[iy][ix] = "d"
    rows = ["".join(r).rstrip() for r in g]
    used = [i for i, r in enumerate(rows) if r]
    lo_r, hi_r = used[0], used[-1]
    head = f"x {ox}..{ox + W - 1} (column 0 is x {ox}), y {oy + hi_r}..{oy + lo_r} (first row is y {oy + hi_r})"
    return head + "\n" + "\n".join(reversed(rows[lo_r:hi_r + 1]))


# ------------------------------------------------------------------ selftest
def selftest_cases():
    def run(fn):
        q = quarter()
        r = fn(q)
        return check_module_contracts() * 0 + check_quarter(q, r if isinstance(r, list) and r and isinstance(r[0], Solid) else None)

    def drop(q, mod, pred=lambda p: True):
        q.pl = [p for p in q.pl if not (p.mod == mod and pred(p))]

    def add(q, *pls):
        q.pl += list(pls)

    def extra(q, *s):
        return q.solids() + list(s)

    def walled_up(q):
        drop(q, "front-simple", lambda p: p.x == -40 and p.y == 7)
        drop(q, "door-leaf", lambda p: abs(p.x + 40) < 6 and abs(p.y - 7) < 2)
        add(q, Pl("wall-plain", -44, 7), Pl("wall-plain", -36, 7))

    def no_ceiling(q):
        for p in q.pl:
            if p.mod == "passage-wide":
                p.drop = ("ceiling",)

    return [
        ("plain wall left out of a street flank", run(lambda q: drop(q, "wall-plain", lambda p: p.x == -4 and p.y == 7)), "fall edge"),
        ("entry stub left open at its end", run(lambda q: drop(q, "wall-plain", lambda p: p.x < -60)), "fall edge"),
        ("one gallery railing removed", run(lambda q: drop(q, "gallery-railing", lambda p: p.y == 44)), "missing hole guard"),
        ("all gallery railings removed", run(lambda q: drop(q, "gallery-railing")), "missing hole guard"),
        ("stair hall removed", run(lambda q: drop(q, "stair-hall")), "cannot be reached"),
        ("floor slab over the flight", run(lambda q: extra(q, B("slab", "floor", 4, 12, 36, 44, 15.5, 16.0))), "headroom on the flight"),
        ("beam too low in the street", run(lambda q: extra(q, B("beam", "beam", -24, -12, -1, 1, 6.5, 7.5))), "headroom: "),
        ("ceiling with its underside at 16", run(lambda q: extra(q, B("ceiling", "ceiling", -24, -8, -8, 8, 16.0, 16.5))), "ceiling"),
        ("plaza without ceiling", run(no_ceiling), "no ceiling"),
        ("wall across a grid line", run(lambda q: extra(q, B("wall x", "wall", 7, 9, -4, 4, 0.0, CLEAR))), "straddles"),
        ("floor off the 16 n grid", run(lambda q: extra(q, B("floor off", "floor", -24, -16, -4, 4, -0.4, 0.1))), "not on the 16 n grid"),
        ("wall taller than 15.5", run(lambda q: extra(q, B("wall tall", "wall", -24, -16, 8, 10, 0.0, 16.0))), "z span"),
        ("dwelling door walled up", run(walled_up), "cannot be reached"),
        ("chair in front of the chest", run(lambda q: add(q, Pl("chair", -38.2, 14.8, 0, 0, 0))), "no free standing cell"),
        ("chair in front of the cupboard", run(lambda q: add(q, Pl("chair", -36.4, 18.4, 0, 0, 0))), "no free standing cell"),
        ("table in the doorway", run(lambda q: add(q, Pl("table", -24, 9, 0, 0, 0))), "doorway"),
        ("lintel lowered to 9.5", run(lambda q: extra(q, B("lintel low", "wall", -28.5, -19.5, 6, 8, 9.5, CLEAR))), "doorway"),
        ("chair in the leaf sweep", run(lambda q: add(q, Pl("chair", -27.5, 10.0, 0, 0, 0))), "door leaf hits"),
        ("chair inside a wall", run(lambda q: add(q, Pl("chair", -31.0, 12.0, 0, 0, 0))), "overlaps"),
        ("two beds overlap", run(lambda q: add(q, Pl("bed", -42.1, 17.2, 0, 0, 0))), "overlaps"),
        ("passage of 2.2 does not fit the orc radius", run(lambda q: extra(q, B("crate a", "furn", 34, 38.9, 10, 14, 0.0, 3.6), B("crate b", "furn", 41.1, 46, 10, 14, 0.0, 3.6))), "cannot be reached"),
        ("unknown module", run(lambda q: add(q, Pl("dwarf-throne", 0, 0))), "unknown module"),
        ("foot of the stair blocked", run(lambda q: extra(q, B("block", "furn", 2, 14, 15, 17, 0.0, 3.6))), "stair foot"),
        ("top landing sealed", run(lambda q: extra(q, B("block", "furn", 2, 14, 59, 61, 16.0, 19.6))), "stair top"),
    ]


def main(argv):
    if "--list" in argv:
        print("\n".join(ids()))
        return 0
    if "--plans" in argv:
        q = quarter()
        for n in (0, 1):
            print(f"== level {n} (walkable surface z {int(LEVEL * n)}; # wall, + pier, | rail, . floor, S flight, d door leaf hinge, N banner, L lantern, letters furniture)")
            print(ascii_plan(q, n))
        return 0
    if "--selftest" in argv:
        ok = check()
        print(f"positive check: {len(ok)} errors")
        for x in ok[:5]:
            print("   ", x)
        bad = bool(ok)
        for label, e, want in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or not e
            if not any(want in x for x in e):
                print(f"    expected an error containing '{want}'")
                bad = True
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e = check()
        if e:
            print("\n".join(e))
            print(f"{len(e)} errors")
            return 1
        q = quarter()
        print(f"quarter: {len(q.pl)} placements, {len(q.solids())} colliders, {len(list(leaves_of(q)))} leaves swept, {sum(1 for p in q.furniture() if MODS[p.mod].search)} container fronts free, "
              f"{len(q.rooms)} rooms reachable, {len(hall_links(q)[0])} stair link")
        print(f"toy dwarf home layout OK: {len(ids())} ids")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
