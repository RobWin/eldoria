"""Single source of the toy orc plant kit (env-toyorc-fungus-*, thorn-hedge-*, root-arch, vine-wall-*, trophy-tree, pod-plant-*, mushroom-farm-*): sizes, sockets, colliders, scene. No bpy.

  py -I tools/gen/toy_orc_plants_layout.py --check        module rules, hedge run, closed hedge ring and the sample scene; exit 1 on error
  py -I tools/gen/toy_orc_plants_layout.py --selftest     broken variants: every one must be reported (exit 1 if one passes)
  py -I tools/gen/toy_orc_plants_layout.py --write        write tools/studio/toy_orc_plants_data.luau (Roblox frame)
  py -I tools/gen/toy_orc_plants_layout.py --check-data   exit 1 when that file is stale
  py -I tools/gen/toy_orc_plants_layout.py --check-mesh [--require-glb] [ids]   colliders and free lanes against assets/export/*.glb (missing ones: SKIP, with the flag an error)
  py -I tools/gen/toy_orc_plants_layout.py --list | --barriers | --table

Frame, pivot, grid, Box and the composition checks are those of toy_orc_landscape_layout.py: 1 unit = 1 stud, pivot = ground centre of the footprint, front = -Y.
Socket `hedge`: centre line of the thorn hedge at the cell edge, the same line as `palisade`, so a hedge can stand flush against a palisade cell (a different socket type on purpose:
the check does not call that joint closed).
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import toy_orc_landscape_layout as BASE  # noqa: E402

A, Box, P, MESH = BASE.A, BASE.Box, BASE.P, BASE.MESH
REPO, PREFIX, PIVOT, CELL, LOW, HIGH, HEADROOM, MAX_TRIS, MAX_JUMP = BASE.REPO, BASE.PREFIX, BASE.PIVOT, BASE.CELL, BASE.LOW, BASE.HIGH, BASE.HEADROOM, BASE.MAX_TRIS, BASE.MAX_JUMP
cells_wh, status_texts = BASE.cells_wh, BASE.status_texts
DATA = REPO / "tools/studio/toy_orc_plants_data.luau"
GEN = "tools/gen/toy_orc_plants.py"
DOC = "docs/TOY-ORC-PLANTS.md"

HEDGE_H, HEDGE_T = 15.0, 2.2                   # collider height and half thickness of the hedge
HEDGE_Z = (1.4, 3.6, 5.8, 8.0, 10.2, 12.3, 14.0)      # heights at which the main briars cross a join edge (on the centre line, so pieces may be turned by 180 degrees)
HEDGE_GAP = dict(half=4.0, clear=9.5)          # passage of the hedge arch
# centre line and radius of the big root of the root arch
ROOT = [((-10.0, 0.0, -0.4), 2.2), ((-9.7, 0.3, 4.4), 1.9), ((-8.0, 0.4, 8.8), 1.7), ((-4.6, 0.2, 12.2), 1.55), ((0.0, 0.0, 13.6), 1.45), ((4.6, -0.3, 12.4), 1.5), ((8.0, -0.4, 9.0), 1.65), ((9.8, -0.2, 4.5), 1.85), ((10.0, 0.0, -0.4), 2.1)]
ROOT_GAP = dict(half=5.0, clear=8.6)
VINE_MOUNT = {"palisade-straight": -2.1, "palisade-tall": -2.9, "rampart-straight": -7.0}      # y of the vine pivot in the frame of the piece it hangs on (same x, same yaw)
WALL_OK = {"vine-wall-a", "vine-wall-b"}       # ids with the word that HouseLayout reads as a room part: requested names; they have no collider and never belong to a house layout
SOFT_IDS = {
    "fungus-ember-a": "small soft mushrooms, at most 3 high, walked through",
    "fungus-ember-b": "small soft mushrooms, at most 3 high, walked through",
    "vine-wall-a": "flat vines on the face of a palisade or rampart, which carries the collision",
    "vine-wall-b": "flat vines on the face of a palisade or rampart, which carries the collision",
}


def seg_box(name, a, b, w, h, grow=0.0):
    """Box along the line a - b: w across in plan, h across in the vertical plane."""
    d = [q - p for p, q in zip(a, b)]
    flat, ln = math.hypot(d[0], d[1]), math.dist(a, b)
    return Box(name, tuple((p + q) / 2 for p, q in zip(a, b)), (ln + grow, w, h), yaw=math.degrees(math.atan2(d[1], d[0])), roll=-math.degrees(math.atan2(d[2], flat)))


def _root_boxes():
    """Uprights follow the lower root segments, the crown is boxed segment by segment."""
    out = []
    for i, ((a, ra), (b, rb)) in enumerate(zip(ROOT, ROOT[1:])):
        w = 1.86 * (ra + rb) / 2
        a, b = ((a[0], a[1], max(a[2], 0.0)), (b[0], b[1], max(b[2], 0.0)))
        out.append(seg_box(f"root {i + 1}", a, b, w, w))
    return out


# colliders of parts that stand out of the main boxes, fitted to the exported meshes: (name, x, y, yaw, width, depth, z0, z1)
PART_BOXES = {
    "fungus-giant": [("small fungus 1", 4.4, -2.2, 0, 2.9, 2.9, 0, 4.5), ("small fungus 2", 3.0, -3.5, 0, 1.3, 1.3, 0, 1.9), ("small fungus 3", -3.8, 2.5, 0, 1.9, 1.9, 0, 2.7)],
    "trophy-tree": [("spear left", -2.6, -1.8, 0, 0.9, 1.3, 0, 7.4), ("spear right", 2.5, -1.7, 0, 0.9, 0.9, 0, 8.2), ("shield", 0.25, -2.1, 0, 2.6, 0.8, 2.8, 6.6)],
    "mushroom-farm-b": [("skull stake", 5.0, 3.6, 0, 2.6, 2.4, 4.2, 7.2), ("stake", -5.0, 3.9, 0, 0.9, 0.9, 4.2, 6.0), ("hoe", -5.6, -0.9, 0, 0.8, 1.8, 2.6, 4.9)],
    "mushroom-farm-a": [("trestle left", -5.2, 0, 0, 1.0, 3.6, 0, 6.6), ("trestle right", 5.2, 0, 0, 1.0, 3.6, 0, 6.6), ("basket", 5.3, -2.7, 0, 1.9, 1.9, 0, 1.8)],
}


def parts(key):
    return [Box(n, (x, y, round((z0 + z1) / 2, 3)), (w, d, round(z1 - z0, 3)), yaw=yaw) for n, x, y, yaw, w, d, z0, z1 in PART_BOXES.get(key, ())]


_TREE, _PAL, _GATE, _FIRE, _HUT = (166, 975, 224, 1040), (1010, 345, 1085, 420), (934, 610, 975, 680), (1262, 985, 1318, 1040), (355, 985, 418, 1040)


def modules():
    """id suffix -> dict with the keys of toy_orc_landscape_layout.modules()."""
    m = {}

    def add(key, title, de, summary, cat, tags, size, boxes, place, crop, cells=None, sockets=(), clear=(), barrier=False):
        m[key] = dict(title=title, de=de, summary=summary, cat=cat, tags=tags, size=size, boxes=boxes + parts(key), cells=cells, sockets=list(sockets), clear=list(clear), barrier=barrier,
                      walk=[], crop=crop, place=place, sheet=1, stairs=False, stack=None, lane=None, draw=None, leaf=False)
    ash = {"ground": "ash or rock ground, also in caves", "maxSlopeDeg": 15}
    near = ["fungus-ember-a", "fungus-ember-b", "fungus-ash-cluster"]
    add("fungus-ember-a", "ember fungus", "Glutpilz A", "Group of five ember mushrooms: dark red faceted caps with sunken glowing spots, glowing gill slits between dark ribs, charcoal stems on an ash clod; no collision", "vegetation",
        ["mushroom", "fungus", "ember", "glow"], (5.0, 4.1, 2.9), [], {**ash, "goesWith": near, "density": {"per100x100": 6}}, _FIRE)
    add("fungus-ember-b", "ember fungus, spreading", "Glutpilz B", "Low spreading group of seven flat ember mushrooms in burnt orange, brown and ash grey, two of them glowing, on a crust of cinders; no collision", "vegetation",
        ["mushroom", "fungus", "ember", "glow"], (5.6, 4.4, 2.1), [], {**ash, "goesWith": near, "density": {"per100x100": 6}}, _FIRE)
    add("fungus-ash-cluster", "ash fungus cluster", "Aschepilzgruppe", "Chunky cluster of tall ash grey mushrooms with warty pale caps, glowing gill slits and a few ember spots, a rope ring and a bone at the foot, solid", "vegetation",
        ["mushroom", "fungus", "ash"], (7.4, 6.4, 6.2), [A("cluster", -2.6, 2.6, -2.2, 2.2, 0, 5.6)], {**ash, "goesWith": near, "density": {"per100x100": 2}}, _TREE)
    add("fungus-giant", "giant fungus", "Riesenpilz", "Giant dark red mushroom as a landmark: thick bent stem with a rope ring and tusks, shelf fungi, a small mushroom at its foot and a tiered cap with ember spots and glowing gill slits; the cap is above head height", "vegetation",
        ["mushroom", "fungus", "giant", "landmark", "glow"], (14.0, 13.6, 16.4), [A("stem", -1.9, 1.9, -1.9, 1.9, 0, 10.6), A("cap", -5.6, 5.6, -5.6, 5.6, 11.2, 16.0)],
        {**ash, "clearanceStuds": 4, "goesWith": [*near, "ground-ash-a"], "density": {"per100x100": 0.5}}, _TREE)
    # ---------------------------------------------------------------- thorn hedge on the 16 stud grid
    h = {"ground": "flat ground, fence line on the 16 stud grid", "maxSlopeDeg": 4, "goesWith": ["thorn-hedge-straight", "thorn-hedge-corner", "thorn-hedge-end", "thorn-hedge-arch", "palisade-straight"]}
    we, ea = ("hedge", -8, 0, 0, 180), ("hedge", 8, 0, 0, 0)
    one, t = [(0, 0)], HEDGE_T
    add("thorn-hedge-straight", "thorn hedge", "Dornenhecke gerade", "High hedge segment of thick interwoven black briars with long pale thorns, dry red leaves and a few ember buds; blocks like a palisade", "structure",
        ["thorn", "hedge", "fence", "modular"], (16.9, 6.9, 17.1), [A("hedge", -8, 8, -t, t, 0, HEDGE_H)], h, _PAL, one, [we, ea], barrier=True)
    add("thorn-hedge-corner", "thorn hedge corner", "Dornenhecke Ecke", "Corner of the thorn hedge round a gnarled root post; arms to the -X and the +Y edge", "structure",
        ["thorn", "hedge", "fence", "corner", "modular"], (11.7, 11.8, 17.8), [A("hedge left", -8, t, -t, t, 0, HEDGE_H), A("hedge back", -t, t, t, 8, 0, HEDGE_H)], h, _GATE, one, [we, ("hedge", 0, 8, 0, 90)], barrier=True)
    add("thorn-hedge-end", "thorn hedge end", "Dornenhecke Ende", "End piece of the thorn hedge: the briars wind down round a bone-hung stake, open end at +X", "structure",
        ["thorn", "hedge", "fence", "modular"], (14.2, 6.9, 16.7), [A("hedge", -8, 3.6, -t, t, 0, HEDGE_H)], h, _GATE, one, [we], barrier=True)
    g = HEDGE_GAP["half"]
    add("thorn-hedge-arch", "thorn hedge arch", "Dornenhecke Bogen", f"Passage through the thorn hedge: the briars sweep up and over an opening {2 * g:g} wide and {HEDGE_GAP['clear']:g} high with a horned skull at the crest", "structure",
        ["thorn", "hedge", "gate", "arch", "modular", "skull"], (18.1, 6.9, 18.1),
        [A("hedge left", -8, -g, -t, t, 0, HEDGE_H), A("hedge right", g, 8, -t, t, 0, HEDGE_H), A("hedge crest", -g, g, -t, t, HEDGE_GAP["clear"], HEDGE_H)], {**h, "clearanceStuds": 6}, _PAL, one, [we, ea],
        clear=[(-g, g, -8, 8, 0, HEDGE_GAP["clear"])], barrier=True)
    # ---------------------------------------------------------------- roots, vines, tree
    r = ROOT_GAP
    add("root-arch", "root arch", "Wurzelbogen", f"Huge charred root that leaves the ground and dives back into it, wound round by a second root, with ember cracks and claw-like rootlets; opening {2 * r['half']:g} wide and {r['clear']:g} high", "vegetation",
        ["root", "arch", "charred", "embers", "landmark"], (25.6, 7.9, 17.0), _root_boxes(), {"ground": "ash or rock ground, over a path or beside a slope", "maxSlopeDeg": 8, "clearanceStuds": 4, "goesWith": ["ground-path", "fungus-ember-a"], "density": {"per100x100": 0.5}}, _TREE,
        clear=[(-r["half"], r["half"], -4.5, 4.5, 0, r["clear"])])
    v = {"ground": "against the front of a palisade or rampart cell, same x and yaw; pivot y in the frame of that piece: " + ", ".join(f"{k} {y:g}" for k, y in VINE_MOUNT.items()), "maxSlopeDeg": 5, "goesWith": ["palisade-straight", "palisade-tall", "rampart-straight"]}
    add("vine-wall-a", "climbing ash vines", "Kletterranke A", "Dead brown vines climbing from the ground in a fan, with dry red leaves, thorns and ember buds; hangs flat on a palisade or rampart, no collision", "vegetation",
        ["vine", "creeper", "fence", "dead"], (16.5, 2.4, 14.4), [], v, _PAL)
    add("vine-wall-b", "hanging ash vines", "Haengeranke B", "Curtain of hanging vines from a rope with bone hooks, strands of different length with dark seed pods, two of them reaching the ground; no collision", "vegetation",
        ["vine", "creeper", "fence", "hanging"], (16.6, 1.6, 15.6), [], v, _PAL)
    add("trophy-tree", "trophy tree", "Trophaeenbaum", "Bare tree with wide crooked arms used by the clan as a trophy gallows: horned skull and round shield on the trunk, skulls on ropes, two ragged red banners, spears rammed in at the foot", "vegetation",
        ["tree", "trophy", "skull", "banner", "landmark"], (24.2, 8.0, 24.6), [A("trunk", -1.9, 1.9, -1.9, 1.9, 0, 12)], {"ground": "ash ground at a camp or a crossroads", "maxSlopeDeg": 10, "clearanceStuds": 5, "goesWith": ["clan-banner", "war-drum", "campfire"], "density": {"per100x100": 0.3}}, _TREE)
    add("pod-plant-a", "ember pod plant", "Glutkapselpflanze A", "Plant with three upright pods on bent stems: dark split shell plates, behind the slits an ember body in deep red and orange; hooked red leaves", "vegetation",
        ["pod", "plant", "ember", "glow"], (6.7, 6.6, 9.4), [A("pods", -2.1, 2.2, -1.7, 1.6, 0, 7.4)], {**ash, "goesWith": ["pod-plant-b", "fungus-ember-a"], "density": {"per100x100": 2}}, _FIRE)
    add("pod-plant-b", "ember pod clump", "Glutkapselpflanze B", "Low clump of five fat pods close to the ground, one burst open with an ember core, between broad hooked leaves", "vegetation",
        ["pod", "plant", "ember", "glow"], (7.5, 7.3, 3.9), [A("pods", -2.2, 2.2, -2.4, 2.0, 0, 3.6)], {**ash, "goesWith": ["pod-plant-a", "fungus-ember-b"], "density": {"per100x100": 3}}, _FIRE)
    f = {"ground": "camp ground beside a hut or in a cave", "maxSlopeDeg": 4, "goesWith": ["mushroom-farm-a", "mushroom-farm-b", "barrel", "sacks"]}
    add("mushroom-farm-a", "mushroom rack", "Pilzzucht A", "Orc mushroom rack: rotten logs leaning on a timber frame with rope bindings, rows of ember and ash mushrooms growing on them, basket with the harvest", "prop",
        ["mushroom", "farm", "rack", "camp", "wood"], (12.5, 6.4, 8.6), [A("rack low", -4.7, 4.7, -3.3, 0.3, 0, 3.6), A("rack high", -4.7, 4.7, -2.4, 0.5, 3.6, 7.0)], f, _HUT)
    add("mushroom-farm-b", "mushroom bed", "Pilzzucht B", "Stepped mushroom bed in plank frames filled with ash soil, rows of small caps, corner stakes with a skull and a bone hoe", "prop",
        ["mushroom", "farm", "bed", "camp", "wood"], (12.2, 9.1, 7.2), [A("planter", -5.2, 5.2, -4.0, 0, 0, 2.6), A("planter rear", -5.2, 5.2, 0, 4.0, 0, 4.2)], f, _HUT)
    return m


def everything():
    """Landscape kit and plants together, for goesWith and mixed scenes."""
    return {**BASE.modules(), **modules()}


# ------------------------------------------------------------------ compositions
_S, _A, _E, _C = "thorn-hedge-straight", "thorn-hedge-arch", "thorn-hedge-end", "thorn-hedge-corner"


def hedge_run():
    return BASE.line(-40, 0, [(_E, 1, 180), (_S, 1, 0), (_A, 1, 0), (_S, 1, 180), (_E, 1, 0)], "run")


def hedge_ring():
    return BASE.ring(0, 0, 5, 4, [(_S, 1), (_A, 1), (_S, 1)], corner=_C, side=_S)


def scene():
    """Overgrown orc yard: thorn hedge with arch behind, palisade with vines on the left, rampart with vines on the right, one of every plant."""
    out = [P("ground-path", 0, y, 0, "ground") for y in (-56, -40, -24, -8, 8, 24)] + [P("ground-ash-a" if (i + j) % 2 else "ground-ash-b", x, y, 90 * ((i + j) % 4), "ground")
                                                                        for i, x in enumerate((-48, -32, -16, 16, 32, 48)) for j, y in enumerate((-56, -40, -24, -8, 8, 24))]
    out += [P(_E, -32, 24, 180, "hedge"), P(_S, -16, 24, 0, "hedge"), P(_A, 0, 24, 0, "hedge"), P(_S, 16, 24, 0, "hedge"), P(_C, 32, 24, 0, "hedge"), P(_E, 32, 40, 90, "hedge")]
    out += [P("palisade-straight", -56, y, 90, "left") for y in (-24, -8, 8)] + [P("rampart-straight", 56, y, 270, "right") for y in (-16, 0)]
    dp, dr = VINE_MOUNT["palisade-straight"], VINE_MOUNT["rampart-straight"]
    out += [P("vine-wall-a", -56 - dp, -8, 90, "left"), P("vine-wall-b", -56 - dp, 8, 90, "left"), P("vine-wall-b", 56 + dr, -16, 270, "right"), P("vine-wall-a", 56 + dr, 0, 270, "right")]
    for k, x, y, a in (("fungus-giant", -30, 8, 0), ("root-arch", -30, -26, 24), ("trophy-tree", 28, 6, -6), ("mushroom-farm-a", 40, -24, -24), ("mushroom-farm-b", 26, -34, -12), ("fungus-ash-cluster", -14, 2, 20),
                       ("pod-plant-a", 14, -6, 0), ("pod-plant-b", 12, -20, 30), ("pod-plant-b", -40, -8, 80), ("fungus-ember-a", -11, -14, 0), ("fungus-ember-b", -14, -34, 40), ("fungus-ember-a", 11, -44, 100),
                       ("fungus-ember-b", 38, -10, 10), ("fungus-ember-a", -22, 2, 60), ("crystal-red-a", 45, 12, 0), ("rock-small", -46, -40, 30), ("skull-post", 10, 14, 0), ("skull-post", -10, 14, 0),
                       ("grass-dry-a", 16, 12, 0), ("grass-dry-b", -20, -12, 0), ("grass-dry-a", 40, -44, 50), ("campfire", 26, -17, 0), ("barrel", 32, -26, 0)):
        out.append(P(k, x, y, a, "yard"))
    return out


COMPOSITIONS = {"hedge_run": (hedge_run, {}), "hedge_ring": (hedge_ring, {}), "scene": (scene, {"palisade": 2, "rampart": 2})}


# ------------------------------------------------------------------ checks
def check_plants(mods):
    """Rules of this kit on top of the rules of the landscape kit."""
    e = []
    for k, m in mods.items():
        solid = bool(m["boxes"])
        if solid == (k in SOFT_IDS):
            e.append(f"{k}: " + ("listed as soft but has colliders" if solid else "no collider and not listed as soft"))
        if k.startswith("thorn-hedge") and not m["barrier"]:
            e.append(f"{k}: hedge is not a barrier")
        if m["barrier"] and max(b.zspan()[1] for b in m["boxes"]) <= MAX_JUMP:
            e.append(f"{k}: can be jumped over")
        for s in m["sockets"]:
            dx, dy = {0: (-0.1, 0), 180: (0.1, 0), 90: (0, -0.1), 270: (0, 0.1)}[s[4]]
            for z in (0.5, MAX_JUMP):                              # closed at the join from the ground up to the highest jump
                if not any(BASE.cross2(k, (s[1] + dx - 0.05, s[1] + dx + 0.05, s[2] + dy - 1, s[2] + dy + 1, z, z + 0.3), b) for b in m["boxes"]):
                    e.append(f"{k}: no collider at the join {s[1:3]} at height {z:.1f}")
        if ("arch" in k) != bool(m["clear"]):
            e.append(f"{k}: an arch needs a free volume, nothing else has one")
        for c in m["clear"]:
            if c[5] - c[4] < HEADROOM or c[1] - c[0] < 5:
                e.append(f"{k}: passage {c[1] - c[0]:g} x {c[5] - c[4]:g} is too small (headroom {HEADROOM})")
        if k == "fungus-giant" and min(b.zspan()[0] for b in m["boxes"] if b.name == "cap") < HEADROOM:
            e.append(f"{k}: cap below head height")
    return e


def check_rules(mods):
    e = BASE.check_modules({**BASE.modules(), **mods})
    e = [x for x in e if not any(x == f"{k}: id contains wall (HouseLayout would read it as a room)" for k in WALL_OK)]
    return e + check_plants(mods)


def check_comp(name, ps, mods):
    e, info = BASE.check_composition(ps, {**BASE.modules(), **mods}, COMPOSITIONS[name][1])
    return [x for x in e if not x.startswith("walkway without stairs")], info      # two rampart cells stand in the scene only as a face for the vines


def check():
    mods = modules()
    e, infos = check_rules(mods), {}
    e += [f"{k}: also an id of the landscape kit" for k in mods if k in BASE.modules()]
    for name, (fn, _ends) in COMPOSITIONS.items():
        e2, infos[name] = check_comp(name, fn(), mods)
        e += [f"{name}: {x}" for x in e2]
    used = {p.mod for p in scene()}
    return e + [f"scene: {k} is never used" for k in mods if k not in used], infos


def lane_errors(key, tris, clear):
    """No mesh from 0.6 above the ground to the full height inside a free passage (0.5 tolerance at the sides and the top)."""
    e = []
    for x0, x1, y0, y1, z0, z1 in clear:
        bad = [p for p in MESH.samples(tris, z0 + 0.6, z1 - 0.5) if MESH.in_volume(p, (x0 + 0.5, x1 - 0.5, y0, y1, z0 + 0.6, z1 - 0.5))]
        if bad:
            p = min(bad, key=lambda q: abs(q[0]))
            e.append(f"{key}: {len(bad)} mesh points in the free passage, for example at ({p[0]:.1f}, {p[1]:.1f}, {p[2]:.1f})")
    return e


def check_mesh(only, require):
    MESH.SURFACES, MESH.NO_SURFACE, MESH.SOFT, MESH.CLEAR_OK, MESH.NOT_SOLID = {}, {}, {}, {}, dict(SOFT_IDS)      # tables of the landscape kit do not apply here
    mods, folder = modules(), REPO / "assets/export"
    e, lines = MESH.check(mods, folder, PREFIX, only, require)
    for k, m in mods.items():
        f = folder / f"{PREFIX}{k}.glb"
        if m["clear"] and f.exists() and (not only or k in only):
            e2 = lane_errors(k, MESH.load(f), m["clear"])
            e += e2
            lines.append(f"     {k}: passage {'BLOCKED' if e2 else 'free of mesh up to ' + format(m['clear'][0][5] - 0.5, 'g')}")
    return e, lines


def selftest_cases():
    def mod(key, fn):
        m = modules()
        fn(m[key])
        return check_rules(m)

    def comp(name, fn):
        ps = COMPOSITIONS[name][0]()
        return check_comp(name, fn(ps) or ps, modules())[0]

    def turn(ps, key, **kw):
        q = next(p for p in ps if p.mod == key)
        for k, v in kw.items():
            setattr(q, k, getattr(q, k) + v)

    def box(m, name, b):
        m["boxes"] = [b if x.name == name else x for x in m["boxes"]]
    yield "hedge low enough to jump over", mod(_S, lambda m: box(m, "hedge", A("hedge", -8, 8, -2, 2, 0, 9)))
    yield "hedge stops before the join", mod(_S, lambda m: box(m, "hedge", A("hedge", -8, 7, -2, 2, 0, 15)))
    yield "hedge without the barrier rule", mod(_E, lambda m: m.update(barrier=False))
    yield "corner without the rear arm", mod(_C, lambda m: m["boxes"].pop())
    yield "arch narrowed", mod(_A, lambda m: box(m, "hedge left", A("hedge left", -8, -1, -2, 2, 0, 15)))
    yield "arch crest too low", mod(_A, lambda m: box(m, "hedge crest", A("hedge crest", -4, 4, -2, 2, 7, 15)))
    yield "arch without a free volume", mod(_A, lambda m: m.update(clear=[]))
    yield "arch passage lower than the headroom", mod(_A, lambda m: m.update(clear=[(-4, 4, -8, 8, 0, 7)]))
    yield "root across the root arch", mod("root-arch", lambda m: m["boxes"].append(A("rootlet", -6, 6, -1, 1, 0, 2)))
    yield "cap of the giant fungus at head height", mod("fungus-giant", lambda m: box(m, "cap", A("cap", -5, 5, -5, 5, 6, 15)))
    yield "soft mushrooms with a collider", mod("fungus-ember-a", lambda m: m["boxes"].append(A("cap", -1, 1, -1, 1, 0, 2)))
    yield "trophy tree without a collider", mod("trophy-tree", lambda m: m.update(boxes=[]))
    yield "collider named like a room part", mod("trophy-tree", lambda m: m["boxes"].append(A("wall", -1, 1, -1, 1, 13, 14)))
    yield "goesWith unknown id", mod("pod-plant-a", lambda m: m["place"].update(goesWith=["nothing"]))
    yield "run segment missing", comp("hedge_run", lambda ps: ps[:1] + ps[2:])
    yield "ring segment missing", comp("hedge_ring", lambda ps: ps[:-1])
    yield "ring corner turned", comp("hedge_ring", lambda ps: turn(ps, _C, yaw=90))
    yield "hedge at 45 degrees", comp("hedge_run", lambda ps: turn(ps, _S, yaw=45))
    yield "hedge off the grid", comp("hedge_run", lambda ps: turn(ps, _S, x=3))
    yield "giant fungus in the hedge", comp("scene", lambda ps: turn(ps, "fungus-giant", y=14))
    yield "skull post in the hedge arch", comp("scene", lambda ps: turn(ps, "skull-post", x=-8, y=8))
    sample = [(-8, -4, -2, 2, 0, 15), (4, 8, -2, 2, 0, 15), (-4, 4, -2, 2, 9.5, 15)]
    gap = [(-4, 4, -8, 8, 0, 9.5)]
    yield "OK free passage", lane_errors("sample", MESH.parse_glb(MESH._glb(sample)), gap)
    yield "thorn hanging into the passage", lane_errors("sample", MESH.parse_glb(MESH._glb([*sample, (-1, 1, -1, 1, 7, 9.6)])), gap)


# ------------------------------------------------------------------ Roblox data and tables
def data_text():
    lua, g3 = BASE.lua, BASE.g3
    o = ["-- Generated by tools/gen/toy_orc_plants_layout.py. Do not edit by hand.",
         "-- Toy orc plant kit (env-toyorc-*). Frame: x right, y up, front = +Z, studs, module pivot = centre of the footprint at y = 0. Same conventions as toy_orc_landscape_data.luau.",
         "-- Place a module: CFrame.new(position) * CFrame.Angles(0, math.rad(yaw), 0), then every box relative to it; the imported visual of this kit family needs an extra yaw of 180 degrees.",
         "-- boxes: collision parts (visual meshes never collide); without xAxis/yAxis axis-aligned, else CFrame.fromMatrix(position, xAxis, yAxis). solid = false: no collision on purpose.",
         "-- mounts: z of the vine pivot in the frame of the landscape module it hangs on (same x and yaw). sockets { type, position, yaw of the outward direction (0 = +X, 90 = -Z) }.",
         "-- scene: sample placements relative to the scene centre, mixed with modules of toy_orc_landscape_data.luau (landscape = true). Not placed anywhere.",
         "-- Status per id: assets/specs/<id>.json (approval). Not walk-tested, no owner approval.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tgrid = {{ cell = {lua(CELL)} }},", "\tmodules = {"]
    mods = modules()
    for k, m in mods.items():
        o += [f"\t\t[{lua(k)}] = {{", f"\t\t\tasset = {lua(PREFIX + k)},", f"\t\t\tsize = {lua((m['size'][0], m['size'][2], m['size'][1]))},", f"\t\t\tsolid = {lua(bool(m['boxes']))},"]
        if m["cells"]:
            o.append(f"\t\t\tcells = {lua(cells_wh(m))},")
        if m["sockets"]:
            o.append("\t\t\tsockets = { " + ", ".join(lua(dict(type=s[0], position=g3(s[1:4]), yaw=s[4])) for s in m["sockets"]) + " },")
        if k in WALL_OK:
            o.append("\t\t\tmounts = { " + ", ".join(f"[{lua(n)}] = {lua(-y)}" for n, y in VINE_MOUNT.items()) + " },")
        o += ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(BASE.box_row(b))}," for b in m["boxes"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tscene = {", "\t\tplacements = {"]
    o += [f"\t\t\t{lua(dict(module=p.mod, group=p.group, position=g3((p.x, p.y, p.z)), yaw=p.yaw, landscape=None if p.mod in mods else True))}," for p in scene()]
    return "\n".join([*o, "\t\t},", "\t},", "}", ""])


def table_text():
    o = ["| Id | Size (w x d x h) | Collision | Content |", "| --- | --- | --- | --- |"]
    for k, m in modules().items():
        col = f"{len(m['boxes'])} box{'es' if len(m['boxes']) > 1 else ''}" if m["boxes"] else "none (soft)" if k.startswith("fungus") else "none (the piece behind it blocks)"
        o.append(f"| `{PREFIX}{k}` | {' x '.join(f'{v:g}' for v in m['size'])} | {col} | {m['summary']} |")
    return "\n".join(o)


def main(argv):
    if "--list" in argv:
        print("\n".join(PREFIX + k for k in modules()))
    elif "--table" in argv:
        print(table_text())
    elif "--barriers" in argv:
        for k, m in modules().items():
            for b in m["boxes"] if m["barrier"] else ():
                print(f"{PREFIX}{k}\t{b.name}\t{b.zspan()[1]:.2f}")
    elif "--selftest" in argv:
        ok, _ = check()
        print(f"positive check: {len(ok)} errors")
        bad = bool(ok)
        for label, e in selftest_cases():
            good = label.startswith("OK ")
            print(f"mesh positive check ({label[3:]}): {len(e)} errors" if good else f"negative check ({label}): {len(e)} errors")
            for x in e[:2]:
                print("   ", x)
            bad = bad or good == bool(e)
        print("selftest FAILED" if bad else "selftest OK")
        return int(bad)
    elif "--check-mesh" in argv:
        e, lines = check_mesh([a.removeprefix(PREFIX) for a in argv if not a.startswith("--")], "--require-glb" in argv)
        print("\n".join(lines + e))
        print(f"{len(e)} errors" if e else "mesh check OK" if any(x.startswith("ok") for x in lines) else "mesh check SKIPPED: nothing compared")
        return int(bool(e))
    elif "--check" in argv:
        e, infos = check()
        if e:
            print("\n".join(e))
            print(f"{len(e)} errors")
            return 1
        for n, i in infos.items():
            print(f"{n}: {i['modules']} modules, {i['joints']} joints, {sum(i['open'].values())} open ends")
        print(f"toy orc plants plan OK: {len(modules())} modules")
    elif "--write" in argv:
        DATA.write_text(data_text(), encoding="ascii", newline="\n")
        print("wrote", DATA.relative_to(REPO).as_posix())
    elif "--check-data" in argv:
        if (DATA.read_text(encoding="ascii") if DATA.exists() else "") != data_text():
            print("tools/studio/toy_orc_plants_data.luau is stale: run py -I tools/gen/toy_orc_plants_layout.py --write")
            return 1
        print("toy orc plants data is current")
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
