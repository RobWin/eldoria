"""Single source of the toy dwarf home kit layout (env-toydwarf-home-*): module contracts, colliders, the sample quarter around an open cavern, checks. Pure Python, no bpy.

LAYOUT ONLY: no meshes, specs, uploads or Studio test exist yet. This file fixes plans and colliders before any art is made. The kill zone below is DATA ONLY: it is not
active in the game (no script reads it yet).

  py -I tools/gen/toy_dwarf_home_layout.py --check        contracts, doors, leaf sweeps, stair walk, jumps, headroom, reachability; exit 1 on error
  py -I tools/gen/toy_dwarf_home_layout.py --selftest     broken variants: every one must be reported with its own error (exit 1 if one passes)
  py -I tools/gen/toy_dwarf_home_layout.py --list         ids
  py -I tools/gen/toy_dwarf_home_layout.py --plans        ASCII plans of both levels of the sample quarter

Units: studs, 1 Blender unit = 1 stud, x right, y into the room (front = -Y), z up. Roblox frame: (x, y, z) -> (x, z, -y).
Grid 8 (matches tools/gen/toy_dwarf_landscape.py: level 16, floor tile 8 x 8, stairs rise 16 / run 32 / width 16). A level n has its walkable surface at z = 16 n.
Floor slabs are sunk 0.5 (slab 16n-0.5 .. 16n, so the slab is also the ceiling of the level below); walls and the ceiling underside end at 16n + 15.5. A ceiling is a
separate tile (flat or vaulted) and is placed only where no upper floor exists. Walls are 2 thick and stay inside one 8 cell. Doorways are 9 wide x 12 high clear.
Yaw is counter-clockwise seen from above, multiples of 90 degrees only; yaw 0 puts the front (-Y, the visible face of a wall) towards -Y.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
REPO = Path(__file__).resolve().parents[2]
PREFIX = "env-toydwarf-home-"
BRIDGE_ID = "env-toydwarf-viaduct-span"
NORTH_Y = 48.0                                  # centre line of the north strip and gallery (its south edge is the cavern north rim at y 40)

LEVEL, SLAB, CLEAR, GRID, WALL_T = 16.0, 0.5, 15.5, 8.0, 2.0
DOOR_W, DOOR_H = 9.0, 12.0
JAMB_R, POCKET = DOOR_W / 2, 5.1                # opening half width; the recess pocket for an opened leaf reaches to 5.1
AVATAR_H, ORC_H, AVATAR_R = 5.5, 8.0, 1.25      # orc: tallest race, widest body
HEAD_MARGIN = 0.6
DOOR_DEPTH, STEP_UP = 3.0, 1.0
LEAF_W, LEAF_H, LEAF_T, HINGE_X = 4.6, 11.8, 0.5, 4.75
RAIL_H, RAIL_HIGH_H, RAIL_MIN = 4.2, 11.0, 3.0  # low rail, high rail (jump proof), minimum rail height of any rail
HIGH_RAIL = 11.0                                # a rail or wall this high cannot be jumped (the elf jump was measured at 9.59, docs/RACE-MOTION.md)
ELF_JUMP, JUMP_REACH, JUMP_REACH_16, REACH_CAP, JUMP_LEAD = 9.59, 18.0, 24.0, 30.0, 3.0   # elf jump peak (measured), reach of a sprinting elf (30 studs/s, JumpPower 57.5): level landing, landing 16 lower, cap
HEADINGS = 16                                   # jump directions per start point (22.5 degree steps, diagonals included)
FALL_DAMAGE, FALL_DEATH = 10.0, 64.0            # fall damage starts at 10 studs; elves (FallMult 0.75) die at 64 studs, so the cavern floor must lie deeper than that
STAIR = dict(rise=16.0, run=32.0, w=16.0)
STEP = 0.5
MAX_DIM = 64.0
DOOR_PARTS = ("frame", "corbel", "lintel", "haunch")   # door head and recess parts: free z span, no grid straddle rule

CAVERN = dict(lo=(-16.0, -24.0), hi=(16.0, 40.0), floor=-96.0)   # plan of the open cavern (the abyss) and the z of its floor
KILL_TOP = 12.0                                                    # the kill zone ends below the bridge deck (12.7) and the balconies (15.5)
CAVERN_ROOF = 1                                                    # cavern roof: ceiling tiles of level 1 (underside z 31.5)


# ------------------------------------------------------------------ solids
class _Extra:
    mod, x, y = "extra", 0.0, 0.0


class Solid:
    """Axis-aligned box or convex prism. kind: floor deck ceiling wall pier rail stair furn rug deco doorbody inlay vault arch foot rock (selftests: beam).
    rh: guard height of a rail; top2: two points of the sloped top edge (stairs, stair rails)."""

    def __init__(self, name, kind, lo=None, hi=None, verts=None, removable=False, rh=None, top2=None):
        self.name, self.kind, self.removable, self.owner, self.rh, self.top2 = name, kind, removable, _Extra(), rh, top2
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
        t2 = None if self.top2 is None else tuple((p[0] * c - p[1] * s + x, p[0] * s + p[1] * c + y, p[2] + z) for p in self.top2)
        r = Solid(self.name, self.kind, verts=vs, removable=self.removable, rh=self.rh, top2=t2)
        r.box = self.box
        return r

    def height(self):
        return self.rh if self.rh is not None else self.z1 - self.z0

    def top_at(self, x, y):
        """Height of the upper face at (x, y): flat for boxes, along the ridge for sloped prisms."""
        if self.top2 is None:
            return self.z1
        (ax, ay, az), (bx, by, bz) = self.top2
        dx, dy = bx - ax, by - ay
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        return az + t * (bz - az)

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


def wall_line(length):
    return [wl("wall", -length / 2, length / 2, -1.0, 1.0)]


def room(w):
    """Shell: floor and rock walls west, east and north (ceiling is a separate tile, the front side is closed by a front)."""
    return [fl("floor", -w / 2, w / 2, -8, 8), wl("wall W", -w / 2, -w / 2 + 2, -8, 8), wl("wall E", w / 2 - 2, w / 2, -8, 8), wl("wall N", -w / 2, w / 2, 6, 8)]


def front(width):
    """Dwelling front strip, local y -1..1, outer face at -1. Opening 9 x 12 clear between the frame pieces; recess pocket (4.5..5.1 behind the frame) takes an opened leaf;
    head = stepped corbel (12..13.5) plus flat lintel (13.5..15.5), all within 15.5."""
    h, j, p = width / 2, JAMB_R, POCKET
    s = []
    for sg, nm in ((-1, "L"), (1, "R")):
        s.append(B(f"jamb mass {nm}", "wall", min(sg * p, sg * h), max(sg * p, sg * h), -1.0, 1.0, 0.0, CLEAR))
        s.append(B(f"frame {nm}", "wall", min(sg * j, sg * p), max(sg * j, sg * p), -1.0, -0.5, 0.0, DOOR_H))
        s.append(B(f"corbel {nm}", "wall", min(sg * 3.5, sg * p), max(sg * 3.5, sg * p), -1.0, 1.0, DOOR_H, 13.5))
    s.append(B("lintel", "wall", -p, p, -1.0, 1.0, 13.5, CLEAR))
    s.append(B("doors", "doorbody", -j, j, -0.25, 0.25, 0.0, DOOR_H, removable=True))
    return s


def stairs_flight():
    run, rise, w = STAIR["run"], STAIR["rise"], STAIR["w"]
    sec = [(-run / 2, 0.0), (run / 2, rise), (run / 2, -SLAB), (-run / 2, -SLAB)]
    s = [prism_x("flight", "stair", sec, -w / 2, w / 2, top2=((0, -run / 2, 0.0), (0, run / 2, rise)))]
    for sg in (-1, 1):
        xa, xb = sorted((sg * (w / 2 - 0.5), sg * w / 2))
        s.append(prism_x("stair rail", "rail", [(-run / 2, 0.0), (run / 2, rise), (run / 2, rise + RAIL_H), (-run / 2, RAIL_H)], xa, xb, rh=RAIL_H,
                         top2=((0, -run / 2, RAIL_H), (0, run / 2, rise + RAIL_H))))
    return s


def bridge_solids():
    """The existing viaduct span colliders, read from assets/specs/env-toydwarf-viaduct-span.json (origin = bottom centre of the footprint, deck top at z 16), plus a rock
    buttress under each foot (layout addition, not in the spec)."""
    spec = json.loads((REPO / "assets" / "specs" / "env-toydwarf-viaduct-span.json").read_text(encoding="utf-8"))
    out = []
    for p in spec["collision"]["proxies"]:
        nm, (cx, cy, cz), (sx, sy, sz) = p["name"][4:], p["centerStuds"], p["sizeStuds"]
        lo, hi = (cx - sx / 2, cy - sy / 2, cz - sz / 2), (cx + sx / 2, cy + sy / 2, cz + sz / 2)
        if p["fidelity"] == "Box":
            kind = "deck" if nm == "deck" else "rail" if nm.startswith("parapet") else "foot"
            out.append(Solid(nm, kind, lo, hi, rh=(sz if kind == "rail" else None)))
        else:
            out.append(Solid(nm, "arch", verts=[tuple(v) for v in p["verticesStuds"]]))
    for sg in (-1, 1):
        out.append(B(f"buttress {'L' if sg < 0 else 'R'}", "rock", min(sg * 13.0, sg * 16.0), max(sg * 13.0, sg * 16.0), -7.5, 7.5, CAVERN["floor"], 0.0))
    return out


# ------------------------------------------------------------------ modules
class Mod:
    def __init__(self, key, title, summary, cat, tags, solids, size, leaves=(), search=None, mid=None):
        self.key, self.id, self.title, self.summary, self.cat, self.tags = key, mid or PREFIX + key, title, summary, cat, tags
        self.solids, self.size, self.leaves, self.search, self.external = list(solids), size, list(leaves), search, mid is not None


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
    struct("walkway-16", "walkway tile 16 x 16", "Floor slab 16 x 16 (terrace, street, landing); walls, rails and ceiling are separate modules", ["floor", "walkway"], [fl("floor", -8, 8, -8, 8)], (16, 16, SLAB))
    struct("ceiling-tile-16", "ceiling tile 16 x 16", "Flat rock ceiling tile 16 x 16, underside 15.5; placed only where no upper floor exists", ["ceiling"], [ce("ceiling", -8, 8, -8, 8)], (16, 16, SLAB))
    struct("ceiling-tile-8x16", "ceiling tile 8 x 16", "Flat rock ceiling tile 8 x 16 (completes a 24 wide room); placed only where no upper floor exists", ["ceiling"], [ce("ceiling", -4, 4, -8, 8)], (8, 16, SLAB))
    struct("vault-tile-16", "vaulted ceiling tile 16 x 16", "Vaulted ceiling tile 16 x 16 with stone haunches along both long sides; the collider is a flat slab under 15.5 plus the haunches above 12",
           ["ceiling", "vault"], [ce("ceiling", -8, 8, -8, 8), B("haunch W", "vault", -8, -6, -8, 8, 12.0, CLEAR), B("haunch E", "vault", 6, 8, -8, 8, 12.0, CLEAR)], (16, 16, SLAB + 3.5))
    struct("wall-plain", "plain wall", "Plain rock wall strip 8 x 2", ["wall"], wall_line(8), (8, 2, LEVEL))
    struct("wall-window", "window wall", "Wall strip 16 x 2 with see-through glass windows (clear pane, not glowing) facing a corridor or the cavern; the collider is solid", ["wall", "window"], wall_line(16), (16, 2, LEVEL))
    struct("arcade", "open arcade", "Open arcade strip 16 x 2 on the level 0 rim facing the cavern: stone pillars, a low rail look and a see-through iron grille up to the slab above; the collider is solid and identical to the window wall",
           ["wall", "arcade", "railing"], wall_line(16), (16, 2, LEVEL))
    struct("wall-niche", "niche wall", "Wall strip 16 x 2 with a carved niche for a lantern or banner", ["wall", "niche"], wall_line(16), (16, 2, LEVEL))
    struct("pillar", "stone pillar", "Stone pillar 2 x 2 carrying the upper terrace at the cavern edge", ["pillar", "support"], [B("pillar", "pier", -1, 1, -1, 1, 0.0, CLEAR)], (2, 2, LEVEL))
    struct("gallery-railing", "gallery railing", f"Low railing section 8 long, {RAIL_H} high (can be jumped: only where the fall lands in the abyss); stone posts and iron bars", ["railing", "gallery"],
           [B("rail", "rail", -4, 4, -0.25, 0.25, 0.0, RAIL_H)], (8, 0.5, RAIL_H))
    struct("gallery-railing-high", "high railing", f"High railing section 8 long, {RAIL_HIGH_H} high, cannot be jumped: used where the fall would land on a lower terrace", ["railing", "gallery", "high"],
           [B("rail", "rail", -4, 4, -0.25, 0.25, 0.0, RAIL_HIGH_H)], (8, 0.5, RAIL_HIGH_H))
    struct("balcony", "balcony 8 x 8", "Balcony slab 8 x 8 over the cavern with a low rail on its far (+y) side; side rails are separate modules", ["balcony", "terrace"],
           [fl("floor", -4, 4, -4, 4), B("rail", "rail", -4, 4, 3.5, 4.0, 0.0, RAIL_H)], (8, 8, RAIL_H))
    struct("stairs-flight", "stairs flight", "Stairs: flight rising 16 over 32 along +y, 16 wide, stone rail on both sides; foot and top are floor tiles of the levels", ["stairs"], stairs_flight(), (16, 32, LEVEL + RAIL_H))
    struct("front-simple", "simple dwelling front", f"Dwelling front 16 x 2 for a 16 wide room: bare stone, plain door, no window; {DOOR_W:g} x {DOOR_H:g} doorway, stepped corbel head, recess pockets for opened leaves; leaves are a separate module",
           ["front", "door", "dwelling"], front(16), (16, 2, LEVEL))
    struct("front-wide", "wide dwelling front", f"Dwelling front 24 x 2 for a 24 wide room (jambs 7.5): see-through window slit, carved frame, {DOOR_W:g} x {DOOR_H:g} doorway, stepped corbel head, recess pockets; lantern and navy banner are separate modules",
           ["front", "door", "dwelling", "window"], front(24), (24, 2, LEVEL))
    struct("room-16x16", "room shell 16 x 16", "Dwelling room 16 x 16: floor and rock walls west, east and north; the front closes it, a ceiling tile covers it where no room lies above", ["room", "dwelling"], room(16), (16, 16, LEVEL))
    struct("room-24x16", "room shell 24 x 16", "Dwelling room 24 x 16: floor and rock walls west, east and north; the 24 wide front closes it, ceiling tiles cover it where no room lies above", ["room", "dwelling"], room(24), (24, 16, LEVEL))
    add(Mod("door-leaf", "door leaf", f"Door leaf {LEAF_W:g} x {LEAF_H:g}: use two per front, the right one turned by 180 degrees; hinge sunk into the jamb pocket, opens into the room and rests in the pocket (opening stays 9 clear)",
            "prop", ["door", "openable", "dwarf"], [], (LEAF_W, LEAF_T, LEAF_H), leaves=[dict(name="Leaf", hinge=[0, 0, 0], axis="z", sign=1, openAngle=90)]))
    struct("wall-lantern", "wall lantern", "Iron wall lantern with a warm glass, mounted high on a wall face", ["lantern", "glow"], [B("lantern", "deco", -0.6, 0.6, -0.7, 0.0, 9.0, 11.0)], (1.2, 0.7, 2.0))
    struct("banner-navy", "navy banner", "Navy cloth banner 3 x 8 with a gold hammer, hung on a wall face", ["banner", "navy"], [B("banner", "deco", -1.5, 1.5, -0.3, 0.0, 3.5, 11.5)], (3, 0.3, 8.0))
    struct("floor-rune", "rune floor inlay", "Thin inlay 8 x 8 with a rune (0.1 high on a floor slab, no collider, no glow plate)", ["floor", "rune", "inlay"], [B("inlay", "inlay", -4, 4, -4, 4, 0.0, 0.1)], (8, 8, 0.1))
    struct("floor-grate", "grate floor inlay", "Thin inlay 8 x 8 with an iron drain grate (0.1 high on a floor slab, no collider)", ["floor", "grate", "inlay"], [B("inlay", "inlay", -4, 4, -4, 4, 0.0, 0.1)], (8, 8, 0.1))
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
    add(Mod("viaduct-span", "viaduct span (existing)", "Existing toy dwarf viaduct span (colliders read from its spec): deck 13.5 clear between parapets, feet 3 x 15 x 12.7, arch wedges", "structure", ["bridge"], bridge_solids(),
            (32.0, 17.08, 21.438), mid=BRIDGE_ID))
    return m


MODS = modules()
FURNI = [k for k, v in MODS.items() if "furniture" in v.tags]
STRUCT = [k for k, v in MODS.items() if k not in FURNI and not v.external]
FRONTS = ("front-simple", "front-wide")


def ids():
    return [m.id for m in MODS.values() if not m.external]


# ------------------------------------------------------------------ placements
def _rot(x, y, yaw):
    c, s = round(math.cos(math.radians(yaw))), round(math.sin(math.radians(yaw)))
    return x * c - y * s, x * s + y * c


class Pl:
    """One module placed in the quarter. x, y: module origin; z: walkable surface of its level (16 n); yaw degrees. No solid is ever left out: variants are modules."""

    def __init__(self, mod, x, y, z=0.0, yaw=0.0, level=0, tag=""):
        self.mod, self.x, self.y, self.z, self.yaw, self.level, self.tag, self.front = mod, x, y, z, yaw, level, tag, None

    def solids(self):
        return [s.moved(self.x, self.y, self.z, self.yaw) for s in MODS[self.mod].solids]

    def world(self, lx, ly):
        dx, dy = _rot(lx, ly, self.yaw)
        return self.x + dx, self.y + dy


class Quarter:
    def __init__(self):
        self.pl, self.rooms, self.start, self.extra = [], [], (0, 0.0, -30.0), []
        self.cavern = dict(lo=CAVERN["lo"], hi=CAVERN["hi"], floor=CAVERN["floor"])
        # recorded kill zone, DATA ONLY (not active in the game): covers the whole cavern plan from the cavern floor up to KILL_TOP
        self.kill = dict(lo=(CAVERN["lo"][0], CAVERN["lo"][1], CAVERN["floor"]), hi=(CAVERN["hi"][0], CAVERN["hi"][1], KILL_TOP), damage_from=FALL_DAMAGE, death_at=FALL_DEATH, active=False)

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
        return out + list(self.extra)


L16_SIMPLE = [("bed", -3.1, 1.2, 0), ("cupboard", 3.6, 4.9, 0), ("chest", 4.6, -1.2, 270), ("rug", 0.5, -1.5, 0)]
L16_BUNK = [("bunk-bed", -3.2, 1.2, 0), ("shelf", 2.8, 5.1, 0), ("chest", 4.6, -1.2, 270), ("rug", 0.5, -1.5, 0)]
L24_A = [("bed", -7.1, 1.2, 0), ("cupboard", -1.0, 4.9, 0), ("shelf", 5.5, 5.1, 0), ("table", 3.0, -2.0, 0), ("chest", 8.6, -5.5, 270), ("rug", -4.0, -4.0, 0)]
L24_B = [("bunk-bed", -7.1, 1.2, 0)] + L24_A[1:]
L24_C = [("bed", -7.1, 1.2, 0), ("cupboard", -1.0, 4.9, 0), ("oven", 6.5, 4.2, 0), ("table", 3.0, -2.0, 0), ("chair", 8.4, -1.0, 90), ("chest", 8.6, -5.5, 270), ("rug", -4.0, -4.0, 0)]
L24_D = [("bunk-bed", -7.1, 1.2, 0), ("cupboard", -1.0, 4.9, 0), ("storage-rack", 5.5, 4.3, 0), ("chair", -1.5, -0.6, 0), ("chest", 8.6, -5.5, 270), ("rug", -4.0, -4.0, 0)]


def dwelling(q, level, sx, sy, yaw, width, layout, name, roof):
    """Room shell with its front in the corridor strip 9 studs in front of the shell middle (24 wide fronts on 24 wide shells, 16 wide simple fronts on 16 wide shells),
    lantern, banner, furniture and (where no room lies above) ceiling tiles."""
    z = LEVEL * level
    sh = Pl("room-24x16" if width == 24 else "room-16x16", sx, sy, z, yaw, level, name)
    q.pl.append(sh)
    fx, fy = sh.world(0, -9.0)
    fr = Pl("front-wide" if width == 24 else "front-simple", fx, fy, z, yaw, level, name + " front")
    q.pl.append(fr)
    if width == 24:
        lx, ly = fr.world(8.5, -1.0)
        bx, by = fr.world(-8.5, -1.0)
        q.pl += [Pl("wall-lantern", lx, ly, z, yaw, level, name + " lantern"), Pl("banner-navy", bx, by, z, yaw, level, name + " banner")]
    for mod, lx, ly, rot in layout:
        x, y = sh.world(lx, ly)
        q.pl.append(Pl(mod, x, y, z, yaw + rot, level, name))
    if roof:
        for mod, lx in ((("ceiling-tile-16", -4.0), ("ceiling-tile-8x16", 8.0)) if width == 24 else (("ceiling-tile-16", 0.0),)):
            x, y = sh.world(lx, 0.0)
            q.pl.append(Pl(mod, x, y, z, yaw, level, name + " roof"))
    ax, ay = sh.world(0, -5.5)
    q.rooms.append((name, level, ax, ay))


def _doors(pl):
    out = []
    for p in pl:
        if p.mod in FRONTS:
            for sg in (-1, 1):
                hx, hy = p.world(sg * HINGE_X, 0.0)
                d = Pl("door-leaf", hx, hy, p.z + 0.05, p.yaw + (0 if sg < 0 else 180), p.level, f"leaf {'L' if sg < 0 else 'R'} of {p.tag}")
                d.front = p
                out.append(d)
    return out


def quarter():
    q = Quarter()

    def add(mod, x, y, level=0, yaw=0, tag=""):
        q.pl.append(Pl(mod, x, y, LEVEL * level, yaw, level, tag))
    # ---- walkways: level 0 ring around the cavern (flight in the west strip), level 1 ring without the south strip
    for x in (-24, -8, 8, 24):
        add("walkway-16", x, -32, tag="south strip")
        add("vault-tile-16", x, -32, tag="vaulted passage")
        add("walkway-16", x, NORTH_Y, tag="north strip")
    for y in (-16, 0, 16, 32):
        add("walkway-16", 24, y, tag="east strip")
    for y in (16, 32):
        add("walkway-16", -24, y, tag="west strip")
    add("stairs-flight", -24, -8, tag="flight")
    for x in (-24, -8, 8, 24):
        add("walkway-16", x, NORTH_Y, 1, tag="north gallery")
        add("ceiling-tile-16", x, NORTH_Y, 1)
    for y in (-16, 0, 16, 32):
        add("walkway-16", 24, y, 1, tag="east gallery")
        add("ceiling-tile-16", 24, y, 1)
    for y in (16, 32):
        add("walkway-16", -24, y, 1, tag="west gallery")
        add("ceiling-tile-16", -24, y, 1)
    for x in (-8, 8):
        for y in (-16, 0, 16, 32):
            add("ceiling-tile-16", x, y, CAVERN_ROOF, tag="cavern roof")
    add("ceiling-tile-16", -24, -16, 1, tag="shaft roof")
    add("ceiling-tile-16", -24, 0, 1, tag="shaft roof")
    add("floor-rune", 8, -32)
    add("floor-grate", 24, 0, 1)
    # ---- balconies at level 1 over the cavern (east side), their side rails, the bridge
    for y in (-20, -4):
        add("balcony", 12, y, 1, 90, tag="balcony")
    add("gallery-railing-high", 12, -23.75, 1, tag="balcony south rail (lower terrace below)")
    add("gallery-railing", 12, -16.25, 1)
    add("gallery-railing", 12, -7.75, 1)
    add("gallery-railing", 12, -0.25, 1)
    for y in (-12, 4):
        add("gallery-railing", 16.25, y, 1, 90, tag="east gallery edge")
    add("wall-plain", 20, -23, 1)
    add("wall-plain", 28, -23, 1)
    for x in (-28, -20, -12, -4, 4, 12):
        add("wall-plain", x, -25, 1, tag="south closure of the cavern above the passage roof")
    q.pl.append(Pl("viaduct-span", 0, 16, 0, 0, 0, "bridge"))
    # ---- level 0 rim: walls with see-through windows from the floor to the slab above (a jump from level 1 can pass under the gallery edge and land beyond any rail), corner pillars
    for x in (-8, 8):
        add("arcade", x, -25, 0, 180, tag="south rim of the cavern")
        add("arcade", x, NORTH_Y - 7, 0, 0, tag="north rim under the north gallery")
    for x in (-12, -4, 4, 12):
        add("gallery-railing", x, NORTH_Y - 7.75, 1, tag="north gallery edge (the bridge no longer touches it)")
    for y in (-16, 0, 16, 32):
        add("arcade", 17, y, 0, 270, tag="east rim under the east gallery")
    for y in (16, 32):
        add("arcade", -17, y, 0, 90, tag="west rim under the west gallery")
    for y in (28, 36):
        add("gallery-railing", 16.25, y, 1, 90, tag="east gallery edge")
        add("gallery-railing", -16.25, y, 1, 90, tag="west gallery edge")
    for x, y in ((17, NORTH_Y - 7), (-17, NORTH_Y - 7), (17, -25), (-17, -25)):
        add("pillar", x, y)
    # ---- outer flanks that carry no dwelling
    for y in (-20, -12, -4, 4):
        add("wall-plain", -31, y, 0, 90, tag="flight outer wall")
        add("wall-plain", -31, y, 1, 90, tag="flight outer wall")
    add("wall-niche", -31, -32, 0, 90)
    add("wall-niche", 31, -32, 0, 270)
    for lv in (0, 1):
        add("wall-window", -31, 32, lv, 90, tag="window to the corridor")
        add("wall-window", 31, 32, lv, 270, tag="window to the corridor")
        add("wall-niche", -31, NORTH_Y, lv, 90, tag="end of the north corridor")
        add("wall-niche", 31, NORTH_Y, lv, 270, tag="end of the north corridor")
    add("banner-navy", -29.7, 22, 1, 90)
    add("wall-lantern", -29.7, 28, 1, 90)
    # ---- dwellings: north (levels 0 and 1), east (0 and 1), west (0 and 1), south (level 0)
    for lv in (0, 1):
        for cx, w, lay in ((-20, 24, L24_C if lv == 0 else L24_B), (0, 16, L16_SIMPLE if lv == 0 else L16_BUNK), (20, 24, L24_D if lv == 0 else L24_A)):
            dwelling(q, lv, cx, NORTH_Y + 16, 0, w, lay, f"dwelling N{lv}{cx:+d}", roof=lv == 1)
        for cy, lay in ((-12, L24_A if lv == 0 else L24_C), (12, L24_D if lv == 0 else L24_A)):
            dwelling(q, lv, 40, cy, 270, 24, lay, f"dwelling E{lv}{cy:+d}", roof=lv == 1)
        dwelling(q, lv, -40, 16, 90, 16, L16_SIMPLE if lv == 0 else L16_BUNK, f"dwelling W{lv}", roof=lv == 1)
    for cx, w, lay in ((-20, 24, L24_D), (0, 16, L16_BUNK), (20, 24, L24_C)):
        dwelling(q, 0, cx, -48, 180, w, lay, f"dwelling S{cx:+d}", roof=True)
    q.pl += _doors(q.pl)
    q.rooms += [("south strip", 0, 0, -31), ("west strip", 0, -24, 16), ("west strip N", 0, -24, 32), ("north strip", 0, 0, NORTH_Y - 1), ("east strip", 0, 24, 0), ("east strip N", 0, 24, 32),
                ("flight foot", 0, -24, -25.5), ("north gallery", 1, 0, NORTH_Y - 1), ("east gallery", 1, 24, 0), ("east gallery N", 1, 24, 32), ("west gallery", 1, -24, 16), ("west gallery N", 1, -24, 32), ("bridge", 1, 0, 16), ("balcony A", 1, 12, -20), ("balcony B", 1, 12, -4)]
    q.extra += cavern_shell()
    return q


def cavern_shell():
    """Rock shell of the cavern: floor, and side walls below z 0 (west, east, south, north, 2 thick, outside the cavern plan, ending under the floor slabs of the rim). Above z 0 the cavern
    is open to the rings on purpose; the south side above the level 1 rim is closed by wall-plain placements, the roof by ceiling tiles of level 1."""
    (x0, y0), (x1, y1), f = CAVERN["lo"], CAVERN["hi"], CAVERN["floor"]
    z1 = -SLAB
    return [B("cavern floor", "rock", x0, x1, y0, y1, f - 2.0, f),
            B("cavern wall W", "rock", x0 - 2, x0, y0 - 2, y1 + 2, f - 2.0, z1), B("cavern wall E", "rock", x1, x1 + 2, y0 - 2, y1 + 2, f - 2.0, z1),
            B("cavern wall S", "rock", x0, x1, y0 - 2, y0, f - 2.0, z1), B("cavern wall N", "rock", x0, x1, y1, y1 + 2, f - 2.0, z1)]


def leaves_of(q):
    """(front placement, hinge x, hinge y, leaf yaw, side, leaf z) for every door-leaf placement."""
    for p in q.pl:
        if p.mod == "door-leaf" and p.front is not None:
            yield p.front, p.x, p.y, p.yaw, (1 if (p.yaw - p.front.yaw) % 360 == 0 else -1), p.z


# ------------------------------------------------------------------ checks
FLOORS = ("floor", "deck")


class World:
    def __init__(self, q, solids=None):
        self.q = q
        self.sol = solids if solids is not None else q.solids()
        self.levels = sorted({round(s.z1 / LEVEL) for s in self.sol if s.kind in FLOORS and abs(s.z1 / LEVEL - round(s.z1 / LEVEL)) < 1e-6})
        self.fl = {n: Idx([s for s in self.sol if s.kind in FLOORS and abs(s.z1 - LEVEL * n) < 1e-6]) for n in self.levels}
        block = ("wall", "pier", "rail", "furn", "deco", "beam", "arch", "foot")
        self.bl = {n: Idx([s for s in self.sol if s.kind in block and not s.removable and s.z0 < LEVEL * n + AVATAR_H - 1e-6 and s.z1 > LEVEL * n + STEP_UP + 1e-6]) for n in self.levels}
        skip = ("floor", "deck", "ceiling", "stair", "rug", "inlay", "vault", "rock")
        self.hang = {n: [s for s in self.sol if s.kind not in skip and not s.removable and LEVEL * n + AVATAR_H <= s.z0 < LEVEL * n + ORC_H] for n in self.levels}
        self.slab = Idx([s for s in self.sol if s.kind in ("ceiling", "floor")])
        self.rail_idx = Idx([s for s in self.sol if s.kind == "rail" and s.box])
        self.land = Idx([s for s in self.sol if s.kind in ("floor", "deck", "ceiling", "rock", "foot", "stair")])
        self.hit = Idx([s for s in self.sol if s.kind in ("wall", "pier", "foot", "rail", "floor", "deck", "ceiling", "rock", "stair") and not s.removable])
        self.stairs = [s for s in self.sol if s.kind == "stair"]
        self._ok, self._st = {}, {}
        self.lk, self.flights, self.flight_err = {}, [], []
        for p in q.pl:
            if p.mod != "stairs-flight":
                continue
            err = walk_flight(self, p)
            self.flight_err += err
            n0, a, b = round(p.z / LEVEL), p.world(0, -17.0), p.world(0, 17.0)
            self.flights.append((n0, a, n0 + 1, b))
            if not err:
                ka, kb = (n0, round(a[0] / STEP), round(a[1] / STEP)), (n0 + 1, round(b[0] / STEP), round(b[1] / STEP))
                self.lk.setdefault(ka, []).append(kb)
                self.lk.setdefault(kb, []).append(ka)

    def standable(self, n, i, j):
        k = (n, i, j)
        if k not in self._st:
            x, y = i * STEP, j * STEP
            idx = self.fl.get(n)
            self._st[k] = bool(idx) and any(dist_s(s, x, y) < 1e-6 for s in idx.near(x, x, y, y))
        return self._st[k]

    def ok(self, n, i, j):
        k = (n, i, j)
        if k not in self._ok:
            x, y, r = i * STEP, j * STEP, AVATAR_R
            self._ok[k] = self.standable(n, i, j) and not any(dist_s(s, x, y) < r - 1e-6 for s in self.bl[n].near(x - r, x + r, y - r, y + r))
        return self._ok[k]

    def explore(self, start):
        n0, x, y = start
        seen, todo = set(), [(n0, round(x / STEP), round(y / STEP))]
        while todo:
            c = todo.pop()
            if c in seen or not self.ok(*c):
                continue
            seen.add(c)
            n, i, j = c
            todo += [(n, i + 1, j), (n, i - 1, j), (n, i, j + 1), (n, i, j - 1)]
            todo += self.lk.get(c, [])
        return seen

    def has_roof(self, n, x, y):
        """A slab (upper floor or ceiling tile) with its underside at 16 n + 15.5 over the point, or one level higher (open shaft)."""
        for m in (n, n + 1):
            for s in self.slab.near(x, x, y, y):
                if s.lo[0] - 1e-6 <= x <= s.hi[0] + 1e-6 and s.lo[1] - 1e-6 <= y <= s.hi[1] + 1e-6 and abs(s.z0 - (LEVEL * m + CLEAR)) < 1e-6:
                    return True
        return False

    def stair_at(self, n, x, y):
        """Surface height of a flight at the point, relative to the level n (None if no flight there)."""
        for s in self.stairs:
            if dist_s(s, x, y) < 1e-6:
                return s.top_at(x, y) - LEVEL * n
        return None


def in_cavern(cav, x, y):
    return cav["lo"][0] - 1e-6 <= x <= cav["hi"][0] + 1e-6 and cav["lo"][1] - 1e-6 <= y <= cav["hi"][1] + 1e-6


def walk_flight(W, p):
    """Walk the real flight step by step (0.5 studs) from the foot floor to the top floor along three lanes: the collider must exist, the surface must be continuous
    (no step above 1), nothing may block the lanes up to the tallest race plus margin, and both sides must carry a wall or a rail at least 3 high over the whole run."""
    e, run, rise = [], STAIR["run"], STAIR["rise"]
    mine = [s for s in W.sol if s.kind == "stair" and s.owner is p]
    n0 = round(p.z / LEVEL)
    if not mine:
        return [f"no flight collider at ({p.x:g}, {p.y:g})"]
    f = mine[0]
    fx, fy = p.world(0, -17.0)
    tx, ty = p.world(0, 17.0)
    if not W.standable(n0, round(fx / STEP), round(fy / STEP)):
        e.append(f"flight foot at ({fx:g}, {fy:g}) has no floor of level {n0}")
    if not W.standable(n0 + 1, round(tx / STEP), round(ty / STEP)):
        e.append(f"flight top at ({tx:g}, {ty:g}) has no floor of level {n0 + 1}")
    prev = p.z
    for k in range(-2, int(run / STEP) + 3):
        ly = -run / 2 + k * STEP
        wx, wy = p.world(0, ly)
        z = f.top_at(wx, wy) if dist_s(f, wx, wy) < 1e-6 else (p.z if ly < 0 else p.z + rise)
        if abs(z - prev) > STEP_UP + 1e-6:
            e.append(f"flight step of {abs(z - prev):g} at y {ly:+.1f}")
            break
        prev = z
        for lx in (-4.0, 0.0, 4.0):
            px, py = p.world(lx, ly)
            for s in W.sol:
                if s.kind in ("floor", "deck", "stair", "rug", "inlay", "vault", "rock", "doorbody") or s.removable or s.owner is p:
                    continue
                if s.z1 > z + STEP_UP and s.z0 < z + ORC_H + HEAD_MARGIN and s.lo[0] - 2 < px < s.hi[0] + 2 and s.lo[1] - 2 < py < s.hi[1] + 2 and dist_s(s, px, py) < AVATAR_R:
                    e.append(f"flight blocked by {s.owner.mod} {s.name} at y {ly:+.1f} (step z {z:.1f})")
                    return e
    for sg in (-1, 1):
        for k in range(0, int(run) + 1):
            ly = -run / 2 + k
            px, py = p.world(sg * (STAIR["w"] / 2 - 0.25), ly)
            z = f.top_at(*p.world(0, ly))
            ok = any(s.kind in ("wall", "rail", "pier") and not s.removable and dist_s(s, px, py) < 0.3 and s.top_at(px, py) >= z + RAIL_MIN - 1e-6 for s in W.sol if s.lo[0] - 1 < px < s.hi[0] + 1 and s.lo[1] - 1 < py < s.hi[1] + 1)
            if not ok:
                e.append(f"flight side open: no wall or rail of 3 at the {'left' if sg < 0 else 'right'} side at y {ly:+.0f} of the flight at ({p.x:g}, {p.y:g})")
                break
    return e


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
    if len(set(ids())) != len(ids()) or len(ids()) != 32:
        e.append(f"{len(ids())} ids, expected 32 distinct")
    if len(STRUCT) != 22 or len(FURNI) != 10:
        e.append(f"{len(STRUCT)} structure modules and {len(FURNI)} furniture pieces, expected 22 and 10")
    for k, m in MODS.items():
        if max(m.size) >= MAX_DIM + 1e-6:
            e.append(f"{k}: size {m.size}")
        if k in FURNI and any(s.lo[2] < -1e-6 for s in m.solids):
            e.append(f"{k}: a solid is below the floor")
        if k in FURNI and m.search and not m.search.get("front_only"):
            e.append(f"{k}: searchable furniture must be searched from the front only")
        for s in m.solids:
            if s.kind == "rail" and s.height() < RAIL_MIN - 1e-6:
                e.append(f"{k}: rail {s.name} is {s.height():g} high, minimum {RAIL_MIN:g}")
            if s.kind == "inlay" and (s.z1 - s.z0 > 0.2 or s.z0 < 0):
                e.append(f"{k}: inlay {s.name} is not a thin inlay")
    for k, w in (("front-simple", 16), ("front-wide", 24)):
        ms = {s.name: s for s in MODS[k].solids}
        gap = ms["frame R"].lo[0] - ms["frame L"].hi[0]
        head = [s for s in MODS[k].solids if s.name.startswith(("corbel", "lintel"))]
        if abs(gap - DOOR_W) > 1e-6 or min(s.z0 for s in head) < DOOR_H - 1e-6 or max(s.z1 for s in head) > CLEAR + 1e-6:
            e.append(f"{k}: doorway {gap:g} wide or head outside {DOOR_H:g}..{CLEAR:g}")
        if abs(ms["jamb mass R"].hi[0] - JAMB_R - (w / 2 - JAMB_R)) > 1e-6 or (k == "front-wide" and abs(ms["jamb mass R"].hi[0] - JAMB_R - 7.5) > 1e-6):
            e.append(f"{k}: jambs are not {(w - DOOR_W) / 2:g} wide")
        if ms["frame R"].hi[0] - ms["frame R"].lo[0] < 0.5 or POCKET - JAMB_R < LEAF_T + 0.05:
            e.append(f"{k}: recess pocket too shallow for an opened leaf")
    if "window" not in MODS["front-wide"].tags or "window" in MODS["front-simple"].tags:
        e.append("only the 24 wide front carries a window slit")
    fl_ = MODS["stairs-flight"].solids[0]
    if (fl_.hi[1] - fl_.lo[1], fl_.hi[2], fl_.hi[0] - fl_.lo[0]) != (STAIR["run"], STAIR["rise"], STAIR["w"]):
        e.append("stairs-flight does not rise 16 over 32 at width 16")
    # the bridge is the existing viaduct span: deck 13.5 clear between the parapets, feet 3 x 15 x 12.7, arch wedges, deck top at level 1
    bs = {s.name: s for s in MODS["viaduct-span"].solids}
    pf, pr, dk = bs.get("parapet front"), bs.get("parapet rear"), bs.get("deck")
    if not (pf and pr and dk) or abs((pr.lo[1] - pf.hi[1]) - 13.5) > 1e-6 or abs(dk.z1 - LEVEL) > 1e-6:
        e.append("viaduct span: deck is not 13.5 clear between its parapets or its top is not level 1")
    for nm in ("left foot", "right foot"):
        if nm not in bs or any(abs(a - b) > 1e-6 for a, b in zip((bs[nm].hi[0] - bs[nm].lo[0], bs[nm].hi[1] - bs[nm].lo[1], bs[nm].hi[2]), (3.0, 15.0, 12.7))):
            e.append(f"viaduct span: {nm} is not 3 x 15 x 12.7")
    for s in MODS["gallery-railing-high"].solids:
        if s.height() < HIGH_RAIL - 1e-6:
            e.append(f"gallery-railing-high: {s.height():g} high, a high rail needs {HIGH_RAIL:g} (the elf jump was measured at {ELF_JUMP:g})")
    if abs(arc_alt(0.0, JUMP_REACH)) > 0.01 or abs(arc_alt(0.0, JUMP_REACH_16) + 16.0) > 2.0 or arc_alt(0.0, JUMP_LEAD) < RAIL_H:
        e.append("jump arc model: not back at take-off height after 18 studs, not about 16 lower at 24, or lower than a low rail at its start")
    if FALL_DEATH != 64.0 or CAVERN["floor"] > -(FALL_DEATH + 16.0 + 16.0):
        e.append("fall death of the elf is 64 studs; the cavern floor must lie more than 64 under level 0 and under the level 1 rim")
    if sum(1 for s in MODS["viaduct-span"].solids if s.kind == "arch") != 6 or any(s.rh is not None and s.rh < RAIL_MIN for s in bs.values()):
        e.append("viaduct span: expected six arch wedges and parapets of at least 3")
    return list(dict.fromkeys(e))


def check_solids(sol):
    """Grid contracts of every world solid."""
    e = []
    for s in sol:
        mod = getattr(s.owner, "mod", "extra")
        tag = f"{mod} {s.name}"
        free = s.name.startswith(DOOR_PARTS)
        if s.kind == "floor":
            if abs(s.z1 % LEVEL) > 1e-6 and abs(s.z1 % LEVEL - LEVEL) > 1e-6:
                e.append(f"floor {tag}: top z {s.z1:g} is not on the 16 n grid")
            elif abs(s.z1 - s.z0 - SLAB) > 1e-6:
                e.append(f"floor {tag}: slab is {s.z1 - s.z0:g} thick, expected {SLAB:g}")
        elif s.kind == "ceiling":
            if abs((s.z0 % LEVEL) - CLEAR) > 1e-6:
                e.append(f"ceiling {tag}: underside z {s.z0:g} is not 15.5 above its level")
        elif s.kind in ("wall", "pier") and not free:
            if abs(s.z0 % LEVEL) > 1e-6 and abs(s.z0 % LEVEL - LEVEL) > 1e-6 or abs((s.z1 % LEVEL) - CLEAR) > 1e-6:
                e.append(f"wall {tag}: z span {s.z0:g}..{s.z1:g} is not 16 n .. 16 n + 15.5")
            for ax in (0, 1):
                ext = s.hi[ax] - s.lo[ax]
                if ext <= WALL_T + 1e-6 and math.floor(s.lo[ax] / GRID + 1e-9) != math.floor((s.hi[ax] - 1e-6) / GRID):
                    e.append(f"wall {tag} straddles an 8 grid line on axis {'xy'[ax]} ({s.lo[ax]:g}..{s.hi[ax]:g})")
            if s.name.startswith("wall") and max(s.hi[0] - s.lo[0], s.hi[1] - s.lo[1]) >= GRID - 1e-6:
                ax = 0 if s.hi[0] - s.lo[0] >= s.hi[1] - s.lo[1] else 1
                if abs(s.lo[ax] / GRID - round(s.lo[ax] / GRID)) > 1e-6:
                    e.append(f"wall {tag}: long edge starts at {s.lo[ax]:g}, off the 8 grid")
        elif s.kind == "rail" and s.height() < RAIL_MIN - 1e-6:
            e.append(f"too-low rail {tag}: {s.height():g} high, minimum {RAIL_MIN:g}")
    return e


def check_dwellings(q):
    e = []
    for p in q.pl:
        if p.mod not in ("room-16x16", "room-24x16"):
            continue
        want = "front-wide" if p.mod == "room-24x16" else "front-simple"
        fx, fy = p.world(0, -9.0)
        fr = [f for f in q.pl if f.mod in FRONTS and abs(f.x - fx) < 0.01 and abs(f.y - fy) < 0.01 and f.yaw % 360 == p.yaw % 360 and f.level == p.level]
        if not fr:
            e.append(f"{p.tag} (level {p.level}) has no front")
        elif fr[0].mod != want:
            e.append(f"{p.tag} has the front {fr[0].mod}, expected {want}")
        else:
            if sum(1 for d in q.pl if d.mod == "door-leaf" and d.front is fr[0]) != 2:
                e.append(f"{p.tag} has no door leaves (two per front)")
            elif sum(1 for d in q.pl if d.mod == "door-leaf" and d.front is fr[0]) != 2:
                e.append(f"{p.tag}: wrong door leaf count")
    return e


def front_access(W, cells, p):
    """Searchable furniture needs a reachable standing cell IN FRONT of it: in the front half plane 1.25..3 from its face, within its width plus 0.5, with an unobstructed line."""
    m = MODS[p.mod]
    w, d = m.size[0], m.size[1]
    fxw, fyw = p.world(0, -d / 2)
    ux, uy = _rot(0, -1, p.yaw)
    tx, ty = -uy, ux
    i0, j0 = round(fxw / STEP), round(fyw / STEP)
    rng = int((3.0 + w / 2 + 1.0) / STEP)
    own = {id(s) for s in W.sol if s.owner is p}
    for i in range(i0 - rng, i0 + rng + 1):
        for j in range(j0 - rng, j0 + rng + 1):
            if (p.level, i, j) not in cells:
                continue
            x, y = i * STEP, j * STEP
            fwd, lat = (x - fxw) * ux + (y - fyw) * uy, (x - fxw) * tx + (y - fyw) * ty
            if not (AVATAR_R - 0.01 <= fwd <= 3.0 and abs(lat) <= w / 2 + 0.5):
                continue
            clear = True
            for k in range(0, 9):
                sx, sy = x + (fxw - x) * k / 8, y + (fyw - y) * k / 8
                for s in W.bl[p.level].near(sx, sx, sy, sy):
                    if id(s) not in own and dist_s(s, sx, sy) < 0.05:
                        clear = False
            if clear:
                return True
    return False


def arc_alt(z0, d):
    """Altitude of the elf's jump arc d studs after take-off: a parabola of height ELF_JUMP whose take-off lies JUMP_LEAD (3) before the rail face, back at take-off height after JUMP_REACH (18) and
    16 lower at about 24.7 (contract-checked against 24), so a longer flight means a deeper landing. Measured from the far face of the rail."""
    t = (d + JUMP_LEAD) / (JUMP_REACH + JUMP_LEAD)
    return z0 + ELF_JUMP * 4.0 * t * (1.0 - t)


def landing_surfaces(W, x, y):
    """Every surface top at the point, each a landing height of its own (floors, bridge deck, ceiling tops, rock, bridge feet, stairs), highest first."""
    out = []
    for s in W.land.near(x, x, y, y):
        if dist_s(s, x, y) < 1e-6:
            out.append((s.top_at(x, y) if s.top2 is not None else s.z1, s))
    return sorted(out, key=lambda t: -t[0])


def hits_side(W, qx, qy, a):
    """The arc, at altitude a, runs into the side of a solid at the point: its bottom is under the arc and its top more than a step above it (walls, piers, rails of any height, bridge feet,
    flights, rock, slabs above). A rail of HIGH_RAIL or more therefore stops every arc, a rail of 9 does not (the elf peak is 9.59)."""
    for b in W.hit.near(qx, qx, qy, qy):
        if b.z0 < a + 0.01 and dist_s(b, qx, qy) < 1e-6 and (b.top_at(qx, qy) if b.top2 is not None else b.z1) > a + (STEP_UP if b.kind in ("floor", "deck", "stair") else 0.0) + 1e-6:
            return True
    return False


def classify_landing(W, cells, kill, z0, qx, qy, top, s):
    """None if the landing is acceptable (a reachable walkable surface of the take-off level or higher, a flight, or the recorded kill zone), else the reason."""
    if s.kind == "stair":
        return None
    if kill is not None and s.kind == "rock" and in_cavern(dict(lo=kill["lo"][:2], hi=kill["hi"][:2]), qx, qy) and top <= kill["lo"][2] + 2.1:
        return None
    if s.kind in FLOORS:
        m = round(top / LEVEL)
        if abs(top - LEVEL * m) < 1e-6 and near(cells, m, qx, qy, 2.0):
            return None if top >= z0 - STEP_UP - 1e-6 else f"a lower terrace (floor z {top:g})"
        return f"a walkable surface that cannot be reached on foot ({s.kind} {s.owner.mod}, z {top:g})"
    return f"{s.kind} {s.owner.mod} {s.name} at z {top:g}, which is no walkable floor"


def jump_checks(W, cells, kill):
    """Every low rail (under HIGH_RAIL) next to a reachable cell: from the far face of the rail an elf jumps in HEADINGS directions (diagonals included) that lead away from the rail.
    The arc (arc_alt, 0.5 steps, up to REACH_CAP) stops at the side of any solid that rises more than a step above it (walls, rails of 11 or more, feet, flights, rock) and then falls straight
    down from its previous point; it lands on the highest surface top at or under it (floor, bridge deck, ceiling top, rock, foot, flight: every height on its own, so a roof over the same x/y
    or a floor hidden below another is judged separately). Allowed landings: a reachable walkable surface at the take-off height or higher, a flight, or the cavern floor of the kill zone."""
    e, seen = [], set()
    for (n, i, j) in cells:
        x, y, z0 = i * STEP, j * STEP, LEVEL * n
        for s in W.rail_idx.near(x - 2.2, x + 2.2, y - 2.2, y + 2.2):
            if dist_s(s, x, y) > AVATAR_R + 0.6 or s.z1 - z0 >= HIGH_RAIL - 1e-6 or s.z1 - z0 <= 0 or s.z0 > z0 + 1.0 + 1e-6 and n != round(s.z0 / LEVEL):
                continue
            px, py = min(max(x, s.lo[0]), s.hi[0]), min(max(y, s.lo[1]), s.hi[1])
            dx, dy = px - x, py - y
            nx, ny = (1 if dx > 0 else -1, 0) if abs(dx) >= abs(dy) else (0, 1 if dy > 0 else -1)
            px, py = (s.hi[0] if nx > 0 else s.lo[0], py) if nx else (px, s.hi[1] if ny > 0 else s.lo[1])   # take-off over the far face of the rail
            for h in range(HEADINGS):
                hx, hy = math.cos(2 * math.pi * h / HEADINGS), math.sin(2 * math.pi * h / HEADINGS)
                if hx * nx + hy * ny < 0.2:
                    continue
                key = (n, id(s), round(px / 2), round(py / 2), h)
                if key in seen:
                    continue
                seen.add(key)
                qx, qy, a, land = px, py, z0, None
                for k in range(1, int(REACH_CAP / 0.5) + 1):
                    d = k * 0.5
                    cx, cy, ca = px + hx * d, py + hy * d, arc_alt(z0, d)
                    if hits_side(W, cx, cy, max(ca, a) if ca <= a else a):
                        break
                    cand = [(t, f) for t, f in landing_surfaces(W, cx, cy) if ca - 1e-6 <= t <= a + 1e-6 and d > JUMP_REACH / 2]
                    qx, qy, a = cx, cy, ca
                    if cand:
                        land = cand[0]
                        break
                else:
                    pass
                if land is None:   # blocked or out of reach: it falls straight down from the last free point
                    cand = landing_surfaces(W, qx, qy)
                    cand = [(t, f) for t, f in cand if t <= a + STEP_UP + 1e-6]
                    land = cand[0] if cand else None
                why = "nothing (no floor, not recorded as kill zone)" if land is None else classify_landing(W, cells, kill, z0, qx, qy, land[0], land[1])
                if why is not None:
                    e.append(f"jump over the low rail {s.owner.mod} {s.name} at ({px:g}, {py:g}) level {n}, heading {h * 360 // HEADINGS} degrees, lands on {why} at ({qx:.1f}, {qy:.1f}): use a wall or a high rail")
    return e


def check_bridge(W, cells):
    """The bridge stands free over the chasm: its north side keeps a gap of at least 8 studs to the north gallery, both ends meet a gallery of level 1 at deck height."""
    e = []
    for p in W.q.pl:
        if p.mod != "viaduct-span":
            continue
        sol = [s for s in W.sol if s.owner is p and s.kind in ("deck", "rail")]
        by0, by1 = min(s.lo[1] for s in sol), max(s.hi[1] for s in sol)
        bx0, bx1 = min(s.lo[0] for s in sol), max(s.hi[0] for s in sol)
        north = [f.lo[1] for f in W.sol if f.kind in FLOORS and f.owner is not p and abs(f.z1 - p.z - LEVEL) < 1e-6 and f.lo[1] >= by1 - 1e-6 and f.hi[0] > bx0 + 0.5 and f.lo[0] < bx1 - 0.5]
        if not north or min(north) - by1 < 8.0 - 1e-6:
            e.append(f"bridge not free: its north side ends at y {by1:g}, the next level 1 floor to the north starts at y {min(north) if north else 'none'} (needs a gap of 8)")
        for sg, nm in ((-1, "west"), (1, "east")):
            ex = sg * (bx1 if sg > 0 else -bx0)
            cy = (by0 + by1) / 2
            if not (near(cells, 1, ex + sg * 1.5, cy, 0.3) and near(cells, 1, ex - sg * 1.5, cy, 0.3)):
                e.append(f"bridge end {nm} is not connected: no walkable cell on both sides of the {nm} end at x {ex:g}")
    return e


SEAL = ("wall", "pier", "floor", "deck", "ceiling", "vault", "rock", "foot", "arch", "stair", "beam")


def check_shell(W, cells):
    """No void is visible from any walkable cell: the air of the model (2 stud voxels, a voxel that touches a wall, floor, ceiling, rock, foot, arch or stair is solid; rails, furniture and
    closed doors are air or ignored) reached from every reachable cell must stay inside the shell. A gap smaller than 2 studs is not seen."""
    V = 2.0
    solid = set()
    lo, hi = [1e9] * 3, [-1e9] * 3
    for s in W.sol:
        if s.kind not in SEAL:
            continue
        for a in range(3):
            lo[a], hi[a] = min(lo[a], s.lo[a]), max(hi[a], s.hi[a])
        for ix in range(math.floor(s.lo[0] / V), math.floor((s.hi[0] - 1e-6) / V) + 1):
            for iy in range(math.floor(s.lo[1] / V), math.floor((s.hi[1] - 1e-6) / V) + 1):
                for iz in range(math.floor(s.lo[2] / V), math.floor((s.hi[2] - 1e-6) / V) + 1):
                    solid.add((ix, iy, iz))
    mn = tuple(math.floor(lo[a] / V) - 1 for a in range(3))
    mx = tuple(math.floor(hi[a] / V) + 1 for a in range(3))
    seen, todo = set(), []
    for (n, i, j) in cells:
        if i % 4 == 0 and j % 4 == 0:
            todo.append((math.floor(i * STEP / V), math.floor(j * STEP / V), math.floor((LEVEL * n + 1.0) / V)))
    for c in todo:
        if c in solid:
            continue
    start = [c for c in todo if c not in solid]
    stack = start[:]
    while stack:
        c = stack.pop()
        if c in seen or c in solid:
            continue
        seen.add(c)
        for a in range(3):
            for d in (-1, 1):
                nb = list(c)
                nb[a] += d
                nb = tuple(nb)
                if nb in seen or nb in solid:
                    continue
                if nb[a] < mn[a] or nb[a] > mx[a]:
                    return [f"void visible: the air of the walkable space is open to the outside near ({c[0] * V:g}, {c[1] * V:g}, {c[2] * V:g}); the shell has a hole ({len(seen)} air voxels reached)"]
                stack.append(nb)
    return []


def check_quarter(q, solids=None, deep=False):
    """deep adds the airtight shell check (slow: a voxel flood); selftest cases run it only where they break the shell."""
    e = []
    bad = e.append
    for p in q.pl:
        if p.mod not in MODS:
            bad(f"unknown module {p.mod}")
    keys = {}
    for p in q.pl:
        k = (p.mod, round(p.x, 3), round(p.y, 3), round(p.z, 3), p.yaw % 360)
        if k in keys:
            bad(f"duplicate placement of {p.mod} at ({p.x:g}, {p.y:g}) level {p.level}")
        keys[k] = p
    W = World(q, solids)
    sol = W.sol
    for t in check_solids(sol):
        bad(t)
    for t in check_dwellings(q):
        bad(t)
    # slabs (floors and ceiling tiles) must not overlap each other: a ceiling over an upper floor would be coplanar with it
    slabs = [s for s in sol if s.kind in ("floor", "ceiling")]
    sidx, seen = Idx(slabs), set()
    for a in slabs:
        for b in sidx.near(a.lo[0], a.hi[0], a.lo[1], a.hi[1]):
            if b is a or (id(b), id(a)) in seen:
                continue
            seen.add((id(a), id(b)))
            if overlap3(a, b, 0.05):
                bad(f"slabs overlap: {a.owner.mod} {a.name} and {b.owner.mod} {b.name} at ({a.owner.x:g}, {a.owner.y:g}) z {a.z0:g}")
    # inlays lie on a floor
    for s in sol:
        if s.kind == "inlay":
            cx, cy = (s.lo[0] + s.hi[0]) / 2, (s.lo[1] + s.hi[1]) / 2
            if not any(dist_s(f, cx, cy) < 1e-6 for f in sol if f.kind == "floor" and abs(f.z1 - s.z0) < 1e-6):
                bad(f"inlay {s.owner.mod} at ({cx:g}, {cy:g}) lies on no floor")
    # kill zone: recorded, covers the whole cavern plan, deep enough to kill, no walkable floor inside it
    kz = q.kill
    if kz is None:
        bad("missing kill zone: the cavern has no recorded kill-zone volume")
    else:
        cav = q.cavern
        if not (kz["lo"][0] <= cav["lo"][0] and kz["lo"][1] <= cav["lo"][1] and kz["hi"][0] >= cav["hi"][0] and kz["hi"][1] >= cav["hi"][1]):
            bad("kill zone does not cover the cavern plan")
        low = min([s.z1 for s in sol if s.kind in FLOORS] or [0.0])
        if low - kz["lo"][2] < FALL_DEATH + 1e-6 or cav["floor"] > low - FALL_DEATH:
            bad(f"kill zone depth: cavern floor {kz['lo'][2]:g} is only {low - kz['lo'][2]:g} below the lowest walkable surface, death needs more than {FALL_DEATH:g}")
        for f in sol:
            if f.kind in FLOORS and f.lo[0] < kz["hi"][0] and f.hi[0] > kz["lo"][0] and f.lo[1] < kz["hi"][1] and f.hi[1] > kz["lo"][1] and kz["lo"][2] <= f.z1 <= kz["hi"][2]:
                if f.lo[0] >= kz["lo"][0] and f.hi[0] <= kz["hi"][0] and f.lo[1] >= kz["lo"][1] and f.hi[1] <= kz["hi"][1]:
                    bad(f"walkable floor {f.owner.mod} {f.name} stands inside the kill zone")
    # bridge feet must not stand on a terrace
    for ft in [s for s in sol if s.kind == "foot"]:
        for f in sol:
            if f.kind in FLOORS and ft.z0 - 0.6 <= f.z1 < ft.z1 and sat(ft.plan(), f.plan(), 0.05):
                bad(f"bridge foot at ({ft.lo[0]:g}..{ft.hi[0]:g}, {ft.lo[1]:g}..{ft.hi[1]:g}) stands on the terrace {f.owner.mod} {f.name}")
    # furniture: no overlap with each other or with structure
    fs = [s for s in sol if s.kind == "furn"]
    st = Idx([s for s in sol if s.kind in ("wall", "pier", "rail", "stair", "furn", "beam", "arch", "foot")])
    seen = set()
    for a in fs:
        for b in st.near(a.lo[0], a.hi[0], a.lo[1], a.hi[1]):
            if b is a or (id(b), id(a)) in seen:
                continue
            seen.add((id(a), id(b)))
            if overlap3(a, b, 0.05):
                bad(f"{a.owner.mod} at ({a.owner.x:g}, {a.owner.y:g}) overlaps {b.owner.mod} {b.name}")
    # doorways and leaf sweeps, opened leaves must keep 9 clear
    blockers = Idx([s for s in sol if s.kind not in ("floor", "deck", "ceiling", "rug", "stair", "inlay", "vault", "rock") and not s.removable])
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
        c, sn = round(math.cos(math.radians(p.yaw))), round(math.sin(math.radians(p.yaw)))
        lxs = [abs((vx - p.x) * c + (vy - p.y) * sn) for vx, vy in leaf_poly(hx, hy, yaw, side, 90)]
        if 2 * min(lxs) < DOOR_W - 0.01:
            bad(f"{p.tag}: opened leaf narrows the doorway to {2 * min(lxs):g} (needs {DOOR_W:g} clear)")
    # windows face a corridor or the cavern, never a void
    for p in q.pl:
        if p.mod in ("front-wide", "wall-window", "arcade"):
            wx, wy = p.world(0, -3.0)
            if not W.standable(p.level, round(wx / STEP), round(wy / STEP)) and not in_cavern(q.cavern, wx, wy):
                bad(f"window {p.mod} at ({p.x:g}, {p.y:g}) level {p.level} faces void at ({wx:g}, {wy:g})")
    # real stair flights (walked step by step in the World), reachability including the level change
    for t in W.flight_err:
        bad(t)
    cells = W.explore(q.start)
    if not cells:
        bad("the start cell is blocked")
    for a, pa, b, pb in W.flights:
        if not near(cells, a, pa[0], pa[1], 0.1):
            bad(f"stair foot cannot be reached at ({pa[0]:g}, {pa[1]:g}) level {a}")
        elif not near(cells, b, pb[0], pb[1], 0.1):
            bad(f"stair top cannot be reached from the foot at ({pb[0]:g}, {pb[1]:g}) level {b}")
    for nm, n, x, y in q.rooms:
        if not near(cells, n, x, y, 2.0):
            bad(f"room {nm} (level {n}) cannot be reached from the start")
    # fall edges: a reachable cell next to a cell without floor, except the mouth of a flight (surface within 1 of the level, or a flight rising above the cell)
    edges = []
    for (n, i, j) in cells:
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if W.standable(n, i + di, j + dj):
                continue
            nx, ny = (i + di) * STEP, (j + dj) * STEP
            zs = W.stair_at(n, nx, ny)
            if zs is not None and zs >= -STEP_UP:
                continue
            edges.append((n, i * STEP, j * STEP))
    if edges:
        n, x, y = edges[0]
        bad(f"fall edge: walkable ground ends at ({x:g}, {y:g}) level {n} with no wall or rail ({len(edges)} cells)")
    for t in jump_checks(W, cells, kz)[:6]:
        bad(t)
    for t in check_bridge(W, cells):
        bad(t)
    if deep:
        for t in check_shell(W, cells):
            bad(t)
    # roof over every walkable cell outside the cavern plan (every 2 studs), head room
    miss = [(n, i * STEP, j * STEP) for (n, i, j) in cells if i % 4 == 0 and j % 4 == 0 and not in_cavern(q.cavern, i * STEP, j * STEP) and not W.has_roof(n, i * STEP, j * STEP)]
    if miss:
        bad(f"no ceiling over ({miss[0][1]:g}, {miss[0][2]:g}) level {miss[0][0]} ({len(miss)} samples)")
    for (n, i, j) in cells:
        if i % 2 or j % 2:
            continue
        x, y = i * STEP, j * STEP
        hit = next((s for s in W.hang[n] if dist_s(s, x, y) < AVATAR_R), None)
        if hit:
            bad(f"headroom: {hit.owner.mod} {hit.name} hangs at z {hit.z0:g} over a walkable cell ({x:g}, {y:g}) level {n}")
            break
    # searchable furniture: a reachable standing cell in front, in the front half plane, with a clear line
    for p in q.furniture():
        if MODS[p.mod].search and not front_access(W, cells, p):
            bad(f"{p.mod} at ({p.x:g}, {p.y:g}) level {p.level} has no free standing cell in front of it")
    return e


def check(q=None):
    return check_module_contracts() + check_quarter(q or quarter(), deep=True)


# ------------------------------------------------------------------ plans (ASCII)
LETTERS = {"bed": "B", "bunk-bed": "K", "table": "T", "chair": "c", "cupboard": "U", "shelf": "F", "chest": "C", "storage-rack": "R", "oven": "O", "rug": ","}


def ascii_plan(q, level):
    """One character per stud, north at the top. ~ cavern (abyss, kill zone below), # wall, + pillar, | rail, . floor, = bridge deck, S flight, d door leaf hinge, N banner, L lantern, letters furniture."""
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
    for ix in range(W):
        for iy in range(D):
            if in_cavern(q.cavern, ix + ox + 0.5, iy + oy + 0.5):
                g[iy][ix] = "~"
    for kind in ["floor", "deck", "rug", "stair", "wall", "pier", "rail", "foot", "furn", "deco"]:
        for s in sol:
            if s.kind != kind or s.removable:
                continue
            if kind in ("floor", "deck"):
                if abs(s.z1 - z0) < 1e-6:
                    paint(s, "." if kind == "floor" else "=")
            elif kind == "rug":
                if abs(s.z0 - z0) < 1e-6:
                    paint(s, ",")
            elif kind == "stair":
                if s.z0 < z0 + LEVEL and s.z1 > z0 + 0.1:
                    paint(s, "S")
            elif s.z0 < z0 + AVATAR_H - 1e-6 and s.z1 > z0 + 1.0 + 1e-6 or (kind == "deco" and z0 <= s.z0 < z0 + CLEAR):
                if kind == "furn":
                    ch = LETTERS.get(s.owner.mod, "?")
                elif kind == "deco":
                    ch = "N" if s.owner.mod == "banner-navy" else "L"
                else:
                    ch = {"wall": "#", "pier": "+", "rail": "|", "foot": "="}[kind]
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
        return check_quarter(q, r if isinstance(r, list) and r and isinstance(r[0], Solid) else None)

    def drop(q, mod, pred=lambda p: True):
        q.pl = [p for p in q.pl if not (p.mod == mod and pred(p))]

    def add(q, *pls):
        q.pl += list(pls)

    def extra(q, *s):
        return q.solids() + list(s)

    def at(p, x, y, lv=None):
        return abs(p.x - x) < 0.01 and abs(p.y - y) < 0.01 and (lv is None or p.level == lv)

    def walled_up(q):
        for m in ("front-simple", "door-leaf"):
            drop(q, m, lambda p: abs(p.x - 0) < 6 and abs(p.y + 39) < 2 and p.level == 0)
        add(q, Pl("wall-plain", -4, -39, 0, 180), Pl("wall-plain", 4, -39, 0, 180))

    def balcony_rail(q, h):
        """The balcony south rail is lower (4.2 or 9) and the closure wall behind it is missing: arcs land on the passage roof and on the south strip."""
        drop(q, "gallery-railing-high")
        drop(q, "wall-plain", lambda p: abs(p.y + 25) < 0.01 and p.level == 1 and p.x > 0)
        return q.solids() + [B("rail 9", "rail", 8, 16, -24.0, -23.5, LEVEL, LEVEL + h)]

    def no_flight_collider(q):
        return [s for s in q.solids() if s.kind != "stair"]

    def open_sides(q):
        drop(q, "wall-plain", lambda p: abs(p.x + 31) < 0.01 and -24 < p.y < 8)
        return [s for s in q.solids() if not (s.kind == "rail" and s.owner.mod == "stairs-flight")]

    def narrow_hinge(q):
        for p in q.pl:
            if p.mod == "door-leaf" and abs(p.x - 15.25) < 0.01 and abs(p.y - 55) < 0.01:
                p.x += 0.61

    def small_zone(q):
        q.cavern = dict(lo=(-16.0, -24.0), hi=(0.0, 24.0), floor=CAVERN["floor"])
        q.kill = dict(q.kill, lo=(-16.0, -24.0, CAVERN["floor"]), hi=(0.0, 24.0, KILL_TOP))

    def shallow(q):
        q.cavern = dict(q.cavern, floor=-64.0)
        q.kill = dict(q.kill, lo=(CAVERN["lo"][0], CAVERN["lo"][1], -64.0))

    def north_low_rails(q):
        for x in (-8, 8):
            drop(q, "arcade", lambda p: abs(p.y - 41) < 0.01 and p.level == 0 and abs(p.x - x) < 0.01)
        for x in (-12, -4, 4, 12):
            add(q, Pl("gallery-railing", x, 40.25, 0, 0, 0))

    def hidden_terrace(q):
        return q.solids() + [B("hidden terrace", "floor", -12, -4, -16, -8, -16.5, -16.0)]

    def link_gallery(q):
        return q.solids() + [B("link", "floor", -8, 8, 24.5, 40, 15.5, 16.0)]

    def deep(fn):
        q = quarter()
        r = fn(q)
        return check_quarter(q, r if isinstance(r, list) and r and isinstance(r[0], Solid) else None, deep=True)

    def narrow_cover(q):
        q.kill = dict(q.kill, hi=(0.0, 24.0, KILL_TOP))

    def no_zone(q):
        q.kill = None

    return [
        ("south rim wall removed", run(lambda q: drop(q, "arcade", lambda p: at(p, 8, -25, 0))), "fall edge"),
        ("balcony side rail removed", run(lambda q: drop(q, "gallery-railing", lambda p: at(p, 12, -0.25))), "fall edge"),
        ("east rim wall removed", run(lambda q: drop(q, "arcade", lambda p: at(p, 17, -16, 0))), "fall edge"),
        ("balcony south rail 4.2 high, closure wall missing: diagonal jump onto the passage roof", run(lambda q: balcony_rail(q, RAIL_H)), "jump over the low rail"),
        ("balcony south rail only 9 high, elf jumps 9.59, closure wall missing", run(lambda q: balcony_rail(q, 9.0)), "jump over the low rail"),
        ("north rim under the gallery replaced by low rails: jump over the bridge parapet onto the level 0 strip", run(north_low_rails), "lands on a lower terrace"),
        ("hidden floor in the chasm under the same x/y", run(hidden_terrace), "jump over the low rail"),
        ("closure wall of the cavern south side missing", deep(lambda q: drop(q, "wall-plain", lambda p: at(p, -4, -25, 1))), "void visible"),
        ("cavern roof missing", deep(lambda q: setattr(q, "pl", [p for p in q.pl if p.tag != "cavern roof"])), "void visible"),
        ("north gallery linked to the bridge, so it is not free", run(link_gallery), "bridge not free"),
        ("east gallery tile at the bridge end missing", run(lambda q: drop(q, "walkway-16", lambda p: at(p, 24, 16, 1))), "bridge end east"),
        ("rail only 2 high", run(lambda q: extra(q, B("rail low", "rail", -10, -2, 24, 24.5, 0.0, 2.0))), "too-low rail"),
        ("kill zone missing", run(no_zone), "missing kill zone"),
        ("kill zone smaller than the cavern plan", run(narrow_cover), "does not cover the cavern plan"),
        ("kill zone and cavern too small for the jump", run(small_zone), "jump over the low rail"),
        ("cavern only 64 deep, elves survive 64", run(shallow), "kill zone depth"),
        ("flight removed", run(lambda q: drop(q, "stairs-flight")), "cannot be reached"),
        ("wall across the flight", run(lambda q: extra(q, B("wall across", "wall", -30, -18, -9, -7, 0.0, CLEAR))), "flight blocked"),
        ("flight collider missing", run(no_flight_collider), "no flight collider"),
        ("flight side walls missing", run(open_sides), "flight side open"),
        ("foot of the flight blocked", run(lambda q: extra(q, B("block", "furn", -30, -18, -27, -25, 0.0, 3.6))), "stair foot"),
        ("top of the flight sealed", run(lambda q: extra(q, B("block", "furn", -30, -18, 9, 11, 16.0, 19.6))), "stair top"),
        ("ceiling tile over an upper floor", run(lambda q: add(q, Pl("ceiling-tile-16", -8, 48, 0, 0, 0))), "slabs overlap"),
        ("two walkway tiles overlap", run(lambda q: add(q, Pl("walkway-16", -16, -32, 0, 0, 0))), "slabs overlap"),
        ("vaulted passage tile left out", run(lambda q: drop(q, "vault-tile-16", lambda p: at(p, 8, -32))), "no ceiling"),
        ("ceiling with its underside at 16", run(lambda q: extra(q, B("ceiling", "ceiling", -24, -8, -40, -24, 16.0, 16.5))), "underside"),
        ("beam too low in the street", run(lambda q: extra(q, B("beam", "beam", -12, -4, -34, -30, 6.5, 7.5))), "headroom: "),
        ("wall across a grid line", run(lambda q: extra(q, B("wall x", "wall", 7, 9, -4, 4, 0.0, CLEAR))), "straddles"),
        ("floor off the 16 n grid", run(lambda q: extra(q, B("floor off", "floor", -24, -16, -4, 4, -0.4, 0.1))), "not on the 16 n grid"),
        ("wall taller than 15.5", run(lambda q: extra(q, B("wall tall", "wall", -24, -16, 8, 10, 0.0, 16.0))), "z span"),
        ("dwelling door walled up", run(walled_up), "cannot be reached"),
        ("dwelling without front", run(lambda q: drop(q, "front-simple", lambda p: at(p, 0, 55, 0))), "has no front"),
        ("dwelling without door leaves", run(lambda q: drop(q, "door-leaf", lambda p: at(p, -4.75 + 0, -39, 0) or (abs(p.x - 4.75) < 0.01 and abs(p.y + 39) < 0.01))), "no door leaves"),
        ("16 wide shell with a wide front", run(lambda q: [setattr(p, "mod", "front-wide") for p in q.pl if p.mod == "front-simple" and at(p, 0, 55, 0)] and None), "expected front-simple"),
        ("duplicate placement", run(lambda q: add(q, Pl("wall-plain", -31, -20, 0, 90, 0))), "duplicate placement"),
        ("crate in front of the chest and cupboard", run(lambda q: extra(q, B("crate", "furn", -0.2, 3.1, 58.4, 66.0, 0.0, 3.6))), "no free standing cell"),
        ("table in the doorway", run(lambda q: add(q, Pl("table", 20, 57.5, 0, 0, 0))), "doorway"),
        ("lintel lowered to 9.5", run(lambda q: extra(q, B("lintel low", "wall", 16, 24, 54, 56, 9.5, CLEAR))), "doorway"),
        ("chair in the leaf sweep", run(lambda q: add(q, Pl("chair", 17.5, 57.5, 0, 0, 0))), "door leaf hits"),
        ("hinge too close to the opening", run(narrow_hinge), "opened leaf narrows"),
        ("chair inside a wall", run(lambda q: add(q, Pl("chair", -31.0, 61.0, 0, 0, 0))), "overlaps"),
        ("two beds overlap", run(lambda q: add(q, Pl("bed", -3.1, 66.2, 0, 0, 0))), "overlaps"),
        ("bridge foot on a terrace", run(lambda q: extra(q, B("terrace", "floor", -16, -8, 10, 22, -0.5, 0.0))), "bridge foot"),
        ("window facing void", run(lambda q: add(q, Pl("wall-window", 60, 0, 0, 90, 0))), "faces void"),
        ("unknown module", run(lambda q: add(q, Pl("dwarf-throne", 0, 0))), "unknown module"),
    ]


def main(argv):
    if "--list" in argv:
        print("\n".join(ids()))
        return 0
    if "--plans" in argv:
        q = quarter()
        for n in (0, 1):
            print(f"== level {n} (walkable surface z {int(LEVEL * n)}; ~ cavern abyss, # wall, + pillar, | rail, . floor, = bridge deck, S flight, d door leaf hinge, N banner, L lantern, letters furniture)")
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
              f"{len(q.rooms)} rooms reachable, {sum(1 for p in q.pl if p.mod == 'stairs-flight')} flight walked, kill zone recorded (not active)")
        print(f"toy dwarf home layout OK: {len(ids())} ids")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
