"""Single source of the toy orc building kit (env-toyorc-house-*, -door-*, -furn-*, -rampart-gatehouse-broken): contracts, colliders, checks, plans. No bpy.

  py -I tools/gen/toy_orc_buildings_layout.py --check        contracts, doorways, leaf sweeps, loot spots, closed walls, headroom; exit 1 on error
  py -I tools/gen/toy_orc_buildings_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_buildings_layout.py --write        write tools/studio/toy_orc_buildings_data.luau and docs/maps/toy-orc/*.svg
  py -I tools/gen/toy_orc_buildings_layout.py --check-data   exit 1 when one of these files is stale
  py -I tools/gen/toy_orc_buildings_layout.py --list | --mapping

The gameplay contract (plot, footprint, pivot, door leaves, hinges, loot spots, ladder, floors, furniture boxes) is READ from the old data files
tools/studio/vr_orchouse_data.luau and vr_furniture_data.luau, never typed again here. Walls, gables, roofs, tusks and posts are new boxes derived below.
Frame here: Blender studs, x right, y into the house, z up, front = -Y, pivot = middle of the plot on the ground. Data frame: (x, y, z) -> (x, z, -y).
"""
from __future__ import annotations

import copy
import json
import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_layout as BASE  # noqa: E402  (pure Python: Box, slopes, Luau writer, the intact gatehouse)

A, Box, g3, lua, box_row = BASE.A, BASE.Box, BASE.g3, BASE.lua, BASE.box_row
REPO = BASE.REPO
status_texts = BASE.status_texts
OLD_HOUSES, OLD_PIECES = REPO / "tools/studio/vr_orchouse_data.luau", REPO / "tools/studio/vr_furniture_data.luau"
DATA = REPO / "tools/studio/toy_orc_buildings_data.luau"
PLANS = REPO / "docs/maps/toy-orc"
PREFIX = "env-toyorc-"
GEN = "tools/gen/toy_orc_buildings.py"
MAX_TRIS, MAX_DIM = 3000, 64.0
FLOOR, DOOR_TOP = 0.5, 11.9                       # floor top; top of the clear door opening (0.5 + 11.4)
W_OUT, W_IN = 0.95, 0.55                          # wall box: outside / inside of the wall line
AVATAR_H, AVATAR_R = 5.5, 1.0
LEAF_T = 0.70                                     # leaf thickness used for the sweep
KEEP = ("floor", "hearth", "bed", "table", "weapon rack", "shelf", "sacks", "throne", "barrel")      # boxes kept exactly as they are


# ------------------------------------------------------------------ old data
def parse_luau(text):
    """Reads the generated data tables (literals only)."""
    tok = re.findall(r'"[^"]*"|-?\d+\.?\d*(?:e-?\d+)?|[A-Za-z_]\w*|[{}\[\]=,]', re.sub(r"--[^\n]*", "", text))
    i = tok.index("return") + 1

    def val(i):
        t = tok[i]
        if t != "{":
            return ({"true": True, "false": False}[t] if t in ("true", "false") else t[1:-1] if t[0] == '"' else float(t)), i + 1
        arr, d, i = [], {}, i + 1
        while tok[i] != "}":
            if tok[i] == ",":
                i += 1
            elif tok[i] == "[":
                v, j = val(i + 4)
                d[tok[i + 1][1:-1]] = v
                i = j
            elif tok[i + 1] == "=":
                v, j = val(i + 2)
                d[tok[i]] = v
                i = j
            else:
                v, i = val(i)
                arr.append(v)
        return (d if d else arr), i + 1
    return val(i)[0]


def b3(p):
    return (p[0], -p[2], p[1])


def old_box(r):
    return Box(r["name"], b3(r["position"]), (r["size"][0], r["size"][2], r["size"][1]))


# ------------------------------------------------------------------ roofs
class Roof:
    """Profile (c, z) of the underside, c across, extruded along the axis from a0 to a1. axis 'y': ridge runs into the house (gable front)."""

    def __init__(self, axis, prof, a0, a1, th=0.7, name="roof", cuts=()):
        self.axis, self.prof, self.a0, self.a1, self.th, self.name, self.cuts = axis, prof, a0, a1, th, name, cuts      # cuts: (a0, a1, c limit) left out below the limit

    def z(self, c):
        p = self.prof
        for (c0, z0), (c1, z1) in zip(p, p[1:]):
            if c <= c1 or (c1, z1) == p[-1]:
                return z0 + (z1 - z0) * (c - c0) / (c1 - c0)

    def ridge(self):
        return max(self.prof, key=lambda q: q[1])

    def slab(self, c0, z0, c1, z1, a0, a1):
        ln, t = math.hypot(c1 - c0, z1 - z0), math.atan2(z1 - z0, c1 - c0)
        c, z = (c0 + c1) / 2 - math.sin(t) * self.th / 2, (z0 + z1) / 2 + math.cos(t) * self.th / 2
        if self.axis == "y":
            return Box(self.name, (c, (a0 + a1) / 2, z), (ln, a1 - a0, self.th), roll=-math.degrees(t))
        return Box(self.name, ((a0 + a1) / 2, c, z), (a1 - a0, ln, self.th), pitch=math.degrees(t))

    def boxes(self):
        out = []
        for (c0, z0), (c1, z1) in zip(self.prof, self.prof[1:]):
            spans = [(self.a0, self.a1, c0)]
            for x0, x1, lim in self.cuts:
                if c0 < lim:
                    spans = [s for a, b, l_ in spans for s in ((a, x0, l_), (x0, x1, max(l_, lim)), (x1, b, l_))]
            for a, b, l_ in spans:
                if l_ < c1 - 0.1:
                    out.append(self.slab(l_, z0 + (z1 - z0) * (l_ - c0) / (c1 - c0), c1, z1, a, b))
        return out


def gable(cx, ridge, *pts):
    """Symmetric profile: pts = (offset, z) from the ridge outwards."""
    r = [(cx + o, z) for o, z in pts]
    return [(cx - o, z) for o, z in reversed(pts)] + [(cx, ridge)] + r


# ------------------------------------------------------------------ houses
def strips(name, along, line, lo, hi, zlo, top, sg, hole=None):
    """Wall boxes under a roof line. along 'x' or 'y'; sg = outward direction on the other axis; hole = (a0, a1, z) door opening."""
    out = []
    cuts = [lo] + ([hole[0], hole[1]] if hole else []) + [hi]
    o0, o1 = sorted((line + sg * W_OUT, line - sg * W_IN))

    def put(nm, a, b, z0, z1):
        if z1 - z0 > 0.05:
            out.append(A(nm, a, b, o0, o1, z0, z1) if along == "x" else A(nm, o0, o1, a, b, z0, z1))
    for k, (a, b) in enumerate(zip(cuts, cuts[1:])):
        door = hole and k == 1
        base = hole[2] if door else zlo
        n = max(1, math.ceil((b - a) / 2.6), math.ceil(sum(abs(top(a + (b - a) * (i + 1) / 8) - top(a + (b - a) * i / 8)) for i in range(8)) / 2.4))
        flat = max(top(a), top(b), top((a + b) / 2)) - min(top(a), top(b), top((a + b) / 2)) < 0.05
        low = min(top(a), top(b))
        if flat or (not door and low - base > 0.3):
            put(f"{name} {k + 1}", a, b, base, low + (0.2 if flat else 0.0))
            base = low
        if not flat:
            for i in range(n):
                p, q = a + (b - a) * i / n, a + (b - a) * (i + 1) / n
                put(f"{name} gable {k + 1}.{i + 1}", p, q, base, top((p + q) / 2) + 0.2)
    return out


def sq(name, x, y, w, z1, z0=0.0, d=None):
    d = d or w
    return A(name, x - w / 2, x + w / 2, y - d / 2, y + d / 2, z0, z1)


def _houses(old):
    """key -> dict(walls (x0, x1, y0, y1 = wall lines), roofs, deco boxes, height)."""
    dx = b3(old["long-hut"]["openables"][0]["collider"]["position"])[0]          # middle of the long hut door
    main_z = lambda y: 20.0 - 1.25 * abs(y - 1.239)  # noqa: E731
    por = gable(dx, 18.8, (7.5, 9.8))
    H = {
        "long-hut": dict(
            walls=(-18.476, 18.524, -6.461, 8.939), height=27.2, title="orc long hut", wall="timber", roofs=[
                Roof("x", [(-9.4, main_z(-9.4)), (1.239, 20.0), (9.8, main_z(9.8))], -20.4, 20.4, cuts=((dx - 6.7, dx + 6.7, -3.4),)),
                Roof("y", por, -10.0, -0.6, name="porch roof")],
            deco=[sq("porch post", dx - 6.95, -9.3, 1.2, 10.4), sq("porch post", dx + 6.95, -9.3, 1.2, 10.4), sq("trophy", 18.6, -9.95, 0.7, 6.6), sq("trophy", -18.0, -9.95, 0.7, 6.0)],
            summary="Orc clan long hut: timber walls on a basalt base, long ragged red roof with ridge horns, porch gable with a tusked skull over the double door; inside hearth, five beds, table and weapon rack"),
        "loot-hut": dict(
            walls=(-7.891, 7.909, -5.711, 6.689), height=22.5, title="orc loot hut", wall="stone", roofs=[Roof("y", gable(0.009, 19.0, (9.7, 7.9)), -7.6, 7.9)],
            deco=[sq("spikes", -9.35, -0.6, 1.5, 3.6, d=11.0), sq("spikes", 9.35, -0.6, 1.5, 3.6, d=11.0), sq("tusk", -7.1, -7.75, 1.5, 6.2), sq("tusk", 7.1, -7.75, 1.5, 6.2)],
            summary="Orc loot store: basalt block walls with timber corners, red ragged roof with horns, wide iron-bound door, stake rows on both sides; inside a long shelf and sacks"),
        "chief-hall": dict(
            walls=(-11.2, 11.2, -7.414, 10.186), height=33.75, title="hall of the orc chief", wall="timber", roofs=[Roof("y", gable(0.0, 27.0, (6.5, 16.0), (13.5, 9.35)), -10.3, 12.2)],
            deco=[sq("rib", sg * 13.85, y, 1.4, 8.4) for sg in (-1, 1) for y in (-4.314, 1.586, 7.386)]
            + [sq("tusk", sg * 7.6, -11.0, 2.2, 11.0) for sg in (-1, 1)] + [sq("fire bowl", sg * 11.6, -11.5, 2.5, 4.4) for sg in (-1, 1)] + [sq("tusk", sg * 10.0, -8.95, 1.2, 3.2) for sg in (-1, 1)],
            summary="Hall of the orc chief: tall two-step ragged red roof with a crown of horns, tusked skull and clan banner over the tusk arch of the double door, bone buttresses; inside bone throne, hearth, table, bed and weapon rack"),
        "hut-ribs": dict(
            walls=(-8.201, 8.199, -4.765, 7.235), height=22.0, title="orc rib hut", wall="logs", roofs=[Roof("y", gable(-0.001, 18.6, (5.0, 14.4), (8.3, 8.04)), -7.0, 8.4)],
            deco=[sq("trophy", 8.5, -7.9, 0.7, 5.8)],
            summary="Orc rib hut: tan hides over a round roof held by big bone ribs, spine along the ridge, beast skull over the double door, log walls; inside bed and hearth"),
        "hut-steep": dict(
            walls=(-7.674, 7.926, -5.279, 6.721), height=29.9, title="orc hide hut", wall="timber", roofs=[Roof("y", gable(0.126, 24.8, (8.5, 8.67)), -7.4, 8.3)],
            deco=[sq("tusk", -8.3, -7.9, 1.2, 5.0), sq("tusk", 8.4, -7.9, 1.2, 5.0)],
            summary="Orc hide hut: very steep roof of stitched dark red and tan hides over crossed poles with bone tips, plank walls, one wide hide door; inside bed and hearth"),
        "hut-scrap": dict(
            walls=(-8.605, 8.395, -5.243, 6.957), height=22.4, title="orc scrap hut", wall="scrap", roofs=[Roof("x", [(-7.6, 13.1), (-2.4, 17.8), (7.7, 7.277)], -10.4, 10.2)],
            deco=[sq("tusk", -9.6, -7.6, 1.4, 6.4), sq("tusk", 4.6, -7.4, 1.4, 6.4), sq("trophy", 9.2, -7.4, 0.7, 7.4)],
            summary="Orc scrap hut: patched walls of planks and iron plates, slanted board roof with red hides and rusty plates, wide iron door, tusks at the front; inside bed, hearth and sacks"),
    }
    for k, h in H.items():
        o = old[k]
        c = o["openables"][0]["collider"]
        cx, w = c["position"][0], c["size"][0]
        x0, x1, y0, y1 = h["walls"]
        R = h["roofs"][0]
        if R.axis == "y":
            tf = tb = R.z
            tl, tr = (lambda y, z=R.z(x0): z), (lambda y, z=R.z(x1): z)
        else:
            tl = tr = R.z
            por_ = h["roofs"][1] if len(h["roofs"]) > 1 else None
            tf = (lambda x, z=R.z(y0), q=por_: max(z, q.z(x)) if q and abs(x - dx) < 7.5 else z)
            tb = (lambda x, z=R.z(y1): z)
        h["top"] = dict(front=tf, back=tb, left=tl, right=tr)
        hole = (cx - w / 2, cx + w / 2, DOOR_TOP)
        bx = strips("wall front", "x", y0, x0 - W_OUT, x1 + W_OUT, 0, tf, -1, hole) + strips("wall back", "x", y1, x0 - W_OUT, x1 + W_OUT, 0, tb, 1)
        bx += strips("wall left", "y", x0, y0 + W_IN, y1 - W_IN, 0, tl, -1) + strips("wall right", "y", x1, y0 + W_IN, y1 - W_IN, 0, tr, 1)
        for r in h["roofs"]:
            bx += r.boxes()
        bx += h["deco"]
        for r in o["boxes"]:
            b = old_box(r)
            if r["name"] in KEEP:
                bx.append(b)
            elif r["name"] == "post":                                             # interior post: place and thickness kept, new top under the new roof
                bx.append(sq("post", b.c[0], b.c[1], b.size[0], R.z(b.c[0] if R.axis == "y" else b.c[1])))
        h.update(kind="house", boxes=bx, hole=hole)
    return H


TC = (0.085, 0.339)                                # middle of the watchtower deck in the plot


def _tower(old):
    x, y = TC
    bx = [sq("leg", x + sx * 6.0, y + sy * 6.0, 1.9, 16.7) for sx in (-1, 1) for sy in (-1, 1)] + [sq("stone foot", x + sx * 6.6, y + sy * 6.6, 3.7, 5.0) for sx in (-1, 1) for sy in (-1, 1)]
    bx += [A("side wall left", x - 6.9, x - 5.9, y - 5.2, y + 5.2, 0, 8.6), A("side wall right", x + 5.9, x + 6.9, y - 5.2, y + 5.2, 0, 8.6), A("side wall back", x - 5.2, x + 5.2, y + 5.9, y + 6.9, 0, 8.6)]
    t = math.degrees(math.atan2(7.0, 10.4))
    for sg in (-1, 1):
        bx += [Box("brace", (x - 6.3, y, 12.4), (0.9, 12.4, 0.9), pitch=sg * t), Box("brace", (x + 6.3, y, 12.4), (0.9, 12.4, 0.9), pitch=sg * t), Box("brace", (x, y + 6.3, 12.4), (12.4, 0.9, 0.9), roll=sg * t)]
    bx += [A("front beam", x - 7.4, x + 7.4, y - 6.7, y - 5.5, 13.2, 14.4)]
    bx += [sq("roof post", x + sx * 6.2, y + sy * 6.2, 1.3, 25.4, 17.0) for sx in (-1, 1) for sy in (-1, 1)]
    bx += [sq("roof", x, y, 2 * h, z1, z0) for h, z0, z1 in ((8.2, 25.4, 27.8), (5.6, 27.8, 30.6), (2.7, 30.6, 33.6))]
    bx += [old_box(r) for r in old["boxes"] if r["name"].startswith("floor") or r["name"] in ("parapet", "barrel")]
    return dict(kind="tower", boxes=bx, roofs=[], height=39.6, title="orc watchtower", walls=None, hole=None,
                summary="Orc watchtower to climb: rope-bound timber legs on stone feet, closed plank sides, open front with a ladder, lookout with plank parapet, corner horns, red ragged pyramid roof and clan banner")


GATE = dict(half=6.55, clear=14.2)


def _gate():
    bx = []
    for sg, nm in ((-1, "left"), (1, "right")):
        s = lambda a, b: (min(sg * a, sg * b), max(sg * a, sg * b))  # noqa: E731
        bx += [A("gate post", *s(6.55, 8.3), -0.55, 2.0, 0, 14.4), A("gate pier", *s(8.3, 11.9), -2.6, 2.6, 0, 15.2), A("palisade", *s(11.9, 16.45), -0.5, 1.9, 0, 15.0), A("spikes", *s(12.0, 16.3), -3.7, -1.3, 0, 3.6)]
    bx.append(A("lintel", -8.6, 8.6, -1.6, 2.2, GATE["clear"], 18.4))
    return dict(kind="gate", boxes=bx, roofs=[], height=24.0, title="orc palisade gate", walls=None, hole=None,
                summary="Orc palisade gate with two leaves: basalt piers with fire bowls, heavy timber arch with horns and a tusked skull, pointed stakes on both wings, stake row and red banners in front")


def houses():
    old = parse_luau(OLD_HOUSES.read_text(encoding="utf-8"))["houses"]
    H = _houses(old)
    H["watchtower"], H["palisade-gate"] = _tower(old["watchtower"]), _gate()
    out = {}
    for k in old:                                                                 # order and every contract field of the old file
        h, o = H[k], copy.deepcopy(old[k])
        for op in o["openables"]:
            for lf in op["leaves"]:
                lf["asset"] = PREFIX + LEAF_NEW[lf["asset"]]
        out[k] = dict(h, key=k, id=f"{PREFIX}house-{k}", old_id=o["asset"], c=o)
    return out


# ------------------------------------------------------------------ leaves, furniture, broken gatehouse
LEAF_NEW = {"env-orchouse-door-l": "door-l", "env-orchouse-door-r": "door-r", "env-orchouse-door-iron": "door-iron", "env-orchouse-door-hide": "door-hide",
            "env-orchouse-gate-leaf-l": "door-gate-l", "env-orchouse-gate-leaf-r": "door-gate-r"}
DOORS = {  # width, height, side (+1: runs to +x from the hinge)
    "door-l": (4.42, 11.25, 1, "Left leaf of the orc double door: dark planks, iron bands with studs, half of a bone tusk pattern"),
    "door-r": (4.42, 11.25, -1, "Right leaf of the orc double door: dark planks, iron bands with studs, half of a bone tusk pattern"),
    "door-iron": (8.86, 11.25, 1, "Wide orc store door: planks behind riveted iron plates, cross bar and a small skull"),
    "door-hide": (8.86, 11.25, 1, "Wide orc hut door: plank frame covered with stitched tan and red hides, bone toggles"),
    "door-gate-l": (6.36, 13.4, 1, "Left leaf of the palisade gate: heavy planks, iron bands, cross brace and short spikes"),
    "door-gate-r": (6.36, 13.4, -1, "Right leaf of the palisade gate: heavy planks, iron bands, cross brace and short spikes"),
}
FURN = {
    "cupboard": "Orc cupboard to search: dark posts with bone tips, two plank doors with iron bands, small skull on the head beam, shelves with jars and hides",
    "chest": "Orc chest to search: planks with iron bands and studs, rounded lid with bone ribs and a small skull lock, red cloth and coins inside",
    "crate": "Orc crate to search: framed planks with rope corners, hinged plank lid with an iron strap, hides inside",
    "barrel": "Orc barrel to search: fat staves with two iron hoops, hinged plank lid with a bone grip, dark filling inside",
    "drawers": "Orc drawers to search: three plank drawers with bone grips between dark posts, iron corners, red cloth on top",
}
PIECE_D = {"cupboard": 1.6, "chest": 1.7, "crate": 1.8, "barrel": 1.8, "drawers": 1.6}


def pieces():
    old = parse_luau(OLD_PIECES.read_text(encoding="utf-8"))["pieces"]
    return {k: dict(old[f"orc-{k}"], key=k, id=f"{PREFIX}furn-{k}", old_id=f"env-furniture-orc-{k}", summary=s) for k, s in FURN.items()}


def broken_gatehouse():
    """Same cells, sockets, walkway and pivot as env-toyorc-rampart-gatehouse; right crown gone, parapet breached, grille fallen on the left of the lane."""
    m = BASE.modules()["rampart-gatehouse"]
    P = BASE.TOWER_POST
    bx = [b for b in m["boxes"] if b.name in ("gate block left", "gate block right", "gate deck", "crown left") or b.name.startswith("post left")]
    W, Z = BASE.WALK, 21.6
    bx += [A("parapet left", -24, 9.5, -8, -6.4, W, Z), A("parapet right", 19.0, 24, -8, -6.4, W, Z), A("breach sill", 9.5, 19.0, -8, -6.4, W, 18.4)]
    bx += [A("post stump 1", 16 - P - 0.9, 16 - P + 0.9, P - 0.9, P + 0.9, W, 24.6), A("post stump 2", 16 + P - 0.9, 16 + P + 0.9, P - 0.9, P + 0.9, W, 21.4), A("post stump 3", 16 + P - 0.9, 16 + P + 0.9, -P - 0.9, -P + 0.9, W, 23.0)]
    bx += [A("fallen grille", -6, -2.4, -7.4, -6.4, 0, 8.4), A("debris heap", 11.4, 21.6, -13.4, -8.0, 0, 3.4), A("fire bowl", -10.9, -7.7, -11.2, -8.0, 0, 4.4)]
    return dict(boxes=bx, cells=m["cells"], sockets=m["sockets"], size=(50.7, 25.1, 35.7), title="broken fortress gatehouse", lane=(-2.3, 6.0),
                summary="Broken fortress gatehouse, three cells wide: left basalt tower whole, right tower without its timber crown, breached parapet, one giant horn snapped, fallen portcullis and rubble; "
                        "the lane stays open 8 wide and the walkway at 16 runs through")


def ids():
    return [h["id"] for h in houses().values()] + [PREFIX + k for k in DOORS] + [p["id"] for p in pieces().values()] + [PREFIX + "rampart-gatehouse-broken"]


# ------------------------------------------------------------------ checks
def inside(b, p, grow=(0, 0, 0)):
    ax = b.axes()
    d = [p[i] - b.c[i] for i in range(3)]
    return all(abs(sum(d[i] * ax[k][i] for i in range(3))) < b.size[k] / 2 + grow[k] for k in range(3))


def plan(b):
    return BASE.hull2(b.plan())


def sat(p, q, eps=0.02):
    for poly in (p, q):
        for i in range(len(poly)):
            (x0, y0), (x1, y1) = poly[i], poly[(i + 1) % len(poly)]
            n = (y1 - y0, x0 - x1)
            ln = math.hypot(*n)
            a, b = [(x * n[0] + y * n[1]) / ln for x, y in p], [(x * n[0] + y * n[1]) / ln for x, y in q]
            if max(a) <= min(b) + eps or max(b) <= min(a) + eps:
                return False
    return True


def leaf_poly(hx, hy, w, side, ang, t=LEAF_T):
    """Plan outline of a leaf turned by ang degrees to the outside (-y)."""
    a = math.radians(-ang * side)
    return [(hx + side_x * math.cos(a) - y * math.sin(a), hy + side_x * math.sin(a) + y * math.cos(a)) for side_x, y in ((0, -t / 2), (side * w, -t / 2), (side * w, t / 2), (0, t / 2))]


def leaves_of(h):
    for op in h["c"]["openables"]:
        for lf in op["leaves"]:
            w, ht, side, _s = DOORS[lf["asset"][len(PREFIX):]]
            yield op, lf, b3(lf["position"]), w, ht, side


def spots(h):
    c = h["c"]
    out = [("chest", b3(c["chestSpot"]), 0.0)] if "chestSpot" in c else []
    return out + [(f"loot {i + 1}", b3(s["position"]), s["yaw"]) for i, s in enumerate(c["lootSpots"])]


def front(yaw):
    a = math.radians(yaw)
    return math.sin(a), -math.cos(a)


def reach(h, step=0.25):
    """Cells the avatar can stand on inside, walking from the door point (no jumping, leaves open)."""
    solid = [b for b in h["boxes"] if b.zspan()[1] > FLOOR + 1.0 and b.zspan()[0] < FLOOR + AVATAR_H and not b.name.endswith("roof")]
    fw, fd = (v / 2 + 4 for v in h["c"]["footprint"])
    start = b3(h["c"]["doorPoint"])
    todo, seen = [(round(start[0] / step), round(start[1] / step))], set()

    def free(i, j):
        x, y = i * step, j * step
        return not any(abs(x - b.c[0]) < b.size[0] / 2 + AVATAR_R and abs(y - b.c[1]) < b.size[1] / 2 + AVATAR_R for b in solid)
    while todo:
        n = todo.pop()
        if n in seen or abs(n[0] * step) > fw or abs(n[1] * step) > fd or not free(*n):
            continue
        seen.add(n)
        todo += [(n[0] + 1, n[1]), (n[0] - 1, n[1]), (n[0], n[1] + 1), (n[0], n[1] - 1)]
    return {(i * step, j * step) for i, j in seen}


def check_house(h, old):
    e, k, c = [], h["key"], h["c"]
    bad = lambda t: e.append(f"{k}: {t}")  # noqa: E731
    norm = copy.deepcopy(old)
    for op in norm["openables"]:
        for lf in op["leaves"]:
            lf["asset"] = PREFIX + LEAF_NEW[lf["asset"]]
    for f in ("plot", "footprint", "doorPoint", "insidePoint", "chestSpot", "lootSpots", "ladders", "openables", "kind", "label"):
        if c.get(f) != norm.get(f):
            bad(f"contract field {f} differs from the old data")
    rows = [box_row(b) for b in h["boxes"]]
    for r in old["boxes"]:
        if r["name"] in KEEP or (k == "watchtower" and r["name"].startswith("floor")):
            if not any(q["name"] == r["name"] and all(abs(a - b) < 1e-6 for f in ("position", "size") for a, b in zip(q[f], r[f])) for q in rows):
                bad(f"kept box {r['name']} at {r['position']} is missing or moved")
    fx, fy = c["footprint"][0] / 2 + 0.02, c["footprint"][1] / 2 + 0.02
    for b in h["boxes"]:
        if any(abs(x) > fx + (0.3 if "roof" in b.name else 0) or abs(y) > fy + (0.3 if "roof" in b.name else 0) for x, y in b.plan()):
            bad(f"box {b.name} leaves the footprint")
        if max(b.size) >= MAX_DIM:
            bad(f"box {b.name} too long")
    if k in ("watchtower",):
        (lad,) = c["ladders"]
        at, s = b3(lad["position"]), lad["size"]
        for i in range(40):
            z = 2.8 + (s[1] - 1.0) * i / 39
            e += [f"{k}: ladder blocked by {b.name} at {z:.1f}" for b in h["boxes"] if inside(b, (at[0], at[1] - 1.6, z), (1.0, 0.8, 0.0))]
        for i in range(-1, 12):
            e += [f"{k}: way to the ladder blocked by {b.name}" for b in h["boxes"] if inside(b, (at[0], at[1] - 1.6 - i, 3.0), (1.0, 1.0, 2.6))]
    for op, lf, p, w, ht, side in leaves_of(h):
        for i in range(int(op["openAngle"] / 2.5) + 1):
            poly = leaf_poly(p[0], p[1], w, side, i * 2.5)
            hit = [b.name for b in h["boxes"] if b.zspan()[0] < p[2] + ht - 0.02 and b.zspan()[1] > p[2] + 0.02 and sat(poly, plan(b)) and (not (b.pitch or b.roll) or min_z(b, poly) < p[2] + ht)]
            if hit:
                bad(f"{lf['name']} hits {hit[0]} at {i * 2.5:g} degrees")
                break
    for op in c["openables"]:                                                    # clear opening and the way out of it
        q, s = b3(op["collider"]["position"]), op["collider"]["size"]
        z0, z1 = FLOOR + 0.1 if h["kind"] == "house" else 0.1, q[2] + s[1] / 2 + (0.1 if h["kind"] == "house" else 0.0)
        vol = A("doorway", q[0] - s[0] / 2, q[0] + s[0] / 2, q[1] - 5, (h["walls"][2] + W_IN) if h["walls"] else q[1] + 6, z0, z1)
        for b in h["boxes"]:
            if b.zspan()[0] < z1 - 0.01 and b.zspan()[1] > z0 and sat(plan(vol), plan(b), 0.01):
                if not (b.pitch or b.roll) or min_z(b, plan(vol)) < z1:
                    bad(f"doorway blocked by {b.name}")
    if h["walls"]:
        x0, x1, y0, y1 = h["walls"]
        cells = reach(h)
        for nm, p, yaw in spots(h):
            f = front(yaw)
            q = (p[0] + f[0] * 2.4, p[1] + f[1] * 2.4)
            if not any(math.dist(q, s) < 0.9 for s in cells):
                bad(f"{nm} spot cannot be reached from its front")
        R = h["roofs"][0]
        low = min(R.z(v) for v in ((x0, x1) if R.axis == "y" else (y0, y1)))
        if low < FLOOR + AVATAR_H + 1.0:
            bad(f"headroom at the wall only {low - FLOOR:.1f}")
        walls = [b for b in h["boxes"] if b.name.startswith("wall")]
        for nm, along, line, lo, hi in (("front", "x", y0, x0, x1), ("back", "x", y1, x0, x1), ("left", "y", x0, y0, y1), ("right", "y", x1, y0, y1)):
            n = int((hi - lo) / 0.4)
            for i in range(n + 1):
                a = lo + (hi - lo) * i / n
                for z in (0.7, 2.0, 4.0, 6.0, 8.0, h["top"][nm](a) - 1.7):
                    if nm == "front" and h["hole"][0] - 0.01 < a < h["hole"][1] + 0.01 and z < DOOR_TOP:
                        continue
                    if z > h["top"][nm](a) - 0.4:
                        continue
                    if not any(inside(b, (a, line, z) if along == "x" else (line, a, z), (0.01,) * 3) for b in walls):
                        bad(f"hole in wall {nm} at {a:.1f}, z {z:.1f}")
                        break
    for nm, p, _yaw in spots(h):
        for b in h["boxes"]:
            if inside(b, (p[0], p[1], p[2] + 1.3), (1.2, 1.2, 1.1)):
                bad(f"{nm} spot blocked by {b.name}")
    return e


def min_z(b, outline):
    """Lowest underside of a sloped box over a convex outline (sampled)."""
    ex, ey, ez = b.axes()
    x0, x1 = min(p[0] for p in outline), max(p[0] for p in outline)
    y0, y1 = min(p[1] for p in outline), max(p[1] for p in outline)
    q = [b.c[i] - ez[i] * b.size[2] / 2 for i in range(3)]
    out = 1e9
    for i in range(13):
        for j in range(13):
            x, y = x0 + (x1 - x0) * i / 12, y0 + (y1 - y0) * j / 12
            if not sat(outline, [(x - 0.01, y - 0.01), (x + 0.01, y - 0.01), (x + 0.01, y + 0.01), (x - 0.01, y + 0.01)], 0.0):
                continue
            z = q[2] - (ez[0] * (x - q[0]) + ez[1] * (y - q[1])) / ez[2]
            d = (x - q[0], y - q[1], z - q[2])
            if abs(sum(a * b_ for a, b_ in zip(d, ex))) <= b.size[0] / 2 + 0.05 and abs(sum(a * b_ for a, b_ in zip(d, ey))) <= b.size[1] / 2 + 0.05:
                out = min(out, z)
    return out


def check_piece(p, old):
    e = []
    for f in ("race", "kind", "size", "openAngle", "backSwing", "leaves"):
        if p.get(f) != old.get(f):
            e.append(f"{p['key']}: contract field {f} differs from the old data")
    w, ht, d = p["size"]
    for lf in p["leaves"]:
        x, y, z = b3(lf["hinge"])
        if not (abs(x) <= w / 2 and abs(y) <= d / 2 and 0 <= z <= ht):
            e.append(f"{p['key']}: hinge of {lf['name']} outside the envelope")
        if "slide" in lf and not 0 < lf["slide"] < d:
            e.append(f"{p['key']}: {lf['name']} slides out of the body")
        if (lf.get("axis") == "y" or "slide" in lf) and y >= 0 or lf.get("axis") == "x" and y <= 0:
            e.append(f"{p['key']}: {lf['name']} does not open to the front")
    return e


def check_broken(m):
    e, ref = [], BASE.modules()["rampart-gatehouse"]
    for f in ("cells", "sockets"):
        if m[f] != ref[f]:
            e.append(f"gatehouse-broken: {f} differ from env-toyorc-rampart-gatehouse")
    lane = (m["lane"][0], m["lane"][1], -20, 20, 0.7, BASE.FORT["clear"])
    walk = [(-24, 24, BASE.PAR_Y, 5.9, BASE.WALK + 0.1, BASE.WALK + BASE.HEADROOM)]
    if m["lane"][1] - m["lane"][0] < 8:
        e.append("gatehouse-broken: lane narrower than 8")
    for v, nm in [(lane, "lane")] + [(w, "walkway") for w in walk]:
        for b in m["boxes"]:
            z = b.zspan()
            if z[0] < v[5] and z[1] > v[4] and sat(BASE.rect(*v[:4]), plan(b)):
                e.append(f"gatehouse-broken: {nm} blocked by {b.name}")
    deck = [b for b in m["boxes"] if abs(b.zspan()[1] - BASE.WALK) < 1e-6]
    for i in range(97):
        for y in (-4.5, 0.0, 5.8):
            if not any(inside(b, (-24 + i * 0.5, y, BASE.WALK - 0.1), (0.01,) * 3) for b in deck):
                e.append(f"gatehouse-broken: hole in the walkway at {-24 + i * 0.5}")
    return e


def check(hs=None, ps=None, gate=None):
    old, oldp = parse_luau(OLD_HOUSES.read_text(encoding="utf-8")), parse_luau(OLD_PIECES.read_text(encoding="utf-8"))
    hs, ps, gate = hs or houses(), ps or pieces(), gate or broken_gatehouse()
    e = [] if old["doorway"] == {"width": 9.0, "height": 11.4} else ["old doorway is no longer 9 x 11.4"]
    e += [f"{k} missing" for k in old["houses"] if k not in hs]
    for k, h in hs.items():
        e += check_house(h, old["houses"][k])
    for k, p in ps.items():
        e += check_piece(p, oldp["pieces"][f"orc-{k}"])
    e += check_broken(gate)
    olds = {o for o, *_ in mapping()}
    want = {f"env-orchouse-{k}" for k in old["houses"]} | set(LEAF_NEW) | {f"env-furniture-orc-{k}" for k in FURN} | {"env-ashlands-fortress-gatehouse-broken"}
    if olds != want or len(olds) != 20:
        e.append("mapping does not cover the 20 old models")
    return e


def selftest_cases():
    def house(key, fn):
        hs = houses()
        fn(hs[key])
        return check(hs=hs)

    def piece(key, fn):
        ps = pieces()
        fn(ps[key])
        return check(ps=ps)

    def gate(fn):
        g = broken_gatehouse()
        fn(g)
        return check(gate=g)

    def drop(h, name, n=1):
        i = next(i for i, b in enumerate(h["boxes"]) if b.name.startswith(name))
        del h["boxes"][i]
    leaf = lambda h: h["c"]["openables"][0]["leaves"][0]  # noqa: E731
    return [
        ("door point moved", house("long-hut", lambda h: h["c"]["doorPoint"].__setitem__(0, 0.0))),
        ("hinge moved", house("chief-hall", lambda h: leaf(h)["position"].__setitem__(0, -4.0))),
        ("hinge sign flipped", house("hut-ribs", lambda h: leaf(h).__setitem__("hingeSign", 1.0))),
        ("leaf renamed", house("hut-steep", lambda h: leaf(h).__setitem__("name", "Door"))),
        ("open angle changed", house("loot-hut", lambda h: h["c"]["openables"][0].__setitem__("openAngle", 90.0))),
        ("loot spot moved", house("loot-hut", lambda h: h["c"]["lootSpots"][0]["position"].__setitem__(0, 0.0))),
        ("bed removed", house("hut-scrap", lambda h: drop(h, "bed"))),
        ("floor removed", house("hut-scrap", lambda h: drop(h, "floor"))),
        ("tower floor removed", house("watchtower", lambda h: drop(h, "floor side"))),
        ("wall left out", house("hut-ribs", lambda h: drop(h, "wall back 1"))),
        ("gable strip left out", house("hut-steep", lambda h: drop(h, "wall back gable 1.3"))),
        ("tusk in the leaf sweep", house("loot-hut", lambda h: h["boxes"].append(sq("tusk", -5.2, -10.0, 1.4, 6)))),
        ("chest before the door", house("hut-scrap", lambda h: h["boxes"].append(sq("crate", -2.7, -5.2, 2.0, 3)))),
        ("lintel too low", house("chief-hall", lambda h: h["boxes"].append(A("lintel", -4.5, 4.5, -8, -7, 11.0, 13)))),
        ("sacks on the loot spot", house("hut-ribs", lambda h: h["boxes"].append(sq("sacks", 6.0, 1.6, 2.0, 2.4)))),
        ("loot spot walled off", house("chief-hall", lambda h: h["boxes"].append(A("screen", -10.6, 10.6, 0.4, 0.9, 0, 6)))),
        ("ladder blocked", house("watchtower", lambda h: h["boxes"].append(sq("beam", 0.0, 3.2, 2.0, 11, 10)))),
        ("box outside the plot", house("long-hut", lambda h: h["boxes"].append(sq("trophy", 21.4, 0, 0.8, 5)))),
        ("gate pier in the leaf sweep", house("palisade-gate", lambda h: h["boxes"].append(sq("pier", -7.2, -4.0, 1.0, 9)))),
        ("low roof", house("hut-ribs", lambda h: h["roofs"].__setitem__(0, Roof("y", gable(0, 12, (9.1, 5.5)), -7, 8)))),
        ("chest hinge moved", piece("chest", lambda p: p["leaves"][0]["hinge"].__setitem__(1, 1.3))),
        ("drawer slide changed", piece("drawers", lambda p: p["leaves"][2].__setitem__("slide", 1.7))),
        ("cupboard leaf renamed", piece("cupboard", lambda p: p["leaves"][0].__setitem__("name", "Leaf1"))),
        ("broken gatehouse socket missing", gate(lambda g: g.__setitem__("sockets", g["sockets"][:-1]))),
        ("broken gatehouse lane blocked", gate(lambda g: g["boxes"].append(A("rubble", 0, 3, -3, 3, 0, 4)))),
        ("broken gatehouse walkway hole", gate(lambda g: g["boxes"].__setitem__(slice(None), [b for b in g["boxes"] if b.name != "gate deck"]))),
    ]


# ------------------------------------------------------------------ mapping
def mapping():
    """old id, new id, note; every row but the last keeps pivot, plot and leaf contract."""
    rows = [(h["old_id"], h["id"], {"house": "same plot, pivot, door, loot spots and furniture boxes; new wall and roof boxes", "tower": "same deck, ladder, parapet and chest spot; new legs, sides and roof boxes",
                                    "gate": "same passage, leaves and door points; palisade now 15 high"}[h["kind"]]) for h in houses().values()]
    rows += [(o, PREFIX + n, "same hinge line, size and side") for o, n in LEAF_NEW.items()] + [(p["old_id"], p["id"], "same envelope, leaf names, hinges, angles and slides") for p in pieces().values()]
    return rows + [("env-ashlands-fortress-gatehouse-broken", PREFIX + "rampart-gatehouse-broken", "needs re-layout: 3 cells of 16, walkway 16 instead of 30, pivot in the middle instead of the corner (offset 24, 16)")]


def mapping_text():
    o = ["| Old id | Old size | New id | New size | Triangles | Status | Note |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for old, new, note in mapping():
        sp = [json.loads((REPO / "assets/specs" / f"{i}.json").read_text(encoding="utf-8")) for i in (old, new)]
        sz = [" x ".join(f"{round(v, 1):g}" for v in s["dimensions"]) for s in sp]
        ms = sp[1]["modules"]
        st = "needs re-layout" if note.startswith("needs") else "data-only swap"
        o.append(f"| `{old}` | {sz[0]} | `{new}` | {sz[1]} | {sum(m['triangles'] for m in ms)} ({len(ms)} mesh{'es' if len(ms) > 1 else ''}) | {st} | {note.removeprefix('needs re-layout: ')} |")
    return "\n".join(o)


# ------------------------------------------------------------------ Luau
def data_text():
    hs, ps, g = houses(), pieces(), broken_gatehouse()
    o = ["-- Generated by tools/gen/toy_orc_buildings_layout.py. Do not edit by hand.",
         "-- Toy orc buildings (env-toyorc-house-*, -door-*, -furn-*). `houses` has the schema and keys of vr_orchouse_data.luau, `pieces` that of vr_furniture_data.luau (orc-* only):",
         "-- plot, footprint, doorPoint, chestSpot, lootSpots, ladders, openables, floors and furniture boxes are unchanged; walls, gables, roofs, posts and tusks are new.",
         "-- Frame: x right, y up, front = +Z, studs, ground y = 0, pivot = middle of the plot. Boxes without xAxis/yAxis are axis-aligned.",
         "-- modules: the broken fortress gatehouse in the schema of toy_orc_landscape_data.luau; it replaces the old one only after a new layout (walkway 16, pivot in the middle).",
         "-- Status: all models are uploaded (assets/catalog/roblox-model-ids-toyorc.md), placed in a local test place, not walk-tested, no owner approval.",
         "-- Orientation: a visual model (the uploaded MeshParts) needs an extra yaw of 180 degrees on top of the placement yaw; the boxes and sockets below do not.",
         "-- stylua: ignore", "return {", "\tversion = 1,", "\tdoorway = { width = 9, height = 11.4 },", "\thouses = {"]
    for k, h in hs.items():
        c = h["c"]
        o += [f"\t\t[{lua(k)}] = {{", f"\t\t\tasset = {lua(h['id'])},", f"\t\t\tlabel = {lua(c['label'])},", f"\t\t\tkind = {lua(c['kind'])},", f"\t\t\tplot = {lua(c['plot'])},", f"\t\t\tfootprint = {lua(c['footprint'])},", f"\t\t\theight = {lua(h['height'])},"]
        o += [f"\t\t\t{f} = {lua(c[f])}," for f in ("doorPoint", "chestSpot", "insidePoint") if f in c]
        o += [f"\t\t\tlootSpots = {lua(c['lootSpots'])},", f"\t\t\tladders = {lua(c['ladders'])},"]
        if c["openables"]:
            o.append("\t\t\topenables = {")
            for op in c["openables"]:
                o += ["\t\t\t\t{", f"\t\t\t\t\tid = {lua(op['id'])}, label = {lua(op['label'])}, openAngle = {lua(op['openAngle'])}, openSeconds = {lua(op['openSeconds'])},", f"\t\t\t\t\tcollider = {lua(op['collider'])},", "\t\t\t\t\tleaves = {"]
                o += [f"\t\t\t\t\t\t{lua(lf)}," for lf in op["leaves"]] + ["\t\t\t\t\t},", "\t\t\t\t},"]
            o.append("\t\t\t},")
        else:
            o.append("\t\t\topenables = {},")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in h["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tpieces = {"]
    for k, p in ps.items():
        o += [f"\t\t[{lua('orc-' + k)}] = {{", f"\t\t\tasset = {lua(p['id'])}, race = \"orc\", kind = {lua(p['kind'])}, size = {lua(p['size'])}, openAngle = {lua(p['openAngle'])}, backSwing = {lua(p['backSwing'])},", "\t\t\tleaves = {"]
        o += [f"\t\t\t\t{lua(lf)}," for lf in p["leaves"]] + ["\t\t\t},", "\t\t},"]
    s = g["size"]
    o += ["\t},", "\tmodules = {", "\t\t[\"rampart-gatehouse-broken\"] = {", f"\t\t\tasset = {lua(PREFIX + 'rampart-gatehouse-broken')},", f"\t\t\tsize = {lua((s[0], s[2], s[1]))},", "\t\t\tcells = { 3, 1 },",
          "\t\t\tsockets = { " + ", ".join(lua(dict(type=q[0], position=g3(q[1:4]), yaw=q[4])) for q in g["sockets"]) + " },", "\t\t\tboxes = {"]
    o += [f"\t\t\t\t{lua(box_row(b))}," for b in g["boxes"]] + ["\t\t\t},", "\t\t},", "\t},", "}", ""]
    return "\n".join(o)


# ------------------------------------------------------------------ floor plans
def plan_svg(h, k_=18.0):
    c = h["c"]
    pw, pd = c["plot"]
    m, top, bot = 5.0, 5.2, 12.5
    W, HH = (pw + 2 * m) * k_, (pd + top + bot) * k_
    X, Y = (lambda x: round((x + pw / 2 + m) * k_, 1)), (lambda y: round((pd / 2 - y + top) * k_, 1))
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W:g} {HH:g}" width="{W:g}" height="{HH:g}" font-family="Verdana, sans-serif">', f'<rect width="{W:g}" height="{HH:g}" fill="#f6f1e6"/>']

    def rect(x0, x1, y0, y1, **kw):
        a = " ".join(f'{n.replace("_", "-")}="{v}"' for n, v in kw.items())
        o.append(f'<rect x="{X(x0)}" y="{Y(y1)}" width="{(x1 - x0) * k_:.1f}" height="{(y1 - y0) * k_:.1f}" {a}/>')

    def text(x, y, t, s=13, col="#2a211b", anchor="middle", extra=""):
        o.append(f'<text x="{X(x)}" y="{Y(y)}" font-size="{s}" fill="{col}" text-anchor="{anchor}" {extra}>{t}</text>')

    def poly(pts, **kw):
        a = " ".join(f'{n.replace("_", "-")}="{v}"' for n, v in kw.items())
        o.append(f'<polygon points="{" ".join(f"{X(x)},{Y(y)}" for x, y in pts)}" {a}/>')
    rect(-pw / 2, pw / 2, -pd / 2, pd / 2, fill="none", stroke="#9a8f7c", stroke_dasharray="4 5")
    for r in h["roofs"]:
        lo, hi = r.prof[0][0], r.prof[-1][0]
        b = (lo, hi, r.a0, r.a1) if r.axis == "y" else (r.a0, r.a1, lo, hi)
        rect(*b, fill="#b23a34", fill_opacity="0.07", stroke="#b23a34", stroke_dasharray="10 6")
        rc = r.ridge()[0]
        a, b = ((rc, r.a0), (rc, r.a1)) if r.axis == "y" else ((r.a0, rc), (r.a1, rc))
        o.append(f'<line x1="{X(a[0])}" y1="{Y(a[1])}" x2="{X(b[0])}" y2="{Y(b[1])}" stroke="#b23a34" stroke-width="1" stroke-dasharray="2 5"/>')
    x0, x1, y0, y1 = h["walls"]
    rect(x0, x1, y0, y1, fill="#d8b98c")
    n = round((x1 - x0) / 1.8)
    for i in range(1, n):
        x = x0 + (x1 - x0) * i / n
        o.append(f'<line x1="{X(x)}" y1="{Y(y0)}" x2="{X(x)}" y2="{Y(y1)}" stroke="#c4a273" stroke-width="1"/>')
    fill = {"hearth": "#e8792b", "bed": "#a8353a", "table": "#8f5f38", "weapon rack": "#6b6c78", "throne": "#efe0bb", "shelf": "none", "sacks": "#cdaa72", "post": "#5a3a22"}
    for b in h["boxes"]:
        bx = (b.c[0] - b.size[0] / 2, b.c[0] + b.size[0] / 2, b.c[1] - b.size[1] / 2, b.c[1] + b.size[1] / 2)
        if b.name.startswith("wall") and b.zspan()[0] < 1:
            rect(*bx, fill="#4b3a30")
        elif b.name in fill:
            rect(*bx, fill=fill[b.name], stroke="#2a211b", stroke_width="1.2", **({"stroke_dasharray": "6 4"} if b.name == "shelf" else {}))
            if b.name != "post":
                text(b.c[0], b.c[1] - 0.25, b.name + (" (above)" if b.name == "shelf" else ""), 11, "#fff" if b.name in ("bed", "table", "weapon rack") else "#2a211b",
                     extra=f'transform="rotate(-90 {X(b.c[0])} {Y(b.c[1])})"' if b.size[1] > b.size[0] * 1.5 else "")
        elif b in h["deco"]:
            rect(*bx, fill="#f2e0b8", stroke="#6f5a3c", stroke_width="1.2")
    for op, _lf, p, w, _ht, side in leaves_of(h):
        poly(leaf_poly(p[0], p[1], w, side, 0, 0.6), fill="#7e4d2d", stroke="#2a211b")
        poly(leaf_poly(p[0], p[1], w, side, op["openAngle"], 0.6), fill="none", stroke="#7e4d2d", stroke_width="1.5")
        arc = [(p[0] + side * w * math.cos(math.radians(t)), p[1] - w * math.sin(math.radians(t))) for t in range(0, int(op["openAngle"]) + 1, 5)]
        o.append(f'<polyline points="{" ".join(f"{X(x)},{Y(y)}" for x, y in arc)}" fill="none" stroke="#7e4d2d" stroke-width="1.2" stroke-dasharray="5 4"/>')
        o.append(f'<circle cx="{X(p[0])}" cy="{Y(p[1])}" r="4" fill="#d9a03a" stroke="#2a211b"/>')
    for nm, p, yaw in spots(h):
        f = front(yaw)
        o.append(f'<circle cx="{X(p[0])}" cy="{Y(p[1])}" r="{1.2 * k_:.1f}" fill="#3f8f5a" fill-opacity="0.30" stroke="#22633a" stroke-width="1.6"/>')
        o.append(f'<line x1="{X(p[0])}" y1="{Y(p[1])}" x2="{X(p[0] + f[0] * 2.1)}" y2="{Y(p[1] + f[1] * 2.1)}" stroke="#22633a" stroke-width="2.6"/><circle cx="{X(p[0] + f[0] * 2.1)}" cy="{Y(p[1] + f[1] * 2.1)}" r="4" fill="#22633a"/>')
        text(p[0], p[1] + 0.35, nm, 11, "#123d22")
    q = b3(c["doorPoint"])
    o.append(f'<path d="M {X(q[0]) - 8} {Y(q[1]) + 9} L {X(q[0])} {Y(q[1]) - 9} L {X(q[0]) + 8} {Y(q[1]) + 9} Z" fill="#2e6fb0"/>')
    text(q[0], q[1] - 1.3, "door point", 11, "#2e6fb0")
    text(0, pd / 2 + 3.4, f"{c['label']} ({h['id']})", 18, extra='font-weight="bold"')
    text(0, pd / 2 + 2.0, f"plot {pw:g} x {pd:g}, inside {x1 - x0 - 2 * W_IN:.1f} x {y1 - y0 - 2 * W_IN:.1f}, lowest wall {min(h['top'][n]((a + b) / 2) for n, a, b in (('left', y0, y1), ('right', y0, y1), ('back', x0, x1))):.1f} high, ridge {h['roofs'][0].ridge()[1]:g}", 12)
    yb = -pd / 2 - 9.6
    rect(-10, 0, yb, yb + 0.3, fill="#2a211b")
    rect(0, 10, yb, yb + 0.3, fill="#fff", stroke="#2a211b")
    text(0, yb - 1.1, "20 studs (front of the house is at the bottom)", 11)
    text(0, yb - 2.2, "dark = wall, red dashes = roof edge and ridge, cream = tusks and posts outside, green = place for a searchable container with its front", 10 if pw > 25 else 8)
    return "\n".join(o + ["</svg>", ""])


def outputs():
    out = {DATA: data_text()}
    out.update({PLANS / f"{k}.svg": plan_svg(h) for k, h in houses().items() if h["kind"] == "house"})
    return out


def main(argv):
    if "--list" in argv:
        print("\n".join(ids()))
        return 0
    if "--mapping" in argv:
        print(mapping_text())
        return 0
    if "--selftest" in argv:
        ok = check()
        print(f"positive check: {len(ok)} errors")
        bad = bool(ok)
        for label, e in selftest_cases():
            print(f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or not e
        print("selftest FAILED" if bad else "selftest OK")
        return 1 if bad else 0
    if "--check" in argv:
        e = check()
        if e:
            print("\n".join(e))
            print(f"{len(e)} errors")
            return 1
        for k, h in houses().items():
            print(f"{k}: {len(h['boxes'])} boxes, {len(list(leaves_of(h)))} leaves swept, {len(spots(h))} container spots free")
        print(f"toy orc buildings plan OK: {len(ids())} ids")
        return 0
    if "--write" in argv:
        PLANS.mkdir(parents=True, exist_ok=True)
        for p, t in outputs().items():
            p.write_text(t, encoding="ascii", newline="\n")
            print("wrote", p.relative_to(REPO).as_posix())
        return 0
    if "--check-data" in argv:
        stale = [p.name for p, t in outputs().items() if not p.exists() or p.read_text(encoding="ascii") != t]
        print("stale: " + ", ".join(stale) + " (run py -I tools/gen/toy_orc_buildings_layout.py --write)" if stale else "toy orc building data and plans are current")
        return 1 if stale else 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
