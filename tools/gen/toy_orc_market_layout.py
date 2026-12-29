"""Single source of the toy orc market square kit (env-toyorc-*, outer orc zone, village square in front of a hall): ids, sizes, sockets, colliders, one composition. Pure Python, no bpy.

  py -I tools/gen/toy_orc_market_layout.py --check        module rules and the composition; exit 1 on error
  py -I tools/gen/toy_orc_market_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_market_layout.py --write        write tools/studio/toy_orc_market_data.luau (Roblox frame)
  py -I tools/gen/toy_orc_market_layout.py --check-data   exit 1 when that file is stale
  py -I tools/gen/toy_orc_market_layout.py --check-mesh [--require-glb]   colliders against the exported meshes at body height, both directions (all ids of the three kits)
  py -I tools/gen/toy_orc_market_layout.py --list | --barriers

Frame, units, sockets and checks come from toy_orc_landscape_layout.py (studs, z up, front = -Y, pivot = centre of the footprint on the ground); the gate kit
(toy_orc_gate_layout.py) adds ground tiles, braziers, banners and tufts that this kit reuses. Both join on the `stonework` socket. This file only adds modules and one composition.
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_gate_layout as GATE  # noqa: E402
import toy_orc_landscape_layout as BASE  # noqa: E402
import toy_orc_landscape_mesh as MESH  # noqa: E402

A, Box, P, lua, box_row, g3 = BASE.A, BASE.Box, BASE.P, BASE.lua, BASE.box_row, BASE.g3
REPO, PREFIX, MAX_TRIS, CELL, PIVOT, status_texts = BASE.REPO, BASE.PREFIX, BASE.MAX_TRIS, BASE.CELL, BASE.PIVOT, BASE.status_texts
DATA = REPO / "tools/studio/toy_orc_market_data.luau"
GEN = "tools/gen/toy_orc_market.py"
DOC = "docs/TOY-ORC-MARKET.md"

# ------------------------------------------------------------------ dimensions shared with the generator
PLINTH = 3.6                                   # the hall door stands on a stone plinth; its passage floor is at this height
STEP = 0.9                                     # rise of one step of hall-steps (four steps reach the plinth)
DOOR = dict(r=6.2, z=PLINTH + 6.0, ring=2.4, depth=12.6)       # clear radius, springing height, ring thickness, plinth depth; apex at z + r = 15.8
WING_TOP = 15.6                                # collider top of the wall pieces (barrier: at least 15)

MESH.SURFACES.update({"hall-front-door": ("plinth",), "hall-steps": ("dais",)})

SIZES = {                                      # visual size (width, depth, height) measured from the built meshes, checked by the generator
    "stall-awning-red": (14.4, 10.2, 10.9), "stall-awning-tan": (13.2, 9.6, 10.1), "smithy-wagon": (24.8, 12.3, 13.0), "forge-stall": (19.6, 14.2, 17.4),
    "hall-front-door": (32, 13.9, 30.0), "hall-front-wing": (16, 7.1, 18.5), "hall-front-end-left": (16, 8.9, 21.1), "hall-front-end-right": (16, 8.9, 21.1), "hall-steps": (17.5, 9.0, 4.7),
    "lantern-hook-post": (7.7, 3.3, 11.9), "goods-table-pots": (8.8, 4.0, 5.3), "goods-barrels": (7.1, 7.0, 4.2), "goods-crates": (8.1, 6.0, 6.4), "anvil-stone-block": (9.2, 6.6, 5.8),
}


def stall_boxes(w, d, hf, hr):
    """Counter at the front, shelf at the back, four posts; the awning above 7.4 is out of reach and has no collider."""
    px, yf, yr = w / 2 - 0.9, -(d / 2 - 1.2), d / 2 - 1.2
    out = [A("counter", -px + 0.8, px - 0.8, yf - 0.4, yf + 1.9, 0, 4.5), A("shelf", -px + 0.8, px - 0.8, yr - 0.1, yr + 1.0, 0, 6.5)]
    for nm, x, y, h in (("front left", -px, yf, hf), ("front right", px, yf, hf), ("rear left", -px, yr, hr), ("rear right", px, yr, hr)):
        out.append(A(f"post {nm}", x - 0.8, x + 0.8, y - 0.8, y + 0.8, 0, h))
    return out


def wagon_boxes():
    out = [A("wagon body", -8.6, 8.6, -4.5, 4.5, 1.2, 5.7)]
    for sx, nx in ((-1, "left"), (1, "right")):
        for sy, ny in ((-1, "front"), (1, "rear")):
            out.append(A(f"wheel {ny} {nx}", sx * 5.8 - 3.1, sx * 5.8 + 3.1, sy * 5.0 - 0.6, sy * 5.0 + 0.6, 0, 6.2))
        for sy, ny in ((-1, "front"), (1, "rear")):
            out.append(A(f"post {ny} {nx}", sx * 8.0 - 0.8, sx * 8.0 + 0.8, sy * 3.6 - 0.8, sy * 3.6 + 0.8, 0, 10.4 if sy < 0 else 12.0))
    return out + [A("barrel", -12.0, -8.6, -3.0, 0.4, 0, 4.4), A("barrel small", -11.8, -9.4, 0.4, 2.8, 0, 3.0), A("crate", 8.7, 12.2, -5.7, -1.4, 0, 3.8)]


def modules():
    """Same record as in the gate layout: title, summary, cat, tags, size, boxes, cells, sockets, clear, barrier, crop, place ..."""
    m = {}

    def add(key, title, de, summary, cat, tags, boxes, cells=None, sockets=(), clear=(), barrier=False, crop=None, place=None):
        m[key] = dict(title=title, de=de, summary=summary, cat=cat, tags=tags, size=SIZES[key], boxes=boxes, cells=cells, sockets=list(sockets), clear=list(clear), barrier=barrier, walk=[], crop=crop,
                      place=place or {}, sheet=1, stairs=False, stack=None, lane=None, draw=None, leaf=False)
    one, two = [(0, 0)], [(0, 0), (1, 0)]
    sw, se = ("stonework", -8, 0, 0, 180), ("stonework", 8, 0, 0, 0)
    sp = {"ground": "flat ground on the square, open side (-Y) to the walkers", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["stall-awning-tan", "goods-table-pots", "lantern-hook-post", "goods-barrels"]}
    add("stall-awning-red", "red awning stall", "Marktstand mit rotem Sonnensegel", "Open market stall: four dark timber posts on stone feet with iron cap plates, counter with boards, shelf with clay pots, brick-red ragged awning on rafters and a hanging lantern; roof out of reach, 13 wide", "structure",
        ["market", "stall", "awning", "lantern"], stall_boxes(13.2, 9.6, 8.4, 10.0), crop=(20, 745, 113, 808), place=sp)
    add("stall-awning-tan", "tan awning stall", "Unterstand mit hellem Sonnensegel", "Open market stall with a sandy canvas awning: four timber posts, low counter with sacks, baskets and fruit, rafters with iron caps", "structure",
        ["market", "stall", "awning", "canvas"], stall_boxes(12.0, 8.6, 7.8, 9.2), crop=(192, 745, 282, 808), place=sp)
    add("smithy-wagon", "smith wagon", "Schmiedewagen", "Timber wagon on four spoked wheels with a lit forge box, an iron anvil, tools hanging under a brick-red awning on four posts, a barrel and an iron-cornered crate beside it", "structure",
        ["wagon", "smith", "forge", "anvil", "market"], wagon_boxes(), crop=(1075, 880, 1165, 945),
        place={"ground": "flat ground, working side (-Y) to the square", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["anvil-stone-block", "forge-stall", "goods-barrels"]})
    add("forge-stall", "forge stall", "Schmiedeschuppen", "Open smithy shed on four heavy posts with iron plates and ivory horns on the front corners, brick-red plank roof, stone furnace with a glowing arched mouth and a tall chimney, hanging lantern, wood stack and quench barrel", "structure",
        ["forge", "smith", "furnace", "horn", "market"],
        [A("furnace", -4.7, 4.7, 1.4, 5.9, 0, 7.2), A("wood stack", -7.2, -4.9, -2.4, 1.0, 0, 3.6), A("quench barrel", 4.9, 7.0, -1.6, 0.5, 0, 4.4)]
        + [A(f"post {n}", x - 0.9, x + 0.9, y - 0.9, y + 0.9, 0, h) for n, x, y, h in (("front left", -7.0, -5.0, 12.2), ("front right", 7.0, -5.0, 12.2), ("rear left", -7.0, 5.0, 14.0), ("rear right", 7.0, 5.0, 14.0))],
        crop=(790, 745, 860, 830), place={"ground": "flat ground, open side (-Y) to the square", "maxSlopeDeg": 3, "clearanceStuds": 3, "goesWith": ["anvil-stone-block", "smithy-wagon", "goods-crates"]})
    px = DOOR["r"]
    z0 = DOOR["z"] + DOOR["r"]
    door = [A("plinth", -16, 16, -6.3, 6.3, 0, PLINTH)]
    for sg, nm in ((-1, "left"), (1, "right")):
        a, b = sorted((sg * px, sg * 16))
        door.append(A(f"pier {nm}", a, b, -5.4, 5.4, PLINTH, 22.5))
    door.append(A("lintel", -px, px, -5.4, 5.4, z0 + 0.1, 22.5))
    add("hall-front-door", "hall front door", "Hallenportal", "Walkable great hall entrance, two cells wide: stone piers on a 3.6 plinth, round stone arch with a timber arch frame and iron straps, passage 12.4 wide and 12 high with plank lining and hanging lanterns, three skull banners, two giant ivory horns and a timber crest", "structure",
        ["hall", "gate", "arch", "door", "banner", "horn", "modular"], door, two, [("stonework", -16, 0, 0, 180), ("stonework", 16, 0, 0, 0)],
        clear=[(-6.0, 6.0, -7, 7, PLINTH + 0.7, 10.0)], barrier=True, crop=(850, 495, 950, 558),
        place={"ground": "flat ground, steps in front (-Y)", "maxSlopeDeg": 2, "goesWith": ["hall-steps", "hall-front-wing", "hall-front-end-left", "hall-front-end-right", "fire-plinth-tall"]})
    wing = {"ground": "flat ground on the 16 stud grid", "maxSlopeDeg": 3, "goesWith": ["hall-front-door", "hall-front-end-left", "hall-front-end-right", "stonework-high"]}
    add("hall-front-wing", "hall front wing", "Hallenfront-Seitenteil", "Wall piece beside the hall door: dark block masonry, timber frame storey with braces and iron plates, crest of pointed stakes; joins the door, other wings, ends and `stonework`", "structure",
        ["hall", "stone", "timber", "palisade", "modular"], [A("stonework", -8, 8, -2.9, 2.9, 0, WING_TOP)], one, [sw, se], barrier=True, crop=(413, 345, 478, 415), place=wing)
    for side, sgn in (("left", -1), ("right", 1)):
        x0, x1 = sorted((sgn * 1.0, -sgn * 8))
        a, b = sorted((sgn * 7.9, sgn * 1.0))
        add(f"hall-front-end-{side}", f"hall front end {side}", f"Hallenfront-Ende {'links' if sgn < 0 else 'rechts'}", f"{side.title()} end of the hall front: corner tower of block masonry with timber cap, horns, a skull banner and a lit fire basket on top, the wall piece joins on the inner side", "structure",
            ["hall", "tower", "stone", "fire", "banner", "modular"], [A("stonework", x0, x1, -2.9, 2.9, 0, WING_TOP), A("tower", a, b, -3.9, 3.9, 0, 17.4)], one, [se if sgn < 0 else sw], barrier=True, crop=(335, 345, 408, 418), place=wing)
    add("hall-steps", "broad stone steps", "Breite Steintreppe", "Four broad steps of block stone with stone cheeks, rises 0.9 per step to the hall plinth at 3.6", "structure", ["stairs", "steps", "stone", "hall"],
        [A(f"dais {k}", -7.0, 7.0, -4.4 + 2.2 * (k - 1), 4.4, 0, STEP * k) for k in range(1, 5)]
        + [A(f"cheek {n} {k}", x0, x1, -4.4 + 2.2 * (k - 1), -4.4 + 2.2 * k, 0, 1.0 + 0.9 * k) for n, x0, x1 in (("left", -8.6, -7.0), ("right", 7.0, 8.6)) for k in range(1, 5)],
        crop=(165, 640, 230, 705), place={"ground": "flat ground in front of the hall door, back edge (+Y) against the plinth", "maxSlopeDeg": 2, "goesWith": ["hall-front-door", "fire-plinth-tall"]})
    add("lantern-hook-post", "lantern hook post", "Laternenpfosten mit Haken", "Square timber post on a braced foot with an iron hook arm, a chain and a lit lantern", "prop", ["lantern", "light", "post"],
        [A("post", -2.5, -1.1, -0.8, 0.8, 0, 11.6), A("foot", -3.6, -0.0, -1.6, 1.6, 0, 1.6)], crop=(285, 870, 330, 935),
        place={"ground": "square, beside stalls and path", "maxSlopeDeg": 6, "goesWith": ["stall-awning-red", "stall-awning-tan"]})
    gp = {"ground": "flat ground, beside stalls and walls", "maxSlopeDeg": 6, "goesWith": ["stall-awning-red", "smithy-wagon", "forge-stall"]}
    add("goods-table-pots", "goods table with pots", "Warentisch mit Toepfen", "Low timber table with clay pots and jugs, a basket of red fruit and a stack of small bowls", "prop", ["table", "pots", "goods", "market"],
        [A("table", -4.3, 4.3, -1.9, 1.9, 0, 4.4)], crop=(868, 745, 925, 808), place=gp)
    add("goods-barrels", "barrel group", "Fassgruppe", "Three iron-hooped stave barrels and a sack, tightly grouped", "prop", ["barrel", "storage", "goods"],
        [A("barrel 1", -3.5, -0.2, -3.2, 0.1, 0, 4.4), A("barrel 2", 0.2, 3.5, -2.6, 0.7, 0, 4.4), A("barrel 3", -1.7, 1.6, 0.8, 3.4, 0, 4.4), A("sack", 1.7, 3.6, 1.2, 3.3, 0, 2.2)], crop=(393, 745, 443, 808), place=gp)
    add("goods-crates", "iron-cornered crates", "Kisten mit Eisenecken", "Two large timber crates with iron corner plates and rivets, a small crate on top and a sack", "prop", ["crate", "storage", "goods", "iron"],
        [A("crate low", -3.4, 1.0, -2.6, 2.0, 0, 3.8), A("crate high", -1.2, 2.2, -1.5, 1.7, 3.8, 6.4), A("crate side", 1.0, 3.4, -2.6, -0.1, 0, 3.2), A("sack", 1.5, 3.7, 0.6, 2.8, 0, 2.2)], crop=(335, 745, 390, 808), place=gp)
    add("anvil-stone-block", "anvil on stone block", "Amboss auf Steinblock", "Iron anvil on a stepped grey stone block with iron cap bands, a hammer lying beside it", "prop", ["anvil", "smith", "stone", "iron"],
        [A("block", -4.3, 4.3, -3.1, 3.1, 0, 3.4), A("anvil", -3.0, 3.0, -1.4, 1.4, 3.4, 5.8)], crop=(1165, 880, 1225, 945),
        place={"ground": "flat ground in front of the forge", "maxSlopeDeg": 3, "goesWith": ["forge-stall", "smithy-wagon"]})
    return m


def merged():
    mine, base = modules(), GATE.merged()
    twice = set(mine) & set(base)
    if twice:
        raise SystemExit(f"ids exist already: {twice}")
    return {**base, **mine}


# ------------------------------------------------------------------ composition (plain stud coordinates)
FRONT = 56.0                                   # y of the hall front line
DOOR_Y = FRONT
STEPS_Y = DOOR_Y - 6.3 - 4.4


def market_square():
    """The hall front seen from the square: door with steps and braziers, wings and ends, a smith wagon, stalls and goods on both sides, a forge shed with its anvil block, lanterns, ground tiles."""
    o = [P("hall-front-door", 0, DOOR_Y, 0, "hall"), P("hall-steps", 0, STEPS_Y, 0, "hall"), P("fire-plinth-tall", -11.0, STEPS_Y + 1.5, 0, "hall"), P("fire-plinth-tall", 11.0, STEPS_Y + 1.5, 0, "hall")]
    o += [P("hall-front-wing", -24, FRONT, 0, "hall"), P("hall-front-wing", 24, FRONT, 0, "hall"), P("hall-front-wing", -40, FRONT, 0, "hall"), P("hall-front-wing", 40, FRONT, 0, "hall"),
          P("hall-front-end-left", -56, FRONT, 0, "hall"), P("hall-front-end-right", 56, FRONT, 0, "hall")]
    o += [P("lookout-horned", -42, FRONT + 18, 0, "hall"), P("lookout-horned", 42, FRONT + 18, 0, "hall")]
    # left side: smith wagon with its open side to the square, barrels and crates beside it, tan stall further back
    o += [P("smithy-wagon", -23, 8, 90, "left", 0.6), P("goods-barrels", -27, -10, 20, "left", 0.6), P("goods-crates", -37, 8, 100, "left", 0.6), P("goods-barrels", -35, 26, 70, "left", 0.6),
          P("stall-awning-tan", -26, 40, 90, "left", 0.6), P("goods-table-pots", -17, 40, 90, "left", 0.6)]
    # right side: red stall with a lantern post and goods, forge shed with the anvil block in front
    o += [P("stall-awning-red", 25, 14, -90, "right", 0.6), P("goods-table-pots", 16.5, 16, -90, "right", 0.6), P("goods-barrels", 34, 28, 200, "right", 0.6), P("lantern-hook-post", 17, 28, 0, "right", 0.6),
          P("forge-stall", 30, 40, -90, "right", 0.6), P("anvil-stone-block", 17, 42, 90, "right", 0.6), P("goods-crates", 36, 4, 250, "right", 0.6)]
    o += [P("banner-tall", 15, 34, 0, "props", 0.6), P("banner-tall", -15, 34, 0, "props", 0.6), P("fire-plinth", 9, 26, 0, "props", 0.6)]
    for i in range(9):
        for j in range(7):
            x, y = -64 + 16 * i, -32 + 16 * j
            edge = abs(x) >= 64
            o.append(P("ground-green" if edge and j in (0, 6) else "ground-dirt-edge" if edge else "ground-dirt", x, y, (0 if x > 0 else 180) if edge else 90 * ((i + j) % 4), "ground"))
    for i, (x, y) in enumerate(((-11, 2), (12, -6), (-6, 34), (7, 42), (-48, 20), (50, 22), (-12, -14), (14, 12), (0, 26), (-50, 4), (46, 44), (-48, 44), (52, 6), (-9, 20), (10, 34), (-44, -8))):
        o.append(P("tuft-green-a" if i % 2 else "tuft-green-b", x, y, 53 * i, "plants", 0.6))
    return o


_K = (0.70, 0.67, 0.74)
_R = (0.62, 0.62, 0.72)
ROCKS = {"market_square": [
    ("ENV-602", -150, 150, -8, 0, 1.4, (0.70, 0.82, 1.0)), ("ENV-602", 40, 190, -10, 0, 1.3, (0.70, 0.82, 1.0)), ("ENV-602", 170, 140, -8, 0, 1.2, (0.70, 0.82, 1.0)), ("ENV-601", -96, 90, -3, 40, 1.0, _K), ("ENV-601", 98, 92, -3, 120, 1.0, _K),
    ("env-toy-rock-chunk-a", -52, -14, 0.4, 20, 1.2, _R), ("env-toy-rock-chunk-a", 50, -18, 0.4, 160, 1.0, _R), ("env-toy-rock-boulder-a", 58, 14, 0.2, 0, 1.0, _R), ("env-toy-rock-chunk-a", 14, -22, 0.5, 70, 0.6, _R), ("env-toy-rock-chunk-a", -16, 20, 0.5, 10, 0.4, _R),
    ("env-toy-spruce-a", -30, 84, 0.6, 0, 1.2, None), ("env-toy-spruce-b", 8, 92, 0.6, 0, 1.3, None), ("env-toy-spruce-b", 34, 88, 0.6, 0, 1.2, None), ("env-toy-spruce-a", -64, 80, 0.6, 0, 1.2, None), ("env-toy-spruce-a", 72, 84, 0.6, 0, 1.1, None),
    ("env-toy-spruce-b", -72, 20, 0.6, 0, 1.1, None), ("env-toy-spruce-a", 76, 30, 0.6, 0, 1.0, None),
]}
COMPOSITIONS = {"market_square": (market_square, {"stonework": 0})}
LANES = {"market_square": (-7.0, 7.0, -34, 46)}


def rock_errors(name, rocks):
    x0, x1, y0, y1 = LANES[name]
    e = []
    for k, x, y, _z, _yaw, q, _t in rocks:
        r = (16 if k == "ENV-602" else 13 if k == "ENV-613" else 8 if k.startswith("ENV-") else 5 if "spruce" in k else 3) * q
        if x0 - r < x < x1 + r and y0 - r < y < y1 + r:
            e.append(f"{name}: {k} at ({x:g}, {y:g}) stands in the way to the hall door")
    return e


def door_errors(ps, mods):
    """Every hall door needs wings or ends on both sides, steps in front and nothing in front of the steps."""
    e = []
    for d in (p for p in ps if p.mod == "hall-front-door"):
        for sg in (-1, 1):
            if not any(q.mod.startswith("hall-front-") and q is not d and abs(q.x - (d.x + sg * 24)) < 0.01 and abs(q.y - d.y) < 0.01 for q in ps):
                e.append(f"hall-front-door@({d.x:g},{d.y:g}): no wing or end at {'right' if sg > 0 else 'left'}")
        if not any(q.mod == "hall-steps" and abs(q.x - d.x) < 0.01 and abs(q.y - (d.y - 6.3 - 4.4)) < 0.01 for q in ps):
            e.append(f"hall-front-door@({d.x:g},{d.y:g}): steps are missing or not against the plinth")
    return e


def comp_errors(name, ps, mods):
    e, info = BASE.check_composition(ps, mods, COMPOSITIONS[name][1], half=170)
    return e + door_errors(ps, mods), info


def door_module_errors(mods):
    """The passage needs a lintel over its whole width above the free volume (it is out of body height, so the mesh check cannot see it)."""
    m = mods["hall-front-door"]
    top = max(v[5] for v in m["clear"])
    if not any(b.name == "lintel" and b.c[0] - b.size[0] / 2 <= -DOOR["r"] + 1e-6 and b.c[0] + b.size[0] / 2 >= DOOR["r"] - 1e-6 and b.zspan()[0] > top for b in m["boxes"]):
        return ["hall-front-door: no lintel collider over the whole passage above the free volume"]
    return []


def door_mesh_errors(drop=()):
    """Mesh check on a synthetic mesh that follows the door's colliders; the colliders named in `drop` are deleted, the mesh stays."""
    m = merged()["hall-front-door"]
    blocks = []
    for b in m["boxes"]:
        c = b.corners()
        blocks.append(tuple(v for i in range(3) for v in (min(q[i] for q in c), max(q[i] for q in c)))[0:2] + tuple(v for i in (1, 2) for v in (min(q[i] for q in c), max(q[i] for q in c))))
    boxes = [b for b in m["boxes"] if b.name not in drop]
    tris = MESH.parse_glb(MESH._glb(blocks))
    return MESH.errors("hall-front-door", MESH.measure(tris, boxes, m["clear"], (), m["barrier"], MESH.surface_boxes("hall-front-door", boxes)))


def check(mods=None):
    mods = mods or merged()
    mine = modules()
    e = [x for x in BASE.check_modules(mods) if x.split(":")[0] in mine] + door_module_errors(mods) + door_mesh_errors()
    infos = {}
    for name, (fn, _ends) in COMPOSITIONS.items():
        ps = fn()
        e2, infos[name] = comp_errors(name, ps, mods)
        e += [f"{name}: {x}" for x in e2] + rock_errors(name, ROCKS[name])
    used = {p.mod for fn, _ in COMPOSITIONS.values() for p in fn()}
    e += [f"{k}: used in no composition" for k in mine if k not in used]
    return e, infos


def selftest_cases():
    def mod(key, fn):
        m = merged()
        fn(m[key])
        return [x for x in BASE.check_modules(m) if x.split(":")[0] == key]

    def comp(name, fn):
        ps = COMPOSITIONS[name][0]()
        return comp_errors(name, fn(ps) or ps, merged())[0]

    def shift(ps, key, **kw):
        p = next(q for q in ps if q.mod == key)
        for k, v in kw.items():
            setattr(p, k, getattr(p, k) + v)

    def box(m, name, i, v):
        b = next(b for b in m["boxes"] if b.name == name)
        b.size = tuple(v if j == i else s for j, s in enumerate(b.size))
    yield "door passage closed", mod("hall-front-door", lambda m: m["boxes"].append(A("grille", -6, 6, -0.5, 0.5, PLINTH, PLINTH + 12)))
    yield "door pier too low", mod("hall-front-door", lambda m: box(m, "pier left", 2, 2))
    yield "door lintel too low", mod("hall-front-door", lambda m: m["boxes"].append(A("beam", -5, 5, -1, 1, PLINTH + 4, PLINTH + 8)))
    yield "door piers deleted, mesh stays", door_mesh_errors(("pier left", "pier right"))
    yield "door left pier deleted, mesh stays", door_mesh_errors(("pier left",))
    yield "door right pier deleted, mesh stays", door_mesh_errors(("pier right",))
    yield "door lintel deleted", door_module_errors({"hall-front-door": {**merged()["hall-front-door"], "boxes": [b for b in merged()["hall-front-door"]["boxes"] if b.name != "lintel"]}})
    yield "wing too low", mod("hall-front-wing", lambda m: box(m, "stonework", 2, 9))
    yield "wing does not reach the join", mod("hall-front-wing", lambda m: box(m, "stonework", 0, 12))
    yield "step too high", mod("hall-steps", lambda m: box(m, "dais 3", 2, 3.2))
    yield "banned name", mod("goods-barrels", lambda m: m["boxes"].append(A("wall", -1, 1, -1, 1, 0, 3)))
    yield "end removed", comp("market_square", lambda ps: [p for p in ps if p.mod != "hall-front-end-left"])
    yield "wing removed beside the door", comp("market_square", lambda ps: [p for p in ps if not (p.mod == "hall-front-wing" and p.x == 24)])
    yield "door off the grid", comp("market_square", lambda ps: shift(ps, "hall-front-door", x=3))
    yield "steps moved off the plinth", comp("market_square", lambda ps: shift(ps, "hall-steps", y=-5))
    yield "stall inside the wagon", comp("market_square", lambda ps: shift(ps, "stall-awning-tan", x=3, y=-32))
    yield "brazier inside the wing", comp("market_square", lambda ps: shift(ps, "fire-plinth-tall", x=-9.5, y=7))
    yield "rock in the way", rock_errors("market_square", [("ENV-613", 0, 20, 0, 0, 0.5, None)])


def data_text():
    o = ["-- Generated by tools/gen/toy_orc_market_layout.py. Do not edit by hand.",
         "-- Toy orc market square kit (outer orc zone). Same frame and rules as toy_orc_landscape_data.luau: x right, y up, front = +Z, studs, pivot = centre of the footprint at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0); boxes are the collision parts, the visual meshes never collide.",
         "-- Ground tiles, braziers, banner and tufts of the composition belong to toy_orc_gate_data.luau; dressing: rocks and trees of other kits (own colliders); tint = MeshPart.Color.",
         f"-- Status: uploaded 2026-12-29, loaded in a disposable test place only, not placed in the game, not walk-tested, no owner approval ({DOC}).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, plinth = {lua(PLINTH)} }},", "\tmodules = {"]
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
        o += ["\t\t\t},", "\t\t\tdressing = {"]
        o += [f"\t\t\t\t{lua(dict(asset=k, position=g3((x, y, z)), yaw=yaw, scale=q, tint=t))}," for k, x, y, z, yaw, q, t in ROCKS[name]]
        o += ["\t\t\t},", "\t\t},"]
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
        print(f"toy orc market plan OK: {len(modules())} modules")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA.relative_to(REPO).as_posix())
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print("tools/studio/toy_orc_market_data.luau is stale: run py -I tools/gen/toy_orc_market_layout.py --write")
            return 1
        print("toy orc market data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
