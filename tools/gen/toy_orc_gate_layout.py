"""Single source of the toy orc gate village kit (env-toyorc-*, outer orc zone): ids, sizes, sockets, colliders, two compositions. Pure Python, no bpy.

  py -I tools/gen/toy_orc_gate_layout.py --check        module rules and both compositions; exit 1 on error
  py -I tools/gen/toy_orc_gate_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_gate_layout.py --write        write tools/studio/toy_orc_gate_data.luau (Roblox frame)
  py -I tools/gen/toy_orc_gate_layout.py --check-data   exit 1 when that file is stale
  py -I tools/gen/toy_orc_gate_layout.py --check-mesh [--require-glb]   colliders against the exported meshes at body height, both directions
  py -I tools/gen/toy_orc_gate_layout.py --list | --barriers

Frame, units, pivot, sockets and the checks themselves come from toy_orc_landscape_layout.py (studs, z up, front = -Y, pivot = centre of the footprint on the
ground); both kits join on the `stonework` socket. This file only adds modules and compositions.
"""
from __future__ import annotations

import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_layout as BASE  # noqa: E402
import toy_orc_landscape_mesh as MESH  # noqa: E402

A, Box, P, slope, lua, box_row, g3 = BASE.A, BASE.Box, BASE.P, BASE.slope, BASE.lua, BASE.box_row, BASE.g3
REPO, PREFIX, MAX_TRIS, CELL, PIVOT, status_texts = BASE.REPO, BASE.PREFIX, BASE.MAX_TRIS, BASE.CELL, BASE.PIVOT, BASE.status_texts
DATA = REPO / "tools/studio/toy_orc_gate_data.luau"
GEN = "tools/gen/toy_orc_gate.py"
DOC = "docs/TOY-ORC-GATE.md"

# ------------------------------------------------------------------ dimensions shared with the generator
ARCH = dict(r=6.2, z=6.0, ring=2.7)            # clear radius, springing height, ring thickness; apex 12.2
RISE = 2.4                                     # height gained by the ramp = top of the terrace behind the gate
RAMP = dict(half=5.9, y=8.0)
CHAIN = [((sg * 5.55, -6.6, 1.0), (sg * 4.3, 2.4, 10.3)) for sg in (-1, 1)]       # deck corner -> under the arch
GATE_TOP = 17.8                                # collider top; above a jump (BASE.MAX_JUMP) from the tall fire plinth beside it
TOWER = dict(post=2.8, deck=12.0, eave=18.5, apex=21.0, half=4.0)
HUT = dict(r=6.6, top=8.8, eave=7.7, over=9.0, apex=14.6, door=2.3, clear=7.2)    # apothem of the octagon, panel height, eave, eave apothem, apex, half door, door height
GREEN_X = -4.0                                 # the green begins here on the tile edges, so edge, corner and straight tiles match

MESH.SURFACES.update({"gate-ramp": ("ramp",), "lookout-horned": ("lookout",)})
MESH.NOT_SOLID.update({"tuft-green-a": "grass, walked over", "tuft-green-b": "grass, walked over"})


def lean(name, a, b, w):
    """Square bar collider from a to b."""
    d = [q - p for p, q in zip(a, b)]
    ln = math.sqrt(sum(v * v for v in d))
    return Box(name, tuple((p + q) / 2 for p, q in zip(a, b)), (w, w, ln), roll=math.degrees(math.asin(d[0] / ln)), pitch=math.degrees(math.atan2(-d[1], d[2])))


def _hut_boxes():
    r, side = HUT["r"], 2 * HUT["r"] * math.tan(math.pi / 8)
    out = []
    for i in range(1, 8):
        a = math.radians(-90 + 45 * i)
        out.append(Box(f"panel {i}", (r * math.cos(a), r * math.sin(a), HUT["top"] / 2), (1.0, side, HUT["top"]), yaw=-90 + 45 * i))
    d, e = HUT["door"], side / 2 + 0.3
    out += [A("jamb left", -e, -d, -r - 0.6, -r + 0.6, 0, HUT["top"]), A("jamb right", d, e, -r - 0.6, -r + 0.6, 0, HUT["top"]), A("lintel", -d, d, -r - 0.6, -r + 0.6, HUT["clear"], HUT["top"])]
    return out + [A("roof", -6.4, 6.4, -6.4, 6.4, HUT["top"], 12.4)]


def modules():
    """Same record as in the landscape layout: title, summary, cat, tags, size, boxes, cells, sockets, clear, barrier, crop, place ..."""
    m = {}

    def add(key, title, de, summary, cat, tags, size, boxes, cells=None, sockets=(), clear=(), barrier=False, crop=None, place=None):
        m[key] = dict(title=title, de=de, summary=summary, cat=cat, tags=tags, size=size, boxes=boxes, cells=cells, sockets=list(sockets), clear=list(clear), barrier=barrier, walk=[], crop=crop,
                      place=place or {}, sheet=1, stairs=False, stack=None, lane=None, draw=None, leaf=False)
    one, two = [(0, 0)], [(0, 0), (1, 0)]
    sw, se = ("stonework", -8, 0, 0, 180), ("stonework", 8, 0, 0, 0)
    p = {"ground": "flat ground on the 16 stud grid", "maxSlopeDeg": 3, "goesWith": ["gate-tusk", "gate-ramp", "gate-flank", "fire-plinth-tall", "lookout-horned", "stonework-high"]}
    r, z = ARCH["r"], ARCH["z"]
    arch = [A("arch middle", -4.4, 4.4, -3.6, 3.6, z + r - 0.3, GATE_TOP)]
    for sg, nm in ((-1, "left"), (1, "right")):
        def X(a, b):
            return sorted((sg * a, sg * b))
        arch += [A(f"gate pier {nm}", *X(r + 0.1, 16), -3.4, 3.4, 0, GATE_TOP), A(f"pillar {nm}", *X(11.6, 15.0), -5.0, -3.4, 0, GATE_TOP), A(f"arch leg {nm}", *X(r + 0.1, 9.2), -4.7, -3.4, 0, GATE_TOP), A(f"arch leg rear {nm}", *X(r + 0.1, 9.2), 3.4, 4.7, 0, GATE_TOP),
                 A(f"arch shoulder {nm}", *X(4.4, r + 0.1), -3.6, 3.6, z + 5.2, GATE_TOP)]
    add("gate-tusk", "great tusk gate", "Grosses Hauertor", "Great orc gate, two cells wide: round arch of big bevelled voussoirs, two giant ivory tusks in riveted iron collars, timber beam with iron straps, horned skull banner over the arch and two stone pillars with side banners; passage 12.4 wide, 12.2 high", "structure",
        ["gate", "arch", "tusk", "stone", "banner", "modular"], (32, 12.6, 19.8), arch, two, [("stonework", -16, 0, 0, 180), ("stonework", 16, 0, 0, 0)], [(-6.0, 6.0, -12, 12, 0.7, z), (-4.2, 4.2, -12, 12, 0.7, 10.4)], barrier=True, crop=(1088, 97, 1442, 283), place=p)
    y, h = RAMP["y"], RAMP["half"]
    add("gate-ramp", "chain ramp", "Kettenrampe", "Fixed plank ramp with riveted iron cross bands and two heavy chains that hang from the arch; rises 2.4 studs over 16, with two timber bollards at the lower end", "structure", ["ramp", "bridge", "chain", "gate", "modular"], (15.8, 16.6, 11.2),
        [slope("ramp", -h, h, -y, y, 0.0, RISE, 0.9)] + [A(f"bollard {n}", *sorted((sg * 6.05, sg * 7.8)), -8.3, -6.5, 0, 3.4) for sg, n in ((-1, "left"), (1, "right"))] + [lean(f"chain {n}", *c, 0.7) for c, n in zip(CHAIN, ("left", "right"))],
        clear=[(-4.0, 4.0, -10, 10, RISE + 0.2, 8.0)], crop=(1088, 200, 1442, 283), place={**p, "goesWith": ["gate-tusk", "ground-dirt"]})
    add("gate-flank", "timbered stone flank", "Torflanke", "Flanking piece of the tusk gate: dark block masonry with two battered buttresses, a timber frame with iron plates and an open palisade on top", "structure", ["stone", "palisade", "fence", "modular"], (16, 6.1, 15.9),
        [A("stonework", -8, 8, -2, 2, 0, 15.0), A("buttress 1", -6.9, -2.5, -4.0, -2, 0, 3.7), A("buttress 2", 3.0, 6.8, -3.8, -2, 0, 3.7)], one, [sw, se], barrier=True, crop=(828, 345, 910, 420), place=p)
    t = TOWER
    q, k = t["post"], t["half"]
    tb = [A(f"post {i + 1}", sx * q - 1.0, sx * q + 1.0, sy * q - 1.0, sy * q + 1.0, 0, t["deck"] - 0.8) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))]
    tb += [A(f"upper post {i + 1}", sx * q - 0.6, sx * q + 0.6, sy * q - 0.6, sy * q + 0.6, t["deck"], t["eave"]) for i, (sx, sy) in enumerate(((-1, -1), (1, -1), (1, 1), (-1, 1)))]
    d = t["deck"]
    tb += [A("lookout", -k, k, -k, k, d - 0.8, d), A("rail front", -k, k, -k, -k + 0.6, d, d + 3), A("rail left", -k, -k + 0.6, -k + 0.6, k, d, d + 3), A("rail right", k - 0.6, k, -k + 0.6, k, d, d + 3),
           A("rail rear left", -k + 0.6, -1.5, k - 0.6, k, d, d + 3), A("rail rear right", 1.5, k - 0.6, k - 0.6, k, d, d + 3), A("ladder", -1.1, 1.1, k + 0.1, k + 0.7, 0, d + 2.6), A("lantern", -0.8, 0.8, -0.8, 0.8, t["eave"] - 2.0, t["eave"]), A("roof", -4.3, 4.3, -4.3, 4.3, t["eave"], t["eave"] + 1.6)]
    add("lookout-horned", "horned lookout", "Hoernerausguck", "Slim timber lookout on four stone-footed posts: iron-banded deck with rail, plank hip roof with four horns and a centre spike, a lit lantern under the roof and a ladder at the rear", "structure", ["tower", "lookout", "horn", "lantern"], (11.5, 11.5, 23.6), tb,
        clear=[(-1.4, 1.4, -7, 3.4, 0.5, 8)], crop=(1010, 97, 1085, 283), place={"ground": "flat ground or rock top", "maxSlopeDeg": 4, "goesWith": ["gate-flank", "gate-tusk"]})
    add("banner-tall", "tall skull banner", "Hohes Schaedelbanner", "Tall square timber post on a braced foot with an iron-capped cross arm and a large ragged red banner with the pale skull", "prop", ["banner", "skull", "post"], (5.6, 3.4, 11.1), [A("post", -1.0, 1.0, -0.8, 1.2, 0, 10.8), A("banner", -2.3, 2.3, -1.6, -0.8, 2.6, 9.2)],
        crop=(1206, 345, 1262, 420), place={"ground": "path or gate side", "maxSlopeDeg": 8, "goesWith": ["fire-plinth", "gate-tusk"]})
    fp = {"ground": "path, gate or door side", "maxSlopeDeg": 4, "goesWith": ["gate-tusk", "banner-tall"]}
    add("fire-plinth", "fire basket on a plinth", "Feuerkorb auf Sockel", "Timber-stave fire basket with iron hoops on a tapered stone plinth; the glow shows between the staves (separate glow mesh)", "prop", ["fire", "basket", "light", "stone"], (3.7, 3.7, 5.8), [A("plinth", -1.6, 1.6, -1.6, 1.6, 0, 4.4)], crop=(1262, 97, 1330, 160), place=fp)
    add("fire-plinth-tall", "fire basket on a stepped plinth", "Feuerkorb auf Stufensockel", "Timber-stave fire basket on a tall two-step stone plinth that leans against the gate pier (separate glow mesh)", "prop", ["fire", "basket", "light", "stone", "gate"], (4, 4, 8.3), [A("plinth low", -1.9, 1.9, -1.9, 1.9, 0, 2.6), A("plinth high", -1.55, 1.55, -1.55, 1.55, 2.6, 7.0)], crop=(1262, 97, 1330, 160), place=fp)
    hp = {"ground": "flat ground, front (-Y) to the path", "maxSlopeDeg": 3, "goesWith": ["ground-dirt", "banner-tall", "fire-plinth"]}
    hc = [(-HUT["door"] + 0.25, HUT["door"] - 0.25, -11, -5.4, 0.3, HUT["clear"] - 0.2), (-4.2, 4.2, -4.2, 4.2, 1.5, HUT["clear"] - 0.2)]
    add("hut-round-thatch", "round thatched hut", "Rundhuette mit Reetdach", "Round orc hut, enterable: eight-sided timber drum on boulders, layered straw thatch with a red cloth patch, horn finial, amber windows and an open doorway 4.6 wide", "structure", ["hut", "house", "thatch", "enterable"], (20.2, 20, 16.8), _hut_boxes(), clear=hc, crop=(20, 700, 160, 830), place=hp)
    add("hut-round-hide", "round hide hut", "Rundhuette mit Haeuten", "Round orc hut, enterable: eight-sided timber drum on boulders, roof of red hide and straw panels between timber hips with eave horns, clay smoke stack, amber windows and an open doorway 4.6 wide", "structure", ["hut", "house", "hide", "enterable"], (22.1, 22.1, 16.3), _hut_boxes(), clear=hc, crop=(20, 700, 160, 830), place=hp)
    g = {"ground": "flat terrain, top 0.6 above the ground plane", "maxSlopeDeg": 2, "goesWith": ["ground-dirt", "ground-dirt-edge", "ground-dirt-corner", "ground-green"]}
    tile = [A("ground", -8, 8, -8, 8, 0.0, 0.6)]
    add("ground-dirt", "warm dirt ground", "Warmer Lehmboden", "16 stud tile of trodden red-brown earth with a few flat stones", "terrain", ["ground", "dirt", "path", "tile"], (16, 16, 0.9), tile, one, crop=(1205, 990, 1262, 1040), place=g)
    add("ground-dirt-edge", "dirt ground with green edge", "Lehmboden mit Gruenrand", "16 stud tile: red-brown earth, olive green strip along the +X side with a ragged border", "terrain", ["ground", "dirt", "grass", "tile"], (16, 16, 0.9), tile, one, crop=(1205, 990, 1262, 1040), place=g)
    add("ground-dirt-corner", "dirt ground with green corner", "Lehmboden mit Gruenecke", "16 stud tile: olive green ground with red-brown earth only in the -X -Y quarter, closes a path bend between two edge tiles", "terrain", ["ground", "dirt", "grass", "tile"], (16, 16, 0.9), tile, one, crop=(1205, 990, 1262, 1040), place=g)
    add("ground-green", "olive green ground", "Olivgruener Boden", "16 stud tile of muted olive green ground of the outer orc zone", "terrain", ["ground", "grass", "tile"], (16, 16, 0.9), tile, one, crop=(1146, 990, 1208, 1040), place=g)
    tp = {"ground": "path edge, foot of rocks", "maxSlopeDeg": 25, "density": {"per100x100": 12}, "goesWith": ["ground-dirt-edge"]}
    add("tuft-green-a", "green blade tuft", "Gruenes Grasbueschel", "Spiky tuft of broad olive green blades with light tips, for path edges", "vegetation", ["grass", "tuft"], (3.4, 3.2, 2.3), [], crop=(224, 1000, 282, 1040), place=tp)
    add("tuft-green-b", "green blade tuft, small group", "Kleine Grasbueschel", "Three small olive green blade tufts", "vegetation", ["grass", "tuft"], (3.4, 3.0, 1.4), [], crop=(224, 1000, 282, 1040), place=tp)
    return m


def merged():
    mine, base = modules(), BASE.modules()
    twice = set(mine) & set(base)
    if twice:
        raise SystemExit(f"ids exist already: {twice}")
    return {**base, **mine}


# ------------------------------------------------------------------ compositions (plain stud coordinates)
PLATEAU = 5.6                                                 # rock plateau under the two lookouts of the first composition
T_ = RISE - 0.6                                                # ground tiles of the terrace


def gate_front():
    """The tusk gate from the outside: ramp up to the terrace with huts. Ground tiles, gate, flanks and props."""
    o = [P("gate-tusk", 0, 0, 0, "gate"), P("gate-ramp", 0, 0, 0, "gate"), P("gate-flank", -24, 0, 0, "gate"), P("gate-flank", 24, 0, 0, "gate"), P("fire-plinth-tall", -9.9, -7.2, 0, "gate"), P("fire-plinth-tall", 9.9, -7.2, 0, "gate"),
         P("lookout-horned", -36.5, 26, 0, "gate", PLATEAU), P("lookout-horned", 38.0, 26, 0, "gate", PLATEAU), P("gate-flank", -40, 0, 0, "gate"), P("gate-flank", 40, 0, 0, "gate")]
    for i in range(4):
        yy = -16 * i
        o += [P("ground-dirt", 0, yy, 0, "ground"), P("ground-dirt-edge", 16, yy, 0, "ground"), P("ground-dirt-edge", -16, yy, 180, "ground"), P("ground-green", 32, yy, 90, "ground"), P("ground-green", -32, yy, 270, "ground")]
    for i in range(9):
        yy = 16 + 16 * i
        o += [P("ground-dirt", 0, yy, 90 * i, "terrace", T_), P("ground-dirt-edge" if i % 3 else "ground-dirt", 16, yy, 0, "terrace", T_), P("ground-dirt-edge" if i % 3 != 1 else "ground-dirt", -16, yy, 180, "terrace", T_), P("ground-green", 32, yy, 0, "terrace", T_), P("ground-green", -32, yy, 90, "terrace", T_)]
    o += [P("hut-round-thatch", -7.8, 84, 38, "village", RISE), P("hut-round-hide", 15.0, 86, -36, "village", RISE), P("banner-tall", 1.0, 112, 0, "village", RISE), P("hut-round-hide", 9.0, 138, 20, "village", RISE), P("hut-round-thatch", -22, 122, 60, "village", RISE), P("fire-plinth", -21, 74, 0, "village", RISE), P("lantern-post", 24, 68, 0, "village", RISE)]
    o += [P("fire-plinth", 9.9, -14.8, 0, "props", 0.6), P("banner-tall", 18.9, -18.8, 0, "props", 0.6)]
    for i, (x, y) in enumerate(((-21.0, -11.7), (-13.2, -19.1), (-13.7, -25.7), (-12.8, -13.5), (12.6, -22.2), (12.2, -19.8), (9.9, -28.1), (-20.9, -16.6))):
        o.append(P("tuft-green-a", x, y, 47 * i, "plants", 0.6))
    for i, (x, y) in enumerate(((-12.1, -24.9), (-10.4, -11.1), (-11.9, -21.4), (9.8, -20.5), (9.0, -11.5), (-8.5, -9.9), (10.1, -24.3), (-12.4, -18.1), (7.2, -10.2))):
        o.append(P("tuft-green-b", x, y, 71 * i, "plants", 0.6))
    return o


def village_side():
    """Second arrangement of the same parts on flat ground: a palisaded village yard seen from the inside, the gate from the rear, no ramp, no terrace."""
    o = BASE.line(-88, 48, [("stonework-low", 1, 0), ("stonework-high", 1, 0), ("gate-flank", 1, 180), ("gate-flank", 1, 0), ("gate-tusk", 2, 180), ("gate-flank", 1, 0), ("gate-flank", 1, 180), ("stonework-spiked", 1, 0), ("stonework-high", 1, 0), ("stonework-low", 1, 0)], "line")
    o += [P("lookout-horned", -40, 32, 0, "yard"), P("lookout-horned", 24, 32, 0, "yard"), P("fire-plinth-tall", -17.9, 40.8, 180, "yard"), P("fire-plinth-tall", 1.9, 40.8, 180, "yard")]
    o += [P("hut-round-hide", -40, 4, 60, "yard", 0.6), P("hut-round-thatch", 30, 2, -50, "yard", 0.6), P("hut-round-thatch", -58, -26, 75, "yard", 0.6), P("hut-round-hide", 44, -30, -80, "yard", 0.6)]
    o += [P("banner-tall", -21, 6, 25, "yard", 0.6), P("banner-tall", 8, 6, -25, "yard", 0.6), P("fire-plinth", -20, -14, 0, "yard", 0.6), P("fire-plinth", 6, -14, 0, "yard", 0.6), P("war-drum", 14, -24, -30, "yard"), P("weapon-rack", -30, -22, 70, "yard"), P("barrel", 17, 22, 0, "yard"), P("barrel", 21, 20, 40, "yard"),
          P("crate-stack", -36, 18, 10, "yard")]
    for i in range(6):
        yy = 48 - 16 * i
        o += [P("ground-dirt", -8, yy, 90 * i, "ground")]
        for sg in (-1, 1):
            a = 0 if sg > 0 else 180
            o += [P("ground-dirt-edge", -8 + sg * 16, yy, a, "ground")] if i not in (3, 4) else [P("ground-dirt", -8 + sg * 16, yy, 0, "ground")]
            if i in (2, 5):                      # bend tiles: the open quarter looks to the path square
                o.append(P("ground-green", -8 + sg * 32, yy, 90 * i, "ground"))
            elif i in (3, 4):
                o.append(P("ground-dirt-edge", -8 + sg * 32, yy, a, "ground"))
            else:
                o.append(P("ground-green", -8 + sg * 32, yy, 90 * i, "ground"))
            o += [P("ground-green", -8 + sg * 48, yy, 90 * i, "ground"), P("ground-green", -8 + sg * 64, yy, 90 * i + 90, "ground")]
    for i, (x, y) in enumerate(((-24, 26), (12, 30), (-27, -8), (13, 12), (-46, -12), (26, -16), (-30, 34), (18, 36), (-36, -36), (20, -38))):
        o.append(P("tuft-green-a" if i % 2 else "tuft-green-b", x, y, 53 * i, "plants", 0.6))
    return o


_K = (0.70, 0.67, 0.74)                                        # mountain kit rocks, a step darker, like the gate stone
_F = (0.70, 0.82, 1.0)                                         # far hills
# Rocks and trees of other kits: (id, x, y, z, yaw, scale, tint). Not modules of this kit; colliders come from their own kits.
_R = (0.62, 0.62, 0.72)                                        # cool tint for the warm-grey toy rocks (MeshPart.Color)
ROCKS = {
    "gate_front": [
        ("ENV-602", -62, 34, 0, 0, 1.25, _K), ("ENV-602", 66, 34, 0, 0, 1.25, _K), ("ENV-601", -41, -6, 0, 0, 0.72, _K), ("ENV-601", 44, -7, 0, 90, 0.72, _K),
        ("ENV-601", -27.5, -8.5, 0, 90, 0.42, _K), ("ENV-601", 27.5, -9, 0, 0, 0.45, _K), ("ENV-601", -20.2, -7.6, 0, 180, 0.30, _K), ("ENV-613", 27, -19, 0, 90, 0.55, _K),
        ("env-toy-rock-chunk-a", -16.6, -22.5, 0.4, 20, 1.4, _R), ("env-toy-rock-chunk-a", -15.8, -14.3, 0.4, 160, 1.15, _R), ("env-toy-rock-chunk-a", -13.7, -23.2, 0.4, 8, 0.75, _R), ("env-toy-rock-chunk-a", -10.8, -23.1, 0.5, 40, 0.36, _R),
        ("env-toy-rock-boulder-a", -24.6, -7.2, 0.2, 10, 1.0, _R), ("env-toy-rock-chunk-a", -14.4, -6.9, 0.4, 70, 0.9, _R), ("env-toy-rock-chunk-a", -11.7, -6.2, 0.4, 10, 0.7, _R),
        ("env-toy-rock-chunk-a", 10.7, -27.3, 0.4, 200, 1.1, _R), ("env-toy-rock-chunk-a", 8.4, -24.3, 0.5, 15, 0.62, _R), ("env-toy-rock-standing-a", 19.4, -12.1, 0.3, 0, 0.75, _R), ("env-toy-rock-chunk-a", 18.1, -19.5, 0.4, 100, 1.3, _R),
        ("env-toy-rock-chunk-a", -10.1, -13.8, 0.55, 30, 0.40, _R), ("env-toy-rock-chunk-a", -12.1, -17.2, 0.55, 10, 0.24, _R), ("env-toy-rock-chunk-a", -9.9, -19.5, 0.55, 80, 0.20, _R), ("env-toy-rock-chunk-a", 9.3, -17.1, 0.55, 50, 0.28, _R),
        ("env-toy-rock-chunk-a", 6.7, -26.5, 0.55, 0, 0.17, _R), ("env-toy-rock-chunk-a", 8.1, -11.0, 0.55, 0, 0.34, _R), ("env-toy-rock-chunk-a", -11.8, -28.1, 0.55, 0, 0.17, _R),
        ("ENV-601", -29.5, -13, 0, 0, 0.34, _K), ("ENV-601", -23.5, -11.5, 0, 90, 0.24, _K), ("env-toy-spruce-small-a", -29.0, -11.5, 4.2, 0, 0.80, (1.0, 0.82, 0.70)), ("env-toy-spruce-a", 20, 150, RISE, 0, 0.8, None), ("env-toy-spruce-b", 9.5, 118, RISE, 0, 0.55, None), ("env-toy-spruce-b", -20, 132, RISE, 0, 0.9, None), ("env-toy-spruce-b", 30, 110, RISE, 0, 0.9, None),
        ("ENV-601", -36.5, 26, -7.4, 0, 0.82, _K), ("ENV-601", 38, 26, -7.4, 0, 0.82, _K), ("ENV-602", -30, 230, -8, 0, 1.0, _F), ("ENV-602", 5, 240, -10, 0, 1.0, _F), ("ENV-602", 40, 230, -9, 0, 1.0, _F), ("ENV-601", 52, 170, 0, 40, 1.2, None)],
    "village_side": [
        ("ENV-602", -96, 78, -9, 0, 1.3, _K), ("ENV-602", 78, 80, -9, 0, 1.3, _K), ("ENV-601", -70, 66, -2, 0, 1.0, _K), ("ENV-601", 52, 68, -3, 90, 1.0, _K), ("ENV-601", -114, 58, -4, 0, 1.1, _K), ("ENV-601", 96, 60, -4, 90, 1.1, _K),
        ("ENV-613", -84, 20, 0, 30, 0.8, _K), ("ENV-613", 70, 20, 0, 200, 0.8, _K), ("ENV-602", -70, 210, -10, 0, 1.4, _F), ("ENV-602", 40, 220, -8, 0, 1.6, _F), ("ENV-602", -10, 240, -14, 0, 1.4, _F),
        ("env-toy-spruce-a", -70, 10, 0.4, 0, 0.9, None), ("env-toy-spruce-b", 58, 4, 0.4, 0, 1.0, None), ("env-toy-spruce-b", -34, 74, 0, 0, 1.1, None), ("env-toy-spruce-a", 30, 78, 0, 0, 1.0, None), ("env-toy-spruce-a", -52, 92, 0, 30, 1.1, None),
        ("env-toy-spruce-b", 18, 104, 0, 50, 1.1, None), ("env-toy-spruce-a", 62, 104, 0, 10, 1.1, None), ("env-toy-spruce-b", -28, 126, 0, 0, 1.2, None), ("env-toy-spruce-a", -84, 116, 0, 0, 1.2, None), ("env-toy-spruce-a", 8, 150, 0, 20, 1.1, None),
        ("env-toy-rock-chunk-a", -28, 26, 0.4, 20, 0.7, _R), ("env-toy-rock-chunk-a", 14, 33, 0.4, 60, 0.6, _R)],
}
COMPOSITIONS = {"gate_front": (gate_front, {"stonework": 2}), "village_side": (village_side, {"stonework": 2})}
LANES = {"gate_front": (-4.0, 4.0, -34, 9), "village_side": (-12, -4, -34, 60)}       # walkway through the gate: no rock and no tree in it


def rock_errors(name, rocks):
    x0, x1, y0, y1 = LANES[name]
    e = []
    for k, x, y, _z, _yaw, q, _t in rocks:
        r = (16 if k == "ENV-602" else 13 if k == "ENV-613" else 8 if k.startswith("ENV-") else 5 if "spruce" in k else 3) * q
        if x0 - r < x < x1 + r and y0 - r < y < y1 + r:
            e.append(f"{name}: {k} at ({x:g}, {y:g}) stands in the way through the gate")
    return e


def ramp_filter(errors):
    """The ramp is made for the gate passage; it keeps its own free volume, so that overlap is not an error."""
    return [x for x in errors if not re.match(r"free passage of gate-tusk\S+ blocked by gate-ramp\S+ (ramp|chain)", x)]


def gate_join_errors(ps, mods):
    """Both sides of every tusk gate must be joined to a wall or flank piece; an open gate end is an error, whatever else stays open."""
    def ends(p):
        c, sn = math.cos(math.radians(p.yaw)), math.sin(math.radians(p.yaw))
        return [(round(p.x + c * s[1] - sn * s[2], 1), round(p.y + sn * s[1] + c * s[2], 1)) for s in mods[p.mod]["sockets"] if s[0] == "stonework"]
    e = []
    for g in (p for p in ps if p.mod == "gate-tusk"):
        for pt in ends(g):
            if not any(q is not g and pt in ends(q) for q in ps):
                e.append(f"gate-tusk@({g.x:g},{g.y:g}): open join at ({pt[0]:g}, {pt[1]:g}), the gate needs a flank or wall on both sides")
    return e


def comp_errors(name, ps, mods):
    """check_composition without the ramp's own free volume, plus the gate joins."""
    e, info = BASE.check_composition(ps, mods, COMPOSITIONS[name][1], half=170)
    return ramp_filter(e) + gate_join_errors(ps, mods), info


def check(mods=None):
    mods = mods or merged()
    e = [x for x in BASE.check_modules(mods)]
    infos = {}
    for name, (fn, _ends) in COMPOSITIONS.items():
        ps = fn()
        e2, infos[name] = comp_errors(name, ps, mods)
        e += [f"{name}: {x}" for x in e2] + rock_errors(name, ROCKS[name])
    used = {p.mod for fn, _ in COMPOSITIONS.values() for p in fn()}
    e += [f"{k}: used in no composition" for k in modules() if k not in used and k != "ground-dirt-corner"]
    return e, infos


def selftest_cases():
    def mod(key, fn):
        m = merged()
        fn(m[key])
        return BASE.check_modules(m)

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
    yield "gate passage closed", mod("gate-tusk", lambda m: m["boxes"].append(A("grille", -6, 6, -0.5, 0.5, 0, 12)))
    yield "gate pier too low", mod("gate-tusk", lambda m: box(m, "gate pier left", 2, 6))
    yield "hut door closed", mod("hut-round-thatch", lambda m: m["boxes"].append(A("door", -2.3, 2.3, -7, -6.2, 0, 7)))
    yield "hut door too low", mod("hut-round-hide", lambda m: m["boxes"].append(A("beam", -2.3, 2.3, -7, -6.2, 5.5, 7.2)))
    yield "chain across the ramp", mod("gate-ramp", lambda m: m["boxes"].append(lean("chain cross", (-5.5, -6, 2), (5.5, 0, 6), 0.7)))
    yield "flank does not reach the join", mod("gate-flank", lambda m: box(m, "stonework", 0, 12))
    yield "tower post in the way below", mod("lookout-horned", lambda m: m["boxes"].append(A("beam 5", -1, 1, -1, 1, 0, 11)))
    yield "banned name", mod("gate-flank", lambda m: m["boxes"].append(A("wall", -1, 1, -1, 1, 0, 3)))
    yield "flank removed", comp("gate_front", lambda ps: [p for p in ps if p.mod != "gate-flank" or p.x > 0])
    yield "gate off the grid", comp("gate_front", lambda ps: shift(ps, "gate-tusk", x=3))
    yield "plinth on the ramp", comp("gate_front", lambda ps: shift(ps, "fire-plinth-tall", x=7))
    yield "hut in the gate", comp("village_side", lambda ps: shift(ps, "hut-round-hide", x=32, y=40))
    yield "huts inside each other", comp("village_side", lambda ps: shift(ps, "hut-round-thatch", x=8, y=-26))
    yield "gate turned a quarter", comp("village_side", lambda ps: shift(ps, "gate-tusk", yaw=90))
    yield "rock in the way", rock_errors("gate_front", [("ENV-613", 0, -14, 0, 0, 0.5, None)])


def data_text():
    o = ["-- Generated by tools/gen/toy_orc_gate_layout.py. Do not edit by hand.",
         "-- Toy orc gate village kit (outer orc zone). Same frame and rules as toy_orc_landscape_data.luau: x right, y up, front = +Z, studs, pivot = centre of the footprint at y = 0.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0); boxes are the collision parts, the visual meshes never collide.",
         "-- terrace: the ground tiles of group terrace stand on solid terrain filled up to this height. dressing: rocks and trees of other kits (own colliders); tint = MeshPart.Color.",
         f"-- Status: uploaded 2026-12-29, placed in a test place, only the gate passage walked in a scratch place, no owner approval ({DOC}).",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)}, rampRise = {lua(RISE)} }},", "\tmodules = {"]
    for k, m in modules().items():
        o += [f"\t\t[{lua(k)}] = {{", f"\t\t\tasset = {lua(PREFIX + k)},", f"\t\t\tsize = {lua((m['size'][0], m['size'][2], m['size'][1]))},"]
        if m["cells"]:
            o.append(f"\t\t\tcells = {lua(BASE.cells_wh(m))},")
        if m["sockets"]:
            o.append("\t\t\tsockets = { " + ", ".join(lua(dict(type=s[0], position=g3(s[1:4]), yaw=s[4])) for s in m["sockets"]) + " },")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tcompositions = {"]
    for name, (fn, _e) in COMPOSITIONS.items():
        o += [f"\t\t{name} = {{", f"\t\t\tterrace = {lua(T_ if name == 'gate_front' else 0)},", "\t\t\tplacements = {"]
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
        print(f"toy orc gate plan OK: {len(modules())} modules")
        return 0
    if "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA.relative_to(REPO).as_posix())
        return 0
    if "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print("tools/studio/toy_orc_gate_data.luau is stale: run py -I tools/gen/toy_orc_gate_layout.py --write")
            return 1
        print("toy orc gate data is current")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
