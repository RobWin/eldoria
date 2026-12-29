"""Single source of the toy orc great hall interior kit (env-toyorc-hall-in-*, outer orc zone): ids, sizes, sockets, colliders, one composition. Pure Python, no bpy.

  py -I tools/gen/toy_orc_hall_layout.py --check        module rules and the composition; exit 1 on error
  py -I tools/gen/toy_orc_hall_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_hall_layout.py --write        write tools/studio/toy_orc_hall_data.luau (Roblox frame)
  py -I tools/gen/toy_orc_hall_layout.py --check-data   exit 1 when that file is stale
  py -I tools/gen/toy_orc_hall_layout.py --check-mesh [--require-glb]   colliders against the exported meshes at body height, both directions
  py -I tools/gen/toy_orc_hall_layout.py --list | --barriers

Frame, units, pivot, sockets and the checks themselves come from toy_orc_landscape_layout.py (studs, z up, front = -Y, pivot = centre of the footprint on the
ground). In this kit "front" is the room side: every panel shows its inside face to -Y. This file only adds modules and one composition.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_layout as BASE  # noqa: E402
import toy_orc_landscape_mesh as MESH  # noqa: E402

A, Box, P, lua, box_row, g3 = BASE.A, BASE.Box, BASE.P, BASE.lua, BASE.box_row, BASE.g3
REPO, PREFIX, MAX_TRIS, CELL, PIVOT, status_texts = BASE.REPO, BASE.PREFIX, BASE.MAX_TRIS, BASE.CELL, BASE.PIVOT, BASE.status_texts
DATA = REPO / "tools/studio/toy_orc_hall_data.luau"
GEN = "tools/gen/toy_orc_hall.py"
DOC = "docs/TOY-ORC-HALL.md"

# ------------------------------------------------------------------ dimensions shared with the generator
HEIGHT = 24.0                                  # clear height of the hall = top of every panel; 4.3 orcs high, a third-person camera fits under the beams
THICK = 8.0                                    # panel thickness (centre line on the 8 stud half grid, inner face 4 off it)
ARCH = dict(r=6.2, z=6.0)                      # entrance: clear radius and springing height, apex 12.2, same passage as the tusk gate (12.4 wide, 12.2 high)
FLOOR = 0.6                                    # top of the paving tiles; everything else stands on it
RING = 40.0                                    # centre lines of the walls are at +-40: room 72 x 72 inside
SOUTH_WIDTH = 32.0                             # entrance module, same width as the exterior module hall-front-door
HEARTH = dict(w=28.0, d=10.0, base=9.5)
RAISE = 3.0                                    # the hall floor is raised 3.6 over the outside ground (paving top 0.6 + 3.0) to meet the 3.6 plinth of hall-front-door
PROP_TOP = 7.0                                 # static climbing rule: every collider top over the paving is <= PROP_TOP (a prop) or >= HEIGHT (wall, post shaft, hearth, door); nothing in between is a ledge
CEILING = dict(half=44.0, thick=1.0)           # invisible collision box over the whole interior: inner faces +-36, outer faces +-44, flush on the wall tops

MESH.NOT_SOLID.update({"hall-in-rug-red": "flat rug, walked over"})


def modules():
    """Same record as in the gate layout: title, summary, cat, tags, size, boxes, cells, sockets, clear, barrier, crop, place ..."""
    m = {}

    def add(key, title, de, summary, cat, tags, size, boxes, cells=None, sockets=(), clear=(), barrier=False, crop=None, place=None):
        m[key] = dict(title=title, summary=summary, de=de, cat=cat, tags=tags, size=size, boxes=boxes, cells=cells, sockets=list(sockets), clear=list(clear), barrier=barrier, walk=[], crop=crop,
                      place=place or {}, sheet=1, stairs=False, stack=None, lane=None, draw=None, leaf=False)
    one, two = [(0, 0)], [(0, 0), (1, 0)]
    pw, pe = ("panel", -8, 0, 0, 180), ("panel", 8, 0, 0, 0)
    hall = (190, 95, 503, 282)                 # chief hall block of the building sheet
    p = {"ground": "flat paving of the hall, panels stand on its top", "maxSlopeDeg": 2, "goesWith": ["hall-in-panel-stone", "hall-in-panel-shields", "hall-in-panel-banner", "hall-in-corner", "hall-in-door-frame"]}
    add("hall-in-panel-stone", "hall panel, dark stone", "Hallenwand, dunkler Stein", "Inside panel of the great hall, one cell wide: dark block masonry between two iron-banded red-brown timber posts, a timber tie beam with iron plates, diagonal braces and a hammer beam bracket under the roof", "structure",
        ["hall", "interior", "panel", "stone", "timber", "modular"], (16.6, 13.7, 24), [A("panel body", -8, 8, -4, 4, 0, HEIGHT)], one, [pw, pe], barrier=True, crop=hall, place=p)
    add("hall-in-panel-shields", "hall panel, shields and lantern", "Hallenwand mit Schilden", "Inside panel of the great hall like hall-in-panel-stone with two round red shields with iron rims on the stone and a hanging iron lantern under the hammer beam", "structure",
        ["hall", "interior", "panel", "shield", "lantern", "modular"], (16.6, 13.7, 24), [A("panel body", -8, 8, -4, 4, 0, HEIGHT)], one, [pw, pe], barrier=True, crop=hall, place=p)
    add("hall-in-panel-banner", "hall panel, skull banner", "Hallenwand mit Banner", "Inside panel of the great hall like hall-in-panel-stone with a long ragged red banner with the pale horned skull hanging from the tie beam", "structure",
        ["hall", "interior", "panel", "banner", "skull", "modular"], (16.6, 13.7, 24), [A("panel body", -8, 8, -4, 4, 0, HEIGHT)], one, [pw, pe], barrier=True, crop=hall, place=p)
    add("hall-in-corner", "hall corner", "Hallenecke", "Inside corner of the great hall: two arms of dark masonry meeting at a heavy iron-banded corner post with a bracket and a hanging lantern; pivot on the crossing of both centre lines, the arms run to -X and -Y", "structure",
        ["hall", "interior", "corner", "stone", "timber", "modular"], (12, 12, 24), [A("corner arm west", -8, 4, -4, 4, 0, HEIGHT), A("corner arm south", -4, 4, -8, -4, 0, HEIGHT), A("corner post", -5.3, -2.7, -5.3, -2.7, 0, HEIGHT)], one, [pw, ("panel", 0, -8, 0, 270)], barrier=True, crop=hall,
        place={**p, "goesWith": ["hall-in-panel-stone", "hall-in-panel-banner", "hall-in-panel-shields"]})
    r, z = ARCH["r"], ARCH["z"]
    door = [A("arch middle", -4.4, 4.4, -4, 4, z + r - 0.3, HEIGHT)]
    for sg, nm in ((-1, "left"), (1, "right")):
        def X(a, b):
            return sorted((sg * a, sg * b))
        door += [A(f"door pier {nm}", *X(r + 0.1, 16), -4, 4, 0, HEIGHT), A(f"door shoulder {nm}", *X(4.4, r + 0.1), -4, 4, z + 5.2, HEIGHT)]
    add("hall-in-door-frame", "hall entrance with tusk frame", "Halleneingang mit Hauerrahmen", "Inside face of the great hall entrance, two cells wide: round stone arch of big voussoirs in a timber frame with iron plates, two curved ivory horns over the beam, sloped stone footings and two lanterns on brackets; passage 12.4 wide, 12.2 high", "structure",
        ["hall", "interior", "door", "arch", "tusk", "horn", "lantern", "modular"], (32, 14.2, 24), door, two, [("panel", -16, 0, 0, 180), ("panel", 16, 0, 0, 0)], [(-6.0, 6.0, -30, 5, 0.7, z), (-4.2, 4.2, -30, 5, 0.7, 10.4)], barrier=True, crop=(1088, 97, 1442, 283),
        place={"ground": "flat paving, entrance side of the hall, front (-Y) to the room", "maxSlopeDeg": 2, "goesWith": ["hall-in-panel-stone", "hall-in-panel-banner", "hall-in-post-beam"]})
    hd = HEARTH
    add("hall-in-hearth-forge", "forge hearth with chimney hood", "Schmiedeherd mit Rauchfang", "Great forge hearth of dark stone: wide firebox with iron grate and glowing coals (separate glow mesh), tapering stone hood with a skull banner and a chimney stack that reaches the roof; the firebox is a recess in the solid block (collision is one block, it cannot be entered)", "prop",
        ["hall", "interior", "forge", "hearth", "fire", "chimney", "stone"], (28, 11, 24), [A("hearth block", -hd["w"] / 2, hd["w"] / 2, -hd["d"] / 2, hd["d"] / 2, 0, HEIGHT)],
        crop=hall, place={"ground": "flat paving, back against a hall panel (pivot 5 studs in front of the inner face)", "maxSlopeDeg": 2, "goesWith": ["anvil", "hall-in-table-small"]})
    add("hall-in-table-feast", "long feast table", "Lange Festtafel", "Heavy plank table 24 studs long on two trestles with iron straps, a red cloth runner with cream edges that hangs over both ends and two candle bowls", "prop", ["hall", "interior", "table", "furniture", "cloth"], (24, 6.4, 6.8),
        [A("table", -12, 12, -3.2, 3.2, 0, 4.9)], crop=(1190, 750, 1305, 808), place={"ground": "flat paving", "maxSlopeDeg": 2, "goesWith": ["hall-in-bench-long", "hall-in-rug-red"]})
    add("hall-in-bench-long", "long bench", "Lange Bank", "Plank bench 24 studs long on two trestle legs with iron straps, for the feast table", "prop", ["hall", "interior", "bench", "furniture"], (24, 3.4, 2.9),
        [A("bench", -12, 12, -1.4, 1.4, 0, 2.8)], crop=(1190, 750, 1305, 808), place={"ground": "flat paving", "maxSlopeDeg": 2, "goesWith": ["hall-in-table-feast"]})
    add("hall-in-table-small", "small work table", "Kleiner Werktisch", "Small timber table with iron straps, a stack of wooden boxes, a hammer and tongs, for the forge corner", "prop", ["hall", "interior", "table", "furniture", "forge"], (8, 5.4, 5.3),
        [A("table", -4, 4, -2.7, 2.7, 0, 4.4)], crop=(1190, 750, 1305, 808), place={"ground": "flat paving", "maxSlopeDeg": 2, "goesWith": ["hall-in-hearth-forge", "anvil"]})
    add("hall-in-rug-red", "red rug", "Roter Teppich", "Flat red rug 16 x 12 with a cream border, a pale skull panel in the middle and short fringes at both ends; no collision", "prop", ["hall", "interior", "rug", "cloth"], (16.8, 12, 0.5), [],
        crop=(1190, 750, 1305, 808), place={"ground": "flat paving", "maxSlopeDeg": 2, "goesWith": ["hall-in-table-feast"]})
    add("hall-in-post-beam", "timber post with brackets and lantern", "Holzpfosten mit Konsolen", "Free-standing red-brown timber post on a stone foot with iron bands, four knee braces carrying beam stubs under the roof and a hanging iron lantern", "structure", ["hall", "interior", "post", "beam", "lantern"], (12, 12, 24),
        [A("foot", -2.4, 2.4, -2.4, 2.4, 0, 2.0), A("post", -1.6, 1.6, -1.6, 1.6, 0, HEIGHT)], crop=hall, place={"ground": "flat paving", "maxSlopeDeg": 2, "goesWith": ["hall-in-panel-stone", "hall-in-table-feast"]})
    t = {"ground": "flat; tile on the 16 stud grid", "maxSlopeDeg": 2, "goesWith": ["hall-in-paving-b", "hall-in-panel-stone", "hall-in-corner"]}
    add("hall-in-paving-a", "hall paving, big slabs", "Hallenboden, grosse Platten", "16 stud tile of big irregular warm grey-brown flagstones with dark mortar joints; the toy flagstone tile env-toy-paving-flagstone is only 8 studs with small stones and is too fine for orc scale", "terrain", ["hall", "interior", "paving", "flagstone", "tile"],
        (16, 16, 0.9), [A("paving", -8, 8, -8, 8, 0, FLOOR)], crop=(1085, 990, 1148, 1040), place=t)
    add("hall-in-paving-b", "hall paving, long slabs", "Hallenboden, lange Platten", "16 stud tile of long irregular flagstones in staggered rows, matches hall-in-paving-a on every edge", "terrain", ["hall", "interior", "paving", "flagstone", "tile"],
        (16, 16, 0.9), [A("paving", -8, 8, -8, 8, 0, FLOOR)], crop=(1085, 990, 1148, 1040), place=t)
    return m


def merged():
    mine, base = modules(), BASE.modules()
    twice = set(mine) & set(base)
    if twice:
        raise SystemExit(f"ids exist already: {twice}")
    return {**base, **mine}


# ------------------------------------------------------------------ composition (plain stud coordinates)
def hall_inside():
    """The hall from the inside: entrance in the south wall, forge hearth in the east wall, feast tables on the west side. 72 x 72 clear, 24 high."""
    f, c = FLOOR + RAISE, RING
    o = []
    for i in range(5):                                          # paving under everything, 80 x 80
        for j in range(5):
            o.append(P("hall-in-paving-a" if (i + 2 * j) % 3 else "hall-in-paving-b", -32 + 16 * i, -32 + 16 * j, 90 * ((i * 3 + j) % 4), "floor", RAISE))
    o += [P("hall-in-corner", c, c, 0, "ring", f), P("hall-in-corner", -c, c, 90, "ring", f), P("hall-in-corner", -c, -c, 180, "ring", f), P("hall-in-corner", c, -c, 270, "ring", f)]
    north = ("hall-in-panel-banner", "hall-in-panel-shields", "hall-in-panel-shields", "hall-in-panel-banner")
    west = ("hall-in-panel-stone", "hall-in-panel-shields", "hall-in-panel-banner", "hall-in-panel-stone")
    east = ("hall-in-panel-banner", "hall-in-panel-stone", "hall-in-panel-stone", "hall-in-panel-banner")
    for k, s in enumerate((-24, -8, 8, 24)):
        o += [P(north[k], s, c, 0, "ring", f), P(west[k], -c, s, 90, "ring", f), P(east[k], c, s, 270, "ring", f)]
    o += [P("hall-in-panel-banner", -24, -c, 180, "ring", f), P("hall-in-door-frame", 0, -c, 180, "ring", f), P("hall-in-panel-banner", 24, -c, 180, "ring", f)]
    o += [P("hall-in-hearth-forge", c - 4 - HEARTH["d"] / 2, 0, 270, "forge", f), P("anvil", 10, -2, 90, "forge", f), P("hall-in-table-small", 8, 8, 270, "forge", f)]
    o += [P("hall-in-post-beam", sx, sy, 0, "posts", f) for sx in (-16, 16) for sy in (-16, 16)]
    o += [P("hall-in-table-feast", -26, 12, 90, "feast", f), P("hall-in-bench-long", -31.2, 12, 90, "feast", f), P("hall-in-bench-long", -20.8, 12, 90, "feast", f),
          P("hall-in-table-feast", -26, -20, 90, "feast", f), P("hall-in-bench-long", -31.2, -20, 90, "feast", f), P("hall-in-bench-long", -20.8, -20, 90, "feast", f), P("hall-in-rug-red", -4, -2, 0, "feast", f)]
    o += [P("war-table", 4, 29, 0, "council", f), P("weapon-rack", -10, 34.2, 0, "council", f), P("crate-stack", 31.5, 32.4, 0, "stores", f), P("barrel", 25.4, 34, 0, "stores", f), P("barrel", -29.5, 33.8, 20, "stores", f)]
    return o


COMPOSITIONS = {"hall_inside": (hall_inside, {"panel": 0})}


def comp_errors(name, ps, mods):
    return BASE.check_composition(ps, mods, COMPOSITIONS[name][1], half=90)


def ceiling_box():
    """The ceiling collider in absolute stud coordinates (z up), over the paving of the composition."""
    h, t = CEILING["half"], CEILING["thick"]
    z0 = FLOOR + RAISE + HEIGHT
    return A("hall ceiling", -h, h, -h, h, z0, z0 + t)


def ceiling_errors(name, ceil):
    if ceil is None:
        return [f"{name}: no ceiling collider over the hall"]
    e, z0 = [], FLOOR + RAISE + HEIGHT
    lo, hi = ceil.c[0] - ceil.size[0] / 2, ceil.c[0] + ceil.size[0] / 2
    lo2, hi2 = ceil.c[1] - ceil.size[1] / 2, ceil.c[1] + ceil.size[1] / 2
    if lo > -RING or hi < RING or lo2 > -RING or hi2 < RING:
        e.append(f"{name}: ceiling covers x {lo:g} to {hi:g}, y {lo2:g} to {hi2:g}; it must reach over the wall tops, at least +-{RING:g} (centre lines)")
    bottom = ceil.c[2] - ceil.size[2] / 2
    if not z0 - 1.0 <= bottom <= z0 + 0.01:
        e.append(f"{name}: ceiling bottom {bottom:g} is not on the wall tops at {z0:g}")
    return e


def static_errors(name, ps, mods):
    """No ledge to stand on: every collider top over the paving is at most PROP_TOP or at least HEIGHT. No physics is assumed, the rule only keeps the middle band empty."""
    fl, e = FLOOR + RAISE, []
    for p in ps:
        if p.group == "floor" or p.mod not in mods:
            continue
        for b in mods[p.mod]["boxes"]:
            top = b.zspan()[1] + p.z - fl
            if not b.hazard and PROP_TOP + 0.01 < top < HEIGHT - 0.01:
                e.append(f"{name}: {p.mod}@({p.x:g},{p.y:g}) {b.name} top {top:.1f} over the paving is between {PROP_TOP:g} and {HEIGHT:g}")
    return e


def hall_errors(name, ps, mods, ceil="default"):
    """Hall rules on top of the generic ones: the way from the entrance to the middle stays free, and the paving covers the whole room."""
    e = []
    solids = [(p, b) for p in ps if p.mod in mods and p.group != "floor" for b in mods[p.mod]["boxes"]]
    for p, b in solids:
        if p.mod.startswith("hall-in-door"):
            continue
        z0, z1 = b.zspan()
        z0, z1 = z0 + p.z, z1 + p.z
        if z1 <= FLOOR + RAISE + 0.01 or z0 >= 8.0:
            continue
        pts = [BASE.rot(c[0], c[1], p.yaw) for c in b.corners()]
        xs, ys = [q[0] + p.x for q in pts], [q[1] + p.y for q in pts]
        if min(xs) < 4.5 and max(xs) > -4.5 and min(ys) < 8 and max(ys) > -RING + 4:
            e.append(f"{name}: {p.mod}@({p.x:g},{p.y:g}) {b.name} stands in the way from the entrance to the middle of the hall")
    e += static_errors(name, ps, mods) + ceiling_errors(name, ceiling_box() if ceil == "default" else ceil)
    tiles = {(p.x, p.y) for p in ps if p.group == "floor"}
    for x in range(-32, 33, 16):
        for y in range(-32, 33, 16):
            if (x, y) not in tiles:
                e.append(f"{name}: no paving tile at ({x}, {y})")
    return e


def check(mods=None):
    mods = mods or merged()
    e = [x for x in BASE.check_modules(mods)]
    infos = {}
    for name, (fn, _ends) in COMPOSITIONS.items():
        ps = fn()
        e2, infos[name] = comp_errors(name, ps, mods)
        e += [f"{name}: {x}" for x in e2] + hall_errors(name, ps, mods)
    used = {p.mod for fn, _ in COMPOSITIONS.values() for p in fn()}
    e += [f"{k}: used in no composition" for k in modules() if k not in used]
    return e, infos


def selftest_cases():
    def mod(key, fn):
        m = merged()
        fn(m[key])
        return BASE.check_modules(m)

    def comp(name, fn):
        ps = COMPOSITIONS[name][0]()
        mods = merged()
        ps = fn(ps) or ps
        return comp_errors(name, ps, mods)[0] + hall_errors(name, ps, mods)

    def shift(ps, key, i=0, **kw):
        p = [q for q in ps if q.mod == key][i]
        for k, v in kw.items():
            setattr(p, k, getattr(p, k) + v)

    def box(m, name, i, v):
        b = next(b for b in m["boxes"] if b.name == name)
        b.size = tuple(v if j == i else s for j, s in enumerate(b.size))
    yield "entrance closed", mod("hall-in-door-frame", lambda m: m["boxes"].append(A("grille", -6, 6, -0.5, 0.5, 0, 12)))
    yield "entrance pier too low", mod("hall-in-door-frame", lambda m: box(m, "door pier left", 2, 4))
    yield "panel top in the climbing band", mod("hall-in-panel-stone", lambda m: box(m, "panel body", 2, 4))
    yield "banned name", mod("hall-in-panel-banner", lambda m: m["boxes"].append(A("wall", -1, 1, -1, 1, 0, 3)))
    yield "panel removed", comp("hall_inside", lambda ps: [p for p in ps if not (p.mod == "hall-in-panel-stone" and p.group == "ring" and p.x == -40 and p.y == -24)])
    yield "corner turned", comp("hall_inside", lambda ps: shift(ps, "hall-in-corner", yaw=90))
    yield "panel off the grid", comp("hall_inside", lambda ps: shift(ps, "hall-in-panel-shields", x=3))
    yield "table in the entrance way", comp("hall_inside", lambda ps: shift(ps, "hall-in-table-small", x=-6, y=-30))
    yield "post in the entrance way", comp("hall_inside", lambda ps: shift(ps, "hall-in-post-beam", x=14, y=-8))
    yield "hearth into the table", comp("hall_inside", lambda ps: shift(ps, "hall-in-hearth-forge", x=-14))
    def with_mods(fn, ceil="default"):
        m = merged()
        fn(m)
        ps = COMPOSITIONS["hall_inside"][0]()
        return comp_errors("hall_inside", ps, m)[0] + hall_errors("hall_inside", ps, m, ceil)
    yield "ledge at 12", with_mods(lambda m: m["hall-in-hearth-forge"]["boxes"].append(A("ledge", -14, 14, -5, 5, 0, 12)))
    yield "prop top at 9", with_mods(lambda m: m["hall-in-table-small"]["boxes"].append(A("shelf", -1, 1, -1, 1, 0, 9)))
    yield "no ceiling", with_mods(lambda m: None, None)
    small = A("hall ceiling", -30, 30, -30, 30, FLOOR + RAISE + HEIGHT, FLOOR + RAISE + HEIGHT + 1.0)
    yield "ceiling too small", with_mods(lambda m: None, small)
    yield "paving missing", comp("hall_inside", lambda ps: [p for p in ps if not (p.group == "floor" and p.x == 32 and p.y == 32)])


def data_text():
    o = ["-- Generated by tools/gen/toy_orc_hall_layout.py. Do not edit by hand.",
         "-- Toy orc great hall interior kit (outer orc zone). Same frame and rules as toy_orc_landscape_data.luau: x right, y up, front = +Z, studs, pivot = centre of the footprint at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0); boxes are the collision parts, the visual meshes never collide. Front = the room side of every panel.",
         f"-- Status: uploaded 2026-12-29, loaded in a disposable test place only, not placed in the game, not walk-tested, no owner approval ({DOC}).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, floor = {lua(FLOOR)}, floorTop = {lua(FLOOR + RAISE)}, height = {lua(HEIGHT)}, ring = {lua(RING)} }},", "\tmodules = {"]
    for k, m in modules().items():
        o += [f"\t\t[{lua(k)}] = {{", f"\t\t\tasset = {lua(PREFIX + k)},", f"\t\t\tsize = {lua((m['size'][0], m['size'][2], m['size'][1]))},"]
        if m["cells"]:
            o.append(f"\t\t\tcells = {lua(BASE.cells_wh(m))},")
        if m["sockets"]:
            o.append("\t\t\tsockets = { " + ", ".join(lua(dict(type=s[0], position=g3(s[1:4]), yaw=s[4])) for s in m["sockets"]) + " },")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tcompositions = {"]
    for name, (fn, _e) in COMPOSITIONS.items():
        o += [f"\t\t{name} = {{", "\t\t\tplacements = {"]
        o += [f"\t\t\t\t{lua(dict(module=p.mod, group=p.group, position=g3((p.x, p.y, p.z)), yaw=p.yaw))}," for p in fn()]
        o += ["\t\t\t},", f"\t\t\tceiling = {lua(box_row(ceiling_box()))},", "\t\t},"]
    return "\n".join(o + ["\t},", "}", ""])


def main(argv):
    if "--list" in argv:
        print("\n".join(PREFIX + k for k in modules()))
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
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check-mesh" in argv:
        only = [a.removeprefix(PREFIX) for a in argv if not a.startswith("--")] or list(modules())
        e, lines = MESH.check(merged(), REPO / "assets/export", PREFIX, only, "--require-glb" in argv)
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
            print(f"{n}: {i['modules']} modules, {i['joints']} joints, {sum(i['open'].values())} open ends")
        print(f"toy orc hall plan OK: {len(modules())} modules")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA.relative_to(REPO).as_posix())
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print("tools/studio/toy_orc_hall_data.luau is stale: run py -I tools/gen/toy_orc_hall_layout.py --write")
            return 1
        print("toy orc hall data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
