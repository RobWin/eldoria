"""Grid, collision data and composition check of the Crown castle wall kit (env-crownwall-*). Pure Python, no bpy.

  py -I tools/gen/crown_wall_layout.py --check        module rules plus the example compositions (gate line, closed ring, ring with round towers, castle with keep); exit 1 on error
  py -I tools/gen/crown_wall_layout.py --selftest     every rule with a broken variant: each one must be reported (exit 1 if one passes)
  py -I tools/gen/crown_wall_layout.py --write        write tools/studio/crown_wall_data.luau (Roblox frame, "Do not edit by hand")
  py -I tools/gen/crown_wall_layout.py --check-data   exit 1 when that file is stale (tests/crown-wall.test.mjs)

Units: studs. Blender frame: x east, y north, z up, front (outside of the castle) = -Y. A module is authored about its PIVOT = centre of the
bounding rectangle of its occupied 16 x 16 cells, ground z = 0 (tower segments: bottom of the segment, z = 0 is the walking surface of its slab).
A placement is (module, cell, yaw, level): `cell` is the lowest (x, y) cell of the turned footprint, yaw is 0 / 90 / 180 / 270 counter-clockwise
seen from above, level counts 16 stud storeys (towers only), lift is the podium height under a raised keep (0 or KLIFT). Data frame: (x, y, z) -> (x, z, -y); the yaw keeps its sign (CFrame.Angles(0, yaw, 0)).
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

# ------------------------------------------------------------------ round tower (body wider than its cell: it swallows the ends of the walls)
ROUND = ("round-base", "round-mid", "round-crown", "round-roof")
STACKS = (TOWER, ROUND)
TOWERS = TOWER + ROUND
MIDS = ("tower-mid", "round-mid")
N_FACET = 24                              # facets of 15 degrees, one centred on every opening axis
RI, RO = 8.0, 11.0                        # clear inner radius and outer radius (apothems of the 24-gon)
ROUND_OPEN = {0: (-1.5, 4.5), 90: (-3.0, 3.0), 180: (-1.5, 4.5)}      # side angle -> opening along the module's y (0, 180) or x (90) axis
ROUND_ARCH = dict(side=10.4, rise=1.6, h=12.0)
FLIGHT = dict(a0=197.5, a1=342.5, r=6.464, half=1.48, n=12, t=0.5, trim=0.56)       # degrees, counter-clockwise up; r = apothem of the chords; trim: end cut so that the box stays out of the deck
HOLE = dict(a0=262.5, a1=342.5, r=4.9)    # opening of every deck above a flight
RAIL = dict(r0=4.5, r1=4.85, h=3.0)
FLIGHT_HEAD, MAX_SLOPE = 7.0, 45.0
ROUND_CROWN = dict(r0=10.9, r1=12.2, rail=3.0, merlon=5.6)
ROUND_ROOF = dict(eave=13.6, z0=9.0 - SEG, z1=24.0 - SEG, n=12, posts=6, post_r=11.55, post_w=1.1)       # heights from the roof pivot (16 above the crown deck)
ROUND_LEAF = dict(d0=11.25, d1=17.05, t=0.45, z1=11.4)             # in-asset door leaf, standing open at a right angle to the opening
USES = ("wall", "door", "closed")

# ------------------------------------------------------------------ keep (2 x 2 cells, free-standing; one stair flight per storey, always along the +X wall)
KBODY = ("keep-base", "keep-mid", "keep-crown")                      # the stack itself
KEEP = KBODY + ("keep-turret", "keep-plinth", "keep-stair", "keep-front-turret")
SOLO = TOWERS + KEEP                      # modules that are no wall pieces
KH, KI = CELL, 14.0                       # outer half 16 (32 x 32), clear inner half 14 (28 x 28), walls 2 thick
KFLIGHT = dict(x0=10.0, x1=KI, y0=-9.5, y1=7.5, t=0.5)               # foot y0, top y1: 16 up over 17
KHOLE = dict(x0=9.6, y0=-1.5)             # stairwell of the deck above: x0..KI, y0..top of the flight
KBAN = 2.2                                # banister above the flight (measured square to it), between the stairwell edge and the flight
KRAIL = dict(x0=9.2, y0=-6.0, h=3.0, t=0.4)      # rail on the deck beside the stairwell
KDOOR = dict(w=10.0, side=9.6, rise=3.6, mount_y=-15.9, t=0.7, hinge=4.6, back=0.35, len=4.57, angle=90)
KDOOR_ZTOP = KDOOR["side"] + KDOOR["rise"]
KDOOR_LEAVES = [dict(name="Leaf1", hinge_x=-KDOOR["hinge"], run=1, sign=-1), dict(name="Leaf2", hinge_x=KDOOR["hinge"], run=-1, sign=1)]       # both open outward
KDOOR_CLEAR = 8.0                         # narrowest accepted way between the open leaves
KCHEST = (-8.0, 11.0)
KWIN = dict(w=2.8, z0=2 * SEG / 6, side=8.9, rise=1.4, ztop=4 * SEG / 6)       # arched window
KWINDOWS = {"front": {"keep-mid": (-9.0, 9.0)}, "back": {"keep-base": (-7.0, 7.0), "keep-mid": (-9.0, 9.0)}, "left": {"keep-base": (-7.0, 7.0), "keep-mid": (-7.0, 7.0)},
            "right": {"keep-base": (-9.0, 5.0), "keep-mid": (-9.0, 5.0)}}         # along x (front, back seen from outside) or y (right; left is mirrored); right: clear of the flight
KCROWN = dict(half=17.5, t=1.2, rail=3.0, merlon=5.6, par=12.2, pitch=4.8, mw=2.8)      # par: the parapet ends where the turret starts
KTURRET = dict(c=-6.6, a=2.9, h=9.0, eave=4.1, z1=17.5)              # axis at (c, c) from the cell centre = 14.6 from the axis of the keep; a: apothem of the octagon collider
KCORNERS = {(0, 0): 0, (1, 0): 90, (1, 1): 180, (0, 1): 270}         # corner cell -> yaw of its turret
KLIFT = 6.0                               # raised keep: podium height; the whole stack stands this much higher
KSTAIR = dict(foot=-HC, edge=2.0, half=8.0, steps=8, cheek=2.2, rail=2.2, pier=5.2, pier_y=-5.4)       # outer stair, frame of its two cells (keep at +Y): run foot..edge, landing edge..HC, clear half width
KBUTT = dict(x0=6.35, x1=8.0, top=19.6, mid=12.6, d0=2.2, d1=1.5, cx0=12.6, cx1=15.4, cd=2.4, ctop=9.4)     # tall pair beside the portal (on the landing) and low corner pair (from the ground)
KLANTERN = dict(w=1.5, z1=9.6)            # on the foot piers; no light, clear panes
KFRONT = dict(y=-13.9, a=4.0, low=3.8, h=15.0, eave=5.7, z1=26.5)     # central turret on the front of the crown: axis (0, y), body, cone; below the merlon tops its collider stays behind the parapet
HOUSES = {"tower-base": "nocontainer_ladder", "keep-base": "nocontainer_stair"}
N_CELLS = {"gate": 2, "stair": 2, "keep-base": 4, "keep-mid": 4, "keep-crown": 4, "keep-plinth": 4, "keep-front-turret": 4, "keep-stair": 2}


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


def polar(r, deg):
    return r * math.cos(math.radians(deg)), r * math.sin(math.radians(deg))


def spoke(name, deg, r0, r1, v0, v1, z0, z1):
    """Yawed box in the direction `deg`: r0..r1 along it, v0..v1 to its left (counter-clockwise)."""
    c, s = polar(1.0, deg)
    r, v = (r0 + r1) / 2, (v0 + v1) / 2
    return Box(name, "", (r * c - v * s, r * s + v * c, (z0 + z1) / 2), (r1 - r0, v1 - v0, z1 - z0), ex=(c, s, 0.0))


def facet(name, deg, r0, r1, z0, z1):
    hw = r1 * math.tan(math.pi / N_FACET)
    return spoke(f"{name} {deg:g}", deg, r0, r1, -hw, hw, z0, z1)


def side_box(name, side, d0, d1, u0, u1, z0, z1):
    """Box at an opening side: d outwards, u along the opening (module y for 0 / 180, module x for 90)."""
    if side == 90:
        return A(name, u0, u1, d0, d1, z0, z1)
    return A(name, *((d0, d1) if side == 0 else (-d1, -d0)), u0, u1, z0, z1)


def touched(side):
    """Facet angles that reach into the opening of `side`, and the facet edge angle (from the axis) where the full shell starts again on both u ends."""
    lo, hi = ROUND_OPEN[side]
    out, step = [], 360 / N_FACET
    ends = []
    for u, sg in ((lo, -1), (hi, 1)):
        k = 0
        while RI * math.sin(math.radians((k + 0.5) * step)) < abs(u) - 1e-9:
            k += 1
        ends.append((k + 0.5) * step)
        for i in range(k + 1):
            out.append(sg * i * step)
    ups = sorted(set(out))                 # angles measured towards +u
    ang = {0: lambda a: a, 90: lambda a: 90 - a, 180: lambda a: 180 - a}[side]
    return [ang(a) % 360 for a in ups], ends


def round_shell(openings=True, ri=RI, ro=RO):
    """24 yawed facets; around the openings the facets keep only their lintel and stepped jamb blocks close the shell up to the doorway."""
    cut = {a for sd in ROUND_OPEN for a in touched(sd)[0]} if openings else set()
    out = [facet("shell", a, ri, ro, ROUND_ARCH["h"] if a in cut else 0.0, SEG) for a in (360 / N_FACET * i for i in range(N_FACET))]
    if openings:
        for sd in ROUND_OPEN:
            for (u, sg), end in zip(((ROUND_OPEN[sd][0], -1), (ROUND_OPEN[sd][1], 1)), touched(sd)[1]):
                a0, a1 = abs(u), ro / math.cos(math.pi / N_FACET) * math.sin(math.radians(end))
                for k in range(3):
                    p, q = a0 + (a1 - a0) * k / 3, a0 + (a1 - a0) * (k + 1) / 3
                    lo, hi = sorted((sg * p, sg * q))
                    out.append(side_box(f"shell jamb {sd} {'+' if sg > 0 else '-'}{k + 1}", sd, math.sqrt(ri * ri - p * p), math.sqrt(ro * ro - q * q) - 0.02, lo, hi, 0.0, ROUND_ARCH["h"]))
    return out


def round_deck(z0=-SLAB_T, z1=0.0, hole=None):
    """Disc of radius RI as crossed bars (one bar per facet pair); with a hole the bars over it stop at the inner radius of the flight."""
    step, r = 360 / N_FACET, RI - 0.01
    hw = r * math.tan(math.pi / N_FACET)
    out = []
    if not hole:
        return [spoke(f"deck {step * i:g}", step * i, -r, r, -hw, hw, z0, z1) for i in range(N_FACET // 2)]
    inside = [step * i for i in range(N_FACET) if step * (i + 0.5) > hole["a0"] + 1e-6 and step * (i - 0.5) < hole["a1"] - 1e-6]
    for i in range(N_FACET // 2):
        a, b = step * i, step * i + 180
        if a not in inside and b not in inside:
            out.append(spoke(f"deck {a:g}", a, -r, r, -hw, hw, z0, z1))
    for a in (step * i for i in range(N_FACET)):
        if a in inside:
            hr = hole["r"]
            out.append(spoke(f"deck {a:g}", a, 0.0, hr, -hr * math.tan(math.pi / N_FACET), hr * math.tan(math.pi / N_FACET), z0, z1))
        elif (a + 180) % 360 in inside:
            out.append(spoke(f"deck {a:g}", a, 0.0, r, -hw, hw, z0, z1))
    out.append(spoke("deck landing", hole["a1"], 0.0, r - 0.09, 0.0, 1.4, z0, z1))
    return out


def flight_boxes(fl):
    """The stair as tilted boxes, one per chord: every joint ray is met at the same height on the centre line; the boxes overlap inside and close the outer wedge."""
    step = (fl["a1"] - fl["a0"]) / fl["n"]
    hs = math.radians(step) / 2
    run, rise = 2 * fl["r"] * math.tan(hs), SEG / fl["n"]
    ln = math.hypot(run, rise)
    ext = fl["half"] * math.sin(hs) * ln / run         # both boxes reach the joint ray at the outer edge
    out = []
    for i in range(fl["n"]):
        am = fl["a0"] + step * (i + 0.5)
        rad, tan = polar(1.0, am), polar(1.0, am + 90)
        d = (tan[0] * run / ln, tan[1] * run / ln, rise / ln)
        n = (-tan[0] * rise / ln, -tan[1] * rise / ln, run / ln)
        s0, s1 = -ln / 2 - (ext if i else 0.0), ln / 2 + (ext if i < fl["n"] - 1 else -fl["trim"] * ln / run)
        m = (rad[0] * fl["r"], rad[1] * fl["r"], SEG * (i + 0.5) / fl["n"])
        c = tuple(m[k] + d[k] * (s0 + s1) / 2 - n[k] * fl["t"] / 2 for k in range(3))
        # ez x ex = the way up
        out.append(Box(f"flight {i + 1}", "", c, (2 * fl["half"], s1 - s0, fl["t"]), ex=(rad[0], rad[1], 0.0), ez=n))
    return out


def rail_boxes(first, last):
    step = 360 / N_FACET
    return [facet("rail", step * i, RAIL["r0"], RAIL["r1"], 0.0, RAIL["h"]) for i in range(N_FACET) if first - 1e-6 <= step * i <= last + 1e-6]


def round_sides(name):
    """Side angle -> the boxes of a closed side (plug) and of a side with the ground door (door)."""
    out = {}
    for sd, (u0, u1) in ROUND_OPEN.items():
        v = dict(plug=[side_box(f"shell plug {sd}", sd, RI, RO - 1.0, u0, u1, 0.0, ROUND_ARCH["h"])], door=[])
        if name == "round-base":
            lf = ROUND_LEAF
            v["door"] = [side_box(f"sill {sd}", sd, RI - 0.1, RO, u0, u1, 0.0, FLOOR), side_box(f"leaf {sd}", sd, lf["d0"], lf["d1"], u0 - lf["t"], u0, FLOOR, lf["z1"])]
        out[sd] = v
    return out


def round_roof_boxes():
    rr = ROUND_ROOF
    e, rise, half = rr["eave"], rr["z1"] - rr["z0"], math.pi / rr["n"]
    ln, t, out = math.hypot(e, rise), 0.6, []
    sl, nz = rise / ln, e / ln
    for i in range(rr["n"]):
        a = 360 / rr["n"] * i
        c, s = polar(1.0, a)
        for k in range(3):
            w0, w1 = k * ln / 3, ((k + 1) * ln / 3 if k < 2 else 0.9 * ln)
            um = (w0 + w1) / 2
            r = e * (1 - um / ln) - sl * t / 2
            out.append(Box(f"roof {a:g} {k + 1}", "", (c * r, s * r, rr["z0"] + sl * um - nz * t / 2), (2 * e * math.tan(half) * (1 - w1 / ln), w1 - w0, t), ex=(-s, c, 0.0), ez=(c * sl, s * sl, nz)))
    w = rr["post_w"] / 2
    for a in roof_posts():
        out.append(spoke(f"post {a:g}", a, rr["post_r"] - w, rr["post_r"] + w, -w, w, ROUND_CROWN["merlon"] - SEG, roof_post_top()))
    return out


def roof_posts():
    return [15 + 360 / ROUND_ROOF["posts"] * i for i in range(ROUND_ROOF["posts"])]


def roof_post_top():
    rr = ROUND_ROOF
    return rr["z0"] + (rr["z1"] - rr["z0"]) * (rr["eave"] - rr["post_r"] - rr["post_w"]) / rr["eave"] - 0.6


def round_modules(flight=None, hole=None, ri=RI, ro=RO):
    fl, ho = flight or FLIGHT, hole or HOLE
    lanes = {0: (-3.0, -1.5, HC, 4.5), 90: (-3.0, -1.5, 3.0, HC), 180: (-HC, -1.5, 3.0, 4.5)}
    edges = {0: ("E", *ROUND_OPEN[0], HC, 0.0), 90: ("N", *ROUND_OPEN[90], 0.0, HC), 180: ("W", *ROUND_OPEN[180], -HC, 0.0)}
    shell = lambda: round_shell(ri=ri, ro=ro)                                                                                                # noqa: E731
    m = {"round-base": dict(boxes=round_deck(0.0, FLOOR) + shell() + flight_boxes(fl), sides=round_sides("round-base"), over=3.2),
         "round-mid": dict(boxes=round_deck(hole=ho) + shell() + rail_boxes(240, 330) + flight_boxes(fl), sides=round_sides("round-mid"), over=3.2, side_edges=edges, side_lanes=lanes)}
    c, step = ROUND_CROWN, 360 / N_FACET
    cb = round_deck(hole=ho) + rail_boxes(270, 330) + [spoke("rail end", 255, 4.95, RI - 0.1, 0.65, 0.95, 0.0, RAIL["h"])]
    for i in range(N_FACET):
        cb += [facet("crown ring", step * i, RO, c["r1"], -1.0, 0.0), facet("parapet", step * i, c["r0"], c["r1"], 0.0, c["rail"])]
        if i % 2:
            cb.append(facet("merlon", step * i, c["r0"], c["r1"], c["rail"], c["merlon"]))
    m["round-crown"] = dict(boxes=cb, over=4.5)
    m["round-roof"] = dict(boxes=round_roof_boxes(), over=6.3)
    for v in m.values():
        v.update(cells=[(0, 0)], edges=[], lanes=[], aprons=[])
    return m


# ------------------------------------------------------------------ keep
def keep_flight(fl):
    """Thin ramp flight and its banister; nothing below it, so the stairwell of the flight underneath stays open."""
    run = fl["y1"] - fl["y0"]
    ln = math.hypot(run, SEG)
    d, n = (0.0, run / ln, SEG / ln), (0.0, -SEG / ln, run / ln)

    def slab(name, x0, x1, s0, s1, u0, u1):
        s, u = (s0 + s1) / 2, (u0 + u1) / 2
        return Box(name, "", ((x0 + x1) / 2, (fl["y0"] + fl["y1"]) / 2 + d[1] * s + n[1] * u, SEG / 2 + d[2] * s + n[2] * u), (x1 - x0, s1 - s0, u1 - u0), ez=n)
    end = ln / 2 - fl["t"] * SEG / run                                  # end cut so that the box stays out of the deck
    return [slab("flight", fl["x0"], fl["x1"], -ln / 2, end, -fl["t"], 0.0), slab("banister", KHOLE["x0"], fl["x0"], -ln / 2 + KBAN * SEG / run + 0.3, end, -fl["t"], KBAN)]


def keep_deck(fl, ho):
    z0 = -SLAB_T
    return [A("deck main", -KI, ho["x0"], -KI, KI, z0, 0.0), A("deck front", ho["x0"], KI, -KI, ho["y0"], z0, 0.0), A("deck back", ho["x0"], KI, fl["y1"], KI, z0, 0.0)]


def keep_marks():
    """Markers without collision in front of the hall windows and the hall banner: HouseLayout hangs no shelf and puts no cupboard there."""
    w, t = KWIN["w"] / 2 + 0.2, 1.2
    z = dict(z0=KWIN["z0"], z1=KWIN["ztop"], collide=False, query=False)
    out = [A("nocontainer_banner", -3.4, 3.4, KI - t, KI, FLOOR, 14.0, collide=False, query=False)]
    for side in ("back", "left", "right"):
        for i, u in enumerate(KWINDOWS[side]["keep-base"]):
            rect = {"back": (u - w, u + w, KI - t, KI), "left": (-KI, -KI + t, u - w, u + w), "right": (KI - t, KI, u - w, u + w)}[side]
            out.append(A(f"nocontainer_window {side} {i + 1}", *rect, **z))
    return out


def keep_merlons():
    return [KCROWN["pitch"] * i for i in range(-2, 3)]


def octagon(name, cx, cy, a, z0, z1):
    hw = a * math.tan(math.pi / 8)
    out = [spoke(f"{name} {k + 1}", 45 * k, -a, a, -hw, hw, z0, z1) for k in range(4)]
    for b in out:
        b.c = (b.c[0] + cx, b.c[1] + cy, b.c[2])
    return out


def kstair_z(y, st=None):
    st = st or KSTAIR
    return KLIFT * (y - st["foot"]) / (st["edge"] - st["foot"])


def keep_stair_boxes(st):
    """Outer stair of the raised keep: ramp under the treads, landing at the podium top, cheek walls, piers with lanterns, buttresses."""
    y0, y1, hw, ck, bt = st["foot"], st["edge"], st["half"], st["cheek"], KBUTT
    run = y1 - y0
    ln = math.hypot(run, KLIFT)
    d, n = (run / ln, KLIFT / ln), (0.0, -KLIFT / ln, run / ln)

    def slab(name, x0, x1, s0, s1, u0, u1):                             # s along the ramp from its foot, u square to it
        s_, u = (s0 + s1) / 2, (u0 + u1) / 2
        return Box(name, "", ((x0 + x1) / 2, y0 + d[0] * s_ + n[1] * u, d[1] * s_ + n[2] * u), (x1 - x0, s1 - s0, u1 - u0), ez=n)
    out = [slab("ramp", -hw, hw, 0.0, ln, -1.0, 0.0), A("landing", -hw, hw, y1, HC, 0.0, KLIFT)]
    for k in range(1, 4):                                                 # solid support, always below the ramp surface
        a = y0 + run * k / 4
        out.append(A(f"support {k}", -hw - ck, hw + ck, a, a + run / 4, 0.0, kstair_z(a, st)))
    up = st["rail"] * run / ln
    for sx, nm in ((-1, "left"), (1, "right")):
        def bx(name, a, b, *r):
            lo, hi = sorted((sx * a, sx * b))
            return A(f"{name} {nm}", lo, hi, *r)
        lo, hi = sorted((sx * hw, sx * (hw + ck)))
        lw = KLANTERN["w"] / 2
        xm = hw + ck / 2
        out += [slab(f"cheek {nm}", lo, hi, (st["pier_y"] - y0) * ln / run, ln, -1.0, up), bx("cheek landing", hw, hw + ck, y1 - 1.0, HC, 0.0, KLIFT + st["rail"]),
                bx("pier", hw - 0.2, hw + ck + 0.2, y0, st["pier_y"], 0.0, st["pier"]), bx("lantern", xm - lw, xm + lw, (y0 + st["pier_y"]) / 2 - lw, (y0 + st["pier_y"]) / 2 + lw, st["pier"], KLANTERN["z1"]),
                bx("buttress low", bt["x0"], bt["x1"], HC - bt["d0"], HC, KLIFT, bt["mid"]), bx("buttress high", bt["x0"], bt["x1"], HC - bt["d1"], HC, bt["mid"], bt["top"]),
                bx("buttress corner", bt["cx0"], bt["cx1"], HC - bt["cd"], HC, 0.0, bt["ctop"])]
    return out


def keep_front_turret_boxes():
    """Below the merlon tops only behind the parapet (the mesh swallows the middle merlon), above them the full octagon."""
    q, z0 = KFRONT, KCROWN["merlon"]
    mid = (q["h"] + q["z1"]) / 2
    return [A("turret foot", -q["low"], q["low"], -KCROWN["half"] + KCROWN["t"], q["y"] + q["a"], 0.0, z0)] + octagon("turret", 0.0, q["y"], q["a"], z0, q["h"]) + octagon("cone low", 0.0, q["y"], 3.7, q["h"], mid) \
        + octagon("cone high", 0.0, q["y"], 1.8, mid, q["z1"] - 1.2)


def keep_modules(flight=None, hole=None, stair=None):
    fl, ho = flight or KFLIGHT, hole or KHOLE
    o, i, dw, rl = KH, KI, KDOOR["w"] / 2, KRAIL
    four = [(0, 0), (1, 0), (0, 1), (1, 1)]
    col = A("closed leaves", -dw, dw, KDOOR["mount_y"] - 0.4, KDOOR["mount_y"] + 0.4, FLOOR, KDOOR_ZTOP)
    m = {"keep-base": dict(cells=four, aprons=[(0, -1), (1, -1)], openable=dict(id="door-1", collider=col, leaves=[dict(v) for v in KDOOR_LEAVES]), boxes=[
        A("floor", -o, o, -o, o, 0.0, FLOOR), A("wall back", -o, o, i, o, 0.0, SEG), A("wall left", -o, -i, -i, i, 0.0, SEG), A("wall right", i, o, -i, i, 0.0, SEG),
        A("wall front left", -o, -dw, -o, -i, 0.0, SEG), A("wall front right", dw, o, -o, -i, 0.0, SEG), A("lintel front", -dw, dw, -o, -i, KDOOR_ZTOP, SEG),
        A("nocontainer_stair", 7.0, i, -i, fl["y0"] + 1.0, FLOOR, FLOOR + 6.0, collide=False, query=False)] + keep_marks() + keep_flight(fl))}
    rail = lambda y0: A("rail side", rl["x0"], rl["x0"] + rl["t"], y0, fl["y1"], 0.0, rl["h"])                                                # noqa: E731
    m["keep-mid"] = dict(cells=four, aprons=[], boxes=keep_deck(fl, ho) + [
        A("ring back", -o, o, i, o, 0.0, SEG), A("ring front", -o, o, -o, -i, 0.0, SEG), A("ring left", -o, -i, -i, i, 0.0, SEG), A("ring right", i, o, -i, i, 0.0, SEG), rail(rl["y0"])] + keep_flight(fl))
    c, k = KCROWN["half"], KCROWN
    cb = keep_deck(fl, ho) + [rail(ho["y0"] - rl["t"]), A("rail end", rl["x0"] + rl["t"], i, ho["y0"] - rl["t"], ho["y0"], 0.0, rl["h"])]
    for nm, x0, x1, y0, y1 in (("front", -c, c, -c, -o), ("back", -c, c, o, c), ("left", -c, -o, -o, o), ("right", o, c, -o, o)):
        cb.append(A(f"corbel {nm}", x0, x1, y0, y1, -1.0, 0.0))
    for nm, fn in (("front", lambda a, b: (a, b, -c, -c + k["t"])), ("back", lambda a, b: (a, b, c - k["t"], c)), ("left", lambda a, b: (-c, -c + k["t"], a, b)), ("right", lambda a, b: (c - k["t"], c, a, b))):
        cb.append(A(f"parapet {nm}", *fn(-k["par"], k["par"]), 0.0, k["rail"]))
        cb += [A(f"merlon {nm} {j + 1}", *fn(u - k["mw"] / 2, u + k["mw"] / 2), k["rail"], k["merlon"]) for j, u in enumerate(keep_merlons())]
    m["keep-crown"] = dict(cells=four, aprons=[], over=1.5 + 1e-6, boxes=cb)
    q = KTURRET
    mid = (q["h"] + q["z1"]) / 2
    m["keep-turret"] = dict(cells=[(0, 0)], aprons=[], over=1.5 + 1e-6, boxes=octagon("turret", q["c"], q["c"], q["a"], 0.0, q["h"]) + octagon("cone low", q["c"], q["c"], 2.6, q["h"], mid)
                            + octagon("cone high", q["c"], q["c"], 1.2, mid, q["z1"] - 1.0))
    m["keep-plinth"] = dict(cells=four, aprons=[], boxes=[A("podium", -o, o, -o, o, 0.0, KLIFT)])
    m["keep-stair"] = dict(cells=[(0, 0), (1, 0)], aprons=[(0, -1), (1, -1)], boxes=keep_stair_boxes(stair or KSTAIR))
    m["keep-front-turret"] = dict(cells=four, aprons=[], over=2.0 + 1e-6, boxes=keep_front_turret_boxes())
    for v in m.values():
        v.update(edges=[], lanes=[])
    return m


# ------------------------------------------------------------------ oriented boxes
def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def obb_overlap(a, b, eps=1e-3):
    """Separating axis test of two oriented boxes; touching faces (up to eps) do not overlap."""
    aa, ba = (a.ex, a.ey, a.ez), (b.ex, b.ey, b.ez)
    d = tuple(b.c[i] - a.c[i] for i in range(3))
    cross = [(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]) for u in aa for v in ba]
    for ax in (*aa, *ba, *cross):
        ln = math.sqrt(dot(ax, ax))
        if ln < 1e-6:
            continue
        if abs(dot(d, ax)) / ln >= sum(abs(dot(e, ax)) * h / 2 for e, h in zip(aa, a.size)) / ln + sum(abs(dot(e, ax)) * h / 2 for e, h in zip(ba, b.size)) / ln - eps:
            return False
    return True


def column(b, x, y):
    """(z low, z high) of the vertical line through (x, y) inside an oriented box, or None."""
    lo, hi = -1e9, 1e9
    dx, dy = x - b.c[0], y - b.c[1]
    for ax, size in zip((b.ex, b.ey, b.ez), b.size):
        k, h = dx * ax[0] + dy * ax[1], size / 2
        if abs(ax[2]) < 1e-9:
            if abs(k) > h + 1e-9:
                return None
            continue
        t0, t1 = sorted(((-h - k) / ax[2], (h - k) / ax[2]))
        lo, hi = max(lo, t0), min(hi, t1)
    return (b.c[2] + lo, b.c[2] + hi) if lo <= hi else None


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
    m.update(round_modules())
    m.update(keep_modules())
    for v in m.values():
        v.setdefault("trusses", [])
        v.setdefault("plug", [])
    return m


def crown_merlons():
    c = CROWN["half"]
    return [(-c, -c + 3.4), (-3.9, -0.7), (0.7, 3.9), (c - 3.4, c)]


# ------------------------------------------------------------------ placements
class P:
    """sides (round-base and round-mid only): side angle 0 / 90 / 180 in the module -> wall, door or closed."""

    def __init__(self, mod, cell, yaw=0, level=0, sides=None, lift=0.0):
        self.mod, self.cell, self.yaw, self.level, self.sides, self.lift = mod, cell, yaw, level, sides or {}, lift

    @property
    def z(self):
        return self.level * SEG + self.lift

    def use(self, side):
        return self.sides.get(side, "closed")

    def __repr__(self):
        return f"{self.mod}@{self.cell[0]},{self.cell[1]}/{self.level}"


def tower(cell, yaw=0, mids=1):
    return [P("tower-base", cell, yaw, 0)] + [P("tower-mid", cell, yaw, k + 1) for k in range(mids)] + [P("tower-crown", cell, yaw, mids + 1), P("tower-roof", cell, yaw, mids + 2)]


def round_tower(cell, yaw=0, walls=(0, 180), door=None, mids=1, roof=True):
    """walls / door: side angles in the module frame (before the yaw). Straight: walls 0 and 180, door 90. Corner: walls 90 and 180 (or 0 and 90)."""
    sd = {a: "wall" if a in walls else "door" if a == door else "closed" for a in ROUND_OPEN}
    out = [P("round-base", cell, yaw, 0, sd)] + [P("round-mid", cell, yaw, k + 1, sd) for k in range(mids)] + [P("round-crown", cell, yaw, mids + 1)]
    return out + ([P("round-roof", cell, yaw, mids + 2)] if roof else [])


def keep(cell, yaw=0, mids=1, raised=False, front=False):
    """cell: lowest cell of the 2 x 2 footprint. The four turrets turn with their corner, not with the keep. raised: on the podium, with the outer stair; front: with the central turret."""
    up = KLIFT if raised else 0.0
    body = [P("keep-base", cell, yaw, 0, lift=up)] + [P("keep-mid", cell, yaw, k + 1, lift=up) for k in range(mids)] + [P("keep-crown", cell, yaw, mids + 1, lift=up)]
    body += [P("keep-turret", (cell[0] + i, cell[1] + j), a, mids + 1, lift=up) for (i, j), a in KCORNERS.items()]
    if front:
        body.append(P("keep-front-turret", cell, yaw, mids + 1, lift=up))
    if raised:
        dx, dy = {0: (0, -1), 90: (2, 0), 180: (0, 2), 270: (-1, 0)}[yaw % 360]
        body += [P("keep-plinth", cell, yaw), P("keep-stair", (cell[0] + dx, cell[1] + dy), yaw)]
    return body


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
    return ((p.cell[0] + w / 2) * CELL, (p.cell[1] + d / 2) * CELL, p.z)


def world_cells(p, mods, which="cells"):
    mod = mods[p.mod]
    w, d = size_cells(mod)
    px, py, _ = pivot(p, mods)
    out = []
    cells = mod[which]
    if which == "aprons" and p.mod == "round-base":
        cells = [{0: (1, 0), 90: (0, 1), 180: (-1, 0)}[a] for a in ROUND_OPEN if p.use(a) == "door"]
    for i, j in cells:
        x, y = rot((i + 0.5 - w / 2) * CELL, (j + 0.5 - d / 2) * CELL, p.yaw)
        out.append((math.floor((px + x) / CELL), math.floor((py + y) / CELL)))
    return out


def module_boxes(p, mods):
    mod = mods[p.mod]
    if "sides" in mod:
        out = list(mod["boxes"])
        for a, v in mod["sides"].items():
            if p.mod == "round-base":
                out += v["door"] if p.use(a) == "door" else v["plug"]
            elif p.level != 1 or p.use(a) != "wall":
                out += v["plug"]
        return out
    return mod["boxes"] + (mod["plug"] if p.level != 1 else [])


def side_rows(p, mod, key):
    return [(a, mod[key][a]) for a in ROUND_OPEN if p.use(a) == "wall"]


def walk_lanes(p, mods):
    mod = mods[p.mod]
    if p.mod in MIDS and p.level != 1:
        return []
    return [r for _a, r in side_rows(p, mod, "side_lanes")] if "side_lanes" in mod else mod["lanes"]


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
    mod = mods[p.mod]
    if p.mod in MIDS and p.level != 1:
        return []
    return [world_edge(p, mods, e) for e in ([r for _a, r in side_rows(p, mod, "side_edges")] if "side_edges" in mod else mod["edges"])]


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
        if name not in HOUSES:
            errs += [f"{name}: box '{b.name}' starts with wall or floor (only {' and '.join(HOUSES)} are Houses)" for b in bx if b.name.startswith(("wall", "floor"))]
        else:
            if sum(b.name == "floor" for b in bx) != 1:
                errs.append(f"{name}: exactly one box named floor")
            walls = [b for b in bx if b.name.startswith("wall")]
            if sorted(b.name for b in walls) != ["wall back", "wall front left", "wall front right", "wall left", "wall right"] or any(b.tilted for b in walls):
                errs.append(f"{name}: the wall* boxes must be exactly the four sides (front in two pieces), parallel to the axes")
            mk = [b for b in bx if b.name == HOUSES[name]]
            if len(mk) != 1 or mk[0].collide or mk[0].query:
                errs.append(f"{name}: {HOUSES[name]} missing or collidable")
        want = N_CELLS.get(name, 1)
        if len(mod["cells"]) != want:
            errs.append(f"{name}: {len(mod['cells'])} cells, expected {want}")
        if name in KEEP and mod["trusses"]:
            errs.append(f"{name}: the keep has a stair, no ladder")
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
    return errs + keep_door_errors(mods["keep-base"])


# ------------------------------------------------------------------ rules of the keep
def keep_door_errors(mod):
    """The portal is one real openable: HouseContainers finds a House only through a tagged openable named door*, and HouseLayout gives nothing without a door."""
    errs, op, k, n = [], mod.get("openable"), KDOOR, "keep-base"
    errs += [f"{n}: '{b.name}' is a fixed leaf (the leaves belong to the openable)" for b in mod["boxes"] if b.name.lower().startswith("leaf")]
    if not op:
        return errs + [f"{n}: no openable door record (a House without a door gets no containers)"]
    if not op["id"].startswith("door"):
        errs.append(f"{n}: the openable must be named door*")
    if [lf["name"] for lf in op["leaves"]] != ["Leaf1", "Leaf2"]:
        errs.append(f"{n}: the double door needs Leaf1 and Leaf2")
    if any(lf["run"] * lf["sign"] != -1 for lf in op["leaves"]):
        errs.append(f"{n}: a leaf opens inward")
    span = sorted(tuple(sorted((lf["hinge_x"] - lf["run"] * k["back"], lf["hinge_x"] + lf["run"] * k["len"]))) for lf in op["leaves"])
    ends = [-k["w"] / 2] + [v for s in span for v in s] + [k["w"] / 2]
    if any(not -1e-6 <= ends[i + 1] - ends[i] <= 0.1 for i in range(0, len(ends), 2)):
        errs.append(f"{n}: the closed leaves do not fill the opening")
    if k["w"] - 2 * (k["w"] / 2 - k["hinge"] + k["t"] / 2) < KDOOR_CLEAR:
        errs.append(f"{n}: less than {KDOOR_CLEAR:g} between the open leaves")
    bb = op["collider"].aabb()
    if abs(bb[0] + k["w"] / 2) > 1e-6 or abs(bb[3] - k["w"] / 2) > 1e-6 or abs(bb[2] - FLOOR) > 1e-6 or abs(bb[5] - KDOOR_ZTOP) > 1e-6:
        errs.append(f"{n}: the door collider does not fill the doorway")
    cx, cy = KCHEST
    chest = (cx - 2.35, cy - 1.6, FLOOR, cx + 2.35, cy + 1.6, FLOOR + 4)
    errs += [f"{n}: chest spot touches '{b.name}'" for b in mod["boxes"] if b.name != "floor" and aabb_overlap(chest, b.aabb())]
    return errs


def keep_walk_errors(tw, mods, front=()):
    """Slope, headroom, steps and the way up through a whole keep, in the frame of the keep. tw: base, mids, crown (the turrets come with the crown); front: central turret, if any."""
    errs = []
    boxes = [(p, w, w.aabb()) for p in [*tw, *front] for b in module_boxes(p, mods) if b.collide for w in (Box(b.name, "", (b.c[0], b.c[1], b.c[2] + p.z), b.size, b.ex, b.ez),)]
    for (i, j), a in KCORNERS.items():
        pv = ((i - 0.5) * CELL, (j - 0.5) * CELL, tw[-1].z)
        boxes += [(None, w, w.aabb()) for b in mods["keep-turret"]["boxes"] for w in (to_world(P("keep-turret", (i, j), a), mods, b, pv),)]

    def cols(x, y):
        return [(p, w, z) for p, w, bb in boxes if bb[0] <= x <= bb[3] and bb[1] <= y <= bb[4] for z in (column(w, x, y),) if z]

    def free(rows, z):
        return not any(c[1] > z + 0.05 and c[0] < z + FLIGHT_HEAD for _p, _w, c in rows)

    def bad(rect, z):
        """Sample points of a floor rectangle (x0, x1, y0, y1) that are not solid at z or not free above it."""
        x0, x1, y0, y1 = rect
        nx, ny = int((x1 - x0) * 2), int((y1 - y0) * 2)
        n = 0
        for i in range(nx + 1):
            for j in range(ny + 1):
                rows = cols(x0 + (x1 - x0) * i / nx, y0 + (y1 - y0) * j / ny)
                n += not any(abs(c[1] - z) < 1e-3 for _p, _w, c in rows) or not free(rows, z)
        return n
    lane = (5.2, KRAIL["x0"] - 0.2)
    for p in tw[:-1]:
        z0, up = p.z + (FLOOR if p.mod == "keep-base" else 0.0), p.z + SEG
        fl = [w for q, w, _bb in boxes if q is p and w.name == "flight"]
        if len(fl) != 1:
            errs.append(f"{p}: exactly one stair flight per storey")
            continue
        bb = fl[0].aabb()
        slope = math.degrees(math.acos(fl[0].ez[2]))
        if slope > MAX_SLOPE:
            errs.append(f"{p}: flight slope {slope:.1f} is steeper than {MAX_SLOPE:g}")
        ya, yb = KFLIGHT["y0"], KFLIGHT["y1"]
        gap = low = step = 0
        for x in (KFLIGHT["x0"] + 0.4, (KFLIGHT["x0"] + KFLIGHT["x1"]) / 2, KFLIGHT["x1"] - 0.4):
            prev = z0
            for i in range(int((yb - ya) / 0.5)):
                rows = cols(x, ya + 0.1 + 0.5 * i)
                zs = [c[1] for _q, w, c in rows if w is fl[0]]
                if not zs:
                    gap += 1
                    continue
                z = max(zs[0], z0)
                low += not free([r_ for r_ in rows if r_[1] is not fl[0]], z)
                step += abs(z - prev) > 0.75
                prev = z
            step += abs(up - prev) > 1.2
        if gap:
            errs.append(f"{p}: flight has a gap at {gap} sample points")
        if low:
            errs.append(f"{p}: flight headroom is below {FLIGHT_HEAD:g} at {low} sample points")
        if step:
            errs.append(f"{p}: flight steps or does not reach the deck at {step} sample points")
        ways = [("arrival", (lane[0], 13.0, yb + 0.1, yb + 3.4), up), ("lane beside the stairwell", (*lane, -12.0, yb + 3.4), up), ("way to the foot", (lane[0], KI - 0.3, -KI + 0.3, ya - 0.1), z0)]
        if p.mod == "keep-base":
            ways.append(("doorway", (-KDOOR_CLEAR / 2, KDOOR_CLEAR / 2, -KH + 0.1, -9.0), z0))
            ways.append(("way from the door to the stair", (0.0, lane[1], -KI + 0.3, ya - 0.1), z0))
        for what, rect, z in ways:
            n = bad(rect, z)
            if n:
                errs.append(f"{p}: {what} is not solid or not free at {n} sample points")
        if bb[0] < -KI or bb[3] > KI + 1e-6 or fl[0].ex != (1, 0, 0):
            errs.append(f"{p}: the flight must run parallel to the side wall inside the room")
    return errs


def keep_front_errors(base, mods):
    """The way from the ground over the outer stair and the landing to the sill of the portal, in the frame of the keep (stair and base boxes)."""
    errs, st, oy = [], KSTAIR, -KH - HC
    boxes = [Box(b.name, "", (b.c[0], b.c[1] + oy, b.c[2]), b.size, b.ex, b.ez) for b in mods["keep-stair"]["boxes"] if b.collide]
    slope = max((math.degrees(math.acos(b.ez[2])) for b in boxes if b.name == "ramp"), default=90.0)
    if slope > MAX_SLOPE:
        errs.append(f"{base}: outer stair slope {slope:.1f} is steeper than {MAX_SLOPE:g}")
    boxes += [Box(b.name, "", (b.c[0], b.c[1], b.c[2] + base.lift), b.size, b.ex, b.ez) for b in mods["keep-base"]["boxes"] if b.collide]
    boxes = [(b, b.aabb()) for b in boxes]
    low = step = miss = 0
    wide = st["half"] - 0.3
    for i in range(int(wide * 4) + 1):
        x, z = -wide + i / 2, 0.0
        door = abs(x) <= KDOOR_CLEAR / 2
        y, end = oy + st["foot"] + 0.1, -KI - 0.1 if door else -KH - KBUTT["d0"] - 0.1        # beside the doorway: up to the buttresses
        while y < end:
            cs = [c for b, bb in boxes if bb[0] <= x <= bb[3] and bb[1] <= y <= bb[4] for c in (column(b, x, y),) if c]
            new = max([c[1] for c in cs if c[1] <= z + 0.75] + [0.0])
            step += z - new > 0.75
            low += any(c[1] > new + 0.05 and c[0] < new + FLIGHT_HEAD for c in cs)
            z, y = new, y + 0.25
        miss += abs(z - base.lift - (FLOOR if door else 0.0)) > 1e-3
    if low:
        errs.append(f"{base}: the outer stair is blocked below {FLIGHT_HEAD:g} at {low} sample points")
    if step:
        errs.append(f"{base}: the outer stair has a gap or a drop at {step} sample points")
    if miss:
        errs.append(f"{base}: the way from the ground does not reach the sill of the portal on {miss} sample lines")
    return errs


def stair_matches(stair, base, mods):
    return stair.mod == "keep-stair" and base.lift == KLIFT and stair.yaw % 360 == base.yaw % 360 and stair.z == 0 and set(world_cells(stair, mods)) == set(world_cells(base, mods, "aprons"))


def keep_leaf_errors(world, mods, pivot_fn):
    """The real arc of both portal leaves (every 2 degrees, 0.1 margin on both faces) against the colliders of all other placements."""
    errs, k = [], KDOOR
    for p, _own in world:
        if p.mod != "keep-base":
            continue
        for lf in (mods[p.mod].get("openable") or {}).get("leaves", []):
            hit = {}
            for a in range(0, k["angle"] + 1, 2):
                t = math.radians(lf["sign"] * a)
                ex = (lf["run"] * math.cos(t), lf["run"] * math.sin(t), 0.0)
                m = (k["len"] - k["back"]) / 2
                z0, z1 = FLOOR + 0.05, KDOOR_ZTOP
                w = to_world(p, mods, Box(lf["name"], "", (lf["hinge_x"] + ex[0] * m, k["mount_y"] + ex[1] * m, (z0 + z1) / 2), (k["len"] + k["back"], k["t"] + 0.2, z1 - z0), ex=ex), pivot_fn(p, mods))
                wb = w.aabb()
                for q, lst in world:
                    if q is not p:
                        for b, bb, o in lst:
                            if aabb_overlap(wb, bb, 1e-4) and obb_overlap(w, o):
                                hit.setdefault((repr(q), b.name), a)
            errs += [f"{p}: {lf['name']} hits {q} '{n}' when it is opened {a} degrees" for (q, n), a in hit.items()]
    return errs


def keep_stack_errors(ps, mods):
    errs, stacks = [], {}
    errs += [f"{p}: only the storeys and turrets of a keep can be raised" for p in ps if p.lift and p.mod not in KBODY + ("keep-turret", "keep-front-turret")]
    for p in ps:
        if p.mod in KBODY:
            stacks.setdefault(p.cell, []).append(p)
    turrets, fronts, plinths, stairs = ([p for p in ps if p.mod == f"keep-{n}"] for n in ("turret", "front-turret", "plinth", "stair"))
    used = set()
    for cell, tw in stacks.items():
        tw.sort(key=lambda p: p.level)
        n, names = len(tw), [p.mod for p in tw]
        under = [p for p in plinths if p.cell == cell]
        used |= {id(p) for p in under}
        if n < 3 or [p.level for p in tw] != list(range(n)) or names != ["keep-base"] + ["keep-mid"] * (n - 2) + ["keep-crown"]:
            errs.append(f"cell {cell}: keep must be base + 1 or more mids + crown, found {names} at levels {[p.level for p in tw]}")
            continue
        base = tw[0]
        if len({p.yaw % 360 for p in tw}) != 1:
            errs.append(f"cell {cell}: all storeys of a keep must share one yaw (the stair flights would not meet)")
        if base.lift not in (0, KLIFT) or any(p.lift != base.lift for p in tw):
            errs.append(f"cell {cell}: all storeys of a keep must share one lift, 0 or {KLIFT:g}, found {[p.lift for p in tw]}")
        steps = [p for p in stairs if stair_matches(p, base, mods)]
        used |= {id(p) for p in steps}
        if base.lift:
            if len(under) != 1 or under[0].z or under[0].yaw % 360 != base.yaw % 360:
                errs.append(f"cell {cell}: a raised keep needs one keep-plinth under it (same cell and yaw, on the ground)")
            if len(steps) != 1:
                errs.append(f"cell {cell}: a raised keep needs one keep-stair in the two cells in front of the portal (same yaw, on the ground)")
            else:
                errs += keep_front_errors(base, mods)
        elif under:
            errs.append(f"cell {cell}: keep-plinth under a keep that is not raised")
        for (i, j), a in KCORNERS.items():
            mine = [t for t in turrets if t.cell == (cell[0] + i, cell[1] + j)]
            used |= {id(t) for t in mine}
            if len(mine) != 1 or mine[0].yaw % 360 != a or mine[0].level != n - 1 or mine[0].lift != base.lift:
                errs.append(f"cell {cell}: the crown needs one keep-turret on corner {(i, j)} with yaw {a} at level {n - 1}, lift {base.lift:g}")
        fr = [t for t in fronts if t.cell == cell]
        used |= {id(t) for t in fr}
        if len(fr) > 1 or any(t.yaw % 360 != base.yaw % 360 or t.level != n - 1 or t.lift != base.lift for t in fr):
            errs.append(f"cell {cell}: at most one keep-front-turret, with the yaw of the keep at level {n - 1}, lift {base.lift:g}")
        errs += keep_walk_errors(tw, mods, fr)
    errs += [f"{t}: turret without a keep crown" for t in turrets + fronts if id(t) not in used]
    return errs + [f"{p}: {p.mod} without a raised keep that it belongs to" for p in plinths + stairs if id(p) not in used]


# ------------------------------------------------------------------ rules of round towers
def swallows(p, q, mods):
    """True when q is the wall piece at a side of the round segment p that is flagged `wall`: only then may shell boxes and q overlap."""
    if "sides" not in mods[p.mod] or p.mod not in ROUND or q.mod in SOLO:
        return False
    cells = world_cells(q, mods)
    for a in ROUND_OPEN:
        if p.use(a) == "wall":
            dx, dy = rot(*polar_cell(a), p.yaw)
            if (p.cell[0] + dx, p.cell[1] + dy) in cells:
                return True
    return False


def polar_cell(side):
    return {0: (1, 0), 90: (0, 1), 180: (-1, 0)}[side]


def side_point(side, d, u):
    return {0: (d, u), 90: (u, d), 180: (-d, u)}[side]


def round_stack_errors(tw, mods):
    """Flags, slope, headroom and the walk up through a whole round tower, in the tower frame (all segments share one yaw)."""
    errs, name = [], repr(tw[0])
    segs = [p for p in tw if "sides" in mods[p.mod]]
    if any(set(p.sides) - set(ROUND_OPEN) or set(p.sides.values()) - set(USES) for p in segs):
        errs.append(f"{name}: side flags must be wall, door or closed at the angles 0, 90 and 180")
        return errs
    if any(p.sides != segs[0].sides for p in segs):
        errs.append(f"{name}: all segments of a round tower must share the side flags")
    if sum(u == "door" for u in segs[0].sides.values()) > 1 or not {"door", "wall"} & set(segs[0].sides.values()):
        errs.append(f"{name}: a round tower needs an entrance (a wall or a door side) and at most one ground door")
    up = [(p, b, Box(b.name, "", (b.c[0], b.c[1], b.c[2] + p.level * SEG), b.size, b.ex, b.ez)) for p in tw for b in module_boxes(p, mods) if b.collide]
    boxes = [(p, w, w.aabb()) for p, _b, w in up]

    def cols(x, y):
        return [(p, w, z) for p, w, bb in boxes if bb[0] <= x <= bb[3] and bb[1] <= y <= bb[4] for z in (column(w, x, y),) if z]

    def free(rows, z, head):
        return not any(c[1] > z + 0.05 and c[0] < z + head for _p, _w, c in rows)
    for p in segs:
        z0 = p.level * SEG + (FLOOR if p.mod == "round-base" else 0.0)
        fl = [w for q, w, _bb in boxes if q is p and w.name.startswith("flight")]
        slope = max((math.degrees(math.acos(w.ez[2])) for w in fl), default=90.0)
        if slope > MAX_SLOPE:
            errs.append(f"{p}: flight slope {slope:.1f} is steeper than {MAX_SLOPE:g}")
        fa, fb = FLIGHT["a0"] + 1.0, FLIGHT["a1"] - 6.0
        gap = low = step = lost = 0
        for r in (5.6, 6.5, 7.4):
            prev = None
            for i in range(int((fb - fa) / 1.5) + 1):
                rows = cols(*polar(r, fa + 1.5 * i))
                zs = [c[1] for q, w, c in rows if q is p and w.name.startswith("flight")]
                if not zs:
                    gap += 1
                    prev = None
                    continue
                z = max(zs + [z0])
                rest = [row for row in rows if not (row[0] is p and row[1].name.startswith("flight"))]
                low += not free(rest, z, FLIGHT_HEAD)
                step += prev is not None and abs(z - prev) > 0.75
                prev = z
            if prev is not None and (p.level + 1) * SEG - prev > 1.2:
                step += 1
            for i in range(int((FLIGHT["a0"] + 360 - FLIGHT["a1"] - 5) / 3) + 1):       # the deck above: from the arrival past the three sides to the next flight
                z = (p.level + 1) * SEG
                rows = cols(*polar(r, FLIGHT["a1"] + 2.5 + 3 * i))
                lost += not any(abs(c[1] - z) < 1e-3 for _q, _w, c in rows) or not free(rows, z, FLIGHT_HEAD)
        if gap:
            errs.append(f"{p}: flight has a gap at {gap} sample points")
        if low:
            errs.append(f"{p}: flight headroom is below {FLIGHT_HEAD:g} at {low} sample points")
        if step:
            errs.append(f"{p}: flight steps or does not reach the deck at {step} sample points")
        if lost:
            errs.append(f"{p}: the way from this flight to the next one is not solid or not free at {lost} sample points")
        for a, (u0, u1) in ROUND_OPEN.items():
            if p.use(a) == ("door" if p.mod == "round-base" else "wall") and p.level < 2:
                shut = sum(not free(cols(*side_point(a, 4.25 + 0.5 * i, u0 + 0.25 + 0.5 * j)), z0, FLIGHT_HEAD) for i in range(15) for j in range(int((u1 - u0) * 2)))
                if shut:
                    errs.append(f"{p}: doorway {a} is blocked below {FLIGHT_HEAD:g} at {shut} sample points")
    return errs


def round_side_errors(world, mods, at):
    """Free space in front of a ground door, and no gap between a wall end and the shell that swallows it."""
    errs = []
    for p, own in world:
        if p.mod not in ("round-base", "round-mid") or p.level > 1:
            continue
        px, py, pz = pivot(p, mods)
        for a, (u0, u1) in ROUND_OPEN.items():
            if p.use(a) == "door" and p.mod == "round-base":
                loc = side_box("door zone", a, RO + 0.1, ROUND_LEAF["d1"] + 1.0, u0 - ROUND_LEAF["t"], u1, FLOOR, ROUND_ARCH["h"])
                zone = to_world(p, mods, loc)
                zb = zone.aabb()
                for q, lst in world:
                    hit = [b.name for b, bb, wb in lst if aabb_overlap(zb, bb, 1e-4) and not (q is p and b.name.startswith("leaf")) and obb_overlap(zone, wb)]
                    if hit:
                        errs.append(f"{p}: door zone {a} is blocked by {q} '{hit[0]}'")
            if p.use(a) == "wall":
                dx, dy = rot(*polar_cell(a), p.yaw)
                near = [q for q in at.get((p.cell[0] + dx, p.cell[1] + dy), []) if q.mod not in SOLO]
                if not near:
                    errs.append(f"{p}: side {a} is flagged wall but no wall stands there")
                    continue
                theirs = [w for q, lst in world if q in near for _b, _bb, w in lst]
                shell = [w for b, _bb, w in own if b.name.startswith("shell")]
                z, miss = (8.0 if p.mod == "round-base" else 1.0), 0
                for i in range(24):
                    u = -WALL_H + 0.25 + 0.5 * i
                    if p.mod == "round-mid" and -LANE < u * 1.0 < LANE:
                        continue                                    # only the parapets rise above the walkway
                    x, y = rot(*side_point(a, HC + 0.05, u), p.yaw)
                    has = [any(c and c[0] <= pz + z <= c[1] for c in (column(w, px + x, py + y) for w in lst)) for lst in (shell, theirs)]
                    miss += not all(has)
                if miss:
                    errs.append(f"{p}: gap between the wall end and the shell at side {a} ({miss} sample points)")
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
        tw = sorted((p for p in lst if p.mod in TOWERS), key=lambda p: p.level)
        rest = [p for p in lst if p.mod not in SOLO]
        bodies = {p.cell for p in lst if p.mod in KEEP and p.mod != "keep-turret"}
        if len(rest) + (1 if tw else 0) + len(bodies) > 1:
            errs.append(f"cell {c}: footprints overlap ({', '.join(map(str, lst))})")
        errs += [f"{p}: wall pieces stand on the ground (level 0)" for p in rest if p.level]
        if tw:
            names = [p.mod for p in tw]
            n = len(names)
            isround = names[0] in ROUND
            base_, mid_, crown_, roof_ = ROUND if isround else TOWER
            bare = isround and names[-1] == crown_                 # the round crown also ends a tower without a roof
            tail = [crown_] if bare else [crown_, roof_]
            if [p.level for p in tw] != list(range(n)) or n < 2 + len(tail) or names != [base_] + [mid_] * (n - 1 - len(tail)) + tail:
                errs.append(f"cell {c}: tower must be base + 1 or more mids + crown + roof, found {names} at levels {[p.level for p in tw]}")
            elif isround:
                errs += round_stack_errors(tw, mods)
            if len({p.yaw % 360 for p in tw}) != 1:
                errs.append(f"cell {c}: all segments of a tower must share one yaw")
    errs += keep_stack_errors(ps, mods)
    for p in ps:
        for c in world_cells(p, mods, "aprons"):
            if any(not (p.mod == "keep-base" and stair_matches(q, p, mods)) for q in at.get(c, [])):       # only the outer stair of a raised keep may stand in front of its own portal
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
            tol = mods[p.mod].get("over") or (2.0 if bb[2] >= WALK + MERLON_H else 1.2 if b.tilted else 1e-6)
            if b.name.startswith("leaf"):
                tol = CELL                                          # the open leaf stands in the empty apron cell
            if bb[0] < x0 - tol or bb[1] < y0 - tol or bb[3] > x1 + tol or bb[4] > y1 + tol:
                errs.append(f"{p}: collider '{b.name}' leaves the occupied cells (pivot or size wrong)")
            out.append((b, bb, wb))
        world.append((p, out))
    hull = [tuple(min(r[1][k] for r in lst) for k in range(3)) + tuple(max(r[1][k] for r in lst) for k in range(3, 6)) for _p, lst in world]
    for i, (p, a) in enumerate(world):
        for j in range(i + 1, len(world)):
            if not aabb_overlap(hull[i], hull[j], 1e-4):
                continue
            q, b = world[j]
            sa, sb = swallows(p, q, mods), swallows(q, p, mods)
            for ba, aa, wa in a:
                if not aabb_overlap(aa, hull[j], 1e-4) or (sa and ba.name.startswith("shell")):
                    continue
                for bb_, ab, wb in b:
                    if {(p.mod, ba.name), (q.mod, bb_.name)} == {("keep-base", "flight"), ("keep-plinth", "podium")}:
                        continue                                    # the cut end of the flight sinks 0.4 below the floor, on the ground as well as on the podium
                    if aabb_overlap(aa, ab, 1e-4) and not (sb and bb_.name.startswith("shell")) and obb_overlap(wa, wb):
                        errs.append(f"{p} '{ba.name}' overlaps {q} '{bb_.name}'")
    errs += round_side_errors(world, mods, at) + keep_leaf_errors(world, mods, pivot_fn)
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
    flat = [(q, wb, bb) for q, lst in world for _b, bb, wb in lst]
    for p in ps:
        px, py, _ = pivot(p, mods)
        for lx0, ly0, lx1, ly1 in walk_lanes(p, mods):
            (ax, ay), (bx, by) = rot(lx0, ly0, p.yaw), rot(lx1, ly1, p.yaw)
            x0, x1, y0, y1 = px + min(ax, bx), px + max(ax, bx), py + min(ay, by), py + max(ay, by)
            eats = {id(q) for q in ps if swallows(q, p, mods)}      # the shell stands on the wall end: its doorway is checked by round_stack_errors
            near = [(wb, bb) for q, wb, bb in flat if not (id(q) in eats and wb.name.startswith("shell")) and bb[0] < x1 and bb[3] > x0 and bb[1] < y1 and bb[4] > y0 and bb[5] > WALK - 0.1 and bb[2] < WALK + HEADROOM]
            hole = block = 0
            for i in range(int((x1 - x0) * 2)):
                for j in range(int((y1 - y0) * 2)):
                    x, y = x0 + 0.25 + i / 2, y0 + 0.25 + j / 2
                    over = [z for z in (column(wb, x, y) for wb, bb in near if bb[0] <= x <= bb[3] and bb[1] <= y <= bb[4]) if z]      # yawed and tilted boxes too
                    hole += not any(abs(z[1] - WALK) < 1e-3 for z in over)
                    block += any(z[1] > WALK + 1e-3 and z[0] < WALK + HEADROOM for z in over)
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
    access |= {"round stair" for p in nodes if p.mod == "round-mid" and any(q.mod == "round-base" and q.cell == p.cell and "door" in q.sides.values() for q in ps)}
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


def round_ring(depth=5, stair=3):
    """Closed ring of 8 x depth cells with round towers only: four corners (one without a roof) and two straight ones beside the gate, stair in the north side."""
    n = depth - 1
    w = [P("wall", c, y) for c, y in [((1, 0), 0), ((6, 0), 0), *(((7, k), 90) for k in range(1, n)), *(((0, k), 270) for k in range(1, n)), *(((k, n), 180) for k in range(1, 7) if k != stair)]]
    c = (90, 180)                                                 # corner use: walls towards -X and +Y of the module; no ground door (it would open to the outside)
    return [*round_tower((0, 0), 270, c), *round_tower((7, 0), 0, c), *round_tower((7, n), 90, c), *round_tower((0, n), 180, c, roof=False),
            *round_tower((2, 0), 0, (0, 180), 90), *round_tower((5, 0), 0, (0, 180), 90, mids=2), P("gate", (3, 0)), P("stair", (stair, n - 1), 180), *w]


def castle():
    """The ring with round towers, 8 cells deep, and the free-standing raised keep (two mids, central front turret) on the axis of the gate, its stair and portal facing the gate."""
    return round_ring(8, 2) + keep((3, 4), 0, 2, True, True)


EXAMPLES = {"gate_line": (gate_line, dict(allow_ends=2, need_access="ladder")), "ring": (ring, dict(ring=True, need_access="stair")),
            "round_ring": (round_ring, dict(ring=True, need_access="round stair")), "castle": (castle, dict(ring=True, need_access="round stair"))}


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
        return ((p.cell[0] + 0.5) * CELL, (p.cell[1] + 0.5) * CELL, p.z)

    def rounds(expect, ps=None, fn=None, build=None):
        """Errors of the round example that name the expected rule."""
        m = modules()
        if build:
            m.update({k: dict(v, trusses=[], plug=[]) for k, v in round_modules(**build).items()})
        if fn:
            fn(m)
        return [e for e in check_composition(ps or round_ring(), m, **EXAMPLES["round_ring"][1])[0] if expect in e]

    def no_lane_bar(m):
        m["round-mid"]["boxes"] = [b for b in m["round-mid"]["boxes"] if b.name not in ("deck 15", "deck 0")]

    def tilted_in_lane(m):
        m["round-mid"]["boxes"].append(Box("beam", "", (0.0, 1.5, 4.0), (6.0, 1.0, 1.0), ez=(0.0, 0.6, 0.8)))

    def low_beam(m):
        m["round-base"]["boxes"].append(spoke("beam", 300, 5.0, 8.0, -0.5, 0.5, 16.5, 17.0))

    def door_beam(m):
        m["round-base"]["boxes"].append(A("beam", -3.0, 3.0, 6.0, 7.0, 6.0, 7.0))

    def sunk_flight(m):
        b = next(b for b in m["round-mid"]["boxes"] if b.name == "flight 7")
        b.c = (b.c[0], b.c[1], b.c[2] - 1.5)

    def crate_outside(m):
        m["round-base"]["boxes"].append(A("crate", -1.0, 1.0, 13.0, 15.0, 0.0, 3.0))

    def yawed_post(m):                                              # crosses the wall next door, but not the shell allowance
        m["round-base"]["boxes"].append(spoke("buttress", 20, 9.0, 13.0, -1.0, 1.0, 0.0, 6.0))

    def reflag(cell, **kw):
        return [p for p in round_ring() if p.cell != cell] + round_tower(cell, **kw)

    def obb_cases():
        """The oriented test itself: two diagonal bars whose bounding boxes cross without contact must pass, the same bars moved together must not."""
        a, far, near_ = spoke("a", 45, 0, 10, -0.5, 0.5, 0, 1), spoke("b", 45, 0, 10, 2.0, 3.0, 0, 1), spoke("b", 45, 0, 10, 0.2, 1.2, 0, 1)
        ok = aabb_overlap(a.aabb(), far.aabb()) and not obb_overlap(a, far)
        return ["yawed bars overlap"] if ok and obb_overlap(a, near_) else []

    def keeps(expect, ps=None, fn=None, build=None):
        """Errors of a lone keep (two mids) or of a composition that name the expected rule."""
        m = modules()
        if build:
            m.update({k: dict(v, trusses=[], plug=[]) for k, v in keep_modules(**build).items()})
        if fn:
            fn(m)
        return [e for e in check_modules(m) + check_composition(ps or keep((0, 0), 0, 2), m)[0] if expect in e]

    def edit(name, f):
        return lambda m: f(m[name])

    def drop(name, box):
        def f(m):
            m[name]["boxes"] = [b for b in m[name]["boxes"] if b.name != box]
        return f

    def put(name, *a):
        return lambda m: m[name]["boxes"].append(A(*a))

    def door(**kw):
        return lambda m: m["keep-base"]["openable"]["leaves"][0].update(kw)
    k2 = keep((0, 0), 0, 2)
    keep_cases = [
        ("keep flight too steep", keeps("slope", build=dict(flight=dict(KFLIGHT, y1=5.0)))), ("keep flight without headroom", keeps("headroom", build=dict(hole=dict(KHOLE, y0=2.0)))),
        ("beam over the keep flight", keeps("headroom", fn=put("keep-mid", "beam", 10.0, 14.0, -5.0, -4.0, 8.0, 9.0))), ("keep flight ends too early", keeps("flight has a gap", build=dict(flight=dict(KFLIGHT, y0=-12.0, y1=5.0)))),
        ("keep flight without arrival", keeps("arrival is not solid", fn=drop("keep-mid", "deck back"))), ("keep crown without arrival", keeps("arrival is not solid", fn=drop("keep-crown", "deck back"))),
        ("keep stairwell lane blocked", keeps("lane beside the stairwell", fn=put("keep-mid", "crate", 6.0, 9.0, 0.0, 3.0, 0.0, 3.0))), ("keep stair foot blocked", keeps("way to the foot", fn=put("keep-mid", "crate", 10.0, 13.0, -13.0, -11.0, 0.0, 3.0))),
        ("keep doorway blocked", keeps("doorway is not solid", fn=put("keep-base", "bar", -5.0, 5.0, -15.0, -14.5, 5.0, 6.0))),
        ("keep with solid stair supports", keeps("headroom", fn=put("keep-mid", "support", 10.0, 14.0, 2.0, 7.0, -1.0, 9.0))),
        ("keep without an openable door", keeps("no openable door", fn=edit("keep-base", lambda b: b.pop("openable")))), ("keep door with a fixed leaf", keeps("fixed leaf", fn=put("keep-base", "leaf", -5.0, -4.5, -20.0, -16.0, 0.6, 9.0))),
        ("keep door opens inward", keeps("opens inward", fn=door(sign=1))), ("keep door does not close", keeps("do not fill", fn=door(hinge_x=-5.2))),
        ("keep door with another name", keeps("named door", fn=edit("keep-base", lambda b: b["openable"].update(id="gate-1")))),
        ("keep hall without the stair marker", keeps("nocontainer_stair missing", fn=drop("keep-base", "nocontainer_stair"))), ("keep hall with a wall missing", keeps("four sides", fn=drop("keep-base", "wall left"))),
        ("keep mid with a wall box", keeps("starts with wall", fn=put("keep-mid", "wall x", -1, 1, -1, 1, 0, 1))), ("keep with a ladder", keeps("no ladder", fn=edit("keep-mid", lambda b: b.update(trusses=[truss(TRUSS["over"], SEG + TRUSS["over"])])))),
        ("keep storey turned", keeps("share one yaw", [P(p.mod, p.cell, 180, p.level) if p.mod == "keep-mid" and p.level == 1 else p for p in k2])),
        ("keep without crown", keeps("keep must be", [p for p in k2 if p.mod != "keep-crown"])), ("keep turret missing", keeps("one keep-turret", k2[:-1])),
        ("keep turret turned", keeps("one keep-turret", k2[:-1] + [P("keep-turret", (0, 1), 0, 3)])), ("keep turret alone", keeps("turret without", k2 + [P("keep-turret", (3, 3), 0, 0)])),
        ("keep on an occupied cell", keeps("footprints overlap", k2 + [P("wall", (1, 1))])), ("two keeps overlap", keeps("footprints overlap", k2 + keep((1, 0), 0, 2))),
        ("walkway meets the keep", keeps("without an opening", k2 + [P("wall", (2, 0))])), ("keep door cell occupied", keeps("opens into the occupied cell", k2 + [P("wall", (0, -1))])),
        ("round tower side flagged towards the keep", keeps("no wall stands there", k2 + round_tower((2, 0), 0, (180,)))),
        ("keep turret inside the parapet", keeps("overlaps", fn=edit("keep-turret", lambda b: b.update(boxes=octagon("turret", -5.0, -6.6, 2.9, 0.0, 9.0))))),
    ]
    r2 = keep((0, 0), 0, 2, True, True)
    ft = next(p for p in r2 if p.mod == "keep-front-turret")

    def less(*names):
        return [p for p in r2 if p.mod not in names]

    def bump(p, **kw):
        a = dict(mod=p.mod, cell=p.cell, yaw=p.yaw, level=p.level, lift=p.lift)
        a.update(kw)
        return P(**a)
    keep_cases += [
        ("raised keep without plinth", keeps("needs one keep-plinth", less("keep-plinth"))), ("raised keep without stair", keeps("needs one keep-stair", less("keep-stair"))),
        ("plinth under a keep that is not raised", keeps("not raised", k2 + [P("keep-plinth", (0, 0))])), ("stair before a keep that is not raised", keeps("without a raised keep", k2 + [P("keep-stair", (0, -1))])),
        ("stair before a keep that is not raised blocks the door", keeps("opens into the occupied cell", k2 + [P("keep-stair", (0, -1))])),
        ("plinth alone", keeps("without a raised keep", [P("keep-plinth", (0, 0))])), ("keep stair alone", keeps("without a raised keep", [P("keep-stair", (0, 0))])),
        ("keep stair turned", keeps("needs one keep-stair", less("keep-stair") + [P("keep-stair", (0, -1), 180)])), ("keep stair one cell beside", keeps("opens into the occupied cell", less("keep-stair") + [P("keep-stair", (1, -1))])),
        ("raised keep with the wrong height", keeps("share one lift", [bump(p, lift=3.0) if p.lift else p for p in r2])), ("keep storey not raised", keeps("share one lift", [bump(p, lift=0.0) if p.mod == "keep-mid" and p.level == 1 else p for p in r2])),
        ("keep turret not raised", keeps("one keep-turret", [bump(p, lift=0.0) if p.mod == "keep-turret" and p.cell == (0, 0) else p for p in r2])), ("wall raised", keeps("can be raised", [P("wall", (0, 0), lift=KLIFT)])),
        ("wall in front of the raised portal", keeps("opens into the occupied cell", less("keep-stair") + [P("wall", (0, -1))])), ("keep stair foot occupied", keeps("opens into the occupied cell", r2 + [P("wall", (0, -2))])),
        ("post in the swing of the portal leaves", keeps("Leaf1 hits", r2, put("keep-stair", "post", -2.5, -1.5, 4.5, 5.0, KLIFT, KLIFT + 8.0))), ("buttress in the swing of the portal leaves", keeps("Leaf2 hits", r2, put("keep-stair", "buttress", 4.8, 6.0, 6.5, HC, KLIFT, KLIFT + 8.0))),
        ("outer stair too steep", keeps("outer stair slope", r2, build=dict(stair=dict(KSTAIR, edge=-3.0)))), ("outer stair without landing", keeps("gap or a drop", r2, drop("keep-stair", "landing"))),
        ("outer stair without ramp", keeps("does not reach the sill", r2, drop("keep-stair", "ramp"))), ("beam over the outer stair", keeps("outer stair is blocked", r2, put("keep-stair", "beam", -8.0, 8.0, -3.0, -2.0, 7.0, 8.0))),
        ("two front turrets", keeps("at most one keep-front-turret", r2 + [bump(ft)])), ("front turret turned", keeps("at most one keep-front-turret", less("keep-front-turret") + [bump(ft, yaw=90)])),
        ("front turret a storey too low", keeps("at most one keep-front-turret", less("keep-front-turret") + [bump(ft, level=2)])), ("front turret without a keep", keeps("turret without", [P("keep-front-turret", (0, 0))])),
        ("front turret inside the merlons", keeps("overlaps", r2, edit("keep-front-turret", lambda b: b.update(boxes=octagon("turret", 0.0, KFRONT["y"], KFRONT["a"], 0.0, 9.0))))),
        ("front turret in the way of the stair", keeps("lane beside the stairwell", r2, put("keep-front-turret", "annex", 3.0, 7.0, -12.0, -10.0, 0.0, 5.0))),
    ]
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
            ("oriented boxes", obb_cases()),
            ("round flight too steep", rounds("slope", build=dict(flight=dict(FLIGHT, a0=215.0)))),
            ("round flight without headroom", rounds("headroom", build=dict(hole=dict(HOLE, a0=292.5)))),
            ("beam over the round flight", rounds("headroom", fn=low_beam)),
            ("round flight ends too early", rounds("flight has a gap", build=dict(flight=dict(FLIGHT, a1=330.0)))),
            ("round flight with a high step", rounds("flight steps", fn=sunk_flight)),
            ("round flight runs into the doorway", rounds("walk lane is blocked", build=dict(flight=dict(FLIGHT, a0=177.5, a1=322.5)))),
            ("beam in the round doorway", rounds("doorway 90 is blocked", fn=door_beam)),
            ("round deck without lane bars", rounds("no solid deck", fn=no_lane_bar)), ("tilted beam in the round lane", rounds("walk lane is blocked", fn=tilted_in_lane)),
            ("round door zone blocked", rounds("door zone", fn=crate_outside)), ("round shell too small", rounds("gap between the wall end", build=dict(ri=6.5, ro=8.6))),
            ("yawed buttress in the wall", rounds("'buttress' overlaps", fn=yawed_post)),
            ("shell meets a wall without the flag", rounds("'shell", reflag((2, 0), walls=(180,), door=90))),
            ("wall flag without a wall", rounds("no wall stands there", reflag((2, 0), walls=(0, 90, 180)))),
            ("round door opens into a wall", rounds("opens into the occupied cell", reflag((7, 0), walls=(180,), door=90))),
            ("round flags differ", rounds("share the side flags", [P(p.mod, p.cell, p.yaw, p.level, {0: "wall"}) if p.mod == "round-mid" else p for p in round_ring()])),
            ("round tower without crown", rounds("tower must be base", [p for p in round_ring() if p.mod != "round-crown"])),
            ("no way up", comp([p for p in swap(r(), (2, 0), [P("wall", (2, 0))]) if p.mod != "stair"] + [P("wall", (2, 4), 180)], need_access=None)), *keep_cases]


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
    for mids in (2, 3):
        e, _ = check_composition([p for p in round_ring() if p.cell != (2, 0)] + round_tower((2, 0), 0, (0, 180), 90, mids), mods, **EXAMPLES["round_ring"][1])
        errs += [f"round ring with {mids} mids: {x}" for x in e]
    for yaw in (0, 90, 180, 270):
        for mids in (1, 2, 3):
            for raised, front in ((False, False), (False, True), (True, False), (True, True)):
                e, _ = check_composition(keep((0, 0), yaw, mids, raised, front), mods)
                errs += [f"keep with {mids} mids, yaw {yaw}, raised {raised}, front turret {front}: {x}" for x in e if not x.startswith("walkway cannot be reached")]        # a lone keep has no walkway
    return errs, info


def keep_numbers():
    fl = KFLIGHT
    run = fl["y1"] - fl["y0"]
    z = SEG * (KHOLE["y0"] - fl["y0"]) / run
    return (f"keep: slope {math.degrees(math.atan2(SEG, run)):.1f} degrees, flight {fl['x1'] - fl['x0']:g} wide, headroom {SEG - SLAB_T - z:.2f} at the edge of the stairwell, "
            f"landings {fl['y0'] + KI:g} and {KI - fl['y1']:g} deep, {KDOOR['w'] - 2 * (KDOOR['w'] / 2 - KDOOR['hinge'] + KDOOR['t'] / 2):.2f} between the open leaves")


def keep_front_numbers():
    st, k = KSTAIR, KDOOR
    run = st["edge"] - st["foot"]
    reach = -KH - k["mount_y"] + k["len"]
    return (f"raised keep: podium {KLIFT:g}, outer stair {math.degrees(math.atan2(KLIFT, run)):.1f} degrees, {2 * st['half']:g} wide, landing {HC - st['edge']:g} deep, "
            f"{HC - st['edge'] - reach:.2f} in front of the open leaves, {KBUTT['x0'] - k['hinge'] - k['t'] / 2:.2f} beside them")


def round_numbers():
    fl = flight_boxes(FLIGHT)
    run = 2 * FLIGHT["r"] * math.tan(math.radians((FLIGHT["a1"] - FLIGHT["a0"]) / FLIGHT["n"]) / 2) * FLIGHT["n"]
    return (f"round tower: slope {math.degrees(math.acos(fl[0].ez[2])):.1f} degrees on the centre line (radius {FLIGHT['r']:g}, run {run:.2f}), "
            f"{math.degrees(math.atan2(SEG, run * (FLIGHT['r'] - FLIGHT['half']) / FLIGHT['r'])):.1f} along the inner edge; {len(fl)} flight boxes")


# ------------------------------------------------------------------ Roblox data
def gsize(s):
    return (s[0], s[2], s[1])


GLASS_PARTS = {n: ["panes", *[f"plug-panes-{a}" for a in ROUND_OPEN]] for n in ("round-base", "round-mid")}
GLASS_PARTS.update({n: ["panes"] for n in ("keep-base", "keep-mid", "keep-stair")})


def data_text():
    mods = modules()
    d = DOOR
    o = ["-- Generated by tools/gen/crown_wall_layout.py. Do not edit by hand.",
         "-- Crown castle wall kit on a 16 stud grid. Frame: x right, y up, front (outside) = +Z, studs, module pivot = centre of its occupied cells at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0), then every box / ladder / openable relative to it.",
         "-- (A GLB import may carry its own part yaw of 180 degrees: see assets/catalog/roblox-model-ids-crown.md. This yaw is only the module yaw.)",
         "-- boxes: collision parts as in crown_tower_data.luau (visual meshes never collide). ladders = climbable TrussPart volumes.",
         "-- tower-mid: the first mid (placement first = true) is open to the walkway: remove the mesh parts named in plugParts; every other mid keeps them and adds plugBoxes.",
         "-- Only tower-base and keep-base are Houses (one box 'floor', walls 'wall*'). endcaps: plain visible stone Parts that close an open walkway end (world frame of the example).",
         "-- round-base / round-mid: `sides` lists the three possible openings (angle in the module, 0 = +X, 90 = -Z, 180 = -X); a placement names the use of each side.",
         "--   round-base: use door = remove plugParts, keep doorParts, add doorBoxes; any other use = remove doorParts, keep plugParts, add plugBoxes.",
         "--   round-mid: use wall and first = true = remove plugParts; every other side or mid keeps them and adds plugBoxes. glassParts: Glass material, clear, no light.",
         "-- keep-base: the leaves are the meshes Leaf1 / Leaf2 of the asset (field mesh), pivot at the hinge foot; position = hinge, both open outward. keep-turret: one per corner of the crown.",
         "-- Raised keep: keep-plinth and keep-stair belong together; every other keep placement then carries lift (podium height, already part of position). keep-front-turret: optional.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, storey = {lua(SEG)}, walkway = {lua(WALK)} }},",
         f"\tdoorway = {{ width = {lua(d['w'])}, height = {lua(DOOR_ZTOP - FLOOR)} }},", "\tmodules = {"]
    for name, m in mods.items():
        o += [f"\t\t[{lua(name)}] = {{", f"\t\t\tasset = {lua(PREFIX + name)},", f"\t\t\tcells = {lua([[c[0], -c[1]] for c in m['cells']])},"]
        if name == "tower-base":
            o += [f"\t\t\tassets = {lua(dict(shell=PREFIX + name, door=DOOR_ASSET))},", '\t\t\tlabel = "Crownguard wall tower",', '\t\t\tkind = "tower",', "\t\t\thouse = true,",
                  f"\t\t\tplot = {lua((CELL, CELL))},", f"\t\t\tfootprint = {lua((CELL, CELL))},", f"\t\t\theight = {lua(SEG)},",
                  f"\t\t\tdoorPoint = {lua(g((0.0, -HALF - 3.5, 0.0)))},", f"\t\t\tchestSpot = {lua(g((*CHEST_SPOT, FLOOR)))},", "\t\t\tlootSpots = {},"]
        if name == "keep-base":
            o += [f"\t\t\tassets = {lua(dict(shell=PREFIX + name))},", '\t\t\tlabel = "Crownguard keep",', '\t\t\tkind = "keep",', "\t\t\thouse = true,",
                  f"\t\t\tplot = {lua((2 * CELL, 2 * CELL))},", f"\t\t\tfootprint = {lua((2 * KH, 2 * KH))},", f"\t\t\theight = {lua(SEG)},",
                  f"\t\t\tdoorPoint = {lua(g((0.0, -KH - 3.5, 0.0)))},", f"\t\t\tchestSpot = {lua(g((*KCHEST, FLOOR)))},", "\t\t\tlootSpots = {},"]
            op, k = m["openable"], KDOOR
            cb = op["collider"]
            o += ["\t\t\topenables = {", "\t\t\t\t{", f"\t\t\t\t\tid = {lua(op['id'])}, label = \"Portal\", openAngle = {lua(k['angle'])}, openSeconds = 1, clearWidth = {lua(k['w'])},",
                  f"\t\t\t\t\tcollider = {lua(dict(position=g(cb.c), size=gsize(cb.size)))},", "\t\t\t\t\tleaves = {"]
            for lf in op["leaves"]:
                o.append("\t\t\t\t\t\t" + lua(dict(name=lf["name"], asset=PREFIX + name, mesh=lf["name"], position=g((lf["hinge_x"], k["mount_y"], FLOOR)), yaw=0.0, hingeX=(1, 0, 0), hingeY=(0, 1, 0),
                                                 hingeSign=lf["sign"], runsX=lf["run"], leafLength=k["len"], leafBack=k["back"], leafThickness=k["t"])) + ",")
            o += ["\t\t\t\t\t},", "\t\t\t\t},", "\t\t\t},"]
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
        if name in ROUND + KEEP:
            o.append(f"\t\t\tglassParts = {lua(GLASS_PARTS.get(name, []))},")
        if "sides" in m:
            o.append("\t\t\tsides = {")
            for a, v in m["sides"].items():
                o += ["\t\t\t\t{", f"\t\t\t\t\tangle = {a}, plugParts = {lua([f'plug-{a}', f'plug-panes-{a}'])},", "\t\t\t\t\tplugBoxes = { " + ", ".join(lua(box_row(b)) for b in v["plug"]) + " },"]
                if v["door"]:
                    o += [f"\t\t\t\t\tdoorParts = {lua([f'door-{a}'])},", "\t\t\t\t\tdoorBoxes = { " + ", ".join(lua(box_row(b)) for b in v["door"]) + " },"]
                o.append("\t\t\t\t},")
            o.append("\t\t\t},")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tcompositions = {"]
    for name, (fn, kw) in EXAMPLES.items():
        ps = fn()
        _e, info = check_composition(ps, mods, **kw)
        o += [f"\t\t{name} = {{", "\t\t\tplacements = {"]
        for p in ps:
            row = dict(module=p.mod, position=g(pivot(p, mods)), yaw=p.yaw, cell=[p.cell[0], -p.cell[1]], level=p.level)
            if p.lift:
                row["lift"] = p.lift
            if p.mod in MIDS:
                row["first"] = p.level == 1
            if p.mod in ("round-base", "round-mid"):
                row["sides"] = [dict(angle=a, use=p.use(a)) for a in ROUND_OPEN]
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
        print(round_numbers())
        print(keep_numbers())
        print(keep_front_numbers())
        print("crown wall plan OK: modules, gate line, closed ring, round ring and castle with keep")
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
