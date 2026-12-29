"""Single source of the toy orc landscape kit (env-toyorc-*): ids, sizes, grid, join sockets, colliders, sample scene. Pure Python, no bpy.

  py -I tools/gen/toy_orc_landscape_layout.py --check        module rules, compositions and the sample scene; exit 1 on error
  py -I tools/gen/toy_orc_landscape_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_landscape_layout.py --write        write tools/studio/toy_orc_landscape_data.luau (Roblox frame)
  py -I tools/gen/toy_orc_landscape_layout.py --check-data   exit 1 when that file is stale
  py -I tools/gen/toy_orc_landscape_layout.py --check-mesh   colliders against the exported meshes at body height, both directions (needs assets/export/*.glb; missing ones are listed as SKIP)
  py -I tools/gen/toy_orc_landscape_layout.py --check-mesh --require-glb   the same, a missing GLB is an error (use it before a delivery) [ids]
  py -I tools/gen/toy_orc_landscape_layout.py --list         ids

Units: studs, 1 Blender unit = 1 stud. Blender frame: x east, y north, z up, front = -Y. PIVOT of every module = centre of its footprint (the bounding
rectangle of its 16 x 16 cells, or the centre of a free prop) on the ground, z = 0. yaw is counter-clockwise seen from above, grid modules only in
multiples of 90 degrees. Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign (CFrame.Angles(0, yaw, 0)).

Sockets (type, x, y, z, direction in degrees: 0 = +X, 90 = +Y): two pieces join when both sockets coincide and look at each other.
  palisade, stonework, railing  centre line of the fence at the cell edge      rampart  centre line of the wall cell at the cell edge
  walk                 middle of a walkable edge at z = 16            lava     channel port: bed z = 0.6, half width 6.2 (ENV-610, 672, 673, 674, 675)
Stacks (obsidian spire): `stack` = seat height above the own ground plane and seat radii; the next module stands on the seat with its own z = 0.
Leaf (drawbridge): `draw` = horizontal hinge line, leaf module, lowered and raised angle, rope ends; the leaf turns about +X, its colliders belong to the state.
Lane (iron gate): `lane` = (width, height) that must stay open over the whole depth.  --mapping prints the table "old model -> new module" of the document.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_mesh as MESH  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "tools/studio/toy_orc_landscape_data.luau"
PREFIX = "env-toyorc-"
GEN = "tools/gen/toy_orc_landscape.py"
IDS_TABLE = REPO / "assets/catalog/roblox-model-ids-toyorc.md"


def uploaded_rows():
    """{asset id: (Roblox model id, moderation, Studio state)} from the id table; an id without a row counts as not uploaded."""
    import re
    rows = {}
    if IDS_TABLE.exists():
        for line in IDS_TABLE.read_text(encoding="utf-8").splitlines():
            m = re.match(r"\| (env-toyorc-[a-z0-9-]+) \| (\d+) \| (\w+) \| (.+?) \|\s*$", line)
            if m:
                rows[m[1]] = m.groups()[1:]
    return rows


def status_texts(aid):
    """(studioStatus, approval, sidecar status sentence, Roblox id or None); always not walk-tested, never an owner approval."""
    row = uploaded_rows().get(aid)
    if not row:
        return ("not uploaded, not imported; vertex colour look in Studio not checked for this kit",
                "candidate - not uploaded, not imported, not placed, not walk-tested; no owner approval recorded",
                "Built only: not uploaded, not imported, not placed, not walk-tested.", None)
    rid, mod, studio = row
    return (f"uploaded (Model {rid}, moderation {mod}); {studio}; vertex colour look in Studio not checked in detail",
            f"candidate - uploaded (Model {rid}, moderation {mod}), {studio}, not walk-tested; no owner approval recorded",
            f"Uploaded (moderation {mod}); {studio}, not walk-tested.", rid)
PIVOT = "centre of the footprint (16 stud cells or free prop) on the ground, z = 0; front = -Y"

CELL, WALK = 16.0, 16.0
LOW, HIGH = 3.8, 15.0             # barrier rule of docs/CROWN-KIT.md: collider tops <= LOW or >= HIGH
MAX_JUMP = 7.2 * 1.2 ** 2         # fastest race cap; LOW + MAX_JUMP must stay below HIGH
HEADROOM = 7.9                    # free height required above a walkway
LAVA_BED, LAVA_HALF = 0.6, 6.2    # robelior_volcano_kit.py: PORT = 6.2, _lava_floor top 0.6
MAX_DIM, MAX_TRIS = 64.0, 3000
SCENE_HALF = 300.0
SCENE_WORLD = (6000.0, -2000.0)   # later world centre (Roblox X, Z); not placed yet


class Box:
    """Collider box: centre c, size (x, y, z) in box axes; pitch (about x, degrees, raises +y), roll (about y, raises -x), yaw (about z)."""

    def __init__(self, name, c, size, yaw=0.0, pitch=0.0, roll=0.0, hazard=False):
        self.name, self.c, self.size, self.yaw, self.pitch, self.roll, self.hazard = name, c, size, yaw, pitch, roll, hazard
        self.foot = None          # plan outline used by the overlap checks (slopes: only the walked surface, the wedge below its upper edge lies inside the neighbour)

    def axes(self):
        a, b, g = (math.radians(v) for v in (self.yaw, self.pitch, self.roll))
        def rot(v):
            x, y, z = v
            x, z = x * math.cos(g) + z * math.sin(g), -x * math.sin(g) + z * math.cos(g)
            y, z = y * math.cos(b) - z * math.sin(b), y * math.sin(b) + z * math.cos(b)
            return (x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a), z)
        return rot((1, 0, 0)), rot((0, 1, 0)), rot((0, 0, 1))

    def corners(self):
        ex, ey, ez = self.axes()
        return [tuple(self.c[i] + ex[i] * a * self.size[0] / 2 + ey[i] * b * self.size[1] / 2 + ez[i] * d * self.size[2] / 2 for i in range(3))
                for a in (-1, 1) for b in (-1, 1) for d in (-1, 1)]

    def plan(self):
        return self.foot or [(c[0], c[1]) for c in self.corners()]

    def zspan(self):
        z = [p[2] for p in self.corners()]
        return min(z), max(z)


def A(name, x0, x1, y0, y1, z0, z1, **kw):
    return Box(name, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), **kw)


def slope(name, x0, x1, y0, y1, z0, z1, t, up=0.0):
    """Slab whose top surface runs from (y0, z0) to (y1, z1); up shifts the top along the normal."""
    ln = math.hypot(y1 - y0, z1 - z0)
    p = math.atan2(z1 - z0, y1 - y0)
    n = (-math.sin(p), math.cos(p))
    k = up - t / 2
    b = Box(name, ((x0 + x1) / 2, (y0 + y1) / 2 + n[0] * k, (z0 + z1) / 2 + n[1] * k), (x1 - x0, ln, t), pitch=math.degrees(p))
    b.foot = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    return b


# ------------------------------------------------------------------ shared dimensions (the generator reads them)
PAL_H, PAL_T = 15.0, 1.2                       # palisade collider height, half thickness
GATE = dict(half=6.0, clear=13.5)              # palisade gate passage
RAMP_Y0, RAMP_Y1, PAR_Y, PAR_Z = -6.0, 8.0, -4.6, 19.2      # rampart strip (front, rear), inner face of the parapet, parapet top
FORT = dict(half=6.0, clear=13.0, deck=14.0)   # gatehouse passage
STAIR = dict(half=6.5, y0=-16.0, y1=16.0, steps=12)
BRIDGE = dict(half=4.0, sag=1.6, n=8)
TOWER_POST, TOWER_TOP0, TOWER_TOP1 = 6.9, 27.6, 32.4
IRON_GATE = dict(half=10.2, clear=17.2, lane=(20.0, 16.0))    # the old iron gate had a lane of about 20 studs
SPIRE_H = 117.5                                # height of the old one-piece obsidian spire (stack must come within 5 percent)
# drawbridge: hinge line at y, z = top edge of the deck root; deck runs along +Y (length, half width, thickness); up = raised angle in degrees
DRAW = dict(leaf="drawbridge-deck", axis="x", y=-7.0, z=4.4, length=15.0, half=4.5, t=0.9, up=78.0, ropes=[((sg * 4.9, -8.5, 19.6), (sg * 4.2, 14.2, 0.05)) for sg in (-1, 1)])
DAIS_RISE = 1.0                                # highest step of a walkable dais or mound


def bridge_z(y):
    return WALK - BRIDGE["sag"] * (1 - (y / 16.0) ** 2)


def _bridge_boxes():
    out, n = [], BRIDGE["n"]
    for i in range(n):
        y0, y1 = -16 + 32 * i / n, -16 + 32 * (i + 1) / n
        out.append(slope(f"deck {i + 1}", -4.0, 4.0, y0, y1, bridge_z(y0), bridge_z(y1), 0.8))
    for i in range(4):
        y0, y1 = -16 + 8 * i, -8 + 8 * i
        for sg, nm in ((-1, "left"), (1, "right")):
            out.append(slope(f"rope rail {nm} {i + 1}", sg * 4.3 - 0.3, sg * 4.3 + 0.3, y0, y1, bridge_z(y0), bridge_z(y1), 3.4, up=3.2))
    return out


def leaf_box(d, ang):
    """Collider of the drawbridge deck in the frame of the bridge, turned up by ang degrees about the hinge line."""
    b = Box(f"deck {'lowered' if ang == 0 else 'raised'}", (0, 0, 0), (2 * d["half"], d["length"], d["t"]), pitch=ang)
    _ex, ey, ez = b.axes()
    b.c = tuple((0.0, d["y"], d["z"])[i] + ey[i] * d["length"] / 2 - ez[i] * d["t"] / 2 for i in range(3))
    return b


def _drawbridge_boxes():
    z = DRAW["z"]
    out = [A("bed", -8, 8, -7.1, 7.0, 0, LAVA_BED), A("abutment near", -8, 8, -10.4, -7.1, 0, z), A("deck rest", -8, 8, 7.0, 8.2, 0, z - DRAW["t"]), A("abutment far", -8, 8, 8.2, 10.4, 0, z),
           slope("ramp near", -5, 5, -16, -10.4, 0, z, 1.0)]
    r = out[-1]
    far = Box("ramp far", (r.c[0], -r.c[1], r.c[2]), r.size, pitch=-r.pitch)
    far.foot = [(x, -y) for x, y in r.foot]
    out.append(far)
    for sg, nm in ((-1, "left"), (1, "right")):
        x0, x1 = sorted((sg * 5, sg * 8))
        out += [A(f"mast {nm}", x0, x1, -10.0, -7.1, z, 20.6)]
        out += [A(f"kerb near {nm} 1", x0, x1, -13, -10.4, 0, 5.4), A(f"kerb near {nm} 2", x0, x1, -16, -13, 0, 3.6), A(f"kerb far {nm} 1", x0, x1, 10.4, 13, 0, 5.4), A(f"kerb far {nm} 2", x0, x1, 13, 16, 0, 3.6)]
    return out + [A("lava main", -8, 8, -7.1, 7.0, LAVA_BED, 2.6, hazard=True)]


def _stair_boxes():
    w, y0, y1 = STAIR["half"], STAIR["y0"], STAIR["y1"]
    out = [slope("ramp", -w, w, y0, y1, 0.0, WALK, 1.0)]
    for sg, nm in ((-1, "left"), (1, "right")):
        out.append(slope(f"kerb {nm}", min(sg * w, sg * 8), max(sg * w, sg * 8), y0, y1, 0.0, WALK, 2.2, up=1.2))
    for k in range(1, 4):                                    # solid body, always below the ramp surface
        a, b = y0 + 8 * k, y0 + 8 * (k + 1)
        out.append(A(f"support {k}", -8, 8, a, b, 0.0, WALK * (a - y0) / 32 - 1.2))
    return out


def _tent_large_boxes():
    out = []
    r = 9.6
    for i in range(8):
        ang = -90 + 45 * i
        if i == 0:
            continue
        a = math.radians(ang)
        out.append(Box(f"hide {i}", (r * math.cos(a), r * math.sin(a), 4.0), (0.9, 8.0, 8.0), yaw=ang))
    out.append(A("roof", -7, 7, -7, 7, 9.6, 16.0))
    return out


# colliders of single mesh parts that stand out of the main boxes, fitted to the exported meshes: (name, x, y, yaw, width, depth, z0, z1); --check-mesh compares them with the GLB
PART_BOXES = {
    "watchtower": [
        ("footing 1", 6.9, 6.9, 0, 4, 4.1, 0, 6.7), ("footing 2", -6.9, -6.8, 0, 4, 4.2, 0, 6.7), ("footing 3", -6.9, 6.8, 0, 4, 4, 0, 6.6), ("footing 4", 6.9, -6.9, 0, 4, 4.1, 0, 6.6),
        ("footing 5", 7.3, 4, 9, 2.8, 2.5, 0, 3.1), ("footing 6", -4, -7.5, -8, 2.5, 2.8, 0, 2.7), ("footing 7", -3.9, 7.4, 0, 2.4, 2.8, 0, 2.9), ("footing 8", -7.5, 4, 7, 2.6, 2.6, 0, 2.7),
        ("footing 9", -7.5, -4, 0, 2.9, 2.5, 0, 3.1), ("footing 10", 7.4, -4, 0, 2.7, 2.5, 0, 2.7), ("footing 11", 4, 7.4, 0, 2.5, 2.8, 0, 2.7),
        ("footing 12", -2.4, -7.3, 0, 1.1, 1.1, 0, 5.4), ("footing 13", 2.4, -7.3, 0, 1.1, 1.1, 0, 5.4), ("footing 14", -0.4, -7.5, 0, 2, 1, 5.2, 7.5),
        ("footing 15", 0, -7, 0, 3.6, 0.6, 0, 5.2),
        ("tower post 1", -6.9, -6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 2", 6.9, -6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 3", 6.9, 6.9, 0, 1.7, 1.7, 21.6, 27.4),
        ("tower post 4", -6.9, 6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 5", -9.2, 9.4, 32, 1.3, 1.8, 21.5, 24.6), ("tower post 6", -9.4, -9.2, 32, 1.8, 1.3, 21.5, 24.6),
        ("tower post 7", 9.3, -9.4, 33, 1.3, 1.8, 21.5, 24.6), ("tower post 8", 9.4, 9.3, 33, 1.8, 1.3, 21.5, 24.6),
    ],
    "watchtower-stone": [
        ("footing 1", -5.1, 5.1, -42, 1.6, 4.9, 0, 4.2), ("footing 2", 7.2, -0.1, 0, 1.7, 4.5, 0, 4.3), ("footing 3", 5.1, -5.2, -42, 1.6, 4.7, 0, 3.7),
        ("footing 4", -0.1, 7.2, 0, 4.6, 1.8, 0, 3.7), ("footing 5", -7.3, 0, 0, 1.7, 4.5, 0, 3.1), ("footing 6", 0, -7, 0, 6.4, 1, 5.5, 6.7), ("footing 7", -2.2, -6.9, 0, 1, 1, 0, 5.8),
        ("footing 8", 2.2, -6.9, 0, 1, 1, 0, 5.8),
        ("tower post 1", -6.9, -6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 2", 6.9, -6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 3", 6.9, 6.9, 0, 1.7, 1.7, 21.6, 27.4),
        ("tower post 4", -6.9, 6.9, 0, 1.7, 1.7, 21.6, 27.4), ("tower post 5", -9.2, 9.4, 32, 1.3, 1.8, 21.5, 24.6), ("tower post 6", -9.4, -9.2, 32, 1.8, 1.3, 21.5, 24.6),
        ("tower post 7", 9.3, -9.4, 33, 1.3, 1.8, 21.5, 24.6), ("tower post 8", 9.4, 9.3, 33, 1.8, 1.3, 21.5, 24.6),
    ],
    "watchtower-burnt": [
        ("charred part 1", 7, 6.9, 0, 4.2, 4.2, 0, 6.6), ("charred part 2", -6.9, 6.9, -5, 4.1, 4, 0, 6.7), ("charred part 3", -6.9, -6.9, 0, 3.8, 4.1, 0, 6.7),
        ("charred part 4", 6.9, -6.8, 0, 4, 3.9, 0, 6.7), ("charred part 5", -2.3, -6.6, 0, 10, 1, 5.7, 8.5), ("charred part 6", -4, 7.4, 0, 2.6, 2.8, 0, 3.2),
        ("charred part 7", 7.4, 3.9, 0, 2.5, 2.5, 0, 3.1), ("charred part 8", -7.5, -4, 7, 2.8, 2.4, 0, 3.1), ("charred part 9", 3.9, -7.4, -5, 2.4, 2.9, 0, 3),
        ("charred part 10", -4, -7.4, 0, 2.5, 3, 0, 2.5), ("charred part 11", -7.3, 4, 0, 2.9, 2.3, 0, 2.6), ("charred part 12", 7.3, -4, 7, 2.5, 2.3, 0, 2.8),
        ("charred part 13", 4, 7.4, 7, 2.5, 2.8, 0, 2.7), ("charred part 14", 2.5, -0.6, 23, 5.7, 0.8, 0, 2.8), ("charred part 15", 8.5, 0.8, 30, 3.2, 0.8, 0, 3),
        ("charred part 16", -5.5, -1.8, 0, 0.6, 1.5, 0, 7.5), ("charred part 17", -5.5, 0.9, 0, 0.6, 1.4, 0, 7.5), ("charred part 18", -0.6, -4.4, 13, 0.8, 5.2, 0, 2.3),
        ("charred part 19", -5.5, 3.5, 0, 0.6, 1.2, 0, 6.2), ("charred part 20", 5.5, -2.5, 0, 0.6, 1.1, 0, 8.1), ("charred part 21", 0.5, -5.5, 0, 1.2, 0.6, 0, 5.7),
        ("charred part 22", 5.5, 0.5, 0, 0.6, 1.1, 0, 7.4), ("charred part 23", 3, -5.5, 0, 1.1, 0.6, 0, 7.1), ("charred part 24", -1, -5.5, 0, 1.3, 0.6, 0, 4.7),
        ("charred part 25", 0.9, 5.5, 0, 1.1, 0.6, 0, 2.8), ("charred part 26", -1.7, 5.5, 0, 1.2, 0.6, 0, 1.8),
        ("upper part 1", -6, -0.4, -3, 1.4, 16.1, 15.9, 18.1), ("upper part 5", 5.5, -5.7, 45, 0.8, 0.8, 14.5, 17.6),
    ],
    "basalt-columns": [
        ("column 1", -5.9, 6.8, 0, 3.8, 3.3, 0, 6.8), ("column 2", -11.9, 3.1, 0, 3.5, 3.2, 0, 6.7), ("column 3", -3, -5.2, 0, 3.7, 3.3, 0, 6.4),
        ("column 4", -5.2, 11.3, 0, 3.7, 3.2, 0, 6.3), ("column 5", -3.1, 8.7, 0, 3.6, 3.1, 0, 6.8), ("column 6", 11.2, 1.5, 0, 3.4, 3, 0, 6.1), ("column 7", 2.9, 8.7, 0, 3.6, 3.2, 0, 5.7),
        ("column 8", -2.5, -13.6, -8, 5.3, 3.5, 0, 3.2), ("column 9", 2.1, 11.8, 0, 3.7, 3.3, 0, 4.9), ("column 10", 3, -5.2, 0, 3.5, 3.3, 0, 5.1),
        ("column 11", -8.9, 1.6, 0, 3.7, 3.4, 0, 4.7), ("column 12", -10.8, -3.9, 0, 3.6, 3.1, 0, 5.3), ("column 13", -0.1, -3.4, 0, 3.8, 3.3, 4.4, 8.8),
        ("column 14", 8, -11.3, 24, 4.8, 3.5, 0, 3.2), ("column 15", -6, -3.5, 0, 3.7, 3.4, 3.1, 7.6), ("column 16", 3.9, -12.8, 24, 3.9, 3.4, 0, 3.2),
        ("column 17", 6.1, -3.5, 0, 3.7, 3.3, 0, 3.9), ("column 18", 9.7, -5.7, 0, 3.5, 3.1, 0, 3.8), ("column 19", -4.5, -8.7, 0, 3.6, 3.2, 0, 3.5),
        ("column 20", 0.1, -7, 0, 3.8, 3.4, 0, 3), ("column 21", 6.1, 7, 0, 3.8, 3.3, 0, 3.1), ("column 22", -8.9, 5.2, 0, 3.7, 3.4, 0, 3),
    ],
    "spire-base": [
        ("crag part 1", -9.6, -5.5, 14, 7.4, 7.1, 0, 8.4), ("crag part 2", -11.3, 1.1, 14, 7.4, 6.5, 0, 8.5), ("crag part 3", 16.9, -9.8, -23, 1.9, 1.8, 0, 3.3),
        ("crag part 4", 17.2, -8.8, -23, 1.8, 3.4, 3.3, 6.6), ("crag part 5", 19, -4.7, -22, 2, 1.8, 0, 3.3), ("crag part 6", 9.8, -16.2, 16, 3.6, 1.2, 0, 3.4),
        ("crag part 7", 12.2, -13.6, 39, 3.2, 1.6, 0, 3.4), ("crag part 8", 12.3, -11.4, 38, 0.6, 1.8, 0, 3.3), ("crag part 9", 9.4, -15.5, 39, 3.1, 1.6, 3.4, 6.2),
        ("crag part 10", 11.8, -13.6, 42, 3.1, 1.4, 3.4, 5), ("crag part 11", 5.6, 15.6, -22, 6.9, 7.6, 0, 5.6), ("crag part 12", -18.5, 2.8, -14, 1.8, 1.6, 0, 3),
        ("crag part 13", -11.8, 11.5, -41, 6.9, 6.3, 0, 6.2), ("crag part 14", 10.7, 7.5, 0, 4.4, 4.1, 4.3, 8.3), ("crag part 15", -8, -15.1, -29, 6.6, 7.2, 0, 5.5),
        ("crag part 16", -11.5, -10.5, 41, 6.5, 5.9, 0, 6.6), ("crag part 17", -16.6, -6.5, 18, 1.7, 3, 0, 2.2), ("crag part 18", -14.7, -6.8, 21, 1.6, 1.5, 0, 2.2),
        ("crag part 19", -15.5, -5.8, 19, 2.8, 2.4, 3.4, 4.5), ("crag part 20", -17.5, -3.6, 17, 1.6, 3.1, 0, 2.2), ("crag part 21", -16.2, -2.3, 12, 1.7, 1.4, 0, 2.2),
        ("crag part 22", -16.3, -3.6, 19, 2.8, 2.2, 3.4, 4.4), ("crag part 23", -13.3, -3.8, 0, 4.2, 3.9, 4.2, 8.4), ("crag part 24", 10.2, 13.3, -40, 5.8, 6.4, 0, 5.3),
        ("crag part 25", -0.1, 17.3, 0, 5.2, 5.8, 0, 5.8), ("crag part 26", 15.7, 6.3, 19, 5.7, 5.1, 0, 4.1), ("crag part 27", -7.4, 15, 29, 4.7, 5.2, 0, 5.4),
        ("crag part 28", 10.9, -9.9, 0, 3.4, 3.5, 3.4, 6.6), ("crag part 29", -11.4, -18.8, 0, 0.9, 0.9, 0, 9.4), ("crag part 30", 11.6, -18.2, 0, 0.9, 0.9, 0, 8.4),
    ],
    "giant-skull": [
        ("skull part 1", -1.9, -7, 0, 2.7, 1.1, 4.3, 6.9), ("skull part 2", 1.7, -6.3, 43, 4.8, 1.6, 4.2, 6.9), ("skull part 3", -0.7, -3.3, 0, 13.4, 8, 0, 4),
        ("skull part 4", 8.7, -1.9, 0, 5.6, 8.6, 3.2, 9.3), ("skull part 5", 13, -2.9, 12, 4.6, 5.5, 0, 3.4), ("skull part 6", 3, 13.7, -37, 5.4, 4.5, 0, 3),
        ("skull part 7", 7.6, 11.8, -10, 4.1, 5, 0, 2.2), ("skull part 8", -2.4, -11.8, 26, 4.5, 3.7, 0, 2.7), ("skull part 9", -5.7, -10.8, -4, 4.8, 4, 0, 2.1),
        ("skull part 10", 10.7, -7, -17, 3.7, 4.5, 0, 1.9), ("skull part 11", -8.6, 11.1, 44, 3.5, 4.2, 0, 2.4), ("skull part 12", -12.3, -4.6, -45, 4.2, 3.5, 0, 2.3),
        ("skull part 13", 7.6, -9.8, -20, 3.8, 3.2, 0, 2.4), ("skull part 14", -13.5, 2.7, 31, 3.7, 3.1, 0, 1.8), ("skull part 15", 15.3, -6.2, -38, 3.5, 1.8, 0, 2.1),
        ("skull part 16", 11.5, 8, 33, 3.8, 3.1, 0, 1.6), ("skull part 17", 4.3, -11.3, 34, 3.4, 2.8, 0, 2), ("skull part 18", -8.7, -9, 43, 3.3, 2.7, 0, 2.2),
        ("skull part 19", -13.4, -1, -18, 2.8, 3.3, 0, 2.1), ("skull part 20", 13.6, 0.5, 26, 2.9, 2.4, 0, 1.6), ("skull part 21", -2.4, 13.8, 14, 2.1, 2.5, 0, 1.6),
        ("skull part 22", 10.4, -10.4, -30, 0.9, 1, 0, 5), ("skull part 23", -10.1, -9.6, 31, 0.9, 1, 0, 5),
    ],
    "market-stall": [
        ("goods 1", -4.2, 2, 6, 2.3, 2.3, 0, 2.5), ("goods 2", 3.4, 2.4, -10, 2, 2, 0, 2.1), ("goods 3", 0.6, 2.2, 23, 2.2, 2, 0, 2.1), ("goods 4", 0.6, -2.3, -15, 1.2, 1.2, 3.7, 5),
        ("goods 5", -3.6, 3.6, 0, 0.9, 0.8, 4.2, 5.9), ("goods 6", 3.8, 3.6, 0, 0.9, 0.8, 4.2, 5.9), ("goods 7", -1.2, 3.6, 0, 0.9, 0.8, 4.2, 5.9),
        ("goods 8", 1.4, 3.6, 0, 0.9, 0.8, 4.2, 5.9), ("goods 9", -4.3, -2.2, 0, 1.2, 1, 4.4, 5.2),
    ],
    "palisade-broken": [
        ("stake 1", 2.5, 3.1, 28, 0.8, 0.6, 0, 3.8), ("stake 2", 4.7, -2, 22, 3.7, 1.6, 0, 3.8), ("stake 3", 5.7, 2.2, 42, 1.7, 2.7, 0, 3.8), ("stake 4", 2.4, 4.5, -12, 0.6, 0.6, 0, 3.8),
        ("stake 5", -5.5, -2.6, 0, 0.6, 0.6, 0, 3.8),
    ],
    "forge-pit": [
        ("forge part 1", -8.2, 6.4, 14, 2.3, 2.3, 0, 2.5), ("forge part 2", 2.2, -5.4, 14, 0.6, 3, 0, 2.2), ("forge part 3", -1.6, -5.7, -8, 0.6, 3, 0, 2.2),
        ("forge part 4", 0.4, -5.9, 4, 0.6, 3, 0, 2.2), ("forge part 5", 9.2, 4.1, -29, 1.5, 0.6, 4.6, 5.1), ("forge part 6", -11.4, -0.2, 4, 0.9, 0.6, 2.9, 4.2),
        ("forge part 7", 1.1, 0.5, 0, 1, 0.6, 4.4, 5.6),
    ],
    "ash-cave-mouth": [
        ("rock 1", 12.6, 8.6, -8, 12.4, 11, 0, 17), ("rock 2", -12.8, 8.4, 5, 12, 11.2, 0, 17), ("rock 3", 17.8, 3.6, -6, 10.4, 13.4, 0, 11.6), ("rock 4", 0, 12.9, 0, 13, 4, 0, 17),
        ("rock 5", -21.5, -6.4, 20, 1.6, 1.8, 0, 3.1), ("rock 6", -20.7, -6, 18, 3, 1.6, 3.1, 6), ("rock 7", -23.4, -1.2, 20, 1.6, 1.8, 0, 3), ("rock 8", -22.6, -1, 20, 3.2, 1.8, 3.1, 5.5),
        ("rock 9", 20.4, -2.6, -20, 6, 7, 0, 5.5), ("rock 10", -8.8, -8.1, -30, 3.2, 3.8, 0, 2.7), ("rock 11", -9.5, -8.7, -30, 2.7, 3.5, 2.8, 5.7),
        ("rock 12", 8.8, -8.1, 30, 3.2, 3.8, 0, 2.7), ("rock 13", 9.5, -8.7, 30, 2.7, 3.5, 2.8, 5.7), ("rock 14", 7.4, -5.9, -11, 3, 2.9, 0, 4.3),
        ("rock 15", -7.1, -5.8, 0, 2.7, 2.8, 3.9, 8.2), ("rock 16", -17, -8.6, -19, 3, 3.6, 0, 2.2), ("rock 17", 7.2, -5.7, -7, 2.7, 2.5, 4, 8.2),
        ("rock 18", -1.2, 10, -24, 2.6, 1.8, 0, 4.2), ("rock 19", 21, -8.4, 0, 2.9, 2.4, 0, 1.8), ("rock 20", 2.6, 9.8, -38, 1.8, 2.6, 0, 3.6), ("rock 21", -4.4, 9.6, 0, 1.9, 2.6, 0, 3.4),
        ("rock 22", 4.6, 9.4, 0, 1.8, 2.6, 0, 2.4), ("rock 23", 6.7, -10.8, -20, 1.4, 1.2, 0, 1.6),
    ],
    "obsidian-shards": [
        ("shard 1", 1.3, 1, 0, 4.8, 4.6, 4.4, 8.5), ("shard 2", -2, 1.5, 0, 4, 4, 3.6, 7.1), ("shard 3", 4.9, -1, 0, 4.1, 3.7, 3.1, 6.1), ("shard 4", -4.3, -1.3, 0, 4.4, 3.7, 2.8, 5.5),
        ("shard 5", 3.5, 4.8, -30, 3.4, 2.6, 0, 5.1), ("shard 6", -0.1, -4.7, 25, 2.8, 3.3, 4.4, 8.6), ("shard 7", -2, 5.4, 22, 2.7, 2.2, 0, 3.7),
        ("shard 8", -2.3, 6.1, 0, 2.4, 3.4, 3.9, 7.6), ("shard 9", -6.8, 3.6, 0, 1.6, 1.2, 4.5, 6), ("shard 10", -2.6, -6.8, 18, 3, 3.6, 0, 2.2),
        ("shard 11", 4.7, -4.9, -31, 3.1, 1.9, 2.7, 5.4), ("shard 12", -4.2, 6.4, -20, 2.9, 3.5, 0, 2.1), ("shard 13", -5.9, 4.3, 38, 2.6, 3.2, 0, 1.9),
        ("shard 14", 0.9, -8, 35, 2.6, 3.1, 0, 1.8), ("shard 15", 3.4, -6.5, -25, 2.8, 2.3, 0, 1.7), ("shard 16", 6.9, 3.1, 18, 2.3, 2.8, 0, 1.7),
        ("shard 17", 5.9, -4.7, 16, 2.6, 2.2, 0, 1.6), ("shard 18", 1, 8.7, -40, 0.8, 0.9, 0, 1.9), ("shard 19", -7.1, -3.4, -19, 1, 0.9, 0, 1.9),
    ],
    "iron-gate": [
        ("footing 1", 12.6, -8.2, 0, 2.9, 2.5, 0, 3.8), ("footing 2", -12.6, -8.2, 0, 2.9, 2.5, 0, 3.8), ("footing 3", -26, 3.4, -16, 2.4, 2.9, 0, 3.8),
        ("footing 4", 13.4, 7.8, -33, 2.9, 2.4, 0, 3.8), ("footing 5", -12.7, 7.8, 39, 1.8, 1.6, 0, 3.8), ("footing 6", -20, -8.6, -38, 1.3, 1.1, 0, 3.8),
        ("footing 7", 24.6, -4.5, 0, 1.4, 2.6, 0, 3.8), ("footing 8", 27.4, 3, 31, 1.4, 1.8, 0, 3.8), ("footing 9", -24.6, -4.5, 0, 1.4, 2.5, 0, 3.8),
        ("footing 10", 27.4, -4.1, 0, 1.4, 2.6, 0, 3.8), ("footing 11", -27.4, -4.1, 0, 1.4, 2.6, 0, 3.8), ("footing 12", -29.6, -3.3, 0, 1.2, 1.7, 0, 3.8),
        ("footing 13", 29.6, -3.3, 0, 1.2, 1.7, 0, 3.8),
    ],
    "ash-boulder": [
        ("rock 1", -6.2, -1.3, -30, 2.7, 2.7, 0, 3.6), ("rock 2", -0.1, 4.3, -27, 2.6, 2.4, 3.7, 6.6), ("rock 3", 3.4, -1.6, -42, 6.4, 7.4, 0, 4.9),
        ("rock 4", 7.6, -4.6, 30, 3.6, 3, 0, 2.2), ("rock 5", -7.6, 3.2, -20, 2.8, 3, 0, 1.9),
    ],
    "rampart-stairs": [
        ("horn 1", 7.4, -2.7, 0, 1.1, 5.2, 0, 4), ("horn 2", -7.2, -8, 0, 1.4, 5.2, 4, 6.3), ("horn 3", 7.3, -8, 0, 1.3, 5.3, 4, 6.3), ("horn 4", -7.4, -2.7, 0, 1.1, 5.3, 0, 4),
        ("horn 5", 7.3, -15.4, 0, 1.3, 2.1, 3.1, 7.5), ("horn 6", -7.3, -15.4, 0, 1.3, 2.1, 3.1, 7.5),
        ("cheek 1", 7.3, 2.6, 0, 1.8, 5.3, 7.4, 11.7), ("cheek 2", -7.3, 13.3, 0, 1.8, 5.4, 14.8, 17), ("cheek 3", -7.3, -2.7, 0, 1.8, 5.4, 7.4, 9), ("cheek 4", 7.3, 13.4, 0, 1.7, 5.3, 14.8, 17),
        ("cheek 5", 7.3, 8, 0, 1.8, 5.3, 11.4, 14.3), ("cheek 6", -7.3, 8, 0, 1.8, 5.3, 11.4, 14.3), ("cheek 7", 7.3, -2.6, 0, 1.8, 5.4, 7.4, 9), ("cheek 8", -7.3, 2.7, 0, 1.8, 5.4, 7.4, 11.7),
        ("cheek 9", 7.9, 14.7, -29, 1.6, 1.1, 16.4, 19.2), ("cheek 10", -7.9, 14.8, 23, 1.7, 1.1, 16.4, 19.2),
    ],
    "bone-pit": [
        ("bones 1", 10.2, 10.3, 0, 1.9, 2, 4.1, 7.9), ("bones 2", -10.2, -10.3, 0, 1.9, 2, 4.1, 7.9), ("bones 3", 14, -3.8, 0, 2, 2, 4.1, 7.9), ("bones 4", -14, 3.8, 0, 2, 2, 4.1, 7.9),
        ("bones 5", 3.8, -14.3, 13, 1.9, 1.5, 0, 11.3), ("bones 6", -3.8, 14, 0, 1.8, 2.2, 4.1, 7.9), ("bones 7", 10.2, -10.3, 0, 1.9, 2, 3.6, 6.9),
        ("bones 8", -10.2, 10.3, 0, 1.9, 2.1, 3.6, 6.9), ("bones 9", 14, 3.8, 0, 2, 2, 3.6, 6.9), ("bones 10", -14, -3.8, 0, 2, 2, 3.6, 6.9), ("bones 11", 3.8, 14, 0, 1.8, 2.2, 3.6, 6.9),
        ("bones 12", -3.8, -14.3, -13, 1.9, 1.5, 0, 9.7), ("bones 13", 0.4, 9.2, 0, 3.4, 2.8, 0, 3.9), ("bones 14", -4.8, 3.6, 20, 2.9, 2.4, 0, 3.3),
        ("bones 15", 4.4, 4.7, -25, 2.3, 1.9, 0, 2.7), ("bones 16", -7.6, -1.8, -45, 1.7, 2.1, 0, 2.5), ("bones 17", 7.2, -2.4, 40, 1.6, 2, 0, 2.4),
        ("bones 18", -1.7, 9.2, 0, 1.7, 1.2, 0, 4.5), ("bones 19", 2.5, 9.2, 0, 1.7, 1.2, 0, 4.5), ("bones 20", -3.1, 4.3, 19, 1.4, 1, 0, 3.8),
    ],
    "lava-crust-rock": [
        ("crust rock 1", -2.8, 6, 24, 6.4, 1, 0, 2), ("crust rock 2", 3.5, 6.5, -15, 6.4, 1.1, 0, 1.6), ("crust rock 3", -8.2, -4.4, 20, 5.3, 4.1, 0, 3.4),
        ("crust rock 4", 7.8, 5, 10, 4.6, 3.6, 0, 2.8), ("crust rock 5", -9.2, 0.6, -30, 2.8, 3.5, 0, 2.2), ("crust rock 6", -3.4, 6.8, 5, 3.5, 2.8, 0, 1.9),
        ("crust rock 7", 9.2, -3.2, 40, 3.3, 2.6, 0, 2), ("crust rock 8", 4.6, -6.8, -15, 2.4, 3.1, 0, 1.7), ("crust rock 9", 0, -5.7, 0, 3.2, 3.1, 0, 3),
        ("crust rock 10", 1.2, -2.8, -38, 3, 3.2, 0, 3.4), ("crust rock 11", -1.3, 2.8, 0, 2.9, 3.2, 0, 3.4), ("crust rock 12", -2.7, -5.8, 32, 3, 3.1, 0, 2.6),
        ("crust rock 13", 0.1, 0.3, 0, 2.9, 2.8, 0, 3.4), ("crust rock 14", 8.2, -0.1, 0, 3.2, 3, 0, 2.5), ("crust rock 15", -5.6, -5.6, -43, 3.2, 2.9, 0, 2.1),
    ],
    "spiked-tower": [
        ("tower part 1", -10.6, 10.6, 8, 4.7, 4.6, 0, 2.9), ("tower part 2", -10.6, 10.6, 8, 3.9, 4, 2.9, 6), ("tower part 3", -10.6, -10.7, 0, 4.5, 4.5, 0, 5.9),
        ("tower part 4", 10.6, -10.5, -8, 4.7, 4.5, 0, 5.7), ("tower part 5", 10.7, 10.7, 0, 4.5, 4.6, 0, 5.8), ("tower part 6", 4.5, 10.4, 0, 4.4, 3.1, 0, 4.8),
        ("tower part 7", 10.4, 4.5, 0, 3.2, 4.2, 0, 4.7), ("tower part 8", -4.6, 10.5, 4, 4.2, 2.8, 0, 4.6), ("tower part 9", -10.4, 4.6, -9, 3, 3.8, 0, 4.2),
        ("tower part 10", -13, 13.1, 0, 1.2, 1.1, 2.9, 6), ("tower part 11", 13, -13.1, 0, 1.2, 1.1, 2.9, 6),
    ],
    "siege-ram": [
        ("ram part 1", 0, -15.2, 0, 3, 2.9, 4.5, 6.9), ("ram part 2", -3.9, -13.7, -26, 1, 2.2, 2.8, 5.1), ("ram part 3", 3.9, -13.7, 26, 1, 2.2, 2.8, 5.1),
        ("ram part 4", -5.4, -9.4, 0, 0.6, 1.2, 0, 2.6), ("ram part 5", -5.4, 1, 0, 0.6, 1.2, 0, 2.6), ("ram part 6", -5.4, 11.4, 0, 0.6, 1.2, 0, 2.6),
        ("ram part 7", 5.4, -9.4, 0, 0.6, 1.2, 0, 2.6), ("ram part 8", 5.4, 1, 0, 0.6, 1.2, 0, 2.6), ("ram part 9", 5.4, 11.4, 0, 0.6, 1.2, 0, 2.6),
        ("ram part 10", 0, -17.8, 0, 1.4, 1.3, 4.5, 5.9),
        ("ram post 1", -3.5, -10.6, 0, 1, 1, 3.4, 10), ("ram post 2", -3.5, -2.6, 0, 1, 1, 3.4, 10), ("ram post 3", -3.5, 13.4, 0, 1, 1, 3.4, 10),
        ("ram post 4", 3.5, -10.6, 0, 1, 1, 3.4, 10), ("ram post 5", 3.5, -2.6, 0, 1, 1, 3.4, 10), ("ram post 6", 3.5, 13.4, 0, 1, 1, 3.4, 10),
        ("ram brace 1", -3.6, -8.3, 0, 0.6, 3.3, 3.6, 7), ("ram brace 2", -3.6, 7.7, 0, 0.6, 3.4, 3.6, 7), ("ram brace 3", 3.6, -8.3, 0, 0.6, 3.3, 3.6, 7),
        ("ram brace 4", 3.6, 7.7, 0, 0.6, 3.4, 3.6, 7), ("ram brace 5", 4.5, -4.2, -28, 0.6, 0.8, 5.9, 6.9), ("ram brace 6", -4.5, -0.8, 0, 0.6, 0.6, 4.9, 7.8),
        ("ram brace 7", 4.5, 3.6, 0, 0.6, 0.6, 5, 7.8),
    ],
    "rock-spikes": [
        ("spike 1", 1, 2.6, -14, 2.3, 3.3, 0, 6.4), ("spike 2", 3.8, 1.5, 18, 2.9, 1.9, 0, 4.2), ("spike 3", -3.4, 1.6, -17, 3.3, 2.1, 0, 5), ("spike 4", -2.3, -0.4, 20, 4, 2.5, 0, 7.8),
        ("spike 5", 2.5, -0.1, 10, 3.8, 2.6, 0, 8.6), ("spike 6", 1.8, -2.3, -41, 3, 2.1, 0, 4), ("spike 7", -0.4, -2.2, 0, 2.2, 3.2, 0, 5.4),
    ],
    "log-fallen": [
        ("branch 2", 2, 0.3, -24, 1.4, 2, 1.8, 6.5), ("branch 3", -7, 2.5, 21, 1.3, 3.5, 1.2, 3), ("branch 7", -6.9, -2, -26, 1.3, 3.3, 0.9, 2.2),
    ],
    "palisade-corner": [
        ("footing 1", 1.5, -1.7, -44, 1.8, 2.3, 0, 3.8),
    ],
    "palisade-end": [
        ("footing 1", 2.2, -1.7, 33, 2, 1.8, 0, 3.8),
    ],
    "palisade-gate": [
        ("footing 1", -11.8, -3.3, -9, 3.9, 3.2, 0, 3.8), ("footing 2", -7.2, -4.8, 0, 1.6, 1.9, 0, 3.8), ("footing 3", 10.2, -3.2, 0, 7.9, 3.7, 0, 3.8), ("footing 4", 10, 3.3, -3, 7.6, 3.4, 0, 3.8),
        ("footing 5", -10.1, 3.1, -5, 7.7, 3.2, 0, 3.8),
    ],
    "rampart-straight": [
        ("tusk 1", 0, -5.3, 0, 1, 1.2, 18.9, 22.4),
    ],
    "rampart-broken": [
        ("broken beam 2", -6.6, -5.3, 0, 2.8, 1.8, 19.2, 21.4), ("broken beam 5", -5.6, -6.4, 0, 4.8, 1.8, 0, 4.6),
    ],
    "rampart-tower": [
        ("buttress 1", 7.8, -7.8, -2, 3.3, 3.1, 0, 6.4), ("buttress 2", 0, -9, 0, 5.6, 0.6, 2.3, 7.2), ("buttress 3", 9, 0, 0, 0.6, 5.6, 2, 7.2),
    ],
    "rampart-gatehouse": [
        ("gate part 1", 7.2, -9, -18, 2.2, 4.2, 15.9, 19.9), ("gate part 2", 10.8, -10.3, -18, 2.4, 3.9, 16.2, 22), ("gate part 3", 12.5, -11.1, -18, 2.4, 3.5, 17.3, 22.6),
        ("gate part 4", -12.6, -11.1, 17, 2.5, 3.5, 17.3, 22.7), ("gate part 5", -10.8, -10.3, 18, 2.4, 3.9, 16.2, 22), ("gate part 6", -7.2, -9, 17, 2.2, 4.2, 15.9, 19.9),
        ("gate part 7", 0, -9.6, 0, 4.2, 3.8, 18, 21.3), ("gate part 8", -16.4, -9, 0, 6, 0.6, 2.4, 7.2), ("gate part 9", 16.4, -9, 1, 6, 0.6, 2.4, 7.2),
        ("gate part 12", 9.3, -9.6, 0, 3.1, 3.1, 0, 3.9), ("gate part 13", -9.3, -9.6, 0, 3.1, 3.1, 0, 3.9),
    ],
    "platform": [
        ("tusk 1", 7.45, -7.45, 0, 1.1, 1.1, 17.8, 21), ("tusk 2", 7.45, 7.45, 0, 1.1, 1.1, 17.8, 21), ("tusk 3", -7.45, 7.45, 0, 1.1, 1.1, 17.8, 21), ("tusk 4", -7.45, -7.45, 0, 1.1, 1.1, 17.8, 21),
    ],
    "rope-bridge": [
        ("end post 1", -4.9, -15.2, 0, 0.9, 1, 19.8, 21.6), ("end post 2", 4.9, 15.2, 0, 0.9, 1, 19.8, 21.6), ("end post 3", -4.9, 15.2, 0, 0.9, 1, 19.8, 21.6),
        ("end post 4", 4.9, -15.2, 0, 0.9, 1, 19.8, 21.6), ("end post 5", -4.9, -15.1, 0, 1.8, 1.7, 17.9, 19.3), ("end post 6", 4.9, 15.1, 0, 1.8, 1.7, 17.9, 19.3),
        ("end post 7", -4.9, 15.1, 0, 1.8, 1.7, 17.9, 19.3), ("end post 8", 4.9, -15.1, 0, 1.8, 1.7, 17.9, 19.3),
    ],
    "tent-leanto": [
        ("shelter part 1", -6.2, 0.9, 0, 0.6, 5, 0.1, 3.4), ("shelter part 2", -6.2, 0.1, 0, 0.6, 3.4, 3.4, 6.6), ("shelter part 3", 6.2, 0.9, 0, 0.6, 5, 0.1, 3.4),
        ("shelter part 4", 6.2, 0.1, 0, 0.6, 3.4, 3.4, 6.6), ("shelter part 5", 2.2, 1.8, 0, 0.8, 0.7, 1.3, 1.9),
    ],
    "bone-pile": [
        ("bones 1", -0.7, -0.7, -14, 2.2, 1.9, 1.7, 3.3),
    ],
    "ribcage": [
        ("rib part 1", 0, 10.2, 0, 1.2, 1.3, 4.4, 5.6), ("rib part 2", 0, -7.4, 0, 4, 3.3, 4, 6.8), ("rib part 3", 0, 11, 0, 0.8, 0.9, 2.7, 3.5), ("rib part 4", -6.1, 0.3, 0, 2.7, 1.4, 0, 7.1),
        ("rib part 5", 6, 0.3, 0, 2.7, 1.4, 0, 7.1), ("rib part 6", -3.2, -7.5, 0, 3.4, 1.4, 5, 7.2), ("rib part 7", 3.2, -7.5, 0, 3.4, 1.4, 5, 7.2),
    ],
    "clan-banner": [
        ("cloth 1", 0, -0.9, 0, 6.4, 0.6, 2.5, 7.2),
    ],
    "wagon-burnt": [
        ("wagon part 1", -7, -4.8, 24, 2, 2, 0.1, 2.1), ("wagon part 2", -4.4, 3.9, 0, 1, 1.1, 1.9, 3), ("wagon part 3", 4, 3.9, 0, 1, 1.1, 1.9, 3), ("wagon part 4", -4.4, -3.9, 0, 1, 1.1, 1.9, 3),
        ("wagon part 5", 6, 3.9, 0, 0.8, 0.7, 2.4, 3.6), ("wagon part 9", 2.9, -5.8, -34, 1, 0.6, 0, 2.4), ("wagon part 10", -5.1, -5.4, 0, 0.6, 0.7, 4.5, 5.1),
        ("wagon part 11", 6.4, -1.8, 0, 0.6, 0.7, 1.3, 2), ("wagon part 12", -6.4, 3.9, 0, 0.8, 0.7, 2.4, 3.6), ("wagon part 13", 6.4, 2.1, 0, 0.6, 0.7, 0.9, 1.5),
        ("wagon part 14", -4.5, 3.4, 22, 0.8, 1, 3.4, 7.1),
    ],
    "catapult-broken": [
        ("catapult part 2", -3.2, -8.5, -21, 1.1, 2.2, 2.3, 4.9), ("catapult part 3", 3.1, -8.6, 12, 1.1, 2.2, 2.3, 4.9), ("catapult part 4", -2.6, 10.1, 21, 3.2, 3, 0, 2.2),
        ("catapult part 5", -5, -1.6, 30, 1.8, 1.7, 0, 1.6), ("catapult part 6", 5.3, -2.8, -17, 0.6, 0.6, 3.5, 4.1), ("catapult part 7", -4.9, -5.6, 0, 0.6, 0.9, 1.3, 2.2),
        ("catapult part 8", -4.9, 5.2, 0, 0.6, 0.9, 1.3, 2.2), ("catapult part 9", 4.9, -5.6, 0, 0.6, 0.9, 1.3, 2.2),
    ],
    "debris-battle": [
        ("debris 1", -0.9, 0.6, -8, 1.5, 0.6, 0, 3.4), ("debris 5", 1.8, 4.5, -30, 0.8, 0.6, 1.6, 2.5), ("debris 6", -0.5, 4.5, 22, 0.8, 0.6, 1.8, 2.6), ("debris 7", 1.6, 0.8, 0, 0.8, 0.6, 1.1, 2.6),
        ("debris 8", 4.5, -2.2, 17, 2, 0.8, 0.2, 2.5), ("debris 9", -1.4, 0.6, 0, 0.7, 0.6, 3.5, 5), ("debris 12", -0.8, -3.7, -23, 0.6, 0.7, 0, 2.4),
        ("debris 13", 1.4, -4.4, -27, 0.6, 0.6, 1.9, 2.7), ("debris 14", -2.5, 2.1, 7, 0.6, 0.6, 1.4, 2.2), ("debris 15", -4.7, -1.2, 26, 0.6, 0.6, 1.7, 2.4),
        ("debris 16", 3.4, 1.3, -3, 0.6, 0.6, 1.9, 2.6), ("debris 17", 4.8, -0.5, 12, 0.6, 0.6, 1.4, 2.2), ("debris 18", 0.6, 3.6, -16, 0.6, 0.6, 1.2, 1.8),
    ],
    "lava-tee": [
        ("crust 1", -1.3, 1.1, 34, 3.4, 2.9, 1.9, 2.7), ("crust 2", 1.7, 9.3, -22, 3, 2.9, 1.9, 2.7), ("crust 3", 9.2, -1.6, 0, 2.8, 2.3, 1.9, 2.7), ("crust 4", 12.6, 1.8, 27, 2.5, 2.3, 1.9, 2.7),
        ("crust 5", -2.6, 12.7, 0, 2.3, 2.4, 1.9, 2.7), ("crust 6", -0.1, -9, -44, 3.4, 9.6, 1.9, 2.7),
    ],
    "lava-crust-end": [
        ("crust plate 1", -10.6, 5, 0, 6.9, 5.9, 0, 6.4), ("crust plate 2", 8.3, 5.05, -10, 2.5, 5.2, 0, 6.3), ("crust plate 3", 12.6, 4.45, -10, 2.5, 5.9, 0, 6.3),
        ("crust plate 4", 2.4, 2.5, -25, 3, 2.8, 1.9, 2.7), ("crust plate 5", 13, -4.2, -7, 4.2, 5.1, 0, 3.1), ("crust plate 6", -12.9, -4.1, 9, 4.3, 5.2, 0, 3.1),
        ("crust plate 7", -1.8, -1.1, -31, 3.3, 2.7, 1.7, 3), ("crust plate 8", -5.7, -1, 0, 3.8, 2.2, 1.5, 2.9), ("crust plate 9", -1.2, 4.6, 32, 6.7, 3.4, 1.9, 2.7),
        ("crust plate 10", 3.7, -0.9, 0, 7, 2.6, 1.4, 3.1),
    ],
    "spire-crown": [
        ("claw foot 4", -7.9, -8.9, 0, 0.6, 0.6, 5.1, 5.9), ("claw foot 5", 8.9, -7.9, 0, 0.6, 0.6, 5.1, 5.9), ("claw foot 6", 7.9, 8.9, 0, 0.6, 0.6, 5.1, 5.9),
        ("claw foot 7", -8.9, 7.9, 0, 0.6, 0.6, 5.1, 5.9),
    ],
    "pyre": [
        ("pyre part 1", -0.5, -7, -4, 2.2, 2.6, 0, 1.7), ("pyre part 2", -1.6, 6.8, 13, 2.2, 2.5, 0, 1.7), ("pyre part 3", 5.7, -4, -35, 2.4, 2.1, 0, 1.6),
        ("pyre part 4", -4.9, -5, 45, 2.7, 2.4, 0, 1.8),
    ],
    "war-table": [
        ("goods 1", 0.5, -0.2, 0, 0.6, 0.6, 4, 4.6),
    ],
    "scaffold-lift": [
        ("scaffold part 2", 0, 6, 0, 16.8, 0.9, 20.9, 22.1), ("scaffold part 4", 0, -6, 0, 16.8, 0.9, 20.9, 22.1), ("scaffold part 7", -3.3, 0, 0, 0.6, 0.6, 24.6, 25.3),
        ("scaffold part 8", 3.3, 0, 0, 0.6, 0.6, 24.6, 25.3), ("scaffold part 11", -3.3, 0, 0, 0.9, 0.9, 20.9, 23.4), ("scaffold part 12", 3.3, 0, 0, 0.9, 0.9, 20.9, 23.4),
    ],
    "obsidian-ring": [
        ("shard 1", 5.2, -14.2, 0, 4.3, 4.9, 0, 2.1), ("shard 2", 5.4, -14.8, 4, 3.7, 4.7, 4.2, 6.4), ("shard 3", 9.1, 10.9, -28, 4, 5, 0, 3), ("shard 4", 9.3, 11.2, 5, 4.6, 4.2, 3, 6),
        ("shard 5", -14.3, 2.5, 13, 4.7, 4.1, 2.4, 4.8), ("shard 6", 15.2, 2.7, 0, 4.8, 4.1, 2.5, 5.1), ("shard 7", -9.8, 11.6, -22, 4.4, 4.5, 0, 3.1), ("shard 8", -10, 11.9, 8, 4.4, 4.1, 3.1, 6.2),
        ("shard 9", -4.8, -13.2, 0, 4.2, 5, 0, 2.2), ("shard 10", -4.9, -13.8, 0, 3.9, 4.5, 4.4, 6.6), ("shard 11", 12.2, -10, 30, 2.5, 3, 0, 1.8), ("shard 12", -17.3, -2.8, -24, 1.3, 1.3, 0, 2.6),
        ("shard 13", -15.7, -6, -30, 2.4, 2.9, 0, 1.6), ("shard 14", 2.5, 15.6, 0, 2.9, 2.4, 0, 1.7), ("shard 15", 8.2, -14.7, -30, 2.3, 2.8, 0, 1.6), ("shard 16", 12.2, -7, 11, 4.9, 1.9, 0, 7.2),
        ("shard 17", -3, 0.1, 0, 2.7, 2.7, 0, 2), ("shard 18", 0, 3, 0, 2.6, 2.8, 0, 2.1), ("shard 19", 2.9, 0, 0, 2.7, 2.7, 0, 2), ("shard 20", -1.4, 13.8, 19, 1.7, 4.5, 0, 7.2),
        ("shard 21", -14.9, 5.2, 40, 2.9, 2.4, 0, 1.7), ("shard 22", 0, -2.9, 0, 2.7, 2.8, 0, 2.1), ("shard 23", -2.3, -15.8, -21, 1.3, 1.2, 0, 2.6),
    ],
    "fire-altar": [
        ("altar part 1", -3.4, 9.3, 20, 2, 2.2, 0, 1.8),
    ],
    "catapult": [
        ("catapult part 1", -3.5, -10.7, -27, 1.2, 2.4, 2.9, 5.6), ("catapult part 3", 0, -10, 0, 1.4, 1.3, 2.7, 3.8),
    ],
    "crystal-red-a": [
        ("crystal 1", 0.1, 0.4, 26, 1.8, 1.6, 0.4, 4.7),
    ],
    "crystal-red-b": [
        ("crystal 1", -0.7, 0.4, -9, 2, 1.8, 0.2, 5),
    ],
    "drawbridge": [
        ("bridge part 1", -5.2, 2.6, 39, 2.5, 2.3, 1.8, 2.6), ("bridge part 2", 2.6, -3, 35, 2.3, 2.2, 1.8, 2.6), ("bridge part 3", 5.6, 3.1, 36, 2, 1.8, 1.8, 2.6),
    ],
    "winch": [
        ("crank 1", 3.9, -0.3, 0, 1.4, 0.6, 2.2, 2.9),
    ],
}


# the same for leaning parts (beams, spikes, ribs): (name, x, y, z of the centre, yaw, pitch, roll, width, depth, height), the long side is the depth
LEAN_BOXES = {
    "tree-dead-a": [
        ("branch 1", -3.7, -0.7, 6.8, 100, 31, 31, 1.4, 7.9, 2),
    ],
    "stump-axe": [
        ("axe 1", -0.2, 0.1, 4.6, -90, 40, 0, 0.6, 4.3, 0.6),
    ],
    "log-fallen": [
        ("branch 1", -1.4, -0.9, 4.4, -168, 69, -42, 1.4, 5.2, 1.3), ("branch 4", -7.2, -0.3, 4, 105, 58, 0, 1.3, 3.6, 1.3), ("branch 5", -7.2, -1.8, 3.2, 142, 32, 0, 1.3, 3.8, 1.3),
        ("branch 6", -7.2, 1.2, 3.5, 56, 47, 0, 1.3, 3.2, 1.3), ("branch 8", 7.2, -0.6, 1.9, 98, 3, 45, 0.8, 2, 0.8), ("branch 9", 3.8, -1.3, 3.1, -172, 40, 0, 1.4, 3.4, 1.3),
    ],
    "rampart-straight": [
        ("tusk 2", -5.4, -7.5, 22.3, -180, 48, 0, 1.2, 4.2, 1.4), ("tusk 3", 5.4, -7.5, 22.3, -180, 48, 0, 1.2, 4.2, 1.4),
    ],
    "rampart-broken": [
        ("broken beam 1", -0.4, 6, 4.2, -66, 53, 0, 0.9, 8, 0.9), ("broken beam 3", 3.6, -7.2, 5.9, -105, 76, 14, 1, 10.5, 1), ("broken beam 4", -6.8, -7.3, 21.8, -180, 49, 32, 1.2, 3.9, 1.3),
    ],
    "rampart-gatehouse": [
        ("gate part 10", -4.9, -8.8, 21.7, -11, 35, -40, 2.4, 2.3, 0.9), ("gate part 11", 4.9, -8.8, 21.7, 3, 30, 44, 2.3, 2.4, 0.9),
    ],
    "watchtower-burnt": [
        ("upper part 2", -0.1, -6.4, 14.4, 87, 8, 0, 1.4, 17.2, 1.4), ("upper part 3", -1.8, 5.5, 15.4, 87, 21, 0, 1.2, 11.2, 1.2), ("upper part 4", -4.3, -4, 15.1, 180, 19, -6, 1.5, 4.9, 0.6),
        ("upper part 6", -6.1, 6.1, 10.2, -135, 85, -45, 2, 14.6, 2), ("upper part 7", -2.6, -4.4, 14.4, 179, 26, -6, 1.6, 4.4, 0.6),
    ],
    "campfire": [
        ("log 1", 0.3, 1.1, 1.7, 170, 40, 25, 0.8, 4.1, 0.7),
    ],
    "cauldron": [
        ("tripod 1", 0, 1.8, 5.2, 180, 65, 0, 0.8, 11.6, 0.8), ("tripod 2", -1.6, -0.9, 5.2, -60, 64, 0, 0.8, 11.6, 0.8), ("tripod 3", 1.6, -0.9, 5.2, 60, 64, 0, 0.8, 11.6, 0.8),
    ],
    "wagon-burnt": [
        ("wagon part 6", 7.6, 0.7, 1.1, 100, 23, 0, 0.7, 3.5, 0.7), ("wagon part 7", -0.1, -4.2, 4.4, 164, 30, -20, 0.6, 2.7, 0.6), ("wagon part 8", -2.4, -4.4, 4.7, -168, 27, -20, 0.6, 2.7, 0.6),
    ],
    "catapult-broken": [
        ("catapult part 1", 5.8, 7.3, 1.1, -12, 6, 22, 3.5, 3.5, 1.1),
    ],
    "debris-battle": [
        ("debris 2", 4.9, 2.2, 2.5, -56, 72, 21, 0.6, 5.2, 0.6), ("debris 3", -5, 2.8, 2.3, -59, 80, -38, 0.6, 4.7, 0.6), ("debris 4", 3, -2.6, 1.9, 91, 60, 19, 0.6, 4.4, 0.6),
        ("debris 10", -4.9, 0.5, 1.2, 85, 68, -24, 0.6, 3.1, 0.6), ("debris 11", -4.3, -3.3, 1.1, 131, 61, -24, 0.6, 3, 0.6),
    ],
    "spire-crown": [
        ("claw foot 1", -4.8, 4.4, 6.6, 47, 51, 0, 1, 10.3, 1.1), ("claw foot 2", 4.8, -4.4, 6.6, -132, 51, 0, 1, 10.3, 1.1), ("claw foot 3", 4.4, 4.8, 6.6, -42, 51, 0, 1, 10.3, 1.1),
        ("claw foot 8", -4.4, -4.8, 6.6, 137, 51, 0, 1, 10.3, 1.1), ("claw foot 9", 2.5, -4.6, 5.7, -164, 53, 0, 0.6, 2.3, 0.6), ("claw foot 10", -5.3, -2.7, 7.4, 107, 53, 0, 0.8, 8, 0.9),
        ("claw foot 11", 5.3, 2.7, 7.4, -73, 53, 0, 0.8, 8, 0.9), ("claw foot 12", -2.7, 5.3, 7.4, 17, 53, 0, 0.8, 8, 0.9),
    ],
    "scaffold-lift": [
        ("scaffold part 1", 6.4, 0, 6.5, 180, 39, 0, 0.8, 12.9, 0.6), ("scaffold part 3", -6.4, 0, 6.5, 180, 39, 0, 0.8, 12.9, 0.6), ("scaffold part 5", 7, 0, 6.5, 0, 39, 0, 0.8, 12.9, 0.6),
        ("scaffold part 6", -7, 0, 6.5, 0, 39, 0, 0.8, 12.9, 0.6), ("scaffold part 9", 6.4, 0, 27.3, -180, 39, 0, 0.8, 12.9, 0.6), ("scaffold part 10", -6.4, 0, 27.3, 180, 39, 0, 0.8, 12.9, 0.6),
    ],
    "fire-altar": [
        ("altar part 2", 2.8, 0, 4.5, -89, 40, 0, 0.9, 3.4, 1), ("altar part 3", -2.8, 0, 4.5, 91, 40, 0, 0.9, 3.4, 1),
    ],
    "catapult": [
        ("catapult part 2", 3.4, -11, 4.2, -162, 37, 33, 1.1, 3.3, 1.2),
    ],
    "drawbridge": [
        ("bridge part 4", -5.7, -11.8, 11.7, -15, 71, -31, 0.6, 16.6, 0.6), ("bridge part 5", 5.7, -11.8, 11.7, 15, 71, 0, 0.6, 16.7, 0.6),
    ],
}


def parts(key):
    return [Box(n, (x, y, round((z0 + z1) / 2, 3)), (w, d, round(z1 - z0, 3)), yaw=yaw) for n, x, y, yaw, w, d, z0, z1 in PART_BOXES.get(key, ())] \
        + [Box(n, (x, y, z), (w, d, h), yaw=yaw, pitch=pitch, roll=roll) for n, x, y, z, yaw, pitch, roll, w, d, h in LEAN_BOXES.get(key, ())]


F2, F3 = [(0, 0), (1, 0)], [(0, 0), (1, 0), (2, 0)]
_SHEET1, _SHEET2 = "robelior-design/buildings-orc.webp", "toyorc/orc-mountain-fortress.webp"
_LAVA_RULE = f"lava ports: bed z = {LAVA_BED}, half width {LAVA_HALF}, middle of a footprint side (same as ENV-610 and ENV-672 to 675 of the mountain kit on main)"


def modules():
    """id suffix -> dict: title, summary, cat, tags, size (visual w, d, h), cells (or None for a free prop), boxes, sockets, clear (volumes that must
    stay free of solids: x0, x1, y0, y1, z0, z1), barrier, walk (list of walkway groups; each group is a list of indices into sockets), crop, place."""
    m = {}

    def add(key, title, summary, cat, tags, size, boxes, cells=None, sockets=(), clear=(), barrier=False, walk=(), crop=None, place=None, sheet=1, stairs=False, stack=None, lane=None, draw=None, leaf=False):
        m[key] = dict(title=title, summary=summary, cat=cat, tags=tags, size=size, boxes=boxes + parts(key), cells=cells, sockets=list(sockets), clear=list(clear), barrier=barrier,
                      walk=[list(w) for w in walk], crop=crop, place=place or {}, sheet=sheet, stairs=stairs, stack=stack, lane=lane, draw=draw, leaf=leaf)

    one = [(0, 0)]
    # ---------------------------------------------------------------- ground
    g = {"ground": "flat terrain, top 0.6 above the ground plane", "maxSlopeDeg": 2, "goesWith": ["ground-ash-a", "ground-ash-b", "ground-path"]}
    tile = [A("ground", -8, 8, -8, 8, 0.0, 0.6)]
    add("ground-ash-a", "ash ground slabs", "16 stud ash ground tile of large irregular bevelled grey-brown slabs", "terrain", ["ground", "ash", "tile"], (16, 16, 1.1), tile, one, crop=(1085, 990, 1148, 1040), place=g)
    add("ground-ash-b", "trodden ash ground", "16 stud trodden ash tile: rough earth clods, embedded pebbles and small bone splinters", "terrain", ["ground", "ash", "tile"], (16, 16, 0.9), tile, one, crop=(1146, 990, 1208, 1040), place=g)
    add("ground-cracked", "cracked ash ground", "16 stud scorched tile of dark crust plates with glowing lava seams (separate glow mesh with dark red rims and amber core)", "terrain", ["ground", "ash", "lava", "tile"], (16, 16, 1.4), tile, one, crop=(1262, 985, 1318, 1040), place=g)
    add("ground-path", "trodden path", "16 stud path tile: warm brown trodden earth with flat step slabs, runs along Y, ash shoulders", "terrain", ["ground", "path", "tile"], (16, 16, 1.3), tile, one, crop=(1205, 990, 1262, 1040), place=g)
    add("ground-mound", "ash mound", "Low walkable ash mound with half buried slabs, bones and pebbles", "terrain", ["ground", "ash", "mound"], (14.1, 14.1, 2.3),
        [A("mound 1", -7.4, 7.4, -7.0, 7.0, 0, 0.75), A("mound 2", -5.6, 5.6, -5.2, 5.2, 0.75, 1.5), A("mound 3", -3.6, 3.6, -3.3, 3.3, 1.5, 2.2)], one, crop=(1146, 990, 1208, 1040),
        place={"ground": "flat ash ground", "maxSlopeDeg": 5, "goesWith": ["ground-ash-a", "bone-pile"]})
    # ---------------------------------------------------------------- nature
    n = {"ground": "ash or rock ground", "maxSlopeDeg": 20}
    add("rock-small", "small basalt rocks", "Cluster of chunky faceted violet-grey rocks with pebbles", "rock", ["rock", "basalt"], (7.6, 6.2, 3.7), [A("rocks", -3.0, 3.0, -2.2, 2.2, 0, 2.9)], crop=(1315, 985, 1372, 1040), place={**n, "density": {"per100x100": 4}})
    add("rock-spikes", "basalt spike cluster", "Fan of dark pointed basalt columns with lighter cut faces, a natural obstacle", "rock", ["rock", "basalt", "spikes"], (10.1, 8.2, 11), [A("spikes", -3.2, 3.2, -2.5, 2.5, 0, 4.6)], crop=(1448, 755, 1530, 795), sheet=2, place={**n, "density": {"per100x100": 2}})
    add("tree-dead-a", "dead tree, broad", "Leafless dead tree with a twisted thick trunk, root flare and forked pointed branches", "vegetation", ["tree", "dead"], (14.4, 9.1, 19.4), [A("trunk", -1.9, 1.9, -1.9, 1.9, 0, 11)], crop=(166, 975, 224, 1040), place={**n, "density": {"per100x100": 2}})
    add("tree-dead-b", "dead tree, leaning", "Leaning dead tree with a broken crown, snapped branch stumps and roots", "vegetation", ["tree", "dead"], (9.3, 8.1, 15.2), [A("trunk", -1.8, 1.8, -1.7, 1.7, 0, 9)], crop=(166, 975, 224, 1040), place={**n, "density": {"per100x100": 2}})
    add("tree-burnt", "burnt tree", "Charred snapped trunk with a splintered top, glowing ember cracks (separate glow mesh) and burnt branch stubs", "vegetation", ["tree", "burnt", "embers"], (8.4, 8.2, 15.4), [A("trunk", -1.8, 1.8, -1.8, 1.8, 0, 11)], crop=(166, 975, 224, 1040), place={**n, "density": {"per100x100": 1}})
    add("stump-axe", "stump with axe", "Chopping stump with root flare, year rings and a sunken iron axe, wood chips around", "prop", ["stump", "axe", "wood"], (6.6, 6.4, 6.1), [A("stump", -2.1, 2.1, -2.1, 2.1, 0, 2.7)], crop=(355, 985, 418, 1040), place={**n, "density": {"per100x100": 1}})
    add("log-fallen", "fallen dead tree", "Fallen dead trunk with branch stubs, torn roots at one end and a pale broken end", "vegetation", ["log", "dead", "wood"], (16.5, 7.4, 7.2), [A("log", -7.6, 6.6, -1.5, 1.5, 0, 3.1)], crop=(282, 980, 352, 1040), place={**n, "density": {"per100x100": 1}})
    # ---------------------------------------------------------------- palisade
    p = {"ground": "flat ground, fence line", "maxSlopeDeg": 5, "goesWith": ["palisade-straight", "palisade-corner", "palisade-gate", "spike-row"]}
    pw, pe = ("palisade", -8, 0, 0, 180), ("palisade", 8, 0, 0, 0)
    bar = [A("palisade", -8, 8, -PAL_T, PAL_T, 0, PAL_H)]
    add("palisade-straight", "palisade", "Palisade segment of seven thick round dark stakes with pale cut points, bound with tan rope to a rear rail", "structure", ["palisade", "fence", "modular"], (16.4, 4.5, 17), bar, one, [pw, pe], barrier=True, crop=(1010, 345, 1085, 420), place=p)
    add("palisade-tall", "tall palisade", "Tall palisade segment: two staggered rows of stakes up to 23 studs, two rope courses", "structure", ["palisade", "fence", "modular"], (16.4, 6.1, 23.2), [A("palisade", -8, 8, -1.6, 1.6, 0, 20)], one, [pw, pe], barrier=True, crop=(1095, 328, 1170, 420), place=p)
    add("palisade-corner", "palisade corner", "Palisade corner with a massive rope-bound corner post and a bone tusk; arms to the -X and the +Y edge", "structure", ["palisade", "fence", "corner", "modular"], (10.9, 11, 18.6),
        [A("palisade left", -8, PAL_T, -PAL_T, PAL_T, 0, PAL_H), A("palisade back", -PAL_T, PAL_T, PAL_T, 8, 0, PAL_H)], one, [pw, ("palisade", 0, 8, 0, 90)], barrier=True, crop=(934, 610, 975, 680), place=p)
    add("palisade-end", "palisade end", "Palisade end piece: stakes step down to a braced end post with skull, open end at +X", "structure", ["palisade", "fence", "modular"], (12.4, 5, 16.9), [A("palisade", -8, 3.4, -PAL_T, PAL_T, 0, PAL_H)], one, [pw], barrier=True, crop=(1036, 605, 1075, 680), place=p)
    add("palisade-gate", "palisade gate", "Wide open palisade gate: two timber gate towers on stone footings with banners and fire bowls, heavy beam arch with tusks, big tusked skull and a raised iron-tipped portcullis; passage 12 wide", "structure", ["palisade", "gate", "modular", "banner", "fire"], (32.4, 10.7, 28.9),
        [A("gate pier left", -13.8, -6.4, -3.2, 3.2, 0, 21.5), A("gate pier right", 6.4, 13.8, -3.2, 3.2, 0, 21.5), A("palisade left", -16, -13.8, -PAL_T, PAL_T, 0, PAL_H), A("palisade right", 13.8, 16, -PAL_T, PAL_T, 0, PAL_H),
         A("arch", -6.4, 6.4, -1.8, 1.8, 14.0, 19.5)], F2, [("palisade", -16, 0, 0, 180), ("palisade", 16, 0, 0, 0)], [(-GATE["half"], GATE["half"], -14, 14, 0.7, GATE["clear"])], barrier=True, crop=(1088, 97, 1442, 283), place=p)
    add("palisade-broken", "broken palisade", "Battle-damaged palisade: stakes still standing on the left, snapped and leaning stakes, a passable breach and low stubs on the right", "structure", ["palisade", "fence", "ruin", "modular"], (16.4, 9.2, 17),
        [A("palisade", -8, -1.6, -PAL_T, PAL_T, 0, PAL_H), A("palisade stubs", 3.6, 8, -PAL_T, PAL_T, 0, 3.6)], one, [pw, pe], [(-1.4, 1.9, -8, 8, 1.4, 12)], barrier=True, crop=(1010, 345, 1085, 420), place=p)
    add("spike-row", "spike row", "Low row of outward leaning pale-tipped stakes tied to a ground log", "structure", ["spikes", "fence", "defence"], (16, 6.6, 5.4), [A("spikes", -8, 8, -2.2, 1.6, 0, 3.7)], one, barrier=True, crop=(1330, 350, 1440, 420), place=p)
    add("cheval", "cheval de frise", "Cheval de frise: log axle with crossed pale-tipped spikes and rope bindings", "prop", ["spikes", "defence", "war"], (10.8, 5.8, 6), [A("cheval", -4.8, 4.8, -1.9, 1.9, 0, 3.7)], barrier=True, crop=(1330, 350, 1440, 420), place={**n, "goesWith": ["palisade-gate", "debris-battle"]})
    # ---------------------------------------------------------------- stonework
    s = {"ground": "flat ground, fence line", "maxSlopeDeg": 5, "goesWith": ["stonework-high", "stonework-spiked", "stonework-low"]}
    sw, se = ("stonework", -8, 0, 0, 180), ("stonework", 8, 0, 0, 0)
    add("stonework-low", "low orc stone wall", "Low heaped wall of big bevelled violet-grey blocks, stepped top", "structure", ["stone", "fence", "modular"], (16, 5.3, 5.2), [A("stonework", -8, 8, -1.8, 1.8, 0, 3.7)], one, [sw, se], barrier=True, crop=(738, 355, 822, 420), place=s)
    add("stonework-high", "high orc stone wall", "High wall of big bevelled violet-grey blocks with raised, irregular end blocks", "structure", ["stone", "fence", "modular"], (16, 5.5, 17.4), [A("stonework", -8, 8, -2, 2, 0, PAL_H)], one, [sw, se], barrier=True, crop=(828, 345, 910, 420), place=s)
    add("stonework-spiked", "spiked orc stone wall", "High wall of big bevelled violet-grey blocks crowned by five pale bone spikes set in the cap stones", "structure", ["stone", "fence", "spikes", "modular"], (16, 5.8, 20.5), [A("stonework", -8, 8, -2, 2, 0, PAL_H)], one, [sw, se], barrier=True, crop=(918, 333, 996, 420), place=s)
    # ---------------------------------------------------------------- fortress
    r = {"ground": "flat ground or flattened rock plateau on the 16 stud grid", "maxSlopeDeg": 2, "goesWith": ["rampart-straight", "rampart-tower", "rampart-gatehouse", "rampart-stairs", "platform"]}
    rw, re_ = ("rampart", -8, 0, 0, 180), ("rampart", 8, 0, 0, 0)
    ye = (PAR_Y + RAMP_Y1) / 2
    ww, wn = RAMP_Y1 - PAR_Y, 16.0
    merl = [A(f"merlon {i + 1}", x - 1.9, x + 1.9, -6, PAR_Y, PAR_Z, 21.6) for i, x in enumerate((-5.4, 5.4))]
    add("rampart-straight", "fortress rampart", "Basalt fortress wall, one 16 stud cell: battered plinth, big dark blocks, timber beam course, crenellated parapet with bone tusks, walkway at 16 open to the rear", "structure", ["rampart", "fortress", "basalt", "modular"], (16, 16.5, 24.6),
        [A("body", -8, 8, RAMP_Y0, RAMP_Y1, 0, WALK), A("parapet", -8, 8, RAMP_Y0, PAR_Y, WALK, PAR_Z)] + merl, one, [rw, re_, ("walk", -8, ye, WALK, 180, ww), ("walk", 8, ye, WALK, 0, ww), ("walk", 0, 8, WALK, 90, wn)],
        [(-8, 8, PAR_Y + 0.1, RAMP_Y1, WALK + 0.1, WALK + HEADROOM)], walk=[(2, 3, 4)], crop=(268, 705, 332, 795), sheet=2, place=r)
    add("rampart-broken", "breached fortress rampart", "Breached fortress wall: both ends keep the walkway, the middle has collapsed into a rubble gap 6.5 wide, broken beams and scorch marks", "structure", ["rampart", "fortress", "basalt", "ruin", "modular"], (16, 21.6, 24),
        [A("body left", -8, -3.2, RAMP_Y0, RAMP_Y1, 0, WALK), A("body right", 3.4, 8, RAMP_Y0, RAMP_Y1, 0, WALK), A("rubble", -3.2, 3.4, RAMP_Y0 + 1, RAMP_Y1 - 1, 0, 1.4), A("parapet left", -8, -4.4, RAMP_Y0, PAR_Y, WALK, PAR_Z), A("parapet right", 4.6, 8, RAMP_Y0, PAR_Y, WALK, PAR_Z)], one,
        [rw, re_, ("walk", -8, ye, WALK, 180, ww), ("walk", 8, ye, WALK, 0, ww)], [(-3.0, 1.8, -9, 3.6, 2.6, 24), (1.2, 3.2, 3.6, 10, 1.5, 5.2)], walk=[(2,), (3,)], crop=(330, 705, 445, 795), sheet=2, place=r)
    P = TOWER_POST
    posts = lambda x0, tag="": [A(f"post{tag} {i + 1}", x0 + sx * P - 0.9, x0 + sx * P + 0.9, sy * P - 0.9, sy * P + 0.9, WALK, TOWER_TOP0) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))]  # noqa: E731
    add("rampart-tower", "fortress corner tower", "Basalt corner tower: battered block base, open timber watch storey over the walkway, crenellated timber crown with tusks, red banners on both outer sides; walkway turns from -X to +Y", "structure", ["rampart", "fortress", "tower", "corner", "banner", "modular"], (21.2, 21.2, 38),
        [A("body", -8, 8, -8, 8, 0, WALK), A("parapet front", -8, 8, -8, -6.4, WALK, PAR_Z), A("parapet right", 6.4, 8, -6.4, 8, WALK, PAR_Z)] + posts(0.0) + [A("crown", -8, 8, -8, 8, TOWER_TOP0, TOWER_TOP1)], one,
        [rw, ("rampart", 0, 8, 0, 90), ("walk", -8, 0.7, WALK, 180, 10.4), ("walk", -0.7, 8, WALK, 90, 10.4)], [(-5.9, 5.9, -5.9, 5.9, WALK + 0.1, TOWER_TOP0 - 0.1), (-8, 5.9, PAR_Y, 5.9, WALK + 0.1, WALK + HEADROOM), (-5.9, -PAR_Y, -5.9, 8, WALK + 0.1, WALK + HEADROOM)], walk=[(2, 3)],
        crop=(338, 705, 455, 795), sheet=2, place=r)
    add("rampart-gatehouse", "fortress gatehouse", "Fortress gatehouse, three cells wide: basalt gate towers with timber crowns, black arch 12 wide, two giant horns and a tusked skull over the gate, large red banners, fire bowls, raised portcullis; walkway runs through at 16", "structure", ["rampart", "fortress", "gate", "banner", "fire", "modular"], (53.2, 24.2, 35.6),
        [A("gate block left", -24, -FORT["half"], -8, 8, 0, WALK), A("gate block right", FORT["half"], 24, -8, 8, 0, WALK), A("gate deck", -FORT["half"], FORT["half"], -8, 8, FORT["deck"], WALK), A("parapet", -24, 24, -8, -6.4, WALK, 21.2)]
        + posts(-16.0, " left") + posts(16.0, " right") + [A("crown left", -24, -8, -8, 8, TOWER_TOP0, TOWER_TOP1), A("crown right", 8, 24, -8, 8, TOWER_TOP0, TOWER_TOP1)], F3,
        [("rampart", -24, 0, 0, 180), ("rampart", 24, 0, 0, 0), ("walk", -24, 0.7, WALK, 180, 10.4), ("walk", 24, 0.7, WALK, 0, 10.4), ("walk", 0, 8, WALK, 90, 14.0)],
        [(-FORT["half"], FORT["half"], -20, 20, 0.7, FORT["clear"]), (-24, 24, PAR_Y, 5.9, WALK + 0.1, WALK + HEADROOM)], walk=[(2, 3, 4)], crop=(540, 705, 705, 795), sheet=2, place=r)
    add("rampart-stairs", "fortress stairs", "Broad basalt stairs, 16 up over 32, side kerbs with bone tusks; foot at -Y, top edge at +Y docks to any walkway edge at 16", "structure", ["rampart", "fortress", "stairs", "modular"], (17.3, 33.2, 19.5), _stair_boxes(), [(0, 0), (0, 1)],
        [("walk", 0, 16, WALK, 90, 13.0)], [(-6.4, 6.4, -23, -16.1, 0.7, 9)], walk=[(0,)], stairs=True, crop=(166, 630, 226, 680), place=r)
    add("platform", "timber platform", "Walkable timber platform, deck at 16: thick rope-bound posts on stone feet, cross braces, plank deck, corner tusks; every side docks to walkways, stairs or the rope bridge", "structure", ["platform", "timber", "modular"], (17.4, 17.4, 21.1),
        [A("deck", -8, 8, -8, 8, 14.8, WALK)] + [A(f"leg {i + 1}", sx * 6.9 - 1.1, sx * 6.9 + 1.1, sy * 6.9 - 1.1, sy * 6.9 + 1.1, 0, 14.8) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))]
        + [A(f"corner post {i + 1}", sx * 7.3 - 0.7, sx * 7.3 + 0.7, sy * 7.3 - 0.7, sy * 7.3 + 0.7, WALK, 19.4) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))], one,
        [("walk", 0, -8, WALK, 270, 13.0), ("walk", 8, 0, WALK, 0, 13.0), ("walk", 0, 8, WALK, 90, 13.0), ("walk", -8, 0, WALK, 180, 13.0)], [(-6.5, 6.5, -8, 8, WALK + 0.1, WALK + HEADROOM), (-8, 8, -6.5, 6.5, WALK + 0.1, WALK + HEADROOM)], walk=[(0, 1, 2, 3)], crop=(386, 615, 460, 680), place=r)
    add("rope-bridge", "rope bridge", "Hanging rope bridge over 32 studs with uneven planks, rope rails and tusked end posts; both ends at 16 dock to a platform or rampart", "structure", ["bridge", "rope", "modular"], (12, 33, 21.6), _bridge_boxes(), [(0, 0), (0, 1)],
        [("walk", 0, -16, WALK, 270, 8.0), ("walk", 0, 16, WALK, 90, 8.0)], [(-3.9, 3.9, -16, 16, WALK + 0.6, WALK + HEADROOM)], walk=[(0, 1)], crop=(1270, 615, 1360, 680),
        place={"ground": "spans a gap or lava channel up to 32 wide between two walkway edges at 16", "maxSlopeDeg": 0, "goesWith": ["platform", "rampart-stairs"]})
    # ---------------------------------------------------------------- towers
    w = {"ground": "flat ground beside a palisade or camp", "maxSlopeDeg": 5, "clearanceStuds": 3, "goesWith": ["palisade-straight", "tent-large", "campfire"], "density": {"per100x100": 1}}
    wt = [A("tower base", -5.8, 5.8, -5.8, 5.8, 0, 16.4), A("lookout", -8.8, 8.8, -8.8, 8.8, 16.4, 21.6), A("roof eaves", -9.8, 9.8, -9.8, 9.8, 25.4, 27.4), A("roof", -7.6, 7.6, -7.6, 7.6, 27.4, 33.0)]
    add("watchtower", "timber watchtower", "Splayed timber watchtower on stone footings: cross braces with rope, small dark door, lookout with fire bowl, ragged dark red roof, horns and a clan banner; the lookout is scenery (closed collider, no ladder)", "structure", ["watchtower", "timber", "banner", "fire"], (22.6, 22.9, 39.1), wt, [(0, 0)], crop=(516, 97, 742, 283), place=w)
    add("watchtower-stone", "stone-based watchtower", "Watchtower with a round-cornered violet-grey stone base, arrow slit, timber lookout and ragged red roof with horns; the lookout is scenery", "structure", ["watchtower", "stone", "timber"], (22.5, 22.3, 39), wt, [(0, 0)], crop=(625, 620, 680, 680), place=w)
    add("watchtower-burnt", "burnt watchtower ruin", "Burnt watchtower ruin: charred legs, collapsed lookout, hanging planks, torn cloth, glowing embers in the rubble", "structure", ["watchtower", "ruin", "burnt", "embers", "war"], (19, 18.5, 25), [A("ruin top", -5.8, 5.8, -5.8, 5.8, 8.5, 13.0)], [(0, 0)], crop=(338, 705, 455, 795), sheet=2, place=w)
    # ---------------------------------------------------------------- tents
    t = {"ground": "flat ash or earth ground", "maxSlopeDeg": 5, "clearanceStuds": 2, "goesWith": ["campfire", "crate-stack", "weapon-rack"], "density": {"per100x100": 3}}
    ang = math.degrees(math.atan2(10.4, 6.4))
    ln = math.hypot(10.4, 6.4)
    add("tent-small", "small clan tent", "Small ridge tent of ragged dark red hides over crossed poles, bone tips, skull at the gable, open front with tied back flaps, bed roll inside", "structure", ["tent", "camp", "cloth"], (15.6, 15.9, 14.2),
        [Box("cloth left", (-3.7, 0.4, 5.0), (0.6, 13.0, ln * 0.94), roll=90 - ang), Box("cloth right", (3.7, 0.4, 5.0), (0.6, 13.0, ln * 0.94), roll=-(90 - ang)), A("back cloth", -4.2, 4.2, 6.4, 7.0, 0, 7.6),
         A("front cloth left 1", -6.2, -1.9, -6.4, -5.7, 0, 3.2), A("front cloth left 2", -4.8, -1.85, -6.4, -5.7, 3.2, 6), A("front cloth right 1", 1.9, 6.2, -6.4, -5.7, 0, 3.2), A("front cloth right 2", 1.85, 4.8, -6.4, -5.7, 3.2, 6),
         A("sleeping roll", 1.9, 3.8, 2.7, 4.5, 0, 1.6)], clear=[(-1.8, 1.8, -11, 5.5, 0.7, 6.0)], crop=(1008, 764, 1056, 797), sheet=2, place=t)
    add("tent-large", "large war tent", "Large round war tent: hide screens between rope-bound posts, two-tier ragged dark red roof with bone tips and big horns, open front with skull, brazier light inside", "structure", ["tent", "camp", "cloth", "command"], (29.8, 28.7, 24.9), _tent_large_boxes() + [A("seat", -2.5, 2.5, 4.9, 7.9, 0, 1.8), A("seat back", -2.5, 2.5, 6.9, 7.9, 1.8, 4.5)], clear=[(-3.2, 3.2, -16, 4.8, 0.7, 8.0)], crop=(187, 97, 505, 283), place=t)
    add("tent-leanto", "lean-to shelter", "Lean-to with two forked front posts, a patched ragged hide roof down to the ground at the back, bed roll and supplies", "structure", ["tent", "camp", "shelter"], (14.9, 12.4, 11.9),
        [slope("hide roof", -7, 7, 4.8, -4.4, 0.6, 9.4, 0.6), A("post left", -6.7, -5.5, -4.6, -3.4, 0, 9.4), A("post right", 5.5, 6.7, -4.6, -3.4, 0, 9.4), A("supplies", 3.0, 6.0, 0.2, 3.0, 0, 2.6)], clear=[(-5.3, 5.3, -10, -2.4, 0.7, 6.2)], crop=(195, 748, 283, 808), place=t)
    add("market-stall", "orc market stall", "Orc market stall: rope-bound posts, red and cream striped ragged awning with bone tips, heavy counter with meat, skulls and pots, crates behind", "structure", ["market", "stall", "camp"], (14.4, 10.6, 12.8),
        [A("counter", -5.6, 5.6, -3.6, -1.0, 0, 3.8), A("post 1", -6.7, -5.7, -4.2, -3.2, 0, 9.0), A("post 2", 5.7, 6.7, -4.2, -3.2, 0, 9.0), A("post 3", -6.7, -5.7, 3.2, 4.2, 0, 11.0), A("post 4", 5.7, 6.7, 3.2, 4.2, 0, 11.0), slope("awning", -7, 7, -5.0, 4.4, 9.2, 11.6, 0.6)], crop=(20, 745, 113, 808),
        place={"ground": "camp square or road side", "maxSlopeDeg": 3, "clearanceStuds": 4, "goesWith": ["barrel", "sacks", "crate-stack"]})
    # ---------------------------------------------------------------- props
    c = {"ground": "camp ground", "maxSlopeDeg": 8, "clearanceStuds": 2, "goesWith": ["tent-small", "campfire", "clan-banner"]}

    def prop(key, title, summary, tags, size, boxes, crop, sheet=1, clear=(), extra=None):
        add(key, title, summary, "prop", tags, size, boxes, clear=clear, crop=crop, sheet=sheet, place={**c, **(extra or {})})
    prop("campfire", "campfire", "Campfire: ring of bevelled stones, crossed charred logs, glowing coals and layered flames from dark red to amber (separate glow mesh)", ["fire", "camp"], (8, 8.6, 7), [A("stones", -2.9, 2.9, -2.9, 2.9, 0, 1.6)], (390, 865, 456, 925))
    prop("fire-basket", "fire basket", "Standing iron fire basket on three bent legs with coals and layered flames", ["fire", "light", "iron"], (4, 4.4, 8.4), [A("basket", -1.5, 1.5, -1.5, 1.5, 0, 5.0)], (336, 868, 380, 925))
    prop("torch-post", "torch post", "Rope-bound torch post with iron cage and flame, stone foot", ["fire", "light", "torch"], (2.8, 2.8, 11.4), [A("post", -0.7, 0.7, -0.7, 0.7, 0, 8.6)], (294, 855, 324, 925))
    prop("totem", "clan totem", "Clan totem: three carved timber blocks with angry faces, rope bindings, tusked skull with great horns on top", ["totem", "skull", "clan"], (9.5, 5.2, 17.8), [A("totem", -1.9, 1.9, -1.9, 1.9, 0, 13.5)], (718, 857, 765, 925))
    prop("skull-post", "skull post", "Bone post with a tusked beast skull, rope wrap and hanging bone charms", ["skull", "bone", "marker"], (3.4, 3, 9.2), [A("post", -0.8, 0.8, -0.8, 0.8, 0, 8.4)], (782, 858, 840, 925))
    prop("bone-pile", "bone pile", "Heap of chunky bones, ribs and two tusked skulls", ["bones", "skull"], (6.5, 5.1, 3.5), [A("bones", -2.4, 2.4, -2.0, 2.0, 0, 2.0)], (782, 858, 840, 925))
    prop("ribcage", "giant ribcage", "Half buried giant beast skeleton: arching ribs, vertebrae and a big horned skull, walk-through", ["bones", "skeleton", "landmark"], (15, 21, 12.3),
         [A("skull", -2.4, 2.4, -9.4, -5.4, 0, 4.6)] + [A(f"rib {i + 1}", sg * 5.4 - 0.7, sg * 5.4 + 0.7, y - 0.6, y + 0.6, 0, 7.0) for i, (sg, y) in enumerate([(sg, y) for sg in (-1, 1) for y in (-2.6, 0.8, 4.2, 7.4)])], (782, 858, 840, 925), clear=[(-4.4, 4.4, -4.8, 9, 0.7, 7.0)], extra={"density": {"per100x100": 1}})
    prop("weapon-rack", "weapon rack", "Heavy timber rack with crude axes, a spear and a cleaver, tusked posts", ["weapons", "rack", "war"], (9.4, 3.8, 8.8), [A("rack", -3.9, 3.9, -1.2, 1.2, 0, 6.6)], (1015, 748, 1100, 808))
    prop("war-drum", "war drum", "War drum: dark red body with cream zigzag lacing, hide top, rope rims, two bone mallets and a tusked stand", ["drum", "war", "clan"], (5.4, 5.4, 6.2), [A("drum", -2.6, 2.6, -2.6, 2.6, 0, 4.8)], (854, 865, 912, 925))
    prop("gong", "war gong", "Brass gong with dark rim and boss in a rope-bound timber frame with tusks, mallet", ["gong", "war", "camp"], (10.5, 4, 10.2), [A("gong", -3.9, 3.9, -1.0, 1.0, 0, 8.2)], (928, 860, 992, 925))
    prop("clan-banner", "clan banner", "Tall clan banner: ragged dark red cloth with pale tusked skull on a rope-bound pole with bone-tipped crossbar", ["banner", "clan", "cloth"], (11.3, 3.4, 17.5), [A("pole", -0.7, 0.7, -0.4, 1.0, 0, 16.5)], (28, 875, 90, 925))
    prop("pennant-string", "pennant string", "Seven ragged red pennants on a sagging rope between two tusked poles, 16 studs apart", ["pennant", "cloth", "camp"], (18.2, 2.8, 13.6), [A("pole left", -8.6, -7.4, -0.6, 0.6, 0, 12.4), A("pole right", 7.4, 8.6, -0.6, 0.6, 0, 12.4)], (175, 868, 262, 925), clear=[(-7.2, 7.2, -4, 4, 0.7, 8.0)])
    prop("crate-stack", "crate stack", "Stack of three heavy framed crates with cross braces and rope", ["crate", "storage"], (7.4, 5.4, 7), [A("crates low", -3.4, 3.4, -2.2, 2.2, 0, 3.6), A("crate top", -1.6, 1.8, -1.6, 1.8, 3.6, 6.7)], (335, 750, 402, 808))
    prop("barrel", "barrel", "Squat stave barrel with iron hoops and a pale lid", ["barrel", "storage"], (3.9, 3.9, 4.6), [A("barrel", -1.6, 1.6, -1.6, 1.6, 0, 4.4)], (445, 750, 496, 808))
    prop("sacks", "sacks", "Three plump tied sacks, one open with red fruit", ["sack", "storage"], (6, 4.4, 4.2), [A("sacks", -2.5, 2.5, -1.7, 1.7, 0, 2.9)], (500, 752, 610, 808))
    prop("anvil", "anvil", "Iron anvil on a rope-bound stump with hammer", ["anvil", "smith", "iron"], (5.5, 4, 5.4), [A("anvil", -2.1, 2.1, -1.4, 1.4, 0, 4.4)], (1168, 870, 1216, 925))
    prop("cauldron", "cauldron on tripod", "Black cauldron with bubbling stew hanging on a rope-bound tripod over a small fire", ["cauldron", "fire", "camp"], (8.2, 7.9, 11.7), [A("cauldron", -2.3, 2.3, -2.3, 2.3, 0, 5.4)], (718, 750, 784, 808))
    prop("wagon-burnt", "burnt wagon", "Burnt and broken supply wagon: charred bed, one wheel off, torn cloth, arrows and glowing embers", ["wagon", "burnt", "war", "embers"], (17.8, 11.9, 9.6), [A("wagon", -6.0, 5.3, -3.2, 3.2, 0, 5.0)], (190, 748, 283, 808), extra={"goesWith": ["debris-battle", "cheval"]})
    prop("catapult-broken", "broken catapult", "Broken catapult: heavy frame on block wheels, snapped throwing arm with bowl, slack ropes, iron plates and stone shot", ["catapult", "siege", "war", "ruin"], (13.5, 21.7, 10.1), [A("frame", -3.8, 3.8, -7.0, 7.0, 0, 5.0)], (1305, 860, 1365, 925), extra={"goesWith": ["debris-battle", "rampart-broken"]})
    prop("debris-battle", "battlefield debris", "Battlefield debris: arrows and a spear stuck in the ground, broken shields, a cleaver, helmet, scorched planks and a torn banner", ["debris", "war", "weapons", "arrows"], (12.8, 11.1, 6.6), [], (1225, 865, 1290, 925), extra={"goesWith": ["wagon-burnt", "catapult-broken", "palisade-broken"]})
    # ---------------------------------------------------------------- lava
    lv = {"ground": "footprint on the 32 stud lava grid, bed 0.6 above the ground", "maxSlopeDeg": 0, "goesWith": ["platform", "rope-bridge"]}
    add("lava-tee", "lava channel tee", "Basalt-banked lava channel T junction, ports at the front, the back and the right side, crust plates, three nested glow tones; " + _LAVA_RULE, "terrain", ["lava", "channel", "volcano", "modular"], (32.6, 32.6, 10),
        [A("bed", -16, 16, -16, 16, 0, LAVA_BED), A("bank left", -15.5, -7.4, -16, 16, 0, 6.5), A("bank back right", 7.4, 16, 7.4, 16, 0, 6.5), A("bank front right", 7.4, 16, -16, -7.4, 0, 6.5),
         A("lava main", -7.4, 7.4, -16, 16, LAVA_BED, 2.6, hazard=True), A("lava branch", 7.4, 16, -7.4, 7.4, LAVA_BED, 2.6, hazard=True)], [(0, 0), (1, 0), (0, 1), (1, 1)],
        [("lava", 0, -16, LAVA_BED, 270), ("lava", 0, 16, LAVA_BED, 90), ("lava", 16, 0, LAVA_BED, 0)], crop=(1318, 755, 1448, 795), sheet=2, place=lv)
    add("lava-crust-end", "crusted lava end", "Dead end of a lava flow that has cooled to thick cracked crust plates with glowing seams, port at the back; " + _LAVA_RULE, "terrain", ["lava", "crust", "volcano", "modular"], (31, 16.6, 6.5),
        [A("bed", -15, 15, -8, 8, 0, LAVA_BED), A("bank left", -15, -7.4, -1.6, 8, 0, 3.6), A("bank right", 7.4, 15, -1.6, 8, 0, 3.6), A("crust", -11.5, 11.5, -7.6, -2, 0, 3.4), A("lava inflow", -7.4, 7.4, -2, 8, LAVA_BED, 2.6, hazard=True)], F2,
        [("lava", 0, 8, LAVA_BED, 90)], crop=(1318, 755, 1448, 795), sheet=2, place=lv)
    # ---------------------------------------------------------------- toy versions of the old env-ashlands-* and env-surprise-orc-* models (see MAPPING)
    spk, big = (1448, 755, 1530, 795), {**n, "maxSlopeDeg": 8, "clearanceStuds": 6, "density": {"per100x100": 1}}
    st = {**big, "ground": "flat rock or ash ground; the three spire modules stand on one another", "goesWith": ["spire-base", "spire-shaft", "spire-crown"]}
    add("spire-base", "obsidian spire crag", "Bottom of the obsidian forge spire (32 high seat): faceted basalt crag with glowing lava seams, obsidian shards, skull posts and a barred forge hearth at the front", "structure", ["spire", "obsidian", "landmark", "forge", "modular"], (39.3, 42.2, 35.9),
        [A("crag low", -9.5, 10, -7, 8.5, 0, 12), A("crag foot 1", -12, 11, -14.5, 14.5, 0, 6), A("crag foot 2", -12, 18.5, -9, 3, 0, 6), A("crag foot 3", -18, 14.5, 2, 7.5, 0, 6), A("crag high", -8.5, 8.5, -8.5, 8.5, 12, 32), A("hearth", -5.4, 5.4, -20.5, -14.5, 0, 10)], crop=spk, sheet=2, place=st, stack=dict(seat=32.0, bottom=None, top=6.6))
    add("spire-shaft", "obsidian spire shaft", "Middle of the obsidian forge spire (48 high seat): crooked faceted obsidian needle with side blades, glowing seams, iron bands and chains", "structure", ["spire", "obsidian", "landmark", "modular"], (16.9, 16.4, 48.1),
        [A("shaft foot 1", -6, 6, -1.5, 3, 0, 8), A("shaft foot 2", -4.3, 4.8, -4, 5, 0, 8), A("shaft foot 3", -2.5, 3, -6, 6.2, 0, 8), A("shaft low", -6, 6, -6, 6, 8, 24), A("shaft high", -4.4, 4.4, -4.4, 4.4, 24, 48)], crop=spk, sheet=2, place=st, stack=dict(seat=48.0, bottom=6.4, top=3.6))
    add("spire-crown", "obsidian spire crown", "Top of the obsidian forge spire: braced orc forge platform of timber and iron with a burning crucible, chains and six obsidian claws closing above it (scenery, not walkable)", "structure", ["spire", "obsidian", "landmark", "forge", "fire", "modular"], (19.9, 22.6, 36.3),
        [A("neck", -3.6, 3.6, -3.6, 3.6, 0, 9), A("crown", -9.6, 9.6, -9.6, 9.6, 9, 14), A("claws", -8, 8, -8, 8, 14, 33)], crop=spk, sheet=2, place=st, stack=dict(seat=None, bottom=3.4, top=None))
    add("obsidian-shards", "obsidian shards", "Crooked black-violet obsidian blades fanning out of a ring of basalt rubble", "rock", ["obsidian", "rock", "spikes"], (16.4, 19.2, 18.4), [A("shards 1", -5.5, 4.5, -3, 4.5, 0, 4), A("shards 2", -2, 5, -4.5, 1.5, 0, 4)], crop=spk, sheet=2, place={**n, "density": {"per100x100": 1}})
    add("basalt-columns", "basalt columns", "Cluster of hexagonal basalt columns in cracked drums with pale cut tops, stepping down from one tall group, and a fallen broken column", "rock", ["basalt", "rock", "columns", "landmark"], (27.7, 29.7, 21.1),
        [A("columns core", -4.5, 4, -1, 3.5, 0, 16), A("columns middle 1", -7, 7, -2, 5, 0, 9), A("columns middle 2", -4.5, 4.5, -3.5, 7, 0, 9), A("columns foot 1", -7, 4.5, -5.5, 8.5, 0, 4.5), A("columns foot 2", -7.5, 7.5, -3, 5, 0, 4.5)], crop=(1315, 985, 1372, 1040), place={**n, "density": {"per100x100": 1}})
    add("ash-boulder", "ash-covered boulder", "Large faceted boulder with pale ash lying on every upper face, two satellites and a low ash drift", "rock", ["boulder", "rock", "ash"], (19, 15.5, 7.4), [A("boulder 1", -4.5, 3.5, -3.5, 4, 0, 5.6), A("boulder 2", -6, 4.5, -2.5, 2.5, 0, 5.6), A("boulder foot 1", -5.5, 6, -4.5, 3, 0, 3), A("boulder foot 2", -3, 4, -5, 5.5, 0, 3)], crop=(1315, 985, 1372, 1040), place={**n, "density": {"per100x100": 2}})
    add("lava-crust-rock", "lava crust rock", "Hump of cooled lava: thick broken crust plates over glowing seams (dark red rims, amber core), basalt boulders at the edge; seams are visual only", "rock", ["lava", "crust", "rock"], (22.8, 16.9, 3.8), [A("crust", -7.8, 7.8, -5.6, 5.6, 0, 2.2)], crop=(1262, 985, 1318, 1040), place={**n, "density": {"per100x100": 1}})
    prop("pyre", "pyre", "Unlit pyre: cross-stacked charred logs over a bed of embers, a rope-bound post with crossbar and tusked skull, stone ring", ["pyre", "fire", "camp", "skull", "embers"], (15.8, 16.6, 12.2), [A("logs", -5.0, 5.0, -5.0, 5.0, 0, 4.6), A("post", -0.8, 0.8, -0.8, 0.8, 4.6, 11.4)], (390, 865, 456, 925))
    prop("war-table", "war table", "Heavy trestle war table with a hide map, clan markers, two daggers, a skull cup and a candle stub, log benches at both ends", ["table", "war", "interior-prop"], (12.5, 4.9, 4.8), [A("table", -4.4, 4.4, -2.4, 2.4, 0, 3.2), A("bench left", -6.2, -4.8, -2.3, 2.3, 0, 1.7), A("bench right", 4.8, 6.2, -2.3, 2.3, 0, 1.7)], (1190, 750, 1305, 808), extra={"ground": "tent, longhouse or camp ground"})
    prop("siege-ram", "siege ram", "Roofed siege ram on six block wheels: hanging trunk with a horned iron beast head, rope slings, ragged red hide roof with bone tips", ["siege", "ram", "war"], (11.5, 33.6, 14), [A("ram chassis", -4.4, 4.4, -11.6, 14.4, 0, 4), A("ram trunk", -2.2, 2.2, -11.6, 14.4, 4, 8.5), A("ram roof", -4.8, 4.8, -11.6, 14.4, 8.5, 12.4)], (15, 490, 110, 545), extra={"goesWith": ["catapult", "cheval"], "density": {"per100x100": 1}})
    prop("scaffold-lift", "scaffold lift", "Timber scaffold with braces on stone feet, great hoist wheel, chains and a hanging lift deck loaded with crates at 16, clan banner; free to walk through below, the deck is scenery", ["scaffold", "lift", "timber", "banner"], (17.5, 14.1, 39.2),
         [A(f"post {i + 1}", sx * 6.7 - 1.0, sx * 6.7 + 1.0, sy * 5.0 - 1.0, sy * 5.0 + 1.0, 0, 33) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))] + [A("lift deck", -4.6, 4.6, -3.6, 3.6, 15.0, 19.4), A("head frame", -7.6, 7.6, -6.0, 6.0, 31.4, 33.4)],
         (478, 705, 532, 795), sheet=2, clear=[(-5.4, 5.4, -7, 7, 0.7, 14.0)], extra={"goesWith": ["platform", "rampart-straight"], "density": {"per100x100": 1}})
    ring_ = [(math.radians(90 + 40 * i), 14.4 + (0.6 if i % 2 else -0.4)) for i in range(9)]
    prop("obsidian-ring", "obsidian ring", "Ritual ring of nine leaning obsidian monoliths round a basalt pedestal with a glowing ember crystal, glowing seams in the ground; open between the stones", ["obsidian", "ritual", "landmark"], (36.3, 35.3, 17),
         [A("pedestal", -2.8, 2.8, -2.8, 2.8, 0, 6.2)] + [Box(f"stone {i + 1}", (q * math.cos(a), q * math.sin(a), 5.5), (3.2, 2.6, 11.0), yaw=math.degrees(a) + 90) for i, (a, q) in enumerate(ring_)], spk, sheet=2, extra={**big, "goesWith": ["obsidian-shards", "fire-altar"]})
    prop("prison-cage", "prison cage", "Square prison cage: thick iron bars in a rope-bound timber frame, padlocked door at the front, spiked top, bones and a skull inside", ["cage", "prison", "iron", "bones"], (10.6, 11.1, 15.8), [A("cage", -4.9, 4.9, -4.9, 4.9, 0, 12.2)], (1020, 495, 1085, 550))
    prop("gibbet-cage", "gibbet cage", "Gibbet: rope-bound post in a stone cairn, braced arm and a hanging iron cage with a skull, scattered bones", ["cage", "gibbet", "bones", "marker"], (13.6, 7.3, 20.4), [A("post", -4.1, -1.9, -1.1, 1.1, 0, 18.6), A("cairn", -5.8, -0.2, -2.6, 2.6, 0, 2.4), A("cage", 1.5, 5.3, -1.9, 1.9, 9.0, 15.0)], (1305, 860, 1365, 925))
    gh, gc = IRON_GATE["half"], IRON_GATE["clear"]
    add("iron-gate", "iron gate", "Landmark gate of two unequal basalt towers with iron bands and spiked crowns, lintel with giant horned skull, raised iron portcullis on chains, stake wings, banners and fire bowls; lane 20 wide and 17 high stays open", "structure", ["gate", "iron", "basalt", "landmark", "banner", "fire"], (62.4, 19.6, 39.8),
        [A("gate tower left", -23.0, -gh, -6.8, 6.8, 0, 33.5), A("gate tower right", gh, 23.0, -6.8, 6.8, 0, 28.5), A("stakes left", -30.8, -23.0, -PAL_T, PAL_T, 0, PAL_H), A("stakes right", 23.0, 30.8, -PAL_T, PAL_T, 0, PAL_H), A("lintel", -gh, gh, -3.0, 3.0, gc + 0.4, 26.0)],
        clear=[(-gh, gh, -9.9, 9.9, 0.7, gc)], barrier=True, lane=IRON_GATE["lane"], crop=(540, 705, 705, 795), sheet=2, place={"ground": "flat ground or road", "maxSlopeDeg": 3, "clearanceStuds": 4, "goesWith": ["ground-path", "stonework-spiked", "clan-banner"], "density": {"per100x100": 1}})
    prop("loot-chest", "orc loot chest", "Crude timber chest with a rounded lid, studded iron straps, rope and a tusked bone latch at the front", ["chest", "loot", "storage", "interior-prop"], (4.8, 3.5, 3.2), [A("chest", -2.1, 2.1, -1.3, 1.3, 0, 3.1)], (280, 765, 330, 808), extra={"ground": "camp ground or interior", "clearanceStuds": 3})
    prop("giant-skull", "giant skull", "Half buried giant tusked skull with one broken horn, embers glowing deep in the eye sockets, cracks, rubble and small bones round it", ["skull", "bones", "landmark", "embers"], (33.4, 31.3, 25.1), [A("skull", -8.6, 8.6, -5, 9, 0, 17), A("cheekbones", -11.5, 11.5, -5, 1.5, 0, 6), A("skull rear", -7, 5, 9, 10.5, 0, 6)], (718, 857, 765, 925), extra=big)
    prop("fire-altar", "fire altar", "Fire altar on a two-step octagonal basalt dais: great iron fire bowl on a carved pedestal, four pillars with tusked skulls and a dark red blood channel; the dais is walkable in steps of 0.8", ["altar", "fire", "ritual", "skull"], (20.9, 20.6, 13.7),
         [A("dais 1", -8.4, 8.4, -8.4, 8.4, 0, 0.8), A("dais 2", -6.8, 6.8, -6.8, 6.8, 0.8, 1.6), A("pedestal", -2.3, 2.3, -2.3, 2.3, 1.6, 7.4)] + [A(f"pillar {i + 1}", sx * 5.9 - 1.0, sx * 5.9 + 1.0, sy * 5.9 - 1.0, sy * 5.9 + 1.0, 1.6, 9.0) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))],
         (636, 752, 708, 808), clear=[(-4.6, 4.6, -10, -2.6, 1.7, 9)], extra={**big, "goesWith": ["obsidian-ring", "totem"]})
    prop("forge-pit", "forge pit", "Open orc forge: stone-ringed coal pit with layered fire, timber gantry with chain and hook, hide bellows, anvil on a stump, quench barrel and raw blades", ["forge", "fire", "smith", "camp"], (23, 17.3, 10.3),
         [A("pit rim", -5.4, 5.4, -4.6, 5.6, 0, 1.9), A("gantry left", -7.5, -6.1, -0.2, 1.2, 0, 8.6), A("gantry right", 6.1, 7.5, -0.2, 1.2, 0, 8.6), A("bellows", -11.4, -7.6, -2.6, 2.2, 0, 2.6), A("anvil", 7.7, 11.3, -5.6, -3.2, 0, 4.0), A("quench barrel", 8.0, 11.0, 3.4, 6.4, 0, 3.7)], (788, 752, 860, 808), extra={"goesWith": ["weapon-rack", "tent-leanto"], "density": {"per100x100": 1}})
    add("ash-cave-mouth", "ash cave mouth", "Basalt cliff with an open cave alcove 12 wide and 17 deep behind a gate of giant tusks and teeth, lava glow at the back (non-solid hazard) and a smoking ember vent beside it", "rock", ["cave", "basalt", "tusks", "lava", "landmark"], (48.6, 29.2, 25),
        [A("cliff left 1", -14.5, -6, -4, 13.5, 0, 15.5), A("cliff left 2", -17.5, -14.5, 6.5, 13, 0, 15.5), A("cliff left foot 1", -20.5, -6.5, -5.5, 12, 0, 6), A("cliff left foot 2", -22.5, -6, -4, 9, 0, 6),
         A("cliff right 1", 6, 14.5, -4, 6.5, 0, 15.5), A("cliff right 2", 6, 16, 6.5, 13, 0, 15.5), A("cliff right foot", 6.5, 22, -4.5, 10.5, 0, 6), A("cliff top", -14, 14, -6.0, 13.6, 12.4, 21.5), A("cliff back", -6.2, 6.2, 10.4, 13.6, 0, 12.4), A("vent", 12.2, 17.8, -12.6, -7.4, 0, 2.6), A("lava pool", -5.8, 5.8, 6.4, 10.4, 0, 1.2, hazard=True)],
        clear=[(-5.4, 5.4, -14, 6.4, 0.7, 11.6)], crop=(1462, 705, 1525, 750), sheet=2, place={**big, "ground": "against a slope or cliff, front clear", "goesWith": ["basalt-columns", "rock-spikes", "ground-cracked"]})
    rim_ = [i for i in range(12) if i != 0]
    prop("bone-pit", "bone pit", "Sunken-looking bone pit: ring of basalt rubble and ash, trodden bed with bones, skulls and a dark blood stain, circle of giant rib arches, plank ramp through the gap at the front", ["bones", "pit", "skull", "landmark"], (31, 32.8, 15.7),
         [A("pit bed", -11.0, 11.0, -11.0, 11.0, 0, 0.6), slope("plank ramp", -2.7, 2.7, -16.6, -11.0, 0.0, 0.6, 0.3)] + [Box(f"rim {i}", (13.4 * math.sin(math.radians(30 * i)), -13.4 * math.cos(math.radians(30 * i)), 1.5), (6.4, 2.6, 3.0), yaw=30 * i) for i in rim_],
         (782, 858, 840, 925), clear=[(-2.6, 2.6, -17, -11, 1.0, 9), (-5.6, 5.6, -8, 1.4, 0.8, 9), (-2.2, 2.4, 1.4, 6.6, 0.8, 9)], extra={**big, "goesWith": ["ribcage", "bone-pile", "skull-post"]})
    prop("catapult", "catapult", "Intact orc catapult throwing towards the front: heavy frame on four block wheels, rope torsion drum, drawn-back throwing arm with iron bowl and boulder, padded stop beam, winch, tusks and stone shot", ["catapult", "siege", "war"], (10.3, 23.5, 20.7), [A("frame", -4.6, 4.6, -9.4, 9.6, 0, 5.0), A("uprights", -3.9, 3.9, -3.4, 1.0, 5.0, 13.4)], (1305, 860, 1365, 925), extra={"goesWith": ["siege-ram", "cheval"], "density": {"per100x100": 1}})
    add("spiked-tower", "spiked tower", "Landmark tower: four stepped storeys of dark basalt with iron bands and radiating iron spikes, studded iron door, long clan banner, flared crown of tusks and a burning brazier; closed scenery", "structure", ["tower", "basalt", "iron", "spikes", "banner", "fire", "landmark"], (28.8, 28.8, 56.7),
        [A("tower low", -9.8, 9.8, -9.8, 9.8, 0, 15.4), A("tower porch", -5, 5, -11.8, -9.8, 0, 12), A("tower foot", -11, 11, -11.5, -2.5, 0, 6), A("tower middle", -8.6, 8.6, -8.6, 8.6, 15.4, 39), A("tower crown", -9.4, 9.4, -9.4, 9.4, 39, 47)], crop=(625, 620, 680, 680), place={**big, "maxSlopeDeg": 5, "goesWith": ["rampart-straight", "palisade-tall", "clan-banner"]})
    add("grass-scorched", "scorched grass patch", "Flat scorched earth patch with charred grass tufts, straw-coloured tips, burnt sticks and pebbles; walk over it, no collision", "vegetation", ["grass", "scorched", "burnt", "ground"], (16.9, 16, 1.8), [], crop=(668, 990, 712, 1040), place={**n, "maxSlopeDeg": 5, "density": {"per100x100": 4}})
    # ---------------------------------------------------------------- volcano gorge set (GORGE)
    def acc(key, title, summary, cat, tags, size, boxes, crop, extra, sheet=1, **kw):
        add(key, title, summary, cat, tags, size, boxes, crop=crop, sheet=sheet, place={**n, **extra}, **kw)
    pathside = {"ground": "beside a path or on a flat rock ledge", "maxSlopeDeg": 8, "clearanceStuds": 1}
    acc("lantern-post", "stone lantern post", "Path light: dark bronze lantern with roof and framed panes in two amber tones on a tapered grey stone post", "prop", ["lantern", "light", "stone", "path"], (3.4, 3.4, 9.3), [A("post", -1.35, 1.35, -1.35, 1.35, 0, 8.2)], (294, 855, 324, 925),
        {**pathside, "goesWith": ["ground-path", "rope-railing", "drawbridge"], "density": {"per100x100": 3}})
    cr = {**n, "clearanceStuds": 1, "goesWith": ["rock-small", "basalt-columns", "grass-dry-a"], "density": {"per100x100": 3}}
    acc("crystal-red-a", "small red crystals, upright", "Small accent cluster of three to five upright red crystals with bright cut faces on a dark rock foot; not glowing", "rock", ["crystal", "red", "accent"], (6.7, 5.9, 4.7), [A("crystals", -1.9, 1.9, -1.7, 1.7, 0, 3.4)], spk, cr, sheet=2)
    acc("crystal-red-b", "small red crystals, pair", "Small accent of one tall and one leaning red crystal with a splinter between low rocks; not glowing", "rock", ["crystal", "red", "accent"], (6.0, 4.0, 5.0), [A("crystals", -1.8, 1.6, -1.3, 1.3, 0, 3.4)], spk, cr, sheet=2)
    acc("crystal-red-c", "small red crystals, fan", "Low fan of seven short red crystals spreading from a crack between dark stones; not glowing", "rock", ["crystal", "red", "accent"], (6.2, 4.2, 2.9), [A("crystals", -1.9, 1.9, -1.4, 1.4, 0, 2.2)], spk, cr, sheet=2)
    gr = {**n, "maxSlopeDeg": 25, "goesWith": ["rock-small", "crystal-red-a", "ground-path"], "density": {"per100x100": 8}}
    acc("grass-dry-a", "dry grass tuft", "Single tuft of broad pointed dry grass blades in strong yellow, unlike the charred tufts of the scorched patch; no collision", "vegetation", ["grass", "dry", "yellow"], (3.9, 3.8, 2.6), [], (668, 990, 712, 1040), gr)
    acc("grass-dry-b", "dry grass patch", "Three yellow dry grass tufts of different height on a thin patch of ochre turf; no collision", "vegetation", ["grass", "dry", "yellow", "ground"], (6.5, 5.1, 2.4), [], (668, 990, 712, 1040), gr)
    acc("drawbridge", "drawbridge over a lava channel", "Drawbridge frame, one path cell wide and two deep, with its own piece of lava channel below: stone abutments with steps, two timber masts with iron bands and pulleys, stay ropes; the deck is the separate leaf drawbridge-deck on a horizontal hinge; " + _LAVA_RULE, "structure",
        ["bridge", "drawbridge", "lava", "gate", "modular"], (16.6, 32, 21.2), _drawbridge_boxes(), (1270, 615, 1360, 680), {"ground": "path crossing a lava channel; the channel runs along X, the path along Y, hinge and masts on the front side", "maxSlopeDeg": 0, "goesWith": ["winch", "ground-path", "lantern-post", "drawbridge-deck"]},
        cells=[(0, 0), (0, 1)], sockets=[("lava", -8, 0, LAVA_BED, 180), ("lava", 8, 0, LAVA_BED, 0)], clear=[(-4.4, 4.4, -10.3, 10.3, DRAW["z"] + 0.1, DRAW["z"] + HEADROOM)], draw=dict(DRAW))
    dl, dh, dt = DRAW["length"], DRAW["half"], DRAW["t"]
    acc("drawbridge-deck", "drawbridge deck", "Turning deck of the drawbridge: cross planks between two heavy side beams with iron corner caps and rope rings; pivot on the hinge line at the top edge of its root, lies along +Y", "structure", ["bridge", "drawbridge", "leaf", "openable"], (9.0, 15.0, 1.0), [A("deck", -dh, dh, 0, dl, -dt, 0)], (1270, 615, 1360, 680),
        {"ground": "only as the leaf of env-toyorc-drawbridge", "maxSlopeDeg": 0, "goesWith": ["drawbridge"]}, leaf=True)
    acc("winch", "bridge winch", "Hand winch on a stone plinth: rope drum with iron flanges between two iron-shod timber posts, crank with a wooden grip on the right side", "prop", ["winch", "rope", "drawbridge", "interact"], (8.2, 4.2, 6.4), [A("plinth", -3.6, 2.8, -1.9, 1.9, 0, 1.4), A("winch", -3.4, 2.6, -1.4, 1.4, 1.4, 6.2)], (478, 705, 532, 795),
        {**pathside, "clearanceStuds": 3, "goesWith": ["drawbridge", "ground-path"]}, sheet=2)
    rl = {"ground": "edge of a path or ledge, 16 stud grid", "maxSlopeDeg": 3, "goesWith": ["rope-railing", "rope-railing-end", "lantern-post", "ground-path"]}
    acc("rope-railing", "rope railing", "Path railing, one 16 stud cell: stone post in the middle, thick twisted rope sagging to both cell edges, low kerb stones", "structure", ["railing", "rope", "fence", "modular"], (16.0, 2.6, 4.6), [A("railing", -8, 8, -0.9, 0.9, 0, 3.7)], (1270, 615, 1360, 680), rl,
        cells=one, sockets=[("railing", -8, 0, 0, 180), ("railing", 8, 0, 0, 0)], barrier=True)
    acc("rope-railing-end", "rope railing end", "End piece of the rope railing: stone post with the rope running to the -X edge only, open end at +X", "structure", ["railing", "rope", "fence", "modular"], (9.4, 2.6, 4.6), [A("railing", -8, 1.2, -0.9, 0.9, 0, 3.7)], (1270, 615, 1360, 680), rl,
        cells=one, sockets=[("railing", -8, 0, 0, 180)], barrier=True)
    acc("sulfur-vent", "sulfur vent", "Low basalt vent cone with a dark hole, thick yellow sulfur crust dripping from the rim and crust plates around the foot; steam is a particle effect to add in the game", "rock", ["vent", "sulfur", "volcano", "basalt"], (10.1, 8.7, 3.8), [A("vent low", -3.6, 3.6, -3.4, 3.4, 0, 1.7), A("vent high", -2.3, 2.3, -2.3, 2.3, 1.7, 3.6)], (1262, 985, 1318, 1040),
        {**n, "maxSlopeDeg": 8, "clearanceStuds": 2, "goesWith": ["ground-cracked", "rock-small"], "density": {"per100x100": 1}})
    return m


GORGE = ("lantern-post", "crystal-red-a", "crystal-red-b", "crystal-red-c", "grass-dry-a", "grass-dry-b", "drawbridge", "drawbridge-deck", "winch", "rope-railing", "rope-railing-end", "sulfur-vent")


# ------------------------------------------------------------------ old models -> this kit
# (old id, new keys, offset, status, note). offset = position of the new pivot in the frame of the old model (Blender x, y, studs; z = 0): new position =
# old position + offset turned by the old yaw. Status: drop-in = same role, fits the old place, at least 2/3 of the old height, no neighbour has to move.
DROP, RELAY, NONE, EXCL = "drop-in", "needs re-layout", "no replacement yet", "excluded"
VEG = "vegetation session"
MAPPING = [
    ("env-ashlands-ash-boulder", ["ash-boulder"], (0, 0), DROP, ""),
    ("env-ashlands-banner-post", ["clan-banner"], (0, 0), DROP, "3.7 narrower"),
    ("env-ashlands-basalt-columns", ["basalt-columns"], (0, 0), DROP, ""),
    ("env-ashlands-bone-spike-fence", ["spike-row"], (8, 0), RELAY, "same 16 stud length but only 5.4 high; palisade-straight where a high fence is wanted"),
    ("env-ashlands-dead-tree-a", ["tree-dead-a"], (0, 0), RELAY, "less than half the height; place more trees"),
    ("env-ashlands-dead-tree-b", ["tree-burnt"], (0, 0), RELAY, "smaller, without the fallen splinter"),
    ("env-ashlands-fortress-corner-tower", ["rampart-tower"], (16, 16), RELAY, "old walkway at 30, new at 16"),
    ("env-ashlands-fortress-gatehouse", ["rampart-gatehouse"], (24, 16), RELAY, "old walkway at 30, new at 16; new passage is open"),
    ("env-ashlands-fortress-gatehouse-broken", [], None, NONE, "owner: this kit, not commissioned; rampart-broken covers only a breached wall cell"),
    ("env-ashlands-fortress-palisade-corner", ["palisade-corner"], (16, 16), RELAY, "one 16 stud cell instead of two"),
    ("env-ashlands-fortress-palisade-end", ["palisade-end"], (8, 16), RELAY, "one 16 stud cell instead of two"),
    ("env-ashlands-fortress-spike-row", ["spike-row"], (8, 5), RELAY, "same length, 5.4 instead of 12.5 high"),
    ("env-ashlands-fortress-wall", ["rampart-straight"], (24, 16), RELAY, "three pieces at offsets x 8, 24, 40; walkway at 16 instead of 30"),
    ("env-ashlands-fortress-wall-broken", ["rampart-broken"], (24, 16), RELAY, "with rampart-straight at x 8 and 40"),
    ("env-ashlands-fortress-wall-stair", ["rampart-straight", "rampart-stairs"], (24, 16), RELAY, "three wall pieces; the stairs dock from behind and need 32 studs of depth"),
    ("env-ashlands-hide-tent", ["tent-small"], (0, 0), DROP, ""),
    ("env-ashlands-lava-bank", [], None, EXCL, "mountain kit lava, ENV-610 and 672 to 675, on main: assets/catalog/roblox-volcano-asset-ids.md"),
    ("env-ashlands-lava-crust-rock", ["lava-crust-rock"], (0, 0), DROP, ""),
    ("env-ashlands-obsidian-shards", ["obsidian-shards"], (0, 0), DROP, ""),
    ("env-ashlands-obsidian-spire", ["spire-base", "spire-shaft", "spire-crown"], (24.7, 23.7), DROP, "three modules at z 0, 32 and 80 (composition `spire`)"),
    ("env-ashlands-pyre", ["pyre"], (0, 0), DROP, ""),
    ("env-ashlands-volcano-cone", [], None, EXCL, "volcano session"),
    ("env-ashlands-volcano-rim", [], None, EXCL, "volcano session"),
    ("env-ashlands-war-drum", ["war-drum"], (0, 0), DROP, ""),
    ("env-ashlands-war-gate", ["palisade-gate", "palisade-tall", "watchtower"], (72, 16), RELAY, "offset of the gate; wings from palisade pieces, watch platform as watchtower"),
    ("env-surprise-orc-armoury-rack", ["weapon-rack"], (0, 0), DROP, "2 deeper: keep 1 stud from a wall behind it"),
    ("env-surprise-orc-ash-cave-mouth", ["ash-cave-mouth"], (0, 0), DROP, "alcove is now open, old collider was closed"),
    ("env-surprise-orc-barrel", ["barrel"], (0, 0), DROP, ""),
    ("env-surprise-orc-bone-pit", ["bone-pit"], (0, 0), DROP, "ramp now at the front, old ramp at the left"),
    ("env-surprise-orc-burnt-wagon", ["wagon-burnt"], (0, 0), RELAY, "long axis along x instead of y: turn by 90 degrees; shorter"),
    ("env-surprise-orc-catapult", ["catapult"], (0, -1.3), DROP, "arm drawn back, old arm leaned to the front"),
    ("env-surprise-orc-fire-altar", ["fire-altar"], (0, 0), DROP, ""),
    ("env-surprise-orc-forge-pit", ["forge-pit"], (0, 0), DROP, ""),
    ("env-surprise-orc-giant-skull", ["giant-skull"], (0, 0), DROP, ""),
    ("env-surprise-orc-gibbet-cage", ["gibbet-cage"], (3, 0), DROP, "post stays in place"),
    ("env-surprise-orc-iron-gate", ["iron-gate"], (0, 0), DROP, "lane centred and always open; old lane centre about x -1.5"),
    ("env-surprise-orc-loot-chest", ["loot-chest"], (0, 0), DROP, ""),
    ("env-surprise-orc-obsidian-ring", ["obsidian-ring"], (0, 0), DROP, ""),
    ("env-surprise-orc-prison-cage", ["prison-cage"], (0, 0), DROP, ""),
    ("env-surprise-orc-raider-tent", ["tent-small", "crate-stack", "barrel", "campfire"], (0, 0), RELAY, "old model is a whole camp corner; set the props one by one"),
    ("env-surprise-orc-scaffold-lift", ["scaffold-lift"], (0, 0), DROP, "free to walk through below, old collider was closed"),
    ("env-surprise-orc-siege-ram", ["siege-ram"], (0, -0.9), DROP, ""),
    ("env-surprise-orc-skull-totem", ["totem"], (0, 0), DROP, "6 lower and narrower"),
    ("env-surprise-orc-spiked-tower", ["spiked-tower"], (0, 0), DROP, ""),
    ("env-surprise-orc-war-brazier", ["fire-basket"], (0, 0), DROP, "smaller, 8.4 instead of 11.7 high"),
    ("env-surprise-orc-war-table", ["war-table"], (0, 0), DROP, ""),
    ("env-veg-bldg-ash-creeper-wall", ["vine-wall-a"], (0, 0), DROP, "4 narrower: one 16 stud cell; no collider, hangs on the piece behind it; variant vine-wall-b"),
    ("env-veg-charred-roots", ["root-arch"], (0, 0), RELAY, "a 17 high arch as a landmark instead of a flat root patch: not for scattering, place single ones by hand"),
    ("env-veg-ember-crystal", ["crystal-red-a"], (0, 0), DROP, "red and not glowing instead of orange-gold; variants crystal-red-b and crystal-red-c"),
    ("env-veg-fire-cap-a", ["fungus-ember-a"], (0, 0), DROP, "1 higher"),
    ("env-veg-fire-cap-b", ["fungus-ember-b"], (0, 0), DROP, ""),
    ("env-veg-war-scorched-grass", ["grass-scorched"], (0, 0), DROP, "adds tufts up to 1.9"),
    ("env-veg-war-snapped-tree-a", ["tree-burnt"], (0, 0), DROP, "slimmer, 7 lower"),
    ("env-veg-war-snapped-tree-b", ["tree-burnt"], (0, 0), DROP, ""),
] + [("env-veg-" + k, [], None, NONE, VEG) for k in (
    "ash-fern", "ash-grass-a", "ash-grass-b", "ash-grass-c", "ash-scrub-a", "ash-scrub-b", "bldg-ash-weeds-strip", "charred-tree-a", "charred-tree-b", "cinder-litter", "ember-bloom", "ember-crust", "ember-reeds", "ember-thorn-a", "ember-thorn-b", "ember-thorn-c", "scorched-oak", "thorn-tree",
    "war-ash-patch", "war-ash-patch-dwarf", "war-ash-patch-elf", "war-branch-pile", "war-burnt-bush", "war-burnt-crops", "war-burnt-crops-b", "war-burnt-hedge", "war-charred-sapling", "war-charred-sapling-b",
    "war-fallen-log-a", "war-fallen-log-b", "war-fallen-log-c", "war-fallen-log-dwarf", "war-fallen-log-elf", "war-snapped-silverleaf", "war-snapped-spruce", "war-stump-a", "war-stump-b", "war-stump-dwarf", "war-stump-elf")]


def mapping_modules():
    """Modules a row may name: this kit and the plant kit (toy_orc_plants_layout.py, imported late because it reads this file)."""
    import toy_orc_plants_layout
    return {**modules(), **toy_orc_plants_layout.modules()}


def check_mapping(mods, rows=None):
    e, seen = [], set()
    for old, new, off, status, note in rows or MAPPING:
        if old in seen:
            e.append(f"mapping: {old} listed twice")
        seen.add(old)
        e += [f"mapping: {old}: unknown module {k}" for k in new if k not in mods]
        if status in (DROP, RELAY) and (not new or off is None):
            e.append(f"mapping: {old}: {status} without a module or an offset")
        if status in (NONE, EXCL) and (new or not note):
            e.append(f"mapping: {old}: {status} needs an owner and no module")
    return e


def mapping_text():
    """Markdown table of the document; old sizes from the specs, new sizes from the layout."""
    import json
    mods = mapping_modules()
    o = ["| Old id | Old size | New id | New size | Pivot offset (x, y) | Status | Note |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for old, new, off, status, note in sorted(MAPPING):
        d = json.loads((REPO / "assets/specs" / f"{old}.json").read_text(encoding="utf-8"))["dimensions"]
        sz = "; ".join(" x ".join(f"{v:g}" for v in mods[k]["size"]) for k in new) or "-"
        who = f"{status} ({note})" if status in (NONE, EXCL) else status
        o.append(f"| `{old}` | {' x '.join(f'{round(v, 1):g}' for v in d)} | {', '.join(f'`{PREFIX}{k}`' for k in new) or '-'} | {sz} | {f'{off[0]:g}, {off[1]:g}' if off else '-'} | {who} | {note if status in (DROP, RELAY) and note else '-'} |")
    return "\n".join(o)


# Modules of the sibling mountain kit (on main, ids in assets/catalog/roblox-volcano-asset-ids.md; their data is not read here): only footprint and ports are known here.
EXTERNAL = {
    "ENV-610": dict(title="lava channel", cells=(2, 2), sockets=[("lava", 0, -16, 0.6, 270), ("lava", 0, 16, 0.6, 90)]),
    "ENV-672": dict(title="lava spring", cells=(2, 2), sockets=[("lava", 0, -16, 0.6, 270)]),
    "ENV-673": dict(title="lava turn", cells=(2, 2), sockets=[("lava", 0, -16, 0.6, 270), ("lava", 16, 0, 0.6, 0)]),
    "ENV-674": dict(title="lava pool", cells=(2, 2), sockets=[("lava", 0, 16, 0.6, 90)]),
    "ENV-609": dict(title="basalt rock", cells=(2, 2), sockets=[]),
}


# ------------------------------------------------------------------ compositions
class P:
    def __init__(self, mod, x, y, yaw=0.0, group="", z=0.0):
        self.mod, self.x, self.y, self.yaw, self.group, self.z = mod, x, y, yaw % 360, group, z


def ring(cx, cy, nx, ny, south, east=None, north=None, west=None, corner="palisade-corner", side="palisade-straight", group="ring"):
    """Closed ring of nx x ny cells round (cx, cy). Each side is a list of (module, cells); None = straight pieces only. Outside = -Y of every module."""
    x0, y0 = cx - 8 * nx, cy - 8 * ny
    x1, y1 = cx + 8 * nx, cy + 8 * ny
    out = [P(corner, x1 - 8, y0 + 8, 0, group), P(corner, x1 - 8, y1 - 8, 90, group), P(corner, x0 + 8, y1 - 8, 180, group), P(corner, x0 + 8, y0 + 8, 270, group)]
    for lst, n_, (sx, sy), (dx, dy), yaw in ((south, nx, (x0 + 16, y0 + 8), (1, 0), 0), (east, ny, (x1 - 8, y0 + 16), (0, 1), 90), (north, nx, (x1 - 16, y1 - 8), (-1, 0), 180), (west, ny, (x0 + 8, y1 - 16), (0, -1), 270)):
        lst = lst or [(side, 1)] * (n_ - 2)
        s = 0.0
        for mod, k in lst:
            out.append(P(mod, sx + dx * (s + 8 * k), sy + dy * (s + 8 * k), yaw, group))
            s += 16 * k
    return out


def line(x, y, items, group):
    """Row of segments along +X starting at x: items = (module, cells, extra yaw 0 or 180)."""
    out = []
    for mod, k, yaw in items:
        out.append(P(mod, x + 8 * k, y, yaw, group))
        x += 16 * k
    return out


def fence_run():
    s, t_, b, e = ("palisade-straight", 1, 0), ("palisade-tall", 1, 0), ("palisade-broken", 1, 0), ("palisade-end", 1, 0)
    return line(-96, 0, [("palisade-end", 1, 180), s, s, t_, t_, s, ("palisade-gate", 2, 0), s, t_, s, b, e], "run")


def stone_run():
    lo, hi, sp = ("stonework-low", 1, 0), ("stonework-high", 1, 0), ("stonework-spiked", 1, 0)
    return line(-64, 0, [lo, lo, hi, sp, sp, hi, lo, lo], "stone")


def pal_ring():
    s, t_ = ("palisade-straight", 1), ("palisade-tall", 1)
    return ring(0, 0, 6, 5, [s, ("palisade-gate", 2), s], [s, t_, s], [t_, s, s, t_], [s, t_, s], group="ring")


def spire(x=0.0, y=0.0, yaw=0.0, group="spire"):
    """The three spire modules on one another."""
    out, z = [], 0.0
    for k in ("spire-base", "spire-shaft", "spire-crown"):
        out.append(P(k, x, y, yaw, group, z))
        z += modules()[k]["stack"]["seat"] or 0.0
    return out


def gorge(cx=0.0, cy=0.0, full=True, group="gorge"):
    """Drawbridge over a lava channel along X with path, winch, lanterns, railing, crystals, dry grass and a vent; full adds the longer path for the picture."""
    g, out = group, []
    out += [P("ENV-672", cx - 56, cy, 90, g), P("ENV-610", cx - 24, cy, 90, g), P("drawbridge", cx, cy, 0, g), P("ENV-610", cx + 24, cy, 90, g), P("ENV-674", cx + 56, cy, 90, g)]
    out += line(cx - 64, cy - 24, [("rope-railing-end", 1, 180), ("rope-railing", 1, 0), ("rope-railing-end", 1, 0)], g)
    out += [P("ground-path", cx, cy - 24 - 16 * i, 0, g) for i in range(4 if full else 2)] + [P("ground-path", cx, cy + 24 + 16 * i, 0, g) for i in range(4 if full else 1)]
    out += [P("winch", cx + 12.5, cy - 21.5, 0, g), P("lantern-post", cx - 10.5, cy - 33.5, 0, g), P("lantern-post", cx - 10.5, cy + 19, 0, g), P("lantern-post", cx + 10.5, cy + 19, 0, g), P("sulfur-vent", cx + 32, cy - 26, 0, g)]
    out += [P("crystal-red-a", cx + 21.5, cy - 32, 0, g), P("crystal-red-b", cx - 11.5, cy - 40, 200, g), P("crystal-red-c", cx + 18, cy + 22, 0, g)]
    out += [P(k, cx + x, cy + y, a, g) for k, x, y, a in (("grass-dry-a", 11.5, -28, 0), ("grass-dry-a", -10.5, -25.6, 80), ("grass-dry-b", 13, -38.5, 20), ("grass-dry-b", -19, -37, 0), ("grass-dry-a", 10, 25, 40), ("grass-dry-a", -14, 22, 10))]
    return out


def scene():
    out = []
    # --- fortress, 9 x 8 cells round (-96, 128): x -168..-24, y 64..192
    f, st = "fortress", ("rampart-straight", 1)
    out += ring(-96, 128, 9, 8, [st, st, ("rampart-gatehouse", 3), st, st], None, None, [st, st, st, ("rampart-broken", 1), st, st], corner="rampart-tower", side="rampart-straight", group=f)
    out += [P("rampart-stairs", -128, 96, 180, f), P("rampart-stairs", -56, 136, 270, f), P("platform", -96, 168, 0, f), P("rampart-stairs", -96, 144, 0, f), P("tent-large", -138, 152, 40, f), P("tent-small", -52, 108, 90, f),
            P("tent-small", -58, 164, 60, f), P("campfire", -100, 112, 0, f), P("totem", -82, 96, 0, f), P("war-drum", -112, 98, 15, f), P("gong", -74, 114, -60, f), P("weapon-rack", -120, 132, 90, f), P("anvil", -72, 150, 30, f),
            P("fire-basket", -87, 58, 0, f), P("fire-basket", -105, 58, 0, f), P("clan-banner", -114, 44, 0, f), P("clan-banner", -78, 44, 0, f), P("barrel", -148, 84, 0, f), P("barrel", -148, 89, 20, f), P("crate-stack", -146, 122, 100, f),
            P("sacks", -147, 96, 60, f), P("rock-spikes", -182, 60, 20, f), P("rock-spikes", -14, 52, 200, f), P("spike-row", -136, 50, 0, f), P("spike-row", -152, 50, 0, f), P("spike-row", -56, 50, 0, f), P("spike-row", -40, 50, 0, f),
            P("rock-small", -184, 118, 0, f), P("debris-battle", -186, 134, 30, f), P("market-stall", -66, 90, 0, f)]
    # --- path from the south to the gate, with ash shoulders
    for i in range(16):
        out.append(P("ground-path", -96, 40 - 16 * i, 0, "path"))
    for i, (x, y) in enumerate(((-112, 24), (-80, 24), (-80, 8), (-112, -40), (-80, -72), (-112, -88), (-112, -120), (-80, -136))):
        out.append(P(("ground-ash-a", "ground-ash-b")[i % 2], x, y, 90 * (i % 4), "path"))
    out += [P("torch-post", -86, 10, 0, "path"), P("torch-post", -106, -20, 0, "path"), P("torch-post", -86, -52, 0, "path"), P("skull-post", -106, -72, 0, "path"), P("skull-post", -86, -72, 0, "path"), P("pennant-string", -96, -40, 0, "path")]
    # --- camp A: closed palisade ring with a gate, watchtower and three tents
    a, s, t_ = "camp-a", ("palisade-straight", 1), ("palisade-tall", 1)
    out += ring(72, -136, 8, 7, [s, s, ("palisade-gate", 2), s, s], [s, t_, t_, s, s], None, None, group=a)
    out += [P("campfire", 72, -128, 0, a), P("tent-small", 44, -114, 60, a), P("tent-small", 98, -112, -45, a), P("tent-leanto", 72, -102, 0, a), P("watchtower", 112, -168, 0, a), P("cauldron", 56, -146, 0, a), P("weapon-rack", 96, -144, -70, a), P("clan-banner", 58, -172, 0, a),
            P("clan-banner", 86, -172, 0, a), P("barrel", 32, -162, 0, a), P("barrel", 36, -166, 0, a), P("crate-stack", 34, -150, 80, a), P("cheval", 54, -206, 10, a), P("cheval", 92, -208, -12, a), P("log-fallen", 72, -146, 10, a), P("stump-axe", 100, -128, 0, a)]
    # --- camp B: open camp with stone walls, stone watchtower and three tents
    b = "camp-b"
    out += line(-272, -64, [("stonework-low", 1, 0), ("stonework-high", 1, 0), ("stonework-spiked", 1, 0), ("stonework-spiked", 1, 0), ("stonework-high", 1, 0), ("stonework-low", 1, 0)], b)
    out += [P("campfire", -216, -20, 0, b), P("tent-large", -246, 2, 35, b), P("tent-small", -188, -6, -70, b), P("tent-small", -216, 18, 0, b), P("watchtower-stone", -264, -36, 0, b), P("gong", -204, -40, -20, b), P("ribcage", -170, -48, 20, b), P("skull-post", -158, -20, 0, b),
            P("sacks", -232, -34, 0, b), P("tree-dead-a", -276, 40, 0, b), P("tree-dead-b", -168, 22, 80, b), P("bone-pile", -190, -36, 0, b), P("war-drum", -226, -46, 0, b), P("pennant-string", -200, 44, 0, b)]
    # --- lava channel with tee, crusted end and a rope bridge crossing
    l_ = "lava"
    out += [P("ENV-672", 144, 152, 0, l_), P("ENV-610", 144, 120, 0, l_), P("ENV-610", 144, 88, 0, l_), P("lava-tee", 144, 56, 0, l_), P("lava-crust-end", 168, 56, 90, l_), P("ENV-673", 144, 24, 180, l_), P("ENV-674", 112, 24, 270, l_),
            P("rope-bridge", 144, 104, 90, l_), P("platform", 120, 104, 0, l_), P("platform", 168, 104, 0, l_), P("rampart-stairs", 96, 104, 270, l_), P("rampart-stairs", 192, 104, 90, l_),
            P("ground-cracked", 176, 24, 0, l_), P("ground-cracked", 192, 40, 90, l_), P("ground-cracked", 176, 8, 180, l_), P("ground-cracked", 104, 64, 0, l_), P("ground-cracked", 112, 80, 90, l_), P("rock-spikes", 200, 66, 0, l_), P("rock-spikes", 84, 44, 90, l_), P("rock-small", 206, 20, 0, l_),
            P("tree-burnt", 214, 84, 0, l_), P("tree-burnt", 78, 70, 0, l_), P("fire-basket", 76, 92, 0, l_), P("fire-basket", 212, 116, 0, l_), P("clan-banner", 78, 118, 90, l_)]
    # --- war zone: burnt wagon, catapult, debris, dead trees, broken palisade
    w = "war"
    out += line(-272, -168, [("palisade-end", 1, 180), s + (0,), ("palisade-broken", 1, 0), t_ + (0,), ("palisade-broken", 1, 0), s + (0,), ("palisade-end", 1, 0)], w)
    out += [P("wagon-burnt", -200, -200, 25, w), P("catapult-broken", -248, -206, -30, w), P("watchtower-burnt", -264, -120, 0, w), P("debris-battle", -222, -190, 0, w), P("debris-battle", -178, -186, 120, w), P("debris-battle", -218, -146, 60, w), P("debris-battle", -140, -196, 200, w),
            P("tree-dead-a", -156, -232, 40, w), P("tree-dead-b", -274, -232, 0, w), P("tree-burnt", -140, -136, 0, w), P("cheval", -226, -226, 15, w), P("cheval", -176, -212, -25, w), P("cheval", -240, -146, 80, w), P("spike-row", -152, -168, 0, w), P("bone-pile", -196, -152, 40, w), P("ground-mound", -200, -240, 0, w),
            P("ground-mound", -184, -128, 90, w), P("ground-cracked", -248, -248, 0, w), P("rock-small", -128, -216, 0, w), P("rock-spikes", -284, -196, 0, w), P("skull-post", -130, -160, 0, w), P("ground-ash-b", -232, -168 + 40, 0, w)]
    # --- scattered nature
    for i, (mod, x, y, yaw) in enumerate((("tree-dead-a", 20, 40, 10), ("tree-dead-b", -6, -24, 200), ("tree-dead-a", 250, 170, 70), ("tree-dead-b", 230, -40, 120), ("rock-small", 10, -60, 0), ("rock-small", 200, -120, 50), ("rock-spikes", 240, -200, 0), ("rock-spikes", 30, 180, 30),
                                          ("ribcage", 210, -190, -30), ("log-fallen", 180, -60, 30), ("ground-mound", 24, 8, 0), ("ground-mound", 224, -88, 0), ("bone-pile", 40, 60, 0), ("tree-dead-a", -240, 200, 150), ("tree-dead-b", 60, 200, 30), ("rock-small", -220, 236, 20), ("rock-spikes", 180, 220, 60))):
        out.append(P(mod, x, y, yaw, "nature"))
    # --- toy versions of the old landmarks and props
    o = "landmarks"
    out += spire(236, 256, 0, o)
    for mod, x, y, yaw in (("obsidian-shards", 200, 276, 20), ("basalt-columns", 276, 214, 0), ("ash-boulder", 150, 232, 15), ("lava-crust-rock", 196, 190, 30), ("spiked-tower", 20, 256, 0), ("iron-gate", 110, 180, 0), ("ash-cave-mouth", 100, 270, 0),
                           ("obsidian-ring", -250, 262, 0), ("fire-altar", -210, 268, 0), ("giant-skull", -252, 152, 30), ("bone-pit", -250, 100, 0), ("scaffold-lift", -96, 214, 180), ("pyre", 4, 110, 0), ("forge-pit", 40, 100, 0), ("prison-cage", 22, 128, 20),
                           ("gibbet-cage", -2, 82, 0), ("war-table", -128, 168, 90), ("loot-chest", -122, 158, 0), ("siege-ram", -96, -200, 180), ("catapult", -60, -214, 180), ("grass-scorched", -30, -170, 0), ("grass-scorched", 10, -110, 60), ("grass-scorched", -220, 60, 0)):
        out.append(P(mod, x, y, yaw, o))
    return out + gorge(216, -248, False)


# expected numbers of open join sockets (type -> count) and whether every walkway must be reachable
COMPOSITIONS = {
    "fence_run": (fence_run, {}),
    "stone_run": (stone_run, {"stonework": 2}),
    "palisade_ring": (pal_ring, {}),
    "spire": (spire, {}),
    "gorge": (gorge, {}),
    "scene": (scene, {"stonework": 2}),
}


# ------------------------------------------------------------------ geometry of the checks
def rot(x, y, yaw):
    a = math.radians(yaw)
    c, s = round(math.cos(a), 12), round(math.sin(a), 12)
    return x * c - y * s, x * s + y * c


def hull2(pts):
    pts = sorted(set((round(x, 5), round(y, 5)) for x, y in pts))
    def half(it):
        h = []
        for p in it:
            while len(h) > 1 and (h[-1][0] - h[-2][0]) * (p[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (p[0] - h[-2][0]) <= 1e-9:
                h.pop()
            h.append(p)
        return h[:-1]
    return half(pts) + half(reversed(pts))


def penetration(a, b):
    """Smallest overlap of two convex polygons over all edge normals (<= 0: apart)."""
    best = 1e9
    for poly in (a, b):
        for i, p in enumerate(poly):
            q = poly[(i + 1) % len(poly)]
            n = (q[1] - p[1], p[0] - q[0])
            l_ = math.hypot(*n)
            n = (n[0] / l_, n[1] / l_)
            u = [n[0] * x + n[1] * y for x, y in a]
            v = [n[0] * x + n[1] * y for x, y in b]
            best = min(best, min(max(u), max(v)) - max(min(u), min(v)))
            if best <= 0:
                return best
    return best


def world_poly(pts, p):
    return hull2([(rot(x, y, p.yaw)[0] + p.x, rot(x, y, p.yaw)[1] + p.y) for x, y in pts])


def rect(x0, x1, y0, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def cells_wh(mod):
    c = mod["cells"]
    return max(x for x, _ in c) + 1, max(y for _, y in c) + 1


def cross2(name, vol, solid):
    """vol (x0, x1, y0, y1, z0, z1) against a collider box of the same frame."""
    z0, z1 = solid.zspan()
    if min(z1, vol[5]) - max(z0, vol[4]) <= 0.02:
        return False
    cs = solid.corners()                                     # slice the (possibly tilted) box to the height range of the volume
    pts = [c[:2] for c in cs if vol[4] <= c[2] <= vol[5]]
    for i in range(8):
        for bit in (1, 2, 4):
            j = i ^ bit
            if j > i and abs(cs[i][2] - cs[j][2]) > 1e-9:
                for z in vol[4:6]:
                    t = (z - cs[i][2]) / (cs[j][2] - cs[i][2])
                    if 0 <= t <= 1:
                        pts.append((cs[i][0] + t * (cs[j][0] - cs[i][0]), cs[i][1] + t * (cs[j][1] - cs[i][1])))
    return len(pts) > 2 and penetration(rect(*vol[:4]), hull2(pts)) > 0.05


def obb_depth(a, b):
    """Smallest overlap of two turned boxes over the 15 separating axes (<= 0: apart)."""
    ax, bx = a.axes(), b.axes()
    cr = [(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]) for u in ax for v in bx]
    ca, cb = a.corners(), b.corners()
    best = 1e9
    for n_ in (*ax, *bx, *cr):
        l_ = math.sqrt(sum(v * v for v in n_))
        if l_ < 1e-6:
            continue
        p, q = [sum(c[i] * n_[i] for i in range(3)) / l_ for c in ca], [sum(c[i] * n_[i] for i in range(3)) / l_ for c in cb]
        best = min(best, min(max(p), max(q)) - max(min(p), min(q)))
    return best


def top_at(boxes, x, y):
    """Height of the highest box surface above a point of the plan (boxes turned about X at most); None = nothing there."""
    out = None
    for b in boxes:
        ex, ey, ez = b.axes()
        if abs(x - b.c[0]) > b.size[0] / 2 + 1e-6:
            continue
        o = [b.c[i] + ez[i] * b.size[2] / 2 for i in range(3)]
        v = (y - o[1]) / ey[1]                              # along the top face
        if abs(v) <= b.size[1] / 2 + 1e-6:
            z = o[2] + v * ey[2]
            out = z if out is None else max(out, z)
    return out


def walk_errors(solids, half):
    """Walk along Y over a bridge: every step at most DAIS_RISE and never into the channel."""
    e = []
    for x in (-half + 0.5, 0.0, half - 0.5):
        last = 0.0
        for i in range(129):
            y = -16 + 0.25 * i
            z = top_at(solids, x, y)
            if z is None or abs(z - last) > DAIS_RISE:
                e.append(f"no way at x {x:g}, y {y:g} (step from {last:.1f} to {'nothing' if z is None else f'{z:.1f}'})")
                break
            last = z
    return e


def check_draw(k, m, mods):
    """Drawbridge: flush horizontal hinge, deck free over the whole turn, lowered = walkable, raised = closed from edge to edge."""
    d, solids = m["draw"], [b for b in m["boxes"] if not b.hazard]
    e = [] if d["axis"] == "x" else [f"{k}: hinge axis {d['axis']} is not the horizontal X axis"]
    lf = mods.get(d["leaf"])
    if not lf or not lf["leaf"] or [round(v, 6) for v in (*lf["boxes"][0].c, *lf["boxes"][0].size)] != [0, d["length"] / 2, -d["t"] / 2, 2 * d["half"], d["length"], d["t"]]:
        e.append(f"{k}: leaf module {d['leaf']} does not match the hinge data")
    root = top_at(solids, 0, d["y"] - 0.2)
    if root is None or abs(root - d["z"]) > 0.05:
        e.append(f"{k}: hinge line at {d['z']} is not flush with the abutment")
    low, high = leaf_box(d, 0.0), leaf_box(d, d["up"])
    for i in range(int(d["up"] / 2) + 1):
        b = leaf_box(d, 2.0 * i)
        hit = next((q for q in solids if obb_depth(b, q) > 0.02), None)
        if hit:
            e.append(f"{k}: deck hits {hit.name} at {2 * i} degrees")
            break
    lava = max(b.zspan()[1] for b in m["boxes"] if b.hazard)
    if low.zspan()[0] < lava + 0.5:
        e.append(f"{k}: lowered deck hangs in the lava")
    e += [f"{k}: lowered: {x}" for x in walk_errors(solids + [low], d["half"])]
    if not walk_errors(solids + [high], d["half"]):
        e.append(f"{k}: raised bridge can still be walked over")
    for z in (d["z"] + 0.5, d["z"] + 4, d["z"] + 8, d["z"] + MAX_JUMP):       # no gap an avatar fits through up to the highest jump
        run = 0.0
        for i in range(64):
            x = -7.875 + 0.25 * i
            shut = any(cross2(k, (x - 0.12, x + 0.12, -10.4, -2.0, z - 0.1, z + 0.1), b) for b in solids + [high])
            run = 0.0 if shut else run + 0.25
            if run >= 1.0:
                e.append(f"{k}: raised bridge leaves a gap at x {x:.1f}, z {z:.1f}")
                break
    return e


def side_limits(m):
    """x0, x1, y0, y1 the colliders may reach. A side with a join edge ends at the cell (0.05 across, 0.6 along Y). On a side without one the colliders follow the mesh, which may stand
    out of the cell and up to 1.4 off centre; the compositions check the neighbours."""
    nx, ny = cells_wh(m) if m["cells"] else (0, 0)
    out = []
    for i, sg, d in ((0, -1, 180), (0, 1, 0), (1, -1, 270), (1, 1, 90)):
        edge = 8 * (nx, ny)[i] + (0.05, 0.6)[i]
        joined = any(s[4] == d for s in m["sockets"])
        out.append(sg * (edge if joined else max(edge, m["size"][i] / 2 + 1.75)))
    return out


def check_modules(mods):
    e = []
    if LOW + MAX_JUMP >= HIGH:
        e.append("barrier limits: a jump from a low piece clears a high one")
    for k, m in mods.items():
        if len(PREFIX + k) > 64:
            e.append(f"{k}: id too long")
        for w in ("wall", "floor"):
            if w in k:
                e.append(f"{k}: id contains {w} (HouseLayout would read it as a room)")
            e += [f"{k}: collider {b.name!r} contains {w}" for b in m["boxes"] if w in b.name.lower()]
        if any(d >= MAX_DIM or d <= 0 for d in m["size"]):
            e.append(f"{k}: size {m['size']} not below {MAX_DIM}")
        for f in ("title", "summary", "cat", "tags", "place", "crop"):
            if not m[f]:
                e.append(f"{k}: {f} missing")
        names = [b.name for b in m["boxes"]]
        if len(set(names)) != len(names):
            e.append(f"{k}: duplicate collider names")
        if m["leaf"]:                                            # pivot on the hinge line, checked with its frame
            if not any(q["draw"] and q["draw"]["leaf"] == k for q in mods.values()):
                e.append(f"{k}: leaf without a frame")
            continue
        if m["draw"]:
            e += check_draw(k, m, mods)
        hw = hd = 0.0
        if m["cells"]:
            nx, ny = cells_wh(m)
            hw, hd = 8 * nx, 8 * ny
        lim = side_limits(m)
        for b in m["boxes"]:
            if min(b.size) <= 0.05:
                e.append(f"{k}: collider {b.name} has no volume")
            for c in b.corners():
                if not (lim[0] <= c[0] <= lim[1] and lim[2] <= c[1] <= lim[3]) or c[2] > m["size"][2] + 0.6:
                    e.append(f"{k}: collider {b.name} leaves the footprint or the height ({c[0]:.1f}, {c[1]:.1f}, {c[2]:.1f})")
                    break
            if b.hazard != b.name.startswith("lava"):
                e.append(f"{k}: {b.name}: hazard volumes and only they are named lava*")
            if m["barrier"] and not b.hazard and LOW < b.zspan()[1] < HIGH:
                e.append(f"{k}: barrier top {b.zspan()[1]:.1f} of {b.name} is between {LOW} and {HIGH}")
        solids = [b for b in m["boxes"] if not b.hazard]
        for i, v in enumerate(m["clear"]):
            e += [f"{k}: {b.name} stands in the free volume {i + 1}" for b in solids if cross2(k, v, b)]
        for s in m["sockets"]:
            d = {0: (hw, None), 180: (-hw, None), 90: (None, hd), 270: (None, -hd)}.get(s[4])
            if d is None or (d[0] is not None and abs(s[1] - d[0]) > 1e-6) or (d[1] is not None and abs(s[2] - d[1]) > 1e-6):
                e.append(f"{k}: socket {s[0]} {s[1:5]} is not on the footprint edge")
            if s[0] == "lava" and abs(s[3] - LAVA_BED) > 1e-6:
                e.append(f"{k}: lava port at z {s[3]}, must be {LAVA_BED}")
            if s[0] == "walk" and abs(s[3] - WALK) > 1e-6:
                e.append(f"{k}: walkway edge at z {s[3]}, must be {WALK}")
            if s[0] in ("palisade", "stonework", "rampart", "railing"):          # a solid must reach the join edge on the centre line
                dx, dy = {0: (-0.1, 0), 180: (0.1, 0), 90: (0, -0.1), 270: (0, 0.1)}[s[4]]
                if not any(cross2(k, (s[1] + dx - 0.05, s[1] + dx + 0.05, s[2] + dy - 0.06, s[2] + dy + 0.06, 0.2, 2.0), b) for b in solids):
                    e.append(f"{k}: no collider reaches the join at {s[1:3]}")
            if s[0] == "lava" and not any(b.hazard for b in m["boxes"]):
                e.append(f"{k}: lava port without hazard volume")
        steps = sorted((b.zspan()[1], b.zspan()[0]) for b in m["boxes"] if b.name.split()[0] in ("dais", "mound"))
        for (top, _), low in zip(steps, [0.0] + [t for t, _ in steps]):
            if top - low > DAIS_RISE:
                e.append(f"{k}: step of {top - low:.1f} on a walkable dais, at most {DAIS_RISE}")
        if m["lane"]:                                            # an open lane over the whole depth, wide and high enough
            w_, h_ = m["lane"]
            v = (-w_ / 2, w_ / 2, -m["size"][1] / 2, m["size"][1] / 2, 0.1, h_)
            e += [f"{k}: {b.name} stands in the open lane" for b in solids if cross2(k, v, b)]
            if not any(c[0] <= v[0] and c[1] >= v[1] and c[2] <= v[2] and c[3] >= v[3] and c[5] >= h_ for c in m["clear"]):
                e.append(f"{k}: the open lane is not covered by a free volume")
        if m["stack"] and m["stack"]["seat"]:
            if max(b.zspan()[1] for b in solids) > m["stack"]["seat"] + 1e-6:
                e.append(f"{k}: collider above the seat of the stack")
            if m["size"][2] < m["stack"]["seat"]:
                e.append(f"{k}: mesh lower than the seat of the stack")
        ws = {i for i, s in enumerate(m["sockets"]) if s[0] == "walk"}
        if ws != {i for g in m["walk"] for i in g}:
            e.append(f"{k}: walkway groups do not list every walkway edge")
        for g in m["place"].get("goesWith", []):
            if g not in mods:
                e.append(f"{k}: goesWith {g} unknown")
    return e


def check_stacks(ps, mods):
    """Every stacked module stands exactly on the seat of the module below; no seat stays empty; the finished stack has the old height."""
    e = []
    st = [p for p in ps if p.mod in mods and mods[p.mod]["stack"]]
    for p in st:
        m = mods[p.mod]["stack"]
        tag = f"{p.mod}@({p.x:g},{p.y:g},{p.z:g})"
        if m["bottom"] is None:
            if abs(p.z) > 1e-6:
                e.append(f"{tag}: bottom module is not on the ground")
        else:
            low = [q for q in st if mods[q.mod]["stack"]["seat"] and math.hypot(q.x - p.x, q.y - p.y) < 0.01 and abs(q.z + mods[q.mod]["stack"]["seat"] - p.z) < 0.01 and q.yaw == p.yaw]
            if len(low) != 1:
                e.append(f"{tag}: does not stand on a seat")
            elif mods[low[0].mod]["stack"]["top"] < m["bottom"]:
                e.append(f"{tag}: foot wider than the seat of {low[0].mod}")
        if m["seat"]:
            up = [q for q in st if mods[q.mod]["stack"]["bottom"] is not None and math.hypot(q.x - p.x, q.y - p.y) < 0.01 and abs(p.z + m["seat"] - q.z) < 0.01]
            if len(up) != 1:
                e.append(f"{tag}: seat at {p.z + m['seat']:g} carries {len(up)} modules")
        else:
            top = p.z + mods[p.mod]["size"][2]
            if abs(top - SPIRE_H) > 0.05 * SPIRE_H:
                e.append(f"{tag}: stack is {top:.1f} high, wants {SPIRE_H} within 5 percent")
    return e


def check_composition(ps, mods, open_ends, half=SCENE_HALF, size_only=False):
    e, info = check_stacks(ps, mods), {}
    socks, walk_nodes, solids, clears, foot = [], [], [], [], []
    for i, p in enumerate(ps):
        ext = p.mod in EXTERNAL
        if not ext and p.mod not in mods:
            e.append(f"unknown module {p.mod}")
            continue
        m = EXTERNAL[p.mod] if ext else mods[p.mod]
        tag = f"{p.mod}@({p.x:g},{p.y:g})"
        if ext or m["cells"]:
            nx, ny = m["cells"] if ext else cells_wh(m)
            if p.yaw % 90:
                e.append(f"{tag}: yaw {p.yaw} on a grid module")
            poly = world_poly(rect(-8 * nx, 8 * nx, -8 * ny, 8 * ny), p)
            if not (p.mod.startswith("ground-") or p.mod == "rope-bridge"):
                foot.append((tag, poly))
            if m["sockets"] and any(abs(v / 8 - round(v / 8)) > 1e-6 for v in (p.x, p.y)):
                e.append(f"{tag}: off the 8 stud half grid")
        else:
            poly = world_poly(rect(-m["size"][0] / 2, m["size"][0] / 2, -m["size"][1] / 2, m["size"][1] / 2), p)
        if any(abs(v) > half for q in poly for v in q):
            e.append(f"{tag}: outside the {2 * half:g} stud area")
        groups = [] if ext else m["walk"]
        base = len(walk_nodes)
        walk_nodes += [dict(tag=tag, stairs=m["stairs"], links=set()) for _ in groups]
        for j, s in enumerate(m["sockets"]):
            x, y = rot(s[1], s[2], p.yaw)
            node = next((base + g for g, idx in enumerate(groups) if j in idx), None)
            socks.append(dict(t=s[0], x=x + p.x, y=y + p.y, z=s[3] + p.z, d=(s[4] + p.yaw) % 360, w=s[5] if len(s) > 5 else 0, tag=tag, node=node, n=0))
        if ext:
            continue
        for b in m["boxes"] + ([leaf_box(m["draw"], 0.0), leaf_box(m["draw"], m["draw"]["up"])] if m["draw"] else []):
            if not b.hazard and not p.mod.startswith("ground-"):
                z0, z1 = b.zspan()
                solids.append((tag, i, b.name, world_poly(b.plan(), p), z0 + p.z, z1 + p.z))
        for v in m["clear"]:
            clears.append((tag, i, world_poly(rect(*v[:4]), p), v[4] + p.z, v[5] + p.z))
    for i, a in enumerate(foot):
        for b in foot[i + 1:]:
            if penetration(a[1], b[1]) > 0.05:
                e.append(f"cells overlap: {a[0]} and {b[0]}")
    for i, a in enumerate(solids):
        for b in solids[i + 1:]:
            if a[1] != b[1] and min(a[5], b[5]) - max(a[4], b[4]) > 0.05 and penetration(a[3], b[3]) > 0.06:
                e.append(f"colliders overlap: {a[0]} {a[2]} and {b[0]} {b[2]}")
    for c in clears:
        for b in solids:
            if b[1] != c[1] and min(b[5], c[4]) - max(b[4], c[3]) > 0.05 and penetration(b[3], c[2]) > 0.06:
                e.append(f"free passage of {c[0]} blocked by {b[0]} {b[2]}")
    for i, a in enumerate(socks):
        for b in socks[i + 1:]:
            if a["t"] == b["t"] and abs(a["z"] - b["z"]) < 0.01 and (a["d"] + 180) % 360 == b["d"]:
                gap = math.hypot(a["x"] - b["x"], a["y"] - b["y"])
                if a["t"] == "walk":                 # edges may be offset along the edge, they need 4 studs in common
                    along = abs(a["y"] - b["y"]) if a["d"] % 180 == 0 else abs(a["x"] - b["x"])
                    across = abs(a["x"] - b["x"]) if a["d"] % 180 == 0 else abs(a["y"] - b["y"])
                    if across < 0.01 and (a["w"] + b["w"]) / 2 - along >= 4.0:
                        a["n"] += 1
                        b["n"] += 1
                        walk_nodes[a["node"]]["links"].add(b["node"])
                        walk_nodes[b["node"]]["links"].add(a["node"])
                elif gap < 0.01:
                    a["n"] += 1
                    b["n"] += 1
    counts = {}
    for s in socks:
        if s["t"] == "walk":
            continue
        if s["n"] == 0:
            counts[s["t"]] = counts.get(s["t"], 0) + 1
        elif s["n"] > 1:
            e.append(f"{s['tag']}: join used {s['n']} times")
    for t in sorted(set(counts) | set(open_ends)):
        if counts.get(t, 0) != open_ends.get(t, 0):
            who = ", ".join(s["tag"] for s in socks if s["t"] == t and s["n"] == 0)
            e.append(f"open {t} joins: {counts.get(t, 0)}, expected {open_ends.get(t, 0)} ({who})")
    seen = {i for i, n in enumerate(walk_nodes) if n["stairs"]}
    todo = list(seen)
    while todo:
        for j in walk_nodes[todo.pop()]["links"]:
            if j not in seen:
                seen.add(j)
                todo.append(j)
    e += [f"walkway without stairs: {n['tag']}" for i, n in enumerate(walk_nodes) if i not in seen]
    info = dict(modules=len(ps), joints=sum(1 for s in socks if s["n"] and s["t"] != "walk") // 2, walkways=len(walk_nodes), reachable=len(seen), open=counts)
    return e, info


def check():
    mods = modules()
    e = check_modules(mods) + check_mapping(mapping_modules())
    infos = {}
    for name, (fn, ends) in COMPOSITIONS.items():
        ps = fn()
        e2, infos[name] = check_composition(ps, mods, ends)
        e += [f"{name}: {x}" for x in e2]
    ps = scene()
    used = {p.mod for p in ps}
    e += [f"scene: module {k} is never used" for k in mods if k not in used and not mods[k]["leaf"]]
    camps = {g: sum(1 for p in ps if p.group == g and p.mod.startswith("tent-")) for g in ("camp-a", "camp-b")}
    e += [f"scene: {g} has {n} tents, wants 3" for g, n in camps.items() if n != 3]
    return e, infos


# ------------------------------------------------------------------ negative tests
def selftest_cases():
    def mod(key, fn):
        m = modules()
        fn(m[key])
        return check_modules(m)

    def comp(name, fn):
        m = modules()
        ps = COMPOSITIONS[name][0]()
        ps = fn(ps, m) or ps
        return check_composition(ps, m, COMPOSITIONS[name][1])[0]

    def shift(ps, key, **kw):
        p = next(q for q in ps if q.mod == key)
        for k, v in kw.items():
            setattr(p, k, getattr(p, k) + v)

    def setsock(m, i, z):
        s = list(m["sockets"][i])
        s[3] = z
        m["sockets"][i] = tuple(s)
    yield "palisade top at 9", mod("palisade-straight", lambda m: m["boxes"].__setitem__(0, A("palisade", -8, 8, -1, 1, 0, 9)))
    yield "palisade does not reach the edge", mod("palisade-straight", lambda m: m["boxes"].__setitem__(0, A("palisade", -7, 8, -1, 1, 0, 15)))
    yield "collider named wall", mod("stonework-high", lambda m: setattr(m["boxes"][0], "name", "wall 1"))
    yield "beam in the gate", mod("palisade-gate", lambda m: m["boxes"].append(A("beam", -6, 6, -1, 1, 9, 10)))
    yield "lava port too high", mod("lava-tee", lambda m: setsock(m, 0, 1.4))
    yield "lava solid", mod("lava-tee", lambda m: setattr(m["boxes"][4], "hazard", False))
    yield "walkway at 15", mod("rampart-straight", lambda m: setsock(m, 2, 15.0))
    yield "module 70 long", mod("rope-bridge", lambda m: m.__setitem__("size", (10, 70, 9)))
    yield "iron gate closed by a grille", mod("iron-gate", lambda m: m["boxes"].append(A("grille", -10, 10, -0.5, 0.5, 0, 17)))
    yield "iron gate lane narrowed", mod("iron-gate", lambda m: m["boxes"].__setitem__(0, A("gate tower left", -23, -8, -6.8, 6.8, 0, 33.5)))
    yield "iron gate without free volume", mod("iron-gate", lambda m: m["clear"].clear())
    yield "altar step too high", mod("fire-altar", lambda m: m["boxes"].__setitem__(0, A("dais 1", -8.4, 8.4, -8.4, 8.4, 0, 0.4)))
    yield "cave alcove blocked", mod("ash-cave-mouth", lambda m: m["boxes"].append(A("boulder", -2, 2, -2, 2, 0, 4)))
    yield "spire module 70 high", mod("spire-shaft", lambda m: m.__setitem__("size", (20, 16, 70)))
    yield "spire shaft floats", comp("spire", lambda ps, m: shift(ps, "spire-shaft", z=1))
    yield "spire shaft missing", comp("spire", lambda ps, m: ps.pop(1) and None)
    yield "spire crown moved aside", comp("spire", lambda ps, m: shift(ps, "spire-crown", x=2))
    yield "spire too low", comp("spire", lambda ps, m: m["spire-crown"].__setitem__("size", (22.9, 22.9, 20)))
    yield "mapping to an unknown module", check_mapping(modules(), [("env-x", ["nothing"], (0, 0), DROP, "")])
    yield "mapping without an owner", check_mapping(modules(), [("env-x", [], None, NONE, "")])
    yield "gap in the fence run", comp("fence_run", lambda ps, m: shift(ps, "palisade-gate", x=8))
    yield "fence segment missing", comp("fence_run", lambda ps, m: ps.pop(3) and None)
    yield "ring corner turned", comp("palisade_ring", lambda ps, m: shift(ps, "palisade-corner", yaw=90))
    yield "ring segment missing", comp("palisade_ring", lambda ps, m: ps.pop() and None)
    yield "stairs removed", comp("scene", lambda ps, m: [p for p in ps if p.mod != "rampart-stairs"])
    yield "bridge moved off the platform", comp("scene", lambda ps, m: shift(ps, "rope-bridge", x=16))
    yield "lava tee turned", comp("scene", lambda ps, m: shift(ps, "lava-tee", yaw=90))
    yield "tent in the gate passage", comp("scene", lambda ps, m: ps.append(P("tent-small", -96, 60, 0, "x")))
    yield "yaw 45 on the grid", comp("scene", lambda ps, m: shift(ps, "rampart-straight", yaw=45))
    yield "outside the area", comp("scene", lambda ps, m: ps.append(P("barrel", 310, 0, 0, "x")))
    def draw(fn, both=True):
        """Change the hinge data; both: the leaf module follows, so only the wanted rule can fail."""
        m = modules()
        d = m["drawbridge"]["draw"]
        fn(d, m["drawbridge"])
        if both:
            m[d["leaf"]]["boxes"][0] = A("deck", -d["half"], d["half"], 0, d["length"], -d["t"], 0)
        return check_modules(m)
    yield "mast in the drawbridge sweep", draw(lambda d, m: m["boxes"].__setitem__(slice(None), [b for b in m["boxes"] if b.name != "mast left"] + [A("mast left", -8, -4.2, -10, -5.5, 4.4, 20.6)]))
    yield "drawbridge deck too short", draw(lambda d, m: d.update(length=12.0))
    yield "drawbridge hinge too low", draw(lambda d, m: d.update(z=3.0))
    yield "drawbridge hinge axis vertical", draw(lambda d, m: d.update(axis="z"))
    yield "drawbridge raised only 25 degrees", draw(lambda d, m: d.update(up=25.0))
    yield "drawbridge raised past the masts", draw(lambda d, m: d.update(up=140.0))
    yield "beam in the drawbridge sweep", draw(lambda d, m: m["boxes"].append(A("beam", -5, 5, -4, -3, 14.5, 15.5)))
    yield "way round the raised drawbridge", draw(lambda d, m: m["boxes"].__setitem__(slice(None), [b for b in m["boxes"] if b.name != "mast left"]))
    yield "drawbridge leaf does not match the hinge data", draw(lambda d, m: d.update(length=14.0), both=False)
    yield "drawbridge leaf without a frame", (lambda m: (m.pop("drawbridge"), check_modules(m))[1])(modules())
    yield "railing segment missing", comp("gorge", lambda ps, m: [p for p in ps if p.mod != "rope-railing"])
    yield "winch on the drawbridge", comp("gorge", lambda ps, m: shift(ps, "winch", x=-12.5, y=9))
    yield "drawbridge turned off the channel", comp("gorge", lambda ps, m: shift(ps, "drawbridge", yaw=90))
    yield "two props in one place", comp("scene", lambda ps, m: ps.append(P("barrel", 72, -128, 0, "x")))


# ------------------------------------------------------------------ Roblox data
def g3(p):
    return (p[0], p[2], -p[1])


def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, (int, float)):
        return f"{round(float(v), 3) + 0.0:g}" if abs(v) >= 5e-4 else "0"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua(x)}" for k, x in v.items() if x is not None) + " }"
    return "{ " + ", ".join(lua(x) for x in v) + " }" if len(v) else "{}"


def box_row(b):
    row = dict(name=b.name, position=g3(b.c), size=(b.size[0], b.size[2], b.size[1]))
    if b.yaw or b.pitch or b.roll:
        ex, _ey, ez = b.axes()
        row["xAxis"], row["yAxis"] = g3(ex), g3(ez)
    if b.hazard:
        row["canCollide"], row["hazard"] = False, True
    return row


def data_text():
    mods = modules()
    o = ["-- Generated by tools/gen/toy_orc_landscape_layout.py. Do not edit by hand.",
         "-- Toy orc landscape kit (env-toyorc-*). Frame: x right, y up, front = +Z, studs, module pivot = centre of the footprint at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0), then every box relative to it. A GLB import may carry its own part yaw.",
         "-- boxes: collision parts (visual meshes never collide); without xAxis/yAxis axis-aligned, else CFrame.fromMatrix(position, xAxis, yAxis).",
         "-- hazard = true (canCollide = false): lava damage volume. sockets: join points { type, position, yaw of the outward direction (0 = +X, 90 = -Z) }.",
         "-- leaves: turning parts; leaf CFrame = module CFrame * CFrame.new(hinge) * CFrame.Angles(math.rad(sign * angle), 0, 0) for axis x (angle 0 = lowered, openAngle = raised).",
         "-- states: colliders of the leaf in the module frame, use exactly one state at a time (lowered: walkable, raised: blocks). A leaf module (leaf = true) has its pivot on the hinge.",
         "-- ropes: from anchor (module frame) to leafPoint (leaf frame); draw them in the game, their length changes with the angle.",
         "-- scene: placements relative to the scene centre; external = true: module of the mountain kit (on main, assets/catalog/roblox-volcano-asset-ids.md), not part of this kit.",
         "-- Status: all modules are uploaded (assets/catalog/roblox-model-ids-toyorc.md), placed in a local test place, not walk-tested, no owner approval.",
         "-- Orientation: a visual model (the uploaded MeshParts) needs an extra yaw of 180 degrees on top of the placement yaw; the boxes and sockets below do not.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, walkway = {lua(WALK)}, lavaBed = {lua(LAVA_BED)}, lavaHalfWidth = {lua(LAVA_HALF)} }},", "\tmodules = {"]
    for k, m in mods.items():
        o += [f"\t\t[{lua(k)}] = {{", f"\t\t\tasset = {lua(PREFIX + k)},", f"\t\t\tsize = {lua((m['size'][0], m['size'][2], m['size'][1]))},"]
        if m["cells"]:
            o.append(f"\t\t\tcells = {lua(cells_wh(m))},")
        if m["stack"] and m["stack"]["seat"]:
            o.append(f"\t\t\tstackSeat = {lua(m['stack']['seat'])},")
        if m["sockets"]:
            o.append("\t\t\tsockets = { " + ", ".join(lua(dict(type=s[0], position=g3(s[1:4]), yaw=s[4])) for s in m["sockets"]) + " },")
        if m["leaf"]:
            o.append("\t\t\tleaf = true,")
        if m["draw"]:
            d = m["draw"]
            o += ["\t\t\tleaves = {", "\t\t\t\t" + lua(dict(name="deck", asset=PREFIX + d["leaf"], hinge=g3((0, d["y"], d["z"])), axis=d["axis"], sign=1, openAngle=d["up"])) + ",", "\t\t\t},"]
            o.append("\t\t\tropes = { " + ", ".join(lua(dict(anchor=g3(a), leafPoint=g3(b))) for a, b in d["ropes"]) + " },")
            o.append("\t\t\tstates = {")
            for nm, a in (("lowered", 0.0), ("raised", d["up"])):
                o.append(f"\t\t\t\t{nm} = {{ angle = {lua(a)}, boxes = {{ {lua(box_row(leaf_box(d, a)))} }} }},")
            o.append("\t\t\t},")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tscene = {", f"\t\tplannedCentre = {{ {lua(SCENE_WORLD[0])}, 0, {lua(SCENE_WORLD[1])} }},", f"\t\tsize = {{ {lua(2 * SCENE_HALF)}, {lua(2 * SCENE_HALF)} }},", "\t\tplacements = {"]
    for p in scene():
        row = dict(module=p.mod, group=p.group, position=g3((p.x, p.y, p.z)), yaw=p.yaw, external=True if p.mod in EXTERNAL else None)
        o.append(f"\t\t\t{lua(row)},")
    o += ["\t\t},", "\t},", "}", ""]
    return "\n".join(o)


def main(argv):
    if "--list" in argv:
        print("\n".join(PREFIX + k for k in modules()))
        return 0
    if "--mapping" in argv:
        print(mapping_text())
        return 0
    if "--barriers" in argv:
        for k, m in modules().items():
            for b in m["boxes"] if m["barrier"] else ():
                print(f"{PREFIX}{k}\t{b.name}\t{b.zspan()[1]:.2f}")
        return 0
    if "--selftest" in argv:
        ok, _ = check()
        print(f"positive check: {len(ok)} errors")
        bad = bool(ok)
        for label, e in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or not e
        for label, e in MESH.selftest_cases(A):
            good = label.startswith("OK ")
            print(f"mesh positive check ({label[3:]}): {len(e)} errors" if good else f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or good == bool(e)
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check-mesh" in argv:
        e, lines = MESH.check(modules(), REPO / "assets/export", PREFIX, [a.removeprefix(PREFIX) for a in argv if not a.startswith("--")], "--require-glb" in argv)
        print("\n".join(lines + e))
        print(f"{len(e)} errors" if e else "mesh check OK" if any(x.startswith("ok") for x in lines) else "mesh check SKIPPED: nothing compared")
        return 1 if e else 0
    if "--check" in argv:
        e, infos = check()
        if e:
            print("\n".join(e))
            print(f"{len(e)} errors")
            return 1
        for n, i in infos.items():
            print(f"{n}: {i['modules']} modules, {i['joints']} joints, {sum(i['open'].values())} open ends, {i['reachable']}/{i['walkways']} walkways reachable by stairs")
        print(f"toy orc landscape plan OK: {len(modules())} modules")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA.relative_to(REPO).as_posix())
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print("tools/studio/toy_orc_landscape_data.luau is stale: run py -I tools/gen/toy_orc_landscape_layout.py --write")
            return 1
        print("toy orc landscape data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
